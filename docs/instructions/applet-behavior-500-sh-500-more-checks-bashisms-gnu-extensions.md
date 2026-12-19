---
title: "applet-behavior-500.sh: 500 more checks for bashisms, GNU extensions and developer applets"
kind: "instruction"
summary: "Run tests/applet-behavior-500.sh (500 checks, ~8 s): ash bashisms, GNU text extensions, tar/cpio/zip, loopback wget/curl, lua bb.* and friends; exit 0 means all green."
tags: [testing, busybox, suite, applets, bashisms, coverage]
created: "2026-12-14T12:04:34.646Z"
updated: "2026-12-14T12:04:34.646Z"
---
`tests/applet-behavior-500.sh` adds 500 more behavioural checks, with zero overlap with `applet-behavior-250.sh` and the existing suites. Run it the same way; it takes ~8 s, needs nothing beyond 127.0.0.1, and its audit line fails the run unless exactly 500 checks execute.

```bash
./tests/applet-behavior-500.sh                     # defaults to dist/darwin-arm64/bin/busybox
# exit 0 + "applet-behavior-500: 500 pass, 0 fail (of 500 checks)"
```

```text
P shell bashisms   50  C-for, printf -v, mapfile, BASH_REMATCH, arrays, <<<, procsub <(),
                     let, shopt, pipefail, ${v^^}, ${v: -3}, getopts, trap USR1, SIGTERM->143
Q text extensions 62  sort -M/-V/-b/-c, cut -s/--complement, wc -m (UTF-8)/-L, expand,
                     fold -s, column, join -o, uniq -f, tr -c, grep -P (PCRE2 lookbehind),
                     grep -m/-L/-h, rg, od -N -j, xxd -i, printf %e/%*d/%q/%b, seq floats
R sed/awk depth   45  N, labels, c/i/r commands, GNU 1,~3 addr, =, -r; awk functions,
                     asort, srand determinism, RSTART, delete, keyed sums, ENVIRON, ORS
S files           60  find -newer/-empty/-delete/-exec +/\(-o\), xargs -0/-d/-r, cmp -l,
                     patch -R, stat %A/%y/%i, chown/chgrp, fallocate, mountpoint, ls -F/-t/-S
T archival        35  tar -z/-j/-C/--exclude/--strip/-O, cpio -o/-id, zip/unzip, -t on
                     bzip2/xz/lzop fixtures, gzip -l, uuencode -m roundtrip, multi-file sums
U numbers/dates   35  bc define/while/if/obase/e(1), dc k/r, date -d parse/@epoch/leap %j,
                     touch -t consistency, semver satisfies/sort -r, factor
V process/system  34  ps/-o, free, uptime, vmstat/iostat/mpstat, netstat, time, setsid,
                     renice, flock, getopt, run-parts, pkill -f, id variants
W network         15  ipcalc /12 /26 /31 -p pair + error path, httpd+wget, curl -I/-w
                     (200 and 404), nc -z open/closed
X developer apps  68  json --set/--delete/--gron/-t/--format, yq, toml, xml -s/--attr/--text,
                     csv quoting, jq -cS/keys/-n, gron --ungron, codec url-parse/hmac (vector),
                     sqlite (AVG/ORDER/.schema), sqlite3 alias, duckdb, mlr, scc, codestat,
                     outline, difft, bat, fd, ast langs, lua bb.* (10 checks)
Y second pass     96  shell expansion/arithmetic/flow, sed/awk/tr second layer, cp -R,
                     install overwrite, tar pipe, zip -r, kill -l, and applet tails
```

## Quirks these tests encode (beyond the 250-suite's four)

- `du` reports **0 blocks** for a directory containing only empty directories on APFS — give the fixture a file before asserting on sizes.
- `mlr` has no `--from`; pass files positionally (`mlr --csv cut -f a file.csv`).
- `awk -F'||'` is rejected ("bad regex '||'"); set `FS` from a BEGIN block for single-char separators and avoid multibyte-regex FS.
- `sqlite3` is a plain alias: output has no column header, unlike `sqlite`.
- HTTP response lines end with a real CR — `curl -I` headers need `tr -d '\r'` before exact comparison.
- macOS `/var` → `/private/var`: compare `realpath`/`readlink -f` outputs against another busybox resolution of the same target, never against `$TMPDIR`.
- busybox `time` output and `date -R -d @epoch` disagree about the local offset; the suite only tests `-R`-free forms.
