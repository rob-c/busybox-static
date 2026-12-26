---
title: "Exercise an applet's Linux path from a Mac with a zig build plus a privileged container"
kind: "instruction"
summary: "Smoke-test the Linux half of an applet from a Mac: `BUILD_DIR=/tmp/... ./build.sh linux-arm64`, copy the binary in as `busybox`, run it in `docker run --rm --privileged alpine`; the Desktop VM has no AF_BLUETOOTH so only the error paths are exercised."
tags: [linux, docker, zig, cross, applet, bluetooth, testing]
created: "2026-12-20T19:30:44.351Z"
updated: "2026-12-20T19:30:44.351Z"
---
A macOS workstation can still exercise the Linux half of an applet: build `linux-arm64` with zig (installed), into a private `BUILD_DIR`, then run the binary in a privileged `alpine` container. It is not a substitute for real hardware, but it executes the syscalls, the sysfs/store reads and the error paths, and it immediately found a defect.

```text
./build.sh linux-arm64  BUILD_DIR=/tmp/bbl/build/linux-arm64 DIST_DIR=/tmp/bbl/dist
        |
        v
/tmp/bbl/dist/linux-arm64/bin/busybox   (zig cross build, must be named "busybox")
        |
        v
docker run --rm --privileged -v /tmp/bbin:/bbin:ro alpine
        |
        +-- bt list         -> sysfs path, "0 adapters" + honest unknown
        +-- bt devices      -> /var/lib/bluetooth path, honest unknown
        +-- bt traffic -i   -> socket() -> EAFNOSUPPORT -> errno printed
```

## The binary must be named `busybox`

`--list` and applet dispatch key off `argv[0]`: mounting the file as `/bb` makes every invocation print `bb: applet not found`. Copy it in as `busybox` and call `/bbin/busybox <applet>`.

## What it proved, and what it cannot

- `bt list` → `0 adapters` plus `unknown  no /sys/class/bluetooth on this host: no controller (or no sysfs)`.
- `bt devices` → `unknown  /var/lib/bluetooth is unreadable (needs root)`.
- `bt traffic -i hci0` → `HCI_CHANNEL_MONITOR: Address family not supported by protocol (needs Linux with CAP_NET_ADMIN; otherwise pass -r FILE)`, exit 2.

The Docker Desktop Linux VM has **no Bluetooth subsystem**: `/sys/class/bluetooth` does not exist and `socket(AF_BLUETOOTH, SOCK_RAW, BTPROTO_HCI)` returns `EAFNOSUPPORT` (verified with a small C program in a `--privileged` container), so `HCI_CHANNEL_MONITOR` cannot be opened there and no live HCI data can be produced. A real controller, or `hci_vhci` + `btvirt`, needs a Linux kernel built with the bluetooth module.

The defect it found: the applet used to die with one fixed sentence naming CAP_NET_ADMIN whatever the errno was, so a kernel without Bluetooth looked like a permissions problem. It now reports the kernel's own `strerror` and names the alternative (`-r FILE`).
