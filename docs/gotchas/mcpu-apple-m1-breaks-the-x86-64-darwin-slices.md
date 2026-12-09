---
title: "-mcpu=apple-m1 breaks the x86_64 Darwin slices"
kind: "gotcha"
summary: "`-mcpu=apple-m1` must be gated on `-arch arm64`, not on the macOS SDK flag: on the x86_64 slices clang fails with the misleading `unsupported option '-mcpu=' for target 'arm64-apple-darwin'`, and only `build-all.sh` exercises those targets."
tags: [build, darwin, arm64, x86_64, mcpu, build-all, gotcha]
created: "2026-12-09T00:02:29.992Z"
updated: "2026-12-09T00:02:29.992Z"
---
`-mcpu=apple-m1` is an **ARM64** CPU name. It belongs on the arm64 Mach-O slices only: `vendor/build-vendor.sh` matched `*mmacosx-version-min*` and applied it to every macOS compiler, including `cc -arch x86_64`, and the x86_64 vendor build then died. `./build-all.sh` surfaced it because it builds `darwin-amd64` and `darwin-amd64-pure` — and `darwin-universal` through them — while the everyday `./build.sh darwin-arm64` kept passing.

```text
vendor/build-vendor.sh   CC_CMD
  cc -arch arm64  -mmacosx-version-min=11.0   ──► -mcpu=apple-m1  ✓
  cc -arch x86_64 -mmacosx-version-min=10.13  ──► -mcpu=apple-m1  ✗
        clang: error: unsupported option '-mcpu=' for target 'arm64-apple-darwin27.2.0'
                     ▲ empty value            ▲ the DRIVER's triple, not -arch x86_64
```

## The error message lies in a specific way

Two misleading details, both clang formatting artefacts: the option prints with an **empty value** (`-mcpu=`), and the target named is the **host** triple, not the `-arch x86_64` being compiled. Reading it literally sends you hunting for an empty `LINUX_CPU` in `build.sh`, which is not where the problem is. Reproduce in two lines:

```sh
printf 'int x;\n' > /tmp/t.c
cc -arch x86_64 -mmacosx-version-min=10.13 -O3 -mcpu=apple-m1 -c /tmp/t.c -o /tmp/t.o   # fails
cc -arch arm64  -mmacosx-version-min=11.0  -O3 -mcpu=apple-m1 -c /tmp/t.c -o /tmp/t.o   # fine
```

## The rule

Gate CPU tuning on the **arch in the compiler command**, not on the SDK flag:

```sh
case "$CC_CMD" in
*"mmacosx-version-min"*)
	case "$CC_CMD" in
	*"-arch arm64"*) VENDOR_OPT="$VENDOR_OPT -mcpu=apple-m1" ;;
	esac
	;;
```

`build.sh` already did this correctly (`if [[ "$DARCH" == arm64 ]]`); only the vendor script did not. Anything that multiplies targets — `build-all.sh`, `mklipo.sh`, the `-pure` variants — is where a per-arch flag goes wrong, and it stays invisible if you only ever build the host's own slice. After the fix, `vendor/build-vendor.sh <dir> "cc -arch x86_64 -mmacosx-version-min=10.13" …` completes with 0 errors.
