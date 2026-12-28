---
title: "pi usage audit: how much of 31 days of commands busybox could have satisfied directly"
kind: "discovery"
summary: "31-day pi usage audit: 87,518 commands / 229.5 h; ~5,000 s/month reachable by busybox (mostly modelled waitfor overshoot), ~1,745 s measured; a 1:1 applet swap is a wash; the hard floor is 47.6% (pytest/build/node/docker/ruff)."
tags: [audit, latency, corpus, waitfor, bb.applet]
created: "2026-12-27T05:03:43.532Z"
updated: "2026-12-27T05:03:43.532Z"
---
A 31-day corpus of pi shell usage (87,518 commands from 184 session JSONLs) shows that substituting busybox applets for what actually ran is worth ~5,000 s/month (0.6% of 229.5 recorded hours), most of it modelled rather than measured — because a busybox applet launch costs the same ~5.5 ms as BSD sed/grep/cat, and 47.6% of the time is pytest/build/node/docker/ruff.

```mermaid
flowchart LR
  A["87,518 commands<br/>826,306 s"] --> B["47.6% real work<br/>pytest/build/node/docker/ruff"]
  A --> C["~350k s text handling"]
  C --> D["1:1 swap: wash<br/>busybox applet = BSD tool"]
  C --> E["pays: python spawn<br/>N forks -> 1 lua<br/>slow macOS tools<br/>sleep -> waitfor"]
  E --> F["~5,000 s/mo reachable<br/>3,327 modelled + 1,745 measured"]
```

## The corpus (reproduce with the scripts in /tmp/pi-usage on this machine)

- Window 2026-11-25 .. 2026-12-26; 87,518 commands: 85,295 bash + 2,187 busybox_job starts + 36 busybox_run (from `~/.pi/agent/sessions/**` and `~/.pi/workflows/projects/**`; each record `{ts, proj, tool, cmd, durMs, isError}`).
- 826,306 s recorded (229.5 h), p50 255 ms, p90 11,536 ms, 3,964 errors (4.5%), 3,566 null durMs.
- 45.9% of seconds sit in 6,968 rows whose durMs exceeds the wall gap to the next command in the same project — concurrent agents and idle-inclusive timing; treat the total as an upper bound.
- 5.3% of calls (4,616) in the 30 s+ bands hold 80.9% of the time. Top families: pytest 283,234 s (34.3%), python-heredoc-edit 132,481, python-other 116,097, busybox-direct 46,802, search 41,006, node 36,467, build-make 30,632, docker 25,478, file-read 20,499, ruff 17,192.

## What the build already does, and what it cannot

- Leading token: busybox binary 4,753 calls (5.4%, 18,111 s); managed busybox symlink drop-ins (rg 10,976, git 3,002, timeout 1,511, jq 468, fd 268) 16,739 (19.1%, 89,060 s); applet-named system tools (sed 10,980, grep 5,333, cat 4,125, ls 2,812 …) 30,535 (34.9%, 202,604 s) — these are BSD binaries, not busybox; other 40,244 (46%, 534,643 s).
- A 1:1 applet swap is a wash (sed -n 13.3 vs peek 14.0 ms; grep|head 16.4 vs busybox rg 17.9; sed -i 14.0 vs sd 14.4; cat>f<<EOF 29.8 vs writefile 43.2).
- It pays where: python spawn is removed (python3 -c json 51.7 vs jq 16.7 ms; heredoc edit 46.0 vs sd 14.4), N forks collapse into one lua process (3 rg|head 479 → bb.search 89 ms), a slow macOS tool is replaced (ps 122-166, lsof 357-478, perl shasum 30.6 → 16.1 ms), and blind `sleep N` becomes `waitfor` (model-estimated 3,327 s of the ~5,072 s total; measured remainder ~1,745 s).
- Hard floor: pytest + build-make + node + docker + ruff = 393,003 s (47.6%) is real work.

## Traps and gaps found

- `bb.applet('basename', …)` in-process segfaulted after ~6 calls: the 0224 no-fork path passed Lua's interned strings to busybox applets, and basename's bb_get_last_path_component_strip() writes into argv. Fixed in patch 0226 (copy argv into an 8 KB mutable buffer); regression in tests/lua-helpers.sh.
- `syntax` has no javascript/typescript engines although vendor/libbb_grammars.dylib contains `_tree_sitter_javascript/typescript/tsx`; without BB_GRAMMARS every tree-sitter feature reports "unsupported language".
- waitfor has no --load-below; `busybox sysctl -n vm.loadavg` prints 2 raw struct bytes.
- busybox sed is GNU-style: `sed -i ''` fails (7/10 in corpus). `busybox sh -c 'sed …'` silently runs /usr/bin/sed.
- Prompt rules gate busybox_replace on a sha256/peek precondition met 288 times against 7,614 python-heredoc edits; subagents get no busybox_* tool at all (0/59 allowlists); skills still document 33 of 69 bb.* helpers and 397 of 426 applets.
