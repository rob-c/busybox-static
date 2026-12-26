#!/bin/bash
# Build the bt applet plus a standalone harness binary, for a working tree whose
# full link is temporarily broken by other work (see tests/bt.sh header).
#   ./tests/bt-harness.sh            -> /tmp/bin/bt
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
B="$ROOT/build/darwin-arm64"
mkdir -p /tmp/bin

make -C "$ROOT/src" O="$B" \
	miscutils/bt.o miscutils/bt_hci.o miscutils/bt_darwin.o miscutils/bt_linux.o \
	>/tmp/bt-build.log 2>&1 || { grep -E 'error' /tmp/bt-build.log | head -20; exit 1; }

# The applet library references every applet main; the ones that are not part of
# this harness get an empty stub so the link can succeed without a full build.
clang -O1 -o /tmp/bin/bt.raw \
	"$B/miscutils/bt.o" "$B/miscutils/bt_hci.o" "$B/miscutils/bt_darwin.o" \
	"$B/miscutils/bt_linux.o" "$B/libbb/lib.a" 2>&1 \
	| grep '^  "_' | sed 's/.*"_\(.*\)".*/\1/' | sort -u > /tmp/missing.txt || true
{
	echo '/* applet mains not linked into the harness */'
	grep -v '^bt_main$' /tmp/missing.txt | sed 's/^/int /; s/$/(void){return 0;}/'
} > /tmp/stubs.c
clang -O1 -o /tmp/bin/bt /tmp/stubs.c \
	"$B/miscutils/bt.o" "$B/miscutils/bt_hci.o" "$B/miscutils/bt_darwin.o" \
	"$B/miscutils/bt_linux.o" "$B/libbb/lib.a"
rm -f /tmp/bin/bt.raw
echo "/tmp/bin/bt built from $(basename "$B")"
