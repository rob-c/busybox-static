---
title: "bt: one model, three backends, and what each layer refuses to claim"
kind: "architecture"
summary: "`bt` keeps one bt_ctx model behind seven verbs and three backends (Darwin dlopen/ObjC, Linux HCIGETDEVINFO+BlueZ+raw HCI, portable pcap/pcapng/btsnoop decode), and each layer reports UNKNOWN with a reason instead of inventing a MAC, a UUID or an opcode name."
tags: [bt, bluetooth, hci, monitor, btsnoop, iobluetooth, architecture]
created: "2026-12-20T19:21:30.824Z"
updated: "2026-12-20T22:41:36.583Z"
---
`bt` answers five Bluetooth questions from one model: `list` (controllers), `devices` (pairing store), `scan` (live discovery), `map` (topology) and `traffic`/`sniff` (HCI decode and capture), plus `doctor` findings and two radio-free decoders, `cos` and `addr`. Everything that could differ between a live machine and a capture is factored into `bt_ctx`, so the same device renders through one code path and the JSON keys cannot drift between verbs.

```mermaid
flowchart TB
  subgraph verbs
    L["list"]; D["devices"]; S["scan"]; M["map"]; T["traffic"]; SN["sniff"]; DR["doctor"]
  end
  C["struct bt_ctx<br/>ad[] dev[] counters findings unknown[]"]
  subgraph backends
    IO["bt_darwin.c<br/>IOBluetooth + CoreBluetooth<br/>dlopen, objc_msgSend"]
    LX["bt_linux.c<br/>HCIGETDEVINFO, BlueZ store,<br/>raw HCI, monitor socket"]
    HC["bt_hci.c<br/>pcap / pcapng / btsnoop<br/>H4 + Linux monitor decode"]
  end
  IO --> C; LX --> C; HC --> C
  C --> L; C --> D; C --> S; C --> M; C --> T; C --> SN; C --> DR
  IO -. "no MAC, no service UUID" .-> U["unknown[] reason lines"]
  LX -. "no CAP_NET_ADMIN" .-> U
  HC -. "opcode not in the table" .-> U
```

## What each layer refuses to claim

- A `CBPeripheral` has no MAC address for an unentitled process, so LE scan rows are keyed on the peripheral UUID, printed in the address column, with JSON `"address": null, "uuid": "..."`. No MAC is derived from the UUID.
- `IOBluetoothDevice -services` returns records whose UUIDs are not exposed; `bt map` prints `N service record(s), names not exposed` rather than a count of invented UUIDs.
- CoreBluetooth states 0/1/3/4 are reported as UNKNOWN with the number, never as "no devices nearby".
- The HCI command table holds only opcodes that are certain; anything else prints `ogf 0x.. ocf 0x..`, which is still a key into the spec (`0x0c52`, `0x0c45` and `0x0c58` are unnamed on purpose).
- `bt addr` prints two readings of the same 48 bits: the OUI, and the LE address type from the top two bits. `A4:C1:38` is a real vendor block and also reads as "resolvable private"; neither erases the other.

## Three sources, one read loop

A capture file (`-r`), a monitor record stream (`-i -`, `-i FILE`) and the kernel's `HCI_CHANNEL_MONITOR` socket (`-i hci0`) all end in the same decoder and the same pcapng writer, so a sniffed file and a live trace cannot disagree. `sniff` requires `-w` and writes as records arrive, because a live capture cannot be re-read.

## Facts only a real kernel gave up

Verified on Ubuntu 7.0.0-34 under Lima with `hci_vhci` and a 200-line vhci responder:

- `HCI_CHANNEL_MONITOR` is **2**: 0 RAW, 1 USER, 2 MONITOR, 3 CONTROL, 4 LOGGING. Wrong guesses fail with `EBUSY` (USER on a valid index) or `EINVAL` (HCI_DEV_NONE), which reads like a privilege problem.
- A monitor record's payload has **no H4 type byte**: a command record starts with the opcode (`03 0c 00` = Reset). Rebuild the type from the record opcode.
- `HCI_DEV_NONE` is the only valid `hci_dev` for the monitor channel; a specific controller is selected by filtering the index in the record header.
- Kernels from 6.15 expose only `power`, `reset` and `rfkillN` in `/sys/class/bluetooth/hciN`. Address, name and type come from `HCIGETDEVINFO`, whose struct must be at least the kernel's size or the ioctl's copy smashes the stack.
- `btmon -w` writes btsnoop, not pcapng (see the btsnoop doc for the layout).
