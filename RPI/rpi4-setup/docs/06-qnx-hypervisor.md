# QNX Hypervisor

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **host + guest boot fully working, hardware-verified.**
Persistent guest disk (`virtio-blk`) is **fully working, hardware-verified**
(formatted, mounted, wrote/read a file, no hang). Guest-to-host networking
(`virtio-net`) is **mostly working** — the link comes up and gets IPs on
both sides with no hang, but a recurring feature-negotiation warning from
the host's `vpctl` floods the shared serial console, so a clean `ping`
round-trip hasn't been confirmed yet (see "Guest-to-host networking"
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

# Guest-to-host networking - mostly working now (see "Guest-to-host
# networking" below for the remaining console-flooding warning issue).
vdev virtio-net
        loc 0x1c0c0000
        intr gic:40
        mac aa:aa:aa:aa:aa:01
        name p2p
        peer /dev/vdevpeers/vp0
        peerfeats 0x0003
```

This boots the guest to a clean shell, with virtio-blk fully confirmed
working and virtio-net mostly working — see "Known remaining items".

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

## Guest-to-host networking (mostly working — one remaining console-noise issue)

**Status: the link comes up with no hang on either side, but a recurring
host-side warning floods the shared serial console, and a clean `ping`
round-trip hasn't been confirmed through the noise yet.** This is a much
better state than the original "reproducible hang" (see "Root cause of
the original hangs: GICv2" below) — the remaining issue is a
feature-negotiation warning, not a board hang, and recovery is simple
(Ctrl-C and/or a clean reboot), not a disruptive unrecoverable freeze.

The guest `.qvmconf` has an enabled `vdev virtio-net` section with `peer
/dev/vdevpeers/vp0` and `name p2p` — this is the guest side of a
point-to-point link to the host, per the
[QNX guest-to-host networking docs](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.hypervisor.user/topic/network/guest2host.html):

```
vdev virtio-net
        loc 0x1c0c0000
        intr gic:40
        mac aa:aa:aa:aa:aa:01
        name p2p
        peer /dev/vdevpeers/vp0
        peerfeats 0x0003
```

The matching **host-side** setup is scripted in
`scripts/qnx/hypervisor-enable-guest-net.sh`:

```
mount -T io-sock vdevpeer-net           # add the driver to the already-running io-sock
ifconfig vp0 create                     # create the host's peer interface
vpctl vp0 peer=/dev/qvm/qnx-guest-1/p2p bind=/dev/vdevpeers/vp0
ifconfig vp0 10.77.0.1 netmask 255.255.255.0
ifconfig vp0 -rxcsum -txcsum            # disable checksum offload on the host side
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

### Remaining issue: a recurring feature-negotiation warning floods the console

With the GICv2 fix in place and `peerfeats 0x0003` (the value QNX's own
guest-to-host doc recommends — `VIRTIO_NET_F_CSUM | VIRTIO_NET_F_GUEST_CSUM`),
`hypervisor-enable-guest-net.sh` succeeds: `vp0` comes up on the host with
its IP (`inet 10.77.0.1 ... status: active`), and `vtnet0` comes up on the
guest with its IP, no hang on either side. However, something in the
`vpctl`/`mods-vdevpeer-net.so` link keeps **retrying feature negotiation
in the background and logging a warning each time**:

```
unsupported features (7, expecting 21)
```

(the exact numbers varied across attempts with different `peerfeats`
values tried — `0x0` produced `(27, expecting 1)` plus an `ifconfig: bad
value` from an incorrect flag name, since this QNX 8.0 build's `ifconfig`
wants the generic `-rxcsum`/`-txcsum` flags, not the per-protocol
`-tcp4csum`/`-udp4csum`/etc. flags shown in an older QNX 7.1-era doc
snippet — already fixed in the script).

Because the host and guest share a single physical serial console link,
this repeating warning interleaves with the guest shell's own prompt
redraws, garbling the screen badly enough that a clean `ping 10.77.0.1`
result couldn't be read through the noise in testing so far. This is a
**console legibility problem**, not confirmed to be a functional
blocker — `vp0`/`vtnet0` both report `status: active` with correct IPs,
so the link may well pass real traffic despite the warning spam. Ctrl-C
reliably stops the flood and returns a clean host prompt without needing
a power cycle, so this is safe to keep investigating without hardware
risk.

**Next steps to fully close this out**: either (a) find a `vpctl`/`ifconfig`
option to silence or fix the underlying retry (the exact feature-mask
numbers don't match any single documented value, so there may be a
mismatch between what `mods-vdevpeer-net.so` offers and what this guest's
virtio-net driver expects), or (b) redirect/suppress the warning's output
so it stops corrupting the shared console, then retry the `ping` test
cleanly. Since this no longer risks a hang, iterating here is low-cost —
just annoying to read through the console noise.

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

- **Guest-to-host networking is mostly working, one console-noise issue
  left**: with the GICv2 fix, the link comes up with no hang on either
  side (`vp0` on the host and `vtnet0` on the guest both report `status:
  active` with correct IPs), but a recurring `unsupported features (X,
  expecting Y)` warning from the host's `vpctl` link monitor floods the
  shared serial console, garbling output badly enough that a clean `ping`
  round-trip hasn't been confirmed yet. See "Guest-to-host networking"
  above for the full writeup, including the resolved GICv3/GICv2 root
  cause and the corrected `ifconfig -rxcsum -txcsum` flag syntax. Safe to
  keep investigating — Ctrl-C reliably stops the flood without a power
  cycle, unlike the original hangs.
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
