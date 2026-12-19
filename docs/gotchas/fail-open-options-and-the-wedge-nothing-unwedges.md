---
title: "Fail-open options, an unwedgeable stall, and testing past auth"
kind: "gotcha"
summary: "authorized_keys options were parsed past and silently ignored (restrict meant full exec — fail-open, now refused loudly); the window arming let a violating packet sit unread so the session wedged instead of dying (socket now always armed)."
tags: [sshd, security, fail-open, authorized_keys, backpressure, deadlock, asyncssh, testing]
created: "2026-12-14T14:23:40.127Z"
updated: "2026-12-14T14:23:40.127Z"
---
The second ultra pass on the sshd found its bugs in the places interop tests never look: what a *restricted* key gets, what a *stalled* client does to a session, and what happens *after* authentication when raw sockets can no longer reach the parser.

```text
the fail-open (authorized_keys options):

  operator writes:      restrict ssh-ed25519 AAAA… comment
  first parser:         f0="restrict" not a type → f1="ssh-ed25519" IS a type
                        → authorize blob f2          ← silently ignores
  operator asked for:   "this key may do nothing but its forced command"
  operator got:         full exec, forever           ← fail-open

  the closed answer:    a server that cannot honour options must refuse
                        the key, loudly, with the line number

the wedge (window backpressure):

  old arming:   socket POLLIN armed only while  queue + PKTMAX < window
  violation:    client sends past the window
  old behavior: socket disarms at exactly-full → the violating packet is
                never READ → no die fires → pump waits on out/err forever
                → session wedged; nothing compliant ever unwedges it
  new behavior: socket always armed → the violating packet is read →
                srv_queue_data dies loudly (queue ≤ window + 1 packet)
```

## How to test past authentication

Raw sockets cannot reach the post-auth parsers — there is no way to speak the encrypted session without doing the kex honestly. The answer is a real client that can be made to lie: asyncssh's `connection.send_packet(pkttype, *args)` joins its arguments verbatim into the encrypted stream, so a hostile field is just a raw `bytes` value where an honest `String()` would go — a string whose length prefix claims 16 KB with 8 bytes behind it, DATA aimed at channel 999, a KEXINIT nobody negotiated for. The harness performs the full curve25519 kex and publickey auth with real keys, then injects. Two non-obvious requirements it discovered the hard way: every case needs a live channel that *stays* live (a bare `open_session()` sends a "shell" request — the server runs a real shell, which exits the instant its stdin pipe EOFs, and the session completes before any injection lands — so cases open `sleep 30` instead), and every case needs a timeout, because the first draft found a server that wedged instead of dying and the corpus hung with it.

## The two smaller finds

- The pump's `MSG_CHANNEL_EOF` handler never checked the recipient channel — an EOF aimed at channel 999 was silently accepted as stdin EOF. DATA and WINDOW were checked; EOF was the one that slipped.
- The exec'd command inherits the daemon's process group unless the session child calls `setsid()`: a Ctrl-C at the terminal sshd was started from killed running commands. Now each session is its own session and process group, and the suite asserts the command's pgid differs from the listener's.

## State

`tests/sshd-postauth.py` (10 cases, green on release and ASan+UBSan): each case asserts the listener keeps its PID, the expected refusal text appears in the server log, and a clean session still runs afterwards. `tests/sshd-suite.sh` grew to 30 (options refused loudly, `pwd` = `/`, pgid isolation). Full battery on both builds: client suite 91/0, sshd-suite 30/0, pre-auth hostile 22/0, post-auth hostile 10/0, client hostile 24/24, and the 7 MB backpressure test still passes with the always-armed socket. Linux builds green; live arm64 container: session at `/`, 1M-line backpressure, OpenSSH client.
