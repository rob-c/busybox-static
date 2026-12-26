---
title: "Darwin frameworks are dlopen()ed and probed, never linked — and `wifi cf` proves it"
kind: "architecture"
summary: "Use bb_darwin_group()/`wifi cf` to probe CoreFoundation, SystemConfiguration and Apple80211 at runtime: nothing is linked, absence is reported with a reason, and requirement sets stay minimal."
tags: [darwin, corefoundation, dlopen, licensing, apple80211, systemconfiguration, probe]
created: "2026-12-20T16:22:42.928Z"
updated: "2026-12-20T16:22:42.928Z"
---
This fork never links an Apple framework: CoreFoundation, IOKit, SystemConfiguration and the private Apple80211 are all opened with `dlopen()` on first use and *probed*, so one binary serves every macOS release and no Apple object code is distributed. When a group or one of its symbols is missing the answer is "absent, because X", never a crash and never a guess.

## The rule, and why it is a rule

- **No `-framework` on the link line, no copying, no dyld-cache extraction.** The toolbelt is GPLv2 and ships sources; Apple's SDK agreement does not allow statically pulling their code into a redistributed binary, and there is nothing to gain — `dlopen` of the OS's own frameworks is ordinary dynamic linking, and it keeps the "one static binary per target" promise intact.
- **The assertion is checkable**: `otool -L build/darwin-arm64/busybox` lists exactly one dylib, `/usr/lib/libSystem.B.dylib`. `tests/wifi.sh` asserts it with `otool -L "$BB" | grep -icE 'CoreFoundation|IOKit|SystemConfiguration|Apple80211'` → 0.
- **Never use `CFSTR("...")` in these files**: it emits a reference to `___CFConstantStringClassReference` and pulls CoreFoundation back onto the link line. Build the string with `CFStringCreateWithCString` (that is what `bb_cfstr()` in `src/include/darwin_lazy.h` does).

## Version tolerance is symbol probing, not version sniffing

- `int bb_darwin_group(int group)` resolves one group: `BB_LDG_CF`, `BB_LDG_IOKIT`, `BB_LDG_SC`, `BB_LDG_A80211`. It returns `0` present / `-1` absent and keeps `got/want` plus the first missing symbol in `ldg[i].why`. It never calls `bb_error_msg_and_die()`; only `bb_darwin_lazy_init()` (used by iostat/lsblk) still dies, preserving that contract.
- `bb_darwin_osversion()` reads `ProductVersion` from `/System/Library/CoreServices/SystemVersion.plist`; `darwin_kernel_version()` reads `kern.osrelease`. Both are shown in the report as labels only — the decision is always the symbol probe, because a version number cannot tell you whether a private selector still exists.
- `wifi cf` and `wifi cf -J` print the table (`{"schema":1,"command":"cf","product":"27.2.1","kernel":"27.2.0","groups":{...},"linked":"none"}`). That output is the bug report a user pastes when their macOS disagrees with yours.

```mermaid
flowchart TD
    A[wifi cf / first use] --> B{bb_darwin_group g}
    B -->|dlopen absolute path| C[CoreFoundation / IOKit /<br/>SystemConfiguration / Apple80211]
    C -->|all required symbols| D[present: got/want]
    C -->|dlopen fails or a symbol missing| E[absent + reason<br/>'2 of 3 symbols, first missing: X']
    D --> F[applet reads the fact]
    E --> G[applet reports UNKNOWN<br/>with the reason]
    F --> H[JSON schema 1, exit 0/1]
    G --> H
```

## Requirement sets must be the smallest that work

Two measured cases where a bigger requirement set made a healthy OS read "absent":

- **`SCDynamicStoreRelease` is not exported on macOS 27.2.1** (probe said `2 of 3 symbols, first missing: SCDynamicStoreRelease`). An `SCDynamicStoreRef` is a CFType, so `CFRelease()` is the release path; requiring the symbol reported a working framework as broken.
- **Apple80211 has no per-field getters any more**: `GetSSID`/`GetBSSID`/`GetRSSI`/`GetNoise`/`GetRate`/`GetChannel` are all absent on 27.x, while `Open`, `Close`, `BindToInterface`, `Get`, `Set`, `GetPower`, `SetPower`, `Scan`, `StartMonitoringEvent` are present. So the required set is five symbols and everything else goes through the generic `Get(handle, selector, buf, *len)` / `Set` API — which is also why the selector sweep, not a header, is how you find the numbers on a new release.

## Traps met while wiring this up

- **`<locale.h>` must precede `libbb.h`** in any file that reaches CoreFoundation: with locale support off, `libbb.h` does `#define setlocale(x,y) ((void)0)`, and the SDK's `locale.h:56` then fails with `expected identifier or '('`. `src/procps/iostat.c` and now `src/miscutils/wifi.c` both include `<locale.h>` first for this reason.
- **`SystemVersion.plist`'s first `<string>` is not `ProductVersion`** on 27.x — taking it returned a UUID (`04E08ABC-D9A2-11F1-...`). Match the `<key>ProductVersion</key>` line first, then take the next `<string>`.
- `Apple80211` on disk is a dyld-cache stub: `nm -gU` reports zero symbols while `dlsym` finds them, so "is the API there" must be answered by `dlsym`, never by inspecting the file.
