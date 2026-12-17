# QNX Hypervisor 8.0 — broken download artifact report (RESOLVED — misdiagnosis)

<!-- nav --> 🏠 [Project home](../../../../README.md) · 📁 [rpi4-setup](../../README.md) · 📑 [Docs index](../00-index.md)

## What is this document?

This is a **historical, resolved** support-report draft, kept verbatim
(mostly) as a record of an investigation that reached the *wrong*
conclusion before the real root cause was found. It is useful precisely
*because* it shows a plausible-looking but incorrect diagnosis — read it as
a worked example of a debugging dead end, not as current guidance. **For
the actual fix and working install steps, go straight to
[`../06-qnx-hypervisor.md`](../06-qnx-hypervisor.md), section "Entitlement
/ package install".**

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

## How the wrong conclusion was reached (a "how NOT to debug this" lesson)

The report below leans heavily on one specific claim, quoted directly from
the original draft: *"The metadata for all of these resolves fine (no
`__unavail__` suffix in `-list`/`-listAccessible`, confirming license
entitlement is correctly granted)."* That single sentence is the entire
misdiagnosis, and it's worth unpacking exactly why it was wrong, because
the failure mode is subtle and easy to repeat:

1. **`-list` / `-listAccessible` only report whether a package's metadata
   is visible/catalogued for the currently-active account** — they do not,
   on their own, prove that the *binary artifact download* will succeed
   for that account. A package can appear in a listing with no obvious
   `__unavail__` marker and still 404 on actual download if the specific
   artifact tier requires a click-through entitlement the CLI summary
   doesn't surface at that verbosity level.
2. Because every other symptom matched "retracted CDN artifact" exactly
   (every component in the build train failing identically, version
   numbers resolving correctly, no entitlement warning anywhere in the
   normal CLI output), the investigation **stopped looking at the account
   itself** and moved straight to "ask QNX to fix the CDN" — a reasonable
   next step given the evidence gathered, but one that skipped checking
   the one thing (which account was logged in, and what *that specific
   account* was actually entitled to) that would have found the real cause
   immediately.
3. **What actually broke the misdiagnosis open**: comparing two different
   myQNX accounts' behavior on the *same* build machine, side by side,
   rather than continuing to interrogate a single account's CLI output.
   Only then did the real signal — the `__unavail__<N>` id suffix and
   `"unavailable.reason": "interactivefailure"` field — show up, and only
   in the cached catalog data for the *non-entitled* account, not in the
   summary-level `-list` output quoted in this report.

**Lesson for next time**: when every component in a whole build train
fails identically and the error looks infrastructure-level (CDN, server,
network), check account/entitlement differences **before** assuming the
infrastructure is broken — especially on a machine where more than one
myQNX account has ever been configured. A clean "no explicit error" result
from a summary-level listing command is not the same as a positive proof
of entitlement; it can simply mean the tool isn't surfacing the real
signal at that verbosity.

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

## Actual resolution (for reference — supersedes the "Ask" above)

None of the three asks above were ever needed. The real fix, confirmed
working, was purely account-side:

```sh
# switch qnxsoftwarecenter_clt to the entitled myQNX account
qnxsoftwarecenter_clt -myqnx.user tur461.er@gmail.com -myqnx.password '***' \
  -syncLicenseKeys
# then the exact same install command that previously 404'd on every artifact
# succeeded on the first try, same version string as this report:
qnxsoftwarecenter_clt -installPackage \
  com.qnx.qnx800.target.hypervisor.core,com.qnx.qnx800.target.hypervisor.extras,\
com.qnx.qnx800.target.hypervisor.svm,com.qnx.qnx800.target.hypervisor.vdev.devel,\
com.qnx.qnx800.target.hypervisor.libhyp,com.qnx.qnx800.target.hypervisor.group,\
com.qnx.qnx800.bsp.hypervisor_guest_arm,com.qnx.qnx800.bsp.hypervisor_guest_x86
```

See [`../06-qnx-hypervisor.md`](../06-qnx-hypervisor.md) ("Entitlement /
package install") for the full two-round narrative, including how the
entitlement gap was actually confirmed (comparing the two accounts'
cached catalog data) once the account-level theory was finally checked.
