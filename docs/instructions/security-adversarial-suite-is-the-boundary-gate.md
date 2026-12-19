---
title: "security-adversarial.sh is the boundary gate: 70 checks, run it before shipping"
kind: "instruction"
summary: "Run `bash tests/security-adversarial.sh dist/darwin-arm64/bin/busybox` (70 checks, ~5 s) before shipping: it encodes every path-traversal, sandbox-policy, PATH-hijack, exit-status, numeric-option and git-ownership finding in this tree."
tags: [tests, security, box, seatbelt, release]
created: "2026-12-17T17:34:46.554Z"
updated: "2026-12-17T17:40:31.555Z"
---
`tests/security-adversarial.sh` is the suite that encodes every boundary finding in this tree: run it against the binary you are about to ship, on the platform you are shipping, before any release. It is fast (about 5 s on Darwin) and fails loudly, so there is no reason to skip it.

## What it covers (70 checks, sections 1-16)

- 1 patchapply: `../` traversal, absolute `b//tmp/...`, outside deletes, symlink writes; a valid in-tree patch still applies.
- 2-3 `run`/`job`: planted `stdout`/`stderr`/`timeline` symlinks, world-writable roots, `--ctl` on a regular file, `../` in job ids.
- 4 `bat --diff` never executes a hostile `git` from `PATH`.
- 5 git credentials: exact host match, plain-text `http://` refused.
- 6 `rg -z` bounded decompression; a PCRE2 match-limit surfaces as an error, not a silent no-match.
- 7 vendor tarball SHA-256 verification.
- 8 `nc -e` / `-lk -e` disabled at build time.
- 9 TLS error prefixes and the ssl_client idle deadline.
- 10 `dpkg -x` / `cpio -id` (CVE-2023-39810) path traversal.
- 11 `box`: `--strict-fs` executes at all, writes land only inside `--root`/`--rw`, `--ro` is read-only, `--deny` is absolute, `--net loopback` cannot reach an external address.
- 12 `gron` refuses `http(s)://` and never runs a planted `busybox` from `PATH`.
- 13 `duckdb :memory: "<SQL>"` executes the SQL and creates no file named after it.
- 14 `fd`, `scc`, `codestat` exit non-zero for a named path that does not exist.
- 15 `run`/`peek` reject `inf`, `NaN` and negative values instead of converting them.
- 16 `git` refuses a repository whose `.git` belongs to another user (the CVE-2022-24765 shape); the refusal needs a second uid, so the check asserts the guard exists and that an owned repo still opens.

```mermaid
flowchart LR
  A["src/ change"] --> B["./build.sh darwin-arm64"]
  B --> C["dist/darwin-arm64/bin/busybox"]
  C --> D["security-adversarial.sh (70)"]
  C --> E["box-parity.sh (47)"]
  C --> F["agent-ops.sh (1299)"]
  D --> G{FAIL=0 ?}
  E --> G
  F --> G
  G -->|yes| H["ship"]
  G -->|no| A
```

## How to run it

```sh
./build.sh darwin-arm64
bash tests/security-adversarial.sh dist/darwin-arm64/bin/busybox   # expect FAIL=0
```

Pass the *installed* `dist/.../bin/busybox`, not `build/.../busybox`: several checks use applet symlinks and the lazy tree-sitter dylib that only exist next to the installed binary (`llm-tools-parity.sh` reports grammar failures otherwise).

Section 11 needs Seatbelt, so on Linux those checks self-skip; keep them running on a Mac. Sections 12-16 are platform-independent apart from the second-uid requirement in 16.
