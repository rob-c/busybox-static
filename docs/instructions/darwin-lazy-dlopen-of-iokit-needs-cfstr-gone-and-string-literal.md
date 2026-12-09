---
title: "Darwin lazy dlopen of IOKit needs CFSTR gone and literal property keys"
kind: "instruction"
summary: "Making iostat/lsblk dlopen IOKit instead of linking it drops 386 dyld initializers — but only after CFSTR() is removed and the kIO* property keys are passed as their literal strings."
tags: [darwin, iokit, corefoundation, startup-latency, dlopen]
created: "2026-12-08T21:42:04.406Z"
updated: "2026-12-08T21:42:04.406Z"
---
Building the Darwin binary with `-framework IOKit -framework CoreFoundation -lresolv` put 4 dylibs on the link line and 386 dyld static initializers in front of `main()` on every command; iostat and lsblk are the only users of IOKit, so they now `dlopen()` it on first use and `nslookup` uses its in-tree resolver. Two details decide whether this works at all: `CFSTR("...")` must be removed (it emits a reference to `___CFConstantStringClassReference`, which re-links CoreFoundation by itself), and IOKit's `kIO*Key` symbols cannot be `dlsym`ed because they are string literals in the SDK headers, not exported data.

```text
busybox iostat|lsblk
   └─ bb_darwin_lazy_init()            src/libbb/darwin_lazy.c
        ├─ dlopen IOKit.framework ──────► bb_dl_IOServiceMatching, IOIteratorNext, ...
        └─ dlopen CoreFoundation.framework ► bb_dl_CFRelease, CFGetTypeID, ...
   └─ applet source keeps its shape via the #defines in include/darwin_lazy.h
        └─ CFSTR(kIOBSDNameKey)  →  bb_cfstr_cached("BSD Name")
```

## How to do it

- `src/libbb/darwin_lazy.c` + `src/include/darwin_lazy.h`: `bb_darwin_lazy_init()` dlopens `/System/Library/Frameworks/IOKit.framework/IOKit` and `.../CoreFoundation.framework/CoreFoundation`, then fills function-pointer globals (`bb_dl_CFRelease`, `bb_dl_IOServiceMatching`, …). The header `#define`s the CF/IOKit names onto those pointers, so the applet sources keep their shape.
- Call `bb_darwin_lazy_init()` at the top of `iostat_main()`/`lsblk_main()`. Register the object in `src/libbb/Kbuild.src` (`lib-y += darwin_lazy.o`) — an empty translation unit everywhere but Darwin, same trick as `mntent.o`.
- Replace `CFSTR(kIOBSDNameKey)` with `bb_cfstr_cached("BSD Name")` — the literal is what the SDK header defines; grep `$SDK/System/Library/Frameworks/IOKit.framework/Headers/IOBSD.h` and `.../storage/IOMedia.h` for `#define kIO`.
- `#define kCFAllocatorDefault ((CFAllocatorRef)0)` and `#define kIOMasterPortDefault ((mach_port_t)0)`: NULL is what both of them are, and spelling it out removes the last two data-symbol references.
- `src/libbb/darwin_lazy.c` must include `<locale.h>` **before** `libbb.h`, because with locale support off `libbb.h` does `#define setlocale(x,y) ((void)0)` and CoreFoundation's `<locale.h>` prototype then fails to parse. iostat.c already documents this for its own includes.
- Nslookup: `#define USE_LIBC_RESOLV 0` on `__APPLE__`; its in-tree `bb_ns_*` implementations speak the same wire format as Apple's `res_9_*`.
- Drop `EXTRA_LDLIBS_BASE` in `build.sh` for Darwin, then check: `otool -L dist/darwin-arm64/bin/busybox` shows one image and `DYLD_PRINT_INITIALIZERS=1 busybox true 2>&1 | grep -c initializ` prints 5 (was 386).

## Proving it still works

`iostat -d` must list devices and `lsblk` must list `disk0/disk0s1/...` — and note that both print nothing when IOKit access is denied by a sandbox, so compare against a plain `cc … -framework IOKit` probe (21 IOMedia objects were reachable when busybox showed none) before blaming the shim. `nslookup localhost` output must be byte-identical to the pre-change binary.
