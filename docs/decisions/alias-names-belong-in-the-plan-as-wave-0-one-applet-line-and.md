---
title: "Alias names belong in the plan as Wave 0 — one //applet: line, and only for names the model actually types"
kind: "decision"
summary: "GAP-CLOSURE-PLAN.md gained Wave 0/Track D: alias names are free as //applet: lines, but only shasum/md5-style names (and real pgrep/pkill, not pidof aliases) are worth adding; the 30-name GNU-prefix family had zero uses in 14 days."
tags: [aliases, applets, plan, pgrep, shasum, census, shadowing]
created: "2026-12-09T12:21:41.781Z"
updated: "2026-12-09T12:21:41.781Z"
---
`GAP-CLOSURE-PLAN.md` now carries a **Track D / Wave 0** for alias names. Every alias is one `//applet:` line, and `scripts/gen_build_files.sh` then makes `busybox --list`, `make install` and the dist symlink farm agree without new C.

## What the census says is worth a name

| name typed | we ship | invocations | calls | tier |
|---|---|---:|---:|---|
| `pgrep` | *nothing* (`pidof` is exact-name) | 172 | 134 | real applet |
| `pkill` | *nothing* (`killall` is exact-name) | 85 | 66 | real applet |
| `shasum` | `sha1sum`, byte-identical | 15 | 15 | pure alias |
| `md5` | `md5sum` + BSD `MD5 (f) = …` form | 13 | 9 | alias + format |
| `gdate`, `gsed`, `ggrep`, … 30 more GNU-prefix names | the bare names | **0** | 0 | do not add |

The GNU-prefix family — what everyone assumes a macOS user has — never appeared once in 14 days.

```text
name typed by the model          what busybox does with it now
├── shasum f  ────────────────►  host Perl script   ──►  tier 0: //applet: line, same bytes as sha1sum
├── md5 f ────────────────────►  host BSD md5       ──►  tier 1: oddname + BSD output helper
├── pgrep -f / pkill ─────────►  host pkill/pgrep   ──►  tier 2: small applet (pidof matches too narrowly)
└── gdate, gsed, ggrep, … ────►  host coreutils     ──►  nothing: 0 uses in 14 days
```

## The rule that keeps it honest

1. Ship the names **in the binary** (`busybox shasum` works in a `FROM scratch` image).
2. Link them into the **applet directory**, never into `bin/` beside a managed binary: every one exists on the host (`/usr/bin/pgrep`, `/sbin/md5`), and shadowing a working command is what this project's applet policy forbids.
3. `shasum`/`md5` may join the default core set — output is identical or strictly additive. `pgrep`/`pkill` stay opt-in: a matcher that differs from the host's in a *kill* path is not a default anyone should get, which is also why they are not `pidof`/`killall` aliases.

## The verify point that matters

`shasum FILE` and `sha1sum FILE` are byte-identical (checked: `f572d396…  f`), but `md5 FILE` is not — BSD prints `MD5 (f) = hash`. That is the difference between tier 0 and tier 1, and why the plan lists them separately instead of saying "add 40 symlinks".
