# OS-switch helper app (planned)

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


Goal: a single helper (CLI, extending `rpi4-setup/rpi` or a new standalone
tool) that wraps everything needed to switch the Pi between
linux/qnx-native/qnx-hypervisor/xen-dom0, including:
- Running the right per-OS prep steps before `use-profile.sh` (e.g. verifying
  the right image/rootfs is staged, regenerating `config.txt`/`cmdline.txt`
  sentinels).
- Calling `use-profile.sh <profile>`.
- For QNX Hypervisor (SD-card based): optionally re-flashing the SD card.
- Power-cycling and verifying boot (serial log check / log-capture
  confirmation) automatically.

Will be built once all three new profiles (QNX native, Xen dom0, QNX
Hypervisor) are confirmed working individually — see SQL todo
`switch-helper-app` (depends on `xen-hw-verify` and `qnx-hv-flash-verify`).
Scripts it will consume are organized under `rpi4-setup/scripts/{common,linux,qnx,xen}/`.
