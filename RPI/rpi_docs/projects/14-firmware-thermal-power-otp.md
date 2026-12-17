# 14 Firmware, thermal, power, watchdog, OTP, secure boot

<!-- nav --> 🏠 [Project home](../../../README.md) · 📑 [Docs hub](../README.md) · 📘 [Projects index](README.md)

## 0. Why this matters on an SBC
Unlike a desktop, the Pi 4 has no BIOS-level fan curve, no PSU with active protection circuitry, and a GPU firmware (VideoCore) that silently manages clocks/voltage/thermal limits behind the scenes. Pushing it (overclocking, heavy sustained load, a marginal USB power supply) can throttle performance invisibly unless you know where to look — this guide covers the exact `vcgencmd`/sysfs interfaces to see what's really happening, plus the watchdog, OTP (one-time-programmable fuses) and secure-boot mechanisms that matter for anything you intend to run unattended or ship as a product.

**Hardware needed:** none for most of this guide — `vcgencmd`, the watchdog and OTP are all on-board. 🔌 only for: a PoE+ HAT (§5), a UPS HAT (§5), or deliberately testing with a better/worse PSU (§3).

**⚠️ Safety notes**
- **Overclocking** (`arm_freq`/`over_voltage_delta`) needs adequate cooling (heatsink + fan at minimum) and a solid 5.1 V/3 A+ power supply — an unstable overclock can corrupt an SD card/filesystem mid-write, and on older EEPROM firmware raising `over_voltage_delta` permanently sets a warranty-void bit in OTP (irreversible).
- **OTP is physically one-time-programmable** — anything this guide says is "irreversible" really is; never experiment with `otp_set`/secure-boot key programming on your only Pi.
- A genuinely under-powered or damaged USB-C cable/supply causes brown-outs that look exactly like software bugs (random reboots, SD corruption) — always rule out power first with `vcgencmd get_throttled` and `dmesg | grep -i voltage` before chasing a software explanation.

Measured on your Pi ✅ unless noted. Bootloader/EEPROM/IPL details: [../14](../14-eeprom-ipl-firmware.md). Bare-metal use of the same registers: [10](10-bare-metal.md).

## 1. Snapshot of your board ✅
| Item | Value |
|---|---|
| Model | Raspberry Pi 4 Model B Rev 1.5 (8 GB) |
| CPU | 4× Cortex-A72 (`MIDR 0x410fd083`), 600 MHz … 1.8 GHz in 100 MHz steps, governor **ondemand** |
| Features | `fp asimd evtstrm crc32 cpuid` — **no** ARMv8 crypto extensions |
| Core voltage | ~0.92 V at idle (`vcgencmd measure_volts core`) |
| Temperature | 49 °C idle (`vcgencmd measure_temp`), `/sys/class/thermal/thermal_zone0/temp` |
| Throttle flags | `get_throttled=0x0` (clean) |
| hwmon | `hwmon0` = `cpu_thermal`, `hwmon1` = `rpi_volt` (under-voltage alarm) |
| Bootloader | EEPROM release `456428dc…`, `BOOT_UART=0`, `WAKE_ON_GPIO=1`, `POWER_OFF_ON_HALT=0` |
| Watchdog | `/dev/watchdog`, `watchdog0` "Broadcom BCM2835 Watchdog timer", timeout 60 s |
| Not available | `pmic_read_adc` (that is Pi 5), PTP clock ([08](08-networking-usb-gadget-ptp.md)) |

## 2. VideoCore mailbox and `vcgencmd`
The ARM talks to the VideoCore firmware through the mailbox (`0xfe00b880`, property channel 8; `/dev/vcio` ✅ present; kernel driver `RASPBERRYPI_FIRMWARE=y`).
```bash
vcgencmd version ; vcgencmd bootloader_version ; vcgencmd bootloader_config      # ✅ EEPROM version + settings
vcgencmd get_throttled                         # bit0 under-volt now, bit1 freq-capped, bit2 throttled, bit3 soft-limit; bits 16-19 = "has occurred"
vcgencmd measure_clock arm|core|v3d|uart|emmc|pixel|hdmi|isp
vcgencmd measure_volts core|sdram_c|sdram_i|sdram_p
vcgencmd get_mem arm ; vcgencmd get_mem gpu    # ✅ gpu=76M
vcgencmd get_config int ; vcgencmd get_config str    # all effective config.txt values ✅
vcgencmd otp_dump | sed -n 1,66p               # OTP registers ✅
vcgencmd commands                               # everything this firmware supports
vcgencmd display_power 0|1 ; vcgencmd cache_flush
```
Direct mailbox use (any language): open `/dev/vcio`, `ioctl(fd, _IOWR(100, 0, char *), buf)` with a property-tag buffer (e.g. tag `0x00010003` get board MAC, `0x00030002` get clock rate, `0x00038002` set clock rate, `0x00028001` set GPIO). Bare metal: write to `0xfe00b8a0`/read `0xfe00b880` (see [10](10-bare-metal.md)). Projects: a C tool that prints board serial, clocks, voltages; set CPU frequency from your own driver.

## 3. Frequency, voltage and thermal management
```bash
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_available_frequencies      # ✅ 600000 … 1800000
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor                    # ondemand
echo performance | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
watch -n1 'vcgencmd measure_clock arm; vcgencmd measure_temp; vcgencmd get_throttled'
sudo apt install stress-ng ; stress-ng --cpu 4 --timeout 60s --metrics-brief           # load test
```
Config.txt knobs (the profile `config.txt`, then reboot): `arm_boost=1` (✅ already set: 1.8 GHz), `arm_freq=2000` + `over_voltage_delta=50000` (overclock; ⚠️ needs cooling + PSU, warranty/stability risk), `temp_limit=80`, `force_turbo=1` (disables dynamic scaling: sets the OTP "overvolt" warranty bit on old firmware), `gpu_freq`, `core_freq_min` (see SPI [04](04-pwm-clocks-timers-dma.md)), `arm_freq_min`, `initial_turbo`.
Thermal: throttle begins at 80 °C (soft) / 85 °C (hard). Cooling options: heatsink, official fan, PWM fan on GPIO12 with `dtoverlay=gpio-fan,gpiopin=12,temp=65000` ✅ overlay exists, or PoE HAT (`rpi-poe`) fan. Measure and compare idle/load temperature with a script logging `vcgencmd measure_temp` to CSV.
Under-voltage detector: `hwmon1` (`rpi_volt`) and `dmesg | grep -i voltage`: use a 5.1 V / 3 A PSU, short thick cable.

### 3.1 Step-by-step: log a temperature-vs-load CSV
1. Install the load tool: `sudo apt install stress-ng`.
2. Start a logging loop in one terminal:
   ```bash
   # logs temp, clock and throttle flags once a second to a CSV
   while true; do
     echo "$(date +%s),$(vcgencmd measure_temp | grep -oP '[\d.]+'),$(vcgencmd measure_clock arm | cut -d= -f2),$(vcgencmd get_throttled | cut -d= -f2)" >> temps.csv
     sleep 1
   done
   ```
3. In a second terminal, generate load and watch it ramp up: `stress-ng --cpu 4 --timeout 120s --metrics-brief`.
4. Stop the logger (Ctrl-C) and pull the CSV to plot: `scp rpi4:~/temps.csv .` — open it with any spreadsheet tool, or `gnuplot` on the laptop, to see the temperature curve and confirm whether `get_throttled` ever went non-zero.

## 4. Watchdogs
### Hardware watchdog ✅ present
```bash
ls -l /dev/watchdog ; cat /sys/class/watchdog/watchdog0/{identity,timeout}      # ✅ "Broadcom BCM2835 Watchdog timer", 60
sudo apt install watchdog     # /etc/watchdog.conf: watchdog-device=/dev/watchdog, watchdog-timeout=15, max-load-1=24, interface=eth0
# or systemd only: /etc/systemd/system.conf  RuntimeWatchdogSec=15  RebootWatchdogSec=2min
```
If nothing keeps feeding the device after it is armed, the board resets. Inspect with `wdctl` (package `util-linux`) and set the timeout with `watchdog-timeout` or `RuntimeWatchdogSec`; the driver reports 60 s ✅ (the BCM2835 hardware limit may clamp it, 🧪 verify with `wdctl`). A deliberate test: ⚠️ `sudo sh -c 'exec 3>/dev/watchdog; sleep 100'` stops feeding and reboots the Pi (harmless on netboot). This is the same block as `PM_WDOG/PM_RSTC` that the bare-metal example uses to reset ✅.
User-space watchdog for your apps: systemd `WatchdogSec=` ([12](12-sensors-actuators-automation.md)).
Software reboot/off: `sudo reboot`, `sudo poweroff` (`POWER_OFF_ON_HALT=0` ✅ means the Pi stays at ~600 mW; `WAKE_ON_GPIO=1`: short GPIO3 to GND to wake from halt).

## 5. Power and RTC
- **PoE+ HAT**: overlay `rpi-poe` (fan control, thermal trips) 🔌.
- **UPS HATs** (I²C fuel gauge, e.g. PiJuice/Waveshare UPS): poll over I²C, trigger `systemctl poweroff` on low battery ([12](12-sensors-actuators-automation.md)).
- **Current measurement**: INA219 in the 5 V line ([12](12-sensors-actuators-automation.md)) to record idle/load power; USB power meters. Typical Pi 4: ~2.7 W idle, ~6.4 W stress (🧪 not measured here).
- **Power savings**: `dtoverlay=disable-wifi,disable-bt`, `hdmi_blanking`, `vcgencmd display_power 0`, disable USB with `uhubctl` (works on 4B only for all ports together), LEDs off: `dtparam=act_led_trigger=none,pwr_led_activelow=off`, lower governor max, `arm_freq_max`.
- **RTC**: none on board; `i2c-rtc` overlay ([12](12-sensors-actuators-automation.md)); battery backing; `hwclock -r`/`-w`.

## 6. Firmware and EEPROM (summary)
- Boot ROM → **EEPROM bootloader** (`pieeprom`, `recovery.bin`) → `start4.elf` (VideoCore firmware) → `config.txt` → U-Boot → kernel. Updating, editing and recovering: [../14](../14-eeprom-ipl-firmware.md).
- Check or change boot order/netboot: `rpi-eeprom-config` (`BOOT_ORDER=0xf21` etc.). Always keep a recovery SD (`rpi-eeprom-recovery`/Imager) ready.
- `config.txt` effective values: `vcgencmd get_config int` ✅; device tree as loaded: `/proc/device-tree` ✅ or `dtc -I fs /proc/device-tree` ([../10](../10-device-tree.md)). Firmware's logs: `sudo vcdbg log msg` (apt `libraspberrypi-bin`), `vcgencmd bootloader_config`, EEPROM `BOOT_UART=1` for early-boot UART logs ([../12](../12-uboot-serial.md)).

## 7. OTP and board identity
`vcgencmd otp_dump` ✅ prints 66 32-bit rows. Rows ✅ checked on your Pi: row 28 = serial number (`77f6b9a2`, matches `/sys/firmware/devicetree/base/serial-number`), row 30 = board revision (`00d03115` = Pi 4B Rev 1.5). Other rows hold boot-mode bits, MAC/customer data and secure-boot key hashes; see the Raspberry Pi OTP documentation for the exact row map. Writing OTP is **irreversible** — never write it without a plan.
```bash
cat /sys/firmware/devicetree/base/serial-number ; cat /proc/cpuinfo | grep -E "Revision|Serial"
```
Use case: tie licensed software to the serial; store a unique fleet ID in your DT/overlay.

## 8. Secure boot and signed images (⚠️ read first)
Pi 4 supports secure boot of the EEPROM bootloader/boot.img (RSA-2048, `rpi-eeprom-digest`, `pieeprom` signing, key hash in OTP via `program_pubkey=1`). **Enabling it burns the key hash into OTP forever** (can only be disabled by `revoke_devices`, which can brick the board for unsigned images). Do **not** try on your only Pi. Documentation: Raspberry Pi *Secure Boot* + `usbboot/secure-boot-recovery*` in <https://github.com/raspberrypi/usbboot>. Safer security lessons: signed Linux modules (`MODULE_SIG`), dm-verity read-only rootfs, LUKS ([07](07-storage-and-pcie.md)), U-Boot verified boot (FIT signatures, [../13](../13-uboot-modify.md)), disabling unused interfaces.

## 9. Hardware random numbers
`/dev/hwrng` ✅ present (`HW_RANDOM_BCM2835=y`; root or group `hwrng`), RNG block `0xfe104000`.
```bash
sudo dd if=/dev/hwrng bs=1k count=4 2>/dev/null | ent        # apt install ent ; rngtest -c 100 (rng-tools)
sudo apt install rng-tools5 && sudo systemctl enable --now rngd    # feed entropy pool
```
Projects: entropy quality tests (NIST STS/`dieharder` on a 100 MB dump), hardware-RNG dice/OTP generator, key generation tooling.

## 10. Projects
1. **Pi health dashboard**: clocks, temperature, throttling, voltage → MQTT/Grafana ([12](12-sensors-actuators-automation.md)).
2. **Thermal characterisation**: `stress-ng` + fan duty vs temperature curve CSV; tune `gpio-fan` thresholds.
3. **Overclock lab**: step `arm_freq` from 1.8→2.0 GHz, run `stress-ng`/`7z b` for stability, log throttling.
4. **Mailbox explorer** (C or Python via `/dev/vcio`): read all clocks, get/set power domains.
5. **Bare-metal watchdog + heartbeat**: LED/UART heartbeat; reboot on stall ([10](10-bare-metal.md)).
6. **Custom HAT** with ID EEPROM (I²C0 GPIO0/1: `eepmake`/`dtoverlay` auto-load) 🔌.
7. **Fleet identity**: serial → hostname mapping in your NFS/TFTP scheme ([../16](../16-new-setup-and-new-pis.md)).

## 11. Problems
| Symptom | Fix |
|---|---|
| `get_throttled` ≠ 0 | bit meaning above; improve PSU/cable/cooling |
| `vcgencmd: command not registered` | Pi-5-only commands (`pmic_read_adc`) ✅ seen |
| `vcgencmd` fails to open | needs `/dev/vcio` (group `video`) |
| Unexpected reboots | brown-outs, watchdog tripped by an overloaded system, `dmesg`/serial log |
| Pi won't boot after EEPROM changes | recovery SD with `recovery.bin`; [../14](../14-eeprom-ipl-firmware.md) |
| Overclock instability | back off `arm_freq`, `over_voltage_delta`, add cooling |
