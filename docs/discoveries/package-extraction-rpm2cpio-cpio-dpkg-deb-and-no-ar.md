---
title: "Package extraction: rpm2cpio + cpio, dpkg-deb, and no ar"
kind: "discovery"
summary: "rpm2cpio, cpio, rpm -q and dpkg-deb are all built (ar is not); extract an RPM with rpm2cpio|cpio and a DEB with dpkg-deb, not dpkg, which has no -x and needs a dpkg database."
tags: [rpm2cpio, cpio, dpkg-deb, rpm, packages, recipes, ar]
created: "2026-12-09T13:13:48.530Z"
updated: "2026-12-09T13:13:48.530Z"
---
All the package extractors are here except `ar`. Verified on **both** builds — darwin-arm64 natively and linux-arm64 inside `debian:bookworm-slim` — against a real 160 MB aarch64 RPM (`pycertwiz-2.0.0-1.aarch64.rpm`) and a hand-built .deb. `CONFIG_CPIO`, `CONFIG_RPM2CPIO`, `CONFIG_DPKG_DEB`, `CONFIG_RPM`, `CONFIG_DPKG` are `=y` in both `.config`s.

```text
linux-arm64 in debian:bookworm-slim -> rpm2cpio rc=0 (160,684,408 bytes), cpio rc=0 (341 files)
darwin-arm64 natively            -> rpm2cpio + cpio -idm (340 files), rpm -qlp/-qip, dpkg-deb -c/-x/-e

pkg.rpm ──rpm2cpio──► cpio stream ──cpio -idm──► files      (340 files, rc=0)
        └─rpm -qlp (paths)  -qip (metadata)

pkg.deb ──dpkg-deb -c (list)  -x DIR (data)  -e D (control)  -f (fields)
        └─ dpkg (the installer) has no -x and needs /var/lib/dpkg/status
```

```sh
busybox rpm2cpio pkg.rpm > p.cpio && busybox cpio -idm < p.cpio
busybox rpm -qlp pkg.rpm ; busybox rpm -qip pkg.rpm
busybox dpkg-deb -c pkg.deb ; busybox dpkg-deb -x pkg.deb DIR
```

## Two traps

**`dpkg` is not the extractor.** `busybox dpkg` is the installer: `-i|P|r|--unpack|--configure|-l` only, and it bails without `/var/lib/dpkg/status` (`dpkg: can't open '/var/lib/dpkg/status'`). `dpkg -x` is an unrecognised option. `dpkg-deb` is the applet that lists and extracts.

**A cross-platform trap when checking this**: `dist/linux-arm64/bin/busybox --list` on a macOS host prints an exec error and looks like the applets are missing. They are not — run it in a Linux container before believing it.

**`ar` is compiled out** (`CONFIG_AR=n` in build.sh — upstream's long-name archives are unreadable by BSD/GNU ar). A .deb is an `ar` archive, so busybox alone cannot split one by hand; `dpkg-deb` parses it directly, so only the generic tool is missing.

Payload decompressors are all present for either format: `gzip/zcat`, `xz/unxz`, `bzip2`, `lzma/unlzma`, `lzop`, `zstd`, `uncompress`.

Traversal safety: `dpkg-deb -x` strips leading `./../../../../` from member names and then fails to open the stripped path, so a hostile .deb does not escape the target directory.
