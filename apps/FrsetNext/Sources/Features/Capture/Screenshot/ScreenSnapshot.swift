import AppKit
import CoreGraphics
import CoreVideo
import ImageIO
import ScreenCaptureKit
import Foundation

// MARK: - 屏幕快照来源

/// 后台抓帧与后续通道共享的时间预算（2026-11-24 v293）。
///
/// 旧实现每条通道各自写死 4s：原生 BMP 4s（超时）→ PNG 再 4s → SCK 再 4s，
/// 极端情况下一次截图会在关键路径上串行等 12s，用户只看到「按了没反应」。
/// 目标列表有界补位；预算从后台实际开始时建立，后续通道只拿剩余时间，绝不叠加。
struct CaptureBudget: Sendable {
    /// 单调时钟 deadline（uptimeNanoseconds）
    let deadline: UInt64
    /// 沿用既有 4s 执行窗口；异步入口在后台实际开始时建立，后续通道共享。
    static let channelSeconds: Double = 4.0

    static func seconds(_ seconds: Double) -> CaptureBudget {
        CaptureBudget(deadline: DispatchTime.now().uptimeNanoseconds
                      + UInt64(max(0, seconds) * 1_000_000_000))
    }

    var expired: Bool { DispatchTime.now().uptimeNanoseconds >= deadline }
}


/// 抓屏通道：
/// - ScreenCaptureKit（macOS 14+）：原作技术栈（otool 实证已链接该框架），异步、不含光标；
/// - CGWindowListCreateImage：低版本回退，同步，覆盖层快照（放大镜）也走这条路。
enum ScreenSnapshot {

    private final class SynchronousCaptureResult<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Value?

        func store(_ result: Value) {
            lock.lock()
            self.result = result
            lock.unlock()
        }

        func load() -> Value? {
            lock.lock()
            defer { lock.unlock() }
            return result
        }
    }

    @available(macOS 12.3, *)
    static func captureError(for error: Error) -> CaptureError {
        if let error = error as? CaptureError { return error }
        if let error = error as? SCStreamError, error.code == .userDeclined { return .permissionDenied }
        return .captureFailed
    }

    // MARK: 旧 API 兼容层（2026-10-18 修复「长截屏不可用 / 区域截图黑屏」）
    //
    // `CGWindowListCreateImage` 在 macOS 15.0 被系统 obsoleted（SDK 标注，
    // 运行时直接返回 nil）——长截图采帧（LongScreenshotSession.captureFrame）
    // 与区域截图/长截图选区快照全依赖它，导致：
    //   · 长截图：采帧连续失败 → state=.failed → "长截图采捕连续失败，会话终止"
    //   · 区域截图：覆盖层底图 nil → 确认后 "截图失败"
    // 系统兼容实现仍在（dlsym 实测 macOS 15 返回有效图，2x Retina），
    // 与引擎侧 frset_barwidgets.m 用 dlsym 取 CGDisplayCreateImageForRect 同款手法。
    private typealias LegacyCreateImageFn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    private static let legacyCreateImage: LegacyCreateImageFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let sym = dlsym(handle, "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(sym, to: LegacyCreateImageFn.self)
    }()

    /// 旧 API 的动态入口（保留原始 option 值；系统未移除时与原生调用等价）
    static func legacyCapture(rect: CGRect,
                              option: CGWindowListOption,
                              windowID: CGWindowID = 0,
                              imageOption: CGWindowImageOption = [.bestResolution]) -> CGImage? {
        guard let fn = legacyCreateImage else { return nil }
        return fn(rect, option.rawValue, UInt32(windowID), imageOption.rawValue)?.takeRetainedValue()
    }

    /// 同步抓屏（覆盖层快照 / 回退路径都用）
    static func cgCapture(rect: CGRect) -> CGImage? {
        legacyCapture(rect: rect, option: .optionOnScreenOnly, imageOption: [.bestResolution])
    }

    /// NSScreen.frame（左下原点、Y 向上）→ CG 全局显示坐标（主屏左上角为原点、Y 向下）。
    /// 单屏或横向排列时结果与 frame 一致；垂直堆叠的多屏必须转换，否则抓屏区域会错位。
    static func cgRect(for screen: NSScreen) -> CGRect {
        let frame = screen.frame
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
        return CGRect(x: frame.minX,
                      y: primaryHeight - frame.maxY,
                      width: frame.width, height: frame.height)
    }

    /// 抓取整块屏幕（含多屏坐标转换）
    static func cgCapture(screen: NSScreen) -> CGImage? {
        cgCapture(rect: cgRect(for: screen))
    }

    /// 一次 32×32 缩略采样同时给出「尺寸/透明度可用」与「是否纯色」。
    ///
    /// 2026-11-23：旧实现为同一张 7.6MP 整屏图各画一次 16×16（透明度）和 32×32（纯色），
    /// 两次全图缩放都在截图关键路径上。现在合并成一次，并把插值固定 `.none`
    /// （默认高质量缩放会把整张 3420×2224 重新采样一遍，满载时是几十毫秒）。
    /// 判定阈值按采样点数等比换算：244/256 → 976/1024。
    struct ImageProbe {
        let usable: Bool
        let monochrome: SIMD3<Int>?
    }

    static func probe(_ image: CGImage, size: CGSize, opaque: Bool = true) -> ImageProbe {
        guard size.width > 0, size.height > 0,
              CGFloat(image.width) >= size.width, CGFloat(image.height) >= size.height,
              abs(CGFloat(image.width) / CGFloat(image.height) - size.width / size.height) <= 0.02 else {
            return ImageProbe(usable: false, monochrome: nil)
        }
        guard let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
                                      bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return ImageProbe(usable: true, monochrome: nil) }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        let pixels = data.bindMemory(to: UInt8.self, capacity: 32 * 32 * 4)
        var opaqueCount = 0
        var anyAlpha = false
        var minimum = [255, 255, 255]
        var maximum = [0, 0, 0]
        for index in 0..<1024 {
            let offset = index * 4
            let alpha = Int(pixels[offset + 3])
            if alpha >= 240 { opaqueCount += 1 }
            if alpha > 0 { anyAlpha = true }
            for channel in 0..<3 {
                let value = Int(pixels[offset + channel])
                minimum[channel] = min(minimum[channel], value)
                maximum[channel] = max(maximum[channel], value)
            }
        }
        let usable = opaque ? opaqueCount >= 976 : anyAlpha
        var monochrome: SIMD3<Int>?
        if (0..<3).allSatisfy({ maximum[$0] - minimum[$0] <= 1 }) {
            monochrome = SIMD3((minimum[0] + maximum[0]) / 2,
                               (minimum[1] + maximum[1]) / 2,
                               (minimum[2] + maximum[2]) / 2)
        }
        return ImageProbe(usable: usable, monochrome: monochrome)
    }

    static func isUsableImage(_ image: CGImage, size: CGSize, opaque: Bool = true) -> Bool {
        probe(image, size: size, opaque: opaque).usable
    }

    static func windowImageMatchesFrozen(_ image: CGImage, frozen: CGImage,
                                         windowRect: CGRect, clickPoint: CGPoint,
                                         screenFrame: CGRect) -> Bool {
        guard image.width > 0, image.height > 0, frozen.width > 0, frozen.height > 0,
              windowRect.width > 0, windowRect.height > 0,
              screenFrame.width > 0, screenFrame.height > 0 else { return false }
        let visibleRect = windowRect.intersection(screenFrame)
        guard visibleRect.contains(clickPoint) else { return false }
        let clickX = min(max(Int((clickPoint.x - windowRect.minX) / windowRect.width
                                 * CGFloat(image.width)), 0), image.width - 1)
        let clickY = min(max(Int((windowRect.maxY - clickPoint.y) / windowRect.height
                                 * CGFloat(image.height)), 0), image.height - 1)
        let frozenClickX = min(max(Int((clickPoint.x - screenFrame.minX) / screenFrame.width
                                       * CGFloat(frozen.width)), 0), frozen.width - 1)
        let frozenClickY = min(max(Int((screenFrame.maxY - clickPoint.y) / screenFrame.height
                                       * CGFloat(frozen.height)), 0), frozen.height - 1)
        guard let clicked = pixelColor(image, x: clickX, y: clickY),
              let frozenClicked = pixelColor(frozen, x: frozenClickX, y: frozenClickY),
              sameColor(clicked, frozenClicked) else { return false }
        for fy in [0.25, 0.5, 0.75] {
            for fx in [0.25, 0.5, 0.75] {
                let screenX = visibleRect.minX + visibleRect.width * fx
                let screenY = visibleRect.maxY - visibleRect.height * fy
                let imageX = min(max(Int((screenX - windowRect.minX) / windowRect.width
                                         * CGFloat(image.width)), 0), image.width - 1)
                let imageY = min(max(Int((windowRect.maxY - screenY) / windowRect.height
                                         * CGFloat(image.height)), 0), image.height - 1)
                let frozenX = min(max(Int((screenX - screenFrame.minX) / screenFrame.width
                                          * CGFloat(frozen.width)), 0), frozen.width - 1)
                let frozenY = min(max(Int((screenFrame.maxY - screenY) / screenFrame.height
                                          * CGFloat(frozen.height)), 0), frozen.height - 1)
                guard let candidate = pixelColor(image, x: imageX, y: imageY),
                      let reference = pixelColor(frozen, x: frozenX, y: frozenY),
                      sameColor(candidate, reference) else { return false }
            }
        }
        return true
    }

    /// 截图代次（2026-11-23）：连按快捷键时，上一轮的 screencapture 必须能被叫停。
    /// 旧实现只挡「旧图不铺覆盖层」，进程仍在跑，和新的抢 WindowServer —— 越按越慢。
    private final class CaptureEpochCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        func next() -> Int {
            lock.lock(); defer { lock.unlock() }
            value += 1
            return value
        }

        func isCurrent(_ candidate: Int) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return value == candidate
        }
    }

    private static let epochCounter = CaptureEpochCounter()

    static func beginEpoch(reason: String) -> Int {
        let epoch = epochCounter.next()
        Log.info("Capture", "截图 epoch 开始：\(epoch) 来源=\(reason) pid=\(ProcessInfo.processInfo.processIdentifier) t_ns=\(DispatchTime.now().uptimeNanoseconds) build=\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "?")")
        return epoch
    }
    static func isCurrentEpoch(_ epoch: Int) -> Bool { epochCounter.isCurrent(epoch) }

    /// 2026-11-30 C4：调用方取消必须传到实际后台任务，而不只丢弃最终结果。
    private static func captureInBackground<Value: Sendable>(_ operation: @escaping () -> Value?) async -> Value? {
        let task = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil as Value? }
            return operation()
        }
        return await withTaskCancellationHandler {
            let result = await task.value
            return Task.isCancelled ? nil : result
        } onCancel: {
            task.cancel()
        }
    }

    /// 通知卡排除信息（由调用方在关键路径外查一次，避免每屏一次主线程往返）
    enum ToastExclusion: Sendable {
        case unknown
        case known(frame: CGRect?, windowID: CGWindowID?)
    }

    /// 后台同步回退先取得排除信息；准备等待不计入通道预算，并响应会话取消。
    static func prepareToastExclusion(isCancelled: () -> Bool) -> ToastExclusion? {
        guard !isCancelled() else { return nil }
        let sem = DispatchSemaphore(value: 0)
        let result = SynchronousCaptureResult<ToastExclusion>()
        DispatchQueue.main.async {
            let toast = MenuBarToastManager.shared
            result.store(.known(frame: toast.captureExcludedWindowFrame,
                                windowID: toast.captureExcludedWindowID))
            sem.signal()
        }
        while sem.wait(timeout: .now() + 0.05) != .success {
            if isCancelled() { return nil }
        }
        return isCancelled() ? nil : result.load()
    }

    private static func sameColor(_ lhs: SIMD3<Int>, _ rhs: SIMD3<Int>) -> Bool {
        abs(lhs.x - rhs.x) <= 3 && abs(lhs.y - rhs.y) <= 3 && abs(lhs.z - rhs.z) <= 3
    }

    private static func averageDifference(_ lhs: CGImage, _ rhs: CGImage,
                                          screenFrame: CGRect, excluding rect: CGRect? = nil) -> Double? {
        guard let a = ImageProcessor.rgbaBuffer(lhs, targetWidth: 32),
              let b = ImageProcessor.rgbaBuffer(rhs, targetWidth: 32),
              a.width == b.width, a.height == b.height,
              screenFrame.width > 0, screenFrame.height > 0 else { return nil }
        var total = 0
        var samples = 0
        for index in 0..<(a.width * a.height) {
            let column = index % a.width
            let row = index / a.width
            let point = CGPoint(x: screenFrame.minX + (CGFloat(column) + 0.5) / CGFloat(a.width) * screenFrame.width,
                                y: screenFrame.maxY - (CGFloat(row) + 0.5) / CGFloat(a.height) * screenFrame.height)
            if let rect, rect.contains(point) { continue }
            for channel in 0..<3 {
                let offset = index * 4 + channel
                total += abs(Int(a.pixels[offset]) - Int(b.pixels[offset]))
            }
            samples += 1
        }
        return samples > 0 ? Double(total) / Double(samples * 3) : nil
    }

    private static func pixelColor(_ image: CGImage, x: Int, y: Int) -> SIMD3<Int>? {
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 4)
        return bytes.withUnsafeMutableBytes { buffer -> SIMD3<Int>? in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let channels = buffer.bindMemory(to: UInt8.self)
            return SIMD3(Int(channels[0]), Int(channels[1]), Int(channels[2]))
        }
    }

    /// 在激活应用前交叉核对原生与 SCK 冻结帧；Retina 原生图仅在画面对照通过时使用。
    ///
    /// 2026-11-23：加两件事——① 代次取消（旧轮次的 screencapture 直接终止）；
    /// ② 单通道阶段计时（通道 / displayID / 毫秒 / 像素），用来定位真实瓶颈，
    /// 日志只记这些元数据，不记任何画面内容。
    static func captureScreenForScreenshot(_ screen: NSScreen,
                                           epoch: Int? = nil,
                                           generation: Int? = nil,
                                           toast: ToastExclusion = .unknown) async -> Result<CGImage, CaptureError>? {
        let started = DispatchTime.now().uptimeNanoseconds
        let screenFrame = screen.frame
        let displayID = displayID(of: screen)
        let exclusion: (frame: CGRect?, windowID: CGWindowID?)
        switch toast {
        case .unknown:
            exclusion = await MainActor.run {
                let toast = MenuBarToastManager.shared
                return (toast.captureExcludedWindowFrame, toast.captureExcludedWindowID)
            }
        case .known(let frame, let windowID):
            exclusion = (frame, windowID)
        }
        let toastFrame = exclusion.frame
        let resolvedToast = ToastExclusion.known(frame: toastFrame, windowID: exclusion.windowID)
        let toastVisible = toastFrame != nil
        let shouldCancel: () -> Bool = {
            if Task.isCancelled { return true }
            if let epoch, !isCurrentEpoch(epoch) { return true }
            return false
        }
        let epochCancelled: () -> Bool = {
            if let epoch, !isCurrentEpoch(epoch) { return true }
            return false
        }
        let trace = "pid=\(ProcessInfo.processInfo.processIdentifier) display=\(displayID.map { String($0) } ?? "?") generation=\(generation.map { String($0) } ?? "?") epoch=\(epoch.map { String($0) } ?? "?")"
        var result = "cancelled"
        defer { Log.info("Capture", "计时 stage=4 event=screen-task-end start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) result=\(result)") }
        var probeMs: Double = 0   // v292 B1：32×32 校验累计耗时（native + SCK 两段）
        func finish(_ image: CGImage?, _ channel: String,
                    error: CaptureError = .invalidImage) -> Result<CGImage, CaptureError> {
            result = image == nil ? "failed" : "success"
            let ms = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            Log.info("Capture", String(format: "%@ D%@ %.0fms %@ · 校验 %.1fms", channel,
                                       displayID.map { String($0) } ?? "?",
                                       ms,
                                       image.map { "\($0.width)×\($0.height)px" } ?? "无可用图像",
                                       probeMs) + " \(trace) stage=4 start_ns=\(started) end_ns=\(DispatchTime.now().uptimeNanoseconds)")
            if let image { return .success(image) }
            return .failure(error)
        }
        if shouldCancel() { return nil }
        let nativeDisplayIndex = displayID.flatMap(screencaptureDisplayIndex(for:))
        // 此处已派出：执行预算从后台任务实际开始算，并带回给同屏后续通道。
        guard let captured = await captureInBackground({
            let budget = CaptureBudget.seconds(CaptureBudget.channelSeconds)
            let result = nativeDisplayIndex.flatMap {
                NativeRegionCapture.captureScreenOnDisplay(index: $0, isCancelled: epochCancelled,
                                                            budget: budget, trace: trace)
            }
            return (result: result, budget: budget)
        }) else { return nil }
        let nativeResult = captured.result
        let native = try? nativeResult?.get()
        let captureBudget = captured.budget
        if shouldCancel() { return nil }
        let nativeProbeStart = DispatchTime.now().uptimeNanoseconds
        let nativeProbe = native.map { probe($0, size: screenFrame.size) }
        probeMs += Double(DispatchTime.now().uptimeNanoseconds - nativeProbeStart) / 1_000_000
        Log.info("Capture", "计时 stage=4 event=native-validation start_ns=\(nativeProbeStart) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) usable=\(nativeProbe?.usable == true)")
        let usableNative = nativeProbe?.usable == true ? native : nil
        let nativeColor = nativeProbe?.monochrome
        if !toastVisible, let usableNative, nativeColor == nil {
            return finish(usableNative, "冻结帧 screencapture")
        }
        if shouldCancel() { return nil }
        let fallbackStarted = DispatchTime.now().uptimeNanoseconds
        let sckResult: Result<CGImage, CaptureError>?
        // SCK 沿用本屏实际执行的绝对截止时间，回退不重新获得完整等待时间。
        if captureBudget.expired {
            sckResult = .failure(.captureFailed)
        } else if toastVisible {
            if #available(macOS 14.0, *), let displayID {
                sckResult = await captureInBackground {
                    sckCaptureSync(displayID: displayID, toast: resolvedToast,
                                   budget: captureBudget, isCancelled: shouldCancel)
                }
            } else {
                sckResult = .failure(.captureFailed)
            }
        } else {
            sckResult = await captureScreenAdaptive(screen: screen, toast: resolvedToast,
                                                   budget: captureBudget, isCancelled: shouldCancel)
        }
        let sck = try? sckResult?.get()
        Log.info("Capture", "计时 stage=2 event=adaptive-capture-end start_ns=\(fallbackStarted) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) image=\(sck != nil) cancelled=\(shouldCancel()) budget_expired=\(captureBudget.expired)")
        if shouldCancel() { return nil }
        let sckProbeStart = DispatchTime.now().uptimeNanoseconds
        let sckProbe = sck.map { probe($0, size: screenFrame.size) }
        probeMs += Double(DispatchTime.now().uptimeNanoseconds - sckProbeStart) / 1_000_000
        Log.info("Capture", "计时 stage=4 event=sck-validation start_ns=\(sckProbeStart) end_ns=\(DispatchTime.now().uptimeNanoseconds) \(trace) usable=\(sckProbe?.usable == true)")
        let usableSCK = sckProbe?.usable == true ? sck : nil
        if let usableSCK, let usableNative {
            if toastVisible {
                if let difference = averageDifference(usableSCK, usableNative,
                                                      screenFrame: screenFrame, excluding: toastFrame),
                   difference > 18 {
                    Log.error("Capture", "排除通知卡区域后两路整屏图仍不一致，取消截图")
                    return finish(nil, "冻结帧对照失败")
                }
                return finish(usableSCK, "冻结帧 SCK（通知卡排除）")
            }
            let sckColor = sckProbe?.monochrome
            if let sckColor, let nativeColor, !sameColor(sckColor, nativeColor) {
                Log.error("Capture", "两路整屏图均为纯色且颜色不一致，取消截图")
                return finish(nil, "冻结帧对照失败")
            }
            if sckColor != nil, nativeColor == nil {
                return finish(usableNative, "冻结帧 screencapture")
            }
            if nativeColor != nil, sckColor == nil {
                return finish(usableSCK, "冻结帧 SCK")
            }
            let difference = averageDifference(usableSCK, usableNative, screenFrame: screenFrame)
            if let difference, difference > 18 {
                Log.error("Capture", "SCK 与原生整屏图画面对照差异过大，取消截图")
                return finish(nil, "冻结帧对照失败")
            }
            if difference != nil {
                return finish(usableNative, "冻结帧对照一致")
            }
            Log.warn("Capture", "画面对照缓存不可用，保留先冻结的 SCK 画面")
            return finish(usableSCK, "冻结帧 SCK")
        }
        if let usableSCK {
            Log.warn("Capture", "原生抓屏失败或图像异常，使用 SCK 冻结帧 \(usableSCK.width)×\(usableSCK.height)px")
            return finish(usableSCK, "冻结帧 SCK（回退）")
        }
        if let usableNative {
            Log.warn("Capture", "SCK 抓屏失败或图像异常，使用同屏原生冻结帧 \(usableNative.width)×\(usableNative.height)px")
            return finish(usableNative, "冻结帧 screencapture（回退）")
        }
        Log.error("Capture", "SCK 与原生整屏抓取均无可用图像，取消截图")
        var failure: CaptureError = .captureFailed
        if case .failure(let error)? = nativeResult { failure = error }
        if native != nil || sck != nil { failure = .invalidImage }
        if case .failure(let error)? = sckResult {
            switch error {
            case .permissionDenied, .invalidImage: failure = error
            default:
                if case .captureFailed = failure { failure = error }
            }
        }
        return finish(nil, "冻结帧失败", error: failure)
    }

    /// NSScreen → CGDirectDisplayID
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return CGDirectDisplayID(num.uint32Value)
    }

    static func screencaptureDisplayIndex(for displayID: CGDirectDisplayID) -> Int? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard displayIDs.withUnsafeMutableBufferPointer({
            CGGetOnlineDisplayList(count, $0.baseAddress, &count)
        }) == .success else { return nil }
        let ordered = [CGMainDisplayID()] + displayIDs.prefix(Int(count)).filter { $0 != CGMainDisplayID() }
        guard let index = ordered.firstIndex(of: displayID) else { return nil }
        return index + 1
    }

    // MARK: v162 抓屏通道自适应（按系统版本选 API，杜绝「新版系统上主线程同步调 legacy」类死锁）
    //
    // 事实矩阵（真机采样/档案证据）：
    //   · macOS 27：legacy 主线程同步 = 死锁（SLSWindowListCreateImageProxying 主队列回环）；
    //               legacy 后台线程 = 返回 nil（系统已废）；SCK 异步 = 唯一可用通道
    //   · macOS 15：legacy dlsym 实测仍返回有效图（SDK 已标 obsoleted）
    //   · macOS <14：无 ScreenCaptureKit，legacy 是唯一通道（同步直连 WindowServer，无代理死锁）
    // 策略：14+ 一律 SCK 异步优先（全版本可用且不含光标），legacy 只做后台兜底；
    //      <14 legacy 后台调用（统一后台纪律，防未来版本再把 legacy 代理化后重演死锁）。
    // 覆盖开关：环境变量 FRSET_CAPTURE_CHANNEL=sck|legacy 可强制指定（排障用）。
    enum CaptureChannel: String {
        case sckAsync = "SCK异步"
        case legacyBackground = "legacy后台"
    }

    /// 当前系统应使用的首选通道
    static var preferredChannel: CaptureChannel {
        switch ProcessInfo.processInfo.environment["FRSET_CAPTURE_CHANNEL"]?.lowercased() {
        case "sck": return .sckAsync
        case "legacy": return .legacyBackground
        default: break
        }
        if #available(macOS 14.0, *) { return .sckAsync }
        return .legacyBackground
    }

    private static let channelLogged: Void = {
        let channel = preferredChannel
        let v = ProcessInfo.processInfo.operatingSystemVersion
        Log.info("Capture", "抓屏通道自适应：macOS \(v.majorVersion).\(v.minorVersion) → \(channel.rawValue)"
            + (channel == .sckAsync ? "（legacy 仅后台兜底）" : "（无 SCK，legacy 后台直抓）"))
    }()

    /// 自适应抓屏总入口（异步，主线程安全）：截图族所有 UI 快照统一走这里
    /// 2026-11-26 修复：透传本轮预算与取消判定给 SCK 段（旧实现这里不接受预算，
    /// 内部 sem.wait 硬等 4s，也不检查代次）。
    static func captureScreenAdaptive(screen: NSScreen,
                                      toast: ToastExclusion = .unknown,
                                      budget: CaptureBudget? = nil,
                                      isCancelled: (() -> Bool)? = nil) async -> Result<CGImage, CaptureError>? {
        let shouldCancel: () -> Bool = {
            Task.isCancelled || isCancelled?() == true
        }
        if shouldCancel() { return nil }
        let resolvedToast: ToastExclusion
        switch toast {
        case .unknown:
            resolvedToast = await MainActor.run {
                let toast = MenuBarToastManager.shared
                return .known(frame: toast.captureExcludedWindowFrame, windowID: toast.captureExcludedWindowID)
            }
        case .known:
            resolvedToast = toast
        }
        if shouldCancel() { return nil }
        return await captureInBackground { () -> Result<CGImage, CaptureError>? in
            // 2026-12-02：默认预算从后台开工起算；已有同屏预算仍透传，回退不重新计时。
            let budget = budget ?? .seconds(CaptureBudget.channelSeconds)
            if shouldCancel() { return nil }
            if budget.expired { return .failure(.captureFailed) }
            var failure: CaptureError = .captureFailed
            let channel = preferredChannel
            _ = channelLogged
            switch channel {
            case .sckAsync:
                if #available(macOS 14.0, *), let displayID = displayID(of: screen) {
                    if let result = sckCaptureSync(displayID: displayID, toast: resolvedToast,
                                                   budget: budget, isCancelled: shouldCancel) {
                        switch result {
                        case .success: return shouldCancel() ? nil : result
                        case .failure(let error): failure = error
                        }
                    }
                    if shouldCancel() { return nil }
                    if budget.expired { return .failure(failure) }
                    Log.warn("Capture", "SCK 整屏抓取失败或超时，回退同屏 legacy 通道")
                }
            case .legacyBackground:
                break
            }
            guard !shouldCancel() else { return nil }
            guard !budget.expired else { return .failure(failure) }
            let image = cgCapture(screen: screen)
            guard !shouldCancel() else { return nil }
            if let image { return .success(image) }
            return .failure(failure)
        }
    }

    /// v162：legacy 通道运行时存活探针（逐帧采捕等高频路径用）。nil=未探测；
    /// false=该系统上已失效（返回 nil，如 macOS 26/27）；true=可用（如 ≤15）。
    ///
    /// 2026-11-24 v293：读写都在后台线程上，原先裸 `static var` 是数据竞争（虽然只是
    /// 提示性缓存）。改成锁保护的槽位，语义不变。
    private final class LegacyProbeState: @unchecked Sendable {
        private let lock = NSLock()
        private var alive: Bool?
        var value: Bool? {
            get { lock.lock(); defer { lock.unlock() }; return alive }
            set { lock.lock(); alive = newValue; lock.unlock() }
        }
    }

    private static let legacyProbe = LegacyProbeState()

    /// 带存活记账的 legacy 抓屏：首次 nil 记「该系统 legacy 已废」，此后调用方可直接换通道
    static func legacyCaptureProbed(rect: CGRect,
                                    option: CGWindowListOption,
                                    windowID: CGWindowID = 0,
                                    imageOption: CGWindowImageOption = [.bestResolution]) -> CGImage? {
        let img = legacyCapture(rect: rect, option: option, windowID: windowID, imageOption: imageOption)
        if img != nil {
            legacyProbe.value = true
        } else if legacyProbe.value == nil {
            legacyProbe.value = false
        }
        return img
    }

    /// legacy 是否已被运行时证实失效（false = 未探测或仍可用）
    static var isLegacyKnownDead: Bool { legacyProbe.value == false }

    /// 同步版 ScreenCaptureKit 抓整屏（v108：长截图采帧用）。
    /// legacy dlsym 路径在 macOS 15+ 被移除后返回 nil（实测 macOS 27 采帧
    /// 连续失败 → 无有效画布）；此封装在**后台队列**信号量等待异步 SCK，
    /// 禁止主线程调用。
    ///
    /// 2026-11-26 修复：旧实现硬写 4s 且不认代次——共享冻结预算之外还要多等，
    /// 连按快捷键时也无法被新一轮提前掐断。现在收调用方的绝对预算，
    /// 并按 50ms 切片轮询 isCancelled，代次失效/预算用尽立即返回。
    @available(macOS 14.0, *)
    static func sckCaptureSync(displayID: CGDirectDisplayID,
                               toast: ToastExclusion,
                               budget: CaptureBudget = .seconds(CaptureBudget.channelSeconds),
                               isCancelled: (() -> Bool)? = nil) -> Result<CGImage, CaptureError>? {
        guard !Task.isCancelled, isCancelled?() != true else { return nil }
        guard !budget.expired else { return .failure(.captureFailed) }
        let deadline = DispatchTime(uptimeNanoseconds: budget.deadline)
        let sem = DispatchSemaphore(value: 0)
        let result = SynchronousCaptureResult<Result<CGImage, CaptureError>>()
        let task = Task.detached(priority: .userInitiated) {
            defer { sem.signal() }
            guard !budget.expired else {
                result.store(.failure(.captureFailed))
                return
            }
            do {
                let image = try await sckCapture(displayID: displayID, toast: toast)
                if !Task.isCancelled { result.store(.success(image)) }
            } catch {
                if !Task.isCancelled {
                    result.store(.failure(captureError(for: error)))
                    Log.warn("Capture", "SCK 整屏抓取错误：\(error)")
                }
            }
        }
        while true {
            if Task.isCancelled || isCancelled?() == true {
                task.cancel()
                Log.info("Capture", "ScreenCaptureKit 整屏抓取已取消（任务取消或代次失效）")
                return nil
            }
            let slice = min(DispatchTime.now() + 0.05, deadline)
            if sem.wait(timeout: slice) == .success { return result.load() }
            if DispatchTime.now() >= deadline {
                task.cancel()
                Log.warn("Capture", "ScreenCaptureKit 整屏抓取超时")
                return .failure(.captureFailed)
            }
        }
    }

    @available(macOS 14.0, *)
    static func sckCaptureWindowSync(windowID: CGWindowID,
                                     pixelScale: CGSize?,
                                     budget: CaptureBudget = .seconds(CaptureBudget.channelSeconds)) -> CGImage? {
        guard !Task.isCancelled, !budget.expired else { return nil }
        let sem = DispatchSemaphore(value: 0)
        let result = SynchronousCaptureResult<Result<CGImage, CaptureError>>()
        let task = Task.detached(priority: .userInitiated) {
            defer { sem.signal() }
            guard !budget.expired else { return }
            do {
                let image = try await sckCapture(windowID: windowID, pixelScale: pixelScale)
                if !Task.isCancelled { result.store(.success(image)) }
            } catch {
                if !Task.isCancelled {
                    result.store(.failure(captureError(for: error)))
                    Log.warn("Capture", "SCK 窗口抓取错误：\(error)")
                }
            }
        }
        let deadline = DispatchTime(uptimeNanoseconds: budget.deadline)
        while true {
            if Task.isCancelled {
                task.cancel()
                return nil
            }
            if sem.wait(timeout: min(.now() + 0.05, deadline)) == .success { return try? result.load()?.get() }
            if DispatchTime.now() >= deadline {
                task.cancel()
                Log.warn("Capture", "ScreenCaptureKit 窗口抓取超时")
                return nil
            }
        }
    }

    @available(macOS 14.0, *)
    static func captureWindowForScreenshot(windowID: CGWindowID, frozen: CGImage?,
                                           windowRect: CGRect, clickPoint: CGPoint,
                                           screenFrame: CGRect,
                                           budget: CaptureBudget? = nil) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return await captureInBackground {
            captureWindowForScreenshotSync(windowID: windowID, frozen: frozen,
                                           windowRect: windowRect, clickPoint: clickPoint,
                                           screenFrame: screenFrame,
                                           budget: budget ?? .seconds(CaptureBudget.channelSeconds))
        }
    }

    /// 后台窗口采集：单窗入口与多窗串行任务复用同一裁剪、校验及取消路径。
    @available(macOS 14.0, *)
    static func captureWindowForScreenshotSync(windowID: CGWindowID, frozen: CGImage?,
                                               windowRect: CGRect, clickPoint: CGPoint,
                                               screenFrame: CGRect, budget: CaptureBudget) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let cropped = frozen.flatMap { ImageProcessor.crop($0, rectInPoints: windowRect, screenFrame: screenFrame) }
        guard !budget.expired else { return cropped }
        let pixelScale = frozen.map {
            CGSize(width: CGFloat($0.width) / screenFrame.width,
                   height: CGFloat($0.height) / screenFrame.height)
        }
        let image = sckCaptureWindowSync(windowID: windowID, pixelScale: pixelScale, budget: budget)
        guard !Task.isCancelled else { return nil }
        guard let image else { return cropped }
        if let frozen, !windowImageMatchesFrozen(image, frozen: frozen, windowRect: windowRect,
                                                 clickPoint: clickPoint, screenFrame: screenFrame) {
            return cropped
        }
        return image
    }

    /// ScreenCaptureKit 抓整屏（macOS 14+）
    /// v166.7：这条通道**只作为兜底**（原生像素走 NativeRegionCapture）。
    /// 实测 SCK 在这台机器上只能拿到 1x 源，把输出尺寸写成 2 倍只会插值放大
    /// （锐度 7.14 vs 真 2x 的 12.8）——所以这里保持 1x，宁小勿糊。
    @available(macOS 14.0, *)
    static func sckCapture(displayID: CGDirectDisplayID,
                           toast: ToastExclusion = .unknown) async throws -> CGImage {
        try Task.checkCancellation()
        let toastID: CGWindowID?
        switch toast {
        case .unknown:
            toastID = await MainActor.run { MenuBarToastManager.shared.captureExcludedWindowID }
        case .known(_, let windowID):
            toastID = windowID
        }
        try Task.checkCancellation()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.captureFailed
        }
        let excluded = content.windows.filter { $0.windowID == toastID }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        if #available(macOS 26.0, *), toastID != nil {
            let config = SCScreenshotConfiguration()
            config.showsCursor = false
            config.displayIntent = .local
            let output = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: config)
            try Task.checkCancellation()
            guard let image = output.sdrImage else { throw CaptureError.captureFailed }
            return image
        }
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.scalesToFit = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        return image
    }

    /// ScreenCaptureKit 窗口级抓取（v112 窗口截图用；desktopIndependentWindow
    /// 只含该窗口本身、自动排除遮挡在其上的其他窗口——区域裁剪做不到这点）
    @available(macOS 14.0, *)
    static func sckCapture(windowID: CGWindowID, pixelScale: CGSize?) async throws -> CGImage {
        try Task.checkCancellation()
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureError.captureFailed
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        // contentRect 是点；输出及可用性判断统一使用像素，完整窗口不按屏内裁剪尺寸缩小。
        let nativeScale = CGFloat(filter.pointPixelScale)
        let scaleX = max(nativeScale, pixelScale?.width ?? nativeScale)
        let scaleY = max(nativeScale, pixelScale?.height ?? nativeScale)
        config.width = max(1, Int((filter.contentRect.width * scaleX).rounded(.up)))
        config.height = max(1, Int((filter.contentRect.height * scaleY).rounded(.up)))
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        guard isUsableImage(image, size: CGSize(width: config.width, height: config.height), opaque: false) else {
            throw CaptureError.invalidImage
        }
        return image
    }
}
