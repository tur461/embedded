# Network boot bring-up

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

This page is the end-to-end walkthrough: starting from a stock Raspberry Pi OS SD
image and a blank `/srv/rpi4` tree (built in [02](02-host-tftp-nfs.md)), get all the
way to a Pi that boots with **no SD card at all**, fetching its kernel over TFTP and
mounting its entire root filesystem over NFS. If [03-pi-configuration](03-pi-configuration.md)'s
EEPROM step isn't done yet, do that first — without `BOOT_ORDER` including network boot,
none of this page's steps 6+ will do anything.

Two profiles get built this way: `linux/prebuilt` (an unmodified, known-good fallback —
**never** hand-edit anything inside it once it works) and `linux/custom` (your own
kernel/drivers, seeded as a copy of `prebuilt`). This page produces `prebuilt`; `custom`
is produced the same way and then updated going forward via
[05-build-and-deploy](05-build-and-deploy.md).

## Step-by-step: cold Pi → working Linux shell over NFS

### 1. Get a known-good source image
Source used here: official Raspberry Pi OS Lite arm64,
`2026-12-05-raspios-trixie-arm64-lite.img.xz` from `downloads.raspberrypi.com`
(sha256 `995fcc1c…1a2b` verified), kernel `6.18.65+rpt-rpi-v8`. Download it onto the
laptop and verify the checksum before trusting it:
```bash
# always verify, a corrupted image produces confusing failures much later
cd /srv/rpi4/downloads
sha256sum -c <image>.img.xz.sha256
xz -d <image>.img.xz
```

### 2. Extract its boot partition + rootfs into the `prebuilt` profile
```bash
# as root: loop-mount the two partitions of the stock image, copy them out
L=$(losetup --find --show -P /srv/rpi4/downloads/<image>.img)
mount -o ro ${L}p1 /mnt/rpi-b; mount -o ro ${L}p2 /mnt/rpi-r
rsync -a /mnt/rpi-b/ /srv/rpi4/linux/prebuilt/tftp/
rsync -aAXH --numeric-ids --exclude='/boot/firmware/*' /mnt/rpi-r/ /srv/rpi4/linux/prebuilt/rootfs/
umount /mnt/rpi-b /mnt/rpi-r; losetup -d $L
```
`-aAXH --numeric-ids` preserves ACLs/xattrs/hardlinks and raw uid/gid numbers exactly —
important since this rootfs will later be exported over NFS to a system that must see
the same numeric owners it would see on a real SD card.

### 3. Turn the extracted files into a netboot image
```bash
# PI_USER/PI_PASS/PI_PUBKEY are required; everything else has sane defaults (see the script header)
sudo PI_USER=tur461 PI_PASS='...' PI_PUBKEY=~/.ssh/id_ed25519.pub \
  ./rpi4-setup/finalize-profile.sh linux/prebuilt
```
What it actually changes (verbatim from the script, grouped):

- **Boot partition (`tftp/`)** — rewrites `cmdline.txt` to point at the NFS root and
  drop the SD-specific `resize`/`root=PARTUUID`:
  ```bash
  echo "console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=$SERVER_IP:$ROOT,vers=3,tcp,rsize=65536,wsize=65536 rw ip=$PI_IP::$GW:255.255.255.0:$PI_HOST:eth0:off rootwait" > "$BOOT/cmdline.txt"
  sed -i 's/^auto_initramfs=.*/#&/' "$BOOT/config.txt"
  ```
  No initramfs is needed because the stock kernel already has `NFS_FS`, `ROOT_NFS`,
  `IP_PNP` built in (checked against `config-6.18.65+rpt-rpi-v8`). It also enables the
  UART (`enable_uart=1`) and creates `tftp/ssh` to re-enable SSH on first boot.
- **Root filesystem (`rootfs/`)**:
  ```bash
  sed -i -E '\#^PARTUUID=.*[[:space:]]+/(boot/firmware)?[[:space:]]#d' "$ROOT/etc/fstab"
  printf '[keyfile]\nunmanaged-devices=interface-name:eth0\n' > "$ROOT/etc/NetworkManager/conf.d/99-nfsroot.conf"
  mkdir -p "$ROOT/etc/cloud" && touch "$ROOT/etc/cloud/cloud-init.disabled"
  systemctl --root="$ROOT" mask userconfig.service
  ```
  In order: stops the SD-card fstab entries from being mounted/fsck'd, stops
  NetworkManager from reconfiguring the interface the root filesystem depends on
  (which would otherwise cause the Pi to lose its own root mid-boot), skips cloud-init
  (which expects the normal SD boot partition and would hang), and masks the
  first-boot "create a user" wizard — **this one matters a lot**: without it, boot
  waits roughly 5.5 minutes for a user to type something on the (disconnected) HDMI
  console (the first netboot took 5 min 42 s; with it masked, 22 s).
  The user account (`tur461`, sudo+hardware groups, your SSH pubkey) is created
  directly instead, and SSH host keys/`ssh.service` are generated/enabled.

The `custom` profile is produced identically, just pointed at
`/srv/rpi4/linux/custom/rootfs` instead — see
[05-build-and-deploy](05-build-and-deploy.md#kernel-version) for how it diverges from
there on.

### 4. Make `prebuilt` the live TFTP profile
```bash
sudo ./rpi4-setup/use-profile.sh linux/prebuilt   # or: rpi profile linux/prebuilt
```

### 5. Open the serial console (optional but recommended for the first attempt)
Wire up a 3.3V USB-serial adapter as in [06-serial-console](06-serial-console.md) and
leave `rpi term` (or `picocom -b 115200 /dev/ttyUSB0`) running in another terminal —
the very first netboot is the single most useful time to actually watch what happens.

### 6. Power off, remove the SD card, power on
`BOOT_ORDER=0xf21` tries SD first — with the card still inserted, you will just boot
the SD install again and conclude (wrongly) that netboot isn't working.
```bash
ssh rpi4 'sudo poweroff'   # if the SD install is currently running
# physically remove the SD card now, then reconnect power
```

### 7. Watch it come up
The EEPROM bootloader requests a DHCP lease, fetches `start4.elf`/`config.txt`/
`kernel8.img`/DTBs from `192.168.0.5` over TFTP, the kernel mounts the NFS root
(`nfsroot=192.168.0.5:/srv/rpi4/linux/prebuilt/rootfs`) and the Pi comes up answering
on `192.168.0.10`.
```bash
# from the laptop, once it should be up:
ssh rpi4   # user tur461
```

### 8. Confirm it's actually net-booted, not something else
```bash
# on the Pi: root must be the NFS export, not a local SD/eMMC device
ssh rpi4 'findmnt /'
# expect: SOURCE 192.168.0.5:/srv/rpi4/linux/prebuilt/rootfs, FSTYPE nfs
```

### 9. If it doesn't come up
Go to the serial console from step 5 and read the boot log directly, and on the
laptop watch the server side live:
```bash
journalctl -u tftpd -f               # does the Pi's TFTP request even arrive?
sudo tcpdump -i wlp0s20f3 port 69    # confirm packets at the wire level
```
See the Troubleshooting table below and [19-troubleshooting](19-troubleshooting.md) for
the fuller, cross-profile version.

### 10. Recovery: put the SD card back
The SD install's own config is completely untouched by any of this — reinserting it
and power-cycling returns you to exactly where you started.

## Status (netboot verified 2026-12-05)
The Pi booted from the prebuilt profile over TFTP+NFS: `findmnt /` shows the NFS root.
Its SSH host key differs from the SD install, so run `ssh-keygen -R 192.168.0.10` when
switching between SD and netboot (otherwise `ssh` refuses to connect, complaining the
host key changed).

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| Pi boots the SD install every time | SD card still inserted — `BOOT_ORDER=0xf21` always tries it first | Physically remove the SD card before testing netboot |
| `journalctl -u tftpd -f` shows nothing at all when the Pi powers on | EEPROM `BOOT_ORDER`/`TFTP_IP` not applied yet, or still staged pending reboot | Re-check [03-pi-configuration](03-pi-configuration.md), confirm with `sudo rpi-eeprom-config` over serial |
| TFTP requests arrive but the Pi never gets further than EEPROM/firmware stage | `use-profile.sh` never run, so `/srv/rpi4/tftp/` is empty or serving the wrong profile | `cat /srv/rpi4/tftp/.profile`; re-run `rpi profile linux/prebuilt` |
| Kernel panics with `VFS: Unable to mount root fs` | `/etc/exports` missing the entry, `exportfs -ra` not run, or `cmdline.txt`'s `nfsroot=` doesn't match an actual export | Compare `cat .../tftp/cmdline.txt` against `exportfs -v` output |
| Boot takes 5+ minutes and then drops to a getty asking to create a user | `userconfig.service` wasn't masked (profile wasn't finalized with `finalize-profile.sh`, or it ran against a *new* unmodified image copy) | Re-run `finalize-profile.sh` against that profile |
| `ssh rpi4` refuses with "REMOTE HOST IDENTIFICATION HAS CHANGED" | Netboot's generated SSH host keys differ from the SD install's (expected — see Status above) | `ssh-keygen -R 192.168.0.10` |
| Networking comes up but then drops mid-boot | NetworkManager reconfigured `eth0` because `99-nfsroot.conf` is missing (a hand-copied profile that skipped `finalize-profile.sh`) | Confirm `rootfs/etc/NetworkManager/conf.d/99-nfsroot.conf` exists and marks `eth0` unmanaged |
| `findmnt /` shows an `ext4`/SD device, not NFS | Actually SD-booted (see first row), or `root=/dev/nfs` was overwritten by hand-editing `cmdline.txt` | Re-check `cmdline.txt` matches step 3's template |
