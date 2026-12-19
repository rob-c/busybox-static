---
title: "cpio restored setuid from an archive when unzip stripped it"
kind: "gotcha"
summary: "cpio -idm restored setuid/setgid from archive headers while unzip stripped them and tar restored perms only as root; the shared extractor now masks the privilege bits."
tags: [cpio, tar, unzip, setuid, archive, privilege]
created: "2026-12-18T11:05:23.672Z"
updated: "2026-12-18T11:05:23.672Z"
---
`cpio -idm` restored set-user-ID and set-group-ID from the archive header while `unzip` stripped them and `tar` restored permissions only as root — so the same hostile archive produced a setuid binary or not depending on which extractor the agent happened to use. Fixed once in the shared extractor: `data_extract_all()` masks the privilege bits off `file_header->mode`.

```text
member mode 04755 in the archive
   unzip -o   -> -rwxr-xr-x     (archival/unzip.c already stripped)
   tar -xf    -> -rwxr-xr-x     (only root restores perms at all)
   cpio -idm  -> -rwsr-xr-x     <- the outlier, and the one an agent reaches for
   after data_extract_all.c: all three -rwxr-xr-x, 0751/0600 still preserved
```

## Why a setuid bit out of an archive matters

`rpm2cpio vendor.rpm | cpio -idm` and `cpio -idm < vendor.cpio` read like unpacking. As root, the extracted file is setuid **root** and executable by anyone who later runs it — a privilege boundary that outlives the extraction and is invisible in the command that created it. As a non-root user the result is setuid-to-self (harmless), which is why this is easy to measure as "fine" and ship.

## The rule

- Strip `S_ISUID` and `S_ISGID` in the extractor every archive applet shares (`archival/libarchive/data_extract_all.c`), not in each applet: tar, cpio, rpm, dpkg-deb and ar all reach it.
- Keep the ordinary mode bits intact (a 0751 script stays 0751, a 0600 file stays 0600) — `--preserve-permissions` must still mean something.
- Device nodes are the same class: `mknod` from an archive header succeeds for root, so an archive can also plant `/dev`-style nodes inside a tree.
- Verify with the same archive through every extractor, and assert the *mode string*, not just the exit status: `tests/security-boundaries.sh` section I does exactly that for cpio, tar and unzip.
