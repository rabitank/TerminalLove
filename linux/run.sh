#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXE="$SCRIPT_DIR/tmj"
if [ ! -x "$EXE" ]; then
    echo "[错误] 找不到可执行文件: $EXE"
    exit 1
fi
cd "$SCRIPT_DIR"
# 兼容没有 $ORIGIN rpath 的旧二进制：优先从脚本所在目录加载 libsteam_api.so
LD_LIBRARY_PATH="$SCRIPT_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" exec "$EXE"
