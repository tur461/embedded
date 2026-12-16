# Custom apps + log capture

<!-- nav --> 🏠 [Project home](../../../README.md) · 📁 [rpi4-setup](../README.md) · 📑 [Docs index](00-index.md)


`rpi4-custom-apps/` — C++ (`cpp/qnx`, `cpp/linux`) and Rust
(`rust/sysinfo_poller_qnx`, `rust/sysinfo_poller_linux`) sysinfo-poller apps,
one pair per OS family (QNX native/hypervisor use the `qnx` pair, Xen
dom0/domU use the `linux` pair since dom0/domU are plain Linux). Each sends
periodic system info over WebSocket to this host's capture server.

`rpi4-setup/log-capture/server.py` — WebSocket log capture server on this
host. `ALLOWED_SOURCES`: `qnx-native-{cpp,rust}`, `qnx-hypervisor-{cpp,rust}`,
`xen-dom0-{cpp,rust}`, `xen-domu-guest1-{cpp,rust}`. Service:
`rpi-log-capture.service`.

`rpi4-custom-apps/deploy/xen-dom0/` — systemd units + `install.sh` for
installing the Linux-family apps into a dom0 rootfs.
