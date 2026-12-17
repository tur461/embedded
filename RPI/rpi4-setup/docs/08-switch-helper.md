# OS-switch helper — from plan to shipped tool

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


## What/Why

This doc originally described a **planned** helper app, to be written once
all three new profiles (QNX native, Xen dom0, QNX Hypervisor) were
confirmed working individually. That plan has since been **built and
hardware-verified**: it shipped as `rpi4-setup/switch-os.sh`, and was later
absorbed into the broader `rpi-ctl.sh` control center (`10-control-center.md`)
as its `switch`/`profile` subcommand. This page is kept (rather than
deleted) as a record of the original design goals, annotated with how each
one was actually satisfied — useful if you're ever evaluating whether
`switch-os.sh` still covers everything that was asked for, or extending it
further.

## Original goal (as written during planning)

> A single helper (CLI, extending `rpi4-setup/rpi` or a new standalone
> tool) that wraps everything needed to switch the Pi between
> linux/qnx-native/qnx-hypervisor/xen-dom0, including:
> - Running the right per-OS prep steps before `use-profile.sh` (e.g.
>   verifying the right image/rootfs is staged, regenerating
>   `config.txt`/`cmdline.txt` sentinels).
> - Calling `use-profile.sh <profile>`.
> - For QNX Hypervisor (SD-card based): optionally re-flashing the SD card.
> - Power-cycling and verifying boot (serial log check / log-capture
>   confirmation) automatically.

## How reality turned out: `switch-os.sh`

`switch-os.sh` is a **standalone tool** (not grafted onto the pre-existing
`rpi` wrapper — a deliberate split, see `10-control-center.md` for why
there ended up being two: `rpi` for the day-to-day Linux kernel dev loop,
`switch-os.sh`/`rpi-ctl.sh` for cross-OS profile management). Its real
subcommands, verbatim from the script's own header:

```text
Usage:
  ./switch-os.sh list                 list all known profiles + which is active
  ./switch-os.sh current [serial]     show the currently active profile
  ./switch-os.sh to <profile> [serial] switch TFTP root to <profile>, then
                                       print a reminder to power-cycle the Pi
  ./switch-os.sh status                show tftpd/nfs service health + active
                                       profile + a short tail of its app logs
  ./switch-os.sh logs <profile> [-f]  tail the capture-server logs belonging
                                       to <profile> (-f to follow)
```

Mapping each original design goal to what actually shipped:

| Planned | Shipped reality |
|---|---|
| Per-OS prep steps (verify staged image, regenerate sentinels) before switching | **Not built into `switch-os.sh` itself** — this responsibility moved one layer up, into the per-OS *build* scripts (`scripts/qnx/build-ifs.sh`, `scripts/xen/build-dom0-blob.sh`, `scripts/xen/build-dom0-dtb.sh`) which produce already-correct, already-staged artifacts; `switch-os.sh to` is deliberately "dumb" (pure sync + marker), trusting that whatever is in the profile's `tftp/` dir is already right. See `12-setup-and-bringup-guide.md`'s per-profile rebuild steps. |
| Call `use-profile.sh <profile>` | Done exactly as planned — `cmd_to()` calls `"$HERE/use-profile.sh" "$profile" "$ser"` |
| Optionally re-flash the SD card for QNX Hypervisor | **Not automated** — SD-card staging/flashing stayed a manual, documented procedure (`scripts/qnx/deploy-hypervisor-sdboot.sh` stages the 5 files; flashing itself is done by booting `linux/prebuilt` on the Pi and `dd`/`mkfs.vfat`+`cp`'ing from there, since this host has no SD reader — see `12-setup-and-bringup-guide.md` QNX Hypervisor "Bring-up"). Automating this fully was judged lower-value than getting the other four profiles' day-to-day switching solid first. |
| Power-cycle + verify boot automatically | **Power-cycling stayed manual/physical** for QNX-family profiles (no SSH-reachable shutdown path by default); `switch-os.sh to` instead prints an explicit reminder (`>>> Power-cycle the Pi now...`) rather than silently assuming it happened. **Verification** was built, but as a *separate* tool rather than folded into the switch command: `scripts/common/verify.sh` (`rpi-ctl.sh verify`), which checks service health plus app-log freshness after you've power-cycled and given the board time to boot. |
| Single helper, one tool | Ended up as **two cooperating layers** instead of one: `switch-os.sh` (host-only, lower-level, no build-machine awareness) and `rpi-ctl.sh` (either machine, wraps `switch-os.sh` *and* every build step, proxying build actions to the build machine over SSH transparently). See `10-control-center.md`. |

## Why it diverged from the plan (and why that's fine)

The plan assumed one profile switch would want to *also* trigger
rebuild/verification as one atomic action. In practice, hardware bring-up
revealed these are usefully **separate steps with separate failure modes**:
a rebuild can fail on the build machine for reasons unrelated to switching
(missing QNX SDK package, a Rust toolchain issue); a switch can "succeed"
(file sync completes) while the board still fails to boot for reasons
unrelated to the switch itself (stale image, hardware glitch). Keeping
`use-profile.sh` → `switch-os.sh` → `rpi-ctl.sh build ...` → `rpi-ctl.sh
verify` as **composable, independently-runnable** stages made debugging
each one far easier than a single opaque "switch and verify" command would
have. `rpi-ctl.sh`'s interactive menu nests them back together for casual
day-to-day use, but each layer remains independently scriptable.

## Troubleshooting / common pitfalls

- **Expecting `switch-os.sh to <profile>` to rebuild anything** — it
  never does; it only syncs whatever is *already* staged in
  `/srv/rpi4/<profile>/tftp/`. Rebuild first (per-profile section of
  `12-setup-and-bringup-guide.md`), then switch.
- **Looking for SD-card automation that doesn't exist** — QNX Hypervisor's
  card flashing is intentionally manual; don't expect `switch-os.sh`/
  `rpi-ctl.sh` to touch `/dev/mmcblk0p1` for you.
- **Assuming `rpi-ctl.sh switch` and `switch-os.sh` differ in behavior** —
  they don't; `rpi-ctl.sh`'s `cmd_switch()` is a thin `exec
  "$HERE/switch-os.sh" "$@"` after a host-only role check. Use whichever is
  more convenient in context (`switch-os.sh` if you're already on the host
  and don't need build proxying; `rpi-ctl.sh` otherwise).
