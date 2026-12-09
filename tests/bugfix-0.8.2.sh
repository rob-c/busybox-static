#!/bin/bash
# Regression suite for post-0.8.1 BusyBox findings (patch 0047):
#   1. run -r/--prune protocol hygiene (-J, -q, text pruned=0 suppressed, pruned>0 shown)
#   2. job incremental --wait-for with --from-byte, --from-stderr-byte, exit_code=null while running,
#      wait_reason, repeatable --wait-for OR, --wait-regex, -s/--shell, live cpu_ms, concurrent start
#   3. ast def line-1 indent, decorators, Class.method, C++ ::sym suffix, stderr miss suggestions
#   4. peek -l A:+N relative spans, repeated -l, --before/--after & -c B:A, long flags in --help
#   5. replace -R schema validation (rc=2), "files" multi-file preflight, --all/-x -1,
#      dedup candidates, regex \1/$1 backrefs, multiline first_diff_line, --old-file/--new-file
#   6. run -t -b stray space fix, --stamp compact/ms, --compact-header
#   7. procinfo --fds Unix socket endpoint resolution & run idle_wait/children on IDLE/TIMEOUT
#   8. log --follow -s both and default --wait-for catching stderr
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

PASS=0
FAIL=0
ck() {
	local name="$1" want="$2" got="$3"
	if [[ "$got" == "$want" ]]; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: want [$want], got [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}
ck_re() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: expected regex [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}
ck_not_re() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		echo "FAIL [$name]: unexpected regex [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	else
		PASS=$((PASS + 1))
	fi
}

echo "== 1. run -r/--prune protocol hygiene =="
PD="$TMP/prune-d"
mkdir -p "$PD"

# -J -r 200: every line must be valid JSON, no plain-text pruned=0
JOUT="$("$BB" run -D "$PD" -J -r 200 -- "$BB" echo hello)"
ck_not_re "run -J -r 200 no plain pruned=" '^pruned=' "$JOUT"
JBAD=0
while IFS= read -r line; do
	[[ -z "$line" ]] && continue
	if ! printf '%s\n' "$line" | "$BB" json -c >/dev/null 2>&1; then
		JBAD=$((JBAD + 1))
	fi
done <<< "$JOUT"
ck "run -J -r 200 all lines valid JSON" "0" "$JBAD"

# -q -r 200: exact bytes "hello\n", no pruned= line
QOUT="$("$BB" run -D "$PD" -q -r 200 -- "$BB" echo hello)"
ck "run -q -r 200 exact stdout" "hello" "$QOUT"

# -t -r 200 when nothing pruned: no pruned=0 line
TOUT="$("$BB" run -D "$PD" -t -r 200 -- "$BB" echo hello)"
ck_not_re "run -t -r 200 omits pruned=0" '^pruned=' "$TOUT"

# -t -r 2 when runs ARE pruned: timeline stays clean (no stray pruned= line); plain text reports pruned=1 keep=2
PD2="$TMP/prune-d2"
mkdir -p "$PD2"
"$BB" run -D "$PD2" -q -- "$BB" true >/dev/null
"$BB" run -D "$PD2" -q -- "$BB" true >/dev/null
TOUT2="$("$BB" run -D "$PD2" -t -r 2 -- "$BB" echo hi)"
ck_not_re "run -t -r 2 omits stray pruned= in timeline mode" '^pruned=' "$TOUT2"
POUT2="$("$BB" run -D "$PD2" -r 2 -- "$BB" echo hi)"
ck_re "run plain -r 2 prints pruned=1 keep=2 when pruned" '^pruned=1 keep=2$' "$POUT2"

# -J -r 2 when runs ARE pruned: still 100% valid JSON (prune event JSON, no plain text)
JOUT2="$("$BB" run -D "$PD2" -J -r 2 -- "$BB" echo hi)"
ck_not_re "run -J -r 2 no plain pruned=" '^pruned=' "$JOUT2"
ck_re "run -J -r 2 emits JSON prune event" '"event":"prune","pruned":1,"keep":2' "$JOUT2"

echo "== 2. job incremental --wait-for, --from-stderr-byte, exit_code, wait_reason, regex, -s, cpu_ms =="
JD="$TMP/jobs"
mkdir -p "$JD"

# Bug A: --from-byte skips earlier --wait-for match
JS1="$("$BB" job -D "$JD" start -F json --wait-s 0.2 -- "$BB" sh -c 'echo MATCH_EARLY; sleep 0.6; echo DONE_LATE')"
J1="$(printf '%s\n' "$JS1" | "$BB" json -g .job)"
ck "job running exit_code is null" "null" "$(printf '%s\n' "$JS1" | "$BB" json -g .exit_code)"
set +e
ST1="$("$BB" job -D "$JD" status "$J1" -F json --wait-for MATCH_EARLY --wait-s 1.5 --from-byte 12)"
ST1_RC=$?
set -e
ck "job --from-byte skips stale MATCH_EARLY (matched=false)" "false" "$(printf '%s\n' "$ST1" | "$BB" json -g .matched)"
ck "job --from-byte wait_reason=exited after finish" "exited" "$(printf '%s\n' "$ST1" | "$BB" json -g .wait_reason)"
ck "job exited without match returns rc=1 (not 3)" "1" "$ST1_RC"

# Bug B: --from-stderr-byte offsets stderr
JS2="$("$BB" job -D "$JD" start -F json --wait-for O2 --wait-s 3 -- "$BB" sh -c 'echo O1; echo E1 >&2; sleep 0.1; echo O2; echo E2 >&2')"
J2="$(printf '%s\n' "$JS2" | "$BB" json -g .job)"
ST2="$("$BB" job -D "$JD" status "$J2" -F json --from-byte 6 --from-stderr-byte 6)"
ck "job --from-byte 6 stdout empty" "" "$(printf '%s\n' "$ST2" | "$BB" json -g .stdout)"
ck "job --from-stderr-byte 6 stderr empty" "" "$(printf '%s\n' "$ST2" | "$BB" json -g .stderr)"
ST2B="$("$BB" job -D "$JD" status "$J2" -F json --from-byte 3 --from-stderr-byte 3)"
ck "job --from-stderr-byte 3 gets only E2" "E2" "$(printf '%s\n' "$ST2B" | "$BB" json -g .stderr | "$BB" tr -d '\n')"

# Bug C: early crash returns rc=1 + wait_reason=exited + real exit_code=7; live timeout returns rc=3 + wait_reason=timeout
set +e
JS3="$("$BB" job -D "$JD" start -F json --wait-for NEVER --wait-s 4 -- "$BB" sh -c 'echo bye; exit 7')"
JS3_RC=$?
set -e
ck "job early crash rc=1" "1" "$JS3_RC"
ck "job early crash exit_code=7" "7" "$(printf '%s\n' "$JS3" | "$BB" json -g .exit_code)"
ck "job early crash wait_reason=exited" "exited" "$(printf '%s\n' "$JS3" | "$BB" json -g .wait_reason)"

set +e
JS4="$("$BB" job -D "$JD" start -F json --wait-for NEVER --wait-s 0.3 -- "$BB" sleep 5)"
JS4_RC=$?
set -e
J4="$(printf '%s\n' "$JS4" | "$BB" json -g .job)"
ck "job live wait timeout rc=3" "3" "$JS4_RC"
ck "job live wait timeout wait_reason=timeout" "timeout" "$(printf '%s\n' "$JS4" | "$BB" json -g .wait_reason)"
ck "job live wait timeout exit_code=null" "null" "$(printf '%s\n' "$JS4" | "$BB" json -g .exit_code)"
"$BB" job -D "$JD" stop "$J4" -F json >/dev/null

# Repeatable --wait-for (OR semantics) and --wait-regex
JS5="$("$BB" job -D "$JD" start -F json --wait-for ALPHA --wait-for BETA --wait-s 3 -- "$BB" sh -c 'echo got BETA here')"
ck "job multi --wait-for OR matched" "true" "$(printf '%s\n' "$JS5" | "$BB" json -g .matched)"
ck "job multi --wait-for wait_reason=matched" "matched" "$(printf '%s\n' "$JS5" | "$BB" json -g .wait_reason)"

JS6="$("$BB" job -D "$JD" start -F json --wait-regex 'executeCommand\(|never authorized' --wait-s 3 -- "$BB" sh -c 'echo user never authorized to run')"
ck "job --wait-regex matched" "true" "$(printf '%s\n' "$JS6" | "$BB" json -g .matched)"

# -s / --shell on job start
JS7="$("$BB" job -D "$JD" start -F json -s --wait-for HELLO --wait-s 3 -- 'echo hello | tr a-z A-Z')"
ck "job start -s pipeline matched" "true" "$(printf '%s\n' "$JS7" | "$BB" json -g .matched)"
ck_re "job start -s stdout has HELLO" 'HELLO' "$(printf '%s\n' "$JS7" | "$BB" json -g .stdout)"

# Live cpu_ms advances on a CPU-bound job
JS8="$("$BB" job -D "$JD" start -F json --wait-s 0.3 -- "$BB" awk 'BEGIN{s=0; for(i=0;i<15000000;i++) s+=i; print s}')"
J8="$(printf '%s\n' "$JS8" | "$BB" json -g .job)"
"$BB" sleep 0.25
ST8="$("$BB" job -D "$JD" status "$J8" -F json)"
if [[ "$(printf '%s\n' "$ST8" | "$BB" json -g .running)" == "true" ]]; then
	ck_re "job status reports live cpu_ms" '"cpu_ms":[0-9]+' "$ST8"
fi
"$BB" job -D "$JD" stop "$J8" -F json >/dev/null

# Concurrent job start collision test (EEXIST retry)
JD_CONC="$TMP/jobs-conc"
mkdir -p "$JD_CONC"
"$BB" job -D "$JD_CONC" start -F json --wait-s 0.1 -- "$BB" echo c1 > c1.json &
P1=$!
"$BB" job -D "$JD_CONC" start -F json --wait-s 0.1 -- "$BB" echo c2 > c2.json &
P2=$!
wait "$P1" "$P2"
ID1="$(cat c1.json | "$BB" json -g .job)"
ID2="$(cat c2.json | "$BB" json -g .job)"
ck "concurrent job starts get distinct IDs" "1" "$([[ "$ID1" != "$ID2" ]] && echo 1 || echo 0)"

echo "== 3. ast def indent, decorators, Class.method, C++ ::sym, miss hints =="
cat > dec.py <<'EOF'
class A:
    @property
    def val(self):
        return 1

class B:
    def val(self):
        return 2
EOF
cat > sample.cxx <<'EOF'
void TBufferFile::WriteVersionForMemberWise(int x) {
    return;
}
EOF

# Qualified A.val matches only class A's method, preserves 4-space indent AND @property decorator
ADEF_A="$("$BB" ast def dec.py A.val -F json)"
ck "ast def A.val count=1" "1" "$(printf '%s\n' "$ADEF_A" | "$BB" json -g .count)"
ck "ast def A.val starts at decorator line 2" "2" "$(printf '%s\n' "$ADEF_A" | "$BB" json -g '.matches[0].line')"
ck "ast def A.val scope=A" "A" "$(printf '%s\n' "$ADEF_A" | "$BB" json -g '.matches[0].scope')"
ADEF_TXT="$(printf '%s\n' "$ADEF_A" | "$BB" json -g '.matches[0].text')"
ck_re "ast def A.val preserves leading 4 spaces on decorator" '^    @property' "$ADEF_TXT"
ck_re "ast def A.val preserves leading 4 spaces on def" '    def val\(self\):' "$ADEF_TXT"

# Round-trip ast def output verbatim into busybox replace --old
cp dec.py dec_rt.py
printf '%s' "$ADEF_TXT" > old_snip.txt
printf '    @property\n    def val(self):\n        return 42' > new_snip.txt
"$BB" replace --old-file old_snip.txt --new-file new_snip.txt dec_rt.py >/dev/null
ck "ast def round-trips verbatim into replace" "1" "$("$BB" grep -c 'return 42' dec_rt.py)"
ck "ast def round-trip left B.val untouched" "1" "$("$BB" grep -c 'return 2' dec_rt.py)"

# Unqualified C++ method matches TBufferFile::WriteVersionForMemberWise
ACPP="$("$BB" ast def sample.cxx WriteVersionForMemberWise -F json)"
ck "ast def C++ unqualified suffix match count=1" "1" "$(printf '%s\n' "$ACPP" | "$BB" json -g .count)"
ck "ast def C++ full signature preserved" "1" "$(printf '%s\n' "$ACPP" | "$BB" json -g '.matches[0].text' | "$BB" grep -c '^void TBufferFile::WriteVersionForMemberWise')"

# Missing symbol emits helpful stderr diagnostic with closest symbols
set +e
AMISS_ERR="$("$BB" ast def dec.py va 2>&1 >/dev/null)"
AMISS_RC=$?
set -e
ck "ast def missing rc=1" "1" "$AMISS_RC"
ck_re "ast def missing emits closest symbols on stderr" 'closest symbols:.*A\.val' "$AMISS_ERR"

echo "== 4. peek -l A:+N, repeated -l, --before/--after, --help =="
"$BB" seq 1 20 | "$BB" awk '{print "line "$1}' > lines.txt

PK_REL="$("$BB" peek -l 5:+3 lines.txt)"
ck_re "peek -l 5:+3 header shows 5-8" 'lines=5-8 ' "$PK_REL"
ck_re "peek -l 5:+3 prints line 8" '^8 \| line 8$' "$PK_REL"

PK_CLAMP="$("$BB" peek -l 18:+50 lines.txt)"
ck_re "peek -l 18:+50 clamps to 18-20" 'lines=18-20 ' "$PK_CLAMP"

PK_REP="$("$BB" peek -l 2:4 -l 8:10 lines.txt)"
ck_re "peek repeated -l prints both ranges" 'lines=2-4,8-10 ' "$PK_REP"
ck_re "peek repeated -l includes line 2" '^2 \| line 2$' "$PK_REP"
ck_re "peek repeated -l includes line 10" '^10 \| line 10$' "$PK_REP"

PK_BA="$("$BB" peek --before 0 --after 3 -a 'line 5' lines.txt)"
ck_re "peek --before 0 --after 3 prints 5-8" 'lines=5-8 ' "$PK_BA"

PK_CBA="$("$BB" peek -c 0:3 -a 'line 5' lines.txt)"
ck_re "peek -c 0:3 prints 5-8" 'lines=5-8 ' "$PK_CBA"

PK_HELP="$("$BB" peek --help 2>&1)"
ck_re "peek --help documents --lines" '--lines' "$PK_HELP"
ck_re "peek --help documents --around" '--around' "$PK_HELP"
ck_re "peek --help documents --before" '--before' "$PK_HELP"
ck_re "peek --help documents --after" '--after' "$PK_HELP"
ck_re "peek --help documents --from-byte" '--from-byte' "$PK_HELP"

echo "== 5. replace -R validation, files, --all, dedup candidates, regex backrefs, first_diff_line, --old-file =="
printf 'a b a\na\n' > t.txt
printf 'def foo():\n    a = 1\n    b = 2\n    c = 3\n' > rep.py

# Empty / invalid -R schema exits 2
set +e
R_EMPTY="$(printf '{}' | "$BB" replace -R - -F json)"
R_EMPTY_RC=$?
set -e
ck "replace -R {} exits 2" "2" "$R_EMPTY_RC"
ck_re "replace -R {} reports INVALID_ARGUMENT" '"code":"INVALID_ARGUMENT"' "$R_EMPTY"

# Multi-file "files" schema with preflight-all-then-commit
printf 'hello world\n' > mf1.txt
printf 'foo bar\n' > mf2.txt
set +e
MF_BAD="$(printf '{"files":[{"path":"mf1.txt","edits":[{"old":"hello","new":"HI"}]},{"path":"mf2.txt","edits":[{"old":"MISSING","new":"X"}]}]}' | "$BB" replace -R - -F json)"
MF_BAD_RC=$?
set -e
ck "replace -R files preflight fail rc=1" "1" "$MF_BAD_RC"
ck "replace -R files rollback left mf1 untouched" "hello world" "$(cat mf1.txt)"

MF_OK="$(printf '{"files":[{"path":"mf1.txt","edits":[{"old":"hello","new":"HI"}]},{"path":"mf2.txt","edits":[{"old":"foo","new":"FOO"}]}]}' | "$BB" replace -R - -F json)"
ck "replace -R files ok json valid" "0" "$(printf '%s\n' "$MF_OK" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "replace -R files updated mf1" "HI world" "$(cat mf1.txt)"
ck "replace -R files updated mf2" "FOO bar" "$(cat mf2.txt)"

# --all and -x -1 replace all occurrences and fail NOT_FOUND on 0 matches
cp t.txt t_all.txt
ALL_JSON="$("$BB" replace --all -F json --old a --new X t_all.txt)"
ck "replace --all changes=3" "3" "$(printf '%s\n' "$ALL_JSON" | "$BB" json -g .changes)"
ck "replace --all content" "$(printf 'X b X\nX')" "$(cat t_all.txt)"
set +e
ALL_NF="$("$BB" replace --all -F json --old ZZZ --new X t_all.txt)"
ALL_NF_RC=$?
set -e
ck "replace --all 0 matches rc=1" "1" "$ALL_NF_RC"
ck "replace --all 0 matches code=NOT_FOUND" "NOT_FOUND" "$(printf '%s\n' "$ALL_NF" | "$BB" json -g .code)"

# Deduplicated candidates: "a" appears twice on line 1 and once on line 2 -> [1, 2], NOT [1, 1, 2]
set +e
DUP_JSON="$("$BB" replace -F json --old a --new X t.txt)"
set -e
ck "replace candidates deduplicated len=2" "2" "$(printf '%s\n' "$DUP_JSON" | "$BB" json -g .candidates -n)"
ck "replace candidates[0]=1" "1" "$(printf '%s\n' "$DUP_JSON" | "$BB" json -g '.candidates[0]')"
ck "replace candidates[1]=2" "2" "$(printf '%s\n' "$DUP_JSON" | "$BB" json -g '.candidates[1]')"

# Regex capture-group expansion (\1 and $1)
RE_BS="$("$BB" replace -N -r rep.py --old 'a = ([0-9]+)' --new 'a = \1_new')"
ck_re "replace -r expands \\1 backref" '\+a = 1_new' "$RE_BS"
RE_DL="$("$BB" replace -N -r rep.py --old 'b = ([0-9]+)' --new 'b = $1_next')"
ck_re "replace -r expands \$1 backref" '\+b = 2_next' "$RE_DL"
cp rep.py rep_re.py
"$BB" replace -r rep_re.py --old 'a = ([0-9]+)' --new 'a = \1_new' >/dev/null
ck "replace -r wrote expanded \\1 to file" "1" "$("$BB" grep -c '^    a = 1_new$' rep_re.py)"

# Multiline NOT_FOUND pinpoints first diverging line 3
set +e
ML_DIFF="$("$BB" replace -F json rep.py --old "$(printf 'def foo():\n    a = 1\n    b = 999\n    c = 3')" --new x)"
set -e
ck "replace multiline NOT_FOUND first_diff_line=3" "3" "$(printf '%s\n' "$ML_DIFF" | "$BB" json -g .first_diff_line)"
ck "replace multiline NOT_FOUND expected_line" "    b = 999" "$(printf '%s\n' "$ML_DIFF" | "$BB" json -g .expected_line)"
ck "replace multiline NOT_FOUND actual_line" "    b = 2" "$(printf '%s\n' "$ML_DIFF" | "$BB" json -g .actual_line)"

echo "== 6. run -t -b space fix, --stamp compact, --compact-header =="
TB="$("$BB" run -t -b stdout -- "$BB" sh -c 'for i in 1 2 3 4 5; do echo same; done')"
ck_re "run -t -b has no stray space before )" '\(5x \.\.[0-9]+\.[0-9]+\) same' "$TB"
ck_not_re "run -t -b no trailing space inside parens" '\.\.[0-9]+\.[0-9]+ \)' "$TB"

COMP="$("$BB" run --stamp compact --compact-header -- "$BB" sh -c 'echo L1; echo L2; echo L3')"
COMP_HDR="${COMP%%$'\n'*}"
ck_re "run --compact-header single line format" '^run=R[0-9]+ exit=0 [0-9]+ms lines=3$' "$COMP_HDR"
ck_not_re "run --compact-header omits --- timeline ---" '^--- timeline ---$' "$COMP"
ck_re "run --stamp compact collapses burst with [= out]" '^\[= out\] L' "$COMP"

echo "== 7. procinfo --fds socket endpoints & run idle_wait/children =="
if command -v python3 >/dev/null 2>&1; then
	SOCK_OK="$(python3 - "$TMP/probe.sock" <<'PY' 2>/dev/null || echo 0
import socket, sys
s = socket.socket(socket.AF_UNIX)
c = socket.socket(socket.AF_UNIX)
try:
    s.bind(sys.argv[1]); s.listen(1); c.connect(sys.argv[1])
    print("1")
except OSError:
    print("0")
finally:
    c.close(); s.close()
PY
)"
	if [[ "$SOCK_OK" == "1" ]]; then
		SOCK_OUT="$(python3 - "$BB" "$TMP/test.sock" <<'PY'
import socket, subprocess, sys, time
bb, sp = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX)
s.bind(sp); s.listen(1)
c = subprocess.Popen([sys.executable, "-c",
    f"import socket, time; x=socket.socket(socket.AF_UNIX); x.connect({sp!r}); time.sleep(3)"])
time.sleep(0.25)
out = subprocess.check_output([bb, "procinfo", "--fds", "-F", "json", str(c.pid)], text=True)
c.terminate(); c.wait(); s.close()
print(out, end="")
PY
)"
		ck "procinfo --fds json valid" "0" "$(printf '%s\n' "$SOCK_OUT" | "$BB" json -c >/dev/null 2>&1; echo $?)"
		ck_re "procinfo --fds resolves unix socket path" 'unix:.*test\.sock' "$SOCK_OUT"

		# run -W 1 on a process blocked on a Unix socket emits idle_wait=unix:... and children>=1
		IDLE_SOCK="$(python3 - "$BB" "$TMP/idle.sock" <<'PY'
import socket, subprocess, sys
bb, sp = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX)
s.bind(sp); s.listen(1)
p = subprocess.run([bb, "run", "-W", "1", "--", sys.executable, "-c",
    f"import socket, time; x=socket.socket(socket.AF_UNIX); x.connect({sp!r}); time.sleep(5)"],
    capture_output=True, text=True)
s.close()
print(p.stdout, end="")
PY
)"
		IDLE_SOCK_HDR="${IDLE_SOCK%%$'\n'*}"
		ck_re "run -W IDLE emits idle_wait=unix:" 'idle_wait=unix:.*idle\.sock' "$IDLE_SOCK_HDR"
		ck_re "run -W IDLE emits children>=1" 'children=[1-9][0-9]*' "$IDLE_SOCK_HDR"
	else
		echo "note: AF_UNIX connect restricted in this sandbox; skipping live socket check"
	fi
fi

echo "== 8. log --follow -s both and default --wait-for catching stderr =="
LD="$TMP/logfollow"
mkdir -p "$LD"
"$BB" run -D "$LD" -q -- "$BB" sh -c 'echo A; sleep 0.15; echo ERR_SENTINEL >&2; sleep 0.4; echo B' >/dev/null &
LRPID=$!
"$BB" sleep 0.05
RID="$(ls "$LD" | "$BB" head -1)"
LF1="$("$BB" log -D "$LD" "$RID" --follow --wait-for ERR_SENTINEL --timeout 3 -F json)"
LF2="$("$BB" log -D "$LD" "$RID" --follow -s both --wait-for ERR_SENTINEL --timeout 3 -F json)"
wait "$LRPID" || true
ck "log --follow default --wait-for catches stderr" "true" "$(printf '%s\n' "$LF1" | "$BB" json -g .matched)"
ck "log --follow -s both catches stderr" "true" "$(printf '%s\n' "$LF2" | "$BB" json -g .matched)"
ck "log --follow -s both stream=both" "both" "$(printf '%s\n' "$LF2" | "$BB" json -g .stream)"

echo "bugfix-0.8.2: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
