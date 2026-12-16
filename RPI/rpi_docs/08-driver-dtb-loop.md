# Driver and DTB dev loop

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Example: `rpi4-setup/examples/hello/` (`hello.c`, `Makefile`, `hello-overlay.dts`).
It is a platform driver matching `compatible = "tur461,hello"`, created by a DT overlay.

## Out-of-tree module (build machine)
    scp hello.c Makefile build:works/embedded/hello/
    ssh build 'cd ~/works/embedded/hello && make'     # uses ~/works/embedded/rpi-linux (must be built)
    scp build:works/embedded/hello/hello.ko /tmp/ && scp /tmp/hello.ko rpi4:/tmp/
    ssh rpi4 'sudo insmod /tmp/hello.ko; dmesg | tail; sudo rmmod hello'
The module must match the running kernel (`modinfo hello.ko | grep vermagic` = `uname -r`).

## DT overlay
    dtc -@ -I dts -O dtb -o hello.dtbo hello-overlay.dts
    sudo install -m644 hello.dtbo /srv/rpi4/linux/custom/tftp/overlays/
    # config.txt in the profile: dtoverlay=hello
    sudo rpi4-setup/use-profile.sh linux/custom     # copies to the live TFTP root
    reboot the Pi; check: ls /proc/device-tree | grep hello
The firmware applies the overlay before U-Boot, so the kernel sees the node.
Note: re-running `finalize-profile.sh` regenerates config.txt and drops the `dtoverlay=hello` line.

## Quick iteration
- Driver code: rebuild, scp, `rmmod`/`insmod` (no reboot).
- Overlay: reboot needed (or use configfs overlays: `/sys/kernel/config/device-tree/overlays`, if enabled).
- Kernel config or in-tree changes: `build-kernel.sh`, then `pull-build.sh --activate`, reboot.
