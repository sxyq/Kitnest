# 存储关窗、布局、命中与快照只读交付

交付对象：27。主协调附收教程消费者证据。源码职责保持 Storage；Capture 手动识码旧包继续由27整合。

工作树：`/Volumes/Lexar/Project/kitnest-performance`

读取树版本：`8daf1e6f6c12d09926a8b63b7bd3dae73f1e22d7`。
实际文件版本：
- `DiskIndex.swift`：`c41755c3fbe6678f7e617f0b247e62073e6d98df`。
- `StorageManagerWindow.swift`、`StorageTreemap.swift`、`StorageVoronoi.swift`：`e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56`。
- 教程消费者 `ScreenshotManager.swift`：读取基点 `74cfaeb46642793f2a952bc3b36bba3f45b38fca`，沿工作树既有识码包读取；本附件的 OCR 消费函数不属于那个包的修改处。
- `QuickTutorialController.swift`：`8daf1e6f6c12d09926a8b63b7bd3dae73f1e22d7`。A 原阅读版为 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`；本次使用实际读取的 getter、通知消费者和完成函数。

源码实际完整 diff：空，`+0/-0`。Storage 工作区与暂存区均无差异。本交付只新增此 work 文件。

## 一、存储结论及调用关系

本次关窗、GeometryReader 反馈、命中计算、快照持有的源码范围已有对应实现，保留当前源码。

1. `StorageManagerWindowController.windowWillClose(_:)` 先发布 `.storageWindowWillClose`，再调用 `DiskLayoutStore.shared.suspend()`、`DiskIndexStore.shared.unload()`。
2. 根视图收到关窗通知后置 `isWindowVisible = false`，将 `directoryHistory` 与 `detailNode` 变为 `navigationReference`。真实目录去掉 children；聚合目录只递归保留成员引用；所有引用都会令 `foldedCategorySummary = nil`。
3. `DiskNode.foldedCategorySummary` 实际包含 `[DiskDataCategory]`；每项的 `pathBytes` 为 `[DiskDataPath]?`。这部分逐路径数据已在上述出口移除，不会因导航记录继续保留。Scanner 折叠节点的生成点为 `DiskIndex.swift:629–637`；类型与汇总实现为 `204–314`。
4. `DiskLayoutStore.suspend()` 沿既有 generation、pending 和缓存清理规则退场。已经开始的有限后台布局可计算到完成；主线程接收处核对当前活动状态与 requestGeneration，过期结果不进入当前布局。后台闭包持有的请求节点随该工作结束释放。
5. `DiskIndexStore.unload()` 沿既有扫描取消、快照及派生缓存释放路径退场；后台缓存装载与扫描的主线程完成路径受当前生命周期状态约束。既有缓存读取/布局开始后的剩余工作，与重新发布快照分开判断。
6. 重开沿 `show(autoScan:drill:openAgent:)`、`.storageWindowDidShow`、`loadIfNeeded()` 恢复；索引 revision 改变后，`handleIndexRevisionChange()` 将导航引用重新解析到现有快照。展示聚合沿原成员更新；真实目录按 path 从当前 root 查找。

导航数组中的 DiskNode 是值，children 与分类路径数组可共享底层存储。引用个数不能直接相乘当作树的副本个数。当前出口同时去掉 children 和分类路径数据；本包没有发现需要追加的长期整树持有出口。

## 二、布局反馈与命中依据

- `StorageManagerRootView.body` 的 `GeometryReader` 位于 `if isWindowVisible` 内。
- header 实测反馈只在 `isWindowVisible && measured > 1 && abs(measured - headerHeight) > 0.5` 时写回；`HeaderHeightKey.reduce` 取最大高度。关窗归零及细小高度波动不会继续触发该状态写入。
- `StorageSwipeRegion.updateNSView(_:context:)` 更新既有几何与回调；`SwipeView.refreshHitPathIfNeeded()` 要求正尺寸，且 bounds 或 geometry 实际变化后才重算路径。
- 命中区域继续沿既有共享曲面几何与路径入口；布局、裁剪、悬停压感和触控板入口保持现有职责。悬停更新继续使用既有延迟工作项及 onDisappear 取消。
- revision 订阅与 `handleIndexRevisionChange()` 的可见性条件避免隐藏窗口重新执行当前页面的布局恢复。

### 本包完整源码键

路径均相对 `apps/FrsetNext/Sources/Features/Monitor/Storage/`，@ 为当前源码声明行。属性按原 getter 键列出。

| 文件 | 所属类型 | 完整签名/属性键 | 行 |
| --- | --- | --- | --- |
| StorageManagerWindow.swift | StorageManagerWindowController | public func windowWillClose(_ notification: Notification) | 54 |
| StorageManagerWindow.swift | StorageManagerWindowController | public func show(autoScan: Bool = false, drill: String? = nil, openAgent: Bool = false) | 60 |
| StorageManagerWindow.swift | StorageSwipeRegion | func makeNSView(context: Context) -> SwipeView | 157 |
| StorageManagerWindow.swift | StorageSwipeRegion | func updateNSView(_ nsView: SwipeView, context: Context) | 161 |
| StorageManagerWindow.swift | StorageSwipeRegion.SwipeView | func refreshHitPathIfNeeded() | 220 |
| StorageManagerWindow.swift | HeaderHeightKey | static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) | 312 |
| StorageManagerWindow.swift | HeaderHeightMeter | var body: some View | 318 |
| StorageManagerWindow.swift | StorageManagerRootView | private var stack: [DiskNode] | 340 |
| StorageManagerWindow.swift | StorageManagerRootView | private var currentNode: DiskNode? | 353 |
| StorageManagerWindow.swift | StorageManagerRootView | private func handleIndexRevisionChange() | 455 |
| StorageManagerWindow.swift | StorageManagerRootView | var body: some View | 508 |
| StorageManagerWindow.swift | StorageManagerRootView | private func navigationReference(_ node: DiskNode) -> DiskNode | 1142 |
| StorageManagerWindow.swift | StorageManagerRootView | private func refreshedNavigationNode(_ node: DiskNode) -> DiskNode? | 1150 |
| StorageManagerWindow.swift | StorageManagerRootView | private func navigate(to path: [DiskNode], origin: UnitPoint? = nil) | 1171 |
| StorageManagerWindow.swift | StorageManagerRootView | private func navigateHistory(by direction: Int) | 1183 |
| StorageTreemap.swift | DiskLayoutStore | func resume() | 195 |
| StorageTreemap.swift | DiskLayoutStore | func suspend() | 198 |
| StorageTreemap.swift | DiskLayoutStore | func layout(for node: DiskNode, size: CGSize, freeSpace: Int64?, indexRevision: Int, contentTopRatio: CGFloat, geometry: StorageSurfaceGeometry) -> [DiskTile] | 211 |
| StorageTreemap.swift | DiskLayoutStore | private func startLayout(_ request: Request) | 247 |
| StorageTreemap.swift | DiskLayoutStore | private func storeLayout(key: Key, nodeID: String, value: [DiskTile]) | 275 |
| DiskIndex.swift | DiskIndexStore | private func currentState() -> (snapshot: DiskIndexSnapshot?, revision: Int) | 707 |
| DiskIndex.swift | DiskIndexStore | func loadIfNeeded() | 725 |
| DiskIndex.swift | DiskIndexStore | func unload() | 744 |
| DiskIndex.swift | DiskIndexStore | func reloadFromCache(autoScanIfMissing: Bool = false) | 757 |
| DiskIndex.swift | DiskIndexStore | func rescan() | 832 |
| DiskIndex.swift | DiskIndexStore | func cancelScan() | 866 |
| DiskIndex.swift | DiskIndexStore | func candidates() -> [CleanupCandidate] | 930 |
| DiskIndex.swift | DiskIndexStore | func largestDirectories() -> [DiskNode] | 964 |

辅助数据类型为 `StorageBodyLayout`（StorageManagerWindow.swift:108）、`DiskDataCategory` 及其 Accumulator（DiskIndex.swift:204–314）。本表为本次真实阅读覆盖的消费者键，不以整模块完成替代剩余键。

### 当前关键函数原文

`StorageManagerWindowController.windowWillClose(_:)`：
```swift
    public func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .storageWindowWillClose, object: notification.object)
        DiskLayoutStore.shared.suspend()
        DiskIndexStore.shared.unload()
    }
```

`StorageManagerRootView.navigationReference(_:)`：
```swift
    private func navigationReference(_ node: DiskNode) -> DiskNode {
        var reference = node
        reference.children = node.isAggregate ? node.children.map(navigationReference) : []
        reference.foldedCategorySummary = nil
        return reference
    }
```

`StorageManagerRootView.refreshedNavigationNode(_:)`：
```swift
    private func refreshedNavigationNode(_ node: DiskNode) -> DiskNode? {
        if let current = DiskIndexStore.findNode(store.snapshot?.root, path: node.path) { return current }
        guard node.isAggregate else { return nil }
        if node.path.hasPrefix("disk-files:") {
            let path = String(node.path.dropFirst("disk-files:".count))
            guard let parent = DiskIndexStore.findNode(store.snapshot?.root, path: path), parent.ownSize > 0 else { return nil }
            var current = node
            current.size = parent.ownSize
            current.ownSize = parent.ownSize
            return current
        }
        var current = node
        current.children = node.children.compactMap { refreshedNavigationNode($0) }
            .sorted { $0.size > $1.size }
        current.size = current.ownSize + current.children.reduce(Int64(0)) { $0 + $1.size }
        guard !current.children.isEmpty else { return nil }
        current.foldedCount = current.children.count
        current.name = "其他 \(current.children.count) 项"
        return current
    }
```

## 三、补交 A：教程 isScreenshotActive 的真实消费者

### 源码键及执行时序

| 文件 | 所属类型 | 完整签名/属性键 | 行 |
| --- | --- | --- | --- |
| Features/Onboarding/QuickTutorialController.swift | QuickTutorialController | var isScreenshotActive: Bool | 188 |
| 同上 | QuickTutorialController | private init() | 52 |
| 同上 | QuickTutorialController | func status(_ task: QuickTutorial) -> QuickTutorialStatus | 93 |
| 同上 | QuickTutorialController | private func complete(_ task: QuickTutorial, message: String) | 342 |
| 同上 | QuickTutorialController | private func setStep(_ step: Int, for task: QuickTutorial) | 351 |
| Features/Capture/Screenshot/ScreenshotManager.swift | ScreenshotManager | public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL, encodedPNG: Data? = nil) | 1098 |
| 同上 | ScreenshotManager | public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false) | 1409 |
| 同上 | ScreenshotManager | private func cancelCapture(reason: String) | 770 |

getter 的项目唯一直接读取点在 `ScreenshotManager.recognize(imageData:autoTranslate:forceWindow:inline:)` 的结果窗条件（当前1451）。它在截图识码返回之后读取，而非选区开始时读取。

识码入口先取消上一 recognitionTask 并记录 captureGeneration；本次后台识码与发布闭包显式为 `Task { @MainActor ... }`。await 返回后先核对取消与 generation，满足条件才写入 ocrText、历史及结果事件。prepareCaptureSession 沿 cancelCapture 推进 generation 并取消旧任务；旧任务在发布前的条件处退出。方法与 getter 本身不带全局 Actor 注解，消费者的该次读取在上述 MainActor 闭包内。

当前定位：
- `Task { @MainActor`：ScreenshotManager.swift:1415
- `self.ocrText = text`：ScreenshotManager.swift:1426
- `.tutorialScreenshotOCRCompleted`：ScreenshotManager.swift:1434
- `CaptureOCRNotify.isSilent`：ScreenshotManager.swift:1445
- `if !inline`：ScreenshotManager.swift:1450
- `QuickTutorialController.shared.isScreenshotActive`：ScreenshotManager.swift:1451

### 确定的顺序问题

同时满足以下已有代码条件时，教程想强制结果窗的分支失效：

1. 已选截图教程，状态 inProgress、step >= 2，OCR 的 historyPath 与教程 capturePath 相同，教程 observer 已注册。
2. OCR text 非空。
3. 通过 apply 的 .ocr 分支或 recognize(imageData:) 默认参数路径进入，inline、forceWindow、autoTranslate 均为 false。
4. `ocrShowResultWindow == false`，`CaptureOCRNotify.isSilent == false`。

1409 的消费者先 post `.tutorialScreenshotOCRCompleted`。注册在 main 的 observer 调用 complete，同步把状态写成 completed 并将 step 设为3；完成文案已称结果显示在窗口中。post 返回后才求值 isScreenshotActive，状态已非 inProgress，getter 返回 false，结果窗条件整体为 false。

Apple Notification Programming Topics 的 Notification Centers 原文：
> A notification center delivers notifications to observers synchronously.

原文位置：
```text
https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/Notifications/Articles/NotificationCenters.html
```
该段说明 post 返回前 observer 已处理通知。本次只读取公开文档与现有源码。

### 建议差异：归 Capture 作者处理

当前此项源码差异为零；以下为建议 `+2/-1`，与本包实际 diff 分开。将教程状态在完成通知之前保存为局部值，结果窗判定使用该值；静默模式、普通结果窗偏好、翻译及显式 forceWindow 维持现有规则。

```diff
--- a/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
@@ -1433,2 +1433,3 @@
                 if !text.isEmpty {
+                    let tutorialActive = QuickTutorialController.shared.isScreenshotActive
                     NotificationCenter.default.post(name: .tutorialScreenshotOCRCompleted, object: nil,
@@ -1451 +1452 @@
-                        || QuickTutorialController.shared.isScreenshotActive,
+                        || tutorialActive,
```

### 消费者与发布当前完整原文

getter：
```swift
    var isScreenshotActive: Bool {
        selected == .screenshot && status(.screenshot) == .inProgress && step(.screenshot) >= 1
    }
```

注册通知的完整 init：
```swift
    private init() {
        selected = defaults.string(forKey: selectionKey).flatMap(QuickTutorial.init(rawValue:))
        observers = [
            NotificationCenter.default.addObserver(forName: .tutorialScreenshotCaptured, object: nil, queue: .main) { [weak self] note in
                guard let self, self.selected == .screenshot, self.status(.screenshot) == .inProgress,
                      self.step(.screenshot) == 1,
                      let path = note.userInfo?["path"] as? String,
                      path != self.defaults.string(forKey: self.key(.screenshot, "capturePath")) else { return }
                self.defaults.set(path, forKey: self.key(.screenshot, "capturePath"))
                self.setStep(2, for: .screenshot)
                self.message = "截图已暂存。请在操作条选择「复制」或「识字」。"
            },
            NotificationCenter.default.addObserver(forName: .tutorialScreenshotCopied, object: nil, queue: .main) { [weak self] note in
                guard let self, self.selected == .screenshot, self.step(.screenshot) >= 2,
                      note.userInfo?["path"] as? String == self.defaults.string(forKey: self.key(.screenshot, "capturePath")) else { return }
                self.complete(.screenshot, message: "截图已复制到系统剪贴板，可以回到原应用粘贴。")
            },
            NotificationCenter.default.addObserver(forName: .tutorialScreenshotOCRCompleted, object: nil, queue: .main) { [weak self] note in
                guard let self, self.selected == .screenshot, self.step(.screenshot) >= 2,
                      note.userInfo?["path"] as? String == self.defaults.string(forKey: self.key(.screenshot, "capturePath")) else { return }
                let result = CaptureOCRNotify.isSilent
                    ? "识别文字已复制到系统剪贴板；通知中也会显示结果。"
                    : "识别文字已显示在 Kitnest 的结果窗口中。"
                self.complete(.screenshot, message: result)
            },
            NotificationCenter.default.addObserver(forName: .tutorialFileTransferCompleted, object: nil, queue: .main) { [weak self] note in
                guard let self, self.selected == .transfer, self.step(.transfer) >= 2,
                      let paths = note.userInfo?["paths"] as? [String],
                      let target = self.defaults.string(forKey: self.key(.transfer, "targetPath")),
                      paths.contains(target) else { return }
                self.complete(.transfer, message: "已由所选发送方式确认传输。暂存副本位于本地中转目录。")
            }
        ]
        resumeTracking()
    }
```

status、complete、setStep：
```swift
    func status(_ task: QuickTutorial) -> QuickTutorialStatus {
        QuickTutorialStatus(rawValue: defaults.integer(forKey: key(task, "status"))) ?? .notStarted
    }

    private func complete(_ task: QuickTutorial, message: String) {
        defaults.set(QuickTutorialStatus.completed.rawValue, forKey: key(task, "status"))
        defaults.set(WelcomeWindowController.onboardingVersion,
                     forKey: Preferences.Keys.onboardingWelcomeSeenVersion)
        setStep(3, for: task)
        self.message = message
        Toast.show(message, icon: "checkmark.circle.fill")
    }

    private func setStep(_ step: Int, for task: QuickTutorial) {
        defaults.set(step, forKey: key(task, "step"))
        objectWillChange.send()
    }
```

直接 .ocr 动作入口：
```swift
    public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL,
                      encodedPNG: Data? = nil) {
        switch action {
        case .save:
            // 屏幕级反馈（2026-10-18 用户实障「截图后没有提示」）：
            // 此前保存分支只写 statusMessage，而该字段只在主面板的截图页里渲染，
            // 用户按 ⌥S 截完图时面板是关着的 → 落盘成功却没有任何可见确认。
            // 原版对应文案 Saved Successfully（zh-Hans「已保存」）。
            Toast.show("已保存", icon: "checkmark.circle.fill")
            statusMessage = "已保存到 \(url.lastPathComponent)"
        case .clipboard:
            guard copyToPasteboard(image, encodedPNG: encodedPNG ?? ImageProcessor.pngData(image)) else { return }
            Toast.show("截图已复制", icon: "checkmark.circle.fill")   // spec 13 §4：截图复制场景
            statusMessage = "已复制到剪贴板"
        case .ocr:
            if let encodedPNG {
                recognize(imageData: encodedPNG)
            } else {
                recognize(image)
            }
        case .pin:
            PinnedScreenshotManager.shared.show(image: image)
            Toast.show("已钉在屏幕上", icon: "pin.fill")
            statusMessage = "已钉在屏幕上"
        case .screenTranslate:
            // 钉回原选区位置（无选区上下文时 nil → 贴图默认错位平铺）
            ScreenTranslator.run(image: image, pinOrigin: lastSelectionAppKit.isNull ? nil : lastSelectionAppKit.origin)
        case .annotate:
            AnnotationEditorController.shared.open(image: image)
        case .beautify:
            BeautifyController.shared.show(image: image)
        }
    }
```

完整识码消费者：
```swift
    public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false) {
        recognitionTask?.cancel()
        let generation = captureGeneration
        let historyPath = lastHistoryPath
        isRecognizing = true
        statusMessage = nil
        recognitionTask = Task { @MainActor in
            defer {
                if !Task.isCancelled, generation == self.captureGeneration {
                    self.isRecognizing = false
                    self.recognitionTask = nil
                }
            }
            guard !Task.isCancelled, generation == self.captureGeneration else { return }
            do {
                let text = try await OCRService.shared.recognizeText(imageData: imageData, quality: .thorough)
                guard !Task.isCancelled, generation == self.captureGeneration else { return }
                self.ocrText = text
                self.statusMessage = text.isEmpty ? CaptureError.noText.errorDescription : nil
                // spec 13 §4：未读取到文字场景（0x10000d45c，空识别结果分支）
                if text.isEmpty {
                    Toast.show("未读取到文字", icon: "exclamationmark.circle.fill")
                    HapticService.shared.perform(.operationFailed)
                }
                if !text.isEmpty {
                    NotificationCenter.default.post(name: .tutorialScreenshotOCRCompleted, object: nil,
                                                    userInfo: ["path": historyPath ?? ""])
                    HapticService.shared.perform(.ocr)
                    CaptureEventBus.onTextRecognized?(text)
                    // v130（SnowShot 对齐）②：OCR 文本回填截图历史（历史窗可按文本搜索）
                    if let p = historyPath {
                        CaptureHistoryStore.shared.updateOCR(path: p, text: text)
                    }
                    // 弹出「原文对照 + 识别文本」结果窗（B5）
                    // v264：静默模式 —— 只弹一条 N 秒的提示，不打断连续识别；
                    // 文本同时写进剪贴板，用户可以直接粘贴。
                    if CaptureOCRNotify.isSilent, !forceWindow, !autoTranslate, !inline {
                        self.copyOCRText()
                        CaptureOCRNotify.show(text: text)
                        return
                    }
                    if !inline, forceWindow || self.ocrShowResultWindow || autoTranslate
                        || QuickTutorialController.shared.isScreenshotActive,
                       let cg = ScreenshotOCRDirectImageStore.shared.image(for: imageData) {
                        ScreenshotOCRWindowController.shared.show(sourceImage: cg, imageData: imageData,
                                                                  text: text, autoTranslate: autoTranslate)
                    }
                }
            } catch {
                guard !Task.isCancelled, generation == self.captureGeneration,
                      !error.isLLMCancellation else { return }
                Toast.show("文字识别失败", icon: "exclamationmark.circle.fill")   // spec 13 §4：OCR 失败场景
                HapticService.shared.perform(.operationFailed)
                self.statusMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                Log.error("Capture", "OCR 失败: \(error.localizedDescription)")
            }
        }
    }
```

取消及代次推进出口，复用此前完整阅读：
```swift
    private func cancelCapture(reason: String) {
        let cancelledGeneration = captureGeneration
        captureGeneration += 1
        Log.info("Capture", "截图会话取消：reason=\(reason) generation=\(cancelledGeneration)")
        // 抓帧还没结束就取消：终止在跑的 screencapture，别让它把下一轮的窗口服务抢走
        snapshotTask?.cancel()
        snapshotTask = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        qrRecognitionTask?.cancel()
        qrRecognitionTask = nil
        isRecognizing = false
        _ = ScreenSnapshot.beginEpoch(reason: "cancel-\(reason)-generation-\(cancelledGeneration)")
        closeOverlays()
        isCapturing = false
        finishCaptureSession()
    }
```

## 四、原实机 TODO 保留字段

- 关窗及快速重开：旧扫描/装载/布局完成时点、快照实际释放时点与当前窗口状态。
- 内存：实际事件时刻的运行版本、分配栈、仍存对象及驻留变化；约2GB事件与本链的现场关联仍待取得。
- 曲面：尺寸与 header 高度变化后的可见轮廓/命中一致性，压感回弹和触控板原行为。
- 教程条件路径：关闭常规结果窗、非静默、教程识码后结果窗分支的实际行为。

本包为源码阅读交付，实机字段沿原 TODO；不标行为 VERIFIED。源码差异为零，不产生新增 FIXED 项。后续由27按原记录整合。

