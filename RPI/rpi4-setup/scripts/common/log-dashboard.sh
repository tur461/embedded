#!/usr/bin/env bash
# log-dashboard.sh - live aggregate view over every capture-server log under
# /var/log/rpi-apps/: shows the most recent sample from each connected app
# (source, uptime, cpu%, mem used/total) refreshed every few seconds, instead
# of having to tail individual per-source log files by hand.
#
# Usage:
#   ./log-dashboard.sh            one-shot snapshot of the latest sample per source
#   ./log-dashboard.sh -f         live-refreshing view (like `watch`), Ctrl-C to quit
#   ./log-dashboard.sh -f -n 2    live view, refresh every 2s (default 3s)
#
# Reads whatever *.log files currently exist in LOG_DIR - no profile list is
# hardcoded, so it picks up any source any app ever connected as.
set -euo pipefail
LOG_DIR=${LOG_DIR:-/var/log/rpi-apps}
FOLLOW=0
INTERVAL=3
while [ $# -gt 0 ]; do
  case $1 in
    -f) FOLLOW=1; shift ;;
    -n) INTERVAL=${2:?}; shift 2 ;;
    *) echo "usage: $0 [-f] [-n seconds]"; exit 1 ;;
  esac
done

snapshot() {
  shopt -s nullglob
  local files=("$LOG_DIR"/*.log)
  shopt -u nullglob
  if [ ${#files[@]} -eq 0 ]; then
    echo "no capture logs found in $LOG_DIR yet (no app has connected)."
    return
  fi
  printf '%-20s %10s %9s %12s %12s   %s\n' SOURCE UPTIME_S CPU_PCT MEM_USED_KB MEM_TOTAL_KB LAST_SEEN
  for f in "${files[@]}"; do
    local line; line=$(tail -n 1 "$f" 2>/dev/null || true)
    [ -z "$line" ] && continue
    local age; age=$(( $(date +%s) - $(date -r "$f" +%s 2>/dev/null || echo 0) ))
    python3 - "$line" "$age" <<'PY'
import json, sys
try:
    d = json.loads(sys.argv[1])
except Exception:
    sys.exit(0)
age = int(sys.argv[2])
print(f"{d.get('source','?'):<20} {d.get('uptime_s','?'):>10} {d.get('cpu_pct','?'):>9} "
      f"{d.get('mem_used_kb','?'):>12} {d.get('mem_total_kb','?'):>12}   {age}s ago")
PY
  done
}

if [ "$FOLLOW" = 1 ]; then
  while true; do
    clear
    echo "== rpi-apps log dashboard ($LOG_DIR, refresh ${INTERVAL}s, Ctrl-C to quit) =="
    echo
    snapshot
    sleep "$INTERVAL"
  done
else
  snapshot
fi
