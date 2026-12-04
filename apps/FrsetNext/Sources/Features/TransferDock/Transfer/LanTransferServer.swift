import AppKit
import Combine
import Darwin
import Foundation
import Network

// MARK: - 局域网直传服务（手机扫码 → 浏览器上传 / 下载）
//
// 设计取向（2026-10-20 用户需求「扫码直接传」）：
//   手机端**零安装**是硬指标，所以不用 LocalSend 那类「两端装 App + 组播发现」的方案，
//   也不用 PairDrop/Snapdrop 那类「WebRTC + 信令」的方案，而是走 qrcp 的路子：
//   本机起一个只监听局域网的小 HTTP 服务，把地址编成二维码，手机相机一扫就在浏览器里传。
//
// 安全：
//   · 链接带一次性随机 token（默认 4 位、可重生成），路径前缀不匹配直接 403；
//   · 只绑定局域网 IPv4 入口，服务默认关闭，由「设置 → 文件中转」或中转页开关控制；
//   · 收到文件只写进「本地中转」暂存目录（硬链接语义的同一套索引），不会自动打开。
//
// 路由（全部相对页面 URL，页面地址形如 http://ip:port/s/<token>/）：
//   GET  ""            直传页（内嵌 HTML，无外链资源）
//   GET  api/list      本地中转文件列表 JSON
//   POST api/upload    multipart/form-data 上传（可多选）
//   POST api/delete?id=<id>  移出中转
//   GET  dl/<id>       下载暂存文件
//
// 为什么自建 HTTP 解析而不用 Network.framework 的 WebSocket/URLSession：
//   没有现成的服务端框架可用（不引第三方），请求形态极简（GET/POST + 定长 body），
//   手写这 200 行比引入依赖更可控，也避免 App 体积与签名复杂度。

public final class LanTransferServer: ObservableObject {

    public static let shared = LanTransferServer()

    /// 服务是否在跑
    @Published public private(set) var running = false
    /// 实际监听端口（首选端口被占用时会顺延）
    @Published public private(set) var port: UInt16 = 0
    /// 手机访问地址（含 token，末尾带 / 以便页面内相对路径解析）
    @Published public private(set) var shareURL: String?
    /// v291（立项 v2）：连接页地址（`/c/<token>/`）。安卓和 iPhone 扫**同一张码**
    /// 的主路线 A——页面按 UA 分流：iPhone 给 AirPlay 引导 + 直传入口，
    /// Android 给无线调试指引 + 直传入口。服务没起时为 nil。
    @Published public private(set) var connectURL: String?
    /// 最近一条状态（UI 显示 + 排错）
    @Published public private(set) var statusText = ""
    /// 本次运行累计收到/发出的文件数
    @Published public private(set) var receivedCount = 0
    @Published public private(set) var sentCount = 0

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "frset.transfer.lan", qos: .userInitiated)
    private var selection: (token: String, ids: Set<String>)?

    private init() {
        _ = Self.tokenCache   // 首次访问时生成/读取 token
    }

    // MARK: - 生命周期

    /// 启动（幂等）：已启动直接返回
    public func start() {
        queue.async { [weak self] in self?.startLocked(preferred: TransferDockPref.lanPort) }
    }

    /// 只在「设置里开着」时才启动——「扫码直传」传输动作 / 手动启动按钮调用
    /// （2026-10-20 用户需求：页面打开不再自动起服务，按需启动）
    public func startIfEnabled() {
        guard TransferDockPref.isOn(TransferDockPref.lanEnabled) else { return }
        guard !running else { return }
        start()
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            self.listener = nil
            self.selection = nil
            DispatchQueue.main.async {
                self.running = false
                self.shareURL = nil
                self.connectURL = nil
                self.port = 0
                self.statusText = "已停止"
            }
            Log.info("TransferDock", "局域网直传已停止")
        }
    }

    /// 端口/开关变更后重启（设置页调用）：原本没在跑就只换端口，**不代启动**
    /// （2026-10-20 用户需求：没选中文件/没点传输时服务保持不运行）
    public func restart() {
        queue.async { [weak self] in
            guard let self else { return }
            let wasRunning = self.listener != nil
            self.listener?.cancel()
            self.listener = nil
            guard wasRunning else {
                DispatchQueue.main.async {
                    self.running = false
                    self.shareURL = nil
                    self.connectURL = nil
                }
                return
            }
            self.startLocked(preferred: TransferDockPref.lanPort)
        }
    }

    /// 重新生成访问 token（旧二维码立即失效）
    public func rotateToken() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
        }
        Self.regenerateToken()
        queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.selection = nil
            self?.startLocked(preferred: TransferDockPref.lanPort)
        }
        Toast.show("已生成新二维码，旧链接失效", icon: "qrcode")
    }

    func selectionURL(ids: [String], completion: @escaping (String) -> Void) {
        // 2026-11-26 修复（二轮 low）：shareURL 为 nil 时旧实现直接 return，completion
        // 永不回调——showPickQR 的 build 闭包会一直等，界面没有任何反馈（服务刚停/
        // 端口未就绪时静默失败）。端口已知就按端口补一个地址；确实没服务则明确提示。
        var effective = shareURL
        if effective == nil, port != 0 {
            effective = "http://\(Self.lanIPv4() ?? "127.0.0.1"):\(port)/s/\(Self.tokenCache)/"
        }
        guard let base = effective else {
            DispatchQueue.main.async {
                Toast.show("直传服务未就绪，请稍后重试", icon: "exclamationmark.triangle", isWarning: true)
                completion("")
            }
            return
        }
        queue.async {
            let token = UUID().uuidString
            self.selection = (token, Set(ids))
            let url = base.replacingOccurrences(of: "/s/\(Self.tokenCache)/", with: "/s/\(token)/")
                + "?pick=" + ids.joined(separator: ",")
            DispatchQueue.main.async { completion(url) }
        }
    }

    private func startLocked(preferred: UInt16) {
        guard listener == nil else { return }
        let base = max(1024, preferred)
        attemptBind(startingAt: base, remaining: 9)
    }

    private func attemptBind(startingAt candidate: UInt16, remaining: Int) {
        guard let nwPort = NWEndpoint.Port(rawValue: candidate) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.includePeerToPeer = false
        // 刻意监听所有接口：本服务就是给同一 Wi-Fi 的手机扫码用的，
        // 不要按「HTTP 服务应绑 127.0.0.1」给它加 requiredLocalEndpoint——
        // 那样二维码会立刻失效。本机专用的 MCP / WebDAV 已在各自文件里绑回环。

        let listener: NWListener
        do {
            listener = try NWListener(using: params, on: nwPort)
        } catch {
            if remaining > 0, candidate < UInt16.max { attemptBind(startingAt: candidate + 1, remaining: remaining - 1) }
            return
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let ip = Self.lanIPv4() ?? "127.0.0.1"
                let url = "http://\(ip):\(candidate)/s/\(Self.tokenCache)/"
                DispatchQueue.main.async {
                    self.running = true
                    self.port = candidate
                    self.shareURL = url
                    // v291：连接页与直传页共用同一个监听器与 token
                    self.connectURL = "http://\(ip):\(candidate)/c/\(Self.tokenCache)/"
                    self.statusText = "手机与本机在同一 Wi-Fi 即可扫码传输"
                    if candidate != TransferDockPref.lanPort {
                        TransferDockPref.lanPort = candidate  // 顺延后的端口写回，避免每次重新试
                    }
                }
                Log.info("TransferDock", "局域网直传已就绪（端口 \(candidate)）")
            case .failed(let error):
                Log.warn("TransferDock", "局域网直传端口 \(candidate) 绑定失败：\(error)")
                self.listener?.cancel()
                self.listener = nil
                if remaining > 0, candidate < UInt16.max {
                    self.queue.asyncAfter(deadline: .now() + 0.15) {
                        self.attemptBind(startingAt: candidate + 1, remaining: remaining - 1)
                    }
                } else {
                    DispatchQueue.main.async {
                        self.running = false
                        self.statusText = "端口被占用，请到设置里换一个端口"
                    }
                }
            case .cancelled:
                if self.listener == nil {
                    DispatchQueue.main.async { self.running = false }
                }
            default:
                break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    // MARK: - token

    /// token 缓存：监听回调里在后台队列读，避免每次读 defaults
    /// 2026-11-26 修复（二轮 low）：`static var` 原来无同步——主线程 rotateToken →
    /// regenerateToken 写，与 transfer 队列的 hasValidToken / selectionURL 读并发，
    /// String 引用读写存在数据竞态。统一用 tokenLock 保护（读也走锁）。
    private static let tokenLock = NSLock()
    private static var _tokenCache: String?
    static var tokenCache: String {
        tokenLock.lock()
        if let cached = _tokenCache { tokenLock.unlock(); return cached }
        tokenLock.unlock()
        // loadToken 可能顺手生成新 token（regenerateToken 内部自行加锁写入）
        let value = loadToken()
        tokenLock.lock()
        if _tokenCache == nil { _tokenCache = value }
        let result = _tokenCache ?? value
        tokenLock.unlock()
        return result
    }
    // v125：删掉 invalidateTokenCache（死代码）——regenerateToken 直接写 _tokenCache，
    // 全工程无外部写入方（Grep 验证 lanToken 仅 loadToken 读 / regenerateToken 写），
    // 失效器从未被调用。cache 只在「首次读」和「重新生成」两个时点被赋值，无需失效。

    /// v200（2026-11-04）：4 位 token 只有约 100 万种组合，局域网内可枚举；
    /// 升到 8 位（约 1.1 万亿）。旧的 4 位 token 会在此判为无效并自动重生成，
    /// 已发出的旧二维码随之失效——这是本次安全升级的预期代价。
    private static func loadToken() -> String {
        let key = TransferDockPref.lanToken
        if let saved = UserDefaults.standard.string(forKey: key), saved.count >= 8 { return saved }
        let fresh = regenerateToken()
        return fresh
    }

    @discardableResult
    static func regenerateToken() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let value = String((0..<8).map { _ in alphabet.randomElement()! })
        UserDefaults.standard.set(value, forKey: TransferDockPref.lanToken)
        tokenLock.lock()
        _tokenCache = value
        tokenLock.unlock()
        return value
    }

    // MARK: - 网络接口

    /// 取局域网 IPv4（优先 en0 = Wi-Fi，其次任一非回环 up 接口）
    static func lanIPv4() -> String? {
        var address: String?
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let first = ifaddrPointer else { return nil }
        defer { freeifaddrs(ifaddrPointer) }

        var candidates: [(name: String, ip: String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(pointer.pointee.ifa_flags)
            guard let rawAddr = pointer.pointee.ifa_addr else { continue }
            let family = rawAddr.pointee.sa_family
            guard family == UInt8(AF_INET),
                  (flags & IFF_UP) != 0,
                  (flags & IFF_LOOPBACK) == 0 else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(rawAddr, socklen_t(rawAddr.pointee.sa_len),
                                     &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            guard result == 0 else { continue }
            let ip = String(cString: host)
            let name = String(cString: pointer.pointee.ifa_name)
            candidates.append((name, ip))
        }
        if let wifi = candidates.first(where: { $0.name == "en0" }) { address = wifi.ip }
        else { address = candidates.first?.ip }
        return address
    }

    // MARK: - 连接处理

    private final class ConnectionContext {
        let connection: NWConnection
        var headerBuffer = Data()
        var headersParsed = false
        var method = ""
        var path = ""
        var headers: [String: String] = [:]
        var contentLength = 0
        var bodyFile: URL?
        var bodyHandle: FileHandle?
        var bodyReceived = 0
        var done = false
        /// 下载流式收尾防重（done 只挡超时/新请求，流式路径另用）
        var done2 = false
        var transferFailed = false
        /// 2026-11-26 修复（二轮 low）：上传响应已排到主线程、还没发出去。
        /// 此窗口内客户端半关闭（isComplete）或连接报错都不能按「传输失败」清场并
        /// cancel 连接——否则上传其实成功了，客户端却拿不到响应。
        var awaitingResponse = false
        var isFileTransfer: Bool {
            let route = path.split(separator: "?", maxSplits: 1).first ?? ""
            return (method == "POST" && route.hasSuffix("/api/upload"))
                || (method == "GET" && route.contains("/dl/"))
        }

        init(_ connection: NWConnection) { self.connection = connection }
    }

    private func handle(_ connection: NWConnection) {
        StatisticsManager.shared.record(.fileTransferReceive)
        connection.start(queue: queue)
        let context = ConnectionContext(connection)
        queue.asyncAfter(deadline: .now() + 300) {
            if !context.done {
                context.done = true
                if context.isFileTransfer { HapticService.shared.perform(.transferFailed) }
                self.cleanupBody(context)
                connection.cancel()
            }
        }
        receive(context)
    }

    private func receive(_ context: ConnectionContext) {
        context.connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self, !context.done else { return }
            // 2026-11-26 修复（二轮 low）：上传的响应在主线程回调里才发（handleUpload），
            // 这期间客户端发完 body 半关闭会走到下面的 isComplete 分支，把连接 cancel 掉，
            // 响应就再也发不出去。等响应期间只停止读，不做失败清场。
            if context.awaitingResponse {
                if let data, !data.isEmpty { self.consume(context, data) }
                return
            }
            if error != nil {
                context.done = true
                if context.isFileTransfer { HapticService.shared.perform(.transferFailed) }
                self.cleanupBody(context)
                context.connection.cancel()
                return
            }
            if let data, !data.isEmpty {
                self.consume(context, data)
                if context.done { return }
            }
            if isComplete {
                context.done = true
                if context.isFileTransfer { HapticService.shared.perform(.transferFailed) }
                self.cleanupBody(context)
                context.connection.cancel()
                return
            }
            self.receive(context)
        }
    }

    private func consume(_ context: ConnectionContext, _ data: Data) {
        if !context.headersParsed {
            context.headerBuffer.append(data)
            guard let headerEnd = context.headerBuffer.range(of: Data("\r\n\r\n".utf8)) else {
                if context.headerBuffer.count > 64 * 1024 {
                    respond(context, status: 431, text: "请求头过大")
                }
                return
            }
            let headData = context.headerBuffer.subdata(in: 0..<headerEnd.lowerBound)
            parseHead(context, headData)
            let remainder = context.headerBuffer.subdata(in: headerEnd.upperBound..<context.headerBuffer.count)
            context.headerBuffer = Data()
            context.headersParsed = true

            guard hasValidToken(context.path, method: context.method) else {
                respond(context, status: 403, html: Self.errorPage("链接已失效",
                                                                   detail: "请重新扫描 Kitnest 上的二维码。"))
                return
            }

            if context.contentLength > 0 {
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("frset-lan-\(UUID().uuidString).body")
                FileManager.default.createFile(atPath: tmp.path, contents: nil)
                context.bodyFile = tmp
                context.bodyHandle = try? FileHandle(forWritingTo: tmp)
                if context.bodyHandle == nil { context.transferFailed = true }
            }
            if !remainder.isEmpty { writeBody(context, remainder) }
            if context.bodyReceived >= context.contentLength { finish(context) }
        } else {
            writeBody(context, data)
            if context.bodyReceived >= context.contentLength { finish(context) }
        }
    }

    private func parseHead(_ context: ConnectionContext, _ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        var lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return }
        let parts = requestLine.split(separator: " ")
        if parts.count >= 2 {
            context.method = String(parts[0]).uppercased()
            context.path = String(parts[1])
        }
        lines.removeFirst()
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            context.headers[key] = value
        }
        context.contentLength = Int(context.headers["content-length"] ?? "0") ?? 0
    }

    private func hasValidToken(_ requestPath: String, method: String) -> Bool {
        let path = requestPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? requestPath
        let parts = path.split(separator: "/")
        guard parts.count >= 2 else { return false }
        // v291：`s/` = 直传页（原口径），`c/` = 连接页（立项 v2 主路线 A，只读 GET）
        guard parts[0] == "s" || parts[0] == "c" else { return false }
        let token = String(parts[1])
        if parts[0] == "c" {
            // 连接页只接受主 token 的 GET；token 即凭据，不做任何写操作
            return method == "GET" && token == Self.tokenCache
        }
        return token == Self.tokenCache || (method == "GET" && selection?.token == token)
    }

    private func writeBody(_ context: ConnectionContext, _ data: Data) {
        let remaining = context.contentLength - context.bodyReceived
        guard remaining > 0 else { return }
        let slice = data.count > remaining ? Data(data.prefix(remaining)) : data
        do { try context.bodyHandle?.write(contentsOf: slice) }
        catch { context.transferFailed = true }
        context.bodyReceived += slice.count
    }

    private func finish(_ context: ConnectionContext) {
        guard !context.done else { return }
        context.done = true
        do { try context.bodyHandle?.close() }
        catch { context.transferFailed = true }
        context.bodyHandle = nil
        route(context)
    }

    // MARK: - 路由

    private func route(_ context: ConnectionContext) {
        defer { cleanupBody(context) }
        var sub = context.path
        var query: [String: String] = [:]

        if let mark = sub.firstIndex(of: "?") {
            let queryString = String(sub[sub.index(after: mark)...])
            sub = String(sub[..<mark])
            for pair in queryString.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    query[String(kv[0])] = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                }
            }
        }

        let pathParts = sub.split(separator: "/")

        // v291：连接页路由（立项 v2 主路线 A）。`/c/<token>/` 只服务 GET 的页面本身，
        // 页面内的直传动作全部跳到 `/s/<token>/`（复用既有上传/下载/删除路由）。
        if pathParts.first == "c" {
            guard pathParts.count >= 2, String(pathParts[1]) == Self.tokenCache else {
                respond(context, status: 403, html: Self.errorPage("链接已失效",
                                                                   detail: "请重新扫描 Kitnest 上的二维码。"))
                return
            }
            let rest = pathParts.dropFirst(2).joined(separator: "/")
            if context.method == "GET", rest.isEmpty || rest == "index.html" {
                respond(context, status: 200, html: Self.connectHTML(transferToken: Self.tokenCache))
            } else {
                respond(context, status: 404, text: "Not Found")
            }
            return
        }

        guard pathParts.count >= 2, pathParts[0] == "s" else {
            respond(context, status: 403, text: "链接已失效")
            return
        }
        let token = String(pathParts[1])
        let selectedIDs: Set<String>?
        if token == Self.tokenCache {
            selectedIDs = nil
        } else if let selection, token == selection.token {
            selectedIDs = selection.ids
        } else {
            respond(context, status: 403, html: Self.errorPage("链接已失效",
                                                               detail: "请重新扫描 Kitnest 上的二维码。"))
            return
        }
        let rest = pathParts.dropFirst(2).joined(separator: "/")
        if selectedIDs != nil, context.method != "GET" {
            cleanupBody(context)
            respond(context, status: 403, json: ["error": "此分享链接只允许下载选中文件"])
            return
        }

        switch (context.method, rest) {
        case ("GET", ""), ("GET", "index.html"):
            respond(context, status: 200, html: Self.indexHTML)
        case ("GET", "api/list"):
            respond(context, status: 200, data: Self.listPayload(selectedIDs: selectedIDs),
                    contentType: "application/json; charset=utf-8")
        case ("POST", "api/upload"):
            handleUpload(context)
        case ("POST", "api/delete"):
            handleDelete(context, id: query["id"])
        case ("GET", "favicon.ico"):
            respond(context, status: 204, text: "")
        default:
            if context.method == "GET", rest.hasPrefix("dl/") {
                let id = String(rest.dropFirst(3))
                if let selectedIDs, !selectedIDs.contains(id) {
                    respond(context, status: 403, text: "此文件不在分享范围内")
                    return
                }
                handleDownload(context, id: id)
            } else {
                respond(context, status: 404, text: "Not Found")
            }
        }
    }

    /// 列表 / 上传 / 下载 / 删除

    /// 索引是主线程持有的 @Published 数组：后台队列读它必须切回主线程，
    /// 否则并发读写数组可能拿到撕裂快照（偶发崩溃）。
    private static func onMain<T>(_ body: () -> T) -> T {
        if Thread.isMainThread { return body() }
        return DispatchQueue.main.sync(execute: body)
    }

    private static func listPayload(selectedIDs: Set<String>?) -> Data {
        let items = onMain { LocalTransferStore.shared.items }.filter { selectedIDs?.contains($0.id) ?? true }
        let payload: [[String: Any]] = items.map { item in
            [
                "id": item.id,
                "name": item.name,
                "size": ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file),
                "mode": item.mode.label,
                "date": item.addedText
            ]
        }
        return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("[]".utf8)
    }

    private func handleUpload(_ context: ConnectionContext) {
        guard !context.transferFailed else {
            respond(context, status: 500, json: ["error": "写入请求体失败"])
            return
        }
        guard let bodyFile = context.bodyFile else {
            respond(context, status: 400, json: ["error": "没有收到请求体"])
            return
        }
        let contentType = context.headers["content-type"] ?? ""
        guard let boundary = MultipartParser.boundary(from: contentType) else {
            respond(context, status: 400, json: ["error": "上传格式不支持"])
            return
        }
        let files = MultipartParser.files(in: bodyFile, boundary: boundary)
        guard !files.isEmpty else {
            respond(context, status: 400, json: ["error": "没有选到文件"])
            return
        }

        var staged: [(name: String, tempURL: URL)] = []
        for file in files {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("frset-lan-up-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(file.name)
            if MultipartParser.write(file, from: bodyFile, to: dest) {
                staged.append((file.name, dest))
            } else {
                try? FileManager.default.removeItem(at: dir)
            }
        }
        guard !staged.isEmpty else {
            respond(context, status: 500, json: ["error": "写入临时文件失败"])
            return
        }

        // 2026-11-26 修复（二轮 low）：从这里到 respond 之间响应要跨一次主线程，
        // 期间收包回调不能再把连接当失败 cancel（见 receive 与 ConnectionContext）。
        context.awaitingResponse = true
        DispatchQueue.main.async {
            LocalTransferStore.shared.addUploads(staged, source: "手机") { count in
                self.receivedCount += count
                let error = LocalTransferStore.shared.lastError
                if let error {
                    Toast.show(error, icon: "exclamationmark.triangle", isWarning: true)
                } else if count > 0 {
                    Toast.show("手机上传了 \(count) 个文件", icon: "iphone.and.arrow.forward")
                }
                Log.info("TransferDock", "手机上传 \(count) 个文件")
                self.queue.async {
                    context.transferFailed = count != files.count || error != nil
                    for entry in staged {
                        try? FileManager.default.removeItem(at: entry.tempURL.deletingLastPathComponent())
                    }
                    var result: [String: Any] = ["count": count]
                    if let error { result["error"] = error }
                    self.respond(context, status: count > 0 ? 200 : 500, json: result)
                }
            }
        }
    }

    /// 下载响应块大小
    private static let downloadChunkBytes = 256 << 10

    /// 手机下载暂存文件（2026-11-25 函数审查 NEEDS_FIX 落实）：
    /// 旧实现 mappedIfSafe 读整文件后 `payload.append(data)` 又复制一份、一次 send——
    /// GB 级视频内存峰值 ≈ 2×文件大小。改为发响应头后按 256KB 分块泵送。
    private func handleDownload(_ context: ConnectionContext, id: String) {
        let item = Self.onMain { LocalTransferStore.shared.items.first(where: { $0.id == id }) }
        guard let item else {
            respond(context, status: 404, text: "文件不存在")
            return
        }
        let path = item.stagedURL.path
        let fileSize = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.uint64Value ?? 0
        guard fileSize > 0, let handle = try? FileHandle(forReadingFrom: item.stagedURL) else {
            respond(context, status: 404, text: "文件不可读")
            return
        }
        let encoded = item.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file"
        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Length: \(fileSize)\r\n"
        head += "Content-Disposition: attachment; filename*=UTF-8''\(encoded)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        context.done = true
        queue.async { [weak self] in
            guard let self else { try? handle.close(); return }
            context.connection.send(content: Data(head.utf8), completion: .contentProcessed { error in
                if error != nil {
                    try? handle.close()
                    self.finishDownload(context, ok: false)
                    return
                }
                self.pumpDownload(context, handle: handle, remaining: fileSize)
            })
        }
    }

    /// 后台线程阻塞读一块 → 连接队列发送 → 完成回调驱动下一块
    private func pumpDownload(_ context: ConnectionContext, handle: FileHandle, remaining: UInt64) {
        queue.async { [weak self] in
            guard let self else { try? handle.close(); return }
            guard remaining > 0 else {
                try? handle.close()
                self.finishDownload(context, ok: true)
                return
            }
            DispatchQueue.global(qos: .utility).async {
                let chunk = (try? handle.read(upToCount: min(Self.downloadChunkBytes, Int(remaining)))) ?? Data()
                self.queue.async {
                    guard context.connection.state == .ready else {
                        try? handle.close()
                        self.finishDownload(context, ok: false)
                        return
                    }
                    if chunk.isEmpty {
                        // 文件提前读到头（长度不符/被删）：关闭连接让客户端重试
                        try? handle.close()
                        self.finishDownload(context, ok: false)
                        return
                    }
                    context.connection.send(content: chunk, completion: .contentProcessed { error in
                        if error != nil {
                            try? handle.close()
                            self.finishDownload(context, ok: false)
                            return
                        }
                        self.pumpDownload(context, handle: handle,
                                          remaining: remaining - UInt64(chunk.count))
                    })
                }
            }
        }
    }

    /// 下载收尾：触觉 + 完成通知（与 send() 的成功口径一致）
    private func finishDownload(_ context: ConnectionContext, ok: Bool) {
        guard !context.done2 else { return }
        context.done2 = true
        HapticService.shared.perform(ok ? .transferCompleted : .transferFailed)
        if ok, context.method == "GET" {
            DispatchQueue.main.async { [weak self] in
                self?.sentCount += 1
                let route = context.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? context.path
                let fileID = route.components(separatedBy: "/dl/").last ?? ""
                if let item = LocalTransferStore.shared.items.first(where: { $0.id == fileID }) {
                    NotificationCenter.default.post(name: .tutorialFileTransferCompleted, object: nil,
                                                    userInfo: ["paths": [item.stagedURL.path]])
                }
            }
        }
        context.connection.cancel()
    }

    private func handleDelete(_ context: ConnectionContext, id: String?) {
        let target = id.flatMap { wanted in
            Self.onMain { LocalTransferStore.shared.items.first(where: { $0.id == wanted }) }
        }
        guard let item = target else {
            respond(context, status: 404, json: ["error": "条目不存在"])
            return
        }
        DispatchQueue.main.async {
            LocalTransferStore.shared.remove(item)
        }
        respond(context, status: 200, json: ["ok": true])
    }

    private func cleanupBody(_ context: ConnectionContext) {
        try? context.bodyHandle?.close()
        context.bodyHandle = nil
        if let file = context.bodyFile { try? FileManager.default.removeItem(at: file) }
        context.bodyFile = nil
    }

    // MARK: - HTTP 响应

    private func respond(_ context: ConnectionContext, status: Int, json: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8)
        respond(context, status: status, data: data, contentType: "application/json; charset=utf-8")
    }

    private func respond(_ context: ConnectionContext, status: Int, html: String) {
        respond(context, status: status, data: Data(html.utf8), contentType: "text/html; charset=utf-8")
    }

    private func respond(_ context: ConnectionContext, status: Int, text: String) {
        respond(context, status: status, data: Data(text.utf8), contentType: "text/plain; charset=utf-8")
    }

    private func respond(_ context: ConnectionContext, status: Int, data: Data, contentType: String) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 204: reason = "No Content"
        case 400: reason = "Bad Request"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 413: reason = "Payload Too Large"
        case 431: reason = "Request Header Fields Too Large"
        default: reason = "Internal Server Error"
        }
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(data.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(data)
        send(context, payload, transferSucceeded: context.isFileTransfer
             ? (200..<300).contains(status) && !context.transferFailed : nil)
    }

    private func send(_ context: ConnectionContext, _ payload: Data, transferSucceeded: Bool? = nil) {
        context.done = true
        context.connection.send(content: payload, completion: .contentProcessed { error in
            if let transferSucceeded {
                let succeeded = transferSucceeded && error == nil
                HapticService.shared.perform(succeeded ? .transferCompleted : .transferFailed)
                if succeeded && context.method == "GET" {
                    DispatchQueue.main.async {
                        self.sentCount += 1
                        let route = context.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? context.path
                        let fileID = route.components(separatedBy: "/dl/").last ?? ""
                        if let item = LocalTransferStore.shared.items.first(where: { $0.id == fileID }) {
                            NotificationCenter.default.post(name: .tutorialFileTransferCompleted, object: nil,
                                                            userInfo: ["paths": [item.stagedURL.path]])
                        }
                    }
                }
            }
            context.connection.cancel()
        })
    }

    // MARK: - 内嵌页面

    private static func errorPage(_ title: String, detail: String) -> String {
        """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(title)</title>
        <style>body{font:16px/1.6 -apple-system,system-ui,sans-serif;margin:0;padding:56px 24px;
        text-align:center;color:#111;background:#fafafa}h1{font-size:19px;margin:0 0 8px}
        p{color:#666;font-size:14px;margin:0}</style></head>
        <body><h1>\(title)</h1><p>\(detail)</p></body></html>
        """
    }

    /// v291（立项 v2 主路线 A）：连接页。安卓和 iPhone 扫**同一张码**（URL）落到这里，
    /// 页面内按 UA 分流：iPhone 给 AirPlay 引导（接收端上线前如实标注），Android 给
    /// 无线调试两步指引；两条平台的「传文件到 Mac」都跳 `/s/<token>/`（复用既有路由）。
    /// 无外链资源；UA 判定放客户端，服务端不用读请求头。
    private static func connectHTML(transferToken: String) -> String {
        """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
        <title>Kitnest 连接</title>
        <style>
          :root { color-scheme: light dark; }
          * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
          body { margin:0; padding:20px 16px 44px; background:#f7f7f8; color:#111;
                 font:16px/1.55 -apple-system, BlinkMacSystemFont, "PingFang SC", system-ui, sans-serif; }
          @media (prefers-color-scheme: dark) {
            body { background:#0f0f10; color:#f2f2f4; }
            .card { background:#1b1b1d !important; border-color:#2c2c2f !important; }
            .muted { color:#9a9aa0 !important; }
            .step { border-color:#2c2c2f !important; }
            a.go { background:#2a4a8a !important; }
          }
          header { text-align:center; margin-bottom:16px; }
          h1 { font-size:19px; margin:0 0 4px; letter-spacing:.2px; }
          .muted { color:#6b6b70; font-size:12.5px; }
          .card { background:#fff; border:1px solid #e6e6e9; border-radius:14px;
                  padding:16px 14px; margin-bottom:14px; }
          .badge { display:inline-block; font-size:11px; padding:2px 8px; border-radius:999px;
                   background:rgba(255,149,0,.14); color:#a05a00; margin-left:6px; vertical-align:2px; }
          ol { margin:0; padding-left:20px; }
          ol li { margin:7px 0; font-size:14px; }
          .step { border-top:1px solid #eee; padding-top:10px; margin-top:10px; font-size:12.5px; color:#6b6b70; }
          a.go { display:block; text-align:center; text-decoration:none; padding:13px 12px;
                 border-radius:12px; background:#0a60ff; color:#fff; font-size:15px; font-weight:600; }
          .tip { font-size:12.5px; color:#6b6b70; margin-top:10px; }
          footer { text-align:center; font-size:11px; color:#a0a0a6; margin-top:20px; }
          section { display:none; }
          section.on { display:block; }
        </style>
        </head>
        <body>
          <header>
            <h1>Kitnest 连接</h1>
            <div class="muted">同一 Wi-Fi · 不经过任何服务器</div>
          </header>

          <section id="ios">
            <div class="card">
              <b>屏幕镜像</b><span class="badge">接收端即将上线</span>
              <ol>
                <li>下拉打开「控制中心」→ 长按「屏幕镜像」</li>
                <li>选择 <b>Kitnest 投屏</b></li>
                <li>Mac 上确认后开始镜像</li>
              </ol>
              <div class="step">镜像接收端正在按 v2 立项开发（局域网内，无需装任何 App）。
                上线后配过一次，控制中心会一直显示「Kitnest 投屏」，之后免扫码。</div>
            </div>
            <div class="card">
              <b>现在就能用：传文件到 Mac</b>
              <div class="tip">照片、视频、文档，走浏览器直传，不经过云。</div>
              <a class="go" href="/s/\(transferToken)/">打开文件直传</a>
            </div>
          </section>

          <section id="android">
            <div class="card">
              <b>投屏到 Mac</b>
              <ol>
                <li>手机打开「设置 → 开发者选项 → <b>无线调试</b>」</li>
                <li>点「<b>使用二维码配对设备</b>」→ 扫 Mac 屏幕上的配对码
                    （Mac 投屏页 → 「扫码直连」）</li>
              </ol>
              <div class="step">没有扫码入口时：点「使用配对码配对设备」，把手机显示的
                6 位配对码和 IP:端口输入 Mac 投屏页的「无线连接」输入框。</div>
              <div class="step">配过一次后，只要手机的无线调试开关开着，Mac 会自动连上，不再需要扫码。</div>
            </div>
            <div class="card">
              <b>传文件到 Mac</b>
              <a class="go" href="/s/\(transferToken)/">打开文件直传</a>
            </div>
          </section>

          <div class="card">
            <b>扫不到 / 连不上？</b>
            <div class="tip">确认手机和 Mac 连的是<b>同一个 Wi-Fi</b>。公司、酒店路由器常开
              「AP 隔离」会挡住设备互访——改用手机开热点、Mac 加入热点即可。</div>
          </div>

          <footer>Kitnest · 局域网直连</footer>

        <script>
        var ua = navigator.userAgent;
        var isIOS = /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
        document.getElementById(isIOS ? 'ios' : 'android').classList.add('on');
        </script>
        </body>
        </html>
        """
    }

    /// 手机端页面：没有外链资源（无字体/CDN/图标），拖文件或点选都会走同一个上传接口
    private static let indexHTML = """
    <!doctype html>
    <html lang="zh-CN">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
    <meta name="theme-color" content="#f7f7f8">
    <title>Frset 文件直传</title>
    <style>
      :root { color-scheme: light dark; }
      * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
      body { margin:0; padding:18px 16px 40px; background:#f7f7f8; color:#111;
             font:16px/1.5 -apple-system, BlinkMacSystemFont, "PingFang SC", system-ui, sans-serif; }
      @media (prefers-color-scheme: dark) {
        body { background:#0f0f10; color:#f2f2f4; }
        .card { background:#1b1b1d !important; border-color:#2c2c2f !important; }
        .row { border-color:#2c2c2f !important; }
        .muted { color:#9a9aa0 !important; }
      }
      header { text-align:center; margin-bottom:16px; }
      h1 { font-size:19px; margin:0 0 4px; letter-spacing:.2px; }
      .muted { color:#6b6b70; font-size:12.5px; }
      .card { background:#fff; border:1px solid #e6e6e9; border-radius:14px; padding:14px; margin-bottom:14px; }
      .pick { display:block; text-align:center; padding:22px 12px; border-radius:12px;
              border:1.5px dashed #b9b9c0; cursor:pointer; transition:background .15s; }
      .pick:active, .pick.over { background:rgba(0,122,255,.08); border-color:#007aff; }
      .pick b { display:block; font-size:16px; margin-bottom:2px; }
      .pick span { font-size:12.5px; color:#6b6b70; }
      .bar { height:3px; background:rgba(0,0,0,.08); border-radius:2px; overflow:hidden; margin-top:10px; }
      .bar > i { display:block; height:100%; width:0; background:#007aff; transition:width .2s; }
      #status { font-size:12.5px; margin-top:8px; min-height:16px; color:#6b6b70; word-break:break-all; }
      h2 { font-size:13px; margin:0 0 8px; color:#6b6b70; display:flex; align-items:center; gap:8px; font-weight:600; }
      h2 button { margin-left:auto; font-size:12px; padding:4px 10px; border-radius:8px;
                  border:1px solid #d8d8dd; background:transparent; color:inherit; }
      ul { list-style:none; margin:0; padding:0; }
      li { display:flex; align-items:center; gap:10px; padding:10px 2px; border-bottom:1px solid #eee; }
      li:last-child { border-bottom:none; }
      li a { flex:1; min-width:0; text-decoration:none; color:inherit; }
      .n { display:block; font-size:14px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
      .s { display:block; font-size:11.5px; color:#8a8a90; margin-top:2px; }
      .del { border:none; background:transparent; color:#c04a4a; font-size:15px; padding:6px; }
      .empty { color:#8a8a90; font-size:13px; text-align:center; padding:18px 0; border:none; }
      footer { text-align:center; font-size:11px; color:#a0a0a6; margin-top:22px; }
    </style>
    </head>
    <body>
      <header>
        <h1>Frset 文件直传</h1>
        <div class="muted">同一 Wi-Fi · 不经过任何服务器</div>
      </header>

      <div class="card">
        <label class="pick" id="pick">
          <input type="file" id="file" multiple hidden>
          <b>选择照片 / 文件</b>
          <span>上传到这台 Mac 的文件中转</span>
        </label>
        <div class="bar"><i id="bar"></i></div>
        <div id="status"></div>
      </div>

      <div class="card">
        <h2>Mac 上的文件 <button id="refresh">刷新</button></h2>
        <ul id="list"><li class="empty">加载中…</li></ul>
      </div>

      <footer>Frset · 局域网直传</footer>

    <script>
    const $ = (s) => document.querySelector(s);
    const statusEl = $('#status'), barEl = $('#bar'), listEl = $('#list');
    // 「定向接收」模式：Mac 上勾选若干文件后点「扫码直传」，链接带 ?pick=id1,id2 —
    // 手机打开时只显示这几个文件、隐藏上传区，一目了然地接收。
    const PICK = ((location.search.match(/[?&]pick=([^&]*)/) || [,''])[1] || '')
      .split(',').filter(Boolean);
    const isPick = PICK.length > 0;

    function setStatus(text, percent) {
      statusEl.textContent = text || '';
      barEl.style.width = (percent == null ? 0 : Math.max(0, Math.min(100, percent))) + '%';
    }

    if (isPick) {
      const cards = document.querySelectorAll('.card');
      if (cards.length > 0) cards[0].style.display = 'none';   // 上传卡收起来（这页是收文件的）
      document.querySelector('header h1').textContent = '发给你的文件';
      document.querySelector('header .muted').textContent = '点文件名即可下载到手机';
    }

    async function loadList() {
      try {
        const res = await fetch('api/list', { cache: 'no-store' });
        const all = await res.json();
        const items = isPick ? all.filter(i => PICK.indexOf(i.id) >= 0) : all;
        if (!items.length) {
          listEl.innerHTML = '<li class="empty">' + (isPick ? '这些文件已不在 Mac 的中转站里' : '还没有文件') + '</li>';
          return;
        }
        listEl.innerHTML = '';
        for (const item of items) {
          const li = document.createElement('li');
          const a = document.createElement('a');
          a.href = 'dl/' + item.id;
          const name = document.createElement('span'); name.className = 'n'; name.textContent = item.name;
          const meta = document.createElement('span'); meta.className = 's';
          meta.textContent = item.size + ' · ' + item.mode + ' · ' + item.date;
          a.appendChild(name); a.appendChild(meta);
          li.appendChild(a);
          if (!isPick) {
            const del = document.createElement('button'); del.className = 'del'; del.textContent = '✕';
            del.title = '在 Mac 上移出中转';
            del.onclick = async () => {
              if (!confirm('在 Mac 上移出「' + item.name + '」？')) return;
              await fetch('api/delete?id=' + encodeURIComponent(item.id), { method: 'POST' });
              loadList();
            };
            li.appendChild(del);
          }
          listEl.appendChild(li);
        }
      } catch (e) {
        listEl.innerHTML = '<li class="empty">读取失败：' + e + '</li>';
      }
    }

    function upload(files) {
      if (!files || !files.length) return;
      const form = new FormData();
      for (const f of files) form.append('files', f, f.name);
      const xhr = new XMLHttpRequest();
      xhr.open('POST', 'api/upload');
      xhr.upload.onprogress = (e) => {
        if (e.lengthComputable) {
          const pct = Math.round((e.loaded / e.total) * 100);
          setStatus('上传中 ' + pct + '%', pct);
        }
      };
      xhr.onload = () => {
        let ok = false, count = 0, error = '';
        try { const j = JSON.parse(xhr.responseText); ok = xhr.status === 200; count = j.count || 0; error = j.error || ''; }
        catch (_) { }
        setStatus(error ? ('已上传 ' + count + ' 个；失败：' + error) :
          (ok ? ('已上传 ' + count + ' 个文件') : '上传失败（' + xhr.status + '）'), ok ? 100 : 0);
        loadList();
      };
      xhr.onerror = () => setStatus('网络中断，请确认和 Mac 在同一个 Wi-Fi', 0);
      setStatus('准备上传…', 0);
      xhr.send(form);
    }

    $('#file').addEventListener('change', (e) => { upload(e.target.files); e.target.value = ''; });
    $('#refresh').addEventListener('click', loadList);

    const pick = $('#pick');
    ['dragenter', 'dragover'].forEach((t) => pick.addEventListener(t, (e) => {
      e.preventDefault(); pick.classList.add('over');
    }));
    ['dragleave', 'drop'].forEach((t) => pick.addEventListener(t, (e) => {
      e.preventDefault(); pick.classList.remove('over');
    }));
    pick.addEventListener('drop', (e) => {
      if (e.dataTransfer && e.dataTransfer.files) upload(e.dataTransfer.files);
    });

    loadList();
    setInterval(loadList, 5000);
    </script>
    </body>
    </html>
    """
}

// MARK: - multipart/form-data 解析
//
// 只做「取文件部件」这一件事：按 boundary 切段 → 取 Content-Disposition 里的 filename
// → 记录正文在文件里的字节区间。正文不复制到内存，落盘时按区间直接 write(2)。

enum MultipartParser {

    struct Part {
        let name: String
        let offset: Int
        let length: Int
    }

    static func boundary(from contentType: String) -> String? {
        guard contentType.lowercased().hasPrefix("multipart/form-data") else { return nil }
        for segment in contentType.split(separator: ";") {
            let trimmed = segment.trimmingCharacters(in: .whitespaces)
            guard trimmed.lowercased().hasPrefix("boundary=") else { continue }
            var value = String(trimmed.dropFirst("boundary=".count))
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            return value.isEmpty ? nil : value
        }
        return nil
    }

    static func files(in fileURL: URL, boundary: String) -> [Part] {
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return [] }
        return files(in: data, boundary: boundary)
    }

    static func files(in data: Data, boundary: String) -> [Part] {
        let delimiter = Data(("--" + boundary).utf8)
        let crlf2 = Data([13, 10, 13, 10])
        var parts: [Part] = []

        var previousDelimiterEnd: Int?
        var searchStart = data.startIndex
        while let range = data.range(of: delimiter, in: searchStart..<data.endIndex) {
            if let segmentStart = previousDelimiterEnd {
                let segmentEnd = range.lowerBound
                if segmentEnd > segmentStart {
                    // 段内结构：\r\n headers \r\n\r\n body \r\n
                    var start = segmentStart
                    if start + 2 <= segmentEnd, data[start] == 13, data[start + 1] == 10 { start += 2 }
                    if let headerEnd = data.range(of: crlf2, in: start..<segmentEnd) {
                        let headerData = data.subdata(in: start..<headerEnd.lowerBound)
                        let bodyStart = headerEnd.upperBound
                        var bodyEnd = segmentEnd
                        // 去掉分隔符前的 CRLF
                        if bodyEnd - 2 >= bodyStart, data[bodyEnd - 2] == 13, data[bodyEnd - 1] == 10 {
                            bodyEnd -= 2
                        }
                        if bodyEnd < bodyStart { bodyEnd = bodyStart }
                        if let name = filename(fromHeaderData: headerData) {
                            parts.append(Part(name: name, offset: bodyStart, length: bodyEnd - bodyStart))
                        }
                    }
                }
            }
            previousDelimiterEnd = range.upperBound
            searchStart = range.upperBound
        }
        return parts
    }

    private static func filename(fromHeaderData data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: "\r\n") {
            guard line.lowercased().hasPrefix("content-disposition:") else { continue }
            // filename*=UTF-8''xxx 优先，其次 filename="xxx"
            if let starRange = line.range(of: "filename*=") {
                let raw = String(line[starRange.upperBound...])
                let value = raw.split(separator: ";").first.map(String.init) ?? raw
                if let tick = value.range(of: "''") {
                    let encoded = String(value[tick.upperBound...])
                    if let decoded = encoded.removingPercentEncoding { return sanitize(decoded) }
                }
                return sanitize(value)
            }
            if let nameRange = line.range(of: "filename=") {
                var value = String(line[nameRange.upperBound...])
                if let semi = value.firstIndex(of: ";") { value = String(value[..<semi]) }
                value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if value.isEmpty { continue }
                return sanitize(value)
            }
        }
        return nil
    }

    private static func sanitize(_ name: String) -> String {
        let base = (name as NSString).lastPathComponent
        let cleaned = base
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "未命名文件" : String(cleaned.prefix(120))
    }

    /// 把 mapped Data 的某段直接写到目标文件（不复制整段到内存）
    static func write(_ part: Part, from fileURL: URL, to destination: URL) -> Bool {
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return false }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: destination) else { return false }
        defer { try? handle.close() }

        var success = true
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { success = false; return }
            let pointer = base.advanced(by: part.offset)
            var written = 0
            while written < part.length {
                let result = Darwin.write(handle.fileDescriptor,
                                          pointer.advanced(by: written),
                                          part.length - written)
                if result <= 0 { success = false; return }
                written += result
            }
        }
        if !success { try? FileManager.default.removeItem(at: destination) }
        return success
    }
}
