#!/bin/bash
# 按明确需要，把当前完整版提交同步到已有的 Lite 工作树。
#
# 用法：
#   bash tools/sync_variant.sh              # 只显示用法
#   bash tools/sync_variant.sh --sync       # 只合并到已有 Lite 工作树
#   bash tools/sync_variant.sh --build      # 合并后顺手构建并部署变体
#
# 默认只维护 /Volumes/Lexar/Project/kitnest-performance 完整版。
# 保留变体分支；不自动创建、重建、prune 或同步 Lite 工作树。
# 合并冲突沿 Git 原有状态保留，不自动解决。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VARIANT_DIR="${KITNEST_VARIANT_DIR:-/Volumes/Lexar/Project/frset-rebuild-lite}"
BRANCH="${KITNEST_VARIANT_BRANCH:-variant/without-transfer-cast}"
case "${1:-}" in
  --sync|--build) ;;
  ""|--help|-h)
    echo "默认只维护外置完整版；Lite 分支保留为 ${BRANCH}。"
    echo "需要时使用 --sync 同步已有 Lite 工作树；--build 另含构建部署。"
    exit 0
    ;;
  *) echo "用法：bash tools/sync_variant.sh [--sync|--build]"; exit 2 ;;
esac

echo "== 完整版 =="
git -C "$ROOT" branch --show-current | xargs echo "  当前分支:"
git -C "$ROOT" log --oneline -1 | xargs echo "  最新提交:"

# 外置盘权限：macOS 会对「可移除宗卷」单独要授权，没授权时这里直接说清楚。
#
# v283 补 timeout：盘被拔掉但 /Volumes 里留着「僵尸挂载点」时，`ls` 会一直卡在
# 内核里（本机 2026-11-22 实测：/Volumes 整目录 stat 卡死，连 `ls /Volumes` 都超时）。
# 没有超时的话这个脚本会把终端一起吊住，看起来像脚本挂了。
VOLUME_ROOT="$(dirname "$(dirname "$VARIANT_DIR")")"
if ! timeout 5 ls "$VOLUME_ROOT" >/dev/null 2>&1; then
  echo "✗ 外置盘不可读：$VOLUME_ROOT"
  echo "  可能原因：① 盘没插/没上电；② 系统没给「可移除宗卷」权限；③ 拔盘留下的僵尸挂载点。"
  echo "  自查：timeout 5 ls /Volumes；timeout 5 mount | grep -i lexar；diskutil list"
  echo "  若 mount 里没有该盘、diskutil 也看不到它，说明盘已经不在系统里，先接好线再说。"
  echo "  到「系统设置 → 隐私与安全性 → 文件与文件夹」给终端/WorkBuddy 打开「可移除宗卷」，或手动拷贝工作树。"
  exit 1
fi

if [ ! -d "$VARIANT_DIR/.git" ] && [ ! -f "$VARIANT_DIR/.git" ]; then
  echo "Lite 工作树不存在：$VARIANT_DIR"
  echo "需要时从保留分支 $BRANCH 显式创建；本脚本不创建或重建工作树。"
  exit 1
fi

echo "== 变体 =="
git -C "$VARIANT_DIR" branch --show-current | xargs echo "  当前分支:"
git -C "$VARIANT_DIR" status --short | head -5

SOURCE="$(git -C "$ROOT" rev-parse HEAD)"
echo "== 合并完整版提交 $SOURCE =="
if git -c gc.auto=0 -c maintenance.auto=false -C "$VARIANT_DIR" merge --no-edit "$SOURCE"; then
  echo "✓ 合并完成：$(git -C "$VARIANT_DIR" log --oneline -1)"
else
  echo "✗ 有冲突，未自动解决："
  git -C "$VARIANT_DIR" diff --name-only --diff-filter=U | sed 's/^/    /'
  echo "  处理完再执行： git -C \"$VARIANT_DIR\" add -A && git -C \"$VARIANT_DIR\" commit"
  exit 2
fi

if [ "${1:-}" = "--build" ]; then
  echo "== 构建变体 =="
  VARIANT_APP_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$VARIANT_DIR/apps/FrsetNext/Info.plist")"
  ( cd "$VARIANT_DIR/apps/FrsetNext" && KITNEST_APP_NAME="$VARIANT_APP_NAME" ./build.sh )
fi

echo "✓ 已同步本次完整版提交。"
