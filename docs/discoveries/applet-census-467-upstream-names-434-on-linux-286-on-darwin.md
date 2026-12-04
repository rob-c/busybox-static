---
title: "Applet census: 467 upstream names, 434 on Linux, 286 on Darwin — what was added"
kind: "discovery"
summary: "Census: 467 upstream applet names, 434 on Linux, 286 on Darwin. Added uncompress/unlzop/lzopcat; ar stays off because BSD ar cannot read its long-name archives; macOS auth/utmp tools need real ports."
tags: [applets, census, darwin, ar, uncompress, lzop, parity]
created: "2026-11-29T07:08:50.973Z"
updated: "2026-11-29T07:08:50.973Z"
---
A first-time busybox user expects a standard set; this tree deliberately runs a subset on macOS. Census method: extract every `IF_*(APPLET...)` name from `src/include/applets.h` (467 unique names), then compare with `busybox --list` and the build's `.config`. At the time of this audit the Darwin arm64 build had 286 applets (181 upstream names absent, 180 of them because the symbol is not in the Darwin `.config`) and the Linux build had 434 (33 absent).

## What was added

- `uncompress` (.Z), `unlzop` and `lzopcat`. The last two are aliases of the already-compiled `lzop` (`CONFIG_LZOP=y`), so they cost applet-table entries only; `uncompress` adds the unlzw decoder (~1.3 KB of text in total for all three, measured with `size -m`).
- All are enabled in `build.sh`'s `EXTRA_CONFIG` for every target, so a release build cannot silently lose them.

## Deliberately not added

- `ar`: upstream marks it `default n` ("needs to be improved to be able to replace binutils ar"), and the experiment confirms it — `ar r lib.a a.txt b.txt` produces an archive that `/usr/bin/ar t` lists as `a.txt/` and `/usr/bin/ar x` cannot extract (`a.txt/: No such file`). Long-name entries are written in a form BSD `ar` does not accept, so shipping it would break the cross-platform promise.
- Darwin-only auth/utmp/network tools a macOS user might notice: `passwd`, `su`, `login`, `chpasswd`, `adduser`/`addgroup`, `who`, `users`, `w`, `last`, `dmesg`, `arp`, `arping`, `traceroute`, `syslogd`/`logread`. They need PAM/DirectoryService, utmpx semantics, kqueue/BPF or privileged raw sockets; none is a config-only port.
- Linux-only kernel tools stay off by design: SELinux, MTD/flash, UBI, i2c, rfkill, `tc` (netlink), `mkfs.reiser`/`tune2fs`, `inotifyd`, `devfsd`, `ipc*`, module tools.

```mermaid
flowchart LR
  U["upstream: 467 applet names"] --> L["linux build: 434"]
  U --> D["darwin build: 286"]
  L --> A["absent: 33<br/>SELinux, MTD, tc, ar, .Z, lzop aliases"]
  D --> B["absent: 181<br/>all of the above + auth/utmp/net"]
  A --> X["added: uncompress, unlzop, lzopcat"]
  B --> X
  A --> R["rejected: ar (BSD ar cannot read it)"]
```

## Re-run the census

```sh
python3 - <<'PY'
import re
src = open('src/include/applets.h').read()
names = sorted({m.group(2).strip() for m in re.finditer(r'IF_([A-Z0-9_]+)\(\s*(?:APPLET[A-Z_]*)\(\s*([^,)]+)', src)})
en = set(open('/tmp/list').read().split())
print(len(names), 'upstream,', len(en), 'enabled,', len(set(names) - en), 'absent')
PY
```
with `/tmp/list` from `busybox --list`.
