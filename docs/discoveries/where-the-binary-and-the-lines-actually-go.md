---
title: "84% of the binary was tree-sitter tables; count dead source through #include edges"
kind: "discovery"
summary: "84% of the static binary was tree-sitter tables, now ~14 MB because TS_GRAMMARS defaults to core (linux 60 → 18 MB); dead source is 72 files / 27,596 lines, 22 retired and 50 behind live applet options."
tags: [size, loc, build, treesitter, dead-code, tls, overhead, measurements]
created: "2026-12-18T11:15:15.452Z"
updated: "2026-12-18T11:47:53.710Z"
---
Measured, not estimated: two thirds of the Linux static binary was tree-sitter tables, and "dead source" has to be computed through `#include` edges and config symbols, not by matching object names.

## Where the bytes were, and what they are now

`linux-arm64`, ELF, before the grammar subset: text **63.2 MB**, of which tree-sitter `ts_*` tables were **52.9 MB** (84%), the vendored libraries 1.8 MB, and all 375 applet entry points together 0.66 MB. Per-grammar sizes are lumpy: `sql` 13.0 MB, `c_sharp` 5.8, `haskell` 4.2, `kotlin` 4.1, `scala` 4.0, `cpp` 3.5; the 14 core languages are 14.1 MB together.

With `TS_GRAMMARS=core` as the default: `linux-arm64` and `linux-amd64` 60 → **18 MB**, darwin grammar dylib 54 → **11 MB** (binary unchanged at 7.0 MB). Startup was never the issue: 200 × `busybox true` = 1.28 s (≈6.4 ms each), and `build.sh:517-521` records that keeping frameworks off the link line is worth 1.0–1.3 ms per command.

## Counting dead source correctly

A name-only scan ("no `.o` ⇒ dead") reported 100 files / 42,152 lines and was **wrong**: 19 `#include "x.c"` edges fold files into live translation units (`od_bloaty.c`←`od.c`, `nc_bloaty.c`←`nc.c`, `fdisk_*.c`←`fdisk.c`, `lzo1x_c.c`, `pw_encrypt_*.c`), and host programs (`applets/usage.c`, `applet_tables.c`, `usage_pod.c`, `individual.c`) never produce a target object. Closing over `#include` from the 1,366 live roots gave **72 files / 27,596 lines**.

Of those, 22 files / ~12,300 lines are now retired: `util-linux/volume_id/unused_*.c` (12 files, 1,182 lines) in patch 0155, and the legacy TLS stack (10 files, 9,926 lines: `tls.c`, `tls_pstm*.c`, `tls_aes*.c`, `tls_rsa.c`, `tls_fe.c`, `tls_sp_c32.c`) in patch 0156 — replaced by Mbed TLS in patch 0081 and `CONFIG_TLS=n` in every shipped config, with `config TLS` kept in `networking/Config.src` as a no-op so the `ENABLE_TLS` guards in `http.c`/`waitfor.c` still compile.

**50 files / 15,273 lines remain**, and they are *not* dead: each sits behind a live applet option (selinux tools, `modutils-24` behind `FEATURE_2_4_MODULES`, flashcp/flash_eraseall, inotifyd, rfkill, bbconfig, ar, mkfs_reiser, last, tune2fs, nologin, the klibc helpers). Deleting them removes build options, a product decision rather than cleanup.

```mermaid
flowchart LR
  A["src .c 800"] --> B["1,366 live roots<br/>compiled .o + hostprogs"]
  B --> C["#include 'x.c' closure<br/>19 more TUs"]
  A --> D["72 unreached<br/>27,596 lines"]
  D --> E["22 retired<br/>volume_id + legacy TLS"]
  D --> F["50 left<br/>live applet options"]
```
