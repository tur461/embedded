# Raspberry Pi 4B development environment: documentation hub

<!-- nav --> 🏠 [Project home](../../README.md) · 📁 [Multi-OS docs (QNX/Xen)](../rpi4-setup/docs/00-index.md)


Develop **drivers, device trees, kernels, U-Boot and bootloader settings** for a Raspberry Pi 4B without ever
touching an SD card: the Pi boots over the network from this laptop, heavy builds run on a faster machine,
and a serial (TTL) adapter gives you the console and the U-Boot prompt.

> **Scope of this doc set:** this is the original, Linux-focused guide (drivers, DTBs, kernel, U-Boot,
> EEPROM, hardware projects). The Pi also boots **QNX native/Hypervisor** and **Xen dom0** side by side
> with Linux as alternate profiles, with a single control-center CLI tying the whole multi-OS setup
> together — that side of the project is documented separately in
> [`../rpi4-setup/docs/00-index.md`](../rpi4-setup/docs/00-index.md) (start there for QNX/Xen; start
> **here** for Linux driver/DTB/kernel work). Everything is cross-linked from the top-level
> [project README](../../README.md).

```
 build machine  192.168.0.8            laptop  192.168.0.5                       Raspberry Pi 4B  192.168.0.10
 ┌────────────────────────┐  rsync   ┌───────────────────────────────┐  TFTP   ┌──────────────────────────────┐
 │ rpi-linux (kernel src) │ ───────► │ /srv/rpi4/linux/custom/{tftp,rootfs}│ ──────► │ ROM → EEPROM → start4.elf    │
 │ cross compiler (arm64) │ pull-    │ /srv/rpi4/linux/prebuilt/...        │  NFS    │   → U-Boot → Linux kernel    │
 │ out-of-tree modules    │ build.sh │ live TFTP root: /srv/rpi4/tftp│ ◄─────► │   → root fs mounted over NFS │
 └────────────────────────┘          └───────────────▲───────────────┘         └──────────────┬───────────────┘
                                                     │ USB-serial (FT232, /dev/ttyUSB0)       │ UART pins 8 / 10
                                                     └────────────────────────────────────────┘
```
The same laptop/build-machine/Pi triangle also serves `qnx/native`, `qnx/hypervisor` and `xen/dom0` as
sibling profiles under `/srv/rpi4/` (see "Project layout" below and
[`../rpi4-setup/docs/03-profiles.md`](../rpi4-setup/docs/03-profiles.md)) — this diagram only draws the
Linux path since that's this doc set's scope.

Everything **Linux-specific** is driven by one command, `rpi` (see [21-scripts](21-scripts.md)); the
commands behind it are all listed in [20-command-reference](20-command-reference.md). The **whole
multi-OS project** (Linux + QNX + Xen, both machines, profile switching) has its own single entry point,
[`rpi-ctl.sh`](../rpi4-setup/rpi-ctl.sh) — see
[`../rpi4-setup/docs/10-control-center.md`](../rpi4-setup/docs/10-control-center.md).

## Start here

| You want to… | Read |
|---|---|
| Do the daily loop (build, deploy, test) right now | [00-quickstart](00-quickstart.md) |
| Understand what is installed where, and why | [01](01-network-and-hosts.md) → [02](02-host-tftp-nfs.md) → [03](03-pi-configuration.md) → [04](04-netboot-bringup.md) |
| Fix something that broke | [19-troubleshooting](19-troubleshooting.md) |
| Look up a command | [20-command-reference](20-command-reference.md) |

## Guides by task

| Task | Guide |
|---|---|
| Write a **kernel driver** (module, char device, platform/DT, GPIO, I²C, in-tree) | [09-writing-drivers](09-writing-drivers.md), walkthrough [08](08-driver-dtb-loop.md) |
| Modify **device-tree files** (base DTB, overlays, parameters, your own nodes) | [10-device-tree](10-device-tree.md) |
| **Modify the kernel** (config, patches, your code in-tree, updating, rollbacks) | [11-kernel-customization](11-kernel-customization.md), build details [05](05-build-and-deploy.md) |
| Use **U-Boot over the TTL adapter** (every method), boot scripts, load files | [12-uboot-serial](12-uboot-serial.md), background [07](07-uboot.md), wiring [06](06-serial-console.md) |
| **Modify and rebuild U-Boot**, add commands, change the boot flow | [13-uboot-modify](13-uboot-modify.md) |
| **EEPROM bootloader (IPL), firmware (`start4.elf`), ROM**: modify and flash | [14-eeprom-ipl-firmware](14-eeprom-ipl-firmware.md) |
| **Flash custom images** (with all your changes) to SD card / SSD / USB | [15-images-and-flashing](15-images-and-flashing.md) |
| Set up **everything from zero** / on **new Pis** | [16-new-setup-and-new-pis](16-new-setup-and-new-pis.md) |
| Use **another server** for TFTP/NFS | [17-other-server](17-other-server.md) |
| **Optimise** boot time, NFS, builds, runtime | [18-optimisation](18-optimisation.md) |
| **Advanced hardware projects** (GPIO, I²C/SPI/CAN, radio, logic analyser, DMA, GPU, bare metal, ESP/Pico, JTAG, unconventional hardware…) | [projects/README](projects/README.md) (15 guides) |
| This laptop's **desktop** (sway/Hyprland, menu, dock, animations) | [22-laptop-desktop](22-laptop-desktop.md), keys for kitty in `../kitty.md` |
| Boot the Pi into **QNX native, QNX Hypervisor or Xen dom0** instead of Linux, switch between profiles, or build/run the custom C++/Rust apps that log to this host | [`../rpi4-setup/docs/00-index.md`](../rpi4-setup/docs/00-index.md) (separate doc set) |

## Status legend used in the guides
- ✅ **Verified here**: run on this hardware during setup.
- 🧪 **Written from the documented behaviour, not run here** (flagged where it matters). Try it with a recovery path ready (an SD card with Raspberry Pi OS, and the serial console).

## Every file in this doc set, at a glance
| # | File | One-line scope |
|---|---|---|
| 00 | [00-quickstart](00-quickstart.md) | the daily build → deploy → test loop |
| 01 | [01-network-and-hosts](01-network-and-hosts.md) | fixed IPs, `~/.ssh/config`, hostnames |
| 02 | [02-host-tftp-nfs](02-host-tftp-nfs.md) | manual TFTP/NFS install (what `setup-host.sh` automates) |
| 03 | [03-pi-configuration](03-pi-configuration.md) | `config.txt`/`cmdline.txt`, profile contents |
| 04 | [04-netboot-bringup](04-netboot-bringup.md) | first boot over the network, end to end |
| 05 | [05-build-and-deploy](05-build-and-deploy.md) | kernel build machine + the deploy loop |
| 06 | [06-serial-console](06-serial-console.md) | UART wiring + adapter setup |
| 07 | [07-uboot](07-uboot.md) | how U-Boot fits into this project's boot chain |
| 08 | [08-driver-dtb-loop](08-driver-dtb-loop.md) | module+overlay dev loop walkthrough |
| 09 | [09-writing-drivers](09-writing-drivers.md) | kernel module/driver how-to |
| 10 | [10-device-tree](10-device-tree.md) | DTB/overlay editing reference |
| 11 | [11-kernel-customization](11-kernel-customization.md) | config fragments, patches, rebuilds |
| 12 | [12-uboot-serial](12-uboot-serial.md) | every way to drive U-Boot over serial |
| 13 | [13-uboot-modify](13-uboot-modify.md) | rebuilding U-Boot, adding commands |
| 14 | [14-eeprom-ipl-firmware](14-eeprom-ipl-firmware.md) | EEPROM/bootloader/firmware flashing |
| 15 | [15-images-and-flashing](15-images-and-flashing.md) | standalone SD/USB/NVMe images |
| 16 | [16-new-setup-and-new-pis](16-new-setup-and-new-pis.md) | bootstrapping from zero; adding Pis |
| 17 | [17-other-server](17-other-server.md) | moving/duplicating the TFTP/NFS host |
| 18 | [18-optimisation](18-optimisation.md) | boot time, NFS, build, runtime tuning |
| 19 | [19-troubleshooting](19-troubleshooting.md) | symptom → cause → fix lookup table |
| 20 | [20-command-reference](20-command-reference.md) | every command, by task area |
| 21 | [21-scripts](21-scripts.md) | every script, by "which do I reach for" |
| 22 | [22-laptop-desktop](22-laptop-desktop.md) | this laptop's Sway/Hyprland desktop |
| — | [projects/README](projects/README.md) | 15 advanced hardware-project guides |

## Project layout
```
embedded/
├── rpi_docs/            this documentation (Linux-focused; see projects/ for hardware guides)
├── rpi_prog.md          progress tracker
├── rpi4-setup/          multi-OS scripts + docs: rpi-ctl.sh, switch-os.sh, rpi,
│                        examples/, kernel/ config fragments, u-boot/ config,
│                        scripts/{build-machine,common,qnx,xen}/, docs/00-10
├── rpi4-custom-apps/    C++/Rust sysinfo-poller apps (QNX + Xen dom0), log-captured on this host
├── desktop/             backup of the laptop desktop config + install.sh
├── rpi-linux/           (kernel source: the real copy lives on the build machine)
├── u-boot/              U-Boot source tree (v2026.10), built on the laptop
└── kitty.md             terminal key cheat-sheet
/srv/rpi4/               (on the server) the boot trees, one subtree per OS profile:
├── linux/{prebuilt,custom}/{tftp,rootfs}   Raspberry Pi OS kernel (known-good / your changes)
├── qnx/{native,hypervisor}/{tftp,rootfs}   QNX native IFS / Hypervisor host IFS
├── xen/{dom0,domu}/{tftp,rootfs}           Xen hypervisor + dom0 Linux kernel
├── tftp/                live TFTP root — whichever profile's tftp/ was last copied here
│                        (`.profile` marker records which; see `use-profile.sh`/`switch-os.sh`)
└── downloads/           cached OS images (e.g. the Raspberry Pi OS Lite .img.xz)
```
See [`../rpi4-setup/docs/03-profiles.md`](../rpi4-setup/docs/03-profiles.md) for the full profile-layout
rationale, and the top-level [project README](../../README.md) for every doc/script in the whole repo.


## Conventions
- Laptop = the **server** (`192.168.0.5`). Build machine = `ssh build` (`192.168.0.8`). Pi = `ssh rpi4` (`192.168.0.10`).
- User on every machine: `tur461`. No passwords are written in these files; use your own.
- `prebuilt` profile = unmodified Raspberry Pi OS kernel (known-good fallback). `custom` = what you change.
