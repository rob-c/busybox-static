---
title: "run's artifact root gained a uid suffix and three places still expect the old name"
kind: "gotcha"
summary: "run's default artifact root is now $TMPDIR/busybox-run-<euid> while the usage text and tests/plugin-reports.sh:94 still say busybox-run, so the plugin suite's R4 check fails on a missing timeline even though run writes it."
tags: [run, plugin-reports, artifact-root, tests, geteuid]
created: "2026-12-09T15:42:48.373Z"
updated: "2026-12-09T15:42:48.373Z"
---
`run`'s default artifact root is now `$TMPDIR/busybox-run-<euid>` (`src/coreutils/run.c:367`), but the usage text still advertises `$TMPDIR/busybox-run` (`run.c:40`) and `tests/plugin-reports.sh:94` still globs the old shape. That mismatch is the one failing check in the plugin suite.

```text
run.c:40    usage:  -D, --dir PATH  (default $TMPDIR/busybox-run)      <- stale
run.c:367   return xasprintf("%s/busybox-run-%u", t, geteuid());       <- actual
run.c:368   return xasprintf("/tmp/busybox-run-%u", geteuid());

tests/plugin-reports.sh:94   "$TMPDIR"/busybox-run/R*/timeline         <- globs the old name
```

```sh
./tests/plugin-reports.sh dist/darwin-arm64/bin/busybox     # 27 passed, 1 failed
grep: .../tmp/busybox-run/R*/timeline: No such file or directory
FAIL timeline.evidence_complete   want [40] got []

TMPDIR=/tmp/rt dist/darwin-arm64/bin/busybox run -t -T 5 -- /bin/echo hi
find /tmp/rt -type f    # /tmp/rt/busybox-run-504/R1/{stdout,stderr,meta,timeline}
```

## Why this bites

The root name carries `geteuid()`, so it is no longer a fixed string. Anything that hard-codes `busybox-run` — a test glob, the usage line, a script that reads a previous run's artifacts — finds nothing, and a missing *directory* reads like a broken `run` rather than a stale expectation.

## Where to look when this is yours to fix

- `src/coreutils/run.c:40` — the `-D, --dir PATH` usage line.
- `tests/plugin-reports.sh:94` — the glob, which should be `"$TMPDIR"/busybox-run-*/R*/timeline`.
- Any consumer outside this repo: pass `-D` explicitly instead of relying on the default, since the default now carries the uid.
