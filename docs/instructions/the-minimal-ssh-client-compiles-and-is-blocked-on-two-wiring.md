---
title: "The minimal SSH client compiles and is blocked on two wiring items"
kind: "instruction"
summary: "src/networking/ssh.c (~750 lines: curve25519, chacha20-poly1305, host-key verify) compiles clean but is gated off — busybox skips //config: for an existing Config.in, and the vendored Mbed TLS has no Ed25519 key type."
tags: [ssh, blocker, mbedtls, applet-registration, status]
created: "2026-12-12T23:35:59.844Z"
updated: "2026-12-12T23:35:59.844Z"
---
A working minimal SSH-2 client now exists in the tree as `src/networking/ssh.c` — **~750 lines that compile cleanly** (`ssh.o`, 14,016 bytes, against the vendored Mbed TLS) — and it is gated off (`//config: default n`) because two wiring blockers remain. The protocol code is real: banner exchange, KEXINIT build/parse with namelist matching, X25519 via `mbedtls_ecp`, exchange hash H, KDF expansion to 64-byte chacha keys, chacha20-poly1305@openssh.com AEAD framing with per-direction sequence numbers, host-key signature verification, and `known_hosts` checking.

## Blocker 1: the applet never reaches the applet table

Busybox extracts `//config:` / `//applet:` / `//kbuild:` from sources into `Config.in`, `include/applets.h` and `networking/Kbuild` — **but only when those files do not already exist**. Here they exist (the dial/catch work committed them), so `ssh.c`'s blocks are ignored, and hand-appending to `src/networking/Config.in` is rejected by its own lint (`networking/Config.in:1237 error: Overlong line`) even for a 63-character line. Fix: add the block where the generator would have put it (alphabetically, next to `config SSCANF`), matching the file's existing indentation exactly, then `lib-$(CONFIG_SSH) += ssh.o` in `src/networking/Kbuild` and `IF_SSH(APPLET(ssh, BB_DIR_USR_BIN, BB_SUID_DROP))` in `src/include/applets.h`.

## Blocker 2: this Mbed TLS has no Ed25519 key type

`PSA_ALG_PURE_EDDSA` is present but `PSA_KEY_TYPE_ED25519` is not — the vendored library was configured without Ed25519, so `psa_import_key()` cannot take an ed25519 host key or client key. Fix: enable `PSA_WANT_ALG_PURE_EDDSA` and the Ed25519 key type in the vendored PSA config, rebuild the vendor archive, then delete the `#ifndef PSA_KEY_TYPE_ED25519` fallback in `ssh.c` (it defines the PSA 1.1 value `0x1007` so the code compiles today). The alternatives without touching the vendor config are `ecdsa-sha2-nistp256` (mbedtls has it) or `rsa-sha2-256`, both of which the local OpenSSH offers.

```mermaid
flowchart LR
  A["src/networking/ssh.c (~750 lines, compiles)"] --> B{"applet registered?"}
  B -->|no: Config.in exists, generator skips it| C["wire Config.in + Kbuild + applets.h by hand"]
  C --> D{"host key + auth algorithm"}
  D -->|"ssh-ed25519"| E["needs Ed25519 in the vendored PSA config"]
  D -->|"ecdsa-sha2-nistp256 / rsa-sha2-256"| F["works with what is vendored today"]
  E --> G["then: userauth + channel exec, test against 127.0.0.1:22"]
  F --> G
```
