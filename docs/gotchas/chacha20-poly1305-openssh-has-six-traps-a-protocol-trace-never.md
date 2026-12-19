---
title: "chacha20-poly1305@openssh.com has six traps a protocol trace never shows"
kind: "gotcha"
summary: "Hand-written chacha20-poly1305@openssh.com fails with no useful error: fix the KDF session-id placement (first block only), the encrypted length field, AEAD padding alignment, the payload keystream offset of 64, and the tag on the wire — asyncssh's source is the arbiter."
tags: [ssh, chacha20-poly1305, kex, aead, debugging, asyncssh]
created: "2026-12-13T01:31:53.592Z"
updated: "2026-12-13T01:31:53.592Z"
---
Six defects kept `src/networking/ssh.c` from talking to OpenSSH while every input it could print (the exchange hash, the shared secret, the session id) was already correct. Each one is invisible in the protocol trace: the handshake completes, NEWKEYS is accepted, and the peer then answers `SSH2_MSG_DISCONNECT: Packet corrupt` or silently drops the connection.

## What each defect looks like from the outside

| symptom | actual cause |
|---|---|
| "Packet corrupt" on the first encrypted packet, session id and H provably correct | the KDF writes the session id into **every** block. RFC 4253 §7.2 puts it in the first block only: `K2 = HASH(K‖H‖K1)`, no session id. With a 64-byte chacha key the second block is the *length* key, so only the length is corrupt — which is exactly what the peer reports. |
| length field decrypts to 3.6 GB, then "connection closed by peer" | the 4-byte length is **ciphertext**. Decrypt it with the header key first to learn how much to read, and keep the ciphertext in place because the poly1305 tag covers it. |
| `padding error: need 28 block 8 mod 4` | with an AEAD cipher the 4-byte length is the additional data and is excluded, so `packet_length` itself must be a multiple of the block size. RFC 4253 aligns `4 + packet_length`; for chacha the rule is `packet_length % 8 == 0`. |
| tag never verifies although key and ciphertext are right | the payload keystream starts at byte **64**, not 32: implementations spend a whole 64-byte chacha block on the poly1305 key (they encrypt a zero block and keep its first 32 bytes) and the payload continues after it. |
| every reply discarded, "tag mismatch" | the 16-byte tag follows the body **on the wire**; reading only `packet_length` bytes and then subtracting 16 from the body eats 16 payload bytes and looks for the tag inside the ciphertext. |
| `MBEDTLS_ERR_ECP_VERIFY_FAILED` for a signature OpenSSL accepts | `ecdsa-sha2-nistp256` signs H *as a message*, so the digest handed to ECDSA is `SHA256(H)`, one hash further than H. |

## How to find this class of bug without guessing

A wrong byte in a hand-written transport gives no useful error, and sixteen builds of guessing produced sixteen identical failures. What ended it was an independent implementation of the same protocol that can be read and instrumented: `pip install asyncssh`, then monkeypatch `asyncssh.kex.Kex.compute_key` to print the server's `K`, `H`, session id and derived keys, and `asyncssh.crypto.chacha.ChachaCipher.__init__` to print the key it was given. Comparing those against the client's own dumps names the defect in one run, and `asyncssh/crypto/chacha.py` (40 lines) settles every framing question.

```mermaid
flowchart LR
    A[client dumps K, H, sid,<br/>sealed packet] --> C{diff}
    B[asyncssh server prints<br/>K, H, sid, derived keys] --> C
    C -->|same keys, different bytes| F[framing:<br/>keystream offset 64,<br/>tag on the wire,<br/>AEAD padding]
    C -->|different keys| K[KDF:<br/>session id first block only]
```

Two rig traps that cost time alongside it: `/etc/ssh/crypto.conf` on Darwin pins `KexAlgorithms ^ecdh-sha2-nistp256` and `Ciphers ^aes…`, and the `^` **overrides `-o`**, so a debug server must be started with `-f /dev/null` or it cannot offer curve25519 at all; and `sshd -d` accepts exactly one connection, so a test that probes readiness with a TCP connect eats the session it was about to use — wait for `Server listening` in the log instead.
