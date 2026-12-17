# 14 EEPROM bootloader, IPL stages and firmware (the "ROM" layer)

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/Why

Before U-Boot or Linux ever run, the Pi 4 goes through two stages that are **not** part of this repo's source
tree: a mask-programmed BootROM baked into the chip, and a small, separately-flashed **SPI EEPROM** holding the
"IPL" (Initial Program Loader) plus the closed-source VideoCore (GPU) firmware. You don't write code for this
layer — you *configure* it (a tiny key=value text config, flashed into the EEPROM) and you *update its version*
(swap in a newer signed binary from Raspberry Pi). This is the layer that decides **where** to look for the next
stage (SD card? network/TFTP? USB?) before anything you built (U-Boot, kernel) is even read — so when netboot
doesn't start at all (no TFTP request ever reaches the laptop), this is almost always the place to look, via
`BOOT_ORDER` in §3. It directly complements [03-pi-configuration](03-pi-configuration.md) (general Pi setup) —
read that too if you haven't, but this file stands on its own for everything EEPROM/firmware-specific.

## 1. The boot chain and what you can change
```
 power on
   │
   ▼
 [1] BootROM (in the SoC)           mask ROM: NOT flashable, cannot be modified
   │   loads the SPI EEPROM bootloader
   ▼
 [2] SPI EEPROM bootloader (IPL)    flashable ✅  (config: BOOT_ORDER, TFTP_IP, BOOT_UART …)
   │   reads boot media per BOOT_ORDER, here TFTP from 192.168.0.5
   ▼
 [3] GPU firmware start4.elf + fixup4.dat    files on the boot medium (replaceable ✅)
   │   reads config.txt, builds the DTB (+overlays), loads kernel=
   ▼
 [4] U-Boot (u-boot.bin)            our build ✅  → [5] Linux kernel8.img + cmdline.txt → rootfs (NFS)
```
Pi 4 has no `bootcode.bin` (that was Pi 3 and earlier). There is no RPIBOOT/USB-device boot on the Pi 4B (CM4 only).
The EEPROM and VideoCore firmware are **closed source**: you configure and update them, you cannot rebuild them.
Config only is what "modify the IPL" means on a Pi 4. The open parts are U-Boot ([13](13-uboot-modify.md)) and Linux.

## 2. Read the current state
```bash
ssh rpi4 'sudo rpi-eeprom-update'                 # versions, whether an update is available
ssh rpi4 'sudo rpi-eeprom-config'                 # the active config ✅
ssh rpi4 'vcgencmd bootloader_version; vcgencmd bootloader_config; vcgencmd version'
ssh rpi4 'vcgencmd get_throttled; vcgencmd measure_temp; vcgencmd get_config int'
ssh rpi4 'cat /proc/device-tree/chosen/bootloader/* 2>/dev/null | strings | head'
```
Current: bootloader 2026/09/23. The project's wanted config is `rpi4-setup/bootconf.txt`:
```
[all]
BOOT_UART=0
WAKE_ON_GPIO=1
POWER_OFF_ON_HALT=0
BOOT_ORDER=0xf21
TFTP_IP=192.168.0.5
TFTP_PREFIX=0
```
(`BOOT_UART=0` is what is active; U-Boot and kernel console work regardless. Set `BOOT_UART=1` if you want the EEPROM's own messages on the UART.)
`BOOT_ORDER=0xf21`: read **right to left**: 1 = SD, 2 = network, f = start over. So SD first, then TFTP. With no card, it falls through to the network.

## 3. Change the EEPROM configuration
### Option A: script ✅ (written; the live apply was **not** run, the equivalent manual steps were)
```bash
rpi eeprom                         # = rpi4-setup/eeprom-apply.sh bootconf.txt : copies it to the Pi, applies, reboots
rpi eeprom my.conf --no-reboot     # your own file, reboot later
```
### Option B: by hand on the Pi (uses its installed tools)
```bash
ssh rpi4
sudo -E rpi-eeprom-config --edit        # opens $EDITOR, applies on save, asks for reboot
# or from a file:
sudo rpi-eeprom-config --config bootconf.txt --out /tmp/pieeprom-new.bin /lib/firmware/raspberrypi/bootloader-2711/default/pieeprom-*.bin
sudo rpi-eeprom-update -d -f /tmp/pieeprom-new.bin
sudo reboot                             # the update is flashed by the bootloader on this reboot
```
After the reboot verify: `sudo rpi-eeprom-config`.

### Frequently used settings
| Key | Meaning |
|---|---|
| `BOOT_UART=1` | Bootloader prints on UART (115200). Currently 0 here |
| `BOOT_ORDER` | Nibbles, right to left: 1 SD, 2 network, 3 RPIBOOT, 4 USB-MSD (SSD/stick), 5 BCM-USB-MSD, 6 NVMe, 7 HTTP, **e** stop, **f** restart. Examples: `0xf41` SD then USB SSD; `0xf14` USB first; `0xf2` network only |
| `TFTP_IP` | Server IP, skips DHCP-provided next-server |
| `TFTP_PREFIX` | 0 = none, 1 = **serial number** directory (multi-Pi: `/srv/.../<8hex>/`), 2 = custom string |
| `TFTP_PREFIX_STR` | The custom prefix when `TFTP_PREFIX=2` |
| `DHCP_TIMEOUT`, `DHCP_REQ_TIMEOUT`, `TFTP_FILE_TIMEOUT` | Network timeouts (ms) |
| `NET_INSTALL_ENABLED=1` | Allow the network-install flow |
| `USB_MSD_STARTUP_DELAY`, `USB_MSD_DISCOVER_TIMEOUT` | Slow SSDs need more time (🧪) |
| `WAKE_ON_GPIO`, `POWER_OFF_ON_HALT`, `PSU_MAX_CURRENT` | Power behaviour |
| `FREEZE_VERSION=1` | Keep this bootloader from being replaced |
Full list: https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#raspberry-pi-4-boot-eeprom (also `man rpi-eeprom-config`).

## 4. Update/downgrade the bootloader
```bash
ssh rpi4 'sudo rpi-eeprom-update -l'          # list available releases (channels: default, latest, beta)
ssh rpi4 'sudo rpi-eeprom-update -a'          # install the pending update on the next reboot
ssh rpi4 'sudo raspi-config nonint do_boot_rom'   # choose channel (menu: raspi-config → Advanced → Bootloader Version)
ssh rpi4 'sudo rpi-eeprom-update -d -f /lib/firmware/raspberrypi/bootloader-2711/latest/pieeprom-2025-XX-XX.bin'   # specific file
```
Releases are in the `raspberrypi/rpi-eeprom` GitHub repo (`firmware-2711/…/pieeprom-*.bin`, `recovery.bin`).

## 5. Recovery: bricked or wrong EEPROM (needs an SD card) 🧪
Used when a bad `BOOT_ORDER` makes the Pi unbootable, or you want a clean slate. Not run on this hardware.
1. On the laptop, format an SD card FAT32.
2. Download `rpi-eeprom` release, copy to the card **`recovery.bin`, `pieeprom.upd`** and `pieeprom.sig` (from `rpi-eeprom-digest -i pieeprom.upd -o pieeprom.sig`). Easiest: **Raspberry Pi Imager → Choose OS → Misc utility images → Bootloader → SD Card Boot**. 
3. Insert the card with the Pi **powered off**, power on. Green LED blinks fast steadily (and HDMI turns green) = success. Wait ~10 s, power off.
4. Remove the card. Boots with factory default config. Re-apply `bootconf.txt` through the normal method.
The bootloader flash is atomic: a power cut during an update does not brick the Pi in practice; the above is only for config mistakes.
Our setup cannot get stuck in the network loop: `BOOT_ORDER=0xf21` means an SD with Raspberry Pi OS always works as a fallback.

## 6. Stage-2 / GPU firmware (`start4.elf`, `fixup4.dat`) and config.txt
They live in the TFTP root with the other boot files (`/srv/rpi4/tftp`, which the profile scripts copy). `config.txt` is the control file; ours:
```
enable_uart=1
kernel=u-boot.bin
initramfs kernel8.img 0x2000000    # trick: the firmware loads the kernel into RAM for U-Boot
dtoverlay=hello,message=...        # overlays (see 10)
arm_64bit=1
```
Debug options: `uart_2ndstage=1` (firmware messages on UART), `dtdebug=1` (DT merge log, read with `sudo vclog -m` / `sudo vcdbg log msg`),
`boot_delay=…`, `disable_splash=1`, `avoid_warnings=1`, `force_turbo=1` (stops frequency scaling), `arm_freq=1800 over_voltage=6` (overclock: cooling needed!).
Check the result: `vcgencmd get_config arm_freq`, `vcgencmd measure_clock arm`, `vcgencmd get_throttled` (0x0 = healthy).

### Updating firmware files
```bash
cd /tmp && git clone --depth 1 https://github.com/raspberrypi/firmware.git     # large; or download a release tarball
cp firmware/boot/{start4.elf,fixup4.dat,start4x.elf,fixup4x.dat,start4cd.elf,fixup4cd.dat,start4db.elf,fixup4db.dat} /srv/rpi4/linux/custom/tftp/
```
Keep the firmware files and the kernel/overlays from matching releases: `pull-build.sh` copies the kernel's own DTBs/overlays, the elf/dat come from the installed image. A very new kernel with very old firmware is the usual cause of "firmware doesn't know the overlay/DTB parameters".
`start4.elf` is the standard; `start4x` adds codec support, `start4cd` is cut-down (less GPU memory), `start4db` is debug. Pick via `start_file=` and `fixup_file=` in `config.txt`.

## 7. "I want to modify the ROM"
* **BootROM**: impossible, mask-programmed. OTP bits (`vcgencmd otp_dump`, `bootloader` OTP) are one-time-programmable; do not touch.
* **EEPROM IPL**: configuration only (section 3), not source-modifiable; an alternative is to skip it entirely with U-Boot SPL on SD, which would be a different, much more involved project.
* To replace stages that you *can* own: U-Boot ([13](13-uboot-modify.md)), kernel ([11](11-kernel-customization.md)), DTB ([10](10-device-tree.md)).

## 8. Problems
| Symptom | Fix |
|---|---|
| `rpi-eeprom-update: not found` | `sudo apt install rpi-eeprom` (Pi OS Bookworm: preinstalled) |
| Config applied but old values shown | Not rebooted: the flash happens during the next boot |
| `vcgencmd: not found / can't open /dev/vcio` | Not root or not on the Pi; netbooted rootfs needs `libraspberrypi-bin` |
| No bootloader output on UART | `BOOT_UART=1` not active, wires, baud 115200 |
| Bootloader says `Network boot: ... Failed` / loops | TFTP server down (`systemctl status tftpd`), wrong `TFTP_IP`, cable; `BOOT_ORDER` ends in `f` so it retries |
| Bootloader finds files but `start4.elf` unsupported | Mix of old firmware and new files; use matching release |
| Undervoltage (`get_throttled` ≠ 0) | Use a 5 V/3 A PSU and a short cable |
