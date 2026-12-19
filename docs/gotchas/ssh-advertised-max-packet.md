---
title: "SSH max packet size: honor the peer's offer and advertise with framing margin"
kind: "gotcha"
summary: "A server must cap its outbound channel data to the client's OFFERED max packet (and advertise a size that fits its own transport guard) — OpenSSH clients really do send what you advertise."
tags: [ssh, sshd, channel, max-packet, scp, throughput]
created: "2026-12-14T21:08:47.835Z"
updated: "2026-12-14T21:08:47.835Z"
---
Our sshd used to read the client's offered max packet size in CHANNEL_OPEN and throw it away (`(void)peer_max`). That was only accidentally safe: the server also read child output into a 32 KB buffer, every client offers 32768, so outbound MSG_CHANNEL_DATA always matched. Raising the bulk packet size to 256 KiB (PKTMAX 262144) immediately broke `scp -O` against our sshd with `bad gcm length 262160`, because OpenSSH clients legitimately send channel data up to whatever the server ADVERTISES.

```mermaid
flowchart LR
    subgraph ours["our client <-> our server (256 KiB frames)"]
        C1[client offers CHAN_MAX_DATA] -->|caps sends at server offer| S1[server caps s2c reads to srv_peer_max_pkt]
    end
    subgraph system["system scp <-> our server (32 KiB frames)"]
        SC[scp offers 32768] -->|server caps reads to 32768| S1
    end
    S1 --> T[transport guard: total length &lt;= PKTMAX - 32]
```

## What happens
- Advertising `PKTMAX` itself as the max packet means a full-size channel-data body cannot be framed: body + 9 bytes channel header + >=4 padding + 16 tag + 4 length exceeds the transport's `PKTMAX - 32` guard. The client dies with `packet too large (262153)`; a system scp pushing back gets `bad gcm length`.
- Ignoring the peer's offer (`(void)peer_max`) only works while your own buffer size happens to equal every client's offer.

## What to do
- Advertise a size with framing margin: we use `CHAN_MAX_DATA = PKTMAX - 160`.
- Honor the peer's offered max for what we SEND: the server stores `srv_peer_max_pkt` and caps each read of child output to it, so a 32 KB-offering system client gets 32 KB packets from a 256 KiB-capable server, while our own client+server pairs exchange 256 KiB frames.
- Client side caps its sends at the server's offered max (`if (mpkt > CHAN_MAX_DATA) mpkt = CHAN_MAX_DATA`), so system servers keep their 32 KB default automatically.

## Measured effect
32 KB -> 256 KiB frames between our ends (calm box, n=30, 64 MiB loopback): `--get` 695 -> 848 MB/s (s2c benefited most), `cat` ~806 -> 799-813, `--put` ~753 -> 744 (noise). Remaining per-packet costs are syscalls and the child-pipe handoff, not framing.

## Related dead end
A "zero-copy" fast path that writes a decrypted 256 KiB packet body straight to the child's stdin pipe is NOT faster: the pipe is non-blocking and 16 KiB, so the write moves 16 KiB and the remaining 240 KiB still get queued (memcpy). The fast path is only kept for packets the pipe can absorb whole (`dn <= 16 KiB` in srv_queue_data), which skips a queue alloc/copy and a poll turn for interactive traffic.
