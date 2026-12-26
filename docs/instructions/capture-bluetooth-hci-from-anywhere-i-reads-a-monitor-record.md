---
title: "Capture Bluetooth HCI from anywhere: -i - reads a monitor record stream"
kind: "instruction"
summary: "`bt sniff`/`bt traffic` take `-i -` (monitor records on stdin) or `-i FILE` as well as `-i hci0`, so a remote btmon or a serial sniffer can be captured into pcapng and decoded by the same loop."
tags: [bt, bluetooth, sniff, hci, monitor, pcapng, stdin]
created: "2026-12-20T22:01:41.692Z"
updated: "2026-12-20T22:01:41.692Z"
---
`bt sniff` and `bt traffic` accept a **record stream** wherever they accept a live controller: `-i -` reads the kernel's monitor framing from stdin, `-i /path` from a file or device node, `-i hci0` from the live socket. That makes Bluetooth capture possible from a machine that has no Bluetooth stack of its own, and it is what makes the live loop testable without a radio.

```text
remote Linux, CAP_NET_ADMIN              local Mac
  btmon -w /dev/stdout  ---ssh--->  busybox bt sniff -i - -w trace.pcapng
  bt monitor | base64               busybox bt traffic -i - -J
```

## The framing, so anything can produce it

Six-byte header, little-endian, then the payload — the same records the kernel's `HCI_CHANNEL_MONITOR` delivers (and the same bytes DLT 253 carries):

```text
opcode:u16  0=NEW_INDEX 2=COMMAND 3=EVENT 4=ACL_RX 5=ACL_TX 8=OPEN_INDEX ...
index:u16   controller number
len:u16     payload length; payload[0] is the H4 packet type (1 cmd, 2 ACL, 4 evt)
```

```bash
# capture, then read it back with the same decoder
busybox bt sniff -i /dev/tty.usbserial -t 30 -w trace.pcapng
busybox bt traffic -r trace.pcapng -D
```

## Why two verbs

`traffic` analyses and optionally writes (`-w`), `sniff` exists so the capture itself is not optional: it requires `-w` and prints `captured FILE (DLT 253, Bluetooth Linux Monitor)`. A live trace cannot be re-read — the header goes out first and one EPB follows per record as it arrives — so the write path is streaming, not a transcode.

Verified on both targets: a 4-record stream piped into `sniff -i -` produces a pcapng whose re-read yields the same `frames 4 / commands 1 / acl_tx 1 / ATT 1` and the same device row, on Darwin and on a Linux arm64 build. `traffic -i hci0` on a kernel without `AF_BLUETOOTH` prints `HCI_CHANNEL_MONITOR: Address family not supported by protocol (needs Linux with CAP_NET_ADMIN; otherwise pass -r FILE)`.
