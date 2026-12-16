# QNX Hypervisor 8.0 — broken download artifact report

<!-- nav --> 🏠 [Project home](../../../../README.md) · 📁 [rpi4-setup](../../README.md) · 📑 [Docs index](../00-index.md)


> Status (tracked as SQL todo `qnx-hv-support-ticket` / `qnx-hv-packages`):
> this is the exact, ready-to-post text for filing with QNX (Discord
> `discord.gg/Jj4EkkrFTT` or official myQNX support) — it has to be filed
> from the user's own myQNX account, so it's kept here as a tracked repo
> artifact rather than posted automatically. See
> [`../06-qnx-hypervisor.md`](../06-qnx-hypervisor.md) for the full
> narrative/context and `qnx-hv-packages`/`qnx-hv-flash-verify` for the
> blocked downstream work this unblocks once resolved.
>
> **Filing checklist:**
> - [ ] Post this report's content (as-is, or paraphrased) to QNX Discord
>       `#support` or open a myQNX support ticket.
> - [ ] Record the ticket/thread URL and date filed back into this file.
> - [ ] Re-check periodically with:
>       `qnxsoftwarecenter_clt -mirrorBaseline com.qnx.qnx800 && qnxsoftwarecenter_clt -installPackage com.qnx.qnx800.target.hypervisor.group`
>       — a successful download means the artifact was fixed upstream.
> - [ ] Once a `.qpkg` actually lands in the binary cache, unblock
>       `qnx-hv-packages` and proceed to `qnx-hv-flash-verify`.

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
