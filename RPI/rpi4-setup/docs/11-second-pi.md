# 11 Adding a second physical Pi

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)

## What/Why

Everything in this project — all five OS profiles, every script, every doc
— has so far been developed and verified against **exactly one** physical
Raspberry Pi 4B. The TFTP/NFS host (`/srv/rpi4/`) was designed from day one
to support more than one Pi (per-serial TFTP subdirectories, a
profile-cloning script), but that support has **never been exercised
against real second hardware**. This doc is two things at once:

1. A **concrete, runnable checklist** for bringing up a second Pi on the
   one profile this has a tested clone path for (`linux/custom`).
2. An honest **status map** of what is believed to work vs. what is still
   theoretical, so nobody wastes a debugging session assuming multi-Pi
   support is more complete than it is. Every item below is explicitly
   tagged ✅ **verified on hardware**, 🧩 **written, not run**, or
   ❌ **not implemented at all**.

If you're looking for the single-Pi profile mechanics this builds on, read
[`03-profiles.md`](03-profiles.md) and
[`12-setup-and-bringup-guide.md`](12-setup-and-bringup-guide.md) first —
this doc only covers what changes when a *second* Pi enters the picture.

## The two scripts this depends on

### `new-profile.sh` — clone a profile for another Pi

```sh
#   usage: sudo PI_USER=tur461 PI_PASS=... [PI_PUBKEY=~/.ssh/id_ed25519.pub] \
#          ./new-profile.sh <new-name> <pi-ip> [--from linux/custom] [--host rpi2]
NAME=${1:?new profile name}; IP=${2:?pi ip address}; shift 2
FROM=linux/custom HOSTNAME_NEW=""
...
[ -d "/srv/rpi4/$FROM/rootfs/etc" ] || { echo "no such source profile: $FROM"; exit 1; }
mkdir -p "/srv/rpi4/$NAME"
rsync -aAXH --numeric-ids "/srv/rpi4/$FROM/" "/srv/rpi4/$NAME/"
PI_IP=$IP PI_HOST=${HOSTNAME_NEW:-rpi-$NAME} "$HERE/finalize-profile.sh" "$NAME"
EXPORT="/srv/rpi4/$NAME/rootfs $IP(rw,sync,no_subtree_check,no_root_squash)"
```

The critical line is `[ -d "/srv/rpi4/$FROM/rootfs/etc" ]` — this is a
**Linux-profile-only gate**. It full-copies an entire rootfs (several GB,
`rsync -aAXH`), reassigns it a fresh IP/hostname/NFS export via
`finalize-profile.sh`, and appends a dedicated `/etc/exports` line scoped
to just that Pi's IP. Nothing about QNX or Xen profiles is touched by this
script — see "What's untested" below for why.

### `use-profile.sh` — target a specific Pi by serial

```sh
#   no serial : single-Pi layout, files go to /srv/rpi4/tftp/   (EEPROM TFTP_PREFIX=0)
#   serial    : multi-Pi layout, files go to /srv/rpi4/tftp/<serial8>/  (EEPROM TFTP_PREFIX=1);
P=${1:?profile name}; SER=${2:-}
DST=/srv/rpi4/tftp${SER:+/$SER}
rsync -a --delete "$SRC" "$DST/"
```

This is the actual multi-Pi primitive: the RPi4 EEPROM's own
`TFTP_PREFIX` setting controls whether the Pi's firmware requests
`bootcode.bin` from the TFTP server root or from a subdirectory named
after its own serial number (see `rpi4-setup/bootconf.txt`:
`TFTP_PREFIX=0` by default — **every existing profile/doc assumes 0**,
i.e. single-Pi). Setting `TFTP_PREFIX=1` on a *given Pi's* EEPROM is what
makes `use-profile.sh <profile> <serial8>` apply to only that Pi, leaving
`/srv/rpi4/tftp/` (no suffix) free for whichever Pi still has
`TFTP_PREFIX=0`.

## Status map

| Item | Status | Detail |
|---|---|---|
| `use-profile.sh <profile> <serial8>` targets one Pi via per-serial TFTP dir | 🧩 written, not run | Logic is simple rsync-to-a-different-path; no reason to doubt it, but zero real second-hardware runs exist |
| `new-profile.sh` clones a **Linux** profile for a second Pi | 🧩 written, not run | Full script read above; depends only on `finalize-profile.sh`, which *is* hardware-verified (it's how every existing Linux profile was finalized) |
| `new-profile.sh` cloning a **QNX** profile | ❌ not implemented | gated out entirely by the `rootfs/etc` check; QNX's `rootfs` dir here is an NFS *storage* mount, not an OS tree, so there's no hostname/fstab state to rewrite the way Linux profiles have |
| `new-profile.sh` cloning a **Xen dom0** profile | ❌ not implemented | same gate; dom0's rootfs is a single shared Linux tree today, not yet per-Pi parameterized |
| Per-Pi distinguishable log-capture `source` names | ❌ not implemented | see item 2 below — a real blocker before 2 Pis can run the *same* profile concurrently |
| `switch-os.sh`/`rpi-ctl.sh switch` aware of "which Pi" | ❌ not implemented | always acts on the no-suffix `/srv/rpi4/tftp/` root; see item 3 below |
| DHCP/static-IP assignment for a second Pi | ❌ not automated | manual static IP passed to `new-profile.sh`, or a router-side DHCP reservation keyed on the Pi's MAC |

## What's untested / not yet designed for a second Pi

1. **`new-profile.sh` only clones Linux profiles.** It assumes
   `/srv/rpi4/<FROM>/rootfs/etc` exists, which is true for `linux/*` but
   not for `qnx/native`, `qnx/hypervisor`, or `xen/dom0` (QNX IFS images
   and the Xen dom0 blob don't have a traditional writable `rootfs/etc` in
   the same sense — QNX's `rootfs` here is an NFS *storage* mount, and
   Xen's dom0 rootfs is a single shared Linux rootfs). Cloning a
   QNX/Xen profile for a second Pi needs either:
   - a straight `rsync` of `tftp/` + `rootfs/` (no `finalize-profile.sh`
     equivalent exists for QNX/Xen — they don't carry per-Pi
     hostname/fstab state the way Linux profiles do), or
   - a small QNX/Xen-aware variant of `new-profile.sh` if genuinely
     independent per-Pi state (hostname, storage mount point) is needed.
2. **Log-capture source names collide across Pis.** `ws_client.c`
   currently sends a fixed `source` string (e.g. `qnx-native-cpp`) with no
   per-Pi distinguishing tag, and `rpi-log-capture.service` writes one log
   file per `source`. Two Pis running the same profile would interleave
   into the same log file. Needs a `source` suffix (e.g. hostname/serial)
   before a second Pi runs the same OS profile concurrently with the
   first. (The Xen domU side of this is already solved via
   `SYSINFO_POLLER_SOURCE` — see
   [`07-custom-apps.md`](07-custom-apps.md) — the same trick could extend
   to a second-Pi suffix with a small deploy-script change.)
3. **`rpi-ctl.sh switch`/`switch-os.sh`** have no concept of "which Pi" —
   they always act on `/srv/rpi4/tftp/` (single-Pi layout). Multi-Pi
   support would need a `--serial <serial8>` passthrough into
   `use-profile.sh`'s existing per-serial directory support.
4. **DHCP/IP assignment** for a second Pi is manual (static IP passed to
   `new-profile.sh`, or a router/DHCP reservation keyed on the Pi's MAC) —
   not automated anywhere in these scripts.

## Step-by-step: bringing up a second Pi (Linux, first boot)

This is the fully worked-through version of the checklist, written so it's
followable without cross-referencing other docs mid-task. **Everything in
this section is 🧩 written-but-unverified** until someone actually runs it
against real second hardware and this doc is updated.

### Step 0 — decide on identifiers before touching anything

Pick, in advance:
- a profile name for the clone, e.g. `linux/custom-pi2` (keeps it visibly
  distinct from the original `linux/custom`)
- a static IP not already in use, e.g. `192.168.0.12`
- a hostname, e.g. `rpi2`

### Step 1 — find the new Pi's serial number

Boot the new Pi once on *any* SD card/OS you have handy (it does not need
to be part of this project yet) and read its serial:
```sh
# on the new Pi itself (or via its own SSH if it's reachable)
grep Serial /proc/cpuinfo
# Serial          : 100000009a1b2c3d4
```
Take the **last 8 hex digits**: `9a1b2c3d`. This becomes `<serial8>` for
every command below.

### Step 2 — set `TFTP_PREFIX=1` on the new Pi's EEPROM

The default `bootconf.txt` in this repo has `TFTP_PREFIX=0` (single-Pi
layout) — **do not apply that file unmodified to a second Pi**, or its
firmware will fetch from the same no-suffix TFTP root as the first Pi and
the two will collide. Make a per-Pi copy instead:
```sh
cat > /tmp/bootconf-pi2.txt << 'EOF'
[all]
BOOT_UART=0
WAKE_ON_GPIO=1
POWER_OFF_ON_HALT=0
BOOT_ORDER=0xf21
TFTP_IP=192.168.0.5
TFTP_PREFIX=1
EOF
```
If the new Pi is already SSH-reachable (e.g. still booted off its original
SD card with network access), apply it the same way the first Pi's EEPROM
was configured:
```sh
PI_HOST=<new-pi-ip-or-hostname> ./eeprom-apply.sh /tmp/bootconf-pi2.txt
# reads/writes via: ssh -t $PI_HOST 'sudo rpi-eeprom-config --apply ...'
```
If it isn't reachable yet, use Raspberry Pi Imager's "Edit bootloader
config" option against a spare SD card instead, then boot the Pi off that
card once to apply it. Background on the EEPROM config format itself:
[`rpi_docs/14-eeprom-ipl-firmware.md`](../../rpi_docs/14-eeprom-ipl-firmware.md).
> **Safety net inherited from the single-Pi setup**: keep `BOOT_ORDER=0xf21`
> (SD card still in the chain) while experimenting, exactly as the comment
> in `eeprom-apply.sh` says — it's your recovery path if netboot ever goes
> wrong on this second Pi too.

### Step 3 — clone the profile

```sh
cd ~/works/embedded/rpi4-setup
sudo PI_USER=tur461 PI_PASS='choose-a-password' \
     PI_PUBKEY=~/.ssh/id_ed25519.pub \
     ./new-profile.sh linux/custom-pi2 192.168.0.12 \
       --from linux/custom --host rpi2
```
What this actually does (see script excerpt above): full `rsync -aAXH`
copy of `/srv/rpi4/linux/custom/` → `/srv/rpi4/linux/custom-pi2/` (expect
this to take a while — it's a full rootfs, several GB), then
`finalize-profile.sh` rewrites `cmdline.txt`'s `ip=` argument, the
rootfs's `/etc/hostname`/`/etc/hosts`, and provisions the `PI_USER`
account — then appends a new scoped NFS export line to `/etc/exports` and
reloads it (`exportfs -ra`).

### Step 4 — activate it for *this Pi only*, by serial

```sh
sudo ./use-profile.sh linux/custom-pi2 9a1b2c3d
# -> rsyncs /srv/rpi4/linux/custom-pi2/tftp/ into /srv/rpi4/tftp/9a1b2c3d/
# -> "TFTP root (9a1b2c3d) now serves profile: linux/custom-pi2"
```
Note this does **not** touch `/srv/rpi4/tftp/` (no suffix) at all — the
original Pi's active profile is completely unaffected.

### Step 5 — power on and verify

Power-cycle the new Pi (with the network cable connected, and the SD card
still in the slot per the safety net above — it should still prefer
network boot per `BOOT_ORDER=0xf21`, but if the TFTP serial-prefix
plumbing has any bug, falling back to SD rather than hanging is the
point). Then:
```sh
# add to ~/.ssh/config for convenience:
#   Host rpi2
#     HostName 192.168.0.12
#     User tur461
ssh rpi2 uname -a
ssh rpi2 'cat /proc/cpuinfo | grep Serial'   # confirm it matches <serial8>
```

### Step 6 — update this doc

Whatever actually happened — move the relevant items in "Status map" and
"What's untested" from 🧩/❌ to ✅, note any real-hardware surprises (there
will probably be at least one), and file follow-up items for whatever
broke.

## Extending to QNX / Xen profiles on a second Pi

Not recommended until the Linux path above has been verified at least
once. If/when you do want a second Pi running `qnx/native`, `qnx/hypervisor`,
or `xen/dom0` concurrently with the first Pi's own instance of the same
profile, first resolve item 2 in "What's untested" (log-capture `source`
collisions) — otherwise both Pis' JSON samples interleave into the exact
same `/var/log/rpi-apps/<source>.log` file on the host with no way to tell
them apart after the fact.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | Fix |
|---|---|---|
| New Pi still boots the *other* Pi's profile | `TFTP_PREFIX` left at `0` (or not applied at all), so its firmware requests from the no-suffix root | re-apply `bootconf-pi2.txt` with `TFTP_PREFIX=1` and re-verify with `ssh -t <pi> 'sudo rpi-eeprom-config'` |
| `new-profile.sh` exits "no such source profile" | `FROM` points at a QNX/Xen profile (no `rootfs/etc`) | clone from a `linux/*` profile only; see "Status map" |
| `new-profile.sh` exits "/srv/rpi4/\<name\> already exists" | re-ran the clone with the same profile name | pick a new name, or `sudo rm -rf /srv/rpi4/<name>` first if it was a false start (irreversible — it's the whole cloned rootfs) |
| Second Pi gets an IP but the first Pi's SSH session drops / NFS hiccups | the new `/etc/exports` line's IP typo'd to overlap the first Pi's IP/subnet | check `exportfs -v` output matches exactly the intended per-Pi IP, not a wildcard |
| Both Pis' app logs appear interleaved in one file | ran the *same* non-Linux profile on both Pis before fixing the `source`-name collision (item 2) | don't run the same non-Linux profile on two Pis concurrently yet; see "Extending to QNX / Xen profiles" above |
| `eeprom-apply.sh` hangs or fails to connect | new Pi isn't SSH-reachable yet (no OS/network configured) | use Raspberry Pi Imager's bootloader-config SD card option instead for the very first EEPROM write |

## See also

- [`rpi_docs/16-new-setup-and-new-pis.md`](../../rpi_docs/16-new-setup-and-new-pis.md)
  §B — the original multi-Pi design notes (Linux-only, "written not run").
- [`03-profiles.md`](03-profiles.md) — the profile layout these scripts
  operate on.
- [`07-custom-apps.md`](07-custom-apps.md) — the `ws_client`/log-capture
  pipeline referenced in item 2 above.
- [`12-setup-and-bringup-guide.md`](12-setup-and-bringup-guide.md) — the
  single-Pi operator playbook this doc assumes as background.
