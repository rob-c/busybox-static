---
title: "`blueteam` proofs without mutation, and sockets mapped to binaries"
kind: "instruction"
summary: "`-p` proves permission controls with open()-and-close (a successful open is the finding), runs sshd -t (root refusal is UNKNOWN, not FAIL), and maps listeners to binaries via /proc/*/fd; correlate auth-log failures with the absence of a blocker."
tags: [blueteam, proving, sockets, sshd, authlog, correlation]
created: "2026-12-19T01:42:52.184Z"
updated: "2026-12-19T01:42:52.184Z"
---
`blueteam -p` now produces proofs rather than inferences where the kernel can answer: a real `open(O_WRONLY)` on the critical files, `sshd -t` on the configuration, and a socket-to-binary map built from `/proc/*/fd`. A cross-control check (`CTL-AUTH-UNBLOCKED`) fires when brute force is visible and nothing is blocking it.

## A proof must not mutate

`CTL-PROVE-WRITABLE` opens `/etc/passwd` and `/etc/shadow` with `O_WRONLY | O_NONBLOCK` and **closes immediately**. A successful open is the finding (CRIT: a write would have been possible); the `errno` — `EACCES`/`EPERM` — is the evidence for a pass. Never write a test byte: a prover that changes state is an exploit, and a report that proves by writing has to explain the write.

## Sockets to binaries, on Linux only

`bt_listener_binary(inode, port)` reads the socket inode from `/proc/net/tcp` (`%lu` after the state field) and searches `/proc/<pid>/fd/*` symlinks for `socket:[INO]`, then `readlink`s `/proc/<pid>/exe`. Deleted executable → CRIT; executable in a world-writable directory → HIGH. It is guarded by `defined(__linux__)`; on other platforms the control simply does not exist, which is honest.

## Cross-control reasoning is cheap and valuable

`CTL-AUTH-UNBLOCKED` only exists because two modules can see each other's facts: `authlog` counts failures in the last 24 hours, and if that crosses 50 it asks whether a blocker is installed (`fail2ban`, `sshguard`, `crowdsec`). Single-purpose scanners report the failures and leave the correlation to a human.

```mermaid
flowchart LR
    A["/proc/net/tcp<br/>LISTEN + inode"] --> B["/proc/*/fd → pid"]
    B --> C["readlink /proc/pid/exe"]
    C -->|(deleted)| D["CTL-LISTEN-BIN CRIT"]
    C -->|writable dir| E["CTL-LISTEN-BIN HIGH"]
    F["authlog 24h failures"] -->|>=50| G{"blocker installed?"}
    G -->|no| H["CTL-AUTH-UNBLOCKED MED"]
```

`sshd -t` has one trap: as a non-root user it prints "must be run as root", which is not a configuration error — that case is `UNKNOWN`, never FAIL.
