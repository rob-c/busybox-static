---
title: "Counter-measures for redteam's CTR-*, EXP-UNIX-* and HARDEN-* families"
kind: "architecture"
summary: "redteam's CTR-*, EXP-UNIX-* and HARDEN-* families each got a blueteam control reading the same kernel surface; counters must emit a PASS/UNKNOWN line when the condition is absent, and their platform blocks must guard data as well as code."
tags: [blueteam, redteam, containers, unix-sockets, hardening, countermeasures]
created: "2026-12-19T03:09:51.955Z"
updated: "2026-12-19T03:09:51.955Z"
---
When `redteam` grew container-isolation checks (`CTR-*`), unix-socket targets (`EXP-UNIX-*`) and 43 `HARDEN-*` hardening findings, `blueteam` gained the defensive twin of each family. The pairing is the point: a redteam id names an attack condition, the blueteam control names the same condition as a promise, and both read the same kernel surface.

## The mirror pairs added this round

| redteam | blueteam |
|---|---|
| `CTR-PRIVILEGED`, `CTR-CAP-*` | `CTL-CTR-PRIVILEGED`, `CTL-CTR-CAP` (`CapEff` in `/proc/self/status`) |
| `CTR-SECCOMP-OFF` | `CTL-CTR-SECCOMP` (`Seccomp:` mode) |
| `CTR-MOUNT-*` | `CTL-CTR-MOUNT-SOCK`, `-HOSTPATH`, `-PROC` (`/proc/self/mountinfo`) |
| `CTR-PID1-ENVIRON`, `CTR-DEV-KMSG` | `CTL-CTR-PID1-ENV`, `CTL-CTR-DEV` |
| `EXP-UNIX-*` | `CTL-UNIX-SOCK`, `CTL-UNIX-SOCK-OPEN` (world-writable sockets; connect proven under `-p`) |
| `HARDEN-SIP|GATEKEEPER|TCC-*` | `CTL-SIP`, `CTL-GATEKEEPER`, `CTL-TCC` (+ FileVault, firewall) |
| `HARDEN-{HOSTS,RESOLV,LOGROTATE,MODPROBE,POLKIT-*,APT-HOOK,GITCONFIG,PAM-DIR,PROFILED,ROOT-KEYS,SSH-CONFIG,PERIODIC}` | the matching `CTL-*-PERMS` / `-WRITABLE` / `-KEYS` controls |

## Two rules that made the counters work

- **A control must report even when nothing is wrong.** `CTL-ROOT-KEYS` originally added a finding only for a bad key, so on a host with no root keys the id never appeared and the "did we check it?" question was unanswerable. Every counter now emits a PASS/UNKNOWN line in the empty case — an absent line is not evidence.
- **The container block is `#if defined(__linux__)` and the platform block is `#if defined(__APPLE__)`.** Both compile-guard their *data* as well as their code, or the Windows build fails on unused tables and the Linux build fails on shadowed `struct stat`.

```mermaid
flowchart LR
    A["redteam CTR-*<br/>EXP-UNIX-*<br/>HARDEN-*"] -->|"same kernel surface"| B["blueteam CTL-CTR-*<br/>CTL-UNIX-SOCK*<br/>CTL-*-PERMS"]
    B --> C{"state"}
    C -->|PASS| D["the attack condition is absent"]
    C -->|FAIL| E["fix + mirrors= names the redteam id it answers"]
```

`blueteam audit --only containers,unixsock -p` is the direct counter-run to a redteam container sweep; `--only platform -p` covers the macOS protections (SIP, Gatekeeper, FileVault, firewall, TCC) that a Mac's own `HARDEN-SIP`/`HARDEN-GATEKEEPER` findings point at.
