# 17 Running the TFTP/NFS side on another server

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


Any Linux machine on the same LAN can serve the Pi: another laptop, a mini-PC, a NAS, a VM with a bridged NIC, another Pi.
The Pi needs only two services: **TFTP (udp/69)** for the boot files and **NFS** for the root filesystem. Prior art: [02](02-host-tftp-nfs.md).

## 1. Move the existing setup to a new server
On the new server (give it a static IP first, e.g. `192.168.0.20`):
```bash
# 1 get the scripts and install services
rsync -a oldserver:~/works/embedded/rpi4-setup ~/works/embedded/
cd ~/works/embedded/rpi4-setup && sudo PI_IP=192.168.0.10 SUBNET=192.168.0.0/24 ./setup-host.sh
# 2 copy the data (rootfs needs root to preserve ownership/devices; keep hardlinks and ACLs/xattrs)
sudo rsync -aHAX --numeric-ids -e 'ssh' --rsync-path='sudo rsync' tur461@192.168.0.5:/srv/rpi4/ /srv/rpi4/ --exclude downloads
# 3 tell everything about the new IP (next section), then
sudo ./use-profile.sh linux/custom
```
`setup-host.sh` is idempotent, needs `sudo`, uses `BASE` (default `/srv/rpi4`) and works on Arch, Debian/Ubuntu, Fedora (only Arch tested ✅).

## 2. The server IP appears in four places
| Where | What to change | Applies via |
|---|---|---|
| EEPROM | `TFTP_IP=<new>` in `bootconf.txt` | `rpi eeprom` (needs the Pi to boot once: do this while the old server is still up) |
| `cmdline.txt` in each profile | `nfsroot=<new>:/srv/rpi4/linux/custom/rootfs,vers=3,tcp` (the `ip=` field has no server part) | `sed -i 's/192.168.0.5/192.168.0.20/g' /srv/rpi4/*/tftp/cmdline.txt`, then `use-profile.sh` |
| U-Boot | `serverip=` in `u-boot/netboot.env` (only used by U-Boot's own network commands) | `./build-uboot.sh` |
| Pi's `/etc/fstab` | no NFS entries for root; if you added mounts of the server, edit those | in rootfs |
Also change the laptop-side scripts if you use them from there (`~/.ssh/config`; the `rpi` CLI reads env vars `PI_HOST` (default `rpi4`) and `BUILD_HOST` (default `build`); `use-profile.sh`/`finalize-profile.sh` take `SERVER_IP`).
Cheat: if you can, give the new server the **old IP** (`192.168.0.5`): nothing else changes.

## 3. Doing it by hand (what `setup-host.sh` automates)
### Debian / Ubuntu
```bash
sudo apt install -y tftpd-hpa nfs-kernel-server rsync
sudo mkdir -p /srv/rpi4/tftp
sudo tee /etc/default/tftpd-hpa <<'EOF'
TFTP_USERNAME="tftp"
TFTP_DIRECTORY="/srv/rpi4/tftp"
TFTP_ADDRESS=":69"
TFTP_OPTIONS="--secure --umask 022"
EOF
echo '/srv/rpi4/linux/custom/rootfs 192.168.0.10(rw,sync,no_subtree_check,no_root_squash)' | sudo tee -a /etc/exports
sudo systemctl enable --now tftpd-hpa nfs-kernel-server && sudo exportfs -ra
```
### Fedora / RHEL
```bash
sudo dnf install -y tftp-server nfs-utils
sudo systemctl enable --now tftp.socket nfs-server        # tftp dir: /var/lib/tftpboot (symlink it to /srv/rpi4/tftp or override ExecStart)
sudo firewall-cmd --permanent --add-service={tftp,nfs,mountd,rpc-bind} && sudo firewall-cmd --reload
```
### Arch (what is running here ✅)
`pacman -S nfs-utils tftp-hpa`, drop-in `tftpd.service.d/override.conf` with `Type=simple` and `ExecStart=/usr/bin/in.tftpd --foreground --listen --secure --umask 022 /srv/rpi4/tftp` (the packaged unit is Type=forking: this override avoids a 90 s start timeout).
### dnsmasq alternative (TFTP **and** DHCP in one) 🧪
```
# /etc/dnsmasq.d/rpi.conf   (disable your router's DHCP or use proxy mode)
port=0
enable-tftp
tftp-root=/srv/rpi4/tftp
dhcp-range=192.168.0.0,proxy
pxe-service=0,"Raspberry Pi Boot"
log-dhcp
```
Then `TFTP_IP` is optional: the Pi gets `next-server` via DHCP. Useful on a network where you do not control the router.
### Docker / VM server
The ports must be reachable from the LAN: `docker run --net=host …` (NFS needs `--privileged`), or a VM with a **bridged** adapter (not NAT).

## 4. Firewall
| Service | Ports | ufw |
|---|---|---|
| TFTP | 69/udp **plus a high udp port per transfer** (use conntrack helper `nf_conntrack_tftp`, or open the subnet) | `ufw allow from 192.168.0.0/24` |
| NFSv3 | 111 tcp/udp, 2049 tcp/udp, mountd (pin it: `MOUNTD_PORT`/`RPCMOUNTDOPTS="-p 20048"`) | `ufw allow from 192.168.0.10` |
| NFSv4 | 2049/tcp | simple |
Simplest rule for a dev LAN: allow everything from the Pi's IP/subnet. Test from another host: `showmount -e <server>`, `rpcinfo -p <server>`, `tftp <server> -c get config.txt`.
Our cmdline uses `vers=3,tcp`. To use NFSv4 change it to `vers=4.2` and export with `fsid=0`/pseudo-root as per `man exports` 🧪 (v4 has no `mountd` needed).

## 5. Security notes
`no_root_squash` is required for a root filesystem and means that **Pi root = server root on that export**: restrict the export to the Pi's IP (as done), never to `*`, and keep the LAN trusted.
TFTP has no authentication: anyone on the LAN can read the boot dir (`--secure` confines it to it). Keep secrets out of the TFTP root and rootfs `/etc/shadow`-style files are readable on the export: only the Pi should reach NFS.

## 6. Problems
| Symptom | Fix |
|---|---|
| Pi firmware says `TFTP ... File not found` / `Network boot failed` | `systemctl status tftpd`; dir permissions `a+rX`; paths are relative to the TFTP root (and the `<serial8>/` prefix if `TFTP_PREFIX=1`) |
| `tftpd` active but no reply | Firewall; wrong `--listen` address; second NIC; run `sudo tcpdump -ni any udp port 69` |
| Kernel: `VFS: Unable to mount root fs via NFS` / `mount.nfs: access denied` | Export client IP mismatch (`exportfs -v`), wrong path in `nfsroot=`, NFS server not running, `vers=` unsupported |
| `nfs: server X not responding, still trying` | Wi-Fi drop/overload, firewall, server suspended: use Ethernet; `mount` options `hard,timeo=600,retrans=5` |
| Files owned by `nobody` / permission denied for root | Missing `no_root_squash`; use `numeric-ids` when copying |
| New server works but boot is slow | Server on Wi-Fi (our laptop is!). Use wired: [18](18-optimisation.md) |
| `exportfs: ... does not support NFS export` | Underlying filesystem (e.g. ecryptfs, overlay) can't be exported: use ext4/xfs/btrfs |
