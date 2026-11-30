import AppKit
import SwiftUI

public enum ToolInvocationIntent { case standard, preview }

// MARK: - 工具运行窗（全局，任何入口可开）
//
// 2026-10-20 修复（用户：「首页搜索 / 后的工具无法使用——点击与展开都没有反应」）：
//
// 根因：工具面板原是 `ToolboxSectionView` 的 `.sheet`，而主面板 homePage 只渲染
// search / calendar / clipboard 三个区段——「工具」区段（id "tools"）**不挂载**。
// 于是搜索结果、命令面板、工具快捷键、设置页里点工具时，`ToolboxUIState.open`
// 只把 activeToolID 置了值，sheet 无宿主视图 → 什么都不弹，表现为「点了没反应」。
//
// 修法：工具面板改为**独立 NSWindow**——
//   · 任何入口 open() 都能弹出（不再依赖某个页面是否挂着）；
//   · 窗口可缩放（工具输出长内容时能展开看）；
//   · 切换工具 = 原地换内容；关闭窗口复位 activeToolID。
//
// 视觉沿用 frsetThemeChrome（强调色 + Midnight），与其它独立窗一致。

final class ToolRunnerWindowController: NSObject, ObservableObject, NSWindowDelegate {

    static let shared = ToolRunnerWindowController()

    private var window: NSWindow?
    private var currentToolID: String?
    private var currentIntent: ToolInvocationIntent = .standard
    private var summaryModel: AISummaryViewModel?
    private var keyMonitor: Any?
    /// 同一可见工具窗的重复自动执行请求；新会话仍由 onAppear 执行。
    @Published private(set) var autoRunSequence = 0
    /// v202（审查 finding-4）：关闭动画代际，show 时递增让旧收尾失效
    private var closeGeneration = 0

    /// 打开工具（幂等：同工具置前，换工具原地替换内容）
    func show(toolID: String, autoRun: Bool = false, input: String? = nil,
              intent requestedIntent: ToolInvocationIntent = .standard) {
        let intent: ToolInvocationIntent = toolID == "deduplicate" ? .preview : requestedIntent
        guard let tool = ToolRegistry.tool(id: toolID) else {
            Log.warn("Toolbox", "打开工具失败：未注册 id=\(toolID)")
            return
        }
        closeGeneration += 1
        if let window, window.isVisible, currentToolID == toolID, input == nil, currentIntent == intent {
            window.contentView?.layer?.removeAllAnimations()
            WindowReveal.reset(window)
            // 2026-11-26 修复（二轮 low）：close() 的 preview 分支会先把 alpha 动画到 0，
            // 若 completion 里 closeGeneration 已变（show 第一行就 ++）则跳过 close——
            // 于是「关→立刻重开同一工具」会得到一个 alpha≈0 的不可见窗口。
            // 复用分支必须把不透明度复位。
            window.alphaValue = 1
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if autoRun {
                if let model = summaryModel, let action = model.activeAction { model.run(action) }
                else { autoRunSequence += 1 }
            }
            return
        }
        currentToolID = toolID
        currentIntent = intent

        if let window {
            window.title = tool.name
            window.contentView?.layer?.removeAllAnimations()
            WindowReveal.reset(window)
            installContent(tool: tool, autoRun: autoRun, input: input, intent: intent, in: window)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            reveal(window, intent: intent)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.title = tool.name
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        // v181（UI 一致性检查 R3）：统一灰底 + 自绘圆钮，别再露系统白底
        window.applyOfficialChrome(lights: .standard)
        window.center()
        window.delegate = self
        installContent(tool: tool, autoRun: autoRun, input: input, intent: intent, in: window)
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        reveal(window, intent: intent)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.keyCode == 53 || (event.keyCode == 13 && event.modifierFlags.contains(.command)) {
                self.close(); return nil
            }
            return event
        }
        Log.info("Toolbox", "工具窗已打开：\(tool.name)")
    }

    func stopAIRequest() { summaryModel?.stop() }

    func close() {
        guard let w = window, w.isVisible else { return }
        summaryModel?.stop()
        let token = closeGeneration
        if currentIntent == .preview {
            NSAnimationContext.runAnimationGroup { context in context.duration = 0.12; w.animator().alphaValue = 0 }
                completionHandler: { [weak self, weak w] in
                    guard self?.closeGeneration == token else { return }
                    w?.close(); w?.alphaValue = 1
                }
            return
        }
        WindowReveal.playOutToLastAnchor(on: w) { [weak self, weak w] in
            guard let self, token == self.closeGeneration else { return }
            w?.close()
            if let w { WindowReveal.reset(w) }
        }
    }

    /// 关闭时复位共享状态（工具格/搜索高亮依赖它）
    func windowWillClose(_ notification: Notification) {
        summaryModel?.stop()
        summaryModel = nil
        currentToolID = nil
        // 关闭后复用窗口，重开时仍会重建内容；先释放旧输出及宿主。
        window?.setOfficialContent(NSView())
        if ToolboxUIState.shared.activeToolID != nil {
            ToolboxUIState.shared.activeToolID = nil
        }
    }

    private func reveal(_ window: NSWindow, intent: ToolInvocationIntent) {
        if intent == .standard { WindowReveal.playInFromMouse(on: window); return }
        window.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            window.animator().alphaValue = 1
        }
    }

    private func installContent(tool: ToolDescriptor, autoRun: Bool, input: String?,
                                intent: ToolInvocationIntent, in window: NSWindow) {
        summaryModel?.stop()
        summaryModel = nil
        let root: AnyView
        if let build = tool.build {
            root = AnyView(build().padding(.top, OfficialChrome.titlebarInset).frsetThemeChrome())
        } else if intent == .standard, let action = AISummaryAction.allCases.first(where: { $0.toolID == tool.identifier }) {
            let model = AISummaryViewModel(inputText: input ?? "", toolMode: true)
            model.activeAction = action
            summaryModel = model
            root = AnyView(AISummaryView(model: model)
                .padding(.top, OfficialChrome.titlebarInset)
                .frsetThemeChrome())
        } else {
            root = AnyView(ToolRunnerView(tool: tool, onClose: { [weak self] in
                self?.close()
            }, autoRun: autoRun, initialInput: input ?? "", intent: intent)
            .frsetThemeChrome())
        }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        if #available(macOS 13.3, *) { host.safeAreaRegions = [] }
        window.setOfficialContent(host)
        if autoRun, let model = summaryModel, let action = model.activeAction { model.run(action) }
    }
}
