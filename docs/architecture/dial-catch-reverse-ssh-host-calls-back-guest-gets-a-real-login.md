---
title: "dial/catch reverse SSH: the host calls back, the guest gets a real login"
kind: "architecture"
summary: "dial --ssh serves the host's sshd -i over the callback; catch --ssh relays it to a loopback port for the operator's ssh client; one SSH connection per callback, loopback-only, double auth."
tags: [dial, catch, ssh, sshd, reverse-ssh, connect-back, tls-psk]
created: "2026-12-14T14:11:18.379Z"
updated: "2026-12-14T14:11:18.379Z"
---
`dial`/`catch` now carry a real SSH session in the reverse direction: the host connects back to a listening guest and the guest's operator gets a full SSH login to the host through that callback — the drop-in reverse-ssh shape the project notes called out as missing. Run `tests/reverse-ssh.sh` (22 checks, ~3 s, needs ssh-keygen or skips) after any change to dial, catch or sshd.

```text
host (behind NAT, egress-only)                    guest / operator (listening)
sshd reads ~/.ssh: host key (auto-gen 0600),      catch --ssh [-p CP] -k PSK [-L]
authorized_keys (publickey only)                 ...
dial --ssh -k PSK [-r] GUEST[:CP] [SSHD-ARGS]    TLS-PSK callback -> handshake -> identity pin
  -> serves `<busybox> sshd -i` over the channel   -> binds 127.0.0.1:RELAY (default 2222)
                                                     -> operator: ssh -p RELAY user@127.0.0.1
SSH bytes ride the existing RT_DATA frames both ways (rt_bridge unchanged)
```

## The three pieces

- **`sshd -i`** (src/networking/ssh.c): inetd mode — the old fork-child session block became `srv_session()` and is now shared by the listener and `-i`, which serves one session on stdin/stdout. The transport only reads and writes the global `fd`, so it works on a socket or a pipe pair.
- **`dial --ssh`** (dial.c): forces the pipe-style bridge, spawns `<self> sshd -i` on ONE socketpair (see the fd gotcha below), passes any args after HOST to sshd, and exits when the session ends.
- **`catch --ssh [--ssh-port N]`** (catch.c): instead of attaching the operator's terminal, binds a loopback-only relay and bridges it to the callback. One local connection per callback; pair with `-L` for more sessions; `-M` is refused (the relay port would collide between forks).

## Semantics that are decisions, not accidents

- **One SSH connection per callback.** sshd cannot see the operator's client leave (dial's bridge is its peer), so when the channel ends dial closes the socketpair, gives sshd EOF, reaps it and exits. `-r` only retries until the callback is up — it must never spawn an unattended payload after a served session.
- **Loopback-only relay**: anyone who can reach the relay port gets the host, so it binds 127.0.0.1 only.
- **Auth is still double**: the TLS-PSK identity pin/allow-list gates the callback, and publickey-only SSH auth gates the session inside it. A wrong passphrase never opens the relay.
- **No half-close in ssh mode**: an SSH client closing its TCP connection must end the session; relaying a dead link "until the payload ends" would park it forever.

See [the fd and teardown gotchas](../gotchas/ssh-over-a-socketpair-three-ways-the-bridge-bites.md) for what broke on the way.
