---
name: frset-release
description: Kitnest 外置完整版的本地收尾与明确要求的发布操作。默认在 /Volumes/Lexar/Project/kitnest-performance 工作，只做本次需要的无 UI 编译、源码与现有日志阅读和本地提交；不自动创建、重建或同步 Lite 工作树。部署、重启、窗口验证、DMG 与远端操作按用户当前明确要求执行，版本固定 1.0.0。
agent_created: true
---

# Kitnest 发布闭环

Kitnest（原名 FrsetNext，macOS 菜单栏工具）默认使用 `/Volumes/Lexar/Project/kitnest-performance` 完整版。
日常收尾按本次范围完成必要的无 UI 验证与资料同步，再保存本地提交；下面的部署、冷启动、DMG、重启和远端操作只用于用户明确要求的发布任务。

> **零打扰优先（2026-11-24 修订）**：用户正在使用电脑时，第 1 步部署、第 2 步冷启动闸门、
> 第 5 步 DMG、第 6 步重启、任何会开窗口的验证**都不自动执行**——它们会杀运行实例、覆盖
> `/Applications`、抢前台。默认收尾=无 UI 编译/静态检查/读现有日志 + git 提交，并如实报告
> 「已准备好构建、未部署/未重启」。用户明确授权独占时段后才按下面步骤执行。

## 授权与整机负载

- `build.sh` 固定使用源码中指定的 FrsetDev 签名身份与 requirement；证书缺失或签名身份不符时停止构建，禁止临时签名回退。主程序、helper 与随包动态库共用该证书。
- 更新包解压后由 `AppUpdateChecker.installUpdate` 核验同一 FrsetDev 证书与应用标识，成功才准备替换。`codesign` 内联表达式参数写为 `--test-requirement==<表达式>`；第一个等号分隔命令选项，第二个表示表达式内容。本机既有 Kitnest 通过，系统计算器因身份不同返回 3。
- v30/v32 历史结论：从旧签名身份迁移后，TCC 不会自动改写旧授权记录，最终安装版需重新授权一次；此后保持同一身份，不能每次部署都要求用户授权。不要运行 `tccutil reset`。
- 构建固定no-WMO、默认Swift并发2、`nice -n 10`；task-resources低负载档可用`KITNEST_SWIFT_JOBS=1`降为单工位1。本机16GB内存下只运行一个完整构建，禁止恢复WMO或提高默认2。
- 外置源码构建用`KITNEST_BUILD_ROOT`把中间产物放在普通APFS目录。默认部署`/Applications/Kitnest.app`；已获授权的不部署准备使用`KITNEST_NO_DEPLOY=1`，固定签名通过后保留`Kitnest-build-only-<stage-id>.app`并在部署前退出，不触碰安装App。本地构建不创建备份。
- Git 仓库位置、工作树与分支政策及提交流程统一见 `docs/00-总览/开发工作流.md`。
- `build.sh`默认从暂存包部署；不部署模式先移出已签App，再由原trap清理本次stage与OCR目标文件，日志沿`/tmp/frsetnext_build.log`保留。复制沿单个串行rsync的`-aE --no-whole-file -B 1048576 --bwlimit=8192`，差分块上限1MiB、传输上限8MiB/s；打包仍读取唯一正式安装。
- 外置ExFAT复制完成后，原入口在任何签名前统一清理本次暂存App中的AppleDouble文件与扩展属性，避免Finder元数据导致签名失败；不清理源文件或安装App属性。
- ONNX普通文件沿原rsync复制到已创建的`Contents/Frameworks/`目录，保留目录尾斜杠；原文件名目标曾被openrsync建立为同名目录，导致库嵌套后App签名失败。库的签名和运行消费路径仍为`Contents/Frameworks/libonnxruntime.dylib`。
- 部署后查看 `ScreenshotManager` 启动日志中的屏幕录制权限状态；“已获得”且抓帧成功时保持授权状态，不再要求用户重复授权。

## 执行步骤

1. **构建部署**（按本机负载约 3–9 分钟，串行运行）：
   ```bash
   /Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/build.sh 2>&1 | grep -E "error:|✗|已部署" | head -6
   ```
   验收：输出含「已部署(原子)」且签名 requirement 与 `build.sh` 固定值一致。失败则看 /tmp/frsetnext_build.log 的首个 error。构建期间不要并行编辑源文件（build/ 清理可能打断）。

   用户仅授权准备完整App时，先按task-resources固定参数，再执行原入口的不部署模式：
   ```bash
   KITNEST_NO_DEPLOY=1 KITNEST_SWIFT_JOBS=1 KITNEST_BUILD_ROOT=/private/tmp/kitnest-build \
     /Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/build.sh
   ```
   输出`已构建（未部署）`并保留App后，系统/UI阶段仍等待原授权；不据此执行后续部署、冷启动或DMG。

2. **冷启动闸门（仅用户明确授权可打断时执行；默认跳过并如实标注「未跑」）**：
   ```bash
   bash /Volumes/Lexar/Project/kitnest-performance/tools/launch_smoke.sh 25
   ```
   它先 `pkill -9 -x Kitnest` 再冷启动，只认**本次新增**的日志行。验收：输出
   「✓ 冷启动通过」且能看到 `获得实例锁` + `启动完成`。

   **为什么必须有这一步**（2026-11-22 P0 复盘）：那天改动全是 UI/性能，收尾只验证了
   「改动生效」，没人从零启动过一次。结果单实例检查把卡死/僵尸的旧实例当成「健康实例」，
   新进程无条件自杀；启动路径上还有两次同步 TCC 查询，tccd 一卡就挂在 `appTools begin`。
   用户侧看到的是「点了 App 打不开」，而且重装都没用。

   失败时不要重试了事，按输出提示抓栈：
   ```bash
   sample $(pgrep -x Kitnest | head -1) 3 -f /tmp/hang.txt
   ```
   并读 `docs/00-总览/开发工作流.md` 第六节「启动不了 / 点了没反应 / 卡死」。
   该文档里还有两条硬纪律：**启动路径禁止同步 TCC/XPC**、**单实例只能用 flock 判定**。

3. **验证**：按 `frset-verify` skill 的方法截图/探针确认改动生效。
   没有辅助功能权限、点不到菜单栏图标时，用 `defaults write com.sxyq.frsetnext probe.openPanel -bool YES`
   让 App 启动 4s 后自动开面板（验完 `defaults delete`）。
   该验证会打开窗口并需重启实例，**同样只在用户授权的独占验证时段执行**。

4. **Git 提交与推送**：统一按 `docs/00-总览/开发工作流.md` 第一节执行。

5. **重打 DMG**（版本固定 1.0.0，用户分发用）：
   ```bash
   /Volumes/Lexar/Project/kitnest-performance/apps/FrsetNext/package_dmg.sh
   ```
   验收：输出「✓ DMG 已打包」且签名校验通过。

6. **重启 App**（仅用户明确要求重启并已允许打断时执行；默认不执行，改动在用户下次自行重启后生效）：
   ```bash
   pkill -f "Kitnest.app/Contents/MacOS/Kitnest" 2>/dev/null; sleep 2
   open -a /Applications/Kitnest.app; sleep 5
   open "kitnest://panel?page=home"
   ```

7. **收尾报备**：简述 改动文件 / 对应需求 / DMG 路径，并附验证截图。

## 发版给用户（在线更新通道，v201）

上面的闭环只影响本机。要让**已装 Kitnest 的用户**收到更新通知，走 `tools/publish_update.sh`（它会自动 +1 内部 build 号、重新构建打包、上传 124）：

```bash
cd /Volumes/Lexar/Project/kitnest-performance
bash tools/publish_update.sh $'[新增] 一句话\n[改进] 一句话\n[修复] 一句话'
```

- 说明按 `[新增] / [改进] / [修复]` 前缀分组，服务端自动生成 WhatsNew 分组清单；
- **必须让 publish_update.sh 自己跑 build.sh**（不要带 `--skip-build` 后手动构建，build 号会对不上）；`--skip-build` 仅限 build 号不变时；
- 脚本收尾自动 curl 验证 124 上的 feed 与 zip（HTTP 200 / 206）；另应完整下载一次核对 sha256 与清单一致；
- 版本口径：显示版本固定 1.0.0，**比较与记账全用 `CFBundleVersion` build 号**；旧 4 位 LAN 二维码在 v200 后失效属预期。

「立即更新」整包替换链路的现有探针只接受 HTTPS 安装包地址及对应的 64 位十六进制 SHA-256；解压后的应用还须通过固定 FrsetDev 身份核验。空摘要或 `file://` 地址会进入原失败提示，不能用来验证成功安装：

```bash
defaults write com.sxyq.frsetnext probe.updateInstall -bool YES
defaults write com.sxyq.frsetnext probe.updateZip "<实际 HTTPS 安装包地址>"
defaults write com.sxyq.frsetnext probe.updateSha "<该安装包的 SHA-256>"
# 重启 App 后 3s 自动走整包更新；三键读取后自删，不会循环
```

更新源同样必须使用 HTTPS；查询日志只记录源主机，不记录路径和查询参数。验证更新提示时使用实际清单及现有手动查询入口，保留用户的更新源和忽略记录。

## 参考

- 完整规范与排障：仓库 `docs/00-总览/开发工作流.md`、`AGENTS.md`
- 提交纪律：数值改动写进 message（如 6pt→10pt）；type 用 fix/feat/chore/docs
