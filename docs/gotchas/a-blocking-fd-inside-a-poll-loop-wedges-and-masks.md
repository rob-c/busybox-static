---
title: "A blocking fd inside a poll loop wedges it, and hides the array bugs too"
kind: "gotcha"
summary: "A blocking fd wedges a poll loop inside one syscall and masks its own bugs — sshd's blocking stdin pipe hid a pfd[4] overflow for a whole round until a hostile flood case caught the stall."
tags: [poll, nonblocking, pipes, sshd, pollfd, eagain, backpressure]
created: "2026-12-14T19:27:09.971Z"
updated: "2026-12-14T19:27:09.971Z"
---
Every fd a poll loop arms must be non-blocking before it enters the loop. A blocking fd inside a poll loop does not fail gracefully — it wedges the whole loop inside one `read()`/`write()`, and while it sits there it *masks its own capacity bugs*: the wedged path never gets far enough to arm the other fds, so an undersized `pollfd` array can survive every test for rounds.

## The sequence, measured

The sshd session pump (`src/networking/ssh.c`, `srv_pump`) arms up to five fds — the transport socket, the child's stdout, stderr and stdin pipes, and the SIGCHLD self-pipe — but its array was `struct pollfd pfd[4]`, and the stdin pipe was blocking. The blocking pipe hid the off-by-one for a whole round:

1. Round 12's design: a client that pushes channel data past the 2 MB receive window must have its violating packet **read** and the connection **die** for it ("read-to-die"; the socket stays armed so the violation is never left unread in the kernel buffer).
2. The pipes lost their non-blocking flags in a later refactor of `srv_spawn`. Nobody noticed: `srv_flush_in`'s opportunistic `write()` to a full pipe just *blocked*, which drains the queue eventually and looks like backpressure.
3. The hostile corpus caught it: `window_violation_flood` (100 × 32 KB raw DATA on a 2 MB window) failed three runs in a row — not a flake. Instrumentation showed the pump read exactly **3 packets**, then sat in `write()` forever; the socket stopped being serviced and the window violation was never read at all. The session didn't die — it stalled, which is the wedge class round 12 was built to prevent.
4. Fixing the non-blocking flags un-masked the second bug: with the queue now surviving to the next poll turn, all five fds armed at once and UBSan measured the `pfd[4]` write — an out-of-bounds stack write that had been unreachable while the wedge drained the queue first.

```mermaid
flowchart TD
    A["client floods 100 x 32 KB DATA past the 2 MB window"] --> B["pump reads packet"]
    B --> C["queue the bytes, try write() to child stdin"]
    C --> D{"pipe non-blocking?"}
    D -- "no: the regression" --> E["write() BLOCKS - pump wedged after 3 packets, socket never serviced, window violation never read = silent stall"]
    D -- "yes: the fix" --> F["EAGAIN = backpressure, queue keeps growing"]
    F --> G{"queued > SRV_RWIN?"}
    G -- "yes" --> H["die: client exceeded the channel window"]
    G -- "no" --> B
    E -. the wedge also masked .-> I["pfd[4] written as the 5th fd armed - UBSan: index 4 out of bounds"]
    F -. the fix un-masked .-> I
    I --> J["fix: struct pollfd pfd[5]"]
```

## The rules that fall out

- `ndelay_on()` (or `fcntl` `O_NONBLOCK`) every pipe end the parent keeps, at fork time, in **every** spawn helper that shares the plumbing (`srv_spawn` *and* `srv_spawn_fetch`) — the second copy is where the flag always gets forgotten.
- Treat `EAGAIN`/`EWOULDBLOCK` as backpressure, not an error: return with the queue intact so a size-bounded queue still grows to its enforcement point.
- Size the `pollfd` array by **counting the arms**, not by what the current test happens to reach: an fd that is only armed under a rare-but-reachable state (queued data + live child + unreaped) is exactly the one the array sizing forgets.
- A hostile case that goes red three consecutive times is a regression, not a flake. The flake rule is for *inconsistent* results.
