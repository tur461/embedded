# 15 Images and flashing: SD card, USB SSD, NVMe-in-USB

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Goal: a **standalone** disk with your kernel, DTBs, overlays, modules and rootfs changes, that boots without the laptop.
Network-boot (the daily dev loop) is in [04](04-netboot-bringup.md); this is for deploying.

## 1. Quick path ✅ (file image tested; device write and Pi boot **not** tested)
```bash
cd ~/works/embedded/rpi4-setup
sudo ./make-image.sh -s 2048 ~/rpi-custom.img         # file image, 2 GiB free space in root
sudo ./make-image.sh -p prebuilt -z out.img           # from the stock profile, compressed with xz
sudo ./make-image.sh /dev/sdX                          # straight to a device (asks to confirm; -y skips)
rpi image ~/rpi-custom.img                             # same via the CLI
```
It builds a 256 MiB FAT boot partition + ext4 root from `/srv/rpi4/<profile>`, and on the *copy* only:
cmdline → `root=PARTUUID=…-02 rootfstype=ext4 rootwait` (no NFS), `config.txt` loses `kernel=u-boot.bin` and the `initramfs` line, `kernel8.img` is gunzipped,
fstab is rewritten, and the NetworkManager "eth0 unmanaged" netboot drop-in is removed. The profile itself is not changed.
Check a file image without a Pi: `sudo losetup -Pf --show out.img` → `fsck.ext4 -fn /dev/loopXp2`, `mount`, look; `sudo losetup -d /dev/loopX`.

**Identify the right device**: `lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT`. Writing to the wrong disk destroys it. Removable media show `usb`/`mmc`; your system disk is `nvme0n1`.

## 2. Make the Pi boot from the medium
The EEPROM decides (see [14](14-eeprom-ipl-firmware.md)):
| Medium | `BOOT_ORDER` | Notes |
|---|---|---|
| SD card | `0xf21` (current) | SD first, then network |
| USB SSD/stick | `0xf14` (USB first, then network) or `0xf41` | the Pi 4 has a USB-boot capable bootloader since 2020 |
| NVMe (in a USB bridge) | as USB | direct M.2 only on CM4/Pi 5 (`6`) |
| Network again | `0xf2` | |
Apply with `rpi eeprom my.conf` (edit `BOOT_ORDER` in a copy of `bootconf.txt`). With the current `0xf21` an SD card with the image boots right away; with no card it netboots.
USB SSDs behind some UASP bridges are unstable: if boot or I/O hangs, add `usb-storage.quirks=VID:PID:u` to `cmdline.txt` (find IDs with `lsusb`) 🧪.

## 3. Manual method (what `make-image.sh` automates)
```bash
# 1 partition: 256M FAT (boot) + rest ext4
sudo parted -s /dev/sdX mklabel msdos mkpart primary fat32 4MiB 260MiB mkpart primary ext4 260MiB 100% set 1 lba on
sudo mkfs.vfat -F32 -n bootfs /dev/sdX1 ; sudo mkfs.ext4 -L rootfs /dev/sdX2
# 2 copy
sudo mount /dev/sdX2 /mnt && sudo mkdir -p /mnt/boot/firmware && sudo mount /dev/sdX1 /mnt/boot/firmware
sudo rsync -aHAX --numeric-ids /srv/rpi4/linux/custom/rootfs/ /mnt/
sudo rsync -rt /srv/rpi4/linux/custom/tftp/ /mnt/boot/firmware/
# 3 edit /mnt/boot/firmware/cmdline.txt: root=PARTUUID=$(sudo blkid -s PARTUUID -o value /dev/sdX2) rootfstype=ext4 rootwait  (drop nfsroot/ip=)
#   edit config.txt: delete kernel=u-boot.bin and the initramfs line. fstab: LABEL=bootfs /boot/firmware vfat defaults 0 2
sudo umount -R /mnt; sync
```
If you boot with U-Boot (on SD) keep `kernel=u-boot.bin`; you then also need a `boot.scr`/`extlinux.conf` and a U-Boot built with SD env support 🧪. The plain firmware→kernel path above is simpler and what the script does.

## 4. Other ways to get an image
| Task | Command |
|---|---|
| Official image to SD | Raspberry Pi Imager (`yay -S rpi-imager`) or `xzcat 2025-xx.img.xz \| sudo dd of=/dev/sdX bs=4M status=progress conv=fsync` |
| Write a `.img` | `sudo dd if=out.img of=/dev/sdX bs=4M status=progress conv=fsync && sync` |
| Write an `.img.xz` | `xzcat out.img.xz \| sudo dd of=/dev/sdX bs=4M status=progress conv=fsync` |
| Faster, skips empty blocks | `sudo bmaptool copy out.img /dev/sdX` (`yay -S bmap-tools`; make map with `bmaptool create out.img > out.bmap`) |
| Back up a card | `sudo dd if=/dev/sdX bs=4M status=progress \| xz -T0 > backup.img.xz` |
| Use the stock image as base | `xz -dk img.xz; sudo losetup -Pf --show img; mount p2, p1` then copy into `/srv/rpi4/linux/prebuilt` (done once by the project; see [16](16-new-setup-and-new-pis.md)) |
| Shrink a card image | `pishrink.sh` (GitHub: Drewsif/PiShrink) |

## 5. Customising the rootfs before flashing
Everything you put into `/srv/rpi4/linux/custom/rootfs` (netboot root) ends up in the image.
```bash
sudo chroot /srv/rpi4/linux/custom/rootfs /bin/bash            # needs qemu-user-static + binfmt for arm64 on x86: sudo pacman -S qemu-user-static qemu-user-static-binfmt  🧪
# lighter, no chroot: edit files directly under /srv/rpi4/linux/custom/rootfs/etc, /home/..., systemd units (use symlinks into /etc/systemd/system/multi-user.target.wants)
# or install via the running netbooted Pi, which IS this rootfs:  ssh rpi4 'sudo apt install -y htop'
```
Typical additions: your modules (`./build-module.sh examples/hello --install`), an SSH key (`~/.ssh/authorized_keys`), `/etc/hostname`, WiFi (`nmcli` on the Pi), systemd services, apps under `/opt`, the `userconfig.service` mask (`finalize-profile.sh` does it).
Re-run `rpi image` afterwards; the image always reflects the current tree.

## 6. Grow, resize and verify
```bash
sudo losetup -Pf --show out.img            # loopX
sudo e2fsck -f /dev/loopXp2 && sudo resize2fs /dev/loopXp2 8G          # or: truncate -s +4G out.img; sudo parted out.img resizepart 2 100%
# on first boot of a real card: sudo raspi-config nonint do_expand_rootfs ; reboot   (or  growpart /dev/mmcblk0 2 && resize2fs /dev/mmcblk0p2)
sudo cmp <(sudo head -c $(stat -c%s out.img) /dev/sdX) out.img && echo identical      # verify a written card
```

## 7. Problems
| Symptom | Fix |
|---|---|
| Pi ignores the card | `BOOT_ORDER` lacks `1`; card not seated; `config.txt`/`start4.elf` missing on partition 1 |
| Rainbow screen, no boot | Firmware files absent or kernel missing; check partition 1 has `start4.elf fixup4.dat kernel8.img bcm2711-rpi-4-b.dtb` |
| Kernel panic: `VFS: Unable to mount root fs` | PARTUUID in `cmdline.txt` wrong (`blkid`), `rootwait` missing, SD driver missing in the kernel |
| Boots but `/` is read-only | fstab/`rw` missing in cmdline, or fsck fail: `fsck.ext4 -f` |
| Hangs on `Waiting for root device` from USB | Slow SSD: add `rootdelay=10`; UAS quirk above; use a powered hub |
| `sudo ./make-image.sh` says not a block device/profile | Pass an absolute `/dev/sdX`; check profile with `ls /srv/rpi4` |
| Wi-Fi / hostname / SSH keys not in the image | They live in the rootfs; add them first |
| Image is huge | `-s 256`, `-z`; or `zerofree`/`fstrim` then `pishrink` |
