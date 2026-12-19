---
title: "`blueteam` is `redteam` inverted: same engine, `mirrors=` ids, UNKNOWN as a real state"
kind: "architecture"
summary: "`blueteam` reuses redteam's engine and output contract with inverted controls; keep `mirrors=` ids, treat UNKNOWN as a real state, and mind platform defaults (sudoers 0440, newuidmap caps, BSD setuid set)."
tags: [blueteam, redteam, security, mirror, baseline, controls]
created: "2026-12-18T22:10:13.543Z"
updated: "2026-12-18T22:10:13.543Z"
---
`blueteam` is `redteam` pointed the other way: same finding engine, same text/JSON/NDJSON shape, same exit-code contract, and every control carries the id of the red-team finding it answers (`mirrors=`). Keep that symmetry when editing either applet — it is the reason the two reports read as one document.

## The mirror contract

| redteam finding | blueteam control |
|---|---|
| `SUID-EXEC`, `SUID-UNKNOWN`, `SGID-PRIV` | `CTL-SUID`, `CTL-SGID`, `CTL-SUID-OWNER` |
| `CAP-FILE` | `CTL-CAPS` (newuidmap/newgidmap are the packaging baseline) |
| `SUDO-NOPASSWD`, `SUDOERS-WRITABLE` | `CTL-SUDO-NOPASSWD`, `CTL-SUDOERS-DIR` |
| `PASSWD-WRITABLE`, `SHADOW-READABLE` | `CTL-PERM-PASSWD`, `CTL-PERM-SHADOW` |
| `CRON-FILE-WRITABLE`, `UNIT-WRITABLE` | `CTL-CRON-DIR`, `CTL-UNIT-DIR` |
| `CONTAINER-SOCKET`, `DOCKER-TCP` | `CTL-DOCKER-SOCK`, `CTL-DOCKER-TCP` |
| `SSHD-*` | `CTL-SSH-*` |
| `KERNEL-USERNS`, `CORE-PATTERN-WRITABLE` | `CTL-USERNS`, `CTL-COREPATTERN`, `CTL-SUIDDUMP` |
| files `chains` writes (`/tmp/.x`, `/tmp/.s`, `/etc/sudoers.d/.x`) | `CTL-IOC-STAGE`, `CTL-IOC-SUIDSHELL`, `CTL-IOC-SUDOERS` |

```mermaid
flowchart LR
    R["redteam<br/>finding + poc"] -->|"mirrors= id"| B["blueteam<br/>control + fix"]
    B --> S{"state"}
    S -->|PASS| P["control satisfied"]
    S -->|FAIL| F["harden emits the fix"]
    S -->|DRIFT| D["verify vs baseline"]
    S -->|UNKNOWN| U["cannot evaluate<br/>(no root / no auditd / image)"]
    F --> O["-o fix.sh, reviewed then run"]
```

## Three rules that keep the output honest

- **`UNKNOWN` is a first-class state.** No auditd, `UsePAM` on macOS, no procfs in an image, `/etc/shadow` unreadable as a non-root user: each is `CTL_UNKNOWN` with the reason, never a silent pass and never a false failure.
- **A `--root` fixture is not the host.** Kernel sysctls, listeners and `-p` probes describe the running machine, so `mod_kernel` returns early under `--root` and the network module reports `UNKNOWN` when procfs is absent from the image.
- **A failure must not depend on the platform's default packaging.** `/etc/sudoers` is `0440` by design (mask `0026`, not `0077`); `newuidmap`/`newgidmap` carry `cap_setuid` everywhere; `login`, `ps`, `top`, `chage`, `traceroute` are expected setuid on macOS/BSD. Adding a name to the expected list is a policy statement, so pair it with a reason.

## Baseline format

`blueteam baseline -b FILE` writes TSV, boring on purpose so it diffs with `diff(1)`:

```
# blueteam-baseline 1 host=web01 platform=linux
f	/etc/passwd	0644:0:0:<sha256>
u	/usr/bin/sudo	4755:0:<sha256>
s	/proc/sys/kernel/randomize_va_space	2
l	22	listen
```

`verify` re-collects the same four families and reports `CTL-DRIFT-FILE`/`-SUID`/`-SYSCTL`/`-LISTEN` (changed or gone) plus `CTL-DRIFT-NEW` for anything present now and absent before, then `CTL-DRIFT-SUMMARY`. Exit 3 on drift.
