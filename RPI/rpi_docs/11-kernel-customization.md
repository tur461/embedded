# 11 Modifying the kernel

<!-- nav --> 🏠 [Project home](../../README.md) · 📑 [Docs hub](README.md)


## What/Why

"Customizing the kernel" means changing `~/works/embedded/rpi-linux` on the build machine — either its
**configuration** (turn a feature on/off, built-in vs. module) or its **code** (add a driver, patch an existing
one) — then compiling a new `kernel8.img` and getting the Pi to boot it. This is different from the driver loop
in [08](08-driver-dtb-loop.md)/[09](09-writing-drivers.md): an out-of-tree module reloads in seconds with no
reboot, while anything that changes `.config` or kernel-internal code requires a real kernel rebuild and reboot.
Use this doc when you need a `CONFIG_*` symbol that isn't set, a kernel-command-line change, a newer/older kernel
branch, or when a driver has grown from "out-of-tree module" into "wants to live in the tree permanently".

The source and the compiler live on the build machine (`ssh build`, `~/works/embedded/rpi-linux`, branch `rpi-6.18.y`,
matching the Pi's 6.18 userspace). Output goes to `~/works/embedded/out/`, the laptop pulls it into `/srv/rpi4/linux/custom`.
Build mechanics and the first build are in [05-build-and-deploy](05-build-and-deploy.md); this guide is about **changing** things.

`rpi build` (and `rpi deploy`) is a thin wrapper around `rpi4-setup/build-kernel.sh`, which does the actual work on
the build machine. The parts worth knowing when you're customizing the kernel — fragment merging and the
`LOCALVERSION` trick (§1, §2 below):
```bash
export ARCH=arm64 CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
LOCALVER=${LOCALVER:--rpi-custom}   # keeps /lib/modules/<release> separate from the stock kernel
cd "$SRC"
[ -f .config ] || make bcm2711_defconfig
scripts/config --set-str LOCALVERSION "$LOCALVER"
FRAGDIR=${FRAGDIR:-$HOME/works/embedded/kernel-fragments}
for f in "$FRAGDIR"/*.config; do
  [ -f "$f" ] && scripts/kconfig/merge_config.sh -m -O . .config "$f" >/dev/null && echo "merged fragment $(basename "$f")"
done
make olddefconfig
```
Every `*.config` file in `kernel-fragments/` is merged on **every** build, after any `menuconfig` changes — which
is exactly why §2 below recommends fragments over raw `menuconfig` edits for anything you want to keep.

## 1. The cycle
```bash
rpi build menuconfig      # change config (optional)         ⟶ interactive, needs a terminal
rpi build                 # incremental compile + stage       ⟶ out/{tftp,rootfs,release}
rpi pull --activate       # laptop: custom profile ← out/, make it live
rpi reboot                # boot the new kernel; `rpi status` shows `uname -r`
```
`rpi deploy` does the last three after building. A first full build takes about 17 minutes (16 cores); changing one file
rebuilds in seconds to a couple of minutes, **as long as you never `make clean`/`mrproper`**.

`LOCALVERSION=-rpi-custom` (set by `build-kernel.sh`) puts modules in `/lib/modules/<ver>-rpi-custom+`, so your kernel
never collides with the stock Raspberry Pi OS kernel modules that are also in the rootfs. The `+` means "tree has local changes".
Every kernel change that alters the config or exported symbols requires rebuilding out-of-tree modules too.

## 2. Change the configuration
### Interactively
```bash
rpi build menuconfig           # ssh -t build ~/works/embedded/build-kernel.sh menuconfig
```
Navigation: `/` search a symbol, `Space` cycles `[*]` built-in / `[M]` module / `[ ]` off, `?` help, `Esc Esc` back. Save and exit.
`.config` in the tree is now changed; the next `rpi build` uses it.

### Durable and reviewable: config fragments (recommended)
Instead of living in an opaque `.config`, keep your choices in small files that `build-kernel.sh` merges on every build:
```bash
ssh build 'mkdir -p ~/works/embedded/kernel-fragments'
scp ~/works/embedded/rpi4-setup/kernel/10-debug.config build:works/embedded/kernel-fragments/    # e.g. debugging aids
rpi build
```
✅ merge tested. Format is plain `CONFIG_FOO=y` / `# CONFIG_BAR is not set`. A symbol set in a fragment wins over the base config.
Remove the file and rebuild to undo. Examples in `rpi4-setup/kernel/`: `10-debug.config` (dynamic debug, ftrace, IKCONFIG),
`20-my-features.config`.

To turn menuconfig edits into a fragment, list what differs from the stock `bcm2711_defconfig`:
```bash
ssh build 'cd ~/works/embedded/rpi-linux && make -s ARCH=arm64 savedefconfig && \
  scripts/diffconfig arch/arm64/configs/bcm2711_defconfig defconfig; rm -f defconfig'
```
✅ (with an unchanged tree it prints only `LOCALVERSION "-v8" -> "-rpi-custom"`).
Copy the lines you want to keep (`+CONFIG_X y` means `CONFIG_X=y`) into a fragment file.

Find out what the running kernel was built with: the staged config is `rpi-linux/.config`; on the Pi it is also in `/proc/config.gz`
only if `CONFIG_IKCONFIG_PROC=y` (included by the debug fragment).

## 3. Add your own code
### New driver in the tree
See [09-writing-drivers §5](09-writing-drivers.md) (Kconfig + Makefile + `=y`/`=m`).
### Patch an existing file
```bash
ssh build
cd ~/works/embedded/rpi-linux
git checkout -b my-changes                  # keep your work on a branch
$EDITOR drivers/net/ethernet/broadcom/genet/bcmgenet.c
git add -A && git commit -m "genet: my change"
git format-patch -1 -o ~/works/embedded/patches/       # export as a patch file (back it up in git!)
```
Apply someone else's patch: `git am ~/works/embedded/patches/0001-*.patch` (or `patch -p1 < x.patch`).
Because the clone is shallow (`--depth=1`) there is no history to bisect; run `git fetch --unshallow` if you need it (large download).

### Kernel command line
Edit `/srv/rpi4/linux/custom/tftp/cmdline.txt` (one line!), then `rpi profile linux/custom`, reboot. Current:
```
console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.0.5:/srv/rpi4/linux/custom/rootfs,vers=3,tcp rw ip=192.168.0.10::192.168.0.1:255.255.255.0:rpi:eth0:off rootwait
```
Handy additions: `debug` (verbose), `loglevel=7`, `ignore_loglevel`, `initcall_debug` (time every init call),
`dyndbg="module mydrv +p"` (enable `dev_dbg` from boot), `maxcpus=2`, `mem=2G`, `isolcpus=3`, `cma=128M`,
`earlycon=uart8250,mmio32,0xfe215040` (🧪 early console on the mini-UART used for `serial0`).

### Boot a different kernel image
Replace `kernel8.img` (gzip `Image.gz`, as built) in the profile. U-Boot's `netboot` accepts gzip or a raw `Image`.
For several kernels side by side keep separate profiles: `rpi4-setup/new-profile.sh` ([16](16-new-setup-and-new-pis.md)).

## 4. Update to a newer Raspberry Pi kernel
```bash
ssh build 'cd ~/works/embedded/rpi-linux && git fetch --depth=1 origin rpi-6.18.y && git rebase FETCH_HEAD'   # keeps your commits on top
rpi build && rpi pull --activate
```
Switching to another series (e.g. `rpi-6.19.y`): `git fetch --depth=1 origin rpi-6.19.y && git checkout -B rpi-6.19.y FETCH_HEAD`,
then `rpi build` (configs are carried over with `olddefconfig`; expect a full rebuild). Keep the matching Raspberry Pi OS userspace in mind; the
Pi OS used in `prebuilt` is 6.18-based, a much newer/older kernel can fail with old userspace.

## 5. Faster builds and smaller kernels
- `ssh -t build 'sudo apt install -y ccache'`, then build with
  `ssh -t build 'CROSS_COMPILE="ccache aarch64-linux-gnu-" ~/works/embedded/build-kernel.sh'` (build-kernel.sh honours `CROSS_COMPILE`).
  It only pays off for repeated full rebuilds (after config changes), not for incremental ones.
- Trim drivers you never use: `make localmodconfig` against the Pi's module list
  (`ssh rpi4 lsmod > /tmp/pi.lsmod; scp ... build:; make LSMOD=/tmp/pi.lsmod localmodconfig`), 🧪 careful: it disables everything not loaded at the moment.
- `J=8 ./build-kernel.sh` limits parallelism when you also need the machine for other work.
- Details in [18-optimisation](18-optimisation.md).

## 6. Run what you built: checks
```bash
rpi status
rpi ssh 'uname -a; zcat /proc/config.gz | grep MYDRV; lsmod | head; dmesg | grep -i mydrv'
```

## 7. Roll back / recover
| Situation | Do |
|---|---|
| New kernel misbehaves but boots | `rpi profile linux/prebuilt && rpi reboot` (stock kernel + untouched rootfs), or rebuild without the change |
| Kernel hangs at boot | Watch `rpi log 90` / `rpi term` for the last lines. On the laptop `rpi profile linux/prebuilt`, power-cycle the Pi |
| Pi stuck at the U-Boot prompt | `rpi uboot`, then `run netboot` (see [12](12-uboot-serial.md)) |
| Rootfs corrupted by an experiment | Re-seed `custom/rootfs` from `prebuilt/rootfs`: `sudo rsync -aAXH --numeric-ids --delete /srv/rpi4/linux/prebuilt/rootfs/ /srv/rpi4/linux/custom/rootfs/` then `finalize-profile.sh linux/custom` (it rewrites paths) and `pull-build.sh` again for the modules |

## 8. Problems
| Symptom | Fix |
|---|---|
| `menuconfig` says `Your display is too small` | Enlarge the terminal (≥ 80×24) or `ssh -t` is missing |
| Build error `No rule to make target 'debian/canonical-certs.pem'` etc. | A config inherited from another distro: `scripts/config --disable SYSTEM_TRUSTED_KEYS --disable SYSTEM_REVOCATION_KEYS` |
| `bc`, `flex`, `libssl` not found | `ssh -t build 'sudo apt install -y bc flex bison libssl-dev libelf-dev libncurses-dev'` (also `setup-build-machine.sh`) |
| `Clock skew detected` | Build-machine time wrong; `timedatectl` / `sudo timedatectl set-ntp true` |
| New module `Invalid module format` | Kernel rebuilt after the module: rebuild the module ([09 §7](09-writing-drivers.md)) |
| Pi boots the old kernel | Forgot `rpi pull --activate` (or `rpi profile linux/custom`): the live TFTP root is a **copy**; check `cat /srv/rpi4/tftp/.profile` and file timestamps |
