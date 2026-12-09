#!/bin/bash
# Measure Darwin launch/run latency for busybox-static without contaminating it.
#
#   ./scripts/bench-darwin.sh [busybox] [--out FILE] [--json] [--only PATTERN]
#
# Every number is produced by build/bench-driver (scripts/bench-driver.c), which
# is a libSystem-only posix_spawn()+waitpid() loop timed with CLOCK_UPTIME_RAW.
# A shell loop or `busybox bench` would fork before spawning, and on Darwin that
# fork costs as much as the process being measured.
#
# The workloads are the ones that matter to an agent harness: plain process start,
# the `run` wrapper, a shell loop, the hot code-search applets, hashing 16 MB, the
# index build, and job readiness.  Reference points (`/usr/bin/true` and the
# libSystem-only `darwin-arm64-pure` build) are included so a regression in the
# OS or the driver is visible as such.
#
# Prints a markdown table; --json prints one JSON object instead.  --out writes
# the table to a file as well as to stdout.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB=""
OUT=""
JSON=0
ONLY=""
while [ $# -gt 0 ]; do
	case "$1" in
	--out)
		OUT="${2:-}"
		[ -n "$OUT" ] || { echo "!! --out needs a file" >&2; exit 2; }
		shift 2
		;;
	--out=*) OUT="${1#*=}"; shift ;;
	--json) JSON=1; shift ;;
	--only)
		ONLY="${2:-}"
		[ -n "$ONLY" ] || { echo "!! --only needs a pattern" >&2; exit 2; }
		shift 2
		;;
	--only=*) ONLY="${1#*=}"; shift ;;
	-h | --help)
		sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	-*) echo "!! unknown option $1" >&2; exit 2 ;;
	*)
		BB="$1"
		shift
		;;
	esac
done

BB="${BB:-$ROOT/dist/darwin-arm64/bin/busybox}"
[ -x "$BB" ] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

DRIVER="$ROOT/build/bench-driver"
mkdir -p "$ROOT/build"
if [ ! -x "$DRIVER" ] || [ "$ROOT/scripts/bench-driver.c" -nt "$DRIVER" ]; then
	echo "==> building bench-driver" >&2
	# libSystem only: -O2, no frameworks, nothing to load before the first spawn
	cc -O2 -Wall -o "$DRIVER" "$ROOT/scripts/bench-driver.c" || exit 1
fi

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

# a 16 MB file for the hashing case, and a directory with real content to search
"$BB" dd if=/dev/zero of="$T/blob16m.bin" bs=1048576 count=16 2>/dev/null
SEARCHDIR="$ROOT/src/coreutils"
PEAKFILE="$ROOT/src/coreutils/run.c"
[ -f "$PEAKFILE" ] || PEAKFILE="$ROOT/build.sh"

ROWS=()
add_row() { # add_row <name> <json>
	ROWS+=("$1|$2")
}
want() { [ -z "$ONLY" ] && return 0; case "$1" in *$ONLY*) return 0 ;; esac; return 1; }

run_case() { # run_case <name> <runs> <warmup> <prog> [args...]
	local name="$1" runs="$2" warmup="$3"
	shift 3
	want "$name" || return 0
	local j
	j="$("$DRIVER" --json "$runs" "$warmup" "$@" 2>/dev/null)"
	[ -n "$j" ] || { echo "!! $name failed" >&2; return 1; }
	add_row "$name" "$j"
}

PURE="$ROOT/dist/darwin-arm64-pure/bin/busybox"

# --- reference points
run_case "os floor: /usr/bin/true" 100 5 /usr/bin/true
[ -x "$PURE" ] && run_case "pure build: true" 100 5 "$PURE" true
run_case "busybox true" 100 5 "$BB" true
run_case "busybox echo hello" 100 5 "$BB" echo hello
run_case "busybox lua -e" 50 5 "$BB" lua -e 'return 1+1'
run_case "busybox sh -c true" 50 5 "$BB" sh -c 'true'
run_case "sh loop 20x busybox true" 10 2 "$BB" sh -c "i=0; while [ \$i -lt 20 ]; do $BB true; i=\$((i+1)); done"
run_case "run --compact-header" 40 3 "$BB" run --compact-header -- /usr/bin/true
run_case "run -t --compact-header seq 1 5000" 10 2 "$BB" run -t --compact-header -- "$BB" seq 1 5000
run_case "files src/coreutils" 20 3 "$BB" files "$SEARCHDIR"
run_case "search -c main" 15 3 "$BB" search -c main "$SEARCHDIR"
run_case "search regex" 15 3 "$BB" search -c 'int\s+[a-z_]+\(' "$SEARCHDIR"
run_case "peek -l 1:50" 20 3 "$BB" peek -l 1:50 "$PEAKFILE"
run_case "sha256sum 16MB" 10 2 "$BB" sha256sum "$T/blob16m.bin"
run_case "index build cold" 3 0 "$BB" index -d "$T/i.sqlite" build "$SEARCHDIR"
run_case "index build incremental" 3 0 "$BB" index -d "$T/i.sqlite" build "$SEARCHDIR"
run_case "job start+wait" 10 1 "$BB" job -D "$T/jobs" start --wait-for READY -- sh -c 'echo READY; sleep 0.5'

# --- binary shape
# every line after the header names a loaded image, whether it ends in .dylib or
# is a framework binary (IOKit/CoreFoundation have no suffix)
DYLIB_HINT="$(otool -L "$BB" 2>/dev/null | tail -n +2 | grep -c 'version ')"
INITERS="$(
	DYLD_PRINT_INITIALIZERS=1 "$BB" true 2>&1 |
		grep -c 'dyld.*initializ' || true
)"
add_row "dylibs linked" "{\"count\":$DYLIB_HINT}"
add_row "dyld initializers" "{\"count\":$INITERS}"

# ---------------------------------------------------------------- output
print_md() {
	echo "| workload | min ms | p50 ms | p95 ms | max ms |"
	echo "| --- | ---: | ---: | ---: | ---: |"
	local row name js mt
	for row in "${ROWS[@]}"; do
		name="${row%%|*}"
		js="${row#*|}"
		# a shape row ("dylibs linked") is a plain count, not a latency row
		mt="$(printf '%s' "$js" | sed -n 's/.*"min_ms":\([0-9.]*\).*/\1/p')"
		if [ -z "$mt" ]; then
			printf '| %s | %s | | | |\n' "$name" \
				"$(printf '%s' "$js" | sed -n 's/.*"count":\([0-9]*\).*/\1/p')"
			continue
		fi
		printf '| %s | %s | %s | %s | %s |\n' "$name" \
			"$(printf '%s' "$js" | sed -n 's/.*"min_ms":\([0-9.]*\).*/\1/p')" \
			"$(printf '%s' "$js" | sed -n 's/.*"p50_ms":\([0-9.]*\).*/\1/p')" \
			"$(printf '%s' "$js" | sed -n 's/.*"p95_ms":\([0-9.]*\).*/\1/p')" \
			"$(printf '%s' "$js" | sed -n 's/.*"max_ms":\([0-9.]*\).*/\1/p')"
	done
}

if [ "$JSON" = 1 ]; then
	printf '{"binary":"%s","rows":{' "$BB"
	first=1
	for row in "${ROWS[@]}"; do
		[ "$first" = 1 ] || printf ','
		first=0
		printf '"%s":%s' "${row%%|*}" "${row#*|}"
	done
	printf '}}\n'
else
	{
		echo "binary: $BB"
		echo "driver: $DRIVER (posix_spawn + CLOCK_UPTIME_RAW, libSystem only)"
		echo "date:   $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
		echo
		print_md
	} | if [ -n "$OUT" ]; then tee "$OUT"; else cat; fi
fi
