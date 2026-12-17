# Boot mechanism

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


## What/Why (read this first)

A Raspberry Pi 4 has no BIOS in the PC sense — the real bootloader lives in
an on-board SPI EEPROM, and *that* bootloader's job is normally just "read
`config.txt`/`kernel8.img` off an SD card and jump to it". This project
instead makes the Pi fetch **everything** — firmware config, a bootloader
(U-Boot), and finally the chosen OS — over the network, from this host's
TFTP server, with **no SD card required at all** for most profiles. That's
what makes the five-profile "switch OSes in one command" workflow in
`03-profiles.md` possible: there's no physical media to reflash, just files
on this host that change which bytes the Pi's firmware fetches next.

The chain has four conceptually distinct boot stages, each handing off to
the next:

```
┌──────────┐   ┌───────────────┐   ┌──────────┐   ┌─────────────────┐
│ SPI      │──▶│ RPi4 firmware │──▶│  U-Boot  │──▶│ OS (Linux kernel │
│ EEPROM   │   │ (start4.elf)  │   │          │   │  / QNX IFS / Xen)│
└──────────┘   └───────────────┘   └──────────┘   └─────────────────┘
  "where do        "read config.txt,   "run bootos,   "actually run
   I look for        fetch files over   pick the        the chosen
   a bootloader?"    TFTP into RAM"     right path"     operating system"
```

This doc is the oldest in the tree and used to describe an earlier,
simplified version of stage 3's selector logic (a `bootargs` sentinel). It
has been corrected below to match the *actual*, currently-running
mechanism (an FDT overlay + `/chosen/ostype`, read straight from
`u-boot/board/raspberrypi/rpi/rpi.env` and
`rpi4-setup/scripts/common/overlays/`) — if in doubt, those files and
`12-setup-and-bringup-guide.md` are the ground truth, not prose summaries.

---

## Stage 1 — SPI EEPROM: where to look for a bootloader

The RPi4's EEPROM bootloader config (`bootconf.txt`, applied via
`rpi eeprom <conf>` / `eeprom-apply.sh`) sets, among other things:

- `TFTP_IP=192.168.0.5` — this host's address. Burned into the EEPROM so
  the very first network fetch, before any OS or even U-Boot exists in
  memory, already knows where to look. This is **not** read from DHCP.
- `BOOT_ORDER` — the fallback search order (network, SD card, USB, ...).
  Every profile here relies on network boot being tried; the QNX
  Hypervisor profile additionally relies on SD card being tried *before*
  network (`BOOT_ORDER=0xf21` lets a card plugged in short-circuit
  straight past the network stage — see `12-setup-and-bringup-guide.md`'s
  QNX Hypervisor section).

## Stage 2 — RPi4 firmware: the *reliable* TFTP fetcher

This is the single most important fact in this whole chain, and the reason
every OS profile is built around it:

> **RPi4 firmware's own TFTP client works reliably on this board. U-Boot's
> own TFTP client does not** — it was measured dropping roughly 1-in-12
> blocks at the default 1468-byte block size (1-in-669 at a reduced
> 512-byte size), each dropped block costing about a 5s stall before
> retransmit. A multi-megabyte kernel or QNX image over U-Boot's native
> TFTP is therefore slow and occasionally hangs outright.

The firmware itself, by contrast, fetches reliably — but it only knows how
to do one thing with what it fetches: load `config.txt`, then follow a
`kernel=<file>` directive to load *that* file to a fixed address and jump
to it (expecting a raw ARM64 kernel). Every profile here exploits a second,
less obvious `config.txt` directive to get a second, larger file loaded
into RAM **before** that jump, by having the firmware believe it's loading
an initrd it will never actually use as one:

```ini
# config.txt (every profile, firmware stage)
enable_uart=1
kernel=u-boot.bin
initramfs kernel8.img 0x2000000
```

- `kernel=u-boot.bin` — the firmware jumps into U-Boot, not directly into
  Linux/QNX/Xen. U-Boot is the one piece of software shared, byte-identical,
  across every profile's `tftp/` folder.
- `initramfs kernel8.img 0x2000000` — the firmware reliably fetches
  `kernel8.img` over **its own** TFTP client and parks it at RAM address
  `0x2000000` (`kernel_comp_addr_r` in U-Boot's env — see below), tagging
  it as an initrd in the FDT it hands to U-Boot. U-Boot never asked for
  this; it's just already sitting in RAM when U-Boot starts. For
  non-Linux profiles, `kernel8.img` is renamed in spirit only — it's
  actually a QNX IFS image or a combined Xen+kernel blob; the firmware
  doesn't care, it just copies bytes to an address.

This is why `rpi4-setup/docs` calls it "the firmware-preload trick": **the
big, size-sensitive payload travels over the fetcher that actually works**,
and U-Boot is reduced to a small, static binary that just decides what to
do with bytes already in RAM — no large network transfer on its own path,
ever, in the common case.

## Stage 3 — U-Boot: `bootos`, the profile-aware dispatcher

U-Boot boots with `CONFIG_BOOTCOMMAND="run bootos; bootflow scan -lb"`
(set in `rpi4-setup/u-boot/netboot.config`). `bootos` is a small, custom
env var (not stock U-Boot) added specifically for this project, defined in
`u-boot/board/raspberrypi/rpi/rpi.env`:

```sh
bootos=setenv ostype linux; fdt addr ${fdt_addr}; fdt get value ostype /chosen ostype; \
  if test "${ostype}" = qnx; then run qnxboot; \
  elif test "${ostype}" = xen; then run xenboot; \
  else run netboot; fi
```

It reads a single string, `/chosen/ostype`, out of the **firmware-supplied**
device tree (`fdt_addr_r`, populated by the firmware from the active
profile's `bcm2711-rpi-4-b.dtb` + whichever overlay is enabled in that
profile's `config.txt`) and dispatches to one of three boot commands. The
sentinel itself comes from one of three tiny DT overlays,
`rpi4-setup/scripts/common/overlays/ostype-{linux,qnx,xen}.dts`:

```c
/* ostype-qnx.dts — fragment@0 sets /chosen/ostype = "qnx" */
fragment@0 {
    target-path = "/chosen";
    __overlay__ {
        ostype = "qnx";
    };
};
```

Each profile's `config.txt` enables exactly one of these three overlays
(wired up by `build-overlay.sh --enable` when a profile is staged). **This
is the entire mechanism that makes `switch-os.sh to <profile>` alone
sufficient to pick the right boot path** — no serial intervention, no
U-Boot prompt interaction, no `CONFIG_BOOTCOMMAND` rebuild, per boot. If a
profile predates this overlay mechanism (or the overlay fails to apply),
`ostype` defaults to `"linux"` and `bootos` falls through to `netboot`.

### The three boot paths `bootos` can choose

| Path | Used by | What it does |
|---|---|---|
| `netboot` | `linux/prebuilt`, `linux/custom` | Strip the fake-initrd FDT props, `unzip`-or-raw `booti` the preloaded blob as a Linux kernel |
| `qnxboot` | `qnx/native` | `cp.b` the preloaded IFS image from `0x2000000` down to `0x80000`, then `go 0x80000 ${fdt_addr}` |
| `xenboot` | `xen/dom0` | Split a combined blob into a Xen binary + dom0 kernel, unzip the kernel into scratch RAM, `booti` the Xen binary (which itself boots the kernel as its dom0) |

```sh
# netboot (u-boot/board/raspberrypi/rpi/rpi.env) — Linux profiles
netboot=fdt addr ${fdt_addr}; fdt rm /chosen linux,initrd-start; fdt rm /chosen linux,initrd-end; \
  if unzip ${kernel_comp_addr_r} ${kernel_addr_r}; then booti ${kernel_addr_r} - ${fdt_addr}; \
  else booti ${kernel_comp_addr_r} - ${fdt_addr}; fi
# manual, slow fallback — U-Boot's own (lossy) TFTP, small blocks to reduce drop impact
netboot_tftp=setenv tftpblocksize 512; tftpboot ${kernel_comp_addr_r} kernel8.img; ...
```

```sh
# qnxboot — QNX native. mkifs links the image assuming it lives at 0x80000, so it must be
# physically copied there first; a forward cp.b with dest < src is safe here even though the
# source/dest ranges overlap, because each byte is read before it's ever overwritten.
qnxboot=fdt addr ${fdt_addr}; cp.b ${kernel_comp_addr_r} 0x80000 0x3000000; go 0x80000 ${fdt_addr}
```

```sh
# xenboot — Xen dom0. The combined blob (xen binary + dom0 kernel8.img at a fixed 16MB offset,
# built by scripts/xen/build-dom0-blob.sh) is split in RAM, the dom0 kernel is unzipped into
# scratch, and the Xen binary itself is booti'd — Xen then boots dom0 using DT ABI properties
# (xen,xen-bootargs / xen,dom0-bootargs / /chosen/module@1) that were baked into this profile's
# .dtb at BUILD TIME (scripts/xen/build-dom0-dtb.sh), not set here at runtime. A real,
# hardware-reproduced U-Boot bug (the *second* runtime "fdt set" call in a boot session reliably
# hangs/reboots the board, independent of what it sets) made build-time baking a requirement, not
# a style choice.
xenboot=fdt addr ${fdt_addr}; setexpr dom0_src ${kernel_comp_addr_r} + 0x1000000; \
  cp.b ${dom0_src} 0x08000000 0x01000000; unzip 0x08000000 ${ramdisk_addr_r}; \
  if unzip ${kernel_comp_addr_r} ${kernel_addr_r}; then booti ${kernel_addr_r} - ${fdt_addr}; \
  else booti ${kernel_comp_addr_r} - ${fdt_addr}; fi
```

`u-boot.bin` is a **single shared binary** across every profile's `tftp/`
folder — it only needs rebuilding/reflashing (`rpi-ctl.sh build uboot`,
host-only) when the selector logic itself changes (a new `bootos` path, a
new env var, a `netboot.config` change), never on an ordinary profile
switch.

### Memory map U-Boot boots against (from `rpi.env`)

| Symbol | Address | Role |
|---|---|---|
| `kernel_comp_addr_r` | `0x02000000` | Where the firmware parks the preloaded blob (kernel/IFS/Xen+kernel) |
| `kernel_comp_size` | `0x03400000` (52MB) | Reserved window for that preload |
| `kernel_addr_r` | `0x00080000` | Final decompressed/relocated load address for `booti`/`go` |
| `fdt_addr_r` | `0x05600000` | Firmware-supplied device tree (carries `/chosen/ostype`) |
| `ramdisk_addr_r` | `0x05700000` | Reused as scratch space by `xenboot` for the unzipped dom0 kernel |

## Stage 4 — the OS itself

Once handed off, each OS's own startup takes over — see the per-profile
docs (`04-qnx-native.md`, `05-xen-dom0.md`, `06-qnx-hypervisor.md`,
`09-xen-domu-guest1.md`) and `rpi_docs/*` for the Linux side. This doc
stops at the handoff instruction (`booti`/`go`) in each case above.

---

## Annotated boot trace (illustrative — assembled from the mechanisms
above, not a captured transcript)

```text
[EEPROM]      reads bootconf.txt: TFTP_IP=192.168.0.5, try network first
[firmware]    ~45-90s of silence on serial here — this is normal, not a hang
[firmware]    TFTP GET config.txt                  from 192.168.0.5
[firmware]    TFTP GET u-boot.bin                   -> jump target
[firmware]    TFTP GET kernel8.img (really: IFS/Xen blob for non-Linux profiles)
[firmware]      -> parked at 0x2000000, tagged as a fake initrd in the FDT
[firmware]    TFTP GET bcm2711-rpi-4-b.dtb (+ enabled ostype-* overlay)
[firmware]    jump to u-boot.bin
[U-Boot]      "Hit any key to stop autoboot" — 3s window (CONFIG_BOOTDELAY=3)
[U-Boot]      (no key pressed) run bootos
[U-Boot]      fdt get value ostype /chosen ostype  -> e.g. "qnx"
[U-Boot]      ostype == qnx -> run qnxboot
[U-Boot]      cp.b 0x2000000 -> 0x80000 (0x3000000 bytes)
[U-Boot]      go 0x80000 ${fdt_addr}
[QNX]         Neutrino microkernel starts, board_startup.sh runs (see 04-qnx-native.md)
```

---

## Troubleshooting / common pitfalls

- **Nothing on serial for over a minute** — expected. Don't start
  debugging until well past the documented 45-90s silent window; confirm
  your serial reader isn't itself the problem first (`serial.sh who`).
- **Board boots the *previous* OS after a rebuild** — this is a stale
  **staging vs. live TFTP** problem, not a boot-mechanism bug. See
  `03-profiles.md`; re-run `switch-os.sh to <profile>`.
- **Falls through to `netboot` (plain Linux) unexpectedly** — the active
  profile's `config.txt` either doesn't enable an `ostype-*` overlay, or
  the overlay failed to apply; `bootos`'s `setenv ostype linux` default
  silently masks this. Check the profile's staged `config.txt` for an
  `dtoverlay=ostype-<os>` line and confirm the matching `.dtbo` exists next
  to it.
- **A profile hangs instead of booting** — if it's QNX or Xen, remember
  `qnxboot`/`xenboot` are `go`/`booti` jumps with **no return path and no
  further U-Boot safety net**; a bad FDT pointer or corrupt preloaded blob
  manifests as a silent hang, not an error message. Verify the preloaded
  blob's size/md5sum in the profile's staging dir matches what was last
  built before assuming the boot mechanism itself regressed.
- **Trying to speed up `netboot_tftp`** — don't rely on it for anything
  but emergency manual recovery; it exists specifically because U-Boot's
  TFTP is lossy on this board (see Stage 2), so it is inherently the slow
  path, not a bug to fix.
