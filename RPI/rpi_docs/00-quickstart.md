# 00 Quick start: the daily loop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

This page is the "I already set everything up once, now I just want to get work done"
cheat sheet. It assumes the one-time, slower setup in [01](01-network-and-hosts.md)
(network/hostnames) → [02](02-host-tftp-nfs.md) (TFTP+NFS server) →
[03](03-pi-configuration.md) (EEPROM/Pi-side config) → [04](04-netboot-bringup.md)
(first successful netboot) is **already done and verified working**. If you've never
booted the Pi over the network before, go do those four pages first — this page will
not get a cold Pi running by itself.

Everything below revolves around a single wrapper script, `rpi4-setup/rpi` (a plain
bash script, 247 lines less its comments — see [21-scripts](21-scripts.md) for the full
command/flag reference). It exists so you never have to remember which of the dozen
individual `*.sh` scripts in `rpi4-setup/` does what, or which machine (laptop vs. build
machine vs. Pi) each step runs on. One-time convenience so `rpi` is on your `PATH`:
```bash
# symlink the wrapper into a directory already on PATH
ln -sf ~/works/embedded/rpi4-setup/rpi ~/.local/bin/rpi      # then `rpi` works from any directory
```
Peek at what each subcommand actually does before trusting it blindly:
```bash
# the wrapper's own built-in help (first ~22 comment lines of the script)
rpi help
```

## Is everything healthy?
```bash
rpi status             # live profile, services, kernel + root of the Pi, build machine
```
Expect: `services: tftpd,nfs-server = active active`, the Pi's root = `192.168.0.5:/srv/rpi4/linux/custom/rootfs`.

Under the hood `rpi status` is nothing magic — it is three plain checks glued together
(from `rpi4-setup/rpi`):
```bash
echo "== live TFTP profile: $(cat /srv/rpi4/tftp/.profile 2>/dev/null || echo '?')   last build: $(cat /srv/rpi4/linux/custom/.last-build 2>/dev/null || echo '-')"
systemctl is-active tftpd nfs-server 2>/dev/null | paste -sd' ' | sed 's/^/services: tftpd,nfs-server = /'
ssh -o ConnectTimeout=4 "$PI_HOST" 'echo "kernel: $(uname -r)"; echo "root:   $(findmnt -no SOURCE /)"; uptime -p; vcgencmd measure_temp 2>/dev/null' || echo "Pi unreachable"
ssh -o ConnectTimeout=4 "$BUILD_HOST" "cat $BUILD_DIR/out/release 2>/dev/null | sed 's/^/last build output: /'; uptime -p" || echo "build machine unreachable"
```
So "Pi unreachable" or "build machine unreachable" means exactly that — an SSH
connection failure to `rpi4`/`build` within 4 seconds, not something wrong with TFTP/NFS
itself. Start troubleshooting from [01-network-and-hosts](01-network-and-hosts.md).

## Every `rpi` subcommand at a glance

| Command | What it does | Runs on |
|---|---|---|
| `rpi status` | profile/service/kernel/uptime snapshot (above) | laptop → ssh to Pi + build |
| `rpi build [make-args]` | `build-kernel.sh` — compile kernel+DTBs+modules | build machine (via ssh) |
| `rpi pull [--activate]` | `pull-build.sh` — fetch build output into `linux/custom` | laptop |
| `rpi deploy` | build + pull --activate + reboot, one shot | build machine + laptop + Pi |
| `rpi profile <name> [serial]` | `use-profile.sh` — switch the live TFTP profile | laptop (needs sudo) |
| `rpi module <dir> [--push\|--load\|--install]` | `build-module.sh` — out-of-tree driver build/deploy | build machine + Pi |
| `rpi overlay <file.dts> [--enable[=p]] [--apply]` | `build-overlay.sh` — compile/install a DT overlay | laptop/Pi |
| `rpi reboot` / `rpi poweroff` | `ssh -t rpi4 'sudo reboot\|poweroff'` | Pi |
| `rpi ssh [cmd...]` | plain `ssh rpi4 ...` | Pi |
| `rpi term` / `rpi log [s] [file]` | `serial.sh term\|log` — UART console / capture | laptop |
| `rpi uboot [args]` | `serial.sh uboot` — interrupt U-Boot via `uboot-interrupt.py` | laptop |
| `rpi eeprom [conf] [--no-reboot]` | `eeprom-apply.sh` — push a new EEPROM bootloader config | Pi (over ssh) |
| `rpi baremetal <img.bin> [secs]` | `run-baremetal.sh` — TFTP-boot a bare-metal image, show UART | laptop |
| `rpi image [args]` | `make-image.sh` — build a flashable image from `linux/custom` | laptop (needs sudo) |
| `rpi services` | restart `tftpd`+`nfs-server`, show exports | laptop (needs sudo) |
| `rpi dmesg [n]` | `ssh -t rpi4 'sudo dmesg \| tail -n n'` | Pi |

Env overrides recognized by the wrapper: `PI_HOST` (default `rpi4`), `BUILD_HOST`
(default `build`), `BUILD_DIR` (default `~/works/embedded`) — set these if your SSH
aliases differ from [01-network-and-hosts](01-network-and-hosts.md).

## Loop 1: kernel change (config, in-tree driver, DTS, patch)
```bash
rpi build menuconfig        # optional: edit the kernel config on the build machine (interactive)
rpi build                   # compile (first build ~17 min; later ones are incremental, often < 2 min)
rpi pull --activate         # copy kernel/DTBs/overlays/modules to /srv/rpi4/linux/custom and make it live
rpi reboot                  # or: rpi deploy   (= build + pull --activate + reboot, in one go)
rpi status                  # confirm the new `uname -r`
```

## Loop 2: out-of-tree driver (no kernel rebuild, no reboot)
```bash
cp -r ~/works/embedded/rpi4-setup/examples/hello ~/works/embedded/mydrv   # start from an example
$EDITOR ~/works/embedded/mydrv/hello.c
rpi module ~/works/embedded/mydrv --load          # build remotely, copy to the Pi, rmmod+insmod, show dmesg
rpi module ~/works/embedded/mydrv --install       # keep it across reboots in /lib/modules/<rel>/extra (+depmod)
```
Guide: [09-writing-drivers](09-writing-drivers.md).

## Loop 3: device-tree overlay
```bash
rpi overlay mything-overlay.dts --enable=param=1 --apply     # compile, install, add dtoverlay= line, publish
rpi reboot
rpi ssh 'ls /proc/device-tree'                                # check the node is there
```
Guide: [10-device-tree](10-device-tree.md).

## Loop 4: serial console and U-Boot
```bash
rpi term                      # picocom; leave with Ctrl-A Ctrl-X
rpi log 120 boot.log          # capture 120 s of console output to a file
rpi uboot                     # interrupt U-Boot on the next reset, land at the U-Boot> prompt
rpi uboot --cmd 'printenv; bdinfo'     # run commands and print the output (non-interactive)
```
Guide: [12-uboot-serial](12-uboot-serial.md).

## Roll back
```bash
rpi profile linux/prebuilt && rpi reboot       # stock Raspberry Pi OS kernel + rootfs (never modified)
rpi profile linux/custom                       # back to your kernel
```
If the Pi does not come back: [19-troubleshooting](19-troubleshooting.md) (serial console first).

## Switch off safely
```bash
rpi poweroff        # then unplug/replug power to start again (the Pi has no power button)
```

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| `rpi status` says "Pi unreachable" | Pi is mid-boot, powered off, or its address changed | Wait ~30s after power-on; check serial console ([06](06-serial-console.md)); confirm addressing in [01](01-network-and-hosts.md) |
| `rpi build` hangs at the SSH prompt | `ssh -t build ...` opened an interactive shell needing a password the terminal can't show (non-interactive invocation) | Run it from an actual terminal once to accept host keys / cache credentials, then retry |
| `rpi pull --activate` works but the Pi still boots the old kernel | Forgot the reboot — `pull --activate` only flips the *TFTP* profile, the Pi has to actually reboot to re-fetch it | `rpi reboot` (or just use `rpi deploy`, which always reboots) |
| `rpi module ... --load` succeeds but the driver vanishes after a reboot | `--load` only `insmod`s it for the current boot; it is not copied into `/lib/modules/<rel>/extra` | Use `--install` instead (adds it there + runs `depmod`), see [09](09-writing-drivers.md) |
| `rpi profile linux/prebuilt` then Pi won't boot | Unlikely if `prebuilt` was never touched, but if its `tftp/cmdline.txt` got hand-edited and broke, the known-good fallback is gone | Re-extract `prebuilt` from the original image per [04](04-netboot-bringup.md), or use the SD card |
| Any `rpi` command you don't recognize | Script list grew since this doc was written | `rpi help`, or read `rpi4-setup/rpi` directly — it is the single source of truth |
