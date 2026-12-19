---
title: "A peer that hangs up kills the client with SIGPIPE"
kind: "gotcha"
summary: "Without `signal(SIGPIPE, SIG_IGN)` a closed peer kills the SSH client mid-write (7 of 24 hostile cases died of signal 13), so die() never sends DISCONNECT and the caller sees a signal instead of an error."
tags: [ssh, security, sigpipe, hostile-input, testing, diagnostics]
created: "2026-12-13T14:42:05.012Z"
updated: "2026-12-13T14:42:05.012Z"
---
A hostile peer taught the client something the real server never would: when the server closes while the client is writing, the process used to die of SIGPIPE — so `die()` never ran, no `SSH_MSG_DISCONNECT` was sent, and the caller saw a signal death instead of an error it could read.

```text
hostile peer                    client
  send banner+packet
  close()            ──────►    die() → send_disconnect()
                                 write() ──► SIGPIPE ──► process killed (rc=-13)
                                 (no message, no DISCONNECT, no exit status)

  with signal(SIGPIPE, SIG_IGN):
                                 write() ──► -1 EPIPE
                                 die("write failed: Broken pipe") → exit 1
```

## What the corpus found

24 malformed inputs to every pre-auth parser: bad packet lengths (0, 0xFFFFFFFF, over PKTMAX), huge string lengths (0x7FFFFFFF, 0xFFFFFFF8, 0xFFFFFFFF), zero and 255 padding lengths, padding equal to the body length, truncated cookie, nine and zero namelists, a truncated KEX reply, a 4 GB key blob, an early NEWKEYS, unknown and zero message types, four banner abuses.

Before the fix, **7 of 24 died with `rc = -13`** — not an exit status: the harness reports a process killed by signal 13. Every one was a write to a socket the peer had already closed: during `die()`'s `SSH_MSG_DISCONNECT`, during the client's own KEXINIT, or while echoing output.

The fix is one line in `ssh_main`, before any I/O:

```c
signal(SIGPIPE, SIG_IGN);   /* writes must return EPIPE, not kill us */
```

After it, a closed peer yields `write failed: Broken pipe` from `die()` and exit status 1. The corpus is now **24 of 24 refused cleanly**.

## The diagnostics were part of the bug

Every failing write printed the single word `write`. A message that names neither the operation nor the reason is what makes a security review slow: `die("write failed: %s", strerror(errno))` names both, and the errno separates EPIPE (peer gone) from ENOBUFS from a full disk.

## How to run it

`tests/ssh-hostile.sh` builds no server — it speaks just enough SSH to send one malformed packet per case, then asserts: no signal death, no sanitizer text, no exit 0, and a diagnostic naming the malformed field. It skips cleanly without `python3`. Run it before shipping any change to `rb_*`, `wb_*`, `pkt_recv` or the KEXINIT parser.

## Still open, and worth saying

The corpus's KEXINIT cases report a *framing* error (`bad packet length …`) rather than reaching the string parser, while a standalone peer sends the same bytes and gets `truncated string`. That difference is in my harness's banner/packet coalescing and is not yet diagnosed — the OOB fix itself is proven by the standalone case, but the corpus does not yet exercise `rb_str` through the KEXINIT path. Fixing the harness is the next step.
