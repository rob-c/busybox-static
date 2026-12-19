---
title: "`blueteam` scoring, signed baselines and SARIF: index is not coverage"
kind: "architecture"
summary: "Index and coverage are separate numbers weighted by each control's nominal severity; profiles filter by framework refs; signed baselines need fflush before the HMAC read; `-F sarif` maps controls to rules and FAIL/DRIFT to results."
tags: [blueteam, scoring, sarif, baselines, hmac, profiles]
created: "2026-12-19T00:12:39.226Z"
updated: "2026-12-19T00:12:39.226Z"
---
`blueteam` now scores itself, references external frameworks, signs its baselines and speaks SARIF. Those four additions are what make the output usable by someone who is not the person who ran it, and each has a rule worth keeping.

## Scoring: index and coverage are two different numbers

Every control has a **nominal severity** (`ctlsevs[]`), independent of whether this run passed it, so a passing CRIT control weighs 10 and a failing LOW weighs 1. `bt_index()` is the weighted share of evaluated controls that pass; `bt_coverage()` is how many controls were not `UNKNOWN`. Report both: a host with index 95 and coverage 66% is less understood than one with index 80 and coverage 100%, and a single number cannot say that. First implementation bug worth remembering: passes were recorded with `SEV_INFO`, so weighting by `f->sev` scored every run 0/100 — the weight must come from the control, not from the state.

## Profile selection and refs

`ctlrefs[]` maps a control prefix to `CIS-…,NIST-…,PCI-…` tokens; `--profile cis|nist|pci|iso|all` keeps only controls whose refs contain that token, and `bt_add()` drops everything else before the report is built. Refs are printed by text, JSON (`.refs`), SARIF (`properties.refs`) and the report, so one control id can be looked up in four places.

## Signed baselines

`baseline --sign K` writes the body, `fflush`es, reads it back and appends `# hmac-sha256 = <hex>`; `verify --key K` recomputes over the bytes before that line and reports `CTL-BASELINE-TAMPERED` (CRIT) or `CTL-BASELINE-UNSIGNED`. Flush-before-read is not optional: without it the MAC signs an empty file and every later verify fails. HMAC is built from `bb_sha256_hex` (ipad/opad + hex decode) so the applet needs no new crypto export. The baseline also records `host=`, and `verify` reports `CTL-BASELINE-HOST` for a file from another machine unless `--any-host` is passed.

```mermaid
flowchart LR
    A["baseline --sign K"] --> B["body written"]
    B --> C["fflush + read back"]
    C --> D["HMAC-SHA256(K, body)"]
    D --> E["# hmac-sha256 = …"]
    E --> F["verify --key K"]
    F -->|match| G["PASS + drift diff"]
    F -->|mismatch| H["CTL-BASELINE-TAMPERED (CRIT)"]
    F -->|no line| I["CTL-BASELINE-UNSIGNED"]
```

## Interop

`-F sarif` emits SARIF 2.1.0: rules are controls (with `shortDescription`, `help.text` = the fix, `properties.severity/refs/mirrors`), results are FAIL/DRIFT findings with `level` mapped from severity and a `physicalLocation` of the artifact. `--evidence DIR` writes one `<ctl>.txt` per open control plus `INDEX.txt`; `explain CTL-ID` prints the same finding as prose; `watch -i SECS` re-evaluates and prints only lines whose `ctl=state` changed, which is the continuous-mode equivalent of a diff.
