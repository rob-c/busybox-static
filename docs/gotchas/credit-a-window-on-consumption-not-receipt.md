---
title: "Credit a window when the data is consumed, not when it arrives"
kind: "gotcha"
summary: "srv_unacked counted channel data on insert but was paid out as WINDOW_ADJUST on flush — the server credited 2 MB for 64 KB consumed, then killed the compliant client for using the credit it granted."
tags: [flow-control, window, ssh, rfc-4254, backpressure, accounting, race]
created: "2026-12-14T19:58:56.219Z"
updated: "2026-12-14T19:58:56.219Z"
---
A flow-control window must be credited when data is CONSUMED, never when it is received. If the counter that drives the adjust accumulates on receipt, the first adjust after a backlog hands the peer credit for bytes still sitting in your own queue — and the peer then legally sends past the window you enforce, so your own enforcement kills a compliant peer.

## The bug, measured

The sshd receive window (src/networking/ssh.c): `srv_queue_data` inserts channel data into a queue bounded by `SRV_RWIN` (2 MB) and did `srv_unacked += dn` on every insert. `srv_flush_in` writes the queue into the child's stdin pipe and, on any successful write, sent a `WINDOW_ADJUST` of the whole accumulated `srv_unacked` once it crossed 1 MB. The account walked like this:

```text
client pipes 7 MB into a session running 'sleep 3; cat'
t=0..3s   child reads nothing
          client sends 2 MB (its full window) in ~1 KB packets
          queue: 1.94 MB   pipe: 64 KB   srv_unacked: 2 MB (counted on INSERT)
          first successful flush: 64 KB moves to the pipe
          srv_unacked = 2 MB >= 1 MB  ->  WINDOW_ADJUST 2 MB SENT
                                          for 64 KB consumed!
t>3s     cat starts; client (legally) has 2 MB of window again, pushes 2 MB
          queue: 1.94 + 2 MB  ->  crosses SRV_RWIN
          die: "client exceeded the channel window"  -- the server's own lie
```

RFC 4254 5.2 is exact about this: the window is "the number of bytes ... that may be sent ... without further adjustment", and the receiver adjusts as it makes buffer space — consumption, not arrival.

## Why four darwin rounds never saw it

The over-credit creates a race between the peer's refill rate and the drain rate behind the queue. On darwin the client sent 32 KB packets, and each insert triggered an opportunistic flush that kept the queue under 2 MB even while over-credited. In the linux container the same client read its stdin pipe in ~1 KB drips and the queue crossed the bound — about half the suite runs, and never once standalone (the standalone rig's timing always lost the race). The trace that caught it: the suite flaked, the same case passed standalone, so the server got `-v` and the log showed the 2 MB adjust after a 64 KB flush.

## The rule, generalized

For any credit-based window (SSH channels, TCP, HTTP/2 flow control, CoAP congestion, your own queue bounds): the counter that unlocks more peer credit increments in the code path that FREES the resource (bytes handed to the consumer, buffers returned, slots released) — not in the path that claims it. If a single counter serves both "received" and "freed", it is two counters wearing one name, and the first backlog converts the difference into a protocol lie that your own enforcement punishes the peer for.

And its testing twin: a bug that only loses a race will pass on fast machines and flake on slow ones. When a case is flaky in-suite but passes standalone, do not average the flakes — get the trace from inside the suite run. The suite's own environment (server restarts, prior sessions, packet pacing) is the third variable that standalone reproduction strips out.
