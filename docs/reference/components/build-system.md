# The build system

## What it does

`./build.sh TARGET` produces a complete tree for one of 17 targets
(`darwin-arm64`, `darwin-amd64`, `-pure` libSystem-only variants,
`darwin-universal`, `linux-{arm64,amd64}` in musl/glibc/dynamic flavours,
`freebsd-{arm64,amd64}`, `windows-{amd64,arm64}`), with two isolation variants:
`COVERAGE=1` (instrumented, `build/<target>-cov`) and `SANITIZE=1`
(ASan+UBSan, `build/<target>-san`), both of which leave `dist/` alone.

## How it does it

The script writes the target's `.config`, builds the vendor libraries, then runs
busybox's own `make -C src O=build/<target>` with the cross-toolchain. Three
rules are encoded in it and each has cost someone a day:

- **Frameworks stay off the link line.** Darwin frameworks are reached through
  `darwin_lazy.h`, so `-Wl,-framework,IOKit` never appears and the `-pure`
  variants keep their libSystem-only contract.
- **The applet table is a stale host tool.** `applets/applet_tables` includes the
  source tree's `applets.h` at its own compile time; after adding an applet the
  generated `applet_tables.h` is silently stale until the binary and the header
  are deleted and rebuilt.
- **`-pure` means what it says.** A `-pure` link that pulls in a framework fails
  the build rather than shipping a binary that only loads on a developer's Mac.

## Why that's useful

The matrix is the test: a change that only builds on the machine it was written
on is not done, and every platform conditional in the tree has a target that
compiles it. Isolation variants mean coverage and sanitizer runs never touch the
artefacts someone else is measuring, which is what makes two sessions in the same
tree survivable.
