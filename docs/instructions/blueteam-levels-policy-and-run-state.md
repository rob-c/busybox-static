---
title: "`blueteam` levels, policy file and run state: filter order, one syntax, delta"
kind: "instruction"
summary: "Filter controls in the order profile → level → disable → severity override (before the -s floor); keep one policy syntax for tuning and waivers; use the state file's delta= column in CI; guard closedir and keep path lists tested."
tags: [blueteam, policy, levels, state, delta, cron, crash]
created: "2026-12-19T00:31:25.175Z"
updated: "2026-12-19T00:31:25.175Z"
---
`blueteam` now has CIS-style levels, a single policy file that both tunes and waives, per-run state with a `delta=` column, top risks at the top of the report, and four new indicators (clock sync, cron execution, weak keys, unrestricted root keys). The rules that matter are about ordering and identity, not features.

## Order of filtering in `bt_add()`

A control is dropped in this order: profile (`--profile`), level (`--level`), policy `disable`, then the policy severity override is applied. Getting the order wrong is how a `disable` line ends up reported as `UNKNOWN`, and how an overridden severity escapes the `-s` floor. The severity override must happen *before* the `sev < g_minsev` check too, or `--policy … severity=crit` does nothing under `-s high`.

## One file, two jobs

`--waivers` and `--policy` share a parser: a line is
`CTL-PREFIX [severity=low|med|high|crit] [level=1|2] [disable] [until=YYYY-MM-DD] reason`.
Tokens `severity=`/`level=`/`disable` tune the run; anything else (or any line with `until=`) records an acceptance in the waiver map. `bt_policy_get()` is longest-prefix, so `CTL-PERM-` tunes a family and `CTL-PERM-PASSWD` overrides one control.

## State and delta

`--state FILE` is TSV of `ctl<TAB>state`. `bt_state_read()` fills `g_prevstate` before modules run, `bt_delta()` maps old→new to `new|same|fixed|regressed|changed`, and `bt_state_write()` records the new run at the end. Only the four numbers matter: new (was absent), fixed (FAIL/DRIFT → PASS), regressed (PASS → anything else), changed (rest). A state file is also the cheapest possible "did my change do anything?" check in CI.

```mermaid
flowchart LR
    A["policy/waivers"] --> B["bt_add: profile → level → disable → severity"]
    C["state file (prev)"] --> D["delta = new/same/fixed/regressed"]
    D --> E["text · JSON · report"]
    B --> F["index = weighted pass / evaluated"]
    F --> G["state file (new)"]
    B --> G
```

## Two crashes this round, both from the new cron scanner

`closedir(NULL)` when `opendir()` fails (a dir that vanished between `bt_isdir` and `opendir`) is a SIGSEGV on macOS, and macOS's malloc then made it look like heap corruption in lldb — the second time this session that a null guard hid behind an allocator trap. And `/etc/cron.d` was missing from the scan list while the test fixture wrote exactly there, so the control silently "passed". If a control has a list of paths, the test must write the file the list names, and the list must be checked against what the distro actually ships.
