# Clipboard五键稳定源码包

日期：2026-12-04（Asia/Taipei）。唯一源码树：`/Volumes/Lexar/Project/kitnest-performance`，分支main。

源码已停写；五键状态FIXED，四文件合计+5/-5（含一行紧邻展示示例注释）。本作者不执行编译、测试、UI或性能量测；编译和共享资料/Git由27统一处理。airDropFileURLCandidate继续NEEDS_FIX。

## 实际阅读版本

本轮初读树：`2ca638d24500e4dc62c71044ad38d256b4dcf326`。四文件初读时均无未提交差异，以下分别记录其实际文件提交；不是把树提交替换为原审阅版。修复后完整函数及必要消费者已一次读回，行号均未移动。

| 实际文件（相对apps/FrsetNext/Sources） | 文件阅读版 | 完整体 |
| --- | --- | --- |
| Features/Clipboard/Store/ClipboardManager.swift | 83e241916e4dda916ec3ae2eb5ddd0041f3c2425 | 1207-1216 |
| Features/Clipboard/Store/ClipboardRepository.swift | b30e638de7365cc951f9f3b27a53afe4bd87e29e | 569-574 |
| Features/Clipboard/UI/ClipboardPreviewWindow.swift | 115af419d7d256477f876b8b7519c28f970190a2 | 642-650 |
| Features/Clipboard/UI/ClipboardSectionView.swift | 0f00f957bfc80946ee0516fb2d7412295f0f78fa | 551-572、595-630 |

原六行来自`docs/00-总览/数据表/FrsetNext-函数清单.csv`的当前NEEDS_FIX记录；本包保存原reviewed_revision，不改原表。项目/目录规则已读，Clipboard树下没有额外AGENTS；完整读取项目kitnest-perf-lens、fast-anything及review-governance，并依CodeGraph技能复用现有索引status/query，未重建索引。

## 五个完整键

```json
[
  {
    "module": "Clipboard",
    "has_body": "1",
    "feature_id": "CLIPBOARD",
    "doc_path": "docs/20-源码实现/Features/Clipboard/模块说明.md",
    "file": "Features/Clipboard/Store/ClipboardManager.swift",
    "owner": "String",
    "kind": "var",
    "name": "lineCount",
    "signature": "var lineCount: Int",
    "property_kind": "computed",
    "accessors": "get",
    "line": "1207",
    "lines": "10",
    "previous_review_status": "NEEDS_FIX",
    "previous_reviewed_revision": "2d3b05abb92708126de57731f4ac84952d6f57f8",
    "source_status": "FIXED"
  },
  {
    "module": "Clipboard",
    "has_body": "1",
    "feature_id": "CLIPBOARD",
    "doc_path": "docs/20-源码实现/Features/Clipboard/模块说明.md",
    "file": "Features/Clipboard/Store/ClipboardRepository.swift",
    "owner": "String",
    "kind": "var",
    "name": "firstLineBrief",
    "signature": "var firstLineBrief: String",
    "property_kind": "computed",
    "accessors": "get",
    "line": "569",
    "lines": "6",
    "previous_review_status": "NEEDS_FIX",
    "previous_reviewed_revision": "2d3b05abb92708126de57731f4ac84952d6f57f8",
    "source_status": "FIXED"
  },
  {
    "module": "Clipboard",
    "has_body": "1",
    "feature_id": "CLIPBOARD",
    "doc_path": "docs/20-源码实现/Features/Clipboard/模块说明.md",
    "file": "Features/Clipboard/UI/ClipboardPreviewWindow.swift",
    "owner": "ClipboardPreviewWindowView",
    "kind": "var",
    "name": "displayTitle",
    "signature": "private var displayTitle: String",
    "property_kind": "computed",
    "accessors": "get",
    "line": "642",
    "lines": "9",
    "previous_review_status": "NEEDS_FIX",
    "previous_reviewed_revision": "2d3b05abb92708126de57731f4ac84952d6f57f8",
    "source_status": "FIXED"
  },
  {
    "module": "Clipboard",
    "has_body": "1",
    "feature_id": "CLIPBOARD",
    "doc_path": "docs/20-源码实现/Features/Clipboard/模块说明.md",
    "file": "Features/Clipboard/UI/ClipboardSectionView.swift",
    "owner": "ClipboardRow",
    "kind": "var",
    "name": "detailText",
    "signature": "private var detailText: String?",
    "property_kind": "computed",
    "accessors": "get",
    "line": "551",
    "lines": "22",
    "previous_review_status": "NEEDS_FIX",
    "previous_reviewed_revision": "fe70399236af2fdecccbce3844584ff923eb240c",
    "source_status": "FIXED"
  },
  {
    "module": "Clipboard",
    "has_body": "1",
    "feature_id": "CLIPBOARD",
    "doc_path": "docs/20-源码实现/Features/Clipboard/模块说明.md",
    "file": "Features/Clipboard/UI/ClipboardSectionView.swift",
    "owner": "ClipboardRow",
    "kind": "func",
    "name": "imageSizeText",
    "signature": "private static func imageSizeText(at path: String) -> String?",
    "property_kind": "",
    "accessors": "",
    "line": "595",
    "lines": "36",
    "previous_review_status": "NEEDS_FIX",
    "previous_reviewed_revision": "fe70399236af2fdecccbce3844584ff923eb240c",
    "source_status": "FIXED"
  }
]
```

## 具体原因与最小修改

1. `String.lineCount`按Character前进。CRLF在Swift String中是一个Character，原条件只匹配LF；仅增加CRLF比较。空串0、已有LF、末尾换行计入末行、单独CR的原语义不变。
2. `String.firstLineBrief`原以LF Character分割；只将谓词补为LF或CRLF。maxSplits=1、默认忽略空分段、trim、80字符与省略号/空串回退沿用原实现。
3. `ClipboardPreviewWindowView.displayTitle`同样补LF/CRLF分隔；aliasTitle优先于title，缺标题才读content，首个非空分段及80字符截取保持。
4. `ClipboardRow.imageSizeText(at:)`取ImageIO PixelWidth/PixelHeight却拼pt；只将后缀改px并同步相邻subline示例。缓存上限、负缓存、UTType判定、读盘及数值不变。
5. `ClipboardRow.detailText`通过原imagePixelSize两入口消费该辅助函数；其完整体不需要直接修改，图片及文件图片两个分支都获得px。因此五键对应四处业务行改动，不重复改两条消费分支。

## 必要消费者与执行时机

- `ClipboardManager.writeToDatabase(_ result: ClipboardReadResult)` 361–466完整读过，402–412在既有持久化串行队列内将长正文的lineCount写入fullTextLineCount；`saveContent(dedupeKey:newContent:aliasTitle:completion:)` 923–982完整读过，queue.async中959–974计算并调用repository.updateContent；`ingestToolOutput(text:sourceToolKeyword:analyticsId:)` 1027–1074完整读过，queue.async中1040–1062同时消费lineCount和firstLineBrief。没有新增队列或任务。
- `ClipboardRepository.updateContent(dedupeKey:content:textPath:richTextPath:charCount:lineCount:storageBytes:aliasTitle:)` 328–362完整读过，351保存行数、353保存首行标题。makeItem 482–513的501从full_text_line_count读取，bindings 515起的536保存原字段。编辑窗`ClipboardItemEditWindowController.statText(_ item: ClipboardItem) -> String` 118–125完整读回，122显示行数；不改历史数据库记录或正文。
- `ClipboardPasteboardReader.readRichText(types:source:)` 156–182、`normalizeHTML(_ result: ClipboardReadResult) -> ClipboardReadResult?` 185–209、`capturedTextResult(_ text: String, sourceApp: String?) -> ClipboardReadResult?` 218–235、`readURL(types:source:)` 251–259和`textResult(_:sourceApp:subtitle:)` 317–326分别消费firstLineBrief作为文本/富文本/URL标题；Reader沿原轮询读取，normalizeHTML沿原持久化队列，不改正文或回调。
- `FavoritesStore.swift`内的`FavoritesView.rebuildEntries(items: [ClipboardItem], references: [FavoriteReference])`（`@MainActor private func`）314起的319使用content.firstLineBrief作为标题末级来源。预览窗`ClipboardPreviewWindowView.header` 446起的453消费displayTitle；SwiftUI按原窗口刷新求值。
- `ClipboardRow.detailText` 551–572 → `imagePixelSize() -> String?` 574–578 / `imagePixelSize(at path: String) -> String?` 580–582 → `imageSizeText(at:)`；`subline` 545–549消费detailText，原行body 478展示subline。原展示仍为像素宽×高，仅单位名称改px，不转成点数或更改DPI。

## 完整函数前后

### Features/Clipboard/Store/ClipboardManager.swift

完整范围：1207-1216。

修改前：

```swift
    var lineCount: Int {
        if isEmpty { return 0 }
        var count = 0
        var index = startIndex
        while index < endIndex {
            if self[index] == "\n" { count += 1 }
            index = self.index(after: index)
        }
        return count + 1
    }
```

修改后（已回读）：

```swift
    var lineCount: Int {
        if isEmpty { return 0 }
        var count = 0
        var index = startIndex
        while index < endIndex {
            if self[index] == "\n" || self[index] == "\r\n" { count += 1 }
            index = self.index(after: index)
        }
        return count + 1
    }
```

### Features/Clipboard/Store/ClipboardRepository.swift

完整范围：569-574。

修改前：

```swift
    var firstLineBrief: String {
        let line = split(separator: "\n", maxSplits: 1).first.map(String.init) ?? self
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 80 { return String(s.prefix(80)) + "…" }
        return s.isEmpty ? (self.isEmpty ? "" : String(self.prefix(80))) : s
    }
```

修改后（已回读）：

```swift
    var firstLineBrief: String {
        let line = split(maxSplits: 1, whereSeparator: { $0 == "\n" || $0 == "\r\n" }).first.map(String.init) ?? self
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 80 { return String(s.prefix(80)) + "…" }
        return s.isEmpty ? (self.isEmpty ? "" : String(self.prefix(80))) : s
    }
```

### Features/Clipboard/UI/ClipboardPreviewWindow.swift

完整范围：642-650。

修改前：

```swift
    private var displayTitle: String {
        if let alias = item.aliasTitle, !alias.isEmpty { return alias }
        if let title = item.title, !title.isEmpty { return title }
        let text = item.content ?? ""
        // 2026-11-30：标题只用首个非空行，不拆完整正文，也不复制整行后再截到80字。
        let firstLine = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
            .first ?? "（空内容）"
        return String(firstLine.prefix(80))
    }
```

修改后（已回读）：

```swift
    private var displayTitle: String {
        if let alias = item.aliasTitle, !alias.isEmpty { return alias }
        if let title = item.title, !title.isEmpty { return title }
        let text = item.content ?? ""
        // 2026-11-30：标题只用首个非空行，不拆完整正文，也不复制整行后再截到80字。
        let firstLine = text.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
            .first ?? "（空内容）"
        return String(firstLine.prefix(80))
    }
```

### Features/Clipboard/UI/ClipboardSectionView.swift

完整范围：551-572。

完整体保持，修复由原辅助函数提供：

```swift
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
```

完整范围：595-630。

修改前：

```swift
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
            let text = "\(width)×\(height) pt"
            sizeTextCache.setObject(text as NSString, forKey: path as NSString)
            return text
        }
    }
```

修改后（已回读）：

```swift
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
```

## 实际完整差异

```diff
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardManager.swift b/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardManager.swift
index 92ecfeed..f4e5a16c 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardManager.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardManager.swift
@@ -1209,7 +1209,7 @@ extension String {
         var count = 0
         var index = startIndex
         while index < endIndex {
-            if self[index] == "\n" { count += 1 }
+            if self[index] == "\n" || self[index] == "\r\n" { count += 1 }
             index = self.index(after: index)
         }
         return count + 1
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardRepository.swift b/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardRepository.swift
index b523b0b0..207d8904 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardRepository.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/Store/ClipboardRepository.swift
@@ -567,7 +567,7 @@ public final class ClipboardRepository: @unchecked Sendable {
 extension String {
     /// 首行摘要作为 title
     var firstLineBrief: String {
-        let line = split(separator: "\n", maxSplits: 1).first.map(String.init) ?? self
+        let line = split(maxSplits: 1, whereSeparator: { $0 == "\n" || $0 == "\r\n" }).first.map(String.init) ?? self
         let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
         if s.count > 80 { return String(s.prefix(80)) + "…" }
         return s.isEmpty ? (self.isEmpty ? "" : String(self.prefix(80))) : s
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardPreviewWindow.swift b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardPreviewWindow.swift
index ac054cfb..0e8668e9 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardPreviewWindow.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardPreviewWindow.swift
@@ -644,7 +644,7 @@ struct ClipboardPreviewWindowView: View {
         if let title = item.title, !title.isEmpty { return title }
         let text = item.content ?? ""
         // 2026-11-30：标题只用首个非空行，不拆完整正文，也不复制整行后再截到80字。
-        let firstLine = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
+        let firstLine = text.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
             .first ?? "（空内容）"
         return String(firstLine.prefix(80))
     }
diff --git a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift
index 07928c53..25accedd 100644
--- a/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift
+++ b/apps/FrsetNext/Sources/Features/Clipboard/UI/ClipboardSectionView.swift
@@ -541,7 +541,7 @@ public struct ClipboardRow: View {
         return ClipboardAppIconCache.icon(forAppName: name)
     }
 
-    /// 副行：「3分钟前 · 341 个字符」/「1分钟前 · 291×465 pt」/「1分钟前 · rgb(24,24,24) · /picker」
+    /// 副行：「3分钟前 · 341 个字符」/「1分钟前 · 291×465 px」/「1分钟前 · rgb(24,24,24) · /picker」
     private var subline: String {
         var parts: [String] = [item.timestamp.relativeText]
         if let detail = detailText, !detail.isEmpty { parts.append(detail) }
@@ -623,7 +623,7 @@ public struct ClipboardRow: View {
                 sizeTextCache.setObject("" as NSString, forKey: path as NSString)
                 return nil
             }
-            let text = "\(width)×\(height) pt"
+            let text = "\(width)×\(height) px"
             sizeTextCache.setObject(text as NSString, forKey: path as NSString)
             return text
         }
```

## 第六键：AirDrop业务选择待定

```json
{
  "module": "Clipboard",
  "has_body": "1",
  "feature_id": "CLIPBOARD",
  "doc_path": "docs/20-源码实现/Features/Clipboard/模块说明.md",
  "file": "Features/Clipboard/UI/ClipboardSectionView.swift",
  "owner": "ClipboardItem",
  "kind": "var",
  "name": "airDropFileURLCandidate",
  "signature": "public var airDropFileURLCandidate: URL?",
  "property_kind": "computed",
  "accessors": "get",
  "line": "218",
  "lines": "13",
  "review_status": "NEEDS_FIX",
  "reviewed_revision": "fe70399236af2fdecccbce3844584ff923eb240c"
}
```

当前完整getter（218–230）保持：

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
```

生产入口`ClipboardPasteboardReader.readFiles(types:source:)` 127–152完整读过，140–141把多个文件路径按LF连接成content，同时保留fileURLs。现候选getter把整段content构成单个URL；233–236的airDropFileURL仅在该单路径存在时返回。SwiftUI菜单`ClipboardRowMenuContent.actions` 338–345按候选启用，点击失败会提示文件不在原位置；AppKit菜单`ClipboardTableHostView` 953–957按airDropFileURL是否存在启用。两个消费者当前均向frsetAirDropFiles投递`[url]`，不会把条目中每个文件分别投递。

待选业务分支：①仅取首文件，维持单URL接口；②投递条目全部文件，需要调整两个直接菜单消费者传URL数组。用户本轮已明确暂不选择，故不修改该getter或菜单，也不新增保护分支或备用路径。第六键不得随本包记FIXED。

## 交付边界

本作者四个源码文件已停写，稳定差异为上文+5/-5。源码状态仅FIXED；编译由27统一，真实交互、性能沿原TODO。本包供27同步原五行、原模块资料并分包提交；不把相同辅助函数修复重复计算为两次源码修改。主线程仅需本路径与实际diff。

## 当前原六键整合后状态（读取树b3d41cfd）

本节是在原稳定包后追加的当前核对，原1节阅读树`2ca638d24500e4dc62c71044ad38d256b4dcf326`、原文件阅读版、原完整前后函数/消费者及原+5/-5差异保留，不改成当前HEAD。

本轮实际读取树：`b3d41cfd52d0e4d796bf0549cacfbab064c6442d`。本轮过滤原CSV的module=Clipboard以及file前缀Features/Clipboard/，两种范围的NEEDS_FIX并集均只有1键，具体为下表airDropFileURLCandidate；另外五键已FIXED。全Clipboard原表状态计数：REVIEWED_OK=560、NOT_REVIEWED=486、NEEDS_MEASUREMENT=5、FIXED=31、NEEDS_FIX=1。计数只是本轮原表状态，不据此宣称剩余未审键已完成。

### 原六键的现行原表记录

完整键沿本包原JSON；共同module=Clipboard、feature_id=CLIPBOARD、doc_path=docs/20-源码实现/Features/Clipboard/模块说明.md。file列前缀为Features/Clipboard/；computed键的has_body=1/property_kind=computed/accessors=get，imageSizeText是func/has_body=1且两个属性字段为空。表内line+lines及reviewed_revision保留原CSV值。

| file | owner | kind | signature | line+lines | 当前review_status | 当前reviewed_revision |
| --- | --- | --- | --- | --- | --- | --- |
| Store/ClipboardManager.swift | String | var | `var lineCount: Int` | 1207+10 | FIXED | `83e241916e4dda916ec3ae2eb5ddd0041f3c2425+WORKTREE:CLIPBOARD-CRLF-PX` |
| Store/ClipboardRepository.swift | String | var | `var firstLineBrief: String` | 569+6 | FIXED | `b30e638de7365cc951f9f3b27a53afe4bd87e29e+WORKTREE:CLIPBOARD-CRLF-PX` |
| UI/ClipboardPreviewWindow.swift | ClipboardPreviewWindowView | var | `private var displayTitle: String` | 642+9 | FIXED | `115af419d7d256477f876b8b7519c28f970190a2+WORKTREE:CLIPBOARD-CRLF-PX` |
| UI/ClipboardSectionView.swift | ClipboardItem | var | `public var airDropFileURLCandidate: URL?` | 218+13 | NEEDS_FIX | `fe70399236af2fdecccbce3844584ff923eb240c` |
| UI/ClipboardSectionView.swift | ClipboardRow | var | `private var detailText: String?` | 551+22 | FIXED | `0f00f957bfc80946ee0516fb2d7412295f0f78fa+WORKTREE:CLIPBOARD-CRLF-PX` |
| UI/ClipboardSectionView.swift | ClipboardRow | func | `private static func imageSizeText(at path: String) -> String?` | 595+36 | FIXED | `0f00f957bfc80946ee0516fb2d7412295f0f78fa+WORKTREE:CLIPBOARD-CRLF-PX` |

五键已整合到实际提交`4f2ed858167a656868659de866702b3407a3de1a`（2026-12-04 09:10:23 +0800，fix(clipboard): 补CRLF与像素单位并闭合五键记录）；四源码文件当前最后提交都是该值。该提交在Clipboard四源码文件的实际差异是+5/-5，与原稳定包吻合，detailText仍为辅助函数消费者而非重复改写。已完成五键不重改、原编译/实机状态不重算。

### 唯一剩余键的当前完整因果

剩余完整键：module=Clipboard,file=Features/Clipboard/UI/ClipboardSectionView.swift,owner=ClipboardItem,kind=var,name=airDropFileURLCandidate,signature=public var airDropFileURLCandidate: URL?,has_body=1,property_kind=computed,accessors=get,line=218,lines=13,feature_id=CLIPBOARD,doc_path=docs/20-源码实现/Features/Clipboard/模块说明.md。

原审阅版`fe70399236af2fdecccbce3844584ff923eb240c`保留；本轮实际源码文件版是`4f2ed858167a656868659de866702b3407a3de1a`。完整getter218–230及直接getter airDropFileURL233–236已按当前源码读取，内容与本包原保留版本一致。真实缺陷仍为至少两个文件时，.file分支224将整段content当成一个URL路径，233–236对这个复合路径做存在性判断。

当前生产者实际文件版：`Store/ClipboardPasteboardReader.swift`=`25670d106e59b4f5095ab9bae6bc98f1116c03df`。完整`private func readFiles(types: [NSPasteboard.PasteboardType], source: String?) -> ClipboardReadResult?`127–152已读：130–136收集文件URL，140–141用LF拼接多个path到content，145–151同时保留fileURLs数组。没有把多文件content当成已经分开的URL数组。

直接消费者沿原完整菜单证据，当前重新定位完整AirDrop动作闭包：

- `UI/ClipboardSectionView.swift`文件版4f2ed858；`ClipboardRowMenuContent.actions`320内的338–346：候选非nil时启用，点击求airDropFileURL；失败Toast后返回，成功只投递`[url]`。
- `UI/ClipboardTableHostView.swift`文件版`0f00f957bfc80946ee0516fb2d7412295f0f78fa`；`presentMenu`916内的953–958：按airDropFileURL启用，点击再次取单URL，再只投递`[url]`。
- 两处通知均为.frsetAirDropFiles，userInfo的urls数组当前只有该单个url。多个选中文件不会由这两处自动展开逐个投递。

待决业务字段：**每条目AirDrop发送范围=仅首文件/条目全部文件**。选择首文件可维持单URL入口；选择全部文件需同步改变候选/投递入口和两个菜单消费者。原用户已明确暂不选这两支，本轮没有新的业务选择，继续NEEDS_FIX；不擅自实现其中一支，也不加备用路径。因果已由源码确认，不把业务未决改记为量测问题。

### 本轮实际差异与停写交付

本轮Clipboard源码差异：+0/-0；该源码范围当前git status为空。本轮只追加本包此节，未新增FIXED，不触碰共享CSV、台账、模块文档或Git写入。源码继续停写。

本轮没有其余可处理的NEEDS_FIX键；五项NEEDS_MEASUREMENT仍沿原状态及实机TODO，未扩大到别的偏好/业务或新建审阅表。原Trackpad/Manual/Onboarding/Screenshot/侧栏宽度均不重做。

交主线程供转27，当前原表、五键已整合提交、唯一AirDrop业务余项均在此。原27应用投递此前返回archived，继续采用当前主线程转交，不重复该失败路由。


