# Laptop: TFTP + NFS server

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Set up by `rpi4-setup/setup-host.sh` (run as root, idempotent).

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

## Switching the boot profile
`rpi4-setup/use-profile.sh linux/prebuilt|linux/custom|qnx/native|qnx/hypervisor|xen/dom0` rsyncs
`/srv/rpi4/<profile>/tftp/` into `/srv/rpi4/tftp/` (the marker `/srv/rpi4/tftp/.profile` records
which). TFTP can't follow symlinks out of its `--secure` root, so a copy is used instead of a
link. Edit files in the profile dir, then re-run the script. (`xen/domu/guest1` is not switched
this way - see its README; it's started from inside dom0, not via the TFTP root.)

## Services
- Packages: `nfs-utils`, `tftp-hpa`.
- TFTP: `tftpd.service` (a drop-in at `/etc/systemd/system/tftpd.service.d/override.conf` sets `Type=simple` and `in.tftpd --foreground --listen --secure --umask 022 /srv/rpi4/tftp`). `tftpd.socket` is disabled (it conflicts with the service).
  The unit is `Type=forking` by default, so `--foreground` without the `Type=simple` override makes systemd time out.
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
- Dedicated storage: `qnx/native/rootfs` and `qnx/hypervisor/rootfs` are bind-mounted from
  `/mnt/data/rpi4-qnx-nfs/{native,hypervisor}` (a separate, mostly-empty partition on this
  laptop) rather than living on the root filesystem - see `/etc/fstab`. Each profile has its own
  isolated storage.
- Firewall: `ufw` is inactive. Allow rules for 69/udp, 111 and 2049 from `192.168.0.0/24` exist in case it is enabled.

## Verify
```
systemctl status tftpd nfs-server; exportfs -v
cd /tmp && tftp 192.168.0.5 -c get cmdline.txt        # TFTP
ssh rpi4 'sudo mount -t nfs -o vers=3,tcp 192.168.0.5:/srv/rpi4/linux/prebuilt/rootfs /tmp/m && ls /tmp/m'   # NFS
```
Both were tested and work. The Pi needed `nfs-common` installed for the mount test (not needed for kernel NFS-root boot).
