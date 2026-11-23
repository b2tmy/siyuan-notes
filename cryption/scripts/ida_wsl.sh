#!/usr/bin/env bash
# IDA 远程调试 stub 管理脚本（配套 11 号笔记）
# 用法:
#   ida_wsl.sh start [-v] [-t]   前台启动 linux_server（Ctrl+Z 已禁用）
#   ida_wsl.sh kill              强杀所有 stub 并释放 23946
#   ida_wsl.sh status            看进程、端口、fd 指向
#
# 安装:
#   sudo cp ida_wsl.sh /usr/local/bin/ida-srv   # 或做 symlink

set -uo pipefail

STUB="${IDA_STUB:-/home/lenovo/ida/linux_server}"
PORT="${IDA_PORT:-23946}"

port_busy() { ss -lntp 2>/dev/null | grep -q ":$PORT"; }

cmd_kill() {
    pkill -9 -x linux_server 2>/dev/null
    pkill -9 -x linux_server32 2>/dev/null
    # 兜底：谁占端口杀谁（含 Ctrl+Z 挂起的 T 状态进程）
    for pid in $(ss -lntpH "sport = :$PORT" 2>/dev/null | grep -oP 'pid=\K[0-9]+' | sort -u); do
        kill -9 "$pid" 2>/dev/null
    done
    sleep 0.3
    if port_busy; then
        echo "端口 $PORT 仍被占用:" >&2
        ss -lntp 2>/dev/null | grep ":$PORT" >&2
        return 1
    fi
    echo "端口 $PORT 已释放，所有 stub 已清理"
}

cmd_status() {
    local pid
    pid=$(pgrep -x linux_server | head -1)
    if [ -z "$pid" ]; then
        echo "stub: 未运行"
    else
        echo "stub: pid=$pid  state=$(ps -o stat= -p "$pid")"
        echo "  cmdline: $(tr '\0' ' ' < "/proc/$pid/cmdline")"
        echo "  fd0 -> $(readlink "/proc/$pid/fd/0")   # /dev/pts/N 才对"
        echo "  fd1 -> $(readlink "/proc/$pid/fd/1")"
    fi
    if port_busy; then
        echo "端口 $PORT: 被占用"
        ss -lntp 2>/dev/null | grep ":$PORT"
    else
        echo "端口 $PORT: 空闲"
    fi
}

cmd_start() {
    if [ ! -x "$STUB" ]; then
        echo "找不到可执行 stub: $STUB" >&2
        return 1
    fi
    if port_busy; then
        echo "端口 $PORT 已被占用，先执行: $0 kill" >&2
        ss -lntp 2>/dev/null | grep ":$PORT" >&2
        return 1
    fi
    # 忽略 Ctrl+Z：只允许 Ctrl+C 退出，避免挂起后继续占端口
    trap '' TSTP
    echo "[*] stub 启动（Ctrl+C 退出，Ctrl+Z 已禁用）"
    exec "$STUB" -p"$PORT" -K "$@"
}

case "${1:-status}" in
    start)  shift; cmd_start "$@" ;;
    kill)   cmd_kill ;;
    status) cmd_status ;;
    *)      sed -n '2,12p' "$0"; exit 1 ;;
esac
