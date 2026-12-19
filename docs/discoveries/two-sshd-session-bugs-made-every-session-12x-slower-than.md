---
title: "Two sshd session bugs made every session 12x slower than OpenSSH — fixed, and the honest latency baseline"
kind: "discovery"
summary: "bench-net-latency.sh found two sshd session-path bugs (million-close fd loop, 100 ms reap poll) — ssh full session 234->20 ms, 3x faster than OpenSSH; the first \"bar\" was an auth-failure path in disguise."
tags: [latency, bench, ssh, sshd, fd-hygiene, close_range, self-pipe, sigchld]
created: "2026-12-14T18:54:05.583Z"
updated: "2026-12-14T18:54:05.583Z"
---
scripts/bench-net-latency.sh measures networking-layer and ssh-component latency against the system's own stack on loopback (ssh full session x4 pairings, HTTPS GET via busybox curl vs system curl, dial->catch PSK-TLS callback), with posix_spawn timing and success probes so a failing session can never be mistaken for a fast one. Wave 1 used it to find two server-side latency bugs in the sshd session path, cutting `ssh host 'true'` end-to-end from 234 ms to ~20 ms — 3x faster than system OpenSSH on the same machine.

```mermaid
flowchart LR
    subgraph session["one ssh session, before wave 1: ~234 ms"]
        A["kex+auth+exec: 0.4 ms"] --> B["~120 ms:<br/>child close() over<br/>1,048,575 fd numbers"]
        B --> C["/bin/sh runs: 5 ms"]
        C --> D["~100 ms:<br/>reap poll timeout"]
        D --> E["exit-status + close"]
    end
    F["wave 1 fixes"] --> G["srv_close_fds_above:<br/>close_range / closefrom / libproc"]
    F --> H["SIGCHLD self-pipe:<br/>exit is a poll event"]
```

## Baseline vs the bar (darwin-arm64, 30 runs, p50, ms)

| case | before wave 1 | after wave 1 | the bar (system stack) |
| --- | ---: | ---: | ---: |
| ssh-full ours->ours (busybox ssh -> busybox sshd) | 262 | 21.9 | — |
| ssh-full system->ours (/usr/bin/ssh -> busybox sshd) | 142 | 19.8 | — |
| ssh-full ours->system (busybox ssh -> /usr/sbin/sshd) | 3.4* | 42.4 | — |
| ssh-full system->system (the bar) | 5.4* | **65.7** | — |
| tls-full HTTPS GET 16 B (mbedtls vs LibreSSL) | 6.6 | 6.8 | **9.7** |
| callback dial->catch -L (PSK-TLS + exec true) | 8.0 | 8.1 | n/a |

*The starred "before" numbers were a mis-framed harness: the bench used `user@host`, the system sshd refuses accounts that do not exist, so ours->system and system->system were timing an auth-FAILURE path. The bench now probes every pairing for success before timing it, and uses the real account for the system server. Ours is faster than the bar, but by honest comparison it is 3x (ssh) and 1.4x (TLS) faster, not 30x.

## The two wave-1 bugs (both in the sshd session path)

1. **fd hygiene closed a million descriptors.** srv_spawn's child looped `close()` over `_SC_OPEN_MAX`; this machine allows 1048575, and each close of a never-opened fd is still a syscall — ~100 ms before exec, on every session. srv_close_fds_above(3) now uses close_range(2) on Linux, closefrom(3) on FreeBSD, and proc_pidinfo(PROC_PIDLISTFDS) on Darwin (enumerate the handful of fds that exist), with the loop as fallback.
2. **The rekey-safety poll timeout became a per-session tax.** srv_pump bounded its poll at 100 ms while the child was unreaped, to cover a pipe-EOF-before-zombie race; a plain `echo` session landed exactly in that race and slept the full 100 ms waiting for its own exit-status. A SIGCHLD self-pipe now wakes the pump the instant the kernel registers the exit; the 100 ms remains only as a fallback when the pipe could not be armed.

The kex+auth+channel+exec exchange itself was already fully pipelined: 0.36 ms from connect to exec-accept in a traced session. Remaining known costs in ours->ours (~20 ms): the /bin/sh -c child (~4.7 ms floor, same as OpenSSH pays), server-side crypto (~4.4 ms across kex/auth), the client's seatbelt sandbox apply (0.2 ms p50, multi-ms tail), and process startup. All regression suites green after the change (ssh-client 91, sshd-suite 35, reverse-ssh 22, dial-catch 46, fetch-transfer 34, hostile corpora 24+22+299+12+UNIMPLEMENTED).
