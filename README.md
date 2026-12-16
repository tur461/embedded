# embedded

Raspberry Pi 4B (BCM2711) embedded/driver-development environment: a TFTP+NFS
netboot host (laptop), a cross-compile build machine (this checkout lives on
it), and multiple bootable OS profiles for the Pi — mainline Linux, QNX
(native + Hypervisor host), and Xen (dom0) — plus custom C++/Rust apps that
run on each and stream live telemetry back to the host over WebSocket.

This repo is the **build-machine-side** checkout (`~/works/embedded`). The
**host-machine-side** copy of `RPI/{rpi4-setup,rpi4-custom-apps,rpi_docs}` is
kept in sync via `RPI/rpi4-setup/scripts/common/sync-to-build-machine.sh`
(run from the host) — so this repo is always a mirror of the host's working
tree for those three directories, plus this machine's own kernel-build
scripts and out-of-tree module examples. It also carries a handful of
smaller, non-RPi embedded side-projects that live in the same host folder
(desktop config, ESP32 sketches, TP-Link router recovery notes — see
"Other host-synced projects" below); a separate, larger, privacy-sensitive
reverse-engineering project (Fujifilm camera control) from that same host
folder lives in its own private repo, `tur461/research`, instead of here.

Start here, then dive into whichever doc set below matches what you're
doing. **Nothing in this tree is undocumented** — every tracked file is
listed in the "Everything else" section at the bottom.

## Quick orientation

| If you want to... | Start at |
|---|---|
| Understand the whole project end to end, one command at a time | `RPI/rpi4-setup/rpi-ctl.sh` (run it — interactive menu) and `RPI/rpi4-setup/docs/10-control-center.md` |
| Set up a brand-new TFTP/NFS host machine | `RPI/rpi_docs/00-quickstart.md` → `02-host-tftp-nfs.md` |
| Set up a brand-new build machine (this machine, from scratch) | `RPI/rpi4-setup/scripts/build-machine/bootstrap.sh`, `RPI/rpi4-setup/setup-build-machine.sh` |
| Switch the Pi between Linux/QNX/Xen profiles | `RPI/rpi4-setup/switch-os.sh` (or `rpi-ctl.sh switch ...`) |
| Understand how netboot actually works on this board | `RPI/rpi4-setup/docs/02-boot-mechanism.md`, `RPI/rpi_docs/04-netboot-bringup.md` |
| Write a Linux driver / device-tree overlay | `RPI/rpi_docs/08-driver-dtb-loop.md`, `09-writing-drivers.md`, `10-device-tree.md` |
| Work on QNX native or the QNX Hypervisor | `RPI/rpi4-setup/docs/04-qnx-native.md`, `06-qnx-hypervisor.md` |
| Work on Xen dom0 | `RPI/rpi4-setup/docs/05-xen-dom0.md` |
| Work on a Xen domU guest | `RPI/rpi4-setup/docs/09-xen-domu-guest1.md` |
| Troubleshoot something that's broken | `RPI/rpi_docs/19-troubleshooting.md` |
| Look up a command or script you half-remember | `RPI/rpi_docs/20-command-reference.md`, `21-scripts.md` |
| Build a hardware project on top of this (GPIO/I2C/CAN/radio/...) | `RPI/rpi_docs/projects/README.md` |

## Repo layout

```
embedded/
├── RPI/                        synced from the host machine (see note above)
│   ├── rpi4-setup/             host + build-machine scripts, docs, control center
│   ├── rpi4-custom-apps/       C++/Rust sysinfo-poller apps (QNX + Xen/Linux)
│   └── rpi_docs/               original Linux netboot bring-up docs + hardware-project guides
├── desktop/                    Hyprland/Sway/waybar dotfiles (this laptop's desktop setup)
├── esp/, esp_project/          small ESP32 sketches (power-control, an .ino example)
├── tplink/                     TP-Link router recovery notes (TFTP, UART, SPI flash, JTAG)
├── rpi_prog.md, kitty.md,      misc top-level notes (RPi4 progress log, kitty keymaps,
│   tips_and_tricks.md           general sysadmin tips)
├── build-kernel.sh             build the mainline Pi kernel (linux/custom profile)
├── build-dom0-kernel.sh        build the Xen dom0 kernel (out-of-tree, O=rpi-linux-xen-dom0-build)
├── kernel-fragments/           kernel .config fragments (xen-dom0.config)
├── kernel-fragments-domu-guest1/  kernel .config fragment for the guest1 Xen domU guest (built via build-kernel.sh,
│                                  reusing the shared rpi-linux tree, LOCALVER=-xen-domu-guest1)
├── modules/, hello/            out-of-tree kernel module example sources (driver dev loop)
└── .gitignore                 excludes vendor clones + build outputs (see below)
```

Not tracked in git (see `.gitignore`) because they're large and
100%-reproducible from the scripts above: `rpi-linux/` and
`rpi-linux-xen-dom0-build/` (full upstream kernel source clones/build
trees), `out/` and `out-xen-dom0/` (kernel build outputs), Rust `target/`
dirs, the `log-capture` Python venv, kbuild's generated module artifacts
(`*.ko`/`*.o`/`*.cmd`/`Module.symvers`), and the compiled custom-app
binaries. Rebuild any of it with `RPI/rpi4-setup/rpi-ctl.sh build ...` or
the bootstrap script.

Also present on disk but gitignored: `host-vendor-clones/` — a second,
host-side-only pair of vendor clones (Linux `rpi-6.12.y`, U-Boot `v2026.10`)
mirrored here from the host laptop for safekeeping; see its own
`README.md` for re-clone commands. Two sibling, non-git directories also
exist alongside `~/works/embedded/` on this machine:
`~/works/research/` (the separate private `tur461/research` repo — source
for the fuji camera-research project) and `~/works/research-data/`
(untracked large/sensitive research material — decompiled vendor app,
third-party tools, firmware dumps, and a smartcard/GSM research project
with its own nested git history).

## `RPI/rpi4-setup/` — docs (`docs/00-index.md` is the index for this set)

| Doc | Covers |
|---|---|
| [`docs/00-index.md`](RPI/rpi4-setup/docs/00-index.md) | RPi4 multi-OS netboot — documentation index (read this first for this doc set) |
| [`docs/01-history.md`](RPI/rpi4-setup/docs/01-history.md) | History — chronological narrative of how this whole multi-OS setup came together |
| [`docs/02-boot-mechanism.md`](RPI/rpi4-setup/docs/02-boot-mechanism.md) | Boot mechanism — how this Pi actually boots (firmware-TFTP-into-RAM trick, U-Boot env vars, why U-Boot's own TFTP is unreliable here) |
| [`docs/03-profiles.md`](RPI/rpi4-setup/docs/03-profiles.md) | Profiles — the `linux/qnx/xen` profile layout under `/srv/rpi4/`, `use-profile.sh`, `/etc/exports`, NFS storage mounts |
| [`docs/04-qnx-native.md`](RPI/rpi4-setup/docs/04-qnx-native.md) | QNX native — IFS build process, custom app wiring, status (hardware-verified, working) |
| [`docs/05-xen-dom0.md`](RPI/rpi4-setup/docs/05-xen-dom0.md) | Xen dom0 — build/boot flow, the U-Boot `fdt set` crash bug and its fix, status (hardware-verified, working) |
| [`docs/06-qnx-hypervisor.md`](RPI/rpi4-setup/docs/06-qnx-hypervisor.md) | QNX Hypervisor — host (SD-card boot) + guest VM, fully working and hardware-verified; entitlement fix, size-triggered netboot regression writeup, SD-boot migration, guest BSP build, `qvm @file` syntax gotcha |
| [`docs/07-custom-apps.md`](RPI/rpi4-setup/docs/07-custom-apps.md) | Custom apps + log capture — the C++/Rust sysinfo-poller apps, WebSocket log-capture mechanism |
| [`docs/08-switch-helper.md`](RPI/rpi4-setup/docs/08-switch-helper.md) | OS-switch helper app — original design notes (superseded/implemented by `switch-os.sh`, see below) |
| [`docs/09-xen-domu-guest1.md`](RPI/rpi4-setup/docs/09-xen-domu-guest1.md) | Xen domU guest ("guest1") — kernel/rootfs build, `xl` config, dom0 bridging script, `xl`/`xenstore` toolstack install into dom0; software-complete, hardware boot pending |
| [`docs/10-control-center.md`](RPI/rpi4-setup/docs/10-control-center.md) | Control center (`rpi-ctl.sh`) — the single entry point for bootstrap + every build + profile switching, across both machines |
| [`docs/11-second-pi.md`](RPI/rpi4-setup/docs/11-second-pi.md) | Checklist for adding a second physical Pi across all profiles (Linux/QNX/Xen); what's verified vs. still untested |
| [`docs/support/qnx-hypervisor-8.0-broken-artifact.md`](RPI/rpi4-setup/docs/support/qnx-hypervisor-8.0-broken-artifact.md) | **Resolved/superseded** — original (incorrect) "broken CDN artifact" diagnosis; real cause was a per-myQNX-account entitlement gap, fixed by switching accounts (see `06-qnx-hypervisor.md`) |

### `RPI/rpi4-setup/` — scripts

| Script | Purpose |
|---|---|
| [`rpi-ctl.sh`](RPI/rpi4-setup/rpi-ctl.sh) | **one-place control center**: bootstrap, build (kernel/U-Boot/QNX/Xen/custom apps), profile switch — interactive menu or subcommands |
| [`rpi`](RPI/rpi4-setup/rpi) | master CLI for the Linux/host dev loop: status, build, pull, deploy, profile, module, overlay, reboot, ssh, term, log, uboot, eeprom, image, services |
| [`switch-os.sh`](RPI/rpi4-setup/switch-os.sh) | switch/inspect the Pi's active boot profile + service health + per-profile capture logs |
| [`setup-host.sh`](RPI/rpi4-setup/setup-host.sh) | install/configure TFTP + NFS on the host (Arch, Debian/Ubuntu, Fedora) |
| [`setup-build-machine.sh`](RPI/rpi4-setup/setup-build-machine.sh) | original (kernel-only) build-machine bootstrap — superseded by `scripts/build-machine/bootstrap.sh` below for the full multi-OS setup |
| [`finalize-profile.sh`](RPI/rpi4-setup/finalize-profile.sh) | make a profile (`prebuilt`/`custom`) NFS-root bootable |
| [`use-profile.sh`](RPI/rpi4-setup/use-profile.sh) | low-level: choose which profile the live TFTP root serves (optional per-serial dir) |
| [`new-profile.sh`](RPI/rpi4-setup/new-profile.sh) | clone a profile for another Pi (Linux only so far — see `docs/11-second-pi.md`) |
| [`scripts/common/verify.sh`](RPI/rpi4-setup/scripts/common/verify.sh) | host-only smoke test: service health + active profile's app-log freshness (also `rpi-ctl.sh verify`) |
| [`scripts/common/log-dashboard.sh`](RPI/rpi4-setup/scripts/common/log-dashboard.sh) | host-only live/one-shot aggregate view of every connected app's latest sample (also `rpi-ctl.sh dashboard`) |
| [`scripts/common/backup-profile.sh`](RPI/rpi4-setup/scripts/common/backup-profile.sh), [`restore-profile.sh`](RPI/rpi4-setup/scripts/common/restore-profile.sh) | snapshot/restore a `/srv/rpi4/<profile>` to/from a tarball, optionally `tftp`-only or under a different profile name (also `rpi-ctl.sh backup`/`restore`) |
| [`build-kernel.sh`](RPI/rpi4-setup/build-kernel.sh), [`pull-build.sh`](RPI/rpi4-setup/pull-build.sh) | kernel build (on the build machine) + fetch into the `custom` profile (on the host) |
| [`build-module.sh`](RPI/rpi4-setup/build-module.sh), [`build-overlay.sh`](RPI/rpi4-setup/build-overlay.sh) | out-of-tree kernel modules, device-tree overlays |
| [`build-uboot.sh`](RPI/rpi4-setup/build-uboot.sh) | build U-Boot (`u-boot/netboot.{config,env}`) |
| [`serial.sh`](RPI/rpi4-setup/serial.sh), [`uboot-interrupt.py`](RPI/rpi4-setup/uboot-interrupt.py) | serial console, capture, scripted U-Boot interrupt |
| [`eeprom-apply.sh`](RPI/rpi4-setup/eeprom-apply.sh), [`bootconf.txt`](RPI/rpi4-setup/bootconf.txt) | EEPROM bootloader configuration |
| [`make-image.sh`](RPI/rpi4-setup/make-image.sh) | flashable SD/SSD image from a profile |
| [`pi-install-tools.sh`](RPI/rpi4-setup/pi-install-tools.sh) | install hardware-project tool groups onto the Pi itself (gpio/debug/storage/net/radio/media/iot/mcu/hack) |
| [`run-baremetal.sh`](RPI/rpi4-setup/run-baremetal.sh) | boot a bare-metal image via TFTP+U-Boot and show its UART output |
| [`kernel/*.config`](RPI/rpi4-setup/kernel/) | kernel config fragments (`10-debug.config`, `20-my-features.config`), merged by `build-kernel.sh` |
| [`u-boot/netboot.{config,env}`](RPI/rpi4-setup/u-boot/) | U-Boot build config + the `netboot`/`qnxboot`/`xenboot` env-var script |
| [`log-capture/server.py`](RPI/rpi4-setup/log-capture/server.py), [`rpi-log-capture.service`](RPI/rpi4-setup/log-capture/rpi-log-capture.service) | WebSocket log-capture server (host side) that all custom apps stream to |
| [`examples/baremetal-hello/`](RPI/rpi4-setup/examples/baremetal-hello/) | minimal bare-metal "hello" (no OS) — `main.c`/`start.S`/`link.ld`, prebuilt `kernel8.{bin,elf}` |
| [`examples/hello/`](RPI/rpi4-setup/examples/hello/) | example kernel module + matching device-tree overlay |
| [`examples/misc-echo/`](RPI/rpi4-setup/examples/misc-echo/) | example misc-class char device driver |
| [`examples/my-led-overlay/`](RPI/rpi4-setup/examples/my-led-overlay/) | example standalone device-tree overlay |

### `RPI/rpi4-setup/scripts/` — organized by scope

| Script | Purpose |
|---|---|
| [`scripts/common/sync-to-build-machine.sh`](RPI/rpi4-setup/scripts/common/sync-to-build-machine.sh) | mirrors `rpi4-setup`/`rpi4-custom-apps`/`rpi_docs` from the host into this repo's `RPI/` |
| [`scripts/common/overlays/ostype-{linux,qnx,xen}.dts`](RPI/rpi4-setup/scripts/common/overlays/) | per-profile overlays that set the `/chosen/ostype` FDT property U-Boot reads to pick its boot path |
| [`scripts/build-machine/bootstrap.sh`](RPI/rpi4-setup/scripts/build-machine/bootstrap.sh) | **full** from-scratch build-machine setup: kernel/U-Boot/Xen apt deps, Rust cross toolchain, clones `rpi-linux`+`xen` sources |
| [`scripts/build-machine/env.sh`](RPI/rpi4-setup/scripts/build-machine/env.sh) | shared path config (`WORK`, `QNX_SDP`, `XEN_SRC`, ...) sourced by the other build-machine scripts |
| [`scripts/build-machine/build-custom-apps.sh`](RPI/rpi4-setup/scripts/build-machine/build-custom-apps.sh) | builds all 4 custom-app binaries (C++/Rust × QNX/Linux targets) |
| [`scripts/qnx/build-ifs.sh`](RPI/rpi4-setup/scripts/qnx/build-ifs.sh) | builds a QNX IFS image (`native`/`hypervisor` host) via `mkifs` |
| [`scripts/qnx/build-hypervisor-guest-ifs.sh`](RPI/rpi4-setup/scripts/qnx/build-hypervisor-guest-ifs.sh) | builds a QNX Hypervisor **guest** IFS (`qnx800-guest-1.ifs`) from the separate Hypervisor Guest ARM BSP |
| [`scripts/qnx/deploy-hypervisor-sdboot.sh`](RPI/rpi4-setup/scripts/qnx/deploy-hypervisor-sdboot.sh) | host-side: stages the Hypervisor host image + firmware + `config.txt` for direct SD-card boot (this profile does not netboot) |
| [`scripts/xen/build-xen.sh`](RPI/rpi4-setup/scripts/xen/build-xen.sh) | builds the Xen hypervisor binary from source |
| [`scripts/xen/build-dom0-kernel.sh`](RPI/rpi4-setup/scripts/xen/build-dom0-kernel.sh) | builds the dom0 Linux kernel out-of-tree |
| [`scripts/xen/build-dom0-dtb.sh`](RPI/rpi4-setup/scripts/xen/build-dom0-dtb.sh) | bakes Xen's required `/chosen` properties into the dom0 device tree at build time |
| [`scripts/xen/build-dom0-blob.sh`](RPI/rpi4-setup/scripts/xen/build-dom0-blob.sh) | concatenates the Xen binary + dom0 kernel into one preloadable TFTP blob |
| [`scripts/xen/xen-dom0.config`](RPI/rpi4-setup/scripts/xen/xen-dom0.config) | kernel config fragment enabling `CONFIG_XEN`/`CONFIG_XEN_DOM0`/etc. |
| [`scripts/xen/guest1.cfg`](RPI/rpi4-setup/scripts/xen/guest1.cfg) | `xl` domain config for the `guest1` domU guest (RAM/vCPU/vif/NFS-root cmdline) |
| [`scripts/xen/setup-guest-net-and-launch.sh`](RPI/rpi4-setup/scripts/xen/setup-guest-net-and-launch.sh) | dom0-side: creates `xenbr0`, enslaves `eth0`, migrates dom0's IP, then `xl create`s a guest — run this *inside* dom0 once it's booted |

## `RPI/rpi4-custom-apps/` — the C++/Rust sysinfo-poller apps

Periodic system-info pollers, one C++ and one Rust implementation per OS
family, each streaming JSON over WebSocket to the host's
`rpi-log-capture.service`. Documented in
[`RPI/rpi4-setup/docs/07-custom-apps.md`](RPI/rpi4-setup/docs/07-custom-apps.md)
and in this directory's own
[`README.md`](RPI/rpi4-custom-apps/README.md) (wire protocol, build/deploy
flow).

| Path | Purpose |
|---|---|
| [`common/`](RPI/rpi4-custom-apps/common/) | shared C implementation: `ws_client.{c,h}` (WebSocket client), `sysinfo_qnx.{c,h}` (QNX system-info helpers) |
| [`cpp/qnx/`](RPI/rpi4-custom-apps/cpp/qnx/) | C++ sysinfo-poller for QNX native/Hypervisor (built with `q++`/`qcc`) |
| [`cpp/linux/`](RPI/rpi4-custom-apps/cpp/linux/) | C++ sysinfo-poller for Xen dom0/plain Linux (cross-built with `aarch64-linux-gnu-g++`) |
| [`rust/sysinfo_poller_qnx/`](RPI/rpi4-custom-apps/rust/sysinfo_poller_qnx/) | Rust sysinfo-poller for QNX — reuses the C code above via FFI (tier-3 Rust target, built via `-Z build-std`) |
| [`rust/sysinfo_poller_linux/`](RPI/rpi4-custom-apps/rust/sysinfo_poller_linux/) | Rust sysinfo-poller for Xen dom0/Linux (pure Rust, `--target aarch64-unknown-linux-gnu`) |
| [`deploy/xen-dom0/`](RPI/rpi4-custom-apps/deploy/xen-dom0/) | systemd units (`sysinfo-poller-{cpp,rust}.service`) + `install.sh` for deploying into a dom0 rootfs |

## `RPI/rpi_docs/` — original Linux netboot bring-up docs (start at `README.md`)

| Doc | Covers |
|---|---|
| [`README.md`](RPI/rpi_docs/README.md) | Raspberry Pi 4B development environment — documentation hub (start here for this doc set) |
| [`00-quickstart.md`](RPI/rpi_docs/00-quickstart.md) | Quick start: the daily loop |
| [`01-network-and-hosts.md`](RPI/rpi_docs/01-network-and-hosts.md) | Network and hosts |
| [`02-host-tftp-nfs.md`](RPI/rpi_docs/02-host-tftp-nfs.md) | Laptop: TFTP + NFS server |
| [`03-pi-configuration.md`](RPI/rpi_docs/03-pi-configuration.md) | Pi configuration |
| [`04-netboot-bringup.md`](RPI/rpi_docs/04-netboot-bringup.md) | Network boot bring-up |
| [`05-build-and-deploy.md`](RPI/rpi_docs/05-build-and-deploy.md) | Build on the build machine, deploy via the laptop |
| [`06-serial-console.md`](RPI/rpi_docs/06-serial-console.md) | Serial console (UART debug) |
| [`07-uboot.md`](RPI/rpi_docs/07-uboot.md) | U-Boot (serial messages + interruptible autoboot) |
| [`08-driver-dtb-loop.md`](RPI/rpi_docs/08-driver-dtb-loop.md) | Driver and DTB dev loop |
| [`09-writing-drivers.md`](RPI/rpi_docs/09-writing-drivers.md) | Writing your own drivers |
| [`10-device-tree.md`](RPI/rpi_docs/10-device-tree.md) | Device tree: modify DTBs, write overlays, include your own hardware |
| [`11-kernel-customization.md`](RPI/rpi_docs/11-kernel-customization.md) | Modifying the kernel |
| [`12-uboot-serial.md`](RPI/rpi_docs/12-uboot-serial.md) | U-Boot over the TTL adapter: every way in, and what to do there |
| [`13-uboot-modify.md`](RPI/rpi_docs/13-uboot-modify.md) | Modifying and rebuilding U-Boot |
| [`14-eeprom-ipl-firmware.md`](RPI/rpi_docs/14-eeprom-ipl-firmware.md) | EEPROM bootloader, IPL stages and firmware (the "ROM" layer) |
| [`15-images-and-flashing.md`](RPI/rpi_docs/15-images-and-flashing.md) | Images and flashing: SD card, USB SSD, NVMe-in-USB |
| [`16-new-setup-and-new-pis.md`](RPI/rpi_docs/16-new-setup-and-new-pis.md) | Setting up from zero, and adding more Pis |
| [`17-other-server.md`](RPI/rpi_docs/17-other-server.md) | Running the TFTP/NFS side on another server |
| [`18-optimisation.md`](RPI/rpi_docs/18-optimisation.md) | Optimisation: boot time, NFS, builds, runtime |
| [`19-troubleshooting.md`](RPI/rpi_docs/19-troubleshooting.md) | Troubleshooting: symptom → cause → fix |
| [`20-command-reference.md`](RPI/rpi_docs/20-command-reference.md) | Command reference (everything used in this project) |
| [`21-scripts.md`](RPI/rpi_docs/21-scripts.md) | Script reference |
| [`22-laptop-desktop.md`](RPI/rpi_docs/22-laptop-desktop.md) | The laptop desktop (Sway, Hyprland, Waybar, menu, dock) — unrelated to the Pi itself, documents the host laptop's own desktop setup |

### `RPI/rpi_docs/projects/` — hardware project guides (start at `README.md`)

| Doc | Covers |
|---|---|
| [`README.md`](RPI/rpi_docs/projects/README.md) | Hardware projects: using everything on the Raspberry Pi 4B (index for this subset) |
| [`01-gpio-and-pins.md`](RPI/rpi_docs/projects/01-gpio-and-pins.md) | GPIO and pins |
| [`02-i2c-spi-uart-1wire.md`](RPI/rpi_docs/projects/02-i2c-spi-uart-1wire.md) | I²C, SPI, UART and 1-Wire |
| [`03-can-rs485-industrial.md`](RPI/rpi_docs/projects/03-can-rs485-industrial.md) | CAN, RS-485 and industrial buses |
| [`04-pwm-clocks-timers-dma.md`](RPI/rpi_docs/projects/04-pwm-clocks-timers-dma.md) | PWM, clocks, timers and DMA |
| [`05-logic-analyser-and-protocols.md`](RPI/rpi_docs/projects/05-logic-analyser-and-protocols.md) | Logic analyser and protocol engineering |
| [`06-radio-rf.md`](RPI/rpi_docs/projects/06-radio-rf.md) | Radio and RF projects |
| [`07-storage-and-pcie.md`](RPI/rpi_docs/projects/07-storage-and-pcie.md) | Storage and PCIe |
| [`08-networking-usb-gadget-ptp.md`](RPI/rpi_docs/projects/08-networking-usb-gadget-ptp.md) | Networking, USB gadget and time sync |
| [`09-gpu-video-camera-display-audio.md`](RPI/rpi_docs/projects/09-gpu-video-camera-display-audio.md) | GPU, video, camera, display and audio |
| [`10-bare-metal.md`](RPI/rpi_docs/projects/10-bare-metal.md) | Bare-metal programming (no Linux) |
| [`11-esp-pico-and-pi-to-pi.md`](RPI/rpi_docs/projects/11-esp-pico-and-pi-to-pi.md) | ESP32, Pico and Raspberry Pi ↔ Raspberry Pi |
| [`12-sensors-actuators-automation.md`](RPI/rpi_docs/projects/12-sensors-actuators-automation.md) | Sensors, actuators and automation |
| [`13-debugging-jtag-qemu-tracing.md`](RPI/rpi_docs/projects/13-debugging-jtag-qemu-tracing.md) | Debugging: JTAG, kgdb, QEMU, tracing |
| [`14-firmware-thermal-power-otp.md`](RPI/rpi_docs/projects/14-firmware-thermal-power-otp.md) | Firmware, thermal, power, watchdog, OTP, secure boot |
| [`15-unconventional-hardware.md`](RPI/rpi_docs/projects/15-unconventional-hardware.md) | Unconventional uses of the Pi's built-in hardware |

## Other host-synced projects (not RPi4, but live in the same host folder)

| Path | What it is |
|---|---|
| [`desktop/`](desktop/) | Hyprland/Sway/waybar/fuzzel dotfiles and `install.sh` for this laptop's desktop environment — unrelated to embedded dev, just kept alongside it since it lives in the same host folder |
| [`esp/PwrCtrl/`](esp/PwrCtrl/) | ESP32 power-control sketch (`power.cpp`) |
| [`esp_project/`](esp_project/) | A standalone ESP32 Arduino sketch (`esp_project.ino`) |
| [`tplink/`](tplink/) | TP-Link router hardware-recovery notes: TFTP recovery, UART console, SPI flash dump, JTAG, firmware analysis — same style of hands-on hardware doc as `RPI/rpi_docs/projects/`, just for a different board |
| [`rpi_prog.md`](rpi_prog.md) | Running RPi4 dev progress log/checklist (what's done, what's next) — predates and overlaps with the fuller `RPI/rpi4-setup/docs/` set |
| [`kitty.md`](kitty.md) | Kitty terminal keymap reference for this machine |
| [`tips_and_tricks.md`](tips_and_tricks.md) | General sysadmin/Linux troubleshooting notes gathered while working on this project (e.g. PAM/sudo recovery) |

Not in *this* git repo (unrelated to RPi4/embedded work, or not appropriate
to publish): a larger Fujifilm-camera PTP reverse-engineering project —
source-only-imported into the separate private repo `tur461/research`
(`research/fuji/`); a smartcard/GSM research project with its own nested
git repos; and the fuji project's decompiled vendor app, third-party
decompiler, and raw firmware dumps. All of these are still mirrored as
plain files on this machine (see "Not tracked in git" above for exactly
where) so nothing from the host is actually lost — they're just kept out
of git history.

## This repo's own root-level files (build-machine specifics, not synced from the host)

| Path | Purpose |
|---|---|
| [`build-kernel.sh`](build-kernel.sh) | builds the mainline Pi kernel for the `linux/custom` profile (run here, pulled to the host by `RPI/rpi4-setup/pull-build.sh`) |
| [`build-dom0-kernel.sh`](build-dom0-kernel.sh) | builds the Xen dom0 Linux kernel out-of-tree (`O=rpi-linux-xen-dom0-build`, never touches the `linux/custom` build) |
| [`kernel-fragments/xen-dom0.config`](kernel-fragments/xen-dom0.config) | kernel config fragment enabling Xen dom0 support (`CONFIG_XEN`, `CONFIG_XEN_DOM0`, `CONFIG_XEN_PRIVILEGED_GUEST`, `CONFIG_HVC_XEN`, `CONFIG_SWIOTLB_XEN`) |
| [`kernel-fragments-domu-guest1/xen-domu-guest.config`](kernel-fragments-domu-guest1/xen-domu-guest.config) | kernel config fragment for the guest1 domU guest (`CONFIG_XEN`, `CONFIG_XEN_PVHVM`, frontend drivers, `CONFIG_HVC_XEN`/`HVC_XEN_FRONTEND`; built via `build-kernel.sh` with `LOCALVER=-xen-domu-guest1`, reusing the shared `rpi-linux` tree used by `linux/custom`) |
| [`modules/hello/`](modules/hello/), [`hello/`](hello/) | out-of-tree kernel module example (driver + matching overlay) built/tested during the driver-dev loop — two copies from different points in that loop, both kept |
| [`modules/misc-echo/`](modules/misc-echo/) | out-of-tree misc-class char-device driver example |
| [`.gitignore`](.gitignore) | excludes vendor kernel clones, build outputs, Rust `target/` dirs, the log-capture venv, kbuild module artifacts, and compiled custom-app binaries (see "Repo layout" above) |

## Status summary (as of this writing)

- **Linux netboot**: working (the original, longest-standing baseline).
- **QNX native**: hardware-verified, fully working, apps autostart and log to the host.
- **Xen dom0**: hardware-verified, fully working, apps autostart and log to the host.
- **QNX Hypervisor**: fully working, hardware-verified end to end — host boots (EL1-host
  mode) from an SD card (not netboot, due to a size-triggered networking regression on the
  netboot path — see the doc), and a QNX guest VM boots cleanly under it via `qvm`. See
  [`RPI/rpi4-setup/docs/06-qnx-hypervisor.md`](RPI/rpi4-setup/docs/06-qnx-hypervisor.md) for
  the full reproduction steps, the entitlement fix, and remaining nice-to-haves (guest
  networking/disk, SD-flash automation).
