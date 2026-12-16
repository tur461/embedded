#!/usr/bin/env bash
# Run a bare-metal AArch64 image on the Pi through the existing TFTP + U-Boot + UART setup.
#
#   usage: run-baremetal.sh <image.bin> [capture_seconds=15] [--no-reboot]
#   1. copies the image to the live TFTP root as baremetal.bin
#   2. reboots the Pi (unless --no-reboot or it is already at the U-Boot prompt), interrupts U-Boot
#   3. tftpboot + booti it, and prints what the program writes to the mini UART (GPIO14/15)
# The image must be linked at 0x80000 and start with the 64-byte arm64 Image header
# (see examples/baremetal-hello). To get Linux back, make the program reset the board
# (PM watchdog, as the example does) or power-cycle the Pi.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
IMG=${1:?bare-metal image (.bin)}; SECS=${2:-15}; REBOOT=1
for a in "$@"; do [ "$a" = --no-reboot ] && REBOOT=0; done
case $SECS in --*) SECS=15 ;; esac
cp "$IMG" /srv/rpi4/tftp/baremetal.bin

python3 "$HERE/uboot-interrupt.py" --cmd 'tftpboot ${kernel_addr_r} baremetal.bin' --timeout 150 &
UB=$!
if [ "$REBOOT" = 1 ]; then sleep 2; ssh -t "${PI_HOST:-rpi4}" 'sudo reboot' || true; fi
wait $UB

LOG=$(mktemp)
"$HERE/serial.sh" log "$SECS" "$LOG" >/dev/null &
LP=$!; sleep 1
"$HERE/serial.sh" send 'booti ${kernel_addr_r} - ${fdt_addr}'
wait $LP
sed 's/\r//' "$LOG"; rm -f "$LOG"
