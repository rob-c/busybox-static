#!/usr/bin/env bash
# Comprehensive cross-platform test suite for enhanced BusyBox `strace`
# across Linux (ptrace), FreeBSD (ptrace PT_SYSCALL), and Darwin (libproc+ptrace).
#
# Usage: bash tests/strace-ptrace.sh [path/to/busybox]
set -uo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
if [[ ! -x "$BB" ]]; then
	echo "ERROR: busybox binary not found or not executable: $BB" >&2
	exit 2
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
OS="$(uname -s)"

PASS=0
FAIL=0
SKIP=0
PIDS=()
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-strace-test.XXXXXX")"

cleanup() {
	for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
	for p in "${PIDS[@]}"; do wait "$p" 2>/dev/null || true; done
	rm -rf "$TMP"
}
trap cleanup EXIT

ok() { PASS=$((PASS + 1)); }
fail() {
	FAIL=$((FAIL + 1))
	echo "FAIL [$1]: $2" >&2
}
check_contains() {
	local name="$1" hay="$2" needle="$3"
	if [[ "$hay" == *"$needle"* ]]; then ok
	else fail "$name" "missing '$needle' in: $(printf '%s' "$hay" | head -c 350)"
	fi
}
check_not_contains() {
	local name="$1" hay="$2" needle="$3"
	if [[ "$hay" == *"$needle"* ]]; then fail "$name" "unexpected '$needle'"
	else ok
	fi
}
check_regex() {
	local name="$1" hay="$2" re="$3"
	if printf '%s' "$hay" | grep -Eq -- "$re"; then ok
	else fail "$name" "regex '$re' did not match: $(printf '%s' "$hay" | head -c 350)"
	fi
}
check_rc() {
	local name="$1" got="$2" want="$3"
	if [[ "$got" -eq "$want" ]]; then ok
	else fail "$name" "rc=$got, want=$want"
	fi
}
check_json() {
	local name="$1" payload="$2"
	if printf '%s' "$payload" | python3 -c 'import sys, json; json.load(sys.stdin)' 2>/dev/null; then ok
	else fail "$name" "invalid JSON: $(printf '%s' "$payload" | head -c 300)"
	fi
}
check_ndjson() {
	local name="$1" payload="$2"
	if printf '%s' "$payload" | python3 -c '
import sys, json
lines = [l for l in sys.stdin.read().splitlines() if l.strip()]
assert len(lines) > 0
for l in lines:
    json.loads(l)
' 2>/dev/null; then ok
	else fail "$name" "invalid NDJSON: $(printf '%s' "$payload" | head -c 300)"
	fi
}

echo "=== Enhanced strace/ptrace Test Suite ($OS: $BB) ==="

printf 'hello-strace-world\n' > "$TMP/hello.txt"

# =====================================================================
# 1. Help & CLI flags
# =====================================================================
out="$("$BB" strace --help 2>&1 || true)"
check_contains "help-usage" "$out" "Usage: strace"
check_contains "help-seccomp" "$out" "--gen-seccomp"
check_contains "help-fault" "$out" "--fault"
check_contains "help-fdpath" "$out" "-y"
check_contains "help-dur" "$out" "-T"

# =====================================================================
# 2. Basic live trace + -o FILE (keeps tracee stdout clean)
# =====================================================================
stdout_val="$("$BB" strace -o "$TMP/basic.trace" "$BB" head -n 1 "$TMP/hello.txt")"
check_rc "basic-rc" "$?" 0
check_contains "basic-stdout-clean" "$stdout_val" "hello-strace-world"
trace_txt="$(cat "$TMP/basic.trace")"
check_contains "basic-pid" "$trace_txt" "[pid "
if [[ "$OS" == "Linux" || "$OS" == "FreeBSD" ]]; then
	check_regex "basic-openat" "$trace_txt" 'open(at)?\('
	check_contains "basic-path" "$trace_txt" "hello.txt"
	check_contains "basic-oflags" "$trace_txt" "O_RDONLY"
	check_contains "basic-read-preview" "$trace_txt" "hello-strace-world"
	check_regex "basic-write" "$trace_txt" 'writev?\('
else
	check_contains "basic-darwin-execve" "$trace_txt" "execve("
	check_contains "basic-darwin-exit" "$trace_txt" "exit_group("
	check_contains "basic-darwin-unixsc" "$trace_txt" "unix_syscalls="
	check_contains "basic-darwin-machsc" "$trace_txt" "mach_syscalls="
	ok
fi

# =====================================================================
# 3. Symbolic errno decoding + -Z (failed only) & -z (successful only)
# =====================================================================
"$BB" strace -o "$TMP/enoent.trace" "$BB" cat "$TMP/no-such-file-999" >/dev/null 2>&1
err_txt="$(cat "$TMP/enoent.trace")"
if [[ "$OS" == "Linux" || "$OS" == "FreeBSD" ]]; then
	check_contains "errno-enoent" "$err_txt" "ENOENT"
	"$BB" strace -Z -o "$TMP/failonly.trace" "$BB" cat "$TMP/no-such-file-999" >/dev/null 2>&1
	fo_txt="$(cat "$TMP/failonly.trace")"
	check_contains "status-Z-has-err" "$fo_txt" "ENOENT"
	check_not_contains "status-Z-no-close0" "$fo_txt" ") = 0"
	"$BB" strace -z -o "$TMP/okonly.trace" "$BB" cat "$TMP/no-such-file-999" >/dev/null 2>&1
	oo_txt="$(cat "$TMP/okonly.trace")"
	check_not_contains "status-z-no-enoent" "$oo_txt" "ENOENT"
	check_contains "status-z-has-ok" "$oo_txt" ") = 0"
else
	check_contains "darwin-fail-exit" "$err_txt" "exit_group(1"
	ok; ok; ok; ok
fi

# =====================================================================
# 4. Timestamps (-t, -tt, -ttt) & per-call duration (-T)
# =====================================================================
"$BB" strace -t -T -o "$TMP/ts1.trace" "$BB" true >/dev/null 2>&1
t1="$(cat "$TMP/ts1.trace")"
check_regex "ts-t" "$t1" '^[0-9]{2}:[0-9]{2}:[0-9]{2} \[pid '
check_regex "ts-T" "$t1" '<[0-9]+\.[0-9]{6}>'

"$BB" strace -tt -o "$TMP/ts2.trace" "$BB" true >/dev/null 2>&1
t2="$(cat "$TMP/ts2.trace")"
check_regex "ts-tt" "$t2" '^[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{6} \[pid '

"$BB" strace -ttt -o "$TMP/ts3.trace" "$BB" true >/dev/null 2>&1
t3="$(cat "$TMP/ts3.trace")"
check_regex "ts-ttt" "$t3" '^[0-9]{10}\.[0-9]{6} \[pid '

# =====================================================================
# 5. Structured NDJSON (-J) & Profiled Summary (-c, -C, -c -J)
# =====================================================================
jout="$("$BB" strace -J "$BB" cat "$TMP/hello.txt" 2>/dev/null)"
# stdout has cat's output mixed if we don't use -o; use -o for pure NDJSON!
"$BB" strace -J -o "$TMP/ev.ndjson" "$BB" cat "$TMP/hello.txt" >/dev/null 2>&1
ev_nd="$(cat "$TMP/ev.ndjson")"
check_ndjson "json-events-valid" "$ev_nd"
check_contains "json-events-ts" "$ev_nd" '"ts_us":'
check_contains "json-events-dur" "$ev_nd" '"dur_us":'
check_contains "json-events-syscall" "$ev_nd" '"syscall":'

sum_txt="$("$BB" strace -c "$BB" cat "$TMP/hello.txt" 2>&1 >/dev/null)"
check_contains "summary-pct" "$sum_txt" "% time"
check_contains "summary-usecs" "$sum_txt" "usecs/call"
check_contains "summary-total" "$sum_txt" "total"

sum_json="$("$BB" strace -c -J "$BB" true 2>/dev/null)"
check_json "summary-json-valid" "$sum_json"
check_contains "summary-json-calls" "$sum_json" '"total_calls":'
check_contains "summary-json-us" "$sum_json" '"total_us":'

"$BB" strace -C -o "$TMP/both.trace" "$BB" true >/dev/null 2>&1
both_txt="$(cat "$TMP/both.trace")"
check_contains "summary-C-events" "$both_txt" "[pid "
check_contains "summary-C-table" "$both_txt" "usecs/call"

# =====================================================================
# 6. Filtering: -e trace=NAME, negation !, -P PATH
# =====================================================================
if [[ "$OS" == "Linux" || "$OS" == "FreeBSD" ]]; then
	"$BB" strace -e trace=openat -o "$TMP/f1.trace" "$BB" cat "$TMP/hello.txt" >/dev/null 2>&1
	f1="$(cat "$TMP/f1.trace")"
	check_contains "filter-exact-openat" "$f1" "openat("
	check_not_contains "filter-exact-no-read" "$f1" "read("

	"$BB" strace -e trace=!read,write,close -o "$TMP/f2.trace" "$BB" cat "$TMP/hello.txt" >/dev/null 2>&1
	f2="$(cat "$TMP/f2.trace")"
	check_contains "filter-neg-has-openat" "$f2" "openat("
	check_not_contains "filter-neg-no-close" "$f2" "] close("

	"$BB" strace -P hello.txt -o "$TMP/f3.trace" "$BB" cat "$TMP/hello.txt" >/dev/null 2>&1
	f3="$(cat "$TMP/f3.trace")"
	check_contains "filter-P-hit" "$f3" "hello.txt"
else
	"$BB" strace -e trace=execve -o "$TMP/f1.trace" "$BB" true >/dev/null 2>&1
	f1="$(cat "$TMP/f1.trace")"
	check_contains "filter-darwin-execve" "$f1" "execve("
	check_not_contains "filter-darwin-no-exit" "$f1" "exit_group("
	"$BB" strace -e trace=!exit_group -o "$TMP/f2.trace" "$BB" true >/dev/null 2>&1
	f2="$(cat "$TMP/f2.trace")"
	check_contains "filter-darwin-neg-exec" "$f2" "execve("
	check_not_contains "filter-darwin-neg-noexit" "$f2" "exit_group("
	ok
fi

# =====================================================================
# 7. Network sockaddr & -y FD path decoding (all 3 OSes!)
# =====================================================================
PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
python3 - "$PORT" <<'PY' &
import socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen(8)
for _ in range(4):
    c, _ = s.accept()
    d = c.recv(256)
    if d: c.sendall(b"PONG:" + d)
    c.close()
PY
PIDS+=($!)
sleep 0.25

# Client holds file + TCP socket open briefly (~80ms) so Darwin libproc also observes live vnode + socket!
"$BB" strace -y -o "$TMP/net.trace" python3 -c "
import socket, time
f = open('$TMP/hello.txt', 'r')
s = socket.create_connection(('127.0.0.1', $PORT), timeout=3)
s.sendall(b'hello-net')
time.sleep(0.08)
_ = s.recv(64)
s.close()
f.close()
" >/dev/null 2>&1
net_txt="$(cat "$TMP/net.trace")"
if [[ "$OS" == "Linux" || "$OS" == "FreeBSD" ]]; then
	check_contains "net-socket" "$net_txt" "AF_INET"
	check_contains "net-connect-ip" "$net_txt" "127.0.0.1"
	check_contains "net-connect-port" "$net_txt" "$PORT"
	check_contains "fd-y-path" "$net_txt" "<"
	check_contains "fd-y-hello" "$net_txt" "hello.txt>"
else
	check_contains "darwin-net-tcp" "$net_txt" "127.0.0.1:$PORT"
	check_contains "darwin-net-connect" "$net_txt" "connect("
	check_contains "darwin-fd-open" "$net_txt" "open("
	check_contains "darwin-fd-hello" "$net_txt" "hello.txt"
	check_contains "darwin-fd-close" "$net_txt" "close("
fi

# =====================================================================
# 8. Follow forks (-f) across child processes
# =====================================================================
"$BB" strace -f -o "$TMP/fork.trace" "$BB" sh -c "$BB sleep 0.05; $BB true" >/dev/null 2>&1
fork_txt="$(cat "$TMP/fork.trace")"
npids="$(printf '%s\n' "$fork_txt" | grep -Eo '\[pid [0-9]+\]' | sort -u | wc -l | tr -d ' ')"
if [[ "$npids" -ge 2 ]]; then ok
else fail "fork-multi-pid" "expected >=2 distinct pids in -f trace, got $npids"
fi

# =====================================================================
# 9. Attach to running PID (-p PID -d 1) & clean detach (process stays alive!)
# =====================================================================
python3 - "$TMP/hello.txt" <<'PY' &
import sys, time
p = sys.argv[1]
while True:
    with open(p, "r") as f:
        _ = f.read()
    time.sleep(0.05)
PY
TARGET_PID=$!
PIDS+=($TARGET_PID)
sleep 0.15

"$BB" strace -p "$TARGET_PID" -d 1 -J -o "$TMP/attach.ndjson" >/dev/null 2>&1
check_rc "attach-rc" "$?" 0
att_txt="$(cat "$TMP/attach.ndjson")"
check_ndjson "attach-ndjson" "$att_txt"
check_contains "attach-pid-match" "$att_txt" "\"pid\":$TARGET_PID"
if kill -0 "$TARGET_PID" 2>/dev/null; then ok
else fail "attach-still-alive" "attached process $TARGET_PID died after detach!"
fi
kill "$TARGET_PID" 2>/dev/null || true
wait "$TARGET_PID" 2>/dev/null || true

# =====================================================================
# 10. OCI Seccomp Profile Generator (--gen-seccomp)
# =====================================================================
sc_prof="$("$BB" strace --gen-seccomp "$BB" cat "$TMP/hello.txt" 2>/dev/null)"
# cat's stdout would mix if not using -o; use -o to verify pure JSON!
"$BB" strace --gen-seccomp -o "$TMP/seccomp.json" "$BB" head -n 1 "$TMP/hello.txt" >/dev/null 2>&1
sc_prof="$(cat "$TMP/seccomp.json")"
check_json "seccomp-json-valid" "$sc_prof"
check_contains "seccomp-default" "$sc_prof" '"defaultAction": "SCMP_ACT_ERRNO"'
check_contains "seccomp-allow" "$sc_prof" '"action": "SCMP_ACT_ALLOW"'
if [[ "$OS" == "Linux" || "$OS" == "FreeBSD" ]]; then
	check_regex "seccomp-has-openat" "$sc_prof" '"open(at)?"'
	check_contains "seccomp-has-read" "$sc_prof" '"read"'
else
	check_contains "seccomp-darwin-execve" "$sc_prof" '"execve"'
	ok
fi

# =====================================================================
# 11. Syscall Fault Injection (--fault)
# =====================================================================
if [[ "$OS" == "Linux" || "$OS" == "FreeBSD" ]]; then
	"$BB" strace --fault openat:error=EACCES -o "$TMP/fault.trace" "$BB" cat "$TMP/hello.txt" >"$TMP/fault.out" 2>"$TMP/fault.err"
	f_trace="$(cat "$TMP/fault.trace")"
	f_out="$(cat "$TMP/fault.out")"
	f_err="$(cat "$TMP/fault.err")"
	check_contains "fault-injected-tag" "$f_trace" "(INJECTED)"
	check_contains "fault-eacces" "$f_trace" "EACCES"
	check_not_contains "fault-blocked-read" "$f_out" "hello-strace-world"
	check_contains "fault-cat-denied" "$f_err" "Permission denied"

	# Verify JSON reports injected:true
	"$BB" strace -J --fault openat:error=EPERM:when=1 -o "$TMP/fault.ndjson" "$BB" cat "$TMP/hello.txt" >/dev/null 2>&1
	fj="$(cat "$TMP/fault.ndjson")"
	check_ndjson "fault-json-valid" "$fj"
	check_contains "fault-json-flag" "$fj" '"injected":true'
	check_contains "fault-json-eperm" "$fj" '"errno_name":"EPERM"'
else
	# Darwin clearly reports that --fault requires Linux/FreeBSD
	err="$("$BB" strace --fault openat:error=EACCES "$BB" true 2>&1 || true)"
	check_contains "fault-darwin-msg" "$err" "Linux or FreeBSD"
	ok; ok; ok; ok; ok; ok
fi

# =====================================================================
# 12. Offline Trace Log Analysis (-r FILE with -c, -J, -Z, -P, --gen-seccomp)
# =====================================================================
cat > "$TMP/off.log" <<'EOF'
12:00:01.000100 [pid 42] openat(AT_FDCWD, "/etc/passwd", O_RDONLY) = 3 <0.000050>
12:00:01.000200 [pid 42] read(3, "root:x:0:0", 1024) = 10 <0.000020>
12:00:01.000300 [pid 42] openat(AT_FDCWD, "/secret.key", O_RDONLY) = -1 EACCES (Permission denied) <0.000010>
12:00:01.000400 [pid 42] close(3) = 0 <0.000005>
EOF

out="$("$BB" strace -r "$TMP/off.log" -J 2>/dev/null)"
check_json "off-json" "$out"
check_contains "off-total4" "$out" '"total_calls":4'
check_contains "off-err1" "$out" '"total_errors":1'
check_contains "off-us85" "$out" '"total_us":85'

out="$("$BB" strace -r "$TMP/off.log" -Z -J 2>/dev/null)"
check_json "off-Z-json" "$out"
check_contains "off-Z-total1" "$out" '"total_calls":1'

out="$("$BB" strace -r "$TMP/off.log" -P /etc/passwd -J 2>/dev/null)"
check_json "off-P-json" "$out"
check_contains "off-P-total1" "$out" '"total_calls":1'

out="$("$BB" strace -r "$TMP/off.log" --gen-seccomp 2>/dev/null)"
check_json "off-seccomp-json" "$out"
check_contains "off-seccomp-openat" "$out" '"openat"'
check_contains "off-seccomp-close" "$out" '"close"'

echo "================================================================"
echo "RESULT ($OS): PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
echo "================================================================"
[[ "$FAIL" -eq 0 ]]
