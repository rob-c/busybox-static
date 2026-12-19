#!/bin/bash
# Relay throughput, relay-isolated. A fast C source streams N MiB of zeros
# through a TCP relay into a fast C sink that times first-byte-to-EOF and
# reports MB/s. Because the source and sink saturate loopback (multi-GB/s),
# the *relay* is the bottleneck, so this measures the relay and nothing else.
#
#   ./scripts/bench-net-throughput.sh [busybox] [--mb N] [--runs N] [--only relay|download]
#
# Relays compared, best MB/s over RUNS:
#   direct (no relay)        loopback ceiling (source -> sink)
#   busybox proxy (fork)     one child per connection (default mode)
#   busybox proxy -s         serial, in-process
#   C read/write relay       hand-tuned 256 KiB read/write loop  (the bar on
#                            Darwin; uses zero-copy splice() on Linux)
#   socat                    best-in-class userspace relay, if installed
#
# Downloads compared (section "download"), best MB/s over RUNS, each run's
# file size checked -- a short file is a failure, not a fast run:
#   busybox curl -o / wget -O   from a fast C HTTP server (netbench http)
#   system curl -o              the bar
#
# The helper is scripts/netbench.c, compiled to build/netbench on first run.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
uname_s="$(uname -s)"; uname_m="$(uname -m)"
case "$uname_s" in Darwin) os=darwin;; Linux) os=linux;; *) os=linux;; esac
case "$uname_m" in arm64|aarch64) arch=arm64;; x86_64|amd64) arch=x86_64;; *) arch="$uname_m";; esac
DEF="$ROOT/dist/$os-$arch/bin/busybox"
[ -x "$DEF" ] || DEF="$ROOT/build/$os-$arch/busybox"

BB="$DEF"; MB=1024; RUNS=5; ONLY=""
while [ $# -gt 0 ]; do
	case "$1" in
	--mb) MB="${2:-1024}"; shift 2 ;;
	--mb=*) MB="${1#*=}"; shift ;;
	--runs) RUNS="${2:-5}"; shift 2 ;;
	--runs=*) RUNS="${1#*=}"; shift ;;
	--only) ONLY="${2:-}"; shift 2 ;;
	--only=*) ONLY="${1#*=}"; shift ;;
	-*) echo "unknown option: $1" >&2; exit 2 ;;
	*) BB="$1"; shift ;;
	esac
done
[ -x "$BB" ] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# NETBENCH=/path uses a prebuilt helper (e.g. one cross-built for a container:
#   zig cc -target aarch64-linux-musl -O2 -o build/netbench-linux-arm64 scripts/netbench.c)
NB="${NETBENCH:-$ROOT/build/netbench}"
SRC="$ROOT/scripts/netbench.c"
if [ -z "${NETBENCH:-}" ] && { [ ! -x "$NB" ] || [ "$SRC" -nt "$NB" ]; }; then
	mkdir -p "$ROOT/build"
	CC="${CC:-cc}"
	"$CC" -O2 -o "$NB" "$SRC" || { echo "failed to build $NB" >&2; exit 2; }
fi
[ -x "$NB" ] || { echo "missing netbench helper: $NB" >&2; exit 2; }

SINK=19201
PIDS=""
cleanup(){ for p in $PIDS; do kill "$p" 2>/dev/null; done; }
trap cleanup EXIT

# one measured transfer into port $1 -> prints the sink's MB/s
one(){
	local port="$1" log; log="$(mktemp)"
	"$NB" sink "$SINK" 2>"$log" & local sp=$!
	sleep 0.15
	"$NB" source 127.0.0.1 "$port" "$MB"
	wait "$sp" 2>/dev/null
	cat "$log"; rm -f "$log"
}
better(){ awk -v a="$1" -v b="$2" 'BEGIN{exit !(a+0>b+0)}'; }

# best of RUNS pushing into a long-lived relay on $1 (busybox proxy forks/serves
# repeatedly, so one instance survives all runs)
best_persistent(){ local port="$1" best=0 v; for _ in $(seq 1 "$RUNS"); do v="$(one "$port")"; better "$v" "$best" && best="$v"; done; echo "${best:-0}"; }

# best of RUNS for a one-shot relay command that handles a single connection
# then exits (our C bar); restart it each run
best_oneshot(){
	local port="$1"; shift
	local best=0 v pid
	for _ in $(seq 1 "$RUNS"); do
		"$@" >/dev/null 2>/dev/null & pid=$!
		sleep 0.2
		v="$(one "$port")"
		kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
		better "$v" "$best" && best="$v"
	done
	echo "${best:-0}"
}

row(){ printf '%-26s %s\n' "$1" "$2"; }

want(){ [ -z "$ONLY" ] || [ "$ONLY" = "$1" ]; }

if want relay; then
row "relay" "${MB} MiB x ${RUNS} runs, best MB/s (loopback, relay-isolated)"
row "direct (no relay)" "$(best_persistent "$SINK")"

"$BB" proxy 127.0.0.1:19202 127.0.0.1:$SINK >/dev/null 2>/dev/null & P=$!; PIDS="$PIDS $P"; sleep 0.3
row "busybox proxy (fork)" "$(best_persistent 19202)"; kill "$P" 2>/dev/null; wait "$P" 2>/dev/null

"$BB" proxy -s 127.0.0.1:19203 127.0.0.1:$SINK >/dev/null 2>/dev/null & P=$!; PIDS="$PIDS $P"; sleep 0.3
row "busybox proxy -s" "$(best_persistent 19203)"; kill "$P" 2>/dev/null; wait "$P" 2>/dev/null

row "C read/write relay (bar)" "$(best_oneshot 19204 "$NB" relay 19204 127.0.0.1 "$SINK")"

if command -v socat >/dev/null 2>&1; then
	socat TCP-LISTEN:19205,reuseaddr,fork TCP:127.0.0.1:$SINK >/dev/null 2>/dev/null & P=$!; PIDS="$PIDS $P"; sleep 0.3
	row "socat" "$(best_persistent 19205)"; kill "$P" 2>/dev/null; wait "$P" 2>/dev/null
else
	row "socat" "SKIP (not installed)"
fi
fi

if want download; then
	now(){ perl -MTime::HiRes=time -e 'printf "%.6f\n", time' 2>/dev/null || python3 -c 'import time;print("%.6f"%time.time())'; }
	fsize(){ stat -c %s "$1" 2>/dev/null || stat -f %z "$1" 2>/dev/null || echo 0; }
	DL="$(mktemp -d)"; F="$DL/body"
	# serves MB MiB of zeros per request, for up to 4*RUNS+8 requests
	"$NB" http 19206 "$MB" $((RUNS * 4 + 8)) >/dev/null 2>/dev/null & P=$!; PIDS="$PIDS $P"; sleep 0.3
	U="http://127.0.0.1:19206/"
	# best of RUNS for "$@" writing the body to $F; BAD unless every run is whole
	best_dl(){
		local best=0 t0 t1 v sz
		for _ in $(seq 1 "$RUNS"); do
			rm -f "$F"; t0="$(now)"
			"$@" >/dev/null 2>/dev/null || { echo "BAD (exit $?)"; return; }
			t1="$(now)"; sz="$(fsize "$F")"
			[ "$sz" = $((MB * 1048576)) ] || { echo "BAD (got $sz bytes)"; return; }
			v="$(awk -v n="$sz" -v a="$t0" -v b="$t1" 'BEGIN{printf "%.0f", n/1e6/(b-a)}')"
			better "$v" "$best" && best="$v"
		done
		echo "$best"
	}
	row "download" "${MB} MiB x ${RUNS} runs, best MB/s (HTTP over loopback, to a file)"
	row "busybox curl -o" "$(best_dl "$BB" curl -s -o "$F" "$U")"
	row "busybox wget -O" "$(best_dl "$BB" wget -q -O "$F" "$U")"
	SYS_CURL=""
	for c in /usr/bin/curl /usr/local/bin/curl /opt/homebrew/bin/curl; do [ -x "$c" ] && { SYS_CURL="$c"; break; }; done
	if [ -n "$SYS_CURL" ]; then
		row "system curl -o (bar)" "$(best_dl "$SYS_CURL" -s -o "$F" "$U")"
	else
		row "system curl -o (bar)" "SKIP (not installed)"
	fi
	kill "$P" 2>/dev/null; wait "$P" 2>/dev/null; rm -rf "$DL"
fi
echo "binary: $BB  ($os-$arch)"
