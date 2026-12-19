---
title: "SSH client: RFC 4253/4254 compliance audit"
kind: "architecture"
summary: "The SSH client meets every applicable MUST in RFC 4253/4254: DISCONNECT on fatal errors, UNIMPLEMENTED for unknown messages, exit-signal exit codes, channel request replies, first_kex_packet_follows, and rekeying at 1 GB/1 hour."
tags: [ssh, rfc, compliance, rekey, exit-signal, disconnect]
created: "2026-12-13T13:34:58.075Z"
updated: "2026-12-13T13:34:58.075Z"
---
The client now meets every MUST in RFC 4253 and RFC 4254 that applies to a non-forwarding client, plus the OpenSSH strict-KEX mitigation. Six obligations it used to break were fixed in this pass; two deviations remain, both deliberate.

```text
   client                                   server
     |  exit-signal (RFC 4254 6.10)  <-------|  command killed by SIGTERM
     |  exit 128+15 = 143, not 0             |
     |                                       |
     |  UNIMPLEMENTED(seq) (RFC 4253 11.4)   |  unknown message type
     |-------------------------------------->|
     |  DISCONNECT:2:"reason" (RFC 4253 11.1)|  fatal local error
     |-------------------------------------->|
     |  KEXINIT again at 1 GB / 1 hour       |  rekey (RFC 4253 9)
     |<------------------------------------->|  keys swapped at NEWKEYS
```

## Fixed in this pass

| obligation | before | now |
|---|---|---|
| RFC 4253 §11.1 — announce a fatal error with `SSH_MSG_DISCONNECT` | socket just closed; the server logged "connection closed" with no reason | reason code + message; server logs `Received disconnect …:2: <our message>` |
| RFC 4253 §11.4 — answer an unknown message with `SSH_MSG_UNIMPLEMENTED` | silently ignored | answered with the offending sequence number |
| RFC 4254 §6.10 — `exit-signal` | **treated as success**: a command killed by a signal exited 0 | 128 + signal (SIGTERM → 143), with the signal named on stderr |
| RFC 4254 §5.4 — reply to a channel request that sets `want_reply` | never replied | `CHANNEL_SUCCESS`/`CHANNEL_FAILURE`, and our own request's refusal is reported instead of hanging |
| RFC 4253 §7.1 — `first_kex_packet_follows` | the guessed packet was consumed as the real reply, desynchronising the exchange | the guess is compared with the negotiated algorithms and discarded when it does not match (rejected outright under strict KEX, which forbids it) |
| RFC 4253 §9 — rekey after 1 GB or 1 hour | never rekeyed | full re-exchange at either limit, `-o RekeyLimit=` to override |

Three more, found while making those work:

- **Keys are installed at the NEWKEYS handover**, not at derivation time (RFC 4253 §7.3). Without that a rekey would encrypt under new keys while the peer still expects the old ones.
- **The session id is never recomputed** (RFC 4253 §7.2) — it is the first exchange hash and stays fixed for the life of the connection.
- **`-o` may be repeated**, as OpenSSH allows; `getopt32` keeps only the last one, so every `-o` on the command line is applied.

`-o StrictHostKeyChecking=no` now also behaves like OpenSSH's: a changed key is reported loudly and the connection proceeds, where before it was fatal.

## The rekey trap worth remembering

A rekey begins while the peer still has data in flight. A loop that waits for KEXINIT by discarding anything else **loses channel data**, and the peer's window is then permanently short — the session prints part of its output and hangs. Under strict KEX the owed `WINDOW_ADJUST` may not be sent during the exchange either, so the credit is banked and returned once NEWKEYS completes, and any `exit-status`/EOF/CLOSE seen mid-exchange is carried across for the channel loop.

## Deliberate deviations

- **No compression.** RFC 4253 defines `zlib`; advertising `none` is compliant, and a client that cannot inflate must not claim it can.
- **No port forwarding, agent, or scp/sftp.** Not RFC obligations for a client that does not offer them.

## Not verified here

`SSH_MSG_UNIMPLEMENTED` is answered, but no server was found that sends an unknown message type to prove it on the wire — that needs a hand-built peer. The other five are covered by `tests/ssh-client.sh` against real OpenSSH: 143/137 exit codes, `Received disconnect` in the server log, a second `SSH2_MSG_KEXINIT` under a forced rekey, and no byte or exit status lost across one.
