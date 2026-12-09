#!/bin/bash
# grep vs rg, measured with build/bench-driver (posix_spawn, no shell in the loop).
#
#   ./scripts/bench-grep.sh [busybox] [corpus]
#
# Three arms per row: rg, busybox grep (block fast path), and busybox grep with
# BB_GREP_NOFAST=1 (the reference line loop). The last arm is what patch 0061
# has to be faster than without changing a byte of output.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
CORPUS="${2:-${TMPDIR:-/tmp}/bb-grep-corpus}"
DRIVER="$ROOT/build/bench-driver"
RG="${RG:-$(command -v rg || echo "$HOME/.pi/agent/bin/rg")}"
[ -x "$DRIVER" ] || { echo "missing $DRIVER (run ./build.sh darwin-arm64)" >&2; exit 1; }
[ -x "$BB" ] || { echo "missing $BB" >&2; exit 1; }

mkdir -p "$CORPUS"
[ -f "$CORPUS/big.c" ] || "$BB" sh -c 'i=0; while [ $i -lt 400000 ]; do echo "line $i posix_spawn_$i(kqueue$i) err_$i.timeout"; i=$((i+1)); done' > "$CORPUS/big.c"
[ -f "$CORPUS/nomatch.c" ] || "$BB" sh -c 'i=0; while [ $i -lt 400000 ]; do echo "line $i nothing_to_find_here kqueue$i"; i=$((i+1)); done' > "$CORPUS/nomatch.c"
[ -f "$CORPUS/oneline.c" ] || "$BB" sh -c 'i=0; while [ $i -lt 250000 ]; do printf "abcdefghij"; i=$((i+1)); done' > "$CORPUS/oneline.c"
[ -f "$CORPUS/tiny.txt" ] || printf 'alpha\nbeta\ngamma\n' > "$CORPUS/tiny.txt"
[ -f "$CORPUS/small.txt" ] || printf 'beta\n' > "$CORPUS/small.txt"

t() { "$DRIVER" "${RUNS:-15}" 3 "$@" 2>/dev/null | sed -n 's/.*p50=\([0-9.]*\).*/\1/p'; }
row() { # row NAME ARGS...   (ARGS after the program, per arm)
	local name="$1"; shift
	local a b c
	a="$(t "$RG" --no-config "$@")"
	b="$(t "$BB" grep "$@")"
	c="$(t env BB_GREP_NOFAST=1 "$BB" grep "$@")"
	printf '%-38s %9s %9s %9s %8s\n' "$name" "${a:--}" "${b:--}" "${c:--}" \
		"$(awk -v x="$c" -v y="$b" 'BEGIN{ if (x>0 && y>0) printf "%.1fx", x/y; else print "-" }')"
}

echo "corpus: $CORPUS ($("$BB" ls -l "$CORPUS/big.c" | "$BB" awk '{print $5}') bytes, 400k lines)"
echo "binary: $BB"
printf '%-38s %9s %9s %9s %8s\n' "workload" rg "bb fast" "bb slow" speedup
row "literal, 400k matches"            posix_spawn "$CORPUS/big.c"
row "literal -c"                       -c posix_spawn "$CORPUS/big.c"
row "literal -q, no match"             -q nothere "$CORPUS/big.c"
row "literal, no match at all"         nothere "$CORPUS/nomatch.c"
row "case-insensitive -i"              -i POSIX_SPAWN "$CORPUS/big.c"
row "regex with literal anchor"        'posix_spawn[a-z_]*' "$CORPUS/big.c"
row "-n line numbers"                  -n posix_spawn "$CORPUS/big.c"
row "two literals (-e -e)"             -e posix_spawn -e kqueue "$CORPUS/big.c"
row "single 2.5MB line"                abcdefghij "$CORPUS/oneline.c"
row "startup floor (tiny file)"        beta "$CORPUS/tiny.txt"
row "recursive over src/"              -r "search_prepare" "$ROOT/src"
