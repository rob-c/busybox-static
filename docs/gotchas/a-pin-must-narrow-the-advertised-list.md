---
title: "A pin must narrow the advertised list"
kind: "gotcha"
summary: "KexAlgorithms/Ciphers/MACs pins complete the downgrade surface — and a pin must narrow the ADVERTISED list (RFC 4253 picks first-on-client's-list), or the server negotiates a different cipher than the client believes; that bug exposed aes256-gcm never worked against asyncssh."
tags: [ssh, security, pinning, rfc4253, negotiation, asyncssh, downgrade, testing]
created: "2026-12-14T01:28:46.675Z"
updated: "2026-12-14T01:28:46.675Z"
---
The last downgrade surface is closed: the client now has OpenSSH's full pinning set — `HostKeyAlgorithms`, `KexAlgorithms`, `Ciphers`, `MACs` — and building the first version of it flushed out an interop bug that had been hiding since the cipher was written.

```text
what a pin must do (RFC 4253 7.1):
  negotiated = FIRST name on the CLIENT's list that the server also offers

  pin that only filters ACCEPTANCE (the wrong first draft):
    client advertises:  chacha20, gcm, ctr...      (everything)
    client believes:    gcm                         (the pin hit)
    server picks:       chacha20                     (client's first mutual)
    -> the two sides use DIFFERENT ciphers; the client reads chacha-
       framed ciphertext where it expects a cleartext gcm length:
       "bad gcm length 98721681"

  pin that narrows the ADVERTISED list (what ships):
    client advertises:  gcm only
    server picks:       gcm                          (the only mutual)
    -> both sides agree; the pinned session completes

byte-level proof of the bug (TCP tee between client and asyncssh):
  ... 00 00 00 0c 0a 15 <10 pad>   <- server NEWKEYS (plaintext, complete)
  05 e2 5f 91 ...                  <- next 4 bytes: NOT a cleartext length
  = exactly 98721681, the "bad gcm length" the client reported
```

## Why the bug hid for so long

Both the client and asyncssh prefer chacha20-poly1305, so aes256-gcm never got negotiated between them — and before the pins there was no way to force it (the client has no `-c` flag). The pin made the path reachable for the first time and immediately tripped over it. The client's gcm works against OpenSSH (the suite has asserted it for eight rounds); the mismatch was a *negotiation* disagreement, not a crypto one, and the advertise-only-pinned fix aligns both sides. Pinned-gcm against asyncssh now completes cleanly; pinned ctr+etm against it negotiates exactly `cipher aes256-ctr, mac hmac-sha2-256-etm@openssh.com`.

## The pin semantics, precisely

- `pin_filter()` narrows each advertised namelist; the `ext-info-c` and `kex-strict-c-v00` protocol markers always ride along (markers, not algorithms — dropping them would break EXT_INFO and Terrapin), and the `@libssh.org` kex alias follows its RFC name.
- The acceptance-side checks (negotiation k==0/1/2/4) stay as the belt: the pin must hit on both sides or the exchange dies naming the pin.
- `name_in_pin()` is an exact comma-item match — substring matching would let `aes256-gcm` match a pin of `aes256-gcm@openssh.com`'s prefix and (measured, earlier in this same round) let an off-by-one marker offset silently eat the first value character while still matching everything as a substring.
- Nonsense pins (`-o KexAlgorithms=none`) die at option-parse time: "pin allows none of our exchanges".

## The amd64 filter, structurally proven

Live amd64 enforcement stays environment-blocked — Rosetta refuses seccomp installs from translated processes, proven by installing a one-instruction trivial filter (EINVAL). But the amd64 program itself is now measured, not presumed: installed on an arm64 kernel, the validator **accepts** all 81 instructions (well-formed BPF, jumps in range), and the wrong-arch guard then kills the probe on its first syscall — SIGSYS, exactly the designed x32-ABI-bypass defense.

## State

`tests/ssh-client.sh` is 91 tests: pins asserted both satisfied (connect + trace shows the pinned algorithms) and unsatisfiable (refused naming the pin). Release and ASan+UBSan: 91/0 (three consecutive ASan runs during a concurrent build storm, after the banner-retry budget went to two for the measured double server-death). Hostile corpus 24/24 both builds, keyfuzz 299/0 ASan, net-tools 67/0/1, test.sh 201/0, new-applets 81/0. Linux container: session with Ciphers+MACs pins and a full tunnel, both inside the seccomp sandbox (`LINUX-PIN-OK`, `PIN-TUNNEL-OK`). The "Overlong line" build failures seen mid-round were the other session's concurrent kconfig races — the project docs already name that error signature, and the merged file has zero long lines.
