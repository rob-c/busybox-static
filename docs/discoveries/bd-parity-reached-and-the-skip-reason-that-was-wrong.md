---
title: "`bd` parity reached (4/4) — and the SKIP reason was a prompt, not Dolt"
kind: "discovery"
summary: "`bd` now exits 1 for an unknown id like upstream, and BD_NON_INTERACTIVE=1 lets the bd parity harness run: 4 agreed / 0 differed — the earlier SKIP blamed Dolt when the real cause was an interactive prompt."
tags: [bd, parity, exit-codes, non-interactive, diagnosis]
created: "2026-12-23T13:46:53.507Z"
updated: "2026-12-23T13:46:53.507Z"
---
Both applets now have measured behavioural parity: **`bd` 4 agreed / 0 differed** and **`prek` 7 agreed / 0 differed** against the upstream binaries on this machine. The bd number needed two fixes — one in `bd`'s exit contract, and one that exposed my own wrong diagnosis from two rounds earlier.

## The bd exit contract

```text
$ bd show nosuchissue
bd: no such issue: nosuchissue                                            exit 1
```

Upstream exits 1 for an unknown id; `busybox bd` exited 2 (usage), which made "no such issue" indistinguishable from a malformed command line — a difference a script cannot work around. Eighteen call sites now route through `bd_no_such()`, and the suite asserts both the status and the message.

## The diagnosis that was wrong

`tests/parity-bd.sh` used to report:

> SKIP — upstream bd did not start here (its embedded Dolt did not come up within 25s)

That was wrong. `bd init` asks **`Enable auto-export? [y/N]`** and blocks on an empty stdin; with no answer it waits ~90 s and then cancels. `BD_NON_INTERACTIVE=1` (documented in `bd init --help`) makes it finish in about six seconds. The harness had blamed a database daemon for a prompt, which is exactly the kind of plausible-but-unverified reason this project's own rules exist to prevent — and it stood for two rounds because a SKIP looks like caution.

```mermaid
flowchart LR
    A["parity-bd.sh"] --> B["BD_NON_INTERACTIVE=1"]
    B --> C["bd init ~6s"]
    C --> D["same sequence on both"]
    D --> E["issues, ready_after_close,<br/>closed_status, bad_id_rc"]
    E --> F["4 agreed, 0 differed"]
```

## Measured

```text
parity-bd:   4 agreed, 0 differed
parity-prek: 7 agreed, 0 differed
syntax:      125 passed, 0 failed
prek-bd:     48 passed, 0 failed
```

Compared for `bd`: issue count after two creates, ready count after closing the blocker, the closed issue's status, and the exit code for an unknown id. Ids are never compared — each store generates its own prefix, and upstream embeds Dolt while this one writes JSONL.

## What this changes about the earlier claim

The honest summary is now: two of the four absorbed tools have *behavioural* parity on the observables their harnesses check (`prek`, `bd`), and two have only surface coverage (`shellcheck` 5/8 codes, `gh` 8/43 commands). The next parity work is those two, and the reason to do it is the same as here: a missing flag or a wrong exit code is invisible to a command-name count and decisive to a user.
