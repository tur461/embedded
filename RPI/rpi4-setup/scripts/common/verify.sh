#!/usr/bin/env bash
# verify.sh - host-side smoke test: checks that TFTP/NFS/log-capture services
# are up, and that the currently-active profile's custom apps have logged a
# fresh sample recently (i.e. the Pi actually booted it and the apps are
# running and reachable) - not just that the services on this host exist.
#
# Usage:
#   ./verify.sh                 check the live (no-serial) profile
#   ./verify.sh <serial8>       check a specific per-Pi profile
#   MAX_AGE_S=120 ./verify.sh   change the "fresh enough" threshold (default 90s)
#
# Exit code 0 = all checks passed, 1 = something failed. Intended to be run
# after `switch-os.sh to <profile>` + a power-cycle, to confirm the switch
# actually took effect end-to-end instead of eyeballing logs by hand.
set -euo pipefail
RPI_ROOT=/srv/rpi4
LOG_DIR=/var/log/rpi-apps
MAX_AGE_S=${MAX_AGE_S:-90}
SER=${1:-}

ok=1
check() {
  local desc=$1 status=$2
  if [ "$status" = 0 ]; then
    printf '  [PASS] %s\n' "$desc"
  else
    printf '  [FAIL] %s\n' "$desc"
    ok=0
  fi
}

echo "== services =="
for svc in tftpd nfs-server rpi-log-capture; do
  if systemctl is-active --quiet "$svc" 2>/dev/null; then
    check "$svc active" 0
  else
    check "$svc active (got: $(systemctl is-active "$svc" 2>/dev/null || echo 'not found'))" 1
  fi
done

echo
echo "== active profile =="
PROFILE_FILE="$RPI_ROOT/tftp${SER:+/$SER}/.profile"
if [ -f "$PROFILE_FILE" ]; then
  PROFILE=$(cat "$PROFILE_FILE")
  check "profile file present: $PROFILE" 0
else
  check "profile file present at $PROFILE_FILE" 1
  PROFILE=""
fi

echo
echo "== app log freshness (profile: ${PROFILE:-unknown}, threshold ${MAX_AGE_S}s) =="
# kept in sync by hand with switch-os.sh's PROFILE_LOGS table
declare -A PROFILE_LOGS=(
  [linux/prebuilt]=""
  [linux/custom]=""
  [qnx/native]="qnx-native-cpp qnx-native-rust"
  [qnx/hypervisor]=""
  [xen/dom0]="xen-dom0-cpp xen-dom0-rust xen-dom0"
  [xen/domu]=""
)
expected="${PROFILE_LOGS[$PROFILE]:-}"
if [ -z "$expected" ]; then
  echo "  (no known app logs registered for profile '$PROFILE' - nothing to check here)"
else
  now=$(date +%s)
  for name in $expected; do
    f="$LOG_DIR/$name.log"
    if [ ! -f "$f" ]; then
      check "$name.log exists" 1
      continue
    fi
    mtime=$(date -r "$f" +%s)
    age=$(( now - mtime ))
    if [ "$age" -le "$MAX_AGE_S" ]; then
      check "$name.log updated ${age}s ago (<= ${MAX_AGE_S}s)" 0
    else
      check "$name.log updated ${age}s ago (> ${MAX_AGE_S}s threshold - stale or app not running)" 1
    fi
  done
fi

echo
if [ "$ok" = 1 ]; then
  echo "verify: ALL CHECKS PASSED"
  exit 0
else
  echo "verify: ONE OR MORE CHECKS FAILED"
  exit 1
fi
