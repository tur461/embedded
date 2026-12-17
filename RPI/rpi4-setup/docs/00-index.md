# RPi4 multi-OS netboot — documentation index

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md)


This folder indexes everything built up across the session(s) covering RPi4
TFTP/NFS netboot infrastructure and the ongoing QNX native / QNX Hypervisor /
Xen dom0 bring-up. Read `01-history.md` first for the narrative; the other
files are living references updated as work progresses.

## What is this, and why does it exist?

This is a **real Raspberry Pi 4 Model B**, physically wired to a laptop
("the host", `192.168.0.5`) that serves it a network boot environment over
TFTP + NFS. Instead of writing one OS to one SD card, the Pi has **no OS on
its SD card at all** (or, for one profile, a minimal SD card used only as a
bootloader shim) — every time it powers on, it fetches its boot image and
root filesystem over the network, from one of **five swappable OS
profiles**:

| Profile | What it is | Boot path |
|---|---|---|
| `linux/prebuilt` | Stock Raspberry Pi OS kernel | TFTP kernel + NFS root |
| `linux/custom` | Hand-built mainline Linux kernel/U-Boot (the baseline, default) | TFTP kernel + NFS root |
| `qnx/native` | QNX Neutrino RTOS running directly on the hardware | TFTP IFS image, NFS used post-boot for extra storage only |
| `qnx/hypervisor` | QNX Hypervisor host + a guest QNX VM on top of it | SD-card boot (see `06-qnx-hypervisor.md` for why) |
| `xen/dom0` (+ `xen/domu` guest1) | Xen hypervisor with a Linux dom0 and a routed Xen guest VM | TFTP combined Xen+kernel blob + NFS root |

Why bother? This project exists to answer, on **real hardware** (not
emulation/QEMU), "what does it actually take to run several very different
operating systems — a general-purpose Linux, a commercial RTOS, and a
type-1 hypervisor with guests — on the exact same board, switchable in
seconds, with a single build/deploy workflow?" Every bug described in these
docs was hit and fixed against the physical board; nothing here is
theoretical.

**New to this project? Start here, in order:**
1. Skim this page's table below to see what each doc covers.
2. Read `01-history.md` for the "why did we end up with this architecture"
   narrative (useful context, not a how-to).
3. Read `02-boot-mechanism.md` to understand the EEPROM → firmware TFTP →
   U-Boot → OS chain that every profile shares.
4. Read `03-profiles.md` to understand the `/srv/rpi4/<profile>/` staging
   layout and how `switch-os.sh`/`use-profile.sh` make a profile "live".
5. Jump to `12-setup-and-bringup-guide.md` — the **operator playbook** —
   once you actually want to bring up or debug a specific profile.
6. Use `10-control-center.md` (`rpi-ctl.sh`) as your day-to-day single
   entry point once you're past onboarding.

| File | Covers |
|---|---|
| `01-history.md` | Chronological summary: initial TFTP/NFS/Linux netboot setup, desktop customization detour, folder restructuring into `linux/qnx/xen` profiles, QNX SDP discovery/build, Xen research, current phased hardware bring-up plan |
| `02-boot-mechanism.md` | How this Pi actually boots (firmware-TFTP-into-RAM trick, U-Boot env vars, why U-Boot's own TFTP is unreliable here) |
| `03-profiles.md` | The `linux/qnx/xen` profile layout under `/srv/rpi4/`, `use-profile.sh`, `/etc/exports`, NFS storage mounts |
| `04-qnx-native.md` | QNX native IFS build process, custom app wiring, status |
| `05-xen-dom0.md` | Xen dom0 build/boot plan and status |
| `06-qnx-hypervisor.md` | QNX Hypervisor — host (SD-card boot) + guest VM, fully working, hardware-verified; full reproduction steps, entitlement fix, size-regression writeup, `qvm @file` syntax gotcha |
| `07-custom-apps.md` | The C++/Rust sysinfo-poller apps, WebSocket log capture mechanism |
| `08-switch-helper.md` | The OS-switch helper (`switch-os.sh`, now built and hardware-verified — this doc started as a design plan and is reconciled with the shipped tool) |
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

Pre-existing top-level scripts in `rpi4-setup/` (`rpi`, `use-profile.sh`, `build-kernel.sh`, `build-uboot.sh`, `serial.sh`, `uboot-interrupt.py`, etc.) are left in place since they're already working and widely referenced; new scripts added during this phase go directly into the appropriate `scripts/<os>/` subfolder. `rpi-ctl.sh` (`10-control-center.md`) and `switch-os.sh` (`08-switch-helper.md`) both consume scripts from every subfolder, plus the top level, transparently.

## Common pitfalls when navigating these docs

- **Staging vs. live TFTP root** — almost every "it didn't work" report in
  this project traces back to confusing `/srv/rpi4/<profile>/tftp/`
  (staging) with `/srv/rpi4/tftp/` (live). See `03-profiles.md` and the
  "Universal model" section of `12-setup-and-bringup-guide.md` before
  debugging anything else.
- **Two entry points, same job** — `switch-os.sh` (host-only, lower-level)
  and `rpi-ctl.sh` (either machine, wraps `switch-os.sh` plus every build
  step) both switch profiles. Day-to-day, prefer `rpi-ctl.sh`; use
  `switch-os.sh` directly when you just need the host-only switch/status
  commands without the build-machine proxying overhead.
- **Per-profile docs vs. the operator playbook** — `04`–`09` are the
  deep-dive investigation records (how a bug was found, in narrative form);
  `12-setup-and-bringup-guide.md` is the condensed "just tell me the
  commands" version of the same facts, kept in sync with them. If they ever
  disagree, trust `12-setup-and-bringup-guide.md`.
- **This index can drift** — it's hand-maintained alongside the docs it
  lists. If you add a new doc file, add a row here in the same change.
