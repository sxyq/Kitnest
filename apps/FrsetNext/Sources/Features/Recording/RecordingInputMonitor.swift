import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - 录屏输入采集（显示按键 / 点击动画的数据源）
//
// 为什么要 CGEventTap 而不是 NSEvent 本地监听：录屏时用户在**别的 App**里操作，
// 本 App 收不到任何 NSEvent。CGEventTap 的 listenOnly 模式能拿到全局键鼠事件，
// 但它属于「输入监控 / 辅助功能」权限，没授权时创建会失败——这里全部降级：
//   · tap 建不起来 → 两个功能静默关闭，只写一条日志，不影响录制；
//   · 授权状态用 AXIsProcessTrusted() 判（不弹窗、不申请，避免录屏时被打断）。

public struct RecordedKey: Sendable {
    public let text: String
    public let time: CFTimeInterval
}

public struct RecordedClick: Sendable {
    /// 全局坐标（CG 坐标系：主屏左上原点）
    public let point: CGPoint
    public let time: CFTimeInterval
    public let isRight: Bool
}

public final class RecordingInputMonitor {

    public static let shared = RecordingInputMonitor()

    private let lock = NSLock()
    private var keys: [RecordedKey] = []
    private var clicks: [RecordedClick] = []
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var thread: Thread?

    // 每轮新建的信号同时标识本轮，保留到 stop；状态与共享句柄统一由 stateLock 保护。
    // 迟到的 runTap 只能结算自己的信号，不能发布到下一轮或清掉下一轮句柄。
    private let stateLock = NSLock()
    private var runningValue = false
    private var startSignalValue: DispatchSemaphore?

    private var running: Bool {
        get { stateLock.lock(); defer { stateLock.unlock() }; return runningValue }
    }

    /// 事件保留时长：按键 1.6s（够看清），点击 0.65s（一圈扩散）
    static let keyTTL: CFTimeInterval = 1.6
    static let clickTTL: CFTimeInterval = 0.65

    private init() {}

    // MARK: 生命周期

    /// 开始采集（幂等）。返回是否真的可用（false = 没权限 / 建 tap 失败）
    @discardableResult
    public func start() -> Bool {
        if running { return true }
        guard AXIsProcessTrusted() else {
            Log.warn("Recording", "输入采集不可用：没有辅助功能/输入监控权限（按键与点击叠加将关闭）")
            return false
        }
        // 2026-11-26 修复（medium）：原实现主线程 Thread.sleep(0.05) 靠时间猜 tap 是否建好，
        // tapCreate 慢于 50ms 就会误报「可用」（之后 currentKeys 永远为空）。
        // 改为信号量等 runTap 真正建好或判定失败；超时 0.5s 兜底，不无限卡主线程。
        let signal = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in self?.runTap(startSignal: signal) }
        t.name = "kitnest.recording.input"
        t.stackSize = 512 * 1024
        stateLock.lock()
        startSignalValue = signal
        runningValue = true
        thread = t
        stateLock.unlock()
        t.start()
        let ready = signal.wait(timeout: .now() + 0.5) == .success
        stateLock.lock()
        let started = ready && startSignalValue === signal && runningValue
        stateLock.unlock()
        guard started else {
            // 超时 / 建 tap 失败：把可能已半启动的 tap 收干净
            stop(startSignal: signal)
            return false
        }
        return true
    }

    public func stop() {
        stop(startSignal: nil)
    }

    private func stop(startSignal expected: DispatchSemaphore?) {
        stateLock.lock()
        if let expected, startSignalValue !== expected {
            stateLock.unlock()
            return
        }
        let signal = startSignalValue
        let loop = tapRunLoop
        let port = tap
        runningValue = false
        startSignalValue = nil
        tap = nil
        tapRunLoop = nil
        thread = nil
        stateLock.unlock()
        // 若有 start() 正在等启动信号，立刻唤醒它（否则要等满超时）
        signal?.signal()
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let loop {
            // 2026-11-25（二轮复核 medium）：跨线程直接 CFRunLoopStop 在「runloop 还没起来
            // 或已退出」时会丢——线程于是永久卡在 CFRunLoopRun，每轮启停泄漏一个线程。
            // 把停止动作投递到该 runloop 自身执行，并唤醒它。
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { CFRunLoopStop(loop) }
            CFRunLoopWakeUp(loop)
        }
        lock.lock(); keys.removeAll(); clicks.removeAll(); lock.unlock()
    }

    /// 清空历史（开始录制时调用，避免把录制前的按键带进去）
    public func reset() {
        lock.lock(); keys.removeAll(); clicks.removeAll(); lock.unlock()
    }

    // MARK: 读取

    public func currentKeys(now: CFTimeInterval) -> [RecordedKey] {
        lock.lock(); defer { lock.unlock() }
        keys.removeAll { now - $0.time > Self.keyTTL }
        return keys
    }

    public func currentClicks(now: CFTimeInterval) -> [RecordedClick] {
        lock.lock(); defer { lock.unlock() }
        clicks.removeAll { now - $0.time > Self.clickTTL }
        return clicks
    }

    /// 鼠标当前位置（CG 全局坐标）
    public static func cursorPoint() -> CGPoint {
        let p = NSEvent.mouseLocation
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: p.x, y: primaryH - p.y)
    }

    /// 排障注入：伪造一组按键与点击，用来验证「合成路径」本身。
    /// 不依赖辅助功能权限——没权限时 CGEventTap 起不来，但合成/写盘仍要能验收。
    public func injectProbeEvents() {
        let now = CACurrentMediaTime()
        lock.lock()
        keys = [RecordedKey(text: "⌘", time: now),
                RecordedKey(text: "⇧", time: now),
                RecordedKey(text: "K", time: now)]
        clicks = [RecordedClick(point: Self.cursorPoint(), time: now, isRight: false)]
        lock.unlock()
    }

    // MARK: tap

    private func runTap(startSignal signal: DispatchSemaphore) {
        defer {
            stateLock.lock()
            if startSignalValue === signal {
                runningValue = false
                tap = nil
                tapRunLoop = nil
                thread = nil
            }
            stateLock.unlock()
            signal.signal()
        }
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<RecordingInputMonitor>.fromOpaque(refcon).takeUnretainedValue()
            monitor.handle(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .listenOnly,
                                           eventsOfInterest: CGEventMask(mask),
                                           callback: callback,
                                           userInfo: refcon) else {
            Log.warn("Recording", "CGEventTap 创建失败（输入监控权限未授予）")
            return
        }
        defer {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else { return }
        let loop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(loop, source, .commonModes)
        defer { CFRunLoopRemoveSource(loop, source, .commonModes) }
        stateLock.lock()
        guard startSignalValue === signal, runningValue else {
            stateLock.unlock()
            Log.warn("Recording", "输入采集启动超时后迟到的 tap 已回收")
            return
        }
        tap = port
        tapRunLoop = loop
        CGEvent.tapEnable(tap: port, enable: true)
        signal.signal()
        stateLock.unlock()
        Log.info("Recording", "输入采集已启动（显示按键 / 点击动画）")
        CFRunLoopRun()
    }

    private func handle(type: CGEventType, event: CGEvent) {
        let now = CACurrentMediaTime()
        switch type {
        case .keyDown:
            let text = Self.describe(event: event)
            guard !text.isEmpty else { return }
            lock.lock()
            // 按住不放会重复 keyDown：同一键 0.08s 内只记一次
            if let last = keys.last, last.text == text, now - last.time < 0.08 {
                lock.unlock()
                return
            }
            keys.append(RecordedKey(text: text, time: now))
            if keys.count > 6 { keys.removeFirst(keys.count - 6) }
            lock.unlock()
        case .leftMouseDown, .rightMouseDown:
            let p = event.location
            lock.lock()
            clicks.append(RecordedClick(point: p, time: now, isRight: type == .rightMouseDown))
            if clicks.count > 12 { clicks.removeFirst(clicks.count - 12) }
            lock.unlock()
        default:
            break
        }
    }

    /// CGEvent → 可显示的键名（⌘⇧A / Space / ↩ / → …）
    static func describe(event: CGEvent) -> String {
        let flags = event.flags
        var mods = ""
        if flags.contains(.maskControl)   { mods += "⌃" }
        if flags.contains(.maskAlternate) { mods += "⌥" }
        if flags.contains(.maskShift)     { mods += "⇧" }
        if flags.contains(.maskCommand)   { mods += "⌘" }

        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if let special = specialKey(code) { return mods + special }
        guard let ns = NSEvent(cgEvent: event),
              let chars = ns.charactersIgnoringModifiers, !chars.isEmpty else {
            return mods
        }
        // 控制字符（⌃A 之类）不显示成乱码
        if let scalar = chars.unicodeScalars.first,
           scalar.value < 0x20 || scalar.value == 0x7F {
            return mods
        }
        return mods + chars.uppercased()
    }

    private static func specialKey(_ code: Int) -> String? {
        switch code {
        case 36:  return "↩"
        case 48:  return "⇥"
        case 49:  return "Space"
        case 51:  return "⌫"
        case 53:  return "Esc"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "PgUp"
        case 121: return "PgDn"
        default:  return nil
        }
    }
}
