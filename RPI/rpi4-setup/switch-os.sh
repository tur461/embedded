#!/usr/bin/env bash
# switch-os.sh - single entry-point helper for multi-OS RPi4 netboot management.
#
# Wraps use-profile.sh plus a small amount of profile metadata/status so you
# don't need to remember directory layouts, systemd unit names, or log paths.
#
# Usage:
#   ./switch-os.sh list                 list all known profiles + which is active
#   ./switch-os.sh current [serial]     show the currently active profile
#   ./switch-os.sh to <profile> [serial] switch TFTP root to <profile>, then
#                                        print a reminder to power-cycle the Pi
#   ./switch-os.sh status                show tftpd/nfs service health + active
#                                        profile + a short tail of its app logs
#   ./switch-os.sh logs <profile> [-f]  tail the capture-server logs belonging
#                                        to <profile> (-f to follow)
#
# Profile names match the /srv/rpi4/<profile>/tftp directory layout, e.g.
# linux/prebuilt, linux/custom, qnx/native, qnx/hypervisor, xen/dom0.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
RPI_ROOT=/srv/rpi4
LOG_DIR=/var/log/rpi-apps

# profile -> space-separated list of capture-server log-file prefixes
declare -A PROFILE_LOGS=(
  [linux/prebuilt]=""
  [linux/custom]=""
  [qnx/native]="qnx-native-cpp qnx-native-rust"
  [qnx/hypervisor]=""
  [xen/dom0]="xen-dom0-cpp xen-dom0-rust xen-dom0"
  [xen/domu]=""
)

discover_profiles() {
  # any "tftp" directory three levels under $RPI_ROOT (e.g. qnx/native/tftp)
  find "$RPI_ROOT" -mindepth 3 -maxdepth 3 -type d -name tftp 2>/dev/null \
    | sed -e "s#^$RPI_ROOT/##" -e 's#/tftp$##' | sort
}

active_profile() {
  local ser=${1:-}
  local f="$RPI_ROOT/tftp${ser:+/$ser}/.profile"
  [ -f "$f" ] && cat "$f" || echo "(none set)"
}

cmd_list() {
  local cur; cur=$(active_profile "${1:-}")
  echo "Available profiles (* = currently active):"
  while read -r p; do
    if [ "$p" = "$cur" ]; then printf '  * %s\n' "$p"; else printf '    %s\n' "$p"; fi
  done < <(discover_profiles)
}

cmd_current() {
  echo "Active profile${1:+ (serial $1)}: $(active_profile "${1:-}")"
}

cmd_to() {
  local profile=${1:?profile name required, see: $0 list}
  local ser=${2:-}
  if ! discover_profiles | grep -qx "$profile"; then
    echo "Unknown profile '$profile'. Known profiles:" >&2
    discover_profiles | sed 's/^/  /' >&2
    exit 1
  fi
  "$HERE/use-profile.sh" "$profile" "$ser"
  echo
  echo ">>> Power-cycle the Pi now to boot into '$profile'."
  echo ">>> Capture live logs with: $0 logs $profile -f"
}

cmd_status() {
  echo "== TFTP/NFS services =="
  for svc in tftpd nfs-server rpi-log-capture; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
      echo "  $svc: active"
    else
      systemctl is-active "$svc" >/dev/null 2>&1 \
        && echo "  $svc: $(systemctl is-active "$svc")" \
        || echo "  $svc: not found/inactive"
    fi
  done
  echo
  echo "== Active profile =="
  cmd_current
  echo
  local cur; cur=$(active_profile)
  local logs="${PROFILE_LOGS[$cur]:-}"
  if [ -n "$logs" ]; then
    echo "== Recent app log activity (profile: $cur) =="
    for name in $logs; do
      local f="$LOG_DIR/$name.log"
      if [ -f "$f" ]; then
        echo "--- $name.log (last line) ---"
        tail -n 1 "$f"
      else
        echo "--- $name.log: not present yet (app hasn't connected) ---"
      fi
    done
  else
    echo "(no known capture-server logs registered for profile '$cur')"
  fi
}

cmd_logs() {
  local profile=${1:?profile name required}; shift || true
  local follow=0
  [ "${1:-}" = "-f" ] && follow=1
  local logs="${PROFILE_LOGS[$profile]:-}"
  if [ -z "$logs" ]; then
    echo "No capture-server logs registered for profile '$profile'." >&2
    exit 1
  fi
  local files=()
  for name in $logs; do files+=("$LOG_DIR/$name.log"); done
  if [ "$follow" = 1 ]; then
    exec tail -n 20 -f "${files[@]}"
  else
    tail -n 20 "${files[@]}"
  fi
}

cmd=${1:-}; shift || true
case "$cmd" in
  list) cmd_list "$@" ;;
  current) cmd_current "$@" ;;
  to) cmd_to "$@" ;;
  status) cmd_status "$@" ;;
  logs) cmd_logs "$@" ;;
  *) sed -n '2,20p' "$0"; exit 1 ;;
esac
