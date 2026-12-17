# 18 Optimisation: boot time, NFS, builds, runtime

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

Out of the box, a freshly-finalized netboot profile is slow in ways that have nothing to do with
your kernel or your code: the stock Raspberry Pi OS first-boot wizard waits forever for a monitor
and keyboard that will never show up, NFS defaults to a tiny block size meant for 1990s networks,
and the server in this very project runs over Wi-Fi. Every number in the table below was actually
measured on this hardware, and every fix listed is either already baked into `finalize-profile.sh`
or is a one-line systemd/sysctl change you apply yourself. Read this page once you have a working
netboot loop ([16](16-new-setup-and-new-pis.md)) and want it to stop feeling slow, or before you
start doing latency-sensitive hardware work (GPIO bit-banging, real-time control loops — see
[projects/](projects/README.md)) where boot time and jitter actually matter.

## 1. Measured results from this project ✅
| Change | Before | After |
|---|---|---|
| Mask `userconfig.service` (the Pi OS first-boot wizard waits for a user on tty1 forever) | userspace **5 min 34 s** | ~15 s |
| NFS root `rsize/wsize` 4096 → 65536 (`cmdline.txt`) | `rsize=4096` (kernel default for nfsroot) | `rsize=65536,wsize=65536`; 200 MiB write 63 MB/s |
| Total `systemd-analyze` | 5 min 42 s | **22.6 s** (kernel 7.4 s + userspace 15.2 s) |
| Firmware loads the kernel (`initramfs kernel8.img` trick) instead of U-Boot's TFTP | lossy, stalls 5 s per lost packet | seconds ([07](07-uboot.md)) |
Both changes are now in `finalize-profile.sh` so new profiles get them.

## 2. Measure before changing
```bash
ssh rpi4 'systemd-analyze; systemd-analyze blame | head -15; systemd-analyze critical-chain'
ssh rpi4 'systemd-analyze plot > /tmp/boot.svg'  && scp rpi4:/tmp/boot.svg . && xdg-open boot.svg
ssh rpi4 'dmesg | head -3; dmesg | grep -i "mounted root\|Run /sbin/init"'            # kernel timing; add `printk.time=1`, `initcall_debug` to cmdline for details
rpi log 90 boot.log                                                                # whole chain from power on (EEPROM→U-Boot→Linux), timestamps with: ts '[%T]' < boot.log (moreutils)
ssh rpi4 'vcgencmd measure_temp; vcgencmd get_throttled; vcgencmd measure_clock arm'
```

## 3. Boot time
| Stage | Setting | Typical effect |
|---|---|---|
| EEPROM | `BOOT_ORDER` with the used medium first (`0xf2` for network only) | saves seconds of SD/USB probing when no card is inserted |
| EEPROM | `DHCP_TIMEOUT`, `DHCP_REQ_TIMEOUT`; static `TFTP_IP` | smaller waits |
| Firmware | `boot_delay=0` (default), `disable_splash=1`, `dtoverlay=disable-bt` if BT is unused, remove unused overlays | ~0.5 s |
| U-Boot | `CONFIG_BOOTDELAY=1` (or 0 once the interrupt isn't needed; `-2` skips delay but ignores keys) in `u-boot/netboot.config` | up to 2 s; keep ≥1 to be able to interrupt |
| Kernel cmdline | add `quiet loglevel=3` (console printing over 115200 UART is slow: with verbose logging the serial console alone costs seconds) | seconds |
| Kernel | disable unused drivers (`localmodconfig`-style, [11](11-kernel-customization.md)), smaller kernel loads faster over TFTP | |
| systemd | disable what you do not need (below) | 5-10 s |
```bash
ssh rpi4 'sudo systemctl disable --now bluetooth hciuart ModemManager triggerhappy avahi-daemon apt-daily.timer apt-daily-upgrade.timer man-db.timer'
ssh rpi4 'sudo systemctl mask userconfig.service getty@tty1.service'     # (userconfig is already masked in our profiles)
ssh rpi4 'sudo systemctl set-default multi-user.target'                  # no graphical target on a headless board
ssh rpi4 'systemctl list-unit-files --state=enabled'                     # what is left
```
Mask `NetworkManager-wait-online.service` if a service blocks on it. Do these inside the **profile** for new Pis (`chroot` or symlinks under `rootfs/etc/systemd/system/`).
For appliance-like boot, drop systemd for a minimal init, or build a buildroot/Yocto rootfs: beyond this guide.

## 4. Network boot / NFS
| Item | Advice |
|---|---|
| **Use wired Ethernet on the server.** The laptop currently uses Wi-Fi (`wlp0s20f3`), a TFTP/NFS bottleneck and the likely reason for U-Boot's lost packets | `nmcli con up <wired>`, give `enp0s31f6` 192.168.0.5 and plug it into the same switch as the Pi; `rpi status` to re-verify |
| Gigabit link | `ethtool eth0` on the Pi must say `1000Mb/s` ✅ |
| NFS block size | `rsize=65536,wsize=65536` ✅ in `cmdline.txt` |
| Server threads | `/etc/nfs.conf`: `[nfsd] threads=16` for many clients; `sudo systemctl restart nfs-server` |
| Exports | `async` is faster than `sync` but risks data loss when the server crashes. OK for a dev rootfs: `/etc/exports` + `exportfs -ra` |
| NFS cache on the Pi | `fsc` mount option with `cachefilesd` 🧪 |
| TFTP | Block size/windowsize is chosen by the firmware; use `--blocksize` or a larger `--timeout` in `in.tftpd` only if you see retransmissions (`tcpdump`) |
| Heavy I/O | Put `/tmp`, `/var/log` on tmpfs (default `/tmp`), keep build output off NFS: build on the build machine, not on the Pi |
Measure NFS: `ssh rpi4 'dd if=/dev/zero of=~/t.bin bs=1M count=200 conv=fsync; rm ~/t.bin'`, `nfsstat -c` on the Pi, `nfsstat -s` on the server, `iperf3` (`pacman -S iperf3`; `iperf3 -s` on the server, `iperf3 -c 192.168.0.5` on the Pi).

## 5. Build speed
| Idea | How |
|---|---|
| Build on the fast machine ✅ | `rpi build` (all of `rpi4-setup/build-kernel.sh` runs there; `make -j$(nproc)`) |
| Incremental, not full rebuilds | Change one `.c`: `make` rebuilds only what depends on it; modules only: `make modules`, driver only: `make M=drivers/x`, DT only: `make dtbs` (all via `rpi build dtbs`) |
| ccache | `CROSS_COMPILE="ccache aarch64-linux-gnu-"` ([11](11-kernel-customization.md)) |
| Avoid full `make clean` | and keep `.config` between runs (it is) |
| Smaller kernel | Switch off unused subsystems with a fragment (`kernel/20-my-features.config`) |
| Modules out-of-tree | `build-module.sh` takes seconds: no kernel rebuild ✅ |
| Do not `rsync` the kernel tree | `pull-build.sh` copies only `Image`, DTBs, modules ✅ |
| Strip modules | `INSTALL_MOD_STRIP=1` (what `build-kernel.sh` uses) ✅ roughly halves rootfs size |

## 6. Runtime tuning on the Pi
```bash
# CPU governor / frequency
ssh rpi4 'cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor; vcgencmd measure_clock arm'
ssh rpi4 'echo performance | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor'    # steady clock for benchmarks
# overclock (config.txt; needs a heatsink/fan, check vcgencmd get_throttled == 0x0): arm_freq=1800  over_voltage=6
# memory / swap: no swap on NFS root (it does not work). Use zram: sudo apt install zram-tools
# I/O scheduler / VM: sysctl vm.swappiness=10 ; echo 'vm.swappiness=10' | sudo tee /etc/sysctl.d/99-local.conf
# IRQ/CPU pinning: taskset -c 3 ./app ; chrt -f 50 ./app (real-time) ; isolcpus=3 in cmdline.txt
# PREEMPT_RT: CONFIG_PREEMPT_RT=y in a fragment (needs the RT patch series for the old kernels; mainline-integrated in recent releases) 🧪
# Tools: htop, perf (sudo apt install linux-perf), `trace-cmd`, `cat /proc/interrupts`, `pinctrl`, `gpiomon`
```
Thermals: `watch -n1 vcgencmd measure_temp` (throttling starts at 80 °C); undervoltage flags in `vcgencmd get_throttled`.

## 7. Driver-level tips
* Prefer devm_* helpers, threaded IRQs, and `regmap`; avoid busy-waiting in probe.
* Use `pr_debug`/dynamic debug (`echo 'file mydrv.c +p' > /sys/kernel/debug/dynamic_debug/control`) rather than rebuilding with `printk`.
* Trace latency with `trace-cmd`/`ftrace` (`mount -t tracefs` is automatic) and `perf`. See [09](09-writing-drivers.md).

## 8. Common pitfalls
| Pitfall | Why it bites | Fix |
|---|---|---|
| Masking `userconfig.service` yourself on an **old** profile | New profiles get it from `finalize-profile.sh` automatically, but a profile cloned before that line existed (or `new-profile.sh`'d from one) won't | `sudo ln -sf /dev/null /srv/rpi4/<profile>/rootfs/etc/systemd/system/userconfig.service` |
| Changing `rsize`/`wsize` only in one profile's `cmdline.txt` | Each profile has its own copy of `cmdline.txt`; there's no shared template applied at boot | Check with `cat /srv/rpi4/*/tftp/cmdline.txt \| grep rsize`; re-run `finalize-profile.sh` to regenerate from scratch if several are out of sync |
| Comparing `systemd-analyze` numbers across reboots without discounting NFS warm-up | The **very first** boot after a server restart re-establishes NFS state (no client cache yet) and is always slower than the second | Re-run `systemd-analyze` after a *second* reboot before trusting a regression |
| Overclocking (`arm_freq=1800`) without checking `vcgencmd get_throttled` first | A marginal PSU under-volts under load and silently throttles, which can make an "optimisation" measure *slower*, not faster | `vcgencmd get_throttled` must read `0x0` before and after any clock change; `0x50000` etc. means it throttled |
| Disabling `NetworkManager-wait-online.service` or similar units globally via `systemctl disable` run over SSH | If that unit is masked `--now` while you're mid-SSH-session over the very link it manages, you can lose the connection before the command returns | Prefer editing the file inside the **profile** (`rootfs/etc/systemd/system/`) so it takes effect on the *next* boot, not live |
