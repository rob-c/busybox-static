---
title: "gen_build_files from the repo root writes an empty applets.h"
kind: "gotcha"
summary: "`sh scripts/gen_build_files.sh src src` from the repo root produces a 1-line applets.h and the build then blames applet_tables.c; run it from inside src as `. .`."
tags: [build, gen_build_files, applets.h, applet_tables, concurrent]
created: "2026-12-19T01:18:32.600Z"
updated: "2026-12-19T01:18:32.600Z"
---
`gen_build_files.sh SRCTREE OBJTREE` cds into OBJTREE first, so `sh scripts/gen_build_files.sh src src` run from the repo root looks for `src/src/include/applets.src.h`, silently fails, and writes a **one-line** `include/applets.h`. The next build then dies in `applets/applet_tables.c` with `use of undeclared identifier 'applets'`.

```text
cd /Users/rcurrie/src/busybox-static/src
sh scripts/gen_build_files.sh . .        # correct: srctree is "." relative to src
wc -l include/applets.h                  # ~680 lines with the port's applets
```

## Why it is easy to get wrong

- From the repo root the natural-looking form is `src src`, and it exits 0. The only symptom is an empty generated header, and the error it causes later (`applet_tables.c: use of undeclared identifier 'applets'`) points at the wrong file.
- The generator writes `"${dst}.tmp"` next to `dst` and only `mv`s when the content differs, so a race with another build can also leave a truncated table. Two agents building this tree at once makes both failure modes likely.
- After regenerating, delete the stale host tool or it keeps the old applet list: `rm -f build/<target>/applets/applet_tables build/<target>/include/applet_tables.h build/<target>/include/NUM_APPLETS.h`.

## The rule

Run it from inside `src` with `. .`, check `wc -l include/applets.h` before building, and treat "no applet named X after adding one" as this problem first.
