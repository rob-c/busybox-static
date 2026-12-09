---
title: "About 2,700 lines of this build cannot be covered on Darwin"
kind: "gotcha"
summary: "dpkg.c (root-only path), nmeter (/proc), tls_sp_c32 (x86), sv.c (not an applet) and tftpd (no inetd socket) make ~2,700 lines unreachable for the Darwin coverage gate."
tags: [coverage, darwin, unreachable, dpkg, nmeter, tls]
created: "2026-12-09T12:21:39.440Z"
updated: "2026-12-09T12:21:39.440Z"
---
Roughly 2,700 of this build's 117,042 instrumented lines are unreachable for a Darwin coverage run no matter how many tests are written, and knowing which ones stops a coverage push from chasing phantoms. `archival/dpkg.c` needs a real `/var/lib/dpkg/status` (the path is hardcoded) so every install path stops at that open unprivileged; `procps/nmeter.c` needs `/proc`; `runit/sv.c` is compiled but `sv`/`runsv` are not applets in this build; `networking/tls_sp_c32.c` is the 32-bit TLS arithmetic path and stays at 0% on arm64; `tftpd` is inetd-only and `udpsvd` cannot hand it a UDP socket on Darwin ("Address family not supported by protocol family"), while port 69 needs root.

## What that costs, measured

From the `--all` report of 2026-12-09 (71.99% overall, 84,258/117,042):

| file | lines | why unreachable |
| --- | ---: | --- |
| `archival/dpkg.c` | 1,203 | hardcoded `/var/lib/dpkg/status`; needs root (or a container) |
| `procps/nmeter.c` | 591 | reads `/proc`, absent on Darwin |
| `networking/tls_sp_c32.c` | 462 | 32-bit TLS backend, not selected on arm64 |
| `runit/sv.c` | 416 | `sv`/`runsv`/`runsvdir` are not in `busybox --list` |

That is 2,672 lines, about 2.3 points of the overall percentage. Two more are partially reachable and should be counted as such rather than as gaps: `networking/tftpd` (client paths only, see above) and `util-linux/mount.c` (listing and argument errors only without privileges).

## Check reachability before writing a suite

```sh
B=dist/darwin-arm64/bin/busybox
$B --list | tr ' ' '\n' | grep -x 'sv\|runsv' || echo "not applets"
grep -n 'var/lib/dpkg/status' src/archival/dpkg.c      # hardcoded path?
grep -n 'CONFIG_DPKG\|CONFIG_NMETER' build/darwin-arm64/.config
```

The same three questions — is it an applet, is the path hardcoded, does it need `/proc` or root — decided every "0% and stuck" file in this list.

```mermaid
flowchart LR
  A["file at 0% or low"] --> B{"in busybox --list?"}
  B -->|no| C["unreachable: not compiled as an applet"]
  B -->|yes| D{"hardcoded root-only path, /proc, or 32-bit backend?"}
  D -->|yes| E["unreachable on Darwin; cover in a Linux container instead"]
  D -->|no| F["reachable: write a cov suite"]
```
