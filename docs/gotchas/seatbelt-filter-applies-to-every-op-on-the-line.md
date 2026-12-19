---
title: "A Seatbelt filter applies to every operation on its rule line"
kind: "gotcha"
summary: "One operation per Seatbelt rule line: `(allow network* (local ip ...))` also allowed outbound connects (--net loopback = --net host), and `(allow process-exec* ... signal (target self))` denied every exec in --strict-fs."
tags: [seatbelt, sandbox, box, network, sbpl, precedence]
created: "2026-12-17T17:29:31.221Z"
updated: "2026-12-17T17:42:17.648Z"
---
In an SBPL rule such as `(allow A B C (filter))` the filter applies to every operation on that line, so listing two operation classes together silently constrains the first by the second's filter. Two shipped sandbox bugs came from this one shape, and both were invisible because the flags still "worked" for the cases people tested.

## The two failures

`(allow network* (local ip "localhost:*"))` — `network*` spans `network-bind`, `network-inbound` and `network-outbound`; the local-ip filter does not restrict where an outbound connect *goes*, only which local address it leaves from. Every TCP client binds (implicitly or explicitly) to loopback before connecting, so `box run --net loopback -- busybox nc 1.1.1.1 80` returned a real `HTTP/1.1 301` from Cloudflare. Loopback was host networking.

`(allow process-exec* process-fork signal (target self) sysctl-read)` — `(target self)` applied to `process-exec*` too, so only self-exec was allowed and `box run --strict-fs -- /bin/sh` exited 126 with EPERM. The strongest mode of the sandbox had never started a process.

## Write it as separate lines

```
(allow process-exec* process-fork)
(allow signal (target self))
(allow signal (target children))
(allow sysctl-read)
(allow file-ioctl)
...
(deny network*)
(allow network-bind     (local  ip "localhost:*"))
(allow network-inbound  (local  ip "localhost:*"))
(allow network-outbound (remote ip "localhost:*"))
```

```mermaid
flowchart TD
  A["one rule line: (allow network* (local ip localhost:*))"] --> B[filter binds to every op on the line]
  B --> C["network-bind: local addr - matches, fine"]
  B --> D["network-inbound: local addr - matches, intended"]
  B --> E["network-outbound: checked on REMOTE addr, but a LOCAL filter was written"]
  E --> F["outbound connect from a loopback-bound socket is ALLOWED"]
  F --> G["--net loopback behaved as --net host"]
  H["(allow process-exec* ... signal (target self))"] --> I["(target self) lands on process-exec* too"]
  I --> J["exec of another binary is EPERM -> strict-fs never ran a command"]
```

Verify with a real packet, not `nc -z` alone: `printf 'GET / HTTP/1.0\r\n\r\n' | box run --net loopback -- busybox nc -w 3 1.1.1.1 80` must print `Operation not permitted`, and a loopback listener must still connect.

## Precedence: measured, and it is not one rule

Do not reason about ordering from a slogan — measure the pair you rely on, per operation class. On this macOS (27.2), canonical paths, `sandbox-exec`:

```
reads                                  result
(allow file-read*) (deny file-read* (literal F))        DENIED
(deny file-read* (literal F)) (allow file-read*)        DENIED
(allow file-read*) (deny file-read-data (subpath F))    DENIED

writes                                 result
(deny file-write*) (allow file-write* (literal+subpath D))   ALLOWED
(allow file-write* (literal+subpath D)) (deny file-write*)   ALLOWED
(deny file-write*) (allow file-write* (subpath /tmp/D, i.e. non-canonical))  DENIED
```

So for `file-read*` a denial is absorbing (it wins in either order), while for `file-write*` a correctly-named allow survives a blanket deny in either order — and the last row is canonicalization, not precedence. `box` therefore orders `--root`/`--rw` allows after the base policy and puts `--ro`/`--deny` denials last, and the end-to-end behaviour is what the tests assert: writes inside `--root` succeed, outside are EPERM, `--deny` is absolute. See also `docs/discoveries/seatbelt-rule-precedence-is-shape-not-order.md`.
