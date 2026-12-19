---
title: "redteam: engagement bundle, triage queues, and an HTML report"
kind: "instruction"
summary: "`redteam engage -k DIR` writes a client-ready bundle (all report formats, `engagement.md` ordered by triage queue, timeline, receipts); findings carry a `now/week/quarter/note/ignore` bucket and `--fail-on` accepts a queue name."
tags: [redteam, engagement, triage, bundle, html, reporting]
created: "2026-12-19T01:45:14.013Z"
updated: "2026-12-19T01:45:14.013Z"
---
`redteam` now produces the thing you hand a client: one directory with every report format, a summary page ordered by what to fix first, and an append-only timeline. Findings carry a triage queue instead of only a severity, and `engage` is one word for the whole run.

```mermaid
flowchart LR
  E["redteam engage -k case/"] --> M["all modules + packs + chains"]
  M --> B["triage bucket<br/>now / week / quarter / note / ignore"]
  B --> R["report.{json,sarif,md,csv,html,txt}"]
  B --> G["engagement.md<br/>queues, act-now list, provenance"]
  M --> S["state.json + receipt.json"]
  R --> T["timeline.jsonl<br/>one line per run"]
```

## A triage queue, not just a label

`rt_bucket()` maps score and evidence state onto the four queues a report actually uses:

| bucket | when | means |
|---|---|---|
| `now` | score ≥ 7.5, or a proven CRIT | fix before the report is filed |
| `week` | score ≥ 5.0 | schedule |
| `quarter` | score ≥ 2.5 | hardening backlog |
| `note` | anything else | worth knowing |
| `ignore` | REFUTED | checked and ruled out |

It travels in every format — `bucket=now` in text, `"bucket":"now"` in JSON and SARIF properties, a CSV and Markdown column — and `--fail-on` accepts a queue name (`now`, `week`, `quarter`, `note`) as well as a severity, a `score:N` or `new`. So CI can gate on "anything that belongs in this week's queue" instead of guessing a threshold.

## The engagement bundle

`-k DIR` no longer writes only evidence. One run produces twenty-odd files:

```
case5/report.json  report.sarif  report.md  report.csv  report.html  report.txt
case5/engagement.md  timeline.jsonl  state.json  receipt.json
case5/collected.json  manifest.json  001-CHAIN.txt  004-authorized_keys …
```

`engagement.md` is the page a human reads first:

```
# Offensive posture — Dilbert

`1.39.0.git` on darwin, mode `engage`, euid 504, read-only.
**10 findings**: 3 critical, 1 high, 2 medium, 1 low, 3 info.

| queue | count | what it means |
| --- | --- | --- |
| now | 4 | fix before this report is filed |
| week | 2 | schedule |
| quarter | 1 | hardening backlog |
| ignore | 1 | checked and refuted |

## Act now
| score | id | artifact | next step |
| 10.0 | CHAIN | /etc/systemd/system | 1) write a unit … 2) rewrite ExecStart … |
| 9.5 | SYSTEMD-DIR-WRITABLE | /etc/systemd/system | echo '[Service]' > … |
```

followed by the provenance block: engine version and platform, mode, how many modules ran and how many did not, how many rules from how many packs, where the artifacts and their hashes are, and that each run chains to the previous receipt.

`timeline.jsonl` is one appended line per run (`mode`, `findings`, `crit`, `high`, `act_now`, `modules_run`), so the case directory reads as a history rather than a snapshot.

## `-F html`

A single self-contained file — no scripts, no external assets, its own stylesheet inline, severity-coloured rows, score and queue columns, and the coverage table at the bottom. It is what you attach to an email when the recipient will not run `jq`.

## The bug the bundle found

The engagement run reported nothing for a world-writable `/etc/systemd/system` on a `--root` image. Cause: `mod_harden` and `mod_persist` filter **each check** by platform (`RT_P_LINUX`) — the same mistake as the module-level mask in patch 0162, one level down. A platform mask describes the live host; a `--root` image can be a Linux filesystem being read from a Mac. Both loops now read `if (!g_root && !(check->plat & my_plat)) continue;`, and a test asserts that `HARDEN-SYSTEMD-DIR` fires from macOS against a Linux fixture.

Tests: 254 checks on macOS, 253 on Linux (one skip without `jq`), green under ASan+UBSan.
