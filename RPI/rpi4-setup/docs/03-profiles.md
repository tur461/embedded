# Profiles

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Layout: `/srv/rpi4/{linux,qnx,xen}/<profile>/{tftp,rootfs}`, live TFTP root
at `/srv/rpi4/tftp/` (profile switch = `rsync -a --delete <profile>/tftp/ /srv/rpi4/tftp/`,
see `rpi4-setup/use-profile.sh`). Current profiles:
- `linux/custom` — working Linux NFS-root netboot (baseline, active by default).
- `qnx/native` — QNX Neutrino IFS boot (TFTP only, NFS used post-boot for extra storage).
- `qnx/hypervisor` — QNX Hypervisor (SD-card boot initially, see `06-qnx-hypervisor.md`).
- `xen/dom0` — Xen + dom0 Linux, NFS-root dom0 (same mechanism as `linux/custom`).
- `xen/domu/guest1` — Xen guest (domU), software-complete (kernel, rootfs,
  `xl` config, apps all staged) at IP `192.168.0.11`; hardware boot not yet
  attempted — see `09-xen-domu-guest1.md`.

`/etc/exports` already has entries for all rootfs dirs above. QNX's
`qnx/native` and `qnx/hypervisor` rootfs dirs are bind-mounted from
`/mnt/data/rpi4-qnx-nfs/{native,hypervisor}` (dedicated spare partition, see
`/etc/fstab`) and are NOT boot roots — QNX's `fs-nfs3` mounts them after boot
for extra storage only.
