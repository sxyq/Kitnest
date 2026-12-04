# Capture实时预览持图声明与收尾证据包

日期：2026-12-04（Asia/Taipei）。唯一源码树：`/Volumes/Lexar/Project/kitnest-performance`，main。本轮初读树：`3bcfadb875ef7a3dc287b93840db8701fcf667b9`。

结论：二维码取消、长图单槽发布、画布和失败收尾继续复用原已交完整函数证据；其实际文件版本没有变化，本轮未形成新源码缺陷。继续补齐六个原表NOT_REVIEWED存储声明及初始化/换图/结束消费者，建议REVIEWED_OK、KEEP；它们不是六个函数执行体。产品源码实际diff为空，源码停写。共享表、模块文档与Git交27处理。

## 原专项四链的实际版本对应

| 文件（相对Features/Capture） | 本轮核得文件最后提交 | 复用的完整证据 |
| --- | --- | --- |
| OCR/QRCodeRecognizer.swift | c8d1b6529defe59c62d69c120e724d2db84cb6c2 | 原手动识码Task交会话取消包；run返回原任务，取消/主线程发布筛选沿原函数体 |
| LongScreenshot/LongScreenshotSession.swift | c798d663b50ff996aada21777a98ecf902f5454f | 原预览单槽/终态清槽/三次采帧失败及finish/cancel完整包 |
| LongScreenshot/LongScreenshotStitcher.swift | 3387219dc3c05edddea1973ee42b8891d1b0c7cc | 原尾部至多500行独立预览及最终画布成图完整包；物理峰值沿原TODO |
| LongScreenshot/LongScreenshotPreviewWindow.swift | 046e90f6f6d6f216112bc4c0db2109d465d4c5f4 | 原最终结果窗换图与关闭包；本轮补下述实时预览字段的逐键证据 |

这些版本与`work/capture-tutorial-ocr-state-c8d1b652.md`“本轮Capture指定链的原成果与现行文件对应”一节一致；旧持图、教程及撤回的&&/||差异不重复修改。首轮Capture范围status为空，相关源码没有未提交差异。CodeGraph已有索引query已定位实时预览类，实际源码作为最终依据。

## 六个原表完整键

原表：`docs/00-总览/数据表/FrsetNext-函数清单.csv`。保留原空reviewed_revision；不把本轮树版本塞回历史字段。以下为存储属性/初始化表达式，has_body=0、lines=0是原表值，真实阅读覆盖声明及其消费者。

```json
[
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
    "owner": "LongScreenshotLivePreviewPanel",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "previous_review_status": "NOT_REVIEWED",
    "previous_reviewed_revision": "",
    "actual_file_revision": "046e90f6f6d6f216112bc4c0db2109d465d4c5f4",
    "review_proposal": "REVIEWED_OK",
    "action": "KEEP",
    "kind": "let",
    "name": "card",
    "signature": "private let card",
    "line": "404"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
    "owner": "LongScreenshotLivePreviewPanel",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "previous_review_status": "NOT_REVIEWED",
    "previous_reviewed_revision": "",
    "actual_file_revision": "046e90f6f6d6f216112bc4c0db2109d465d4c5f4",
    "review_proposal": "REVIEWED_OK",
    "action": "KEEP",
    "kind": "let",
    "name": "imageView",
    "signature": "private let imageView",
    "line": "405"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
    "owner": "LongScreenshotLivePreviewPanel",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "previous_review_status": "NOT_REVIEWED",
    "previous_reviewed_revision": "",
    "actual_file_revision": "046e90f6f6d6f216112bc4c0db2109d465d4c5f4",
    "review_proposal": "REVIEWED_OK",
    "action": "KEEP",
    "kind": "let",
    "name": "sizeLabel",
    "signature": "private let sizeLabel",
    "line": "406"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
    "owner": "LongScreenshotLivePreviewPanel",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "previous_review_status": "NOT_REVIEWED",
    "previous_reviewed_revision": "",
    "actual_file_revision": "046e90f6f6d6f216112bc4c0db2109d465d4c5f4",
    "review_proposal": "REVIEWED_OK",
    "action": "KEEP",
    "kind": "var",
    "name": "suppressed",
    "signature": "private var suppressed",
    "line": "414"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
    "owner": "LongScreenshotLivePreviewPanel",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "previous_review_status": "NOT_REVIEWED",
    "previous_reviewed_revision": "",
    "actual_file_revision": "046e90f6f6d6f216112bc4c0db2109d465d4c5f4",
    "review_proposal": "REVIEWED_OK",
    "action": "KEEP",
    "kind": "var",
    "name": "captionLabel",
    "signature": "private var captionLabel: NSTextField!",
    "line": "462"
  },
  {
    "module": "Capture",
    "file": "Features/Capture/LongScreenshot/LongScreenshotPreviewWindow.swift",
    "owner": "LongScreenshotLivePreviewPanel",
    "has_body": "0",
    "property_kind": "stored",
    "accessors": "",
    "lines": "0",
    "feature_id": "CAPTURE",
    "doc_path": "docs/20-源码实现/Features/Capture/模块说明.md",
    "previous_review_status": "NOT_REVIEWED",
    "previous_reviewed_revision": "",
    "actual_file_revision": "046e90f6f6d6f216112bc4c0db2109d465d4c5f4",
    "review_proposal": "REVIEWED_OK",
    "action": "KEEP",
    "kind": "var",
    "name": "debugInstance",
    "signature": "static var debugInstance: LongScreenshotLivePreviewPanel?",
    "line": "552"
  }
]
```

## 实际声明与逐键结论

```swift
// 404–406
    private let card = FlippedCard()
    private let imageView = NSImageView()
    private let sizeLabel = NSTextField(labelWithString: "")
// 414
    private var suppressed = false
// 462
    private var captionLabel: NSTextField!
// 552
    static var debugInstance: LongScreenshotLivePreviewPanel?
```

- card：每个实时预览面板一个FlippedCard；init 434–443设为contentView并装玻璃。它容纳子视图，不在每次update重新创建图片容器。
- imageView：每面板一个NSImageView；init 445–448加入card。update 498–500把新裁剪图包装为NSImage并覆盖imageView.image；字段本身没有数组或历史图片槽。裁剪图可保留输入图provider，但正常输入已由原stitcher.preview取为尾部至多500行的独立条带，不是整幅长图画布。这里不能把NSImage、CGImage及视图引用分别计成三份像素。
- sizeLabel：只保存当前完整canvasSize对应的宽高字符串（511–512），不保存画布或CGImage；init 450–453加入同一card，update 509–510更新frame。
- suppressed：Bool可见性状态。update 478–484无放置槽时orderOut并返回，保留上一张条带到下一次有效update替换或会话收尾；没有新增图片集合。重新有位置时526恢复false，527起按原规则显示。
- captionLabel：init 455–459创建一个“长截图”文本视图、加入card并存同一对象；update 507–508只改frame。card与captionLabel共同引用该文本视图，不复制图片。
- debugInstance：静态可选强引用，仅在本类debugShow 554–559中赋值。debugShow接受调用者给定图像，可保留比生产条带更大的输入；它是原排障入口，不沿生产startSession赋值。当前定向调用检索在Capture/LongScreenshot及App下未发现对LongScreenshotLivePreviewPanel.debugShow/debugInstance的外部使用；不据此删声明或声称动态入口不存在。本包保留原排障语义。

## 完整函数与直接消费者范围

已完整读取`LongScreenshotLivePreviewPanel.init()` 416–460、`func update(image: CGImage, canvasSize: CGSize? = nil, near selection: NSRect)` 477–535、`static func debugShow(image: CGImage, near selection: NSRect)` 554–559；没有写这些函数。

生产入口/退出消费者实际文件版：`Features/Capture/LongScreenshot/LongScreenshotCoordinator.swift` = `346e5e32bd070953412a9b74b856f165917000c6`（2026-12-04 05:46:45 +0800）。本轮读取完整：

- `private func startSession(appKit: CGRect, displayID: CGDirectDisplayID)` 222–265：242构造实时面板，243仅coordinator.livePreview保存生产期强引用；244–246的session.onPreview使用[weak preview]，不会通过此回调反向强持面板。247–249交回原会话/帧流。原session==nil单行修复已提交，继续保留。
- `private func handleSessionFinished(state: LongScreenshotState, image: CGImage?, dropped: Bool = false)` 282–320：283停stream、284清session；288–290先隐藏、close实时面板，再清livePreview。上述动作发生在switch之前，finished/cancelled/failed均经过同一出口。只有finished且有最终图才302–303复制并打开最终结果窗；取消/失败不会把最后的实时条带交最终结果窗。

链为：原会话后台stitcher.preview → 原enqueuePreview单槽/主线程发布 → onPreview弱面板回调 → update覆盖唯一imageView.image → 会话结束统一close并清coordinator引用。面板init创建为.nonactivatingPanel、ignoresMouseEvents，未改变焦点策略；本轮没有触发任何窗口操作。

这里只确认本方强引用的覆盖/清除出口，不把源码引用清除时机写成已量得的对象析构/驻留下降。瞬时动画与系统绘制可能的持图时长仍属于原实机TODO。

## 实际差异与待量测

业务源码diff：空。本包是新增六个存储声明的实际阅读证据，不标FIXED、不重算原函数审阅，也不修改原共享表。

待量测字段沿原TODO：实时预览换图/收尾后的实际存活对象与驻留变化、最终画布及成图并存峰值、退出/约2GB事件缺少的同进程同时间分配对象关联。本轮没有新现场数据或事件归因。

交付后源码保持停写；由27把六个精确键按原数据结构纳入现有表和模块文档。原27应用线程投递此前明确返回archived，本包留准确路径并经主线程转交，不反复寻找中转。

