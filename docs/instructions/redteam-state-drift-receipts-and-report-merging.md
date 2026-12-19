---
title: "redteam: state drift, chained receipts, and merging reports"
kind: "instruction"
summary: "`redteam -k DIR` now writes a state snapshot and a hash-chained receipt, `-Q` compares either a findings report or a state snapshot, `report:FILE` merges a fleet's reports into one, and `--only !module` excludes."
tags: [redteam, drift, snapshot, receipt, chain-of-custody, merge]
created: "2026-12-19T01:30:55.097Z"
updated: "2026-12-19T01:30:55.097Z"
---
`redteam` now answers "what changed on this host", keeps a hash-chained receipt for every run in a case directory, merges a fleet's per-host reports into one document, and lets `--only` exclude a module. All four fold into flags that already existed, because the CLI has used all 32 of `getopt32`'s option bits since patch 0160.

```mermaid
flowchart LR
  R["run"] --> K["-k DIR"]
  K --> N["notes + artifacts"]
  K --> S["state.json<br/>schema 2 snapshot"]
  K --> P["receipt.json<br/>run hash, prev, snapshot hash"]
  S -->|"-Q state.json"| D["drift: added / removed /<br/>mode / content"]
  R2["host A report"] -->|"report:a.json"| M["one merged report"]
  R3["host B report"] -->|"report:b.json"| M
```

## State snapshots and drift

`-k DIR` writes `state.json`: every path that matters, with mode, owner and SHA-256 — `/etc/{passwd,shadow,sudoers,crontab,ssh/sshd_config,ld.so.preload,pam.d/*,hosts,environment,rc.local}`, the unit, cron, logrotate and polkit directories (their entries, not just the directory), `LaunchDaemons`/`LaunchAgents`/`periodic`, and the `$HOME` dotfiles an attacker edits. Home paths are recorded as `~/...` so the same snapshot compares under any home.

`-Q` reads the file and the file says what it is: `"schema":2` is a snapshot, schema 1 is a findings report, so one flag compares either. Drift:

```
sev=HIGH cat=drift id=STATE-ADDED   artifact=/etc/systemd/system/b.service
sev=HIGH cat=drift id=STATE-CONTENT artifact=~/.ssh/authorized_keys
sev=MED  cat=drift id=STATE-MODE    artifact=/etc/hosts
sev=INFO cat=drift id=STATE-SUMMARY artifact=…/state.json
```

Content and mode changes on a sensitive file are HIGH, on anything else MED; a removal is what an attacker cleaning up leaves behind. This is the question a findings baseline cannot answer: `-Q report.json` says "still exploitable", `-Q state.json` says "something on this host changed".

## Receipts: chain of custody in one file

Every run in a case directory writes `receipt.json` with the hash of its own findings, the hash of the snapshot it produced, and **`prev`** — the `run` hash of the previous receipt. Editing a past report or dropping one breaks the chain:

```
run1: {"run":"2e2c2714…","prev":null}
run2: {"run":"9a41be07…","prev":"2e2c2714…"}   ← links to run1
```

The run hash is over `id␟artifact␟sev␟state␟evidence` per finding, so it is independent of the output format: a SARIF export and a JSON export of the same run hash the same.

## `report:FILE` — merge what already happened

A targets line may be `report:web-1.json`. The findings array is read back, each object re-added with the report's own name as the label, and the merge is recorded:

```
sev=MED cat=config id=HARDEN-HOSTS artifact=web-1:/etc/hosts
sev=MED cat=config id=HARDEN-HOSTS artifact=db-1:/etc/hosts
sev=INFO cat=merge id=MERGE-SUMMARY artifact=…/web-1.json   "contributed 3 finding(s) as web-1"
```

Ten hosts, ten reports, one SARIF for the client — and dedupe by id+artifact is automatic.

## `--only '!module'`

`-m '!persist'` excludes, `-m 'harden,!harvest'` selects and excludes, `-m '!*'` selects nothing. Same shape as `-t 'k8s,!legacy'` and `-E 'allow,!deny'`, so there is one exclusion syntax to remember instead of three.

## The bug this round repeated, and the rule that ends it

`rt_home()` is the root under `--root`, so `rt_rp(home + "/.ssh/authorized_keys")` roots it twice and the file silently does not exist — exactly the bug from patch 0161, in new code. The helper is `rt_state_one_fp(fp, fpred, logical, …)`: the caller passes the filesystem path and the logical path separately, and there is no way to double-root it. When adding code that touches `$HOME`, take the pair, never a single string.

Tests: 221 checks on macOS, 220 on Linux (one skip without `jq`), green under ASan+UBSan.
