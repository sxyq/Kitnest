import AppKit
import CoreVideo
import QuartzCore

// MARK: - 窗口开合：神灯（Genie）漏斗动画
//
// 用户：「展开和收起都需要同样的」；随后：「一帧一帧闪退的、闪现的形式，
// 没有做到一帧一帧地渲染」——所以这一版把**逐帧渲染**和**逐帧播放**拆开：
//
//   ① 抓窗口快照（dlsym 的 CGWindowListCreateImage，按窗口 ID）；
//   ② 一次性把整条动画渲染成 N 张 CGImage（每张就是网格在某一进度下的样子）；
//   ③ 交给 Core Animation 用 `contents` 关键帧按刷新率播放——播放发生在渲染
//      服务器上，主线程那段时忙（SwiftUI 重排、采样器）也不会掉帧、不会跳。
//
// 为什么不能每帧在主线程现画：
//   · 第一版 Timer(1/60) + 每次重绘整屏（1710×1112@2x）：实测 24 帧 / 464ms；
//   · 换成 CADisplayLink + 只盖漏斗外接框（372×676）后，展开 24 帧、收起只有
//     12 帧——收起时主线程正被 SwiftUI 重排占着，掉一半帧，看起来就是「闪现」。
//
// 坐标：所有几何都在「覆盖窗视图」的局部坐标里，原点 = 该视图左上角，y 向下，
// 与 GenieMesh 的约定一致。

// MARK: - 单帧渲染

enum GenieFrameRenderer {

    /// 把某一进度的漏斗画进一张 CGImage。
    /// - size: 覆盖区尺寸（点）
    /// - scale: 像素倍率（按内存预算自动降，最高 2）
    static func render(progress: CGFloat,
                       snapshot: CGImage,
                       windowRect: GenieRect,
                       slotRect: GenieRect,
                       clipY: CGFloat,
                       size: CGSize,
                       scale: CGFloat,
                       showsMesh: Bool,
                       showsGuides: Bool) -> CGImage? {
        let w = Int((size.width * scale).rounded())
        let h = Int((size.height * scale).rounded())
        guard w > 0, h > 0 else { return nil }
        guard let cg = CGContext(data: nil, width: w, height: h,
                                 bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }

        cg.scaleBy(x: scale, y: scale)
        // Quartz 默认 y 向上，这里翻成 y 向下，后续几何全部按「屏幕坐标」写
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)

        cg.setShouldAntialias(true)
        cg.interpolationQuality = .medium

        if showsGuides {
            cg.setStrokeColor(NSColor.systemBlue.cgColor)
            cg.setLineWidth(1)
            cg.stroke(windowRect.rect)
            cg.setStrokeColor(NSColor.systemGreen.cgColor)
            cg.stroke(slotRect.rect)
        }

        let mesh = genieMesh(progress: progress, window: windowRect, icon: slotRect, edge: .top)
        if showsMesh {
            cg.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.55).cgColor)
            cg.setLineWidth(0.6)
            for row in 0..<mesh.rows {
                let (xa, xb) = mesh.screenX(row)
                let y = mesh.screenY(row)
                cg.move(to: CGPoint(x: xa, y: y))
                cg.addLine(to: CGPoint(x: xb, y: y))
            }
            cg.strokePath()
        }

        guard mesh.rows >= 2, windowRect.width > 0 else { return cg.makeImage() }

        let pixelScale = CGFloat(snapshot.width) / windowRect.width
        let sourceWidth = CGFloat(snapshot.width)

        for row in 0..<(mesh.rows - 1) {
            var y0 = mesh.screenY(row)
            var y1 = mesh.screenY(row + 1)
            var (x0a, x0b) = mesh.screenX(row)
            var (x1a, x1b) = mesh.screenX(row + 1)
            var ly0 = mesh.localY(row) * pixelScale
            var ly1 = mesh.localY(row + 1) * pixelScale

            if y1 <= clipY + 0.01 { continue }        // 整行都在菜单栏里
            if y0 < clipY {                            // 顶部压到菜单栏：截掉一截
                let t = (clipY - y0) / max(y1 - y0, 0.0001)
                x0a += (x1a - x0a) * t
                x0b += (x1b - x0b) * t
                ly0 += (ly1 - ly0) * t
                y0 = clipY
            }

            let height = ly1 - ly0
            guard height > 0.05, abs(y1 - y0) > 0.01 else { continue }

            let top = max(0, min(CGFloat(snapshot.height - 1), ly0))
            let sourceRect = CGRect(x: 0,
                                    y: top,
                                    width: sourceWidth,
                                    height: max(1, min(CGFloat(snapshot.height) - top, height)))
                .integral
                .intersection(CGRect(x: 0, y: 0, width: sourceWidth, height: CGFloat(snapshot.height)))
            guard sourceRect.width > 0, sourceRect.height > 0 else { continue }

            let a = CGPoint(x: x0a, y: y0)
            let b = CGPoint(x: x0b, y: y0)
            let c = CGPoint(x: x1a, y: y1)
            let d = CGPoint(x: x1b, y: y1)
            let srcW = sourceRect.width
            let srcTop = sourceRect.minY
            let srcBottom = sourceRect.maxY

            drawTriangle(cg, snapshot, sourceRect: sourceRect,
                         src: (CGPoint(x: 0, y: srcTop), CGPoint(x: srcW, y: srcTop), CGPoint(x: 0, y: srcBottom)),
                         dst: (a, b, c))
            drawTriangle(cg, snapshot, sourceRect: sourceRect,
                         src: (CGPoint(x: srcW, y: srcTop), CGPoint(x: srcW, y: srcBottom), CGPoint(x: 0, y: srcBottom)),
                         dst: (b, d, c))
        }

        return cg.makeImage()
    }

    /// 把源三角形仿射贴到目标三角形（用裁剪限定范围）。
    /// 四边形是梯形 → 必须拆两个三角形，否则侧边会出现锯齿阶梯。
    private static func drawTriangle(_ cg: CGContext,
                                     _ image: CGImage,
                                     sourceRect: CGRect,
                                     src: (CGPoint, CGPoint, CGPoint),
                                     dst: (CGPoint, CGPoint, CGPoint)) {
        let (s0, s1, s2) = src
        let (d0, d1, d2) = dst

        // 稍微外扩，避免相邻三角形之间出现 1px 白缝
        let cx = (d0.x + d1.x + d2.x) / 3
        let cy = (d0.y + d1.y + d2.y) / 3
        func push(_ p: CGPoint) -> CGPoint {
            let dx = p.x - cx, dy = p.y - cy
            let len = max(0.001, sqrt(dx * dx + dy * dy))
            let grow: CGFloat = 0.45
            return CGPoint(x: p.x + dx / len * grow, y: p.y + dy / len * grow)
        }
        let e0 = push(d0), e1 = push(d1), e2 = push(d2)

        let du1 = s1.x - s0.x, dv1 = s1.y - s0.y
        let du2 = s2.x - s0.x, dv2 = s2.y - s0.y
        let dx1 = e1.x - e0.x, dy1 = e1.y - e0.y
        let dx2 = e2.x - e0.x, dy2 = e2.y - e0.y
        let det = du1 * dv2 - du2 * dv1
        guard abs(det) > 0.000001 else { return }

        let a = (dx1 * dv2 - dx2 * dv1) / det
        let c = (du1 * dx2 - du2 * dx1) / det
        let b = (dy1 * dv2 - dy2 * dv1) / det
        let d = (du1 * dy2 - du2 * dy1) / det
        let tx = e0.x - a * s0.x - c * s0.y
        let ty = e0.y - b * s0.x - d * s0.y

        cg.saveGState()
        cg.beginPath()
        cg.move(to: e0)
        cg.addLine(to: e1)
        cg.addLine(to: e2)
        cg.closePath()
        cg.clip()

        cg.concatenate(CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty))
        cg.clip(to: sourceRect)
        cg.translateBy(x: 0, y: CGFloat(image.height))
        cg.scaleBy(x: 1, y: -1)
        cg.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        cg.restoreGState()
    }
}

// MARK: - 覆盖窗

/// 只用来播漏斗的覆盖窗：**绝不允许成为 key/main**。
/// 普通 NSPanel 会抢走键盘焦点，主面板 resignKey → 0.9s 后自动收起，
/// 表现为「面板刚展开就自己关了」。
private final class GenieOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 驱动器

final class GenieWarp {

    static let shared = GenieWarp()

    private var overlay: NSPanel?
    private var targetWindow: NSWindow?
    private var completion: (() -> Void)?
    private var watchdog: Timer?
    private var running = false
    private var duration: TimeInterval = 0.5
    private var opening = true

    // v244：可打断的反向播放
    // 上一腿用的帧序列（按那一腿的播放顺序），以及这一腿的时间基准。
    // 反向时把数组整体反转、从「当前正在显示的那一帧」接着播——
    // 既不重抓快照、也不重渲染，所以能做到随点随停、视觉不跳。
    private var frames: [CGImage] = []
    private var frameLayer: CALayer?
    private var legStart: CFTimeInterval = 0
    private var legDuration: TimeInterval = 0
    /// v248：时间反演所需的三个量——腿起点位置、方向（+1 正放 / -1 倒放）、动画本体。
    /// 掉头时不再重排帧、不重挂第二段动画，只把 speed 取反并从当前位置续上。
    private var legPos: TimeInterval = 0
    private var legSpeed: Float = 1
    private var legAnim: CAKeyframeAnimation?

    /// 2026-11-23 补测：播放节奏探针（只在一腿动画期间跑，结束即停，不常驻）
    private let pacer = GenieFramePacer()
    /// 内存三段采样：动画前基线 / 帧序列就绪（峰值）/ 收尾回落
    private var memBase: Double = 0
    private var memPeak: Double = 0

    /// 菜单栏点击后的展开更短促；三档映射为 280 / 320 / 380ms，开合共用同一时长。
    static func duration(for configured: TimeInterval) -> TimeInterval {
        min(0.44, max(0.28, 0.28 + (configured - 0.18)))
    }

    static var isRunning: Bool { shared.running }

    /// 是否正处在「展开」这一腿（用于「正在打开就被要求收起」时立刻掉头）
    static var isOpening: Bool { shared.running && shared.opening }

    /// 总开关（`motion.genie`，缺省开）。PanelController 用它决定要不要先把
    /// 窗口停到屏外再抓快照。
    static var isEnabled: Bool {
        guard UserDefaults.standard.object(forKey: "motion.genie") != nil else { return true }
        return UserDefaults.standard.bool(forKey: "motion.genie")
    }

    // MARK: 对外

    @discardableResult
    func playIn(window: NSWindow, slot: NSRect, duration: TimeInterval,
                destination: NSPoint? = nil,
                skipInitialDisplay: Bool = false,
                completion: (() -> Void)? = nil) -> Bool {
        play(window: window, slot: slot, opening: true, duration: duration,
             destination: destination, skipInitialDisplay: skipInitialDisplay,
             completion: completion)
    }

    @discardableResult
    func playOut(window: NSWindow, slot: NSRect, duration: TimeInterval,
                 completion: @escaping () -> Void) -> Bool {
        play(window: window, slot: slot, opening: false, duration: duration, completion: completion)
    }

    func cancel(restoreWindow: Bool) {
        guard running else { return }
        let win = targetWindow
        stopWatchdog()
        pacer.cancel()
        teardownOverlay()
        if restoreWindow, let win, win.isVisible { win.alphaValue = 1 }
        targetWindow = nil
        completion = nil
        running = false
        frames = []
        frameLayer = nil
        legAnim = nil
        legPos = 0
        legSpeed = 1
        legDuration = 0
    }

    /// 抢占另一窗口上的上一腿：按它自己的收尾语义把窗口落定，并补发 completion。
    /// 2026-11-26 修复：原来落到 cancel(restoreWindow: false)——展开侧窗口会停在
    /// alpha=0（可见但全透明），completion 被丢弃且无兜底计时器。
    private func settlePreviousLeg() {
        guard running else { return }
        let win = targetWindow
        let wasOpening = opening
        let done = completion
        cancel(restoreWindow: false)
        if let win {
            if wasOpening {
                // 上一腿是展开：终态就是「完整可见」，不留半透明残影。
                win.alphaValue = 1
                if !win.isVisible { win.orderFront(nil) }
            } else {
                // 上一腿是收起：终态是退场，alpha 留 0（与 finish 的收起分支一致）。
                win.orderOut(nil)
            }
        }
        done?()
    }

    // MARK: 主流程

    private func play(window: NSWindow, slot: NSRect, opening: Bool,
                      duration: TimeInterval, destination: NSPoint? = nil,
                      skipInitialDisplay: Bool = false,
                      completion: (() -> Void)?) -> Bool {
        // 总开关：默认开。缺省也当开。
        if !Self.isEnabled { return false }
        guard let screen = window.screen ?? NSScreen.main else { return false }
        let measure = UserDefaults.standard.bool(forKey: "probe.genieMetrics")
        let tEnter = measure ? CFAbsoluteTimeGetCurrent() : 0
        let memBefore = measure ? Self.footprintMB() : 0
        memBase = memBefore
        memPeak = memBefore

        // v244（用户：「随点随停，可以打断」）：动画在跑、而且是同一个窗口，
        // 就直接复用上一腿的帧序列反向播——不重抓快照、不重渲染、不动真窗 alpha。
        // 以前这里是 cancel(restoreWindow: true) 再重来，alpha 一回 1 面板就整块
        // 亮出来，用户看到的就是「先展开，再重新播一遍放出动画」。
        if running, targetWindow === window, frames.count > 1 {
            if opening != self.opening {
                return switchDirection(to: opening, completion: completion)
            }
            // 同向重复触发（连点两下都是「开」）：当成已经在做，不重播
            self.completion = completion ?? self.completion
            return true
        }

        // v246（实测）：调用方会把 contentView.layer.opacity 从 0 还原成 1 再抓图，
        // 但这一步在同一轮 runloop 里还没提交到窗口服务器——直接抓会拿到**整张单色空白帧**，
        // 于是整条漏斗动画都是纯色块。抓之前必须走一次显示 + 提交。
        // v279（用户：「点开动画卡顿不跟手」）：开面板的调用方刚刚在同一轮
        // runloop 里做过 layout + display（PanelController.show 的透明首帧布局），
        // 这里再整窗重绘一次等于白送一次玻璃重采样，正好压在点击路径上。
        // 只有不经 show 的路径（如反向播放兜底）才需要自己补这一步。
        if !skipInitialDisplay {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        CATransaction.flush()
        let tPrepared = measure ? CFAbsoluteTimeGetCurrent() : 0

        var shot = Self.snapshot(of: window)
        if shot == nil {
            // 刚 orderFront 的窗口有时还没登记进窗口服务器，抓回来是 nil。
            CATransaction.flush()
            window.displayIfNeeded()
            shot = Self.snapshot(of: window)
        }
        guard let shot else {
            Log.warn("Motion", "genie：窗口快照失败（windowNumber=\(window.windowNumber)），退回缩放动画")
            return false
        }
        // 兜底：万一还是拿到空白帧（权限/合成异常），宁可不播，也不要糊一整块纯色
        if Self.isBlank(shot) {
            Log.warn("Motion", "genie：快照为单色空白帧，跳过动画直接落位")
            return false
        }
        let tSnapshot = measure ? CFAbsoluteTimeGetCurrent() : 0
        // 快照本身也是一大块位图（720 宽 @2x），单独采一次，别把它的峰值漏掉
        if measure { memPeak = max(memPeak, Self.footprintMB()) }

        // 2026-11-26 修复（跨窗口抢占）：主面板与监测独立窗共用这个单例，
        // 旧写法 `cancel(restoreWindow: false)` 会把被抢占窗口留在 alpha=0
        //（isVisible 但全透明），且 cancel 里直接把 completion 置 nil ——
        // show 侧没有硬兜底计时器，completion（finishShow / appearDestination 复位）
        // 会永久丢失。这里先按上一腿自己的收尾语义落定窗口，再补发它的 completion。
        if running { settlePreviousLeg() }

        // v244：展开时窗口先停在屏幕外（PanelController.parkOrigin），抓到完整快照后
        // 再「先透明、后移回原位」。屏幕上永远不会出现「完整面板 → 收起再重放」。
        if let destination, window.frame.origin != destination {
            window.alphaValue = 0
            window.setFrameOrigin(destination)
        } else if opening {
            window.alphaValue = 0
        }
        // 2026-11-23 补测：窗口落位（setFrameOrigin + alpha）单独计一段，
        // 它与「显示准备」「快照」不是同一件事，混在总计里会看不出是移动贵还是抓图贵。
        let tPlaced = measure ? CFAbsoluteTimeGetCurrent() : 0

        self.targetWindow = window
        self.completion = completion
        self.opening = opening
        // 排障：probe.genieDuration 可把整条动画拉长（例如 3 秒），用来逐帧核对
        let probeDuration = UserDefaults.standard.double(forKey: "probe.genieDuration")
        self.duration = probeDuration > 0 ? probeDuration : GenieWarp.duration(for: duration)
        self.running = true

        let screenFrame = screen.frame
        let wRect = Self.local(window.frame, screen: screenFrame)
        let sRect = Self.local(slot, screen: screenFrame)

        // 覆盖窗只盖「漏斗可能出现的范围」，不盖整屏（整屏每帧要清 760 万像素）
        var bbox = wRect.rect.union(sRect.rect).insetBy(dx: -6, dy: -6)
        bbox = bbox.intersection(CGRect(origin: .zero, size: screenFrame.size))
        if bbox.width < 8 || bbox.height < 8 {
            bbox = CGRect(origin: .zero, size: screenFrame.size)
        }

        let viewWindow = wRect.offsetBy(-bbox.minX, -bbox.minY)
        let viewSlot = sRect.offsetBy(-bbox.minX, -bbox.minY)
        let menuH = screen.frame.maxY - screen.visibleFrame.maxY
        let clipY = max(max(0, menuH - bbox.minY), viewSlot.maxY)

        // ---- 预算帧数与像素倍率：跟屏幕刷新率走 ----
        // v243：原来按 60fps 算（0.46s → 27 帧），在 120Hz 屏上等于每帧重复两次，
        // 漏斗会「一顿一顿」。改为按 screen.maximumFramesPerSecond 采样，上限 48 帧。
        // 2026-11-26 修复：原 pixelScale 只压倍率且下限钉在 1x，窗口 bbox 稍大时
        // 1x 就已超预算（1512×982、48 帧 ≈ 285MB，是声明 64MB 的 4 倍多）。
        // 改为按 bbox 面积先反推帧上限；只有「12 帧 @1x 都放不下」才允许 <1 倍率。
        let refresh = max(60, min(120, screen.maximumFramesPerSecond))
        let target = max(12, min(48, Int((self.duration * Double(refresh)).rounded())))
        let plan = Self.framePlan(bbox: bbox.size, requested: target)
        let pixelScale = plan.scale

        // 快照是 2x（720 宽），而每一帧画布只有 372×1.2≈446 宽：
        // 每帧都对 720 宽的条带做一次降采样，24~28 帧累计就是一百多毫秒。
        // 先整张降到目标尺寸，之后每帧几乎 1:1 取图，预渲染直接砍掉一半。
        let targetSourceWidth = viewWindow.width * pixelScale
        let ratio = shot.width > 0 ? targetSourceWidth / CGFloat(shot.width) : 1
        let renderShot = ratio < 0.95 ? (Self.downscale(shot, ratio: ratio) ?? shot) : shot
        let tDownscale = measure ? CFAbsoluteTimeGetCurrent() : 0
        if measure { memPeak = max(memPeak, Self.footprintMB()) }

        let showsMesh = UserDefaults.standard.bool(forKey: "probe.genieMesh")
        let showsGuides = UserDefaults.standard.bool(forKey: "probe.genieDebug")

        let t0 = measure ? CFAbsoluteTimeGetCurrent() : 0
        var frames: [CGImage] = []

        let hold = Self.heldProgress()
        if let hold {
            if let one = GenieFrameRenderer.render(
                progress: hold, snapshot: renderShot, windowRect: viewWindow, slotRect: viewSlot,
                clipY: clipY, size: bbox.size, scale: pixelScale,
                showsMesh: showsMesh, showsGuides: showsGuides) {
                frames = [one]
                Log.info("Motion", String(format: "genie 定格在 %.2f（probe.genieHold）", hold))
            }
        } else {
            // 整体缓动指数：展开 ease-out（冲出去再落位）、收起 ease-in（先慢后被吸走）。
            // 可用 `defaults write com.frset.frsetnext probe.genieEase -float 2.4` 现调。
            let eased = Self.easeExponent()
            // 逐帧渲染彼此独立（各自一块 bitmap、genieMesh 是纯函数），并行铺满核
            // 帧数用 framePlan 的结论（可能因 bbox 面积被下调，保证 64MB 预算成立）
            let frameCount = plan.frames
            var slots = [CGImage?](repeating: nil, count: frameCount)
            slots.withUnsafeMutableBufferPointer { buf in
                DispatchQueue.concurrentPerform(iterations: frameCount) { i in
                    let t = CGFloat(i) / CGFloat(max(1, frameCount - 1))
                    let e = opening ? 1 - pow(1 - t, eased) : pow(t, eased)
                    let p = opening ? (1 - e) : e     // 展开 1→0，收起 0→1
                    buf[i] = GenieFrameRenderer.render(
                        progress: p, snapshot: renderShot, windowRect: viewWindow, slotRect: viewSlot,
                        clipY: clipY, size: bbox.size, scale: pixelScale,
                        showsMesh: showsMesh, showsGuides: showsGuides)
                }
            }
            frames = slots.compactMap { $0 }
        }
        let buildMs = measure ? (CFAbsoluteTimeGetCurrent() - t0) * 1000 : 0
        // 2026-11-23 补测：真正的内存峰值在「整条帧序列刚渲染完」这一刻——
        // 48 张位图同时在手，之后释放到动画结束。基线/峰值/收尾三段都要有。
        let memAfterFrames = measure ? Self.footprintMB() : 0
        let frameBytes = measure ? frames.reduce(0, { $0 + $1.bytesPerRow * $1.height }) : 0
        if measure { memPeak = max(memPeak, memAfterFrames) }
        guard !frames.isEmpty else {
            Log.warn("Motion", "genie：帧渲染失败，退回缩放动画")
            running = false
            if opening { window.alphaValue = 1 }
            return false
        }

        let overlayFrame = NSRect(x: screenFrame.minX + bbox.minX,
                                  y: screenFrame.maxY - bbox.maxY,
                                  width: bbox.width,
                                  height: bbox.height)
        let panel = GenieOverlayPanel(contentRect: overlayFrame,
                                      styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered,
                                      defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)

        let host = NSView(frame: NSRect(origin: .zero, size: bbox.size))
        host.wantsLayer = true
        host.layer?.masksToBounds = false
        panel.contentView = host

        let frameLayer = CALayer()
        frameLayer.frame = CGRect(origin: .zero, size: bbox.size)
        frameLayer.contentsGravity = .resize
        frameLayer.contentsScale = pixelScale
        frameLayer.magnificationFilter = .linear
        frameLayer.minificationFilter = .linear
        frameLayer.isOpaque = false
        // v257（用户：「连续点击之后，收缩的时候还是会抽搐」）：
        // frameLayer 是手动建的**子 layer**，不是 NSView 的 backing layer，
        // 所以给 contents 赋值会走 CALayer 默认的**隐式淡变（0.25s crossfade）**。
        // 每次掉头 startLeg 都在改 contents，这个淡变就和离散帧动画叠加：
        // 动画按 timeOffset/speed 走帧，同时模型层在做淡入淡出 → 收缩时看起来就是抽搐。
        // 显式声明 contents 无动作，彻底关掉隐式动画。
        frameLayer.actions = ["contents": NSNull()]
        frameLayer.contents = frames[0]
        host.layer?.addSublayer(frameLayer)

        panel.orderFrontRegardless()
        // 2026-11-23 补测「第一帧」：orderFront 只是把窗口登记进窗口服务器，
        // 真正把首帧提交给渲染服务器要等一次 display + CATransaction.flush。
        // 这一下之后到下一 vsync 就会出像素（120Hz 屏 ≤8.3ms），日志按「提交时刻」记。
        panel.displayIfNeeded()
        CATransaction.flush()
        let tFirstFrame = measure ? CFAbsoluteTimeGetCurrent() : 0
        if measure { memPeak = max(memPeak, Self.footprintMB()) }
        overlay = panel

        // 真窗退到幕后：动画期间由覆盖窗上的帧序列代替。
        // 收起时窗口必须保持 isVisible（外部还在用它判断状态），只把 alpha 归零。
        window.alphaValue = 0

        let phases = geniePhases(progress: opening ? 1 : 0, window: viewWindow, icon: viewSlot, edge: .top)
        Log.info("Motion", String(format: "genie %@：窗 %.0f×%.0f 图标 %.0f×%.0f 行程 %.0f 弯 %.0fms 滑 %.0fms 弯完于 %.0f%% 播放 %.0fms",
                                  opening ? "展开" : "收起",
                                  viewWindow.width, viewWindow.height,
                                  viewSlot.width, viewSlot.height,
                                  abs(viewWindow.maxY - viewSlot.midY),
                                  phases.bendLength, phases.slideLength, phases.settled * 100, self.duration * 1000))
        if measure {
            Log.info("Motion", String(format: "genie 预渲染 %d 帧 %.0f×%.0f@%.1fx 耗时 %.0fms（刷新 %dHz，缓动 %.1f）",
                                  frames.count, bbox.width, bbox.height, pixelScale, buildMs,
                                  refresh, Double(Self.easeExponent())))
            let memAfter = Self.footprintMB()
            Log.info("Motion", String(format: "genie 阶段：显示准备 %.0fms · 快照 %.0fms · 落位 %.0fms · 降采样 %.0fms · 帧构建 %.0fms · 首帧上屏 %.0fms · 主线程总计 %.0fms · 动画 %.0fms",
                                  (tPrepared - tEnter) * 1000,
                                  (tSnapshot - tPrepared) * 1000,
                                  (tPlaced - tSnapshot) * 1000,
                                  (tDownscale - tPlaced) * 1000,
                                  buildMs,
                                  (tFirstFrame - tDownscale) * 1000 - buildMs,
                                  (tFirstFrame - tEnter) * 1000,
                                  self.duration * 1000))
            // 内存三段：基线（进函数）/ 帧序列就绪（峰值）/ 首帧后。
            Log.info("Motion", String(format: "genie 内存：基线 %.1fMB → 帧序列 %.1fMB（%d 帧 %.1fMB）→ 峰值 %.1fMB（+%.1f）· 首帧后 %.1fMB",
                                  memBefore, memAfterFrames, frames.count,
                                  Double(frameBytes) / (1024 * 1024),
                                  memPeak, memPeak - memBefore, memAfter))
        }

        // 排障：定格模式停在第一张，交给截图核对
        if hold != nil { return true }

        // 把这一腿的帧序列留给「反向播放」用（见 switchDirection）
        self.frames = frames
        self.frameLayer = frameLayer
        // 2026-11-23 补测：只在这一腿真正开播时启动显示链路探针；
        // 掉头（switchDirection）沿用同一个探针，因为帧序列没变、仍是同一次播放会话。
        pacer.start(refresh: refresh, frames: frames.count, duration: self.duration)
        startLeg(at: 0, speed: 1, duration: self.duration)
        return true
    }

    // MARK: - 播放（同一段动画，可时间反演）

    /// 当前播放位置（0…总时长）。正放时 = 已播时长；倒放时从当前位置往回减。
    private func currentPosition() -> TimeInterval {
        guard legDuration > 0 else { return 0 }
        let elapsed = CACurrentMediaTime() - legStart
        let pos = legPos + elapsed * Double(legSpeed)
        return min(max(0, pos), legDuration)
    }

    /// 起一段播放。帧序列固定不变，进度与方向全部由 timeOffset / speed 表达。
    private func startLeg(at position: TimeInterval, speed: Float, duration: TimeInterval) {
        guard let layer = frameLayer, frames.count > 1 else { finish(); return }
        stopWatchdog()
        // v254：不要先 removeAnimation。add(_:forKey:) 用同一个 key 会**原子替换**，
        // 先摘再挂中间会露出一帧模型值——收缩时就是那一下抽搐。
        let anim = CAKeyframeAnimation(keyPath: "contents")
        anim.values = frames
        anim.keyTimes = (0..<frames.count).map { NSNumber(value: Double($0) / Double(frames.count)) }
        anim.calculationMode = .discrete
        anim.duration = duration
        anim.fillMode = .both
        anim.isRemovedOnCompletion = false
        anim.beginTime = CACurrentMediaTime()
        anim.timeOffset = position
        anim.speed = speed
        // v252/v257：模型值必须落在**动画此刻正在显示的那一帧**。
        // 1) 掉头时 add(_:forKey:) 会原子替换，但同一事务里改 contents 仍可能起隐式动画，
        //    这里用 CATransaction 显式禁用（frameLayer.actions 已设 NSNull，双保险）。
        // 2) 索引公式必须和 keyTimes 一致：动画第 k 帧覆盖 [k/n, (k+1)/n)，
        //    所以显示帧是 floor(t·n)（clamp 到 n-1）；原来用 t·(n-1) 会差一帧，
        //    连点掉头时就是「闪一帧别的画面」。
        let t = min(max(0, position / max(0.0001, duration)), 1)
        let rawIdx = Int(floor(t * Double(frames.count)))
        let idx = min(max(0, rawIdx), frames.count - 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = frames[idx]
        CATransaction.commit()
        layer.add(anim, forKey: "genie.frames")

        legAnim = anim
        legStart = anim.beginTime
        legPos = position
        legSpeed = speed
        self.duration = duration
        legDuration = duration

        let remain = speed >= 0 ? max(0.02, duration - position) : max(0.02, position)
        let timer = Timer(timeInterval: remain + 0.02, repeats: false) { [weak self] _ in
            self?.finish()
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// 掉头：同一个动画把 speed 取反，从当前位置原速倒回去。
    /// 不重排帧、不重算曲线——位置、速度、帧全部连续，只是时间反演。
    /// 这就是「随点随停」在物理上该有的样子：不是停住重来，而是当场往回走。
    private func switchDirection(to newOpening: Bool, completion: (() -> Void)?) -> Bool {
        guard running, frames.count > 1, frameLayer != nil, legAnim != nil else { return running }
        let pos = currentPosition()

        // 连续反向后，靠近起点仍可能正要向终点播放；按实际方向续播，不提前露出整窗。
        stopWatchdog()
        opening = newOpening
        self.completion = completion
        let newSpeed: Float = legSpeed >= 0 ? -1 : 1
        Log.info("Motion", String(format: "genie 掉头 → %@：位置 %.0f/%.0fms，原速反演",
                                  newOpening ? "展开" : "收起", pos * 1000, legDuration * 1000))
        startLeg(at: pos, speed: newSpeed, duration: legDuration)
        return true
    }

    private func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
    }

    private func finish() {
        guard running else { return }
        stopWatchdog()
        let win = targetWindow
        let done = completion
        let wasOpening = opening
        teardownOverlay()

        if let win {
            if wasOpening {
                win.alphaValue = 1
                // v280（用户：「反复点按会抽搐」）：连点时上一腿的收起可能刚好在
                // 这一腿展开结束前后把窗口 orderOut；展开收尾必须保证窗口真的在屏上，
                // 否则播完漏斗整块面板不见了（看着就是抽一下然后消失）。
                if !win.isVisible { win.orderFront(nil) }
            } else {
                // v240（用户：「收纳动画重复播放，还有闪回」）：
                // 收起时**不能**先把 alpha 拉回 1 再 orderOut——那一下窗口会完整
                // 亮回来一帧，看起来就是「吸进去了又闪出来」。直接退场，alpha 留 0，
                // 由 PanelController.show 在下次展开前重置。
                win.orderOut(nil)
            }
        }
        // 快照定格模式（probe.genieHold）不跑 finish，这里不额外处理

        targetWindow = nil
        completion = nil
        running = false
        frames = []
        frameLayer = nil
        legAnim = nil
        legPos = 0
        legSpeed = 1
        legDuration = 0
        // 2026-11-23 补测：播放节奏在收尾前结算（探针随之停掉，不常驻），
        // 内存回落放在帧序列释放之后采一次，验证「峰值确实能还回去」。
        pacer.finish()
        if memBase > 0 {
            let memEnd = Self.footprintMB()
            let delta = memEnd - memPeak
            // phys_footprint 是整进程口径：可能因为系统未回收页、其他子系统（网络/图片解码）
            // 同时在分配而高于峰值。只如实报采样值，不用「回落」这种结论性措辞。
            Log.info("Motion", String(format: "genie 收尾：峰值采样 %.1fMB（基线 %.1f，+%.1f）· 收尾采样 %.1fMB（%@）",
                                      memPeak, memBase, memPeak - memBase, memEnd,
                                      delta <= 0
                                        ? String(format: "低于峰值 %.1f", -delta)
                                        : String(format: "高于峰值 %.1f（系统未回收或其他子系统）", delta)))
            memBase = 0
            memPeak = 0
        }
        done?()
    }

    private func teardownOverlay() {
        overlay?.orderOut(nil)
        overlay?.contentView = nil
        overlay = nil
    }

    // MARK: 工具

    /// 进程当前物理内存占用（MB）。排障用：看神灯帧序列把内存推高了多少。
    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024 * 1024)
    }

    /// 快照是不是「整张单色」（空白帧）。抽 24×24 个点看颜色种类，>1 即认为有内容。
    private static func isBlank(_ image: CGImage) -> Bool {
        let w = 24, h = 24
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        // 2026-11-30：上下文绘制与采样必须留在数组存储指针的有效期内。
        return pixels.withUnsafeMutableBytes { bytes in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            let first = UInt32(bytes[0]) << 16 | UInt32(bytes[1]) << 8 | UInt32(bytes[2])
            for i in stride(from: 4, to: bytes.count, by: 4) {
                let color = UInt32(bytes[i]) << 16 | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2])
                if color != first { return false }
            }
            return true
        }
    }

    /// 逐帧进度采样的缓动指数（1 = 线性）。默认 2.0。
    private static func easeExponent() -> CGFloat {
        let key = "probe.genieEase"
        guard UserDefaults.standard.object(forKey: key) != nil else { return 2.0 }
        return max(1.0, min(4.0, CGFloat(UserDefaults.standard.double(forKey: key))))
    }

    /// 帧预算：按 bbox 面积反推「帧数 × 像素倍率」，把整条帧序列压在 64MB 内。
    /// 2026-11-26 修复：原实现（pixelScale）只反推倍率且 `max(1, …)` 把下限钉在 1x，
    /// 窗口 bbox 稍大就必然超预算（1512×982 / 48 帧 ≈ 285MB）。
    /// 现在的取舍顺序：先降帧数（不低于 12 帧），连 12 帧 @1x 都放不下才降倍率（下限 0.5）。
    /// - Returns: 实际帧数（≤ requested）与渲染倍率（0.5…1.25）
    private static func framePlan(bbox: CGSize, requested: Int) -> (frames: Int, scale: CGFloat) {
        let budget: Double = 64 * 1024 * 1024
        let perFrameAt1x = Double(bbox.width * bbox.height * 4)
        let requested = max(1, requested)
        guard perFrameAt1x > 0 else { return (requested, 1) }
        let maxFramesAt1x = Int(budget / perFrameAt1x)
        if maxFramesAt1x >= requested {
            // 帧数放得下：用剩余预算换分辨率（最高 1.25x）
            let allowed = sqrt(budget / (perFrameAt1x * Double(requested)))
            return (requested, CGFloat(min(1.25, max(1, allowed))))
        }
        if maxFramesAt1x >= 12 {
            // 只降帧数，保 1x 分辨率
            return (maxFramesAt1x, 1)
        }
        // 极端大 bbox：12 帧 @1x 仍超预算 → 降倍率（0.5 下限，再低画面已不可用）
        let allowed = sqrt(budget / (perFrameAt1x * 12))
        return (12, CGFloat(max(0.5, min(1, allowed))))
    }

    /// 整张快照等比降采样（预渲染提速用）
    private static func downscale(_ image: CGImage, ratio: CGFloat) -> CGImage? {
        let w = max(1, Int((CGFloat(image.width) * ratio).rounded()))
        let h = max(1, Int((CGFloat(image.height) * ratio).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    private static func heldProgress() -> CGFloat? {
        guard UserDefaults.standard.object(forKey: "probe.genieHold") != nil else { return nil }
        return CGFloat(UserDefaults.standard.double(forKey: "probe.genieHold"))
    }

    /// 抓窗口快照并按窗口圆角裁出透明边角。
    private static func snapshot(of window: NSWindow) -> CGImage? {
        guard window.windowNumber > 0 else { return nil }
        guard let raw = ScreenSnapshot.legacyCapture(
            rect: .null,
            option: .optionIncludingWindow,
            windowID: CGWindowID(window.windowNumber),
            imageOption: [.boundsIgnoreFraming, .nominalResolution]) else { return nil }

        let w = raw.width, h = raw.height
        guard w > 0, h > 0 else { return nil }
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return raw
        }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let scale = window.frame.width > 0 ? CGFloat(w) / window.frame.width : 1
        let radius = Theme.Radius.window * scale
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.draw(raw, in: rect)
        return ctx.makeImage() ?? raw
    }

    /// AppKit 屏幕坐标（y 向上）→ 覆盖窗视图坐标（y 向下）
    private static func local(_ rect: NSRect, screen: NSRect) -> GenieRect {
        GenieRect(x: rect.minX - screen.minX,
                  y: screen.maxY - rect.maxY,
                  width: rect.width,
                  height: rect.height)
    }
}

// MARK: - 播放节奏探针（2026-11-23 补测）

/// 只在一腿神灯动画期间记录显示链路回调时刻，收尾时结算 p50/p95/max 与缺失回调。
///
/// 口径说明（避免把数字读错）：
/// - 这里量的是**显示链路回调节奏**，不是「主线程每帧画了多久」——后者由 genie 阶段日志给出。
/// - 帧序列由 Core Animation 在渲染服务器按 `contents` 关键帧播放；回调只记录显示时钟，
///   实际提交与呈现需要独立量测。
/// - 掉头会延续同一个探针（帧序列未变、仍是同一次播放会话）；`finish`/`cancel` 立即停表，
///   不做常驻轮询，符合「不为测量本身制造持续开销」。
private final class GenieFramePacer {

    private var link: CVDisplayLink?
    private var stamps: [CFTimeInterval] = []
    private let lock = NSLock()
    private var expectedRefresh = 60
    private var declaredFrames = 0
    private var declaredDuration: TimeInterval = 0

    func record(at time: CFTimeInterval = CACurrentMediaTime()) {
        lock.lock()
        stamps.append(time)
        lock.unlock()
    }

    func start(refresh: Int, frames: Int, duration: TimeInterval) {
        cancel()
        guard UserDefaults.standard.bool(forKey: "probe.genieFramePacing") else { return }
        expectedRefresh = max(30, refresh)
        declaredFrames = frames
        declaredDuration = max(0.001, duration)
        lock.lock()
        stamps.removeAll(keepingCapacity: true)
        lock.unlock()

        var newLink: CVDisplayLink?
        guard CVDisplayLinkCreateWithActiveCGDisplays(&newLink) == kCVReturnSuccess,
              let newLink else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        CVDisplayLinkSetOutputCallback(newLink, { _, _, _, _, _, ctx in
            guard let ctx else { return kCVReturnSuccess }
            Unmanaged<GenieFramePacer>.fromOpaque(ctx).takeUnretainedValue().record()
            return kCVReturnSuccess
        }, context)
        guard CVDisplayLinkStart(newLink) == kCVReturnSuccess else { return }
        link = newLink
    }

    func finish() {
        guard link != nil else { return }
        cancel()
        lock.lock()
        let list = stamps
        stamps.removeAll()
        lock.unlock()
        guard list.count > 6, let first = list.first, let last = list.last, last > first else { return }

        let intervals: [Double] = zip(list.dropFirst(), list).map { pair in
            (pair.0 - pair.1) * 1000
        }
        let sorted = intervals.sorted()
        let p50 = sorted[sorted.count / 2]
        let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        let elapsed = last - first
        let callbackRate = Double(list.count - 1) / elapsed
        let expectedTicks = Int((elapsed * Double(expectedRefresh)).rounded()) + 1
        let missing = max(0, expectedTicks - list.count)
        let sequenceRate = Double(declaredFrames) / declaredDuration
        Log.info("Motion", String(format: "genie 显示时钟回调：%.0fms · 刷新 %dHz · 回调 %d 次 ≈ %.1f次/秒（p50 %.1fms · p95 %.1fms · max %.1fms）· 帧序列 %d 张 / %.0f张/秒 · 缺失回调 %d（非应用 FPS）",
                                  elapsed * 1000, expectedRefresh, list.count, callbackRate,
                                  p50, p95, sorted.last ?? 0,
                                  declaredFrames, sequenceRate, missing))
    }

    func cancel() {
        if let link {
            CVDisplayLinkStop(link)
        }
        link = nil
    }
}
