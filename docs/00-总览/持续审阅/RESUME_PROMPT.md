# 新对话恢复提示词

继续sxyq/Kitnest全量深度审阅与重构，持续使用多个子代理分阶段研究、实施、交叉复核和提交。

先读refactor/deep-review-full与refactor/deep-review-lite的真实最新远端HEAD，再读docs/00-总览/持续审阅/README.md、TASK_SPEC.md全文、AGENT_RULES.md、HANDOFF.md、PROGRESS.md、recovery/CHECKPOINT.json及任务/问题/批次表。全局任务权威在Full；Lite保持独立证据与适配。

最新一轮因执行环境offline/exec 502及大CSV上传中断停在恢复控制检查点。P00已确认；P01源码树尚未交付。恢复补丁的目标Store SHA已核对，但其余本地工具/表/agent-notes是否能找回须重新确认。先保全工作区，不reset/clean/覆盖，不从历史通过状态推定本轮完成。

优先闭合B-P01-001-FULL/LITE：Full仍76旧记录（55工具需复审），核实后预计77；Lite正式记录未写，候选73。按本版工具与实际源哈希重审、重建关联、定向生成、验证保留和真实运行结果，再原子提交并非强推读回。macOS验收明确待测。之后才继续Lite OCR三函数来源路径修复及受限adapter签名迁移，其他来源/取消/标注事项分别开放。

此提示只导航，不缩减原29章全量任务。授权已在当前任务给出，不重复请求权限；若环境仍不可用，说明实际阻断并保存可保存的真实检查点。
