# Pi configuration

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## Static IP (done)
Raspberry Pi OS uses NetworkManager. Connection `Wired connection 1` set to:
```
nmcli con mod "Wired connection 1" ipv4.method manual ipv4.addresses 192.168.0.10/24 ipv4.gateway 192.168.0.1 ipv4.dns 192.168.0.1
nmcli con up "Wired connection 1"
```
Run `nmcli con up` detached; it drops the SSH session. The Pi now answers on `192.168.0.10`.

This only affects the OS booted from the SD card. In network-boot mode the bootloader itself uses DHCP, and the kernel gets its address from the `ip=` parameter in `cmdline.txt` (see 04).

## EEPROM bootloader (staged, needs reboot)
Bootloader before: `2026/05/17 20:13:18`; a newer one was staged with `rpi-eeprom-update -a`.

Config applied from `rpi4-setup/bootconf.txt`:
```
[all]
BOOT_UART=0
WAKE_ON_GPIO=1
POWER_OFF_ON_HALT=0
BOOT_ORDER=0xf21
TFTP_IP=192.168.0.5
TFTP_PREFIX=0
```
- `BOOT_ORDER=0xf21` is read right to left: SD (1), then network (2), then restart loop (f). SD remains the fallback, so a broken netboot setup won't brick the Pi.
- Applied with `sudo rpi-eeprom-config --apply /tmp/bootconf.txt`. (`--edit` with a custom `EDITOR` command failed because `EDITOR` must be one executable.)
- The update takes effect on the next reboot. After reboot, check with `sudo rpi-eeprom-config` and `vcgencmd bootloader_version`.

## Current SD-boot state (for reference)
- `/boot/firmware/cmdline.txt`: `console=serial0,115200 console=tty1 root=PARTUUID=fec6f2dc-02 rootfstype=ext4 fsck.repair=yes rootwait`
- `/etc/fstab`: `/boot/firmware` = PARTUUID `fec6f2dc-01` (vfat), `/` = PARTUUID `fec6f2dc-02` (ext4).
- Root filesystem uses about 9.7 GB.
- `config.txt` uses `arm_64bit=1`, `dtoverlay=vc4-kms-v3d`, `auto_initramfs=1`.
