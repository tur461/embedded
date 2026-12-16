# QNX Hypervisor 8.0 — broken download artifact report (RESOLVED — misdiagnosis)

<!-- nav --> 🏠 [Project home](../../../../README.md) · 📁 [rpi4-setup](../../README.md) · 📑 [Docs index](../00-index.md)


> **Resolved, not filed.** This report was drafted when the repeated
> `FileNotFoundException` on `hypervisor.group` downloads looked like a
> broken/retracted QNX CDN artifact. It turned out to be a **per-myQNX-account
> entitlement gap**, not a CDN bug: the account in use
> (`abbas.dar.ub@renesas.com`) was missing Hypervisor entitlement, while a
> second account on this machine (`tur461.er@gmail.com`) already had it.
> Switching `qnxsoftwarecenter_clt` to the entitled account and re-running
> `-syncLicenseKeys` + `-installPackage` installed every package in this
> report cleanly, first try, same version (`3.6.0.00802T202608071638L`).
> Nothing was ever filed with QNX. Kept below verbatim as a record of the
> (wrong) initial diagnosis and the evidence that led to the real one — see
> [`../06-qnx-hypervisor.md`](../06-qnx-hypervisor.md) ("Entitlement /
> package install") for the full corrected narrative. `qnx-hv-packages` is
> closed (`done`) with the corrected root cause recorded there.

**Account:** abbas.dar.ub@renesas.com (myQNX)
**Product:** QNX Hypervisor 8.0 (via QNX Everywhere free non-commercial license)
**Target:** QNX SDP 8.0, Raspberry Pi 4 Model B BSP (`com.qnx.qnx800.bsp.hw.raspberrypi_bcm2711_rpi4`, installed build `0.4.0.00837T202610301505L`, requires `com.qnx.qnx800.target.microkernel.core >= 2.5.0`; we have `2.8.0.00047T202610300907L` installed)

## Problem

The only `com.qnx.qnx800.target.hypervisor.group` build whose dependency range is
compatible with our installed microkernel (`2.8.0`) is:

```
com.qnx.qnx800.target.hypervisor.group 3.6.0.00802T202608071638L
```

All older hypervisor.group builds (3.1.2, 3.1.1, 3.1.0, 3.0.0.*) require
`com.qnx.qnx800.target.microkernel.core` in older ranges (e.g. `[2.4.2.0,2.4.3)`)
that conflict with our BSP's `>=2.5.0` requirement — so 3.6.0.00802 is the only
usable build.

Attempting to install it via `qnxsoftwarecenter_clt -installPackage` (headless
CLI, same engine as the QSC GUI) fails with `FileNotFoundException` from
`https://www.qnx.com/swcenter/api/1/packages/<id>/<version>/download` for
**every** component in this build train:

- com.qnx.qnx800.target.hypervisor.core/3.6.0.00802T202608071638L
- com.qnx.qnx800.target.hypervisor.extras/3.6.0.00802T202608071638L
- com.qnx.qnx800.target.hypervisor.svm/3.6.0.00802T202608071638L
- com.qnx.qnx800.target.hypervisor.vdev.devel/3.6.0.00802T202608071638L
- com.qnx.qnx800.target.hypervisor.libhyp/2.1.0.00061T202512091306L
- com.qnx.qnx800.target.hypervisor.group/3.6.0.00802T202608071638L
- com.qnx.qnx800.bsp.hypervisor_guest_arm/0.2.0.00323T202507250936L
- com.qnx.qnx800.bsp.hypervisor_guest_x86/0.2.0.00323T202507250936L

The metadata for all of these resolves fine (no `__unavail__` suffix in
`-list`/`-listAccessible`, confirming license entitlement is correctly
granted), but the binary artifact itself 404s. This looks like the build was
retracted/removed from the download CDN while its catalog metadata was left
in place.

## What already works (for context)

- QNX Hypervisor's kernel-level host support (`-Q enable,el1-host` added to
  `startup-bcm2711-rpi4` in the RPi4 BSP's build file) compiles and boots
  successfully on real RPi4 hardware via network boot (TFTP), confirmed by
  console output: `Enabling EL1 host hypervisor support` and
  `syspage::hypinfo::flags=0x00000001`.
- We only need the userspace `qvm` binary (which should be in
  `hypervisor.core` or `.extras`) plus the AArch64 guest BSP to proceed to
  guest VM testing.

## Ask

Please either:
1. Fix/republish the artifacts for `hypervisor.group 3.6.0.00802T202608071638L`
   (and its dependencies) on the download CDN, or
2. Publish a newer hypervisor.group build compatible with
   `microkernel.core 2.8.0`, or
3. Advise on an alternative supported combination of BSP + Hypervisor
   versions for RPi4 that has working downloads today.
