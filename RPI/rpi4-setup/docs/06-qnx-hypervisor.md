# QNX Hypervisor

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Status: **host hardware-verified, fully working; guest VM work blocked on a
QNX-side infrastructure issue.** The QNX Hypervisor kernel boots on the RPi4
over the same TFTP netboot mechanism used for QNX native and Xen dom0, with
EL1 host hypervisor mode confirmed active. Launching an actual guest VM
(QNX or Linux) requires the separate `qvm` userspace binary, which could not
be installed — see "Guest VM blocker" below.

## Build (on the build machine)

- Base: same `~/qnx/sdp/qnx800` RPi4 BSP used for QNX native (see
  `docs/04-qnx-native.md`), with **no extra packages** — the hypervisor
  host-mode kernel feature is bundled in the base SDP.
- Build file: `~/qnx/sdp/qnx800/bsp/images/rpi4-hypervisor.build` — an exact
  copy of the proven `rpi4.build` (native profile) plus one added flag:
  `-Q enable,el1-host` on the `startup-bcm2711` line. This is the only
  change needed to turn the native image into a hypervisor-host image.
- Built the same way as the native IFS: `mkifs` against the modified build
  file, producing `ifs-rpi4-hypervisor.raw`.

## Deployment (on this machine)

- Profile dir: `/srv/rpi4/qnx/hypervisor/tftp/` — populated by rsyncing the
  native profile's firmware files (dtbs, `bootcode.bin`, `start*.elf`,
  `fixup*.dat`, `u-boot.bin`, overlays) and adding:
  - `config.txt`: `kernel=u-boot.bin`, `initramfs ifs-rpi4-hypervisor.bin
    0x2000000`, `dtoverlay=ostype-qnx`
  - `cmdline.txt`: `console=serial0,115200`
- `ifs-rpi4-hypervisor.raw` scp'd from the build machine, renamed to
  `ifs-rpi4-hypervisor.bin`.
- Switch to this profile: `./switch-os.sh to qnx/hypervisor` (or the lower
  level `./use-profile.sh qnx/hypervisor`).
- The generic `qnxboot`/`bootos` U-Boot env flow (FDT `ostype` property
  selects between Linux/QNX/Xen boot paths) needed **no changes** — it
  already treats this like any other QNX IFS image.

## Verified hardware boot sequence

1. Firmware preloads `ifs-rpi4-hypervisor.bin`; U-Boot's `qnxboot` path
   boots it exactly like the native QNX IFS.
2. Console confirms **hypervisor mode is genuinely active** (not just a
   plain native boot): `Enabling EL1 host hypervisor support`, followed by
   `syspage::hypinfo::flags=0x00000001`.
3. Normal QNX bring-up continues: I2C/GPIO/PCI/USB/networking, DHCP lease
   acquired, SSH/qconn/shell all come up as on the native profile.
4. `ifconfig`/`mount` over serial confirm: networking is fully functional
   (DHCP-assigned address, no fixed IP configured for this profile yet),
   and `mount` shows only `ifs on /` — i.e. this IFS contains the
   hypervisor **kernel feature only**, no guest-VM tooling (expected; see
   below).

## Guest VM blocker: `qvm` binary unavailable from QNX

Running an actual guest VM (QNX guest or Linux guest) under the hypervisor
needs the `qvm` userspace VMM program, which is a **separate product** from
the base SDP's bundled hypervisor-host kernel feature — confirmed via
exhaustive `find` across the full SDP tree (zero `qvm`/`libqvm*` files
anywhere) and via QNX's own docs.

- **Product/entitlement**: `QNX Hypervisor` 8.0, bundled free under the
  "QNX Everywhere" license (already held on this account) — not a
  licensing problem.
- **Exact packages needed** (confirmed against QNX's own official
  reference repo, `gitlab.com/qnx/hypervisor/getting-started`, which uses
  identical package IDs):
  - `com.qnx.qnx800.target.hypervisor.group` (pulls in `.core`, `.extras`,
    `.svm`, `.vdev.devel`, `.libhyp`)
  - `com.qnx.qnx800.bsp.hypervisor_guest_arm` (AArch64 guest BSP — needed
    for `mkqnximage --type=qvm --arch=aarch64le` to build a QNX guest
    kernel; provides `startup-armv8_fm`, absent from the base SDP)
  - `com.qnx.qnx800.bsp.hypervisor_guest_x86` (pulled in as a mandatory
    dependency of `hypervisor.group` even though only the ARM guest is
    needed)
- **Installation tooling**: `qnxsoftwarecenter_clt`, a headless CLI
  equivalent to the QSC GUI, already installed/authenticated on the build
  machine at `~/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt`. Supports
  `-mirrorBaseline`, `-listAccessible`, `-syncLicenseKeys`/`-activateAll`
  (with myQNX credentials), and `-installPackage`/`-downloadPackage`.
- **Root cause found**: the only `hypervisor.group` build whose dependency
  range (`microkernel.core >= 2.5.0`) is compatible with the installed
  RPi4 BSP's requirement (we have `2.8.0`) is version
  `3.6.0.00802T202608071638L`. Every artifact in that build — core,
  extras, svm, vdev.devel, libhyp, group, both guest BSPs — returns a
  genuine `java.io.FileNotFoundException` from QNX's live download API
  during a real `-installPackage` attempt (confirmed via
  `~/.qnx/swupdate/qnxsoftwarecenter-N.log`; cross-checked by verifying no
  `.qpkg` ever lands in the binary cache despite some calls reporting a
  false-positive "download complete"). Older builds with working
  artifacts (`3.0.0.x`–`3.1.2`) all require an incompatible older
  microkernel range (e.g. `[2.4.2.0,2.4.3)`).
  - This points to a QNX-side CDN/catalog issue (retracted or
    not-yet-published build artifact), not a licensing, credential, or
    technique problem on our end — entitlement was independently verified
    fine via a live sync with the account's own myQNX credentials.
- **Decision**: per explicit instruction, guest VM work is **paused** here.
  A ready-to-post support report is drafted at
  [`support/qnx-hypervisor-8.0-broken-artifact.md`](support/qnx-hypervisor-8.0-broken-artifact.md)
  for the user to file via QNX Discord (`discord.gg/Jj4EkkrFTT`) or
  official support — this requires the user's own account and can't be
  posted on their behalf. That file includes a filing checklist to track
  ticket URL/date and periodic re-checks. SQL todos
  `qnx-hv-packages`/`qnx-hv-flash-verify` are marked `blocked` with this
  same root cause recorded for future reference.

## Options to revisit later

1. Wait for a QNX response to the support report / a fixed catalog entry.
2. Risk a BSP downgrade to match an older `hypervisor.group` build with
   working artifacts (not attempted — could reintroduce previously-fixed
   BSP bugs, e.g. the `-u reg -r 0,4096,1` and `INSTALL=../prebuilt`
   gotchas documented for the native/BSP build).
3. Re-check availability periodically via
   `qnxsoftwarecenter_clt -mirrorBaseline com.qnx.qnx800` +
   `-installPackage` against `com.qnx.qnx800.target.hypervisor.group`.

## Known remaining non-blocking items

- Extra-storage NFS mount for guest VMs (parallel to the QNX native one)
  not yet set up — deferred until `qvm` itself is available, since there's
  nothing to mount storage for in the meantime.
