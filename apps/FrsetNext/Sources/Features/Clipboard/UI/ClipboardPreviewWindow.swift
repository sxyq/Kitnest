import AppKit
import SwiftUI

// MARK: - 统一预览窗（v71，用户需求 2026-10-19「两种预览要一致，不能两套实现」）
//
// v206（用户：「JSON 文件的那种预览是不是单独窗口……全部删掉」）：
// 预览**只保留 hover 无边框窗**（无标题栏/无红绿灯）；persistent 标题栏窗代码已删除。
// 内容视图 ClipboardPreviewWindowView（类型图标 + 标题 + 时间/字数 + 预览|编辑分段 +
// 📌 固定 + 复制 + 关闭叉号）与 PreviewPopoverContentView 渲染保持一致。
//
// 📌 固定语义（两模式一致）：开 = 自动关闭全禁（移出不关、失焦不关），
//    只有 Esc / 叉号 / 条目删除 / 滚动出视口 / 程序化关闭会生效。
//
// 面板豁免：窗口 identifier = "frset.clipboardPreview"（PanelController.windowDidResignKey
// 据此在预览窗取得 key 时保持面板）。

public final class ClipboardPreviewWindowController: NSWindowController, NSWindowDelegate {

    private var model: PreviewPopoverContentModel
    private var item: ClipboardItem { model.item }
    /// 一次性空格预览提示（hover 态首帧显示）
    private var showsHint: Bool
    /// 编辑态变化上报（协调器据此暂停 hover 自动关闭）
    var onEditingChanged: ((Bool) -> Void)?
    /// 窗口已关闭上报（协调器 handleWindowDidClose 统一清理）
    var onWindowClosed: (() -> Void)?

    /// v197：入场/退场锚点（预览窗内归一化坐标，0,0 = 左上）。
    /// = 主面板里那一行在预览窗内的投影位置：预览在面板左侧时取右边缘，右侧时取左边缘。
    private var revealUnit = CGPoint(x: 0.5, y: 0.5)
    /// 收回动画进行中（防止 closeSlot 重入时重复 close）
    private var isClosing = false

    public init(model: PreviewPopoverContentModel, showsHint: Bool = false) {
        self.model = model
        self.showsHint = showsHint
        let initial = NSSize(width: 560, height: 420)
        // v206：只允许 hover 无边框预览窗；任何独立标题栏预览窗都不再创建
        let window = HoverPreviewWindow(contentRect: NSRect(origin: .zero, size: initial),
                                        styleMask: [.borderless],
                                        backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.minSize = NSSize(width: 420, height: 168)
        window.identifier = NSUserInterfaceItemIdentifier("frset.clipboardPreview")
        super.init(window: window)
        window.delegate = self
        configureHoverChrome(window: window)
        installContent()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 未实现（预览窗走代码构建）") }

    /// 按实际渲染字号和折行测量；长图片保留可读宽度，正文在窗内滚动。
    private static func initialSize(model fileModel: PreviewPopoverContentModel,
                                    visibleFrame: CGRect = NSScreen.main?.visibleFrame ?? .zero,
                                    panelFrame: CGRect = .zero) -> NSSize {
        let sideWidth = max(panelFrame.minX - visibleFrame.minX,
                            visibleFrame.maxX - panelFrame.maxX) - 20
        let maxWidth = min(760, visibleFrame.width - 16, max(420, sideWidth))
        let maxHeight = min(640, visibleFrame.height - 16)
        let model = fileModel.fileTextModel ?? fileModel
        let item = model.item
        if let image = fileModel.fileImage {
            return imageSize(image, maxWidth: maxWidth, maxHeight: maxHeight, chrome: 170)
        }
        switch model.kind {
        case .image:
            if let path = item.imagePath ?? item.thumbnailPath,
               // 2026-11-25（二轮复核 medium）：NSImage(contentsOf:) 是整图解码且绕过了
               // 已有图片缓存，悬停大图时主线程卡一下。改走带缓存的存储层读取。
               let image = ClipboardImageStorage.image(relativePath: path),
               image.size.width > 1, image.size.height > 1 {
                let ocrHeight: CGFloat = (PreviewPopoverDataBridge.shared.ocrText(for: item) ?? "").isEmpty ? 0 : 160
                let chrome: CGFloat = 100 + ocrHeight
                return imageSize(image, maxWidth: maxWidth, maxHeight: maxHeight, chrome: chrome)
            }
            return NSSize(width: min(520, maxWidth), height: min(360, maxHeight))
        case .file:
            let paths = (item.content ?? "").split(separator: "\n")
            let container = fileModel.fileIsDirectory || fileModel.fileURL.map(ArchiveCore.isArchive) == true
            let document = fileModel.fileURL.map {
                DocumentInlinePreview.supportedExtensions.contains($0.pathExtension.lowercased())
            } ?? false
            return NSSize(width: min(container ? 740 : document ? 680 : 560, maxWidth),
                          height: min(maxHeight, container || document ? 560 : paths.count == 1 ? 420 : max(240, CGFloat(paths.count) * 64 + 110)))
        case .json:
            return NSSize(width: min(640, maxWidth),
                          height: min(440 + (item.type == .file ? 100 : 0), maxHeight))
        default:
            // 窗口最多显示 640pt；只测量可见段，完整正文仍交给正式内容视图。
            let text = String(model.inlineText.prefix(8192))
            let kind = model.kind == .fileBackedText ? PreviewPopoverContentModel.classifyRawText(text) : model.kind
            var sidebar: CGFloat = 0
            let body: NSAttributedString
            if kind == .richText, let rich = model.richAttributed {
                body = rich
            } else {
                if kind == .markdown && text.split(separator: "\n").contains(where: { $0.hasPrefix("#") }) {
                    sidebar = 181
                }
                let font = kind == .code
                    ? NSFont.monospacedSystemFont(ofSize: CGFloat(CodePreviewPreferences.fontSize), weight: .regular)
                    : NSFont.systemFont(ofSize: 19.5 * Personalization.shared.clipboardPreviewScale)
                body = NSAttributedString(string: text, attributes: [.font: font])
            }
            let limit: CGFloat = kind == .code || sidebar > 0 ? 760 : 640
            let width = min(maxWidth, limit, max(440, body.size().width + sidebar + 36))
            let measured = body.boundingRect(with: NSSize(width: width - sidebar - 36, height: .greatestFiniteMagnitude),
                                              options: [.usesLineFragmentOrigin, .usesFontLeading])
            let chrome: CGFloat = (kind == .code ? 112 : 88) + (item.type == .file ? 100 : 0)
            return NSSize(width: width, height: min(maxHeight, max(model.kind == .fileBackedText ? 440 : 168,
                                                                  ceil(measured.height) + chrome)))
        }
    }

    private static func imageSize(_ image: NSImage, maxWidth: CGFloat, maxHeight: CGFloat,
                                  chrome: CGFloat) -> NSSize {
        let tall = image.size.height > image.size.width * 1.6
        let scale = min(1, min((min(720, maxWidth) - 24) / image.size.width,
                              tall ? 1 : (maxHeight - chrome) / image.size.height))
        return NSSize(width: min(maxWidth, max(420, image.size.width * scale + 24)),
                      height: min(maxHeight, max(200, image.size.height * scale + chrome)))
    }

    private func installContent() {
        guard let window else { return }
        let view = ClipboardPreviewWindowView(model: model, showsHint: showsHint,
                                              hoverStyle: true,
                                              onEditingChanged: { [weak self] editing in
                                                  self?.onEditingChanged?(editing)
                                              })
        let host = NSHostingView(rootView: view)
        if #available(macOS 13.0, *) { host.sizingOptions = [] }
        host.wantsLayer = true
        let bounds = window.contentView?.bounds ?? NSRect(origin: .zero, size: NSSize(width: 560, height: 420))
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        window.contentView = host
    }

    /// hover 态外观：透明窗口 + 内容自裁圆角。
    /// v71 修正：不再用 contentView.layer.masksToBounds 裁圆角——那会切断系统
    /// 阴影的形状采样，阴影退化成「窗口矩形」，肉眼看就是圆角外多了一层图层
    /// （用户实障截图）。改为 SwiftUI 内容自身 clipShape，阴影自动跟随圆角。
    private func configureHoverChrome(window: NSWindow) {
        window.isMovableByWindowBackground = true
        window.hasShadow = true
        window.isOpaque = false
        window.backgroundColor = .clear
    }

    // MARK: 呈现

    /// 打开/切换条目。同条目同模式重复呈现只前置窗口（persistent 保留缩放与编辑草稿）。
    func show(model newModel: PreviewPopoverContentModel,
              anchorRectInScreen: CGRect, panelFrame: CGRect, visibleFrame: CGRect, showsHint: Bool) {
        let newItem = newModel.item
        let sameItem = newItem.id == item.id
        let wasVisible = window?.isVisible == true
        let wasClosing = isClosing
        isClosing = false
        if wasClosing, let window {
            WindowReveal.reset(window)
            // 2026-11-26 修复（二轮复核 medium）：收起动画会把 window.alphaValue 动到 0，
            // 而重入时只复位了 isClosing。若不复位 alpha，反向动画跑完后窗口透明，
            // 但协调器认为 state=presented（finish 因 isClosing=false 不再 close），
            // 于是留下「不可见却算打开」的窗口。这里先把 alpha 拉回不透明，
            // 下面的抽屉展开分支会再平滑地把它带到终态。
            window.alphaValue = 1
        }
        let finishedLoading = sameItem && model.fileText == .loading && newModel.fileText != .loading
        let needsContent = !sameItem || self.showsHint != showsHint || finishedLoading
        self.showsHint = showsHint
        model = newModel
        if needsContent { installContent() }
        place(anchorRectInScreen: anchorRectInScreen,
              panelFrame: panelFrame, visibleFrame: visibleFrame, animated: wasVisible && (!sameItem || finishedLoading))
        guard let w = window else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let duration = reduceMotion ? 0.1 : Personalization.shared.openAnimation.duration
        if !wasVisible {
            // v282（用户：「悬停到剪贴板预览，它的展开动画之前有，重新实现一下」）：
            // 抽屉式展开改成**纯图层**动画——窗口直接落在最终位置，只有内容层从
            // 贴着面板的那条边拉出来（scaleX 0.04→1、scaleY 0.94→1、透明度 0→1）。
            //
            // v279 那版是逐帧改窗口 frame（18pt 窄条 → 整窗）：NSHostingView 每一帧
            // 都要重新布局一遍 markdown/图片（预览窗最大 560×420），于是动画本身就卡，
            // 看起来像「啪一下出现」而不是拉开。现在动画只发生在合成层，窗口尺寸一次不变，
            // SwiftUI 只布局一次。
            w.setFrame(w.frame, display: false)   // 由 place() 定好位置，这里不再改尺寸
            w.alphaValue = 0
            w.orderFront(nil)
            playDrawerReveal(on: w, duration: duration)
        } else {
            if wasClosing {
                // 2026-11-26 修复：窗口仍在屏上但正被收起时再次呈现——用零时长动画
                // 顶掉进行中的淡出，否则它跑完会把 alpha 停在 0。
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    w.animator().alphaValue = 1
                }
            }
            // 轻量呈现：不激活 app、不抢面板焦点
            w.orderFront(nil)
        }
    }

    /// 位置：贴主面板左侧（顶边对齐锚条目），放不下则右侧，最后夹在可见区内
    private func place(anchorRectInScreen: CGRect, panelFrame: CGRect, visibleFrame: CGRect, animated: Bool) {
        guard let window else { return }
        let size = Self.initialSize(model: model, visibleFrame: visibleFrame, panelFrame: panelFrame)
        var origin: NSPoint
        if panelFrame != .zero {
            let leftX = panelFrame.minX - size.width - 12
            let rightX = panelFrame.maxX + 12
            let x = leftX >= visibleFrame.minX + 8 ? leftX : rightX
            let y = anchorRectInScreen.maxY - size.height
            origin = NSPoint(x: x, y: y)
        } else {
            origin = NSPoint(x: anchorRectInScreen.maxX + 18,
                             y: anchorRectInScreen.maxY - size.height)
            if origin.x + size.width > visibleFrame.maxX - 8 {
                origin.x = anchorRectInScreen.minX - size.width - 18
            }
        }
        origin.x = min(max(origin.x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
        origin.y = min(max(origin.y, visibleFrame.minY + 8), visibleFrame.maxY - size.height - 8)
        let frame = NSRect(origin: origin, size: size)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Personalization.shared.openAnimation.duration
                context.timingFunction = Theme.Motion.caEaseOut
                window.animator().setFrame(frame, display: true)
            }
        } else {
            window.setFrame(frame, display: true)
        }
        // v197：锚点 = 主面板那一行投影到预览窗的邻边。
        // 预览在面板左侧 → 锚点取预览窗右边缘（x=1）；在右侧 → 取左边缘（x=0）。
        if size.height > 0 {
            let edgeX: CGFloat = origin.x >= anchorRectInScreen.maxX ? 0 : 1
            let uy = 1 - (anchorRectInScreen.midY - origin.y) / size.height   // 屏幕 y 向上 → 锚点 y 向下
            revealUnit = CGPoint(x: edgeX, y: min(max(uy, 0), 1))
        } else {
            revealUnit = CGPoint(x: 0.5, y: 0.5)
        }
    }

    /// v197：收回动画——缩回锚点再真正 close()。
    /// 协调器 closeSlot 统一走这里，保证预览也是「从哪来、回哪去」；
    /// 动画回调 + 兜底计时器都会 close()，close 本身幂等。
    func closeAnimated() {
        guard !isClosing else { return }
        guard let w = window, w.isVisible else { window?.close(); return }
        isClosing = true
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let duration = reduceMotion ? 0.1 : Personalization.shared.openAnimation.duration * 0.7
        let closingSession = model.sessionID
        let finish: () -> Void = { [weak self, weak w] in
            guard let self, let w, w.isVisible else { return }
            guard self.isClosing, self.model.sessionID == closingSession else {
                // 2026-11-26 修复：收起动画期间被 show() 重入（isClosing 已复位）或换了条目
                // → 撤销淡出，不能让窗口停在 alpha=0 却仍被协调器当作 presented。
                w.alphaValue = 1
                return
            }
            w.close()
        }
        // v282：收起与展开同一套图层动画（推回贴面板的那条边），
        // 不再用整窗缩放——那样收起来是「整块缩小」，和拉开的手感对不上。
        playDrawerReveal(on: w, duration: duration, reversed: true, completion: finish)
    }

    // MARK: - 抽屉展开 / 收回（v282）

    /// 贴着主面板的那条边把内容「拉出来 / 推回去」。
    ///
    /// 为什么不用窗口 frame 动画：预览窗是 NSHostingView 装的 markdown / 图片列表，
    /// 每改一次窗口尺寸都要整棵树重排一次（560×420 实测 30~60ms/帧），帧率必然崩，
    /// 观感就是「啪一下出现」。这里窗口尺寸从头到尾不变，只动合成层的 transform，
    /// 主线程零布局，动画跑在渲染服务器上。
    private func playDrawerReveal(on window: NSWindow,
                                  duration: TimeInterval,
                                  reversed: Bool = false,
                                  completion: (() -> Void)? = nil) {
        guard let content = window.contentView else {
            window.alphaValue = 1
            completion?()
            return
        }
        content.wantsLayer = true
        guard let layer = content.layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.alphaValue = 1
            completion?()
            return
        }
        // 锚点放在靠近主面板的竖直边：预览在面板左侧 → 右边缘（x=1），反之左边缘（x=0）。
        let edge: CGFloat = revealUnit.x >= 0.5 ? 1 : 0
        let bounds = layer.bounds
        layer.anchorPoint = CGPoint(x: edge, y: 0.5)
        layer.position = CGPoint(x: bounds.width * edge, y: bounds.height * 0.5)

        let identity = CATransform3DIdentity
        let squashed = CATransform3DMakeScale(0.045, 0.94, 1)
        let (from, to) = reversed ? (identity, squashed) : (squashed, identity)

        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: from)
        grow.toValue = NSValue(caTransform3D: to)
        grow.duration = duration
        grow.timingFunction = Theme.Motion.caEaseOut
        grow.isRemovedOnCompletion = true
        layer.add(grow, forKey: "drawer.transform")
        layer.transform = to

        window.alphaValue = reversed ? 1 : 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration * (reversed ? 0.75 : 1)
            context.timingFunction = Theme.Motion.caEaseOut
            window.animator().alphaValue = reversed ? 0 : 1
        } completionHandler: {
            // 还原锚点，别把下一次呈现的坐标系带偏（position 同步补回）。
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: layer.bounds.width * 0.5, y: layer.bounds.height * 0.5)
            if !reversed { window.alphaValue = 1 }
            completion?()
        }
    }

    // MARK: NSWindowDelegate

    /// 失焦策略（📌 固定中失焦不关）：hover 轻量态焦点去别处即关
    public func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, let w = self.window, w.isVisible, !w.isKeyWindow else { return }
            if MainPanelPreviewPopoverCoordinator.shared.previewPinned { return }
            MainPanelPreviewPopoverCoordinator.shared.dismiss(reason: .systemInterruption)
        }
    }

    public func windowWillClose(_ notification: Notification) {
        isClosing = false
        onWindowClosed?()
    }
}

/// hover 态无边框窗：可成为 key（点击编辑/选中文本时取得键盘焦点），但呈现时不主动抢
public final class HoverPreviewWindow: NSWindow {
    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }
}

// MARK: - 打开中的预览窗登记（兼容壳；窗口单例由协调器统一持有）


// MARK: - 窗口内容

struct ClipboardPreviewWindowView: View {

    private var item: ClipboardItem { model.item }
    var showsHint: Bool = false
    /// hover 态：内容自裁圆角（窗口透明，系统阴影跟随圆角形状）
    var hoverStyle: Bool = false
    var onEditingChanged: ((Bool) -> Void)? = nil

    // 注：本项目用 swiftc 直编（无 macro plugin），@State 宏不可用 → 统一用 @Stored（StateCompat）
    @Stored private var model: PreviewPopoverContentModel
    @Stored private var isEditing = false
    @Stored private var draft = ""
    /// 编辑态字符数缓存（2026-11-26 修复，low）：原来 body 里直接 `draft.count`，
    /// 每次击键都对可能 MB 级的全文做一遍字素分割（O(n)）。改为内容变化时用
    /// UTF-16 长度算一次并缓存，body 求值只读整数，长文编辑不再每键可感。
    @Stored private var draftCharCount = 0
    /// 📌 固定态（v71 起两模式共用：开 = 自动关闭全禁）
    @Stored private var pinned = MainPanelPreviewPopoverCoordinator.shared.previewPinned
    /// 关闭钮悬停态（红底白叉反馈）
    @Stored private var closeHover = false
    /// 「按代码看」：把 Markdown / JSON / 纯文本强制切到代码视图（代码预览对所有文本可达）
    @Stored private var forceCode = false

    init(model: PreviewPopoverContentModel, showsHint: Bool = false, hoverStyle: Bool = false,
         onEditingChanged: ((Bool) -> Void)? = nil) {
        self.showsHint = showsHint
        self.hoverStyle = hoverStyle
        self.onEditingChanged = onEditingChanged
        _model = Stored(wrappedValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsHint {
                hintBar
                Divider()
            }
            header
            Divider()
            if isEditing {
                editor
            } else {
                preview
            }
        }
        // v106：hover 态根背景置空，让液态玻璃面透出来（persistent 保留原实底）
        .background(hoverStyle ? Color.clear : Color(nsColor: OfficialChrome.windowBackground))
        .frame(minWidth: 420, minHeight: 168)
        // v121：内容顶部对齐（原来默认垂直居中，文件态内容少时上下各留一大片空白）
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(HoverClipModifier(active: hoverStyle))
        // v197（用户「剪贴板预览也一样，从一个点扩散成一个面」）：开合动画挪到
        // 窗口内容层（WindowReveal），从这里删掉 SwiftUI 的缩放/淡入，避免双重动效。
        .onExitCommand {
            // Esc 关闭（hover / persistent 两模式同效）
            MainPanelPreviewPopoverCoordinator.shared.dismiss(reason: .escape)
        }
        // hover 保活探测（与协调器的实测位置兜底双保险）
        .onPreviewPopoverHoverChanged { inside in
            MainPanelPreviewPopoverCoordinator.shared.popoverHoverChanged(inside)
        }
    }

    // MARK: 一次性提示条（空格预览 F6）

    private var hintBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "keyboard")
                .font(.system(size: 11))
            Text("Click or Space to preview · 单击或按空格预览")
                .font(.system(size: 11))
            Spacer()
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.separator)
    }

    // MARK: 预览态

    private var preview: some View {
        PreviewPopoverContentView(model: model, forceCode: forceCode)
            .id(model.sessionID)          // 编辑保存后换会话 → 视图重建、滚动位置归零
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: typeSymbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(displayTitle)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(subline)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            // 「按代码看」：任何文本都能切到代码视图（自动识别语言 + 换主题 + 富文本复制）
            if canToggleCode {
                Button {
                    forceCode.toggle()
                } label: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(forceCode ? Color.white : Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                                // 2026-11-23：静置底 primary 0.06 → Theme.State.hover（交互状态统一口径）
                                .fill(forceCode ? Color.accentColor : Theme.State.hover)
                        )
                }
                .buttonStyle(.borderless)
                .help(forceCode ? "退出代码视图" : "按代码查看（换主题 / 选语言 / 复制富文本）")
            }
            // v71：图片/文件条目没有可编辑的文本内容（content 是 @image#N: 文件名
            // 之类的引用串），对齐原版交互——隐藏「预览|编辑」分段，只保留预览
            if item.type != .image && item.type != .file {
                Picker("", selection: $isEditing) {
                    Text("预览").tag(false)
                    Text("编辑").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 132)
                .onChange(of: isEditing) { editing in
                    onEditingChanged?(editing)
                    if editing {
                        let full = PreviewPopoverDataBridge.shared.fullText(for: item)
                        draft = full
                        draftCharCount = (full as NSString).length   // 2026-11-26：同步缓存字符数
                        model = Self.makeModel(item: item, editedText: nil)
                    }
                }
            }
            Button {
                copyContent()
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13))
            }
            .buttonStyle(.borderless)
            .help("复制内容")
            // 📌 固定（v71 两模式统一语义：开 = 移出不关、失焦不关）
            Button {
                let newValue = !pinned
                MainPanelPreviewPopoverCoordinator.shared.previewPinned = newValue
                pinned = newValue
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(pinned ? Color.primary : Color.secondary)
                    .frame(width: 22, height: 22)
                    // 2026-11-23：固定态底 primary 0.1 → Theme.State.press（取值不变）
                    .background(Circle().fill(pinned ? Theme.State.press : Color.clear))
            }
            .buttonStyle(.borderless)
            .help(pinned ? "固定中：移开鼠标/失焦不再自动关闭（点击取消固定）"
                         : "固定预览：自动关闭全关，只能 Esc/叉号关闭")
            // 显式关闭叉号（v66）
            Button {
                MainPanelPreviewPopoverCoordinator.shared.dismiss(reason: .escape)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(closeHover ? Color.white : Color.secondary)
                    .frame(width: 22, height: 22)
                    // 2026-11-23：静置底 primary 0.06 → Theme.State.hover
                    .background(Circle().fill(closeHover ? Color.red : Theme.State.hover))
            }
            .buttonStyle(.borderless)
            .onHover { hovering in
                closeHover = hovering
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .help("关闭预览（Esc）")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: 编辑态

    private var editor: some View {
        VStack(spacing: 0) {
            TextEditor(text: $draft)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                // 2026-11-26 修复：字符数只在正文变化时算一次，body 不再每次求值做 O(n) 字素计数
                .onChange(of: draft) { newValue in
                    draftCharCount = (newValue as NSString).length
                }
            Divider()
            HStack(spacing: 10) {
                Text("\(draftCharCount) 字符")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { isEditing = false }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .keyboardShortcut("s", modifiers: .command)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    // MARK: 动作

    private func copyContent() {
        if isEditing {
            ClipboardManager.shared.copyText(draft, successMessage: "已复制")
        } else {
            ClipboardManager.shared.copy(item, autoPaste: false)
        }
    }

    private func save() {
        let content = draft
        ClipboardManager.shared.saveContent(dedupeKey: item.dedupeKey, newContent: content) { saved in
            guard let saved else {
                Toast.show("保存失败", icon: "exclamationmark.triangle", isWarning: true)
                return
            }
            model = Self.makeModel(item: saved, editedText: content)
            if draft == content { isEditing = false }
            Toast.show("已保存", icon: "checkmark.circle")
        }
    }

    // MARK: 模型 / 文案

    /// editedText == nil → 按条目分类（长文走异步落盘加载）；
    /// 编辑保存后 → 直接按内存里的新文本分类，避免读到旧文件。
    static func makeModel(item: ClipboardItem, editedText: String?) -> PreviewPopoverContentModel {
        let full = editedText ?? (item.textPath != nil
            ? item.content ?? "" : PreviewPopoverDataBridge.shared.fullText(for: item))
        var kind: PreviewPopoverContentModel.Kind?
        if editedText != nil {
            switch item.type {
            case .image: kind = .image
            case .file:  kind = .file
            default:     kind = PreviewPopoverContentModel.classifyRawText(full)
            }
        }
        return PreviewPopoverContentModel(item: item,
                                          source: .mainPreview,
                                          entry: .mainList,
                                          sessionID: UUID(),
                                          inlineText: full,
                                          kindOverride: kind)
    }

    /// 只有「短文本」内容能切代码视图：落盘长文只有前缀在内存里，切过去会看成残缺代码
    private var canToggleCode: Bool {
        switch model.kind {
        case .text, .markdown, .json: return true
        case .code, .fileBackedText, .image, .file, .richText: return false
        }
    }

    private var typeSymbol: String {
        switch item.type {
        case .text:     return "text.alignleft"
        case .richtext: return "doc.richtext"
        case .image:    return "photo"
        case .url:      return "link"
        case .file:     return "doc"
        }
    }

    private var displayTitle: String {
        if let alias = item.aliasTitle, !alias.isEmpty { return alias }
        if let title = item.title, !title.isEmpty { return title }
        let text = item.content ?? ""
        // 2026-11-30：标题只用首个非空行，不拆完整正文，也不复制整行后再截到80字。
        let firstLine = text.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
            .first ?? "（空内容）"
        return String(firstLine.prefix(80))
    }

    private var subline: String {
        var parts: [String] = [item.timestamp.relativeText]
        switch item.type {
        case .text, .richtext:
            let count = item.fullTextCharCount ?? item.content?.count ?? 0
            if count > 0 { parts.append("\(count) 个字符") }
        case .image:
            parts.append("图片")
        case .url:
            if let host = item.content.flatMap({ URL(string: $0)?.host }) { parts.append(host) }
        case .file:
            parts.append("文件")
        }
        if let app = item.sourceApp, !app.isEmpty { parts.append(app) }
        return parts.joined(separator: " · ")
    }
}

/// hover 态内容裁剪：临时浮层表面（active=false 时不裁，persistent 走系统标题栏圆角）
/// v106（2026-10-21 用户：「文本预览框要玻璃改造」，对齐 liquid-glass 规范）：
/// 毛玻璃材质 + 顶部高光渐变描边 + 柔和投影；对比度靠半实底 tint 保障。
/// 2026-11-23（需求 B：快捷小窗族统一表面）：手写的高光渐变描边 + 阴影字面量
/// （黑 0.22 / r16 / y6）收敛为 `.surface(.transient)`——统一玻璃面 + cardStroke
/// 发丝边（不画双高光）+ Theme.Shadow.transient（0.24 / r18 / y8，同一档柔投影）。
/// 「减弱透明度」由 GlassSurface 内部兜底为不透明底，可读性不变。
private struct HoverClipModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.surface(.transient, radius: Theme.Radius.window)
        } else {
            content
        }
    }
}
