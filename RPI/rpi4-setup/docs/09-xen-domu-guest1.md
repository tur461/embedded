# Xen domU guest ("guest1")

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **hardware-verified, working.** `guest1` boots NFS-root as a Xen
domU under dom0, is reachable at its own IP over routed (proxy-ARP)
networking, and streams live telemetry to the host. See "Hardware
verification" below for the three real issues hit and fixed along the way
(SD-card boot priority, a bridging approach that crashed dom0, and a
toolstack/hypervisor version mismatch).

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
(`06-qnx-hypervisor.md`) were encountered here, since Xen's ARM guest model
doesn't share that software-emulated-GICv3 code path the same way. The real
issues hit instead were networking-approach and toolstack-version related
(see "Hardware verification" below) — none of them were hangs requiring a
physical power cycle to *diagnose* (though one did require one to
*recover* from).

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

## Hardware verification

Verified working end to end. Getting here required three real fixes beyond
the original plan:

### 1. SD card boot priority

The Pi's physical boot media was the QNX Hypervisor **SD card**
(`06-qnx-hypervisor.md` — QNX was migrated off netboot to SD-card boot
earlier in this project). `rpi4-setup/bootconf.txt`'s `BOOT_ORDER=0xf21`
tries SD card (digit `1`) before network (digit `2`) — no EEPROM reflash
needed, but the SD card had to be **physically removed** for the Pi to
ever reach netboot at all. After `sudo ./switch-os.sh to xen/dom0` and a
power-cycle with the card out, dom0 booted and was SSH-reachable at
`192.168.0.10` (plain Debian/Raspberry Pi OS, unlike QNX).

### 2. Networking: routed, not bridged (bridging crashed dom0)

The original plan bridged `eth0` into a new `xenbr0` and moved dom0's own
IP onto the bridge (`vif = ['bridge=xenbr0']` in `guest1.cfg`). **This
crashed dom0 outright** the first time it was tried: dom0's own rootfs is
itself NFS-root *over eth0*, and the brief connectivity gap while the IP
moved from `eth0` to `xenbr0` was enough to hang the board hard enough to
trigger a watchdog reboot (no persistent journal survived to show the exact
panic). Lesson: **never flush/move the IP of an NFS-root dom0's own
interface**, even briefly, for any reason.

Fixed by switching to Xen's **routed** networking (`vif-route` hotplug
script) instead, which never touches `eth0`'s address at all:
- `guest1.cfg`'s `vif` line is now `vif = ['script=vif-route,ip=192.168.0.11']`.
- `vif-route` gives the new per-guest `vifX.Y` interface dom0's own IP with
  a `/32` mask and turns on `proxy_arp` on *that* vif.
- dom0 needs `net.ipv4.ip_forward=1` and `net.ipv4.conf.eth0.proxy_arp=1`
  for the other half (answering the LAN's ARP requests for `guest1`'s IP on
  eth0's side) — both are additive sysctls, set by
  `setup-guest-net-and-launch.sh` and persisted via
  `/etc/sysctl.d/99-xen-domu-routing.conf` and
  `/etc/NetworkManager/conf.d/99-nfsroot.conf` (the latter already
  unmanaged `eth0`; `xenbr0` was added to it too, though the bridge
  approach itself was abandoned).
- `guest1.cfg`'s kernel `ip=` gateway changed from the LAN router
  (`192.168.0.1`) to dom0's own address (`192.168.0.10`), since in routed
  mode dom0 is the guest's only next hop.

### 3. Toolstack/hypervisor version mismatch

Debian trixie's `xen-utils-4.20` package (the only version available) was
installed into dom0's rootfs (see item 5, "What's built and staged" above), but
the running hypervisor was this project's hand-built **Xen 4.19.0**. Two
symptoms, in order:
- `xenstored`/`xenconsoled` wouldn't start — `/etc/init.d/xen` does a
  strict version match (`/usr/lib/xen-$(xl info version)`) and refused to
  run 4.20 binaries under a 4.19 hypervisor. Worked around with
  `ln -s /usr/lib/xen-4.20 /usr/lib/xen-4.19` — got the daemons running,
  but was only a band-aid.
- `xl create guest1.cfg` then failed with `libxl: error: ... LLC colors
  allocation failed: Function not implemented`. This is a *new* Xen 4.20
  toolstack feature (ARM cache/LLC coloring, `CONFIG_LLC_COLORING`) that
  libxl calls **unconditionally** during domain creation on ARM — and that
  Kconfig option doesn't exist at all in the Xen 4.19.0 source tree (added
  later). Setting `llc_colors=` explicitly in `guest1.cfg` did not help;
  the call isn't configurable away.

  Real fix: **rebuilt the Xen hypervisor itself** at tag `RELEASE-4.20.4`
  (exact match to the installed `xen-utils-4.20.4`), via the existing
  `scripts/xen/build-xen.sh` (needed an explicit
  `XEN_TARGET_ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-` — a stale
  `xen/xen/.config` left over from switching tags had defaulted to x86 and
  had to be removed first), then `scripts/xen/build-dom0-blob.sh` to
  re-stage `xen-dom0-blob.bin` (old 4.19 blob backed up temporarily, later
  removed during cleanup - recoverable by rebuilding at tag `RELEASE-4.19.0`
  if ever needed). After `sudo ./switch-os.sh to xen/dom0`
  (needed again — editing the profile source tree doesn't touch the live
  `/srv/rpi4/tftp/` copy until re-run) and a power-cycle, `xl info` reported
  `xen_version: 4.20.4` and `xl create guest1.cfg` succeeded immediately,
  no symlink hack needed.

### A fourth, smaller fix: rootfs ownership

`guest1`'s rootfs had `/home/tur461` owned by `root:root` instead of UID
`1001` (a side effect of the manual seeding/finalization steps run as root
— `rsync -a` normally preserves ownership, but something in the module-copy
detour mentioned above didn't). This made `sshd`'s `StrictModes` silently
reject public-key auth and fall back to a password prompt. Fixed with
`chown -R 1001:1001 .../rootfs/home/tur461` (no reboot needed — NFS-root,
takes effect immediately).

### Final verified state

```
$ ping 192.168.0.11            # from the host laptop, via dom0's proxy-ARP
$ ssh tur461@192.168.0.11 uname -a
Linux guest1 6.18.66-xen-domu-guest1+ ... aarch64 GNU/Linux
$ tail -1 /var/log/rpi-apps/xen-domu-guest1-{cpp,rust}.log
{"source":"xen-domu-guest1-cpp","uptime_s":114.2,"cpu_pct":45.82,...}
{"source":"xen-domu-guest1-rust","uptime_s":114.2,"cpu_pct":45.82,...}
```

`xl list` on dom0 shows both `Domain-0` and `guest1`; `xl console guest1`
attaches to its serial console (Ctrl-] to detach).

This makes `guest1` the reference template for any future additional domU
guests (`guest2`, etc.) — the kernel, deploy scripts, routed-networking
approach, and app-source-labeling mechanism are all already
generic/reusable; only the rootfs seed, IP (`/etc/exports`), and `xl`
config name would need to change per guest.

## Known remaining items

- No custom `dtb=` was needed — the default Xen-generated minimal guest
  device tree was sufficient for `HVC_XEN` console + NFS-root networking.
- dom0's `dom0_mem=1024M` leaves roughly 1536M-ish of the Pi 4's typical 2-4GB
  for Xen + all domUs combined (exact total depends on which Pi 4 RAM
  variant is in use) — fine for one 512MB guest, worth revisiting if more
  guests are added later.
- The guest isn't started automatically on dom0 boot —
  `setup-guest-net-and-launch.sh guest1` has to be run manually (over SSH
  or console) after each dom0 boot. Could be wired into a dom0 systemd
  unit if guest1 needs to be always-on.
- `/srv/rpi4/xen/dom0/rootfs`'s toolstack install was (harmlessly)
  duplicated onto the build machine's own (non-served) copy of the same
  path during initial exploration — not cleaned up, doesn't affect
  anything since that copy is never NFS-served to the Pi.

