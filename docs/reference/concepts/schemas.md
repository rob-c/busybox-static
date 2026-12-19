# Schemas

## What it does

The machine formats, and what each is for:

| schema | format | consumer |
|---|---|---|
| 1 | JSON report (`"schema":1`, a `findings`/`cases`/`entries` array plus counts) | anything that needs to diff or filter results |
| 1 | NDJSON: same objects, one per line | streaming consumers, `jq`, log pipelines |
| 1 | brief-json (`--brief-json` on `run`/`sh`): a bounded view of a run | an agent that must not read 40 000 lines |
| 2 | state snapshot (`prof`-independent; written by `redteam -k`) | drift detection between two runs |
| 3 | case timeline (`timeline.jsonl`) | chain-of-custody verification |
| — | SARIF 2.1.0 | GitHub code scanning, DefectDojo |
| — | JUnit XML | CI runners (a finding at MED+ is a `failure`, REFUTED is `skipped`) |
| — | CSV (RFC 4180) | spreadsheets and quick review |
| — | Markdown, HTML | humans, with a queue and a score |
| — | DOT | Graphviz, for the attack path |

## How it does it

Each schema is emitted by one printer that streams from the in-memory finding
table, so the shape and the data cannot drift apart. `brief-json` is computed
during the run (not after), which is why it has a byte budget and a folding rule
rather than a "dump everything" mode. `redteam -Q` dispatches on the *file's own*
`schema` field, which is how one flag compares a findings report, a state
snapshot, a timeline, a blueteam baseline and a waivers file.

## Why that's useful

A schema number is a promise: a consumer can check it and fail loudly instead of
reading a shape it does not understand. The same table is the answer to "which
output should I ask for" — SARIF if the tickets live in code scanning, JUnit if
the build should go red, NDJSON if the results feed a stream, Markdown or HTML if
a person has to act on them.
