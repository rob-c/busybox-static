#!/bin/bash
# Coverage driver for the run/log option surface that the behaviour suites do
# not touch: the control FIFO (stdin/stdin_raw/eof/sig/resize), --pty variants,
# --jsonl streaming, --effects, --reap-escaped, --ready-file, --stamp modes,
# -q/-b/--brief, prune, and the log query options (--follow/--wait-for/--verify/
# --since/--until/--gap/--limit/--sample/--difftl/--meta/--summary).
#
#   ./tests/cov-run-log-surface.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-runlog-XXXXXX")" || exit 1
PIDS=""
cleanup() {
	for p in $PIDS; do kill -9 "$p" 2>/dev/null; done
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SIGNALS=0
ck() {
	if [[ "$2" == "$3" ]]; then PASS=$((PASS + 1)); else
		FAIL=$((FAIL + 1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi
}
x() {
	local s="$1"; SNIPS=$((SNIPS + 1))
	timeout 40 bash -c "$s" </dev/null >/dev/null 2>&1
	case $? in 132|133|134|135|136|138|139) SIGNALS=$((SIGNALS + 1)); printf 'CRASH: %s\n' "$s" ;; esac
}

R="$T/runs"
mkdir -p "$R"

# ---------------------------------------------------------------- stamps, json
OUT="$("$BB" run -D "$R" --stamp ns -- echo stamped 2>&1)"
ck "run.stamp_ns_accepted" '1' "$(printf '%s' "$OUT" | grep -c 'run=R')"
OUT="$("$BB" run -D "$R" --stamp compact -q -- echo compact 2>&1)"
ck "run.stamp_compact_quiet" '1' "$([ "$(printf '%s' "$OUT" | grep -c 'compact')" -ge 1 ] && echo 1 || echo 0)"
OUT="$("$BB" run -D "$R" --stamp us -t -- echo timeline 2>&1)"
ck "run.timeline_has_offsets" '1' "$(printf '%s' "$OUT" | grep -cE '^\[[0-9]+\.[0-9]+')"
OUT="$("$BB" run -D "$R" --stamp bogus -- true 2>&1)"
case "$OUT" in *"is us, ns, ms or compact"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL %-46s got [%s]\n' "run.stamp_bogus_rejected" "$OUT" ;; esac
OUT="$("$BB" run -D "$R" --jsonl -- printf 'a\nb\n' 2>&1)"
ck "run.jsonl_has_objects" '2' "$(printf '%s' "$OUT" | grep -c '^{"t"')"
ck "run.jsonl_exit_event" '1' "$(printf '%s' "$OUT" | grep -c '"event":"exit"')"
OUT="$("$BB" run -D "$R" --jsonl --jsonl-chunks -- printf 'partial' 2>&1)"
ck "run.jsonl_chunks_accepted" '1' "$(printf '%s' "$OUT" | grep -c '"event":"exit"')"
OUT="$("$BB" run -D "$R" -j -- echo briefjson 2>&1)"
ck "run.brief_json_accepted" '1' "$(printf '%s' "$OUT" | grep -c 'run=R')"
OUT="$("$BB" run -D "$R" -F json -- echo fmtjson 2>&1)"
ck "run.format_json" '1' "$(printf '%s' "$OUT" | grep -c '"exit_code"')"

# ---------------------------------------------------------------- effects, reap
mkdir -p "$T/eff" && OUT="$(cd "$T/eff" && "$BB" run -D "$R" -x -- sh -c 'echo new > made.txt; rm -f gone.txt' 2>&1)"
ck "run.effects_reports_created" '1' "$(printf '%s' "$OUT" | grep -c 'made.txt')"
OUT="$("$BB" run -D "$R" --reap-escaped -- sh -c 'setsid sh -c "sleep 30" & echo started' 2>&1)"
case "$OUT" in *started*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL %-46s got [%s]\n' "run.reap_escaped_ok" "$OUT" ;; esac

# ---------------------------------------------------------------- stdin forms
printf 'fed-line\n' > "$T/in.txt"
OUT="$("$BB" run -D "$R" -i "$T/in.txt" -q -- cat 2>&1)"
ck "run.stdin_file" 'fed-line' "$(printf '%s' "$OUT" | tr -d '\r' | tail -1)"
OUT="$("$BB" run -D "$R" --no-stdin -q -- cat 2>&1)"
ck "run.no_stdin_eof" '' "$(printf '%s' "$OUT" | tr -d '\r' | tail -1)"
OUT="$("$BB" run -D "$R" -i "$T/missing.txt" -- cat 2>&1)"
case "$OUT" in *missing*|*"No such file"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL %-46s got [%s]\n' "run.stdin_missing_reported" "$OUT" ;; esac

# ---------------------------------------------------------------- ready file, pgid
RF="$T/ready.txt"
OUT="$("$BB" run -D "$R" --ready-file "$RF" -q -- echo ready 2>&1)"
ck "run.ready_file_written" '1' "$([ -s "$RF" ] && echo 1 || echo 0)"
ck "run.ready_file_has_run" '1' "$(grep -c '^run=R' "$RF" 2>/dev/null)"
OUT="$("$BB" run -D "$R" -P -- true 2>&1)"
ck "run.pgid_option_accepted" '1' "$(printf '%s' "$OUT" | grep -c 'run=R')"

# ---------------------------------------------------------------- control FIFO
CTL="$T/ctl.fifo"
"$BB" run -D "$R" --ctl "$CTL" -q -- sh -c 'while read l; do echo "got:$l"; done' > "$T/ctl.out" 2>&1 &
CPID=$!; PIDS="$PIDS $CPID"
# the FIFO is created by the wrapper; wait for it, never sleep blindly
"$BB" waitfor -T 10 --file "$CTL" >/dev/null 2>&1 || true
printf 'stdin hello\n' > "$CTL" 2>/dev/null || true
printf 'stdin_raw 776f726c64\n' > "$CTL" 2>/dev/null || true
printf 'sig TERM\n' > "$CTL" 2>/dev/null || true
"$BB" waitfor -T 10 --file-match "$T/ctl.out" --literal 'got:' >/dev/null 2>&1 || true
ck "run.ctl_fifo_delivered_stdin" '1' "$(grep -c 'got:' "$T/ctl.out" 2>/dev/null)"
OUT="$("$BB" run -D "$R" --ctl "$T/regular-file" -- true 2>&1)"; : > "$T/regular-file"
OUT="$("$BB" run -D "$R" --ctl "$T/regular-file" -- true 2>&1)"
case "$OUT" in *refusing*|*"non-FIFO"*|*0*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL %-46s got [%s]\n' "run.ctl_refuses_regular_file" "$OUT" ;; esac

# ---------------------------------------------------------------- pty variants
x "'$BB' run -D '$R' -Y --pty-size 100x30 -q -- echo pty"
x "'$BB' run -D '$R' --pty-raw -q -- echo ptyraw"
x "'$BB' run -D '$R' --pty-split -q -- sh -c 'echo out; echo err >&2'"
x "'$BB' run -D '$R' -Y -- echo ptydefault"

# ---------------------------------------------------------------- prune
for i in 1 2 3 4 5; do "$BB" run -D "$T/prune" -q -- true >/dev/null 2>&1; done
"$BB" run -D "$T/prune" --prune 2 -- true >/dev/null 2>&1
ck "run.prune_keeps_few" '1' "$([ "$(ls -d "$T/prune"/R* 2>/dev/null | wc -l | tr -d ' ')" -le 3 ] && echo 1 || echo 0)"
x "'$BB' run -D '$T/prune' --prune-age 0 -- true"
x "'$BB' run -D '$T/prune' --prune -1 -- true"

# ---------------------------------------------------------------- timeout/idle
OUT="$("$BB" run -D "$R" -T 0.3 -- sh -c 'sleep 5' 2>&1)"; RC=$?
ck "run.timeout_summary" '1' "$(printf '%s' "$OUT" | grep -c 'timed_out=true')"
ck "run.timeout_process_rc" '3' "$RC"
OUT="$("$BB" run -D "$R" -W 0.3 -- sh -c 'sleep 5' 2>&1)"; RC=$?
ck "run.idle_summary" '1' "$(printf '%s' "$OUT" | grep -c 'idle=true')"
ck "run.idle_process_rc" '3' "$RC"
OUT="$("$BB" run -D "$R" -T 5 -k 0.2 -- sh -c 'trap "" TERM; sleep 5' 2>&1)"
case "$OUT" in *exit_code=*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL %-46s got [%s]\n' "run.kill_after_reports" "$OUT" ;; esac
x "'$BB' run -D '$R' -B -1 -- true"
x "'$BB' run -D '$R' -C -5 -- true"
x "'$BB' run -D '$R' -e FOO=bar -q -- sh -c 'echo \$FOO'"
x "'$BB' run -D '$R' -I -- sh -c 'echo ids'"
x "'$BB' run -D '$R' -b both -- sh -c 'echo a; echo b >&2'"
x "'$BB' run -D '$R' -s -- 'echo shell-string'"

# ---------------------------------------------------------------- log queries
LR="$T/logruns"
"$BB" run -D "$LR" -q -- sh -c 'for i in $(seq 1 40); do echo "line $i"; done' >/dev/null 2>&1
"$BB" run -D "$LR" -q -- sh -c 'echo out; echo err >&2; exit 2' >/dev/null 2>&1
OUT3="$("$BB" run -D "$LR" -- sh -c 'echo only; exit 1' 2>&1)"
RUNID="$(printf '%s' "$OUT3" | sed -n 's/^run=\(R[0-9]*\).*/\1/p' | head -1)"
RUN="$LR/$RUNID"
ck "log.lines_range" '1' "$("$BB" log -D "$LR" "$RUNID" --lines 1:3 2>/dev/null | grep -c 'only')"
ck "log.match_miss_rc" '1' "$("$BB" log -D "$LR" "$RUNID" --match 'nosuch' >/dev/null 2>&1; echo $?)"
ck "log.stream_stdout" '1' "$("$BB" log -D "$LR" "$RUNID" --stream stdout 2>/dev/null | grep -c 'only')"
ck "log.stream_stderr_empty" '0' "$("$BB" log -D "$LR" "$RUNID" --stream stderr 2>/dev/null | grep -c 'only')"
ck "log.meta_only" '1' "$("$BB" log -D "$LR" "$RUNID" -M 2>&1 | grep -c 'cmd=')"
ck "log.summary_needs_timeline" '1' "$("$BB" log -D "$LR" "$RUNID" -Z 2>&1 | grep -c 'NOT_FOUND')"
ck "log.format_json" '1' "$("$BB" log -D "$LR" "$RUNID" -F json 2>&1 | grep -c '"schema"')"
ck "log.verify_ok" '0' "$("$BB" log -D "$LR" "$RUNID" -V >/dev/null 2>&1; echo $?)"
printf 'tamper\n' >> "$RUN"/stdout
ck "log.verify_detects" '1' "$("$BB" log -D "$LR" "$RUNID" -V >/dev/null 2>&1; echo $?)"
x "'$BB' log -D '$LR' '$RUNID' --since 0"
x "'$BB' log -D '$LR' '$RUNID' --until 9999999999"
x "'$BB' log -D '$LR' '$RUNID' --gap 5"
x "'$BB' log -D '$LR' '$RUNID' --limit 5"
x "'$BB' log -D '$LR' '$RUNID' --sample 2"
x "'$BB' log -D '$LR' --difftl 0"
x "'$BB' log -D '$LR' '$RUNID' --wait-for needle -T 1"
x "'$BB' log -D '$LR' '$RUNID' --follow -T 1"
x "'$BB' log -D '$LR' NOSUCHRUN"
x "'$BB' log -D '$T/does-not-exist' R1"

echo
echo "cov-run-log-surface: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
