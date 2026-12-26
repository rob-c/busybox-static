---
title: "SC2035 and three gh behaviours: parity for all four absorbed tools"
kind: "discovery"
summary: "`shellcheck` gained SC2035 and `gh` lost its doubled prefix, its wrong unknown-command answer and its swallowed HTTP error body; both now have parity harnesses (14/14 and 10/10) alongside prek and bd."
tags: [shellcheck, gh, parity, sc2035, exit-codes, harness]
created: "2026-12-23T13:57:38.497Z"
updated: "2026-12-23T13:57:38.497Z"
---
All four absorbed tools now have behavioural parity runs against their upstream binaries: `prek` 7/7, `bd` 4/4, `shellcheck` 14/14, `gh` 10/10. Getting the last two there needed one missing rule and three wrong behaviours, all invisible to a command-name count.

## shellcheck: the missing rule

```text
DIFFER cd-no-guard.sh: codes    upstream [SC2035 SC2164] busybox [SC2164]
```

`SC2035` — an unquoted glob in argument position, which a shell may read as an option — was not implemented. Added as a lexical rule ("a word starting with `*` or `?` outside quotes, after the first word"), and the parity corpus went 13/14 → 14/14 across seven files: clean, unquoted expansion, backticks, unguarded `cd`, `local x=$(…)`, unused variable, bare `$#` in `[ ]`.

## gh: three wrong behaviours

- **Every error printed `gh: gh: …`** — `bb_error_msg` already prefixes the applet name. Seventeen call sites carried a manual prefix.
- **An unknown command answered "cannot determine repository".** The repo requirement was evaluated before command validation, so `gh nosuchcmd` complained about the wrong thing. Now: `gh: unknown command "nosuchcmd" for "gh"`, exit 1, like upstream.
- **An HTTP error exited before printing the body.** Upstream emits the error document (`{"message":"Not Found","documentation_url":…}`) and exits 1, because that body is what a caller parses. Ours now prints it.

## Two harnesses, both honest about absence

- `tests/parity-shellcheck.sh` — 7 files × (exit status, exact SC code set). Message wording is not compared, because nothing parses it.
- `tests/parity-gh.sh` — 10 offline comparisons: version handshake, unknown command (status and that it names the command), `api` without credentials, and the 404 document. `gh auth status` is deliberately **not** compared: upstream reads the macOS keyring and this build reads `GH_TOKEN`/`GITHUB_TOKEN`/`hosts.yml`, so a difference there is a design choice, recorded in `gh --caps`.

```mermaid
flowchart LR
    A["corpus / fixtures"] --> B["upstream binary"]
    A --> C["busybox applet"]
    B --> D["exit status, codes, bodies"]
    C --> D
    D --> E{"agree?"}
    E -->|no| F["DIFFER line"]
    E -->|yes| G["counted as agreed"]
```

## Measured, one run

```text
syntax:            125 passed, 0 failed
prek-bd:            48 passed, 0 failed
parity-prek:        7 agreed, 0 differed
parity-bd:          4 agreed, 0 differed
parity-shellcheck: 14 agreed, 0 differed
parity-gh:         10 agreed, 0 differed
```

Every parity suite SKIPs — never passes — when its upstream binary is absent. The difference between "we could not compare" and "they agree" is the whole point of running them separately.
