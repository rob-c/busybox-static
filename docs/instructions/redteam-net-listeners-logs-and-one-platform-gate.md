---
title: "redteam: listeners, auth logs, one platform gate, chain verification"
kind: "instruction"
summary: "`redteam net` maps listeners to their owning binary and flags unowned ones, `redteam logs` reports who logged in and which accounts were created, `rt_live_ok()` is the single platform gate, and `-Q timeline.jsonl` verifies a case chain."
tags: [redteam, net, listeners, logs, chain, platform-mask]
created: "2026-12-19T02:16:01.677Z"
updated: "2026-12-19T02:16:01.677Z"
---
`redteam` can now say what is listening and which binary serves it, and who logged in before you did. The platform-mask bug that bit three patches running is gone at the root: one function decides it.

```mermaid
flowchart LR
  P["/proc/net/tcp, tcp6, udp, udp6"] --> N["mod_net<br/>listener + inode"]
  N -->|"inode -> /proc/pid/fd"| O["owner pid + comm"]
  O -->|"rt_pkg_owner(exe)"| U["NET-UNOWNED-LISTENER<br/>HIGH"]
  L["auth.log, secure, system.log"] --> G["mod_logs<br/>accepted / failed / accounts"]
  M["every platform mask"] --> H["rt_live_ok(mask)"]
```

## `net`: listeners, from the inside

Reads `/proc/net/{tcp,tcp6,udp,udp6}`, resolves each socket inode to a pid by scanning `/proc/<pid>/fd`, then asks the package database who owns that binary.

```
$ busybox redteam net -q            # in a container with one listener
sev=INFO cat=recon id=NET-LISTEN state=CONFIRMED attack=T1046 artifact=any:47011
        evidence: tcp any:47011 uid=0 pid=12 (nc)
```

- `NET-LISTEN-ANY` (MED) when the port is one from the sensitive set (22, 23, 445, 1433, 2375, 3306, 3389, 5432, 5900, 6379, 9200, 11211, 2049, 27017 …) *and* bound to every interface; a loopback listener stays INFO because it is not reachable.
- `NET-UNOWNED-LISTENER` (HIGH) when `/proc/<pid>/exe` is a binary no package owns — the same provenance query `packages` uses, so a custom service and a payload look different.
- Under `--root` it reports `NET-NOPROC` REFUTED: a mounted image has no kernel, and saying so is better than returning nothing. On macOS (no `/proc/net`) it says the same and points at the `sockets` module.

## `logs`: who was here before me

Reads `/var/log/auth.log`, `secure`, their `.1` rotations, and macOS's `system.log`, up to 4 MiB each:

| finding | when |
|---|---|
| `LOG-SSH-ACCEPTED` (INFO) | key logins summarised per user and source: `alice from 10.0.0.5 (2), bob from 10.9.9.9 (1)` |
| `LOG-AUTH-FAIL-SPIKE` (MED) | 20+ failures, with the sources that produced them |
| `LOG-USER-CREATED` (HIGH) | `new user:` in the auth log — an account someone added |
| `LOG-USERADD` / `LOG-USERDEL` | the tool was run, max 3 each |
| `LOG-SUDO-COMMAND` | `COMMAND=` entries, three of them |
| `LOG-EMPTY` (MED) | the auth log exists and is zero bytes: it was cleared |
| `LOG-NONE` (REFUTED) | nothing readable from here |

A red team asks "did someone else get in first" as often as "can I", and the answer was already on disk.

## One gate for every platform mask

`rt_live_ok(mask)` is now the only place a mask is consulted:

```c
static int rt_live_ok(unsigned mask)
{
	if (!mask || g_root)
		return 1;          /* a --root image is judged on its own terms */
	return (mask & rt_my_plat_mask()) != 0;
}
```

Four tables call it — the module table, `hchecks[]`, `pchecks[]`, and the rule platform field — and the `!g_root &&` guard no longer has to be remembered at each site. Three of the last four bugs were this exact mistake one level apart; now there is one place to get it wrong instead of four.

## `-Q` reads a third schema: the case timeline

`timeline.jsonl` lines carry `"schema":3`, the run hash and the previous run's hash, and `-Q timeline.jsonl` walks them in order:

```
$ busybox redteam config -Q ./case/timeline.jsonl -q
sev=INFO cat=drift id=CASE-CHAIN-OK state=CONFIRMED
        evidence: 2 run(s), 0 broken link(s)
```

Drop a run from the middle and the next line's `prev` no longer matches: `CASE-CHAIN-BROKEN` (HIGH) with the line number. So one flag now compares three things, decided by the file's own `"schema"`: a findings report, a state snapshot, or a chain of custody.

## The trap, fourth time

A block comment containing `/proc/*/fd` closed itself at the `*/` inside `*/fd`, and the next forty lines became code. That is the second time this session a comment's text ended its own comment (`/home/*` in patch 0163). The rule I wrote in the docs then — "no `*/` inside a block comment" — was written but not applied. It is applied now, and the two spots are the only ones in the file.

Tests: 268 checks on macOS, 267 on Linux (one skip without `jq`), green under ASan+UBSan.
