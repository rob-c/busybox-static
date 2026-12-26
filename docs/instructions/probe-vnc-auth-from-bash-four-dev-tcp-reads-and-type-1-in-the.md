---
title: "Probe VNC auth from bash: four /dev/tcp reads, and type 1 in the list does not mean no auth"
kind: "instruction"
summary: "Probe VNC auth with raw /dev/tcp reads (`RFB 003.008`, type count, types, select type 1, SecurityResult); some servers advertise None then fail with \"Authentication failed\", so the type list alone proves nothing."
tags: [vnc, rfb, security, tcp, bash, dev-tcp, scan]
created: "2026-12-20T02:32:09.088Z"
updated: "2026-12-20T02:32:09.088Z"
---
Probing a VNC server's authentication from a shell with no client takes four raw reads, and the answer is frequently that the server lies: it lists security type 1 (None) and then refuses it with `Authentication failed`, so never report "VNC has no auth" from the type list alone — select type 1 and read the SecurityResult.

```text
read 12 bytes                  -> "RFB 003.008"
write "RFB 003.008\n"
read 1 byte                    -> number of security types (e.g. 01)
read N bytes                   -> the types (01 = None, 02 = VNC auth, 1e = Apple DH)
write \x01                     -> select type 1 (None)
read 4 bytes                   -> 00000000 = OK, 00000001 = failed
read 24 bytes                  -> 00000016 + "Authentication failed" (len-prefixed reason)
```

## Doing it in bash

```bash
exec 3<>/dev/tcp/192.168.1.15/5900
timeout 1 busybox head -c 12 <&3 | busybox tr -d '\r\n'
busybox printf 'RFB 003.008\n' >&3
timeout 1 busybox head -c 1 <&3 | busybox xxd -p       # type count
timeout 1 busybox head -c 2 <&3 | busybox xxd -p       # types: 0102 = None, VNC-auth
busybox printf '\x01' >&3
timeout 2 busybox head -c 4 <&3 | busybox xxd -p       # SecurityResult
timeout 2 busybox head -c 24 <&3 | busybox xxd -p      # reason string
exec 3<&-
```

Every read needs its own `timeout`: `busybox head -c N` blocks until N bytes arrive, so a server that offers fewer bytes than you asked for hangs the whole command until pi's deadline kills it (a 120 s TIMEOUT with the socket as the idle_wait proves it). Apple Screen Sharing answers `RFB 003.889` instead and offers a single type `1e` (Apple DH), so the 3.8 sequence does not apply to it.
