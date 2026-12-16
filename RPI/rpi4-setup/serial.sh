#!/usr/bin/env bash
# Serial console helpers for the Pi's UART (FT232 adapter on /dev/ttyUSB0 by default).
#
#   serial.sh term                 interactive terminal (picocom; exit with Ctrl-A Ctrl-X)
#   serial.sh log [seconds] [file] capture the console to a file (default 120 s, ./boot.log)
#   serial.sh send "text"          write one line to the console (e.g. a U-Boot or shell command)
#   serial.sh uboot [args]         interrupt U-Boot (see uboot-interrupt.py --help), then open the terminal
#                                  e.g. serial.sh uboot --cmd 'printenv; bdinfo'  (non-interactive)
#   serial.sh who                  show which process holds the port
# env: PORT (/dev/ttyUSB0), BAUD (115200)
set -euo pipefail
PORT=${PORT:-/dev/ttyUSB0}
BAUD=${BAUD:-115200}
HERE=$(dirname "$(readlink -f "$0")")

cmd=${1:-term}; shift || true
case $cmd in
  term) exec picocom -b "$BAUD" "$PORT" ;;
  log)
    secs=${1:-120}; out=${2:-boot.log}
    stty -F "$PORT" "$BAUD" raw -echo -crtscts
    timeout "$secs" cat "$PORT" > "$out" || true
    echo "saved $(wc -c < "$out") bytes to $out" ;;
  send)
    stty -F "$PORT" "$BAUD" raw -echo -crtscts
    printf '%s\r' "${1:?text to send}" > "$PORT" ;;
  uboot)
    if [ $# -eq 0 ]; then set -- --then-terminal; fi
    exec python3 "$HERE/uboot-interrupt.py" --port "$PORT" --baud "$BAUD" "$@" ;;
  who) fuser -v "$PORT" 2>&1 || echo "port is free" ;;
  *) sed -n '2,12p' "$0"; exit 1 ;;
esac
