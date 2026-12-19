---
title: "Grammar subset, build isolation, and the applet name-table fix"
kind: "instruction"
summary: "`TS_GRAMMARS` now defaults to `core` (14 languages, 14.1 MB vs 62.6 MB), `BUILD_DIR`/`DIST_DIR` isolate a build, the installer holds a per-target lock, and `applets/Kbuild.src` finally depends on the source-tree `include/applets.h`. Measured: linux-arm64 60 → 18 MB, darwin dylib 54 → 11 MB."
tags: [build, size, treesitter, grammars, isolation, applet_tables, kbuild]
created: "2026-12-18T11:34:37.040Z"
updated: "2026-12-18T11:34:37.040Z"
---
Three knobs and two build-graph fixes now decide how big an artifact gets; use them instead of editing `build.sh` per experiment.

## Grammar selection (the whole size story)

`TS_GRAMMARS` defaults to `core`: c cpp python javascript typescript tsx go rust bash java json yaml html css. Measured on linux-arm64: the 53 grammars are **62.6 MB of objects** (52.9 MB of the linked text, 84% of the binary), the 14 core ones are **14.1 MB**. `TS_GRAMMARS=full` restores all 53; `TS_GRAMMARS=c,rust,go,sql` takes an explicit list (names as in `vendor/treesitter/grammars/`). `ast langs` prints exactly what got compiled in — that, not the build log, is the check. The vendor stamp key includes `TS_GRAMMARS`, so switching rebuilds the grammar objects. Measured results: linux-arm64 static 60 → 18 MB, darwin grammar dylib 54 → 11 MB. Windows inlines grammars (`TS_LAZY=0`, no `.dll` in `ts_langs.c`'s name list), so it gets the same reduction by subsetting, not by laziness.

## Isolation and install safety

- `BUILD_DIR=... DIST_DIR=... ./build.sh <target>` keeps a verification build out of `build/<target>` and `dist/`. Use it whenever another session may be building the same tree.
- The installer takes `$DIST/.install.<target>.lock` (mkdir lock, 300 s ceiling) and retries once after clearing `dist/<target>`. Before this, two overlapping installs produced `rm: … Directory not empty` and left an empty `bin/`.

## The stale name table

`src/applets/applet_tables.c` and `usage.c` `#include "../include/applets.h"` — the **source-tree** copy. `src/applets/Kbuild.src` now lists `$(srctree_slash)include/applets.h` as a prerequisite, so a `//applet:` edit rebuilds the table. Verify with `touch src/include/applets.h && make -C build/<target> applets/applet_tables`; before the fix nothing was remade and the new applet silently vanished from `--list` and from the symlink farm.

```mermaid
flowchart LR
  A["//applet: line<br/>src/miscutils/x.c"] --> B["gen_build_files.sh<br/>src/include/applets.h"]
  B -->|"Kbuild.src prerequisite<br/>(fixed)"| C["applet_tables<br/>name table"]
  C --> D["--list + busybox.links"]
  A --> E["objtree include/applets.h"]
  E --> F["appletlib.o"]
```
