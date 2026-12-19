---
title: "The Ed25519 verifier shifts a negative value"
kind: "gotcha"
summary: "`tweetnacl_ed25519.h` does `c << 16` on a signed value — UB in a signature verifier; rewrite as a multiply and add `-fwrapv`, then run the suites under `SANITIZE=1`."
tags: [ssh, security, ed25519, undefined-behaviour, sanitizer, build]
created: "2026-12-13T16:54:12.828Z"
updated: "2026-12-13T16:54:12.828Z"
---
Running the client under UndefinedBehaviorSanitizer found what no amount of reading would: the vendored Ed25519 verifier shifts a negative value — `o[i] -= c << 16` in `src/networking/tweetnacl_ed25519.h:82` — and a left shift of a negative signed integer is undefined behaviour in C. Every ed25519 handshake aborted under UBSan.

```text
ed25519 handshake, SANITIZE=1 build:
  car25519(): o[i] -= c << 16        (c can be negative)
        -> UBSan: left shift of negative value -8891745
        -> abort on every ed25519 exchange

  o[i] -= c * 65536                  (with -fwrapv: wraps as tweetnacl intends)
        -> ED25519-OK, no report
```

## Why it matters for a signature check

TweetNaCl's `car25519()` carries with signed 64-bit arithmetic and relies on two's-complement wraparound. `-fwrapv` makes that wraparound defined, but it does **not** cover `<<`: the shift stays UB and a compiler may assume the negative case never occurs. In the function that verifies host keys, "the compiler optimises on a false assumption" is the worst place to have it. With `-fsanitize=undefined -fno-sanitize-recover=all` it aborts on the first ed25519 exchange.

The fix is two places, neither of them the algorithm: rewrite the shift as a multiply (which `-fwrapv` makes well-defined), and add `-fwrapv` to `build.sh`'s base flags with the reason beside it.

## How the instrumented build works

`SANITIZE=1 ./build.sh darwin-arm64` builds into `build/darwin-arm64-san/` with `-fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all -O1 -g` and **leaves `dist/` untouched** — an ASan binary installed as the release artifact would be a slow 14 MB surprise. `vendor/` stays uninstrumented, so the link stays fast while all of `src/` — every parser that touches attacker bytes — is instrumented.

## Result

- `tests/ssh-client.sh` under ASan+UBSan: **70 passed, 0 failed, 0 sanitizer reports** — handshake, ed25519/ecdsa/rsa host keys, rekey, six concurrent forwarded connections, exit-signal, hostile server.
- `tests/ssh-hostile.sh` under ASan+UBSan: **24 of 24 hostile inputs refused cleanly**, no report.
- Release rebuilt afterwards: `dist/darwin-arm64/bin/busybox` 6,648,064 bytes, no ASan runtime linked, all suites green.

That is the difference between "reviewed and looks right" and "executed against hostile input with a memory checker attached".
