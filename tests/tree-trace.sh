#!/bin/bash
# tests/tree-trace.sh - cross-platform tests for `tree --trace` (--route/--path).
#
# Usage: ./tests/tree-trace.sh [path/to/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0; FAIL=0; SIGNALS=0
ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
ck_re() {
	if [[ "$3" =~ $2 ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s no /%s/ in [%s]\n' "$1" "$2" "$(printf '%s' "$3" | head -4 | tr '\n' ' ')"
	fi
}
ck_no() {
	if [[ "$3" =~ $2 ]]; then
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s unexpected /%s/\n' "$1" "$2"
	else
		PASS=$((PASS+1))
	fi
}
run() {
	timeout 20 "$BB" "$@" </dev/null 2>&1
	local r=$?
	case $r in
	132|133|134|135|136|138|139)
		SIGNALS=$((SIGNALS+1))
		printf 'CRASH rc=%d: %s\n' "$r" "$*"
		;;
	esac
	return $r
}
json_ok() {
	python3 -c 'import json,sys; d=json.load(sys.stdin); assert isinstance(d,list) and d; print("json ok")' 2>/dev/null
}

OS="$(uname -s)"
echo "=== tree-trace ($OS): $BB ==="

echo "== 1. Loopback trace & aliases =="
OUT="$(run tree --trace 127.0.0.1 -L 4 -C 2 -t 300)"; RC=$?
ck "trace.lo.rc"                0 "$RC"
ck_re "trace.lo.root"           '^127\.0\.0\.1 ' "$OUT"
ck_re "trace.lo.via"            'via ' "$OUT"
ck_re "trace.lo.hop1"           '1  127\.0\.0\.1' "$OUT"
ck_re "trace.lo.localhost"      'localhost' "$OUT"
ck_re "trace.lo.reached"        'REACHED' "$OUT"
ck_re "trace.lo.rtt"            '[0-9]+\.[0-9]+ms' "$OUT"
ck_re "trace.lo.footer"         'nodes \(trace\)' "$OUT"

OUT_R="$(run tree --route 127.0.0.1 -L 3 -C 1 -t 300)"; RC=$?
ck "trace.alias_route.rc"       0 "$RC"
ck_re "trace.alias_route.ok"    'REACHED' "$OUT_R"

OUT_P="$(run tree --path 127.0.0.1 -L 3 -C 1 -t 300)"; RC=$?
ck "trace.alias_path.rc"        0 "$RC"
ck_re "trace.alias_path.ok"     'REACHED' "$OUT_P"

OUT_NR="$(run tree --trace 127.0.0.1 -L 3 -C 1 -t 300 --noreport)"
ck_no "trace.noreport"          'nodes \(trace\)' "$OUT_NR"

echo "== 2. JSON & multi-target =="
OUT_J="$(run tree --trace 127.0.0.1 -L 3 -C 1 -t 300 -J)"; RC=$?
ck "trace.json.rc"              0 "$RC"
ck "trace.json.valid"           'json ok' "$(printf '%s' "$OUT_J" | json_ok)"
ck_re "trace.json.mode"         '"mode":"trace"' "$OUT_J"
ck_re "trace.json.reached"      'REACHED' "$OUT_J"

OUT_M="$(run tree --trace 127.0.0.1 127.0.0.1 -L 3 -C 1 -t 300 -J)"; RC=$?
ck "trace.multi.rc"             0 "$RC"
ck "trace.multi.json_valid"     'json ok' "$(printf '%s' "$OUT_M" | json_ok)"

echo "== 3. Error handling =="
OUT_E="$(run tree --trace)"; RC=$?
ck "trace.no_target_fails"      1 "$([ "$RC" -ne 0 ] && echo 1 || echo 0)"

OUT_BAD="$(run tree --trace nonexistent.invalid.example -L 2 -C 1 -t 200)"; RC=$?
ck "trace.unresolvable_no_crash" 0 "$RC"
ck_re "trace.unresolvable_note" 'resolve failed' "$OUT_BAD"

echo
echo "tree-trace ($OS): $PASS passed, $FAIL failed, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
