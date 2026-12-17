# Setup & bring-up guide (all profiles)

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)

This is the **operator playbook**: one place with concrete, step-by-step
instructions to set up, bring up, verify, and troubleshoot every profile
this project supports. The other numbered docs are the deep-dive
investigation records (how each bug was found); this doc is the "just tell
me the commands" version, kept in sync with them.

## What/Why

This laptop runs a TFTP+NFS server; the Pi has **no OS on its own SD card**
for four of the five profiles — it fetches its boot files and root
filesystem entirely over the network every time it powers on. That one
piece of infrastructure (`/srv/rpi4/` + `in.tftpd` + NFS exports) is shared
by five completely different operating systems, selected by copying one
profile's files into the place the Pi's firmware actually looks. If you've
never worked with network boot before: think of it as "the SD card is on
the laptop, not the Pi" — swapping which OS boots is a file-copy operation
on the laptop, not anything done to the Pi itself.

## TL;DR — if you only read one section

```sh
cd ~/works/embedded/rpi4-setup

./switch-os.sh list                  # what profiles exist, which is active
./switch-os.sh to qnx/native         # stage a profile onto the LIVE tftp root
rpi reboot                            # or physically power-cycle the Pi
./switch-os.sh status                 # confirm services + active profile + log tail
./switch-os.sh logs qnx/native -f     # watch its app heartbeat stream in
```
**The one rule that matters more than anything else below**: `switch-os.sh
to <profile>` must be re-run after *every* rebuild of that profile's
files — **even if that profile is already the active one** — because the
sync from the per-profile staging directory into the live TFTP root is a
one-shot copy, not a live link. Skipping this step is the single most
time-expensive mistake made across this whole project (see "Universal
model" below for the full explanation and a real incident).

Jump to a profile: [Universal model](#universal-model-read-this-first) ·
[Linux](#profile-linux-customprebuilt) · [QNX native](#profile-qnx-native) ·
[QNX Hypervisor](#profile-qnx-hypervisor-host--guest) ·
[Xen dom0](#profile-xen-dom0) · [Xen domU (guest1)](#profile-xen-domu-guest1)

---

## Universal model (read this first)

Every profile lives at `/srv/rpi4/<profile>/{tftp,rootfs}` on this host
(see `03-profiles.md`). **Two different directories matter and they are
easy to confuse:**

- `/srv/rpi4/<profile>/tftp/` — the **staging** copy for that profile.
  Rebuild scripts deploy here.
- `/srv/rpi4/tftp/` — the **live** TFTP root that `in.tftpd` actually
  serves (see `/etc/systemd/system/multi-user.target.wants/tftpd.service`).
  This is populated by `rsync --delete` **once**, on demand, by:
  ```sh
  cd ~/works/embedded/rpi4-setup
  ./switch-os.sh to <profile>        # e.g. qnx/native, xen/dom0, linux/custom
  # or the lower-level equivalent:
  ./use-profile.sh <profile>
  ```

### Staging vs. live, visually

```
/srv/rpi4/
├── linux/
│   ├── prebuilt/tftp/   ─┐
│   └── custom/tftp/    ─┤   STAGING copies — one per profile.
├── qnx/                  │   Build/deploy scripts write here. The Pi's
│   ├── native/tftp/    ─┤   firmware never reads these directly.
│   └── hypervisor/tftp/─┤
├── xen/                   │
│   └── dom0/tftp/      ─┘
│
└── tftp/                 <── LIVE root. in.tftpd ONLY ever reads from here.
    ├── bootcode.bin           Populated by a ONE-SHOT `rsync -a --delete`
    ├── start4.elf             from whichever profile's staging dir was
    ├── config.txt             last selected with:
    ├── cmdline.txt               use-profile.sh <profile>  (or switch-os.sh to <profile>)
    ├── kernel8.img / ifs-*.bin
    └── .profile               <- just the profile name, so `switch-os.sh
                                   current`/`list` know what's active
```
The arrow only ever points **staging → live**, and only when a switch
command runs it. Editing/rebuilding straight into a profile's `tftp/`
directory has **zero effect on the Pi** until that happens — there is no
symlink, bind-mount, or inotify watch tying the two together.

**The #1 mistake that wastes the most time**: editing/rebuilding a profile
that is *already* the active one, and expecting the board to pick up the
change on the next power cycle. It won't — the sync is one-shot, not a
live link. **Always re-run `switch-os.sh to <profile>` after every rebuild,
even if that profile is already active.** (This exact mistake cost an
entire multi-hour debugging session on `qnx/native` once — see
`04-qnx-native.md` bug #9.)

Other universal commands:
```sh
./switch-os.sh list                 # every known profile + which is active
./switch-os.sh status                # service health + active profile + log tail
./switch-os.sh logs <profile> [-f]   # tail that profile's app-log capture
rpi reboot | rpi poweroff            # power-cycle the Pi over SSH (only works if its
                                      # current OS is SSH-reachable, e.g. Linux/Xen dom0 -
                                      # for QNX profiles, power-cycle physically)
rpi term                             # serial console (picocom, exit Ctrl-A Ctrl-X)
rpi log [secs] [file]                # capture serial output to a file
serial.sh who                        # check nothing else already holds /dev/ttyUSB0
                                      # before starting a capture (stale readers garble output)
```

General debugging notes that apply to **every** profile:
- The serial adapter is laptop-USB-powered, not Pi-powered — it stays
  enumerated across every Pi power cycle. Silence on the console is never
  explained by the USB adapter disconnecting.
- A real QNX/Xen netboot has a reproducible 45-90s window of **zero**
  serial output before the first banner line (RPi EEPROM → bootcode →
  TFTP-of-the-image stage) — don't mistake this for a hang.
- Before starting any serial capture, confirm exactly one reader holds the
  port: `ps aux | grep "ttyUSB0\|picocom"` / `serial.sh who`. Duplicate
  readers interleave bytes and produce garbled-looking (but otherwise
  harmless) output.
- If a profile's boot/bring-up fails, first check `switch-os.sh list` to
  confirm the TFTP root is actually serving the profile you think it is,
  and `md5sum` the staging vs. live copy of the key boot artifact to rule
  out the staleness trap above before debugging anything else.

---

## Profile: Linux (custom/prebuilt)

**Status: working, this is the original/default profile.** Full dedicated
documentation already exists and is not duplicated here — start at
`/home/tur461/works/embedded/rpi_docs/00-quickstart.md`, and use
`/home/tur461/works/embedded/rpi_docs/19-troubleshooting.md` +
`20-command-reference.md` for issues/commands. Short version:

### Setup (one-time)
1. Host TFTP+NFS: `setup-host.sh` (Arch/Debian/Fedora supported).
2. Build machine: `setup-build-machine.sh`, then `build-kernel.sh`.
3. `finalize-profile.sh custom` to make the built kernel+rootfs
   NFS-root-bootable.

### Bring-up (every time)
```sh
rpi deploy            # build + pull --activate + reboot, the full loop
# or individually:
rpi build && rpi pull --activate
./switch-os.sh to linux/custom
rpi reboot             # or physically power-cycle
```

### Verify
```sh
rpi status             # live profile, Pi kernel version, uptime, temp
ssh rpi4 uname -a
```

### Issues & solutions
See `rpi_docs/19-troubleshooting.md` for the full list (network/DHCP, NFS
mount, U-Boot env, EEPROM, driver/DTB loop issues). This profile is the
most mature and least likely to need fresh debugging.

### Worked example: full session (boot → verify → use → switch away)

This is a plausible full transcript based on the scripts above — the exact
timings/output will vary, but the shape and commands are real:
```sh
$ ./switch-os.sh to linux/custom
TFTP root now serves profile: linux/custom
>>> Power-cycle the Pi now to boot into 'linux/custom'.
>>> Capture live logs with: ./switch-os.sh logs linux/custom -f

$ rpi reboot
# (Pi re-netboots: firmware -> TFTP of bootcode/start4.elf/kernel8.img ->
#  NFS-root mount -> systemd -> getty)

$ rpi status
profile: linux/custom   kernel: 6.x.y-custom+   uptime: 0:00:42   temp: 41.8'C

$ ssh rpi4 uname -a
Linux rpi4 6.x.y-custom+ #1 SMP PREEMPT ... aarch64 GNU/Linux

# done testing linux/custom; switch the Pi to QNX native instead
$ ./switch-os.sh to qnx/native
TFTP root now serves profile: qnx/native
>>> Power-cycle the Pi now to boot into 'qnx/native'.
$ rpi reboot
```
Notice `rpi reboot` still worked for the *second* switch even though the
Pi is about to boot a completely different OS — it's just SSH'ing into
whatever is currently live (Linux) and asking it to reboot; the firmware
then fetches whatever the newly-switched TFTP root now contains.

---

## Profile: QNX native

**Status: working, hardware-verified, fully automated (no manual steps
needed after a power cycle)** as of this session.

### Setup (one-time, build machine)
1. QNX SDP 8.0 + RPi4 BSP installed (`~/qnx/sdp/qnx800`).
2. **Important**: the buildfile actually being iterated on and deployed
   this session is a separate, hand-maintained copy at
   `~/bsp-qsc-prebuilt/images/rpi4-dev.build` (→ `ifs-rpi4-dev.bin`), **not**
   the one `scripts/qnx/build-ifs.sh native` uses
   (`~/qnx/sdp/qnx800/bsp/images/rpi4.build` → `ifs-rpi4.raw`). These are
   two parallel copies of similar content — if you use `build-ifs.sh`
   instead of hand-building `rpi4-dev.build`, your custom
   `/scripts/board_startup.sh` fixes (see below) won't be there. Treat
   `~/bsp-qsc-prebuilt/images/rpi4-dev.build` as authoritative until these
   are reconciled into one buildfile.
3. Custom apps already wired into the IFS: `/usr/bin/sysinfo-poller-qnx-cpp`
   and `-rust`, autostarted via `/scripts/board_startup.sh` (hooked from
   the BSP's own `customize_startup.sh`).

### Rebuild + deploy (every time you change the buildfile)
```sh
ssh build
bash -c '
  cd ~/bsp-qsc-prebuilt/images
  source ~/qnx/sdp/qnx800/qnxsdp-env.sh   # must run under bash, build machine
                                           # login shell is fish and cannot source it
  cp rpi4-dev.build rpi4-dev-go.build
  sed -i "s/u reg/u arg/" rpi4-dev-go.build   # U-Boot "go" boot needs the FDT pointer
                                               # passed as an arg, not read from a register
  mkifs -v -r../prebuilt rpi4-dev-go.build ifs-rpi4-dev.bin
'
exit
scp build:~/bsp-qsc-prebuilt/images/ifs-rpi4-dev.bin /srv/rpi4/qnx/native/tftp/ifs-rpi4-dev.bin
cd ~/works/embedded/rpi4-setup
./switch-os.sh to qnx/native       # REQUIRED even if qnx/native is already active - see
                                   # "Universal model" above; this is the step that was
                                   # repeatedly skipped and cost a whole debugging session
```

### Bring-up
Power-cycle the Pi (physically — QNX native has no SSH-reachable shutdown
path from the host side by default). Wait ~60-90s for the first serial
banner.

### Verify
Over serial (`rpi term`), once booted:
```sh
mount | grep qnx-storage              # -> 192.168.0.5:/srv/rpi4/qnx/native/rootfs ... NFSv3
pidin | grep -E 'fs-nfs3|poller'       # fs-nfs3 + both poller processes alive
ifconfig genet0 | grep 'inet '         # a real 192.168.0.x address, not 169.254.x.x
```
On the host: `tail -f /var/log/rpi-apps/qnx-native-{cpp,rust}.log` should
show fresh JSON lines every 5s.

### Issues & solutions
Full writeup with root causes in `04-qnx-native.md`; summary table:

| Issue | Symptom | Cause | Fix |
|---|---|---|---|
| No network interface at all | DHCP never even tries | stock buildfile used `-u reg` instead of `-u arg` for the U-Boot `go` boot path, so QNX got a garbage FDT pointer | `sed -i 's/u reg/u arg/'` on the buildfile before `mkifs` (already in the rebuild steps above) |
| `display_msg: command not found` in `board_startup.sh` | script fails early | `display_msg` is a startup-script-only builtin, not available in a plain `ksh` script | use `echo` instead |
| NFS mount wrong path | mount fails, wrong path in error | script mounted `/srv/rpi4/qnx/native/storage` but the real export is `/srv/rpi4/qnx/native/rootfs` | fix the path in `board_startup.sh` |
| `mkdir -p /mnt/qnx-storage` fails at runtime | mount has nowhere to go | IFS root is read-only | bake the dir in via `[type=dir perms=0777] /mnt/qnx-storage` buildfile entry |
| genet0 never gets a real DHCP lease | `ifconfig genet0` shows only `169.254.x.x` or nothing | PHY link-renegotiation doesn't always complete cleanly across the U-Boot→QNX handoff; **and** doing the recovery bounce too early in boot (before the network stack settles) can itself fail | explicit `ifconfig genet0 down`→`up`+`dhcpcd` restart, wrapped in an **outer retry loop** (up to 4 attempts with increasing settle delay) — a single bounce + passive wait is not enough |
| NFS mount races DHCP | "Invalid argument" even though network is fine moments later | stock boot backgrounds `dhcpcd` and proceeds immediately | bounded (~30s) wait loop for a real non-link-local IPv4 address before any mount attempt |
| Console hangs solid, needs power cycle | typing anything gets no response after a mount attempt | QNX's default `mount -t nfs` is a **hard** mount with no timeout; mounting against an unreachable host/NFS blocks forever | ping-based reachability pre-check before ever mounting (QNX `ping` uses `-W <ms>`, not Linux's `-w <s>`!) + `-o soft,timeo=50,retrans=2` mount options as a second safety net |
| Mount fails "Invalid argument" even with network + host reachable | `fs-nfs3` isn't registered yet | `fs-nfs3` can silently die/exit without registering if launched too early in boot; restarting later always works | check `pidin \| grep fs-nfs3` and relaunch it on every iteration of the mount retry loop, not just retry the mount call |
| A rebuilt image appears to have "no effect" | boot behavior never changes despite real edits | rebuilt image deployed to the per-profile **staging** dir but `switch-os.sh to qnx/native` never re-run, so the **live** TFTP root still serves the old bytes | always re-run the profile switch after rebuilding, even for an already-active profile (see "Universal model") |
| `cpu_pct` in the poller JSON reads ~400% | cosmetic-only, not a boot/network bug | likely a units/scaling issue reading QNX's per-CPU (4-core) stats | non-blocking known issue, see `04-qnx-native.md` "Known remaining issues"; fix belongs in the app, not the boot scripts |

### Worked example: full session (boot → verify → use → switch away)

```sh
$ ./switch-os.sh to qnx/native
TFTP root now serves profile: qnx/native
>>> Power-cycle the Pi now to boot into 'qnx/native'.

# physically power-cycle; wait ~60-90s of silence before the first banner
$ rpi term
# ... U-Boot banner, then "qnxboot" env runs, then QNX 8.0 banner ...
# once at a QNX shell prompt:
% mount | grep qnx-storage
192.168.0.5:/srv/rpi4/qnx/native/rootfs on /mnt/qnx-storage type NFSv3
% pidin | grep -E 'fs-nfs3|poller'
    12345   1  fs-nfs3
    12401   1  sysinfo-poller-qnx-cpp
    12402   1  sysinfo-poller-qnx-rust
% ifconfig genet0 | grep 'inet '
        inet 192.168.0.10 netmask 0xffffff00 broadcast 192.168.0.255

# on the host, in another terminal:
$ ./switch-os.sh logs qnx/native -f
--- qnx-native-cpp.log ---
{"source":"qnx-native-cpp","uptime_s":58.9,"cpu_pct":399.90,"mem_used_kb":50084,"mem_total_kb":16433572}

# done; move the Pi back to Linux (QNX has no SSH shutdown path, so
# physically power-cycle after this switch):
$ ./switch-os.sh to linux/custom
```

---

## Profile: QNX Hypervisor (host + guest)

**Status: host + guest boot fully working, hardware-verified. Persistent
guest disk (virtio-blk) fully working. Guest-to-host networking
(virtio-net) comes up (no hang) but `ping` does not pass traffic — open,
investigated, non-blocking.**

### Setup (one-time, build machine)
1. Same QNX SDP base as native (`~/qnx/sdp/qnx800`).
2. Host image: `~/qnx/sdp/qnx800/bsp/images/rpi4-hypervisor.build` (built
   the same way as native, `-u reg` is actually **correct** here — see
   below).
3. Guest image: `scripts/qnx/build-hypervisor-guest-ifs.sh guest-1 --out <dir>`
   → `qnx800-guest-1.ifs`.
4. Guest config file (`.qvmconf`) — see `06-qnx-hypervisor.md` "Guest
   config file" section for the exact contents; the two lines that matter
   most:
   - `vdev gic version 2` — **required** on RPi4/BCM2711 (GICv2-only
     hardware); without it the guest's default GICv3 delivery runs fully
     software-emulated and **hangs the whole board solid** the first time
     an interrupt-driven vdev (virtio-net or virtio-blk) is actually used.
   - guest disk: `vdev virtio-blk ... hostdev qnx-guest-1-disk0.img` (a
     flat file on the NFS share).

### Bring-up
This profile boots from the **SD card**, not TFTP/netboot (a size-triggered
networking regression on netboot was never root-caused; SD-card boot
sidesteps it entirely — see `06-qnx-hypervisor.md` "Why SD-card boot").

1. **Flash the SD card** (no reader on this host, so it's done through the
   Pi itself, booted into `linux/prebuilt`):
   ```sh
   ./switch-os.sh to linux/prebuilt
   # physically power-cycle with the SD card inserted, then on the Pi:
   sudo mkfs.vfat -F 32 -n QNXBOOT /dev/mmcblk0p1
   sudo mkdir -p /mnt/qnxboot && sudo mount /dev/mmcblk0p1 /mnt/qnxboot
   # scp the 5 files staged by deploy-hypervisor-sdboot.sh onto the Pi, then:
   sudo cp kernel8-qnx.img start4.elf fixup4.dat bcm2711-rpi-4-b.dtb config.txt /mnt/qnxboot/
   sync && sudo umount /mnt/qnxboot
   ```
   (Staging those 5 files: `scripts/qnx/deploy-hypervisor-sdboot.sh` on the
   host. No EEPROM change needed — `bootconf.txt`'s `BOOT_ORDER=0xf21`
   already tries SD card before network.)
2. Copy the guest `.ifs` + `.qvmconf` to
   `/srv/rpi4/qnx/hypervisor/rootfs/` (NFS-exported, `192.168.0.0/24`).
3. Power-cycle with the card still inserted. Host QNX boots straight off
   the card (no U-Boot stage at all).
4. On the Pi (serial console), mount the guest storage and launch:
   ```sh
   fs-nfs3 &
   mount -t nfs 192.168.0.5:/srv/rpi4/qnx/hypervisor/rootfs /var/qnx-storage
   cd /var/qnx-storage
   qvm @qnx800-guest-1.qvmconf        # note the leading @ — qvm qnx800-guest-1.qvmconf
                                      # (no @) fails with "Unknown option"
   ```

### Verify
- Host: `ifconfig -a` shows a DHCP address, `ping` works, `ls -la
  /usr/sbin/qvm /usr/sbin/vpctl` shows both present.
- Boot log shows `Enabling EL1 host hypervisor support`,
  `syspage::hypinfo::flags=0x00000001`.
- Guest: boots to `[armv8 guest QNX 8.x guest 1]%` shell.
- Guest disk: `devb-virtio virtio smem=0x1c0d0000,irq=41 &` then `waitfor
  /dev/hd0`, `mkqnx6fs -q /dev/hd0`, `mount -t qnx6 /dev/hd0 /mnt` — write
  and read back a test file.

### Issues & solutions

| Issue | Symptom | Cause | Fix |
|---|---|---|---|
| Package install blocked | entitlement error installing QNX Hypervisor QSC package | per-account entitlement gap — QNX's catalog marks EULA/click-through-gated packages `__unavail__<N>` with `properties.unavailable.reason = "interactivefailure"`; the default build-machine myQNX account's SDP 8.0 Partner seat lacked Hypervisor entitlement while a second Education-seat account had it | switch `qnxsoftwarecenter_clt -myqnx.user/-myqnx.password` to an entitled account, run `-syncLicenseKeys`, then install `com.qnx.qnx800.target.hypervisor.{core,extras,svm,vdev.devel,libhyp,group}` + `com.qnx.qnx800.bsp.hypervisor_guest_{arm,x86}` — QNX Hypervisor is a separately-licensed product, not bundled with every SDP tier |
| `mkifs` fails: `Host file 'startup-bcm2711-rpi4' not available` | can't build the Hypervisor host image at all | `mkifs` resolves board-specific prebuilt binaries via `$QNX_TARGET/aarch64le/`, **not** `$PATH` — the Hypervisor BSP's prebuilts only land under `bsp/prebuilt/aarch64le/` | one-time fix: `rsync -a "$QNX_SDP/bsp/prebuilt/aarch64le/" "$QNX_TARGET/aarch64le/"` + re-apply exec bits on the copied binaries |
| Netboot regression above a certain image size | FDT error, DHCP retry loop, no `qvm`/`vpctl` | size-triggered (observed crossing ~37.9–43.6MB vs. a working ~37.37MB baseline), confirmed purely size- not content-triggered (a zero-padding-only test image reproduced it identically); exact RAM/DMA addressing threshold never root-caused | switch to **SD-card boot** entirely (see Bring-up above) — confirmed via a working reference project (`EhabMagdyy/QNX-Hypervisor`) that boots this same board via direct firmware (`start4.elf`) SD boot instead of U-Boot/TFTP |
| Board hangs solid on first virtio-net/virtio-blk interrupt | no echo, no Ctrl-C response, needs power cycle | RPi4/BCM2711 is GICv2-only hardware; guest's default GICv3 delivery runs fully software-emulated | add `vdev gic version 2` to the guest `.qvmconf` |
| `qvm qnx800-guest-1.qvmconf` → `Unknown option 'qnx800-guest-1.qvmconf'` | can't launch guest at all | undocumented `qvm` syntax requires a leading `@` for a config-file argument | `qvm @qnx800-guest-1.qvmconf` |
| Guest-to-host `ping` always 100% loss (both directions) | link up (`vp0`/`vtnet0` both `status: active`, correct IPs), but no traffic passes | isolated via interface counters to the **host's own `vp0` transmit path** specifically (`Ipkts` increments normally, `Opkts` stays 0 with `Oerrs` climbing on every host-initiated attempt, symmetric both directions); 7 different vdev/offload configs tried (incl. QNX's own documented worked example verbatim), all identical result; each failed TX correlates 1:1 with an `unsupported features (X, expecting Y)` warning | **open/unresolved** — not boot-blocking, documented in full in `06-qnx-hypervisor.md` "Guest-to-host networking"; untried leads: peer-node security policy, PCI-mode virtio-net instead of MMIO |
| `vp0` loses carrier entirely after disabling `-lro` | `ifconfig vp0` shows `status: no carrier`, doesn't self-recover even after re-enabling the flag | `vp0`'s `BRIDGELRO` flag appears tied to the peer-bridge mechanism itself, not just a perf knob | re-bind with `vpctl vp0 peer=... bind=...` to restore; **avoid toggling offload flags live** unless prepared to re-bind |
| No static IP after switching to SD-card boot | Pi gets a DHCP address instead of the fixed one other profiles use | SD-card boot bypasses U-Boot entirely, so `ipaddr=`/`serverip=` env vars no longer apply | NFS export broadened to `192.168.0.0/24(rw,sync,no_subtree_check,no_root_squash,insecure)` in `/etc/exports` |

---

## Profile: Xen dom0

**Status: hardware-verified, fully working.**

### Setup (one-time, build machine)
1. Xen source `~/xen` (tag `RELEASE-4.20.4`), built with:
   ```sh
   cd ~/xen
   CROSS_COMPILE=aarch64-linux-gnu- HOSTCC=gcc HOSTCXX=g++ XEN_TARGET_ARCH=arm64 \
     make -j"$(nproc)" dist-xen
   ```
   (`HOSTCC`/`HOSTCXX` must be forced to native gcc/g++ or Xen cross-compiles
   its own host tools like `fixdep` and they fail to execute.
   `XEN_TARGET_ARCH=arm64` must be explicit — switching git tags can leave a
   stale x86 `xen/xen/.config` that must be deleted first.)
2. dom0 kernel: same `rpi-linux` tree as the Linux profile, built
   **out-of-tree** (`scripts/xen/build-dom0-kernel.sh`, uses `O=` so it
   never clobbers the Linux profile's own build) with
   `scripts/xen/xen-dom0.config` fragment merged in.
3. Combined boot blob: `scripts/xen/build-dom0-blob.sh` concatenates the
   `xen` ELF + gzip-compressed dom0 `kernel8.img` into one file (firmware's
   `initramfs` trick only preloads one blob).
4. Pre-baked device tree: `scripts/xen/build-dom0-dtb.sh` bakes
   `/chosen/module@1` + `xen,xen-bootargs`/`xen,dom0-bootargs` into
   `bcm2711-rpi-4-b.dtb` at **build time** (see "Issues" below for why not
   at boot time).

### Bring-up
```sh
./switch-os.sh to xen/dom0
# physically power-cycle (or rpi reboot if currently on an SSH-reachable profile)
```

### Verify
```sh
ssh tur461@192.168.0.10 uname -a     # Linux ...-xen-dom0+ ...
ssh tur461@192.168.0.10 'xl list'    # shows Domain-0
tail -f /var/log/rpi-apps/xen-dom0-{cpp,rust}.log
```
Boot sequence: Xen banner → all 4 CPUs up → dom0 Linux boots → mounts
NFS-root → `systemd` reaches `getty.target` →
`sysinfo-poller-{cpp,rust}.service` autostart.

### Issues & solutions

| Issue | Symptom | Cause | Fix |
|---|---|---|---|
| U-Boot `tftpboot` for the ~10MB dom0 kernel unreliable | firmware/bootloader watchdog reset, reboot loop, before transfer completes | this board/size combination | combined single-blob approach (same trick as QNX's IFS) via `build-dom0-blob.sh`, loaded with one `initramfs` call |
| Board hangs/reboots setting up Xen's required `/chosen` DT nodes at boot time | `fdt mknode`/`fdt set` in the `xenboot` U-Boot env var crashes | this U-Boot build's `fdt set` crashes on the **second** such call against a node created earlier in the same boot session — independent of property name/value/node name/FDT headroom | bake all four required properties into the dtb at **build time** instead (`build-dom0-dtb.sh`/`fdtput`); `xenboot` needs zero runtime `fdt mknode`/`fdt set` calls |
| `xl`/toolstack version mismatch after installing domU tooling | `xenstored`/`xenconsoled` won't start, or `xl create` fails with an LLC-coloring hypercall error | Debian's `xen-utils` package version doesn't match the hand-built hypervisor | rebuild Xen itself at the matching release tag (see Xen domU profile below for the full story) |

---

## Profile: Xen domU (guest1)

**Status: hardware-verified, fully working** (`ping`/`ssh` to the guest,
both apps streaming). Reference template for any future additional domU
guests.

### Setup (one-time)
1. Guest kernel + minimal rootfs built (`scripts/xen` + custom-apps build,
   see `09-xen-domu-guest1.md` "What's built and staged").
2. `xl`/`xenstore` toolstack installed into **dom0's rootfs** (Debian
   trixie: `xen-utils-4.20` — only version packaged; see "Issues" below for
   why the hypervisor had to be rebuilt to match).
3. `guest1.cfg` (`scripts/xen/guest1.cfg`): **routed**, not bridged,
   networking —
   ```
   vif = ['script=vif-route,ip=192.168.0.11']
   ```
   plus kernel `ip=...gw=192.168.0.10` (dom0's own address as next hop, not
   the LAN router — routed mode means dom0 is the guest's only hop).
4. dom0-side routing support (`scripts/xen/setup-guest-net-and-launch.sh`
   sets these, persisted via `/etc/sysctl.d/99-xen-domu-routing.conf`):
   ```
   net.ipv4.ip_forward=1
   net.ipv4.conf.eth0.proxy_arp=1
   ```

### Bring-up
```sh
./switch-os.sh to xen/dom0           # domU rides on top of dom0, same base image
# physically power-cycle with the SD card removed (QNX Hypervisor's SD card
# takes boot priority over network per bootconf.txt - must be physically out)
ssh tur461@192.168.0.10
sudo ~/works/embedded/rpi4-setup/scripts/xen/setup-guest-net-and-launch.sh guest1
# NOT automatic - must be run manually after every dom0 boot (see "Known
# remaining items" in 09-xen-domu-guest1.md if you want to wire this into
# a dom0 systemd unit)
```

### Verify
```sh
ping 192.168.0.11                    # from the host, via dom0's proxy-ARP
ssh tur461@192.168.0.11 uname -a     # Linux guest1 ...-xen-domu-guest1+ ...
tail -1 /var/log/rpi-apps/xen-domu-guest1-{cpp,rust}.log
# on dom0:
xl list                               # Domain-0 + guest1
xl console guest1                     # attach to its serial console (Ctrl-] to detach)
```

### Issues & solutions

| Issue | Symptom | Cause | Fix |
|---|---|---|---|
| dom0 crashes hard (watchdog reboot, no journal) when bridging networking | board hangs during the bridge-networking setup attempt | dom0's own rootfs is NFS-root **over eth0**; moving eth0's IP onto a bridge even briefly drops NFS connectivity long enough to hang the board | switch to **routed** networking (`vif-route` script) instead — never touches `eth0`'s own address at all; never flush/move an NFS-root dom0's own interface IP, for any reason |
| `xenstored`/`xenconsoled` won't start after installing domU tooling | daemons fail silently | `/etc/init.d/xen` does a strict version match (`/usr/lib/xen-$(xl info version)`); Debian's packaged `xl` (4.20) doesn't match the hand-built hypervisor (4.19.0) | (band-aid, not the real fix) `ln -s /usr/lib/xen-4.20 /usr/lib/xen-4.19` |
| `xl create guest1.cfg` fails: `LLC colors allocation failed: Function not implemented` | domain creation fails outright | Xen 4.20's `libxl` calls an ARM LLC/cache-coloring hypercall unconditionally on domain creation; that Kconfig option doesn't exist at all in the 4.19.0 hypervisor source | **real fix**: rebuild the hypervisor itself at the exact matching tag (`RELEASE-4.20.4`) via `scripts/xen/build-xen.sh`, re-stage the boot blob, re-run `switch-os.sh to xen/dom0`, power-cycle — no symlink hack needed afterward |
| `sshd` silently falls back to password auth for a user that has a key | public-key auth doesn't work, only password | guest rootfs's `/home/<user>` ended up owned by `root:root` from a manual seeding step; `sshd`'s `StrictModes` rejects key auth on wrongly-owned home dirs | `chown -R <uid>:<uid> .../rootfs/home/<user>` (no reboot needed, NFS-root takes effect immediately) |
| Guest doesn't come up after a dom0 reboot | `xl list` shows only `Domain-0` | guest launch isn't automated | re-run `setup-guest-net-and-launch.sh guest1` manually (see Bring-up above) |

---

## Summary status table

| Profile | Boot path | Status | Manual steps needed after power-on? |
|---|---|---|---|
| `linux/custom` / `linux/prebuilt` | TFTP+NFS netboot | Working (baseline) | No |
| `qnx/native` | TFTP (IFS), NFS for extra storage | Working, fully automated | No |
| `qnx/hypervisor` (host) | **SD card** (not netboot) | Working | No |
| `qnx/hypervisor` (guest) | launched from host shell | Working (disk ok; networking link-up only, no ping) | Yes — `fs-nfs3`/mount + `qvm @...` by hand each time |
| `xen/dom0` | TFTP (combined Xen+kernel blob) | Working | No |
| `xen/domu` (`guest1`) | launched from dom0 shell | Working | Yes — `setup-guest-net-and-launch.sh guest1` by hand each time |
