import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 主面板区段（05 号规格 1.3：ClipboardSectionView）

/// 剪贴板区段：搜索框 + 过滤栏 + 行列表。
/// 数据来源直接观察 `ClipboardManager`（ObservableObject），避免中间 store 带来的双重真相。
public struct ClipboardSectionView: View {
    @Environment(\.isSettingsPreview) private var isSettingsPreview
    @Environment(\.settingsPreviewClipboardItems) private var previewItems
    @Environment(\.settingsPreviewPersonalization) private var previewPersonalization
    @Environment(\.settingsPreviewIsMidnight) private var previewIsMidnight
    @Environment(\.settingsPreviewClipboardSelection) private var previewSelection
    @Environment(\.settingsPreviewClipboardFilter) private var previewFilter
    @Environment(\.settingsPreviewClipboardQuery) private var previewQuery
    @Stored private var previewSelectedID: String? = "appearance-note"
    @ObservedObject private var appearanceState = AppearanceState.shared
    @ObservedObject private var personalization: Personalization

    @ObservedObject private var manager = ClipboardManager.shared
    @ObservedObject private var tutorial = QuickTutorialController.shared
    /// 面板当前页（主页/性能监测/中转站）——非主页时要禁用列表的 hover 追踪
    /// （2026-10-18 幽灵预览修复：三页 ZStack 常驻，透明主页的 NSTrackingArea
    ///  仍在接收 mouseMoved，会在性能页/中转站页上误弹预览）
    @ObservedObject private var pagePresenter = MonitorCenterPresenter.shared

    // 注意：裸 swiftc 自检无 SwiftUIMacros 插件，@State 不可用（CONTRACT §7.4）→ 用 @Stored
    @Stored private var scrollProxy = ClipboardTableScrollProxy()

    private var isPageActive: Bool { pagePresenter.activePage == .home }

    public init(personalization: Personalization = .shared) {
        self.personalization = personalization
    }

    private var effectivePersonalization: Personalization { previewPersonalization ?? personalization }
    private var displayedPreviewItems: [ClipboardItem] {
        previewItems.filter { previewFilter.matches($0) && (previewQuery.isEmpty ||
            ($0.content ?? $0.displayTitle).localizedCaseInsensitiveContains(previewQuery)) }
    }
    private func selectPreview(_ item: ClipboardItem) {
        previewSelectedID = item.id
        previewSelection?.wrappedValue = item.id
    }

    private var appearance: ThemeAppearance {
        ThemeAppearance(personalization: effectivePersonalization,
                        isMidnight: previewIsMidnight ?? appearanceState.isMidnight)
    }

    public var body: some View {
        // 原版主页的剪贴板**没有**区段标题、搜索框和过滤栏——就是一条条的行；
        // 搜索走面板顶部搜索框（Toolbox 的 SearchSectionView），标签过滤/浮动窗/刷新收进右键菜单与状态栏菜单。
        VStack(spacing: 0) {
            if !isSettingsPreview, tutorial.selected == .clipboard,
               tutorial.currentStatus == .inProgress {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("剪贴板教程 · 第 \(tutorial.displayStep) 步 / 3")
                            .font(.system(size: 11, weight: .semibold))
                        Text(tutorial.message).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("教程") { WelcomeWindowController.shared.show() }
                        .font(.system(size: 10.5)).buttonStyle(.plain).foregroundStyle(Theme.accent)
                }
                .padding(8).background(Theme.accent.opacity(0.07))
            }
            if !isSettingsPreview, manager.isRecordingPaused {
                HStack(spacing: 8) {
                    Image(systemName: "pause.fill")
                    Text(manager.pauseStatus).font(.system(size: 12))
                    Spacer()
                    Button("恢复") { manager.resumeRecording() }.buttonStyle(.borderless)
                }.padding(8).background(appearance.accent.opacity(0.08)).transition(.opacity)
            }
            list
        }
        .animation(.easeOut(duration: 0.14), value: manager.isRecordingPaused)
        .frame(maxHeight: .infinity, alignment: .top)
        .tint(appearance.accent)
        .onAppear {
            if isSettingsPreview { return }
            // 面板复用：清理预览协调器的抑制/未决 WorkItem（specs/12 prepareForPanelAppear）
            // 经 ServiceLocator.panelPreview 协议调用，不引用 Panel 具体类型（CONTRACT §1.3）
            ServiceLocator.panelPreview?.prepareForPanelAppear()
            manager.reload(reset: true)
        }
    }

    // MARK: 列表（specs/14 §4：NSTableView 宿主，行交互族在 ClipboardTableHostView）

    private var list: some View {
        Group {
            if isSettingsPreview {
                ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(displayedPreviewItems) { item in
                        ClipboardRow(item: item, isHighlighted: item.id == (previewSelection?.wrappedValue ?? previewSelectedID),
                                     onCopy: { selectPreview(item) },
                                     personalization: effectivePersonalization)
                            .frame(height: appearance.statsRowHeight)
                            .contentShape(Rectangle())
                            .onTapGesture { selectPreview(item) }
                            .onHover { if $0 && effectivePersonalization.hoverPreviewEnabled { selectPreview(item) } }
                            .focusable()
                            .accessibilityLabel(item.displayTitle)
                    }
                }
                }
                .onMoveCommand { direction in
                    let items = displayedPreviewItems
                    guard !items.isEmpty else { return }
                    let index = items.firstIndex { $0.id == (previewSelection?.wrappedValue ?? previewSelectedID) } ?? 0
                    let delta = direction == .up || direction == .left ? -1 : 1
                    selectPreview(items[min(items.count - 1, max(0, index + delta))])
                }
            } else if manager.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "clipboard")
                        .font(.scaledSystem(size: 22, scale: appearance.fontScale))
                        .foregroundStyle(.secondary)
                    Text(manager.searchText.isEmpty ? "还没有剪贴板记录" : "没有匹配的结果")
                        .font(.scaledSystem(size: 12, scale: appearance.fontScale))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 96)
            } else {
                ClipboardTableHostView(manager: manager,
                                       scrollProxy: scrollProxy,
                                       isActive: isPageActive,
                                       onCopy: { manager.copy($0) },
                                       personalization: effectivePersonalization)
                    // v91（2026-10-20 用户：「日历与剪贴板没有统一宽度」）：
                    // 此前只锁高度，NSScrollView 的固有宽度参与布局 → 表格比
                    // 日历卡（maxWidth: .infinity）窄约 6pt。锁满宽后行卡与日历卡同宽。
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

}

// MARK: - 过滤栏（05 号规格 1.3 + specs/14 §3.6：九类型项 + 回顶按钮）

// MARK: - 标签过滤入口（05 号规格 B6：按标签过滤）

/// 头部标签下拉：选中某个标签后，列表只显示该标签下的条目；再选一次取消。
public struct ClipboardTagFilterMenu: View {

    @ObservedObject private var tagStore = TagStore.shared
    @Binding public var selectedTagID: String?
    /// v271：唯一标签入口——过滤与管理合并进同一个下拉菜单。
    /// 旧版工具条上并排两个几乎一样的 tag 图标（下拉过滤 + 管理按钮），
    /// 用户分不清（原话：「有两个总标签……只能有一种唯一的一套标签图标」）。
    public var onManageTags: (() -> Void)? = nil

    public init(selectedTagID: Binding<String?>, onManageTags: (() -> Void)? = nil) {
        self._selectedTagID = selectedTagID
        self.onManageTags = onManageTags
    }

    public var body: some View {
        Menu {
            Button("全部标签") { selectedTagID = nil }
            if !tagStore.tags.isEmpty { Divider() }
            ForEach(tagStore.tags) { tag in
                Button {
                    selectedTagID = (selectedTagID == tag.id) ? nil : tag.id
                } label: {
                    Label(tag.name, systemImage: selectedTagID == tag.id ? "checkmark" : "tag")
                }
            }
            if tagStore.tags.isEmpty { Text("暂无标签") }
            if let onManageTags {
                Divider()
                Button { onManageTags() } label: {
                    Label("管理标签…", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            Image(systemName: selectedTagID == nil ? "tag" : "tag.fill")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("标签：按标签过滤 · 管理标签")
    }
}

// MARK: - 行

/// 菜单动作描述（05 号规格 1.3：ClipboardMenuActionItem）
public struct ClipboardMenuActionItem: Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let isEnabled: Bool
    public let action: () -> Void

    public init(id: String = UUID().uuidString, title: String, systemImage: String,
                isEnabled: Bool = true, action: @escaping () -> Void) {
        self.id = id; self.title = title; self.systemImage = systemImage
        self.isEnabled = isEnabled; self.action = action
    }
}

/// 剪贴板条目 → 可投递文件（v112 空投联动；两个菜单实现共用）
/// 图片 → 图片文件；文件 → 全部原文件；文本/富文本/URL → 文本文件。任一文件不存在则不投递。
extension ClipboardItem {
    /// v260（滚动掉帧修复）：**不碰磁盘**的候选路径。
    ///
    /// 原来 `airDropFileURL` 每行、每次 body 求值都要 `FileManager.fileExists`
    /// 打一次磁盘（最多两次 stat）。右键菜单内容是随行 body 一起展开的，
    /// 滚动时每帧几十行 × 同步 stat —— 这是悬浮剪贴板滚动掉帧的主因。
    /// 这里只按路径拼 URL（纯字符串），存在性交由点击时再判断。
    public var airDropFileURLCandidates: [URL] {
        switch type {
        case .image:
            if let p = imagePath, !p.isEmpty { return [ClipboardFileStore.url(forRelativePath: p)] }
            return []
        case .file:
            return (content ?? "").split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
        case .text, .richtext, .url:
            if let p = textPath, !p.isEmpty { return [ClipboardFileStore.url(forRelativePath: p)] }
            return []
        }
    }

    /// 真正投递用：确认文件还在磁盘上（低频路径，允许 stat）
    public var airDropFileURLs: [URL] {
        let urls = airDropFileURLCandidates
        return urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? urls : []
    }
}

/// 右键菜单内容（复制/编辑/标签/预览/AI摘要/删除）
public struct ClipboardRowMenuContent: View {

    @ObservedObject private var tagStore = TagStore.shared
    @ObservedObject private var favoritesStore = FavoritesStore.shared
    public let item: ClipboardItem
    private let managementSource: String
    private let onPreview: (() -> Void)?
    private let onPaste: (() -> Void)?
    @Stored private var newTagName = ""

    public init(item: ClipboardItem, managementSource: String = "panel",
                onPreview: (() -> Void)? = nil, onPaste: (() -> Void)? = nil) {
        self.item = item
        self.managementSource = managementSource
        self.onPreview = onPreview
        self.onPaste = onPaste
    }

    public var body: some View {
        actionsView
        Divider()
        Menu("标签") {
            ForEach(tagStore.tags) { tag in
                Button {
                    tagStore.toggle(tagID: tag.id, dedupeKey: item.dedupeKey)
                } label: {
                    Label(tag.name, systemImage: item.tagIDs.contains(tag.id) ? "checkmark" : "tag")
                }
            }
            if tagStore.tags.isEmpty { Text("暂无标签") }
            Divider()
            Button("管理标签…") {
                NotificationCenter.default.post(name: TagStore.manageRequestedNotification, object: managementSource)
            }
            TextField("新建标签…", text: $newTagName, onCommit: {
                guard let created = tagStore.create(name: newTagName) else { newTagName = ""; return }
                tagStore.assign(tagID: created.id, toDedupeKey: item.dedupeKey)
                newTagName = ""
            })
        }
    }

    private var actionsView: some View {
        ForEach(actions) { action in
            if action.id == "favorite" {
                favoriteLevelMenu
            } else {
                Button(action: action.action) {
                    Label(action.title, systemImage: action.systemImage)
                }
                .disabled(!action.isEnabled)
            }
        }
    }

    /// v286 分级收藏子菜单：⭐普通收藏 / ⭐⭐重要收藏 / ⭐⭐⭐置顶收藏 / 取消收藏。
    /// 当前等级打勾（FavoritesStore 发布 levels 变化后自动刷新）；直接写
    /// FavoritesStore.setClipboard（事务内双写 is_favorite 兼容字段）。
    private var favoriteLevelMenu: some View {
        let current = favoritesStore.level(.clipboard, id: item.dedupeKey)
        return Menu {
            favoriteLevelRow(.normal, title: "⭐ \(FavoriteLevel.normal.title)", current: current)
            favoriteLevelRow(.important, title: "⭐⭐ \(FavoriteLevel.important.title)", current: current)
            favoriteLevelRow(.pinned, title: "⭐⭐⭐ \(FavoriteLevel.pinned.title)", current: current)
            Divider()
            favoriteLevelRow(.none, title: "取消收藏", current: current)
        } label: {
            Label(current == .none ? "收藏" : current.title, systemImage: current.symbolName)
        }
    }

    private func favoriteLevelRow(_ level: FavoriteLevel, title: String, current: FavoriteLevel) -> some View {
        Button {
            FavoritesStore.shared.setClipboard(dedupeKey: item.dedupeKey, level: level)
        } label: {
            Label(title, systemImage: current == level ? "checkmark" : (level == .none ? "star.slash" : level.symbolName))
        }
    }

    /// 菜单项集合：AI 摘要在无 LLM 服务时被禁用
    private var actions: [ClipboardMenuActionItem] {
        let manager = ClipboardManager.shared
        let canSummarize = ClipboardSummaryExecutionCoordinator.shared.isAvailable
        let existing = [
            ClipboardMenuActionItem(id: "copy", title: "复制", systemImage: "doc.on.doc") { manager.copy(item) },
            ClipboardMenuActionItem(id: "paste", title: "粘贴", systemImage: "return.left") {
                if let onPaste { onPaste() } else { manager.copy(item, autoPaste: true) }
            },
            ClipboardMenuActionItem(id: "preview", title: "预览", systemImage: "eye") {
                if let onPreview { onPreview() }
                else {
                    _ = ServiceLocator.panelPreview?.presentPreview(for: item, anchorRectInWindow: nil,
                                                                     anchorView: nil, isFloatingSource: false)
                }
            },
            // v112 空投联动：条目文件 → 系统空投面板（经通知走 App 层接线）
            // v260：构造菜单时不再 stat 磁盘（airDropFileURLCandidates 只拼路径），
            // 真正投递前才确认文件还在——滚动时每行少两次同步 IO。
            ClipboardMenuActionItem(id: "airDrop", title: "隔空投送", systemImage: "dot.radiowaves.left.and.right",
                                    isEnabled: !item.airDropFileURLCandidates.isEmpty) {
                let urls = item.airDropFileURLs
                guard !urls.isEmpty else {
                    Toast.show("文件已不在原位置，无法隔空投送", icon: "exclamationmark.triangle")
                    return
                }
                NotificationCenter.default.post(name: .frsetAirDropFiles, object: nil,
                                                userInfo: ["urls": urls])
            },
            ClipboardMenuActionItem(id: "edit", title: "编辑", systemImage: "pencil") {
                ClipboardItemEditWindowRecord.open(for: item)
            },
            ClipboardMenuActionItem(id: "rename", title: "重命名", systemImage: "character.cursor.ibeam") {
                ClipboardItemEditWindowRecord.open(for: item)
            },
            ClipboardMenuActionItem(id: "favorite", title: item.isFavorite ? "取消收藏" : "收藏",
                                    systemImage: item.isFavorite ? "star.fill" : "star") {
                manager.toggleFavorite(item)
            },
            ClipboardMenuActionItem(id: "saved", title: item.isNote ? "取消已存" : "标记为已存",
                                    systemImage: item.isNote ? "bookmark.fill" : "bookmark") {
                manager.setNote(item, isNote: !item.isNote)
            },
            ClipboardMenuActionItem(id: "summary", title: "AI 摘要", systemImage: "sparkles",
                                    isEnabled: canSummarize) {
                Task { _ = try? await ClipboardSummaryExecutionCoordinator.shared.summarizeAndWriteBack(item) }
            },
            ClipboardMenuActionItem(id: "delete", title: "删除", systemImage: "trash") { manager.delete(item) }
        ]
        return Array(existing.prefix(3)) + ClipboardContentActions.items(for: item) + Array(existing.dropFirst(3))
    }
}

public struct ClipboardFavoriteButton: View {
    @Environment(\.isSettingsPreview) private var isSettingsPreview
    let item: ClipboardItem

    public init(item: ClipboardItem) { self.item = item }

    public var body: some View {
        Button {
            if !isSettingsPreview { ClipboardManager.shared.toggleFavorite(item) }
        } label: {
            Image(systemName: item.isFavorite ? "star.fill" : "star")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(item.isFavorite ? Theme.accent : Color.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.isFavorite ? "取消收藏" : "收藏")
        .accessibilityLabel(item.isFavorite ? "取消收藏" : "收藏")
    }
}

public struct ClipboardTagBadges: View {
    @ObservedObject private var tagStore = TagStore.shared
    let item: ClipboardItem

    public init(item: ClipboardItem) { self.item = item }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(tagStore.tags.filter { item.tagIDs.contains($0.id) }.prefix(3)) { tag in
                HStack(spacing: 3) {
                    Circle().fill(Color(hex: tag.colorHex) ?? .gray).frame(width: 5, height: 5)
                    Text(tag.name).lineLimit(1)
                }
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 行视图

/// 主列表行（NSTableView 宿主渲染）。点击分派不在这里：
/// 单击/双击/右键由 RowHostingView 处理（specs/14 §3.2/§3.7）；
/// hover 高亮由 ClipboardTableView 的跟踪回调驱动（抑制语义见 ClipboardRowHoverSuppressionController）。
public struct ClipboardRow: View {

    /// v66 个性化（徽章显隐/缩略图档位变更 → 行即时刷新）
    @ObservedObject private var personalization: Personalization
    @ObservedObject private var appearanceState = AppearanceState.shared
    @Environment(\.settingsPreviewIsMidnight) private var previewIsMidnight
    @Environment(\.isSettingsPreview) private var isSettingsPreview

    public let item: ClipboardItem
    /// 是否处于 hover 高亮态（由表格宿主设置）
    public let isHighlighted: Bool
    public let onCopy: () -> Void

    @ObservedObject private var tagStore = TagStore.shared

    public init(item: ClipboardItem,
                isHighlighted: Bool,
                onCopy: @escaping () -> Void,
                personalization: Personalization = .shared) {
        self.item = item
        self.isHighlighted = isHighlighted
        self.onCopy = onCopy
        self.personalization = personalization
    }

    private var appearance: ThemeAppearance {
        ThemeAppearance(personalization: personalization,
                        isMidnight: previewIsMidnight ?? appearanceState.isMidnight)
    }

    public var body: some View {
        // 原版行式（400 宽面板实测）：50pt 缩略图 + 单行标题 + 「时间 · 详情」，
        // hover 时右侧出现 ↓（复制）/ ↵（复制并粘贴）两个图标；行底为浅色圆角卡。
        // 2026-10-18 补齐官方「来源应用徽章」：缩略图右下角小图标（bundleId → icon）。
        // v66：徽章显隐走「个性化」（默认开）；缩略图边长走密度/覆盖档位。
        HStack(spacing: 12) {
            ClipboardThumbnailView(item: item, size: appearance.thumbSize, corner: 8,
                                   personalization: personalization)
                .overlay(alignment: .bottomTrailing) {
                    if personalization.showSourceBadge, let badge = sourceAppBadge {
                        Image(nsImage: badge)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 16, height: 16)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.micro, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.micro, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                            .offset(x: 3, y: 3)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayTitle)
                    .font(.scaledSystem(size: 13, scale: appearance.fontScale))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 6) {
                    Text(item.isNote ? "已存 · \(subline)" : subline)
                        .font(.scaledSystem(size: 11, scale: appearance.fontScale))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    ClipboardTagBadges(item: item)
                }
            }
            Spacer(minLength: 6)
            if !isSettingsPreview { ClipboardFavoriteButton(item: item) }
            if isHighlighted {
                HStack(spacing: 10) {
                    let related = ClipboardContentActions.quickActions(for: item)
                    if related.isEmpty {
                        iconButton("arrow.down", help: "复制") { onCopy() }
                        iconButton("return.left", help: "复制并粘贴") {
                            if isSettingsPreview { onCopy() }
                            else { ClipboardManager.shared.copy(item, autoPaste: true) }
                        }
                    } else {
                        ForEach(related) { action in
                            iconButton(action.systemImage, help: action.title) {
                                if isSettingsPreview { onCopy() }
                                else { action.action() }
                            }
                        }
                        if related.count == 1 { iconButton("arrow.down", help: "复制") { onCopy() } }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: appearance.statsRowHeight, alignment: .leading)
        .tint(appearance.accent)
        // v156（用户：「这些色彩需要回退，当前版本非常鲜艳…中间没有什么间距，
        // 蓝色框会直接填满」）：
        // v153 把行做成「整行铺强调色 + 无行距」，hover 时就是一条贴边的蓝砖。
        // 现在拆成两级、都内缩：
        //   · hover（这里）——中性色、内缩 6pt、G2 圆角，只做「指针在这行」的提示；
        //   · 选中（AppKit 的 ClipboardRowChromeView 绘制）——同样内缩，低透明度强调色。
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(isHighlighted ? Theme.rowHoverFill : Color.clear)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
        }
        // 分隔线内缩到文字左缘（跟随缩略图），两端留白——满宽横线会让行看起来像表格而不是列表
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(appearance.cardStroke)
                .frame(height: 0.5)
                .padding(.leading, 14)
                .padding(.trailing, 10)
        }
        // v129（内存）：移除 v112「宽度实证」的 GeometryReader 埋点——每行一个
        // GeometryReader + onAppear/onChange 各打一条 Log（字符串格式化 + 落盘），
        // 列表滚动/布局抖动时是每行每帧的分配churn（non-object 小块 + CFString），
        // 实证完成后属纯调试残留。
    }

    /// 来源应用图标（官方行式：缩略图右下角徽章；sourceApp 优先 bundleId）
    private var sourceAppBadge: NSImage? {
        guard let name = item.sourceApp, !name.isEmpty else { return nil }
        return ClipboardAppIconCache.icon(forAppName: name)
    }

    /// 副行：「3分钟前 · 341 个字符」/「1分钟前 · 291×465 px」/「1分钟前 · rgb(24,24,24) · /picker」
    private var subline: String {
        var parts: [String] = [item.timestamp.relativeText]
        if let detail = detailText, !detail.isEmpty { parts.append(detail) }
        return parts.joined(separator: " · ")
    }

    private var detailText: String? {
        switch item.type {
        case .text, .richtext:
            // 原版副行第二段：字符数（"341 个字符"）；取色/工具条目显示来源标记
            if let input = item.sourceInput, !input.isEmpty {
                let keyword = item.sourceToolKeyword.map { " · /\($0)" } ?? ""
                return input + keyword
            }
            let count = item.fullTextCharCount ?? item.content?.count ?? 0
            return count > 0 ? "\(count) 个字符" : nil
        case .image:
            return imagePixelSize() ?? "图片"
        case .url:
            if let host = item.content.flatMap({ URL(string: $0)?.host }) { return host }
            return "链接"
        case .file:
            guard let first = item.content?.split(separator: "\n").first.map(String.init) else { return nil }
            let path = first.trimmingCharacters(in: .whitespacesAndNewlines)
            if let size = imagePixelSize(at: path) { return size }
            return (path as NSString).lastPathComponent
        }
    }

    private func imagePixelSize() -> String? {
        guard let path = item.imagePath else { return nil }
        let url = ClipboardFileStore.url(forRelativePath: path)
        return Self.imageSizeText(at: url.path)
    }

    private func imagePixelSize(at path: String) -> String? {
        Self.imageSizeText(at: path)
    }

    // v126（性能审计 F0685）：图片像素尺寸文本缓存。
    // 行 body 每次求值都 CGImageSourceCreateWithURL 读盘取元数据（滑动时每帧×每行），
    // 而图片落盘后尺寸不变——按路径缓存，滚动热路径零 IO。
    // v128（内存优化）：原缓存无界，按路径无限增长。加 countLimit=512
    // （字符串条目小，可多留；文本类无需 totalCostLimit）。
    private static let sizeTextCache: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.countLimit = 512
        return c
    }()

    private static func imageSizeText(at path: String) -> String? {
        // 2026-11-26 修复（low）：空串作为「负结果」占位缓存（NSCache 不能存 nil）。
        // 原来失败结果不缓存，.file 行（首行路径）每次 body 求值都会 CGImageSourceCreateWithURL
        // 一次——zip/文本等非图片必然失败，等于每帧每行一次开文件 + 头解析。
        if let hit = sizeTextCache.object(forKey: path as NSString) {
            return hit.length > 0 ? (hit as String) : nil
        }
        // v128（内存优化）：包 autoreleasepool——滚动热路径每行 body 求值都可能
        // CGImageSource 读盘取元数据（产生 CFString/NSDictionary 桥接对象），
        // 列表重绘是成批触发，不显式 drain 会堆积
        return autoreleasepool {
            // 2026-11-26 修复（low）：先用扩展名挡掉明显非图片的文件（zip / 文本 / 视频…），
            // 连打开文件都不做；无扩展名的路径仍走下面的 ImageIO 探测。
            let ext = (path as NSString).pathExtension
            if !ext.isEmpty, UTType(filenameExtension: ext)?.conforms(to: .image) != true {
                sizeTextCache.setObject("" as NSString, forKey: path as NSString)
                return nil
            }
            // v101 性能审计：原实现 NSImage(contentsOfFile:) 整图解码只为取像素宽高——
            // 图片行每次 body 求值都同步解码整图（滑动掉帧源）。改 ImageIO 只读元数据。
            guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
                sizeTextCache.setObject("" as NSString, forKey: path as NSString)
                return nil
            }
            let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
            let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
            guard width > 0, height > 0 else {
                sizeTextCache.setObject("" as NSString, forKey: path as NSString)
                return nil
            }
            let text = "\(width)×\(height) px"
            sizeTextCache.setObject(text as NSString, forKey: path as NSString)
            return text
        }
    }

    private func iconButton(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.scaledSystem(size: 12, scale: appearance.fontScale))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// 行快捷动作与两种原有菜单共用；只有执行复制才写剪贴板。
struct ClipboardRecordingMenu: View {
    @ObservedObject private var manager = ClipboardManager.shared
    var body: some View {
        Menu {
            if manager.isRecordingPaused {
                Text(manager.pauseStatus)
                Button("立即恢复") { manager.resumeRecording() }
                Divider()
            }
            ForEach([5, 15, 30], id: \.self) { minutes in
                Button("暂停 \(minutes) 分钟") { manager.pauseRecording(minutes: minutes) }
            }
            Button("暂停至手动恢复") { manager.pauseRecording(minutes: nil) }
        } label: {
            Label(manager.isRecordingPaused ? manager.pauseStatus : "暂停记录剪贴板", systemImage: "pause.fill")
        }
    }
}

enum ClipboardContentActions {
    static func quickActions(for item: ClipboardItem) -> [ClipboardMenuActionItem] {
        let text = (item.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") || text.hasPrefix("[") { return [tool(item, id: "json", title: "格式化 JSON", icon: "curlybraces")] }
        if item.type == .url {
            var result = [tool(item, id: "qrcode", title: "生成二维码", icon: "qrcode")]
            if ClipboardTextTransforms.cleanLink(text).removed > 0 { result.append(cleanLink(item)) }
            return result
        }
        if item.type == .richtext { return [plainText(item)] }
        return []
    }

    static func items(for item: ClipboardItem) -> [ClipboardMenuActionItem] {
        if item.type == .image {
            return [ClipboardMenuActionItem(id: "copyImageFile", title: "复制为文件", systemImage: "doc") {
                if let reason = ClipboardManager.shared.copyImageFile(item) { Toast.show(reason, icon: "exclamationmark.triangle", isWarning: true) }
            }]
        }
        guard item.type != .file else { return [] }
        var actions = [tool(item, id: "json", title: "格式化 JSON", icon: "curlybraces"),
                       tool(item, id: "qrcode", title: "生成二维码", icon: "qrcode"),
                       plainText(item), tool(item, id: "deduplicate", title: "去重行…", icon: "line.3.horizontal.decrease")]
        if item.type == .url { actions.insert(cleanLink(item), at: 0) }
        return actions
    }

    private static func body(_ item: ClipboardItem) -> String? {
        var error: String?
        let text = ClipboardManager.shared.fullText(for: item) { error = $0 }
        if let error { Toast.show(error, icon: "exclamationmark.triangle", isWarning: true); return nil }
        return text
    }
    private static func tool(_ item: ClipboardItem, id: String, title: String, icon: String) -> ClipboardMenuActionItem {
        ClipboardMenuActionItem(id: id, title: title, systemImage: icon) {
            guard let text = body(item) else { return }
            ServiceLocator.panelPreview?.dismissPreview()
            PanelController.shared.hide { ToolRunnerWindowController.shared.show(toolID: id, autoRun: true, input: text, intent: .preview) }
        }
    }
    private static func plainText(_ item: ClipboardItem) -> ClipboardMenuActionItem {
        ClipboardMenuActionItem(id: "plainText", title: "复制纯文本", systemImage: "doc.plaintext") {
            guard let text = body(item) else { return }
            ClipboardManager.shared.copyText(text, successMessage: "已复制纯文本")
        }
    }
    private static func cleanLink(_ item: ClipboardItem) -> ClipboardMenuActionItem {
        ClipboardMenuActionItem(id: "cleanLink", title: "复制干净链接", systemImage: "link") {
            guard let text = body(item) else { return }
            let result = ClipboardTextTransforms.cleanLink(text)
            let message = result.signed ? "已复制原链接，保留签名参数" : result.removed == 0 ? "已复制原链接，无跟踪参数" : "已复制，移除 \(result.removed) 个跟踪参数"
            ClipboardManager.shared.copyText(result.text, successMessage: message)
        }
    }
}

// MARK: - 缩略图

/// 行缩略图：图片走磁盘缩略图，文件走系统图标，其余走类型符号
public struct ClipboardThumbnailView: View {

    public let item: ClipboardItem
    public let size: CGFloat
    public let corner: CGFloat
    @ObservedObject private var personalization: Personalization
    @ObservedObject private var appearanceState = AppearanceState.shared
    @Environment(\.settingsPreviewIsMidnight) private var previewIsMidnight
    @Environment(\.isSettingsPreview) private var isSettingsPreview
    @Environment(\.settingsPreviewImage) private var previewImage

    public init(item: ClipboardItem, size: CGFloat = Theme.thumbSize, corner: CGFloat = 6,
                personalization: Personalization = .shared) {
        self.item = item; self.size = size; self.corner = corner
        self.personalization = personalization
    }

    private var appearance: ThemeAppearance {
        ThemeAppearance(personalization: personalization,
                        isMidnight: previewIsMidnight ?? appearanceState.isMidnight)
    }

    public var body: some View {
        Group {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let fileIcon = fileIcon {
                Image(nsImage: fileIcon)
                    .resizable()
                    .scaledToFit()
                    .padding(3)
            } else {
                Image(systemName: symbolName)
                    .font(.scaledSystem(size: size * 0.36, scale: appearance.fontScale))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        // v181/v182：缩略图卡统一玻璃卡（自带裁切 + 发丝边）
        .glassCard(radius: corner, fill: appearance.cardFill)
        .environment(\.settingsPreviewPersonalization, personalization)
    }

    private var image: NSImage? {
        if isSettingsPreview { return item.type == .image ? previewImage : nil }
        // v282：行卡只画 size×size，走降采样解码（见 ClipboardImageStorage.thumbnail）。
        // 原来这里借道原图入口，一屏十几行会把整张 2940×1912 的位图都解出来。
        return ClipboardImageStorage.thumbnail(relativePath: item.thumbnailPath ?? item.imagePath,
                                               maxPixel: size)
    }

    // v137（性能审计 #6）：行卡文件图标缓存——NSWorkspace.icon(forFile:) 每次 body
    // 求值都走 IconServices 查找/生成（滚动时每帧×每行），图标本身不随时间变化，
    // 按路径缓存即可（countLimit 256，与 AppIconCache 同口径）
    private static let fileIconCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 256
        return c
    }()

    private var fileIcon: NSImage? {
        guard item.type == .file, let path = item.content?.split(separator: "\n", maxSplits: 1).first else { return nil }
        let filePath = String(path)
        let key = filePath as NSString
        if let hit = Self.fileIconCache.object(forKey: key) { return hit }
        if isSettingsPreview {
            return UTType(filenameExtension: URL(fileURLWithPath: filePath).pathExtension)
                .map { NSWorkspace.shared.icon(for: $0) }
        }

        // v170（用户：「剪贴板里的压缩包预览图没有给出来」）：
        // 原来无条件调 `NSWorkspace.icon(forFile:)`。当原文件已不在（剪贴板里的
        // /tmp/xxx.zip 被系统清理、或文件被移走）时，它返回的是**一张空白通用文档**，
        // 行看起来就是「没有预览图」。
        // 文件还在 → 用真实图标（保留 Finder 里的自定义图标）；
        // 文件已不在 → 按扩展名取**类型图标**（zip 仍是 zip 图标），不再是一张白纸。
        if FileManager.default.fileExists(atPath: filePath) {
            let icon = NSWorkspace.shared.icon(forFile: filePath)
            Self.fileIconCache.setObject(icon, forKey: key)
            return icon
        }
        let ext = URL(fileURLWithPath: filePath).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return nil }
        // 2026-11-26 修复（low）：文件不存在分支同样写缓存——原来不写，已消失文件的行
        // 每次 body 求值都重查 UTType + IconServices（滚动时每帧每行）。
        let icon = NSWorkspace.shared.icon(for: type)
        Self.fileIconCache.setObject(icon, forKey: key)
        return icon
    }

    private var symbolName: String {
        switch item.type {
        case .text: return "doc.plaintext"
        case .richtext: return "doc.richtext"
        case .url: return "link"
        case .image: return "photo"
        case .file: return "doc"
        }
    }
}

// MARK: - 颜色扩展

public extension Color {
    /// 支持 #RRGGBB / #RGB 两种写法
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: ["#"])
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        guard value.count == 6, let number = UInt64(value, radix: 16) else { return nil }
        let r = Double((number >> 16) & 0xff) / 255
        let g = Double((number >> 8) & 0xff) / 255
        let b = Double(number & 0xff) / 255
        self = Color(red: r, green: g, blue: b)
    }
}
