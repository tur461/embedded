# 21 Script reference

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

[20-command-reference](20-command-reference.md) lists every individual *command* used in this
project, organized by task. This page is the companion to it, organized the other way round: **by
script**, so you can answer "which file do I actually reach for?" and "what does it do under the
hood?" without first knowing the exact command. If you already know you want e.g. `rpi build`,
go to 20; if you're thinking "I need *something* to clone a profile for a second Pi" and don't
remember the name, scan this page's tables or the scenario picker just below.

All in `~/works/embedded/rpi4-setup/`. The `rpi` command is a symlink (`ln -s ~/works/embedded/rpi4-setup/rpi ~/.local/bin/rpi`). Status: ✅ run and verified here, 🧪 written but not run on real hardware.

## 0. Quick picker: "I want to… which script?"
| Scenario | Script / command |
|---|---|
| Stand up TFTP+NFS on a brand-new server | `setup-host.sh` |
| Turn a raw rootfs+tftp tree into a bootable netboot profile | `finalize-profile.sh` |
| Make the Pi boot a different profile (Linux/QNX/Xen) | `use-profile.sh` (low-level) or `switch-os.sh to <profile>` / `rpi-ctl.sh switch to <profile>` (profile-aware, shows status+logs) |
| Add a second/third Pi | `new-profile.sh` |
| Build the Linux kernel | `build-kernel.sh` (on the build machine) — or `rpi build` from the host |
| Fetch a finished kernel build onto the host | `pull-build.sh` — or `rpi pull --activate` |
| Build + deploy + reboot in one step | `rpi deploy` |
| Build/load/install an out-of-tree kernel module | `build-module.sh` — or `rpi module` |
| Compile and enable a device-tree overlay | `build-overlay.sh` — or `rpi overlay` |
| Build U-Boot itself | `build-uboot.sh` |
| Talk to the serial console / U-Boot prompt | `serial.sh`, `uboot-interrupt.py` — or `rpi term`/`rpi log`/`rpi uboot` |
| Change EEPROM bootloader settings | `eeprom-apply.sh` — or `rpi eeprom` |
| Boot a bare-metal AArch64 binary | `run-baremetal.sh` — or `rpi baremetal` |
| Turn a profile into a flashable SD/USB image | `make-image.sh` — or `rpi image` |
| Install hardware-project tool packages on a Pi | `pi-install-tools.sh` |
| Prepare a fresh Ubuntu box to cross-compile everything | `setup-build-machine.sh` (Linux-only) or `scripts/build-machine/bootstrap.sh` (full multi-OS: kernel+U-Boot+QNX+Xen+apps) |
| Build a QNX native or Hypervisor-host IFS | `scripts/qnx/build-ifs.sh native\|hypervisor` |
| Build a QNX Hypervisor **guest** IFS | `scripts/qnx/build-hypervisor-guest-ifs.sh` |
| Stage the QNX Hypervisor host image for SD-card boot | `scripts/qnx/deploy-hypervisor-sdboot.sh` |
| Wire up guest↔host networking under QNX Hypervisor | `scripts/qnx/hypervisor-enable-guest-net.sh` |
| Build the Xen hypervisor binary | `scripts/xen/build-xen.sh` |
| Build a Xen-dom0-capable Linux kernel | `scripts/xen/build-dom0-kernel.sh` |
| Bake Xen dom0 boot properties into a DTB | `scripts/xen/build-dom0-dtb.sh` |
| Combine Xen + dom0 kernel into one TFTP blob | `scripts/xen/build-dom0-blob.sh` |
| Launch a Xen domU guest from dom0 | `scripts/xen/setup-guest-net-and-launch.sh` |
| Build the C++/Rust sysinfo-poller custom apps | `scripts/build-machine/build-custom-apps.sh` |
| Smoke-test that a profile switch actually worked | `scripts/common/verify.sh` — or `rpi-ctl.sh verify` |
| Watch every connected custom app's live stats | `scripts/common/log-dashboard.sh` — or `rpi-ctl.sh dashboard` |
| Snapshot / restore a whole profile | `scripts/common/backup-profile.sh` / `restore-profile.sh` — or `rpi-ctl.sh backup`/`restore` |
| Mirror host scripts/docs onto the build machine | `scripts/common/sync-to-build-machine.sh` — or `rpi-ctl.sh sync` |
| One menu for literally everything above | `rpi-ctl.sh` (no args = interactive menu) |

## 1. Project tree
```
~/works/embedded/
├── rpi_docs/                 this documentation
├── rpi_prog.md               progress log
├── rpi4-setup/               scripts (this page)
│   ├── rpi                   master CLI (Linux dev loop: build/pull/deploy/module/overlay/serial/eeprom/image)
│   ├── rpi-ctl.sh             multi-OS control center CLI (bootstrap/build/switch/sync/verify/dashboard/backup/restore)
│   ├── switch-os.sh           profile-aware switch/status/logs wrapper around use-profile.sh
│   ├── setup-host.sh  finalize-profile.sh  use-profile.sh  new-profile.sh
│   ├── setup-build-machine.sh  build-kernel.sh  pull-build.sh
│   ├── build-module.sh  build-overlay.sh  build-uboot.sh
│   ├── serial.sh  uboot-interrupt.py  eeprom-apply.sh  make-image.sh  run-baremetal.sh  pi-install-tools.sh
│   ├── bootconf.txt          EEPROM config
│   ├── u-boot/               netboot.config (Kconfig fragment), netboot.env (env additions)
│   ├── kernel/               *.config fragments (10-debug, 20-my-features)
│   ├── scripts/
│   │   ├── common/           overlays/ostype-{linux,qnx,xen}.dts, verify.sh, log-dashboard.sh,
│   │   │                     backup-profile.sh, restore-profile.sh, sync-to-build-machine.sh
│   │   ├── qnx/               build-ifs.sh, build-hypervisor-guest-ifs.sh,
│   │   │                     deploy-hypervisor-sdboot.sh, hypervisor-enable-guest-net.sh
│   │   ├── xen/               build-xen.sh, build-dom0-{kernel,dtb,blob}.sh,
│   │   │                     setup-guest-net-and-launch.sh, guest1.cfg, xen-dom0.config
│   │   └── build-machine/     env.sh (shared config), bootstrap.sh, build-custom-apps.sh
│   └── examples/             hello (platform driver+overlay), misc-echo (char device), my-led-overlay, baremetal-hello
├── u-boot/                   U-Boot source (v2026.10)
├── rpi-linux/                (on build machine) kernel source, rpi-6.18.y
└── desktop/                  laptop desktop backup (22)
/srv/rpi4/{tftp,linux/{prebuilt,custom},qnx/{native,hypervisor},xen/{dom0,domu/guest1},downloads}
    live TFTP root, profiles (each: tftp/ + rootfs/, except xen/domu/guest1 which has boot/ +
    rootfs/), downloaded images. QNX and Xen profiles are staging skeletons only until you
    install a QNX SDP/BSP (qnx/*/README.md) or build Xen artifacts (xen/*/README.md) yourself.
    qnx/{native,hypervisor}/rootfs are bind-mounted from a dedicated /mnt/data partition
    (see /etc/fstab), separate from each other and from the root filesystem.
```

## 2. `rpi`: the CLI
| Command | Does |
|---|---|
| `rpi status` ✅ | live profile, Pi kernel/uptime, services, exports, build machine |
| `rpi build [make args]` ✅ | kernel build on the build machine (`rpi build menuconfig`, `rpi build dtbs`) |
| `rpi pull [--activate]` ✅ | fetch build into `linux/custom` profile; `--activate` makes it live |
| `rpi deploy` ✅ | build + pull --activate + reboot |
| `rpi profile <name> [serial]` ✅ | make a profile live |
| `rpi module <dir> [--push\|--load\|--install]` ✅ | out-of-tree module |
| `rpi overlay <dts> [--enable[=params]] [--apply]` ✅ | overlay compile/install |
| `rpi reboot` / `rpi poweroff` ✅ | via ssh to the Pi |
| `rpi ssh [cmd]`, `rpi dmesg [n]` ✅ | shell / last kernel messages |
| `rpi term`, `rpi log [sec] [file]` ✅ | serial console / capture |
| `rpi uboot [--cmd 'a;b'] [--then-terminal]` ✅ | interrupt U-Boot |
| `rpi eeprom [conf] [--no-reboot]` 🧪 | apply EEPROM config |
| `rpi image [args]` ✅ (file) | build flashable image |
| `rpi services` ✅ | restart TFTP/NFS and show exports |
Env: `PI_HOST` (rpi4), `BUILD_HOST` (build), `BUILD_DIR` (`~/works/embedded`).

## 3. Server and profile scripts
| Script | Usage | Notes |
|---|---|---|
| `setup-host.sh` ✅ Arch / 🧪 others | `sudo [PI_IP=…] [SUBNET=…] [BASE=/srv/rpi4] ./setup-host.sh` | installs TFTP/NFS, creates tree, exports, services; idempotent |
| `finalize-profile.sh` ✅ | `sudo PI_USER=… PI_PASS=… [PI_PUBKEY=…] [SERVER_IP PI_IP GW PI_HOST] ./finalize-profile.sh <profile>` | NFS cmdline (`rsize/wsize` 64k), `config.txt`, fstab, ssh key, user, hostname, masks `userconfig.service` |
| `use-profile.sh` ✅ | `sudo ./use-profile.sh <profile> [<8-hex-serial>]` | rsync profile tftp dir into live root (per-serial dir for multi-Pi) |
| `new-profile.sh` 🧪 | `sudo PI_USER=… PI_PASS=… ./new-profile.sh <name> <ip> [--from linux/custom] [--host h]` | clone rootfs + export |

### 3b. Multi-OS control center and host-ops tooling (beyond plain Linux)

This page covers the plain-Linux scripts in full; the scripts below extend the same
`/srv/rpi4/<profile>` layout to QNX native/Hypervisor and Xen dom0, and to host-ops tasks
(verification, backups, log aggregation) that work across *all* profiles, not just Linux. Full
reference: [`../rpi4-setup/docs/10-control-center.md`](../rpi4-setup/docs/10-control-center.md).

| Script | Usage | Notes |
|---|---|---|
| `rpi-ctl.sh` ✅ | `./rpi-ctl.sh` (menu) or `./rpi-ctl.sh <bootstrap\|build\|switch\|sync\|verify\|dashboard\|backup\|restore\|info>` | the single entry point for the whole project: role-detects host vs. build machine, proxies build actions over SSH, wraps every script on this page plus the QNX/Xen build scripts and everything below |
| `switch-os.sh` ✅ | `./switch-os.sh <list\|current\|to\|status\|logs>` | like `use-profile.sh` but profile-aware across Linux/QNX/Xen, plus service health + capture-log tailing (also `rpi-ctl.sh switch`) |
| `scripts/common/verify.sh` ✅ | `./scripts/common/verify.sh [serial]` | smoke test: TFTP/NFS/log-capture service health + active profile's app-log freshness (also `rpi-ctl.sh verify`) |
| `scripts/common/log-dashboard.sh` ✅ | `./scripts/common/log-dashboard.sh [-f]` | one-shot or live aggregate view of every connected custom app's latest CPU/mem/uptime sample (also `rpi-ctl.sh dashboard`) |
| `scripts/common/backup-profile.sh` / `restore-profile.sh` ✅ | `sudo ./scripts/common/backup-profile.sh <profile> [--tftp-only]`, `sudo ./scripts/common/restore-profile.sh <archive> [profile]` | snapshot/restore any `/srv/rpi4/<profile>` to/from a tarball, works for Linux/QNX/Xen alike (also `rpi-ctl.sh backup`/`restore`) |

## 4. Build scripts
| Script | Usage | Env |
|---|---|---|
| `setup-build-machine.sh` 🧪 | run on build machine | `BRANCH` (rpi-6.18.y), `WORK` |
| `build-kernel.sh` ✅ | on build machine: `./build-kernel.sh [make targets]` | `FRAGDIR` (`~/works/embedded/kernel-fragments`, `*.config` merged before olddefconfig), `CROSS_COMPILE`, `LOCALVER` (default `-rpi-custom`), `SKIP_HEADERS=1` to skip the devel-tree export. Also exports `$OUT/rootfs/usr/src/linux-headers-$REL` (+ `/lib/modules/$REL/build` symlink) so out-of-tree modules (Nexmon, DKMS, custom drivers) build against this exact kernel on the Pi — see [projects/15 §9.1](projects/15-unconventional-hardware.md) |
| `pull-build.sh` ✅ | `./pull-build.sh [--activate]` | copies Image (`kernel8.img`), DTBs, overlays, modules → `/srv/rpi4/linux/custom`; runs depmod; writes `.last-build` |
| `build-module.sh` ✅ | `./build-module.sh <dir> [--push\|--load\|--install]` | module dir needs a kbuild Makefile; target kernel = last build |
| `build-overlay.sh` ✅ | `./build-overlay.sh <file.dts> [--enable[=k=v,…]] [--apply]` | `dtc -@`; updates `config.txt` |
| `build-uboot.sh` ✅ | `./build-uboot.sh` | `SRC` (../u-boot) |

## 5. Hardware scripts
| Script | Usage |
|---|---|
| `serial.sh` ✅ | `./serial.sh term \| log [s] [file] \| uboot [args] \| send "<text>" \| who` (env `PORT` default `/dev/ttyUSB0`, `BAUD` 115200) |
| `uboot-interrupt.py` ✅ | `./uboot-interrupt.py [--cmd 'a;b'] [--then-terminal] [--timeout N] [--port P] [--baud B]` (default timeout 90 s; Python standard library only) |
| `pi-install-tools.sh` ✅ | `./pi-install-tools.sh [--list] [core gpio debug storage net radio media iot mcu hack \| all]`; run on a Pi or `ssh -t <pi> 'bash -s -- <groups>' < pi-install-tools.sh`. Installs per package (tolerates missing ones). See [projects/README §5](projects/README.md) |
| `run-baremetal.sh` ✅ steps / 🧪 script | `./run-baremetal.sh <img.bin> [secs] [--no-reboot]` (= `rpi baremetal`): copies to `/srv/rpi4/tftp/baremetal.bin`, reboots, interrupts U-Boot, `tftpboot` + `booti`, captures UART. Guide: [projects/10](projects/10-bare-metal.md) |
| `eeprom-apply.sh` 🧪 | `./eeprom-apply.sh [conf] [--no-reboot]` |
| `make-image.sh` ✅ file / 🧪 device | `sudo ./make-image.sh [-p profile] [-s MiB] [-z] [-y] <out.img\|/dev/sdX>` |

## 5b. Build-machine scripts (`scripts/build-machine/`)

These run **on the build machine** and get there via `scripts/common/sync-to-build-machine.sh` (or
`rpi-ctl.sh sync`), which mirrors `rpi4-setup/`, `rpi4-custom-apps/` and `rpi_docs/` into
`~/works/embedded/RPI/` on the build machine. `env.sh` is sourced (not executed) by every other
script in this directory and by `scripts/qnx/*` and `scripts/xen/*` to get consistent paths.

| Script | Usage | Notes |
|---|---|---|
| `env.sh` | `source "$(dirname "$0")/env.sh"` | shared config: `WORK`, `QNX_SDP` (`~/qnx/sdp/qnx800`), `XEN_SRC` (`~/xen`), `RPI_LINUX`, `XEN_DOM0_LINUX`, `RPI_SETUP`, `CUSTOM_APPS`; also defines the `have <cmd>` helper used throughout |
| `bootstrap.sh` 🧪 | `ssh -t build bash /tmp/rpi4-setup/scripts/build-machine/bootstrap.sh` | idempotent full build-machine setup: apt packages for kernel/u-boot/xen, clones `rpi-linux` (`BRANCH`, default `rpi-6.18.y`) and `xen` (`XEN_TAG`, default `RELEASE-4.20.4`), installs rustup + `aarch64-unknown-linux-gnu` target + nightly (for the QNX tier-3 Rust target), then **checks** for (but cannot install) the QNX SDP/BSP and Hypervisor guest packages — those need the GUI QNX Software Center + a myQNX account |
| `build-custom-apps.sh` ✅ | `./build-custom-apps.sh [qnx\|linux\|all]` | builds the C++ and Rust sysinfo-poller apps: `qnx` target needs `$QNX_SDP/qnxsdp-env.sh` sourced + nightly Rust with `-Z build-std` (QNX 8.0 has no prebuilt std for its tier-3 target); `linux` target needs `aarch64-linux-gnu-{gcc,g++}`. Each target's failure (missing toolchain) is non-fatal when run as `all` |

## 5c. QNX scripts (`scripts/qnx/`)

Covers building and deploying QNX **IFS** (Image FileSystem) images — the single self-contained
blob that is QNX's equivalent of a combined kernel+initramfs+rootfs. Full narrative and bug history:
[`../rpi4-setup/docs/04-qnx-native.md`](../rpi4-setup/docs/04-qnx-native.md) and
[`../rpi4-setup/docs/06-qnx-hypervisor.md`](../rpi4-setup/docs/06-qnx-hypervisor.md).

| Script | Usage | Notes |
|---|---|---|
| `build-ifs.sh` ✅ | `./build-ifs.sh native\|hypervisor [--out <dir>]` | runs `mkifs` against the RPi4 BSP's build file (`rpi4.build` / `rpi4-hypervisor.build`) under `$QNX_SDP/bsp/images/`; rewrites `-u reg` → `-u arg` in a throwaway copy of the build file first (the U-Boot-`go` boot path needs the image load address passed as a startup arg); output `ifs-rpi4[-hypervisor].raw` |
| `build-hypervisor-guest-ifs.sh` ✅ | `./build-hypervisor-guest-ifs.sh guest-1\|guest-2 [--out <dir>]` | builds a QNX Hypervisor **guest** image from the separate "Hypervisor Guest ARM" BSP zip (`BSP_hyp-guest-arm_*.zip` under `$QNX_SDP/bsp/`) — not the same BSP as the host IFS above; `mkifs` needs two `-r` search roots, the guest-specific `prebuilt/` first so guest binaries win over same-named files in the main target tree |
| `deploy-hypervisor-sdboot.sh` ✅ | `./deploy-hypervisor-sdboot.sh <path-to-host-ifs.raw>` | **stages only** — copies the IFS (renamed `kernel8-qnx.img`) plus firmware files into `/srv/rpi4/qnx/hypervisor/sdboot/` and writes a matching `config.txt`; does not write the SD card itself (done by hand through the Pi, see [15-images-and-flashing.md](15-images-and-flashing.md)) |
| `hypervisor-enable-guest-net.sh` ✅ | `./hypervisor-enable-guest-net.sh [host-ip] [guest-system-name] [vdev-name]` (POSIX `sh`, no bash — runs on the minimal QNX Hypervisor host IFS) | `mount -T io-sock vdevpeer-net`, creates `vp0`, binds it to the guest's `qvm`-created vdev peer node, assigns it an IP; must be run **after** `qvm` has started the guest. Encodes a hard-won gotcha: `peerfeats` must be the **named keyword** `checksum`, not a raw hex mask, or the link silently drops 100% of packets both ways |

## 5d. Xen scripts (`scripts/xen/`)

Covers building the Xen hypervisor itself, a dom0-capable Linux kernel, and the glue needed to boot
both via the Pi 4's firmware (which has no native multiboot/Xen awareness). Full narrative:
[`../rpi4-setup/docs/05-xen-dom0.md`](../rpi4-setup/docs/05-xen-dom0.md) and
[`../rpi4-setup/docs/09-xen-domu-guest1.md`](../rpi4-setup/docs/09-xen-domu-guest1.md).

| Script | Usage | Notes |
|---|---|---|
| `build-xen.sh` ✅ | `./build-xen.sh` | `make dist-xen` against `$XEN_SRC`; forces `HOSTCC=gcc HOSTCXX=g++` (letting Xen's build cross-compile its own host tools, e.g. `fixdep`, breaks them) and `XEN_TARGET_ARCH=arm64`; deletes any stale `xen/.config` first (a leftover config from a previous arch/tag can silently override `XEN_TARGET_ARCH`); output `$XEN_SRC/xen/xen` (ELF, Linux "Image" boot-protocol compatible) |
| `build-dom0-kernel.sh` ✅ | `./build-dom0-kernel.sh [make targets]` | builds a Xen-dom0-capable kernel from the **same** `rpi-linux` source but an out-of-tree `O=` object dir (`$OBJ`, default `~/works/embedded/rpi-linux-xen-dom0-build`) so it never clobbers the plain `linux/custom` kernel build; output `~/works/embedded/out-xen-dom0/` |
| `build-dom0-dtb.sh` ✅ | `./build-dom0-dtb.sh <base-dtb> <dom0-kernel8.img> <output-dtb>` | bakes `xen,xen-bootargs`/`xen,dom0-bootargs`/`/chosen/module@1` (dom0 kernel's RAM location+size) into the DTB at **build time** via `fdtput`, specifically to avoid running `fdt mknode`/`fdt set` at boot time in U-Boot — which was found, via direct serial debugging, to reliably hang the board on the second such command in a session |
| `build-dom0-blob.sh` ✅ | `./build-dom0-blob.sh <xen-binary> <dom0-kernel8.img> <output-blob>` | concatenates Xen + the dom0 kernel into one blob with the kernel at a fixed `OFFSET` (default 16 MiB), so the firmware's `initramfs <blob> <addr>` trick can preload both in one TFTP transfer — same mechanism the plain Linux profile already relies on, since U-Boot's own TFTP client is unreliable at multi-MB sizes on this board |
| `setup-guest-net-and-launch.sh` ✅ | `./setup-guest-net-and-launch.sh [guest1]` (POSIX `sh`, run on dom0 as root) | enables `net.ipv4.ip_forward` + `proxy_arp` on `eth0` (routed, not bridged, domU networking — bridging was tried first and crashed dom0's own NFS-root link), then `xl create` on `guest1.cfg` |
| `guest1.cfg` | `xl create -c /root/xen-guests/guest1/guest1.cfg` | `xl` domain config for the `guest1` domU: 512 MiB, 1 vCPU, `vif=['script=vif-route,ip=...']` (routed, no bridge, no `dtb=` — Xen auto-generates a minimal guest FDT) |
| `xen-dom0.config` | merged as a kernel config fragment by `build-dom0-kernel.sh` | `CONFIG_XEN=y`, `CONFIG_XEN_DOM0=y`, `CONFIG_XEN_PRIVILEGED_GUEST=y`, backend/frontend drivers for block/net/console |

## 6. Examples (`examples/`)
| Dir | What | Commands |
|---|---|---|
| `hello/` ✅ | platform driver bound via DT overlay, `message` and `count` params | `rpi module examples/hello --install; ./build-overlay.sh examples/hello/hello-overlay.dts --enable=message=hi,count=3 --apply` |
| `misc-echo/` ✅ | char device `/dev/echo0`, `upper` param | `rpi module examples/misc-echo --load` then `echo hi > /dev/echo0; cat /dev/echo0` |
| `my-led-overlay/` ✅ | `gpio-leds` overlay without C | `./build-overlay.sh examples/my-led-overlay/my-led-overlay.dts --enable=gpio=17 --apply` |
| `baremetal-hello/` ✅ | AArch64 bare-metal program (arm64 Image header, mini-UART, timers, watchdog reset); also runs in QEMU | `cd examples/baremetal-hello && make && ../../rpi baremetal kernel8.bin 20` |
Walk-through: [08](08-driver-dtb-loop.md), [09](09-writing-drivers.md), [10](10-device-tree.md).

## 7. Which files hold what
| File | Content |
|---|---|
| `bootconf.txt` | EEPROM settings applied by `eeprom-apply.sh` ([14](14-eeprom-ipl-firmware.md)) |
| `u-boot/netboot.env` | U-Boot default environment additions (IPs, `netboot`) ([13](13-uboot-modify.md)) |
| `u-boot/netboot.config` | U-Boot Kconfig fragment |
| `kernel/*.config` | kernel config fragments; copy to the build machine's `FRAGDIR` to activate |
| `/srv/rpi4/<p>/tftp/{config.txt,cmdline.txt}` | firmware + kernel command line of profile `<p>` |
| `/srv/rpi4/linux/custom/.last-build` | release string of the last pull |
| `scripts/common/overlays/ostype-{linux,qnx,xen}.dts` | tiny `/chosen/ostype` overlays; each profile's `config.txt` enables exactly one, so U-Boot's `bootos` can pick netboot/qnxboot/xenboot purely from the firmware-passed FDT, no serial intervention per boot |

## 8. Adding your own script
Place it next to the others, `chmod +x`, `set -euo pipefail`, take arguments with `${1:?usage}` and document it in this file and in `rpi help` (the `rpi` script is a plain `case` statement near its end).
