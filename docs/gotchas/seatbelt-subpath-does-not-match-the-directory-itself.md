---
title: "Seatbelt subpath does not match the directory itself, or the root"
kind: "gotcha"
summary: "Emit `(literal P)` and `(subpath P)` for the canonical path, and always include `(literal \"/\")` in a deny-default profile — otherwise creates inside an allowed dir fail and every exec aborts inside dyld."
tags: [seatbelt, sandbox, box, dyld, subpath]
created: "2026-12-17T17:29:40.537Z"
updated: "2026-12-17T17:29:40.537Z"
---
Seatbelt matches *vnode* paths, so a rule must name the canonical path, and `(subpath P)` is a prefix match on `"P/"` that does not match `P` itself. Three separate sandbox behaviours fall out of that, and getting any of them wrong produces a profile that looks right and either permits nothing or aborts every exec.

## Rules that follow

- **Both forms per path.** `(subpath /work)` lets a process modify `/work/x` but not create `/work/new` — the create is checked against the directory inode, which only `(literal /work)` covers.
- **Canonical paths only.** `/tmp`, `/var`, `/etc` are symlinks on macOS; a rule written `/tmp/x` never matches what the kernel checks (`/private/tmp/x`). A hand-written profile allowing `(subpath "/tmp/ordtest")` denied every write there, which looks exactly like a working deny.
- **`(literal "/")` is load-bearing in a deny-default profile.** `dyld`'s `CacheFinder` opens the root directory before mapping the shared cache, so a profile built only from `(subpath ...)` rules makes *every* binary abort with SIGABRT inside `CacheFinder`, with no output at all — not an EPERM, so it reads as "the sandbox is broken". Strict mode also needs `/private/var/select` (where macOS records the default shell).

```mermaid
flowchart LR
  R["rule path P"] --> L["(literal P)<br/>create/modify P itself"]
  R --> S["(subpath P)<br/>anything under P/"]
  L --> OK1["write /work/new.txt"]
  S --> OK2["write /work/sub/new.txt"]
  S -.->|"does NOT cover"| NO1["write /work/new.txt"]
  C["canonicalisation"] --> C1["/tmp/x -> /private/tmp/x"]
  C1 --> C2["rules must use the resolved path"]
  D["(literal '/') in deny-default"] --> D1["dyld CacheFinder can open the root"]
  D1 --> D2["exec works; without it: SIGABRT, no output"]
```

## Proving it

```sh
printf '(version 1)(deny default)(allow process-exec* process-fork)
(allow sysctl-read)(allow file-read-metadata)(allow file-read* (subpath "/usr"))\n' > p.sb
sandbox-exec -f p.sb /bin/echo HI     # SIGABRT, empty output: add (literal "/")
sandbox-exec -f allow-tmp-only.sb /bin/sh -c 'echo x > /tmp/sroot/a'          # denied
sandbox-exec -f allow-private-tmp.sb /bin/sh -c 'echo x > /tmp/sroot/a'       # allowed
```

The end-to-end regression is section 11 of `tests/security-adversarial.sh` (`box.strict_fs_executes`, `box.strict_fs_writes_inside_root`, `box.rw_writable`).
