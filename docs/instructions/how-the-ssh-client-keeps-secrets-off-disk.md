---
title: "How the ssh client keeps secrets off disk"
kind: "instruction"
summary: "The ssh client now disables core dumps, mlocks its secrets, refuses permissive private keys (dies on -i, warns-and-skips defaults like OpenSSH) and reports failed TOFU writes loudly; setrlimit must sit after getopt or its trace is lost, and there are two recv_kexinit() call sites."
tags: [ssh, security, hardening, mlock, rlimit, permissions, tofu, testing]
created: "2026-12-13T20:37:59.356Z"
updated: "2026-12-13T20:37:59.356Z"
---
Memory safety was settled in earlier rounds; this round made the secrets themselves hard to reach: no core dumps, no swap, no copyable key files, and no silent failure of the one write that protects against MITM.

```text
threat -> where the secret would leak            -> the hardening
crash   -> core file: id key + session keys      -> setrlimit(RLIMIT_CORE, 0)
           + plaintext of the session               after getopt, before NEWKEYS
swap    -> swapfile outlives the process         -> mlock() on k_send/k_recv,
           (macOS swaps aggressively)               ks_send/ks_recv, id_ed_sk,
                                                    id_rsa, sess_id
file    -> a 0644 private key is a stolen one    -> refuse -i, warn+skip default
                                                    identities (OpenSSH parity)
TOFU    -> known_hosts write fails silently      -> "CANNOT record the host key
           -> user believes they're protected       ... the next connection will
              but are not                          not verify it" + session lives
network -> -L forward bound on *.* exposes the   -> binds 127.0.0.1 only
           port to the LAN                          (verified: lsof shows
                                                    127.0.0.1:18999 (LISTEN))
```

## The two placement traps (both measured)

`setrlimit(RLIMIT_CORE, 0)` first sat at the very top of `ssh_main` — where the `-v` trace is not parsed yet, so its success line vanished (a TR before getopt is a write to a closed faucet). Moving it after getopt fixed the trace — but the move first landed on the wrong `recv_kexinit()` call site: there are two, one inside `maybe_rekey()`. The correct home is `ssh_main`, after options and before the first NEWKEYS: no secret exists before the first NEWKEYS, so any point between getopt and kex is safe, and trace is live.

`mlock` on macOS needs no privilege for these sizes — measured: `secrets locked in memory (mlock)` appears at `-v`, and the suite asserts it. The one secret it cannot reach is the PSA key slot inside the vendored library's own storage; that limitation is written in the code comment, not left for a reader to assume. A container that forbids locking memory degrades loudly (`mlock failed (...)`: secrets may reach swap) and never fatally — the connection still works, `scrub_secrets()` still zeroizes at exit.

## Key permissions: refuse `-i`, skip defaults — OpenSSH parity, not a guess

OpenSSH hard-errors an explicit key with group/other bits and warns-and-skips a *default* identity so a stale `id_rsa` at 0644 cannot shadow a usable `id_ecdsa`. Doing only the first half would break real users with both keys present, so the client does both: `load_identity(path, optional)` — die on `-i`, `bb_error_msg` + return on a default candidate, and the default loop tries the next name. Both paths are suite assertions.

Consequence for test rigs: `openssl ... -outform DER` writes 0644, so every rig that feeds the client a DER now chmods it — the suite, the wire probe and the fuzzer all do, with a comment saying why.

## New fuzz surfaces, and a campaign mode

The permanent corpus grew 274 → 299 with the two parsers no round had attacked: 15 hostile `known_hosts` files (a 1 MB single line exercises the `fgets` splitting, NUL bytes, `@revoked`/`@cert-authority` markers, `|1|` hashed garbage, and a fully well-formed wrong key that must drive the HOST KEY MISMATCH path) and 10 hostile `-o` values (RekeyLimit boundaries including 2^64, unknown option names). `--random N` adds a byte-level campaign over all seven key formats — 1200 mutations ran clean: **1499 cases, 0 failed** under ASan+UBSan with the vendored crypto instrumented.

## Where things stand

`tests/ssh-client.sh` is now 79 tests (six hardening assertions in section 12: refusal, skip-and-fallback, core-dump trace, mlock trace, loud TOFU failure, session-continues), 79/0 on release and on ASan+UBSan; hostile corpus 24/24 both; net-tools 67/0/1, test.sh 201/0, new-applets 81/0. Still open, unchanged: the intermittent `aes256-ctr + ecdh-nistp256` flake (now self-documenting), and the feature gaps (-R/-D, agent, password auth) which are features, not hardening.
