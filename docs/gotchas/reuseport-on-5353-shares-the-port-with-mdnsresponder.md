---
title: "REUSEPORT on port 5353 hands your mDNS replies to mDNSResponder"
kind: "gotcha"
summary: "Binding UDP 5353 with SO_REUSEPORT on macOS shares the port with mDNSResponder, whose 4-tuple hash swallows the unicast replies; bind with REUSEADDR only and fall back to an ephemeral port (RFC 6762 legacy query)."
tags: [mdns, macos, reuseport, udp, 5353, dns]
created: "2026-12-15T00:56:10.005Z"
updated: "2026-12-15T00:56:10.005Z"
---
A multicast-DNS client must not bind UDP 5353 with SO_REUSEPORT on macOS: mDNSResponder holds that port, REUSEPORT makes the bind "succeed", and the kernel's 4-tuple hash then delivers unicast replies to the daemon instead of the probe. The client sees nothing, forever, with no error. Bind 5353 with REUSEADDR only — if a responder owns the port, that bind fails with EADDRINUSE and the client falls back to an ephemeral source port.

## What happens

The first `mdns` implementation set SO_REUSEADDR plus SO_REUSEPORT and bound :5353. On macOS the bind succeeded (shared with mDNSResponder), the scripted responder's byte-perfect PTR reply arrived at 127.0.0.1:5353, and the kernel's REUSEPORT hash picked mDNSResponder's socket to deliver it. The client retransmitted, printed "no answers", and exited — while a directed probe that never shares the port works fine, which is the diagnostic fingerprint: silent loss that follows the port, not the peer.

## What to do

Drop SO_REUSEPORT for the 5353 bind. On failure, bind an ephemeral port and warn once: a query from a non-5353 source is a legacy query under RFC 6762 §6.7, and with the QU (unicast-response) bit set in QCLASS the answers still come back unicast to the ephemeral port — unique, uncontended, and testable.

```text
REUSEPORT on 5353:
  responder reply -> 127.0.0.1:5353 -> [kernel REUSEPORT hash] -> mDNSResponder (eaten)

REUSEADDR only, fallback:
  bind(:5353) -> EADDRINUSE -> warn -> bind(ephemeral)
  responder reply -> 127.0.0.1:ephemeral -> our socket (unique)
```
