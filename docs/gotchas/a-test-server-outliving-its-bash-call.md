---
title: "A test server must not outlive (or die inside) its bash call"
kind: "gotcha"
summary: "A test listener started with shell & is reaped when the bash tool call ends — sometimes mid-test, reading as a crash that never happened; start sshd with busybox_job, and remember bare sshd is a valid server start that writes a host key into the real $HOME."
tags: [testing, sshd, busybox_job, harness, background-processes, ports]
created: "2026-12-14T13:28:27.447Z"
updated: "2026-12-14T13:28:27.447Z"
---
The sshd brought the "long-lived listener under a test harness" problem back, and the old `&` habit cost an hour of chasing a bug that did not exist. The rule is already in the harness docs, but this round added the sharpest variant of it.

```text
bash tool call:
  setup && start-server &      <- the & binds the WHOLE && chain
  client-test ...              <- runs immediately, possibly before setup
                                 (and $BB is unset in this shell scope!)

busybox_job tool:
  {"action":"start", "shell":"HOME=... busybox sshd -p N ..."}   -> J1
  ... test against J1 freely across many bash calls ...
  {"action":"stop","job":"J1"}
```

- A server started with shell `&` inside a bash tool call is reaped when that call ends — sometimes. The worst case is the middle one: it survives *just long enough* to accept one test connection, then vanishes, and the next test reads "Connection refused" and you go hunting a crash that never happened. Any listener a test needs across calls belongs in a `busybox_job`; anything else is a race against the harness's own cleanup.
- The `&` binds the entire `A && B && C` chain, not the last command. `mkdir && cd && BB=... && HOME=... $BB sshd ... & echo $!` backgrounds everything and runs `echo $!` before `mkdir` finishes — the pid file write fails, `$BB` is empty in the foreground shell, and the foreground `ssh` may resolve to the system ssh.
- Port hygiene for ssh tests: pick a fresh port per rig, and clean up by `lsof -t -iTCP:PORT -sTCP:LISTEN` + kill — never `pkill -f`, which matches the wrapper's own command line (the round-5 lesson, relearned here in one line).

## The usage-test trap

`busybox sshd` with no arguments is a *valid invocation* (port 22, like OpenSSH) — a harness that runs `busybox sshd | head -1` to print usage will actually START a listener and auto-generate `$HOME/.ssh/busybox_ssh_host_ed25519_key` in the real home. After any such slip: check `lsof -iTCP:22`, then remove `~/.ssh/busybox_ssh_host_ed25519_key*`. To probe this applet's presence, run `busybox --list | grep -x sshd` instead of invoking it.
