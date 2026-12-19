#!/bin/bash
# Latency sweep: every applet that has a native counterpart, ours against the
# system tool on the same fixture, sorted by how much worse we are.
#
#   ./scripts/bench-applets.sh [busybox] [runs]
#
# Numbers come from build/bench-driver (posix_spawn + CLOCK_UPTIME_RAW), so the
# ratio is command work plus one difference in launch cost, and the floor row
# says whether the machine is worth measuring on at all. Anything above ~1.5x
# is a use case worth opening; anything at 1.0x is launch-bound and cannot be
# improved without shrinking the binary.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
RUNS="${2:-15}"
D="$ROOT/build/bench-driver"
[ -x "$D" ] || { echo "missing $D (run ./build.sh darwin-arm64)" >&2; exit 1; }
[ -x "$BB" ] || { echo "missing $BB" >&2; exit 1; }
# BSD tools abort on the first invalid byte in a UTF-8 locale, which turns a
# failed run into a fast "native" number; pin C for every row.
export LC_ALL=C
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-sweep-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

# ---- fixtures -------------------------------------------------------------
"$BB" seq 1 100000 > med.txt                       # 589 KB, 100k lines
"$BB" sh -c 'i=0; while [ $i -lt 250000 ]; do echo "line $i alpha beta gamma delta"; i=$((i+1)); done' > big.txt
"$BB" dd if=/dev/urandom of=bin15.bin bs=1048576 count=15 2>/dev/null
"$BB" head -c 4000000 big.txt > big.raw
"$BB" base64 big.raw > big.b64
"$BB" gzip -c big.raw > big.gz
"$BB" head -c 4000000 /dev/zero | "$BB" tr '\0' 'x' > wide.txt   # one 4 MB line
printf 'alpha\nbeta\ngamma\n' > small.txt
mkdir -p tree && "$BB" sh -c 'i=0; while [ $i -lt 300 ]; do echo "payload $i" > tree/f$i.txt; i=$((i+1)); done'
"$BB" seq 1 100000 | "$BB" sort > sorted.txt
printf 'a\nb\nc\nd\ne\n' > few.txt

p50() { "$D" "$RUNS" 3 "$@" 2>/dev/null | sed -n 's/.*p50=\([0-9.]*\).*/\1/p'; }

# A row is a comparison only if both sides did the work. A native tool run with
# the wrong spelling exits in ~2 ms having touched nothing (Apple's BSD base64
# wants `-i FILE`, busybox accepts a bare FILE), and that reads as a spectacular
# busybox win. So run each side once for real and report the status instead of a
# time when it did not succeed.
ran_ok() {
	local rc
	"$@" >/dev/null 2>&1
	rc=$?
	# Strictly 0. Accepting 1 to be kind to grep hid a real defect once: BSD tr
	# takes no file operand, so `tr a-z A-Z file` exited 1 with a usage error
	# and the row timed a failure. Fixtures and invocations must succeed.
	[ $rc -eq 0 ]
}
row() { # row NAME NATIVE_CMD... -- BB_ARGS...
	# BENCH_ONLY='tr,awk' re-checks just those rows without a full run
	if [ -n "${BENCH_ONLY:-}" ]; then
		local tok found=0 oldifs=$IFS
		IFS=,
		for tok in $BENCH_ONLY; do
			case "$1" in *"$tok"*) found=1; break ;; esac
		done
		IFS=$oldifs
		if [ $found = 0 ]; then
			while [ "$1" != "--" ]; do shift; done
			shift
			return 0
		fi
	fi
	local name="$1"; shift
	local nargs=() bargs=()
	while [ "$1" != "--" ]; do nargs+=("$1"); shift; done
	shift
	bargs=("$@")
	local n b
	if ! ran_ok "${nargs[@]}"; then printf '%s\t%s\t%s\n' "$name" "NATIVE-FAILED" "-"; return; fi
	if ! ran_ok "$BB" "${bargs[@]}"; then printf '%s\t%s\t%s\n' "$name" "-" "BUSYBOX-FAILED"; return; fi
	n="$(p50 "${nargs[@]}")"
	b="$(p50 "$BB" "${bargs[@]}")"
	printf '%s\t%s\t%s\n' "$name" "${n:--}" "${b:--}"
}

{
row "cat 15MB binary"            /bin/cat bin15.bin              -- cat bin15.bin
row "head -n 200 of 100k"        /usr/bin/head -n 200 med.txt     -- head -n 200 med.txt
row "head -c 1M of 15MB"         /usr/bin/head -c 1048576 bin15.bin -- head -c 1048576 bin15.bin
row "tail -n 200 of 100k"        /usr/bin/tail -n 200 med.txt     -- tail -n 200 med.txt
row "tail -c 1M of 15MB"         /usr/bin/tail -c 1048576 bin15.bin -- tail -c 1048576 bin15.bin
row "wc -l 100k"                 /usr/bin/wc -l med.txt           -- wc -l med.txt
row "wc -c 15MB"                 /usr/bin/wc -c bin15.bin         -- wc -c bin15.bin
row "wc 100k (all)"              /usr/bin/wc med.txt              -- wc med.txt
row "grep -c 100k"               /usr/bin/grep -c 5 med.txt       -- grep -c 5 med.txt
row "grep -c 15MB binary"        /usr/bin/grep -c x bin15.bin     -- grep -c x bin15.bin
row "grep -i 100k"               /usr/bin/grep -ci 5 med.txt      -- grep -ci 5 med.txt
row "sed -n range 100k"          /usr/bin/sed -n 10,20p med.txt   -- sed -n 10,20p med.txt
row "sed s///g 100k"             /usr/bin/sed s/alpha/A/g med.txt -- sed s/alpha/A/g med.txt
row "sed s///g 4MB wide line"    /usr/bin/sed s/zzz/y/g wide.txt  -- sed s/zzz/y/g wide.txt
row "awk END 100k"               /usr/bin/awk 'END{print NR}' med.txt -- awk 'END{print NR}' med.txt
row "sort 100k"                  /usr/bin/sort med.txt            -- sort med.txt
row "sort -n 100k"               /usr/bin/sort -n med.txt         -- sort -n med.txt
row "uniq 100k"                  /usr/bin/uniq sorted.txt         -- uniq sorted.txt
row "cut -d 100k"                /usr/bin/cut -b1-6 med.txt      -- cut -b1-6 med.txt
row "tr a-z A-Z 15MB text"       /bin/sh -c "/usr/bin/tr a-z A-Z < big.txt" -- /bin/sh -c "'"$BB"' tr a-z A-Z < big.txt"
row "base64 15MB (wrap 76)"      /usr/bin/base64 -b 76 -i bin15.bin -- base64 bin15.bin
row "base64 -d 20MB"             /usr/bin/base64 -D -i big.b64    -- base64 -d big.b64
row "md5sum 15MB"                /sbin/md5 -q bin15.bin           -- md5sum bin15.bin
row "sha256sum 15MB"             /usr/bin/shasum -a 256 bin15.bin -- sha256sum bin15.bin
row "gzip -c 15MB"               /usr/bin/gzip -c bin15.bin       -- gzip -c bin15.bin
row "gunzip 4MB"                 /usr/bin/gunzip -c big.gz        -- gunzip -c big.gz
row "find 300 files"             /usr/bin/find tree -name '*.txt' -- find tree -name '*.txt'
row "ls -l 300 files"            /bin/ls -l tree                  -- ls -l tree
row "du -s 300 files"            /usr/bin/du -s tree              -- du -s tree
row "stat 1 file x 1"            /usr/bin/stat -f %z small.txt    -- stat -c %s small.txt
row "cmp 15MB (same file)"       /usr/bin/cmp -s bin15.bin bin15.bin -- cmp -s bin15.bin bin15.bin
row "od -c 100k"                 /usr/bin/od -c med.txt           -- od -c med.txt
row "xxd 100k"                   /usr/bin/xxd med.txt             -- xxd med.txt
row "nl 100k"                    /usr/bin/nl med.txt              -- nl med.txt
row "paste 100k x2"              /usr/bin/paste med.txt med.txt   -- paste med.txt med.txt
row "comm 100k"                  /usr/bin/comm med.txt med.txt    -- comm med.txt med.txt
row "split 100k into 50k"        /usr/bin/split -l 50000 med.txt sp -- split -l 50000 med.txt sp2
row "date -u"                    /bin/date -u                      -- date -u
row "seq 1 100000"               /usr/bin/seq 1 100000             -- seq 1 100000
row "printf loop-free"           /usr/bin/printf %s hello          -- printf %s hello
row "test -f"                    /bin/test -f small.txt            -- test -f small.txt
row "basename"                   /usr/bin/basename /a/b/c.txt      -- basename /a/b/c.txt
row "dirname"                    /usr/bin/dirname /a/b/c.txt       -- dirname /a/b/c.txt
row "readlink -f"                /usr/bin/readlink -f /etc/hosts   -- readlink -f /etc/hosts
row "id -u"                      /usr/bin/id -u                    -- id -u
row "uname -m"                   /usr/bin/uname -m                 -- uname -m
row "xargs -n1 1000"             /usr/bin/xargs -n1 echo < few.txt -- xargs -n1 echo < few.txt
} 2>/dev/null | "$BB" sort -t"$(printf '\t')" -k3 -gr | head -60
# rows reading NO-BASELINE mean the "native" tool on this machine is a busybox
# install of this project: there is no Darwin reference for that applet here.
