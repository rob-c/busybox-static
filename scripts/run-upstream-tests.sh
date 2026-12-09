#!/bin/bash
# Run upstream BusyBox's own test suites against a busybox binary.
#
#   ./scripts/run-upstream-tests.sh build/darwin-arm64-cov/bin/busybox
#
# src/ is upstream busybox's git tree and is never modified: the suites are copied
# into a scratch directory first, and the runs happen there.  That matters because
# runtest writes .tmpdir.<applet>/ directories and *.fail files next to the suites.
#
# Three things the upstream harness expects, staged here by hand:
#   * `busybox` and `.config` one level above ash_test/ and hush_test/ (their
#     run-all scripts read ../../busybox and ../../.config),
#   * `$bindir/{busybox,.config}` for the .tests files, which look at $bindir to
#     decide whether an applet is even built,
#   * a directory of applet symlinks on PATH, because the suites call applets by
#     bare name (`cut`, `sed`, `tar`, ...) and expect them to be busybox's.
#
# The suites are upstream and many are Linux-specific, so plenty of individual
# checks fail on Darwin.  That is fine and expected: this script exists to drive
# code paths for coverage, not to certify upstream conformance.  What it will not
# tolerate is a suite hanging, so every one runs under `busybox timeout`.
#
# Environment:
#   COV_BUILD   build dir holding .config (default: the binary's parent/parent)
#   VERBOSE=1   stream suite output instead of only summarising it
#   SCRATCH     scratch directory (default: mktemp -d, removed on exit)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/src"
BB="${1:-${BB:-}}"
[ -n "$BB" ] || {
	echo "usage: run-upstream-tests.sh /path/to/busybox" >&2
	exit 2
}
[ -x "$BB" ] || {
	echo "missing binary: $BB" >&2
	exit 2
}
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# ash and hush finish with _exit(), which skips the atexit handler the LLVM profile
# runtime writes through: every .profraw they produce is 0 bytes, so src/shell/ -
# 16k lines, the largest directory in the tree - measures as never executed.  A
# "%c" in the pattern switches the runtime to continuous mode, which syncs during
# the run instead of only at exit, and that survives _exit().  Verified: 19
# ash-arith scripts take math.c from 0% to 93%.
#
# It is switched on ONLY for the shell phases, further down: continuous mode writes
# a full 1.4 MB dump per process, and the plain .tests phase forks thousands of
# them (it produced 17 GB and 22k files when this was applied to the whole script).
PROFILE_PLAIN="${LLVM_PROFILE_FILE:-}"

BUILD="${COV_BUILD:-$(cd "$(dirname "$BB")/.." && pwd)}"
CONFIG="$BUILD/.config"
[ -f "$CONFIG" ] || {
	echo "missing $CONFIG - run scripts/coverage.sh once to create it" >&2
	exit 2
}

[ -d "$SRC/testsuite" ] || {
	echo "missing upstream suites in $SRC/testsuite" >&2
	exit 2
}

# `busybox timeout` is an applet, not a path: it has to be called as two words.
"$BB" timeout 5 true >/dev/null 2>&1 || {
	echo "!! this busybox has no timeout applet; cannot bound the suites" >&2
	exit 2
}

T="${SCRATCH:-$(mktemp -d)}"
cleanup() {
	# Suites leave stray processes behind (background sleeps, servers).  Killing
	# the group we started is the only reliable way to leave the box clean.
	if [ -z "${SCRATCH:-}" ]; then rm -rf "$T"; fi
}
trap cleanup EXIT

W="$T/work"
mkdir -p "$W"
cp -R "$SRC/testsuite" "$W/testsuite" 2>/dev/null
# the .tests files reach back to ../../scripts (for echo.c), so the scratch tree
# needs that directory next to testsuite/
cp -R "$SRC/scripts" "$W/scripts" 2>/dev/null
cp -R "$SRC/shell/ash_test" "$W/ash_test" 2>/dev/null
cp -R "$SRC/shell/hush_test" "$W/hush_test" 2>/dev/null
mkdir -p "$W/shell"
mv "$W/ash_test" "$W/shell/ash_test"
mv "$W/hush_test" "$W/shell/hush_test"

# run-all (ash_test, hush_test) looks for ../../busybox and ../../.config
ln -sf "$BB" "$W/busybox"
cp "$CONFIG" "$W/.config"

# .tests files look for $bindir/{busybox,.config}
mkdir -p "$W/bindir"
ln -sf "$BB" "$W/bindir/busybox"
cp "$CONFIG" "$W/bindir/.config"

# Applets by bare name.  One symlink per applet, all pointing at our binary.
LINKS="$W/links"
mkdir -p "$LINKS"
"$BB" --list | while IFS= read -r a; do
	[ -n "$a" ] && ln -sf "$BB" "$LINKS/$a"
done

export bindir="$W/bindir"
# OPTIONFLAGS is what `optional FEATURE_X` consults, so features the config has
# disabled make their checks skip instead of fail.
export OPTIONFLAGS=":$(sed -nr 's/^CONFIG_//p' "$CONFIG" | sed 's/=.*//' | xargs | sed 's/ /:/g'):"
export SKIP_KNOWN_BUGS=1
export LC_ALL=C
unset LANG LANGUAGE LC_COLLATE LC_CTYPE LC_MESSAGES LC_NUMERIC LC_TIME

pass=0
fail=0
skipped=0
declare -a FAILED=()
declare -a HUNG=()

# Suites that cannot mean anything here, with the reason:
#   all_sourcecode  greps the source tree for TODO markers, runs nothing
#   mount           needs root and a real block device
#   mdev            needs /dev and hotplug uevents
#   start-stop-daemon  matches on /proc/<pid>/cmdline
SKIP_LIST=" all_sourcecode mount mdev start-stop-daemon "

one_suite() { # one_suite <name> <dir> <runner-cmd...>
	local name="$1" dir="$2" budget="$3"
	shift 3
	# the name may carry a directory (ash_test/ash-alias); the log must not
	local log="$T/$(printf '%s' "$name" | tr '/' '-').log"
	local rc
	# "$TIMEOUT_BIN" would be a single word ("busybox timeout") and exec nothing.
	( cd "$dir" && "$BB" timeout "$budget" "$@" ) </dev/null >"$log" 2>&1
	rc=$?
	local p f s
	# two harnesses, two spellings: the .tests files print "PASS: name", while
	# ash_test/hush_test run-all prints "dir/run-x: ok"
	# run-all prints "dir/test:" then " ok" on its own line, and /bin/sh's echo -n
	# leaves a literal "-n " in front, so both spellings are counted
	p=$(grep -ac -e '^PASS' -e ': ok$' -e '^ ok$' "$log" || true)
	f=$(grep -ac -e '^FAIL' -e ': fail' "$log" || true)
	s=$(grep -ac '^SKIPPED\|^UNTESTED' "$log" || true)
	pass=$((pass + p))
	fail=$((fail + f))
	skipped=$((skipped + s))
	case "$rc" in
	124 | 143)
		HUNG+=("$name")
		printf '  %-24s %4d pass %4d fail %4d skip  HUNG (%ss)\n' "$name" "$p" "$f" "$s" "$budget"
		;;
	0)
		printf '  %-24s %4d pass %4d fail %4d skip\n' "$name" "$p" "$f" "$s"
		;;
	*)
		FAILED+=("$name(rc=$rc)")
		printf '  %-24s %4d pass %4d fail %4d skip  rc=%s\n' "$name" "$p" "$f" "$s" "$rc"
		;;
	esac
	if [ -n "${VERBOSE:-}" ]; then cat "$log"; fi
}

echo "==> upstream tests: $BB"
echo "==> scratch: $T"

# ---------------------------------------------------------------- new-style
# Heaviest suites first is tempting, but per-suite timeouts make order irrelevant.
cd "$W/testsuite" || exit 1
for t in *.tests; do
	applet="${t%.tests}"
	case "$SKIP_LIST" in
	*" $applet "*)
		printf '  %-24s skipped (platform)\n' "$applet"
		continue
		;;
	esac
	# 90s per suite: bc.tests alone runs ~35 scripts and bc interprets them in
	# our own -O0 binary, so the default has to be generous.
	one_suite "$applet" "$W/testsuite" 90 env \
		PATH="$LINKS:$W/testsuite:$W/bindir:$PATH" \
		"$W/testsuite/$t"
done

# ---------------------------------------------------------------- shells
# from here on the subject is the shell itself, so continuous profiles are on
case "$PROFILE_PLAIN" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${PROFILE_PLAIN%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${PROFILE_PLAIN}-%c" ;;
esac
# ash_test/hush_test each run every subdirectory of tests.  One hanging test
# (hush's signal1.tests waits on a signal it never gets on Darwin) would then eat
# the whole budget, so each subdirectory is run on its own: run-all takes
# directories as arguments, and a hang costs that directory's 120s, not the lot.
for shname in ash hush; do
	dir="$W/shell/${shname}_test"
	[ -d "$dir" ] || continue
	# run-all compiles three tiny helpers with gcc; without a compiler it cannot
	# run at all, so check before starting and say so plainly.
	if ! command -v gcc >/dev/null 2>&1 && ! command -v cc >/dev/null 2>&1; then
		printf '  %-24s skipped (no C compiler for its helpers)\n' "${shname}_test"
		continue
	fi
	for sub in "$dir"/${shname}-*; do
		[ -d "$sub" ] || continue
		one_suite "${shname}_test/$(basename "$sub")" "$dir" 120 env \
			PATH="$dir:$W:$PATH" \
			sh ./run-all "$(basename "$sub")"
	done
done

# The corpus phase: run every individual test script through the shell under test,
# one file at a time.  This is what actually exercises the parser and the builtins.
#
# run-all's problem on Darwin is that it stops at the first script that blocks
# (hush's signals tests wait for a signal that never arrives), and one such script
# per directory throws away the other thirty.  Per file, a blocked script costs its
# own 10s and the rest still run - and whether a script *passes* is beside the
# point here: its output is diffed against a .right file, and every line it
# executes is coverage.
for shname in ash hush; do
	dir="$W/shell/${shname}_test"
	[ -d "$dir" ] || continue
	ran=0
	hung=0
	for f in "$dir"/*/*.tests "$dir"/*/run-*; do
		[ -f "$f" ] || continue
		case "$f" in
		*/run-all | */run-minimal | */run-gprof) continue ;;
		esac
		case "$f" in
		*.tests) ;;
		*) [ -x "$f" ] || continue ;;
		esac
		(
			cd "$(dirname "$f")" || exit 0
			THIS_SH="$BB $shname" PATH="$dir:$W:$PATH" \
				# -k 2: several of these scripts install a SIGTERM handler of their
			# own and ignore it, so a plain timeout never returns - it sends
			# SIGKILL two seconds later, which no test can trap.
			"$BB" timeout -k 2 10 "$BB" "$shname" "$(basename "$f")" </dev/null >/dev/null 2>&1
			exit $?
		)
		case $? in
		124 | 143) hung=$((hung + 1)) ;;
		*) ran=$((ran + 1)) ;;
		esac
	done
	printf '  %-24s %4d scripts ran, %d hit the 10s bound\n' "${shname}_test corpus" "$ran" "$hung"
done

# ---------------------------------------------------------------- summary
echo
printf 'upstream: %d pass, %d fail, %d skip\n' "$pass" "$fail" "$skipped"
if [ ${#FAILED[@]} -gt 0 ]; then
	printf 'suites with a non-zero exit: %s\n' "${FAILED[*]}"
fi
if [ ${#HUNG[@]} -gt 0 ]; then
	printf 'suites that hit their timeout: %s\n' "${HUNG[*]}"
fi

# Everything above is information, not a verdict: these are upstream suites on a
# platform they were not written for, and dozens of individual checks (cryptpw,
# parse, mkfs, taskset, /proc-shaped things) cannot pass here.  What would be a
# harness bug - a suite that hangs the whole run - is bounded per directory, so it
# is reported and stepped over rather than aborting the sweep.
exit 0
