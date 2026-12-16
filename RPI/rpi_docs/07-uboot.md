# U-Boot (serial messages + interruptible autoboot)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Chain: EEPROM -> TFTP `start4.elf`/`config.txt` -> `kernel=u-boot.bin` -> U-Boot -> kernel.

## Build
`rpi4-setup/build-uboot.sh` (U-Boot v2026.10 in `~/works/embedded/u-boot`, `rpi_4_defconfig`
+ `rpi4-setup/u-boot/netboot.config`, env additions from `u-boot/netboot.env`).
It installs `u-boot.bin` into `/srv/rpi4/linux/{prebuilt,custom}/tftp/`.
Arch's OpenSSL 4 lacks ENGINE, so host-tool libcrypto options are disabled in the fragment.

## config.txt lines
```
enable_uart=1
kernel=u-boot.bin
initramfs kernel8.img 0x2000000
```
## Why the firmware loads the kernel
U-Boot's own TFTP loses packets here (about 1 in 12 blocks at 1468 bytes, 1 in 669 at 512),
each costing a 5 s stall. So the firmware loads `kernel8.img` to 0x2000000 (as a fake initrd);
`netboot` removes the initrd props from /chosen, unzips to 0x80000 and runs `booti`.
Cmdline and DTB come from the firmware (`cmdline.txt`). Boot takes ~7 s to the NFS root.
Fallback (slow): `run netboot_tftp`.

## Usage
Serial: `picocom -b 115200 /dev/ttyUSB0`. Press any key within 3 s at
"Hit any key to stop autoboot" to reach `U-Boot>`. `run netboot` boots manually, `reset` reboots.
To disable U-Boot: remove `kernel=u-boot.bin` and the `initramfs` line from config.txt.
