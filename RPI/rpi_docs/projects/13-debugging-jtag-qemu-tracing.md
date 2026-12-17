# 13 Debugging: JTAG, kgdb, QEMU, tracing

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)

## 0. Why this matters, and what each tool is for
When something goes wrong at this level, `printf`/UART debugging only gets you so far. This guide covers the proper debugging tool for each kind of problem:
- **ftrace/perf/eBPF** — understand *timing and call flow* inside a running Linux kernel (which function called what, how long an interrupt handler took) — pure software, needs no extra hardware.
- **kgdb** — pause and single-step the *Linux kernel itself* like a normal GDB session, over a second serial port.
- **QEMU** — run and debug bare-metal/kernel code on your laptop *before* touching the real board, catching logic bugs cheaply.
- **JTAG/SWD with OpenOCD** — the lowest-level tool: halt a CPU core, set hardware breakpoints, and inspect registers even when there is no OS and no UART output at all.

**What you need**
| Tool | Extra hardware |
|---|---|
| ftrace, perf, eBPF/bpftrace | none — pure Linux kernel features |
| QEMU | none — runs on the laptop/build machine |
| kgdb | a second USB-TTL serial adapter wired to a spare Pi UART |
| JTAG/SWD | a JTAG/SWD adapter: FT232H/FT2232H board, Segger J-Link, CMSIS-DAP probe (a second Pico flashed as `debugprobe` works), or Olimex ARM-USB-TINY-H |

**⚠️ Safety:** JTAG/SWD signals on the Pi 4's GPIO22-27 are **3.3 V logic, not 5 V-tolerant** — only use adapters configured for 3.3 V I/O, keep wires short, and always share GND between the Pi and the adapter.

## 1. What works today ✅ and what needs hardware
| Tool | State |
|---|---|
| UART console + U-Boot ([../12](../12-uboot-serial.md)) | ✅ |
| `ftrace` (`function`, `function_graph`, `wakeup`, `blk` tracers) | ✅ tested on your Pi (`available_tracers`), `debugfs` + `tracefs` mounted |
| `kprobes`, `perf events`, `BPF` | ✅ in the kernel (`KPROBES=y`, `PERF_EVENTS=y`, `BPF_EVENTS=y`, `FUNCTION_TRACER=y`); user tools **not installed** on the Pi yet (`perf`, `bpftrace` absent; they exist on the build machine) |
| QEMU `raspi4b` | ✅ runs the bare-metal example on the laptop ([10 §7](10-bare-metal.md)) |
| `kgdb` | compiled in (`KGDB=y`, `KGDB_SERIAL_CONSOLE=y`, `KGDB_KDB=y`); needs a **second UART** (the console one is shared) 🔌 |
| JTAG/SWD with OpenOCD | OpenOCD 0.12 + `aarch64-linux-gnu-gdb` ✅ installed on the laptop; needs a JTAG adapter 🔌 |
| Debug info for GDB on vmlinux | **off** (`DEBUG_INFO_NONE=y`) — enable `DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT`, `GDB_SCRIPTS` in menuconfig ([../11](../11-kernel-customization.md)) for source-level debugging |

## 2. ftrace (✅ recipe)
```bash
sudo -s   # on the Pi; tracefs is root-only
cd /sys/kernel/tracing
cat available_tracers                       # blk function_graph wakeup_dl wakeup_rt wakeup function nop  ✅
echo function_graph > current_tracer
echo my_driver_write > set_graph_function   # trace one function's call tree (use any function from /proc/kallsyms)
echo 1 > tracing_on ; sleep 1 ; head -50 trace ; echo 0 > tracing_on
echo nop > current_tracer ; echo > set_graph_function
# events (2300 available ✅)
echo 1 > events/sched/sched_switch/enable ; echo 1 > events/irq/irq_handler_entry/enable
cat trace_pipe | head
# one liner with trace-cmd / kernelshark
sudo apt install trace-cmd ; sudo trace-cmd record -p function_graph -g bcm2835_wdt_ping sleep 2 ; trace-cmd report | head
```
Use it on **your own drivers** ([../09](../09-writing-drivers.md)): `trace_printk()`, `dev_dbg` with `echo 'module hello +p' > /sys/kernel/debug/dynamic_debug/control`.
Dynamic debug and `printk` tuning: `dmesg -w`, `echo 8 > /proc/sys/kernel/printk` (all levels to console — they go to your serial console ✅).

## 3. perf and bpftrace
```bash
sudo apt install linux-perf bpftrace         # on the Pi (package names on Debian 13: linux-perf, bpftrace)
sudo perf top ; sudo perf record -a -g -- sleep 10 ; sudo perf report
sudo perf stat -e cycles,instructions,cache-misses -a sleep 1      # Cortex-A72 PMU events
sudo bpftrace -e 'kprobe:vfs_read { @[comm] = count(); }'
sudo bpftrace -e 'tracepoint:irq:irq_handler_entry { @[args->name] = count(); }'   # interrupt histogram
```
Notes: `perf` must match the running kernel version; the Debian `linux-perf` is built for the stock kernel but works for most events. Alternative: build perf from your tree on the build machine (`make -C tools/perf`) and copy the binary. Flame graphs: `perf script | stackcollapse-perf.pl | flamegraph.pl > f.svg`.
Kprobe on your driver: `echo 'p:myprobe hello_init' >> /sys/kernel/tracing/kprobe_events`.

## 4. kgdb over a second UART 🔌
1. Wire a second USB-TTL adapter to an extra UART ([02](02-i2c-spi-uart-1wire.md), e.g. `uart2` → `/dev/ttyAMA1`) → laptop `/dev/ttyUSB1`.
2. Kernel args (in the profile's `cmdline.txt`): `kgdboc=ttyAMA1,115200 kgdbwait` (waits at boot) — or at runtime `echo ttyAMA1 > /sys/module/kgdboc/parameters/kgdboc`, then `echo g > /proc/sysrq-trigger` to break in.
3. Laptop: `aarch64-linux-gnu-gdb vmlinux` (needs debug info, §1) → `(gdb) set serial baud 115200` → `target remote /dev/ttyUSB1`.
4. `kdb` is also available on the serial console: `echo g > /proc/sysrq-trigger` with `KGDB_KDB=y` gives a `kdb>` prompt (`help`, `bt`, `lsmod`, `dmesg`, `ps`).
(Using the one console UART for both consoles and kgdb works via `agent-proxy`, but a second port is far simpler.)

## 5. JTAG on the Pi 4 🔌
BCM2711 JTAG pins are on GPIO22-27 as ALT4 ✅ (checked with `pinctrl funcs`: 22 `ARM_TRST`, 23 `ARM_RTCK`, 24 `ARM_TDO`, 25 `ARM_TCK`, 26 `ARM_TDI`, 27 `ARM_TMS`):

| Signal | GPIO | Header pin |
|---|---|---|
| TRST | 22 | 15 |
| RTCK | 23 | 16 |
| TDO | 24 | 18 |
| TCK | 25 | 22 |
| TDI | 26 | 37 |
| TMS | 27 | 13 |
```ini
# config.txt
enable_jtag_gpio=1
```
Adapters: FT232H/FT2232H boards, J-Link, CMSIS-DAP (e.g. a Pico `debugprobe`), Olimex ARM-USB-TINY-H. OpenOCD configs ✅ present on your laptop: `interface/ftdi/*`, `interface/cmsis-dap.cfg`, `interface/jlink.cfg`, `target/bcm2711.cfg` (default 4000 kHz, DAP ID `0x4ba00477`).
```bash
openocd -f interface/cmsis-dap.cfg -f target/bcm2711.cfg          # example with a CMSIS-DAP probe
# second terminal
aarch64-linux-gnu-gdb build/kernel8.elf
(gdb) target extended-remote :3333      # (per-core ports 3333..3336 if you define each core)
(gdb) monitor halt ; info registers ; x/8i $pc ; hbreak main ; continue
```
Use cases: debugging bare-metal code ([10](10-bare-metal.md)) without printf, early-boot/U-Boot debugging ([../13](../13-uboot-modify.md)), crash analysis when the serial console is dead. Linux with MMU on needs symbol + `set architecture`/`monitor` core setup: the stock `bcm2711.cfg` only creates the MEM-AP and core targets; check OpenOCD docs for per-core debug (`cti`, `dbgbase` addresses) 🧪.
**Voltage**: JTAG pins are 3.3 V. Keep wires short; share GND.

## 6. QEMU workflow ✅ (no hardware)
```bash
qemu-system-aarch64 -M raspi4b -kernel kernel8.bin -serial null -serial stdio -display none
qemu-system-aarch64 -M raspi4b -kernel kernel8.bin -serial null -serial stdio -display none -s -S &     # GDB stub on :1234, CPU halted
aarch64-linux-gnu-gdb kernel8.elf -ex 'target remote :1234' -ex 'break main' -ex c
qemu-system-aarch64 ... -d in_asm,exec,cpu_reset -D qemu.log          # instruction trace
```
For a full Linux boot under QEMU use the generic `-M virt` machine with your Image + a DTB-less boot (`-kernel Image -append "console=ttyAMA0 root=/dev/vda" -drive file=rootfs.img,...`): quick driver-logic tests for hardware-independent code (check the arm64 `virt` defconfig differences). `raspi4b` in QEMU boots only simple kernels; peripherals are partial.

## 7. Decoding crashes
| Task | Command |
|---|---|
| Oops → source line | `aarch64-linux-gnu-addr2line -e vmlinux 0xffff800080abc123` (needs `DEBUG_INFO`) |
| Oops with `scripts/decode_stacktrace.sh` | `./scripts/decode_stacktrace.sh vmlinux < oops.txt` (in your kernel tree on the build machine) |
| Module symbol | `/sys/module/<m>/sections/.text`, `modinfo`, `nm` the `.ko` |
| Panic persistence | `ramoops` (reserve memory in DT), or log to the serial capture (`serial.sh capture`, [../06](../06-serial-console.md)) |
| Hangs | `echo t > /proc/sysrq-trigger` (task states), `echo l` (all CPU backtraces), `lockdep`, `softlockup_panic=1` |
| Memory bugs | build with `KASAN` (arm64 supported) on a debug kernel; `kmemleak`, `slub_debug=FZP` cmdline |
| Netboot hang | UART log + `ip=` and `nfsroot=` options ([../19](../19-troubleshooting.md)) |

## 8. Problems
| Symptom | Fix |
|---|---|
| `tracefs: Permission denied` | root only: `sudo -s` |
| `perf: not found` ✅ (current) | install `linux-perf`/build tools/perf |
| OpenOCD "JTAG scan chain interrogation failed" | `enable_jtag_gpio=1` missing, wires swapped, speed too high (`adapter speed 1000`), RTCK mode |
| kgdb never attaches | wrong tty, console and kgdb share the same port, missing `kgdbwait`, serial IRQ conflicts |
| GDB shows no symbols | kernel built without debug info; point to the matching `vmlinux` from the build machine (`~/works/embedded/rpi-linux/vmlinux`) |
