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
