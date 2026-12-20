#!/usr/bin/env bash
# 终端版启动脚本。
# Steam 直接启动时没有 TTY，TUI 会报 "No such device or address"。
#
# 方案：
# 1. 已在终端里 -> 直接运行 tmj
# 2. Steam Linux Runtime 里 -> 通过 steam-runtime-launch-client --host 让宿主机
#    打开玩家系统自己的终端，然后在终端里用 sniper 的 `run --tty -- tmj`
#    回到 Steam Runtime 运行（既保留 TTY，又使用游戏运行库环境）
# 3. 以上不可用时 -> 在当前环境里找可用的终端模拟器直接运行
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXE="$SCRIPT_DIR/tmj"

if [[ ! -x "$EXE" ]]; then
    echo "[错误] 找不到可执行文件: $EXE" >&2
    exit 1
fi

# 让 tmj 能通过 $ORIGIN / LD_LIBRARY_PATH 找到同目录的 libsteam_api.so
export LD_LIBRARY_PATH="$SCRIPT_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# 已经在终端里（比如手动 ./run.sh）就直接跑
if [[ -t 0 && -t 1 ]]; then
    cd "$SCRIPT_DIR"
    exec "$EXE"
fi

cd "$SCRIPT_DIR"

# ---------------------------------------------------------------------------
# 终端候选
# ---------------------------------------------------------------------------

# 按桌面环境优先选择系统默认风格的终端
candidates=()
desktop="${XDG_CURRENT_DESKTOP:-}:${DESKTOP_SESSION:-}"
case "${desktop,,}" in
    *gnome*|*unity*)          candidates+=(ptyxis kgx gnome-terminal) ;;
    *kde*)                    candidates+=(konsole) ;;
    *xfce*)                   candidates+=(xfce4-terminal) ;;
    *mate*)                   candidates+=(mate-terminal) ;;
    *lxqt*)                   candidates+=(qterminal) ;;
    *cinnamon*)               candidates+=(gnome-terminal xfce4-terminal) ;;
    *sway*|*hyprland*|*i3*|*niri*|*wayfire*)
                              candidates+=(foot alacritty kitty wezterm) ;;
esac

if [[ -n "${TERMINAL:-}" ]]; then
    read -r -a _term <<<"$TERMINAL"
    candidates+=("${_term[0]}")
fi

candidates+=(
    xdg-terminal-exec
    x-terminal-emulator
    sensible-terminal
    alacritty kitty foot wezterm xterm
    konsole qterminal lxterminal
    xfce4-terminal mate-terminal
    gnome-terminal kgx ptyxis
    terminator urxvt rxvt st deepin-terminal
)

# 单个命令字符串（给只接受一个字符串命令的终端用）
make_cmd_string() {
    local out="" w q
    for w in "$@"; do
        q=${w//\'/\'\\\'\'}
        out+="'${q}' "
    done
    printf '%s' "${out% }"
}

# 根据终端类型生成“运行命令”的参数，结果放在 TERM_ARGS
TERM_ARGS=()
build_term_args() {
    local kind="$1"
    shift
    local cmd=("$@")
    local cmd_str
    cmd_str="$(make_cmd_string "${cmd[@]}")"

    case "$kind" in
        alacritty)
            TERM_ARGS=(-e "${cmd[@]}") ;;
        kitty|foot)
            TERM_ARGS=("${cmd[@]}") ;;
        wezterm)
            TERM_ARGS=(start -- "${cmd[@]}") ;;
        xterm|urxvt|rxvt|st|konsole|qterminal|deepin-terminal)
            TERM_ARGS=(-e "${cmd[@]}") ;;
        lxterminal|tilix)
            TERM_ARGS=(-e "$cmd_str") ;;
        gnome-terminal|kgx|ptyxis)
            TERM_ARGS=(-- "${cmd[@]}") ;;
        xfce4-terminal|mate-terminal|terminator)
            TERM_ARGS=(-x "${cmd[@]}") ;;
        xdg-terminal-exec)
            TERM_ARGS=(-- "${cmd[@]}") ;;
        *)
            TERM_ARGS=(-e "${cmd[@]}") ;;
    esac
}

# ---------------------------------------------------------------------------
# 方式 A：通过宿主机打开系统终端，再回到 Steam Runtime 里跑 tmj
# ---------------------------------------------------------------------------

try_host_terminal() {
    local client="" sniper_run=""
    local c dir

    for c in /usr/bin/steam-runtime-launch-client /usr/local/bin/steam-runtime-launch-client; do
        if [[ -x "$c" ]]; then client="$c"; break; fi
    done
    [[ -n "$client" ]] || return 1
    [[ -n "${SteamAppId:-}" ]] || return 1

    local steam_root="${STEAM_COMPAT_CLIENT_INSTALL_PATH:-$HOME/.local/share/Steam}"
    for c in \
        "$steam_root/steamapps/common/SteamLinuxRuntime_sniper/run" \
        "$HOME/.local/share/Steam/steamapps/common/SteamLinuxRuntime_sniper/run" \
        "$HOME/.steam/steam/steamapps/common/SteamLinuxRuntime_sniper/run"; do
        if [[ -x "$c" ]]; then sniper_run="$c"; break; fi
    done
    [[ -n "$sniper_run" ]] || return 1

    # 宿主机服务是否可用
    if ! "$client" --host -- /bin/true >/dev/null 2>&1; then
        return 1
    fi

    # 宿主机终端可能所在目录（容器内宿主机根挂在 /run/host）
    local host_dirs=(
        /run/host/usr/bin
        /run/host/usr/local/bin
        /run/host/bin
        /run/host/snap/bin
        /run/host/run/current-system/sw/bin
        /run/host/var/lib/flatpak/exports/bin
        "$HOME/.local/share/flatpak/exports/bin"
    )

    # 把容器内看到的命令解析成宿主机上可执行的路径
    resolve_host_term() {
        local name="$1" dir
        [[ -z "$name" ]] && return 1

        if [[ "$name" == /* ]]; then
            if [[ "$name" == /run/host/* ]]; then
                local host_path="${name#/run/host}"
                [[ -x "$name" ]] && { printf '%s\n' "$host_path"; return 0; }
            elif [[ -x "$name" && "$name" != /usr/* && "$name" != /bin/* ]]; then
                printf '%s\n' "$name"; return 0
            elif [[ -x "/run/host$name" ]]; then
                printf '%s\n' "$name"; return 0
            fi
            return 1
        fi

        for dir in "${host_dirs[@]}"; do
            if [[ -x "$dir/$name" ]]; then
                if [[ "$dir" == /run/host/* ]]; then
                    printf '%s\n' "${dir#/run/host}/$name"
                else
                    printf '%s\n' "$dir/$name"
                fi
                return 0
            fi
        done
        return 1
    }

    # 标记文件让 run.sh 等到终端里的 tmj 真正结束
    # （gnome-terminal 这类会先 fork 客户端然后立刻返回）
    mkdir -p "$HOME/.cache" 2>/dev/null || true
    export TMJ_RUN_STARTED="$HOME/.cache/tmj-terminal-started-$$"
    export TMJ_RUN_DONE="$HOME/.cache/tmj-terminal-done-$$"
    rm -f "$TMJ_RUN_STARTED" "$TMJ_RUN_DONE"

    local host_cmd=(
        /bin/sh -c
        ': > "$TMJ_RUN_STARTED"; cd "$1" || exit 1; shift; "$@"; rc=$?; : > "$TMJ_RUN_DONE"; exit $rc'
        sh "$SCRIPT_DIR" "$sniper_run" --tty -- "$EXE"
    )

    local name host_term kind rc i
    local -a seen=()

    for name in "${candidates[@]}"; do
        [[ -z "$name" ]] && continue

        # 去重
        local dup=0 s
        for s in "${seen[@]:-}"; do
            if [[ "$s" == "$name" ]]; then dup=1; break; fi
        done
        if (( dup )); then continue; fi
        seen+=("$name")

        host_term="$(resolve_host_term "$name" || true)"
        [[ -n "$host_term" ]] || continue
        kind="$(basename "$host_term")"

        build_term_args "$kind" "${host_cmd[@]}"

        set +e
        "$client" --host \
            --pass-env-matching='Steam*' \
            --pass-env-matching='TMJ_*' \
            --directory="$SCRIPT_DIR" \
            -- "$host_term" "${TERM_ARGS[@]}"
        rc=$?
        set -e

        if [[ ! -e "$TMJ_RUN_STARTED" ]]; then
            # 终端进程没起来（命令不存在/库缺失/参数不被支持），试下一个
            if [[ $rc -ne 0 ]]; then
                continue
            fi
            # 有些终端会 fork 后立刻返回 0，稍等一下看命令有没有启动
            for i in $(seq 1 20); do
                [[ -e "$TMJ_RUN_STARTED" ]] && break
                sleep 0.1
            done
            if [[ ! -e "$TMJ_RUN_STARTED" ]]; then
                continue
            fi
        fi

        # 等终端里的 tmj 退出（处理 fork 型终端提前返回的情况）
        while [[ ! -e "$TMJ_RUN_DONE" ]]; do
            sleep 0.2
        done

        rm -f "$TMJ_RUN_STARTED" "$TMJ_RUN_DONE"
        exit "$rc"
    done

    rm -f "$TMJ_RUN_STARTED" "$TMJ_RUN_DONE"
    return 1
}

if try_host_terminal; then
    exit 0
fi

# ---------------------------------------------------------------------------
# 方式 B：在当前环境里直接找终端模拟器运行 tmj（兜底）
# ---------------------------------------------------------------------------

find_local_terminal() {
    local name="$1" dir
    for dir in \
        /run/host/usr/bin /run/host/usr/local/bin /run/host/bin \
        /run/host/snap/bin /run/host/run/current-system/sw/bin \
        /usr/bin /usr/local/bin /bin \
        "$HOME/.local/share/flatpak/exports/bin"; do
        if [[ -x "$dir/$name" ]]; then
            printf '%s\n' "$dir/$name"
            return 0
        fi
    done
    return 1
}

local_candidates=(
    alacritty foot wezterm kitty xterm urxvt rxvt st
    konsole qterminal lxterminal
    xfce4-terminal mate-terminal gnome-terminal kgx ptyxis
    xdg-terminal-exec x-terminal-emulator sensible-terminal
    terminator tilix deepin-terminal
)

for name in "${local_candidates[@]}"; do
    term="$(find_local_terminal "$name" || true)"
    [[ -n "$term" ]] || continue
    kind="$(basename "$term")"
    build_term_args "$kind" "$EXE"

    # 去掉 LD_PRELOAD，避免把 Steam Overlay 注入终端
    set +e
    env -u LD_PRELOAD TERM=xterm-256color "$term" "${TERM_ARGS[@]}"
    rc=$?
    set -e
    if [[ $rc -eq 126 || $rc -eq 127 ]]; then
        continue
    fi
    exit "$rc"
done

echo "[错误] 找不到可用的终端模拟器。请安装 alacritty/foot/xterm 等，或设置 TERMINAL 环境变量。" >&2
exit 1
