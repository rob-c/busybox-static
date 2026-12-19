#!/bin/bash
# Run the test suites on darwin (native), linux (docker), freebsd (Lima VM)
# and windows (UTM VM, MSYS2 bash), tabulate the results, and report the parity
# gaps: suites that pass on darwin AND linux but fail on freebsd or windows.
# Exit status is 0 only when there are no gaps.
#
#   scripts/test-matrix.sh                         # every tests/*.sh suite, all four
#   scripts/test-matrix.sh -p freebsd ssh-client   # one suite, one platform
#   scripts/test-matrix.sh -p darwin,linux -j 6 -t 900
#
# Options:
#   -p LIST   platforms, comma-separated: darwin,linux,freebsd,windows
#             (default: all four)
#   -j N      suites run in parallel per platform (default 4)
#   -t SECS   per-suite timeout (default 600); a timeout records rc 124
#   -o DIR    results directory (default build/test-matrix/<timestamp>)
#   -d DIR    test the trees under DIR/<target> instead of dist/<target>
#             (a release unpack, or an older build kept for comparison)
#   -B        baseline only: do not compute gaps (useful with one platform)
#   SUITE...  suite names (ssh-client) or paths (tests/ssh-client.sh);
#             default: every tests/*.sh
#
# Every suite that fails in the parallel pass is re-run once, alone. A suite
# that then passes is reported FLAKY rather than FAIL: it does not count as a
# gap, but it is listed, because a flaky suite cannot "regularly pass".
#
# Per platform:
#   darwin   dist/darwin-arm64/bin/busybox, run on this host
#   linux    dist/linux-arm64/bin/busybox in the bb-test-linux image
#            (scripts/linux/Dockerfile.test, built on first use)
#   freebsd  dist/freebsd-arm64/bin/busybox in the bb-freebsd Lima VM
#            (scripts/freebsd-vm.sh; tests/ and the dist tree are pushed in)
#   windows  dist/windows-arm64/bin/busybox.exe in the UTM "Windows" VM over
#            ssh (scripts/windows-vm.sh; suites run under MSYS2's bash)
#
# Results land in DIR/<platform>/<suite>.{rc,out,err} and DIR/summary.tsv.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

LINUX_IMAGE=bb-test-linux
# Suites that check the repository (patches/ against src/), not a binary:
# they run once, on the host, and read "n/a" on the other platforms.
HOST_ONLY=" patch-reconstruct "
# rg-fd-parity: --rg/--fd upstream binaries; ssh-interop-probe: HOST PORT;
# platform-diff: two probe files. Run by hand, never as a suite.
NOT_SUITES="rg-fd-parity ssh-interop-probe platform-diff"
host_only() { case "$HOST_ONLY" in *" $1 "*) return 0 ;; esac; return 1; }
VM=bb-freebsd
VM_ROOT='~/bb'		# expanded by the guest shell

# ------------------------------------------------------------ worker mode
# `test-matrix.sh --one PLATFORM SUITE OUTDIR TIMEOUT` runs a single suite and
# writes OUTDIR/PLATFORM/SUITE.{rc,out,err}. xargs fans these out.
run_with_timeout() {
	local secs=$1 pid w rc
	shift
	set -m			# own process group, so a timeout kills the whole tree
	"$@" &
	pid=$!
	set +m
	( sleep "$secs"; kill -TERM -- -"$pid" 2>/dev/null; sleep 5
	  kill -KILL -- -"$pid" 2>/dev/null; echo timeout >"$TO_MARK" ) &
	w=$!
	wait "$pid"
	rc=$?
	kill "$w" 2>/dev/null
	wait "$w" 2>/dev/null
	[ -s "$TO_MARK" ] && rc=124
	return $rc
}

# Suites run against a snapshot of each dist tree taken into the results
# directory (OUT/dist/<target>), never against dist/ itself: build.sh deletes
# dist/<target> before reinstalling, so a rebuild during a run (by you, or by
# another agent working in the same tree) would otherwise turn half the suites
# into "missing busybox" failures. The snapshot also records exactly which
# binary every result came from.
suite_cmd() {	# PLATFORM SUITE OUTDIR -> the command line that runs it
	local plat=$1 s=$2 snap=$3/dist
	case $plat in
	darwin)
		echo bash "tests/$s.sh" "$snap/darwin-arm64/bin/busybox" ;;
	linux)
		# the repo read-only (suites use src/, patches/ and docs/ as corpora),
		# with the snapshot over dist/; the image runs as user "tester".
		# seccomp=unconfined: docker's default profile refuses unshare(), which
		# a stock Linux host allows unprivileged users (box needs it)
		echo docker run --rm --init --security-opt seccomp=unconfined -v "$ROOT:/w:ro" \
			-v "$snap/linux-arm64:/w/dist/linux-arm64:ro" -w /w \
			"$LINUX_IMAGE" bash "tests/$s.sh" /w/dist/linux-arm64/bin/busybox ;;
	freebsd)
		echo limactl shell --workdir / "$VM" -- bash -c \
			"'cd $VM_ROOT && exec bash tests/$s.sh \$HOME/bb/dist/freebsd-arm64/bin/busybox'" ;;
	windows)
		# the guest gets its own timeout: killing the local ssh would leave
		# the suite running in the VM
		echo scripts/windows-vm.sh run \
			"'timeout -k 5 ${SECS:-600} bash tests/$s.sh dist/windows/bin/busybox.exe'" ;;
	esac
}

if [ "${1:-}" = --one ]; then
	plat=$2 s=$3 out=$4 secs=$5
	SECS=$secs
	mkdir -p "$out/$plat"
	if host_only "$s"; then
		if [ "$plat" = darwin ]; then
			bash "tests/$s.sh" </dev/null >"$out/$plat/$s.out" 2>"$out/$plat/$s.err"
			echo $? >"$out/$plat/$s.rc"
		else
			echo n/a >"$out/$plat/$s.rc"
		fi
		exit 0
	fi
	TO_MARK="$out/$plat/$s.timedout"
	: >"$TO_MARK"
	eval "run_with_timeout $secs $(suite_cmd "$plat" "$s" "$out")" \
		</dev/null >"$out/$plat/$s.out" 2>"$out/$plat/$s.err"
	echo $? >"$out/$plat/$s.rc"
	rm -f "$TO_MARK"
	exit 0
fi

# ------------------------------------------------------------ options
PLATS=darwin,linux,freebsd,windows
JOBS=4
SECS=600
OUT=
DIST_ROOT="$ROOT/dist"
BASELINE_ONLY=0
while getopts p:j:t:o:d:B o; do
	case $o in
	p) PLATS=$OPTARG ;;
	j) JOBS=$OPTARG ;;
	t) SECS=$OPTARG ;;
	o) OUT=$OPTARG ;;
	d) DIST_ROOT="$(cd "$OPTARG" && pwd)" || exit 2 ;;
	B) BASELINE_ONLY=1 ;;
	*) sed -n '2,20p' "$0" >&2; exit 2 ;;
	esac
done
shift $((OPTIND - 1))
[ -n "$OUT" ] || OUT="$ROOT/build/test-matrix/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

SUITES=()
if [ $# -gt 0 ]; then
	for a in "$@"; do a="${a##*/}"; SUITES+=("${a%.sh}"); done
else
	for f in tests/*.sh; do
		f="${f##*/}"; f="${f%.sh}"
		# tools in tests/ that take other arguments than a busybox binary
		case " $NOT_SUITES " in *" $f "*) continue ;; esac
		SUITES+=("$f")
	done
fi
IFS=, read -r -a PLATFORMS <<<"$PLATS"

# ------------------------------------------------------------ preparation
snapshot() {	# TARGET [EXE]: copy dist/TARGET to OUT/dist/TARGET, consistently
	local t=$1 exe=${2:-busybox} try
	for try in 1 2 3 4 5; do
		if [ -x "$DIST_ROOT/$t/bin/$exe" ]; then
			rm -rf "$OUT/dist/$t"
			mkdir -p "$OUT/dist"
			cp -Rp "$DIST_ROOT/$t" "$OUT/dist/$t" 2>/dev/null
			# a rebuild that lands mid-copy shows up as a binary mismatch
			cmp -s "$DIST_ROOT/$t/bin/$exe" "$OUT/dist/$t/bin/$exe" && return 0
		fi
		echo "== $DIST_ROOT/$t missing or changing (rebuild in progress?); retry $try/5" >&2
		sleep 30
	done
	echo "no stable $DIST_ROOT/$t to test (./build.sh $t)" >&2
	return 1
}

# One matrix per VM at a time: a push replaces ~/bb under any run in progress
# (the 02:30 nightly would otherwise land in the middle of a long manual run).
# A second run waits up to VM_LOCK_WAIT seconds, then skips the platform.
VM_LOCK_WAIT="${VM_LOCK_WAIT:-14400}"
VM_LOCK=""
vm_lock() {
	local l="$ROOT/build/test-matrix/.vm-$1.lock" waited=0 holder
	mkdir -p "$ROOT/build/test-matrix"
	until mkdir "$l" 2>/dev/null; do
		holder="$(cat "$l/pid" 2>/dev/null)"
		if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
			rm -rf "$l"	# its owner is gone
			continue
		fi
		if [ "$waited" -ge "$VM_LOCK_WAIT" ]; then
			echo "skip $1: VM in use by pid ${holder:-?} ($l)" >&2
			return 1
		fi
		[ "$waited" = 0 ] && echo "== $1: VM in use by pid ${holder:-?}; waiting" >&2
		sleep 30; waited=$((waited + 30))
	done
	echo $$ >"$l/pid"
	VM_LOCK="$l"
}
vm_unlock() { [ -n "$VM_LOCK" ] && rm -rf "$VM_LOCK"; VM_LOCK=""; }
trap vm_unlock EXIT

prepare() {
	case $1 in
	darwin)
		snapshot darwin-arm64 ;;
	linux)
		snapshot linux-arm64 || return 1
		docker image inspect "$LINUX_IMAGE" >/dev/null 2>&1 \
			|| docker build -q -t "$LINUX_IMAGE" -f scripts/linux/Dockerfile.test scripts/linux >/dev/null \
			|| { echo "cannot build $LINUX_IMAGE" >&2; return 1; } ;;
	freebsd)
		snapshot freebsd-arm64 || return 1
		vm_lock freebsd || return 1
		scripts/freebsd-vm.sh up >/dev/null || return 1
		scripts/freebsd-vm.sh push "$OUT/dist/freebsd-arm64" || return 1 ;;
	windows)
		snapshot windows-arm64 busybox.exe || return 1
		vm_lock windows || return 1
		scripts/windows-vm.sh up >/dev/null || return 1
		scripts/windows-vm.sh push "$OUT/dist/windows-arm64" || return 1 ;;
	esac
}

run_pass() {	# PLATFORM JOBS SUITE... : run suites, JOBS at a time
	local plat=$1 jobs=$2
	shift 2
	printf '%s\n' "$@" | xargs -P "$jobs" -I{} "$0" --one "$plat" {} "$OUT" "$SECS"
}

rc_of() { cat "$OUT/$1/$2.rc" 2>/dev/null || echo -; }

# bash 3.2 (macOS /bin/bash) has no associative arrays: flaky suites are kept
# one "platform/suite" per line in a file instead.
FLAKY_LIST="$OUT/flaky.txt"
: >"$FLAKY_LIST"
is_flaky() { grep -qxF "$1/$2" "$FLAKY_LIST"; }

for plat in "${PLATFORMS[@]}"; do
	prepare "$plat" || { echo "skip $plat: not ready" >&2; vm_unlock; continue; }
	echo "== $plat: ${#SUITES[@]} suites, -j $JOBS, ${SECS}s each" >&2
	run_pass "$plat" "$JOBS" "${SUITES[@]}"
	# re-run each failure alone, to tell a real failure from contention
	failed=()
	for s in "${SUITES[@]}"; do
		case "$(rc_of "$plat" "$s")" in 0|n/a) ;; *) failed+=("$s") ;; esac
	done
	if [ ${#failed[@]} -gt 0 ]; then
		echo "== $plat: re-running ${#failed[@]} failure(s) one at a time" >&2
		mkdir -p "$OUT/$plat/first-pass"
		# servers leaked by the first pass would hold ports and files
		[ "$plat" = windows ] && scripts/windows-vm.sh reap
		for s in "${failed[@]}"; do
			for e in rc out err; do mv "$OUT/$plat/$s.$e" "$OUT/$plat/first-pass/$s.$e" 2>/dev/null; done
		done
		run_pass "$plat" 1 "${failed[@]}"
		for s in "${failed[@]}"; do
			[ "$(rc_of "$plat" "$s")" = 0 ] && echo "$plat/$s" >>"$FLAKY_LIST"
		done
	fi
	[ "$plat" = windows ] && scripts/windows-vm.sh reap
	vm_unlock
done

# ------------------------------------------------------------ report
summary_line() {	# the suite's own last "N passed" style line, if any
	grep -E 'passed|failed|PASS|FAIL' "$OUT/$1/$2.out" 2>/dev/null | tail -1 | cut -c1-70
}
cell() {
	local rc; rc="$(rc_of "$1" "$2")"
	case $rc in
	-) echo "-" ;;
	0) is_flaky "$1" "$2" && echo FLAKY || echo ok ;;
	n/a) echo n/a ;;
	124) echo TIMEOUT ;;
	*) echo "FAIL($rc)" ;;
	esac
}

{
	printf 'suite'; for p in "${PLATFORMS[@]}"; do printf '\t%s' "$p"; done; printf '\n'
	for s in "${SUITES[@]}"; do
		printf '%s' "$s"; for p in "${PLATFORMS[@]}"; do printf '\t%s' "$(cell "$p" "$s")"; done; printf '\n'
	done
} >"$OUT/summary.tsv"
column -t -s $'\t' "$OUT/summary.tsv"

gaps=() wgaps=() flakes=() notbase=()
for s in "${SUITES[@]}"; do
	for p in "${PLATFORMS[@]}"; do is_flaky "$p" "$s" && flakes+=("$p/$s"); done
	[ $BASELINE_ONLY = 1 ] && continue
	d="$(rc_of darwin "$s")" l="$(rc_of linux "$s")" f="$(rc_of freebsd "$s")" w="$(rc_of windows "$s")"
	if [ "$d" = 0 ] && [ "$l" = 0 ]; then
		case "$f" in 0|-|n/a) ;; *) gaps+=("$s") ;; esac
		case "$w" in 0|-|n/a) ;; *) wgaps+=("$s") ;; esac
	elif [ "$l" = n/a ]; then
		:	# host-only
	elif [ "$d" != - ] || [ "$l" != - ]; then
		notbase+=("$s")
	fi
done
# per-platform pass counts, for history.tsv and a quick read
for p in "${PLATFORMS[@]}"; do
	n=0 t=0
	for s in "${SUITES[@]}"; do
		r="$(rc_of "$p" "$s")"; [ "$r" = - ] || [ "$r" = n/a ] && continue
		t=$((t + 1)); [ "$r" = 0 ] && n=$((n + 1))
	done
	printf '%s\t%s\t%s\n' "$p" "$n" "$t"
done >"$OUT/counts.tsv"
echo
echo "results: $OUT"
[ ${#flakes[@]} -gt 0 ] && echo "flaky (failed in parallel, passed alone): ${flakes[*]}"
[ ${#notbase[@]} -gt 0 ] && echo "not in the darwin+linux baseline: ${notbase[*]}"
if [ $BASELINE_ONLY = 0 ]; then
	awk -F'\t' '{printf "%s %s/%s  ", $1, $2, $3} END{print ""}' "$OUT/counts.tsv"
	[ ${#gaps[@]} -gt 0 ] && echo "PARITY GAPS (pass on darwin+linux, fail on freebsd): ${gaps[*]}"
	[ ${#wgaps[@]} -gt 0 ] && echo "PARITY GAPS (pass on darwin+linux, fail on windows): ${wgaps[*]}"
	[ ${#gaps[@]} -gt 0 ] || [ ${#wgaps[@]} -gt 0 ] && exit 1
	echo "no parity gaps"
fi
exit 0
