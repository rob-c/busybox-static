#!/bin/bash
# Does `busybox rg` / `busybox fd` match upstream on the workloads an agent
# actually runs? Prints the p50 of N runs per case and fails when the busybox
# p50 exceeds the upstream p50 by more than the case's budget (acceptance gate
# 2 of RG-FD-TAKEOVER-PLAN.md).
#
#   ./scripts/bench-rg-fd.sh                  # this machine's dist, 20 runs
#   RUNS=50 BB=dist/linux-amd64/bin/busybox ./scripts/bench-rg-fd.sh
#   ./scripts/bench-rg-fd.sh --rg PATH --fd PATH
#
# The plan's absolute targets (cold 1-file launch <= 3.8 ms, 20 MB literal
# <= 5.8 ms, 20 MB -i <= 8.0 ms, 20 MB anchored regex <= 6.3 ms, 3,088-file
# src/ search <= 38 ms, fd 3,088-file walk <= 11 ms) were measured on one Mac.
# The gate here is the ratio against the upstream binary on the same machine,
# which is what survives a change of hardware.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "$(uname -sm)" in
"Darwin arm64") DEF_TARGET=darwin-arm64 ;;
"Darwin x86_64") DEF_TARGET=darwin-amd64 ;;
*) DEF_TARGET=linux-amd64 ;;
esac
BB="${BB:-$ROOT/dist/$DEF_TARGET/bin/busybox}"
RUNS="${RUNS:-20}"
UP_RG="$(command -v rg || true)"
UP_FD="$(command -v fd || true)"

while [ $# -gt 0 ]; do
	case "$1" in
	--rg) UP_RG="$2"; shift 2 ;;
	--fd) UP_FD="$2"; shift 2 ;;
	--bb) BB="$2"; shift 2 ;;
	--runs) RUNS="$2"; shift 2 ;;
	-h | --help) sed -n '2,20p' "$0"; exit 0 ;;
	*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done

case "$BB" in /*) ;; *) BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")" ;; esac
[ -x "$BB" ] || { echo "no busybox at $BB" >&2; exit 2; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

# ---------------------------------------------------------------- fixtures
# one 12 MB text file, one 3,000-file source tree
{
	i=0
	while [ $i -lt 200000 ]; do
		printf 'the quick brown fox jumps over the lazy dog %d\n' $((i % 5000))
		i=$((i + 1))
	done
} >"$T/big.txt"
printf 'fn main() { println!("hello world"); }\n' >"$T/one.txt"

i=0
while [ $i -lt 3000 ]; do
	d="$T/src/mod$((i % 30))"
	mkdir -p "$d"
	printf 'int f%d(void) { return %d; }\n' "$i" "$i" >"$d/f$i.c"
	i=$((i + 1))
done

# ------------------------------------------------------------------ timing
# perl is on every macOS and nearly every Linux; fall back to /usr/bin/time.
if command -v perl >/dev/null 2>&1; then
	bench_once() {
		perl -MTime::HiRes=time -e '
			my $t = time;
			system(@ARGV);
			printf "%.6f\n", (time - $t) * 1000;
		' -- "$@" 2>/dev/null
	}
else
	bench_once() {
		/usr/bin/time -p "$@" 2>&1 >/dev/null | awk '/^real/ { printf "%.2f\n", $2 * 1000 }'
	}
fi

p50() {
	local i
	for i in $(seq "$RUNS"); do
		bench_once "$@"
	done | sort -n | awk '{ a[NR] = $1 } END { if (NR) printf "%.2f", a[int((NR + 1) / 2)] }'
}

pass=0
fail=0

# row LABEL MAX_RATIO APPLET ARGS...: APPLE is rg or fd, which is both the
# busybox applet name and the upstream binary to compare against.
row() {
	local label="$1" budget="$2" applet="$3"
	local up
	shift 3
	if [ "$applet" = rg ]; then up="$UP_RG"; else up="$UP_FD"; fi
	local b u verdict
	[ "${BENCH_DEBUG:-0}" = 1 ] && echo "DEBUG: $BB $applet $*"
	b="$(p50 "$BB" "$applet" "$@" 2>/dev/null)"
	u="$(p50 "$up" "$@" 2>/dev/null)"
	printf '%-32s busybox %8s ms   upstream %8s ms   budget %sx\n' \
		"$label" "${b:-n/a}" "${u:-n/a}" "$budget"
	if [ -z "$b" ] || [ -z "$u" ]; then
		fail=$((fail + 1))
		return
	fi
	verdict="$(awk -v b="$b" -v u="$u" -v r="$budget" 'BEGIN { print (b <= u * r) ? 1 : 0 }')"
	if [ "$verdict" = 1 ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		awk -v b="$b" -v u="$u" -v r="$budget" 'BEGIN {
			printf "  over budget: %.2fx upstream (max %.2fx)\n", b / u, r
		}'
	fi
}

cd "$T" || exit 2
echo "busybox: $BB"
echo "runs:    $RUNS per case (p50 wall clock)"
echo

if [ -n "$UP_RG" ]; then
	row "rg cold launch (1 file)" 2.0 rg --no-config -q hello one.txt
	# patterns that never match, so the whole file is scanned and the number
	# is throughput rather than time-to-first-hit
	row "rg $(( $(wc -c <big.txt) / 1000000 )) MB literal" 2.0 rg --no-config -q xylophone big.txt
	row "rg $(( $(wc -c <big.txt) / 1000000 )) MB -i" 2.0 rg --no-config -q -i XYLOPHONE big.txt
	row "rg $(( $(wc -c <big.txt) / 1000000 )) MB anchored regex" 2.0 rg --no-config -q '^the .* dog 99999$' big.txt
	row "rg 3000-file walk" 2.5 rg --no-config -q 'return 2999' src
else
	echo "upstream rg not on PATH: rg cases skipped"
fi

if [ -n "$UP_FD" ]; then
	row "fd 3000-file walk" 2.5 fd --color=never -j1 -q '' src
	row "fd -e c filter" 2.5 fd --color=never -j1 -q -e c f src
else
	echo "upstream fd not on PATH: fd cases skipped"
fi

echo
if [ "$fail" -ne 0 ]; then
	echo "FAIL: $fail of $((pass + fail)) case(s) over budget"
	exit 1
fi
echo "OK: $pass case(s) within budget of the upstream binaries"
