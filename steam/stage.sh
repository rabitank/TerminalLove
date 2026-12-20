#!/usr/bin/env bash
# 从 CI 产物准备 steam/ 上传内容。
# 必须用 CI (ubuntu-24.04, glibc 2.39) 的 Linux 二进制：
# 本机 Fedora 构建依赖 glibc 2.44，在 Steam Linux Runtime (sniper, glibc 2.41) 里跑不起来。
#
# 用法：
#   bash steam/stage.sh                 # 使用 steam_work 最新成功的 Release run
#   STEAM_RUN_ID=123456 bash steam/stage.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STEAM="$ROOT/steam"
RESOURCE="$ROOT/resource"
REPO="rabitank/TermAVG"
BRANCH="${STEAM_BRANCH:-steam_work}"

RUN_ID="${STEAM_RUN_ID:-}"
if [[ -z "$RUN_ID" ]]; then
    RUN_ID="$(gh run list --repo "$REPO" --workflow Release --branch "$BRANCH" --limit 20 \
        --json databaseId,conclusion \
        --jq '[.[] | select(.conclusion == "success")][0].databaseId')"
fi
if [[ -z "$RUN_ID" || "$RUN_ID" == "null" ]]; then
    echo "❌ 找不到成功的 Release CI run (branch: $BRANCH)" >&2
    exit 1
fi
echo "==> 使用 CI run $RUN_ID"

DL="$(mktemp -d)"
trap 'rm -rf "$DL"' EXIT
gh run download "$RUN_ID" --repo "$REPO" -n linux-zip -D "$DL/linux"
gh run download "$RUN_ID" --repo "$REPO" -n windows   -D "$DL/windows"

VERSION="$(basename "$(ls "$DL"/linux/tmj-x86_64-unknown-linux-gnu-v*.zip)" | sed -E 's/.*-v([0-9].*)\.zip/\1/')"
echo "==> CI 版本: $VERSION"

echo "==> 准备 Linux 产物（depot 5845403）"
rm -rf "$STEAM/linux"
mkdir -p "$STEAM/linux"
unzip -qo "$DL"/linux/tmj-x86_64-unknown-linux-gnu-v*.zip -d "$DL/lx-tmj"
unzip -qo "$DL"/linux/tmj-wgpu-x86_64-unknown-linux-gnu-v*.zip -d "$DL/lx-gui"
cp "$DL/lx-tmj/tmj_terminal"     "$STEAM/linux/tmj"
cp "$DL/lx-gui/tmj_wgpu"         "$STEAM/linux/tmj_gui"
cp "$DL/lx-tmj/libsteam_api.so"  "$STEAM/linux/libsteam_api.so"
cp "$ROOT/linux/run.sh"          "$STEAM/linux/run.sh"
chmod +x "$STEAM/linux/tmj" "$STEAM/linux/tmj_gui" "$STEAM/linux/run.sh"

# 清理旧版本放在 steam/ 根目录的 Linux 文件
rm -f "$STEAM/tmj" "$STEAM/tmj_gui" "$STEAM/libsteam_api.so" "$STEAM/run.sh"

echo "==> 准备 Windows 产物（depot 5845402）"
rm -rf "$STEAM/windows"
mkdir -p "$STEAM/windows"
unzip -qo "$DL"/windows/tmj-x86_64-pc-windows-msvc-v*.zip -d "$DL/win-tmj"
unzip -qo "$DL"/windows/tmj-wgpu-x86_64-pc-windows-msvc-v*.zip -d "$DL/win-gui"
cp "$DL/win-tmj/tmj_terminal.exe" "$STEAM/windows/tmj.exe"
cp "$DL/win-gui/tmj_wgpu.exe"     "$STEAM/windows/tmj_gui.exe"
cp "$DL/win-tmj/steam_api64.dll"  "$STEAM/windows/steam_api64.dll"
cp "$STEAM/run.bat"               "$STEAM/windows/run.bat"

echo "==> 准备共享配置和资源（depot 5845401）"
cp "$ROOT/setting.toml" "$ROOT/layout.toml" "$ROOT/game_setting.toml" "$STEAM/"
# steam/README.md 是专门给 Steam 版写的说明，不再用仓库根目录的 README 覆盖。
cp "$ROOT/engine/LICENSE" "$STEAM/LICENSE"

rm -rf "$STEAM/resource"
cp -a --reflink=auto "$RESOURCE" "$STEAM/resource"
find "$STEAM/resource" -type f \( -name '*.kra' -o -name '*.kra~' -o -name '*.aseprite' \) -delete
rm -rf "$STEAM/resource/fc_old" "$STEAM/resource/bxy_old" "$STEAM/resource/fc_1"
rm -f "$STEAM/resource/需求说明.pdf" \
      "$STEAM/resource/需求说明.zip" \
      "$STEAM/resource/悬浮图片资源需求.md"

echo "==> 完成：$STEAM"
du -sh "$STEAM"
