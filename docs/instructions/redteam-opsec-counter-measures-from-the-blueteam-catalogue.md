---
title: "redteam: counter-measures taken from the blueteam IOC catalogue"
kind: "instruction"
summary: "`redteam opsec` scores our own footprint against `blueteam ioc`'s controls (`answers=CTL-IOC-*`), `-k` refuses a case directory inside the scanned tree, and `-j` temp files are neutral, 0600 and always unlinked; the suite asserts both applets count the same artefacts."
tags: [redteam, blueteam, opsec, counter-measures, ioc, mirror]
created: "2026-12-19T03:11:46.326Z"
updated: "2026-12-19T03:11:46.326Z"
---
`blueteam` was built as this applet's mirror, with every control carrying the id of the red-team finding it answers. That catalogue is now usable in the other direction: `redteam opsec` runs **our own footprint** through the blue team's checks, names the control each artefact would trip, and prints the measure that changes the outcome. Two of those measures are now behaviour, not advice.

```mermaid
flowchart LR
  B["blueteam ioc<br/>CTL-IOC-*"] -->|"same artefacts"| O["redteam opsec<br/>OPSEC-*"]
  O -->|"answers=CTL-IOC-STAGE"| M["measure:<br/>chains are printed, never run"]
  O -->|"OPSEC-TEMP-LEFT"| T["measure: temp files<br/>unlinked by the merge"]
  O -->|"OPSEC-HISTORY"| H["measure: leading space +<br/>HISTCONTROL=ignorespace"]
  O -->|"OPSEC-CASE-IN-TREE"| C["measure: -k refuses<br/>a directory inside --root"]
```

## The mirror, in both directions

| blueteam control | what it fails on | redteam finding | measure |
|---|---|---|---|
| `CTL-IOC-STAGE` | `/tmp/.x`, `/var/tmp/.x` | `OPSEC-CHAIN-ARTIFACT` (CRIT) | chains are printed, never executed |
| `CTL-IOC-SUIDSHELL` | `/tmp/.s`, `/var/tmp/.s` setuid | `OPSEC-CHAIN-ARTIFACT` (CRIT) | unlink the second the proof is recorded |
| `CTL-IOC-SUDOERS` | `/etc/sudoers.d/.x` | `OPSEC-CHAIN-ARTIFACT` (CRIT) | never persist a sudoers drop-in |
| `CTL-IOC-EXEC-TMP` | executables and staging files in `/tmp` | `OPSEC-TEMP-LEFT` (MED), `OPSEC-TEMP-CLEAN` | the merge unlinks `.b<pid>.<n>`, mode 0600, no `+x` |
| `CTL-IOC-SHELL` | suspicious lines in shell history | `OPSEC-HISTORY` (MED) | leading space + `HISTCONTROL=ignorespace`, or a wrapper |
| `CTL-DRIFT-NEW` | a file that appeared since the baseline | `OPSEC-CASE-IN-TREE` (HIGH), `OPSEC-CASE` | `-k` refuses a case directory inside `--root` |
| — | a red-team process in the table | `OPSEC-LIVE-PROCESS` (INFO) | it exits with the scan; nothing to clean |

The pairing is verifiable, and the suite does verify it: stage `/tmp/.x`, `/tmp/.s` and `/etc/sudoers.d/.x` in a fixture and

```
$ busybox blueteam ioc --root $F -q
ctl=CTL-IOC-STAGE      sev=CRIT state=FAIL artifact=/tmp/.x
ctl=CTL-IOC-SUDOERS    sev=CRIT state=FAIL artifact=/etc/sudoers.d/.x
ctl=CTL-IOC-SUIDSHELL  sev=CRIT state=FAIL artifact=/tmp/.s

$ busybox redteam opsec --root $F -q
sev=CRIT cat=opsec id=OPSEC-CHAIN-ARTIFACT artifact=/tmp/.x
sev=CRIT cat=opsec id=OPSEC-CHAIN-ARTIFACT artifact=/etc/sudoers.d/.x
sev=CRIT cat=opsec id=OPSEC-CHAIN-ARTIFACT artifact=/tmp/.s
```

The test asserts both sides count the same artefacts, so a change to one applet's catalogue that the other does not follow fails the suite.

## The two measures that are code

- **Temp files.** `-j` used `/tmp/.redteam-<pid>-<i>.ndjson` — a filename that is itself an indicator, and one a kill leaves behind. They are now `/tmp/.b<pid>.<n>`, created `0600`, never executable, and unlinked by the merge as each is read. A leftover is a finding, because a leftover means the run was killed before the merge.
- **Case directory placement.** `-k` now refuses to write inside anything being scanned: the case directory is the one artefact this tool creates on purpose, and a report inside the image is a file with your name on it that the next `blueteam verify` reports as drift. The check is `rt_path_under()`, a directory-boundary comparison — `strncmp` alone said `/a/sroot-case` was inside `/a/sroot`, which it is not.

## What the opsec module will not do

It does not clean anything, and it does not pretend an artefact of yours is not there. Every finding says which control would have caught it and what would have changed that; whether to take the measure is the operator's decision, and half of them are "do not do the thing", which is the honest answer more often than a scrubbing script.

Tests: 309 checks on macOS, 308 on Linux (one skip without `jq`), green under ASan+UBSan; the suite includes the cross-applet mirror assertion.
