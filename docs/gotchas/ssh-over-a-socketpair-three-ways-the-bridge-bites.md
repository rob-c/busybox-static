---
title: "SSH over the bridge bites three ways: the fd, the session end, the teardown"
kind: "gotcha"
summary: "sshd's transport needs one duplex fd (socketpair, not pipes); the bridge hides client exit so make it one-session-per-callback; setsid makes the teardown group-kill land. nc -z probes eat the one-shot relay."
tags: [dial, catch, ssh, sshd, socketpair, testing, teardown]
created: "2026-12-14T14:12:20.077Z"
updated: "2026-12-14T14:12:20.077Z"
---
Wiring SSH over the dial/catch bridge bit three times, each in a different layer — and all three look like "the session hangs" when you first meet them.

```text
symptom                                root cause                          fix
ssh bytes die instantly; sshd          the SSH transport reads AND writes   one socketpair, dup'd to
gets nothing back                      one global fd; stdin is a           stdin AND stdout; child
                                       read-only pipe                       setsid()s
session ends, dial reconnects          sshd cannot see the client leave    one SSH connection per
forever, spawning unattended           (the bridge is its peer), so a      callback: on channel end,
sshds                                  TLS close always "wins the race"    close the socketpair, reap,
                                       and looks like a dropped link        exit - never reconnect
pgrep finds a stuck sshd -i after      dial's teardown does kill(-child);  the setsid in fix 1 is what
the session                            without a group leader that is       makes the group kill land
                                       ESRCH and waitpid hangs on the
                                       still-alive sshd
```

## 1. The transport needs one bidirectional fd

`sshd`'s transport reads and writes the single global `fd`. dial's existing `-T` pipe mode spawns the program on two one-way pipes; pointed at that, sshd reads fine from fd 0 but every write fails. `dial_spawn_socket()` gives the child one `socketpair` fd on both stdin and stdout. This is also why `sshd -i` (inetd mode) works on a plain `fd = STDIN_FILENO` when the caller provides a duplex channel — and why an inetd test over `</dev/null` is a good cheap check.

## 2. Session end is indistinguishable from a link drop — so make it one-shot

When the operator's ssh client closes, catch sees TCP EOF and closes the TLS stream; dial sees "remote dropped". sshd meanwhile is still alive, because dial's bridge holds the socketpair open — sshd has no way to learn the client left. No amount of polling local fds can untangle "clean end" from "network flap" on dial's side. The honest semantics: one SSH connection per callback; dial exits when the channel ends and `-r` never applies post-session. Anything else spawns unattended sshds.

## 3. setsid is load-bearing in the ssh path

dial's teardown kills the child's process group. The PTY child always `setsid()`ed; the socketpair child initially did not, so `kill(-child)` was ESRCH, `waitpid` blocked on the live sshd, and dial hung holding it. The suite's "no leak after session end" check is what caught it.

## Two test-side traps on the same feature

- A `nc -z` readiness probe **consumes the one-shot relay**: catch `accept()`s the probe, tears the listener down, and the real ssh client gets connection refused. Wait on catch's `reverse ssh: connect with` log line instead — it is printed after bind, before accept.
- sshd args passed to `dial --ssh` must come **after HOST**: dial's getopt uses `+` semantics, so `-a FILE` before HOST is parsed as a dial option and dies on usage. The help text documents the order; the suite's `session()` helper enforces it.
