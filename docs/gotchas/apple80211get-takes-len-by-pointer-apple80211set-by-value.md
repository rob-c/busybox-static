---
title: "Apple80211Set takes len by value and Get by pointer; an unbound handle says -3900 for everything"
kind: "gotcha"
summary: "`Apple80211Set` takes its length by value while `Get` takes a pointer, Get leaves len untouched on failure, and an unbound handle returns -3900 for everything — read before writing and journal every write."
tags: [darwin, apple80211, wifi, private-api, monitor-mode, gotcha]
created: "2026-12-20T22:00:26.316Z"
updated: "2026-12-20T22:00:26.316Z"
---
`Apple80211Get` takes `unsigned *len` and `Apple80211Set` takes `unsigned len` by value, `Get` leaves the length untouched when it fails, and an unbound handle makes every selector return the same `-3900`. Those three facts are behind almost every "the private Wi-Fi API does not work" report; the internal wrapper at `../DarwinWiFiSWrapper.md` (outside this tree, never shipped) is built around them.

## Measured on macOS 27.2.1

```text
Apple80211Open                          rc=0
Apple80211BindToInterface("en0")        rc=-1        (unprivileged, radio idle)
Apple80211Get(handle, 999, buf, &len)   rc=-3900  len=4      (len left at the caller's value)
Apple80211Set(handle, 999, buf, 4)      rc=-3900             (4-arg form accepted, no crash)
```

`Apple80211SetMonitorMode`, `Apple80211Sniff`, `Apple80211SetChannel`, `Apple80211VirtualInterfaceCreate`, `GetSSID`/`GetRSSI`/`GetNoise`/`GetRate`/`GetBSSID` are all **absent** (`dlsym` → NULL); `Open`, `Close`, `BindToInterface`, `Get`, `Set`, `GetPower`, `SetPower`, `Scan`, `StartMonitoringEvent` resolve. The on-disk binary is a dyld-cache stub, so `nm -gU` reports zero symbols while `dlsym` finds them — never answer "is it there?" by inspecting the file.

## The protocol that keeps a bad write recoverable

- Read before writing: `Get(sel, before, &blen)`; if it fails, refuse to write, because an unreadable selector cannot be restored.
- Treat the returned bytes and length as the *shape*: 4 = `int32_t`, 6 = MAC, ≤32 = SSID; 8 bytes decoding as a CF object means the selector is object-valued and must not be written with a byte buffer.
- Write the same shape, `Set(sel, want, wlen)` with `wlen` by value; a non-zero rc means nothing changed.
- Read back and diff. A 0 return with an unchanged value is the driver ignoring the write, not a success.
- Journal `(timestamp, iface, selector, before, after)` before the next write, one selector at a time, so `restore` can replay the previous values newest-first.
- Discover selector numbers with a **read-only** `Get` sweep over 1..64 and the buffer poisoned with `0xcc`, so "wrote nothing" is visible; never sweep `Set` — a wrong write can drop the link, change channel or power the radio down and you will not learn which.
- Preconditions in order: root, the interface really is 802.11 (`SIOCGIFMEDIA` → `IFM_IEEE80211`), radio powered, `BindToInterface` returns 0 (an *idle* radio can refuse even as root), not sandboxed.

```mermaid
flowchart TD
    A[root + 802.11 iface] --> B[Open]
    B --> C{BindToInterface == 0}
    C -->|no| Z[every selector returns the same code:<br/>print it once and stop]
    C -->|yes| D[Get sel -> before, blen]
    D -->|fails| Z
    D -->|ok| E[build same shape, Set by value]
    E --> F{rc == 0}
    F -->|no| Z
    F -->|yes| G[Get again and diff]
    G -->|unchanged| H[driver ignored it: a finding]
    G -->|changed| I[journal before/after, one at a time]
```

Anything a wrapper claims is only credible against an outside oracle: `busybox wifi selftest` for the same sweep, `wifi link` for the resulting association/RSSI/channel, and `wifi monitor -w CAP` + `BIOCAPDLT`/DLT 127 to prove a monitor-mode write actually produced 802.11 frames rather than Ethernet ones.
