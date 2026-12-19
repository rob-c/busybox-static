---
title: "A mis-framed harness proves the wrong thing"
kind: "gotcha"
summary: "The hostile corpus sent KEXINIT payloads unframed, so they died at the length check and never reached rb_str — 0x14414141 was the payload itself read as a length; the fix exposed a real die() diagnostic bug and UNIMPLEMENTED is now proven on the wire."
tags: [ssh, security, testing, evidence, asyncssh, diagnostics, sanitizer]
created: "2026-12-13T17:30:58.876Z"
updated: "2026-12-13T17:30:58.876Z"
---
Round 4 of the adversarial pass closed the two gaps rounds 1–3 left open, and both turned out to be lessons about *evidence*: a hostile corpus that frames its own packets wrong proves the wrong thing, and a wire probe must measure sequence numbers where they are actually assigned.

```text
corpus KEXINIT case (before):        payload sent raw, unframed
  wire: 14 41 41 41 ...              client reads LENGTH = 0x14414141
  client: "bad packet length 339820865"   -> dies at FRAMING
  rb_str never runs: the "4 GB string" case proved nothing

corpus KEXINIT case (after):         payload wrapped in pkt(): len,padlen,payload,pad
  client parses KEXINIT -> kex_algorithms length = 0xFFFFFFF8
  rb_str (subtraction-first): "truncated string (len 4294967288, 17 left)"
  -> the round-1 bounds check, proven live, under ASan+UBSan

UNIMPLEMENTED probe (asyncssh as the peer):
  server post-NEWKEYS wire: 0:EXT_INFO 1:SERVICE_ACCEPT 2:IGNORE 3:USERAUTH_OK
                            4:IGNORE 5:OPEN_CONF 6:IGNORE 8:IGNORE 9:msg-127
  client answers: -> SSH_MSG_UNIMPLEMENTED seq 9  (exact echo), session survives
  authoritative seqs come from log_sent_packet, NOT _send_seq at entry --
  asyncssh recursively inserts an SSH_MSG_IGNORE inside send_packet(), so the
  entry read is off by one; the client counts those IGNOREs exactly, because
  every packet's MAC forces the receive counter to be right.
```

## The corpus bug: `0x14414141` was the confession

Every "hostile KEXINIT" case in `tests/ssh-hostile.sh` sent `bytes([20]) + b"A"*16 + …` straight to the socket — the *payload*, with no `length/padlen/padding` framing. The client dutifully read the first four payload bytes as the packet length (`0x14 'A' 'A' 'A'` = 339820865), rejected it as over-PKTMAX, and died at framing. All those "passed" cases were testing the framing check, not the string parser; the 4 GB string length never reached `rb_str`. The gap had been recorded twice as "harness coalescing, undiagnosed" — the diagnosis was one hex conversion away: 339820865 = 0x14414141 = the payload itself, read five bytes too deep, which means the length field was read where the payload began, which means the payload was sent *as* the packet. Wrap every case in `pkt()` and the corpus does what it claims.

## The client bug the fixed corpus + ASan then found

With real framing, `unknown-msg-255` failed *only under ASan*: the instrumented client is 2–5× slower, misses the hostile peer's 0.2 s window, and the peer closes first. Then `die()`'s `SSH_MSG_DISCONNECT` write hits EPIPE, its recursive `die("write failed: Broken pipe")` fires — and *replaces* the real reason, which had not been printed yet because printing happened after the disconnect attempt. A protocol error was being reported as a broken pipe. Fix: print the reason first (it is the evidence), then attempt the courtesy DISCONNECT; `fatal_sent` still prevents a second DISCONNECT from the recursion. Under ASan the case now prints `unexpected message 255 before KEXINIT` and passes.

## The UNIMPLEMENTED wire proof

RFC 4253 §11.4 (reply to unknown types, don't die) applies *post-kex*; pre-kex the client is deliberately fail-closed exactly like OpenSSH's pre-auth dispatch — the corpus now asserts that refusal, and `tests/ssh-unimplemented.py` proves the reply: a real asyncssh server completes kex and publickey auth, injects unassigned type 127 post-auth, and asserts one UNIMPLEMENTED with the exact sequence number, session surviving. Two asyncssh measurement traps are documented in the probe: patch `_packet_handlers[3]` (the dispatch table binds function objects at import time, so patching the method is not enough), and take wire seqs from `log_sent_packet` (the recursive IGNORE insert makes `_send_seq` at entry off by one — the probe first accused the client of an off-by-one; the client was right).

## Where things stand

Corpus 24/24 on release and ASan builds; `tests/ssh-client.sh` 71/0/0 on both (test 71 is the wire proof); net-tools 67/0/1, test.sh 201/0, new-applets 81/0. Stack-attack sweep: no VLA, no alloca, peer channel numbers only ever compared in a find loop, the single `strcat` site provably in-bounds. Still open and unchanged: `-R`/`-D` forwarding, agent, password auth, and `vendor/` (mbedtls) remains uninstrumented by design — the client's own use of it is bounds-guarded, but a memory error inside the library would not be caught by `SANITIZE=1`.
