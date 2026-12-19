---
title: "The \"missing\" network tools are mostly unbuilt, not unwritten"
kind: "discovery"
summary: "Traceroute, arping, and arp look missing but sit compiled-out in src/networking/Config.in — diff Config.in against busybox --list before building anything \"new\"; the IR gap list is an enable job plus a few modes on existing applets."
tags: [inventory, config-in, traceroute, arping, arp, incident-response, gap-analysis, applets]
created: "2026-12-14T22:10:14.735Z"
updated: "2026-12-14T22:10:14.735Z"
---
Before building any "missing" network tool for this fork, diff `src/networking/Config.in` against `./dist/<target>/bin/busybox --list`: several applets admins ask for are already written upstream and merely compiled out. This run's IR gap analysis found that the top three asks — traceroute, arping, and the arp cache dump — are all sitting unbuilt in the tree (`config TRACEROUTE`, `config ARPING`, `config ARP` exist in `src/networking/Config.in`; the applet names never appear in `--list`). The same goes for `ether-wake`, `nameif`, and the `ip neigh`/`ip link`/`ip route` subcommand features. The quick inventory method: `grep -oE '^config [A-Z0-9_]+' src/networking/Config.in`, lowercase each name, and check it against `$BB --list` — anything in the first list and not the second is an enable-and-verify job, not a from-scratch build.

## What the fork already covers (verified on the binary, not assumed)

`dig` (query types soa/ns/a/aaaa/cname/mx/txt/ptr/srv/any, stub resolution), `pscan` (port ranges, no banners), `lsof`, `netstat -p`, an `openssl` shim backed by Mbed TLS (`rand`, `dgst`, `enc`, `x509 -text/-subject/-issuer/-dates`, `s_client -connect H:P [-servername]`), `ssl_client`/`ssl_server`, `curl` with `-w` timing variables (`%{time_*}`), `ping`/`ping6`, `nslookup`, `whois`, `sniff` (BPF capture, `-H/-p/-P/-m` filters, `-x/-A`, pcap `-w/-r`, DNS question and HTTP start-line decoding), `telnetd`, `inetd`, and the hardened ssh/sshd suite. Check this list first — the concurrent sessions add applets faster than docs age, so re-verify on the binary before claiming a gap.

```mermaid
flowchart TD
    A["admin asks for tool X"] --> B{"in $BB --list?"}
    B -- yes --> C["covered: verify flags, done"]
    B -- no --> D{"config X in src/networking/Config.in?"}
    D -- yes --> E["ENABLE in build.sh config list,\nrebuild, port-verify on darwin"]
    D -- no --> F{"extends existing machinery?"}
    F -- "sniff / dnsq / ssl stack" --> G["build as a MODE of the existing\napplet, not a new applet"]
    F -- genuinely new --> H["new applet: bring upstream\ncode if busybox has it"]
```

## The prioritized gap list this produced (2026-12-14 snapshot)

Tier 1: enable `traceroute`/`traceroute6`, `arping`, `arp`+`ip neigh`; build mtr-mode per-hop stats over the traceroute machinery; add iterative `dig +trace` (the current dig is stub-only). Tier 2: `sniff --follow-stream` (offline TCP reassembly) and `sniff --top` (top-talkers) — highest value per line over the existing parser; an iperf-class throughput pair; pscan banner-grab + host sweep; `ndp` for IPv6 L2 parity. Tier 3: mDNS/dns-sd probe, `ether-wake` (enable), LLDP reader via sniff, conntrack dump (Linux-only), and explicitly decline snmpwalk — BER/MIB-II is a large hostile-input parser surface the hardening rounds exist to eliminate. The full rationale lives in the CHANGELOG conversation of 2026-12-14; this doc exists so the roadmap and the enable-not-build trap survive the session.

## Built (2026-12-15)

Every item above except snmpwalk (declined) and `ip neigh` (still bare) is
now in the binary: traceroute/traceroute6/arping/arp/ether-wake enabled
with per-target gating, `dig +trace` (nslookup.c, `-S` is traceroute's
mtr mode, `-B` is pscan's banner grab), `sniff -F/-T` plus LLDP decode,
and four new applets: `iperf`, `ndp`, `mdns`, `conntrack`. Hostile
coverage: `net-trace-hostile.py`, `net-mdns-hostile.py`, and the
functional `net-ir-tools.py`, all wired into `tests/net-tools.sh`.
What is NOT in this list is `ip neigh` — the fork's `ip` is still bare,
so ARP-table dumps go through the new `arp` applet on Linux.
