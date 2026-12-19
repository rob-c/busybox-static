#!/bin/sh
# Comprehensive cross-platform tests for industry-leading prof v3 features:
#   - `prof hw` / `pmu` / `ipc` (PMU cycles, instructions, IPC, energy, runqueue, JSON/text)
#   - `prof capture` / `bundle` (full-stack text, JSON, interactive tabbed HTML dashboard)
#   - `prof watch` / `guard` (threshold triggers, NDJSON, forensic snapshot dump, exit codes)
#   - `prof merge` (multi-file .prof aggregation + filters)
#   - `-F pprof` (native Google pprof Protobuf wire format decoder validation!)
#   - `-F html` (interactive flame graph & diff HTML with zoom/icicle/invert/search/top-funcs)
#   - `-X PAT` (--exclude) & `-m PCT` (--min-pct) stack filtering
#   - `-T` (--tree) multi-process tree aggregation in stat & flame
#   - `prof diff -M PCT` CI regression gate + `-F md` + `-F csv` + `-F html`
#   - `prof bench` N-way (`A ::: B ::: C`), percentiles/MAD/CV/outliers, histogram, `-F md` & `-F csv`

BB="${1:-./build/darwin-arm64/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PASS=0
FAIL=0
TMP="$(mktemp -d /tmp/prof-v3-XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

check() {
	name="$1"; shift
	if eval "$@"; then
		PASS=$((PASS + 1))
		printf "  PASS  %s\n" "$name"
	else
		FAIL=$((FAIL + 1))
		printf "  FAIL  %s\n" "$name"
	fi
}

echo "=== prof v3 industry-leading suite ($BB) ==="

# 1. Help/usage advertises all new commands, flags & formats
HELP="$("$BB" prof --help 2>&1)"
check "prof --help lists hw command"           'echo "$HELP" | grep -q "hw"'
check "prof --help lists capture command"      'echo "$HELP" | grep -q "capture"'
check "prof --help lists watch command"        'echo "$HELP" | grep -q "watch"'
check "prof --help lists merge command"        'echo "$HELP" | grep -q "merge"'
check "prof --help lists html & pprof fmts"    'echo "$HELP" | grep -q "html|pprof"'
check "prof --help lists -T -X -m flags"       'echo "$HELP" | grep -q "\-T" && echo "$HELP" | grep -q "\-X PAT" && echo "$HELP" | grep -q "\-m PCT"'

# 2. `prof hw` / `pmu` / `ipc` (CPU burn to exercise PMU cycles/IPC/energy/runqueue)
HW_TXT="$("$BB" prof -i 50 -s 1 hw -- python3 -c "
x = 0
for i in range(6000000):
    x = (x * 3 + i) & 0xffffffff
")"
check "prof hw text shows header & diagnosis"  'echo "$HW_TXT" | grep -q "^hw pid " && echo "$HW_TXT" | grep -q "diagnosis=" && echo "$HW_TXT" | grep -q "  footprint  "'

HW_JSON="$("$BB" prof -i 50 -s 1 -F json ipc -- python3 -c "
x = 0
for i in range(6000000):
    x = (x * 3 + i) & 0xffffffff
")"
check "prof ipc alias -F json valid schema"    'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"schema\"]==1 and d[\"diagnosis\"] and \"cycles\" in d and \"ipc\" in d and \"energy_mj\" in d" "$HW_JSON"'

# On Darwin, RUSAGE_INFO_V4 unprivileged PMU should populate cycles > 0 & instructions > 0!
if [ "$(uname -s)" = "Darwin" ]; then
	check "darwin prof hw reports real cycles & IPC > 0" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"has_pmu\"] is True and d[\"cycles\"]>0 and d[\"instructions\"]>0 and d[\"ipc\"]>0" "$HW_JSON"'
fi

# 3. `prof stat -T` process tree aggregation + HW JSON
STAT_T="$("$BB" prof -T -F json stat -- sh -c 'sleep 2 & sleep 2 & sleep 2')"
# Use a slightly delayed child-spawning test via sh -c
sh -c 'sleep 3 & sleep 3 & wait' &
TPID=$!
sleep 0.25
STAT_TREE_JSON="$("$BB" prof -T -F json -p "$TPID" stat)"
STAT_TREE_TXT="$("$BB" prof -T -p "$TPID" stat)"
kill "$TPID" 2>/dev/null || true
wait "$TPID" 2>/dev/null || true
check "prof stat -T aggregates child procs in JSON" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"tree_procs\"]>=2 and \"hw\" in d" "$STAT_TREE_JSON"'
check "prof stat -T prints (tree: N procs)"         'echo "$STAT_TREE_TXT" | grep -q "(tree: [2-9]"'

# 4. `prof watch` / `guard`: clean exit 0 vs triggered exit 1 + forensic snapshot JSON
W_CLEAN="$("$BB" prof -i 50 -s 1 -R 999999 watch -- sleep 2)"
RC_CLEAN=$?
check "prof watch exits 0 when below threshold" '[ "$RC_CLEAN" -eq 0 ] && echo "$W_CLEAN" | grep -q "0 alerts (OK)"'

SNAP_DIR="$TMP/snaps"
W_TRIG="$("$BB" prof -i 50 -s 1 -R 0.01 -O "$SNAP_DIR" -F json guard -- sleep 2)"
RC_TRIG=$?
check "prof guard exits 1 on RSS breach + NDJSON alert" '[ "$RC_TRIG" -eq 1 ] && echo "$W_TRIG" | grep -q "\"event\":\"alert\"" && echo "$W_TRIG" | grep -q "\"status\":\"triggered\""'
check "prof guard -O dumps valid forensic snapshot JSON" '
	f="$(ls "$SNAP_DIR"/prof-snapshot-*.json 2>/dev/null | head -n 1)"
	[ -n "$f" ] && python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d[\"schema\"]==1 and d[\"reason\"] and \"thread_list\" in d and \"open_fd_list\" in d" "$f"
'

# 5. Synthetic folded profiles for report/merge/diff/pprof/html/filter tests
cat > "$TMP/a.prof" <<'EOF'
# prof-v1 platform=test mode=folded kind=cpu samples=100
main;worker;hash_loop 60
main;worker;compress 30
main;gc;sweep 8
main;tiny_cold_fn 2
EOF
cat > "$TMP/b.prof" <<'EOF'
# prof-v1 platform=test mode=folded kind=cpu samples=100
main;worker;hash_loop 30
main;worker;compress 65
main;gc;sweep 5
EOF

# 6. `prof report` filters: -X exclude & -m min-pct
REP_X="$("$BB" prof -X gc -m 5 -F collapsed report "$TMP/a.prof")"
check "prof report -X excludes matching stacks" '! echo "$REP_X" | grep -q "gc;sweep"'
check "prof report -m prunes cold stacks <5%"   '! echo "$REP_X" | grep -q "tiny_cold_fn" && echo "$REP_X" | grep -q "hash_loop 60"'

# 7. `prof merge`: merges a.prof + b.prof
MRG_OUT="$("$BB" prof merge "$TMP/a.prof" "$TMP/b.prof")"
check "prof merge sums stack counts accurately" 'echo "$MRG_OUT" | grep -q "main;worker;hash_loop 90" && echo "$MRG_OUT" | grep -q "main;worker;compress 95"'
MRG_TREE="$("$BB" prof -F tree merge "$TMP/a.prof" "$TMP/b.prof")"
check "prof merge -F tree renders merged call tree" 'echo "$MRG_TREE" | grep -q "compress"'

# 8. `-F pprof`: validate real Protobuf wire decoding of perftools.profiles.Profile!
"$BB" prof -F pprof -o "$TMP/out.pb" report "$TMP/a.prof"
check "prof report -F pprof emits valid Protobuf Profile" 'python3 -c "
data = open(\"$TMP/out.pb\", \"rb\").read()
assert len(data) > 40
def rv(buf, i):
    v = 0; s = 0
    while True:
        b = buf[i]; i += 1
        v |= (b & 0x7f) << s
        if not (b & 0x80): return v, i
        s += 7
i = 0; strs = []; samples = 0; funcs = 0; locs = 0
while i < len(data):
    tag, i = rv(data, i)
    fn, wt = tag >> 3, tag & 7
    if wt == 0:
        _, i = rv(data, i)
    elif wt == 2:
        ln, i = rv(data, i)
        payload = data[i:i+ln]; i += ln
        if fn == 6: strs.append(payload.decode(\"utf-8\"))
        elif fn == 2: samples += 1
        elif fn == 4: locs += 1
        elif fn == 5: funcs += 1
    else:
        raise AssertionError(f\"unexpected wire type {wt}\")
assert strs[0] == \"\" and \"samples\" in strs and \"hash_loop\" in strs and \"compress\" in strs
assert samples == 4 and funcs >= 5 and locs == funcs
" '

# 9. `-F html`: self-contained interactive HTML flame graph & diff HTML
HTML_FG="$("$BB" prof -F html report "$TMP/a.prof")"
check "prof report -F html emits interactive HTML5 flame graph" 'echo "$HTML_FG" | grep -q "<!doctype html>" && echo "$HTML_FG" | grep -q "PROF_STACKS=" && echo "$HTML_FG" | grep -q "b-icicle" && echo "$HTML_FG" | grep -q "hash_loop"'

# 10. `prof diff` upgrades: -M regression gate, -F html, -F md, -F csv
DIFF_HTML="$("$BB" prof -F html diff "$TMP/a.prof" "$TMP/b.prof")"
check "prof diff -F html emits differential HTML" 'echo "$DIFF_HTML" | grep -q "const PROF_PAL=2" && echo "$DIFF_HTML" | grep -q "compress"'

DIFF_MD="$("$BB" prof -F md diff "$TMP/a.prof" "$TMP/b.prof")"
check "prof diff -F md emits Markdown table" 'echo "$DIFF_MD" | grep -q "| Before | After | Delta | Stack |" && echo "$DIFF_MD" | grep -q "+35.00%"'

"$BB" prof -M 10 diff "$TMP/a.prof" "$TMP/b.prof" >/dev/null
RC_DF=$?
check "prof diff -M 10 fails gate on +35% regression" '[ "$RC_DF" -eq 1 ]'

"$BB" prof -M 50 diff "$TMP/a.prof" "$TMP/b.prof" >/dev/null
RC_DP=$?
check "prof diff -M 50 passes gate when max delta is +35%" '[ "$RC_DP" -eq 0 ]'

# 11. `prof capture` / `bundle`: text, JSON, and tabbed interactive HTML dashboard
CAP_JSON="$("$BB" prof -i 50 -s 1 -F json capture -- python3 -c "
import time
end = time.monotonic() + 1.5
x = 0
while time.monotonic() < end:
    x = (x * 7 + 1) & 0xffff
")"
check "prof capture -F json emits full-stack bundle" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"kind\"]==\"capture\" and \"host\" in d and \"process\" in d and \"hw\" in d and \"threads\" in d and \"fds\" in d" "$CAP_JSON"'

CAP_HTML="$("$BB" prof -i 50 -s 1 -F html bundle -- sleep 2)"
check "prof bundle -F html emits tabbed interactive dashboard" 'echo "$CAP_HTML" | grep -q "<!doctype html>" && echo "$CAP_HTML" | grep -q "pane-thr" && echo "$CAP_HTML" | grep -q "pane-mem" && echo "$CAP_HTML" | grep -q "pane-io" && echo "$CAP_HTML" | grep -q "PROF_STACKS="'

# 12. `prof bench`: histogram, p90/p99/MAD/CV/outliers, N-way (3 cmds), MD & CSV
BENCH_1="$("$BB" prof -r 5 bench -- "$BB" true)"
check "prof bench text renders inline latency histogram & MAD/CV" 'echo "$BENCH_1" | grep -q "  hist      \[" && echo "$BENCH_1" | grep -q "p99 " && echo "$BENCH_1" | grep -q "mad " && echo "$BENCH_1" | grep -q "cv "'

BENCH_1J="$("$BB" prof -r 5 -F json bench -- "$BB" true)"
check "prof bench JSON has p90, p99, mad, cv_pct, outliers" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); w=d[\"wall_ms\"]; assert all(k in w for k in (\"p90\",\"p99\",\"mad\",\"cv_pct\",\"outliers\"))" "$BENCH_1J"'

BENCH_3T="$("$BB" prof -r 3 bench -- "$BB" sleep 0.08 ::: "$BB" true ::: "$BB" sleep 0.04)"
check "prof bench 3-way ranks fastest first in text" 'echo "$BENCH_3T" | grep -q "N-way leaderboard (3 commands" && echo "$BENCH_3T" | grep -q "#1 .*fastest"'

BENCH_3J="$("$BB" prof -r 3 -F json bench -- "$BB" sleep 0.08 ::: "$BB" true ::: "$BB" sleep 0.04)"
check "prof bench 3-way JSON ranks index 1 fastest" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"mode\"]==\"multi\" and d[\"count\"]==3 and d[\"fastest_index\"]==1 and len(d[\"results\"])==3" "$BENCH_3J"'

BENCH_MD="$("$BB" prof -r 3 -F md bench -- "$BB" true ::: "$BB" sleep 0.03)"
check "prof bench -F md emits Markdown table" 'echo "$BENCH_MD" | grep -q "| Command | Mean (ms) |" && echo "$BENCH_MD" | grep -q "1.00x"'

BENCH_CSV="$("$BB" prof -r 3 -F csv bench -- "$BB" true ::: "$BB" sleep 0.03)"
check "prof bench -F csv emits valid CSV" 'echo "$BENCH_CSV" | grep -q "^command,runs,mean_ms," && [ "$(echo "$BENCH_CSV" | wc -l)" -eq 3 ]'

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
