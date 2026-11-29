---
title: "Coreutils parity: date (including -f and RFC-3339), cut, seq, ln, uniq, dd, ls"
kind: "instruction"
summary: "date -d/-f/--rfc-3339, cut --complement, seq -f, ln -r, uniq -D, dd status=progress and ls --time-style now follow GNU semantics; 88 checks in tests/coreutils-parity.sh, patches 0025-0031 plus 0003."
tags: [coreutils, date, cut, seq, ln, uniq, dd, ls]
created: "2026-11-28T19:25:51.343Z"
updated: "2026-11-28T20:08:38.808Z"
---
Seven coreutils applets in this tree now accept what GNU users and scripted agents reach for: `date -d/-f/--rfc-3339`, `cut --complement`, `seq -f`, `ln -r`, `uniq -D`, `dd status=progress`, and `ls --time-style`. All of it is plain C over `mktime()`/`realpath()`, so musl and libSystem behave the same; `tests/coreutils-parity.sh` (88 checks) proves it on every target.

## date: GNU-style -d/-f strings, RFC-3339

`date -d` used to accept only fixed layouts (`@N`, `hh:mm`, `YYYY-MM-DD hh:mm`, the dotted and compact forms). It now also accepts, in any combination:

- ISO-8601: `YYYY-MM-DD`, `YYYY-MM-DD HH:MM[:SS[.frac]]`, with `T` instead of the space, and an optional `Z`/`±hh[:]mm` suffix. A timezone suffix is converted with a portable days-from-civil calculation, not `timegm()`.
- Absolute words: `now`, `today`, `midnight`, `noon`, `yesterday`, `tomorrow`.
- Relative steps after any base: `[+|-]N unit ...`, ending optionally in `ago`; units are `sec/min/hour/day/week/month/year` (plural and short forms).

Each step is applied to a broken-down `struct tm` and renormalised through `mktime()`, so `2023-01-31 1 month` is `2023-03-03`, `2020-02-29 1 year` is `2021-03-01`, and a DST day is 23 or 25 hours. Legacy layouts still parse (14-case comparison against the pre-patch binary: identical). `-D FMT` still wins.

`-f FILE` runs the same parser once per line and prints each result in the same `+FMT`/`-I`/`-R` format; `-f -` reads stdin, a bad line dies with `invalid date`, and `-d`/`-f` are mutually exclusive. The implementation loops back through the shared ts/localtime/display path instead of forking or re-execing (which cannot work on Darwin, where `CONFIG_BUSYBOX_EXEC_PATH` is `/proc/self/exe`).

`--rfc-3339=date|seconds|ns` and `--iso-8601[=SPEC]` are GNU's long spellings. RFC-3339 prints `YYYY-MM-DD HH:MM:SS+hh:mm` (space, not `T`) and `ns` adds nine digits; `--iso-8601` maps onto the existing `-I`. `ns` is nine zeroes because `CONFIG_FEATURE_DATE_NANO` is off in these builds.

```mermaid
flowchart LR
  S["-d STRING / -f line"] --> A{"starts with @ / word / YYYY-MM-DD?"}
  A -->|"@N"| B["epoch base"]
  A -->|"now/today/... "| C["word base"]
  A -->|"YYYY-MM-DD..."| D["ISO base<br/>+ optional TZ"]
  A -->|"digits, sign"| E["base = now"]
  B --> R{"rest non-empty?"}
  C --> R
  D --> R
  E --> R
  R -->|yes| F["[+|-]N unit ... [ago]"]
  R -->|no| G["mktime / tm_to_utc"]
  F --> G
  G -->|"failed"| H["legacy parse_datestr"]
```

## cut: --complement

`cut --complement -d: -f2` prints every field except 2. The range list is sorted and unioned first, so `-f1-2,2-3` complements the union; the gaps become the new list, which covers bytes, characters, fields and `-F` regex mode because they share one range list. Complementing everything prints one empty line per input line, like coreutils, instead of walking an empty list (the first version died with SIGBUS there).

## seq: -f FMT

`seq -f FMT` prints each value through exactly one `printf(3)` floating conversion, with flags, width, precision and `%%`. `%d`, two conversions, a format with no directive, and `-f` with `-w` are errors with coreutils' wording. `--equal-width` and `--separator=SEP` are long aliases for `-w`/`-s`.

## ln: -r / --relative

`ln -s -r TARGET LINK` stores a path that, resolved from LINK's directory, names the same file as TARGET resolved from the current directory. Both sides are resolved with `realpath()` before components are compared: without that, `getcwd()` reports `/private/tmp` on macOS and a target spelled `/tmp/...` produces a correct but absurd `../../../tmp/...` link. A dangling target keeps its basename (`../nope`); `-r` without `-s` fails with `--relative requires --symbolic`.

## uniq: -D

`uniq -D` prints every line of each duplicate group, where `-d` prints only the first. Matching lines are buffered until the group ends, so `-D -c` puts the 7-column count before each line and `-z` still NUL-terminates. `-d`, `-u` and `-c` are byte-identical to before. Adding `D` to the optstring shifted `f/s/w/i/z`; the enum was renumbered to match.

## dd: status=progress

`dd status=progress` writes one CR-terminated `N bytes (…) copied, T s` line per second to stderr, then a newline before the summary. The first line cannot appear before one second has elapsed, so a fast copy prints exactly what it printed before; `status=none` still silences everything. The hook lives in `write_and_stats()`, where `total_bytes` is already maintained.

## ls: --time-style

`ls --time-style=full-iso|long-iso|iso|locale|+FMT` (and the space form) prints the timestamp in the requested shape; `iso` prints the year instead of the clock for files older than six months, like coreutils, and the default/`--full-time` output is unchanged. This one could not be a table row: ls already uses all 32 bits of `option_mask32` and the 33rd is the ignored `-k`. The option is peeled off `argv` before `getopt32long()` runs, which keeps the bit map intact — if you ever add another ls long option, do the same or free a bit first.

## Verify

- `./tests/coreutils-parity.sh dist/<target>/bin/busybox` — 88 checks, `TZ=UTC0` where time matters, an isolated tree, no GNU tools required. It runs on all five Darwin binaries and inside `bb-scratch-linux-arm64`/`-amd64`.
- Patches `0025` (date), `0026` (cut), `0027` (seq), `0028` (xxd), `0029` (ln), `0030` (uniq), `0031` (dd); `0003` was regenerated for the `ln --relative` row and the `ls --time-style` code it owns. `patchcheck -d patches` → `checked=31 bad=0`; `tests/patch-reconstruct.sh` → 0 files differing.

## Not done, and why

- `find -newermt` is findutils and lives in `find.c`, owned by patch `0004` (58 files).
- `touch -d '1 day ago'` wants the date parser, which is applet-local; sharing it moves code into `libbb/time.c` (`0020`) and `libbb/Kbuild.src` (`0002`).
- `md5sum --ignore-missing`/`--strict` and `comm --total` are long-only and need shared-table rows plus handlers; the next `0003` regeneration is the place.
- `xxd -b/-e/-a` still need dump-engine work; the suite reports them as GAP.
