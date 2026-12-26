---
title: "Monitor mode on Darwin is private-API only — and macOS 27 removed the helpers"
kind: "discovery"
summary: "Darwin has no BSD monitor mode; `wifi monitor` reports the privilege/bpf/media/Apple80211 ladder and captures only when every rung is present."
tags: [wifi, darwin, monitor-mode, bpf, apple80211, radiotap]
created: "2026-12-20T19:22:32.998Z"
updated: "2026-12-20T19:22:32.998Z"
---
No — not through any BSD interface. Darwin exposes no monitor mode at the kernel/BSD layer: there is no `IFF_MONITOR` flag, no media option (`SIOCGIFMEDIA` on `en0` advertises two 802.11 entries and neither is monitor), and no device node. Monitor mode exists only behind a private `Apple80211Set` selector, needs root, and its helper functions have been removed from current macOS. What this tree can do today: consume monitor captures (`wifi ap/survey -r` read DLT 127), and report precisely which precondition is missing.

## Measured on macOS 27.2.1

| Question | Answer |
|---|---|
| `IFF_MONITOR` / media option / `/dev` entry | none; `en0` media list has 2 entries, both plain 802.11 |
| `Apple80211SetMonitorMode`, `Apple80211Sniff`, `Apple80211SetChannel`, `Apple80211VirtualInterfaceCreate` | **absent** (`dlsym` → NULL) |
| `Apple80211Open`/`Close`/`BindToInterface`/`Get`/`Set`/`GetPower`/`Scan`/`StartMonitoringEvent` | present |
| `/dev/bpf0` unprivileged | `Permission denied` (`crw------- root:wheel`) |
| `Apple80211BindToInterface("en0")` unassociated | rc=-1, every `Get` selector then rc=-3900 |

The helpers that FOSS tools (kismet, horst, older airport wrappers) `dlsym` for monitor mode are exactly the ones that no longer exist, which is why those tools fail on current releases while still working on older ones. Anything new must go through the generic `Apple80211Set(handle, selector, buf, len)` with a selector number that is not in any shippable header — so it cannot be written blind and cannot be regression-tested here.

## What the tool does instead: a five-rung ladder

`wifi monitor -w CAP [-M SEC]` measures the preconditions rather than assuming them:

```text
privilege    no       euid 504: /dev/bpf* is crw------- root:wheel
bpf          no       no /dev/bpfN openable: Permission denied
media        yes      802.11, 2 media entries advertised (none is monitor)
apple80211   yes      Apple80211Set present; 4 of the named monitor helpers are gone
monitor-mode unknown  needs a private Apple80211Set selector not in any header
capture not attempted: the rungs above are the reason
```

`-J` emits the same five rungs as JSON schema 2 with an `ok` of `true`/`false`/`null` and a `why` per rung. When every rung is present it captures through BPF, writes a pcap with the DLT the interface *actually* reports, and raises `MONITOR-DLT` when that DLT is not 127 because a non-monitor interface delivers Ethernet frames, not 802.11.

```mermaid
flowchart TD
    A[wifi monitor -w CAP] --> B[privilege: euid 0?]
    B -->|no| Z[report, capture nothing]
    B -->|yes| C[bpf: /dev/bpfN opens?]
    C -->|no| Z
    C -->|yes| D[media: is IF 802.11?]
    D --> E[apple80211: Set present,<br/>named monitor helpers?]
    E --> F[monitor-mode: private selector]
    F -->|unknown| G[capture only if DLT 127 arrives]
    G -->|DLT != 127| H[MONITOR-DLT warning]
    G -->|DLT 127| I[pcap for wifi ap / survey -r]
```

## The path that works today without any private API

Put the radio in monitor mode with whatever tool still does it (a vendor utility, or an older macOS), then hand the capture to this tree: `wifi ap -r CAP` and `wifi survey -r CAP` already parse DLT 127 radiotap, and `sniff` can drive `/dev/bpf` as root. That is the honest, testable route; `wifi monitor` exists so nobody has to guess why the other one is unavailable.
