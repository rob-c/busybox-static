---
title: "The rg/fd provider switch: probe, link, report, and never clobber"
kind: "instruction"
summary: "PI_MANAGED_TOOLS_RG_FD_PROVIDER=busybox makes rg/fd relative symlinks to the packaged busybox: probe from --caps, report providedBy, never clobber a real file, detect the link with lstat."
tags: [rg, fd, provider, tools, symlink, tests]
created: "2026-12-09T11:50:24.107Z"
updated: "2026-12-09T11:50:24.107Z"
---
A provider switch that decides *where a tool comes from* has to be visible in three places, or it is a setting nobody can trust: the probe (what the build can serve), the report (what the name currently is), and the human-readable line (what it means).

## What was added to pi-managed-tools

- `BuildProbe.rg` / `BuildProbe.fd`, read from `busybox --caps` features.
- `readRgFdProvider(env)` — `busybox` only when `PI_MANAGED_TOOLS_RG_FD_PROVIDER` says so; unset or any other value stays `upstream`.
- `busyboxRgFdNames(busyboxPath, features?)` — the subset of `rg`/`fd` this build advertises.
- `linkBusyboxApplet(name, busyboxPath, binDir, plat)` — a **relative** symlink written through a temp name and renamed, so a crash cannot leave a half-written link and a moved agent directory still resolves.
- `isBusyboxLink(path, busyboxPath)` — `lstat`, not `stat`: the question is whether this path *is* a link, and `stat` follows it.
- `ToolReport.providedBy: "busybox"`, set only when the link is in place, and `toolLine()` printing `busybox applet (<version>)` with no `latest` claim.

```mermaid
flowchart TD
  E["PI_MANAGED_TOOLS_RG_FD_PROVIDER"] -->|busybox| P["busyboxProviderPath(): caps advertise rg/fd?"]
  E -->|unset / upstream| D["upstream download path, unchanged"]
  P -->|yes| L["linkBusyboxApplet(): relative symlink<br/>temp name + rename, real file refused"]
  L --> R["ToolReport.providedBy = busybox"]
  R --> S["toolLine: 'busybox applet (ver)', no latest"]
  P -->|no| D
```

## Rules the implementation keeps

- A **real file** at `<binDir>/rg` is never replaced; only a missing path or an existing symlink is.
- Under `upstream` the download path is untouched, so the switch is a no-op unless asked for.
- `inspectTools` never fetches a release tag for a busybox-provided name.
- The update loop links *before* asking whether the platform has a release, so it works where the upstream assets have no build.

## Tests

`tests/rg-fd-provider.test.ts` uses a shell-script stand-in for busybox. Write its JSON with `printf '%s' '<json>'`: embedding `"` inside a double-quoted shell argument silently drops the quotes, which made every parse come back empty. Cases: provider parsing, caps→names, probe flags, link creation and replacement, refusing a real file, `updateTools` under both providers (unsupported platform so nothing downloads), `inspectTools` reporting, status line.
