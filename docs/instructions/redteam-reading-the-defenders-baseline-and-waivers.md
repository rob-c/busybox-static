---
title: "redteam: reading the defender's baseline and waivers as a map"
kind: "instruction"
summary: "`-Q` recognises a `blueteam` baseline and reports `BLUETEAM-WOULD-DRIFT`, `OPSEC-NOT-IN-BASELINE` and `OPSEC-BASELINE-UNSIGNED`; given their waivers it reports `OPSEC-WAIVED` and `OPSEC-IGNORED-PATH` — the paths a defender has agreed not to chase."
tags: [redteam, blueteam, baseline, waivers, blind-spots, opsec]
created: "2026-12-19T03:53:47.012Z"
updated: "2026-12-19T03:53:47.012Z"
---
Last round used `blueteam`'s *check catalogue*. This one uses its *artefacts*: the baseline it wrote and the waivers it honours are the defender's plan, and both are readable. `-Q` now recognises five shapes by content, and the two new ones tell an operator where a change will be seen and where it will not.

```mermaid
flowchart LR
  Q["-Q FILE"] --> D{"the file says what it is"}
  D -->|"schema 1"| F["findings report<br/>new / known / fixed"]
  D -->|"schema 2"| S["state snapshot<br/>drift"]
  D -->|"schema 3"| T["case timeline<br/>chain integrity"]
  D -->|"# blueteam-baseline"| B["their baseline<br/>coverage + blind spots"]
  D -->|"CTL- lines"| W["their waivers<br/>unmonitored paths"]
  B --> N["OPSEC-NOT-IN-BASELINE"]
  W --> I["OPSEC-IGNORED-PATH<br/>OPSEC-WAIVED"]
```

## Their baseline, read as a map

`blueteam baseline -b FILE` writes TSV — `f\t/path\t0644:0:0:<sha>`, `u\t/path\t4755:0:<sha>`, `s\t/proc/sys/…\tVALUE`, `l\tPORT\tlisten` — and `verify` re-collects exactly those. Handing that file to `-Q` produces three answers:

```
$ busybox redteam config --root $DF --only harden,perms -Q $DF/base.tsv
sev=HIGH cat=opsec id=BLUETEAM-WOULD-DRIFT artifact=/bin/tool
  evidence: /etc/hosts: baseline 0644:504:20:7058… -> 0666   (mode differs)
sev=MED  cat=opsec id=BLUETEAM-WOULD-DRIFT artifact=/etc/hosts
sev=MED  cat=opsec id=OPSEC-BASELINE-UNSIGNED artifact=…/base.tsv
  evidence: no '# hmac-sha256 =' line in base.tsv
sev=MED  cat=opsec id=OPSEC-NOT-IN-BASELINE artifact=/etc/sudoers
  evidence: /etc/sudoers is absent from base.tsv
sev=INFO cat=opsec id=OPSEC-BASELINE-SUMMARY
  evidence: 2 watched, 1 not watched, 0 already drifted, baseline unsigned
```

- **`BLUETEAM-WOULD-DRIFT`** — the baseline entries that already differ, with the family's weight (HIGH for a setuid binary, MED for a file). These are findings *before anything is done*: their `verify` is already failing.
- **`OPSEC-NOT-IN-BASELINE`** — a finding on a path their baseline does not name. `verify` cannot report a change it never recorded, so this is the quietest place on the host to act. Only real paths count (a finding whose artifact is `ubuntu` is not a path and is skipped).
- **`OPSEC-BASELINE-UNSIGNED`** — the MAC is an inline `# hmac-sha256 = …` line, not a sidecar, so its absence is visible. An unsigned baseline can be edited by anyone who can write the file: the defender's own map can be redrawn.

## Their waivers, read as an invitation

`--waivers FILE` takes `CTL-ID [until=YYYY-MM-DD] reason` mixed with policy lines (`ignore=/prefix`, `disable`, `severity=…`, `level=N`). Handing *that* to `-Q`:

```
$ busybox redteam opsec --root $DF -Q $DF/waivers.txt
sev=HIGH cat=opsec id=OPSEC-IGNORED-PATH artifact=/opt/vendor
  evidence: policy ignore=/opt/vendor
  poc:      anything under it is invisible to verify: this is the quietest
            place on the host to leave a change
sev=MED  cat=opsec id=OPSEC-WAIVED artifact=CTL-SUID
  title:    a control is waived with no expiry
sev=INFO cat=opsec id=OPSEC-WAIVED artifact=CTL-SSH-ROOT
  evidence: CTL-SSH-ROOT waived until 2027-01-31 (…/waivers.txt)
```

A waiver with an expiry is a date to plan around; a waiver without one is the most durable blind spot a host has; an `ignore=` prefix is a whole directory the drift check skips. All three are decisions the defender wrote down, and all three are findings here.

## Why this direction is the right one

The mirror already exists at the finding level (`mirrors=` / `answers=CTL-…`). What was missing is that a defender's *configuration* leaks more than their findings do: a control list says what they check, a baseline says what they watch, a waiver says what they have agreed not to chase. The red team's counter-measure is not to defeat a control — it is to know which control is not looking, and to be able to say so with the defender's own file as the citation.

Nothing in this reads a file the operator did not name on the command line, and nothing modifies the target.

Tests: 328 checks on macOS, 327 on Linux (one skip without `jq`), green under ASan+UBSan; the suite drives `busybox blueteam baseline` and `blueteam audit --waivers` to produce the artefacts it then reads back.
