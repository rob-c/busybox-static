#!/bin/bash
# Regression suite for 0.8.1 bugfixes & diagnostics:
#   1. ash quoted heredocs must not inject CTLESC (0x81) before {, }, ,
#   2. run text header emits idle_cpu_resets / child_exit_ms + help documents local pgrp CPU
#   3. run meta integrity on 16KB+, multi-line spoofed fields, and detached --pty-split --run-dir
#   4. replace NOT_FOUND near-match / whitespace / CRLF diagnostics (single + transactional)
#   5. cat -A / -v / -e / -t portability coverage on Darwin and Linux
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

echo "== 1. ash quoted heredocs (no 0x81 CTLESC injection) =="

# Double-quoted delimiter
"$BB" sh -c 'cat <<"EOF"
import { a, b } from "c";
EOF' > hd_dq.out
printf 'import { a, b } from "c";\n' > hd_dq.exp
ck "heredoc <<\"EOF\" byte-identical" "0" "$("$BB" cmp -s hd_dq.out hd_dq.exp; echo $?)"
ck "heredoc <<\"EOF\" no 0x81" "0" "$("$BB" od -An -tx1 hd_dq.out | "$BB" grep -cw 81 || true)"

# Single-quoted delimiter with special chars: \, $, `, *, ?, [, ], ~, {, ,, }
"$BB" sh -c 'cat <<'\''EOF'\''
{ a, b }
\ $ ` * ? [ ] ~ {x,y,z}
EOF' > hd_sq.out
printf '{ a, b }\n\\ $ ` * ? [ ] ~ {x,y,z}\n' > hd_sq.exp
ck "heredoc <<'EOF' byte-identical" "0" "$("$BB" cmp -s hd_sq.out hd_sq.exp; echo $?)"
ck "heredoc <<'EOF' no 0x81" "0" "$("$BB" od -An -tx1 hd_sq.out | "$BB" grep -cw 81 || true)"

# Backslash-escaped delimiter
"$BB" sh -c 'cat <<\EOF
{ a, b }
EOF' > hd_bs.out
printf '{ a, b }\n' > hd_bs.exp
ck "heredoc <<\\EOF byte-identical" "0" "$("$BB" cmp -s hd_bs.out hd_bs.exp; echo $?)"

# Tab-stripping quoted heredoc <<-
"$BB" sh -c 'cat <<-"EOF"
	{ a, b }
	EOF' > hd_tab.out
printf '{ a, b }\n' > hd_tab.exp
ck "heredoc <<-\"EOF\" byte-identical" "0" "$("$BB" cmp -s hd_tab.out hd_tab.exp; echo $?)"

# Unquoted heredoc still expands variables and keeps braces clean
"$BB" sh -c 'X=ok; cat <<EOF
{ c, d } $X
EOF' > hd_unq.out
printf '{ c, d } ok\n' > hd_unq.exp
ck "heredoc <<EOF expands var, no 0x81" "0" "$("$BB" cmp -s hd_unq.out hd_unq.exp; echo $?)"

# Quoted heredoc with UTF-8 containing 0x81 byte (U+0101 = C4 81)
printf 'cat <<"EOF"\n{\xc4\x81, b}\nEOF\n' > hd_utf8.sh
"$BB" sh hd_utf8.sh > hd_utf8.out
printf '{\xc4\x81, b}\n' > hd_utf8.exp
ck "heredoc UTF-8 containing 0x81 preserved" "0" "$("$BB" cmp -s hd_utf8.out hd_utf8.exp; echo $?)"

# Normal brace expansion still works and quoted braces remain suppressed
BR_UNQ=$("$BB" sh -c 'echo {a,b}')
BR_SQ=$("$BB" sh -c "echo '{a,b}'")
BR_DQ=$("$BB" sh -c 'echo "{a,b}"')
BR_ESC=$("$BB" sh -c 'echo \{a,b\}')
ck "unquoted brace expansion works" "a b" "$BR_UNQ"
ck "single-quoted brace suppressed" "{a,b}" "$BR_SQ"
ck "double-quoted brace suppressed" "{a,b}" "$BR_DQ"
ck "escaped brace suppressed" "{a,b}" "$BR_ESC"

echo "== 2. run text header diagnostics (idle_cpu_resets, child_exit_ms, help) =="

# Help documents local process-group CPU scope
HELP="$("$BB" run --help 2>&1)"
ck_re "run --help mentions local process-group CPU" 'process-group CPU' "$HELP"
ck_re "run --help mentions Docker/remote/detached" 'Docker' "$HELP"

# Idle kill with 0 CPU resets emits idle=true and idle_cpu_resets=0 on text header
set +e
IDLE_TXT="$("$BB" run -W 1 -- "$BB" sh -c 'sleep 5')"
IDLE_RC=$?
set -e
IDLE_HDR="$(printf '%s\n' "$IDLE_TXT" | "$BB" head -1)"
ck "run -W idle kill rc=3" "3" "$IDLE_RC"
ck_re "run text header has idle=true" 'idle=true' "$IDLE_HDR"
ck_re "run text header has idle_cpu_resets=0" 'idle_cpu_resets=0' "$IDLE_HDR"

# Timeline mode (-t) also emits idle_cpu_resets=0 on idle kill
set +e
IDLE_TL="$("$BB" run -t -W 1 -- "$BB" sh -c 'sleep 5')"
IDLE_TL_RC=$?
set -e
IDLE_TL_HDR="$(printf '%s\n' "$IDLE_TL" | "$BB" head -1)"
ck "run -t -W idle kill rc=3" "3" "$IDLE_TL_RC"
ck_re "run -t text header has idle_cpu_resets=0" 'idle_cpu_resets=0' "$IDLE_TL_HDR"

# Active CPU resets idle deadline and reports idle_cpu_resets >= 1 on text header
"$BB" awk 'BEGIN{exit 0}' >/dev/null
CPU_DIR="$TMP/cpu-reset-run"
CPU_TXT="$("$BB" run --run-dir "$CPU_DIR" -W 2 -- "$BB" awk 'BEGIN{s=0; for(i=0;i<10000000;i++) s+=i; print s}')"
CPU_HDR="$(printf '%s\n' "$CPU_TXT" | "$BB" head -1)"
ck_re "run active CPU completed exit_code=0" 'exit_code=0' "$CPU_HDR"
ck_re "run active CPU text header has idle_cpu_resets>=1" 'idle_cpu_resets=[1-9][0-9]*' "$CPU_HDR"
ck_re "run meta contains idle_cpu_resets" '^idle_cpu_resets=[1-9][0-9]*$' "$(cat "$CPU_DIR/meta")"

# Detached grandchild holding stdout open -> child_exit_ms != duration_ms emitted on text header
GC_TXT="$("$BB" run -- "$BB" sh -c "(\"$BB\" sleep 0.35) & echo fast")"
GC_HDR="$(printf '%s\n' "$GC_TXT" | "$BB" head -1)"
ck_re "run grandchild text header emits child_exit_ms" 'child_exit_ms=[0-9]+' "$GC_HDR"

# Normal fast run where child_exit_ms == duration_ms does NOT clutter header with idle_cpu_resets
NORM_TXT="$("$BB" run -- "$BB" true)"
NORM_HDR="${NORM_TXT%%$'\n'*}"
ck_not_re "run normal header omits idle_cpu_resets" 'idle_cpu_resets=' "$NORM_HDR"

echo "== 3. run meta integrity (16KB+, spoofed multi-line, detached --pty-split) =="

# 3a. 16 KB+ single-line command
BIG16K="$(printf 'x%.0s' $("$BB" seq 1 17000))"
R16="$TMP/meta-16k"
"$BB" run --run-dir "$R16" -- "$BB" sh -c 'echo bigok' "$BIG16K" >/dev/null
ck "meta 16KB exists" "1" "$([[ -f "$R16/meta" ]] && echo 1 || echo 0)"
ck "meta 16KB state=done" "1" "$("$BB" grep -c '^state=done$' "$R16/meta")"
ck "meta 16KB exit_code=0" "1" "$("$BB" grep -c '^exit_code=0$' "$R16/meta")"
ck "meta 16KB pgid>0" "1" "$("$BB" grep -cE '^pgid=[1-9][0-9]*$' "$R16/meta")"
META16_SZ="$("$BB" wc -c < "$R16/meta" | "$BB" tr -d ' ')"
ck "meta 16KB size > 17000" "1" "$([[ "$META16_SZ" -gt 17000 ]] && echo 1 || echo 0)"

# 3b. Multi-line command containing literal spoofed meta lines
RML="$TMP/meta-multiline"
SPOOF_CMD="$(printf 'echo line1\n# state=running\nstate=running\nexit_code=99\npgid=0\necho line2')"
"$BB" run --run-dir "$RML" -- "$BB" sh -c 'echo safe' "$SPOOF_CMD" >/dev/null
ck "meta multiline exactly 1 state= line" "1" "$("$BB" grep -c '^state=' "$RML/meta")"
ck "meta multiline state=done" "1" "$("$BB" grep -c '^state=done$' "$RML/meta")"
ck "meta multiline exactly 1 exit_code= line" "1" "$("$BB" grep -c '^exit_code=' "$RML/meta")"
ck "meta multiline exit_code=0" "1" "$("$BB" grep -c '^exit_code=0$' "$RML/meta")"
ck "meta multiline exactly 1 pgid= line" "1" "$("$BB" grep -c '^pgid=' "$RML/meta")"
ck "meta multiline pgid>0" "1" "$("$BB" grep -cE '^pgid=[1-9][0-9]*$' "$RML/meta")"
ck "meta multiline escaped spoof in cmd=" "1" "$("$BB" grep -c '^cmd=.*\\nstate=running\\nexit_code=99\\npgid=0' "$RML/meta")"

# 3c. Detached execution with stdio ignored, --pty-split and --run-dir
RPTY="$TMP/meta-pty-detached"
"$BB" run --pty-split --run-dir "$RPTY" -- "$BB" sh -c 'echo pty_out; echo pty_err >&2' </dev/null >/dev/null 2>&1 &
DPID=$!
wait "$DPID"
DRC=$?
ck "detached --pty-split rc=0" "0" "$DRC"
ck "detached --pty-split meta exists" "1" "$([[ -f "$RPTY/meta" ]] && echo 1 || echo 0)"
ck "detached --pty-split state=done" "1" "$("$BB" grep -c '^state=done$' "$RPTY/meta")"
ck "detached --pty-split exit_code=0" "1" "$("$BB" grep -c '^exit_code=0$' "$RPTY/meta")"
ck "detached --pty-split pgid>0" "1" "$("$BB" grep -cE '^pgid=[1-9][0-9]*$' "$RPTY/meta")"
ck "detached --pty-split stdout captured" "1" "$("$BB" grep -c 'pty_out' "$RPTY/stdout")"
ck "detached --pty-split stderr captured" "1" "$("$BB" grep -c 'pty_err' "$RPTY/stderr")"

echo "== 4. replace NOT_FOUND near-match / whitespace / CRLF hints =="

# 4a. Indentation / whitespace mismatch (single-line: 6 spaces / tab vs 4 spaces in file)
printf 'function demo() {\n    const x = 1;\n    return x;\n}\n' > ws.js
set +e
WS_JSON="$("$BB" replace --format json --old '      const x = 1;' --new '      const x = 2;' ws.js)"
WS_RC=$?
WS_TXT="$("$BB" replace --old '      const x = 1;' --new '      const x = 2;' ws.js 2>&1)"
set -e
ck "replace ws mismatch rc=1" "1" "$WS_RC"
ck "replace ws mismatch valid json" "0" "$(printf '%s\n' "$WS_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "replace ws mismatch code=NOT_FOUND" "NOT_FOUND" "$(printf '%s\n' "$WS_JSON" | "$BB" json -g .code)"
ck "replace ws mismatch nearest_lines[0]=2" "2" "$(printf '%s\n' "$WS_JSON" | "$BB" json -g '.nearest_lines[0]')"
ck "replace ws mismatch hint=whitespace" "whitespace" "$(printf '%s\n' "$WS_JSON" | "$BB" json -g .mismatch_hint)"
ck "replace ws mismatch nearest_line_texts[0].n=2" "2" "$(printf '%s\n' "$WS_JSON" | "$BB" json -g '.nearest_line_texts[0].n')"
ck_re "replace ws text shows nearest lines and whitespace hint" 'nearest lines: 2 \(whitespace/indentation differs\)' "$WS_TXT"

# 4b. Multi-line indentation mismatch (line 1 verbatim, line 2 differs in indent)
set +e
ML_JSON="$("$BB" replace --format json --old "$(printf 'function demo() {\n  const x = 1;')" --new 'noop' ws.js)"
ML_RC=$?
set -e
ck "replace multiline ws rc=1" "1" "$ML_RC"
ck "replace multiline ws nearest_lines[0]=1" "1" "$(printf '%s\n' "$ML_JSON" | "$BB" json -g '.nearest_lines[0]')"
ck "replace multiline ws hint=whitespace" "whitespace" "$(printf '%s\n' "$ML_JSON" | "$BB" json -g .mismatch_hint)"

# 4c. CRLF vs LF mismatch
printf 'line1\r\nline2\r\nline3\r\n' > crlf.txt
set +e
CRLF_JSON="$("$BB" replace --format json --old "$(printf 'line1\nline2')" --new 'X' crlf.txt)"
CRLF_RC=$?
CRLF_TXT="$("$BB" replace --old "$(printf 'line1\nline2')" --new 'X' crlf.txt 2>&1)"
set -e
ck "replace crlf mismatch rc=1" "1" "$CRLF_RC"
ck "replace crlf valid json" "0" "$(printf '%s\n' "$CRLF_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "replace crlf nearest_lines[0]=1" "1" "$(printf '%s\n' "$CRLF_JSON" | "$BB" json -g '.nearest_lines[0]')"
ck "replace crlf hint=crlf_vs_lf" "crlf_vs_lf" "$(printf '%s\n' "$CRLF_JSON" | "$BB" json -g .mismatch_hint)"
ck_re "replace crlf text mentions CRLF vs LF" 'CRLF vs LF line endings' "$CRLF_TXT"

# 4d. Multi-line partial match (line 1 verbatim, line 2 different non-ws content)
set +e
PART_JSON="$("$BB" replace --format json --old "$(printf 'function demo() {\n    const z = 999;')" --new 'noop' ws.js)"
PART_RC=$?
set -e
ck "replace partial rc=1" "1" "$PART_RC"
ck "replace partial nearest_lines[0]=1" "1" "$(printf '%s\n' "$PART_JSON" | "$BB" json -g '.nearest_lines[0]')"
ck "replace partial hint=near_match" "near_match" "$(printf '%s\n' "$PART_JSON" | "$BB" json -g .mismatch_hint)"

# 4e. Completely absent string has no nearest_lines
set +e
NONE_JSON="$("$BB" replace --format json --old 'completely_unrelated_xyz' --new 'X' ws.js)"
NONE_RC=$?
set -e
ck "replace absent rc=1" "1" "$NONE_RC"
ck "replace absent valid json" "0" "$(printf '%s\n' "$NONE_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_not_re "replace absent omits nearest_lines" '"nearest_lines"' "$NONE_JSON"

# 4f. Transactional multi-edit reports near-match on NOT_FOUND and rolls back
set +e
TX_JSON="$("$BB" replace --request - --format json <<'EOF'
{"path":"ws.js","atomic":true,"edits":[{"old":"return x;","new":"return y;"},{"old":"      const x = 1;","new":"      const x = 2;"}]}
EOF
)"
TX_RC=$?
set -e
ck "replace tx near-match rc=1" "1" "$TX_RC"
ck "replace tx near-match valid json" "0" "$(printf '%s\n' "$TX_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "replace tx near-match nearest_lines[0]=2" "2" "$(printf '%s\n' "$TX_JSON" | "$BB" json -g '.nearest_lines[0]')"
ck "replace tx near-match hint=whitespace" "whitespace" "$(printf '%s\n' "$TX_JSON" | "$BB" json -g .mismatch_hint)"
ck "replace tx near-match left file untouched" "1" "$("$BB" grep -c 'return x;' ws.js)"

echo "== 5. cat -A / -v / -e / -t portability =="
ck "cat -A shows tab, CR, EOL, ctrl, high byte" 'a^Ib^M$^A^?M-^A$' \
	"$(printf 'a\tb\r\n\001\177\201\n' | "$BB" cat -A | "$BB" tr -d '\n')"
ck "cat -v shows ctrl and high byte" '^A^?M-^A' \
	"$(printf '\001\177\201' | "$BB" cat -v)"
ck "cat -e shows EOL and ctrl" 'hi^M$' \
	"$(printf 'hi\r\n' | "$BB" cat -e | "$BB" tr -d '\n')"
ck "cat -t shows tab and ctrl" 'a^Ib^A' \
	"$(printf 'a\tb\001' | "$BB" cat -t)"

echo "bugfix-0.8.1: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
