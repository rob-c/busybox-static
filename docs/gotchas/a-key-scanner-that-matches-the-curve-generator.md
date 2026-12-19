---
title: "A key scanner that matches the curve generator"
kind: "gotcha"
summary: "The SEC1 scalar scanner, reused on PKCS#8 keys, imported the P-256 generator's X coordinate as the private key — caught by a baseline (not mutations), fixed with a strict bounded DER unwrap; SANITIZE=1 now instruments the vendored crypto too."
tags: [ssh, security, parsing, ecdsa, fuzzing, sanitizer, mbedtls, testing]
created: "2026-12-13T19:56:24.305Z"
updated: "2026-12-13T19:56:24.305Z"
---
Rounds 1–4 attacked the PEER. Round 5 attacked the files the client is told to trust — and the key loader handed back the best bug of the whole audit: a parser that silently imported the P-256 **generator's X coordinate** as the user's private key.

```text
openssl PKCS#8 (EC), decoded DER:
  SEQUENCE PrivateKeyInfo
    INTEGER 0
    SEQUENCE AlgorithmIdentifier      <- explicit curve parameters live HERE
      ... 04 20 <generator X = 5ac635d8...> ...      <- pattern-shaped!
    OCTET STRING privateKey
      SEQUENCE SEC1 ECPrivateKey
        INTEGER 1
        04 20 <the REAL private scalar>              <- scanner must land here

the old heuristic ("first 04 20 + plausible tag wins"):
  SEC1 file      -> scalar first  -> correct by luck
  PKCS#8 file     -> params first -> imports the GENERATOR as the private key:
                    a valid key, cleanly loaded, that authenticates against
                    nothing -- no error, no crash, just silent wrongness.
```

## Why the fuzzer caught it and four code reviews did not

`tests/ssh-keyfuzz.py` runs a *baseline* first: every supported format, unmutated, must authenticate against a real asyncssh server. The PKCS#8 baseline failed — not with a crash (the memory safety was never in question; the scanner is bounded) but with `publickey authentication refused` on a key the server had *just accepted* in SEC1 form. A mutation-only corpus would never see it; you need the positive control. Every fuzzer harness should have one.

The chain the baseline pulled: the usage text claims PKCS#8 → the loader routes it to `mbedtls_pk_parse_key` → this vendor build has no PK/ASN.1 parser and fails everything with −0x3d00 (−15616) → so the feature never worked at all → routing it to the working SEC1 scanner instead exposed the generator bug above. The fix is a strict, subtraction-first DER walk (`der_hdr` + `load_pkcs8_ecdsa` in `src/networking/ssh.c`): unwrap the PrivateKeyInfo, RSA algorithm-OID refused with a message naming the conversion, and scan **only the inner SEC1 slice**. Raw-DER files peek at the element after the version INTEGER (SEQUENCE ⇒ PKCS#8, OCTET STRING ⇒ SEC1) so a bare `.p8.der` unwraps too. All seven formats now authenticate.

## The sanitizer build now sees the vendored crypto

`SANITIZE=1` exports `VENDOR_OPT`/`VENDOR_SAN` (consumed by `vendor/build-vendor.sh`'s compile line) so Mbed TLS, SQLite, PCRE2 and friends compile with the same ASan/UBSan flags: **48,103 sanitizer symbols in `libbb_vendor.a`**, 31,657 in the grammars dylib. Two traps to build it: the exports must happen *before* the vendor build runs (build.sh invokes it around line 488, earlier than the CFLAGS block — the first attempt exported too late and built a clean vendor), and the `libbb_grammars` dylib *links* need `${VENDOR_SAN:-}` too or every `__asan_*` reference is undefined (measured: link failure). Release builds never set the knob.

## The fuzzer's own gotchas (all measured, all now handled)

- A **blocking `subprocess.run()` inside `asyncio.run()` freezes the event loop** — the server never sends its banner and every case hangs at `connected to ...`. Subprocesses in an async harness must be `create_subprocess_exec` + `await`.
- A server handler that calls `process.exit(0)` in the same turn races the client's CHANNEL_REQUEST; sleep a beat first.
- Every baseline key's public half must be in the server's authorized list — a missing `.pub` reads as a client failure.
- `shutil.rmtree` does not remove a regular file; and argv cannot carry a NUL byte at all, so a `\0` spec case is untestable from Python.

## Where things stand

274/274 key-file and forward-spec cases clean on release *and* on the fully-instrumented build; `tests/ssh-client.sh` is 72/0/0 on both (test 72 is the `--quick` fuzz sample); hostile corpus 24/24 both; net-tools 67/0/1, test.sh 201/0, new-applets 81/0. One open item: an intermittent `aes256-ctr + ecdh-nistp256` suite failure under ASan (~2 of ~10 runs early, 0 of 11 since, and 0 of 120 targeted exchanges standalone) — the cipher tests now keep the client's `-v` trace and stderr in the failure message, so the next occurrence will name itself instead of vanishing into `2>/dev/null`.
