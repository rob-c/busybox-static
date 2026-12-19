---
title: "The ssh suite flake was sshd spawn fragility"
kind: "gotcha"
summary: "The intermittent suite failures under ASan (ecdh-nistp256, aes128-ctr, stderr-split, dh-group16, silent aborts) were all sshd -d losing the bind/spawn race under load — reproduced with \"Connection refused\" and fixed by making start_sshd retry and every fail message embed the captured client output."
tags: [ssh, testing, flaky-tests, sshd, evidence, asynchronous, harness]
created: "2026-12-13T22:18:07.645Z"
updated: "2026-12-13T22:18:07.645Z"
---
A 25-run hunt after the intermittent suite failures under ASan found the client innocent every time — and closed a mystery three rounds old.

```text
the "flakes" (25 runs, ASan build, suite under self-load):
  run  5: FAIL stderr-from-exec               (empty session output)
  run  7: FAIL aes128-ctr session + negotiated (empty session output)
  run 15: (nothing)                          suite died silently
  run 18: (nothing)                           suite died silently
  run 19: (nothing)                           suite died silently
  run 23: FAIL dh-group16 session + negotiated(empty session output)
  ...the ecdh-nistp256 flake of rounds 4-5 is this same family

direct reproduction (40 iterations, fresh sshd -d, 50 ms spawn wait):
  ssh: can't connect to remote host (127.0.0.1): Connection refused
  -> the client raced sshd's BIND, not a data path. Load-dependent, and
     every suite failure is a session that produced nothing, across four
     different kex/cipher combos -- the crypto is not the variable.

fixes (test harness, not client):
  1. start_sshd retries up to 3 ports when sshd loses the spawn race,
     instead of returning 1 -- which under `set -euo pipefail` killed the
     WHOLE suite with no output at all (the empty hunt lines).
  2. Every session/negotiation fail message embeds the captured client
     output (50 of them), so the next occurrence says what happened
     instead of a bare test name.
```

## The lesson that took three rounds to see

The evidence was always discarded: the suite's session tests redirected the client's stderr to `/dev/null`, and `start_sshd`'s only failure mode was a silent process death. "Unreproducible flake" was actually "unobserved infrastructure failure". Two changes make it observable: capture the client's output into the failure message, and make the one-shot `sshd -d` lifecycle retry instead of abort. The recorded discipline: **a flaky test is a failing test of the test**, and the first question is always "what did the failing run actually see?"

## Also in this round (the ultra-hardening it accompanied)

The Seatbelt sandbox landed with this hunt running underneath it — which is why the load existed at all. The sandbox, host-key pinning, and the key-buffer mlock are in `docs/architecture/the-ssh-session-runs-in-a-seatbelt-sandbox.md`; this doc is the flake autopsy. The suite is now 85 tests, 85/0 on release and ASan+UBSan; the resilient `start_sshd` and the 50 embedded failure messages are the permanent harness hardening.
