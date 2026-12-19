---
title: "Launch cost is dyld fixups, not bytes — but `fork` costs bytes"
kind: "discovery"
summary: "8 MB of inert const costs 0.01 ms but 45 MB of pointer tables costs 0.5 ms; each shell command costs 5.1 ms, so batching inside one applet beats N invocations."
tags: [latency, darwin, dyld, fork, shell, tree-sitter]
created: "2026-12-09T14:58:40.295Z"
updated: "2026-12-09T14:59:10.700Z"
---
Launch cost on darwin-arm64 is **pointer-dense data (dyld fixups), not bytes**: adding 8 MB of inert const to the 6.4 MB lazy build changed `busybox true` by 0.01 ms, while the 45 MB of tree-sitter tables it replaced cost 0.5-0.75 ms. But image size bites again inside a shell, where every non-final command forks the shell's image: the same six-applet `sh -c` costs 35.2 ms with the 6.4 MB binary and 41.3 ms with the 62 MB one. And the per-command shell overhead is ~1.9 ms on top of a 3.25 ms spawn — which sets the real rule for agent scripts.

## Bytes are free for exec, not for fork

```
6.4 MB lazy build + 8 MB inert const (14.8 MB):  3.97 → 3.98 ms    bytes free
62.8 MB with grammars linked:                    4.36 ms            fixups cost
```

`/usr/bin/time -l` agrees: 312 page reclaims for a 16 KB stub vs 343 for busybox, so there is no page-in story. dyld's fixup/bind pass scales with pointer-bearing tables — which is why patch 0085 paid, and why lazy-loading sqlite (1.35 MB), mbedtls, lua, jq or zstd would **not**: those are code and blobs, not pointer tables.

| workload | 62.8 MB | 6.4 MB |
| --- | ---: | ---: |
| `sh -c` with 6 applets | 41.26 ms | **35.15 ms** |
| `sh -c` single applet (EV_EXIT, in-process) | 5.18 ms | **4.40 ms** |
| `sh -c` 20x `true` loop (NOFORK, in-process) | 4.42 ms | 4.38 ms |
| direct spawn, no shell | 4.30 ms | **3.46 ms** |

## The per-command cost that decides how scripts should be written

| how the work is invoked | p50 |
| --- | ---: |
| direct `busybox true` (posix_spawn) | 3.25 ms |
| `busybox sh -c 'busybox true'` (fork + exec + bookkeeping) | 4.53 ms |
| `busybox sh -c '/usr/bin/true'` (fork + native exec) | 6.02 ms |
| 10 applet calls in one `sh -c` | 51.21 ms (5.1 ms each) |
| the same 10 iterations inside one `awk` | 4.05 ms |

So a shell command costs ~1.9 ms more than a direct spawn, and N applets in a script cost N × 5.1 ms. The fastest shape for a batch is one applet that loops internally (`awk`, `sed`, `lua`, `xargs`, `busybox lua --server` at 0.1 µs/req in-process), not N invocations. In-process applet loops are already collapsed by ash's NOFORK/EV_EXIT (20× `true` = 4.4 ms), and that is why `busybox sh -c` beats `/bin/sh` by 12x on loops.

```mermaid
flowchart TB
  A["3.25 ms"] --> B["direct spawn"]
  A --> C["+1.3 ms fork of the shell image, +0.6 bookkeeping"]
  C --> D["4.5-5.1 ms per command in a script"]
  D --> E["N applets = N x 5.1 ms"]
  E --> F["batch inside one applet: 4 ms total"]
  C --> G["next lever: posix_spawn/vfork in ash evalcommand"]
```
