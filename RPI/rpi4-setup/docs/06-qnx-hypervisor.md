# QNX Hypervisor

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **host + guest boot fully working, hardware-verified.**
Persistent guest disk (`virtio-blk`) is **fully working, hardware-verified**
(formatted, mounted, wrote/read a file, no hang). Guest-to-host networking
(`virtio-net`) **comes up link-wise (IPs assigned, no hang on either
side) but `ping` does not work in either direction** — this has been
investigated extensively (host-side `vp0` TX failure isolated, seven
different remedies tried, all failed identically) and is documented as a
known open issue rather than resolved (see "Guest-to-host networking"
below). The root cause of the *original* hangs on both of these (which
cost several power cycles across earlier sessions) is now understood: the
RPi4/BCM2711 only has **GICv2** hardware, and this guest's default GICv3
interrupt delivery was running fully software-emulated — adding `vdev gic
version 2` to the guest's `.qvmconf` fixes this. The Hypervisor host boots
on the RPi4 (EL1 host mode active), and a QNX guest VM boots cleanly under
it to its own shell, launched via `qvm`. Getting here took three separate
fixes across several sessions — entitlement, a size-triggered netboot
regression, and a boot-mode switch — all documented below so the whole
path is reproducible from scratch.

## What is this, and why does it exist?

A **hypervisor** lets one physical board run multiple isolated operating
system instances ("guests") at once, each believing it owns the hardware.
**QNX Hypervisor** is QNX's own type-1 hypervisor: a thin host image boots
directly on the RPi4's silicon, and then launches one or more **guest VMs**
on top of it via `qvm`, each guest itself running a full QNX Neutrino
kernel inside a sandbox built from virtualized devices (**vdevs**) —
virtual serial console, virtual network card (`virtio-net`), virtual disk
(`virtio-blk`), etc. This profile proves the project's RPi4 can host
genuine OS-level virtualization, not just switch between single bare-metal
OS images like the other four profiles do.

This is meaningfully different from the other profiles in two ways worth
internalizing before anything else:

- **It does not netboot.** Every other profile in this project boots over
  TFTP; this one boots straight off an SD card (see "Why SD-card boot"
  below for exactly why that had to change).
- **There are two separate IFS images involved, not one.** A "host" image
  (the hypervisor itself, booted by firmware) and a completely separate
  "guest" image (an ordinary-looking QNX IFS, but built from a different
  BSP, that `qvm` loads and runs *inside* a VM once the host is already
  up). Confusing which one you're rebuilding/redeploying is an easy
  mistake — see the Troubleshooting table near the end of this doc.

## TL;DR — how to reproduce a working guest boot today

1. Build machine: `scripts/qnx/build-hypervisor-guest-ifs.sh guest-1 --out <dir>`
   → `qnx800-guest-1.ifs`.
2. Host: copy that `.ifs` + a `.qvmconf` (see "Guest config file" below) into
   `/srv/rpi4/qnx/hypervisor/rootfs/` (NFS-exported, `192.168.0.0/24`).
3. Host: the Hypervisor **host** image boots from the **SD card**, not TFTP
   (see "Why SD-card boot" below) — `scripts/qnx/deploy-hypervisor-sdboot.sh`
   stages the files; copying them onto the card is still a manual step (see
   "Flashing the SD card").
4. On the Pi (QNX host shell, over serial): `fs-nfs3 &` then
   `mount -t nfs 192.168.0.5:/srv/rpi4/qnx/hypervisor/rootfs /var/qnx-storage`.
5. `cd /var/qnx-storage && qvm @qnx800-guest-1.qvmconf` — note the **leading
   `@`**; `qvm qnx800-guest-1.qvmconf` (no `@`) fails with
   `Unknown option 'qnx800-guest-1.qvmconf'`. This is qvm's actual syntax
   (confirmed from its embedded usage strings, see "qvm argument syntax"
   below) — it is *not* documented anywhere obvious.
6. The guest boots to `[armv8 guest QNX 8.x guest 1]%` — a full QNX 8.0
   shell, isolated under the hypervisor, with its own GICv3 vCPU view,
   devf-ram filesystem, DHCP client, sshd attempt, qconn, and a shell.

## Build (host image, on the build machine)

- Base: same `~/qnx/sdp/qnx800` RPi4 BSP used for QNX native (see
  `docs/04-qnx-native.md`).
- Build file: `~/qnx/sdp/qnx800/bsp/images/rpi4-hypervisor.build` — the
  native `rpi4.build` plus `-Q enable,el1-host` on the `startup-bcm2711-rpi4`
  line (enables Hypervisor host mode — RPi4 can't do VHE/EL2-host cleanly,
  so EL1-host is the only mode that works on this board) plus the
  `qvm`/`vpctl` binaries and `vdev-*`/`mods-vdevpeer-net` shared libraries
  once the Hypervisor packages are installed (see "Entitlement" below).
- Built via `mkifs` exactly like the native image: `build-ifs.sh hypervisor`
  (build-machine script) — **but see the caveat below**: that script's
  `-u reg` → `-u arg` rewrite is only correct for the old netboot path; for
  the current SD-boot path you want `-u reg` *unchanged*. Either call
  `mkifs` directly without going through the `-go.build` rewrite step, or
  use a plain `mkifs -v -r../prebuilt rpi4-hypervisor.build ifs-rpi4-hypervisor-guest.raw`.
- **Known build-machine environment gotcha** (cost a full debugging session
  to find): several BSP board-specific prebuilt binaries
  (`startup-bcm2711-rpi4`, `wdtkick`, `devc-serminiuart`,
  `devb-sdmmc-bcm2711`, `devc-serpl011`, `i2c-bcm2711`, `mbox-bcm2711`,
  `gpio-bcm2711`, `spi-bcm2711`, `gpio_hw_bcm2711.so`, `libdma-bcm2711.a`,
  `libstartup.a`) exist under `bsp/prebuilt/aarch64le/` but `mkifs` actually
  looks for host files under `$QNX_TARGET/aarch64le/` (tied to `$QNX_TARGET`,
  **not** `$PATH` — PATH-based fixes don't work). If `mkifs` fails with
  `Host file 'startup-bcm2711-rpi4' not available`, fix it once with:
  ```
  rsync -a "$QNX_SDP/bsp/prebuilt/aarch64le/" "$QNX_TARGET/aarch64le/"
  chmod +x "$QNX_TARGET/aarch64le"/{sbin,bin,usr/lib,lib/dll,boot/sys}/* 2>/dev/null || true
  ```
  This is a permanent fix for this build machine — it only needs doing once.

## Entitlement / package install (the first blocker — now resolved)

Running an actual guest VM needs the separate `qvm`/`vpctl` userspace
binaries and the Hypervisor guest BSPs — these are **not** part of the base
SDP. Getting them installed took two rounds of troubleshooting across two
sessions:

**Round 1 (misdiagnosed as a QNX CDN bug):** installing
`com.qnx.qnx800.target.hypervisor.group` (and dependents) via
`qnxsoftwarecenter_clt -installPackage` returned `FileNotFoundException` for
every artifact in the only version range compatible with our installed
microkernel (`3.6.0.00802T202608071638L`). This looked like a broken/retracted
CDN artifact — a support report was drafted (still kept for the record at
[`support/qnx-hypervisor-8.0-broken-artifact.md`](support/qnx-hypervisor-8.0-broken-artifact.md),
now marked resolved/superseded at the top) and the work was paused pending a
QNX response.

**Round 2 (actual root cause: per-account entitlement, not a CDN bug):**
picking this back up, the real cause was found: QNX's catalog marks packages
needing an interactive EULA/entitlement click-through with an
`id` suffix `__unavail__<N>` and `properties.unavailable.reason =
"interactivefailure"` in the cached catalog — this is the literal source of
QSC's "inaccessible: insufficient entitlements or missing click-through
Agreements" message. There's no headless/CLI way to accept this. Comparing
two myQNX accounts on this build machine showed the difference directly: the
default account (`...@renesas.com`, SDP 8.0 Partner seat) was missing
Hypervisor entitlement; a second account (`tur461.er@gmail.com`, SDP 8.0
Education seat) already had it. **Fix**: switched
`qnxsoftwarecenter_clt -myqnx.user/-myqnx.password` to the entitled account,
ran `-syncLicenseKeys`, then installed cleanly:
`com.qnx.qnx800.target.hypervisor.{core,extras,svm,vdev.devel,libhyp,group}`
and `com.qnx.qnx800.bsp.hypervisor_guest_{arm,x86}`. QNX Hypervisor is a
separately-licensed product (confirmed on QNX's own licensing page) — it is
*not* automatically bundled with every SDP tier, contrary to the original
assumption.

Side effect worth remembering: this changed the build machine's *active*
license-key set from the Partner seat to the Education seat — matters only
if a future QSC operation unexpectedly behaves as if entitlements changed.

**Illustrative example of what the failure actually looked like** (based on
the real `qnxsoftwarecenter_clt` error class described above — exact
wording may vary by SDP version):
```sh
qnxsoftwarecenter_clt -source "QNX Software Center" \
  -installPackage com.qnx.qnx800.target.hypervisor.group
# -> FileNotFoundException: artifact not found for
#    com.qnx.qnx800.target.hypervisor.core/3.6.0.00802T202608071638L
```
and the entitlement gap itself was visible directly in the cached catalog
JSON (illustrative — exact cache path/field names depend on SDP version,
but this is the shape of what was actually found):
```sh
grep -A2 'hypervisor.core' ~/.qnx/qnxsoftwarecenter/*/catalog*.json | grep -i unavail
# -> "id": "...__unavail__3",
#    "properties": { "unavailable.reason": "interactivefailure", ... }
```
Switching accounts and re-syncing is what actually fixed it:
```sh
qnxsoftwarecenter_clt -myqnx.user tur461.er@gmail.com -myqnx.password '***' \
  -syncLicenseKeys
qnxsoftwarecenter_clt -installPackage \
  com.qnx.qnx800.target.hypervisor.core,com.qnx.qnx800.target.hypervisor.extras,\
com.qnx.qnx800.target.hypervisor.svm,com.qnx.qnx800.target.hypervisor.vdev.devel,\
com.qnx.qnx800.target.hypervisor.libhyp,com.qnx.qnx800.target.hypervisor.group,\
com.qnx.qnx800.bsp.hypervisor_guest_arm,com.qnx.qnx800.bsp.hypervisor_guest_x86
```

## The second blocker: a size-triggered networking regression on netboot

Once `qvm`/`vpctl`/`vdev-*` were added to the host IFS (growing it from
~37.37MB to ~37.9–43.6MB depending on exact content), the **previously
working TFTP/U-Boot netboot path for this profile broke**: `io-sock` failed
silently ("Address family not supported by protocol family", or the process
exited 0 with nothing resident), and/or the board got stuck in a
"Starting devf-ram filesystem..." USB-retry loop. This took most of a
session to properly characterize:

- **Ruled out device-tree corruption**: every boot log — including the
  known-good pre-qvm baseline — showed `ERROR: invalid fdt address
  0x00000002`. This is a harmless, pre-existing, *unrelated* cosmetic bug:
  U-Boot's `go 0x80000 ${fdt_addr}` passes `argc`/`argv` C-style into the
  entry point (leaving x0≈2, not a real address), but `startup-bcm2711-rpi4`
  was built with `-u reg` (register-mode, expecting x0=dtb pointer
  directly) — a mismatch present on *every* netboot-based boot of this
  profile, regardless of image size. (The SDK's own `Makefile` comment
  confirms `-u arg` is what the `go`/netboot path actually wants;
  `build-ifs.sh hypervisor`'s `-go.build` rewrite step exists because of
  this.)
- **Confirmed purely size-triggered, not content-triggered**: redeploying a
  zero-padding-only test image (no qvm/vdev content at all, just bytes added
  to cross the same size threshold) reproduced the exact same regression.
  A freshly-rebuilt, functionally-identical "baseline" image (made after
  fixing the build-machine environment bug above) also failed once it
  crossed into the ~38MB range, even though the *old* ~37.37MB baseline had
  worked — strong evidence of a hard size/address threshold somewhere in
  this board's custom U-Boot `qnxboot` netboot chain (likely a RAM/DMA
  addressing boundary for the SD/USB controllers, though the exact
  mechanism was never pinned down — bisection was abandoned once a fix was
  chosen, see below).
- **Decision**: rather than keep chasing the exact threshold on a path
  that's custom/fragile anyway, switched this profile's boot method
  entirely — see next section.

**What the regression actually looked like over serial** (illustrative,
based on the described symptoms — the exact byte counts/retry counts seen
varied run to run):
```
Starting devf-ram filesystem ...
Starting USB xHCI controller in the host mode (/dev/usb/*)...
Starting USB xHCI controller in the host mode (/dev/usb/*)...
Starting USB xHCI controller in the host mode (/dev/usb/*)...
[repeats indefinitely - no further progress, no crash, no reboot]
```
and comparing the staging vs. previously-working image sizes was the first
sanity check that pointed at "size", not "content":
```sh
ls -l /srv/rpi4/qnx/hypervisor/tftp/ifs-rpi4-hypervisor*.raw
# -rw-r--r-- 1 ... 39180288 ifs-rpi4-hypervisor-guest.raw   <- fails
# -rw-r--r-- 1 ... 37377536 ifs-rpi4-hypervisor.raw.bak      <- known-good baseline
```

## Why SD-card boot (the fix)

Found via `github.com/EhabMagdyy/QNX-Hypervisor` (a reference project): it
boots QNX Hypervisor on RPi4 via **direct SD-card firmware boot**
(`start4.elf`/`fixup4.dat`/`config.txt` with `kernel=`/`device_tree=`
pointing straight at the IFS), not U-Boot/TFTP netboot at all. Its build
file uses the same `-u reg` flag we already had — confirming `-u reg` is
*correct* for this boot mode (firmware passes the dtb pointer in x0,
Linux-boot-protocol style) and was only ever wrong for the U-Boot-`go`
netboot path.

Switching this profile to SD-card boot fully resolved the regression: no
FDT error, no retry loop, clean DHCP lease, working `ping`, `qvm`/`vpctl`
present and executable. The exact size-threshold mechanism in the old
netboot path remains unexplained — moot for this profile now, but worth
knowing if netboot for Hypervisor is ever revisited.

### Flashing the SD card

No SD-card reader was available for the host laptop, so the card was
flashed **through the Pi itself**: booted the Pi into the `linux/prebuilt`
profile (normal netboot, full Linux userland with disk tools), the card
(`/dev/mmcblk0`, 32GB) was then accessible from that running Linux over SSH:

```sh
# on the Pi, under linux/prebuilt, with the SD card inserted:
sudo mkfs.vfat -F 32 -n QNXBOOT /dev/mmcblk0p1
sudo mkdir -p /mnt/qnxboot && sudo mount /dev/mmcblk0p1 /mnt/qnxboot
# scp the 5 files staged by deploy-hypervisor-sdboot.sh onto the Pi, then:
sudo cp kernel8-qnx.img start4.elf fixup4.dat bcm2711-rpi-4-b.dtb config.txt /mnt/qnxboot/
sync && sudo umount /mnt/qnxboot
```

Then switch the Pi back to the `qnx/hypervisor` profile's firmware
expectations and power-cycle. **No EEPROM change was needed** —
`rpi4-setup/bootconf.txt`'s `BOOT_ORDER=0xf21` already prioritizes SD card
(digit `1`) ahead of network (digit `2`).

`config.txt` used (also written by `deploy-hypervisor-sdboot.sh`):
```
arm_64bit=1
enable_uart=1
force_turbo=1
device_tree=bcm2711-rpi-4-b.dtb
kernel=kernel8-qnx.img
```

Re-flashing after a new host-image build is a manual repeat of this
procedure for now — there's no reader-based one-step flash script yet (see
"Known remaining items" below).

**Confirm the right bytes actually made it onto the card** (cheap, always
worth doing before chasing a "boot doesn't change" mystery — the same
staging-vs-live lesson that bit `qnx/native` applies here, just with an SD
card instead of a TFTP root):
```sh
# on the host, before copying:
md5sum /srv/rpi4/qnx/hypervisor/sdboot/kernel8-qnx.img
# on the Pi under linux/prebuilt, after copying, before unmounting:
md5sum /mnt/qnxboot/kernel8-qnx.img
# the two must match
```

### Consequence: no more static IP from U-Boot env vars

SD-card boot bypasses U-Boot entirely, so the `ipaddr=`/`serverip=` env vars
from `u-boot/netboot.env` no longer apply — the Pi now gets a normal
DHCP-assigned address (observed: `192.168.0.53`) instead of the fixed
`192.168.0.10` other profiles use. Two things were done to cope with this:

1. Broadened the host's NFS export for this profile from
   `192.168.0.10(...)` to `192.168.0.0/24(rw,sync,no_subtree_check,no_root_squash,insecure)`
   in `/etc/exports` (`exportfs -arv` to reload) — the durable fix.
2. A manual `ifconfig genet0 192.168.0.10 netmask 255.255.255.0` was also
   used during testing to add a second, familiar static address alongside
   DHCP — this is **not persistent** (lost on reboot) and isn't required
   given fix #1; it's just what was used interactively while testing.

## Guest BSP and building the guest image

The piece that was missing for a long time: a guest VM needs its **own**
IFS, built from a **separate** "Hypervisor Guest ARM" BSP
(`com.qnx.qnx800.bsp.hypervisor_guest_arm`), not the host build file. That
package drops `BSP_hyp-guest-arm_be-800_SVN<rev>_JBN<build>.zip` under
`~/qnx/sdp/qnx800/bsp/`. Unzipped, it contains a complete, ready-to-use
guest BSP tree with:

- `images/guest-1/qnx800-guest-1.build` and matching `.qvmconf` (and a
  second `guest-2` pair, for a 2-guest demo) — a full-featured generic QNX
  guest image: `procnto-smp-instr`, `ksh`, `devc-virtio` console,
  `io-sock`/`dhcpcd`, `sshd`, `devc-pty`/`qconn`, all entirely IFS-resident
  (uses `devf-ram` for `/var`, same self-contained pattern as the host and
  native images — **no persistent disk is required just to boot**).
- `prebuilt/aarch64le/{sbin,boot/sys}/` — guest-specific binaries
  (`startup-armv8_fm`, `wdtkick`, `shmem-guest`) not present anywhere in the
  main `$QNX_TARGET` tree.

Build it with `scripts/qnx/build-hypervisor-guest-ifs.sh guest-1`, which
runs (after extracting the BSP zip once):
```
mkifs -v -aqnx800-guest-1 -r<bsp>/hyp-guest-arm/prebuilt -r$QNX_TARGET/aarch64le \
      qnx800-guest-1.build qnx800-guest-1.ifs
```
Both `-r` search roots are required: the guest-specific prebuilt dir (for
`startup-armv8_fm`/`wdtkick`/`shmem-guest`) *and* the main target tree (for
every ordinary QNX binary the generic build file references). Output:
~34MB `qnx800-guest-1.ifs`.

```sh
# on the build machine, after sourcing qnxsdp-env.sh (bash, not fish):
scripts/qnx/build-hypervisor-guest-ifs.sh guest-1 --out ~/bsp-qsc-prebuilt/images
# == mkifs -aqnx800-guest-1 -r.../hyp-guest-arm/prebuilt -r$QNX_TARGET/aarch64le qnx800-guest-1.build -> qnx800-guest-1.ifs ==
# -rwxr-xr-x 1 ... 35682304 qnx800-guest-1.ifs
# copied to /home/tur461/bsp-qsc-prebuilt/images/qnx800-guest-1.ifs
```

## Guest config file (`.qvmconf`)

The BSP ships a working example
(`bsp/hyp-guest-arm/images/guest-1/qnx800-guest-1.qvmconf`) but it assumes a
**second guest** (`qnx-guest-2`, for a guest-to-guest `virtio-net` peer) and
a host-side disk device (`/dev/qvmdisk0`, meant to be created via
`devb-ram` on the host) — more than needed for a first single-guest boot
test. The config actually used and verified working, deployed to
`/srv/rpi4/qnx/hypervisor/rootfs/qnx800-guest-1.qvmconf`, strips both of
those out:

```
system qnx-guest-1
ram 0x80000000,512M
cpu
load qnx800-guest-1.ifs

# RPi4/BCM2711 only has GICv2 hardware; without this line the guest runs
# GICv3 fully software-emulated, which is the real root cause of the
# virtio-net/virtio-blk hangs documented further below. Fixed/restored in
# QNX Hypervisor 8.0 build 549+ (see "GICv2 fix" note under "Guest-to-host
# networking" below).
vdev gic version 2

vdev pl011
        hostdev >-
        loc 0x1c090000
        intr gic:37

vdev virtio-console
        loc 0x20000000
        intr gic:42

vdev shmem
        loc 0x1c050000
        intr gic:38

vdev wdt-sp805
        loc 0x1c0f0000

vdev smmu

# Persistent guest disk - fully working now (see "Known remaining items").
vdev virtio-blk
        loc 0x1c0d0000
        intr gic:41
        hostdev qnx-guest-1-disk0.img
        name virtio-blk_qvmdisk0

# Guest-to-host networking - link comes up, but ping does not work; see
# "Guest-to-host networking" below for the full open-issue writeup.
vdev virtio-net
        loc 0x1c0c0000
        intr gic:40
        mac aa:aa:aa:aa:aa:01
        name p2p
        peer /dev/vdevpeers/vp0
        peerfeats checksum
```

This boots the guest to a clean shell, with virtio-blk fully confirmed
working and virtio-net link-up (but not `ping`-functional) — see "Known
remaining items".

## NFS mount for guest storage (on the Pi)

`fs-nfs3` isn't resident until started explicitly, and `/mnt` doesn't exist
in this minimal IFS (`mkdir /mnt` fails with "Function not implemented") —
use a path under `/var` instead:

```
fs-nfs3 &
mkdir -p /var/qnx-storage
mount -t nfs 192.168.0.5:/srv/rpi4/qnx/hypervisor/rootfs /var/qnx-storage
```

Confirmed via `mount` with no args afterwards:
```
ifs on / type ifs
/dev/fs9p0 on /var type flash
192.168.0.5:/srv/rpi4/qnx/hypervisor/rootfs on /var/qnx-storage type NFSv3
/dev/shmem on /dev/shmem type shmem
```

(The export is `192.168.0.0/24`-wide per the "no more static IP" note
above, so this works regardless of which DHCP address the Pi gets.)

## Guest-to-host networking (link up, but `ping` does not work — open issue, thoroughly investigated)

**Status: `vp0` (host) and `vtnet0` (guest) both come up cleanly with no
hang (the GICv2 fix below resolved that), but `ping` fails 100% of the
time in *both* directions. This has been investigated exhaustively across
many reboot cycles and is being documented as a known, unresolved issue
rather than chased further for now.** This is a much better state than
the original "reproducible hang" (see "Root cause of the original hangs:
GICv2" below) — at least the board stays fully usable and recoverable —
but actual data-plane connectivity has never been achieved.

### Diagnosis: the host's own `vp0` transmit path fails, not the guest

By starting `qvm` **backgrounded** (sacrificing guest console interactivity,
see the `qvm`-foreground gotcha further below) it's possible to keep host
shell access while the guest is up, and check host-side interface counters
directly. This produced the key finding:

- `vp0`'s `Ipkts` counter increments normally — frames sent *from* the
  guest *do* arrive at the host.
- `vp0`'s `Opkts` counter stays at **0** with `Oerrs` climbing on every
  attempt — the host's own outbound transmission back to the guest fails
  every single time.
- This was confirmed symmetric: pinging **from the host to the guest**
  directly reproduces the identical failure (100% loss, `Oerrs` climbing),
  proving the bug is in the host's `vp0` TX path itself, independent of
  which side initiates the ping.
- Each host-initiated transmit attempt correlates exactly 1:1 with a new
  `unsupported features (X, expecting Y)` warning in the console (verified
  by counting: 3 host-initiated pings produced exactly 3 new warnings).
  Guest-initiated-only traffic does **not** reliably produce new warnings
  in isolation, which initially led to incorrectly dismissing the warning
  as unrelated background noise — it is in fact tied specifically to the
  host's outbound path, not guest TX.

### Every remedy tried (all failed, same result every time)

All of the following were tried, individually and in several combinations,
across many fresh reboots. Every single one produced the identical
symptom: `vp0`/`vtnet0` both report `status: active` with correct IPs, the
`unsupported features (X, expecting Y)` warning appears on host-initiated
transmits, and `ping` is 100% packet loss in both directions.

1. `peerfeats 0x0003` — the value QNX's 8.0 vdev virtio-net reference page
   lists for guest-to-host (`VIRTIO_NET_F_CSUM | VIRTIO_NET_F_GUEST_CSUM`).
2. `peerfeats 0x0` — the value QNX's older 7.1 vdev virtio-net doc
   recommends for `io-pkt-bridge` peers.
3. `peerfeats checksum` — the literal named keyword used in QNX 8.0's own
   ["Guest-to-host" worked example](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.hypervisor.user/topic/network/guest2host.html).
   **This resolves internally to the exact same value as `0x0003`** — the
   warning's numbers (`6`, `21`) were unchanged, confirming our manual hex
   translation had already been correct and this wasn't actually a new
   avenue, just confirmation.
4. Disabling host-side checksum offload: `ifconfig vp0 -rxcsum -txcsum
   -rxcsum6 -txcsum6` (IPv4 and IPv6 variants). Note the QNX 7.1-era
   per-protocol flag names (`-tcp4csum`, `-udp4csum`, etc.) are **invalid**
   on this QNX 8.0 build's FreeBSD-ported `ifconfig` (`bad value` error) —
   use the generic `-rxcsum`/`-txcsum` forms instead if revisiting this.
5. `vpctl ... short-header` — theorized to fix a `VIRTIO_NET_F_MRG_RXBUF`
   header-size mismatch; no effect.
6. Disabling host-side hardware offload capabilities (`-tso4 -tso6 -lro
   -vlanhwcsum -vlanhwtso`) on `vp0` — no effect on the ping result, and
   this is actively **risky**: disabling `-lro` specifically dropped `vp0`'s
   carrier entirely (`status: no carrier`), which did *not* self-recover
   even after re-enabling the same flags — only a fresh `vpctl vp0
   peer=... bind=...` re-bind restored it. `vp0`'s `BRIDGELRO` flag
   suggests LRO is tied to the peer-bridge mechanism itself, not just a
   performance knob. **Avoid toggling these offload flags live** unless
   prepared to re-bind if carrier drops.
7. QNX's official base example as-is (no checksum-offload changes, no
   short-header, just `peerfeats checksum` + a plain `vpctl`/`ifconfig`
   pair matching the doc verbatim) — also fails identically. This rules out
   the theory that our own "fixes" (items 4–5) were somehow the cause of
   the failure; the official recommended configuration fails too.

This strongly suggests either a genuine defect in this QNX 8.0 build's
`mods-vdevpeer-net.so`/`vpctl` virtio-net peer implementation on this
board, or an undocumented required step not covered by any worked
example found so far — one untested possibility is a **security-policy
permission** on the peer node (QNX's vdev docs mention peer-to-peer node
access is controlled by a security policy, which was never configured
here). Untried structural alternative: switching the vdev from MMIO mode
(`loc`/`intr`) to **PCI mode**, in case the MMIO peer path specifically is
what's broken. Neither of these has been attempted — further investigation
was intentionally stopped here after extensive reboot cycles; see "Known
remaining items" for the current call on this.

The guest `.qvmconf` has an enabled `vdev virtio-net` section with `peer
/dev/vdevpeers/vp0` and `name p2p` — this is the guest side of a
point-to-point link to the host, per the
[QNX guest-to-host networking docs](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.hypervisor.user/topic/network/guest2host.html).
The live config uses the literal keyword form (confirmed equivalent to
`0x0003` numerically, see item 3 above):

```
vdev virtio-net
        loc 0x1c0c0000
        intr gic:40
        mac aa:aa:aa:aa:aa:01
        name p2p
        peer /dev/vdevpeers/vp0
        peerfeats checksum
```

The matching **host-side** setup is scripted in
`scripts/qnx/hypervisor-enable-guest-net.sh`, simplified to match QNX's
official worked example exactly (no checksum-offload-disabling or
short-header lines — those were tried and made no difference, see above):

```
mount -T io-sock vdevpeer-net           # add the driver to the already-running io-sock
ifconfig vp0 create                     # create the host's peer interface
vpctl vp0 peer=/dev/qvm/qnx-guest-1/p2p bind=/dev/vdevpeers/vp0
ifconfig vp0 10.77.0.1 netmask 255.255.255.0
```

then, inside the guest: `ifconfig vtnet0 10.77.0.2 netmask 255.255.255.0`
(note: **`vtnet0`**, not `vtnet1` — the interface name assumed by older
notes/the guest BSP's own startup banner was wrong; with only one
virtio-net vdev configured, the guest names it `vtnet0`).

### Root cause of the original hangs: GICv3 software emulation on GICv2 hardware

Earlier sessions hit a **reproducible, unrecoverable hang** (no echo, no
response to Ctrl-C, needing a physical power cycle) as soon as `ifconfig
<vtnet-if> <addr>` ran on the guest side, regardless of whether
`peerfeats` was the word `checksum` or the numeric `0x0003` — both
produced the identical `unsupported features (27, expecting 21)` message
right before hanging. The same pattern also hit `virtio-blk` (see "Known
remaining items" history below): booting with the vdev *configured* was
always fine, but *using* it via a driver that waits on interrupts
(`ifconfig` bringing up the link; `devb-virtio`'s `waitfor /dev/hd0`)
hung solidly every time.

Every guest boot log from that era showed:
```
GICv3: using memory-mapped interface, full software emulation not supported
```

Research (QNX's own support knowledge base, article id `501OI00000PEvha`)
confirmed this is a known issue: the RPi4/BCM2711 only has **GICv2**
hardware; this guest's default GIC version (v3) was being fully
*software-emulated* on top of it, which caused exactly this kind of
guest misbehavior under interrupt load. **Support for GICv2 was restored
in QNX Hypervisor 8.0 build 549+** (June 2025) via a new config option:

```
vdev gic version 2
```

Adding this single line to the guest's `.qvmconf` (confirmed empirically:
the `GICv3: ... full software emulation not supported` line no longer
appears in the boot log at all once it's added) fixed **both** hangs —
virtio-blk became fully usable with zero issues (see "Known remaining
items"), and virtio-net stopped hanging the board, progressing to the
much milder remaining issue described below.

### The `qvm`-foreground-only gotcha (guest console interactivity)

Discovered while debugging the networking issue: `qvm @conf &` followed
later by `fg` **reliably breaks guest console input** — keystrokes echo
but never execute as commands. This is not a line-ending, flow-control, or
typing-speed issue (all explicitly ruled out); it looks like a
controlling-process-group/tty-line-discipline issue (the tty echoes
keystrokes even though no process is actively reading them, consistent
with classic SIGTTIN-adjacent behavior when a backgrounded process is
later foregrounded). **Workaround: always start `qvm` in true foreground
from its very first invocation, never background-then-`fg` it.** To still
run the host-side net-enabling script (which needs the host shell) without
ever backgrounding `qvm` itself, launch the script as a self-contained
backgrounded watcher *before* starting `qvm` in the foreground:

```
(sleep 2; while [ ! -e /dev/qvm/qnx-guest-1/p2p ]; do sleep 1; done; \
 /var/qnx-storage/hypervisor-enable-guest-net.sh > /var/qnx-storage/netlog.txt 2>&1) &
qvm @qnx800-guest-1.qvmconf
```

A separate, related gotcha: once `qvm` is genuinely running in true
foreground, there is **no known reliable software-only way back to a host
shell** — `Ctrl-Z` passes through literally to the guest shell instead of
suspending `qvm`, and `exit` in the guest shell does not return to a host
prompt (confirmed by waiting 30+ seconds with zero response, no hang/no
reboot, just stuck). The only reliable recovery observed is a physical
power cycle. The practical implication: to inspect host-side state (e.g.
`vp0` counters) while also needing a responsive guest shell, start `qvm`
**backgrounded** instead (sacrificing guest interactivity, but the guest
still boots and runs its own default network bring-up without needing
typed guest-side input) — this is how the host-TX-failure diagnosis above
was actually made.

### One confirmed-working gotcha (still valid)

**`io-sock -m vdevpeer-net` fails** with `parse_options: "/dev/socket"
already exists` if run the way the QNX docs show it, because that
invocation assumes io-sock hasn't started yet. On this board, io-sock is
already running (started by the host's own boot script for the `genet`
Ethernet driver), so the correct way to add a driver to an
**already-running** io-sock is `mount -T io-sock <driver>` instead (see
the io-sock User's Guide, "Starting io-sock and Driver Management").
`hypervisor-enable-guest-net.sh` already uses `mount -T io-sock
vdevpeer-net`, and that part of the script works reliably.

### How to pick this investigation back up

This matches the `blocked` SQL todo `qnx-hv-guest-networking` — it is
**not resolved**, just deliberately paused. Anyone (including a future
session) picking it back up should start from this checklist rather than
re-deriving it:

**Already tried, all failed identically (100% ping loss both directions,
`vp0` `Opkts=0`/`Oerrs` climbing on every host-initiated send):**

| # | Remedy | Result |
|---|---|---|
| 1 | `peerfeats 0x0003` (QNX 8.0 vdev doc's numeric value) | fails |
| 2 | `peerfeats 0x0` (QNX 7.1-era `io-pkt-bridge` recommendation) | fails |
| 3 | `peerfeats checksum` (QNX 8.0's own worked example keyword — resolves to the same `0x0003`) | fails |
| 4 | Host-side checksum offload disabled: `ifconfig vp0 -rxcsum -txcsum -rxcsum6 -txcsum6` | fails |
| 5 | `vpctl ... short-header` | fails |
| 6 | Host-side hardware offload disabled: `-tso4 -tso6 -lro -vlanhwcsum -vlanhwtso` | fails, and risky (`-lro` can drop carrier, needs a `vpctl` re-bind to recover) |
| 7 | QNX's official base example, verbatim, no extra flags at all | fails |

**Not yet tried — concrete next steps, in priority order:**

1. **Peer-node security policy.** QNX's vdev/peer docs mention that
   peer-to-peer node access between a guest's vdev and a host bridge
   interface is gated by a security policy module; none was ever
   configured here. Check `secpol` status and whether a default-deny
   policy could be silently dropping the host's *outbound* frames
   specifically (consistent with `Ipkts` working but `Opkts` never
   incrementing).
2. **PCI-mode virtio-net instead of MMIO.** Every attempt above used the
   `loc`/`intr` MMIO vdev form. QNX's vdev subsystem also supports a PCI
   virtio transport; if the MMIO peer path itself is what's broken (rather
   than anything protocol-level), switching transports would isolate that
   cleanly. Needs a `vdev virtio-net` config variant with `bus`/`dev`/`func`
   instead of `loc`/`intr` — not attempted, no example config written yet.
3. **Capture host-side `vp0` traffic with a packet sniffer**, if one is
   available on this minimal IFS (`tcpdump`-equivalent is not currently
   baked into either the host or guest image) — this would show whether
   the host's outbound frames are being generated at all (dropped in the
   driver) vs. generated-but-lost-in-flight (dropped on the peer link),
   which the current `Opkts`/`Oerrs` counters alone can't distinguish.
4. **Compare against a non-RPi4 QNX Hypervisor target**, if one is ever
   available, to determine whether this is board-specific (BCM2711 vdev
   peer driver interaction) or a generic QNX 8.0 Hypervisor defect that
   would also need a QNX support ticket.

If/when this is resolved, update both this doc's status line at the top
and the `qnx-hv-guest-networking` SQL todo — do not just delete this
section; keep a dated note of what finally worked for future reference.

## `qvm` argument syntax (undocumented gotcha)


`qvm <filename>` and every common help flag (`-h`, `-?`, `--help`) all fail
with `Unknown option '<whatever>'`; running bare `qvm` with no args at all
gets past option parsing and then **aborts with a failed assertion**
(`gsp->union_runmask != 0UL`, since no `cpu`/vdev config was loaded). The
actual syntax, recovered from `qvm`'s own embedded usage strings
(`strings /usr/sbin/qvm`, then grepping for `sage`/config keywords):

> Options may be specified on the qvm command line or by specifying
> `@<filename>` where `<filename>` is opened and the contents are parsed
> for options.

So the config file must be passed as `qvm @qnx800-guest-1.qvmconf` — the
leading `@` is mandatory, and `.qvmconf` is just a convention, not something
`qvm` recognizes by extension.

## Verified guest boot log (`docs/guest1-first-boot-log.txt` under the
live profile dir, `/srv/rpi4/qnx/hypervisor/docs/`)

This is the **current** boot log, with `vdev gic version 2` +
`virtio-blk` + `virtio-net` all enabled — note the `GICv3: ... full
software emulation not supported` line is **gone** (compare to the
earlier history in "Guest-to-host networking" above):

```
[qnx800-guest-1.qvmconf:89] Vendor feature VIRTIO_NET_VF_GUEST_TS configured at bit 127
PE does not support PAUTH feature
syspage::hypinfo::flags=0x00000000

Welcome to QNX 8.0.0 on ARMv8_Foundation_Model !

Starting devf-ram filesystem ...
Starting networking ...
Starting DHCP client ...
Starting SSH daemon ...
/usr/libexec/sshd-auth does not exist or is not executable
Starting devc-pty manager ...
Starting qconn daemon ...
ifconfig: interface vtnet1 does not exist
Virtual networking comes up by default if virtio-net devices are configured for this guest
...
Starting shell ...
[armv8 guest QNX 8.x guest 1]%
```

The `sshd-auth` line is expected (no auth helper built into this minimal
IFS) and non-fatal. The `ifconfig: interface vtnet1 does not exist` line
is a **stale message from the guest BSP's own startup script**, which
assumes the interface is named `vtnet1` — with only one virtio-net vdev
configured, it actually comes up as **`vtnet0`** (confirmed via
`ifconfig -a` once booted); this message can be ignored.

## Verified host boot sequence (unchanged from before the SD-boot switch)

1. Firmware loads `kernel8-qnx.img` directly (no U-Boot stage at all now).
2. Console confirms hypervisor mode active:
   `Enabling EL1 host hypervisor support`,
   `syspage::hypinfo::flags=0x00000001`.
3. Normal QNX bring-up: I2C/GPIO/PCI/USB/networking, DHCP lease, SSH/qconn.
4. `ifconfig -a` shows a real DHCP address with full-duplex gigabit link;
   `ping` to the host succeeds.
5. `ls -la /usr/sbin/qvm /usr/sbin/vpctl` confirms both present and
   executable (393216 and 12288 bytes).

## Known remaining items

- **Guest-to-host networking: link up, `ping` does not work — open issue,
  extensively investigated, deliberately paused**: with the GICv2 fix, the
  link comes up with no hang on either side (`vp0` on the host and
  `vtnet0` on the guest both report `status: active` with correct IPs),
  but `ping` is 100% packet loss in *both* directions in every
  configuration tried. Root cause isolated to the host's own `vp0`
  transmit path (frames arrive from the guest fine; the host's own
  send-back always fails, confirmed symmetric by pinging from the host
  side too). Seven different remedies were tried (different `peerfeats`
  values including the official `checksum` keyword, checksum-offload
  disabling, `short-header`, offload-capability toggling, and QNX's
  official base example verbatim) — all fail identically. See
  "Guest-to-host networking" above for the full writeup, including the
  resolved GICv3/GICv2 root cause (no more hangs) and the `qvm`-foreground
  console gotcha discovered along the way. Untried leads if this is
  revisited: a peer-node security policy, or PCI-mode virtio-net instead
  of MMIO (`loc`/`intr`).
- **Persistent guest disk — fully working, hardware-verified**:
  `vdev virtio-blk` (`loc 0x1c0d0000`, `intr gic:41`, `hostdev
  qnx-guest-1-disk0.img`, a 256MB flat file on the NFS share) is enabled
  in the live qvmconf. Verified end-to-end: `devb-virtio virtio
  smem=0x1c0d0000,irq=41 &` starts cleanly (`Direct-Access(0) - VIRTIO`
  detected), `/dev/hd0` appears, `mkqnx6fs -q /dev/hd0` formats it,
  `mount -t qnx6 /dev/hd0 /mnt` mounts it, and a test file was written and
  read back successfully — zero hangs. (Note: the guest BSP's own
  `/scripts/block-start.sh` convenience wrapper doesn't actually exist in
  this guest's IFS despite the boot banner mentioning it; use the manual
  `devb-virtio`/`waitfor /dev/hd0` commands shown above instead, or add
  the script to a future IFS rebuild.)
- **Root cause of both original hangs — resolved**: both virtio-net and
  virtio-blk used to hang the board solid (no echo, no response to
  Ctrl-C, power cycle required) as soon as the guest actively exercised
  the interrupt-driven vdev. Root cause: RPi4/BCM2711 only has GICv2
  hardware, and this guest's GICv3 interrupt delivery was running fully
  software-emulated. Fixed by adding `vdev gic version 2` to the guest's
  `.qvmconf` (restored in QNX Hypervisor 8.0 build 549+ per QNX's support
  KB article `501OI00000PEvha`) — confirmed empirically, since the
  `GICv3: ... full software emulation not supported` boot-log line is
  gone entirely once this line is added.
- **Static IP for the Pi under SD boot is not persistent** — relies on the
  broadened `192.168.0.0/24` NFS export rather than a fixed address; fine
  as-is, but if a fixed IP is ever wanted again, it'd need either a QNX
  boot-time ifconfig step baked into the host's own startup script, or a
  DHCP static reservation on the host's DHCP server.
- **No one-step SD-card flash script**: `deploy-hypervisor-sdboot.sh` only
  stages the files on the host; copying them onto the card still requires
  either a USB SD reader on the host (not available) or the
  through-the-Pi/`linux/prebuilt` procedure above, each time the host image
  changes.
- **Stale leftover netboot artifacts**: old TFTP-deployed test images from
  the regression investigation were moved to
  `/srv/rpi4/qnx/hypervisor/tftp/_stale-netboot-experiments/` rather than
  deleted, in case the netboot path is ever revisited; the live `tftp/`
  dir's firmware files (`start4.elf`/`fixup4.dat`/dtbs) are still reused as
  the *source* for `sdboot/` staging, so that directory isn't fully dead.
- `qnx-hv-flash-verify` (SQL todo) is still open — it originally tracked
  "flash + verify the SD card", which is now done for the host image; keep
  it open for re-verifying after any future rebuild, or close it and open a
  fresh todo for the guest-networking/disk work above.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | What to check |
|---|---|---|
| Rebuilt host image, nothing changes on next boot | This profile boots from **SD card, not TFTP** — a rebuilt image copied into `/srv/rpi4/qnx/hypervisor/tftp/` has no effect at all unless it's also re-flashed onto the card | Re-run the "Flashing the SD card" procedure; `md5sum` the card's `kernel8-qnx.img` against the freshly built one |
| `qvm @qnx800-guest-1.qvmconf` → `Unknown option 'qnx800-guest-1.qvmconf'` | Missing the leading `@` | Always `qvm @<file>`, never a bare filename |
| Guest boot hangs solid as soon as `ifconfig <vtnet-if> <addr>` or a `virtio-blk` driver runs | Missing `vdev gic version 2` in the guest's `.qvmconf` (GICv3 software emulation on GICv2-only hardware) | Confirm the boot log does **not** contain `GICv3: ... full software emulation not supported`; add the line if it does |
| `mkifs` fails with `Host file 'startup-bcm2711-rpi4' not available` | `$QNX_TARGET/aarch64le/` is missing the board-specific prebuilt binaries (they live under `bsp/prebuilt/`, a separate tree) | `rsync -a "$QNX_SDP/bsp/prebuilt/aarch64le/" "$QNX_TARGET/aarch64le/"` once, then re-chmod as shown above |
| `io-sock -m vdevpeer-net` fails with `"/dev/socket" already exists` | io-sock is already running (started at boot for `genet`); the `-m` form assumes a fresh start | Use `mount -T io-sock vdevpeer-net` instead |
| `qvm` typed input stops working after `qvm @conf &` then `fg` | Known tty/line-discipline gotcha — backgrounding then foregrounding `qvm` breaks guest console input | Always start `qvm` in true foreground from the first invocation; background a *watcher script* instead, not `qvm` itself |
| Need a host shell back while `qvm` is in foreground | There is no known software-only way back — `Ctrl-Z`/`exit` do nothing | Physical power cycle is the only confirmed recovery; if you need both a responsive guest *and* host shell, start `qvm` backgrounded from the start (sacrifices guest console interactivity) |
| `vp0` drops carrier (`status: no carrier`) after toggling offload flags | Disabling `-lro` specifically can drop the peer-bridge carrier and not self-recover | Re-run `vpctl vp0 peer=... bind=...` to rebind; avoid toggling offload flags live unless you're prepared to do this |
| Package install fails with `FileNotFoundException` for every artifact | Likely a per-account entitlement gap, not a broken CDN artifact (see `support/qnx-hypervisor-8.0-broken-artifact.md` for the full "how NOT to debug this" story) | Compare `myqnx` accounts' entitlements; switch to one with Hypervisor licensed and `-syncLicenseKeys` |
| `mkdir /mnt` fails with "Function not implemented" on the guest | This minimal IFS has no generic `/mnt` mountpoint baked in | Use `/var/qnx-storage` (or any path under `/var`) instead |
