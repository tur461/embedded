# 08 Networking, USB gadget and time sync

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 0. What this is, and why

Three loosely related but commonly-combined topics: using the Pi's Ethernet/Wi-Fi for real networking projects (router, VPN, monitoring), turning the Pi's USB-C port into a *device* rather than a host ("USB gadget mode" — the Pi presents itself to a PC as an Ethernet adapter, serial port, mass-storage device, etc.), and keeping accurate time (NTP/chrony, PTP, GPS). These matter together because a netbooted Pi has no RTC and depends entirely on the network for a sane clock, and because USB gadget mode is a neat trick for talking to a Pi over a single USB-C cable with no separate Ethernet/serial adapter needed.

**⚠️ USB gadget mode power note:** the Pi 4's USB-C port is also its main power input. Switching it to gadget (peripheral) mode does not change that — you still need to power the Pi through the GPIO 5 V pins or PoE while a *second*, data-only USB cable connects the USB-C port to the host PC. Back-powering through a single cable from the host PC can cause instability or damage if both ends try to supply power; use a data-only cable or a cable/hub with power-blocking.

**What you need:**
| Item | Used for |
|---|---|
| A second Ethernet-capable NIC (USB3 Ethernet adapter) | router/bridge/VLAN projects needing 2 NICs |
| USB-C data-only cable (no power delivery) | §4 USB gadget mode, connecting to a host PC |
| A managed switch (optional) | VLAN lab |
| GPS module with PPS (see [06 §4](06-radio-rf.md)) | precise time section |

## 1. What you have ✅
- `eth0`: Broadcom GENET (`bcmgenet`), 1000 Mb/s full duplex ✅, address 192.168.0.10 (static from the laptop's DHCP/NFS setup, see [../01](../01-network-and-hosts.md)).
- `wlan0` (CYW43455, 2.4/5 GHz) currently down; `BRCMFMAC=m`.
- Kernel features in your build ✅: `BRIDGE=m`, `VLAN_8021Q=m`, `BONDING=m`, `MACVLAN=m`, `VETH=m`, `DUMMY=m`, `WIREGUARD=m`, `NF_TABLES=m`, `NETFILTER=y`, `BPF_JIT=y`, `TUN=m`, `CAN_*`.
- **PTP**: `ethtool -T eth0` ✅ → *PTP Hardware Clock: none*, only software timestamping. For hardware PTP use a USB/PCIe NIC with a PHC, or GPS+PPS ([06 §4](06-radio-rf.md)).
`ethtool`, `iperf3` are now ✅ installed on the Pi (`/usr/sbin/ethtool`).

## 2. Measure
```bash
iperf3 -s                                  # on laptop (192.168.0.5)
iperf3 -c 192.168.0.5 -t 10 -P 4           # on Pi; expect ~940 Mb/s
iperf3 -c 192.168.0.5 -R -u -b 500M        # UDP, reverse: loss/jitter
sudo ethtool -S eth0 | head -30            # counters  (✅ ethtool installed)
sudo ethtool -k eth0                       # offloads
ping -c 20 -i 0.2 192.168.0.5              # latency
```
(NFS root throughput was measured at 63 MB/s write ✅ with `rsize/wsize=65536`.) Tuning: jumbo frames need both ends and the switch (`ip link set eth0 mtu 9000` — will break netboot unless U-Boot also supports it; leave at 1500 for root-over-NFS), `net.core.rmem_max`, IRQ affinity.

## 3. Projects
| Project | Recipe |
|---|---|
| **Router / NAT gateway** | second NIC (USB3 Ethernet, `r8152` ✅ module family) + nftables masquerade: `sysctl -w net.ipv4.ip_forward=1`; `nft add table ip nat; nft add chain ip nat post '{type nat hook postrouting priority 100;}'; nft add rule ip nat post oifname "eth1" masquerade` 🔌 |
| **Wi-Fi access point** | `nmcli device wifi hotspot ifname wlan0 ssid Lab password 'changeme123'`; or `hostapd`+`dnsmasq`+bridge |
| **VLAN lab** | `ip link add link eth0 name eth0.10 type vlan id 10; ip addr add 10.10.0.2/24 dev eth0.10; ip link set eth0.10 up` (managed switch needed 🔌; the loopback version works with `veth`) |
| **Bridge + packet capture** | `ip link add br0 type bridge`; two NICs; `tcpdump -i br0 -w cap.pcap`; open in Wireshark |
| **Network namespaces/containers** ✅ kernel ready | `ip netns add a; ip link add v0 type veth peer name v1; ip link set v1 netns a`; docker/podman work (`VETH`, `BRIDGE`, `NF_TABLES`) |
| **WireGuard VPN** | `apt install wireguard-tools`; `wg genkey \| tee priv \| wg pubkey > pub`; `/etc/wireguard/wg0.conf`; `wg-quick up wg0` (module ✅). Reach the lab from outside |
| **DHCP/DNS/TFTP server** | `dnsmasq` (as on the laptop, [../02](../02-host-tftp-nfs.md)); a second boot server: [../17](../17-other-server.md) |
| **Pi-hole / AdGuard** | `curl -sSL https://install.pi-hole.net \| bash` — needs local disk or NFS space; keep logs off NFS |
| **MQTT broker** | `apt install mosquitto`; ([12](12-sensors-actuators-automation.md)) |
| **Network monitor** | `iperf3` + `smokeping`/`netdata`/Prometheus `node_exporter`; Grafana dashboards |
| **eBPF/XDP** | `BPF_SYSCALL=y`, `BPF_JIT=y` ✅; `apt install bpftrace bpfcc-tools linux-headers` (headers: you build the kernel: use `make modules_prepare` output); `bpftrace -e 'tracepoint:net:netif_receive_skb { @[args->name]=count(); }'` ([13](13-debugging-jtag-qemu-tracing.md)) |
| **Custom protocol/driver** | raw sockets, `AF_PACKET`, `tun/tap` userspace NIC ([05 §6](05-logic-analyser-and-protocols.md)), kernel `netdev` driver skeleton in [../09](../09-writing-drivers.md) |
| **Wake-on-LAN** | `ethtool -s eth0 wol g` (check support with `ethtool eth0 \| grep Wake`); Pi 4 cannot wake from halt without HAT/EEPROM tricks |
| **PoE / network power** | PoE+ HAT: overlay `rpi-poe`, fan control; see [14](14-firmware-thermal-power-otp.md) |

## 4. USB-C device (gadget) mode 🔌
The Pi 4B's USB-C port is wired to the DWC2 controller (`USB_DWC2=y`, `USB_GADGET=y` ✅, `USB_CONFIGFS=m`, ACM/ECM/RNDIS/mass-storage functions `=m` ✅). It is also the **power input**; to use gadget mode the Pi must be powered through GPIO pins 2/4 or PoE, and the data cable must not back-power it (use a data-only cable or a power-blocking adapter).
```ini
# config.txt
dtoverlay=dwc2,dr_mode=peripheral      # ✅ overlay exists; the default for [cm4]/[cm5] sections is host mode
```
```bash
sudo modprobe libcomposite
cd /sys/kernel/config/usb_gadget && sudo mkdir g1 && cd g1
echo 0x1d6b | sudo tee idVendor; echo 0x0104 | sudo tee idProduct
sudo mkdir -p strings/0x409 configs/c.1/strings/0x409 functions/ecm.usb0 functions/acm.GS0
echo "RPi4Lab" | sudo tee strings/0x409/product
echo "Config 1" | sudo tee configs/c.1/strings/0x409/configuration
sudo ln -s functions/ecm.usb0 configs/c.1/; sudo ln -s functions/acm.GS0 configs/c.1/
ls /sys/class/udc | sudo tee UDC                   # bind to the controller
```
Gives the host PC an Ethernet adapter (`usb0` on the Pi: `ip addr add 10.55.0.1/24 dev usb0`) plus a serial port (`/dev/ttyGS0` on the Pi → `/dev/ttyACM0` on the PC). Other functions: `mass_storage.0` (`echo /path/disk.img > functions/mass_storage.0/lun.0/file`), `hid.usb0` (keyboard/mouse emulation, `/dev/hidg0`), `rndis.usb0` (Windows), `uvc` (webcam), `midi`.
Projects: **Pi as USB Ethernet+serial dongle for another PC or another Pi** ([11](11-esp-pico-and-pi-to-pi.md)), USB drive emulator for test images, HID injector (only on your own machines), USB security-research lab. On the stock OS `g_ether` module is easier: `modprobe g_ether`. Switching dwc2 to peripheral **disables the Pi's own USB-C host use**; the USB-A ports (VL805) are unaffected.

## 5. Time synchronisation
```bash
timedatectl status                       # chrony/systemd-timesyncd
sudo apt install chrony
chronyc sources -v ; chronyc tracking
```
- Pi has **no RTC**; netbooted Pi gets time from the laptop (`chrony` server: `allow 192.168.0.0/24` on the laptop). Add an RTC: `dtoverlay=i2c-rtc,ds3231` ([12](12-sensors-actuators-automation.md)).
- Millisecond-level: chrony with the LAN. Microsecond: GPS+PPS ([06 §4](06-radio-rf.md)). PTP (`linuxptp`): `sudo ptp4l -i eth0 -S -m` in **software** timestamp mode (`-S`), expect tens of µs: 🧪 for 2 Pis.

## 6. Problems
| Symptom | Fix |
|---|---|
| Netboot root hangs after changing network config | `eth0` must stay on `ip=dhcp` and unmanaged (don't let NetworkManager reset it); see [../19](../19-troubleshooting.md) |
| Gadget UDC missing | `dr_mode=peripheral` not applied, or the USB-C port is powering host mode; check `ls /sys/class/udc` |
| PC doesn't see the gadget | data cable, or `UDC` not written, `dmesg` on the Pi |
| iperf3 only 100 Mb/s | cable/switch negotiation: `ethtool eth0` Speed |
| nftables rules lost on reboot | `nft list ruleset > /etc/nftables.conf; systemctl enable nftables` |
