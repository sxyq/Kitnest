# 最新交接

## 版本和权威入口

本专项为 `sxyq/Kitnest` / `DEEP-2026-12-07`，当前 `lite`。固定基线与树见BASELINE.json。已确认远端专项分支起点分别为full `d91d1010acd76f2f33a7b5c0bc7d80dbdbd34c9c`、lite `94e25f6199fce6719b327b705be1cc2474bd6394`；初始化批次B-P00-001准备提交，最终SHA从同批Git消息及远端读取取得，不预填自身SHA。

全局控制快照已从full专项分支读回确认：`26bb3299e6675144c4c5b30218b59d0888b50343`。Lite本地任务的父项/依赖先查本表，未找到时查此提交的 `docs/00-总览/数据表/持续审阅任务.csv`；当前外部ID为DR-03-001、DR-17-002。不要复制全局总表。

先读README.md→TASK_SPEC.md全文→AGENT_RULES.md→任务/问题/验证/批次表；原函数表与历史证据保留。

## 当前和下一批

1. B-P00-001：固定基线、全文任务书、248项全局任务、文件/文档覆盖、双分支与环境限制。远端提交后核查树和差异。
2. B-P00-002：审计工具代理正在扩展现有主表的稳定身份/指纹/独立轮次；原Swift清单12902行、有体6801。原非Swift1324行与当前扫描1152行不一致，不可盲目覆盖；`rebuild_ledger.py --strict`未执行所宣称严格检查，已登记。
3. B-P01-001-FULL / B-P01-001-LITE：CaptureHistoryStore三项清理保护问题；对象/来源与测试应随实际源码批次入表。先完成小批次，不扩展为整个Capture重写。
4. 后续优先核查Capture缩略图全图解码候选及Lite OCR在await后读取可变历史路径的差异，实际研究后决定。

## 并发和验证

root提交和维护控制文件；requirements_control校核要求，audit_infrastructure修改指定工具，capture_review仅改两版本CaptureHistoryStore。只按已登记范围编辑，提交前重新读HEAD。

Linux无Swift/Apple SDK/CodeGraph，不部署、不运行用户App。两树完整哈希不代表依赖或macOS构建通过。远端正式分支可继续开发，本轮原始基线不随之改变。

若会话意外中断，只承认远端实际提交。当前准备中的源码/工具若未在远端找到，不推定已实现；按任务与问题重新恢复。
