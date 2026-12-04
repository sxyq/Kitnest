import SwiftUI
import AppKit

// MARK: - 极简 Markdown 渲染
//
// 只需要「加粗 / 行内代码 / 代码块 / 列表 / 标题」五类即可满足 AI 回帖阅读，
// 用系统 AttributedString 的 Markdown 解析器，避免自研布局。

public struct MarkdownText: View {
    private let content: String

    public init(_ content: String) { self.content = content }

    public var body: some View {
        Group {
            if let attributed = try? AttributedString(
                markdown: content,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                Text(attributed)
            } else {
                Text(content)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 消息气泡

struct ChatBubble: View {
    let role: LLMMessage.Role
    let content: String
    var isStreaming: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if role == .user { Spacer(minLength: 24) }

            VStack(alignment: role == .user ? .trailing : .leading, spacing: 4) {
                Text(role == .user ? "我" : role == .assistant ? "助手" : "系统")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
                // 2026-11-26 修复（二轮 low）：流式期间每个 SSE 增量都会对增长中的全文重新
                // AttributedString(markdown:) 解析，长回复是 O(n × 增量数)。中间态改用纯 Text，
                // 流结束后（isStreaming=false）才走 Markdown 渲染。
                Group {
                    if isStreaming {
                        Text(content)
                    } else {
                        MarkdownText(content)
                    }
                }
                    .font(.system(size: 13))
                    .padding(10)
                    .background {
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .fill(role == .user ? Theme.accent.opacity(0.16) : Color(NSColor.controlBackgroundColor))
                    }
                    .overlay(alignment: .bottomTrailing) {
                        // 打字光标效果
                        if isStreaming {
                            Text("▌").font(.system(size: 13)).foregroundStyle(.secondary)
                                .offset(x: -6, y: -6)
                        }
                    }
            }

            if role != .user { Spacer(minLength: 24) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

// MARK: - 视图模型

public final class AIChatViewModel: ObservableObject {
    @Published public var messages: [LLMMessage] = []
    @Published public var draft: String = ""
    @Published public var streamingText: String = ""
    @Published public var isStreaming: Bool = false
    @Published public var errorMessage: String?
    @Published public var availableModels: [String] = []
    @Published public var isLoadingModels: Bool = false
    @Published public var provider: LLMProviderKind = AISettings.providerKind
    @Published public var selectedModel: String = AISettings.selectedModel

    private var session: LLMChatSession?
    private var sessionLoadPending = false
    private var streamTask: Task<Void, Never>?
    private var modelRefreshGeneration = 0

    public init() {
        // 首次进入时先把缓存模型铺上去，避免下拉空白
        availableModels = LLMResolver.shared.cachedModels(for: AISettings.providerKind) ?? []
    }

    // MARK: 意图

    public var effectiveModel: String {
        selectedModel.isEmpty ? LLMService.shared.currentModel : selectedModel
    }

    public func onAppear() {
        provider = AISettings.providerKind
        selectedModel = AISettings.selectedModel
        guard session == nil, !sessionLoadPending else { return }
        // 打开时接管最近一次会话，方便接着聊
        sessionLoadPending = true
        let store = LLMSessionStore.shared
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let loaded = store.listSessions(limit: 1).first.flatMap {
                store.loadSession(id: $0.id)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.sessionLoadPending = false
                guard self.session == nil, let loaded else { return }
                self.session = loaded
                self.messages = loaded.messages
            }
        }
        // 未配置凭证时不自动拉模型列表：否则每次打开都会弹出「尚未配置 API Key」的错误横幅。
        // 用户仍可在顶部模型菜单里手动点「刷新模型列表」。
        if LLMService.shared.isConfigured {
            Task { await refreshModels() }
        }
    }

    public func refreshModels() async {
        let generation = await MainActor.run {
            modelRefreshGeneration += 1
            isLoadingModels = true
            return modelRefreshGeneration
        }
        do {
            let list = try await LLMResolver.shared.availableModels(forceRefresh: true)
            await MainActor.run {
                guard generation == self.modelRefreshGeneration else { return }
                self.availableModels = list
                self.isLoadingModels = false
            }
        } catch {
            await MainActor.run {
                guard generation == self.modelRefreshGeneration else { return }
                self.isLoadingModels = false
                self.errorMessage = "拉取模型列表失败：\(error.localizedDescription)"
            }
        }
    }

    public func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        // 2026-11-26 修复：会话建不出来就别清草稿、别进流式态，直接给出可见提示
        guard let activeSession = ensureSession() else { return }
        let userMessage: LLMMessage
        do {
            userMessage = try LLMSessionStore.shared.appendMessage(
                sessionID: activeSession.id, role: .user, content: text)
        } catch {
            errorMessage = "消息保存失败：\(error.localizedDescription)"
            return
        }
        draft = ""
        errorMessage = nil
        streamingText = ""
        isStreaming = true
        LLMSessionStore.shared.autoTitle(sessionID: activeSession.id, from: text)
        messages.append(userMessage)

        let history = messages
        let model = effectiveModel
        streamTask = Task { [self] in
            await performStream(history: history, model: model, sessionID: activeSession.id)
        }
    }

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
    }

    public func startNewChat() {
        stop()
        // 2026-11-26 修复：建会话失败时保留当前会话，给出可见错误
        guard let created = LLMSessionStore.shared.createSession(provider: provider, model: selectedModel) else {
            errorMessage = "新建会话失败：无法写入本地数据库"
            return
        }
        session = created
        messages = []
        streamingText = ""
        isStreaming = false
        errorMessage = nil
    }


    // MARK: 私有

    private func ensureSession() -> LLMChatSession? {
        if let session { return session }
        guard let created = LLMSessionStore.shared.createSession(provider: provider, model: selectedModel) else {
            errorMessage = "新建会话失败：无法写入本地数据库，消息不会保存"
            return nil
        }
        session = created
        return created
    }

    private func performStream(history: [LLMMessage], model: String, sessionID: String) async {
        var reply = ""
        do {
            for try await piece in LLMService.shared.send(messages: history, model: model, stream: true) {
                try Task.checkCancellation()
                reply += piece
                let snapshot = reply
                await MainActor.run {
                    guard sessionID == self.session?.id else { return }
                    self.streamingText = snapshot
                }
            }
            let finished = reply
            await MainActor.run {
                if Task.isCancelled {
                    self.finishPartial(reply: finished, sessionID: sessionID)
                    return
                }
                self.commit(reply: finished, sessionID: sessionID)
            }
        } catch {
            let partial = reply
            await MainActor.run {
                // 用户主动停止：不弹错误；其余错误如实提示（保留已产出的内容）。
                // 会话已切换时旧任务的错误/部分内容一律不写入新会话。
                guard sessionID == self.session?.id else { return }
                self.errorMessage = error.isLLMCancellation ? nil : error.localizedDescription
                self.finishPartial(reply: partial, sessionID: sessionID)
                if !Task.isCancelled, !error.isLLMCancellation { HapticService.shared.perform(.operationFailed) }
            }
        }
    }

    private func commit(reply: String, sessionID: String) {
        // 2026-11-25（二轮复核）：会话已切换（startNewChat）时，被取消的旧任务收尾
        // 不得把上一轮的部分回复写进新会话。sessionID 对不上就整体丢弃。
        guard sessionID == session?.id else { return }
        guard !reply.isEmpty else {
            isStreaming = false
            streamingText = ""
            return
        }
        let message: LLMMessage
        do {
            message = try LLMSessionStore.shared.appendMessage(
                sessionID: sessionID, role: .assistant, content: reply)
        } catch {
            errorMessage = "回复未保存：\(error.localizedDescription)"
            streamingText = reply
            isStreaming = false
            return
        }
        messages.append(message)
        streamingText = ""
        isStreaming = false
        HapticService.shared.perform(.aiCompleted)
    }

    private func finishPartial(reply: String, sessionID: String) {
        // 同上：旧任务的收尾只作用于发起时的会话
        guard sessionID == session?.id else { return }
        if !reply.isEmpty {
            let message: LLMMessage
            do {
                message = try LLMSessionStore.shared.appendMessage(
                    sessionID: sessionID, role: .assistant, content: reply)
            } catch {
                errorMessage = "部分回复未保存：\(error.localizedDescription)"
                streamingText = reply
                isStreaming = false
                return
            }
            messages.append(message)
        }
        streamingText = ""
        isStreaming = false
    }
}

// MARK: - 主视图

public struct AIChatView: View {
    @StateObject private var model = AIChatViewModel()

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            messageList
            if let error = model.errorMessage {
                errorBanner(error)
            }
            Divider()
            composer
        }
        .onAppear { model.onAppear() }
    }

    // MARK: 顶部

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: model.provider.iconName)
                .foregroundStyle(.tint)
            Text(model.provider.displayName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)

            Menu {
                if model.availableModels.isEmpty {
                    Text("尚无模型，请到设置页点击刷新")
                } else {
                    ForEach(model.availableModels, id: \.self) { item in
                        Button(item) { model.selectedModel = item; AISettings.selectedModel = item }
                    }
                }
                Divider()
                Button("刷新模型列表") { Task { await model.refreshModels() } }
            } label: {
                HStack(spacing: 4) {
                    Text(model.selectedModel.isEmpty ? model.effectiveModel : model.selectedModel)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                }
                .font(.system(size: 11))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(NSColor.controlBackgroundColor)))
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: 180)

            if model.isLoadingModels { ProgressView().controlSize(.small) }

            Spacer()

            Button(action: { model.startNewChat() }) {
                Image(systemName: "square.and.pencil")
            }
            .buttonStyle(.borderless)
            .help("新建会话")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: 消息区

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if model.messages.isEmpty && !model.isStreaming {
                        VStack(spacing: 6) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 26))
                                .foregroundStyle(Theme.tertiaryText)
                            Text("在下方输入内容开始对话")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text("未配置 API Key 时请先到「设置 → AI」填写")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    }

                    ForEach(model.messages) { message in
                        ChatBubble(role: message.role, content: message.content)
                            .id(message.id)
                    }

                    if model.isStreaming || !model.streamingText.isEmpty {
                        ChatBubble(role: .assistant,
                                   content: model.streamingText.isEmpty ? "正在思考…" : model.streamingText,
                                   isStreaming: model.isStreaming)
                            .id("streaming")
                    }
                }
            }
            .onChange(of: model.messages.count) { _ in
                withAnimation(Theme.Motion.fast) { proxy.scrollTo(lastAnchor(), anchor: .bottom) }
            }
            .onChange(of: model.streamingText) { _ in
                proxy.scrollTo("streaming", anchor: .bottom)
            }
        }
        .frame(minHeight: 160)
    }

    private func lastAnchor() -> String {
        model.messages.last?.id ?? "streaming"
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("知道了") { model.errorMessage = nil }
                .font(.system(size: 11))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.yellow.opacity(0.10))
    }

    // MARK: 输入区

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextEditor(text: $model.draft)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 34, maxHeight: 96)
                .padding(6)
                .background {
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                        .fill(Color(NSColor.textBackgroundColor))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                        .strokeBorder(Theme.separator, lineWidth: 1)
                }

            if model.isStreaming {
                Button(action: { model.stop() }) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .help("停止生成")
            } else {
                Button(action: { model.send() }) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 20))
                }
                .buttonStyle(.borderless)
                .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                // v293：让 ⌘↩ 真正发送。TextEditor 不支持 onSubmit，窗口层也没有兜底，
                // 故直接在该 Button 上挂快捷键——SwiftUI 会把它注册进窗口的 key equivalent 链，
                // 焦点在 TextEditor 里时依然优先命中（IslandPanel.performKeyEquivalent 不拦 ⌘↩）。
                .keyboardShortcut(.return, modifiers: .command)
                .help("发送（⌘↩）")
            }
        }
        .padding(10)
    }
}

// MARK: - 面板区段容器

/// 面板区段容器：在「聊天」与「文本工具」之间切换
/// 注：不使用 @State —— SwiftUI 的 State 在新工具链里是外部宏，
/// swiftc -typecheck 单独跑时不加载宏插件会报错，统一放到 ObservableObject 里规避。
public struct AISectionView: View {
    @StateObject private var state = AISectionState()

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $state.tab) {
                ForEach(AISectionTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.top, 10)

            Group {
                switch state.tab {
                case .chat:  AIChatView()
                case .tools: AISummaryView()
                }
            }
            .frame(minHeight: 320)
        }
    }
}

public final class AISectionState: ObservableObject {
    @Published public var tab: AISectionTab = .chat
    public init() {}
}

public enum AISectionTab: String, CaseIterable, Identifiable, Hashable {
    case chat, tools
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .chat:  return "对话"
        case .tools: return "摘要 / 润色 / 翻译"
        }
    }
}
