# Extension points

## What it does

Five ways to add capability without forking the binary, ordered from cheapest to
most involved:

| point | you write | it affects | reload |
|---|---|---|---|
| **profile** | `key = value`, `[section]` | defaults for one run (modules, rules, tags, format, prove, rate, collect-max) | every run |
| **rule pack** | a block DSL: `check ID` with `when`/matchers/`prove`/`hint` | which checks `redteam` runs, in the same state machine as the built-ins | `--rules PATH`, at start |
| **plugin** | a program emitting one JSON object per line | findings, at run time, from any language | `--plugin CMD`, at start |
| **applet** | one `.c` file with `//config:` `//applet:` `//kbuild:` `//usage:` | a new tool on the same binary | rebuild |
| **skill** | a `SKILL.md` a coding agent loads | how an agent uses the tools | per session |

## How it does it

A **profile** is parsed into the same option variables the command line writes, with
the command line winning last, so a profile is a default and never an override.

A **pack** is parsed into `struct rrule` at start-up and evaluated by the same
`rt_match`/`rt_prove_step` functions the built-in modules use, which is why a pack
rule can reach `PROVEN` and carries the same evidence and score as anything else.

A **plugin** is a child process whose stdout is read as NDJSON and re-added through
the same ingest path the remote transports use; a non-zero exit is itself a
`REFUTED` finding, because a check that did not run must not look like one that
passed.

An **applet** is registered entirely by annotations in its own source;
`scripts/gen_build_files.sh` merges them into the applet table and the help text, so
adding a tool never edits a central list.

A **skill** is a Markdown file with front matter that an agent harness loads; the
skill says when to reach for the tool and what its failure modes are, and
`docs/reference` is what the skill's claims can be checked against.

## Why that's useful

The five points exist because the five needs are different in kind: a default is
not a check, a check is not a report, and neither is a new binary. A pack lets a
team encode its own review knowledge without a compiler; a plugin lets a tool that
already knows something (a scanner, a cloud API) contribute findings; an applet is
for the case where the mechanism itself is new. Keeping the *output contract* the
same across all five is what makes them composable — a plugin's finding and a
built-in finding are the same object in the same report, with the same states,
scores and queues.
