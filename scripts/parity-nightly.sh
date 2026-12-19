#!/bin/bash
# Nightly cross-platform parity run: build darwin/linux/freebsd arm64 from one
# consistent tree, run every suite on all three (scripts/test-matrix.sh), and
# record the outcome. Meant to run unattended (launchd, cron, or by hand).
#
#   scripts/parity-nightly.sh                # wait for a quiet tree, build, test
#   scripts/parity-nightly.sh --no-build     # test whatever is in dist/ now
#   scripts/parity-nightly.sh --install      # print a launchd job to install
#
# Environment:
#   QUIET=600       seconds the tree must be unchanged before building
#   MAX_WAIT=21600  give up (exit 3) if it never goes quiet within this long
#   KEEP_VM=1       leave the FreeBSD VM running afterwards (default: stop it)
#
# Why wait for quiet: other agents edit src/ and build.sh in this tree. A build
# taken mid-edit fails or, worse, mixes two states; and build.sh deletes
# dist/<target> before reinstalling. So the build starts only after QUIET
# seconds without changes, and is thrown away (and retried) if any input
# changed while it ran.
#
# Results: build/test-matrix/nightly-<stamp>/ (summary.tsv, per-suite logs),
# build/test-matrix/latest -> that dir, and one line per run appended to
# build/test-matrix/history.tsv:
#   stamp  status  gaps  flaky  not_in_baseline  passes  results_dir
# (passes: per-platform "darwin=121/134 linux=... freebsd=... windows=...")
# Exit: 0 no parity gaps, 1 gaps, 2 build failed, 3 tree never went quiet,
#       4 another run holds the lock.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
QUIET=${QUIET:-600}
MAX_WAIT=${MAX_WAIT:-21600}
TARGETS=(freebsd-arm64 linux-arm64 darwin-arm64)
# Built too, but a failure does not stop the run: the Windows port is young,
# and without a dist tree test-matrix just skips the windows column.
OPTIONAL_TARGETS=(windows-arm64)
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$ROOT/build/test-matrix/nightly-$STAMP"
HIST="$ROOT/build/test-matrix/history.tsv"
LOCK="$ROOT/build/test-matrix/.nightly.lock"

if [ "${1:-}" = --install ]; then
	cat <<EOF
# Save as ~/Library/LaunchAgents/com.busybox-static.parity.plist, then:
#   launchctl load ~/Library/LaunchAgents/com.busybox-static.parity.plist
# Runs daily at 02:30; output in build/test-matrix/ (see history.tsv).
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.busybox-static.parity</string>
  <key>ProgramArguments</key><array>
    <string>/bin/bash</string><string>$ROOT/scripts/parity-nightly.sh</string>
  </array>
  <key>WorkingDirectory</key><string>$ROOT</string>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>StartCalendarInterval</key><dict>
    <key>Hour</key><integer>2</integer><key>Minute</key><integer>30</integer>
  </dict>
  <key>StandardOutPath</key><string>$ROOT/build/test-matrix/nightly.log</string>
  <key>StandardErrorPath</key><string>$ROOT/build/test-matrix/nightly.err</string>
</dict></plist>
EOF
	exit 0
fi

mkdir -p "$ROOT/build/test-matrix"
mkdir "$LOCK" 2>/dev/null || { echo "parity-nightly: another run holds $LOCK" >&2; exit 4; }
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
log() { echo "$(date +%H:%M:%S) $*"; }

record() {	# STATUS GAPS FLAKY NOTBASE [PASSES]
	[ -f "$HIST" ] || printf 'stamp\tstatus\tgaps\tflaky\tnot_in_baseline\tpasses\tresults\n' >"$HIST"
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$STAMP" "$1" "$2" "$3" "$4" "${5:--}" "$OUT" >>"$HIST"
}

newest() {	# epoch of the newest file that affects a build
	{ find src -type f \( -name '*.c' -o -name '*.h' -o -name '*.src' -o -name 'Makefile*' \) -print0
	  find prune vendor -maxdepth 1 -type f \( -name '*.sh' -o -name '*.txt' -o -name '*.h' -o -name '*.c' \) -print0
	  printf '%s\0' build.sh
	} | xargs -0 stat -f '%m' 2>/dev/null | sort -rn | head -1
}

if [ "${1:-}" != --no-build ]; then
	waited=0
	while :; do
		n=$(newest)
		age=$(( $(date +%s) - n ))
		if [ "$age" -lt "$QUIET" ]; then
			[ "$waited" -ge "$MAX_WAIT" ] && { log "tree never quiet for ${QUIET}s"; record noquiet - - -; exit 3; }
			s=$((QUIET - age + 5)); sleep "$s"; waited=$((waited + s)); continue
		fi
		log "tree quiet ${age}s; building ${TARGETS[*]} ${OPTIONAL_TARGETS[*]}"
		mkdir -p "$OUT/build"
		ok=1
		for t in "${TARGETS[@]}"; do
			./build.sh "$t" >"$OUT/build/$t.log" 2>"$OUT/build/$t.err" || { ok=0; log "build $t FAILED"; }
		done
		for t in "${OPTIONAL_TARGETS[@]}"; do
			./build.sh "$t" >"$OUT/build/$t.log" 2>"$OUT/build/$t.err" || log "build $t FAILED (optional)"
		done
		if [ "$(newest)" != "$n" ]; then
			log "tree changed during the build; waiting again"
			continue
		fi
		[ $ok = 1 ] || { record buildfail - - -; exit 2; }
		break
	done
fi

log "running the matrix"
scripts/test-matrix.sh -o "$OUT" >"$OUT/matrix.txt" 2>"$OUT/matrix.err"
rc=$?
ln -sfn "$OUT" "$ROOT/build/test-matrix/latest"
count() { grep "^$1" "$OUT/matrix.txt" | sed 's/^[^:]*: *//' | wc -w | tr -d ' '; }
gaps=$(count 'PARITY GAPS'); flaky=$(count 'flaky'); nb=$(count 'not in the darwin+linux baseline')
[ $rc = 0 ] && st=ok || st=gaps
passes=$(awk -F'\t' '{printf "%s%s=%s/%s", (NR>1?" ":""), $1, $2, $3}' "$OUT/counts.tsv" 2>/dev/null)
record "$st" "$gaps" "$flaky" "$nb" "$passes"
log "done: $st gaps=$gaps flaky=$flaky $passes (results: $OUT)"
[ "${KEEP_VM:-0}" = 1 ] || { scripts/freebsd-vm.sh down; scripts/windows-vm.sh down; }
exit $rc
