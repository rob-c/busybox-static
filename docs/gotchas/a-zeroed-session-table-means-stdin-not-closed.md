---
title: "A zeroed session table means stdin, not closed"
kind: "gotcha"
summary: "A static session array zero-initialised leaves fd 0 (stdin) looking live, so every slot expires instantly and the log gets one phantom close per slot; initialise fds to -1 and treat an unset timestamp as empty too."
tags: [proxy, udp, session-table, sentinel, logging]
created: "2026-12-13T03:35:33.345Z"
updated: "2026-12-13T03:35:33.345Z"
---
In a session table, a zeroed file descriptor is **stdin**, not "closed". `struct usess { int fd; ... }` zero-initialised makes all 256 slots look live on fd 0, so the proxy logged 256 phantom `udp_close` lines with an absurd duration before the first datagram arrived — and closed stdin 256 times on the way.

## What happened

`proxy -U` keeps one connected upstream socket per client in a static array. The array starts as zeros. The expiry check is `if (opt_idle && now - u->last_ms > idle)` with `last_ms == 0`, which is true immediately, and the "is this slot in use" test is `if (u->fd < 0) continue` — false for `fd == 0`. So every slot was treated as an open session that had been idle since the epoch.

```text
2026-12-13T03:18:53.481642Z udp_close client= dst=192.168.1.1:53 bytes_in=0 bytes_out=0 ms=387807891 reason=idle
… 255 more of the same, all within one millisecond …
2026-12-13T03:18:54.130208Z udp_open client=127.0.0.1:53354 dst=192.168.1.1:53
```

## The fix, and the general rule

Initialise the array before the loop:

```c
for (i = 0; i < UDP_MAXSESS; i++)
    usessions[i].fd = -1;
```

The rule worth keeping: a sentinel must be a value the OS cannot hand you. `-1` works because `open()` and `socket()` never return it; `0` does not, and neither does an unset `last_ms`, which also reads as a plausible timestamp. Anything that means "empty" needs both halves set — fd *and* the clock.

## Why it was invisible until the tool ran

Nothing in a unit-style test would show it: the first datagram still opened a fresh session on a free slot and still relayed (DNS resolved through the proxy on the very first try). The defect only shows in the *log*, which is the thing the feature exists to produce — 256 lines of noise ahead of the real one. That is the argument for running the applet against its own log rather than only asserting its exit status.
