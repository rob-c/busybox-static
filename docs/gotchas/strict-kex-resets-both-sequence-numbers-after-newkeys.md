---
title: "Strict KEX resets both sequence numbers after NEWKEYS"
kind: "gotcha"
summary: "Advertising kex-strict-c-v00@openssh.com means both sequence numbers restart at 0 after NEWKEYS, so the first encrypted packet is seq 0; skip the reset and the peer reports Packet corrupt exactly like a wrong key."
tags: [ssh, strict-kex, terrapin, cve-2023-48795, sequence-numbers]
created: "2026-12-13T01:55:51.083Z"
updated: "2026-12-13T01:55:51.083Z"
---
Turning on `kex-strict-c-v00@openssh.com` changes the packet sequence numbers mid-session: once both sides have advertised the strict marker, **both sequence-number counters reset to zero after NEWKEYS**, so the first encrypted packet is sequence 0 rather than 4. Get that wrong and the peer rejects the first encrypted packet, which looks identical to a broken cipher key.

## What strict KEX actually obliges

- The client advertises `kex-strict-c-v00@openssh.com`, the server `kex-strict-s-v00@openssh.com`; the mitigation applies only when **each side sees the other's marker** in its KEXINIT key-exchange namelist.
- The KEXINIT must be the first packet received (sequence 0). Anything before it is a violation.
- Nothing but the key-exchange packets may arrive between KEXINIT and NEWKEYS: an injected `SSH_MSG_IGNORE`/`DEBUG`/`EXT_INFO` is exactly what Terrapin (CVE-2023-48795) exploits, to delete the extension-negotiation packets that decide whether extensions are in use.
- After NEWKEYS is both sent and received, both counters restart at 0.

```text
client                                    server
  KEXINIT          seq 0                KEXINIT          seq 0
  ECDH_INIT        seq 1
                                        KEX_ECDH_REPLY   seq 1
  NEWKEYS          seq 2     <-- reset -->  NEWKEYS      seq 2
  SERVICE_REQUEST  seq 0     <-- reset -->  (both sides restart at 0)
```

## Where this bites in a hand-written client

The reset has to happen *after* the NEWKEYS packet is counted, in both directions, and only when the marker was agreed. In `src/networking/ssh.c` that is two assignments next to the NEWKEYS exchange — `seq_out = 0` right after sending it, `seq_in = 0` right after receiving the peer's. Without the server's marker the counters must keep running, because a server that does not implement strict KEX keeps using the old numbering; doing it unconditionally breaks those servers instead.

The cheapest proof that the reset is right is behavioural, not cryptographic: with it, the first encrypted packet authenticates and the session reaches USERAUTH; without it, the very next thing the peer says is `SSH2_MSG_DISCONNECT: Packet corrupt` with no other information.

## How this was verified

- OpenSSH 10.5p1 on `127.0.0.1:22`: `strict kex agreed` → `strict-kex sequence numbers reset to 0` → publickey accepted → command runs, exit status travels.
- asyncssh 2.24.2 as a second, independent implementation: same two trace lines, then `SSH2_MSG_SERVICE_ACCEPT` decrypts correctly.
- `tests/ssh-client.sh` asserts both the negotiation and the reset, so a future rekey change cannot silently drop the mitigation.
