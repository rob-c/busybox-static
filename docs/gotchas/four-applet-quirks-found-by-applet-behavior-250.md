---
title: "Four applet quirks found while writing applet-behavior-250"
kind: "gotcha"
summary: "xz/lzma only decompress (feed embedded fixtures); json needs -g to select (positional path ignored); pgrep -x misses busybox applet procs on darwin, use -f; timeout exits 143 not 124."
tags: [busybox, xz, json, pgrep, timeout, testing, darwin]
created: "2026-12-14T09:42:15.527Z"
updated: "2026-12-14T09:42:15.527Z"
---
Writing applet-behavior-250.sh pinned down four quirks of this busybox that all look like test bugs on first contact. None is a defect — each is documented behaviour that the suite now encodes — but anyone writing new checks against these applets will hit them.

```text
symptom while testing                    what is actually happening
xz -c f > out: usage printed,    -->    xz/lzma applets are decompress-only;
unxz/xzcat then fail                    decode an embedded base64 fixture first
json .a prints a=1 b=x (all      -->    positional paths are ignored; -g PATH
fields, not .a)                         selects and prints raw values
pgrep -x sleep: rc=1 while the   -->    comm is the full busybox path on darwin;
sleep clearly runs                       pgrep -f 'sleep 4' matches instead
timeout 1 sleep 3: exit 143, not  -->    timeout re-raises the kill signal;
GNU's 124                               assert "nonzero", not 124
```

This build's `xz`/`lzma` applets only decompress: `xz -c file > out` prints the `-d` usage and writes an empty file. Tests must feed them a real stream — the suite embeds base64 of Python `lzma.compress()` output (FORMAT_XZ and FORMAT_ALONE) and decodes with busybox `base64 -d`.

## json: only -g selects a path

The json applet ignores a positional path: `echo '{"a":1,"b":"x"}' | json .a` prints every top-level field (`a=1`, `b=x`), and `json -f FILE .path` does the same. Selection is `-g PATH`, which prints raw values (arrays one element per line): `json -g .a` → `1\n2`. The `key=value`-with-type-tag output is the default dump format, not a query result.

## pgrep -x cannot match a busybox applet process on darwin

A `busybox sleep 4` child has its full binary path as the comm name (ps -o comm= shows `/Users/.../busybox`), so `pgrep -x sleep` misses it — but `pgrep -f 'sleep 4'` matches the command line and finds it. The suite asserts rc via `-f`.

## timeout re-raises the kill signal instead of exiting 124

`timeout 1 sleep 3` dies by SIGTERM itself: the exit status is 143 (bash even prints "Terminated: 15"), not GNU timeout's 124. A suite that wants to assert the timeout fired must check "nonzero", not 124.

## Two smaller expectations worth knowing

`sha3sum` is SHA3-224 (digest of `abc` = `e642824c...`), and macOS `/var` is a symlink to `/private/var`, so `readlink -f`/`realpath` outputs must be compared against another busybox realpath result (or a basename), never a `$TMPDIR`-derived absolute path.
