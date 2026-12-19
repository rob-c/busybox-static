---
title: "A refusal marker that is skipped is a fail-open"
kind: "gotcha"
summary: "@revoked lines were skipped like any marker, leaving the revocation with no effect — the same key still authenticated from its unrestricted line; revocation must be recorded and override authorization. The concurrent session's fetch subsystem got a hostile read plus corpus cases."
tags: [sshd, security, authorized_keys, revocation, fail-open, fetch, hostile-corpus, testing]
created: "2026-12-14T15:57:26.451Z"
updated: "2026-12-14T15:57:26.451Z"
---
The fourth ultra pass found its bug in a two-word marker: `@revoked` lines in authorized_keys were skipped like any other marker, which sounds harmless until you read what skipping means — **the revocation had no effect at all**. The same key on an unrestricted line still authenticated. OpenSSH's semantics are the opposite, and the difference is the whole point of the marker.

```text
authorized_keys:
  ssh-ed25519 AAAA… alice@laptop     <- authorized
  @revoked ssh-ed25519 AAAA… lost-key  <- operator says: this key is DEAD

before:  the @revoked line is skipped (not a key line) → AAAA… authorizes
after:   revoked blobs are loaded into their own list at startup, and
         srv_key_authorized checks it FIRST — revocation overrides
         authorization, whichever line came first in the file
```

The general rule: **a security marker that is parsed and discarded is a fail-open.** `@cert-authority` (genuinely unsupported → skip is correct, the server refuses cert keys anyway) and `@revoked` (a REFUSAL directive → skipping it silently un-refuses) look identical to a parser that treats "marker" as one category. Every marker needs its semantics decided individually, and a refusal marker must be *recorded*, not skipped.

## The fetch subsystem: review it, then attack it

The concurrent session added a one-file transfer channel (subsystem "fetch", `ssh --get/--put`) — new code, wire-driven, and automatically part of "the sshd component". Two things were owed to it:

1. **A hostile-eyes read of the parser.** It held up: 4096-byte line cap with the cap enforced before the buffer fills, sizes capped at 2 GB, control-byte paths rejected, PUTs digest-verified with unlink-on-failure, GETs restricted to regular files. The one design note — paths grant no more than the invoking user already has, exactly like exec over the same channel — is the single-user server's documented model, not a hole in it.
2. **Hostile cases in the corpus that can reach it.** Raw sockets cannot (the channel is post-auth), so the probes ride the post-auth harness's asyncssh machinery: every malformed request must come back with its ERR line, a claimed-100-delivered-10 PUT must fail AND unlink its half-written file, and a 9000-byte line past the cap must close the channel without ever parsing past the buffer. The parser was solid — now it is *proven*, which is the only state that counts.

## The boundary this round

The other session is mid-refactor of the usage system (`include/usage.h` was deleted in favor of a compressed scheme mid-round). Their `fetch-transfer.sh` --help presence checks fail against binaries built during the teardown; every *functional* transfer case passes. That is their transient state, not a defect — the rule stands: bisect before blaming, and a concurrent tree break is only yours if your edit caused it.

## State

`tests/sshd-postauth.py` 10 → 12 cases (fetch probes + overlong line), green on release and ASan+UBSan. `tests/sshd-suite.sh` 34 → 35 (the @revoked dual-listed refusal + the un-revoked recovery). Full battery on release: sshd-suite 35/0, pre-auth hostile 22/0, post-auth 12/0, fetch-transfer 34/0, client 91/0, client hostile 24/24; under ASan: 35/0, 22/0, 12/0, 91/0 (their 5 --help flakes documented above). linux-arm64 builds and revocation verified in-container.
