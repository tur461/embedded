# RPi4 multi-OS netboot — documentation index

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md)


This folder indexes everything built up across the session(s) covering RPi4
TFTP/NFS netboot infrastructure and the ongoing QNX native / QNX Hypervisor /
Xen dom0 bring-up. Read `01-history.md` first for the narrative; the other
files are living references updated as work progresses.

| File | Covers |
|---|---|
| `01-history.md` | Chronological summary: initial TFTP/NFS/Linux netboot setup, desktop customization detour, folder restructuring into `linux/qnx/xen` profiles, QNX SDP discovery/build, Xen research, current phased hardware bring-up plan |
| `02-boot-mechanism.md` | How this Pi actually boots (firmware-TFTP-into-RAM trick, U-Boot env vars, why U-Boot's own TFTP is unreliable here) |
| `03-profiles.md` | The `linux/qnx/xen` profile layout under `/srv/rpi4/`, `use-profile.sh`, `/etc/exports`, NFS storage mounts |
| `04-qnx-native.md` | QNX native IFS build process, custom app wiring, status |
| `05-xen-dom0.md` | Xen dom0 build/boot plan and status |
| `06-qnx-hypervisor.md` | QNX Hypervisor — host (SD-card boot) + guest VM, fully working, hardware-verified; full reproduction steps, entitlement fix, size-regression writeup, `qvm @file` syntax gotcha |
| `07-custom-apps.md` | The C++/Rust sysinfo-poller apps, WebSocket log capture mechanism |
| `08-switch-helper.md` | Plan/design for the OS-switch helper app (wraps `use-profile.sh` + per-OS prep scripts) |
| `09-xen-domu-guest1.md` | Xen domU guest ("guest1") — kernel/rootfs build, `xl` config, routed (proxy-ARP) networking, `xl`/`xenstore` toolstack install into dom0, Xen hypervisor 4.19→4.20.4 upgrade; hardware-verified, working |
| `10-control-center.md` | `rpi-ctl.sh`: the single entry point tying bootstrap + all builds (kernel/U-Boot/QNX/Xen/custom apps) + profile switching together across both machines |
| `11-second-pi.md` | Checklist for adding a second physical Pi across all profiles (Linux/QNX/Xen), cross-referencing `new-profile.sh`/`use-profile.sh`; status of what's verified vs. untested |
| `12-setup-and-bringup-guide.md` | **Operator playbook** — concrete setup/bring-up/verify steps and an issues-and-solutions table for every profile (Linux, QNX native, QNX Hypervisor host+guest, Xen dom0, Xen domU guest1); start here for "just tell me the commands" |
| `support/qnx-hypervisor-8.0-broken-artifact.md` | **Resolved/superseded** — original (incorrect) "broken CDN artifact" diagnosis for the Hypervisor package install; real cause was a per-account entitlement gap, see `06-qnx-hypervisor.md` |

See also pre-existing references (not duplicated here):
- `../README.md` — original quickstart for the TFTP/NFS host setup.
- `/home/tur461/works/embedded/rpi_docs/*.md` — original Linux netboot bring-up docs (00-quickstart, 04-netboot-bringup, 07-uboot, 12-uboot-serial, etc.)
- `/srv/rpi4/qnx/native/README.md`, `/srv/rpi4/qnx/hypervisor/README.md`, `/srv/rpi4/xen/dom0/README.md`, `/srv/rpi4/xen/domu/guest1/README.md` — per-profile staging notes (kept in place, cross-referenced from `04/05/06` above, not moved).

## Script layout (new, as of this reorganization)

Scripts for the netboot host are being split by scope under `rpi4-setup/scripts/`:
- `common/` — scripts useful across every OS profile (profile switching helpers, generic TFTP/NFS maintenance).
- `linux/` — Linux-profile-specific prep (kernel/module/overlay build already existed at top level; new Linux-only helpers go here).
- `qnx/` — QNX native + Hypervisor prep/deploy scripts.
- `xen/` — Xen dom0/domU prep/deploy scripts.

Pre-existing top-level scripts in `rpi4-setup/` (`rpi`, `use-profile.sh`, `build-kernel.sh`, `build-uboot.sh`, `serial.sh`, `uboot-interrupt.py`, etc.) are left in place since they're already working and widely referenced; new scripts added during this phase go directly into the appropriate `scripts/<os>/` subfolder. The planned switch-helper app (`08-switch-helper.md`) will consume scripts from both locations.
