---
title: "applet-behavior-250.sh: 250 checks for the under-tested applets"
kind: "instruction"
summary: "Run tests/applet-behavior-250.sh (250 checks, ~10 s): fixed digest vectors, embedded xz/lzma fixtures, loopback-only network; exit 0 means all green."
tags: [testing, busybox, suite, applets, coverage]
created: "2026-12-14T09:41:43.856Z"
updated: "2026-12-14T09:41:43.856Z"
---
`tests/applet-behavior-250.sh` adds 250 behavioural checks for the applets the targeted suites touch least (base32, sha3/384/512, tsort, factor, sum, crc32, bc, dc, cal, ipcalc, uuencode, the z* aliases, semver/json/yaml/toml/xml/csv/codec, plus ash, file-op and process semantics). It is self-contained, needs no network beyond 127.0.0.1, takes ~7–12 s, and its final audit line asserts that exactly 250 checks ran.

## How to run

```bash
./tests/applet-behavior-250.sh                     # defaults to dist/darwin-arm64/bin/busybox
./tests/applet-behavior-250.sh build/linux-amd64/busybox
# exit 0 + "applet-behavior-250: 250 pass, 0 fail (of 250 checks)"
```

## What is covered

```text
tests/applet-behavior-250.sh
  A digests      16  published FIPS/RFC vectors (sha1/256/384/512, md5, sha3-224, cksum, crc32, sum, md5sum -c)
  B encodings    14  base64/base32 vectors, uuencode/uudecode, od
  C binary text   8  hexdump, strings, rev, tsort (incl. cycle -> nonzero)
  D compression  20  gzip/bzip2/lzop/zstd roundtrips, xz/lzma from embedded base64 fixtures, zgrep/zdiff
  E text filters 16  head/tail/sort keys/uniq/cut/paste/tr classes
  F numbers      16  seq variants, expr, factor, shuf -e, printf formats
  G grep family   6  -o/-l/-w/-A1/-F and rg -c
  H sed/awk/sd  16  s///g, y, G, -i, a-command; awk arrays/gsub/OFS; sd
  I ash          18  arithmetic, ${} expansions, set -e, trap EXIT, local, IFS, glob
  J file ops     26  cp -a modes, rmdir -p, ln family, install, truncate, mkfifo, stat %a
  K find/misc    20  find -exec, xargs, which, diff/patch (dry-run, reapply-fails), split, dd
  L calc/dates   17  bc scale/obase/sqrt, dc, cal (leap day, -j), date -d @epoch
  M process      21  env, id/groups, nice, timeout, pgrep -f, pidof, kill
  N network      10  ipcalc vectors, httpd+curl on 127.0.0.1, nc loopback
  O agent tools  26  json -g, toml/yaml/csv -> json, jq, gron, sqlite, semver, codec, fzf, bat, tree, peek, writefile, uuidgen
  + audit            PASS+FAIL must equal 250, else the suite fails itself
```

## Where the expectations come from

Digests use the published FIPS/RFC vectors (`abc` and empty-string inputs), not this binary's own output; cksum/crc32/sum were cross-checked against Python's `zlib`/POSIX reference. System-dependent checks compare busybox against the host (`id -u`, `uname -s`, `date +%s` within 5 s) or busybox against busybox (`groups` vs `id -Gn`, `hostname` vs `uname -n`), so the suite stays green in Linux containers too. Ports for httpd/nc derive from `$$` and both ends run under the busybox `timeout` applet.

See the companion gotcha doc for the four applet quirks these tests pinned down (xz/lzma decompress-only, json -g, pgrep -f, timeout 143).
