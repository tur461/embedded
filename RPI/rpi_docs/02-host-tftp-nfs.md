# Laptop: TFTP + NFS server

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/why

Network boot needs two very old, very simple protocols working together: **TFTP**
(Trivial File Transfer Protocol — the Pi's firmware/bootloader uses it to fetch
`start4.elf`, `config.txt`, `kernel8.img`, DTBs and overlays, because it's small enough
to fit in boot ROM/EEPROM code) and **NFS** (Network File System — once Linux is
running, the kernel mounts its entire root filesystem over the network instead of from
an SD card). This page sets both of them up on the laptop (`192.168.0.5`), which plays
the role of "boot server" for every OS profile in this project. Everything here is
produced by one idempotent script, `rpi4-setup/setup-host.sh` — read its comments
before running it, since it is safe to re-run but not risk-free to run blind.

```bash
# one-time (or re-run any time, it's idempotent): sets up TFTP+NFS for all profiles
sudo ./rpi4-setup/setup-host.sh
# override any default, e.g. a different NFS/TFTP root or client IP:
sudo PI_IP=192.168.0.10 GUEST_IP=192.168.0.11 SUBNET=192.168.0.0/24 BASE=/srv/rpi4 ./rpi4-setup/setup-host.sh
```
It auto-detects the distro's package manager (`pacman`/`apt-get`/`dnf`) and installs
`nfs-utils`/`tftp-hpa` (names vary per distro — see the script for all three branches).
Only the Arch branch has actually been run and verified on real hardware for this
project; the Debian/Ubuntu and Fedora branches follow each distro's normal packaging
but have not been exercised here.

## Directory layout (`/srv/rpi4`)
```
/srv/rpi4/
├── downloads/            original images (img.xz + sha256, extracted .img)
├── tftp/                 LIVE TFTP root (what the Pi fetches); copy of one profile's tftp/
├── linux/                Linux profiles: kernel + initrd-less NFS-root boot (fully working)
│   ├── prebuilt/         files from the official Raspberry Pi OS Lite image, unmodified kernel
│   │   ├── tftp/         boot partition files (firmware, kernel8.img, DTBs, overlays, cmdline.txt, config.txt)
│   │   └── rootfs/       NFS root, exported to the Pi
│   └── custom/           your own kernel / DTBs / drivers
│       ├── tftp/
│       └── rootfs/       (seeded as a copy of prebuilt/rootfs; custom modules go in here)
└── qnx/                  QNX profiles: staging area, not yet populated (needs your own QNX
                           SDP/BSP - see qnx/native/README.md and qnx/hypervisor/README.md)
    ├── native/
    │   ├── tftp/         will hold the IFS boot image (ifs-rpi4.raw/.ui), not kernel+initrd+cmdline
    │   └── rootfs/       exported but NOT used for booting; QNX has no nfsroot equivalent -
    │                     fs-nfs3 mounts it post-boot for extra storage, if/when you want it.
    │                     Backed by dedicated storage: bind-mounted from
    │                     /mnt/data/rpi4-qnx-nfs/native (see /etc/fstab), verified working
    │                     with a real NFSv3 mount/read/write test.
    └── hypervisor/
        ├── tftp/         reserved; the only verified Hypervisor bring-up procedure so far is
        │                 SD-card based, not netboot - see qnx/hypervisor/README.md
        └── rootfs/       reserved, same fs-nfs3 post-boot-mount idea as native. Backed by its
                          own dedicated storage (/mnt/data/rpi4-qnx-nfs/hypervisor, separate
                          from native's), also verified working.
└── xen/                  Xen hypervisor profiles: genuinely open source (Apache-2.0, no
                           registration needed, unlike QNX) - see xen/dom0/README.md and
                           xen/domu/guest1/README.md. Not yet populated.
    ├── dom0/              the privileged first VM Xen starts; just a normal Linux kernel, so
    │   ├── tftp/         it can NFS-root exactly like linux/custom. Will hold the Xen
    │   │                 hypervisor binary + dom0's Linux kernel Image + config.txt/cmdline.txt.
    │   └── rootfs/       dom0's NFS root, exported to the Pi's usual IP (192.168.0.10)
    └── domu/
        └── guest1/        first unprivileged guest VM (planned: Linux, NFS-rooted
            ├── boot/      independently over its own virtual NIC). NOT a TFTP/U-Boot boot
            │             profile - started from inside dom0 via `xl create` once dom0 works.
            │             boot/ stages the guest's kernel Image for xl to reference.
            └── rootfs/    exported at a placeholder IP (192.168.0.11) until the guest's real
                          virtual-NIC IP is assigned by whatever Xen bridge config is built.
```
Linux profiles are self-contained: each profile's `cmdline.txt` points at its own rootfs
(`nfsroot=192.168.0.5:/srv/rpi4/linux/<profile>/rootfs`). QNX and Xen profiles mirror the same
`tftp/`+`rootfs/` shape for script consistency where it applies - see the READMEs under `qnx/`
and `xen/` for what actually goes in each and how their boot models differ from Linux's.

`setup-host.sh` is what actually creates this tree (as the invoking root user, with
`OWNER=${SUDO_USER:-tur461}` owning the TFTP-visible parts):
```bash
mkdir -p "$TFTP_DIR" "$BASE"/downloads \
  "$BASE"/linux/{prebuilt,custom}/{tftp,rootfs} \
  "$BASE"/qnx/{native,hypervisor}/{tftp,rootfs} \
  "$BASE"/xen/dom0/{tftp,rootfs} "$BASE"/xen/domu/guest1/{boot,rootfs}
chown -R "$OWNER": "$TFTP_DIR" "$BASE"/downloads "$BASE"/linux/{prebuilt,custom}/tftp \
  "$BASE"/qnx/{native,hypervisor}/tftp "$BASE"/xen/dom0/tftp "$BASE"/xen/domu/guest1/boot
chmod -R a+rX "$TFTP_DIR"
```
Note `rootfs/` directories are **not** chowned to the owner — they stay root-owned
because they get populated by root-run `rsync`/extraction steps later (see
[04-netboot-bringup](04-netboot-bringup.md) and [05-build-and-deploy](05-build-and-deploy.md)).

## Switching the boot profile
`rpi4-setup/use-profile.sh linux/prebuilt|linux/custom|qnx/native|qnx/hypervisor|xen/dom0` rsyncs
`/srv/rpi4/<profile>/tftp/` into `/srv/rpi4/tftp/` (the marker `/srv/rpi4/tftp/.profile` records
which). TFTP can't follow symlinks out of its `--secure` root, so a copy is used instead of a
link. Edit files in the profile dir, then re-run the script. (`xen/domu/guest1` is not switched
this way - see its README; it's started from inside dom0, not via the TFTP root.)

```bash
# the whole script, for reference (16 lines total):
sudo ./rpi4-setup/use-profile.sh linux/custom       # single-Pi layout: /srv/rpi4/tftp/
sudo ./rpi4-setup/use-profile.sh linux/custom a1b2c3d4   # multi-Pi layout: /srv/rpi4/tftp/a1b2c3d4/
```
The optional serial argument is for the `TFTP_PREFIX=1` multi-Pi EEPROM layout (see
[03-pi-configuration](03-pi-configuration.md)); this project's single Pi uses
`TFTP_PREFIX=0`, so no serial is needed day to day. Easiest in practice:
`rpi profile linux/custom` (the `rpi` wrapper calls this script with sudo for you).

## Services
- Packages: `nfs-utils`, `tftp-hpa`.
- TFTP: `tftpd.service` (a drop-in at `/etc/systemd/system/tftpd.service.d/override.conf` sets `Type=simple` and `in.tftpd --foreground --listen --secure --umask 022 /srv/rpi4/tftp`). `tftpd.socket` is disabled (it conflicts with the service).
  The unit is `Type=forking` by default, so `--foreground` without the `Type=simple` override makes systemd time out.
  ```bash
  # the actual drop-in setup-host.sh writes on Arch/Fedora
  cat > "/etc/systemd/system/$UNIT.d/override.conf" <<EOF
  [Service]
  Type=simple
  ExecStart=
  ExecStart=$BIN --foreground --listen --secure --umask 022 $TFTP_DIR
  EOF
  ```
  `--secure` chroots `in.tftpd` into `$TFTP_DIR`, so it can never read/write outside
  `/srv/rpi4/tftp` even if asked to — this is why `use-profile.sh` *copies* files in
  rather than relying on symlinks that would resolve outside the chroot.
- NFS: `nfs-server.service`; `/etc/exports`:
  ```
  /srv/rpi4/linux/prebuilt/rootfs    192.168.0.10(rw,sync,no_subtree_check,no_root_squash)
  /srv/rpi4/linux/custom/rootfs      192.168.0.10(rw,sync,no_subtree_check,no_root_squash)
  /srv/rpi4/qnx/native/rootfs        192.168.0.10(rw,sync,no_subtree_check,no_root_squash)
  /srv/rpi4/qnx/hypervisor/rootfs    192.168.0.10(rw,sync,no_subtree_check,no_root_squash)
  /srv/rpi4/xen/dom0/rootfs          192.168.0.10(rw,sync,no_subtree_check,no_root_squash)
  /srv/rpi4/xen/domu/guest1/rootfs   192.168.0.11(rw,sync,no_subtree_check,no_root_squash)
  ```
  Restricted to the relevant client IP. Change the IP if an address changes (`exportfs -ra` to reload).
  The `qnx/*` exports are reserved for post-boot use (see above); they are not required for QNX to boot.
  `xen/domu/guest1`'s `192.168.0.11` is a placeholder until the guest's real virtual-NIC IP exists.
  `no_root_squash` is required because the Pi's root filesystem contains files owned by
  `root` that must stay root-owned over NFS (e.g. `/etc/shadow`); without it every
  root-owned access on the Pi gets remapped to `nobody` and breaks normal boot/login.
- Dedicated storage: `qnx/native/rootfs` and `qnx/hypervisor/rootfs` are bind-mounted from
  `/mnt/data/rpi4-qnx-nfs/{native,hypervisor}` (a separate, mostly-empty partition on this
  laptop) rather than living on the root filesystem - see `/etc/fstab`. Each profile has its own
  isolated storage.
- Firewall: `ufw` is inactive. Allow rules for 69/udp, 111 and 2049 from `192.168.0.0/24` exist in case it is enabled.

## Verify
```bash
systemctl status tftpd nfs-server; exportfs -v
# fetch a known file by TFTP, from the laptop itself
cd /tmp && tftp 192.168.0.5 -c get cmdline.txt
# mount an export by hand from the Pi, confirm it's readable
ssh rpi4 'sudo mount -t nfs -o vers=3,tcp 192.168.0.5:/srv/rpi4/linux/prebuilt/rootfs /tmp/m && ls /tmp/m'
```
Both were tested and work. The Pi needed `nfs-common` installed for the mount test (not needed for kernel NFS-root boot).

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| `systemctl status tftpd` shows `start-pre` / times out | Packaged unit is `Type=forking`, but `in.tftpd --foreground` never forks | Confirm the `Type=simple` drop-in actually landed: `systemctl cat tftpd` should show it merged in |
| TFTP `get` from the Pi times out but works from the laptop itself | `--secure` chroot means a *relative* path inside `$TFTP_DIR` is required — an absolute host path will never resolve | Request files by their path *inside* `/srv/rpi4/tftp/`, not the full host path |
| `tftpd.socket` keeps re-activating the old config | Socket-activation unit wasn't disabled, so it races the service unit | `systemctl disable --now tftpd.socket` (setup-host.sh does this, but only on first run) |
| Pi can't mount NFS root at boot (`VFS: Unable to mount root fs`) | `/etc/exports` entry missing/wrong IP, or `exportfs -ra` was never run after editing | `exportfs -v` to see what's actually exported; re-run `exportfs -ra` after any edit |
| NFS mount works from the laptop's own IP but not the Pi's | Export line is restricted to a specific client IP (`192.168.0.10(...)`) and the Pi changed address | Re-check addressing in [01-network-and-hosts](01-network-and-hosts.md); update the export and `exportfs -ra` |
| `setup-host.sh` run a second time duplicates `/etc/exports` lines | Shouldn't happen — it `grep -qxF`-checks before appending — but hand edits to that file can break the exact-match check | Diff `/etc/exports` against the script's expected lines; remove duplicates manually |
| ufw enabled later and netboot suddenly breaks | TFTP (69/udp), NFS (2049/tcp+udp) and portmapper (111) need explicit allow rules once ufw is active | `sudo ufw allow from 192.168.0.0/24 to any port 69,111,2049` |
