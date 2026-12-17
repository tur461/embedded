# 19 Troubleshooting: symptom → cause → fix

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

This page is a lookup table, not a tutorial: when something stops working, start here, find the
closest-matching symptom, and follow the fix. It's organized the way problems actually surface —
boot chain, kernel/build, server, serial, hardware — not by which script caused them, because from
the symptom's side of the fence you usually don't know that yet. If you're chasing a boot problem
specific to **QNX native** or **QNX Hypervisor** (IFS build failures, guest networking, the
U-Boot-vs-SD-boot story), this page deliberately stays out of your way — those have their own
detailed, hard-won bug lists in
[04-qnx-native.md](../rpi4-setup/docs/04-qnx-native.md) and
[06-qnx-hypervisor.md](../rpi4-setup/docs/06-qnx-hypervisor.md) respectively. This page's scope is
the plain Linux netboot path (and the general server/serial/hardware issues every profile shares).

First: `rpi status` (what is live, services, Pi reachable?) and `rpi log 90` (serial capture from power-on). Most problems show up in one of them.
Detailed per-topic tables are at the end of guides [09](09-writing-drivers.md), [10](10-device-tree.md), [11](11-kernel-customization.md), [12](12-uboot-serial.md), [13](13-uboot-modify.md), [14](14-eeprom-ipl-firmware.md), [15](15-images-and-flashing.md), [17](17-other-server.md).

## 1. Boot chain
| Symptom | Cause | Fix |
|---|---|---|
| Green LED never blinks, no UART output | no network boot: EEPROM `BOOT_ORDER` without `2`, wrong `TFTP_IP`, cable/switch, server down | `rpi status`; `sudo tcpdump -ni any udp port 69` while powering the Pi: no requests = Pi side (EEPROM/cable) |
| Requests seen but `File not found` | TFTP root empty or wrong profile | `ls /srv/rpi4/tftp`; `sudo ./use-profile.sh linux/custom`; `--secure` makes paths relative |
| Firmware loads, U-Boot absent, kernel 'not found' | `config.txt` says `kernel=u-boot.bin`, file missing | `./build-uboot.sh` or remove the line ([13](13-uboot-modify.md) §5) |
| U-Boot stalls 5 s repeatedly while loading the kernel | U-Boot's own TFTP drops packets (Wi-Fi server) | We let the **firmware** load the kernel (`initramfs kernel8.img 0x2000000`) ✅; use wired Ethernet |
| `Wrong Image Format for booti` / `bootm` | gzip kernel booted raw or reverse | `netboot` tries `unzip` first then raw ✅; build raw `Image` for custom flows |
| Kernel starts then panic `VFS: Unable to mount root fs on /dev/nfs` | NFS root unreachable: wrong `nfsroot=`, export missing, firewall, `ip=` wrong | `exportfs -v`; `showmount -e 192.168.0.5`; check `cmdline.txt` |
| `nfs: server not responding` | Wi-Fi/overload | wired, `rsize/wsize` |
| `Kernel panic: no init` / `Failed to execute /sbin/init` | rootfs incomplete/arch mismatch | `ls /srv/rpi4/linux/custom/rootfs/sbin/init`; 64-bit userspace needed for `arm_64bit` |
| Boot hangs at "Reached target Graphical" ~5.5 min, SSH not available | `userconfig.service` (first-boot wizard) waits for a user ✅ | mask it: `finalize-profile.sh` does; manual: `sudo ln -sf /dev/null /srv/rpi4/linux/custom/rootfs/etc/systemd/system/userconfig.service` |
| SSH `connection refused` right after boot | sshd starts late / host key generation | wait 20-30 s; `rpi log`; `ssh-keygen -R 192.168.0.10` if the host key changed |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | New rootfs/profile = new host keys | `ssh-keygen -R 192.168.0.10` |
| Pi has no network after switching to NFS root | NetworkManager reconfigures eth0 and cuts the NFS link | profile contains a drop-in marking eth0 unmanaged ✅ (removed again by `make-image.sh` for disk images) |
| Pi cannot be reached but boots | IP/subnet mismatch | static IP is in `ip=` of `cmdline.txt`; laptop must be on 192.168.0.0/24 |

## 2. Kernel build and deploy
| Symptom | Fix |
|---|---|
| `rpi build` → `ssh: could not resolve host build` | `~/.ssh/config` entry `Host build` ([16](16-new-setup-and-new-pis.md)) |
| Build machine uses fish and a `bash -s` snippet fails | Run POSIX scripts via `ssh build bash -s <<'EOF'` ✅ |
| `pull-build.sh`: `Permission denied` writing `.last-build` | the file is root-owned: script uses `sudo tee` ✅ (needs sudo; `sudo -v` first) |
| Pi runs the old kernel after `rpi deploy` | live TFTP root not updated: `rpi profile linux/custom` / `pull --activate` and reboot; `rpi status` shows both versions |
| `uname -r` right, but module `vermagic` mismatch | build module against the **same tree and `.config`** ✅ (`build-module.sh` does) |
| `modprobe: module not found` | `./build-module.sh <dir> --install` (puts it under `/lib/modules/<rel>/extra` and runs depmod) |
| Module does not autoload | only modules with a matching DT node/alias autoload; add to `/etc/modules-load.d/x.conf` |
| `/proc/config.gz` missing | `CONFIG_IKCONFIG_PROC` not set; use `rpi-linux/.config` on the build machine |
| Overlay name collision with a stock overlay (e.g. `gpio-led`) | `pull-build` overwrites it: use a `my-` prefix ✅ |
| `dtoverlay -l` fails "Failed to find overlays directory" | normal on netboot (no `/boot/firmware`): the firmware applies overlays; check `/proc/device-tree` and `dmesg` |
| dtc warning `Missing property '#gpio-cells'` | harmless in overlays with `__overrides__` |
| Config change not applied | fragments live in `FRAGDIR` on the build machine; then `rpi build` |

## 3. Server
| Symptom | Fix |
|---|---|
| `tftpd.service` start timeout / `exit-code` | packaged unit is Type=forking; override with `Type=simple` + `--foreground` ✅ (setup-host.sh) |
| `exportfs: Failed to stat /srv/...` | directory missing; `setup-host.sh` creates them |
| Works then breaks after laptop sleep/Wi-Fi change | `rpi services` restarts TFTP + NFS; check IP `ip -4 a` |
| `sudo` in a script/agent: "a password is required" and no TTY | run it from a terminal, or `SUDO_ASKPASS` (temporary, delete after); never store the password in a file in the repo |

## 4. Serial
| Symptom | Fix |
|---|---|
| Garbage | baud 115200 8N1, no flow control |
| `Device or resource busy` | `./serial.sh who`; close picocom/minicom/another script |
| No `/dev/ttyUSB0` | `dmesg \| tail`; cable; `lsmod \| grep ftdi`; `brltty` steals CH340/FTDI on some distros: `sudo systemctl mask brltty` |
| Permission denied | `sudo usermod -aG uucp $USER` and re-login (Arch) / `dialout` (Debian) |
| Console prints once then silent | the Pi's `console=serial0,115200` must be in `cmdline.txt` ✅; `enable_uart=1` |
Other U-Boot/serial items: [12](12-uboot-serial.md).

## 5. Hardware
| Symptom | Fix |
|---|---|
| Random reboots / lightning bolt | PSU: `vcgencmd get_throttled` ≠ 0x0 |
| USB SSD hangs | UAS quirk (`usb-storage.quirks`), powered hub ([15](15-images-and-flashing.md)) |
| No link on Ethernet | cable/switch port; `ethtool eth0` on the Pi; speed 1000 expected |
| Pi gets hot | heatsink/fan; `vcgencmd measure_temp` |

## 6. Laptop desktop
See [22](22-laptop-desktop.md) §6.

## 7. Multi-OS profile switching (Linux ↔ QNX ↔ Xen)
| Symptom | Cause | Fix |
|---|---|---|
| `./switch-os.sh to qnx/native` says "Unknown profile" | Profile directory doesn't exist yet under `/srv/rpi4/qnx/native/tftp` | `setup-host.sh` only creates the directory skeleton; you must build/deploy a QNX IFS into it first — see [`../rpi4-setup/docs/04-qnx-native.md`](../rpi4-setup/docs/04-qnx-native.md) |
| `rpi-ctl.sh switch ...` fails with "host-only action" | Running `rpi-ctl.sh` on the **build machine**, where it auto-detects `ROLE=build` | Profile switching only makes sense on the TFTP/NFS host; `ssh` to the host, or run it there directly |
| Switched profile, rebooted, but the Pi still boots the old OS | Forgot to actually power-cycle (a `reboot` inside an already-NFS-root'd Linux won't re-read a QNX/Xen TFTP tree correctly if `ostype` overlay differs) or `use-profile.sh` ran against the wrong per-Pi serial directory | `switch-os.sh current [serial]` to confirm what's actually marked active; check you passed the same serial you used for `use-profile.sh` |
| `rpi-ctl.sh verify`/`dashboard` show stale or missing app logs after a switch | The profile you switched to has no registered capture-server logs (e.g. `linux/prebuilt`), or the custom app hasn't connected yet | Check `switch-os.sh status`'s `PROFILE_LOGS` table membership for that profile; some profiles are expected to show "(no known app logs registered)" |

## 8. Last resorts
* **Back to a known-good boot**: `rpi profile linux/prebuilt` (stock kernel and rootfs) and reboot.
* **Rootfs damaged**: restore from `prebuilt` (`sudo rsync -aHAX /srv/rpi4/linux/prebuilt/rootfs/ /srv/rpi4/linux/custom/rootfs/` after backup) or re-run `finalize-profile.sh`.
* **Bootloader config wrong**: recovery SD ([14](14-eeprom-ipl-firmware.md) §5).
* **Stuck at `U-Boot>`**: `run netboot` (or `reset`).
