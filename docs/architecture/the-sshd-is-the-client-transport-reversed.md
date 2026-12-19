---
title: "The sshd is the client transport, reversed"
kind: "architecture"
summary: "The sshd applet reuses the client's hardened transport with the roles reversed — the KDF letters swap, negotiation walks the client's list, H is signed not verified; its three first-day bugs (un-encoded KDF input, strlen on a wire slice, a 100µs poll race) each lived exactly where the roles reverse."
tags: [ssh, sshd, server, architecture, interop, asyncssh, testing, poll-race]
created: "2026-12-14T13:28:07.059Z"
updated: "2026-12-14T13:28:07.059Z"
---
The sshd applet is the client's transport with the roles reversed, and the reversal is where every one of its three first-day bugs lived. The design rule that made it small: the server adds decisions, not crypto — one new primitive (host-key generation) and everything else is the client's code pointed the other way.

```text
                 shared (unchanged, 9 rounds of hardening)
  rb/wb buffers, pkt_send/recv, aead/gcm/ctr/hmac, derive_key,
  kex_gen, sign-blob trio (ed/ec/rsa), verify trio, load_identity,
  namelist_has, scrub/lock, strict-kex state machine

  client                              server (what actually differs)
  ------                              -----------------------------
  sends banner first        ver_c=its own   | reads banner first   ver_c=the client's
  kex_i_c = own KEXINIT     | stores its own payload as I_C
  verifies sig(H)           | SIGNS H with the host key (same sign-blobs)
  k_send <- KDF letters A/C/E  (c2s IS its outbound)
                           |  k_recv <- A/C/E (c2s is INBOUND), k_send <- B/D/F
  walks the SERVER's list   | walks the CLIENT's list (RFC 4253 7.1)
  one channel, then exits   | one channel at a time, loop for more per connection
  sandbox after auth        | NO sandbox: fork/exec is the server's whole job
```

## The three bugs the three clients caught

1. **The KDF input `K` was never encoded.** The server computed the exchange hash H and signed it fine — and derived its transport keys from `kmp, kmplen` where `kmplen` had stayed 0. The host-key signature cannot catch this (H does not contain the mpint form of K), so both sides "completed" kex and died on the very first encrypted packet with `bad ciphertext length`. The fix is four lines; the lesson is in the comment that now sits next to them: the signature verifies even when the derivation input is empty, so kex success proves nothing about the transport keys.

2. **`strlen()` on a wire slice.** The auth verify compared the key-blob type tag with `strlen(alg)` where `alg` points into the packet — not NUL-terminated. The out-of-bounds read usually returned a wrong length, so every ed25519 signature "failed to verify" while a byte-level dump showed a perfect triple. This is the same defect class as round 9's pin-marker off-by-one: never call `strlen` on anything that came off the wire; compare with bounded `memcmp` against C literals. A shadowed `int ok` made it worse for an afternoon: two declarations in one function, the assignments wrote the inner shadow, `if (!ok)` read the outer one — every verify "failed" while instrumentation proved the verify returned 0. Instrument the conjuncts, not the conclusion.

3. **The 100-microsecond poll race.** A session whose command exits immediately hung every time — unless the server ran with `-v`. The pipe EOF (the child's last fd closing) can surface a hair *before* the kernel registers the exit, so the `waitpid(WNOHANG)` reap misses by one loop iteration; with nothing else armed, that iteration sits in an *infinite* poll on the silent socket and the session hangs forever. `-v` slowed the loop just enough to lose the race every time, which is why the bug looked like it depended on tracing. Fix: while the child is unreaped, the poll is bounded (100 ms) so the reap retries. The tell to remember: **a bug that disappears when you add tracing is a race, not a logic error — fix the scheduling, don't trust the trace.**

## Server-specific behaviors that are assertions, not accidents

- `IGNORE` may arrive at any time (RFC 4253 11.2) — asyncssh sends one between auth and the first channel, so the pre-channel loops skip IGNORE/DEBUG/UNIMPLEMENTED instead of dying.
- A client's CLOSE for the *previous* channel trails the wire after the server's own CLOSE; the next channel's open-wait must skip it (asyncssh's multi-`run()` pattern, one connection, many channels).
- The exec'd command gets default signal dispositions: SIGPIPE was ignored for the transport, and a shell that inherits SIG_IGN misbehaves in pipelines (sshd resets it for exactly this reason).
- The session child must NOT inherit the listener's SIGCHLD reaper: the handler would steal the exec'd command's exit status from the pump's waitpid and hang the session.
- Bare `sshd` with no arguments starts listening on port 22 exactly like OpenSSH's — which means a usage test in a harness will start a real server and auto-generate a host key in $HOME. Check `lsof -iTCP:22` and `~/.ssh/busybox_ssh_host_ed25519_key*` after any accidental bare invocation.

## State

`tests/sshd-suite.sh` (23 assertions: three-client interop, exit codes, stdin, stderr, throughput+rekey, multi-channel, refusals, permission gates, auto-generation, listener survival) and `tests/sshd-hostile.py` (17 hostile connections; the listener must keep its PID and still serve) — both green on release and ASan+UBSan, and in the linux-arm64 container with my client, OpenSSH's client, exit-code propagation. The client suite stays 91/0 with the server compiled in.
