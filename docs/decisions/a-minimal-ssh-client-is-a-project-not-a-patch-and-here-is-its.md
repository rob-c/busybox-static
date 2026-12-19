---
title: "The minimal SSH client now ships in this build"
kind: "decision"
summary: "`ssh` is implemented and shipped: curve25519-sha256, chacha20-poly1305@openssh.com, ecdsa host keys, publickey auth, one session with exec, stdin forwarding and exit status — verified against OpenSSH 10.5p1 and asyncssh."
tags: [ssh, decision, crypto, chacha20-poly1305, interop]
created: "2026-12-12T23:11:10.100Z"
updated: "2026-12-13T01:05:00.000Z"
---
`src/networking/ssh.c` is a working minimal SSH-2 client: it authenticates to a real OpenSSH server with a publickey, runs a command, and returns its output and exit status. It was built as a decision to *ship* one rather than tell people to install OpenSSH, and it took eleven defects to get there — six of them in the encrypted packet layer, where the trace looks correct and the peer only says "Packet corrupt". Those six are written up in `docs/gotchas/chacha20-poly1305-openssh-has-six-traps-a-protocol-trace-never.md`, because they are the part that cannot be reasoned out from the RFCs.

## The scope, deliberately narrow

- `curve25519-sha256` key exchange, `chacha20-poly1305@openssh.com` transport,
  `ecdsa-sha2-nistp256` host keys and publickey auth, one session channel with `exec`.
- No SHA-1, no CBC, no `ssh-rsa`, no 3DES, no compression, no agent, no port forwarding,
  no scp/sftp, no config files, no `known_hosts` file: an unknown host prints its SHA256
  fingerprint and proceeds (trust on first use).
- The private key must be SEC1 DER. The vendored Mbed TLS has no PK/ASN.1 parser
  (`mbedtls_pk_parse_key` returns `MBEDTLS_ERR_PK_KEY_INVALID_FORMAT` for PEM and DER
  alike), so the scalar is pulled out of the DER and imported through PSA, and the applet
  prints the `openssl ec -outform DER` line to run when handed a PEM.
- `WITH_SSH=0` removes it; `tests/ssh-client.sh` starts a private sshd on loopback and
  covers the handshake, the host-key signature, auth, exec, exit status, stdin, large
  output and the refusals.

## What still is not there

Interactive shells (no PTY is requested and stdin is only forwarded when it is not a
terminal), rekey, multiple channels, and remembering host keys. Those are the next three
patches if they are ever wanted; none of them is needed to run a remote command.

## Why not Dropbear

The earlier reading — that a correct minimal client is a project too large to inline — was
right about the size (about 1,200 lines) and wrong about the alternative: Dropbear is
250 KB of C with its own build system and its own opinions about libc, which is exactly
the kind of dependency a single static binary exists to avoid.
A minimal modern SSH-2 client is not a busybox applet anyone can write in a turn: the smallest correct implementation is the binary packet protocol, KEXINIT negotiation, X25519 ECDH with key derivation, AEAD framing with per-direction sequence numbers, publickey auth signed over the session id, and a session channel with exec — roughly 1,000 lines for a client and 600 more for a server, every byte of it needing interop proof. This build has the primitives but not the protocol: **use OpenSSH (`/usr/bin/ssh`, 1,748,944 bytes, 10.5p1) or build Dropbear beside busybox**. Two hand-written drafts were deleted rather than shipped with placeholder framing.

## Both blockers are gone; what remains is ordinary debugging

1. **Registration**: `ssh` is now a real applet. `busybox --list | grep -cx ssh` → **1**, and the build links it (`networking/ssh.o`). The panels that have to be hand-edited because busybox's generator only writes them when absent: `src/networking/Config.in` (block beside `config CURL`), `src/networking/Kbuild` (`lib-$(CONFIG_SSH) += ssh.o`), `src/include/applets.h` (`IF_SSH(APPLET(...))`) and `src/include/usage.h` (`ssh_trivial_usage`/`ssh_full_usage`). Missing the last one gives `use of undeclared identifier 'ssh_trivial_usage'`.
2. **Ed25519 dependency**: replaced with **ECDSA P-256**, which this Mbed TLS implements natively (`mbedtls_ecdsa_verify` on `MBEDTLS_ECP_DP_SECP256R1`). `HK_ALG="ecdsa-sha2-nistp256"` for host keys; no vendor-config change is needed and nothing depends on a missing PSA key type.

What is left is a protocol bug, not a blocker: the client reaches the wire and dies parsing the first packet (`bad packet length 1081045093` = ASCII), plus the two stages after the transport (publickey auth, session/exec channel).

## The transport works up to the exchange hash, and H is the last wrong thing

Four defects were found and fixed this session, each by measurement:

1. **Two readers on one fd.** The banner was read byte by byte; the block read that replaced it had to keep its over-read, or the server's KEXINIT vanished. `rd()` now takes a pushback buffer first and tops up from the socket — it must *loop*, because the first version returned 1002 of 1036 bytes and looked like "peer closed".
2. **`-v` never armed**: it was tested as bit 3 where `v` is bit 4 of `"p:+i:o:Tv"`.
3. **`mbedtls_ecdh_compute_shared` cannot do Curve25519** (`BAD_INPUT_DATA`, -0x4F80 — Montgomery needs clamping the dedicated path performs). Replaced with `psa_raw_key_agreement(PSA_ALG_ECDH, …)` plus `psa_generate_key`/`psa_export_public_key` on `PSA_KEY_TYPE_ECC_KEY_PAIR(PSA_ECC_FAMILY_MONTGOMERY)`, which does.
4. **Byte order of K settled by experiment, not reading**: a Python client using `cryptography` completes the handshake and the server's ECDSA signature verifies only over `mpint(raw X25519 output)` — `mpint(reversed)` fails. OpenSSH's `sshbuf_put_bignum2_bytes()` treats the bytes it is given as big-endian, so the reversal must *not* happen.

The client now reaches `<- msg 31` and fails `mbedtls_ecdsa_verify` with `-19968` (`MBEDTLS_ERR_ECP_VERIFY_FAILED`), i.e. the ECDSA call and key load are right and **H differs from what the server signed**. The sig carries `r` as a 33-byte mpint (leading zero), handled correctly. So the remaining error is in the *inputs* to H — the suspects are `I_C` (the exact KEXINIT payload sent), `Q_C` (the PSA export), or `V_C` — and the way to settle it is to dump those three from the client and recompute H in Python from the client's own bytes (`/tmp/kexprobe.py` is the working reference: it verifies the server's signature when driven externally).

## State: transport verified end to end, key derivation blocked on a difference that cannot be seen from the outside

Against `sshd` forced to our exact algorithms (`-f /dev/null -o KexAlgorithms=curve25519-sha256
-o Ciphers=chacha20-poly1305@openssh.com`) the client now does the whole handshake and every
input to the key exchange is **provably** the same as the server's:

| fact | how it is proven |
|---|---|
| `H` is the server's exchange hash | the server's ECDSA signature verifies over `SHA256(H)` with `cryptography`, for this session |
| the K fed to the KDF equals the K inside H | the last mpint of the preimage and the KDF's K are compared byte for byte: identical |
| session id | equals H, as RFC 4253 requires for the first kex |
| our sealed packet | matches an independent RFC implementation (`cryptography` ChaCha20 + Poly1305) byte for byte: length field, ciphertext, tag |
| the algorithms | server log says `chacha20-poly1305@openssh.com` and `curve25519-sha256` |

And yet the server answers `sshpkt_disconnect: sending SSH2_MSG_DISCONNECT: Packet corrupt` for our
first encrypted packet, and sends nothing after its own NEWKEYS. Swept against that live oracle, all
failing identically: KDF letter pairs A/B, C/D, E/F; the two halves of the 64 derived bytes swapped;
six nonce layouts (sequence in `nonce[8..11]` big- and little-endian, `nonce[4..7]`, both 8-byte forms,
`nonce[4..11]`); sequence bases 0..3.

What would settle it from the outside: build OpenSSH from source with a debug print in
`kex_derive_keys`/`chacha_ivsetup`, or dtrace `chacha_ivsetup` and read the argument words off the
running server. That yields the server's actual key and nonce bytes; the diff then names the
defect in one run instead of the sixteen builds this cost.

## Eight defects found by measurement, all fixed

1. two readers on one fd → pushback buffer, and `rd()` must **loop** or it returns 1002 of 1036 bytes;
2. `-v` was bit 3 where `v` is bit 4 of `"p:+i:o:Tv"` — six silent rounds explained;
3. `mbedtls_ecdh_compute_shared` cannot do Curve25519 (`-0x4F80`) → `psa_raw_key_agreement`;
4. K's byte order: `mpint(raw X25519 output)` verifies, `mpint(reversed)` does not (measured);
5. **ECDSA verifies `SHA256(H)`, not `H`** — `ecdsa-sha2-nistp256` signs H as a message, so the digest handed to ECDSA is one hash further on; with `H` it returned `MBEDTLS_ERR_ECP_VERIFY_FAILED` for a good signature that OpenSSL accepted;
6. encryption flips **per direction**, not globally — the peer's NEWKEYS still arrives in plaintext;
7. `mbedtls_pk_parse_key` rejects both PEM and DER here (no PK/ASN.1 parser) → the SEC1 DER scalar is imported through PSA;
8. the first KDF block must include the **session id** (`K1 = HASH(K‖H‖X‖session_id)`).

## The newline is missing from the client's socket, not from the server

Further instrumentation narrows it again: `full_read()` is an ordinary function (`src/libbb/read.c:36`), the banner loop reads one byte per call, and the trace shows

```
banner-loop: line len 511, first bytes 53 53 48 2d, total 511   ("SSH-")
banner: SSH-2.0-OpenSSH_10.5                                    (printed after strpbrk on \r\n)
```

so positions 0..19 hold the banner text and **no byte in the first 511 equals `\n`**, while a Python client reading the same server gets `SSH-2.0-OpenSSH_10.5\r\n` and stops at byte 21. The loop therefore exits on `i >= sizeof(line) - 1` and swallows 485 bytes of the server's KEXINIT, which is why the next length read lands on `40 6f 70 65` ("@ope" out of `@openssh.com`).

The next step is one hex dump of the first 32 bytes the client reads (`bb_error_msg` over a `full_read(fd, blk, 32)` before the loop) — that distinguishes "the client's banner send and the server's reply are offset" from "the loop's comparison is wrong", and it is the only unresolved question in the transport.

## The defect, isolated to one test

Instrumenting the byte count showed the banner loop reading **511 bytes — its entire buffer — as a single "line"**, so it exited on `i >= sizeof(line) - 1` instead of the newline, on a stream where a proxy proves `\r\n` sits at byte 21. Everything after follows: the 485 swallowed bytes put the next 4-byte read inside the server's hostkey namelist, so the "packet length" came out as `40 6f 70 65` ("@ope", the start of `@openssh.com`) and the client died with `bad packet length 1081045093`.

Reproduce in one line: `./busybox ssh -v -o StrictHostKeyChecking=no 127.0.0.1` and read `raw hdr after 507 bytes: 40 6f 70 65`. The next step is to make the loop's `c == '\n'` test actually fire — the bytes are demonstrably there, so this is a bug in the read comparison, not in the server.

Also fixed on the way: `-v` was tested as bit 3 when `v` is the fifth letter of `"p:+i:o:Tv"`, i.e. bit 4 — every earlier run was silently untraced.

## Last evidence: the wire is right, the reader is not

A TCP proxy between the client and OpenSSH shows both streams byte for byte. The
client emits `SSH-2.0-busybox_1.39\r\n`, the server answers
`SSH-2.0-OpenSSH_10.5\r\n`, the client then sends a well-formed 200-byte KEXINIT
(`00 00 00 c4 | 05 | 14 | cookie | namelists…`), and the server replies with its
own KEXINIT: `00 00 04 0c | 09 | 14 | …` (1036 bytes, first namelist
`ecdh-sha2-nistp256,mlkem768x25519-sha256,…`). Replaying the same bytes from Python
is **accepted** by the server. The C client then dies with `bad packet length
1081045093` (`40 73 65 65`), i.e. it reads four bytes that are not the length field
— so the remaining defect is inside `pkt_recv()` in `src/networking/ssh.c`, not in
the protocol or the algorithm choices. Next step is one hexdump of those four bytes
inside `pkt_recv`.

## The design that was worked out, so it need not be rediscovered

- **Algorithms, and only these**: kex `curve25519-sha256` (RFC 8731), host key `ssh-ed25519` (RFC 8709), cipher `chacha20-poly1305@openssh.com`, mac `hmac-sha2-256` (ignored under AEAD, still listed), compression `none`, auth `publickey` ed25519. No SHA-1, no CBC, no ssh-rsa.
- **Message flow (client)**: banner → KEXINIT → KEX_ECDH_INIT(30) with Q_C → KEX_ECDH_REPLY(31) with K_S, Q_S, signature → verify signature over H → NEWKEYS both ways → SERVICE_REQUEST `ssh-userauth` → USERAUTH_REQUEST publickey (signed over `string(session_id) || byte 50 || user || service || "publickey" || TRUE || alg || pubkey`) → CHANNEL_OPEN "session" → CHANNEL_REQUEST "exec" → CHANNEL_DATA / EXTENDED_DATA(type 1) / EOF / CLOSE + exit-status.
- **H** = SHA256(string(V_C)‖string(V_S)‖string(I_C)‖string(I_S)‖string(K_S)‖string(Q_C)‖string(Q_S)‖mpint(K)).
- **KDF** = HASH(K_mpint‖H‖letter‖session_id), extended by HASH(K_mpint‖H‖K1..Kn‖session_id) when more bytes are needed; letters C/D carry the chacha keys (64 bytes each direction).
- **Two traps worth the whole exercise**: OpenSSH's chacha state is `constants|key|ctr(8B)|seq(8B)` while `mbedtls_chacha20_crypt` uses `constants|key|ctr(4B)|nonce(12B)` — pass counter 0 and put the 8 big-endian sequence bytes at `nonce[4..11]`, or nothing decrypts; and X25519 output is little-endian while SSH wants a big-endian mpint, so reverse the 32 bytes before encoding.

## The interop question is settled, by a probe that runs

`tests/ssh-interop-probe.sh [host] [port]` does the first two messages of the
protocol for real — version exchange, then a binary packet read and the ten
KEXINIT name-lists parsed byte by byte — and reports whether the server can
negotiate the minimal set. Against the OpenSSH 10.5 live on this box:

```
server banner : SSH-2.0-OpenSSH_10.5
kex            curve25519-sha256                 yes
hostkey        ssh-ed25519                       yes
cipher         chacha20-poly1305@openssh.com     yes
cipher(s2c)    chacha20-poly1305@openssh.com     yes
RESULT: interoperable minimum present on SSH-2.0-OpenSSH_10.5
```

It uses only bash's `/dev/tcp`, `dd` and `od` (bash 3.2 has no `mapfile`, so the
byte array is filled by a read loop). It does not authenticate and does not
claim to; it answers the question that has to be answered before packet-crypto
code is worth writing.

## What makes it a project rather than a patch

Interop proof against a live OpenSSH (10.5p1 is at `127.0.0.1:22` and key auth with `~/.ssh/id_ed25519` already works here), a corpus of malformed-input cases, crypto review of the AEAD and KDF code, and a server side (host key, `authorized_keys`, exec) that Apple's `ssh` can drive. Primitives are all present in the vendored Mbed TLS: `psa_sign_message`, `psa_verify_message`, `mbedtls_ecdh_compute_shared`, `mbedtls_chacha20_crypt`, `mbedtls_poly1305_*`.

```mermaid
flowchart TD
  A["want SSH from busybox"] --> B{"hand-rolled minimal SSH-2"}
  A --> C["build Dropbear beside busybox"]
  A --> D["exec /usr/bin/ssh"]
  B --> E["~1600 lines + interop harness + crypto review"]
  C --> F["proven server+client, ~200 KB, no work here"]
  D --> G["zero work, needs the OS"]
```
