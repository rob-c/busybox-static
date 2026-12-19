---
title: "A server that follows rekeys must also stop sending"
kind: "gotcha"
summary: "The server now initiates rekey per RFC 4253 §9 (budget from NEWKEYS, -o RekeyLimit=, unknown -o fatal) — but strict kex then forces the pump to stop sending channel data during the exchange, which OpenSSH rightly demanded; and one misplaced colon in a getopt32 string segfaulted the listener."
tags: [sshd, rekey, rfc4253, strict-kex, getopt32, openssh, interop, testing]
created: "2026-12-14T15:36:22.322Z"
updated: "2026-12-14T15:36:22.322Z"
---
Server-initiated rekey closed the last RFC 4253 §9 gap, and the round's two hard-won lessons are both about symmetry: a server that follows rekeys must also *stop sending* while one runs, and a getopt string is a positional protocol where one colon moves every pointer after it.

```text
why a server that never initiates is a best-practice gap:

  RFC 4253 9: re-exchange after ~1GB or ~1h, "each side" — a follower-only
  server keeps its transport keys alive as long as the *peer's* policy
  allows. My client rekeys at 1GB; OpenSSH at 2GB; a hostile or lazy client
  at never. The server now drives its own budget from NEWKEYS:
    bytes_since_kex >= rekey_bytes  ||  seq wrap  ||  time budget
      → send our KEXINIT (srv_rekey_pending), keep serving reads
      → the client's KEXINIT arrives → negotiate → srv_kex(1) → clear pending

the strict-kex gate the interop forced:

  my client  → tolerated channel DATA arriving after our KEXINIT
  OpenSSH    → "non-transport message 94 received from peer during key
                exchange" → fatal. OpenSSH is right: strict kex binds BOTH
  fix        → while pending: stop reading the child's stdout/stderr (the
               pipe backpressures), defer WINDOW_ADJUST / replies /
               UNIMPLEMENTED until NEWKEYS. Result: 80 server-initiated
               rekeys, both clients, zero lost lines.
```

## The one-character listener killer

Adding `-o` to sshd's option string as `"p:+b:h:a:vi:o:"` bound the new colon to the *preceding* letter — the concurrent session's new `-i` flag — so the string promised six argument pointers where the call passed five. getopt32 wrote the `-i` argument through the sixth pointer slot (uninitialized stack) and the listener segfaulted before printing a single line. The ASan stack (`vgetopt32`, write to a high address) pinned it in minutes; `"vio:"` fixes it. **busybox getopt32 strings are positional: `x:` takes an argument and consumes the next pointer in the call, in string order — a misplaced colon doesn't fail to parse, it silently shifts every pointer after it.** When adding a flag to a string someone else also edits, re-count the colons and the pointers together.

## The accept-loop space heater

`accept()` returning EMFILE/ENFILE with only a log-and-continue turns descriptor exhaustion into a zero-sleep spin at 100% CPU — the storm that exhausted the fds keeps burning the machine. The guard pauses one second on exactly those errnos.

## State

`tests/sshd-suite.sh` 30 → 34: both clients carry 400 KB through a server rekeying every 16 K (asserting several rekeys actually happen), and an unknown `-o` dies loudly at startup. Full battery green on release and ASan+UBSan (client 91/0, sshd-suite 34/0, pre-auth hostile 22/0, post-auth 10/0, client hostile 24/24); linux builds green; live arm64 container: both clients through server-initiated rekeys, 60 000 lines each.
