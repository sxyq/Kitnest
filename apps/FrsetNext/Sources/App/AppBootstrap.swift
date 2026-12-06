import Foundation
import SwiftUI
import AppKit
import Carbon.HIToolbox
import ApplicationServices

/// 总控接线：注册全部模块 → 启动 → 连接跨模块事件总线
enum AppBootstrap {
    private static var started = false

    static func start() {
        // 菜单栏常驻 App 必须常驻内存：LSUIElement + 无窗口时，macOS 的 automatic
        // termination 会把它回收掉（实测：录屏收尾阶段进程提前消失）。
        // 全局禁用一次；退出走菜单里的「退出」。
        ProcessInfo.processInfo.disableAutomaticTermination("frset.menubar.resident")
        guard !started else { return }
        started = true

        // 0) v84（用户需求）：3 天日志归档 + 主线程卡死看门狗（logs/YYYY-MM-DD.log，自动清理）
        LogArchive.shared.start()
        Log.breadcrumb("Bootstrap", "应用启动")

        // 1) 注册模块（顺序 = 依赖顺序：基础服务 → UI 容器 → 功能）
        ModuleRegistry.register(PanelModule.self)
        ModuleRegistry.register(SettingsModule.self)
        ModuleRegistry.register(StatusBarModule.self)
        ModuleRegistry.register(MonitorModule.self)
        ModuleRegistry.register(ClipboardModule.self)
        ModuleRegistry.register(CaptureModule.self)
        ModuleRegistry.register(RecordingModule.self)
        ModuleRegistry.register(AIModule.self)
        ModuleRegistry.register(ToolboxModule.self)

        // 2) 启动（各模块在 start() 内完成自我注册与服务注入）
        Log.breadcrumb("Bootstrap", "模块启动 begin")
        ModuleRegistry.startAll()
        Log.breadcrumb("Bootstrap", "模块启动 done")

        // 2.5) v71：渲染健康探针（白屏排查基础设施）——周期 dump 关键窗口
        //      frame/alpha/layer 状态；白屏发生时日志必有现场。
        Log.breadcrumb("Bootstrap", "RenderProbe.install begin")
        RenderProbe.install()
        Log.breadcrumb("Bootstrap", "RenderProbe.install done")

        // 3) 跨模块事件接线（总控统一连，模块之间不互相引用）
        Log.breadcrumb("Bootstrap", "wireEventBuses begin")
        wireEventBuses()
        Log.breadcrumb("Bootstrap", "wireEventBuses done")

        // 3.5) 预览数据桥接线（specs/12）：Panel 侧预览内容消费 ClipboardManager 的全文/OCR 文本。
        //      未接线时走数据桥内置后备（直读 textPath / richTextPath / content），但 OCR 附加区块缺失。
        Log.breadcrumb("Bootstrap", "preview bridge begin")
        PreviewPopoverDataBridge.shared.fullTextProvider = { ClipboardManager.shared.fullText(for: $0) }
        PreviewPopoverDataBridge.shared.ocrTextProvider = { ClipboardManager.shared.ocrText(for: $0) }
        // 预览里「识别 / 重新识别 / 复制文本」（2026-10-20）：现算 OCR + 回写缓存（下次预览/搜索直接可用）
        PreviewPopoverDataBridge.shared.saveOCRTextProvider = { item, text in
            ClipboardOCRTextStorage.write(text, dedupeKey: item.dedupeKey)
        }
        PreviewPopoverDataBridge.shared.recognizeImageProvider = { data in
            try await OCRService.shared.recognizeText(imageData: data, quality: .thorough)
        }
        // v65 富文本保真渲染：RTF → NSAttributedString（预览 .richText 分支用）
        PreviewPopoverDataBridge.shared.richTextProvider = { item in
            item.richTextPath.flatMap { ClipboardRichTextStorage.read($0) }
        }

        // 3.6) 剪贴板文件 → 文件中转自动暂存（2026-10-20）：模块间不互相引用，这里接线。
        //      复制 zip / Word / PPT / Excel 等文件时自动进本地暂存（硬链接，不复制数据）。
        NotificationCenter.default.addObserver(
            forName: ClipboardManager.filesCapturedNotification,
            object: nil,
            queue: .main) { note in
                guard TransferDockPref.isOn(TransferDockPref.featureEnabled),
                      TransferDockPref.isOn(TransferDockPref.autoStageClipboard),
                      let urls = note.userInfo?["urls"] as? [URL], !urls.isEmpty else { return }
                LocalTransferStore.shared.autoStage(urls: urls) { count, error in
                    if let error {
                        Toast.show(error, icon: "exclamationmark.triangle", isWarning: true)
                    } else if count > 0 {
                        Log.info("TransferDock", "剪贴板与中转同步 \(count) 个文件")
                    }
                }
            }
        LocalTransferStore.shared.startRetentionCleanup()

        // 3.7) 空投联动（v112 对标报告第一批 P1）：剪贴板右键 / 截图动作链发来的
        //      空投请求 → AirDropSendEngine（系统面板，iPhone 零安装）。
        NotificationCenter.default.addObserver(
            forName: .frsetAirDropFiles,
            object: nil,
            queue: .main) { note in
                guard let urls = note.userInfo?["urls"] as? [URL], !urls.isEmpty else { return }
                AirDropSendEngine.send(urls: urls)
            }

        // 4) App 层工具注册（跨模块工具砖：如取色器需接 Capture 的取色会话）
        Log.breadcrumb("Bootstrap", "appTools begin")
        registerAppLevelTools()
        Log.breadcrumb("Bootstrap", "appTools done")

        // 5) 全局快捷键默认绑定表（specs/19）：须在 ModuleRegistry.startAll() 之后调用，
        //    handler 为懒分发，触发时才经 ServiceLocator / 各模块公开 API 执行
        Log.breadcrumb("Bootstrap", "hotkeys begin")
        registerDefaultHotkeys()
        Log.breadcrumb("Bootstrap", "hotkeys done")

        Log.info("Bootstrap", "全部模块已启动")
        // v279（用户：「点开主面板卡顿不跟手」）：把面板整棵树的首次布局挪到启动后空闲期。
        // 之前预热排在首次 prepare 之后（等于「开过一次才预热」），首开仍要 1~2s。
        // 这里启动 3s 后先建面板再离屏布局一次；probe.warmup=NO 可整体关掉。
        if UserDefaults.standard.object(forKey: "probe.warmup") as? Bool != false {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                PanelController.shared.prewarmAtLaunch()
            }
        }
        // v143：**取消**启动预热。原先这里后台调 PPOCROCR.shared.prepare()，
        // 代价是把 43MB 运行时 + 10MB 模型映射进来常驻（实测进程 RSS +54MB），
        // 而收益只是「首次点识字」省 110ms。实测 dlclose 也归还不了这块内存
        // （malloc 空闲页留在进程里），所以一旦加载就回不去了。
        // 现在改为**首次使用时懒加载**：不用 OCR 的用户一分钱不花，
        // 用的人多等 0.11s（在后台线程，界面上无感）。

        // 复制网盘链接 → 状态栏小提示（点击进入解析中心）
        CloudLinkPromptController.shared.start()

        // v126（性能审计 F0001）：探针判据集中取值——`ProcessInfo.processInfo.environment`
        // 每次访问都整表拷贝环境字典，`UserDefaults.bool(forKey:)` 也是逐次查偏好库；
        // 原来 5 个探针门各查各的。这里一次性取齐，之后只读局部量（探针本身仍是零开销路径）。
        let env = ProcessInfo.processInfo.environment
        let probeLan = UserDefaults.standard.bool(forKey: "probe.lan")
        let probeMCP = UserDefaults.standard.bool(forKey: "probe.mcp")
        let probeWebDAV = UserDefaults.standard.bool(forKey: "probe.webdav")

        // 排障探针（2026-10-20）：FRSET_CLOUDLINK_TEST_URL=<直链> 时启动 3s 后直接走一次下载，
        // 用于无 UI 自动化环境下验证「解析下载」的下载落盘链路。
        if let raw = env["FRSET_CLOUDLINK_TEST_URL"],
           let url = URL(string: raw) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                Log.info("CloudLink", "探针：直链下载测试 \(raw)")
                CloudLinkDownloader.shared.startDirectDownload(url: url)
            }
        }

        // 排障探针（2026-10-20）：FRSET_LAN_PROBE=1（或 defaults 键 probe.lan）直接拉起
        // 局域网直传服务，用于无 UI 自动化环境下 curl 验证「直传页 / 列表 / 上传 / 下载」端点。
        // 走 defaults 键是为了 `open -a` 启动（拿不到环境变量）时也能验。
        if env["FRSET_LAN_PROBE"] == "1" || probeLan {
            LanTransferServer.shared.start()
            Log.info("TransferDock", "探针：局域网直传服务已拉起")
        }
        // v116 探针：MCP / WebDAV（无 UI 自动化环境下用 curl 验证端点）
        if probeMCP {
            _ = MCPServer.shared.start()
            Log.info("MCP", "探针：MCP 服务器已拉起 \(MCPServer.shared.baseEndpoint)（token 不入日志）")
        }
        if probeWebDAV {
            _ = AndroidWebDAVServer.shared.start()
            Log.info("WebDAV", "探针：WebDAV 已拉起 \(AndroidWebDAVServer.shared.baseURL)")
        }

        // 6) 首启引导（onboarding）：欢迎窗自动弹出（首启或引导版本过旧）。
        //    时序（v111 性能收紧）：不紧贴 bootstrap 末尾弹——实测启动期主线程有
        //    ~0.9s 拥塞（状态项搭建 + 面板预热 + WidthAudit 布局），欢迎窗若在
        //    拥塞区内 makeKeyAndOrderFront，既抢预热焦点又让自身渲染晚 0.9s 才
        //    可见。延后 1.5s 到预热基本收敛后再弹，首启体验反而更稳。
        //    权限引导窗不自动抢镜——由欢迎窗内的入口进入。
        if WelcomeWindowController.shouldPresentOnLaunch {
            Log.info("Bootstrap", "首启引导：1.5s 后弹出欢迎窗（seenVersion < \(WelcomeWindowController.onboardingVersion)）")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                WelcomeWindowController.shared.show()
            }
        }

        // 6.5) WhatsNew 版本说明浮层（v114；原版 WhatsNewStore 逆向实锤——
        //      whatsNewLastSeenVersion，每个版本只弹一次）。与欢迎窗互斥同批：
        //      首启用欢迎窗（新用户引导优先），WhatsNew 留待下次启动再弹；
        //      升级用户（已看过欢迎窗）则由 WhatsNew 弹「本次更新了什么」。
        //      探针：FRSET_TEST_WHATSNEW=1 / defaults probe.whatsnew 无条件弹
        //      （对应原版设置调试菜单 onTestWhatsNew）。
        let whatsNewProbe = env["FRSET_TEST_WHATSNEW"] == "1"
            || UserDefaults.standard.bool(forKey: "probe.whatsnew")
        if whatsNewProbe {
            Log.info("Bootstrap", "探针：WhatsNew 强制弹出（onTestWhatsNew 对应件）")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                WhatsNewWindowController.shared.show(force: true)
            }
        } else if WelcomeWindowController.shouldPresentOnLaunch {
            Log.info("Bootstrap", "首启引导：欢迎窗优先，WhatsNew 留待下次启动")
        } else if WhatsNewStore.shared.shouldShow {
            Log.info("Bootstrap", "WhatsNew：2.2s 后弹出（seenBuild < \(AppUpdateChecker.shared.currentBuild)）")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                WhatsNewWindowController.shared.show()
            }
        }

        // 7) 更新静默检查（v112：feed 为空/24h 内查过则跳过；对标报告第二批）
        AppUpdateChecker.shared.checkOnLaunch()

        // 8) v201 排障探针：probe.updateInstall=1 + probe.updateZip=<zipURL>
        //    （可选 probe.updateSha=<hex>）——启动 3s 后直接走一次整包更新
        //    （下载 → sha256 → 解压 → 备份 → 替换 → 重启），用于无 UI 自动化环境
        //    验证「立即更新」按钮背后的完整链路。三个键**读取后立即自删**，
        //    避免替换重启后的探针死循环。
        if UserDefaults.standard.bool(forKey: "probe.updateInstall") {
            UserDefaults.standard.removeObject(forKey: "probe.updateInstall")
            if let raw = UserDefaults.standard.string(forKey: "probe.updateZip"), !raw.isEmpty,
               let url = URL(string: raw) {
                UserDefaults.standard.removeObject(forKey: "probe.updateZip")
                let sha = UserDefaults.standard.string(forKey: "probe.updateSha") ?? ""
                UserDefaults.standard.removeObject(forKey: "probe.updateSha")
                Log.info("Update", "探针：3s 后走整包更新（zip=已提供，sha=\(sha.isEmpty ? "跳过校验" : "已提供")）")
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    AppUpdateChecker.shared.installUpdate(zipURL: url,
                                                          expectedSHA256: sha.isEmpty ? nil : sha)
                }
            } else {
                Log.info("Update", "探针：probe.updateInstall 已设但缺 probe.updateZip，跳过")
            }
        }
    }

    static func stop() {
        Log.info("Bootstrap", "应用退出")
    }

    // MARK: - 事件总线接线

    private static func wireEventBuses() {
        // 截图完成 → 写入剪贴板历史（若剪贴板模块可用）
        CaptureEventBus.onImageCaptured = { url, data, trace in
            ClipboardManager.shared.insertImage(data: data, fileURL: url, sourceApp: "Kitnest")
            DatabaseManager.shared.bumpStat("screenshot_count")
            // v261：图帘（设置 → 截图与钉图 → 图帘，默认关闭）。
            // 关着的时候 attach 内部第一行就 return，不会有任何窗口/内存开销。
            Task { @MainActor in
                ImageCurtainController.shared.attach(url: url)
            }
            // v264：自定义工作流（默认没有启用项，等于零开销）
            CaptureWorkflowRunner.shared.imageCaptured(url: url, data: data, trace: trace)
        }

        // 面板截图功能菜单 → 截图翻译 / 划词翻译（Capture 模块发通知，App 层持有会话）
        NotificationCenter.default.addObserver(
            forName: .frsetScreenshotTranslate, object: nil, queue: .main) { _ in
            beginScreenshotTranslate()
        }
        NotificationCenter.default.addObserver(
            forName: .frsetTranslateSelection, object: nil, queue: .main) { _ in
            runTranslateSelection()
        }

        // OCR 完成 → 写入剪贴板历史（文本条目）
        CaptureEventBus.onTextRecognized = { text in
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            ClipboardManager.shared.insertText(text, sourceApp: "Kitnest.OCR", subtitle: "截图 OCR")
            DatabaseManager.shared.bumpStat("ocr_count")

            // 截图翻译会话（specs/19 screenshotTranslate 默认热键）：OCR 文本产出后交给划词翻译会话，
            // 译文以工具产出回流剪贴板历史（App 层接线，模块间不互相引用）
            if takeScreenshotTranslatePending() {
                translateAndIngest(text, successTip: "截图翻译完成，译文已写入剪贴板")
            }
        }

        CaptureEventBus.onColorPicked = { hex in
            ClipboardManager.shared.insertText(hex, sourceApp: "Kitnest.Color", subtitle: "取色")
            StatisticsManager.shared.record(.colorPickSuccess)
        }

        // AI 产出 → 写入剪贴板历史（标记为工具生成：is_generated_by_tool=1）
        // 注：ai_request_count 由 LLMService.send 统一计数（每次请求一处），此处不重复 bump
        AIEventBus.onResultProduced = { text in
            await ClipboardManager.shared.ingestToolOutput(text: text, sourceToolKeyword: "ai") != nil
        }

        // 工具箱产出 → 写入剪贴板历史（标记为工具生成）
        // 注：tool_count 由 ToolRegistry.run → recordInvocation 统一计数（每次运行一处），此处不重复 bump
        ToolboxEventBus.onResultProduced = { text, kind in
            await ClipboardManager.shared.ingestToolOutput(text: text, sourceToolKeyword: kind.rawValue) != nil
        }

        // v60 移除「剪贴板条目 → 搜索结果」hook：剪贴板内容已由搜索区独立的
        // 「剪贴板历史」分类覆盖（内存模糊匹配 + 命中高亮，能力为其超集）。
        // 原 hook 会把剪贴板命中混进「工具」分类渲染，造成同类信息重复与层级混乱。
    }

    // MARK: - App 层工具注册（跨模块工具砖）

    /// 跨模块协作的工具（如取色器要接 Capture 的取色会话）统一在总控注册，
    /// Toolbox 模块不直接引用其他模块具体类型（契约 §1.3）。
    private static func registerAppLevelTools() {
        // 取色器（对应原作 ToolKind.colorPicker）：触发 Capture 取色会话，HEX 作为工具结果回流。
        // 取色 UI 复用 Eyedropper 既有会话（同一套 overlay / 放大镜 / 取消判定），此处仅程序化入口。
        ToolRegistry.register(ToolDescriptor(
            identifier: "colorpicker",
            kind: .colorPicker,
            name: "取色器",
            systemImage: "eyedropper",
            category: .media,
            inputKind: .text,
            placeholder: "点击运行后到屏幕任意位置取色（Esc / 右键取消）",
            execute: { _, _ in
                guard let hex = await EyedropperPickBridge.pickColor() else {
                    return ToolOutput(text: "已取消取色", isError: true)
                }
                return ToolOutput(text: hex, note: "取色结果（HEX）")
            }))
        ToolRegistry.register(ToolDescriptor(
            identifier: "audioMixer",
            name: "音频混音器",
            systemImage: "speaker.wave.2",
            category: .media,
            build: { AnyView(AudioMixerPane()) }))
        Log.info("Bootstrap", "App 层工具已注册：colorpicker、audioMixer")
    }

    // MARK: - 全局快捷键默认绑定表（specs/19）

    /// 默认热键表条目（组合键依据原作注册函数 0x1005c1094 还原，Carbon 掩码）
    struct DefaultHotkeyEntry: Identifiable {
        let id: String
        let title: String
        let keyCode: UInt32?
        let modifiers: UInt32
        let action: () -> Void
    }

    struct ShortcutBinding: Equatable {
        enum Trigger: String { case combination, doubleTap, unbound }
        var trigger: Trigger
        var keyCode: UInt32?
        var modifiers: UInt32
        var doubleTap: DoubleTapModifier = .command
    }

    /// 工具与全局动作共用快捷键页；取色只保留 colorpicker 一项。
    static var shortcutSettingsEntries: [DefaultHotkeyEntry] {
        defaultHotkeys + ToolRegistry.all.filter { $0.identifier != "colorpicker" }.map { tool in
            DefaultHotkeyEntry(id: ToolShortcutStore.registrationID(tool.identifier), title: tool.name,
                               keyCode: nil, modifiers: 0) {
                ToolboxUIState.shared.open(tool.identifier)
                ServiceLocator.panel?.show()
            }
        }
    }

    static func supportsDoubleTap(for id: String) -> Bool {
        defaultHotkeys.contains { $0.id == id }
    }

    static func defaultShortcutValue(for id: String) -> ShortcutBinding {
        let entry = shortcutSettingsEntries.first { $0.id == id }!
        return ShortcutBinding(trigger: entry.keyCode == nil ? .unbound : .combination,
                               keyCode: entry.keyCode, modifiers: entry.modifiers)
    }

    static func shortcutSettingsValue(for id: String) -> ShortcutBinding {
        let binding = shortcutBinding(for: id)
        let doubleTap = doubleTapModifier(for: id)
        return ShortcutBinding(trigger: doubleTap != nil ? .doubleTap : binding != nil ? .combination : .unbound,
                               keyCode: binding?.keyCode, modifiers: binding?.modifiers ?? 0,
                               doubleTap: doubleTap ?? .command)
    }

    /// 出厂默认表（specs/19 §4 原版 10 条 + v59 自研 5 条）。
    /// 注册语义（对齐原作）：先查用户自定义，命中则跳过该条默认注册；
    /// 组合键物理冲突时后注册者失败（restoreAll 先注册用户绑定，默认表后注册 →
    /// 冲突时默认条目失败并计入 ShortcutManager.failureReason，用户绑定胜出）。
    /// handler 只做懒分发：触发时才经 ServiceLocator / 各模块公开 API 执行。
    static let defaultHotkeys: [DefaultHotkeyEntry] = [
        DefaultHotkeyEntry(id: "openFrset", title: "打开 Kitnest",
                           keyCode: 0x00, modifiers: UInt32(optionKey)) {
            ServiceLocator.panel?.toggle()
        },
        DefaultHotkeyEntry(id: "screenshot", title: "截图",
                           keyCode: 0x01, modifiers: UInt32(optionKey)) {
            Task { @MainActor in ScreenshotManager.shared.handleScreenshotShortcut() }
        },
        // v112：窗口截图（对标报告第二批「焦点窗」；⇧⌥W 不与既有 ⇧⌥ 系冲突）
        DefaultHotkeyEntry(id: "screenshotWindow", title: "窗口截图",
                           keyCode: 0x0D, modifiers: UInt32(shiftKey | optionKey)) {
            ScreenshotManager.shared.captureWindow()
        },
        DefaultHotkeyEntry(id: "colorpicker", title: "取色",
                           keyCode: 0x08, modifiers: UInt32(optionKey)) {
            Eyedropper.shared.start()
        },
        DefaultHotkeyEntry(id: "openAndSearch", title: "打开搜索框",
                           keyCode: 0x03, modifiers: UInt32(optionKey)) {
            // 必须先激活：主面板是 transient（resignKey 即 hide），不激活时面板
            // 打开后立即失焦自关（2026-10-18 ⌥F 实测修缺，同 URL scheme panel 分支）
            NSApp.activate(ignoringOtherApps: true)
            MonitorCenterPresenter.shared.selectHome()
            ServiceLocator.panel?.show()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .frsetFocusPanelSearch, object: nil)
            }
        },
        DefaultHotkeyEntry(id: "floatingClipboard", title: "悬浮剪贴板",
                           keyCode: 0x09, modifiers: UInt32(shiftKey | cmdKey)) {
            FloatingClipboardWindowController.shared.toggle()
        },
        DefaultHotkeyEntry(id: "screenshotOCR", title: "截图提取文字",
                           keyCode: 0x01, modifiers: UInt32(shiftKey | optionKey)) {
            ScreenshotManager.shared.captureAndOCR()
        },
        DefaultHotkeyEntry(id: "screenshotTranslate", title: "截图翻译",
                           keyCode: 0x11, modifiers: UInt32(shiftKey | optionKey)) {
            beginScreenshotTranslate()
        },
        DefaultHotkeyEntry(id: "screenshotCopy", title: "截图并复制",
                           keyCode: 0x08, modifiers: UInt32(shiftKey | optionKey)) {
            ScreenshotManager.shared.captureAndCopy()
        },
        DefaultHotkeyEntry(id: "screenshotPin", title: "截图并贴图",
                           keyCode: 0x23, modifiers: UInt32(shiftKey | optionKey)) {
            ScreenshotManager.shared.captureAndPin()
        },
        // v263：图帘（截图后的临时暂存区）。默认 ⇧⌥G——G 取「挂」，
        // 与截图系 ⇧⌥ 家族一致，且不与现有条目冲突。
        DefaultHotkeyEntry(id: "curtainToggle", title: "图帘",
                           keyCode: 0x05, modifiers: UInt32(shiftKey | optionKey)) {
            // 控制器与 Toast 都在主线程；热键 handler 是非隔离闭包，显式切回
            Task { @MainActor in
                guard !ImageCurtainController.shared.items.isEmpty else {
                    Toast.show("图帘里还没有截图", icon: "rectangle.stack")
                    return
                }
                ImageCurtainController.shared.toggle()
            }
        },
        // v263：剪贴板面板。默认 ⌥V（V = 粘贴，直觉上就是「把剪贴板叫出来」）。
        // 主面板首页就是剪贴板，这里给一个语义明确的独立入口，可单独改键/清除。
        DefaultHotkeyEntry(id: "clipboardPanel", title: "剪贴板",
                           keyCode: 0x09, modifiers: UInt32(optionKey)) {   // ⌥V
            NSApp.activate(ignoringOtherApps: true)
            ServiceLocator.panel?.show()
            // 面板可能停在中转/监测页；明确切回首页（= 剪贴板历史）
            MonitorCenterPresenter.shared.selectHome()
        },
        // v264：重新钉住上一张（⌃⌥P）——「全部隐藏」之后一键找回
        DefaultHotkeyEntry(id: "pinLast", title: "重新钉住上一张",
                           keyCode: 0x23, modifiers: UInt32(controlKey | optionKey)) {
            if !PinnedScreenshotManager.shared.repinLast() {
                Toast.show("还没有钉过图", icon: "pin.slash")
            }
        },
        // v264：录屏（整屏 / 区域）。⇧⌥ 家族已被截图与图帘占满，录屏用 ⌃⌥：
        // ⌃⌥R = Record，⌃⌥E = 区域（选取框）。
        DefaultHotkeyEntry(id: "recordingToggle", title: "开始/停止录屏",
                           keyCode: 0x0F, modifiers: UInt32(controlKey | optionKey)) {
            // 录屏器是 @MainActor：热键 handler 是非隔离闭包，显式切回主线程
            Task { @MainActor in ScreenRecorder.toggleRecording() }
        },
        DefaultHotkeyEntry(id: "recordingRegion", title: "录制区域",
                           keyCode: 0x0E, modifiers: UInt32(controlKey | optionKey)) {
            Task { @MainActor in ScreenRecorder.shared.startRegionRecording() }
        },
        DefaultHotkeyEntry(id: "translateSelection", title: "划词翻译",                           keyCode: 0x02, modifiers: UInt32(shiftKey | optionKey)) {
            runTranslateSelection()
        },
        DefaultHotkeyEntry(id: "summarizeSelection", title: "摘要选中文字", keyCode: nil, modifiers: 0) {
            runSelectionAction(.summarize)
        },
        DefaultHotkeyEntry(id: "polishSelection", title: "润色选中文字", keyCode: nil, modifiers: 0) {
            runSelectionAction(.polish)
        },
        // v59 新增（用户要求：补齐功能快捷键）；v60 ⌥P 改为直达监测独立窗口
        // （主面板性能页已删，只留独立窗一套实现）
        DefaultHotkeyEntry(id: "openPerformance", title: "性能监测",
                           keyCode: 0x23, modifiers: UInt32(optionKey)) {   // ⌥P
            NSApp.activate(ignoringOtherApps: true)
            MonitorPopoutWindowController.shared.toggle()
        },
        DefaultHotkeyEntry(id: "longScreenshot", title: "长截图",
                           keyCode: 0x25, modifiers: UInt32(shiftKey | optionKey)) {   // ⇧⌥L
            ScreenshotManager.shared.captureLongScreenshot()
        },
        DefaultHotkeyEntry(id: "openTransferDock", title: "文件中转",
                           keyCode: 0x11, modifiers: UInt32(optionKey)) {   // ⌥T
            NSApp.activate(ignoringOtherApps: true)
            ServiceLocator.panel?.show()
            MonitorCenterPresenter.shared.selectTransferDock()
        },
        DefaultHotkeyEntry(id: "toggleClipboardRecording", title: "暂停/恢复剪贴板记录",
                           keyCode: 0x0F, modifiers: UInt32(shiftKey | optionKey)) {   // ⇧⌥R（⇧⌥P 已被原版「截图并贴图」占用）
            if ClipboardManager.shared.isRecordingPaused { ClipboardManager.shared.resumeRecording() }
            else { ClipboardManager.shared.pauseRecording(minutes: nil) }
        },
        DefaultHotkeyEntry(id: "monitorPopout", title: "监测独立窗口",
                           keyCode: 0x2E, modifiers: UInt32(optionKey)) {   // ⌥M
            MonitorPopoutWindowController.shared.toggle()
        },
        // v68：命令面板（全功能统一目录；⌘K 系统级会被浏览器等占用，默认 ⌥K，可改绑）
        DefaultHotkeyEntry(id: "commandPalette", title: "命令面板",
                           keyCode: 0x28, modifiers: UInt32(optionKey)) {   // ⌥K
            CommandPaletteController.shared.toggle()
        },
    ]

    /// 批量注册默认热键表（specs/19 §4）。
    /// 前置：ModuleRegistry.startAll() 已完成（handler 懒分发，触发时模块均已注入）。
    private static func registerDefaultHotkeys() {
        // 双击快捷键（原版 2× 开关，2026-10-18 补齐）：先注入 handler 与已保存绑定，
        // 再注册组合键——双击模式的动作跳过组合键注册（原版切到双击后组合键位置被替换）。
        installDoubleTapBindings()

        for entry in defaultHotkeys {
            if DoubleTapShortcutCenter.shared.modifier(for: entry.id) != nil {
                Log.info("Shortcut", "跳过默认绑定 \(entry.id)：该动作已切换为双击快捷键")
                continue
            }
            guard let binding = shortcutBinding(for: entry.id) else { continue }
            let definition = ShortcutDefinition(id: entry.id, title: entry.title,
                                                keyCode: binding.keyCode, modifiers: binding.modifiers,
                                                handler: entry.action)
            let ids: Set<String> = entry.id == "colorpicker" ? [entry.id, "colorPicker", "tool.colorpicker"] : [entry.id]
            if let reason = ShortcutManager.shared.replaceBindings([definition], removing: ids) {
                Log.warn("Shortcut", reason)
            }
        }
        Log.info("Bootstrap", "默认热键表注册完成（共 \(defaultHotkeys.count) 条）")
    }

    // MARK: - 双击快捷键（原版 2× 开关）

    /// 持久化键：actionID → DoubleTapModifier.rawValue。
    /// 原版存储格式（double_tap_shortcut_enabled / doubleTapModifiers）未探明序列化细节，
    /// 重建侧沿用 Preferences 的字典风格，语义等价：存在 = 双击模式，值 = 双击哪个修饰键。
    private static let doubleTapBindingsKey = "shortcuts.doubleTap"
    /// 兼容性提示只弹一次（原版 hasSeenDoubleTapShortcutTip_v1 的同语义键）
    private static let doubleTapTipSeenKey = "shortcuts.doubleTapTipSeen"

    static func doubleTapModifier(for id: String) -> DoubleTapModifier? {
        let saved = Preferences.shared.value(doubleTapBindingsKey, default: [String: String]())
        let id = id == "colorPicker" ? "colorpicker" : id
        return (saved[id] ?? (id == "colorpicker" ? saved["colorPicker"] : nil))
            .flatMap(DoubleTapModifier.init(rawValue:))
    }

    private static func installDoubleTapBindings() {
        var handlers: [String: () -> Void] = [:]
        for entry in defaultHotkeys { handlers[entry.id] = entry.action }
        DoubleTapShortcutCenter.shared.setHandlers(handlers)

        // 按默认表顺序恢复绑定，保证同修饰键冲突时“先者优先”的行为稳定
        for entry in defaultHotkeys {
            guard let modifier = doubleTapModifier(for: entry.id) else { continue }
            if !DoubleTapShortcutCenter.shared.bind(actionID: entry.id, modifier: modifier) {
                Log.warn("Shortcut", "\(entry.title)：双按监听注册失败")
            }
        }
    }

    /// 保存是唯一应用入口；任何注册失败都保留原绑定与持久值。
    static func applyShortcuts(_ values: [String: ShortcutBinding]) -> String? {
        let entries = shortcutSettingsEntries
        let selected = entries.filter { values[$0.id] != nil }
        let center = DoubleTapShortcutCenter.shared
        var doubleBindings = center.bindings
        var definitions: [ShortcutDefinition] = []
        var affected = Set(selected.map(\.id))
        for entry in selected {
            let value = values[entry.id]!
            if value.trigger == .combination && value.keyCode == nil { return "\(entry.title)：请录制组合键或选择未绑定" }
            if entry.id == "colorpicker" {
                affected.formUnion(["colorPicker", "tool.colorpicker"])
                doubleBindings.removeValue(forKey: "colorPicker")
            }
            doubleBindings[entry.id] = value.trigger == .doubleTap ? value.doubleTap : nil
            if value.trigger == .combination, let keyCode = value.keyCode {
                definitions.append(ShortcutDefinition(id: entry.id, title: entry.title,
                                                       keyCode: keyCode, modifiers: value.modifiers,
                                                       handler: entry.action))
            }
        }
        var modifierOwners: [String: String] = [:]
        for entry in entries {
            guard let modifier = doubleBindings[entry.id] else { continue }
            if let owner = modifierOwners[modifier.rawValue] {
                return "\(entry.title)：双按 \(modifier.display) 与「\(owner)」冲突"
            }
            modifierOwners[modifier.rawValue] = entry.title
        }
        if let entry = entries.first(where: { doubleBindings[$0.id] != nil }), !center.prepareMonitoring() {
            return "\(entry.title)：双按监听注册失败"
        }
        if let reason = ShortcutManager.shared.replaceBindings(definitions, removing: affected) {
            center.cancelPreparedMonitoring()
            return reason
        }
        let enabledDoubleTap = selected.contains {
            doubleBindings[$0.id] != nil && center.bindings[$0.id] == nil
        }
        center.replaceBindings(doubleBindings, orderedIDs: defaultHotkeys.map(\.id))
        var combinations = Preferences.shared.value("shortcuts.bindings", default: [String: [UInt32]]())
        var doubles = Preferences.shared.value(doubleTapBindingsKey, default: [String: String]())
        var tools = Preferences.shared.value("toolbox.toolShortcuts", default: [String: [Int]]())
        for entry in selected {
            let value = values[entry.id]!
            if entry.id.hasPrefix("tool.") {
                let toolID = String(entry.id.dropFirst(5))
                tools[toolID] = value.keyCode.map { [Int($0), Int(value.modifiers)] }
            } else {
                combinations[entry.id] = value.keyCode.map { [$0, value.modifiers] } ?? []
                doubles[entry.id] = value.trigger == .doubleTap ? value.doubleTap.rawValue : nil
            }
            if entry.id == "colorpicker" {
                combinations.removeValue(forKey: "colorPicker")
                doubles.removeValue(forKey: "colorPicker")
                tools.removeValue(forKey: "colorpicker")
            }
        }
        Preferences.shared.set("shortcuts.bindings", combinations)
        Preferences.shared.set(doubleTapBindingsKey, doubles)
        Preferences.shared.set("toolbox.toolShortcuts", tools)
        if enabledDoubleTap { presentDoubleTapCompatibilityTipIfNeeded() }
        return nil
    }

    /// 原版兼容性提示（Double-tap shortcut compatibility warning），仅在缺少辅助功能权限且首次开启时出现
    private static func presentDoubleTapCompatibilityTipIfNeeded() {
        guard !DoubleTapShortcutCenter.accessibilityTrusted else { return }
        if Preferences.shared.value(doubleTapTipSeenKey, default: false) { return }
        Preferences.shared.set(doubleTapTipSeenKey, true)
        DoubleTapTipWindowController.shared.show()
    }

    static func shortcutBinding(for id: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        let id = id == "colorPicker" ? "colorpicker" : id
        if id.hasPrefix("tool.") { return ToolShortcutStore.binding(for: String(id.dropFirst(5))) }
        let saved = Preferences.shared.value("shortcuts.bindings", default: [String: [UInt32]]())
        if let pair = saved[id] {
            // 2026-11-25（二轮复核）：历史导出可能是 1 元素数组，直接 [1] 会启动即崩
            return pair.count >= 2 ? (pair[0], pair[1]) : nil
        }
        if id == "colorpicker" {
            if let binding = ToolShortcutStore.binding(for: id) { return binding }
            if let pair = saved["colorPicker"] { // 2026-11-25（二轮复核）：历史导出可能是 1 元素数组，直接 [1] 会启动即崩
            return pair.count >= 2 ? (pair[0], pair[1]) : nil }
        }
        guard let entry = defaultHotkeys.first(where: { $0.id == id }), let keyCode = entry.keyCode else { return nil }
        return (keyCode, entry.modifiers)
    }

    // MARK: 截图翻译会话（screenshotTranslate 热键 → 截图 OCR → TranslationToolSession）

    /// 截图翻译会话挂起标志（事件接线处一次性消费）
    private static let screenshotTranslateLock = NSLock()
    private static var screenshotTranslatePending = false

    /// 热键触发：激活一次性翻译会话并启动截图 OCR；OCR 文本产出后在事件接线处自动翻译
    private static var screenshotTranslateReset: DispatchWorkItem?

    private static func beginScreenshotTranslate() {
        screenshotTranslateLock.lock()
        screenshotTranslatePending = true
        screenshotTranslateLock.unlock()
        // 2026-11-25（二轮复核 medium）：取消截图、截图失败、OCR 无文字时这个标志
        // 会永久挂起 → 下一次任意来源的 OCR（如 ⇧⌥O）被误判成截图翻译会话，
        // 静默翻译并弹「截图翻译完成」。30 秒后自动复位。
        let reset = DispatchWorkItem {
            screenshotTranslateLock.lock()
            screenshotTranslatePending = false
            screenshotTranslateLock.unlock()
        }
        screenshotTranslateReset?.cancel()
        screenshotTranslateReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: reset)
        ScreenshotManager.shared.captureAndOCR()
    }

    /// 取出挂起标志（一次性消费）；非挂起态返回 false
    private static func takeScreenshotTranslatePending() -> Bool {
        screenshotTranslateLock.lock(); defer { screenshotTranslateLock.unlock() }
        guard screenshotTranslatePending else { return false }
        screenshotTranslatePending = false
        screenshotTranslateReset?.cancel()
        screenshotTranslateReset = nil
        return true
    }

    // MARK: 划词翻译（translateSelection 热键）

    private static var selectionTranslationTask: Task<Void, Never>?
    private static var selectionActionTask: Task<Void, Never>?

    /// 翻译一段文本并把译文以工具产出回流剪贴板历史（is_generated_by_tool=1，与摘要回写同模式）
    @discardableResult
    private static func translateAndIngest(_ text: String, successTip: String) -> Task<Void, Never> {
        Task { @MainActor in
            do {
                let result = try await TranslationToolSession.shared.complete(text)
                try Task.checkCancellation()
                guard await ClipboardManager.shared.ingestToolOutput(text: result, sourceToolKeyword: "AI翻译") != nil else {
                    Toast.show("翻译已完成，但写入剪贴板历史失败", icon: "exclamationmark.triangle", isWarning: true)
                    return
                }
                Toast.show(successTip, icon: "character.book.closed")
            } catch {
                if !error.isLLMCancellation {
                    Toast.show(error.localizedDescription, icon: "exclamationmark.triangle", isWarning: true)
                }
            }
        }
    }

    private static func runTranslateSelection() {
        runSelectionAction(.translate)
    }

    struct SelectionFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    typealias SelectionResult = Result<String, SelectionFailure>

    /// v292（2026-11-24 性能第二轮 A2）：选区读取的共享实现。
    /// - application: 岛与命令面板触发时捕获的前台应用，后台读取时避免 Kitnest 激活后读错前台；
    ///   nil = 沿用原语义读当前前台。
    /// - messagingTimeout: 单次 AX IPC 等待上限（秒）；岛与命令面板用 0.25，划词用 1.2。
    static func readSelection(in application: NSRunningApplication?,
                              messagingTimeout: Float?) -> SelectionResult {
        func failure(_ message: String) -> SelectionResult { .failure(SelectionFailure(message: message)) }
        guard AXIsProcessTrusted() else {
            return failure("缺少辅助功能权限：请在系统设置 → 隐私与安全性 → 辅助功能中允许 Kitnest")
        }
        guard let application = application ?? NSWorkspace.shared.frontmostApplication else {
            return failure("没有可读取选区的前台应用")
        }
        guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return failure("当前前台是 Kitnest：请先在目标应用选中文字，再调用命令面板或划词快捷键")
        }
        let name = application.localizedName ?? "前台应用"
        func axFailure(_ status: AXError) -> SelectionResult {
            switch status {
            case .apiDisabled: return failure("辅助功能访问被禁用：请在系统设置中允许 Kitnest")
            case .attributeUnsupported, .notImplemented: return failure("\(name) 不提供可读取的选区")
            case .noValue: return failure("\(name) 没有选中文字")
            default: return failure("无法读取 \(name) 的选区（辅助功能错误 \(status.rawValue)）")
            }
        }
        let app = AXUIElementCreateApplication(application.processIdentifier)
        // v292 A2：限制单次 AX 跨进程等待，避免目标应用无响应时整条调用链卡满系统默认超时。
        if let messagingTimeout { AXUIElementSetMessagingTimeout(app, messagingTimeout) }
        var value: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value)
        guard focusStatus == .success else { return axFailure(focusStatus) }
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return failure("\(name) 不提供可读取的焦点元素")
        }
        let focused = value as! AXUIElement
        var subrole: CFTypeRef?
        let roleStatus = AXUIElementCopyAttributeValue(focused, kAXSubroleAttribute as CFString, &subrole)
        if roleStatus == .success, subrole as? String == kAXSecureTextFieldSubrole {
            return failure("密码字段不允许读取选中文字")
        }
        if roleStatus != .success && roleStatus != .attributeUnsupported && roleStatus != .noValue {
            return axFailure(roleStatus)
        }
        var selection: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(focused, kAXSelectedTextAttribute as CFString, &selection)
        guard status == .success else { return axFailure(status) }
        guard let text = selection as? String else { return failure("\(name) 不提供文本选区") }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failure("\(name) 没有选中文字")
        }
        return .success(text)
    }

    /// v292 A2：捕获「触发时」的前台应用（纯本地查询，不触发任何 AX IPC）。
    /// 岛展开用它把选区读取的上下文固定下来；后台读取时即使 Kitnest 已上屏也不会读错前台。
    static func frontmostForSelection() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return app
    }

    static func runSelectionAction(_ action: AISummaryAction, selection: SelectionResult? = nil) {
        let application = selection == nil ? NSWorkspace.shared.frontmostApplication : nil
        Task { @MainActor in
            selectionActionTask?.cancel()
            let task = Task { @MainActor in
                // 取消可跳过尚未开始的读取；已启动的 detached AX IPC 每次最多等1.2秒，迟到结果不发布。
                guard !Task.isCancelled else { return }
                let selected: SelectionResult
                if let selection {
                    selected = selection
                } else if let application {
                    selected = await Task.detached(priority: .userInitiated) {
                        readSelection(in: application, messagingTimeout: 1.2)
                    }.value
                } else {
                    selected = await Task.detached(priority: .userInitiated) {
                        let message = AXIsProcessTrusted()
                            ? "没有可读取选区的前台应用"
                            : "缺少辅助功能权限：请在系统设置 → 隐私与安全性 → 辅助功能中允许 Kitnest"
                        return SelectionResult.failure(SelectionFailure(message: message))
                    }.value
                }
                guard !Task.isCancelled else { return }
                selectionActionTask = nil

                switch selected {
                case .failure(let error):
                    Toast.show(error.message, icon: action.systemImage, isWarning: true)
                case .success(let text):
                    selectionTranslationTask?.cancel()
                    selectionTranslationTask = nil
                    if action == .translate {
                        ToolRunnerWindowController.shared.stopAIRequest()
                        selectionTranslationTask = translateAndIngest(text, successTip: "划词翻译完成，译文已写入剪贴板")
                    } else {
                        ToolRunnerWindowController.shared.show(toolID: action.toolID, autoRun: true, input: text)
                    }
                }
            }
            selectionActionTask = task
        }
    }
}
