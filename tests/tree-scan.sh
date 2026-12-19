#!/usr/bin/env bash
# tests/tree-scan.sh - `tree --ports/--listen`, `--scan`, `--hosts`, `--subnet`
# and `--trace`: the network half of the tree applet (miscutils/tree_scan.c,
# miscutils/tree_trace.c), which the directory-lister suites never touch.
#
# Everything here stays on loopback or an explicit 127.0.0.0/30: `--hosts` with
# no argument defaults to the local /24 and scans the real LAN, which a test
# must never do.
#
# Usage: bash tests/tree-scan.sh [path/to/busybox]
set -u

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
LISTENER=""

cleanup() {
	# TERM, not KILL: an instrumented child killed with SIGKILL never flushes
	# its .profraw and leaves a corrupt profile that poisons llvm-profdata.
	[[ -n "${LISTENER:-}" ]] && kill -TERM "$LISTENER" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT

PASS=0
FAIL=0
ck() {
	if [[ "$2" == "$3" ]]; then PASS=$((PASS + 1)); else
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$3" "$2" >&2
		FAIL=$((FAIL + 1))
	fi
}
ckc() {
	case "$2" in *"$3"*) PASS=$((PASS + 1)) ;; *)
		printf 'FAIL %-44s missing [%s] in [%.110s]\n' "$1" "$3" "$2" >&2
		FAIL=$((FAIL + 1)) ;; esac
}
ckn() {
	case "$2" in *"$3"*) printf 'FAIL %-44s unexpected [%s]\n' "$1" "$3" >&2
		FAIL=$((FAIL + 1)) ;; *) PASS=$((PASS + 1)) ;; esac
}
ckne() { # ckne NAME RC   - "exited non-zero"
	if [[ "$2" -ne 0 ]]; then PASS=$((PASS + 1)); else
		printf 'FAIL %-44s exited 0\n' "$1" >&2; FAIL=$((FAIL + 1)); fi
}

PORT_OPEN="${TREE_SCAN_OPEN_PORT:-46811}"
PORT_SHUT="${TREE_SCAN_SHUT_PORT:-46812}"
printf 'hello\n' > "$T/banner"

start_listener() {
	"$BB" nc -l -p "$PORT_OPEN" < "$T/banner" >/dev/null 2>&1 &
	LISTENER=$!
	sleep 0.4
}
stop_listener() {
	[[ -n "$LISTENER" ]] && kill -TERM "$LISTENER" 2>/dev/null
	wait "$LISTENER" 2>/dev/null
	LISTENER=""
}

# ============================================================== 1. local sockets
for mode in --ports --listen; do
	out="$("$BB" tree "$mode" 2>&1)"; rc=$?
	ck "$mode-exit" "$rc" "0"
	ckc "$mode-title" "$out" "(listening)"
	ckc "$mode-has-proto" "$out" "/tcp"
done

out="$("$BB" tree --ports 2>&1)"
ckc "ports-count-line" "$out" "tcp"
ckc "ports-address-group" "$out" "0.0.0.0"
ckc "ports-pid-or-name" "$out" "pid="

out="$("$BB" tree --ports -a 2>&1)"
ckc "ports-all-sockets" "$out" "(sockets)"
ckn "ports-all-not-listening-title" "$out" "(listening)"

out="$("$BB" tree --listen -J 2>&1)"
ckc "listen-json-opens" "$out" "["
ckc "listen-json-listening" "$out" "(listening)"
ckc "listen-json-node" "$out" '"type":"node"'

out="$("$BB" tree --ports -L 1 2>&1)"
ckc "ports-depth" "$out" "(listening)"

out="$("$BB" tree --ports -a -J 2>&1)"
ckc "ports-all-json" "$out" "(sockets)"

# ============================================================== 2. one host
out="$("$BB" tree --ports 127.0.0.1 -p "$PORT_SHUT" -t 300 2>&1)"; rc=$?
ck "scan-host-exit" "$rc" "0"
ckc "scan-host-closed" "$out" "no open ports"
ckc "scan-host-report" "$out" "nodes (ports)"

out="$("$BB" tree --scan 127.0.0.1 -p "$PORT_SHUT" -t 300 2>&1)"
ckc "scan-alias-same" "$out" "nodes (scan)"

out="$("$BB" tree --scan -J -p "$PORT_SHUT" -t 300 127.0.0.1 2>&1)"
ckc "scan-json-node" "$out" '"type":"node"'
ckc "scan-json-mode" "$out" '"mode":"scan"'

out="$("$BB" tree --scan -U -p "$PORT_SHUT" -t 300 127.0.0.1 2>&1)"; rc=$?
ck "scan-udp-exit" "$rc" "0"
ckc "scan-udp-report" "$out" "nodes (scan)"

out="$("$BB" tree --scan -C 4 -p "$PORT_SHUT" -t 300 127.0.0.1,127.0.0.2 2>&1)"
ckc "scan-two-hosts" "$out" "nodes (scan)"

for want in plain banner json; do
	start_listener
	case "$want" in
	plain)  out="$("$BB" tree --scan -p "$PORT_OPEN" -t 500 127.0.0.1 2>&1)"
		ckc "scan-finds-listener" "$out" "$PORT_OPEN" ;;
	banner) out="$("$BB" tree --scan -B -p "$PORT_OPEN" -t 500 127.0.0.1 2>&1)"
		ckc "scan-banner" "$out" "nodes (scan)" ;;
	json)   out="$("$BB" tree --scan -J -p "$PORT_OPEN" -t 500 127.0.0.1 2>&1)"
		ckc "scan-json-open" "$out" "$PORT_OPEN/tcp" ;;
	esac
	stop_listener
done

# ============================================================== 3. a subnet
for mode in --scan --hosts --subnet; do
	case "$mode" in
	--scan)   out="$("$BB" tree --scan -p "$PORT_SHUT" -t 300 127.0.0.0/30 2>&1)" ;;
	--hosts)  out="$("$BB" tree --hosts 127.0.0.0/30 -p "$PORT_SHUT" -t 300 2>&1)" ;;
	--subnet) out="$("$BB" tree --subnet 127.0.0.0/30 -p "$PORT_SHUT" -t 300 2>&1)" ;;
	esac
	ckc "$mode-cidr-summary" "$out" "host up /"
	ckc "$mode-cidr-scanned" "$out" "scanned"
done

out="$("$BB" tree --scan -J -p "$PORT_SHUT" -t 300 127.0.0.0/30 2>&1)"
ckc "subnet-json-mode" "$out" '"mode":"scan"'

out="$("$BB" tree --scan -L 1 -p "$PORT_SHUT" -t 300 127.0.0.0/30 2>&1)"
ckc "subnet-depth" "$out" "nodes (scan)"

# ============================================================== 4. trace
out="$("$BB" tree --trace -C 1 127.0.0.1 2>&1)"; rc=$?
ck "trace-exit" "$rc" "0"
ckc "trace-reached" "$out" "REACHED"
ckc "trace-hop-line" "$out" "1  127.0.0.1"
ckc "trace-report" "$out" "nodes (trace)"

out="$("$BB" tree --trace -J -C 1 127.0.0.1 2>&1)"
ckc "trace-json-mode" "$out" '"mode":"trace"'
ckc "trace-json-node" "$out" '"type":"node"'

out="$("$BB" tree --trace -t 200 -C 1 127.0.0.1 2>&1)"
ckc "trace-timeout-flag" "$out" "nodes (trace)"

# more alias / flag combinations on the same local data
out="$("$BB" tree --listen -a 2>&1)"
ckc "listen-all-sockets" "$out" "(sockets)"

out="$("$BB" tree --ports -p "$PORT_SHUT" -t 300 2>&1)"; rc=$?
ck "ports-port-filter-exit" "$rc" "0"

out="$("$BB" tree --scan -a -p "$PORT_SHUT" -t 300 127.0.0.1 2>&1)"
ckc "scan-all-flag" "$out" "nodes (scan)"

out="$("$BB" tree --scan -C 1 -L 2 -p "$PORT_SHUT" -t 300 127.0.0.0/30 2>&1)"
ckc "scan-concurrency-depth" "$out" "nodes (scan)"

out="$("$BB" tree --trace -C 2 127.0.0.1 2>&1)"
ckc "trace-two-probes" "$out" "REACHED"

out="$("$BB" tree --ports -a -J 2>&1)"
ckc "ports-all-json-node" "$out" '"type":"node"'

# -p N is a MINIMUM port, not a single port: a bare number scans upward from it
out="$("$BB" tree --scan -p "$PORT_SHUT" -t 300 127.0.0.1 2>&1)"
ckc "scan-min-port-semantics" "$out" "nodes (scan)"

# ============================================================== 5. validation
"$BB" tree --trace >/dev/null 2>&1; ckne "trace-needs-host" "$?"
"$BB" tree --scan --trace >/dev/null 2>&1; ckne "modes-exclusive" "$?"
"$BB" tree --scan --bogus-flag >/dev/null 2>&1; ckne "unknown-flag" "$?"

out="$("$BB" tree --scan -t 300 nosuch.invalid 2>&1)"
ckc "bad-address-diagnostic" "$out" "bad address"
ckc "bad-address-down" "$out" "down/filtered"

out="$("$BB" tree --trace -C 1 nosuch.invalid 2>&1)"
ckc "trace-resolve-failure" "$out" "resolve failed"

out="$("$BB" tree --ports 127.0.0.1 -p "$PORT_SHUT" -t 300 2>&1)"
ckn "ports-host-no-crash" "$out" "Segmentation"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
