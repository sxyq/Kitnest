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

## 既有现场补充：STATUS 生产函数原记录与定位

本节补充2026-12-04既有现场关联。包首 ScreenshotManager 修改基点、FIXED 状态及原实际 diff 保持原记录；本节引用两个已经完整审阅的生产函数，不新增源码改动项。

### 实际完整键与阅读版本

两函数均定义在 `apps/FrsetNext/Sources/Core/Runtime/LogArchive.swift`，所属类型均为 `LogArchive`，没有分文件定义。

| 原CSV完整文件键 | owner | signature | 实际完整体行段 | 原审阅版本/状态 |
| --- | --- | --- | --- | --- |
| Core/Runtime/LogArchive.swift | LogArchive | private func appendStatus() | 272–278 | 70030300 / REVIEWED_OK |
| Core/Runtime/LogArchive.swift | LogArchive | public static func footprintMB() -> Double | 281–290 | 70030300 / REVIEWED_OK |

原记录逐条定位：

- `docs/00-总览/数据表/函数审查记录.csv:103`：appendStatus，review_note 原文“60s 一次拼 footprint/线程数/uptime 写一条 STATUS；诊断频度，保留。”
- 同文件 `:108`：footprintMB，review_note 原文“proc_pid_rusage 读 phys_footprint（与活动监视器同口径）；诊断用系统调用，保留。”
- `docs/00-总览/数据表/函数审阅台账.csv:129`：appendStatus，KEEP，原证据“2026-11-20：60秒后台回调读取当前进程内存线程和系统运行时长，统一以STATUS标签追加到当天日志”。
- 同文件 `:130`：footprintMB，KEEP，原证据“2026-11-20：停顿日志和周期状态共用proc_pid_rusage当前进程物理内存读取，沿原失败返回0”。
- `docs/00-总览/数据表/FrsetNext-函数清单.csv:271–272`：两行对应上述完整签名，声明行272/281，完整体行数7/10，reviewed_revision 均为 `70030300`。

本次沿前轮完整源码读取的实际文件版本为 `cc463efb53513bd522486d161a2791285464855d`；该值来自该文件最后一次提交及当时文件差异结果。原CSV的 `70030300` 保留原字段，不改成当前树提交，也不将其补猜为完整提交号。

### 线程与生产时机

此前已读的 `LogArchive.public func start()` 内，98–106行创建 `DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))`，以 `deadline: .now() + 60, repeating: 60` 调度；事件闭包在 autoreleasepool 内调用 appendStatus。appendStatus 同步读取 footprintMB、threadCount 和 `ProcessInfo.processInfo.systemUptime`，以 INFO/STATUS 写入当天日志。

footprintMB 的完整已读体使用 `proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, ...)`，返回 `Double(info.ri_phys_footprint) / 1024.0 / 1024.0`，失败返回0。日志单位文本为MB，数值按MiB换算并由 `%.0f` 取整；uptime 是系统运行秒数。STATUS行自身没有PID或UUID字段，进程关联另用下面原报告和已读元信息，不从每行日志补猜这些字段。

原日志绝对路径：
`/Users/sunyiyang/Library/Application Support/FrsetNext/logs/2026-12-02.log`

| 原日志行 | 时间（UTC+08:00） | 原字段 |
| --- | --- | --- |
| 237 | 2026-12-02 01:26:18.665 | footprint=216MB threads=18 uptime=266201s |
| 258 | 2026-12-02 01:27:18.662 | footprint=293MB threads=23 uptime=266261s |
| 291 | 2026-12-02 01:28:18.663 | footprint=252MB threads=20 uptime=266321s |
| 294 | 2026-12-02 01:29:18.663 | footprint=252MB threads=25 uptime=266381s |

### 本次已读原报告与进程定位

安装进程路径为 `/Applications/Kitnest.app/Contents/MacOS/Kitnest`，PID4116、PPID1，内核元信息启动时刻 `2026-12-01T16:39:17.373262+08:00`。2026-12-04只读元信息仍返回该路径与启动时刻。安装plist为 `com.sxyq.frsetnext`、`1.0.0 (1)`；下面两份报告的UUID均为 `6348E03C-994F-39A9-BA6A-9896FF39E8B4`。安装包精确Git提交仍未知。

1. `/Library/Logs/DiagnosticReports/Kitnest_2026-12-02-022810_sunyiyangdeMacBook-Air.diag`

   - 1–2行：`2026-12-01 16:39:17.546 +0800` 至 `2026-12-02 02:28:08.675 +0800`。
   - 12–20行：安装路径、`1.0.0 (1)`、PID4116；72行为上述UUID。
   - 22–29行：Event=`disk writes`、Action taken=`none`；2147.49MB为35331秒内file-backed dirty累计写入。
   - 82行独立Footprint字段：13.88MB→274.39MB、max326.88MB；84–85行为该采样段 `2026-12-01 16:39:18.561 +0800` 至 `2026-12-02 02:26:04.676 +0800`。
2. `/Library/Logs/DiagnosticReports/Retired/JetsamEvent-2026-12-03-022347.ips`

   - 报告date=`2026-12-03 02:23:47.84 +0800`，incident=`59179650-92A5-442D-B4F9-99EA9A3D722B`。
   - Kitnest项PID4116、uuid为上述UUID、states=[active]；largestProcess=codex。
   - pageSize=16384，rpages=20996、lifetimeMax=57025，分别换算328.0625MiB和891.015625MiB，保留原字段语义。

此前峰值记录的具体sample路径及头字段：

| 原文件绝对路径 | Date/Time（UTC+08:00） | Physical footprint / peak |
| --- | --- | --- |
| /Users/sunyiyang/Library/Application Support/FrsetNext/logs/hang-003507-1.txt | 2026-12-02 00:35:10.070 | 224.1M / 517.3M |
| /Users/sunyiyang/Library/Application Support/FrsetNext/logs/hang-095944-1.txt | 2026-12-02 09:59:44.880 | 491.1M / 696.8M |
| /Users/sunyiyang/Library/Application Support/FrsetNext/logs/hang-123748-1.txt | 2026-12-03 12:37:50.100 | 297.5M / 891.0M |

三份sample头的2、6、12、13、18、19行分别给进程PID、版本、采样时间、启动时间、当前footprint和峰值；均为Kitnest[4116]、1.0.0(1)、Launch Time=2026-12-01 16:39:17.373+0800。

### 沿原TODO保留的缺少字段

约2GB观察的确切时间、PID、指标名及原报告；峰值时Capture请求/图像/provider对象标识、分配栈、字节及释放时点；用户所述App退出的时刻、PID、terminationReason/terminationStatus或信号；安装包精确Git提交。持图与释放链复用原Capture模块文档，本节不重写旧源码包或填写新的现场归因。完成本节后停止写入本包，交27维护共享文档与Git。

## OCRHelper 图像绑定与录屏生效属性（三个原CSV键）

本节只补原CSV三个 NOT_REVIEWED 键。实际源码读取版：`OCRHelper/main.swift` 为 `e7facb517cd3fc10a446030a855c7101454bc111`；`Features/Recording/ScreenRecorder.swift` 为 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`。直接消费者：`PPOCROCREmote.swift`、`PPOCROCR.swift` 与 `ScreenRecorder.swift` 同为 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`；`OCRRefiner.swift` 为 `bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f`；`OCRService.swift` 为 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`。

已逐行核对原CSV：三行 `complexity=1,review_status=NOT_REVIEWED`，`perf_priority,reviewed_revision,review_note,action,measurement,perf_issue,review2,review3` 均为空；其余原字段逐键保留如下。下述结论来自源码读取，实机行为与驻留字节沿原TODO。

### `OCRHelper/main.swift` 的 `image`

原CSV完整键：`module=OCRHelper,file=OCRHelper/main.swift,owner=-,kind=let,name=image,signature=let image,has_body=1,property_kind=stored_closure,accessors=init,line=64,lines=8,feature_id=OCRHELPER,doc_path=docs/20-源码实现/README.md`。CSV 的 `kind=let` 是顶层脚本绑定，不是函数；`property_kind=stored_closure` 是表记录字段，不改变其实际语义。

声明原键为64–71；连同前一行 provider 条件的完整 guard 为63–71：

```swift
guard let provider = CGDataProvider(data: pixels as CFData),
      let image = CGImage(width: width, height: height,
                          bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                          space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil,
                          shouldInterpolate: false, intent: .defaultIntent) else {
    fail(4, "无法从像素重建图像")
}
```

真实入口链为 `OCRService.recognizeObservations(image:quality:)` 的 `.thorough` 分支创建 `Task.detached` → `multiPassSync` → `OCRRefinerRegistry.active` → `LocalOCRRefiner.refine` → `OCRService.refineWithPPOCR` → `PPOCROCREmote.recognize(image:boxes:)` 同步写 `frame.raw` 并启动一次性 `FrsetOCRHelper` → helper 顶层读取完整 `raw`、拆出 `pixels` 并创建 `provider` / `image`。`.fast` 分支仅走 Vision `singlePass`，不进入本地 PP-OCR。构建脚本将此 `main.swift` 与 `PPOCROCR.swift` 编为 helper。

`raw` 是 FOCR1 头及全幅像素数据的 `Data`；62行 `pixels = raw.subdata(in: pixelStart..<(pixelStart + expected))` 生成覆盖 `width * height * 4` 字节的数据值，provider/image 承接该值。本机SDK根为 `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`；`System/Library/Frameworks/Foundation.framework/Headers/NSData.h:175–180` 原文为“Returns a new data object containing the data object's bytes that fall within the limits specified by a given range.”，`System/Library/Frameworks/CoreGraphics.framework/Headers/CGDataProvider.h:151–155` 为“Create a direct-access data provider which reads from `data'.”。这两处声明确定数据范围和提供者输入；底层物理页面是否共享、同时驻留字节尚无分配记录。

同SDK的 `System/Library/Frameworks/CoreGraphics.framework/Headers/CGImage.h:165–170` 明确写道：“The resulting image retains a reference to the original image, so you may release the original image after calling this function.”。所以 `crop` 保留 `image` 的像素来源，不能按裁剪宽高计底层存储；provider、image、crop 的引用也不分别计作像素副本。完整原图在 helper 逐行处理期间本来就必须存活，最终由 helper `exit(0)` 或 `fail` 的 `exit(code)` 结束生命周期。

执行在一次性helper进程的顶层同步脚本中，不在主App的MainActor。thorough 分支的 `withTaskCancellationHandler` 取消 detached task；父侧 `PPOCROCREmote.recognize(image:boxes:)` 轮询任务取消，终止 helper、等待退出并清理临时目录。helper 内图像绑定没有独立取消入口；正常结果经 stdout 的JSON回传，原图不跨进程返回。

### `OCRHelper/main.swift` 的 `crop`

原CSV完整键：`module=OCRHelper,file=OCRHelper/main.swift,owner=-,kind=let,name=crop,signature=let crop,has_body=1,property_kind=stored_closure,accessors=init,line=99,lines=5,feature_id=OCRHELPER,doc_path=docs/20-源码实现/README.md`。它是 `for box in boxes` 内的 guard 条件绑定；CSV 的 `stored_closure/init` 未准确表达该绑定的语法类别。完整消费循环90–106：

```swift
for box in boxes {
    guard box.count >= 4 else {
        results.append(NSNull())
        continue
    }
    let rect = CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
        .integral
        .intersection(bounds)
    guard rect.width >= 4, rect.height >= 4,
          let crop = image.cropping(to: rect),
          let result = PPOCROCR.shared.recognize(line: crop) else {
        results.append(NSNull())
        continue
    }
    recognised += 1
    results.append(["text": result.text, "confidence": result.confidence])
}
```

框先取整数并裁到 `bounds`；crop 立即同步传入 `PPOCROCR.shared.recognize(line:)`，结果仅存文本和置信度。crop 的作用域截止本轮循环，无跨行、跨请求持有。`PPOCROCR.recognize(line:)` 调 `makeInput(from:)` 将裁图绘入固定小高度的 RGBA 缓冲并转为 Float 输入，推理结果由 `defer { FSPPOCRFree(raw) }` 释放；返回值没有图像。该循环的取消归属沿上一节父进程终止helper的路径。

两绑定的判断为保留现实现：helper需要全图逐行处理，局部crop未长期逃逸。62行的 `raw.subdata` 是明确的全幅数据创建点；仅凭上述SDK声明不将其登记为额外物理像素副本缺陷。约2GB现场的分配与生命周期关联沿原缺少字段。

### `RecordingPipeline.effectiveCameraEnabled`

原CSV完整键：`module=Recording,file=Features/Recording/ScreenRecorder.swift,owner=-,kind=var,name=effectiveCameraEnabled,signature=private var effectiveCameraEnabled: Bool,has_body=1,property_kind=computed,accessors=get|set,line=57,lines=4,feature_id=RECORDING,doc_path=docs/20-源码实现/Features/Recording/模块说明.md`。实际owner为 `RecordingPipeline`（32行起）；完整属性体（57–60）：

```swift
private var effectiveCameraEnabled: Bool {
    get { effectiveLock.lock(); defer { effectiveLock.unlock() }; return effectiveCameraValue }
    set { effectiveLock.lock(); effectiveCameraValue = newValue; effectiveLock.unlock() }
}
```

初始化以 `options.cameraEnabled` 写入 backing value。`ScreenRecorder.start(options:)` 在 `@MainActor` 创建 pipeline 后调用 `startCamera()`；设备/输入、输出、`startRunning` 三个失败分支均通过 setter 发布 `false`。`SCStream` 将视频回调投到 `kitnest.recording.stream` 的 `sampleQueue`；`handleVideo` getter 决定是否直接 append 原 sampleBuffer，或进入合成，并再次以 getter 决定是否取 camera buffer。摄像头回调在 `kitnest.recording.camera` 队列用独立 `cameraLock` 更新 `latestCamera`。停止时先停止 SCStream，再由 `finish()` 停设备并排空 sampleQueue，最后 `ScreenRecorder.stop()` 释放 pipeline。布尔 getter/setter 均持同一 `effectiveLock`，跨主线程与采样队列访问已同步；相机像素由另一锁保护，源码未见此属性的新增缺陷。

### 当前唯一未提交的 `LongScreenshotCoordinator.swift` 差异归属

已由原代理记录确认：这是本原代理 `01a23a24-f13f-7a41-ba6c-7335d7039f0a` 已实施且已形成稳定包的 `+1/-0`，状态 FIXED。此前“归属未知”的判断由以下原始执行记录补齐。

原记录绝对路径：`/Users/sunyiyang/.codex/archived_sessions/rollout-2026-12-03T12-23-49-01a23a24-f13f-7a41-ba6c-7335d7039f0a.jsonl`。

- 第3682行：`2026-12-04 01:10:32.299 +08:00`，原 `apply_patch` 请求精确指向本文件及本函数，只增加当前这一行；call_id=`call_eX5Ubied8w6K11R9ukL23e0C`。
- 第3686行：同次工具结果 `Script completed`，补丁返回 `{}`，没有报错。
- 第3690行是完整回读请求；第3693行在 `2026-12-04 01:11:38.625 +08:00` 返回完整正式入口、`startSession`、`handleSessionFinished`、实际 `+1/-0` diff，并返回当时读取树 `656f1143beea1aa66c3379b06d12673643b30c26`。此值是原树版本，不替换文件版本。
- 第3717行是原稳定包对象 `captureHoldAndLongStartStablePacket`；第3720行是其完整工具输出，明确记录 `readVersion=656f1143beea1aa66c3379b06d12673643b30c26 + 本作者工作区一行`、状态FIXED及源码停写。

当前文件已提交基点为 `4cd76a96589aa3d9178d702ea87a0d4c58f0fd42`（2026-12-03 09:10:59 +08:00）；本轮只读diff仍为同一行 `+1/-0`。原CSV完整键为 `module=Capture,file=Features/Capture/LongScreenshot/LongScreenshotCoordinator.swift,owner=LongScreenshotCoordinator,kind=func,name=startSession,signature=private func startSession(appKit: CGRect, displayID: CGDirectDisplayID),has_body=1,property_kind=,accessors=,line=222,lines=44,complexity=3,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。原CSV的 `reviewed_revision=81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` 对应既有回调审阅记录，保留其历史含义；本次补的是该行新增判断的原作者与执行来源。

原最小实际差异：

```diff
     private func startSession(appKit: CGRect, displayID: CGDirectDisplayID) {
+        guard session == nil else { return }
         // AppKit 全局（左下原点）→ CG 全局（主屏左上原点）
```

原因与消费者沿原包：`beginFromLastSelection() -> Bool` 在创建 MainActor Task 前判断session，等待权限后仅判Task取消；两个启动Task可能都在创建前见到nil，恢复时先后覆盖会话。同步创建点复用现有单会话条件，拒绝覆盖。原完整回读范围为 `commitSelection(rect:window:)` 185–202、`beginFromLastSelection() -> Bool` 207–219、`startSession` 修改前222–264/修改后222–265、`handleSessionFinished(state:image:dropped:)` 282–321；`beginDemoSession` 和 `runLiveCardCheck` 的同步调用前已有相同判断。源码继续停写，交27整合；重复入口、资源收尾及性能保留原实机TODO。

### 原玻璃、存储与教程稳定证据的准确载体

- 玻璃小包完整原文：上述原代理JSONL第3390行，`glassFinalEvidence`，时间 `2026-12-04 00:27:34.627 +08:00`。范围为IslandMaterialHost.updateNSView、IslandMaterialView初始化/applyMaterial/applyTint/applyGeometry/layout、IslandController.surfaceAnimation/surfaceDidChange、IslandPanel.performKeyEquivalent及FloatingClipboardDeskView.content/footer；searchBar/categoryBar复用原81e1ec93证据。原读取版本主段74cfaeb46642793f2a952bc3b36bba3f45b38fca、尾段补齐0e47e7019073719f6d7b8d6f0fe171605a41741c；原包源码diff=0。
- 存储四入口稳定包：`/Volumes/Lexar/Project/kitnest-performance/work/storage-window-lifecycle-8daf1e6f.md`，第一、二节为关窗/后台取消与快照/GeometryReader反馈/命中计算的原完整键与函数证据；读取树为8daf1e6f6c12d09926a8b63b7bd3dae73f1e22d7，原包源码diff=0。
- 教程/识码稳定包：本文件原第1–330行，含原基点、实际diff、修改前后完整函数和必要消费者；原段不改。三个OCRHelper/录制键的新增证据位于本文件第410行开始的新节。

本轮只补以上三个原CSV键及原包来源。原业务源码继续停写；共享表、模块文档与Git由27处理。当前可用工具没有正式send_input，无法产生原27的接收回执；将准确路径与本节留当前线程供主协调转交。

## 本轮Capture指定链的原成果与现行文件对应

本节复用前文完整函数与原稳定包，不替换原阅读基点。`ScreenshotManager.swift` 当前文件提交为 `d8f04049645649318b9118ba5bd5adbb956f6844`；相对包首 `c8d1b6529defe59c62d69c120e724d2db84cb6c2` 的完整实际差异恰为前文 `recognize(imageData:autoTranslate:forceWindow:inline:)` 的 `+6/-3`。`QuickTutorialController.swift` 当前文件版仍为 `8daf1e6f6c12d09926a8b63b7bd3dae73f1e22d7`。所以前文194–330行的getter、同步main通知、complete以及会话取消消费者继续适用：通知前保存tutorialActive，只在该值为true时发教程事件，同一次值也决定结果窗分支，识别Task及generation筛选保持。

相对原持图/长图稳定包的读取树 `656f1143beea1aa66c3379b06d12673643b30c26`，本轮定向文件差异结果如下：

| 实际文件 | 当前文件最后提交 | 原证据复用与现行差异 |
| --- | --- | --- |
| Screenshot/CaptureActionChain.swift | c8d1b6529defe59c62d69c120e724d2db84cb6c2 | 唯一后续差异是qrCode动作改交ScreenshotManager.recognizeQR；动作条currentImage/model.preview、换图覆盖与finishDismissal清引用沿原完整包 |
| Pin/PinWindow.swift | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | 文件差异为空；PinImageView.image及manager.lastImage持同一输入，关闭移除窗口，lastImage按再次钉图语义保留至下一次show覆盖 |
| OCR/ScreenshotOCRWindow.swift | 48e66e62af06c6e39b386794d4f2bf5ea675ffd0 | 文件差异为空；show换sourceImage/imageData、setSourceImage，windowWillClose取消识别/翻译并清window/sourceImage/imageData，沿原完整包 |
| OCR/QRCodeRecognizer.swift | c8d1b6529defe59c62d69c120e724d2db84cb6c2 | 唯一后续差异是run(image:)返回原recognize Task，由manager现有任务槽承接；Vision取消和发布前Task判断沿原完整包 |
| LongScreenshot/LongScreenshotSession.swift | c798d663b50ff996aada21777a98ecf902f5454f | 文件差异为空；enqueuePreview锁内单槽、终态清槽、不再发布；captureTick三次失败收尾及cancel/finish沿原完整包 |
| LongScreenshot/LongScreenshotStitcher.swift | 3387219dc3c05edddea1973ee42b8891d1b0c7cc | 文件差异为空；preview至多尾部500行，canvas最终RGBA临时数组/CGImage缓存沿原完整包，实际并存驻留仍待量测 |
| LongScreenshot/LongScreenshotPreviewWindow.swift | 046e90f6f6d6f216112bc4c0db2109d465d4c5f4 | 文件差异为空；show换窗先close、windowWillClose清window，编码动作持图至回调完成沿原完整包 |

原持图/长图完整包的原文定位仍为上文JSONL第3717/3720行；选区独立成图继续复用已交+8/-6，不另改。LongScreenshotCoordinator当前唯一未提交的一行及原作者来源沿483行起的章节，仍为FIXED且停写，待27独立整合。

本轮读取原CSV得到Capture `has_body=1` 且 `review_status=NOT_REVIEWED` 的键数为0，NEEDS_FIX键数为0；普通存储声明仍保留各原状态，不据此声称Capture全部键完成。此次指定执行链已有完整原证据，无新增源码改动。存储四入口沿原work包，无新审阅。退出和约2GB事件的已有报告、PID/UUID/时间以及明确缺少字段沿本文件341–409行；不重复现场采集，不添加事件归因。


## 本轮识码结果窗同图增量与释放出口（保留原实现）

实际文件：`apps/FrsetNext/Sources/Features/Capture/OCR/ScreenshotOCRWindow.swift`。

读取版本：文件最后提交 `48e66e62af06c6e39b386794d4f2bf5ea675ffd0`（2026-12-03 14:53:50 +0800，`perf(capture): 移除原文视图未消费文本栈`）。本节替换本作者先前误标FIXED的内容；本作者将 `&&` 改为 `||` 的一行已撤回，源码保留原实现。先前投递27返回归档错误，未取得接收结果。

原CSV完整键：`module=Capture,file=Features/Capture/OCR/ScreenshotOCRWindow.swift,owner=ScreenshotOCRWindowController,kind=func,name=show,signature=public func show(sourceImage: CGImage, imageData: Data, text: String, qrPayloads: [String] = [], selectQR: Bool = false, autoTranslate: Bool = false),has_body=1,property_kind=,accessors=,line=658,lines=41,complexity=15,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。原CSV审阅版 `70030300` 保留；本次实际读取版为上述文件提交。

完整签名：

```swift
public func show(sourceImage: CGImage, imageData: Data, text: String,
                 qrPayloads: [String] = [], selectQR: Bool = false,
                 autoTranslate: Bool = false)
```

完整消费者补齐后的结论：同一PNG可以对应不同CGImage对象。`ScreenshotManager.finishRegion` 从PNG独立解码的图交给 `autoDetectQR`；OCRService和 `ScreenshotManager.recognize(imageData:autoTranslate:forceWindow:inline:)` 则经 `ScreenshotOCRDirectImageStore.image(for:)` 20–26 从同一PNG另行解码或取缓存。后者缓存并未接收finishRegion解码的对象。因此图像身份不同且PNG相等，是现有入口的同图增量路径。原 `&&` 使两路结果合并；改成 `||` 后，OCR后到会通过默认空qrPayloads清除二维码，二维码后到会以空text清除OCR并取消结果窗识别/翻译。当前调用者没有同一CGImage搭配另一幅图数据的生产路径，不能据此另立源码缺陷。

本作者撤回的实际差异（方向为本轮临时值恢复原值；最终源码净差异为0）：

```diff
-        let imageChanged = self.sourceImage !== sourceImage || self.imageData != imageData
+        let imageChanged = self.sourceImage !== sourceImage && self.imageData != imageData
```

完整承接链：`apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift` 的 `finishRegion(_:flow:global:mode:detectQR:)` 697–739 在 detached 任务中由选区图编码 PNG，再从 PNG 解码独立 `CGImage`；`autoDetectQR(in:encodedPNG:)` 1496–1508 将同一独立图和 PNG 传入 `ScreenshotOCRWindowController.shared.show`; `apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureActionChain.swift` 83–87、124–131 分别把动作条的识字/识码结果送入 `recognizeShowing`、`recognize`、`recognizeQR`。`show` 668–672 在已有结果窗上刷新源图并清空旧结果；`windowWillClose(_:)` 817–825 取消识别/翻译并释放 `window`、`sourceImage`、`imageData`。

二维码取消与长图链复读结论：`apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift` 的 `cancelCapture(reason:)` 770–786 已取消 `qrRecognitionTask`、清空任务引用并递增 `captureGeneration`；`QRCodeRecognizer.recognize(_:completion:)` 15–34 在 Vision 请求与主线程发布前均判断取消，现无新增缺陷。长图 `LongScreenshotSession.enqueuePreview` 475–494 仅保留一个待发布预览并在终态清槽；`LongScreenshotStitcher.preview` 169–184 从 RGBA 画布尾部最多500行复制独立图；`LongScreenshotPreviewController.show(image:)` 284–381 换图先关旧窗，关窗回调清空控制器引用；`LongScreenshotSession.finish/cancel` 247–301 与三次失败收尾继续停采样、停帧流、丢弃迟到预览。动作条 `finishDismissal()` 383–395 清空 `currentImage` 与预览；钉图仅保留选区独立图，窗口关闭移除窗口，`lastImage` 按既有再次钉图语义保留，不持有整屏 provider。

实际读取的直接消费者版本：`Screenshot/ScreenshotManager.swift` 为 `d8f04049645649318b9118ba5bd5adbb956f6844`，该文件工作区差异为空；`OCR/OCRService.swift` 为 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`。OCR结果在MainActor任务内通过取消和captureGeneration条件后发布；自动二维码回调由QRCodeRecognizer返回主执行器，再以captureGeneration筛选。结果窗自己的重新识别由recognitionGeneration及窗口身份限制，关窗取消任务并递增代次。

完整回读函数（658–698）：

```swift
    public func show(sourceImage: CGImage, imageData: Data, text: String,
                     qrPayloads: [String] = [], selectQR: Bool = false,
                     autoTranslate: Bool = false) {
        let imageChanged = self.sourceImage !== sourceImage && self.imageData != imageData
        self.sourceImage = sourceImage
        self.imageData = imageData
        if imageChanged || !text.isEmpty {
            invalidateRecognition()
            invalidateTranslation()
        }
        if let existing = window {
            if imageChanged { existing.setSourceImage(sourceImage) }
            if imageChanged || !text.isEmpty { existing.setResultText(text) }
            if imageChanged || !qrPayloads.isEmpty { existing.setQRPayloads(qrPayloads) }
            if imageChanged || selectQR { existing.selectQRTab(selectQR) }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if autoTranslate { existing.selectTranslateTab() }
            return
        }
        let win = ScreenshotOCRResultWindow(sourceImage: sourceImage, text: text, qrPayloads: qrPayloads)
        win.delegate = self
        win.onCopy = { [weak self] in self?.copyResult() }
        win.onReRecognize = { [weak self] in self?.reRecognize() }
        win.onTranslate = { [weak self] in self?.translateCurrentText() }
        window = win
        // v166.6（用户：「点击后没有展现识别后的结果」）：
        // **取消「失焦即关」**。这条规则是 v139 为了「点别处要消失」加的，但它把
        // 「用户还没看到」和「用户看完了」当成同一件事 —— OCR 要跑几秒，
        // 这期间窗口一旦被任何东西抢走键盘焦点（切 app、脚本、输入法、系统弹窗），
        // 窗口就在 0.45+1.5 秒内自杀，用户只能看到「点了没反应」。
        // 结果窗是用户主动要看的产物，改成和预览窗一致：留着，直到用户自己关。
        if selectQR { win.selectQRTab(true) }
        win.center()
        // v166.6：**先激活、再成为 key**。反过来的话 app 不在前台时窗口拿不到 key，
        // 立刻触发上面的失焦规则，表现为「识别完了但什么都没弹出来」。
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        if autoTranslate { win.selectTranslateTab() }
        Log.info("Capture", "识别结果窗：已弹出（\(text.count) 字符，imageData=\(imageData.count)B, key=\(win.isKeyWindow), appActive=\(NSApp.isActive)）")
    }
```

原持图和长图成果继续复用前文。`LongScreenshotCoordinator.swift` 原一行已进入提交 `346e5e32`，本轮该文件diff为空；前文“待27整合”是当时状态。小图长期接收者当前收到PNG独立成图；动作条清currentImage/model.preview，识码窗关闭清sourceImage/imageData/window，钉图窗口关闭从manager移除，lastImage按“上次钉图”保留至下一次show覆盖。这些引用不重复计作像素副本。

本节交付：保留原实现，源码净差异0，源码停写。待实机字段沿原TODO：各持图出口后的实际驻留变化、长图画布与最终成图并存峰值、退出及约2GB现场所缺的同一进程/同一时刻分配与存活对象关联。稳定包仍为本文件，由主协调转27整合。

## 持图stored声明消费者增量（2026-12-04）

本节补齐32个原NOT_REVIEWED存储声明的消费者。执行体类别均为类型内stored声明/初始化，无独立函数体；建议状态REVIEWED_OK，源码净差异0。原函数、选区独立成图、同PNG增量与取消包沿前节原版本复用。

原表读取树：`b3d41cfd52d0e4d796bf0549cacfbab064c6442d`。下列是实际源码文件最后提交；本节不替换原各节基点。

| 实际项目相对文件 | 本次源码文件版 | 新增原键数 |
| --- | --- | ---: |
| `apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift` | `0f00f957bfc80946ee0516fb2d7412295f0f78fa` | 2 |
| `apps/FrsetNext/Sources/Features/Capture/OCR/ScreenshotOCRWindow.swift` | `48e66e62af06c6e39b386794d4f2bf5ea675ffd0` | 13 |
| `apps/FrsetNext/Sources/Features/Capture/Pin/PinWindow.swift` | `0f00f957bfc80946ee0516fb2d7412295f0f78fa` | 7 |
| `apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureActionChain.swift` | `c8d1b6529defe59c62d69c120e724d2db84cb6c2` | 10 |

### 完整原键与逐槽消费者

下表各行共同字段：`module=Capture,has_body=0,property_kind=stored,accessors=,lines=0,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；原`review_status=NOT_REVIEWED,reviewed_revision=,review_note=`。逐行file/owner/kind/name/signature/line与共同字段构成完整原键；建议阅读版按上表文件版记录。

| file | owner | kind | name | 原signature | 原line | 消费/覆盖/退场证据 |
| --- | --- | --- | --- | --- | ---: | --- |
| `Features/Capture/OCR/OCRService.swift` | `ScreenshotOCRDirectImageStore` | let | `shared` | `public static let shared` | 11 | 进程期共享缓存根；private init17配置countLimit=12，image(for:)20–26提供命中或解码结果。 |
| `Features/Capture/OCR/OCRService.swift` | `ScreenshotOCRDirectImageStore` | let | `cache` | `private let cache` | 15 | NSData→Box缓存；image22命中取Box.image，24存Box；关窗及取消没有联动清此缓存，条目退出后解除其键和值的持有。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRSourceScrollView` | let | `imageView` | `private let imageView` | 24 | 一次初始化；setImage38–44覆盖image并将同一imageView设为documentView，换图解除该槽对旧NSImage的持有。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRResultWindow` | let | `sourceScroll` | `private let sourceScroll` | 223 | init251–349装入分栏，302传源图；setSourceImage453–455转发换图；随结果窗视图树退场。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | let | `shared` | `public static let shared` | 623 | 长期控制器根；窗口、图像、输入数据和任务各有独立清槽规则。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `window` | `private var window: ScreenshotOCRResultWindow?` | 625 | show658–698复用/赋值；windowWillClose817–826仅在通知对象匹配当前窗时清槽。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `sourceImage` | `private var sourceImage: CGImage?` | 626 | show662覆盖，windowWillClose822置nil；同PNG增量沿原身份不同&&数据不同条件合并。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `imageData` | `private var imageData: Data?` | 627 | show663覆盖，reRecognize780捕获本轮PNG，windowWillClose823置nil；任务输入另有持有。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `isRecognizing` | `private var isRecognizing` | 628 | reRecognize780检查、781置true；invalidateRecognition654置false；Task的785–788仅在同代时收尾。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `recognitionGeneration` | `private var recognitionGeneration` | 629 | invalidateRecognition653递增；reRecognize782保存；792–793及805–807共同筛取消、代次和窗口身份。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `recognitionTask` | `private var recognitionTask: Task<Void, Never>?` | 630 | reRecognize783创建@MainActor、weak-win任务；同代defer787清槽；invalidateRecognition651–652取消并清槽。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `translated` | `private var translated: (source: String, result: String)?` | 632 | translateCurrentText709读文本缓存、728写；invalidateTranslation647清空。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `isTranslating` | `private var isTranslating` | 633 | translateCurrentText703防重入、713置true；invalidateTranslation646复位；同代Task defer719复位。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `translationTask` | `private var translationTask: Task<Void, Never>?` | 634 | translateCurrentText716创建@MainActor、weak-win任务；同代defer720清槽；invalidateTranslation643–644取消并清槽。 |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | var | `translationGeneration` | `private var translationGeneration` | 635 | invalidateTranslation645递增；translateCurrentText715保存；725–727及733–734筛取消、代次和窗口身份。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinImageView` | let | `image` | `let image: CGImage` | 653 | init660–664保存输入，draw677–714消费；PinnedScreenshotContentView继承本类，图随窗口内容视图退场，其他根单列。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | let | `shared` | `public static let shared` | 1563 | 进程期管理器根；windows、lastImage及按键监视器分别按下列规则持有。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | var | `windows` | `private var windows: [PinnedScreenshotWindow]` | 1565 | show1615追加新窗口；windowDidClose1675–1679移除对应窗，closeAll1628–1632关闭并清数组；hideAll保留数组。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | var | `monitor` | `private var monitor: Any?` | 1566 | init1572–1597注册weak-self本地按键回调，deinit1599–1601移除；不按每张图重建。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | var | `activeWindow` | `private weak var activeWindow: PinnedScreenshotWindow?` | 1567 | weak槽；windowDidBecomeKey1670–1673更新，closeActive1663–1666消费；不延长窗口寿命。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | var | `hasHidden` | `private(set) var hasHidden` | 1568 | show1617、hideAll1634–1637、showAll1639–1642及closeAll1631更新；显隐状态不承载图像。 |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | var | `lastImage` | `public private(set) var lastImage: CGImage?` | 1570 | show1616覆盖；repinLast1646–1649将同一CGImage交回show；关窗/closeAll保留供上次钉图，下一次show覆盖。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionChain` | var | `sharedPanel` | `static var sharedPanel: CaptureActionToolbarPanel?` | 242 | @MainActor根槽；warmUp232–236只在nil时创建，present217–227复用；面板常驻，图像由finishDismissal清槽。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | let | `model` | `private let model` | 249 | 初始化一次并交给hostingView；其中preview承接显示图，finishDismissal391清空preview。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | var | `hostingView` | `private var hostingView: NSHostingView<CaptureActionToolbarView>?` | 250 | init256–282安装并在278保存；根视图消费同一model，关闭动作条保留视图树以供复用。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | var | `currentImage` | `private var currentImage: CGImage?` | 251 | present317覆盖，execute430取本轮输入，finishDismissal389置nil。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | var | `currentURL` | `private var currentURL: URL?` | 252 | present318覆盖，execute430取URL，finishDismissal390置nil；本槽保存URL。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | var | `keyMonitor` | `private var keyMonitor: Any?` | 253 | installKeyMonitors405注册weak-self回调，读取当前面板状态；随常驻面板保留。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | var | `onCaptureFinished` | `private var onCaptureFinished: (() -> Void)?` | 254 | present312–316取出旧回调后交接新回调；finishDismissal392–394取走并清槽，由原调用者执行。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | var | `isDismissing` | `private var isDismissing` | 366 | present315复位，dismiss369–370拒绝同轮重复退场，finishDismissal388复位。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureToolbarModel` | var | `preview` | `@Published var preview: NSImage?` | 440 | present319包装输入CGImage，previewSection130–152消费；finishDismissal391置nil。 |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureToolbarModel` | var | `presentToken` | `@Published var presentToken` | 445 | present327及finishDismissal384递增；dismiss371取快照、376比较，旧动画完成块不清新一轮图。 |

### 持有链、取消与最终退场

动作条：`CaptureActionChain.sharedPanel → CaptureActionToolbarPanel → hostingView/model → model.preview`及`currentImage`。`present`覆盖上一轮输入；`dismiss`保存presentToken，动画完成时只处理本轮；`finishDismissal`递增token、orderOut，清currentImage/currentURL/model.preview并取走单次完成回调。`execute`在退场前取出的CGImage/URL由动作完成闭包持有，随后交既有动作入口；该短期交接与常驻面板清槽分别记录。previewSection消费NSImage显示，Retina像素与既有窗口尺寸路径保持。

钉图：`PinnedScreenshotManager.shared.windows → PinnedScreenshotWindow.contentView → PinnedScreenshotContentView: PinImageView → image`。每次show创建一个新钉图；windowDidClose移除对应窗口，closeAll清数组，hideAll仅隐藏并继续持有。activeWindow是weak。另一路`shared.lastImage`按源码1570注释专供“上次钉图”，关窗后仍保留，下一次show覆盖；repinLast把同一个CGImage再交show。多个窗口/lastImage对同一CGImage的引用不按窗口数计为像素副本。

识码结果：`ScreenshotOCRWindowController.shared.window → ScreenshotOCRResultWindow.sourceScroll → ScreenshotOCRSourceScrollView.imageView.image`，控制器另存sourceImage/imageData。setImage覆盖同一NSImageView.image并将该视图设为documentView；没有逐次创建一个新imageView。show沿原`身份不同 && PNG不同`判定换内容；同PNG的OCR/二维码增量保持原结果合并。windowWillClose仅匹配当前窗时失效识别/翻译，并清window/sourceImage/imageData。

重新识别任务捕获本轮PNG Data；翻译任务捕获本轮文本，两者显式在@MainActor任务中发布。invalidate先请求取消并清任务槽/递增各自代次；成功、失败发布均筛Task取消、generation和窗口身份。defer只在同代时清进行中标志及任务槽，旧任务不覆盖新任务状态。控制器清槽与任务输入退场是各自出口：任务/底层原工作结束后才解除各自的输入持有。

关窗之外的根：`ScreenshotOCRDirectImageStore.shared.cache → NSData键 / Box.image`。本轮补读声明11–17和cache的22/24消费点；初始化只配置countLimit=12。源码13为`private final class Box { let image: CGImage; init(_ image: CGImage) { self.image = image } }`，但原CSV没有该行原键，故仅作为持有边、不计入新增32键。该缓存与关窗/取消没有清槽联动，缓存条目退出后解除该条目的键/Box持有；窗口关闭不充当该缓存的释放出口。具体缓存条目与像素驻留、驱逐时机沿原量测TODO，保留现有缓存策略。

同PNG可经finishRegion与DirectImageStore得到不同CGImage对象的原消费者证据继续沿前节。槽数、CGImage身份及NSData引用分别记录，不据它们推算像素副本或现场内存量。

### 原完整执行体复用定位

以下复用原REVIEWED_OK执行体/访问器，只补本节stored声明的调用边。原reviewed_revision保留；本次确认的无差异文件版见前表。原持图/长图完整原文仍沿前文JSONL3717/3720定位。

| file | owner | 完整signature | 原行段 | 原reviewed_revision |
| --- | --- | --- | --- | --- |
| `Features/Capture/Annotation/ImageProcessor.swift` | `ImageProcessor` | `public static func nsImage(_ image: CGImage) -> NSImage` | 72–74 | `70030300` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | `private func invalidateTranslation()` | 642–648 | `70030300` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | `private func invalidateRecognition()` | 650–655 | `70030300` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | `private func translateCurrentText()` | 702–741 | `70030300` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | `private func reRecognize()` | 779–813 | `70030300` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRWindowController` | `public func windowWillClose(_ notification: Notification)` | 817–826 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | `public func show(image: CGImage, at origin: NSPoint? = nil, appearance: PinAppearance = .current) -> Bool` | 1610–1623 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | `public func closeAll()` | 1628–1632 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | `public func hideAll()` | 1634–1637 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | `public func showAll()` | 1639–1642 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | `public func repinLast() -> Bool` | 1646–1649 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotManager` | `@objc private func windowDidClose(_ note: Notification)` | 1675–1679 | `70030300` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionChain` | `public static func perform(id: String, image: CGImage, url: URL)` | 208–211 | `656f1143beea1aa66c3379b06d12673643b30c26+WORKTREE` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | `func present(image: CGImage, url: URL, completion: (() -> Void)? = nil)` | 311–348 | `70030300` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | `func dismiss(completion: (() -> Void)? = nil)` | 368–381 | `70030300` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | `func finishDismissal() -> (() -> Void)?` | 383–395 | `3c4585bd542ccf9a37a0b97ff9b69385c0def999` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionToolbarPanel` | `private func execute(toolID: String)` | 429–434 | `656f1143beea1aa66c3379b06d12673643b30c26+WORKTREE` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRSourceScrollView` | `func setImage(_ image: CGImage)` | 38–44 | `2e6be36205d8703fe19d8bbcfbfccc0dc52129f2+WORKTREE:ocr-unused-text-stack` |
| `Features/Capture/OCR/ScreenshotOCRWindow.swift` | `ScreenshotOCRResultWindow` | `func setSourceImage(_ image: CGImage)` | 453–455 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinImageView` | `init(image: CGImage, frame: NSRect, appearance: PinAppearance)` | 660–664 | `48c5fb11` |
| `Features/Capture/Pin/PinWindow.swift` | `PinImageView` | `override func draw(_ dirtyRect: NSRect)` | 677–714 | `70030300` |
| `Features/Capture/Pin/PinWindow.swift` | `PinnedScreenshotWindow` | `init(image: CGImage, origin: NSPoint, appearance: PinAppearance = .current)` | 1487–1522 | `70030300` |
| `Features/Capture/Screenshot/CaptureActionToolbarView.swift` | `CaptureActionToolbarView` | `private var previewSection: some View` | 130–152 | `b37338950add598839924576672b4f0c1a688370` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionChain` | `static func present(image: CGImage, url: URL, selectionAppKit: CGRect, completion: (() -> Void)? = nil)` | 217–227 | `70030300` |
| `Features/Capture/Screenshot/CaptureActionChain.swift` | `CaptureActionChain` | `public static func warmUp()` | 232–236 | `70030300` |
| `Features/Capture/OCR/OCRService.swift` | `ScreenshotOCRDirectImageStore` | `private init()` | 17–17 | `70030300` |
| `Features/Capture/OCR/OCRService.swift` | `ScreenshotOCRDirectImageStore` | `public func image(for data: Data) -> CGImage?` | 20–26 | `70030300` |

显示消费者的实际文件最后提交：`Screenshot/CaptureActionToolbarView.swift=85571a9b6c7a52d7cd4bc7034c762d6234596bc3`，`Annotation/ImageProcessor.swift=cc463efb53513bd522486d161a2791285464855d`。原上游`Screenshot/ScreenshotManager.swift=d8f04049645649318b9118ba5bd5adbb956f6844`保持；finishRegion/手动识码/autoDetectQR的生产与主执行器发布沿前节。

本增量结论：无新增确定源码缺陷；32个原声明可按本节补REVIEWED_OK。源码净差异0，本包停写；共享CSV/台账/模块文档/Git交Plato整合。实际驻留及任务/缓存退场时间仍沿原量测TODO。



## ScreenshotManager上游stored声明（31原键；2026-12-04只读增量）

本节接续原616–720行；原章节、原源码基点和已交32键不变。当前读取树`de7eb0538df81145594d4399dfad121333a393e3`；原CSV文件最后提交`3a7ddc103d8148296778f4188d9f77c6694ddf62`，读取时该表无工作区差异。原表31键均为NOT_REVIEWED；已有thumbCache闭包键不重复计数。

### 实际源码读取版与范围

| 实际项目相对文件 | 文件最后提交 | 本节用途 |
| --- | --- | --- |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift | d8f04049645649318b9118ba5bd5adbb956f6844 | 31个声明、初始化与字段读写/取消/交接边；工作区差异0 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureSectionView.swift | cb7c2c5b28b0aa78d80074301e6a3bcd8584254e | 状态显示、OCR双向编辑、最近9项、缩略图.task、手动拼接完整入口 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureEventBus.swift | de4c2fc6109e2745004f1a746bbebcc250434946 | CapturedImage92–102完整值类型：仅UUID/URL/Date |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureModule.swift | 261738798ec0e446cc3d20a8cab058cb05594903 | start15启动清理与233–241动作入口；原完整start体复用70030300，仅补字段调用边 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureFileName.swift | c1757a153f384699341cec2b3506016dfa2a8f36 | make47–56、expand78–96中mode参数的展开边 |
| apps/FrsetNext/Sources/Features/Capture/History/CaptureHistoryStore.swift | 7ae562053943a2744860aa7b343aaafd252da70a | updateOCR151–160完整path消费体 |

本次没有新的目录AGENTS：沿路径只有项目根AGENTS.md；已读未变规则/三Skill复用。不执行权限探测、目录清理、抓图、UI、编译或量测。

### 完整原键与逐槽生命周期

共同字段：`module=Capture,file=Features/Capture/Screenshot/ScreenshotManager.swift,has_body=0,property_kind=stored,accessors=,lines=0,complexity=1,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md,review_status=NOT_REVIEWED,reviewed_revision=,review_note=`；其余perf_priority/action/measurement/perf_issue/review2/review3原字段均为空。逐行owner/kind/name/signature/line与共同字段构成实际完整原键。所有行执行体类别均为类型内stored声明/初始化；不当作独立函数。

| owner | kind | name | 原signature | 原line | 初始化、消费、覆盖与出口 |
| --- | --- | --- | --- | ---: | --- |
| `ScreenshotManager` | let | `shared` | `public static let shared` | 13 | 初值ScreenshotManager()；类型静态根。init71–109启动目录扫描/后台权限查询/启动清理；不因截图页退场销毁。 |
| `ScreenshotManager` | var | `recent` | `@Published public private(set) var recent: [CapturedImage]` | 17 | 初值[]；registerCaptured1085–1086、saveStitchedResult1528–1529插入并截60；reloadRecent1323–1326后台扫描回主队列覆盖；commitToSaveDirectory1259–1260替换路径。CapturedImage仅UUID/URL/Date；页面recentGrid166–172取前9项，像素在缩略图视图/缓存另存。 |
| `ScreenshotManager` | var | `isCapturing` | `@Published public private(set) var isCapturing` | 18 | 初值false；beginCapture398置true；提交674/880/922/970、失败461、cancelCapture784复位；handleScreenshotShortcut326决定取消现有覆盖层。是交互状态，不是Task终止或像素释放标志。 |
| `ScreenshotManager` | var | `ocrText` | `@Published public var ocrText: String` | 19 | 初值空串；recognize1426发布本轮文字；copyOCRText1473–1481消费；CaptureSectionView149清空、156双向编辑；关截图页不清单例文字，无CGImage槽。 |
| `ScreenshotManager` | var | `isRecognizing` | `@Published public var isRecognizing` | 20 | 初值false；recognize1413置true，同代且未取消的defer1416–1420复位/清任务；cancelCapture781复位。页面24/140决定文字区与进度指示。 |
| `ScreenshotManager` | var | `statusMessage` | `@Published public var statusMessage: String?` | 21 | 默认nil；recognize1414清空；权限/保存/复制/识别失败及完成覆盖；页面26–30显示，pickAndStitch216/226也在主队列写；保存的是String。 |
| `ScreenshotManager` | var | `hasPermission` | `@Published public private(set) var hasPermission: Bool` | 29 | 初值false；init81–84/refreshPermission168–170后台preflight回主队列更新；probePermissionResult234–245主执行器发布；抓帧明确permissionDenied时置false；ensure262读取、页面20消费。构造没有同步preflight查询。 |
| `ScreenshotManager` | var | `permissionProbed` | `private var permissionProbed` | 31 | 初值false；仅probePermissionResult239/244写true，当前完整文件无读取。权限短路读hasPermission，不读此位；只记录无消费者事实，本包不删状态。 |
| `ScreenshotManager` | var | `permissionProbeTask` | `private var permissionProbeTask: Task<Result<Void, CaptureError>, Never>?` | 33 | 默认nil；probePermissionResult197–230在permissionProbeLock内复用或保存Task，任务defer203–205同锁清槽；等待方233/235/248筛自身取消。截图cancelCapture不取消这个共享探测；探测返回Result<Void,CaptureError>。 |
| `ScreenshotManager` | let | `permissionProbeLock` | `private let permissionProbeLock` | 35 | 初值NSLock()；197/203加锁、205/230解锁，统一覆盖共享permissionProbeTask读/赋值/清槽。既有锁，不新增同步设施。 |
| `ScreenshotManager` | var | `overlays` | `private var overlays: [ScreenshotOverlayWindow]` | 39 | 初值[]；makeOverlay539追加；onCommit/onWindowCommit/onWindowsCommit/onDesktopCommit弱持self/window，onCancel弱持self；closeOverlays798–806先每窗snapshot=nil再removeAll。in-flight prepared/局部snapshot另按所属Task退场，不能把数组清空当全部引用消失。 |
| `ScreenshotManager` | var | `captureGeneration` | `private var captureGeneration` | 40 | 初值0；cancelCapture772递增，新入口prepareCaptureSession759复用取消；snapshotTask与识别/QR发布前比较捕获代次，epoch另由ScreenSnapshot维护。不是图像容器。 |
| `ScreenshotManager` | var | `snapshotTask` | `private var snapshotTask: Task<Void, Never>?` | 42 | 默认nil；startCapture369、beginCapture418、finishRegion705、captureFullScreen818、commitWindow935、commitWindows980替换；cancelCapture775–776 cancel后nil。类型Task<Void,Never>，正常完成并非所有分支都显式nil；不从保留Void任务句柄推断输入图仍驻留。图/PNG/数组在所属闭包及await局部值内的持有，沿原完整体与取消包装记录。 |
| `ScreenshotManager` | var | `recognitionTask` | `private var recognitionTask: Task<Void, Never>?` | 43 | 默认nil；recognize1410取消前任务、1415保存MainActor任务；defer1416–1420只清当前未取消同代任务；cancelCapture777–778取消并nil。本轮imageData/文字/本地historyPath跨await，完成发布条件在1422/1425/1461。另见本节OCR目标path缺陷。 |
| `ScreenshotManager` | var | `qrRecognitionTask` | `private var qrRecognitionTask: Task<Void, Never>?` | 44 | 默认nil；recognizeQR1491–1492与autoDetectQR1499–1500先cancel后替换；自动回调1501核代次后1502清槽，cancelCapture779–780取消并nil；手动run返回Void任务，正常完成不在本类另设清槽。原手动识码取消完整包复用。 |
| `ScreenshotManager` | var | `captureSessionCompletion` | `private var captureSessionCompletion: (() -> Void)?` | 45 | 默认nil；prepareCaptureSession757–760取走旧会话/动作条/新回调，再合并保存；takeCaptureSessionCompletion788–792取走并nil；finishCaptureSession794–796执行；finishRegion748可转交动作条单次完成槽。外部闭包的持有与图槽分别记录。 |
| `ScreenshotManager` | var | `returnApplication` | `private var returnApplication: NSRunningApplication?` | 46 | 默认nil；startCapture368覆盖为当时frontmostApplication；openRecentClipboard336传returnTo。当前文件没有关窗/取消置nil路径，按返回原App用途保留最近NSRunningApplication；不按此对象推断截图像素。 |
| `ScreenshotManager` | let | `pinImageDecodeQueue` | `private let pinImageDecodeQueue` | 55 | 初始化现有串行DispatchQueue(userInitiated)；pin1540–1546只捕获URL后台解码，DispatchQueue.main.async交PinnedScreenshotManager.show；本队列没有截图会话cancel接口，不把独立钉图请求当snapshotTask子任务。 |
| `ScreenshotManager` | var | `pendingFlow` | `private var pendingFlow: PendingFlow` | 61 | 初值.direct(.save)；beginCapture394覆盖；commitRegion681、commitFullScreen877、commitWindow927、commitWindows975先保存本轮值再异步，后续finishRegion用捕获flow，不读新会话覆盖值。 |
| `ScreenshotManager` | var | `lastSelectionAppKit` | `private(set) var lastSelectionAppKit: CGRect` | 63 | 初值.zero；选区680/全屏883/单窗932赋本轮矩形，多窗1023置zero；apply1124及LongScreenshotCoordinator208、动作条134消费坐标。CGRect不持像素；不改Retina/贴图定位。 |
| `ScreenshotManager` | var | `lastHistoryPath` | `private var lastHistoryPath: String?` | 65 | 默认nil；registerCaptured1090、commitToSaveDirectory1261、saveStitchedResult1531更新；copyToPasteboard1303及recognize1412消费。旧文件URL OCR入口没有绑定所选url，见下方确定缺陷HISTORY-OCR-TARGET。 |
| `ScreenshotManager` | var | `currentModeTag` | `private var currentModeTag: String` | 67 | 初值area；beginCapture397/commitRegion675设area，captureFullScreen831/commitFullScreen881设full，单/多窗923/971设window；finishRegion700先保存modeTag。newFileName1276仍读全局值；手动拼接保存未显式long，见下方STITCH-FILENAME-MODE。 |
| `ScreenshotManager` | var | `qrPayloads` | `@Published public private(set) var qrPayloads: [String]` | 69 | 初值[]；autoDetectQR1504覆盖非空结果，1508交识码窗口；未命中提前返回，取消不清该数组；当前文件没有本字段其他读取。原窗口内容/增量合并/关窗生命周期沿616–720节。 |
| `ScreenshotManager` | let | `keyDefaultAction` | `private static let keyDefaultAction` | 114 | 初值capture.defaultAction；defaultAction126–132 getter/setter共用，保存枚举rawValue；静态String无图片。 |
| `ScreenshotManager` | let | `keyOCRResultWindow` | `private static let keyOCRResultWindow` | 116 | 初值capture.ocrShowResultWindow；ocrShowResultWindow135–138 getter/setter共用，默认true；recognize1453参与窗口分流。 |
| `ScreenshotManager` | let | `keyDelaySeconds` | `private static let keyDelaySeconds` | 118 | 初值capture.delaySeconds；delaySeconds121–124 getter/setter共用，默认Int 5；只记录既有延时配置。 |
| `ScreenshotManager` | var | `didRequestScreenRecordingThisLaunch` | `private var didRequestScreenRecordingThisLaunch` | 252 | 初值false；ensure275–277在MainActor段检查并先置true后发系统请求；进程期不复位，与截图会话取消无关。 |
| `ScreenshotManager` | var | `didShowPermissionAlertThisLaunch` | `private var didShowPermissionAlertThisLaunch` | 253 | 初值false；ensure279–284同一MainActor段先置true后调用showPermissionAlert；后续明确拒绝走已有Toast。未在本次分析执行UI。 |
| `ScreenListBox` | let | `screens` | `let screens: [NSScreen]` | 550 | ScreenListBox.init551保存orderedScreens结果；streamScreenSnapshots568创建局部box，590/593/610/623/626取NSScreen；结构化group638–640退场后不存入单例。该数组元素是NSScreen，不是CGImage结果数组。 |
| `ScreenshotManager` | var | `stagingCleanupScheduled` | `private var stagingCleanupScheduled` | 1162 | 初值false；scheduleStagingCleanup1166–1167主线程合并投递；utility闭包仅捕获目录/weak self，1174回主队列复位；窗口关闭不取消既有目录维护。 |
| `ScreenshotManager` | var | `stagingLaunchCleanupDone` | `private static var stagingLaunchCleanupDone` | 1180 | 初值false；cleanupStagingAtLaunch1182–1183只置true一次，1184–1190异步目录清理；CaptureModule.start15与init90消费，不构造像素图。 |

thumbCache原键不新增：`private let thumbCache: NSCache<NSURL, NSImage>`，49+6，stored_closure/init；原REVIEWED_OK与阅读版`eee3a91d125d7ecda415a754ddce778ff9f97b37`保留。原成本/个数限额是驱逐策略，非实际驻留量。

### 调用/取消/像素持有的边界

类本身没有@MainActor注解；源码11约定公开UI方法从主线程调用。state初始化在单例构造发生，init的目录扫描和preflight转后台再回主队列；识别/冻结/成图发布各沿现有MainActor Task及generation条件，权限共享句柄另由原NSLock覆盖。不能把注释约定扩大成整个类型的编译期Actor隔离。

上游整屏图的明确根为`overlays → window.overlayView.snapshot`；makeOverlay519–538的提交回调弱持manager/window，取消转cancelCapture。closeOverlays804先置snapshot=nil再806清数组。streamScreenSnapshots中的collected/prepared及提交前保存的局部snapshot另有本轮Task作用域；结构化子任务/原后台工作结束后才沿各自出口退场。cancel请求、代次失效、清句柄和底层工作结束分别记录。

finishRegion697–751沿原已交独立成图实现，编码/解码/写盘在detached，MainActor的snapshotTask等待并核取消/代次；迟到文件按原路径删除，失败执行原finishCaptureSession。只把独立图交下游；动作条/钉图/结果窗的长期根沿原616–720节，不重开持图修复。

recent的元素仅元数据，不存CGImage/NSImage/Data。CaptureSectionView257–277的RecentCaptureThumbnail另存@Stored NSImage，读取同一thumbCache或await loadThumbnail；loadThumbnail的1371–1376取消包装拒绝取消后的入缓存。视图@Stored槽与缓存是另外的所有者；本节不把它们新增为已闭合键，也不据引用数或句柄数推导像素副本/约2GB。

returnApplication当前没有关窗清槽，保留最近来源App对象供openRecentClipboard；lastSelectionAppKit仅CGRect。permissionProbed为仅赋值的布尔状态，当前无读者；本节不把它当权限判定的一部分，也不扩展为额外清理改动。

以下是复用的原完整执行体/访问器版本，非把当前树替换成原阅读版：

| owner | 完整原signature | 原line+lines | 原状态/阅读版 |
| --- | --- | --- | --- |
| ScreenshotManager | `init()` | 71+39 | REVIEWED_OK / `49cd59ed` |
| ScreenshotManager | `public var delaySeconds: Int` | 121+4 | REVIEWED_OK / `b37338950add598839924576672b4f0c1a688370` |
| ScreenshotManager | `public var defaultAction: CaptureDefaultAction` | 126+7 | REVIEWED_OK / `b37338950add598839924576672b4f0c1a688370` |
| ScreenshotManager | `public var ocrShowResultWindow: Bool` | 135+4 | REVIEWED_OK / `b37338950add598839924576672b4f0c1a688370` |
| ScreenshotManager | `private func probePermissionResult() async -> Result<Void, CaptureError>?` | 194+56 | REVIEWED_OK / `3c4585bd542ccf9a37a0b97ff9b69385c0def999` |
| ScreenshotManager | `private func prepareCaptureSession(completion: (() -> Void)? = nil)` | 753+10 | REVIEWED_OK / `656f1143beea1aa66c3379b06d12673643b30c26+WORKTREE` |
| ScreenshotManager | `private func cancelCapture(reason: String)` | 770+17 | REVIEWED_OK / `c8d1b6529defe59c62d69c120e724d2db84cb6c2` |
| ScreenshotManager | `private func takeCaptureSessionCompletion() -> (() -> Void)?` | 788+5 | REVIEWED_OK / `49cd59ed` |
| ScreenshotManager | `private func finishCaptureSession()` | 794+3 | REVIEWED_OK / `49cd59ed` |
| ScreenshotManager | `private func closeOverlays()` | 798+10 | FIXED / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenshotManager | `public func reloadRecent()` | 1318+11 | REVIEWED_OK / `fc97675a+wt` |
| ScreenshotManager | `public func loadThumbnail(for url: URL, maxSide: CGFloat = 240) async -> NSImage?` | 1358+24 | REVIEWED_OK / `70030300` |
| ScreenshotManager | `public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false)` | 1409+61 | FIXED / `c8d1b6529defe59c62d69c120e724d2db84cb6c2+WORKTREE:CAPTURE-TUTORIAL` |
| ScreenshotManager | `public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL?` | 1517+21 | NEEDS_MEASUREMENT / `eac9a874+wt` |

### 确定消费者缺陷一：STITCH-FILENAME-MODE（待分配源码作者）

完整原函数键：`module=Capture,file=Features/Capture/Screenshot/ScreenshotManager.swift,owner=ScreenshotManager,kind=func,name=saveStitchedResult,signature=public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL?,has_body=1,property_kind=,accessors=,line=1517,lines=21,complexity=4,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。原表状态NEEDS_MEASUREMENT、原阅读版`eac9a874+wt`及落盘量测TODO保留；本次实际源码文件版为上表d8f04049。

唯一直接调用：`CaptureSectionView.private func pickAndStitch()`，原199+32、原FIXED/`eac9a874+wt`。199–230完整体确认：用户选多张已有图片，218–220在后台拼接/PNG编码，221–224回主队列调用saveStitchedResult；入口没有创建截图会话或设置currentModeTag。

当前完整保存体：
```swift
    public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL? {
        guard let data = pngData else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        guard let url = savePNG(data, pixelSize: CGSize(width: image.width, height: image.height)) else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        recent.insert(CapturedImage(url: url, createdAt: Date()), at: 0)
        if recent.count > 60 { recent = Array(recent.prefix(60)) }
        CaptureHistoryStore.shared.record(url: url, mode: "long")   // v130②：长截图入历史
        lastHistoryPath = url.path
        CaptureEventBus.onImageCaptured?(url, data)
        let total = overlaps.reduce(0, +)
        statusMessage = "长截图已保存（重叠 \(total) 像素）"
        HapticService.shared.perform(.screenshot)
        return url
    }
```

真实链：`pickAndStitch224 → saveStitchedResult1523 → savePNG1146–1148 → writePNG1218–1220 → newFileName1275–1277 → CaptureFileName.make47–56 → expand90/94–95`。make参数文档45明确允许long；expand把mode原样替换{mode}。全文件currentModeTag只有area/full/window写入，没有long；保存后1530历史却明确mode="long"。

可直接定论的条件：模板含{mode}，使用手动拼接入口；新实例以area或上次截图的window/full命名，历史记录为long。无需性能数据。此问题只涉及文件名标签，与像素持有和现场内存量分开。

最小处理点：只在既有saveStitchedResult的1523行改用项目已有静态writePNG，文件名由现有CaptureFileName.make显式mode="long"生成；不改共享currentModeTag、PNG编码、保留数量、历史、事件或触感。下列仅为建议差异，尚未应用：
```diff
-        guard let url = savePNG(data, pixelSize: CGSize(width: image.width, height: image.height)) else {
+        guard let url = Self.writePNG(data, to: saveDirectory,
+                                     fileName: CaptureFileName.make(
+                                        pixelSize: CGSize(width: image.width, height: image.height), mode: "long")) else {
```

### 确定消费者缺陷二：HISTORY-OCR-TARGET（待分配源码作者）

完整原入口键：`module=Capture,file=Features/Capture/Screenshot/ScreenshotManager.swift,owner=ScreenshotManager,kind=func,name=apply,signature=public func apply(_ action: CaptureDefaultAction, to url: URL),has_body=1,property_kind=,accessors=,line=1133,lines=8,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；原FIXED/`20261128`仅记录钉图后台解码改动。本次实际文件版d8f04049，未把旧FIXED当新消费者证据。

图像重载完整原键同module/file/owner/kind/name，`signature=public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL, encodedPNG: Data? = nil),has_body=1,property_kind=,accessors=,line=1098,lines=33`；原REVIEWED_OK/`c8d1b6529defe59c62d69c120e724d2db84cb6c2`。识别体键`public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false)`，原1409+61、原FIXED/`c8d1b6529defe59c62d69c120e724d2db84cb6c2+WORKTREE:CAPTURE-TUTORIAL`；完整前后体沿本包63–193，只补本次缺少的URL→historyPath边。

直接入口`CaptureSectionView.private func thumbnailView(_ item: CapturedImage) -> some View`原175+20；188行最近截图菜单把所选item.url交`manager.apply(.ocr,to:item.url)`。完整URL重载与图像重载的OCR分支已读：1138解码该URL，1139继续传URL；1112–1117分支没有把url交识别上下文，只交PNG或CGImage。

确定条件：最后登记A后，对最近网格中的旧文件B执行识字。lastHistoryPath仍为A；recognize1412在await前保存A；识别成功后1442–1443把B文字交`CaptureHistoryStore.updateOCR(path:A,text:B文字)`。取消/代次只能限制旧任务发布，不能把A变成B。lastHistoryPath只在1090/1261/1531写入，旧文件OCR路径没有写入。

最终消费者完整原键：`module=Capture,file=Features/Capture/History/CaptureHistoryStore.swift,owner=CaptureHistoryStore,kind=func,name=updateOCR,signature=public func updateOCR(path: String, text: String),has_body=1,property_kind=,accessors=,line=151,lines=10,complexity=2,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；原REVIEWED_OK/`70030300`，实际文件版`7ae562053943a2744860aa7b343aaafd252da70a`。完整体151–160在既有queue.async按传入path查询最近id并UPDATE，不会重新核对识别源图URL。

最小处理点：让已有URL动作入口把所选文件path交给本次识别上下文，使识别开始保存的局部historyPath与实际输入一致；保留已有取消/代次检查、教程活动状态保存及其他入口流程。不在只读阶段增改参数或把全局lastHistoryPath随意覆盖，不改历史数据库消费者。

### 本小包交付边界

31键全部完成声明/初始化与必要消费者补读。建议29键REVIEWED_OK；`currentModeTag`和`lastHistoryPath`两键关联上述确定消费者缺陷，可先NEEDS_FIX等待主协调分配唯一源码作者；实际改动点分别是saveStitchedResult和URL OCR上下文。原表当前31个NOT_REVIEWED未由本代理改写，旧落盘量测项继续保留。

实际源码diff=0。仅追加本节，源码保持只读；表/模块文档/索引/生成器/Git由Plato整合。未修改原教程、选区独立成图、手动QR取消、长图单槽/画布/失败收尾及原616–720节。下一小包从同目录ScreenSnapshot.swift的12个未读stored原键接续，先取原键与现行字段段，不重读已闭合事故链。

## ScreenSnapshot上游stored声明（12原键；独立只读增量）

本节接续722–872行，不改前节或已完成事故/持图/教程包。实际读取文件`apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenSnapshot.swift`最后提交为`46b1d793dd7a4ab80bbf054ca689f777803425d1`，读取时源码工作区差异0；不以并行整合移动的HEAD替代该文件版。原CSV12键均为NOT_REVIEWED/空reviewed_revision，原函数阅读版本见后表。

共同原字段：`module=Capture,file=Features/Capture/Screenshot/ScreenSnapshot.swift,has_body=0,property_kind=stored,accessors=,lines=0,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md,review_status=NOT_REVIEWED,reviewed_revision=`。下表owner/kind/name/signature/line与共同字段构成实际完整原键。执行体类别均为类型内stored声明/初始化；不当作函数。

| owner | kind | name | 原signature | 原line | 初始化、直接消费者与退出 |
| --- | --- | --- | --- | ---: | --- |
| CaptureBudget | let | `deadline` | `let deadline: UInt64` | 17 | 由seconds21–24使用单调时钟建立；expired26、sckCaptureSync605/630–635、sckCaptureWindowSync660–670读同一deadline。NativeRegionCapture42将它透传BMP及PNG；仅UInt64，无图像所有权。 |
| CaptureBudget | let | `channelSeconds` | `static let channelSeconds: Double` | 19 | 初值Double 4.0；353、525、601、643、685及ScreenshotManager983/LongScreenshotSession530作为既有执行预算默认值。默认预算在后台实际开工或同步抓帧开始时建立，已有budget传递时不重新计时；不据此更改原事故的预算解释。 |
| SynchronousCaptureResult | let | `lock` | `private let lock` | 36 | 每次局部结果槽构造NSLock；store39–43与load45–49同锁覆盖唯一result读写。读取返回Value引用/值，不发生像素重绘。 |
| SynchronousCaptureResult | var | `result` | `private var result: Value?` | 37 | 初值nil；Toast排除信息245–259、SCK整屏599–638、SCK单窗641–673各创建独立局部槽。后台store，等待方load；成功值为CGImage时槽保留同一图对象。槽无静态根，不进入缓存；超时/取消后后台任务或已排队主线程闭包仍可保留槽，具体退场在该闭包结束。 |
| ImageProbe | let | `usable` | `let usable: Bool` | 112 | probe116–151返回Bool；尺寸失配false、32×32上下文创建失败true、正常按opaqueCount/anyAlpha计算；isUsableImage155与截图367/395读取。值类型结果不持有CGImage或CGContext。 |
| ImageProbe | let | `monochrome` | `let monochrome: SIMD3<Int>?` | 113 | probe145–150计算可选SIMD3<Int>；整屏368/406读取并在407同色比较。返回仅三个整数/可选值，不保留原图和32×32采样缓冲。 |
| CaptureEpochCounter | let | `lock` | `private let lock` | 200 | 静态epochCounter所含NSLock；next203–207和isCurrent209–212均在同锁内读写value；后台比较和入口推进使用同一对象。 |
| CaptureEpochCounter | var | `value` | `private var value` | 201 | 初值0；仅next205递增、isCurrent211比较。beginEpoch217–221生成新代次；取消条件327–334、stream与覆盖层发布沿上节读取；代次值无图片。 |
| ScreenSnapshot | let | `epochCounter` | `private static let epochCounter` | 215 | 初值CaptureEpochCounter()，静态强持进程期计数器；beginEpoch218及isCurrentEpoch222是唯一直接槽访问。ScreenshotManager新入口/取消、LongScreenshotCoordinator选区入口使用该已有API；不存会话CGImage。 |
| LegacyProbeState | let | `lock` | `private let lock` | 563 | 初值NSLock()；value.get565–566、set567各在本锁内读/写alive；本包不新增锁或并行访问假设。 |
| LegacyProbeState | var | `alive` | `private var alive: Bool?` | 564 | 初值nil＝未探测；legacyCaptureProbed578–584依legacy返回图记录true，首次nil记录false。isLegacyKnownDead588读取false，唯一业务调用LongScreenshotSession.captureFrameSync532–541据此省略legacy并改走既有SCK；只保存Bool?。 |
| ScreenSnapshot | let | `legacyProbe` | `private static let legacyProbe` | 571 | 初值LegacyProbeState()，静态保留进程期存活提示；580–582写经value访问器，588读。legacy返回的CGImage通过函数返回局部img而非此槽；关闭窗口不会清此布尔提示，也不因此持图。 |

### 结果槽与像素释放边

`prepareToastExclusion(isCancelled:)`245–259完整包装：后台局部构造槽，main.async249–254写frame/windowID并signal；等待每0.05秒核调用方取消。取消返回后已排队main闭包仍会完成，但保存的是CGRect?/CGWindowID?，没有截图像素。槽由该闭包及尚未退出调用持有，结束即失去这些根。

`sckCaptureSync(displayID:toast:budget:isCancelled:)`599–638完整包装：result/sem为本次局部值，detached任务608–623捕获槽，正常完成signal；615得到CGImage且任务未取消才store，catch也筛取消。同步等待在625–628响应调用方任务取消或外部代次/会话取消，在632–635响应deadline，均取消已存在detached任务再返回；成功631返回load结果。

`sckCaptureWindowSync(windowID:pixelScale:budget:)`641–673完整包装：结构相同，652/654筛detached取消，662–664取消，667–670超时取消。load与下游返回值可同时引用同一CGImage；既有store/load没有重绘、编码、复制像素操作。

调用方返回不使仍在await系统抓图的detached任务立即结束。该任务结束前持有result槽；若取消前已写入success，则槽和返回方可同时引用那一幅图。源码能确定这些持有根和退出条件，系统抓图实际结束时间/驻留字节仍沿原量测TODO；本节不把task.cancel或清句柄写成系统像素立即释放。

`captureInBackground<Value: Sendable>(_ operation:)`225–236沿原取消包装：等待方的取消处理调用内部detached.cancel，await后再次筛自身取消。新默认CaptureBudget在353、525、685进入实际后台操作后建立；后续同屏通道复用已有budget。NativeRegionCapture.captureScreenOnDisplay39–62直接读取deadline并透传原BMP/PNG方法，不新增一段预算。

`probe(_:size:opaque:)`116–151完整体：CGImage只作为参数，CGContext仅为局部32×32采样，返回ImageProbe只含Bool/SIMD3<Int>?。captureScreenForScreenshot367–368及395–407分别读这两个字段，原图由该函数局部native/sck另持；不能把ImageProbe值算作整屏像素副本。

### 必要外部消费者与实际读取版

| 实际项目相对文件 | 文件最后提交 | 完整签名与必要消费边 |
| --- | --- | --- |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/NativeRegionCapture.swift | 46b1d793dd7a4ab80bbf054ca689f777803425d1 | `static func captureScreenOnDisplay(index: Int, isCancelled: () -> Bool = { false }, budget: CaptureBudget = .seconds(CaptureBudget.channelSeconds), trace: String = "") -> Result<CGImage, CaptureError>?`；39–62原包装消费deadline；原进程/事故完整体复用，不重审run。 |
| apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift | c798d663b50ff996aada21777a98ecf902f5454f | `private func captureTick(force: Bool)`337起在既有串行采样队列，367/371调用`private func captureFrameSync() -> CGImage?`520–561；532读legacy提示，533–537记录首次legacy结果，540–541复用同budget和取消闭包进SCK，captureFrameSync543及captureTick374沿原会话出口筛取消。 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift | d8f04049645649318b9118ba5bd5adbb956f6844 | 完整入口/取消体沿722–872节；365/817推进epoch，cancelCapture782推进失效代次，983多窗串行抓取建同一budget。 |
| apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotCoordinator.swift | 346e5e32bd070953412a9b74b856f165917000c6 | 原选区体复用；129建立epoch，137/149/159及166提交前比较当前epoch，沿既有cancelSelection出口。 |

外部调用只补本节字段边。LongScreenshotSession.captureFrameSync的裁剪返回与后续画布/独立成图沿原长图包；不把它重列为新缺陷。现有采样/槽位退场的实机量测沿TODO，未按静态引用数外推约2GB。

### 复用的完整执行体/访问器原记录

| owner | 原完整signature | 原line+lines | 原状态 / 原阅读版 |
| --- | --- | --- | --- |
| CaptureBudget | `static func seconds(_ seconds: Double) -> CaptureBudget` | 21+4 | REVIEWED_OK / `70030300` |
| CaptureBudget | `var expired: Bool` | 26+1 | REVIEWED_OK / `b37338950add598839924576672b4f0c1a688370` |
| SynchronousCaptureResult | `func store(_ result: Value)` | 39+5 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| SynchronousCaptureResult | `func load() -> Value?` | 45+5 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `static func probe(_ image: CGImage, size: CGSize, opaque: Bool = true) -> ImageProbe` | 116+37 | REVIEWED_OK / `49cd59ed` |
| CaptureEpochCounter | `func next() -> Int` | 203+5 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| CaptureEpochCounter | `func isCurrent(_ candidate: Int) -> Bool` | 209+4 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `static func beginEpoch(reason: String) -> Int` | 217+5 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `static func isCurrentEpoch(_ epoch: Int) -> Bool` | 222+1 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `private static func captureInBackground<Value: Sendable>(_ operation: @escaping () -> Value?) async -> Value?` | 225+12 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `static func prepareToastExclusion(isCancelled: () -> Bool) -> ToastExclusion?` | 245+15 | REVIEWED_OK / `3c4585bd542ccf9a37a0b97ff9b69385c0def999` |
| ScreenSnapshot | `static func captureScreenForScreenshot(_ screen: NSScreen, epoch: Int? = nil, generation: Int? = nil, toast: ToastExclusion = .unknown) async -> Result<CGImage, CaptureError>?` | 307+142 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `static func captureScreenAdaptive(screen: NSScreen, toast: ToastExclusion = .unknown, budget: CaptureBudget? = nil, isCancelled: (() -> Bool)? = nil) async -> Result<CGImage, CaptureError>?` | 504+52 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| LegacyProbeState | `var value: Bool?` | 565+4 | REVIEWED_OK / `b37338950add598839924576672b4f0c1a688370` |
| ScreenSnapshot | `static func legacyCaptureProbed(rect: CGRect, option: CGWindowListOption, windowID: CGWindowID = 0, imageOption: CGWindowImageOption = [.bestResolution]) -> CGImage?` | 574+12 | FIXED / `待修：加锁或改为原子` |
| ScreenSnapshot | `static var isLegacyKnownDead: Bool` | 588+1 | REVIEWED_OK / `b37338950add598839924576672b4f0c1a688370` |
| ScreenSnapshot | `static func sckCaptureSync(displayID: CGDirectDisplayID, toast: ToastExclusion, budget: CaptureBudget = .seconds(CaptureBudget.channelSeconds), isCancelled: (() -> Bool)? = nil) -> Result<CGImage, CaptureError>?` | 599+40 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| ScreenSnapshot | `static func sckCaptureWindowSync(windowID: CGWindowID, pixelScale: CGSize?, budget: CaptureBudget = .seconds(CaptureBudget.channelSeconds)) -> CGImage?` | 641+33 | REVIEWED_OK / `3387219d` |
| ScreenSnapshot | `static func captureWindowForScreenshot(windowID: CGWindowID, frozen: CGImage?, windowRect: CGRect, clickPoint: CGPoint, screenFrame: CGRect, budget: CaptureBudget? = nil) async -> CGImage?` | 676+12 | REVIEWED_OK / `3c4585bd542ccf9a37a0b97ff9b69385c0def999` |
| ScreenSnapshot | `static func captureWindowForScreenshotSync(windowID: CGWindowID, frozen: CGImage?, windowRect: CGRect, clickPoint: CGPoint, screenFrame: CGRect, budget: CaptureBudget) -> CGImage?` | 691+19 | REVIEWED_OK / `3c4585bd542ccf9a37a0b97ff9b69385c0def999` |

上表legacyCaptureProbed原reviewed_revision字段实际为`待修：加锁或改为原子`，不是Git版本；本次实际读取版46b1d793另列于节首，当前565–568已采用原锁访问器。本节如实保留旧字段来源，不以该占位文字充作已读源码版。

### 稳定结论与后续依赖

12个原stored键的初始化、字段访问及必要生产/取消/退出消费者已补齐，建议全部REVIEWED_OK，无新增确定源码缺陷。源码实际diff=0；仅本交付包追加证据，停写本节业务源码范围。前节31键与两个确定消费者缺陷维持原结论，等待主协调分配唯一源码作者。

Box.image新身份由Plato在原生成器补出实际键后另交；本节不猜owner/signature/line，不重复读取未变ImageMemoryStore完整文件。收到真实键后复用已读全文与缓存持图证据，只补新键身份、原阅读版及消费者对应。共享CSV/模块文档/索引/生成器/Git仍交Plato。

## Capture事件、区段与缩略图stored声明（15原键；独立只读增量）

本节接续873–951行，只补此前未计入的15个原表声明：CaptureEventBus 8键、CaptureSectionView 6键、CaptureModule 1键。前批32键、31键、12键不重复计数。原CSV已提交基点为`10c49464ddb2e06d453dfbe1423b87c66149578d`；本节保留实际提取时15行的NOT_REVIEWED/空reviewed_revision，稳定时共享表已有整合者的工作区改动，由Plato按完整键合入。

### 实际文件读取版

| 实际项目相对文件 | 文件最后提交 | 本节读取用途 |
| --- | --- | --- |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureEventBus.swift | de4c2fc6109e2745004f1a746bbebcc250434946 | 补读10–27声明；复用92–102完整值类型 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureSectionView.swift | cb7c2c5b28b0aa78d80074301e6a3bcd8584254e | 补9–12、258–260声明与各完整消费者；既有完整执行体版复用下表 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/CaptureModule.swift | 261738798ec0e446cc3d20a8cab058cb05594903 | identifier与start12–161、capture230–243、translateSelection262–265的入口关联 |
| apps/FrsetNext/Sources/App/AppBootstrap.swift | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | start29/36/47注册、启动、接线；wireEventBuses228–285内三完整Capture回调和两个通知观察者 |
| apps/FrsetNext/Sources/App/FrsetNextApp.swift | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | applicationDidFinishLaunching33起的52行调用AppBootstrap.start；仅补启动边 |
| apps/FrsetNext/Sources/Core/UI/Support.swift | e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56 | AppModule35–38与ModuleRegistry.register43–48、startAll49–55完整实现 |
| apps/FrsetNext/Sources/Core/Runtime/StateCompat.swift | bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f | StoredBox15–18、Stored21–36完整现有状态承载 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift | d8f04049645649318b9118ba5bd5adbb956f6844 | 前节完整执行体复用；本节补thumbnail1353–1355/loadThumbnail1358–1381到视图image槽 |
| apps/FrsetNext/Sources/Features/Capture/Screenshot/Eyedropper.swift | 33b62b09ec7b0cb5cefcf64830eb43d7353d8a6a | 单例215及完整buildPickerWindow325–362/finish282–292的事件与退出边 |
| apps/FrsetNext/Sources/Features/Capture/OCR/ScreenshotOCRWindow.swift | 48e66e62af06c6e39b386794d4f2bf5ea675ffd0 | 完整reRecognize779–813的事件发布条件；关窗/换图完整证据沿616–720节 |

上述源码读取时均无工作区差异；读取版取各文件最后提交，不取当前HEAD替代。沿路径仍只有项目根AGENTS；三份原技能与CodeGraph规则沿用，现有索引只读查询，不生成索引或修改共享表。

### 完整原键及逐槽消费者

共同原字段：`module=Capture,has_body=0,property_kind=stored,accessors=,lines=0,complexity=1,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md,perf_priority=,review_status=NOT_REVIEWED,reviewed_revision=,review_note=,action=,measurement=,perf_issue=,review2=,review3=`。下表file/owner/kind/name/signature/line与共同字段构成15个实际原键。执行体类别均为类型内stored声明/初始化，无独立函数体；保留原表owner，例如通知扩展的owner实际为Notification。

| 原file | 原owner | kind | name | 原signature | 原line | 初始化、完整消费者及退出 |
| --- | --- | --- | --- | --- | ---: | --- |
| Features/Capture/Screenshot/CaptureEventBus.swift | CaptureEventBus | var | onImageCaptured | `public static var onImageCaptured: ((URL, Data) -> Void)?` | 12 | 初值nil；AppBootstrap.wireEventBuses230–240赋处理闭包。ScreenshotManager.registerCaptured1094与saveStitchedResult1532在既有主线程结果路径调用；闭包交ClipboardManager.insertImage、统计、主执行器图帘任务及工作流。静态槽保存处理闭包，不把每次入参URL/Data另存进此槽；下游各自持有沿原链。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | CaptureEventBus | var | onTextRecognized | `public static var onTextRecognized: ((String) -> Void)?` | 14 | 初值nil；wireEventBuses253–263赋完整闭包，空白结果退出，其余写文本历史/统计，并消费既有一次性翻译状态。ScreenshotManager.recognize1440与结果窗reRecognize802发布；传递String，不持CGImage。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | CaptureEventBus | var | onColorPicked | `public static var onColorPicked: ((String) -> Void)?` | 16 | 初值nil；wireEventBuses265–268写入HEX历史/取色统计。Eyedropper.buildPickerWindow327–355回调先核当前窗口身份及snapshotCancellation未取消，336发布；取消或无颜色不发布，finish282–292取消抓帧并移出原window。事件槽不保存取色屏幕图。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | Notification | let | frsetScreenshotTranslate | `static let frsetScreenshotTranslate` | 25 | 初值Notification.Name("frset.screenshotTranslate.request")；AppBootstrap243–246注册queue:.main的观察闭包并调用beginScreenshotTranslate。当前源码未找到以此通知名post的生产者；现有热键可直接走beginScreenshotTranslate。常量只存通知名，无图片/会话所有权；保留现有入口。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | Notification | let | frsetTranslateSelection | `static let frsetTranslateSelection` | 27 | 初值Notification.Name("frset.translateSelection.request")；CaptureModule.translateSelection262–265统计后post(object:nil)，AppBootstrap247–250以queue:.main接收并调用runTranslateSelection。常量无取消状态或图像。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | CapturedImage | let | id | `public let id: UUID` | 93 | init97–101使用默认UUID()或调用者id；CaptureSectionView.recentGrid169的ForEach消费Identifiable身份。reloadRecent重建记录、recent替换/截60沿722–872节；UUID不持图。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | CapturedImage | let | url | `public let url: URL` | 94 | init99保存文件地址；ScreenshotManager.registerCaptured1085、commitToSaveDirectory1260、扫描1346创建记录。thumbnailView175–194将同URL交缩略图、复制/OCR/标注/钉图与访达动作；记录仅保留地址，像素位于相应视图/缓存/任务。 |
| Features/Capture/Screenshot/CaptureEventBus.swift | CapturedImage | let | createdAt | `public let createdAt: Date` | 95 | init100保存默认Date或扫描文件日期；扫描结果1349排序，thumbnailView193作为relativeText提示。覆盖/移除记录解除该值的容器持有，无图像根。 |
| Features/Capture/Screenshot/CaptureModule.swift | CaptureModule | let | identifier | `public static let identifier` | 10 | 初值"capture"；AppBootstrap.start29注册类型，ModuleRegistry.register45–47按identifier去重/记录，startAll52–53读标识并调用start。静态String不持窗口、任务或图像。 |
| Features/Capture/Screenshot/CaptureSectionView.swift | CaptureSectionView | var | manager | `@StateObject private var manager` | 9 | 初值ScreenshotManager.shared，引用既有单例；body16–41读取权限、识别/文字、状态、最近记录，onAppear刷新权限/目录；入口与上下文菜单调用同一manager。视图退出移除其状态持有，单例及thumbCache按原生命周期继续存在。 |
| Features/Capture/Screenshot/CaptureSectionView.swift | CaptureSectionView | var | picker | `@StateObject private var picker` | 10 | 初值Eyedropper.shared；body26读message，entryButtons78启动同一picker。视图退出不作为取色会话取消；会话由原finish282–292结束。只增加已有对象的视图持有，不创建另一取色对象或屏幕图。 |
| Features/Capture/Screenshot/CaptureSectionView.swift | CaptureSectionView | var | isStitching | `@Stored private var isStitching` | 12 | 初值false，由原StoredBox承载；完整pickAndStitch199–230在面板选图与帧数条件通过后215置true，218–220后台拼接/编码，221–228回main，222先复位，随后保存结果或写失败状态。无新增取消任务；用户已启动的拼接沿原完成路径结束，闭包结束解除局部result/PNG与状态承载引用。 |
| Features/Capture/Screenshot/CaptureSectionView.swift | RecentCaptureThumbnail | let | url | `let url: URL` | 258 | thumbnailView176将CapturedImage.url注入；body264缓存查询及273的.task(id:url)使用同地址。地址不保存源图；ForEach记录身份/任务生命周期沿既有SwiftUI路径。 |
| Features/Capture/Screenshot/CaptureSectionView.swift | RecentCaptureThumbnail | let | manager | `let manager: ScreenshotManager` | 259 | thumbnailView176注入父视图同一个单例，body264/274读取缓存/后台加载；节点退出解除视图引用，单例静态根保留。无另一缓存实例。 |
| Features/Capture/Screenshot/CaptureSectionView.swift | RecentCaptureThumbnail | var | image | `@Stored private var image: NSImage?` | 260 | 初值nil；完整body262–276优先显示image，其次读thumbCache；.task(id:url) await loadThumbnail后赋同一返回NSImage。StoredBox.value是视图强根，thumbCache可同时持同一对象。没有像素复制代码；替换值、视图状态退出、任务结束及缓存条目退出是各自的解除根出口，不能把页面消失等同所有缓存像素立即释放。 |

### 缩略图任务与事件发布的完整边

`ScreenshotManager.public func loadThumbnail(for url: URL, maxSide: CGFloat = 240) async -> NSImage?`1358–1381带@MainActor：命中直接返回缓存；未命中创建utility detached任务，1362先筛取消，再以CGImageSourceCreateThumbnailAtIndex生成最长边maxSide的缩略图。1371–1375的既有withTaskCancellationHandler取消detached，1376在返回主执行器后筛外层取消，才把同一新NSImage写缓存并返回视图。ImageIO同步调用实际结束时机沿原量测TODO；不将cancel请求写成即时释放。视图.task取消后可能沿返回nil完成赋值；本批ForEach按不可变CapturedImage.id管理独立条目，未发现可确定覆盖新条目的路径，不添加状态或保护分支。

`Stored<Value>.init(wrappedValue:)`24–26通过StateObject持StoredBox，`wrappedValue`28–31读写同一个box.value；Repeated body求值不直接新建另一像素对象。缩略图槽与缓存有两个所有者，源码没有因此产生两份图像像素。

三Capture回调由App启动接线；正常UI入口、MainActor识别任务和AppKit取色回调在既有主线程路径同步调用它们，事件总线本身不提供跨线程调度或新的取消机制。ScreenshotManager识别发布沿原generation/Task取消条件；结果窗reRecognize779–813在await后792–793同时核任务取消、recognitionGeneration和window身份，过期/关窗结果不触发802的文字事件。换图/关窗完整函数沿原32键节复用。

### 复用的完整执行体原记录

| 原文件/owner | 完整原signature | 原line+lines | 原状态/原阅读版 |
| --- | --- | --- | --- |
| CaptureEventBus.swift / CapturedImage | `public init(id: UUID = UUID(), url: URL, createdAt: Date = Date())` | 97+5 | REVIEWED_OK / 70030300 |
| CaptureModule.swift / CaptureModule | `public static func start()` | 12+150 | REVIEWED_OK / 70030300 |
| CaptureModule.swift / CaptureModule | `public static func capture(_ mode: CaptureMode)` | 230+14 | REVIEWED_OK / 70030300 |
| CaptureModule.swift / CaptureModule | `public static func translateSelection()` | 262+4 | REVIEWED_OK / 70030300 |
| CaptureSectionView.swift / CaptureSectionView | `public var body: some View` | 16+26 | REVIEWED_OK / b37338950add598839924576672b4f0c1a688370 |
| CaptureSectionView.swift / CaptureSectionView | `private var entryButtons: some View` | 67+49 | REVIEWED_OK / b37338950add598839924576672b4f0c1a688370 |
| CaptureSectionView.swift / CaptureSectionView | `private var ocrResultArea: some View` | 135+28 | REVIEWED_OK / b37338950add598839924576672b4f0c1a688370 |
| CaptureSectionView.swift / CaptureSectionView | `private var recentGrid: some View` | 166+8 | REVIEWED_OK / b37338950add598839924576672b4f0c1a688370 |
| CaptureSectionView.swift / CaptureSectionView | `private func thumbnailView(_ item: CapturedImage) -> some View` | 175+20 | REVIEWED_OK / 70030300 |
| CaptureSectionView.swift / CaptureSectionView | `private func pickAndStitch()` | 199+32 | FIXED / eac9a874+wt |
| CaptureSectionView.swift / RecentCaptureThumbnail | `var body: some View` | 262+15 | REVIEWED_OK / b37338950add598839924576672b4f0c1a688370 |

本批15键已补声明初始化、完整必要消费者、持图与取消/退出边，建议REVIEWED_OK。实际源码diff=0；稳定后本批源码停写，Plato整合本节15键，与前批12键/31键分开。原落盘、性能与约2GB字段沿原TODO，Box.image等待生成器提供真实原键后另补，不猜新身份。主协调新授权的STITCH-FILENAME-MODE与HISTORY-OCR-TARGET下一包单独开发，既有历史证据与基点保持。

## STITCH-FILENAME-MODE / HISTORY-OCR-TARGET源码修复（FIXED；独立稳定包）

本节在15键只读小包稳定后开发，唯一源码文件为`apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift`。实际修改前完整读取版为`d8f04049645649318b9118ba5bd5adbb956f6844`，修改前本文件工作区差异0；修改后阅读版标作`d8f04049645649318b9118ba5bd5adbb956f6844+WORKTREE:STITCH-OCR-CONTEXT`，不冒充新提交。实际源码差异仅本文件`+9/-7`，4个函数变化，两个原NEEDS_FIX声明的消费者问题同时解除。

状态仅FIXED；saveStitchedResult原NEEDS_MEASUREMENT对应的主线程落盘耗时、长图实际保存/入口行为继续原量测TODO。编译由Plato统一串行处理，本包依据实际完整源码与差异。

### 六个实际原键与修改后签名

下列是本次从当前原CSV取出的实际身份、类别、行段、原状态及原阅读版；原字段保持原值，供Plato按完整键整合。本节不改CSV、模块文档、索引或Git。

```json
[
  {
    "module": "Capture",
    "file": "Features/Capture/Screenshot/ScreenshotManager.swift",
    "owner": "ScreenshotManager",
    "kind": "var",
    "name": "lastHistoryPath",
    "signature": "private var lastHistoryPath: String?",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "line": "65",
    "lines": "0",
    "complexity": "1",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "NEEDS_FIX",
    "reviewed_revision": "d8f04049645649318b9118ba5bd5adbb956f6844"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Screenshot/ScreenshotManager.swift",
    "owner": "ScreenshotManager",
    "kind": "var",
    "name": "currentModeTag",
    "signature": "private var currentModeTag: String",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "line": "67",
    "lines": "0",
    "complexity": "1",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "NEEDS_FIX",
    "reviewed_revision": "d8f04049645649318b9118ba5bd5adbb956f6844"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Screenshot/ScreenshotManager.swift",
    "owner": "ScreenshotManager",
    "kind": "func",
    "name": "apply",
    "signature": "public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL, encodedPNG: Data? = nil)",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "1098",
    "lines": "33",
    "complexity": "11",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "c8d1b6529defe59c62d69c120e724d2db84cb6c2"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Screenshot/ScreenshotManager.swift",
    "owner": "ScreenshotManager",
    "kind": "func",
    "name": "recognize",
    "signature": "public func recognize(_ image: CGImage)",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "1386",
    "lines": "4",
    "complexity": "2",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Screenshot/ScreenshotManager.swift",
    "owner": "ScreenshotManager",
    "kind": "func",
    "name": "recognize",
    "signature": "public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false)",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "1409",
    "lines": "61",
    "complexity": "16",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "FIXED",
    "reviewed_revision": "c8d1b6529defe59c62d69c120e724d2db84cb6c2+WORKTREE:CAPTURE-TUTORIAL"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Screenshot/ScreenshotManager.swift",
    "owner": "ScreenshotManager",
    "kind": "func",
    "name": "saveStitchedResult",
    "signature": "public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL?",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "1517",
    "lines": "21",
    "complexity": "4",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "eac9a874+wt"
  }
]
```

| 原键 | 修改后完整signature | 完整修改后行段 | 本次源码结论 |
| --- | --- | --- | --- |
| ScreenshotManager.apply，原1098+33 | `public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL, encodedPNG: Data? = nil)` | 1098–1130 | FIXED：仅OCR两分支把已收到的url.path传入识别上下文 |
| ScreenshotManager.recognize，原1386+4 | `public func recognize(_ image: CGImage, historyPath: String? = nil)` | 1386–1389 | FIXED：既有PNG编码完成后透传显式路径；原无路径调用沿默认语义 |
| ScreenshotManager.recognize，原1409+61 | `public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false, historyPath: String? = nil)` | 1409–1470 | FIXED：先把参数或原lastHistoryPath固定成局部historyPath，再创建MainActor任务与await |
| ScreenshotManager.saveStitchedResult，原1517+21 | `public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL?` | 1518–1539 | FIXED：CaptureFileName.make明确mode:long，复用原静态writePNG；落盘量测TODO保留 |
| ScreenshotManager.lastHistoryPath，原65+0 | `private var lastHistoryPath: String?` | 65，stored声明 | FIXED：声明本身保留，已有文件OCR不再用它覆盖本次所选路径 |
| ScreenshotManager.currentModeTag，原67+0 | `private var currentModeTag: String` | 67，stored声明 | FIXED：声明及赋值保留，手动拼接命名不再消费该共享模式 |

### 两条实际因果与必要消费者

STITCH-FILENAME-MODE：原`CaptureSectionView.private func pickAndStitch()`199–230，读取版`cb7c2c5b28b0aa78d80074301e6a3bcd8584254e`，218–220在既有后台队列拼接/PNG编码，221–224回主队列保存。原保存经savePNG→实例writePNG→newFileName，读取共享currentModeTag；手动拼接入口不写此字段，含{mode}模板因此可能产出area/full/window，而历史已经记long。现在保存体1524以实际像素尺寸调用现有CaptureFileName.make(mode:"long")，1525交原Self.writePNG。原静态writePNG1222–1241的目录、同名序号、withoutOverwriting与失败语义完整复用；没有新的写盘实现或共享模式赋值。

命名消费者`CaptureFileName.public static func make(pixelSize: CGSize = .zero, mode: String = "area", date: Date = Date()) -> String`47–56，读取版`c1757a153f384699341cec2b3506016dfa2a8f36`；既有expand90/94–95将明确long替换{mode}，像素尺寸与模板语义保留。最近60条、long历史、onImageCaptured和触感按原顺序执行。

HISTORY-OCR-TARGET：原`CaptureSectionView.private func thumbnailView(_ item: CapturedImage) -> some View`175–194的188行选择旧文件B；`ScreenshotManager.public func apply(_ action: CaptureDefaultAction, to url: URL)`1133–1140同步解码B，再把B的url交图像重载。修改后1114的复用PNG分支和1116的原编码分支都传B.path；图像包装1386–1389只增加同一参数透传，不新增编码或解码通道。1409–1416在任务建立前将所选路径固定为局部值；后续lastHistoryPath变化不再重定向本次结果。只有仍满足原取消/代次条件的结果才在1443–1444以B路径提交识别文字。

最终消费者`CaptureHistoryStore.public func updateOCR(path: String, text: String)`151–160完整回读，实际读取版`7ae562053943a2744860aa7b343aaafd252da70a`：在原queue.async按传入path查最新id并UPDATE，再notifyChange；无需改此文件或数据库。用户选B的路径随本次任务保存，未通过写全局lastHistoryPath替换识别上下文。

取消/发布沿原MainActor任务：1411先取消原recognitionTask；1423、1426和1462–1463仍核Task取消/captureGeneration/错误取消。defer1417–1422只处理当前有效任务。教程活动值1435仍在同步完成通知1437前保存，通知仍仅活动教程触发，结果窗1454–1458沿相同局部tutorialActive；本次只使通知路径与实际识别图片一致。

必要未改消费者完整回读：URL动作重载1133–1140，recognizeAndTranslate1392–1395，recognizeShowing1404–1407，CaptureSectionView.thumbnailView175–194/pickAndStitch199–230，CaptureHistoryStore.updateOCR151–160。其它既有调用仅复核直接调用点：CaptureActionChain84/87/125/131、App/FrsetNextApp489/491、CaptureHistoryView475/477及IslandFeatureContent449，沿原普通OCR、翻译、forceWindow或inline参数调用；新增路径参数有默认值，不要求新增调用方文件。未指定路径的原入口仍在await前保存原lastHistoryPath，原行为保留。

### 实际完整源码diff

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift b/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
index 1fdac3a0..e337f943 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift
@@ -1111,9 +1111,9 @@ public final class ScreenshotManager: ObservableObject {
             statusMessage = "已复制到剪贴板"
         case .ocr:
             if let encodedPNG {
-                recognize(imageData: encodedPNG)
+                recognize(imageData: encodedPNG, historyPath: url.path)
             } else {
-                recognize(image)
+                recognize(image, historyPath: url.path)
             }
         case .pin:
             PinnedScreenshotManager.shared.show(image: image)
@@ -1383,9 +1383,9 @@ public final class ScreenshotManager: ObservableObject {
     // MARK: OCR
 
     /// 识别一张图（结果写入 ocrText，并广播给剪贴板等模块）
-    public func recognize(_ image: CGImage) {
+    public func recognize(_ image: CGImage, historyPath: String? = nil) {
         guard let data = ImageProcessor.pngData(image) else { HapticService.shared.perform(.operationFailed); return }
-        recognize(imageData: data)
+        recognize(imageData: data, historyPath: historyPath)
     }
 
     /// v139：动作条「翻译」——识字后直接打开结果窗的翻译页签（自动提取并翻译）
@@ -1406,10 +1406,11 @@ public final class ScreenshotManager: ObservableObject {
         recognize(imageData: data, forceWindow: true)
     }
 
-    public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false) {
+    public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false,
+                          historyPath: String? = nil) {
         recognitionTask?.cancel()
         let generation = captureGeneration
-        let historyPath = lastHistoryPath
+        let historyPath = historyPath ?? lastHistoryPath
         isRecognizing = true
         statusMessage = nil
         recognitionTask = Task { @MainActor in
@@ -1520,7 +1521,8 @@ public final class ScreenshotManager: ObservableObject {
             HapticService.shared.perform(.operationFailed)
             return nil
         }
-        guard let url = savePNG(data, pixelSize: CGSize(width: image.width, height: image.height)) else {
+        let fileName = CaptureFileName.make(pixelSize: CGSize(width: image.width, height: image.height), mode: "long")
+        guard let url = Self.writePNG(data, to: saveDirectory, fileName: fileName) else {
             statusMessage = CaptureError.saveFailed.errorDescription
             HapticService.shared.perform(.operationFailed)
             return nil
```

### 完整修改前后函数

#### apply图像动作重载：修改前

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

#### apply图像动作重载：修改后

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
                recognize(imageData: encodedPNG, historyPath: url.path)
            } else {
                recognize(image, historyPath: url.path)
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

#### recognize图像包装：修改前

```swift
    public func recognize(_ image: CGImage) {
        guard let data = ImageProcessor.pngData(image) else { HapticService.shared.perform(.operationFailed); return }
        recognize(imageData: data)
    }
```

#### recognize图像包装：修改后

```swift
    public func recognize(_ image: CGImage, historyPath: String? = nil) {
        guard let data = ImageProcessor.pngData(image) else { HapticService.shared.perform(.operationFailed); return }
        recognize(imageData: data, historyPath: historyPath)
    }
```

#### recognize数据与发布：修改前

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

#### recognize数据与发布：修改后

```swift
    public func recognize(imageData: Data, autoTranslate: Bool = false, forceWindow: Bool = false, inline: Bool = false,
                          historyPath: String? = nil) {
        recognitionTask?.cancel()
        let generation = captureGeneration
        let historyPath = historyPath ?? lastHistoryPath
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

#### saveStitchedResult：修改前

```swift
    public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL? {
        guard let data = pngData else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        guard let url = savePNG(data, pixelSize: CGSize(width: image.width, height: image.height)) else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        recent.insert(CapturedImage(url: url, createdAt: Date()), at: 0)
        if recent.count > 60 { recent = Array(recent.prefix(60)) }
        CaptureHistoryStore.shared.record(url: url, mode: "long")   // v130②：长截图入历史
        lastHistoryPath = url.path
        CaptureEventBus.onImageCaptured?(url, data)
        let total = overlaps.reduce(0, +)
        statusMessage = "长截图已保存（重叠 \(total) 像素）"
        HapticService.shared.perform(.screenshot)
        return url
    }
```

#### saveStitchedResult：修改后

```swift
    public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL? {
        guard let data = pngData else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        let fileName = CaptureFileName.make(pixelSize: CGSize(width: image.width, height: image.height), mode: "long")
        guard let url = Self.writePNG(data, to: saveDirectory, fileName: fileName) else {
            statusMessage = CaptureError.saveFailed.errorDescription
            HapticService.shared.perform(.operationFailed)
            return nil
        }
        recent.insert(CapturedImage(url: url, createdAt: Date()), at: 0)
        if recent.count > 60 { recent = Array(recent.prefix(60)) }
        CaptureHistoryStore.shared.record(url: url, mode: "long")   // v130②：长截图入历史
        lastHistoryPath = url.path
        CaptureEventBus.onImageCaptured?(url, data)
        let total = overlaps.reduce(0, +)
        statusMessage = "长截图已保存（重叠 \(total) 像素）"
        HapticService.shared.perform(.screenshot)
        return url
    }
```

### 稳定交付边界

完整四个修改后函数与必要消费者已一次回读；实际diff为ScreenshotManager.swift单文件+9/-7，源码状态FIXED并停写。源码编译及原落盘、性能、2GB字段沿原TODO；没有把源码改动写成实机已测。前节15键为独立只读增量，切勿把本包的两缺陷修复重复计成15键新增修复。

当前资料/Git唯一整合者Plato的正式agent_id为`01a23eb2-02b4-7311-89c0-926cf108251c`。本运行时ALL_TOOLS未提供multi_agent/send_input，稳定路径、行范围与完整字段由主协调转交该入口；不投递已归档原27，不另找中转。

## OCR缓存Box两项声明/初始化体补证（复用全文；原产物字段待匹配）

本节在上述ScreenshotManager两缺陷源码包停写后补证，既有32键节616–720行的OCRService完整阅读及缓存持图链直接复用。实际文件阅读版仍为`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，本次文件最后提交相同、源码工作区差异0；没有重新读取OCRService全文。

### 新身份来源与当前缺字段

主协调转交Plato从原扫描器取得的身份：`file=Features/Capture/OCR/OCRService.swift,owner=Box,kind=let,name=image,signature=let image: CGImage,line=13,has_body=0,property_kind=stored`。本节按这些实际字段补持有证据；不把原32键中的两个外层缓存声明替换为Box新键。

本次定向读当前原CSV，`file=Features/Capture/OCR/OCRService.swift,owner=Box`的行数为0，新增两行尚未出现在本代理读取的工作区产物。image剩余原字段（module/accessors/lines/complexity/feature_id/doc_path及初始review字段）沿Plato实际产物匹配，不从相邻行补造。init目前只有已转交的`owner=Box,kind=init,signature=init(_ image: CGImage)`与源码位置13；其原name、has_body/property_kind/accessors、line/lines/complexity及其余归属/审阅字段待Plato实际完整键确认。本节没有重跑生成器或另建平行表；这些身份字段不阻碍已稳定源码包整合。

### 复用的完整源码与执行体类别

原616–720节已完整读到的第13行原文：

```swift
private final class Box { let image: CGImage; init(_ image: CGImage) { self.image = image } }
```

| 转交身份 | 执行体类别与完整含义 | 必要消费者、持有与最终出口 |
| --- | --- | --- |
| Box / let / image / `let image: CGImage` | 类型内不可变stored声明；由同一行init的self.image = image初始化。该赋值保存同一CGImage引用，没有重绘、编码/解码或像素复制代码。 | 原已读22行缓存命中返回Box.image；24行以Box(image)保存成图。长期根为ScreenshotOCRDirectImageStore.shared.cache→Box→image；结果窗另持已交接CGImage，互为独立所有者。 |
| Box / init / `init(_ image: CGImage)`，完整原产物键待匹配 | 完整初始化体仅`self.image = image`，同步沿缓存未命中的生产调用完成；没有Task、队列、await、取消注册或UI发布。 | 参数来自原缓存成图方法，Box存入既有NSCache；命中复用原Box.image。缓存覆盖、驱逐或条目退出解除该Box的image持有；若结果窗或其它原消费者仍引用同一CGImage，则由各自原出口解除。 |

缓存初始化沿原11–17行配置countLimit=12；此为原缓存策略，本节不把它写成同时驻留图像的硬性数量。主识别任务与结果窗重新识别任务仍在既有MainActor发布路径调用缓存，具体线程/取消条件沿前述完整识别体及32键节，不给同步Box初始化附加新的调度语义。

关结果窗/换图会解除窗口及控制器根，见32键节；这些动作不清此缓存。任务取消按原任务出口处理，Box本身没有取消槽；缓存条目退出时机、像素驻留与2GB现场关联沿原TODO。多个持有者保存同一对象，未据其数量推导像素副本。

两项实现证据建议REVIEWED_OK，无新增确定源码缺陷。image按已转交的实际身份供Plato匹配；init仅待实际产物完整键与本节源位置对应，源码执行体证据已经齐全。本节源码diff=0并停写，待补的只是原产物字段，不重读未变全文。

## Plato原扫描器四项漏列补证：Capture三键（身份已齐；独立稳定增量）

本节承接1512–1539行的OCR缓存证据。Plato现已确认Box.init的原完整身份，前节“待完整键”状态由本节补齐；本次三键源码结论均为REVIEWED_OK，源码diff=0。第四键Header.schema在原`work/storage-window-lifecycle-8daf1e6f.md`新增节交付，合计三项stored声明、一项init执行体；不再登记为原32键增量。

### 实际原键、执行体类别与阅读版

下列file/owner/kind/name/signature/has_body/property_kind/line来自主协调转交的Plato原扫描器输出；module与原同文件行对应。init未提供的property_kind不补造，原lines/complexity/初始review字段由Plato保留实际产物值。

```json
[
{"module":"Capture","file":"Features/Capture/OCR/OCRService.swift","owner":"Box","kind":"let","name":"image","signature":"let image: CGImage","has_body":0,"property_kind":"stored","line":13,"read_revision":"0f00f957bfc80946ee0516fb2d7412295f0f78fa"},
{"module":"Capture","file":"Features/Capture/OCR/OCRService.swift","owner":"Box","kind":"init","name":"init","signature":"init(_ image: CGImage)","has_body":1,"line":13,"read_revision":"0f00f957bfc80946ee0516fb2d7412295f0f78fa"},
{"module":"OCRHelper","file":"OCRHelper/main.swift","owner":"BoxRequest","kind":"let","name":"boxes","signature":"let boxes: [[Double]]","has_body":0,"property_kind":"stored","line":75,"read_revision":"e7facb517cd3fc10a446030a855c7101454bc111"}
]
```

两个实际文件版均与原全文阅读版相同，当前两文件源码工作区差异0。OCRService全文及缓存持图边复用616–720、1512–1539行；OCRHelper入口、图像/crop、父级取消与一次性进程生命周期复用410–469行。只对原包没有展开的BoxRequest75–89及生产JSON75–106补读，没有重审完整文件。

### Box.image / Box.init完整体与消费者复用

完整同一行原文见1527行：`private final class Box { let image: CGImage; init(_ image: CGImage) { self.image = image } }`。image是不可变stored声明；init是完整可执行初始化体，只执行self.image = image。同步保存调用者传入的同一个CGImage引用，没有成图、重新解码、像素复制或取消逻辑。

直接消费者是原`ScreenshotOCRDirectImageStore.image(for:)`20–26：22行命中后取Box.image，24行缓存成图后Box(image)入NSCache。Box本身没有Actor或新队列，初始化同步跟随该调用栈；复用的ScreenshotManager识别发布及结果窗消费者在既有MainActor路径调用。全局cache→Box→image是长期持有根，关窗/取消没有清此缓存；缓存覆盖、驱逐或条目退出解除对应Box持有，窗口/控制器其它引用沿原换图和关闭出口各自解除。cache.countLimit=12与驱逐/驻留字段沿原TODO，不新增缓存策略，也不按引用数推导像素副本。

### BoxRequest.boxes完整声明、生产与消费

完整声明及直接解码入口是本次窄读75–81：

```swift
struct BoxRequest: Decodable { let boxes: [[Double]] }
let boxesData = (try? Data(contentsOf: URL(fileURLWithPath: boxesPath))) ?? Data()
let boxes = (try? JSONDecoder().decode(BoxRequest.self, from: boxesData))?.boxes ?? []
guard !boxes.isEmpty else {
    // 没有行就不必加载模型（省掉这次进程的 100ms 加载）
    FileHandle.standardOutput.write(Data(#"{"results":[]}"#.utf8))
    exit(0)
}
```

它是Decodable结构体的stored数组声明，初始化由合成解码完成，不是局部闭包或函数。生产者完整签名`PPOCROCREmote.static func recognize(image: CGImage, boxes: [CGRect]) -> [Result?]`，原阅读版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`：93–98将每个CGRect的x/y/width/height四项转为Double数组，以{"boxes":...}写boxes.json；102行将该路径作为helper进程参数。

helper顶层在自己的进程线程同步解码，77行临时BoxRequest的数组赋给顶层boxes，90–106旧完整循环按每行前四个Double构造CGRect、裁到bounds、同步识别。boxes只包含坐标数值，没有CGImage/CGDataProvider/Data图像背板字段；不按它的数组层数计算像素副本。数组由本次helper的顶层boxes消费到正常exit(0)，空/无效请求沿既有空结果出口提前退出。

取消沿已读父链：thorough分支的withTaskCancellationHandler取消detached任务，PPOCROCREmote检测任务取消后结束helper并等待退出，原defer清临时目录。BoxRequest本身没有异步任务或取消槽，JSON文本结果回父进程，坐标数组/原图不跨进程返回。该链未发现新增确定源码缺陷，Retina、坐标、原图裁剪及OCR流程保持。

### 本增量交付

本节3个实际完整键：2个stored声明、1个init执行体，建议REVIEWED_OK；第四个Header.schema原键及消费者见原存储包新增节。本增量源码diff=0并停写。ScreenshotManager前包仍是原单文件+9/-7、FIXED；其1021–1510行独立整合，原量测/2GB字段保留TODO。

## TransferDock：LAN-LISTENER-QUEUE源码修复（FIXED；独立稳定包）

### 阅读版、唯一源码与当前差异

唯一业务修改文件为`apps/FrsetNext/Sources/Features/TransferDock/Transfer/LanTransferServer.swift`。实际文件最后提交与B完整实现阅读版均为`0f00f957bfc80946ee0516fb2d7412295f0f78fa`；本次首次读取时该文件工作区差异为空。读取时树为`/Volumes/Lexar/Project/kitnest-performance`、分支`main`，当时仓库提交为`fbd615c678ac52405304b0a6f729d5d014d80cd1`；仓库提交只标识本次观察位置，不替换上述文件阅读版。修改后身份为该文件版加本节实际工作区diff，单文件`+7/-5`，状态FIXED。

原证据来源为`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/reviewer-b-transferdock.json`的`swift_stored_lan_server_increment.existing_source_findings`，对应普通listener在主线程与`frset.transfer.lan`队列交叉读写。本次完整补读原61–214生命周期及绑定函数、连接322–367和设置219–296、扫码566–577/1138–1172直接消费者；改后完整回读61–216及这些必要消费者。CodeGraph现有查询返回LanTransferServer、stop、selectionURL、startLocked、attemptBind、handle等原定义；实际行与关系以当前源码为准。

### 实际原键与修改后映射

以下身份来自本次读取的原`docs/00-总览/数据表/FrsetNext-函数清单.csv`。共同字段为`module=TransferDock`、`file=Features/TransferDock/Transfer/LanTransferServer.swift`、`owner=LanTransferServer`、`feature_id=TRANSFER`、`doc_path=docs/20-源码实现/Features/TransferDock/模块说明.md`。stored声明不是函数；queue原signature按产物保留，不补造类型字段。

```json
[
  {"kind":"var","name":"listener","signature":"private var listener: NWListener?","has_body":"0","property_kind":"stored","accessors":"","line":"50","lines":"0","complexity":"1","after_line":50,"source_state":"FIXED","reason":"本槽所有生产读写统一到既有queue；声明自身不变"},
  {"kind":"let","name":"queue","signature":"private let queue","has_body":"0","property_kind":"stored","accessors":"","line":"51","lines":"0","complexity":"1","after_line":51,"source_state":"REVIEWED_OK","reason":"复用frset.transfer.lan串行队列；声明自身不变"},
  {"kind":"func","name":"startIfEnabled","signature":"public func startIfEnabled()","has_body":"1","property_kind":"","accessors":"","line":"67","lines":"5","complexity":"3","after_line":67,"after_lines":5,"source_state":"FIXED"},
  {"kind":"func","name":"rotateToken","signature":"public func rotateToken()","has_body":"1","property_kind":"","accessors":"","line":"111","lines":"10","complexity":"1","after_line":111,"after_lines":12,"source_state":"FIXED"},
  {"kind":"func","name":"attemptBind","signature":"private func attemptBind(startingAt candidate: UInt16, remaining: Int)","has_body":"1","property_kind":"","accessors":"","line":"152","lines":"63","complexity":"11","after_line":154,"after_lines":63,"source_state":"FIXED"}
]
```

必要原执行体键沿相同共同字段：`func/start/public func start()`原61+3；`func/stop/public func stop()`原73+16；`func/restart/public func restart()`原92+17；`func/startLocked/private func startLocked(preferred: UInt16)`原146+5、现148+5；`func/regenerateToken/static func regenerateToken() -> String`原251+9、现253+9；`func/handle/private func handle(_ connection: NWConnection)`原322+14、现324+14。这些体沿用，不登记新增修复；其当前完整阅读及调用边见下节。

### 真实原因、调用队列与消费者

原`startIfEnabled`69在UI主线程同时读`running`与普通`listener`；`attemptBind`212在网络队列写`self.listener`。原`rotateToken`112–113由设置按钮在主线程执行cancel/置nil，与`.failed`192–193、stop/restart的队列内访问并发。原`.cancelled`205–206把对`self.listener`的判定带到main闭包，也与后续绑定赋值并发。

最小处理有三处：`startIfEnabled`保留主线程`!running`和偏好判断，监听器幂等判断复用`start→queue.async→startLocked`；`rotateToken`仅把原cancel/置nil排到同一queue，`regenerateToken`仍在调用点同步执行、Toast仍沿原UI路径；`.cancelled`在回调所在queue读listener，main闭包只赋`running=false`。没有加入新的同步队列、锁或生命周期状态。原网络处理的`private static func onMain<T>(_ body: () -> T) -> T`原546–549内部使用`DispatchQueue.main.sync`，因此本次没有从主线程对网络队列使用sync等待。

| 实际完整消费者/生产签名 | 已读位置、版本与时机 | listener或发布关系 |
| --- | --- | --- |
| `TransferDockSettingsPane.private var scanSection: some View` | `Features/TransferDock/UI/TransferDockSettingsPane.swift`219–296；文件版`8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e`，本次该文件工作区差异为空 | SwiftUI按钮在主线程：257停止、258按偏好启动、267按已保存端口重启、283重新生成token；285保持仅运行时可换码。 |
| `TransferDockContent.private func openUploadQR()` | `Features/TransferDock/UI/TransferDockView.swift`566–577；文件版`dec85856dd1c9c4aa207de222a2947435be88264`，本次该文件工作区差异为空 | 主线程按需调用startIfEnabled，再沿原waitForShareURL发布二维码。 |
| `TransferDockContent.private func showPickQR()` | 同文件1138–1164，同阅读版 | 主线程取选中文件、按需启动；selectionURL完成回调仍在main，原requestedIDs相等判断及1秒等待保持。 |
| `TransferDockContent.private func stopServiceIfStartedForTransfer()` | 同文件1167–1172，同阅读版 | 只停止由传输动作拉起的服务；stop把listener取消/置nil排到queue。 |
| `LanTransferServer.public func start()` / `private func startLocked(preferred: UInt16)` | 当前61–63/148–152；文件版加本节diff | start只排队；startLocked队列内判断listener为空，随后调用attemptBind。移除入口的跨队列重复读取后，仍由这条原实现实现幂等。 |
| `LanTransferServer.public func stop()` / `public func restart()` | 当前73–88/92–108；文件版加本节diff | 原有queue.async执行listener读取/取消/置nil；stop清selection并main发布停止状态；restart只在原有listener时重绑。 |
| `LanTransferServer.private func attemptBind(startingAt candidate: UInt16, remaining: Int)` | 当前154–216；完整前后函数见下节 | startLocked及原延迟绑定均在queue；本地listener.start(queue: queue)决定stateUpdateHandler/newConnectionHandler回调队列；194–195失败取消/置nil、214赋值以及207的取消判定均在该queue。main只更新ObservableObject发布属性。 |
| `LanTransferServer.private func handle(_ connection: NWConnection)` | 原322–335、当前324–337；原完整体本次已读 | newConnectionHandler在queue进入；connection.start沿相同queue。原300秒块持有context/connection，超时置done、cleanupBody、cancel。停止/换码只处理listener，已有连接的receive、上传等待响应与最终收尾均沿原执行体。 |
| `LanTransferServer.static func regenerateToken() -> String` | 原251–259、当前253–261；本次已读完整体 | 仍同步生成8位token并写defaults，沿既有tokenLock更新缓存；本包不更改token或页面路由语义。 |

LAN仍沿原NWParameters.tcp开放网络接口；allowLocalEndpointReuse、首选端口下限1024、remaining=9、失败后0.15秒顺延、换码后0.2秒重绑及原300秒连接截止块保持。该包完成listener跨队列读写修复；运行中启停、换码、端口占用与已有连接持续传输的实机行为留原TODO，源码状态FIXED，不登记为VERIFIED。

### 实际完整源码diff

```diff
diff --git a/apps/FrsetNext/Sources/Features/TransferDock/Transfer/LanTransferServer.swift b/apps/FrsetNext/Sources/Features/TransferDock/Transfer/LanTransferServer.swift
--- a/apps/FrsetNext/Sources/Features/TransferDock/Transfer/LanTransferServer.swift
+++ b/apps/FrsetNext/Sources/Features/TransferDock/Transfer/LanTransferServer.swift
@@ -66,7 +66,7 @@ public final class LanTransferServer: ObservableObject {
     /// （2026-10-20 用户需求：页面打开不再自动起服务，按需启动）
     public func startIfEnabled() {
         guard TransferDockPref.isOn(TransferDockPref.lanEnabled) else { return }
-        guard !running, listener == nil else { return }
+        guard !running else { return }
         start()
     }
 
@@ -109,8 +109,10 @@ public final class LanTransferServer: ObservableObject {
 
     /// 重新生成访问 token（旧二维码立即失效）
     public func rotateToken() {
-        listener?.cancel()
-        listener = nil
+        queue.async { [weak self] in
+            self?.listener?.cancel()
+            self?.listener = nil
+        }
         Self.regenerateToken()
         queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
             self?.selection = nil
@@ -202,8 +204,8 @@ public final class LanTransferServer: ObservableObject {
                     }
                 }
             case .cancelled:
-                DispatchQueue.main.async {
-                    if self.listener == nil { self.running = false }
+                if self.listener == nil {
+                    DispatchQueue.main.async { self.running = false }
                 }
             default:
                 break
```

### 修改前完整函数（实际文件版0f00f957）

```swift
    public func startIfEnabled() {
        guard TransferDockPref.isOn(TransferDockPref.lanEnabled) else { return }
        guard !running, listener == nil else { return }
        start()
    }

    public func rotateToken() {
        listener?.cancel()
        listener = nil
        Self.regenerateToken()
        queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.selection = nil
            self?.startLocked(preferred: TransferDockPref.lanPort)
        }
        Toast.show("已生成新二维码，旧链接失效", icon: "qrcode")
    }

    private func attemptBind(startingAt candidate: UInt16, remaining: Int) {
        guard let nwPort = NWEndpoint.Port(rawValue: candidate) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.includePeerToPeer = false
        // 刻意监听所有接口：本服务就是给同一 Wi-Fi 的手机扫码用的，
        // 不要按「HTTP 服务应绑 127.0.0.1」给它加 requiredLocalEndpoint——
        // 那样二维码会立刻失效。本机专用的 MCP / WebDAV 已在各自文件里绑回环。

        let listener: NWListener
        do {
            listener = try NWListener(using: params, on: nwPort)
        } catch {
            if remaining > 0, candidate < UInt16.max { attemptBind(startingAt: candidate + 1, remaining: remaining - 1) }
            return
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let ip = Self.lanIPv4() ?? "127.0.0.1"
                let url = "http://\(ip):\(candidate)/s/\(Self.tokenCache)/"
                DispatchQueue.main.async {
                    self.running = true
                    self.port = candidate
                    self.shareURL = url
                    // v291：连接页与直传页共用同一个监听器与 token
                    self.connectURL = "http://\(ip):\(candidate)/c/\(Self.tokenCache)/"
                    self.statusText = "手机与本机在同一 Wi-Fi 即可扫码传输"
                    if candidate != TransferDockPref.lanPort {
                        TransferDockPref.lanPort = candidate  // 顺延后的端口写回，避免每次重新试
                    }
                }
                Log.info("TransferDock", "局域网直传已就绪（端口 \(candidate)）")
            case .failed(let error):
                Log.warn("TransferDock", "局域网直传端口 \(candidate) 绑定失败：\(error)")
                self.listener?.cancel()
                self.listener = nil
                if remaining > 0, candidate < UInt16.max {
                    self.queue.asyncAfter(deadline: .now() + 0.15) {
                        self.attemptBind(startingAt: candidate + 1, remaining: remaining - 1)
                    }
                } else {
                    DispatchQueue.main.async {
                        self.running = false
                        self.statusText = "端口被占用，请到设置里换一个端口"
                    }
                }
            case .cancelled:
                DispatchQueue.main.async {
                    if self.listener == nil { self.running = false }
                }
            default:
                break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }
```

### 修改后完整函数（文件版加上述+7/-5工作区diff）

```swift
    public func startIfEnabled() {
        guard TransferDockPref.isOn(TransferDockPref.lanEnabled) else { return }
        guard !running else { return }
        start()
    }

    public func rotateToken() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
        }
        Self.regenerateToken()
        queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.selection = nil
            self?.startLocked(preferred: TransferDockPref.lanPort)
        }
        Toast.show("已生成新二维码，旧链接失效", icon: "qrcode")
    }

    private func attemptBind(startingAt candidate: UInt16, remaining: Int) {
        guard let nwPort = NWEndpoint.Port(rawValue: candidate) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.includePeerToPeer = false
        // 刻意监听所有接口：本服务就是给同一 Wi-Fi 的手机扫码用的，
        // 不要按「HTTP 服务应绑 127.0.0.1」给它加 requiredLocalEndpoint——
        // 那样二维码会立刻失效。本机专用的 MCP / WebDAV 已在各自文件里绑回环。

        let listener: NWListener
        do {
            listener = try NWListener(using: params, on: nwPort)
        } catch {
            if remaining > 0, candidate < UInt16.max { attemptBind(startingAt: candidate + 1, remaining: remaining - 1) }
            return
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let ip = Self.lanIPv4() ?? "127.0.0.1"
                let url = "http://\(ip):\(candidate)/s/\(Self.tokenCache)/"
                DispatchQueue.main.async {
                    self.running = true
                    self.port = candidate
                    self.shareURL = url
                    // v291：连接页与直传页共用同一个监听器与 token
                    self.connectURL = "http://\(ip):\(candidate)/c/\(Self.tokenCache)/"
                    self.statusText = "手机与本机在同一 Wi-Fi 即可扫码传输"
                    if candidate != TransferDockPref.lanPort {
                        TransferDockPref.lanPort = candidate  // 顺延后的端口写回，避免每次重新试
                    }
                }
                Log.info("TransferDock", "局域网直传已就绪（端口 \(candidate)）")
            case .failed(let error):
                Log.warn("TransferDock", "局域网直传端口 \(candidate) 绑定失败：\(error)")
                self.listener?.cancel()
                self.listener = nil
                if remaining > 0, candidate < UInt16.max {
                    self.queue.asyncAfter(deadline: .now() + 0.15) {
                        self.attemptBind(startingAt: candidate + 1, remaining: remaining - 1)
                    }
                } else {
                    DispatchQueue.main.async {
                        self.running = false
                        self.statusText = "端口被占用，请到设置里换一个端口"
                    }
                }
            case .cancelled:
                if self.listener == nil {
                    DispatchQueue.main.async { self.running = false }
                }
            default:
                break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }
```

### 稳定边界与交接

本包3个函数FIXED，关联listener stored原键取得统一队列消费者证据；queue及其它必要执行体复用原实现。源码与必要消费者已完整回读，源码停写；编译、共享CSV/模块文档/索引与Git由Plato统一处理，实机与量测沿原TODO。本节追加到原Capture专项MD仅用于TransferDock定向包交接，不新增平行模块报告。

正式接收者为Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。本轮在ALL_TOOLS按名称实际查找，运行时未提供multi_agent/send_input；本线程给主协调准确路径与稳定行范围，转上述入口，不重试已归档27或App跨线程投递。

## Clipboard：AirDrop条目全部文件投递（FIXED；独立稳定包）

### 当前原表、旧成果与阅读版

本轮原表`docs/00-总览/数据表/FrsetNext-函数清单.csv`中module=Clipboard的NEEDS_FIX实际仅1键：`Features/Clipboard/UI/ClipboardSectionView.swift#ClipboardItem#var#airDropFileURLCandidate#public var airDropFileURLCandidate: URL?`。旧五键lineCount/firstLineBrief/displayTitle/detailText/imageSizeText当前均为FIXED，已由`4f2ed858167a656868659de866702b3407a3de1a`整合；复用`work/clipboard-five-crlf-px-2ca638d2.md`，不重改。该原包477–491行保存单URL与LF多文件的完整原因，当前仍吻合。

唯一源码树`/Volumes/Lexar/Project/kitnest-performance`、分支main，本次观察仓库提交`8bc881adb144b86e3f5f85b00c803b0028bc6a53`。两个业务文件首次读取时均无工作区差异：ClipboardSectionView.swift实际文件版`4f2ed858167a656868659de866702b3407a3de1a`，ClipboardTableHostView.swift实际文件版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`。原getter审阅版`fe70399236af2fdecccbce3844584ff923eb240c`保留；修复后的身份分别为上述实际文件版加本节工作区diff，不替换成仓库HEAD。

本轮用户明确按已有多文件卡片语义完整发送，不再停留于原待选业务分支。实现仅迁移原候选/投递属性到URL数组，并同步两个直接菜单消费者；实际2文件`+19/-18`，4个改动体对应1个缺陷，源码状态FIXED。

### 完整原键与现实现映射

共同字段：`module=Clipboard`、`feature_id=CLIPBOARD`、`doc_path=docs/20-源码实现/Features/Clipboard/模块说明.md`。以下原身份及原状态从本轮原CSV取得；新命名由本次源码改动产生，后续行/索引由Plato原生成器整合，不自行修改原表。

```json
[
  {
    "file": "Features/Clipboard/UI/ClipboardSectionView.swift",
    "owner": "ClipboardItem",
    "kind": "var",
    "name": "airDropFileURLCandidate",
    "signature": "public var airDropFileURLCandidate: URL?",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "218",
    "lines": "13",
    "complexity": "7",
    "previous_review_status": "NEEDS_FIX",
    "previous_reviewed_revision": "fe70399236af2fdecccbce3844584ff923eb240c",
    "read_revision": "4f2ed858167a656868659de866702b3407a3de1a",
    "after_name": "airDropFileURLCandidates",
    "after_signature": "public var airDropFileURLCandidates: [URL]",
    "after_line": 218,
    "after_lines": 12,
    "source_status": "FIXED"
  },
  {
    "file": "Features/Clipboard/UI/ClipboardSectionView.swift",
    "owner": "ClipboardItem",
    "kind": "var",
    "name": "airDropFileURL",
    "signature": "public var airDropFileURL: URL?",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "233",
    "lines": "4",
    "complexity": "3",
    "previous_review_status": "REVIEWED_OK",
    "previous_reviewed_revision": "fe70399236af2fdecccbce3844584ff923eb240c",
    "read_revision": "4f2ed858167a656868659de866702b3407a3de1a",
    "after_name": "airDropFileURLs",
    "after_signature": "public var airDropFileURLs: [URL]",
    "after_line": 232,
    "after_lines": 4,
    "source_status": "FIXED"
  },
  {
    "file": "Features/Clipboard/UI/ClipboardSectionView.swift",
    "owner": "ClipboardRowMenuContent",
    "kind": "var",
    "name": "actions",
    "signature": "private var actions: [ClipboardMenuActionItem]",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "320",
    "lines": "49",
    "complexity": "8",
    "previous_review_status": "REVIEWED_OK",
    "previous_reviewed_revision": "fe70399236af2fdecccbce3844584ff923eb240c",
    "read_revision": "4f2ed858167a656868659de866702b3407a3de1a",
    "after_line": 319,
    "after_lines": 50,
    "source_status": "FIXED"
  },
  {
    "file": "Features/Clipboard/UI/ClipboardTableHostView.swift",
    "owner": "ClipboardNativeMenuPresenter",
    "kind": "func",
    "name": "presentMenu",
    "signature": "public func presentMenu(for item: ClipboardItem, at location: CGPoint, in view: NSView, selectedItems: [ClipboardItem] = [])",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "916",
    "lines": "91",
    "complexity": "13",
    "previous_review_status": "REVIEWED_OK",
    "previous_reviewed_revision": "70030300",
    "read_revision": "0f00f957bfc80946ee0516fb2d7412295f0f78fa",
    "after_line": 916,
    "after_lines": 92,
    "source_status": "FIXED"
  }
]
```

### 已确证生产、菜单与系统发送链

| 完整签名/必要消费体 | 实际阅读版与位置 | 真实格式、时机与传递 |
| --- | --- | --- |
| `ClipboardPasteboardReader.private func readFiles(types: [NSPasteboard.PasteboardType], source: String?) -> ClipboardReadResult?` | Store/ClipboardPasteboardReader.swift，`25670d106e59b4f5095ab9bae6bc98f1116c03df`，127–152完整体 | 从系统粘贴板读取文件URL；140–141将多个path按LF连接为content，149另存本次fileURLs。该生产格式为多文件卡片原实现。 |
| `ClipboardManager.public func copy(_ item: ClipboardItem, autoPaste: Bool? = nil, asPlainText: Bool = false, successMessage: String? = nil) -> String?` | Store/ClipboardManager.swift，`4f2ed858167a656868659de866702b3407a3de1a`，648–724完整体 | 657–658将.file正文按LF拆分并转为URL；697–698把整个数组写回NSPasteboard。证明原复制行为已是单条目全部文件。 |
| `ClipboardContentActions.static func items(for item: ClipboardItem) -> [ClipboardMenuActionItem]`及`quickActions(for:)` | UI/ClipboardSectionView.swift，文件版同本包，原666–690完整体 | .file在items中直接返回空内容工具数组；它不把文件条目变成单路径，也未另设AirDrop发送器。真正的AirDrop入口为同文件actions和原生presentMenu。 |
| `ClipboardRowMenuContent.private var actions: [ClipboardMenuActionItem]` | 原320–368、现319–368，完整前后见后文 | SwiftUI构建菜单时仅计算无磁盘候选数组；点击时重新读取投递数组，沿原失败Toast返回，否则通知中传递全部urls。其它复制、粘贴、预览与管理动作保持。 |
| `ClipboardNativeMenuPresenter.public func presentMenu(for item: ClipboardItem, at location: CGPoint, in view: NSView, selectedItems: [ClipboardItem] = [])` | UI/ClipboardTableHostView.swift，原916–1006、现916–1007，完整前后见后文 | AppKit主线程构造菜单，沿原实际文件存在性求enabled；点击重新读取并传递全部urls。selectedItems仅用于原编号清单动作，不扩大为空投其它卡片。 |
| `AppBootstrap.static func start()`内.frsetAirDropFiles观察者完整闭包 | App/AppBootstrap.swift，`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，86–94 | 原观察者指定queue:.main，解包userInfo["urls"]为[URL]后原样调用AirDropSendEngine.send(urls:)；该闭包本次窄读完整，不声称重读整个start。 |
| `AirDropSendEngine.public static func send(urls: [URL], relativeTo view: NSView? = nil) -> Bool` | Features/TransferDock/Cast/TransferCastEngines.swift，`d40e4b88d73ce6e6138155e21ac0722d96f7353b`，98–121完整体 | 原生发送接口已支持URL数组。服务可用时直接beginSend；需准备服务时由原serviceQueue准备，再main发布，捕获并传递同一数组。 |
| `AirDropSendEngine.private static func beginSend(_ service: NSSharingService, urls: [URL])` | 同文件124–134完整体，同阅读版 | 原main异步0.12秒后service.perform(withItems: urls)，发送数组没有收缩到first。引擎现有UI及服务缓存生命周期只读沿用。 |

本次候选.file分支使用与copy相同的`split(separator: "\n")`，保持原路径顺序及空分段规则，不trim有效路径字符。图片仍取imagePath，文本/富文本/URL条目仍取textPath；原单附件仅变为单元素数组。候选属性不读盘；投递属性把原单文件存在性判断扩展到条目所有文件，任一缺失返回空数组，不过滤掉缺失文件后部分发送。空条目仍不发送，SwiftUI沿原Toast，原生菜单沿原禁用/点击无发送行为。

上述数组和URL值没有引入图片解码、额外文件复制、缓存或后台任务；菜单点击按原时机重新求值。两个菜单消费点已迁移到同一对数组属性，旧单URL声明/调用已移除，保留原历史说明中的单URL名称。系统观察者及引擎无需源码改动。

### 实际完整源码diff

```diff
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift
index 25accedd..01d26dad 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift
@@ -207,7 +207,7 @@ public struct ClipboardMenuActionItem: Identifiable {
 }
 
 /// 剪贴板条目 → 可投递文件（v112 空投联动；两个菜单实现共用）
-/// 图片 → 图片文件；文件 → 原文件；文本/富文本/URL → 文本文件。磁盘上不存在则 nil。
+/// 图片 → 图片文件；文件 → 全部原文件；文本/富文本/URL → 文本文件。任一文件不存在则不投递。
 extension ClipboardItem {
     /// v260（滚动掉帧修复）：**不碰磁盘**的候选路径。
     ///
@@ -215,24 +215,23 @@ extension ClipboardItem {
     /// 打一次磁盘（最多两次 stat）。右键菜单内容是随行 body 一起展开的，
     /// 滚动时每帧几十行 × 同步 stat —— 这是悬浮剪贴板滚动掉帧的主因。
     /// 这里只按路径拼 URL（纯字符串），存在性交由点击时再判断。
-    public var airDropFileURLCandidate: URL? {
+    public var airDropFileURLCandidates: [URL] {
         switch type {
         case .image:
-            if let p = imagePath, !p.isEmpty { return ClipboardFileStore.url(forRelativePath: p) }
-            return nil
+            if let p = imagePath, !p.isEmpty { return [ClipboardFileStore.url(forRelativePath: p)] }
+            return []
         case .file:
-            if let c = content, !c.isEmpty { return URL(fileURLWithPath: c) }
-            return nil
+            return (content ?? "").split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
         case .text, .richtext, .url:
-            if let p = textPath, !p.isEmpty { return ClipboardFileStore.url(forRelativePath: p) }
-            return nil
+            if let p = textPath, !p.isEmpty { return [ClipboardFileStore.url(forRelativePath: p)] }
+            return []
         }
     }
 
     /// 真正投递用：确认文件还在磁盘上（低频路径，允许 stat）
-    public var airDropFileURL: URL? {
-        guard let url = airDropFileURLCandidate else { return nil }
-        return FileManager.default.fileExists(atPath: url.path) ? url : nil
+    public var airDropFileURLs: [URL] {
+        let urls = airDropFileURLCandidates
+        return urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? urls : []
     }
 }
 
@@ -333,16 +332,17 @@ public struct ClipboardRowMenuContent: View {
                 }
             },
             // v112 空投联动：条目文件 → 系统空投面板（经通知走 App 层接线）
-            // v260：构造菜单时不再 stat 磁盘（airDropFileURLCandidate 只拼路径），
+            // v260：构造菜单时不再 stat 磁盘（airDropFileURLCandidates 只拼路径），
             // 真正投递前才确认文件还在——滚动时每行少两次同步 IO。
             ClipboardMenuActionItem(id: "airDrop", title: "隔空投送", systemImage: "dot.radiowaves.left.and.right",
-                                    isEnabled: item.airDropFileURLCandidate != nil) {
-                guard let url = item.airDropFileURL else {
+                                    isEnabled: !item.airDropFileURLCandidates.isEmpty) {
+                let urls = item.airDropFileURLs
+                guard !urls.isEmpty else {
                     Toast.show("文件已不在原位置，无法隔空投送", icon: "exclamationmark.triangle")
                     return
                 }
                 NotificationCenter.default.post(name: .frsetAirDropFiles, object: nil,
-                                                userInfo: ["urls": [url]])
+                                                userInfo: ["urls": urls])
             },
             ClipboardMenuActionItem(id: "edit", title: "编辑", systemImage: "pencil") {
                 ClipboardItemEditWindowRecord.open(for: item)
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardTableHostView.swift b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardTableHostView.swift
index b49d9069..b46519d1 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardTableHostView.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardTableHostView.swift
@@ -950,10 +950,11 @@ public final class ClipboardNativeMenuPresenter: NSObject {
             }
         }
         // v112 空投联动（与 ClipboardRowMenuContent 的 SwiftUI 菜单同款）
-        addItem("隔空投送", systemImage: "dot.radiowaves.left.and.right", enabled: item.airDropFileURL != nil) {
-            if let url = item.airDropFileURL {
+        addItem("隔空投送", systemImage: "dot.radiowaves.left.and.right", enabled: !item.airDropFileURLs.isEmpty) {
+            let urls = item.airDropFileURLs
+            if !urls.isEmpty {
                 NotificationCenter.default.post(name: .frsetAirDropFiles, object: nil,
-                                                userInfo: ["urls": [url]])
+                                                userInfo: ["urls": urls])
             }
         }
         addItem("编辑", systemImage: "pencil") { ClipboardItemEditWindowRecord.open(for: item) }
```

### 修改前完整体：ClipboardSectionView.swift

```swift
    public var airDropFileURLCandidate: URL? {
        switch type {
        case .image:
            if let p = imagePath, !p.isEmpty { return ClipboardFileStore.url(forRelativePath: p) }
            return nil
        case .file:
            if let c = content, !c.isEmpty { return URL(fileURLWithPath: c) }
            return nil
        case .text, .richtext, .url:
            if let p = textPath, !p.isEmpty { return ClipboardFileStore.url(forRelativePath: p) }
            return nil
        }
    }

    public var airDropFileURL: URL? {
        guard let url = airDropFileURLCandidate else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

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
            // v260：构造菜单时不再 stat 磁盘（airDropFileURLCandidate 只拼路径），
            // 真正投递前才确认文件还在——滚动时每行少两次同步 IO。
            ClipboardMenuActionItem(id: "airDrop", title: "隔空投送", systemImage: "dot.radiowaves.left.and.right",
                                    isEnabled: item.airDropFileURLCandidate != nil) {
                guard let url = item.airDropFileURL else {
                    Toast.show("文件已不在原位置，无法隔空投送", icon: "exclamationmark.triangle")
                    return
                }
                NotificationCenter.default.post(name: .frsetAirDropFiles, object: nil,
                                                userInfo: ["urls": [url]])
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
```

### 修改后完整体：ClipboardSectionView.swift

```swift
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

    public var airDropFileURLs: [URL] {
        let urls = airDropFileURLCandidates
        return urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? urls : []
    }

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
```

### 修改前完整体：ClipboardTableHostView.swift

```swift
    public func presentMenu(for item: ClipboardItem, at location: CGPoint, in view: NSView,
                            selectedItems: [ClipboardItem] = []) {
        let menu = NSMenu()
        let manager = ClipboardManager.shared
        let tagStore = TagStore.shared
        let canSummarize = ClipboardSummaryExecutionCoordinator.shared.isAvailable

        func addItem(_ title: String, systemImage: String?, enabled: Bool = true, _ action: @escaping () -> Void) {
            let menuItem = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = BlockMenuItemAction(action)
            menuItem.isEnabled = enabled
            if let systemImage {
                menuItem.image = Self.symbol(systemImage)
            }
            menu.addItem(menuItem)
        }

        addItem("复制", systemImage: "doc.on.doc") { manager.copy(item) }
        addItem("粘贴", systemImage: "return.left") { manager.copy(item, autoPaste: true) }
        addItem("预览", systemImage: "eye") {
            _ = ServiceLocator.panelPreview?.presentPreview(
                for: item, anchorRectInWindow: view.convert(view.bounds, to: nil),
                anchorView: view, isFloatingSource: false)
        }
        for action in ClipboardContentActions.items(for: item) {
            addItem(action.title, systemImage: action.systemImage, action.action)
        }
        if !selectedItems.isEmpty {
            addItem("复制为编号清单…", systemImage: "list.number") {
                ServiceLocator.panelPreview?.dismissPreview()
                PanelController.shared.hide {
                    Task { @MainActor in RecentClipboardWindowController.shared.show(items: selectedItems, format: .numbered) }
                }
            }
        }
        // v112 空投联动（与 ClipboardRowMenuContent 的 SwiftUI 菜单同款）
        addItem("隔空投送", systemImage: "dot.radiowaves.left.and.right", enabled: item.airDropFileURL != nil) {
            if let url = item.airDropFileURL {
                NotificationCenter.default.post(name: .frsetAirDropFiles, object: nil,
                                                userInfo: ["urls": [url]])
            }
        }
        addItem("编辑", systemImage: "pencil") { ClipboardItemEditWindowRecord.open(for: item) }
        addItem("重命名", systemImage: "character.cursor.ibeam") { ClipboardItemEditWindowRecord.open(for: item) }
        addItem(item.isFavorite ? "取消收藏" : "收藏", systemImage: item.isFavorite ? "star.fill" : "star") {
            manager.toggleFavorite(item)
        }
        addItem(item.isNote ? "取消已存" : "标记为已存", systemImage: item.isNote ? "bookmark.fill" : "bookmark") {
            manager.setNote(item, isNote: !item.isNote)
        }
        addItem("AI 摘要", systemImage: "sparkles", enabled: canSummarize) {
            Task { _ = try? await ClipboardSummaryExecutionCoordinator.shared.summarizeAndWriteBack(item) }
        }

        // 标签子菜单（specs/14 §3.6：标签菜单 + 全标签哨兵语义；新建标签走编辑窗，TODO 注释）
        let tagMenu = NSMenu(title: "标签")
        for tag in tagStore.tags {
            let tagItem = NSMenuItem(title: tag.name, action: #selector(menuAction(_:)), keyEquivalent: "")
            tagItem.target = self
            tagItem.representedObject = BlockMenuItemAction {
                tagStore.toggle(tagID: tag.id, dedupeKey: item.dedupeKey)
            }
            tagItem.state = item.tagIDs.contains(tag.id) ? .on : .off
            tagItem.image = Self.symbol("tag")   // v129（内存）：同上，符号缓存复用
            tagMenu.addItem(tagItem)
        }
        if tagStore.tags.isEmpty {
            let empty = NSMenuItem(title: "暂无标签", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            tagMenu.addItem(empty)
        }
        tagMenu.addItem(.separator())
        let manageTags = NSMenuItem(title: "管理标签…", action: #selector(menuAction(_:)), keyEquivalent: "")
        manageTags.target = self
        manageTags.representedObject = BlockMenuItemAction {
            NotificationCenter.default.post(name: TagStore.manageRequestedNotification, object: "panel")
        }
        tagMenu.addItem(manageTags)
        let tagRoot = NSMenuItem(title: "标签", action: nil, keyEquivalent: "")
        tagRoot.submenu = tagMenu
        menu.addItem(tagRoot)

        menu.addItem(.separator())
        addItem("删除", systemImage: "trash") {
            manager.delete(item)
        }

        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: location, in: view)
    }
```

### 修改后完整体：ClipboardTableHostView.swift

```swift
    public func presentMenu(for item: ClipboardItem, at location: CGPoint, in view: NSView,
                            selectedItems: [ClipboardItem] = []) {
        let menu = NSMenu()
        let manager = ClipboardManager.shared
        let tagStore = TagStore.shared
        let canSummarize = ClipboardSummaryExecutionCoordinator.shared.isAvailable

        func addItem(_ title: String, systemImage: String?, enabled: Bool = true, _ action: @escaping () -> Void) {
            let menuItem = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = BlockMenuItemAction(action)
            menuItem.isEnabled = enabled
            if let systemImage {
                menuItem.image = Self.symbol(systemImage)
            }
            menu.addItem(menuItem)
        }

        addItem("复制", systemImage: "doc.on.doc") { manager.copy(item) }
        addItem("粘贴", systemImage: "return.left") { manager.copy(item, autoPaste: true) }
        addItem("预览", systemImage: "eye") {
            _ = ServiceLocator.panelPreview?.presentPreview(
                for: item, anchorRectInWindow: view.convert(view.bounds, to: nil),
                anchorView: view, isFloatingSource: false)
        }
        for action in ClipboardContentActions.items(for: item) {
            addItem(action.title, systemImage: action.systemImage, action.action)
        }
        if !selectedItems.isEmpty {
            addItem("复制为编号清单…", systemImage: "list.number") {
                ServiceLocator.panelPreview?.dismissPreview()
                PanelController.shared.hide {
                    Task { @MainActor in RecentClipboardWindowController.shared.show(items: selectedItems, format: .numbered) }
                }
            }
        }
        // v112 空投联动（与 ClipboardRowMenuContent 的 SwiftUI 菜单同款）
        addItem("隔空投送", systemImage: "dot.radiowaves.left.and.right", enabled: !item.airDropFileURLs.isEmpty) {
            let urls = item.airDropFileURLs
            if !urls.isEmpty {
                NotificationCenter.default.post(name: .frsetAirDropFiles, object: nil,
                                                userInfo: ["urls": urls])
            }
        }
        addItem("编辑", systemImage: "pencil") { ClipboardItemEditWindowRecord.open(for: item) }
        addItem("重命名", systemImage: "character.cursor.ibeam") { ClipboardItemEditWindowRecord.open(for: item) }
        addItem(item.isFavorite ? "取消收藏" : "收藏", systemImage: item.isFavorite ? "star.fill" : "star") {
            manager.toggleFavorite(item)
        }
        addItem(item.isNote ? "取消已存" : "标记为已存", systemImage: item.isNote ? "bookmark.fill" : "bookmark") {
            manager.setNote(item, isNote: !item.isNote)
        }
        addItem("AI 摘要", systemImage: "sparkles", enabled: canSummarize) {
            Task { _ = try? await ClipboardSummaryExecutionCoordinator.shared.summarizeAndWriteBack(item) }
        }

        // 标签子菜单（specs/14 §3.6：标签菜单 + 全标签哨兵语义；新建标签走编辑窗，TODO 注释）
        let tagMenu = NSMenu(title: "标签")
        for tag in tagStore.tags {
            let tagItem = NSMenuItem(title: tag.name, action: #selector(menuAction(_:)), keyEquivalent: "")
            tagItem.target = self
            tagItem.representedObject = BlockMenuItemAction {
                tagStore.toggle(tagID: tag.id, dedupeKey: item.dedupeKey)
            }
            tagItem.state = item.tagIDs.contains(tag.id) ? .on : .off
            tagItem.image = Self.symbol("tag")   // v129（内存）：同上，符号缓存复用
            tagMenu.addItem(tagItem)
        }
        if tagStore.tags.isEmpty {
            let empty = NSMenuItem(title: "暂无标签", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            tagMenu.addItem(empty)
        }
        tagMenu.addItem(.separator())
        let manageTags = NSMenuItem(title: "管理标签…", action: #selector(menuAction(_:)), keyEquivalent: "")
        manageTags.target = self
        manageTags.representedObject = BlockMenuItemAction {
            NotificationCenter.default.post(name: TagStore.manageRequestedNotification, object: "panel")
        }
        tagMenu.addItem(manageTags)
        let tagRoot = NSMenuItem(title: "标签", action: nil, keyEquivalent: "")
        tagRoot.submenu = tagMenu
        menu.addItem(tagRoot)

        menu.addItem(.separator())
        addItem("删除", systemImage: "trash") {
            manager.delete(item)
        }

        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: location, in: view)
    }
```

### 稳定边界与Plato交接

源码实际差异：ClipboardSectionView.swift `+15/-15`；ClipboardTableHostView.swift `+4/-3`；合计`+19/-18`。4个完整改动体、LF复制生产者、内容动作分派、App通知消费者、原系统发送函数及必要直接关系已读回；源码停写，状态仅FIXED。

本轮原Clipboard唯一NEEDS_FIX已有此源码处理；旧五FIXED沿原提交复用，不从剩余未审键推断全模块完成。两菜单多文件发送、文件缺失反馈和系统分享界面的实际行为保留原UI/量测TODO；编译、共享表/模块文档/索引及Git交Plato串行整合。

正式接收者仍为Plato `01a23eb2-02b4-7311-89c0-926cf108251c`；本轮ALL_TOOLS实际按send_input/multi_agent查找结果为空，因此交本线程准确稳定路径及行范围，由主协调转交，不发App跨线程消息。





## 现行待修复排除与长图帧流stored十键（独立只读增量）

### 原表与已交成果排除

本轮串行读取原函数表及函数审阅台账；两者实际文件提交均为`c862ec5bffb1ef18cdbab92996d7a814bb6f101c`，读取时均无工作区diff。函数表与台账各只有1个NEEDS_FIX：`Features/Clipboard/UI/ClipboardSectionView.swift#ClipboardItem#var#airDropFileURLCandidate#public var airDropFileURLCandidate: URL?`。该键已由本文件1853–2409的FIXED稳定包处理并由主协调转Plato，属于待导入成果；排除后其它模块现存NEEDS_FIX为0。函数表63个NEEDS_MEASUREMENT保持原量测TODO，不转为源码缺陷。Clipboard两文件继续停写。

本节选取原表真正未读的LongScreenshotFrameStream十个stored声明，排除前批32/31/12/15键及Box补证，不重复计数。现有CodeGraph只读query已定位FrameStream.start/stop/stream及字段；声明初始化和必要完整消费者以实际源文件为准。沿路径无新增目录AGENTS，项目根和三份已读未变技能继续适用。

### 实际读取版与原键

| 实际项目相对文件 | 文件最后提交 | 工作区diff |
| --- | --- | --- |
| apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotFrameStream.swift | `d2730596f4c9461feef9365a3cd029534c0d16e8` | 0 |
| apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift | `c798d663b50ff996aada21777a98ecf902f5454f` | 0；复用原会话执行体，只补持有/退场边 |

下列10键共同原字段：`module=Capture,file=Features/Capture/LongScreenshot/LongScreenshotFrameStream.swift,owner=LongScreenshotFrameStream,has_body=0,property_kind=stored,accessors=,lines=0,complexity=1,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md,perf_priority=,review_status=NOT_REVIEWED,reviewed_revision=,review_note=,action=,measurement=,perf_issue=,review2=,review3=`。逐行kind/name/signature/line与共同字段组成实际完整原键。执行体类别为类型内存储声明/初始化，无独立函数体；建议状态REVIEWED_OK，阅读版为FrameStream实际文件版，不将旧执行体审阅版或当前仓库HEAD套到本批声明。

| kind | 原name | 原完整signature | 原line | 初始化、消费者与释放出口 |
| --- | --- | --- | ---: | --- |
| let | `lock` | `private let lock` | 24 | 初值NSLock()；start43–47/51/55/100–105、stop120–127、latestFrame133–136、latestFrameAge143–145及帧回调168–173共享此锁。锁不跨SCK await；随帧流对象退场。 |
| var | `latest` | `private var latest: CGImage?` | 25 | 可选槽初值nil；帧回调171以本轮cg覆盖，latestFrame134读取局部并返回；stop126置nil，回调170在同锁内先判stopped，停流后在途转换不再写回。调用方取得的局部图仍有自己的持有期。 |
| var | `latestAt` | `private var latestAt: CFAbsoluteTime` | 26 | 初值0；帧回调172与latest同锁更新时间，latestFrame135按maxAge筛选，latestFrameAge144读取。stop不归零该数值，但同时清latest；过期时间标量不持图。当前长图目录没有latestFrameAge外部调用。 |
| var | `stream` | `private var stream: SCStream?` | 27 | 可选SCStream槽初值nil；start102只在generation仍匹配的同一锁段发布。stop123–128取走、置nil并在锁外以原Task await stopCapture；启动中被停则106–109直接停本地s，不再赋回槽。 |
| let | `queue` | `private let queue` | 28 | 初值DispatchQueue(label:"com.frset.long-screenshot.frames",qos:.userInitiated)，原串行帧回调队列；start96作为sampleHandlerQueue传入，stream(_:didOutputSampleBuffer:of:)在该队列转换/交接帧。每个实例初始化一次，不创建新队列。 |
| var | `isConnected` | `private var isConnected` | 29 | 初值false；start103在同锁发布stream时设true，stop125设false；connected30同锁读取，Session.captureTick355在无新鲜帧时据此选择原stale分支。该布尔值不持图。 |
| var | `loggedFrameSize` | `private var loggedFrameSize` | 31 | 初值false；仅原串行帧回调163–166在第一次成功转换后设true并记尺寸，之后不重复日志。它不保存CGImage或CMSampleBuffer，也未跨队列新增读写。 |
| var | `startRequested` | `private var startRequested` | 32 | 初值false；start44–46在创建Task前同锁防重复并设true，单实例不重开；启动失败/找不到显示器后沿原Session同步抓帧路径，不补自动重试。标志与stopped共同拒绝迟到start。 |
| var | `stopped` | `private var stopped` | 33 | 初值false；stop122在原锁内永久设true，start44拒绝已停实例，帧回调170拒绝停流后的cg。Session每次start185创建新FrameStream对象，不复用已停实例。 |
| var | `startGeneration` | `private var startGeneration` | 37 | 初值0；start43–47在Task入队前保存本代，51/55分别筛执行和共享内容await返回，100–105把最后判断与stream/isConnected发布合在一个锁段。stop121递增，迟到startCapture结果走106–109停本地流。 |

### 完整执行体与必要Session交接

FrameStream下列完整执行体及访问器已对应当前读取版补足10声明所需的写入/读取/退出边；原表状态与历史审阅版保留，不把它们重复计入本节10键。

| 完整原signature | 原line+lines | 原状态/原reviewed_revision |
| --- | --- | --- |
| `var connected: Bool` | 30+1 | REVIEWED_OK / `cfa1de4b` |
| `func start(displayID: CGDirectDisplayID, selectionRectCG: CGRect)` | 41+77 | FIXED / `47e72939+wt` |
| `func stop()` | 119+11 | REVIEWED_OK / `bca8ea49+wt` |
| `func latestFrame(maxAge: CFAbsoluteTime = 0.5) -> CGImage?` | 132+8 | REVIEWED_OK / `70030300` |
| `var latestFrameAge: CFAbsoluteTime` | 142+7 | REVIEWED_OK / `a76e963b08839572257b18dd63c77883c147d999` |
| `func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType)` | 152+22 | REVIEWED_OK / `70030300` |

原FrameStream.start创建的Task先weak捕获self，取得self后跨SCK await持有该对象；源码没有该Task句柄或Task.cancel调用，停止依靠原generation/stopped协议。停止发生在Task首次执行前、共享内容await中、startCapture await中时均有对应比较；最后判断与发布同锁。停止请求不等同SCK异步操作已经完成；待await返回后原局部self/s退场，迟到成功分支实际调用stopCapture。

Session所有权：`LongScreenshotSession.frameStream`116承接实例；`func start()`179–214在185创建、186–190先锁内登记所有权，再根据isStopped/isCancelled调用fs.start，避免先启动后失去取消入口。等待首帧的原queue闭包195–213每轮203读取同一槽，nil即退出等待；205只读取latestFrame结果。

`private func captureTick(force: Bool)`原完整337+137及实际文件版c798d663沿原完整链复用，本节只补337–398的必要边：352同Session锁取frameStream，353–355消费新鲜帧/connected，374筛取消，三次采帧失败384–396依次停采样、stopFrameStream、主线程发布failed。接收的frame是getter返回的CGImage引用，后续拼接/画布已有原证据，不重开画布包。

Session原完整退出体：`deinit`166–174、`func cancel()`248–258、`func finish()`261–290和`private func stopFrameStream()`292–301。deinit先停采样再停流；cancel先置isStopped/isCancelled、停采样、停流，再发cancelled；finish在原会话队列补采后276停流，278筛取消，282–288在main且state仍active时发布完成。stopFrameStream293–297在Session锁内取走并清frameStream，锁外298–299调用fs.stop。其内部119–129再以FrameStream自己的锁清stream/isConnected/latest；两个锁不在这条交接中嵌套持有。

### 帧持有、线程与实机待办

原sampleHandlerQueue为FrameStream.queue；回调152–173筛完整屏幕帧，以VTCreateCGImageFromCVPixelBuffer取得局部cg，锁内171覆盖latest。stop清latest后，尚在转换的回调由170拒绝重新发布；其局部cg随回调结束退场。latestFrame只读出并返回既有CGImage，消费者局部frame可继续持有该对象，不能把清一个槽写成所有根同步释放。

原cfg.queueDepth=5、当前转换局部cg、latest、Session局部frame及系统stopCapture任务分别有自己的持有期；源码没有仅因latestFrame读取而重绘/复制像素的调用。本节不按槽数、引用数或帧宽高估算底层驻留，不将本链补证归因到约2GB事件；该现场继续由B负责。

原实机TODO保留：SCK停止完成延迟、在途转换实际退场、框架像素缓冲数/提供者共享及驻留、快速取消时录制指示灯回落。无UI或性能量测；不添加缓存策略、状态槽、锁、重试或代码路径。

本节新增10个原stored键的初始化/取消/持图/释放与消费者证据，无新增确定源码缺陷，实际业务源码diff=0。仅本交付MD追加，读取完成后本小包停写；共享表/模块文档/索引/Git由Plato整合。稳定路径与行范围留本线程，当前运行时没有正式send_input可用，由主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。

## CodePreview：PowerShell内置命令大小写匹配（FIXED；独立稳定包）

### 来源、唯一文件与实际版本

来源为A的`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/A-source-review-handoff.json#codepreview_lexer_storage_eighteen_increment.source_findings[0]`。本轮串行提取该原字段，保留A的18声明包身份；本节只补该确定缺陷的开发和必要连字符边，不重复申报18个新键。

唯一业务可写文件为`apps/FrsetNext/Sources/Features/CodePreview/CodeLexer.swift`，实际文件最后提交`4931b44b6a64a546ded9ede89e65c159cc0743d5`，与A原阅读版相同；首次读取该文件工作区diff=0。修复后版本为该文件版加本节工作区`+1/-1`；不以当前仓库HEAD代替。只改509行PowerShell.types原13个命令的字母大小写，函数签名和行数保持。

适用项目/上级规则及三份已读未变技能复用；CodePreview目录没有新增AGENTS。现有CodeGraph只读query定位markWordsAndNumbers142；实际完整forLanguage374–566、markWordsAndNumbers142–236、tokens48–64及必要消费者均按原文件读取并于修改后回读。

### 完整原键及修改映射

以下9项从当前原函数CSV实际读取：1个改动函数forLanguage、2个受影响stored声明types/caseInsensitive、6个必要原执行体。9项不等于本节新增9个未读键，A的18声明包按原范围独立合入。原status/reviewed_revision保留在字段中；本缺陷结果为FIXED，真实着色行为及统一编译交Plato，不能提前标VERIFIED。

```json
[
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "CodeLexer",
    "kind": "func",
    "name": "tokens",
    "signature": "public static func tokens(in code: String, language: String) -> [CodeToken]",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "48",
    "lines": "17",
    "complexity": "4",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "必要原消费者复用；diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "CodeLexer",
    "kind": "func",
    "name": "markWordsAndNumbers",
    "signature": "private static func markWordsAndNumbers(units: [UInt16], marks: inout [UInt8], spec: Spec)",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "142",
    "lines": "95",
    "complexity": "41",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "必要原消费者复用；diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "CodeLexer",
    "kind": "func",
    "name": "compress",
    "signature": "private static func compress(marks: [UInt8]) -> [CodeToken]",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "294",
    "lines": "14",
    "complexity": "6",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "必要原消费者复用；diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "CodeLexer",
    "kind": "func",
    "name": "isWordStart",
    "signature": "private static func isWordStart(_ u: UInt16) -> Bool",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "345",
    "lines": "3",
    "complexity": "7",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "必要原消费者复用；diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "CodeLexer",
    "kind": "func",
    "name": "isWordBody",
    "signature": "private static func isWordBody(_ u: UInt16) -> Bool",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "349",
    "lines": "3",
    "complexity": "4",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "必要原消费者复用；diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "Spec",
    "kind": "var",
    "name": "types",
    "signature": "var types: Set<String>",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "line": "359",
    "lines": "0",
    "complexity": "1",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "NOT_REVIEWED",
    "reviewed_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "FIXED缺陷的声明/消费者对应；声明本身diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "Spec",
    "kind": "var",
    "name": "caseInsensitive",
    "signature": "var caseInsensitive",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "line": "364",
    "lines": "0",
    "complexity": "1",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "NOT_REVIEWED",
    "reviewed_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "FIXED缺陷的声明/消费者对应；声明本身diff=0"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "Spec",
    "kind": "func",
    "name": "forLanguage",
    "signature": "static func forLanguage(_ id: String) -> Spec",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "374",
    "lines": "193",
    "complexity": "30",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "FIXED:+1/-1"
  },
  {
    "module": "CodePreview",
    "file": "Features/CodePreview/CodeLexer.swift",
    "owner": "Spec",
    "kind": "func",
    "name": "set",
    "signature": "static func set(_ text: String) -> Set<String>",
    "has_body": "1",
    "property_kind": "",
    "accessors": "",
    "line": "568",
    "lines": "3",
    "complexity": "1",
    "feature_id": "CODEPREVIEW",
    "doc_path": "docs/20-源码实现/Features/CodePreview/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "actual_file_read_revision": "4931b44b6a64a546ded9ede89e65c159cc0743d5",
    "source_change": "必要原消费者复用；diff=0"
  }
]
```

### 连字符、大小写与真实消费链

1. `CodeLanguageCatalog.all`在CodeLanguage.swift46登记id=powershell，aliases为ps1/pwsh，扩展名ps1/psm1。`public static func normalize(_ raw: String) -> String?`66–72将输入语言归一为目录id；CodeLexer.tokens51–52取specs[langID]。静态specs41–43通过CodeLanguageCatalog.all调用原Spec.forLanguage，不另建配置路径。
2. `private static func isWordStart(_ u: UInt16) -> Bool`345–347包含ASCII大小写字母；`private static func isWordBody(_ u: UInt16) -> Bool`349–351明确包含`u == 45`，即连字符。markWordsAndNumbers182–186从字母起始持续扫描isWordBody，所以原13个动词-名词命令会以完整连字符word交给后续匹配，当前没有拆词缺陷。
3. PowerShell分支513置caseInsensitive=true，扫描187把整个word.lowercased()，但旧509以混合大小写填充types；`Spec.set(_:)`568–570只按空格拆分，不做归一。因此192的Set.contains无法命中该13项；仅首字母大写且不全大写的写法可能在206–208被autoTypes归.type，掩盖实际词表未命中。全小写/全大写命令在无其它位置特征时落plain。
4. 本次仅把PowerShell.types的原13个词写成小写，使187与192使用同一字符串表示。扫描边界、其他语言配置、autoTypes、注释/字符串的首遍标记和.range计算沿原实现；没有添加语言特判、包装、缓存或另一条扫描路径。
5. 命中后193得到.type，213把完整word含连字符的区间设为该kind；`compress(marks:)`294–307压成CodeToken。`CodeHighlighter.public static func attributed(_ code: String, options: CodeRenderOptions) -> NSAttributedString`91–115在102调用tokens，109按theme.color取色；`CodeTheme.public func color(for kind: CodeTokenKind) -> NSColor`37–50的.type分支41返回原type色。

直接消费者实际文件版：`CodeHighlighter.swift=5bb6213da60fa4a7504ce75bb33bf9c5fe924167`，`CodeLanguage.swift=3f22888e139677da908faaf1425bf29f7df068ab`，`CodeTheme.swift=f85643d7cc1a8c87c90787d36654b147838369ea`。这里只窄读必要消费者，不接管A在其余CodePreview文件的只读工作。调用为普通同步函数链，按原调用线程扫描并返回token/属性字符串；本修复未引入Task、窗口或新的异步发布。

### 实际完整diff

```diff
diff --git a/apps/FrsetNext/Sources/Features/CodePreview/CodeLexer.swift b/apps/FrsetNext/Sources/Features/CodePreview/CodeLexer.swift
index 24af1264..512ceac3 100644
--- a/apps/FrsetNext/Sources/Features/CodePreview/CodeLexer.swift
+++ b/apps/FrsetNext/Sources/Features/CodePreview/CodeLexer.swift
@@ -506,7 +506,7 @@ public enum CodeLexer {
                 q("\"\'`")
             case "powershell":
                 s.keywords = set("function param if else elseif foreach for while do switch return begin process end try catch finally throw filter in not and or true false null")
-                s.types = set("Get-ChildItem Set-Location Get-Content Write-Host Write-Output Where-Object ForEach-Object Select-Object New-Item Remove-Item Copy-Item Move-Item Test-Path")
+                s.types = set("get-childitem set-location get-content write-host write-output where-object foreach-object select-object new-item remove-item copy-item move-item test-path")
                 lineComments = ["#"]
                 blockComments = [("<#", "#>")]
                 q("\"\'")
```

### 修改前完整forLanguage（374–566）

```swift
        static func forLanguage(_ id: String) -> Spec {
            var s = Spec()
            var lineComments: [String] = []
            var blockComments: [(String, String)] = []
            func q(_ chars: String) { s.quoteUnits = chars.utf16.map { $0 } }

            switch id {
            case "swift":
                s.keywords = set("func let var class struct enum protocol extension import if else guard switch case default for while repeat break continue return nil true false try catch throw throws async await actor some any in where self super init deinit public private fileprivate internal open static mutating override final lazy weak unowned typealias associatedtype subscript operator precedencegroup nonisolated convenience required dynamic indirect isolated")
                s.types = set("Int String Double Float Bool Array Dictionary Set Optional Result Void Any AnyObject Never Character UInt Int8 Int16 Int32 Int64 Error Codable Hashable Equatable Comparable Identifiable")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.supportsTripleQuote = true
                s.hasPreprocessor = true
            case "objc":
                s.keywords = set("@interface @implementation @end @property @synthesize @dynamic @protocol @class @selector @encode @try @catch @finally @throw @autoreleasepool @synchronized if else for while do switch case default break continue return self super nil YES NO id instancetype typeof sizeof")
                s.types = set("void int char float double BOOL NSInteger NSUInteger CGFloat CGRect CGPoint CGSize NSString NSArray NSDictionary NSObject NSError NSData NSURL UIView NSWindow NSColor NSFont")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.hasPreprocessor = true
            case "c":
                s.keywords = set("int char float double void struct union enum typedef static const unsigned signed long short if else for while do switch case default break continue return sizeof goto extern volatile inline register restrict true false NULL")
                s.types = set("size_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t FILE va_list bool")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.hasPreprocessor = true
            case "cpp":
                s.keywords = set("int char float double void struct class enum typedef static const constexpr unsigned signed long short if else for while do switch case default break continue return sizeof namespace using template typename public private protected virtual override new delete nullptr auto true false try catch throw const_cast static_cast dynamic_cast reinterpret_cast this operator friend explicit mutable decltype noexcept concept requires")
                s.types = set("std string vector map set unordered_map unique_ptr shared_ptr size_t int8_t uint8_t int32_t int64_t uint64_t bool")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.hasPreprocessor = true
            case "csharp":
                s.keywords = set("using namespace class struct interface enum public private protected internal static readonly const sealed abstract virtual override async await var new return if else for foreach while do switch case default break continue try catch finally throw null true false this base out ref in params is as typeof sizeof lock yield get set record init")
                s.types = set("int long short byte sbyte uint ulong float double decimal bool string char object void Task List Dictionary IEnumerable Exception Console")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.hasPreprocessor = true
            case "java":
                s.keywords = set("public private protected class interface enum extends implements static final abstract synchronized volatile transient native void int long short byte char boolean float double if else for while do switch case default break continue return new null true false try catch finally throw throws import package this super instanceof record var yield")
                s.types = set("String Integer Long Double Float Boolean Object List Map Set ArrayList HashMap Exception System Math Thread")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            case "kotlin":
                s.keywords = set("fun val var class object interface data sealed enum if else when for while do break continue return try catch finally throw import package is as in null true false override open private public protected internal companion init constructor suspend inline lateinit by where this super")
                s.types = set("Int Long Short Byte Float Double Boolean String Char Any Unit List Map Set Array Exception")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.supportsTripleQuote = true
            case "go":
                s.keywords = set("func package import var const type struct interface map chan go defer select switch case default if else for range break continue return nil true false make new len cap append copy delete panic recover fallthrough goto")
                s.types = set("int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 float32 float64 string bool byte rune error any complex64 complex128")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"`\'")
                s.autoTypes = false
            case "rust":
                s.keywords = set("fn let mut const static struct enum trait impl use mod pub crate self super if else match for while loop break continue return true false Some None Ok Err unsafe async await move ref type where dyn box as in extern")
                s.types = set("i8 i16 i32 i64 i128 u8 u16 u32 u64 u128 f32 f64 bool char str String Vec Option Result Box HashMap")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
            case "python":
                s.keywords = set("def class import from as if elif else for while break continue return yield lambda try except finally raise with pass None True False and or not in is global nonlocal assert del async await match case")
                s.types = set("int float str bool list dict set tuple bytes bytearray object type Exception ValueError TypeError NoneType self")
                lineComments = ["#"]
                blockComments = [("\"\"\"", "\"\"\""), ("'''", "'''")]
                q("\"\'")
                s.supportsTripleQuote = true
            case "ruby":
                s.keywords = set("def end class module if elsif else unless while until for in do begin rescue ensure raise return yield break next redo retry self nil true false and or not then when case require require_relative attr_accessor attr_reader attr_writer puts")
                s.types = set("String Integer Float Array Hash Symbol Range Proc Exception")
                lineComments = ["#"]
                q("\"\'")
            case "php":
                s.keywords = set("function class interface trait extends implements public private protected static abstract final const new return if elseif else for foreach while do switch case default break continue try catch finally throw echo print require require_once include include_once use namespace null true false this self parent")
                s.types = set("int float string bool array object callable iterable void mixed")
                lineComments = ["//", "#"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            case "javascript", "typescript":
                s.keywords = set("function const let var class extends implements interface type enum namespace import export from default if else for while do switch case break continue return new null undefined true false try catch finally throw typeof instanceof delete void in of this super yield async await static get set public private protected readonly as satisfies declare abstract constructor")
                s.types = set("String Number Boolean Object Array Promise Map Set Date RegExp Error JSON Math console document window any unknown never void string number boolean object symbol bigint")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'`")
            case "dart":
                s.keywords = set("void class abstract extends implements mixin with import library part export if else for while do switch case default break continue return new const final var late static async await yield try catch finally throw this super null true false get set required")
                s.types = set("int double num String bool List Map Set Future Stream Object dynamic var")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            case "lua":
                s.keywords = set("function end local if then else elseif for while do repeat until return break nil true false and or not in goto")
                s.types = set("string number boolean table")
                lineComments = ["--"]
                blockComments = [("--[[", "]]")]
                q("\"\'")
            case "perl":
                s.keywords = set("sub my our local if elsif else unless while until for foreach do return use require package last next redo undef true false and or not")
                lineComments = ["#"]
                q("\"\'")
            case "r":
                s.keywords = set("function if else for while repeat break next return library require TRUE FALSE NULL NA Inf")
                s.types = set("numeric character logical integer double list data.frame matrix factor vector")
                lineComments = ["#"]
                q("\"\'")
            case "matlab":
                s.keywords = set("function if elseif else for while break continue return end switch case otherwise try catch global persistent classdef properties methods")
                s.types = set("double single int8 int16 int32 int64 uint8 uint16 uint32 uint64 logical char cell struct table")
                lineComments = ["%"]
                blockComments = [("%{", "%}")]
                q("\"\'")
            case "sql":
                s.keywords = set("select from where insert into values update set delete create table alter drop index view join left right inner outer full on group by order having limit offset as and or not null is in like between distinct union all case when then else end exists primary key foreign references default unique constraint begin commit rollback transaction")
                s.types = set("int integer bigint smallint varchar nvarchar char text date datetime timestamp decimal numeric float double boolean blob")
                lineComments = ["--"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.caseInsensitive = true
                s.autoTypes = false
            case "shell":
                s.keywords = set("if then else elif fi for while until do done case esac function return exit export local readonly source alias unset shift set declare typeset break continue in")
                s.types = set("echo cd ls grep awk sed cat chmod mkdir pwd rm mv cp touch sudo curl wget git docker ssh scp find xargs tee head tail sort uniq wc")
                lineComments = ["#"]
                q("\"\'`")
            case "powershell":
                s.keywords = set("function param if else elseif foreach for while do switch return begin process end try catch finally throw filter in not and or true false null")
                s.types = set("Get-ChildItem Set-Location Get-Content Write-Host Write-Output Where-Object ForEach-Object Select-Object New-Item Remove-Item Copy-Item Move-Item Test-Path")
                lineComments = ["#"]
                blockComments = [("<#", "#>")]
                q("\"\'")
                s.caseInsensitive = true
            case "html", "xml":
                blockComments = [("<!--", "-->")]
                q("\"\'")
                s.markup = true
                s.autoTypes = false
            case "css", "scss":
                s.keywords = set("important media import charset keyframes font-face supports layer")
                s.types = set("px em rem vh vw percent calc var rgba rgb hsl url none auto inherit initial unset block flex grid absolute relative fixed sticky")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.propertyBeforeColon = true
                s.autoTypes = false
            case "json":
                s.keywords = set("true false null")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.autoTypes = false
            case "yaml":
                s.keywords = set("true false null yes no on off")
                lineComments = ["#"]
                q("\"\'")
                s.propertyBeforeColon = true
                s.autoTypes = false
            case "toml":
                s.keywords = set("true false")
                lineComments = ["#"]
                q("\"\'")
                s.propertyBeforeEquals = true
                s.autoTypes = false
            case "markdown":
                q("\"`")
                s.lineBasedMarkdown = true
                s.autoTypes = false
            case "diff":
                s.diffMode = true
                s.autoTypes = false
            case "asm":
                s.keywords = set("mov add sub mul div push pop call ret jmp je jne jz jnz cmp test lea inc dec and or xor not shl shr section global extern")
                s.types = set("eax ebx ecx edx esi edi esp ebp rax rbx rcx rdx rsi rdi rsp rbp")
                lineComments = [";", "#"]
                s.autoTypes = false
            default:
                s.keywords = set("if else for while return func function class struct let var const import def true false null nil new")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            }
            s.lineComments = lineComments.map { Array($0.utf16) }
            s.blockComments = blockComments.map { (Array($0.0.utf16), Array($0.1.utf16)) }
            return s
        }
```

### 修改后完整forLanguage（374–566）

```swift
        static func forLanguage(_ id: String) -> Spec {
            var s = Spec()
            var lineComments: [String] = []
            var blockComments: [(String, String)] = []
            func q(_ chars: String) { s.quoteUnits = chars.utf16.map { $0 } }

            switch id {
            case "swift":
                s.keywords = set("func let var class struct enum protocol extension import if else guard switch case default for while repeat break continue return nil true false try catch throw throws async await actor some any in where self super init deinit public private fileprivate internal open static mutating override final lazy weak unowned typealias associatedtype subscript operator precedencegroup nonisolated convenience required dynamic indirect isolated")
                s.types = set("Int String Double Float Bool Array Dictionary Set Optional Result Void Any AnyObject Never Character UInt Int8 Int16 Int32 Int64 Error Codable Hashable Equatable Comparable Identifiable")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.supportsTripleQuote = true
                s.hasPreprocessor = true
            case "objc":
                s.keywords = set("@interface @implementation @end @property @synthesize @dynamic @protocol @class @selector @encode @try @catch @finally @throw @autoreleasepool @synchronized if else for while do switch case default break continue return self super nil YES NO id instancetype typeof sizeof")
                s.types = set("void int char float double BOOL NSInteger NSUInteger CGFloat CGRect CGPoint CGSize NSString NSArray NSDictionary NSObject NSError NSData NSURL UIView NSWindow NSColor NSFont")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.hasPreprocessor = true
            case "c":
                s.keywords = set("int char float double void struct union enum typedef static const unsigned signed long short if else for while do switch case default break continue return sizeof goto extern volatile inline register restrict true false NULL")
                s.types = set("size_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t FILE va_list bool")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.hasPreprocessor = true
            case "cpp":
                s.keywords = set("int char float double void struct class enum typedef static const constexpr unsigned signed long short if else for while do switch case default break continue return sizeof namespace using template typename public private protected virtual override new delete nullptr auto true false try catch throw const_cast static_cast dynamic_cast reinterpret_cast this operator friend explicit mutable decltype noexcept concept requires")
                s.types = set("std string vector map set unordered_map unique_ptr shared_ptr size_t int8_t uint8_t int32_t int64_t uint64_t bool")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.hasPreprocessor = true
            case "csharp":
                s.keywords = set("using namespace class struct interface enum public private protected internal static readonly const sealed abstract virtual override async await var new return if else for foreach while do switch case default break continue try catch finally throw null true false this base out ref in params is as typeof sizeof lock yield get set record init")
                s.types = set("int long short byte sbyte uint ulong float double decimal bool string char object void Task List Dictionary IEnumerable Exception Console")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.hasPreprocessor = true
            case "java":
                s.keywords = set("public private protected class interface enum extends implements static final abstract synchronized volatile transient native void int long short byte char boolean float double if else for while do switch case default break continue return new null true false try catch finally throw throws import package this super instanceof record var yield")
                s.types = set("String Integer Long Double Float Boolean Object List Map Set ArrayList HashMap Exception System Math Thread")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            case "kotlin":
                s.keywords = set("fun val var class object interface data sealed enum if else when for while do break continue return try catch finally throw import package is as in null true false override open private public protected internal companion init constructor suspend inline lateinit by where this super")
                s.types = set("Int Long Short Byte Float Double Boolean String Char Any Unit List Map Set Array Exception")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.supportsTripleQuote = true
            case "go":
                s.keywords = set("func package import var const type struct interface map chan go defer select switch case default if else for range break continue return nil true false make new len cap append copy delete panic recover fallthrough goto")
                s.types = set("int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 float32 float64 string bool byte rune error any complex64 complex128")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"`\'")
                s.autoTypes = false
            case "rust":
                s.keywords = set("fn let mut const static struct enum trait impl use mod pub crate self super if else match for while loop break continue return true false Some None Ok Err unsafe async await move ref type where dyn box as in extern")
                s.types = set("i8 i16 i32 i64 i128 u8 u16 u32 u64 u128 f32 f64 bool char str String Vec Option Result Box HashMap")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
            case "python":
                s.keywords = set("def class import from as if elif else for while break continue return yield lambda try except finally raise with pass None True False and or not in is global nonlocal assert del async await match case")
                s.types = set("int float str bool list dict set tuple bytes bytearray object type Exception ValueError TypeError NoneType self")
                lineComments = ["#"]
                blockComments = [("\"\"\"", "\"\"\""), ("'''", "'''")]
                q("\"\'")
                s.supportsTripleQuote = true
            case "ruby":
                s.keywords = set("def end class module if elsif else unless while until for in do begin rescue ensure raise return yield break next redo retry self nil true false and or not then when case require require_relative attr_accessor attr_reader attr_writer puts")
                s.types = set("String Integer Float Array Hash Symbol Range Proc Exception")
                lineComments = ["#"]
                q("\"\'")
            case "php":
                s.keywords = set("function class interface trait extends implements public private protected static abstract final const new return if elseif else for foreach while do switch case default break continue try catch finally throw echo print require require_once include include_once use namespace null true false this self parent")
                s.types = set("int float string bool array object callable iterable void mixed")
                lineComments = ["//", "#"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            case "javascript", "typescript":
                s.keywords = set("function const let var class extends implements interface type enum namespace import export from default if else for while do switch case break continue return new null undefined true false try catch finally throw typeof instanceof delete void in of this super yield async await static get set public private protected readonly as satisfies declare abstract constructor")
                s.types = set("String Number Boolean Object Array Promise Map Set Date RegExp Error JSON Math console document window any unknown never void string number boolean object symbol bigint")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'`")
            case "dart":
                s.keywords = set("void class abstract extends implements mixin with import library part export if else for while do switch case default break continue return new const final var late static async await yield try catch finally throw this super null true false get set required")
                s.types = set("int double num String bool List Map Set Future Stream Object dynamic var")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            case "lua":
                s.keywords = set("function end local if then else elseif for while do repeat until return break nil true false and or not in goto")
                s.types = set("string number boolean table")
                lineComments = ["--"]
                blockComments = [("--[[", "]]")]
                q("\"\'")
            case "perl":
                s.keywords = set("sub my our local if elsif else unless while until for foreach do return use require package last next redo undef true false and or not")
                lineComments = ["#"]
                q("\"\'")
            case "r":
                s.keywords = set("function if else for while repeat break next return library require TRUE FALSE NULL NA Inf")
                s.types = set("numeric character logical integer double list data.frame matrix factor vector")
                lineComments = ["#"]
                q("\"\'")
            case "matlab":
                s.keywords = set("function if elseif else for while break continue return end switch case otherwise try catch global persistent classdef properties methods")
                s.types = set("double single int8 int16 int32 int64 uint8 uint16 uint32 uint64 logical char cell struct table")
                lineComments = ["%"]
                blockComments = [("%{", "%}")]
                q("\"\'")
            case "sql":
                s.keywords = set("select from where insert into values update set delete create table alter drop index view join left right inner outer full on group by order having limit offset as and or not null is in like between distinct union all case when then else end exists primary key foreign references default unique constraint begin commit rollback transaction")
                s.types = set("int integer bigint smallint varchar nvarchar char text date datetime timestamp decimal numeric float double boolean blob")
                lineComments = ["--"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.caseInsensitive = true
                s.autoTypes = false
            case "shell":
                s.keywords = set("if then else elif fi for while until do done case esac function return exit export local readonly source alias unset shift set declare typeset break continue in")
                s.types = set("echo cd ls grep awk sed cat chmod mkdir pwd rm mv cp touch sudo curl wget git docker ssh scp find xargs tee head tail sort uniq wc")
                lineComments = ["#"]
                q("\"\'`")
            case "powershell":
                s.keywords = set("function param if else elseif foreach for while do switch return begin process end try catch finally throw filter in not and or true false null")
                s.types = set("get-childitem set-location get-content write-host write-output where-object foreach-object select-object new-item remove-item copy-item move-item test-path")
                lineComments = ["#"]
                blockComments = [("<#", "#>")]
                q("\"\'")
                s.caseInsensitive = true
            case "html", "xml":
                blockComments = [("<!--", "-->")]
                q("\"\'")
                s.markup = true
                s.autoTypes = false
            case "css", "scss":
                s.keywords = set("important media import charset keyframes font-face supports layer")
                s.types = set("px em rem vh vw percent calc var rgba rgb hsl url none auto inherit initial unset block flex grid absolute relative fixed sticky")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
                s.propertyBeforeColon = true
                s.autoTypes = false
            case "json":
                s.keywords = set("true false null")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"")
                s.autoTypes = false
            case "yaml":
                s.keywords = set("true false null yes no on off")
                lineComments = ["#"]
                q("\"\'")
                s.propertyBeforeColon = true
                s.autoTypes = false
            case "toml":
                s.keywords = set("true false")
                lineComments = ["#"]
                q("\"\'")
                s.propertyBeforeEquals = true
                s.autoTypes = false
            case "markdown":
                q("\"`")
                s.lineBasedMarkdown = true
                s.autoTypes = false
            case "diff":
                s.diffMode = true
                s.autoTypes = false
            case "asm":
                s.keywords = set("mov add sub mul div push pop call ret jmp je jne jz jnz cmp test lea inc dec and or xor not shl shr section global extern")
                s.types = set("eax ebx ecx edx esi edi esp ebp rax rbx rcx rdx rsi rdi rsp rbp")
                lineComments = [";", "#"]
                s.autoTypes = false
            default:
                s.keywords = set("if else for while return func function class struct let var const import def true false null nil new")
                lineComments = ["//"]
                blockComments = [("/*", "*/")]
                q("\"\'")
            }
            s.lineComments = lineComments.map { Array($0.utf16) }
            s.blockComments = blockComments.map { (Array($0.0.utf16), Array($0.1.utf16)) }
            return s
        }
```

### 必要消费者完整体及配置入口

#### specs_and_tokens

```swift
    /// 超过这个长度不再着色（长日志/大文件保流畅；纯文本也能看）
    public static let maxHighlightLength = 300_000
    private static let specs = Dictionary(uniqueKeysWithValues: CodeLanguageCatalog.all.map {
        ($0.id, Spec.forLanguage($0.id))
    })
    private static let genericSpec = Spec.forLanguage("")

    // MARK: 入口

    public static func tokens(in code: String, language: String) -> [CodeToken] {
        let utf16 = code.utf16
        guard !utf16.isEmpty, utf16.count <= maxHighlightLength else { return [] }
        let langID = CodeLanguageCatalog.normalize(language) ?? language
        let spec = specs[langID] ?? genericSpec
        let units = Array(utf16)

        var marks = [UInt8](repeating: 0, count: units.count)
        if spec.diffMode {
            markDiff(units: units, marks: &marks)
        } else {
            markCommentsAndStrings(units: units, marks: &marks, spec: spec)
        }
        markWordsAndNumbers(units: units, marks: &marks, spec: spec)
        if spec.lineBasedMarkdown { markMarkdownLines(units: units, marks: &marks) }
        return compress(marks: marks)
    }
```

#### scan

```swift
    private static func markWordsAndNumbers(units: [UInt16], marks: inout [UInt8], spec: Spec) {
        let n = units.count
        var i = 0
        var inTag = false          // 标记语言（HTML/XML）的标签内状态
        var lastMeaningful: UInt16 = 0   // 上一个非空白字符（判成员访问 / 属性）

        while i < n {
            if marks[i] != 0 {
                if units[i] != 32 && units[i] != 9 { lastMeaningful = units[i] }
                i += 1
                continue
            }
            let u = units[i]

            // 标记语言：<tag / </tag / <tag ... >
            if spec.markup, u == 60 {   // '<'
                inTag = true
                marks[i] = CodeTokenKind.punctuation.rawValue
                lastMeaningful = u
                i += 1
                continue
            }
            if spec.markup, inTag, u == 62 {   // '>'
                inTag = false
                marks[i] = CodeTokenKind.punctuation.rawValue
                lastMeaningful = u
                i += 1
                continue
            }

            // 语言特性标记：@State / @interface / @Override（连同后面的名字一起着色）
            if u == 64, i + 1 < n, isWordStart(units[i + 1]) {
                let start = i
                i += 1
                while i < n && isWordBody(units[i]) { i += 1 }
                fill(&marks, from: start, to: i, value: CodeTokenKind.attribute.rawValue)
                lastMeaningful = units[i - 1]
                continue
            }

            if isWordStart(u) {
                let start = i
                i += 1
                while i < n && isWordBody(units[i]) { i += 1 }
                let word = String(decoding: units[start..<i], as: UTF16.self)
                let lower = spec.caseInsensitive ? word.lowercased() : word
                var kind: CodeTokenKind = .plain

                if spec.keywords.contains(lower) {
                    kind = .keyword
                } else if spec.types.contains(lower) {
                    kind = .type
                } else {
                    let next = nextMeaningful(units, from: i)
                    if spec.markup, inTag {
                        if next == 61 { kind = .attribute }
                        else if lastMeaningful == 60 || lastMeaningful == 47 { kind = .type }
                    } else if (spec.propertyBeforeColon && next == 58) ||
                                (spec.propertyBeforeEquals && next == 61) {
                        kind = .property
                    } else if next == 40 {
                        kind = .function
                    } else if lastMeaningful == 46 {
                        kind = .property
                    } else if spec.autoTypes, let first = word.first, first.isUppercase,
                              word.count >= 2, word != word.uppercased() {
                        kind = .type
                    }
                }

                if kind != .plain {
                    fill(&marks, from: start, to: i, value: kind.rawValue)
                }
                lastMeaningful = units[i - 1]
                continue
            }

            if isDigit(u) {
                let start = i
                i += 1
                while i < n {
                    let c = units[i]
                    let hexish = (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
                    if hexish || c == 46 || c == 95 || c == 120 || c == 88 { i += 1; continue }
                    break
                }
                fill(&marks, from: start, to: i, value: CodeTokenKind.number.rawValue)
                lastMeaningful = units[i - 1]
                continue
            }

            if u > 32 { lastMeaningful = u }
            i += 1
        }
    }
```

#### word_boundaries

```swift
    private static func isWordStart(_ u: UInt16) -> Bool {
        (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95 || u == 36 || u > 127
    }

    private static func isWordBody(_ u: UInt16) -> Bool {
        isWordStart(u) || (u >= 48 && u <= 57) || u == 45
    }
```

#### set

```swift
        static func set(_ text: String) -> Set<String> {
            Set(text.split(separator: " ").map(String.init))
        }
```

#### compress

```swift
    private static func compress(marks: [UInt8]) -> [CodeToken] {
        var out: [CodeToken] = []
        var i = 0
        let n = marks.count
        while i < n {
            let v = marks[i]
            if v == 0 { i += 1; continue }
            let start = i
            while i < n && marks[i] == v { i += 1 }
            guard let kind = CodeTokenKind(rawValue: v) else { continue }
            out.append(CodeToken(range: NSRange(location: start, length: i - start), kind: kind))
        }
        return out
    }
```

#### attributed

```swift
    public static func attributed(_ code: String, options: CodeRenderOptions) -> NSAttributedString {
        let text = normalize(code, tabWidth: options.tabWidth)
        let font = font(size: options.fontSize)
        let style = paragraphStyle(fontSize: options.fontSize)
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: options.theme.plain,
            .paragraphStyle: style,
        ])
        guard (text as NSString).length > 0 else { return result }

        let tokens = CodeLexer.tokens(in: text, language: options.language)
        let italicFont = italic(font)
        let full = NSRange(location: 0, length: (text as NSString).length)
        for token in tokens {
            let range = NSIntersectionRange(token.range, full)
            guard range.length > 0 else { continue }
            var attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: options.theme.color(for: token.kind)
            ]
            if token.kind == .comment { attrs[.font] = italicFont }
            result.addAttributes(attrs, range: range)
        }
        return result
    }
```

#### normalize

```swift
    public static func normalize(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if byID[key] != nil { return key }
        // 带版本后缀时取最长匹配，避免 c++11 命中 c、javascript1.8 命中 java。
        return markers.first { key.hasPrefix($0.prefix) }?.id
    }
```

#### color

```swift
    public func color(for kind: CodeTokenKind) -> NSColor {
        switch kind {
        case .plain:      return plain
        case .keyword:    return keyword
        case .type:       return type
        case .function:   return function
        case .property:   return property
        case .string:     return string
        case .number:     return number
        case .comment:    return comment
        case .attribute:  return attribute
        case .punctuation: return punctuation
        }
    }
```

## 2026-12-05 02:43 GeometryReader三帧的源码关联

样本为`/Users/sunyiyang/Library/Application Support/FrsetNext/logs/hang-024321-1.txt`，PID37676，镜像加载基址`0x104448000`，应用UUID`6348E03C-994F-39A9-BA6A-9896FF39E8B4`。同UUID暂存Mach-O以LLDB静态读取，未附加进程。相对加载基址的偏移换算如下：

| 样本应用偏移 | 运行地址 | 静态函数区间 | 静态指令/函数内位置 |
| --- | --- | --- | --- |
| `0x672074` | `0x104aba074` | `0x100671fa4–0x100672154` | 函数内`+0xd0`；`0x100672070`直接调用下一函数`0x100672154`，随后取`SwiftUI.Alignment.center` |
| `0x672300` | `0x104aba300` | `0x100672154–0x1006725c8` | 函数内`+0x1ac`；紧随`SwiftUI.Canvas<EmptyView>.init`调用返回 |
| `0x672550` | `0x104aba550` | `0x100672154–0x1006725c8` | 同一函数内`+0x3fc` |

首函数静态调用`SwiftUI.GeometryProxy`元数据访问器，并将GeometryProxy参数传给第二函数。第二函数调用`SwiftUI.Canvas<EmptyView>.init`，渲染闭包地址为`0x10067a410`；随后构造的LocalizedStringKey插值字面部分解为“暂无”和“读数”，中间插值为String。当前与同UUID暂存源码均只有`Features/Monitor/Views/MonitorCharts.swift:247`出现`Text("暂无\\(data.names[0])读数")`；`MonitorTrendChart`起始133，`private var plot: some View`起始219，其GeometryReader闭包包含该Canvas与文本。因此这些帧关联到`MonitorTrendChart.plot`的GeometryReader内容闭包；`0x672074`位于几何调用侧，另外两帧位于该内容闭包。

关联依据为静态函数边界、GeometryProxy/Canvas调用及唯一匹配的LocalizedStringKey插值字面。Mach-O三处栈符号仍匿名，未声称恢复Swift符号名。当前源码与暂存源码第247行一致；当前工作树`MonitorCharts.swift`无本地差异，最近文件提交`43c90721`。安装二进制的精确源码提交未知。匿名帧与`MonitorTrendChart.plot`的静态关联有效；上一条进度中“未建立直接映射”的表述不准确，以本节静态关联为准。

现行`plot`完整体（同文件219–296）窄读：`geometry.size.width`只在`MonitorChartInput`事件闭包中用于`nearest`命中计算；hover事件可更新`hovered`，click/drag/move可经`pin`更新`fixed`。这是输入动作引发的交互状态更新，不是布局尺寸变化触发的状态回写。`Canvas`闭包只绘制网格、序列和marker，没有GeometryReader尺寸发布/写回调用。`data.end`变化时的`onChange`独立更新`scale`，不由几何尺寸触发。当前未发现几何→状态布局反馈链或由此可定案的源码缺陷；布局占用和事件频次仍待获授权的实机观察。

### 稳定交接

实际源码仅CodeLexer.swift `+1/-1`；源码已停写，状态FIXED。前后完整forLanguage及必要直接消费者已回读，13项原命令数量与范围保持。Plato负责统一无UI编译、原CSV/模块文档/索引及Git整合；实际主题/大小写预览仍按原实机TODO。本节与前节FrameStream十声明分别交付。

本轮运行时没有multi_agent/send_input工具；准确稳定路径与行范围交主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。不向已归档27或App路由投递。

## LongScreenshotSession：34个原stored声明（独立只读稳定增量）

### 真实原表、范围及读取版

本节只承接`Features/Capture/LongScreenshot/LongScreenshotSession.swift`当前34个`NOT_REVIEWED/stored`原键。原CSV实际文件版`84729e309f0befbcd664637080bda75e4158bc36`，读取时工作区diff=0；完整原行已串行读取。前批FrameStream十键、ScreenshotManager31键及已交画布/预览执行体不重复计数，853仅是主协调旧快照，不用作剩余量。

实际文件版：Session=`c798d663b50ff996aada21777a98ecf902f5454f`，Coordinator=`346e5e32bd070953412a9b74b856f165917000c6`，两文件工作区diff=0。CodeLexer上一包保持停写并已交主协调/Plato。本节沿现有CodeGraph只读query定位；适用路径没有新增目录AGENTS，原规则与技能沿用。

Session未变的完整start179–214、deinit166–174、cancel248–258、finish261–290、stopFrameStream292–301、captureTick337–474、enqueuePreview475–494及captureFrameSync520–561，按本MD514–562、913–917、2452–2469和原执行体证据复用。本次仅连续补1–165的声明/初始化/state与217–245、307–333、498–513的缺少消费边；Coordinator12–73、222–265、282–320的直接消费者已完整读取，输出遗漏的262–265注释/日志已定向补齐。

### 完整原键

34键共同原字段如下；逐行kind/name/signature/line与共同字段组成实际完整原身份。没有独立执行体的stored声明不充作函数。建议声明状态`REVIEWED_OK`；无新增确定源码缺陷，真实运行/驻留仍沿原TODO。

```json
{
  "module": "Capture",
  "file": "Features/Capture/LongScreenshot/LongScreenshotSession.swift",
  "owner": "LongScreenshotSession",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| kind | name | 原完整signature | 原line | 初值、线程、覆盖/取消/释放与真实消费者 |
| --- | --- | --- | ---: | --- |
| let | `selectionRectAppKit` | `let selectionRectAppKit: CGRect` | 50 | init158–164取参数；Coordinator.startSession222–265传入选区，Session的采样启动/诊断沿原179–214使用。CGRect值随Session，无图像所有权。 |
| let | `selectionRectCG` | `let selectionRectCG: CGRect` | 52 | init161保存CG全局选区；captureRectCG123–127按原3pt内收，captureFrameSync520–561/FrameStream.start沿原完整体使用；值型几何不持图。 |
| let | `displayID` | `let displayID: CGDirectDisplayID` | 53 | init162保存目标显示器ID；start185–190交帧流，captureFrameSync原完整体确定显示器。无独立资源释放动作。 |
| let | `windowID` | `let windowID: CGWindowID` | 54 | init163保存参数，默认0；原captureFrameSync525–541交CG/legacy/SCK抓帧通道，保持原目标选择；只存ID。 |
| let | `queue` | `let queue` | 58 | 初值DispatchQueue(label:"com.frset.long-screenshot",qos:.userInitiated)；start195排初帧、startSampling221承接timer事件、finish270排收尾，captureTick/运动检测/拼接串行；对象随Session。 |
| let | `lock` | `private let lock` | 59 | 初值NSLock()；state132–140、定时器217–245、cancel/finish248–290、帧流292–301、onScroll311–315、captureTick337起及enqueuePreview475–494共用原锁；SCK/CG抓帧与成图不跨持锁await。 |
| let | `idleThreshold` | `static let idleThreshold: TimeInterval` | 74 | 静态初值1.2秒；captureTick447比较距lastContentAt时间，驱动HUD.idle/collecting，不控制图片存活。 |
| let | `maxFrameAge` | `static let maxFrameAge: TimeInterval` | 78 | 静态初值0.15秒；captureTick353按此向FrameStream.latestFrame取新鲜图；阈值不代表底层驻留。 |
| let | `stitcher` | `private let stitcher` | 82 | 初值LongScreenshotStitcher()；captureTick424追加、finish280成图、updateMotionCrop506重裁画布，queued工作持有Session时仍保留它；Coordinator.session284=nil后，最后在途self退场时随Session释放。画布成图/preview像素语义复用原包。 |
| var | `pendingDelta` | `private var pendingDelta: Double` | 84 | 初值0；onScroll314锁内累积，captureTick405/407同一锁段取走清零，作为原搜索位移提示；Double不持图。 |
| var | `scrollSinceAppend` | `private var scrollSinceAppend: Double` | 86 | 初值0；只在会话串行captureTick412累积、424消费，成功分支429清零；并非另一帧/像素副本。 |
| var | `cropRange` | `private var cropRange: Range<Int>?` | 88 | 初值nil；updateMotionCrop500–507在两次相近运动区且stitcher.recrop成功后锁定；captureTick417–423据其裁选区帧。Range本身不存图片，裁剪provider语义沿原独立成图/画布包。 |
| var | `pendingCrop` | `private var pendingCrop: Range<Int>?` | 90 | 初值nil；updateMotionCrop501–511以连续两轮运动列比较承接/覆盖，无法检测时502=nil；只存Int区间。 |
| var | `lastRawFrame` | `private var lastRawFrame: CGImage?` | 92 | 初值nil；updateMotionCrop499以defer每轮覆盖为本轮未按运动列裁剪的输入图，500–501借上一帧比较；锁定cropRange后仍沿原defer覆盖。该CGImage引用保留到下次覆盖或Session退场；未见额外重绘调用，不能把一个引用计成一份独立像素。取消/完成不单独清此槽，Coordinator终态清Session，weak回调不成环。 |
| var | `pendingDeltaX` | `private var pendingDeltaX: Double` | 93 | 初值0；onScroll315锁内累积，captureTick406/408同锁取走清零；横向位移提示，不持图。 |
| var | `sampleTimer` | `private var sampleTimer: DispatchSourceTimer?` | 95 | 初值nil；startSampling217–233在lock下登记原DispatchSourceTimer，事件handler225 weak self；stopSampling235–245取走/置nil后清handler并cancel，cancel/finish/deinit/三次失败沿原完整体调用。 |
| var | `lastContentAt` | `private var lastContentAt: CFAbsoluteTime` | 97 | 初值0；captureTick428在成功追加时更新，447与idleThreshold比较；只存CFAbsoluteTime。 |
| var | `isStopped` | `private var isStopped` | 99 | 初值false；cancel251、finish265、三次失败385在原锁下置true；startSampling219/onScroll313拒绝新工作，captureTick339与收尾force分支沿原体处理。停止不把正在执行的系统抓帧变成即时完成。 |
| var | `isCancelled` | `private var isCancelled` | 101 | 初值false；cancel252锁内置true；FrameStream登记188、captureTick340/374、finish278及captureFrameSync522的取消闭包读取。取消拒绝迟到结果并跳过完成成图；不改原force补采语义。 |
| var | `captureFailures` | `private var captureFailures` | 103 | 初值0；会话串行captureTick382累加，402成功清零；达到3次384–396停timer/帧流、main且状态仍active发布failed；finish274拒绝3次失败后成图。 |
| var | `lastSyncFallbackAt` | `private var lastSyncFallbackAt: CFAbsoluteTime` | 105 | 初值0；captureTick366将有滚动提示时的原同步抓帧间隔限制为>0.3秒，成功后368更新；force分支沿原逻辑，不新增重试。 |
| var | `pendingPreview` | `private var pendingPreview: (image: CGImage, canvasSize: CGSize)?` | 107 | 初值nil；enqueuePreview475–494锁内仅保留最新(image,canvasSize)，main回调取出并清槽；state139在终态清图。消费者Coordinator.onPreview244–246仅weak捕获预览窗。槽中CGImage为原preview成图结果，像素副本范围沿原画布包。 |
| var | `previewDeliveryScheduled` | `private var previewDeliveryScheduled` | 108 | 初值false；enqueuePreview479–480仅首个待投递块置true，main489复位，搭配pendingPreview实现单槽发布；已有终态过滤和clear保持。 |
| var | `contentScale` | `private(set) var contentScale: Double` | 111 | 初值1.0；captureFrameSync556按实际图宽/选区宽计算，再按captureScaleClamp557–558限定；当前Capture必要消费者只有该函数的赋值/读取，无图像根。 |
| var | `captureScaleClamp` | `var captureScaleClamp: ClosedRange<Double>` | 113 | 初值1.0...3.0；captureFrameSync557–558消费原上下界；本目录没有外部赋值。仅诊断比例标量，不擅改Retina分辨率。 |
| var | `frameStream` | `private var frameStream: AnyObject?` | 116 | 初值nil；macOS14+ start185–190先登记fs再启动，stopFrameStream292–301锁内取走置nil、锁外fs.stop；captureTick352读出引用。FrameStream.latest/SCStream清理见本MD2413–2472十声明包，本节只补Session这条真实原键。 |
| var | `frameStreamStarted` | `private var frameStreamStarted` | 117 | 初值false；start183–184在一次会话初启置true，Session对象不复用。只阻止同实例重复启动帧流，不是帧缓存。 |
| var | `currentState` | `private var currentState: LongScreenshotState` | 130 | 初值.idle；state131–144在原锁内比较/修改，终态不可被在途tick覆盖，139清pendingPreview；changed后在调用线程执行onStateChange。captureTick在Session.queue改capturing/processing/running；终态onFinish发布另走main。 |
| var | `onStateChange` | `var onStateChange: ((LongScreenshotState) -> Void)?` | 148 | 初值nil；state142仅changed才调用，调用线程随setter；本Capture目录没有给该闭包赋值的消费者。不能凭回调类型补猜主线程保证，当前nil不触发UI。 |
| var | `onFinish` | `var onFinish: ((LongScreenshotState, CGImage?) -> Void)?` | 150 | 初值nil；Coordinator233–236赋闭包weak self/weak session；cancel257、finish282–288、采帧失败391–395在main调用。handleSessionFinished282–320先停事件监视器、session=nil，再关HUD/预览/边框；finished图交既有剪贴板/结果窗，cancelled/failed不另持图。 |
| var | `onProgress` | `var onProgress: ((Int, LongScreenshotCaptureStatus) -> Void)?` | 152 | 初值nil；Coordinator238–240赋weak self闭包更新HUD；captureTick460–464 main且state仍active消费高度/状态，保持旧结果过滤；无图片参数。 |
| var | `onPreview` | `var onPreview: ((CGImage, CGSize) -> Void)?` | 154 | 初值nil；Coordinator244–246只weak捕获preview，CGImage参数只在原更新调用使用；enqueuePreview main出槽后发布，终态拒绝。真实预览窗换图/关窗持有复用既有完整链，不另推算像素复制。 |
| var | `logPacedAt` | `private static var logPacedAt: [String: CFAbsoluteTime]` | 319 | 静态初值[:]；logOnce324–333在logPacedLock下按tag更新CFAbsoluteTime，2秒节流；跨Session共用，只存字符串/时间，不存Session或图像。 |
| let | `logPacedLock` | `private static let logPacedLock` | 323 | 静态初值NSLock()；logOnce326–330围住原字典读写，锁外Log.info；与每个Session.lock分开且本调用不嵌套持锁。 |

### 必要完整消费者及入口映射

| 实际文件 | 完整signature | 行段/对应职责 |
| --- | --- | --- |
| LongScreenshotSession.swift | `init(selectionRectAppKit: CGRect, selectionRectCG: CGRect, displayID: CGDirectDisplayID, windowID: CGWindowID = 0)` | 158–164；初始化4个目标几何/ID |
| 同文件 | `private(set) var state: LongScreenshotState` | 131–144；锁内状态和终态清预览，锁外onStateChange |
| 同文件 | `private func startSampling(frameHeight: Int)` | 217–233；原串行timer与weak self |
| 同文件 | `private func stopSampling()` | 235–245；取走/清空timer，再清handler/cancel |
| 同文件 | `func onScroll(deltaY: Double, deltaX: Double)` | 307–316；原锁内累积位移 |
| 同文件 | `static func logOnce(_ tag: String, _ message: String)` | 324–333；静态原锁及2秒字典 |
| 同文件 | `private func updateMotionCrop(with frame: CGImage)` | 498–513；上一原帧替换、两轮运动列及原画布recrop |
| LongScreenshotCoordinator.swift / LongScreenshotCaptureStream | `func start(session: LongScreenshotSession)`、`func stop()`、`deinit` | 25–59、62–70、72；weak Session，注册/移除原滚轮与Esc/Return监视器 |
| LongScreenshotCoordinator.swift / LongScreenshotCoordinator | `private func startSession(appKit: CGRect, displayID: CGDirectDisplayID)` | 222–265；唯一Session构造、弱闭包、强session槽、原HUD动作 |
| 同文件 | `private func handleSessionFinished(state: LongScreenshotState, image: CGImage?, dropped: Bool = false)` | 282–320；清Session及采集期窗，成功成图移交原结果链 |

### 所有权与结束条件判定

Coordinator.session是采集期的明确强持有；事件流、HUD动作、onFinish和onProgress对Session/Coordinator均为weak，onPreview对预览窗为weak，没有从这些回调构成Session强环。queued初帧/finish块执行时会把weak self升为本地强引用；取消或终态不会同步销毁正在执行的局部self。最后在途块返回后Session释放，随之释放stitcher画布、lastRawFrame及字段；FrameStream异步stop和外部成图消费者有各自结束时机。

lastRawFrame每轮覆盖的是未按运动列裁剪的输入CGImage；pendingPreview是一个最新预览槽。多个使用方各按自身出口退场；读取这两个槽只交接已有引用。真正的画布/预览成图及独立裁图沿原已交执行体，不按stored数或CGImage宽高推算驻留。

本节实际业务diff=0，完整字段证据稳定后停写。实机TODO：终态到最后系统抓帧/queued块退出的时间、FrameStream停止完成、底层provider共享与释放、实际画布/预览峰值。约2GB/退出现场增量现由本代理承接；旧MD2468的B归属已过时，下一独立节只读既有新报告/日志补具体字段。

交付路径仍本MD；本轮没有正式multi_agent/send_input，由主协调将本节准确行范围转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。共享CSV/台账/模块文档/索引/Git由Plato整合。

## 退出/约2GB：旧截止后现场增量（只读既有资料）

### 范围与旧记录复用

本节由本代理承接现场职责；本MD2468的B负责字句不再适用。旧MD341–409的12-02 disk writes累计2147.49MB、独立footprint max326.88MB、12-03 Jetsam rpages/lifetimeMax及PID/UUID/启动时间均复用，不重扫原报告。本节不新增量测或源码修改。

2026-12-04 13:15:08+08:00实际仅枚举`/Library/Logs/DiagnosticReports`及其`Retired`、`/Users/sunyiyang/Library/Logs/DiagnosticReports`及其`Retired`四个目录一层的Kitnest/Frset/Jetsam文件名与size/mtime。实际找到3份Kitnest.diag、12份Jetsam，用户目录无匹配项。3份Kitnest分别11-27、11-29、12-02，最新mtime为12-02 12:35:28.626211，无旧截止12-03 12:37:50.100之后的Kitnest报告；新增内容只读12-04两份Jetsam完整JSON，不重读旧.diag/旧Jetsam。报告读取单串行、块≤1MiB且显式16MiB/s。

### 两份新增Jetsam实际字段

两份`memoryStatus.pageSize=16384`；Kitnest均`pid=4116,uuid=6348e03c-994f-39a9-ba6a-9896ff39e8b4,states=[active]`。以下rpages和lifetimeMax各按原字段独立换算，不替换成新采样的物理footprint。

| 原报告绝对路径 | date | incident | Kitnest完整项行段 | rpages / 换算 | lifetimeMax / 换算 | largestProcess |
| --- | --- | --- | ---: | --- | --- | --- |
| `/Library/Logs/DiagnosticReports/Retired/JetsamEvent-2026-12-04-022306.ips` | 2026-12-04 02:23:06.56 +0800 | `C6F4F9E1-428B-48F1-99EA-A5FB8FD4A92A` | 13448–13473 | 19046 / 297.59375MiB | 57025 / 891.015625MiB | codex |
| `/Library/Logs/DiagnosticReports/Retired/JetsamEvent-2026-12-04-025745.ips` | 2026-12-04 02:57:45.71 +0800 | `29AAC634-3556-49F7-8BE9-2AAB1402EE18` | 12967–12992 | 19024 / 297.25MiB | 57025 / 891.015625MiB | Microsoft Edge Helper (Aperitif  |

两报告顶层及Kitnest项没有termination、terminationReason、terminationStatus、signal、killed字段。报告内另有`com.sxyq.frsetnext.memoryhelper` PID622/不同UUID，未混入主进程指标。两份Kitnest项持续存在与active状态照实记录；无法从本字段补出用户所述退出时点。

### 12-03后段与12-04现存日志

实际增量路径`/Users/sunyiyang/Library/Application Support/FrsetNext/logs/2026-12-03.log`只取时间≥12:37:50.100的1782–3111行，至23:59:55.695；683条STATUS，最大488MB在2946行23:30:55.692，2947行23:31:55.692为304MB。24条截图冻结完成/取消/失败筛选结果中，首条13:00:14.761、末条23:34:13.478；没有应用退出/启动完成/termination/terminate/SIGABRT/SEGV/KILL/TERM/BUS/crash/fatal或1–2GB、1000–2999MB单位记录。

路径`/Users/sunyiyang/Library/Application Support/FrsetNext/logs/2026-12-04.log`读取快照2–1310行，00:00:55.695至13:17:55.781；798条STATUS，最大524MB在153行00:29:55.703，最后305MB。18条截图冻结完成/取消/失败筛选结果中，首条00:17:31.120、末条08:52:21.031；同组退出/信号/大内存指标查询无匹配。STATUS按已读appendStatus/footprintMB语义为MiB计算后以MB文本整数记录，行自身仍无PID/UUID。

524MB附近145–152行为截图完成触感、image剪贴板条目及99/263字符OCR完成；488MB附近2942–2945行为image剪贴板条目、574字符OCR完成及截图已复制Toast。仅能确定同一日志的先后关系；本日志无分配栈、图像/provider身份、单对象字节与释放时间，不能把这些邻近动作直接归为该峰值的分配来源。

新增既有hang文件只读每份前8192字节头，不采集新sample。原hang-123748-1.txt跳过；旧截止后其余13份头均为Kitnest[4116]、1.0.0(1)、Launch Time=2026-12-01 16:39:17.373+0800，Physical footprint(peak)=891.0M。头字段原行2/3/5/6/12/13/18/19依次给PID/路径/identifier/版本/采样时刻/启动时刻/footprint/peak。

| logs/下原文件 | 原Date/Time（+0800） | 原Physical footprint / peak |
| --- | --- | --- |
| hang-123754-2.txt | 2026-12-03 12:37:54.952 | 297.8M / 891.0M |
| hang-124232-1.txt | 2026-12-03 12:42:33.206 | 359.8M / 891.0M |
| hang-124636-1.txt | 2026-12-03 12:46:46.918 | 357.7M / 891.0M |
| hang-124650-1.txt | 2026-12-03 12:46:53.133 | 323.3M / 891.0M |
| hang-124718-1.txt | 2026-12-03 12:47:20.848 | 321.6M / 891.0M |
| hang-124727-1.txt | 2026-12-03 12:47:44.942 | 361.6M / 891.0M |
| hang-124747-1.txt | 2026-12-03 12:47:48.671 | 361.6M / 891.0M |
| hang-125148-1.txt | 2026-12-03 12:51:49.331 | 323.6M / 891.0M |
| hang-003358-1.txt | 2026-12-04 00:34:07.139 | 338.0M / 891.0M |
| hang-003410-1.txt | 2026-12-04 00:34:15.996 | 333.8M / 891.0M |
| hang-003415-1.txt | 2026-12-04 00:34:16.973 | 333.8M / 891.0M |
| hang-003449-1.txt | 2026-12-04 00:34:55.696 | 297.9M / 891.0M |
| hang-003502-1.txt | 2026-12-04 00:35:08.876 | 299.5M / 891.0M |

### 安装身份与现有进程元信息对齐

`/Applications/Kitnest.app/Contents/MacOS/Kitnest`只读Mach-O头及load commands中的LC_UUID=`6348E03C-994F-39A9-BA6A-9896FF39E8B4`，与旧报告和新增Jetsam相同；文件17085728字节、mtime=2026-11-27 11:30:07.068016+08:00。Info.plist仍为com.sxyq.frsetnext、1.0.0、build1，没有GitCommit/GitRevision/BuildCommit字段。没有重做原2.4秒反汇编。

13:20:05.977718+08:00只读proc_pidpath(4116)仍指向该安装路径；proc_pidinfo(PROC_PIDTBSDINFO)实际返回136字节，PID4116、PPID1、status2、start_sec1796114357/start_usec373262，即2026-12-01 16:39:17.373262+08:00。结构字段依据本机SDK`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/usr/include/sys/proc_info.h:59–82`，该调用只读元信息，不读取或生成新内存/CPU量测。

原包和现有构建/工作流记录没有把这个安装UUID绑定到精确Git提交；mtime与build1也没有提供该映射，安装版源码提交仍未知。当前工作树源码FIXED/编译成果继续按各自真实文件版记录，不替代安装版身份。

### 仍缺字段与交接

缺用户所述退出的确切时刻/PID/退出信号或terminationReason/terminationStatus；缺约2GB观察的指标名、确切时刻/PID和原始记录；缺峰值Capture请求ID、图像/provider身份、分配栈、单对象字节及释放时点；缺安装UUID至Git提交的构建映射。此次新增报告/日志没有补齐这些字段。旧累计写入2147.49MB仍是disk writes，和本节rpages、lifetimeMax、STATUS及sample头各自保留单位与范围。

本现场小节稳定后停写，业务diff=0；主协调转Plato整合原模块文档/Git。随后恢复Capture真实未读声明队列，不新增平行现场报告或日志框架。

## LongScreenshotHUD：五个原stored声明（现场增量后接续只读包）

文件完整连续读取1–223行；实际文件版`f5f5b0038bc520654fa20993a8e8b228b532ef23`，工作区diff=0。当前原CSV版沿本轮`84729e309f0befbcd664637080bda75e4158bc36`；5键均NOT_REVIEWED/stored，与前批32键、FrameStream十键及Session34键无重复。CodeGraph只读query定位show/update/close及字段，未创建索引。建议声明状态REVIEWED_OK，无新增确定源码缺陷。

### 原完整身份与消费者

以下共同原字段与各行name/signature/line组成实际完整键；本节只补5个声明，原执行体不重复计数。

```json
{
  "module": "Capture",
  "file": "Features/Capture/LongScreenshot/LongScreenshotHUD.swift",
  "owner": "LongScreenshotHUDController",
  "kind": "var",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| 原name | 原完整signature | 原line | 初始化、覆盖、消费者及退场 |
| --- | --- | ---: | --- |
| `panel` | `private var panel: NSPanel?` | 68 | 初值nil；show79先close旧HUD，109新建NSPanel，185交glass正文、186原orderFrontRegardless、187存p。close214–219先orderOut再216=nil；Coordinator.handleSessionFinished286–287调用close并清hud槽。无CGImage/Session强引用。 |
| `rowsLabel` | `private var rowsLabel: NSTextField?` | 69 | 初值nil；show166建立原“0 px”文本并170加到glass、171存引用，update196只改stringValue；close217=nil，与panel正文所有权一同结束。只持文本控件，不持截图。 |
| `statusLabel` | `private var statusLabel: NSTextField?` | 70 | 初值nil；show158创建提示文本、162加到glass、163存引用；update197–211按collecting/idle/unstable/lost四态更新原文案/颜色；close218=nil。 |
| `onFinish` | `var onFinish: (() -> Void)?` | 71 | 初值nil；Coordinator.startSession256赋[weak session]闭包，finishTapped221直接调用Session.finish；原finish收尾main回调再清Coordinator.session/hud。HUD.close不单独置nil闭包，但闭包弱持有Session，hud释放时闭包退场。 |
| `onCancel` | `var onCancel: (() -> Void)?` | 72 | 初值nil；Coordinator257赋[weak session]闭包，cancelTapped222直接调用Session.cancel，原取消置标志、停timer/帧流、main发布cancelled后清HUD/Session。没有在该闭包中保留图像。 |

必要完整体：`LongScreenshotHUDController.func show(near point: NSPoint, avoiding selection: NSRect? = nil)`79–189（含局部`func fits(_ o: NSPoint) -> Bool`93–96）、`func update(height: Int, status: LongScreenshotCaptureStatus)`192–212、`func close()`214–219、`@objc private func finishTapped()`221、`@objc private func cancelTapped()`222。同文件边框窗init17–35与BorderView39–62也随整文件连续读取，未发现新增stored键，既有执行体状态复用。

直接消费者复用本MD3336起刚稳定的Coordinator文件版`346e5e32bd070953412a9b74b856f165917000c6`：startSession222–265在main构建HUD，256/257设weak Session动作，259 show、260存hud；onProgress238–240沿Session.captureTick的main发布更新HUD。handleSessionFinished282–320在main关闭并清HUD。该链只有文本、按钮和窗口，无截图CGImage/画布槽；UI操作没有在本轮执行。

原NumberFormatter在update193每次创建仍按旧函数CSV审阅备注保留为既有性能候选，未列为新增NEEDS_FIX；本轮不引入缓存或改变数字/px单位、四态文案、选区避让、玻璃、呼吸动画及完成/取消工作流。频繁更新/关窗的真实开销和交互沿原量测TODO。

本节完整证据落盘后停写；业务diff=0，源码仍只读。稳定路径为本MD，主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`导入5键。现场职责已按3436起新节完成本次已有资料增量；下一原目录未读文件按现行原表继续，不复采现场。

## LongScreenshotCoordinator：13个原stored声明（HUD后接续只读稳定包）

### 范围、版本与排除

当前原CSV读取版`3086f6de1c2a6a3e233165516443bcac683ac3b1`，读取时diff=0；该快照原NOT_REVIEWED/stored为Capture853/50文件、Recording139/10文件、Monitor808/34文件，仅作本次原表定位数。Capture快照仍包含Session34/HUD5等已交待导入项，本节不把原状态数量直接当剩余未读量。HUD五键继续复用本MD3495–3542完整证据及原读取版`f5f5b0038bc520654fa20993a8e8b228b532ef23`，不重读或重复申报。

本节唯一声明文件`Features/Capture/LongScreenshot/LongScreenshotCoordinator.swift`实际文件版`346e5e32bd070953412a9b74b856f165917000c6`，当前diff=0，与3336节刚读Session消费者时一致。现有CodeGraph query定位入口，原25–73、83–96、222–320及旧选区完整体沿原已读版复用；本次仅补1–24声明、130任务创建、151–180取消/覆盖边及344–447排障分支/查询体缺边。输出中间被截的374–394已定向补齐，不把截断输出计为完整体。

业务源码只读，无新增确定缺陷，13声明建议REVIEWED_OK；原执行体的FIXED/REVIEWED_OK及旧阅读版不改写。后续队列仍先Capture，再Recording→Monitor及独立Storage剩余项，按届时原表减掉已稳定成果；本轮没有周期扫描现场。

### 原完整键与初值/消费者/退出

共同字段如下；逐行owner/kind/name/signature/line与共同字段组成实际完整键。stored声明has_body=0，无函数体，不计作新增函数。

```json
{
  "module": "Capture",
  "file": "Features/Capture/LongScreenshot/LongScreenshotCoordinator.swift",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| owner | kind | name | 原完整signature | 原line | 初值、持有、消费者及退场 |
| --- | --- | --- | --- | ---: | --- |
| `LongScreenshotCaptureStream` | var | `loggedFirstScroll` | `private static var loggedFirstScroll` | 16 | 静态初值false；start的全局scrollWheel回调32–34首事件改true并记一条日志，跨会话保留；stop不复位，字段不持Session/图片。 |
| `LongScreenshotCaptureStream` | var | `session` | `private weak var session: LongScreenshotSession?` | 18 | weak可选槽初值nil；start27先stop旧监视器再28赋输入Session；滚轮37–38读此弱槽，Esc/Return44/50/53排main后再读；stop69=nil。真正强持有在Coordinator.session，不因事件回调延长旧Session。 |
| `LongScreenshotCaptureStream` | var | `scrollMonitor` | `private var scrollMonitor: Any?` | 19 | 可选初值nil；start31注册全局scrollWheel并保存token，回调weak self；stop63–65移除、66=nil；deinit72同样stop。回调转发delta到Session原锁内累积。 |
| `LongScreenshotCaptureStream` | var | `globalKeyMonitor` | `private var globalKeyMonitor: Any?` | 20 | 初值nil；start42注册全局keyDown，仅Esc43–44排main取消当时Session，回调weak self；stop移除并67=nil。不全局拦Return。 |
| `LongScreenshotCaptureStream` | var | `localKeyMonitor` | `private var localKeyMonitor: Any?` | 22 | 初值nil；start47注册本地keyDown，Esc/Return50/53排main，返回nil只消费原这两键，其余返回event；stop移除并68=nil。没有图片输入。 |
| `LongScreenshotCoordinator` | let | `shared` | `static let shared` | 83 | 初值LongScreenshotCoordinator()，private override init96仅super.init；进程期单例，拥有stream及各采集/选区槽，业务入口由captureLongScreenshot/动作条/标注工具条复用。 |
| `LongScreenshotCoordinator` | var | `session` | `private var session: LongScreenshotSession?` | 85 | 强可选槽初值nil；startSession223拒绝已有Session，229–247创建并保存、248–249启动事件流/会话；handleSessionFinished283先stream.stop，284=nil。Session回调weak self/weak session、HUD动作weak session，终态queued/成图使用方按原出口释放。 |
| `LongScreenshotCoordinator` | var | `hud` | `private var hud: LongScreenshotHUDController?` | 87 | 初值nil；startSession255创建、256/257以weak session接完成/取消、259显示、260强存；onProgress238–240只weak self更新当前hud。终态286 close再287=nil，具体label/panel清槽复用3495–3542五键包。 |
| `LongScreenshotCoordinator` | var | `livePreview` | `private var livePreview: LongScreenshotLivePreviewPanel?` | 89 | 初值nil；startSession242创建、243强存，Session.onPreview244只weak preview；handleSessionFinished288–290 orderOut/close并nil。排障runLiveCardCheck370–371另取weak checkedSession/checkedPreview，feed377–378用会话身份校验，旧回调不转向新窗。 |
| `LongScreenshotCoordinator` | var | `borderWindow` | `private var borderWindow: LongScreenshotSelectionBorderWindow?` | 90 | 初值nil；startSession251–253建立原选区边框窗并保存；终态291 orderOut、292=nil。它的内容只画边框，不接CGImage；原sharingType/点击穿透保持。 |
| `LongScreenshotCoordinator` | let | `stream` | `private let stream` | 91 | 初值LongScreenshotCaptureStream()，单例长期持事件流对象；startSession248调用start，终态283 stop。事件流本身弱持Session，三个监视器分别解除；保持滚轮、Esc及本地Return。 |
| `LongScreenshotCoordinator` | var | `selectionOverlays` | `private var selectionOverlays: [ScreenshotOverlayWindow]` | 93 | 初值[]；beginSelectionUI170逐屏追加原ScreenshotOverlayWindow，prepared本地数组179–180完成交付；onCommit/onCancel164–169弱持self/window。commitSelection/cancelSelection转closeSelectionOverlays271–278，orderOut全部窗275后276.removeAll；pending/局部结果按原任务退场，不据清数组推断所有像素即时释放。 |
| `LongScreenshotCoordinator` | var | `selectionTask` | `private var selectionTask: Task<Void, Never>?` | 94 | 初值nil；beginSelection125先close旧选区，再129固定epoch、130创建@MainActor Task，权限await后137筛Task取消/epoch再139调用原beginSelectionUI；其hitsTask151–159以withTaskCancellationHandler传播cancel。closeSelectionOverlays272取消并273=nil；旧异步结果149/159及提交166都沿原epoch过滤。Task闭包使用self，但self为单例；图片生命周期沿已交上游包，不新建执行通道。 |

### 必要完整执行体原身份映射

以下20项映射本节声明用到的既有执行体（含局部feed及computed isRunning），不计为新增声明。完整体沿原读取版复用，排障分支缺边已实际补读。

| 原owner | 原完整signature | 原line+lines | 原状态/原reviewed_revision |
| --- | --- | ---: | --- |
| `LongScreenshotCaptureStream` | `func start(session: LongScreenshotSession)` | 25+35 | REVIEWED_OK / `70030300` |
| `LongScreenshotCaptureStream` | `func stop()` | 62+9 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotCaptureStream` | `deinit` | 72+1 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `private override init()` | 96+1 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `static func confirmClearAnnotations(hasAnnotations: Bool) -> Bool` | 102+10 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `func beginSelection()` | 116+26 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `private func beginSelectionUI(screens: [NSScreen], priority: NSScreen?, epoch: Int) async` | 144+39 | REVIEWED_OK / `3387219d` |
| `LongScreenshotCoordinator` | `private func commitSelection(rect: CGRect, window: ScreenshotOverlayWindow)` | 185+18 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `func beginFromLastSelection() -> Bool` | 207+13 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `private func startSession(appKit: CGRect, displayID: CGDirectDisplayID)` | 222+44 | FIXED / `656f1143beea1aa66c3379b06d12673643b30c26+WORKTREE:author24-long-start-single-session` |
| `LongScreenshotCoordinator` | `private func cancelSelection()` | 267+3 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `private func closeSelectionOverlays()` | 271+8 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `private func handleSessionFinished(state: LongScreenshotState, image: CGImage?, dropped: Bool = false)` | 282+39 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotCoordinator` | `func beginDemoSession()` | 325+8 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `func finishCurrentSession()` | 335+3 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `func cancelCurrentSession()` | 340+3 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `func runLiveCardCheck(anchor: String, growTo: Int = 5200)` | 350+66 | FIXED / `127bb7ccbef6bea5f05a6f3d17679a8ffc45400c` |
| `LongScreenshotCoordinator::func runLiveCardCheck(anchor: String, growTo: Int = 5200)` | `func feed()` | 376+34 | FIXED / `127bb7ccbef6bea5f05a6f3d17679a8ffc45400c` |
| `LongScreenshotCoordinator` | `private static func makeLiveCardSource(width: Int, height: Int) -> CGImage?` | 418+26 | REVIEWED_OK / `70030300` |
| `LongScreenshotCoordinator` | `var isRunning: Bool` | 446+1 | REVIEWED_OK / `a76e963b08839572257b18dd63c77883c147d999` |

### 必要业务入口与非业务排障分支

`ScreenshotManager.public func captureLongScreenshot()`1554–1556直接转单例beginSelection；该文件当前读取版`000125b99d3809435d674e6d74e0c6b7831d0d34`，本节只读3行入口，不重审已交截图链。动作条`CaptureActionTool(id:"longShot",...)`151–155先beginFromLastSelection再按原Bool转beginSelection，文件`CaptureActionChain.swift`版`c8d1b6529defe59c62d69c120e724d2db84cb6c2`，原完整注册与handler链复用。`AnnotationEditorWindow.@objc private func longScreenshotTapped()`1934–1939完整读取：确认清标注、clear、closeTapped、beginSelection，文件版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`。这些入口沿原用户动作执行，本轮未调用。

原选区Task在MainActor创建，await后先比较取消及固定epoch；窗口命中detached取消由原handler转发；覆盖窗回调weak self/window并在提交前再比较epoch。Session完整消费者复用3336–3434节：采样/画布在Session.queue，finish/cancel/failed的onFinish经main进handleSessionFinished，按顺序停事件、清会话、关采集期窗。HUD/preview闭包均弱持目标，旧任务不为本节增设generation或引用槽。

排障入口`func runLiveCardCheck(anchor: String, growTo: Int = 5200)`350–415（含`func feed()`376–409）与`private static func makeLiveCardSource(width: Int, height: Int) -> CGImage?`418–443已完整补读。该原分支才生成NSBitmapImageRep网页式图像，延时feed通过checkedSession身份与weak checkedPreview筛旧回调；370/371为weak，src是该分支的局部CGImage，被有限延时闭包使用。cropping保留src提供者的语义沿已读SDK规则；这里是原显式排障输入，不归入正常长图采样像素预算，也未在本轮执行或生成图像。isRunning446只读session?.state.isActive，不取画布。

### 交接

13键完整原字段/阅读版及初始化、取消、图片/窗口/Session持有和释放边已稳定；本文件停读停写，实际业务diff=0。实机TODO沿原：事件监视器注销、取消到系统采集结束的时差、旧异步结果实际退场与最终像素驻留；不转作源码缺陷，不周期复扫2GB现场。

稳定节仍在本MD，当前无正式multi_agent/send_input工具，由主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。共享CSV/台账/模块文档/索引/Git继续由Plato唯一整合。

## LongScreenshotPreviewWindow：20个剩余stored声明（预览窗/成图承接稳定包）

### 范围与实际版本

本节只补当前原表NOT_REVIEWED的20个stored键；原实时预览card/imageView/sizeLabel/suppressed/captionLabel/debugInstance六键已在`work/capture-live-preview-ownership-3bcfadb8.md`稳定且当前表为REVIEWED_OK，排除。HUD3495–3542及Coordinator3544–3636保持原文。原CSV实际读取版`63e8e5baccaed079805d8a93c044f1db4c73e8c5`；本文件实际阅读版`046e90f6f6d6f216112bc4c0db2109d465d4c5f4`、读取时工作区差异为空，不能用树HEAD替代。CodeGraph query定位类后按真实声明连续读1–228、232–381、398–476；已闭合实时预览update/resolveSlot及Session/Coordinator消费者沿原完整证据复用，定向引用补常量使用位置。业务源码只读，新增确定缺陷0，20键建议REVIEWED_OK/KEEP。

### 原表共同字段与完整身份

以下共同字段与逐行owner/kind/name/signature/line组成原完整字段；stored没有执行体，lines=0沿原表保留。

```json
{
  "module": "Capture",
  "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| owner | kind | name | 原完整signature | 原line | 初值、直接消费者、持有/覆盖/退场 |
| --- | --- | --- | --- | ---: | --- |
| `LongScreenshotEditorDocumentView` | let | `image` | `let image: CGImage` | 11 | image由init17–22强存输入CGImage；draw45–52直接绘制、保存/复制294/316读取同一对象。show285先关旧窗，再286新建文档；windowWillClose378–380清控制器窗口槽，文档随窗口视图树及最后在途编码回调退场，不因多个引用另算像素副本。 |
| `LongScreenshotEditorDocumentView` | var | `imageRect` | `private var imageRect: NSRect` | 13 | 初值.zero；init21设bounds，fitCentered75按native点尺寸/容器宽居中覆盖；draw51读取，只存矩形。 |
| `LongScreenshotEditorDocumentView` | var | `drawScale` | `private var drawScale: CGFloat` | 15 | 初值1；fitCentered69覆盖min(max(fill,0.02),1)，draw50据小于0.999选择插值质量；不重编码/复制image。 |
| `LongScreenshotEditorContainerView` | let | `scrollView` | `let scrollView: LongScreenshotImageScrollView` | 115 | init130创建LongScreenshotImageScrollView(document:)，documentView98持文档；容器136加入scrollView，layout155–168读取文档/clip完成等比布局与首次顶端滚动；窗口树退场解除持有。 |
| `LongScreenshotEditorContainerView` | let | `toolbar` | `private let toolbar` | 116 | 初值NSView(frame:.zero)，init142/146持三个按钮并加入容器；layoutEditor174更新底栏frame，不持图片。 |
| `LongScreenshotEditorContainerView` | let | `saveButton` | `private let saveButton` | 117 | 初值FirstMouseButton(标题保存,target:nil,action:nil)；init138–144经bind绑定onSave，设回车；layout183排布，debugPerformButtons188/debugHitReport197消费。按钮关联桥对象持handler，实际保存闭包弱持控制器。 |
| `LongScreenshotEditorContainerView` | let | `copyButton` | `private let copyButton` | 118 | 初值FirstMouseButton(标题复制,target:nil,action:nil)；init138–142绑定onCopy，layout181排布，debug189/197消费；同一按钮关联桥对象持handler，实际复制闭包弱持控制器。 |
| `LongScreenshotEditorContainerView` | let | `closeButton` | `private let closeButton` | 119 | 初值FirstMouseButton(标题关闭,target:nil,action:nil)；init138–142绑定onClose，layout179排布，debug190/197消费；原close334直接关当前窗，windowWillClose清槽。 |
| `LongScreenshotEditorContainerView` | let | `toolbarHeight` | `private static let toolbarHeight: CGFloat` | 120 | 静态初值48；layoutEditor173读作工具条高度，175从容器高度扣除；数值常量无资源持有。 |
| `LongScreenshotEditorContainerView` | let | `buttonW` | `private static let buttonW: CGFloat` | 121 | 静态初值76；layoutEditor177–183用于三个按钮宽度与间隔，不参与图像生成。 |
| `LongScreenshotEditorContainerView` | let | `buttonH` | `private static let buttonH: CGFloat` | 122 | 静态初值30；layoutEditor177用于按钮高度与垂直居中。 |
| `LongScreenshotEditorContainerView` | var | `didPositionInitially` | `private var didPositionInitially` | 124 | 初值false；layout161–168在clip/document有效尺寸后置true并滚到顶部，此后缩放/重排不重复拉回；新容器重新false。 |
| `ClosureButtonAction` | let | `handler` | `private let handler: () -> Void` | 217 | init218强存输入闭包，bind221创建桥、222/223设target/action，224由按钮关联对象强存桥；fire227调用。show289/314/329传来的生产闭包均weak self，无按钮→控制器强循环，也无直接图像捕获。 |
| `LongScreenshotEditorWindow` | let | `editorContent` | `let editorContent: LongScreenshotEditorContainerView` | 234 | init240–244创建并保存容器，266设同一contentView；所有保存/复制/布局/调试消费者沿该容器访问scrollView.document。两处强引用是同一容器，窗口销毁才解除。 |
| `LongScreenshotPreviewController` | let | `shared` | `static let shared` | 275 | 初值LongScreenshotPreviewController()，private init282只super；进程期单例，仅window持当前编辑窗，非多图集合。 |
| `LongScreenshotPreviewController` | var | `window` | `private var window: LongScreenshotEditorWindow?` | 277 | 可选初值nil；show285 close旧窗、337设新editor，close334和系统关闭触发378–380按通知对象身份清nil。图片实际由窗口→容器→scrollView→document.image持有；旧局部/编码任务可延长旧图至自身结束。 |
| `LongScreenshotPreviewController` | let | `imageEncodingQueue` | `private static let imageEncodingQueue` | 279 | 静态初值DispatchQueue(label:com.sxyq.frsetnext.longshot-preview-encode,qos:.userInitiated)，串行；show298/320入队PNG编码，300/322回main保存/复制。点击时294/316先取当前image，后续不从新窗重取；关窗不取消已接受动作，队列不保存历史图集合。PNG Data是编码数据，不能按引用数等同多份解码像素。 |
| `LongScreenshotLivePreviewPanel` | let | `padding` | `private let padding: CGFloat` | 408 | 实例常量8；update489/503–509及resolveSlot568/574/577–597消费内边距，原位置/尺寸计算不新增画布持有。 |
| `LongScreenshotLivePreviewPanel` | let | `footerH` | `private let footerH: CGFloat` | 409 | 实例常量18；update489/504及resolveSlot574消费脚栏高度，卡片正文与文字区域各按原值布局。 |
| `LongScreenshotLivePreviewPanel` | let | `contentW` | `private let contentW: CGFloat` | 410 | 实例常量300；resolveSlot568/577/582/591/597决定期望内容宽及左右可用宽；update487的同名let是placement.width局部值，未改写字段，保留窄槽语义。 |

### 必要完整执行体与线程映射（沿原身份，不重算新增函数）

| owner | 完整signature | 原line+lines | 原状态 / 原reviewed_revision |
| --- | --- | ---: | --- |
| `LongScreenshotEditorDocumentView` | `init(image: CGImage)` | 17+6 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotEditorDocumentView` | `private static func nativePointSize(for image: CGImage, scale: CGFloat) -> NSSize` | 33+5 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorDocumentView` | `private var nativePointSize: NSSize` | 39+5 | REVIEWED_OK / `cfa1de4b` |
| `LongScreenshotEditorDocumentView` | `override func draw(_ dirtyRect: NSRect)` | 45+8 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorDocumentView` | `func fitCentered(in containerSize: NSSize)` | 60+18 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorDocumentView` | `override func viewDidChangeBackingProperties()` | 80+4 | REVIEWED_OK / `70030300` |
| `LongScreenshotImageScrollView` | `init(document: LongScreenshotEditorDocumentView)` | 91+9 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotImageScrollView` | `var document: LongScreenshotEditorDocumentView?` | 103+1 | REVIEWED_OK / `a76e963b08839572257b18dd63c77883c147d999` |
| `LongScreenshotEditorContainerView` | `init(document: LongScreenshotEditorDocumentView, onSave: @escaping () -> Void, onCopy: @escaping () -> Void, onClose: @escaping () -> Void)` | 126+23 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotEditorContainerView` | `override func layout()` | 152+19 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorContainerView` | `private func layoutEditor()` | 172+13 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorContainerView` | `func debugPerformButtons()` | 187+5 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorContainerView` | `func debugHitReport(window: NSWindow) -> [String]` | 196+11 | REVIEWED_OK / `70030300` |
| `ClosureButtonAction` | `private init(handler: @escaping () -> Void)` | 218+1 | REVIEWED_OK / `70030300` |
| `ClosureButtonAction` | `static func bind(_ button: NSButton, handler: @escaping () -> Void)` | 220+6 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `ClosureButtonAction` | `@objc private func fire(_ sender: NSButton?)` | 227+1 | REVIEWED_OK / `70030300` |
| `LongScreenshotEditorWindow` | `init(document: LongScreenshotEditorDocumentView, onSave: @escaping () -> Void, onCopy: @escaping () -> Void, onClose: @escaping () -> Void)` | 236+34 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotPreviewController` | `private override init()` | 282+1 | REVIEWED_OK / `70030300` |
| `LongScreenshotPreviewController` | `func show(image: CGImage)` | 284+93 | FIXED / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotPreviewController` | `func windowWillClose(_ notification: Notification)` | 378+3 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotLivePreviewPanel` | `init()` | 416+45 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotLivePreviewPanel` | `func update(image: CGImage, canvasSize: CGSize? = nil, near selection: NSRect)` | 477+59 | FIXED / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotLivePreviewPanel` | `private func slotMaxHeight(_ slot: Slot) -> CGFloat` | 537+5 | REVIEWED_OK / `70030300` |
| `LongScreenshotLivePreviewPanel` | `private func slotOrigin(_ slot: Slot, size: NSSize) -> NSPoint` | 543+7 | REVIEWED_OK / `70030300` |
| `LongScreenshotLivePreviewPanel` | `static func debugShow(image: CGImage, near selection: NSRect)` | 554+6 | REVIEWED_OK / `70030300` |
| `LongScreenshotLivePreviewPanel` | `private func resolveSlot(near selection: NSRect) -> (slot: Slot, width: CGFloat)?` | 563+39 | REVIEWED_OK / `70030300` |
| `LongScreenshotLivePreviewPanel` | `private func clampX(_ x: CGFloat, width w: CGFloat, vf: NSRect, margin: CGFloat) -> CGFloat` | 603+3 | REVIEWED_OK / `70030300` |
| `LongScreenshotLivePreviewPanel` | `private func screen(containing rect: NSRect) -> NSScreen?` | 608+10 | REVIEWED_OK / `70030300` |

生产入口复用本MD3544–3636的Coordinator.handleSessionFinished(state:image:dropped:)282–320：Session终态经main调用，先停止stream并清session/HUD/livePreview，再completed分支303调用LongScreenshotPreviewController.shared.show(image:)。取消/failed不创建结果窗。结果窗document.image为输入最终成图；show不重新裁图、不复制整幅像素，Retina按nativePointSize33–43/fitCentered60–77折算与缩小，跨屏80–83重排。

AppKit初始化、布局、draw、按钮action及windowWillClose均处原main/UI执行路径；本轮没有运行UI。保存/复制闭包先在main取当前文档图，再在既有imageEncodingQueue串行编码；main回调仅处理已捕获image/data及原保存/剪贴板动作，不把旧结果发布进新编辑窗。当前接口没有可取消Task，关窗后这些显式点击动作按原语义继续至回调完成；实际结束前的强持有属于在途操作，不能将多个CGImage/NSImage/视图引用算作多份像素。原排障asyncAfter弱持self，部分嵌套闭包短暂持窗口，排障默认关闭，不将其改成生产取消机制。

实时卡的三个本次常量不保存图片；六个已审持图/窗口槽继续沿原六键包及Coordinator终态清槽。旧预览在无法放置时orderOut、下一有效update替换、会话终态close并清Coordinator.livePreview，仍是原工作流。没有源码可证的新泄漏或新增像素副本；实际关闭退场时延、在途编码缓冲峰值与最终画布/图像并存驻留沿原实机TODO，不推算2GB归因。

### 交接

20个原stored键已稳定，实际业务diff=0，本文件停读停写。仅本MD追加本节；共享CSV/docs/索引/Git交Plato。当前工具清单无正式multi_agent/send_input，由主协调将本路径及本节转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`；不重复尝试祖先投递。下一文件为LongScreenshotStitcher.swift，沿当前原表真实42个尚缺声明补初值/直接消费者，旧canvas/preview函数证据复用。

## LongScreenshotStitcher：42个原stored声明（画布/成图持有稳定包）

### 版本与范围

唯一文件`Features/Capture/LongScreenshot/LongScreenshotStitcher.swift`实际阅读版`3387219dc3c05edddea1973ee42b8891d1b0c7cc`，读取时工作区差异为空；原CSV读取版`63e8e5baccaed079805d8a93c044f1db4c73e8c5`。42键从当前原表提取，无已交待导入重复键；既有canvas/preview、Session单槽与失败收尾执行体沿本MD527/562及3336–3494完整证据。本次连续补声明1–185、GraySignature767–771和字段新边；append236–399、recrop406–447、graySignature/meanAbsDiff189–228及strip/appendStrip/灰度消费者452–559已完整读，searchOffset573–762按563–624/625–771相接输出补齐。只补当前声明的初值、覆盖和持有，不新增函数完成量。

### 原共同字段与完整键

```json
{
  "module": "Capture",
  "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| owner | kind | name | 原完整signature | 原line | 初值、直接消费者、覆盖/释放 |
| --- | --- | --- | --- | ---: | --- |
| `LongShotRGBA` | let | `w` | `let w: Int` | 25 | init50/52存image.width；drawToBuffer按w*h*4分配，grayBuffer/strip/FrameRef/searchOffset读取输入宽；局部值不持原图。 |
| `LongShotRGBA` | let | `h` | `let h: Int` | 26 | init50/53存image.height；drawToBuffer、grayBuffer及首帧canvasHeight/anchorFrame使用；随局部RGBA值退场。 |
| `LongShotRGBA` | var | `bytes` | `var bytes: [UInt8]` | 27 | init55为原色彩空间CGContext绘制所得RGBA数组，原指针作用域33–46内有效；append265建局部fb，首帧271赋bytes、后续strip452–475只取新条带；值赋可能共享写时复制存储，不按引用数算副本。 |
| `LongShotRGBA` | let | `colorSpace` | `let colorSpace: CGColorSpace` | 30 | init51/54取image.colorSpace或原DeviceRGB回退；首帧272写canvasColorSpace，后续canvas/preview沿此空间成图，RGBA局部不强存原CGImage。 |
| `LongScreenshotStitcher` | let | `scrollEpsilon` | `static let scrollEpsilon: Double` | 78 | 初值0.08；Session.onScroll309–310筛delta，原锁内累积；不影响图像保留。 |
| `LongScreenshotStitcher` | let | `identityThreshold` | `static let identityThreshold: Double` | 80 | 初值1.2；append258–261用meanAbsDiff与上一次成功追加签名比较，内容不变返回unchanged。 |
| `LongScreenshotStitcher` | let | `identitySignatureWidth` | `static let identitySignatureWidth` | 82 | 初值512；append254传graySignature，189–205按真实宽高比例生成独立单通道签名。 |
| `LongScreenshotStitcher` | let | `minNewRows` | `static let minNewRows` | 84 | 初值2；append367/368判新行或向上滚，保持回弹不删已采画布。 |
| `LongScreenshotStitcher` | let | `minOverlapFraction` | `static let minOverlapFraction: Double` | 88 | 初值0.18；searchOffset584算minOverlap，usableRows592–599限定有效比较区，非新的队列/资源。 |
| `LongScreenshotStitcher` | let | `topSkipFraction` | `static let topSkipFraction: Double` | 90 | 初值0.13；searchOffset582跳顶部，append320重同步跳顶部，保留现有吸顶层语义。 |
| `LongScreenshotStitcher` | let | `minNCC` | `static let minNCC: Double` | 92 | 初值0.90；searchOffset740决定是否走原峰值唯一性条件，752–753写诊断阈值。 |
| `LongScreenshotStitcher` | let | `maxHorizontalDrift` | `static let maxHorizontalDrift` | 94 | 初值1；append361比较off.dx，超出返回failed；不更改输入图。 |
| `LongScreenshotStitcher` | let | `maxCanvasSide` | `static let maxCanvasSide` | 96 | 初值20000；append333/376限制追加高度，appendStrip485限制容量增长值；本次不改阈值，不将该上限换算成整进程驻留。 |
| `LongScreenshotStitcher` | var | `trace` | `static var trace: ((String) -> Void)?` | 98 | 可选初值nil；searchOffset696–704同步调用已配置闭包，未存图像；Capture目录未见外部赋值。静态可由调用者配置，未新增取消/资源链。 |
| `LongScreenshotStitcher` | var | `lastNote` | `static var lastNote` | 100 | 初值字符串'-'；searchOffset578复位、734/752/756/760覆盖；append357与Session432输出诊断，只有字符串，不是历史帧缓存。 |
| `LongScreenshotStitcher` | var | `canvasWidth` | `private(set) var canvasWidth` | 105 | 初值0；首帧275=fb.w，recrop439=newW；append245/288及canvas/preview/recrop/Session进度消费；只存Int。 |
| `LongScreenshotStitcher` | var | `canvasHeight` | `private(set) var canvasHeight` | 107 | 初值0；首帧276=fb.h，成功追加344/388增行；canvas、preview与Session.finish/状态消费，recrop保持高度。 |
| `LongScreenshotStitcher` | var | `bytes` | `private var bytes: [UInt8]` | 109 | 初值[]；首帧271接RGBA，appendStrip487追加strip，recrop437覆盖新宽数组；canvas152取所需全幅范围、preview176只取尾500行。随Session.stitcher释放，无静态画布。 |
| `LongScreenshotStitcher` | var | `canvasColorSpace` | `private var canvasColorSpace` | 111 | 初值DeviceRGB；首帧272取fb.colorSpace；canvas156/preview180使用同一空间，recrop不另换空间。 |
| `LongScreenshotStitcher` | var | `gray` | `private var gray: [UInt8]` | 113 | 初值[]；首帧273接单通道fg，appendStrip502追加新行、recrop438换窄图数组；searchOffset299读画布灰度，为真实独立计算缓冲，与RGBA不是同一像素格式。 |
| `LongScreenshotStitcher` | var | `rowMeans` | `private var rowMeans: [Double]` | 115 | 初值[]；首帧274赋fRowMeans，appendStrip503追加、recrop440重算；searchOffset300粗搜读取，不保存CGImage。 |
| `LongScreenshotStitcher` | var | `lastAppendedSignature` | `private var lastAppendedSignature: GraySignature?` | 117 | 可选初值nil；append277/347/391只在首帧或成功追加覆盖sig，258–261过滤相同帧；仅存降采样GraySignature，失败不覆盖基准。 |
| `LongScreenshotStitcher` | var | `anchorFrame` | `private var anchorFrame: FrameRef?` | 119 | 可选初值nil；append278/348/392以FrameRef(gray:fg,w:fb.w,h:fb.h,rowMeans:fRowMeans)覆盖单槽，305–310仅失败对齐时读；recrop441=nil，旧灰度/均值随值覆盖释放，不持原彩色帧。 |
| `LongScreenshotStitcher` | var | `appendedRows` | `private(set) var appendedRows` | 121 | 初值0；首帧280清0，344–345/388–389追加后累计；Session.finish280日志消费，不保存图像。 |
| `LongScreenshotStitcher` | var | `lastOffset` | `private(set) var lastOffset` | 123 | 初值(dx:0,dy:0)；首帧279、重同步346、成功390、recrop442覆盖；searchOffset303/310以priorDY消费，Session日志431读取。 |
| `LongScreenshotStitcher` | var | `lastAppendAt` | `private(set) var lastAppendAt: CFAbsoluteTime` | 125 | 初值0；首帧281及成功349/393记CFAbsoluteTime；失败328–330算停滞时长，原2.5秒与失败次数规则保持。 |
| `LongScreenshotStitcher` | var | `lastReason` | `private(set) var lastReason` | 127 | 初值空串；append各失败/unchanged路径覆盖，成功清空；recrop445写裁剪说明，返回Outcome携带相同原因，字段不持图。 |
| `LongScreenshotStitcher` | var | `didDropContent` | `private(set) var didDropContent` | 129 | 初值false；append338重同步或356连续失败>=3改true；Session.finish281/finalStatus460提示丢内容，随会话保留，不清除已采内容。 |
| `LongScreenshotStitcher` | var | `consecutiveFailures` | `private var consecutiveFailures` | 131 | 初值0；append314/362增计数，330/356判阈值；成功353/397清0，原失败路径/计数维持。 |
| `LongScreenshotStitcher` | var | `resyncCount` | `private var resyncCount` | 133 | 初值0；实际append331用resyncCount<2，337自增；不按旧注释上限4改写运行语义。只有计数。 |
| `LongScreenshotStitcher` | var | `cachedImage` | `private var cachedImage: CGImage?` | 135 | 可选初值nil；canvas148同高度复用，152–158由独立临时数组成图后161存一图；首帧282/追加350/394/recrop443均清nil。结果窗可能另持返回图，字段不构成整屏原图provider链。 |
| `LongScreenshotStitcher` | var | `cachedHeight` | `private var cachedHeight` | 136 | 初值-1；canvas162设当前canvasHeight，148与高度匹配才复用；所有画布改变路径283/351/395/444复位-1。 |
| `FrameRef` | let | `gray` | `let gray: [UInt8]` | 140 | FrameRef隐式成员初始化接fg，append305–307/searchOffset对齐读取；单槽anchorFrame覆盖/recrop441解除，数组可与局部fg共享值存储，不机械算第二份。 |
| `FrameRef` | let | `w` | `let w: Int` | 141 | 隐式成员初始化取fb.w；append305对输入宽、306传refW；Int随FrameRef值。 |
| `FrameRef` | let | `h` | `let h: Int` | 142 | 隐式成员初始化取fb.h；append306传refH参与可比较行范围。 |
| `FrameRef` | let | `rowMeans` | `let rowMeans: [Double]` | 143 | 隐式成员初始化取fRowMeans；append307传refRowMeans，searchOffset.ncc1D608–612读，单槽覆盖/recrop退出。 |
| `Candidate` | let | `dx` | `let dx: Int` | 564 | Candidate在689/712/717/728构造，主要dx=0或精校横向候选；返回best.dx760–761，纯局部标量。 |
| `Candidate` | let | `dy` | `let dy: Int` | 565 | Candidate在689/712/717/728构造，seeds精校dy；排序/滚动提示725–728/贴边733及返回使用，随searchOffset局部数组退场。 |
| `Candidate` | let | `ncc` | `let ncc: Double` | 566 | Candidate.ncc由ncc2D得分构造，694排序，710–753接受/次峰/歧义选择；局部数值不持输入缓冲。 |
| `GraySignature` | let | `width` | `public let width: Int` | 768 | graySignature205隐式成员初始化取w；meanAbsDiff210/216用真实行跨度，数组索引不以图像点尺寸代替。 |
| `GraySignature` | let | `height` | `public let height: Int` | 769 | graySignature205取h；meanAbsDiff210限定共同行数；签名随lastAppendedSignature覆盖或局部返回退出。 |
| `GraySignature` | let | `bytes` | `public let bytes: [UInt8]` | 770 | graySignature192分配w*h单通道，193–205 CGContext作用域绘制成功才返回；meanAbsDiff219读取。签名保存灰度数组不保存原CGImage；Stitcher.detectOverlap的必要消费链沿旧完整函数证据。 |

### 必要完整执行体身份与调用边

| owner | 完整signature | 原line+lines | 原状态 / 原reviewed_revision |
| --- | --- | ---: | --- |
| `LongShotRGBA` | `private static func drawToBuffer(_ image: CGImage, w: Int, h: Int, space: CGColorSpace) -> [UInt8]` | 33+15 | REVIEWED_OK / `70030300` |
| `LongShotRGBA` | `init(image: CGImage)` | 49+8 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `var canvas: CGImage?` | 147+18 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotStitcher` | `var preview: CGImage?` | 169+16 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` |
| `LongScreenshotStitcher` | `static func graySignature(_ image: CGImage, width: Int) -> GraySignature?` | 189+18 | FIXED / `e37ccbfb+wt` |
| `LongScreenshotStitcher` | `static func meanAbsDiff(_ a: GraySignature, _ b: GraySignature) -> Double` | 209+19 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `func append(frame: CGImage, hintDY: Double, scrollSinceAppend: Double = 0) -> Outcome` | 236+164 | FIXED / `046e90f6+wt` |
| `LongScreenshotStitcher` | `func recrop(xRange: Range<Int>) -> Bool` | 406+42 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `private static func strip(_ fb: LongShotRGBA, startRow: Int, rows: Int, dx: Int, width: Int) -> [UInt8]` | 452+25 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `private static func appendStrip(_ bytes: inout [UInt8], _ gray: inout [UInt8], _ rowMeans: inout [Double], strip: [UInt8], rows: Int, width: Int)` | 479+26 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `private static func redraw(image: CGImage, width: Int) -> CGImage?` | 507+10 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `private static func grayBuffer(_ fb: LongShotRGBA) -> [UInt8]` | 520+14 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `private static func rowMeans(_ g: [UInt8], w: Int, h: Int) -> [Double]` | 535+16 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `private static func isLowTexture(_ means: [Double]) -> Bool` | 553+7 | REVIEWED_OK / `70030300` |
| `LongScreenshotStitcher` | `static func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?` | 573+190 | REVIEWED_OK / `70030300` |

searchOffset内三个原局部完整键的owner均为`LongScreenshotStitcher::static func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?`；signature依次`func usableRows(_ dy: Int) -> (top: Int, start: Int, end: Int)?`592+8、`func ncc1D(_ dy: Int) -> Double`602+22、`func ncc2D(_ dx: Int, _ dy: Int, xStep: Int) -> Double`650+31，原REVIEWED_OK/3387219d，本次不重报为新增键。

线程/生命周期复用Session34包：每Session一个stitcher，`LongScreenshotSession.captureTick()`在原`com.frset.long-screenshot`串行队列424调用append；467–470按原单槽发布preview至main，`finish()`270–290在同队列成canvas再主线程终态回调。`updateMotionCrop`506调用recrop；状态原getter566/569及诊断调用仅复用原证据。Coordinator终态清session，最后在途self退场时stitcher/画布/单槽引用一并退场；最终CGImage交结果窗后按前节关闭/编码出口独立保留。此类没有新增Task/取消机制，不把Session.cancel当成同步释放所有外部结果。

像素口径：RGBA bytes、单通道gray、签名数组和最终CGImage是各自用途的真实缓冲/产物；FrameRef与局部fg、fRowMeans的值赋可能共享写时复制存储。canvas152显式取全幅临时数组，preview176显式只取尾部至多500行；CGContext.makeImage所得最终图可与画布同时存活，实际峰值/写时复制行为按原量测TODO。当前42声明没有新源码可证的多余整屏原provider长期持有，不以静态槽或引用计数归因约2GB。

### 交接与下一入口

42键建议REVIEWED_OK/KEEP，实际业务diff=0，本文件停读停写。准确路径仍本MD，工具无正式send_input，由主协调转Plato。本节稳定后立即处理已授权IslandController.stop的selectionGeneration退出代次；只改该Swift文件及本MD下一独立节。后续回Capture的Stitcher.swift剩余8声明，再Capture其它真实未读文件→Recording→Monitor/Storage仅存储相关；B的普通Monitor范围排除。

## Island退出后旧选区发布：唯一源码FIXED稳定包

### 来源、实际读取版与修改范围

依据B原JSON`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/reviewer-b-transferdock.json#/island_selection_exit_boundary_increment`，该字段已完整读取。唯一源码`apps/FrsetNext/Sources/Features/Island/IslandController.swift`修改前实际文件提交为`cabe3ed497fe6e0ccac1e368820f2d4019361db2`，与B原阅读版一致，当前改前diff=0。改后标识为`cabe3ed497fe6e0ccac1e368820f2d4019361db2 + WORKTREE:ISLAND-STOP-SELECTION-GENERATION`，实际差异`+1/-0`，只在stop首行增加`selectionGeneration &+= 1`。未以HEAD改写任何原阅读版。

本轮作者获主协调唯一授权；B继续只读，Plato唯一共享CSV/docs/索引/Git作者。项目/适用目录AGENTS与三技能已读规则复用；Island目录无另一个AGENTS。本包源码状态FIXED；编译由Plato按统一单工位入口处理，运行时退出/在途AX返回与交互沿原TODO。

### 真实因果、线程与保留的消费者

IslandController不是@MainActor类；生产AppKit/SwiftUI路径在main调用。本次不新增actor/队列/锁。`expand(takeFocus:useOpeningPage:)`761–808仅didExpand且非previewOnly在782调用beginSelectionRefresh。该函数813–827在main递增代次、固定capturedApp，global(userInitiated)队列调用readSelection(in:messagingTimeout:0.25)，再main.async在822只比较本次generation，匹配才823写@Published selection。原stop881–907撤宿主但没有让代次失效，shared存活导致退出前的GCD结果晚到main仍可赋selection；本次并无重新开窗或2GB事件归因。

现在stop882先递增代次，再沿原顺序移除入口、通知、监视器和panel.contentView/panel。退出前捕获的generation不再匹配原main guard，晚回结果及其日志在822返回；GCD读取本体按原0.25秒IPC边界结束，不伪称底层读取被取消。已发布selection保持原值，无清空；新一轮真实展开仍由beginSelectionRefresh产生新代次。`revealContent(after:)`844–851使用同代次和expanded筛正文淡入，停止后沿既有条件淘汰旧回调。

普通collapse853–879不递增代次也不清selection：IslandFeatureContent.swift418–422按钮闭包交performOutside496–501，展开时只保存afterCollapse并收起；surfaceDidChange470–494等几何收起到位后取出action，main复判expanded/visibleSize再491执行，届时才读controller.selection并传AppBootstrap.runSelectionAction。该现存后置消费依赖保留，同一轮collapse期间可接受本次选区结果。AppBootstrap.swift780–821的完整消费者会优先使用显式selection（788–789），仅nil才走原后台读取；Task取消与发布前guard保持其原语义。

退出入口另有IslandController配置应用210的disabled分支，以及FrsetNextApp.swift的`func applicationWillTerminate(_ notification: Notification)`183–191在189调用stop，后者已完整读。IslandFeatureContent.swift、AppBootstrap.swift、FrsetNextApp.swift实际文件版均为`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，本包只读这些消费者。

### 完整键/原字段映射

共同字段：module=Island，file=Features/Island/IslandController.swift，owner=IslandController，feature_id=ISLAND，doc_path=docs/20-源码实现/Features/Island/模块说明.md。下表按本次原CSV真实字段列出，review_note原文继续取既有表及B字段，不复制其大段嵌入JSON。两stored的B原始previous_review_status=NOT_REVIEWED、previous_reviewed_revision为空，B actual_file_revision为cabe3ed497fe6e0ccac1e368820f2d4019361db2；当前表已以同版登记NEEDS_FIX，不能把两阶段混写。

| kind | name | 完整signature | has_body/property_kind/accessors | 原line+lines | 当前表原状态/原reviewed_revision | 本包处理 |
| --- | --- | --- | --- | ---: | --- | --- |
| var | `selection` | `@Published private(set) var selection: AppBootstrap.SelectionResult?` | 0/stored/空 | 92+0 | NEEDS_FIX / `cabe3ed497fe6e0ccac1e368820f2d4019361db2` | FIXED；stop改后881–908，声明行92/94保持 |
| var | `selectionGeneration` | `private var selectionGeneration` | 0/stored/空 | 94+0 | NEEDS_FIX / `cabe3ed497fe6e0ccac1e368820f2d4019361db2` | FIXED；stop改后881–908，声明行92/94保持 |
| func | `surfaceDidChange` | `func surfaceDidChange(size: CGSize, radius: CGFloat)` | 1/空/空 | 470+25 | REVIEWED_OK / `0e47e7019073719f6d7b8d6f0fe171605a41741c` | 直接消费者/代次筛选原身份沿用；无源码差异 |
| func | `performOutside` | `func performOutside(_ action: @escaping () -> Void)` | 1/空/空 | 496+6 | REVIEWED_OK / `70030300` | 直接消费者/代次筛选原身份沿用；无源码差异 |
| func | `expand` | `func expand(takeFocus: Bool = false, useOpeningPage: Bool = true)` | 1/空/空 | 761+48 | REVIEWED_OK / `70030300` | 直接消费者/代次筛选原身份沿用；无源码差异 |
| func | `beginSelectionRefresh` | `private func beginSelectionRefresh()` | 1/空/空 | 813+15 | REVIEWED_OK / `70030300` | 直接消费者/代次筛选原身份沿用；无源码差异 |
| func | `revealContent` | `private func revealContent(after delay: TimeInterval)` | 1/空/空 | 844+8 | FIXED / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` | 直接消费者/代次筛选原身份沿用；无源码差异 |
| func | `collapse` | `func collapse()` | 1/空/空 | 853+27 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` | 直接消费者/代次筛选原身份沿用；无源码差异 |
| func | `stop` | `func stop()` | 1/空/空 | 881+27 | REVIEWED_OK / `81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be` | FIXED；stop改后881–908，声明行92/94保持 |

### stop修改前完整体（881–907）

```swift
    func stop() {
        disarmFirstUpdateProbe()
        entryHoverWork?.cancel(); entryHoverWork = nil; entryHoverID = nil; revealedEntryID = nil
        for entry in entries.values { entry.orderOut(nil) }
        entries.removeAll()
        displays.removeAll()
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        releaseRecordScroll()
        layoutDraft = nil
        collapse()
        showingContent = false
        interacting = false
        menuTracking = false
        activeDisplayID = nil
        panel?.orderOut(nil)
        for token in monitors { NSEvent.removeMonitor(token) }
        monitors.removeAll()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        for observer in menuObservers { NotificationCenter.default.removeObserver(observer) }
        menuObservers.removeAll()
        screenObserver = nil
        panel?.contentView = nil
        panel = nil
    }
```

### stop修改后完整体（881–908；已实际回读）

```swift
    func stop() {
        selectionGeneration &+= 1
        disarmFirstUpdateProbe()
        entryHoverWork?.cancel(); entryHoverWork = nil; entryHoverID = nil; revealedEntryID = nil
        for entry in entries.values { entry.orderOut(nil) }
        entries.removeAll()
        displays.removeAll()
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        releaseRecordScroll()
        layoutDraft = nil
        collapse()
        showingContent = false
        interacting = false
        menuTracking = false
        activeDisplayID = nil
        panel?.orderOut(nil)
        for token in monitors { NSEvent.removeMonitor(token) }
        monitors.removeAll()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        for observer in menuObservers { NotificationCenter.default.removeObserver(observer) }
        menuObservers.removeAll()
        screenObserver = nil
        panel?.contentView = nil
        panel = nil
    }
```

### 异步发布与必要消费者完整体（已实际回读）

#### beginSelectionRefresh（813–827）

```swift
    private func beginSelectionRefresh() {
        selectionGeneration &+= 1
        let generation = selectionGeneration
        let capturedApp = AppBootstrap.frontmostForSelection()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let started = DispatchTime.now().uptimeNanoseconds
            let result = AppBootstrap.readSelection(in: capturedApp, messagingTimeout: 0.25)
            let costMs = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            DispatchQueue.main.async {
                guard let self, self.selectionGeneration == generation else { return }
                self.selection = result
                Log.info("Island", String(format: "岛展开·选区异步读取 %.0fms（不计入开窗准备）", costMs))
            }
        }
    }
```

#### revealContent（844–851）

```swift
    private func revealContent(after delay: TimeInterval) {
        guard !previewOnly else { contentOpacity = 1; return }
        let generation = selectionGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.expanded, self.selectionGeneration == generation else { return }
            withAnimation(.easeOut(duration: 0.22)) { self.contentOpacity = 1 }
        }
    }
```

#### performOutside（496–501）

```swift
    func performOutside(_ action: @escaping () -> Void) {
        if previewOnly { feedback = "操作预览"; return }
        guard expanded else { action(); return }
        afterCollapse = action
        collapse()
    }
```

#### surfaceDidChange（470–494）

```swift
    func surfaceDidChange(size: CGSize, radius: CGFloat) {
        guard size != visibleSize || radius != visibleRadius else { return }
        visibleSize = size
        visibleRadius = radius
        visibleOutline = IslandOutline(radius: radius).path(in: CGRect(origin: .zero, size: size))
        previewViewportChanged?(size)
        updatePointer()
        if !expanded, size == CGSize(width: collapsedWidth, height: notchHeight) {
            let action = afterCollapse
            afterCollapse = nil
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.expanded, self.visibleSize == size else { return }
                self.showingContent = false
                if !self.previewOnly {
                    self.position(collapsed: true)
                    self.panel?.resignKey()
                    if self.hidesCollapsedSurface { self.panel?.orderOut(nil) }
                    self.refreshEntries()
                    self.entryHoverID = nil
                    self.updatePointer(pointerMoved: true)
                }
                action?()
            }
        }
    }
```

#### collapse（853–879）

```swift
    func collapse() {
        // 2026-11-23 阶段计时：同 expand()，只记同步段毫秒。
        // v286：显示时钟探针在同步段之前起表（同 expand 口径修正）。
        let t0 = CFAbsoluteTimeGetCurrent()
        let wasExpanded = expanded
        if wasExpanded, !previewOnly { MotionPacingProbe.shared.run("岛收起", duration: 0.45) }
        if editingLayout { cancelLayoutEditing() }
        if let panel, MainPanelPreviewPopoverCoordinator.shared.hasPreview(from: panel) {
            MainPanelPreviewPopoverCoordinator.shared.dismiss(reason: .panelCollapse)
        }
        hoverWork?.cancel()
        hoverWork = nil
        openedExplicitly = false
        clickPinned = false
        // 正文先退场（120ms），外壳再收（surfaceAnimation 300ms）。
        if !previewOnly { withAnimation(.easeOut(duration: 0.12)) { contentOpacity = 0 } }
        expanded = false
        entryHoverID = nil
        entryHoverWork?.cancel(); entryHoverWork = nil
        revealedEntryID = nil
        if !previewOnly { refreshEntries() }
        hoverArmed = false
        panel?.makeFirstResponder(nil)
        if wasExpanded, !previewOnly {
            Log.info("Island", String(format: "岛收起：首次布局 %.0fms", (CFAbsoluteTimeGetCurrent() - t0) * 1000))
        }
    }
```

IslandFeatureContent的必要直接按钮消费者实际418–422如下；body其它UI沿B原完整执行体，不新增审阅数：

```swift
                ForEach(AISummaryAction.allCases) { action in
                    Button("划词" + action.title) {
                        if previewOnly { controller.feedback = action.title + "预览" }
                        else { controller.performOutside { AppBootstrap.runSelectionAction(action, selection: controller.selection) } }
                    }
                }
```

AppBootstrap.runSelectionAction完整780–821已在工具输出改前与改后回读；其关键输入沿788–789优先采用本次传入selection，802在异步读取后筛取消，805–817分派failure/translate/工具动作。该函数文件未修改，既有完整执行体证据沿原记录，不重复造一份相同函数。

### 实际完整diff

```diff
diff --git a/apps/FrsetNext/Sources/Features/Island/IslandController.swift b/apps/FrsetNext/Sources/Features/Island/IslandController.swift
index 323082cc..010c4f8e 100644
--- a/apps/FrsetNext/Sources/Features/Island/IslandController.swift
+++ b/apps/FrsetNext/Sources/Features/Island/IslandController.swift
@@ -879,6 +879,7 @@ final class IslandController: NSObject, ObservableObject {
     }
 
     func stop() {
+        selectionGeneration &+= 1
         disarmFirstUpdateProbe()
         entryHoverWork?.cancel(); entryHoverWork = nil; entryHoverID = nil; revealedEntryID = nil
         for entry in entries.values { entry.orderOut(nil) }
```

### 稳定交接

本包实际唯一业务源码差异`+1/-0`，完整前后stop、异步发布、普通collapse及后置消费者均已回读。状态FIXED；源码自此停写，保留普通collapse后的选区消费，真实退出/快速重新启用/迟到结果退场与既有实机字段仍沿TODO。当前无正式multi_agent/send_input，准确路径和本节由主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`，不投归档27、不重试App中转。此后回Capture连续stored声明，先Stitcher.swift剩余8键；Recording后只接Monitor/Storage存储范围，排除B普通Monitor。

## Stitcher：八个原stored声明（多图成图/结果释放稳定包）

### 版本与范围

唯一文件`Features/Capture/LongScreenshot/Stitcher.swift`实际阅读版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，读取时差异为空；当前原CSV本次读取版`08d6fb5066756893d9efb23e929b95a25ca40651`，LongScreenshot目录此时只余本节8个NOT_REVIEWED/stored，先前已交Session/HUD/Coordinator/Preview20/Stitcher42排除。本节不以旧快照剩余数替代当前表，不重算已审函数。CodeGraph query定位后连续补本文件1–145的声明/初值与其必要输入、Result承接；三完整原函数与局部sig的阅读身份保持如下。

### 原共同字段与完整身份

```json
{
  "module": "Capture",
  "file": "Features/Capture/LongScreenshot/Stitcher.swift",
  "kind": "let",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| owner | name | 原完整signature | 原line | 初值、直接消费者、图像/取消/释放 |
| --- | --- | --- | ---: | --- |
| `Result` | `image` | `public let image: CGImage` | 22 | Result在stitch98由ctx.makeImage产物output初始化；pickAndStitch219–224后台取result.image编码、main交saveStitchedResult。Result不保存images/normalized/CGContext；这些局部在stitch返回后退场。main闭包持result/PNG至动作完成，最终图按在途消费者释放，不能把Result引用当新增像素副本。 |
| `Result` | `overlaps` | `public let overlaps: [Int]` | 24 | Result在stitch98接相邻图overlaps数组，长度为输入数-1；saveStitchedResult1535求和生成状态消息，仅Int数组，不持原图；与Result/闭包一同退场。 |
| `Stitcher` | `signatureWidth` | `private static let signatureWidth` | 28 | 静态初值128；detectOverlap.sig123交LongScreenshotStitcher.graySignature，真实width取min(image.width,128)，签名单通道数组不存裁剪CGImage。 |
| `Stitcher` | `diffThreshold` | `private static let diffThreshold: Double` | 30 | 静态初值22.0；detectOverlap143将bestScore不大于阈值的bestOverlap返回，否则0，保持非连续图片零重叠语义。 |
| `Stitcher` | `minOverlapRatio` | `private static let minOverlapRatio: CGFloat` | 32 | 静态初值0.02；detectOverlap114与minOverlapRows共同算最小搜索行数，不持图片。 |
| `Stitcher` | `maxOverlapRatio` | `private static let maxOverlapRatio: CGFloat` | 33 | 静态初值0.6；detectOverlap113还以shorter-1钳制maxOverlap，129–139从大到小枚举；同分保持更大重叠。 |
| `Stitcher` | `minOverlapRows` | `private static let minOverlapRows` | 35 | 静态初值2；detectOverlap114保证最小重叠2行，115处理搜索区为空，不新增阈值或分支。 |
| `Stitcher` | `maxStitchFrames` | `public static let maxStitchFrames` | 39 | 静态初值24；实际UI入口pickAndStitch210在解码前按同一值拒绝超额并提示，stitch(images:)45复用限制。stitch(urls:)103先compactMap解码再交images版；本包已追到正式UI入口的预先数量规则，不凭独立公开静态入口假设新业务。 |

### 完整执行体原身份与必要消费链

| owner | 完整signature | 原line+lines | 原状态/原reviewed_revision |
| --- | --- | ---: | --- |
| `Stitcher` | `public static func stitch(_ images: [CGImage]) -> Result?` | 42+58 | REVIEWED_OK / `70030300` |
| `Stitcher` | `public static func stitch(urls: [URL]) -> Result?` | 102+5 | REVIEWED_OK / `70030300` |
| `Stitcher` | `private static func detectOverlap(top: CGImage, bottom: CGImage) -> Int` | 111+34 | REVIEWED_OK / `70030300` |
| `Stitcher::private static func detectOverlap(top: CGImage, bottom: CGImage) -> Int` | `func sig(_ image: CGImage, rows: Int, fromTop: Bool) -> GraySignature?` | 118+7 | REVIEWED_OK / `3387219d` |

实际直接调用入口`CaptureSectionView.private func pickAndStitch()`199–230，本次完整读取版`cb7c2c5b28b0aa78d80074301e6a3bcd8584254e`且差异为空，与本MD1155原完整体一致。UI选择/数量规则后218在GCD global(userInitiated)执行stitch(urls:)，220沿既有ImageProcessor.pngData编码；221回main清isStitching，成功224交`ScreenshotManager.public func saveStitchedResult(_ image: CGImage, pngData: Data?, overlaps: [Int]) -> URL?`1518–1539。本消费者实际文件阅读版`000125b99d3809435d674e6d74e0c6b7831d0d34`，本次函数完整回读且工作区差异为空，旧STITCH-FILENAME-MODE修复已含mode:"long"，不重复修改。

初始化/持有边：stitch(urls:)局部images解码各URL，images版50的normalized对同宽图复用同一CGImage，不按数组条目再计一份像素；宽不符时按现有ImageProcessor.resized入口处理。局部heights/overlaps为值数组。detectOverlap.sig122的cropping临时piece可保留输入provider，但123立即生成独立灰度签名，piece不进入Result或长期槽；签名只在当前评分迭代使用。最终81–98新建RGBA画布绘制normalized并makeImage，Result只有output和重叠数组；输入图与归一化图不被Result字段强存，局部随返回退场。ctx绘制是实际合成，不能把所有引用当同一像素，也不能仅按Result个数断言内存峰值。

消费者1518–1539只利用image尺寸、PNG数据与重叠合计；recent存CapturedImage(url,createdAt)，历史record也存URL/mode，未把传入CGImage再存入manager图像槽。onImageCaptured继续沿原事件/工作流完整证据消费URL/data。本次主线程回调结束后其result/PNG局部解除；已有下游持图按原消费出口另算。该手动动作是既有GCD闭包，无Task/取消句柄或窗口关闭取消分支；本节记录真实行为，不增取消层，不把显式接受的拼接动作继续执行判为新缺陷。

前节3727的成功状态文字completed对应实际`LongScreenshotState.finished`（LongScreenshotSession.swift14）；该处应采用真实枚举名finished。前节3835的采样完整签名为`private func captureTick(force: Bool)`，原337+137，已在本MD913/2460完整记载。本节补准名称，不改两项既有执行体或已交键数。

### 稳定交接

8原stored键建议REVIEWED_OK/KEEP，新确定源码缺陷0，实际业务diff=0，本文件停读停写。Plato按原MD本节定向整合；当前无正式send_input，主协调可直接转本节标题/路径/8键，接收回执不由本代理虚报。后续Capture仅按当前原表扣除已交包选连续完整文件，再Recording→Monitor/Storage存储相关；IslandController源码已交Plato且保持停写。

## ImageProcessor：三个RGBABuffer原stored声明（独立像素所有权稳定包）

### 实际版本与范围

本文件`Features/Capture/Annotation/ImageProcessor.swift`实际读取版`cc463efb53513bd522486d161a2791285464855d`，读取时工作区差异为空。原CSV读取版`08d6fb5066756893d9efb23e929b95a25ca40651`，本节3键仍为NOT_REVIEWED/stored，原字段如下，建议REVIEWED_OK/KEEP；无源码修改。前节Stitcher八键及Island单行包保持停写。

### 原共同字段与逐键证据

```json
{
  "module": "Capture",
  "file": "Features/Capture/Annotation/ImageProcessor.swift",
  "owner": "RGBABuffer",
  "kind": "let",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| kind | name | 原完整signature | 原line | 初值、直接消费者、持有/覆盖/退出 |
| --- | --- | --- | ---: | --- |
| let | `width` | `public let width: Int` | 93 | init97–101接width，rgbaBuffer115取targetWidth或image.width，133按实际绘制宽度构造；colorAt107作行跨度，Eyedropper.pixel39–44将点坐标按buffer.width换设备像素；ScreenSnapshot.averageDifference269–281以同宽高比较单通道样本。 |
| let | `height` | `public let height: Int` | 94 | init99接height，rgbaBuffer117–118在指定宽时按原比例算高，否则取image.height；colorAt106限高，Eyedropper.pixel40–43按height与视图高换算，保持Retina点/像素区分。 |
| let | `pixels` | `public let pixels: [UInt8]` | 95 | init100接像素数组；rgbaBuffer124分配独立base、CGContext131绘制，133以Array(buf)复制为返回数组，125 defer释放原raw指针。RGBABuffer不存CGImage/provider；colorAt108及averageDifference281直接读RGB通道。结构值复制不必等于第二份数组，写时复制按真实写入行为计。 |

### 必要完整执行体原身份

| owner | 完整signature | 原line+lines | 原状态/原reviewed_revision |
| --- | --- | ---: | --- |
| `RGBABuffer` | `public init(width: Int, height: Int, pixels: [UInt8])` | 97+5 | REVIEWED_OK / `70030300` |
| `RGBABuffer` | `public func colorAt(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8)?` | 105+5 | REVIEWED_OK / `70030300` |
| `ImageProcessor` | `static func rgbaBuffer(_ image: CGImage, targetWidth: Int? = nil) -> RGBABuffer?` | 114+21 | FIXED / `20261125` |

完整新字段体覆盖ImageProcessor.swift92–135；其它既有编码/裁剪函数原完整证据保持，未重审。直接持有者EyedropperView.snapshot/buffer在init24–32各接输入图及独立RGBA，pixel37–45读取维度和colorAt；视图绘放大镜用snapshot、取色用buffer，属于两种实际用途，不伪称同一背板，也不将临时let buffer另算副本。Eyedropper文件实际阅读版`33b62b09ec7b0cb5cefcf64830eb43d7353d8a6a`，本次只补必要消费者；controller.buildPickerWindow325–362的onPick弱捕获self/window并判身份/取消，finish282–292取消snapshotCancellation、增sessionGeneration、orderOut并清window和等待者。view随实际窗口对象最终释放时解除buffer；不把清window等同即时回收所有AppKit资源。

另一个生产消费者ScreenSnapshot.swift实际阅读版`46b1d793dd7a4ab80bbf054ca689f777803425d1`，`private static func averageDifference(_ lhs: CGImage, _ rhs: CGImage, screenFrame: CGRect, excluding rect: CGRect? = nil) -> Double?`265–286完整补字段边；两次rgbaBuffer以targetWidth:32得到局部a/b，比较后不写长寿命槽，随函数返回解除。它在原截图候选/Toast排除链运行；本节不重读该已闭合上游，线程与epoch/取消沿873–950原包。

本enum没有Task/缓存，rgbaBuffer同步由调用线程执行，指针仅在当前函数作用域；任一现有guard失败返回nil且defer释放已分配base。取色初始化/事件主线程路径与截图后台比较路径分别沿原消费者，不新增线程保证。当前三字段无新确定源码缺陷，实际raw/数组/图像并存驻留仍沿原量测TODO。

### 稳定交接

3个原stored键稳定，业务diff=0，新确定问题0，本文件停读停写。仅原MD追加本节，工具无正式send_input，由主协调转Plato整合原表/docs/Git；不新建报告。当前Capture两文件收束后优先已授权FloatingClipboardDesk.goBackFilter选中恢复，源码唯一文件按主协调归属，随后回Capture→Recording→存储相关Monitor。

## MosaicTextOnly：五个原stored声明（预热/换图/终态缓存稳定包）

### 实际版本与范围

本文件`Features/Capture/Annotation/MosaicTextOnly.swift`实际读取版`2fa0a7558324d35b1b3058b3a70cd4cadab83337`，读取时工作区差异为空。原CSV读取版`08d6fb5066756893d9efb23e929b95a25ca40651`，本节5键仍为NOT_REVIEWED/stored，原字段如下，建议REVIEWED_OK/KEEP；无源码修改。前节Stitcher八键及Island单行包保持停写。

### 原共同字段与逐键证据

```json
{
  "module": "Capture",
  "file": "Features/Capture/Annotation/MosaicTextOnly.swift",
  "owner": "MosaicTextOnly",
  "has_body": "0",
  "property_kind": "stored",
  "accessors": "",
  "lines": "0",
  "complexity": "1",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "perf_priority": "",
  "review_status": "NOT_REVIEWED",
  "reviewed_revision": "",
  "review_note": "",
  "action": "",
  "measurement": "",
  "perf_issue": "",
  "review2": "",
  "review3": ""
}
```

| kind | name | 原完整signature | 原line | 初值、直接消费者、持有/覆盖/退出 |
| --- | --- | --- | ---: | --- |
| let | `keyEnabled` | `static let keyEnabled` | 15 | 初值annotate.mosaic.textOnly字符串；isEnabled18–21用Preferences值false默认及set读写；AnnotationCanvasView.init116仅启用时调用prewarm，用户偏好/工具行为保持。 |
| let | `cacheLock` | `private static let cacheLock` | 104 | 静态初值NSLock()；prewarm45–49与53–59、clearCache64–70、cachedRects110–113、store117–120同一锁同步访问缓存槽；Vision.perform不持锁。 |
| var | `cachedImage` | `private static var cachedImage: CGImage?` | 105 | 可选初值nil；prewarm55在inFlightImage身份仍匹配才存image，store118同步识别后覆盖；cachedRects112===匹配返回矩形，clearCache65–67只清同一图。缓存强持图，不把同一CGImage在canvas/槽中两引用当两份像素。 |
| var | `cachedLineRects` | `private static var cachedLineRects: [CGRect]` | 106 | 静态初值[]；prewarm56/store119与cachedImage成对在同锁覆盖，cachedRects113按同一身份返回，clearCache67清[]；CGRect数组不保留源CGImage或Vision请求。 |
| var | `inFlightImage` | `private static var inFlightImage: CGImage?` | 107 | 可选初值nil；prewarm48登记当前图，51的GCD闭包另强捕获该图直至recognize完成；54身份匹配才发布并57清槽。clearCache69或新图prewarm48可使旧发布失效，旧Vision本体仍结束后退场；不是Task取消，也不是缓存历史图数组。 |

### 必要完整执行体原身份

| owner | 完整signature | 原line+lines | 原状态/原reviewed_revision |
| --- | --- | ---: | --- |
| `MosaicTextOnly` | `public static var isEnabled: Bool` | 18+4 | REVIEWED_OK / `eee3a91d125d7ecda415a754ddce778ff9f97b37` |
| `MosaicTextOnly` | `public static func textLineRects(in image: CGImage) -> [CGRect]` | 32+6 | FIXED / `20261126` |
| `MosaicTextOnly` | `public static func prewarm(in image: CGImage)` | 44+18 | REVIEWED_OK / `c7e2f9e0+wt` |
| `MosaicTextOnly` | `static func clearCache(for image: CGImage)` | 63+9 | REVIEWED_OK / `9e6ee8b5+wt` |
| `MosaicTextOnly` | `private static func recognize(in image: CGImage) -> [CGRect]` | 74+23 | REVIEWED_OK / `c7e2f9e0+wt` |
| `MosaicTextOnly` | `private static func cachedRects(for image: CGImage) -> [CGRect]?` | 109+6 | REVIEWED_OK / `c7e2f9e0+wt` |
| `MosaicTextOnly` | `private static func store(_ rects: [CGRect], for image: CGImage)` | 116+6 | REVIEWED_OK / `c7e2f9e0+wt` |

连续补本文件1–121，完整预热44–61、clearCache63–71、recognize74–96、cachedRects109–114/store116–121均有真实体；几何stroke/segmentIntersects原完整体不重读、不增审阅量。recognize的VNImageRequestHandler仅当前调用局部，perform完成输出CGRect后退场；没有把VNRequest/handler存进静态槽。

实际生产消费者AnnotationEditorWindow.swift文件阅读版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，窄读AnnotationCanvasView.init(image:)109–119完整体：先Self.decoded输入，再仅isEnabled时prewarm该self.image；image.didSet13–18在身份改变时clearCache(for:oldValue)，deinit121对当前image同样clearCache。`private func textLines() -> [CGRect]`751–757完整体优先其局部textLineCache，否则调用MosaicTextOnly.textLineRects并保存矩形；只为本文件五字段补消费者，不把画布其它stored键提前计已审。

线程/迟到发布：init/换图/鼠标工具调用在原AppKit主线程；prewarm将recognize放global.utility，锁内比较inFlightImage身份后才发布。canvas销毁或换图会清同图inFlightImage，令该旧闭包54条件失败；GCD无法主动取消Vision.perform，强捕获图在实际返回后解除。同步textLineRects未命中时仍按原需求立即recognize并store，不改成异步空结果或等待后台任务。实际可同时存在缓存图、当前inFlight图及尚未返回旧GCD闭包；不能将槽位数当实时图像总数，更不能据此推算2GB。

CaptureModule.swift42–57另有环境变量FRSET_MOSAIC_PROBE=1的原诊断消费者：main.asyncAfter中解码最近图并textLineRects，默认不执行；本轮只读该入口未触发。生产正常缓存释放由canvas换图/销毁承担，诊断路径的静态留图语义按原源码记录，无本轮现场关联。五字段未发现新确定源码缺陷；Vision请求结束/图像退场时差、内存峰值保持原实机TODO。

### 稳定交接

5个原stored键稳定，业务diff=0，新确定问题0，本文件停读停写。仅原MD追加本节，工具无正式send_input，由主协调转Plato整合原表/docs/Git；不新建报告。当前Capture两文件收束后优先已授权FloatingClipboardDesk.goBackFilter选中恢复，源码唯一文件按主协调归属，随后回Capture→Recording→存储相关Monitor。

## Clipboard goBackFilter：筛选快照选中ID随有效查询发布（FIXED独立源码包）

### 实际读取版本、唯一范围与状态

- 唯一业务文件：`apps/FrsetNext/Sources/Features/Clipboard/Floating/FloatingClipboardDesk.swift`；修改前实际文件版`b4aeaa17130dd88cf261656db3038942c68e56a5`且工作区diff为空，修改后`b4aeaa17130dd88cf261656db3038942c68e56a5+wt`，下附实际完整diff为工作区标识，+6/-14。源码现停写，状态FIXED。
- 来源：`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/A-source-review-handoff.json#clipboard_floating_desk_one_hundred_increment.source_findings[0]`已完整读取；A原阅读版与当前文件版相同。CodeGraph query goBackFilter命中本文件243行附近；再完整读取当前goBackFilter/reload/fetch及必要消费者后开发。
- 当前原CSV实际读取版`236ede92ebb31a213339dff9e2e9626798c89b05`。以下保留实际旧键及旧状态；fetch原NEEDS_MEASUREMENT的实机性能TODO持续，源码本缺陷FIXED不冒充VERIFIED。三个改动执行体的原键迁移由Plato负责，A的100 stored证据不重复计数。

### 原完整身份与签名迁移

共同字段：module=`Clipboard`，file=`Features/Clipboard/Floating/FloatingClipboardDesk.swift`，feature_id=`CLIPBOARD`，doc_path=`docs/20-源码实现/Features/Clipboard/模块说明.md`。

| owner | kind | name | 原完整signature | 原line+lines | has_body/property_kind/accessors | 原状态/阅读字段 |
| --- | --- | --- | --- | ---: | --- | --- |
| `FloatingClipDeskStore` | var | `scrollRequest` | `@Published private(set) var scrollRequest` | 88+0 | 0/stored/- | NOT_REVIEWED / `` |
| `FloatingClipDeskStore` | var | `selectedIndex` | `@Published public var selectedIndex: Int` | 112+0 | 0/stored/- | NOT_REVIEWED / `` |
| `FloatingClipDeskStore` | var | `selectedItemID` | `public var selectedItemID: String?` | 120+3 | 1/computed/get | REVIEWED_OK / `1289dc2c7feebd303b28a034d93cb2429c1239c8` |
| `DeskFilterState` | var | `selectedID` | `public var selectedID: String?` | 219+0 | 0/stored/- | NOT_REVIEWED / `` |
| `FloatingClipDeskStore` | var | `filterHistory` | `private var filterHistory: [DeskFilterState]` | 222+0 | 0/stored/- | NOT_REVIEWED / `` |
| `FloatingClipDeskStore` | func | `currentFilterState` | `public func currentFilterState() -> DeskFilterState` | 226+6 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | func | `pushFilterSnapshot` | `public func pushFilterSnapshot()` | 234+6 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | func | `goBackFilter` | `public func goBackFilter() -> Bool` | 243+24 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | func | `reload` | `public func reload(debounce: Bool = false)` | 373+29 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | func | `fetch` | `private func fetch(append: Bool = false)` | 403+82 | 1/-/- | NEEDS_MEASUREMENT / `20261128+wt` |
| `FloatingClipDeskStore` | func | `isCurrentQuery` | `private func isCurrentQuery(_ generation: Int) -> Bool` | 486+5 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | func | `loadMoreIfNeeded` | `public func loadMoreIfNeeded(_ item: ClipboardItem)` | 522+4 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | var | `previewTargetItem` | `public var previewTargetItem: ClipboardItem?` | 554+6 | 1/computed/get | REVIEWED_OK / `1289dc2c7feebd303b28a034d93cb2429c1239c8` |
| `FloatingClipDeskStore` | func | `rebuildPreviewModel` | `public func rebuildPreviewModel(debounce: Bool = false)` | 566+46 | 1/-/- | REVIEWED_OK / `70030300` |
| `FloatingClipDeskStore` | func | `suspendPreview` | `func suspendPreview()` | 613+14 | 1/-/- | REVIEWED_OK / `70030300` |

| 原执行体键 | 修改后完整signature | 修改后完整行段 |
| --- | --- | --- |
| FloatingClipDeskStore / func / goBackFilter | `public func goBackFilter() -> Bool` | 243–258 |
| FloatingClipDeskStore / func / reload | `public func reload(debounce: Bool = false, restoringSelectionID: String? = nil)` | 365–393 |
| FloatingClipDeskStore / func / fetch | `private func fetch(append: Bool = false, restoringSelectionID: String? = nil)` | 395–476 |

### 确定因果及当前最小实现

旧goBackFilter恢复筛选后发main.async，在旧items中找prev.selectedID；目标只在后台新结果中时该块直接return。旧fetch随后仅以发布前当前selectedItemID在新结果中找，导致快照目标丢失、回到当前共有项或0。A给出的非首项A/当前筛选不含A/恢复块先于查询发布条件与当前完整函数吻合。

现在goBackFilter将prev.selectedID通过reload(restoringSelectionID:)传给fetch同轮闭包；reload沿原queryGeneration增代及取消pending/queryWork，最后这轮覆盖筛选didSet产生的中间代次，不另做按ID查询。后台fetch及main发布均保留原isCurrentQuery，发布还保留八项筛选匹配；通过后先以本轮显式恢复ID优先、未传时仍取当前selectedItemID，再对updated查索引。items与loaded字段先更新，随后selectedIndex、scrollRequest、rebuildPreviewModel；显式恢复即使筛选相同也触发既有滚动消费者。未找到目标仍走原queryChanged回0/原索引限界语义；普通reload、append、设置预览调用参数默认nil保留现状。

恢复ID只由本轮两个既有DispatchWorkItem/发布闭包捕获，无新增stored槽、队列或锁；后续新查询与suspendPreview的原增代会令旧发布退出。reload中最后一次有效查询复用原fetch/count，不另建立恢复通道。

### 三个改动函数：真实before/after完整体

#### goBackFilter before（原文件242–266）

```swift
    @discardableResult
    public func goBackFilter() -> Bool {
        guard !settingsPreview, let prev = filterHistory.popLast() else { return false }
        canGoBack = !filterHistory.isEmpty
        // 顺序：先恢复搜索词再恢复分类，避免中间态触发多余查询
        search = prev.search
        kind = prev.kind
        favoriteOnly = prev.favoriteOnly
        favoriteLevel = prev.favoriteLevel
        recentOnly = prev.recentOnly
        noteOnly = prev.noteOnly
        tagGroupID = prev.tagGroupID
        tagFilterID = prev.tagFilterID
        // 选中项：查询回来后按 id 复原
        if let id = prev.selectedID {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.selectedItemID != id,
                      let index = self.items.firstIndex(where: { $0.id == id }) else { return }
                self.selectedIndex = index
                self.rebuildPreviewModel()
                self.scrollRequest += 1
            }
        }
        return true
    }
```

#### goBackFilter after（工作区242–258）

```swift
    @discardableResult
    public func goBackFilter() -> Bool {
        guard !settingsPreview, let prev = filterHistory.popLast() else { return false }
        canGoBack = !filterHistory.isEmpty
        // 顺序：先恢复搜索词再恢复分类，避免中间态触发多余查询
        search = prev.search
        kind = prev.kind
        favoriteOnly = prev.favoriteOnly
        favoriteLevel = prev.favoriteLevel
        recentOnly = prev.recentOnly
        noteOnly = prev.noteOnly
        tagGroupID = prev.tagGroupID
        tagFilterID = prev.tagFilterID
        // 选中项：查询回来后按 id 复原
        reload(restoringSelectionID: prev.selectedID)
        return true
    }
```

#### reload before（原文件373–401）

```swift
    public func reload(debounce: Bool = false) {
        if settingsPreview {
            let selectedID = selectedItemID
            items = previewSource.filter {
                kind.matches($0) && (search.isEmpty ||
                    ($0.content ?? $0.displayTitle).localizedCaseInsensitiveContains(search))
            }
            totalInKind = items.count
            selectedIndex = selectedID.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
            rebuildPreviewModel()
            return
        }
        queryStateLock.lock()
        queryGeneration += 1
        queryStateLock.unlock()
        pending?.cancel()
        queryWork?.cancel()
        isLoading = true
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.fetch()
        }
        pending = work
        if debounce {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
        } else {
            work.perform()
        }
    }
```

#### reload after（工作区365–393）

```swift
    public func reload(debounce: Bool = false, restoringSelectionID: String? = nil) {
        if settingsPreview {
            let selectedID = selectedItemID
            items = previewSource.filter {
                kind.matches($0) && (search.isEmpty ||
                    ($0.content ?? $0.displayTitle).localizedCaseInsensitiveContains(search))
            }
            totalInKind = items.count
            selectedIndex = selectedID.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
            rebuildPreviewModel()
            return
        }
        queryStateLock.lock()
        queryGeneration += 1
        queryStateLock.unlock()
        pending?.cancel()
        queryWork?.cancel()
        isLoading = true
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.fetch(restoringSelectionID: restoringSelectionID)
        }
        pending = work
        if debounce {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
        } else {
            work.perform()
        }
    }
```

#### fetch before（原文件403–484）

```swift
    private func fetch(append: Bool = false) {
        let kind = self.kind
        let search = self.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = ClipboardQuery(filter: kind, search: search, tagID: tagFilterID,
                                   favoriteOnly: favoriteOnly,
                                   favoriteLevel: favoriteLevel, tagGroupID: tagGroupID,
                                   recentOnly: recentOnly,
                                   noteOnlyOverride: noteOnly ? true : nil,
                                   limit: append ? 120 : max(120, items.count),
                                   offset: append ? items.count : 0)
        queryStateLock.lock()
        let generation = queryGeneration
        queryStateLock.unlock()
        let currentTotal = totalInKind

        isLoading = true
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isCurrentQuery(generation) else { return }
            var resolvedQuery = query
            if !search.isEmpty {
                resolvedQuery.precomputedOCRDedupeKeys = ClipboardOCRTextStorage.matchingDedupeKeys(query: search)
            }
            let fetched = autoreleasepool { ClipboardRepository.shared.fetch(resolvedQuery) }
            let total = append ? currentTotal
                : ClipboardRepository.shared.count(resolvedQuery)
            DispatchQueue.main.async {
                guard self.isCurrentQuery(generation) else { return }
                // 查询期间用户又改了条件：丢弃这次结果，避免列表和分类/搜索不一致
                guard kind == self.kind,
                      search == self.search.trimmingCharacters(in: .whitespacesAndNewlines),
                      query.tagID == self.tagFilterID,
                      query.favoriteOnly == self.favoriteOnly,
                      query.favoriteLevel == self.favoriteLevel,
                      query.recentOnly == self.recentOnly,
                      query.tagGroupID == self.tagGroupID,
                      query.noteOnly == self.noteOnly else { return }
                self.queryWork = nil
                let selectedID = self.selectedItemID
                let queryChanged = kind != self.loadedKind || search != self.loadedSearch
                    || query.tagID != self.loadedTagFilterID
                    || query.favoriteOnly != self.loadedFavoriteOnly
                    || query.favoriteLevel != self.loadedFavoriteLevel
                    || query.recentOnly != self.loadedRecentOnly
                    || query.tagGroupID != self.loadedTagGroupID
                    || query.noteOnly != self.loadedNoteOnly
                let updated: [ClipboardItem]
                if append {
                    let existingIDs = Set(self.items.map(\.id))
                    updated = self.items + fetched.filter { !existingIDs.contains($0.id) }
                } else {
                    updated = fetched
                }
                if self.items != updated { self.items = updated }
                if self.totalInKind != total { self.totalInKind = total }
                self.loadedKind = kind
                self.loadedSearch = search
                self.loadedTagFilterID = query.tagID
                self.loadedFavoriteOnly = query.favoriteOnly
                self.loadedFavoriteLevel = query.favoriteLevel
                self.loadedRecentOnly = query.recentOnly
                self.loadedTagGroupID = query.tagGroupID
                self.loadedNoteOnly = query.noteOnly
                self.isLoading = false
                // v286 分类切换保位置：新列表里还有原选中项就落到它现在的
                // index，只有找不到时才回 0（原实现 queryChanged 一律回顶）。
                let index = selectedID.flatMap { id in updated.firstIndex { $0.id == id } }
                let restored: Int
                if let index {
                    restored = index
                } else if queryChanged {
                    restored = 0
                } else {
                    restored = min(self.selectedIndex, max(0, updated.count - 1))
                }
                if self.selectedIndex != restored { self.selectedIndex = restored }
                if queryChanged { self.scrollRequest += 1 }
                self.rebuildPreviewModel()
            }
        }
        queryWork = work
        queue.async(execute: work)
    }
```

#### fetch after（工作区395–476）

```swift
    private func fetch(append: Bool = false, restoringSelectionID: String? = nil) {
        let kind = self.kind
        let search = self.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = ClipboardQuery(filter: kind, search: search, tagID: tagFilterID,
                                   favoriteOnly: favoriteOnly,
                                   favoriteLevel: favoriteLevel, tagGroupID: tagGroupID,
                                   recentOnly: recentOnly,
                                   noteOnlyOverride: noteOnly ? true : nil,
                                   limit: append ? 120 : max(120, items.count),
                                   offset: append ? items.count : 0)
        queryStateLock.lock()
        let generation = queryGeneration
        queryStateLock.unlock()
        let currentTotal = totalInKind

        isLoading = true
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isCurrentQuery(generation) else { return }
            var resolvedQuery = query
            if !search.isEmpty {
                resolvedQuery.precomputedOCRDedupeKeys = ClipboardOCRTextStorage.matchingDedupeKeys(query: search)
            }
            let fetched = autoreleasepool { ClipboardRepository.shared.fetch(resolvedQuery) }
            let total = append ? currentTotal
                : ClipboardRepository.shared.count(resolvedQuery)
            DispatchQueue.main.async {
                guard self.isCurrentQuery(generation) else { return }
                // 查询期间用户又改了条件：丢弃这次结果，避免列表和分类/搜索不一致
                guard kind == self.kind,
                      search == self.search.trimmingCharacters(in: .whitespacesAndNewlines),
                      query.tagID == self.tagFilterID,
                      query.favoriteOnly == self.favoriteOnly,
                      query.favoriteLevel == self.favoriteLevel,
                      query.recentOnly == self.recentOnly,
                      query.tagGroupID == self.tagGroupID,
                      query.noteOnly == self.noteOnly else { return }
                self.queryWork = nil
                let selectedID = restoringSelectionID ?? self.selectedItemID
                let queryChanged = kind != self.loadedKind || search != self.loadedSearch
                    || query.tagID != self.loadedTagFilterID
                    || query.favoriteOnly != self.loadedFavoriteOnly
                    || query.favoriteLevel != self.loadedFavoriteLevel
                    || query.recentOnly != self.loadedRecentOnly
                    || query.tagGroupID != self.loadedTagGroupID
                    || query.noteOnly != self.loadedNoteOnly
                let updated: [ClipboardItem]
                if append {
                    let existingIDs = Set(self.items.map(\.id))
                    updated = self.items + fetched.filter { !existingIDs.contains($0.id) }
                } else {
                    updated = fetched
                }
                if self.items != updated { self.items = updated }
                if self.totalInKind != total { self.totalInKind = total }
                self.loadedKind = kind
                self.loadedSearch = search
                self.loadedTagFilterID = query.tagID
                self.loadedFavoriteOnly = query.favoriteOnly
                self.loadedFavoriteLevel = query.favoriteLevel
                self.loadedRecentOnly = query.recentOnly
                self.loadedTagGroupID = query.tagGroupID
                self.loadedNoteOnly = query.noteOnly
                self.isLoading = false
                // v286 分类切换保位置：新列表里还有原选中项就落到它现在的
                // index，只有找不到时才回 0（原实现 queryChanged 一律回顶）。
                let index = selectedID.flatMap { id in updated.firstIndex { $0.id == id } }
                let restored: Int
                if let index {
                    restored = index
                } else if queryChanged {
                    restored = 0
                } else {
                    restored = min(self.selectedIndex, max(0, updated.count - 1))
                }
                if self.selectedIndex != restored { self.selectedIndex = restored }
                if queryChanged || restoringSelectionID != nil { self.scrollRequest += 1 }
                self.rebuildPreviewModel()
            }
        }
        queryWork = work
        queue.async(execute: work)
    }
```

### 必要消费者与线程/取消/预览生命周期

入口复用A已完整读取的sidebarPane/body证据；本次只补调用边。当前.onExitCommand790–810完整回读，793调用goBackFilter；侧栏Button1211–1213调用同函数。筛选快照来自以下原函数，未改：

`currentFilterState`工作区226–231：

```swift
    public func currentFilterState() -> DeskFilterState {
        DeskFilterState(kind: kind, favoriteOnly: favoriteOnly, favoriteLevel: favoriteLevel,
                        recentOnly: recentOnly, noteOnly: noteOnly,
                        tagGroupID: tagGroupID, tagFilterID: tagFilterID,
                        search: search, selectedID: selectedItemID)
    }
```

`pushFilterSnapshot`工作区234–239：

```swift
    public func pushFilterSnapshot() {
        guard !settingsPreview else { return }
        filterHistory.append(currentFilterState())
        if filterHistory.count > 30 { filterHistory.removeFirst() }
        if !canGoBack { canGoBack = true }
    }
```

`isCurrentQuery`工作区478–482：

```swift
    private func isCurrentQuery(_ generation: Int) -> Bool {
        queryStateLock.lock()
        defer { queryStateLock.unlock() }
        return generation == queryGeneration
    }
```

`loadMoreIfNeeded`工作区514–517：

```swift
    public func loadMoreIfNeeded(_ item: ClipboardItem) {
        guard !settingsPreview, !isLoading, item.id == items.last?.id, items.count < totalInKind else { return }
        fetch(append: true)
    }
```

`previewTargetItem`工作区546–551：

```swift
    public var previewTargetItem: ClipboardItem? {
        if let id = hoveredItemID, let item = items.first(where: { $0.id == id }) {
            return item
        }
        return selectedItem
    }
```

`rebuildPreviewModel`工作区558–603：

```swift
    public func rebuildPreviewModel(debounce: Bool = false) {
        let target = previewTargetItem
        if settingsPreview { previewModel = target.flatMap { previewContents[$0.id] }; return }
        if let item = target, previewModel?.item == item {
            previewTask?.cancel()
            previewRequestedItem = nil
            return
        }
        if let item = target, let cached = previewCache.object(forKey: item.id as NSString),
           cached.model.item == item {
            previewTask?.cancel()
            previewRequestedItem = nil
            previewModel = cached.model
            return
        }
        if debounce, previewRequestedItem == target { return }
        previewTask?.cancel()
        previewRequestedItem = target
        guard let item = target else {
            previewModel = nil
            return
        }
        // 2026-11-19：悬停仅合并最终选择，取消的任务在读盘前退出。
        previewTask = Task { @MainActor [weak self] in
            if debounce { try? await Task.sleep(nanoseconds: 60_000_000) }
            guard !Task.isCancelled else { return }
            let loader = Task.detached(priority: .userInitiated) { () -> PreviewPopoverContentModel? in
                guard !Task.isCancelled else { return nil }
                let text = PreviewPopoverDataBridge.shared.fullText(for: item)
                guard !Task.isCancelled else { return nil }
                return PreviewPopoverContentModel(item: item, source: .floatingPreview,
                    sessionID: UUID(), inlineText: text, fullTextLoaded: true)
            }
            let model = await withTaskCancellationHandler(operation: { await loader.value },
                                                          onCancel: { loader.cancel() })
            guard !Task.isCancelled, let self, self.previewTargetItem == item else { return }
            self.previewRequestedItem = nil
            self.previewTask = nil
            self.previewModel = model
            if let model, model.inlineText.utf8.count <= 1_048_576,
               [.text, .fileBackedText, .markdown, .json, .code].contains(model.kind) {
                self.previewCache.setObject(CachedPreview(model), forKey: item.id as NSString,
                                            cost: model.inlineText.utf8.count)
            }
        }
    }
```

`suspendPreview`工作区605–618：

```swift
    func suspendPreview() {
        queryStateLock.lock()
        queryGeneration += 1
        queryStateLock.unlock()
        pending?.cancel()
        queryWork?.cancel()
        pending = nil
        isLoading = false
        previewTask?.cancel()
        previewRequestedItem = nil
        previewModel = nil
        hoveredItemID = nil
        previewCache.removeAllObjects()
    }
```

- UI按钮/Esc在主线程调用；reload的筛选写入、快照ID捕获及pending perform仍在原调用线程，60ms主队列防抖路径保持。queryGeneration以原NSLock访问，现有后台队列原名`frset.clipdesk.query`，定义277行；SQLite fetch/count在原queue的DispatchWorkItem中，主队列校代及筛选后才发布。
- grid当前1492–1499、list1579–1586的完整scrollRequest闭包均在发布后读取selectedItemID，再main.async/原PanelMotion滚到该id；无需改UI消费者。selectedItemID120–122由最终items/selectedIndex计算，保持Retina/排版/触控与原滚动动画。
- rebuildPreviewModel完整体已回读：目标仍按previewTargetItem悬停优先/选中回落；原previewTask取消、detached loader取消传递、发布前Task.isCancelled及目标相等条件持续。新恢复ID不持图、不改变预览内容或缓存寿命。
- suspendPreview完整体已回读：增queryGeneration、取消查询/pending与previewTask，清请求/模型/hover/cache；旧恢复闭包仅能结束，不会跨退出覆盖新列表。loadMoreIfNeeded仍fetch(append:true)，默认恢复参数nil。
- 同目录外部直接调用FloatingClipboardWindow.swift:219的`FloatingClipDeskStore.shared.reload()`沿原完整窗口包复用；新增参数有默认值，调用签名无迁移需求。浮动工作台自身其余reload/fetch调用均已定向搜索，未增加业务文件。
- 原sidebarWidth读取190.0仍在工作区681行，当前差异只含下列六处，无改动该已交成果。无需新实机采集；回退非首项/同筛选不同选中/途中改筛选或关闭/网格与列表定位的真实行为交Plato保留原验证TODO，源码只记FIXED。

### 实际完整差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/Floating/FloatingClipboardDesk.swift b/apps/FrsetNext/Sources/Features/Clipboard/Floating/FloatingClipboardDesk.swift
index 3d4e7add..6a67f97d 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/Floating/FloatingClipboardDesk.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/Floating/FloatingClipboardDesk.swift
@@ -253,15 +253,7 @@ public final class FloatingClipDeskStore: ObservableObject {
         tagGroupID = prev.tagGroupID
         tagFilterID = prev.tagFilterID
         // 选中项：查询回来后按 id 复原
-        if let id = prev.selectedID {
-            DispatchQueue.main.async { [weak self] in
-                guard let self, self.selectedItemID != id,
-                      let index = self.items.firstIndex(where: { $0.id == id }) else { return }
-                self.selectedIndex = index
-                self.rebuildPreviewModel()
-                self.scrollRequest += 1
-            }
-        }
+        reload(restoringSelectionID: prev.selectedID)
         return true
     }
 
@@ -370,7 +362,7 @@ public final class FloatingClipDeskStore: ObservableObject {
     // MARK: 查询
 
     /// 重新查询（debounce = true 用于输入过程中，避免每个字符打一次 SQL）
-    public func reload(debounce: Bool = false) {
+    public func reload(debounce: Bool = false, restoringSelectionID: String? = nil) {
         if settingsPreview {
             let selectedID = selectedItemID
             items = previewSource.filter {
@@ -390,7 +382,7 @@ public final class FloatingClipDeskStore: ObservableObject {
         isLoading = true
         let work = DispatchWorkItem { [weak self] in
             self?.pending = nil
-            self?.fetch()
+            self?.fetch(restoringSelectionID: restoringSelectionID)
         }
         pending = work
         if debounce {
@@ -400,7 +392,7 @@ public final class FloatingClipDeskStore: ObservableObject {
         }
     }
 
-    private func fetch(append: Bool = false) {
+    private func fetch(append: Bool = false, restoringSelectionID: String? = nil) {
         let kind = self.kind
         let search = self.search.trimmingCharacters(in: .whitespacesAndNewlines)
         let query = ClipboardQuery(filter: kind, search: search, tagID: tagFilterID,
@@ -437,7 +429,7 @@ public final class FloatingClipDeskStore: ObservableObject {
                       query.tagGroupID == self.tagGroupID,
                       query.noteOnly == self.noteOnly else { return }
                 self.queryWork = nil
-                let selectedID = self.selectedItemID
+                let selectedID = restoringSelectionID ?? self.selectedItemID
                 let queryChanged = kind != self.loadedKind || search != self.loadedSearch
                     || query.tagID != self.loadedTagFilterID
                     || query.favoriteOnly != self.loadedFavoriteOnly
@@ -475,7 +467,7 @@ public final class FloatingClipDeskStore: ObservableObject {
                     restored = min(self.selectedIndex, max(0, updated.count - 1))
                 }
                 if self.selectedIndex != restored { self.selectedIndex = restored }
-                if queryChanged { self.scrollRequest += 1 }
+                if queryChanged || restoringSelectionID != nil { self.scrollRequest += 1 }
                 self.rebuildPreviewModel()
             }
         }
```

### 停写交接

本包一项确定缺陷、三个执行体改动、单Swift +6/-14；完整原键/原状态、实际阅读版、前后体及消费者均稳定。仅本MD新增此节，CSV/docs/索引/Git/无UI串行编译由Plato统一。当前运行时ALL_TOOLS按name查询send_input结果为空，未尝试App跨线程投递；由主协调将本节准确路径/稳定行段交Plato（agent_id `01a23eb2-02b4-7311-89c0-926cf108251c`）。FloatingClipboardDesk.swift自本次回读后停写；回Capture连续原stored队列，前两节ImageProcessor3/MosaicTextOnly5亦为稳定增量，不重复旧链。


## Capture Annotation相邻声明包：原表扣除及共同读取范围（27键）

当前原CSV实际读取版`1a32ae4717977ba0904714bf10eaa5bf2755d674`，读取时该CSV及本包源文件/必要消费者相对已提交版本diff均为0。正式树`/Volumes/Lexar/Project/kitnest-performance`、分支main。已交Session/HUD/Coordinator/Preview/长图帧流/Stitcher42+8/ImageProcessor3/Mosaic5/ScreenshotManager/ScreenSnapshot及原32stored包由当前原表状态和本MD既有节扣除；本包仅以下三个此前NOT_REVIEWED文件的27键，不复计原执行体。B非Storage Monitor、A Clipboard不在本包范围。

沿用适用AGENTS及review-governance、kitnest-perf-lens、fast-anything；本轮补齐完整规则原文，目标Annotation目录/work目录无额外AGENTS。CodeGraph status返回索引有效，query ObjectRemovalEngine定位唯一入口与applyRemoval；随后只读目标三文件和必要直接消费者。27键执行体类别均为stored声明。

必要消费者的实际文件阅读版本：

| 文件（均在apps/FrsetNext/Sources/下） | 实际文件版 |
| --- | --- |
| `Features/Capture/Annotation/AnnotationEditorWindow.swift` | `0f00f957bfc80946ee0516fb2d7412295f0f78fa` |
| `Features/Capture/Annotation/AnnotationCompositor.swift` | `317a15f8d29cd45f280ed888b4d25c80ae9dd2f8` |
| `Features/Capture/Screenshot/CaptureAppearanceDraft.swift` | `85571a9b6c7a52d7cd4bc7034c762d6234596bc3` |
| `Features/Capture/Screenshot/CaptureAppearanceSample.swift` | `4764a1ec66dba63f5022966616dfed93debbcc8b` |
| `Features/Capture/Screenshot/CaptureSettingsPane.swift` | `2291e6e7563eea7e4067940d818506907fe90db2` |
| `Core/Runtime/Preferences.swift` | `47fa269fcacd7c1eff7c0a2e1f07bb9ff914015f` |

## ObjectRemovalEngine：四个原stored声明（抹除引擎/瞬态像素持有稳定包）

### 实际版本、身份与初值

原文件：`Features/Capture/Annotation/ObjectRemovalEngine.swift`。实际读取版`8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e`，工作区diff=0。完整读取当前文件1–370行，补齐唯一直接消费者AnnotationCanvasView.applyRemoval及成图替换/撤销/关闭边。未将原已审执行体另计新键。

共同原字段：`module=Capture`、`feature_id=CAPTURE`、`doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；以下均为原扫描器实际stored键，`has_body=0`、`property_kind=stored`、`accessors=""`、`lines=0`，原`review_status=NOT_REVIEWED`、`reviewed_revision=""`。本节结论供Plato导入`REVIEWED_OK`，不替代原量测TODO。

| owner | kind | name | 原完整signature | 原line | 初始化、直接消费者及释放范围 |
| --- | --- | --- | --- | ---: | --- |
| `ObjectRemovalEngine` | var | `engines` | `public static var engines: [RemovalEngine]` | 32 | 初值[DiffusionInpainter()]；本文件35–38取engines.first并同步调用协议inpaint。Capture定向引用只见此初始化及AnnotationCanvasView.applyRemoval936调用入口，未发现运行时追加/替换写者；静态数组保留引擎值，默认引擎只存name，无CGImage或工作缓冲字段。 |
| `DiffusionInpainter` | let | `name` | `public let name` | 43 | 初值String「扩散修复（离线）」；满足RemovalEngine.name get协议。当前实际inpaint消费路径取首个引擎后只调用inpaint，没有读此显示名；保留元数据，生命周期随引擎值。 |
| `DiffusionInpainter` | let | `workMaxSide` | `static let workMaxSide` | 48 | 初值Int384；DiffusionInpainter.inpaint57以min(1.0,384/max(w,h))求工作尺度，58–62创建同步降采样尺寸/数组；常量不持输入图，原图w/h仍用于最终原尺寸合成。 |
| `DiffusionInpainter` | let | `omega` | `static let omega` | 50 | 初值Double1.85；sorSolve194复制到局部omega，212–215仅参与RGB超松弛更新；静态Double不持图，迭代状态均在本次调用局部数组。 |

### 完整执行体及直接消费者边

- `ObjectRemovalEngine.public static func inpaint(image: CGImage, mask: CGImage) -> CGImage?`35–38：数组为空返回nil，存在首个引擎就同步转发。
- `DiffusionInpainter.public init()`45；`public func inpaint(image: CGImage, mask: CGImage) -> CGImage?`52–115：尺寸一致才降采样，74–81沿原空洞/全洞失败反馈；84进solveLevels；92–114生成填充/羽化/原尺寸结果，返回CGDataProvider承接的Data(ob)像素。输入image/mask、imgBuf、maskBuf、solution、filledBytes、baseBuf、fillBuf、featherBuf和ob属于本轮调用，四个stored键均不保存它们。var ob=baseBuf是Swift数组赋值，实际改写前后的存储关系沿值语义，未用引用数量计像素副本。
- `static func solveLevels(imgBuf: [UInt8], isHole: [Bool], w: Int, h: Int) -> [Double]`121–152；`static func sorSolve(img: [UInt8], isHole: [Bool], w: Int, h: Int, iterations: Int, initial: [Double]?, upsampleFrom: (w: Int, h: Int)?) -> [Double]`155–223完整读取。多级数组/初值仅在当前同步栈中传递，无静态缓存或后台Task；228–369的最近邻、RGBA/灰度、模糊完整辅助体均已读。rgbaBytes276–289、rgbaGray292–306、downsample309–321的显式allocate均以defer deallocate收尾；返回Array另由返回值承接。CGContext(data:nil)和CGDataProvider产出的图像由局部结果/最终返回值持有。
- 真实入口是`AnnotationCanvasView.override func mouseUp(with event: NSEvent)`654起的removal分支668–674：抓到非空stroke后调用`private func applyRemoval(stroke: [CGPoint])`892–957。本次完整读取applyRemoval：主线程建立灰度mask、defer释放ptr，932捕获当前base；935全局userInitiated队列同步跑引擎，937返回main。此任务未设计Task/DispatchWorkItem取消句柄；现有退出策略是弱self及940图像身份比较，旧底图结果不能替换已经换图的画布。
- 完成前后台闭包保留base/mask；完成闭包还保留cleaned及记录所需stroke/r。main闭包self已释放或image身份变化时退出，闭包销毁解除这轮输入/结果引用；成功948替换image、949清旧马赛克缓存、950写imageSnapshot(old:base,new:cleaned)。这份旧图持有用于撤销，未另算成像素复制。
- 已完整读取`private func record(_ op: EditOp, coalescing: Bool = true)`1389–1415、`private func trimOps()`1426–1439、`func undo()`1441–1450、`func redo()`1452–1460、`private func apply(_ op: EditOp, forward: Bool)`1462–1483及`func clear()`1485–1494：保留原40层/8个imageSnapshot限制；新操作清redoOps，clear清两栈，图像恢复经image didSet16清对应MosaicTextOnly旧缓存。此处仅消费证据，不把AnnotationEditorWindow原stored键计为本包新增。
- `AnnotationEditorController.public func open(image: CGImage, tool: AnnotationTool? = nil)`2145–2183及`public func windowWillClose(_ notification: Notification)`2185–2196已完整补读：换图先关旧编辑窗并清window/sourcePath，关闭仅在通知窗身份匹配时写标注JSON并清两槽。画布deinit121只清对应识码缓存；画布、撤销栈、弹层及未完成计算各有自己的最后引用，不能把window=nil写成所有像素当场释放。

### 本文件结论与实机字段

四声明均有实际初值和消费/持有出口，源码diff=0，新确定缺陷0。后台抹除工作结束前保留输入、撤销栈保留新旧图均为当前真实行为；未据此推断约2GB现场。实机待确认字段沿原TODO：本轮输入尺寸、抹除耗时、关窗时在途计算持续时间、任务完成/撤销淘汰前后的实际footprint；当前不采集。该Swift及本节停写。

## TextFontPopover：11个原stored声明（字体弹层/弱回调稳定包）

### 实际版本、身份与初值

原文件：`Features/Capture/Annotation/TextFontPopover.swift`。实际读取版`43c907216dc2223ea7a5081d1c70c79bf3a98e32`，工作区diff=0。完整读取当前文件1–140行；执行体body原证据a76e963b08839572257b18dd63c77883c147d999继续沿用，新增的是原stored初值和画布注入/改写/关闭消费者。

共同原字段：`module=Capture`、`feature_id=CAPTURE`、`doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；以下均为原扫描器实际stored键，`has_body=0`、`property_kind=stored`、`accessors=""`、`lines=0`，原`review_status=NOT_REVIEWED`、`reviewed_revision=""`。本节结论供Plato导入`REVIEWED_OK`，不替代原量测TODO。

| owner | kind | name | 原完整signature | 原line | 初始化、直接消费者及释放范围 |
| --- | --- | --- | --- | ---: | --- |
| `TextFontModel` | var | `size` | `@Published var size: Double` | 13 | 初值Double1；showFontPopover1171用当前annotation.lineWidth覆盖，body60–62读写滑杆并调用onSize，mutateSelectedText1160从外部改字号同步回此值。 |
| `TextFontModel` | var | `weight` | `@Published var weight: Int` | 14 | 初值Int1；showFontPopover1172覆盖，body75–82用0/1/2分段控件读写并发onWeight，外部更新1161回传。 |
| `TextFontModel` | var | `colorHex` | `@Published var colorHex: String` | 15 | 初值#FF3B30；showFontPopover1173覆盖；色板94–95/自定义117–118保存选色并发onColor，外部更新1162回传。只保留String。 |
| `TextFontModel` | var | `onSize` | `var onSize: ((Double) -> Void)?` | 17 | 初值nil；showFontPopover1174赋[weak self]回调→applyTextSizeToSelection→mutateSelectedText；body61触发，不强持画布或图像。 |
| `TextFontModel` | var | `onWeight` | `var onWeight: ((Int) -> Void)?` | 18 | 初值nil；showFontPopover1175赋[weak self]→applyWeightToSelection，body77触发；弱画布引用。 |
| `TextFontModel` | var | `onColor` | `var onColor: ((String) -> Void)?` | 19 | 初值nil；showFontPopover1176赋[weak self]→applyColorToSelection；色板95/自定义118触发；弱画布引用。 |
| `TextFontModel` | var | `onDelete` | `var onDelete: (() -> Void)?` | 20 | 初值nil；showFontPopover1177–1180赋弱回调，依次deleteSelectedText及closeFontPopover；body126–127触发。 |
| `TextFontModel` | var | `onClose` | `var onClose: (() -> Void)?` | 22 | 初值nil；showFontPopover1181赋弱回调→closeFontPopover；body42关闭按钮和138 Esc调用，沿现有applicationDefined弹层流程。 |
| `TextFontModel` | let | `sizeRange` | `static let sizeRange: ClosedRange<Double>` | 25 | 初值ClosedRange<Double>1...12；body62唯一滑杆范围消费者。实际字体绘制仍经AnnotationCompositor.fontSize634–636的max(12,min(lineWidth*6,72))；不把本文件注释6px起始当实际绘制结论。 |
| `TextFontPopoverView` | var | `model` | `@ObservedObject var model: TextFontModel` | 29 | 无默认实例；makeFontPopover1189–1199创建NSHostingController(rootView:TextFontPopoverView(model:fontModel))注入画布1053的既有TextFontModel。ObservedObject观察同一对象，不复制底图。 |
| `TextFontPopoverView` | let | `palette` | `private static let palette: [String]` | 31 | 初值8个十六进制色串#FF3B30/#FF9500/#FFCC00/#34C759/#0A84FF/#AF52DE/#FFFFFF/#1C1C1E；body91 ForEach生成色板，选色改model及现有回调。静态数组只存颜色String。 |

### 完整消费者及发布/关闭

- `TextFontPopoverView.var body: some View`34–139完整读到；值写入发生在SwiftUI Slider/Picker/Button/ColorPicker/Exit UI回调，无后台Task、图像字段或像素生产入口。
- 画布`private func showFontPopover(for annotation: Annotation, at rect: CGRect)`1170–1187完整读取：每次打开先同步三个值、重绑五个弱回调，再复用或创建fontPopover，已显示时先close再show。下一次选中注入会覆盖旧样式与回调；闭包只弱持当前画布，未捕获图像或旧annotation。
- `private func makeFontPopover() -> NSPopover`1189–1199完整读取：applicationDefined、animates=true、hosting root观察同一fontModel；`func closeFontPopover()`1201–1203只调用close，正常隐藏时保留弹层与模型供复用，未把隐藏写成销毁。
- `func selectText(_ annotation: Annotation?)`1113–1120、`func applyTextSizeToSelection(_ value: CGFloat)`1123–1125、`func applyColorToSelection(_ hex: String)`1128–1131、`func applyWeightToSelection(_ value: Int)`1134–1136、`func deleteSelectedText()`1139–1146、`private func mutateSelectedText(_ body: (inout Annotation) -> Void)`1148–1165均完整补读。目标按selectedTextID在当前annotations中定位，写回/原撤销记录/工具条同步后再更新可见弹层；删除和取消选中均关弹层。
- 关闭/换工具沿画布tool didSet22–33→selectText(nil)→close；onClose及Esc沿同一入口。上节完整open(image:tool:)/windowWillClose消费边复用；fontModel由画布、hosting视图持有，回调不反向强持画布。弹层保留的是数字/色串/弱回调，无源CGImage槽；最后的窗口/画布/hosting引用退出才结束各自持有。
- 字重与字号实际消费补读AnnotationCompositor634–645：字号线宽*6且限12...72，字重0 regular、2 bold、其余semibold；保留现有绘制/Retina坐标与撤销合并行为。

### 本文件结论与实机字段

11声明源码证据齐，diff=0，新确定缺陷0。字体拖动手势、撤销合并、Esc/点空白/换工具的真实交互仍沿原TODO；本次没有改变样式、关闭策略或窗口生命周期。本文件和本节停写。

## Watermark：12个原stored声明（配置值/偏好键/成图出口稳定包）

### 实际版本、身份与初值

原文件：`Features/Capture/Annotation/Watermark.swift`。实际读取版`85571a9b6c7a52d7cd4bc7034c762d6234596bc3`，工作区diff=0。完整读取当前文件1–161行；原current/偏好属性/applied/stamp执行体证据继续复用，补Configuration六值与六个键的真实初始化、保存、预览和成图持有边。

共同原字段：`module=Capture`、`feature_id=CAPTURE`、`doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；以下均为原扫描器实际stored键，`has_body=0`、`property_kind=stored`、`accessors=""`、`lines=0`，原`review_status=NOT_REVIEWED`、`reviewed_revision=""`。本节结论供Plato导入`REVIEWED_OK`，不替代原量测TODO。

| owner | kind | name | 原完整signature | 原line | 初始化、直接消费者及释放范围 |
| --- | --- | --- | --- | ---: | --- |
| `Configuration` | var | `enabled` | `public var enabled` | 16 | 初值false；Configuration.current24从Watermark.isEnabled注入；save30及CaptureSettingsDraft.save91回写，applied90判断，关闭则返回原输入图。 |
| `Configuration` | var | `text` | `public var text` | 17 | 初值Kitnest；current24/Configuration.save31及SettingsDraft.save92读写；applied90–92用trim判空但实际绘制保留原text字符串，126–128 stamp消费。 |
| `Configuration` | var | `opacity` | `public var opacity` | 18 | 初值Double0.16；current25/保存32与93读写，applied113限0...0.6后决定深浅两层文字alpha；设置滑杆0...0.5消费同一值。 |
| `Configuration` | var | `angle` | `public var angle` | 19 | 初值Double-20.0；current25/保存33与94读写；设置Slider297给-60...60，applied136/153换算弧度旋转。只存角度值。 |
| `Configuration` | var | `tile` | `public var tile` | 20 | 初值true；current26/保存34与95读写，applied131按值选择平铺双循环或149–155的单行右下绘制；设置Toggle278消费。 |
| `Configuration` | var | `scale` | `public var scale` | 21 | 初值Double0.028；current26/保存35与96读写；设置Slider307范围0.012...0.06；applied110以原图像素宽乘比例并至少10px。 |
| `Watermark` | let | `keyEnabled` | `static let keyEnabled` | 39 | 初值capture.watermark.enabled；isEnabled46–49以Bool默认false读写Preferences，无图片持有。 |
| `Watermark` | let | `keyText` | `static let keyText` | 40 | 初值capture.watermark.text；text51–54以String默认Kitnest读写Preferences。 |
| `Watermark` | let | `keyOpacity` | `static let keyOpacity` | 41 | 初值capture.watermark.opacity；opacity56–59以Double默认0.16读写Preferences。 |
| `Watermark` | let | `keyAngle` | `static let keyAngle` | 42 | 初值capture.watermark.angle；angle62–65通过Double返回类型约束Preferences.value<T>读取并写newValue Double。该直接Double getter保留，不按其他模块CGFloat重载问题套用修改。 |
| `Watermark` | let | `keyTile` | `static let keyTile` | 43 | 初值capture.watermark.tile；tile68–71以Bool默认true读写Preferences。 |
| `Watermark` | let | `keyScale` | `static let keyScale` | 44 | 初值capture.watermark.scale；scale74–77以Double默认0.028读写Preferences。 |

### 完整配置/绘制消费者与生命周期

- `Configuration.static var current: Configuration`23–27、`func save()`29–36，以及六个Watermark偏好属性46–77完整读取；Preferences实际原文件为Core/Runtime/Preferences.swift，`public func value<T>(_ key: String, default fallback: T) -> T`16–19与`public func set(_ key: String, _ value: Any?)`20只做UserDefaults读取/写入。
- `Watermark.public static func applied(to image: CGImage) -> CGImage`85–87转发.current；`public static func applied(to image: CGImage, configuration: Configuration) -> CGImage`89–160和嵌套`func stamp(at p: CGPoint)`126–129完整读取。未启用/空白/无有效尺寸或建context失败返回原图；成功在原尺寸CGContext画输入并叠字，保存/恢复NSGraphicsContext及CG状态，最后返回ctx.makeImage()或原图。Configuration与六个键均不持CGImage，绘制context只在同步调用中存活；有无新成图由实际执行分支决定。
- 主编辑链是`AnnotationCanvasView.func composite() -> CGImage?`1497–1510：先合成标注，再按原半径/像素比例圆角，最后Watermark.applied；`@objc private func copyTapped()`1941–1944、`@objc private func saveTapped()`1946–1949在UI动作同步成图。完整controller.open(image:tool:)中onCopy2157–2160转ScreenshotManager.copyToPasteboard；onSave2161–2169编码PNG/savePNG/registerCaptured，现有截图/剪贴板执行体沿原包复用。无水印静态像素缓存。
- 设置链补读`CaptureAppearanceDraft.Values.static var current: Values`19–29、`init()`38–42、`func save() -> String?`44–68、`func discard()`70–74、`func restoreDefaults()`76–80：values持Configuration副本，保存才落偏好，取消恢复saved，恢复默认用Values()；实际独立水印设置页经`CaptureSettingsDraft.func save() -> String?`58–103的watermark分支88–96仅写变化值，98同步失败返回错误，99–102更新saved。UI角度/透明度/平铺/字号滑杆278–310消费同一draft值；这些消费边未计作本包其他文件stored完成数。
- `CaptureWatermarkPreview.var body: some View`50–73、`private static func render(_ configuration: Watermark.Configuration) -> NSImage?`76–82、`private static func downscaled(_ image: CGImage, maxWidth: Int) -> CGImage?`84–94已完整读取：task(id:configuration)先睡100ms，取消后70退出，随后同步render并替换@Stored rendered；render先把示意图宽限制640，再用同一applied，返回NSImage。同步render内部无可中断点，取消在绘制前判断；render返回后同一UI任务完成赋值，旧rendered由覆盖/状态生命周期退出解除本槽引用。静态示意底图沿其既有所有权保留，未把配置副本等同图片副本。

### 本文件结论与实机字段

12声明完整，源码diff=0，新确定缺陷0。实际旋转/透明度效果、连续拖动预览耗时与取消后画面行为仍为原交互/量测TODO；保留原导出水印语义、原像素尺寸与显示坐标，不依据本节推断现场内存。本文件和本节停写。

### 本批稳定交接与后续目录

本批新增真实原stored键4+11+12=27，业务源码实际diff=0，新确定缺陷0。三节仅追加此原MD，shared CSV/台账/索引/模块文档/Git由Plato唯一整合；当前无send_input接口，准确路径与行段由主协调转交。此27键/三文件证据现停写。下一批仍在Capture/Annotation，原表尚列AnnotationCompositor、AnnotationEditorWindow、AnnotationSelfTest、AnnotationToolbarView、BeautifyPanel的NOT_REVIEWED stored；本批仅引用其中必要消费者。按原连续文件/原MD证据再扣除后接续Capture→Recording→仅Storage相关Monitor。

## AnnotationCompositor：11个原stored声明（标注值/绘制与历史消费稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationCompositor.swift`读取版`317a15f8d29cd45f280ed888b4d25c80ae9dd2f8`，当前源码diff=0；原CSV版`a9b1baa1deec94b35217060b58c902461a7e3f15`。仅补Annotation103–151的11个stored，既有wrappedTextCache164–169为stored_closure且原已审`cfa1de4b`，不重计。共同字段module=Capture、file=Features/Capture/Annotation/AnnotationCompositor.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；下列has_body=0、property_kind=stored、accessors为空、原状态NOT_REVIEWED/原reviewed_revision为空。

| owner | kind | name | 原完整signature | 原line | 初值与必要消费者 |
| --- | --- | --- | --- | ---: | --- |
| `Annotation` | let | `id` | `public let id: UUID` | 104 | 无字段默认值；init128默认UUID()或显式id，139保存。画布按id选中/修改/删除与撤销，历史decode重新创建UUID，未把历史JSON当旧对象身份。 |
| `Annotation` | var | `tool` | `public var tool: AnnotationTool` | 105 | 无字段默认值；init129必传并140保存；draw266 switch决定唯一绘制分支，画布isValid/命中/工具操作消费同一枚举。 |
| `Annotation` | var | `points` | `public var points: [CGPoint]` | 107 | 无字段默认值；init130必传并141保存；保存原图左上原点像素点，拖动、描画、命中及snapshot扁平化消费。数组仅存CGPoint，无CGImage。 |
| `Annotation` | var | `text` | `public var text: String?` | 108 | init默认nil并142保存；文字/备注/计数器分支消费String，字体弹层和输入框只改当前标注；历史JSON保存此值。 |
| `Annotation` | var | `colorHex` | `public var colorHex: String` | 109 | init实际默认#FF3B30并143保存；draw265转NSColor，所有相应绘制分支使用，画布/工具条色板修改；值不持截图。 |
| `Annotation` | var | `lineWidth` | `public var lineWidth: CGFloat` | 110 | init默认CGFloat3并144保存；路径线宽、荧光笔4倍宽、笔刷直径、文字字号与命中容差各有原语义；保存JSON时转Double。 |
| `Annotation` | var | `shapeStyle` | `public var shapeStyle: AnnotationShapeStyle` | 112 | init默认.stroke并145保存；矩形/椭圆draw270/275与画布命中418/421分填充/描边，工具条改选中形状时沿原撤销链。 |
| `Annotation` | var | `blockSize` | `public var blockSize: CGFloat` | 114 | init默认CGFloat10并146保存，画布实际创建会显式传mosaicBlock；draw305的像素化provider和blurRadius549默认强度消费，历史保存此值。 |
| `Annotation` | var | `weight` | `public var weight: Int` | 116 | init默认Int1并147保存；文字324经fontWeight映射0/1/2到regular/semibold/bold，字体控件和历史恢复消费。 |
| `Annotation` | var | `wrapWidth` | `public var wrapWidth: CGFloat` | 120 | init默认CGFloat0并148保存；文字329及textBounds共用displayText软换行，0走原单行语义，历史快照保存数值而非绘制结果。 |
| `Annotation` | var | `aux` | `public var aux: CGFloat` | 126 | init默认CGFloat0并149保存；spotlight483取默认0.55或夹持自定值，magnifier511默认2或大于1值，blurRadius549取正aux或blockSize语义。当前非零生产者仅示例预置/既有自检；常规鼠标和字体路径未设置非零aux。 |

### 完整执行体复用及新增边

- 实际初始化完整签名：`public init(id: UUID = UUID(), tool: AnnotationTool, points: [CGPoint], text: String? = nil, colorHex: String = "#FF3B30", lineWidth: CGFloat = 3, blockSize: CGFloat = 10, weight: Int = 1, wrapWidth: CGFloat = 0, aux: CGFloat = 0, shapeStyle: AnnotationShapeStyle = .stroke)`128–150，逐字段保存；原表对该初始化签名中的字符串显示为空，保留原键不手改。本包不把初始化体另算新增审阅。
- 已有完整执行体composite174–218、draw245–260/262–331、drawCounter459–477、drawSpotlight480–503、drawMagnifier506–545/blurRadius548–550及textBounds/displayText/wrapText原证据复用；本轮只读与11字段有关的相邻段。composite局部mosaicCache/blurCache与provider仅在单次同步导出内存活；makeImage返回值交上层，Annotation自身没有图像、任务或窗口字段。无标注直接返回base。
- drawMagnifier518的cropped只在本次同步绘制范围保留并530画入当前context，没有存进Annotation或静态缓存；此前SDK裁剪持原图语义沿原Capture包，未重复成图改动。该局部裁剪与长期动作条/钉图槽职责不同。
- `AnnotationStateSnapshot.static func encode(_ annotations: [Annotation]) -> String`52–64、`static func decode(_ json: String) -> [Annotation]?`66–84已补完整读取；消费者实际文件Features/Capture/History/CaptureHistoryStore.swift版`7ae562053943a2744860aa7b343aaafd252da70a`。JSON保存tool/points/text/colorHex/lineWidth/blockSize/weight/wrapWidth/shapeStyle，decode创建新id、aux沿默认0。当前Capture定向读到的非零aux创建仅AnnotationEditorWindow示例1532/1536及AnnotationSelfTest113/120，未将示例参数落盘差异报成正常用户缺陷。
- 生产入口/生命周期复用AnnotationEditorWindow实际版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`：鼠标/文字提交构造Annotation→annotations/ops/redoOps；字体与形状修改保留id；restore141–146追加历史值，退出2185–2196按源路径保存JSON后清window/sourcePath。值数组在清除/撤销淘汰/画布最后引用结束时退出。全部绘制/交互在原UI路径同步执行，11字段无异步发布/取消状态，图像任务仍由既有调用者负责。

### 稳定结论

11个原stored键供Plato导入REVIEWED_OK，业务源码diff=0，新确定缺陷0。实际工具绘制/命中、Retina导出与关闭行为仍沿原实机TODO。此节及AnnotationCompositor.swift停写；下一完整文件为AnnotationEditorWindow，已读字体/抹除/撤销/控制器消费者复用4818–4936节，后续只补其余字段边。当前运行时无send_input接口，主协调据本原MD稳定节转Plato。

## AnnotationEditorWindow：63个原stored声明（画布/手势/宿主/退出稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift`读取版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`、工作区diff=0；当前原CSV读取版`a9b1baa1deec94b35217060b58c902461a7e3f15`。前包完整applyRemoval/字体/撤销/成图/controller.open及close复用；本次连续补151–891、959–1029、1214–1380、1549–1928的字段消费者，未重复其已闭合体。原观察属性image/tool/lineWidth/brushWidth/leadingInset/cornerRadius不纳入63个has_body=0的stored键。

共同原字段：module=Capture、file=Features/Capture/Annotation/AnnotationEditorWindow.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；下列原has_body=0/property_kind=stored/accessors为空/lines=0、review_status=NOT_REVIEWED、reviewed_revision为空。63项声明初始化及必要消费者已齐；另列1个原执行体新确定问题，不把声明包装成函数。

| owner | kind | name | 原完整signature | 原line | 真实初值/消费/覆盖与退出 |
| --- | --- | --- | --- | ---: | --- |
| `AnnotationCanvasView` | var | `annotations` | `private(set) var annotations: [Annotation]` | 20 | 初值[]；鼠标完成734–736/文字提交1356、1370/restore143追加，改选中1014/1148替换，绘制295/导出1498读取；clear1487清空，随画布释放；元素无像素字段。 |
| `AnnotationCanvasView` | var | `color` | `var color: NSColor` | 35 | 初值.systemRed；toolbarDidChangeColor1860覆盖，构造标注/输入框1250取色；选中回调同步工具条，保存原NSColor语义。 |
| `AnnotationCanvasView` | var | `shapeStyle` | `var shapeStyle: AnnotationShapeStyle` | 37 | 初值.stroke；buildToolbar1823与已选形状变更1002更新；鼠标形状创建649/709传入Annotation，原撤销与命中语义保留。 |
| `AnnotationCanvasView` | var | `mosaicBlock` | `var mosaicBlock: CGFloat` | 40 | 初值CGFloat16；初始化1765从toolbarModel覆盖、toolbarDidChangeBlock1888更新；构造笔刷638/703及blurRadius/像素化缓存消费；只存强度值。 |
| `AnnotationCanvasView` | var | `textSize` | `var textSize: CGFloat` | 42 | 初值CGFloat1；初始化1764、切工具1921、工具条1877更新；beginTextEditing1217和finishTextEditing1354/1367作为字号刻度消费。 |
| `AnnotationCanvasView` | var | `onChange` | `var onChange: (() -> Void)?` | 44 | 初值nil；init1739赋[weak self]→refreshActions；restore/编辑/撤销/清除等调用，反向弱窗口引用，无图像捕获。 |
| `AnnotationCanvasView` | var | `onKey` | `var onKey: ((NSEvent) -> Bool)?` | 46 | 初值nil；init1740赋弱窗口闭包→handleKey，画布keyDown877在选中删除/Esc后调用；不保留窗口。 |
| `AnnotationCanvasView` | var | `onSizeDelta` | `var onSizeDelta: ((CGFloat) -> Void)?` | 48 | 初值nil；init1741赋弱窗口闭包→adjustSize；scrollWheel1549–1556只在原纵向阈值通过后触发，横向事件交super；保留触控板路径。 |
| `AnnotationCanvasView` | var | `ops` | `private var ops: [EditOp]` | 59 | 初值[]；record1389追加/合并，trimOps1426按原40项/8图快照淘汰；undo1442移出到redoOps，clear1488清；imageSnapshot持old/new供真实撤销。 |
| `AnnotationCanvasView` | var | `redoOps` | `private var redoOps: [EditOp]` | 61 | 初值[]；undo1446追加，redo1453移出，record1398/1412和clear1489清；仅imageSnapshot项持图，画布退场解除数组根。 |
| `AnnotationCanvasView` | let | `maxUndoDepth` | `private static let maxUndoDepth` | 65 | 初值Int40；trimOps1427–1428删除最旧超额ops；常量。 |
| `AnnotationCanvasView` | let | `maxImageSnapshots` | `private static let maxImageSnapshots` | 66 | 初值Int8；trimOps1430–1437统计ops内imageSnapshot再删最旧超额；不按引用数估算像素份数。 |
| `AnnotationCanvasView` | var | `coalesceToken` | `private var coalesceToken` | 71 | 初值0；新手势/切工具/选择breakCoalescing1418增代，undo/redo再增代；record1394比较合并会话。 |
| `AnnotationCanvasView` | var | `lastModifyToken` | `private var lastModifyToken` | 72 | 初值-1；record1405设当前代，其余操作1409/break1419–1420/undo/redo归-1，避免跨动作合并。 |
| `AnnotationCanvasView` | var | `lastModifyTime` | `private var lastModifyTime: CFTimeInterval` | 73 | 初值CFTimeInterval0；record1390读CACurrentMediaTime，1397/1406更新；与coalesceWindow控制原连续改写合并。 |
| `AnnotationCanvasView` | let | `coalesceWindow` | `private static let coalesceWindow: CFTimeInterval` | 74 | 初值1.5秒；record1395与上次modify时间差比较，值本身无调度任务。 |
| `AnnotationCanvasView` | var | `cursorPoint` | `private var cursorPoint: CGPoint?` | 76 | 初值nil；updateCursor834覆盖、mouseExited825/换工具更新nil；draw314与cursorRingRect846消费，旧新矩形脏区合并。 |
| `AnnotationCanvasView` | var | `trackingAreaRef` | `private var trackingAreaRef: NSTrackingArea?` | 77 | 初值nil；updateTrackingAreas786–795先remove旧area再创建/保存活动窗口mouse跟踪；由视图管理，非后台任务。 |
| `AnnotationCanvasView` | var | `mosaicPixelCache` | `private var mosaicPixelCache: [Int: CGImage]` | 79 | 初值[:]；draw254–267按底图身份先清再按Int(block)命中/生成；底图替换和undo会清槽，draw的共同底图切换清；画布释放解除字典持图。 |
| `AnnotationCanvasView` | var | `blurImageCache` | `private var blurImageCache: [Int: CGImage]` | 85 | 初值[:]；draw269–282按Int(radius)持整幅处理结果，超过4档按blurCacheOrder移除最旧；底图身份变化256清，画布释放解除。 |
| `AnnotationCanvasView` | var | `blurCacheOrder` | `private var blurCacheOrder: [Int]` | 86 | 初值[]；draw276–280移旧key/追加/逐首淘汰，底图变化257清；数组只存Int。 |
| `AnnotationCanvasView` | let | `blurCacheLimit` | `private static let blurCacheLimit` | 87 | 初值4；draw278限制blurCacheOrder数量；维持既有缓存策略。 |
| `AnnotationCanvasView` | var | `mosaicCacheBase` | `private var mosaicCacheBase: CGImage?` | 88 | 初值nil；draw254比较image身份、259覆盖，applyRemoval949/undo1480设nil；引用同一底图，不另复制像素。 |
| `AnnotationCanvasView` | var | `textLineCache` | `private var textLineCache: [CGRect]?` | 90 | 初值nil；textLines751–757命中或存MosaicTextOnly返回CGRect数组，draw258在底图变化时归nil；只存几何。 |
| `AnnotationCanvasView` | var | `removalStroke` | `private var removalStroke: [CGPoint]?` | 92 | 初值nil；mouseDown573建[ip]，mouseDragged603追加，draw326画预览；mouseUp669 defer归nil，后台applyRemoval另捕获本轮stroke。 |
| `AnnotationCanvasView` | var | `removalInProgress` | `private var removalInProgress` | 93 | 初值false；applyRemoval893拒同画布重入，933置true；后台完成回main939置false，再核底图身份后提交/失败；无新增取消句柄。 |
| `AnnotationCanvasView` | var | `isErasing` | `private var isErasing` | 95 | 初值false；mouseDown533置true、mouseDragged596判断、mouseUp665置false；只控制原滑动删标注手势。 |
| `AnnotationCanvasView` | var | `draft` | `private var draft: Annotation?` | 96 | 初值nil；mouseDragged634–650创建/追加原标注值，draw297显示，mouseUp700读取并695 defer归nil；不含CGImage。 |
| `AnnotationCanvasView` | var | `dragStart` | `private var dragStart: CGPoint?` | 97 | 初值nil；mouseDown488/497/563/578设置像素点；mouseDragged读、形状/文字/普通mouseUp各defer清；只存CGPoint。 |
| `AnnotationCanvasView` | var | `selectedShapeID` | `private(set) var selectedShapeID: UUID?` | 98 | 初值nil；selectShape997赋id，换工具/空白/删除清，selectedShape990按当前annotations查；不持Annotation额外对象。 |
| `AnnotationCanvasView` | var | `onShapeSelectionChange` | `var onShapeSelectionChange: ((Annotation?) -> Void)?` | 99 | 初值nil；init1750–1758赋弱窗口回调，同步模型tool/style/width/color；selectShape998、拖完660与修改1026触发。 |
| `AnnotationCanvasView` | var | `shapeDragOld` | `private var shapeDragOld: Annotation?` | 100 | 初值nil；mouseDown486/495保存Annotation值，mouseDragged583按旧点计算，mouseUp659写撤销、657 defer清。 |
| `AnnotationCanvasView` | var | `shapeEndpoint` | `private var shapeEndpoint: Int?` | 101 | 初值nil；直线端点487赋索引、整体拖动496归nil；mouseDragged586选择端点或整体，mouseUp657清。 |
| `AnnotationCanvasView` | var | `remarkAnchor` | `private var remarkAnchor: CGPoint?` | 103 | 初值nil；备注首击525赋点，次击521归nil/转remarkStart；换工具30/非备注鼠标479清；draw304画提示。 |
| `AnnotationCanvasView` | var | `remarkStart` | `private var remarkStart: CGPoint?` | 105 | 初值nil；备注次击522赋起点，finishTextEditing1347取消/空白清，1351成功提交前清；仅CGPoint。 |
| `AnnotationCanvasView` | var | `counterSeq` | `private var counterSeq` | 107 | 初值0；mouseDown505取既有递增数和当前计数标注数量的较大值，508转文本；按原设计撤销不减此计数。 |
| `AnnotationCanvasView` | var | `textEditor` | `private var textEditor: NSTextField?` | 1033 | 初值nil；beginTextEditing1265保存NSTextField并设target/delegate/action，控制器UI事件消费；finishTextEditing1341先清槽后移除容器，避免失焦重入；关联发现TEXT-WRAP-UNITS。 |
| `AnnotationCanvasView` | var | `textEditorBox` | `private var textEditorBox: NSView?` | 1034 | 初值nil；beginTextEditing1264保存已加入画布的NSView，updateEditorBoxSize1283/1321布局，finish1344移树/1345归nil；关联TEXT-WRAP-UNITS。 |
| `AnnotationCanvasView` | var | `textEditorBorder` | `private var textEditorBorder: CAShapeLayer?` | 1035 | 初值nil；begin1241保存CAShapeLayer，update1327按box.bounds更新path，finish1343清；边框不持底图。 |
| `AnnotationCanvasView` | var | `textAnchor` | `private var textAnchor: CGPoint?` | 1036 | 初值nil；begin1266存imagePoint(视图点)所得原图像素锚点；update1292及finish1340/1364读取，finish1342清；此像素→点宽消费者存在TEXT-WRAP-UNITS。 |
| `AnnotationCanvasView` | var | `selectedTextID` | `private(set) var selectedTextID: UUID?` | 1038 | 初值nil；selectText1117赋id/清，selectedText1062按annotations查，删除/换工具/Esc退出；不持图。 |
| `AnnotationCanvasView` | var | `onTextSelectionChange` | `var onTextSelectionChange: ((Annotation?) -> Void)?` | 1040 | 初值nil；init1743–1749赋弱窗口回调，更新textSelectionActive/textSize/color；选择/文字变化/拖完/撤销消费。 |
| `AnnotationCanvasView` | var | `textDragOld` | `private var textDragOld: Annotation?` | 1042 | 初值nil；mouseDown546/560保存原Annotation，拖动625按id修改，mouseUp687–691写单独撤销，679 defer清。 |
| `AnnotationCanvasView` | var | `textDragAnchor` | `private var textDragAnchor: CGPoint?` | 1043 | 初值nil；mouseDown561抓文字首点，mouseDragged620–627加位移，mouseUp679清；无图像。 |
| `AnnotationCanvasView` | var | `textDragMoved` | `private var textDragMoved` | 1044 | 初值false；鼠标按下562复位，拖动624置true，mouseUp687判断是否入栈并679归false。 |
| `AnnotationCanvasView` | var | `activeHandle` | `private var activeHandle: TextHandle?` | 1046 | 初值nil；mouseDown542抓文字控制点，mouseDragged608决定字号缩放，mouseUp683通知当前样式后680归nil。 |
| `AnnotationCanvasView` | var | `handleDragStart` | `private var handleDragStart: CGPoint?` | 1047 | 初值nil；mouseDown543保存视图点，mouseDragged608–613算中心距离比例，mouseUp680清。 |
| `AnnotationCanvasView` | var | `handleStartScale` | `private var handleStartScale: CGFloat` | 1048 | 初值CGFloat1；mouseDown544改为选中文字lineWidth，mouseDragged613计算新刻度1...12；每次手势覆盖。 |
| `AnnotationCanvasView` | var | `handleStartCenter` | `private var handleStartCenter: CGPoint?` | 1050 | 初值nil；mouseDown545保存视图选框中心，mouseDragged610读取，mouseUp680清。 |
| `AnnotationCanvasView` | var | `fontPopover` | `private var fontPopover: NSPopover?` | 1052 | 初值nil；showFontPopover1183复用/1184保存，make设置applicationDefined；close1202只隐藏，画布/hosting根退出才解除存储；前包字体链复用。 |
| `AnnotationCanvasView` | let | `fontModel` | `private let fontModel` | 1053 | 初值TextFontModel()；show1171–1181覆盖当前样式和5弱回调，make1197交hosting观察，同一对象随画布/弹层持有，未持源图。 |
| `ToolRailHost` | let | `railLeft` | `static let railLeft: CGFloat` | 1617 | 初值CGFloat16；placeRail1645定位x，window.init1738算画布leadingInset，固定点值。 |
| `ToolRailHost` | let | `host` | `private let host: NSView` | 1619 | 无默认；init1623–1627注入NSHostingView并addSubview；placeRail赋frame、hitTest划胶囊命中；随宿主视图树退出。 |
| `ToolRailHost` | var | `bottomInset` | `var bottomInset: CGFloat` | 1621 | 初值CGFloat0；window.init1778改为toolbarHeight84，placeRail1642/1644排除底部区域，仅布局值。 |
| `ToolRailHost` | let | `bubbleRoom` | `static let bubbleRoom: CGFloat` | 1650 | 初值CGFloat190；placeRail1646给气泡留宽，hitTest1661只让胶囊宽命中，其他区域穿透原画布。 |
| `AnnotationEditorWindow` | let | `canvas` | `let canvas: AnnotationCanvasView` | 1701 | 无默认；init1721建AnnotationCanvasView(image:)，内容树1773同时持有；copy/save/composite/各工具/控制器窗口退出消费，实际图像根在画布及缓存/撤销。 |
| `AnnotationEditorWindow` | let | `toolbarModel` | `let toolbarModel` | 1703 | 初值EditorToolbarModel()；init1761按图宽赋默认、buildToolRail1801/buildToolbar1817观察同对象；选中回调/refreshActions同步，模型只存样式与交互状态。 |
| `AnnotationEditorWindow` | var | `onCopy` | `var onCopy: ((CGImage) -> Void)?` | 1705 | 初值nil；controller.open2157赋不捕获editor的闭包→ScreenshotManager.copyToPasteboard，copyTapped1943传刚composite结果；闭包不存上一图像。 |
| `AnnotationEditorWindow` | var | `onSave` | `var onSave: ((CGImage) -> Void)?` | 1706 | 初值nil；controller.open2161赋独立闭包→编码/savePNG/registerCaptured，saveTapped1948传成图；无反向编辑窗持有。 |
| `AnnotationEditorWindow` | let | `toolbarHeight` | `private static let toolbarHeight: CGFloat` | 1709 | 初值CGFloat84；构造窗口/画布/rail.bottomInset/底部hosting frame共用，原minCanvasHeight计算保留。 |
| `AnnotationEditorController` | let | `shared` | `public static let shared` | 1999 | 初值AnnotationEditorController()；private init2005，进程期单例；ScreenshotManager/CaptureActionChain/历史窗调用open入口。 |
| `AnnotationEditorController` | var | `window` | `private var window: AnnotationEditorWindow?` | 2001 | 初值nil；open(image:)2148关旧窗、2149清，2170保存新editor；windowWillClose2186身份匹配后2194清；isReleasedWhenClosed=false仍由该根/其他回调持有决定寿命。 |
| `AnnotationEditorController` | var | `sourcePath` | `private var sourcePath: String?` | 2003 | 初值nil；open(url:annotationState:)2027记录URL.path，open(image:)2150清，windowWillClose2189保存标注JSON后2193清；路径String不存源像素。 |

### 完整调用与线程/图像所有权

- 实际入口复用CaptureActionChain.run的annotate分支、ScreenshotManager.apply/annotate/annotateLatest及CaptureHistoryView.annotate，当前定向边分别在CaptureActionChain138、ScreenshotManager1126/1562/1568、CaptureHistoryView69。上游原完整执行体继续用既有包；本节不改入口。Controller.open(url:annotationState:)2021–2032解码后open(image:tool:)2145–2183，window.init1714–1793同步建画布、工具模型、弱回调和两个hosting树。必要消费者AnnotationToolbarView实际版`43c907216dc2223ea7a5081d1c70c79bf3a98e32`，本次仅补完整EditorToolbarModel20–117与ToolRailMetrics124–149，工具条其他声明另批。
- 原UI主线程：mouseDown468–579、mouseDragged581–652、mouseUp654–743、keyDown855–879、scrollWheel1549–1556；鼠标/触控板事件同步改手势槽，mouseUp按各分支defer结束，滚轮横向仍走super。新手势/选中/切工具打断撤销合并，旧手势值是Annotation/CGPoint而非CGImage。
- 缓存消费完整draw191–404：底图身份变化254–260共同清mosaicPixelCache/blurImageCache/order/textLineCache并保存同一个image身份；模糊4档逐首淘汰，马赛克按block key持处理图。image didSet/抹除/撤销与前包一致；最后根包括canvas.image、mosaicCacheBase、缓存字典及ops/redoOps的imageSnapshot，多个根可能指同一CGImage。导出composite局部缓存与编辑画布持久字典职责不同，未由键数推算footprint或现场约2GB。
- 唯一后台图像工作仍是applyRemoval892–957：后台捕获base/mask，main完成经弱self和图像身份确认后才写当前画布；前包4835–4862完整证据复用。close并不取消其纯同步计算，输入闭包保持到返回后解除；没有把此既有行为凭静态读当作泄漏。
- 字体show/close及弱回调复用4864–4897，输入框beginTextEditing1214–1269/finishTextEditing1337–1379、NSTextFieldDelegate1585–1606本次补齐。结束先归nil textEditor/anchor/border并移除box，再决定提交、备注或取消；自检runAnnotateTextProbe的两段延迟是现有probe入口，本次只标已有动态消费者，未运行。
- ToolRailHost完整init1623–1627、resizeSubviews1631–1634/placeRail1641–1647/hitTest1652–1664及EditorContainerView.hitTest1675–1682按原标题栏和胶囊范围透传；不改浮动工具栏、连续曲面、玻璃或焦点策略。toolbarDidSelect/Change/adjustSize/refreshActions/refocusCanvas/selectTool1849–1927完整补读，所有hosting回调弱持窗口；copy/save延续前包。

### 新确定问题：TEXT-WRAP-UNITS（仅交定位，待唯一作者指派）

完整原执行体身份：`module=Capture`、`file=Features/Capture/Annotation/AnnotationEditorWindow.swift`、`owner=AnnotationCanvasView`、`kind=func`、`name=updateEditorBoxSize`、`signature=private func updateEditorBoxSize()`、`line=1282`、`lines=47`、`has_body=1`、`property_kind/accessors为空`、`feature_id=CAPTURE`、`doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。原表REVIEWED_OK/阅读字段70030300，当前实际读取版为本节开头0f00f957…；新建议状态NEEDS_FIX。

完整已读必要链：`private func imagePoint(_ viewPoint: NSPoint) -> CGPoint`183–187把视图点除imageScale变像素→`private func beginTextEditing(at viewPoint: CGPoint)`1214–1269将其保存textAnchor→`func controlTextDidChange(_ obj: Notification)`1590–1593调用`private func updateEditorBoxSize()`1282–1328→1292用textWrapWidth像素宽除imageScale→maxW1293/测字1301–1304/field.frame1325–1326决定输入框点宽。提交链为`func finishTextEditing(commit: Bool)`1337–1379→`private func textWrapWidth(for anchor: CGPoint) -> CGFloat`1273–1277保存Annotation.wrapWidth像素宽→AnnotationCompositor.draw按displayText断行，画布251–252乘imageScale映到视图。

imageScale178–181明确定义为fitRect.width/image.width（视图点/图像像素）；所以图像宽转换到输入框点宽应乘比例，当前1292除比例方向相反。底图缩小显示且此表达式参与有效宽度时，输入框允许的换行宽度比实际成图更宽，正文在提交后更早断行。fallback fitRect.width本已是点，同样不应再除。此结论由单位与实际两个消费公式得出，未借助模拟或新现场采集。

可直接分配的唯一业务文件就是本节AnnotationEditorWindow.swift；最小建议只改既有1292一行，保留min/max宽度、字体最小显示值、提交与取消流程：

```diff
-        let wrapPts = (textAnchor.map { textWrapWidth(for: $0) } ?? (fitRect.width * 0.82)) / max(imageScale, 0.01)
+        let wrapPts = textAnchor.map { textWrapWidth(for: $0) * imageScale } ?? (fitRect.width * 0.82)
```

受影响stored消费字段为textAnchor/textEditor/textEditorBox/textEditorBorder；声明及清槽代码自身保留。源码尚按本轮只读归属保持diff=0，等待主协调单文件开发授权；不修改原表状态。真实输入/成图在不同显示比例下的换行与取消交互仍为原实机TODO。

### 本文件稳定结论

63个原stored键证据稳定，另交1个确定函数NEEDS_FIX；未将已审观察属性/既有自检入口计入新增。原MD追加本节后停写，Plato接原表与模块文档；当前运行时无send_input，由主协调转本路径。后续仍是AnnotationToolbarView→BeautifyPanel，AnnotationSelfTest保留existing_test类别；2GB旧资料截止与缺字段沿原3436节，不重采集。

## AnnotationToolbarView：52个原stored声明（工具模型/几何/弱动作稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationToolbarView.swift`读取版`43c907216dc2223ea7a5081d1c70c79bf3a98e32`，工作区diff=0。1–153模型与尺寸定义已在上节作为必要消费者读到，继续连续补154–764到文件末尾；EditorBackdrop.color9–14及hoveredTool161–163属于既有REVIEWED_OK stored_closure，沿原`2cfdd61808c1a7749f3e7dc5f2d72492c659cb57`证据，不计52键。

共同原字段：module=Capture、file=Features/Capture/Annotation/AnnotationToolbarView.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原CSV读取版`a9b1baa1deec94b35217060b58c902461a7e3f15`，以下原NOT_REVIEWED/reviewed_revision空、has_body=0/property_kind=stored/accessors空/lines=0。

| owner | kind | name | 原完整signature | 原line | 初值/注入及直接消费者 |
| --- | --- | --- | --- | ---: | --- |
| `EditorToolbarModel` | var | `toolIndex` | `@Published var toolIndex` | 21 | 初值2（箭头）；activeTool55–58取有效索引；rail高亮/提示消费，window.selectTool1918同路径更新。 |
| `EditorToolbarModel` | var | `color` | `@Published var color: Color` | 22 | 初值Color(.systemRed)；色板494/ColorPicker519和window选中回调覆盖；onColor→画布写色，Color只存样式。 |
| `EditorToolbarModel` | var | `lineWidth` | `@Published var lineWidth: Double` | 24 | 初值Double24；applyImageDefaults43以图宽给5...40，setSize109/选中形状回调1754覆盖；sizeValue及window消费。 |
| `EditorToolbarModel` | var | `textSize` | `@Published var textSize: Double` | 26 | 初值Double1；applyImageDefaults45按图宽给2...12，setSize106及画布文字选中1747更新；输入/标注构造消费。 |
| `EditorToolbarModel` | var | `highlighterWidth` | `@Published var highlighterWidth: Double` | 28 | 初值Double4；setSize107保存荧光工具刻度，sizeValue80/切工具1922消费，实际绘制仍4倍线宽。 |
| `EditorToolbarModel` | var | `brushWidth` | `@Published var brushWidth: Double` | 30 | 初值Double120；applyImageDefaults44给48...200，setSize108保存笔刷刻度；window切工具和改尺寸消费。 |
| `EditorToolbarModel` | var | `mosaicBlock` | `@Published var mosaicBlock: Int` | 32 | 初值Int16；applyImageDefaults46按图宽取16或10；blockPopover637给6/10/16/24，onBlock到画布。 |
| `EditorToolbarModel` | var | `cornerRadius` | `@Published var cornerRadius: Double` | 35 | 初值Double0；corner滑杆419/预设430覆盖、onCorner写画布；单位保持编辑视图点，成图沿imageScale换算。 |
| `EditorToolbarModel` | var | `canUndo` | `@Published var canUndo` | 48 | 初值false；window.refreshActions1900从canvas.canUndo同步，historyCluster659启用撤销/菜单693消费。 |
| `EditorToolbarModel` | var | `canRedo` | `@Published var canRedo` | 49 | 初值false；window.refreshActions1901同步，historyCluster661和菜单693消费。 |
| `EditorToolbarModel` | var | `textSelectionActive` | `@Published var textSelectionActive` | 51 | 初值false；canvas.onTextSelectionChange1745赋当前是否选中文字；size颜色提示561/帮助573消费。 |
| `EditorToolbarModel` | var | `selectedShapeTool` | `@Published var selectedShapeTool: AnnotationTool?` | 52 | 初值nil；画布形状选中回调1752赋annotation?.tool，styleTool60/usesShapeStyle61用于控件显示；纯枚举。 |
| `EditorToolbarModel` | var | `shapeStyle` | `@Published var shapeStyle: AnnotationShapeStyle` | 53 | 初值.stroke；选中回调1753/Picker367更新；onShapeStyle落画布及当前形状，沿原撤销行为。 |
| `ToolRailMetrics` | let | `button` | `static let button: CGFloat` | 126 | 初值CGFloat28；rail按钮dimension266及height147布局共用。 |
| `ToolRailMetrics` | let | `hPadding` | `static let hPadding: CGFloat` | 128 | 初值CGFloat8；width139与railCapsule295共用水平内边距。 |
| `ToolRailMetrics` | let | `vPadding` | `static let vPadding: CGFloat` | 130 | 初值CGFloat7；railCapsule296与height147共用上下边距。 |
| `ToolRailMetrics` | let | `groupGap` | `static let groupGap: CGFloat` | 132 | 初值CGFloat5；分割291及height147共用组间空白。 |
| `ToolRailMetrics` | let | `separatorWidth` | `static let separatorWidth: CGFloat` | 134 | 初值CGFloat18；railCapsule290分割线宽度。 |
| `ToolRailMetrics` | let | `groupBreaks` | `static let groupBreaks: Set<Int>` | 137 | 初值Set<Int>[3,7,9,13]；railCapsule287决定分割处，height146取其数量。 |
| `ToolRailMetrics` | let | `width` | `static let width: CGFloat` | 139 | 初值button+hPadding*2=44；rail根297与ToolRailHost.placeRail1646/hitTest1661、canvas.leadingInset1738共用。 |
| `ToolRailMetrics` | let | `hintHeight` | `static let hintHeight: CGFloat` | 141 | 初值CGFloat44；toolHint233与height147布局。 |
| `ToolRailMetrics` | let | `hintGap` | `static let hintGap: CGFloat` | 142 | 初值CGFloat6；rail根VStack166与height147共用。 |
| `AnnotationToolRailView` | var | `model` | `@ObservedObject var model: EditorToolbarModel` | 156 | 构造注入，无默认；window.buildToolRail1801交既有toolbarModel，ObservedObject观察同对象、提示和选中态读取。 |
| `AnnotationToolRailView` | var | `onTool` | `var onTool: (Int) -> Void` | 157 | 构造注入，无默认；window.buildToolRail1802弱窗口闭包；railCapsule269点击触发统一toolbarDidSelectTool。 |
| `AnnotationToolRailView` | let | `railSpace` | `static let railSpace` | 190 | 初值annot.rail；根coordinateSpace173、按钮GeometryReader275共用命名坐标，不持图片。 |
| `RailButtonFrameKey` | var | `defaultValue` | `static var defaultValue: [Int: CGRect]` | 306 | 初值[:]；SwiftUI PreferenceKey.reduce307–309合并本轮按钮CGRect，overlay174读取，不手动累计历史。 |
| `AnnotationToolbarView` | var | `colorScheme` | `@Environment(\.colorScheme) private var colorScheme` | 320 | 由Environment注入浅/深模式，预设选中背景439使用；随SwiftUI环境更新，不复制图像。 |
| `AnnotationToolbarView` | var | `model` | `@ObservedObject var model: EditorToolbarModel` | 321 | 构造注入window.buildToolbar1817的同一toolbarModel，ObservedObject；所有样式/按钮状态读取。 |
| `AnnotationToolbarView` | var | `onColor` | `var onColor: (Color) -> Void` | 322 | 构造注入1818弱窗口→toolbarDidChangeColor；palette495/ColorPicker520触发，原选中修改沿画布链。 |
| `AnnotationToolbarView` | var | `onSize` | `var onSize: (Double) -> Void` | 323 | 构造注入1819弱窗口→toolbarDidChangeSize；commitSize592在model.setSize后触发。 |
| `AnnotationToolbarView` | var | `onBlock` | `var onBlock: (Int) -> Void` | 324 | 构造注入1820弱窗口→toolbarDidChangeBlock；blockPopover637更新模型后触发。 |
| `AnnotationToolbarView` | var | `onCorner` | `var onCorner: (Double) -> Void` | 325 | 构造注入1821弱窗口→canvas.cornerRadius；滑杆420/预设431触发，保持原点单位。 |
| `AnnotationToolbarView` | var | `onShapeStyle` | `var onShapeStyle: (AnnotationShapeStyle) -> Void` | 326 | 构造注入1822–1826弱窗口→画布样式/当前形状/响应者；Picker367触发。 |
| `AnnotationToolbarView` | var | `onUndo` | `var onUndo: () -> Void` | 327 | 构造注入1827弱窗口→undoTapped/refocusCanvas，historyCluster659按钮消费。 |
| `AnnotationToolbarView` | var | `onRedo` | `var onRedo: () -> Void` | 328 | 构造注入1828弱窗口→redoTapped/refocusCanvas，historyCluster661消费。 |
| `AnnotationToolbarView` | var | `onClear` | `var onClear: () -> Void` | 329 | 构造注入1829弱窗口→clearTapped/refocusCanvas；primaryCluster692菜单触发，沿原禁用规则。 |
| `AnnotationToolbarView` | var | `onLong` | `var onLong: () -> Void` | 330 | 构造注入1830弱窗口→longScreenshotTapped；菜单690触发原清标注确认/切截图工作流。 |
| `AnnotationToolbarView` | var | `onCopy` | `var onCopy: () -> Void` | 331 | 构造注入1831弱窗口→copyTapped；主按钮669触发当前composite。 |
| `AnnotationToolbarView` | var | `onSave` | `var onSave: () -> Void` | 332 | 构造注入1832弱窗口→saveTapped；687图标按钮触发当前composite。 |
| `AnnotationToolbarView` | var | `onClose` | `var onClose: () -> Void` | 333 | 构造注入1833弱窗口→closeTapped；706图标按钮触发正常performClose。 |
| `AnnotationToolbarView` | var | `showPalette` | `@Stored private var showPalette` | 335 | @Stored初值false；颜色按钮459 toggle，色板496归false，popover479按此呈现；视图状态不持截图。 |
| `AnnotationToolbarView` | var | `showBlock` | `@Stored private var showBlock` | 336 | @Stored初值false；马赛克按钮600 toggle，popover624消费；仅Bool。 |
| `AnnotationToolbarView` | var | `showCorner` | `@Stored private var showCorner` | 337 | @Stored初值false；圆角按钮385 toggle，popover402消费；仅Bool。 |
| `AnnotationToolbarView` | let | `palette` | `private static let palette: [String]` | 340 | 初值8个色串#FF3B30/#FF9500/#FFCC00/#34C759/#0A84FF/#AF52DE/#FFFFFF/#1C1C1E，ForEach491/选色消费。 |
| `ToolIconButton` | let | `symbol` | `let symbol: String` | 733 | 构造必传String；body745创建SF Symbol，accessibilityLabel762在help空时使用。 |
| `ToolIconButton` | var | `selected` | `var selected: Bool` | 734 | 默认false，可由rail265注入选中态；body748/752决定前景/背景。 |
| `ToolIconButton` | var | `enabled` | `var enabled: Bool` | 735 | 默认true；撤销/重做按canUndo/canRedo注入，body759禁用，749/753决定禁用与悬停色。 |
| `ToolIconButton` | var | `dimension` | `var dimension: CGFloat` | 736 | 默认CGFloat28，rail266注入ToolRailMetrics.button；body747用于命中框尺寸。 |
| `ToolIconButton` | let | `help` | `let help: String` | 737 | 构造必传String；help761和无障碍标签762消费，rail为空以保留自绘气泡。 |
| `ToolIconButton` | let | `action` | `let action: () -> Void` | 738 | 构造必传闭包；body744 Button直接触发，实际回调由原弱窗口onTool/onUndo/onRedo等注入。 |
| `ToolIconButton` | var | `colorScheme` | `@Environment(\.colorScheme) private var colorScheme` | 740 | Environment注入；body752决定原选中颜色，随主题更新。 |
| `ToolIconButton` | var | `hovering` | `@Stored private var hovering` | 741 | @Stored初值false；onHover760覆盖、body753只有enabled才用悬停色；随视图状态退出，无图像或任务。 |

### 完整消费者与生命周期

- `EditorToolbarModel.func applyImageDefaults(imageWidth: Int)`41–47、`func setSize(_ value: Double)`104–111、`func nudgeSize(by delta: Double)`113–116及activeTool/styleTool/sizeValue/range等55–102完整读到；都是原主线程样式数值/枚举操作。当前模型不持CGImage、Session、后台Task或窗口；window初始化及弱回调注入复用上一63键节。
- `AnnotationToolRailView.var body: some View`165–188、toolHint220–239、usageTip241–259、railCapsule261–301、hoverBubble194–216已读。GeometryReader272–276只发布当前按钮frame，PreferenceKey.reduce307–309以new覆盖相同index；overlay气泡allowsHitTesting(false)，ToolRailHost只在44点胶囊区域接受点击，原悬停spring参数保留。无GeometryReader触发后台图片计算的消费边。
- `AnnotationToolbarView.var body: some View`343–354及styleCluster360–379、cornerControl383–403/cornerPopover405–453、colorChip456–482/palettePopover484–527、sizeControl530–570/commitSize590–593、blockSlot597–628/blockPopover630–652、historyCluster656–663、primaryCluster667–708、isSameColor718–725均连续读到。值变化在原控件回调触发，body本身不编码/合成图像。
- `ToolIconButton.var body: some View`743–763只渲染Symbol与命中/禁用/帮助状态并转发action；保持focusable(false)，窗口层refocusCanvas仍按原条件回到canvas。所有跨窗口动作注入已在AnnotationEditorWindow1813–1846完整读到且弱持窗口，未建立循环像素根。Stored三个弹层Bool和hover Bool只随各视图身份存在；无异步旧图发布/取消职责。

### 稳定结论

52个原stored键供Plato导入REVIEWED_OK，新确定缺陷0，业务源码diff=0。工具选择/悬停气泡/弹层/键盘与触控板真实交互、连续曲面及玻璃呈现沿原实机TODO。本节和该Swift停写；既有TEXT-WRAP-UNITS仍归前节单文件待授权，不扩散工具条逻辑。

## BeautifyPanel：18个原stored声明（换图/预览/导出与关闭稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Annotation/BeautifyPanel.swift`读取版`a1efd49e3ed2489c7d5df2ab28c88bff424887d5`，工作区diff=0；本轮完整连续读取1–316到末尾。原options.didSet与controls.body完整旧证据`eee3a91d125d7ecda415a754ddce778ff9f97b37`复用；新增18个stored初值/持图/消费者。原CSV读取版`a9b1baa1deec94b35217060b58c902461a7e3f15`；共同module=Capture、file=Features/Capture/Annotation/BeautifyPanel.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md，下列原has_body=0/property_kind=stored/accessors空/lines=0、NOT_REVIEWED/reviewed_revision空。

| owner | kind | name | 原完整signature | 原line | 初值、真实消费者与退出 |
| --- | --- | --- | --- | ---: | --- |
| `BeautifyOptions` | var | `background` | `public var background: Background` | 18 | 默认.gradient；controls265 Picker写，renderer55按none/solid/gradient选择清透明/纯色/渐变。 |
| `BeautifyOptions` | var | `colorA` | `public var colorA` | 20 | 初值NSColor(0.98,0.72,0.32,alpha1)；controls276–277更新，renderer59/62取纯色或渐变起点。 |
| `BeautifyOptions` | var | `colorB` | `public var colorB` | 21 | 初值NSColor(0.99,0.45,0.42,alpha1)；controls281–282更新，renderer62取渐变终点。 |
| `BeautifyOptions` | var | `padding` | `public var padding: CGFloat` | 23 | 初值CGFloat32；controls288–289范围0...100，renderer42/44增加背景边距，按既有scale换算。 |
| `BeautifyOptions` | var | `cornerRadius` | `public var cornerRadius: CGFloat` | 25 | 初值CGFloat14；controls290–291范围0...44，renderer73/82/88圆角路径消费。 |
| `BeautifyOptions` | var | `shadow` | `public var shadow: CGFloat` | 27 | 初值CGFloat18；controls292–293范围0...40，renderer43/77–85决定余量/偏移/阴影。 |
| `BeautifyController` | let | `shared` | `public static let shared` | 101 | 初值BeautifyController()；private init105，进程期单例。ScreenshotManager1128与CaptureActionChain141美化入口消费。 |
| `BeautifyController` | var | `window` | `private var window: BeautifyWindow?` | 103 | 初值nil；showOnMain119存在则update，否则125建窗/144保存；windowWillClose151只对同一通知窗归nil，不清他窗。 |
| `BeautifyWindow` | let | `renderQueue` | `private static let renderQueue` | 158 | 初值DispatchQueue(label:com.kitnest.beautify.render,qos:userInitiated)，原串行后台队列；rerender248延迟20ms调度现有work。 |
| `BeautifyWindow` | let | `imageView` | `private let imageView` | 160 | 初值NSImageView(.zero)；buildUI197–204加入预览树并等比缩放；rerender244发布NSImage；换底图188–191未清旧图，关联BEAUTIFY-STALE-OUTPUT。 |
| `BeautifyWindow` | var | `image` | `private var image: CGImage` | 161 | 无默认；init176保存输入CGImage；update189覆盖新图，rerender234捕获本轮输入；窗口或在途闭包保持实际像素根。 |
| `BeautifyWindow` | var | `onCopy` | `var onCopy: ((CGImage) -> Void)?` | 166 | 初值nil；showOnMain127–130赋不捕获win的闭包→ScreenshotManager.copyToPasteboard；copyTapped251仅取rendered触发。 |
| `BeautifyWindow` | var | `onSave` | `var onSave: ((CGImage) -> Void)?` | 167 | 初值nil；showOnMain131–139赋不捕获win的闭包→PNG/savePNG/registerCaptured；saveTapped252仅取rendered。 |
| `BeautifyWindow` | var | `onPin` | `var onPin: ((CGImage) -> Void)?` | 168 | 初值nil；showOnMain140–143赋不捕获win的闭包→PinnedScreenshotManager.show；pinTapped253仅取rendered。 |
| `BeautifyWindow` | var | `rendered` | `private var rendered: CGImage?` | 170 | 初值nil；rerender243只在代次相符成功时覆盖，三动作251–253导出本槽；update换源不归nil，失败不覆盖，关联BEAUTIFY-STALE-OUTPUT。 |
| `BeautifyWindow` | var | `renderWork` | `private var renderWork: DispatchWorkItem?` | 172 | 初值nil；rerender236 cancel旧work、247覆盖新work、248串行延迟；work弱捕获self、强捕获本轮image/options，开始后guard提升self持续到渲染/排入main完成。 |
| `BeautifyWindow` | var | `renderGeneration` | `private var renderGeneration` | 173 | 初值0；rerender232增代/233捕获；后台239经main.sync比较、main242再比，丢弃换图/参数更改前的迟到结果。 |
| `BeautifyControlsView` | var | `options` | `@Binding var options: BeautifyOptions` | 259 | 构造注入Binding，无额外存图；buildUI207–209用弱self getter/setter连窗口options，控件写入触发既有didSet→rerender；宿主退出解除绑定。 |

### 完整线程/取消与像素所有权

- `BeautifyController.public func show(image: CGImage)`108–116按Thread.isMainThread直接调用或弱self派main→`private func showOnMain(image: CGImage)`118–148复用现窗/创建新窗；`public func windowWillClose(_ notification: Notification)`150–152按窗身份清单例槽。现有show窗口/激活语句仅为源码消费者，本轮不执行。原上游函数复用既有完整包，当前文件版本定位为ScreenshotManager `000125b99d3809435d674e6d74e0c6b7831d0d34`、CaptureActionChain `c8d1b6529defe59c62d69c120e724d2db84cb6c2`、PinWindow `0f00f957bfc80946ee0516fb2d7412295f0f78fa`，定向diff均0；这些定位不替换各原包的实际旧阅读版。
- `BeautifyWindow.init(image: CGImage)`175–186、`private func buildUI()`193–229、`func update(image newImage: CGImage)`188–191、`private func rerender()`231–249与三动作251–253完整读取。options在主线程didSet调rerender；捕获的image/options值进入同一静态串行队列，后台main.sync只读现代次，渲染成功回main二次比代次后覆盖rendered/imageView.image。原取消规则是cancel旧DispatchWorkItem加代次淘汰；正在同步render的计算无中途取消点。
- `BeautifyRenderer.public static func render(image: CGImage, options: BeautifyOptions) -> CGImage?`35–95完整读：原宽>=1400取scale2，否则1；保持原padding/圆角/阴影及背景算法，CGContext输出尺寸=原像素加两边margin。返回的CGImage是本次context成图；rendered和ImageProcessor.nsImage包装可指向同一输出像素，未按两引用记两份副本；窗口image继续保留源图。CGSize/NSColor/Binding不是整屏像素副本。
- 换参数/换图下一rerender会取消旧work并增代，旧发布被242拒；关闭只清Controller.window，文件没有close/deinit取消work的实现。排队时weak self已释放则238退出；若后台已guard提升self，窗口连同输入/输出会活到计算及main完成块结束，之后解除本次闭包引用。该有限在途持有按真实路径记录，没有新增取消层或把它归因现场2GB。
- 三个动作读当前rendered并交既有ScreenshotManager/钉图链；后续剪贴板/钉图长期持有与关闭证据沿原32stored包，不重读未变消费者。此处确定问题是换源后的槽内容身份，见下。

### 新确定问题：BEAUTIFY-STALE-OUTPUT（只读定位，待唯一作者指派）

主原键：`module=Capture`、`file=Features/Capture/Annotation/BeautifyPanel.swift`、`owner=BeautifyWindow`、`kind=func`、`name=update`、`signature=func update(image newImage: CGImage)`、`line=188`、`lines=4`、`has_body=1`、property_kind/accessors空、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原状态REVIEWED_OK/原阅读字段70030300，当前实际读取版为本节a1efd49e…，建议NEEDS_FIX。相关原stored为image161/rendered170/imageView160/renderGeneration173；既有完整动作键如下：

| owner | kind/name | 完整原signature | 原line+lines | 原阅读字段 |
| --- | --- | --- | --- | --- |
| BeautifyController | func/showOnMain | `private func showOnMain(image: CGImage)` | 118+31 | 70030300 |
| BeautifyWindow | func/rerender | `private func rerender()` | 231+19 | 70030300 |
| BeautifyWindow | func/copyTapped | `@objc private func copyTapped()` | 251+1 | 70030300 |
| BeautifyWindow | func/saveTapped | `@objc private func saveTapped()` | 252+1 | 70030300 |
| BeautifyWindow | func/pinTapped | `@objc private func pinTapped()` | 253+1 | 70030300 |

真实完整路径：先成功渲染A使rendered/imageView.image持A→showOnMain119复用同窗传新源B→update189只改image、190排rerender→至少等待原20ms及后台render→成功发布前，copyTapped/saveTapped/pinTapped只判断旧rendered非nil，分别发送A到剪贴板/保存/钉图；若B渲染返回nil，240直接退出，旧A可持续被导出。generation淘汰的是旧异步发布，未使已经保存的A失效。此路径无需假设关闭竞态或新增采集。

唯一建议修改文件即BeautifyPanel.swift；最小在现有换图函数清除两个旧输出槽，复用rerender既有取消/代次，不增加任务、标志、额外失败分支或动参数重绘路径：

```diff
     func update(image newImage: CGImage) {
         image = newImage
+        rendered = nil
+        imageView.image = nil
         rerender()
     }
```

这样仅更换输入图时三动作沿现有if let等待当前成图，旧预览同时退场；同源滑杆防抖仍保留原显示流程。此为待授权建议，真实源码diff=0。输入换图后快速动作、B渲染失败及关闭在途渲染的实机行为/footprint仍沿原TODO，本轮不量测。

### 本文件稳定结论

18个原stored声明持有与退出证据完整；新确定函数缺陷1项，源码保持只读。原MD本节停写交Plato，开发范围由主协调再明确；与前节TEXT-WRAP-UNITS是不同单文件问题。AnnotationSelfTest按既有existing_test属性保留，不归入生产截图/2GB原因；后续Capture→Recording→仅Monitor/Storage顺序不变。

## AnnotationSelfTest：10个原stored声明（保留existing_test归类的只读补证）

原文件`apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationSelfTest.swift`实际读取版`8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e`、工作区diff=0；沿用户指定existing_test归类保留。本次只补声明1–64、原run32–56与结果消费者249–310，不重审已完整交过的sample/makeBase/pixels/diff执行体。sample/makeBase/diff旧原审70030300、pixels修复20261126及嵌套pad3387219d证据继续保留；本节不产生执行结果。

共同原字段：module=Capture、file=Features/Capture/Annotation/AnnotationSelfTest.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md，原CSV读取版`a9b1baa1deec94b35217060b58c902461a7e3f15`；下列has_body=0/property_kind=stored/accessors空/lines=0、原NOT_REVIEWED/reviewed_revision空。原键身份照表，existing_test用途单独保留，不当作生产截图实现。

| owner | kind | name | 原完整signature | 原line | 初值/生产和消费 |
| --- | --- | --- | --- | ---: | --- |
| `Result` | let | `tool` | `public let tool: AnnotationTool` | 20 | 无字段默认；run45以当前allCases迭代tool构造Result，writeReport262取rawValue，App failed.map501–502输出工具名。 |
| `Result` | let | `diffPixels` | `public let diffPixels: Int` | 21 | 无默认；run46取d.count；writeReport263转String，仅Int差异数量。 |
| `Result` | let | `changedRect` | `public let changedRect: CGRect` | 22 | 无默认；run47取d.rect；writeReport259–261处理零矩形或转坐标尺寸，不保存位图。 |
| `Result` | let | `pass` | `public let pass: Bool` | 23 | 无默认；run43–48按spec.expectsNoInk和差异数量生成Bool；writeReport264/268与App500–502筛失败。 |
| `Result` | let | `note` | `public let note: String` | 24 | 无默认；run49从spec.note复制String，writeReport266显示说明。 |
| `AnnotationSelfTest` | let | `canvasW` | `static let canvasW` | 27 | 初值Int420；原makeBase尺寸/像素遍历与writeReport256/Sheet294包装尺寸消费；原自检固定宽。 |
| `AnnotationSelfTest` | let | `canvasH` | `static let canvasH` | 28 | 初值Int320；原makeBase/像素遍历与writeReport256/Sheet294消费；原自检固定高。 |
| `Spec` | let | `annotations` | `let annotations: [Annotation]` | 61 | 无默认；既有sample(for:)66–157返回的样例Annotation数组；run41交现有composite，只值元素，无静态像素槽。 |
| `Spec` | let | `expectsNoInk` | `let expectsNoInk: Bool` | 62 | 无默认；sample(for:)按原工具预期传Bool，run43取反决定既有判据。 |
| `Spec` | let | `note` | `let note: String` | 63 | 无默认；sample(for:)传说明String，run49进Result，报告消费。 |

### 入口、线程与对象退出

- `AnnotationSelfTest.public static func run() -> [Result]`32–56在调用线程同步构底图、枚举原allCases、复用composite并产Result；本函数没有Task/queue/取消层。每轮out保存到局部previews，writeSheet返回、run退出后解除数组图像引用；返回Result只含枚举/Int/CGRect/Bool/String，不返回CGImage。
- `private static func writeReport(_ results: [Result])`249–276及`private static func writeSheet(_ previews: [(AnnotationTool, CGImage)])`279–309是既有结果输出消费者，完整消费原Result五字段及canvasW/H。NSImage/cg/data只在原函数执行时创建；本轮保持静态读取。
- App/FrsetNextApp.swift实际文件版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，只补现有annotest深链分支496–502直接调用/结果消费；原完整路由证据继续复用。该分支为显式自检入口，保留existing_test类别。

### 稳定结论与下一文件

10个原stored静态证据齐，保留existing_test，源码diff=0、新确定缺陷0；工具实际效果与原量测TODO维持。此节与该Swift停写。扣本轮AnnotationCompositor11/Editor63/Toolbar52/Beautify18/本文件10后，本轮新增stored合计154；两项函数NEEDS_FIX各在本MD5049与5175节，等待主协调唯一文件授权。

当前原表其余Capture目录仍列Curtain、History、OCR、Pin、Screenshot、Workflow，部分行可能已交待导入，不能把原NOT_REVIEWED总量当真实未读。下一入口是CurtainController.swift原13 stored，先与已交MD扣除，再逐完整相邻文件推进；Recording→仅Monitor/Storage顺序保持。当前ALL_TOOLS按send_input查询为空，主协调转本MD稳定节给Plato（01a23eb2-02b4-7311-89c0-926cf108251c），未重试跨线程App路由。

## TEXT-WRAP-UNITS：AnnotationCanvasView.updateEditorBoxSize源码修复（FIXED；独立稳定包）

正式树`/Volumes/Lexar/Project/kitnest-performance`；唯一业务文件`apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift`。实际读取版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`；改前该文件工作区diff=0，改后相对此版单行+1/-1。依据前节5049–5068，2026-12-04主协调明确单文件源码作者后实施。状态FIXED，实际UI与不同显示比例的换行沿原TODO，编译由Plato统一。

完整原键：module=Capture；file=Features/Capture/Annotation/AnnotationEditorWindow.swift；owner=AnnotationCanvasView；kind=func；name=updateEditorBoxSize；signature=`private func updateEditorBoxSize()`；line=1282；lines=47；has_body=1；property_kind/accessors为空；feature_id=CAPTURE；doc_path=docs/20-源码实现/Features/Capture/模块说明.md。原表REVIEWED_OK/reviewed_revision=70030300，最新只读定位已报NEEDS_FIX；本节为实际源码FIXED。相关stored完整原身份见4968–5068，textAnchor/textEditor/textEditorBox/textEditorBorder仅补消费关系，源码声明保持。

### 实际改前完整函数（1282–1328）

```swift
    private func updateEditorBoxSize() {
        guard let field = textEditor, let box = textEditorBox, let border = textEditorBorder else { return }
        let font = field.font ?? .systemFont(ofSize: 13)
        let shown = field.stringValue.isEmpty
            ? (field.placeholderString ?? "输入文字")
            : field.stringValue

        let padX: CGFloat = 28      // 左右各 12 + 光标余量
        let padY: CGFloat = 18      // 上下留白
        // 宽度上限 = 提交时的换行宽度（视图坐标），保证「输入框看到的换行」=「画布上的换行」
        let wrapPts = (textAnchor.map { textWrapWidth(for: $0) } ?? (fitRect.width * 0.82)) / max(imageScale, 0.01)
        let maxW = min(bounds.width - 12, max(180, wrapPts))

        // 单行宽度（不换行）
        let unwrapped = ceil((shown as NSString).size(withAttributes: [.font: font]).width)
        let singleLine = unwrapped + padX <= maxW
        let targetWidth = singleLine ? max(110, unwrapped + padX) : maxW

        // 高度：按 targetWidth 内的排版高度算（单行时就是一个行高）
        let textRect = (shown as NSString).boundingRect(
            with: CGSize(width: max(20, targetWidth - padX), height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font])
        let targetHeight = max(34, ceil(textRect.height) + padY)

        guard abs(targetWidth - box.frame.width) > 0.5
            || abs(targetHeight - box.frame.height) > 0.5 else { return }

        var frame = box.frame
        // 宽度：左边缘不动；贴到右边缘时改为右不动，避免长文飞出画布
        if frame.maxX + (targetWidth - frame.width) > bounds.width - 6 {
            frame.origin.x = max(6, bounds.width - 6 - targetWidth)
        }
        // 高度：上边缘不动，向下生长；超出画布底部则整体上移
        if frame.maxY + (targetHeight - frame.height) > bounds.height - 6 {
            frame.origin.y = max(6, bounds.height - 6 - targetHeight)
        }
        frame.size.width = targetWidth
        frame.size.height = targetHeight
        box.frame = frame

        // 文字区：水平内边距 12，垂直居中
        let innerH = max(ceil(displayFontSize(of: font) * 1.35), ceil(textRect.height))
        field.frame = NSRect(x: 12, y: max(6, (targetHeight - innerH) / 2),
                             width: targetWidth - 24, height: innerH)
        border.path = Self.roundedRectPath(box.bounds, radius: 7)
    }
```

### 实际改后完整函数（1282–1328，一次完整回读）

```swift
    private func updateEditorBoxSize() {
        guard let field = textEditor, let box = textEditorBox, let border = textEditorBorder else { return }
        let font = field.font ?? .systemFont(ofSize: 13)
        let shown = field.stringValue.isEmpty
            ? (field.placeholderString ?? "输入文字")
            : field.stringValue

        let padX: CGFloat = 28      // 左右各 12 + 光标余量
        let padY: CGFloat = 18      // 上下留白
        // 宽度上限 = 提交时的换行宽度（视图坐标），保证「输入框看到的换行」=「画布上的换行」
        let wrapPts = textAnchor.map { textWrapWidth(for: $0) * imageScale } ?? (fitRect.width * 0.82)
        let maxW = min(bounds.width - 12, max(180, wrapPts))

        // 单行宽度（不换行）
        let unwrapped = ceil((shown as NSString).size(withAttributes: [.font: font]).width)
        let singleLine = unwrapped + padX <= maxW
        let targetWidth = singleLine ? max(110, unwrapped + padX) : maxW

        // 高度：按 targetWidth 内的排版高度算（单行时就是一个行高）
        let textRect = (shown as NSString).boundingRect(
            with: CGSize(width: max(20, targetWidth - padX), height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font])
        let targetHeight = max(34, ceil(textRect.height) + padY)

        guard abs(targetWidth - box.frame.width) > 0.5
            || abs(targetHeight - box.frame.height) > 0.5 else { return }

        var frame = box.frame
        // 宽度：左边缘不动；贴到右边缘时改为右不动，避免长文飞出画布
        if frame.maxX + (targetWidth - frame.width) > bounds.width - 6 {
            frame.origin.x = max(6, bounds.width - 6 - targetWidth)
        }
        // 高度：上边缘不动，向下生长；超出画布底部则整体上移
        if frame.maxY + (targetHeight - frame.height) > bounds.height - 6 {
            frame.origin.y = max(6, bounds.height - 6 - targetHeight)
        }
        frame.size.width = targetWidth
        frame.size.height = targetHeight
        box.frame = frame

        // 文字区：水平内边距 12，垂直居中
        let innerH = max(ceil(displayFontSize(of: font) * 1.35), ceil(textRect.height))
        field.frame = NSRect(x: 12, y: max(6, (targetHeight - innerH) / 2),
                             width: targetWidth - 24, height: innerH)
        border.path = Self.roundedRectPath(box.bounds, radius: 7)
    }
```

### 必要消费者完整回读及复用边

```swift
    private var imageScale: CGFloat {
        let iw = CGFloat(image.width)
        return iw > 0 ? fitRect.width / iw : 1
    }

    private func textWrapWidth(for anchor: CGPoint) -> CGFloat {
        let margin: CGFloat = 32
        return min(CGFloat(image.width) * 0.82,
                   max(240, CGFloat(image.width) - anchor.x - margin))
    }

    func controlTextDidChange(_ obj: Notification) {
        // 每敲一个字：虚线框宽跟着文字走（左边缘不动，向右生长）
        updateEditorBoxSize()
    }

    func finishTextEditing(commit: Bool) {
        guard let field = textEditor else { return }
        let raw = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let anchor = textAnchor
        textEditor = nil
        textAnchor = nil
        textEditorBorder = nil
        textEditorBox?.removeFromSuperview()
        textEditorBox = nil
        window?.makeFirstResponder(self)
        guard commit, !raw.isEmpty, let anchor else { remarkStart = nil; needsDisplay = true; return }

        // 备注（v220）：起点 + 文本框两个点，走 .remark 标注而不是普通文字
        if let start = remarkStart {
            remarkStart = nil
            let remark = Annotation(tool: .remark, points: [start, anchor], text: raw,
                                    colorHex: AnnotationCompositor.hex(of: color),
                                    lineWidth: textSize,
                                    weight: 1)
            annotations.append(remark)
            record(.annotation(remark))
            needsDisplay = true
            onChange?()
            return
        }

        // 存「逻辑文本 + 换行宽度」（图像像素）：绘制时按此宽度软换行，调字号后自动重排
        let wrapWidthImage = textWrapWidth(for: anchor)
        let a = Annotation(tool: .text, points: [anchor], text: raw,
                           colorHex: AnnotationCompositor.hex(of: color),
                           lineWidth: textSize,
                           weight: 1,
                           wrapWidth: wrapWidthImage)
        annotations.append(a)
        record(.annotation(a))
        // 落字后自动选中 + 弹字体配置：与「点已有文字」同一套交互
        selectText(a)
        if let rect = textSelectionViewRect() {
            showFontPopover(for: a, at: rect)
        }
        needsDisplay = true
        onChange?()
    }
```

主线程UI路径：beginTextEditing1214–1269经imagePoint保存原图像素textAnchor→controlTextDidChange1590–1593→updateEditorBoxSize；textWrapWidth输出像素宽，imageScale为点/像素，本次仅将两者相乘。nil分支直接沿fitRect.width*0.82点宽。finishTextEditing仍以像素wrapWidth保存Annotation，绘制按既有imageScale缩放；布局上下限、字号/字体、内边距、位置调整和提交/取消完整原体保留。初始化与AnnotationCompositor必要完整执行体复用4938–5068的真实文件阅读版，不重复审阅。

### 实际差异与停写

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift b/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift
index 24cbae35..0caadf72 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift
@@ -1289,7 +1289,7 @@ final class AnnotationCanvasView: NSView {
         let padX: CGFloat = 28      // 左右各 12 + 光标余量
         let padY: CGFloat = 18      // 上下留白
         // 宽度上限 = 提交时的换行宽度（视图坐标），保证「输入框看到的换行」=「画布上的换行」
-        let wrapPts = (textAnchor.map { textWrapWidth(for: $0) } ?? (fitRect.width * 0.82)) / max(imageScale, 0.01)
+        let wrapPts = textAnchor.map { textWrapWidth(for: $0) * imageScale } ?? (fitRect.width * 0.82)
         let maxW = min(bounds.width - 12, max(180, wrapPts))
 
         // 单行宽度（不换行）
```

实际变更1个函数、+1/-1，改后完整体及必要消费者已回读；该Swift自本次回读后停写。像素与点换算的源码因果闭合，实机交互仍沿原TODO，供Plato定向资料/Git及统一串行编译。本包追加原MD，不改变4938–5235既有稳定节。


## BEAUTIFY-STALE-OUTPUT：BeautifyWindow.update源码修复（FIXED；独立稳定包）

唯一业务文件`apps/FrsetNext/Sources/Features/Capture/Annotation/BeautifyPanel.swift`；实际读取版`a1efd49e3ed2489c7d5df2ab28c88bff424887d5`，改前该文件工作区diff=0，改后相对此版+2/-0。2026-12-04主协调明确作者范围后实施，只在update换源时清既有rendered和imageView.image，随后调用原rerender。状态FIXED。

完整原键：module=Capture；file=Features/Capture/Annotation/BeautifyPanel.swift；owner=BeautifyWindow；kind=func；name=update；signature=`func update(image newImage: CGImage)`；原line=188/lines=4，改后188–193共6行；has_body=1，property_kind/accessors为空；feature_id=CAPTURE；doc_path=docs/20-源码实现/Features/Capture/模块说明.md。原REVIEWED_OK/reviewed_revision=70030300，前节5175–5204已交NEEDS_FIX；本节为实际FIXED。相关rendered/imageView/image/renderWork/renderGeneration及三动作完整原键见5142–5204。

### 实际改前/改后完整函数

改前188–191：

```swift
    func update(image newImage: CGImage) {
        image = newImage
        rerender()
    }
```

改后188–193，一次完整回读：

```swift
    func update(image newImage: CGImage) {
        image = newImage
        rendered = nil
        imageView.image = nil
        rerender()
    }
```

### 必要直接消费者完整回读

```swift
    private func showOnMain(image: CGImage) {
        if let window {
            window.update(image: image)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = BeautifyWindow(image: image)
        win.delegate = self
        win.onCopy = { rendered in
            guard ScreenshotManager.shared.copyToPasteboard(rendered) else { return }
            Toast.show("美化图已复制", icon: "checkmark.circle.fill")
        }
        win.onSave = { rendered in
            guard let data = ImageProcessor.pngData(rendered),
                  let url = ScreenshotManager.shared.savePNG(data, pixelSize: CGSize(width: rendered.width, height: rendered.height)) else {
                Toast.show("美化图保存失败", icon: "exclamationmark.triangle", isWarning: true)
                return
            }
            ScreenshotManager.shared.registerCaptured(url: url, data: data)
            Toast.show("美化图已保存", icon: "checkmark.circle.fill")
        }
        win.onPin = { rendered in
            PinnedScreenshotManager.shared.show(image: rendered)
            Toast.show("美化图已钉在屏幕上", icon: "pin.fill")
        }
        window = win
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? BeautifyWindow) === window { window = nil }
    }

    private func rerender() {
        renderGeneration += 1
        let generation = renderGeneration
        let image = self.image
        let options = self.options
        renderWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  DispatchQueue.main.sync(execute: { self.renderGeneration == generation }),
                  let out = BeautifyRenderer.render(image: image, options: options) else { return }
            DispatchQueue.main.async {
                guard self.renderGeneration == generation else { return }
                self.rendered = out
                self.imageView.image = ImageProcessor.nsImage(out)
            }
        }
        renderWork = work
        Self.renderQueue.asyncAfter(deadline: .now() + 0.02, execute: work)
    }

    @objc private func copyTapped() { if let r = rendered { onCopy?(r) } }
    @objc private func saveTapped() { if let r = rendered { onSave?(r) } }
    @objc private func pinTapped() { if let r = rendered { onPin?(r) } }
```

线程与取消沿原show主线程入口：showOnMain119复用窗口→update换图→先覆盖image并清两个上一图输出槽→原rerender增代、取消旧work、原串行renderQueue延迟20ms→后台与main发布前都比原generation。原已发布A不再给三动作；新B失败时rendered保持nil，原if let动作自然无旧图输出。滑杆仍经options.didSet直接走原rerender，未改变同源参数编辑时的防抖/显示流程。关闭仍按原窗口通知归nil；在途计算/CGImage最后引用证据复用5142–5204。原Retina scale、成图尺寸、颜色/透明、保存/剪贴板/钉图消费保留。

### 实际差异与停写

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/Annotation/BeautifyPanel.swift b/apps/FrsetNext/Sources/Features/Capture/Annotation/BeautifyPanel.swift
index c6913eb8..a540f861 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Annotation/BeautifyPanel.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Annotation/BeautifyPanel.swift
@@ -187,6 +187,8 @@ final class BeautifyWindow: NSWindow, NSWindowDelegate {
 
     func update(image newImage: CGImage) {
         image = newImage
+        rendered = nil
+        imageView.image = nil
         rerender()
     }
 
```

实际变更1个函数、+2/-0，改后完整体/调用方/发布及三动作已回读。该Swift与前包AnnotationEditorWindow.swift现同时停写；两独立源码包仅标FIXED，窗口换图/失败/交互与资源量测沿原TODO。Plato唯一资料与Git作者并统一编译；当前运行时无send_input接口，主协调转原MD本两节准确行段，不再尝试App跨线程投递。下一原stored入口CurtainController.swift13键，先扣已交证据再连续阅读。

## CurtainController：13个原stored声明（挂入/代次/持图与清架稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainController.swift`读取版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，本文件工作区diff=0。原MD此前只有下一入口定位，没有本文件stored完整证据，故本13键未重复前包。当前CodeGraph定向查询命中文件，Curtain目录无另附AGENTS.md；既有上级规则和三Skill复用。完整文件1–520已连续读到，中部输出截断仅209–292补读；原自检分支400–519保持existing_test类别，仅追forceEnabled/liveCardWidth实际读写而不运行。

共同原字段：module=Capture、file=Features/Capture/Curtain/CurtainController.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原CSV实际读取版`247e26c5cbb367f8b1f2a1b499433de524010751`，本13键均原NOT_REVIEWED/reviewed_revision空、has_body=0/property_kind=stored/accessors空/lines=0。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与覆盖/退出 |
| --- | --- | --- | --- | ---: | --- |
| `ImageCurtainController` | let | `shared` | `public static let shared` | 20 | 初值ImageCurtainController()，private init40–48装两个既有通知观察；类型@MainActor。App事件接线、动作条、快捷键及Reveal消费同一单例。 |
| `ImageCurtainController` | var | `items` | `public private(set) var items: [CurtainItem]` | 23 | 初值[]；insert92按createdAt插入，trimToMaxCards107保留前缀，remove139按id移除，dismissAll133清。只存CurtainItem值/文件URL与几何，无原始CGImage；排序消费者另见CURTAIN-ATTACH-ORDER。 |
| `ImageCurtainController` | var | `panel` | `private var panel: CurtainPanel?` | 30 | 初值nil；ensurePanel169–181首次创建nonactivating CurtainPanel并保存，showPanel163显示；hide122仅orderOut，dismissAll131/移最后卡143归nil。hide按现有工作流保留内容。 |
| `ImageCurtainController` | var | `canvas` | `private var canvas: CurtainCanvasView?` | 31 | 初值nil；ensurePanel172创建画布、178入host树、181保存；rebuild225–239把items与同一thumbnails对象交给canvas.reload/updateLayout。dismissAll132及空架remove144解除此槽，窗口树仍按实际引用退出。 |
| `ImageCurtainController` | var | `thumbnails` | `private var thumbnails: [UUID: CGImage]` | 32 | 初值[:]；insert93按新item.id保存Prepared.image，upgrade288替换已有id缩略图；trim106/remove140/dismissAll134清对应槽。卡片thumbnail184同时引用同一对象，reload995–996移旧卡解除旧槽，不记为重复像素副本。 |
| `ImageCurtainController` | var | `hideTask` | `private var hideTask: Task<Void, Never>?` | 33 | 初值nil；scheduleAutoHide317先cancel旧Task，时长<=0时归nil，否则320–324创建弱self Task；睡眠后比Task.isCancelled，hide/关闭功能120–121、128–129取消并归nil，保留原秒数。 |
| `ImageCurtainController` | var | `wasEnabled` | `private var wasEnabled` | 34 | 初值CurtainPref.enabled；preferencesChanged342读取当前值，343 defer覆盖历史值；345–350控制关闭清架/刚打开不建空窗。 |
| `ImageCurtainController` | var | `thumbsLoading` | `private var thumbsLoading: Set<UUID>` | 35 | 初值Set<UUID>()；本文件唯一命中为35声明，目录定向搜索未见读写消费者。按实际无消费声明交付，不为其建立缓存/调度实现。 |
| `ImageCurtainController` | var | `lifecycleGeneration` | `private var lifecycleGeneration` | 36 | 初值0；attach66与upgrade275在MainActor发起时捕获，dismissAll127增代；insert86及升级完成286对比后才发布，关闭功能前结果不得重建架。 |
| `ImageCurtainController` | var | `forceEnabled` | `private var forceEnabled` | 38 | 初值false；只在原runProbe402设true绕过用户总开关，7秒清理段439–441 dismissAll后归false；生产attach/show/showPanel也读取，现有probe类别保留。 |
| `Prepared` | let | `size` | `let size: CGSize` | 81 | 无默认；detached68–72由CurtainThumbnail.pixelSize读取文件头，Prepared(size:image:)合成值；main insert74–75传给CurtainItem.pixelSize，不含图像内存。 |
| `Prepared` | let | `image` | `let image: CGImage?` | 82 | 无默认；detached70由CurtainThumbnail.make生成可选缩略CGImage，main insert93存字典；若代次失效86返回，局部prepared随外Task结束解除其引用；后台同步解码本身未新增取消句柄。 |
| `ImageCurtainController` | var | `liveCardWidth` | `private var liveCardWidth: CGFloat?` | 188 | 初值nil；resizeStep249保存命令拖动临时宽度，layoutMetrics191优先用它；resizeEnd256先归nil再写原偏好，dismissAll135/删最后项147清。probe405/457临时覆盖并470/440清，保留原触控板/拖动入口。 |

### 完整调用/取消与持图出口

- 接口完整体：`public func attach(url: URL, manual: Bool = false) -> Bool`58–78、`private func insert(url: URL, size: CGSize, image: CGImage?, generation: Int)`85–99、`private func trimToMaxCards()`103–108、show112–116/hide119–123/dismissAll126–136/remove138–151、ensurePanel167–183、rebuild212–241、resizeStep244–252/resizeEnd254–265、upgradeThumbnailsIfNeeded268–292、scheduleAutoHide316–325、preferencesChanged341–363均读到。@MainActor持状态，detached只读URL并构造Prepared/decoded，发布回main沿生命周期generation；hide只收起，dismissAll才增代清根。
- 必要生产边：App/AppBootstrap.swift版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，仅补`private static func wireEventBuses()`228的onImageCaptured闭包230–240：Task@MainActor调用attach；同文件热键421–430先判items非空再toggle。CaptureActionChain原完整执行体复用`c8d1b6529defe59c62d69c120e724d2db84cb6c2`，只补curtain工具闭包113–123 Task@MainActor的manual:true入口。已存原图路径，不把闭包收到的PNG Data另算图帘像素副本。
- 直接图像消费者：CurtainModel.swift版`a60aaf29fa776246c1dbe3032bb48d545bdd669b`已完整读1–247；make225–234用ImageIO thumbnail配置maxPixel*2、带transform、ShouldCacheImmediately=false，pixelSize237–246只取元数据或原默认尺寸。Prepared.image/控制器字典/卡片thumbnail可以共享同一CGImage对象；实际解码驻留维持原量测TODO。
- CurtainWindow.swift实际读取定位版`aa718350640a2baf4c2605874e8263f10639e3c2`、当前diff=0；本包只补必要完整Card.init180–199、Canvas.init967–971/reload988–1000/updateLayout1007–1020/layoutCards1022–1090及Panel.init1223–1243，不声称已审其余stored。reload先移除旧cards并清数组，构造新卡时保存同一thumbnail并弱转发remove/resize；live更新保留卡片，保留原连续缩放。控制器删最后卡/关闭功能清panel和canvas，卡片/缩略图的额外引用随原视图树/在途任务结束退出；自动隐藏按产品语义保留这些内容。
- thumbsLoading当前没有实际消费者，此事实只标真实声明用途，不在只读包内删字段或新建状态。升级解码Task不由hideTask取消；dismissAll增代后升级286退出，已移除id在287过滤。原探针forceEnabled行为独立，不纳入普通截图/2GB原因。

### 新确定问题：CURTAIN-ATTACH-ORDER（原排序修复仍漏生产时刻，待授权）

原完整键1：module=Capture；file=Features/Capture/Curtain/CurtainController.swift；owner=ImageCurtainController；kind=func；name=attach；signature=`public func attach(url: URL, manual: Bool = false) -> Bool`；line58/lines21、has_body1、property_kind/accessors空、feature_id=CAPTURE、doc_path同上；原REVIEWED_OK/70030300。原完整键2：同module/file/owner、kind=func/name=insert/signature=`private func insert(url: URL, size: CGSize, image: CGImage?, generation: Int)`、line85/lines15、has_body1；原FIXED/20261126。实际阅读版均本节0f00f957…、源码diff=0；建议函数状态NEEDS_FIX，stored键仅补真实消费者。

实际因果：attach58–78在await前只捕获代次/目标尺寸，两个attach各自的utility detached独立解码；回main74–75才调用insert。insert87使用`CurtainItem(fileURL: url, pixelSize: size)`，其init31的createdAt默认`Date()`在此刻生成，故91按createdAt排序实际上按解码完成时刻排序。先挂A后挂B，若B先完成而A后完成，A获得较晚时间而被放在B前；超过maxCards时107的前缀保留也沿此错序。原11/26按createdAt比较已生效，但创建时间仍过晚。此路径不依赖新测试/量测；现有重复rebuild旧注记与当前insert体无对应调用，未重报该旧注记。

仅需分配CurtainController.swift：在attach已接受且await前保存本次`Date()`，作为参数随原主任务传到同文件唯一insert调用；insert构造CurtainItem时显式传入这个createdAt。保留原generation、开关/auto/manual规则、缩略图解码、排序比较、maxCards及窗口/手势语义；不需要新增队列、任务、缓存、锁或全局序号。建议局部差异（尚未写源码）：

```diff
         let maxPixel = max(320, CurtainPref.cardWidth)
+        let createdAt = Date()
         let generation = lifecycleGeneration
@@
-            self.insert(url: url, size: prepared.size, image: prepared.image,
+            self.insert(url: url, createdAt: createdAt, size: prepared.size, image: prepared.image,
                         generation: generation)
@@
-    private func insert(url: URL, size: CGSize, image: CGImage?, generation: Int) {
+    private func insert(url: URL, createdAt: Date, size: CGSize, image: CGImage?, generation: Int) {
         guard generation == lifecycleGeneration, forceEnabled || CurtainPref.enabled else { return }
-        let item = CurtainItem(fileURL: url, pixelSize: size)
+        let item = CurtainItem(fileURL: url, createdAt: createdAt, pixelSize: size)
```

13个原stored证据完整，新确定源码问题1项，只读业务源码diff=0。本节及该Swift停写；原13键与新函数原因交Plato，开发待主协调明确唯一文件。真实连拍排序/关闭后解码释放和缩放交互沿原实机TODO。


## CurtainModel：9个原stored声明（值模型/几何常量/通知稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainModel.swift`读取版`a60aaf29fa776246c1dbe3032bb48d545bdd669b`，工作区diff=0；上一13键必要消费者已完整读1–247，本节复用该全文，不再读源码。原CSV版`247e26c5cbb367f8b1f2a1b499433de524010751`；共同module=Capture、file=Features/Capture/Curtain/CurtainModel.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md。以下原has_body=0/property_kind=stored/accessors空/lines=0、NOT_REVIEWED/reviewed_revision空；原表owner=Notification按原身份保留，源码实际为Notification.Name扩展。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与覆盖/退出 |
| --- | --- | --- | --- | ---: | --- |
| `CurtainItem` | let | `id` | `public let id: UUID` | 24 | init31默认UUID()或显式注入，32保存；控制器thumbnails字典、remove及卡片布局按id对应，值退出时解除URL等字段引用。 |
| `CurtainItem` | let | `fileURL` | `public let fileURL: URL` | 26 | init31必传/33保存；缩略图升级、卡片保存/钉图、拖放/文件动作消费该URL；URL不等同已解码像素。 |
| `CurtainItem` | let | `createdAt` | `public let createdAt: Date` | 27 | init31默认Date()、34保存；控制器insert91比较。当前唯一生产调用在后台解码完成后的insert87才用默认，见CURTAIN-ATTACH-ORDER，字段自身为Date值。 |
| `CurtainItem` | let | `pixelSize` | `public let pixelSize: CGSize` | 29 | init31必传/35保存；cardSize43–49按宽高比和上下限算几何，控制器contentSize和Canvas.layoutCards1033读取；无CGImage。 |
| `CurtainPref` | let | `baseCardWidth` | `public static let baseCardWidth: CGFloat` | 106 | 初值CGFloat140；cardWidth170默认Double(baseCardWidth)，CurtainLayout.metrics以设计基准换算railScale；现有常量语义保留。 |
| `CurtainPref` | let | `minCardWidth` | `public static let minCardWidth: CGFloat` | 109 | 初值CGFloat72；偏好cardWidth171/174、控制器resizeStep247/原probe405夹持，现有允许范围保留。 |
| `CurtainPref` | let | `maxCardWidth` | `public static let maxCardWidth: CGFloat` | 110 | 初值CGFloat420；同一偏好/拖动范围上沿，不改画布/绳线缩放规则。 |
| `Notification` | let | `curtainPreferencesChanged` | `static let curtainPreferencesChanged` | 211 | 初值Notification.Name(frset.shelf.preferencesChanged)；8个CurtainPref setter117/130/139/151/160/176/189/203同步post，控制器init44及Reveal.init39装selector观察。沿调用线程发布，已读原UI偏好/resizeEnd路径在main。 |
| `Notification` | let | `curtainToggleRequested` | `static let curtainToggleRequested` | 213 | 初值Notification.Name(frset.shelf.toggle)；控制器init47观察→toggleRequested339→toggle153–155。Capture/Curtain和AppBootstrap定向范围未见post生产者；原热键直接Task@MainActor调toggle，字段身份保留。 |

完整init31–36只保存id/URL/Date/CGSize，cardSize43–49纯几何；CurtainPref的所有get/set113–205与notification定义209–214已完整读；偏好写完沿原post，ImageCurtainController.preferencesChanged及Reveal.preferencesChanged同步消费，新增stored不存在Task/图片槽。旧日期生产问题只归上一节attach/insert，不另改模型初始化默认值或声明。通知toggle在本次定向范围无post不推断全库无生产者，现有直接热键toggle保留。

9个原stored建议REVIEWED_OK，createdAt备注关联CURTAIN-ATTACH-ORDER函数问题。实际像素持有归缩略图与画布消费者，值模型不是原始截图副本；本节及该Swift停写，源码diff=0。


## CurtainRevealController：11个原stored声明（热区/轮询取消/隐藏稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainRevealController.swift`读取版`8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e`，工作区diff=0；本轮完整读取1–205。原MD此前无这11键稳定证据，未重复前包；原CSV版`247e26c5cbb367f8b1f2a1b499433de524010751`。共同module=Capture、file=Features/Capture/Curtain/CurtainRevealController.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原has_body=0/property_kind=stored/accessors空/lines=0、NOT_REVIEWED/reviewed_revision空。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与覆盖/退出 |
| --- | --- | --- | --- | ---: | --- |
| `CurtainRevealController` | let | `shared` | `public static let shared` | 20 | 初值CurtainRevealController()；private init36–45观察偏好/屏幕变化并sync，CaptureModule145的Task@MainActor也调用sync，保持同一单例。 |
| `CurtainRevealController` | let | `stripHeight` | `static let stripHeight: CGFloat` | 23 | 初值CGFloat5；install65–67用visibleFrame.maxY以下5点生成热区，不创建图像。 |
| `CurtainRevealController` | let | `hideDelay` | `static let hideDelay: Double` | 25 | 初值Double0.8秒；tick148给hideDeadline加原延迟，146到点hide；不改轮询与退出语义。 |
| `CurtainRevealController` | var | `strips` | `private var strips: [NSWindow]` | 27 | 初值[]；install74追加每屏透明nonactivating面板，teardownWindows91–92 orderOut后removeAll；tick130读取frame判断热区。窗口只有透明view与tracking，不持截图。 |
| `CurtainRevealController` | var | `pollTask` | `private var pollTask: Task<Void, Never>?` | 28 | 初值nil；startPolling105只建一次，Task106弱self，每200ms睡后判断取消109再tick；stopPolling117–118 cancel/归nil，卸载84或架隐藏126调用。 |
| `CurtainRevealController` | var | `hideDeadline` | `private var hideDeadline: Date?` | 29 | 初值nil；pointerEntered99/在热区tick133清；离开tick148设Date，146到期清并hide；stopPolling119也清。 |
| `CurtainRevealController` | var | `lastKeepAliveAt` | `private var lastKeepAliveAt` | 31 | 初值Date.distantPast；tick139–141达到1秒才覆盖并顺延ImageCurtainController自动收起，stopPolling120复位；仅Date。 |
| `CurtainRevealController` | var | `installed` | `private var installed` | 32 | 初值false；install76置true，uninstall85归false；install59与几何签名/strips共同防重复安装。 |
| `CurtainRevealController` | var | `installedSignature` | `private var installedSignature` | 34 | 初值空字符串；install56–58按各屏frame整数组串生成，77保存，uninstall86清；只存屏幕几何字符串，不是源码标识。 |
| `RevealStripView` | var | `onEnter` | `var onEnter: (() -> Void)?` | 184 | 初值nil；install70注入弱Reveal控制器回调，mouseEntered198消费→pointerEntered；无反向强持单例/截图。 |
| `RevealStripView` | var | `tracking` | `private var tracking: NSTrackingArea?` | 185 | 初值nil；updateTrackingAreas187–195先remove旧area，再创建activeAlways/inVisibleRect跟踪并保存，由view树持有；卸载热区解除窗口/视图根。 |

### 完整执行与取消链

- @MainActor类init36–45订阅偏好/屏幕通知→sync50–53按enabled&&revealOnHover决定install55–79或uninstall81–88；install先teardown90–93再建每屏透明5点条，未改变canBecomeKey/Main=false。必要初始化消费者CaptureModule.swift实际定位版`261738798ec0e446cc3d20a8cab058cb05594903`，144–146 Task@MainActor调shared.sync；不重读模块已交执行体。
- `private func pointerEntered()`97–102调用ImageCurtainController.show并startPolling104–114；while任务每轮sleep200ms后再判取消/weak self。`private func stopPolling()`116–121取消任务、清任务槽/期限/keepAlive时间；`private func tick()`124–150架已隐藏则stop，鼠标在热区/帘内则清期限并最多每秒extendAutoHide，离开0.8秒才hide，保持内容按上一Controller契约继续持有。
- RevealStripPanel.init162–177与canBecomeKey/Main179–180不激活；RevealStripView.updateTrackingAreas187–195替换旧tracking、mouseEntered197–199转发弱控制器回调、hitTest202–204按bounds返回。卸载清strips窗口根并stopPolling，没有CGImage/NSImage或截图数据字段；不将这些窗口数量当图像副本。

11个原stored建议REVIEWED_OK，新确定源码缺陷0，源码diff=0。热区命中/多屏/通知执行及触控板/自动收起真实行为沿原实机TODO。此节及Swift停写，下一相邻完整文件为CurtainSettingsPreview.swift原14 stored，然后CurtainWindow.swift原61 stored先扣本轮必要消费者已读部分再补字段边；后续Capture→Recording→仅Monitor/Storage。当前无正式send_input，主协调转本原MD稳定节给Plato。

## CURTAIN-ATTACH-ORDER：await前固定挂入时间（FIXED；独立源码稳定包）

唯一修改业务文件`apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainController.swift`；实际读取版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，改前文件工作区diff=0，2026-12-04主协调授权后实际改+4/-3。状态FIXED；历史insert的FIXED/20261126与本节新问题修复分别保留，不覆盖旧证据。两Annotation源码已停写并由主协调转Plato，本包独立交付。

### 完整原键与新签名映射

共同字段module=Capture、file=Features/Capture/Curtain/CurtainController.swift、owner=ImageCurtainController、kind=func、has_body=1、property_kind/accessors为空、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md。原CSV身份沿5578节实际读取版`247e26c5cbb367f8b1f2a1b499433de524010751`，不以当前HEAD替换原阅读记录。

| name | 原完整signature/原位置 | 新完整signature/当前位置 | 原状态/阅读字段 | 本次 |
| --- | --- | --- | --- | --- |
| attach | `public func attach(url: URL, manual: Bool = false) -> Bool`，58+21 | 签名相同，58–79共22行 | REVIEWED_OK/70030300 | FIXED |
| insert | `private func insert(url: URL, size: CGSize, image: CGImage?, generation: Int)`，85+15 | `private func insert(url: URL, createdAt: Date, size: CGSize, image: CGImage?, generation: Int)`，86–100共15行 | FIXED/20261126 | FIXED，本次补时间生产点 |

### 改前完整函数

```swift
    public func attach(url: URL, manual: Bool = false) -> Bool {
        guard forceEnabled || CurtainPref.enabled else { return false }
        guard manual || CurtainPref.attachOnCapture else { return false }
        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        // 缩略图按当前卡片宽度解码：420pt 宽的卡片配 640px 缩略图会糊，
        // 这里让解码尺寸跟着走；正常宽度仍是 320（×2 = 640px），不多占内存。
        let maxPixel = max(320, CurtainPref.cardWidth)
        let generation = lifecycleGeneration
        Task { [weak self] in
            let prepared = await Task.detached(priority: .utility) { () -> Prepared in
                let size = CurtainThumbnail.pixelSize(of: url)
                let image = CurtainThumbnail.make(for: url, maxPixel: maxPixel)
                return Prepared(size: size, image: image)
            }.value
            guard let self else { return }
            self.insert(url: url, size: prepared.size, image: prepared.image,
                        generation: generation)
        }
        return true
    }

    private func insert(url: URL, size: CGSize, image: CGImage?, generation: Int) {
        guard generation == lifecycleGeneration, forceEnabled || CurtainPref.enabled else { return }
        let item = CurtainItem(fileURL: url, pixelSize: size)
        // 2026-11-26 修复（二轮 low）：原来一律 insert(at: 0)。attach 的解码是各自独立的
        // Task，连拍时大图解码更慢、反而后插入，最左就不再是「最新」。
        // 这里按 createdAt 降序插入（等时间戳时仍排在最前，保持「刚挂的在左」）。
        let index = items.firstIndex { $0.createdAt < item.createdAt } ?? items.count
        items.insert(item, at: index)
        if let image { thumbnails[item.id] = image }

        // 超上限：从最旧的开始挤掉（只从帘上移除，不删文件）
        trimToMaxCards()

        showPanel(animate: true)
    }
```

### 改后完整函数（一次回读后停写）

```swift
    public func attach(url: URL, manual: Bool = false) -> Bool {
        guard forceEnabled || CurtainPref.enabled else { return false }
        guard manual || CurtainPref.attachOnCapture else { return false }
        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        // 缩略图按当前卡片宽度解码：420pt 宽的卡片配 640px 缩略图会糊，
        // 这里让解码尺寸跟着走；正常宽度仍是 320（×2 = 640px），不多占内存。
        let maxPixel = max(320, CurtainPref.cardWidth)
        let createdAt = Date()
        let generation = lifecycleGeneration
        Task { [weak self] in
            let prepared = await Task.detached(priority: .utility) { () -> Prepared in
                let size = CurtainThumbnail.pixelSize(of: url)
                let image = CurtainThumbnail.make(for: url, maxPixel: maxPixel)
                return Prepared(size: size, image: image)
            }.value
            guard let self else { return }
            self.insert(url: url, createdAt: createdAt, size: prepared.size, image: prepared.image,
                        generation: generation)
        }
        return true
    }

    private func insert(url: URL, createdAt: Date, size: CGSize, image: CGImage?, generation: Int) {
        guard generation == lifecycleGeneration, forceEnabled || CurtainPref.enabled else { return }
        let item = CurtainItem(fileURL: url, createdAt: createdAt, pixelSize: size)
        // 2026-11-26 修复（二轮 low）：原来一律 insert(at: 0)。attach 的解码是各自独立的
        // Task，连拍时大图解码更慢、反而后插入，最左就不再是「最新」。
        // 这里按 createdAt 降序插入（等时间戳时仍排在最前，保持「刚挂的在左」）。
        let index = items.firstIndex { $0.createdAt < item.createdAt } ?? items.count
        items.insert(item, at: index)
        if let image { thumbnails[item.id] = image }

        // 超上限：从最旧的开始挤掉（只从帘上移除，不删文件）
        trimToMaxCards()

        showPanel(animate: true)
    }
```

### 必要消费者完整回读

```swift
    public init(id: UUID = UUID(), fileURL: URL, createdAt: Date = Date(), pixelSize: CGSize) {
        self.id = id
        self.fileURL = fileURL
        self.createdAt = createdAt
        self.pixelSize = pixelSize
    }

    private func trimToMaxCards() {
        let limit = CurtainPref.maxCards
        guard items.count > limit else { return }
        for stale in items[limit...] { thumbnails.removeValue(forKey: stale.id) }
        items = Array(items.prefix(limit))
    }
```

CurtainItem.init所在文件CurtainModel.swift实际阅读版`a60aaf29fa776246c1dbe3032bb48d545bdd669b`沿5605节；本轮仅回读构造消费者，不修改该文件。新的createdAt在@MainActor attach通过原三项接受条件后、进入Task及detached await前取Date，按值随该次调用传给同文件唯一insert（实际75行调用，86行定义）。后台仍只做原size/thumbnail解码，回main后先沿原generation/enable判断，再显式构造本次时间的CurtainItem；原比较`$0.createdAt < item.createdAt`/maxCards前缀及缩略图清理沿既有实现。先挂入的慢解码图不再因完成较晚获得更晚createdAt。

现有调用链与取消：AppBootstrap.onImageCaptured→Task@MainActor attach；CaptureActionChain.curtain工具→Task@MainActor manual attach；它们调用签名保持。dismissAll仍增lifecycleGeneration，过时代次insert返回；auto/manual及总开关、原弱self、detached优先级、showPanel、resizeStep/resizeEnd、thumbsLoading声明均沿前包完整体。三方窗口和原手势无新消费边，必要完整消费者复用5548–5650证据。未引入新任务/标志/排序策略。

### 实际完整差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainController.swift b/apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainController.swift
index faebca6f..f327456e 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainController.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainController.swift
@@ -63,6 +63,7 @@ public final class ImageCurtainController: NSObject {
         // 缩略图按当前卡片宽度解码：420pt 宽的卡片配 640px 缩略图会糊，
         // 这里让解码尺寸跟着走；正常宽度仍是 320（×2 = 640px），不多占内存。
         let maxPixel = max(320, CurtainPref.cardWidth)
+        let createdAt = Date()
         let generation = lifecycleGeneration
         Task { [weak self] in
             let prepared = await Task.detached(priority: .utility) { () -> Prepared in
@@ -71,7 +72,7 @@ public final class ImageCurtainController: NSObject {
                 return Prepared(size: size, image: image)
             }.value
             guard let self else { return }
-            self.insert(url: url, size: prepared.size, image: prepared.image,
+            self.insert(url: url, createdAt: createdAt, size: prepared.size, image: prepared.image,
                         generation: generation)
         }
         return true
@@ -82,9 +83,9 @@ public final class ImageCurtainController: NSObject {
         let image: CGImage?
     }
 
-    private func insert(url: URL, size: CGSize, image: CGImage?, generation: Int) {
+    private func insert(url: URL, createdAt: Date, size: CGSize, image: CGImage?, generation: Int) {
         guard generation == lifecycleGeneration, forceEnabled || CurtainPref.enabled else { return }
-        let item = CurtainItem(fileURL: url, pixelSize: size)
+        let item = CurtainItem(fileURL: url, createdAt: createdAt, pixelSize: size)
         // 2026-11-26 修复（二轮 low）：原来一律 insert(at: 0)。attach 的解码是各自独立的
         // Task，连拍时大图解码更慢、反而后插入，最左就不再是「最新」。
         // 这里按 createdAt 降序插入（等时间戳时仍排在最前，保持「刚挂的在左」）。
```

实际源码范围1文件/2函数、+4/-3；完整attach/insert、唯一调用及构造/排序/上限消费者一次回读完成，CurtainController.swift从本节起停写。源码仅标FIXED，真实连拍、清架/隐藏、关闭解码与交互资源字段仍原TODO。原MD仅追加本独立节；Plato唯一共享表/docs/Git与编译作者。当前无send_input接口，主协调转本稳定路径/行段。接续已读SettingsPreview14，完成其直接宿主出口后落稳定节，再补Window61未读字段。

## CurtainSettingsPreview：14个原stored声明（内嵌预览/任务取消/持图稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainSettingsPreview.swift`读取版`43c907216dc2223ea7a5081d1c70c79bf3a98e32`，工作区diff=0；本轮已连续完整读取1–283，在Curtain源码修复交付后仅补直接NSViewRepresentable宿主/静态图片消费者，未重读场景全文。此前原MD无本14键稳定证据。共同原字段module=Capture、file=Features/Capture/Curtain/CurtainSettingsPreview.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原CSV阅读版`247e26c5cbb367f8b1f2a1b499433de524010751`，下列has_body0/property_kind=stored/accessors空/lines0、NOT_REVIEWED/reviewed_revision空。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与退出 |
| --- | --- | --- | --- | ---: | --- |
| `CurtainPreviewScene` | let | `canvas` | `private let canvas` | 5 | 初值CurtainCanvasView()，init27–28隐藏并关闭常驻摆动、32置为viewport.documentView；原控件/动作回调46–64弱持场景。render192–198走既有reload/updateLayout，stop277及隐藏/关闭止动画。 |
| `CurtainPreviewScene` | let | `viewport` | `private let viewport` | 6 | 初值NSScrollView()；init29–33配置透明横向滚动并入树，layout154赋frame；render166取contentSize，184/199–201保留并约束滚动位置。 |
| `CurtainPreviewScene` | let | `status` | `private let status` | 7 | 初值NSTextField(labelWithString:空串)；init34–37设字体颜色对齐并入树，layout153置frame，feedback245替换stringValue；仅文本。 |
| `CurtainPreviewScene` | let | `captureButton` | `private let captureButton` | 8 | 初值标题模拟截图、target/action=nil的NSButton；init38–45设target=self/action=simulateCapture并入树；update100按enabled可用，layout151定位。 |
| `CurtainPreviewScene` | let | `toggleButton` | `private let toggleButton` | 9 | 初值展开NSButton；init45 action=toggle，update101可用/107归展开，render164和hide242同步标题；无图像字段。 |
| `CurtainPreviewScene` | var | `values` | `private var values: CurtainSettingsDraft.Values?` | 10 | 初值nil；NSViewRepresentable.updateNSView308–309注入CurtainSettingsDraft.Values和辅助功能布尔，scene.update95覆盖；render/capture/toggle/hover/timer按本轮值执行。 |
| `CurtainPreviewScene` | var | `entries` | `private var entries: [(CurtainItem, CGImage?)]` | 11 | 初值[]；update113首次enabled按maxCards生成固定条目，maxCards变化122–123裁/补，capture210追加/213删最旧、移除53/键盘85/禁用104清。每个sample142–147共享同一CapturePreviewImage.image，静态源不按条目数复制。 |
| `CurtainPreviewScene` | var | `shown` | `private var shown` | 12 | 初值false；启用115/捕获214/悬停260设true，手动toggle224翻转，禁用105/hide239设false；render163控制canvas.isHidden，隐藏保留entries。 |
| `CurtainPreviewScene` | var | `localWidth` | `private var localWidth: CGFloat?` | 13 | 初值nil；预览onResizeStep59–60夹72...420保存本地值；render167优先读取；重新enabled110/草稿cardWidth变化119归nil，不写CurtainPref或草稿。 |
| `CurtainPreviewScene` | var | `reduceMotion` | `private var reduceMotion` | 14 | 初值false；update96取宿主辅助功能值，canvas97同时同步；render191只有animate且未降动态才reload带动效，保留原辅助功能语义。 |
| `CurtainPreviewScene` | var | `hideTask` | `private var hideTask: Task<Void, Never>?` | 15 | 初值nil；scheduleHide230先cancel旧任务，values.duration>0才建Task@MainActor；sleep234 do/catch遇取消退出，成功hide235。toggle225/stop275取消；不新增任务状态。 |
| `CurtainPreviewScene` | var | `leaveTask` | `private var leaveTask: Task<Void, Never>?` | 16 | 初值nil；mouseExited268先cancel、269–272建800ms弱self Task@MainActor；mouseEntered257/stop276取消，sleep取消catch退出，完成hide只收起内容。 |
| `CurtainPreviewScene` | var | `sequence` | `private var sequence` | 17 | 初值0；首次enabled111复位、114从entries数量续；capture211和补卡123递增，sample143生成固定UUID/预览URL；整数不用来估算像素或内存。 |
| `CurtainPreviewScene` | var | `previousSize` | `private var previousSize` | 18 | 初值CGSize.zero；layout155比bounds.size，仅真实尺寸变化156覆盖后render157，避免每次needsLayout都重跑画布布局。无GeometryReader反馈写业务状态。 |

### 完整入口/取消/图像出口

- 实际直接宿主`Features/Settings/Panes/CurtainSettingsPane.swift`文件读取版`384a0351c3cf96cb96d49022031a38208cbf2b35`，只读完整CurtainPreview结构302–312（含3个桥接方法），该目录无另附AGENTS.md。makeNSView创建Scene，updateNSView传values/reduceMotion/reduceTransparency，dismantleNSView311调用scene.stop；场景viewDidMoveToWindow279–282在window=nil时同样stop。宿主业务/偏好提交仍归其他作者，本包不扩读其余执行体。
- 场景完整update91–140、layout149–159、render161–202、capture207–221、toggle222–228、scheduleHide229–237、hide238–244、tracking247–255/entered256–264/exited265–273、stop274–278已读。UI主线程更新/AppKit事件驱动，两个Task显式@MainActor并弱self，睡眠取消catch后返回；stop取消二者及动画。原Bool/Date/几何值没有detached发布；草稿关闭清entries并隐藏画布，正常收起保留预览条目。
- sample142–147只建值模型/固定预览URL，显式createdAt=1970-01-01，引用`Features/Capture/Pin/PinSettingsPreview.swift`版`43c907216dc2223ea7a5081d1c70c79bf3a98e32`的CapturePreviewImage.image6–27完整静态初始化体。该静态图由640×384 NSImage绘制后转CGImage，所有条目共享这一对象；本节仅补消费边，不在Pin队列提前重复计其stored键，也不执行生成。视图退出解除本地entries/cardViews引用，静态图沿原静态所有权保留。
- render沿CurtainLayout.metrics原完整919–943和Canvas.reload/updateLayout/layoutCards既有全文。viewport.contentSize变化后才按previousSize重排，滚动位置199–201恢复到constrainBoundsRect允许范围；本节不调整画布缩放、连续曲线、卡片/绳线几何或触控板。Canvas.cardViews持同一thumbnail，隐藏/stop只停动画而不是重建图像。

14个原stored证据完整，建议REVIEWED_OK，新增确定源码缺陷0，业务源码diff=0。真实预览缩放/键盘/hover/辅助功能与关闭交互沿原实机TODO；此节和该Swift停写。两Annotation修复包5237–5546及Curtain排序FIXED包5652–5810继续保持稳定，Plato唯一资料/Git/编译。下一相邻文件CurtainWindow原61 stored：前面只读过metrics/卡片初始化/Canvas布局/Panel及deinit必要边，后续只补未闭合字段和执行体。

## CurtainWindow：61个原stored声明（几何/卡片/画布/持图与滚轮收尾稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/Curtain/CurtainWindow.swift`读取版`aa718350640a2baf4c2605874e8263f10639e3c2`，本文件工作区diff=0。前13/14键包已读1–85、120–207、466–480、909–1090、1221–1247作为必要消费者；本节只补85–119、208–465、480–908、1091–1220未闭合字段/执行体，完整文件所有区段现均有实际读取。ropeTilt/style/loadPoints/geometry等有观察体字段不混入本61个原stored键。

共同原字段module=Capture、file=Features/Capture/Curtain/CurtainWindow.swift、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原CSV实际阅读版`247e26c5cbb367f8b1f2a1b499433de524010751`。以下原has_body0/property_kind=stored/accessors空/lines0、NOT_REVIEWED/reviewed_revision空。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与覆盖/退出 |
| --- | --- | --- | --- | ---: | --- |
| `CurtainMetrics` | let | `ropeHeightBase` | `static let ropeHeightBase: CGFloat` | 24 | 初值CGFloat28；ropeHeight45按scale输出，控制器/预览总高、Canvas绳区frame1044–1045消费。 |
| `CurtainMetrics` | let | `ropeInsetBase` | `static let ropeInsetBase: CGFloat` | 26 | 初值CGFloat12；ropeInset46按scale输出，Canvas.geometry1042与Rope.currentGeometry743定绳线顶点。 |
| `CurtainMetrics` | let | `sagRatio` | `static let sagRatio: CGFloat` | 28 | 初值CGFloat0.018；Geometry.init89乘有效width，sagMax钳上限，y/slope与绘制共用。 |
| `CurtainMetrics` | let | `sagMaxBase` | `static let sagMaxBase: CGFloat` | 30 | 初值CGFloat28；sagMax47按scale放大，Geometry.init89–90消费。 |
| `CurtainMetrics` | let | `ropeEndInsetBase` | `static let ropeEndInsetBase: CGFloat` | 32 | 初值CGFloat5；ropeEndInset48最少3点，Rope.ropePath803和drawKnots817共用端点留白。 |
| `CurtainMetrics` | let | `gapBase` | `static let gapBase: CGFloat` | 34 | 初值CGFloat16；gap49按scale，Controller.contentSize、Scene.render、Canvas.layoutCards1029、Layout.metrics929消费。 |
| `CurtainMetrics` | let | `paddingBase` | `static let paddingBase: CGFloat` | 36 | 初值CGFloat22；padding50按scale，共同总宽/居中排布和Layout.metrics使用。 |
| `CurtainMetrics` | let | `clipHeightBase` | `static let clipHeightBase: CGFloat` | 38 | 初值CGFloat20；clipHeight51按scale，Card.init187/update212/clipHeight178及Canvas尺寸1031消费。 |
| `CurtainMetrics` | let | `cardRadiusMin` | `static let cardRadiusMin: CGFloat` | 40 | 初值CGFloat8；cornerRadius61作为缩放后的下限，Card.draw235消费。 |
| `CurtainMetrics` | let | `cardRadiusMax` | `static let cardRadiusMax: CGFloat` | 41 | 初值CGFloat25；cornerRadius61缩放上限，与min共同夹cardWidth*0.16；无图片缓存。 |
| `CurtainMetrics` | let | `bottomInsetBase` | `static let bottomInsetBase: CGFloat` | 43 | 初值CGFloat12；bottomInset52按scale，正式/预览总高与Layout.metrics942消费。 |
| `CurtainRopeGeometry` | let | `width` | `let width: CGFloat` | 78 | init86保存max(width,1)；t94归一化x，slope106分母，Rope.path804和取样895消费。 |
| `CurtainRopeGeometry` | let | `y` | `let y: CGFloat` | 80 | init87保存ropeTop；y(atX:)100和Rope.path806–809/knots819取基线。 |
| `CurtainRopeGeometry` | let | `sag` | `let sag: CGFloat` | 81 | init89–90=min有效width*0.018与sagMax(scale)；y100/slope106/path808–809共用。 |
| `CurtainRopeGeometry` | let | `scale` | `let scale: CGFloat` | 83 | init88保存max(scale,0.5)；sag上限、Rope.draw751/路径/装饰及Card布局用同一几何值。 |
| `CurtainCardView` | let | `pasteboardQueue` | `private static let pasteboardQueue` | 131 | 初值既有串行userInitiated队列com.sxyq.frsetnext.curtain-pasteboard；copyToPasteboard626–647后台读取原文件Data后main发布，只捕获fileURL/结果，不强持card或thumbnail。 |
| `CurtainCardView` | let | `item` | `let item: CurtainItem` | 134 | init181保存传入CurtainItem；copy/save/pin/remove/menu/拖拽均用该固定值，文件URL供实际动作，不保存原图对象。 |
| `CurtainCardView` | var | `cardSize` | `private(set) var cardSize: CGSize` | 136 | init182保存，update209原地覆盖；draw236–239/按钮布局489–507/拖拽653/snapshot663消费，保持Live路径不重建card。 |
| `CurtainCardView` | var | `railScale` | `private(set) var railScale: CGFloat` | 137 | init183保存，update210覆盖；clipHeight178、drawClip333与layoutButtons490按比例使用。 |
| `CurtainCardView` | let | `thumbnail` | `private let thumbnail: CGImage?` | 138 | init184保存构造传入可选CGImage，无额外解码；draw255–273直接绘制，snapshot659–661用同对象构造NSImage；reload移旧card解除其引用。 |
| `CurtainCardView` | var | `tracking` | `private var tracking: NSTrackingArea?` | 139 | 初值nil；updateTrackingAreas370先移旧area，371–375新建并保存，随view树退出；不持像素。 |
| `CurtainCardView` | var | `hovered` | `private var hovered` | 140 | 初值false；mouseEntered380置true/Exited391置false；draw296–314、startSway409及按钮显示消费。 |
| `CurtainCardView` | var | `mouseDownPoint` | `private var mouseDownPoint: NSPoint?` | 141 | 初值nil；mouseDown548保存视图点，Dragged569–570算4点拖动阈值，mouseUp577 defer归nil。 |
| `CurtainCardView` | var | `didStartDrag` | `private var didStartDrag` | 142 | 初值false；mouseDown549重置，Dragged571置true仅起拖一次，mouseUp585阻止拖后再复制。 |
| `CurtainCardView` | var | `resizeMode` | `private var resizeMode` | 144 | 初值false；mouseDown552取command状态，Dragged562走缩放，mouseUp578 defer弹cursor并复false，580–583触发原resizeEnd。 |
| `CurtainCardView` | var | `lastResizeScreenX` | `private var lastResizeScreenX: CGFloat` | 148 | 初值CGFloat0；mouseDown553取屏幕x，Dragged563–565差分/覆盖；沿屏幕坐标避免窗口变宽反馈。 |
| `CurtainCardView` | var | `isLiveResizing` | `private(set) var isLiveResizing` | 150 | 初值false；update211同步live参数，draw269决定low/high插值；结束由非live reload新card或update恢复原显示。 |
| `CurtainCardView` | var | `swayPhase` | `var swayPhase: Double` | 157 | 初值Double0；Canvas.layoutCards1063按index*0.618赋值；startSway418/422调整原动画相位/周期。 |
| `CurtainCardView` | var | `animatesIdleSway` | `var animatesIdleSway` | 158 | 初值true；Canvas1064从宿主同步，Scene初始化把Canvas设false；startSway409决定是否建原微摆动画。 |
| `CurtainCardView` | let | `closeButton` | `private let closeButton` | 160 | 初值NSButton(.zero)；setupButtons481配置removeTapped，layoutButtons494–496按cardSize放，setButtonsHidden/refreshAccessibility统一更新。 |
| `CurtainCardView` | let | `saveButton` | `private let saveButton` | 161 | 初值NSButton(.zero)；setupButtons482配置saveTapped，layoutButtons497–499定位，回调消费固定item。 |
| `CurtainCardView` | let | `pinButton` | `private let pinButton` | 162 | 初值NSButton(.zero)；setupButtons483配置pinTapped，layoutButtons500–502定位，回调消费固定item。 |
| `CurtainCardView` | var | `onRemove` | `var onRemove: ((CurtainItem) -> Void)?` | 164 | 初值nil；Canvas1055弱转到Canvas.onRemove，527调用；正式Controller弱remove，Scene弱删本地entries。 |
| `CurtainCardView` | var | `onSave` | `var onSave: ((CurtainItem) -> Void)?` | 165 | 初值nil；Canvas1056弱转发，528调用；正式Controller.saveAs文件路径，Scene反馈演示不落盘。 |
| `CurtainCardView` | var | `onPin` | `var onPin: ((CurtainItem) -> Void)?` | 166 | 初值nil；Canvas1057弱转发，529调用；正式ScreenshotManager.pin(url:)链复用，Scene反馈演示。 |
| `CurtainCardView` | var | `onCopy` | `var onCopy: ((CurtainItem) -> Void)?` | 168 | 初值nil；Canvas1060按宿主注入；copyToPasteboard624存在则转发并return，正式默认走后台文件Data复制，Scene弱反馈。 |
| `CurtainCardView` | var | `onDrag` | `var onDrag: ((CurtainItem) -> Void)?` | 169 | 初值nil；Canvas1061注入，beginDrag651存在则转发并return；默认NSURL拖拽配snapshot，无原图文件解码。 |
| `CurtainCardView` | var | `onReveal` | `var onReveal: ((CurtainItem) -> Void)?` | 170 | 初值nil；Canvas1062注入，revealInFinder698优先回调；正式默认按item.fileURL显示，Scene弱反馈。 |
| `CurtainCardView` | var | `reduceMotion` | `var reduceMotion` | 171 | 初值NSWorkspace当前降低动态设置；Canvas1071同步，mouseEntered386/startSway409/refreshAccessibility535抑制原动态并清动画。 |
| `CurtainCardView` | var | `reduceTransparency` | `var reduceTransparency` | 172 | 初值NSWorkspace降低透明度；Canvas1072同步，configure516与refreshAccessibility533把按钮底alpha选1或0.55。 |
| `CurtainCardView` | var | `onResizeStep` | `var onResizeStep: ((CGFloat) -> Void)?` | 174 | 初值nil；Canvas1058弱转发，command drag566、scroll597、菜单zoom686/691触发既有宿主resizeStep。 |
| `CurtainCardView` | var | `onResizeEnd` | `var onResizeEnd: (() -> Void)?` | 176 | 初值nil；Canvas1059弱转发，mouseUp581/菜单zoom687/692直接调用，scroll608弱work防抖后触发。 |
| `CurtainCardView` | var | `orderObservers` | `private var orderObservers: [NSObjectProtocol]` | 436 | 初值[]；viewDidMoveToWindow440–441先remove旧token；456–458按当前window添4个main队列弱self观察。deinit473逐个移除，syncSwayVisibility463–470按可见性停/启动画。 |
| `CurtainCardView` | let | `swayKey` | `private static let swayKey` | 476 | 初值字符串curtain.sway；startSway411/424查/加、stopSway428移除同一个动画key，无新增图像。 |
| `CurtainCardView` | var | `scrollResizeEndWork` | `private var scrollResizeEndWork: DispatchWorkItem?` | 604 | 初值nil；scheduleScrollResizeEnd607取消旧work，608–610弱self排main350ms；cancel618–619 cancel/归nil，新mouseDown547及view移出444调用。 |
| `CurtainLayout` | let | `absMinCardWidth` | `static let absMinCardWidth: CGFloat` | 917 | 初值CGFloat36；metrics935–938在fit不足72时用原绝对下限，保留原两轮几何计算，不改连续挤压。 |
| `CurtainCanvasView` | let | `rope` | `private let rope` | 948 | 初值CurtainRopeView()；init970入树，reload997换style，layoutCards1044–1046/1089赋frame/geometry/loadPoints；只有几何/颜色绘制。 |
| `CurtainCanvasView` | var | `cardViews` | `private var cardViews: [CurtainCardView]` | 949 | 初值[]；reload995逐个移旧view/996清；layoutCards1053–1066只在需新卡时构造并append，updateLayout1012–1019比数量/UUID后复用；关闭视图树或重载解除旧引用。 |
| `CurtainCanvasView` | var | `animatesIdleSway` | `var animatesIdleSway` | 950 | 初值true；Scene.init28设false，layoutCards1064拷给card；stopAnimations976–981把现卡降动态并移所有动画。 |
| `CurtainCanvasView` | var | `onRemove` | `var onRemove: ((CurtainItem) -> Void)?` | 952 | 初值nil；Controller.ensurePanel173/Scene.init51弱注入，Canvas1055再弱转到card.removeTapped；无循环强持截图。 |
| `CurtainCanvasView` | var | `onSave` | `var onSave: ((CurtainItem) -> Void)?` | 953 | 初值nil；Controller.ensurePanel174静态saveAs/Scene.init49弱反馈，Canvas1056分发。 |
| `CurtainCanvasView` | var | `onPin` | `var onPin: ((CurtainItem) -> Void)?` | 954 | 初值nil；Controller.ensurePanel175静态pin/Scene.init50弱反馈，Canvas1057分发。 |
| `CurtainCanvasView` | var | `onCopy` | `var onCopy: ((CurtainItem) -> Void)?` | 956 | 初值nil；Scene.init46弱反馈；Canvas1060注入每个新card，正式保持nil走原文件复制。 |
| `CurtainCanvasView` | var | `onDrag` | `var onDrag: ((CurtainItem) -> Void)?` | 957 | 初值nil；Scene.init47弱反馈；Canvas1061注入新card，正式nil走NSURL拖拽。 |
| `CurtainCanvasView` | var | `onReveal` | `var onReveal: ((CurtainItem) -> Void)?` | 958 | 初值nil；Scene.init48弱反馈；Canvas1062注入新card，正式nil走已有Finder路径。 |
| `CurtainCanvasView` | var | `reduceMotion` | `var reduceMotion` | 959 | 初值NSWorkspace当前设置；Scene.update97写，layoutCards1071/1081用于card和落入动画；Canvas.stopAnimations清原动画。 |
| `CurtainCanvasView` | var | `reduceTransparency` | `var reduceTransparency` | 960 | 初值NSWorkspace当前设置；Scene.update98写，layoutCards1072/1073同步card并refreshAccessibility。 |
| `CurtainCanvasView` | var | `onResizeStep` | `var onResizeStep: ((CGFloat) -> Void)?` | 962 | 初值nil；Controller.ensurePanel176或Scene.init57弱注入，空白command drag1115/scroll1135直接触发，card经1058弱转发。 |
| `CurtainCanvasView` | var | `onResizeEnd` | `var onResizeEnd: (() -> Void)?` | 963 | 初值nil；Controller.ensurePanel177或Scene.init64弱注入，mouseUp1125/scroll1144触发，card经1059转发。 |
| `CurtainCanvasView` | var | `canvasResizeLastScreenX` | `private var canvasResizeLastScreenX: CGFloat?` | 1094 | 初值nil；command mouseDown1103置屏幕x，Dragged1113–1114差分/覆盖，mouseUp1123归nil并pop原cursor，再resizeEnd1125。 |
| `CurtainCanvasView` | var | `scrollResizeEndWork` | `private var scrollResizeEndWork: DispatchWorkItem?` | 1140 | 初值nil；scheduleScrollResizeEnd1143取消旧项后1144–1146弱self排main350ms；cancel1151–1152 cancel/归nil，mouseDown1098和window=nil1158调用。 |

### 完整直接链与释放边

- Controller.ensurePanel→CurtainCanvasView→Card.init，Controller.rebuild→Canvas.reload/updateLayout/layoutCards。原Controller实际读版0f00f957加本次5652–5810包+4/-3，除此仅复用5548–5650已读体；Scene预览实际版43c90721及桥接卸载见5812节。card.item只有文件URL/Date/CGSize/UUID，真正持图是controller.thumbnails和card.thumbnail；多个引用不计多个像素副本。
- `CurtainCardView.func update(cardSize: CGSize, railScale: CGFloat, live: Bool)`208–215只改几何，`override func draw(_ dirtyRect: NSRect)`219–318用现有thumbnail绘制到当前NSGraphicsContext，不创建整屏CGImage/重解原文件；`private func snapshot() -> NSImage`658–664包同一缩略图供原拖拽。原aspectFill、翻转补偿、插值与clip保持；真实绘制驻留和render server开销沿原量测TODO，不把源注释的性能句当本轮量测结果。
- `private func copyToPasteboard()`623–648捕获fileURL，在原串行pasteboardQueue读Data，main仅按该次Result成功或错误发布；无card/self/thumbnail强捕获，操作在用户已发起后按原流程完成，不加离窗取消。剪贴板内容在系统pasteboard生命周期存在；这些文件PNG字节不能按card引用数估算为多张解码整屏图。保存/钉图/定位/拖拽所需旧完整链复用原包。
- `override func viewDidMoveToWindow()`438–460与syncSwayVisibility463–470、deinit472–474已读；4类窗口通知回调均weak self/main，换窗口和析构移token，脱离窗口停摆并cancel滚轮350ms收尾。Canvas.viewDidMoveToWindow1155–1159也取消其独立work，两个work都弱self。mouseDown取消旧滚轮尾→屏幕x差分拖动→mouseUp提交原resizeEnd；scroll按precise标识选择0.6/2.0系数，保留原触控板行为。
- Canvas.reload先移除旧card并清数组；同数量/id的updateLayout仅复用几何，缩略图替换经Controller非live rebuild创建新card。Controller隐藏保留卡片/缩略图，dismissAll/删最后项清控制器窗口/画布根，reload和原视图退出解除card.thumbnail根；在途拖拽/剪贴板动作沿各自消费者生命周期，不另造资源清理通道。
- 原Geometry.init85–91/t93–95/y98–101/slope104–107/tilt112–116与Rope绘制747–902完整读到；帘线Geometry、Card倾角、绘制路径、装饰点均沿当前几何实现。本包只补字段真实消费，连续曲面/挤压/回弹/微摆与上下限保持。Layout.metrics919–943的两轮计算是有界几何，不含SwiftUI GeometryReader状态反馈或后台Task。

### 稳定交付

61个原stored声明建议REVIEWED_OK，新增确定源码问题0，业务源码diff=0；该Swift与本节停写。本目录本轮完成Controller13+Model9+Reveal11+SettingsPreview14+Window61=108个原stored证据；CURTAIN-ATTACH-ORDER已由独立5652节修复为FIXED（+4/-3），不重复生成旧包。两Annotation独立FIXED节保留，Plato统一共享资料/Git/编译。实际UI、性能与2GB原TODO/读取截止不变。

下一相邻Capture入口为History/CaptureHistoryStore.swift与CaptureHistoryView.swift：旧updateOCR/识码路径消费者已在原MD735/863/1161等节读齐，只补当前原表stored中真实未交字段；随后Capture余项→Recording，Monitor/Storage新归属已由主协调改给B，本代理按最新分工不再接Storage声明。当前无send_input接口，准确稳定节路径留本线程供主协调转Plato。

## AI_CHAT_MODEL_REFRESH_OVERLAP：刷新代次归属（FIXED；独立源码稳定包）

唯一业务文件`apps/FrsetNext/Sources/Features/AI/Views/AIChatView.swift`；实际文件阅读版`c7ec1f05574c5aed6d800495bd8b2f010747b59e`，改前工作区diff=0，主协调2026-12-04明确单文件作者后实施+8/-1。AI/Views及AI目录无新增AGENTS.md，适用上级规则与既有三Skill复用；CodeGraph定向refreshModels命中原130。依据B原包`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/reviewer-b-transferdock.json#ai_stored_delivery_handoff.source_findings[0]`，只提取该完整原因/键，不改B JSON。

### 完整原键、阅读身份与实际范围

原CSV定向读取版`5b4ec5823c209339b07464da318b498018c6d850`；共同module=AI、file=Features/AI/Views/AIChatView.swift、feature_id=AI、doc_path=docs/20-源码实现/Features/AI/模块说明.md。以下均为原实际产物身份，B的三个stored证据不重复计新增阅读；本次只修1函数并补其真实消费者。

| owner | kind | name | 原完整signature | has_body/property_kind/accessors | 原line+lines | 原status/reviewed_revision |
| --- | --- | --- | --- | --- | --- | --- |
| `AIChatViewModel` | var | `errorMessage` | `@Published public var errorMessage: String?` | 0/stored/空 | 83+0 | NOT_REVIEWED/空 |
| `AIChatViewModel` | var | `availableModels` | `@Published public var availableModels: [String]` | 0/stored/空 | 84+0 | NOT_REVIEWED/空 |
| `AIChatViewModel` | var | `isLoadingModels` | `@Published public var isLoadingModels: Bool` | 0/stored/空 | 85+0 | NOT_REVIEWED/空 |
| `AIChatViewModel` | func | `onAppear` | `public func onAppear()` | 1/空/空 | 104+25 | FIXED/20261128+wt |
| `AIChatViewModel` | func | `refreshModels` | `public func refreshModels() async` | 1/空/空 | 130+15 | REVIEWED_OK/70030300 |
| `AIChatViewModel` | func | `stop` | `public func stop()` | 1/空/空 | 173+4 | REVIEWED_OK/70030300 |
| `AIChatView` | var | `body` | `public var body: some View` | 1/computed/get | 291+13 | REVIEWED_OK/1289dc2c7feebd303b28a034d93cb2429c1239c8 |
| `AIChatView` | var | `header` | `private var header: some View` | 1/computed/get | 307+47 | REVIEWED_OK/1289dc2c7feebd303b28a034d93cb2429c1239c8 |

refreshModels完整签名保持`public func refreshModels() async`，原130–144共15行，现131–151共21行；本次状态FIXED，原70030300阅读版保留。新增同类私有状态`private var modelRefreshGeneration = 0`在92行，非旧原表键；身份由Plato正常生成器产物取得，不先杜撰原CSV键。该Int只在既有MainActor.run块递增/读取，不由provider或聊天streamTask读写。

### 改前完整函数

```swift
    public func refreshModels() async {
        await MainActor.run { isLoadingModels = true }
        do {
            let list = try await LLMResolver.shared.availableModels(forceRefresh: true)
            await MainActor.run {
                self.availableModels = list
                self.isLoadingModels = false
            }
        } catch {
            await MainActor.run {
                self.isLoadingModels = false
                self.errorMessage = "拉取模型列表失败：\(error.localizedDescription)"
            }
        }
    }
```

### 改后完整函数（一次回读后停写）

```swift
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
```

### 必要入口与消费者完整回读

```swift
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

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
    }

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
```

原读取行号到当前行号：onAppear104–128→105–129；stop173–176→180–183；body291–303→298–310；header307–353→314–360，自动刷新Task126→127、按钮Task324→331、列表319→326、loading341→348、错误消费296→303。构造器init原93–96只铺cachedModels，现94–97，沿本轮改前完整读取，不改加载时机。

### 真实异步/线程/退出归属

B原因仍在当前读取版成立：onAppear的配置条件成立会建Task，菜单每次点击也新建Task，两个refreshModels独立await可交错。已有stop只cancel streamTask用于聊天流；刷新没有原任务句柄，主View.body只有onAppear，原scope没有onDisappear刷新取消。复用原MainActor.run做唯一同步点：每次开始在同块递增modelRefreshGeneration并置loading=true，返回该次代号；成功和失败两个原发布块最先比代号，旧代退出该块，不能改availableModels/errorMessage/isLoadingModels。最新代完成才结束loading；连续刷新仍允许，在途provider请求沿原生命周期完成。

直接服务`Features/AI/Services/LLMResolver.swift`实际文件阅读版`bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f`，完整`public func availableModels(for kind: LLMProviderKind? = nil, forceRefresh: Bool = false) async throws -> [String]`100–114已读：开始选provider/target、await该provider.availableModels106、存原缓存107返回；失败沿原cache stale或throw。该服务没有可供本View刷新取消的已有task句柄，不复用聊天streamTask或改变provider/API/缓存。上述同项目MainActor代次发布沿原Curtain/Island已读实现方式，只围绕B已证实的重叠请求，没有新增排队/备用通道/通用状态层。

### 实际完整差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/AI/Views/AIChatView.swift b/apps/FrsetNext/Sources/Features/AI/Views/AIChatView.swift
index 891b63d8..7829fe46 100644
--- a/apps/FrsetNext/Sources/Features/AI/Views/AIChatView.swift
+++ b/apps/FrsetNext/Sources/Features/AI/Views/AIChatView.swift
@@ -89,6 +89,7 @@ public final class AIChatViewModel: ObservableObject {
     private var session: LLMChatSession?
     private var sessionLoadPending = false
     private var streamTask: Task<Void, Never>?
+    private var modelRefreshGeneration = 0
 
     public init() {
         // 首次进入时先把缓存模型铺上去，避免下拉空白
@@ -128,15 +129,21 @@ public final class AIChatViewModel: ObservableObject {
     }
 
     public func refreshModels() async {
-        await MainActor.run { isLoadingModels = true }
+        let generation = await MainActor.run {
+            modelRefreshGeneration += 1
+            isLoadingModels = true
+            return modelRefreshGeneration
+        }
         do {
             let list = try await LLMResolver.shared.availableModels(forceRefresh: true)
             await MainActor.run {
+                guard generation == self.modelRefreshGeneration else { return }
                 self.availableModels = list
                 self.isLoadingModels = false
             }
         } catch {
             await MainActor.run {
+                guard generation == self.modelRefreshGeneration else { return }
                 self.isLoadingModels = false
                 self.errorMessage = "拉取模型列表失败：\(error.localizedDescription)"
             }
```

### 稳定交付与停写

实际+8/-1、1个函数/1个私有代次声明；完整改后函数、onAppear/stop、View.body/header消费一次回读完成，该Swift现停写，状态FIXED。连续刷新先后完成/失败、loading展示及真实UI行为沿原实机TODO，编译由Plato统一串行。原MD仅追加此独立节，B JSON/共享CSV/docs/Git仍归各原作者；当前无send_input，主协调转本路径/行段给Plato。Curtain108声明与三个已交修复节继续保持稳定，接回Capture/History真实stored缺口；Recording归本代理，Monitor/Storage已转B。

## CaptureHistoryStore：26个原stored声明（历史值/标注快照/串行落盘稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/History/CaptureHistoryStore.swift`读取版`7ae562053943a2744860aa7b343aaafd252da70a`，工作区diff=0；目录无另附AGENTS.md。原updateOCR151–160已在735/863/1161节完整读，AnnotationStateSnapshot.encode52–64/decode66–84已在4938节读；复用它们的版本/行为，新增本26个stored初始化及直接消费者边。file=Features/Capture/History/CaptureHistoryStore.swift；共同原字段module=Capture、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；实际原表43行输出为本轮2577da工具结果，公共身份字段补读时CSV提交定位`2aef67fb0c1fe6a11e920e99f7579f541107dfef`，保持各次真实读取范围。下列均has_body0/property_kind=stored/accessors空/lines0、原NOT_REVIEWED/reviewed_revision空。原表没有本包已交稳定stored节，既有updateOCR/AnnotationSnapshot完整执行体证据不另计新函数数。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与退出 |
| --- | --- | --- | --- | ---: | --- |
| `CaptureHistoryItem` | let | `id` | `public let id: String` | 19 | 无字段默认值；item(from:)272取SQLite id，record133先造UUID字符串；ForEach/删除/cache key消费此身份。仅String，不含图像。 |
| `CaptureHistoryItem` | let | `path` | `public let path: String` | 20 | 无默认；item273取path，record134由输入url.path保存；url计算属性30、识码/复制/继续标注/定位及搜索SQL消费。 |
| `CaptureHistoryItem` | let | `thumbPath` | `public let thumbPath: String` | 21 | 无默认；item274取thumb_path；makeThumbnail成功返回独立缩略PNG路径，thumbnailURL31供列表优先加载，空路径由cell205选择原文件生成240px缩略图。 |
| `CaptureHistoryItem` | let | `createdAt` | `public let createdAt: Date` | 22 | 无默认；item275以数据库created_at转Date，record143在原串行入库段保存时间；SQL210倒序/旧项裁剪与cell230.relativeText消费。 |
| `CaptureHistoryItem` | let | `mode` | `public let mode: String` | 24 | 无默认；item276取mode；record132必传原CaptureMode/long标签，itemsLocked199–202筛选及cell220.modeTitle消费。 |
| `CaptureHistoryItem` | let | `width` | `public let width: Int` | 25 | 无默认；item277从row.int转换Int；record137读文件头w并143保存，cell226只作像素尺寸展示，不是解码对象。 |
| `CaptureHistoryItem` | let | `height` | `public let height: Int` | 26 | 无默认；item278取h；record137读文件头且143保存，cell226与width同用。 |
| `CaptureHistoryItem` | let | `ocrText` | `public let ocrText: String` | 27 | 无默认；item279取ocr_text，record初值SQL空串，旧已审updateOCR151–160按本次path更新；查询OCR LIKE与cell236–240摘录消费。 |
| `CaptureHistoryItem` | let | `annotationState` | `public let annotationState: String` | 28 | 无默认；item280取annotation_state，recordSQL空串，updateAnnotationState163–171按path保存JSON；VM.continueAnnotate把固定条目值交编辑器恢复。 |
| `Item` | var | `tool` | `var tool: String` | 39 | 无默认；encode55由Annotation.tool.rawValue保存，decode70按AnnotationTool(rawValue:)还原；无可识别tool时原compactMap丢该条。 |
| `Item` | var | `points` | `var points: [Double]` | 40 | 无默认；encode56把原像素CGPoint扁平为[Double]，decode71–76成对重建CGPoint；数组不持图。 |
| `Item` | var | `text` | `var text: String?` | 41 | 无默认；encode57取可选Annotation.text，decode77转回原Annotation；JSON值无异步持图。 |
| `Item` | var | `colorHex` | `var colorHex: String` | 42 | 无默认；encode57取Annotation.colorHex，decode78传回构造；保留原颜色字符串语义。 |
| `Item` | var | `lineWidth` | `var lineWidth: Double` | 43 | 无默认；encode58转Double，decode79转CGFloat，既有绘制与命中消费者见Annotation11键原包。 |
| `Item` | var | `blockSize` | `var blockSize: Double` | 44 | 无默认；encode58转Double，decode80转CGFloat，复用原马赛克/模糊参数消费。 |
| `Item` | var | `weight` | `var weight: Int` | 45 | 无默认；encode59保存Int，decode81传回Annotation，原0/1/2字重映射见4938节。 |
| `Item` | var | `wrapWidth` | `var wrapWidth: Double` | 46 | 无默认；encode59转Double，decode82转CGFloat；软换行/文字命中已读体复用，不改变Retina单位。 |
| `Item` | var | `shapeStyle` | `var shapeStyle: AnnotationShapeStyle?` | 47 | 无默认/可选；encode59保存当前样式，decode82为空时沿原.stroke恢复；历史兼容行为保持。 |
| `AnnotationStateSnapshot` | var | `items` | `var items: [Item]` | 49 | 无默认；encode53–60以annotations.map构造，JSONEncoder62编码；decode69遍历值数组恢复标注，原调用结束后局部快照退出。 |
| `AnnotationStateSnapshot` | var | `updatedAt` | `var updatedAt: Double` | 50 | 无默认；encode61保存Date.timeIntervalSince1970；Codable读写JSON，其值不参与decode重建Annotation、当前直接路径无另消费者。 |
| `CaptureHistoryStore` | let | `shared` | `public static let shared` | 90 | 初值CaptureHistoryStore()，private init102–126打开原独立库并建表/索引；单例供Capture落盘、VM与编辑器关闭写快照，沿应用生命周期保留。 |
| `CaptureHistoryStore` | let | `maxEntries` | `public static let maxEntries` | 93 | 初值500；pruneLocked237–251按overflow删最旧记录/对应缩略文件，items默认limit500和View.emptyState194展示原上限。 |
| `CaptureHistoryStore` | let | `db` | `private let db: SQLiteDatabase` | 95 | init105打开AppDirectories.base/capture-history.sqlite，打开失败走已有fallback110；后续record/updateOCR/updateAnnotationState/items/delete/prune均沿原queue串行入口。 |
| `CaptureHistoryStore` | let | `dir` | `private let dir` | 96 | 初值AppDirectories.sub(capture-history)；makeThumbnail297构造thumb-id.png，cleanOrphanThumbnails257–264读同目录只删thumb-前缀且无数据库引用项；没有原图像内存槽。 |
| `CaptureHistoryStore` | let | `queue` | `private let queue` | 97 | 初值DispatchQueue(label:com.frset.capture-history)；所有后续DB读写/生成缩略图与淘汰在此串行化，itemsAsync191回main发布，items182 sync保留非UI原入口。 |
| `CaptureHistoryStore` | let | `didChangeNotification` | `public static let didChangeNotification` | 100 | 初值Notification.Name(frset.captureHistory.changed)；record145/delete228/updateOCR旧完整体触发notifyChange306–310，main post；VM.init32–34的main观察弱self.reload消费。 |

### 完整调用/线程与像素范围

- `private init()`102–126、`public func record(url: URL, mode: String) -> String`132–148、`public func updateAnnotationState(path: String, json: String)`163–171、items181–183/itemsAsync186–193/itemsLocked196–214、delete216–230/pruneLocked235–252/cleanOrphanThumbnails255–266、item270–281/pixelSize284–290/makeThumbnail293–304/notifyChange306–310新增相邻体已读。共享DB对象初始化后沿原串行queue使用，异步结果仅itemsAsync的main completion191发布；本stored范围无长期CGImage/NSImage/Session字段。
- record接收URL/mode后立即返回id，queue内读头/生成thumb/INSERT/裁到500/发通知。makeThumbnail的原图cg、scaled、PNG Data只在该单次函数/queue闭包持有；最终持久的是thumb路径/PNG文件，不能把文件字节、同图引用和解码副本合并为内存值。ImageProcessor.cgImage/scaled/pngData旧完整执行体复用4152及原Capture包，不在本轮重复审读或改图像框架。
- 直接生产点只核对精确入口：ScreenshotManager.recordSavedCapture1089和saveStitchedResult1532调用record，模式/路径修复沿5652之前原包；AnnotationEditorController.windowWillClose2185–2196按sourcePath及非空annotations编码写入updateAnnotationState后清sourcePath/window，open(url:annotationState:)2019–2032 decode恢复。当前编辑器文件提交定位`5b4ec5823c209339b07464da318b498018c6d850`，上述两边本轮窄读、正文1行单位修复既有已交包保留；历史Store版未变。snapshot数组只保存工具/坐标/文字/几何/样式值，没有base图或画布对象。
- query结果经item(from:)构造新的CaptureHistoryItem值交HistoryVM；OCR目标路径旧修复及取消发布边复用原1161等稳定节。本次未重读ScreenshotManager完整体。notifyChange在main发通知；Annotation快照写入路径当前不post，此处记录真实生产边，不增加通知或另建同步通道。

26个原stored证据完整，建议REVIEWED_OK，新确定源码问题0，业务源码diff=0；此文件及本节停写。临时解码峰值、DB/文件耗时与真实窗口行为继续原NEEDS_MEASUREMENT，不并入2GB事故已确认范围。必要Query/缩略图/关窗消费者在下一17键节闭合。


## CaptureHistoryView：17个原stored声明（查询代次/缩略图任务/关窗持图稳定包）

实际文件`apps/FrsetNext/Sources/Features/Capture/History/CaptureHistoryView.swift`读取版`4764a1ec66dba63f5022966616dfed93debbcc8b`，工作区diff=0；完整相邻文件1–487实际读到。旧深链ocr475/477调用点与截图获取探针已有证据复用，未执行其existing_test/probe入口。file=Features/Capture/History/CaptureHistoryView.swift；共同原字段module=Capture、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；实际原表43行输出为本轮2577da工具结果，公共身份字段补读时CSV提交定位`2aef67fb0c1fe6a11e920e99f7579f541107dfef`，保持各次真实读取范围。下列均has_body0/property_kind=stored/accessors空/lines0、原NOT_REVIEWED/reviewed_revision空。原表没有本包已交稳定stored节，既有updateOCR/AnnotationSnapshot完整执行体证据不另计新函数数。

| owner | kind | name | 原完整signature | 原line | 初值、消费者与退出 |
| --- | --- | --- | --- | ---: | --- |
| `CaptureHistoryVM` | var | `items` | `@Published var items: [CaptureHistoryItem]` | 14 | 初值[]；reload49仅匹配reloadGeneration才替换，delete64按id删，clearOnDismiss59清；值项存路径/文本/几何，不含CGImage。View列表/缓存live set消费。 |
| `CaptureHistoryVM` | var | `query` | `@Published var query: String` | 15 | 初值空串；filterBar154 Binding写，submit156/清空159–160调用reload，clearOnDismiss57恢复空；itemsLocked203沿原trim构查询。 |
| `CaptureHistoryVM` | var | `modeFilter` | `@Published var modeFilter: String` | 16 | 初值all；Picker167 Binding写，onChange173 reload；clearOnDismiss58恢复all，itemsLocked199排除all条件。 |
| `CaptureHistoryVM` | let | `modeOptions` | `static let modeOptions: [(value: String, title: String)]` | 19 | 初值8项all/area/full/window/ocr/pin/long/delayed及原标题；Picker168–170只作选择/标签，不创建截图或持图任务。 |
| `CaptureHistoryVM` | var | `reloadGeneration` | `private var reloadGeneration` | 40 | 初值0；reload45自增/46捕获，itemsAsync completion48比后发布；clearOnDismiss56自增使先前在途查询无效。DB查询本身仍在原串行队列完成。 |
| `CaptureHistoryView` | var | `vm` | `@ObservedObject private var vm: CaptureHistoryVM` | 93 | 无字段默认；init100默认CaptureHistoryVM()或Controller传固定vm317，101设ObservedObject；body/操作读取。实际窗口show342传同一控制器vm，不重复构模型。 |
| `CaptureHistoryView` | var | `thumbCache` | `@Stored private var thumbCache: [String: NSImage]` | 94 | 初值[:]；cacheThumbnail131按id保存NSImage，超120先trim再按字典key裁；items id变化126/删256清相应项，状态根随实际宿主退出解除，见下方@Stored边。 |
| `CaptureHistoryView` | let | `thumbCacheLimit` | `private static let thumbCacheLimit` | 98 | 初值120；cacheThumbnail132/134沿原上限裁缓存引用；并非全部LazyVGrid/系统渲染像素副本总上限，不据此估2GB。 |
| `CaptureHistoryView` | let | `columns` | `private let columns` | 104 | 初值单GridItem adaptive(minimum:132)/spacing10；LazyVGrid114消费，几何无异步任务。 |
| `CaptureHistoryThumbnail` | let | `url` | `let url: URL?` | 267 | 无默认/可选；cell205传thumbnailURL或原图url，body288.task(id:url)以URL控制重新加载；nil时loadThumbnail294直接返回。 |
| `CaptureHistoryThumbnail` | let | `cachedImage` | `let cachedImage: NSImage?` | 268 | 无默认/可选；cell206从父缓存取同一NSImage，body274–277显示；loadThumbnail293已有图则不解码，持有引用不记为第二张像素副本。 |
| `CaptureHistoryThumbnail` | let | `onLoaded` | `let onLoaded: (NSImage) -> Void` | 269 | 无默认；cell205–208闭包绑定item.id到父cacheThumbnail，loadThumbnail306先比Task.isCancelled、成功307–308把NSImage包装同CGImage后回调；取消旧URL任务不再写缓存。 |
| `CaptureHistoryWindowController` | let | `shared` | `public static let shared` | 315 | 初值CaptureHistoryWindowController()，private init323；动作条/Section/深链调用同一show；控制器单例沿应用生命保留。 |
| `CaptureHistoryWindowController` | var | `window` | `private var window: NSWindow?` | 316 | 初值nil；show348保存新窗口，已有327–332前置显示并reload。dismiss385–386 orderOut后归nil，windowWillClose391–394按身份移monitors/归nil；真实AppKit剩余引用退出时解除宿主树。 |
| `CaptureHistoryWindowController` | let | `vm` | `private let vm` | 317 | 初值CaptureHistoryVM()；控制器跨窗口复用，show330/rebuilt body.onAppear124刷新，dismiss387调用clearOnDismiss；红色关闭路径390–395不调用clearOnDismiss，模型值保持至后续reload/显式dismiss。 |
| `CaptureHistoryWindowController` | var | `outsideGlobal` | `private var outsideGlobal: Any?` | 320 | 初值nil；installOutsideMonitors354先移旧，再356注册鼠标global弱self.dismiss；remove376移句柄并378归nil，dismiss/真实关窗均调用。 |
| `CaptureHistoryWindowController` | var | `outsideLocal` | `private var outsideLocal: Any?` | 321 | 初值nil；install360注册local弱self，Esc363消费并dismiss，鼠标365–368只在frame外dismiss且返回原ev；remove377/379移并归nil。 |

### 完整入口/取消/缓存与关闭消费者

- 完整`CaptureHistoryVM.init()`30–35、reload42–51/clearOnDismiss54–60/delete62–65/continueAnnotate68–70/copy72–79/reveal81–87已读。初始化及通知发起异步Store.itemsAsync，main completion只认generation；清理使原在途completion失效，不取消DB队列本身。通知注册闭包weak self，固定controller.vm本身沿singleton保留；后续新通知仍可发新查询，这些items只有值字段，不持原图。
- `CaptureHistoryView.body`106–127/filterBar150–184/cell203–259/cacheThumbnail130–137/trimThumbCache140–146完整：列表ID变化裁掉不在live set的缓存，用户删除先删模型条目再清该id；最多120是此字典保留引用规则。LazyVGrid当前单元、NSImage/Image/SwiftUI任务可能持同一缩略对象，不能按槽数当实际像素副本数。GeometryReader272–287仅读宽度并固定高度88，不写业务布局状态。
- `CaptureHistoryThumbnail.private func loadThumbnail() async`292–309完整@MainActor；既有.task(id:url)开始后台utility detached，ImageIO从传入URL以maxPixel240/带transform/立即缓存选项造缩略图，await后306判断父Task取消，再包装NSImage调用onLoaded。URL变化或视图取消会阻止旧结果发布；独立detached同步解码本身仍完成，其CGImage由本次局部和成功消费者持有，不新建取消层。原图可能作为URL输入，交给缓存的是解码出的240px缩略图。
- `CaptureHistoryWindowController.public func show()`326–350、installOutsideMonitors353–373/remove375–380/dismiss383–388/`public func windowWillClose(_ notification: Notification)`390–395完整；show新宿主传相同vm，dismiss移两个monitor、orderOut/清window并clearOnDismiss；红色关窗清window/monitor而保持vm原字段值，下一show与body.onAppear再reload。窗外/ESC与标题栏原差异如表，未将其重新定义为业务缺陷。
- @Stored缓存实际支撑窄读`Core/Runtime/StateCompat.swift`15–36，文件实际阅读版`bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f`：StoredBox.@Published value，Stored使用@StateObject保存box，wrappedValue覆盖同一box.value。该依赖目录无另附AGENTS.md；本包只补实际所有权边，不计入其他作者stored队列。父缓存清对应key后解除该槽，整个view宿主实际结束时解除状态根；不把window=nil写成即时回收全部AppKit/SwiftUI像素。
- 复制使用ImageProcessor按当前item.url取原图→ScreenshotManager.copyToPasteboard旧完整链；继续标注传该条目annotationState/URL进入既有编辑器图像所有者，生命周期沿4938及后续Annotation包。历史窗自身存缩略图/路径，未把历史数组持有说成整屏图像重复拷贝。

17个原stored建议REVIEWED_OK，新增确定源码问题0，业务源码diff=0；本文件与本节停写。两History文件合计43键为新增原声明证据，旧执行体/教程/持图/二维码/长图包复用。真实取消时解码驻留、窗口关闭后的最终引用释放及滚动行为沿原实机TODO。AI_CHAT_MODEL_REFRESH_OVERLAP的5927–6146源码FIXED节/实际+8/-1与Curtain5652–5810实际+4/-3继续稳定，Plato唯一CSV/docs/Git/统一编译作者；当前无send_input，主协调转本节准确路径给Plato，后续回Capture其他真实未交stored→Recording。

## Pin：钉图菜单/预览/正式窗口持有链（124个原stored声明增量）

Capture/Pin目录无另附AGENTS.md；完整原表键限定Capture/Pin三个文件，原CSV定向读取版`2aef67fb0c1fe6a11e920e99f7579f541107dfef`。共同身份module=Capture、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md。代码阅读基点按文件分别列；各文件读取时工作树diff=0。既有PinWindow内REVIEWED_OK的PinImageView.image、PinnedScreenshotManager.shared/windows/monitor/activeWindow/hasHidden/lastImage沿原Pin7完整包复用，不重计本次83键。

### PinChrome：28个原stored声明

实际文件`apps/FrsetNext/Sources/Features/Capture/Pin/PinChrome.swift`读取版`9d3562c2a9bd0c3171ce0263146e1b70ca59ad72`，阅读时工作区相对HEAD差异0；实际连续读段1–516。

- `PinBubbleModel` / let / `title` / `let title: String` / 原行21：init(model:)40–43接收标题；PinToolbarView悬停/PinCloseButton/排障probe构造短文案后传入；退出随panel内容视图换替。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleModel` / let / `shortcut` / `let shortcut: String` / 原行22：init40–43随模型保存；A/C/M/0/Esc提示由按钮及probe生产，不持有截图。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleModel` / let / `usage` / `let usage: String` / 原行23：init40–43保存辅助说明；draw79–103绘文字，仅字符串值。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `model` / `private let model: PinBubbleModel` / 原行28：let在init40保存单一模型；draw读取；PinBubblePanel.show每次新建view并替换contentView130，关闭hide只orderOut，下一次show替换旧View。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `titleFont` / `static let titleFont` / 原行30：静态NSFont11.5 medium，measure/draw复用，无逐窗图片存储。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `badgeFont` / `static let badgeFont` / 原行31：静态等宽9.5 semibold，badgeWidth/measure/draw复用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `usageFont` / `static let usageFont` / 原行32：静态10号字体，measure/draw复用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `hPad` / `private static let hPad: CGFloat` / 原行34：静态9pt，measure64、draw80/87、badge布局使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `vPad` / `private static let vPad: CGFloat` / 原行35：静态6pt，measure65、draw80/85使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `badgeH` / `private static let badgeH: CGFloat` / 原行36：静态14pt，draw95按钮徽标使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubbleView` / let / `gap` / `private static let gap: CGFloat` / 原行37：静态6pt，measure64及title徽标横间距使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinBubblePanel` / var / `isShowing` / `private var isShowing` / 原行123：初值false；show145/149设true，hide168–177动画完成orderOut后仍false；重复show刷新contentView/位置但复用面板。面板内容仅短文案，无截图。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / let / `width` / `static let width: CGFloat` / 原行197：静态236pt；PinMenuPanel.init407/layoutPanel505及reload489保持统一宽。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / let / `rowHeight` / `static let rowHeight: CGFloat` / 原行198：静态30pt；height258与reload/rowIndex277、draw311逐行共用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / let / `pad` / `static let pad: CGFloat` / 原行199：静态6pt；height258、hit测试275与draw边界311共用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / var / `rows` / `private var rows: [(entry: PinMenuEntry?, title: String, image: NSImage?, detail: String?, isBack: Bool)]` / 原行201：初值[]；setEntries228–255按当前stack entries重建条目与系统符号着色NSImage；鼠标draw复用。panel是宿主每图长期子对象，hide仅orderOut保留列表图标/条目直到重载或宿主退出；内容不含截图。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / var / `hovered` / `private var hovered` / 原行202：初值-1；mouseMoved281–284 / mouseExited286–288更新，draw310–316只绘当前悬停底色。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / var / `tracking` / `private var tracking: NSTrackingArea?` / 原行203：初值nil；updateTrackingAreas264–272移旧区并设新区，视图树退场随view结束。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / var / `onPick` / `var onPick: ((String) -> Void)?` / 原行205：初值nil；PinMenuPanel.init417–420装弱self闭包，再转发面板onPick并dismiss；仅菜单动作id。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / var / `onPush` / `var onPush: ((String, String, [PinMenuEntry]) -> Void)?` / 原行206：初值nil；init421–425弱self追加子菜单stack并reload(push:true)。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / var / `onBack` / `var onBack: (() -> Void)?` / 原行207：初值nil；init426–430弱self回退stack并reload(push:false)。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / let / `titleFont` / `static let titleFont` / 原行209：静态系统12号，用draw标题属性。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuView` / let / `detailFont` / `static let detailFont` / 原行210：静态系统11号，用draw细节文案。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuPanel` / let / `listView` / `private let listView` / 原行397：init397创建唯一PinMenuView，431设contentView；reload更新entries/frame；面板随所属PinnedScreenshotContentView/窗口退出。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuPanel` / var / `stack` / `private var stack: [(title: String, entries: [PinMenuEntry])]` / 原行398：初值[]；present449替换成根菜单，push423 append，back428 removeLast；reload取last渲染。仅有限菜单枚举和值，无图像/网络任务。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuPanel` / var / `onPick` / `var onPick: ((String) -> Void)?` / 原行400：初值nil；PinnedScreenshotContentView.init794接弱self handleMenuPick；点击由listView回调。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuPanel` / var / `ownerWindow` / `weak var ownerWindow: NSWindow?` / 原行402：weak NSWindow；showMore/rightClick设置；dismiss480仅重获焦点，不延长钉图窗寿命。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinMenuPanel` / var / `shownGeneration` / `private var shownGeneration` / 原行404：初值0；present448递增，dismiss473捕获，动画回调478只对当前呈现orderOut；不承载图像。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。

### PinSettingsPreview：13个原stored声明

实际文件`apps/FrsetNext/Sources/Features/Capture/Pin/PinSettingsPreview.swift`读取版`43c907216dc2223ea7a5081d1c70c79bf3a98e32`，阅读时工作区相对HEAD差异0；实际连续读段1–245。

- `PinPreviewScene` / let / `imageView` / `private let imageView: PinImageView` / 原行32：init48用CapturePreviewImage.image（单一静态640×384示意CGImage）创建PinImageView；preview场景引用同对象，不复制桌面图。场景存活时展示，dismantle313调用stop；场景释放才解除视图引用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / let / `toolbar` / `private let toolbar` / 原行33：init33一次构造并按interactive加树；布局152–154；NSView树随场景销毁。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / let / `closeButton` / `private let closeButton` / 原行34：init34；interactive时按布局放置，关闭回调只隐藏演示控件、并不清共享示意图；场景退出释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / let / `status` / `private let status` / 原行35：init35建空label，214反馈文字；仅文字，跟随Scene视图生命周期。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `bubble` / `private var bubble: PinBubbleView?` / 原行36：init nil；showBubble215–220先移旧再建当前短文案气泡；stop239清除，场景退树释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / let / `interactive` / `private let interactive: Bool` / 原行37：init必传保存；限制first responder、键鼠与演示控件创建；无图像所有权影响。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `pinAppearance` / `private var pinAppearance` / 原行38：初值defaults；update117–133覆盖，绘制/磁吸/缩放动作读；独立值快照而非图像。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `offset` / `private var offset` / 原行39：初值zero；方向键/拖动更新，layout140–144读取；纯NSPoint值。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `scale` / `private var scale: CGFloat` / 原行40：初值1；快捷键/setScale208/layout138与滚轮/pinch203–206修改，保持现有0.55–1.15交互。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `dragOrigin` / `private var dragOrigin: NSPoint?` / 原行41：初值nil；mouseDown191赋坐标，mouseDragged196读取；新拖动替换，不保留截图数据。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `dragOffset` / `private var dragOffset` / 原行42：初值zero；mouseDown192捕获偏移，dragged198消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `hideTask` / `private var hideTask: Task<Void, Never>?` / 原行43：初值nil；showChrome224–234取消旧后建weak-self MainActor延时任务；mouseExited183及stop237取消；无图像捕获，preview固定图依scene。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinPreviewScene` / var / `toolbarHovered` / `private var toolbarHovered` / 原行44：初值false；toolbar闭包75–78更新，hideTask229读取是否隐藏。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。

### PinWindow：83个原stored声明

实际文件`apps/FrsetNext/Sources/Features/Capture/Pin/PinWindow.swift`读取版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，阅读时工作区相对HEAD差异0；实际连续读段1–1680。已审的PinImageView.image和PinnedScreenshotManager六字段复用原Pin7包，不计本节；本节只纳入原CSV仍NOT_REVIEWED的83项。

- `PinStyle` / let / `keyBorderWidth` / `public static let keyBorderWidth` / 原行16：静态偏好键pin.window.border.width；getter默认1.5/setter夹0…6（24–28），PinAppearance.current读取；无图片。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinStyle` / let / `keyBorderColor` / `public static let keyBorderColor` / 原行17：静态键pin.window.border.color；getter默认auto/setter原值保存；PinAppearance.current和边框着色消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinStyle` / let / `keyCorner` / `public static let keyCorner` / 原行18：静态键pin.window.corner.radius；默认10/setter夹0…24；现有每窗appearance与圆角路径使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinStyle` / let / `keyShadow` / `public static let keyShadow` / 原行19：静态键pin.window.shadow；默认true，setter写Bool；窗口/预览投影消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinStyle` / let / `keyMagnet` / `public static let keyMagnet` / 原行20：静态键pin.window.auto.magnet；默认true；拖移/边缘吸附消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinStyle` / let / `keyOpacity` / `public static let keyOpacity` / 原行21：静态键pin.window.opacity；默认1.0/setter夹0.15…1；PinImageView绘制alpha使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinStyle` / let / `keyAutoHide` / `public static let keyAutoHide` / 原行22：静态键pin.window.chrome.autohide；默认2.5秒/setter夹0…10；钉图控制条Timer读取。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `borderWidth` / `public var borderWidth: Double` / 原行110：无默认；init118–127保存Double，current135–141源自PinStyle，menu选择写当前快照和全局setter；draw701–713描边。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `borderColorToken` / `public var borderColorToken: String` / 原行111：无默认；构造器保存auto/white/black/accent，current从偏好读取；边框私有computed转NSColor，preset及菜单修改。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `cornerRadius` / `public var cornerRadius: Double` / 原行112：无默认；构造器保存值，defaults129–132为10；PinImageView.draw681/683/705与窗口预览使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `shadow` / `public var shadow: Bool` / 原行113：无默认；defaults=true/current偏好；PinnedWindow.init1503与菜单改动1350–1352同步NSWindow.hasShadow。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `magnet` / `public var magnet: Bool` / 原行114：无默认；defaults/current偏好；PinMagnet在拖移路径消费并可在菜单切换。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `opacity` / `public var opacity: Double` / 原行115：无默认；defaults1/current偏好；菜单写本图及全局，PinImageView.draw696作为绘制透明度。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / var / `chromeAutoHide` / `public var chromeAutoHide: Double` / 原行116：无默认；defaults2.5/current偏好；PinnedScreenshotContentView.scheduleChromeHide889设Timer间隔。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinAppearance` / let / `defaults` / `public static let defaults` / 原行129：单一声明默认7项appearance数值；PinPreviewScene init及PinThumb预设读取，不包含图像像素。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinDragGripView` / var / `onDown` / `var onDown: ((NSEvent) -> Void)?` / 原行190：初值nil；PinToolbarView.init325弱self转发NSEvent，PinnedContent init770弱转beginWindowDrag。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinDragGripView` / var / `onDrag` / `var onDrag: ((NSEvent) -> Void)?` / 原行191：初值nil；PinToolbarView.init326转发，PinnedContent init771转continueWindowDrag。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinDragGripView` / var / `onHoverChange` / `var onHoverChange: ((Bool) -> Void)?` / 原行192：初值nil；toolbar init327–332构建短提示PinBubbleModel与grip.frame，内容视图仅接坐标/文案。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinDragGripView` / var / `hoverTracking` / `private var hoverTracking: NSTrackingArea?` / 原行193：初值nil；updateTrackingAreas199–207移旧/建新；view离树释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinIconButton` / var / `hovering` / `private var hovering` / 原行237：初值false；mouseEntered252–256/Exited258–262切换，draw264–270消费底色。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinIconButton` / var / `hoverTracking` / `private var hoverTracking: NSTrackingArea?` / 原行238：初值nil；updateTrackingAreas242–250先移旧再注册新，随按钮树退场。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinIconButton` / var / `onHoverChange` / `var onHoverChange: ((Bool) -> Void)?` / 原行240：初值nil；PinToolbarView.init357–367弱self/weak button回调，发短提示及按钮frame；不捕获view或截图。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `reduceTransparency` / `var reduceTransparency` / 原行276：初值取NSWorkspace accessibilityDisplayShouldReduceTransparency；draw436据值选alpha1或0.92，预览update120同步。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `height` / `static let height: CGFloat` / 原行279：静态38pt；PinToolbarView.intrinsicContentSize/fittingSize397–398及窗口布局使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `hPad` / `static let hPad: CGFloat` / 原行280：静态9pt；barWidth290–291和layout403控制胶囊留白。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `gripWidth` / `static let gripWidth: CGFloat` / 原行281：静态18pt；总宽和layout404确定拖柄占位。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `gapAfterGrip` / `static let gapAfterGrip: CGFloat` / 原行282：静态4pt；总宽291及layout405。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `button` / `static let button: CGFloat` / 原行283：静态32pt；总宽291及layout407–409每个动作键。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `gapBeforeZoom` / `static let gapBeforeZoom: CGFloat` / 原行284：静态4pt；总宽291及layout411。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `Metrics` / let / `zoomWidth` / `static let zoomWidth: CGFloat` / 原行285：静态44pt；总宽291及layout413缩放按钮。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onAnnotate` / `var onAnnotate: (() -> Void)?` / 原行294：初值nil；按钮selector472转发，PinnedContent.init766弱self接annotateClicked。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onCopy` / `var onCopy: (() -> Void)?` / 原行295：初值nil；selector473转发，PinnedContent.init767弱self接copyClicked。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onMore` / `var onMore: (() -> Void)?` / 原行296：初值nil；selector474转发，PinnedContent.init768接showMoreMenuFromToolbar。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onResetZoom` / `var onResetZoom: (() -> Void)?` / 原行297：初值nil；selector475转发，PinnedContent.init769 setScale(1)。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onGripDown` / `var onGripDown: ((NSEvent) -> Void)?` / 原行298：初值nil；grip.init325弱self转发，PinnedContent init770接拖动起点。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onGripDrag` / `var onGripDrag: ((NSEvent) -> Void)?` / 原行299：初值nil；grip.init326转发，PinnedContent init771接拖动增量。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onHoverChange` / `var onHoverChange: ((Bool) -> Void)?` / 原行301：初值nil；control条tracking428–429提供inside/outside，PinnedContent init772更新toolbarHovered以延后收起。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `onBubble` / `var onBubble: ((PinBubbleModel?, NSRect) -> Void)?` / 原行303：初值nil；grip/三个IconButton/zoom控件闭包转短模型和坐标；PinnedContent init774–777换算到view/屏幕后显示。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / let / `grip` / `private let grip` / 原行305：init305单对象；init325–332装拖动和悬停闭包，layout404赋框；图像动作不读该控件图像。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `iconButtons` / `private var iconButtons: [PinIconButton]` / 原行306：初值[]；init342–369创建三按钮并append，layout406–410按序摆放；panel/宿主视图销毁释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / let / `zoomButton` / `private let zoomButton` / 原行307：init307单对象，init372–386配置动作与回调；layout412–413定位，updateZoom443–447变文字。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `hoverTracking` / `private var hoverTracking: NSTrackingArea?` / 原行308：初值nil；updateTrackingAreas418–426替换NSTrackingArea，随toolbar退树。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinToolbarView` / var / `currentPercent` / `private var currentPercent` / 原行310：初值100；updateZoom443–446修改，缩放气泡/标题读取；整数不承载截图。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinTextButton` / var / `onHoverChange` / `var onHoverChange: ((Bool) -> Void)?` / 原行480：初值nil；mouseEntered494–498/Exited500–504反馈悬停；toolbar闭包生成说明文案。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinTextButton` / var / `hoverTracking` / `private var hoverTracking: NSTrackingArea?` / 原行481：初值nil；updateTrackingAreas484–492移旧后重建，按钮退树释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinTextButton` / var / `hovering` / `private var hovering` / 原行482：初值false；鼠标进出更新，draw506–513绘底色。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinCloseButton` / var / `onClick` / `var onClick: (() -> Void)?` / 原行518：初值nil；mouseUp553命中后触发；PinnedContent init782弱self接closeClicked，关闭菜单/panel并close window。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinCloseButton` / var / `onHoverChange` / `var onHoverChange: ((Bool) -> Void)?` / 原行519：初值nil；mouseEntered/Exited回调，PinnedContent init783–788生成关闭提示短文案。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinCloseButton` / var / `hovering` / `private var hovering` / 原行520：初值false；鼠标进出切换，draw555–578绘按钮状态。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinCloseButton` / var / `hoverTracking` / `private var hoverTracking: NSTrackingArea?` / 原行521：初值nil；updateTrackingAreas531–539先移旧后重建，关闭视图退树释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotScaleHUD` / let / `hudFont` / `private static let hudFont` / 原行586：静态等宽数字12 semibold；hudAttrs613和draw614–617显示缩放值。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotScaleHUD` / let / `hudAttrs` / `private static let hudAttrs: [NSAttributedString.Key: Any]` / 原行587：静态只含font/white foreground color；HUD draw613消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotScaleHUD` / var / `percentText` / `private var percentText: String` / 原行592：初值100%；update600–603写，draw614–617绘；不是图像像素数据。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinImageView` / var / `pinAppearance` / `var pinAppearance: PinAppearance` / 原行654：init662保存每窗外观，内容菜单变更后needsDisplay；color/radius/alpha/rotation绘图读取。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinImageView` / var / `rotationQuarter` / `var rotationQuarter` / 原行655：初值0；rotate/resetOrientation改变；draw691/693/695决定变换和宽高互换。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinImageView` / var / `flipH` / `var flipH` / 原行656：初值false；菜单toggle及reset写；draw692做水平变换，flattened在复制/标注导出时消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinImageView` / var / `flipV` / `var flipV` / 原行657：初值false；菜单toggle及reset写；draw692和flattened导出消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinImageView` / var / `autoBorderColor` / `private lazy var autoBorderColor` / 原行658：lazy；sampledBorderColor对原图一次绘32×32RGBA数组(71–78)，仅局部缓冲，缓存着色NSColor；不另留整屏像素副本。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `resizeBand` / `static let resizeBand: CGFloat` / 原行723：静态10pt；hitZone967–981八向边缘命中使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `minWindowWidth` / `static let minWindowWidth: CGFloat` / 原行724：静态50pt；resize框架约束1112–1120、applyZoom/ratio约束使用。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `smallModeWidthThreshold` / `static let smallModeWidthThreshold: CGFloat` / 原行725：静态200pt；isSmallMode802–804切隐藏控制条与简化拖动。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `smallModeHeightThreshold` / `static let smallModeHeightThreshold: CGFloat` / 原行726：静态60pt；同isSmallMode逻辑。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `scalePresets` / `static let scalePresets: [Int]` / 原行727：静态[200,150,100,50]；menuEntries1267–1270生成缩放子项。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `opacityPresets` / `static let opacityPresets: [Int]` / 原行728：静态[100,90,80,70,50,30]；menuEntries1276–1279生成透明度子项。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `preciseScrollDivisor` / `static let preciseScrollDivisor: CGFloat` / 原行729：静态3.5；zoomCore1155–1157把精确触控板delta转缩放百分比。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `regularScrollStep` / `static let regularScrollStep: CGFloat` / 原行730：静态12；zoomCore1157–1159鼠标滚轮步长。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `baseSize` / `private let baseSize: NSSize` / 原行733：init755从window初始frame尺寸保存，displayedBaseSize807旋转时换宽高；缩放比例基准。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `currentScale` / `private var currentScale: CGFloat` / 原行734：初值1；resize/zoom/rotate更新，toolbar percent/HUD/菜单读取；纯数值状态。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `onClose` / `var onClose: (() -> Void)?` / 原行736：初值nil；window.init1511装weak window闭包，close button调用；无强持有循环。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `dragStartWindowFrame` / `private var dragStartWindowFrame: NSRect?` / 原行738：初值nil；beginWindowDrag1068捕获，continueWindowDrag1079读并setFrame，mouseUp1129置nil。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `dragStartMouse` / `private var dragStartMouse: NSPoint?` / 原行739：初值nil；beginWindowDrag1070写屏幕点，drag消费，mouseUp归nil。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `activeZone` / `private var activeZone: HitZone?` / 原行740：初值nil；mouseDown1050–1065设body或hitZone，drag调整相应窗口边，mouseUp1132归nil。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `toolbar` / `private let toolbar` / 原行744：init744及755后addSubview778；show/hide和layoutChrome更新，窗口内容树拥有。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `closeButton` / `private let closeButton` / 原行745：init745/addSubview789；close动作/悬停说明/小尺寸始终可触达，树退场释放。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `scaleHUD` / `private let scaleHUD` / 原行746：init746/addSubview792；scale显示/计时隐藏，随内容树退场。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `bubblePanel` / `private let bubblePanel` / 原行748：init748；tooltip显示/隐藏，showBubble1232转换锚点；panel内容只有小文案，无截图。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `menuPanel` / `private let menuPanel` / 原行749：init749；右键/更多显示，ownerWindow弱；stack条目非图像，PinnedContent释放则面板拥有链随之结束。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `hudHideTimer` / `private var hudHideTimer: Timer?` / 原行750：初值nil；showHUD933–936先invalidate旧再排1.6秒弱self，回调隐藏HUD；与窗口关闭无强self捕获。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `chromeHideTimer` / `private var chromeHideTimer: Timer?` / 原行751：初值nil；scheduleChromeHide888–918复用fireDate且weak self；mouseDown/关闭/窗口释放由宿主生命周期，不持续任务。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `chromeVisible` / `private var chromeVisible` / 原行752：初值false；showChrome851写true/hideChrome873写false；动画completion weak self只隐藏当仍闭合的控件。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / var / `toolbarHovered` / `private var toolbarHovered` / 原行753：初值false；toolbar回调更新，Timer903用其决定续延。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `diagonalDownCursor` / `private static let diagonalDownCursor: NSCursor` / 原行941：静态NSCursor由glyph/小NSImage创建，resize游标962调用；20×20图标不是截屏。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。
- `PinnedScreenshotContentView` / let / `diagonalUpCursor` / `private static let diagonalUpCursor: NSCursor` / 原行942：静态NSCursor另一对角符号，resize游标963消费。 原属性身份：has_body=0、property_kind=stored、accessors=空、lines=0、status=NOT_REVIEWED、reviewed_revision=空。

### 源码调用与图像生命周期

- PinSettingsPreview.PinLivePreview.makeNSView创建scene，updateNSView将appearance/tint输入既有view.update，dismantleNSView调用stop。scene共享`CapturePreviewImage.image`静态640×384示意CGImage；每个预览PinImageView持同一对象，未新增截图获取或复制。hideTask仅弱捕获scene，stop取消延时项及动画/气泡。场景view树销毁时释放预览引用。
- 正式入口PinnedScreenshotManager.show(image:at:appearance:)建PinnedScreenshotWindow，contentView持PinnedScreenshotContentView.image；manager.windows数组持窗口直至windowDidClose移除；hideAll只隐藏，closeAll关闭并清窗口数组。lastImage有意保留最近一次图供repinLast，关闭所有窗口不清这单一最近图根；后续show替换。manager记录、window view及lastImage是同一CGImage的多引用，不按引用数乘算像素。
- 标注/复制分别在annotateClicked1443–1455、copyClicked1458–1473快照本次image和方向值后异步flatten。无旋转翻转则flatten直接返回原CGImage；有变换才以新CGContext绘出方向转换图。标注打开后由既有AnnotationEditorController持有该次输入；复制结果与PNG Data保留至既有pasteboard调用完成，任务结束后局部释放。此处短暂真实新像素缓冲不同于view/manager别名。
- PinStyle.sampledBorderColor仅在PinImageView.autoBorderColor首次使用时将输入图绘入32×32RGBA局部数组并缓存NSColor；局部data退出函数，未形成整屏副本槽。PinChrome NSImage只为菜单符号生成/着色并由rows持有到setEntries覆盖或宿主view释放，均非截图。
- PinBubblePanel.hide和PinMenuPanel.dismiss采用既有动画/代次；ownerWindow及回调为weak，不形成内容视图回环。面板隐藏期间菜单仍保留当前rows/stack，条目是固定菜单文案、少量SF符号及值；随所属PinnedScreenshotContentView/窗口最终退出释放。没有后台图像任务；Pinned截图HUD和chrome timer闭包weak self，1.6秒HUD / 外观设定的chrome时段触发，不强留窗口。
- PinImageView圆角裁绘、alpha、旋转/翻转仅在既有NSGraphicsContext上消费图像；resize命中区/窗口约束、触控板滚轮倍率与磁吸仍沿原逻辑。此包只补声明持有链，不改变连续曲面、缩放、挤压/回弹等已有交互。

### 结果

PinChrome28 + PinSettingsPreview13 + PinWindow83，共124个当前NOT_REVIEWED原stored键有完整初值、直接消费及关闭/覆盖出口；唯一已读REVIEWED_OK的7个PinWindow键排除并复用旧包。新增确定源码问题0，业务源码diff=0，三Swift和本节停写，建议124键REVIEWED_OK。窗口驻留、静态lastImage的有意一图保留和旋转复制瞬时开销分别记录，未据此归因现场2GB。原MD路径`work/capture-tutorial-ocr-state-c8d1b652.md`本节后续行段待Plato读取；无send_input接口，交主协调转Plato。接Capture原表下一真实未交完整文件；Recording归B、Monitor/Storage依最新归属不在本队列。

## OCR诊断入口与Refiner注册（8个原stored键）

当前原CSV实际身份：module=Capture、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md；读取版`2aef67fb0c1fe6a11e920e99f7579f541107dfef`。源码`OCRDiagnostics.swift`及`OCRRefiner.swift`均读取版`bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f`、对应工作区差异0。两文件完整执行体已读；OCR目录无单独AGENTS.md。

| 完整键身份 | 初值/使用与退出 |
|---|---|
| `OCRDiagnostics#let#sampleLines#static let sampleLines`（has_body=0/property_kind=stored/accessors空/line19/lines0/NOT_REVIEWED） | 三条固定中文诊断样本文字；`makeSample()`113–127排版到临时位图，runPipelineCheck25–60记录真值与两次识别结果。 |
| `OCRDiagnostics#let#urlTruth#private static let urlTruth`（has_body=0/property_kind=stored/accessors空/line65/lines0/NOT_REVIEWED） | 固定URL真值；`runSmallURLCheck()`91–101对合成图结果做规范化命中比较。 |
| `SystemOCRRefiner#let#id#public let id`（has_body=0/property_kind=stored/accessors空/line23/lines0/NOT_REVIEWED） | 实例固定字符串system；注册表按id匹配，UI设置沿OCR preference选取。 |
| `SystemOCRRefiner#let#displayName#public let displayName`（has_body=0/property_kind=stored/accessors空/line24/lines0/NOT_REVIEWED） | 固定“系统识别”显示名称；设置项展示，无图像/任务引用。 |
| `SystemOCRRefiner#let#summary#public let summary`（has_body=0/property_kind=stored/accessors空/line25/lines0/NOT_REVIEWED） | 固定策略说明；设置项展示，无图像/任务引用。 |
| `LocalOCRRefiner#let#id#public let id`（has_body=0/property_kind=stored/accessors空/line37/lines0/NOT_REVIEWED） | 实例固定local；注册表查找、偏好选择使用。 |
| `OCRRefinerRegistry#let#shared#public static let shared`（has_body=0/property_kind=stored/accessors空/line52/lines0/NOT_REVIEWED） | lazy单一注册表；OCRService.recognizeObservations在thorough分支于识别完成后读active，settings的refiner selector写AISettings偏好。 |
| `OCRRefinerRegistry#let#refiners#private let refiners: [OCRRefiner]`（has_body=0/property_kind=stored/accessors空/line54/lines0/NOT_REVIEWED） | init默认持有System/Local两个小对象，可由init参数替换；all/resolve/active读取。实例随shared存活，不捕获图像；Local执行转OCRService.refineWithPPOCR，子进程生命周期见已读OCR链。 |

诊断真实入口为`FrsetNextApp.handleOpenURL(_:) -> Void`的`ocr`路由，主线程分支调用`OCRDiagnostics.runPipelineCheck()`；该显式排障入口创建合成图并启动一次Task，先Vision fast、再thorough Refiner、延时1.5秒记录常驻内存，继而制作1600×900合成小字URL图并跑fast/thorough。静态样本/真值不持图；图片只由本次Task局部引用至异步流程结束。该诊断从未在本任务运行；未将它与用户现有2GB事件关联。

`OCRRefiner.swift`完整调用：System refine原样返回observations；Local refine同步转`OCRService.refineWithPPOCR(_:image:)`；注册表auto偏好按本地可用优先、否则System；显式id按注册对象选择，active每次读取当前AISettings偏好。两个对象及其元数据由静态注册表根持有，不附着CGImage。8键均有完整初始化和读取消费，新增确定源码缺陷0、业务源码差异0，建议状态REVIEWED_OK；此节与两Swift停写，Plato负责CSV/模块文档/Git与统一编译。当前运行工具无send_input，路径由主协调转Plato。后续继续OCR其余真实NOT_REVIEWED键，不运行诊断。

## OCRService算法配置/中间值/清洗正则（12个原stored键）

身份来自原CSV：module=Capture、feature_id=CAPTURE、doc_path=docs/20-源码实现/Features/Capture/模块说明.md，读取版`2aef67fb0c1fe6a11e920e99f7579f541107dfef`。完整文件`Features/Capture/OCR/OCRService.swift`实际阅读版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，工作区差异0；此前完整执行体已读，本次窄回查49–65、153–172、581–640和直接读取消费者。原Pin/Refiner章节停写。

| 完整键（owner#kind#name#signature）与原行 | 初值、消费与生命周期 |
|---|---|
| `OCRService#let#shared#public static let shared`，53；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 单例构造；CaptureModule.service locator及CaptureWorkflow、ScreenshotManager、ScreenshotOCRWindow、ScreenTranslator异步识别调用。实例随服务根存活；图片输入是每次调用参数/缓存解码结果，不由shared字段捕获。 |
| `OCRService#let#autoDetectKey#private static let autoDetectKey`，60；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | Preferences键`ocr.autoDetectLanguages`；autoDetectLanguages get/set与passVariants读取，影响每次recognize配置，不储存任务或图像。 |
| `OCRLine#let#text#let text: String`，157；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | runPass把Vision top candidate组装为局部OCRLine；多遍merge/cleanLine读取；识别数组回传后局部释放。 |
| `OCRLine#let#confidence#let confidence: Float`，158；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 同一候选置信分；anchor可信度、自适应增强与投票逻辑读取；仅本请求的临时值。 |
| `OCRLine#let#box#let box: CGRect`，159；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | Vision归一化框；排序、行合并及输出OCRTextObservation读取；纯几何值。 |
| `OCRVariant#let#autoDetect#let autoDetect: Bool`，165；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | passVariants按偏好创建值；runPass配置VNRecognizeTextRequest。 |
| `OCRVariant#let#languages#let languages: [String]?`，166；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 各遍语种顺序快照；runPass配置Vision；不捕获图像。 |
| `OCRVariant#let#correction#let correction: Bool`，167；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 每遍纠错选项；runPass设request设置。 |
| `OCRVariant#let#scale#let scale: Double`，170；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 相对源图的绝对倍率；runPass绘制临时放大图并立即执行Vision；临时Context/图像在本遍结束后释放。 |
| `OCRService#let#cleanSpaceRegex#private static let cleanSpaceRegex: NSRegularExpression?`，582；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 单次初始化CJK间空白正则，cleanLine589–595复用；仅静态模式对象。 |
| `OCRService#let#urlLeadJunkRegex#private static let urlLeadJunkRegex`，606；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 单次初始化行首杂符正则，sanitizeURL615–624匹配潜在图标前缀；字符串局部。 |
| `OCRService#let#urlLineRegex#private static let urlLineRegex`，607；has_body=0/stored/accessors空/lines0/NOT_REVIEWED | 单次初始化URL形状正则，isURLShaped636–640供sanitizeURL及首符号剥离判定复用。 |

调用顺序沿完整既有服务体：imageData入口经ScreenshotOCRDirectImageStore解码/复用CGImage，recognizeObservations(image:quality:)跑单遍或thorough多遍；OCRLine/OCRVariant只在该请求内承接候选与配置，完成后转OCRTextObservation/String；thorough可把同一CGImage同步交当前Refiner，Local转远端一次性helper，取消与图像出口沿OCR前序完整证据。cleanLine及sanitizeURL仅处理输出文本。静态共享实例、正则及算法结构体没有把调用图像存成额外根；该13键没有新发现的额外像素副本或确定缺陷。


本节12键完整执行体及直接消费者已复用既有OCRService全文证据并窄回行；代码建议REVIEWED_OK，业务源差异0，本节停写。当前稳定新增Pin124+OCRRefiner8+OCRService12=144键；等Plato导入原MD前不改原MD其他已关闭区段。此运行工具未暴露send_input；原MD路径由主协调转Plato。后续从原CSV继续OCR完整文件，不运行诊断入口。
## PP-OCR识别单例及一次性进程传输（17个原stored键）

原CSV完整键归Capture；PPOCROCR.swift阅读版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，PPOCROCREmote.swift同版，OCRHelper/main.swift与frset_ocr_onnx.m版`e7facb517cd3fc10a446030a855c7101454bc111`；这些Swift/C文件本次所读差异0。完整执行体已从此前原证据复用；本轮读回PPOCROCR 1–249、Remote 1–198、OCRHelper 1–114、C桥SessionDestroy/Run/Free。无OCR目录AGENTS。

| 完整键身份（owner#kind#name#signature） | 初值/线程/实际读取消费 |
|---|---|
| `PPOCROCR#let#shared#public static let shared` @25 | 一次性helper内共享实例；helper为唯一识别调用者。 |
| `Result#let#text#public let text: String` @29；`Result#let#confidence#public let confidence: Double` @30 | 识别文本/置信度值，在helper循环内打包为JSON；只回传文本和分值。 |
| `PPOCROCR#let#inputHeight#private static let inputHeight` @34；`PPOCROCR#let#maxInputWidth#private static let maxInputWidth` @37 | 识别预处理尺寸常量；makeInput创建逐行小型RGBA及CHW Float临时缓冲。 |
| `PPOCROCR#var#session#private var session: UnsafeMutableRawPointer?` @39；`PPOCROCR#var#creating#private var creating` @41；`PPOCROCR#var#dictionary#private var dictionary: [String]` @42；`PPOCROCR#var#loadError#private var loadError: String?` @43；`PPOCROCR#let#lock#private let lock` @44 | 锁保护会话懒加载、初始化标记、字典和错误；一次helper执行期间复用。成功会话无逐行销毁调用，随一次性helper退出整体释放；单次FSPPOCRRun结果由Swift defer调用FSPPOCRFree。 |
| `PPOCROCR#var#libraryPath#public var libraryPath: String?` @47；`PPOCROCR#var#modelPath#public var modelPath: String?` @48；`PPOCROCR#var#dictionaryPath#public var dictionaryPath: String?` @49 | helper main35–37在识别前注入参数；ensureSession98–128据此建会话并读字典。主App不持有此单例实例。 |
| `Result#let#text#let text: String` @23；`Result#let#confidence#let confidence: Double` @24 | Remote解析helper JSON后返回父进程，OCRService362–376按置信度决定是否替换Vision文本；不承载图像。 |
| `PipeResult#let#lock#private let lock` @31；`PipeResult#var#data#private var data` @32 | Remote123–130两个后台reader分别写stdout/stderr；recognize75–169等待进程/信号后读取。局部PipeResult只持输出Data到当前调用返回。 |

实际图像生命周期：Remote75–169的单次同步请求在系统临时目录创建UUID工作目录；writeRaw175–197把CGImage绘入像素数组，编码FOCR1并写frame.raw；父进程用Process启动一次helper，stdout/stderr后台并行读取，原取消轮询终止helper并waitUntilExit，defer删除工作目录。helper顶层62–71从raw复制出pixels并由CGDataProvider建整图，90–105逐行CGImage.cropping后同步recognize，crop每轮结束释放，整图与输入Data随helper结束释放。子进程已超时/取消时父端等其退出再删输入文件，返回路径不保留CGImage。无行时helper直接退出。

真实存在的瞬时重复像素：父端writeRaw在生成raw文件前短暂并存RGBA数组与FOCR1 Data；helper端contents(atPath:)的raw又经subdata产生一份pixels，直到子进程结束。此链每次只传当前一张图，旧子进程被wait后其内存归系统。当前没有现场时间/PID/进程内存指标把这些一次请求缓冲与12-03退出或约2GB时刻关联；不将其写成事故根因。

17键均有完整初始化、读取者和任务结束路径；新增确定源码缺陷0，源码差异0，建议REVIEWED_OK。仅实机需补helper实际启动/退出、单图峰值与约2GB事件时间对应字段；不在当前工具内触发、重跑或量测。此稳定节停写，原MD路径`work/capture-tutorial-ocr-state-c8d1b652.md`；Plato统一更新CSV/文档/Git及必要合并编译。当前无send_input接口，路径由主协调转Plato；后续继续原CSV中OCR剩余完整文件，不读已闭合执行体。

## ScreenTranslator排版参数/行布局（7个原stored键）

原CSV身份module=Capture、feature_id=CAPTURE、doc_path=`docs/20-源码实现/Features/Capture/模块说明.md`；`ScreenTranslator.swift`实际阅读版`480e0d15b11900b7b28d4487ecfe61471e3a4fc0`，当前差异0。本轮完整读取18–314，并读取ScreenshotManager/CaptureActionChain调用与渲染/钉图消费者。

| 完整键 | 实际初值/消费 |
|---|---|
| `ScreenTranslator#let#textInset#static let textInset: CGFloat` @23 | 3像素；render186向内收缩文本绘制区。 |
| `ScreenTranslator#let#fillOutset#static let fillOutset: CGFloat` @25 | 2像素；render181扩展背景遮盖框。 |
| `ScreenTranslator#let#maxBlockChars#static let maxBlockChars` @27 | 600；runAsync58对识别文本逐块截断。 |
| `ScreenTranslator#let#batchSize#static let batchSize` @29 | 24；translateBlocks113切分有序翻译批次。 |
| `ScreenTranslator#let#numberedLineRegex#private static let numberedLineRegex: NSRegularExpression?` @106 | 预编译编号行解析正则；批量响应解析入口复用。 |
| `TextLayout#var#lines#var lines: [String]` @273 | layout282–312以CoreText换行并写入；render202逐行绘制；每块局部布局值。 |
| `TextLayout#var#lineHeight#var lineHeight: CGFloat` @274 | layout280计算字号行高；render201、212计算垂直起点及逐行偏移。 |

调用关系：ScreenshotManager.performAction的.screenTranslate分支与CaptureActionChain的“屏幕翻译”动作都调`ScreenTranslator.run(image:pinOrigin:)`；run39创建MainActor任务，runAsync45–101按顺序OCR、等待AI翻译、后台render/PNG编码，最后stagePNG、registerCaptured并PinnedScreenshotManager.show。原CGImage由任务参数持有至绘制完成；render147–217暂时建立规范化RGBA整图和输出Context，返回新CGImage；PNG Data作为独立文件/历史内容传递，Pin持有输出CGImage至关闭或替换。TextLayout与七个静态参数不持有图像；文本任务完成后局部布局释放。当前调用方没有保存Task句柄或取消动作，因此翻译等待期间任务继续持有源图直到返回；这一行为对应翻译继续完成的既有产品流程，暂无独立用户取消契约。

本节七键初值及消费均闭合，新增确定源码缺陷0、源码差异0，建议REVIEWED_OK。唯一待实机量测为不同截图像素尺寸/并发翻译期间render峰值及pin关闭后图像释放时点；现有日志未给这些指标与约2GB退出时刻的关联。节已停写，Capture统一由Plato并入记录；此运行工具无send_input，路径由主协调转Plato。下一组按原CSV继续OCRHelper后续完整文件，不重审上述链。

## OCR相邻文件稳定批次：结果窗22声明与流式字符边界FIXED

### 身份、阅读版与前节描述更正

本批新增原stored键共46项：6424–6442节PP-OCR17项、6444–6460节ScreenTranslator7项、本节ScreenshotOCRWindow22项。Pin124/OCRRefiner8/OCRService12沿主线程已确认的13139d34，不重复计入。当前原CSV来自`docs/00-总览/数据表/FrsetNext-函数清单.csv`；本节22行共同字段为`module=Capture,file=Features/Capture/OCR/ScreenshotOCRWindow.swift,has_body=0,property_kind=stored,accessors="",lines=0,complexity=1,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；读取时这些行均NOT_REVIEWED。下表line为这次原CSV真实行号，源码143行之后因本次+1净行而后移1行；Plato按原生成器更新位置。

本文件实际阅读版`48e66e62af06c6e39b386794d4f2bf5ea675ffd0`，本次写前定向diff为空；写后标识为该版+`WORKTREE:OCR-STREAM-CHARACTER-BOUNDARY`，业务实际差异仅+3/-2。不是用仓库HEAD替代文件阅读版。未改6424–6460既有稳定正文。

前节6454对`ScreenTranslator.numberedLineRegex`的“批量响应解析入口复用”描述不成立：本轮定向查找只有ScreenTranslator.swift106的声明；现行translateBatch124–139直接调用TranslationToolSession.shared.translateNumberedBlocks，没有读取这个正则。该stored键的真实结论是“静态可选正则声明，当前无消费者”；本次不将未消费字段扩展成业务修复。前节6460之后入口应为ScreenshotOCRWindow剩余22项，OCRHelper/main.swift旧键已沿412–466、1514–1588节闭合，无须重读。

### 22个原stored完整身份及持有出口

| owner | kind | name | 完整signature | 原CSV line | 初值、完整消费者与退出 |
|---|---|---|---|---|---|
| OCRReadOnlyScrollView | var | streamFull | `private var streamFull` | 103 | ""；text.setter118及stream129覆盖；text.get115在Timer有效期间返回完整原文。纯String，本轮覆盖或视图释放退出。 |
| OCRReadOnlyScrollView | var | streamCursor | `private var streamCursor` | 104 | 0；stream130重置，Timer140–148读取/推进，最后finishStream。只记本轮UTF-16位置，不持图。 |
| OCRReadOnlyScrollView | var | streamTimer | `private var streamTimer: Timer?` | 105 | nil；stream注册RunLoop.main.common的60Hz Timer；新stream/text.setter先cancelStream；finishStream也invalidate并nil。闭包weak self，视图释放后下一次回调自行invalidate，不形成Timer→视图强环。 |
| ScreenshotOCRResultWindow | let | resultScroll | `private let resultScroll` | 224 | OCRReadOnlyScrollView(frame:.zero)；init286–287/setResultText467传OCR正文，resultText448–452与organizeText/versionChanged读当前文字；随窗口视图层释放。 |
| ScreenshotOCRResultWindow | let | qrScroll | `private let qrScroll` | 226 | NSScrollView()；setupRightPane373–389以qrStack为documentView；tabChanged518切显隐；随窗口释放，不承载截图像素。 |
| ScreenshotOCRResultWindow | let | qrStack | `private let qrStack` | 227 | NSStackView()；setupRightPane配置；rebuildQRRows545–560先移除旧行再按当前payload重建。旧行从视图树退出，无累加列表。 |
| ScreenshotOCRResultWindow | var | qrPayloads | `private var qrPayloads: [String]` | 228 | []；setQRPayloads503–507覆盖；selectQRTab、rebuildQRRows、copyQR、openQR读取；只存文本，换图时由既有show671替换。 |
| ScreenshotOCRResultWindow | let | translatedScroll | `private let translatedScroll` | 230 | OCRReadOnlyScrollView(frame:.zero)；setTranslatedText534–541传译文/占位；setResultText458写""并取消旧Timer；tabChanged519切显隐。 |
| ScreenshotOCRResultWindow | let | tabControl | `private let tabControl` | 232 | 三标签NSSegmentedControl，trackingMode.selectOne；init308–313选择OCR页；selectQRTab/selectTranslateTab/setResultText改页，tabChanged按页展示并仅在翻译页调onTranslate。 |
| ScreenshotOCRResultWindow | let | rightPane | `private let rightPane` | 234 | NSView()；setupRightPane392–413装入三个滚动区及文本工具，labelledRightPane417–427装入外层，随窗口退出。 |
| ScreenshotOCRResultWindow | let | rightPaneLabel | `private let rightPaneLabel` | 235 | labelWithString("识别文本")；labelledRightPane设置布局，tabChanged523按页覆盖标题；没有任务/图片引用。 |
| ScreenshotOCRResultWindow | let | organizeButton | `private let organizeButton` | 236 | "整理换行"按钮；setupRightPane397–401设target/action为organizeText；updateTextInfo497按原文是否空启用，tabChanged520切显隐。 |
| ScreenshotOCRResultWindow | let | versionControl | `private let versionControl` | 237 | "原文"/"整理后"，selectOne；setResultText清选态并隐藏；organizeText471–480建草稿并选整理版；versionChanged482–491保存草稿/切原文。 |
| ScreenshotOCRResultWindow | let | textInfo | `private let textInfo` | 238 | 空label；updateTextInfo493–498更新字数与合并换行数，tabChanged522切显隐；纯文本显示。 |
| ScreenshotOCRResultWindow | let | copyButton | `private let copyButton` | 239 | "复制全文"按钮；init324–330设copyTapped及Cmd+Return；selectionObserver/updateTextInfo按选区改为"复制选中内容"；copyTapped只调onCopy。 |
| ScreenshotOCRResultWindow | var | originalText | `private var originalText` | 240 | ""；init285及setResultText461写当前OCR正文；organizeText474、versionChanged484/487读取，换结果覆盖。 |
| ScreenshotOCRResultWindow | var | organizedDraft | `private var organizedDraft: String?` | 241 | nil；organizeText首次转换写草稿，versionChanged保留用户整理版编辑；setResultText462清nil；不持图/异步结果。 |
| ScreenshotOCRResultWindow | var | mergedBreaks | `private var mergedBreaks` | 242 | 0；organizeText475由转换结果写入；updateTextInfo495消费，只有organizedDraft非nil时显示。换结果清draft后旧计数不显示，下次整理覆盖。 |
| ScreenshotOCRResultWindow | var | selectionObserver | `private var selectionObserver: NSObjectProtocol?` | 243 | nil；init343–344对resultScroll.textView登记.main观察者，闭包weak self；deinit360–364注销token。 |
| ScreenshotOCRResultWindow | var | onCopy | `var onCopy: (() -> Void)?` | 246 | nil；Controller.show680装入weak-controller闭包；copyTapped613→copyResult772–777→ClipboardManager.copyText。 |
| ScreenshotOCRResultWindow | var | onReRecognize | `var onReRecognize: (() -> Void)?` | 247 | nil；Controller.show681装入weak-controller闭包；redoWrapped614→reRecognize779–813，取消/代次/窗口身份沿原616–720节。 |
| ScreenshotOCRResultWindow | var | onTranslate | `var onTranslate: (() -> Void)?` | 249 | nil；Controller.show682装入weak-controller闭包；tabChanged524→translateCurrentText702–741，等待后按取消/代次/窗口身份发布。 |

上述初始化及UI消费在结果窗既有主线程入口/NSControl选择器和.main观察回调内执行；Timer显式注册主RunLoop。控制器show本身没有新增Actor隔离或调用通道。本轮完整读了新增声明对应的init/setupRightPane、stream/text、整理版本切换、二维码行构建/复制/打开及这些直接消费者；控制器失效识别/翻译完整体和原图缓存边复用616–720节，不重新审全ScreenshotManager/Pin链。

换图与最终退场：show658–698仍先更新控制器sourceImage/imageData，原imageChanged判定及同图OCR/二维码合并保留；新结果setResultText清旧译文并取消对应流式Timer，resultScroll的新stream也先取消旧Timer。setQRPayloads替数组、rebuildQRRows移除旧行。窗口关闭817–826仍仅处理当前窗口身份，失效识别/翻译、清window/sourceImage/imageData；窗口deinit注销selectionObserver。Timer弱视图，只在自身闭包保留本轮NSString文本；它不持有CGImage。底层尚未结束的识别任务和原DirectImageStore缓存各沿原出口释放，清窗口槽不写成所有像素立即回收。未把新增22槽或多个图像引用计作像素副本。

### OCR-STREAM-CHARACTER-BOUNDARY：确定原因与最小修复

受影响完整原执行体键：
`module=Capture,file=Features/Capture/OCR/ScreenshotOCRWindow.swift,owner=OCRReadOnlyScrollView,kind=func,name=stream,signature=func stream(_ fullText: String),has_body=1,property_kind="",accessors="",line=127,lines=25,complexity=5,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。
原表该执行体REVIEWED_OK/reviewed_revision=70030300；真实写前文件版仍为上列48e66e62，不改写旧阅读历史。此次完成26行完整体回读，状态只能FIXED。

原实现按NSString.length计算UTF-16位置，再用固定len直接substring。以源码推导输入"A😀B"为例，总长4、step=2，首段[0,2)在表情代理项中间结束；从NSString截成Swift String再经NSAttributedString追加会破坏完整字符。finishStream仅补链接与布局，没有把textStorage恢复成streamFull。流式结束后text.get切到textView.string，resultText/复制全文/翻译都可消费这份分段结果。包含组合附加符、ZWJ序列的文本也要求完整字符边界；这里不运行示例程序或UI。

本机SDK依据：`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/System/Library/Frameworks/Foundation.framework/Headers/NSString.h`，213–215明确建议用composed-character range处理代理项/字符簇，259在substringWithRange声明旁写明“Use with rangeOfComposedCharacterSequencesForRange: to avoid breaking up character sequences”，485–486说明该API扩展范围以纳入重叠的完整组合字符；macOS10.5起可用。实际采用现有Foundation方法，不加库或缓存。

修复只将本帧NSRange扩为完整字符序列，并把streamCursor设为该range末端；保留原fullText、60Hz、step公式、weak self、RunLoop mode、cancelStream及finishStream路径。首段起点是0，每次推进到完整字符末端，下帧不会回退或重复追加。单个字符簇可能占用多个UTF-16单元，原步长只作为每帧目标值。

改前完整函数（原127–151）：
```swift
    func stream(_ fullText: String) {
        cancelStream()
        streamFull = fullText
        streamCursor = 0
        applyAttributed("")
        let ns = fullText as NSString
        let total = ns.length
        guard total > 0 else { return }

        let step = max(2, Int(ceil(Double(total) / 72.0)))   // 72 帧 ≈ 1.2s
        let attributes = baseAttributes
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let remain = total - self.streamCursor
            guard remain > 0 else { self.finishStream(); return }
            let len = min(step, remain)
            let chunk = ns.substring(with: NSRange(location: self.streamCursor, length: len))
            self.streamCursor += len
            self.textView.textStorage?.append(
                NSAttributedString(string: chunk, attributes: attributes))
            if self.streamCursor >= total { self.finishStream() }
        }
        RunLoop.main.add(timer, forMode: .common)
        streamTimer = timer
    }
```

改后完整函数（实际127–152）：
```swift
    func stream(_ fullText: String) {
        cancelStream()
        streamFull = fullText
        streamCursor = 0
        applyAttributed("")
        let ns = fullText as NSString
        let total = ns.length
        guard total > 0 else { return }

        let step = max(2, Int(ceil(Double(total) / 72.0)))   // 72 帧 ≈ 1.2s
        let attributes = baseAttributes
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let remain = total - self.streamCursor
            guard remain > 0 else { self.finishStream(); return }
            let len = min(step, remain)
            let range = ns.rangeOfComposedCharacterSequences(for: NSRange(location: self.streamCursor, length: len))
            let chunk = ns.substring(with: range)
            self.streamCursor = NSMaxRange(range)
            self.textView.textStorage?.append(
                NSAttributedString(string: chunk, attributes: attributes))
            if self.streamCursor >= total { self.finishStream() }
        }
        RunLoop.main.add(timer, forMode: .common)
        streamTimer = timer
    }
```

实际业务diff（定向git diff --numstat为3 / 2）：
```diff
@@ -140,8 +140,9 @@ final class OCRReadOnlyScrollView: NSScrollView {
             let remain = total - self.streamCursor
             guard remain > 0 else { self.finishStream(); return }
             let len = min(step, remain)
-            let chunk = ns.substring(with: NSRange(location: self.streamCursor, length: len))
-            self.streamCursor += len
+            let range = ns.rangeOfComposedCharacterSequences(for: NSRange(location: self.streamCursor, length: len))
+            let chunk = ns.substring(with: range)
+            self.streamCursor = NSMaxRange(range)
             self.textView.textStorage?.append(
                 NSAttributedString(string: chunk, attributes: attributes))
             if self.streamCursor >= total { self.finishStream() }
```

### 必要消费者回读、取消与停写边界

写后一次完整回读了stream127–152、text114–121、cancelStream154–157、finishStream166–170及以下消费体；另将窗口关闭出口一并回读。原函数完整身份不改名，143后行号只后移1。

| 完整签名 | 改后行段 | 实际消费 |
|---|---|---|
| `ScreenshotOCRResultWindow.var resultText: String` | 449–453 | 选区非空返回选区，否则读resultScroll.text；流式结束后的全文必须仍保持原字符。 |
| `ScreenshotOCRResultWindow.func setResultText(_ text: String)` | 458–470 | 清旧译文，替换原文和草稿状态，再对新非空OCR文本调用同一stream。 |
| `ScreenshotOCRResultWindow.func setTranslatedText(_ text: String?)` | 535–542 | 非nil译文走同一stream，nil占位仍走text.setter取消旧Timer。 |
| `ScreenshotOCRWindowController.private func translateCurrentText()` | 703–742 | resultText取本次源文；Task仍只在取消/代次/窗口身份匹配后setTranslatedText。 |
| `ScreenshotOCRWindowController.private func copyResult()` | 773–778 | 把window.resultText交ClipboardManager.copyText，故读取完整流式落字结果。 |
| `ScreenshotOCRWindowController.public func windowWillClose(_ notification: Notification)` | 818–827 | 保留原失效两类任务、清窗口和源图/PNG；未引入其他关闭行为。 |

本批46个stored键完成，新增确定源码问题1项已最小处理，源码状态FIXED；其余声明建议REVIEWED_OK。源码`ScreenshotOCRWindow.swift`从本节起停写，供Plato统一无UI编译、原表/模块文档/Git整合。字符流显示、复制/翻译与窗口退出的真实行为留原实机TODO；未执行UI、编译、测试或量测。约2GB现场窄读按主协调最新分工由B承接，本批不新增现场归因。

正式send_input不在当前运行工具中，稳定路径由本线程交主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。本批原表与声明身份已于同一次串行读取取得；源码之外只追加本原MD，旧稳定节不迁移。后续Capture入口为原表尚缺的Screenshot/CaptureActionChain连续声明，Recording/Monitor/Storage不再读取。

## Screenshot动作注册/工具条状态：31个原stored声明稳定增量

### 原表身份与实际文件阅读版

本节仅新增CaptureActionChain21键、CaptureActionToolbarView10键，不重复616–720节已闭合的动作面板持图10键，也不重新计入上节OCR46。原CSV为`docs/00-总览/数据表/FrsetNext-函数清单.csv`；31行读取时均NOT_REVIEWED，reviewed_revision为空。共同字段实际为`module=Capture,has_body=0,property_kind=stored,accessors="",lines=0,complexity=1,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。下两表分别给实际file、owner、kind、name、完整signature和原CSV line，未把静态注册闭包或属性初始化误计成新函数。

| 实际file（源码根apps/FrsetNext/Sources/） | 文件实际阅读版 | 该文件工作区源码diff |
|---|---|---|
| Features/Capture/Screenshot/CaptureActionChain.swift | c8d1b6529defe59c62d69c120e724d2db84cb6c2 | 0 |
| Features/Capture/Screenshot/CaptureActionToolbarView.swift | 85571a9b6c7a52d7cd4bc7034c762d6234596bc3 | 0 |
| Features/Settings/Panes/PersonalizationPreview.swift，仅直接消费者 | f2e56d4dccd9fd79c3f6053a0b8163328da4ad1e | 0 |
| App/FrsetNextApp.swift，仅capturebar直接入口 | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | 0 |

注册表、分组、模型和工具条511行全文的新增缺边已连续读完；原present/dismiss/finishDismissal/execute持图退出执行体沿616–720节复用，仅补本节新声明的赋值与消费。设置/App文件只读明确消费者，不扩大为其模块审阅或源码归属。

### CaptureActionChain.swift：21个原完整stored键

| owner | kind | name | 完整signature | line | 真实初值、入口与消费者 |
|---|---|---|---|---|---|
| CaptureActionTool | let | id | `public let id: String` | 23 | public init30–34按参数赋值；tools70–156提供固定动作ID；tool(id:)190–192、perform208–211、按钮ForEach/键盘动作查找消费。 |
| CaptureActionTool | let | title | `public let title: String` | 24 | init接收动作中文标题；工具条主/子按钮、helpText与模型预览反馈使用；无图片引用。 |
| CaptureActionTool | let | systemImage | `public let systemImage: String` | 25 | init接收SF Symbol名；primarySplitBar/iconCell/pillCell/submenu的Image(systemName:)消费。 |
| CaptureActionTool | let | key | `public let key: Character?` | 27 | init默认nil，少数注册项显式c/s/p/g/o/r/f/t/e/b/d/h/l；installKeyMonitors416–422只在Command修饰时按该字段查对应动作。 |
| CaptureActionTool | let | handler | `public let handler: (CGImage, URL) -> Void` | 28 | init保存escaping同步闭包；静态tools初始化时只注册闭包，不捕获某次截图；perform210在执行时传入本次image/url。图帘/近期复制分支显式Task@MainActor，其余沿现有动作入口。 |
| CaptureActionGroup | let | id | `public let id: String` | 39 | init47–51赋参数；groups161–180的7个固定组ID；SwiftUI ForEach、anchor字典、hovered/expanded与expandedGroup匹配使用。 |
| CaptureActionGroup | let | title | `public let title: String` | 40 | init接收“复制/近期复制/识别/钉住/长截图/编辑/更多”；主按钮fallback、子菜单标题/helpText消费。 |
| CaptureActionGroup | let | systemImage | `public let systemImage: String` | 41 | init赋组图标名；iconCell260在没有primaryTool图标时消费。 |
| CaptureActionGroup | let | primary | `public let primary: String?` | 43 | init赋主动作，更多组为nil；primaryID474–476直接返回，activate402–408仅nil时展开组，其他组执行自己的固定primary。 |
| CaptureActionGroup | let | items | `public let items: [String]` | 45 | init保存有序动作ID；menuItems483–485原样返回；ForEach347及isDefault498–503消费，不把当前截图或执行结果放入分组。 |
| CaptureActionChain | let | keyShowToolbar | `static let keyShowToolbar` | 59 | "capture.afterSelect.showToolbar"；showToolbarAfterSelection60–63按Bool默认true读写同一Preferences键；present219仅按偏好选工具条或直接默认动作。 |
| CaptureActionChain | let | groups | `public static let groups: [CaptureActionGroup]` | 161 | 7组静态有序数组，成员完整读取161–180；三种工具条布局与派生查询共同复用；只存字符串/组值，没有每帧重建。 |
| CaptureActionChain | var | debugExpandGroup | `public static var debugExpandGroup: String?` | 239 | 默认nil；FrsetNextApp.application(_:open:)的capturebar分支298–299写expand查询值；panel.present325取到model.debugExpand后326清nil，仅供下一次呈现消费。 |
| CaptureToolbarModel | var | defaultToolID | `@Published var defaultToolID: String?` | 441 | 默认nil；panel.present321由ScreenshotManager.defaultAction经toolID映射写入；工具条isDefault498–503用于高亮。Return实际执行在installKeyMonitors411–414重新读取默认偏好，主按钮仍按组primary。 |
| CaptureToolbarModel | var | style | `@Published var style: CaptureToolbarStyle` | 443 | 初值.pillBar；正式present323每次读取CaptureToolbarStyle.current；设置预览283/299从draft.toolbarStyle赋有效枚举。工具条bar167–172切三种布局，onChange115取消悬停任务并清hovered/hoveredItem。 |
| CaptureToolbarModel | var | isSettingsPreview | `@Published var isSettingsPreview` | 446 | 初值false；设置预览onAppear285置true，模型与正式panel模型分离。pick454–462为true时只写预览文字/回调；previewSection禁拖拽，Button.focusable只在预览允许焦点。 |
| CaptureToolbarModel | var | previewFeedback | `@Published var previewFeedback` | 447 | 初值""；预览pick457生成“预览 · 工具名”；previewSection143–150仅在预览且非空时显示，正式执行不写本字段。 |
| CaptureToolbarModel | var | onPreviewFeedback | `var onPreviewFeedback: ((String) -> Void)?` | 448 | 默认nil；AppearancePreviewBlock.onAppear286赋更新toolbarFeedback闭包，pick458消费；该预览onDisappear355清nil，解除这一回调对预览状态的持有。 |
| CaptureToolbarModel | var | debugExpand | `var debugExpand: String?` | 450 | 默认nil；present325保存一次性debugExpandGroup；工具条onChange(presentToken)113用它设置expanded，下一次正式present会由nil覆盖。 |
| CaptureToolbarModel | var | onPick | `var onPick: ((String) -> Void)?` | 451 | 默认nil；panel.init273赋weak-panel闭包→execute(toolID:)；模型pick460只在非设置预览分支调用。回调不直接闭包捕获某次image。 |
| CaptureToolbarModel | var | onDismiss | `var onDismiss: (() -> Void)?` | 452 | 默认nil；panel.init274赋weak-panel的dismiss闭包。当前CaptureActionToolbarView511行没有读取此字段；真正Esc/外部点击退场仍是原面板/TransientWindowCenter入口，本次不虚构额外调用。 |

上述tools初始化闭包完整读取了复制、OCR/翻译/识码、钉图形态、保存、图帘、美化/标注、AirDrop、历史和长图注册。它们的具体执行体沿既有稳定包复用；本节只把handler的图像/URL输入边连到原入口，不重新制造持图、二维码或长图修复。

### CaptureActionToolbarView.swift：10个原完整stored键

| owner | kind | name | 完整signature | line | 真实初值/注入、消费与退出 |
|---|---|---|---|---|---|
| CaptureToolbarButtonStyle | var | reduceMotion | `@Environment(\.accessibilityReduceMotion) private var reduceMotion` | 13 | 由SwiftUI环境提供；makeBody15–20在减少动态效果时禁按压缩放与动画，不在本文件硬编码系统偏好初值。 |
| CaptureActionToolbarView | var | model | `@ObservedObject var model: CaptureToolbarModel` | 41 | 正式panel.init276传入同一持久模型，设置预览432传入独立@StateObject模型；body/previewSection/bar/派生与pick读取；图片仍只经原model.preview槽交接。 |
| CaptureActionToolbarView | var | previewPersonalization | `@Environment(\.settingsPreviewPersonalization) private var previewPersonalization` | 42 | SwiftUI环境注入；设置预览PersonalizationPreview235传p；windowRadius43读预览值或.shared.cornerRadius，body圆角/GlassSurface复用。 |
| CaptureActionToolbarView | var | hovered | `@Stored private var hovered: String?` | 46 | 显式nil；handleHover441写组ID、离开432清nil；任务448核同组后才展开；换轮、换样式、消失及collapse清nil。 |
| CaptureActionToolbarView | var | expanded | `@Stored private var expanded: String?` | 48 | 显式nil；toggle425切组，hover任务450写组；expandedGroup457–460派生子菜单；collapse419/离开延迟437/消失124清nil，presentToken113按本轮debug值重置。 |
| CaptureActionToolbarView | var | hoveredItem | `@Stored private var hoveredItem: String?` | 50 | 显式nil；submenu379–380写当前子项ID，372消费悬停背景；换轮/样式/消失/collapse清nil。 |
| CaptureActionToolbarView | var | hoverTask | `@Stored private var hoverTask: Task<Void, Never>?` | 51 | 默认nil；handleHover429–453先cancel旧槽，再存@MainActor延迟220ms关闭或300ms展开任务；sleep异常直接return，并核hovered状态。onChange(presentToken/style)、onDisappear、collapse和toggle都有cancel；槽在这些出口不额外nil，下一handleHover覆盖。 |
| CaptureActionToolbarView | var | reduceMotion | `@Environment(\.accessibilityReduceMotion) private var reduceMotion` | 52 | 环境值；iconCell273、collapse419、toggle424、handleHover437/449据此去缩放/动画。未改变连续曲面或窗口动画参数。 |
| CaptureActionToolbarView | var | reduceTransparency | `@Environment(\.accessibilityReduceTransparency) private var reduceTransparency` | 53 | 环境值；body87–98在减少透明度时只用windowBackgroundColor圆角底，否则只放一个GlassSurface，保留原分支。 |
| CaptureActionToolbarView | let | barHeight | `private let barHeight: CGFloat` | 55 | 固定56点；body67只约束底部bar高度，预览区取剩余高度；子菜单通过按钮anchor/GeometryReader定位，没有把布局结果写回此常量。 |

### 实际调用链、线程与取消/持图边界

- 正式链：选区生产→`@MainActor CaptureActionChain.present(image:url:selectionAppKit:completion:)`217–227→单例panel.present311–348→model发布preview/defaultToolID/style/debugExpand/presentToken。工具条按钮activate→pick410–413→model.pick454–462→weak-panel onPick→execute429–434。execute在退场前取image/url，由原dismiss完成闭包交`public static func perform(id: String, image: CGImage, url: URL)`208–211，再进入注册handler。键盘Cmd+单字符、Return及Esc在原local monitor404–427按当前事件窗口路由。
- 面板原持图槽/退出完整证据仍是616–720节：finishDismissal先增presentToken，清currentImage/currentURL/model.preview，onCaptureFinished单次取走；旧动画按原token不清新轮。这里的31键不新增CGImage、CGContext、PNG Data或图像缓存。model与hosting树为复用保持，不把orderOut写成视图或窗口已析构。SwiftUI.onChange/onDisappear是声明的状态取消入口，其真实隐藏/重现执行时点仍属原实机TODO。
- 悬停链：SwiftUI主线程hover/click→handleHover先cancel；220/300ms等待位于@MainActor任务，取消通过Task.sleep抛错退出；成功路径以当前hovered/expanded再次判定。换轮token、改样式、子项选择和退场各沿上述原取消/状态清理出口。任务可能在等待期间持有视图状态/模型引用，不按Task槽个数推算图像副本或约2GB驻留。
- 设置预览链：AppearancePreviewBlock的独立toolbarModel199→onAppear277–292设置style/sample image/isSettingsPreview/反馈闭包→432同一工具条视图。model.pick只反馈标题，既不走onPick也不调用任何截图动作；onDisappear351–357清反馈闭包与页面反馈。AppearancePreviewBlock仅作为这8个模型字段的必要消费者，不新增其原表键。
- 深链必要入口：FrsetNextApp.swift `func application(_ application: NSApplication, open urls: [URL])`220中的capturebar290–311，先写展开组，现有detached仅抓图，随后MainActor.run302–310才调用present。本轮只读既有分支，未运行任何深链或抓图。debugExpandGroup本身不保存图片，也没有被当作每个抓图任务独立的上下文。
- 辅助功能/焦点：减透明度走单一不透明底，普通路径单一GlassSurface；减动态效果控制按钮/悬停动画。正式panel非激活样式、canBecomeKey与原local monitor保持；设置预览的.focusable(model.isSettingsPreview)不冒充正式窗口键盘实现。

本节31个新原stored键建议REVIEWED_OK，新增确定源码缺陷0，业务源码diff=0；稳定后停写本节。只追加原MD，Plato负责原CSV/模块文档/Git。原OCR流式+3/-2包6503–6605已由主协调接收并转Plato，本轮未改该Swift。未运行UI、编译、测试、性能量测；31键的源码结论与实机TODO分开。

当前运行工具没有正式send_input，稳定路径/范围留本线程供主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。下一Capture相邻原文件为CaptureAppearanceDraft/CaptureAppearanceSample；先扣待导入的本节，不重复读取Recording、Monitor/Storage或B现场。

## CaptureAppearanceDraft17／CaptureAppearanceSample2：19个原stored声明稳定增量

原CSV`docs/00-总览/数据表/FrsetNext-函数清单.csv`实际19行均NOT_REVIEWED、reviewed_revision空；共同字段`module=Capture,has_body=0,property_kind=stored,accessors="",lines=0,complexity=1,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。下面两表给完整原身份；CSV的owner真实为Values，不能擅自改成另一个扫描身份。原image/camera是已REVIEWED_OK的stored_closure，不计入本19键。

实际源码根`apps/FrsetNext/Sources/`；`Features/Capture/Screenshot/CaptureAppearanceDraft.swift`阅读版`85571a9b6c7a52d7cd4bc7034c762d6234596bc3`，`Features/Capture/Screenshot/CaptureAppearanceSample.swift`阅读版`4764a1ec66dba63f5022966616dfed93debbcc8b`，两文件实际工作区diff均0。先复用4927–4928的完整current/init/save/discard/restoreDefaults及水印render/downscaled证据，再补本次stored身份、当前入口和退出边。

### file=Features/Capture/Screenshot/CaptureAppearanceDraft.swift（17键）

| owner | kind | name | 完整signature | 原line | 真实初值、持有与消费者 |
|---|---|---|---|---|---|
| Values | var | soundEnabled | `var soundEnabled` | 5 | 默认true；Values.current21读取captureSound；behaviorSection217绑定；正式分区save70仅变化时写偏好。 |
| Values | var | languages | `var languages` | 6 | 默认["zh-Hans","en-US"]；current22读ocrLanguages；languageIndex131–134从languageOptions建立Binding，OCR分区save83调OCRService.setLanguages。 |
| Values | var | action | `var action: CaptureDefaultAction` | 7 | 默认.save；current23读manager.defaultAction；behaviorSection227绑定枚举，save75写同一管理器入口。 |
| Values | var | showOCRWindow | `var showOCRWindow` | 8 | 默认true；current23读ocrShowResultWindow，OCR设置355绑定；save85按变化写回。 |
| Values | var | autoDetect | `var autoDetect` | 9 | 默认true；current24读OCRService.autoDetectLanguages，347切自动检测并disable语言Picker；save84提交。 |
| Values | var | delaySeconds | `var delaySeconds` | 10 | 默认5；current24读manager.delaySeconds，239–246只选3/5/10并显示当前值；save76提交。 |
| Values | var | selectedRatio | `var selectedRatio` | 11 | 默认""；current25读CaptureRatioStore.selectedID；比例Picker/删除/添加修改，save78提交；addRatio选已有或新项ID。 |
| Values | var | customRatios | `var customRatios: [CaptureAspectRatio]` | 12 | 默认[]；current25读customItems；比例列表增删/去重使用；save66–77仅变化时先JSON编码、成功后写原keyItems。没有图片对象。 |
| Values | var | fileNameTemplate | `var fileNameTemplate` | 13 | 默认CaptureFileName.defaultTemplate；current26读template，命名TextField/FlowTokens/恢复默认与preview消费；save79提交。 |
| Values | var | silent | `var silent` | 14 | 默认false；current26读CaptureOCRNotify.isSilent；OCR设置364/旧Extra设置169绑定，save86提交。 |
| Values | var | notifySeconds | `var notifySeconds` | 15 | 默认4；current27读CaptureOCRNotify.seconds；OCR设置366与旧Extra171用2...12 Stepper；save87提交。 |
| Values | var | textOnlyMosaic | `var textOnlyMosaic` | 16 | 默认false；current27读MosaicTextOnly.isEnabled；行为252/旧Extra184绑定，capture分区save80提交。 |
| Values | var | watermark | `var watermark` | 17 | 默认Watermark.Configuration()；current28读.current；水印六类控件与CaptureWatermarkPreview319传值使用；watermark分区save88–96只提交有变化的六字段。配置中没有CGImage，复制配置不作像素副本。 |
| CaptureAppearanceDraft | var | values | `@Published var values: Values` | 32 | init38–42一次取Values.current赋values/saved；UI只改草稿，restoreDefaults77赋Values()；正式外层CaptureSettingsDraft.save按section提交，外层discard105重新读取.current。 |
| CaptureAppearanceDraft | var | newRatioName | `@Published var newRatioName` | 33 | 初值""；比例名称TextField60写；addRatio88用于自定义名，成功/丢弃/恢复默认清""；两层isDirty均计未提交的输入。 |
| CaptureAppearanceDraft | var | newRatioText | `@Published var newRatioText` | 34 | 初值""；比例输入63写；addRatio84 parse验证，save61先尝试加入再持久化；失败保留输入及原提示，成功/丢弃/恢复默认清""。 |
| CaptureAppearanceDraft | var | saved | `@Published private var saved: Values` | 35 | init41取同一current值快照；本类isDirty36比较，独立save66更新，独立discard71恢复。当前设置页的保存/取消实际交外层CaptureSettingsDraft，外层有自己的saved；不把两层快照混作同一槽。 |

完整新增消费边：`CaptureSettingsPane.body`22–25→`SettingsDraftEditor(id:section.draftID,makeDraft:)`→`CaptureSettingsDraft.appearance`32→`CaptureSettingsContent(draft:)`24。capture分支传同一草稿给比例142和命名143；ocr/watermark分支只编辑所属字段。嵌套CaptureAppearanceDraft.save完整体44–68沿原证据保留，实际分区保存入口是外层`CaptureSettingsDraft.func save() -> String?`58–103，不把预览或单次body赋值写成已落偏好。

### file=Features/Capture/Screenshot/CaptureAppearanceSample.swift（2键）

| owner | kind | name | 完整signature | 原line | 真实初值、任务/图像与出口 |
|---|---|---|---|---|---|
| CaptureWatermarkPreview | let | configuration | `let configuration: Watermark.Configuration` | 44 | 成员构造由CaptureSettingsContent.watermarkSection319传draft.values.watermark；task(id:configuration)67以值身份更新/取消。这里只保存配置，静态示例image/camera的原stored_closure阅读版与结论沿既有记录。 |
| CaptureWatermarkPreview | var | rendered | `@Stored private var rendered: NSImage?` | 48 | 默认nil；body55–63显示当前单槽或空占位；task先100ms等待、70判取消后71同步Self.render并覆盖槽。render76–82从固定示例CGImage降到640宽再复用正式Watermark.applied，旧NSImage从本槽覆盖退出；SwiftUI状态身份退场时解除该状态持有。 |

配置变更取消旧等待任务，页面退场由SwiftUI取消.task；同步render内部没有await，原取消判断和绘制入口不变。CGContext只在downscaled84–94/正式Watermark.applied同步调用内，rendered一个显示槽不等同只存在一个像素提供者。固定示意NSImage仍为原静态素材，预览不抓屏/不启摄像头；未拿配置引用或槽数估算驻留内存。

必要退出补边实际文件版：`Features/Settings/Shell/SettingsEditingSession.swift=1123ddc09492a12e0d197a932928dddfd3aef0de`、`SettingsWindowController.swift=8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e`、`SettingsRootView.swift=43c907216dc2223ea7a5081d1c70c79bf3a98e32`，三者本次定向diff均0。这里只读取必要消费者，不增加Settings原键：
- `SettingsEditingSession.func draft<D: SettingsEditableDraft>(id: String, makeDraft: @escaping () -> D) -> D`109–122以entries持外层draft与保存/取消闭包，sink弱self；同ID复用，切页不释放草稿。SettingsDraftEditor.body248–250取这一个草稿，按钮273–289调用现有restoreDefaults/discard/save。
- `SettingsWindowController.public func close()`210–224在原closeGeneration匹配的动画完成块218–220置isVisible=false并end；`public func windowWillClose(_ notification: Notification)`229–232也end。这里只读代码，不触发窗口、快照或动画。
- `SettingsEditingSession.func end()`168–173清entries与dirty状态、递增generation；RootView63–67在不可见时移走content，可见时以generation作为content.id。草稿owner和预览状态的退出对应实际入口，不把单纯orderOut当作所有权自动释放。

19键建议REVIEWED_OK，新增确定源码缺陷0、业务源码diff=0。实际预览取消/隐藏后的资源释放时间、水印拖动成本继续沿原实机/量测TODO；本节身份与退出证据已完整，稳定停写。

## Capture设置直接消费者：CaptureSettingsPane13／CaptureExtraSettings8（21个原stored声明稳定增量）

两文件作为前节19键必要消费者连续读完，本节把其尚未交付的21个原stored身份独立补齐，不重复记已有执行体。原CSV共同字段同上19键，读取时均NOT_REVIEWED、reviewed_revision空。`Features/Capture/Screenshot/CaptureSettingsPane.swift`实际阅读版`2291e6e7563eea7e4067940d818506907fe90db2`，`CaptureExtraSettings.swift`实际阅读版`85571a9b6c7a52d7cd4bc7034c762d6234596bc3`；两文件实际工作区diff均0。

### file=Features/Capture/Screenshot/CaptureSettingsPane.swift（13键）

| owner | kind | name | 完整signature | 原line | 初值、实际消费者和持有出口 |
|---|---|---|---|---|---|
| CaptureSettingsPane | let | section | `private let section: Section` | 19 | public init20默认.capture或按传入值；body23用section.draftID创建/取独立草稿，24传给内容视图；Section只有capture/ocr/watermark。 |
| CaptureSettingsDraft | let | section | `let section: CaptureSettingsPane.Section` | 31 | init38–41赋参数；isDirty44、save59和内容分支按同一分区选择字段，避免当前页写其它分区。 |
| CaptureSettingsDraft | let | appearance | `let appearance` | 32 | 直接CaptureAppearanceDraft()；内容视图/比例/命名共用；本类观察/保存/丢弃使用；由SettingsEditingSession.entries持外层并在end清，内层随外层退出。 |
| CaptureSettingsDraft | var | savePath | `@Published var savePath` | 33 | captureSavePath偏好默认""；TextField162/恢复默认169/chooseDirectory430/restoreDefaults114修改；save71–74按变化写偏好并reloadRecent；discard108重读偏好。 |
| CaptureSettingsDraft | var | saved | `private var saved` | 34 | 初值CaptureAppearanceDraft.Values.current；isDirty分区比较，save100成功后更新，discard109重置。这里只持值快照，无图像槽。 |
| CaptureSettingsDraft | var | savedPath | `private var savedPath` | 35 | 初值captureSavePath默认""；isDirty49/保存路径变化71比较；save101及discard110更新。 |
| CaptureSettingsDraft | var | observation | `private var observation: AnyCancellable?` | 36 | 默认nil；init40保存appearance.objectWillChange.sink，weak self转发外层objectWillChange；外层草稿释放时token取消订阅，不建立回外层强环。 |
| CaptureSettingsContent | var | targetField | `@Environment(\.settingsTargetField) private var targetField` | 119 | 从SwiftUI设置定位环境读取；saveSection175及row419只决定高亮/id，对数据与图片不作写入。 |
| CaptureSettingsContent | var | settings | `@ObservedObject var settings: CaptureSettingsDraft` | 120 | Pane24传外层draft；路径Binding/chooseDirectory及恢复默认消费，观察保存路径变化。 |
| CaptureSettingsContent | var | draft | `@ObservedObject var draft: CaptureAppearanceDraft` | 121 | Pane24传同一draft.appearance；语言Binding、行为/OCR/水印/比例/命名编辑，不新建另一份草稿。 |
| CaptureSettingsContent | let | section | `let section: CaptureSettingsPane.Section` | 122 | Pane24传入；body138–147选择capture/ocr/watermark界面；生命周期随对应内容身份。 |
| CaptureSettingsContent | var | manager | `@ObservedObject private var manager` | 123 | 初值ScreenshotManager.shared；permissionSection388–391读hasPermission；按钮395创建原Task调用ensureScreenRecordingPermission。观察单例不复制其截图/历史数据。 |
| CaptureSettingsContent | let | languageOptions | `private static let languageOptions: [(title: String, codes: [String])]` | 125 | 3项固定标题/语言码数组；languageIndex132匹配，set133按Picker索引赋languages；ForEach340–341展示同一数组。 |

current、init、isDirty、save58–103、discard104–111与restoreDefaults112–115完整体已读，UI内容1–432连续读完。同步保存先处理比例/编码，再按section差量写；UserDefaults.synchronize失败返回原错误并保留草稿，成功后更新saved/savedPath。取消重读当前正式偏好而非替全局manager制造回滚。用户权限按钮Task是明确请求入口，未为本批运行它，也不因其没有保存句柄虚构取消缺陷。

必要入口定位仅作消费映射：SettingsRootView208/210分别构造ocr/watermark Pane；CaptureHubPane.CaptureBlockPage.content36构造.capture；SettingsBlockProbeWindow38为原探查调用。前节已闭合SettingsDraftEditor/entries/end与窗口隐藏出口，21键不重复计入Settings执行体审阅。

### file=Features/Capture/Screenshot/CaptureExtraSettings.swift（8键）

| owner | kind | name | 完整signature | 原line | 初值、实际消费者和出口 |
|---|---|---|---|---|---|
| CaptureRatioSettingsView | var | draft | `@ObservedObject var draft: CaptureAppearanceDraft` | 12 | CaptureSettingsContent142传同一appearance；body18/23/36绑定当前ID和数组，删除44–45同时处理已选ID，输入60/63与添加66调用原addRatio。 |
| CaptureNamingSettingsView | var | draft | `@ObservedObject var draft: CaptureAppearanceDraft` | 83 | CaptureSettingsContent143传同一appearance；TextField95/恢复默认100/追加token126写fileNameTemplate，113走正式preview，不保存偏好。 |
| CaptureNamingSettingsView | let | tokens | `private let tokens` | 85 | 固定13个占位符字符串，85–86完整读取；125传FlowTokens，点选仅追加到同一草稿模板。 |
| FlowTokens | let | tokens | `let tokens: [String]` | 136 | 由父视图成员构造接收；LazyVGrid/ForEach146渲染字符串chip，无图片或任务。 |
| FlowTokens | let | onTap | `let onTap: (String) -> Void` | 137 | 父视图125–127传修改模板闭包；Button147执行一次；随对应视图身份解除持有，不保存在单例。 |
| CaptureExtraSettingsView | var | draft | `@ObservedObject var draft: CaptureAppearanceDraft` | 163 | 成员构造接收；旧body165–192绑定silent/notifySeconds/textOnlyMosaic；当前精确类型符号检索只有定义，无实例化调用。实际OCR页已在CaptureSettingsContent提供同类控件，不把旧视图假写成活动入口。 |
| ExtraSettingRow | let | title | `let title: String` | 199 | init202–205保存参数，body209展示；仅旧Extra两个行实例168/183提供“静默识别”“仅文本马赛克”。 |
| ExtraSettingRow | let | content | `let content: () -> Content` | 200 | 原escaping @ViewBuilder闭包由init保存；body213同步求值，不创建后台任务；随所在视图身份退出。 |

完整体1–218与前节17字段的addRatio/保存消费闭合；不把未实例化旧类型扩展为删除任务。分区草稿、用户输入、文件夹选择、固定比例、原保存提示与水印预览语义保持。

21键建议REVIEWED_OK，新增确定源码缺陷0、业务源码diff=0；本节稳定停写。连同前节本次完成40个原stored键/4文件，已有image/camera stored_closure、前31键以及其它原稳定包不重复计。当前CSV另外6项为action=DECLARATION（RemovalEngine2、OCRRefiner4），按声明分类排除，不能把NOT_REVIEWED标签直接当未读执行体。

当前无正式send_input，以上两稳定节由本线程交主协调转Plato `01a23eb2-02b4-7311-89c0-926cf108251c`；共享CSV/模块文档/索引/Git仍由Plato写。下一步按当前CSV再次扣已交与DECLARATION，给出实际剩余按文件计数并接续CaptureAspectRatio/命名等相邻源码。

## Capture固定比例8／文件命名4／工具条偏好1：13个原stored声明稳定增量

从当前原CSV扣除已稳定的40键、前31键和action=DECLARATION后，实际剩余130键/11文件；本节接其中三个完整文件的13键。共同身份`module=Capture,has_body=0,property_kind=stored,accessors="",feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`；13行实际读取时NOT_REVIEWED、reviewed_revision空。

| 实际file（源码根apps/FrsetNext/Sources/） | 实际文件阅读版 | 工作区源码diff |
|---|---|---|
| Features/Capture/Screenshot/CaptureAspectRatio.swift | a60aaf29fa776246c1dbe3032bb48d545bdd669b | 0 |
| Features/Capture/Screenshot/CaptureFileName.swift | c1757a153f384699341cec2b3506016dfa2a8f36 | 0 |
| Features/Capture/Screenshot/CaptureToolbarStyle.swift | 6e60081ba1aa2da9ca97d2d67a41578230b21e5e | 0 |

### file=Features/Capture/Screenshot/CaptureAspectRatio.swift（8键）

| owner | kind | name | 完整signature | 原line | 初值、真实消费者和生命周期 |
|---|---|---|---|---|---|
| CaptureAspectRatio | var | id | `public var id: String` | 17 | public init23–30默认UUID().uuidString或按传入ID；内置6个固定builtin.*字符串；Picker.tag/ForEach/selectedID/删除匹配消费，Codable持久化。 |
| CaptureAspectRatio | var | name | `public var name: String` | 18 | init参数赋值；CaptureAppearanceDraft.addRatio88按用户名称或约分后w:h生成；比例菜单Text(item.name)展示，Codable保留。 |
| CaptureAspectRatio | var | width | `public var width: Int` | 19 | init27取max(1,width)；parse49–61先正整数验证再约分；ratio33、label36、增添去重与ScreenshotManager515–517锁定CGSize消费。 |
| CaptureAspectRatio | var | height | `public var height: Int` | 20 | init28取max(1,height)；与width同源的正整数/约分；ratio、label、去重与锁定尺寸消费。 |
| CaptureAspectRatio | var | builtin | `public var builtin: Bool` | 21 | init默认false，六个预置构造显式true；自身Codable/Equatable/Hashable值成员，当前Capture直接符号消费没有额外业务读取；设置删除仅遍历customRatios，不依赖此字段临时筛图。 |
| CaptureAspectRatio | let | builtins | `public static let builtins: [CaptureAspectRatio]` | 39 | 6个静态值：1:1、4:3、3:2、16:9、3:4、9:16；CaptureRatioStore.all81前置拼接、add110及草稿addRatio85去重、设置20显示。无图像对象。 |
| CaptureRatioStore | let | keyItems | `static let keyItems` | 75 | "capture.aspectRatios"；customItems84–90从UserDefaults Data解码；save126–129编码写同一键，CaptureSettingsDraft77/嵌套旧save59也写此键。是偏好名，不持解码列表。 |
| CaptureRatioStore | let | keySelected | `static let keySelected` | 76 | "capture.aspectRatio.selected"；selectedID93–96读写，selected99–103用当前ID查all；remove120–124删除已选项时清""。 |

176行完整文件已读，原parse/gcd/add/remove/save/constrain/square完整体和前节草稿/比例设置消费者对应。真实生产链是Settings绑定/分区save→selectedID/customItems→ScreenshotManager原选区宿主创建处515–517把选定宽高/label复制进overlay→`private func constrained(_ point: NSPoint, from start: NSPoint, event: NSEvent) -> NSPoint`474–484按lockedRatio约束，未锁比例时才按Shift取正方形。覆盖/关窗仅涉及原overlay已有生命周期；这里的字符串/整数比值不会持截图背板或额外像素。

本节必要消费切片实际版：`ScreenshotOverlay.swift=02befd7159075546e4021dd23d0228db3b8a436a`（constrained474–484）、`ScreenshotManager.swift=000125b99d3809435d674e0c6b7831d0d34`（515–522，完整创建/退出执行体复用原包）、`CaptureModule.swift=261738798ec0e446cc3d20a8cab058cb05594903`（18–30的原FRSET_CAPTURE_NAMEPROBE分支）。三文件实际定向源码diff均0；探针只作原有消费者对应，不运行、不计新增业务执行体。实际UI字段仍按原主线程事件读取/提交，比例数据类型没有新队列/任务。

### file=Features/Capture/Screenshot/CaptureFileName.swift（4键）

| owner | kind | name | 完整signature | 原line | 初值、真实消费者和生命周期 |
|---|---|---|---|---|---|
| CaptureFileName | let | keyTemplate | `static let keyTemplate` | 23 | "capture.fileName.template"；template30–36用同键读取/设置；空白模板在getter返回defaultTemplate；草稿分区save79写template。 |
| CaptureFileName | let | keyCounterDay | `static let keyCounterDay` | 24 | "capture.fileName.counter.day"；nextSequence(date:)153–164按POSIX yyyyMMdd读旧日、决定是否从0开始，然后写当前日。 |
| CaptureFileName | let | keyCounterValue | `static let keyCounterValue` | 25 | "capture.fileName.counter.value"；同一nextSequence159读取当前日整数、160递增、162写回，返回展开用序号。常量自身无跨任务上下文或缓存。 |
| CaptureFileName | let | defaultTemplate | `public static let defaultTemplate` | 28 | "Screenshot-{yyyy}-{MM}-{dd}-{HH}{mm}{ss}-{random:3}"；template空白/未设默认、isDefault、草稿Values默认、命名TextField placeholder及恢复默认消费。固定字符串没有图片引用。 |

当前template30–40、make47–56、preview59–65和nextSequence153–164完整读取，原expand/sanitize执行体与STITCH-FILENAME-MODE包734及后续FIXED的mode入参链复用。设置预览明确传consumeSequence:false，正式命名按原参数传入mode/date/pixelSize；本节只补四个静态声明身份，不重做已交手动长图“long”模式或全局currentModeTag改动。名称处理是调用方同步函数，无新取消句柄/CGImage所有者。

### file=Features/Capture/Screenshot/CaptureToolbarStyle.swift（1键）

| owner | kind | name | 完整signature | 原line | 初值、真实消费者和生命周期 |
|---|---|---|---|---|---|
| CaptureToolbarStyle | let | preferenceKey | `public static let preferenceKey` | 37 | "capture.toolbar.style"；current40–47读字符串、默认/未知值回.pillBar，setter存rawValue；正式动作panel.present323读.current→model.style→工具条bar三布局。 |

48行完整文件已读；正式动作模型/设置预览的style消费、悬停取消、焦点与透明度证据沿6607–6676节，不重复计31键。这里只补偏好键；静态类型与三个枚举值没有图像/Task状态。

13键建议REVIEWED_OK，新增确定源码缺陷0，业务源码diff=0；稳定后停写。本轮累计53个原stored新键/7文件。本节后剩余117键/8文件（OCRNotify7、ColorValuePanel8、DelayedCaptureHUD6、ElementSnap4、Eyedropper20、ScreenshotOverlay44、CaptureWorkflow24、WorkflowSettingsPane4）；均是当前原表扣已交后的实际stored队列，不把6项DECLARATION或原实机TODO加进来。继续相邻提示窗/延时HUD，不等待新授权。

## CaptureOCRNotify7／DelayedCaptureHUD6：13个原stored声明稳定增量

本节接前53键后的相邻文件，当前原CSV13行均NOT_REVIEWED、reviewed_revision空，共同字段`module=Capture,has_body=0,property_kind=stored,accessors="",feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。源码完整文件只读，必要消费者补缺边；两者此前完整执行体/历史修复继续沿原版，不另记新FIXED。

| 实际file（源码根apps/FrsetNext/Sources/） | 实际文件阅读版 | 工作区源码diff |
|---|---|---|
| Features/Capture/Screenshot/CaptureOCRNotify.swift | 7ae562053943a2744860aa7b343aaafd252da70a | 0 |
| Features/Capture/Screenshot/DelayedCaptureHUD.swift | 85b9f7b9b12117c25c9abc02785a398b191af08d | 0 |

### file=Features/Capture/Screenshot/CaptureOCRNotify.swift（7键）

| owner | kind | name | 完整signature | 原line | 初值、真实消费者与退出 |
|---|---|---|---|---|---|
| CaptureOCRNotify | let | keySilent | `static let keySilent` | 13 | "capture.ocr.silent"；isSilent17–20用Bool默认false读写；前节草稿current及OCR分区save86、ScreenshotManager1449消费，静态字符串无图像所有权。 |
| CaptureOCRNotify | let | keySeconds | `static let keySeconds` | 14 | "capture.ocr.notifySeconds"；seconds23–26以Int默认4读，setter按2...12收范围；前节Stepper和save87提交，show31读取作为本轮等待秒数。 |
| OCRNotePanel | let | shared | `static let shared` | 40 | 初值OCRNotePanel()，类与CaptureOCRNotify.show均@MainActor；首次show取单例，contentView及控件随该复用面板保留。原styleMask为borderless/nonactivating，canBecomeKey/Main均false。 |
| OCRNotePanel | let | label | `private let label` | 42 | 初值空NSTextField，init72–76配置并加入host；show91–93换平铺文字；fadeOut只隐藏，当前字符串留到下次show覆盖，生命周期归单例，无源截图CGImage/Data。 |
| OCRNotePanel | let | icon | `private let icon` | 43 | NSImageView()，init67赋系统text.viewfinder图标、70加入host；固定系统素材随单例持有，生产调用只传文字，不接收截图像素。 |
| OCRNotePanel | var | presentToken | `private var presentToken` | 44 | 初值0；show104递增并把token带入hideTask；fadeOut125完成块只在代次相等时orderOut/恢复alpha。原2026-11-25修复已在，不重复改动。 |
| OCRNotePanel | var | hideTask | `private var hideTask: Task<Void, Never>?` | 45 | 默认nil；show100取消上一Task，112–116存新Task，弱self；原sleep之后114检查Task.isCancelled，再fadeOut(token:)。本轮完成句柄留槽至下次覆盖，不持截图或原OCR imageData。 |

130行完整文件与show/fadeOut完整体已读。真实生产入口仅ScreenshotManager.recognize分支1449–1452：`CaptureOCRNotify.isSilent && !forceWindow && !autoTranslate && !inline`成立时copyOCRText()→show(text:)→return；其recognitionTask1416显式@MainActor，await OCR1425之后1426校验Task取消/原captureGeneration才发布。教程active/historyPath、强制窗口/翻译/inline与原消费链不改、不重做旧修复。

连续show先取消旧等待Task，presentToken另覆盖旧淡出完成块；两种异步归属均有原处理。面板隐藏不清label或销毁单例，这一真实持有出口按源码列明；传入对象只有String，不能据此推导全屏图片或现场内存。实机连发时淡入淡出/焦点与资源释放时点继续原TODO，本批不触发UI。

### file=Features/Capture/Screenshot/DelayedCaptureHUD.swift（6键）

| owner | kind | name | 完整signature | 原line | 初值、真实消费者与退出 |
|---|---|---|---|---|---|
| DelayedCaptureController | let | shared | `static let shared` | 12 | DelayedCaptureController()，private init19；ScreenshotManager.captureDelayed861–863与CaptureDeepLink.handle的delayed分支419–423取同一控制器，保留单实例倒计时。 |
| DelayedCaptureController | var | hud | `private var hud: DelayedCountdownWindow?` | 14 | 默认nil；start23先cancel，27–30新建/显示并赋槽；cancel56–57与finish67–68均orderOut后nil，再结束或转captureFullScreen。只存数字HUD，不存截图CGImage/Data。 |
| DelayedCaptureController | var | timer | `private var timer: Timer?` | 15 | 默认nil；start40存1秒repeats Timer，closure弱self；每tick减remaining，0时finish；cancel53–54/finish64–65 invalidate并nil。 |
| DelayedCaptureController | var | keyMonitor | `private var keyMonitor: DeleteKeyMonitor?` | 16 | 默认nil；start32–39存monitor，handler弱self；右键/Esc/Delete触发cancel(withToast:true)；cancel55/finish66清槽，monitor.deinit移除NSEvent token。 |
| DelayedCaptureController | var | remaining | `private var remaining` | 17 | 初值0；start24–25取max(1,seconds)赋值，窗口先showValue(total)；Timer42递减，<=0 finish，否则更新HUD。重启倒计时先取消旧Timer并覆盖remaining。 |
| DelayedCountdownWindow | let | label | `private let label` | 82 | 空NSTextField；init106–110设88pt等宽数字并119加入container；showValue129–131只写整数String；生命周期随对应HUD窗口。 |

132行完整文件已读。完整start22–49、cancel52–61、finish63–70及窗口init84–124/showValue129–131没有异步抓帧Task；Timer在start的当前RunLoop注册、闭包直接执行，控制器本身无actor注解。当前入口为主面板CaptureSectionView80的原UI按钮→manager.captureDelayed()、CaptureModule.capture(.delayed)241，以及App URL分流→CaptureDeepLink.handle(url:)419–423；这里按实际同步调用/RunLoop记录线程，不另造后台取消或新代次。

关键释放补边：ScreenshotOverlay中的`DeleteKeyMonitor.init(handler: @escaping (NSEvent) -> Bool)`14–20把本地keyDown/rightMouseDown token留monitor，事件闭包弱self；`deinit`22–24调用NSEvent.removeMonitor。倒计时cancel/finish清keyMonitor即可走原移除出口。HUD两个退出均清控制器强引用，窗口最终析构/玻璃资源成本沿原实机TODO；手势、激活、玻璃、原秒数不改。

必要消费者实际读取版：ScreenshotManager=`000125b99d3809435d674e0c6b7831d0d34`；ScreenshotOverlay=`02befd7159075546e4021dd23d0228db3b8a436a`；CaptureHistoryView=`4764a1ec66dba63f5022966616dfed93debbcc8b`；CaptureModule=`261738798ec0e446cc3d20a8cab058cb05594903`；CaptureSectionView=`cb7c2c5b28b0aa78d80074301e6a3bcd8584254e`；App/FrsetNextApp.swift=`0f00f957bfc80946ee0516fb2d7412295f0f78fa`（599–602的现有capture URL分流切片）。本节必要切片与前已有完整执行体复用，相关实际工作区diff均0；不重读App/History完整体，也不增加其声明数。

13键建议REVIEWED_OK；新增确定源码缺陷0、业务源码diff=0。本节完整回读后停写，连同本轮前三节共66个原stored新键/9文件。已稳定53键继续6678–6815，不能因本节新交付重新计原body或6项DECLARATION。下一剩余为ColorValuePanel8、ElementSnap4、Eyedropper20、ScreenshotOverlay44、CaptureWorkflow24、WorkflowSettingsPane4，共104键/6文件；按当前CSV再扣已稳定证据，继续相邻完整文件。当前正式send_input在ALL_TOOLS实际枚举为空，路径与行段留本线程供主协调转唯一整合者Plato，原MD为本代理唯一写入文件。

## ColorValuePanel8／ElementSnap4：12个原stored声明稳定增量

范围更新：Workflow24+WorkflowSettingsPane4已由主协调划A/原20只读；本代理后续不读这两份源码，业务源码唯一作者边界沿主协调安排。A可复用当前原CSV这两文件has_body=1的原执行体记录及review_note，保留原70030300、b37338950add598839924576672b4f0c1a688370、20261125和70030300+fix3阅读标识，不抬成当前文件版。尤其`CaptureWorkflowRunner.public func imageCaptured(url: URL, data: Data)`、`private func run(_ workflow: CaptureWorkflow, url: URL, data: Data, from startIndex: Int = 0, context: Context? = nil) -> StepFailure?`、`private func perform(_ step: WorkflowStep, data: Data, ctx: inout Context) throws`均原REVIEWED_OK/70030300；`WorkflowSettingsContent.private func workflowBlock(index: Int) -> some View`保留FIXED/70030300+fix3。原MD6407还有OCRService.shared→CaptureWorkflow识别消费映射。此处只交原记录引用，不计A的28键或新执行体。

当前原表排除已稳定66键、A28键与DECLARATION后，本代理实际76键/4文件；本节读其中12键。共同原字段`module=Capture,has_body=0,property_kind=stored,accessors="",feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`，原行NOT_REVIEWED、reviewed_revision空。已有ColorValueView.body/格式化/close及ElementSnap执行体证据直接沿原CSV，当前仅补声明、初始化和缺失持有边。

| 实际file（源码根apps/FrsetNext/Sources/） | 实际文件阅读版 | 当前源码diff |
|---|---|---|
| Features/Capture/Screenshot/ColorValuePanel.swift | 44d4a327a95180af6e9562fae64a66563b37ac5b | 0 |
| Features/Capture/Screenshot/ElementSnap.swift | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | 0 |

### file=Features/Capture/Screenshot/ColorValuePanel.swift（8键）

| owner | kind | name | 完整signature | 原line | 初值、实际消费者、关闭与替换 |
|---|---|---|---|---|---|
| ColorValueView | let | color | `let color: NSColor` | 32 | Controller.show147–151从参数赋成员；格式化HEX/RGB/HSB用于body/formatRow，不保存原截图CGImage。生产来源是Eyedropper完成后的NSColor，353–354仅传颜色/历史。 |
| ColorValueView | let | recentColors | `let recentColors: [String]` | 33 | 同一show参数赋值；历史按钮78传所选HEX给onPickRecent。上游Eyedropper.pushRecentColor372–377去重置顶并截10；数组元素是String，不接原屏幕快照。 |
| ColorValueView | let | onCopy | `let onCopy: (String) -> Void` | 34 | show152–160建立闭包；formatRow107传格式化String；原NSPasteboard写失败提示/成功提示保留。闭包不捕获截图或controller。 |
| ColorValueView | let | onPickRecent | `let onPickRecent: (String) -> Void` | 35 | show161–169建立，只把所选HEX写剪贴板并显示原结果提示；按钮78调用；这里没有再抓屏或改变传入color的行为。 |
| ColorValueView | let | onClose | `let onClose: () -> Void` | 36 | show170传weak self的close闭包，body57调用；UIView不经该闭包强留controller。 |
| ColorValuePanel | var | onClose | `var onClose: (() -> Void)?` | 135 | 初值nil；show192赋weak self关闭回调；cancelOperation137把Esc交同一路close。 |
| ColorValuePanelController | let | shared | `public static let shared` | 141 | 单例构造、private override init144；Eyedropper的完成块353读取；保留控制器本身，面板另由可清槽持有。 |
| ColorValuePanelController | var | panel | `private var panel: NSPanel?` | 142 | 初值nil；show148先close旧，194赋新panel；close213–214先取局部p并清槽，216–220原动画完成后仅对p orderOut/reset/unregister。新show不会被旧动画完成块改写当前panel槽。 |

当前show缺边147–180/190–204与close212–221已补读，原240行文件其它body/格式化完整体沿原CSV：ColorValueView.body与canBecomeKey为b37338950add598839924576672b4f0c1a688370；show/close等为70030300，阅读标识分别保留。TransientWindowCenter注册200–203弱self/weak panel并校验self.panel===panel；失焦206–209经原requestDismiss，Esc/按钮/外点闭合到close。

真实持有是controller→当前panel→NSHostingView→颜色/字符串/回调。关闭动画局部p暂时持旧视图，到完成块清注册后结束该局部持有；本节只判定源码强引用出口，AppKit最终析构/交互成本继续实机TODO。直接上游Eyedropper实际当前文件版`33b62b09ec7b0cb5cefcf64830eb43d7353d8a6a`；本次只补颜色交接353–354与历史372–377，旧finish/buildPickerWindow全文继续原MD968证据，不复审未变执行体。

### file=Features/Capture/Screenshot/ElementSnap.swift（4键）

| owner | kind | name | 完整signature | 原line | 初值、实际消费者、生命周期 |
|---|---|---|---|---|---|
| ElementSnapHit | let | rect | `let rect: CGRect` | 18 | snap在50/56/62/72返回时由AX frame经toCocoa构造成全局点坐标矩形；ScreenshotOverlay.elementHit615–620换成本视图矩形，再存highlightedElement元组。只交CGRect，不把AXUIElement或图片交给覆盖层。 |
| ElementSnapHit | let | label | `let label: String` | 20 | 同四个构造点调用label(of:)得到角色/标题；elementHit619一起复制到元组、drawSnapHighlight显示；下一次命中覆盖、重置451清nil。 |
| ElementSnapEngine | let | minSize | `private static let minSize` | 26 | CGSize(width:24,height:12)，单位pt；snap49/55/71与deepestElement90筛小控件；AX窗口回退为原独立路径。没有缓存、图像或Task。 |
| ElementSnapEngine | let | maxDepth | `private static let maxDepth` | 28 | Int12；父链hops69和子树depth86共用上限；函数局部AX对象在查询内使用，没有静态AX持有槽。 |

当前声明16–35、四个构造/常量使用点和覆盖层缺边已读，snap/deepestElement完整体沿原表70030300阅读证据。原完整签名`static func snap(atCocoaGlobal point: NSPoint) -> ElementSnapHit?`、`private static func deepestElement(in element: AXUIElement, atAXPoint point: CGPoint, depth d: Int) -> AXUIElement?`均保持NEEDS_MEASUREMENT：主线程同步AX跨进程查询，调用方已有90ms节流，但单次多AX往返耗时未测。四个stored声明的初始化/消费者已闭合，不改变这两执行体状态、不新增缓存或重做采样。

实际消费切片ScreenshotOverlay版`02befd7159075546e4021dd23d0228db3b8a436a`：mouseMoved493–497按0.09秒更新，elementHit615–620调用引擎后只返(rect,label)，原重置451清nil；直接消费者完整鼠标执行体沿旧证据复用。保留Cocoa点坐标、原坐标换算、Retina/手势工作流。

12个原stored身份建议REVIEWED_OK，新增确定源码缺陷0、业务源码diff=0。原AX两个NEEDS_MEASUREMENT继续量测TODO；本节稳定回读后停写。累计本轮新增稳定78键；A28另计，本代理剩Eyedropper20与ScreenshotOverlay44，共64键/2文件。下一先补取色器的初始化/任务代次/快照与光标退出，再闭合覆盖层声明，继续沿原MD交付。

## Eyedropper20：原stored声明与取色会话持图出口稳定增量

实际原file=`Features/Capture/Screenshot/Eyedropper.swift`（源码根apps/FrsetNext/Sources/），当前文件阅读版`33b62b09ec7b0cb5cefcf64830eb43d7353d8a6a`，实际工作区源码diff=0；与原MD968/4195完整执行体证据同版，复用、不重审全文件。仅补1–23、182–185、217–236声明/初值与新字段缺失消费者引用。20行原表均NOT_REVIEWED、reviewed_revision空，共同`module=Capture,has_body=0,property_kind=stored,accessors="",feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。

### owner=EyedropperView（7键）

| kind | name | 完整signature | 原line | 初值、实际使用与退出 |
|---|---|---|---|---|
| let | labelFont | `private static let labelFont` | 9 | NSFont.monospacedSystemFont(size:12,weight:.medium)；静态labelAttrs10–12持有同一字体，原F0343绘制缓存继续保留，不新建每帧字体。 |
| let | labelAttrs | `private static let labelAttrs: [NSAttributedString.Key: Any]` | 10 | 初始font=labelFont、foregroundColor=.white；draw147复用属性字典计算/画文字；没有截图或会话捕获。 |
| let | snapshot | `private let snapshot: CGImage?` | 15 | init24–32接当前屏幕CGImage；绘制放大镜直接使用；与本视图同寿命，非单例静态图像槽，替换会话通过替换窗口/视图进行。 |
| let | buffer | `private let buffer: RGBABuffer?` | 17 | 同init由输入图调用ImageProcessor.rgbaBuffer生成；pixel37–45/colorAt读取单点颜色。RGBABuffer.pixels独立像素数组，和原CGImage确为两种用途的数据，不以两个引用计两张图。 |
| var | currentPoint | `private var currentPoint: NSPoint?` | 18 | 默认nil；mouseMoved58用view坐标覆盖，draw81读；视图释放时结束，仅点值。 |
| var | currentColor | `private var currentColor: NSColor?` | 19 | 默认nil；mouseMoved59–60从pixel生成NSColor，draw82用它；只留最近颜色，不留源图provider。 |
| var | onPick | `var onPick: ((NSColor?) -> Void)?` | 22 | 默认nil；buildPickerWindow327赋weak self/weak window闭包，鼠标单击68/70、右键75、窗口close201/Esc207用颜色或nil完成。回调先核窗口身份与本轮取消，再允许发布。 |

### owner=EyedropperWindow（1键）

| kind | name | 完整signature | 原line | 初值、实际使用与退出 |
|---|---|---|---|---|
| let | pickerView | `let pickerView: EyedropperView` | 182 | init185创建唯一EyedropperView(frame:屏幕点尺寸,snapshot:本轮图)，194也设为contentView；这是同一视图的两条引用，不是两次RGBA分配。close/Esc调用它的onPick；窗口实际释放时解除该视图及图像/缓冲持有。 |

### owner=Eyedropper（12键）

| kind | name | 完整signature | 原line | 初值、任务/发布与释放 |
|---|---|---|---|---|
| let | shared | `public static let shared` | 215 | Eyedropper()单例；主面板picker原StateObject与程序化bridge复用；该字段不直接存屏幕图，活动窗口由window槽持有。 |
| var | isPicking | `@Published public private(set) var isPicking` | 217 | 初值false；beginSnapshot308及buildPickerWindow358设true，finish289设false；主面板/原观察者消费进行态。 |
| var | hex | `@Published public var hex: String` | 218 | 初值空String；有效onPick333写格式化HEX，主面板与原脚本消费者显示/返回；finish后保留最近结果文本。 |
| var | rgbText | `@Published public var rgbText: String` | 219 | 初值空String；onPick334写RGB文本；只保留颜色结果，换次取色覆盖。 |
| var | message | `@Published public var message: String?` | 220 | 默认nil；权限失败251/273、快照失败316、复制结果339/342或取消347更新；主面板body26已有消费证据。 |
| var | recentColors | `@Published public private(set) var recentColors: [String]` | 222 | 初始[]，private init236读UserDefaults；有效取色pushRecentColor372–377去重置顶、截10、回存；结果面板只接字符串数组，不接屏幕图。 |
| var | window | `private var window: EyedropperWindow?` | 224 | 默认nil；buildPickerWindow357赋当前窗口，finish287–288 orderOut后nil；onPick先校验self.window===回调window，旧窗口不会发布新会话状态。 |
| var | sessionGeneration | `private var sessionGeneration` | 225 | 初值0；finish286递增；start244在Task入队前捕获，245/249前后守卫；pickColor266/269/271与抓帧314守卫同代次，过期权限/快照结果不能建窗。 |
| var | snapshotCancellation | `private var snapshotCancellation: DispatchWorkItem?` | 227 | 默认nil；程序化pickColor264接每请求对象，手动beginSnapshot309–310复用或创建本轮对象；captureScreenAdaptive313查询isCancelled，返回314再核取消/代次；finish284–285 cancel后nil。对象身份保留到会话关闭，原带token的finish隔离旧请求取消。 |
| var | pendingPick | `private var pendingPick: ((String?) -> Void)?` | 229 | 默认nil；pickColor265存完成者；成功onPick350 resolvePending(hex)，取消/失败finish291 resolvePending(nil)；resolvePending365–368先取局部并清槽再调用，避免同一等待者二次恢复及闭包长留。 |
| var | wantsValuePanel | `private var wantsValuePanel` | 231 | 初值false；手动start243设true、程序化pickColor263设false；有效onPick331先取本轮值，finish后352–354据此只为手动颜色弹原值面板。 |
| let | keyRecentColors | `private static let keyRecentColors` | 233 | "capture.eyedropper.recent"；init236读历史、pushRecentColor377回存；静态偏好键无图像生命周期。 |

### 复用完整执行体、取消归属及图像所有权

原表完整签名分别是`public func start()`（240）、`public func pickColor(cancellation: DispatchWorkItem? = nil, completion: @escaping (String?) -> Void)`（260）、`public func finish(_ color: NSColor?, cancellation: DispatchWorkItem? = nil)`（282）、`private func buildPickerWindow(on screen: NSScreen, snapshot: CGImage?)`（325）；原reviewed_revision均保留d6bb6a1047ecdd399bfadf2c9fa52f116f558e31。窗口close原FIXED/e0a3130ae8c54c9753c5aa11172a92f63ea8b5c2保留。实际当前33b62版同版全文/必要边见原MD968–989和4195，不用新声明版覆盖旧执行体阅读版。

程序化直接消费者为EyedropperBridge.swift，当前实际文件版`d6bb6a1047ecdd399bfadf2c9fa52f116f558e31`，原表`EyedropperPickBridge / func / pickColor / public static func pickColor() async -> String?`已REVIEWED_OK/同版。原完整记录含withTaskCancellationHandler：每请求唯一DispatchWorkItem；主线程排队开始前消费取消；33传同一对象到Eyedropper.pickColor，onCancel39先cancel、40–41主线程finish(nil,cancellation:同对象)。本次只复核该消费者缺边，不重读完整bridge。取消对象身份、会话代次、continuation清槽为原同一条通道，不加另一取消层。

真实像素链：captureScreenAdaptive结果→buildPickerWindow→一个EyedropperWindow.pickerView（也是contentView）→snapshot及独立RGBABuffer。原ImageProcessor92–135/MD4180–4195已证实RGBA构建中raw缓冲绘制后Array复制、defer释放raw；返回数组按真实写入/COW语义处理，局部同名变量不算新像素副本。绘放大镜用CGImage、颜色取样用RGBA，两者当前都有消费。视图用buffer宽高/视图点尺寸换算采样，保持Retina语义。

手动/程序化新请求先finish，权限Task捕获旧generation后await、发布前再次守卫；抓帧也以本轮取消对象和generation守卫。有效选色/右键/Esc/关闭/失败都进原finish或resolvePending出口；window清槽、等待闭包清槽，过期快照不建窗口。AppKit最终窗口析构、RGBA/原图实际峰值与后台取消返回时点继续原量测TODO，不据这些静态持有推算现场2GB。

20个原stored声明建议REVIEWED_OK；新增确定源码缺陷0、业务源码diff=0。完整证据回读后本节停写；本轮新稳定累计98键/12文件，A的28键另计，本代理只余ScreenshotOverlay44。下一包仅补该文件真实声明/直接持有出口，原AX耗时等NEEDS_MEASUREMENT保持。

## ScreenshotOverlay44：原stored声明、同图引用与关窗清槽稳定增量

原file=`Features/Capture/Screenshot/ScreenshotOverlay.swift`（源码根apps/FrsetNext/Sources/），实际文件阅读版`02befd7159075546e4021dd23d0228db3b8a436a`，源码工作区diff=0。当前原表实际44行均`NOT_REVIEWED,has_body=0,property_kind=stored,accessors=""`；共同`module=Capture,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md`。旧执行体及FIXED标签保留，不将观察属性snapshot重复算进44声明。

### DeleteKeyMonitor2／ScreenshotMagnifierView3／ScreenshotMagnifierContainerView2（7键）

| owner | kind | name | 完整signature | 原line | 初值、消费者及释放 |
|---|---|---|---|---|---|
| DeleteKeyMonitor | var | monitor | `private var monitor: Any?` | 10 | 初值nil；init14–20存NSEvent本地keyDown/rightMouseDown token，事件闭包weak self；deinit22–24 removeMonitor。视图/倒计时控制器各自持有该对象，随实际清槽/析构走原移除路径。 |
| DeleteKeyMonitor | let | handler | `private let handler: (NSEvent) -> Bool` | 11 | init接调用者闭包；Overlay.init350以weak self建处理器，Esc/Delete/右键取消整次截图，Return只处理event.window===self.window；不反向强留view。倒计时消费者沿MD6855，不重计。 |
| ScreenshotMagnifierView | var | snapshot | `var snapshot: CGImage?` | 31 | 默认nil；容器update99接覆盖层同一个CGImage，draw42–64取局部image并绘裁剪小块；小块不逃逸到stored。root.installSnapshot184在源图为nil时清该槽。 |
| ScreenshotMagnifierView | var | samplePoint | `var samplePoint: CGPoint` | 33 | 初值.zero；容器update104按snapshot像素尺寸/视图点尺寸换算并翻转y，draw以左上原点像素点取块，保留Retina点/像素关系。 |
| ScreenshotMagnifierView | var | zoom | `var zoom: CGFloat` | 35 | 初值8；draw42守zoom>0，46以bounds.width/zoom得采样边长；只影响放大倍率，不存新屏幕帧。 |
| ScreenshotMagnifierContainerView | let | magnifierView | `let magnifierView` | 73 | 初值ScreenshotMagnifierView()，容器持有唯一放大视图；layout94给内框、update99–104传同图和采样点；主覆盖层持有容器，源清槽同步清其图像槽。 |
| ScreenshotMagnifierContainerView | let | inset | `private let inset: CGFloat` | 74 | 初值4pt；layout94以bounds.insetBy布局内部放大视图，不是图片裁剪/缩放缓存。 |

### owner=ScreenshotOverlayView（30键）

| kind | name | 完整signature | 原line | 初值、实际消费与退出 |
|---|---|---|---|---|
| var | recentClipboardHint | `var recentClipboardHint: String?` | 136 | 默认nil；Manager.makeOverlay513只在toolbar flow赋文本；原drawHint文案消费/单槽hintCache排版，不接剪贴板图片。 |
| var | presentedAt | `var presentedAt: UInt64` | 139 | 初值0；Manager.showOverlays487赋同一t0，noteFirstInput143–146按DispatchTime.uptimeNanoseconds记首次真实输入距显示请求；不是合成呈现计时。 |
| var | didLogFirstInput | `private var didLogFirstInput` | 140 | 初值false；noteFirstInput143–144在有锚点时置true，后续输入不重复记；新view重置，无后台任务或定时器。 |
| let | labelFont | `private static let labelFont` | 149 | NSFont.systemFont(size:12,weight:.medium)，原F0553字体缓存供labelAttrs/drawSizeLabel复用；静态无截图捕获。 |
| let | labelAttrs | `private static let labelAttrs: [NSAttributedString.Key: Any]` | 150 | 初值font=labelFont、foregroundColor=.white；大小标签复用；不随鼠标新建字典，无图像值。 |
| var | onCommit | `var onCommit: ((CGRect) -> Void)?` | 156 | 默认nil；mouseUp541发视图内左下原点pt矩形；Manager.makeOverlay原weak self/window闭包接finishRegion，长图选区同型回调沿MD3594。不在该参数中复制像素。 |
| var | onCancel | `var onCancel: (() -> Void)?` | 157 | 默认nil；keyMonitor355/357、无效选区538调用；Manager弱self取消/长图弱self取消沿原包；关窗后原持有者清数组，不增另一取消通道。 |
| let | snapshotView | `private let snapshotView` | 169 | NSView()；init加入底层，installSnapshot180–183把当前同一CGImage交layer.contents并设隐藏；layout196仅frame变化才赋；置源nil时contents同步nil。 |
| let | dimView | `private let dimView` | 171 | NSView()；init设置静态压暗层并加入层级；layout197按bounds变化赋frame；该字段没有项目级屏幕像素数组或CGImage重绘。 |
| var | crosshairLayer | `private var crosshairLayer` | 173 | CAShapeLayer()；init336–340设描边/无填充/初始hidden并加sublayer，后续只更新准线路径；layout199–203禁隐式动画改frame。 |
| let | canvas | `private let canvas` | 175 | OverlayCanvas()；init342–345赋weak owner并加view；只drawCanvas提示/高亮，局部失效，不存截图。 |
| var | hintCache | `private var hintCache: (key: String, text: NSAttributedString, size: NSSize)?` | 177 | 默认nil；drawHint786–795比较key并替换唯一(text,size)元组；不是增长字典或像素缓存，随view释放。 |
| var | startPoint | `private var startPoint: NSPoint?` | 224 | 默认nil；mouseDown410写起点，拖动/比例约束读取，mouseUp defer521清nil；值以view点坐标保存。 |
| var | currentPoint | `private var currentPoint: NSPoint?` | 225 | 默认nil；mouseDown411、拖动458/462/465、移动490及mouseUp513/515覆盖；defer522清nil，画框/准线读取。 |
| let | magnifier | `private let magnifier` | 226 | ScreenshotMagnifierContainerView(frame:120×120pt)；init347–348隐藏并加view，拖动显示/更新；installSnapshot185每次装图先隐藏，184源nil时同时清其image槽。 |
| var | keyMonitor | `private var keyMonitor: DeleteKeyMonitor?` | 227 | 默认nil；init350赋唯一监视器，handler弱view；不强留overlay，实际view析构释放monitor后走removeMonitor。关窗的图片清槽不依赖token何时析构。 |
| var | draggingRegion | `private var draggingRegion` | 231 | 初值false；mouseDown412复位，超过原死区448设true，mouseUp defer523复位；区分框选/单击，不变手势。 |
| var | onDesktopCommit | `var onDesktopCommit: (() -> Void)?` | 235 | 默认nil；mouseUp564在原空白桌面分支调用；Manager原弱self/window处理整屏，类型无图像参数。 |
| var | onWindowCommit | `var onWindowCommit: ((CGRect, CGWindowID, CGPoint) -> Void)?` | 238 | 默认nil；mouseUp557发AX矩形+id0，559发窗口矩形/真实ID，点为globalPoint；Manager现有窗口职责接收，原裁剪/原生捕获工作流不变。 |
| var | onWindowsCommit | `var onWindowsCommit: (([(rect: CGRect, windowID: CGWindowID, clickPoint: CGPoint)]) -> Void)?` | 240 | 默认nil；commitMultiWindows375交值类型条目数组；Manager原多窗口链消费。仅矩形/ID/坐标，不是多张图片。 |
| var | lockedRatio | `var lockedRatio: CGSize?` | 243 | 默认nil；Manager.makeOverlay原比例配置赋值，constrained474–484读宽:高比；是无量纲比例值，沿MD6794旧完整约束体，不另读/改原比例模型。 |
| var | lockedRatioLabel | `var lockedRatioLabel: String?` | 245 | 默认nil；同配置赋原比例标签，drawSizeLabel884读取；只影响文字，保留原筛选/像素尺寸显示语义。 |
| var | multiSelected | `private var multiSelected: [WindowHit]` | 248 | 初值[]；toggleWindowSelection427–431按ID增删并记录clickPoint；commitMultiWindows370–375先映射条目、374清数组后交付；拖动452清旧勾选，draw消费计数/标签。 |
| var | suppressWindowCommit | `private var suppressWindowCommit` | 250 | 初值false；⌘点选405置true，mouseUp519读取后在defer525复位，防同一次抬鼠又重复交付；无Task。 |
| var | windowHits | `private var windowHits: [WindowHit]` | 259 | 初值[]；init接预置列表，参数nil才349同步回退枚举；replaceWindowHits268–270接受非空新列表覆盖。生产每会话后台枚举的现有代次/发布链沿Manager完整证据；不加额外guard。 |
| var | highlightedWindow | `private var highlightedWindow: WindowHit?` | 260 | 默认nil；mouseMoved492按viewRect命中赋值，mouseDown409另存按下态；拖动450清nil；原绘制/窗口单击消费。 |
| var | highlightedElement | `private var highlightedElement: (rect: CGRect, label: String)?` | 273 | 默认nil；mouseMoved497接AX命中元组，拖动451清nil；无AXUIElement/截图对象逃逸，ElementSnap四字段沿MD6889–6902。 |
| var | lastAXQuery | `private var lastAXQuery: TimeInterval` | 274 | 初值0；mouseMoved495–497及updateSnapHighlight592–594共用0.09s节流；只保存Date秒值。原AX单次耗时NEEDS_MEASUREMENT不变。 |
| var | highlightedAtMouseDown | `private var highlightedAtMouseDown: WindowHit?` | 276 | 默认nil；mouseDown409复制当前命中，拖动449及mouseUp defer524清nil；保留原单击窗口判定，不固定图像。 |
| var | snapHighlight | `private var snapHighlight: (rect: CGRect, label: String)?` | 279 | 默认nil；updateSnapHighlight588在不适用时nil、599置新值；区域吸附/绘制取同一(rect,label)，无静态图像缓存。 |

### WindowHit4／OverlayCanvas2／ScreenshotOverlayWindow1（7键）

| owner | kind | name | 完整signature | 原line | 构造、消费与释放 |
|---|---|---|---|---|---|
| WindowHit | let | globalRect | `let globalRect: CGRect` | 253 | collectWindowHits306接CG窗口信息换算Cocoa全局pt矩形；viewRect用于命中/高亮，提交前转视图矩形；值字段不存窗口位图。 |
| WindowHit | let | windowID | `let windowID: CGWindowID` | 254 | 同306接wid；选择按ID增删，窗口/多窗口提交交原捕获方；整数ID不持有CGImage/provider。 |
| WindowHit | let | label | `let label: String` | 255 | 305按owner/name拼接，306赋值；高亮/多选标签消费；无图片。 |
| WindowHit | var | clickPoint | `var clickPoint: CGPoint?` | 256 | 初值nil；⌘点选430–431构造条目时写globalPoint，commitMultiWindows370–373用原点击点或矩形中点；保持窗口路由。 |
| OverlayCanvas | var | owner | `weak var owner: ScreenshotOverlayView?` | 917 | 默认nil；父init342赋self；draw923经owner?.drawCanvas回调，弱引用避免父canvas互留；hitTest922返回nil，输入仍交根view。 |
| OverlayCanvas | var | lastHighlightBounds | `var lastHighlightBounds: CGRect` | 919 | 初值.zero；局部失效695–699取previous、存current，按union扩大2pt请求重绘；仅CGRect，不是上一帧bitmap。 |
| ScreenshotOverlayWindow | let | overlayView | `let overlayView: ScreenshotOverlayView` | 930 | init933–934创建唯一根view，946也设contentView，947传源snapshot；同一对象两引用。Manager.overlays/长图selectionOverlays持该window，退出按各自原closeOverlays/closeSelectionOverlays清持有。 |

### 原执行体身份与真实图片/取消出口

观察属性`ScreenshotOverlayView / var / snapshot / var snapshot: CGImage?`原`has_body=1,property_kind=observed,REVIEWED_OK/81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be`，不是本节44个普通stored新身份。其didSet163–165→`private func installSnapshot()`179–186（原FIXED/同81e1版）把源图赋snapshotView.layer.contents；置nil再清magnifier.magnifierView.snapshot。根snapshot、图层contents和放大镜snapshot是同图引用，赋值中没有另一次ImageProcessor全屏成图；放大镜draw的临时cropping块仅用于该次绘制，未存入新持有槽。

主截图原完整退出链继续MD755：`ScreenshotManager.private func closeOverlays()`逐窗orderOut并把overlayView.snapshot置nil，再removeAll；本次实际匹配到清槽804。因而图层/放大镜不必等AppKit最终销毁window才解除这几条图像引用。窗口prepared数组、in-flight Task及其它截图上下文分别沿原所属任务退出，不能用这一数组清空替代所有像素所有权判定。长图选区沿MD3594：onCommit/onCancel弱self/window，commitSelection/cancelSelection→closeSelectionOverlays271–278，orderOut后removeAll；不把它改写成主截图的显式nil路径。CGImage与系统合成资源的实际最终回收仍原实机TODO。

当前必要调用方实际文件版：ScreenshotManager=`000125b99d3809435d674e6d74e0c6b7831d0d34`，LongScreenshotCoordinator=`346e5e32bd070953412a9b74b856f165917000c6`。Manager完整40位串本次由git log原文取得；原MD6794/6857版本串不完整，旧稳定行保留，本节供Plato补准确版本字段，不拿HEAD重写历史执行体阅读版。

键鼠/绘制/布局字段由原AppKit主线程事件消费，Manager显示锚点/比例/回调及截图结果发布沿原主线程/代次完整证据；字段本身不新增任务。DeleteKeyMonitor事件闭包弱monitor、handler弱view，OverlayCanvas.owner弱父；取消由原持有者收口，监视器实际析构移除token，图片释放另有上述显式nil出口。没有以关闭计时器或静态引用数代替内存量测。

其它完整体阅读标识原样保留：DeleteKeyMonitor.init/deinit、magnifier.draw/container.layout、commitMultiWindows等49cd59ed；noteFirstInput为49cd59ed+wt；根view.init为FIXED/重构：图层化、layout为FIXED/新增：布局、replaceWindowHits为FIXED/新增：会话共享、drawCanvas为FIXED/重构：分层；mouseDown为FIXED/20261126、mouseMoved为FIXED/优化：局部失效、mouseUp为FIXED/优化：分层重绘；overlayWindow.init为FIXED/81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be。新增声明阅读版只用于本节44键。

44个原stored声明建议REVIEWED_OK；新增确定源码缺陷0、业务源码diff=0。完整回读后本文件稳定停写，本轮新增稳定累计142键/13文件；A的Workflow28另计。接下来仅对当前原表扣已稳定键作最终剩余定位，DECLARATION/旧body与NEEDS_MEASUREMENT不冒充新未读/源码缺陷。

## Capture本轮六文件89键交接与原表真实余项

前53键6678–6815已交；本轮新增可交稳定范围为6817–6859（CaptureOCRNotify7＋DelayedCaptureHUD6）、6861–6902（ColorValuePanel8＋ElementSnap4）、6904–6953（Eyedropper20）、6955–7030（ScreenshotOverlay44），合计89个普通stored键/6文件。各节完整原身份、实际文件阅读版、初值/必要消费者/取消与持有出口已经一次回读；新增确定源码缺陷0、业务源码diff=0，均建议REVIEWED_OK。A的Workflow两文件28键独立计，不重读、不占本包。

本次原CSV实际文件版`f18b09ebbdfb38b4c6a9b90d7e9d140d8fb779a6`，定向工作区numstat空。串行16MiB/s读取所得Capture原NOT_REVIEWED共70行：Eyedropper.swift普通stored20＋ScreenshotOverlay.swift普通stored44均已在上述稳定节；另6行是原MD6765已归action=DECLARATION的无体协议项：ObjectRemovalEngine.swift中RemovalEngine.name/inpaint，OCRRefiner.swift中OCRRefiner.id/displayName/summary/isAvailable。后者has_body均0，其中5个requirement、1个无体func，不是待补执行体或新存储声明。

按当前原表扣上述已交64键及既有6个DECLARATION，本代理Capture真正尚缺读取的普通stored为0键/0文件；尚需Plato导入的实际原身份仍是两文件64键，协议6行沿原分类处理。旧body、已导入项及NEEDS_MEASUREMENT不重复计。原AX耗时、AppKit/合成资源最终回收时点继续实机TODO；本节不新增量测结论。

正式send_input本次实际ALL_TOOLS精确名称枚举结果仍为空；稳定路径留当前主线程转唯一整合者Plato `01a23eb2-02b4-7311-89c0-926cf108251c`。本包原MD追加和六业务文件均停写；共享表/模块文档/Git仍归Plato。

## 退出/约2GB：既有应用日志17:16截止后的定向增量

本节续原341–409、3436–3493现场章节，只写本次新增范围。B原JSON`capture_exit_memory_existing_scene_increment.application_log`的已读快照为120398字节/1554行，末条2026-12-04 17:16:55.859+08:00；其证据快照时间为17:25:38.660265+08:00。旧2.4秒指令/时间链、原报告全文与持图消费者均直接复用，未重做。

本次实际读取时间2026-12-04T19:36:50.389912+08:00，来源仍为`/Users/sunyiyang/Library/Application Support/FrsetNext/logs/2026-12-04.log`；从原字节偏移120398只读到本次固定文件快照130937字节（mtime19:35:55.900380+08:00），增量1555–1703行共149行。首条1555行17:17:55.859 footprint=305MB，末条1703行19:35:55.899 footprint=304MB。

增量139条STATUS，最大1559行17:21:55.861的footprint=340MB；按原footprintMB生产语义，数值单位MiB、文本仍写MB。139条中无>=1024MiB记录；其余10行均为CloudLink既有剪贴板类型/长度及网盘链接匹配记录，没有Capture/OCR/挂起、退出/启动/termination/信号事件行。上述是该既有日志范围的实际内容，不据缺行判定用户所述退出是否发生。STATUS本身不含PID/UUID；原PID4116身份读取时点仍保持B17:16:52.553555，不把本次日志截止改写成新进程身份读取时点。

路径访问已实际成功：Lexar挂载为/dev/disk4s1、exfat；四报告目录依次为`/Library/Logs/DiagnosticReports`、其Retired、`/Users/sunyiyang/Library/Logs/DiagnosticReports`、其Retired。按Kitnest/Frset/JetsamEvent/已知nsattributedstringagent名称定向枚举，匹配项依次3/12/0/51；本轮没有mtime晚于上述B证据快照的匹配报告，故不重读旧报告正文。安装可执行文件与Info.plist路径实际stat成功；可执行文件仍17085728字节/mtime2026-11-27T11:30:07.068016+08:00，原LC_UUID/安装身份沿既有读取，不将元信息相同宣称为本轮重读UUID。

本次仅补既有日志截止和实际路径可达范围；退出时间/PID/termination字段、约2GB原指标/时刻/PID/原记录、峰值图像/provider身份与分配栈/存活字节/释放时点、安装UUID到精确提交映射仍沿原3491及B.missing_fields的具体缺项。旧源码FIXED、原实机/量测TODO保持；纯复用结论不另写同义报告。本节完整回读后停写，由主协调转Plato归入原现场章节。

## FSBarLog后台串行磁盘I/O（FIXED，2026-12-04）

### 完整原键、实际阅读版与交包边界

- 包标识：FSBARLOG-SERIAL-IO；源码状态FIXED；业务源码已停写，编译与原NEEDS_MEASUREMENT由Plato统一接续。
- 正式树：/Volumes/Lexar/Project/kitnest-performance，main。读取时工作区提交e40bc1372926188f0f3bf1674cf4ab00ddcbc851；目标文件末次提交89de000d8eb6d1793ea33816c17eb87c49a1f078；修改前该文件git diff为空，修改后以本节实际差异标识工作区增量。
- 原表：docs/00-总览/数据表/FrsetNext-函数清单-非Swift.csv。实施体完整身份：language=objc；file=apps/FrsetNext/Sources/FrsetStatsBar/frset_barwidgets.m；owner=-；kind=func；name=FSBarLog；signature=void FSBarLog(NSString *fmt, ...)；has_body=1；property_kind=""；accessors=""；module=apps；source_scope=runtime；feature_id=STATSBAR；doc_path=docs/20-源码实现/FrsetStatsBar/模块说明.md。
- 原表位置line=2273、lines=20；修改后实施体2274–2303，共30行。原review_status=REVIEWED_OK、reviewed_revision为空；原正文证据的实际来源为cfa1de4b工作区，历史审查记录70030300保留。本轮读取版单独记为89de000d8eb6d1793ea33816c17eb87c49a1f078及上述工作区增量。
- 注释关联原键：同文件/owner=-/kind=func/name=FSBarMergedLayout/signature=static void FSBarMergedLayout(void)，language=objc、has_body=1、property_kind/accessors为空、module=apps、source_scope=runtime、feature_id=STATSBAR、doc_path同上；原2353–2388、现2364–2399。该消费者仅更新两行说明，原≥5s节流执行体保留；本包只计一个源码缺陷。
- 公共声明复用frset_barwidgets.h:118，文件版e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56；签名及调用ABI保持。
- 本包实际源码差异+25/-14，单文件；原共享表、模块文档、索引及Git由Plato（01a23eb2-02b4-7311-89c0-926cf108251c）整合。现场部分只引用主协调已转交的Plato结果。

### 真实调用、线程与同步依赖

- 实际入口：frset_stats_tick.m的void FSStatsTickStart(void)将0.5s NSTimer加入mainRunLoop；timer在autoreleasepool内依次statsTick()、FSBarSystemTick()。该文件读取版147d9be00bfbf091727f903a3f1b3b8260f6e079。
- 已完整读并回读必要链：void FSBarSystemTick(void)→static void FSBarReconcile(void)的合并分支→static void FSBarMergedLayout(void)→void FSBarLog(NSString *fmt, ...)。布局先形成宽度/模块明细，宽度差>0.5且now-lastLogAt≥5.0才写日志。
- 原FSBarLog在调用线程执行FSBarStorePath()目录创建、文件属性、>200*1024时删除、打开、seek、write、close；因此上述NSTimer路径会在主线程同步进行这些磁盘操作。
- 当前FSBarStorePath完整体如下；函数本身沿用，FSBarLog对它的调用已进入新队列。

```objective-c
static NSString *FSBarStorePath(void) {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/FrsetStats"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"widgets.plist"];
}
```

- 既有LogArchive使用private fileLock及另一目录的按天日志/4MiB规则，未提供可供本C函数复用的串行写盘队列。录制的frset.recorder.video队列承担SCK样本与AVAssetWriter收尾，不能用于此日志文件。故在原FSBarLog内以dispatch_once初始化唯一utility串行队列frset.stats.engine.log。
- 本次定向引用范围为FrsetStatsBar、App、Core/Runtime、Monitor/Settings调用方及tools中FSBarLog/engine.log的实际引用；engine.log的生产实现在本函数，现有调用方按事件诊断，不读取本次返回值或在随后立即读取该文件。FSBarLog返回语义变为日志行已入队，文件操作在同一串行队列按提交顺序执行。
- 已读退出/关闭路径：FrsetNextApp.applicationWillTerminate(_:)→LogArchive.shared.stop()/IslandController.shared.stop()/AppBootstrap.stop()；AppBootstrap.stop()只Log.info("Bootstrap", "应用退出")。StatsBarEngine.public static func stop()依次FSStatsTickStop()/FSBarTeardown()/isStarted=false；FSBarTeardown经FSBarRemoveMergedItem记录移除事件。上述路径没有engine.log读取、导出或flush等待依赖。
- 消费者文件实际版：FrsetNextApp.swift与AppBootstrap.swift均0f00f957bfc80946ee0516fb2d7412295f0f78fa；StatsBarEngine.swift=da851e1415e72222f0f311b4de13c27550d57157；LogArchive.swift=cc463efb53513bd522486d161a2791285464855d。
- 调用期完成va_start→initWithFormat:arguments:→va_end及不可变line/NSDate时间戳；异步块只捕获line，随后执行路径和文件操作。格式参数涉及的UI对象描述仍在调用期求值；队列不回读NSApp、窗口、部件状态或va_list。
- 路径~/Library/Application Support/FrsetStats/engine.log、UTF-8、[%@] %@加换行、>200KiB先删除、缺文件原子首写、已有文件追加与关闭均沿原语义。@try/@catch仍只包原seek/write语句，close仍在其后；后台autoreleasepool随本条文件操作结束释放临时对象。

### FSBarLog修改前完整函数

```objective-c
void FSBarLog(NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSString *path = [FSBarStorePath() stringByDeletingLastPathComponent];
    path = [path stringByAppendingPathComponent:@"engine.log"];
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n",
                      [NSDate dateWithTimeIntervalSince1970:CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970], msg];
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    if ([attr fileSize] > 200 * 1024) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    @try { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; }
    @catch (NSException *e) {}
    [fh closeFile];
}
```

### FSBarLog修改后完整函数（已回读）

```objective-c
void FSBarLog(NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n",
                      [NSDate dateWithTimeIntervalSince1970:CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970], msg];
    static dispatch_queue_t logQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        logQueue = dispatch_queue_create("frset.stats.engine.log",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    dispatch_async(logQueue, ^{
        @autoreleasepool {
            NSString *path = [FSBarStorePath() stringByDeletingLastPathComponent];
            path = [path stringByAppendingPathComponent:@"engine.log"];
            NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
            if ([attr fileSize] > 200 * 1024) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
            if (!fh) {
                [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
                return;
            }
            @try { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; }
            @catch (NSException *e) {}
            [fh closeFile];
        }
    });
}
```

### FSBarMergedLayout现行完整消费者（仅注释更新，已回读）

```objective-c
static void FSBarMergedLayout(void) {
    if (!g_mergedItem || !g_mergedView) return;
    CGFloat spacing = FSBarMergedSpacing();
    BOOL sep = FSBarMergedSeparator();
    NSMutableArray *widgets = [NSMutableArray array];
    for (NSString *module in FSBarOrderedModules(g_cfg))
        for (NSString *form in FSBarEnabledForms(module)) {
            FSBarWidgetView *widget = g_views[[NSString stringWithFormat:@"%@/%@", module, form]];
            if (widget) [widgets addObject:widget];
        }
    CGFloat x = FSBarLayoutWidgets(g_mergedView, widgets, spacing, sep,
                                   FSBarGlobalStr(@"CombinedModules_separatorColor", @"monochrome"));
    if (fabs(g_mergedItem.length - x) > 0.5) g_mergedItem.length = x;

    // 布局宽度变化时留痕（明细：模块/形态=宽度）
    // v137（性能审计）：布局日志保留 ≥5s 节流，限制数值宽度变化时的诊断写入频率。
    // FSBarLog 现由后台串行队列写盘；调用期固定消息和事件时间。
    static CGFloat lastTotal = -1;
    static CFAbsoluteTime lastLogAt = 0;
    if (fabs(lastTotal - x) > 0.5) {
        lastTotal = x;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (now - lastLogAt >= 5.0) {
            lastLogAt = now;
            NSMutableArray *parts = [NSMutableArray array];
            for (NSString *m in FSBarAllModules()) {
                NSArray *forms = FSBarEnabledForms(m);
                if (!forms.count) continue;
                FSBarWidgetView *w = g_views[[NSString stringWithFormat:@"%@/%@", m, forms[0]]];
                if (w) [parts addObject:[NSString stringWithFormat:@"%@/%@=%.0f", m, forms[0], w.frame.size.width]];
            }
            FSBarLog(@"合并布局 总宽=%.0fpt（spacing=%.0f sep=%d）: %@",
                     x, FSBarMergedSpacing(), FSBarMergedSeparator(), [parts componentsJoinedByString:@" "]);
        }
    }
}
```

### 录屏调用方utility包装的实际职责

- 精确文件：apps/FrsetNext/Sources/FrsetStatsBar/frset_recorder.m；实际文件版56e6d163f8867d2b2673cd4c0c23c78668879205。
- owner=FSRecEngine；完整方法签名：- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sb ofType:(SCStreamOutputType)type；该完整体与start/stop/finishWithError:/completeWithPath:error:及sampleHandlerQueue直接调用已读。本方法通过frset.recorder.video串行队列消费视频、系统音和麦克风样本。
- 每200个音频样本的现有包装先固定计数与布尔快照，再向global utility派发FSBarLog。新FSBarLog仍同步生成NSString消息及NSDate日志行，因此这层包装仍将格式化移出采集/编码队列；它尚有独立职责，本包保留，源码写入范围无需增加。
- 原调用段如下，复用当前完整体证据。

```objective-c
    if ((sAudioSeen + sMicSeen) % 200 == 1) {
        NSInteger audioSeen = sAudioSeen;
        NSInteger micSeen = sMicSeen;
        BOOL sessionStarted = self.sessionStarted;
        BOOL hasSysInput = self.sysIn != nil;
        BOOL hasMicInput = self.micIn != nil;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            FSBarLog(@"[录屏] 音频样本：系统 %ld / 麦克 %ld（session=%d sysIn=%d micIn=%d）",
                     (long)audioSeen, (long)micSeen, (int)sessionStarted,
                     (int)hasSysInput, (int)hasMicInput);
        });
    }
```

### 实际完整源码差异

以下为实际git diff两处完整差异块；源码+25/-14。

```diff
diff --git a/apps/FrsetNext/Sources/FrsetStatsBar/frset_barwidgets.m b/apps/FrsetNext/Sources/FrsetStatsBar/frset_barwidgets.m
--- a/apps/FrsetNext/Sources/FrsetStatsBar/frset_barwidgets.m
+++ b/apps/FrsetNext/Sources/FrsetStatsBar/frset_barwidgets.m
@@ -2270,25 +2270,36 @@ - (void)drawRect:(NSRect)dirty {
 // 引擎日志落盘（诊断用：~/Library/Application Support/FrsetStats/engine.log）
 // 低频写：启动 / 结构变化 / 布局宽度变化时各一行；>200KB 时截断重置。
 // v18：改为非 static 导出（frset_stats_inject.m 的 OPENCHK 等探针复用）。
+// 调用期固定消息和事件时间，文件操作交唯一后台串行队列。
 void FSBarLog(NSString *fmt, ...) {
     va_list args;
     va_start(args, fmt);
     NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
     va_end(args);
-    NSString *path = [FSBarStorePath() stringByDeletingLastPathComponent];
-    path = [path stringByAppendingPathComponent:@"engine.log"];
     NSString *line = [NSString stringWithFormat:@"[%@] %@\n",
                       [NSDate dateWithTimeIntervalSince1970:CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970], msg];
-    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
-    if ([attr fileSize] > 200 * 1024) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
-    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
-    if (!fh) {
-        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
-        return;
-    }
-    @try { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; }
-    @catch (NSException *e) {}
-    [fh closeFile];
+    static dispatch_queue_t logQueue;
+    static dispatch_once_t once;
+    dispatch_once(&once, ^{
+        logQueue = dispatch_queue_create("frset.stats.engine.log",
+            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
+    });
+    dispatch_async(logQueue, ^{
+        @autoreleasepool {
+            NSString *path = [FSBarStorePath() stringByDeletingLastPathComponent];
+            path = [path stringByAppendingPathComponent:@"engine.log"];
+            NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
+            if ([attr fileSize] > 200 * 1024) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
+            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
+            if (!fh) {
+                [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
+                return;
+            }
+            @try { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; }
+            @catch (NSException *e) {}
+            [fh closeFile];
+        }
+    });
 }
 
 // 状态项位置保持（Stats restoreNSStatusItemPosition/saveNSStatusItemPosition 同款机制）
@@ -2365,8 +2376,8 @@ static void FSBarMergedLayout(void) {
     if (fabs(g_mergedItem.length - x) > 0.5) g_mergedItem.length = x;
 
     // 布局宽度变化时留痕（明细：模块/形态=宽度）
-    // v137（性能审计）：FSBarLog 是**同步写盘**——流量数字每几秒变化一次宽度就
-    // 触发一次写，长期运行时是稳定的小额阻塞。节流到 ≥5s 一条（诊断足够用）。
+    // v137（性能审计）：布局日志保留 ≥5s 节流，限制数值宽度变化时的诊断写入频率。
+    // FSBarLog 现由后台串行队列写盘；调用期固定消息和事件时间。
     static CGFloat lastTotal = -1;
     static CFAbsoluteTime lastLogAt = 0;
     if (fabs(lastTotal - x) > 0.5) {
```

### 20:24既有现场与本源码结论的对应级别

- 本节沿主协调转交的Plato限定反汇编结果；sample原件/Users/sunyiyang/Library/Application Support/FrsetNext/logs/hang-202438-1.txt，984407字节，20:24:39.461，PID4116；watchdog 20:24:38.914记阻塞、20:24:42.337记恢复，原累计字段5.5秒。
- 安装UUID6348E03C-994F-39A9-BA6A-9896FF39E8B4、load0x104440000；匿名offset0xb2c450在入口0xb2c428+40并调用0xb1d2d8；offset0xb1d2f8在入口0xb1d2d8+32并调用0xb1b9ec；offset0xb1ce94在入口0xb1b9ec+5288并调用0xb11908，引用“合并布局 总宽=%.0fpt（spacing=%.0f sep=%d）: %@”；offset0xb11a9c在入口0xb11908+404，同函数引用engine.log/日志行格式，选择子0x100b35740解码为closeFile。
- 安装帧依据LC_FUNCTION_STARTS与限定反汇编，四帧保持匿名；安装仅__mh_execute_header具名、atos未恢复函数名、无匹配UUID的dSYM/未剥离文件，安装精确源码提交仍未知。当前源码FSBarLog同步文件I/O缺陷由本轮完整源码与调用链确认，其读取版独立记录于本节。
- 现场归档沿Capture/Screenshot模块说明顶部“2026-12-04 20:24既有hang与安装二进制对应”及FrsetStatsBar模块说明约181行引用；2GB/退出旧证据和具体缺字段沿本MD既有章节，不扩写事件归因。
- 源码状态FIXED；原日志耗时、窗口/点击实际响应与同版本运行行为继续NEEDS_MEASUREMENT/实机TODO。Plato统一编译及资料/Git；完成必要消费者与新函数完整回读后，业务源码停写。
- 正式交接目标Plato=01a23eb2-02b4-7311-89c0-926cf108251c。当前运行时ALL_TOOLS按send_input/multi_agent/resume_agent查得空数组，本包留主线程转交；接收回执尚未取得。
















































## 现场增量：2026-12-04 21:36实际退出、图像读取地址与既有符号

### 固定读取边界与原始来源

本节续原341–409、3436–3493、7042–7054及Capture/Screenshot模块顶部20:24现场；只补新增报告和原截止之后的日志。四诊断目录元数据实际枚举时点为2026-12-04T22:32:17.974941+08:00，过滤名称Kitnest/Frset/JetsamEvent，依次为系统DiagnosticReports、系统Retired、用户DiagnosticReports、用户Retired，匹配3/12/1/0项；晚于原20:25:55.965截止的目标报告仅下面1份。

- 新报告：`/Users/sunyiyang/Library/Logs/DiagnosticReports/Kitnest-2026-12-04-213632.ips`，78281字节，mtime=2026-12-04T21:36:32.123649+08:00；两段JSON完整读取，以下用原字段和JSON路径定位。
- 应用日志：`/Users/sunyiyang/Library/Application Support/FrsetNext/logs/2026-12-04.log`；只读取固定字节区间[134978,201464)，66486字节、775行，续原1758行为1759–2533行。快照mtime=22:32:23.477461，首条20:26:46.311、末条22:32:23.467。
- logs目录本轮名称定向匹配48项，含4个日期日志和44份既有hang；20:24样本之后未出现新的hang。原`hang-202438-1.txt`仅补前4096字节头字段，未重读984407字节全文或重做原四帧解析。

### 新退出报告完整身份与异常字段

| 实际字段/位置 | 原值 |
| --- | --- |
| 元数据第一行timestamp | 2026-12-04 21:36:32.00 +0800 |
| captureTime，第15行 | 2026-12-04 21:36:29.1012 +0800 |
| pid / procLaunch，第18/21行 | 4116 / 2026-12-01 16:39:17.3732 +0800 |
| procPath | /Applications/Kitnest.app/Contents/MacOS/Kitnest |
| bundleInfo/元数据 | com.sxyq.frsetnext，1.0.0，build 1 |
| incident / incident_id | 9CBA12E9-DDF4-42A3-993E-DEBC2430CAAE |
| slice_uuid及usedImages[0].uuid | 6348E03C-994F-39A9-BA6A-9896FF39E8B4 |
| usedImages[0].base | 4366532608，即0x104440000 |
| exception，第46行 | type=EXC_BAD_ACCESS，signal=SIGBUS，subtype=KERN_PROTECTION_FAILURE at 0x000000701fb4c000 |
| exception.codes | 0x0000000000000002, 0x000000701fb4c000 |
| termination，第47行 | namespace=SIGNAL，code=10，indicator=Bus error: 10，byProc=exc handler，byPid=4116 |
| faultingThread，第51行 | 数组索引24；线程id=30386810；queue=com.apple.root.user-initiated-qos |
| threads[24].threadState.esr | value=2449473543，description=(Data Abort) byte read Translation fault |
| threads[24].threadState.far.value | 481568276480，即0x701fb4c000 |

该退出报告与原20:24样本的PID、启动时间、安装UUID及加载地址一致。captureTime与报告生成timestamp分别保存；本节补齐的是这一场21:36退出。

### 故障线程与memory/vm字段

`threads[24].frames`从顶层向调用者的实际顺序：

1. `_platform_memmove +208`。
2. `__35-[CIImage initWithCGImage:options:]_block_invoke +80`。
3. `SurfaceApplyPlaneBlock +228`。
4. `-[CIImage initWithCGImage:options:] +3068`。
5. `-[VisionCoreImageBuffer initWithCGImage:orientation:imageBufferResources:options:] +124`。
6. `-[VNImageBuffer initWithCGImage:orientation:options:session:] +176`。
7. `-[VNImageRequestHandler initWithCGImage:orientation:options:session:] +104`。
8. `-[VNImageRequestHandler initWithCGImage:orientation:options:] +92`。
9. `usedImages[0]`的匿名应用帧，imageOffset=2894552，即0x2c2ad8。
10. 同一应用镜像的匿名帧，imageOffset=23772，即0x5cdc；其后为libdispatch后台工作线程。

`vmRegionInfo`第45行与`vmregioninfo`第48行是同一段文字，原文：

```text
0x701fb4c000 is in 0x701fb4c000-0x701fb50000;  bytes after start: 0  bytes before end: 16383
      REGION TYPE                    START - END         [ VSIZE] PRT/MAX SHRMOD  REGION DETAIL
      Image IO                   701ed3c000-701fb4c000   [ 14.1M] r--/r-- SM=ZER
--->  Image IO                   701fb4c000-701fb50000   [   16K] ---/--- SM=ZER
      GAP OF 0xe10000 BYTES
      mapped file                7020960000-7021054000   [ 7120K] r--/r-x SM=PRV  Object_id=9c2f8231
```

故障地址为16K无访问权限Image IO虚拟页的起点，紧邻前一14.1M只读Image IO范围；ESR原文记录byte read。报告未提供总phys_footprint、rpages/lifetimeMax或约2GB内存指标。以上为地址段和系统调用栈，未将虚拟范围换算成常驻内存或像素副本数。

源码最小关系复用原Capture/OCR完整调用链及本MD4257等Vision handler生产证据：故障发生在以CGImage初始化Vision请求、CoreImage读取图像数据期间。报告未给VNRequest具体类别、请求ID、CGImage/provider身份或图像地址与日志对象的对应；两个应用帧继续匿名，尚未定位当前源码中的确定故障点。

### 同时间应用日志与新进程分界

| 日志实际行 | 时间 | 原始事件 |
| --- | --- | --- |
| 2077 | 21:35:55.923 | STATUS footprint=349MB threads=25 uptime=495821s |
| 2098 | 21:36:27.708 | Capture 快捷键→冻结开始0.4ms |
| 2099–2100 | 21:36:27.908/.918 | 原生BMP两帧：2940×1912px/21.4MB、2560×1440px/14.1MB |
| 2107 | 21:36:27.960 | 截图冻结完成247ms，2块 |
| 2110 | 21:36:28.827 | 选区使用触发时冻结帧：1867×1276pt→1869×1277px |
| 2111 | 21:36:28.877 | 暂存目录清理，删除1个旧暂存文件 |
| 2112 | 21:36:28.953 | Haptics 截图完成，结果privateActuated；本次退出前最后一条应用日志 |
| 新IPS | 21:36:29.1012 | PID4116，SIGBUS / EXC_BAD_ACCESS |
| 2113 | 21:37:23.441 | App 获得实例锁（pid=37676） |
| 2114–2115 | 21:37:23.443 | 日志归档启动，Bootstrap: 应用启动 |
| 2166 | 21:37:23.704 | Bootstrap: 模块启动done |

日志时间邻接与上述PID/UUID报告对齐；本轮没有请求/provider地址字段，未把同秒截图指定为故障CGImage的唯一来源。21:37后的日志保留新PID37676启动分界，未续作PID4116的运行记录。

新增125条STATUS按启动分界为：分界前70条，最大1958行21:33:55.923的368MB、末条2077行349MB；分界后55条，最大2497行22:27:23.465的331MB、末2533行22:32:23.467的220MB。生产语义沿原appendStatus/footprintMB记录，数值按MiB换算、文本仍MB；本固定范围没有>=1024的STATUS。STATUS自身仍无PID/UUID字段。

20:24既有sample补到的头字段为当前Physical footprint=305.6M、peak=891.0M（第18/19行），保持sample原单位。原disk writes累计2147.49MB、独立footprint max326.88MB和Jetsam rpages/lifetimeMax328.0625/891.015625MiB仍沿341–409原记录，各指标分开保存。

### 现存构建/符号来源的实际结果

新增找到与安装UUID一致的暂存App：

`/Users/sunyiyang/Desktop/Project/frset-rebuild/apps/FrsetNext/build.noindex/.staging/kitnest.86q1yI/Kitnest.app/Contents/MacOS/Kitnest`

实际17085728字节，arm64 Mach-O，LC_UUID=6348E03C-994F-39A9-BA6A-9896FF39E8B4。只读其Mach-O加载命令及LC_SYMTAB/字符串表：3425个符号项中，具名定义仅`__mh_execute_header`（0x100000000）；该候选仍为已剥离文件，没有恢复应用函数名。

其父暂存目录实际含ocr、Kitnest.app、Sources、objc和build.log；未遍历Sources业务代码。原`island-merge-build.log`13958字节及同一暂存目录`build.log`111288字节均定向读取，本轮UUID/dSYM/提交映射字段查询0条；安装精确Git提交仍未取得。

其余已实际读取的边界：

- `/Applications`定向枚举仅Kitnest.app/KitnestLite.app；安装旁Kitnest.app.dSYM、Kitnest.dSYM实际ENOENT，父目录可读。
- 外置正式树`apps/FrsetNext/build`及旧桌面对应build为既有errors/typecheck/coupling记录，未见目标App、dSYM或Kitnest可执行文件。
- 外置`apps/FrsetNext/build.noindex`及工作流明示`/private/tmp/kitnest-build`实际ENOENT；父目录均实际读取。旧桌面仓库根级build.noindex为空，其apps/FrsetNext/build.noindex的唯一暂存目录如上。
- Lexar实际挂载为/dev/disk4s1、exfat；上述缺路径按各路径ENOENT记录。

### 剩余字段与停写交付

本次已取得独立退出的captureTime/PID/UUID/启动时间/异常/信号及故障线程。约2GB仍缺原始指标名、观察时刻、对应PID与原记录；还缺故障CGImage/provider与14.1M地址范围的对象对应、图像来源/尺寸步幅、分配调用栈/存活字节/释放时点，以及匹配UUID的可用符号或精确源码提交映射。未来峰值/对象观察仍沿原授权待办，本节只归档既有现场。

MONITOR-PORTS两份Monitor模块/变更记录顺序移动：归属未知。

本稳定增量仅追加原交付MD，完整回读后停写；由主协调转唯一整合者Plato（01a23eb2-02b4-7311-89c0-926cf108251c）维护共享模块资料与Git。

## 2026-12-05 SIGBUS定点增量：条码入口与末行12字节越界

### 来源、镜像身份与读取边界

续本MD7337–7443，不改此前现场截止和历史未知项。本节补齐匿名应用调用的业务对应、源/目标行跨度和故障指令；业务源码沿原FIXED成果停写。

- 原报告仍为`/Users/sunyiyang/Library/Logs/DiagnosticReports/Kitnest-2026-12-04-213632.ips`；captureTime=`2026-12-04 21:36:29.1012 +0800`，PID4116，启动时间`2026-12-01 16:39:17.3732 +0800`，应用UUID=`6348E03C-994F-39A9-BA6A-9896FF39E8B4`，加载地址`0x104440000`，异常`EXC_BAD_ACCESS/SIGBUS/KERN_PROTECTION_FAILURE at 0x701fb4c000`。本次只取故障线程寄存器、相关镜像身份和原vm字段。
- 同UUID旧暂存App为`/Users/sunyiyang/Desktop/Project/frset-rebuild/apps/FrsetNext/build.noindex/.staging/kitnest.86q1yI/Kitnest.app/Contents/MacOS/Kitnest`。其父目录`Sources/`、`objc/`和`build.log`均实际可读；build.log含该暂存Sources的编译诊断，未给精确源码提交。此前无匹配dSYM的边界继续有效。
- 仅定向读两个应用函数和唯一登记调用者。LC_FUNCTION_STARTS限定`0x2c2ad8`所在函数为`[0x2c2a3c,0x2c2be8)`，428字节；`0x5cdc`所在函数为`[0x5cc0,0x5cec)`，44字节。为找前者的地址引用，串行读取一次`__TEXT,__text`的11712996字节，块不超过1MiB、读取不超过16MiB/s；唯一ADRP/ADD引用在`0x1002c2838/0x1002c283c`，所属函数`[0x1002c2520,0x1002c29a4)`。此后不再遍历其它二进制。
- 系统CoreImage独立路径实际ENOENT；父级共享缓存目录可读。读缓存头/映射表后只取`.05`的CoreImage头及256/456字节代码、`.01`的320字节memmove代码，没有提取整套缓存。缓存根为`/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/`。
- 主缓存UUID=`c208f2eb-29b0-3d9e-ba56-45fd90e37b16`，与IPS.sharedCache.uuid相同；未滑动基址`0x180000000`，本次现场slide=`0x1292c000`。`.05`文件偏移`0x7286000`的CoreImage Mach-O头（6656字节）给出UUID=`f87ba1ec-adf3-31c4-b443-b67a9ba9d2f8`，与IPS.usedImages[26].uuid相同，版本27.0.0/build1667.40.6。

### 匿名应用地址的实际调用归属

地址保留匿名标签；以下是反汇编、导入类、选择子和已留源码的对应，未恢复Swift符号名或安装提交。

1. `0x1002c2624`访问类槽`0x100f20798`，原值`0x8010000000000ce7`，导入序号3303对应`_OBJC_CLASS_$_VNDetectBarcodesRequest`；`0x1002c2694`调用的选择子是`initWithCompletionHandler:`。
2. 其后依次引用`_VNBarcodeSymbologyQR/Aztec/EAN13/EAN8/Code128/Code39/PDF417/DataMatrix`，八个导入槽分别为`0x100efbd68/d30/d50/d58/d38/d40/d60/d48`，在`0x1002c27b4`调用`setSymbologies:`。顺序与旧`QRCodeRecognizer.swift:22`完全对应。
3. `0x1002c2834`把输入图像和request写入闭包上下文`+0x10/+0x18`；`0x1002c2838/283c`登记`0x1002c2a3c`。`0x1002c2878/2880`分别retain图像和request，再由`0x1002c2934`提交原global队列的async闭包；没有在排队前释放图像所有者。
4. `0x1002c2a54`取回这两个捕获对象。`0x1002c2a68`访问类槽`0x100f20720`，原值`0x8010000000000cd8`、导入序号3288为`_OBJC_CLASS_$_VNImageRequestHandler`；`0x1002c2ad4`调用`0x100b379a0`，该桩的选择子槽`0x100f1da88`指向`initWithCGImage:options:`。IPS应用帧`0x2c2ad8`就是这次调用的返回地址，发生异常时初始化尚在CoreImage内。
5. 同一闭包随后`0x1002c2b64`调用`0x100b395a0`，选择子槽`0x100f1e188`为`performRequests:error:`。request数组类型槽`0x100f20728`的原值`0x8010000000000cd9`、导入序号3289为`_OBJC_CLASS_$_VNRequest`。
6. `0x100005cc0`函数从上下文取函数地址/捕获对象，retain后在`0x100005cd8`执行`blr x19`，返回地址`0x100005cdc`；它是通用闭包调用跳板。

上述入口对应旧暂存`Sources/Features/Capture/OCR/QRCodeRecognizer.swift`中`QRCodeRecognizer / func / recognize / static func recognize(_ image: CGImage, completion: @escaping ([String]) -> Void)`14–26的global(userInitiated)闭包。故障属于条码请求初始化；OCRService的文字识别不是本次这两个匿名帧对应的入口。

### CoreImage实际寄存器语义与12字节越界

`__35-[CIImage initWithCGImage:options:]_block_invoke`未滑动入口`0x19768cc80`、现场入口`0x1a9fb8c80`，位于`.05`文件偏移`0x728cc80`。以下是实际指令，非根据数字猜测参数：

```asm
0x19768cc9c: mov  x19, x5          // 目标每行跨度，随后用于目标行地址
0x19768cca0: mov  x20, x4          // 总行数
0x19768cca4: mov  x21, x1          // 目标基址
0x19768cca8: mov  x22, x0          // 捕获上下文
0x19768ccac: mov  x23, #0          // 当前行
0x19768ccb0: ldp  x8, x9, [x22, #0x20] // 源基址、源每行跨度
0x19768ccb4: mul  x10, x9, x23
0x19768ccb8: add  x1, x8, x10      // 本行源地址
0x19768ccbc: mul  x8, x23, x19
0x19768ccc0: add  x0, x21, x8      // 本行目标地址
0x19768ccc4: cmp  x19, x9
0x19768ccc8: csel x2, x19, x9, lo // 复制min(目标跨度,源跨度)
0x19768cccc: bl   0x198104610
0x19768ccd0: add  x23, x23, #1
0x19768ccd4: cmp  x20, x23
0x19768ccd8: b.ne 0x19768ccb0
```

IPS保存`x19=7488,x20=1277,x23=1276,x9=10240,x8=9554688,x10=13066240,x25=0x701eed42cc`。x8与x10分别等于`1276*7488`和`1276*10240`；此轮确为最后一行，实际复制长度`min(7488,10240)=7488`。

```text
源Image IO范围：[0x701ed3c000,0x701fb4c000)
范围长度：1440*10240=2560*1440*4=14745600字节
裁剪源起点：0x701eed42cc
  =0x701ed3c000+163*10240+691*4
日志选区尺寸：1869*1277像素；691+1869=2560，163+1277=1440
最后一行源起点：0x701eed42cc+1276*10240=0x701fb4a2cc
最后一行有效像素终点：0x701fb4a2cc+1869*4=0x701fb4c000
实际复制终点：0x701fb4a2cc+7488=0x701fb4c00c
越过源范围：7488-1869*4=12字节
```

memmove未滑动入口`0x185555d60`在`.01`文件偏移`0x5155d60`；+208即`0x185555e30`，加slide后为IPS.pc=`0x197e81e30`，实际指令`ldnp q2,q3,[x1]`。当时`x1=0x701fb4bfec`，读取32字节至`0x701fb4c00c`，其中最后12字节落入IPS记录的16KiB无权限Image IO页；FAR=`0x701fb4c000`。memmove已改写x2至0，复制长度取上层已确认的csel指令和保留的x19/x9，未把故障时x2=0当成原始长度。按末尾32字节地址反算的本行源起点及裁剪基址也分别等于上面两个值，和x25相同。

由此本次退出的直接机制为：CoreImage复制这张右下边界裁剪子图时按两端行跨度的较小值搬运，末行把有效像素之后12字节也读入，触及原整屏像素范围之后的保护页。该结论来自同UUID代码与现场寄存器；14.1M名称、相邻清理日志仅作原始来源定位。

### 旧图像所有权、暂存清理与当前已修出口

旧暂存源码的必要完整链已定向读取：

- `NativeRegionCapture.private static func captureOnce(index: Int, format: String, isCancelled: () -> Bool, deadline: UInt64) -> CGImage?`72–80以UUID生成系统tmp文件名，defer仅removeItem；`private static func run(arguments: [String], tmp: URL, isCancelled: () -> Bool, deadline: UInt64) -> CGImage?`92–150在子进程退出后用`CGImageSourceCreateWithURL`和`kCGImageSourceShouldCacheImmediately:true`成图并返回，没有借出withUnsafeBytes指针或就地截断文件。
- `ImageProcessor.public static func crop(_ image: CGImage, rectInPoints rect: CGRect, screenFrame: CGRect) -> CGImage?`53–67在转换、integral和相交后直接`image.cropping(to:r)`。SDK`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/System/Library/Frameworks/CoreGraphics.framework/Headers/CGImage.h:165–166`原文：“The resulting image retains a reference to the original image, so you may release the original image after calling this function.”
- `ScreenshotManager.private func commitRegion(rect: CGRect, window: ScreenshotOverlayWindow)`605–629保留本次snapshot后关闭覆盖层、裁剪并传给`private func finishRegion(_ cropped: CGImage, flow: PendingFlow, global: CGRect)`632–654。旧toolbar分支即使639编码PNG，648仍调用`autoDetectQR(in:cropped)`，651动作条也承接原cropped；编码Data没有替换传入Vision的对象。
- `private func autoDetectQR(in image: CGImage)`1379–1389将该图交上述QRCodeRecognizer；源码闭包捕获图像和request，实际二进制也在派发前retain两者。裁剪图按SDK持原图，图像所有者在这条异步读取链中持续存在。
- 旧`stagePNG`1062–1068只向`AppDirectories.sub("screenshots")`写PNG后安排清理；`scheduleStagingCleanup`1075–1086与`pruneStagingDirectory`1105–1125只枚举该目录旧PNG，保留最新200项，再按3天/400项规则删除，原`writePNG`1128–1147沿`.withoutOverwriting`。日志2111的清理与Native的UUID tmp BMP是两条路径；这些函数没有覆盖/截断正在使用的BMP。

当前正式树实际读取版按文件保留：ScreenshotManager=`000125b99d3809435d674e6d74e0c6b7831d0d34`，QRCodeRecognizer=`c8d1b6529defe59c62d69c120e724d2db84cb6c2`，NativeRegionCapture=`46b1d793dd7a4ab80bbf054ca689f777803425d1`，ImageProcessor=`cc463efb53513bd522486d161a2791285464855d`。读取时这三个当前截图入口文件的工作区diff为空；这些是当前文件最后修改版，不用于代替旧安装源码提交。

已有修复提交`74cfaeb46642793f2a952bc3b36bba3f45b38fca`，2026-12-03“选区PNG独立成图后交动作条钉图识码”，实际+8/-6；本MD339、530、612及616–720、785原包已记录。此次git show与当前完整`ScreenshotManager.private func finishRegion(_ cropped: CGImage, flow: PendingFlow, global: CGRect, mode: String? = nil, detectQR: Bool = true)`697–751对应：detached中709编码cropped，710调用`ImageProcessor.cgImage(from:data)`生成PNG源图，713返回(data,url,image)；720核取消/代次，729解包独立图，739交`autoDetectQR(in:image,encodedPNG:data)`，744/747交动作或动作条。当前ImageProcessor77–80从CFData建立ImageIO source再取CGImage，Vision承接该PNG源图，已脱离旧BMP裁剪子图及其691像素起始偏移。

当前`private func autoDetectQR(in image: CGImage, encodedPNG: Data)`1497–1511先取消旧task、捕获generation、在完成时核代次；`QRCodeRecognizer.static func recognize(_ image: CGImage, completion: @escaping ([String]) -> Void) -> Task<Void,Never>`15–35以detached任务强持本次image/request并将取消传request.cancel。以上仅复用原独立成图和取消修复，状态维持FIXED；当前源码没有新增复制层、padding或其它改动，实机状态沿原TODO。

### 本节结论、仍缺字段与停写范围

本次已补齐条码请求类型、应用匿名调用目标、源/目标步幅、末行索引、12字节保护页读取和现有修复对应。当前仍缺旧安装的精确源码提交/可用Swift符号、故障时CGImage/provider对象ID及Native临时文件UUID的直接关联，以及修复后相同右下选区的授权行为记录。约2GB仍缺原始指标名、观察时间、对应PID和原始记录；本IPS没有总phys_footprint或约2GB字段，沿原7337–7443及更早341–409的指标范围保留。

业务源码继续停写。本节为原MD尾部唯一稳定增量，前7337–7443保持原文；共享CSV/模块文档/索引/Git由Plato统一。当前ALL_TOOLS实际查询send_input/multi_agent为空，交主协调转`01a23eb2-02b4-7311-89c0-926cf108251c`，不记录为已投递或已接收。Recording本轮139个完整身份已与原表全部REVIEWED_OK及B十字段匹配，不生成重复声明证据。

## Capture现行原表扣减：stored真实未审0键

本节仅记录本轮原表、台账及A/B稳定证据的交叉定位，不增加源码阅读数。范围为`file`以`Features/Capture/`开头；旧696不是当前未审量。适用全局/项目AGENTS已读取，review-governance、kitnest-perf-lens、fast-anything文件长度及mtime与本代理此前全文阅读版相同，复用原规则。

```json
{
  "state": "STABLE",
  "source_tree": "/Volumes/Lexar/Project/kitnest-performance",
  "selection": "file startswith Features/Capture/",
  "table_snapshot": {
    "path": "docs/00-总览/数据表/FrsetNext-函数清单.csv",
    "bytes": 36123324,
    "mtime_ns": 1796383223050000000,
    "capture_rows": 2320,
    "stored_rows": 960,
    "stored_status": {"REVIEWED_OK": 958, "FIXED": 2},
    "NOT_REVIEWED_stored": 0,
    "NOT_REVIEWED_has_body_1": 0,
    "NOT_REVIEWED_bodyless_declarations": 6
  },
  "ledger_snapshot": {
    "path": "docs/00-总览/数据表/函数审阅台账.csv",
    "bytes": 33477753,
    "mtime_ns": 1796384717680000000,
    "capture_rows": 2095,
    "status_counts": {"KEEP": 1959, "REVIEWED_OK": 92, "FIXED": 38, "DECLARATION": 6}
  },
  "new_source_read_key_count": 0,
  "new_execution_body_read_count": 0,
  "new_findings": [],
  "remaining_stored_keys": [],
  "stop_writing": true
}
```

剩余6个NOT_REVIEWED原键全部`has_body=0`，原表`action=DECLARATION`，台账逐完整身份也为DECLARATION。以下完整身份共用`module=Capture,feature_id=CAPTURE,doc_path=docs/20-源码实现/Features/Capture/模块说明.md,accessors=""`；源码阅读版本沿原B记录，不用本轮表快照代替源码版。

| file | owner | kind | name | signature | property_kind | line | 原实际声明阅读版 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Features/Capture/Annotation/ObjectRemovalEngine.swift | RemovalEngine | var | name | `var name: String` | requirement | 23 | 8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e |
| Features/Capture/Annotation/ObjectRemovalEngine.swift | RemovalEngine | func | inpaint | `func inpaint(image: CGImage, mask: CGImage) -> CGImage?` | 空 | 27 | 8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e |
| Features/Capture/OCR/OCRRefiner.swift | OCRRefiner | var | id | `var id: String` | requirement | 14 | bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f |
| Features/Capture/OCR/OCRRefiner.swift | OCRRefiner | var | displayName | `var displayName: String` | requirement | 15 | bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f |
| Features/Capture/OCR/OCRRefiner.swift | OCRRefiner | var | summary | `var summary: String` | requirement | 16 | bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f |
| Features/Capture/OCR/OCRRefiner.swift | OCRRefiner | var | isAvailable | `var isAvailable: Bool` | requirement | 17 | bf9483dedb6eb09fbf618b91b53ef75bd4e1e75f |

既有完整证据为`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/reviewer-b-transferdock.json#/swift_protocol_requirements_fifty_increment/records`：本轮按file/owner/kind/name/signature匹配上述6项，实际记录已含complete_declaration、existing_implementation_mappings、direct_consumers、thread_evidence、cancellation_and_lifetime及proposed_fields。它们是无体协议要求，不承接独立图片存储或Task；沿原DECLARATION分类，无新源码待读。

A包`/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/A-source-review-handoff.json`的`capture_workflow_storage_twentyfour_increment`及`capture_workflow_settings_storage_four_increment`分别24/4键，evidence_complete_key_count也为24/4、external_consumer_pending_key_count均0、stop_writing均true；原实际阅读版分别`0f00f957bfc80946ee0516fb2d7412295f0f78fa`和`7ae562053943a2744860aa7b343aaafd252da70a`。原本代理Capture完整文件证据保留原MD各稳定节，不再次阅读或复制原执行体。

本轮Capture真实未审stored队列为空，新增可导入源码证据0键；6声明仅复用原身份、版本及DECLARATION映射。仅此增量节停写，供唯一整合者复用定位。

## LONGSHOT-LASTNOTE-SESSION：现有实例摘要修复稳定包

状态FIXED，业务源码停写。本轮承接共享工作树已经存在的lastNote改动，补完整调用链及读回，没有再叠加源码修改。范围仅LongScreenshotStitcher.swift和不可分割的LongScreenshotSession.captureTick日志消费者。Monitor两文档不在本包范围。

### 实际读取版与差异边界

| 文件 | 本轮实际工作树快照 | 历史原文件阅读版 |
| --- | --- | --- |
| LongScreenshot/LongScreenshotStitcher.swift | 36463字节；mtime_ns=1796409244790000000；WORKTREE:lastNote-instance | 3387219dc3c05edddea1973ee42b8891d1b0c7cc |
| LongScreenshot/LongScreenshotSession.swift | 26255字节；mtime_ns=1796409244790000000；WORKTREE:lastNote-consumer | c798d663b50ff996aada21777a98ecf902f5454f |
| LongScreenshot/LongScreenshotCoordinator.swift | 23565字节；mtime_ns=1796317832370000000；本包只读消费者 | 346e5e32bd070953412a9b74b856f165917000c6 |

本轮文件身份由当前原文件内容、长度和mtime界定，历史文件提交另列，未把历史版本当成当前工作树提交。初次工具已返回Stitcher实际差异，本节完整改前函数由该差异在内存反向还原；Session改前体只撤掉本包lastNote读取一行，其余内容沿当前实际源文件。以下+12/-12为lastNote单包差异；整合者沿自身现有结果维护完整工作树差异。没有重查旧安装或变更源码版字段。

### 确定原因、完整读写及线程链

1. 每次LongScreenshotCoordinator.startSession222–265创建新LongScreenshotSession；Session82在每个实例中创建自己的stitcher，58创建自己的串行队列。队列标签相同不构成同一DispatchQueue实例。
2. Session.start179–214把首帧工作排到自身queue；startSampling217–233的DispatchSourceTimer也在该queue调用captureTick。finish261–290的补采沿同一queue，因此一个拼接器的搜索与该帧日志消费串行。
3. cancel248–258只设置现有停止/取消标志、停timer/stream并投主线程onFinish；它不等待已经进入append/searchOffset的同步计算。Coordinator.handleSessionFinished282–320清session后可接受新会话，旧闭包guard let self仍可在收尾前持有旧Session。两个会话由此可在不同队列同时写旧static lastNote；旧代码没有对该字符串作同步，失败原因或成功日志也可能取到另一会话的摘要。
4. 当前lastNote100为每个拼接器的var，初值“-”。searchOffset578在每次搜索入口复位，734/752/756/760覆盖本次候选摘要；append299/306两路对齐都调用当前实例searchOffset，357拼本实例失败原因。Session.captureTick424先在当前queue调用同一stitcher.append，432随后从stitcher.lastNote组成日志。搜索结束到日志读取之间没有另一个队列可以访问本会话的该字段。
5. 本轮Capture/工具范围的定向符号查询显示生产searchOffset调用只有append两处；lastNote读取只有append和Session当前日志。LongScreenshotDiagnostics.runStitcherCheck17起使用自己局部stitcher并在一个global闭包顺序append，不直接读写lastNote；保留原existing_test属性，不执行。trace仍是原可选静态配置，实例方法以Self.trace读取，无新增trace写点。
6. lastNote只保存String，不引入CGImage/画布/Session反向持有。它随本会话stitcher释放；取消后仅在途self及其同步计算按原生命周期结束。预览单槽/画布/失败收尾继续沿原已交包，本轮不改图片路径。

### 对齐行为的逐段对应

append236–399及searchOffset573–762已连续完整读回。改动只有实例归属和静态常量明确写Self；参数数组、hintDY/priorDY、refH/frameH、返回(dx,dy)和所有数值判断保持原代码：
- 跳顶0.13、最小重叠0.18、NCC阈值0.90；usableRows/ncc1D/ncc2D逐句无差异。
- 粗搜步长2、0.15入围、top5/间隔6、hint/prior两方向、精修±7/步长1和xStep5；横向±2、提升>0.02及xStep4保持。
- hint歧义取舍±8/差0.01、贴边maxDy-2、原0.80/0.86峰值条件保持。
- anchor回退、低纹理处理、2.5秒与六次失败、原resyncCount<2、20000高度、横移阈值1、minNewRows2，以及画布/签名/缓存更新顺序保持。该比较来自真实差异与完整函数阅读，没有运行对齐或合成输入。

### 原完整键与迁移对应

共同file前缀为apps/FrsetNext/Sources/。完整原身份取当前原CSV；原reviewed_revision保留，不用当前工作树替换。四个直接受影响原键建议FIXED；另外三个局部函数仅跟随外层static签名移除，保留既有REVIEWED_OK，不新增执行体阅读计数。

```json
[
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
      "owner": "LongScreenshotStitcher",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "var",
      "name": "lastNote",
      "signature": "static var lastNote",
      "has_body": 0,
      "property_kind": "stored",
      "line": 100,
      "lines": 0,
      "original_reviewed_revision": "3387219dc3c05edddea1973ee42b8891d1b0c7cc"
    },
    "new_signature": "var lastNote",
    "suggested_status": "FIXED"
  },
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
      "owner": "LongScreenshotStitcher",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "func",
      "name": "append",
      "signature": "func append(frame: CGImage, hintDY: Double, scrollSinceAppend: Double = 0) -> Outcome",
      "has_body": 1,
      "property_kind": "",
      "line": 236,
      "lines": 164,
      "original_reviewed_revision": "046e90f6+wt"
    },
    "new_signature": "func append(frame: CGImage, hintDY: Double, scrollSinceAppend: Double = 0) -> Outcome",
    "suggested_status": "FIXED"
  },
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
      "owner": "LongScreenshotStitcher",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "func",
      "name": "searchOffset",
      "signature": "static func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
      "has_body": 1,
      "property_kind": "",
      "line": 573,
      "lines": 190,
      "original_reviewed_revision": "70030300"
    },
    "new_signature": "func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
    "suggested_status": "FIXED"
  },
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotSession.swift",
      "owner": "LongScreenshotSession",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "func",
      "name": "captureTick",
      "signature": "private func captureTick(force: Bool)",
      "has_body": 1,
      "property_kind": "",
      "line": 337,
      "lines": 137,
      "original_reviewed_revision": "81e1ec9314d6bb51768562cf2b3bf8fcf52ba7be"
    },
    "new_signature": "private func captureTick(force: Bool)",
    "suggested_status": "FIXED"
  },
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
      "owner": "LongScreenshotStitcher::static func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "func",
      "name": "usableRows",
      "signature": "func usableRows(_ dy: Int) -> (top: Int, start: Int, end: Int)?",
      "has_body": 1,
      "property_kind": "",
      "line": 592,
      "lines": 8,
      "original_reviewed_revision": "3387219d"
    },
    "new_owner": "LongScreenshotStitcher::func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
    "new_signature": "func usableRows(_ dy: Int) -> (top: Int, start: Int, end: Int)?",
    "suggested_status": "REVIEWED_OK",
    "note": "仅外层签名映射，内部执行体无差异"
  },
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
      "owner": "LongScreenshotStitcher::static func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "func",
      "name": "ncc1D",
      "signature": "func ncc1D(_ dy: Int) -> Double",
      "has_body": 1,
      "property_kind": "",
      "line": 602,
      "lines": 22,
      "original_reviewed_revision": "3387219d"
    },
    "new_owner": "LongScreenshotStitcher::func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
    "new_signature": "func ncc1D(_ dy: Int) -> Double",
    "suggested_status": "REVIEWED_OK",
    "note": "仅外层签名映射，内部执行体无差异"
  },
  {
    "original": {
      "module": "Capture",
      "file": "Features/Capture/LongScreenshot/LongScreenshotStitcher.swift",
      "owner": "LongScreenshotStitcher::static func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
      "feature_id": "CAPTURE",
      "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
      "accessors": "",
      "kind": "func",
      "name": "ncc2D",
      "signature": "func ncc2D(_ dx: Int, _ dy: Int, xStep: Int) -> Double",
      "has_body": 1,
      "property_kind": "",
      "line": 650,
      "lines": 31,
      "original_reviewed_revision": "3387219d"
    },
    "new_owner": "LongScreenshotStitcher::func searchOffset(refGray: [UInt8], refW: Int, refH: Int, refRowMeans: [Double], frameGray: [UInt8], frameW: Int, frameH: Int, frameRowMeans: [Double], hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)?",
    "new_signature": "func ncc2D(_ dx: Int, _ dy: Int, xStep: Int) -> Double",
    "suggested_status": "REVIEWED_OK",
    "note": "仅外层签名映射，内部执行体无差异"
  }
]
```

### 单包实际差异

LongScreenshotStitcher.swift +11/-11，LongScreenshotSession.swift +1/-1，总计+12/-12。Session单包只对应lastNote读取一行，交Plato按原归属整合。

```diff
--- a/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotStitcher.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotStitcher.swift
@@ -96,8 +96,8 @@
     static let maxCanvasSide = 20000
     /// 对齐过程追踪（排障用；nil 时零开销）
     static var trace: ((String) -> Void)?
-    /// 最近一次搜索的候选摘要（排障用，失败日志会带上）
-    static var lastNote = "-"
+    /// 搜索摘要随拼接器保存；取消后的在途旧会话仍可继续对齐。
+    var lastNote = "-"
 
     // MARK: - 状态
 
@@ -296,14 +296,14 @@
         }
 
         let hint = Int(hintDY.rounded())
-        var off = Self.searchOffset(refGray: gray, refW: canvasWidth, refH: canvasHeight,
+        var off = searchOffset(refGray: gray, refW: canvasWidth, refH: canvasHeight,
                                     refRowMeans: rowMeans,
                                     frameGray: fg, frameW: fb.w, frameH: frameH,
                                     frameRowMeans: fRowMeans,
                                     hintDY: hint, priorDY: lastOffset.dy)
         // ② 兜底：与上一帧成功追加的帧对齐（此时它就在画布底部，位移=要追加的行数）
         if off == nil, let anchor = anchorFrame, anchor.w == fb.w {
-            off = Self.searchOffset(refGray: anchor.gray, refW: anchor.w, refH: anchor.h,
+            off = searchOffset(refGray: anchor.gray, refW: anchor.w, refH: anchor.h,
                                     refRowMeans: anchor.rowMeans,
                                     frameGray: fg, frameW: fb.w, frameH: frameH,
                                     frameRowMeans: fRowMeans,
@@ -354,7 +354,7 @@
                 return .appended(rows: rows)
             }
             if consecutiveFailures >= 3 { didDropContent = true }
-            lastReason = "对齐失败（无候选）｜" + Self.lastNote
+            lastReason = "对齐失败（无候选）｜" + lastNote
             return .failed(lastReason)
         }
         // ③ 横向漂移：长截图只允许竖向滚动，横向超过阈值说明误匹配
@@ -570,7 +570,7 @@
     ///
     /// 约定：**帧第 0 行对应参照图第 (refH - frameH + dy) 行**。
     /// `dy > 0` = 内容向下滚（底部露出新内容），要追加的正是帧的最后 dy 行。
-    static func searchOffset(refGray: [UInt8], refW: Int, refH: Int,
+    func searchOffset(refGray: [UInt8], refW: Int, refH: Int,
                              refRowMeans: [Double],
                              frameGray: [UInt8], frameW: Int, frameH: Int,
                              frameRowMeans: [Double],
@@ -579,9 +579,9 @@
         guard refW == frameW, refW > 16, refH > 32, frameH > 32 else { return nil }
 
         // 顶部吸顶层不参与匹配；底部 2 行也不参与（个别 App 有明显描边抖动）
-        let fSkip = min(frameH / 3, Int(Double(frameH) * topSkipFraction))
+        let fSkip = min(frameH / 3, Int(Double(frameH) * Self.topSkipFraction))
         let fEnd = max(fSkip + 16, frameH - 2)
-        let minOverlap = max(24, Int(Double(frameH) * minOverlapFraction))
+        let minOverlap = max(24, Int(Double(frameH) * Self.minOverlapFraction))
         let maxDy = frameH - minOverlap
         guard maxDy > 8, refH > minOverlap else { return nil }
 
@@ -693,7 +693,7 @@
         guard !refined.isEmpty else { return nil }
         refined.sort { $0.ncc > $1.ncc }
 
-        if let trace {
+        if let trace = Self.trace {
             let seedsText = seeds.map(String.init).joined(separator: ",")
             let topCoarse = coarse.prefix(5)
                 .map { "\($0.dy):" + String(format: "%.3f", $0.score) }
@@ -737,7 +737,7 @@
         // 接受条件：① 分数够高；或 ② 分数中等但**峰值显著高于次峰**——真实网页顶部
         // 常有 15-25% 高的吸顶栏/固定工具条，它们不参与位移，会把整体 NCC 拉低到
         // 0.8x；这种情况下「位移唯一」比「分数绝对值」更能说明问题。
-        if best.ncc < minNCC {
+        if best.ncc < Self.minNCC {
             let distinct = refined.filter { abs($0.dy - best.dy) > 8 }
             let runnerUp = distinct.map(\.ncc).max() ?? 0
             // 两种可接受的「次优场景」：
@@ -750,7 +750,7 @@
             let uniqueStrong = distinct.isEmpty && best.ncc >= 0.86
             guard clearWinner || uniqueStrong else {
                 lastNote = String(format: "best %.3f @dy=%d 低于阈值%.2f（次峰%.3f）",
-                                  best.ncc, best.dy, minNCC, runnerUp)
+                                  best.ncc, best.dy, Self.minNCC, runnerUp)
                 return nil
             }
             lastNote = String(format: "ncc %.3f @dy=%d（次峰%.3f，峰值判定通过）",
--- a/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift
@@ -429,7 +429,7 @@
             scrollSinceAppend = 0
             Log.info("Capture", "长截图追加 \(rows) 行：画布 \(stitcher.canvasWidth)×\(stitcher.canvasHeight)"
                      + "（本帧 \(target.width)×\(target.height)，位移 d(\(stitcher.lastOffset.dx),\(stitcher.lastOffset.dy))，"
-                     + "滚动提示 δ=(\(Int(deltaX)),\(Int(delta)))，\(LongScreenshotStitcher.lastNote)）")
+                     + "滚动提示 δ=(\(Int(deltaX)),\(Int(delta)))，\(stitcher.lastNote)）")
         case .unchanged(let reason):
             Log.debug("Capture", "长截图本帧未追加：\(reason)（δ=(\(Int(deltaX)),\(Int(delta)))）")
         case .failed(let reason):
```

### append完整前后函数

改前（本包反向还原，236–399）：
```swift
    func append(frame: CGImage, hintDY: Double, scrollSinceAppend: Double = 0) -> Outcome {
        guard frame.width > 0, frame.height > 0 else {
            lastReason = "无法解码帧"
            return .failed(lastReason)
        }
        var normalizedFrame = frame

        // 帧宽必须与画布一致；±4px 以内（同步回退路径可能差 1-2px）重绘对齐，
        // 超过就丢帧——宽度不一致继续拼会把整幅图拉宽。
        if canvasWidth > 0, frame.width != canvasWidth {
            guard abs(frame.width - canvasWidth) <= 4,
                  let fixed = Self.redraw(image: frame, width: canvasWidth) else {
                lastReason = "帧宽 \(frame.width) 与画布 \(canvasWidth) 不一致"
                return .failed(lastReason)
            }
            normalizedFrame = fixed
        }

        let sig = Self.graySignature(frame, width: Self.identitySignatureWidth)
        // 与上次**成功追加**的内容完全相同 → 跳过（静止画面不该每 100ms 跑一次搜索）。
        // 注意：绝不能拿「上次采样帧」当基准——那会让失败帧之后的画面被误判为没变化，
        // 整段内容再也进不了画布（v150 的致命 bug）。
        if let last = lastAppendedSignature, let sig,
           Self.meanAbsDiff(sig, last) < Self.identityThreshold {
            lastReason = "与上次追加内容相同"
            return .unchanged(lastReason)
        }

        // 静止帧无需整帧RGBA；只有内容变化才构造像素缓冲。
        let fb = LongShotRGBA(image: normalizedFrame)
        let fg = Self.grayBuffer(fb)
        let fRowMeans = Self.rowMeans(fg, w: fb.w, h: fb.h)

        // ① 首帧：直接作为画布
        if bytes.isEmpty {
            bytes = fb.bytes
            canvasColorSpace = fb.colorSpace
            gray = fg
            rowMeans = fRowMeans
            canvasWidth = fb.w
            canvasHeight = fb.h
            lastAppendedSignature = sig
            anchorFrame = FrameRef(gray: fg, w: fb.w, h: fb.h, rowMeans: fRowMeans)
            lastOffset = (0, 0)
            appendedRows = 0
            lastAppendAt = CFAbsoluteTimeGetCurrent()
            cachedImage = nil
            cachedHeight = -1
            lastReason = ""
            return .appended(rows: fb.h)
        }

        guard fb.w == canvasWidth else {
            lastReason = "帧宽不一致"
            return .failed(lastReason)
        }
        let frameH = fb.h
        guard frameH > 32, canvasHeight > 32 else {
            lastReason = "画布/帧过小"
            return .failed(lastReason)
        }

        let hint = Int(hintDY.rounded())
        var off = Self.searchOffset(refGray: gray, refW: canvasWidth, refH: canvasHeight,
                                    refRowMeans: rowMeans,
                                    frameGray: fg, frameW: fb.w, frameH: frameH,
                                    frameRowMeans: fRowMeans,
                                    hintDY: hint, priorDY: lastOffset.dy)
        // ② 兜底：与上一帧成功追加的帧对齐（此时它就在画布底部，位移=要追加的行数）
        if off == nil, let anchor = anchorFrame, anchor.w == fb.w {
            off = Self.searchOffset(refGray: anchor.gray, refW: anchor.w, refH: anchor.h,
                                    refRowMeans: anchor.rowMeans,
                                    frameGray: fg, frameW: fb.w, frameH: frameH,
                                    frameRowMeans: fRowMeans,
                                    hintDY: hint, priorDY: lastOffset.dy)
        }

        guard let off else {
            consecutiveFailures += 1
            // v151：连续失败说明画面已经跳到搜索窗之外（滚动过快、目标 App 自己跳转）。
            // 与其把后面所有内容一起丢掉（旧实现就是永久卡死），不如整帧追加并记下
            // 「这段可能重复/缺行」，让用户至少拿到完整的后半段。
            // 纯色/空白帧：没有任何可对齐的纹理，整帧追加只会把空白重复一段。
            // 这种「失败」是正常的（用户已经滚到页面底部），不要重同步。
            let skipTop = min(frameH / 3, Int(Double(frameH) * Self.topSkipFraction))
            if Self.isLowTexture(Array(fRowMeans[skipTop...])) {
                lastReason = "画面为空白，无可对齐内容"
                return .unchanged(lastReason)
            }
            // 是否真的跳了一屏：优先用「上次成功追加以来的累计滚动量」，它比计时可靠——
            // 目标窗口在后台重绘时可能连续几帧都是半成品（NCC 0.8 左右、无次峰），
            // 那是渲染问题，不是跳跃，整帧重同步只会把画布搞乱。
            let sinceLastAppend = CFAbsoluteTimeGetCurrent() - lastAppendAt
            let jumpedFar = abs(scrollSinceAppend) > Double(frameH) * 0.7
            let stalledTooLong = sinceLastAppend > 2.5 && consecutiveFailures >= 6
            if (jumpedFar || stalledTooLong), resyncCount < 2, canvasHeight >= frameH {
                let rows = frameH - skipTop
                guard canvasHeight + rows <= Self.maxCanvasSide else {
                    lastReason = "画布已达 \(Self.maxCanvasSide)px 上限"
                    return .failed(lastReason)
                }
                resyncCount += 1
                didDropContent = true
                // 重同步也只追加「非吸顶层」：顶部 13% 可能是固定的导航栏，
                // 整帧塞进画布会在图中间印出一条重复的导航。
                let strip = Self.strip(fb, startRow: skipTop, rows: rows, dx: 0, width: canvasWidth)
                Self.appendStrip(&bytes, &gray, &rowMeans,
                                 strip: strip, rows: rows, width: canvasWidth)
                canvasHeight += rows
                appendedRows += rows
                lastOffset = (0, rows)
                lastAppendedSignature = sig
                anchorFrame = FrameRef(gray: fg, w: fb.w, h: fb.h, rowMeans: fRowMeans)
                lastAppendAt = CFAbsoluteTimeGetCurrent()
                cachedImage = nil
                cachedHeight = -1
                lastReason = "重同步：整帧追加（第 \(resyncCount) 次）"
                consecutiveFailures = 0
                return .appended(rows: rows)
            }
            if consecutiveFailures >= 3 { didDropContent = true }
            lastReason = "对齐失败（无候选）｜" + Self.lastNote
            return .failed(lastReason)
        }
        // ③ 横向漂移：长截图只允许竖向滚动，横向超过阈值说明误匹配
        guard abs(off.dx) <= Self.maxHorizontalDrift else {
            consecutiveFailures += 1
            lastReason = "横向漂移 \(off.dx)px"
            return .failed(lastReason)
        }
        // ④ 向上滚动：不裁剪画布（回弹/回看不应删掉已采内容），等用户回滚
        guard off.dy >= Self.minNewRows else {
            if off.dy < -Self.minNewRows {
                lastReason = "向上滚动（dy=\(off.dy)）"
            } else {
                lastReason = "没有新内容（dy=\(off.dy)）"
            }
            return .unchanged(lastReason)
        }
        // ⑤ 追加底部 dy 行
        guard canvasHeight + off.dy <= Self.maxCanvasSide else {
            lastReason = "画布已达 \(Self.maxCanvasSide)px 上限"
            return .failed(lastReason)
        }
        let startRow = frameH - off.dy
        guard startRow >= 0, off.dy < frameH else {
            lastReason = "位移 \(off.dy) 超过帧高 \(frameH)"
            return .failed(lastReason)
        }
        let strip = Self.strip(fb, startRow: startRow, rows: off.dy, dx: off.dx, width: canvasWidth)
        Self.appendStrip(&bytes, &gray, &rowMeans,
                         strip: strip, rows: off.dy, width: canvasWidth)
        canvasHeight += off.dy
        appendedRows += off.dy
        lastOffset = (off.dx, off.dy)
        lastAppendedSignature = sig
        anchorFrame = FrameRef(gray: fg, w: fb.w, h: fb.h, rowMeans: fRowMeans)
        lastAppendAt = CFAbsoluteTimeGetCurrent()
        cachedImage = nil
        cachedHeight = -1
        lastReason = ""
        consecutiveFailures = 0
        return .appended(rows: off.dy)
    }
```

改后（当前实际源文件236–399）：
```swift
    func append(frame: CGImage, hintDY: Double, scrollSinceAppend: Double = 0) -> Outcome {
        guard frame.width > 0, frame.height > 0 else {
            lastReason = "无法解码帧"
            return .failed(lastReason)
        }
        var normalizedFrame = frame

        // 帧宽必须与画布一致；±4px 以内（同步回退路径可能差 1-2px）重绘对齐，
        // 超过就丢帧——宽度不一致继续拼会把整幅图拉宽。
        if canvasWidth > 0, frame.width != canvasWidth {
            guard abs(frame.width - canvasWidth) <= 4,
                  let fixed = Self.redraw(image: frame, width: canvasWidth) else {
                lastReason = "帧宽 \(frame.width) 与画布 \(canvasWidth) 不一致"
                return .failed(lastReason)
            }
            normalizedFrame = fixed
        }

        let sig = Self.graySignature(frame, width: Self.identitySignatureWidth)
        // 与上次**成功追加**的内容完全相同 → 跳过（静止画面不该每 100ms 跑一次搜索）。
        // 注意：绝不能拿「上次采样帧」当基准——那会让失败帧之后的画面被误判为没变化，
        // 整段内容再也进不了画布（v150 的致命 bug）。
        if let last = lastAppendedSignature, let sig,
           Self.meanAbsDiff(sig, last) < Self.identityThreshold {
            lastReason = "与上次追加内容相同"
            return .unchanged(lastReason)
        }

        // 静止帧无需整帧RGBA；只有内容变化才构造像素缓冲。
        let fb = LongShotRGBA(image: normalizedFrame)
        let fg = Self.grayBuffer(fb)
        let fRowMeans = Self.rowMeans(fg, w: fb.w, h: fb.h)

        // ① 首帧：直接作为画布
        if bytes.isEmpty {
            bytes = fb.bytes
            canvasColorSpace = fb.colorSpace
            gray = fg
            rowMeans = fRowMeans
            canvasWidth = fb.w
            canvasHeight = fb.h
            lastAppendedSignature = sig
            anchorFrame = FrameRef(gray: fg, w: fb.w, h: fb.h, rowMeans: fRowMeans)
            lastOffset = (0, 0)
            appendedRows = 0
            lastAppendAt = CFAbsoluteTimeGetCurrent()
            cachedImage = nil
            cachedHeight = -1
            lastReason = ""
            return .appended(rows: fb.h)
        }

        guard fb.w == canvasWidth else {
            lastReason = "帧宽不一致"
            return .failed(lastReason)
        }
        let frameH = fb.h
        guard frameH > 32, canvasHeight > 32 else {
            lastReason = "画布/帧过小"
            return .failed(lastReason)
        }

        let hint = Int(hintDY.rounded())
        var off = searchOffset(refGray: gray, refW: canvasWidth, refH: canvasHeight,
                                    refRowMeans: rowMeans,
                                    frameGray: fg, frameW: fb.w, frameH: frameH,
                                    frameRowMeans: fRowMeans,
                                    hintDY: hint, priorDY: lastOffset.dy)
        // ② 兜底：与上一帧成功追加的帧对齐（此时它就在画布底部，位移=要追加的行数）
        if off == nil, let anchor = anchorFrame, anchor.w == fb.w {
            off = searchOffset(refGray: anchor.gray, refW: anchor.w, refH: anchor.h,
                                    refRowMeans: anchor.rowMeans,
                                    frameGray: fg, frameW: fb.w, frameH: frameH,
                                    frameRowMeans: fRowMeans,
                                    hintDY: hint, priorDY: lastOffset.dy)
        }

        guard let off else {
            consecutiveFailures += 1
            // v151：连续失败说明画面已经跳到搜索窗之外（滚动过快、目标 App 自己跳转）。
            // 与其把后面所有内容一起丢掉（旧实现就是永久卡死），不如整帧追加并记下
            // 「这段可能重复/缺行」，让用户至少拿到完整的后半段。
            // 纯色/空白帧：没有任何可对齐的纹理，整帧追加只会把空白重复一段。
            // 这种「失败」是正常的（用户已经滚到页面底部），不要重同步。
            let skipTop = min(frameH / 3, Int(Double(frameH) * Self.topSkipFraction))
            if Self.isLowTexture(Array(fRowMeans[skipTop...])) {
                lastReason = "画面为空白，无可对齐内容"
                return .unchanged(lastReason)
            }
            // 是否真的跳了一屏：优先用「上次成功追加以来的累计滚动量」，它比计时可靠——
            // 目标窗口在后台重绘时可能连续几帧都是半成品（NCC 0.8 左右、无次峰），
            // 那是渲染问题，不是跳跃，整帧重同步只会把画布搞乱。
            let sinceLastAppend = CFAbsoluteTimeGetCurrent() - lastAppendAt
            let jumpedFar = abs(scrollSinceAppend) > Double(frameH) * 0.7
            let stalledTooLong = sinceLastAppend > 2.5 && consecutiveFailures >= 6
            if (jumpedFar || stalledTooLong), resyncCount < 2, canvasHeight >= frameH {
                let rows = frameH - skipTop
                guard canvasHeight + rows <= Self.maxCanvasSide else {
                    lastReason = "画布已达 \(Self.maxCanvasSide)px 上限"
                    return .failed(lastReason)
                }
                resyncCount += 1
                didDropContent = true
                // 重同步也只追加「非吸顶层」：顶部 13% 可能是固定的导航栏，
                // 整帧塞进画布会在图中间印出一条重复的导航。
                let strip = Self.strip(fb, startRow: skipTop, rows: rows, dx: 0, width: canvasWidth)
                Self.appendStrip(&bytes, &gray, &rowMeans,
                                 strip: strip, rows: rows, width: canvasWidth)
                canvasHeight += rows
                appendedRows += rows
                lastOffset = (0, rows)
                lastAppendedSignature = sig
                anchorFrame = FrameRef(gray: fg, w: fb.w, h: fb.h, rowMeans: fRowMeans)
                lastAppendAt = CFAbsoluteTimeGetCurrent()
                cachedImage = nil
                cachedHeight = -1
                lastReason = "重同步：整帧追加（第 \(resyncCount) 次）"
                consecutiveFailures = 0
                return .appended(rows: rows)
            }
            if consecutiveFailures >= 3 { didDropContent = true }
            lastReason = "对齐失败（无候选）｜" + lastNote
            return .failed(lastReason)
        }
        // ③ 横向漂移：长截图只允许竖向滚动，横向超过阈值说明误匹配
        guard abs(off.dx) <= Self.maxHorizontalDrift else {
            consecutiveFailures += 1
            lastReason = "横向漂移 \(off.dx)px"
            return .failed(lastReason)
        }
        // ④ 向上滚动：不裁剪画布（回弹/回看不应删掉已采内容），等用户回滚
        guard off.dy >= Self.minNewRows else {
            if off.dy < -Self.minNewRows {
                lastReason = "向上滚动（dy=\(off.dy)）"
            } else {
                lastReason = "没有新内容（dy=\(off.dy)）"
            }
            return .unchanged(lastReason)
        }
        // ⑤ 追加底部 dy 行
        guard canvasHeight + off.dy <= Self.maxCanvasSide else {
            lastReason = "画布已达 \(Self.maxCanvasSide)px 上限"
            return .failed(lastReason)
        }
        let startRow = frameH - off.dy
        guard startRow >= 0, off.dy < frameH else {
            lastReason = "位移 \(off.dy) 超过帧高 \(frameH)"
            return .failed(lastReason)
        }
        let strip = Self.strip(fb, startRow: startRow, rows: off.dy, dx: off.dx, width: canvasWidth)
        Self.appendStrip(&bytes, &gray, &rowMeans,
                         strip: strip, rows: off.dy, width: canvasWidth)
        canvasHeight += off.dy
        appendedRows += off.dy
        lastOffset = (off.dx, off.dy)
        lastAppendedSignature = sig
        anchorFrame = FrameRef(gray: fg, w: fb.w, h: fb.h, rowMeans: fRowMeans)
        lastAppendAt = CFAbsoluteTimeGetCurrent()
        cachedImage = nil
        cachedHeight = -1
        lastReason = ""
        consecutiveFailures = 0
        return .appended(rows: off.dy)
    }
```

### searchOffset完整前后函数

改前（573–762，含原三个局部函数）：
```swift
    static func searchOffset(refGray: [UInt8], refW: Int, refH: Int,
                             refRowMeans: [Double],
                             frameGray: [UInt8], frameW: Int, frameH: Int,
                             frameRowMeans: [Double],
                             hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)? {
        lastNote = "-"
        guard refW == frameW, refW > 16, refH > 32, frameH > 32 else { return nil }

        // 顶部吸顶层不参与匹配；底部 2 行也不参与（个别 App 有明显描边抖动）
        let fSkip = min(frameH / 3, Int(Double(frameH) * topSkipFraction))
        let fEnd = max(fSkip + 16, frameH - 2)
        let minOverlap = max(24, Int(Double(frameH) * minOverlapFraction))
        let maxDy = frameH - minOverlap
        guard maxDy > 8, refH > minOverlap else { return nil }

        /// 某个 dy 下「实际可用于比对」的帧行区间。
        /// 关键：位移接近帧高时重叠只剩一百多行，再扣掉吸顶栏就不足最小重叠，
        /// 旧写法会直接判「无候选」——快速滚动时表现为整段丢失。
        /// 这里把吸顶跳过量按剩余重叠自适应收缩，保证至少 minOverlap 行可比。
        func usableRows(_ dy: Int) -> (top: Int, start: Int, end: Int)? {
            let top = refH - frameH + dy
            let end = min(frameH, refH - top)
            guard end > 0 else { return nil }
            let start = min(min(fSkip, fEnd), max(0, end - minOverlap))
            guard end - start >= minOverlap else { return nil }
            return (top, start, end)
        }

        // MARK: 一维 NCC（行均值）
        func ncc1D(_ dy: Int) -> Double {
            guard let u = usableRows(dy) else { return -1 }
            let top = u.top
            var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0, n = 0.0
            var f = u.start
            while f < u.end {
                let r = top + f
                if r >= 0, r < refH {
                    let a = frameRowMeans[f], b = refRowMeans[r]
                    sa += a; sb += b
                    saa += a * a; sbb += b * b; sab += a * b
                    n += 1
                }
                f += 1
            }
            guard n >= Double(minOverlap) else { return -1 }
            let cov = n * sab - sa * sb
            let va = n * saa - sa * sa
            let vb = n * sbb - sb * sb
            guard va > 1e-3, vb > 1e-3 else { return -1 }   // 一侧无纹理：不可信
            return cov / (va * vb).squareRoot()
        }

        var coarse: [(dy: Int, score: Double)] = []
        var dy = -maxDy
        while dy <= maxDy {
            let s = ncc1D(dy)
            if s > 0.15 { coarse.append((dy, s)) }
            dy += 2
        }
        guard !coarse.isEmpty else { return nil }
        coarse.sort { $0.score > $1.score }

        // 取 top-5（相互间隔 >6px，避免同一个峰的邻居占满配额）
        var seeds: [Int] = []
        for c in coarse where seeds.count < 5 {
            if seeds.allSatisfy({ abs($0 - c.dy) > 6 }) { seeds.append(c.dy) }
        }
        // 关键：内容重复（列表/表格/等高段落）时，粗搜的第一名可能是「另一个长得一样的段」。
        // 滚动量提示和上次位移必须无条件进入候选——它们才是真实位移的强先验。
        // 符号存疑（滚轮方向可能被系统反转），两个方向都放进去，交给 NCC 裁决。
        for extra in [hintDY, -hintDY, priorDY, -priorDY]
        where abs(extra) >= 4 && abs(extra) <= maxDy {
            if seeds.allSatisfy({ abs($0 - extra) > 6 }) { seeds.append(extra) }
        }
        guard !seeds.isEmpty else { return nil }

        // MARK: 二维 NCC（逐像素，灰度）
        func ncc2D(_ dx: Int, _ dy: Int, xStep: Int) -> Double {
            guard let u = usableRows(dy) else { return -1 }
            let top = u.top
            var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0, n = 0.0
            var f = u.start
            while f < u.end {
                let r = top + f
                guard r >= 0, r < refH else { f += 1; continue }
                let fRow = f * frameW
                let rRow = r * refW
                var x = 0
                while x < frameW {
                    let rx = x + dx
                    if rx >= 0, rx < refW {
                        let a = Double(frameGray[fRow + x])
                        let b = Double(refGray[rRow + rx])
                        sa += a; sb += b
                        saa += a * a; sbb += b * b; sab += a * b
                        n += 1
                    }
                    x += xStep
                }
                f += 1
            }
            guard n > 0 else { return -1 }
            let cov = n * sab - sa * sb
            let va = n * saa - sa * sa
            let vb = n * sbb - sb * sb
            guard va > 1e-3, vb > 1e-3 else { return -1 }
            return cov / (va * vb).squareRoot()
        }

        // 精校：每个种子 dy ±7（1px 步进），先只校竖向
        var refined: [Candidate] = []
        for seed in seeds {
            var y = max(-maxDy, seed - 7)
            let yEnd = min(maxDy, seed + 7)
            while y <= yEnd {
                let s = ncc2D(0, y, xStep: 5)
                if s > 0.5 { refined.append(Candidate(dx: 0, dy: y, ncc: s)) }
                y += 1
            }
        }
        guard !refined.isEmpty else { return nil }
        refined.sort { $0.ncc > $1.ncc }

        if let trace {
            let seedsText = seeds.map(String.init).joined(separator: ",")
            let topCoarse = coarse.prefix(5)
                .map { "\($0.dy):" + String(format: "%.3f", $0.score) }
                .joined(separator: " ")
            let topRefined = refined.prefix(5)
                .map { "\($0.dy):" + String(format: "%.3f", $0.ncc) }
                .joined(separator: " ")
            trace("refH=\(refH) frameH=\(frameH) skip=\(fSkip) maxDy=\(maxDy)｜粗搜 \(topCoarse)｜种子 \(seedsText)｜精修 \(topRefined)")
        }

        // 横向：长截图不该横移，dx=0 是默认答案。只有当某个横向偏移能把 NCC 明显拉高
        // （>0.02）时才考虑——否则文字页面上 ±1px 的分数抖动会让它「漂」出 3px 再被丢弃，
        // 一帧丢弃就可能让画布落后超过一屏，整场采集再也接不上。
        var best = refined[0]
        let nccAtZero = ncc2D(0, best.dy, xStep: 4)
        if nccAtZero > best.ncc { best = Candidate(dx: 0, dy: best.dy, ncc: nccAtZero) }
        var dxCand = -2
        while dxCand <= 2 {
            if dxCand != 0 {
                let s = ncc2D(dxCand, best.dy, xStep: 4)
                if s > best.ncc + 0.02 { best = Candidate(dx: dxCand, dy: best.dy, ncc: s) }
            }
            dxCand += 1
        }

        // 多候选歧义：内容高度重复（表格/列表）时会有多个高分峰。
        // 用滚动量提示（取绝对值，避免滚轮符号因设备反转）在「相差 ≤0.01」的候选里挑最接近的。
        if abs(hintDY) >= 4 {
            let near = refined.filter { abs(abs($0.dy) - abs(hintDY)) <= 8 }
                .max { $0.ncc < $1.ncc }
            if let near, near.ncc >= best.ncc - 0.01, abs(near.dy) > 8 {
                best = Candidate(dx: best.dx, dy: near.dy, ncc: near.ncc)
            }
        }

        // 命中搜索窗边界 = 真实位移可能更大，本帧无法可信对齐
        guard abs(best.dy) < maxDy - 2 else {
            lastNote = String(format: "best %.3f @dy=%d 贴边(band=%d)", best.ncc, best.dy, maxDy)
            return nil
        }
        // 接受条件：① 分数够高；或 ② 分数中等但**峰值显著高于次峰**——真实网页顶部
        // 常有 15-25% 高的吸顶栏/固定工具条，它们不参与位移，会把整体 NCC 拉低到
        // 0.8x；这种情况下「位移唯一」比「分数绝对值」更能说明问题。
        if best.ncc < minNCC {
            let distinct = refined.filter { abs($0.dy - best.dy) > 8 }
            let runnerUp = distinct.map(\.ncc).max() ?? 0
            // 两种可接受的「次优场景」：
            // ① 有可比候选，且明显低于最优（差距 ≥0.06）
            // ② 压根没有第二个候选（其余候选都没过 0.5 的入围线）——这本身就是
            //    「位移唯一」的证据，只要分数不太低（≥0.86）就接受。
            //    （纯色/半成品帧的孤峰通常在 0.6-0.8，仍会被挡掉。）
            let clearWinner = !distinct.isEmpty && best.ncc >= 0.80
                && runnerUp <= best.ncc - 0.06
            let uniqueStrong = distinct.isEmpty && best.ncc >= 0.86
            guard clearWinner || uniqueStrong else {
                lastNote = String(format: "best %.3f @dy=%d 低于阈值%.2f（次峰%.3f）",
                                  best.ncc, best.dy, minNCC, runnerUp)
                return nil
            }
            lastNote = String(format: "ncc %.3f @dy=%d（次峰%.3f，峰值判定通过）",
                              best.ncc, best.dy, runnerUp)
            return (best.dx, best.dy)
        }
        lastNote = String(format: "ncc %.3f @dy=%d", best.ncc, best.dy)
        return (best.dx, best.dy)
    }
```

改后（当前实际源文件573–762，含原三个局部函数）：
```swift
    func searchOffset(refGray: [UInt8], refW: Int, refH: Int,
                             refRowMeans: [Double],
                             frameGray: [UInt8], frameW: Int, frameH: Int,
                             frameRowMeans: [Double],
                             hintDY: Int, priorDY: Int) -> (dx: Int, dy: Int)? {
        lastNote = "-"
        guard refW == frameW, refW > 16, refH > 32, frameH > 32 else { return nil }

        // 顶部吸顶层不参与匹配；底部 2 行也不参与（个别 App 有明显描边抖动）
        let fSkip = min(frameH / 3, Int(Double(frameH) * Self.topSkipFraction))
        let fEnd = max(fSkip + 16, frameH - 2)
        let minOverlap = max(24, Int(Double(frameH) * Self.minOverlapFraction))
        let maxDy = frameH - minOverlap
        guard maxDy > 8, refH > minOverlap else { return nil }

        /// 某个 dy 下「实际可用于比对」的帧行区间。
        /// 关键：位移接近帧高时重叠只剩一百多行，再扣掉吸顶栏就不足最小重叠，
        /// 旧写法会直接判「无候选」——快速滚动时表现为整段丢失。
        /// 这里把吸顶跳过量按剩余重叠自适应收缩，保证至少 minOverlap 行可比。
        func usableRows(_ dy: Int) -> (top: Int, start: Int, end: Int)? {
            let top = refH - frameH + dy
            let end = min(frameH, refH - top)
            guard end > 0 else { return nil }
            let start = min(min(fSkip, fEnd), max(0, end - minOverlap))
            guard end - start >= minOverlap else { return nil }
            return (top, start, end)
        }

        // MARK: 一维 NCC（行均值）
        func ncc1D(_ dy: Int) -> Double {
            guard let u = usableRows(dy) else { return -1 }
            let top = u.top
            var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0, n = 0.0
            var f = u.start
            while f < u.end {
                let r = top + f
                if r >= 0, r < refH {
                    let a = frameRowMeans[f], b = refRowMeans[r]
                    sa += a; sb += b
                    saa += a * a; sbb += b * b; sab += a * b
                    n += 1
                }
                f += 1
            }
            guard n >= Double(minOverlap) else { return -1 }
            let cov = n * sab - sa * sb
            let va = n * saa - sa * sa
            let vb = n * sbb - sb * sb
            guard va > 1e-3, vb > 1e-3 else { return -1 }   // 一侧无纹理：不可信
            return cov / (va * vb).squareRoot()
        }

        var coarse: [(dy: Int, score: Double)] = []
        var dy = -maxDy
        while dy <= maxDy {
            let s = ncc1D(dy)
            if s > 0.15 { coarse.append((dy, s)) }
            dy += 2
        }
        guard !coarse.isEmpty else { return nil }
        coarse.sort { $0.score > $1.score }

        // 取 top-5（相互间隔 >6px，避免同一个峰的邻居占满配额）
        var seeds: [Int] = []
        for c in coarse where seeds.count < 5 {
            if seeds.allSatisfy({ abs($0 - c.dy) > 6 }) { seeds.append(c.dy) }
        }
        // 关键：内容重复（列表/表格/等高段落）时，粗搜的第一名可能是「另一个长得一样的段」。
        // 滚动量提示和上次位移必须无条件进入候选——它们才是真实位移的强先验。
        // 符号存疑（滚轮方向可能被系统反转），两个方向都放进去，交给 NCC 裁决。
        for extra in [hintDY, -hintDY, priorDY, -priorDY]
        where abs(extra) >= 4 && abs(extra) <= maxDy {
            if seeds.allSatisfy({ abs($0 - extra) > 6 }) { seeds.append(extra) }
        }
        guard !seeds.isEmpty else { return nil }

        // MARK: 二维 NCC（逐像素，灰度）
        func ncc2D(_ dx: Int, _ dy: Int, xStep: Int) -> Double {
            guard let u = usableRows(dy) else { return -1 }
            let top = u.top
            var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0, n = 0.0
            var f = u.start
            while f < u.end {
                let r = top + f
                guard r >= 0, r < refH else { f += 1; continue }
                let fRow = f * frameW
                let rRow = r * refW
                var x = 0
                while x < frameW {
                    let rx = x + dx
                    if rx >= 0, rx < refW {
                        let a = Double(frameGray[fRow + x])
                        let b = Double(refGray[rRow + rx])
                        sa += a; sb += b
                        saa += a * a; sbb += b * b; sab += a * b
                        n += 1
                    }
                    x += xStep
                }
                f += 1
            }
            guard n > 0 else { return -1 }
            let cov = n * sab - sa * sb
            let va = n * saa - sa * sa
            let vb = n * sbb - sb * sb
            guard va > 1e-3, vb > 1e-3 else { return -1 }
            return cov / (va * vb).squareRoot()
        }

        // 精校：每个种子 dy ±7（1px 步进），先只校竖向
        var refined: [Candidate] = []
        for seed in seeds {
            var y = max(-maxDy, seed - 7)
            let yEnd = min(maxDy, seed + 7)
            while y <= yEnd {
                let s = ncc2D(0, y, xStep: 5)
                if s > 0.5 { refined.append(Candidate(dx: 0, dy: y, ncc: s)) }
                y += 1
            }
        }
        guard !refined.isEmpty else { return nil }
        refined.sort { $0.ncc > $1.ncc }

        if let trace = Self.trace {
            let seedsText = seeds.map(String.init).joined(separator: ",")
            let topCoarse = coarse.prefix(5)
                .map { "\($0.dy):" + String(format: "%.3f", $0.score) }
                .joined(separator: " ")
            let topRefined = refined.prefix(5)
                .map { "\($0.dy):" + String(format: "%.3f", $0.ncc) }
                .joined(separator: " ")
            trace("refH=\(refH) frameH=\(frameH) skip=\(fSkip) maxDy=\(maxDy)｜粗搜 \(topCoarse)｜种子 \(seedsText)｜精修 \(topRefined)")
        }

        // 横向：长截图不该横移，dx=0 是默认答案。只有当某个横向偏移能把 NCC 明显拉高
        // （>0.02）时才考虑——否则文字页面上 ±1px 的分数抖动会让它「漂」出 3px 再被丢弃，
        // 一帧丢弃就可能让画布落后超过一屏，整场采集再也接不上。
        var best = refined[0]
        let nccAtZero = ncc2D(0, best.dy, xStep: 4)
        if nccAtZero > best.ncc { best = Candidate(dx: 0, dy: best.dy, ncc: nccAtZero) }
        var dxCand = -2
        while dxCand <= 2 {
            if dxCand != 0 {
                let s = ncc2D(dxCand, best.dy, xStep: 4)
                if s > best.ncc + 0.02 { best = Candidate(dx: dxCand, dy: best.dy, ncc: s) }
            }
            dxCand += 1
        }

        // 多候选歧义：内容高度重复（表格/列表）时会有多个高分峰。
        // 用滚动量提示（取绝对值，避免滚轮符号因设备反转）在「相差 ≤0.01」的候选里挑最接近的。
        if abs(hintDY) >= 4 {
            let near = refined.filter { abs(abs($0.dy) - abs(hintDY)) <= 8 }
                .max { $0.ncc < $1.ncc }
            if let near, near.ncc >= best.ncc - 0.01, abs(near.dy) > 8 {
                best = Candidate(dx: best.dx, dy: near.dy, ncc: near.ncc)
            }
        }

        // 命中搜索窗边界 = 真实位移可能更大，本帧无法可信对齐
        guard abs(best.dy) < maxDy - 2 else {
            lastNote = String(format: "best %.3f @dy=%d 贴边(band=%d)", best.ncc, best.dy, maxDy)
            return nil
        }
        // 接受条件：① 分数够高；或 ② 分数中等但**峰值显著高于次峰**——真实网页顶部
        // 常有 15-25% 高的吸顶栏/固定工具条，它们不参与位移，会把整体 NCC 拉低到
        // 0.8x；这种情况下「位移唯一」比「分数绝对值」更能说明问题。
        if best.ncc < Self.minNCC {
            let distinct = refined.filter { abs($0.dy - best.dy) > 8 }
            let runnerUp = distinct.map(\.ncc).max() ?? 0
            // 两种可接受的「次优场景」：
            // ① 有可比候选，且明显低于最优（差距 ≥0.06）
            // ② 压根没有第二个候选（其余候选都没过 0.5 的入围线）——这本身就是
            //    「位移唯一」的证据，只要分数不太低（≥0.86）就接受。
            //    （纯色/半成品帧的孤峰通常在 0.6-0.8，仍会被挡掉。）
            let clearWinner = !distinct.isEmpty && best.ncc >= 0.80
                && runnerUp <= best.ncc - 0.06
            let uniqueStrong = distinct.isEmpty && best.ncc >= 0.86
            guard clearWinner || uniqueStrong else {
                lastNote = String(format: "best %.3f @dy=%d 低于阈值%.2f（次峰%.3f）",
                                  best.ncc, best.dy, Self.minNCC, runnerUp)
                return nil
            }
            lastNote = String(format: "ncc %.3f @dy=%d（次峰%.3f，峰值判定通过）",
                              best.ncc, best.dy, runnerUp)
            return (best.dx, best.dy)
        }
        lastNote = String(format: "ncc %.3f @dy=%d", best.ncc, best.dy)
        return (best.dx, best.dy)
    }
```

### captureTick必要消费者完整前后函数

改前（当前共享工作树只撤本包日志读取一行，337–473）：
```swift
    private func captureTick(force: Bool) {
        lock.lock()
        let stopped = isStopped
        let cancelled = isCancelled
        lock.unlock()
        if cancelled || !state.isActive { return }
        if stopped && !force { return }

        state = .capturing

        // 先看看有没有**新鲜**的帧流画面。静止画面时 SCK 不出帧，帧会变旧；
        // 此时用旧帧去对齐没有意义（位移必然算成 0），直接跳过本 tick 最省事。
        var frame: CGImage?
        var streamStale = false
        if #available(macOS 14.0, *),
           let fs = lock.withLock({ frameStream }) as? LongScreenshotFrameStream {
            if let img = fs.latestFrame(maxAge: Self.maxFrameAge) {
                frame = img
            } else if fs.connected {
                streamStale = true
            }
        }

        // 帧流停摆但用户确实在滚（有事件提示）→ 用同步抓屏兜底，别让画面凭空丢失
        if streamStale {
            lock.lock()
            let scrollHint = abs(pendingDelta) + abs(pendingDeltaX)
            lock.unlock()
            let now = CFAbsoluteTimeGetCurrent()
            if force || (scrollHint > 8 && now - lastSyncFallbackAt > 0.3) {
                frame = captureFrameSync()
                if frame != nil { lastSyncFallbackAt = now }
            }
        } else if frame == nil {
            frame = captureFrameSync()
        }

        guard !lock.withLock({ isCancelled }), state.isActive else { return }
        guard let frame else {
            if streamStale {
                // 不是失败：只是这一 tick 没有新画面（画面静止）
                Self.logOnce("staleFrame", "长截图：帧流暂无新帧（画面静止），本 tick 跳过")
                if !lock.withLock({ isStopped }) { state = .running }
                return
            }
            captureFailures += 1
            Log.warn("Capture", "长截图采帧失败（第 \(captureFailures) 次）——若连续 3 次将终止")
            if captureFailures >= 3 {
                lock.withLock { isStopped = true }
                stopSampling()
                // 2026-11-26 修复（二轮 medium）：失败收尾原来只停采样，帧流还开着——
                // SCStream 继续 30fps 采集、屏幕录制指示灯常亮直到进程退出。
                // 与 cancel()/finish() 对齐，这里也停一次。
                stopFrameStream()
                guard !lock.withLock({ isCancelled }) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.state.isActive else { return }
                    self.state = .failed
                    self.onFinish?(.failed, nil)
                }
            } else {
                state = .running
            }
            return
        }
        captureFailures = 0

        lock.lock()
        let delta = pendingDelta
        let deltaX = pendingDeltaX
        pendingDelta = 0
        pendingDeltaX = 0
        lock.unlock()

        state = .processing
        scrollSinceAppend += delta

        // 框选里混进静止后台时（后台窗口/侧边栏/桌面），整幅对齐会被静止部分带偏。
        // 先找出「正在滚动」的列区间并锁定，之后所有帧只截这块。
        updateMotionCrop(with: frame)
        let target = cropRange.flatMap { r -> CGImage? in
            // 同步兜底路径的画面宽度可能与帧流差 1-2px，越界就退回整幅（不裁）
            let x0 = max(0, min(r.lowerBound, frame.width - 1))
            let x1 = min(r.upperBound, frame.width)
            guard x1 - x0 >= 32 else { return nil }
            return frame.cropping(to: CGRect(x: x0, y: 0, width: x1 - x0, height: frame.height))
        } ?? frame
        let outcome = stitcher.append(frame: target, hintDY: delta, scrollSinceAppend: scrollSinceAppend)

        switch outcome {
        case .appended(let rows):
            lastContentAt = CFAbsoluteTimeGetCurrent()
            scrollSinceAppend = 0
            Log.info("Capture", "长截图追加 \(rows) 行：画布 \(stitcher.canvasWidth)×\(stitcher.canvasHeight)"
                     + "（本帧 \(target.width)×\(target.height)，位移 d(\(stitcher.lastOffset.dx),\(stitcher.lastOffset.dy))，"
                     + "滚动提示 δ=(\(Int(deltaX)),\(Int(delta)))，\(LongScreenshotStitcher.lastNote)）")
        case .unchanged(let reason):
            Log.debug("Capture", "长截图本帧未追加：\(reason)（δ=(\(Int(deltaX)),\(Int(delta)))）")
        case .failed(let reason):
            // 静止/纯色区域会连续失败，用 debug + 节流，避免刷满日志
            Self.logOnce("alignFail", "长截图本帧对齐失败：\(reason)")
        }

        // HUD 进度（主线程）
        let height = stitcher.canvasHeight
        let status: LongScreenshotCaptureStatus
        switch outcome {
        case .appended:
            status = .collecting
        case .unchanged:
            status = (CFAbsoluteTimeGetCurrent() - lastContentAt > Self.idleThreshold) ? .idle : .collecting
        case .failed(let why):
            // 向上滚动时确实会「对齐失败」（真位移超出搜索窗），这不是错误：
            // 用户回看内容很常见，不要弹「滚动过快」。其余失败才提示放慢。
            if delta < -8 {
                status = .collecting
            } else if abs(delta) > 40,
                      why.contains("对齐") || why.contains("横向") || why.contains("宽度") {
                status = .unstable     // 确实在快速滚动却没对上，才提示放慢
            } else {
                status = .collecting
            }
        }
        let finalStatus: LongScreenshotCaptureStatus = stitcher.didDropContent ? .lost : status
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state.isActive else { return }
            self.onProgress?(height, finalStatus)
        }

        // v176：只有真的追加了内容才更新预览卡（unchanged/failed 不必重画）
        if case .appended = outcome, let preview = stitcher.preview {
            let canvasSize = CGSize(width: stitcher.canvasWidth, height: stitcher.canvasHeight)
            enqueuePreview(preview, canvasSize: canvasSize)
        }

        if !lock.withLock({ isStopped }) { state = .running }
    }
```

改后（当前实际源文件337–473）：
```swift
    private func captureTick(force: Bool) {
        lock.lock()
        let stopped = isStopped
        let cancelled = isCancelled
        lock.unlock()
        if cancelled || !state.isActive { return }
        if stopped && !force { return }

        state = .capturing

        // 先看看有没有**新鲜**的帧流画面。静止画面时 SCK 不出帧，帧会变旧；
        // 此时用旧帧去对齐没有意义（位移必然算成 0），直接跳过本 tick 最省事。
        var frame: CGImage?
        var streamStale = false
        if #available(macOS 14.0, *),
           let fs = lock.withLock({ frameStream }) as? LongScreenshotFrameStream {
            if let img = fs.latestFrame(maxAge: Self.maxFrameAge) {
                frame = img
            } else if fs.connected {
                streamStale = true
            }
        }

        // 帧流停摆但用户确实在滚（有事件提示）→ 用同步抓屏兜底，别让画面凭空丢失
        if streamStale {
            lock.lock()
            let scrollHint = abs(pendingDelta) + abs(pendingDeltaX)
            lock.unlock()
            let now = CFAbsoluteTimeGetCurrent()
            if force || (scrollHint > 8 && now - lastSyncFallbackAt > 0.3) {
                frame = captureFrameSync()
                if frame != nil { lastSyncFallbackAt = now }
            }
        } else if frame == nil {
            frame = captureFrameSync()
        }

        guard !lock.withLock({ isCancelled }), state.isActive else { return }
        guard let frame else {
            if streamStale {
                // 不是失败：只是这一 tick 没有新画面（画面静止）
                Self.logOnce("staleFrame", "长截图：帧流暂无新帧（画面静止），本 tick 跳过")
                if !lock.withLock({ isStopped }) { state = .running }
                return
            }
            captureFailures += 1
            Log.warn("Capture", "长截图采帧失败（第 \(captureFailures) 次）——若连续 3 次将终止")
            if captureFailures >= 3 {
                lock.withLock { isStopped = true }
                stopSampling()
                // 2026-11-26 修复（二轮 medium）：失败收尾原来只停采样，帧流还开着——
                // SCStream 继续 30fps 采集、屏幕录制指示灯常亮直到进程退出。
                // 与 cancel()/finish() 对齐，这里也停一次。
                stopFrameStream()
                guard !lock.withLock({ isCancelled }) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.state.isActive else { return }
                    self.state = .failed
                    self.onFinish?(.failed, nil)
                }
            } else {
                state = .running
            }
            return
        }
        captureFailures = 0

        lock.lock()
        let delta = pendingDelta
        let deltaX = pendingDeltaX
        pendingDelta = 0
        pendingDeltaX = 0
        lock.unlock()

        state = .processing
        scrollSinceAppend += delta

        // 框选里混进静止后台时（后台窗口/侧边栏/桌面），整幅对齐会被静止部分带偏。
        // 先找出「正在滚动」的列区间并锁定，之后所有帧只截这块。
        updateMotionCrop(with: frame)
        let target = cropRange.flatMap { r -> CGImage? in
            // 同步兜底路径的画面宽度可能与帧流差 1-2px，越界就退回整幅（不裁）
            let x0 = max(0, min(r.lowerBound, frame.width - 1))
            let x1 = min(r.upperBound, frame.width)
            guard x1 - x0 >= 32 else { return nil }
            return frame.cropping(to: CGRect(x: x0, y: 0, width: x1 - x0, height: frame.height))
        } ?? frame
        let outcome = stitcher.append(frame: target, hintDY: delta, scrollSinceAppend: scrollSinceAppend)

        switch outcome {
        case .appended(let rows):
            lastContentAt = CFAbsoluteTimeGetCurrent()
            scrollSinceAppend = 0
            Log.info("Capture", "长截图追加 \(rows) 行：画布 \(stitcher.canvasWidth)×\(stitcher.canvasHeight)"
                     + "（本帧 \(target.width)×\(target.height)，位移 d(\(stitcher.lastOffset.dx),\(stitcher.lastOffset.dy))，"
                     + "滚动提示 δ=(\(Int(deltaX)),\(Int(delta)))，\(stitcher.lastNote)）")
        case .unchanged(let reason):
            Log.debug("Capture", "长截图本帧未追加：\(reason)（δ=(\(Int(deltaX)),\(Int(delta)))）")
        case .failed(let reason):
            // 静止/纯色区域会连续失败，用 debug + 节流，避免刷满日志
            Self.logOnce("alignFail", "长截图本帧对齐失败：\(reason)")
        }

        // HUD 进度（主线程）
        let height = stitcher.canvasHeight
        let status: LongScreenshotCaptureStatus
        switch outcome {
        case .appended:
            status = .collecting
        case .unchanged:
            status = (CFAbsoluteTimeGetCurrent() - lastContentAt > Self.idleThreshold) ? .idle : .collecting
        case .failed(let why):
            // 向上滚动时确实会「对齐失败」（真位移超出搜索窗），这不是错误：
            // 用户回看内容很常见，不要弹「滚动过快」。其余失败才提示放慢。
            if delta < -8 {
                status = .collecting
            } else if abs(delta) > 40,
                      why.contains("对齐") || why.contains("横向") || why.contains("宽度") {
                status = .unstable     // 确实在快速滚动却没对上，才提示放慢
            } else {
                status = .collecting
            }
        }
        let finalStatus: LongScreenshotCaptureStatus = stitcher.didDropContent ? .lost : status
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state.isActive else { return }
            self.onProgress?(height, finalStatus)
        }

        // v176：只有真的追加了内容才更新预览卡（unchanged/failed 不必重画）
        if case .appended = outcome, let preview = stitcher.preview {
            let canvasSize = CGSize(width: stitcher.canvasWidth, height: stitcher.canvasHeight)
            enqueuePreview(preview, canvasSize: canvasSize)
        }

        if !lock.withLock({ isStopped }) { state = .running }
    }
```

### 生命周期必要完整消费者

Session.start、startSampling、stopSampling、cancel、finish及stopFrameStream（179–301）：
```swift
    func start() {
        guard state == .idle else { return }
        state = .running
        var streamStarted = false
        if #available(macOS 14.0, *), !frameStreamStarted {
            frameStreamStarted = true
            let fs = LongScreenshotFrameStream()
            let shouldStart = lock.withLock {
                frameStream = fs
                return !isStopped && !isCancelled
            }
            if shouldStart { fs.start(displayID: displayID, selectionRectCG: captureRectCG) }
            streamStarted = true
        }
        // 首帧作为画布底图。等帧流连上再采（≤1200ms）——同步路径的首帧尺寸
        // 可能与流不一致，混用会让后续对齐算出 dx=1，整幅图横向错 1px。
        queue.async { [weak self] in
            guard let self else { return }
            if streamStarted, #available(macOS 14.0, *) {
                // 等到第一张**帧流**画面再开始。不能拿同步抓屏当首帧：
                // 两条管线的裁切取整差 1-2px，混用会让之后每一帧都差那 1-2px，
                // 实测表现为「开头几帧永远对不上」。
                var waited = 0
                while waited < 1200 {
                    let stream = self.lock.withLock { self.frameStream }
                    if let fs = stream as? LongScreenshotFrameStream,
                       fs.latestFrame(maxAge: 0.2) != nil { break }
                    if stream == nil { break }        // 已收尾/取消
                    usleep(50_000)
                    waited += 50
                }
            }
            self.captureTick(force: true)
            self.startSampling(frameHeight: self.stitcher.canvasHeight)
        }
    }

    /// 启动定时采样（在 session 串行队列上）
    private func startSampling(frameHeight: Int) {
        lock.lock()
        guard sampleTimer == nil, !isStopped else { lock.unlock(); return }
        let interval = Self.samplingInterval(frameHeight: frameHeight)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval,
                       repeating: interval,
                       leeway: .milliseconds(15))
        timer.setEventHandler { [weak self] in
            self?.captureTick(force: false)
        }
        timer.resume()
        sampleTimer = timer
        lock.unlock()
        Log.info("Capture", "长截图采样已启动：每 \(Int(interval * 1000))ms 取一帧"
                 + "（帧高 \(frameHeight)px，自适应）")
    }

    private func stopSampling() {
        let timer = lock.withLock {
            let timer = sampleTimer
            sampleTimer = nil
            return timer
        }
        if let timer {
            timer.setEventHandler {}
            timer.cancel()
        }
    }

    /// Esc 取消
    func cancel() {
        guard state.isActive else { return }
        lock.withLock {
            isStopped = true
            isCancelled = true
        }
        stopSampling()
        stopFrameStream()
        state = .cancelled
        DispatchQueue.main.async { [weak self] in self?.onFinish?(.cancelled, nil) }
    }

    /// 正常收尾：**先补采一帧**（用户可能刚滚完就点完成），再出图
    func finish() {
        guard state.isActive else { return }
        let shouldFinish = lock.withLock {
            guard !isStopped else { return false }
            isStopped = true
            return true
        }
        guard shouldFinish else { return }
        stopSampling()
        queue.async { [weak self] in
            guard let self else { return }
            if self.stitcher.canvasHeight > 0 {
                self.captureTick(force: true)
                guard self.captureFailures < 3 else { return }
            }
            self.stopFrameStream()
            // 补采可能与 Esc 并行；取消后不再复制整张长图。
            guard !self.lock.withLock({ self.isCancelled }) else { return }
            let image = self.stitcher.canvas
            let summary = "长截图收尾：画布 \(self.stitcher.canvasWidth)×\(self.stitcher.canvasHeight)，追加 \(self.stitcher.appendedRows) 行"
                + (self.stitcher.didDropContent ? "，⚠️ 有一段因滚动过快未能对齐" : "")
            DispatchQueue.main.async {
                // 成图期间也可取消；终态和结果一并在主线程发布。
                guard self.state.isActive else { return }
                self.state = .finished
                Log.info("Capture", summary)
                self.onFinish?(.finished, image)
            }
        }
    }

    private func stopFrameStream() {
        let stream = lock.withLock {
            let stream = frameStream
            frameStream = nil
            return stream
        }
        if #available(macOS 14.0, *), let fs = stream as? LongScreenshotFrameStream {
            fs.stop()
        }
    }
```

Coordinator.startSession222–265：
```swift
    private func startSession(appKit: CGRect, displayID: CGDirectDisplayID) {
        guard session == nil else { return }
        // AppKit 全局（左下原点）→ CG 全局（主屏左上原点）
        let primaryHeight = NSScreen.screens.first?.frame.height ?? appKit.height
        let cg = CGRect(x: appKit.minX, y: primaryHeight - appKit.maxY,
                        width: appKit.width, height: appKit.height)

        let session = LongScreenshotSession(selectionRectAppKit: appKit,
                                            selectionRectCG: cg,
                                            displayID: displayID,
                                            windowID: 0)
        session.onFinish = { [weak self, weak session] state, image in
            self?.handleSessionFinished(state: state, image: image,
                                        dropped: state == .finished && (session?.droppedContent ?? false))
        }
        // v150：进度 = 画布真实高度 + 是否「没有新内容」（HUD 据此换状态文案）
        session.onProgress = { [weak self] height, status in
            self?.hud?.update(height: height, status: status)
        }
        // v176（用户：「长截图需要预览，像原版一样」）：每追加一段就刷新预览卡
        let preview = LongScreenshotLivePreviewPanel()
        livePreview = preview
        session.onPreview = { [weak preview] image, canvasSize in
            preview?.update(image: image, canvasSize: canvasSize, near: appKit)
        }
        self.session = session
        stream.start(session: session)
        session.start()

        let border = LongScreenshotSelectionBorderWindow(rect: appKit)
        border.orderFrontRegardless()
        borderWindow = border

        let hud = LongScreenshotHUDController()
        hud.onFinish = { [weak session] in session?.finish() }
        hud.onCancel = { [weak session] in session?.cancel() }
        // HUD 避开选区（滚轮向上框选时 HUD 会翻到鼠标上方 → 压进选区 → 每帧截入 HUD）
        hud.show(near: NSEvent.mouseLocation, avoiding: appKit)
        self.hud = hud

        // 不再弹全屏 Toast：它就落在选区中央（用户实测被截进图里），而且 HUD 已经
        // 写着「滚动目标窗口即可，结束后点完成」，同一条信息说两遍只会挡内容。
        Log.info("Capture", "长截图会话已启动（选区 \(Int(appKit.width))×\(Int(appKit.height))）：自适应定时采样（约 \(Int(LongScreenshotSession.samplingInterval(frameHeight: Int(appKit.height)) * 1000))ms），无需光标留在框内；点 HUD「完成」或按 Esc")
    }
```

Coordinator.handleSessionFinished282–320：
```swift
    private func handleSessionFinished(state: LongScreenshotState, image: CGImage?, dropped: Bool = false) {
        stream.stop()
        session = nil
        // v74：收尾时关闭采集期 HUD 与选区边框
        hud?.close()
        hud = nil
        livePreview?.orderOut(nil)
        livePreview?.close()
        livePreview = nil
        borderWindow?.orderOut(nil)
        borderWindow = nil
        switch state {
        case .finished:
            guard let image = image else {
                Log.warn("Capture", "长截图收尾：无有效画布")
                Toast.show("长截图失败：没有采到画面（请确认已滚动目标窗口）", icon: "exclamationmark.triangle")
                return
            }
            // v137（用户反馈「点击完成没有正确复制到剪贴板」）：收尾即复制——
            // 与普通截图"完成即可粘贴"的心智一致；编辑器里仍可再复制/保存
            let copied = ScreenshotManager.shared.copyToPasteboard(image)
            LongScreenshotPreviewController.shared.show(image: image)
            if copied {
                if dropped {
                    Toast.show("长截图完成（有一段因滚动过快跳过），已复制到剪贴板", icon: "checkmark.circle.fill")
                } else {
                    Toast.show("长截图完成，已复制到剪贴板", icon: "checkmark.circle.fill")
                }
            }
            Log.info("Capture", "长截图完成：\(image.width)×\(image.height)，\(copied ? "已复制到剪贴板" : "复制失败")\(dropped ? "（有跳过段）" : "")")
        case .cancelled:
            Log.info("Capture", "长截图已取消")
        case .failed:
            Log.error("Capture", "长截图采捕连续失败，会话终止")
            Toast.show("长截图失败：采帧连续失败（多为屏幕录制权限问题）", icon: "exclamationmark.triangle")
        default:
            break
        }
    }
```

### 实机TODO及稳定交付

当前源码因果和单包差异闭合，建议FIXED。原授权实机事项保留：旧会话取消时对齐仍在途，立即开始下一会话，分别记录两会话对应摘要/日志与失败原因；核成功追加、anchor回退、快速滚动/低纹理、向上回看及最终长图内容仍遵循原行为。需要记录运行文件版、会话标识/发生时刻和各原队列完成次序；源码线程事实不写作实测值。

本包不新增2GB事件归因。业务源码及本稳定节读回后停写，Plato统一资料、编译和Git。当前正式send_input未提供，由主协调转原路径给Plato（01a23eb2-02b4-7311-89c0-926cf108251c），投递/接收状态以其实际回执为准。

## LONGSHOT-RAWFRAME-RELEASE：运动区锁定后解除无消费者的原帧持有

状态FIXED；业务源码已完整读回并停写。单文件实际差异+1/-1，仅修改LongScreenshotSession.updateMotionCrop的既有defer赋值。原lastNote实例隔离、运动检测/对齐、帧流、采样与终态逻辑沿原实现。

### 实际文件版、原键与范围

源码：`/Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift`。本轮修改前文件最后提交为`8f135f4845401d0b2e42e6604b240e9f09650aaf`，定向Git状态为空；原文件26255字节、mtime_ns=1796409244790000000。修改后为26280字节、mtime_ns=1796438222070000000，工作区标识`8f135f4845401d0b2e42e6604b240e9f09650aaf+WORKTREE:LONGSHOT-RAWFRAME-RELEASE`；后缀仅说明本包未提交改动。

以下完整原字段来自本轮现有FrsetNext-函数清单.csv，保留原reviewed_revision；两个受影响原键建议FIXED，历史REVIEWED_OK及70030300/c798d663证据继续保留。

```json
[
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotSession.swift",
    "owner": "LongScreenshotSession",
    "kind": "var",
    "name": "lastRawFrame",
    "signature": "private var lastRawFrame: CGImage?",
    "has_body": "0",
    "property_kind": "stored",
    "line": "92",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "c798d663b50ff996aada21777a98ecf902f5454f",
    "suggested_status": "FIXED",
    "actual_read_revision": "8f135f4845401d0b2e42e6604b240e9f09650aaf",
    "worktree": "LONGSHOT-RAWFRAME-RELEASE"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotSession.swift",
    "owner": "LongScreenshotSession",
    "kind": "func",
    "name": "updateMotionCrop",
    "signature": "private func updateMotionCrop(with frame: CGImage)",
    "has_body": "1",
    "property_kind": "",
    "line": "498",
    "lines": "16",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300",
    "suggested_status": "FIXED",
    "actual_read_revision": "8f135f4845401d0b2e42e6604b240e9f09650aaf",
    "worktree": "LONGSHOT-RAWFRAME-RELEASE"
  }
]
```

直接消费者原键仍为Capture / Features/Capture/LongScreenshot/LongScreenshotSession.swift / LongScreenshotSession / func / captureTick / private func captureTick(force: Bool)，337–473，has_body=1；原reviewed_revision=c798d663b50ff996aada21777a98ecf902f5454f+WORKTREE:lastNote-consumer，原FIXED继续。输入生产者为同文件/同owner/func/captureFrameSync/private func captureFrameSync() -> CGImage?，520–561，has_body=1，原REVIEWED_OK/70030300。控制字段为同文件/同owner/var/cropRange/private var cropRange: Range<Int>?，88行，stored/has_body=0，原REVIEWED_OK/c798d663b50ff996aada21777a98ecf902f5454f。以上消费者与控制字段没有本包源码改动。

### 确定因果与最小语义

本文件lastRawFrame的唯一读取是updateMotionCrop中500行的prev绑定，前置条件为cropRange == nil；其唯一赋值为499行defer。cropRange的唯一赋值为507行：连续两次运动列相近且stitcher.recrop成功才设置，Session不复用且未有清回nil的调用。旧defer在锁定后仍每帧强持输入图；该图已无后续运动比较消费者。

captureTick416行调用此函数，随后417–424仍以当前局部frame按已锁定列区间裁图并交stitcher.append。同步回退captureFrameSync520–561先取整屏CGImage，再560行cropping返回选区子图；SDK裁剪保留原图的原文和位置复用本MD7511起的已读证据。由此旧lastRawFrame可在锁定后持续持有该整屏provider链，直至覆盖或Session退场。当前改动解除这一已无消费者的根；当前tick局部frame/target、帧流latest和其它实际消费者各按原结束点解除自己的持有。

改后defer在cropRange仍为nil时照常保存frame；锁定成功的同次调用及之后的调用保存nil。两次连续检测、pendingCrop更新、recrop成功条件、列区间、灰度/NCC、像素与颜色处理均沿原函数。运动区未锁定时，前一帧继续为下一次比较所必需，原生命周期保留。

### 修改前完整函数

```swift
    private func updateMotionCrop(with frame: CGImage) {
        defer { lastRawFrame = frame }
        guard cropRange == nil, let prev = lastRawFrame, prev.width == frame.width else { return }
        guard let r = LongScreenshotMotionCrop.movingColumns(previous: prev, current: frame) else {
            pendingCrop = nil
            return
        }
        if let p = pendingCrop, LongScreenshotMotionCrop.similar(p, r),
           stitcher.recrop(xRange: r) {
            cropRange = r
            Log.info("Capture", "长截图：检测到静止背景，只保留滚动区 x=\(r.lowerBound)..<\(r.upperBound)"
                     + "（宽 \(r.count)px，原宽 \(frame.width)px）")
        } else {
            pendingCrop = r
        }
    }
```

### 修改后完整函数

```swift
    private func updateMotionCrop(with frame: CGImage) {
        defer { lastRawFrame = cropRange == nil ? frame : nil }
        guard cropRange == nil, let prev = lastRawFrame, prev.width == frame.width else { return }
        guard let r = LongScreenshotMotionCrop.movingColumns(previous: prev, current: frame) else {
            pendingCrop = nil
            return
        }
        if let p = pendingCrop, LongScreenshotMotionCrop.similar(p, r),
           stitcher.recrop(xRange: r) {
            cropRange = r
            Log.info("Capture", "长截图：检测到静止背景，只保留滚动区 x=\(r.lowerBound)..<\(r.upperBound)"
                     + "（宽 \(r.count)px，原宽 \(frame.width)px）")
        } else {
            pendingCrop = r
        }
    }
```

### 实际完整差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift b/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift
index 9ab89299..9c72ee16 100644
--- a/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/LongScreenshot/LongScreenshotSession.swift
@@ -496,7 +496,7 @@ final class LongScreenshotSession {
     // MARK: 运动区检测（静止后台 → 只截滚动区）
 
     private func updateMotionCrop(with frame: CGImage) {
-        defer { lastRawFrame = frame }
+        defer { lastRawFrame = cropRange == nil ? frame : nil }
         guard cropRange == nil, let prev = lastRawFrame, prev.width == frame.width else { return }
         guard let r = LongScreenshotMotionCrop.movingColumns(previous: prev, current: frame) else {
             pendingCrop = nil
```

### 完整调用链、队列与读回

- LongScreenshotSession.start179–214将首帧工作提交原com.frset.long-screenshot串行队列；startSampling217–233沿同队列调用captureTick。finish261–290也在同队列执行补采。updateMotionCrop和lastRawFrame原有访问继续留在该串行队列，cancel没有新增跨队列写图槽。
- 本轮完整读取updateMotionCrop498–513、captureTick337–473、captureFrameSync520–561，以及start/cancel/finish/stopFrameStream必要生命周期。改后一次完整回读上述三个直接故障/消费者函数；captureTick完整体复用本MD8604起最后一份修改后体（lastNote消费者已合8f135f48），其运动列调用、裁图、append、进度与预览逻辑保持。
- LongScreenshotMotionCrop.movingColumns(previous:current:)26–119、similar122–127，以及LongScreenshotStitcher.recrop(xRange:)406–447实际完整体已读：前者返回值区间，后者生成裁后RGBA/gray并清旧anchorFrame/cachedImage，不把原CGImage存入stitcher；本包不改这两文件。
- Session终态与Coordinator解除所有权复用本MD8888起及Session34原完整消费者；未锁定时保留lastRawFrame至最后在途Session退出的既有行为继续。FrameStream.stop119–129锁内清stream/latest，didOutputSampleBuffer152–173拒绝停止后的重新发布，异步stopCapture返回前系统任务可继续持有其对象。

### 本轮图像/provider边界增量

仅对原包未知出口和SIGBUS受影响入口补边，不另计原stored审阅数量。以下当前源文件读取时Capture目录无其它源码差异。

| 当前实际文件读取版 | 函数/原证据对应 | 真实引用与出口 |
| --- | --- | --- |
| ScreenshotManager.swift / 000125b99d3809435d674e6d74e0c6b7831d0d34；ImageProcessor.swift / cc463efb53513bd522486d161a2791285464855d | commitRegion670–694、commitWindow917–956、commitWindows965–1027、finishRegion697–751；原小图/SIGBUS包复用 | 单窗冻结图裁剪回退同样交finishRegion；多窗先局部合成后交同一入口。后台编码后710行从PNG Data成图，动作条/钉图/自动QR均接新PNG源CGImage。原cropped由编码任务持到任务实际结束，取消经task.cancel及代次拒绝发布，未登记输出按原路径删除。 |
| NativeRegionCapture.swift、ScreenSnapshot.swift / 46b1d793dd7a4ab80bbf054ca689f777803425d1 | Native.run原完整体，170–176；ScreenSnapshot.captureWindowForScreenshotSync691–709 | BMP按URL建ImageIO source并要求立即解码；取消/超时先终止采集进程，再沿原完成通知删文件。窗口回退裁剪只作本次局部结果，随后走上述PNG交接。原Native/SIGBUS源码和二进制证据不重做。 |
| CaptureActionChain.swift / c8d1b6529defe59c62d69c120e724d2db84cb6c2 | present311–348、dismiss368–381、finishDismissal383–395、execute429–434；原32键包 | model.preview/currentImage分别持同图的NSImage包装和CGImage；清图在finishDismissal。已点击动作的dismiss completion捕获当前image/url，持续至调用perform返回；这是动作已接受后的独立局部持有。替换会话prepareCaptureSession沿finishDismissal同步清旧槽。 |
| PinWindow.swift / 0f00f957bfc80946ee0516fb2d7412295f0f78fa | PinnedScreenshotManager.show1610–1623、closeAll1628–1632、repinLast1646–1649、windowDidClose1675–1679；原Pin124包 | windows持窗口内容image，关窗移除对应窗口；隐藏继续持有。lastImage独立保留最近一张用于repinLast，下一次show覆盖，关闭所有窗口不清这一正式功能根。 |
| ScreenshotOCRWindow.swift / b178a35fd4067701f408282565fd2a8d66da2ec4；OCRService.swift / 0f00f957bfc80946ee0516fb2d7412295f0f78fa | show659–699、reRecognize780–814、windowWillClose818–827；DirectImageStore.image20–26、recognizeObservations103–123 | 换图沿原同PNG增量条件，关闭取消识别/翻译并清控制器window/sourceImage/imageData；结果窗imageView随窗口内容退出。thorough任务持本轮图至同步Vision实际返回，取消与代次拒绝旧发布。独立全局根NSCache的NSData键/Box.image沿原countLimit12及系统驱逐，关窗不清该缓存；同PNG可由finishRegion及缓存分别解码，未按对象或引用数换算物理副本。 |
| QRCodeRecognizer.swift / c8d1b6529defe59c62d69c120e724d2db84cb6c2 | recognize15–35、run38–63；ScreenshotManager.autoDetectQR1497–1511 | detached任务强持image/request及自动完成闭包中的encodedPNG；替换/公共取消把取消传VNRequest.cancel并拒绝旧MainActor发布。正在初始化或执行的系统调用实际返回前仍持输入；手动已进入结果模态框后沿已接受交互完成，未把取消请求写成即时释放。 |
| LongScreenshotFrameStream.swift / d2730596f4c9461feef9365a3cd029534c0d16e8；LongScreenshotStitcher.swift / 8f135f4845401d0b2e42e6604b240e9f09650aaf | stop119–129、输出152–173、Session.enqueuePreview475–494；stitcher.canvas147–164/preview169–184 | 流最新图覆盖或stop清，已完成转换在stopped后不回存；pendingPreview单槽覆盖，终态清槽。画布RGBA/gray及最终CGImage分别有真实用途；最终图交下游后与Session画布各自退出。原lastNote实例修复保持。 |
| LongScreenshotPreviewWindow.swift / 046e90f6f6d6f216112bc4c0db2109d465d4c5f4；LongScreenshotMotionCrop.swift / 0f00f957bfc80946ee0516fb2d7412295f0f78fa | PreviewController.show284–337/windowWillClose378–380；原Preview20及运动列包 | 文档持最终图；换图先关闭旧窗，willClose按身份清控制器window。已点击保存/复制的串行编码块强持其点击时图，关窗后仍完成已接受动作，main回调结束后解除该局部引用。 |

### 尚缺字段、实机去向与停写

本次确定消除的是锁定后lastRawFrame这一无消费者持有根，未把该根指定为旧约2GB事件原因。像素驻留仍缺同一请求的CGImage/provider对象身份、来源通道/行跨度、存活字节、NSCache驱逐时间、Vision和SCStream取消至实际返回的时刻。FrameStream.latest、活动窗口、lastImage和OCR缓存均可能继续持有相关图，各按上表原功能保留。

实机TODO沿原长截图窗口项：流成功与同步回退两通道，核连续两次运动检测锁定、锁定后裁切/对齐/最终图、取消与马上重开；记录运行文件版、锁定时刻及对应图像实际驻留变化。主协调交Plato统一必要编译与资料/Git，当前包仅源码FIXED。

本节完整回读后，LongScreenshotSession.swift和本稳定节停写。其它Capture源码无本包改动；旧现场及新Jetsam/GeometryReader业务归属由Plato继续。正式投递只按当前工具实际能力，不把路径交接写作接收回执。

## OCR-CANCEL-BEFORE-DECODE：取消的重新识别先于缓存解码退出

状态FIXED；独立源码包+1/-0，业务写入仅Features/Capture/OCR/OCRService.swift，完整读回后停写。LongScreenshotSession原稳定节保持停写。

### 完整原键与实际读取版

```json
{
  "module": "Capture",
  "file": "Features/Capture/OCR/OCRService.swift",
  "owner": "OCRService",
  "kind": "func",
  "name": "recognizeObservations",
  "signature": "public func recognizeObservations(imageData: Data, quality: OCRQuality) async throws -> [OCRTextObservation]",
  "has_body": "1",
  "property_kind": "",
  "line": "86",
  "lines": "8",
  "feature_id": "CAPTURE",
  "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
  "review_status": "REVIEWED_OK",
  "reviewed_revision": "70030300",
  "suggested_status": "FIXED",
  "actual_read_revision": "0f00f957bfc80946ee0516fb2d7412295f0f78fa",
  "worktree": "OCR-CANCEL-BEFORE-DECODE"
}
```

实际源码文件`/Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift`，本轮修改前定向状态为空；文件最后提交`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，原函数86–93行。当前阅读版记为`0f00f957bfc80946ee0516fb2d7412295f0f78fa+WORKTREE:OCR-CANCEL-BEFORE-DECODE`；函数现86–94行，仅新增第88行项目已有Task.checkCancellation()。原历史REVIEWED_OK/70030300记录保留。

必要窗口消费者实际文件版`b178a35fd4067701f408282565fd2a8d66da2ec4`；ScreenshotManager文件版`000125b99d3809435d674e6d74e0c6b7831d0d34`。本轮未改消费者。

### 真实取消、持图与发布因果

结果窗redoWrapped调用Controller.reRecognize；其MainActor任务捕获本次imageData和generation，只在await识别后判断Task取消/窗口身份。关窗windowWillClose或换图show调用invalidateRecognition，取消任务、清句柄并递增代次；尚未开始的任务仍可运行到OCRService的Data入口。旧入口在响应取消之前先调用ScreenshotOCRDirectImageStore.image(for:)，缓存未命中会ImageIO解码并将Box(image)以NSData键存进进程期NSCache。后续CGImage入口thorough虽把取消转detached并在返回时抛取消，仍已经新增了不属于任何有效识别的缓存持有。窗口清sourceImage/imageData与发布代次无法解除这一独立根。

缓存未命中的实际上游：ScreenshotManager.autoDetectQR1497–1511只以已有CGImage执行条码识别，命中后show(sourceImage:imageData:text:"",qrPayloads:selectQR:true)，这条入口不经过OCRService的Data缓存。结果窗仍安装重新识别按钮和onReRecognize回调，因此首次从二维码结果窗发起文字识别可在该缓存尚无本图时到达上述路径。原文消费者沿本次实际窄读确认，没有借缓存驱逐假设构造入口。

本包在Data识别入口、任何缓存访问或解码之前复用Task.checkCancellation，已取消任务直接抛CancellationError；原reRecognize的catch按Task取消和窗口/代次条件静默退出。正常请求、缓存命中、fast/thorough、文本组装、图片像素与颜色和窗口流程保持。若取消发生在同步解码已开始之后，解码按既有同步路径完成；本包没有添加取消中断层、缓存删除或新策略。

### 修改前完整函数

```swift
    public func recognizeObservations(imageData: Data,
                                     quality: OCRQuality) async throws -> [OCRTextObservation] {
        // 经图片缓存解码，重复识别同一张图时省一次解码
        guard let image = ScreenshotOCRDirectImageStore.shared.image(for: imageData) else {
            throw CaptureError.invalidImage
        }
        return try await recognizeObservations(image: image, quality: quality)
    }
```

### 修改后完整函数

```swift
    public func recognizeObservations(imageData: Data,
                                     quality: OCRQuality) async throws -> [OCRTextObservation] {
        try Task.checkCancellation()
        // 经图片缓存解码，重复识别同一张图时省一次解码
        guard let image = ScreenshotOCRDirectImageStore.shared.image(for: imageData) else {
            throw CaptureError.invalidImage
        }
        return try await recognizeObservations(image: image, quality: quality)
    }
```

### 实际完整差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift b/apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift
index 91d31402..3af7153d 100644
--- a/apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift
@@ -85,6 +85,7 @@ public final class OCRService: OCRServiceProtocol {
     /// 定位用途必须用本机 Vision（AI 通道不给坐标），故此方法不随引擎切换。
     public func recognizeObservations(imageData: Data,
                                      quality: OCRQuality) async throws -> [OCRTextObservation] {
+        try Task.checkCancellation()
         // 经图片缓存解码，重复识别同一张图时省一次解码
         guard let image = ScreenshotOCRDirectImageStore.shared.image(for: imageData) else {
             throw CaptureError.invalidImage
```

### 直接消费者完整读回

完整消费者：`apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift` 20–26

```swift
    public func image(for data: Data) -> CGImage? {
        let key = data as NSData
        if let box = cache.object(forKey: key) { return box.image }
        guard let image = ImageProcessor.cgImage(from: data) else { return nil }
        cache.setObject(Box(image), forKey: key)
        return image
    }
```

完整消费者：`apps/FrsetNext/Sources/Features/Capture/OCR/OCRService.swift` 79–82

```swift
    public func recognizeText(imageData: Data, quality: OCRQuality) async throws -> String {
        let observations = try await recognizeObservations(imageData: imageData, quality: quality)
        return Self.assemble(Self.readingOrder(observations))
    }
```

完整消费者：`apps/FrsetNext/Sources/Features/Capture/OCR/ScreenshotOCRWindow.swift` 780–814

```swift
    private func reRecognize() {
        guard !isRecognizing, let data = imageData, let win = window else { return }
        isRecognizing = true
        let generation = recognitionGeneration
        recognitionTask = Task { @MainActor [weak win] in
            defer {
                if self.recognitionGeneration == generation {
                    self.isRecognizing = false
                    self.recognitionTask = nil
                }
            }
            do {
                let text = try await OCRService.shared.recognizeText(imageData: data, quality: .thorough)
                guard let win, !Task.isCancelled, self.recognitionGeneration == generation,
                      self.window === win else { return }
                // spec 13 §4：未读取到文字场景（0x10000d45c，重新识别为空）
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    Toast.show("未读取到文字", icon: "exclamationmark.circle.fill")
                    HapticService.shared.perform(.operationFailed)
                    return
                }
                win.setResultText(text)
                self.invalidateTranslation()
                CaptureEventBus.onTextRecognized?(text)
                HapticService.shared.perform(.ocr)
            } catch {
                guard let win, !Task.isCancelled, !error.isLLMCancellation,
                      self.recognitionGeneration == generation,
                      self.window === win else { return }
                Toast.show("文字识别失败", icon: "exclamationmark.circle.fill")   // spec 13 §4：OCR 失败场景
                HapticService.shared.perform(.operationFailed)
                Log.error("Capture", "重新识别失败: \(error.localizedDescription)")
            }
        }
    }
```

完整消费者：`apps/FrsetNext/Sources/Features/Capture/OCR/ScreenshotOCRWindow.swift` 651–656

```swift
    private func invalidateRecognition() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionGeneration += 1
        isRecognizing = false
    }
```

完整消费者：`apps/FrsetNext/Sources/Features/Capture/OCR/ScreenshotOCRWindow.swift` 818–827

```swift
    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? ScreenshotOCRResultWindow) === window {
            invalidateRecognition()
            invalidateTranslation()
            window = nil
            sourceImage = nil
            imageData = nil
            // selectionObserver 由窗口自己 deinit 注销（见 ScreenshotOCRResultWindow.deinit）
        }
    }
```

CGImage入口完整读回沿原函数，仅因前面新增一行移至102–124：

```swift
    public func recognizeObservations(image: CGImage,
                                      quality: OCRQuality = .fast) async throws -> [OCRTextObservation] {
        switch quality {
        case .fast:
            return try Self.singlePass(image: image)
        case .thorough:
            // 整段多遍识别丢到后台线程（多遍合计几百毫秒，不能占主线程）
            // 2026-11-26 修复：Task.detached 不继承调用方取消——用户关掉结果窗 / 取消翻译后，
            // 仍会把多遍 Vision（含 PP-OCR 子进程、往 /tmp 写整幅 RGBA）跑完。
            // 这里用 withTaskCancellationHandler 把外层取消转给内层任务，
            // 且在结果返回后再查一次取消，确保取消后不把结果交回去。
            let task = Task.detached(priority: .userInitiated) {
                Self.multiPassSync(image: image)
            }
            return try await withTaskCancellationHandler {
                let result = await task.value
                try Task.checkCancellation()
                return result
            } onCancel: {
                task.cancel()
            }
        }
    }
```

进一步执行体复用原已读OCRService全文：multiPassSync现271起先构造variants、runPass锚识别，各段之间消费Task取消；runPass现482起首先Task.checkCancellation。现有thorough取消处理不会回退清理已放入NSCache的图，本包因此把既有取消判断放到新增持图之前。

### 三个长期消费者与关闭边界的增量结论

- 动作条CaptureActionToolbarPanel.execute429–434在点击时捕获image/url，dismiss368–381完成动画后finishDismissal383–395清currentImage/currentURL/model.preview，再执行已接受动作。替换会话同步finishDismissal且递增presentToken；旧动画不能清掉新一轮槽。这个已接受动作的局部图像随动作实际执行完解除，不把隐藏面板当成任务完成。
- PinWindow现行0f00f957：manager.windowDidClose1675–1679移除windows及对应通知；activeWindow是weak。view.onClose、toolbar、menu和动画完成闭包均弱捕获内容/窗口；chromeHideTimer与hudHideTimer也弱捕获view。未旋转/翻转只交同CGImage，真正变换时才生成输出。annotateClicked1442–1455/copyClicked1457–1473固定点击时image与变换值，后台操作不持view；关闭钉图后已接受标注/复制仍完成。lastImage为再次钉图保留，不能当作关窗遗漏。
- OCR结果窗show同PNG增量允许autoQR/文字分别到达；窗口控制器关窗时取消自己的重新识别/翻译、清持图和窗口。selectionObserver弱捕获窗口并在deinit注销；文字流式Timer弱捕获滚动视图，窗口退出后下一tick自行invalidate，未形成持图强环。ScreenshotManager.captureGeneration及recognitionTask/qrRecognitionTask属于截图任务，替换截图/cancelCapture取消；关闭结果窗只取消窗口自己的任务。该范围如需“关闭结果窗同时取消另一路尚未完成的自动QR/首次OCR”需要明确其属于哪次截图，当前未以无身份的全局取消覆盖另一有效操作。

三个消费者路径截至当前源码没有另一项已定案释放缺陷；原PNG独立成图、手动二维码取消和结果窗流式修复直接复用。缓存驱逐时刻、Vision实际返回时刻、关闭后最终图像/provider驻留、同PNG不同CGImage底层页共享继续原实机TODO。本包没有把源级路径关联为约2GB现场原因；旧SIGBUS/安装反汇编及B诊断记录沿原结果。

### 稳定交接

源码状态FIXED，统一编译/实机字段由Plato按原安排处理。OCRService.swift和本节完整读回后停写；共享CSV/台账/docs/Git仅整合者写。当前若无正式send_input，交主协调转原MD稳定行段，不记录虚拟接收回执。

## 2026-12-05 新diag与10:22后应用日志增量

### 新diag字段及旧记录对照

实际文件：`/Library/Logs/DiagnosticReports/Kitnest_2026-12-05-122122_sunyiyangdeMacBook-Air.diag`，mtime `2026-12-05 12:39:21 +0800`。原MD没有该文件名；其`2147.49 MB`数值与341–409节已记录的disk-writes累计数相同，但这是另一份报告/进程区间，不是内存值。

| 字段 | 原报告内容 |
| --- | --- |
| Date/Time / End time | `2026-12-04 21:37:23.340 +0800` / `2026-12-05 12:21:21.570 +0800` |
| PID / UUID / 安装路径 | `37676` / `6348E03C-994F-39A9-BA6A-9896FF39E8B4` / `/Applications/Kitnest.app/Contents/MacOS/Kitnest` |
| Event / Action taken | `disk writes` / `none` |
| Writes | `2147.49 MB` file-backed memory dirtied over `53038s`，平均`40.49 KB/s`；报告阈值`2147.48 MB`、观察窗口`86400s` |
| Powerstats Footprint | `13.67 MB -> 281.20 MB`，max `359.45 MB`；采样`2026-12-04 21:37:23.456`至`2026-12-05 11:48:13.559 +0800`，89 samples |
| 页面/CPU信息 | `Pageins=1636605 pages`不是驻留内存字段；未报告进程CPU总量，`Active cpus=10`为系统字段 |

Heaviest stack（原文件42–55行）：`start_wqthread` → `_pthread_wqthread` → libdispatch → `Kitnest +23772 [0x10444dcdc]` → `Kitnest +157120 [0x10446e5c0]` → `Kitnest +133804 [0x104468aac]` → `StringProtocol.write(to:atomically:encoding:)` → `write`。报告原应用帧为匿名；后续同文档“三帧定向归属与 INSTANCE-HEARTBEAT-MTIME”以同UUID限定指令、URL字串及暂存源码补齐为通用闭包跳板、心跳弱回调和touchHeartbeat原子写入，排除FSBarLog。安装Swift符号仍未恢复；首帧相对偏移`0x5cdc`不单独作为业务身份，也不扩展旧SIGBUS归因。

### 应用日志截止后增量

来源`~/Library/Application Support/FrsetNext/logs/2026-12-05.log`。相对原模块`10:22:22`截止，现有STATUS延至`18:56:23.702`；本次区间footprint范围`222–285 MB`，最后记录`246 MB`。该日志STATUS没有PID/UUID字段；本区间未见>=1024MB footprint或SIGBUS、SIGKILL、EXC_BAD_ACCESS、Jetsam、termination、crash字样。故新diag确认的是disk writes与同一运行区间内最高359.45MB的Footprint，仍未出现约2GB内存指标及其时刻/分配持有者证据。

本增量仅补新diag及`10:22:22`后的日志字段；旧PID4116报告、SIGBUS指令和旧2GB缺项沿前节，不重读扩展。此节读回后停写，由Plato整合。

### 三帧定向归属与 INSTANCE-HEARTBEAT-MTIME 源码稳定包（FIXED）

#### 同 UUID 指令、字串与源码对应

本报告三帧对应 InstanceLock 心跳写入；此前过程消息将其归到 FSBarLog 的判断撤回。FSBarLog 是 ObjC 文件写入，本次直接调用为 Swift.StringProtocol.write。9513 行保留的匿名标签指安装镜像没有恢复具名符号；下列业务对应来自实际指令、URL 字串和同 UUID 暂存源码。

原报告 `/Library/Logs/DiagnosticReports/Kitnest_2026-12-05-122122_sunyiyangdeMacBook-Air.diag` 1–27、42–59、268 行：区间 `2026-12-04 21:37:23.340 +0800` 至 `2026-12-05 12:21:21.570 +0800`，PID `37676`，UUID `6348E03C-994F-39A9-BA6A-9896FF39E8B4`。此报告应用基址为 `0x104448000`；PID4116 旧现场的 `0x104440000` 不用于本次地址换算。

复用同 UUID 二进制 `/Users/sunyiyang/Desktop/Project/frset-rebuild/apps/FrsetNext/build.noindex/.staging/kitnest.86q1yI/Kitnest.app/Contents/MacOS/Kitnest`，仅以 LLDB 静态 target 读取已限定函数。以下地址均为未滑动地址，静态镜像基址 `0x100000000`。

| 报告偏移 / 运行地址 | 实际函数区间与指令 | 源码对应 |
| --- | --- | --- |
| `+23772 / +0x5cdc / 0x10444dcdc` | 复用既有 `[0x100005cc0,0x100005cec)`；`0x100005cd8 blr x19`，下一条即本帧返回地址 | 通用闭包跳板，本身没有业务专属身份 |
| `+157120 / +0x265c0 / 0x10446e5c0` | `[0x100026588,0x1000265d8)`；`0x1000265b0 swift_weakLoadStrong`，`0x1000265bc bl 0x1000209a8`，返回 `0x1000265c0` | `InstanceLock.startHeartbeat()` 的 `[weak self] self?.touchHeartbeat()` 回调 |
| `+133804 / +0x20aac / 0x104468aac` | `[0x1000209a8,0x100020b00)`；`getpid`、PID 字符串转换、`0x100020a60 mov w0,#0xa` 后 String.append；`0x100020a74 getpid`，`0x100020a7c bl 0x10001fa4c`；`0x100020aa8` 直接调用 `Swift.StringProtocol.write(to:atomically:encoding:)`，`w1=1`，UTF-8 编码 | `InstanceLock.touchHeartbeat()` 生成 PID 加换行、选择本 PID URL 并原子写入 |

URL 辅助函数 `[0x10001fa4c,0x10001fb58)`：`0x10001facc` 直接显示字串 `instance.heartbeat.`，随后追加传入 PID 的 description，`0x10001fb24` 调用 `Foundation.URL.appendingPathComponent`。由此排除 Swift Logger、日志文件名及 FSBarLog 的路径对应。

同 UUID 暂存源码 `.../kitnest.86q1yI/Sources/App/FrsetNextApp.swift` 的 `heartbeatURL` 704–706、`startHeartbeat` 782–791、`touchHeartbeat` 793–795 与该指令链一致。安装精确源码提交仍未知，暂存源码不标成当前工作树提交。报告 43–50 行为工作线程、root queue 与 dispatch source 回调，与 utility DispatchSourceTimer 一致。

#### 原完整键、读取版与消费者

业务文件 `/Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/Sources/App/FrsetNextApp.swift`，修改前最近文件提交 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`，修改前该文件工作区差异为空；本包读取版为该文件版加本节实际工作区差异。状态 FIXED，完整签名未变。

原身份来自 `docs/00-总览/数据表/FrsetNext-函数清单.csv` 的实际匹配行，共同 `module=App`、`file=App/FrsetNextApp.swift`、`owner=InstanceLock`、`feature_id=APP`、`doc_path=docs/20-源码实现/App/模块说明.md`：

| kind / name | 完整 signature | 原 line / has_body / property_kind / accessors | 原 reviewed_revision / 原状态 | 本包 |
| --- | --- | --- | --- | --- |
| `func / startHeartbeat` | `private func startHeartbeat()` | `785 / 1 / 空 / 空` | `70030300 / REVIEWED_OK` | 源码 FIXED；新范围785–794 |
| `func / touchHeartbeat` | `private func touchHeartbeat()` | `796 / 1 / 空 / 空` | `70030300 / REVIEWED_OK` | 源码 FIXED；新范围796–803 |
| `func / heartbeatURL` | `private func heartbeatURL(for pid: pid_t) -> URL` | `707 / 1 / 空 / 空` | `c7e2f9e0+wt / REVIEWED_OK` | 未改消费者，707–709 |
| `var / ownHeartbeatURL` | `private var ownHeartbeatURL: URL` | `711 / 1 / computed / get` | `0f00f957bfc80946ee0516fb2d7412295f0f78fa / REVIEWED_OK` | 未改消费者，711 |
| `func / heartbeatStale` | `private func heartbeatStale(within seconds: TimeInterval = 12) -> Bool` | `821 / 1 / 空 / 空` | `20261126 / FIXED` | 保留历史状态；未改体移至826–835 |

`AppDelegate.enforceSingleMenubarOwner() -> Bool` 109–161 在启动链同步调用 `InstanceLock.acquire() -> Bool`；已完整阅读 acquire 730–782，四个接受启动出口733、766、771、780调用 startHeartbeat。原首次 touchHeartbeat 也是该同步启动调用；本包保留首次写入时机。timer 由 shared 持有，global utility、首次延迟2秒、每2秒、弱捕获均保持。

`heartbeatStale` 只要求文件内容解析为 holderPid 且 modificationDate 距当前不超过12秒。`pruneForeignHeartbeats` 806–820 排除当前 PID 文件，仅清其他 PID 的过期心跳。InstanceLock 内相关完整实现已连续读至类末，启动直接消费者已读到返回；没有另一个本 PID 周期内容生产者。

`Core/UI/Support.swift` 508–539 的 `AppDirectories.base` 实际文件版 `e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56`。目标后缀确定为 `instance.heartbeat.37676`；release 默认绝对路径为 `/Users/sunyiyang/Library/Application Support/FrsetNext/instance.heartbeat.37676`。该 getter 允许环境变量 `KITNEST_DATA_DIR` 或 defaults `KitnestDataDir` 覆盖；本报告未给本 PID 启动时这两项值，实际基目录保留为 `AppDirectories.base`，不把默认路径冒充现场已记录路径。

#### 修改前完整函数

```swift
    /// 持锁期间维持心跳：2s 一次写文件，纯后台队列，不碰主线程。
    private func startHeartbeat() {
        // 清理旧心跳放到后台：acquire() 在启动路径上，不该在主线程做目录遍历。
        DispatchQueue.global(qos: .utility).async { Self.pruneForeignHeartbeats() }
        touchHeartbeat()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in self?.touchHeartbeat() }
        timer.resume()
        heartbeat = timer
    }

    private func touchHeartbeat() {
        try? "\(getpid())\n".write(to: ownHeartbeatURL, atomically: true, encoding: .utf8)
    }
```

#### 修改后完整函数与必要消费者

```swift
    /// 首次写入 PID，随后后台每 2s 更新心跳文件时间。
    private func startHeartbeat() {
        // 清理旧心跳放到后台：acquire() 在启动路径上，不该在主线程做目录遍历。
        DispatchQueue.global(qos: .utility).async { Self.pruneForeignHeartbeats() }
        try? "\(getpid())\n".write(to: ownHeartbeatURL, atomically: true, encoding: .utf8)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in self?.touchHeartbeat() }
        timer.resume()
        heartbeat = timer
    }

    private func touchHeartbeat() {
        let url = ownHeartbeatURL
        do {
            try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        } catch {
            try? "\(getpid())\n".write(to: url, atomically: true, encoding: .utf8)
        }
    }
```

以下消费者完整体未改：

```swift
    private func heartbeatURL(for pid: pid_t) -> URL {
        AppDirectories.base.appendingPathComponent("instance.heartbeat.\(pid)")
    }

    private var ownHeartbeatURL: URL { heartbeatURL(for: getpid()) }

    private func heartbeatStale(within seconds: TimeInterval = 12) -> Bool {
        let holder = holderPid
        guard holder > 0 else { return true }
        let heartbeatURL = heartbeatURL(for: holder)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: heartbeatURL.path),
              let mtime = attrs[.modificationDate] as? Date else { return true }
        guard let text = try? String(contentsOf: heartbeatURL, encoding: .utf8),
              pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) == holder else { return true }
        return Date().timeIntervalSince(mtime) > seconds
    }
```

首次在原启动入口原子写入 PID；普通 tick 只设置 modificationDate。设置时间失败时执行原先的原子写入一次，覆盖文件被外部删除后的重建及原有可写条件，写入失败仍沿用 try?。没有预先 fileExists 判断或持久打开旧 inode，因此删除后下一次 tick 可重新生成路径；原2秒周期和12秒判活继续适用。

#### 实际差异与稳定边界

`git diff --numstat -- apps/FrsetNext/Sources/App/FrsetNextApp.swift` 实际为 `8 / 3`；包含一行对应注释更新。完整业务差异如下，省略 Git 自动输出的 index 元数据：

```diff
diff --git a/apps/FrsetNext/Sources/App/FrsetNextApp.swift b/apps/FrsetNext/Sources/App/FrsetNextApp.swift
--- a/apps/FrsetNext/Sources/App/FrsetNextApp.swift
+++ b/apps/FrsetNext/Sources/App/FrsetNextApp.swift
@@ -781,11 +781,11 @@ final class InstanceLock {
         return true
     }
 
-    /// 持锁期间维持心跳：2s 一次写文件，纯后台队列，不碰主线程。
+    /// 首次写入 PID，随后后台每 2s 更新心跳文件时间。
     private func startHeartbeat() {
         // 清理旧心跳放到后台：acquire() 在启动路径上，不该在主线程做目录遍历。
         DispatchQueue.global(qos: .utility).async { Self.pruneForeignHeartbeats() }
-        touchHeartbeat()
+        try? "\(getpid())\n".write(to: ownHeartbeatURL, atomically: true, encoding: .utf8)
         let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
         timer.schedule(deadline: .now() + 2, repeating: 2)
         timer.setEventHandler { [weak self] in self?.touchHeartbeat() }
@@ -794,7 +794,12 @@ final class InstanceLock {
     }
 
     private func touchHeartbeat() {
-        try? "\(getpid())\n".write(to: ownHeartbeatURL, atomically: true, encoding: .utf8)
+        let url = ownHeartbeatURL
+        do {
+            try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
+        } catch {
+            try? "\(getpid())\n".write(to: url, atomically: true, encoding: .utf8)
+        }
     }
 
     /// 清掉别人留下的、已经过期的心跳文件（按 pid 分文件后的清理；只碰本 App 目录）。
```

本报告确认该周期原子写盘路径出现在 heaviest stack：三帧分别75、73、73个采样命中。报告累计 `2147.49 MB file backed memory dirtied` 没有按函数拆分字节数、心跳实际调用次数、每次元数据物理写入量，累计值不分配给单一路径。FSBarLog 后台队列改动不覆盖 InstanceLock，本包独立修复现行心跳内容重复写入。

源码已完整读回改动函数、URL选择与12秒消费者，状态仅 FIXED。必要合并编译由Plato安排；首次内容、2秒mtime、外部删除后重建、12秒判活的实机确认及实际写盘变化仍属原TODO。本节完整读回后，该Swift及本稳定节停写；源码包与地址证据交主协调/Plato整合。

## APPEND-GRAY-ROWMEANS：真实单帧融合候选量测，不采纳

### 实际范围、原身份与输入

本批只量测 `LongScreenshotStitcher.append` 内灰度生成与行摘要这两个计算步骤，未执行完整 append、图像对齐、条带追加、窗口或滚动会话。正式源码差异为零，已有 FIXED 与实机/性能 TODO 身份保持原记录。

共同原字段：module=Capture，file=Features/Capture/LongScreenshot/LongScreenshotStitcher.swift，owner=LongScreenshotStitcher，kind=func，has_body=1，feature_id=CAPTURE，doc_path=docs/20-源码实现/Features/Capture/模块说明.md。

| name | 完整 signature | 原表 line / reviewed_revision / status |
| --- | --- | --- |
| append | `func append(frame: CGImage, hintDY: Double, scrollSinceAppend: Double = 0) -> Outcome` | 236 / `3387219dc3c05edddea1973ee42b8891d1b0c7cc+WORKTREE:lastNote-instance` / FIXED |
| grayBuffer | `private static func grayBuffer(_ fb: LongShotRGBA) -> [UInt8]` | 520 / `70030300` / REVIEWED_OK |
| rowMeans | `private static func rowMeans(_ g: [UInt8], w: Int, h: Int) -> [Double]` | 535 / `70030300` / REVIEWED_OK |

旧原文件版及完整 append/Session 消费链复用本 MD 7585–9256；上述版本是对应原证据版本，不改成当前 HEAD。本批读取当前灰度/行摘要公式，并在同一临时入口分别执行原两步与融合候选。

实际 PNG：`/Volumes/Lexar/Project/kitnest-performance/docs/assets/website-shots/settings.png`，1880×1304，2,451,520 像素。旧1869×1277不是本批输入。图像一次解码后复用一份只读 RGBA：9,806,080 B。每份 gray 为2,451,520 B，means 为1304×8=10,432 B；两份等价参考加当前结果和源 RGBA 的可见数组负载合计17,191,936 B，不含图像解码瞬态、运行时及编译器内存。

### 原方法、候选与同语义比较

原方法逐像素执行 `(77*r + 150*g + 29*b) >> 8` 生成灰度，再以 `step=max(1,width/320)=5` 沿每行 x=0,5,…,1875 取376点，1304行共490,304次采样；整数顺序累加后只做一次 Double 除法。源码“最多320点”注释不是本尺寸实际点数。

融合候选仍按行与 x 升序计算所有灰度，用 `x == nextSample` 分支选择同一批采样点并 `nextSample += step`；没有逐像素取模。累加点与顺序保持原式。它减少490,304次独立灰度读取，但向2,451,520个像素迭代加入采样分支，并把原线性灰度循环改为按行循环。实际更慢，候选不进入正式实现。

同一输入、同一进程，原方法20次后融合方法20次，串行运行；两个参考输出逐元素比较，且每次调用在计时结束后与对应参考比较。输出 gray 与 means 全部一致。计时覆盖计算与结果数组分配，不含 PNG 解码、数组等价比较或完整 append。

```text
frame=1880x1304 pixels=2451520 rgbaBytes=9806080 step=5 samples=490304
equalGray=true equalMeans=true
method original iterations 20 medianSeconds 0.001557792 p95Seconds 0.001907 maxSeconds 0.00205625 equal true sink 4080
method fused iterations 20 medianSeconds 0.001932084 p95Seconds 0.002027875 maxSeconds 0.002060583 equal true sink 4080
```

| 方法 | 调用次数 | median ms | P95 ms | max ms |
| --- | ---: | ---: | ---: | ---: |
| original | 20 | 1.557792 | 1.907000 | 2.056250 |
| fused | 20 | 1.932084 | 2.027875 | 2.060583 |

原入口 median 取排序后索引10的上中位值，P95取索引18，max取索引19。20项逐次耗时留在进程内 samples，实际工具输出未逐项打印；进程已结束，现有结果只保留上述分布统计，本批不再重跑补数。

### 固定资源、原生结果与停写边界

一次启动前 task-resources 分配：本机普通磁盘、workers=1、threads=1、batch=20、nice10；`swiftc -O -j 1`，no-WMO。原/新计算共享单帧源数组，批内不采样或调参。启动时内存压力 warning、Swap free=775,883,325 B、建议内存预算159,186,944 B；按固定串行方案完成。

实际执行 `task_resources.py ... run --plan .../kitnest-append-plan.o5tJGsyOwU/plan.json`，原脚本先编译，再运行同一个 append_bench；原生结果：

```text
status=completed
exit_code=0
duration_seconds=3.614167
cpu_seconds=1.579268
cpu_avg_cores=0.4369659730720799
cpu_scope=waited_children_cpu_time
max_rss_bytes=177242112
max_rss_scope=waited_children_max_rss_not_tree_peak
cpu_peak_cores=null
memory_avg_bytes=null
memory_tree_peak_bytes=null
resource_anomalies=[]
finished_at_epoch=1796503432.961966
```

duration/CPU/RSS口径覆盖本次编译及量测子进程，不能拆成单个 kernel 的资源消耗；任务树峰值未知。正式 task-resources 历史沿 `/Users/sunyiyang/.agent-global/task-resources/history.jsonl` 保留。

本次无用途临时物范围明确为 `/tmp/kitnest-append-measure.h3Z2aJ/` 的 append_bench.swift、run.sh、append_bench，以及 `/var/folders/qg/9dwb4nzn18bfx3yj6183n9h80000gn/T/kitnest-append-plan.o5tJGsyOwU/` 的 spec.json、plan.json；交付时清理这五个文件及两个空目录。正式资源历史与既有模块缓存保留。融合候选不采纳，本节完整读回后停写；计算槽已交20，完整 append/滚动会话仍沿原 TODO。

## ARCHIVE-STREAM-REAL-SRCZIP：真实流解析成本与两项不采纳候选

### 完整身份、实际读取版与原状态

共同原字段：module=Archive，file=Features/Archive/Core/ArchiveCore.swift，kind=func，has_body=1，feature_id=ARCHIVE，doc_path=docs/20-源码实现/Features/Archive/模块说明.md。实际文件最后提交版为 `0f00f957bfc80946ee0516fb2d7412295f0f78fa`，本批开始时该文件工作区差异为空；本批正式源码差异仍为零。原表各键的 reviewed_revision 分别保留，不用本次树版本替换历史阅读版。

| owner / name | 完整 signature | 原表 line / reviewed_revision / review_status |
| --- | --- | --- |
| ArchiveCore / listStreaming | `public static func listStreaming(url: URL, password: String? = nil, includeAuxiliary: Bool = false, onPreliminary: @escaping ([ArchiveEntry]) -> Void, completion: @escaping ([ArchiveEntry], String?) -> Void)` | 696 / 70030300 / NEEDS_MEASUREMENT |
| ListOutputStreamer / feed | `func feed(_ data: Data) -> Int` | 636 / 70030300 / REVIEWED_OK |
| ListOutputStreamer / finish | `func finish() -> [ArchiveEntry]` | 656 / 70030300 / REVIEWED_OK |
| ListOutputStreamer / emitNewEntriesIfDue | `func emitNewEntriesIfDue(now: Date, minInterval: TimeInterval = 0.15, enqueue: ([ArchiveEntry]) -> Void)` | 622 / 70030300 / REVIEWED_OK |
| ListOutputStreamer / decode | `private func decode(_ bytes: ArraySlice<UInt8>) -> String` | 668 / 20261127 / REVIEWED_OK |
| ListOutputStreamer / consume | `private func consume(_ line: String)` | 674 / 70030300 / REVIEWED_OK |
| ListOutputStreamer / flush | `private func flush()` | 684 / 70030300 / REVIEWED_OK |
| ArchiveCore / makeEntry | `static func makeEntry(fields: [String: String], unnamedPath: String?) -> ArchiveEntry?` | 574 / 70030300 / REVIEWED_OK |
| ArchiveCore / parseListOutput | `static func parseListOutput(_ text: String, unnamedPath: String? = nil) -> [ArchiveEntry]` | 523 / 70030300 / REVIEWED_OK |
| ArchiveCore / isAuxiliary | `public static func isAuxiliary(_ path: String) -> Bool` | 124 / 70030300 / REVIEWED_OK |
| ArchiveCore / isHardUnsafeEntryPath | `public static func isHardUnsafeEntryPath(_ path: String) -> Bool` | 231 / 70030300 / REVIEWED_OK |
| ArchiveCore / isUnsafeEntryPath | `public static func isUnsafeEntryPath(_ path: String) -> Bool` | 252 / 70030300 / REVIEWED_OK |

### 实际输入与覆盖边界

输入为现存 JDK 源码包 `/Users/sunyiyang/Library/Java/JavaVirtualMachines/temurin-24/Contents/Home/lib/src.zip`，54,108,934 B；执行随项目正式分发的 `/Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/Resources/bin/7zz l -slt -ba -mmt=1 <src.zip>`，退出0，真实stdout为5,274,388 B，解析15,482项。只启动这一次7zz；之后比较都复用该次真实stdout，不制造归档或条目。

临时入口逐段直接提取生产 `ArchiveEntry`、`isAuxiliary`、Windows保留名与路径安全方法、`parseListOutput`、`makeEntry`、完整 `ListOutputStreamer`，与当前源段逐字一致。编译仅导入Foundation，使用Swift 6.4.2 / swift-driver 1.168.6、`swiftc -O -j 1 -num-threads 1`，无WMO；原锁、UTF-8完整行/isoLatin1回退、空行分块、字段映射及4,000,000字节压缩阈值全部保留。

首轮生产方法真实执行链为7zz stdout→每块至多65,536 B→`feed`→`consume/decode/flush/makeEntry`→`emitNewEntriesIfDue`→收集增量→`finish`；输出读取显式16MiB/s，真实stdout临时保存以65,536 B块、8MiB/s串行写出。比较轮只串行读这一份stdout并重放，保留原150ms发射间隔。仅捕获stdout与必要等价参考数组，不复制服务或启动窗口。

原生产消费者为 `ArchiveBrowserModel.reload()`（ArchiveBrowserWindow.swift:407起）→`ArchiveCore.listStreaming`（422）→`onPreliminary`（423–443）按reloadGeneration筛选并首次替换/后续追加`entries`→最终completion（444起）再次校验代次后覆盖全量。生产7zz/解析位于后台，deliveryQueue按顺序投递，主队列更新模型；本批未执行该deliveryQueue、主队列UI发布、子索引重建、窗口、密码交互、120s超时及完整取消流程。

流式`finish`返回7zz顺序；全量`parseListOutput`才按`localizedStandardCompare`排序。首轮比较先对流式结果应用相同排序再逐项比较全部ArchiveEntry字段，同时独立比较辅助过滤结果；两者均true，过滤后仍15,482项。增量仅为最终列表前缀，前缀逐项顺序为true。这里保留当前流式顺序，不为比较改业务排序。

### 首轮原始结果

```text
sevenZipExit 0 stdoutBytes 5274388
feed calls 81 totalMs 261.664414 medianMs 3.094875 p95Ms 4.358125 maxMs 4.56975
emitIncludingCallback calls 81 totalMs 0.908745 medianMs 0.0005 p95Ms 0.001125 maxMs 0.505542
finishMs 0.003542 streamWallMs 996.102625 entries 15482 addedByFeed 15482 batches 3 preliminaryEntries 13879 firstBatchMs 583.517709 preliminaryOrderEqual true
referenceParseIncludingSortMs 344.70025 allFieldsEqualAfterSameSort true filteredFieldsEqual true filteredCount 15482
```

`feed`计时含锁、字节缓冲、完整行解码、字段解析、条目构造及缓冲压缩；`emit`计时含原节流、增量数组及本入口收集回调；`finish`含原锁/尾块收尾。996.103ms包含7zz启动、读取限速与解析；583.518ms是本入口收到首批的时间，不记为UI可浏览时延。全量参考344.700ms还含全文拆行与排序，不能直接与纯feed成本作优化比率。

### 候选一：字段字典保留容量，不采纳

候选仅在临时原类副本中将`flush`的`fields = [:]`换成`fields.removeAll(keepingCapacity: true)`；没有进入正式源码。原/新交替各3次，全部15,482项的所有字段、原始顺序与本轮原方法参考一致，增量仍是最终前缀。每轮固定65,536字节分块，实际150ms节流使各轮发射边界随运行时间变化。

```text
run original-1 feedMs 218.776248 emitMs 0.526960 finishMs 0.000333 wallMs 220.224583 entries 15482 batches 2 preliminary 11010
run candidate-1 feedMs 229.322086 emitMs 0.499000 finishMs 0.000333 wallMs 231.381708 entries 15482 batches 2 preliminary 11387
run original-2 feedMs 267.662959 emitMs 0.442999 finishMs 0.000291 wallMs 269.577417 entries 15482 batches 2 preliminary 8558
run candidate-2 feedMs 219.591791 emitMs 0.325540 finishMs 0.000333 wallMs 221.049125 entries 15482 batches 2 preliminary 11010
run original-3 feedMs 225.959043 emitMs 0.317583 finishMs 0.000334 wallMs 227.152375 entries 15482 batches 2 preliminary 10634
run candidate-3 feedMs 210.154709 emitMs 0.352666 finishMs 0.000291 wallMs 211.675375 entries 15482 batches 2 preliminary 11387
allFieldsAndOrderEqual=true on all five comparisons against first original
preliminaryOrderEqual=true on all six runs
```

feed中位225.959043→219.591791ms，首对218.776248→229.322086ms变慢；本轮不采用，不扩样追小幅差异。

### 候选二：空白判定不构造trim字符串，不采纳

恢复原`fields = [:]`，临时副本仅将`line.trimmingCharacters(in: .whitespaces).isEmpty`改成`line.unicodeScalars.allSatisfy { CharacterSet.whitespaces.contains($0) }`。原/新交替各3次，全部字段与原始顺序一致。

```text
run original-1 feedMs 210.773462 emitMs 0.521040 finishMs 0.000333 wallMs 212.234041 entries 15482 batches 2 preliminary 11387
run candidate-1 feedMs 209.945709 emitMs 0.470956 finishMs 0.000250 wallMs 211.749458 entries 15482 batches 2 preliminary 11387
run original-2 feedMs 220.563128 emitMs 0.430166 finishMs 0.000292 wallMs 222.925209 entries 15482 batches 2 preliminary 10826
run candidate-2 feedMs 217.122917 emitMs 0.319623 finishMs 0.000292 wallMs 218.794792 entries 15482 batches 2 preliminary 10826
run original-3 feedMs 223.584339 emitMs 0.522752 finishMs 0.000292 wallMs 225.129209 entries 15482 batches 2 preliminary 10634
run candidate-3 feedMs 276.198174 emitMs 0.437083 finishMs 0.000083 wallMs 278.676250 entries 15482 batches 2 preliminary 9288
allFieldsAndOrderEqual=true on all five comparisons against first original
preliminaryOrderEqual=true on all six runs
```

feed中位220.563128→217.122917ms，第三对223.584339→276.198174ms变慢；本轮不采用，不再增加parser变体。

### 固定资源、实际原生统计与停写

每个独立批次启动前由task-resources一次分配本机普通磁盘workers=1、threads=1、nice10；首轮batch=1，比较各batch=6，运行中不采样/调参。三个批次启动时均为内存warning、建议预算0、Swap余量低于2GiB，固定单工位完成，退出均0。

| 批次 | task_type | duration_seconds（含编译） | cpu_seconds | max_rss_bytes |
| --- | --- | ---: | ---: | ---: |
| 真实7zz首轮 | archive-production-stream-first-run | 6.307216541 | 2.921184 | 173834240 |
| 字典复用比较 | archive-production-stream-field-reuse-compare | 6.872499125 | 3.512762 | 175030272 |
| 空白判定比较 | archive-production-stream-whitespace-compare | 4.933307999999999 | 3.4668959999999998 | 170426368 |

统计口径为`waited_children_cpu_time`及`waited_children_max_rss_not_tree_peak`，覆盖本批编译与方法子进程；任务树同时峰值、平均内存、峰值CPU未知。正式资源历史保留在`/Users/sunyiyang/.agent-global/task-resources/history.jsonl`。本批没有正式源码改动，listStreaming仍NEEDS_MEASUREMENT，decode既有优化/其余历史状态保持；仅完成真实src.zip的离线生产解析覆盖，完整listStreaming和窗口TODO不升级为VERIFIED。

本批无用途临时物仅`/tmp/kitnest-archive-stream.nj_uivcc/`内的`actual-7zz-output.slt`、`archive_stream`、`candidate.swift`、`compare-plan.json`、`compare-spec.json`、`main.swift`、`plan.json`、`production.swift`、`run.sh`、`spec.json`、`whitespace-plan.json`；本节稳定后逐项删除再删除空目录。保留真实src.zip、正式7zz、资源历史和既有编译模块缓存。计算槽已交20，不再运行归档量测。

下一候选仅准备输入与原证据：module=Capture，file=Features/Capture/Pin/PinWindow.swift，owner=PinStyle，kind=func，name=sampledBorderColor，signature=`public static func sampledBorderColor(for image: CGImage?) -> NSColor`，has_body=1，feature_id=CAPTURE，原表line=68、reviewed_revision=48c5fb11、review_status=NEEDS_MEASUREMENT。真实输入复用`/Volumes/Lexar/Project/kitnest-performance/docs/assets/website-shots/settings.png`（234,604 B、1880×1304）。现行方法只建32×32×4=4,096 B取样位图、统计四周3px环共348点；一份源图解码RGBA为9,806,080 B量级，运行时/解码瞬态另计。原消费者为`PinImageView.autoBorderColor`懒属性（658）及描边颜色选择（673），原48c5fb11证据说明仅自动色且borderWidth>0首次描边触发。可离屏仅执行生产取样与颜色返回，不运行Pin窗口/draw或剪贴板；本轮尚未准备或执行该候选，计算槽保留给20。

## PIN-AUTO-BORDER-REAL-PNG：生产方法首调用、返回色与暖调用成本

### 完整原键与实际范围

module=Capture；file=Features/Capture/Pin/PinWindow.swift；owner=PinStyle；kind=func；name=sampledBorderColor；signature=`public static func sampledBorderColor(for image: CGImage?) -> NSColor`；has_body=1；property_kind/accessors为空；feature_id=CAPTURE；doc_path=docs/20-源码实现/Features/Capture/模块说明.md；原表line=68、lines=31、reviewed_revision=48c5fb11、review_status=NEEDS_MEASUREMENT。

实际读取文件最后提交版为`0f00f957bfc80946ee0516fb2d7412295f0f78fa`，读取时该文件工作区差异为空；当前方法完整体68–98行原样提取到一次性Swift入口。本批业务源码差异0，没有优化候选或新增缓存。

原`perf_issue`为“自动描边首次显示仍同步缩放整图，耗时待实测”；原`measurement`为“源码追读 init 与 draw 确认，仅 borderWidth > 0 且使用自动色时触发采样；自动色主线程耗时待授权时段实测”。本批直接在命令行主线程执行该生产方法，实际覆盖分配32×32上下文、源图缩放、边缘亮度累加及返回NSColor；不运行`PinImageView.draw`、窗口首次显示或帧时序。方法子项已取得数据，原键仍保留NEEDS_MEASUREMENT，剩余仅实际Pin首次自动描边/主线程帧延迟，不扩大为其他窗口的验证要求。

### 真实输入、采样与消费者条件

输入`/Volumes/Lexar/Project/kitnest-performance/docs/assets/website-shots/settings.png`，234,604 B，PNG IHDR为1880×1304、8-bit、color_type=6。ImageIO实际得到CGImage为32bits/pixel、bytesPerRow=7520；对应逻辑像素跨度9,806,080 B。输入文件用每块65,536 B、16MiB/s串行读入一次，创建一个CGImage供全部方法调用复用；没有反复解码输入或持有多帧。

原方法每次只创建32×32×4=4,096 B目标位图，使用原DeviceRGB及premultipliedLast，`ctx.draw`把源图缩到32×32；扫描1024个坐标，仅四周3px环的348点参与原式`0.2126*r + 0.7152*g + 0.0722*b`，顺序不变。没有按源图1880×1304逐像素Swift遍历。

直接消费者：`PinImageView.image`为`let`（653），`private lazy var autoBorderColor`（658）调用本方法，`borderColor`（667–675）只在非white/black/accent时读取自动色，`draw`的`borderWidth > 0`分支（702–713）才消费描边色。宽度/颜色菜单（1371–1378）仅改appearance并`needsDisplay=true`；同一视图的lazy值不失效，切回auto复用原结果，图像不可在此视图内换源。每张新钉图构造新`PinnedScreenshotContentView`（1508起），新的图像对象有独立首次计算。暖调用用于限定方法成本，不记成真实draw每次都重新采样。

### 一次固定批次与原始方法结果

只编译一次生产方法原文及轻量入口，`swiftc -O -j 1 -num-threads 1`、无WMO、nice10；20次方法调用在同一命令行主线程串行执行，每次用autoreleasepool释放临时对象，计时只包住生产方法。取色/一致性比较/输出在计时区外。未启动NSApplication、窗口或任何采样探针。

```text
input /Volumes/Lexar/Project/kitnest-performance/docs/assets/website-shots/settings.png fileBytes 234604 width 1880 height 1304 bitsPerPixel 32 bytesPerRow 7520 readWithRateLimitMs 19.414459 imageCreationMs 38.115541 mainThread true
call 1 nanoseconds 41980750 white 0.08 alpha 0.45
call 2 nanoseconds 37833 white 0.08 alpha 0.45
call 3 nanoseconds 7959 white 0.08 alpha 0.45
call 4 nanoseconds 9625 white 0.08 alpha 0.45
call 5 nanoseconds 5375 white 0.08 alpha 0.45
call 6 nanoseconds 5209 white 0.08 alpha 0.45
call 7 nanoseconds 738500 white 0.08 alpha 0.45
call 8 nanoseconds 15792 white 0.08 alpha 0.45
call 9 nanoseconds 3834 white 0.08 alpha 0.45
call 10 nanoseconds 5500 white 0.08 alpha 0.45
call 11 nanoseconds 3417 white 0.08 alpha 0.45
call 12 nanoseconds 4250 white 0.08 alpha 0.45
call 13 nanoseconds 5459 white 0.08 alpha 0.45
call 14 nanoseconds 3166 white 0.08 alpha 0.45
call 15 nanoseconds 2750 white 0.08 alpha 0.45
call 16 nanoseconds 2667 white 0.08 alpha 0.45
call 17 nanoseconds 2666 white 0.08 alpha 0.45
call 18 nanoseconds 2667 white 0.08 alpha 0.45
call 19 nanoseconds 2666 white 0.08 alpha 0.45
call 20 nanoseconds 2625 white 0.08 alpha 0.45
method PinStyle.sampledBorderColor calls 20 firstCallMs 41.98075 warmCalls 19 warmMedianMs 0.00425 warmP95Ms 0.7385 warmMaxMs 0.7385 allReturnedColorsEqual true
```

暖调用19次中位取排序索引9，P95取ceil(19×0.95)-1=18，因而本批P95与max相同。首调用41.98075ms覆盖本入口首次上下文绘制/原方法执行，现有数据没有把这段时间细分为ImageIO惰性解码、CoreGraphics或NSColor首次使用和调度成本；不把它单独命名为缩放耗时，也不将0.00425ms写成真实窗口首次描边耗时。创建CGImage的38.115541ms另计，未强制预解码或改变生产色彩处理。

全部20次返回原方法的深色分支`NSColor(white: 0.08, alpha: 0.45)`，NSColor相等比较全部true。没有修改公式、采样像素、颜色空间、lazy触发、动态外观或源码。没有由这批单图结果提出新优化。

### 固定资源、原生统计与交付

task-resources在批次启动前一次选定本机普通磁盘workers=1、threads=1、batch=20、nice10。建议内存预算0、memory pressure=warning、Swap余量低于2GiB，按固定单工位完成；批内不持续采样或调参。

方法进程由原生`/usr/bin/time -l`直接提供：

```text
0.40 real 0.02 user 0.02 sys
maximum resident set size = 22626304 B
page reclaims = 1439
page faults = 356
swaps = 0
block input operations = 0
block output operations = 0
voluntary context switches = 201
involuntary context switches = 708
instructions retired = 376374434
cycles elapsed = 170748096
peak memory footprint = 14025328 B
```

此RSS/footprint覆盖输入读取、ImageIO源图创建、20次方法、AppKit等运行时及结果输出；不是4096B目标缓冲的单独峰值。`swaps=0`仅为该原生子进程统计，不表述整机Swap状态改善。

task-resources编译加执行批次结果：status=completed、exit_code=0、duration_seconds=2.564115、cpu_seconds=1.7675669999999999、cpu_avg_cores=0.6893477866632346、max_rss_bytes=216891392。CPU口径`waited_children_cpu_time`，RSS口径`waited_children_max_rss_not_tree_peak`；任务树同时峰值、平均内存及峰值CPU未知。共享资源历史保持在`/Users/sunyiyang/.agent-global/task-resources/history.jsonl`。

本包完整读回后停写，仅交方法量测与上述精确剩余UI项，原FIXED/历史身份不变。本批无用途临时物为`/tmp/kitnest-pin-sample.mxWX5X/production.swift`、`main.swift`、`run.sh`、`spec.json`、`plan.json`、`pin_sample`，交付时逐项删除后删除空目录；真实PNG、共享历史及既有模块缓存保留。计算槽释放，后续批次另行统一安排。

## PIN-PREPARE-CHAIN：现有后台入口与同步构造边界

复用9832–9908的真实PNG方法结果。本次只补构造/准备消费者，PinWindow.swift仍为`0f00f957bfc80946ee0516fb2d7412295f0f78fa`且源码差异0，没有重复计时或解码。

全部实际视图构造为`PinImageView.init(image: CGImage, frame: NSRect, appearance: PinAppearance)`（660–664）→基础图像存入let；`PinnedScreenshotContentView.init(image: CGImage, frame frameRect: NSRect, appearance: PinAppearance = .current)`（755–795）同步调用super并接工具条；`PinnedScreenshotWindow.init(image: CGImage, origin: NSPoint, appearance: PinAppearance = .current)`（1487–1522）同步建立contentView并呈现；`PinnedScreenshotManager.show(image: CGImage, at origin: NSPoint? = nil, appearance: PinAppearance = .current) -> Bool`（1610–1623）同步创建该窗口。`repinLast() -> Bool`（1646–1649）将lastImage直接交同一show。设置预览唯一额外基础视图构造在`PinSettingsPreview.swift::PinPreviewScene.init(interactive: Bool)`（46–49），输入为现有`CapturePreviewImage.image`；没有后台准备参数。

PinWindow.swift内已有两个后台变换任务：`PinnedScreenshotContentView.annotateClicked()`（1442–1455）固定源图及旋转/翻转后detached调用`flattened`，返回主线程打开AnnotationEditor；`copyClicked()`（1457–1473）后台flatten/PNG后回主线程写剪贴板。它们发生于钉图已显示之后，都不回到Pin窗口构造；不能用这两条任务消除首次Pin取色。

实际可复用的外部后台入口如下，现有源码均未传入预计算颜色：

| 当前入口 | 后台准备→主线程交接 | 同源准备可扩展的位置 |
| --- | --- | --- |
| ScreenshotManager.swift::`public func pin(url: URL)`（1542–1549） | 已有`pinImageDecodeQueue`（55）内`ImageProcessor.cgImage(from:)`，再main.async调用manager.show | 最小单一路径可在这次既有decode任务计算一次颜色；必要新增源码归属为`Features/Capture/Screenshot/ScreenshotManager.swift`，PinWindow.swift构造链接收该结果。 |
| CaptureWorkflow.swift::`private func perform(_ step: WorkflowStep, data: Data, ctx: inout Context) throws`，`.pin`（324–331） | 已有workflow串行queue内读CGImage，再main.sync调用show | 该分支另有现成后台图像，不经过ScreenshotManager.pin；若覆盖工作流须单独贯通原分支。 |
| ScreenTranslator.swift::`@MainActor static func runAsync(image: CGImage, pinOrigin: NSPoint?) async`（45–101） | 原detached（80–84）render+PNG，随后主线程stage/register/show | 已有一次结果准备可连同颜色返回；该图像由现有翻译任务生成。 |
| BeautifyPanel.swift::`private func showOnMain(image: CGImage)`（118起），onPin（140–143） | 原renderQueue已发布rendered，用户以后点onPin才show | 每次滑杆render不一定会钉图，提前逐次取色会增加无消费的计算，不能将其当作统一Pin准备任务。 |
| CaptureActionChain.tools的pin（94–97）/四个preset→`private static func pin(_ image: CGImage, preset: String)`（183–188）；ScreenshotManager.apply的.pin（1118–1121） | 直接同步交CGImage给show | 不经过上述后台decode；只改某一后台入口不能覆盖全部首次取色。 |

结论：现有后台入口确实存在，不能将全部构造说成“没有后台源”；PinWindow.swift自身没有统一的显示前后台任务。对单一路径预计算至少需要上述ScreenshotManager.swift追加归属及当前Pin构造参数贯通，不能在本文件凭空增加异步状态/首次备用色/重绘通道来替代。原首调用尚未拆出解码、CG/NSColor首次使用和调度份额，本次据此不改Pin源码、不命名确定缩放根因。后续可从`pin(url:)`原任务起点继续，由主协调按需要分配该精确文件。

## ARCHIVE-SELECTION-MINI-ARRAYS：两处原属性源码最小改动，FIXED

### 原完整身份与读取版

共同字段：module=Archive，kind=var，has_body=1，property_kind=computed，accessors=get，feature_id=ARCHIVE，doc_path=docs/20-源码实现/Features/Archive/模块说明.md。开始修改时两文件工作区差异均为空；只改下表原getter，无消费者签名变化。

| file / owner / name | 完整signature | 原表line / 原reviewed_revision / 原状态 | 实际文件读取版与本包状态 |
| --- | --- | --- | --- |
| Features/Archive/UI/ArchiveBrowserWindow.swift / ArchiveBrowserModel / selectedEntries | `public var selectedEntries: [ArchiveEntry]` | 354 / `c84d3c9dbb396f2b7cd31e96d8adc620905bc4d8+WORKTREE(reload+1/-1已交)` / NEEDS_MEASUREMENT | `92df9a4d1362dc2acd90eb8909d82df75720e827` + WORKTREE本包+9/-1；FIXED |
| Features/Archive/UI/ArchiveMiniWindow.swift / ArchiveMiniView / sortedEntries | `private var sortedEntries: [ArchiveEntry]` | 257 / `b37338950add598839924576672b4f0c1a688370` / NEEDS_MEASUREMENT | `d1c1526c3826f1ff1b74da3081f026c3aa32a223` + WORKTREE本包+5/-1；FIXED |

### selectedEntries：完整前后体与同范围依据

改前：

```swift
    public var selectedEntries: [ArchiveEntry] {
        visibleEntries.filter { selection.contains($0.path) }
    }
```

改后（354–364）：

```swift
    public var selectedEntries: [ArchiveEntry] {
        if searchText.isEmpty {
            return visibleEntries.filter { selection.contains($0.path) }
        }
        let query = searchText
        return entries.filter { entry in
            selection.contains(entry.path)
                && (showAuxiliary || !ArchiveCore.isAuxiliary(entry.path))
                && entry.path.localizedCaseInsensitiveContains(query)
        }
    }
```

完整读取当前`visibleEntries`（141–160）：非空query的原序逻辑为全包entries逐项排除aux，再localizedCaseInsensitiveContains，最后本getter对全部搜索命中项另做selection过滤。现在仍遍历全包并保留entries顺序，先做同一selection路径判定；只对选中路径的条目执行原aux/search谓词，直接生成最终选中数组，不再构造整份搜索结果中间数组。没有遍历Set来改变结果顺序，没有缩到currentPath，没有重排/去重或丢掉被选中的可见条目。

空query仍走原`visibleEntries.filter`，因此childIndex惰性代次、当前层级、隐式目录合成、目录在前与localizedStandardCompare排序（原rebuildChildIndexIfNeeded 181–217）全部沿原实现。非空query保留原全包范围及localizedCaseInsensitiveContains，不引用childIndex，辅助文件showAuxiliary语义相同。该getter仍为同步计算，不新增状态、缓存、取消或后台任务。

必要直接消费者已读：本文件`performAddFiles(_:temporaryDirectories:)`用first目录决定添加位置；`deleteSelected()`/`renameSelected()`/`extractSelected()`取同一可见选择及first/数组；`copyEntryPathsToPasteboard()`保留无可见选中时selection回退与原排序；`ArchiveInspectorContent.init(model:)`对相同选中集汇总size。外部`ArchiveEntryTable.rightMouseDown(with:)`（ArchiveEntryTable.swift:50–60）、ArchiveEntryDrag.swift的`menuPreview/menuEnter/menuOpenExternal`（105–128）及拖出targets（223–235）依赖原first或原有序数组。改后完整回读getter、visibleEntries、extractSelected和多选详情消费者；其他消费者无源码差异。所有变更只减少派生筛选工作，不改变selection写入、reload代次、预览/取消或提取路径。

### sortedEntries：完整前后体与分组依据

改前：

```swift
    private var sortedEntries: [ArchiveEntry] {
        model.entries.filter { $0.isDirectory } + model.entries.filter { !$0.isDirectory }
    }
```

改后（257–263）：

```swift
    private var sortedEntries: [ArchiveEntry] {
        var result: [ArchiveEntry] = []
        result.reserveCapacity(model.entries.count)
        for entry in model.entries where entry.isDirectory { result.append(entry) }
        for entry in model.entries where !entry.isDirectory { result.append(entry) }
        return result
    }
```

原两份filter数组再拼接改为单个预留容量的结果数组；仍两次顺序遍历，目录与非目录各组均保持model.entries原序，没有增加比较器或排序复杂度。每个条目恰进入一组，因此容量为原entries.count；没有假定原输入已目录分组，也没有对原条目去重。

完整读取`ArchiveMiniModel.reload()`（124–131）：ArchiveCore.list回调仍仅发布entries/loading/listError；`ArchiveMiniView.content`（222–255）的原错误/loading/empty分支不变，唯一sortedEntries消费者`ForEach(sortedEntries, id: \.id)`（248–250）仍将同一条目交MiniEntryRow与model.openEntry。模型的isPinned只影响窗口层级；无新增持久派生数组、缓存或失效规则。改后完整回读getter与content消费者。

### 本次实际源码差异

```diff
--- a/apps/FrsetNext/Sources/Features/Archive/UI/ArchiveBrowserWindow.swift
+++ b/apps/FrsetNext/Sources/Features/Archive/UI/ArchiveBrowserWindow.swift
@@ -352,7 +352,15 @@ public final class ArchiveBrowserModel: ObservableObject {
     // MARK: 选中
 
     public var selectedEntries: [ArchiveEntry] {
-        visibleEntries.filter { selection.contains($0.path) }
+        if searchText.isEmpty {
+            return visibleEntries.filter { selection.contains($0.path) }
+        }
+        let query = searchText
+        return entries.filter { entry in
+            selection.contains(entry.path)
+                && (showAuxiliary || !ArchiveCore.isAuxiliary(entry.path))
+                && entry.path.localizedCaseInsensitiveContains(query)
+        }
     }
 
     /// v127（ArcZip P1）：图标视图点选（⌘ 切换 / ⇧ 连选 / 普通点选）
--- a/apps/FrsetNext/Sources/Features/Archive/UI/ArchiveMiniWindow.swift
+++ b/apps/FrsetNext/Sources/Features/Archive/UI/ArchiveMiniWindow.swift
@@ -255,7 +255,11 @@ struct ArchiveMiniView: View {
     }
 
     private var sortedEntries: [ArchiveEntry] {
-        model.entries.filter { $0.isDirectory } + model.entries.filter { !$0.isDirectory }
+        var result: [ArchiveEntry] = []
+        result.reserveCapacity(model.entries.count)
+        for entry in model.entries where entry.isDirectory { result.append(entry) }
+        for entry in model.entries where !entry.isDirectory { result.append(entry) }
+        return result
     }
 
     private var footer: some View {
```

实际git diff --numstat为Browser +9/-1、Mini +5/-1，总+14/-2。源码完整体与必要消费者阅读/改后回读已完成，状态仅FIXED。原真实src.zip/parser量测9737–9830没有执行这两个UI属性，不能复用其时长或字段等价结果为本包实测；本次未制造条目或新增benchmark。原大归档搜索/选中、Mini大列表运行耗时与交互TODO保留；必要primary编译由Plato统一串行执行。两业务源码及本节读回后停写；共享原表、模块资料、索引和Git由Plato整合。本轮没有新的重计算、UI或临时产物。

## STORAGE-CONTROLS-LOCAL-SELECTION：局部复用与safeBytes删除稳定包

### 原身份、读取版及改动边界

唯一业务文件`apps/FrsetNext/Sources/Features/Monitor/Storage/StorageManagerWindow.swift`，实际文件读取版`e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56`；修改开始该文件工作区差异为空。本包以该文件版+WORKTREE标识，实际差异+6/-13。新目录Monitor/Storage及其Monitor父目录未提供额外AGENTS；沿已完整读取且未变的全局/项目规则、review-governance、kitnest-perf-lens与FastAnything方法处理，不迁移语言。

原CSV实际五个目标及本次补充删除的safeBytes完整原记录如下，保留原身份及历史阅读版；perf_issue实际为`—`，measurement为空。safeBytes原action=KEEP，本次去向明确改为REMOVE：

```json
[
  {
    "module": "Monitor",
    "file": "Features/Monitor/Storage/StorageManagerWindow.swift",
    "owner": "StorageManagerRootView",
    "kind": "var",
    "name": "selectedBytes",
    "signature": "private var selectedBytes: Int64",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "369",
    "lines": "5",
    "feature_id": "STORAGE",
    "doc_path": "docs/20-源码实现/Features/Monitor/Storage/模块说明.md",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56",
    "perf_issue": "—",
    "measurement": ""
  },
  {
    "module": "Monitor",
    "file": "Features/Monitor/Storage/StorageManagerWindow.swift",
    "owner": "StorageManagerRootView",
    "kind": "var",
    "name": "cleanableBytes",
    "signature": "private var cleanableBytes: Int64",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "376",
    "lines": "3",
    "feature_id": "STORAGE",
    "doc_path": "docs/20-源码实现/Features/Monitor/Storage/模块说明.md",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56",
    "perf_issue": "—",
    "measurement": ""
  },
  {
    "module": "Monitor",
    "file": "Features/Monitor/Storage/StorageManagerWindow.swift",
    "owner": "StorageManagerRootView",
    "kind": "var",
    "name": "header",
    "signature": "private var header: some View",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "615",
    "lines": "67",
    "feature_id": "STORAGE",
    "doc_path": "docs/20-源码实现/Features/Monitor/Storage/模块说明.md",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56",
    "perf_issue": "—",
    "measurement": ""
  },
  {
    "module": "Monitor",
    "file": "Features/Monitor/Storage/StorageManagerWindow.swift",
    "owner": "StorageManagerRootView",
    "kind": "var",
    "name": "candidateControls",
    "signature": "private var candidateControls: some View",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "713",
    "lines": "82",
    "feature_id": "STORAGE",
    "doc_path": "docs/20-源码实现/Features/Monitor/Storage/模块说明.md",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56",
    "perf_issue": "—",
    "measurement": ""
  },
  {
    "module": "Monitor",
    "file": "Features/Monitor/Storage/StorageManagerWindow.swift",
    "owner": "StorageManagerRootView",
    "kind": "var",
    "name": "agentSheet",
    "signature": "private var agentSheet: some View",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "1257",
    "lines": "60",
    "feature_id": "STORAGE",
    "doc_path": "docs/20-源码实现/Features/Monitor/Storage/模块说明.md",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56",
    "perf_issue": "—",
    "measurement": ""
  },
  {
    "module": "Monitor",
    "file": "Features/Monitor/Storage/StorageManagerWindow.swift",
    "owner": "StorageManagerRootView",
    "kind": "var",
    "name": "safeBytes",
    "signature": "private var safeBytes: Int64",
    "has_body": "1",
    "property_kind": "computed",
    "accessors": "get",
    "line": "381",
    "lines": "3",
    "complexity": "1",
    "feature_id": "STORAGE",
    "doc_path": "docs/20-源码实现/Features/Monitor/Storage/模块说明.md",
    "perf_priority": "",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56",
    "review_note": "【2026-12-01完整体交付；作者01a22d77-99cf-7f23-8955-4f751587740a；原消息411执行属性/StorageManagerWindow第2批14/28。该文件28目标已交齐；确定缺陷0，源码保留。safeBytes仅本文件定义未见使用，未当成活跃热点；候选getter已对照store.candidates的scannedAt缓存。其余性能疑项只标NEEDS_MEASUREMENT。】证据方式=CURRENT_COMPLETE_EXECUTABLE_PROPERTY_BODY；实际来源=e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56；filter safe后求和；private属性本文件除定义无消费者，未改现有清理选择逻辑，不能将它计作活跃每帧工作。\n执行线程：UI布局/主线程事件路径；getter本身不派发；频率：只读getter；量测：只读源码；原UI交互/释放量/绘制成本TODO保留。；duty_trigger=只读getter；accessors=get",
    "action": "KEEP",
    "measurement": "",
    "perf_issue": "—",
    "review2": "",
    "review3": ""
  }
]
```

| 原键 | 本轮源码结论与位置 | 状态建议 |
| --- | --- | --- |
| selectedBytes / private var selectedBytes: Int64 | 原369–373计算体移入candidateControls唯一消费点；不再保留原computed属性。当前726的selected及727–729的局部selectedBytes共用一份独立路径。局部let为一次ViewBuilder求值的临时结果，不是新stored属性或持久状态。 | 原getter以删除/迁入唯一消费者映射处理，源码问题FIXED；不得继续把旧getter当作现存体导入。 |
| candidateControls / private var candidateControls: some View | 当前702–787；数量与字节共用independentPaths，Set使用lazy.map直接生成。 | FIXED；真实布局/交互耗时TODO保留。 |
| private var cleanableBytes: Int64 | 当前370–372，源码保留，具体依据见下。 | 保留原NEEDS_MEASUREMENT，不将静态阅读登记为实测。 |
| private var header: some View | 当前604–670，源码保留，具体依据见下。 | 保留原NEEDS_MEASUREMENT，不将静态阅读登记为实测。 |
| private var agentSheet: some View | 当前1250–1309，源码保留，具体依据见下。 | 保留原NEEDS_MEASUREMENT，不将静态阅读登记为实测。 |

### 具体重复工作、生产者与消费者

原candidateControls在数量Text先调用`DiskIndexStore.independentPaths(Array(selectedPaths))`，随后selectedBytes getter再对相同selectedPaths执行一次；两条均在同一同步ViewBuilder求值中。DiskIndex.swift实际文件版`c41755c3fbe6678f7e617f0b247e62073e6d98df`，完整`static func independentPaths(_ paths: [String]) -> [String]`（1103–1114）每次重建Set、按原字典序排序、逐路径沿父目录排除重复。现在在同一HStack内只计算一次selected，数量取count、字节按同一数组原顺序reduce；每条独立路径仍按原`static func findNode(_ node: DiskNode?, path: String) -> DiskNode?`（1091–1100）查当前内存snapshot树、相同缺失值0与Int64求和。没有建立树索引或新缓存，没有改变bytes口径与父子路径语义。

原`Set(candidates.map { $0.id })`先生成完整ID数组再建Set，改为`Set(candidates.lazy.map { $0.id })`，只移除这份中间数组。CleanupCandidate.id（DiskIndex.swift:657）仍为node.path；全选/取消全选按同一Set、同一isSubset判断，按钮事件沿原selectedPaths进行union/subtract。这个集合原本就会被按钮闭包持有，本包没有增加持久派生状态。

唯一显示消费者仍为`private func bodyColumns(_ layout: StorageBodyLayout, regionHeight: CGFloat) -> some View`内candidateControls（当前483），再由`body`在isWindowVisible的GeometryReader内容内使用。选择生产者为候选行切换、详情页加入/取消选择、全选按钮；索引换代`handleIndexRevisionChange()`仍按当前树排除失效选择。局部selected/字节只参与本轮Text构造，未被移到废纸篓按钮捕获，不延长snapshot树持有。

动作时机保留：`pendingTrash = DiskIndexStore.independentPaths(Array(selectedPaths))`仍在按钮点击时执行（当前764），不是复用可能过期的显示期数组；随后confirmTrash与原alert、`selectedBytesForPending()`和`performTrash()`沿原流程。确认框按已捕获pendingTrash计算字节，与显示控件不是同一时点的重复工作，不能删除这次计算。showAgentSheet、关闭、导航和索引卸载通知完全沿原实现。

### 另外三目标为何保留

- `cleanableBytes`只在header主指标读取一次，对store.candidates的已有结果做一次node.size求和；header没有第二处同轮同口径字节汇总，不新增缓存。
- `header`显示清理候选、已索引、数据卷已用和可用四种不同口径；后两者消费已有Stored值，布局不调用refreshDiskSpace。refreshDiskSpace的文件系统读取仍在appear/激活/重新显示/索引换代事件；工具栏rescan仅由用户按钮执行。原HeaderHeightMeter与>0.5变化阈值、连续曲面几何、动效和触控板路径未调整。
- `agentSheet`显示区只调用一次`buildAgentPrompt()`。该函数中的三次candidates访问命中DiskIndexStore按scannedAt保存的既有candidateCache（930–960），不是三次树遍历；largestDirectories（964–979）已有largestDirectoryCache，snapshot.didSet（664–674）同时清两者。cache miss仅在原索引换代后必要重建，没有读取文件像素或逐项磁盘属性。`copyAgentPrompt()`在用户点击时再次构建提示词是取最新快照的独立消费，不能把显示期文字常驻或直接替代点击期内容。

五目标及必要生产者完整阅读完成；本轮确定问题是一次显示中重复的路径规范化、可移除的ID中间数组及没有消费者的private safeBytes旧属性。旧GeometryReader现场及约2GB数字不作为本包归因依据。

### selectedBytes原完整体与迁移

改前：
```swift
    private var selectedBytes: Int64 {
        DiskIndexStore.independentPaths(Array(selectedPaths)).reduce(Int64(0)) {
            $0 + (DiskIndexStore.findNode(store.snapshot?.root, path: $1)?.size ?? 0)
        }
    }
```

改后：原computed属性删除，完整求和体原样位于下列candidateControls内的局部selectedBytes。全文件直接引用核对后只剩该局部定义及其Text消费，没有遗漏调用者；原键变化由Plato生成器同步。

### candidateControls改前完整体（713–794）

```swift
    private var candidateControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("清理候选 · \(candidates.count) 项")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                // 空清单不显示全选（否则一个 0 项也会显示「取消全选」，像是已选中了东西）
                if !candidates.isEmpty {
                    let all = Set(candidates.map { $0.id })
                    Button(all.isSubset(of: selectedPaths) ? "取消全选" : "全选") {
                        if all.isSubset(of: selectedPaths) { selectedPaths.subtract(all) }
                        else { selectedPaths.formUnion(all) }
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("已选 \(DiskIndexStore.independentPaths(Array(selectedPaths)).count) 项")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .help("父目录包含的子项只计一次")
                    Spacer()
                    Text(StorageFormat.bytes(selectedBytes))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                }

                HStack(spacing: 8) {
                    // v212：不替用户做删除决策——生成提示词交给本地 Agent 判断
                    Button {
                        showAgentSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 10.5))
                            Text("让 Agent 清理")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Capsule(style: .continuous).fill(Theme.accent.opacity(0.10)))
                        .overlay(Capsule(style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.22), lineWidth: 0.8))
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(store.snapshot == nil)
                    .help("把本次扫描明细整理成提示词，复制后粘给你本地的 Agent（Codex / Claude Code 等），由它判断怎么清")

                    Button {
                        pendingTrash = DiskIndexStore.independentPaths(Array(selectedPaths))
                        confirmTrash = true
                    } label: {
                        Text("移到废纸篓")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(Capsule(style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(selectedPaths.isEmpty)
                    .opacity(selectedPaths.isEmpty ? 0.45 : 1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))

            Divider()
        }
    }
```

### candidateControls改后完整体（702–787）

```swift
    private var candidateControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("清理候选 · \(candidates.count) 项")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                // 空清单不显示全选（否则一个 0 项也会显示「取消全选」，像是已选中了东西）
                if !candidates.isEmpty {
                    let all = Set(candidates.lazy.map { $0.id })
                    Button(all.isSubset(of: selectedPaths) ? "取消全选" : "全选") {
                        if all.isSubset(of: selectedPaths) { selectedPaths.subtract(all) }
                        else { selectedPaths.formUnion(all) }
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    let selected = DiskIndexStore.independentPaths(Array(selectedPaths))
                    let selectedBytes = selected.reduce(Int64(0)) {
                        $0 + (DiskIndexStore.findNode(store.snapshot?.root, path: $1)?.size ?? 0)
                    }
                    Text("已选 \(selected.count) 项")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .help("父目录包含的子项只计一次")
                    Spacer()
                    Text(StorageFormat.bytes(selectedBytes))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                }

                HStack(spacing: 8) {
                    // v212：不替用户做删除决策——生成提示词交给本地 Agent 判断
                    Button {
                        showAgentSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 10.5))
                            Text("让 Agent 清理")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Capsule(style: .continuous).fill(Theme.accent.opacity(0.10)))
                        .overlay(Capsule(style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.22), lineWidth: 0.8))
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(store.snapshot == nil)
                    .help("把本次扫描明细整理成提示词，复制后粘给你本地的 Agent（Codex / Claude Code 等），由它判断怎么清")

                    Button {
                        pendingTrash = DiskIndexStore.independentPaths(Array(selectedPaths))
                        confirmTrash = true
                    } label: {
                        Text("移到废纸篓")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(Capsule(style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .disabled(selectedPaths.isEmpty)
                    .opacity(selectedPaths.isEmpty ? 0.45 : 1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))

            Divider()
        }
    }
```

### safeBytes：完整原键、无入口依据与REMOVE去向

本次补充只定向核对safeBytes。删除前完整标识符匹配在业务源码中仅命中StorageManagerWindow.swift声明；其他withUnsafeBytes文本不是该属性引用。同一类型为Swift `struct StorageManagerRootView: View`，属性为无`@objc`/`dynamic`/包装器标注的`private` computed getter，不具Objective-C选择子/KVC动态公开入口；没有初始化副作用或外部调用接口。原五目标和其余函数体不重读。

实际读取版仍为`e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56`+本包工作区。原CSV完整身份为module=Monitor、file=Features/Monitor/Storage/StorageManagerWindow.swift、owner=StorageManagerRootView、kind=var、name=safeBytes、signature=`private var safeBytes: Int64`、has_body=1、property_kind=computed、accessors=get、原line=381、lines=3、feature_id=STORAGE、doc_path=docs/20-源码实现/Features/Monitor/Storage/模块说明.md。删除前本包源码坐标为专属注释374、属性375–377；原文件版对应注释380、属性381–383。

删除完整原体及专属注释：
```swift
    /// 其中「确认后清理」的部分（常见缓存）
    private var safeBytes: Int64 {
        candidates.filter { $0.safe }.reduce(Int64(0)) { $0 + $1.node.size }
    }
```

改后无替代函数或状态，`cleanableBytes`结束后直接接原磁盘整体已用说明；`.safe`仍供原候选提示词/行文使用，不删除该字段或清理逻辑。全文件精确safeBytes标识符匹配结果为0。该完整原键去向REMOVE，理由为未消费private getter死代码删除；由Plato在原生成器/资料同步移除现存执行体，保留历史原键记录，不为已删除属性设置运行量测TODO。

### 实际源码差异与交付

```diff
diff --git a/apps/FrsetNext/Sources/Features/Monitor/Storage/StorageManagerWindow.swift b/apps/FrsetNext/Sources/Features/Monitor/Storage/StorageManagerWindow.swift
index df6b13be..b35080d1 100644
--- a/apps/FrsetNext/Sources/Features/Monitor/Storage/StorageManagerWindow.swift
+++ b/apps/FrsetNext/Sources/Features/Monitor/Storage/StorageManagerWindow.swift
@@ -366,22 +366,11 @@ struct StorageManagerRootView: View {
 
     private var candidates: [CleanupCandidate] { store.candidates() }
 
-    private var selectedBytes: Int64 {
-        DiskIndexStore.independentPaths(Array(selectedPaths)).reduce(Int64(0)) {
-            $0 + (DiskIndexStore.findNode(store.snapshot?.root, path: $1)?.size ?? 0)
-        }
-    }
-
     /// 全部可清理项合计（大数字主指标——用户点开面板最想知道的就是「能腾出多少」）
     private var cleanableBytes: Int64 {
         candidates.reduce(Int64(0)) { $0 + $1.node.size }
     }
 
-    /// 其中「确认后清理」的部分（常见缓存）
-    private var safeBytes: Int64 {
-        candidates.filter { $0.safe }.reduce(Int64(0)) { $0 + $1.node.size }
-    }
-
     /// 磁盘整体已用（对比索引量用：两者差额来自系统卷 / TCC 保护目录 / APFS 快照）
     /// 磁盘「已用」字节数。
     ///
@@ -718,7 +707,7 @@ struct StorageManagerRootView: View {
                 Spacer()
                 // 空清单不显示全选（否则一个 0 项也会显示「取消全选」，像是已选中了东西）
                 if !candidates.isEmpty {
-                    let all = Set(candidates.map { $0.id })
+                    let all = Set(candidates.lazy.map { $0.id })
                     Button(all.isSubset(of: selectedPaths) ? "取消全选" : "全选") {
                         if all.isSubset(of: selectedPaths) { selectedPaths.subtract(all) }
                         else { selectedPaths.formUnion(all) }
@@ -734,7 +723,11 @@ struct StorageManagerRootView: View {
             Divider()
             VStack(alignment: .leading, spacing: 8) {
                 HStack(spacing: 10) {
-                    Text("已选 \(DiskIndexStore.independentPaths(Array(selectedPaths)).count) 项")
+                    let selected = DiskIndexStore.independentPaths(Array(selectedPaths))
+                    let selectedBytes = selected.reduce(Int64(0)) {
+                        $0 + (DiskIndexStore.findNode(store.snapshot?.root, path: $1)?.size ?? 0)
+                    }
+                    Text("已选 \(selected.count) 项")
                         .font(.system(size: 11))
                         .foregroundStyle(.secondary)
                         .help("父目录包含的子项只计一次")
```

`git diff --numstat`实际输出：
```text
6	13	apps/FrsetNext/Sources/Features/Monitor/Storage/StorageManagerWindow.swift
```

前批已一次完整读回candidateControls、剩余字节getter及直接bodyColumns消费，核对selectedBytes仅局部使用；原header/agentSheet/buildAgentPrompt/copyAgentPrompt和pendingTrash确认/执行链证据继续复用。本次仅回读safeBytes删除边界及精确引用结果，不重复前五体。最终6个原键中2个FIXED/迁移、safeBytes为REMOVE、3个保留原TODO；源码不扩至其他文件，NEEDS_MEASUREMENT不整体改为VERIFIED。

本批只有轻量读改，无编译/benchmark/测试、数据构造或新计算任务；Plato当前primary编译独占槽保持。实际性能数值、真实多选/全选/确认动作与原Storage授权提示高度、曲面/回弹/触控板UI确认仍沿原模块TODO，由主协调排期。StorageManagerWindow.swift及本稳定段读回后停写，Plato唯一负责共享CSV/台账/模块文档/索引/Git与必要统一编译。

## ANNOTATE-MOSAIC-ASYNC：仅文本笔触接续后台识别（FIXED，源码稳定停写）

本包业务源码仅限 `apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift` 与同目录 `MosaicTextOnly.swift`。两个文件最终读回后已停写，可供Plato编译。状态为FIXED；首次松手实际耗时、真实文字命中、快速连续笔触与导出/关闭/换图交互待原UI与性能时段。

实际阅读工作区基点：`5ba9aaf05a1ca15dd03c81af1842f19830c0bddb` + 本包未提交差异；AnnotationEditorWindow.swift实际文件历史版为 `5b4ec5823c209339b07464da318b498018c6d850`，MosaicTextOnly.swift为 `2fa0a7558324d35b1b3058b3a70cd4cadab83337`。下表reviewed_revision为当前原CSV历史字段原值，分别保留，不把工作区基点替代原阅读版。

实际源码最终差异：AnnotationEditorWindow.swift +189/-57；MosaicTextOnly.swift +40/-30；合计+229/-87。初次停写为+218/-87，随后补全跨换图的识别任务取消身份；编译与共享资料/Git由Plato统一执行。

### 确定原因、迁移及直接消费者

原交互链为AnnotationCanvasView.mouseUp→textLines→MosaicTextOnly.textLineRects→recognize→VNImageRequestHandler.perform。原prewarm是utility GCD任务，只标识inFlightImage；缓存未完成时同步入口仍重新识别，首次松手会在主线程执行Vision。

现prewarm与画布textLines共用textLineTask：同图缓存直接返回矩形；同图在途返回同一Task；新识别由utility detached任务执行。原NSLock继续保护单图缓存和在途槽，UUID只区分这次在途发布。取消通过原VNRecognizeTextRequest.cancel传到Vision；取消或失去槽身份后不再写全局缓存。accurate、usesLanguageCorrection=false、minimumTextHeight=0.004、图像左上原点转换及行矩形计算保持。

松手先把原笔触加入annotations与撤销栈，然后异步等待同图识别；它在队列中的编辑位置已确定。完成时仅替换对应UUID，命中仍生成minX-2/maxX+2、height+6的逐行马赛克；无命中仍保留原笔触。处理中占位笔触暂不送进绘制或橡皮命中，完成后按识别结果绘制。resolveTextMosaic同步展开当前annotations、ops和redoOps，对删除索引按展开后的前缀计数，最后沿原trimOps限制撤销及整图快照数量。record/undo/redo/apply主体沿现有实现，已完整回读其栈顺序与.imageSnapshot换图入口。

换底图：image.didSet同步清本地textLineCache，并从全局单图槽移除旧图。没有已接收待识别笔触时取消旧预热；已有笔触继续以落笔时捕获的base和原标注坐标完成，不把旧图矩形装入新图本地缓存。预热、旧任务及单图缓存均不增加另一份像素副本。

清空：先取消全部待识别笔触，清任务表并取消当前识别，再清annotations/ops/redoOps；仅剩redo时也清空。已取消任务不会迟到追加。撤销/重做：占位笔触即时进栈，识别完成后展开对应历史，不把已经撤销的笔触重新追加到当前图层。

复制/保存：原`func composite() -> CGImage?`迁移为`func composite(completion: @escaping (CGImage) -> Void)`。resolvedAnnotations只捕获动作当时的annotations与其中待识别任务；等待已接收的首笔等结果后再合成，任务被清空取消则停止该次成图。关窗或底图身份改变也停止旧成图。原AnnotationCompositor.composite→roundedCorners→Watermark.applied顺序保留；圆角以动作时imageScale换算。copyTapped、saveTapped和debugCornerDemo、debugNewToolsDemo四个直接成图消费者全部迁移到completion；同步成图调用已无残留。两个排障消费者只迁移源码，本轮未执行。

关闭：windowWillClose先finishForClose。无文件来源关窗取消待识别笔触与当前识别；有sourcePath时仅继续完成关闭时已在annotations中的笔触，独立保存该快照，不再发布到已关闭画布。移除未被快照消费的任务，清单图缓存/在途槽；任务结束释放捕获的CGImage。控制器pendingHistorySaves只保存尚未完成的路径与任务，完成立即移除。相同路径重开先等待这份关闭快照再恢复，避免从旧历史条目覆盖新快照；openGeneration使打开其他图片后原重开请求失效。内存图片入口仍同步构造窗口，原复制/保存回调、文件来源和单窗口行为保留。

必要外部消费者沿原执行体证据复用：CaptureHistoryView.swift:69继续标注调用open(url:annotationState:)；CaptureHistoryStore.updateAnnotationState(path:json:)在原私有queue.async写SQLite；ScreenshotManager.swift:1126/1562/1568、CaptureActionChain.swift:138、PinWindow.swift:1454、CaptureModule.swift:110沿原open(image:)/open(url:)/openLatest入口。AnnotationEditorWindow.init只构造一个AnnotationCanvasView。CaptureModule.swift的FRSET_MOSAIC_PROBE仍是唯一同步textLineRects排障消费者，本包保留该公开同步方法；交互画布已不消费它。

### 原表完整身份（25项，含必要未改消费者；不重复计审阅键）

```json
[
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "var",
    "name": "image",
    "signature": "var image: CGImage",
    "has_body": "1",
    "property_kind": "observed",
    "line": "13",
    "lines": "6",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "eee3a91d125d7ecda415a754ddce778ff9f97b37"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "var",
    "name": "textLineCache",
    "signature": "private var textLineCache: [CGRect]?",
    "has_body": "0",
    "property_kind": "stored",
    "line": "90",
    "lines": "0",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "0f00f957bfc80946ee0516fb2d7412295f0f78fa"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "init",
    "name": "init",
    "signature": "init(image: CGImage)",
    "has_body": "1",
    "property_kind": "",
    "line": "109",
    "lines": "11",
    "review_status": "FIXED",
    "reviewed_revision": "c7e2f9e0+wt"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "deinit",
    "name": "deinit",
    "signature": "deinit",
    "has_body": "1",
    "property_kind": "",
    "line": "121",
    "lines": "1",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "9e6ee8b5+wt"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "func",
    "name": "draw",
    "signature": "override func draw(_ dirtyRect: NSRect)",
    "has_body": "1",
    "property_kind": "",
    "line": "191",
    "lines": "214",
    "review_status": "FIXED",
    "reviewed_revision": "20261126"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "func",
    "name": "mouseUp",
    "signature": "override func mouseUp(with event: NSEvent)",
    "has_body": "1",
    "property_kind": "",
    "line": "654",
    "lines": "90",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "func",
    "name": "textLines",
    "signature": "private func textLines() -> [CGRect]",
    "has_body": "1",
    "property_kind": "",
    "line": "751",
    "lines": "7",
    "review_status": "NEEDS_MEASUREMENT",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "func",
    "name": "eraseAt",
    "signature": "private func eraseAt(_ ip: CGPoint)",
    "has_body": "1",
    "property_kind": "",
    "line": "883",
    "lines": "7",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "func",
    "name": "clear",
    "signature": "func clear()",
    "has_body": "1",
    "property_kind": "",
    "line": "1485",
    "lines": "10",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationCanvasView",
    "kind": "func",
    "name": "composite",
    "signature": "func composite() -> CGImage?",
    "has_body": "1",
    "property_kind": "",
    "line": "1497",
    "lines": "14",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorWindow",
    "kind": "init",
    "name": "init",
    "signature": "init(image: CGImage)",
    "has_body": "1",
    "property_kind": "",
    "line": "1714",
    "lines": "80",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorWindow",
    "kind": "func",
    "name": "copyTapped",
    "signature": "@objc private func copyTapped()",
    "has_body": "1",
    "property_kind": "",
    "line": "1941",
    "lines": "4",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorWindow",
    "kind": "func",
    "name": "saveTapped",
    "signature": "@objc private func saveTapped()",
    "has_body": "1",
    "property_kind": "",
    "line": "1946",
    "lines": "4",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "init",
    "name": "init",
    "signature": "private override init()",
    "has_body": "1",
    "property_kind": "",
    "line": "2005",
    "lines": "1",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "func",
    "name": "open",
    "signature": "public func open(url: URL)",
    "has_body": "1",
    "property_kind": "",
    "line": "2015",
    "lines": "3",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "func",
    "name": "open",
    "signature": "public func open(url: URL, annotationState: String)",
    "has_body": "1",
    "property_kind": "",
    "line": "2021",
    "lines": "12",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "func",
    "name": "debugCornerDemo",
    "signature": "public func debugCornerDemo()",
    "has_body": "1",
    "property_kind": "",
    "line": "2036",
    "lines": "25",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "func",
    "name": "debugNewToolsDemo",
    "signature": "public func debugNewToolsDemo()",
    "has_body": "1",
    "property_kind": "",
    "line": "2064",
    "lines": "37",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "func",
    "name": "open",
    "signature": "public func open(image: CGImage, tool: AnnotationTool? = nil)",
    "has_body": "1",
    "property_kind": "",
    "line": "2145",
    "lines": "39",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/AnnotationEditorWindow.swift",
    "owner": "AnnotationEditorController",
    "kind": "func",
    "name": "windowWillClose",
    "signature": "public func windowWillClose(_ notification: Notification)",
    "has_body": "1",
    "property_kind": "",
    "line": "2185",
    "lines": "12",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "70030300"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/MosaicTextOnly.swift",
    "owner": "MosaicTextOnly",
    "kind": "func",
    "name": "textLineRects",
    "signature": "public static func textLineRects(in image: CGImage) -> [CGRect]",
    "has_body": "1",
    "property_kind": "",
    "line": "32",
    "lines": "6",
    "review_status": "FIXED",
    "reviewed_revision": "20261126"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/MosaicTextOnly.swift",
    "owner": "MosaicTextOnly",
    "kind": "func",
    "name": "prewarm",
    "signature": "public static func prewarm(in image: CGImage)",
    "has_body": "1",
    "property_kind": "",
    "line": "44",
    "lines": "18",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "c7e2f9e0+wt"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/MosaicTextOnly.swift",
    "owner": "MosaicTextOnly",
    "kind": "func",
    "name": "clearCache",
    "signature": "static func clearCache(for image: CGImage)",
    "has_body": "1",
    "property_kind": "",
    "line": "63",
    "lines": "9",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "9e6ee8b5+wt"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/MosaicTextOnly.swift",
    "owner": "MosaicTextOnly",
    "kind": "func",
    "name": "recognize",
    "signature": "private static func recognize(in image: CGImage) -> [CGRect]",
    "has_body": "1",
    "property_kind": "",
    "line": "74",
    "lines": "23",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "c7e2f9e0+wt"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/Annotation/MosaicTextOnly.swift",
    "owner": "MosaicTextOnly",
    "kind": "var",
    "name": "inFlightImage",
    "signature": "private static var inFlightImage: CGImage?",
    "has_body": "0",
    "property_kind": "stored",
    "line": "107",
    "lines": "0",
    "review_status": "REVIEWED_OK",
    "reviewed_revision": "2fa0a7558324d35b1b3058b3a70cd4cadab83337"
  }
]
```

### 签名/声明迁移及新增项

- AnnotationCanvasView / func / textLines：`private func textLines() -> [CGRect]` → `private func textLines() -> (id: UUID, task: Task<[CGRect], Never>)`。
- AnnotationCanvasView / func / composite：`func composite() -> CGImage?` → `func composite(completion: @escaping (CGImage) -> Void)`。
- MosaicTextOnly / func / clearCache：`static func clearCache(for image: CGImage)` → `static func clearCache(for image: CGImage, keeping recognitionIDs: Set<UUID> = [])`。
- MosaicTextOnly / func / recognize：`private static func recognize(in image: CGImage) -> [CGRect]` → `private static func recognize(in image: CGImage, request: VNRecognizeTextRequest = VNRecognizeTextRequest()) -> [CGRect]`。
- MosaicTextOnly / var / inFlightImage：旧`private static var inFlightImage: CGImage?`由`private static var inFlight: (image: CGImage, id: UUID, task: Task<[CGRect], Never>)?`替换；同一槽同时保存原图、识别任务及本次发布身份，供预热/首笔复用与取消，不新增第二份图片缓存。原inFlightImage身份由Plato按正式生成器处理去向。
- 新增AnnotationCanvasView私有任务表`private var textMosaicTasks: [UUID: (recognitionID: UUID, recognition: Task<[CGRect], Never>, task: Task<[Annotation], Never>)] = [:]`：笔触ID关联识别身份、原识别任务及待完成结果，用于原位替换、导出等待和清空取消；`private var isClosing = false`：窗口关闭后禁止迟到任务改画布或成图。
- 新增AnnotationCanvasView方法`private func resolveTextMosaic(_ id: UUID, with result: [Annotation])`、`@discardableResult private func resolvedAnnotations(completion: @escaping ([Annotation]?) -> Void) -> Task<[Annotation]?, Never>`、`@discardableResult func finishForClose(save: (([Annotation]) -> Void)?) -> Task<[Annotation]?, Never>`。
- 新增AnnotationEditorController私有属性`private var pendingHistorySaves: [String: (id: UUID, task: Task<[Annotation]?, Never>)] = [:]`：仅在关闭快照尚未完成时按路径保存任务，同源重开等待此结果、结束移除；`private var openGeneration = 0`：新开图片使旧异步重开请求失效。
- 新增MosaicTextOnly方法`static func textLineTask(in image: CGImage) -> (id: UUID, task: Task<[CGRect], Never>)`、`private static func finish(_ rects: [CGRect], for image: CGImage, id: UUID)`。

以上新增身份是实际源码声明，正式CSV新键由Plato生成，不猜原表没有的行号或历史阅读版。

### 受影响完整函数/属性前后体

下列前后体与完整差异保留初次停写阶段；最终取消身份补全及两primary结果见本节末尾交付实录，现行签名采用上节最终声明。

#### AnnotationEditorWindow.swift / image

before（原文件第13行起）：

```swift
    var image: CGImage {
        didSet {
            // 2026-11-30：抹除及撤销会替换底图，旧图的全局识别缓存随替换释放。
            if image !== oldValue { MosaicTextOnly.clearCache(for: oldValue) }
        }
    }
```

after（本包文件第13行起）：

```swift
    var image: CGImage {
        didSet {
            // 2026-11-30：抹除及撤销会替换底图，旧图的全局识别缓存随替换释放。
            if image !== oldValue {
                MosaicTextOnly.clearCache(for: oldValue, cancelInFlight: textMosaicTasks.isEmpty)
            }
            textLineCache = nil
        }
    }
```

#### AnnotationEditorWindow.swift / canvas_init_deinit

before（原文件第109行起）：

```swift
    init(image: CGImage) {
        // CGImageSourceCreateImageAtIndex 产出的图像是**惰性解码**的：每次 draw 都可能重新解码。
        // 编辑器每帧都要画底图（光标环/笔触都触发重绘），惰性解码会让「移动橡皮擦」直接卡死。
        // 进编辑器时一次性解成设备 RGB 位图，后续每帧只做贴图。
        self.image = Self.decoded(image)
        // 仅文本模式启用时才预热，普通标注不加载 Vision 文本模型。
        // textLines() 保留首次使用时的同步识别，预热未完成也能取得结果。
        if MosaicTextOnly.isEnabled { MosaicTextOnly.prewarm(in: self.image) }
        super.init(frame: .zero)
        wantsLayer = true
    }

    deinit { MosaicTextOnly.clearCache(for: image) }
```

after（本包文件第115行起）：

```swift
    init(image: CGImage) {
        // CGImageSourceCreateImageAtIndex 产出的图像是**惰性解码**的：每次 draw 都可能重新解码。
        // 编辑器每帧都要画底图（光标环/笔触都触发重绘），惰性解码会让「移动橡皮擦」直接卡死。
        // 进编辑器时一次性解成设备 RGB 位图，后续每帧只做贴图。
        self.image = Self.decoded(image)
        // 仅文本模式启用时才预热，普通标注不加载 Vision 文本模型。
        // 松手时接续同一任务；不在主线程等待 Vision。
        if MosaicTextOnly.isEnabled { MosaicTextOnly.prewarm(in: self.image) }
        super.init(frame: .zero)
        wantsLayer = true
    }

    deinit {
        for task in textMosaicTasks.values { task.cancel() }
        MosaicTextOnly.clearCache(for: image, cancelInFlight: true)
    }
```

#### AnnotationEditorWindow.swift / clear_composite

before（原文件第1485行起）：

```swift
    func clear() {
        guard !annotations.isEmpty || canUndo else { return }
        annotations.removeAll()
        ops.removeAll()
        redoOps.removeAll()
        if selectedTextID != nil { selectText(nil) }
        if selectedShapeID != nil { selectShape(nil) }
        needsDisplay = true
        onChange?()
    }

    /// 合成结果（无标注则返回原图）；设了圆角就再切一次圆角
    func composite() -> CGImage? {
        guard let base = AnnotationCompositor.composite(base: image, annotations: annotations) else {
            return nil
        }
        let rounded: CGImage
        if cornerRadius > 0 {
            let scale = max(imageScale, 0.0001)
            rounded = AnnotationCompositor.roundedCorners(base, radius: cornerRadius / scale) ?? base
        } else {
            rounded = base
        }
        // v220：水印只在导出时盖上去，编辑预览不受影响
        return Watermark.applied(to: rounded)
    }
```

after（本包文件第1580行起）：

```swift
    func clear() {
        for task in textMosaicTasks.values { task.cancel() }
        textMosaicTasks.removeAll()
        MosaicTextOnly.clearCache(for: image, cancelInFlight: true)
        guard !annotations.isEmpty || canUndo || canRedo else { return }
        annotations.removeAll()
        ops.removeAll()
        redoOps.removeAll()
        if selectedTextID != nil { selectText(nil) }
        if selectedShapeID != nil { selectShape(nil) }
        needsDisplay = true
        onChange?()
    }

    /// 合成结果（无标注则返回原图）；设了圆角就再切一次圆角
    func composite(completion: @escaping (CGImage) -> Void) {
        let source = image
        let radius = cornerRadius / max(imageScale, 0.0001)
        resolvedAnnotations { [weak self] annotations in
            guard let self, !self.isClosing, self.image === source, let annotations,
                  let base = AnnotationCompositor.composite(base: source, annotations: annotations) else { return }
            let rounded = radius > 0 ? AnnotationCompositor.roundedCorners(base, radius: radius) ?? base : base
            // v220：水印只在导出时盖上去，编辑预览不受影响
            completion(Watermark.applied(to: rounded))
        }
    }
```

#### AnnotationEditorWindow.swift / copyTapped_saveTapped

before（原文件第1941行起）：

```swift
    @objc private func copyTapped() {
        guard let image = canvas.composite() else { return }
        onCopy?(image)
    }

    @objc private func saveTapped() {
        guard let image = canvas.composite() else { return }
        onSave?(image)
    }
```

after（本包文件第2036行起）：

```swift
    @objc private func copyTapped() {
        canvas.composite { [weak self] image in self?.onCopy?(image) }
    }

    @objc private func saveTapped() {
        canvas.composite { [weak self] image in self?.onSave?(image) }
    }
```

#### AnnotationEditorWindow.swift / controller_open_url

before（原文件第1998行起）：

```swift
public final class AnnotationEditorController: NSObject, NSWindowDelegate {
    public static let shared = AnnotationEditorController()

    private var window: AnnotationEditorWindow?
    /// v130（SnowShot 对齐）②：当前编辑图的来源路径（关闭时把未完成标注快照写回截图历史）
    private var sourcePath: String?

    private override init() { super.init() }

    /// 打开最近一张截图；没有则返回 false（由调用方决定是否弹文件选择）
    @discardableResult
    public func openLatest() -> Bool {
        guard let first = ScreenshotManager.shared.recent.first else { return false }
        open(url: first.url)
        return true
    }

    public func open(url: URL) {
        open(url: url, annotationState: "")
    }

    /// v130②：打开图片并恢复未完成标注（历史窗「继续标注」入口）。
    /// `annotationState` 为历史库 annotation_state 列的 JSON；空串 = 无快照。
    public func open(url: URL, annotationState: String) {
        guard let image = ImageProcessor.cgImage(from: url) else {
            Log.warn("Capture", "标注：无法读取图片 \(url.lastPathComponent)")
            return
        }
        open(image: image)
        sourcePath = url.path
        if let restored = AnnotationStateSnapshot.decode(annotationState), !restored.isEmpty {
            window?.canvas.restore(annotations: restored)
            Log.info("Capture", "标注：已恢复未完成标注 \(restored.count) 条")
        }
    }
```

after（本包文件第2091行起）：

```swift
public final class AnnotationEditorController: NSObject, NSWindowDelegate {
    public static let shared = AnnotationEditorController()

    private var window: AnnotationEditorWindow?
    /// v130（SnowShot 对齐）②：当前编辑图的来源路径（关闭时把未完成标注快照写回截图历史）
    private var sourcePath: String?
    /// 只持有尚未落库的关闭快照；同源重开接续它，完成后立即移除。
    private var pendingHistorySaves: [String: (id: UUID, task: Task<[Annotation]?, Never>)] = [:]
    private var openGeneration = 0

    private override init() { super.init() }

    /// 打开最近一张截图；没有则返回 false（由调用方决定是否弹文件选择）
    @discardableResult
    public func openLatest() -> Bool {
        guard let first = ScreenshotManager.shared.recent.first else { return false }
        open(url: first.url)
        return true
    }

    public func open(url: URL) {
        open(url: url, annotationState: "")
    }

    /// v130②：打开图片并恢复未完成标注（历史窗「继续标注」入口）。
    /// `annotationState` 为历史库 annotation_state 列的 JSON；空串 = 无快照。
    public func open(url: URL, annotationState: String) {
        guard let image = ImageProcessor.cgImage(from: url) else {
            Log.warn("Capture", "标注：无法读取图片 \(url.lastPathComponent)")
            return
        }
        window?.close()
        openGeneration &+= 1
        let generation = openGeneration
        let present: ([Annotation]?) -> Void = { [weak self] restored in
            guard let self, self.openGeneration == generation else { return }
            self.open(image: image)
            self.sourcePath = url.path
            if let restored, !restored.isEmpty {
                self.window?.canvas.restore(annotations: restored)
                Log.info("Capture", "标注：已恢复未完成标注 \(restored.count) 条")
            }
        }
        if let pending = pendingHistorySaves[url.path]?.task {
            Task { @MainActor in present(await pending.value) }
        } else {
            present(AnnotationStateSnapshot.decode(annotationState))
        }
    }
```

#### AnnotationEditorWindow.swift / mouseUp_textLines_helpers

before（原文件第654行起）：

```swift
    override func mouseUp(with event: NSEvent) {
        updateCursor(imagePoint(convert(event.locationInWindow, from: nil)))
        if let old = shapeDragOld {
            defer { shapeDragOld = nil; shapeEndpoint = nil; dragStart = nil }
            if let updated = selectedShape, updated != old {
                record(.modify(old: old, new: updated), coalescing: false)
                onShapeSelectionChange?(updated)
            }
            return
        }
        if tool == .eraser {
            isErasing = false
            return
        }
        if tool == .removal {
            defer { removalStroke = nil; needsDisplay = true }
            guard var stroke = removalStroke, !stroke.isEmpty else { return }
            let ip = imagePoint(convert(event.locationInWindow, from: nil))
            stroke.append(ip)
            applyRemoval(stroke: stroke)
            return
        }
        // 文字：拖动/缩放结束
        if tool == .text {
            defer {
                textDragOld = nil; textDragAnchor = nil; textDragMoved = false; dragStart = nil
                activeHandle = nil; handleDragStart = nil; handleStartCenter = nil
            }
            // 控制点缩放：每档都已进撤销栈（连续操作会合并），这里只同步工具条
            if activeHandle != nil {
                onTextSelectionChange?(selectedText)
                return
            }
            guard textDragMoved, let old = textDragOld,
                  let updated = annotations.first(where: { $0.id == old.id }) else { return }
            // 2026-11-26 修复：拖动收尾单独成条、并作为合并屏障（与形状拖动 L605 一致），
            // 免得紧随其后的滑杆/取色改动被并进这一条，一次 ⌘Z 回退两步
            record(.modify(old: old, new: updated), coalescing: false)
            onTextSelectionChange?(updated)
            return
        }
        defer { dragStart = nil; draft = nil; needsDisplay = true }
        guard let start = dragStart else { return }
        let ip = imagePoint(convert(event.locationInWindow, from: nil))
        let finished: Annotation?
        if tool == .pen || tool == .highlighter || tool.isBrush {
            var a = draft ?? Annotation(tool: tool, points: [start],
                                        colorHex: AnnotationCompositor.hex(of: color),
                                        lineWidth: strokeWidth(for: tool),
                                        blockSize: mosaicBlock)
            a.points.append(ip)
            finished = a
        } else {
            finished = Annotation(tool: tool, points: [start, ip],
                                  colorHex: AnnotationCompositor.hex(of: color),
                                  lineWidth: strokeWidth(for: tool), shapeStyle: shapeStyle)
        }
        // v264：仅文本马赛克 —— 笔触只用来指定范围，实际糊的是与之相交的文本行
        if let a = finished, a.tool == .mosaic, MosaicTextOnly.isEnabled {
            let lines = textLines()
            let hits = lines.filter {
                MosaicTextOnly.stroke(a.points, hits: $0, radius: a.lineWidth / 2)
            }
            if !hits.isEmpty {
                for rect in hits {
                    let line = Annotation(tool: .mosaic,
                                          points: [CGPoint(x: rect.minX - 2, y: rect.midY),
                                                   CGPoint(x: rect.maxX + 2, y: rect.midY)],
                                          colorHex: a.colorHex,
                                          lineWidth: rect.height + 6,
                                          blockSize: a.blockSize)
                    annotations.append(line)
                    record(.annotation(line))
                }
                onChange?()
                Log.info("Capture", "仅文本马赛克：命中 \(hits.count) 行（共 \(lines.count) 行文本）")
                return
            }
            Log.info("Capture", "仅文本马赛克：笔触未碰到文本行，按普通马赛克处理")
        }
        if let a = finished, isValid(a) {
            annotations.append(a)
            record(.annotation(a))
            if a.tool == .line || a.tool == .rectangle || a.tool == .ellipse { selectShape(a) }
            onChange?()
            if a.tool == .mosaic {
                Log.info("Capture", "马赛克笔触：\(a.points.count) 点，直径 \(Int(a.lineWidth))px，块 \(Int(a.blockSize))px")
            }
        }
    }

    // MARK: 物体抹除（eSearch removeObj 对齐）

    /// 抹除笔刷半径（细/中/粗 → 16/32/64 直径）
    var brushRadius: CGFloat { max(8, brushWidth) / 2 }

    /// v264：文本行矩形（懒识别 + 缓存；同一次编辑里反复刷不会重跑 Vision）
    private func textLines() -> [CGRect] {
        if let cache = textLineCache { return cache }
        let lines = MosaicTextOnly.textLineRects(in: image)
        textLineCache = lines
        Log.info("Capture", "仅文本马赛克：识别到 \(lines.count) 行文本")
        return lines
    }
```

after（本包文件第664行起）：

```swift
    override func mouseUp(with event: NSEvent) {
        updateCursor(imagePoint(convert(event.locationInWindow, from: nil)))
        if let old = shapeDragOld {
            defer { shapeDragOld = nil; shapeEndpoint = nil; dragStart = nil }
            if let updated = selectedShape, updated != old {
                record(.modify(old: old, new: updated), coalescing: false)
                onShapeSelectionChange?(updated)
            }
            return
        }
        if tool == .eraser {
            isErasing = false
            return
        }
        if tool == .removal {
            defer { removalStroke = nil; needsDisplay = true }
            guard var stroke = removalStroke, !stroke.isEmpty else { return }
            let ip = imagePoint(convert(event.locationInWindow, from: nil))
            stroke.append(ip)
            applyRemoval(stroke: stroke)
            return
        }
        // 文字：拖动/缩放结束
        if tool == .text {
            defer {
                textDragOld = nil; textDragAnchor = nil; textDragMoved = false; dragStart = nil
                activeHandle = nil; handleDragStart = nil; handleStartCenter = nil
            }
            // 控制点缩放：每档都已进撤销栈（连续操作会合并），这里只同步工具条
            if activeHandle != nil {
                onTextSelectionChange?(selectedText)
                return
            }
            guard textDragMoved, let old = textDragOld,
                  let updated = annotations.first(where: { $0.id == old.id }) else { return }
            // 2026-11-26 修复：拖动收尾单独成条、并作为合并屏障（与形状拖动 L605 一致），
            // 免得紧随其后的滑杆/取色改动被并进这一条，一次 ⌘Z 回退两步
            record(.modify(old: old, new: updated), coalescing: false)
            onTextSelectionChange?(updated)
            return
        }
        defer { dragStart = nil; draft = nil; needsDisplay = true }
        guard let start = dragStart else { return }
        let ip = imagePoint(convert(event.locationInWindow, from: nil))
        let finished: Annotation?
        if tool == .pen || tool == .highlighter || tool.isBrush {
            var a = draft ?? Annotation(tool: tool, points: [start],
                                        colorHex: AnnotationCompositor.hex(of: color),
                                        lineWidth: strokeWidth(for: tool),
                                        blockSize: mosaicBlock)
            a.points.append(ip)
            finished = a
        } else {
            finished = Annotation(tool: tool, points: [start, ip],
                                  colorHex: AnnotationCompositor.hex(of: color),
                                  lineWidth: strokeWidth(for: tool), shapeStyle: shapeStyle)
        }
        // v264：仅文本马赛克 —— 笔触只用来指定范围，实际糊的是与之相交的文本行
        if let a = finished, a.tool == .mosaic, MosaicTextOnly.isEnabled {
            let base = image
            let recognition = textLines()
            textMosaicTasks[a.id] = Task { @MainActor [weak self] in
                let lines = await recognition.value
                guard !Task.isCancelled else { return [] }
                let hits = lines.filter {
                    MosaicTextOnly.stroke(a.points, hits: $0, radius: a.lineWidth / 2)
                }
                let result = hits.isEmpty ? [a] : hits.map { rect in
                    Annotation(tool: .mosaic,
                               points: [CGPoint(x: rect.minX - 2, y: rect.midY),
                                        CGPoint(x: rect.maxX + 2, y: rect.midY)],
                               colorHex: a.colorHex, lineWidth: rect.height + 6,
                               blockSize: a.blockSize)
                }
                if let self, !self.isClosing, self.textMosaicTasks[a.id] != nil {
                    if self.image === base { self.textLineCache = lines }
                    self.resolveTextMosaic(a.id, with: result)
                    self.textMosaicTasks[a.id] = nil
                    self.needsDisplay = true
                    self.onChange?()
                }
                if hits.isEmpty {
                    Log.info("Capture", "仅文本马赛克：笔触未碰到文本行，按普通马赛克处理")
                } else {
                    Log.info("Capture", "仅文本马赛克：命中 \(hits.count) 行（共 \(lines.count) 行文本）")
                }
                return result
            }
            annotations.append(a)
            record(.annotation(a))
            return
        }
        if let a = finished, isValid(a) {
            annotations.append(a)
            record(.annotation(a))
            if a.tool == .line || a.tool == .rectangle || a.tool == .ellipse { selectShape(a) }
            onChange?()
            if a.tool == .mosaic {
                Log.info("Capture", "马赛克笔触：\(a.points.count) 点，直径 \(Int(a.lineWidth))px，块 \(Int(a.blockSize))px")
            }
        }
    }

    // MARK: 物体抹除（eSearch removeObj 对齐）

    /// 抹除笔刷半径（细/中/粗 → 16/32/64 直径）
    var brushRadius: CGFloat { max(8, brushWidth) / 2 }

    /// v264：文本行矩形（懒识别 + 缓存；同一次编辑里反复刷不会重跑 Vision）
    private func textLines() -> Task<[CGRect], Never> {
        if let cache = textLineCache { return Task { cache } }
        return MosaicTextOnly.textLineTask(in: image)
    }

    /// 把占位笔触及两侧历史展开为原文本行操作，保留图层顺序和逐行撤销。
    private func resolveTextMosaic(_ id: UUID, with result: [Annotation]) {
        func expand(_ a: Annotation) -> [Annotation] { a.id == id ? result : [a] }
        func rewrite(_ op: EditOp, before state: [Annotation]) -> [EditOp] {
            switch op {
            case .annotation(let a):
                return expand(a).map { .annotation($0) }
            case .remove(let a, let index):
                let adjusted = state.prefix(index).reduce(0) { $0 + expand($1).count }
                return expand(a).map { .remove($0, index: adjusted) }
            default:
                return [op]
            }
        }
        var state = annotations
        var rewritten: [[EditOp]] = []
        for op in ops.reversed() {
            switch op {
            case .annotation(let a): state.removeAll { $0.id == a.id }
            case .remove(let a, let index): state.insert(a, at: index)
            case .modify(let old, _):
                if let index = state.firstIndex(where: { $0.id == old.id }) { state[index] = old }
            case .imageSnapshot: break
            }
            rewritten.append(rewrite(op, before: state))
        }
        ops = rewritten.reversed().flatMap { $0 }
        state = annotations
        rewritten.removeAll(keepingCapacity: true)
        for op in redoOps.reversed() {
            rewritten.append(rewrite(op, before: state))
            switch op {
            case .annotation(let a): state.append(a)
            case .remove(let a, _): state.removeAll { $0.id == a.id }
            case .modify(_, let new):
                if let index = state.firstIndex(where: { $0.id == new.id }) { state[index] = new }
            case .imageSnapshot: break
            }
        }
        redoOps = Array(rewritten.flatMap { $0 }.reversed())
        annotations = annotations.flatMap(expand)
        trimOps()
    }

    /// 只等待本次动作已经接收的笔触，后续编辑不进入这份快照。
    @discardableResult
    private func resolvedAnnotations(completion: @escaping ([Annotation]?) -> Void) -> Task<[Annotation]?, Never> {
        let snapshot = annotations
        let pending = textMosaicTasks.filter { id, _ in snapshot.contains { $0.id == id } }
        return Task { @MainActor in
            var resolved = snapshot
            for (id, task) in pending {
                let result = await task.value
                guard !task.isCancelled else { completion(nil); return nil }
                resolved = resolved.flatMap { $0.id == id ? result : [$0] }
            }
            completion(resolved)
            return resolved
        }
    }

    @discardableResult
    func finishForClose(save: (([Annotation]) -> Void)?) -> Task<[Annotation]?, Never> {
        isClosing = true
        let snapshot = resolvedAnnotations { if let annotations = $0 { save?(annotations) } }
        let hasPending = annotations.contains { textMosaicTasks[$0.id] != nil }
        for (id, task) in textMosaicTasks where save == nil || !annotations.contains(where: { $0.id == id }) {
            task.cancel()
        }
        textMosaicTasks.removeAll()
        MosaicTextOnly.clearCache(for: image, cancelInFlight: save == nil || !hasPending)
        return snapshot
    }
```

#### AnnotationEditorWindow.swift / eraseAt

before（原文件第883行起）：

```swift
    private func eraseAt(_ ip: CGPoint) {
        guard let index = annotations.lastIndex(where: { hitTest($0, at: ip) }) else { return }
        let victim = annotations.remove(at: index)
        record(.remove(victim, index: index))
        needsDisplay = true
        onChange?()
    }
```

after（本包文件第976行起）：

```swift
    private func eraseAt(_ ip: CGPoint) {
        guard let index = annotations.lastIndex(where: {
            textMosaicTasks[$0.id] == nil && hitTest($0, at: ip)
        }) else { return }
        let victim = annotations.remove(at: index)
        record(.remove(victim, index: index))
        needsDisplay = true
        onChange?()
    }
```

#### MosaicTextOnly.swift / MosaicTextOnly_task_cache_recognize

before（原文件第32行起）：

```swift
    public static func textLineRects(in image: CGImage) -> [CGRect] {
        if let cached = cachedRects(for: image) { return cached }
        let rects = recognize(in: image)
        store(rects, for: image)
        return rects
    }

    /// 后台预热识别（**不阻塞调用线程**）。建议在图像载入后立刻调用。
    ///
    /// 同一张图只会真正跑一次：命中缓存或已有任务在跑时直接返回。
    /// 注意：预热尚未完成时若 `textLineRects` 被同步调用，会再识别一次（不在这里
    /// 阻塞等待——主线程上的等待比多跑一遍 Vision 更难接受）。
    public static func prewarm(in image: CGImage) {
        cacheLock.lock()
        let done = cachedImage === image
        let running = inFlightImage === image
        if !done && !running { inFlightImage = image }
        cacheLock.unlock()
        guard !done, !running else { return }
        DispatchQueue.global(qos: .utility).async {
            let rects = recognize(in: image)
            cacheLock.lock()
            if inFlightImage === image {
                cachedImage = image
                cachedLineRects = rects
                inFlightImage = nil
            }
            cacheLock.unlock()
        }
    }

    static func clearCache(for image: CGImage) {
        cacheLock.lock()
        if cachedImage === image {
            cachedImage = nil
            cachedLineRects = []
        }
        if inFlightImage === image { inFlightImage = nil }
        cacheLock.unlock()
    }

    /// 实际识别（可能在任意线程调用）
    private static func recognize(in image: CGImage) -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.warn("Capture", "仅文本马赛克：文本检测失败 \(error.localizedDescription)")
            return []
        }
        guard let observations = request.results else { return [] }
        let W = CGFloat(image.width), H = CGFloat(image.height)
        return observations.compactMap { obs in
            let box = obs.boundingBox          // 归一化，左下原点
            guard box.width > 0, box.height > 0 else { return nil }
            return CGRect(x: box.minX * W,
                          y: (1 - box.maxY) * H,
                          width: box.width * W,
                          height: box.height * H)
        }
    }

    // MARK: 识别结果缓存（2026-11-26 修复）
    //
    // 只缓存**最后一张**图像：条目里存的是强引用，被缓存图像不会释放，
    // 因此 `===` 身份比较是可靠的（不会出现 ObjectIdentifier 复用导致串图），
    // 内存上也只多留一张图。

    private static let cacheLock = NSLock()
    private static var cachedImage: CGImage?
    private static var cachedLineRects: [CGRect] = []
    private static var inFlightImage: CGImage?

    private static func cachedRects(for image: CGImage) -> [CGRect]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard cachedImage === image else { return nil }
        return cachedLineRects
    }

    private static func store(_ rects: [CGRect], for image: CGImage) {
        cacheLock.lock()
        cachedImage = image
        cachedLineRects = rects
        cacheLock.unlock()
    }
```

after（本包文件第27行起）：

```swift
    public static func textLineRects(in image: CGImage) -> [CGRect] {
        if let cached = cachedRects(for: image) { return cached }
        let rects = recognize(in: image)
        store(rects, for: image)
        return rects
    }

    /// 后台预热与画布落笔共用同一图片的识别任务。
    public static func prewarm(in image: CGImage) {
        _ = textLineTask(in: image)
    }

    static func textLineTask(in image: CGImage) -> Task<[CGRect], Never> {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cachedImage === image {
            let rects = cachedLineRects
            return Task { rects }
        }
        if let inFlight, inFlight.image === image { return inFlight.task }
        let id = UUID()
        let request = VNRecognizeTextRequest()
        let task = Task.detached(priority: .utility) {
            await withTaskCancellationHandler {
                guard !Task.isCancelled else { return [CGRect]() }
                let rects = recognize(in: image, request: request)
                if !Task.isCancelled { finish(rects, for: image, id: id) }
                return rects
            } onCancel: {
                request.cancel()
            }
        }
        inFlight = (image, id, task)
        return task
    }

    static func clearCache(for image: CGImage, cancelInFlight: Bool = false) {
        cacheLock.lock()
        if cachedImage === image {
            cachedImage = nil
            cachedLineRects = []
        }
        let task = inFlight?.image === image ? inFlight?.task : nil
        if task != nil { inFlight = nil }
        cacheLock.unlock()
        if cancelInFlight { task?.cancel() }
    }

    private static func finish(_ rects: [CGRect], for image: CGImage, id: UUID) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard inFlight?.id == id else { return }
        cachedImage = image
        cachedLineRects = rects
        inFlight = nil
    }

    /// 实际识别（可能在任意线程调用）
    private static func recognize(in image: CGImage, request: VNRecognizeTextRequest = VNRecognizeTextRequest()) -> [CGRect] {
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            Log.warn("Capture", "仅文本马赛克：文本检测失败 \(error.localizedDescription)")
            return []
        }
        guard let observations = request.results else { return [] }
        let W = CGFloat(image.width), H = CGFloat(image.height)
        return observations.compactMap { obs in
            let box = obs.boundingBox          // 归一化，左下原点
            guard box.width > 0, box.height > 0 else { return nil }
            return CGRect(x: box.minX * W,
                          y: (1 - box.maxY) * H,
                          width: box.width * W,
                          height: box.height * H)
        }
    }

    // MARK: 识别结果缓存（2026-11-26 修复）
    //
    // 只缓存**最后一张**图像：条目里存的是强引用，被缓存图像不会释放，
    // 因此 `===` 身份比较是可靠的（不会出现 ObjectIdentifier 复用导致串图），
    // 内存上也只多留一张图。

    private static let cacheLock = NSLock()
    private static var cachedImage: CGImage?
    private static var cachedLineRects: [CGRect] = []
    private static var inFlight: (image: CGImage, id: UUID, task: Task<[CGRect], Never>)?

    private static func cachedRects(for image: CGImage) -> [CGRect]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard cachedImage === image else { return nil }
        return cachedLineRects
    }

    private static func store(_ rects: [CGRect], for image: CGImage) {
        cacheLock.lock()
        cachedImage = image
        cachedLineRects = rects
        cacheLock.unlock()
    }
```

#### AnnotationEditorWindow.swift / debugCornerDemo

before（原文件第2036行起）：

```swift
    public func debugCornerDemo() {
        let size = NSSize(width: 420, height: 260)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.94, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.90, alpha: 1).setFill()
        NSRect(x: 24, y: 24, width: 372, height: 90).fill()
        ("圆角预览示例" as NSString).draw(at: NSPoint(x: 24, y: 170),
            withAttributes: [.font: NSFont.systemFont(ofSize: 26, weight: .bold),
                             .foregroundColor: NSColor.black])
        image.unlockFocus()
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

        open(image: cg)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let editor = self?.window else { return }
            editor.toolbarModel.cornerRadius = 24
            editor.canvas.cornerRadius = 24
            if let out = editor.canvas.composite(), let data = ImageProcessor.pngData(out) {
                try? data.write(to: URL(fileURLWithPath: "/tmp/annot_round.png"))
                Log.info("Capture", "排障：圆角成图已写 /tmp/annot_round.png（\(out.width)×\(out.height)）")
            }
        }
    }
```

after（本包文件第2143行起）：

```swift
    public func debugCornerDemo() {
        let size = NSSize(width: 420, height: 260)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.94, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.90, alpha: 1).setFill()
        NSRect(x: 24, y: 24, width: 372, height: 90).fill()
        ("圆角预览示例" as NSString).draw(at: NSPoint(x: 24, y: 170),
            withAttributes: [.font: NSFont.systemFont(ofSize: 26, weight: .bold),
                             .foregroundColor: NSColor.black])
        image.unlockFocus()
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

        open(image: cg)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let editor = self?.window else { return }
            editor.toolbarModel.cornerRadius = 24
            editor.canvas.cornerRadius = 24
            editor.canvas.composite { out in
                guard let data = ImageProcessor.pngData(out) else { return }
                try? data.write(to: URL(fileURLWithPath: "/tmp/annot_round.png"))
                Log.info("Capture", "排障：圆角成图已写 /tmp/annot_round.png（\(out.width)×\(out.height)）")
            }
        }
    }
```

#### AnnotationEditorWindow.swift / debugNewToolsDemo

before（原文件第2064行起）：

```swift
    public func debugNewToolsDemo() {
        let size = NSSize(width: 1000, height: 700)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor(calibratedRed: 0.97, green: 0.96, blue: 0.94, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()

        ("新标注工具验收" as NSString).draw(at: NSPoint(x: 60, y: 640),
            withAttributes: [.font: NSFont.systemFont(ofSize: 36, weight: .bold),
                             .foregroundColor: NSColor(calibratedWhite: 0.15, alpha: 1)])

        // 正文：放大镜/模糊的取样对象（NSImage 左下原点 → 图上 y 100..600）
        let body = (1...14).map { "第 \($0) 行：放大镜与模糊的取样区域" }.joined(separator: "\n")
        (body as NSString).draw(in: NSRect(x: 600, y: 120, width: 380, height: 500),
            withAttributes: [.font: NSFont.systemFont(ofSize: 15),
                             .foregroundColor: NSColor(calibratedWhite: 0.2, alpha: 1)])

        // 色块：聚光灯的取样对象（图上 y 300..520）
        for (i, c) in [NSColor.systemBlue, NSColor.systemOrange, NSColor.systemGreen].enumerated() {
            c.withAlphaComponent(0.35).setFill()
            NSRect(x: 40 + i * 110, y: 180, width: 90, height: 220).fill()
        }
        img.unlockFocus()
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

        open(image: cg)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let editor = self?.window else { return }
            editor.canvas.installDemoNewTools()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if let out = editor.canvas.composite(), let data = ImageProcessor.pngData(out) {
                    try? data.write(to: URL(fileURLWithPath: "/tmp/annot_newtools.png"))
                    Log.info("Capture", "排障：新工具成图已写 /tmp/annot_newtools.png（\(out.width)×\(out.height)）")
                }
            }
        }
    }
```

after（本包文件第2172行起）：

```swift
    public func debugNewToolsDemo() {
        let size = NSSize(width: 1000, height: 700)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor(calibratedRed: 0.97, green: 0.96, blue: 0.94, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()

        ("新标注工具验收" as NSString).draw(at: NSPoint(x: 60, y: 640),
            withAttributes: [.font: NSFont.systemFont(ofSize: 36, weight: .bold),
                             .foregroundColor: NSColor(calibratedWhite: 0.15, alpha: 1)])

        // 正文：放大镜/模糊的取样对象（NSImage 左下原点 → 图上 y 100..600）
        let body = (1...14).map { "第 \($0) 行：放大镜与模糊的取样区域" }.joined(separator: "\n")
        (body as NSString).draw(in: NSRect(x: 600, y: 120, width: 380, height: 500),
            withAttributes: [.font: NSFont.systemFont(ofSize: 15),
                             .foregroundColor: NSColor(calibratedWhite: 0.2, alpha: 1)])

        // 色块：聚光灯的取样对象（图上 y 300..520）
        for (i, c) in [NSColor.systemBlue, NSColor.systemOrange, NSColor.systemGreen].enumerated() {
            c.withAlphaComponent(0.35).setFill()
            NSRect(x: 40 + i * 110, y: 180, width: 90, height: 220).fill()
        }
        img.unlockFocus()
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

        open(image: cg)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let editor = self?.window else { return }
            editor.canvas.installDemoNewTools()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                editor.canvas.composite { out in
                    guard let data = ImageProcessor.pngData(out) else { return }
                    try? data.write(to: URL(fileURLWithPath: "/tmp/annot_newtools.png"))
                    Log.info("Capture", "排障：新工具成图已写 /tmp/annot_newtools.png（\(out.width)×\(out.height)）")
                }
            }
        }
    }
```

#### AnnotationEditorWindow.swift / open_image_windowWillClose

before（原文件第2145行起）：

```swift
    public func open(image: CGImage, tool: AnnotationTool? = nil) {
        // 编辑器是单实例：旧窗口（含深链/贴图/剪贴板多入口开的）一律收掉，
        // 否则会出现「两个编辑器叠着、输入框落在旧窗口上」的幽灵状态。
        for w in NSApp.windows where w is AnnotationEditorWindow { w.close() }
        window = nil
        sourcePath = nil   // v130②：无文件来源（仅内存图）不写标注快照
        let editor = AnnotationEditorWindow(image: image)
        if let tool, let index = AnnotationTool.allCases.firstIndex(of: tool) {
            editor.toolbarModel.toolIndex = index
            editor.canvas.tool = tool
        }
        editor.delegate = self
        editor.onCopy = { image in
            guard ScreenshotManager.shared.copyToPasteboard(image) else { return }
            Toast.show("标注图已复制", icon: "checkmark.circle.fill")
        }
        editor.onSave = { image in
            guard let data = ImageProcessor.pngData(image),
                  let url = ScreenshotManager.shared.savePNG(data, pixelSize: CGSize(width: image.width, height: image.height)) else {
                Toast.show("标注图保存失败", icon: "exclamationmark.triangle", isWarning: true)
                return
            }
            ScreenshotManager.shared.registerCaptured(url: url, data: data, mode: "annotate")   // v130②
            Toast.show("标注图已保存", icon: "checkmark.circle.fill")
        }
        window = editor
        editor.center()
        editor.makeKeyAndOrderFront(nil)
        // 画布为第一响应者：笔刷光标圈（mouseMoved）与工具快捷键（keyDown）才能收到事件
        editor.makeFirstResponder(editor.canvas)
        NSApp.activate(ignoringOtherApps: true)
        // 无鼠标环境的视觉验收钩子（probe.annotate = 1）
        if UserDefaults.standard.bool(forKey: "probe.annotate") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                editor.canvas.runAnnotateTextProbe()
            }
        }
        Log.info("Capture", "标注：编辑器窗口已显示（\(Int(editor.frame.width))×\(Int(editor.frame.height))）origin=\(editor.frame.origin) screen=\(NSScreen.main?.frame.size ?? .zero)")
    }

    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? AnnotationEditorWindow) === window {
            // v130（SnowShot 对齐）②：关闭时若有未保存标注，快照写回截图历史库
            // （annotation_state 列 → 下次「继续标注」恢复）；已保存走 onSave 新记录，不覆盖。
            if let path = sourcePath, let canvas = window?.canvas, !canvas.annotations.isEmpty {
                CaptureHistoryStore.shared.updateAnnotationState(
                    path: path, json: AnnotationStateSnapshot.encode(canvas.annotations))
            }
            sourcePath = nil
            window = nil
        }
    }
}
```

after（本包文件第2254行起）：

```swift
    public func open(image: CGImage, tool: AnnotationTool? = nil) {
        openGeneration &+= 1
        // 编辑器是单实例：旧窗口（含深链/贴图/剪贴板多入口开的）一律收掉，
        // 否则会出现「两个编辑器叠着、输入框落在旧窗口上」的幽灵状态。
        for w in NSApp.windows where w is AnnotationEditorWindow { w.close() }
        window = nil
        sourcePath = nil   // v130②：无文件来源（仅内存图）不写标注快照
        let editor = AnnotationEditorWindow(image: image)
        if let tool, let index = AnnotationTool.allCases.firstIndex(of: tool) {
            editor.toolbarModel.toolIndex = index
            editor.canvas.tool = tool
        }
        editor.delegate = self
        editor.onCopy = { image in
            guard ScreenshotManager.shared.copyToPasteboard(image) else { return }
            Toast.show("标注图已复制", icon: "checkmark.circle.fill")
        }
        editor.onSave = { image in
            guard let data = ImageProcessor.pngData(image),
                  let url = ScreenshotManager.shared.savePNG(data, pixelSize: CGSize(width: image.width, height: image.height)) else {
                Toast.show("标注图保存失败", icon: "exclamationmark.triangle", isWarning: true)
                return
            }
            ScreenshotManager.shared.registerCaptured(url: url, data: data, mode: "annotate")   // v130②
            Toast.show("标注图已保存", icon: "checkmark.circle.fill")
        }
        window = editor
        editor.center()
        editor.makeKeyAndOrderFront(nil)
        // 画布为第一响应者：笔刷光标圈（mouseMoved）与工具快捷键（keyDown）才能收到事件
        editor.makeFirstResponder(editor.canvas)
        NSApp.activate(ignoringOtherApps: true)
        // 无鼠标环境的视觉验收钩子（probe.annotate = 1）
        if UserDefaults.standard.bool(forKey: "probe.annotate") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                editor.canvas.runAnnotateTextProbe()
            }
        }
        Log.info("Capture", "标注：编辑器窗口已显示（\(Int(editor.frame.width))×\(Int(editor.frame.height))）origin=\(editor.frame.origin) screen=\(NSScreen.main?.frame.size ?? .zero)")
    }

    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? AnnotationEditorWindow) === window {
            // v130（SnowShot 对齐）②：关闭时若有未保存标注，快照写回截图历史库
            // （annotation_state 列 → 下次「继续标注」恢复）；已保存走 onSave 新记录，不覆盖。
            if let path = sourcePath, let canvas = window?.canvas {
                let id = UUID()
                let task = canvas.finishForClose { [weak self] annotations in
                    if !annotations.isEmpty {
                        CaptureHistoryStore.shared.updateAnnotationState(
                            path: path, json: AnnotationStateSnapshot.encode(annotations))
                    }
                    if self?.pendingHistorySaves[path]?.id == id {
                        self?.pendingHistorySaves[path] = nil
                    }
                }
                pendingHistorySaves[path] = (id, task)
            } else {
                window?.canvas.finishForClose(save: nil)
            }
            sourcePath = nil
            window = nil
        }
    }
}
```

#### AnnotationEditorWindow.swift / draw

before（原文件第191行起）：

```swift
    override func draw(_ dirtyRect: NSRect) {
        let frameStart = CACurrentMediaTime()
        defer {
            let ms = (CACurrentMediaTime() - frameStart) * 1000
            if ms > 40 {
                Log.warn("Capture", "标注画布重绘 \(Int(ms))ms（dirty \(Int(dirtyRect.width))×\(Int(dirtyRect.height))）")
            }
        }
        EditorBackdrop.color.setFill()
        bounds.fill()

        let f = fitRect
        guard f.width > 0, let ctx = NSGraphicsContext.current?.cgContext else { return }

        let radius = max(0, cornerRadius)

        // 图片投影：让截图从画布上「浮」起来（工具条改为悬浮胶囊后需要这层空间关系）
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 16,
                      color: CGColor(gray: 0, alpha: 0.30))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: f, cornerWidth: radius, cornerHeight: radius,
                               transform: nil))
            ctx.fillPath()
        } else {
            ctx.fill(f)
        }
        ctx.restoreGState()

        // 底图：临时还原成 CG 常规坐标系，避免在 flipped 视图里上下颠倒
        ctx.saveGState()
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: f, cornerWidth: radius, cornerHeight: radius,
                               transform: nil))
            ctx.clip()
        }
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: f.minX, y: bounds.height - f.maxY, width: f.width, height: f.height))
        ctx.restoreGState()

        // 1px 描边：浅色底上给图片一个确定的边界（圆角时沿圆角走）
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.10))
        ctx.setLineWidth(1)
        let borderRect = f.insetBy(dx: 0.5, dy: 0.5)
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: borderRect, cornerWidth: radius, cornerHeight: radius,
                               transform: nil))
            ctx.strokePath()
        } else {
            ctx.stroke(borderRect)
        }
        ctx.restoreGState()

        // 标注：图像像素坐标 → 视图坐标
        ctx.saveGState()
        ctx.translateBy(x: f.minX, y: f.minY)
        let scale = imageScale   // v126（性能审计 F0279）：计算属性外提，draw 内多处引用
        ctx.scaleBy(x: scale, y: scale)
        let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))
        if mosaicCacheBase !== image {
            mosaicPixelCache.removeAll()
            blurImageCache.removeAll()
            blurCacheOrder.removeAll()
            textLineCache = nil
            mosaicCacheBase = image
        }
        let mosaicProvider: (CGFloat) -> CGImage? = { [weak self] block in
            guard let self else { return nil }
            let key = Int(block)
            if let cached = self.mosaicPixelCache[key] { return cached }
            guard let p = AnnotationCompositor.pixelated(self.image, block: block) else { return nil }
            self.mosaicPixelCache[key] = p
            return p
        }
        let blurProvider: (CGFloat) -> CGImage? = { [weak self] radius in
            guard let self else { return nil }
            let key = Int(radius)
            if let cached = self.blurImageCache[key] { return cached }
            guard let b = AnnotationCompositor.blurred(self.image, radius: radius) else { return nil }
            // 2026-11-26 修复：按插入顺序淘汰，最多留 blurCacheLimit 档（整幅模糊图很占内存）
            self.blurImageCache[key] = b
            self.blurCacheOrder.removeAll { $0 == key }
            self.blurCacheOrder.append(key)
            while self.blurCacheOrder.count > Self.blurCacheLimit {
                let evicted = self.blurCacheOrder.removeFirst()
                self.blurImageCache[evicted] = nil
            }
            return b
        }
        // 2026-11-26 修复：标注绘制也纳入与底图相同的圆角裁切。
        // 旧实现圆角 clip 只包住底图（上面的 save/restore 已结束），标注在 restore 之后绘制、
        // 仅被 canvasRect 裁剪，于是贴近四角的标注在编辑区完整可见，而导出（composite
        // 先烧标注再切圆角）后被切掉，与 v176 注释宣称的「所见即所得」不符。
        ctx.saveGState()
        if radius > 0 {
            let ir = radius / max(scale, 0.0001)
            ctx.addPath(CGPath(roundedRect: canvasRect, cornerWidth: ir, cornerHeight: ir,
                               transform: nil))
            ctx.clip()
        }
        AnnotationCompositor.draw(annotations, in: canvasRect, base: image,
                                  mosaicCache: mosaicProvider, blurCache: blurProvider)
        if let draft = draft {
            AnnotationCompositor.draw([draft], in: canvasRect, base: image,
                                      mosaicCache: mosaicProvider, blurCache: blurProvider)
        }
        ctx.restoreGState()

        // 备注工具：起点已点下、还没放文本框时，画一个准星提示「再点空白处」
        if let anchor = remarkAnchor {
            let r = max(5, 8 / max(scale, 0.01))
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.55))
            ctx.setLineWidth(3 / max(scale, 0.01))
            ctx.strokeEllipse(in: CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2))
            ctx.setStrokeColor(Theme.accentNS.cgColor)
            ctx.setLineWidth(1.5 / max(scale, 0.01))
            ctx.strokeEllipse(in: CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2))
        }
        // 笔刷光标环：白描边 + 深色内描边，任何底色上都看得清
        if let p = cursorPoint, let radius = brushRingRadius {
            ctx.saveGState()
            let base = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.55))
            ctx.setLineWidth(3 / max(scale, 0.01))
            ctx.strokeEllipse(in: base)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
            ctx.setLineWidth(1.2 / max(scale, 0.01))
            ctx.strokeEllipse(in: base)
            ctx.restoreGState()
        }
        // 抹除涂抹预览（半透明蓝，线宽 = 实际笔刷直径）
        if let stroke = removalStroke, stroke.count >= 1 {
            ctx.saveGState()
            let br = brushRadius   // v126（性能审计 F0279）：计算属性外提
            ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 0.35))
            ctx.setStrokeColor(CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 0.45))
            ctx.setLineWidth(br * 2)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            if stroke.count == 1 {
                let p = stroke[0]
                ctx.fillEllipse(in: CGRect(x: p.x - br, y: p.y - br,
                                           width: br * 2, height: br * 2))
            } else {
                let path = CGMutablePath()
                path.move(to: stroke[0])
                for p in stroke.dropFirst() { path.addLine(to: p) }
                ctx.addPath(path)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()

        if let shape = selectedShape {
            let points = shape.points.map {
                CGPoint(x: f.minX + $0.x * scale, y: f.minY + $0.y * scale)
            }
            Theme.accentNS.setStroke()
            if shape.tool != .line, let r = AnnotationCompositor.rect(of: shape) {
                let path = NSBezierPath(rect: CGRect(x: f.minX + r.minX * scale - 4,
                                                    y: f.minY + r.minY * scale - 4,
                                                    width: r.width * scale + 8,
                                                    height: r.height * scale + 8))
                path.lineWidth = 1
                path.setLineDash([4, 3], count: 2, phase: 0)
                path.stroke()
            }
            if shape.tool == .line {
                for point in points {
                    let dot = NSBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5,
                                                         width: 10, height: 10))
                    Theme.accentNS.setFill()
                    dot.fill()
                    NSColor.white.setStroke()
                    dot.lineWidth = 1
                    dot.stroke()
                }
            }
        }

        // 选中文字的选择框：虚线胶囊 + 淡蓝底（提示「这段文字可以被拖动/改字号」），
        // 四角与边中点是控制点——拖动即按比例改字号
        if let a = selectedText, let r = AnnotationCompositor.textBounds(a) {
            let s = scale   // v126（性能审计 F0279）：复用已外提的 imageScale
            let vr = CGRect(x: f.minX + r.minX * s - 6,
                            y: f.minY + r.minY * s - 5,
                            width: r.width * s + 12,
                            height: r.height * s + 10)
            let path = NSBezierPath.continuousRoundedRect(vr, radius: 4)
            Theme.accentNS.withAlphaComponent(0.10).setFill()
            path.fill()
            Theme.accentNS.withAlphaComponent(0.95).setStroke()
            path.lineWidth = 1.2
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.stroke()

            // 控制点：实心方块 + 白描边（角）；边中点稍扁
            for (handle, rect) in handleRects(for: vr) {
                // v156：控制点也走 G2（原来 x/y 半径 2 / 2.5 的圆弧；5pt 见方，
                // 这点椭圆差异肉眼不可见，统一成 2.5 后与其它圆角同一条曲线）
                let dot = NSBezierPath.continuousRoundedRect(rect, radius: 2.5)
                Theme.accentNS.setFill()
                dot.fill()
                NSColor.white.withAlphaComponent(0.95).setStroke()
                dot.lineWidth = 1
                dot.stroke()
            }
        }
    }
```

after（本包文件第200行起）：

```swift
    override func draw(_ dirtyRect: NSRect) {
        let frameStart = CACurrentMediaTime()
        defer {
            let ms = (CACurrentMediaTime() - frameStart) * 1000
            if ms > 40 {
                Log.warn("Capture", "标注画布重绘 \(Int(ms))ms（dirty \(Int(dirtyRect.width))×\(Int(dirtyRect.height))）")
            }
        }
        EditorBackdrop.color.setFill()
        bounds.fill()

        let f = fitRect
        guard f.width > 0, let ctx = NSGraphicsContext.current?.cgContext else { return }

        let radius = max(0, cornerRadius)

        // 图片投影：让截图从画布上「浮」起来（工具条改为悬浮胶囊后需要这层空间关系）
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 16,
                      color: CGColor(gray: 0, alpha: 0.30))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: f, cornerWidth: radius, cornerHeight: radius,
                               transform: nil))
            ctx.fillPath()
        } else {
            ctx.fill(f)
        }
        ctx.restoreGState()

        // 底图：临时还原成 CG 常规坐标系，避免在 flipped 视图里上下颠倒
        ctx.saveGState()
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: f, cornerWidth: radius, cornerHeight: radius,
                               transform: nil))
            ctx.clip()
        }
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: f.minX, y: bounds.height - f.maxY, width: f.width, height: f.height))
        ctx.restoreGState()

        // 1px 描边：浅色底上给图片一个确定的边界（圆角时沿圆角走）
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.10))
        ctx.setLineWidth(1)
        let borderRect = f.insetBy(dx: 0.5, dy: 0.5)
        if radius > 0 {
            ctx.addPath(CGPath(roundedRect: borderRect, cornerWidth: radius, cornerHeight: radius,
                               transform: nil))
            ctx.strokePath()
        } else {
            ctx.stroke(borderRect)
        }
        ctx.restoreGState()

        // 标注：图像像素坐标 → 视图坐标
        ctx.saveGState()
        ctx.translateBy(x: f.minX, y: f.minY)
        let scale = imageScale   // v126（性能审计 F0279）：计算属性外提，draw 内多处引用
        ctx.scaleBy(x: scale, y: scale)
        let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))
        if mosaicCacheBase !== image {
            mosaicPixelCache.removeAll()
            blurImageCache.removeAll()
            blurCacheOrder.removeAll()
            mosaicCacheBase = image
        }
        let mosaicProvider: (CGFloat) -> CGImage? = { [weak self] block in
            guard let self else { return nil }
            let key = Int(block)
            if let cached = self.mosaicPixelCache[key] { return cached }
            guard let p = AnnotationCompositor.pixelated(self.image, block: block) else { return nil }
            self.mosaicPixelCache[key] = p
            return p
        }
        let blurProvider: (CGFloat) -> CGImage? = { [weak self] radius in
            guard let self else { return nil }
            let key = Int(radius)
            if let cached = self.blurImageCache[key] { return cached }
            guard let b = AnnotationCompositor.blurred(self.image, radius: radius) else { return nil }
            // 2026-11-26 修复：按插入顺序淘汰，最多留 blurCacheLimit 档（整幅模糊图很占内存）
            self.blurImageCache[key] = b
            self.blurCacheOrder.removeAll { $0 == key }
            self.blurCacheOrder.append(key)
            while self.blurCacheOrder.count > Self.blurCacheLimit {
                let evicted = self.blurCacheOrder.removeFirst()
                self.blurImageCache[evicted] = nil
            }
            return b
        }
        // 2026-11-26 修复：标注绘制也纳入与底图相同的圆角裁切。
        // 旧实现圆角 clip 只包住底图（上面的 save/restore 已结束），标注在 restore 之后绘制、
        // 仅被 canvasRect 裁剪，于是贴近四角的标注在编辑区完整可见，而导出（composite
        // 先烧标注再切圆角）后被切掉，与 v176 注释宣称的「所见即所得」不符。
        ctx.saveGState()
        if radius > 0 {
            let ir = radius / max(scale, 0.0001)
            ctx.addPath(CGPath(roundedRect: canvasRect, cornerWidth: ir, cornerHeight: ir,
                               transform: nil))
            ctx.clip()
        }
        let visible = textMosaicTasks.isEmpty ? annotations
            : annotations.filter { textMosaicTasks[$0.id] == nil }
        AnnotationCompositor.draw(visible, in: canvasRect, base: image,
                                  mosaicCache: mosaicProvider, blurCache: blurProvider)
        if let draft = draft {
            AnnotationCompositor.draw([draft], in: canvasRect, base: image,
                                      mosaicCache: mosaicProvider, blurCache: blurProvider)
        }
        ctx.restoreGState()

        // 备注工具：起点已点下、还没放文本框时，画一个准星提示「再点空白处」
        if let anchor = remarkAnchor {
            let r = max(5, 8 / max(scale, 0.01))
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.55))
            ctx.setLineWidth(3 / max(scale, 0.01))
            ctx.strokeEllipse(in: CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2))
            ctx.setStrokeColor(Theme.accentNS.cgColor)
            ctx.setLineWidth(1.5 / max(scale, 0.01))
            ctx.strokeEllipse(in: CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2))
        }
        // 笔刷光标环：白描边 + 深色内描边，任何底色上都看得清
        if let p = cursorPoint, let radius = brushRingRadius {
            ctx.saveGState()
            let base = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.55))
            ctx.setLineWidth(3 / max(scale, 0.01))
            ctx.strokeEllipse(in: base)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
            ctx.setLineWidth(1.2 / max(scale, 0.01))
            ctx.strokeEllipse(in: base)
            ctx.restoreGState()
        }
        // 抹除涂抹预览（半透明蓝，线宽 = 实际笔刷直径）
        if let stroke = removalStroke, stroke.count >= 1 {
            ctx.saveGState()
            let br = brushRadius   // v126（性能审计 F0279）：计算属性外提
            ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 0.35))
            ctx.setStrokeColor(CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 0.45))
            ctx.setLineWidth(br * 2)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            if stroke.count == 1 {
                let p = stroke[0]
                ctx.fillEllipse(in: CGRect(x: p.x - br, y: p.y - br,
                                           width: br * 2, height: br * 2))
            } else {
                let path = CGMutablePath()
                path.move(to: stroke[0])
                for p in stroke.dropFirst() { path.addLine(to: p) }
                ctx.addPath(path)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()

        if let shape = selectedShape {
            let points = shape.points.map {
                CGPoint(x: f.minX + $0.x * scale, y: f.minY + $0.y * scale)
            }
            Theme.accentNS.setStroke()
            if shape.tool != .line, let r = AnnotationCompositor.rect(of: shape) {
                let path = NSBezierPath(rect: CGRect(x: f.minX + r.minX * scale - 4,
                                                    y: f.minY + r.minY * scale - 4,
                                                    width: r.width * scale + 8,
                                                    height: r.height * scale + 8))
                path.lineWidth = 1
                path.setLineDash([4, 3], count: 2, phase: 0)
                path.stroke()
            }
            if shape.tool == .line {
                for point in points {
                    let dot = NSBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5,
                                                         width: 10, height: 10))
                    Theme.accentNS.setFill()
                    dot.fill()
                    NSColor.white.setStroke()
                    dot.lineWidth = 1
                    dot.stroke()
                }
            }
        }

        // 选中文字的选择框：虚线胶囊 + 淡蓝底（提示「这段文字可以被拖动/改字号」），
        // 四角与边中点是控制点——拖动即按比例改字号
        if let a = selectedText, let r = AnnotationCompositor.textBounds(a) {
            let s = scale   // v126（性能审计 F0279）：复用已外提的 imageScale
            let vr = CGRect(x: f.minX + r.minX * s - 6,
                            y: f.minY + r.minY * s - 5,
                            width: r.width * s + 12,
                            height: r.height * s + 10)
            let path = NSBezierPath.continuousRoundedRect(vr, radius: 4)
            Theme.accentNS.withAlphaComponent(0.10).setFill()
            path.fill()
            Theme.accentNS.withAlphaComponent(0.95).setStroke()
            path.lineWidth = 1.2
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.stroke()

            // 控制点：实心方块 + 白描边（角）；边中点稍扁
            for (handle, rect) in handleRects(for: vr) {
                // v156：控制点也走 G2（原来 x/y 半径 2 / 2.5 的圆弧；5pt 见方，
                // 这点椭圆差异肉眼不可见，统一成 2.5 后与其它圆角同一条曲线）
                let dot = NSBezierPath.continuousRoundedRect(rect, radius: 2.5)
                Theme.accentNS.setFill()
                dot.fill()
                NSColor.white.withAlphaComponent(0.95).setStroke()
                dot.lineWidth = 1
                dot.stroke()
            }
        }
    }
```

### 完整实际差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift b/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift
index 0caadf72..fded153b 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Annotation/AnnotationEditorWindow.swift
@@ -13,7 +13,10 @@ final class AnnotationCanvasView: NSView {
     var image: CGImage {
         didSet {
             // 2026-11-30：抹除及撤销会替换底图，旧图的全局识别缓存随替换释放。
-            if image !== oldValue { MosaicTextOnly.clearCache(for: oldValue) }
+            if image !== oldValue {
+                MosaicTextOnly.clearCache(for: oldValue, cancelInFlight: textMosaicTasks.isEmpty)
+            }
+            textLineCache = nil
         }
     }
     /// 已确认的标注
@@ -88,6 +91,9 @@ final class AnnotationCanvasView: NSView {
     private var mosaicCacheBase: CGImage?
     /// v264：仅文本马赛克的文本行缓存（底图变化时与马赛克缓存一起失效）
     private var textLineCache: [CGRect]?
+    /// 已提交笔触先占编辑位置，识别后在原位置替换，不覆盖后续编辑。
+    private var textMosaicTasks: [UUID: Task<[Annotation], Never>] = [:]
+    private var isClosing = false
     /// 抹除工具：正在涂抹的轨迹（图像像素坐标、左上原点）
     private var removalStroke: [CGPoint]?
     private var removalInProgress = false
@@ -112,13 +118,16 @@ final class AnnotationCanvasView: NSView {
         // 进编辑器时一次性解成设备 RGB 位图，后续每帧只做贴图。
         self.image = Self.decoded(image)
         // 仅文本模式启用时才预热，普通标注不加载 Vision 文本模型。
-        // textLines() 保留首次使用时的同步识别，预热未完成也能取得结果。
+        // 松手时接续同一任务；不在主线程等待 Vision。
         if MosaicTextOnly.isEnabled { MosaicTextOnly.prewarm(in: self.image) }
         super.init(frame: .zero)
         wantsLayer = true
     }
 
-    deinit { MosaicTextOnly.clearCache(for: image) }
+    deinit {
+        for task in textMosaicTasks.values { task.cancel() }
+        MosaicTextOnly.clearCache(for: image, cancelInFlight: true)
+    }
 
     /// 一次性解码到内存位图（RGBA8，sRGB），返回可高速重复绘制的 CGImage
     private static func decoded(_ image: CGImage) -> CGImage {
@@ -255,7 +264,6 @@ final class AnnotationCanvasView: NSView {
             mosaicPixelCache.removeAll()
             blurImageCache.removeAll()
             blurCacheOrder.removeAll()
-            textLineCache = nil
             mosaicCacheBase = image
         }
         let mosaicProvider: (CGFloat) -> CGImage? = { [weak self] block in
@@ -292,7 +300,9 @@ final class AnnotationCanvasView: NSView {
                                transform: nil))
             ctx.clip()
         }
-        AnnotationCompositor.draw(annotations, in: canvasRect, base: image,
+        let visible = textMosaicTasks.isEmpty ? annotations
+            : annotations.filter { textMosaicTasks[$0.id] == nil }
+        AnnotationCompositor.draw(visible, in: canvasRect, base: image,
                                   mosaicCache: mosaicProvider, blurCache: blurProvider)
         if let draft = draft {
             AnnotationCompositor.draw([draft], in: canvasRect, base: image,
@@ -710,26 +720,38 @@ final class AnnotationCanvasView: NSView {
         }
         // v264：仅文本马赛克 —— 笔触只用来指定范围，实际糊的是与之相交的文本行
         if let a = finished, a.tool == .mosaic, MosaicTextOnly.isEnabled {
-            let lines = textLines()
-            let hits = lines.filter {
-                MosaicTextOnly.stroke(a.points, hits: $0, radius: a.lineWidth / 2)
-            }
-            if !hits.isEmpty {
-                for rect in hits {
-                    let line = Annotation(tool: .mosaic,
-                                          points: [CGPoint(x: rect.minX - 2, y: rect.midY),
-                                                   CGPoint(x: rect.maxX + 2, y: rect.midY)],
-                                          colorHex: a.colorHex,
-                                          lineWidth: rect.height + 6,
-                                          blockSize: a.blockSize)
-                    annotations.append(line)
-                    record(.annotation(line))
+            let base = image
+            let recognition = textLines()
+            textMosaicTasks[a.id] = Task { @MainActor [weak self] in
+                let lines = await recognition.value
+                guard !Task.isCancelled else { return [] }
+                let hits = lines.filter {
+                    MosaicTextOnly.stroke(a.points, hits: $0, radius: a.lineWidth / 2)
                 }
-                onChange?()
-                Log.info("Capture", "仅文本马赛克：命中 \(hits.count) 行（共 \(lines.count) 行文本）")
-                return
+                let result = hits.isEmpty ? [a] : hits.map { rect in
+                    Annotation(tool: .mosaic,
+                               points: [CGPoint(x: rect.minX - 2, y: rect.midY),
+                                        CGPoint(x: rect.maxX + 2, y: rect.midY)],
+                               colorHex: a.colorHex, lineWidth: rect.height + 6,
+                               blockSize: a.blockSize)
+                }
+                if let self, !self.isClosing, self.textMosaicTasks[a.id] != nil {
+                    if self.image === base { self.textLineCache = lines }
+                    self.resolveTextMosaic(a.id, with: result)
+                    self.textMosaicTasks[a.id] = nil
+                    self.needsDisplay = true
+                    self.onChange?()
+                }
+                if hits.isEmpty {
+                    Log.info("Capture", "仅文本马赛克：笔触未碰到文本行，按普通马赛克处理")
+                } else {
+                    Log.info("Capture", "仅文本马赛克：命中 \(hits.count) 行（共 \(lines.count) 行文本）")
+                }
+                return result
             }
-            Log.info("Capture", "仅文本马赛克：笔触未碰到文本行，按普通马赛克处理")
+            annotations.append(a)
+            record(.annotation(a))
+            return
         }
         if let a = finished, isValid(a) {
             annotations.append(a)
@@ -748,12 +770,83 @@ final class AnnotationCanvasView: NSView {
     var brushRadius: CGFloat { max(8, brushWidth) / 2 }
 
     /// v264：文本行矩形（懒识别 + 缓存；同一次编辑里反复刷不会重跑 Vision）
-    private func textLines() -> [CGRect] {
-        if let cache = textLineCache { return cache }
-        let lines = MosaicTextOnly.textLineRects(in: image)
-        textLineCache = lines
-        Log.info("Capture", "仅文本马赛克：识别到 \(lines.count) 行文本")
-        return lines
+    private func textLines() -> Task<[CGRect], Never> {
+        if let cache = textLineCache { return Task { cache } }
+        return MosaicTextOnly.textLineTask(in: image)
+    }
+
+    /// 把占位笔触及两侧历史展开为原文本行操作，保留图层顺序和逐行撤销。
+    private func resolveTextMosaic(_ id: UUID, with result: [Annotation]) {
+        func expand(_ a: Annotation) -> [Annotation] { a.id == id ? result : [a] }
+        func rewrite(_ op: EditOp, before state: [Annotation]) -> [EditOp] {
+            switch op {
+            case .annotation(let a):
+                return expand(a).map { .annotation($0) }
+            case .remove(let a, let index):
+                let adjusted = state.prefix(index).reduce(0) { $0 + expand($1).count }
+                return expand(a).map { .remove($0, index: adjusted) }
+            default:
+                return [op]
+            }
+        }
+        var state = annotations
+        var rewritten: [[EditOp]] = []
+        for op in ops.reversed() {
+            switch op {
+            case .annotation(let a): state.removeAll { $0.id == a.id }
+            case .remove(let a, let index): state.insert(a, at: index)
+            case .modify(let old, _):
+                if let index = state.firstIndex(where: { $0.id == old.id }) { state[index] = old }
+            case .imageSnapshot: break
+            }
+            rewritten.append(rewrite(op, before: state))
+        }
+        ops = rewritten.reversed().flatMap { $0 }
+        state = annotations
+        rewritten.removeAll(keepingCapacity: true)
+        for op in redoOps.reversed() {
+            rewritten.append(rewrite(op, before: state))
+            switch op {
+            case .annotation(let a): state.append(a)
+            case .remove(let a, _): state.removeAll { $0.id == a.id }
+            case .modify(_, let new):
+                if let index = state.firstIndex(where: { $0.id == new.id }) { state[index] = new }
+            case .imageSnapshot: break
+            }
+        }
+        redoOps = Array(rewritten.flatMap { $0 }.reversed())
+        annotations = annotations.flatMap(expand)
+        trimOps()
+    }
+
+    /// 只等待本次动作已经接收的笔触，后续编辑不进入这份快照。
+    @discardableResult
+    private func resolvedAnnotations(completion: @escaping ([Annotation]?) -> Void) -> Task<[Annotation]?, Never> {
+        let snapshot = annotations
+        let pending = textMosaicTasks.filter { id, _ in snapshot.contains { $0.id == id } }
+        return Task { @MainActor in
+            var resolved = snapshot
+            for (id, task) in pending {
+                let result = await task.value
+                guard !task.isCancelled else { completion(nil); return nil }
+                resolved = resolved.flatMap { $0.id == id ? result : [$0] }
+            }
+            completion(resolved)
+            return resolved
+        }
+    }
+
+    @discardableResult
+    func finishForClose(save: (([Annotation]) -> Void)?) -> Task<[Annotation]?, Never> {
+        isClosing = true
+        let snapshot = resolvedAnnotations { if let annotations = $0 { save?(annotations) } }
+        let hasPending = annotations.contains { textMosaicTasks[$0.id] != nil }
+        for (id, task) in textMosaicTasks where save == nil || !annotations.contains(where: { $0.id == id }) {
+            task.cancel()
+        }
+        textMosaicTasks.removeAll()
+        MosaicTextOnly.clearCache(for: image, cancelInFlight: save == nil || !hasPending)
+        return snapshot
     }
 
     /// 各工具落笔宽度：马赛克用独立笔刷直径，其余用线宽
@@ -881,7 +974,9 @@ final class AnnotationCanvasView: NSView {
     /// 橡皮：删除命中点处的一个标注（从后往前找第一个命中）。
     /// v71：进撤销栈（此前橡皮删除不可撤销）；滑动时每个命中图元各占一条撤销记录。
     private func eraseAt(_ ip: CGPoint) {
-        guard let index = annotations.lastIndex(where: { hitTest($0, at: ip) }) else { return }
+        guard let index = annotations.lastIndex(where: {
+            textMosaicTasks[$0.id] == nil && hitTest($0, at: ip)
+        }) else { return }
         let victim = annotations.remove(at: index)
         record(.remove(victim, index: index))
         needsDisplay = true
@@ -1483,7 +1578,10 @@ final class AnnotationCanvasView: NSView {
     }
 
     func clear() {
-        guard !annotations.isEmpty || canUndo else { return }
+        for task in textMosaicTasks.values { task.cancel() }
+        textMosaicTasks.removeAll()
+        MosaicTextOnly.clearCache(for: image, cancelInFlight: true)
+        guard !annotations.isEmpty || canUndo || canRedo else { return }
         annotations.removeAll()
         ops.removeAll()
         redoOps.removeAll()
@@ -1494,19 +1592,16 @@ final class AnnotationCanvasView: NSView {
     }
 
     /// 合成结果（无标注则返回原图）；设了圆角就再切一次圆角
-    func composite() -> CGImage? {
-        guard let base = AnnotationCompositor.composite(base: image, annotations: annotations) else {
-            return nil
+    func composite(completion: @escaping (CGImage) -> Void) {
+        let source = image
+        let radius = cornerRadius / max(imageScale, 0.0001)
+        resolvedAnnotations { [weak self] annotations in
+            guard let self, !self.isClosing, self.image === source, let annotations,
+                  let base = AnnotationCompositor.composite(base: source, annotations: annotations) else { return }
+            let rounded = radius > 0 ? AnnotationCompositor.roundedCorners(base, radius: radius) ?? base : base
+            // v220：水印只在导出时盖上去，编辑预览不受影响
+            completion(Watermark.applied(to: rounded))
         }
-        let rounded: CGImage
-        if cornerRadius > 0 {
-            let scale = max(imageScale, 0.0001)
-            rounded = AnnotationCompositor.roundedCorners(base, radius: cornerRadius / scale) ?? base
-        } else {
-            rounded = base
-        }
-        // v220：水印只在导出时盖上去，编辑预览不受影响
-        return Watermark.applied(to: rounded)
     }
 
     /// 排障：预置一组覆盖五个新工具的示例标注（kitnest://annotate?demo=1）
@@ -1939,13 +2034,11 @@ final class AnnotationEditorWindow: NSWindow {
     }
 
     @objc private func copyTapped() {
-        guard let image = canvas.composite() else { return }
-        onCopy?(image)
+        canvas.composite { [weak self] image in self?.onCopy?(image) }
     }
 
     @objc private func saveTapped() {
-        guard let image = canvas.composite() else { return }
-        onSave?(image)
+        canvas.composite { [weak self] image in self?.onSave?(image) }
     }
 
     @objc private func closeTapped() { performClose(nil) }
@@ -2001,6 +2094,9 @@ public final class AnnotationEditorController: NSObject, NSWindowDelegate {
     private var window: AnnotationEditorWindow?
     /// v130（SnowShot 对齐）②：当前编辑图的来源路径（关闭时把未完成标注快照写回截图历史）
     private var sourcePath: String?
+    /// 只持有尚未落库的关闭快照；同源重开接续它，完成后立即移除。
+    private var pendingHistorySaves: [String: (id: UUID, task: Task<[Annotation]?, Never>)] = [:]
+    private var openGeneration = 0
 
     private override init() { super.init() }
 
@@ -2023,11 +2119,22 @@ public final class AnnotationEditorController: NSObject, NSWindowDelegate {
             Log.warn("Capture", "标注：无法读取图片 \(url.lastPathComponent)")
             return
         }
-        open(image: image)
-        sourcePath = url.path
-        if let restored = AnnotationStateSnapshot.decode(annotationState), !restored.isEmpty {
-            window?.canvas.restore(annotations: restored)
-            Log.info("Capture", "标注：已恢复未完成标注 \(restored.count) 条")
+        window?.close()
+        openGeneration &+= 1
+        let generation = openGeneration
+        let present: ([Annotation]?) -> Void = { [weak self] restored in
+            guard let self, self.openGeneration == generation else { return }
+            self.open(image: image)
+            self.sourcePath = url.path
+            if let restored, !restored.isEmpty {
+                self.window?.canvas.restore(annotations: restored)
+                Log.info("Capture", "标注：已恢复未完成标注 \(restored.count) 条")
+            }
+        }
+        if let pending = pendingHistorySaves[url.path]?.task {
+            Task { @MainActor in present(await pending.value) }
+        } else {
+            present(AnnotationStateSnapshot.decode(annotationState))
         }
     }
 
@@ -2052,7 +2159,8 @@ public final class AnnotationEditorController: NSObject, NSWindowDelegate {
             guard let editor = self?.window else { return }
             editor.toolbarModel.cornerRadius = 24
             editor.canvas.cornerRadius = 24
-            if let out = editor.canvas.composite(), let data = ImageProcessor.pngData(out) {
+            editor.canvas.composite { out in
+                guard let data = ImageProcessor.pngData(out) else { return }
                 try? data.write(to: URL(fileURLWithPath: "/tmp/annot_round.png"))
                 Log.info("Capture", "排障：圆角成图已写 /tmp/annot_round.png（\(out.width)×\(out.height)）")
             }
@@ -2091,7 +2199,8 @@ public final class AnnotationEditorController: NSObject, NSWindowDelegate {
             guard let editor = self?.window else { return }
             editor.canvas.installDemoNewTools()
             DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
-                if let out = editor.canvas.composite(), let data = ImageProcessor.pngData(out) {
+                editor.canvas.composite { out in
+                    guard let data = ImageProcessor.pngData(out) else { return }
                     try? data.write(to: URL(fileURLWithPath: "/tmp/annot_newtools.png"))
                     Log.info("Capture", "排障：新工具成图已写 /tmp/annot_newtools.png（\(out.width)×\(out.height)）")
                 }
@@ -2143,6 +2252,7 @@ public final class AnnotationEditorController: NSObject, NSWindowDelegate {
     }
 
     public func open(image: CGImage, tool: AnnotationTool? = nil) {
+        openGeneration &+= 1
         // 编辑器是单实例：旧窗口（含深链/贴图/剪贴板多入口开的）一律收掉，
         // 否则会出现「两个编辑器叠着、输入框落在旧窗口上」的幽灵状态。
         for w in NSApp.windows where w is AnnotationEditorWindow { w.close() }
@@ -2186,9 +2296,20 @@ public final class AnnotationEditorController: NSObject, NSWindowDelegate {
         if (notification.object as? AnnotationEditorWindow) === window {
             // v130（SnowShot 对齐）②：关闭时若有未保存标注，快照写回截图历史库
             // （annotation_state 列 → 下次「继续标注」恢复）；已保存走 onSave 新记录，不覆盖。
-            if let path = sourcePath, let canvas = window?.canvas, !canvas.annotations.isEmpty {
-                CaptureHistoryStore.shared.updateAnnotationState(
-                    path: path, json: AnnotationStateSnapshot.encode(canvas.annotations))
+            if let path = sourcePath, let canvas = window?.canvas {
+                let id = UUID()
+                let task = canvas.finishForClose { [weak self] annotations in
+                    if !annotations.isEmpty {
+                        CaptureHistoryStore.shared.updateAnnotationState(
+                            path: path, json: AnnotationStateSnapshot.encode(annotations))
+                    }
+                    if self?.pendingHistorySaves[path]?.id == id {
+                        self?.pendingHistorySaves[path] = nil
+                    }
+                }
+                pendingHistorySaves[path] = (id, task)
+            } else {
+                window?.canvas.finishForClose(save: nil)
             }
             sourcePath = nil
             window = nil
diff --git a/apps/FrsetNext/Sources/Features/Capture/Annotation/MosaicTextOnly.swift b/apps/FrsetNext/Sources/Features/Capture/Annotation/MosaicTextOnly.swift
index d15ca823..a935aaa8 100644
--- a/apps/FrsetNext/Sources/Features/Capture/Annotation/MosaicTextOnly.swift
+++ b/apps/FrsetNext/Sources/Features/Capture/Annotation/MosaicTextOnly.swift
@@ -22,13 +22,8 @@ public enum MosaicTextOnly {
 
     /// 识别文本行矩形（**图像像素、左上原点**，与标注坐标系一致）
     ///
-    /// 2026-11-26 修复（二轮 low）：`VNRecognizeTextRequest(.accurate)` 是同步 perform，
-    /// 而调用方在 mouseUp 的主线程里（AnnotationEditorWindow → textLines），4K 截图上首次
-    /// 识别可阻塞数百毫秒、期间无超时无取消。现在：
-    ///   · 结果按图像对象缓存（只留最后一张，见 `cachedImage`），同一张图只识别一次；
-    ///   · 调用方可在图像载入时先调 `prewarm(in:)` 把识别丢到后台，之后这里直接命中缓存；
-    ///   · 未预热时仍同步识别一次——保持原有「首次调用即得结果」的契约，
-    ///     避免调用方把空的懒缓存记下来、导致「仅文本」整场失效。
+    /// 2026-11-26 引入单图缓存；同步入口保留给现有排障调用。
+    /// 交互画布使用 textLineTask，与 prewarm 接续同一后台任务，缓存未就绪也不在主线程识别。
     public static func textLineRects(in image: CGImage) -> [CGRect] {
         if let cached = cachedRects(for: image) { return cached }
         let rects = recognize(in: image)
@@ -36,43 +31,58 @@ public enum MosaicTextOnly {
         return rects
     }
 
-    /// 后台预热识别（**不阻塞调用线程**）。建议在图像载入后立刻调用。
-    ///
-    /// 同一张图只会真正跑一次：命中缓存或已有任务在跑时直接返回。
-    /// 注意：预热尚未完成时若 `textLineRects` 被同步调用，会再识别一次（不在这里
-    /// 阻塞等待——主线程上的等待比多跑一遍 Vision 更难接受）。
+    /// 后台预热与画布落笔共用同一图片的识别任务。
     public static func prewarm(in image: CGImage) {
+        _ = textLineTask(in: image)
+    }
+
+    static func textLineTask(in image: CGImage) -> Task<[CGRect], Never> {
         cacheLock.lock()
-        let done = cachedImage === image
-        let running = inFlightImage === image
-        if !done && !running { inFlightImage = image }
-        cacheLock.unlock()
-        guard !done, !running else { return }
-        DispatchQueue.global(qos: .utility).async {
-            let rects = recognize(in: image)
-            cacheLock.lock()
-            if inFlightImage === image {
-                cachedImage = image
-                cachedLineRects = rects
-                inFlightImage = nil
+        defer { cacheLock.unlock() }
+        if cachedImage === image {
+            let rects = cachedLineRects
+            return Task { rects }
+        }
+        if let inFlight, inFlight.image === image { return inFlight.task }
+        let id = UUID()
+        let request = VNRecognizeTextRequest()
+        let task = Task.detached(priority: .utility) {
+            await withTaskCancellationHandler {
+                guard !Task.isCancelled else { return [CGRect]() }
+                let rects = recognize(in: image, request: request)
+                if !Task.isCancelled { finish(rects, for: image, id: id) }
+                return rects
+            } onCancel: {
+                request.cancel()
             }
-            cacheLock.unlock()
         }
+        inFlight = (image, id, task)
+        return task
     }
 
-    static func clearCache(for image: CGImage) {
+    static func clearCache(for image: CGImage, cancelInFlight: Bool = false) {
         cacheLock.lock()
         if cachedImage === image {
             cachedImage = nil
             cachedLineRects = []
         }
-        if inFlightImage === image { inFlightImage = nil }
+        let task = inFlight?.image === image ? inFlight?.task : nil
+        if task != nil { inFlight = nil }
         cacheLock.unlock()
+        if cancelInFlight { task?.cancel() }
+    }
+
+    private static func finish(_ rects: [CGRect], for image: CGImage, id: UUID) {
+        cacheLock.lock()
+        defer { cacheLock.unlock() }
+        guard inFlight?.id == id else { return }
+        cachedImage = image
+        cachedLineRects = rects
+        inFlight = nil
     }
 
     /// 实际识别（可能在任意线程调用）
-    private static func recognize(in image: CGImage) -> [CGRect] {
-        let request = VNRecognizeTextRequest()
+    private static func recognize(in image: CGImage, request: VNRecognizeTextRequest = VNRecognizeTextRequest()) -> [CGRect] {
         request.recognitionLevel = .accurate
         request.usesLanguageCorrection = false
         request.minimumTextHeight = 0.004
@@ -104,7 +114,7 @@ public enum MosaicTextOnly {
     private static let cacheLock = NSLock()
     private static var cachedImage: CGImage?
     private static var cachedLineRects: [CGRect] = []
-    private static var inFlightImage: CGImage?
+    private static var inFlight: (image: CGImage, id: UUID, task: Task<[CGRect], Never>)?
 
     private static func cachedRects(for image: CGImage) -> [CGRect]? {
         cacheLock.lock()
```

### 停写与待验证去向

两源码和本稳定节停写。Plato可对最终版本执行必要primary编译后统一生成/资料/Git；本包只标FIXED。原textLines性能项继续保留首次真实图片Vision耗时、快速连续笔触/撤销重做/处理中橡皮、换底图、清空、复制保存、关闭后同源重开的UI结果。原composite大图同步合成耗时属于既有独立量测项，本包只改变等待已接收文本笔触的时机。

### 最终取消身份及整合验证实录（2026-12-06）

最终源码+229/-87：待笔触同时持有recognitionID、recognition与自身结果Task；image.didSet清旧槽时保留已接收笔触的识别ID，清空/deinit/无来源关闭同时取消笔触与原识别Task。finishForClose仅保留已接收关闭快照需要的ID，避免取消同一识别Task的其他必要消费者；Task取消经VNRecognizeTextRequest.cancel传到Vision。此补全覆盖原“旧图离开inFlight槽后只cancel笔触Task”的缺口。

最终两文件在macOS按345上下文、单frontend/线程1/no-WMO/nice10、普通磁盘串行typecheck：AnnotationEditorWindow.swift 1.733192125秒、exit0、3条既有警告/0错误、最大RSS278806528B；MosaicTextOnly.swift 0.213268708秒、exit0、0警告/错误、最大RSS219430912B。启动pressure=warning(level2)，Swap used9706206658B/free1031211581B。源码只记FIXED，首次真实图片Vision、连续笔触、撤销/重做/换图/关闭及导出仍沿原TODO。

整合读回：原25键及16个新/迁移身份均在原审查记录/台账唯一匹配；5个旧签名记REMOVE并保留原阅读，32个变化现行键FIXED、4必要未改消费者沿原状态。func_table仅两文件生成一次，现行声明195→206，原索引按+142行/+11声明同步；CodeGraph两文件/231节点exit0。原性能问题与未覆盖运行条件留在原行，未执行UI或新量测。

## 2026-12-06 PIN-SMALL-FADE-CLOSE：淡出期间缩图保留关闭按钮

源码仅Pin/PinWindow.swift +3/-1：hideChrome的0.18秒淡出完成回调按当前isSmallMode设置closeButton.isHidden，小图恢复alphaValue=1。入口守卫、chromeVisible及动画时长保持；缩放经applyZoom/setScale→窗口frame→layout后，完成回调继续保留小图关闭入口。

复用本包已记录的单primary/344上下文类型编译：Swift6.4.2沿Swift5/arm64 macOS13、原SDK及桥接头；单frontend/线程1/no-WMO/nice10/普通磁盘。1.807963208秒、exit0、0错误、1条既有discardableResult警告；waited-children CPU1.000122秒、最大RSS246759424字节，任务树峰值未知。W-044保留淡出期间跨阈值、点击关闭及正常尺寸收起/重显待实机。

原函数清单12890行全部保留，仅Pin文件63行变化：62行坐标+2，hideChrome一行更新体行数/复杂度与本包证据；与当前源码221声明一致。台账补齐59个坐标，两原索引仅同步Pin段及总行数+2，不运行全量清单生成器。原PIN-PREPARE-CHAIN增补另留工作区，不随本包提交。







