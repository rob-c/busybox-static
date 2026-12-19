---
title: "Darwin needs SO_REUSEPORT on both sockets for a UDP double-bind"
kind: "gotcha"
summary: "Darwin refuses a second UDP bind to the same port on SO_REUSEADDR alone — tftpd's wait-mode reply socket (and inetd's wait-mode listeners) needed SO_REUSEPORT on both ends or every answer died in bind."
tags: [macos, udp, so-reuseport, tftpd, inetd, portability, bind]
created: "2026-12-14T21:33:33.613Z"
updated: "2026-12-14T21:33:33.613Z"
---
Darwin requires `SO_REUSEPORT` on **every** socket bound to the same UDP addr:port; `SO_REUSEADDR` on both is not enough (Linux allows that double bind on REUSEADDR alone). Any wait-mode inetd service that opens a second, fresh reply socket — tftpd's whole design — silently loses every answer on macOS without it.

```text
the tftpd wait-mode reply path          bind outcomes on the same port

  inetd listener (fd 0)                 Linux          Darwin
        |  passes fd to the child       REUSEADDR ok   REUSEADDR EADDRINUSE
  tftpd reads first datagram            REUSEPORT ok   REUSEPORT ok
        |  creates a NEW socket         (REUSEPORT on BOTH sockets)
  bind(same addr:port)  <- the gate     -> sendto(peer): the answer
```

## What was broken

tftpd had never served a single reply on macOS. `src/networking/tftp.c` created the reply socket with only `setsockopt_reuseaddr`, so the `xbind` to inetd's service port failed with `EADDRINUSE` — printed once to stderr (or to syslog with `-l`, where nobody looks) and the request died in silence. The failure is invisible in a functional test that only checks "the client got no answer", because no answer looks like a plain network refusal.

And even after fixing tftp.c, the pair still failed: `src/networking/inetd.c` set `SO_REUSEPORT` on its datagram listeners but gated it on `!se_wait` — wait-mode services (tftp is the canonical one) got a plain REUSEADDR listener, which on Darwin poisons the child's bind no matter what the child sets. macOS demands the option on **both** ends.

## The rule

When porting a UDP server that rebinds to its own service port (wait-mode inetd services, anything that answers "from the address the peer expects" with a fresh connected socket): set `SO_REUSEPORT` (guarded `#ifdef`) on every socket in the pair, on every platform — it is harmless on Linux and load-balancing never applies because the reply socket is `connect()`ed to one peer. Verify with a double-bind probe before writing the server code, not after a day of wondering why the client times out.

And when a corpus's baseline needs a *real* server behind *real* inetd, run it that way: the tftpd corpus behind busybox `inetd` found this in minutes, and it covers the inetd+tftpd pair as a bonus. One portability trap in the corpus itself: the inetd.conf user field must be looked up (`id -un`), not hardcoded — a name that does not exist in a container means the service silently never starts, which looks exactly like the server being broken.
