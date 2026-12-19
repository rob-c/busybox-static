---
title: "`blueteam` report/diff/waivers: five states, six baseline families"
kind: "instruction"
summary: "`blueteam` now has report/diff/waivers and three more modules; keep WAIVED out of the exit code, add new baseline families in both the collector and `bt_drift_ctl`, and split waiver lines on any whitespace."
tags: [blueteam, waivers, baseline, report, diff, controls]
created: "2026-12-18T23:00:03.321Z"
updated: "2026-12-18T23:00:03.321Z"
---
`blueteam` grew from the audit/baseline/verify/ioc/harden core to a small report-and-waiver workflow: `report` (markdown or HTML for the auditor), `diff OLD NEW` (two baselines, no host), `-w`/`--waivers` (accepted risk), and three more modules (`updates`, `crypto`, `boot`). The mirror contract is unchanged: every control still carries `mirrors=<redteam id>`.

## States and what each one costs the exit code

`PASS` (control satisfied), `FAIL` (violated, evidence attached), `DRIFT` (differs from the baseline), `UNKNOWN` (cannot evaluate: no root, no auditd, `UsePAM` on macOS, no procfs in an image), `WAIVED` (accepted risk with a reason). Only `FAIL` and `DRIFT` at or above `--fail-on` produce exit 3 — a waiver is visible in the report but silent to the scheduler.

```mermaid
flowchart LR
    A["control evaluated"] --> B{"violated?"}
    B -->|no| P["PASS"]
    B -->|yes| W{"waived?"}
    W -->|no| F["FAIL → exit 3 at --fail-on"]
    W -->|yes| V["WAIVED (reason kept, exit 0)"]
    A --> U["UNKNOWN (cannot evaluate)"]
    D["verify / diff"] --> R["DRIFT → exit 3"]
```

## Baseline is six families, not one

`f:` files (mode/uid/gid/sha256), `u:` the setuid set (mode/uid/sha256), `s:` sysctls, `l:` listeners, `e:` unit files present under `/etc/systemd/system`, `/etc/init.d`, `/Library/LaunchDaemons`, `k:` loaded modules from `/proc/modules`. `verify` collects all six from the host; `diff` compares two files and never opens the kernel, which makes it usable against shipped or archived baselines. Every family maps to its own drift control through `bt_drift_ctl()` — add a family there and in the parser's `strchr("fsulek", kind)`.

## Two traps in the expansion

- **A waiver file's separator is whitespace, not a space.** Splitting on `' '` only truncates `CTL-X\tbecause …` into a key nobody matches; use `strpbrk(line, " \t")`. The test caught this only because it writes a tab-separated waiver file, so keep that case in `tests/blueteam.sh`.
- **A test variable named `BB` clobbers the binary path.** The suite keeps `BB` for the busybox under test; naming a second baseline `BB` made `run` try to execute the baseline file (rc 126). Baselines in the suite are `BA`/`BZ`.
