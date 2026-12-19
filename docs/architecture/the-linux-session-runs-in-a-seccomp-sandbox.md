---
title: "The Linux session runs in a seccomp sandbox"
kind: "architecture"
summary: "Linux now sandboxes the post-auth ssh session with a measured seccomp filter (no files, no exec, no fork, and connect denied); the derivation exposed that -L forwarding was always broken on arm64 — plain accept is ENOSYS and zig's musl routes accept4(flags=0) to accept."
tags: [ssh, security, seccomp, linux, sandbox, musl, accept4, testing]
created: "2026-12-14T00:46:27.496Z"
updated: "2026-12-14T00:46:27.496Z"
---
The macOS round sandboxed the session with Seatbelt; this round closes the recorded gap for Linux: a hand-rolled seccomp filter with the same policy, derived by measurement, proven in a native arm64 container. And the derivation found a bug older than the sandbox itself: `-L` forwarding never worked on linux-arm64.

```text
derivation (strace, alpine arm64 container, session + stdin + -L runs):
  observed client syscalls  ->  allow-list (measured, not guessed)
  clone/execve/wait4/kill/getppid  <- the `timeout` wrapper's noise: DENIED
  openat/execve                          <- the policy: DENIED (ERRNO EPERM)
  connect                                <- stricter than seatbelt: DENIED
       (post-auth the client only ever creates forward listeners; the
        -L target is resolved by the SERVER, RFC 4254 direct-tcpip)
  bind/listen/accept4                    <- only when -L is active
  wrong arch (x32-ABI bypass)             <- KILL_PROCESS
  everything else observed               <- ALLOW (read/write/poll/mmap/
        mlock/rt_sig*/ioctl/getrandom/futex/exit_group/...)

  BPF head (two measured traps are in it):
    LD offset 4  = arch       ; JEQ SB_ARCH, jump-over-the-kill on match
    LD offset 0  = nr        ; nr is at offset 0, arch at offset 4 -- the
                               first draft loaded offset 8 (the instruction
                               pointer) and every syscall became EPERM,
                               including exit_group: an unexitable probe.
```

## The pre-existing bug the strace exposed

The first tunnel test through the filter produced nothing — and so did `-o Sandbox=no`, exonerating the filter. `strace` named it: `accept(4, ...) = -1 ENOSYS`, 51,100 times. arm64 Linux implements only `accept4`, never `accept`; the libc wrapper calls the missing number and the poll loop spins forever while the tunnel silently serves nothing. `accept4(..., 0)` as the obvious fix failed identically — because zig's bundled musl routes `accept4(flags==0)` straight to `accept()`. The flags argument must be nonzero for the real accept4 path to run at all. `fwd_accept()` now uses `accept4(..., SOCK_CLOEXEC)` on Linux, plain `accept` elsewhere.

Two corollaries worth keeping: a silent spin-loop failure (poll ready, accept fails, loop) is indistinguishable from a hang unless something traces the syscalls; and `-L` on linux-arm64 was broken in every prior build — nothing ever pushed a connection through a tunnel on that platform until this round's test did.

## Why the bind address resolves at startup

A post-auth `getaddrinfo` needs `/etc/hosts` and `/etc/resolv.conf`, which neither sandbox allows; `resolve_fwd_bind()` pins the listener's address at option-parse time, and `do_forward()` binds a `sockaddr_storage`, never a name. This is also a small TOCTOU win: the bind address is fixed at launch. The forward *target* needs nothing: the client sends the hostname string to the server (RFC 4254 direct-tcpip) and the server resolves it.

## Verification, all in a native arm64 container against real sshd

- session, both streams, exit code 7 through the filter
- stdin piped through
- **rekey at RekeyLimit=16K, 6000 lines** — the entropy path survives
- **an HTTP fetch tunneled end-to-end through `-L`**: `TUNNEL-THROUGH-SECCOMP`
- enforcement, standalone probe with the identical filter: `open()` → EPERM,
  `fork()` → EPERM, writes flow, clean exit
- darwin unaffected and re-verified after the shared forward-path changes:
  85/0 release and ASan+UBSan (six concurrent forwards included), hostile
  corpus 24/24 both builds, net-tools 67/0/1, test.sh 201/0, new-applets 81/0
- linux-amd64 cross-build green (the second syscall table)

ASan builds skip the filter at compile time (`__has_feature`) with a `-v`
note: the sanitizer's own threads would violate it. Windows and other arches
fall through to the documented no-op.
