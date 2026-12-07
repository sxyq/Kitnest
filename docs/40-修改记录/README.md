# 40-修改记录

## 2026-12-07 AMD工具证据与声明解析

原生成器递归收录三份AMD遗留Swift工具并按`existing_test`分类，定向生成保留其他原记录。共享解析沿同一正式入口补同行多绑定、区分跨行if/guard条件体；Noether已读440行对应73个现行键，3项工具问题由5个`NEEDS_FIX`键承载，不改动或运行旧工具、不恢复其已删依赖。5个改动生成器函数按`d91d1010acd76f2f33a7b5c0bc7d80dbdbd34c9c+WORKTREE`完整复读，原阅读历史保留。

主Sources仅StatsDataProvider净增6个stored身份、OCRHelper两个条件绑定重分类；复用B/24实际文件阅读证据，新增执行体0。原函数清单、审查记录、台账、属性表及两份Swift索引同步真实身份；当前Swift12,908键、原非Swift表1,397键，原量测及UI待办照旧。具体版本、入口与问题承载键见原源码说明和原表。

## 2026-12-06 非Swift审阅范围与工具证据补录

沿既有审阅结果更新非Swift函数清单：补录`tools/func_table.py`的`read_csv`、`write_csv`当前版证据，归档`extract_ast_csv.py`两个函数与顶层执行，以及外部Skill的34个完整身份项并标为`third_party`。保留历史路径、原阅读版本与导入即执行属性；外部Skill项不归作项目自有实现。

## 2026-12-04 官网site.js六个稳定证据批次

原非Swift清单及审查记录按当前完整声明导入216函数体和1顶层入口：函数191 `REVIEWED_OK`、23 `FIXED`、2原量测TODO，顶层另列`REVIEWED_OK`。两新体独立入表、两旧回调保留删除去向；188体沿原未变全文证据，a332/3c4585/caba分别保留实际阅读版本。定向生成只涉及site.js，217个当前键与交付完整匹配；本包不重复网页源码修改或UI/性能验证。

## 2026-12-04 Manual原三文件15键证据归档

原20三个稳定文件包按完整原键及各自实际阅读版同步原函数清单、审查记录和台账，新增15个`REVIEWED_OK`执行属性结论。正文解析、搜索、编号步骤及演示状态消费链沿原完整交付；已提交`8daf1e6f`的`isExpanded`修复及无UI编译结果保留，实机TODO沿原记录。

## 2026-12-04 官网motion稳定文件包

B原包19个函数/回调/初始化IIFE键及1个顶层入口按完整原键导入现有非Swift清单、审查记录：19 REVIEWED_OK、1原FIXED。原Turing全文版本a0ef2732、reveal原改后阅读版和B入口读取656f1143分别保留，caba11e0仅为文件定位。沿原README记模块范围；site.js待独立稳定交付，UI及量测沿原TODO，不重跑旧源码修复或编译。

## 2026-12-04 台账工具两键现行消费链

接收A的ledger_top_level_review_increment：rebuild_ledger.py顶层复用Hooke未变全文7283ef1f，main及5个辅助函数按9cc95792补读；两原键沿现有非Swift清单与审查记录补证。main保留FIXED，顶层维护元数据保留REVIEWED_OK，不用EVIDENCE字典生成Swift已读结论；声明与执行体按has_body重锚，未知执行体仍记NOT_REVIEWED。此包无源码差异，不重跑旧生成批次。

## 2026-12-03 Manual空白搜索

`Features/Manual/ManualView.swift:375–380`的`ManualTreeRow.isExpanded`改用与上游相同的空白裁剪判定，差异`+1/-1`；原24已交完整体与直接消费者，读取版本`0e47e701 + WORKTREE`。原三表记`FIXED`；同包三文件无UI类型编译1.634秒、exit 0，实际搜索/展开交互保留原TODO。实现说明沿`20-源码实现/README.md`的Manual节维护。

按模块持续维护的修改记录。一个模块一份 `变更记录.md`，重要变更追加条目，完整历史以 git 为准。

> **不再按事件新增文档（2026-11-22 起，b974585）**
>
> 「今天干了什么」「某次事故复盘」「某个需求落地」都不单独建文档。
> 新产生的内容按归属并入既有文档：
> - 流程、发布、排障、启动纪律 → [`00-总览/开发工作流.md`](../00-总览/开发工作流.md)
> - 模块行为、界面规则 → `10-需求/NN-规格-<模块>.md`
> - 实现机制与调用链 → `20-源码实现/<代码路径>/模块说明.md`
> - 函数级结论 → [`00-总览/数据表/`](../00-总览/数据表/)（函数清单/台账/映射 CSV）
> - 窗口/浮层 → [`00-总览/数据表/预览窗口排查.csv`](../00-总览/数据表/预览窗口排查.csv)
>
> 对应关系与新增文档的三道门槛见 [`00-总览/工程结构与构建.md`](../00-总览/工程结构与构建.md) 第 7 节。

## 条目格式（每条修改至少记录）

```markdown
### <日期> <一句话结论>（<git 短提交号>）
- 需求/原因：（用户原话或根因）
- 涉及文件与关键函数：（仓库相对路径 + 类型/函数名）
- 修改后行为：（用户可感知的行为差异）
- 已确认结果 / 未确认事项：（实测方式与结果；没验的如实写「未确认」）
```

## 维护规则

- **跨模块变更**：在主要负责模块记录完整条目，其他模块写一行「另见 <模块>：<日期> <结论>（<提交号>」即可，不重复全文。
- **不能每做一次修改就创建一份新的事故报告、完成报告或执行总结**——条目追加到对应模块的 `变更记录.md`。
- **已有历史记录保留，不随意删除真实证据**：2026-11-23 之前的带日期一次性审计报告已归档到
  [`90-历史归档/审计报告/`](../90-历史归档/审计报告/)（只读）；`变更记录.md` 的「完整提交索引」节
  保留 `git log` 输出，根因细节用 `git show <提交号>` 复核。
- 新条目插在「重要变更条目」节顶部（时间倒序）。

## 模块 ↔ 源码 ↔ 文档对照

| 变更记录 | 源码路径 | 源码说明 |
|---|---|---|
| [Capture](Capture/变更记录.md) | `apps/FrsetNext/Sources/Features/Capture/` | [20-源码实现/Features/Capture/](../20-源码实现/Features/Capture/模块说明.md) |
| [Clipboard](Clipboard/变更记录.md) | `Features/Clipboard/` | [20-源码实现/Features/Clipboard/](../20-源码实现/Features/Clipboard/模块说明.md) |
| [Panel](Panel/变更记录.md) | `Features/Panel/` | [20-源码实现/Features/Panel/](../20-源码实现/Features/Panel/模块说明.md) |
| [Monitor](Monitor/变更记录.md) | `Features/Monitor/` | [20-源码实现/Features/Monitor/](../20-源码实现/Features/Monitor/模块说明.md) |
| [Storage](Storage/变更记录.md) | `Features/Monitor/Storage/` | [20-源码实现/Features/Monitor/Storage/](../20-源码实现/Features/Monitor/Storage/模块说明.md) |
| [Island](Island/变更记录.md) | `Features/Island/` | [20-源码实现/Features/Island/](../20-源码实现/Features/Island/模块说明.md) |
| [TransferDock](TransferDock/变更记录.md) | `Features/TransferDock/` | [20-源码实现/Features/TransferDock/](../20-源码实现/Features/TransferDock/模块说明.md) |
| [Settings](Settings/变更记录.md) | `Features/Settings/` | [20-源码实现/Features/Settings/](../20-源码实现/Features/Settings/模块说明.md) |
| [Onboarding](Onboarding/变更记录.md) | `Features/Onboarding/` | [20-源码实现/Features/Onboarding/](../20-源码实现/Features/Onboarding/模块说明.md) |
| [AI](AI/变更记录.md) | `Features/AI/` | [20-源码实现/Features/AI/](../20-源码实现/Features/AI/模块说明.md) |
| [Toolbox](Toolbox/变更记录.md) | `Features/Toolbox/` | [20-源码实现/Features/Toolbox/](../20-源码实现/Features/Toolbox/模块说明.md) |
| [Archive](Archive/变更记录.md) | `Features/Archive/` | [20-源码实现/Features/Archive/](../20-源码实现/Features/Archive/模块说明.md) |
| [StatusBar](StatusBar/变更记录.md) | `Features/StatusBar/` | [20-源码实现/Features/StatusBar/](../20-源码实现/Features/StatusBar/模块说明.md) |
| [Recording](Recording/变更记录.md) | `Features/Recording/` | [20-源码实现/Features/Recording/](../20-源码实现/Features/Recording/模块说明.md)（独立模块说明，未并入 Toolbox） |
| [Haptics](Haptics/变更记录.md) | `Features/Haptics/` | [20-源码实现/Features/Haptics/](../20-源码实现/Features/Haptics/模块说明.md) |
| [FrsetStatsBar](FrsetStatsBar/变更记录.md) | `FrsetStatsBar/` | [20-源码实现/FrsetStatsBar/](../20-源码实现/FrsetStatsBar/模块说明.md) |
| [Core-UI](Core-UI/变更记录.md) | `apps/FrsetNext/Sources/Core/UI/` | [20-源码实现/Core/UI/](../20-源码实现/Core/UI/模块说明.md) |
| [Core-Motion](Core-Motion/变更记录.md) | `Core/Motion/` | [20-源码实现/Core/Motion/](../20-源码实现/Core/Motion/模块说明.md) |
| [Core-Runtime](Core-Runtime/变更记录.md) | `Core/Runtime/` | [20-源码实现/Core/Runtime/](../20-源码实现/Core/Runtime/模块说明.md) |
| [App](App/变更记录.md) | `apps/FrsetNext/Sources/App/` | [20-源码实现/App/](../20-源码实现/App/模块说明.md) |
