import AppKit
import SwiftUI

/// 主面板浮窗（原作 Frset.FloatingPanel 的正向重建）
/// 实证行为：置顶(.floating)、nonactivating 不抢占应用焦点、400×700、
/// 点击面板外部 / 失焦自动关闭、毛玻璃 + 圆角、弹出时轻微缩放淡入。
public final class FloatingPanel: NSPanel {

    /// - Parameters:
    ///   - contentRect: 初始尺寸（宽度 400、高度默认 700，来自 Preferences.panel.width/height）
    ///   - rootView: SwiftUI 根视图（PanelRootView）
    public init(contentRect: NSRect, rootView: some View) {
        super.init(contentRect: contentRect,
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .floating                          // 浮在普通窗口之上
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false               // 只 orderOut，不销毁实例
        hidesOnDeactivate = false                  // 失焦关闭由 PanelController 统一处理
        // 接收 mouseMoved：悬停预览的行高亮/预览调度与「关闭后移动鼠标才解除抑制」
        // 依赖本地 mouseMoved 监视器（specs/12 §3.7），缺此设置抑制将无法解除。
        // 原作贴图窗亦有同名设置（specs/16 §3.5 实证 acceptsMouseMovedEvents=true）。
        acceptsMouseMovedEvents = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true

        // v74（用户需求）：**玻璃态统一**——主面板与「性能监测」面板/状态栏部件
        // 展开的 NSPopover 用同一材质 `NSVisualEffectMaterial.popover`（系统 popover
        // 的原生玻璃）。此前 solid = windowBackground 纯色（与监测面板观感割裂），
        // 用户明确要求参考性能图标展开面板。
        let radius = Personalization.shared.cornerRadius
        let hosting = NSHostingView(rootView: rootView)
        // v73（2026-10-19 用户反馈「比例非常怪/按钮全挤一起」的深层根因）：
        // NSHostingView 默认 sizingOptions 会把 SwiftUI 内容 fitting size 折成
        // 窗口尺寸请求。PanelRootView 根部有 .scaleEffect(fontScale=0.9)，内容
        // fitting 缩到 0.9 后 hosting 反向把窗口压成 360×0.9=324pt，与
        // PanelController 设定的 400×0.9=360 打架——每轮布局反复拉锯，最终
        // 停在窄值并被 persistSize 记住。与设置窗 800×1554 死循环崩溃同族。
        // 纪律：宿主窗口决定尺寸，内容只负责填充（sizingOptions=[] + safeArea=[]）。
        hosting.sizingOptions = []
        if #available(macOS 13.3, *) { hosting.safeAreaRegions = [] }
        // 2026-12-01：底衬与霜感由 PanelRootView 的 GlassSurface 单层着色，
        // 结构面只负责原生采样，不再额外叠 7% 白 / 6% 黑 tint。
        let glass = LiquidGlass.makeView(cornerRadius: radius, role: .panel)
        glass.autoresizingMask = [.width, .height]
        LiquidGlass.embed(hosting, in: glass)
        // v198（用户「没一点动效」根因）：NSGlassEffectView 的层不吃 transform/opacity
        // 的显式 CA 动画（实测 presentation 值始终是终态，动画被平台层吞掉）。
        // 把玻璃装进一个普通 NSView 容器，窗口 contentView = 容器——
        // WindowReveal 动的是容器层，玻璃只是子视图，整块面板就能真正缩放/淡入。
        let container = NSView(frame: NSRect(origin: .zero, size: contentRect.size))
        container.wantsLayer = true
        container.autoresizingMask = [.width, .height]
        glass.frame = container.bounds
        container.addSubview(glass)
        contentView = container
        Log.info("Panel", "玻璃容器: \(type(of: glass)) material=\(Personalization.shared.material.rawValue) reduceTransparency=\(LiquidGlass.reduceTransparency)")
    }

    /// 允许成为 key（顶部搜索框需要键盘输入）；
    /// .nonactivatingPanel 保证弹出/点击时不把焦点从当前应用抢走（即"不成为 key 的体感"）。
    public override var canBecomeKey: Bool { true }

    /// 对齐原作 init(coder:) 陷阱（0x10023c3e8）：禁止从 nib 反序列化创建
    public required init?(coder: NSCoder) {
        fatalError("FloatingPanel 不支持 NSCoder 初始化，请使用 init(contentRect:rootView:)")
    }
}

// MARK: - v66 个性化材质

extension FloatingPanel {

    /// 「个性化 → 背景材质」即时切换（v166.5：统一走 LiquidGlass，保留 solid 语义）
    ///
    /// v282：只在材质签名真的变了才重套；v293：签名下沉到 `GlassHost` 内部
    /// （解析后的完整签名，含后端/材质/焦点/外观/着色），这里不再维护第二份
    /// `[ObjectIdentifier: String]` 记账表——那张表既不随窗口释放收缩，
    /// 又在面板重建后按旧实例判重。
    ///
    /// 这个方法被 `syncPanelFrameToPersonalization()` 在**每次 show 前**调用；
    /// 给 NSVisualEffectView 重复赋 material/blending/state 会让 AppKit 作废整窗
    /// 玻璃采样（哪怕三个值一个都没变），那笔重采样正好压在点击路径上。
    /// `GlassHost.apply` 幂等短路，所以这里可以安全地每次 show 都调。
    public func applyPersonalizedMaterial() {
        guard let host = Self.glassHost(in: contentView) else { return }
        let personalization = Personalization.shared
        var style = host.style
        style.cornerRadius = personalization.cornerRadius
        style.role = .panel
        // 结构面恒为采样态：该开关只管内容卡片，切换卡片材质不该让整窗重采样。
        style.solid = false
        host.apply(style)
    }

    /// 在视图树里找玻璃宿主（面板可能被 WindowReveal 容器再包一层）。
    private static func glassHost(in view: NSView?) -> GlassHost? {
        guard let view else { return nil }
        if let host = view as? GlassHost { return host }
        for sub in view.subviews {
            if let hit = glassHost(in: sub) { return hit }
        }
        return nil
    }
}
