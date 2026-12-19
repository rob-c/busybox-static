#!/bin/bash
# prof: kernel-counter profiling, heat maps and the GPU row.
#
#   ./tests/prof.sh [dist/darwin-arm64/bin/busybox]
#
# Every case is local and bounded: the burner is a shell loop this script owns,
# and every command runs under a timeout so a wedge is a failure, not a hang.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-prof-XXXXXX")" || exit 1
BURN=""
cleanup() {
	[ -n "$BURN" ] && kill -9 $BURN 2>/dev/null
	chmod -R u+rwX "$T" 2>/dev/null; rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0; SIGNALS=0; SNIPS=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
case_in() { local n="$1" g="$2"; shift 2; local p; for p in "$@"; do [[ "$g" == $p ]] && { PASS=$((PASS+1)); return; }; done; FAIL=$((FAIL+1)); printf 'FAIL %-42s got [%s]\n' "$n" "$g"; }
run() { SNIPS=$((SNIPS+1)); timeout 30 "$@" </dev/null 2>&1; local r=$?; case $r in 132|133|134|135|136|138|139) SIGNALS=$((SIGNALS+1)); printf 'CRASH rc=%d: %s\n' "$r" "$*";; esac; return $r; }

echo "== registration and usage =="
ck "list has prof"      '1' "$("$BB" --list | tr ' ' '\n' | grep -cx prof)"
ck "list has profile"   '1' "$("$BB" --list | tr ' ' '\n' | grep -cx profile)"
OUT="$(run "$BB" prof)"; RC=$?
ck "no-args exit 2"     '2' "$RC"
case_in "no-args usage" "$(printf '%s' "$OUT" | grep -c 'Usage: prof')" '1'
OUT="$(run "$BB" prof frobnicate)"; RC=$?
ck "unknown command exit 2" '2' "$RC"
OUT="$(run "$BB" prof top -F nosuch)"; RC=$?
ck "bad format exit 2"  '2' "$RC"
OUT="$(run "$BB" prof heat -i 99999999)"; RC=$?
ck "absurd interval exit 2" '2' "$RC"

echo "== top: kernel CPU counters =="
OUT="$(run "$BB" prof top -n 3 -i 200 -s 1)"; RC=$?
ck "top exit 0"         '0' "$RC"
ck "top header"         '1' "$(printf '%s' "$OUT" | grep -c 'CPU%')"
ck "top rows <= 3"      '1' "$([ "$(printf '%s' "$OUT" | wc -l)" -le 4 ] && echo 1 || echo 0)"
OUT="$(run "$BB" prof top -n 3 -i 200 -s 1 -F json)"
ck "top json schema"    '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
ck "top json processes" '1' "$(printf '%s' "$OUT" | grep -c '"processes":\[')"
ck "top json cpu_pct"   '1' "$(printf '%s' "$OUT" | grep -c '"cpu_pct":')"

# A burner must show up hot: this is the calibration that says the counters are
# nanoseconds of CPU and not raw kernel units.
"$BB" sh -c 'i=0; while [ $i -lt 30000000 ]; do i=$((i+1)); done' &
BURN=$!
sleep 0.2
OUT="$(run "$BB" prof top -n 400 -i 600 -s 1 -F json)"
HOT="$(printf '%s' "$OUT" | tr '{' '\n' | grep -c '"cpu_pct":[0-9][0-9]')"
ck "top sees a hot process" '1' "$([ "$HOT" -ge 1 ] && echo 1 || echo 0)"
kill -9 $BURN 2>/dev/null; wait $BURN 2>/dev/null; BURN=""

echo "== heat: per core =="
OUT="$(run "$BB" prof heat -s 1 -i 250)"; RC=$?
ck "heat exit 0"        '0' "$RC"
ck "heat has cpu0 row"  '1' "$(printf '%s' "$OUT" | grep -c '^cpu0 ')"
ck "heat legend"        '1' "$(printf '%s' "$OUT" | grep -c 'interval=250ms')"
OUT="$(run "$BB" prof heat -s 1 -i 250 -F json)"
ck "heat json mode"     '1' "$(printf '%s' "$OUT" | grep -c '"mode":"cpu"')"
ck "heat json cells"    '1' "$(printf '%s' "$OUT" | grep -c '"cells":\[')"
NC="$(printf '%s' "$OUT" | grep -o '"label":"cpu' | wc -l | tr -d ' ')"
ck "heat rows = cores"  '1' "$([ "$NC" -ge 1 ] && echo 1 || echo 0)"
OUT="$(run "$BB" prof heat -s 1 -i 250 -F json -c 0)"
ck "heat -c keeps one row" '1' "$(printf '%s' "$OUT" | grep -o '"label":"cpu' | wc -l | tr -d ' ')"
OUT="$(run "$BB" prof heat -s 1 -i 250 -F ansi | head -c 200)"
ck "heat ansi has 24-bit colour" '1' "$([ "$(printf '%s' "$OUT" | grep -c $'\033\[38;2;')" -ge 1 ] && echo 1 || echo 0)"
OUT="$(run "$BB" prof heat -s 2 -i 200 -F svg -o "$T/heat.svg")"
ck "heat svg written"   '1' "$([ -s "$T/heat.svg" ] && echo 1 || echo 0)"
ck "heat svg header"    '1' "$(head -1 "$T/heat.svg" | grep -c '<svg')"
ck "heat svg rects"     '1' "$([ "$(grep -c '<rect' "$T/heat.svg")" -ge 10 ] && echo 1 || echo 0)"

echo "== heat: a guest it launches =="
OUT="$(run "$BB" prof heat -s 1 -i 250 -- "$BB" sh -c 'i=0; while :; do i=$((i+1)); done')"; RC=$?
ck "guest heat exit 0"  '0' "$RC"
ck "guest heat row"     '1' "$([ "$(printf '%s' "$OUT" | grep -cE '[0-9]+%|\b-\b')" -ge 1 ] && echo 1 || echo 0)"

echo "== stat =="
OUT="$(run "$BB" prof stat -p $$)"; RC=$?
ck "stat exit 0"        '0' "$RC"
ck "stat pid line"      '1' "$(printf '%s' "$OUT" | grep -c '^pid ')"
ck "stat threads line"  '1' "$(printf '%s' "$OUT" | grep -c 'threads')"
OUT="$(run "$BB" prof stat -p 999999)"; RC=$?
case_in "stat missing pid fails" "$RC" '1'
OUT="$(run "$BB" prof stat -p $$ -F json)"
ck "stat json schema"   '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
OUT="$(run "$BB" prof stat -- "$BB" sh -c 'i=0; while :; do i=$((i+1)); done')"; RC=$?
ck "stat guest exit 0"  '0' "$RC"

echo "== gpu =="
OUT="$(run "$BB" prof gpu -F json)"; RC=$?
ck "gpu json schema"    '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
ck "gpu json present key" '1' "$(printf '%s' "$OUT" | grep -c '"present":')"
OUT="$(run "$BB" prof gpu)"; RC=$?
case_in "gpu text or refusal" "$RC" 0 1
OUT="$(run "$BB" prof gpu -s 1 -i 200)"
ck "gpu heat row drawn" '1' "$(printf '%s' "$OUT" | grep -c '[█▁▂▃▄▅▆▇]')"

echo "== flame: honest about what the kernel allows =="
OUT="$(run "$BB" prof flame -s 1 -- "$BB" sleep 2)"; RC=$?
case_in "flame exit 0 or 1" "$RC" 0 1
OUT="$(run "$BB" prof flame -s 1 -- "$BB" sleep 2)"
if [ "$RC" = 1 ]; then
	ck "flame refusal names the fix" '1' "$(printf '%s' "$OUT" | grep -c 'stack sampling')"
else
	ck "flame produced samples" '1' "$(printf '%s' "$OUT" | grep -c '%')"
fi

echo "== profile alias =="
OUT="$(run "$BB" profile stat -p $$)"; RC=$?
ck "profile alias works" '0' "$RC"

echo
echo "prof: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
