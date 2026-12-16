# 21 Script reference

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


All in `~/works/embedded/rpi4-setup/`. The `rpi` command is a symlink (`ln -s ~/works/embedded/rpi4-setup/rpi ~/.local/bin/rpi`). Status: ✅ run and verified here, 🧪 written but not run on real hardware.

## 1. Project tree
```
~/works/embedded/
├── rpi_docs/                 this documentation
├── rpi_prog.md               progress log
├── rpi4-setup/               scripts (this page)
│   ├── rpi                   master CLI
│   ├── setup-host.sh  finalize-profile.sh  use-profile.sh  new-profile.sh
│   ├── setup-build-machine.sh  build-kernel.sh  pull-build.sh
│   ├── build-module.sh  build-overlay.sh  build-uboot.sh
│   ├── serial.sh  uboot-interrupt.py  eeprom-apply.sh  make-image.sh  run-baremetal.sh  pi-install-tools.sh
│   ├── bootconf.txt          EEPROM config
│   ├── u-boot/               netboot.config (Kconfig fragment), netboot.env (env additions)
│   ├── kernel/               *.config fragments (10-debug, 20-my-features)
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

## 8. Adding your own script
Place it next to the others, `chmod +x`, `set -euo pipefail`, take arguments with `${1:?usage}` and document it in this file and in `rpi help` (the `rpi` script is a plain `case` statement near its end).
