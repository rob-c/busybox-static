---
title: "`blueteam` verified remediation, Prometheus metrics and package drift"
kind: "instruction"
summary: "`harden -x` snapshots failures, applies, re-runs the modules and reports VERIFIED/INEFFECTIVE/UNVERIFIED — replaying the applied list after the reset; `-F prom` reuses the same findings; packages join baselines as `p:` entries."
tags: [blueteam, remediation, verification, prometheus, packages, baseline]
created: "2026-12-19T02:57:33.221Z"
updated: "2026-12-19T02:57:33.221Z"
---
`blueteam` now proves its own remediation (`CTL-FIX-VERIFIED` / `-INEFFECTIVE` / `-UNVERIFIED`), exposes Prometheus metrics, records installed packages in the baseline, and asks sudo for its effective policy under `-p`.

## A fix is not done until the control flips

`harden -x` records the failing controls, applies the safe fixes, then calls `bt_reset()` + `bt_run_modules()` and compares: `FAIL -> PASS` is `CTL-FIX-VERIFIED`, anything else is `CTL-FIX-INEFFECTIVE` (with the state it still has), and a control not re-evaluated is `CTL-FIX-UNVERIFIED`. The ordering trap: `bt_reset()` frees the findings the apply step just produced, so the applied list is recorded in `g_applied` and replayed as `CTL-FIX-APPLIED` *after* the re-run. Without that, the run reports "verified" and forgets what it did.

## Metrics are a report, not a different tool

`-F prom` uses the same findings: `blueteam_index`, `blueteam_coverage`, `blueteam_controls{state=…}`, `blueteam_severity{severity=…}` and one `blueteam_control{ctl=…,state=…,severity=…} 1` series. Nothing is recomputed; a dashboard alerting on index drop and a report read by a human see identical numbers because they come from one array.

## Package drift needs a family, not a new state

Baselines gained `p:` entries from `/var/lib/dpkg/status` (Package/Version pairs, blank line ends a stanza) and `/lib/apk/db/installed` (`P:`/`V:`). A package that appears later is a *new* key, so `verify` reports `CTL-DRIFT-NEW` with the package name as the artifact — the same control files and units use for "appeared". Keep one id for "new"; the family belongs in the artifact, not the control.

```mermaid
flowchart LR
    A["harden -x"] --> B["snapshot FAIL controls"]
    B --> C["apply chmod/sysctl<br/>record in g_applied"]
    C --> D["bt_reset + re-run modules"]
    D --> E{"state now"}
    E -->|PASS| F["CTL-FIX-VERIFIED"]
    E -->|still FAIL| G["CTL-FIX-INEFFECTIVE"]
    D --> H["replay g_applied → CTL-FIX-APPLIED"]
```
