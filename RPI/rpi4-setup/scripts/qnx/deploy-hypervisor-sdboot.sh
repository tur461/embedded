#!/usr/bin/env bash
# Stages the QNX Hypervisor HOST image for direct SD-card boot (this profile does NOT
# netboot - see docs/06-qnx-hypervisor.md "Why SD-card boot" for why). Run it ON THE HOST
# (the netboot laptop), after copying a freshly-built ifs-rpi4-hypervisor-guest.raw (built on
# the build machine with build-ifs.sh, or the full rpi4-hypervisor.build with qvm/vpctl/vdev-*
# content) to this machine.
#
# Usage: scripts/qnx/deploy-hypervisor-sdboot.sh <path-to-host-ifs.raw>
#
# This only STAGES the files under /srv/rpi4/qnx/hypervisor/sdboot/ - it does not write
# the SD card itself. Actually writing the card requires either a USB SD-card reader on this
# host, or (the method used so far) inserting the card into the Pi, booting it under the
# linux/prebuilt profile, and copying the files onto the card's FAT32 partition over SSH/scp -
# see docs/06-qnx-hypervisor.md "Flashing the SD card" for the exact steps.
set -euo pipefail
HOST_IFS=${1:?"usage: deploy-hypervisor-sdboot.sh <path-to-host-ifs.raw>"}
[ -f "$HOST_IFS" ] || { echo "not found: $HOST_IFS"; exit 1; }

PROFILE_DIR=/srv/rpi4/qnx/hypervisor
SDBOOT_DIR="$PROFILE_DIR/sdboot"
FW_SRC="$PROFILE_DIR/tftp"   # start4.elf/fixup4.dat/*.dtb already live here from the old netboot setup

mkdir -p "$SDBOOT_DIR"
cp "$HOST_IFS" "$SDBOOT_DIR/kernel8-qnx.img"
cp "$FW_SRC/start4.elf" "$FW_SRC/fixup4.dat" "$FW_SRC/bcm2711-rpi-4-b.dtb" "$SDBOOT_DIR/"

cat > "$SDBOOT_DIR/config.txt" <<'EOF'
arm_64bit=1
enable_uart=1
force_turbo=1
device_tree=bcm2711-rpi-4-b.dtb
kernel=kernel8-qnx.img
EOF

echo "staged in $SDBOOT_DIR:"
ls -la "$SDBOOT_DIR"
md5sum "$SDBOOT_DIR/kernel8-qnx.img"
echo
echo "Next: copy all 5 files in $SDBOOT_DIR onto the SD card's FAT32 boot partition,"
echo "replacing any previous copies, then power-cycle the Pi. EEPROM BOOT_ORDER=0xf21"
echo "already prioritizes SD card before network - no EEPROM change needed."
