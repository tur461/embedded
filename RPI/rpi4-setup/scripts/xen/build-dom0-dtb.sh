#!/usr/bin/env bash
# Builds the Xen dom0 device tree by baking the Xen device-tree boot ABI properties
# (xen,xen-bootargs, xen,dom0-bootargs, and a /chosen/module@1 node describing the dom0
# kernel's in-RAM location+size) directly into the base RPi4 DTB at BUILD TIME via fdtput.
#
# Why: U-Boot's own "fdt mknode"/"fdt set" commands, run at BOOT TIME, were found (via
# direct hardware/serial debugging) to reliably hang/crash the board on the SECOND such
# command run against a freshly-created node in a single boot session - a genuine bug in
# this U-Boot build's fdt command, reproduced even with two plain string property sets on
# two different brand-new nodes, unrelated to our specific property names/values or to FDT
# buffer headroom (tested up to 64KB "fdt resize"). Baking everything into the .dtb ahead of
# time means U-Boot only has to load+boot it - zero runtime fdt mknode/set calls needed.
#
# The dom0 kernel's reg (RAM address + size) can be known at build time because:
#  - its load address is the fixed ramdisk_addr_r (0x05700000, from board/raspberrypi/rpi/rpi.env)
#  - its uncompressed size is the gzip trailer's ISIZE field of kernel8.img (mod 2^32), which
#    exactly matches what U-Boot's own "unzip" command reports at boot time.
#
# Usage: build-dom0-dtb.sh <base-dtb> <dom0-kernel8.img> <output-dtb>
set -euo pipefail

BASE_DTB=${1:?base dtb path}
DOM0_KERNEL=${2:?dom0 kernel8.img path}
OUT_DTB=${3:?output dtb path}

RAMDISK_ADDR_R=0x05700000   # must match board/raspberrypi/rpi/rpi.env's ramdisk_addr_r
XEN_BOOTARGS="console=dtuart dtuart=serial0 sync_console dom0_mem=1024M dom0_max_vcpus=4"
DOM0_BOOTARGS="console=hvc0 earlycon=xen earlyprintk=xen root=/dev/nfs nfsroot=192.168.0.5:/srv/rpi4/xen/dom0/rootfs,vers=3,tcp,rsize=65536,wsize=65536 rw ip=192.168.0.10::192.168.0.1:255.255.255.0:rpi:eth0:off rootwait"

UNCOMPRESSED_SIZE=$(python3 -c "
import struct, sys
with open(sys.argv[1], 'rb') as f:
    data = f.read()
assert data[:2] == b'\x1f\x8b', 'not a gzip file'
print(hex(struct.unpack('<I', data[-4:])[0]))
" "$DOM0_KERNEL")

echo "dom0 kernel uncompressed size: $UNCOMPRESSED_SIZE"

cp "$BASE_DTB" "$OUT_DTB"
fdtput -c "$OUT_DTB" /chosen/module@1
fdtput -t s "$OUT_DTB" /chosen/module@1 compatible "multiboot,module"
fdtput -t x "$OUT_DTB" /chosen/module@1 reg 0x0 "$RAMDISK_ADDR_R" "$UNCOMPRESSED_SIZE"
fdtput -t s "$OUT_DTB" /chosen xen,xen-bootargs "$XEN_BOOTARGS"
fdtput -t s "$OUT_DTB" /chosen xen,dom0-bootargs "$DOM0_BOOTARGS"

echo "wrote $OUT_DTB"
dtc -I dtb -O dts "$OUT_DTB" 2>/dev/null | grep -A 12 'chosen {' || true
