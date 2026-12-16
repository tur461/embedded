# Network boot bring-up

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## Prebuilt profile (prepared)
Source: official Raspberry Pi OS Lite arm64, `2026-12-05-raspios-trixie-arm64-lite.img.xz` from `downloads.raspberrypi.com` (sha256 `995fcc1c…1a2b` verified), kernel `6.18.65+rpt-rpi-v8`.

How it was extracted (root):
```
L=$(losetup --find --show -P /srv/rpi4/downloads/<image>.img)
mount -o ro ${L}p1 /mnt/rpi-b; mount -o ro ${L}p2 /mnt/rpi-r
rsync -a /mnt/rpi-b/ /srv/rpi4/linux/prebuilt/tftp/
rsync -aAXH --numeric-ids --exclude='/boot/firmware/*' /mnt/rpi-r/ /srv/rpi4/linux/prebuilt/rootfs/
umount /mnt/rpi-b /mnt/rpi-r; losetup -d $L
```
Then `rpi4-setup/finalize-profile.sh linux/prebuilt` (run with `PI_USER`, `PI_PASS`, `PI_PUBKEY` env) turns it into a netboot image:
- `tftp/cmdline.txt`: `console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.0.5:/srv/rpi4/linux/prebuilt/rootfs,vers=3,tcp rw ip=192.168.0.10::192.168.0.1:255.255.255.0:rpi:eth0:off rootwait`
  (the stock `resize` and `root=PARTUUID` were dropped; the static address is set by the kernel).
- `tftp/config.txt`: `auto_initramfs` commented out. The kernel has `NFS_FS`, `ROOT_NFS`, `IP_PNP` built in (checked in `config-6.18.65+rpt-rpi-v8`), so no initramfs is needed.
- `tftp/ssh` created.
- `rootfs/etc/fstab`: SD `/` and `/boot/firmware` entries removed.
- `rootfs/etc/NetworkManager/conf.d/99-nfsroot.conf`: `eth0` unmanaged, so NetworkManager doesn't reconfigure the interface carrying the root filesystem.
- cloud-init disabled (`/etc/cloud/cloud-init.disabled`): it expects the SD boot partition. The user is created directly: `tur461` (sudo and hardware groups, same password as the SD install, laptop's SSH key in `authorized_keys`).
- `userconfig.service` (the Pi OS first-boot user wizard) is masked: without it, boot waits ~5.5 min for a user on tty1 (the first netboot took 5 min 42 s; now 22 s).
- SSH host keys generated, `ssh.service` enabled, hostname `rpi`.

The `custom` profile was seeded as a copy of `prebuilt` and finalized the same way, with `nfsroot` pointing at `/srv/rpi4/linux/custom/rootfs`.

## First network boot
1. `rpi4-setup/use-profile.sh linux/prebuilt` (already active).
2. Shut down the Pi, **remove the SD card** (the boot order tries SD first), power on.
3. The bootloader gets a DHCP lease, fetches files from `192.168.0.5` over TFTP, the kernel mounts the NFS root and the Pi comes up on `192.168.0.10`. Login: `ssh rpi4` (user `tur461`).
4. Check `findmnt /` shows `192.168.0.5:/srv/rpi4/linux/prebuilt/rootfs`.
5. If it fails, use a 3.3V USB-serial adapter on GPIO14/15 at 115200 baud, and on the laptop `journalctl -u tftpd -f` / `sudo tcpdump -i wlp0s20f3 port 69`.

Put the SD card back to return to the SD install (its config is untouched).

## Status (netboot verified 2026-12-05)
The Pi booted from the prebuilt profile over TFTP+NFS: `findmnt /` shows the NFS root. Its SSH host key differs from the SD install, so run `ssh-keygen -R 192.168.0.10` when switching between SD and netboot.
