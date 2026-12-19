#!/bin/bash
# Prove the fused AArch64 AES-GCM bulk path (vendor/bb_gcm_aesce.c) is
# bit-identical to Mbed TLS's per-block GCM, and report its speed.
#
#   tests/gcm-fused-diff.sh [TARGET-OR-BINARY]   # darwin-arm64 (default) | linux-arm64
#
# Links tests/gcm_fused_diff.c against the target's built vendor objects
# (build/TARGET/vendor/obj, so run ./build.sh TARGET first). linux-arm64 runs
# in a throwaway container (docker, --network none).
#
# The argument may also be a busybox binary, because that is what
# scripts/coverage.sh hands every suite: the build dir is derived from it, so a
# `-cov` build measures its own vendor objects instead of failing with a path that
# reads `build//path/to/bin/busybox/vendor/obj`.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "${1:-}" in
*/*)
	BUILD_DIR="$(cd "$(dirname "$(dirname "$1")")" && pwd)"
	T="$(basename "$BUILD_DIR")"
	;;
"")
	T=darwin-arm64
	BUILD_DIR="$ROOT/build/$T"
	;;
*)
	T="$1"
	BUILD_DIR="$ROOT/build/$T"
	;;
esac
OBJ="$BUILD_DIR/vendor/obj"
[ -f "$OBJ/mbedtls_bb_gcm_aesce.o" ] || { echo "gcm-fused-diff: no fused GCM objects in $OBJ (build ${T%-cov} first)"; exit 1; }
nm "$OBJ/mbedtls_gcm.o" 2>/dev/null | grep -q bb_gcm_aesce_bulk \
	|| { echo "gcm-fused-diff: FAIL: $OBJ/mbedtls_gcm.o is not hooked"; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
case "$T" in
darwin-*) CC=(cc) ;;
linux-arm64) CC=(zig cc -target aarch64-linux-musl) ;;
*) echo "gcm-fused-diff: SKIP: $T is not an AArch64 target with the fused path"; exit 0 ;;
esac
"${CC[@]}" -O2 -I"$ROOT/vendor/mbedtls/include" -o "$W/gcmdiff" "$ROOT/tests/gcm_fused_diff.c" "$OBJ"/mbedtls_*.o \
	|| { echo "gcm-fused-diff: FAIL: cannot link"; exit 1; }
case "$T" in
darwin-*) "$W/gcmdiff" ;;
linux-*) docker run --rm --network none -v "$W:/t:ro" python:3.12-alpine /t/gcmdiff ;;
esac
rc=$?
[ $rc = 0 ] && echo "gcm-fused-diff: PASS ($T)" || echo "gcm-fused-diff: FAIL ($T, rc=$rc)"
exit $rc
