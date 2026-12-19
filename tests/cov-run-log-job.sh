#!/bin/bash
# Coverage driver for the run/log/job trio: coreutils/run.c (the largest file we
# own), plus miscutils/job.c and the log applet that reads run artifacts.
#
#   ./tests/cov-run-log-job.sh [dist/darwin-arm64/bin/busybox]
#
# Facts the assertions rely on, all read off the binary:
#   * `run` exits with the child's status, 3 when the wrapper timed out, 1 when the
#     child could not be started;
#   * a run only has a timeline when it was asked for one (-t), so the timeline
#     readers (--summary, --around-gap, --since) need a -t run;
#   * `job start` prints "job=J<n> ...", and job's exit codes are 0 ok, 1 no match,
#     2 usage/not found, 3 wait timeout;
#   * --pty-split keeps stderr on its own pipe, so both streams stay separate.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
cleanup() {
	# Jobs outlive their parent by design, so they have to be stopped explicitly.
	if [ -d "$T/jobs" ]; then
		for j in "$T"/jobs/J*/; do
			[ -d "$j" ] && "$BB" job -D "$T/jobs" stop "$(basename "$j")" >/dev/null 2>&1
		done
	fi
	pkill -f "$T/" >/dev/null 2>&1 || true
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SIGNALS=0
D="$T/runs"
mkdir -p "$D"

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	(
		eval "$snip"
	) </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# Run ids sort as strings (R10 before R2), so never pick the newest with `sort`.
# The run's own header prints the id: take that instead.
newrun() { "$BB" run -D "$D" "$@" 2>/dev/null | "$BB" sed -n 's/^run=\([^ ]*\).*/\1/p' | "$BB" head -1; }

# ---------------------------------------------------------------- run: status
ck "run propagates 7" "7" "$("$BB" run -D "$D" -- sh -c 'exit 7' >/dev/null 2>&1; echo $?)"
ck "run propagates 1" "1" "$("$BB" run -D "$D" -- sh -c 'exit 1' >/dev/null 2>&1; echo $?)"
ck "run propagates 42" "42" "$("$BB" run -D "$D" -- sh -c 'exit 42' >/dev/null 2>&1; echo $?)"
ck "run 126" "126" "$("$BB" run -D "$D" -- sh -c 'exit 126' >/dev/null 2>&1; echo $?)"
ck "run 127" "127" "$("$BB" run -D "$D" -- sh -c 'exit 127' >/dev/null 2>&1; echo $?)"
ck "run signal death" "1" "$("$BB" run -D "$D" -- sh -c 'kill -TERM $$' >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|143|3)$')"
ck "run spawn failure" "1" "$("$BB" run -D "$D" -- /nonexistent/program >/dev/null 2>&1; echo $?)"
ck "run spawn failure code" "1" \
	"$("$BB" run -D "$D" -F json -- /nonexistent/program 2>/dev/null | "$BB" grep -c 'SPAWN_FAILED')"
ck "run -T timeout rc" "3" "$("$BB" run -D "$D" -T 0.3 -- sh -c 'sleep 5' >/dev/null 2>&1; echo $?)"
ck "run -T meta timed_out" "1" "$("$BB" run -D "$D" -T 0.3 -- sh -c 'sleep 5' 2>/dev/null | "$BB" grep -c 'timed_out=true')"
ck "run -T -k grace" "3" "$("$BB" run -D "$D" -T 0.2 -k 0.2 -- sh -c 'sleep 5' >/dev/null 2>&1; echo $?)"
ck "run -W idle rc" "3" "$("$BB" run -D "$D" -W 0.3 -- sh -c 'echo fast; sleep 5' >/dev/null 2>&1; echo $?)"
ck "run -W meta idle" "1" "$("$BB" run -D "$D" -W 0.3 -- sh -c 'echo fast; sleep 5' 2>/dev/null | "$BB" grep -c 'idle=true')"

# ---------------------------------------------------------------- run: streams
ck "run -q prints only output" "quiet" "$("$BB" run -D "$D" -q -- sh -c 'echo quiet' 2>/dev/null)"
ck "run -B caps view" "1" \
	"$("$BB" run -D "$D" -B 40 -- sh -c 'seq 1 200' | "$BB" grep -c 'view_truncated=true')"
ck "run -B 0 head and tail" "0" \
	"$("$BB" run -D "$D" -B 0 -- sh -c 'seq 1 10' >/dev/null 2>&1; echo $?)"
ck "run -C capture limit" "1" \
	"$("$BB" run -D "$D" -C 5 -- sh -c 'seq 1 100' | "$BB" grep -c 'capture_complete=false')"
ck "run -b both" "1" "$("$BB" run -D "$D" -b both -- sh -c 'seq 1 3' | "$BB" grep -c 'shown_lines=3')"
ck "run -b stderr" "0" "$("$BB" run -D "$D" -b stderr -- sh -c 'true' >/dev/null 2>&1; echo $?)"
ck "run -j brief json" "1" "$("$BB" run -D "$D" -j -b stdout -- sh -c 'seq 1 3' | "$BB" grep -c '"lines_in"')"
ck "run -t timeline" "1" "$("$BB" run -D "$D" -t -- sh -c 'echo a' | "$BB" grep -c 'stamp=us')"
ck "run -n nanosecond stamps" "1" "$("$BB" run -D "$D" -t -n -- sh -c 'echo a' | "$BB" grep -c 'stamp=ns')"
ck "run --stamp ms" "1" "$("$BB" run -D "$D" -t --stamp ms -- sh -c 'echo a' | "$BB" grep -c 'stamp=ms')"
ck "run --stamp compact" "1" "$("$BB" run -D "$D" -t --stamp compact -- sh -c 'echo a' | "$BB" grep -c 'stamp=compact')"
ck "run --compact-header" "1" "$("$BB" run -D "$D" --compact-header -- sh -c 'echo ch' | "$BB" grep -c '^run=R')"
ck "run -P prints pgid" "1" "$("$BB" run -D "$D" -P -- sh -c 'true' | "$BB" grep -c '^pgid=')"
ck "run -I error ids" "0" "$("$BB" run -D "$D" -I -- sh -c 'true' >/dev/null 2>&1; echo $?)"
ck "run -x effects" "1" "$("$BB" run -D "$D" -x -- sh -c 'echo n > made.txt' | "$BB" grep -c '^effects:')"
ck "run -x sees created file" "1" "$("$BB" run -D "$D" -x -- sh -c 'echo n > made2.txt' | "$BB" grep -c 'made2.txt')"
ck "run -e env" "bar" "$("$BB" run -D "$D" -q -e FOO=bar -- sh -c 'printf %s "$FOO"' 2>/dev/null)"
# /tmp resolves to /private/tmp on macOS and stays /tmp on Linux, so the check is
# "the guest's cwd is the real path of /tmp", computed inside the guest
ck "run -d cwd" "0" "$("$BB" run -D "$D" -q -d /tmp -- sh -c 'test "$(pwd -P)" = "$(cd /tmp && pwd -P)"' 2>/dev/null; echo $?)"
ck "run -s shell" "shell-ok" "$("$BB" run -D "$D" -q -s -- 'printf shell-ok' 2>/dev/null)"
printf 'in-data\n' >in.txt
ck "run -i stdin" "in-data" "$("$BB" run -D "$D" -q -i in.txt -- cat 2>/dev/null)"
ck "run --no-stdin" "" "$(printf 'ignored\n' | "$BB" run -D "$D" -q --no-stdin -- cat 2>/dev/null)"
ck "run -F json keys" "1" "$("$BB" run -D "$D" -F json -- true | "$BB" grep -c '"schema":1')"
ck "run -F json replay" "1" "$("$BB" run -D "$D" -F json -- true | "$BB" grep -c '"replay"')"
ck "run -J jsonl" "1" "$("$BB" run -D "$D" -J -- sh -c 'echo l1' | "$BB" grep -c '"s":"out"')"
ck "run -J exit event" "1" "$("$BB" run -D "$D" -J -- true | "$BB" grep -c '"event":"exit"')"
ck "run -J --jsonl-chunks" "1" \
	"$("$BB" run -D "$D" -J --jsonl-chunks -- sh -c 'printf partial; sleep 0.2; printf done\n' | "$BB" grep -c 'partial')"
ck "run --run-dir" "0" "$(mkdir -p rd1; "$BB" run --run-dir rd1 -- true >/dev/null 2>&1; echo $?)"
ck "run --run-dir wrote stdout" "0" "$("$BB" test -f rd1/stdout; echo $?)"
ck "run --ready-file" "0" "$("$BB" run -D "$D" --ready-file ready.txt -- true >/dev/null 2>&1; echo $?)"
ck "run --ready-file content" "1" "$("$BB" grep -c '^run=R' ready.txt)"
ck "run --prune" "2" "$(for i in 1 2 3 4; do "$BB" run -D "$D" -q -- true >/dev/null 2>&1; done; "$BB" run -D "$D" -r 2 -- true >/dev/null 2>&1; ls "$D" | "$BB" wc -l | tr -d ' ')"
ck "run --prune-age" "0" "$("$BB" run -D "$D" -r 2 --prune-age 0 -- true >/dev/null 2>&1; echo $?)"
ck "run usage rc" "2" "$("$BB" run >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- run: pty / ctl
ck "run -Y gives a tty" "1" "$("$BB" run -D "$D" -q -Y -- sh -c 'test -t 1 && echo tty' | "$BB" grep -c '^tty')"
ck "run -Y reports pty" "1" "$("$BB" run -D "$D" -Y -- true | "$BB" grep -c '^pty=')"
ck "run --pty-raw" "1" "$("$BB" run -D "$D" --pty-raw -- true | "$BB" grep -c 'raw=true')"
ck "run --pty-split keeps stderr" "1" \
	"$("$BB" run -D "$D" --pty-split -- sh -c 'echo e >&2' | "$BB" grep -c 'stderr_merged=false')"
ck "run --pty-size" "1" "$("$BB" run -D "$D" -Y --pty-size 100x30 -- sh -c 'stty size' | "$BB" grep -c 'cols=100 rows=30')"
ck "run -Y stty size" "30 100" \
	"$("$BB" run -D "$D" -q -Y --pty-size 100x30 -- sh -c 'stty size' 2>/dev/null | "$BB" tr -d '\r')"
# --ctl: a 0600 FIFO carrying control commands
rm -f ctl.fifo
(
	"$BB" run -D "$D" --ctl ctl.fifo -- sh -c 'read x; echo got:$x' >ctl.out 2>&1
) &
CTLPID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -p ctl.fifo ] && break; sleep 0.1; done
ck "run --ctl creates a fifo" "0" "$("$BB" test -p ctl.fifo; echo $?)"
printf 'stdin hello\n' >ctl.fifo 2>/dev/null
printf 'eof\n' >ctl.fifo 2>/dev/null
wait $CTLPID 2>/dev/null
ck "run --ctl stdin delivered" "1" "$("$BB" grep -c 'got:hello' ctl.out)"
x "$BB run -D $D --ctl ctl2.fifo -- sh -c 'sleep 0.2'"
x "$BB run -D $D --ctl /nonexistent-dir/ctl -- true"

# ---------------------------------------------------------------- log
# the timeline readers need a run recorded with -t
RID="$(newrun -t -- sh -c 'printf "a\nb\nc\n"; printf "e1\ne2\n" >&2')"
ck "log stdout default" "1" "$("$BB" log -D "$D" "$RID" -l 1:1 | "$BB" grep -c '^1 | a')"
ck "log -l A:B" "2" "$("$BB" log -D "$D" "$RID" -l 1:2 | "$BB" grep -c ' | ')"
# -m is a literal substring match; -c limits the context around each hit
ck "log -m matches" "1" "$("$BB" log -D "$D" "$RID" -m b -c 0 | "$BB" grep -c '^2 | b')"
ck "log -m -c context" "3" "$("$BB" log -D "$D" "$RID" -m b -c 1 | "$BB" grep -c ' | ')"
ck "log -s stderr" "1" "$("$BB" log -D "$D" "$RID" -s stderr -l 1:1 | "$BB" grep -c '^1 | e1')"
ck "log -s both" "1" "$("$BB" log -D "$D" "$RID" -s both | "$BB" grep -c '^stdout lines=')"
ck "log -s timeline" "1" "$("$BB" log -D "$D" "$RID" -s timeline | "$BB" grep -c 'out\]')"
ck "log --meta" "1" "$("$BB" log -D "$D" "$RID" -M | "$BB" grep -c '^state=done')"
ck "log -M long form" "1" "$("$BB" log -D "$D" "$RID" --meta | "$BB" grep -c '^cmd=')"
ck "log -Z summary" "1" "$("$BB" log -D "$D" "$RID" -Z | "$BB" grep -c 'lines=')"
ck "log --sample" "2" "$("$BB" log -D "$D" "$RID" --sample 1 | "$BB" wc -l | tr -d ' ')"
# --around-gap reports the widest silences; with no silence it still answers
ck "log --around-gap" "1" "$("$BB" log -D "$D" "$RID" --around-gap 0.001 | "$BB" grep -c '^gaps=')"
ck "log -S/--since" "3" "$("$BB" log -D "$D" "$RID" -s timeline --since 0 | "$BB" grep -c 'out\]')"
ck "log -U/--until" "3" "$("$BB" log -D "$D" "$RID" -s timeline --until 99 | "$BB" grep -c 'out\]')"
ck "log -B budget" "1" "$("$BB" log -D "$D" "$RID" -B 8 | "$BB" grep -cE 'shown_bytes|truncated')"
ck "log -F json" "1" "$("$BB" log -D "$D" "$RID" -F json | "$BB" grep -c '"content"')"
ck "log -K marks empty ok" "0" "$("$BB" log -D "$D" "$RID" -K >/dev/null 2>&1; echo $?)"
RID2="$(newrun -- sh -c 'printf "a\nz\n"')"
ck "log --diff differs" "1" "$("$BB" log -D "$D" --diff "$RID:$RID2" >/dev/null 2>&1; echo $?)"
ck "log --diff same" "0" "$("$BB" log -D "$D" --diff "$RID:$RID" >/dev/null 2>&1; echo $?)"
ck "log --diff-timeline" "1" "$("$BB" log -D "$D" --diff-timeline "$RID:$RID2" >/dev/null 2>&1; echo $?)"
ck "log --diff-timeline same" "0" "$("$BB" log -D "$D" --diff-timeline "$RID:$RID" >/dev/null 2>&1; echo $?)"
ck "log missing run" "1" "$("$BB" log -D "$D" R999 >/dev/null 2>&1; echo $?)"
ck "log bad stream" "2" "$("$BB" log -D "$D" "$RID" -s nosuch >/dev/null 2>&1; echo $?)"
ck "log usage rc" "2" "$("$BB" log >/dev/null 2>&1; echo $?)"
# --follow: wait for a new line to appear while the run is still going
(
	"$BB" run -D "$D" -- sh -c 'echo first; sleep 0.6; echo second' >/dev/null 2>&1
) &
FPID=$!
sleep 0.3
FRID="$(ls -t "$D" 2>/dev/null | "$BB" head -1)"
ck "log --follow --wait-for" "1" \
	"$("$BB" log -D "$D" "$FRID" --follow --wait-for second --timeout 5 | "$BB" grep -c 'second')"
ck "log --follow --from-byte" "1" \
	"$("$BB" log -D "$D" "$FRID" --follow --from-byte 0 --timeout 2 | "$BB" grep -c 'from_byte=0')"
wait $FPID 2>/dev/null
ck "log --follow after exit rc" "0" \
	"$("$BB" log -D "$D" "$FRID" --follow --wait-for neverappears --timeout 0.3 >/dev/null 2>&1; echo $?)"
("$BB" run -D "$D" -- sh -c 'sleep 1' >/dev/null 2>&1) &
sleep 0.3
LIVE="$(ls -t "$D" 2>/dev/null | "$BB" head -1)"
ck "log --follow timeout rc" "3" \
	"$("$BB" log -D "$D" "$LIVE" --follow --wait-for neverappears --timeout 0.3 >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- job
JD="$T/jobs"
OUT="$("$BB" job -D "$JD" start -- sh -c 'echo jobline')"
ck "job start prints an id" "1" "$(printf '%s' "$OUT" | "$BB" grep -c '^job=J')"
J1="$(printf '%s' "$OUT" | "$BB" sed -n 's/^job=\([^ ]*\).*/\1/p')"
ck "job start shows stdout" "1" "$(printf '%s' "$OUT" | "$BB" grep -c 'jobline')"
ck "job list has the job" "1" "$("$BB" job -D "$JD" list | "$BB" grep -c "^$J1")"
ck "job list -F json" "1" "$("$BB" job -D "$JD" list -F json | "$BB" grep -c '"jobs"')"
ck "job status" "1" "$("$BB" job -D "$JD" status "$J1" | "$BB" grep -c 'state=done')"
ck "job status -F json" "1" "$("$BB" job -D "$JD" status "$J1" -F json | "$BB" grep -c '"state"')"
ck "job status --from-byte" "0" "$("$BB" job -D "$JD" status "$J1" --from-byte 3 >/dev/null 2>&1; echo $?)"
ck "job status -B budget" "0" "$("$BB" job -D "$JD" status "$J1" -B 40 >/dev/null 2>&1; echo $?)"
OUT="$("$BB" job -D "$JD" start --wait-for ready --wait-s 5 -- sh -c 'echo ready')"
ck "job --wait-for matched" "1" "$(printf '%s' "$OUT" | "$BB" grep -c 'wait_reason=matched')"
OUT="$("$BB" job -D "$JD" start --wait-regex 'rea+y' --wait-s 5 -- sh -c 'echo reaay')"
ck "job --wait-regex matched" "1" "$(printf '%s' "$OUT" | "$BB" grep -c 'wait_reason=matched')"
ck "job --wait-s timeout rc" "3" \
	"$("$BB" job -D "$JD" start --wait-for never --wait-s 0.2 -- sh -c 'sleep 2' >/dev/null 2>&1; echo $?)"
ck "job start -s shell" "1" "$("$BB" job -D "$JD" start -s -- 'echo from-shell' | "$BB" grep -c 'from-shell')"
ck "job start --cwd" "1" "$("$BB" job -D "$JD" start --cwd /tmp -- sh -c 'cd /tmp && pwd -P' | "$BB" grep -c '/tmp')"
ck "job start --timeout" "1" "$("$BB" job -D "$JD" start --timeout 5 -- true | "$BB" grep -c 'state=done')"
ck "job start --pty" "0" "$("$BB" job -D "$JD" start --pty -- sh -c 'echo pty' >/dev/null 2>&1; echo $?)"
OUT="$("$BB" job -D "$JD" start -- sh -c 'cat')"
JS="$(printf '%s' "$OUT" | "$BB" sed -n 's/^job=\([^ ]*\).*/\1/p')"
ck "job send stdin" "0" "$("$BB" job -D "$JD" send "$JS" 'hello' >/dev/null 2>&1; echo $?)"
ck "job send --eof" "0" "$("$BB" job -D "$JD" send "$JS" --eof >/dev/null 2>&1; echo $?)"
ck "job stop" "0" "$("$BB" job -D "$JD" stop "$JS" >/dev/null 2>&1; echo $?)"
ck "job stop --signal" "0" "$("$BB" job -D "$JD" stop "$JS" --signal TERM >/dev/null 2>&1; echo $?)"
ck "job bad id rc" "2" "$("$BB" job -D "$JD" status ZZZ >/dev/null 2>&1; echo $?)"
# stop on an unknown id reports signalled=false and still exits 0
ck "job stop missing id" "1" "$("$BB" job -D "$JD" stop ZZZ 2>/dev/null | "$BB" grep -c 'signalled=false')"
ck "job no subcommand" "2" "$("$BB" job -D "$JD" >/dev/null 2>&1; echo $?)"
ck "job clean is not a subcommand" "2" "$("$BB" job -D "$JD" clean >/dev/null 2>&1; echo $?)"
OUT="$("$BB" job -D "$JD" start -F json -- sh -c 'echo j')"
ck "job start -F json" "1" "$(printf '%s' "$OUT" | "$BB" grep -c '"job":"J')"
x "$BB job -D $JD start --wait-for x --wait-s 0.1 -- sh -c 'exit 3'"

echo
# --- numeric options must reject garbage, not silently mean zero -----------------
# `-T nope` used to parse as 0 via strtod, and run treats 0 as "deadline already
# passed": the child was killed at once and the caller got exit 3, the code for
# "your command hung".  A typo in an option must be a usage error (2).  Fixed in
# patches/0150 so every numeric option validates its end pointer.
ck "run -T nope is a usage error" "2" "$("$BB" run -D "$D" -T nope -- true >/dev/null 2>&1; echo $?)"
ck "run -T nope says bad timeout" "1" \
	"$("$BB" run -D "$D" -T nope -- true 2>&1 | "$BB" grep -c 'bad timeout')"
ck "run -k nope is a usage error" "2" "$("$BB" run -D "$D" -k nope -- true >/dev/null 2>&1; echo $?)"
ck "run -B nope is a usage error" "2" "$("$BB" run -D "$D" -B nope -- true >/dev/null 2>&1; echo $?)"
ck "run -C nope is a usage error" "2" "$("$BB" run -D "$D" -C nope -- true >/dev/null 2>&1; echo $?)"
ck "run -T 0 still means immediate" "3" "$("$BB" run -D "$D" -T 0 -- sleep 5 >/dev/null 2>&1; echo $?)"
ck "run -T 1.5 fractional ok" "0" "$("$BB" run -D "$D" -T 1.5 -- true >/dev/null 2>&1; echo $?)"
ck "run -B 500 is accepted" "0" "$("$BB" run -D "$D" -B 500 -- echo x >/dev/null 2>&1; echo $?)"

echo "cov-run-log-job: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
