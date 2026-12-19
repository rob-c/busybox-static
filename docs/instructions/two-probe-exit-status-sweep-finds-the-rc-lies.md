---
title: "A two-probe sweep over every applet finds the exit-status lies"
kind: "instruction"
summary: "Sweep every applet with an impossible path and an undefined flag; any that prints on stderr and exits 0 is the documented rc-lie class. Seven more found and fixed; ed/sync are deliberate."
tags: [exit-status, audit, fdisk, lsattr, run-parts, netstat, rx, lsusb]
created: "2026-12-17T23:53:52.485Z"
updated: "2026-12-17T23:53:52.485Z"
---
Run every applet twice — once with a path that cannot exist, once with a flag no applet defines — and flag the cases where it prints something on stderr and still exits 0. 362 applets take ~45 s and it found seven more instances of the class the rule already covered.

```text
for each applet:  applet /nonexistent-audit-xyz   -> rc? stderr?
                  applet --bogus-audit-xyz        -> rc? stderr?
flag iff rc == 0 AND stderr non-empty
     fdisk      can't open '/typo'                    -> 1 (user-named device)
     lsattr     can't stat / reading: Inappropriate ioctl -> 1
     run-parts  /typo: No such file or directory      -> 1  (recursive_action: 0 = FAILURE)
     lsusb      /sys/bus/usb/devices: No such file    -> 1
     lspci      /sys/bus/pci/devices: No such file    -> 1
     netstat    4x /proc/net/*: No such file          -> 1 (only if nothing readable)
     rx         too many errors; giving up            -> was inverted: ok=1, fail=0
```

## What it found (all fixed)

| applet | printed | now |
| --- | --- | --- |
| `fdisk` | `can't open '/typo'` | 1 when the user named the device; `-l` over absent disks stays 0 |
| `lsattr` | `can't stat` / `reading …: Inappropriate ioctl` | 1 (matches GNU: no ext2 flags readable here) |
| `run-parts` | `/typo: No such file or directory` | 1 — note `recursive_action()` returns **0 for failure**; the first fix had the test inverted |
| `lsusb`, `lspci` | `/sys/bus/…: No such file or directory` | 1 when the sysfs walk failed |
| `netstat` | four `/proc/net/…` errors after a header | 1 only when *no* source could be read |
| `rx` | `too many errors; giving up` | `fflush_stdout_and_exit(n >= 0)` passed the boolean as the exit code: success exited 1, failure 0 |

## Deliberate exceptions, so the next sweep does not "fix" them

- `ed /typo`: prints `No such file or directory` and exits 0 on purpose — a missing file is a new buffer and `w` creates it. Matches GNU ed.
- `sync ANY`: `ignoring all arguments`, exit 0. A notice, not a failure.
- `brief`, `check` with no argument read stdin and succeed on empty input; `doctor` with no argument succeeds when the host is fine.
