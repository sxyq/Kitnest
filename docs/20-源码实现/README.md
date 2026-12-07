# 20-源码实现

## 2026-12-07 AMD遗留工具与原声明解析入口

Noether的`AMD-TOOLS-READONLY`完整包（线程`01a24aa0-3fa9-72b3-8a58-e630c07aa397`，已停写）全文覆盖`apps/FrsetNext/tools/{amd_inject_smoke,amd_mcpui_probe,amd_mirror_smoke}/main.swift`共440行。前两文件实际阅读版为`a36785ea43ffd3862363680ee45d7686af3d24fc`，mirror为`c03f4f9e3e28a12f44cb287e7c8c96eea7804f88`。原非Swift清单按现有`existing_test`列20/29/24共73键：19个函数/构造体、1个computed、8个stored_closure、3个顶层、42个stored；闭包包括3个立即执行serial、1个保存后同步调用的flagsOf、4个同步filter/compactMap初始化。原64键的映射保留，`obj`原误分类与分支完整证据在原注记中保存，补入`outPipe`及已全文读取的8个分支局部绑定；不扩展到所有函数局部变量。

三项未改问题按5个完整键保留`NEEDS_FIX`：inject顶层和summary的统一至少6条门槛不适用于仅1条的AMD_KEY和仅5条的AMD_FOCUS；mcpui顶层及lines存在global reader写入与主线程读取的数组数据竞争；mirror顶层exit只看enqueued，而summary还要求gotConfig和readyForDisplay。其他68键逐项保留实际已读实现与消费者。三者均为遗留独立工具，`build.sh`实际版`93ad7166ddbc7a7e0cade4ac3c20f33f903bfccb`只采Sources；两smoke依赖Channel/Decoder已在`13c6769a5270a6b6491bb9375da003b9d2833e4c`删除。原命令的当前依赖、mcpui设备/root/helper环境与远端进程退出状态另列未知，不归作当前App故障。

同日Noether只读入口续证据（稳定消息`msg_0371ccdb8c5f5ac3016b16bf69d80c87d09aee7b714b420b3d`）：inject/mcpui实际文件版仍为`a36785ea43ffd3862363680ee45d7686af3d24fc`，mirror仍为`c03f4f9e3e28a12f44cb287e7c8c96eea7804f88`；定向`build.sh`、`check.sh`与`tools/TransferDock`范围，未见三工具构建调用，已删除Channel/Decoder的范围内引用只留两smoke。mcpui独立入口使用本机adb经root启动外部APK的McpUiMain。三文件源码差异0，原64键映射、现73键及5项NEEDS_FIX、existing_test分类和依赖删除事实保持；本轮未运行或修改遗留工具，不计当前App故障。

原正式生成路径最小修改：`non_swift_func_table.scope_of/collect/main`分类三工具、递归app/tools并避免直属重复，`--files`保留非目标原行顺序及字段；共享`func_table.scan_file/property_details`按括号层级拆同行绑定，并区分跨行条件体与初始化闭包。5个改动函数完整体、真实入口和读写消费者已复读，实际阅读身份为`d91d1010acd76f2f33a7b5c0bc7d80dbdbd34c9c+WORKTREE`，旧版本及全文保留在原审查记录。

主Sources语法影响仅2文件：StatsDataProvider的ChildRec/Acc净增6个stored身份，沿B的`monitor_stored_stats_provider_increment`与实际文件版`cc463efb53513bd522486d161a2791285464855d`初始化/累加/排名/输出证据；OCRHelper的image/crop沿24完整guard及直接消费、实际版`e7facb517cd3fc10a446030a855c7101454bc111`改为stored条件绑定。原合并签名证据留在审查记录与台账历史，新增执行体0。产品源码与既有编译输入不变，原量测TODO全部保留。

## 2026-12-06 工具读写与归档提取证据

`tools/func_table.py`当前文件版`fbd615c678ac52405304b0a6f729d5d014d80cd1`补记`read_csv(path)`与`write_csv(path, rows, fieldnames)`。前者以`newline`保留CSV字段内换行；后者复用未变化记录的原始表示，只重写发生变化的记录。调用路径包括函数表生成器、台账与reconcile工具，均为离线串行资料处理。

归档脚本`docs/90-历史归档/性能审计/extract_ast_csv.py`按文件版`d1e2115f18a656ea87a93d6f13a6160263f5b8c5`记录`swift_scope_stack`、`count_params`及顶层执行，共2个函数和1个顶层项。108行脚本导入时即遍历并写CSV，`ROOT`/`OUT`仍指向旧`frset-rebuild`目录，且没有`__main__`保护；这是历史归档脚本，不作为现行工具入口。

## 2026-12-04 工具Swift二十七个存储原键

B稳定tools_swift_stored_complete_increment进入原非Swift清单及原审查记录/台账/属性表：tools/pasteboard_backup.swift十二键实际版3de45398b5a3ec57b8694174bbb141437b7676c6，tools/shotkit.swift十五键实际版9716aac9cf0aa329f48f354190f813451d22ebc8，均REVIEWED_OK/has_body0。source_scope=tool，顶层及while/do局部值沿原stored身份，单列为现有第一方工具，不计普通生产入口或新增执行体。

pasteboard_backup由capture_latest_shots.py调用，save逐item/type保存Data与meta，restore重建items后写回剪贴板，临时值随脚本结束退场。shotkit原入口可打开Kitnest深链，15秒内找窗、80ms间隔，settle后按同windowID再取窗并captureImage→NSBitmapImageRep→PNG写出；没有持续SCStream。包中bundleID仅供失败文案，实际窗口按安装路径筛选。上述为原调用和持有证据，现有脚本完整体及索引复用。

## 2026-12-04 MemoryHelper与OCRHelper二十八个存储声明

B稳定helpers_stored_complete_increment按完整原键进入原四表：MemoryHelper/main.swift十键实际版8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e，OCRHelper/main.swift十八键实际版e7facb517cd3fc10a446030a855c7101454bc111。均has_body0/stored/REVIEWED_OK，独立helper顶层值不计新执行体，旧入口完整证据和索引复用。

MemoryHelper沿版本1、固定socket与授权UID接入，daemon串行accept→鉴权→处理→close；监听fd在serve退出defer关闭。optimize-memory原critical成功后保持3秒再恢复normal及purge，daemon生命周期归既有LaunchDaemon。OCRHelper接五条路径，先读FOCR1像素与boxes，空框输出空结果即退出、不加载模型；其余逐框串行识别并输出JSON后退出，raw/pixels/CGImage/模型/数组随该进程退场。主App原超时分支terminate并waitUntilExit，临时目录沿PPOCROCREmote.defer移除；此包只记录现入口与资源出口。

## 2026-12-04 Manual45个存储原键

原20稳定JSON三段按完整身份导入原四表：ManualView16、ManualDocument17、ManualDemoView12，均`REVIEWED_OK/KEEP`、`has_body=0/lines=0`，新增执行体0。各键保留自己的`read_revision`、声明范围、真实初始化/赋值来源、直接消费者及共同执行上下文；通知声明仍沿原CSV owner=Notification，原实际extension Notification.Name身份另留证据。

正文/步骤、搜索索引、教程示例、绑定与展开状态按原生产消费保存，不从存储声明新增函数阅读数。原清单更新45行，审查记录及台账各补45行，属性表复用44行并补1行；四表每个原键各匹配1条。声明数及原索引输入不变，交互与性能沿原TODO。

## 2026-12-04 非Swift定向生成保留原文档映射

`tools/non_swift_func_table.py` 的main在规则未给出feature_id/doc_path时保留同完整键的原人工值；有正式映射则继续使用规则。该处沿文件版7283ef1f加本工作区差异完整复读，按FIXED记录；原审阅字段仍经apply_reviews合并，CSV读写沿现有串行限速实现。此变更不解析或重标业务函数的审阅结论。

## 2026-12-04 官网site.js完整稳定批次

B的`reviewer-b-website.json/site_stable_delivery`六个稳定批次覆盖当前216个函数体及1个顶层入口。按完整原键和当前声明一一绑定：函数191 `REVIEWED_OK`、23 `FIXED`、2 `NEEDS_MEASUREMENT`；顶层单列`REVIEWED_OK`。188个完整函数体与原阅读内容相同，保留Turing原a33283a0；有差异子体沿20实读3c4585bd及预览补包caba11e0，不用当前提交替换原阅读版。

现有非Swift生成器仅定向更新site.js，219个交付条目对应217个现行键与2个已删除旧键；两个新函数按其完整正式声明入表，旧回调保留删除去向，不计现行函数。高光/Markdown、下载清单、焦点与复制、预览事件的原修复证据逐键登记。pointermove布局读写与展开问答resize的两项量测沿原TODO，网页UI与性能暂缓。

## 2026-12-04 OCRHelper四个无体桥接声明

原B稳定字段c_objc_ocrhelper_declaration_increment：ocr_bridge.h全文1–19、实际版e7facb517cd3fc10a446030a855c7101454bc111；FSPPOCRSessionCreate/Destroy/Run/Free四键以本头完整身份记DECLARATION，原NOT_REVIEWED及has_body0保留，feature_id=OCRHELPER和原doc_path沿用。定义复用首23包同四个frset_ocr_onnx.m完整证据，新执行体0；FSPPOCRSession是typedef，不另计函数。

当前链为OCRService.thorough后台→PPOCROCREmote→helper按行同步处理→PPOCROCR→项目自有ORT包装；build.sh216–246独立编译并以本头导入。主App的FrsetStatsBar.h同名四声明另有完整身份，定义不重复计数。onnxruntime_c_api.h及运行库为第三方依赖；原取消/退出、图像持有及内存TODO保留。

## 2026-12-04 OCRHelper两条件绑定

原24稳定包按e7facb51实际全文补齐`main.swift`的`let image`及`let crop`两个完整原键、thorough→PP-OCR helper入口、逐行同步推理、仅文本JSON回传和父侧取消终止/清理链，均`REVIEWED_OK`。原表`stored_closure/init`语法字段保留，实际为guard绑定；裁图引用全幅来源，helper正常exit/fail结束生命周期。物理驻留及约2GB现场缺字段沿Capture原文档。

## 2026-12-04 Manual三文件15个执行属性原证据

原20的ManualDemoView四键、ManualDocument一键及ManualView十个未审键已按完整原键导入三表，均记`REVIEWED_OK`。原读取版分别为`8ebb2ff3b389a4c8285f53c31d6b0bd0ea1e9c7e`、`6778a941de13b6fc94a34392b68f1bc7da4a37e4`、`0f00f957bfc80946ee0516fb2d7412295f0f78fa`；完整执行范围、正文/步骤生产者、搜索索引及直接视图消费者逐键保留。

与原版本比较，前两文件无差异；ManualView仅有已提交`8daf1e6f`的空白搜索判定改动，该`isExpanded`键继续沿原`FIXED`，本包不重复源码结果。Manual有体未审至此为0；交互及性能沿原TODO。

## 2026-12-04 官网motion完整键导入

沿B稳定文件包合入 FRONT/assets/motion.js 的19个函数/回调/初始化IIFE键和1个顶层入口。19键含18 REVIEWED_OK与reveal原FIXED；顶层只调用主IIFE，不另计独立业务函数。原Turing实际阅读版a0ef2732保留，reveal采用原完整改后体及实际修复阅读版，顶层入口按B实际读取656f1143补齐；文件最后提交caba11e0只用于源码定位。

原共享令牌、四档弹簧求解及动作函数沿完整体与消费链保留，不从初始化常量推算运行热点。原包证据为 reviewer-b-website.json.files[motion]；site.js现按上节独立稳定交付导入。源码本包无新增差异，UI/性能继续原TODO。

## 2026-12-04 台账工具顶层与现行入口补证

原A增量覆盖 `tools/rebuild_ledger.py` 两个完整键：顶层复用Hooke按7283ef1f读取的未变全文，静态EVIDENCE及别名映射属于维护元数据，不形成Swift阅读证据；main及5个必要辅助函数按现行文件版9cc95792补读。条件入口在全部顶层构造后调用main，导入本身不执行main。

main从原函数CSV、台账和人工审查记录重锚；以完整键及has_body区分声明和执行体，旧历史行保留，新声明记DECLARATION、无人工证据的执行体记NOT_REVIEWED。现行main不解析--strict，也不会因存在未读行返回非零；原FIXED状态保留。实际证据沿A-source-review-handoff.json.ledger_top_level_review_increment，顶层保留原7283ef1f阅读版，不将现行HEAD充当旧全文版本。

## 2026-12-04 原函数表的空动作数组口径

tools/func_table.py::property_details 沿现有解析路径将仅含空动作的数组初始化归为普通 stored。本批确定对象为 SearchSectionView.previewTools 三项数组，has_body=0、访问器空，原阅读记录留证据但不计执行体；非空动作与真实IIFE继续原分类。只对本批4个真实变更文件刷新元数据，手工审阅字段与旧签名保留。

## 2026-12-03 Manual空白搜索一致性

原24完整交付`ManualView.swift`中`ManualTreeRow.isExpanded`、上游`searchIndex`与`DisclosureGroup`消费者，真实读取版本为`0e47e701 + WORKTREE`。Binding.get对query按`whitespacesAndNewlines`裁剪后判断，纯空白不再强制展开全部节点；有效搜索及expanded集合读写保留，该属性记`FIXED`。同包3-primary无UI类型编译通过（342上下文、1.634秒、exit 0）；搜索及树展开交互仍沿原实机TODO。

按 `apps/FrsetNext/Sources/` 真实目录组织的实现说明。每份 `模块说明.md` 覆盖：
模块职责、真实源码位置、主要类型与关键函数、入口与调用链、数据流与状态、依赖关系、
异常和取消处理、性能边界、需求/测试/修改记录链接。

> **以真实源码为依据。** 历史测绘快照（2026-10-29 基线的逐函数深读）归档在
> [`90-历史归档/深度阅读/`](../90-历史归档/深度阅读/)，行号与结构已漂移，只作补充参考；
> 现行结论以本目录文档与源码为准。
>
> 功能归属映射（源码路径 → feature_id → 本目录文档）唯一维护在
> [`00-总览/源码与文档映射.csv`](../00-总览/源码与文档映射.csv)；函数清单的
> `feature_id`/`doc_path` 两列由 `tools/func_table.py` 据它自动填入。

## 模块导航（feature_id ↔ 源码 ↔ 文档）

| feature_id | 源码路径 | 实现文档 |
|---|---|---|
| APP | `apps/FrsetNext/Sources/App/` | [App/模块说明.md](App/模块说明.md) |
| CORE-UI | `Core/UI/`（主题/玻璃/Toast） | [Core/UI/模块说明.md](Core/UI/模块说明.md)（改 UI 先读 [UI-一致性审计与规范](Core/UI/UI-一致性审计与规范.md)） |
| CORE-MOTION | `Core/Motion/`（神灯/WindowReveal） | [Core/Motion/模块说明.md](Core/Motion/模块说明.md) |
| CORE-RUNTIME | `Core/Runtime/`（日志/个性化/更新/挂钟） | [Core/Runtime/模块说明.md](Core/Runtime/模块说明.md) |
| CORE-SHARED | `Core/ServiceLocator.swift` 等 | 本页「辅助模块」节 |
| CAPTURE | `Features/Capture/`（截图/OCR/工作流/钉图/长截图/图帘） | [Features/Capture/模块说明.md](Features/Capture/模块说明.md) + [Screenshot](Features/Capture/Screenshot/模块说明.md) + [Workflow](Features/Capture/Workflow/模块说明.md) |
| CLIPBOARD | `Features/Clipboard/` | [Features/Clipboard/模块说明.md](Features/Clipboard/模块说明.md) |
| PANEL | `Features/Panel/` | [Features/Panel/模块说明.md](Features/Panel/模块说明.md) |
| PANEL-PREVIEW | `Features/Panel/Preview/` | [Features/Panel/Preview/模块说明.md](Features/Panel/Preview/模块说明.md) |
| PANEL-CLINK | `Features/Panel/CloudLink/` | [Features/Panel/CloudLink/模块说明.md](Features/Panel/CloudLink/模块说明.md) |
| MONITOR | `Features/Monitor/` | [Features/Monitor/模块说明.md](Features/Monitor/模块说明.md) |
| STORAGE | `Features/Monitor/Storage/` | [Features/Monitor/Storage/模块说明.md](Features/Monitor/Storage/模块说明.md) |
| ISLAND | `Features/Island/` | [Features/Island/模块说明.md](Features/Island/模块说明.md) |
| TRANSFER | `Features/TransferDock/` | [Features/TransferDock/模块说明.md](Features/TransferDock/模块说明.md) + [Cast](Features/TransferDock/Cast/模块说明.md) |
| SETTINGS | `Features/Settings/` | [Features/Settings/模块说明.md](Features/Settings/模块说明.md) |
| ONBOARDING | `Features/Onboarding/` | [Features/Onboarding/模块说明.md](Features/Onboarding/模块说明.md) |
| AI | `Features/AI/` | [Features/AI/模块说明.md](Features/AI/模块说明.md) |
| TOOLBOX | `Features/Toolbox/` | [Features/Toolbox/模块说明.md](Features/Toolbox/模块说明.md) |
| ARCHIVE | `Features/Archive/` | [Features/Archive/模块说明.md](Features/Archive/模块说明.md) |
| STATUSBAR | `Features/StatusBar/` | [Features/StatusBar/模块说明.md](Features/StatusBar/模块说明.md) |
| HAPTICS | `Features/Haptics/` | [Features/Haptics/模块说明.md](Features/Haptics/模块说明.md) |
| RECORDING | `Features/Recording/` | [Features/Recording/模块说明.md](Features/Recording/模块说明.md) |
| AUDIO | `Features/Audio/` | [Features/Audio/模块说明.md](Features/Audio/模块说明.md) |
| CODEPREVIEW | `Features/CodePreview/` | [Features/CodePreview/模块说明.md](Features/CodePreview/模块说明.md) |
| FLOATINGBALL | `Features/FloatingBall/` | [Features/FloatingBall/模块说明.md](Features/FloatingBall/模块说明.md) |
| STATSBAR | `FrsetStatsBar/`（ObjC 状态栏宿主） | [FrsetStatsBar/模块说明.md](FrsetStatsBar/模块说明.md) |

## 辅助模块（无独立说明文档，归属映射指向本页）

| feature_id | 源码 | 职责一句话 |
|---|---|---|
| MODELS | `Sources/Models/`（30 文件） | 跨模块共享数据模型（CapturedImage、TransferEntry、DeviceInfo 等） |
| MEMORYHELPER | `Sources/MemoryHelper/`（2 文件） | 内存整理辅助进程（内存压缩/释放由主进程调起） |
| OCRHELPER | `Sources/OCRHelper/`（2 文件） | PP-OCR/ONNX辅助进程；主进程按需调起，经独立ocr_bridge.h导入四个项目自有C包装 |
| MANUAL | `Sources/Features/Manual/`（3 文件） | 内置用户手册视图（内容源在 `FRONT/manual/`） |
| DATABASE | `Sources/Storage/`（Database.swift） | SQLite 数据库层（剪贴板仓库等的落库通道） |
| TOOLS | `tools/func_table.py`、`tools/non_swift_func_table.py`、`tools/rebuild_ledger.py` | 声明提取、完整签名关联及既有审阅证据对应 |

## 函数索引与审查记录

`func_table.py` 提取 Swift 声明；`non_swift_func_table.py` 沿原扫描范围提取其它源码函数、完整签名及函数范围。2026-12-01 补齐 C/ObjC 泛型返回类型，已用 `frset_barwidgets.m` 和 `frset_barsettings.m` 的9个实际函数声明确认，包含嵌套 `NSArray<NSArray<NSString *> *>`。

审查结论仍来自 `00-总览/数据表/函数审查记录.csv`，以文件、owner、名称和完整签名关联；声明提取不产生审查结论。空签名旧记录保留历史，由实际阅读全文与调用链的代理逐条补充。属性、脚本顶层入口与真实函数分别记录。

2026-12-01 定向整理删除1条误指向现存实现的包装函数重复记录，以及10条已删除或已被新实现替代的旧签名记录；现存实现沿用自己的逐签名结论。旧 `pixelScale` 的面积估算与旧 `DiskLayoutCache.tiles` 引用的源码耗时注释分别保留在 `framePlan`、`DiskLayoutStore.layout` 的历史量测字段，保留原日期或版本。原量测和实机待办继续保留。

## 2026-11-30 Manual逐文件性能审阅

本轮各模块原性能节已列348个Swift文件；当前源码共4658项func/init/deinit/subscript，其中Panel为22文件266函数、Capture为61文件1046函数。共享记录代理本轮串行生成结果为12512项声明，函数台账同为4658项。本次归并11项新增primary成功结果、5项既有成功结果，并确认ScreenRecorder和MonitorWidgetsPane已有exit 0；7项既有结果的精确耗时或完整警告数未留存，按原行记明。各表按编译、独立量测、实机状态分列，未改源码仅记静态全文阅读。24项待实机及竞品记录保留原位置。Manual三文件22函数如下。

| 源码路径 | 已覆盖函数/总数 | 属性、生命周期、闭包与上下游依据 | 实际改动 | 编译 | 独立量测 | 实机状态 |
|---|---:|---|---|---|---|---|
| `apps/FrsetNext/Sources/Features/Manual/ManualDemoView.swift` | 2/2 | 完整阅读步骤/播放/帧/减少动画属性及全部body、按钮、绘制与task闭包，无显式初始化/销毁器；ManualView编号步骤传入正文帧和scene，沿既有任务驱动演示，播放切换/视图消失取消任务，暂停和选步沿原状态发布。 | 保留原演示动画、资源复用和任务收尾。 | 静态全文阅读 | 暂无新量测 | 暂停/续播、切换章节、关闭与减少动画待实机 |
| `apps/FrsetNext/Sources/Features/Manual/ManualDocument.swift` | 7/7 | 完整阅读模型属性、初始化、资源枚举/排序、Markdown及JSON帧解析、映射/索引闭包与加载错误路径，无显式销毁器；Bundle正文→解析节点→根/平铺/父子索引及预计算searchText→ManualView，文档数据随手册视图持有与释放。 | 复用既有解析期搜索文本、父节点索引和正文加载实现。 | 静态全文阅读 | 暂无新量测 | 真实正文加载耗时、搜索内容及关闭后文档释放待实机 |
| `apps/FrsetNext/Sources/Features/Manual/ManualView.swift` | 13/13 | 完整阅读全部属性、初始化、树行/Binding/按钮/导航/搜索/Markdown渲染/通知闭包及视图销毁链；SettingsRootView尺寸/主题等更新→重建ManualPaneView，原Stored普通值形参会先执行ManualDocument.load，之后才复用StateObject旧盒；空搜索原重复构造相同节点集合。 | 用现有StoredBox交原生StateObject延迟初始化文档，按视图身份持有；空搜索节点集合构造2→1，沿用原搜索/导航/通知/演示交互。 | 串行primary编译1.368秒、exit 0、0警告，344个主应用上下文，单frontend nice10，临时目录已清理 | 暂无新性能量测 | 尺寸/主题更新时正文读取次数、搜索/导航与关闭再开待实机 |

## 2026-12-02 工具与顶层入口逐键归档

Hooke原396个完整键已按原始交付归入非Swift清单与函数审查记录：337个函数、59个顶层项；345键实际更新，51键已有相同来源原文，未重复登记。非mtapy197键与mtapy199键分别保留来源分类；mtapy接口占位、示例和原测试不计第一方运行实现。原阅读版本、完整签名、具体结论与消息来源逐行保存，NEEDS_FIX、NEEDS_MEASUREMENT及历史已修结论分别保留。

六个共享生成器的完整体、入口和直接调用证据包含在该原包中。`rebuild_ledger.py`顶层维护字典与入口已读齐，末131行实际为3542–3672；旧EVIDENCE文字不作为Swift业务函数的阅读依据。当前归档不改变原性能与交互TODO。

## 从哪里进、到哪里去

- **业务功能入口**：[`10-需求/`](../10-需求/)（NN-规格-<模块>.md）→ 本目录对应模块说明 → 源码
- **界面/窗口入口**：[`00-总览/界面与窗口索引.md`](../00-总览/界面与窗口索引.md) → 本目录模块说明
- **函数/符号入口**：[`00-总览/数据表/FrsetNext-函数清单.csv`](../00-总览/数据表/)（`doc_path` 列直达本文档）→ [`00-总览/符号索引.md`](../00-总览/符号索引.md)
- **修改历史入口**：[`40-修改记录/`](../40-修改记录/)（每模块变更记录，交叉引用）
- **测试证据入口**：[`30-测试/`](../30-测试/)
