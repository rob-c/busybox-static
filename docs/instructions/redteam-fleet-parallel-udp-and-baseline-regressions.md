---
title: "redteam: parallel fleet scans, UDP probes, baseline regressions, check expansion"
kind: "instruction"
summary: "`-j` now runs N remote scans at once, `-P udp:PORT=kind` probes DNS/SNMP/NTP and parses the reply, `-Q` reports `BASELINE-WORSE`, and `-l -i ID` prints a check's resolved matchers."
tags: [redteam, fleet, parallel, udp, baseline, pack-authoring]
created: "2026-12-19T02:40:39.414Z"
updated: "2026-12-19T02:40:39.414Z"
---
`redteam` now scans a fleet of hosts at once, probes UDP services with the payload their own protocol expects, notices when a finding has got *worse* since the last run, and can explain a single pack check without running it.

```mermaid
flowchart LR
  T["--targets FILE<br/>exec: / ssh: lines"] -->|"-j N"| W["N remote commands<br/>running at once"]
  W --> M["merge in target order"]
  P["-P udp:53= dns"] --> U["rt_udp_probe<br/>dns / snmp / ntp / raw"]
  U --> R["NET-DNS-OPEN-RESOLVER<br/>NET-SNMP-PUBLIC / NET-UDP-OPEN"]
  Q["-Q baseline.json"] --> W2["BASELINE-WORSE<br/>sev or state went up"]
  L["-l -i ID"] --> E["the check, matcher by matcher"]
```

## A fleet in one command

`-j N` now applies to remote targets as well as to port connects. Each remote command writes its NDJSON to a temporary file, and the merge happens **in target order**, so the report does not depend on which host answered first.

```
$ time busybox redteam all --targets hosts.txt            # 3 hosts, 1 s each
3 REMOTE-DONE … 4 s
$ time busybox redteam all --targets hosts.txt -j 3
3 REMOTE-DONE … 1 s
```

Each job has its own deadline (`--timeout` × 4 + 5 s), gets `SIGKILL` on its process group when it overruns, and a host that returns nothing is still a `REMOTE-FAILED` finding. `-n` prints every command and starts none.

## UDP probing that says something

`-P` accepts `udp:53`, `udp:161`, `udp:123` — with the kind inferred from the port — or `udp:PORT=raw|dns|snmp|ntp`. The payload is the protocol's own request: a 29-byte recursive DNS query, a BER-built SNMPv2c GetRequest for `sysDescr.0` with community `public`, an NTP client packet, or a single byte for `raw`.

| finding | when |
|---|---|
| `NET-DNS-OPEN-RESOLVER` (HIGH) | DNS answered **with the RA bit set** — an amplifier and an egress-filter bypass |
| `NET-DNS-UDP` (MED) | DNS answered, recursion not offered |
| `NET-SNMP-PUBLIC` (HIGH) | SNMP answered to community `public` |
| `NET-SNMP-OPEN` (MED) | SNMP answered at all |
| `NET-UDP-OPEN` (MED) | any other UDP service answered |

A **silent** UDP port is not a finding, because silence proves nothing — the packet may have been dropped. Only an answer counts, and the answer is parsed, because "DNS replied" and "DNS will resolve anything you ask" are different sentences. A UDP-only `-P` list also stops the TCP sweep from expanding to its default port list.

## `BASELINE-WORSE`

The baseline now remembers severity *and* state per finding, so a re-audit catches the thing that moved up as well as the thing that is new:

```
sev=MED cat=baseline id=BASELINE-WORSE artifact=/etc/hosts
  evidence: HARDEN-HOSTS MED/CONFIRMED -> MED/PROVEN
  poc:      it was known and is now confirmed or proven: escalate it
```

## `-l -i ID` explains a check

```
$ busybox redteam -l -w acme.rule -i ACME-ONE -V p=/etc/x
check ACME-ONE
  title     a check
  category  config/test   severity HIGH
  tags      a,b
  platform  any
  source    /srv/packs/acme.rule
  needs-exec no
  when      exists @p@
  require   read @p@
  require   contains x
  prove     read @p@
  hint      do it
  maps      CWE-1 T1
  vars      p=/etc/x (@name@ is substituted at run time)
```

Which is what you want at 2 a.m. when a rule you just wrote does not fire: the expansion shows every matcher, in order, with the variables in play — no new flag, it is `-l` plus the `-i` selector that already existed.

## Two of the round's own bugs, both mine and both caught before the patch

- The SNMP request was hand-counted BER and was **41 bytes with a 40-byte length and a wrong sequence length** — a device would have dropped it silently and the probe would have looked like a closed port. It is now built from the inside out, with each length computed from what was written.
- The first UDP test used port 48053 and expected the DNS path; the kind is inferred from the port, so it correctly ran `raw`. The grammar `udp:PORT=dns` exists for exactly that case, and the test now uses it.

Tests: 286 checks on macOS, 285 on Linux (one skip without `jq`), green under ASan+UBSan.
