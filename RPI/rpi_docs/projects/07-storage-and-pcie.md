# 07 Storage and PCIe

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


## 0. What this is, and why

Your Pi normally boots and runs entirely over the network (NFS root) with no local disk at all. This guide is about adding and using *local* storage for projects that need it: a NAS, a RAID mirror, a time-series sensor logger, or raw flash/EEPROM chip programming. It also covers the Pi 4's one PCIe lane (which on stock RPi4-B hardware is already used internally for USB 3.0, via the VL805 chip — there is no free M.2 slot on a bare RPi4-B; real exposed PCIe needs a Compute Module 4 carrier board, noted where relevant below).

**⚠️ Safety/practical notes:**
- USB SSDs/HDDs can draw more current than the Pi's 5 V rail comfortably supplies under a cheap USB cable — use the official (or equivalent 3 A) PSU and short, good-quality cables; disk "disappears and resets" errors are almost always a power problem, not a software one.
- Destructive commands below (`mkfs`, `parted`, `dd`) **erase data irreversibly** — always double-check the target device name (`lsblk`) before running them.
- SD cards wear out with heavy write traffic; for anything logging continuously, prefer a USB SSD or move logs to RAM/`zram` (see §3).

**What you need:**
| Item | Used for |
|---|---|
| USB 3.0 SSD or flash drive | most storage projects (NAS, RAID, encrypted disk, benchmarking) |
| Powered USB hub | required if attaching more than one bus-powered drive |
| SPI NOR flash chip (25xx series) breadboard-mountable, or a HAT with one | flash-chip-programmer project |
| I²C EEPROM (24Cxx) breakout | EEPROM project |

Your Pi currently has **no local storage** (netboots; `lsblk` shows only `loop0` and `zram0` ✅). The Pi has 4 storage paths: microSD (EMMC2 controller, 250 MHz ✅ clock), USB 3.0 (VL805 on PCIe ✅ x1 Gen2 link up), the SDIO bus (on-board Wi-Fi), and SPI/I²C chips. Flashing/booting from SD/SSD: [../15](../15-images-and-flashing.md); here we use storage for *projects*.

## 1. Block devices
```bash
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINT    # ✅ works
lsusb -t                                         # ✅ shows 2 xHCI buses (480M and 5000M)
sudo smartctl -a /dev/sda                        # smartmontools; add -d sat for USB bridges
sudo hdparm -tT /dev/sda                         # quick speed test
```
- **USB SSD/HDD**: kernel has `USB_STORAGE=y`; for speed use UAS (`CONFIG_USB_UAS`, shows `Driver=uas` in `lsusb -t`). Some bridges are buggy with UAS → quirk: `usb-storage.quirks=152d:0578:u` in `cmdline.txt` to force bulk-only.
- **NVMe**: `NVME_CORE/BLK_DEV_NVME` are built in ✅ but the Pi 4B has **no** M.2 slot; the single PCIe lane goes to VL805. Use an NVMe-in-USB3 enclosure (≈ 350-400 MB/s) or a CM4 IO board for real NVMe ✅(`PCIE_BRCMSTB=y`).
- **SD**: `dtparam=sd_overclock=100`, fastest A2 cards; `sudo f3write`/`f3read` to detect fakes; `badblocks -svn`.
```bash
# prepare a new disk (DESTROYS data; double-check the device!)
sudo parted /dev/sda --script mklabel gpt mkpart data ext4 1MiB 100%
sudo mkfs.ext4 -L data /dev/sda1 && sudo mkdir -p /mnt/data && sudo mount /dev/sda1 /mnt/data
echo 'LABEL=data /mnt/data ext4 defaults,noatime,nofail 0 2' | sudo tee -a /etc/fstab
```
Filesystems in the kernel: ext4, `EXFAT_FS=m`, `BTRFS_FS=m`, `SQUASHFS=m`, `OVERLAY_FS=m` ✅; add `f2fs`/`xfs` via menuconfig ([../11](../11-kernel-customization.md)).

## 2. Benchmark properly
```bash
sudo apt install fio
fio --name=seqread --filename=/mnt/data/t --size=1G --rw=read --bs=1M --direct=1 --ioengine=libaio --runtime=20 --time_based
fio --name=rand4k  --filename=/mnt/data/t --size=1G --rw=randrw --bs=4k --iodepth=32 --direct=1 --ioengine=libaio --runtime=20 --time_based
```
Reference from your Pi ✅: NFS root with `rsize/wsize=65536` wrote 200 MiB at 63 MB/s over Gigabit; a USB3 SSD ≈ 300-400 MB/s; SD (A2) ≈ 40-90 MB/s read, 20-60 write (typical, 🧪 not measured here).

## 3. Projects
| Project | Recipe (🔌 needs a disk unless noted) |
|---|---|
| **NAS** | `sudo apt install samba`; share `/mnt/data` with `[data] path=/mnt/data read only=no` in `/etc/samba/smb.conf`; `smbpasswd -a $USER`; also NFS export (like the laptop's `/srv/rpi4`) |
| **RAID1/5 mirror** | `sudo apt install mdadm`; `mdadm --create /dev/md0 --level=1 --raid-devices=2 /dev/sda1 /dev/sdb1`; `MD_RAID1=m` ✅. Needs a powered hub |
| **Encrypted disk** | `cryptsetup luksFormat /dev/sda1; cryptsetup open /dev/sda1 secure; mkfs.ext4 /dev/mapper/secure` (`DM_CRYPT=m` ✅). the Pi 4 CPU has **no** ARMv8 crypto extensions (✅ `/proc/cpuinfo` Features: `fp asimd evtstrm crc32 cpuid`), so LUKS/AES runs in software: expect ~ 40-60 MB/s; check `cryptsetup benchmark` |
| **Read-only root + overlay** (SD-card-safe) | `overlayfs` (✅ `OVERLAY_FS=m`): tmpfs upper layer; `raspi-config nonint enable_overlayfs`; or manual initramfs |
| **Backup server** | `restic`/`borg` to the NAS, `rsync -aHAX` of `/srv/rpi4` snapshots (use btrfs/LVM snapshots) |
| **zram swap/log** ✅ | `zram0` 2 GB swap already active; for logs use `log2ram` or `zram-tools` |
| **Flash chip programmer** | SPI NOR 25xx on SPI0: wiring, `sudo flashrom -p linux_spi:dev=/dev/spidev0.0,spispeed=2000 -r dump.bin`; kernel route: overlay `jedec-spi-nor` with an MTD device (`mtdblock`), mount `jffs2`/`ubifs`. Also use it to dump/restore the Pi's own EEPROM: `rpi-eeprom` ([../14](../14-eeprom-ipl-firmware.md)) |
| **I²C EEPROM 24Cxx** | `dtoverlay=i2c-eeprom,...`/`at24`; `cat /sys/bus/nvmem/devices/*/nvmem \| xxd`; used also for HAT identification (`/proc/device-tree/hat/` ✅ when HAT present) |
| **Time-series logger** | write sensor data to SQLite/InfluxDB on SSD ([12](12-sensors-actuators-automation.md)); avoid SD wear: `commit=60,noatime` |
| **SD wear/latency lab** | fio on the SD while measuring `iostat -x 1`; compare `f2fs` vs `ext4` |
| **USB mass storage gadget** | expose a file/partition to a PC via USB-C ([08](08-networking-usb-gadget-ptp.md)) |
| **Network boot server for other Pis** | this setup ([../17](../17-other-server.md)); iSCSI/NBD alternatives (`nbd-client`, `targetcli`) |
| **PCIe device lab** | `lspci` ✅ shows `BCM2711 PCIe Bridge` and `VL805/806 xHCI USB 3.0`; `lspci -vv` for link details; try `setpci`, check AER in `dmesg`; extend with a PCIe→USB3/Ethernet bridge board (needs CM4 carrier for x1 slot; on 4B the slot is occupied by VL805) |
| **eMMC/SD raw access** | `sudo dd if=/dev/mmcblk0 of=img bs=4M status=progress`; `ddrescue` for failing cards |

## 4. Tuning
```bash
echo mq-deadline | sudo tee /sys/block/sda/queue/scheduler      # or none for NVMe
sudo hdparm -W1 /dev/sda                                          # write cache
# fstab: noatime,commit=60 ; discard via 'fstrim.timer' weekly
sudo systemctl enable --now fstrim.timer
echo 1 | sudo tee /sys/module/usbcore/parameters/autosuspend      # check power-saving effects
```
Quirks: USB SSD needs ≥ 1.2 A: use the official 3 A PSU, or `usb_max_current_enable=1` in config.txt; on netboot you cannot also boot from the disk unless `BOOT_ORDER` includes it ([../14](../14-eeprom-ipl-firmware.md)).

## 5. Problems
| Symptom | Fix |
|---|---|
| Disk disappears/resets (`xhci_hcd … reset`) | power: powered hub; UAS quirk; cable |
| Slow USB disk (≈ 35 MB/s) | USB 2 port/cable or UAS disabled; use blue ports |
| `fsck` loops on every boot | unclean power-off, use `journal_checksum`, UPS, or read-only root |
| mount fails `unknown filesystem` | module missing: `modprobe exfat`/`btrfs`; install `exfatprogs`, `btrfs-progs` |
| SD card dies after weeks | cheap card, many writes: move logs to RAM, use industrial cards, overlay root |
