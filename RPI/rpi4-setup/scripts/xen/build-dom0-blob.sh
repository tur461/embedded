#!/usr/bin/env bash
# Concatenates the Xen hypervisor binary + the dom0 Linux kernel (gzip Image) into a single
# blob, with the dom0 kernel starting at a fixed offset. This lets the RPi4 firmware preload
# BOTH payloads in one shot via config.txt's "initramfs <blob> <addr>" trick (same mechanism
# netboot/qnxboot already rely on), avoiding U-Boot's own TFTP client - which is unreliable at
# the ~10MB dom0-kernel size on this board and triggers a boot-watchdog reset loop.
#
#   usage: build-dom0-blob.sh <xen-binary> <dom0-kernel8.img> <output-blob>
# env: OFFSET (default 0x1000000 = 16MB - reserves 16MB for Xen itself, comfortably more than
#      its ~1MB size, so there's headroom for growth without needing to re-tune U-Boot's offset).
set -euo pipefail
XEN_BIN=${1:?usage: build-dom0-blob.sh <xen-binary> <dom0-kernel8.img> <output-blob>}
DOM0_KERNEL=${2:?usage: build-dom0-blob.sh <xen-binary> <dom0-kernel8.img> <output-blob>}
OUT=${3:?usage: build-dom0-blob.sh <xen-binary> <dom0-kernel8.img> <output-blob>}
OFFSET=${OFFSET:-16777216}

python3 - "$XEN_BIN" "$DOM0_KERNEL" "$OUT" "$OFFSET" <<'PY'
import sys
xen, dom0, out, offset = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
with open(xen, 'rb') as f:
    xen_data = f.read()
if len(xen_data) >= offset:
    sys.exit(f"xen binary ({len(xen_data)} bytes) exceeds reserved OFFSET ({offset}) - raise OFFSET")
with open(dom0, 'rb') as f:
    dom0_data = f.read()
with open(out, 'wb') as f:
    f.write(xen_data)
    f.write(b'\x00' * (offset - len(xen_data)))
    f.write(dom0_data)
print(f"blob written: xen={len(xen_data)}B at offset 0, dom0={len(dom0_data)}B at offset "
      f"{offset} (0x{offset:x}), total={offset + len(dom0_data)}B -> {out}")
PY
