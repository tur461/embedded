# 10 Bare-metal programming (no Linux)

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)


✅ **Everything in §1-3 was run on your Pi** (output in `rpi4-setup/examples/baremetal-hello/sample-output.txt`).

## 1. Run the example (✅)
```bash
cd ~/works/embedded/rpi4-setup/examples/baremetal-hello
make                                   # -> kernel8.bin (≈1 KB), toolchain aarch64-linux-gnu-
~/works/embedded/rpi4-setup/rpi baremetal kernel8.bin 20        # or: ./run-baremetal.sh kernel8.bin 20
```
What the script does: copies the image to `/srv/rpi4/tftp/baremetal.bin`, reboots the Pi, interrupts U-Boot over the UART adapter ([../12](../12-uboot-serial.md)), then `tftpboot ${kernel_addr_r} baremetal.bin; booti ${kernel_addr_r} - ${fdt_addr}`, and prints the UART output. The program ends by resetting through the PM watchdog, which brings the Pi back to Linux ✅. Add `--no-reboot` if the Pi is already at `U-Boot>`.
Manual way (also ✅), at the U-Boot prompt:
```
tftpboot ${kernel_addr_r} baremetal.bin
booti ${kernel_addr_r} - ${fdt_addr}
```
Real output ✅:
```
=== bare metal on BCM2711 ===
CurrentEL   = 0x...02          (EL2: hypervisor level, U-Boot left us here)
MIDR_EL1    = 0x410fd083       (ARM Cortex-A72 r0p3)
MPIDR_EL1   = 0x80000000       (core 0)
CNTFRQ_EL0  = 0x0337f980       (54 MHz generic timer)
GPLEV0      = 0xd00081ff       (live GPIO levels)
ARM timer ticks in 1 s of system timer = 0x337f97c   (≈ 54,000,000)
```

## 2. Anatomy of the example
| File | Purpose |
|---|---|
| `start.S` | 64-byte arm64 `Image` header (`b reset`; `text_offset=0x80000`; non-zero `image_size`; magic `ARM\x64`), then: core 0 only, sets `sp`, calls `main`, other cores `wfe` forever |
| `link.ld` | places `.text.boot` first at `0x80000`; defines `_stack_top`, `_image_size` |
| `main.c` | MMIO register access with `volatile uint32_t *`, mini-UART polling, system registers via inline `mrs`, PM watchdog reset |
| `Makefile` | `-ffreestanding -nostdlib -mgeneral-regs-only -mcpu=cortex-a72`; `objcopy -O binary` |
**Why the header?** U-Boot's `booti` (and the firmware's `kernel=`) only load arm64 Images. `-mgeneral-regs-only` prevents the compiler using NEON/FP before you enable it.

### Lessons learnt on the real board ✅
| Problem | Cause → fix |
|---|---|
| `go` prints "Application terminated, rc=0x33FF…" and nothing runs | stale instruction cache; use **`booti`** (it cleans caches) |
| `booti`: "Failed to allocate memory for the image at 0x0" | header `text_offset` must be `0x80000` and image linked there |
| `booti`: "Bad Linux ARM64 Image magic" / size error | missing header or `image_size = 0` |
| No UART output | the mini UART is already configured by firmware/U-Boot at 115200 on GPIO14/15; poll LSR bit 5 (TX ready); use correct base `0xfe215040` |
| Board stuck after your program | no OS to reboot: end with a watchdog reset or power-cycle |
| `ERROR: reserving fdt memory region failed ... -17` | harmless U-Boot message |
| `/srv/rpi4/tftp/baremetal.bin` disappears | `use-profile.sh` (`rsync --delete`) wipes it; re-run `make install` |

## 3. Boot paths for bare metal
1. **Via U-Boot** (above; fastest iteration loop, no SD, no flashing).
2. **Straight from firmware (no U-Boot)**: put `kernel8.img` in the boot partition (SD/TFTP) with `config.txt`: `arm_64bit=1`, `kernel=kernel8.img`, `enable_uart=1` (and remove `kernel=u-boot.bin`). The start4.elf loader jumps to `0x80000` at EL2 (or EL1 depending on `armstub`) with `x0` = DTB address. With `kernel=` the Image header is optional.
3. **Netboot via the EEPROM bootloader**: put your image as `kernel8.img` in a TFTP profile ([../16](../16-new-setup-and-new-pis.md)).
Use a separate TFTP profile (e.g. `rpi4-setup/profiles`, see `new-profile.sh`) so you don't touch the Linux root.

## 4. Register map (ARM physical addresses, bus `0x7e…` → `0xfe…`)
| Block | Address | Notes |
|---|---|---|
| System timer | `0xfe003000` (CLO `+4`, CHI `+8`) | 1 MHz free-running ✅ used |
| DMA | `0xfe007000`, DMA40 `0xfe007b00` | control blocks need *bus* addresses (`0xC000_0000 \| phys` for uncached alias) |
| Mailbox (VideoCore) | `0xfe00b880` | property channel 8: clocks, power, framebuffer, serial number |
| PM/watchdog | `0xfe100000` (`WDOG +0x24`, `RSTC +0x1c`, password `0x5a000000`) | ✅ used for reset |
| CPRMAN clocks | `0xfe101000` | GPCLK, PWM, PCM clocks |
| RNG | `0xfe104000` | true random generator |
| GPIO | `0xfe200000` | `GPFSEL +0x00`, `GPSET +0x1c`, `GPCLR +0x28`, `GPLEV +0x34`, pulls `+0xe4` ✅ read |
| PL011 UARTs | uart0 `0xfe201000`, 2-5 `+0x400…` | |
| Aux: mini UART/SPI1/SPI2 | `0xfe215000` (mini-UART `+0x40`) | ✅ used |
| SPI0 / I²C0,1 / PWM0,1 / I²S | `0xfe204000` / `0xfe205000`,`0xfe804000` / `0xfe20c000`,`0xfe20c800` / `0xfe203000` | |
| EMMC2 (SD), SDHOST | `0xfe340000`, `0xfe202000` | |
| GIC-400 interrupt controller | `0xff841000` (distributor), `0xff842000` (CPU i/f) | |
| ARM local (mailboxes/timers per core) | `0xff800000` | wakes secondary cores (spin-table) |
| PCIe | `0xfd500000` | |
| Ethernet GENET | `0xfd580000` | |
The full DTB-derived list is in [README §hardware map](README.md). Reference: *BCM2711 ARM Peripherals* PDF (Raspberry Pi docs), *ARM Architecture Reference Manual (ARMv8-A)*, *Cortex-A72 TRM*.

## 5. What to build next (each is a proper project)
1. **Blink GPIO** in C: set `GPFSEL`, toggle `GPSET/GPCLR`, delay with the system timer; confirm with an LED or the analyser ([05](05-logic-analyser-and-protocols.md)).
2. **printf over the UART** with your own `uart_putc/puts/hex`; add a tiny shell (read chars, echo).
3. **Timer interrupts**: write exception vectors (`VBAR_EL2`, 2 KB alignment, 16 entries), enable the GIC (`GICD_CTLR`, `GICC_CTLR`), unmask `DAIF`, program `CNTP_TVAL_EL0`/`CNTP_CTL_EL0` (PPI 30 as seen in Linux `/proc/interrupts` ✅ `GICv2 30 arch_timer`).
4. **Enable the MMU and caches**: build page tables (4 KB granule, identity map: RAM as normal cacheable, `0xfe000000…` as Device-nGnRnE), set `MAIR_EL2`, `TCR_EL2`, `TTBR0_EL2`, `SCTLR_EL2`. Required to use atomics/unaligned accesses and for speed.
5. **Wake cores 1-3**: the firmware stub parks them in a spin loop at `0xd8/0xe0/0xe8` (spin-table, or `PSCI` when using TF-A/the default stub `armstub8.bin`); write the entry address and `sev`. Then run per-core stacks.
6. **Mailbox property interface**: ask the VideoCore for the board serial/revision, set CPU clock (`tag 0x38002`), get memory (`0x10005`), allocate a framebuffer for HDMI text/graphics.
7. **Hardware peripherals**: I²C/SPI/PWM drivers on bare registers; random numbers from `0xfe104000`; DMA memory copy with control blocks.
8. **Tiny RTOS / cooperative scheduler**: context-switch with `stp/ldp`, a timer tick, tasks per core; or use FreeRTOS (port `ARM_CA72`), Zephyr (`rpi_4b` board) — real boards supported ✅ upstream, build with `west build -b rpi_4b`.
9. **Rust bare-metal**: `rustup target add aarch64-unknown-none`; `cortex-a`/`tock-registers` crates; the `rust-raspberrypi-OS-tutorials` series (RPi 3/4) is an excellent structured path.
10. **A mini kernel / hypervisor**: you start at EL2 ✅ (CurrentEL=2): you can build a type-1 hypervisor (stage-2 tables, `HCR_EL2`), run Linux as a guest. Strong learning project (e.g. Jailhouse, `bao`).
11. **Boot your own bootloader**: replace U-Boot: parse the DTB (given in `x0`), load kernel from TFTP via the GENET registers (hard) or UART (`xmodem`), then jump. Start with UART `loady` style.

## 6. Debugging bare metal
- UART prints (✅), LED/GPIO toggles measured on an analyser, "Hex dump" helpers.
- **JTAG with OpenOCD + GDB** ([13](13-debugging-jtag-qemu-tracing.md)): the proper way (breakpoints, registers).
- **QEMU** ✅ verified on your laptop: the same `kernel8.bin` runs with no hardware:
  ```bash
  qemu-system-aarch64 -M raspi4b -kernel kernel8.bin -serial null -serial stdio -display none
  ```
  (`-serial null -serial stdio` because the mini-UART is the *second* serial port.) It prints the banner (EL2, Cortex-A72 MIDR, core 0) and, because the program ends with a watchdog reset, QEMU reboots it in a loop (Ctrl-C to stop). Differences from the real Pi ✅ observed: `CNTFRQ` = 62.5 MHz (not 54 MHz), `GPLEV0` = 0 (no pins modelled), the timer tick count differs. QEMU models a subset of peripherals (no full GIC/GENET/V3D) and 2 GB RAM. Debug with `-s -S` (wait for GDB on :1234) and `aarch64-linux-gnu-gdb kernel8.elf -ex 'target remote :1234'` ✅ both tools installed.
- Disassemble: `aarch64-linux-gnu-objdump -d kernel8.elf | less`, check the layout `aarch64-linux-gnu-nm -n kernel8.elf`, `readelf -S`.

## 7. Checklist for a new bare-metal project
- [ ] Image header at offset 0 (text_offset `0x80000`, size ≠ 0, magic).
- [ ] Core ID check, other cores parked.
- [ ] Stack pointer set before any C; `.bss` zeroed (the example has no `.bss`; add a loop for yours) and `.data` initialised (image is loaded in place).
- [ ] No FP/NEON until you set `CPACR_EL1`/`CPTR_EL2`; keep `-mgeneral-regs-only`.
- [ ] `volatile` on all MMIO pointers; use `dsb sy`/`isb` barriers around important register writes.
- [ ] A reliable exit/reboot path (watchdog).
- [ ] Put the new binary in a dedicated TFTP filename; leave Linux profile untouched.
