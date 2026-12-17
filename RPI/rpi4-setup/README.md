# rpi4-setup: scripts for the Raspberry Pi 4B development loop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs index](docs/00-index.md)

## What is this?

`rpi4-setup/` is the complete toolbox that turns a laptop + a Raspberry Pi 4B
into a **multi-OS netboot lab**: the Pi has no SD card for its OS at all (or,
for QNX Hypervisor, only a tiny one) — it PXE/TFTP-boots over the network,
and this laptop acts as the DHCP-adjacent TFTP+NFS server, the serial
console, and (for most profiles) the log-aggregation sink for small
C++/Rust "is it alive" apps running on the Pi.

One Pi, **five selectable OS profiles**, switched with one command and a
power-cycle:

| Profile | What boots |
|---|---|
| `linux/prebuilt` | Stock Raspberry Pi OS kernel, NFS-root |
| `linux/custom` | Hand-built mainline-ish kernel (`build-kernel.sh`), NFS-root |
| `qnx/native` | QNX Neutrino 8.0 IFS image, NFS for extra storage |
| `qnx/hypervisor` | QNX Hypervisor host (SD-card boot) + a QNX guest VM |
| `xen/dom0` (+ `xen/domu` guest1) | Xen 4.20 + Linux dom0, with an optional routed domU guest |

If you only read one more document, read
**[`docs/12-setup-and-bringup-guide.md`](docs/12-setup-and-bringup-guide.md)**
— it is the single-page "just tell me the commands" operator playbook for
every profile above, including the staging-vs-live TFTP model every script
here depends on.

## Quickstart

```sh
# 1. one-time host setup: TFTP + NFS server for the Pi (Arch/Debian/Fedora)
./setup-host.sh

# 2. one-time build-machine setup (cross-compiler, kernel source, etc.)
ssh build 'cd ~/works/embedded/RPI/rpi4-setup && ./setup-build-machine.sh'

# 3. add the daily-driver CLI to your PATH
ln -s ~/works/embedded/rpi4-setup/rpi ~/.local/bin/rpi

# 4. pick a profile and boot it
./switch-os.sh to linux/custom     # or qnx/native, xen/dom0, ...
rpi reboot                          # or physically power-cycle the Pi

# 5. confirm it's alive
./switch-os.sh status
rpi status
```

For the full step-by-step for every single profile (setup, bring-up,
verification commands, and a real issues/fixes table pulled from hardware
bring-up), see
**[`docs/12-setup-and-bringup-guide.md`](docs/12-setup-and-bringup-guide.md)**.
For the complete set of design docs (history, boot mechanism internals,
per-profile deep dives, second-Pi planning, etc.), start at
**[`docs/00-index.md`](docs/00-index.md)**.

## Directory layout

```
rpi4-setup/
├── rpi                      # master CLI — the thing you actually type every day
├── rpi-ctl.sh                # one-place control center (interactive menu + subcommands)
├── switch-os.sh               # switch/inspect the Pi's active boot profile
├── use-profile.sh, new-profile.sh, finalize-profile.sh   # lower-level profile plumbing
├── setup-host.sh               # this laptop: install/configure TFTP+NFS
├── setup-build-machine.sh      # build machine: cross-compiler + source trees
├── build-kernel.sh, build-uboot.sh, build-module.sh, build-overlay.sh
├── pull-build.sh                # fetch a build-machine build into linux/custom
├── make-image.sh                 # flashable SD/SSD image from a profile
├── eeprom-apply.sh, bootconf.txt  # EEPROM bootloader configuration
├── serial.sh, uboot-interrupt.py  # serial console, capture, scripted U-Boot interrupt
├── log-capture/                 # host-side WebSocket server that receives app JSON logs
├── scripts/
│   ├── common/                  # cross-profile helpers (verify, log-dashboard, backup/restore)
│   ├── linux/                   # Linux-profile-specific prep
│   ├── qnx/                     # QNX native + Hypervisor build/deploy scripts
│   ├── xen/                     # Xen dom0/domU build/deploy scripts
│   └── build-machine/           # scripts that only ever run on the build machine
├── kernel/*.config              # kernel config fragments merged by build-kernel.sh
├── examples/                    # hello (driver+overlay), misc-echo (char device), my-led-overlay
└── docs/                        # everything below lives here — see docs/00-index.md
```

## Script reference

| Script | Purpose |
|---|---|
| `rpi` | master CLI (Linux/host loop): status, build, pull, deploy, profile, module, overlay, reboot, ssh, term, log, uboot, eeprom, image, services |
| `rpi-ctl.sh` | **one-place control center** for the whole multi-OS project (host + build machine): bootstrap, build (kernel/U-Boot/QNX/Xen/custom apps), profile switch — interactive menu or subcommands; see `docs/10-control-center.md` |
| `switch-os.sh` | switch/inspect the Pi's active boot profile + service health + per-profile capture logs |
| `setup-host.sh` | install/configure TFTP + NFS (Arch, Debian/Ubuntu, Fedora) |
| `finalize-profile.sh` | make a profile (`prebuilt`/`custom`) NFS-root bootable |
| `use-profile.sh` | choose which profile the live TFTP root serves (optional per-serial dir) |
| `new-profile.sh` | clone a profile for another Pi |
| `scripts/common/verify.sh` | host-only smoke test: services + active profile's app-log freshness (also `rpi-ctl.sh verify`) |
| `scripts/common/log-dashboard.sh` | host-only live/one-shot aggregate view of every connected app's latest sample (also `rpi-ctl.sh dashboard`) |
| `scripts/common/backup-profile.sh`, `restore-profile.sh` | snapshot/restore a `/srv/rpi4/<profile>` to/from a tarball (also `rpi-ctl.sh backup`/`restore`) |
| `setup-build-machine.sh`, `build-kernel.sh`, `pull-build.sh` | kernel build machine setup, build, fetch into `custom` |
| `build-module.sh`, `build-overlay.sh` | out-of-tree modules, device-tree overlays |
| `build-uboot.sh` | build U-Boot (`u-boot/netboot.{config,env}`) |
| `serial.sh`, `uboot-interrupt.py` | serial console, capture, scripted U-Boot interrupt |
| `eeprom-apply.sh`, `bootconf.txt` | EEPROM bootloader configuration |
| `make-image.sh` | flashable SD/SSD image from a profile |
| `kernel/*.config` | kernel config fragments (merged by `build-kernel.sh` from `FRAGDIR`) |
| `examples/` | `hello` (driver + overlay), `misc-echo` (char device), `my-led-overlay` |

## Related documentation

- `docs/00-index.md` — full documentation index (history, boot mechanism,
  profile layout, per-OS deep-dive docs, second-Pi checklist).
- `docs/12-setup-and-bringup-guide.md` — the operator playbook; start here
  for day-to-day use.
- `docs/10-control-center.md` — `rpi-ctl.sh` reference (the alternative to
  typing individual scripts by hand).
- `../rpi4-custom-apps/README.md` — the C++/Rust "is it alive" sysinfo-poller
  apps that run on the Pi and stream JSON to `log-capture/server.py` here.
- `../rpi_docs/` — the original (pre-multi-OS) Linux-only netboot bring-up
  docs; `../rpi_docs/21-scripts.md` has an even lower-level script reference.
