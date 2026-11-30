import AppKit
import SwiftUI

extension Notification.Name {
    /// 显式重开时刷新容量，隐藏窗口不再跟随应用激活读取磁盘。
    static let storageWindowDidShow = Notification.Name("frsetnext.storage.windowDidShow")
    static let storageWindowWillClose = Notification.Name("frsetnext.storage.windowWillClose")
    /// v212 排障深链：按名字下钻到某一层（kitnest://storage?drill=Users）
    static let storageDrillTo = Notification.Name("frsetnext.storage.drillTo")
    /// v212 排障深链：直接打开「让 Agent 清理」弹窗（kitnest://storage?agent=1）
    static let storageOpenAgent = Notification.Name("frsetnext.storage.openAgent")
}

// MARK: - 存储管理窗口（v211）
//
// 布局与交互按截图（Kanso）复刻：
//   顶部：大数字 + 一句说明 + 「重新扫描 / 工作记录 / 设置」；
//   左栏：可清理候选清单（勾选、全选、合计、清理所选）；
//   右栏：气泡地图 + 面包屑下钻 + 选中项详情 / 移到废纸篓。
// 配色全部换成我们自己的设计语言：统一玻璃窗、Theme.accent、Theme.Radius、
// 中性灰阶气泡、11pt 下限字号、Theme.Motion 动效——不引入截图里的米黄色板。
//
// 性能：窗口是单例且**只有点按钮才创建**，创建后才读缓存 / 才扫描；
// 不注册进 AppBootstrap、不参与启动、不常驻定时器。

public final class StorageManagerWindowController: NSWindowController, NSWindowDelegate {

    public static let shared = StorageManagerWindowController()

    private init() {
        let hosting = NSHostingController(rootView: StorageManagerRootView())
        hosting.sizingOptions = []
        let win = NSWindow(contentViewController: hosting)
        win.title = "存储管理"
        win.setContentSize(NSSize(width: 1080, height: 720))
        win.minSize = NSSize(width: 860, height: 560)
        // v268：加 fullSizeContentView——右上工具条要顶到窗口最上沿，
        // 又不能盖住左上红绿灯（红绿灯是 AppKit 控件，仍在最上层）。
        win.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
        win.titleVisibility = .hidden   // v210 同款：避免标题画到最左压住红绿灯
        // v272：重启后第一条 kitnest://storage 深链把窗口开到了非活动 Space，
        // onScreenOnly 窗口列表里根本没有它（实测 02:18:40 深链静默无效）。
        // moveToActiveSpace 保证唤起时窗口落到当前 Space；fullScreenAuxiliary
        // 允许在全屏 Space 上以浮层形式出现。
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.applyOfficialChrome()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    public func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .storageWindowWillClose, object: notification.object)
        DiskLayoutStore.shared.suspend()
        DiskIndexStore.shared.unload()
    }

    public func show(autoScan: Bool = false, drill: String? = nil, openAgent: Bool = false) {
        guard let window else {
            Log.warn("Storage", "show：window 尚未创建，深链无效")
            return
        }
        DiskLayoutStore.shared.resume()
        // 零打扰验证（--no-activate）：只上屏、不激活、不抢 key（截图/录屏用）
        if DebugLaunch.noActivate {
            window.orderFrontRegardless()
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        NotificationCenter.default.post(name: .storageWindowDidShow, object: window)
        let f = window.frame
        Log.info("Storage", "show：\(Int(f.width))x\(Int(f.height)) @\(Int(f.minX)),\(Int(f.minY)) visible=\(window.isVisible)")
        // v211 排障：kitnest://storage?scan=1 —— 无人值守触发一次扫描（验证全盘索引/进度/截断提示）
        if autoScan { DiskIndexStore.shared.rescan() }
        // v212 排障：?drill=Users 下钻一层；?agent=1 直接开「让 Agent 清理」弹窗
        // （无 UI 自动化环境下点不了按钮，只能靠深链到达）
        if let drill {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                NotificationCenter.default.post(name: .storageDrillTo, object: drill)
            }
        }
        if openAgent {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                NotificationCenter.default.post(name: .storageOpenAgent, object: nil)
            }
        }
    }
}

/// v286（2026-11-24 用户定案「液面沿左侧弯曲边界持续延伸到上半部」）：
/// 正文几何的唯一口径——**画布 = 窗口内容整体，跨顶部操作带与主体**。
///
/// v285 的折衷（轮廓缩回地图列、上缘一条水平直线）把「曲面延伸到上半部」
/// 一起砍掉了；v286 恢复用户截图口径，同时不回退 v285 修好的缺陷：
///   ① 曲面 = 整窗画布上的一条 StorageMapShape（顶边有机起伏、左缘在操作带
///      高度内连续弯曲过渡到顶带左缘），作为内容背景层，禁命中；
///   ② 顶部操作带（容量摘要 + 右上工具条）是画布前景层，可与曲面视觉重叠，
///      点击/文字区域不被图块覆盖（图块只从芯片行下方开始）；
///   ③ 前景导航（查看/面包屑）改为浮在曲面上的芯片行，不再用整条不透明
///      玻璃横条把曲面上半段截断；
///   ④ 左清单仍是稳定列宽玻璃卡片，左缘以下边界全程 ≥ 地图列左缘，绝不咬清单；
///   ⑤ 图块面积仍按真实字节分配（数据口径不变）；图块裁切/命中/手势/Voronoi
///      外轮廓全部由 StorageSurfaceGeometry 推导，共享同一坐标变换。
/// 全部父子布局 + PreferenceKey 实测驱动：无负 offset、无逐行截断、无魔法数拼接。
struct StorageBodyLayout {
    /// 整窗内容画布（标题栏安全区以下、窗内边距以内，含顶部操作带）。
    let region: CGSize
    /// 清单列与地图列之间的呼吸缝。
    var seam: CGFloat = 12
    /// 清单列宽占比（真实列宽）。
    var listRatio: CGFloat = 0.40
    /// 顶部操作带实测高度（header 的 PreferenceKey 回填；默认按无提示行的典型值兜底）。
    /// 兜底取**偏小**的典型值：实测更大时曲面过渡终点下移是安全的（不会咬清单）；
    /// 反向（兜底偏大）会让过渡段扫进清单卡片顶行。
    var headerHeight: CGFloat = StorageBodyLayout.defaultHeaderHeight
    static let defaultHeaderHeight: CGFloat = 96
    /// 前景导航芯片行总高（查看行 31 + 面包屑行 33，行高沿用 v285 真实行）。
    var chipHeight: CGFloat = 64

    /// 红绿灯安全区（fullSizeContentView）：header 顶 padding 与曲面顶边共同引用，
    /// 避免两处各写一个数导致漂移。
    static let safeTop: CGFloat = 28

    var listWidth: CGFloat { max(250, min(430, region.width * listRatio)) }
    var mapWidth: CGFloat { max(320, region.width - listWidth - seam) }
    /// 地图列左缘 = 曲面下段左缘（边界在操作带以下绝不到达更左边）。
    var mapLeft: CGFloat { listWidth + seam }
    /// 曲面顶边基线：贴近窗口上沿（顶带从画布中线开始，不碰左侧红绿灯）。
    var surfaceTop: CGFloat { 10 }
    /// 顶带左缘：曲面上半部延伸到画布中线（与用户参考图口径一致）。
    var crestLeft: CGFloat { region.width * 0.5 }
    /// 图块画布：顶部操作带以下、地图列整高（右列不再被 navHeight 限死）。
    var tileFrame: CGRect {
        CGRect(x: mapLeft, y: headerHeight,
               width: mapWidth, height: max(150, region.height - headerHeight))
    }
    /// 单一几何事实，供背景/图块/手势/悬停共享。
    var geometry: StorageSurfaceGeometry {
        StorageSurfaceGeometry(canvas: region, surfaceTop: surfaceTop,
                               crestLeft: crestLeft, sweepEnd: headerHeight,
                               tileFrame: tileFrame, contentTop: chipHeight)
    }
}

private struct StorageSwipeRegion: NSViewRepresentable {
    let enabled: Bool
    /// 图块画布上沿（画布局部坐标）：前景导航芯片行不算手势区，
    /// 从那里起手的横滑不能吃掉控件自己的操作。
    let hitTop: CGFloat
    /// v286：整窗画布几何——命中轮廓由 StorageMapShape 统一推导。
    let geometry: StorageSurfaceGeometry
    let onNavigate: (Int) -> Void

    func makeNSView(context: Context) -> SwipeView {
        SwipeView(hitTop: hitTop, geometry: geometry, onNavigate: onNavigate)
    }

    func updateNSView(_ nsView: SwipeView, context: Context) {
        nsView.enabled = enabled
        nsView.hitTop = hitTop
        nsView.geometry = geometry
        nsView.onNavigate = onNavigate
        nsView.refreshHitPathIfNeeded()
    }

    final class SwipeView: NSView {
        private enum Axis { case pending, horizontal, vertical }

        /// 一次手势累计到多少 pt 才切一层。28 = 轻扫（约 1/3 掌幅）即可触发，
        /// 又不至于把「斜着滚一下」误判成导航。
        static let navigateThreshold: CGFloat = 28

        var enabled = true {
            didSet { if !enabled { resetGesture() } }
        }
        var hitTop: CGFloat = 0 {
            didSet { if hitTop != oldValue { hitBounds = .zero } }
        }
        var geometry: StorageSurfaceGeometry = StorageSurfaceGeometry() {
            didSet { if geometry != oldValue { hitBounds = .zero } }
        }
        /// 命中路径对应的几何（只有它或 bounds 变了才重算，
        /// 不再每次滚动事件都做一次 CGPath 布尔运算）。
        private var hitGeometry: StorageSurfaceGeometry?
        var onNavigate: (Int) -> Void
        private var swipeMonitor: Any?
        private var delta = CGSize.zero
        private var swipeDidNavigate = false
        private var swipeAxis: Axis?
        private var lastEventAt: TimeInterval = 0
        private var hitPath = Path()
        private var hitBounds = CGRect.zero

    init(hitTop: CGFloat, geometry: StorageSurfaceGeometry, onNavigate: @escaping (Int) -> Void) {
        self.hitTop = hitTop
        self.geometry = geometry
        self.onNavigate = onNavigate
        super.init(frame: .zero)
    }

        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let swipeMonitor {
                NSEvent.removeMonitor(swipeMonitor)
                self.swipeMonitor = nil
            }
            if window != nil { installSwipeMonitor() }
        }

        /// 命中的是**图块画布**那一段外轮廓（不含顶部导航芯片行）。
        /// 轮廓与 SwiftUI 绘制共用 StorageMapShape（同一 StorageSurfaceGeometry），
        /// 窗口缩放后重算；左侧候选清单与轮廓互不重叠，竖向滚动不会被吞。
        func refreshHitPathIfNeeded() {
            guard bounds.width > 0, bounds.height > 0,
                  bounds != hitBounds || hitGeometry != geometry else { return }
            hitBounds = bounds
            hitGeometry = geometry
            let blob = StorageMapShape(geometry: geometry).path(in: bounds)
            let top = min(max(hitTop, 0), max(0, bounds.height - 1))
            let canvas = CGRect(x: bounds.minX, y: bounds.minY + top,
                                width: bounds.width, height: bounds.height - top)
            hitPath = Path(blob.cgPath.intersection(CGPath(rect: canvas, transform: nil)))
        }

        private func resetGesture() {
            delta = .zero
            swipeDidNavigate = false
            swipeAxis = nil
        }

        private func installSwipeMonitor() {
            swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.enabled, let window = self.window, window.isVisible,
                      event.window === window, event.momentumPhase.isEmpty else { return event }
                self.refreshHitPathIfNeeded()
                let now = ProcessInfo.processInfo.systemUptime
                // v266：兼容两类输入。触控板带 phase；鼠标横向滚轮 / 部分驱动没有 phase，
                // 用 260ms 静默当作新手势起点——旧实现只认 phase，这类设备完全划不动。
                let phaseStart = event.phase.contains(.began) || event.phase.contains(.mayBegin)
                let idleStart = event.phase.isEmpty && now - self.lastEventAt > 0.26
                if phaseStart || idleStart {
                    self.resetGesture()
                    let location = self.convert(event.locationInWindow, from: nil)
                    self.swipeAxis = self.hitPath.contains(location) ? .pending : nil
                }
                self.lastEventAt = now
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    let handled = self.swipeAxis == .horizontal
                    self.resetGesture()
                    return handled ? nil : event
                }
                guard let axis = self.swipeAxis, axis != .vertical else { return event }
                if self.swipeDidNavigate { return nil }
                // 方向（2026-11-23 复核关系）：
                //  · NSEvent 的 scrollingDeltaX 在系统「自然滚动」下与手指方向相反，
                //    此时 isDirectionInvertedFromDevice = true；乘 -1 还原成**手指方向**。
                //    自然滚动关掉时该值为 false，不做补偿。
                //  · 还原后 > 0 = 手指向左。需求「两指左滑 = 返回上一目录」，
                //    所以 > 0 交给 navigateHistory(-1)（-1 = 历史游标后退 = 返回）。
                let rawX = event.scrollingDeltaX
                let fingerDeltaX = rawX * (event.isDirectionInvertedFromDevice ? -1 : 1)
                self.delta.width += fingerDeltaX
                self.delta.height += event.scrollingDeltaY
                let dx = abs(self.delta.width)
                let dy = abs(self.delta.height)
                if axis == .pending {
                    guard max(dx, dy) >= 8 else { return event }
                    self.swipeAxis = dx > dy * 1.2 ? .horizontal : .vertical
                    guard self.swipeAxis == .horizontal else { return event }
                }
                // 一次手势只跳一层：命中后吞掉本手势余下事件（含回扫方向），
                // 松开后新起一次手势才继续 —— 「连续往返」仍逐层跟手，但不会一跳多级。
                // v267：阈值 32→28pt，轻扫更容易触发，轴判定仍要求横向占比 1.2 倍。
                if dx >= Self.navigateThreshold {
                    self.swipeDidNavigate = true
                    let accumulated = self.delta.width
                    self.delta = .zero
                    let direction = accumulated > 0 ? -1 : 1
                    // 实测凭据：这一行把「手指方向 / rawX / 自然滚动」写进日志，
                    // 真机上划一次就能核对方向是否与提示一致。
                    Log.info("Storage", String(format: "手势导航：%@（手指%@ rawX=%.1f 反向=%@ 累计%.0fpt）",
                                               direction < 0 ? "返回" : "前进",
                                               accumulated > 0 ? "左" : "右",
                                               rawX,
                                               event.isDirectionInvertedFromDevice ? "是" : "否",
                                               accumulated))
                    self.onNavigate(direction)
                }
                return nil
            }
        }

        deinit {
            if let swipeMonitor { NSEvent.removeMonitor(swipeMonitor) }
        }
    }
}

// MARK: - 根视图

/// v286：header 高度实测。曲面上段过渡终点（sweepEnd）必须等于真实操作带高度，
/// 否则窗口内容增减（授权提示行出现/消失）会让曲线终点和清单卡顶错位。
private struct HeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = StorageBodyLayout.defaultHeaderHeight
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct HeaderHeightMeter: View {
    var body: some View {
        GeometryReader { g in
            Color.clear.preference(key: HeaderHeightKey.self, value: g.size.height)
        }
    }
}

struct StorageManagerRootView: View {

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var store = DiskIndexStore.shared
    @Stored private var isWindowVisible = true
    /// v286：顶部操作带实测高度（PreferenceKey 回填）。曲面左缘的「上段→下段」
    /// 过渡终点 = 这个高度；不写死像素，header 内容增减（如授权提示行）自动跟随。
    @Stored private var headerHeight: CGFloat = StorageBodyLayout.defaultHeaderHeight
    /// 每次实际进入的目录路径；游标两侧分别是返回、前进记录。
    @Stored private var directoryHistory: [[DiskNode]] = [[]]
    @Stored private var historyIndex = 0
    @Stored private var mapMotion: (anchor: UnitPoint, offset: CGFloat) = (.center, 0)
    /// v267：果冻系数。1 = 原状；切层瞬间压到 0.965（纵向 1.035）再弹回。
    /// 本工程 @State 宏不可用（SwiftUIMacros 缺失），按项目约定用 @Stored 兼容层。
    @Stored private var jelly: CGFloat = 1
    private var stack: [DiskNode] { directoryHistory[historyIndex] }
    @Stored private var selectedPaths: Set<String> = []
    @Stored private var detailNode: DiskNode?
    @Stored private var showDataCategories = false
    @Stored private var showRecords = false
    @Stored private var showSettings = false
    @Stored private var confirmTrash = false
    @Stored private var pendingTrash: [String] = []
    /// 让 Agent 清理：预览当前索引后复制提示词。
    @Stored private var showAgentSheet = false
    /// 深链下钻的待办：窗口刚显示时缓存可能还没读完（snapshot 为 nil），先记下来
    @Stored private var pendingDrill: String?

    private var currentNode: DiskNode? {
        guard store.snapshot != nil else { return nil }
        if showDataCategories, let snap = store.snapshot {
            return DiskNode(path: "disk-categories", name: "系统数据分类", isDirectory: true,
                            size: snap.totalBytes, ownSize: 0, foldedCount: 0,
                            children: snap.dataCategories.map { $0.node }, isAggregate: true)
        }
        return stack.last ?? store.snapshot?.root
    }

    @Stored private var diskFreeBytes: Int64?
    @Stored private var volumeUsedBytes: Int64?
    @Stored private var hasFullDiskAccess = false

    private var candidates: [CleanupCandidate] { store.candidates() }

    private var selectedBytes: Int64 {
        DiskIndexStore.independentPaths(Array(selectedPaths)).reduce(Int64(0)) {
            $0 + (DiskIndexStore.findNode(store.snapshot?.root, path: $1)?.size ?? 0)
        }
    }

    /// 全部可清理项合计（大数字主指标——用户点开面板最想知道的就是「能腾出多少」）
    private var cleanableBytes: Int64 {
        candidates.reduce(Int64(0)) { $0 + $1.node.size }
    }

    /// 其中「确认后清理」的部分（常见缓存）
    private var safeBytes: Int64 {
        candidates.filter { $0.safe }.reduce(Int64(0)) { $0 + $1.node.size }
    }

    /// 磁盘整体已用（对比索引量用：两者差额来自系统卷 / TCC 保护目录 / APFS 快照）
    /// 磁盘「已用」字节数。
    ///
    /// 必须走数据卷 + `f_bfree`，两个坑（v264 实测）：
    /// 1. `attributesOfFileSystem(forPath: "/")` 的 systemSize−systemFreeSize
    ///    用的是 `f_bavail`，会把 33GB 系统保留空间算成已用，导致覆盖率凭空少 14%；
    /// 2. `/` 是只读系统卷（13GB），用户文件全在 `/System/Volumes/Data`。
    private func refreshDiskSpace() {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        diskFreeBytes = (attrs?[.systemFreeSize] as? NSNumber)?.int64Value
        hasFullDiskAccess = DiskScanScope.hasFullDiskAccess
        var s = statfs()
        guard statfs("/System/Volumes/Data", &s) == 0 else {
            // 老系统没有独立数据卷时退回 dome 口径
            if let a = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
               let total = (a[.systemSize] as? NSNumber)?.int64Value,
               let free = (a[.systemFreeSize] as? NSNumber)?.int64Value,
               total > free {
                volumeUsedBytes = total - free
            } else {
                volumeUsedBytes = nil
            }
            return
        }
        let total = Int64(s.f_blocks) * Int64(s.f_bsize)
        let free = Int64(s.f_bfree) * Int64(s.f_bsize)
        volumeUsedBytes = total > free ? total - free : nil
    }

    /// 覆盖度状态行（v264）。
    ///
    /// 用户原话：「它的那个清理的索引是不完整，就是没有索引到全盘，整个盘」。
    /// 光写「跳过 N 处不可读路径」看不出差多少，所以这里直接把
    /// **索引量 / 整盘已用** 并排摊开——差多少一眼就知道。
    private func statusLine(_ snap: DiskIndexSnapshot) -> String {
        var s = "\(DiskScanScope(rawValue: snap.scope)?.title ?? snap.scope) · \(StorageFormat.date(snap.scannedAt)) 扫描 · "
        s += snap.nodeCount >= 10_000
            ? "\(snap.nodeCount / 10_000) 万节点"
            : "\(snap.nodeCount) 个节点"
        if let used = volumeUsedBytes, used > 0 {
            s += " · 已索引 \(StorageFormat.shortBytes(snap.totalBytes))"
                + " / 整盘已用 \(StorageFormat.shortBytes(used))"
        }
        if snap.truncated == true {
            s += " · 已达 \(DiskIndexScanner.maxNodes) 节点上限"
        }
        return s
    }

    private var coverageHelp: String {
        guard let snap = store.snapshot else { return "尚未建立索引" }
        var lines = [
            "扫描根路径：\(snap.rootPath)（含隐藏目录）",
            "最多 \(DiskIndexScanner.maxDepth) 层、\(DiskIndexScanner.maxNodes) 个扫描条目；每目录保留最大 \(DiskIndexScanner.childrenPerDirectory) 项。",
            "沿用磁盘块占用口径；未读取或未索引的内容不补算字节。",
            "已跳过 \(snap.skippedCount) 处，含排除路径、符号链接和读取失败。",
            "APFS 快照与文件系统元数据不计入目录索引。",
        ]
        if !snap.excludedPaths.isEmpty {
            lines.append("本次排除目录及其后代：\n" + snap.excludedPaths.joined(separator: "\n"))
        }
        return lines.joined(separator: "\n")
    }

    private func openFullDiskAccessSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        if let url { NSWorkspace.shared.open(url) }
    }

    /// 索引换代后的状态收拢（v285 抽出独立函数，打断 body 修饰链的类型检查压力）。
    private func handleIndexRevisionChange() {
        guard isWindowVisible else { return }
        refreshDiskSpace()
        directoryHistory = directoryHistory.map { path in
            path.compactMap { refreshedNavigationNode($0) }
        }
        selectedPaths = Set(selectedPaths.filter {
            DiskIndexStore.findNode(store.snapshot?.root, path: $0)?.isAggregate == false
        })
        if let d = detailNode {
            detailNode = store.snapshot?.dataCategories.first(where: { $0.id == d.id })?.node
                ?? refreshedNavigationNode(d)
        }
        if let name = pendingDrill,
           let root = store.snapshot?.root,
           let target = root.children.first(where: { $0.name == name }) {
            navigate(to: [target])
            pendingDrill = nil
        }
    }

    /// v286：曲面背景层（整条异形外轮廓底衬 + 1pt 描边）。
    /// 统一视觉路径的唯一绘制点；禁命中——前景控件/文字永远优先。
    private func surfaceBackdrop(_ layout: StorageBodyLayout) -> some View {
        StorageMapShape(geometry: layout.geometry)
            .fill(Color.primary.opacity(0.03))
            .overlay {
                StorageMapShape(geometry: layout.geometry)
                    .stroke(Theme.accent.opacity(0.42), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .allowsHitTesting(false)
    }

    /// v286：主体两列（清单 + 地图列），从顶部操作带以下铺到窗底。
    private func bodyColumns(_ layout: StorageBodyLayout, regionHeight: CGFloat) -> some View {
        HStack(alignment: .top, spacing: layout.seam) {
            // 区④：清理清单（稳定列宽；行宽不再按轮廓截断）
            VStack(alignment: .leading, spacing: 8) {
                candidateControls
                leftPane()
            }
            .frame(width: layout.listWidth, height: regionHeight - layout.headerHeight)
            .glassCard(radius: Theme.Radius.card)

            // 区⑤：地图列（图块 + 前景导航芯片 + 底部详情共享画布）
            rightPane(layout)
                .frame(width: layout.mapWidth,
                       height: regionHeight - layout.headerHeight)
        }
        .padding(.top, layout.headerHeight)
    }

    var body: some View {
        ZStack {
            if isWindowVisible {
                GeometryReader { region in
                    // v286：整窗内容 = 一块共享画布。曲面是背景层，顶部操作带是前景层，
                    // 左清单 / 地图列从操作带以下铺到窗底——液面不再被导航行截成矩形。
                    let layout = StorageBodyLayout(region: region.size, headerHeight: headerHeight)
                    ZStack(alignment: .topLeading) {
                        surfaceBackdrop(layout)
                        bodyColumns(layout, regionHeight: region.size.height)
                            .frame(width: region.size.width, height: region.size.height, alignment: .topLeading)
                            .coordinateSpace(name: "storageCanvas")
                        // z2 顶部操作带（前景）：容量摘要上移、右上按钮靠上一字排齐；
                        // 与曲面视觉重叠（曲面是 3% 底衬），文字与点击区域不被图块覆盖。
                        header
                            .fixedSize(horizontal: false, vertical: true)
                            .background(HeaderHeightMeter())
                    }
                    // 2026-11-24 v293：只接受「有意义且真的变了」的实测高度。
                    // 窗口关闭 / 布局归零时 HeaderHeightMeter 会报 0（或抖动小数），
                    // 无条件回写 @State 会再触发一次 body → 再测一次 → 关窗期间反复布局。
                    .onPreferenceChange(HeaderHeightKey.self) { measured in
                        guard isWindowVisible, measured > 1, abs(measured - headerHeight) > 0.5 else { return }
                        headerHeight = measured
                    }
                }
                // 2026-11-23 实测（存储录屏）：地图画布高度原来正好顶到窗口底边，
                // 最下一排图块/标签被 .clipped() 切掉。留 10pt 底沟，让有机轮廓完整收在窗内。
                .padding(.bottom, 10)
                .clipped()
            }
        }
        .onAppear {
            guard isWindowVisible else { return }
            refreshDiskSpace()
            store.loadIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard isWindowVisible, StorageManagerWindowController.shared.window?.isVisible == true else { return }
            refreshDiskSpace()
        }
        .onReceive(NotificationCenter.default.publisher(for: .storageWindowDidShow)) { _ in
            isWindowVisible = true
            if store.snapshot != nil { handleIndexRevisionChange() }
            else { refreshDiskSpace() }
            store.loadIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .storageWindowWillClose)) { _ in
            isWindowVisible = false
            directoryHistory = directoryHistory.map { $0.map(navigationReference) }
            detailNode = detailNode.map(navigationReference)
        }
        .onReceive(NotificationCenter.default.publisher(for: .storageDrillTo)) { note in
            guard let name = note.object as? String else { return }
            // v213 实测：深链在窗口刚建好时到达，onAppear 里的缓存读取是异步的，
            // 此时 snapshot 往往还是 nil，直接 return 会导致 drill 静默失效。
            // 有快照就立刻下钻，没有就挂起，等 snapshot 到位再执行。
            if isWindowVisible, let root = store.snapshot?.root,
               let target = root.children.first(where: { $0.name == name }) {
                navigate(to: [target])
                pendingDrill = nil
            } else {
                pendingDrill = name
            }
        }
        // 隐藏时立即消费卸载通知，避免 onChange 延到重开后清掉轻量导航。
        .onReceive(store.$indexRevision) { _ in
            handleIndexRevisionChange()
        }
        .onReceive(NotificationCenter.default.publisher(for: .storageOpenAgent)) { _ in
            if isWindowVisible { showAgentSheet = true }
        }
        .onChange(of: store.scope) { _ in
            directoryHistory = [[]]
            historyIndex = 0
            detailNode = nil
        }
        .onChange(of: stack.last?.id) { _ in
            if isWindowVisible { detailNode = nil }
        }
        .onChange(of: showDataCategories) { _ in detailNode = nil }
        .onExitCommand {
            if store.isScanning { store.cancelScan() }
            else if showAgentSheet { showAgentSheet = false }
            else if showSettings { showSettings = false }
            else if showRecords { showRecords = false }
            else if detailNode != nil { detailNode = nil }
            else if showDataCategories { showDataCategories = false }
            else if historyIndex > 0 { navigateHistory(by: -1) }
            else { StorageManagerWindowController.shared.close() }
        }
        .alert("移到废纸篓？", isPresented: $confirmTrash) {
            Button("取消", role: .cancel) { pendingTrash = [] }
            Button("移到废纸篓", role: .destructive) { performTrash() }
        } message: {
            Text("将 \(pendingTrash.count) 项移到废纸篓（可从废纸篓恢复）。\n合计 \(StorageFormat.bytes(selectedBytesForPending()))")
        }
        .sheet(isPresented: $showRecords) { recordsSheet }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showAgentSheet) { agentSheet }
        .overlay {
            if isWindowVisible && store.isScanning { scanningOverlay }
        }
    }

    // MARK: 顶部（大数字 + 说明 + 工具条）

    private var header: some View {
        // 区①②③：padding.top 28 让出红绿灯安全区；左容量概况、右工具条
        // 同一 HStack 真对齐（工具条与大数字行共基线），不再用 offset(y:-20) 凑。
        // 未授权提示只占左侧纵列，右侧工具条不受挤压。
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                // 第一视觉层：能腾多少（主指标）+ 三个占用口径并排（辅助层级）。
                // 三个口径语义严格区分：已索引=本次索引字节；整盘已用=数据卷实际占用；
                // 磁盘可用=APFS 可用。不混为一谈（各有 help 说明）。
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(StorageFormat.shortBytes(cleanableBytes))
                            .font(.system(size: 38, weight: .light).monospacedDigit())
                        Text("清理候选")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    miniStat("已索引", store.snapshot?.totalBytes,
                             help: "本次索引覆盖的字节（区别于整盘实际已用）")
                    miniStat("整盘已用", volumeUsedBytes,
                             help: "数据卷实际占用，含索引未覆盖的系统卷 / TCC 保护目录")
                    miniStat("磁盘可用", diskFreeBytes,
                             help: "APFS 可用空间")
                    Spacer(minLength: 8)
                }
                if let snap = store.snapshot {
                    Text(statusLine(snap))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .help(coverageHelp)
                } else {
                    Text("尚未建立索引 · 点右上「建立索引」开始，结果保存在本地，平时不占资源")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiaryText)
                }
                if !hasFullDiskAccess {
                    HStack(spacing: 6) {
                        Text("未获完全磁盘访问权限：沙盒容器 / 邮件 / 照片 / 信息未计入")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiaryText)
                            .lineLimit(2)
                        Button("去授权") { openFullDiskAccessSettings() }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .help("在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」里勾上 Kitnest，"
                                  + "回来点「重新扫描」即可补全")
                    }
                }
            }
            Spacer(minLength: 12)
            // 区③：右上工具条。三个按钮共基线；与大数字行对齐（.top 对齐 + 首行视觉居中）。
            HStack(spacing: 6) {
                toolbarButton("arrow.clockwise", store.snapshot == nil ? "建立索引" : "重新扫描") { store.rescan() }
                    .disabled(store.isScanning)
                toolbarButton("clock.arrow.circlepath", "工作记录") { showRecords = true }
                toolbarButton("gearshape", "设置") { showSettings = true }
            }
            .fixedSize()
            .padding(.top, 6)   // 与 38pt 大数字行视觉居中的真实内边距
        }
        .padding(.top, StorageBodyLayout.safeTop)  // 区①：红黄绿系统安全区（fullSizeContentView）
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .padding(.bottom, 4)
    }

    /// 顶部第一层的并排小指标（标签在上、数值在下，等宽数字对齐）。
    private func miniStat(_ title: String, _ bytes: Int64?, help: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiaryText)
            Text(bytes.map { StorageFormat.shortBytes($0) } ?? "—")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
        }
        .help(help)
    }

    private func toolbarButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 14)
                Text(title).font(.system(size: 11.5, weight: .medium))
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .glassCard(radius: Theme.Radius.control)
        }
        .buttonStyle(.borderless)
        .help(title)
    }

    // MARK: 左栏（可清理清单）

    private var candidateControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("清理候选 · \(candidates.count) 项")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                // 空清单不显示全选（否则一个 0 项也会显示「取消全选」，像是已选中了东西）
                if !candidates.isEmpty {
                    let all = Set(candidates.map { $0.id })
                    Button(all.isSubset(of: selectedPaths) ? "取消全选" : "全选") {
                        if all.isSubset(of: selectedPaths) { selectedPaths.subtract(all) }
                        else { selectedPaths.formUnion(all) }
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("已选 \(DiskIndexStore.independentPaths(Array(selectedPaths)).count) 项")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .help("父目录包含的子项只计一次")
                    Spacer()
                    Text(StorageFormat.bytes(selectedBytes))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                }

                HStack(spacing: 8) {
                    // v212：不替用户做删除决策——生成提示词交给本地 Agent 判断
                    Button {
                        showAgentSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 10.5))
                            Text("让 Agent 清理")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Capsule(style: .continuous).fill(Theme.accent.opacity(0.10)))
                        .overlay(Capsule(style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.22), lineWidth: 0.8))
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(store.snapshot == nil)
                    .help("把本次扫描明细整理成提示词，复制后粘给你本地的 Agent（Codex / Claude Code 等），由它判断怎么清")

                    Button {
                        pendingTrash = DiskIndexStore.independentPaths(Array(selectedPaths))
                        confirmTrash = true
                    } label: {
                        Text("移到废纸篓")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(Capsule(style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(selectedPaths.isEmpty)
                    .opacity(selectedPaths.isEmpty ? 0.45 : 1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))

            Divider()
        }
    }

    /// v268：outline 直接传「seam 轮廓」的采样点，行右界与遮罩同源。
    private func leftPane() -> some View {
        // v285：行宽 = 列宽（稳定）。旧版按液面轮廓逐行截断（candidateWidth），
        // 文字被「锯齿」边缘切碎（ew-api/web/node_modules 这类截断），
        // 有机轮廓不再侵入清单控件区——只活在地图列自己的坐标里。
        VStack(alignment: .leading, spacing: 0) {
            if candidates.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.tertiaryText)
                    Text(store.snapshot == nil ? "尚未建立索引" : "没有发现明显的缓存目录")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(candidates) { c in
                            StorageCandidateRow(candidate: c, compact: false,
                                                isSelected: selectedPaths.contains(c.id)) {
                                if selectedPaths.contains(c.id) { selectedPaths.remove(c.id) }
                                else { selectedPaths.insert(c.id) }
                            }
                            .frame(height: 44)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
            }
        }
    }

    // MARK: 地图列前景导航（v286：芯片浮层，不再整条玻璃横条截断曲面）

    /// v286：目录操作区从「导航条真实行」改为浮在曲面上的前景芯片行。
    /// 行高（31/33）沿用 v285 真实行；容器不再铺玻璃底——液面从芯片之间
    /// 连续穿过，上半段不再被一条不透明矩形拦腰截断。
    /// 图块画布用 `contentTop = chipHeight` 避让本行，点击/文字区域不被图块覆盖。
    private var mapControls: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Picker("查看", selection: $showDataCategories) {
                    Text("目录").tag(false)
                    Text("系统数据分类").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 120)
                if !showDataCategories {
                    Text("两指左滑返回 · 右滑前进")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("在液态图上横滑：一次手势只切一层，连续往返逐层跟手；竖向滚动不会触发")
                }
                Spacer(minLength: 4)
                if let node = currentNode {
                    Text(StorageFormat.bytes(node.size))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help(showDataCategories ? "面积按分类占用显示"
                              : "面积按实际占用显示，单文件从 100 MB 起索引")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 31)

            HStack(spacing: 6) {
                if showDataCategories {
                    Menu("分类") {
                        ForEach(store.snapshot?.dataCategories ?? []) { category in
                            Button("\(category.kind.title) · \(StorageFormat.bytes(category.bytes))") {
                                detailNode = category.node
                            }
                        }
                    }
                    .controlSize(.small)
                    Text("选择分类查看目录与范围")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach([-1, 1], id: \.self) { direction in
                        let enabled = directoryHistory.indices.contains(historyIndex + direction)
                        Button {
                            navigateHistory(by: direction)
                        } label: {
                            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(enabled ? Theme.accent : Theme.tertiaryText)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.primary.opacity(enabled ? 0.08 : 0.03)))
                        }
                        .buttonStyle(.plain)
                        .disabled(!enabled)
                        .help(direction < 0 ? "返回上一目录（Esc / 两指左滑）" : "前进到下一目录（两指右滑）")
                        .keyboardShortcut(direction < 0 ? "[" : "]", modifiers: .command)
                    }

                    Button {
                        navigate(to: [])
                    } label: {
                        Text("根")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(stack.isEmpty ? .secondary : Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Theme.cardFill.opacity(0.9)))
                    }
                    .buttonStyle(.plain)
                    .disabled(stack.isEmpty)

                    ForEach(Array(stack.enumerated()), id: \.offset) { entry in
                        let idx = entry.offset
                        let node = entry.element
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.tertiaryText)
                        Button {
                            navigate(to: Array(stack.prefix(idx + 1)))
                        } label: {
                            Text(node.name)
                                .font(.system(size: 11, weight: idx == stack.count - 1 ? .medium : .regular))
                                .foregroundStyle(idx == stack.count - 1 ? .secondary : Theme.accent)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Theme.cardFill.opacity(0.9)))
                        }
                        .buttonStyle(.plain)
                        .help(node.path)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 33)
        }
    }

    // MARK: 正文画布（图形、清单遮罩和手势共用局部坐标）

    /// v286：地图列 = 一块从顶部操作带以下铺到窗底的画布。
    /// 前景导航芯片浮在曲面上（不再用整条不透明玻璃横条截断液面上半段），
    /// 图块从芯片行下方开始；底部详情浮层不变。
    private func rightPane(_ layout: StorageBodyLayout) -> some View {
        GeometryReader { pane in
            ZStack(alignment: .topLeading) {
                if showDataCategories, let issue = store.snapshot?.categorySummaryIssue {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 24))
                            .foregroundStyle(Theme.tertiaryText)
                        Text("系统数据分类暂不可用")
                            .font(.system(size: 12, weight: .medium))
                        Text(issue)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text("现有目录索引仍可在“目录”视图查看。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Button("重新扫描") { store.rescan() }
                            .controlSize(.small)
                            .disabled(store.isScanning)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let node = currentNode {
                    StorageTreemap(node: node, selectedID: detailNode?.id,
                                   onDrill: { child, origin in
                                       if showDataCategories { detailNode = child }
                                       else { navigate(to: stack + [child], origin: origin) }
                                   },
                                   onSelect: { detailNode = detailNode?.id == $0.id ? nil : $0 },
                                   onBack: {
                                       if detailNode != nil { detailNode = nil }
                                       else if !showDataCategories { navigateHistory(by: -1) }
                                   },
                                   freeSpace: !showDataCategories && stack.isEmpty ? diskFreeBytes : nil,
                                   indexRevision: store.indexRevision,
                                   contentTop: layout.chipHeight,
                                   geometry: layout.geometry)
                        .id(node.id)
                        // v266：Q 弹。旧版 0.82→1 的 springBouncy 太短，像淡入；
                        // 现在从被点块的中心涨开（0.55），回弹更慢更明显，
                        // 退场同时缩到 0.94 —— 连续往返时看得出「液态收拢再鼓起来」。
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.55, anchor: mapMotion.anchor)
                                .combined(with: .offset(x: mapMotion.offset))
                                .combined(with: .opacity),
                            removal: .scale(scale: 0.94, anchor: mapMotion.anchor)
                                .combined(with: .opacity)))
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "externaldrive")
                            .font(.system(size: 28))
                            .foregroundStyle(Theme.tertiaryText)
                        Text("索引不会在后台偷偷跑")
                            .font(.system(size: 12, weight: .medium))
                        Text("点下面的按钮才开始扫描；结果会写进本地缓存，下次打开直接读。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Button("建立索引") { store.rescan() }
                            .controlSize(.small)
                            .disabled(store.isScanning)
                    }
                    .padding(.leading, pane.size.width * 0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(StorageMapShape(geometry: layout.geometry)
                        .fill(Color.primary.opacity(0.03)))
                }
                // 前景导航芯片行：浮在曲面上半段，图块从它下方开始（contentTop 避让）
                mapControls
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(spacing: 0) {

            Spacer(minLength: 8)

            if let d = detailNode {
                if let category = store.snapshot?.dataCategories.first(where: { $0.id == d.id }) {
                    categoryDetail(category)
                        .padding(.leading, 12)
                        .padding(.trailing, 12)
                        .padding(.bottom, 12)
                } else {
                VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(d.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                        .help(d.name)
                    Spacer()
                    Text(StorageFormat.bytes(d.size))
                        .font(.system(size: 11).monospacedDigit())
                    if !d.isAggregate {
                    Button(selectedPaths.contains(d.path) ? "取消选择" : "加入所选") {
                        if selectedPaths.contains(d.path) { selectedPaths.remove(d.path) }
                        else { selectedPaths.insert(d.path) }
                    }
                    .controlSize(.small)
                    Button("在 Finder 显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: d.path)])
                    }
                    .controlSize(.small)
                    Button("移到废纸篓") {
                        pendingTrash = [d.path]
                        confirmTrash = true
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    }
                    Button { detailNode = nil } label: {
                        Image(systemName: "xmark")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("关闭文件详情")
                }
                if d.isAggregate {
                    Text("聚合占用，仅供查看").font(.system(size: 11))
                        .foregroundStyle(Theme.tertiaryText)
                } else {
                    ScrollView {
                        Text(d.path).font(.system(size: 11))
                            .foregroundStyle(Theme.tertiaryText)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 32)
                }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .padding(.leading, 12)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
                }
            }
            }
            .animation(reduceMotion ? nil : Theme.Motion.fast, value: detailNode?.id)
            }
            // 手势区 = 整块图布减去芯片行（芯片行的横滑属于控件自己，不吃导航）
            .overlay {
                StorageSwipeRegion(enabled: !showDataCategories,
                                   hitTop: layout.chipHeight,
                                   geometry: layout.geometry,
                                   onNavigate: navigateHistory(by:))
                    .allowsHitTesting(false)
            }
            .clipShape(StorageMapShape(geometry: layout.geometry))
            // v267：果冻回弹。切层时整张液面先被「压扁」再弹回，
            // X/Y 反向、低阻尼——和 0.55 涨开叠加后能看出两次回弹。
            .scaleEffect(x: jelly, y: 2 - jelly, anchor: mapMotion.anchor)
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.55), value: currentNode?.id)
        }
    }

    private func categoryDetail(_ category: DiskDataCategory) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(category.kind.title).font(.system(size: 11.5, weight: .medium))
                Spacer()
                Text(StorageFormat.bytes(category.bytes)).font(.system(size: 11).monospacedDigit())
                Button { detailNode = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
            }
            Text("扫描根路径：\(store.snapshot?.rootPath ?? "")；分类合计 = 已索引 \(StorageFormat.bytes(store.snapshot?.totalBytes ?? 0))")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    Text("各路径字节只计入本分类；嵌套分类已从上级路径中扣除。分类总量为各路径字节之和。")
                    if let paths = category.pathBytes {
                        if paths.isEmpty { Text("本次索引没有此类占用") }
                        ForEach(paths) { item in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(item.path)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Text(StorageFormat.bytes(item.bytes))
                                    .font(.system(size: 11).monospacedDigit())
                            }
                        }
                    } else {
                        Text("此缓存缺少逐路径字节，请重新扫描。")
                    }
                    Text("其他类包含剩余已索引内容。分类用于查看，应用支持与系统资料不会自动加入清理推荐。")
                    Text(coverageHelp)
                }
                .font(.system(size: 11))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 130)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }

    /// 关窗保留原导航身份；真实目录只存自身，展示聚合只存成员身份。
    private func navigationReference(_ node: DiskNode) -> DiskNode {
        var reference = node
        reference.children = node.isAggregate ? node.children.map(navigationReference) : []
        reference.foldedCategorySummary = nil
        return reference
    }

    /// 展示层的「其他」分组不写入索引，沿现有成员更新导航记录。
    private func refreshedNavigationNode(_ node: DiskNode) -> DiskNode? {
        if let current = DiskIndexStore.findNode(store.snapshot?.root, path: node.path) { return current }
        guard node.isAggregate else { return nil }
        if node.path.hasPrefix("disk-files:") {
            let path = String(node.path.dropFirst("disk-files:".count))
            guard let parent = DiskIndexStore.findNode(store.snapshot?.root, path: path), parent.ownSize > 0 else { return nil }
            var current = node
            current.size = parent.ownSize
            current.ownSize = parent.ownSize
            return current
        }
        var current = node
        current.children = node.children.compactMap { refreshedNavigationNode($0) }
            .sorted { $0.size > $1.size }
        current.size = current.ownSize + current.children.reduce(Int64(0)) { $0 + $1.size }
        guard !current.children.isEmpty else { return nil }
        current.foldedCount = current.children.count
        current.name = "其他 \(current.children.count) 项"
        return current
    }

    private func navigate(to path: [DiskNode], origin: UnitPoint? = nil) {
        showDataCategories = false
        guard path.last?.id != stack.last?.id else { return }
        let forward = path.count >= historyIndex
        mapMotion = (origin ?? (forward ? .trailing : .leading), origin == nil ? (forward ? 28 : -28) : 0)
        if path.map(\.id) != stack.prefix(path.count).map(\.id) {
            directoryHistory = (0...path.count).map { Array(path.prefix($0)) }
        }
        historyIndex = path.count
        jellyPulse()
    }

    private func navigateHistory(by direction: Int) {
        let next = historyIndex + direction
        guard directoryHistory.indices.contains(next) else { return }
        mapMotion = (direction > 0 ? .trailing : .leading, direction > 0 ? 28 : -28)
        historyIndex = next
        jellyPulse()
    }

    /// v267：先无动画压扁，再低阻尼弹回——「Q 弹」的关键是两次回弹而不是一次淡入。
    private func jellyPulse() {
        guard !reduceMotion else { return }
        jelly = 0.965
        withAnimation(.spring(response: 0.5, dampingFraction: 0.4)) { jelly = 1 }
    }

    // MARK: 让 Agent 清理（v212）

    /// 结构化提示词：扫描概况 + 可清理候选 + 最大目录 + 明确的执行纪律
    private func buildAgentPrompt() -> String {
        let snap = store.snapshot
        var lines: [String] = []

        lines.append("你是一个运行在我 Mac 上的命令行 AI Agent，协助我清理磁盘。")
        lines.append("")
        lines.append("下面是这台 Mac 的磁盘索引快照。请逐项判断：哪些可以安全删除、"
                     + "哪些需要我确认、哪些绝对不要动，并给出可执行命令。")
        lines.append("")
        lines.append("## 扫描概况")
        if let snap {
            lines.append("- \(statusLine(snap))")
        }
        lines.append(coverageHelp)
        lines.append("")
        lines.append("## 可清理候选（App 按常见缓存目录名筛出，共 \(candidates.count) 项，按大小降序）")
        if candidates.isEmpty {
            lines.append("（本次没有筛出候选，请看下面的目录占用自行判断）")
        }
        for (i, c) in candidates.enumerated() {
            lines.append("\(i + 1). \(c.node.name) — \(StorageFormat.bytes(c.node.size))"
                         + " — \(c.node.path) — \(c.safe ? "常见缓存" : "需确认")")
        }
        lines.append("")
        let tops = store.largestDirectories()
        lines.append("## 占用最大的目录（跨层级 Top \(tops.count)）")
        for (i, n) in tops.enumerated() {
            lines.append("\(i + 1). \(n.path) — \(StorageFormat.bytes(n.size))")
        }
        lines.append("")
        lines.append("## 请你做的事")
        lines.append("1. **逐个目录看清里面到底是什么**：对每一项跑 `ls -la <路径>` 和 "
                     + "`du -sh <路径>/*`，把子项按大小列出来；说明每个文件/子目录是什么、"
                     + "由哪个工具或 App 生成、能否重建。")
        lines.append("2. **结论必须具体到文件**，不能只说「这个目录可以清」：")
        lines.append("   每条给：完整路径、大小、一句话说明它是什么、删了会怎样"
                     + "（能否重建 / 影响哪个 App / 是否含用户数据/登录态/项目源码）。")
        lines.append("3. **分三档判定**：✅ 可安全删除 / ⚠️ 需我确认 / ⛔ 不要动，每条都写依据。")
        lines.append("4. **给可执行命令**：优先 `mv <路径> ~/.Trash/`，不要 `rm -rf`；")
        lines.append("   一条一行，行尾注释写明删的是什么。")
        lines.append("5. **报告结构**：先给一张总表（目录 | 大小 | 判定 | 预计释放），再逐目录展开明细；")
        lines.append("   最后给合计：能删多少、需确认多少、建议保留多少。")
        lines.append("6. **先只给方案，不要执行**。等我逐条确认后再动手，每执行一条回报结果。")
        lines.append("7. **信息不足就问**：直接说「请跑 `du -sh <路径>/*` 把结果贴给我」，不要猜。")
        return lines.joined(separator: "\n")
    }

    private func copyAgentPrompt() {
        let text = buildAgentPrompt()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showAgentSheet = false
        Toast.show("提示词已复制，粘给 Agent 即可", icon: "doc.on.doc")
    }

    private var agentSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("让 Agent 清理")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("关闭") { showAgentSheet = false }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }

            Text("App 不替你删。它会生成一段包含本次扫描明细的提示词，"
                 + "复制后粘给你本地的 Agent，由它判断哪些能清、怎么清。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            // v228（用户：「不用分成多个客户端的 Codex，只需要留一个框」）：
            // 去掉客户端选择器，提示词对所有 Agent 通用，复制走人。
            ScrollView {
                Text(buildAgentPrompt())
                    .font(.system(size: 10.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(height: 250)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
            )

            HStack {
                Text("复制后粘到你的 Agent 里，它会按提示词逐项判断。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiaryText)
                Spacer()
                Button {
                    copyAgentPrompt()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.doc").font(.system(size: 10.5))
                        Text("复制提示词").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Capsule(style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(16)
        .frame(width: 580, height: 470)
    }

    // MARK: 弹层

    private var scanningOverlay: some View {
        ZStack {
            Color.black.opacity(0.12)
            VStack(spacing: 10) {
                ProgressView()
                Text("正在建立磁盘索引…")
                    .font(.system(size: 12, weight: .medium))
                Text(store.progressText)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 380)
                Button("取消") { store.cancelScan() }
                    .controlSize(.small)
            }
            .padding(20)
            .glassCard(radius: Theme.Radius.card)
        }
    }

    private var recordsSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("工作记录").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("完成") { showRecords = false }.buttonStyle(.plain)
            }
            .padding(14)
            Divider()
            if store.records.isEmpty {
                Text("还没有清理记录")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(store.records) { r in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(StorageFormat.date(r.at)) · \(r.paths.count) 项 · "
                                     + StorageFormat.bytes(r.bytes)
                                     + (r.succeeded ? "" : "（部分失败）"))
                                    .font(.system(size: 11, weight: .medium))
                                ForEach(r.paths.prefix(4), id: \.self) { p in
                                    Text(p).font(.system(size: 11))
                                        .foregroundStyle(Theme.tertiaryText).lineLimit(1)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(width: 420, height: 340)
    }

    private var settingsSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("设置").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("完成") { showSettings = false }.buttonStyle(.plain)
            }
            Divider()
            Text("扫描范围").font(.system(size: 11.5, weight: .medium))
            Picker("", selection: $store.scope) {
                ForEach(DiskScanScope.allCases) { s in
                    Text(s.title).tag(s)
                }
            }
            .pickerStyle(.radioGroup)
            Text("扫描包含以「.」开头的隐藏目录与所有子目录，不限深度（v264 起不再在第 6 层截断）；"
                 + "符号链接不跟随，APFS 本地快照与交换文件不计入。"
                 + "受系统 TCC 保护的目录（音乐/照片/邮件/信息/钥匙串/沙盒容器）在没有「完全磁盘访问权限」时会被跳过——"
                 + "不是漏扫，是系统不让读；授权后重扫即完整。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !hasFullDiskAccess {
                Button {
                    openFullDiskAccessSettings()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.open").font(.system(size: 10.5))
                        Text("打开「完全磁盘访问权限」设置").font(.system(size: 11))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            Divider()
            HStack {
                Button("清除索引缓存") { store.clearCache() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                Spacer()
                Text("索引只在打开本窗口时加载，关闭后不参与任何后台刷新。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(16)
        .frame(width: 420)
    }

    // MARK: 动作

    private func selectedBytesForPending() -> Int64 {
        DiskIndexStore.independentPaths(pendingTrash).reduce(Int64(0)) { sum, p in
            sum + (DiskIndexStore.findNode(store.snapshot?.root, path: p)?.size ?? 0)
        }
    }

    private func performTrash() {
        let paths = pendingTrash
        pendingTrash = []
        guard !paths.isEmpty else { return }
        store.trash(paths: paths) { ok, bytes in
            if let error = store.lastError {
                Toast.show("已移动 \(ok) 项；\(error)",
                           icon: "exclamationmark.triangle", isWarning: true)
            } else {
                Toast.show("已将 \(ok) 项移到废纸篓 · \(StorageFormat.bytes(bytes))",
                           icon: "trash")
            }
        }
    }
}

private struct StorageCandidateRow: View {
    let candidate: CleanupCandidate
    let compact: Bool
    let isSelected: Bool
    let onToggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Stored private var isHovered = false

    /// 清单副行显示相对 home 的短路径：同名 Caches/cache 靠路径才能区分开
    private func displayPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Theme.accent : Theme.tertiaryText)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(candidate.node.name)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                        if !compact {
                            Text(candidate.safe ? "缓存" : "需确认")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                    }
                    if compact {
                        Text(StorageFormat.shortBytes(candidate.node.size))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(candidate.safe ? Theme.accent.opacity(0.7) : Color.orange)
                                .frame(width: 4, height: 4)
                            Text(displayPath(candidate.node.path))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiaryText)
                                .lineLimit(1)
                                .truncationMode(.head)
                        }
                    }
                }
                Spacer(minLength: 4)
                if !compact {
                    Text(StorageFormat.shortBytes(candidate.node.size))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(isSelected ? Theme.accent.opacity(0.09)
                          : isHovered ? Color.primary.opacity(0.04) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityValue(isSelected ? "已选择" : "未选择")
        .animation(reduceMotion ? nil : Theme.Motion.tap, value: isSelected)
        .help("\(candidate.reason) · \(StorageFormat.bytes(candidate.node.size)) · \(candidate.node.path)")
        .contextMenu {
            Button("在 Finder 显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: candidate.node.path)])
            }
        }
    }
}
