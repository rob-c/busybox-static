#!/bin/sh
# tests/prof-v2.sh - Cross-platform test suite for enhanced `prof`:
#   - `prof io` (throughput, FD leak trend, open file/socket/pipe breakdown, JSON & SVG)
#   - `prof sched` / `prof lock` (thread parallelism, CSW/preempt, wait channels, diagnosis, JSON)
#   - `prof doctor` / `prof diagnose` (USE-method host + target triage, JSON findings)
#   - `prof bench` warmup (-W), A/B Welch t-test comparison (`:::`), CI regression gate (-M)
#   - `prof flame`/`report` inverted stacks (-I), ASCII call tree (-F tree), Chrome/Perfetto (-F chrome)
set -u

BB="${1:-./build/darwin-arm64/busybox}"
if [ ! -x "$BB" ]; then
	echo "FATAL: busybox binary not found at $BB" >&2
	exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-prof-v2.XXXXXX")"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT INT TERM

pass() { PASS=$((PASS + 1)); printf "  PASS  %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  FAIL  %s\n" "$1"; }
check() {
	if eval "$2"; then pass "$1"; else fail "$1"; fi
}

echo "=== prof v2 indispensable suite ($BB) ==="

# 1. Help coverage
HELP="$("$BB" prof --help 2>&1 || true)"
check "prof --help lists io command"         'echo "$HELP" | grep -q "	io	"'
check "prof --help lists sched command"      'echo "$HELP" | grep -q "	sched	"'
check "prof --help lists doctor command"     'echo "$HELP" | grep -q "	doctor	"'
check "prof --help lists -I invert flag"     'echo "$HELP" | grep -q -- "-I	"'
check "prof --help lists -W warmup flag"     'echo "$HELP" | grep -q -- "-W N"'
check "prof --help lists -M regress flag"    'echo "$HELP" | grep -q -- "-M PCT"'
check "prof --help lists tree & chrome fmts" 'echo "$HELP" | grep -q "tree" && echo "$HELP" | grep -q "chrome"'

# 2. `prof io`: open FDs (real file + pipe), throughput, JSON & SVG
: > "$TMP/io_probe_file.dat"
IO_TXT="$("$BB" prof -i 50 -s 1 io -- python3 -c "
import os, time
f = open('$TMP/io_probe_file.dat', 'r+b')
for _ in range(10):
    f.write(b'X' * 65536)
    f.flush()
    time.sleep(0.05)
time.sleep(1.5)
")"
check "prof io text header & read/write/fds"     'echo "$IO_TXT" | grep -q "^io pid " && echo "$IO_TXT" | grep -q "  fds       "'
check "prof io lists open target file path"      'echo "$IO_TXT" | grep -q "io_probe_file.dat"'

: > "$TMP/io_json_probe.dat"
IO_JSON="$("$BB" prof -i 50 -s 1 -F json io -- python3 -c "
import time
f = open('$TMP/io_json_probe.dat', 'r+')
f.write('hello')
f.flush()
time.sleep(2)
")"
check "prof io -F json valid schema & open_fds"  'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"schema\"]==1 and \"fds\" in d and \"open_fds\" in d and any(\"io_json_probe.dat\" in x[\"target\"] for x in d[\"open_fds\"])" "$IO_JSON"'

IO_SVG="$("$BB" prof -i 50 -s 1 -F svg io -- sleep 2)"
check "prof io -F svg emits valid SVG"           'echo "$IO_SVG" | grep -q "<svg " && echo "$IO_SVG" | grep -q "prof io:" && echo "$IO_SVG" | grep -q "</svg>"'

# 3. `prof sched` & alias `prof lock` (CPU worker + sleeping worker)
SCHED_TXT="$("$BB" prof -i 40 -s 1 sched -- python3 -c "
import threading, time
def spin():
    end = time.monotonic() + 2.0
    x = 0
    while time.monotonic() < end:
        x = (x * 3 + 1) & 0xffff
t1 = threading.Thread(target=spin, daemon=True)
t2 = threading.Thread(target=lambda: time.sleep(2.0), daemon=True)
t1.start(); t2.start()
time.sleep(2.0)
")"
check "prof sched text shows diagnosis & csw"    'echo "$SCHED_TXT" | grep -q "diagnosis=" && echo "$SCHED_TXT" | grep -q "  csw          "'
check "prof sched text lists threads table"      'echo "$SCHED_TXT" | grep -q "TID" && echo "$SCHED_TXT" | grep -q "SHARE"'

LOCK_JSON="$("$BB" prof -i 40 -s 1 -F json lock -- sleep 2)"
check "prof lock alias -F json valid schema"     'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"schema\"]==1 and d[\"diagnosis\"] and \"csw\" in d and \"threads\" in d" "$LOCK_JSON"'

# 4. `prof doctor` & alias `prof diagnose` (host-only + target process + JSON)
DOC_HOST="$("$BB" prof -i 50 -s 1 doctor)"
check "prof doctor host-only reports host & status" 'echo "$DOC_HOST" | grep -q "prof doctor (" && echo "$DOC_HOST" | grep -q "  host     "'

DOC_JSON="$("$BB" prof -i 50 -s 1 -F json diagnose -- sleep 2)"
check "prof diagnose -F json has host, process & findings" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"schema\"]==1 and d[\"host\"][\"ncpu\"]>=1 and d[\"host\"][\"mem_total\"]>0 and len(d[\"findings\"])>=4" "$DOC_JSON"'

# 5. `prof bench`: warmup (-W), A/B Welch t-test (`:::`), CI regression gate (-M)
BENCH_W="$("$BB" prof -r 3 -W 1 -F json bench -- "$BB" true)"
check "prof bench -W 1 records warmup in JSON"   'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"runs\"]==3 and d[\"warmup\"]==1 and d[\"wall_ms\"][\"mean\"]>=0" "$BENCH_W"'

BENCH_AB_TXT="$("$BB" prof -r 4 -W 1 bench -- "$BB" true ::: "$BB" sleep 0.05)"
check "prof bench A/B text shows speedup & welch t" 'echo "$BENCH_AB_TXT" | grep -q "bench A/B compare" && echo "$BENCH_AB_TXT" | grep -q "welch t=" && echo "$BENCH_AB_TXT" | grep -q "slower"'

BENCH_AB_JSON="$("$BB" prof -r 4 -W 1 -F json bench -- "$BB" true ::: "$BB" sleep 0.05)"
check "prof bench A/B JSON shows delta_pct>0 & significant" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"mode\"]==\"compare\" and d[\"comparison\"][\"delta_pct\"]>50 and d[\"comparison\"][\"significant\"] is True and d[\"comparison\"][\"regressed\"] is False" "$BENCH_AB_JSON"'

# Regression gate MUST fail (exit 1) when B is >20% slower than A
"$BB" prof -r 3 -W 1 -M 20 bench -- "$BB" true ::: "$BB" sleep 0.05 >"$TMP/gate_fail.txt"
GATE_FAIL_RC=$?
check "prof bench -M 20 fails gate when B regresses" '[ "$GATE_FAIL_RC" -eq 1 ] && grep -q "GATE      FAILED" "$TMP/gate_fail.txt"'

# Regression gate MUST pass (exit 0) when B is faster than A
"$BB" prof -r 3 -M 20 bench -- "$BB" sleep 0.05 ::: "$BB" true >"$TMP/gate_ok.txt"
GATE_OK_RC=$?
check "prof bench -M 20 passes gate when B is faster" '[ "$GATE_OK_RC" -eq 0 ]'

# 6. Offline stack analysis: `-I` invert, `-F tree`, `-F chrome` / `perfetto`, SVG inverted
cat > "$TMP/sample.prof" <<'EOF'
# prof-v1 platform=test mode=ptrace-fp kind=cpu target=demo interval_ms=10 samples=100
main;worker;hash_loop 60
main;worker;alloc_buf 25
main;io_flush;write_all 15
EOF

TREE_OUT="$("$BB" prof -F tree report "$TMP/sample.prof")"
check "prof report -F tree renders hierarchical tree" 'echo "$TREE_OUT" | grep -q "100.0% (100) main" && echo "$TREE_OUT" | grep -q "60.0% (60) hash_loop"'

INV_TXT="$("$BB" prof -I report "$TMP/sample.prof")"
check "prof report -I reverses stacks leaf->root"     'echo "$INV_TXT" | grep -q "hash_loop;worker;main"'

INV_TREE="$("$BB" prof -I -F tree report "$TMP/sample.prof")"
check "prof report -I -F tree puts leaf at root"      'echo "$INV_TREE" | grep -q "60.0% (60) hash_loop" && echo "$INV_TREE" | grep -q "60.0% (60) worker"'

INV_SVG="$("$BB" prof -I -F svg report "$TMP/sample.prof")"
check "prof report -I -F svg renders inverted SVG"    'echo "$INV_SVG" | grep -q "(inverted)" && echo "$INV_SVG" | grep -q "hash_loop"'

CHROME_OUT="$("$BB" prof -F chrome report "$TMP/sample.prof")"
check "prof report -F chrome emits valid Chrome/Perfetto JSON" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); evs=d[\"traceEvents\"]; assert any(e.get(\"name\")==\"hash_loop\" and e.get(\"ph\")==\"X\" for e in evs)" "$CHROME_OUT"'

PERF_OUT="$("$BB" prof -F perfetto report "$TMP/sample.prof")"
check "prof report -F perfetto alias works"           '[ "$PERF_OUT" = "$CHROME_OUT" ]'

# Live `prof flame -I -F tree` on a CPU-burning child
LIVE_TREE="$("$BB" prof -i 20 -s 1 -I -F tree flame -- python3 -c "
import time
end = time.monotonic() + 1.5
s = 0
while time.monotonic() < end:
    s += 1
")"
check "live prof flame -I -F tree collects & renders" 'echo "$LIVE_TREE" | grep -q "inverted" && echo "$LIVE_TREE" | grep -q "% ("'

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
