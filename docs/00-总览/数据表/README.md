# 数据表（机器生成索引 + 人工台账）

本目录是全仓唯一的数据表目录（2026-11-23 自 `00-总览/数据表/` 迁入）。
结论要能对回源码或 CSV；机器产物不要手工编辑。

## 2026-12-07 当前Swift原表口径与Capture补证

当前主Swift清单覆盖348文件、128,637行、12,908个完整身份：函数类4,785项，其中有体4,733、无体52；computed 1,908、observed 73、有体初始化/存储闭包stored_closure 85、普通stored 6,038、requirement 19。当前状态为REVIEWED_OK 12,325、FIXED 466、NEEDS_MEASUREMENT 52、NOT_REVIEWED 63、VERIFIED 2；63条NOT_REVIEWED全部action=DECLARATION（无体函数41、requirement 19、另列存储声明3），不计待读执行体。版本栏与注记空值均0，未分类NOT_REVIEWED为0；这些数字仅描述当前原表，不覆盖下方各日期历史或表外文件。

19键归档时主Swift为12,902项；本次共享正式解析只影响StatsDataProvider与OCRHelper：前者按B原同行声明证据净增6个stored，后者沿24完整guard证据将image/crop两键从误记闭包改为stored，新增执行体0。原cpu合并身份及旧语法映射在审查记录/台账与原注记保留。非Swift新增Noether已读的三份AMD工具73键，5个生成器改动函数按当前真实工作区完整复读，原版本全文继续保存。

Noether线程`01a24aa0-3fa9-72b3-8a58-e630c07aa397`的19键停写交付进入原清单、审查记录、Swift台账和必要属性表：11个计时身份（8 stored、1 init、2 computed）实读版为`1954156beed70c51544dc985b79ecbc5f61eac46`；8个原Kuhn getter保留旧全文及旧版本未知历史，本次新阅读版分别为HistoryStore `7ae562053943a2744860aa7b343aaafd252da70a`、HistoryView `4764a1ec66dba63f5022966616dfed93debbcc8b`、Eyedropper `33b62b09ec7b0cb5cefcf64830eb43d7353d8a6a`。新增声明和源文件数均不变，无新增源码故障或量测完成；源码输入与两份Swift索引头部一致，复用既有索引及CodeGraph，不重建。

其余三个NOT_REVIEWED存储原键已有A包明确分类：CalendarSectionView.scrollHostView与CalendarWindowAnchor.view来自`A-source-review-handoff.json#/toolbox_calendar_section_storage_twenty_two_increment`，实读版`4cc2454a4ca74bca5601ff828bc7a8a56b94547d`；SearchSectionView.previewTools来自同文件A26完整键，实读版`98af7c885432bfc0a6e0b5de88a2e2cb544b15d0`。前两项为NSView构造/引用输入，后一项为三项数组及空action，无非空初始化闭包；保留原DECLARATION，不重复读体。

### 全语言完整键分类（本轮原表实数）

以下合计来自主Swift清单12,908项及原非Swift清单1,397项，共434个有记录文件、14,305个完整身份；非Swift表内另列的104项Swift工具不重复计入主Sources。表中有体、初始化/存储闭包与顶层均按原字段分类，第三方只记录已有来源、文件版和许可分类，不新增第三方逐体审阅结论。普通stored归入无执行体声明，有体stored_closure单列；下方旧日期数字保留历史。

| 语言与范围 | 有记录文件 | 完整键 | 有体函数/方法 | 执行属性computed/observed | 有体初始化/存储闭包 | 顶层/入口登记 | 无执行体声明 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Swift主Sources | 348 | 12,908 | 4,733 | 1,981 | 85 | 0 | 6,109 |
| Swift工具 | 5 | 104 | 20 | 1 | 9 | 5 | 69 |
| C | 10 | 182 | 55 | 0 | 0 | 0 | 127 |
| ObjC | 5 | 279 | 271 | 0 | 0 | 0 | 8 |
| Python | 46 | 368 | 322 | 0 | 0 | 46 | 0 |
| JavaScript | 10 | 451 | 441 | 0 | 0 | 10 | 0 |
| Java | 1 | 2 | 1 | 0 | 0 | 1 | 0 |
| Shell | 9 | 11 | 2 | 0 | 0 | 9 | 0 |
| 合计 | 434 | 14,305 | 5,845 | 1,982 | 94 | 71 | 6,313 |

| 来源口径 | 有记录文件 | 完整键 | 有体函数/方法 | 执行属性 | 有体初始化/存储闭包 | 顶层/入口登记 | 无执行体声明 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| runtime（主Swift Sources及非Swift runtime） | 366 | 13,608 | 5,295 | 1,981 | 85 | 3 | 6,244 |
| tool | 28 | 232 | 176 | 0 | 1 | 28 | 27 |
| existing_test | 9 | 221 | 161 | 1 | 8 | 9 | 42 |
| third_party | 24 | 233 | 209 | 0 | 0 | 24 | 0 |
| historical_tool | 2 | 6 | 4 | 0 | 0 | 2 | 0 |
| build | 5 | 5 | 0 | 0 | 0 | 5 | 0 |

Java的`tools/icondump/IconDump.java`原Hooke全文包`exec-573b86ff-79eb-4ba1-8ccc-90446d2abed4`、阅读版`4ae7879bced4241bb1ef4273a81390ad501ecbc8`明确：`script/<top-level>`仅登记导入与类包装，没有额外静态初始化任务，真正入口仅`IconDump.main`。原表完整键和既有字段保留；上表71个script键含Java入口包装1键，真实顶层执行70项、Java本身0项，不把main之外再算一份执行代码。

主Swift原表reviewed_revision/review_note空值均0，状态NEEDS_FIX为0；非Swift原表1,397项的这两个字段空值均0，NEEDS_FIX为5，均属下述3项遗留工具问题；未分类NOT_REVIEWED为0。后者135条NOT_REVIEWED全部为无体声明（C 127、ObjC 8），不是待读执行体。当前runtime自有执行体、执行属性、闭包和顶层没有未读或阅读身份/注记空缺；非runtime自有已知工具问题仍保留已读未改状态。全表仍有52条Swift及12条非Swift NEEDS_MEASUREMENT；原24候选、原性能与UI待办照旧，字段齐备不新增运行量测结果。

三份AMD工具440行全文及历史直接调用链来自Noether的`AMD-TOOLS-READONLY`稳定包，正式线程`01a24aa0-3fa9-72b3-8a58-e630c07aa397`；inject/mcpui实际文件阅读版`a36785ea43ffd3862363680ee45d7686af3d24fc`，mirror版`c03f4f9e3e28a12f44cb287e7c8c96eea7804f88`。73个完整键分别20/29/24：函数/构造体19、computed 1、stored_closure 8、顶层3、stored 42；其中flagsOf是保存后同步调用的闭包，3个serial立即执行，4个filter/compactMap在局部初始化中同步消费。原64键映射及obj误分类历史保留，新增9键直接复用该全文包，不新增阅读人或运行结论。

| 遗留工具源码问题 | NEEDS_FIX完整键（均位于apps/FrsetNext/tools） | 行动 |
| --- | --- | --- |
| amd_inject_smoke单CSD的AMD_KEY只记1条、AMD_FOCUS只记5条，统一要求至少6条 | amd_inject_smoke/main.swift：`-/script/<top-level>/<top-level>`；`InjectSmoke/func/summary/func summary()` | 已读未改，保留旧工具 |
| amd_mcpui_probe的lines在global reader写入、主线程读取，缺同步 | amd_mcpui_probe/main.swift：`-/script/<top-level>/<top-level>`；`-/var/lines/var lines: [String]` | 已读未改，不运行探针 |
| amd_mirror_smoke的summary完整条件与exit只看enqueued不一致 | amd_mirror_smoke/main.swift：`-/script/<top-level>/<top-level>` | 已读未改，不恢复已删依赖 |

原A/B的正式agent_id未从现有包元数据取得；已有A/B文件路径、完整身份、实际阅读版和具体证据继续保留，本次未继续会话搜索。上表3项不计当前App故障。Swift 63条声明分类、C/ObjC 135条声明分类、第三方233项与生成PNG资源另列；不以已分类声明或第三方来源记录新增自有执行体阅读数。

### 表外、第三方与生成资源边界

- 第三方233项单列：`tools/mtapy` 20个Python文件199项，复用既有来源证据；`.agents/skills/lieflat-charts` 4个JavaScript文件34项（30个函数/回调、4个顶层），保留独立作者、PolyForm Noncommercial许可及安装来源。以上不归为项目自有应用实现。
- `apps/FrsetNext/Vendor/ocr/{onnxruntime_c_api.h,onnxruntime_ep_c_api.h,onnxruntime_error_code.h}` 为3份Microsoft/MIT第三方头，实际文件版均为`e7facb517cd3fc10a446030a855c7101454bc111`；声明统计见下表，独立于上述182条C键及自有执行体审阅数。
- `apps/FrsetNext/Sources/FrsetStatsBar/frset_runcat_frames.c` 的10段RunCat Neo/Apache-2.0预生成PNG按资源分类，不增报函数；该文件2个访问函数仍归项目自有runtime。生成资源数量与声明数量分别记载。
- `apps/FrsetNext/tools/{amd_inject_smoke,amd_mcpui_probe,amd_mirror_smoke}/main.swift` 已按existing_test收录原非Swift表；主构建build.sh只采Sources，两smoke的Channel/Decoder依赖在`13c6769a5270a6b6491bb9375da003b9d2833e4c`已删除，不恢复或运行旧工具。mcpui的本机adb、外接设备/root/helper APK及远端进程退出状态未采样。另1份入图YAML属于Skill配置，无执行入口。
- CodeGraph本次实际同步2个生成器文件、68节点，5.3秒exit0；随后status为426文件、17,712节点、41,716边，Index is up to date。9份Shell和3份ORT头未入图。主Swift符号索引与模块规模头部按原入口更新为348文件、128,637行、12,908声明、4,785函数类；产品源码与既有编译输入不变。

### 2026-12-07 ORT第三方头声明统计

使用本机libclang正式C语法入口，仅解析`onnxruntime_c_api.h`及其包含的另外两头，目标`arm64-apple-macos13`、C11、当前macOS SDK；exit0、诊断0。按展开位置归属各原文件，去重同一位置/种类/名称的游标，排除系统头、参数和预处理定义；`ORT_API2_STATUS`等宏展开后的函数指针计字段，`ORT_RUNTIME_CLASS`产生的不透明struct前向声明与typedef按实际语法分别登记。统计仅涵盖该macOS条件分支，不包含Windows或C++分支，也不新增第三方逐体审阅结论。`ORT_API_VERSION`为31。

下列文件均位于`apps/FrsetNext/Vendor/ocr/`，版权/许可直接来自各文件首部的Microsoft Corporation / MIT标注。struct列为“定义/前向声明”；函数指针数是相应字段或typedef的子集；typedef与struct/enum可指向同一类型，各列不得当成互斥API实体相加。

| 文件 | 行数 | 全局函数声明（有体） | struct定义/前向 | union定义 | enum类型/枚举值 | typedef（其中函数指针） | 字段（其中函数指针） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| onnxruntime_c_api.h | 9,227 | 6（0） | 20/59 | 0 | 24/126 | 113（16） | 625（535） |
| onnxruntime_ep_c_api.h | 3,315 | 0（0） | 16/24 | 1 | 5/14 | 33（3） | 189（164） |
| onnxruntime_error_code.h | 98 | 0（0） | 0/0 | 0 | 1/16 | 1（0） | 0（0） |

沿既有完整范围对照：原表434个源码文件，加这3个第三方头，共437个源码文件；CodeGraph的426个输入为425个源码文件及1份YAML配置，另9份Shell已在原表、3份ORT头在本节单列。10段预生成PNG仍作为既有C文件内资源另列，不增加源码文件或自有函数数；第三方来源/声明统计与自有完整体证据分别保留。

## 2026-12-07 非Swift原阅读身份字段归位

当前非Swift原表为83个有记录文件、1,324项，包含另列的2个Swift工具文件31项。原有180条空`reviewed_revision`均为`runtime / has_body=1 / REVIEWED_OK`：`FrsetStatsBar/frset_runcat_frames.c` 2条、`frset_sensor_names.c` 5条、`frset_barsettings.m` 1条、`frset_barwidgets.m` 172条，路径均位于`apps/FrsetNext/Sources/`。本次仅将原注记中的实际阅读身份及原作者/消息来源归入非Swift清单与审查记录的版本栏：75条原文为`cfa1de4b工作区`，105条为`cfa1de4b工作区当前完整体`；不将其改称纯净提交，也不另造包名。原注记、状态、行动、量测与原字段为空的Git历史保留，新增执行体审阅0。Swift专用台账不新增这些非Swift行。

2026-12-04 存储四入口45键沿 `work/storage-four-entry-current-3bcfadb8.md` 按原完整键合入：四个存储声明补 `REVIEWED_OK/KEEP`，其余追加原体与消费者证据，header及地图body两项继续 `NEEDS_MEASUREMENT`。清单保留12,878项，声明签名、行号、has_body未变；定向复用 `func_table.apply_reviews/write_csv`，符号索引及模块依赖图沿当前348文件规模复用。模块说明定位 `Features/Monitor/Storage/模块说明.md`。

同日 `HapticConfiguration.swift` 九个原存储键沿原20字段 `haptics_configuration_stored_nine_increment` 补 `REVIEWED_OK/KEEP`；实际文件版 `4c62dd75`，保留 `has_body=0/lines=0`。声明清单仍12,878项，审查记录8,452行、审阅台账5,704行、属性与ObjC表7,924行；两包合计仅13个原未读存储声明补状态，执行体增量0。具体初始化与消费链见 Haptics 原模块说明。

后续驱动八键沿原20最终字段 `haptics_driver_declarations_eight_increment` 合入：四个存储声明 `REVIEWED_OK/KEEP`，四个协议要求在 action/台账status记 `DECLARATION`，review_status沿原枚举保持 `NOT_REVIEWED`，八键has_body均0。当前审查记录8,460行、台账5,709行、属性表7,924行；声明总数仍12,878，Haptics待补证32键。

随后原B桥接头23键按包内九字段完整身份合入：非Swift表仍1,307项，23个无体声明的action及台账status为 `DECLARATION`，review_status仍 `NOT_REVIEWED`。22个现存自有定义的原执行体证据保留，另1个FSBarMergedButton为已删实现的遗留声明；C/ObjC原无体且NOT_REVIEWED筛选仍137，新执行体审阅0。当前审查记录8,483行、台账5,732行、属性表7,924行；源码及符号输入未变，两份原索引复用。

原24持图存储声明32键随后合入：原Swift表仍12,878项，32键has_body=0并补REVIEWED_OK/KEEP；审查记录8,515行、台账5,764行、属性表7,926行。两条属性新增为PinnedScreenshotManager.hasHidden/lastImage；原函数体证据和性能TODO保留，执行体新增0。原CSV缺失的内联Box.image交原生成器单列处理。

原B部件头51键随后合入：49个现存ObjC定义映射、2个已删实现的遗留声明，51键action/台账status为DECLARATION，原NOT_REVIEWED和has_body0保持。非Swift表仍1,307项、审查8,566行、台账5,815行、属性7,926行；两头累计74个已读无体声明，新执行体0，原符号索引复用。

OCRHelper独立头四键随后合入，沿原OCRHELPER归属及README文档路径记DECLARATION并复用同四个ObjC定义。当前非Swift1,307项、审查8,570行、台账5,819行、属性7,926行；C/ObjC累计78个无体声明已分类，原无体NOT_REVIEWED仍137，尚59个未分类无体候选。新执行体0，原符号索引复用。

 | 文件 | 内容 | 生成方式 |
|---|---|---|
| `FrsetNext-函数清单.csv` | **Swift 声明清单**（属性 + 函数）。列：`module,file,owner,kind,name,signature,line,lines,complexity,feature_id,doc_path,perf_priority,review_status,reviewed_revision,review_note,action,measurement,perf_issue`；`signature` 为声明到 `{` 前的归一化文本，用于区分同名重载 | `python3 tools/func_table.py`（唯一解析器，勿手改） |
| `FrsetNext-函数清单-非Swift.csv` | **非 Swift 索引**：`language,file,owner,kind,name,line,lines`，覆盖 `FrsetStatsBar/*.m`（ObjC 方法 + 内嵌 C 函数）、`*.c`、`tools/*.py`。声明级定位，不参与 Swift 台账对账 | `python3 tools/non_swift_func_table.py`（生成物） |
| `函数审查记录.csv` | **逐函数审查结论的来源**（人工维护）：`file,owner,name,signature,review_status,reviewed_revision,review_note,action,measurement,perf_issue`。生成时按 `file+owner+name+signature` 合并进函数清单；同名多行禁止按名字回退（防虚报已读） | 人工阅读源码后追加；状态取值 `NOT_REVIEWED / REVIEWED_OK / NEEDS_MEASUREMENT / NEEDS_FIX / FIXED / VERIFIED` |
| `函数审阅台账.csv` | 逐函数审阅结论（KEEP/UNSURE + 调用点证据） | 人工审阅后维护；行号随 `func_table.py` 重跑重锚（`rebuild_ledger.py --strict`） |
| `预览窗口排查.csv` | 全部自建窗体、附属弹层、系统文件面板与提示框的目录及问题记录（136 行登记） | 随窗口源码改动和用户反馈持续更新（手写） |
| `2026-10-20-个性化覆盖核对.csv` | 个性化设置项接入核对 | 一次性证据（勿扩） |
| `UI与架构审计清单.csv`、`源文件分层与组件画像.csv` | UI 架构审计产物（层级违规/组件切片） | `python3 tools/ui_arch_audit.py` 产出（勿手改） |
| `源码与文档映射.csv` | **功能归属唯一映射**：源码路径前缀 → feature_id → 实现文档（2026-11-23 新增） | 手写维护；`func_table.py` 读它填 `feature_id/doc_path` 两列 |

## 窗口目录维护

- 目录范围：`apps/FrsetNext/Sources/` 中 Swift 与 `FrsetStatsBar/` Objective-C 的窗体创建入口、SwiftUI sheet/popover、系统文件面板和提示框。普通内嵌页面按所属窗口定位；同一窗口类的多个显示器实例不重复登记。
- 2026-11-19 登记 136 行：`W-` 自建窗体 56 行（含面板、覆盖层和隐藏宿主），`P-` 附属弹层 16 行，`F-` 文件选择入口 31 行，`A-` 提示/确认入口 24 行，`S-` 共享系统面板 2 行，`H-` 历史及非活动实现 7 行。一个文件内存在多个呈现入口时分别记录。
- 按「源文件 + 定位符/入口」找到实现；用同一源文件及所属类型/函数查阅 `FrsetNext-函数清单.csv` 和 `函数审阅台账.csv`。定位符中标出的行号是登记时位置，代码变化后一起更新。
- `minSize` 为整窗约束，`contentMinSize/contentMaxSize` 为内容区约束；初始大小与内容加载后的动态大小分别记录，不能只凭 `.resizable` 判断能否改变尺寸。
- 新增、修改、移除窗体或收到相关反馈时，同次更新原行。问题记录追加日期、现象、处理位置及运行结果；同一窗口沿用编号，已移除实现保留历史，不再建立另一份窗口目录。
- 「源码登记日期」与「实测日期与结果」分别维护。当前未运行的入口标记「待实测」；完成真实交互后写入日期、窗口大小和实际行为。

## 对账口径

### 生成代码与生成物的实际去向（2026-12-05）

本节依据 `6546ce50` 的两份原表、原生成器收集入口及已有文件标记，补充来源口径；下列数量沿原记录归属保留。

| 来源 | 收集规则与实际去向 | 原表数量 |
|---|---|---|
| `Sources/FrsetStatsBar/frset_runcat_frames.c` 的预生成PNG字节资源 | 文件头第3行明确“资源内嵌封装（黑白双版预生成）”，资源来源为RunCat Neo。`collect()`收C源码，`scope_of()`按Sources路径归`runtime`；数组内容由资源封装持有，函数索引只收接口 | C文件2个有体函数均`REVIEWED_OK`；配套头文件2个无体声明为`NOT_REVIEWED`、`action=DECLARATION`。合计4条，均已计入非Swift原表；预生成标记指资源字节，未提供接口函数的生成来源 |
| `FRONT/manual/index.html` | `tools/make_manual_site.py:13,126`定义并写入此唯一HTML；非Swift `LANGUAGES`不收`.html`，其中内联JS随HTML产物留存 | 输出HTML贡献0条；生成器本身3个Python函数及1个顶层入口已在非Swift原表，4条均`REVIEWED_OK`、`source_scope=tool` |
| Swift编译器生成的ObjC入口 | `App/FrsetNextApp.swift:219–220`说明`application(_:open:)`满足代理要求后产生ObjC入口；Swift原表按源声明收录，生成器不读取二进制符号 | 自动生成的ObjC桥接入口新增索引条目0；源方法沿原Swift记录保留 |
| 第三方Python `tools/mtapy/` | `non_swift_func_table.scope_of()`第一个路径分支统一归`third_party`，包含该目录下实现、demo与既有测试；当前源文件与原表证据未给这些条目整文件自动生成标记 | 20个文件、199条已计入非Swift原表：192 `REVIEWED_OK`、2 `FIXED`、5 `NEEDS_MEASUREMENT`；199条继续按第三方统计 |
| 构建/缓存及文档索引产物 | Swift入口仅遍历`apps/FrsetNext/Sources`的`.swift`并排除`._*`；非Swift入口遍历Sources、tools、FRONT、deploy、docs/30-测试，另读apps/FrsetNext及其tools顶层，排除隐藏目录、`node_modules`、`__pycache__`和不支持的后缀。apps下build/DerivedData/`.build`及二进制、字节码、CSV、Markdown索引均不进入这些收集入口 | 此类产物的函数条目0；未盘点产物文件总数 |

生成器没有按`generated`文字统一排除源码；范围内受支持的源文件继续按实际声明入表。Swift原表没有`source_scope`；非Swift原表该列只有`runtime/tool/existing_test/third_party/historical_tool/build`。两表均未保存逐文件`generated`、生成器来源或输入文件字段，因此无标记代码的生成来源数量仍未知；本节已给出可由现有标记与生产入口确定的去向。Swift中另一个“自动生成”命中为`PreviewMarkdownRenderer.swift:10`的标题目录功能描述，仍按普通源码归属。

本来源补充沿用原状态：Swift的63条与非Swift的135条原`NOT_REVIEWED`均已有`action=DECLARATION`，合计198条已分类声明；真实未读0。上述预生成资源的两个头声明已包含在135条内。

- 函数清单以 `apps/FrsetNext/Sources/**/*.swift` 为准，由 `tools/func_table.py` 唯一解析：
  多行字符串 / 块注释按状态剥离，属性访问器与闭包初始化器的体跳读，因此
  **getter 内局部 `let` 不计入成员、SQL 字面量里的 `{}` 不污染括号深度**（v259 修）。
- 口径边界（2026-11-24 明示，别再混着说）：① `FrsetNext-函数清单.csv` **只收 `.swift`**；
  `FrsetStatsBar/` 的 C/ObjC 与 `tools/*.py` 在**另一份** `FrsetNext-函数清单-非Swift.csv`
  （声明级索引，274 条：objc 169 / c 53 / python 52）。两份表不合并、不互相换算总数；
  说「全项目函数数」时必须分别报「Swift 4,542（函数类声明）/ 非 Swift 274（声明级）」。
  ② 函数体内的嵌套函数（如 `func both(...)`）按设计不入表，只算所属的外层函数。
  ③ 非 Swift 索引是正则声明级扫描：ObjC 宏生成的方法、C 静态内联可能漏记，不当作审查台账。
- 符号索引 `docs/00-总览/符号索引.md` 由
  `python3 tools/symbol_index_md.py apps/FrsetNext/Sources docs/00-总览/数据表/FrsetNext-函数清单.csv docs/00-总览/符号索引.md` 生成，
  改代码后与 CSV 一起重跑。
- **逐函数审查状态来自 `函数审查记录.csv`，不是生成器开关**：没有记录的声明一律
  `NOT_REVIEWED`；`REVIEWED_OK / FIXED / VERIFIED` 必须有人读过函数体并写下结论。
  `VERIFIED` 另需实际运行/测量证据，编译通过不算。
- **2026-11-25 全量里程碑**：4,542 条函数类声明全部读过（主线 200 条 + 21 个审查子代理
  4,342 条，子代理结论经主线抽查对质后合并）；`REVIEWED_OK 4,406 / NEEDS_FIX 15 /
  NEEDS_MEASUREMENT 48 / FIXED 73`。合并口径：主线已写结论的条目优先，片段按
  `file+owner+name+signature` 精确对号（同名多行禁止按名字回退）。非 Swift 348 条
  声明亦在记录里（signature 为空、按 file+owner+name 对应）。抽查方式：随机取记录
  与源码对质（本轮抽 4+5 条全对上）。
- 三方对账：`python3 tools/rebuild_ledger.py --strict` → `python3 tools/reconcile.py`（函数清单 ↔ 台账 ↔ 符号索引/依赖图数字全部一致为全绿）。
- `feature_id`/`doc_path` 两列由 `func_table.py` 按 `源码与文档映射.csv` 的**最长前缀匹配**自动填入；
  匹配不到的声明两列填 `未映射`（明确标注，不生成不存在的链接）。
  同名重载靠 `file + owner + kind + name` 定位，禁止只按函数名建映射。
- **映射率 ≠ 文档内容正确性（2026-11-24 审计包 03 口径钉死）**：`doc_path` 非空只证明
  「该文件归属于哪份模块说明」，**不证明该函数在文档里有逐条说明**。2026-11-24 抽查
  （12 个 ≥12 行的复杂函数）：6 个符号在所属模块说明中被提及，6 个未提及——属预期，
  模块说明按「结构/链路」组织而非逐函数罗列。`0 未映射`、`reconcile 全绿` 都**不得**
  换算成「文档已逐函数核实」。要求逐函数定位时用 CSV 的 `file+owner+name+line` 回源码，
  不要把 `doc_path` 当精确章节锚点（表里没有章节锚点字段；需要时在 `源码与文档映射.csv`
  单表内扩展，不另造第二套解析器）。
- `func_table.py` 的其余已知边界：`override_symbol` 无参数签名（区分不了同名重载）；
  行数/复杂度来自轻量解析近似。
- 原版功能核对（`docs/30-测试/原版功能核对/`）里的 `原版-*` 来自原版二进制解析，**不要用重建版数据覆盖**。

## 重跑顺序（改源码后）

```bash
python3 tools/func_table.py
python3 tools/rebuild_ledger.py --strict
python3 tools/symbol_index_md.py apps/FrsetNext/Sources docs/00-总览/数据表/FrsetNext-函数清单.csv docs/00-总览/符号索引.md
python3 tools/swift_catalog.py
python3 tools/reconcile.py
codegraph sync .
```
