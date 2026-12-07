---
name: kitnest-perf-lens
description: Kitnest 全链路性能/交互/渲染热点诊断；先独立读函数完整实现与调用链，再借鉴 fast-anything 方法，未确定的热点先要求本地隔离或既有数据测量。适用 screenshot、Island、Storage、Glass、Archive、Clipboard、FloatingBall、Monitor、GenieWarp。
---

# Kitnest Perf Lens — 本项目分析方法

> 2026-11-24 性能第二轮（v292）复核更新：6 项过时检查点已移除/改写，新增测量口径纪律。
> 引用检查点前先看「当前检查点」节，别把已修的东西再报一遍。

## 不可覆盖的用户约束

用户使用电脑期间：**不抢鼠标、不变更前台焦点、不弹窗打断、不重启/终止 Kitnest**。不执行 `launch_smoke.sh`、`open -a`、`open -g`、会打开窗口的 `kitnest://` 深链、AX 点击、鼠标模拟、`pkill/kill`、会触发窗口的 `defaults probe`、启动会覆盖 `/Applications` 的 build.sh，也不自动清理缓存、推送 main、打 DMG。对于需要窗口操作的测量，注明「需用户空闲或单独授权」，先继续其他静态修复。分析工具只能对已存在的日志/源码或独立、无 UI 的纯函数负载使用。

## 使用 fast-anything 的准确边界

原版 Skill（相邻 `../fast-anything/SKILL.md`）针对 Python/Node/TypeScript/Ruby/Java/Go/PHP/C/C++/C# 的**纯函数**，流程为 scan→port→verify→enable→bench→report，不能自动识别 SwiftUI、AppKit、NSWindow、Metal/Core Animation 或 Swift 的业务行为。对 Kitnest 主程序 **不要**启动 `fast-anything` 或转换 Rust。只借鉴其方法：真实热点 → 可分离的纯计算 → 语义等价 → 端到端收益。若独立 Python/Node/C 工具脚本有代表性安全工作负载且函数占用明显，才考虑原版 CLI；CLI 会重新运行用户给的命令并记录真实调用，不能录制含机密的任务输入。

## 分析算法（每次任务必须走这一逻辑，不创建额外文档）

1. 独立观察：读真实本地 `git status/HEAD`、完整相关源码、父级调用者、数据结构、取消/缓存/刷新路径；别看摘要就定性；旧文档只用作定位。
2. 构造业务链：入口事件 → 状态 → 计算/IO → UI 发布/渲染 → 退出/取消/缓存失效。标出每个方法实际在哪个线程或队列、每次触发次数与副作用。
3. 明确区分：源码可证缺陷、性能热点候选、已有日志观察、缺设备/交互时不能确认的事项。
4. 对热点候选，若必须测量才知，先给本地 Agent 一个独立的**只读/无前台**测量包：具体方法、需要哪段计时、数据格式、如何避免系统行为变化；未获得数据前不臆测"快 xx%"。
5. 对源码已经能证明的语义缺陷，直接交付最小修复指令，不强制等性能测量。
6. 批量只修改当前目标相关职责，沿用原功能和数据模型；截图画质、UI、动画曲线、滑动、玻璃观感不准被"优化"删减。必要验证限于不会打断用户的编译/静态/纯函数检查。

## 测量口径纪律（2026-11-24 第二轮加入；违反会得出错误结论）

1. **玻璃 frame 更新 ≠ 玻璃对象重建**：`IslandMaterialView` 的取样面只在两档间切换（`glass.frame` 赋值次数），NSGlassEffectView 对象只在 init 建一次；日志已更名「取样面更新」。
2. **显示时钟回调 ≠ 实际应用 FPS**：CVDisplayLink 只报「显示时钟回调节奏」；主面板/岛日志里的 fps 是回调频率，不是提交/呈现帧率。
3. **CPU 用 `proc_pid_rusage` 取，不靠 top/ps**：本机（macOS 27）`top`/`ps` 被系统策略拒（operation not permitted）。可靠通道是 `proc_pid_rusage(pid, RUSAGE_INFO_V2)` 的 `ri_user_time+ri_system_time` 差分（脚本见下），能给出真实进程 CPU%，同时用 `footprint <pid>` 取 phys_footprint。sample 的等待样本比例只说明线程闲，不能当 CPU%。
   ```python
   # 0.5s 间隔差分 user+system 纳秒；buf 前 16B 是 uuid，随后两个 uint64
   libc.proc_pid_rusage(pid, 2, buf); user=int.from_bytes(buf.raw[16:24],'little')
   ```
4. **orderFront 返回 ≠ 可交互**：`presentOverlay` 的计时已拆「建窗/状态/激活/orderFront返回」；真实可交互看覆盖层首次输入事件（`presentedAt` → `noteFirstInput`）。
5. **`NSWindow.didUpdate` ≠ 首帧呈现**：它只在窗口进入更新周期时发；实测岛展开呈双峰（30–50ms / 140–170ms）且与 `setFrame(display:)` 模式无关，不能拿它比较「首帧早晚」。首帧早晚只能靠屏录/signpost；单次 A/B 至少要交替 6 轮以上，冷启动值要多次重启取分布。
6. **CPU / 内存 / 存储 / 延迟必须分开报**：footprint 是物理占用不是缓存总量；du 是落盘不是常驻；日志毫秒是机器耗时不是呈现时间。三种口径不能混在一张「优化了多少」的结论里。
7. **mmap 的字节池几乎不计入 footprint**：`FileNameIndex`（177MB）、`disk-index` 缓存等走 mmap/文件映射，进程内存只 +5MB 量级；这类模块的「占用」要分别报「磁盘体积 / 常驻 footprint / 查询耗时」，不能把磁盘体积当内存。
8. **索引查表复杂度 ≠ 完整上游业务调用链**：`childIndex[currentPath]` O(1) 不代表 `visibleEntries` 整体 O(1)（v288 就遗留了每访问一次全量辅助过滤）；要测整条属性/body 求值路径。
9. **非同版本、非同条件测试不能算可归因降幅**：旧安装版 vs 当前 main、空闲 vs 满载、单屏 vs 双屏，只允许并列陈述，不允许算百分比降幅；同一纯数据模型的新旧两版对比（同机同轮）才算。**一次性的冷进程值（如部署后首次展开）不得写成常态值。**

## 当前检查点（以本地 HEAD 为准）

### 已修复——不要重复报告（每条附落地提交）

- `StorageMapShape` 液面已按用户定案延伸到上半部（v286 `9a3800b2` 整窗共享画布）；不要再报"局部矩形上沿"。
- 玻璃焦点一致性：主面板/剪贴板/悬浮小窗走稳定 `.inactive` 策略（v286 `d4b67051`）；岛外壳默认 `material=.liquidGlass` 走 NSGlassEffectView 是**当前设计路径**，日志如实报告，不是 bug；不要自动改用户偏好。
- `IslandController.openedExplicitly` 点击保护已拆分（v286 `d4b67051`）；`endInteraction` 语义已修。
- `children(in:of:)` 每列全扫已改 parent→children 索引（v288 `e8136ff2`）；`visibleEntries` 空搜索白算全量辅助过滤已修（v292 `28b79c86`）。
- `DesktopPetView` 每帧 `NSImage(contentsOfFile:)` 已改 path+mtime 绑定缓存（v288 `e8136ff2`）。
- AGENTS.md / frset-release / frset-verify 的强制重启口径已修（`c0ba36d5`）；零打扰为默认。
- 岛展开选区读取已异步（v292 `fb415594`）：捕获前台上下文 + 后台 AX + 0.25s IPC 超时 + 代次丢弃。2026-11-29命令面板也改用该共享实现后台读取，openingTask取消后不再建窗；划词热键仍使用1.2s有界同步读取。不要再把岛或命令面板记作无界主线程选区读取。
- 截图流式取消已修（v292 `7e65f000`）：Task 取消/epoch 过期后不再 addTask 后续屏幕；后续屏幕改 orderFront 不再抢 key。
- **岛定位不是持续热点（v292 实测复核，勿再报 163ms）**：冷展开 36–45ms / 热展开 15–20ms；`setFrame(display:true/false)` 交替 6 轮差 <8ms，`didUpdate` 也无可比差异。163/173ms 只出现在「部署后第一次冷进程」场景，属一次性冷布局，不能当常态。`probe.islandPositionDisplay` 保留为诊断开关（默认 true）。
- 归档 `ArchiveEntry` 字符串驻留**收益很小**（实测 100k 条：227B/条 → 182B/条，只省 4.3MB）：不要再提「驻留省 30–50%」。100k 的 293MB 峰值主要来自解析瞬态与视图快照，不是条目数组本身。

### 仍准确（保留）

- AppKit玻璃底衬（2026-12-06）：`GlassTintOverlayView`须与`GlassSurface`一致，在降低透明度时使用不透明`Theme.readingBase`，普通玻璃继续原`Theme.glassTint`；NSWorkspace辅助功能通知在主队列刷新、弱捕获宿主，deinit撤销。GlassHost已有后端通知不能替代上方独立着色层的更新；浅深/Midnight与往返效果沿W-002待实机。
- 设置壁纸恢复（2026-12-07）：macOS13旧单参`onChange(of:perform:)`调用旧版本闭包，传入新Bool不使捕获self的Environment值自动变新；`AppearancePreviewBlock.loadWallpaper`同步缓存回调现改读`NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency`当前状态，保留降低透明度时丢弃结果，无新增状态。源码FIXED；修复后同页off/on/off已由提交`88ada884`归档通过，对应W-002/SET-007。原源码结论与24/76量测TODO边界保持；新零参/双参API从macOS14可用，不能无条件替换macOS13路径。

- 钉图小模式关闭（2026-12-06）：hideChrome入口的isSmallMode判断只约束新淡出；0.18秒动画期间缩图后，完成回调也须按当前模式保留关闭钮并恢复alpha=1。只读源码与一次primary编译已完成，跨阈值交互沿W-044待实机。

- 剪贴板后台匹配（2026-11-30）：`clipboard.$items` 回调直接把发布数组传入 `refreshClipboardMatches(items:)`；`@Published` 在赋值前发送，不能在该回调回读旧 `clipboard.items` 后缓存结果。设置预览只随样例变化刷新；新条目、编辑及删除后的窗口交互待实机量测。

- 单文件Swift类型编译（2026-11-30）：`nice -n 10 swiftc -frontend -typecheck -primary-file <变更文件> <其余主应用源码>`沿原SDK、arm64 macOS13、Swift5和FrsetStatsBar桥接头运行；直接使用一个前端，不传驱动参数`-j`或WMO参数，复用已有系统/项目模块缓存。排除MemoryHelper、OCRHelper与`._*`，每次重算上下文数；344个其余源码只作上下文。2026-11-29工具窗和系统按钮文件的历史耗时分别为1.22秒、1.08秒。
- 2026-11-30串行primary入口：`Features/Audio/AudioMixer.swift`、`Features/FloatingBall/FloatingBallController.swift`及`Features/Island/`的`IslandController/IslandFeatureContent/IslandMediaContent/IslandSurface/IslandToolboxContent.swift`分别返回0；每次344个其余源码仅作上下文，耗时见对应模块原行，原待实机事项保留。
- 关闭工具窗后按既有`setOfficialContent(NSView())`替换旧宿主；只置空window.contentView仍会留下窗口关联的UnifiedGlassBackingView对content的引用。窗口和玻璃继续复用，安装版footprint与重开交互另测。

- 网页搜索取消（2026-11-29）：视图持有webSearchTask，换词、切引擎和离页时取消，抓取器将取消传到当前fetchTask及NavWaiter；首选引擎返回后必须在备用引擎前丢弃过期请求，仅在最终发布时判断会让旧备用抓取顶替新请求。文章预览的dismantleNSView必须使用实际Coordinator类型，才能接入原生拆卸回调并stopLoading。345源码类型编译通过，实际连按、离页及网络收尾仍待独占时段。

- 文件匹配与取消：ASCII路径用 `withUTF8` 借用查询与目标存储，指针只在闭包内使用；完整确认查询及目标不含非ASCII或回车后才走字节路径，否则组合标记和CRLF会改变字素簇边界。当前真实索引前10万条路径/文件名的80万组评分、下标及布尔结果一致；6轮交替匹配中位42.242–59.751ms→23.594–27.749ms，具体查询与当前量测见Toolbox模块说明。`scheduleSearch` 保存并取消外层任务，工具源返回后判定取消及代次；`FileSearchSource.search/runMdfind`改为async，取消传至detached查询及实际mdfind进程，保留512KiB与200候选。`nothingFound`等待`clipMatchBox.isSearching`结束，避免剪贴板仍匹配时提前空态。2026-11-30 SearchSectionView单主文件类型编译通过（344上下文；6.034秒），整窗量测待独占时段。

- 精灵拖动暂停（2026-11-29）：`FloatingBallView` 将派生值 `isDragging` 传入 `DesktopPetView`；源属性 `dragOffset` 必须发布变化，不能只审阅子视图的静态分支。现用 `@Published`，仅首次拖动与释放后清空时更新，保留原下一轮主队列恢复点击及0.3秒动画间隔；实际交互待独占时段实测。

- 岛正文淡入（2026-11-29）：`revealContent`捕获现有`selectionGeneration`，仅本轮展开且仍expanded时发布；快速收起再展开会丢弃旧回调。80ms延时、220ms淡入与外壳曲线保留，快速反转视觉结果待独占时段实测。

- 归档 Mini 的保存并切换必须读取 `saveDraft` 完成回调的 Bool；临时写入及归档更新失败会返回 false，仅 true 才走 `openUnprotected`。主工作区的保存、放弃和取消语义保留，成功与失败切换待独占时段实测。
- `MonitorSampler.scheduleNext` 同时由主线程偏好/可见性变化与采样队列续排调用；取消当前 `pendingWork` 与登记新项必须在同一临界区，锁外提交延时任务。分开持锁会让交错调用共同取消同一旧项并留下两项有效任务；快速改频的运行行为待独占时段实测。
- `ProcessFreezer.resume` 直接消费 `identity` 的 same/different/unknown 三态；unknown 保留原 SIGCONT 唤醒语义。无调用的旧布尔包装已删除，不能为精简再把无法读取启动时刻并入 different。
- `AirDropSendEngine` 的服务创建共用专用串行队列，`NSSharingService` 初始化不持缓存锁；只把调用挪到后台而继续持有渲染路径共用的锁，仍会让 `isAvailable` 和 `freshService` 等待初始化。主线程激活、120ms后发起及5分钟缓存保留，完整发送交互待实测。
- `SettingsEditingSession.dirtyIDs` 原先在各 `navRow` 调用的 `isDirty(page:)` 中逐次全量求集合；草稿变化本来就发 `objectWillChange`，可缓存集合并于该通知、首次建草稿和 `end()` 失效，避免同轮逐行重扫。父级订阅仍会更新设置树，实际输入与滑条响应仍待实机量测。
- 标注编辑器仅在「仅文本马赛克」启用时预热 Vision；关闭该功能时不要仅为预热加载文本模型。岛材质关闭 `probe.islandMaterial` 时跳过诊断位置采样，遮罩、采样几何和动画照常更新。
- `MosaicTextOnly` 仅缓存最近一张图；`AnnotationCanvasView` 释放时按 `CGImage` 身份清缓存，避免截图长期驻留；取色器结束时取消 SCK 等待，取消后不启动抓屏回退。

- `GlassSurface/GlassTintOverlayView` 在 `6aafe4eb` 已合并底衬+霜感为单层；**不得重复要求合并**。
- `tools/func_table.py` 的 `doc_path` 为路径最长前缀映射，0 条未映射 ≠ 文档内容正确；重载只有 file#owner#name 粒度。
- 外置 exFAT 工作树的 Swift 类型编译需排除 `._*` 边车文件；`check.sh`的`-j 2`只用于驱动式编译，单主文件按上文直接运行frontend。存储布局仅运行一个后台请求并保留最新待算请求，节点回退缓存按 node ID 淘汰，不能拿布局复合键删除节点缓存。
- 存储缓存解码（2026-11-27）：`decodeSnapshot` 由同一 `Decoder` 先读 schema 再恢复完整快照，移除独立版本探测对整份二进制 plist 的重复解析；Monitor 全量类型编译通过。2026-12-07 W-026新实例PID83133已观察关窗AX退场、缓存重开及Users导航往返；精确关窗耗时、对象/快照释放与运行时footprint仍缺现场字段，原24/76量测TODO保持。
- 存储缓存的早期和现行格式都可能是 schema=6。复用分类汇总应依据非空 `dataCategories` 及每类 `pathBytes` 的存在；缺明细或空分类仍调用原整树汇总，不能仅凭版本跳过旧缓存处理。
- 清理孤儿目录时，递归删除必须以全部层级的内容为依据；只读第一层会漏掉嵌套用户文件。沿原后台队列使用原生递归枚举，遇到文件或读取失败保留目录，不跟随符号链接。
- 文件名索引按剩余映射长度使用 `strnlen` 定位终止符；`min(offset + strlen(...), length)` 无法约束 `strlen` 自身的读取。保持 main 与 Lite 共用相同实现。
- 磁盘「可清除」查询的正式方法独立调用实测首次64ms、热态中位17ms；`diskPanel` 按原 `extra.updatedAt` 在后台查询，渲染只读状态，预览不查询真实卷；离页及采样换代取消旧任务。窗口交互与整窗收益仍按安装版实测。
- `TagStore.delete` 的关联删除已由 `SQLiteDatabase.init` 启用的外键及 `clipboard_item_tags.tag_id ON DELETE CASCADE` 实现；实际库表声明一致。旧审阅中「需确认级联」的问题已经核实，不额外补写关联删除 SQL。
- `DatabaseManager.migrate` 已合并重复的收藏插入，保留level列就绪后的显式level=1缺失收藏迁移及反向兼容字段同步；不额外增加迁移版本标记。实际库3318条、剪贴板收藏0条，level默认1及索引已只读核实；完整启动及大量收藏耗时仍待实测。
- 标注文字 `wrapText` 保留逐字符测宽，以原文、完整NSFont和精确宽度缓存结果（32项、1MiB成本预算）；真实5905字三组设置输出与原方法一致，同轮原计算83.62–189.24ms、复用0.007–0.293ms。只说明换行方法，窗口拖动、字体切换与导出仍待实机交互。
- `ScreenshotManager.reloadRecent` 当前已在utility队列调用 `scanCapturedImages` 并回主线程发布；审阅目录扫描时沿现有后台路径分析，不重复要求后台化。
- Capture助手退场证据（2026-12-06）：`PPOCROCREmote.recognize`的Task取消/10秒stdout期限→terminate/waitUntilExit→defer清目录，记录的是本次请求返回路径；应用整体退出时的helper存活与目录退场需相应现场字段，缺失时保留原TODO。源码输入未变时复用原完整体/编译/索引，只补原表遗漏关联。
- `ScreenTranslator.runAsync` 在原detached任务中连续渲染与PNG编码，MainActor继续暂存、登记和钉图；现有1925×911截图的正式编码方法三次为131.06/140.16/174.81ms，整轮翻译完成交互仍待实机确认。
- `CaptureSectionView.pickAndStitch` 在原后台拼接闭包中继续PNG编码，再传给 `saveStitchedResult`；失败反馈、保存、历史与触感仍按原主线程顺序执行。写盘耗时及选图完成交互仍待实机测量。
- `PinMenuView.setEntries` 按原字号与固定色准备当前行图标，`draw`复用；换菜单替换行，不建立全局缓存。原15种符号两色1x/2x离屏像素一致，同轮24次图标绘制49.98–58.41ms→2.35–2.92ms；首次符号初始化准备151.34ms，窗口悬停及子菜单交互仍待实测。
- `ClipboardRepository.delete` 已把原文件存在条件移到共享SQL之前，首次复制才创建临时目录；真实旧历史200条的438个候选路径中229个已不存在。后续分析沿现存附件的共享查询继续取证，保留原事务、失败恢复和OCR/标签清理。
- `JSONInspectorView.refreshMatches` 只在树形模式建立命中集合，切回树形按当前查询重建；表格、卡片与原始模式不再额外递归。真实1440条JSONL的原首次遍历42.30–49.09ms、热态7.41–8.73ms，切回后170命中及472路径相同；表格行构建、筛选排序及窗口输入仍待各自测量。
- JSON表格下标复用（2026-11-30）：`JSONTableState.rowIndices`以文档身份、完整列名、查询、列过滤及排序字段/方向缓存单份结果；`rows`重建和`discardRows`清空键与下标。`JSONTableView.makeRowIndices`替换原`makeRowValues`，沿原搜索、过滤与排序规则返回原行下标，500行分页才读取行。原1440行5列排序2.46–2.63ms、筛选加排序0.034–0.037ms属于旧`makeRowValues`，当前方法收益与窗口交互另测。
- 网盘中心离页（2026-11-30）：正式调用点为`CloudLinkCenterView.onDisappear → CloudLinkTester.cancel`，递增既有generation后取消并清空task及结束isRunning，旧probe回调按同一代次丢弃；网络收尾和关闭/重开交互待实机。
- 元素吸附（2026-11-30）：`ElementSnapEngine.depth(of:)`与`ElementSnapHit.depth`已删除，唯一消费者只读rect/label；子树命中、父链找帧、maxDepth=12及原90ms频率保持。函数计数8→7，AX响应与吸附交互待实机。
- `LongScreenshotPreviewController` 的保存与复制共用串行后台队列执行原PNG编码，主线程继续保存登记与剪贴板写入；复制的PNG失败时保留原NSImage分支。真实2745×1365图的工作队列编码21.80–22.82ms、输出字节相同；大长图、连续点击、关闭及落盘仍待窗口实测。
- `LongScreenshotStitcher` 的canvas、preview及graySignature均在数组withUnsafeMutableBytes作用域内创建和使用位图上下文；保持原复制范围、DeviceGray插值及画布缓存。真实2745×1365图三轮完整画布、底部500行和512×255签名字节均相同；实时卡片的上游已提供尾部至多500行，沿当前源码分析，滚动交互待实测。
- `LongScreenshotStitcher.append` 先完成原尺寸归一化与静帧签名判定，随后才转换整帧RGBA。实际2745×1365图三组12次调用均unchanged、画布及状态相同，原均值0.79–6.18ms、新均值0.26–0.44ms，命中时跳过14987700字节RGBA构造。Session已在上游跳过过期流帧，方法结果只覆盖进入append的静帧；会话CPU及峰值内存另测。
- `ImageProcessor`单零数组候选因透明像素差异已撤回；正式RGBA初始化沿原实现，本轮primary队列不含该文件。
- `LongScreenshotFrameStream.start` 在Task创建前锁内固定代次，实例以 `startRequested/stopped` 拒绝迟到或重复启动；Session先登记所有权再调用start。startCapture完成后同锁比较代次并保存stream/连接状态；与stop的递增和清理成对，connected读取也用同一锁。不能把代次快照放到Task内部，也不能把末尾比较和发布拆开，否则停止仍可被旧启动覆盖；快速取消及录制指示灯回落待实机交互。
- `LongScreenshotSession` 用原NSLock交接状态、停止标志及timer/帧流引用；终态不再接受在途tick进度覆盖。完成请求只排一次，取消后跳过完成成图，主线程丢弃终态后的进度、预览和完成/失败结果；保留强制补采、原定时参数和失败次数。完成/Esc交叠、重复完成及失败收尾仍待实机交互，不能把编译通过写成行为已实测。
- `ImageCurtainController.saveAs` 对新目标直接 `FileManager.copyItem`，避免主线程 `Data(contentsOf:)` 内存往返；已有目标继续 `Data+atomic` 覆盖以保持 Save Panel 替换语义。真实 687661/1813153/44175492 字节：Data+atomic 中位 0.281/1.105/13.752ms，直接复制 0.077/0.069/0.133ms；文件保存面板交互仍待实测。
- `CurtainCardView.copyToPasteboard` 在串行后台队列读取 PNG，主线程仍按原顺序写入 PNG 与 fileURL；`PinnedScreenshotContentView.annotateClicked` 在 detached 任务生成旋转/翻转后的图像，再打开原编辑器。两条窗口交互尚未实机复测。
- `FSRecEngine.stream` 的视频、系统音与麦克风样本共用串行采集队列；每200个音频样本的诊断行捕获计数/状态后调用 `FSBarLog`，消息与事件时间在调用期固定，文件操作由FSBarLog的utility串行队列按提交顺序执行，日志内容与频率不变。`FSScreenRecBeginFromSettings` 是一次性入口，不归类为持续热点；录屏窗口交互仍待授权时段实测。
- **统计页数据加载（2026-11-27）**：`StatisticsChartsView.loadData` 在后台一次装载 Q1–Q5 与剪贴板条目数，再回主线程发布数据；总交互卡只消费一个总数，旧 `totalCounts` 全表按事件 `GROUP BY` 后构造字典并在视图层再求和。现改为数据库直接 `SUM` 非负计数并由 `COALESCE` 处理空表。当前本机库 414 行/44 天，旧、新结果均为 12921；SQLite 查询计划由全表扫描加临时分组树变为单纯全表扫描。其余日期过滤、热力矩阵、近30天分解和剪贴板计数保持原范围；窗口启动耗时与内存尚未单独测量。
- **归档流式行解析（2026-11-27）**：`ListOutputStreamer.decode` 直接用已切分的 `ArraySlice<UInt8>` 解码，继续 UTF-8 优先、isoLatin1 回退，去掉每个 `-slt` 输出行临时 `Array`；全归档 CPU 与峰值内存变化待同版本负载实测。
- **归档缩略图缓存交接（2026-11-27）**：`ArchiveEntryThumbnail.load` 渲染完成后先写入原有界 `NSCache`，再调用 `AsyncGate.release`；后者会同步启动下个等待者，提前移交名额会使同条目再次提取。保留3个活动任务、失败归还名额及主线程回调；实际提取次数与连续滚动待窗口实测。
- **归档搜索结果共享（2026-11-28）**：`browserPane` 每轮仅求一次 `visibleEntries`，空态与表格/图标共用该数组；分栏搜索也传给原列表。表格选中同步和悬停沿用当前行快照，搜索输入时延与三种视图切换仍待实机测量。
- **JSON文档计数与异步发布（2026-11-27）**：`JSONDocument.init(text:)` 计数超过20000后，各级字典和数组循环立即退出，原对象与懒构建保留；只在递归入口返回仍会继续遍历当前容器余项。`JSONLazyInspector` 的text任务在detached解析返回后读取取消状态，旧任务停止发布；大文档切换交互待实测。
- **代码预览输入与缓存（2026-11-27）**：`CodePreviewView.renderKey` 逐项比较完整正文、文件名、主题、字号和语言选项，避免同长度正文仅改中段或只换扩展名时沿用旧着色；语言缓存也用原字符串数组，去掉正文拼接。统计 key 初始为 nil，首次空正文沿原统计返回1行0字符。窗口切换与着色交互待实测。
- **图帘唤出与移除（2026-11-27）**：`show`与`remove`的非空分支直接调用`showPanel`，后者已统一建窗并执行`rebuild(animate:false)`；原来两处预先调用相同重建，使每次操作都销毁并重建全部卡片两遍。现为一次，插入落入动画及微摆路径保留；窗口交互与实际耗时待实测。

### 已实测结论（2026-11-24 授权时段，v292 同版本）

- **CPU 基线**（`proc_pid_rusage` 差分，20s 中位）：干净空闲 **0.3%**；岛展开态 0.3%；主面板 0.3%；剪贴板工作台 0.2%；十万条归档静置 0.2%；存储窗 2.4%；传输坞 0.3%；投屏页 0.4%；桌面精灵（静态）0.3%。
- **内存基线**（footprint）：冷启动 90–128MB；主面板 141MB；存储窗落定 **229MB**（打开 1.4s 内 +121~170MB，磁盘索引 plist 解码；关窗后仍常驻 **~120MB**，`DiskIndexStore.shared.snapshot` 是单例）；剪贴板工作台 97MB；十万条归档峰值 **293MB** / 落定 190MB。
- **存储关窗历史现场（v292）**：2026-11-24曾观察到20s+等待，302/577个样本在`Path.contains`。2026-11-27完整阅读当前路径与窗口调用链：地图悬停派发使用矩形，曲面路径按几何/矩形/top复用24项缓存，Voronoi由DiskLayoutStore后台计算；旧「每次命中重建整图」描述已过时。当前安装版关闭耗时待独占时段实测，窗口与快照驻留沿现有实现。
- **文件索引是当前最大单点（已优化）**：144.7 万条 / 177MB 池。原实现每个命中都构造 `path` 串 + `URL` + `lastPathComponent`，短词 `deck`（47 万命中）实测 **19.0s**；改为「字节取 name → 先跑 name 模糊 → path 串惰性构造 → `.all` 不建 URL」+ `FuzzyMatcher` 纯 ASCII 字节快路径后：`deck` **683ms**、多词 `workbuddy skill` 395ms / `kitnest perf` 319ms，命中集不变（22 万例随机对拍 0 不一致、144.7 万条 name 取法与 URL 0 不一致）。改匹配语义（分词 `strcasestr`）会快到 173-204ms 但命中从 3371 掉到 161，**不能**未经产品确认就换。
- `FuzzyMatcher.match` 的慢在 `Array<Character>`（每字符 16B）：127B 路径≈2KB/次。ASCII 快路径实测 **6.3-6.5×**（10 万条 91ms→14ms），非 ASCII 原样回退。
- 搜索是 **250ms 防抖 + detached 任务**：detached 不继承取消，必须 `withTaskCancellationHandler` 显式 `job.cancel()`，`FileNameIndex.search` 里每 8192 条的 `Task.isCancelled` 才会生效。
- **OCR 常驻来自 Vision，不是 PP-OCR**：主进程 `vmmap` 可见 `TextRecognition.framework` 的 `cr_tr_model_cj_v3` 与 ANECompiler；自检日志「识别前 185.2 → Vision 后 243.8 → PP-OCR 后 244.2 → 1.5s 后 242.0MB」= Vision +57MB 常驻，PP-OCR 子进程只 +0.4MB（helper 退出后为 0 个进程）。不要再把 +146MB 记到 PP-OCR 头上。
- **归档渐进索引**：10k 首批 56 条@28ms、完整@165ms；100k 首批 56 条@46ms、完整@1338ms（发布 9 次）、UI 完成 1381ms、末次 rebuild 0ms；峰值 90→293MB，3s 后 189MB、10s 后 154MB。

### 待实测（需要授权时段或人手交互，未测前不准写结论）

- 双屏第二块 +66–70ms 的落点（v292 日志已埋，需双屏抓屏时读）。
- 截图满载 20 样本分布；首次框选事件时延（需真实鼠标）；内存/磁盘压力组合场景。
- 归档表格滚动、剪贴板三栏滚动与搜索（需键入）；桌面精灵轻动/自定义 PNG 三态（需指针交互）。
- 单进程 GPU 归属不可测（ioreg 只有全系统读数）；Instruments 需 Xcode。

### 测量开关（默认关，先开再测）

`probe.islandMaterial`（岛材质 layout 统计）、`probe.motionPacing`（显示时钟节奏）、`probe.glassCoverage`、`probe.reveal`、`probe.genieDuration`。
命令形如 `defaults write com.sxyq.frsetnext probe.islandMaterial -bool true`；测完删键。

### 已知存储事实（2026-11-24 只读核查）

- `images/` 1.0GB 中历史 TIFF 297 张占 989MB，其中 171 张 >1.5MB；重编码（v280）只对新入库 >1.5MB 图生效，**不回溯**。部署（11-22 19:36）后新增 14 张 TIFF 全部 <1.5MB（阈值下正常保留）。
- 真实样张实测：42.1MB TIFF → HEIC 0.90 0.3MB / 219ms；12.7MB → 0.4MB / 77ms（均在持久化串行队列，不在主线程）。
- `quality 0.90` 是**有损**，禁止称"无损/画质不变"。

## 2026-11-30 已完成编译记录

以下路径相对`apps/FrsetNext/Sources/`。本节有实录耗时的定向项均为单frontend、nice10、Swift5/arm64 macOS13、1个primary与344个其余源码上下文，沿原SDK/FrsetStatsBar桥接头并复用模块缓存；耗时为类型编译耗时。复用项的未留存字段按原报告填写，原实机记录继续保留在窗口表和各模块说明。

| file | 编译 | 独立量测 | 实机 |
|---|---|---|---|
| App/AppBootstrap.swift | AX后台读取及旧结果丢弃后2.382秒；exit 0；0警告；旧版2.567秒保留为历史结果 | 本轮无新增数据 | 启动注册、热键与退出待实机 |
| Models/Models.swift | 0.359秒；exit 0；0警告 | 本轮无新增数据 | 节庆与模型消费者待实机 |
| Features/Panel/CloudLink/CloudLinkCenter.swift | 0.680秒；exit 0；0警告 | 取消方法无新增数据 | 离页取消、旧回调与重开待实机 |
| Features/Panel/Inspector/JSONInspectorView.swift | 0.779秒；exit 0；0警告 | 原makeRowValues数据保留；当前下标缓存真实方法结果见下节 | 搜索、列筛选、排序、分页与详情待实机 |
| Features/Toolbox/Calendar/LunarCalendar.swift | 2.810秒；exit 0；0警告 | 本轮无新增数据 | 日期格农历、节气与节日待实机 |
| Features/Toolbox/Shortcuts/DoubleTapShortcut.swift | 1.639秒；exit 0；0警告 | 本轮无新增数据 | 双按、授权状态与停止待实机 |
| Features/Toolbox/Tools/BuiltinTools.swift | 1.074秒；exit 0；1警告：291行NSImage的Sendable支持自macOS 14起提供 | 本轮无新增数据 | 工具动作、异步图片结果与取消待实机 |
| Features/Toolbox/Tools/IPAddressService.swift | 1.310秒；exit 0；0警告 | 本轮无新增数据 | 真实网络、错误及报告交互待实机 |
| Features/FloatingBall/DesktopPetView.swift | 3.280秒；exit 0；0警告 | 本轮无新增数据 | 拖动暂停、松手与三种精灵状态待实机 |
| Features/Island/IslandSettings.swift | 1.021秒；exit 0；0警告 | 本轮无新增数据 | 设置保存及两种宿主刷新待实机 |
| Features/Panel/Presentation/PanelToolbar.swift | 2.497秒；exit 0；0警告 | 本轮无新增数据 | 工具栏按钮、页签与设置入口待实机 |
| Features/Panel/Preview/PreviewPopoverContentView.swift | 复用exit 0；精确耗时和警告数未留存 | 本轮无新增数据 | 同正文样式、快速换图及旧QR/OCR结果待实机 |
| Features/TransferDock/Android/AndroidWebDAVServer.swift | 复用exit 0；精确耗时和警告数未留存 | 本轮无新增数据 | 授权Finder上传中断、停止与下载待实机 |
| Features/TransferDock/Transfer/LanTransferServer.swift | 复用exit 0；精确耗时和警告数未留存 | 本轮无新增数据 | 真实手机连接、上传下载及服务收尾待实机 |
| Features/TransferDock/UI/TransferDockView.swift | 复用exit 0；精确耗时和警告数未留存 | 本轮无新增数据 | 多选、文件面板、传输及隐藏监听待实机 |
| Features/Monitor/Views/MonitorDetailView.swift | 复用exit 0；精确耗时和警告数未留存 | 原磁盘容量独立方法量测保留；本轮无新增数据 | 主面板与独立窗容量发布、离页取消待实机 |
| Features/Recording/ScreenRecorder.swift | 已有exit 0；精确耗时和完整警告数未留存 | 本轮无新增数据 | 录制启动、停止及音视频交互待实机 |
| Features/Settings/Panes/MonitorWidgetsPane.swift | 已有exit 0；存在条件向下转型无作用警告；精确耗时和完整警告数未留存 | 本轮无新增数据 | 监测组件草稿、保存及颜色面板待实机 |
| Features/Archive/UI/ArchiveBrowserWindow.swift | 最新双弱捕获版8.696秒；exit 0；0警告 | 本轮无新增数据 | 图片预览、切换、撤销及关窗释放待实机 |
| Features/Clipboard/Store/ClipboardBackup.swift | 0.367秒；exit 0；0警告 | 量测条件见Clipboard原表与变更记录；本轮无方法实测结果 | 备份、取消与冲突恢复待实机 |
| Features/Clipboard/UI/ClipboardTableHostView.swift | 2.542秒；exit 0；0警告 | 本轮无新增数据 | 完整条目锚点、多选、滚动及预览动效待实机 |
| Features/Clipboard/UI/ClipboardPreviewWindow.swift | 1.319秒；exit 0；0警告 | 本轮无新增数据 | 首行80字标题、快速换项、编辑及原动效待实机 |
| Features/Monitor/Storage/StorageManagerWindow.swift | 5.263秒；exit 0；0警告 | 本轮无新增数据 | 隐藏/显式重开、授权返回及容量刷新待实机 |
| Features/Monitor/Storage/StorageTreemap.swift | 4.045秒；exit 0；0警告 | 本轮无新增数据 | 连续悬停、缩放、切层及关闭时序待实机 |
| Features/Monitor/Storage/StorageVoronoi.swift | 0.688秒；exit 0；0警告 | 本轮无新增数据 | 真实目录布局、轮廓与面积待实机 |
| Features/Monitor/Sampling/MonitorSampler.swift | 0.497秒；exit 0；0警告 | 本轮无新增数据 | 总开关、在途收尾及隐藏数据连续性待实机 |

### JSON下标缓存纯方法（2026-11-30）

- 原Panel模块说明与变更记录保留完整原值：真实JSONL为2500×20、20000×6，6组筛排及98页`(index,cells)`一致；缓存miss/hit重建调用1/0，hit为0.000917–0.002583ms。
- 20k数值升序旧23.682291/新miss18.965334/hit0.002583ms；20k组合旧118.481792/新miss136.972250/hit0.001167ms。首次建行旧→新577.441→693.069、777.123→786.912ms，均为单次，保留组合miss及首建较慢的原值。
- 方法包编译8.42秒、exit0、无诊断；运行10.36秒含64KiB/1MiB/s串行读文件；整体peakRSS82.375MiB仅属该方法进程。真实输入保留，原代理已清理`/tmp/kitnest-json-methods.4EA1cE`；窗口输入与分页交互仍待实机。

### 原24项量测记录的延续

原函数清单中24项`NEEDS_MEASUREMENT`按file、owner、name、signature逐项对应：23项沿原名保留，JSONTableView.makeRowValues迁至makeRowIndices，原实现、日期和真实数值继续保留。ElementSnapEngine.depth另保留为已删除函数的历史审查行，实际snap与deepestElement的AX响应待实机；当前清单与台账只计仍存在的声明。编译成功只更新编译记录，量测和实机待办沿原状态延续。本次正式解析为348文件、12516声明、4660函数项、7856属性；338个含函数文件、10个零函数文件。函数状态为REVIEWED_OK 4309、FIXED 325、NEEDS_MEASUREMENT 24、VERIFIED 2，原review2/review3及已删除历史证据保留。ClipboardBackup新增filesEqual/readChunk的依据为四类附件/OCR共用、每轮取消与有界临时工作缓冲、64KiB短读累计及读错上抛。

## 回答结构

按需求分成**已修改（代码）**、**仅增加计时/埋点**、**已取得实测（同版本同条件）**、**尚待用户授权验证**四类。不要把源码修改、编译通过、历史数据和最新实测混为一谈；不要把 CVDisplayLink 回调、orderFront 返回、30fps 屏录、源码索引全绿当实际帧率/功能正确性的证据。

- 工具结果按需计算（2026-11-29）：emitResult只显示最多32字符的日志计数，用prefix(32).count；preview复制仅去重工具计算移除行数，其他工具跳过整段拆行、集合和重组。此处沿原提示和保存链执行，耗时降幅及图片TIFF复制仍需真实安装版负载量测。
- 图片压缩产物：共享compress同时服务单图和批量入口；批量全部完成后才移交resultURLs，原每张写入前只保留19份会删除本批较早结果。已移除这段自动目录枚举、排序与删除，编码和结果URL保持原路径；大批量移交及复制仍待实机。
