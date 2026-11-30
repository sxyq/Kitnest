# AGENTS.md — Kitnest 项目指南

> 给在本仓库工作的 Agent / 开发者的操作手册。**先读本文再动手。**

## 项目是什么

Kitnest（原名 FrsetNext）：macOS 菜单栏效率工具（arm64，macOS 13+），对原版 Frset 的重建 +
功能增强。模块：剪贴板、文件中转、搜索与 AI、工具箱、网盘下载助手、
性能监测（STATS 引擎）、标注、使用统计等。

- 源码：`apps/FrsetNext/Sources/`（SwiftUI + AppKit 混合；FrsetStatsBar/ 为 C/ObjC 引擎）
- 构建：`apps/FrsetNext/build.sh`（约 3 分钟，产物部署到 `/Applications/Kitnest.app`）
- 打包：`apps/FrsetNext/package_dmg.sh` → `~/Desktop/Kitnest-1.0.0.dmg`
- 详细工作流：`docs/00-总览/开发工作流.md`（Git 规范 / 打包 / 安装测试 / 排障速查）
- 默认源码与命令入口：`/Volumes/Lexar/Project/kitnest-performance`（完整功能版）。公共 Git 目录保留在 `/Users/sunyiyang/Desktop/Project/frset-rebuild/.git`；全部源码与记录稳定后，将原主 checkout 转为 bare 历史库，保留唯一外置 linked worktree。原目录的用户数据留原址。

## 铁律（每次改动必走）

> **零打扰优先（2026-11-24 修订，覆盖下述流程里所有「必须部署/重启/出包」的旧口径）**：
> 用户正在使用电脑时**禁止**抢鼠标、改变前台焦点、弹出任何窗口、重启/终止 Kitnest、
> 运行 `launch_smoke.sh` / `pkill` / `open -a` / 会开窗口的深链与探针、覆盖 `/Applications` 的
> 构建部署、打 DMG 及其他会打断用户的操作。远端操作仅按用户当前明确要求执行。**默认允许**的是：静态分析、
> 独立无 UI 编译（`swiftc typecheck` / check.sh）、读现有日志与源码、git 提交。
> 任何窗口相关验证先记为「待许可验证」，交付时可以只报告「已准备好构建、未部署」；
> 部署/重启/冷启动闸门/DMG 只在用户明确授权独占时段时执行（此时先看 `git status` 保护未提交改动）。

1. **改 → 验证（默认零打扰档：无 UI 编译/静态检查/读日志）→ 重生成函数表 → CodeGraph 同步 → git 提交**；
   构建-部署-重启-DMG 属于发布动作，仅在用户明确授权时执行
   （DMG 指 `package_dmg.sh` 的**完整版**，不是 Lite 变体；Skill/AGENTS 与实际流程不一致时同一次改动里改掉）
2. **按文件归属保存本地提交**：保留用户和其他任务的既有改动、未跟踪项与运行数据；远端推送仅按用户当前明确要求执行。
   commit 写清楚：**需求原话 + 改动文件 + 具体改动**（含数值）+ 实测方式
3. **每次改完必须重生成函数表**：`python3 tools/func_table.py`
   （唯一解析器：跨行字符串/块注释按状态剥离，属性访问器体跳读，声明修饰符白名单；
   手工改表会让 owner/行号再次漂移）
   再 `python3 tools/rebuild_ledger.py --strict` 重锚台账（新增函数必须补 `EVIDENCE`，
   缺证据会失败——**不要用占位文案蒙过去**），
   然后 `python3 tools/symbol_index_md.py apps/FrsetNext/Sources docs/00-总览/数据表/FrsetNext-函数清单.csv docs/00-总览/符号索引.md`
   与 `python3 tools/swift_catalog.py`，最后 `python3 tools/reconcile.py` 必须全绿
   （CSV ↔ 审阅台账 ↔ 两份索引文档四步对账，v261 起闸门会区分「行号漂移」与「真缺函数」）
4. **每次改完必须重跑 CodeGraph 索引**：`codegraph sync .`
   （不 sync 时 `codegraph_explore` 会跳过「索引后已改动」的文件，拿不到源码）
5. DMG 版本号**固定 1.0.0 不变**；仅用户明确要求出包/发版时重打（用户分发用）
6. 更新后**是否本地重启 App 由用户决定**：禁止 Agent 自动 `pkill` / `open -a`；
   用户明确授权时可代为重启，之后不再抢前台

11. **启动路径纪律（2026-11-22 「点了打不开」P0 之后新增，违反即视为未完成）**
    - 启动路径（`applicationDidFinishLaunching` 到 `启动完成` 之间）**禁止任何同步 TCC / 同步 XPC / 同步等待**：
      `CGPreflightScreenCaptureAccess`、`CGRequestScreenCaptureAccess`、`AXIsProcessTrusted`、
      `SCShareableContent`、`AVCaptureDevice.authorizationStatus`、`NSAppleScript`、
      `Process.waitUntilExit` 一律改「后台队列查询 → 回主线程发布」。
      tccd 卡住会让 App 在画出第一个界面之前挂死，用户看到的就是“点了没反应”。
    - **单实例判定只能用内核对象**（`InstanceLock` 的 `flock` + pid 文件），不得只用
      `NSRunningApplication.runningApplications(withBundleIdentifier:)`：进程列表在「主线程卡死」
      与「僵尸（defunct）」两种状态下都会说谎，两种情况下旧实现都会让新实例自杀。
    - **禁止无条件 `NSApp.terminate(nil)`**：先判断旧实例是否还活着；不确定时选择**接管**
      （菜单栏重复一秒，比打不开一小时轻）。判活不能只看进程还在——必须看
      `instance.heartbeat`（每 2s 一跳）和锁文件里的 `build=` 构建戳；心跳 >12s 或构建戳不一致
      就接管，杀不掉就无锁启动，不准自杀。
    - `launch_smoke.sh` 会杀掉全部运行中的 Kitnest 实例：**只在用户明确授权独占设备时运行**
      （改完部署后想要冷启动验收的那次）；普通收尾不做。跑的时候仍是：杀 → 冷启动 →
      确认日志出现新的 `启动完成` 且没有 `已有实例在运行` / `应用退出`。**不通过不算改完。**
    - 排查与成因：`docs/00-总览/开发工作流.md` 第六节「启动不了 / 点了没反应 / 卡死」。

7. **窗口目录与函数 CSV 同步维护**：窗口、面板、附属表单、浮层及系统对话框新增、修改、移除，或收到窗口问题反馈时，在同一次改动中更新
   `docs/00-总览/数据表/预览窗口排查.csv`。每个窗口或呈现入口单独一行，记录源码定位、尺寸约束、关闭与状态保留、日期及问题处理；同一窗口沿用编号，移除后保留历史记录，不另建平行目录。源码结论与实际运行结果分开填写，尚未实测就标记待实测。
8. **屏幕录制授权身份固定**：本机部署只用 `build.sh` 声明的 FrsetDev 身份和指定 requirement；缺证书或身份不符就停止，不得退回临时签名。旧身份迁移后，macOS 不会把已有 TCC 记录自动改绑，需对最终安装版重新授权一次；身份固定后构建不得再要求重复授权。勿用 `tccutil reset` 清权限。
9. **整机编译负载有上限**：本机 16GB 内存环境固定 no-WMO、Swift 并发 2、`nice -n 10`；不叠加多个完整构建，不用环境变量恢复全模块优化或无限并发。
10. **默认只维护外置完整版工作树**：保留 `variant/without-transfer-cast` 分支及 Git 历史，日常收尾不创建、重建或同步 Lite 工作树。
    `tools/sync_variant.sh` 无参数只显示用法；仅用户明确需要 Lite 时运行 `--sync`，将完整版当前提交合入已经存在的 Lite 工作树。
    脚本不执行 `worktree add` 或 `worktree prune`；需要临时 Lite 工作树时显式使用保留分支创建。`--build` 另含构建部署，仍遵守用户对打断操作的授权。

## 项目级 Skill（可复用操作，`.agent/skills/`）

收尾时更新或新增与本次工作对应的 Skill，优先合并进现有内容；项目 Skill 总数最多 10 个，达到上限时合并，不再增加。

| Skill | 用途 | 触发词 |
|---|---|---|
| `frset-release` | 完整发布闭环（构建→提交→打包→重启）；**其中的重启/DMG/冷启动步骤仅在用户明确授权打断时执行** | 发布 / 更新 / 改完 / release |
| `frset-verify` | 截图 / 探针 / 深链验证方法；**任何会创建窗口、重启实例的操作默认禁止，需用户批准独占验证时段** | 验证 / 截图 / 看效果 / 探针 |
| `frset-package-dmg` | DMG 打包与安装测试 | 打包 / dmg / 安装测试 |
| `kitnest-perf-lens` | Kitnest 全链路性能/交互/渲染热点诊断（先读完整函数与调用链，热点先取证再改） | 性能 / 热点 / 掉帧 / 卡顿 / CPU |

性能相关任务的读取顺序：**先读 `.agent/skills/kitnest-perf-lens/SKILL.md`，再读 `.agent/skills/fast-anything/SKILL.md`，最后独立审查实际完整调用链；不得从 Skill 描述直接下优化结论。** `fast-anything` 原版只面向其支持语言（Python/Node/TS/Ruby/Java/Go/PHP/C/C++/C#）的**纯计算函数**，**不能用于 Swift**；Kitnest 主程序不安装、不运行其 CLI（`@el4cteo/fast-anything`），只借鉴其方法论；独立工具脚本有代表性安全负载时才可用。

## 操作清单（历史做过的全部操作类型）

- **代码修复/功能**：按模块改 Sources → build.sh → 验证 → 提交
- **UI 观感**：间距/圆角/卡片/宽度——改后截图对比（screencapture -l<窗id>，
  玻璃窗发黑就全屏裁剪）
- **行为验证**：深链 `kitnest://…` + defaults 探针（probe.preview /
  probe.openTool，用完删）+ 日志（`~/Library/Application Support/FrsetNext/logs/`）
- **网盘测试**：`kitnest://cloudlink?url=<URL>&action=download` 直驱解析下载，
  测完删下载文件
- **设置项生效**：改 Preferences 键后看消费点（采样器/过滤/联动），补「生效反馈」
- **统计埋点**：`StatisticsManager.shared.record(.事件)`（AnalyticsEvent 枚举在
  Storage/Database.swift）
- **打包分发**：package_dmg.sh（含安装说明.txt 与签名校验）

## 关键约定

- 数值改动写进 commit（如 6pt→10pt、≥20→≥101）
- 两套分类枚举勿混用（传感器：扫描层 0温1扇2压3流4功5能 ≠ 名表 0温1压2流3功4能5扇）
- 主题色：涨=红 跌=绿（中式）；强调色 Theme.accent
- 排障用注释写「为什么」（vNN + 日期 + 用户原话），方便回溯
- 版本显示：About 页 displayVersion = 1.0.0；别再改回 1.3.12
- 深链一律写 `kitnest://`（`frsetnext://` 仍在 Info.plist 注册，仅作旧链接兼容；历史归档里的原文不改写）
- 安全基线（v200）：MCP 需 token 且拒绝浏览器 Origin；MCP / WebDAV 只绑 127.0.0.1；
  `LanTransferServer` 刻意对 LAN 开放（手机扫码），**不要**给它加回环绑定；LAN token 为 8 位
- 在线更新（v201）：显示版本 1.0.0 固定，**更新比较只用 `CFBundleVersion` build 号**，每次发版 +1；
  发版一律走 `tools/publish_update.sh`，不要手改 124 上的 `latest.json`；
  App 自签无 APNs，「推送」= 轮询 + 本地通知，别去接推送证书
- 124 上 `/kitnest/` 端点挂在 CalorieAI 官网的 Nginx conf 里：改前先备份，
  `sudo nginx -t` 通过后用 **reload 而非 restart**，并回归验证官网与旧 `/android/stable/latest.json`
