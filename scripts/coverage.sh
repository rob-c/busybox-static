#!/bin/bash
# Measure line coverage of the busybox-static C sources (src/, excluding vendor/)
# with LLVM source-based coverage, and gate on it.
#
#   ./scripts/coverage.sh                     # fast: test.sh + tests/*.sh
#   ./scripts/coverage.sh --all               # + upstream src/testsuite, ash/hush tests
#   ./scripts/coverage.sh --all --fail-under 75
#   ./scripts/coverage.sh --suite 'cov-data*' # only the suites whose name matches
#   ./scripts/coverage.sh --rebuild           # force a COVERAGE=1 rebuild first
#   ./scripts/coverage.sh --all --ledger      # 100% of *reachable* lines, proven
#
# How it works:
#   1. `COVERAGE=1 ./build.sh <target>` builds an instrumented, UNSTRIPPED binary in
#      its own build dir (build/<target>-cov) and leaves dist/ alone.  Instrumenting
#      and stripping are mutually exclusive here: `make install` strips the binary,
#      which throws away the Mach-O __LLVM_COV / __llvm_covmap sections llvm-cov
#      reads, and -Wl,-dead_strip removes unreferenced functions entirely.
#   2. Every suite runs with LLVM_PROFILE_FILE pointed at a per-suite pattern, so
#      each spawned busybox process (including children of run/job/sh/xargs, which
#      fork and re-exec) drops its own .profraw instead of racing on one file.
#   3. The .profraw files are merged with `xcrun llvm-profdata` and read back with
#      `xcrun llvm-cov`.  Both MUST come from xcrun: Homebrew's llvm@22 emits a
#      different profraw version than the Apple clang that compiled the binary.
#
# Coverage is measured on src/ only: vendor/ is built by vendor/build-vendor.sh,
# which never sees -fprofile-instr-generate.
#
# Nothing here fails the gate except missed coverage: a suite that fails to run is
# reported loudly (a broken suite is a bug to fix, not a coverage number), but it
# does not abort the measurement of everything else.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/src"

MODE=fast
FAIL_UNDER=""
SUITE_GLOB=""
REBUILD=0
KEEP_PROFILES=0
VERBOSE=0
SAVE_BASE=0
MERGE_BASE=0
# The exclusions ledger: with --ledger the run also proves that every line it did not
# cover is accounted for (scripts/cov-ledger.py), which is what turns a percentage
# into a 100% claim.  Off by default so an ordinary measurement does not pay for the
# extra llvm-cov show pass.
LEDGER=0
LEDGER_TARGET=""
CROSS_CHECK=""
# A while/shift loop, not `for arg in "$@"`: shift cannot reach inside a for-list,
# so "--fail-under 75" would leave 75 to be read as a stray argument.
while [ $# -gt 0 ]; do
	case "$1" in
	--fast) MODE=fast ;;
	--all) MODE=all ;;
	--net) MODE=net ;;
	--rebuild) REBUILD=1 ;;
	--keep-profiles) KEEP_PROFILES=1 ;;
	--verbose) VERBOSE=1 ;;
	--save-base) SAVE_BASE=1 ;;
	--merge-base) MERGE_BASE=1 ;;
	--fail-under=*) FAIL_UNDER="${1#*=}" ;;
	--suite=*) SUITE_GLOB="${1#*=}" ;;
	--ledger) LEDGER=1 ;;
	--ledger=*) LEDGER=1; LEDGER_TARGET="${1#*=}" ;;
	--cross-check=*) CROSS_CHECK="${1#*=}" ;;
	-h | --help)
		sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	--fail-under)
		shift
		FAIL_UNDER="${1:-}"
		[ -n "$FAIL_UNDER" ] || { echo "!! --fail-under needs a percentage" >&2; exit 2; }
		;;
	--suite)
		shift
		SUITE_GLOB="${1:-}"
		[ -n "$SUITE_GLOB" ] || { echo "!! --suite needs a glob" >&2; exit 2; }
		;;
	*)
		echo "!! unknown argument: $1 (try --help)" >&2
		exit 2
		;;
	esac
	shift
done

# ------------------------------------------------------------------ target
case "$(uname -s)" in
Darwin) OS=darwin ;;
Linux) OS=linux ;;
*)
	echo "!! unsupported host: $(uname -s)" >&2
	exit 1
	;;
esac
case "$(uname -m)" in
arm64 | aarch64) ARCH=arm64 ;;
x86_64 | amd64) ARCH=amd64 ;;
*)
	echo "!! unsupported arch: $(uname -m)" >&2
	exit 1
	;;
esac
TARGET="${TARGET:-$OS-$ARCH}"
BUILD="$ROOT/build/$TARGET-cov"
COV_BB="$BUILD/bin/busybox"
UNSTRIPPED="$BUILD/busybox_unstripped"
PROFDIR="$BUILD/profraw"
SUITEDIR="$BUILD/suites"
LOGDIR="$BUILD/suite-logs"
RUNDIR="$BUILD/run"
REPORT="$BUILD/coverage-report.txt"
JSON="$BUILD/coverage.json"
MERGED="$BUILD/merged.profdata"
BASE_PROF="$BUILD/base.profdata"

# Darwin pairs Apple clang with Apple llvm-profdata/llvm-cov.  Homebrew's LLVM
# writes a different profraw version and fails with "malformed instrumentation
# profile data" against Apple-clang objects, so never reach for it.
if [ "$OS" = darwin ]; then
	LLVM_PROFDATA=(xcrun llvm-profdata)
	LLVM_COV=(xcrun llvm-cov)
else
	LLVM_PROFDATA=(llvm-profdata)
	LLVM_COV=(llvm-cov)
fi

# ------------------------------------------------------------------ lock
#
# One run at a time. Two runs share $BUILD/profraw, $BUILD/profraw-parts and the
# merged profile, and the second one's `rm -rf "$PARTS"` deletes the first one's
# part files mid-merge ("part-68.profdata: No such file or directory", from a run
# that had nothing wrong with it). A lock directory is the portable form: mkdir is
# atomic, and the pid inside lets a later run clear a lock left by a killed one.
LOCKDIR="$BUILD/.coverage-lock"
acquire_lock() {
	local tries=0
	while ! mkdir "$LOCKDIR" 2>/dev/null; do
		local holder
		holder=$(cat "$LOCKDIR/pid" 2>/dev/null || echo "")
		if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
			echo "==> clearing stale coverage lock (pid $holder is gone)" >&2
			rm -rf "$LOCKDIR"
			continue
		fi
		tries=$((tries + 1))
		if [ "$tries" = 1 ]; then
			echo "==> waiting for another coverage run to finish (holder pid ${holder:-?})" >&2
		fi
		sleep 5
	done
	printf '%s' "$$" >"$LOCKDIR/pid"
}
release_lock() { rm -rf "$LOCKDIR"; }
mkdir -p "$BUILD"
acquire_lock
trap release_lock EXIT INT TERM

# ------------------------------------------------------------------ build
if [ "$REBUILD" = 1 ] || [ ! -x "$COV_BB" ]; then
	echo "==> building instrumented $TARGET (COVERAGE=1)"
	COVERAGE=1 "$ROOT/build.sh" "$TARGET" || { echo "!! coverage build failed" >&2; exit 1; }
fi
[ -x "$COV_BB" ] || { echo "!! missing $COV_BB; run with --rebuild" >&2; exit 1; }
[ -f "$UNSTRIPPED" ] || { echo "!! missing $UNSTRIPPED (did the build strip it?)" >&2; exit 1; }

mkdir -p "$PROFDIR" "$SUITEDIR" "$LOGDIR" "$RUNDIR"
rm -rf "${PROFDIR:?}"/* "${SUITEDIR:?}"/* "${LOGDIR:?}"/* 2>/dev/null
PARTS="$BUILD/profraw-parts"
rm -rf "$PARTS"
mkdir -p "$PARTS"
PART_N=0

# `busybox timeout` bounds every suite: a hung test must not eat the whole run.
TIMEOUT_BIN="$COV_BB timeout"

# ------------------------------------------------------------------ runner
suite_pass=0
suite_fail=0
suite_skip=0
declare -a FAILED_SUITES=()

# fold_profiles <glob-prefix>   ("" folds whatever is left)
#
# Merge one suite's .profraw files away as soon as it finishes. Each busybox
# process writes a ~700 KB profile whatever it ran (the profile is sized by the
# instrumented binary), and the upstream suites spawn busybox tens of thousands
# of times: folding per suite keeps the transient disk in the hundreds of MB
# instead of the tens of GB a whole run would otherwise leave lying around. 500
# files per merge keeps the argument list well inside ARG_MAX.
fold_profiles() {
	local prefix="$1"
	# A profile is written when the process exits, so a suite that kills its own
	# children can leave a .profraw that is still being filled in. Give the
	# reaper a moment, then let llvm-profdata warn instead of aborting: one
	# truncated profile must not throw away a suite's whole measurement.
	sleep 0.3
	shopt -s nullglob
	local files=("$PROFDIR/$prefix"*.profraw)
	shopt -u nullglob
	[ ${#files[@]} -gt 0 ] || return 0
	local i=0
	while [ "$i" -lt ${#files[@]} ]; do
		local chunk=("${files[@]:i:500}")
		local out="$PARTS/part-$PART_N.profdata"
		if ! "${LLVM_PROFDATA[@]}" merge -sparse --failure-mode=warn \
			"${chunk[@]}" -o "$out" 2>>"$LOGDIR/llvm-profdata.err"; then
			echo "!! llvm-profdata merge failed splitting $prefix (offset $i)" >&2
			tail -n 5 "$LOGDIR/llvm-profdata.err" >&2
			return 1
		fi
		rm -f "${chunk[@]}"
		i=$((i + 500))
		PART_N=$((PART_N + 1))
	done
}

# run_suite <name> <budget-seconds> <command...>
run_suite() {
	local name="$1" budget="$2"
	shift 2
	local log="$LOGDIR/$name.log"
	# One profraw pattern per suite: pids are recycled across a multi-minute run,
	# and two live processes writing one file means one of them loses its data.
	export LLVM_PROFILE_FILE="$PROFDIR/${name}-%p-%m.profraw"
	local t0 rc
	t0=$(date +%s)
	if [ "$VERBOSE" = 1 ]; then
		$TIMEOUT_BIN "$budget" "$@" </dev/null 2>&1 | tee "$log"
		rc=${PIPESTATUS[0]}
	else
		$TIMEOUT_BIN "$budget" "$@" </dev/null >"$log" 2>&1
		rc=$?
	fi
	local dt=$(($(date +%s) - t0))
	case "$rc" in
	0)
		suite_pass=$((suite_pass + 1))
		printf '  ok    %-28s %3ds\n' "$name" "$dt"
		;;
	124 | 143)
		suite_fail=$((suite_fail + 1))
		FAILED_SUITES+=("$name (timed out after ${budget}s)")
		printf '  TIME  %-28s %3ds  see %s\n' "$name" "$dt" "$log"
		;;
	*)
		suite_fail=$((suite_fail + 1))
		FAILED_SUITES+=("$name (rc=$rc)")
		printf '  FAIL  %-28s %3ds  see %s\n' "$name" "$dt" "$log"
		# echo the last few lines so a broken suite is visible without opening the log
		tail -n 5 "$log" | sed 's/^/        | /'
		;;
	esac
	fold_profiles "$name-" || suite_fail=$((suite_fail + 1))
}

echo "==> running suites against $COV_BB"
if [ -n "$SUITE_GLOB" ]; then
	shopt -s nullglob
	for s in "$ROOT"/tests/$SUITE_GLOB; do
		[ -f "$s" ] && run_suite "$(basename "$s" .sh)" 300 "$s" "$COV_BB"
	done
	shopt -u nullglob
elif [ "$MODE" = net ]; then
	for b in cov-embedded-net-sys.sh cov-net-files.sh cov-net-servers.sh \
		cov-net-telnetd-inetd.sh cov-networking.sh cov-tls.sh cov-tls-net.sh \
		cov-net-deep.sh cov-net-git-http.sh cov-net-curl-http.sh cov-net-print.sh \
		cov-net-90.sh cov-net-90b.sh cov-net-extra-90.sh cov-final-net-box-90.sh cov-93-net-unsandboxed.sh cov-93-net-closeout.sh cov-95-net-unsandboxed.sh cov-96-net-unsandboxed.sh dial-catch.sh \
		tls-100-parity.sh gotchas-tls-tar.sh muscle-memory-parity.sh \
		git-parity.sh llm-tools-parity.sh; do
		s="$ROOT/tests/$b"
		[ -f "$s" ] && run_suite "${b%.sh}" 300 "$s" "$COV_BB"
	done
else
	run_suite smoke 300 "$ROOT/test.sh" "$COV_BB"

	# Suites deliberately left out of the coverage sweep:
	#   patch-reconstruct.sh - rebuilds src/ from the patch series; never runs $BB
	#   platform-diff.sh     - diffs against reference binaries; needs dist/ builds
	#   platform-probe.sh    - probes host capabilities, no $BB code paths to speak of
	#   leaks.sh             - needs `leaks` and a non-instrumented binary
	#   bench-*.sh           - latency/throughput measurements.  Instrumentation slows
	#                          the binary by ~40x, so the numbers are meaningless, and a
	#                          benchmark that times out under that slowdown reports a
	#                          failure that says nothing about the product.  The applets
	#                          they exercise have functional suites in this same sweep.
	SKIP_SUITES=" patch-reconstruct.sh platform-diff.sh platform-probe.sh leaks.sh "
	shopt -s nullglob
	for s in "$ROOT"/tests/*.sh; do
		b="$(basename "$s")"
		case "$b" in
		bench-*)
			suite_skip=$((suite_skip + 1))
			continue
			;;
		esac
		case "$SKIP_SUITES" in
		*" $b "*)
			suite_skip=$((suite_skip + 1))
			continue
			;;
		esac
		run_suite "${b%.sh}" 300 "$s" "$COV_BB"
	done
	shopt -u nullglob
fi

if [ "$MODE" = all ]; then
	if [ -x "$ROOT/scripts/run-upstream-tests.sh" ] && [ -z "$SUITE_GLOB" ]; then
		run_suite upstream 2700 "$ROOT/scripts/run-upstream-tests.sh" "$COV_BB"
	fi
fi

# ------------------------------------------------------------------ merge
#
# A full run spawns busybox on the order of a hundred thousand times (every
# applet call in every upstream suite), and each invocation drops its own
# .profraw - around 700 KB each, because the profile is sized by the instrumented
# binary, not by how much of it ran. Left alone that is ~80 GB of temp files,
# and handing 120k paths to one `llvm-profdata merge` fails: the argument list is
# past ARG_MAX and --input-files dies with "no profile can be merged" long before
# it finishes. So the merge is chunked - 500 files at a time into part files,
# deleting each chunk as it goes - and the parts are merged at the end.
# Anything still unfolded (a suite killed before it could fold) is folded now.
fold_profiles "" || exit 1
shopt -s nullglob
nparts=("$PARTS"/*.profdata)
shopt -u nullglob
if [ ${#nparts[@]} -eq 0 ]; then
	echo "!! no profiles were produced - nothing was executed?" >&2
	exit 1
fi
if [ "$MERGE_BASE" = 1 ]; then
	if [ ! -f "$BASE_PROF" ]; then
		echo "!! --merge-base requested but $BASE_PROF does not exist (run --all --save-base first)" >&2
		exit 1
	fi
	nparts+=("$BASE_PROF")
fi
echo "==> merging ${#nparts[@]} part file(s) into $MERGED"
if ! "${LLVM_PROFDATA[@]}" merge -sparse --failure-mode=warn "${nparts[@]}" -o "$MERGED" 2>>"$LOGDIR/llvm-profdata.err"; then
	echo "!! llvm-profdata merge of the parts failed" >&2
	tail -n 5 "$LOGDIR/llvm-profdata.err" >&2
	exit 1
fi
if [ "$SAVE_BASE" = 1 ]; then
	cp "$MERGED" "$BASE_PROF"
	echo "==> saved base profile -> $BASE_PROF"
fi
rm -rf "$PARTS" "$PROFDIR"

# ------------------------------------------------------------------ report
# vendor/ is uninstrumented by design; src/ is the whole subject.
IGNORE='(/vendor/|/usr/include|/Library/Developer/)'

echo "==> per-file report -> $REPORT"
"${LLVM_COV[@]}" report "$UNSTRIPPED" \
	-instr-profile="$MERGED" \
	-ignore-filename-regex="$IGNORE" \
	--show-branch-summary=false >"$REPORT" 2>"$LOGDIR/llvm-cov-report.err" || {
	echo "!! llvm-cov report failed" >&2
	cat "$LOGDIR/llvm-cov-report.err" >&2
	exit 1
}

echo "==> exporting totals -> $JSON"
"${LLVM_COV[@]}" export "$UNSTRIPPED" \
	-instr-profile="$MERGED" \
	-ignore-filename-regex="$IGNORE" \
	--summary-only >"$JSON" 2>"$LOGDIR/llvm-cov-export.err" || {
	echo "!! llvm-cov export failed" >&2
	cat "$LOGDIR/llvm-cov-export.err" >&2
	exit 1
}

# Tier 1 = the 53 files this project actually wrote or patched.  Derived from the
# patched clone itself, so the list cannot rot: anything src/ differs on from its
# own HEAD (plus files the series adds, which are untracked there) is ours.
# Use the real system git, never busybox's `git` applet: it can shadow git on
# PATH and its output for diff --name-only / status --porcelain is not a drop-in,
# which would corrupt this tier-1 file list.
_sysgit() {
	local d g oldifs=$IFS; IFS=:
	for d in $PATH; do
		g="$d/git"; [ -x "$g" ] || continue
		case "$("$g" --version 2>/dev/null)" in
			*[Bb]usy[Bb]ox*) continue ;;
			"git version "*) IFS=$oldifs; printf '%s\n' "$g"; return 0 ;;
		esac
	done
	IFS=$oldifs; return 1
}
GIT="$(_sysgit)" || { echo "coverage: no system git on PATH (only busybox's git applet)" >&2; exit 1; }
TIER1_LIST="$BUILD/tier1-files.txt"
{
	"$GIT" -C "$SRC" diff --name-only HEAD 2>/dev/null
	"$GIT" -C "$SRC" status --porcelain 2>/dev/null | sed -n 's/^?? //p'
} | grep -E '\.(c|h)$' | sort -u >"$TIER1_LIST"
TIER1_JSON="$(jq -R . <"$TIER1_LIST" | jq -s .)"

percent() { # percent <covered> <count> -> "87.4"
	awk -v c="$1" -v t="$2" 'BEGIN { if (t <= 0) print "n/a"; else printf "%.2f", (c * 100.0 / t) }'
}

overall_count=$(jq '.data[0].totals.lines.count' "$JSON")
overall_cov=$(jq '.data[0].totals.lines.covered' "$JSON")
overall_pct=$(jq -r '.data[0].totals.lines.percent | (.*100|round)/100' "$JSON")
region_pct=$(jq -r '.data[0].totals.regions.percent | (.*100|round)/100' "$JSON")
func_pct=$(jq -r '.data[0].totals.functions.percent | (.*100|round)/100' "$JSON")

# llvm-cov reports absolute paths; the git-derived list is relative to src/, so the
# join strips the src prefix before matching. Comparing them raw silently matched
# nothing and printed "tier 1 ... 0/0 n/a".
t1_count=$(jq --argjson t1 "$TIER1_JSON" --arg src "$SRC/" \
	'[.data[0].files[] | select((.filename | ltrimstr($src)) as $f | $t1 | index($f))]
	 | map(.summary.lines.count) | add // 0' "$JSON")
t1_cov=$(jq --argjson t1 "$TIER1_JSON" --arg src "$SRC/" \
	'[.data[0].files[] | select((.filename | ltrimstr($src)) as $f | $t1 | index($f))]
	 | map(.summary.lines.covered) | add // 0' "$JSON")
t1_pct=$(percent "$t1_cov" "$t1_count")

# Top missed-line files: the worklist.  Paths come back absolute; strip $SRC/ so
# the output is a path you can paste into an editor.
jq -r --arg src "$SRC/" '
	.data[0].files[]
	| .filename as $f
	| .summary.lines as $l
	| select($l.count > $l.covered)
	| [ ($l.count - $l.covered), ($l.percent*100|round/100), $f ]
	| @tsv' "$JSON" |
	sed "s|$SRC/||g" |
	awk -F'\t' '{ printf "%6d\t%s\t%s\n", $1, $2, $3 }' |
	sort -rn -k1,1 |
	awk -F'\t' '{ printf "  %6d missing  %6s%%  %s\n", $1, $2, $3 }' >"$BUILD/top-missed.txt"
head -n 30 "$BUILD/top-missed.txt" >"$BUILD/top-30.txt"

# Per-directory table for the summary.
jq -r --arg src "$SRC/" '
	.data[0].files[]
	| select(.filename | startswith($src))
	| [(.filename | ltrimstr($src) | split("/")[0]), .summary.lines.count, .summary.lines.covered]
	| @tsv' "$JSON" |
	awk -F'\t' '
		{ c[$1]+=$2; v[$1]+=$3 }
		END { for (d in c) printf "%s\t%d\t%d\n", d, v[d], c[d] }' |
	awk -F'\t' '{ printf "  %-16s %7d/%-7d %6.2f%%\n", $1, $2, $3, ($2*100.0/$3) }' |
	sort -k4nr >"$BUILD/coverage-by-dir.txt"

echo
echo "================ busybox-static coverage ($TARGET) ================"
printf 'overall   lines %d/%d  %s%%   (regions %s%%, functions %s%%)\n' \
	"$overall_cov" "$overall_count" "$overall_pct" "$region_pct" "$func_pct"
printf 'tier 1    lines %d/%d  %s%%   (%d of our own files)\n' \
	"$t1_cov" "$t1_count" "$t1_pct" "$(wc -l <"$TIER1_LIST" | tr -d ' ')"
printf 'suites    %d ok, %d failed, %d skipped\n' "$suite_pass" "$suite_fail" "$suite_skip"
echo
echo "per directory:"
cat "$BUILD/coverage-by-dir.txt"
echo
echo "top 30 files by missed lines:"
cat "$BUILD/top-30.txt"
echo
echo "full report: $REPORT"
echo "tier1 files: $TIER1_LIST"

if [ ${#FAILED_SUITES[@]} -gt 0 ]; then
	echo
	echo "!! suites that did not pass (coverage above still counts them):"
	printf '   %s\n' "${FAILED_SUITES[@]}"
fi

if [ -n "$FAIL_UNDER" ]; then
	# awk, not bash: percentages are floats and `[[ 74.9 -lt 75 ]]` is a syntax error.
	ok=$(awk -v a="$overall_pct" -v b="$FAIL_UNDER" 'BEGIN { print (a + 0 >= b + 0) ? 1 : 0 }')
	if [ "$ok" != 1 ]; then
		echo
		echo "FAIL: overall line coverage ${overall_pct}% is below ${FAIL_UNDER}%"
		exit 1
	fi
	echo
	echo "PASS: overall line coverage ${overall_pct}% >= ${FAIL_UNDER}%"
fi

# --------------------------------------------------------------- ledger (100%)
# A percentage says how much of the code ran.  It cannot say whether the rest *could*
# run, and that is the whole difference between "we are at 99.4%" and "we are done".
# --ledger hands the job to scripts/cov-ledger.py, which holds both directions:
# every uncovered line must be reachable (a test we have not written) or excluded
# with a written reason, and no exclusion may outlive the line it excused.
#
# The gate is on *reachable* lines, so a `platform` exclusion for a Linux-only branch
# does not quietly lower the bar on Darwin -- it moves the obligation to the Linux
# run, and --cross-check=<other build dir> makes that obligation verifiable.
if [ "$LEDGER" = 1 ]; then
	ledger_args=(--build "$BUILD" --target "${LEDGER_TARGET:-$TARGET}" --check)
	# No explicit --fail-under means "100% of reachable", which is the point of the
	# flag; an explicit one is honoured so the ledger can be run as a ratchet at, say,
	# 99 while a tail of known-reachable lines is still being worked through.
	[ -n "$FAIL_UNDER" ] && ledger_args+=(--fail-under "$FAIL_UNDER")
	[ -n "$CROSS_CHECK" ] && ledger_args+=(--cross-check "$CROSS_CHECK")
	echo
	echo "================ exclusions ledger ($TARGET) ================"
	python3 "$ROOT/scripts/cov-ledger.py" "${ledger_args[@]}" || exit 1
fi
