#!/bin/bash
# Tests for Tier 1 features: run/log live primitives, replace transactional & candidate_lines,
# patchapply stdin/-p/-R/multi-file JSON, diffstat --hunks, writefile.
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

echo "== Tier 1: run / log =="
# 1. run --format json exposes idle + idle_cpu_resets + child_exit_ms and parses as valid JSON
OUT="$("$BB" run --format json -- "$BB" sh -c 'echo hello; echo err >&2')"
ck "run json valid" "0" "$(printf '%s\n' "$OUT" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "run json idle field" "false" "$(printf '%s\n' "$OUT" | "$BB" json -g .idle)"
ck_re "run json child_exit_ms" '^[0-9]+$' "$(printf '%s\n' "$OUT" | "$BB" json -g .child_exit_ms)"

# 2. run write_meta > 1KB command does not truncate/crash and escapes newlines
LONGARG="$(printf 'a%.0s' {1..1500})"
RUNDIR="$TMP/custom-run"
"$BB" run --run-dir "$RUNDIR" -- "$BB" sh -c "echo ok" "$LONGARG" >/dev/null
ck "run --run-dir meta exists" "1" "$([[ -f "$RUNDIR/meta" ]] && echo 1 || echo 0)"
ck "run meta state=done" "1" "$("$BB" grep -c '^state=done$' "$RUNDIR/meta")"
ck "run meta long cmd preserved" "1" "$("$BB" grep -c "$LONGARG" "$RUNDIR/meta")"

# 3. run -x/--effects emits effects in text mode too
mkdir -p effdir
EFF_OUT="$(cd effdir && "$BB" run -x -- "$BB" sh -c 'echo hi > created.txt')"
ck_re "run text effects" 'created\.txt' "$EFF_OUT"

# 4. run --no-stdin wires fd 0 to /dev/null
NOSTDIN_OUT="$("$BB" run --no-stdin --format json -- "$BB" sh -c 'cat' <<< 'should-not-read')"
ck "run --no-stdin stdout empty" "" "$(printf '%s\n' "$NOSTDIN_OUT" | "$BB" json -g .stdout_view)"

# 5. run --ready-file creates ready marker once started
RFILE="$TMP/ready.marker"
"$BB" run --ready-file "$RFILE" -- "$BB" sh -c 'echo go' >/dev/null
ck "run --ready-file created" "1" "$([[ -f "$RFILE" ]] && echo 1 || echo 0)"

# 6. run --jsonl-chunks emits valid JSON lines
JLC="$("$BB" run --jsonl-chunks -- "$BB" sh -c 'printf "partial"; sleep 0.15; printf " done\n"')"
ck "run --jsonl-chunks line count >= 1" "1" "$([[ "$(printf '%s\n' "$JLC" | "$BB" wc -l)" -ge 1 ]] && echo 1 || echo 0)"
ck "run --jsonl-chunks first line valid json" "0" "$(printf '%s\n' "$JLC" | "$BB" head -1 | "$BB" json -c >/dev/null 2>&1; echo $?)"

# 7. log --follow --wait-for against live running job
LIVE_DIR="$TMP/live-run"
"$BB" run -t --run-dir "$LIVE_DIR" -- "$BB" sh -c 'echo boot; sleep 0.2; echo READY_NOW; sleep 0.1; echo bye' >/dev/null 2>&1 &
RPID=$!
sleep 0.05
F_OUT="$("$BB" log "$LIVE_DIR" --follow --wait-for READY_NOW --timeout 5)"
wait "$RPID" || true
ck_re "log --follow caught READY_NOW" 'READY_NOW' "$F_OUT"
ck "live timeline exists" "1" "$([[ -f "$LIVE_DIR/timeline" ]] && echo 1 || echo 0)"

# 8. run --prune-age prunes old R<num> runs
mkdir -p "$TMP/pruneruns/R1"
printf 'state=done\n' > "$TMP/pruneruns/R1/meta"
touch -t 202001010000 "$TMP/pruneruns/R1" "$TMP/pruneruns/R1/meta"
"$BB" run -D "$TMP/pruneruns" -r 1 --prune-age 60 -- "$BB" true >/dev/null
ck "run --prune-age removed R1" "0" "$([[ -d "$TMP/pruneruns/R1" ]] && echo 1 || echo 0)"

echo "== Tier 1: replace =="
printf 'alpha\nfoo\nbeta\nfoo\ngamma\n' > rep.txt
set +e
AMB_JSON="$("$BB" replace --format json --old foo --new bar rep.txt)"
AMB_RC=$?
set -e
ck "replace ambiguous rc=1" "1" "$AMB_RC"
ck "replace ambiguous valid json" "0" "$(printf '%s\n' "$AMB_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "replace candidate_lines len=2" "2" "$(printf '%s\n' "$AMB_JSON" | "$BB" json -g .candidate_lines -n)"
ck "replace candidate_lines[0].n=2" "2" "$(printf '%s\n' "$AMB_JSON" | "$BB" json -g '.candidate_lines[0].n')"
ck "replace candidate_lines[1].n=4" "4" "$(printf '%s\n' "$AMB_JSON" | "$BB" json -g '.candidate_lines[1].n')"

# Transactional single-file multi-edit: success case
printf 'one\ntwo\nthree\n' > tx.txt
TX_OK="$("$BB" replace --request - --format json <<'EOF'
{"path":"tx.txt","atomic":true,"edits":[{"old":"one","new":"ONE"},{"old":"three","new":"THREE"}]}
EOF
)"
ck "replace tx ok valid json" "0" "$(printf '%s\n' "$TX_OK" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "replace tx ok applied both" "$(printf 'ONE\ntwo\nTHREE')" "$(cat tx.txt)"

# Transactional rollback: second edit fails -> file untouched!
printf 'one\ntwo\nthree\n' > tx2.txt
set +e
TX_BAD="$("$BB" replace --request - --format json <<'EOF'
{"path":"tx2.txt","atomic":true,"edits":[{"old":"one","new":"ONE"},{"old":"MISSING","new":"X"}]}
EOF
)"
TX_RC=$?
set -e
ck "replace tx fail rc=1" "1" "$TX_RC"
ck "replace tx fail left file unchanged" "$(printf 'one\ntwo\nthree')" "$(cat tx2.txt)"

echo "== Tier 1: patchapply =="
printf 'a\nb\nc\n' > pa1.txt
printf 'x\ny\nz\n' > pa2.txt
cat > multi.patch <<'EOF'
--- a/pa1.txt
+++ b/pa1.txt
@@ -1,3 +1,3 @@
 a
-b
+B
 c
--- a/pa2.txt
+++ b/pa2.txt
@@ -1,3 +1,3 @@
 x
-y
+Y
 z
EOF
# Piped stdin + -p1 + multi-file JSON!
PA_JSON="$(cat multi.patch | "$BB" patchapply -p 1 -F json)"
ck "patchapply piped stdin multi-file json valid" "0" "$(printf '%s\n' "$PA_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "patchapply applied pa1" "$(printf 'a\nB\nc')" "$(cat pa1.txt)"
ck "patchapply applied pa2" "$(printf 'x\nY\nz')" "$(cat pa2.txt)"

# Reverse patchapply -R
cat multi.patch | "$BB" patchapply -p 1 -R >/dev/null
ck "patchapply -R restored pa1" "$(printf 'a\nb\nc')" "$(cat pa1.txt)"
ck "patchapply -R restored pa2" "$(printf 'x\ny\nz')" "$(cat pa2.txt)"

echo "== Tier 1: diffstat --hunks =="
DS_TXT="$(cat multi.patch | "$BB" diffstat)"
ck_re "diffstat default text preserved" 'total \+2 -2 files=2' "$DS_TXT"
DS_JSON="$(cat multi.patch | "$BB" diffstat -H -f json)"
ck "diffstat -H json valid" "0" "$(printf '%s\n' "$DS_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "diffstat -H includes hunks" '"hunks":\[' "$DS_JSON"
DS_ND="$(cat multi.patch | "$BB" diffstat -f ndjson)"
ck "diffstat ndjson lines=2" "2" "$(printf '%s\n' "$DS_ND" | "$BB" wc -l | "$BB" tr -d ' ')"

echo "== Tier 1: writefile =="
WF_JSON="$("$BB" writefile -p -c 'hello world\n' -F json sub/dir/new.txt)"
ck "writefile json valid" "0" "$(printf '%s\n' "$WF_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "writefile created file" "1" "$([[ -f sub/dir/new.txt ]] && echo 1 || echo 0)"
SHA="$(printf '%s\n' "$WF_JSON" | "$BB" json -g .version)"
# --must-not-exist fails when file exists
ck "writefile -x rejects existing" "1" "$("$BB" writefile -x -c 'nope' sub/dir/new.txt >/dev/null 2>&1; echo $?)"
# --sha256 CAS succeeds with matching hash, fails with wrong hash
ck "writefile --sha256 wrong hash fails" "1" "$("$BB" writefile -S sha256:0000 -c 'nope' sub/dir/new.txt >/dev/null 2>&1; echo $?)"
ck "writefile --sha256 right hash succeeds" "0" "$("$BB" writefile -S "$SHA" -c 'updated' sub/dir/new.txt >/dev/null 2>&1; echo $?)"
ck "writefile updated content" "updated" "$(cat sub/dir/new.txt)"

echo "tier1-run-edit: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
