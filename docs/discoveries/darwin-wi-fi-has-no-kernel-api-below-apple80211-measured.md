---
title: "Darwin has no kernel Wi-Fi API below Apple80211 — measured layer by layer"
kind: "discovery"
summary: "SIOCGIFMEDIA and the dynamic store work unprivileged, Apple80211Get returns -3900 unassociated, /dev/bpf is root-only, and CFSTR() drags CoreFoundation onto the link line."
tags: [darwin, wifi, apple80211, iokit, bpf, ioctl, scdynamicstore, cfstring]
created: "2026-12-20T15:45:37.116Z"
updated: "2026-12-20T15:46:14.889Z"
---
A static binary on Darwin can learn that an interface is 802.11 and whether it is up with plain socket ioctls, but every Wi-Fi-specific fact (SSID, BSSID, channel, RSSI, noise, rate, scan results, monitor mode) comes from `Apple80211.framework` — the private shim over an IOKit user client that `airport` itself used. There is no public kext ABI to call: `/dev/bpf*` gives frames but is `crw-------` root-only, and DriverKit has no Wi-Fi family.

## Measured on macOS 27.2.1, en0 = Wi-Fi, unassociated

| Call | Privilege | Result |
|---|---|---|
| `ioctl(SIOCGIFMEDIA)` with `ifmr.ifm_ulist`/`ifm_count` set | none | `current=0x00000080` (`IFM_IEEE80211`), `status=0x3`, `nmedia=2` |
| `ioctl(SIOCGIFXMEDIA)` | none | `errno=102` (ENOTSUP) — do not use it for band/width |
| `SCDynamicStoreCopyValue("State:/Network/Interface/en0/AirPort")` | none | dictionary of 18 keys: `SSID` = `CFData` 1 byte `00`, `BSSID` = `CFData` 6 bytes `02 00 00 00 00 00`, `ProfileID`, driver flags |
| `SCDynamicStoreCopyValue("State:/Network/Global/IPv4")` | none | `PrimaryInterface=en0`, `Router=192.168.1.1` |
| `dlopen` + `dlsym` on `.../PrivateFrameworks/Apple80211.framework/Apple80211` | none | `Open`, `Close`, `BindToInterface`, `GetPower`, `SetPower`, `Get`, `Set`, `Scan`, `StartMonitoringEvent` present; **no** `GetChannel`/`GetRSSI`/`GetNoise`/`GetRate`/`GetSSID`/`GetBSSID` |
| `Apple80211Open` | none | rc=0 |
| `Apple80211BindToInterface(handle, CFString "en0")` | none | rc=-1 |
| `Apple80211Get(handle, sel, buf, &len)` for sel 1..32 | none | rc=**-3900**, len=0, for every selector |
| `IOServiceMatching("IO80211Interface")` + `IORegistryEntryCreateCFProperties` | none | service matched, **zero properties** |
| `open("/dev/bpf0")` + `BIOCGBLEN` | **root** | `errno=13` EACCES unprivileged |

Three traps in getting those numbers at all: `ifm_ulist` is a **caller-supplied buffer**, so reading it without allocating and setting `ifm_count` segfaults; the on-disk `Apple80211` binary is a dyld-cache stub, so `nm -gU` reports zero symbols while `dlopen`/`dlsym` find them; and **`CFSTR("literal")` puts CoreFoundation on the link line** — it compiles to `___CFConstantStringClassReference`, so a "framework-free" helper that uses it fails to link with `Undefined symbols ... ___CFConstantStringClassReference`. Create every CFString at runtime instead (`CFStringCreateWithCString`, which is what `bb_cfstr()` in `src/include/darwin_lazy.h` does), and the same program links with no `-framework` flags at all.

```mermaid
flowchart TD
    P[plain C process] -->|SIOCGIFMEDIA| K1[kernel: 802.11 type, up/down]
    P -->|SIOCGIFXMEDIA| X[ENOTSUP on 27.2.1]
    P -->|SCDynamicStoreCopyValue| C[configd: AirPort dict<br/>SSID/BSSID placeholder when unassociated]
    P -->|dlopen Apple80211| A[Apple80211Get/Set/Scan<br/>rc -3900 when unassociated]
    P -->|IOServiceMatching| I[IO80211Interface<br/>no properties]
    P -->|open /dev/bpfN| B[root only: frames]
    A --> U[IOKit user client to the driver]
```

## How to tell "not associated" from "redacted"

Both look identical: `SSID` of one `0x00` byte, an all-zero-plus-`02` BSSID, and `-3900` from every getter. The only reliable discriminator is an outside opinion — `networksetup -getairportnetwork en0` prints `You are not associated with an AirPort network.` when the radio is idle; run that first, and only treat the SSID as meaningful when it names a network. Any non-zero `Apple80211Get` return must become `UNKNOWN` with the rc in the evidence, never a zero-valued fact.

## A `wifi link` Darwin path that links and runs

Layers 0 and 1 together, all CoreFoundation symbols resolved with `dlsym` (no `-framework` flags), produce the honest three-way verdict on this machine:

```text
rc=1 iface=en0 wifi=1 up=1 assoc=0
verdict unknown "the radio is up but not associated (or this process may not see the SSID)"
```

`rc=0` is associated (SSID/BSSID/channel filled), `rc=1` is "the interface answered but the association did not", `rc=-1` is "no layer answered". The SSID branch must require `CFDataGetLength(ssid) > 1` — a 1-byte SSID is the placeholder, never a real one-byte network.

## Where this belongs in the tree

- Read layer 0 in `src/miscutils/wifi.c` directly (no framework).
- Add `SCDynamicStoreCreate`/`SCDynamicStoreCopyValue` and the `Apple80211*` symbols to `src/include/darwin_lazy.h`, which today wraps CoreFoundation and IOKit types only; use `bb_cfstr()` rather than `CFSTR()`.
- Report monitor mode and injection as `UNKNOWN` with the failing selector and rc on Darwin; `wifi frame --inject` already restricts transmission to Linux.
- A test needs no radio: unprivileged and unassociated, `wifi link` must print `UNKNOWN "not associated (or not authorised to see the SSID)"`, and that assertion holds on any Mac in CI.
