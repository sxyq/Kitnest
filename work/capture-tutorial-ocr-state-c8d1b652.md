# 截图教程 OCR 状态顺序稳定包

交付27。状态：FIXED。源码停止修改，交27整合共享资料及 Git。

源码文件：
`apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift`

实际读取与修改基点：
`c8d1b6529defe59c62d69c120e724d2db84cb6c2`。

实际差异：单文件 `+6/-3`。修改函数：
`ScreenshotManager | public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false)`
声明1409；修改前完整体1409–1466，修改后完整体1409–1469。

消费者阅读版：
`QuickTutorialController.swift` 的 `8daf1e6f6c12d09926a8b63b7bd3dae73f1e22d7`；
截图动作与取消出口沿上述 ScreenshotManager 文件基点。

## 原因及最小改动

OCR 非空结果发布后，原实现先发出 `.tutorialScreenshotOCRCompleted`。main 上的教程 observer 同步执行 complete，状态变为 completed。原结果窗分支随后再读 `isScreenshotActive`，得到 false。

在原通知处保存局部 `tutorialActive`：
- 仅 active 的截图教程发送完成事件，沿用 historyPath 字段；消费者保留 selected、step 和 capturePath 条件。
- 结果窗使用通知前的同一局部值，不受同步完成回调改变状态的影响。
- 原 `Task { @MainActor ... }`、recognitionTask 取消、captureGeneration 及 await 前后与 catch/defer 的取消条件保持。
- 静默分支、inline、forceWindow、autoTranslate、正常结果窗偏好和图片获取入口沿原代码。

QuickTutorialController 的 getter、通知消费者与完成函数为只读消费者；此次源码边界只有 ScreenshotManager。

## 完整实际 diff

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift b/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
index 656d2af4..1fdac3a0 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
@@ -1431,8 +1431,11 @@ public final class ScreenshotManager: ObservableObject {
                     HapticService.shared.perform(.operationFailed)
                 }
                 if !text.isEmpty {
-                    NotificationCenter.default.post(name: .tutorialScreenshotOCRCompleted, object: nil,
-                                                    userInfo: ["path": historyPath ?? ""])
+                    let tutorialActive = QuickTutorialController.shared.isScreenshotActive
+                    if tutorialActive {
+                        NotificationCenter.default.post(name: .tutorialScreenshotOCRCompleted, object: nil,
+                                                        userInfo: ["path": historyPath ?? ""])
+                    }
                     HapticService.shared.perform(.ocr)
                     CaptureEventBus.onTextRecognized?(text)
                     // v130（SnowShot 对齐）②：OCR 文本回填截图历史（历史窗可按文本搜索）
@@ -1448,7 +1451,7 @@ public final class ScreenshotManager: ObservableObject {
                         return
                     }
                     if !inline, forceWindow || self.ocrShowResultWindow || autoTranslate
-                        || QuickTutorialController.shared.isScreenshotActive,
+                        || tutorialActive,
                        let cg = ScreenshotOCRDirectImageStore.shared.image(for: imageData) {
                         ScreenshotOCRWindowController.shared.show(sourceImage: cg, imageData: imageData,
                                                                   text: text, autoTranslate: autoTranslate)
```

## 修改前完整函数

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

## 修改后完整函数

中断前已从源码完整读回，恢复后实际差异与该读回相同，沿用有效结果。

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
                    let tutorialActive = QuickTutorialController.shared.isScreenshotActive
                    if tutorialActive {
                        NotificationCenter.default.post(name: .tutorialScreenshotOCRCompleted, object: nil,
                                                        userInfo: ["path": historyPath ?? ""])
                    }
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
                        || tutorialActive,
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

## 必要消费者完整键及原文

| 文件 | 所属类型 | 完整键 | 行 |
| --- | --- | --- | --- |
| ScreenshotManager.swift | ScreenshotManager | public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL, encodedPNG: Data? = nil) | 1098–1130 |
| ScreenshotManager.swift | ScreenshotManager | private func cancelCapture(reason: String) | 770–786 |
| QuickTutorialController.swift | QuickTutorialController | private init() | 52–86 |
| QuickTutorialController.swift | QuickTutorialController | func status(_ task: QuickTutorial) -> QuickTutorialStatus | 93–95 |
| QuickTutorialController.swift | QuickTutorialController | var isScreenshotActive: Bool | 188–190 |
| QuickTutorialController.swift | QuickTutorialController | private func complete(_ task: QuickTutorial, message: String) | 342–349 |
| QuickTutorialController.swift | QuickTutorialController | private func setStep(_ step: Int, for task: QuickTutorial) | 351–354 |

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

取消及代次推进出口：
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

## 存储交付与后续入口

存储四入口无源码差异的完整证据：
`/Volumes/Lexar/Project/kitnest-performance/work/storage-window-lifecycle-8daf1e6f.md`。
该包第三节保留旧阅读状态及建议，本 FIXED 包替代其中的建议处理状态。

原实机 TODO：关闭常规结果窗、非静默模式的教程识码；普通识码事件筛选；任务取消与代次失效后的发布；inline/翻译/forceWindow 原行为。实机及性能状态沿原 TODO，源码状态 FIXED。

后续沿既有 Capture 真正未读键继续；选区独立成图、长图单槽发布/清槽/画布、3次抓帧失败及手动识码取消旧包沿27已接收结果。

