# Method 5: Analyzing a Dumped Image for Credentials

Once you have a firmware/flash image from any method above (SPI dump, UART-copied
`/dev/mtdX` files, or a stock firmware downloaded for TFTP recovery), use this to
extract and inspect it.

## 1. Install tools

```bash
sudo apt install binwalk squashfs-tools
pip install ubi-reader       # if the image uses UBIFS (less common on this model)
```

## 2. Identify partitions

If you have a **single full-flash dump** (from SPI method), first find partition
boundaries:
```bash
binwalk firmware_dump.bin
```
Look for entries like `uImage`, `squashfs filesystem`, `JFFS2 filesystem` in the
output with their offsets — these mark kernel and rootfs/config regions.

If you have **separate `/dev/mtdX` dumps** from a live UART shell, each file is
already one partition (check `cat /proc/mtd` names you recorded: typically
`u-boot`, `u-boot-env`, `kernel`, `rootfs`, and sometimes a `config`/`art` partition).

## 3. Extract filesystem contents

```bash
binwalk -e firmware_dump.bin
# or, if you isolated the rootfs partition specifically:
unsquashfs rootfs.bin
```
This produces a `squashfs-root/` (or similar) directory tree mirroring the router's
actual filesystem.

## 4. Search for credentials

```bash
cd squashfs-root   # or _firmware_dump.bin.extracted, etc.

# Standard Linux/OpenWrt-style account files
cat etc/passwd
cat etc/shadow              # hashed password, if present

# OpenWrt UCI config (if you flashed OpenWrt)
cat etc/config/system       # often has 'password' as a hash under 'config system'
grep -r "password" etc/config/

# Stock TP-Link firmware often keeps web-login creds in a binary/NVRAM blob
# rather than plaintext — search broadly:
grep -r -i "admin" . --include="*.conf" -l
grep -r -i "password" . -l
find . -iname "*nvram*" -o -iname "*default.cfg*"
```

## 5. Cracking a hash, if found

If you find a hash (e.g., in `/etc/shadow`, format like `$1$...` MD5 or `$6$...`
SHA-512), you can attempt offline cracking **only on your own captured hash**:
```bash
# Example with hashcat (mode depends on hash type, e.g. 500 for md5crypt)
hashcat -m 500 -a 0 hash.txt rockyou.txt
```
This is practical only if the original password was weak/simple; strong unique
passwords won't be recoverable this way in reasonable time, and at that point a
reset (Method 1, TFTP, or just the physical reset button) to set a new known
password is the pragmatic path forward.

## 6. If it's genuinely the stock TP-Link web-login (not a Linux shadow file)

Some TP-Link stock firmware builds obfuscate rather than cryptographically hash
the web password (varies a lot by firmware version/year), sometimes storable/
retrievable in a `config.bin`-style blob readable via the router's own "Backup"
feature *if* you still had web access — since you don't, the flash-dump + binwalk
route above is the way to search for it; exact storage format is firmware-specific
and may require inspecting the relevant web-server binary (`httpd`/`lighttpd`-style)
with a disassembler (e.g., Ghidra) to see how it validates the stored value, if you
want to go that deep for your research writeup.

## Documenting your research

For your firmware-hardening project, it's worth recording:
- Whether the password was stored as a reversible/obfuscated value vs. a proper
  salted hash.
- Whether UART/JTAG were left enabled/unauthenticated in production (a real hardening
  finding).
- Whether the bootloader's TFTP recovery mode has any authentication (usually it
  doesn't — also a notable hardening gap worth documenting).
