---
title: "Duplicate JSON key, non-executable suites, and missing cmp: four ways a green board lied"
kind: "gotcha"
summary: "`run -t -F json` emitted `started_unix_us` twice (invalid JSON, 25 surface-2k failures); also three suites were mode 0644, `cmp` is absent from almalinux:9, and a bare `{` in awk breaks on mawk."
tags: [json, surface-2k, tests, portability, awk, release]
created: "2026-11-29T03:06:08.590Z"
updated: "2026-11-29T03:06:08.590Z"
---
Two JSON producers wrote the same key, so `run -t -F json` emitted `"started_unix_us"` twice and the `json` applet rejected the whole object — 25 of surface-2k's 2 140 checks. Four suites also could not run at all for want of a mode bit or a missing `cmp`, and one awk pattern only worked on BSD awk.

```mermaid
flowchart TD
  A["run -t -F json"] --> B["tl_print_json():<br/>started_unix_us, stamp_ns, timeline"]
  A --> C["run object:<br/>started_unix_us, duration_ns, …"]
  B --> D["duplicate key"]
  C --> D
  D --> E["busybox json → INVALID_JSON<br/>25 surface-2k failures"]
```

## Rules that would have caught each of these

- **Additive-only JSON means never emitting a key twice.** `tl_print_json()` (the `-t` sub-object) and the run object both wrote `started_unix_us`. Cross-check with the binary's own validator: `busybox run -t -F json -- busybox true | busybox json` → `INVALID_JSON … duplicate key "started_unix_us"` at byte 1417. Keep `stamp_ns`/`stamp_res_ns`/`timeline` in the timeline block and leave `started_unix_us` to the run object.
- **A suite that is not executable silently never runs.** `tests/coreutils-parity.sh`, `tests/llm-support.sh` and `tests/xxd.sh` were `0644`, so `./tests/x.sh` returned 126 and a green board was a lie. `ls -l tests/*.sh` before a release; all must be `+x`.
- **Do not assume `cmp` exists.** `almalinux:9` has no diffutils, so every `xxd` round-trip check "failed" (62 passed / 23 failed). Fall back to the busybox under test: `command -v cmp >/dev/null || use "$BB" cmp -s`.
- **A bare `{` in an awk regex is not portable.** `awk '/^{"t":/'` makes mawk/bwk say `Invalid contents of {}`; write `[{]` instead. This cost Linux one `timeline-query` check while Darwin passed.
- **A slow suite is not a hung suite.** `tests/reaper.sh` needs about two minutes (50 checks, several deliberate multi-second sleeps). Killed at 110 s it looked like a deadlock in section E; run to completion it prints `reaper: 50 passed, 0 failed`.

## Verified after the fixes

`surface-2k` 2140/0, `xxd` 85/0/11 on Darwin *and* Linux, `timeline-query` 53/0 on both, `pty` 100/0, `reaper` 50/0.
