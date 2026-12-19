---
title: "The ssh copy channel at 2.5 GB/s: what bound at each step"
kind: "discovery"
summary: "How the ssh copy channel went 806 MB/s -> 2560 MB/s steady state (10.6x the calm scp bar): profile-driven order of fixes, measured dead ends, and the sha256 digest ceiling for --put/--get."
tags: [ssh, throughput, profiling, socketpair, tcp, benchmark, copy]
created: "2026-12-14T21:51:27.649Z"
updated: "2026-12-14T21:51:27.649Z"
---
The copy-over-ssh channel went from 806 MB/s to a steady-state 2560 MB/s (512 MiB, byte-identical verified) by removing one binding constraint at a time, each found by profiling before touching code. This doc is the whole wave's map: what bound, what fixed it, what measured dead ends looked like, and the ceilings that remain.

```mermaid
flowchart TD
    subgraph measured["measured ceilings (calm box)"]
        GCM["AES-256-GCM fused: 6.8 GB/s/core"]
        SHA["libbb sha256: 2.2 GB/s CPU"]
        PIPE["cat|cat pipe chain: 4.9 GB/s"]
    end
    subgraph fixes["the six changes (in measured order)"]
        F1["256 KiB frames + honored peer max packet"]
        F2["zero-copy child-channel fast path"]
        F3["queue drain loop until EAGAIN"]
        F4["socketpair child channels, 1 MiB buffers"]
        F5["SIGCHLD-gated reaps"]
        F6["tcp_bufsize 4 MiB + two-buffer pkt_send"]
    end
    806["cat 806 MB/s (start)"] --> F1 --> F2 --> F3 --> F4 --> F5 --> F6 --> S["cat 2560 MB/s steady"]
    S -.digest-capped.-> SHA
```

## What bound, in order (sample(1) both ends before each change)
1. Server blocked writing the child's 16 KiB pipe (324 samples) + queue append memcpy (182) + a poll+reap turn per 16 KiB. Fixed by F3+F4: `srv_flush_in` loops write() until EAGAIN, and `srv_child_chan()` makes child stdio AF_UNIX socketpairs with 1 MiB buffers (a macOS pipe is fixed 16 KiB, no F_SETPIPE_SZ).
2. Server queue memcpy: eliminated by the un-gated direct-write fast path in `srv_queue_data` (the body goes straight from the decrypted packet to the child channel; the remainder is queued only on short write).
3. One waitpid(WNOHANG) per pump iteration: both reaps now run only on the SIGCHLD self-pipe wake (or the no-pipe fallback).
4. Client: TCP write-blocking with default socket buffers - `tcp_bufsize()` (4 MiB request, best-effort) on the session and forward accepts.
5. Client copies: two-buffer `pkt_seal_send`/`pkt_chan_data` - stdin and --put read straight into tx_pkt_buf+14, one copy per packet, digest over plaintext before the in-place seal.

## Dead ends measured, not guessed
- Ungated direct write against the 16 KiB pipe: a 256 KiB packet splits into a 16 KiB syscall plus a 240 KiB queue memcpy - neutral at best. The gate existed for a reason; what changed is the channel beneath it.
- Crypto: the fused AArch64 AES-GCM runs at 6.8 GB/s - never the 10x ceiling (2.4 GB/s costs each end ~35% of a core).
- Chasing absolute throughput under load 11-28 on a shared box: same-conditions one-shot 512 MiB rows (ours and the system bars back to back, /usr/bin/time, cmp-verified) were the only protocol that cut through; n=30 64 MiB medians moved with the load, not the code.

## The bench protocol understates steady rate
A fixed ~20 ms session setup amortized over 64 MiB hides ~40% of the channel rate: the same binary that measures 1261 MB/s on the n=30 64 MiB bench does 2560 MB/s at 512 MiB (`scripts/bench-ssh-steady.sh`, self-contained). Compare like with like: the 64 MiB protocol vs same-run 64 MiB bars (cat 2.6x system cat, 5x system scp), the steady protocol for absolute claims.

## Final standing vs the system bars
- steady 512 MiB: ours 2560 MB/s, system ssh cat 1004 (2.55x), system scp 416 under the same load - **10.6x the calm-box system scp bar (236-242 MB/s)**, at/above the 2.4 GB/s 10x target.
- 64 MiB n=30 protocol: cat 1261 MB/s (2.6x same-run system cat), 1 KiB copies 14.2-14.4 ms vs 72 ms scp (5x), full session 20.1 ms vs 64 (3.2x), keystroke RTT 0.09 ms (at the 0.07 ms bar), TLS 8.2 vs 11.0, dial+catch callback 8.9 ms.
- --put/--get (digest-verified): 993/1036 MB/s on the 64 MiB protocol. These can never reach 10x scp on this machine while both ends hash every byte: libbb sha256 streams at 2.2 GB/s of CPU, just under the 2.4 GB/s bar. That is the recorded ceiling; the digest stays verified at both ends.

## Rules that carried the wave
Profile before fixing; change one measurable thing; verify byte-identical after every step (cmp on --put, cat and scp -O); re-run the hostile set whenever the seal path is touched; keep the concurrent-session's files out of your patches; and record load with every number.
