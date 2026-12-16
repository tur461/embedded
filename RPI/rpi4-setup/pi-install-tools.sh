#!/usr/bin/env bash
# Install hardware-project tools on a Pi (any Pi running Debian/Raspberry Pi OS).
# Run it ON the Pi, or from the laptop:   ssh -t rpi4 'bash -s -- gpio buses' < pi-install-tools.sh
#
#   pi-install-tools.sh [--list] [group ...]      (no group = "core")
# Groups (see rpi_docs/projects/README.md for what each is used for):
#   core     i2c-tools spi-tools can-utils ethtool iperf3 rt-tests evtest socat picocom usbutils pciutils
#   gpio     libgpiod-dev python3-smbus2 python3-spidev python3-serial python3-can
#   debug    linux-perf bpftrace trace-cmd stress-ng
#   storage  fio smartmontools hdparm flashrom mdadm cryptsetup
#   net      tcpdump tshark python3-scapy wireguard-tools nftables chrony linuxptp
#   radio    rtl-sdr rtl-433 gpsd gpsd-clients pps-tools ir-keytable python3-bleak
#   media    v4l-utils ffmpeg mesa-utils vulkan-tools mesa-vulkan-drivers libiio-utils
#   iot      mosquitto mosquitto-clients python3-paho-mqtt python3-pymodbus
#   mcu      esptool openocd
#   hack     unconventional-hardware tools (15-unconventional-hardware.md): btmon/bluez-utils,
#            wireshark-common, aircrack-ng, hcxdumptool, batctl, ubertooth, minimodem, build deps
#            for Nexmon/rpitx/uhubctl/Facedancer (those three are NOT packaged: build from source,
#            see 15-unconventional-hardware.md for repos and commands)
#   all      every group above
# Note: tools such as i2cdetect and ethtool live in /usr/sbin: use sudo or add it to PATH.
# On a netboot (NFS-root) Pi the install goes into that Pi's root directory on the server.
set -uo pipefail
declare -A G=(
 [core]="i2c-tools spi-tools can-utils ethtool iperf3 rt-tests evtest socat picocom usbutils pciutils"
 [gpio]="libgpiod-dev python3-smbus2 python3-spidev python3-serial python3-can"
 [debug]="linux-perf bpftrace trace-cmd stress-ng"
 [storage]="fio smartmontools hdparm flashrom mdadm cryptsetup"
 [net]="tcpdump tshark python3-scapy wireguard-tools nftables chrony linuxptp"
 [radio]="rtl-sdr rtl-433 gpsd gpsd-clients pps-tools ir-keytable python3-bleak"
 [media]="v4l-utils ffmpeg mesa-utils vulkan-tools mesa-vulkan-drivers libiio-utils"
 [iot]="mosquitto mosquitto-clients python3-paho-mqtt python3-pymodbus"
 [mcu]="esptool openocd"
 [hack]="bluez bluez-tools wireshark-common aircrack-ng hcxdumptool batctl ubertooth minimodem reaver bully libusb-1.0-0-dev build-essential raspberrypi-kernel-headers git"
)
ORDER="core gpio debug storage net radio media iot mcu hack"
if [ "${1:-}" = "--list" ]; then for g in $ORDER; do printf '%-8s %s\n' "$g" "${G[$g]}"; done; exit 0; fi
groups=("$@"); [ ${#groups[@]} -eq 0 ] && groups=(core)
[ "${groups[0]}" = all ] && groups=($ORDER)

SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo"
export DEBIAN_FRONTEND=noninteractive
$SUDO apt-get update -q
for g in "${groups[@]}"; do
  [ -n "${G[$g]:-}" ] || { echo "unknown group: $g (use --list)"; exit 1; }
  echo "== $g"
  # install one by one so a package missing on this release does not abort the rest
  for p in ${G[$g]}; do
    $SUDO apt-get install -y -q "$p" >/dev/null 2>&1 && echo "  ok   $p" || echo "  FAIL $p (not available on this OS release?)"
  done
done
# the SMART daemon fails (and marks systemd "degraded") on Pis without a local disk
command -v smartd >/dev/null && ! lsblk -dno NAME | grep -q -E "^(sd|nvme|mmcblk)" && $SUDO systemctl disable --now smartmontools >/dev/null 2>&1
echo "done."
