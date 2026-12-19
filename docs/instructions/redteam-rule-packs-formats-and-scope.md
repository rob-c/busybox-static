---
title: "redteam: rule packs, SARIF/JUnit/CSV reports, targets and scope"
kind: "instruction"
summary: "`redteam --rules` loads a block DSL of checks at run time (when/evidence/prove with the same OPEN/CONFIRMED/PROVEN states), and `-F sarif|junit|csv|md`, `--evidence`, `--targets`, `--scope/--deny` and `-B` chain export make long engagements scriptable; run `tests/redteam.sh` after touching it."
tags: [redteam, rules, dsl, sarif, junit, targets, scope, evidence]
created: "2026-12-18T22:40:56.246Z"
updated: "2026-12-18T22:40:56.246Z"
---
`redteam` is extensible at run time: a pack file adds checks without a rebuild, and every report can leave as SARIF, JUnit, CSV or Markdown. This doc is the DSL reference and the list of knobs; the applet keeps its OPEN/CONFIRMED/PROVEN/REFUTED model, so a pack rule is judged exactly like a built-in module.

```mermaid
flowchart LR
  A["--rules FILE|DIR"] --> C["pack parser<br/>(block DSL)"]
  B["compiled-in pack<br/>(credential exposure)"] --> C
  C --> D["rt_rule_wanted()<br/>mode / --ids / --tags / --exclude / platform"]
  D --> E["when matchers<br/>(silent when false)"]
  E --> F["evidence matchers<br/>all must hold -> CONFIRMED<br/>any fails -> REFUTED"]
  F --> G["prove steps with -p<br/>-> PROVEN"]
  G --> H["report: text json ndjson<br/>sarif junit csv md"]
  H --> I["--evidence DIR<br/>+ manifest.json"]
  H --> J["-B/-b chain export"]
```

## The pack format

```
check FILE-DOCKER-AUTH               # id, unique per pack
  title   "docker config.json contains registry credentials"
  category config/secrets            # first token picks the mode it runs in
  severity high                      # crit|high|med|low|info
  tags    docker,secrets             # matched by --tags
  cwe     CWE-522
  attck   T1552.001
  platform any                       # linux,darwin,freebsd,windows,any
  when    exists $HOME/.docker/config.json   # precondition: silent when false
  read    $HOME/.docker/config.json  # captures the body for later matchers
  icontains auth                     # evidence matcher
  prove   read $HOME/.docker/config.json     # only with -p
  hint    "rotate it, install a credential helper"
end
```

Matchers, one per line, ALL must hold: `exists`, `absent`, `file`, `dir`, `linkto`, `glob`, `mode PATH world-writable|group-writable|writable|setuid|setgid|sticky|read-all|executable`, `owner PATH root|user|group|other`, `env NAME[=VALUE]`, `read PATH [MAX]`, `contains|icontains|starts|ends TEXT`, `regex|nregex RE`, `cmd SHELL-LINE`, `unix PATH [REQUEST]`, `tcp HOST:PORT [REQUEST]`, and `not <matcher>` to invert. Proof steps: `open PATH`, `read PATH`, `exec SHELL-LINE`, `unix`, `tcp`, `euid`.

## Rules that matter operationally

- `cmd`/`exec` run a program, so they are **withheld** unless `--allow-exec`; a withheld rule appears as `REFUTED` with the reason, never silently.
- A rule whose `when` is false records nothing; a rule whose *evidence* matcher fails records `REFUTED`. That is the difference between "out of scope" and "checked and not present".
- `--ids` accepts globs (`FILE-*`) and prefixes; `--tags` and `--exclude` always apply.
- Reports: `-F sarif` (GitHub code scanning, DefectDojo), `-F junit` (CI: a finding at MED+ is a `failure`, `REFUTED` is `skipped`), `-F csv`, `-F md`.
- `--evidence DIR` writes one `.txt` per finding plus `manifest.json`; `-B FILE -b sh|json|md` exports the chains as a plan nobody has executed.
- `--targets FILE` reads `host`, `a.b.c.d/nn`, `a.b.c.5-20`, `unix:PATH`, `file:DIR`, with an optional `#tag,tag`. `--scope`/`--deny` are enforced in `rt_add_host()`, so nothing out of scope is ever probed.

## Two bugs this work found, both worth remembering

- `rt_expand()` (the `$VAR` expansion for pack paths) grew its buffer only for the variable, not for the literal tail, so `$HOME/.docker/config.json` overwrote the heap by 21 bytes and later crashed `free()`. Any append-style builder here must track capacity for every write.
- `rt_build_chains()` held `struct finding *f = &g_findings[i]` across `rt_add()`, which reallocs the array. Snapshot the fields before calling `rt_add()`.

Tests: `bash tests/redteam.sh <busybox>` → 109 checks on macOS, 107 on Linux (one skip when `jq` is missing); run it in a container as `docker run --rm --user 1000:1000 -v $PWD/tests:/x:ro --entrypoint bash <image> /x/redteam.sh /x/busybox`.
