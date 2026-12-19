#!/bin/bash
# sntp latency and accuracy against local fake servers, and (with --net)
# against the system's own NTP client on real servers ("the bar").
#
#   ./scripts/bench-ntp.sh [busybox] [--runs N] [--net]
#
# Sections (wall time of one whole invocation, min/p50/p95 in ms):
#   single     one local server
#   fanout     three local servers 80 ms away (a WAN-like RTT): asked one at a
#              time (what sntp used to do) vs all at once vs -1
#   dead       the same plus a server that never answers (-w 1 -r 2)
#   accuracy   a server whose clock is +250.000 ms ahead and that holds each
#              request 30 ms before answering: offset error and reported delay
#   net        (--net) busybox sntp vs /usr/bin/sntp (macOS), ntpdate -q or
#              chronyd -Q (Linux) on public servers: wall time and offset.
#              Sends real NTP queries, spaced 2 s apart per server.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
uname_s="$(uname -s)"; uname_m="$(uname -m)"
case "$uname_s" in Darwin) os=darwin;; *) os=linux;; esac
case "$uname_m" in arm64|aarch64) arch=arm64;; x86_64|amd64) arch=x86_64;; *) arch="$uname_m";; esac
BB="$ROOT/dist/$os-$arch/bin/busybox"
[ -x "$BB" ] || BB="$ROOT/build/$os-$arch/busybox"
RUNS=15; NET=0
while [ $# -gt 0 ]; do
	case "$1" in
	--runs) RUNS="${2:-15}"; shift 2 ;;
	--runs=*) RUNS="${1#*=}"; shift ;;
	--net) NET=1; shift ;;
	-*) echo "unknown option: $1" >&2; exit 2 ;;
	*) BB="$1"; shift ;;
	esac
done
[ -x "$BB" ] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PY="$(command -v python3)" || { echo "python3 required" >&2; exit 2; }
FAKE="$ROOT/scripts/fakentp.py"
DRIVER="$ROOT/build/bench-driver"
TMP="$(mktemp -d)"
PIDS=""
cleanup(){ for p in $PIDS; do kill "$p" 2>/dev/null; done; rm -rf "$TMP"; }
trap cleanup EXIT

# fake label [fakentp args] -> sets port in variable named by label
fake(){
	local name="$1"; shift
	"$PY" -I "$FAKE" "$TMP/$name.port" "$@" >/dev/null 2>/dev/null & PIDS="$PIDS $!"
	disown $! 2>/dev/null	# no "Terminated" notice when cleanup kills it
	local i=0
	while [ ! -s "$TMP/$name.port" ] && [ $i -lt 100 ]; do sleep 0.02; i=$((i+1)); done
	eval "$name=\$(cat \"\$TMP/$name.port\")"
}

# timeit label runs cmd... : min/p50/p95 wall ms of a whole invocation
timeit(){
	local label="$1" runs="$2"; shift 2
	local out
	if [ -x "$DRIVER" ]; then
		out="$("$DRIVER" --stdout /dev/null "$runs" 1 "$@" 2>/dev/null)"
	else
		out="$("$PY" -I - "$runs" "$@" <<'EOF'
import subprocess, sys, time
n = int(sys.argv[1]); cmd = sys.argv[2:]
subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
ts = []
for _ in range(n):
    t = time.monotonic(); subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    ts.append((time.monotonic() - t) * 1000)
ts.sort()
p = lambda q: ts[min(len(ts) - 1, int(q * len(ts)))]
print("min=%.3f p50=%.3f p95=%.3f" % (ts[0], p(0.5), p(0.95)))
EOF
)"
	fi
	local min p50 p95
	eval "$(echo "$out" | awk '{for(i=1;i<=NF;i++){if($i~/^min=/)m=substr($i,5);if($i~/^p50=/)a=substr($i,5);if($i~/^p95=/)b=substr($i,5)}} END{printf "min=%s p50=%s p95=%s",m,a,b}')"
	printf '%-34s %9s %9s %9s  (ms, n=%d)\n' "$label" "$min" "$p50" "$p95" "$runs"
}

# seq_ports: run one sntp per port in turn (what a one-at-a-time client does)
cat >"$TMP/seq.sh" <<'EOF'
#!/bin/sh
bb="$1"; shift; w="$1"; shift
for p in "$@"; do "$bb" sntp -q -w "$w" -r 2 -p "$p" 127.0.0.1 >/dev/null 2>&1; done
exit 0
EOF
chmod +x "$TMP/seq.sh"

printf '%-34s %9s %9s %9s\n' "case" "min" "p50" "p95"

echo; echo "## single: one local server"
fake P1
timeit "busybox sntp" "$RUNS" "$BB" sntp -q -p "$P1" 127.0.0.1

# Each fake server has its own port, named as HOST:PORT in one invocation.
L=127.0.0.1
echo; echo "## fanout: three servers, 80 ms RTT each"
fake F1 --delay 0.08; fake F2 --delay 0.08; fake F3 --delay 0.08
timeit "one at a time (old behaviour)" 5 "$TMP/seq.sh" "$BB" 1 "$F1" "$F2" "$F3"
timeit "all at once (sntp A B C)" 5 "$BB" sntp -q -w 1 "$L:$F1" "$L:$F2" "$L:$F3"
timeit "first answer (sntp -1 A B C)" 5 "$BB" sntp -1 -q -w 1 "$L:$F1" "$L:$F2" "$L:$F3"

echo; echo "## dead: one of the four never answers (-w 1 -r 2)"
fake FD --silent
timeit "one at a time (old behaviour)" 3 "$TMP/seq.sh" "$BB" 1 "$FD" "$F1" "$F2" "$F3"
timeit "all at once" 3 "$BB" sntp -q -w 1 -r 2 "$L:$FD" "$L:$F1" "$L:$F2" "$L:$F3"
timeit "first answer (-1)" 3 "$BB" sntp -1 -q -w 1 -r 2 "$L:$FD" "$L:$F1" "$L:$F2" "$L:$F3"

echo; echo "## accuracy: server +250.000 ms ahead, holds each request 30 ms"
fake PA --offset 0.25 --delay 0.03
"$BB" sntp -c 5 -p "$PA" 127.0.0.1 >"$TMP/acc.txt" 2>/dev/null
awk '/ sample /{for(i=1;i<=NF;i++){if($i~/^offset_ms=/)o=substr($i,11);if($i~/^delay_ms=/)d=substr($i,10)}  # whole fields, so rootdelay_ms cannot match
	e=o-250; if(e<0)e=-e; if(e>me)me=e; se+=e; sd+=d; n++}
	END{ if(n) printf "%-34s worst |err| %.3f ms, mean |err| %.3f ms, mean delay %.3f ms (n=%d)\n", "busybox sntp -c 5", me, se/n, sd/n, n; else print "busybox sntp -c 5: no samples" }' "$TMP/acc.txt"

if [ "$NET" = 1 ]; then
	echo; echo "## net: public servers (real NTP queries, spaced 2 s)"
	for host in time.apple.com time.cloudflare.com; do
		for i in 1 2 3; do
			t0=$("$PY" -I -c 'import time;print(time.monotonic())')
			line=$("$BB" sntp -w 1 -r 2 "$host" 2>/dev/null | grep ' sample ' | head -1)
			t1=$("$PY" -I -c 'import time;print(time.monotonic())')
			o=$(echo "$line" | sed -n 's/.* offset_ms=\([^ ]*\).*/\1/p')
			d=$(echo "$line" | sed -n 's/.* delay_ms=\([^ ]*\).*/\1/p')	# not rootdelay_ms
			# the bound on an NTP offset's error is half the round-trip delay
			e=$(awk -v d="${d:-0}" 'BEGIN{printf "%.3f", d/2}')
			printf '%-30s %8.1f ms  offset %10s ms  +/- %7s ms\n' "busybox sntp $host" \
				"$("$PY" -I -c "print(($t1-$t0)*1000)")" "${o:-FAIL}" "$e"
			sleep 2
			if [ -x /usr/bin/sntp ] && [ "$os" = darwin ]; then
				t0=$("$PY" -I -c 'import time;print(time.monotonic())')
				sl=$(/usr/bin/sntp "$host" 2>/dev/null | head -1)
				t1=$("$PY" -I -c 'import time;print(time.monotonic())')
				so=$(echo "$sl" | awk '{printf "%+.3f", $1*1000}')
				se=$(echo "$sl" | awk '{printf "%.3f", $3*1000}')
				printf '%-30s %8.1f ms  offset %10s ms  +/- %7s ms\n' "system sntp $host" \
					"$("$PY" -I -c "print(($t1-$t0)*1000)")" "${so:-FAIL}" "$se"
				sleep 2
			elif command -v ntpdate >/dev/null 2>&1; then
				t0=$("$PY" -I -c 'import time;print(time.monotonic())')
				so=$(ntpdate -q "$host" 2>/dev/null | awk '/offset/{for(i=1;i<=NF;i++)if($i=="offset"){print $(i+1);exit}}')
				t1=$("$PY" -I -c 'import time;print(time.monotonic())')
				printf '%-34s %8.1f ms  offset %s s\n' "ntpdate -q $host" "$("$PY" -I -c "print(($t1-$t0)*1000)")" "${so:-FAIL}"
				sleep 2
			fi
		done
	done
fi
echo; echo "binary: $BB  ($os-$arch)"
