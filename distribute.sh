#!/usr/bin/env bash
set -euo pipefail


SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENGINE_DIR="$SCRIPT_DIR/engine"

sh build_engine.sh

if [[ ! -d "$ENGINE_DIR" ]]; then
    echo "❌ 错误：找不到 engine 目录（$ENGINE_DIR）"
    exit 1
fi
if [[ ! -f "$ENGINE_DIR/Cargo.toml" ]]; then
    echo "❌ 错误：engine 目录下没有 Cargo.toml"
    exit 1
fi

if [[ "$OSTYPE" == "msys" ]] || [[ "$OSTYPE" == "win32" ]] || [[ "$OSTYPE" == "cygwin" ]]; then
    DIS_DIR="$SCRIPT_DIR/windows/"
    EXE_EXT=".exe"
else
    DIS_DIR="$SCRIPT_DIR/linux/"
    EXE_EXT=""
fi

success=0

src="$SCRIPT_DIR/tmj$EXE_EXT"
gui_src="$SCRIPT_DIR/tmj_gui$EXE_EXT"
dst="$DIS_DIR/tmj$EXE_EXT"
gui_dst="$DIS_DIR/tmj_gui$EXE_EXT"

if [[ -f "$src" ]]; then
    cp "$src" "$dst"
    echo "✅ terminal"
    success=$((success + 1))
else
    echo "❌ 未找到编译产物: $src"
fi

if [[ -f "$gui_src" ]]; then
    cp "$gui_src" "$gui_dst"
    echo "✅ gui"

    success=$((success + 1))
else
    echo "❌ 未找到编译产物: $gui_src"
fi

if [[ $success -eq 0 ]]; then
    echo "分发失败"
    exit 1
fi

# 同步 Steam 运行时库到分发目录
for lib in libsteam_api.so steam_api64.dll; do
    if [[ -f "$SCRIPT_DIR/$lib" ]]; then
        cp "$SCRIPT_DIR/$lib" "$DIS_DIR/"
        echo "✅ $lib"
    fi
done

echo "🎉 完成！产物已输出至: $DIS_DIR"
