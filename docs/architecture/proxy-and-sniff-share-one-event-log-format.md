---
title: "`proxy`, `sniff`, `dnsq` and `sntp` share one event log format"
kind: "architecture"
summary: "`proxy` relays TCP and UDP with session accounting, `sniff` captures/decodes/writes pcap and reads payloads, `dnsq` and `sntp` resolve names and time with their own wire parsers — all four emit one text-or-JSON event format from `netlog.h`."
tags: [proxy, sniff, dnsq, sntp, ntp, udp, pcap, logging]
created: "2026-12-13T02:24:39.429Z"
updated: "2026-12-13T04:26:08.086Z"
---
`proxy` forwards TCP and UDP and records every connection; `sniff` captures, decodes and writes packets and reads inside payloads; `dnsq` and `sntp` ask a nameserver and a time server a question. All four emit the same event format from `src/include/netlog.h`, so their logs read alike and merge by timestamp.

## The pieces

```mermaid
flowchart LR
    C[client] -->|connect / datagram| P["proxy<br/>TCP: fork per conn<br/>UDP: session per client<br/>-u: req, Host, status"]
    P -->|relay| U[upstream]
    P -.->|one line per event| L["netlog<br/>text or JSON<br/>file · stdout · syslog"]
    N["sniff<br/>/dev/bpf* or AF_PACKET"] -.->|one line per packet| L
    N -->|-w| F[(pcap)]
    F -->|-r| N
    D["dnsq<br/>own wire parser"] -->|UDP, TCP on TC| S[(nameserver)]
    T["sntp<br/>48-byte client mode"] -->|UDP/123| K[(time server)]
    D -.->|answer per record| L
    T -.->|offset, delay, jitter| L
```

- **`proxy`** — TCP: listener, fork per connection unless `-s`, `poll` relay, half-close propagated, idle timeout, concurrency cap. UDP (`-U`): one connected upstream socket per client in a session table, same idle timeout, LRU eviction, per-session byte counts. `-u` records the first line of each direction and any `Host:` header.
- **`sniff`** — BPF on Darwin (BIOCSBLEN before BIOCSETIF, BIOCIMMEDIATE), `AF_PACKET` on Linux (with `PACKET_IGNORE_OUTGOING`, else loopback doubles every frame). Ethernet/VLAN, IPv4, IPv6, TCP+flags, UDP, ICMP, ARP, then DNS names and HTTP start lines from the payload.
- **`dnsq`** — hand-built queries, hand-parsed replies including compression pointers; A, AAAA, MX, TXT, SRV, PTR, CNAME, NS, SOA; UDP then TCP on the TC bit.
- **`sntp`** — a 48-byte client-mode request, offset/delay from the four timestamps, jitter across `-c` samples. Validates mode 4, stratum 1..15, a set transmit stamp, and that the originate field echoes what was sent. Handles the 1900 epoch and the 2036 era rollover.
- **`netlog.h`** — header-only formatter, `gmtime` so the trailing `Z` is true.

## What it looks like

```text
2026-12-13T04:17:30.391885Z udp_open  client=127.0.0.1:63034 dst=time.apple.com:123
2026-12-13T04:17:33.411821Z udp_close client=127.0.0.1:63034 bytes_in=48 bytes_out=48 ms=3020 reason=idle
2026-12-13T04:17:10.467891Z sample    server=time.apple.com offset_ms=+0.636 delay_ms=+16.015 stratum=1 refid=80.84.80.115
2026-12-13T04:15:46.989319Z summary   server=time.apple.com samples=3 failures=0 jitter_ms=+0.979 mean_offset_ms=+0.109
2026-12-13T03:18:44.495121Z answer    name=example.com type=A ttl=600 value=172.66.147.243
```

## Decisions worth keeping

- **Nothing here uses the libc resolver or `getaddrinfo`.** `dnsq` builds its own packets; `sntp` builds its own too. That is what makes `-s 127.0.0.1:PORT` and `-p PORT` mean exactly the server named, which in turn is what makes these applets testable without a network.
- **A reply has to prove it answers your question.** `dnsq` checks the transaction id and `sntp` checks the originate timestamp, so an off-path spoofer that guesses a port still fails. Both report rather than trust: Kiss-o'-Death and NXDOMAIN are logged as errors.
- **Report, do not act.** `sntp` never sets the clock and `dnsq` never rewrites anything. A tool that reports can be run unprivileged and in a test; a tool that acts needs a policy.
- **No reassembly, anywhere.** Byte-exact relay, segment-accurate capture.
- **Filters are userland** — no BPF compilation, no libpcap.
- **No TLS in `proxy`.** Layer `catch` or stunnel in front.
