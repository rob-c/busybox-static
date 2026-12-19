---
title: "dial/catch identify payloads by PSK identity, pinned in the handshake"
kind: "instruction"
summary: "Payload identity is enforced exactly and by pattern, shown with -v, and keepalive armed; four traps recorded — mbedtls frees the identity after the handshake, fnmatch returns 0 on match, option bits are positional, rsync mtimes starve make."
tags: [dial, catch, tls, psk, identity, sysadmin]
created: "2026-12-12T22:38:37.241Z"
updated: "2026-12-12T22:38:37.241Z"
---
`dial`/`catch` now identify the payload: the PSK identity is enforced exactly (as before) **and** by pattern (`catch -a 'web-*'`), displayed with `-v`, and `dial --keepalive SEC` arms TCP keepalive so a half-open link is noticed instead of hanging a session. `tests/dial-catch.sh` is 19 passed / 0 failed, including four new checks that a matching identity gets a shell and a non-matching one does not.

## The four traps, all of which bit during this work

- **The PSK identity is only readable during the handshake.** `mbedtls_ssl_get_psk_identity()` reads handshake state that mbedtls frees when the connection comes up, so it returns NULL for a live session — and a NULL identity makes any allow-list pass everyone. It must be captured in `mbedtls_ssl_conf_psk_cb`'s callback (`src/libbb/bb_tls.c`), which is also where an exact pin belongs.
- **`fnmatch` returns 0 on a match.** `if (allow && !fnmatch(...))` refuses the *matching* payload and runs the wrong one — the worst possible polarity for a security check.
- **Option bits are positional.** Adding `--keepalive` as `1 << 13` collided with `-n` (sni), so `catch ... -n localhost` took the keepalive branch and parsed a NULL string → SIGSEGV. The letters must be counted in the getopt string, not guessed.
- **`rsync -a` preserves mtimes**, so `make` skipped the files just edited and ran a stale binary; `find src -name '*.[ch]' -exec touch {} +` before building fixes it.

## Where the pair stands for a sysadmin

Present and verified: TLS-PSK or mTLS, outbound-only connect-back, identity pin and allow-list, reconnect with backoff and max retries, HTTP-CONNECT proxy, PTY with window-size propagation, `-T` pipe mode, keepalive. Missing before it is a drop-in reverse-ssh replacement: a per-session audit log (`catch --log DIR`), concurrent payload handling (it serves one session at a time unless `-L`), and file transfer.

```mermaid
flowchart LR
  A["dial -i web-01"] --> B["TLS-PSK handshake, identity captured in the callback"]
  B --> C{"catch -a 'web-*'"}
  C -->|match| D["PTY bridged to the operator"]
  C -->|mismatch| E["refused, named, no shell"]
  B --> F["catch -v prints identity=web-01"]
```
