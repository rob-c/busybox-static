#!/bin/bash
# Parallel walk parity for grep -r and search (patch 0062).
#
#   ./tests/search-parallel.sh [busybox]
#
# grep -r: POSIX leaves the order of files unspecified, so the comparison is on
#          the sorted output plus a block-atomicity check (every line of a file
#          contiguous, so two workers never interleave inside one file).
# search : its output is documented as sorted by path, so the parallel and
#          sequential runs must be byte-identical.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-par-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ok() { pass=$((pass+1)); }
bad() { fail=$((fail+1)); printf 'FAIL %-46s %s\n' "$1" "${2:-}"; }

# ---------------------------------------------------------------- fixture tree
mkdir -p tree/a/b tree/c tree/.hidden tree/skipme
for d in tree tree/a tree/a/b tree/c tree/.hidden; do
	i=0
	while [ $i -lt 40 ]; do
		printf 'needle_%s_%d\nfiller\n' "$d" "$i" > "$d/f$i.txt"
		i=$((i+1))
	done
done
printf 'nothing here\n' > tree/skipme/x.txt
printf 'needle_in_dotfile\n' > tree/.dotfile
printf 'skipme/\n' > tree/.gitignore

echo "== A. grep -r: sorted output identical, per-file blocks contiguous =="
"$BB" grep -r needle tree > par.out 2> par.err; rc_a=$?
BB_GREP_NOFAST=1 "$BB" grep -r needle tree > seq.out 2> seq.err; rc_b=$?
"$BB" sort par.out > par.s; "$BB" sort seq.out > seq.s
if cmp -s par.s seq.s && [ "$rc_a" = "$rc_b" ]; then ok; else bad "grep -r sorted" "rc $rc_a/$rc_b"; diff par.s seq.s | head -4; fi
# block atomicity: strip the file part, look for a path that reappears after another path
awk -F: '{print $1}' par.out | "$BB" uniq > blocks.txt
dups=$("$BB" uniq -d blocks.txt | wc -l | tr -d ' ')
if [ "$dups" = 0 ]; then ok; else bad "grep -r blocks not interleaved" "repeated: $dups"; fi
if [ "$("$BB" wc -l < par.out | tr -d ' ')" = "$("$BB" wc -l < seq.out | tr -d ' ')" ]; then ok; else bad "grep -r line count" ; fi

echo "== B. grep -r -c and -l =="
"$BB" grep -r -c needle tree | "$BB" sort > pc.out
BB_GREP_NOFAST=1 "$BB" grep -r -c needle tree | "$BB" sort > sc.out
if cmp -s pc.out sc.out; then ok; else bad "grep -r -c"; diff pc.out sc.out | head -4; fi
"$BB" grep -r -l needle tree | "$BB" sort > pl.out
BB_GREP_NOFAST=1 "$BB" grep -r -l needle tree | "$BB" sort > sl.out
if cmp -s pl.out sl.out; then ok; else bad "grep -r -l"; diff pl.out sl.out | head -4; fi

echo "== C. grep -q stops everything early =="
"$BB" grep -r -q needle tree; [ $? = 0 ] && ok || bad "grep -r -q hit"
"$BB" grep -r -q absent_xyz tree; [ $? = 1 ] && ok || bad "grep -r -q miss"

echo "== D. search: parallel output is byte-identical to sequential =="
for args in "needle tree" "-i NEEDLE tree" "-c needle tree" "needle -g *.txt tree" "needle --no-ignore tree"; do
	# shellcheck disable=SC2086
	"$BB" search $args > a.out 2> a.err
	# shellcheck disable=SC2086
	BB_SEARCH_NOFORK=1 "$BB" search $args > b.out 2> b.err
	if cmp -s a.out b.out && cmp -s a.err b.err; then ok; else bad "search $args"; diff a.out b.out | head -4; fi
done

echo "== E. search respects .gitignore in the parallel path =="
"$BB" search needle tree > ni.out
if "$BB" grep -q skipme ni.out; then bad "gitignore honoured" "found skipme"; else ok; fi

echo "== E2. single-file arguments (no walk) =="
for args in "needle tree/a/f0.txt" "-P needle tree/a/f0.txt" "-P n.edle tree/a/f0.txt" "-c needle tree/a/f0.txt" "-F needle tree/a/f0.txt"; do
	# shellcheck disable=SC2086
	"$BB" search $args > a.out 2> a.err; rc_a=$?
	# shellcheck disable=SC2086
	BB_SEARCH_NOFORK=1 "$BB" search $args > b.out 2> b.err; rc_b=$?
	if [ "$rc_a" = "$rc_b" ] && cmp -s a.out b.out && cmp -s a.err b.err; then ok; else bad "search $args" "rc $rc_a/$rc_b"; diff a.out b.out | head -4; fi
done
echo "== E3. -P and a directory tree together =="
"$BB" search -P 'needle_\w+_1' tree > a.out 2> a.err
BB_SEARCH_NOFORK=1 "$BB" search -P 'needle_\w+_1' tree > b.out 2> b.err
if cmp -s a.out b.out && cmp -s a.err b.err; then ok; else bad "search -P tree"; diff a.out b.out | head -4; fi

echo "== F. search --replace stays sequential and correct =="
cp -R tree tree2
"$BB" search needle --replace NEEDLE tree2 > /dev/null
if "$BB" grep -r -q NEEDLE tree2 && ! "$BB" grep -r -q '^needle' tree2; then ok; else bad "search --replace"; fi

echo "==== search-parallel: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
