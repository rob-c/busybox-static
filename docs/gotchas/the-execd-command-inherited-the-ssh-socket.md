---
title: "The exec'd command inherited the SSH socket"
kind: "gotcha"
summary: "An exec'd session command inherited the raw SSH socket — writable transport access — fix by closing everything past 0/1/2 before execvp like OpenSSH and asserting /dev/fd counts against the local baseline; the same pass fixed the SIGCHLD counter race that could wedge the connection cap."
tags: [sshd, security, file-descriptors, exec, signal-race, sigchld, testing]
created: "2026-12-14T13:37:56.203Z"
updated: "2026-12-14T13:37:56.203Z"
---
The ultra-hardening pass asked one question the interop tests never had: *what can the exec'd command see?* The answer was the raw SSH socket — and the general rule it teaches applies to any server that execs untrusted programs.

```text
session child                    exec'd command
--------------                   ------------------------
fd 0 = pipe to command      →    fd 0 = pipe        (dup2, intended)
fd 1 = pipe from command     →    fd 1 = pipe        (dup2, intended)
fd 2 = errpipe               →    fd 2 = errpipe     (dup2, intended)
fd 3 = SSH session socket    →    fd 3 = INHERITED   (the bug)
fd 4 = log file              →    fd 4 = INHERITED   (the bug)
...                              ...

after the fix: close(3 .. _SC_OPEN_MAX) before execvp
→ the command holds exactly 0, 1, 2 — plus whatever the OS
  loader itself opens (macOS dyld opens two; they are the
  loader's, not the server's, and appear in any exec'd process)
```

A command that can *write* the session socket can inject its own packets into the encrypted transport — the server's careful packet layer would happily frame and MAC whatever a "user command" hands it, because the write goes through the same fd the transport uses. And even a read-only command holding the socket breaks EOF semantics: the TCP connection outlives the session that owns it. OpenSSH closes the whole table past 0/1/2 for exactly this reason; the minimal server now does the same in the spawn child, before execvp.

## How to assert fd hygiene in a test

Counting `/dev/fd` in the exec'd child is the right probe, but the baseline is OS-specific: a freshly exec'd process on macOS shows five fds (0,1,2 + the loader's two) and on Linux four (the fourth being `ls`'s own dirfd when it lists /proc/self/fd). So the assertion is *relative*: `ls /dev/fd | wc -l` inside the exec'd command must be ≤ the same count in a local shell. Before the fix the child showed six against a local five; after, they match.

## The companion bug: the SIGCHLD counter race

The same pass found the listener's live-children count (the 64-connection MaxStartups cap) being incremented in the accept loop and decremented in the SIGCHLD reaper — two read-modify-writes with no atomicity. A signal landing between the increment's read and write loses the decrement; after enough lost updates under a connection storm the cap wedges at "too many connections" forever, a self-inflicted denial of service. The fix is the textbook one: block SIGCHLD across fork-and-increment (sigprocmask), restore the mask in both parent and child — the child also inherits the blocked mask, which it must not keep — and type the counter `volatile sig_atomic_t`. The suite asserts 25 rapid sessions against one listener all succeed, plus a 100-connection storm in the hostile corpus that must leave the listener's PID untouched.
