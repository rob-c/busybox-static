# The proving model

## What it does

`redteam` findings carry the state of their evidence, and `blueteam` controls
carry the mirror of it:

| redteam | meaning | blueteam |
|---|---|---|
| `OPEN` | a signature matched; nothing verified | `FAIL` |
| `CONFIRMED` | the misconfiguration was read back a second way | `FAIL` (with evidence) |
| `PROVEN` | the harmless half of the payload ran and the result was observed | `FAIL` + proof |
| `REFUTED` | it looked real; verification said no | `PASS` |
| — | the check could not run here | `UNKNOWN`, with the reason |
| — | accepted as risk | `WAIVED`, with the expiry |

## How it does it

`-p/--prove` runs the first, harmless step of a payload: a SUID shell asked for
its euid, an `O_WRONLY` open that is closed again, a `connect(2)` followed by one
protocol question, a read of the first bytes. Nothing persists, nothing is written
outside the process's own workdir, and under `--root` only the things that are
local even then (unix sockets) are attempted — the kernel, `PATH` and the group set
belong to the live host. A finding is upgraded only when the result was observed.
`blueteam` inverts the same machinery and adds `UNKNOWN` as a first-class outcome,
because "I could not evaluate this" is not the same as "this is fine".

## Why that's useful

A finding that cannot be proved is a guess, and a guess in a client report is a
liability. The four states let a reader decide how much to trust each line, let CI
gate on "PROVEN at HIGH or above", and let a re-audit distinguish "was fixed" from
"was never really there". The `REFUTED` state exists precisely so a check that ran
and said no is visible: dropping it would hide that the check happened.
