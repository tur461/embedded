# QNX native

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)

**Status: VERIFIED WORKING on real hardware** (netboot, custom apps autostart,
live log streaming to this host) as of this session. All three todos
(`uboot-qnxboot`, `qnx-native-tftp-populate`, `qnx-native-hw-verify`) done.

## What is this, and why does it exist?

"QNX native" means the RPi4 netboots straight into **QNX Neutrino 8.0**
(no Linux, no hypervisor) — the whole OS is one monolithic image called an
**IFS** (Image File System: kernel + `procnto` + every driver/utility/app
baked into a single file, `ifs-rpi4-dev.bin`). U-Boot fetches that file over
TFTP, copies it to RAM, and jumps straight into it — there's no filesystem
mount or kernel/initrd split like Linux. This profile proves the RPi4 can
run a commercial RTOS with the exact same netboot/log-capture/profile-switch
infrastructure as the Linux and Xen profiles (see `12-setup-and-bringup-guide.md`
for the shared "Universal model").

If you've never touched QNX before: everything you'd expect from a Unix-ish
system (shell, `mount`, `ping`, processes) exists, but the *build* model is
very different — you don't "install packages", you declare every single
driver/file/permission/script that should exist in the final image inside a
plain-text **buildfile**, and a tool called `mkifs` bakes it all into one
binary. That buildfile is the single most important artifact in this
profile; most of the 9 bugs below were buildfile-level problems, not
application bugs.

## Build pipeline: two buildfiles, one authoritative

There are **two different, only loosely-related ways** to produce an IFS for
this profile, and conflating them is itself bug #9's root cause (see below).
Know the difference before you touch anything:

| | `scripts/qnx/build-ifs.sh native` | hand-maintained (**authoritative**) |
|---|---|---|
| Buildfile | `~/qnx/sdp/qnx800/bsp/images/rpi4.build` (stock BSP copy) | `~/bsp-qsc-prebuilt/images/rpi4-dev.build` |
| Output | `ifs-rpi4.raw` | `ifs-rpi4-dev.bin` |
| Custom apps / `board_startup.sh` fixes | **not present** | present, this is where all 9 bugs were actually fixed |
| When to use | Reference only / regenerating from a clean BSP | Every real rebuild this session |

```sh
#!/usr/bin/env bash
# scripts/qnx/build-ifs.sh (excerpt) - case statement picking buildfile + output name
case "$PROFILE" in
  native)     BUILD_FILE=rpi4.build;             IFS_NAME=ifs-rpi4.raw ;;
  hypervisor) BUILD_FILE=rpi4-hypervisor.build;  IFS_NAME=ifs-rpi4-hypervisor.raw ;;
esac
```

That script is genuinely useful (it mirrors the BSP's own `Makefile`
logic — `INSTALL` must point at `bsp/prebuilt`, not `bsp/install`, and it
does the same `-u reg` → `-u arg` rewrite described in bug #1 below) — but
it operates on the **stock** `rpi4.build`, which has none of our custom
`/scripts/board_startup.sh` content wired in. **Until the two are
reconciled into one buildfile, treat `~/bsp-qsc-prebuilt/images/rpi4-dev.build`
as the only one that matters for this profile.** If you catch yourself
running `build-ifs.sh native` and wondering why your fixes "disappeared",
this is why.

### The real rebuild+deploy loop (every time you edit the buildfile)

```sh
ssh build
bash -c '
  cd ~/bsp-qsc-prebuilt/images
  # qnxsdp-env.sh sets $QNX_TARGET, PATH (mkifs, etc.) - must run under bash,
  # the build machine login shell is fish and cannot source a bash script.
  source ~/qnx/sdp/qnx800/qnxsdp-env.sh
  cp rpi4-dev.build rpi4-dev-go.build
  # U-Boot "go" boot passes the FDT pointer as an arg, not a fixed register - see bug #1.
  sed -i "s/u reg/u arg/" rpi4-dev-go.build
  mkifs -v -r../prebuilt rpi4-dev-go.build ifs-rpi4-dev.bin
'
exit
# Deploy to this profile's STAGING dir (not the live TFTP root - see bug #9!)
scp build:~/bsp-qsc-prebuilt/images/ifs-rpi4-dev.bin /srv/rpi4/qnx/native/tftp/ifs-rpi4-dev.bin
cd ~/works/embedded/rpi4-setup
./switch-os.sh to qnx/native       # REQUIRED even if qnx/native is already active
```

The `-r../prebuilt` flag tells `mkifs` where to resolve relative file
references inside the buildfile (e.g. `/lib/dll/devs-genet.so=devs-genet.so`)
against — `bsp/prebuilt`, which is QSC's prebuilt binaries tree, **not**
`bsp/install` (a known BSP gotcha: `install/` is missing
`startup-bcm2711-rpi4` entirely).

## Bugs found and fixed during hardware bring-up

1. **`startup-bcm2711-rpi4 -u reg` vs `-u arg`**: the stock buildfile's
   startup invocation assumes firmware-direct boot (`-u reg`, reads its FDT
   pointer from a fixed register convention). Since we boot via U-Boot's
   `go 0x80000 ${fdt_addr}` command (passing the FDT address as an explicit
   argument), this must be `-u arg` instead (exactly what the BSP's own
   `Makefile` does for its `ifs-rpi4.raw` target via `sed -i 's/u reg/u arg/'`
   — we just hadn't carried that over into the custom dev buildfile). Without
   this fix, QNX received a garbage FDT pointer (`0x00000002`), and while the
   kernel/startup itself still booted, **no network interface was ever
   created at all** (`io-sock`'s `genet` driver needs the real FDT to find
   its MMIO/IRQ resources) - so DHCP/apps could never connect.

   The stock BSP `Makefile` does this exact rewrite for its own target:
   ```make
   # ~/qnx/sdp/qnx800/bsp/images/Makefile
   $(HOST_SED) -i 's/u reg/u arg/' $(BOARD)-go.build
   ```
   and the stock buildfile really does ship with `-u reg`:
   ```
   # ~/qnx/sdp/qnx800/bsp/images/rpi4.build, line 11
   startup-bcm2711-rpi4 -v -D miniuart -W 2500 -u reg -r 0,4096,1
   ```
   — the hand-maintained `rpi4-dev.build` simply never had the equivalent
   rewrite applied until this was traced down. It now does, baked into every
   rebuild (see the `sed` line in the rebuild loop above).
2. **`display_msg` isn't available in a plain `ksh` script context** - it's a
   startup-script-only builtin. Replaced with `echo` in `board_startup.sh`.
3. **Wrong NFS export path** - `board_startup.sh` mounted
   `/srv/rpi4/qnx/native/storage` but the real export (see `/etc/exports`) is
   `/srv/rpi4/qnx/native/rootfs`. Fixed.
4. **`mkdir -p /mnt/qnx-storage` failed at runtime** (IFS root is read-only) -
   fixed by baking the directory directly into the IFS via a
   `[type=dir perms=0777] /mnt/qnx-storage` buildfile entry instead of
   creating it at runtime.
5. **`genet0` NIC link-renegotiation glitch**: the driver doesn't always
   complete a clean PHY renegotiation across the U-Boot → QNX handoff from
   netboot. The interface is reachable enough for U-Boot's own TFTP fetch of
   the IFS, but intermittently fails to pass any real traffic afterwards (no
   DHCP lease, no ping) until explicitly bounced
   (`ifconfig genet0 down; ... up`) and `dhcpcd` restarted. Confirmed by
   hardware testing that an explicit bounce + fresh `dhcpcd` run reliably
   recovers it - **but only once the rest of the network stack has had time
   to settle**: doing the bounce immediately at the very start of boot (right
   as `customize_startup.sh`/`board_startup.sh` fires) can fail to obtain a
   lease at all even after a long wait, while repeating the identical bounce
   a little later always succeeds within a couple of seconds. Fixed by
   wrapping the whole bounce+DHCP sequence in an outer retry loop (up to 4
   attempts, increasing settle delay before each) instead of bouncing once
   and passively waiting longer. **See the worked walkthrough below** for
   exactly how this was diagnosed on real hardware.
6. **NFS mount race against DHCP**: the stock boot sequence starts `dhcpcd`
   in the background and immediately proceeds, so an NFS mount attempted too
   early reliably races ahead of DHCP completing. Fixed with a bounded
   (~30s) wait loop for a real (non link-local) IPv4 address before any
   network-dependent step runs.
7. **Hard NFS mount can hang the whole console forever** if the server/NFS
   service is unreachable (QNX's default `mount -t nfs` is a hard mount with
   no timeout). Fixed with (a) a ping-based reachability pre-check before
   ever attempting the mount (note: QNX's `ping` uses `-W <ms>`, not Linux's
   `-w <s>`), skipping the mount entirely if the host doesn't answer, and
   (b) `-o soft,timeo=50,retrans=2` mount options as a second safety net.
8. **`fs-nfs3` (the NFS client resource manager) can die/exit silently
   without registering if launched too early in boot**, making any
   subsequent `mount -t nfs` fail with "Invalid argument" even though the
   command and server are both fine - restarting it once things have
   settled always works. Fixed by checking (`pidin | grep fs-nfs3`) and
   relaunching it on every iteration of the mount retry loop, not just
   retrying the mount call itself.
9. **Deploy-path mixup (lost an entire debugging session to this)**: a
   rebuilt `ifs-rpi4-dev.bin` was copied straight into the per-profile
   staging dir, `/srv/rpi4/qnx/native/tftp/`, assuming that was already the
   live TFTP root since `qnx/native` was the active profile. It isn't — the
   TFTP daemon (`in.tftpd`, see
   `/etc/systemd/system/multi-user.target.wants/tftpd.service`) only ever
   reads from **`/srv/rpi4/tftp/`**, a *separate* directory populated by
   `rsync --delete` from the per-profile staging dir, done once by
   `use-profile.sh`/`switch-os.sh to <profile>`. That sync is a one-time
   copy, not a live link — re-running the switch command is required every
   time the *already-active* profile's own files change, otherwise the
   board keeps netbooting the old bytes with no error anywhere. Every "fix"
   this session appeared to have zero effect until this was found. **Always
   rebuild into the per-profile staging dir, then re-run
   `./use-profile.sh qnx/native` (or `switch-os.sh to qnx/native`)** to
   push it live — never hand-copy into `/srv/rpi4/tftp/` directly, or the
   staging dir and the live root silently drift apart.

## Worked walkthrough: diagnosing bug #5 (genet0 link-renegotiation) end-to-end

This is the methodology actually used, as a teaching example for anyone
debugging a new issue on this profile. The toolkit is always the same
three things: **serial console**, **`pidin`**, **mount checks** — there's
no SSH into QNX native, no remote debugger, just what you can see over
`/dev/ttyUSB0`.

**1. Symptom, observed over serial:**
```sh
rpi term          # picocom on /dev/ttyUSB0 — watch the boot live
```
```
Starting board customize script ...
Working around genet0 link-renegotiation issue (attempt 1) ...
Waiting for a DHCP lease on genet0 (attempt 1) ...
WARNING: dev host 192.168.0.5 unreachable - skipping NFS storage mount
Starting sysinfo-poller apps (C++ and Rust) ...
```
No crash, no error — but the host-side log tail
(`tail -f /var/log/rpi-apps/qnx-native-{cpp,rust}.log`) stayed empty. The
apps were running but had nothing to talk to.

**2. Narrow it down live, at the QNX shell (once it's up enough to type):**
```sh
ifconfig genet0 | grep inet
# -> inet 169.254.23.9 netmask 0xffff0000 broadcast 169.254.255.255
```
A `169.254.x.x` address is a link-local self-assigned fallback — proof DHCP
never actually completed, even though the link looked "up". This ruled out
"wrong NFS path" (bug #3) and "race against DHCP" (bug #6) as the sole
causes: waiting longer didn't help either, which pointed at the PHY/driver
itself rather than timing.

**3. Confirm it's intermittent and tied to boot timing, not permanently
broken:**
```sh
# manually, at the shell, well after boot had settled:
ifconfig genet0 down
sleep 1
ifconfig genet0 up
sleep 2
slay dhcpcd 2>/dev/null
dhcpcd -bqq genet0
sleep 3
ifconfig genet0 | grep inet
# -> inet 192.168.0.47 netmask 0xffffff00 broadcast 192.168.0.255   <- works!
```
The *exact same* bounce sequence that failed during early boot succeeded
once run manually later — confirming the problem was a race against the
driver/PHY settling, not a permanently bad bounce recipe.

**4. Fix: wrap the bounce in a retry loop with increasing settle delay**
(the actual code now baked into `/scripts/board_startup.sh` in the
buildfile, with diagnostic `echo "BS-MARKER-..."` lines added specifically
to make each phase visible over serial while debugging):
```sh
echo "BS-MARKER-1-START"
net_ready=0
attempt=0
while [ $attempt -lt 4 ]; do
    attempt=$((attempt+1))
    echo "BS-MARKER-1b-BOUNCE-ATTEMPT attempt=$attempt"
    sleep $attempt                 # <- increasing settle delay per bug #5
    ifconfig genet0 down
    sleep 1
    ifconfig genet0 up
    sleep 2
    slay dhcpcd 2>/dev/null
    dhcpcd -bqq genet0
    i=0
    while [ $i -lt 10 ]; do
        if ifconfig genet0 | grep "inet " | grep -qv "169.254\."; then
            net_ready=1; break
        fi
        sleep 1; i=$((i+1))
    done
    [ "$net_ready" -eq 1 ] && break
done
echo "BS-MARKER-2-NETBOUNCE-DONE net_ready=$net_ready attempts=$attempt"
```

**5. Verify on real hardware across several cold power cycles** (not just
one — intermittent bugs need repeated trials to trust a fix):
```sh
# over serial, each power cycle:
rpi term
# look for: BS-MARKER-2-NETBOUNCE-DONE net_ready=1 attempts=<1-4>
```
```sh
# meanwhile on the host:
mount | grep qnx-storage
pidin | grep -E 'fs-nfs3|poller'
tail -f /var/log/rpi-apps/qnx-native-{cpp,rust}.log
```
Confirmed working across repeated power cycles — `net_ready=1` sometimes on
attempt 1, sometimes attempt 2-3, never requiring the full 4 before
succeeding in practice. That variability is itself the signature of this
bug class: if you ever see `net_ready=0` after all 4 attempts, that's a
genuinely different problem (cabling, switch port, DHCP server down) — not
this glitch.

## Known remaining issues (non-blocking, follow-up)
- The sysinfo-poller apps report `cpu_pct` values around ~400% - likely a
  units/scaling bug reading QNX's per-CPU stats (4 cores), not a hardware
  problem. Cosmetic, to be fixed in the app itself later.

## Troubleshooting / common pitfalls

| Symptom | Likely cause | What to check |
|---|---|---|
| Board boots but console shows nothing for the first ~60-90s | Normal — RPi EEPROM/bootcode/TFTP stage is silent on serial | Wait it out; see `12-setup-and-bringup-guide.md` "General debugging notes" |
| Rebuilt image, behavior never changes | Staging-vs-live TFTP mixup (bug #9) | `md5sum` the staging copy (`/srv/rpi4/qnx/native/tftp/ifs-rpi4-dev.bin`) vs. what's actually live; re-run `./switch-os.sh to qnx/native` |
| `mkifs` fails with missing file errors | Buildfile references a path under `bsp/install` instead of `bsp/prebuilt`, or `-r../prebuilt` wasn't passed | Run from `~/bsp-qsc-prebuilt/images` exactly as in the rebuild loop above |
| `genet0` never gets a real IP even after all 4 bounce attempts | Not the known glitch — a real link/switch/cabling problem | Check the physical link light, try a different switch port, confirm DHCP server/host networking is otherwise healthy |
| `mount -t nfs` hangs the whole console | Hit bug #7 on an image that's missing the ping pre-check/`soft` mount fix | Confirm you're running the current `rpi4-dev.build`, not an older rebuilt image; physically power-cycle to recover |
| `pidin \| grep fs-nfs3` shows nothing after boot | Bug #8 — `fs-nfs3` died silently | Should self-heal via the retry loop; if it doesn't, manually run `/usr/sbin/fs-nfs3 &` at the shell |
| No bytes at all on `rpi term` | Another process already holds `/dev/ttyUSB0` | `serial.sh who` before capturing; kill stale readers |
| `qnxsdp-env.sh` sourcing fails silently on the build machine | Login shell is `fish`, which can't `source` a bash script | Always wrap in `bash -c '...'` as shown in the rebuild loop |

## Verified boot sequence (for reference)
`U-Boot 2026.10-dirty` → `bootos` reads `/chosen/ostype=qnx` (from the
`ostype-qnx` overlay) → `qnxboot` copies the firmware-preloaded IFS from
`kernel_comp_addr_r` to `0x80000` → `go 0x80000 ${fdt_addr}` → QNX 8.0.0
boots → custom `board_startup.sh` reliably brings up `genet0`/DHCP (retrying
the bounce as needed, see bug #5 above), mounts the dedicated NFS storage at
`/mnt/qnx-storage`, and launches both `sysinfo-poller-qnx-cpp` and
`sysinfo-poller-qnx-rust` - all fully automatic, no manual intervention
needed across repeated power cycles. Both pollers successfully connect to
`192.168.0.5:8765` and stream JSON system-info every 5s, captured at
`/var/log/rpi-apps/qnx-native-{cpp,rust}.log` on this host.

- Authoritative image: `~/bsp-qsc-prebuilt/images/ifs-rpi4-dev.bin` (build
  machine), built from the official QSC-delivered BSP
  (`com.qnx.qnx800.bsp.hw.raspberrypi_bcm2711_rpi4`), with custom apps at
  `/usr/bin/sysinfo-poller-qnx-{cpp,rust}` and autostart wired via
  `/scripts/board_startup.sh` (hooked from the BSP's own `customize_startup.sh`).
- Full prerequisite/background doc: `/srv/rpi4/qnx/native/README.md` (kept in
  place).
- Boot command added: `qnxboot` in `u-boot/board/raspberrypi/rpi/rpi.env` —
  see `02-boot-mechanism.md`.
