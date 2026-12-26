---
title: "Live Wi-Fi debugging on Darwin with no `airport`: link, selftest, watch"
kind: "architecture"
summary: "Use `wifi link`, `wifi selftest` and `wifi watch` for live radio facts on macOS: dlopen'd Apple80211 selectors, per-field UNKNOWN reasons, and a roam counter."
tags: [wifi, darwin, apple80211, roam, rssi, selftest, getopt32]
created: "2026-12-20T18:31:43.899Z"
updated: "2026-12-20T18:31:43.899Z"
---
`wifi link`, `wifi selftest` and `wifi watch` answer "what is my radio doing right now" on macOS with no `airport` binary, no root and no linked framework — and every unreadable field carries the exact reason and Apple80211 selector return code instead of a plausible-looking zero. Three verbs, one JSON schema (2), same keys on Linux, where RSSI and noise come from `/proc/net/wireless`.

## What each verb gives you

- **`wifi link [-i IF]`**: layer 0 `SIOCGIFMEDIA` (802.11? up?), layer 1 `SCDynamicStore` `State:/Network/Interface/<if>/AirPort` (SSID, BSSID, channel as `CFData`/`CFNumber`), layer 2 `Apple80211Get` selectors 12 (RSSI), 13 (noise), 7 (rate), 5 (power), 2 (ap mode), then IPv4 (`getifaddrs`), gateway (`g4_route_gateway`) and the first resolver. Findings: `LINK-RSSI-WEAK` (< -75 dBm), `LINK-NO-ADDRESS` (associated, no IPv4), `LINK-UNASSOCIATED`, `LINK-NO-SOURCE`.
- **`wifi selftest [-i IF]`**: prints `sel N name rc=... len=... bytes...` for selectors 1..32 plus `opened`/`bound_rc`. This is the answer to private-API drift: the numbers are discovered, not guessed, and when `bound_rc != 0` the tool says the binding was refused (one rc for all 32) instead of reporting 32 failures.
- **`wifi watch -M SEC -T MS`**: samples the link and calls a BSSID change a **roam**. Prints each transition with elapsed seconds, then `samples / roams / rssi min,mean,max / weak_samples`. Findings `WATCH-ROAM` and `WATCH-WEAK`.

## Correctness details that matter

- An idle radio reports `SSID` as one `0x00` byte and `BSSID` as `02:00:00:00:00:00`. Both are placeholders: the SSID branch requires `CFDataGetLength > 1`, the BSSID prints `--:--:--:--:--:--`, and association is only claimed when the SSID is real.
- `Apple80211Get` leaves `*len` untouched when it fails; printing the caller's buffer size as `len=256` invented evidence. A failed selector prints `len=-` and JSON emits `"len":null`.
- The failed-selector return code is reported per selector, and `bind_rc` separately: `{"bind_rc":-1,"apple80211":[{"selector":12,"rc":-1},...]}`.
- A resolver line keeps its newline; it is trimmed before it reaches JSON.

```mermaid
flowchart TD
    A[wifi link] --> B[SIOCGIFMEDIA<br/>802.11? up?]
    A --> C[SCDynamicStore AirPort<br/>SSID/BSSID/channel CFData]
    A --> D[Apple80211Get 12/13/7/5/2<br/>probed, rc per selector]
    A --> E[getifaddrs + route + resolv.conf<br/>IPv4/gateway/DNS]
    B --> F[verdict + findings]
    C --> F
    D --> F
    E --> F
    F --> G[text / JSON schema 2]
    H[wifi selftest] --> I[selector sweep 1..32<br/>rc/len/bytes + bind_rc]
    J[wifi watch -M -T] --> K[BSSID change = roam<br/>RSSI min/mean/max]
    I --> G
    K --> G
```

## The getopt trap that silently shifted every argument

`-I` (inject) is `No_argument` in `wifi_longopts`, but the short string said `"…C:I:M:T:"`. getopt32 consumes one vararg per **argument** option, so the stray colon shifted every later string option by one: `-M 3` landed in `interval_s` and `-T` was dropped, so `wifi watch -M 3 -T 1000` printed `for 10s every 3ms`. The fix is `"…C:IM:T:"`. Any time a new option is added to this applet, the count of argument options in the short string must equal the number of pointers passed after `wifi_longopts` — the two are counted separately by the compiler and never checked.

## Testing without a radio

The suite asserts the degenerate case a CI Mac always has: `wifi link` prints media type, `ipv4 none|<addr>`, `ssid` null, `bind_rc`, and selector 12 present in JSON; `wifi selftest` emits exactly 32 `sel` lines and `len=  -` for a failed one; `wifi watch -M 1 -T 200` reports `for 1s every 200ms`, a sample count ≥ 1, and `roams`; `wifi watch -M abc` exits 2. `tests/wifi.sh` is 84 checks (was 64).
