---
title: "Seatbelt rule precedence is about wildcard vs filtered, not first-vs-last"
kind: "discovery"
summary: "Measured: read denies are absorbing while a canonical filtered write allow survives a blanket write deny in any order; `--strict-fs` exec needs unfiltered process-exec plus `(literal \"/\")`, and `file-map-executable` was not needed once that literal existed."
tags: [seatbelt, sandbox, sbpl, macos, box, ssh, precedence]
created: "2026-12-17T17:40:08.042Z"
updated: "2026-12-17T17:42:45.950Z"
---
Seatbelt profile ordering is decided by rule *shape*, not just position, and the two `.c` files in this tree disagreed about which way it went. Measured on this macOS with `sandbox_init()` in a child per case (open a path, report errno).

```text
profile                                                 open /etc/hosts
(allow file-read*) (deny file-read* (literal ...))      allowed      <- wildcard allow wins
(deny file-read* (literal ...)) (allow file-read*)      allowed
(deny file-read*) (allow file-read* (literal ...))      DENIED       <- blanket deny wins
(deny file-read* (subpath /etc)) (allow ... literal)    DENIED
```

## Measured refinement (same macOS 27.2, canonical `/private/...` paths, sandbox-exec)

The read-side table above is order-independent and reproduces; the *write* side behaves differently, so the rule has to be stated per operation class:

```
reads                                                 result
(allow file-read*) (deny file-read* (literal F))       DENIED
(deny file-read* (literal F)) (allow file-read*)       DENIED
(allow file-read*) (deny file-read-data (subpath F))   DENIED

writes                                                      result
(deny file-write*) (allow file-write* (literal+subpath D))  ALLOWED
(allow file-write* (literal+subpath D)) (deny file-write*)  ALLOWED
(deny file-write*) (allow file-write* (subpath /tmp/D))     DENIED   <- non-canonical path, not precedence
```

For `file-read*` a denial is absorbing; for `file-write*` a correctly-named (canonical, `literal` + `subpath`) allow survives a blanket deny in either order. A rule written with the short `/tmp/...` path never matches the vnode and reads as a losing allow.

## What that means for the profiles here

- A **wildcard allow** (`(allow file-read*)`, `(allow default)`) defeats a filtered *read* deny only when the filter names the non-canonical path; with the canonical path the deny wins.
- A **blanket read deny** is not undone by a later filtered allow, in either order.
- A **blanket write deny** *is* survivable by a filtered write allow that names the canonical path (`box --root`/`--rw` rely on this and are verified end-to-end).

## Consequences in the tree

- `networking/ssh.c` (`sandbox_apply`): the specific allows (`/dev/urandom`, and `/etc/resolv.conf` for `-L`) come before the blanket denies; the fd is also already open, which is what really keeps rekey working.
- `miscutils/box_darwin.c` (`darwin_build_sbpl`): base policy plus filtered `--root`/`--rw` write allows (canonical, `literal` + `subpath`), then `--ro`/`--deny` denials last. Verified: writes inside `--root` succeed, outside are EPERM, `--deny` is absolute.
- `--strict-fs` exec needs `process-exec` (or `process-exec*`) *unfiltered* — a `(target self)` filter on the same line confines exec to self and everything fails with EPERM — plus `(literal "/")` so dyld's CacheFinder can open the root. With both, `/bin/ls`, `/usr/bin/id`, `/bin/cat` and a dynamic `python3` all start under strict-fs. `(allow file-map-executable)` turned out **not** to be needed once the root literal was present (measured: `(allow process-exec)` alone, with `(literal "/")`, starts `/bin/ls`); do not add dead rules on the strength of the older note.

When editing a profile, test the pair you actually rely on rather than reasoning from the order.
