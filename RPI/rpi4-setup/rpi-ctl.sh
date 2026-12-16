#!/usr/bin/env bash
# rpi-ctl.sh - the single entry point for the whole RPi4 multi-OS netboot project: bootstrap
# either machine from scratch, build every component (kernel/u-boot/QNX/Xen/custom apps), and
# switch/inspect the Pi's active boot profile - all from one interactive menu (or non-interactive
# subcommands for scripting). Works unmodified on both machines:
#   - HOST   (this laptop): serves TFTP/NFS, owns /srv/rpi4 and switch-os.sh.
#   - BUILD  (Ubuntu build machine, e.g. "build"): cross-compiles everything.
# Role is auto-detected (override with ROLE=host|build) by checking for /srv/rpi4 (host) vs a
# ~/works/embedded build tree (build). When run on the host, build actions are transparently
# proxied over `ssh $BUILD_HOST` into this same checkout under ~/works/embedded/RPI/rpi4-setup
# (kept in sync via scripts/common/sync-to-build-machine.sh) - so you never have to remember
# which machine a given step belongs to.
#
# Usage:
#   ./rpi-ctl.sh                 interactive menu (recommended first run)
#   ./rpi-ctl.sh bootstrap       bootstrap this machine from scratch
#   ./rpi-ctl.sh switch <args>   same as ./switch-os.sh <args> (list|current|to|status|logs)
#   ./rpi-ctl.sh build <target> [args]   kernel|uboot|qnx-native|qnx-hypervisor|xen|xen-dom0-kernel|
#                                         xen-dom0-dtb|xen-dom0-blob|apps
#   ./rpi-ctl.sh sync            push rpi4-setup/rpi4-custom-apps/rpi_docs to the build machine
#   ./rpi-ctl.sh info            show detected role + key paths
#
# env: ROLE (host|build, auto-detected), BUILD_HOST (build), PI_HOST (rpi4)
set -euo pipefail
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
BUILD_HOST=${BUILD_HOST:-build}
PI_HOST=${PI_HOST:-rpi4}
BUILD_CHECKOUT="~/works/embedded/RPI/rpi4-setup"

detect_role() {
  [ -n "${ROLE:-}" ] && { echo "$ROLE"; return; }
  if [ -d /srv/rpi4 ]; then echo host
  elif [ -d "$HOME/qnx/sdp" ] || [ -d "$HOME/works/embedded/rpi-linux" ]; then echo build
  else echo unknown
  fi
}
ROLE=$(detect_role)

on_build() {
  # Run a command in scripts/build-machine-relative context: locally if we ARE the build
  # machine, else proxied over ssh into the synced checkout on $BUILD_HOST.
  if [ "$ROLE" = build ]; then
    bash -c "cd '$HERE' && $*"
  else
    ssh -t "$BUILD_HOST" "cd $BUILD_CHECKOUT && $*"
  fi
}

cmd_info() {
  echo "role:        $ROLE   (override with ROLE=host|build)"
  echo "this dir:    $HERE"
  echo "BUILD_HOST:  $BUILD_HOST     PI_HOST: $PI_HOST"
  [ "$ROLE" = host ] && echo "live profile: $(cat /srv/rpi4/tftp/.profile 2>/dev/null || echo '?')"
  [ -d "$HOME/qnx/sdp/qnx800" ] && echo "QNX SDP:     $HOME/qnx/sdp/qnx800 (present)"
  [ -d "$HOME/xen/.git" ] && echo "Xen source:  $HOME/xen (present)"
}

cmd_bootstrap() {
  case "$ROLE" in
    host)  exec sudo "$HERE/setup-host.sh" ;;
    build) exec "$HERE/scripts/build-machine/bootstrap.sh" ;;
    *) echo "unknown role; set ROLE=host or ROLE=build"; exit 1 ;;
  esac
}

cmd_switch() {
  if [ "$ROLE" != host ]; then
    echo "profile switching is a host-only action; run this on the TFTP/NFS host machine." >&2
    exit 1
  fi
  exec "$HERE/switch-os.sh" "$@"
}

cmd_sync() { exec "$HERE/scripts/common/sync-to-build-machine.sh"; }

cmd_build() {
  local target=${1:?"usage: build <kernel|uboot|qnx-native|qnx-hypervisor|xen|xen-dom0-kernel|xen-dom0-dtb|xen-dom0-blob|apps> [args]"}
  shift || true
  case "$target" in
    kernel)          on_build "./build-kernel.sh $*" ;;
    uboot)
      [ "$ROLE" = host ] && exec "$HERE/build-uboot.sh" "$@"
      echo "U-Boot is built on the HOST (uses its local u-boot/ tree), not the build machine. Run: ./rpi-ctl.sh build uboot  (from the host)" ;;
    qnx-native)       on_build "./scripts/qnx/build-ifs.sh native $*" ;;
    qnx-hypervisor)   on_build "./scripts/qnx/build-ifs.sh hypervisor $*" ;;
    xen)              on_build "./scripts/xen/build-xen.sh $*" ;;
    xen-dom0-kernel)  on_build "./scripts/xen/build-dom0-kernel.sh $*" ;;
    xen-dom0-dtb)     on_build "./scripts/xen/build-dom0-dtb.sh $*" ;;
    xen-dom0-blob)    on_build "./scripts/xen/build-dom0-blob.sh $*" ;;
    apps)             on_build "./scripts/build-machine/build-custom-apps.sh $*" ;;
    *) echo "unknown build target: $target"; exit 1 ;;
  esac
}

pause() { read -rp "-- press enter to continue --" _ || true; }

menu_build_host() {
  cat <<EOF

-- Build (proxied to $BUILD_HOST) --
 1) Linux kernel
 2) U-Boot (local - runs on this host)
 3) QNX native IFS
 4) QNX Hypervisor host IFS
 5) Xen hypervisor binary
 6) Xen dom0 kernel
 7) Xen dom0 dtb
 8) Xen dom0 blob (combine hypervisor + kernel)
 9) Custom apps (C++/Rust, all targets)
 0) back
EOF
  read -rp "> " c
  case $c in
    1) cmd_build kernel; pause ;;
    2) cmd_build uboot; pause ;;
    3) cmd_build qnx-native; pause ;;
    4) cmd_build qnx-hypervisor; pause ;;
    5) cmd_build xen; pause ;;
    6) cmd_build xen-dom0-kernel; pause ;;
    7) cmd_build xen-dom0-dtb; pause ;;
    8) cmd_build xen-dom0-blob; pause ;;
    9) cmd_build apps; pause ;;
    0) return ;;
    *) echo "?" ;;
  esac
}

menu_build_local() {
  cat <<EOF

-- Build (local, this is the build machine) --
 1) Linux kernel
 2) QNX native IFS
 3) QNX Hypervisor host IFS
 4) Xen hypervisor binary
 5) Xen dom0 kernel
 6) Xen dom0 dtb
 7) Xen dom0 blob (combine hypervisor + kernel)
 8) Custom apps (C++/Rust, all targets)
 0) back
EOF
  read -rp "> " c
  case $c in
    1) cmd_build kernel; pause ;;
    2) cmd_build qnx-native; pause ;;
    3) cmd_build qnx-hypervisor; pause ;;
    4) cmd_build xen; pause ;;
    5) cmd_build xen-dom0-kernel; pause ;;
    6) cmd_build xen-dom0-dtb; pause ;;
    7) cmd_build xen-dom0-blob; pause ;;
    8) cmd_build apps; pause ;;
    0) return ;;
    *) echo "?" ;;
  esac
}

menu_switch() {
  cat <<EOF

-- Switch / status (switch-os.sh) --
 1) list profiles
 2) show current profile
 3) switch to a profile
 4) status (services + active profile + log tail)
 5) tail logs for a profile
 0) back
EOF
  read -rp "> " c
  case $c in
    1) cmd_switch list; pause ;;
    2) cmd_switch current; pause ;;
    3) read -rp "profile (e.g. qnx/native, xen/dom0): " p; cmd_switch to "$p"; pause ;;
    4) cmd_switch status; pause ;;
    5) read -rp "profile: " p; cmd_switch logs "$p"; pause ;;
    0) return ;;
    *) echo "?" ;;
  esac
}

main_menu() {
  while true; do
    cat <<EOF

=== rpi-ctl: RPi4 multi-OS netboot control center (role: $ROLE) ===
 1) Bootstrap this machine from scratch
 2) Build components
 3) Switch RPi OS profile / status$([ "$ROLE" != host ] && echo " (host-only - run from the host)")
 4) Sync rpi4-setup/custom-apps/docs to the build machine
 5) Show environment info
 0) Exit
EOF
    read -rp "> " choice
    case $choice in
      1) cmd_bootstrap; pause ;;
      2) if [ "$ROLE" = build ]; then menu_build_local; else menu_build_host; fi ;;
      3) menu_switch ;;
      4) cmd_sync; pause ;;
      5) cmd_info; pause ;;
      0) exit 0 ;;
      *) echo "?" ;;
    esac
  done
}

# non-interactive dispatch
if [ $# -gt 0 ]; then
  case "$1" in
    bootstrap) shift; cmd_bootstrap "$@" ;;
    switch)    shift; cmd_switch "$@" ;;
    build)     shift; cmd_build "$@" ;;
    sync)      shift; cmd_sync "$@" ;;
    info)      shift; cmd_info "$@" ;;
    help|-h|--help) sed -n '2,20p' "$0" ;;
    *) echo "unknown command: $1"; sed -n '2,20p' "$0"; exit 1 ;;
  esac
else
  main_menu
fi
