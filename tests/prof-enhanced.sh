#!/bin/bash
# prof-enhanced.sh - comprehensive cross-platform test suite for enhanced `prof`.
#
# Tests all enhanced & new profiler subcommands on Darwin, Linux and FreeBSD:
#   - prof flame (text/collapsed/json/svg/speedscope, -g grep, -o FILE, interactive SVG)
#   - prof offcpu (blocked/wait-channel profiling: wchan / ki_wmesg / wait states)
#   - prof record (portable .prof format with metadata + -w offcpu flag)
#   - prof report (offline rendering, filtering, stdin '-', 3rd-party folded stacks)
#   - prof diff (text/json/red-blue differential SVG flame graph, regression & improvement)
#   - prof mem (RSS/VSZ/fault time-series, leak-slope detection, VMA table, json, svg)
#   - prof bench (multi-run stats: min/p50/p95/max/mean/stddev, CPU, RSS, faults, csw)
#   - prof top (--sort cpu|rss|io|threads|faults, -g filter, extended json)
#   - prof stat (vsize, faults, csw, io, fds, per-thread table & thread_list json)
#   - prof heat (multi-core cpu0..cpuN, real per-thread PID heat map, svg/json/ansi)
#   - error handling & signal safety (exit codes, zero crashes)
#
# Usage: ./tests/prof-enhanced.sh [path/to/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-prof-enh-XXXXXX")" || exit 1
BG_PIDS=()
cleanup() {
	for p in "${BG_PIDS[@]:-}"; do
		[ -n "$p" ] && kill -9 "$p" 2>/dev/null
	done
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0; SIGNALS=0; SNIPS=0
ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-48s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
ck_ge() {
	if [ "${3:-0}" -ge "$2" ] 2>/dev/null; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-48s want >= [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
run() {
	SNIPS=$((SNIPS+1))
	timeout 30 "$@" </dev/null 2>&1
	local r=$?
	case $r in
	132|133|134|135|136|138|139)
		SIGNALS=$((SIGNALS+1))
		printf 'CRASH rc=%d: %s\n' "$r" "$*"
		;;
	esac
	return $r
}

OS="$(uname -s)"
echo "=== prof-enhanced ($OS): $BB ==="

echo "== 1. Enhanced stat (extended counters & per-thread breakdown) =="
OUT="$(run "$BB" prof stat -p $$)"; RC=$?
ck "stat exit 0"                 '0' "$RC"
ck "stat has pid line"           '1' "$(printf '%s\n' "$OUT" | grep -c '^pid ')"
ck "stat has single threads line" '1' "$(printf '%s\n' "$OUT" | grep -c 'threads')"
ck "stat has vsize"              '1' "$(printf '%s\n' "$OUT" | grep -c 'vsize')"
ck "stat has faults"             '1' "$(printf '%s\n' "$OUT" | grep -c 'faults')"
ck "stat has csw"                '1' "$(printf '%s\n' "$OUT" | grep -c 'csw')"
ck "stat has io & fds"           '1' "$(printf '%s\n' "$OUT" | grep -c 'fds')"
ck "stat has stack sampling"     '1' "$(printf '%s\n' "$OUT" | grep -c 'stack sampling available')"
ck_ge "stat has per-thread tid row" 1 "$(printf '%s\n' "$OUT" | grep -c '  tid ')"

OUT="$(run "$BB" prof stat -p $$ -F json)"; RC=$?
ck "stat json exit 0"            '0' "$RC"
ck "stat json vsize_bytes"       '1' "$(printf '%s' "$OUT" | grep -c '"vsize_bytes":')"
ck "stat json minflt"            '1' "$(printf '%s' "$OUT" | grep -c '"minflt":')"
ck "stat json vol_csw"           '1' "$(printf '%s' "$OUT" | grep -c '"vol_csw":')"
ck "stat json open_fds"          '1' "$(printf '%s' "$OUT" | grep -c '"open_fds":')"
ck "stat json thread_list"       '1' "$(printf '%s' "$OUT" | grep -c '"thread_list":\[')"
ck "stat json sampled_threads>0" '1' "$(printf '%s' "$OUT" | grep -cE '"sampled_threads":[1-9]')"

OUT="$(run "$BB" prof stat -F json -o "$T/stat.json" -p $$)"; RC=$?
ck "stat -o writes file"         '0' "$RC"
ck "stat -o file valid json"     '1' "$(grep -c '"schema":1' "$T/stat.json")"

echo "== 2. Enhanced top (--sort & -g filter & extended JSON) =="
for sk in cpu rss io threads faults; do
	OUT="$(run "$BB" prof top -n 5 -i 100 -s 1 --sort "$sk")"; RC=$?
	ck "top --sort $sk exit 0" '0' "$RC"
	ck "top --sort $sk header" '1' "$(printf '%s\n' "$OUT" | grep -c 'CPU%')"
done
OUT="$(run "$BB" prof top -n 5 -i 100 -s 1 --sort bogus)"; RC=$?
ck "top bad --sort exit 2"       '2' "$RC"

OUT="$(run "$BB" prof top -n 5 -i 100 -s 1 -F json)"; RC=$?
ck "top json vsize_bytes"        '1' "$(printf '%s' "$OUT" | grep -c '"vsize_bytes":')"
ck "top json faults"             '1' "$(printf '%s' "$OUT" | grep -c '"faults":')"
ck "top json io_bytes"           '1' "$(printf '%s' "$OUT" | grep -c '"io_bytes":')"

OUT="$(run "$BB" prof top -n 10 -i 100 -s 1 -g sh -F json)"; RC=$?
ck "top -g filter exit 0"        '0' "$RC"
ck "top -g matches shell"        '1' "$(printf '%s' "$OUT" | grep -c 'sh')"

echo "== 3. Enhanced heat (multi-core & per-thread PID heat) =="
OUT="$(run "$BB" prof heat -s 1 -i 200 -F json)"; RC=$?
ck "heat cpu json exit 0"        '0' "$RC"
NC="$(printf '%s' "$OUT" | grep -o '"label":"cpu[0-9]*"' | wc -l | tr -d ' ')"
ck_ge "heat sees >=1 core"       1 "$NC"
if [ "$OS" = "FreeBSD" ]; then
	NCPU_SYS="$(sysctl -n hw.ncpu 2>/dev/null || echo 1)"
	ck "freebsd heat matches hw.ncpu" "$NCPU_SYS" "$NC"
fi

OUT="$(run "$BB" prof heat -s 1 -i 150 -F json -- "$BB" sh -c 'i=0; while :; do i=$((i+1)); done')"; RC=$?
ck "heat guest json exit 0"      '0' "$RC"
ck "heat guest mode=pid"         '1' "$(printf '%s' "$OUT" | grep -c '"mode":"pid"')"
ck "heat guest has cells"        '1' "$(printf '%s' "$OUT" | grep -c '"cells":\[')"

echo "== 4. Enhanced flame (text/collapsed/json/svg/speedscope, real stacks) =="
BURN_CMD='i=0; while :; do i=$((i+1)); done'
OUT="$(run "$BB" prof flame -s 1 -i 25 -- "$BB" sh -c "$BURN_CMD")"; RC=$?
ck "flame text exit 0"           '0' "$RC"
ck_ge "flame text has % rows"    1 "$(printf '%s\n' "$OUT" | grep -c '%')"
ck "flame text has samples hdr"  '1' "$(printf '%s\n' "$OUT" | grep -c 'samples')"

OUT="$(run "$BB" prof flame -s 1 -i 25 -F collapsed -- "$BB" sh -c "$BURN_CMD")"; RC=$?
ck "flame collapsed exit 0"      '0' "$RC"
ck_ge "flame collapsed lines"    1 "$(printf '%s\n' "$OUT" | grep -cE '^.+ [0-9]+$')"

OUT="$(run "$BB" prof flame -s 1 -i 25 -F json -- "$BB" sh -c "$BURN_CMD")"; RC=$?
ck "flame json exit 0"           '0' "$RC"
ck "flame json schema"           '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
ck "flame json stacks array"     '1' "$(printf '%s' "$OUT" | grep -c '"stacks":\[')"
ck "flame json mode key"         '1' "$(printf '%s' "$OUT" | grep -c '"mode":')"

OUT="$(run "$BB" prof flame -s 1 -i 25 -F svg -o "$T/flame.svg" -- "$BB" sh -c "$BURN_CMD")"; RC=$?
ck "flame svg exit 0"            '0' "$RC"
ck "flame svg header"            '1' "$(head -1 "$T/flame.svg" | grep -c '<svg')"
ck_ge "flame svg has frames"     1 "$(grep -c 'class="fg"' "$T/flame.svg")"
ck "flame svg interactive script" '1' "$(grep -c '<script>' "$T/flame.svg")"
ck "flame svg Reset Zoom"        '1' "$(grep -c 'Reset Zoom' "$T/flame.svg")"
ck_ge "flame svg Search"         1 "$(grep -c 'Search' "$T/flame.svg")"

OUT="$(run "$BB" prof flame -s 1 -i 25 -F speedscope -o "$T/flame.speedscope.json" -- "$BB" sh -c "$BURN_CMD")"; RC=$?
ck "flame speedscope exit 0"     '0' "$RC"
ck "speedscope schema url"       '1' "$(grep -c 'speedscope.app/file-format-schema.json' "$T/flame.speedscope.json")"
ck "speedscope shared frames"    '1' "$(grep -c '"shared":{"frames":\[' "$T/flame.speedscope.json")"
ck "speedscope sampled profile"  '1' "$(grep -c '"type":"sampled"' "$T/flame.speedscope.json")"

# Verify multi-frame native ELF symbolization on Linux & FreeBSD with python3
if command -v python3 >/dev/null 2>&1 && { [ "$OS" = "Linux" ] || [ "$OS" = "FreeBSD" ]; }; then
	OUT="$(run "$BB" prof flame -s 1 -i 20 -F collapsed -- python3 -c 's=0
for i in range(50000000): s+=i')"; RC=$?
	ck "flame python3 exit 0" '0' "$RC"
	ck_ge "flame python3 multi-frame (;)" 1 "$(printf '%s\n' "$OUT" | grep -c ';')"
	ck_ge "flame python3 resolved symbols (!)" 1 "$(printf '%s\n' "$OUT" | grep -c '!')"
	ck "flame python3 not stuck at _start" '0' "$(printf '%s\n' "$OUT" | grep -cx 'ld-.*_start [0-9]*')"
fi

echo "== 5. Off-CPU / wait-channel profiling (prof offcpu) =="
OUT="$(run "$BB" prof offcpu -s 1 -i 100 -- "$BB" sleep 3)"; RC=$?
ck "offcpu text exit 0"          '0' "$RC"
ck_ge "offcpu has % row"         1 "$(printf '%s\n' "$OUT" | grep -c '%')"
if [ "$OS" = "Linux" ]; then
	ck_ge "offcpu linux shows wchan" 1 "$(printf '%s\n' "$OUT" | grep -ciE 'sleep|nanosleep|hrtimer|wait')"
elif [ "$OS" = "FreeBSD" ]; then
	ck_ge "offcpu bsd shows ki_wmesg" 1 "$(printf '%s\n' "$OUT" | grep -ciE 'nanslp|sleep|wait')"
else
	ck_ge "offcpu darwin shows wait" 1 "$(printf '%s\n' "$OUT" | grep -ciE 'waiting|sleep')"
fi

OUT="$(run "$BB" prof offcpu -s 1 -i 100 -F svg -o "$T/offcpu.svg" -- "$BB" sleep 3)"; RC=$?
ck "offcpu svg exit 0"           '0' "$RC"
ck "offcpu svg header"           '1' "$(head -1 "$T/offcpu.svg" | grep -c '<svg')"
ck "offcpu svg title"            '1' "$(grep -c 'prof offcpu:' "$T/offcpu.svg")"
ck_ge "offcpu svg cool palette"  1 "$(grep -cE 'hsl\((19[0-9]|2[0-3][0-9]),' "$T/offcpu.svg")"

OUT="$(run "$BB" prof offcpu -s 1 -i 100 -F json -- "$BB" sleep 3)"; RC=$?
ck "offcpu json exit 0"          '0' "$RC"
ck "offcpu json stacks"          '1' "$(printf '%s' "$OUT" | grep -c '"stacks":\[')"

echo "== 6. Record & Report (offline .prof workflow) =="
OUT="$(run "$BB" prof record -s 1 -i 40 -o "$T/app.prof" -- "$BB" sh -c "$BURN_CMD")"; RC=$?
ck "record exit 0"               '0' "$RC"
ck "record header prof-v1"       '1' "$(head -1 "$T/app.prof" | grep -c '^# prof-v1 ')"
ck_ge "record has folded lines"  1 "$(grep -cv '^#' "$T/app.prof")"

OUT="$(run "$BB" prof record -w -s 1 -i 100 -o "$T/off.prof" -- "$BB" sleep 3)"; RC=$?
ck "record -w (offcpu) exit 0"   '0' "$RC"
ck "record -w header kind=offcpu" '1' "$(head -1 "$T/off.prof" | grep -c 'kind=offcpu')"

OUT="$(run "$BB" prof report "$T/app.prof")"; RC=$?
ck "report text exit 0"          '0' "$RC"
ck_ge "report text has %"        1 "$(printf '%s\n' "$OUT" | grep -c '%')"

OUT="$(run "$BB" prof report -F svg -o "$T/rep.svg" "$T/app.prof")"; RC=$?
ck "report svg exit 0"           '0' "$RC"
ck "report svg valid"            '1' "$(head -1 "$T/rep.svg" | grep -c '<svg')"

OUT="$(run "$BB" prof report -F speedscope -o "$T/rep.ss.json" "$T/app.prof")"; RC=$?
ck "report speedscope exit 0"    '0' "$RC"
ck "report speedscope valid"     '1' "$(grep -c 'speedscope.app' "$T/rep.ss.json")"

# Synthetic 3rd-party folded stacks (e.g. from perf/async-profiler) + -g grep + stdin '-'
cat > "$T/custom.folded" <<'EOF'
# comment line
main;http_handler;json_parse 40
main;http_handler;db_query;tls_read 35
main;gc_sweep 25
EOF
OUT="$(run "$BB" prof report -F text "$T/custom.folded")"; RC=$?
ck "report custom folded exit 0" '0' "$RC"
ck "report custom 40.0%"         '1' "$(printf '%s\n' "$OUT" | grep -c '40.0%')"
OUT="$(run "$BB" prof report -g db_query -F json "$T/custom.folded")"; RC=$?
ck "report -g filter exit 0"     '0' "$RC"
ck "report -g keeps db_query"    '1' "$(printf '%s' "$OUT" | grep -c 'db_query')"
ck "report -g drops gc_sweep"    '0' "$(printf '%s' "$OUT" | grep -c 'gc_sweep')"
OUT="$(timeout 10 "$BB" prof report -F collapsed - < "$T/custom.folded")"; RC=$?
ck "report stdin '-' exit 0"     '0' "$RC"
ck "report stdin 3 stacks"       '3' "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"

echo "== 7. Differential Profiling (prof diff: text, json, red-blue SVG) =="
cat > "$T/before.prof" <<'EOF'
main;parse_req 50
main;hash_body 40
main;write_resp 10
EOF
cat > "$T/after.prof" <<'EOF'
main;parse_req 20
main;hash_body 70
main;write_resp 10
EOF
OUT="$(run "$BB" prof diff "$T/before.prof" "$T/after.prof")"; RC=$?
ck "diff text exit 0"            '0' "$RC"
ck "diff text header"            '1' "$(printf '%s\n' "$OUT" | grep -c 'DELTA')"
ck "diff detects +30% regression" '1' "$(printf '%s\n' "$OUT" | grep -c '+30.00%.*hash_body')"
ck "diff detects -30% speedup"   '1' "$(printf '%s\n' "$OUT" | grep -c '\-30.00%.*parse_req')"

OUT="$(run "$BB" prof diff -F json "$T/before.prof" "$T/after.prof")"; RC=$?
ck "diff json exit 0"            '0' "$RC"
ck "diff json schema"            '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
ck "diff json delta_pct"         '1' "$(printf '%s' "$OUT" | grep -c '"delta_pct":30.00')"

OUT="$(run "$BB" prof diff -F svg -o "$T/diff.svg" "$T/before.prof" "$T/after.prof")"; RC=$?
ck "diff svg exit 0"             '0' "$RC"
ck "diff svg header"             '1' "$(head -1 "$T/diff.svg" | grep -c '<svg')"
ck "diff svg title"              '1' "$(grep -c 'prof diff:' "$T/diff.svg")"
ck_ge "diff svg has red regression" 1 "$(grep -cE 'fill="#e6[0-9a-f]{4}"' "$T/diff.svg")"
ck_ge "diff svg has blue speedup"   1 "$(grep -cE 'fill="#[0-9a-f]{4}e6"' "$T/diff.svg")"

echo "== 8. Memory & Leak Profiler (prof mem: time-series, trend, VMAs, SVG) =="
OUT="$(run "$BB" prof mem -s 1 -i 150 -n 8 -p $$)"; RC=$?
ck "mem text exit 0"             '0' "$RC"
ck "mem text summary"            '1' "$(printf '%s\n' "$OUT" | grep -c '^mem pid ')"
ck "mem text slope"              '1' "$(printf '%s\n' "$OUT" | grep -c 'KB/s')"
ck "mem text VMA header"         '1' "$(printf '%s\n' "$OUT" | grep -c 'MAPPING')"

OUT="$(run "$BB" prof mem -s 1 -i 150 -n 5 -F json -p $$)"; RC=$?
ck "mem json exit 0"             '0' "$RC"
ck "mem json schema"             '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
ck "mem json trend"              '1' "$(printf '%s' "$OUT" | grep -cE '"trend":"(STABLE|GROWING|SHRINKING)"')"
ck "mem json series"             '1' "$(printf '%s' "$OUT" | grep -c '"series":\[')"
ck "mem json vmas"               '1' "$(printf '%s' "$OUT" | grep -c '"vmas":\[')"

OUT="$(run "$BB" prof mem -s 1 -i 150 -F svg -o "$T/mem.svg" -p $$)"; RC=$?
ck "mem svg exit 0"              '0' "$RC"
ck "mem svg header"              '1' "$(head -1 "$T/mem.svg" | grep -c '<svg')"
ck "mem svg polyline"            '1' "$(grep -c '<polyline ' "$T/mem.svg")"

OUT="$(run "$BB" prof mem -s 1 -i 150 -- "$BB" sleep 2)"; RC=$?
ck "mem guest exit 0"            '0' "$RC"

echo "== 9. Statistical Benchmark (prof bench) =="
OUT="$(run "$BB" prof bench -r 4 -- "$BB" true)"; RC=$?
ck "bench text exit 0"           '0' "$RC"
ck "bench text 4 runs"           '1' "$(printf '%s\n' "$OUT" | grep -c '4 runs, 0 failed')"
ck "bench text wall stats"       '1' "$(printf '%s\n' "$OUT" | grep -c 'p50 .*p95 .*stddev\|p50 .*p95 .*mean ')"
ck "bench text cpu line"         '1' "$(printf '%s\n' "$OUT" | grep -c '  cpu ')"
ck "bench text memory line"      '1' "$(printf '%s\n' "$OUT" | grep -c 'peak rss')"
ck "bench text csw line"         '1' "$(printf '%s\n' "$OUT" | grep -c '  csw ')"

OUT="$(run "$BB" prof bench -r 3 -F json -- "$BB" true)"; RC=$?
ck "bench json exit 0"           '0' "$RC"
ck "bench json schema"           '1' "$(printf '%s' "$OUT" | grep -c '"schema":1')"
ck "bench json p50 & p95"        '1' "$(printf '%s' "$OUT" | grep -c '"p50":.*"p95":')"
ck "bench json stddev"           '1' "$(printf '%s' "$OUT" | grep -c '"stddev":')"
ck "bench json max_rss_bytes"    '1' "$(printf '%s' "$OUT" | grep -c '"max_rss_bytes":')"

OUT="$(run "$BB" prof bench -r 2 -- "$BB" false)"; RC=$?
ck "bench all-fail exits 1"      '1' "$RC"
ck "bench reports 2 failed"      '1' "$(printf '%s\n' "$OUT" | grep -c '2 failed')"

echo "== 10. Error handling & edge cases =="
OUT="$(run "$BB" prof report /nonexistent/file.prof)"; RC=$?
ck "report missing file exit 1"  '1' "$RC"
: > "$T/empty.prof"
OUT="$(run "$BB" prof report "$T/empty.prof")"; RC=$?
ck "report empty file exit 1"    '1' "$RC"
OUT="$(run "$BB" prof diff "$T/before.prof")"; RC=$?
ck "diff missing 2nd arg exit 2" '2' "$RC"
OUT="$(run "$BB" prof bench)"; RC=$?
ck "bench missing cmd exit 2"    '2' "$RC"
OUT="$(run "$BB" prof mem -p 999999)"; RC=$?
ck "mem missing pid exit 1"      '1' "$RC"

echo
echo "prof-enhanced ($OS): $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
