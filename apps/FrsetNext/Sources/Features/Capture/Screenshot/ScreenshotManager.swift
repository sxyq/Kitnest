import AppKit
import CoreGraphics
import CoreVideo
import ImageIO
import ScreenCaptureKit
import Foundation

// MARK: - 截图管理器

/// 截图流程编排：权限 → 唤起覆盖层 → 选区 → 抓图 → 落盘 / 剪贴板 / OCR / 钉图。
/// 约定：所有公开方法在主线程调用（UI 触发），内部异步部分显式回到 Main Actor。
public final class ScreenshotManager: ObservableObject {
    public static let shared = ScreenshotManager()

    // MARK: 对外可观察状态

    @Published public private(set) var recent: [CapturedImage] = []
    @Published public private(set) var isCapturing = false
    @Published public var ocrText: String = ""
    @Published public var isRecognizing = false
    @Published public var statusMessage: String?
    /// 是否已获得屏幕录制权限（供 UI 显示提示条）
    ///
    /// v283（用户：「点了之后它无法启动」）：这里原来直接拿 `CGPreflightScreenCaptureAccess()`
    /// 当初始值——那是**同步 TCC 查询**，在 ScreenshotManager 被构造的那一刻（bootstrap
    /// 的 appTools 阶段）就会去问 tccd。tccd 一旦卡住（本机 17:23 实卡过 260s+），
    /// 主线程连启动流程一起挂死：用户点图标什么都不发生，日志停在「appTools begin」。
    /// 改成先 false，init 里丢后台查，查完回主线程发布。
    @Published public private(set) var hasPermission: Bool = false
    /// 是否已完成一次「权威探测」（真实抓屏通道）
    private var permissionProbed = false
    /// 同一按需权限探测；句柄在 permissionProbeLock 内读写。
    private var permissionProbeTask: Task<Result<Void, CaptureError>, Never>?
    /// 保护跨执行器共享的在途探测句柄。
    private let permissionProbeLock = NSLock()

    // MARK: 私有

    private var overlays: [ScreenshotOverlayWindow] = []
    private var captureGeneration = 0
    private var captureEpoch: Int?
    private var captureTrace: String {
        "pid=\(ProcessInfo.processInfo.processIdentifier) generation=\(captureGeneration) epoch=\(captureEpoch.map(String.init) ?? "?")"
    }
    /// 当前这轮冻结抓帧任务（连按时要能叫停，别让旧进程继续抢 WindowServer）
    private var snapshotTask: Task<Void, Never>?
    private var recognitionTask: Task<Void, Never>?
    private var qrRecognitionTask: Task<Void, Never>?
    private var captureSessionCompletion: (() -> Void)?
    private var returnApplication: NSRunningApplication?
    // v128（内存优化）：原缩略图缓存无界，截图目录大时长期驻留只涨不落。
    // 加 countLimit=48 + totalCostLimit=20MB，写入按像素字节记账（w*h*4）。
    private let thumbCache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 48
        c.totalCostLimit = 20 * 1024 * 1024
        return c
    }()
    private let pinImageDecodeQueue = DispatchQueue(label: "com.sxyq.frsetnext.capture.pin-decode", qos: .userInitiated)
    /// 直接动作（热键直连：captureAndOCR/Pin/Copy）；toolbar = 框选后弹动作工具条
    private enum PendingFlow {
        case direct(CaptureDefaultAction)
        case toolbar
    }
    private var pendingFlow: PendingFlow = .direct(.save)
    /// 最近一次选区（AppKit 全局坐标，左下原点）——屏幕翻译钉回原位用
    private(set) var lastSelectionAppKit: CGRect = .zero
    /// v130（SnowShot 对齐）②：最近一次落盘截图的路径（OCR 文本回填历史库用）
    private var lastHistoryPath: String?
    /// v130②：本次截图的模式标签（历史库 mode 列；入口处设置）
    private var currentModeTag: String = "area"
    /// v130（SnowShot 对齐）⑤：最近一次识别到的二维码 payload（结果窗二维码页签用）
    @Published public private(set) var qrPayloads: [String] = []

    init() {
        reloadRecent()
        // v30（2026-10-18）：启动即打权限实况——TCC 授权按 code identity 校验，
        // ad-hoc 签名（cdhash）在重新构建后失效、证书签名（FrsetDev）跨构建保留。
        // 这行日志是"授权了却又提示没授权"类问题的第一判据。
        //
        // v283（用户：「点了之后它无法启动」）：**启动路径上不允许有同步 TCC 调用**。
        // 这行原来直接在主线程调 CGPreflightScreenCaptureAccess()，和上面的属性初始值
        // 一共两次同步 round-trip；tccd 卡住时会把启动整个挂死（日志停在 appTools begin）。
        // 现在丢到后台查，查完回主线程更新状态——启动流程不再等 TCC。
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let granted = CGPreflightScreenCaptureAccess()
            Log.info("Capture", "屏幕录制权限启动实况：\(granted ? "已获得" : "未获得")（bundle=\(Bundle.main.bundleIdentifier ?? "?")）")
            DispatchQueue.main.async { self?.hasPermission = granted }
        }
        // 2026-11-26（存储治理）：暂存清理原来只在 stagePNG（真截图）时触发，
        // 长期不截图的历史堆积（实测 873 个文件）永远不会被回收。
        // 注意 ScreenshotManager 是懒加载单例：不碰截图功能就不会 init，
        // 所以清理入口必须由 CaptureModule.start() 在引导期调用（cleanupStagingAtLaunch）。
        Self.cleanupStagingAtLaunch()
        // v77（2026-10-19 全盘排查）：启动不再用 SCK 探测。
        // `SCShareableContent` 属于屏幕录制 TCC 授权 API——放在 init 里会导致
        // **每次启动都请求一次权限**（用户实测「一直重复请求」）。改为只在用户
        // 真正发起截图/取色时按需探测（ensureScreenRecordingPermission）。
        // 启动只做 CGPreflight（纯查询，不弹窗）。

        // 排障：FRSET_TCC_REQUEST=1 或存在标记文件时主动发一次系统录屏请求。
        // 用途：TCC 记录被移除后，让系统按当前二进制重新建立记录（设置列表随之出现该 app）。
        // 标记文件方案用于经 LaunchServices（open/双击）启动的场景——环境变量传不进去。
        let tccMarker = "/tmp/frset_tcc_request_once"
        if ProcessInfo.processInfo.environment["FRSET_TCC_REQUEST"] == "1"
            || FileManager.default.fileExists(atPath: tccMarker) {
            try? FileManager.default.removeItem(atPath: tccMarker)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let granted = CGRequestScreenCaptureAccess()
                Log.info("Capture", "TCC 请求探针：granted=\(granted)")
            }
        }
    }

    // MARK: 偏好

    /// 默认动作（键不在 Core/Preferences.Keys 里，模块内自定义）
    private static let keyDefaultAction = "capture.defaultAction"
    /// OCR 完成后是否弹出结果窗
    private static let keyOCRResultWindow = "capture.ocrShowResultWindow"
    /// v130（SnowShot 对齐）④：延时截图秒数（3 / 5 / 10）
    private static let keyDelaySeconds = "capture.delaySeconds"

    /// v130④：延时截图秒数（设置 → 截图 → 延时截图）
    public var delaySeconds: Int {
        get { Preferences.shared.value(Self.keyDelaySeconds, default: 5) }
        set { Preferences.shared.set(Self.keyDelaySeconds, newValue) }
    }

    public var defaultAction: CaptureDefaultAction {
        get {
            let raw = Preferences.shared.value(Self.keyDefaultAction, default: CaptureDefaultAction.save.rawValue)
            return CaptureDefaultAction(rawValue: raw) ?? .save
        }
        set { Preferences.shared.set(Self.keyDefaultAction, newValue.rawValue) }
    }

    /// OCR 完成后是否自动弹出结果窗（默认开启，对齐原作「OCR 结果窗」）
    public var ocrShowResultWindow: Bool {
        get { Preferences.shared.value(Self.keyOCRResultWindow, default: true) }
        set { Preferences.shared.set(Self.keyOCRResultWindow, newValue) }
    }

    /// 保存目录：Preferences.captureSavePath；为空则用**下载目录**
    ///
    /// v228（用户：「保存是默认保存下载目录里面，然后设置里面可以去设置」）：
    /// 原来默认落到 App 私有目录（`AppDirectories.sub("screenshots")`），
    /// 用户在访达里根本找不到；改成系统下载目录，找不到再回退私有目录。
    public var saveDirectory: URL {
        let raw: String = Preferences.shared.value(Preferences.Keys.captureSavePath, default: "")
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? AppDirectories.sub("screenshots")
        }
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// 暂存目录（App 私有）：截图一完成先落到这里，**只有用户点「保存」才复制到下载目录**。
    ///
    /// v235（用户：「点复制不需要放到下载目录，我点了保存才放」）：
    /// v228 把默认保存目录改成下载目录后，出动作条前的「先落盘」也写到了下载目录——
    /// 用户只是点复制/识别，下载目录里也会多一张图。这里把「暂存」和「用户保存」分开，
    /// 恢复到 v228 之前的行为：先私有暂存，显式保存才进下载目录。
    public var stagingDirectory: URL { AppDirectories.sub("screenshots") }

    // MARK: 权限

    /// 刷新权限状态（系统设置里授权后回来调用）
    public func refreshPermission() {
        // v77：设置页出现时只查 preflight（不弹窗）；权威探测留到用户点
        // 「前往授权」或真正截图时（probePermission 会走 SCK）。
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let granted = CGPreflightScreenCaptureAccess()
            DispatchQueue.main.async { self?.hasPermission = granted }
        }
    }

    /// 权威权限探测：以「真实抓屏通道是否可用」为准，而不是只看 CGPreflight。
    ///
    /// 为什么（2026-10-18 用户实障，必须写清）：
    /// `CGPreflightScreenCaptureAccess()` 返回的是**TCC 记录与当前进程 code identity
    /// 的匹配结果**，在以下情形会**假阴性**（系统里明明已授权、抓屏也能成功，它却返回 false）：
    ///   · 应用刚被重新签名/替换，tccd/amfid 的校验缓存尚未刷新；
    ///   · 本工程用自签名证书 FrsetDev 签名，TCC 记录建立时的 csreq 与当前二进制
    ///     不完全一致（设置里开关仍是「开」）；
    ///   · 经 LaunchServices（双击）启动 vs 从终端直接启动，responsible process
    ///     归属不同，preflight 结果可能不同（实测：同一二进制同一时刻，终端启动
    ///     报“已获得”、双击启动报“未获得”）。
    /// 直接拿 preflight 当硬闸门 → 用户明明授权了，app 却反复弹「需要屏幕录制权限」。
    ///
    /// 能枚举到显示器可确认权限；明确拒绝才引导授权，其他系统错误保留采集失败。
    @discardableResult
    public func probePermission() async -> Bool {
        if case .success(_)? = await probePermissionResult() { return true }
        return false
    }

    private func probePermissionResult() async -> Result<Void, CaptureError>? {
        guard !Task.isCancelled else { return nil }
        let task: Task<Result<Void, CaptureError>, Never>
        permissionProbeLock.lock()
        if let current = permissionProbeTask {
            task = current
        } else {
            task = Task { [self] in
                defer {
                    permissionProbeLock.lock()
                    permissionProbeTask = nil
                    permissionProbeLock.unlock()
                }

                if CGPreflightScreenCaptureAccess() {
                    Log.info("Capture", "权限探测：preflight=已获得")
                    return .success(())
                }

                let result: Result<Void, CaptureError>
                if #available(macOS 12.3, *) {
                    do {
                        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                        result = content.displays.isEmpty ? .failure(.captureFailed) : .success(())
                    } catch {
                        result = .failure(ScreenSnapshot.captureError(for: error))
                        Log.info("Capture", "权限探测：SCK 失败 \(error.localizedDescription)")
                    }
                } else {
                    result = .failure(.permissionDenied)
                }
                Log.info("Capture", "权限探测：preflight=未获得 结果=\(result)")
                return result
            }
            permissionProbeTask = task
        }
        permissionProbeLock.unlock()

        let result = await task.value
        guard !Task.isCancelled else { return nil }
        await MainActor.run {
            guard !Task.isCancelled else { return }
            switch result {
            case .success:
                self.hasPermission = true
                self.permissionProbed = true
            case .failure(let error):
                self.statusMessage = error.errorDescription
                if case .permissionDenied = error {
                    self.hasPermission = false
                    self.permissionProbed = true
                }
            }
        }
        return Task.isCancelled ? nil : result
    }

    /// 本次启动是否已向系统发过录屏授权请求 / 已弹过说明
    private var didRequestScreenRecordingThisLaunch = false
    private var didShowPermissionAlertThisLaunch = false

    /// 检查屏幕录制权限；明确拒绝才请求并弹说明，其他错误保留原失败提示。
    /// v77：`CGRequestScreenCaptureAccess()` 每次调用都会让系统再弹一次授权，
    /// 用户在没授权成功时反复截图 → 无限弹窗。现在**每次启动只请求一次**，
    /// 后续失败只提示去系统设置（不再重复请求）。
    @discardableResult
    public func ensureScreenRecordingPermission() async -> Bool {
        guard !Task.isCancelled else { return false }
        if await MainActor.run(body: { self.hasPermission }) { return true }
        guard let result = await probePermissionResult(), !Task.isCancelled else { return false }
        guard case .failure(let error) = result else { return true }
        guard case .permissionDenied = error else {
            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.statusMessage = error.errorDescription
                Toast.show(error.localizedDescription, icon: "exclamationmark.triangle", isWarning: true)
            }
            return false
        }
        await MainActor.run {
            guard !Task.isCancelled else { return }
            if !self.didRequestScreenRecordingThisLaunch {
                self.didRequestScreenRecordingThisLaunch = true
                CGRequestScreenCaptureAccess()
            }
            if !self.didShowPermissionAlertThisLaunch {
                self.didShowPermissionAlertThisLaunch = true
                self.showPermissionAlert()
            } else {
                Toast.show("仍未获得屏幕录制权限：系统设置 → 隐私与安全性 → 屏幕录制，勾选后重启应用",
                           icon: "exclamationmark.circle.fill")
            }
        }
        return false
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "需要「屏幕录制」权限"
        alert.informativeText = "截图功能需要系统授权。请打开 系统设置 → 隐私与安全性 → 屏幕录制，勾选本应用后重新启动。"
        alert.addButton(withTitle: "权限引导")
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            // v111：统一权限引导窗（四类权限总览；各失败点统一入口）
            PermissionGuideWindowController.shared.show()
        case .alertSecondButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                // spec 13 §4：无法打开链接场景（原作 Unable to Open Link，open 返回 false 即失败）
                if !NSWorkspace.shared.open(url) {
                    Toast.show("无法打开链接", icon: "exclamationmark.circle.fill")
                }
            }
        default:
            break
        }
    }

    // MARK: 区域截图

    /// 截图主入口（v267：唯一的拾取方式就是「自适应」——悬停窗口单击截整窗、
    /// 直接拖拽截自定义范围、单击空白桌面截全屏，不再需要先选模式）。
    public func captureRegion(completion: (() -> Void)? = nil) {
        startCapture(flow: .toolbar, completion: completion)
    }

    @MainActor
    func handleScreenshotShortcut() {
        if RecentClipboardWindowController.isPresented {
            RecentClipboardWindowController.shared.show()
        } else if isCapturing {
            cancelCapture(reason: "shortcut")
            openRecentClipboard()
        } else {
            captureRegion()
        }
    }

    @MainActor
    func openRecentClipboard() {
        RecentClipboardWindowController.shared.show(returnTo: returnApplication)
    }

    private var recentClipboardHint: String? {
        let display: String
        if let modifier = DoubleTapShortcutCenter.shared.modifier(for: "screenshot") {
            display = modifier.display
        } else if let binding = AppBootstrap.shortcutBinding(for: "screenshot") {
            display = ShortcutManager.display(keyCode: binding.keyCode, modifiers: binding.modifiers)
        } else { return nil }
        return "再按一次〔\(display)〕，复制近期内容"
    }

    /// 截图后直接走 OCR（对应原作「截图并 OCR」入口）
    public func captureAndOCR() { startCapture(flow: .direct(.ocr)) }

    /// 截图后直接钉图
    public func captureAndPin() { startCapture(flow: .direct(.pin)) }

    /// 截图后直接复制到剪贴板（specs/19 默认热键 screenshotCopy 用；与 captureAndOCR/captureAndPin 同型）
    public func captureAndCopy() { startCapture(flow: .direct(.clipboard)) }

    /// 截图后直接屏幕翻译（OCR→翻译→按坐标画回→钉回原位）
    public func captureAndScreenTranslate() { startCapture(flow: .direct(.screenTranslate)) }

    private func startCapture(flow: PendingFlow, completion: (() -> Void)? = nil) {
        let entered = DispatchTime.now().uptimeNanoseconds
        prepareCaptureSession(completion: completion)
        let generation = captureGeneration
        let epoch = ScreenSnapshot.beginEpoch(reason: "region-capture")
        captureEpoch = epoch
        let trace = captureTrace
        Log.info("Capture", "计时 stage=1 event=entry t_ns=\(entered) \(trace) mode=region")
        let screens = NSScreen.screens
        let priority = currentScreen()
        returnApplication = NSWorkspace.shared.frontmostApplication
        snapshotTask = Task { @MainActor in
            var result = "permission-failed"
            defer { Log.info("Capture", "计时 stage=1 event=task-end t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=\(result) cancelled=\(Task.isCancelled) current=\(generation == self.captureGeneration)") }
            // 已授权时不要再走一次跨线程的权限异步函数（每次截图都白白多两次调度跳转）
            if !self.hasPermission {
                guard await self.ensureScreenRecordingPermission() else {
                    guard !Task.isCancelled, generation == self.captureGeneration else { return }
                    Log.info("Capture", "计时 stage=1 event=permission-failed t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace)")
                    HapticService.shared.perform(.operationFailed)
                    self.finishCaptureSession()
                    return
                }
            }
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            let wait = Double(DispatchTime.now().uptimeNanoseconds - entered) / 1_000_000
            let displayIDs = screens.compactMap { ScreenSnapshot.displayID(of: $0) }
                .map { String($0) }.joined(separator: ",")
            Log.info("Capture", String(format: "快捷键→冻结开始 %.1fms generation=%d epoch=%d displays=%@",
                                       wait, generation, epoch, displayIDs) + " \(trace) t_ns=\(DispatchTime.now().uptimeNanoseconds)")
            result = "freeze-dispatched"
            self.beginCapture(flow: flow, generation: generation, epoch: epoch,
                              screens: screens, priority: priority)
        }
    }

    @MainActor
    private func beginCapture(flow: PendingFlow, generation: Int, epoch: Int,
                              screens: [NSScreen], priority: NSScreen?) {
        closeOverlays()
        pendingFlow = flow
        // v267：历史库模式标签在**提交时**按真实结果写（窗口 / 选区 / 全屏），
        // 不再在打开覆盖层时就猜一个。
        currentModeTag = "area"
        isCapturing = true
        // v207（用户：「按快捷键截图应该立刻定格当前屏幕，不能先跳转界面/打断预览」）：
        // 这里绝对不能先 NSApp.activate —— 激活会让主面板/preview hover 窗先收起，
        // 等到真正抓帧时画面已经变了（鼠标停在预览上，预览消失）。
        // 顺序：先冻结全部屏幕 → 再激活 App 并铺覆盖层。
        //
        // 2026-11-24 v293（C1/C2 重构）：四阶段显式分开，不再「哪块先好就先铺哪块」。
        //   · 旧实现第一块抓完就 activate + makeKeyAndOrderFront：非镜像双屏下，
        //     Kitnest 的激活会让**还没抓的副屏**上原本的悬停预览 / 菜单 / 浮层消失，
        //     副屏冻结到的就是被我们自己改过的画面（原始需求没解决的那条）。
        //   · 谁先完成也不确定，副屏先完成时会把键盘焦点抢到副屏上。
        // 现在：
        //   ① 冻结阶段：有界并发抓全部屏幕，**不创建可见窗口、不激活**；
        //      每块抓完只建窗（不可见）并预置窗口命中列表；
        //   ② 上屏阶段：全部冻结完成后 activate 一次；
        //   ③ 交互阶段：光标屏 makeKey，其余 orderFront（不抢 key）。
        // 代价是双屏要多等慢的那块（实测 +66~70ms），换来的是画面真实性；
        // 减少等待靠「抓帧期间并行建窗」，不是靠提前显示。
        let started = DispatchTime.now().uptimeNanoseconds
        let trace = captureTrace
        let primaryHeight = screens.first?.frame.height ?? 0
        snapshotTask = Task { @MainActor [weak self] in
            var result = "cancelled"
            defer { Log.info("Capture", "计时 stage=4 event=freeze-task-end t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) epoch=\(epoch) result=\(result) cancelled=\(Task.isCancelled)") }
            guard let self, !Task.isCancelled, self.isCapturing,
                  generation == self.captureGeneration, ScreenSnapshot.isCurrentEpoch(epoch) else { return }
            // 窗口命中列表：一轮只枚举一次（后台），双屏不再主线程枚举两遍。
            let hitsTask = Task.detached(priority: .userInitiated) { () -> [ScreenshotOverlayView.WindowHit] in
                guard !Task.isCancelled else { return [] }
                return ScreenshotOverlayView.collectWindowHits(primaryHeight: primaryHeight)
            }
            defer { hitsTask.cancel() }
            var prepared: [(screen: NSScreen, window: ScreenshotOverlayWindow)] = []
            @MainActor func prepare(_ screen: NSScreen, _ image: CGImage?,
                                    hits: [ScreenshotOverlayView.WindowHit]) {
                guard !Task.isCancelled, self.isCapturing, generation == self.captureGeneration,
                      ScreenSnapshot.isCurrentEpoch(epoch), let image else { return }
                let window = self.makeOverlay(screen: screen, image: image,
                                              flow: flow, hits: hits)
                window.overlayView.captureTrace = "\(trace) display=\(ScreenSnapshot.displayID(of: screen).map(String.init) ?? "?")"
                prepared.append((screen, window))
            }
            // 命中列表在**第一块抓完之后**再取：它只要几毫秒，而冻结不能被它拖慢。
            var hits: [ScreenshotOverlayView.WindowHit] = []
            var hitsReady = false
            let snapshots = await withTaskCancellationHandler {
                await Self.streamScreenSnapshots(screens: screens,
                                                  priority: priority,
                                                  epoch: epoch,
                                                  generation: generation) { screen, image in
                    let callbackStarted = DispatchTime.now().uptimeNanoseconds
                    if !hitsReady {
                        hitsReady = true
                        hits = await hitsTask.value
                    }
                    Log.info("Capture", "计时 stage=4 event=callback-ready start_ns=\(callbackStarted) hits_ready_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) epoch=\(epoch) display=\(ScreenSnapshot.displayID(of: screen).map(String.init) ?? "?")")
                    prepare(screen, image, hits: hits)
                }
            } onCancel: {
                hitsTask.cancel()
            }
            let frozenMs = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            guard !Task.isCancelled, self.isCapturing, generation == self.captureGeneration,
                  ScreenSnapshot.isCurrentEpoch(epoch) else { return }
            Log.info("Capture", String(format: "截图冻结完成 %.0fms · %d 块（抓帧前未改窗口状态、未激活）",
                                       frozenMs, prepared.count) + " \(trace) epoch=\(epoch) t_ns=\(DispatchTime.now().uptimeNanoseconds)")
            guard !prepared.isEmpty else {
                result = "failed"
                let failure = Self.captureFailure(in: snapshots)
                self.closeOverlays()
                self.isCapturing = false
                self.statusMessage = failure.errorDescription
                if case .permissionDenied = failure { self.hasPermission = false }
                HapticService.shared.perform(.operationFailed)
                Toast.show(failure.localizedDescription, icon: "exclamationmark.triangle", isWarning: true)
                self.finishCaptureSession()
                return
            }
            Self.showOverlays(prepared, priority: priority, frozenMs: frozenMs,
                              since: started)
            result = "display-requested"
        }
    }

    /// 上屏阶段：激活一次 → 光标屏成为 key → 其余屏只 orderFront。
    ///
    /// 口径：「orderFront 返回」只是窗口服务器受理，不代表真实呈现/可交互；
    /// 首次事件到达记录见 `presentedAt` → `noteFirstInput`；呈现时刻另测。
    @MainActor
    static func showOverlays(_ prepared: [(screen: NSScreen, window: ScreenshotOverlayWindow)],
                              priority: NSScreen?, frozenMs: Double,
                              since started: UInt64) {
        let t0 = DispatchTime.now().uptimeNanoseconds
        NSApp.activate(ignoringOtherApps: true)
        let tActivate = DispatchTime.now().uptimeNanoseconds
        let keyIndex = prepared.firstIndex { $0.screen === priority } ?? 0
        for (index, item) in prepared.enumerated() {
            item.window.overlayView.presentedAt = t0
            if index == keyIndex {
                item.window.makeKeyAndOrderFront(nil)
            } else {
                // v292 B2：后续屏幕的覆盖层不 makeKey——旧实现每块都 makeKeyAndOrderFront，
                // 会把键盘焦点从光标屏抢到别的屏幕上。鼠标点击仍可直接操作该屏。
                item.window.orderFront(nil)
            }
        }
        let t1 = DispatchTime.now().uptimeNanoseconds
        let keyLabel = ScreenSnapshot.displayID(of: prepared[keyIndex].screen).map { "D\($0)" } ?? "?"
        Log.info("Capture", String(format:
            "覆盖层上屏请求 %.0fms（冻结 %.0fms · 激活 %.0fms · %d 块 · key=%@）",
            Double(t1 - started) / 1_000_000, frozenMs,
            Double(tActivate - t0) / 1_000_000, prepared.count, keyLabel)
            + " \(prepared[keyIndex].window.overlayView.captureTrace) stage=5 start_ns=\(t0) activate_ns=\(tActivate) end_ns=\(t1)")
    }

    /// 建一块覆盖层（可见性由 showOverlays 统一负责）。
    @MainActor
    private func makeOverlay(screen: NSScreen, image: CGImage,
                             flow: PendingFlow,
                             hits: [ScreenshotOverlayView.WindowHit]) -> ScreenshotOverlayWindow {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let window = ScreenshotOverlayWindow(screen: screen, snapshot: image,
                                             windowHits: hits)
        let t1 = DispatchTime.now().uptimeNanoseconds
        Log.info("Capture", "计时 stage=4 event=window-created start_ns=\(t0) end_ns=\(t1) \(captureTrace) display=\(ScreenSnapshot.displayID(of: screen).map(String.init) ?? "?")")
        if case .toolbar = flow { window.overlayView.recentClipboardHint = recentClipboardHint }
        // v264：固定比例（设置里选中哪组就锁哪组；没选 = 自由 + ⇧ 正方形）
        if let ratio = CaptureRatioStore.selected {
            window.overlayView.lockedRatio = CGSize(width: ratio.width, height: ratio.height)
            window.overlayView.lockedRatioLabel = ratio.label
        }
        window.overlayView.onCommit = { [weak self, weak window] rect in
            guard let self = self, let window = window else { return }
            self.commitRegion(rect: rect, window: window)
        }
        // v266：同一个覆盖层两种模式都能用，窗口模式的提交回调必须同时接上，
        // 否则默认「窗口自动识别」时点窗口不会有任何反应。
        window.overlayView.onWindowCommit = { [weak self, weak window] rect, windowID, clickPoint in
            guard let self = self, let window = window else { return }
            self.commitWindow(rect: rect, windowID: windowID, clickPoint: clickPoint, window: window)
        }
        window.overlayView.onWindowsCommit = { [weak self, weak window] items in
            guard let self = self, let window = window else { return }
            self.commitWindows(items: items, window: window)
        }
        // 单击空白桌面 = 全屏（自适应的一条，不需要单独的模式）
        window.overlayView.onDesktopCommit = { [weak self, weak window] in
            guard let self, let window else { return }
            self.commitFullScreen(screen: window.screen ?? screen)
        }
        window.overlayView.onCancel = { [weak self] in self?.cancelCapture(reason: "overlay") }
        overlays.append(window)
        if UserDefaults.standard.bool(forKey: "probe.capturePhases") {
            Log.info("Capture", String(format: "覆盖层建窗：%@ %.0fms",
                                       ScreenSnapshot.displayID(of: screen).map { "D\($0)" } ?? "?",
                                       Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000))
        }
        _ = t1
        return window
    }

    private final class ScreenListBox: @unchecked Sendable {
        let screens: [NSScreen]
        init(_ screens: [NSScreen]) { self.screens = screens }
    }

    /// 每屏快照异步获取（区域/窗口/长截图选区共用）——统一走自适应通道选择，
    /// 各系统版本自动选对 API（macOS 27 主线程同步调 legacy 会死锁，见 ScreenSnapshot 通道策略注释）。
    ///
    /// 2026-11-23：并发度 2（双屏正好同时抓；再多屏也最多两只 screencapture，
    /// 不会自己把 WindowServer 挤爆）；光标所在屏排在最前，先出图。
    static func streamScreenSnapshots(screens: [NSScreen],
                                      priority: NSScreen? = nil,
                                      epoch: Int? = nil,
                                      generation: Int? = nil,
                                      onReady: @MainActor @escaping (NSScreen, CGImage?) async -> Void)
        async -> [(screen: NSScreen, result: Result<CGImage, CaptureError>?)] {
        guard !screens.isEmpty, !Task.isCancelled,
              epoch.map({ ScreenSnapshot.isCurrentEpoch($0) }) ?? true else { return [] }
        let ordered = orderedScreens(screens, priority: priority)
        let box = ScreenListBox(ordered)
        let streamStart = DispatchTime.now().uptimeNanoseconds
        let trace = "pid=\(ProcessInfo.processInfo.processIdentifier) generation=\(generation.map(String.init) ?? "?") epoch=\(epoch.map(String.init) ?? "?")"
        let priorityLabel = priority.flatMap { ScreenSnapshot.displayID(of: $0) }.map { "D\($0)" } ?? "无"
        // 矩形和窗口 ID 在预算前同次读取，SCK 后续不再等待主线程补取 ID。
        let exclusion = await MainActor.run {
            let toast = MenuBarToastManager.shared
            return ScreenSnapshot.ToastExclusion.known(frame: toast.captureExcludedWindowFrame,
                                                       windowID: toast.captureExcludedWindowID)
        }
        var collected: [(index: Int, result: Result<CGImage, CaptureError>?)] = []
        // v292（性能第二轮 B1/B2）：
        // · 子任务实际完成耗时单独记（含通道选择），与主线程回调等待分开；
        // · 父任务取消或代次过期后不再为后续屏幕派发子任务；已派发的由 epoch 轮询快速终止，
        //   结果一律丢弃，不回主线程建覆盖层（旧实现取消后仍会 addTask 剩余屏幕）。
        await withTaskGroup(of: (Int, Result<CGImage, CaptureError>?, Double).self) { group in
            var next = 0
            let limit = min(2, ordered.count)
            while next < limit {
                guard !Task.isCancelled,
                      epoch.map({ ScreenSnapshot.isCurrentEpoch($0) }) ?? true else { break }
                let index = next
                next += 1
                let displayID = ScreenSnapshot.displayID(of: box.screens[index])
                group.addTask {
                    let t0 = DispatchTime.now().uptimeNanoseconds
                    let result = await ScreenSnapshot.captureScreenForScreenshot(box.screens[index],
                                                                                epoch: epoch,
                                                                                generation: generation,
                                                                                toast: exclusion)
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000
                    Log.info("Capture", String(format: "流式子任务 %@ 完成 %.0fms",
                                               displayID.map { "D\($0)" } ?? "?", ms) + " \(trace) start_ns=\(t0) end_ns=\(DispatchTime.now().uptimeNanoseconds)")
                    return (index, result, ms)
                }
            }
            while let (index, result, taskMs) = await group.next() {
                if Task.isCancelled || (epoch.map { !ScreenSnapshot.isCurrentEpoch($0) } ?? false) {
                    group.cancelAll()
                    continue
                }
                collected.append((index, result))
                let waitStart = DispatchTime.now().uptimeNanoseconds
                await onReady(box.screens[index], try? result?.get())
                let readyMs = Double(DispatchTime.now().uptimeNanoseconds - waitStart) / 1_000_000
                let sinceStart = Double(DispatchTime.now().uptimeNanoseconds - streamStart) / 1_000_000
                let idLabel = ScreenSnapshot.displayID(of: box.screens[index]).map { "D\($0)" } ?? "?"
                Log.info("Capture", String(format: "流式快照 %@：子任务 %.0fms · 主线程回调 %.0fms · 至今 %.0fms（光标屏 %@）",
                                           idLabel, taskMs, readyMs, sinceStart, priorityLabel) + " \(trace) stage=4 callback_start_ns=\(waitStart) callback_end_ns=\(DispatchTime.now().uptimeNanoseconds)")
                if next < ordered.count {
                    if Task.isCancelled || (epoch.map { !ScreenSnapshot.isCurrentEpoch($0) } ?? false) {
                        group.cancelAll()
                        continue
                    }
                    let index = next
                    next += 1
                    let displayID = ScreenSnapshot.displayID(of: box.screens[index])
                    group.addTask {
                        let t0 = DispatchTime.now().uptimeNanoseconds
                        let result = await ScreenSnapshot.captureScreenForScreenshot(box.screens[index],
                                                                                    epoch: epoch,
                                                                                    generation: generation,
                                                                                    toast: exclusion)
                        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000
                        Log.info("Capture", String(format: "流式子任务 %@ 完成 %.0fms",
                                                   displayID.map { "D\($0)" } ?? "?", ms) + " \(trace) start_ns=\(t0) end_ns=\(DispatchTime.now().uptimeNanoseconds)")
                        return (index, result, ms)
                    }
                }
            }
        }
        guard !Task.isCancelled,
              epoch.map({ ScreenSnapshot.isCurrentEpoch($0) }) ?? true else { return [] }
        return collected.sorted { $0.index < $1.index }.map { (ordered[$0.index], $0.result) }
    }

    static func captureFailure(in snapshots: [(screen: NSScreen, result: Result<CGImage, CaptureError>?)]) -> CaptureError {
        var failure: CaptureError = .captureFailed
        for (_, result) in snapshots {
            guard case .failure(let error)? = result else { continue }
            if case .permissionDenied = error { return error }
            if case .invalidImage = error { failure = error }
            else if case .captureFailed = failure { failure = error }
        }
        return failure
    }

    /// 光标所在屏优先，其余保持系统顺序
    private static func orderedScreens(_ screens: [NSScreen], priority: NSScreen?) -> [NSScreen] {
        guard let priority, let index = screens.firstIndex(where: { $0 === priority }), index > 0 else {
            return screens
        }
        var ordered = screens
        ordered.remove(at: index)
        ordered.insert(priority, at: 0)
        return ordered
    }

    static func acquireScreenSnapshots() async -> [(screen: NSScreen, image: CGImage?)] {
        let snapshots = await streamScreenSnapshots(screens: NSScreen.screens, priority: nil, epoch: nil) { _, _ in }
        return snapshots.map { ($0.screen, try? $0.result?.get()) }
    }

    private func commitRegion(rect: CGRect, window: ScreenshotOverlayWindow) {
        let started = DispatchTime.now().uptimeNanoseconds
        let trace = window.overlayView.captureTrace
        Log.info("Capture", "计时 stage=6 event=confirm t_ns=\(started) \(trace) mode=area")
        let screenFrame = window.frame
        let snapshot = window.overlayView.snapshot
        closeOverlays()
        isCapturing = false
        currentModeTag = "area"      // v267：历史库标签按真实结果写

        // 视图坐标 → 屏幕全局坐标
        let global = rect.offsetBy(dx: screenFrame.origin.x, dy: screenFrame.origin.y)
        // 选区（AppKit 全局，左下原点）——屏幕翻译钉回原位用
        lastSelectionAppKit = global
        let flow = pendingFlow

        let cropStarted = DispatchTime.now().uptimeNanoseconds
        guard let snapshot,
              let image = ImageProcessor.crop(snapshot, rectInPoints: global, screenFrame: screenFrame) else {
            Log.info("Capture", "计时 stage=7 event=crop start_ns=\(cropStarted) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=failed")
            statusMessage = CaptureError.captureFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            Log.error("Capture", "选区截图失败：没有有效的触发时冻结帧")
            Toast.show("截图失败，请重试", icon: "exclamationmark.triangle", isWarning: true)
            finishCaptureSession()
            return
        }
        Log.info("Capture", "计时 stage=7 event=crop start_ns=\(cropStarted) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=success")
        Log.info("Capture", "选区截图使用触发时冻结帧：\(Int(global.width))×\(Int(global.height))pt → \(image.width)×\(image.height)px")
        finishRegion(image, flow: flow, global: global, trace: trace)
    }

    /// 选区截图拿到图之后的收尾（原 commitRegion 的 switch 部分）
    private func finishRegion(_ cropped: CGImage, flow: PendingFlow, global: CGRect,
                              mode: String? = nil, detectQR: Bool = true, trace: String) {
        let generation = captureGeneration
        let modeTag = mode ?? currentModeTag
        let queued = DispatchTime.now().uptimeNanoseconds
        Log.info("Capture", "计时 stage=7 event=enqueue t_ns=\(queued) \(trace) mode=\(modeTag)")
        let save: Bool
        if case .direct(.save) = flow { save = true } else { save = false }
        let directory = save ? saveDirectory : stagingDirectory
        let name = CaptureFileName.make(pixelSize: CGSize(width: cropped.width, height: cropped.height), mode: modeTag)
        snapshotTask = Task { @MainActor in
            // 2026-11-30 C5：原算法与命名保留；整图编码和文件写入移出主线程。
            // 裁剪图会持有整屏冻结帧；复用已编码的 PNG 成图后再交给长期界面。
            let task = Task.detached(priority: .userInitiated) { () -> (stored: (data: Data, url: URL, image: CGImage)?, readyAt: UInt64) in
                var result = "failed"
                defer { Log.info("Capture", "计时 stage=7 event=worker-end t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=\(Task.isCancelled ? "cancelled" : result)") }
                guard !Task.isCancelled else { return (nil, DispatchTime.now().uptimeNanoseconds) }
                let encodeStart = DispatchTime.now().uptimeNanoseconds
                let data = ImageProcessor.pngData(cropped)
                let encodeEnd = DispatchTime.now().uptimeNanoseconds
                Log.info("Capture", "计时 stage=7 event=encode start_ns=\(encodeStart) end_ns=\(encodeEnd) queued_ns=\(queued) \(trace) result=\(data == nil ? "failed" : "success")")
                guard let data else { return (nil, DispatchTime.now().uptimeNanoseconds) }
                let decodeStart = DispatchTime.now().uptimeNanoseconds
                let image = ImageProcessor.cgImage(from: data)
                let decodeEnd = DispatchTime.now().uptimeNanoseconds
                Log.info("Capture", "计时 stage=7 event=decode start_ns=\(decodeStart) end_ns=\(decodeEnd) \(trace) result=\(image == nil ? "failed" : "success")")
                guard let image else { return (nil, DispatchTime.now().uptimeNanoseconds) }
                guard !Task.isCancelled else { return (nil, DispatchTime.now().uptimeNanoseconds) }
                let writeStart = DispatchTime.now().uptimeNanoseconds
                let url = Self.writePNG(data, to: directory, fileName: name)
                let writeEnd = DispatchTime.now().uptimeNanoseconds
                Log.info("Capture", "计时 stage=7 event=write start_ns=\(writeStart) end_ns=\(writeEnd) \(trace) result=\(url == nil ? "failed" : "success") file=\(url?.path ?? "")")
                guard let url else { return (nil, DispatchTime.now().uptimeNanoseconds) }
                result = "success"
                return ((data, url, image), DispatchTime.now().uptimeNanoseconds)
            }
            let completed = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
            let delivered = DispatchTime.now().uptimeNanoseconds
            let stored = completed.stored
            Log.info("Capture", "计时 stage=7 event=main-delivery start_ns=\(completed.readyAt) end_ns=\(delivered) \(trace) result=\(Task.isCancelled || generation != self.captureGeneration ? "cancelled" : (stored == nil ? "failed" : "success"))")
            guard !Task.isCancelled, generation == self.captureGeneration else {
                if let stored {
                    // 只删除本任务新建且尚未登记的文件，不动已有截图。
                    await Task.detached(priority: .utility) {
                        try? FileManager.default.removeItem(at: stored.url)
                    }.value
                }
                return
            }
            guard let (data, url, image) = stored else {
                self.statusMessage = CaptureError.saveFailed.errorDescription
                HapticService.shared.perform(.operationFailed)
                Toast.show("截图暂存失败，请检查磁盘空间", icon: "exclamationmark.triangle", isWarning: true)
                self.finishCaptureSession()
                return
            }
            if !save { self.scheduleStagingCleanup() }
            self.registerCaptured(url: url, data: data, playSound: true, mode: modeTag, trace: trace)
            HapticService.shared.perform(.screenshot)
            if detectQR { self.autoDetectQR(in: image, encodedPNG: data) }
            // v267：右下角拖拽角标整套移除（用户：「之前不是没让你加」）。
            // 截图完成后只保留动作工具条，不再有任何自动浮在右下角的预览窗。
            switch flow {
            case .direct(let action):
                self.apply(action, to: image, url: url, encodedPNG: data, trace: trace)
                self.finishCaptureSession()
            case .toolbar:
                CaptureActionChain.present(image: image, url: url, selectionAppKit: global,
                                           completion: self.takeCaptureSessionCompletion(), trace: trace)
            }
        }
    }

    private func prepareCaptureSession(completion: (() -> Void)? = nil) {
        // 截图入口同步运行于主线程；显式承接动作条的 MainActor 隔离，不另排队。
        MainActor.assumeIsolated {
            // 旧动作条立即沿原清图路径结束；恢复悬浮球的回调移交本轮，避免采集前显示。
            let completions = [takeCaptureSessionCompletion(),
                               CaptureActionChain.sharedPanel?.finishDismissal(), completion].compactMap { $0 }
            cancelCapture(reason: "replace-session")
            captureSessionCompletion = completions.isEmpty ? nil : { completions.forEach { $0() } }
        }
    }

    func handoffToLongScreenshotSelection() -> Int {
        MainActor.assumeIsolated {
            cancelCapture(reason: "long-screenshot-selection")
        }
        return captureGeneration
    }

    private func cancelCapture(reason: String) {
        let cancelledGeneration = captureGeneration
        let trace = captureTrace
        captureGeneration += 1
        Log.info("Capture", "截图会话取消：reason=\(reason) \(trace) t_ns=\(DispatchTime.now().uptimeNanoseconds)")
        // 抓帧还没结束就取消：终止在跑的 screencapture，别让它把下一轮的窗口服务抢走
        snapshotTask?.cancel()
        snapshotTask = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        qrRecognitionTask?.cancel()
        qrRecognitionTask = nil
        isRecognizing = false
        _ = ScreenSnapshot.beginEpoch(reason: "cancel-\(reason)-generation-\(cancelledGeneration)")
        closeOverlays()
        isCapturing = false
        finishCaptureSession()
    }

    private func takeCaptureSessionCompletion() -> (() -> Void)? {
        let completion = captureSessionCompletion
        captureSessionCompletion = nil
        return completion
    }

    private func finishCaptureSession() {
        takeCaptureSessionCompletion()?()
    }

    private func closeOverlays() {
        for window in overlays {
            window.orderOut(nil)
            // 2026-11-24 v293（C6）：双屏各一张 3420×2224 冻结帧 ≈ 30MB，
            // 只 removeAll 的话要等窗口被释放才回收；这里显式断开引用，
            // 取消 / 连按 / 提交后立刻回落，不把上一轮的整屏图带进下一轮。
            window.overlayView.snapshot = nil
        }
        overlays.removeAll()
    }

    // MARK: 全屏截图

    /// 全屏截图：抓鼠标所在屏幕（v162：自适应通道，按系统版本选 SCK/legacy）
    public func captureFullScreen() {
        let entered = DispatchTime.now().uptimeNanoseconds
        let screen = currentScreen()
        let action = defaultAction
        prepareCaptureSession()
        let generation = captureGeneration
        let epoch = ScreenSnapshot.beginEpoch(reason: "full-screen-capture")
        captureEpoch = epoch
        let trace = captureTrace
        Log.info("Capture", "计时 stage=1 event=entry t_ns=\(entered) \(trace) mode=full")
        snapshotTask = Task { @MainActor in
            var outcome = "permission-failed"
            defer { Log.info("Capture", "计时 stage=1 event=task-end t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=\(outcome) cancelled=\(Task.isCancelled) current=\(generation == self.captureGeneration)") }
            guard await ensureScreenRecordingPermission() else {
                guard !Task.isCancelled, generation == self.captureGeneration else { return }
                HapticService.shared.perform(.operationFailed)
                self.finishCaptureSession()
                return
            }
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            guard let screen else {
                outcome = "no-screen"
                HapticService.shared.perform(.operationFailed)
                self.finishCaptureSession()
                return
            }
            self.currentModeTag = "full"   // v130②：历史库模式标签
            Log.info("Capture", "计时 stage=1 event=freeze-start t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) epoch=\(epoch)")

            // v166.7：优先原生像素（screencapture，后台）；失败才回退 1x 的 SCK/legacy
            let result = await ScreenSnapshot.captureScreenForScreenshot(screen, epoch: epoch,
                                                                          generation: generation)
            outcome = "cancelled"
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            guard let result else {
                self.finishCaptureSession()
                return
            }
            switch result {
            case .success(let image):
                outcome = "image-ready"
                self.handle(image, action: action, trace: trace)
            case .failure(let error):
                outcome = "capture-failed"
                self.statusMessage = error.errorDescription
                if case .permissionDenied = error { self.hasPermission = false }
                HapticService.shared.perform(.operationFailed)
                Log.error("Capture", "全屏截图失败")
                // v274：面板此刻没开，只写 statusMessage 用户什么也看不到；
                // 与 commitFullScreen / commitWindow 的失败分支保持一致给 Toast。
                Toast.show(error.localizedDescription, icon: "exclamationmark.triangle", isWarning: true)
                self.finishCaptureSession()
                return
            }
        }
    }

    // MARK: 延时截图（v130 SnowShot 对齐④）

    /// 延时截图：N 秒倒计时后自动截取当前屏幕（Esc 取消；N = 设置项 delaySeconds）
    public func captureDelayed() {
        DelayedCaptureController.shared.start(seconds: delaySeconds)
    }

    private func currentScreen() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    // MARK: 空白桌面单击 = 整屏（v267）

    /// 覆盖层上单击空白处（没有窗口）→ 截这个屏幕。
    ///
    /// 走原生像素通道（screencapture，后台），失败再回退 SCK/legacy 快照；
    /// 拿到图后交给 `finishRegion`，与拖框截图共用一条收尾路径（落盘 + 动作条 + 历史）。
    private func commitFullScreen(screen: NSScreen) {
        let trace = overlays.first(where: { $0.screen === screen })?.overlayView.captureTrace ?? captureTrace
        Log.info("Capture", "计时 stage=6 event=confirm t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) mode=full")
        let flow = pendingFlow
        let snapshot = overlays.first(where: { $0.screen === screen })?.overlayView.snapshot
        closeOverlays()
        isCapturing = false
        currentModeTag = "full"
        let global = screen.frame
        lastSelectionAppKit = global
        guard let snapshot else {
            statusMessage = CaptureError.captureFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            Toast.show("截图失败，请重试", icon: "exclamationmark.triangle", isWarning: true)
            finishCaptureSession()
            return
        }
        Log.info("Capture", "空白单击全屏使用触发时冻结帧：\(snapshot.width)×\(snapshot.height)px")
        Log.info("Capture", "计时 stage=7 event=crop-skip t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=not-needed")
        finishRegion(snapshot, flow: flow, global: global, trace: trace)
    }

    // MARK: 窗口截图（v267：并入自适应，不再是一个独立模式）
    //
    // 证据（docs/窗口识别与传输功能-既有实现彻查.md）：
    //   · 原版 CaptureMode 含 `.window`（specs/06 反汇编还原）；
    //   · 原版二进制反射字段 windows / windowOrder / selectedWindowId /
    //     keyDownMonitor / isClosingWindow → 窗口识别是它选择交互的一部分。
    //
    // v113 我们把它做成了「模式」，v266 又把开关顶到覆盖层上——用户要先选一次
    // 才能动手，v267 按用户要求（「不用自己选择」）合并回一条自适应路径：
    // 窗口识别、拖框、点空白截全屏都在同一个覆盖层里由动作决定。
    // 建窗逻辑仍然只有 beginCapture(flow:) 一处。

    /// ⇧⌥W / 面板「窗口截图」/ 命令面板：v267 起与主截图完全一致。
    ///
    /// 自适应覆盖层本身就会「悬停哪个窗口单击就截哪个」，单独再留一个「强制窗口
    /// 模式」已经没有意义（用户原话：「不用自己选择」）。保留这个方法只为不打断
    /// 既有的热键与调用点，行为等价于 `captureRegion()`。
    public func captureWindow() {
        startCapture(flow: .toolbar)
    }

    /// 提交窗口选择：优先 SCK 窗口级抓取（排除遮挡窗口），回退覆盖层快照裁剪
    private func commitWindow(rect: CGRect, windowID: CGWindowID, clickPoint: CGPoint,
                              window: ScreenshotOverlayWindow) {
        let started = DispatchTime.now().uptimeNanoseconds
        let trace = window.overlayView.captureTrace
        Log.info("Capture", "计时 stage=6 event=confirm t_ns=\(started) \(trace) window=\(windowID)")
        let screenFrame = window.frame
        let snapshot = window.overlayView.snapshot
        closeOverlays()
        isCapturing = false
        currentModeTag = "window"
        // 2026-11-26 修复（二轮 low）：下面要 await SCK 抓窗（最多约 4s），
        // 这期间用户可能已经发起新一轮截图，pendingFlow / currentModeTag 会被覆盖。
        // 先把本轮的分流与标签快照下来，整个收尾只用快照，不再读共享字段。
        let flow = pendingFlow
        let modeTag = "window"
        let generation = captureGeneration

        let global = rect.offsetBy(dx: screenFrame.origin.x, dy: screenFrame.origin.y)
        lastSelectionAppKit = global
        Log.info("Capture", "窗口截图：windowID=\(windowID) rect=\(Int(global.width))×\(Int(global.height))pt @\(Int(global.minX)),\(Int(global.minY))")

        snapshotTask = Task { @MainActor in
            var result = "failed"
            defer { Log.info("Capture", "计时 stage=7 event=window-image start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=\(Task.isCancelled || generation != self.captureGeneration ? "cancelled" : result)") }
            var image: CGImage?
            if windowID != 0, #available(macOS 14.0, *) {
                image = await ScreenSnapshot.captureWindowForScreenshot(
                    windowID: windowID, frozen: snapshot, windowRect: global,
                    clickPoint: clickPoint, screenFrame: screenFrame)
            } else {
                image = snapshot.flatMap { ImageProcessor.crop($0, rectInPoints: global, screenFrame: screenFrame) }
            }
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            guard let image else {
                self.statusMessage = CaptureError.captureFailed.errorDescription
                HapticService.shared.perform(.operationFailed)
                Toast.show("窗口截图失败，请重试", icon: "exclamationmark.triangle", isWarning: true)
                self.finishCaptureSession()
                return
            }
            // 与区域截图同一条收尾路径（落盘 + 广播 + 动作工具条/默认动作）
            // 2026-11-26：用 await 前快照的 flow / modeTag（见上方注释）
            result = "success"
            self.finishRegion(image, flow: flow, global: global, mode: modeTag, trace: trace)
        }
    }

    // MARK: 窗口多选（v264）

    /// 一次截多个窗口：按勾选顺序**纵向拼成一张图**（16pt 间隔、24pt 留白）。
    ///
    /// 为什么拼成一张而不是存多个文件：多选的用途基本是「写文档 / 发群里对比」，
    /// 存成 5 个文件用户还得再拼一次；一张图直接能拖走。
    /// 需要单独文件时，单窗口截图本来就还在。
    private func commitWindows(items: [(rect: CGRect, windowID: CGWindowID, clickPoint: CGPoint)],
                               window: ScreenshotOverlayWindow) {
        let started = DispatchTime.now().uptimeNanoseconds
        let trace = window.overlayView.captureTrace
        Log.info("Capture", "计时 stage=6 event=confirm t_ns=\(started) \(trace) windows=\(items.count)")
        let screenFrame = window.frame
        let snapshot = window.overlayView.snapshot
        closeOverlays()
        isCapturing = false
        currentModeTag = "window"
        guard !items.isEmpty else { finishCaptureSession(); return }
        // 2026-11-26 修复：与 commitWindow 同源——后台抓窗期间可能被新一轮截图覆盖，
        // 逐项收尾的分流与标签先用快照。
        let flow = pendingFlow
        let modeTag = "window"
        let generation = captureGeneration
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        snapshotTask = Task { @MainActor in
            let composeTask = Task.detached(priority: .userInitiated) { () -> (image: CGImage?, count: Int) in
                // 2026-12-02：整批从后台开工起共用 4s，逐窗不再重复排队或重置预算。
                let budget = CaptureBudget.seconds(CaptureBudget.channelSeconds)
                var images: [CGImage] = []
                for item in items {
                    guard !Task.isCancelled else { return (nil, 0) }
                    var image: CGImage?
                    let global = item.rect.offsetBy(dx: screenFrame.origin.x, dy: screenFrame.origin.y)
                    if item.windowID != 0, #available(macOS 14.0, *) {
                        image = ScreenSnapshot.captureWindowForScreenshotSync(
                            windowID: item.windowID, frozen: snapshot, windowRect: global,
                            clickPoint: item.clickPoint, screenFrame: screenFrame, budget: budget)
                    } else {
                        image = snapshot.flatMap {
                            ImageProcessor.crop($0, rectInPoints: global, screenFrame: screenFrame)
                        }
                    }
                    guard !Task.isCancelled else { return (nil, 0) }
                    if let image { images.append(image) }
                }
                guard !images.isEmpty else { return (nil, 0) }
                return (Self.composeVertically(images, darkAppearance: dark), images.count)
            }
            let composed = await withTaskCancellationHandler {
                await composeTask.value
            } onCancel: {
                composeTask.cancel()
            }
            Log.info("Capture", "计时 stage=7 event=windows-compose start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) count=\(composed.count) image=\(composed.image != nil) cancelled=\(Task.isCancelled) current=\(generation == self.captureGeneration)")
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            guard composed.count > 0 else {
                HapticService.shared.perform(.operationFailed)
                Toast.show("窗口截图失败，请重试", icon: "exclamationmark.triangle", isWarning: true)
                self.finishCaptureSession()
                return
            }
            guard let image = composed.image else {
                HapticService.shared.perform(.operationFailed)
                Toast.show("窗口图片合成失败", icon: "exclamationmark.triangle", isWarning: true)
                self.finishCaptureSession()
                return
            }
            Log.info("Capture", "窗口多选：\(composed.count) 个窗口 → \(image.width)×\(image.height)px")
            self.lastSelectionAppKit = .zero
            // 2026-11-26：用 await 前快照的 flow / modeTag
            self.finishRegion(image, flow: flow, global: .zero, mode: modeTag, detectQR: false, trace: trace)
        }
    }

    /// 纵向拼接（深/浅色背景跟随系统外观，避免白底图和暗色界面打架）
    static func composeVertically(_ images: [CGImage], darkAppearance: Bool? = nil) -> CGImage? {
        guard !Task.isCancelled, !images.isEmpty else { return nil }
        let gap: CGFloat = 16
        let pad: CGFloat = 24
        var maxW = images.map { CGFloat($0.width) }.max() ?? 0
        var totalH = images.reduce(0) { $0 + CGFloat($1.height) }
            + gap * CGFloat(max(0, images.count - 1)) + pad * 2
        guard maxW > 0, totalH > 0 else { return nil }

        // 内存闸门：超过 120MP 等比缩（一张 6K 竖拼十张会到 300MP）
        let maxPixels: CGFloat = 120_000_000
        let scale = min(1, sqrt(maxPixels / (maxW * totalH)))
        maxW *= scale
        totalH *= scale

        let width = Int(maxW.rounded()), height = Int(totalH.rounded())
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        let dark = darkAppearance ?? (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        let bg = dark ? CGColor(gray: 0.13, alpha: 1) : CGColor(gray: 0.96, alpha: 1)
        ctx.setFillColor(bg)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high

        var y = CGFloat(height) - pad * scale
        for image in images {
            guard !Task.isCancelled else { return nil }
            let w = CGFloat(image.width) * scale
            let h = CGFloat(image.height) * scale
            let x = (CGFloat(width) - w) / 2
            ctx.draw(image, in: CGRect(x: x, y: y - h, width: w, height: h))
            y -= h + gap * scale
        }
        return ctx.makeImage()
    }

    // MARK: 产出分流

    /// 统一收尾：落盘 + 事件广播 + 按动作分流
    ///
    /// - Parameter mode: 历史库模式标签。异步收尾路径必须在 await 前把标签快照传进来，
    ///   否则登记时读到的 `currentModeTag` 可能已被下一轮截图改写（2026-11-26 修复）。
    private func handle(_ image: CGImage, action: CaptureDefaultAction, mode: String? = nil, trace: String) {
        Log.info("Capture", "计时 stage=7 event=crop-skip t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=not-needed")
        finishRegion(image, flow: .direct(action), global: lastSelectionAppKit, mode: mode, trace: trace)
    }

    /// 登记一张已落盘的截图：刷新最近列表 + 可选提示音 + 事件广播。
    /// 供截图主流程与标注保存复用，保证两条链路行为一致。
    /// v130（SnowShot 对齐）②：同时写入截图历史库（缩略图 + 可检索，上限 500 条）。
    public func registerCaptured(url: URL, data: Data, playSound: Bool = false, mode: String? = nil, trace: String = "") {
        let started = DispatchTime.now().uptimeNanoseconds
        defer { Log.info("Capture", "计时 stage=8 event=register start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) file=\(url.path) result=dispatched") }
        recent.insert(CapturedImage(url: url, createdAt: Date()), at: 0)
        if recent.count > 60 { recent = Array(recent.prefix(60)) }
        if playSound, Preferences.shared.value(Preferences.Keys.captureSound, default: true) { playShutterSound() }
        // v130②：历史入库（异步生成缩略图；mode 缺省用本次截图入口标签）
        CaptureHistoryStore.shared.record(url: url, mode: mode ?? currentModeTag)
        lastHistoryPath = url.path
        NotificationCenter.default.post(name: .tutorialScreenshotCaptured, object: nil,
                                        userInfo: ["path": url.path])
        // 不直接调用剪贴板模块：由 App 层接线把这条回调接到剪贴板历史入库
        CaptureEventBus.onImageCaptured?(url, data, trace)
    }

    /// 对已有截图执行某个动作（面板里点最近截图时用）
    public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL,
                      encodedPNG: Data? = nil, trace: String = "") {
        let started = DispatchTime.now().uptimeNanoseconds
        defer { Log.info("Capture", "计时 stage=8 event=action-dispatched start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) file=\(url.path) action=\(action.rawValue)") }
        switch action {
        case .save:
            // 屏幕级反馈（2026-10-18 用户实障「截图后没有提示」）：
            // 此前保存分支只写 statusMessage，而该字段只在主面板的截图页里渲染，
            // 用户按 ⌥S 截完图时面板是关着的 → 落盘成功却没有任何可见确认。
            // 原版对应文案 Saved Successfully（zh-Hans「已保存」）。
            Toast.show("已保存", icon: "checkmark.circle.fill")
            statusMessage = "已保存到 \(url.lastPathComponent)"
        case .clipboard:
            let copied = copyToPasteboard(image, encodedPNG: encodedPNG ?? ImageProcessor.pngData(image))
            Log.info("Capture", "计时 stage=8 event=clipboard-result t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) file=\(url.path) copied=\(copied)")
            guard copied else { return }
            Toast.show("截图已复制", icon: "checkmark.circle.fill")   // spec 13 §4：截图复制场景
            statusMessage = "已复制到剪贴板"
        case .ocr:
            if let encodedPNG {
                recognize(imageData: encodedPNG, historyPath: url.path, trace: trace)
            } else {
                recognize(image, historyPath: url.path, trace: trace)
            }
        case .pin:
            PinnedScreenshotManager.shared.show(image: image)
            Toast.show("已钉在屏幕上", icon: "pin.fill")
            statusMessage = "已钉在屏幕上"
        case .screenTranslate:
            // 钉回原选区位置（无选区上下文时 nil → 贴图默认错位平铺）
            ScreenTranslator.run(image: image, pinOrigin: lastSelectionAppKit.isNull ? nil : lastSelectionAppKit.origin)
        case .annotate:
            AnnotationEditorController.shared.open(image: image)
        case .beautify:
            BeautifyController.shared.show(image: image)
        }
    }

    /// 对最近截图文件执行动作
    public func apply(_ action: CaptureDefaultAction, to url: URL) {
        if action == .pin {
            pin(url: url)
            return
        }
        guard let image = ImageProcessor.cgImage(from: url) else { return }
        apply(action, to: image, url: url)
    }

    // MARK: 落盘 / 剪贴板 / 提示音

    /// 写入 PNG 到**用户保存目录**（下载目录 / 设置里的路径）
    @discardableResult
    public func savePNG(_ data: Data, pixelSize: CGSize = .zero) -> URL? {
        writePNG(data, to: saveDirectory, pixelSize: pixelSize)
    }

    /// 写入 PNG 到**私有暂存目录**（动作条各工具都拿到这个 URL，但不算用户保存）
    @discardableResult
    public func stagePNG(_ data: Data, pixelSize: CGSize = .zero) -> URL? {
        let url = writePNG(data, to: stagingDirectory, pixelSize: pixelSize)
        // 2026-11-26 修复（二轮 low）：原来只写不清理——用户只点复制/识别/钉住时，
        // 每张截图都在私有目录留一个 1-3MB 的 PNG，工作区无上限、无保留期。
        // 这里每写成功一次就排一次后台清理（自带节流，见 scheduleStagingCleanup）。
        if url != nil { scheduleStagingCleanup() }
        return url
    }

    /// 暂存目录是否已排了一次后台清理（避免每次截图都排一个 Task）
    private var stagingCleanupScheduled = false

    /// 暂存目录清理：后台执行，不占主线程。
    private func scheduleStagingCleanup() {
        guard !stagingCleanupScheduled else { return }
        stagingCleanupScheduled = true
        let dir = stagingDirectory
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let removed = Self.pruneStagingDirectory(dir)
            if removed > 0 {
                Log.info("Capture", "暂存目录清理：删除 \(removed) 个旧暂存文件（\(dir.path)）")
            }
            DispatchQueue.main.async { self?.stagingCleanupScheduled = false }
        }
    }

    /// 2026-11-26（存储治理）：引导期清理入口。CaptureModule.start() 调用；
    /// 幂等（同一次进程生命周期只跑一次后台任务），不初始化单例。
    private static var stagingLaunchCleanupDone = false
    static func cleanupStagingAtLaunch() {
        guard !stagingLaunchCleanupDone else { return }
        stagingLaunchCleanupDone = true
        DispatchQueue.global(qos: .utility).async {
            let dir = AppDirectories.sub("screenshots")
            let removed = pruneStagingDirectory(dir)
            if removed > 0 {
                Log.info("Capture", "启动暂存清理：删除 \(removed) 个旧暂存文件（\(dir.path)）")
            }
        }
    }

    /// 保留最新 200 个暂存文件；超出的按「超过 3 天」删，再超出 400 个则不看年龄也删，
    /// 给磁盘占用一个硬上限（约 400 张 × 1-3MB）。近期文件不动，避免误删仍在用的 URL。
    private static func pruneStagingDirectory(_ dir: URL) -> Int {
        let fm = FileManager.default
        let keySet: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keySet),
                                                      options: [.skipsHiddenFiles]) else { return 0 }
        let pngs = files.filter { $0.pathExtension.lowercased() == "png" }
        let keepNewest = 200
        guard pngs.count > keepNewest else { return 0 }
        let sorted = pngs.map { url in
            (url: url, date: (try? url.resourceValues(forKeys: keySet))?.contentModificationDate ?? .distantPast)
        }.sorted { $0.date > $1.date }
        let maxAge: TimeInterval = 3 * 24 * 3600
        let hardLimit = keepNewest * 2
        let now = Date()
        var removed = 0
        for (index, file) in sorted.enumerated() where index >= keepNewest {
            let (url, date) = file
            guard index >= hardLimit || now.timeIntervalSince(date) > maxAge else { continue }
            if (try? fm.removeItem(at: url)) != nil { removed += 1 }
        }
        return removed
    }

    private func writePNG(_ data: Data, to dir: URL, pixelSize: CGSize = .zero) -> URL? {
        Self.writePNG(data, to: dir, fileName: Self.newFileName(pixelSize: pixelSize))
    }

    private static func writePNG(_ data: Data, to dir: URL, fileName: String) -> URL? {
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var url = dir.appendingPathComponent(fileName)
            // 2026-11-25（二轮复核）：模板不含 {random}/{seq} 时，同日第二张会静默覆盖第一张
            //（丢图无提示）。同名时按 -2、-3 追加序号，并以 .withoutOverwriting 兜底。
            if FileManager.default.fileExists(atPath: url.path) {
                let stem = url.deletingPathExtension().lastPathComponent
                for idx in 2...99 {
                    let candidate = dir.appendingPathComponent("\(stem)-\(idx).png")
                    if !FileManager.default.fileExists(atPath: candidate.path) { url = candidate; break }
                }
            }
            try data.write(to: url, options: .withoutOverwriting)
            return url
        } catch {
            Log.error("Capture", "保存截图失败: \(error.localizedDescription)")
            return nil
        }
    }

    /// 把暂存的截图正式保存到下载目录（动作条「保存」按钮）
    ///
    /// 复制而非移动：动作条上保存之后用户还可能点「空投 / 钉住」，那些工具仍要读原 URL。
    @discardableResult
    public func commitToSaveDirectory(staged url: URL) -> URL? {
        let dir = saveDirectory
        // 已经在保存目录里（默认动作就是「保存到文件夹」的直连路径）→ 不再复制一份
        if url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL {
            Toast.show("已保存", icon: "checkmark.circle.fill")
            return url
        }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // 2026-11-25（二轮复核）：文件名模板的 {w}/{h} 需要真实像素尺寸，漏传会落成 0x0
            let dest = dir.appendingPathComponent(Self.newFileName(pixelSize: Self.pixelSize(of: url)))
            try FileManager.default.copyItem(at: url, to: dest)
            recent.removeAll { $0.url == url }
            recent.insert(CapturedImage(url: dest, createdAt: Date()), at: 0)
            lastHistoryPath = dest.path
            Log.info("Capture", "保存到用户目录：\(dest.path)")
            Toast.show("已保存到 \(dir.lastPathComponent)", icon: "checkmark.circle.fill")
            statusMessage = "已保存到 \(dest.lastPathComponent)"
            return dest
        } catch {
            Log.error("Capture", "保存到用户目录失败: \(error.localizedDescription)")
            Toast.show("保存失败，请检查保存路径", icon: "exclamationmark.triangle", isWarning: true)
            return nil
        }
    }

    /// v264：文件名交给模板引擎（设置 → 截图 → 文件命名）。
    /// 默认模板与旧版输出完全一致，老用户不会发现名字变了。
    private static func newFileName(pixelSize: CGSize = .zero) -> String {
        CaptureFileName.make(pixelSize: pixelSize, mode: shared.currentModeTag)
    }

    /// 读图片文件的真实像素尺寸（ImageIO 只读头，不解码整图）
    private static func pixelSize(of url: URL) -> CGSize {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return .zero }
        return CGSize(width: w, height: h)
    }

    public func copyToPasteboard(_ image: CGImage) -> Bool {
        copyToPasteboard(image, encodedPNG: ImageProcessor.pngData(image))
    }

    func copyToPasteboard(_ image: CGImage, encodedPNG: Data?) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let data = encodedPNG {
            pasteboard.setData(data, forType: NSPasteboard.PasteboardType("public.png"))
        }
        let copied = pasteboard.writeObjects([ImageProcessor.nsImage(image)])
        if !copied {
            Toast.show("复制失败：未能写入截图", icon: "exclamationmark.triangle", isWarning: true)
        } else {
            NotificationCenter.default.post(name: .tutorialScreenshotCopied, object: nil,
                                            userInfo: ["path": lastHistoryPath ?? ""])
        }
        return copied
    }

    private func playShutterSound() {
        NSSound(named: NSSound.Name("Pop"))?.play()
    }

    // MARK: 最近截图

    /// 扫描「暂存 + 用户保存」两个目录，刷新最近截图列表
    ///
    /// v235：截图默认只进私有暂存目录，用户点保存才进下载目录；
    /// 列表要把两边都算上，否则未保存的截图在面板里看不到。
    public func reloadRecent() {
        // 2026-11-25（二轮复核 medium）：本函数会被 init 同步调用，而它要扫
        // ~/Downloads + 暂存目录。未授权时目录枚举会卡在 TCC 上，首个访问点又常在
        // 主线程（快捷键/面板 @StateObject）——按下截图后可能长时间没有覆盖层
        // （v228 已有同结论，init 这条路径漏改）。扫描挪后台，回主线程赋值。
        let dirs = [saveDirectory, stagingDirectory]
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let items = Self.scanCapturedImages(in: dirs)
            DispatchQueue.main.async { self?.recent = items }
        }
    }

    /// 后台扫描截图目录（最多 60 条，按修改时间倒序）
    private static func scanCapturedImages(in dirs: [URL]) -> [CapturedImage] {
        let fm = FileManager.default
        let allowed: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff"]
        var seen: Set<String> = []
        var items: [CapturedImage] = []
        for dir in dirs {
            guard let urls = try? fm.contentsOfDirectory(at: dir,
                                                         includingPropertiesForKeys: [.contentModificationDateKey],
                                                         options: [.skipsHiddenFiles]) else { continue }
            for url in urls {
                guard allowed.contains(url.pathExtension.lowercased()),
                      !seen.contains(url.path) else { continue }
                seen.insert(url.path)
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    ?? Date.distantPast
                items.append(CapturedImage(url: url, createdAt: date))
            }
        }
        return Array(items.sorted { $0.createdAt > $1.createdAt }.prefix(60))
    }

    /// 读取已有缩略图缓存；未命中时由 loadThumbnail 在后台生成。
    public func thumbnail(for url: URL, maxSide: CGFloat = 240) -> NSImage? {
        thumbCache.object(forKey: url as NSURL)
    }

    @MainActor
    public func loadThumbnail(for url: URL, maxSide: CGFloat = 240) async -> NSImage? {
        if let cached = thumbnail(for: url, maxSide: maxSide) { return cached }
        let maxPixelSize = Int(maxSide.rounded(.up))
        let task = Task.detached(priority: .utility) { () -> CGImage? in
            guard !Task.isCancelled, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        let cgImage = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled, let cgImage else { return nil }
        let image = ImageProcessor.nsImage(cgImage)
        thumbCache.setObject(image, forKey: url as NSURL,
                             cost: Int(image.size.width * image.size.height * 4))
        return image
    }

    // MARK: OCR

    /// 识别一张图（结果写入 ocrText，并广播给剪贴板等模块）
    public func recognize(_ image: CGImage, historyPath: String? = nil, trace: String = "") {
        guard let data = ImageProcessor.pngData(image) else { HapticService.shared.perform(.operationFailed); return }
        recognize(imageData: data, historyPath: historyPath, trace: trace)
    }

    /// v139：动作条「翻译」——识字后直接打开结果窗的翻译页签（自动提取并翻译）
    public func recognizeAndTranslate(_ image: CGImage, trace: String = "") {
        guard let data = ImageProcessor.pngData(image) else { HapticService.shared.perform(.operationFailed); return }
        recognize(imageData: data, autoTranslate: true, trace: trace)
    }

    // MARK: v224 「复制并识别 / 复制并翻译」——打开结果窗，由用户自己选文字复制

    /// 识别后**总是**打开结果窗（不受「识别后显示结果窗」偏好影响）
    ///
    /// 用户：「不是直接复制到剪贴板，而是应该打开之前那个单独窗口，
    /// 信息可以让用户手动选择」。所以这两个动作不再自动写剪贴板，
    /// 窗口里可以框选、可以点复制、可以切翻译页签。
    public func recognizeShowing(_ image: CGImage, trace: String = "") {
        guard let data = ImageProcessor.pngData(image) else { HapticService.shared.perform(.operationFailed); return }
        recognize(imageData: data, forceWindow: true, trace: trace)
    }

    public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false,
                          historyPath: String? = nil, trace: String = "") {
        recognitionTask?.cancel()
        let generation = captureGeneration
        let historyPath = historyPath ?? lastHistoryPath
        let started = DispatchTime.now().uptimeNanoseconds
        isRecognizing = true
        statusMessage = nil
        recognitionTask = Task { @MainActor in
            var result = "failed"
            defer {
                Log.info("Capture", "计时 stage=8 event=ocr-task-end start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) file=\(historyPath ?? "") result=\(result) cancelled=\(Task.isCancelled) current=\(generation == self.captureGeneration)")
                if !Task.isCancelled, generation == self.captureGeneration {
                    self.isRecognizing = false
                    self.recognitionTask = nil
                }
            }
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            do {
                let text = try await OCRService.shared.recognizeText(imageData: imageData, quality: .thorough)
                result = text.isEmpty ? "empty" : "success"
                Log.info("Capture", "计时 stage=8 event=ocr-result t_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) file=\(historyPath ?? "") empty=\(text.isEmpty)")
                guard !Task.isCancelled, generation == self.captureGeneration else { return }
                self.ocrText = text
                self.statusMessage = text.isEmpty ? CaptureError.noText.errorDescription : nil
                // spec 13 §4：未读取到文字场景（0x10000d45c，空识别结果分支）
                if text.isEmpty {
                    Toast.show("未读取到文字", icon: "exclamationmark.circle.fill")
                    HapticService.shared.perform(.operationFailed)
                }
                if !text.isEmpty {
                    let tutorialActive = QuickTutorialController.shared.isScreenshotActive
                    if tutorialActive {
                        NotificationCenter.default.post(name: .tutorialScreenshotOCRCompleted, object: nil,
                                                        userInfo: ["path": historyPath ?? ""])
                    }
                    HapticService.shared.perform(.ocr)
                    CaptureEventBus.onTextRecognized?(text)
                    // v130（SnowShot 对齐）②：OCR 文本回填截图历史（历史窗可按文本搜索）
                    if let p = historyPath {
                        CaptureHistoryStore.shared.updateOCR(path: p, text: text)
                    }
                    // 弹出「原文对照 + 识别文本」结果窗（B5）
                    // v264：静默模式 —— 只弹一条 N 秒的提示，不打断连续识别；
                    // 文本同时写进剪贴板，用户可以直接粘贴。
                    if CaptureOCRNotify.isSilent, !forceWindow, !autoTranslate, !inline {
                        self.copyOCRText()
                        CaptureOCRNotify.show(text: text)
                        return
                    }
                    if !inline, forceWindow || self.ocrShowResultWindow || autoTranslate
                        || tutorialActive,
                       let cg = ScreenshotOCRDirectImageStore.shared.image(for: imageData) {
                        ScreenshotOCRWindowController.shared.show(sourceImage: cg, imageData: imageData,
                                                                  text: text, autoTranslate: autoTranslate)
                    }
                }
            } catch {
                result = error.isLLMCancellation ? "cancelled" : "failed"
                guard !Task.isCancelled, generation == self.captureGeneration,
                      !error.isLLMCancellation else { return }
                Toast.show("文字识别失败", icon: "exclamationmark.circle.fill")   // spec 13 §4：OCR 失败场景
                HapticService.shared.perform(.operationFailed)
                self.statusMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                Log.error("Capture", "OCR 失败: \(error.localizedDescription)")
            }
        }
    }

    /// 复制 OCR 结果到剪贴板
    public func copyOCRText() {
        guard !ocrText.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(ocrText, forType: .string) else {
            statusMessage = "复制失败：未能写入识别结果"
            Toast.show(statusMessage!, icon: "exclamationmark.triangle", isWarning: true)
            return
        }
        statusMessage = "识别结果已复制"
    }

    // MARK: 二维码自动检测（v130 SnowShot 对齐⑤）
    //
    // v130 起截图链路已接入真正的二维码识别（QRCodeRecognizer / VNDetectBarcodesRequest），
    // 之前的 TODO「二维码识别失败提示无挂点」就地闭环：识别失败 = 静默（不弹错），
    // 命中时弹结果窗二维码页签 + Toast（见 autoDetectQR）。

    func recognizeQR(_ image: CGImage) {
        qrRecognitionTask?.cancel()
        qrRecognitionTask = QRCodeRecognizer.run(image: image)
    }

    /// 截图完成后自动检测二维码：命中 → 结果窗「二维码」页签展示 payload（可打开/复制）
    private func autoDetectQR(in image: CGImage, encodedPNG: Data) {
        let generation = captureGeneration
        // 连续截图时终止旧 Vision 请求，不能只在完成后丢弃仍持有图片和 PNG 的旧回调。
        qrRecognitionTask?.cancel()
        qrRecognitionTask = QRCodeRecognizer.recognize(image) { [weak self] payloads in
            guard let self, generation == self.captureGeneration else { return }
            self.qrRecognitionTask = nil
            guard !payloads.isEmpty else { return }
            self.qrPayloads = payloads
            Toast.show("识别到 \(payloads.count) 个二维码", icon: "qrcode.viewfinder")
            // 与 OCR 结果窗合并展示（同一面板加二维码页签）
            ScreenshotOCRWindowController.shared.show(sourceImage: image, imageData: encodedPNG,
                                                      text: "", qrPayloads: payloads, selectQR: true)
        }
    }

    // MARK: 长截图 / 钉图


    /// 拼接结果及其后台编码 PNG 的落盘与列表刷新（主线程调用）。
    @discardableResult
    public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL? {
        guard let data = pngData else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        let fileName = CaptureFileName.make(pixelSize: CGSize(width: image.width, height: image.height), mode: "long")
        guard let url = Self.writePNG(data, to: saveDirectory, fileName: fileName) else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        recent.insert(CapturedImage(url: url, createdAt: Date()), at: 0)
        if recent.count > 60 { recent = Array(recent.prefix(60)) }
        CaptureHistoryStore.shared.record(url: url, mode: "long")   // v130②：长截图入历史
        lastHistoryPath = url.path
        CaptureEventBus.onImageCaptured?(url, data, "")
        let total = overlaps.reduce(0, +)
        statusMessage = "长截图已保存（重叠 \(total) 像素）"
        HapticService.shared.perform(.screenshot)
        return url
    }

    /// 把一张图钉到屏幕上
    public func pin(url: URL) {
        self.pinImageDecodeQueue.async {
            guard let image = ImageProcessor.cgImage(from: url) else { return }
            DispatchQueue.main.async {
                PinnedScreenshotManager.shared.show(image: image)
            }
        }
    }

    // MARK: 长截图（被动式滚轮采捕，spec 15）

    /// 长截图入口：选区确认后进入滚动采捕会话（面板 / CaptureMode.long 调用）
    public func captureLongScreenshot() {
        LongScreenshotCoordinator.shared.beginSelection()
    }

    // MARK: 标注编辑

    /// 进入标注编辑器（B3⑥）：对指定图片文件
    public func annotate(url: URL) {
        AnnotationEditorController.shared.open(url: url)
    }

    /// 进入标注编辑器：优先标注最近一张截图，返回是否成功打开
    @discardableResult
    public func annotateLatest() -> Bool {
        AnnotationEditorController.shared.openLatest()
    }
}
