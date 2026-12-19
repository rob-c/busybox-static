---
title: "`blueteam` gates, baseline trees and per-category scores"
kind: "instruction"
summary: "Coverage and baseline-age gates stop a report that saw too little or compared against a stale reference; `-I DIR` needs both path forms and logical keys; per-category scores come from the same weighted formula as the host index."
tags: [blueteam, gates, coverage, baseline, categories, include]
created: "2026-12-19T01:26:48.151Z"
updated: "2026-12-19T01:26:48.151Z"
---
`blueteam` gained two domains (web servers, local databases), baseline tree hashing, per-category scores and two gates. The gates matter more than the modules: they stop the two ways a posture report lies — by having seen almost nothing, and by comparing against a stale reference.

## Gates, not scores, are what make a report trustworthy

- `-V N` (`CTL-COVERAGE-GATE`): if fewer than N% of controls could be evaluated (everything else `UNKNOWN`), the run is a CRIT failure. Without it a container with no procfs reports index 100 and zero findings.
- `-A DAYS` (`CTL-BASELINE-STALE`): `verify` refuses a baseline older than the change window. A drift report against a month-old reference describes a host that no longer exists.
- The two must use *different* control ids for pass and fail (`CTL-BASELINE-STALE` vs `CTL-BASELINE-AGE`), or a grep for "the gate fired" matches the passing case too.

## Baseline trees: `-I DIR`

`collect_includes()` walks each directory (depth 3, 1500-file budget) and adds `f:<logical path>` entries with mode/uid/gid/sha256, so a *new* file inside `/etc/ssh` becomes `CTL-DRIFT-NEW`. Two traps:

- `bt_rp()` double-prefixes when the argument is already under `--root`; accept both forms (`/etc/ssh` with `--root`, or an already-rooted path) or the walk silently finds nothing and the baseline looks complete.
- the callback must store `bt_unroot(path)` so `verify` (collecting from the same rooted tree) produces identical keys.

```mermaid
flowchart LR
    A["-I /etc/ssh"] --> B["walk depth 3<br/>budget 1500"]
    B --> C["f:/etc/ssh/&lt;file&gt;<br/>mode:uid:gid:sha256"]
    C --> D["baseline TSV"]
    D --> E["verify: same walk"]
    E -->|new key| F["CTL-DRIFT-NEW"]
    E -->|changed sha| G["CTL-DRIFT-FILE"]
```

## Per-category index

`bt_cat_score()` scores one category the same way `bt_index()` scores the host (weighted by each control's nominal severity, UNKNOWN excluded). Report prints a `| category | controls | index |` table and JSON carries `.by_category`, because "index 88" hides whether the 12 points are kernel or web.
