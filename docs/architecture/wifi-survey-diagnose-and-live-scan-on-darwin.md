---
title: "`wifi survey`, `diagnose` and `scan`: channel plan, dependency order, live BSS list"
kind: "architecture"
summary: "`wifi survey`, `wifi diagnose` and `wifi scan` add a channel plan, a dependency-ordered verdict and a live BSS list, each reporting refusals with the framework's own return code."
tags: [wifi, darwin, survey, diagnose, apple80211, channel-plan, json]
created: "2026-12-20T19:03:39.800Z"
updated: "2026-12-20T19:03:39.800Z"
---
Three new `wifi` verbs make the Darwin tool a channel-plan surveyor, a dependency-ordered diagnoser and a live BSS lister — all on the dlopen'd, symbol-probed frameworks from patch 0181, so a refused private call is reported with its return code rather than an empty list.

## The verbs

- **`wifi survey -r PCAP`** aggregates the beacons `wifi ap` already parses into a per-channel table (APs, best dBm, beacon count, SSIDs), the 2.4/5/6 GHz split, and `SURVEY-CHANNEL-PLAN` for APs off the 1/6/11 plan, `SURVEY-OPEN`, `SURVEY-EMPTY` (frames but no beacons = wrong channel). Needs no radio and no root — which is why it is the first thing to run when the question is "is this AP congested or is my laptop far".
- **`wifi diagnose`** runs media → association → address → lease → gateway ARP → DNS → portal in dependency order and prints one verdict. Every step is recorded as a finding, so `verdict` and the exit status follow the evidence. A failing step at position *n* explains every step after it.
- **`wifi scan`** calls `Apple80211Scan` through `bb_darwin_optional_sym()` — an optional symbol, never part of a group's required set — and prints `SCAN-REFUSED … rc=N` when the build or a sandbox declines, instead of "0 networks".

## Bugs found while verifying, all fixed

- **survey's JSON did not parse**: channel objects were emitted without their closing `}` (`{"channel":6,…},{"channel":36,…`). The suite now asserts the whole document with `json.load`, not a substring.
- **diagnose said `verdict ok` while a step said `bad`** because steps were printed but never recorded. `wifi_max()` only knows findings; each step is now one, and the exit code is 1 when any step is bad.
- **`CFArrayGetCount`/`CFArrayGetValueAtIndex` put CoreFoundation back on the link line** (`ld: symbol(s) not found … _CFArrayGetValueAtIndex`) because darwin_lazy's CF set did not include them. Both resolve as optional symbols now, and `otool -L` still lists only `/usr/lib/libSystem.B.dylib`.

```mermaid
flowchart TD
    A[wifi survey -r CAP] --> B[pcap walk -> ap_table]
    B --> C[per-channel rows + band split]
    C --> D[SURVEY-CHANNEL-PLAN / OPEN / EMPTY]
    E[wifi diagnose] --> F[media -> assoc -> address]
    F --> G[lease -> gateway ARP -> DNS -> portal]
    G --> H[each step is a finding -> verdict + exit code]
    I[wifi scan] --> J[bb_darwin_optional_sym Apple80211Scan]
    J -->|present| K[BSS list from CFArray of CFDictionary]
    J -->|absent or refused| L[SCAN-REFUSED rc=N]
```

## Build-state notes worth keeping

- A full build can fail on a *foreign* in-flight file while your own translation unit is clean: `make -C src O=<objdir> miscutils/<yours>.o` proves yours without linking the world.
- Two transient parallel-make races recur and clear on retry: `mv: rename applets/.usage.tmp …` and `fixdep: applets/.usage_pod.d: No such file or directory`.
- Patch numbering is shared: this session's two patches landed as **0187** and **0188** because other sessions took 0184–0186 while they were being written; renumber, never reorder.
- Test count for `tests/wifi.sh` is now **115 checks** (survey text/JSON/empty-capture, diagnose order/verdict/JSON, scan refusal/JSON).
