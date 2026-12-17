# 15 Unconventional uses of the Pi's built-in hardware

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


Pushing the on-board radios, USB, Ethernet, HDMI, audio and storage controllers into modes they were not meant for. This is the "creative misuse" guide: Wi-Fi monitor/injection, Bluetooth raw HCI, USB device emulation and sniffing, GPIO-as-transmitter, and more. ✅ = tested on your Pi right now; 🔌 = needs extra hardware; 🧪 = reported by the community, not run here; ⚠️ = legal/ethical limits apply.

**What you need:** almost everything in §1-7 uses hardware already on the board (Wi-Fi/BT chip, USB controllers, Ethernet PHY, HDMI, audio jack, SD/eMMC controller) — no extra parts required, only software/firmware changes. 🔌 items call out the exception (e.g. an Ubertooth One for classic-Bluetooth sniffing, a second USB Wi-Fi adapter, a powered USB hub for `uhubctl`). **⚠️ Safety reminder also applies here:** anything that drives a GPIO as an RF transmitter (§6) or talks JTAG-adjacent signals is still 3.3 V logic on this board — see the per-section ⚠️ notes below for the legal and electrical limits of each technique.

## ⚠️ Read this first
- **Only test on your own devices/network**, or with written authorisation. Packet injection, deauth, HID "BadUSB" keystroke injection, rogue APs and Bluetooth spoofing are illegal against systems you don't own or lack permission to test, in essentially every jurisdiction.
- **RF transmission is regulated.** GPIO-clock transmission (FM/SSB/anything via `rpitx`/`PiFmRds`) radiates broadly and can interfere with licensed services; it is illegal to transmit outside ISM bands without a licence (e.g. an amateur radio licence) or a shielded dummy load / Faraday enclosure for bench-only testing.
- GPS spoofing, cellular IMSI-catching and similar are criminal offences in most countries; this guide only names the fields of study, not how to attack real infrastructure.
- Wi-Fi/Bluetooth monitor mode and injection require firmware patches (Nexmon) that are **not from Raspberry Pi/Broadcom**; apply them only to a Pi you are prepared to re-flash if something goes wrong, and expect to lose normal Wi-Fi networking while the patched firmware is loaded.

## 1. On-board Wi-Fi (CYW43455) in non-standard modes
Verified on your Pi ✅ (`iw list`): `phy0` natively supports **IBSS, managed, AP, P2P-client, P2P-GO, P2P-device** — no **monitor** mode in the stock `brcmfmac` driver/firmware (`iw dev wlan0 interface add mon0 type monitor` ✅ fails here with `Operation not permitted`, confirmed). Country/regulatory domain reads `00: DFS-UNSET` ✅ (unset — set yours before using 5 GHz: `sudo iw reg set IN`).

| Mode | Status | How |
|---|---|---|
| **AP / hotspot** | ✅ supported natively | `nmcli device wifi hotspot ifname wlan0 ssid Lab password ...` or `hostapd` |
| **IBSS (ad-hoc)** | ✅ supported natively | `iw dev wlan0 set type ibss; iw dev wlan0 ibss join mymesh 2412` |
| **802.11s mesh** | 🧪 kernel has `MAC80211_MESH=y` ✅, driver support on brcmfmac is inconsistent; test it | `iw dev wlan0 set type mesh; iw dev wlan0 mesh join labmesh` |
| **B.A.T.M.A.N. mesh networking (layer 2)** | ✅ kernel ready (`BATMAN_ADV=m`), `batctl` packaged ✅ | run over Ethernet/IBSS: `sudo modprobe batman-adv; batctl if add wlan0; ip link set up bat0` — classic multi-Pi mesh project ([11](11-esp-pico-and-pi-to-pi.md)) |
| **Monitor mode / packet injection** | 🧪 needs a firmware+driver patch | **Nexmon** (`seemoo-lab/nexmon`, and the actively maintained Pi4/kernel 6.12 port `flintdevices/nexmon-install` on GitHub) replaces `brcmfmac43455-sdio.bin` with a patched firmware blob and loads a patched `brcmfmac.ko`; then `nexutil -Iwlan0 -m1` switches the chip into monitor/injection mode alongside the normal cfg80211 "monitor" interface type. Workflow: build the matching kernel headers for *your* `6.18.66-rpi-custom+` kernel, port the Nexmon driver patch to it (nexmon patches are kernel-version specific — expect to do the same porting work the community did for 6.12), build the firmware with the nexmon SDK (`make` in `patches/bcm43455c0/7_45_189`), install with `update-alternatives`/overwrite `/lib/firmware/brcm/brcmfmac43455-sdio.bin` in your NFS root (back up the original first ✅ copy from `/lib/firmware/brcm/` before touching it). |
| **CSI (channel state information) "Wi-Fi sensing"** | 🧪 actively researched, unreliable upstream on recent kernels | Nexmon CSI patches configure the chip to tag frames with CSI and emit UDP/5500; the community reports this breaks on kernel ≥ 6.6/6.12 and needs an unfinished workaround (per the nexmon-install project notes). Treat as a research rabbit hole, not a weekend project: used for through-wall motion/gesture sensing in academic work. |
| **Rogue AP / captive portal (lab only, ⚠️)** | 🧪 | `hostapd` + `dnsmasq` + `nginx` captive portal, for your own security-awareness testing |
| **Deauthentication / jamming (⚠️ illegal off your own AP)** | 🧪 requires injection (Nexmon) | understand it defensively; don't run it against networks you don't own |
| **WPA2 handshake capture / analysis (⚠️ your own network)** | ✅ tools packaged | `hcxdumptool`, `aircrack-ng`, `wireshark` ✅ all available via apt; capturing needs monitor mode (Nexmon) or a secondary USB Wi-Fi adapter |
| **Easier alternative: USB Wi-Fi with native monitor/injection** | ✅ no firmware hacking | an `rtl8812au`/`rtl8188eu`/MediaTek `mt76`-based USB dongle supports monitor mode out of the box on Linux; disable the on-board chip (`dtoverlay=disable-wifi`) and use the USB one for all injection/sniffing work — the pragmatic path if Nexmon porting isn't worth the time |
| **Kismet / wireless IDS** | 🧪 not packaged for Debian (`apt-cache policy kismet` ✅ empty) — build from source or run on the laptop | multi-channel Wi-Fi + Bluetooth + SDR situational awareness |

## 2. On-board Bluetooth/BLE (CYW43455) at the raw level
The chip talks **HCI over the internal PL011 UART** (`hci0`, Bus: UART ✅ confirmed with `hciconfig -a`) at 115200 baud during firmware load, then 3 Mbit/s for traffic — same chip family as many phones, so community Broadcom-internals tools apply.

```bash
sudo btmon                                   # ✅ live HCI packet trace (commands/events/ACL) — the modern replacement for hcidump
sudo hcidump -X                              # older alternative, also installable
sudo hciconfig hci0 up ; hcitool lescan      # classic raw BLE scan
sudo bluetoothctl                            # scan on, pair, trust, connect, menu advertise
```
- **InternalBlue** (`seemoo-lab/internalblue`, 🧪): a Python framework that patches Broadcom/Cypress Bluetooth firmware **live in RAM** over H4/HCI vendor commands — read/write firmware RAM, trace the LMP/baseband state machine, inject raw baseband packets, dump/modify the Bluetooth MAC. It targets exactly this chip family (BCM4345/CYW43455 is explicitly one of the supported chips in their chip list). This is the Bluetooth analogue of Nexmon: **firmware-level access without extra hardware**.
- **Raw advertising / custom BLE beacons**: `sudo btmgmt` lets you set arbitrary advertising data (`btmgmt add-adv`), useful for iBeacon/Eddystone emulation or probing how other devices react to malformed advertisements (own devices only, ⚠️).
- **GATT server on the Pi**: `bluezero`/`bless` (python) to expose custom services; pair with a phone app for IoT control.
- **Classic BR/EDR sniffing**: needs a protocol analyser that follows frequency hops — a stock CYW43455 cannot do this (that needs an **Ubertooth One**, packaged ✅ `ubertooth` in apt, 🔌 separate hardware).
- **Two radios at once**: plug in a **second** USB Bluetooth adapter (`hci1`) to have one "normal" link and one doing raw experiments simultaneously; select with `bluetoothctl select <MAC>` or `adapter='hci1'` in `bleak`.
- **RFCOMM serial over Bluetooth**: `sudo rfcomm connect /dev/rfcomm0 <mac> 1` — a classic virtual serial link to old BT serial modules (HC-05-style) and some embedded gear.
- **Disable on-board BT and go external**: `dtoverlay=disable-bt`, wire an HM-10/nRF52 module to a spare UART for lower-level control or when you need a BLE *peripheral* role the stock stack doesn't expose well.

## 3. USB: emulate, sniff, glitch, fuzz
Verified on your Pi ✅: `usbmon` loads (`modprobe usbmon` → `/sys/kernel/debug/usb/usbmon/{0,1,2}{s,t,u}`), and `usb_f_hid.ko.xz` (HID gadget function) is present in your kernel modules.

### Capture any USB traffic (host side) ✅
```bash
sudo modprobe usbmon
sudo apt install wireshark-common            # usbmon capture, view with Wireshark on the laptop (scp the file) or tshark here
sudo tshark -i usbmon1 -w usb.pcapng          # bus 1; find the right bus with 'lsusb' numbering
```
Use this to reverse-engineer **any** USB peripheral's protocol (a keyboard, a flaky driverless gadget, a vendor's proprietary dongle) — the direct USB analogue of the logic-analyser work in [05](05-logic-analyser-and-protocols.md).

### Emulate a USB device (gadget mode, building on [08 §4](08-networking-usb-gadget-ptp.md)) ⚠️
The Pi's USB-C port in `dtoverlay=dwc2,dr_mode=peripheral` mode plus `libcomposite` can present **any combination** of HID keyboard/mouse, mass storage, Ethernet, serial, MIDI, or a raw/custom HID device to a host PC:
```bash
# add a HID keyboard function to the gadget (alongside ecm/acm from 08 §4)
sudo mkdir functions/hid.usb0
echo 1 | sudo tee functions/hid.usb0/protocol          # 1 = keyboard
echo 1 | sudo tee functions/hid.usb0/subclass
echo 8 | sudo tee functions/hid.usb0/report_length
# standard 8-byte boot keyboard report descriptor, as bytes:
printf '\x05\x01\x09\x06\xa1\x01\x05\x07\x19\xe0\x29\xe7\x15\x00\x25\x01\x75\x01\x95\x08\x81\x02\x95\x01\x75\x08\x81\x03\x95\x05\x75\x01\x05\x08\x19\x01\x29\x05\x91\x02\x95\x01\x75\x03\x91\x03\x95\x06\x75\x08\x15\x00\x25\x65\x05\x07\x19\x00\x29\x65\x81\x00\xc0' | sudo tee functions/hid.usb0/report_desc > /dev/null
sudo ln -s functions/hid.usb0 configs/c.1/
```
```python
# send "hello" as keystrokes to whatever the gadget is plugged into
import struct, time
KEYS = {c: (0, 4+ord(c)-ord('a')) for c in 'abcdefghijklmnopqrstuvwxyz'}
with open('/dev/hidg0', 'wb') as f:
    for c in "hello":
        mod, code = KEYS[c]
        f.write(bytes([mod,0,code,0,0,0,0,0])); f.flush(); time.sleep(0.02)
        f.write(bytes(8)); f.flush(); time.sleep(0.02)                  # key-up report
```
This is the exact technique behind **P4wnP1** (`RoganDawes/P4wnP1`/`P4wnP1_aloa` on GitHub): a configurable Pi-based "USB attack platform" combining HID keyboard injection (DuckyScript-style payloads), a raw-HID covert channel back to an attacker over the same cable, and simultaneous Ethernet/serial/mass-storage gadget functions, with trigger logic based on the host's keyboard LEDs (NumLock/CapsLock blinks as a signalling channel back from the target). **Use this only on hardware you own, for authorised red-team/pentest work or your own automation** (e.g. a Pi that re-types a long config string into a kiosk that has no network access) — injecting keystrokes into someone else's computer without consent is unauthorised access in most legal systems.
Legitimate, non-adversarial uses of the exact same mechanism: scripted firmware-update wizards that need keyboard input, accessibility macro devices, a "paste as keystrokes" tool for air-gapped machines you administer, and automated UI testing rigs.

### Fuzz or MITM another USB device
- **USB-host fuzzing**: `Facedancer` (`greatscottgadgets/facedancer`) turns a small board into a software-defined USB device for fuzzing USB host stacks; a Raspberry Pi can act as a Facedancer **backend host** driving a `Raspdancer` (Pi + MAX3421E breakout) or a GreatFET/Cynthion board 🔌 — the Pi itself (as a device, via `dwc2`) can also be scripted with `libcomposite`+`functionfs` to emit malformed descriptors for fuzzing a host's USB stack (advanced, 🧪).
- **USB MITM / protocol analysis**: Facedancer's USBProxy mode sits between a real device and a real host, relaying and letting you tamper with the traffic live — useful for reversing an unsupported peripheral's protocol. Needs a second USB controller (the Pi's host side plus a gadget side), so typically done with two boards or a GreatFET.
- **Dedicated RP2040 USB sniffer** (🔌, cheap companion project): `Stephen-Arsenault/usb-sniffer-MCP` runs on a $4 Pico, taps D+/D− directly with a PIO state machine, and streams decoded Low/Full-speed USB transactions — pairs well with your Pico tooling from [11](11-esp-pico-and-pi-to-pi.md) and is a nice from-scratch alternative to `usbmon`.

### Power-cycle and fault-inject over USB
`uhubctl` (not packaged for this Debian release — build from source, 🧪) individually power-cycles ports on a *supported* hub (the Pi 4's own root hub generally is **not** individually switchable per port; use a cheap uhubctl-compatible powered hub 🔌) — useful for remotely resetting a stuck USB device, or for fault-injection testing (what happens if a sensor loses power mid-transaction).

## 4. Ethernet (GENET) tricks
- **Raw frame crafting / sniffing** ✅ (`tcpdump -i eth0`, `scapy`, `tshark` — all installed): build and send arbitrary Ethernet frames, test your own switch's VLAN/QoS behaviour, prototype a non-IP layer-2 protocol.
- **Transparent inline tap**: bridge two NICs (on-board `eth0` + a USB3 Ethernet adapter) with `brctl`/`ip link add br0 type bridge`, put the bridge in promiscuous mode, and the Pi becomes an inline "network tap" you can insert anywhere in a cable run for passive monitoring (no IP needed on the bridge) — classic incident-response/lab tool.
- **PHY self-test**: `/usr/sbin/ethtool -t eth0` offline cable test (open/short detection, pair-length estimate) — handy for diagnosing patch cables; `ethtool -t eth0 online` for a live BER-ish test.
- **Wake-on-LAN**: `ethtool -s eth0 wol g` + `wakeonlan <mac>` from another host (check `ethtool eth0 | grep Wake` for what the PHY supports first).
- **ARP/DHCP spoofing, 802.1X bypass research (⚠️ your own lab only)**: `scapy`/`ettercap` for understanding attacks you need to defend against; never on a network you don't control.
- **Covert channel over "normal" traffic**: DNS/ICMP tunnelling (`iodine`, `ptunnel`) as a learning exercise in exfiltration-detection for blue-team practice.
- **PTP/TSN**: no hardware timestamping on this chip ([08](08-networking-usb-gadget-ptp.md)); software PTP only.

## 5. HDMI / display pins reused
- **HDMI-CEC remote control** ✅ `/dev/cec0`/`cec1` present: control/observe a TV or AVR over the HDMI cable itself (`cec-ctl`), or have the Pi **pretend to be a TV remote** to automate a display in a kiosk.
- **EDID spoofing/emulation**: force a specific resolution/timing by writing a custom EDID blob (`dtparam=edid=...`/`tvservice`-successor `kmsprint`); useful when a monitor reports a bad/limited EDID, or to make a headless Pi "see" a fake 1080p monitor for capture pipelines.
- **DPI port as a generic 24-bit parallel bus** 🔌: because GPIO0-27 can become a clocked RGB bus (ALT2, `DPI_D0..D20` etc., per the Raspberry Pi docs), people have driven cheap parallel-interface LCDs *and*, in reverse, used the same alternate function's clocking discipline conceptually for high-rate parallel capture ideas (see the SMI note in [05 §7](05-logic-analyser-and-protocols.md)); a ready-made example of repurposing a GPIO bank as a structured parallel port is `worlickwerx/pi-parport` — a HAT + driver that turns GPIO into an IEEE-1284-style PC parallel port (data/status/control registers), reporting ~250 kHz toggle rates from user space on a Pi 3 (expect somewhat more on the 4B; verify yourself, 🧪).
- **Broadcast-grade camera rig**: community project (Martijn Braam's "PiCam") uses the Pi 4 specifically (over the Pi 5) *because* its DSI output is wired directly to the SoC, streaming an HQ Camera feed to the DSI display with near-zero latency while separately re-encoding to RTSP via `mediamtx` over the network — a good reference architecture if you want simultaneous local low-latency preview and remote streaming from one Pi ([09](09-gpu-video-camera-display-audio.md)).

## 6. Audio jack reused as a data/RF channel
- **Acoustic data link**: `minimodem` ✅ packaged — turns the audio in/out into an AFSK modem (300-1200 baud) you can bridge across an air gap with nothing but speakers+microphone; also the mechanism behind old modem/fax tones and some "sound-wave QR code" products. `minimodem --tx 1200 < file` / `minimodem --rx 1200 > file`.
- **GPIO-clock RF transmission (⚠️ legal limits above)**: the PWM audio pins share hardware with PWM0/1 ([04](04-pwm-clocks-timers-dma.md)); the *actual* "Pi as radio transmitter" trick does not use the audio jack at all — it drives **GPIO4 (GPCLK0)** directly as an RF clock:
  - `markondej/fm_transmitter` and the related `PiFmRds` — vary the GPCLK0 divider via DMA to phase-modulate a carrier in the 87.5-108 MHz FM broadcast band, with a 20-75 cm wire on GPIO4 as the "antenna". The DMA-driven approach keeps timing jitter low enough for intelligible audio.
  - **`rpitx`** (🧪, actively maintained, not packaged — build from source) generalises this to a wide range of modes and frequency ranges from the same GPIO4 clock trick: SSB/CW, FSK, POCSAG paging, SSTV, and arbitrary IQ playback — effectively a low-power, low-quality "transmit SDR" using only a GPIO pin and DMA.
  - ⚠️ **Never do this on any band you are not licensed for, and never without a dummy load/shielded enclosure for bench testing.** Treat this strictly as "how the trick works", not an invitation to transmit on live spectrum.
  - A real side effect the community has documented: this DMA-driven clock toggling injects broadband switching noise that can measurably desensitise the on-board Bluetooth receiver (shared ground/supply) — a neat demonstration of RF/EMI coupling on the same board, and a good excuse to go measure it yourself with the SDR from [06](06-radio-rf.md).
- **TEMPEST / EM side-channel study (research only)**: receiving unintentional RF emissions from *other* electronics (a technique with a long defensive-security history) is an active research field; your RTL-SDR ([06](06-radio-rf.md)) is a real (if crude) TEMPEST receiver. Only study emissions from your own equipment.

## 7. SD/eMMC and storage controller abuse
- **SD card overclocking**: `dtparam=sd_overclock=100` (and higher, card-dependent) pushes the SDHOST/EMMC2 controller beyond spec for extra throughput — validate with `fio`/`badblocks` ([07](07-storage-and-pcie.md)) since this is out-of-spec.
- **Hidden/raw storage**: write directly to unpartitioned space with `dd`/raw block I/O for a covert data store invisible to normal filesystem browsing, or build a tiny steganographic filesystem of your own.
- **Fault-injection / forensics angle**: the Pi's eMMC2/SDHOST controllers plus a bit of custom firmware are the basis of several "SD card glitching" / voltage-fault-injection security research setups that attack *other* embedded devices' storage during boot — a specialised, advanced area; study published hardware security literature before attempting it, and only against your own hardware.
- **PCIe fault/hot-plug testing**: with only the VL805 wired on the 4B, deep PCIe experiments need a CM4 carrier board; on the 4B you can still exercise `setpci`/AER logging and simulate an unexpected USB3-controller removal to see how your software copes with a vanished block device.

## 8. Putting it together: a few project ideas
1. **Dual-radio wireless IDS**: on-board Wi-Fi in AP/managed mode for normal use, a cheap USB Wi-Fi dongle in native monitor mode for `kismet`/`hcxdumptool` capture of your own network's handshakes and beacon frames.
2. **USB forensics bench**: `usbmon` + `tshark`/Wireshark to catalogue exactly what a mystery USB peripheral does before trusting it on a "real" machine.
3. **Air-gap bridge**: `minimodem` acoustic link **and** a HID-gadget keystroke-paste tool, compared side by side, for safely moving small amounts of data into an isolated machine.
4. **Mesh of Pis**: B.A.T.M.A.N.-adv over Ethernet/Wi-Fi across several boards from [11](11-esp-pico-and-pi-to-pi.md), self-healing without any central AP.
5. **RF emissions lab**: measure your own board's GPCLK/PWM/HDMI harmonics with the RTL-SDR from [06](06-radio-rf.md) — a safe, legal, hands-on intro to EMI/TEMPEST thinking.
6. **InternalBlue exploration**: dump and compare your CYW43455's live firmware state at idle vs mid-connection, purely to understand how Broadcom's Bluetooth stack is built — no target device, just your own chip.

## 9. Modifications needed to stock images/files
This is the actual point of the research: most of this guide is **not** "install an app" — it needs real changes to the kernel build, the NFS rootfs, firmware blobs, device tree, or config.txt. Below is every modification this guide depends on, what's already done on your Pi, and what you'd still have to do yourself.

### 9.1 Kernel devel tree for out-of-tree modules — ✅ now built automatically
**Gap found and fixed this session**: `/lib/modules/$(uname -r)/build` on the Pi was missing (our `build-kernel.sh` explicitly removed the stale symlink after `modules_install`, and never replaced it with anything real). Without it, `make -C /lib/modules/$(uname -r)/build M=$PWD modules` — the standard way Nexmon, DKMS drivers, and any hand-written `.ko` get built — fails outright, and the Pi's installed `linux-headers-*` packages are for the **stock** `6.18.65+rpt` kernel, not our `6.18.66-rpi-custom+`, so they don't even version-match.

`rpi4-setup/build-kernel.sh` now additionally (verified ✅ end-to-end: built a trivial test `.ko` against the exported tree and it linked cleanly):
```bash
# runs automatically at the end of every build-kernel.sh invocation (set SKIP_HEADERS=1 to skip)
make modules_prepare
# copies Makefile, Kconfig, .config, Module.symvers, include/, scripts/, arch/arm64/include/ into
# $OUT/rootfs/usr/src/linux-headers-$REL, then symlinks /lib/modules/$REL/build -> it
```
`pull-build.sh`/your deploy step already syncs `$OUT/rootfs` to the Pi's NFS root, so this devel tree lands there automatically on the next kernel build/deploy. To (re)build any out-of-tree module for this exact kernel, from the Pi (or anywhere that mounts the NFS root):
```bash
make -C /lib/modules/$(uname -r)/build M=$PWD ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- modules
```
This single fix unblocks Nexmon, InternalBlue's optional kernel helper, Facedancer's `moddevice` kernel side (if ever needed), `uhubctl` is pure userspace so unaffected, and any future custom driver work from [09-writing-drivers.md](../09-writing-drivers.md).

### 9.2 Firmware blob replacement (Nexmon) — researched ✅, not applied (stopped before the risky part)
**Actual file paths on this setup** (differ from generic nexmon docs, which assume `brcmfmac` with Broadcom naming — ours uses the Cypress-branded path because `CONFIG_CYPRESS_FIRMWARE=m`): the file `/lib/firmware/brcm/brcmfmac43455-sdio.bin` is a symlink to `../cypress/cyfmac43455-sdio.bin`, which is itself a symlink via `/etc/alternatives/cyfmac43455-sdio.bin` to one of `cyfmac43455-sdio-{minimal,standard}.bin`. **Stock firmware is already backed up** ✅ on the server at `/srv/rpi4/linux/custom/rootfs/lib/firmware/cypress/`: `cyfmac43455-sdio-{minimal,standard}.bin.stock-backup` and `cyfmac43455-sdio.clm_blob.stock-backup`. Our running firmware version (read with `strings`) is **`7.45.286 (be70ab3 CY)`**, dated 2024-10-28.

**⚠️ Security finding — do not trust random "kernel-version-matching" nexmon forks.** While researching a port for our exact kernel (`6.18.66-rpi-custom+`), a GitHub repo (`flintdevices/nexmon-install`) turned up claiming ready-made support for exactly our kernel range (6.12–6.18) and shipping a **prebuilt `brcmfmac.ko.xz` kernel module and a `.deb` package** meant to be `sudo dpkg -i`'d. The repo has a single commit and no real history. **Loading an untrusted prebuilt kernel module as root is equivalent to handing it full system compromise** — we did not install it, and you should not either, no matter how conveniently it seems to match your exact setup. Treat any repo offering precompiled `.ko`/`.deb` kernel artifacts for a niche, very-specific kernel version with suspicion; only build kernel modules from source you've read, using your own toolchain.

**What a real attempt would actually involve** (not attempted — stopped here, see below for how to resume safely):
1. Official **`seemoo-lab/nexmon`** (the only source actually worth trusting) has driver forks only up to `patches/driver/brcmfmac_6.6.y-nexmon` — a **full standalone copy** of `brcmfmac` forked at the kernel-6.6 cfg80211/mac80211 API, not a small patch. Building it against our `6.18.66` kernel means porting across roughly a dozen kernel-API revisions (expect real compile errors in `cfg80211.c`, `fwil.c`, etc. — the honest way to size this is to try compiling it against the devel tree from §9.1 and work through the errors one at a time).
2. Nexmon's own firmware builds target chip firmware `7.45.189` (and a few other point releases up to `7.45.265`); our stock firmware is **`7.45.286`**, newer than anything nexmon has published patches against. The nexmon build process recompiles firmware from its own base image + patches, so this mismatch would need the nexmon firmware (not our 286 blob) flashed, i.e. you'd be downgrading the radio firmware, not patching our current one — an extra source of risk/incompatibility to validate.
3. Only after both of the above compile/link cleanly would you get to the actual monitor-mode verification (`nexutil -Iwlan0 -m1`, `iw dev wlan0 set type monitor`, `tcpdump -i wlan0`).

**To resume this safely later**, start exactly here:
```bash
# on the build machine — already done, safe to rerun
git clone https://github.com/seemoo-lab/nexmon.git ~/works/embedded/nexmon
cd ~/works/embedded/nexmon/patches/driver/brcmfmac_6.6.y-nexmon
# try a first build against our real devel tree (see §9.1) and read the actual errors —
# that tells you exactly how big the 6.6 -> 6.18 port is, instead of guessing
make -C /lib/modules/6.18.66-rpi-custom+/build M=$PWD ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- modules
```
Roll back is simple regardless of how far you get: restore the `*.stock-backup` files over the live ones and `sudo modprobe -r brcmfmac && sudo modprobe brcmfmac`.

**Pragmatic alternative** (no firmware risk, no porting effort, works today): buy a USB Wi-Fi adapter with an `rtl8812au`/`rtl8188eu`/`mt76`-family chipset — these support monitor mode and injection **natively** in mainline Linux. `dtoverlay=disable-wifi` frees the on-board radio's name/driver conflicts if you want the USB one as the primary `wlan0`.

### 9.2a Full step-by-step walkthrough (do this carefully, in order)
This is the actual, verified (inspected the real `nexmon` Makefiles this session, not guessed) procedure, from safest to riskiest. **Stop and reassess after every numbered step** — each one is independently useful/revertible.

**Key finding that changes the risk profile for the better**: nexmon's own `patches/bcm43455c0/<ver>/nexmon/Makefile` builds the firmware patch and the custom driver as **two separate, independently-optional targets**. Its `install-firmware` rule explicitly falls back to installing **only the patched firmware and leaving your existing in-tree `brcmfmac.ko` loaded** if the matching `patches/driver/brcmfmac_<KERNEL_VERSION>.y-nexmon` folder doesn't exist for your running kernel (it just prints `Warning: Driver for kernel 6.18 not found` and continues). nexmon's own support table marks **firmware versions 7.45.154/189/206 as working monitor mode + radiotap on Raspberry Pi 3B+/4 with no custom driver at all** — just the patched firmware talking to the stock mainline `brcmfmac`. That means you can realistically try real monitor mode here **without ever loading an out-of-tree kernel module**, by simply not aliasing a driver folder for kernel "6.18". Only attempt the full driver port (§9.2, "what a real attempt would involve") as a stretch goal afterward, and only if the firmware-only path doesn't give you what you need.

0. **Safety checklist before starting**
   - Have a wired Ethernet session open (`ssh rpi4`) as your recovery path — if Wi-Fi firmware fails to load, you still have shell access. Our Pi boots over Ethernet/NFS anyway, so this is already satisfied ✅, but don't rely only on Wi-Fi for anything important while testing.
   - Confirm the stock firmware backups exist (done this session ✅): `ls /srv/rpi4/linux/custom/rootfs/lib/firmware/cypress/*.stock-backup`
   - Know the one-line rollback: restore the `*.stock-backup` files over the live `.bin` files on the server, then `ssh rpi4 'sudo modprobe -r brcmfmac && sudo modprobe brcmfmac'` (or just reboot the Pi — NFS-root means the fix takes effect for the Pi's next firmware load immediately either way).

1. **Install build dependencies — on the Pi itself** (confirmed required package list from the real nexmon README, cross-checked against this Debian release's `apt-cache policy` — all present ✅, none pre-installed):
   ```bash
   ssh rpi4
   sudo apt-get update
   sudo apt-get install -y git gawk qpdf bison flex autoconf libtool texinfo libgmp-dev
   # 32-bit ARM compat libs: nexmon ships prebuilt armv7l binaries for its patch-compiler plugin;
   # our kernel already has CONFIG_COMPAT=y ✅ and the Pi already has armhf registered as a foreign
   # arch ✅ (dpkg --print-foreign-architectures already shows armhf) — just install the libs:
   sudo dpkg --add-architecture armhf   # harmless if already added
   sudo apt-get update
   sudo apt-get install -y libc6:armhf libisl23:armhf libmpfr6:armhf libmpc3:armhf libstdc++6:armhf
   sudo ln -sf /usr/lib/arm-linux-gnueabihf/libisl.so.23.0.0  /usr/lib/arm-linux-gnueabihf/libisl.so.10
   sudo ln -sf /usr/lib/arm-linux-gnueabihf/libmpfr.so.6.1.0 /usr/lib/arm-linux-gnueabihf/libmpfr.so.4
   ```

2. **Clone nexmon and build its buildtools/extract reference firmwares — on the Pi**:
   ```bash
   cd ~ && git clone https://github.com/seemoo-lab/nexmon.git && cd nexmon
   source setup_env.sh
   make                       # builds buildtools (ARM patch-compiler plugin) + extracts ucode/flashpatches
   ```
   This step only touches `~/nexmon` on the Pi — nothing system-wide yet, fully revertible by `rm -rf ~/nexmon`.

3. **Build the firmware patch for the best-supported version (7_45_206 — has Monitor + RadioTap + Injection, the fullest support row for this chip)**:
   ```bash
   cd ~/nexmon/patches/bcm43455c0/7_45_206/nexmon
   make                       # compiles the firmware patch only; harmless, writes files under this dir
   ```
   Watch the output: because no `patches/driver/brcmfmac_6.18.y-nexmon` folder exists, you should see `Warning: Driver for kernel 6.18 not found` and the build should still finish and produce the patched `.bin` (check `ls *.bin`). That warning is **expected and fine** — it means the risky part (loading a custom kernel module) is being skipped, by design, for now.

4. **Back up (again, redundantly) and install the patched firmware — reversible, the actual live step**:
   ```bash
   make backup-firmware        # nexmon's own backup, in addition to the stock-backup already on the server
   sudo make install-firmware  # copies the patched .bin to /lib/firmware/brcm/ and reloads brcmfmac (no custom .ko, per step 3)
   dmesg | tail -20            # check brcmfmac re-probed cleanly, no firmware-reject errors
   ```

5. **Test monitor mode against the stock in-tree driver + new firmware**:
   ```bash
   sudo iw phy "$(iw dev wlan0 info | awk '/wiphy/ {printf "phy" $2}')" interface add mon0 type monitor
   sudo ip link set mon0 up
   sudo tcpdump -i mon0 -c 20          # real 802.11 frames = it worked
   iw dev wlan0 info                   # confirm wlan0 itself still exists/usable in parallel
   ```
   If `iw ... add mon0 type monitor` is rejected, the stock driver's advertised `interface_modes` still doesn't include monitor even with the new firmware (possible on more recent mainline `brcmfmac` than nexmon tested against) — that's your signal the full driver port (§9.2) would actually be required, not just the firmware swap.

6. **Roll back cleanly at any point**:
   ```bash
   # on the server, restore the ORIGINAL stock firmware
   sudo cp /srv/rpi4/linux/custom/rootfs/lib/firmware/cypress/cyfmac43455-sdio-standard.bin.stock-backup \
           /srv/rpi4/linux/custom/rootfs/lib/firmware/cypress/cyfmac43455-sdio-standard.bin
   # on the Pi
   sudo rmmod brcmfmac; sudo modprobe brcmfmac   # or just: sudo reboot
   ```

7. **Only if step 5 fails and you want to go further** — the real driver port (treat as a separate, much bigger session):
   ```bash
   cd ~/nexmon/patches/driver
   cp -r brcmfmac_6.6.y-nexmon brcmfmac_6.18.y-nexmon   # alias so the Makefile's auto-detect finds it
   cd ../bcm43455c0/7_45_206/nexmon
   make clean && make   # now it WILL attempt: ARCH=arm64 make -C /lib/modules/$(uname -r)/build M=... on the Pi
   ```
   Expect real compile errors from ~12 kernel cycles of cfg80211/mac80211 API drift (likely spots: `wiphy_new`/`cfg80211_ops` signatures, `ieee80211_channel`/`cfg80211_bss` struct fields, `net_device_ops` registration, `rfkill` hooks — exact list only known once you see the actual errors). Fix them one file at a time, rebuild, repeat. Keep notes of every change — if you get it working, consider upstreaming or at least keeping a diff/patch file in this repo for next time (`kernel-fragments/`-style, see [05-build-and-deploy.md](../05-build-and-deploy.md)).

### 9.3 Kernel `.config` — checked ✅, nothing to change for most of this guide
Confirmed already enabled in `rpi-linux/.config` on the build machine (no kernel rebuild needed): `CONFIG_USB_GADGET=y`, `CONFIG_USB_LIBCOMPOSITE=m`, `CONFIG_USB_CONFIGFS=m`, `CONFIG_USB_CONFIGFS_F_HID=y`, `CONFIG_HIDRAW=y`, `CONFIG_USB_DWC2_DUAL_ROLE=y` (host/peripheral picked at runtime by the `dr_mode` dtoverlay param, not at build time), `CONFIG_USB_MON=m` (usbmon), `CONFIG_USBIP_*=m`, `CONFIG_BT_HCIUART=m`/`_H4`/`_BCM` (on-board BT), `CONFIG_BRCMFMAC=m`, `CONFIG_CFG80211=m`, `CONFIG_BATMAN_ADV=m`. Only if you later want **CSI patches or deep brcmfmac surgery** would you add a kernel-fragment (`kernel-fragments/*.config`, see [05-build-and-deploy.md](../05-build-and-deploy.md)) — not needed for anything else in this guide.

### 9.4 Device tree / config.txt overlay additions (situational, apply only when you need that mode)
| Need | Overlay | Where |
|---|---|---|
| USB gadget (HID/BadUSB, Ethernet, mass storage) | `dtoverlay=dwc2,dr_mode=peripheral` | already documented in [08 §4](08-networking-usb-gadget-ptp.md); **disables USB-C host**, USB-A/VL805 unaffected |
| Free the on-board Wi-Fi radio (use a USB adapter instead) | `dtoverlay=disable-wifi` (overlay confirmed present ✅ in our tree) | add to `config.txt` `[all]` section |
| Free the on-board BT UART (external BLE module on the same pins) | `dtoverlay=disable-bt` (confirmed present ✅) | same, also run `sudo systemctl disable hciuart` afterwards |
| DPI 24-bit parallel bus (custom LCD, or a GPIO-parallel-port project like `pi-parport`) | `dtoverlay=vc4-kms-dpi-generic,...` or `dpi24`/`dpi18` (all confirmed present ✅) | needs the matching pin set free (conflicts with I²S/some SPI — check the pin table in [projects/README §6](README.md)) |
| Custom one-off overlay (e.g. a from-scratch parallel-port driver's DT binding) | hand-written `.dts` compiled with `dtc`, same pattern as our existing `hello`/`my-led` overlays already in `config.txt` | see [../10-device-tree.md](../10-device-tree.md) for the full write-compile-apply workflow — reuse it rather than inventing a new one |

None of these are applied by default (each disables or repurposes something you may still be using); add only the line(s) you need to `config.txt` on the server and reboot the Pi.

### 9.5 NFS rootfs file edits this guide relies on
- **`/dev/hidg0` permissions**: by default only root can write it; for a non-root HID-injection workflow add a udev rule (`/etc/udev/rules.d/99-hidg.rules`: `KERNEL=="hidg[0-9]*", MODE="0660", GROUP="dialout"`) to the rootfs and add your user to `dialout`.
- **`hciuart` vs `disable-bt`**: if you free the UART for something else, `sudo systemctl mask hciuart` so it stops trying (and failing) to attach the (now absent/repurposed) Bluetooth firmware on every boot.
- **`bluetooth.service` raw-advertising**: `btmgmt`/raw GATT server work needs no file changes — `bluez` already ships this; only `InternalBlue`'s Python package needs installing (`pip install internalblue` in `~/.venvs/tools` on the build machine, or directly on the Pi).
- **rpitx/uhubctl/Facedancer build deps**: covered by the new `hack` group in `pi-install-tools.sh` (§5) — these three tools themselves are still built from source per their own READMEs, not packaged.

## 10. Problems
| Symptom | Fix |
|---|---|
| `iw ... type monitor` → `Operation not permitted` ✅ (current state) | expected on stock firmware; needs Nexmon, or use a USB adapter instead |
| Nexmon firmware bricks Wi-Fi | restore the backed-up `/lib/firmware/brcm/brcmfmac43455-sdio.bin`, reboot |
| `hciconfig hci0 up` fails with RF-kill | `rfkill unblock bluetooth` (binary lives in `/usr/sbin` or install `rfkill`) |
| HID gadget "keyboard" types nothing | report descriptor mismatch, wrong `/dev/hidg*` index, host hasn't enumerated yet (check `dmesg` on the host) |
| `usbmon` shows nothing | `sudo modprobe usbmon`; permissions (`/sys/kernel/debug` needs root); correct bus number from `lsusb` |
| GPCLK "transmitter" produces no signal | wire too short/long for the target band, DMA channel conflict, wrong GPIO (must be 4/ALT0 for GPCLK0) |
| Ethernet bridge drops all traffic | forgot to disable STP delay (`ip link set br0 type bridge stp_state 0`) or didn't bring member ifaces up first |
