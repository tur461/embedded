# Xen domU guest ("guest1")

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **software-complete, staged on dom0, hardware boot not yet
attempted** (the Pi's physical boot media is currently the QNX Hypervisor
SD card, not the Xen dom0 netboot profile — see "Testing on hardware"
below for what's needed first).

This is the first unprivileged Xen guest (`domU`), started *from inside*
dom0 once dom0 itself has booted (see `05-xen-dom0.md`) and Xen's `xl`
toolstack is available. Unlike `linux/*`, `qnx/*` and `xen/dom0`, this is
**not** a TFTP/U-Boot boot profile — there is no `tftp/` directory for it,
only a kernel `Image` + rootfs staged at `/srv/rpi4/xen/domu/guest1/` and a
copy of the kernel + `xl` config placed directly in dom0's own rootfs
(`/root/xen-guests/guest1/`) so `xl create` can find them without needing a
second NFS mount from inside dom0.

Like `xen/dom0`, this is plain mainstream Linux-as-a-Xen-guest functionality
(NFS-root boot + a `virtio`-free, pure-PV/PVH ARM guest type) — none of the
exotic per-vdev interrupt hangs seen with QNX Hypervisor
(`06-qnx-hypervisor.md`) are expected here, since Xen's ARM guest model
doesn't share that software-emulated-GICv3 code path the same way.

## What's built and staged

1. **Guest kernel** — `6.18.66-xen-domu-guest1+`, built on the build machine
   from the same `~/works/embedded/rpi-linux` source tree used for
   `linux/custom`, via:
   ```sh
   OUT=~/works/embedded/out-xen-domu-guest1 \
   FRAGDIR=~/works/embedded/kernel-fragments-domu-guest1 \
   LOCALVER=-xen-domu-guest1 \
   bash build-kernel.sh
   ```
   using a new fragment,
   `kernel-fragments-domu-guest1/xen-domu-guest.config` — the domU
   counterpart to `kernel-fragments/xen-dom0.config`: guest-side `CONFIG_XEN`
   + `CONFIG_XEN_PVHVM` + frontend drivers (`XEN_BLKDEV_FRONTEND`,
   `XEN_NETDEV_FRONTEND`) + the paravirtual console (`CONFIG_HVC_XEN`,
   `CONFIG_HVC_XEN_FRONTEND`), **without** `CONFIG_XEN_DOM0`/
   `CONFIG_XEN_PRIVILEGED_GUEST`.
   - Xen's ARM guest loader needs the **uncompressed** `arch/arm64/boot/Image`
     (not the gzip `Image.gz`/`kernel8.img` our RPi-firmware TFTP profiles
     use — Xen's domain builder does not gunzip it) — staged at
     `/srv/rpi4/xen/domu/guest1/boot/Image`.
   - Kernel modules installed to
     `/srv/rpi4/xen/domu/guest1/rootfs/usr/lib/modules/6.18.66-xen-domu-guest1+/`.

2. **Guest rootfs** — `/srv/rpi4/xen/domu/guest1/rootfs`, seeded as a full
   copy of `linux/custom/rootfs` (same base userland/apps), then adjusted
   the same way `finalize-profile.sh` adjusts any new Linux profile:
   hostname `guest1`, `/etc/hosts` updated, NetworkManager told to leave
   `eth0` unmanaged (`/etc/NetworkManager/conf.d/99-nfsroot.conf`),
   cloud-init disabled, `userconfig.service` masked, fresh unique SSH host
   keys regenerated (the naive full-rootfs copy would otherwise duplicate
   `linux/custom`'s host keys, which works but is confusing in
   `known_hosts`), `ssh.service` enabled. Exported over NFS at
   `192.168.0.11` — `/etc/exports` already had this entry staged from
   before this work started.

3. **`xl` domain config** — `rpi4-setup/scripts/xen/guest1.cfg` (also copied
   to dom0's own rootfs at `/root/xen-guests/guest1/guest1.cfg`): 512MB RAM,
   1 vCPU, `vif = [ 'bridge=xenbr0' ]`, NFS-root `extra=` cmdline identical
   in spirit to the bare-metal profiles' `cmdline.txt`, just with guest1's
   own IP. No `disk=` line (NFS root) and no `dtb=` line (Xen auto-generates
   a minimal guest device tree for ARM guests with no passthrough hardware).

4. **dom0-side bridging + launch script** —
   `rpi4-setup/scripts/xen/setup-guest-net-and-launch.sh` (POSIX `/bin/sh`,
   copied to dom0's rootfs at `/root/xen-guests/setup-guest-net-and-launch.sh`):
   creates the `xenbr0` Linux bridge, enslaves `eth0` to it, moves dom0's own
   IP from `eth0` to `xenbr0` (so dom0 keeps its network identity post-bridge),
   then runs `xl create` on `guest1.cfg`. Unlike the QNX hang scenarios, a
   mistake here is recoverable from the Pi's own console without a power
   cycle — worst case, dom0's SSH session drops for a moment while the IP
   moves from `eth0` to `xenbr0` and needs reconnecting.

5. **`xl`/`xenstore` toolstack installed into dom0's rootfs** — the dom0
   kernel already had `CONFIG_XEN_DOM0`/backend driver support, but the
   **userland** `xl`/`xenstored`/`xenconsoled` binaries were missing (the
   dom0 rootfs is a Raspberry Pi OS / Debian 13 "trixie" base, not a
   from-scratch Xen dom0 image). Installed via `apt` inside a `qemu-aarch64-
   static` chroot of the dom0 rootfs (same trick as cross-arch Docker
   buildx):
   ```sh
   sudo cp /usr/bin/qemu-aarch64-static /srv/rpi4/xen/dom0/rootfs/usr/bin/
   sudo mount --bind /dev  /srv/rpi4/xen/dom0/rootfs/dev
   sudo mount --bind /proc /srv/rpi4/xen/dom0/rootfs/proc
   sudo mount --bind /sys  /srv/rpi4/xen/dom0/rootfs/sys
   sudo cp /etc/resolv.conf /srv/rpi4/xen/dom0/rootfs/etc/resolv.conf
   sudo chroot /srv/rpi4/xen/dom0/rootfs /usr/bin/qemu-aarch64-static /bin/bash -c \
     'apt-get update && apt-get install -y --no-install-recommends \
      xen-utils-4.20 xenstore-utils bridge-utils'
   # then unmount /dev /proc /sys and remove the copied resolv.conf
   ```
   Debian's `xen-utils-4.20` package pulls in `xen.service` (wraps
   `/etc/init.d/xen start`, which starts `xenstored`+`xenconsoled`),
   enabled by default — no extra systemd wiring needed for the toolstack
   daemons themselves, only the bridge (step 4).

   **Gotcha discovered**: the build machine and the host laptop each keep
   their own independent local copy of `/srv/rpi4/...` (synced between them
   by the project's sync scripts) — but only the **host laptop's** copy is
   actually served over NFS to the Pi (`nfsroot=192.168.0.5:...`, and
   192.168.0.5 is the laptop, not the build machine). The toolstack install
   was first (mistakenly) run against the build machine's copy, which has
   no effect on what the Pi actually boots — redone correctly against the
   host laptop's copy. If you repeat this chroot trick, always target the
   copy on the machine whose IP appears in `nfsroot=`.

6. **Custom apps, source-label-aware** — the same `cpp/linux` and
   `rust/sysinfo_poller_linux` binaries used by `xen/dom0` now also runs
   unmodified on `guest1`. Both apps' previously-hardcoded `SOURCE`
   constant was changed to a default that can be overridden by the
   `SYSINFO_POLLER_SOURCE` environment variable (see
   `rpi4-custom-apps/README.md`), so the same compiled binary can report a
   different log-capture source name per domain instead of needing a
   separate build per guest. Installed into `guest1`'s rootfs via the new
   `rpi4-custom-apps/deploy/xen-domu/install.sh <rootfs-path> <guest-name>`,
   which renders `sysinfo-poller-{cpp,rust}.service` from `.tmpl` files with
   `Environment=SYSINFO_POLLER_SOURCE=xen-domu-<guest-name>-{cpp,rust}`
   baked in — run as
   `install.sh /srv/rpi4/xen/domu/guest1/rootfs guest1` for this guest.
   dom0's own already-deployed binaries were refreshed in place too (the
   env-var change is backward compatible — unset, they fall back to the
   original `xen-dom0-{cpp,rust}` labels, so dom0's behavior is unchanged).

## Testing on hardware (not yet done)

The Pi's physical boot media is currently the QNX Hypervisor **SD card**
(`06-qnx-hypervisor.md` — QNX was migrated off netboot to SD-card boot
earlier in this project). Getting back to Xen dom0 + this guest requires:

1. `sudo rpi4-setup/use-profile.sh xen/dom0` on the host laptop (points the
   live TFTP root at the Xen dom0 blob/U-Boot env).
2. Power-cycle the Pi **and** make sure it actually attempts network boot
   instead of SD-card boot — the Pi 4's EEPROM boot order may try the SD
   card first; if so, either temporarily remove the SD card or adjust the
   EEPROM boot order (`rpi-eeprom-config`) before power-cycling. This has
   not been investigated/attempted yet this session.
3. Once dom0 is up (SSH-reachable at `192.168.0.10`, unlike QNX — this is
   plain Debian/Raspberry Pi OS), `scp`/copy
   `rpi4-setup/scripts/xen/setup-guest-net-and-launch.sh` is already staged
   in dom0's rootfs at `/root/xen-guests/` (baked in at the NFS-root level,
   so it's simply already there on first boot) — run it as root:
   ```sh
   /root/xen-guests/setup-guest-net-and-launch.sh guest1
   ```
4. Verify: `xl list` shows `guest1`; `xl console guest1` attaches to its
   serial console; `/var/log/rpi-apps/xen-domu-guest1-{cpp,rust}.log` on the
   host laptop shows live JSON lines once the guest finishes booting and its
   `sysinfo-poller` services start.

If this works, `guest1` becomes the reference template for any future
additional domU guests (`guest2`, etc.) — the kernel, deploy scripts, and
app-source-labeling mechanism are all already generic/reusable; only the
rootfs seed, IP (`/etc/exports`), and `xl` config name would need to change.

## Known remaining items

- Hardware boot of this guest is untested (see above — needs the SD-card
  vs. netboot EEPROM boot-order question resolved first).
- No `dtb=` override has been tested; if the default Xen-generated guest
  device tree turns out to be insufficient (e.g. missing a property the
  `HVC_XEN` console or NFS/virtual-net stack expects), a custom guest DTB
  may need to be built, mirroring `xen/dom0`'s `build-dom0-dtb.sh`
  experience.
- `xenbr0` bridging has only been written/reviewed, not run on real
  hardware — the IP-migration-from-eth0-to-bridge0 step in particular is
  the part most likely to need small fixes on first real attempt (exact
  `ip`/`brctl` command availability, systemd-networkd vs. ifupdown
  interference, etc.).
- dom0's `dom0_mem=1024M` leaves roughly 1536M-ish of the Pi 4's typical 2-4GB
  for Xen + all domUs combined (exact total depends on which Pi 4 RAM
  variant is in use) — fine for one 512MB guest, worth revisiting if more
  guests are added later.
