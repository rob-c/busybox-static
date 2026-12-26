---
title: "Debugging a Wi-Fi association from the files the kernel already keeps"
kind: "architecture"
summary: "Use `wifi` for AP debugging without monitor mode: `ap`/`detect` read a pcap, `doctor` reads the live link — and every privileged probe reports UNKNOWN instead of guessing."
tags: [wifi, 802.11, pcap, dhcp, arp, red-team, blue-team]
created: "2026-12-20T03:40:28.527Z"
updated: "2026-12-20T03:40:28.527Z"
---
The `wifi` applet answers "why is this association bad" from two inputs that every machine already has: a pcap capture (for what the air said) and the kernel's own tables and files (for what the host believes). It never needs monitor mode to explain a symptom, and every check that cannot run says so as UNKNOWN rather than looking like a pass.

## The four verbs

- `wifi ap -r CAP` enumerates BSSIDs from beacons (subtype 8) and probe responses (5): SSID, channel from the DS parameter IE, RSN/WPA version, group and pairwise ciphers (TKIP/CCMP/GCMP), AKM (PSK, 802.1X, SAE), PMF capability and requirement from the RSN capabilities field, WPS from the 00:50:F2 / type 4 vendor IE, vendor from the OUI, and dBm from a radiotap header when the capture has one (DLT 127).
- `wifi detect -r CAP` reads the same file for the seven things that actually break a network: `DEAUTH-FLOOD` (per-BSSID reason histogram), `ARP-SPOOF` (one IPv4 address answered by two MACs), `DHCP-MULTIPLE-SERVERS` and `DHCP-NONE-SEEN` (BOOTREPLY option 54), `EVIL-TWIN` (one SSID, differing security across BSSIDs), `WIFI-OPEN`/`WIFI-WEP`/`WIFI-TKIP`/`WIFI-WPS`/`WIFI-NO-RSN`/`WIFI-NO-PMF` posture findings, `ARP-GRATUITOUS` and `EAPOL-SEEN`.
- `wifi doctor` inspects the live host: the DHCP lease (ISC/NetworkManager `lease { ... }` shape, plus the systemd-networkd and dhclient forms), the default route and its interface, the gateway's ARP entry, a DNS A query, a reserved-name query to expose a hijacking resolver, an HTTP 204 captive-portal canary, a TCP handshake to the gateway, and MTU by DF-bit probing. Each is bounded by a timeout.
- `wifi frame KIND` emits deauth, disassoc, probe-request or beacon bytes as hex with an 8-byte radiotap prefix, so a test can hand a known frame to any injector. `--inject` transmits it on Linux through `AF_PACKET` (root and a monitor interface); elsewhere the frame is printed.

## Why the split matters

The capture path is provable: every finding cites the frame count and the address that produced it, and the pcap reader bounds-checks every record and every IE length, so a hostile file is a diagnosis and not a crash. The live path is a set of bounded probes: an unanswered query is UNKNOWN with the timeout in the evidence, because an unanswered DNS check must never be reported as "no hijack". That is the whole design rule — a check that could not run must not look like one that passed.

```mermaid
flowchart TD
    A[wifi ap / detect] --> B[pcap reader<br/>105 / 127 / 1, both byte orders]
    B --> C[802.11 parse<br/>type, subtype, QoS offset, addr4]
    C --> D[IE walker<br/>bounds-checked per IE]
    D --> E[RSN: ciphers, AKM, PMF]
    D --> F[vendor IE: WPS, WPA, OUI]
    D --> G[DS param: channel]
    C --> H[L2/L3 detectors<br/>deauth, ARP, DHCP, EAPOL]
    I[wifi doctor] --> J[lease file]
    I --> K[default route + iface<br/>/proc/net/route or PF_ROUTE]
    I --> L[ARP table]
    I --> M[bounded probes<br/>DNS, 204, TCP, DF-bit]
    J --> N[findings registry]
    K --> N
    L --> N
    M --> N
    E --> N
    F --> N
    G --> N
    H --> N
    N --> O[text / JSON schema 1<br/>exit 1 on bad, 2 on usage]
```

## Traps this applet hit, in the order they bit

- `parse_80211()` memsets the frame struct, so the radiotap signal must be read *before* the call and restored after, or every row reads `signal: null`.
- The deauth table is indexed by `g_ndeauth` inside `det_deauth()`; the per-frame counter is the caller's. Incrementing in both places made the count high by the number of distinct BSSIDs.
- ARP hardware type, ARP opcode and UDP ports are big-endian: `rd16()` (little) reads DHCP server ports as 0x4300 and no offer is ever seen.
- An RSN IE needs `i + 2 <= len` for the capabilities field, not `i + 3`: a 20-byte IE (version, group, pairwise, AKM, caps) fits exactly.
- Usage errors must set `xfunc_error_retval = 2` in main, or every bad argument exits 1 like a finding.
- `--inject` on Linux needs `struct sockaddr_ll` and `AF_PACKET(17)`; `<linux/if_packet.h>` redefines `ethhdr`/`arphdr` against this tree's zig-musl headers, so the struct is spelled out locally.
- `<net/if.h>` is not included at all: on this target it collides with the other libc headers, and only `if_nametoindex()` was needed (declared by hand).

## What it deliberately cannot do

Live radio facts (real RSSI, noise floor, channel utilisation) need a monitor capture; the applet reads them from radiotap and does not query the driver, because a driver query can block and means nothing without a card. The gateway ARP check is a warning rather than a failure when the cache is empty: macOS expires it, and one ping fills it. MTU and radio channel are reported UNKNOWN when the probe cannot run.
