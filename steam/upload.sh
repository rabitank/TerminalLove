#!/usr/bin/env bash
# 准备内容并上传到 Steam。
# 用法：steam/upload.sh [版本号] [额外的 steamship upload 参数...]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-$(date +%Y.%m.%d.%H%M)}"
shift || true

bash steam/stage.sh

echo "==> 校验构建脚本"
steamship check steam/app_build.vdf

echo "==> 上传（version: $VERSION）"
# --default：App 未发布前，把 build 同时设为默认分支 live。
# 需要 STEAMSHIP_WEB_API_KEY，否则只上传、不设置 default。
steamship upload steam/app_build.vdf --version "$VERSION" --default "$@"
