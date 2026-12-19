---
title: "The ssh session runs in a Seatbelt sandbox"
kind: "architecture"
summary: "The ssh client sandboxes its whole post-auth session with macOS Seatbelt by default: no file opens, no exec, no fork — only the socket. Pre-opened fds still pass file denials (measured), mmap needs the mach bucket, and the op is file-ioctl without a star; -o Sandbox=no opts out."
tags: [ssh, security, sandbox, seatbelt, macos, hardening, sbpl, testing]
created: "2026-12-13T22:01:15.685Z"
updated: "2026-12-13T22:01:15.685Z"
---
The last hardening layer a network-facing client can add: after authentication, the ssh process is no longer allowed to touch the filesystem, exec, or fork — the entire hostile-peer parse surface runs inside a macOS Seatbelt sandbox, on by default.

```text
pre-auth (unsandboxed)              post-auth (seatbelt, default on)
  load key file                       allow network-outbound      (the socket)
  read/write known_hosts              allow file-ioctl            (tty raw mode)
  getaddrinfo, connect                allow syscall-unix          (poll/clock/exit)
  entropy fd opened                   allow syscall-mach          (mmap: malloc)
                                      allow mach-lookup           (malloc, mDNS)
                                      allow /dev/urandom         (rekey entropy)
                                      [+ bind/inbound + resolv.conf/hosts when -L]
                                      deny file-read*             no new opens
                                      deny file-write*
                                      deny process-exec
                                      deny process-fork

a parser escape in the session loop now has: no files to read, none to
write, nothing to exec, no child to spawn. The socket is all that's left.
```

## What was measured before a line of profile was written

- **Reads and writes through already-open descriptors are not path-classified**: a pre-opened `/dev/urandom` fd still reads, stdout redirected to a *file* still writes, under `deny file-read*/file-write*`. This is why the profile needs no path literals — and why it must be applied *after* every open the session will ever do (key, known_hosts, entropy).
- **`mmap` is in the mach bucket**: without `syscall-mach` + `mach-lookup`, a 1 MB malloc SIGTRAPs. `syscall-unix` alone is not enough.
- **Op names**: `process-output*` and `file-ioctl*` do not exist on this OS ("unbound variable" from the SBPL compiler); `file-ioctl` (no star) is real and is what `tcsetattr` needs — without it, tty raw mode gets EPERM.
- **Enforcement**: `open("/etc/passwd")` under the shipped profile → denied (standalone probe).

Placement: after `do_auth()`, before the session/tunnel split — both paths (exec session and `-L` tunnel) get it, and nothing after that point opens a file. Getting it there took two wrong landings first (the TR macro is defined *after* the prototype block; and the file has two `recv_kexinit()` call sites from an earlier round) — check what surrounds an insertion point before believing a line number.

## The policy decisions, stated rather than implied

- **Default on, fail-open-with-loud-warning** (default): if `sandbox_init` ever fails — an OS update dropping the deprecated API — the client still works, every other hardening layer still holds, and the failure is printed. **`-o Sandbox=yes` flips it fatal**: a user who demanded the sandbox gets it or an error, never a silent downgrade. `-o Sandbox=no` opts out.
- **Forwarding widens the profile minimally**: loopback bind/inbound, plus `/etc/resolv.conf`+`/etc/hosts` because a `-L` target can be a hostname and its DNS happens on demand. An escapee can still connect outbound (the forward needs it) — full confinement there is privilege separation, which this client does not do; recorded as a known boundary.
- **Linux is a documented no-op**: seatbelt does not exist there; the function compiles to a trace line. A seccomp filter is the recorded follow-up.

## Proof it holds

The entire suite runs *inside* the sandbox — command output, exit statuses, TOFU writes (all pre-sandbox), rekey (entropy through the allowed `/dev/urandom`), six concurrent forwarded connections (bind/inbound) — 85/0 on release and on ASan+UBSan, whose shadow-memory mappings survive the profile. `tests/ssh-client.sh` section 13 asserts the trace line, the escape hatch, and both `HostKeyAlgorithms` pinning outcomes (satisfied pin connects; unsatisfiable pin dies naming the pin). The `linux-arm64` cross-build stays green with the `__APPLE__` guard.

Also in this round: the raw key-file buffer is `mlock`ed during parsing (munlock at every zeroize site), completing the no-swap story.
