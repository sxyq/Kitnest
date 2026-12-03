import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 主面板 SwiftUI 根视图（1:1 复刻原版 Frset 1.3.12 实测版式）：
///
/// ```
/// ┌ 工具条：[截图][取色][悬浮剪贴板]     (主页│文件中转)     [⚙] ┐ 40pt
/// ├ 主页 ────────────────────────────────────────────────┤
/// │  🔍 搜索或输入 / 使用工具                                │
/// │  ‹ 2026年10月 ›                              ⌄          │
/// │  周日 周一 周二 周三 周四 周五 周六                       │
/// │  11  12  13  14  15  16  [17]                           │
/// │  18  19  20  21  22  23  24                             │
/// │  [缩略图] 标题 …                         ↓  ↵           │
/// └──────────────────────────────────────────────────────┘
/// ```
///
/// 说明：原版主页**没有**区段标题、没有底部退出/设置栏、没有「⋯」菜单，
/// 剪贴板也不是「标题 + 过滤栏 + 表格」——就是一条条的行。这里按原版收敛。
///
/// v41（2026-10-18 用户澄清）：主面板版式**保持官方原样**（400pt、顶部三段），
/// 大侧边栏改造只作用于**设置窗口**（见 SettingsRootView）。
/// v60（2026-10-19 用户决策）：「性能监测」页删除——只保留独立窗口一套实现
/// （MonitorPopoutWindow，⌥P / ⌥M / 状态栏部件点击直达），避免两套实现打架。
/// 本面板唯一新增：顶部「文件中转」分段受「设置 → 常规 → 功能」开关控制显隐。
struct PanelRootView: View {
    @Environment(\.isSettingsPreview) private var isSettingsPreview
    @Environment(\.settingsPreviewClipboardItems) private var previewClipboardItems
    @ObservedObject var presentation: PanelPresentationState
    var onDismiss: () -> Void
    var onOpenSettings: () -> Void

    /// 当前页与选中模块（nil = 主页；非 nil = 性能监测页 + 该模块）
    @ObservedObject private var monitorPresenter = MonitorCenterPresenter.shared
    /// 个性化（v66：字号缩放 / 强调色 / 打开动画 / 密度——即改即生效）
    @ObservedObject var personalization: Personalization = .shared
    var previewPages: [PanelCenterPage]? = nil
    @Environment(\.settingsPreviewIsMidnight) private var previewIsMidnight
    private var theme: ThemeAppearance {
        ThemeAppearance(personalization: personalization,
                        isMidnight: previewIsMidnight ?? AppearanceState.shared.isMidnight)
    }
    /// 底部工具条「标签」→ 标签管理 sheet（官方原版工具条第 3 个图标）
    @Stored private var isShowingTagSheet = false
    /// 底部工具条的搜索框展开态（点击放大镜展开）
    @Stored private var isSearchExpanded = false
    @Stored private var previewPage: PanelCenterPage = .home
    @Stored private var previewFilter = ClipboardFilterKind.all
    @Stored private var previewSearch = ""
    @Stored private var previewFeedback = ""
    @Stored private var previewPinned = false
    /// 「文件中转」分段作为放置目标（文件拖到分段上即存本地中转）
    @Stored private var transferTabTargeted = false
    /// 底部搜索框焦点
    @FocusState private var bottomSearchFocused: Bool
    /// 「减弱动态效果」（系统辅助功能）：底部搜索的展开/收起动画要跟着降级为瞬切，
    /// 全仓同一口径（见 CaptureActionToolbarView 的 `withAnimation(reduceMotion ? nil : …)`）。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 顶部页签选中胶囊的形变命名空间（2026-11-28）：让胶囊在两个分段之间连续滑动。
    /// 安全性判据只看**被匹配双方由谁直接摆放**——这里是 `pageSegments` 的 `HStack`，
    /// 不是自定义 `Layout`，因此不会生成点击拦截层（详见 `segmentItem` 上方的说明）。
    @Namespace private var segmentPillNS
    /// 剪贴板列表当前选中项（编辑/上传按钮按选中态启用，2026-10-18）
    @Stored private var selectedClipboardItem: ClipboardItem?
    @Stored private var backgroundImage: (path: String, image: NSImage?)?
    // v177（用户：设置里自定义顶部页面的展现，关掉的不占内存）；v181 增加可拖拽顺序
    @AppStorage(PanelSegments.homeKey) private var segmentHome = true
    @AppStorage(PanelSegments.monitorKey) private var segmentMonitor = true
    @AppStorage(PanelSegments.transferKey) private var segmentTransfer = false
    @AppStorage(PanelSegments.castKey) private var segmentCast = false
    /// v260：「常规 → 功能」里四个勾选框的门控状态。
    /// 之前 showSystemStatus / showCalendar / panel.transferDock 全仓没有读取方，
    /// 用户勾掉也看不到变化（「这个设置之后无效」）。这里作为分段/卡片显隐的前置条件，
    /// 与「个性化 → 主面板页面」的勾选是 AND 关系：两处都开才出现。
    @AppStorage("showCalendar") private var featureCalendar = true
    @AppStorage(Preferences.Keys.transferFeatureEnabled) private var transferFeatureEnabled = true
    /// 顺序串（CSV）——单独观察它，设置里拖完顺序面板立刻重排
    @AppStorage(PanelSegments.orderKey) private var segmentOrderRaw = ""
    /// 首页网盘链接条数据源（v74：复制网盘链接 → 自动弹出 + 日历下移）
    @ObservedObject private var clipboard = ClipboardManager.shared
    private var homeClipboardItems: [ClipboardItem] {
        isSettingsPreview ? previewClipboardItems : clipboard.items
    }

    /// v250：拖文件到图标后的转入弹框（挂在面板根上，任意页面都能弹）
    @Stored private var intake: TransferIntakeRequest?
    @Stored private var showsTransferLogin = false
    @Stored private var pendingCloudURLs: [URL] = []

    private var page: PanelCenterPage { isSettingsPreview ? previewPage : monitorPresenter.activePage }

    /// 顶部实际出现的页面（顺序 = 设置里拖拽的顺序，过滤掉关掉的）
    private var enabledPages: [PanelCenterPage] {
        if isSettingsPreview, let previewPages { return previewPages }
        return PanelSegments.decode(segmentOrderRaw).filter { isSegmentOn($0) }
    }

    private func isSegmentOn(_ page: PanelCenterPage) -> Bool {
        switch page {
        case .home:        return segmentHome
        case .performance: return segmentMonitor
        // v260：关掉「启用文件中转」或「常规 → 功能 → 文件中转」时，
        // 顶部的中转/投屏按钮一起消失，不再留一个只能显示「已关闭」的空壳按钮。
        // 「个性化 → 主面板页面」仍决定功能开启后是否显示该分段（两者 AND）。
        // 2026-11-25（二轮复核）：v260 注释声明「功能开关 AND 显示开关」，实现漏了 AND——
        // 关掉「启用文件中转」后顶部分段仍显示且能进 TransferDockView。补上。
        case .transfer:    return segmentTransfer && transferFeatureEnabled
        case .cast:        return segmentCast
        }
    }

    /// 当前应渲染的页面：选中页被关掉时落到第一个启用页；全关时回主页占位
    private var activePage: PanelCenterPage {
        let pages = enabledPages
        if pages.contains(page) { return page }
        return pages.first ?? .home
    }

    /// 关掉当前页后把 presenter 拉回到可用页（否则分段高亮会全灭）
    private func normalizeSegmentSelection() {
        if isSettingsPreview { return }
        let pages = enabledPages
        if !pages.isEmpty, !pages.contains(page) {
            monitorPresenter.page = pages[0]
        }
    }

    // Midnight 主题覆盖（由 .frsetAppearanceTheme() 注入；非 Midnight 时全为 nil/false）
    @Environment(\.midnightCardBackgroundOverride) private var midnightCardBackground
    @Environment(\.usesMidnightTextColor) private var usesMidnightTextColor
    @Environment(\.midnightTextColorOverride) private var midnightTextColor

    var body: some View {
        VStack(spacing: 0) {
            // v73：锚点展开时顶部让出 9pt 给三角指示器（画在窗口内，避免被窗口
            // 边界裁剪——SwiftUI overlay 超出窗口 frame 的部分不会渲染）。
            if presentation.anchored {
                Color.clear.frame(height: 9)
            }
            toolbar
            content
        }
        // v66 字号缩放：窗口宽高在 PanelController 侧已按 fontScale 联动（v73 修正）。
        // v73（2026-10-19 用户反馈「比例非常怪、按钮挤一堆」）：此处**不再**对内容
        // 叠加 scaleEffect——否则窗口 400×0.9=360 与内容再缩 0.9=324 双重缩放，
        // 表现为内容只占窗口 90%（右侧空条）+ hosting 反向压窗（324pt）拉锯。
        // 纪律：缩放只发生一处（窗口尺寸），内容始终 1:1 填充窗口。
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // 强调色 + Midnight 统一主题入口（个性化改色即生效；覆盖子树全部 theme.accent）
        .frsetThemeChrome()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // 底部悬浮工具条（官方原版主页，2026-10-18 补齐）：仅主页显示
        .overlay(alignment: .bottom) {
            if activePage == .home {
                bottomToolbar
                    .padding(.bottom, 14)
            }
        }
        .sheet(isPresented: $isShowingTagSheet) {
            TagManagementSheet()
        }
        .onReceive(NotificationCenter.default.publisher(for: .clipboardSelectionChanged)) { note in
            if isSettingsPreview { return }
            selectedClipboardItem = note.object as? ClipboardItem
        }
        .onReceive(NotificationCenter.default.publisher(for: TagStore.manageRequestedNotification)) { note in
            if !isSettingsPreview, note.object as? String == "panel" { isShowingTagSheet = true }
        }
        // v197（用户「从一个点扩散成一个面，从哪来回哪去」）：开合动画整体挪到
        // 窗口内容层（Core/WindowReveal）——只有窗口层的 transform 才能连玻璃一起
        // 从菜单栏图标处展开/收回；SwiftUI 侧不再叠 scale/offset/opacity，
        // 否则窗口层缩放 + 内容再缩放 = 双重动效（历史 v73 的「比例怪」同源）。

        // 切页：关预览——主页 hover 打开的预览不能跟到中转站页
        // （与 ClipboardTableView 的 tracking 禁用双保险）
        .onChange(of: page) { newPage in
            if isSettingsPreview { return }
            Log.info("Panel", "切页: \(newPage)")
            RenderProbe.snapshotAll(reason: "pageChange")
            MainPanelPreviewPopoverCoordinator.shared.dismiss(reason: .programmatic)
            // 切到中转页**不再**自动起直传服务（2026-10-20 用户需求）：
            // 服务按需启动——勾选文件后点「扫码直传」才拉起并生成二维码。
        }
        // v260：中转功能开关关掉时，顶部分段一起隐藏（isSegmentOn 里做了门控），
        // 并通过下面的 onChange 把当前页收回到可用页，不留空壳按钮。
        // v177：分段开关变化 → 若当前页被关掉，切到第一个还开着的页面
        .onChange(of: segmentHome) { _ in normalizeSegmentSelection() }
        .onChange(of: segmentMonitor) { _ in normalizeSegmentSelection() }
        .onChange(of: segmentTransfer) { _ in normalizeSegmentSelection() }
        .onChange(of: segmentCast) { _ in normalizeSegmentSelection() }
        .onChange(of: transferFeatureEnabled) { _ in normalizeSegmentSelection() }
        // v260：功能总开关 / 常规页勾选变化也要立刻收掉当前页，否则停留在已隐藏的分段上
        // v181：顺序变了 → 当前页还在就保持不动，只是重排（关掉当前页的老逻辑走上面）
        .onChange(of: segmentOrderRaw) { _ in normalizeSegmentSelection() }
        // Esc 分两级（2026-11-28）：底部搜索展开时先收搜索、面板留在原地，
        // 再按一次才收面板。用户正在输入却整个面板消失是明显的误伤。
        // 这里仍只有**一个** onExitCommand，所以不存在「TextField 自己收一次 +
        // 根节点再收一次面板」的双触发；也不涉及 Island 的三段式逻辑（另一模块）。
        .onExitCommand {
            if isSearchExpanded {
                closeBottomSearch(clear: false)
            } else {
                onDismiss()
            }
        }
        .overlay(alignment: .bottom) {
            if isSettingsPreview, !previewFeedback.isEmpty {
                Text(previewFeedback).font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(6).background(theme.cardFill, in: Capsule())
                    .padding(.bottom, 58).allowsHitTesting(false)
            }
        }
        .task(id: "\(isSettingsPreview || presentation.visible)-\(personalization.backgroundImagePath)") { @MainActor in
            let path = personalization.backgroundImagePath
            if backgroundImage?.path != path { backgroundImage = nil }
            guard !path.isEmpty else { return }
            guard isSettingsPreview || presentation.visible else {
                backgroundImage = nil
                return
            }
            let image: NSImage? = await withCheckedContinuation { continuation in
                PreviewImageLoader.shared.loadImage(
                    at: URL(fileURLWithPath: path), needsFullRebuild: true, originalSize: true
                ) { continuation.resume(returning: $0) }
            }
            guard !Task.isCancelled else { return }
            backgroundImage = (path, image)
        }
        // v206：JSON 检视器独立窗已删除 → 面板不再接收「拖 .json 开窗」的拖放
        .background {
            // 背景图保留原图；所有外观都继续叠同一通透度底衬与霜感。
            if let backgroundImage,
               backgroundImage.path == personalization.backgroundImagePath,
               let image = backgroundImage.image {
                GeometryReader { geo in
                    ZStack {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                        Color(nsColor: .windowBackgroundColor)
                            .opacity(personalization.backgroundImageDim)
                        GlassSurface(includesBlur: false)
                    }
                }
            } else {
                // v203（用户：「通透度/磨砂改了无效」）：主面板原本只有窗口里那层
                // NSVisualEffectView，两个滑块完全读不到。这里叠统一结构面的
                // 「通透度底衬 + 磨砂霜感」（includesBlur=false，不叠第二层模糊，
                // 毛玻璃由 FloatingPanel 提供）。
                GlassSurface(includesBlur: false)
            }
        }
        .foregroundStyle(bodyTextColor)
        // v73（2026-10-19 用户反馈）：锚点展开时面板顶部中央画三角，指向菜单栏图标
        // ——即用户描述的「一个三角形从图标这里指下来、正对位置」。与下方
        // scaleEffect(anchor:.top)「长出来」弹簧组合，整体观感为从图标下方弹出。
        // 非锚点路径（快捷键/菜单）不显示，保持右缘停腾的干净形态。
        .overlay(alignment: .top) {
            if presentation.anchored {
                // 注：不可用 windowBackgroundColor——面板本身白底，白三角=隐形。
                // 用 primary 12% 浅灰，白底上清晰、深色主题下自动反相。
                AnchorArrow()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 26, height: 10)
                    .allowsHitTesting(false)
            }
        }
        // ⌥F「打开并搜索」：聚焦主面板顶部搜索框；若当前在性能页则先回主页
        // 排障探针：FRSET_PREVIEW_PROBE=1（或 defaults 键 probe.preview=text|image）时
        // 面板显示后自动弹预览，用于无鼠标环境验证 Markdown 目录侧栏 / 图片预览 / OCR 文本行。
        // 注意挂在「面板可见」上而不是 onAppear：popover 挂在面板窗口上，面板没显示时弹了也看不见。
        .onChange(of: presentation.visible) { visible in
            if isSettingsPreview { return }
            guard visible else { return }
            let mode = ProcessInfo.processInfo.environment["FRSET_PREVIEW_PROBE"]
                ?? (UserDefaults.standard.string(forKey: "probe.preview"))
            guard let mode, mode != "0" else { return }
            let wantedType: ClipboardItemType = (mode == "image") ? .image : .text
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                guard let item = ClipboardManager.shared.items.first(where: { $0.type == wantedType }) else {
                    Log.info("Panel", "预览探针：没有可预览的 \(wantedType) 条目")
                    return
                }
                // 图片探针：没有缓存 OCR 文本时先塞一段样例，好让「复制文本/重新识别」行可见
                if wantedType == .image, PreviewPopoverDataBridge.shared.ocrText(for: item) == nil {
                    PreviewPopoverDataBridge.shared.saveOCRText(
                        "（探针样例）OCR 识别文本：这里展示识别结果，可一键复制。",
                        for: item)
                }
                Log.info("Panel", "预览探针：弹出 \(item.type) 条目（\(item.fullTextCharCount ?? 0) 字符）")
                _ = MainPanelPreviewPopoverCoordinator.shared.present(
                    for: item,
                    anchorRectInWindow: CGRect(x: 24, y: 250, width: 340, height: 60))
            }
        }
        // 面板直接以中转页打开时（上次停留页）也不自动起直传服务：
        // 按需启动，勾选文件后点「扫码直传」才拉起（2026-10-20 用户需求）
        .onAppear {
            if isSettingsPreview { return }
            if page == .transfer { Log.info("Panel", "中转页打开：直传服务保持按需启动") }
            // v177 排障：记录当前启用了哪些页面（关掉的不创建视图，日志里应看不到它们）
            let names = enabledPages.map { PanelSegments.title($0) }.joined(separator: ",")
            Log.info("Panel", "分段启用：[\(names)]，当前页=\(PanelSegments.title(activePage))")
            normalizeSegmentSelection()
        }
        // ⌥F「打开并搜索」：先回到主页（搜索框在主页顶部），聚焦由 SearchSectionView 处理
        .onReceive(NotificationCenter.default.publisher(for: .frsetTransferIntake)) { note in
            if isSettingsPreview { return }
            guard let urls = note.userInfo?["urls"] as? [URL], !urls.isEmpty else { return }
            intake = TransferIntakeRequest(urls: urls)
        }
        .sheet(item: $intake, onDismiss: {
            if !pendingCloudURLs.isEmpty { showsTransferLogin = true }
        }) { req in
            TransferIntakeDialog(
                request: req,
                onConfirm: { choice in
                    intake = nil
                    switch choice {
                    case .cloud:
                        guard TransferDockService.shared.loggedIn else {
                            pendingCloudURLs = req.urls
                            return
                        }
                        TransferDockService.shared.uploadBatch(req.urls)
                    case .local:
                        LocalTransferStore.shared.add(urls: req.urls) { count in
                            if let error = LocalTransferStore.shared.lastError {
                                Toast.show(error, icon: "exclamationmark.triangle", isWarning: true)
                            } else {
                                Toast.show("已暂存 \(count) 个文件到本地中转", icon: "internaldrive")
                            }
                        }
                    }
                },
                onCancel: { intake = nil })
        }
        .onReceive(NotificationCenter.default.publisher(for: .frsetOpenTransferLogin)) { _ in
            if isSettingsPreview { return }
            showsTransferLogin = true
        }
        .sheet(isPresented: $showsTransferLogin, onDismiss: { pendingCloudURLs = [] }) {
            TransferDockLoginView(
                onCancel: {
                    pendingCloudURLs = []
                    showsTransferLogin = false
                },
                onLoggedIn: {
                    let urls = pendingCloudURLs
                    pendingCloudURLs = []
                    showsTransferLogin = false
                    if urls.isEmpty {
                        TransferDockService.shared.refresh()
                    } else {
                        TransferDockService.shared.uploadBatch(urls)
                    }
                })
        }
        .onReceive(NotificationCenter.default.publisher(for: .frsetFocusPanelSearch)) { _ in
            if isSettingsPreview { return }
            if page != .home { monitorPresenter.selectHome() }
        }
    }

    private var bodyTextColor: Color {
        (usesMidnightTextColor ? midnightTextColor : nil) ?? .primary
    }

    private var cardBackground: Color {
        midnightCardBackground ?? Theme.cardBackground
    }

    /// v73：面板顶部三角指示器（锚点展开时显示，尖端指向菜单栏图标）
    private struct AnchorArrow: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))   // 顶点（朝上，指向图标）
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
            return p
        }
    }

    // MARK: - 顶部工具条（40pt，原版同序：截图 / 取色 / 悬浮剪贴板 ｜ 分段 ｜ 设置）

    // v84（2026-10-20 用户反馈「性能监测/文件中转的切换压在截屏/录屏/取色按钮上」）：
    // 原实现用 ZStack 把「左图标组 + 齿轮」（下层）与「居中的三段分段」（上层）叠在一起。
    // 面板宽 360~400pt 时，分段总宽 ≈204pt、两侧各只剩 ≈78~98pt，而左侧图标组
    // （3×22 + 2×20 spacing ≈ 106pt）比余量更宽 → 分段整块压在截图/取色/悬浮剪贴板
    // 图标上（用户实拍重叠）。现改为**三段式自绘布局**（见 PanelToolbarLayout）：
    // 图标组贴左、齿轮贴右、分段在整条工具条上居中；只有居中会压到两侧时才向外让位。
    //
    // v236（2026-11-06 用户：「顶部的主页监测没有居中，它是可以开关部分的，
    // 开关之后还是要保持正确的居中」）：v84 用的 HStack + 两个 Spacer 只能保证
    // 「分段居中于左组与齿轮**之间**的剩余空间」——左组 90pt、齿轮 22pt，两者不等，
    // 于是分段中心恒定右偏 (90-22)/2 = 34pt。实测面板 360pt 时「主页」胶囊中心
    // 落在 193.8pt（面板正中 180pt），肉眼一眼看出偏右。
    // 分段本身随「设置 → 主面板页面」开关增删，宽度会变；Layout 的居中规则与宽度无关，
    // 所以开关之后仍然居中。
    private var toolbar: some View {
        PanelToolbarLayout(minGap: 6) {
            // 左侧三个动作图标（原版：截图、取色 ⌥C、悬浮剪贴板）
            // v236.1：分段开到 4 个时图标间距从 12 收到 8——左组宽度直接决定
            // 「居中带」的宽度（2×(面板半宽 − 左组 − 间距)），四段全开时它是唯一
            // 卡脖子的量。省下的 8pt 全给分段，居中就不用再拿文字去换。
            HStack(spacing: enabledPages.count >= 4 ? 8 : 12) {
                captureAction
                captureButton("eyedropper", title: "取色 ⌥C", mode: .color)
                Button {
                    if isSettingsPreview { previewFeedback = "浮动窗入口演示"; return }
                    onDismiss()
                    FloatingClipboardWindowController.shared.toggle()
                } label: {
                    Image(systemName: "macwindow")
                        .font(.scaledSystem(size: 14, scale: personalization.fontScale))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(SpringyIconButtonStyle())
                .focusable(false)
                .foregroundStyle(.secondary)
                .help("悬浮剪贴板")
                .accessibilityLabel("悬浮剪贴板")
            }
            // 中间分段（原版胶囊式：选中项浅蓝底）。
            // 窄面板下的缩字由 PanelToolbarLayout 按「可用宽度」提案触发
            // Text 的 minimumScaleFactor 兜底，不会与左右图标重叠。
            pageSegments
            // 齿轮菜单（官方原版 1:1，2026-10-18 实测截图）：
            // 置顶窗口 ⌘P / 悬浮剪贴板 ⇧⌘V / ─ / 暂停记录剪贴板 /
            // 设置 ⌘, / 使用统计 / ─ / 退出 ⌘Q
            // v85（2026-10-20 用户要求）：移除「功能建议」入口
            Menu {
                if isSettingsPreview {
                    Toggle("置顶窗口", isOn: $previewPinned)
                    Button("悬浮剪贴板") { previewFeedback = "浮动窗入口演示" }
                    Button("设置") { previewFeedback = "这里只调整模拟场景" }
                } else {
                Toggle("置顶窗口", isOn: Binding(
                    get: { PanelController.shared.isPinned },
                    set: { PanelController.shared.isPinned = $0 }
                ))
                .keyboardShortcut("p", modifiers: .command)
                Button("悬浮剪贴板") {
                    onDismiss()
                    FloatingClipboardWindowController.shared.toggle()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                Button("查看收藏…") { FavoritesWindowController.shared.show() }
                Divider()
                // v97（2026-10-21 用户：「点击暂停统计剪贴板无效并且无提示」）：
                // Menu 内自定义 Binding 的 Toggle 在 macOS 上点击偶发不触发 set
                // （无效）且无任何反馈（无提示）。改 Button：点击必执行 + Toast
                // 明示新状态，标题随暂停/恢复切换。
                ClipboardRecordingMenu()
                Button("清空当前剪贴板") { ClipboardManager.shared.clearCurrentPasteboard() }
                Button("设置") { onOpenSettings() }
                    .keyboardShortcut(",", modifiers: .command)
                Button("使用统计") {
                    onDismiss()
                    StatisticsWindowController.shared.openStatistics()
                }
                Divider()
                Button("退出") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.scaledSystem(size: 14, scale: personalization.fontScale))
                    .frame(width: 22, height: 22)
                    .foregroundStyle(Color.secondary)   // 同截图钮：显式灰，避免落 accent
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .focusable(false)
            .help("设置")
            .accessibilityLabel("设置")
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    /// 「主页 | 性能监测 | 文件中转 | 投屏」四段分段（自绘胶囊，对齐原版选中态）
    /// v41：文件中转由设置开关控制显隐。
    /// v71：性能监测段恢复（用户需求「顶部加回三页面的切换」）——内容复用
    /// MonitorDetailView 同一套组件（与独立窗一致，不多一套实现）。
    /// v114（2026-10-25 用户需求）：投屏从文件中转拆出，新增第四段「投屏」。
    /// v181：顺序与显隐全部由设置里的「主面板页面」决定（可拖拽排序），
    /// 这里只按 `enabledPages` 依次画，不再写死四段。
    private var pageSegments: some View {
        HStack(spacing: 0) {
            ForEach(enabledPages, id: \.self) { item in
                if item == .transfer {
                    segmentItem(PanelSegments.title(item), selected: activePage == item) {
                        selectPage(item)
                    }
                    // 拖文件到「文件中转」分段 = 存进本地中转（硬链接，不复制数据）
                    .onDrop(of: [.fileURL], isTargeted: $transferTabTargeted) { providers in
                        dropToLocalTransfer(providers)
                    }
                    .overlay {
                        if transferTabTargeted {
                            Capsule(style: .continuous)
                                .strokeBorder(theme.accent.opacity(0.7),
                                              style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                                .padding(-2)
                        }
                    }
                    .help("文件中转：拖文件到这里存进本地中转（硬链接）")
                } else {
                    segmentItem(PanelSegments.title(item), selected: activePage == item) {
                        selectPage(item)
                    }
                    .help(segmentHelp(item))
                }
            }
        }
        .padding(2)
        // 兜底锚点（不是主机制）：`page` 落在外部的 @Published 单例
        // （MonitorCenterPresenter）上，`withAnimation` 的事务是否随 objectWillChange
        // 传到这次渲染没有静态保证。Island 的同款胶囊正是靠这一行隐式动画跑通的
        // （IslandSurface.swift:160）——两处同曲线，命中任意一条即可，同时命中不叠加。
        .animation(reduceMotion ? nil : segmentPillCurve, value: activePage)
    }

    private func segmentHelp(_ page: PanelCenterPage) -> String {
        switch page {
        case .home:        return "主页"
        case .performance: return "性能监测"
        case .transfer:    return "文件中转"
        case .cast:        return "投屏：Android 无线配对与镜像"
        }
    }

    private func selectPage(_ page: PanelCenterPage) {
        // 2026-11-28：切页必须发生在带动画的事务里，否则页签胶囊的 matchedGeometryEffect
        // 没有可插值的两端、直接瞬移。事务包在**切换点**（这里），预览态分支也要包
        // （它走 previewPage，不经过 presenter）。
        if isSettingsPreview {
            withAnimation(reduceMotion ? nil : segmentPillCurve) { previewPage = page }
            return
        }
        withAnimation(reduceMotion ? nil : segmentPillCurve) {
            switch page {
            case .home:        monitorPresenter.selectHome()
            case .performance: monitorPresenter.selectPerformance()
            case .transfer:    monitorPresenter.selectTransferDock()
            case .cast:        monitorPresenter.selectCast()
            }
        }
    }

    /// 页签胶囊的滑动曲线：`Theme.Motion.springSnappy`（0.22 / 0.85）。
    ///
    /// 与 `Theme.Motion.page`（easeOut 0.22）二选一时取前者：胶囊是在两个**槽位**之间
    /// 移动的实体，弹簧尾部那一点点回弹让「到位」有重量感；easeOut 的位移末端是硬停，
    /// 长距离（主页 ↔ 投屏）看着像被截断。0.85 阻尼的回弹幅度只有几个百分点，
    /// 不会真的压到相邻分段的文字上。
    private var segmentPillCurve: Animation { Theme.Motion.springSnappy }

    /// 文件拖到「文件中转」分段：进本地中转 + 切到中转页 + 轻提示
    private func dropToLocalTransfer(_ providers: [NSItemProvider]) -> Bool {
        if isSettingsPreview { return false }
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()
        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
                defer { group.leave() }
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let direct = item as? URL {
                    url = direct
                }
                if let url { lock.lock(); urls.append(url); lock.unlock() }
            }
        }
        group.notify(queue: .main) {
            guard !urls.isEmpty else { return }
            LocalTransferStore.shared.add(urls: urls) { count in
                if count > 0 {
                    // 分段未启用时仅提示，不切换页面。
                    // 同 selectPage：这也是一个切页点（拖入文件 → 跳中转页），它不走
                    // selectPage，漏包事务就会从旧分段瞬移。
                    if enabledPages.contains(.transfer) {
                        withAnimation(reduceMotion ? nil : segmentPillCurve) {
                            monitorPresenter.selectTransferDock()
                        }
                    }
                }
                if let error = LocalTransferStore.shared.lastError {
                    Toast.show(error, icon: "exclamationmark.triangle", isWarning: true)
                } else if count > 0 {
                    Toast.show("已暂存 \(count) 个文件到本地中转", icon: "internaldrive")
                }
            }
        }
        return true
    }

    // 页签选中胶囊为什么用 matchedGeometryEffect、又为什么在这里是安全的：
    //
    // 判据只看 **`matchedGeometryEffect` 的直接兄弟容器**是不是自定义 `Layout`。
    // 祖先里出现自定义 `Layout` **不构成风险**——本处 `pageSegments` 是 `HStack`(:477)，
    // `PanelToolbarLayout`（PanelToolbar.swift:62）摆放的是整条顶栏三块，胶囊的匹配发生在
    // `HStack` 内部的兄弟 `segmentItem` 之间，不跨那个边界。同构于已在生产运行的
    // `IslandSurface.swift:146-155`（普通 HStack + Button 的 background 内匹配）。
    // 真正的坏例是 `MonitorDetailView.swift:273-277`：那里兄弟项由 `FlowHStack`
    // **直接摆放**，才会生成不可见拦截层（v82：未选中按钮点不动）。
    //
    // 真机验收：展开四段后逐个点非当前分段，尤其点到胶囊正在滑动的那一瞬间。
    // `check.sh` 与 UI 一致性对命中测试回归不可见。
    // 若真出现点不动：第一处理是把胶囊从 `.background {}` 挪成 `ZStack` 兄弟层
    // （不动任何数值），第二处理才是退回「片内常驻 + 交叉淡」。
    private func segmentItem(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // v84：字号 12→11、内边距 12/4→9/3（面板 360pt 宽时与左右图标组共存，
            // 避免三段时间排不下被压缩或压住图标）
            // v236.1：横向再收到 7——四段全开时理想宽度 148pt，而 360pt 面板
            // （内容宽 332、左组 82、齿轮 22）留给居中的带宽只有 156pt，
            // 收窄后「居中」与「不截断文字」可以同时满足，不用二选一。
            Text(title)
                .font(.scaledSystem(size: 11, weight: selected ? .semibold : .regular, scale: personalization.fontScale))
                .foregroundStyle(selected ? theme.accent : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background {
                    if selected {
                        // 2026-11-28：同一条「胶囊」在两个分段之间插值滑动（旧版 `if selected`
                        // 只有插入/移除、没有可插值的两端，所以整块瞬移）。
                        // 必须留在 `HStack` 直接摆放的兄弟之间——换成自定义 `Layout`
                        // （如 `FlowHStack`）直接摆放就会生成点击拦截层，判据与坏例见
                        // `segmentItem` 上方的说明。
                        Capsule(style: .continuous)
                            .fill(theme.accent.opacity(0.16))
                            .matchedGeometryEffect(id: "segmentPill", in: segmentPillNS)
                    }
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        // v181：分段可重排后第一个分段不一定还是「主页」，键盘焦点环会随机落在首个分段上，
        // 看着像「同时选中了两个」——统一关掉焦点环（窗口里靠鼠标/快捷键操作）
        .focusable(false)
    }

    /// 截图按钮（原版注入层的「截图按钮 → 功能菜单」）
    ///
    /// v219（用户：「复制、截图并复制、截图并长截图、截图并 OCR、截图并翻译……
    /// 这一系列的功能在这里不需要，那个复制那里就可以使用」）：
    /// 框选后动作面板已经能一步做完 复制/识别/翻译/长截图/贴图/保存，
    /// 首页菜单里再列「截图并 X」等于同一件事做两遍，还让菜单长得像设置项。
    /// 现在只留**这一层才能选到的入口**：截图、划词翻译（非截图）、录屏（动作面板没有）。
    /// v267：截图本身已自适应（悬停窗口单击截整窗 / 拖拽截范围 / 点空白截全屏），
    /// 所以「窗口截图」这一项删除，避免两个入口做同一件事。
    private var captureAction: some View {
        Menu {
            Button("截图") { runCapture { CaptureModule.capture(.area) } }
            Divider()
            Button("划词翻译") { runCapture { CaptureModule.translateSelection() } }
            Button("录屏") { runCapture { StatsBarEngine.openRecorder() } }
        } label: {
            Image(systemName: "viewfinder")
                .font(.scaledSystem(size: 14, scale: personalization.fontScale))
                .frame(width: 22, height: 22)
                // Menu 的 label 不走外层 foregroundStyle（会落到 accent 色），
                // 显式着色，与右侧 Button 图标（取色/悬浮剪贴板）保持同一灰阶
                .foregroundStyle(Color.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        // v236.1：此前用 `.fixedSize()`，borderless Menu 会按自身内边距算出
        // 比图标更大的宽度（实测左组因此涨到 ≈104pt），把「居中带」压到 132pt——
        // 比四段分段的理想宽度 148pt 还窄，SwiftUI 只能把第一个 Text 截成「…」
        // （实测截图）。这里用显式 frame 把菜单按钮的真实占位钉回 22pt，
        // 左组回到 82pt，居中带回到 156pt，四段完整放得下。
        .frame(width: 22, height: 22)
        .focusable(false)
        .foregroundStyle(.secondary)
        .tint(.secondary)      // Menu 图标默认取 accent 色（截图钮显示为粉红），统一为次级灰
        .help("截图")
        .accessibilityLabel("截图")
    }

    /// 统一「先收面板再执行」——截图/录屏类动作需要面板让位给选区覆盖层
    private func runCapture(_ action: @escaping () -> Void) {
        if isSettingsPreview { previewFeedback = "截图入口演示"; return }
        PanelController.shared.hide(completion: action)
    }

    // MARK: - 底部悬浮工具条（官方原版主页，2026-10-18 补齐）
    //
    // 官方实测（FrsetClean 主面板截图）：白色胶囊悬浮于列表底部居中，
    // 5 个图标 = 搜索 / 筛选（蓝色激活态）/ 标签 / 编辑 / 上传。
    // 接线上限说明：搜索=聚焦搜索框（既有通知）；筛选=ClipboardManager.filter
    // （9 种类型）；标签=标签管理 sheet（TagStore 既有能力）；
    // 编辑=需列表选中项；上传=需图床配置（未实现 → 置灰）。

    private var bottomToolbar: some View {
        HStack(spacing: 5) {
            // 放大镜**常驻**（2026-11-28 第三版结构）：一个视图、一个身份，不参与 if/else。
            //
            // 前两版是「收起态按钮 / 展开态装饰图标」两个互斥分支，靠 matchedGeometryEffect
            // 把两副身份缝成一个连续动作；代价是两套插值（容器 frame 一条、geometry 一条）
            // 并行赛跑，速率不完全一致就出现「放大镜比输入槽慢半拍」，而且 geometry 匹配在
            // 「被匹配双方由自定义 Layout 直接摆放」时还会生成不可见拦截层
            // （MonitorDetailView v82 记录过；本处是普通 HStack，不属于那类）。
            // 常驻之后两个问题一起消失：图标从不消失，展开时随 HStack 左缘连续移动，
            // 输入槽在它右侧插入，宽度只由外层一条 `.animation(_:value:)` 驱动。
            //
            // 展开态点击它 = 把焦点抢回输入框（用户从列表点回来时不用再找输入框）。
            toolbarIcon("magnifyingglass", help: isSearchExpanded ? "聚焦搜索" : "搜索") {
                if isSearchExpanded { bottomSearchFocused = true }
                else { isSearchExpanded = true }
            }

            if isSearchExpanded {
                // 展开态：胶囊内直接搜索剪贴板（用户需求：底部要有搜索框，而不只是图标）
                HStack(spacing: 5) {
                    TextField("搜索剪贴板", text: isSettingsPreview ? $previewSearch : $clipboard.searchText)
                        .textFieldStyle(.plain)
                        .font(.scaledSystem(size: 12, scale: personalization.fontScale))
                        // 144 + 左右各 6 的内边距 = 156 的槽宽：与旧版 168 的裸输入框相比
                        // 让出来的 12pt 给了槽内边距，胶囊展开总宽 208 与改前 207.5 持平
                        // （面板最窄 360pt 时不至于顶出面板）。
                        .frame(width: 144)
                        // 输入槽（2026-11-28）：此前裸 TextField 直接摆在胶囊里，和左右图标
                        // 视觉重量不匹配。insetFill 是「内嵌区」令牌（比 cardFill 更淡，跟随
                        // 通透度滑块），只加一层极轻填充 + 控件档圆角，不描边、不加重阴影。
                        .padding(.horizontal, Theme.Space.sm)
                        .padding(.vertical, Theme.Space.xs)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                                .fill(theme.insetFill)
                        )
                        .focused($bottomSearchFocused)
                        .onSubmit { closeBottomSearch() }
                    Button {
                        closeBottomSearch(clear: false)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.scaledSystem(size: 11, weight: .bold, scale: personalization.fontScale))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("收起搜索")
                }
                // 只做淡入淡出：`.move` 会与 HStack 的重排叠加成「先滑一下又停住」。
                // 胶囊宽度的平滑变化不靠 transition，靠外层 `.animation(_:value:)` 把
                // 「插入子视图 → 重排 → fixedSize 宽度变化」压在同一条动画事务里。
                .transition(.opacity)
            }

            Menu {
                ForEach(ClipboardFilterKind.contentCases) { kind in
                    Button {
                        if isSettingsPreview { previewFilter = kind }
                        else { ClipboardManager.shared.filter = kind }
                    } label: {
                        if (isSettingsPreview ? previewFilter : ClipboardManager.shared.filter) == kind {
                            Label(kind.label, systemImage: "checkmark")
                        } else {
                            Text(kind.label)
                        }
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.circle")
                    .font(.scaledSystem(size: 14, scale: personalization.fontScale))
                    .frame(width: 26, height: 26)
                    // v153：只有「筛选生效」时才用强调色。旧版无条件染蓝，
                    // 让用户以为一直有个筛选在起作用（状态色被当成装饰色）。
                    .foregroundStyle((isSettingsPreview ? previewFilter : ClipboardManager.shared.filter) == .all
                                     ? Color.secondary : theme.accent)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("分类筛选")
            .accessibilityLabel("分类筛选")

            // v271：收藏按钮并入统一图标组件——悬停高亮 + 弹簧按压与其它按钮一致。
            ToolbarIconButton(symbol: (isSettingsPreview ? previewFilter : ClipboardManager.shared.filter) == .favorite
                                ? "star.fill" : "star",
                              help: "查看收藏", fontScale: personalization.fontScale,
                              accent: theme.accent,
                              isActive: (isSettingsPreview ? previewFilter : ClipboardManager.shared.filter) == .favorite) {
                if isSettingsPreview { previewFilter = previewFilter == .favorite ? .all : .favorite }
                else { ClipboardManager.shared.filter = ClipboardManager.shared.filter == .favorite ? .all : .favorite }
            }

            // v271：唯一标签入口。过滤与管理合并进同一个下拉菜单（onManageTags），
            // 删除并排的第二个 tag 图标——用户分不清两个一样的标签按钮。
            ClipboardTagFilterMenu(selectedTagID: Binding(
                get: { isSettingsPreview ? nil : ClipboardManager.shared.tagFilterID },
                set: { if !isSettingsPreview { ClipboardManager.shared.tagFilterID = $0 } }
            ), onManageTags: {
                if isSettingsPreview { previewFeedback = "标签入口演示" }
                else { isShowingTagSheet = true }
            })
            // v102（2026-10-21 用户：「向上箭头功能应该是回到顶部」）：
            // 按钮此前误做成「上传」占位（只弹提示，用户感知为点击无效）。
            // 改为回到顶部：平滑滚回剪贴板列表顶端（FilterBar_ScrollToTop 语义）。
            toolbarIcon("arrow.up", help: "回到顶部") {
                if isSettingsPreview { previewSearch = ""; previewFilter = .all }
                else { NotificationCenter.default.post(name: .frsetClipboardScrollTop, object: nil) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        // 2026-11-28：内容裁到「当前」胶囊边界。展开时输入槽是在胶囊变宽的同一事务里
        // 插进来的，未裁切的那几帧里它会露到胶囊外（看起来像「闪一下」）；跟着帧走的
        // 裁切把露出的部分压住，等宽度长到位再显形。
        .clipShape(Capsule(style: .continuous))
        // v271：玻璃改用统一配方 GlassSurface（与主面板/悬浮剪贴板同一套：）
        // 通透度底衬 + 磨砂霜感，四个玻璃滑块直接生效）。面板窗口本身已有
        // 毛玻璃 → includesBlur=false 不叠第二层。
        //
        // 2026-11-23：这层底衬与页面级 GlassSurface 完全同配方 —— 同一窗口里
        // 「着色 + 磨砂」被铺了两遍（附审计 A-1）。工具条是浮在内容上的小胶囊，
        // 霜感（整面漫反射）在这里既看不见又多一次合成：改为只留一层通透度底衬
        // （两个滑块仍生效），描边与阴影照旧，形状与描边统一成 Capsule。
        .background(
            Group {
                if LiquidGlass.reduceTransparency {
                    Theme.windowSurface.opacity(1)
                } else {
                    Theme.windowSurface
                }
            }
            .clipShape(Capsule(style: .continuous))
            // 2026-11-23：阴影字面量 0.18/12/y4 → Theme.Shadow.floating（取值不变）
            .shadow(color: .black.opacity(Theme.Shadow.floating.opacity),
                    radius: Theme.Shadow.floating.radius,
                    x: 0, y: Theme.Shadow.floating.y)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Theme.cardStroke, lineWidth: Theme.Stroke.hairline)
                .allowsHitTesting(false)
        )
        .fixedSize()
        // 2026-11-28：展开/收起动画的锚点。
        //
        // 为什么用 `.animation(_:value:)` 而不只靠 withAnimation：`isSearchExpanded` 落在
        // `@Stored`（底层是 @StateObject + @Published，见 Core/Runtime/StateCompat.swift），
        // withAnimation 的事务不保证跟着 objectWillChange 一路传到这次内容更新；
        // 以状态值做锚点可以确保「插入输入槽 → HStack 重排 → fixedSize 宽度插值」
        // 一定在同一段动画里，胶囊不会先跳宽再补动画。
        //
        // 曲线按**目标态**取（body 此时已按新值求值）：展开 0.28/0.86，收起 0.24/0.90。
        // 「减弱动态效果」开时传 nil → 瞬切（不做「为动而动」的动画）。
        .animation(reduceMotion ? nil : bottomSearchCurve, value: isSearchExpanded)
        // 等本轮展开稳定再聚焦；收起或离开工具条时取消旧任务。
        .task(id: isSearchExpanded) {
            guard isSearchExpanded else { return }
            if !reduceMotion {
                do { try await Task.sleep(nanoseconds: 220_000_000) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            bottomSearchFocused = true
        }
    }

    private func closeBottomSearch(clear: Bool = true) {
        bottomSearchFocused = false
        if clear {
            if isSettingsPreview { previewSearch = "" }
            else { clipboard.searchText = "" }
        }
        // 只改状态，动画由 bottomToolbar 的
        // `.animation(_:value:)` 一条链承担（展开/收起两条曲线都在那里按目标态取）。
        isSearchExpanded = false
    }

    /// 展开曲线：沿用 `Theme.Motion.spring`（response 0.28 / dampingFraction 0.86），
    /// 与工具条其它弹簧同一口气。
    ///
    /// 这里**显式**给动画，不走 `PanelMotion.animation(_:)`：那条闸门
    /// （Core/Motion/PanelMotion.swift，默认 `contentAnimationsDisabled == true`）
    /// 是为了让面板开合的 GenieWarp 神灯独占过渡——神灯预渲染的末帧与交接真窗帧不一致，
    /// 内容侧再叠 SwiftUI 动效就会「打架」。而搜索展开是**用户主动点击、且发生在面板
    /// 已经稳定显示之后**，与神灯不在同一时段，因此局部放行是安全的；
    /// 不动 `contentAnimationsDisabled` 默认值，否则会把全量内容动效一起抬闸。
    private var bottomSearchExpandCurve: Animation { Theme.Motion.spring }

    /// 收起曲线：比展开略快、略稳（0.24 / 0.90）。
    /// 收起时胶囊在缩小，沿用 0.86 的阻尼会在行程末端回弹一下（「缩回去又弹出来」）。
    private var bottomSearchCollapseCurve: Animation {
        .spring(response: 0.24, dampingFraction: 0.9)
    }

    /// 给 `.animation(_:value:)` 用：以**目标态**选曲线（展开用 spring、收起用 0.24/0.90）
    private var bottomSearchCurve: Animation {
        isSearchExpanded ? bottomSearchExpandCurve : bottomSearchCollapseCurve
    }

    private func toolbarIcon(_ symbol: String, help: String,
                             action: @escaping () -> Void) -> some View {
        ToolbarIconButton(symbol: symbol, help: help,
                          fontScale: personalization.fontScale,
                          accent: theme.accent, action: action)
    }


    private func captureButton(_ symbol: String, title: String, mode: CaptureMode) -> some View {
        Button {
            if isSettingsPreview { previewFeedback = "\(title)入口演示"; return }
            onDismiss()
            CaptureModule.capture(mode)
        } label: {
            Image(systemName: symbol)
                .font(.scaledSystem(size: 14, scale: personalization.fontScale))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(SpringyIconButtonStyle())
        .focusable(false)
        .foregroundStyle(.secondary)
        .help(title)
        .accessibilityLabel(title)
    }

    // MARK: - 内容区（各页常驻：滚动位置/动画状态互不干扰）
    // v60：性能监测页删除（只留独立窗口一套实现，⌥P / ⌥M / 状态栏部件点击直达）

    @ViewBuilder private var content: some View {
        // v136（用户：「毛玻璃效果和之前不一样 + 滑动明显卡顿」诊断结论）：
        // 三/四页常驻 ZStack + opacity(0) 的旧结构，每帧都要合成全部页面图层
        //（v130 增第四页「投屏」后叠到 4 层），且任何面板状态变化（剪贴板每秒
        //  更新等）都会重算隐藏页的 body——滚动掉帧与玻璃观感发闷的共同来源。
        // 改为**按页实例化**：隐藏页完全不进入视图树（零合成、零 body 求值）。
        // 页面数据在单例 Store，切换丢的只是滚动位置，可接受。
        ZStack(alignment: .top) {
            if enabledPages.isEmpty {
                // v177：四个页面全关 —— 一个内容视图都不创建（不占内存），只留提示
                VStack(spacing: 8) {
                    Image(systemName: "rectangle.dashed")
                        .font(.scaledSystem(size: 22, scale: personalization.fontScale))
                        .foregroundStyle(.tertiary)
                    Text("未启用任何页面")
                        .font(.scaledSystem(size: 12, weight: .medium, scale: personalization.fontScale))
                        .foregroundStyle(.secondary)
                    Text("到「设置 → 个性化 → 主面板页面」里开启")
                        .font(.scaledSystem(size: 11, scale: personalization.fontScale))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear { Log.info("Panel", "四个页面全部关闭：未创建任何页面视图") }
            } else if activePage == .home {
                homePage
                    .environment(\.settingsPreviewClipboardFilter, previewFilter)
                    .environment(\.settingsPreviewClipboardQuery, previewSearch)
                    .transition(PanelMotion.transition(.opacity))
            } else if activePage == .performance {
                // 第二页：性能监测——与独立窗**同一个容器**（MonitorPerformanceContent：
                // 同一选中态、同一内外边距、同一滚动策略）。v82（2026-10-19）：外层
                // ScrollView 移除——双层嵌套曾导致模块切换按钮点击被吞。
                MonitorPerformanceContent().transition(PanelMotion.transition(.opacity))
            } else if activePage == .transfer {
                // 第三页：文件中转（隔空投送 / 扫码直传 / ADB 文件互传 / 本地暂存）
                TransferDockView().transition(PanelMotion.transition(.opacity))
            } else {
                // 第四页：投屏（v114 从文件中转拆出；v136 起不再常驻合成）
                CastView(isVisible: presentation.visible && (isSettingsPreview || PanelController.shared.intendedVisible))
                    .transition(PanelMotion.transition(.opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // v243：调神灯手感期间先停掉首挂载淡入（见 PanelMotion：会和漏斗抢同一段过渡）
        .animation(PanelMotion.animation(Theme.Motion.fast), value: page)
    }

    // MARK: - 主页：搜索区段 → 日历 → 剪贴板

    private var homePage: some View {
        VStack(spacing: 0) {
            // 搜索区段由 Toolbox 模块注入（id "search"）：原版同款——
            // 输入关键词 → 搜索引擎栏（点击/回车打开网页搜索）；输入 / → 工具列表；
            // 剪贴板列表与日历**不被过滤**（对齐原版 2026-10-18 实测行为）
            searchSection
                .padding(.horizontal, 14)
                .padding(.top, 2)

            // v74（用户需求 2026-10-19）：网盘链接条——搜索框正下方。
            // 剪贴板最近条目命中网盘分享链接时显示（无链接时不占位）。
            CloudLinkBar()
                .padding(.horizontal, 14)
                .padding(.top, 8)

            Color.clear.frame(height: 12)
            calendarCard
            clipboardSection
                .padding(.top, 12)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // v74（用户澄清）：复制网盘链接 → 链接条自动弹出，日历与下方列表**平滑下移**；
        // 链接消失（关闭/换新）同样回弹。key 变化驱动整个首页纵向布局动画。
        // v243：神灯调手感期闸掉——开面板后剪贴板条目恰好加载完，这段挤压会改内容、
        // 让预渲染帧与真窗对不上（交接跳一下）。
        .animation(PanelMotion.animation(Theme.Motion.springSoft),
                   value: CloudLinkBar.detectionKey(items: homeClipboardItems))
    }

    /// 搜索区段（Toolbox 模块经 PanelSectionRegistry 注入）
    @ViewBuilder private var searchSection: some View {
        if let descriptor = PanelSectionRegistry.all.first(where: { $0.id == "search" }) {
            descriptor.build()
        }
    }

    /// 首页分区统一横向内边距（v91：日历卡与剪贴板行卡必须同宽同缘）
    private let homeSectionInset: CGFloat = 8

    /// 日历卡（由 Toolbox 模块经 PanelSectionRegistry 注入；无区段标题，原版是一张独立卡片）
    @ViewBuilder private var calendarCard: some View {
        // v260：「常规 → 功能 → 日历」勾掉后首页不再渲染日历卡（此前该键零读取方）
        if featureCalendar,
           let descriptor = PanelSectionRegistry.all.first(where: { $0.id == "calendar" }) {
            descriptor.build()
                .padding(.horizontal, homeSectionInset)
        }
    }

    /// 剪贴板列表（由 Clipboard 模块注入；原版直接是行列表，无标题/搜索/筛选）
    @ViewBuilder private var clipboardSection: some View {
        if let descriptor = PanelSectionRegistry.all.first(where: { $0.id == "clipboard" }) {
            descriptor.build()
                .padding(.horizontal, homeSectionInset)
        }
    }
}

