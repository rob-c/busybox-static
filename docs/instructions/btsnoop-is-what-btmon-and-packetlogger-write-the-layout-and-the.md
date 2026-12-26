---
title: "btsnoop is what btmon and PacketLogger write: the layout, and the two traps"
kind: "instruction"
summary: "`btmon -w`, PacketLogger and Android bugreports write btsnoop: big-endian, 24-byte records, timestamps from year 0, and for datalink 2001 the HCI_MON_* opcode lives in the record flags, not in the payload."
tags: [bt, btsnoop, btmon, packetlogger, capture, android, hci]
created: "2026-12-20T22:41:21.894Z"
updated: "2026-12-20T22:41:21.894Z"
---
`btmon -w`, Apple's PacketLogger (`.pklg`) and every Android bugreport write **btsnoop**, not pcapng. `bt` reads it: big-endian header and 24-byte records, and the three datalinks decode differently.

```text
header: "btsnoop\0" | version:u32be | datalink:u32be
record: orig:u32be | incl:u32be | flags:u32be | drops:u32be | ts:u64be (µs since year 0) | data

datalink 2001  Linux monitor   flags = (controller_index << 16) | HCI_MON_* opcode
                               data  = the monitor payload, no 6-byte header
datalink 1002  HCI UART (H4)   data  = a full H4 packet, type byte first
datalink 1001  HCI             data  = packet without its type byte;
                               flags bits 1..2: 0 data, 1 command, 2 event, 3 SCO
```

## The two things that bite

- **Timestamps count from year 0**: `unix = ts/1e6 - 62167219200`. Printing raw gives the year 1970-01-01 + 1.8e9 s, which looks plausible and is wrong.
- **Datalink 2001 puts the record type in `flags`**, not in the payload. Verified on a real capture: `flags = 0xffff000c` is HCI_MON_SYSTEM_NOTE on no particular controller, and `0x00000000` is HCI_MON_NEW_INDEX on hci0. Rebuild the 6-byte header (`opcode, index, len`) before decoding, so the payload bytes can come from a file, a socket, or stdin and all take one path.

## Converting

```bash
busybox bt traffic -r mon.btsnoop -D              # decode in place
busybox bt traffic -r mon.btsnoop -w mon.pcapng   # rewrite as pcapng (DLT 253)
busybox bt traffic -r h4.btsnoop -J               # H4 datalink -> DLT 187
```

`tests/bt.sh` builds both datalinks by hand (a monitor one and an H4 one) and checks the decode, the counter totals, and the btsnoop→pcapng rewrite.
