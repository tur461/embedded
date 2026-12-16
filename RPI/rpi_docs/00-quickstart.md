# 00 Quick start: the daily loop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Prerequisites: everything in [01–04](01-network-and-hosts.md) is already set up. One-time convenience:
```bash
ln -sf ~/works/embedded/rpi4-setup/rpi ~/.local/bin/rpi      # then `rpi` works from any directory
```

## Is everything healthy?
```bash
rpi status             # live profile, services, kernel + root of the Pi, build machine
```
Expect: `services: tftpd,nfs-server = active active`, the Pi's root = `192.168.0.5:/srv/rpi4/linux/custom/rootfs`.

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
