# Kitnest 旧审阅资料公开归档（安全子集）

归档来源：GitHub 公开仓库 `sxyq/Kitnest`；Full 基线 `main@a74e5720de3873ee9b4daeb4cea6e4eefb025c9e`，Lite 基线 `variant/without-transfer-cast@94e25f6199fce6719b327b705be1cc2474bd6394`。

本分支只收录下表 10 份经独立内容筛查的旧审阅文件：Full 的 9 份路径映射为 `full/<原仓库路径>`；Lite 对应的 9 份中 8 份与 Full 字节一致，另 1 份不同版本映射为 `lite/<原仓库路径>`。其余本机旧资料包含用户私有内容、机器路径、会话标识或内部实现细节，未纳入本分支并继续保留本地；因此本目录是公开资料子集，不代表完整归档。

| 原路径 | 归档路径 | 字节 | SHA-256 |
|---|---|---:|---|
| `docs/00-总览/数据表/2026-10-20-个性化覆盖核对.csv` | `full/docs/00-总览/数据表/2026-10-20-个性化覆盖核对.csv` | 4241 | `740511fe367b1de3564a3abb71d6415c9f184f221ed4e6b5e6237956f09bae51` |
| `docs/00-总览/数据表/UI与架构审计清单.csv` | `full/docs/00-总览/数据表/UI与架构审计清单.csv` | 20487 | `e163bb14d94ccfc3dd4750b65496e150fa8068beec51d3452a0271f6f0f81d9f` |
| `docs/00-总览/数据表/源文件分层与组件画像.csv` | `full/docs/00-总览/数据表/源文件分层与组件画像.csv` | 52818 | `36d04d1895ae2f974e6de5d3041960d384c0c58c5a64a9ea3583cfadbcb8b299` |
| `docs/90-历史归档/审计报告/2026-10-19-重复实现扫描.md` | `full/docs/90-历史归档/审计报告/2026-10-19-重复实现扫描.md` | 11698 | `134bc534c58f1afd8b0a912349b753091dcf916e243a3f4842d247ef500dc19f` |
| `docs/90-历史归档/审计报告/全量UI交互与DDD架构审计报告.md` | `full/docs/90-历史归档/审计报告/全量UI交互与DDD架构审计报告.md` | 26099 | `5dff39cdf4cc5691c5b6d393930e41f89e826356b650708d6043b4e080f8d682` |
| `docs/90-历史归档/性能审计/入口调用链.csv` | `full/docs/90-历史归档/性能审计/入口调用链.csv` | 171146 | `84865b990fecd8084ab7ddb7d9e85ac2ac07198dace98e25ff84806e7e2f3be4` |
| `docs/90-历史归档/性能审计/存储与性能实测报告.md` | `full/docs/90-历史归档/性能审计/存储与性能实测报告.md` | 7761 | `92b0216fee06013eb502c58eabf75ba2f1e16eecc84e4841b4ba67e0b574a12a` |
| `docs/90-历史归档/性能审计/审计流水.csv` | `full/docs/90-历史归档/性能审计/审计流水.csv` | 6695 | `f3a67e93363b11c3ca87a409de0cac2e27c2000a472079731d55f36e438066a7` |
| `docs/90-历史归档/性能审计/调用链资源画像.csv` | `full/docs/90-历史归档/性能审计/调用链资源画像.csv` | 13511 | `3117eabb3621351dd1466957a83c26a8896c40f8edf30bcb0e70c4f4f602d6af` |
| `variant/without-transfer-cast:docs/90-历史归档/性能审计/存储与性能实测报告.md` | `lite/docs/90-历史归档/性能审计/存储与性能实测报告.md` | 9191 | `02bca0054fb7f407ceecee3707e91aca6ff5fa9c41a3e0abbd86023c9ab906d0` |

## 恢复

```sh
git fetch origin archive/pre-deep-review-audit
git archive --format=tar FETCH_HEAD full lite | tar -x -C /path/to/restore
```

文件恢复至 `/path/to/restore/full/docs/...` 或 `/path/to/restore/lite/docs/...`。清单中的字节数与 SHA-256 用于远端取回后的逐项核对。
