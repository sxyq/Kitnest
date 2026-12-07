# 最新交接

审阅轮次 `DEEP-2026-12-07`，当前版本 `lite`。

完整原始要求仍以TASK_SPEC.md为准。Full P00已确认 `26bb3299e6675144c4c5b30218b59d0888b50343`，Lite P00已确认 `1caefe4e5f02ca199cd81b127343978b3bd788d8`。原始正式基线仍以BASELINE.json为准。本恢复提交只更新控制资料及补丁存档。

Lite全局父任务/依赖的权威快照仍为Full P00 `26bb3299e6675144c4c5b30218b59d0888b50343`；DR-03-001与DR-17-002先本表后该快照解析。不要复制全局总表。

## Lite Store恢复子批

- 台账安全预检子批已在远端 `f6dfe4f8e8d58ab6c0f6a08a1f39ee379b9fbc0f` 读回，留存原始4,306个台账行；不扩大其严格放行条件。

`B-P01-LITE-STORE-RECOVERY` 从 `07fb3160` 应用存档补丁，目标源码SHA-256 `1e20e296c0dc25664d4aec2e33ffe9c8b23aac2ef8f6ac49602baf628ce6b126`。已更新Swift主表、历史台账坐标、符号索引与Capture模块记录；T-P01-LITE-CAPTURE-SQLITE为Dot Linux临时SQLite语义3/3，不是应用测试。以下离线事实保留为此前快照；Lite Store源码已不再停在P00。Full、本轮正式审阅指纹、审阅工具及macOS故障注入均须独立完成。

## 当前阻断与保存边界

2026-12-07执行环境被标记offline；实际exec返回连接502。此前两次约33.6MB历史CSV的完整blob上传均发生执行运行时替换，没有形成P01分支提交。GitHub连接器的小文件写入仍可用，授权未被撤回；不得要求用户重新授权已经允许的工作。

本次是**恢复控制检查点**。业务源码路径、工具和原主表仍为P00版本。本检查点保存交接与一份经过字节哈希核对的 [Store恢复补丁](recovery/CaptureHistoryStore.patch)，以及 [机器可读恢复事实](recovery/CHECKPOINT.json)。不能把补丁存档描述为源码树已应用。

补丁针对两版固定P00同一311行源码。应用后的327行文件SHA-256必须为：
```text
1e20e296c0dc25664d4aec2e33ffe9c8b23aac2ef8f6ac49602baf628ce6b126
```

root已从实际读回内容重建目标源并核对该SHA与离线前实测一致；离线后未运行git apply或编译。其他本地未提交工具、表、文档及agent-notes是否仍可找回尚未确认。若找不回，重新实施和验证，不冒称原文件已保存。

## 最后本地状态（不是远端源码交付）

| 项目 | Full | Lite |
|---|---:|---:|
| Swift原主表 | 12903 | 11619 |
| 非Swift原主表 | 1375 | 401 |
| 旧台账 | 11836 | 4306 |
| 工具测试方法通过 | 27 | 13 |
| 正式本轮记录已写 | 76（55条工具已失效需复审） | 0 |
| 真正补齐并核定后的候选 | 77 = Store18+工具56+probe3 | 73 = Store18+工具52+probe3 |

Full最后刷新由audit_infrastructure离线前实际执行；requirements的最后独立原表比较早于该刷新。Full当时主表中Store18与probe3为REVIEWED，55工具为REVIEW_REQUIRED，新测试尚无正式记录。Lite115行准确分类（88有体、27无体），11905行仍UNKNOWN；9组完整旧键歧义未解。机器识别不等于已审。

两版Store18有体=16方法/初始化器+2getter；另有13闭包和1defer人工分析，归入父体证据，不另加自动扫描完成数。4体改写：init、delete、pruneLocked、cleanOrphanThumbnails；新增Bool无体。保护了失败查询、内存降级、SQL删除失败三个分支。defer只安排重查，查询成功时才可能恢复乐观UI；没有跨数据库/文件系统原子事务保证。

旧行全部保留，非目标原字段与目标旧人工/性能字段无变化；Full台账人工载荷多重集保留，仅14坐标；Lite台账顺序和其他字段保留，仅14坐标。这是离线前结果，恢复后需重验。

## 先恢复并闭合当前批次

1. 先读取两专项分支最新HEAD及本HANDOFF。不要把分支重置到P00；本控制提交也必须保留。
2. 检查原工作树和agent-notes能否取得，先保全未提交/未跟踪文件。不得先reset --hard、clean或覆盖checkout。
3. 实际复核本轮工具、Store、测试、主表和证据。共享review_state.py已知SHA为7d3e3c68908d7d73d052b4176a194c1ac97388b1a23da5b8da06e7fd020b9796；没有其他完整源码快照就不能假定工具已恢复。
4. Full重读55条工具改变后的上下文，补新增测试对象；重新计算体/上下文并核对关联，才可能形成77条有效记录。原root准备脚本硬编码旧76/26等口径，不能原样重跑覆盖最终证据。
5. Lite建立自身研究/问题/验证和73候选的实际正式记录；工具关联本地任务DR-P01-LITE-X01/X02。Full全局父依赖快照不等于helper已支持跨表解析。
6. 更新既有Capture模块说明、修改记录、行为对照表及实际文档覆盖。新增9条macOS矩阵尚未经过最后独立文件复核。项目skill收尾与完整字典也未完成。
7. 运行真正适用测试与保存校验，形成源码+表+文档原子提交，以expected SHA、非强推更新专项分支并读回。若只保存恢复包，则仍标恢复检查点，不能标P01源码交付。

## 已发现且须接续的问题

ISS-CAP-001/002/003见补丁；macOS故障验收仍未运行。ISS-AUD-005是两生成器定向人工证据/范围保留，006/007是新helper在内部复查发现的失效与空ID缺陷；ISS-AUD-008是新Lite适配接入时的缺Capture防覆盖漏洞。以上工具修复曾在本地通过回归，尚未保存在本远端源码树。

原非Swift全量扫描缺172旧行、全语言/闭包/顶层缺口和CodeGraph验证仍分别开放。旧Lite台账工具在临时夹具中重现：`--strict` 返回1但删除历史行、写入待补占位；在不变生产表的副本上未重现删除。现有Lite工具默认只读，遵循 [定向重锚门禁](../../../tools/README.md#lite-台账写入门禁)，该门禁替代根工程指南旧命令。不自动写入新条目；宽范围逐体审阅、生成器与上下文指纹仍不由此工具完成。

OCR子批 `B-P01-002-LITE` 已读回 `908230d5adfd084401a9fba65796f33d28bb6c64`，确认实际源码改动：apply显式传url.path，CGImage入口透传，Data入口在Task前固定historyPath，教程通知及历史回填均使用该值。既有台账门禁不放宽。两方法签名迁移与受影响审阅状态见[迁移收据](LITE-OCR-IDENTITY-MIGRATION.json)；旧载荷仍为历史、未转为本轮通过。Store的updateOCR函数体及SQL未变，也未改其历史证据，调用者改为逐请求路径后的当前上下文复审仍开放。没有macOS运行，验收用可控的两次OCR逆序、已有截图来源与无路径对照。

普通工具条后续子批 `B-P01-003-LITE` 只修复 ISS-LITE-TOOLBAR-OCR-001：三种普通截图经同一暂存图登记后传入来源，面板关闭前固定原路径，仅「识字」显式交给OCR。Save copy不新登记；编辑/演示路径、翻译/复制并识别与无法证明来源的动作原样保留。Swift主表新增1个存储属性，历史4,306条仅12坐标变动，8个函数须复审。见[迁移收据](LITE-TOOLBAR-OCR-MIGRATION.json)。未运行Swift/macOS，待按普通截图模式验证通知及历史归属，独立追踪Store调用环境。

其他OCR来源契约ISS-CAP-004、Lite取消代际ISS-LITE-002、标注关闭/重开ISS-LITE-003、异常输入ISS-CAP-005、同步items死代码候选ISS-CAP-006分别开放。PERF-CAP-001的ImageIO仅为候选；没有画质变化或性能收益结论。

## 平台与协作边界

root唯一Git写入者；持续由requirements_control、audit_infrastructure、capture_review按阶段继续分工、交叉复核。不要只开启一次子代理后独自完成剩余工作。

本机Linux，没有Swift/Apple SDK/CodeGraph。Python SQLite3.53.1的3/3仅是独立语义探针；没有macOS编译、UI、应用级故障注入或性能通过。既有测试文档的CH-01至CH-09均未执行，完整提纲保存在CHECKPOINT.json。正式main与variant/without-transfer-cast只读，禁止强推、自动部署、重启用户应用或变更系统授权。

## 恢复后的安全命令

以下命令只在实际找回并复核本轮新工具后运行，不能在P00旧脚本上照抄。

Full：
```bash
python3 -B -m unittest discover -s tests -p 'test_review_state.py' -v
python3 -B tests/capture_history_sqlite_semantics.py
python3 -B tools/func_table.py --files Features/Capture/History/CaptureHistoryStore.swift
python3 -B tools/non_swift_func_table.py --files tools/review_state.py tools/func_table.py tools/non_swift_func_table.py tools/reconcile.py tests/test_review_state.py tests/capture_history_sqlite_semantics.py
python3 -B tools/reconcile.py
git -c core.whitespace=cr-at-eol diff --check
```

若从P00表重做或索引确已失效，再按原流程运行Full的rebuild_ledger、symbol_index_md和swift_catalog；旧--strict未实现有效严格契约，退出0不能替代人工字段保留对比。Full非Swift必须保持上述定向范围。

Lite：坐标预检 `python3 -B tools/rebuild_ledger.py --check --files Features/Capture/History/CaptureHistoryStore.swift` 已在实际表只读验证。其余命令仅在下述完整适配器实际恢复后使用。
```bash
python3 -B -m unittest discover -s tests -p 'test_lite_review_adapter.py' -v
python3 -B tests/capture_history_sqlite_semantics.py
python3 -B tools/lite_review_adapter.py
python3 -B tools/lite_review_adapter.py --check
python3 -B tools/reconcile.py
git -c core.whitespace=cr-at-eol diff --check
```

Lite不要运行旧两主表writer或旧rebuild_ledger；用adapter只重锚本批唯一方法键。需要时沿原symbol_index_md、swift_catalog更新索引。

正式记录写入后，须再用各版正确入口刷新状态，并运行独立记录核对；对象数量是核对预期，不能为了达到77/73批量填通过。
