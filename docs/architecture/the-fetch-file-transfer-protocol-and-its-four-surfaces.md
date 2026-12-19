---
title: "The fetch file-transfer protocol and its four surfaces"
kind: "architecture"
summary: "One fetch protocol behind four surfaces: the fetch applet, ssh --get/--put via the sshd \"fetch\" subsystem, and dial --fetch / catch --fetch over the TLS callback."
tags: [fetch, file-transfer, ssh, dial, catch, reverse, subsystem, sha256]
created: "2026-12-14T15:36:36.684Z"
updated: "2026-12-14T15:36:36.684Z"
---
The `fetch` feature is one small line-framed file-transfer protocol (src/networking/fetch.h) exposed through four surfaces, so a file can be moved over whichever channel already reaches the machine: the applet itself (stdio `--serve`, or `get|put HOST PORT PATH PATH` over TCP), the ssh client (`ssh --get R L` / `ssh --put L R`, spoken inside an SSH "fetch" subsystem), and the connect-back pair (`dial --fetch` serves it over the TLS callback, `catch --fetch get|put PATH PATH` runs the one-shot client against a loopback-only relay). Digests (SHA-256) are verified at BOTH ends, failed PUTs are unlinked, and the sshd subsystem child is a fork like exec (no PATH lookup, exit status becomes the channel's exit-status). The patch ownership is split: 0141 (regen-fetch-patch.sh) carries fetch.c/fetch.h + the appletlib discovery rows; the ssh.c side is folded into 0128 and the dial/catch side into 0113 by their regen scripts.

## Protocol

```
GET <path>\n                          ->  DATA <size> <mode>\n <size bytes> OK <sha256hex>\n
                                          or ERR <one line>\n
PUT <path> <size> <mode-octal>\n      ->  OK\n ... <size bytes> ... -> DONE <sha256hex>\n
                                          or ERR <one line>\n
```

Bodies are counted byte streams between the newline-framed control lines; every path off the wire must pass `fetch_path_ok` (printable, single line). PUT paths cannot contain spaces (space-delimited request line) — documented, deliberate.

## Where each piece lives

```mermaid
flowchart LR
    subgraph applet["fetch applet (fetch.c)"]
        A["--serve (stdio)"] 
        B["get/put over TCP (fetch_get_fd / fetch_put_fd)"]
    end
    subgraph ssh["ssh --get/--put (ssh.c do_fetch)"]
        C["session channel + subsystem request\nline/body state machine on CHANNEL_DATA"]
    end
    subgraph rev["connect-back (dial.c/catch.c)"]
        D["dial --fetch: spawns <self> fetch --serve\nover a socketpair bridged to the TLS callback"]
        E["catch --fetch: loopback relay + one-shot\n<self> fetch get/put 127.0.0.1 PORT child"]
    end
    F["fetch.h: fetch_serve_fd / fetch_serve_get\nfetch_serve_put / fetch_sha_*"]
    A --> F
    C -->|same protocol over the channel| F
    D --> A
    E --> B
```

- `ssh --get/--put` opens the local file BEFORE auth (an open fd passes the seatbelt sandbox's file denials, preserving the sandboxed posture), pulls `--get/--put` out of argv by hand BEFORE getopt (getopt would reject them, and this client's getopt permutes — tests pass real options after HOST on purpose).
- `dial --fetch` conflicts with `--ssh` (separate runs), takes no program arguments, one connection per callback; `catch --fetch` conflicts with `--ssh` and `-M`, and its exit status is the fetch child's.
- Tests: tests/fetch-transfer.sh (34 checks) covers all four surfaces plus digest/mode/failure residue and a 5 MB window-adjust transfer through the whole chain.
- Patches: ./scripts/regen-fetch-patch.sh -> patches/0141-fetch-file-transfer.patch (new files + appletlib rows only; run regen-ssh-patch.sh and regen-dial-catch-patch.sh too — they fold the ssh.c and dial/catch sides into 0128/0113).
