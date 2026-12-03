# FloatingClipPrefs.sidebarWidth Double 默认值稳定包

状态：FIXED。源码与本包稳定停写，供27统一整合共享表、模块文档与Git。实机行为沿原TODO。

## 完整原键及实际读取版

源码绝对路径：`/Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/Sources/Features/Clipboard/Floating/FloatingClipboardDesk.swift`。

原CSV完整键：`module=Clipboard,file=Features/Clipboard/Floating/FloatingClipboardDesk.swift,owner=FloatingClipPrefs,kind=var,name=sidebarWidth,signature=public static var sidebarWidth: CGFloat,has_body=1,property_kind=computed,accessors=get|set,line=687,lines=7,complexity=1,feature_id=CLIPBOARD,doc_path=docs/20-源码实现/Features/Clipboard/模块说明.md`。

原记录阅读版为 `1289dc2c7feebd303b28a034d93cb2429c1239c8`，原记录注明作者20、交付 `exec-d03572b4-9947-4aae-9627-850c11c7addc`，待补此属性的具体结论。A本次完整消费者与原因证据由主协调直接提供：687属性、689读取、692保存；SplitSidebarDivider.body的2131/2133；视图716和content的1021、1064–1066。

本次实际文件版为 `0f9849afbc85b968eb9f17d604e19673d4912cb5`，来自该文件最后提交；修改前该文件status及diff均为空。该版保留此前分隔条“起始宽度加累计translation”的实现。本包读取及改动不以项目HEAD代替该文件版。

## 原因与实际最小差异

setter将宽度以Double写入 `floatingClip.sidebarWidth`；原getter的整数默认值190使泛型读取推断为Int，小数宽度会回退。默认值改为190.0，使读取与写入同为Double；仍返回CGFloat并夹在140–280范围。

实际源码diff共 `+1/-1`：

```diff
@@ -686,7 +686,7 @@ public enum FloatingClipPrefs {
     static let sidebarWidthKey = "floatingClip.sidebarWidth"
     public static var sidebarWidth: CGFloat {
         get {
-            let v = CGFloat(Preferences.shared.value(sidebarWidthKey, default: 190))
+            let v = CGFloat(Preferences.shared.value(sidebarWidthKey, default: 190.0))
             return min(280, max(140, v))
         }
         set { Preferences.shared.set(sidebarWidthKey, Double(min(280, max(140, newValue)))) }
```

## 修改前完整属性

```swift
public static var sidebarWidth: CGFloat {
    get {
        let v = CGFloat(Preferences.shared.value(sidebarWidthKey, default: 190))
        return min(280, max(140, v))
    }
    set { Preferences.shared.set(sidebarWidthKey, Double(min(280, max(140, newValue)))) }
}
```

## 修改后完整属性及回读

687–693完整原文：

```swift
public static var sidebarWidth: CGFloat {
    get {
        let v = CGFloat(Preferences.shared.value(sidebarWidthKey, default: 190.0))
        return min(280, max(140, v))
    }
    set { Preferences.shared.set(sidebarWidthKey, Double(min(280, max(140, newValue)))) }
}
```

## 必要消费者与完整回读范围

- `FloatingClipboardDeskView.@Stored private var sidebarWidth: CGFloat`，716：以 `FloatingClipPrefs.sidebarWidth` 初始化。
- `FloatingClipboardDeskView.private var content: some View`，1017–1095已完整回读。1021在宽度小于900时使用160，其他情况下消费保存的sidebarWidth；1064–1066将其用于侧栏frame和SplitSidebarDivider的双向Binding。
- `SplitSidebarDivider.var body: some View`，2115–2136已完整回读；2131使用原dragStartWidth加累计translation并夹至140–280；2133在拖拽结束时调用本属性setter。

对应消费原文：

```swift
@Stored private var sidebarWidth: CGFloat = FloatingClipPrefs.sidebarWidth

let effectiveSidebarWidth: CGFloat = width < 900 ? 160 : sidebarWidth

sidebarPane
    .frame(width: effectiveSidebarWidth)
SplitSidebarDivider(width: $sidebarWidth)
```

完整分隔条body：

```swift
var body: some View {
    Color.clear
        .frame(width: 6)
        .contentShape(Rectangle())
        .overlay(alignment: .center) {
            Rectangle()
                .fill(Color.primary.opacity(isHovering ? 0.4 : 0.18))
                .frame(width: 1)
        }
        .onHover { isHovering = $0 }
        .gesture(
            DragGesture(minimumDistance: 1)
                .updating($dragStartWidth) { _, startWidth, _ in
                    startWidth = startWidth ?? width
                }
                .onChanged { value in
                    width = min(280, max(140, (dragStartWidth ?? width) + value.translation.width))
                }
                .onEnded { _ in FloatingClipPrefs.sidebarWidth = width }
        )
        .help("拖动调整侧栏宽度")
}
```

回读工具实际返回该文件唯一 `+1/-1` hunk。待实机：拖出非整数宽度后重建Desk视图，核对恢复的宽度与保存值一致；原140–280范围及中/窄窗分档沿既有行为。源码到此停写。

## 同轮原包交付定位

- 教程/识码原包及OCRHelper/录制三键：`/Volumes/Lexar/Project/kitnest-performance/work/capture-tutorial-ocr-state-c8d1b652.md`；三键新节始于410行。
- 长图单行来源确证及实际diff：同文件483行起；已定位本原代理成功apply_patch、原完整回读和原稳定包，不再归属未知。
- 玻璃原全文载体：`/Users/sunyiyang/.codex/archived_sessions/rollout-2026-12-03T12-23-49-01a23a24-f13f-7a41-ba6c-7335d7039f0a.jsonl:3390`。
- 存储四入口原包：`/Volumes/Lexar/Project/kitnest-performance/work/storage-window-lifecycle-8daf1e6f.md`。

当前工具未提供正式send_input，尚无27接收回执；本包留当前线程由主协调转交，不使用已失败的App线程投递。

## 本轮整合收尾：已有提交与A六处源码

本包源码及原1–113行已由27整合至 `b4aeaa17130dd88cf261656db3038942c68e56a5`；实际提交包含 getter 的唯一 `+1/-1` 和本包。原读取版 `0f9849afbc85b968eb9f17d604e19673d4912cb5` 保留。本轮读取当前完整属性、布局与分隔条消费者，当前源码保持190.0。

A原完整载体为 `/Users/sunyiyang/Documents/Codex/2026-12-04/git-agents-md-users-sunyiyang-codex/work/A-source-review-handoff.json`。其中 `/six_source_defects` 是改前六处证据；`/implementation_handoff/files` 是四文件FIXED交付，包含 `actual_original_read_file_commit`、`result_read_version`、`complete_native_diff` 和 `readback_functions_and_consumers`。当前已经提交的源码与这批目标一致，沿原作者成果，不重写。

| 完整签名及文件 | A实际改前文件版 | 本轮实际文件版/源码提交 | 本轮完整读取及消费者 |
| --- | --- | --- | --- |
| WhatsNew.swift / WhatsNewCatalog / public static var contentBuild: Int | 399b81f876ea3b101ffbf79603b2b2d37f57b41e | 18df3ec972e0edd931373639f47fbb2623ca3e20 | 61–65；cachedFeed/currentBuild，原兼容contentVersion；接受Int与String数字 |
| WhatsNew.swift / WhatsNewCatalog / private static var remoteEntries: [WhatsNewEntry] | 399b81f876ea3b101ffbf79603b2b2d37f57b41e | 18df3ec972e0edd931373639f47fbb2623ca3e20 | 76–87；entries70–74→grouped103–111→WhatsNewView241；feed build仅等于安装build时采用，空结果复用localEntries |
| CalendarSectionView.swift / CalendarSectionView / private var activeWindow: NSWindow? | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | 4cc2454a4ca74bca5601ff828bc7a8a56b94547d | 312–314；body67–102→CalendarWindowAnchor357–362，installScrollMonitor288–303与remove305–309；比较卡实际scrollHostView.window |
| FileNameIndex.swift / FileNameIndex / private static let skipPrefixes: [String] | 84d17ca7986f007dc28ff1977f8987d73eb53e3d | 4cc2454a4ca74bca5601ff828bc7a8a56b94547d | 完整闭包403–408；walk411–450按等值/目录边界排除；与cacheDir69共用AppDirectories.sub("file-index")，Support.swift508–544保留DEBUG及两类覆盖目录 |
| SearchSectionView.swift / WebSearchResult / var host: String | 98af7c885432bfc0a6e0b5de88a2e2cb544b15d0 | 4cc2454a4ca74bca5601ff828bc7a8a56b94547d | 333–336；1444/1468为结果行文本；仅hasPrefix("www.")才dropFirst(4)，url原值保持 |
| SearchSectionView.swift / SearchSectionView / private var searchField: some View | 98af7c885432bfc0a6e0b5de88a2e2cb544b15d0 | 4cc2454a4ca74bca5601ff828bc7a8a56b94547d | 984–1046；onSubmit1006–1012按isLocalPathQuery647分流；完整performWebSearch2124–2150及scheduleSearch2205–2261；真实网页出口保留路径拒绝，设置预览沿原分支 |

本轮通过实际git show取得 `18df3ec9` 的两处diff、`4cc2454a` 的四处diff，当前四文件工作区无差异；原CSV六键均已为FIXED。执行体来源、原行号和原阅读版继续使用A文件，不将此次当前文件版覆盖原字段。上述六处与sidebarWidth源码到此停写。
