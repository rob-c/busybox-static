---
title: "Running all 80 suites needs two calling conventions and three known failures"
kind: "instruction"
summary: "Run the suites both ways ($1 and $BB), grep for `usage:` to catch ones that did nothing, expect pty S5.6 / plugin-reports R4 / 24 leaks as pre-existing, and kill stray busybox daemons before blaming a hang on a regression."
tags: [tests, verification, suites, gotcha, leaks]
created: "2026-12-12T16:06:11.782Z"
updated: "2026-12-12T16:06:11.782Z"
---
Running all 80 suites against the installed binary takes about 12 minutes across two passes, because the suites do not share one calling convention: some take the busybox path as `$1`, some read `$BB` from the environment, and `platform-diff.sh` needs two probe files. Getting this wrong looks like a pass — a suite that prints `usage:` and exits 0 contributes nothing and reports no failure.

## The recipe

```
BB=/Users/rcurrie/.pi/agent/bin/busybox
for t in tests/*.sh; do                      # those that take $1
    timeout 120 bash "$t" "$BB" 2>&1 | tail -2
done
for t in tests/*.sh; do                      # those that read $BB (a suite that takes
    BB=$BB timeout 120 bash "$t" 2>&1 | tail -2   # $1 ignores the env form)
done
```

Grepping the output for `usage:` finds the suites that silently did nothing; every one of them needs the `$1` form.

## Three things that look like regressions and are not

- **`tests/pty.sh` S5.6** (`the NUL bytes are still NUL bytes`, want 16 got 48): fails identically on the binary from before any of this session's patches — 99/100 both ways.
- **`tests/plugin-reports.sh` R4** (`timeline.evidence_complete`, empty): `run -t` text view finds no timeline file in a `$TMPDIR` run dir. Also 27/1 on the older binary.
- **`tests/leaks.sh` reports `leaks: 24`** (df 160 B, tar 496 B, column 720 B among them) on every build this session, old and new. It is a count, not a pass/fail.

## The trap that cost time

`tests/agent-ops-deep.sh` appeared to hang with **no output at all** on the new binary while passing 1036/0 on the old one. The cause was a `busybox httpd` left running from a suite 13 hours earlier, holding a port the suite waits on. It passed twice in a row once that process was killed. Corollary, learned the hard way in the same minute: `pkill -f "…busybox httpd"` also matches the shell that is running the pkill, so it kills your own command — kill the exact pid instead.

Final state: 1,976 checks passed with 0 failures in the batch pass (plus 539, 77 and 24 in the `PASS=` style suites), and 1,299 + 1,036 + 79 + 81 + 27 from the individually-run ones, against the two pre-existing failures above.

```mermaid
flowchart TD
  A["80 suites"] --> B{"takes $1 or reads BB?"}
  B -->|"$1"| C["bash tests/x.sh $BB"]
  B -->|"env"| D["BB=$BB bash tests/x.sh"]
  C --> E{"prints usage:?"}
  D --> E
  E -->|yes| F["it did nothing: switch form"]
  E -->|no| G["read the summary line"]
  H["a suite that hangs with no output"] --> I["check for a stray process from an earlier run"]
```
