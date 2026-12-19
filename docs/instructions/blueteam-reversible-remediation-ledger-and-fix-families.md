---
title: "`blueteam` reversible remediation: two fix families, one ledger, reverse replay"
kind: "instruction"
summary: "`harden -x` applies only chmod/sysctl fixes, recording kind/old/new/logical-path in a ledger that `-u` replays in reverse; log the logical path, split all four tab fields, and let apply/undo fall through to the normal printer."
tags: [blueteam, remediation, ledger, undo, chmod, sysctl]
created: "2026-12-19T00:43:48.369Z"
updated: "2026-12-19T00:43:48.369Z"
---
`blueteam harden` now has a reversible apply step: `-x` executes only the fixes that can be undone from one recorded value (`chmod` on a path, `sysctl -w k=v`), writes a ledger, and `-u` replays it. Everything else a finding suggests stays advice. The rules that keep that honest are narrow and worth keeping.

## Why only two fix families

A fix is applied only when its entire effect is captured by one scalar you can restore: a file mode or a sysctl value. `cp -a`-style backups would copy secrets into a backup directory; running arbitrary `fix:` strings would execute prose. So `bt_apply_mode()` parses `chmod <mode> <path>` (octal or symbolic `[ugoa]*[+-=][rwxst]*`) and calls `chmod(2)`, `bt_apply_sysctl()` parses `sysctl -w k=v` and writes `/proc/sys/...`, and anything else increments "left as advice" in `CTL-FIX-SUMMARY`.

## The ledger is a contract

Format: `kind<TAB>old<TAB>new<TAB>path`, appended and flushed per fix. `--undo` reads it into memory, replays **in reverse**, and chmods back to `old`. Two bugs came from this, both caught by the test that runs apply → check mode → undo → check mode again:

- the ledger recorded the `--root`-prefixed path, so undo prefixed it a second time and silently chmod'ed a path that did not exist;
- the undo parser split on the first tab only, leaving `path` as `644\t/etc/passwd`.

Record the *logical* path (`bt_unroot`) and split all four fields, or undo quietly does nothing.

```mermaid
flowchart LR
    A["finding.fix"] --> B{"starts with chmod / sysctl -w ?"}
    B -->|yes| C["apply + append ledger"]
    B -->|no| D["advice only (script)"]
    C --> E["CTL-FIX-APPLIED"]
    C --> F["--undo: reverse replay"]
    F --> G["CTL-UNDO / CTL-UNDO-FAILED"]
```

## Findings produced by a mode must still be printed

`harden -x` adds `CTL-FIX-APPLIED` findings *after* the sort and after the mode dispatch, so the output stage must fall through to the normal printer for `--apply`/`--undo`; the first version printed the remediation script path and swallowed the results. Same for exit codes: an apply run exits by the remaining failures, which is what a scheduler wants.
