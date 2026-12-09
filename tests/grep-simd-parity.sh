#!/bin/bash
# Byte-for-byte parity between grep's block fast path and the reference loop.
#
#   ./tests/grep-simd-parity.sh [busybox]
#
# Every case runs once with the fast path enabled and once with
# BB_GREP_NOFAST=1 (which forces grep_file()), and stdout, stderr and the exit
# status must be identical. That is the whole safety argument for patch 0061:
# the fast path is only allowed to be faster, never different.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
# Both arms must agree, but the exit status is not pinned: busybox's empty
# pattern behaviour comes from the platform regex library (2 on darwin, 0 on
# musl), and this suite is about the two code paths agreeing with each other.
ck_same() { # ck_same NAME ARGS...
	local name="$1"; shift
	"$BB" grep "$@" > out.a 2> err.a; local rc_a=$?
	BB_GREP_NOFAST=1 "$BB" grep "$@" > out.b 2> err.b; local rc_b=$?
	if [ "$rc_a" = "$rc_b" ] && cmp -s out.a out.b && cmp -s err.a err.b; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %-52s rc %s/%s\n' "$name" "$rc_a" "$rc_b"
	fi
}

# Output is compared through files, not $(...): a 300 KB matching line does not
# survive command substitution faithfully, and that would look like a grep bug.
# $1 name, $2 expected exit, $3 "sort" for -r (POSIX leaves that order
# unspecified), $4.. grep arguments.
ck() {
	local name="$1" exp="$2" mode="${3:-exact}"; shift 3
	local rc_a rc_b
	if [ ! -t 0 ]; then
		cat > stdin.$$ 2>/dev/null      # capture once, feed both arms
		"$BB" grep "$@" > out.a 2> err.a < stdin.$$
		rc_a=$?
		BB_GREP_NOFAST=1 "$BB" grep "$@" > out.b 2> err.b < stdin.$$
		rc_b=$?
		rm -f stdin.$$
	else
		"$BB" grep "$@" > out.a 2> err.a
		rc_a=$?
		BB_GREP_NOFAST=1 "$BB" grep "$@" > out.b 2> err.b
		rc_b=$?
	fi
	if [ "$mode" = sort ]; then
		"$BB" sort out.a > out.a.s; "$BB" sort out.b > out.b.s
		mv out.a.s out.a; mv out.b.s out.b
		if [ "$rc_a" != "$rc_b" ] || ! cmp -s out.a out.b || ! cmp -s err.a err.b; then
			fail=$((fail+1))
			printf 'FAIL %-52s (sorted compare) rc %s/%s\n' "$name" "$rc_a" "$rc_b"
			diff out.a out.b | head -6
		else
			pass=$((pass+1))
		fi
	elif [ "$rc_a" != "$rc_b" ] || ! cmp -s out.a out.b || ! cmp -s err.a err.b; then
		fail=$((fail+1))
		printf 'FAIL %-52s rc %s/%s\n' "$name" "$rc_a" "$rc_b"
		diff out.a out.b | head -6
		diff err.a err.b | head -4
	else
		pass=$((pass+1))
	fi
	if [ "$rc_a" != "$exp" ]; then
		fail=$((fail+1))
		printf 'FAIL %-52s exit %s want %s\n' "$name" "$rc_a" "$exp"
	fi
}

# ---------------------------------------------------------------- fixtures
"$BB" seq 1 20000 > big.txt
printf 'alpha\nbeta\ngamma\nBETA\n' > small.txt
printf 'no newline at end' > nonl.txt
printf '' > empty.txt
"$BB" sh -c 'i=0; while [ $i -lt 400 ]; do echo "line $i posix_spawn_$i(kqueue$i)"; i=$((i+1)); done' > mid.txt
"$BB" sh -c 'i=0; while [ $i -lt 50 ]; do echo "x$i-abcdefghij"; i=$((i+1)); done' > lit.txt
"$BB" sh -c 'i=0; while [ $i -lt 30000 ]; do printf "abcdefghij"; i=$((i+1)); done' > oneline.txt
printf 'a\n\nb\n\n\nc\n' > blank.txt
printf 'POSIX\nposix\nPoSiX\n' > case.txt
mkdir -p dir/sub
printf 'needle here\n' > dir/a.txt
printf 'nothing\n' > dir/b.txt
printf 'needle deep\n' > dir/sub/c.txt
printf 'needle hidden\n' > dir/.hidden

echo "== A. literal and regex, plain =="
ck "literal-posix"           0 exact posix mid.txt
ck "literal-beta"            0 exact beta small.txt
ck "literal-absent"          1 exact zzzz small.txt
ck "regex-anchored"          0 exact '^line 1 ' mid.txt
# both forms hit the required-literal path: prefix "posix_spawn" plus regexec()
# verification, which is the non-pure branch of the fast scanner
ck "regex-class BRE paren"   0 exact 'posix_spawn_[0-9]*(' mid.txt
ck "regex-class ERE"         0 exact -E 'posix_spawn_[0-9]*\(' mid.txt
ck "regex-dot-star"          0 exact 'line 1.*kqueue' mid.txt
ck "ere-alternation"         0 exact -E 'kqueue1[0-9]|posix_spawn_7 ' mid.txt
ck "empty-file"              1 exact posix empty.txt
ck "no-trailing-newline"     1 exact needle nonl.txt
ck_same "empty-pattern (both paths agree)" '' small.txt

echo "== B. counts, names, quiet, limits =="
ck "count"                   0 exact -c posix mid.txt
ck "count-zero"              1 exact -c zzzz small.txt
ck "count-multi-files"       0 exact -c posix mid.txt small.txt
ck "list-matches"            0 exact -l posix mid.txt small.txt
ck "list-non-matches"        0 exact -L posix dir/a.txt dir/b.txt
ck "quiet-hit"               0 exact -q posix mid.txt
ck "quiet-miss"              1 exact -q zzzz mid.txt
ck "-m 3"                    0 exact -m 3 posix mid.txt
ck "-m 1 -c"                 0 exact -m 1 -c posix mid.txt

echo "== C. line numbers and filename decoration =="
ck "-n"                      0 exact -n beta small.txt
ck "-n counts"               0 exact -n -c beta small.txt
ck "-H"                      0 exact -H beta small.txt
ck "-h multi"                0 exact -h beta small.txt case.txt
ck "multi files"             0 exact beta small.txt case.txt

echo "== D. case folding =="
ck "-i literal"              0 exact -i posix case.txt
ck "-i -F"                   0 exact -i -F posix case.txt
ck "-i -c"                   0 exact -i -c POSIX case.txt
ck "-i regex"                0 exact -i 'po[a-z]*x' case.txt

echo "== E. multiple patterns =="
ck "-e -e"                   0 exact -e beta -e gamma small.txt
ck "-e -e -c"                0 exact -e beta -e gamma -c small.txt
ck "-F -e -e"                0 exact -F -e beta -e gamma small.txt
ck "two pure literals"       0 exact -e posix -e kqueue mid.txt

echo "== F. whole-line and word modes (must fall back) =="
ck "-x"                      0 exact -x beta small.txt
ck "-w"                      0 exact -w beta small.txt
ck "-v"                      0 exact -v beta small.txt
ck "-o"                      0 exact -o 'posix_spawn_[0-9]*' mid.txt
ck "-A1"                     0 exact -A1 beta small.txt
ck "-B1"                     0 exact -B1 beta small.txt
ck "-C1"                     0 exact -C1 gamma small.txt

echo "== G. block boundaries and long lines =="
ck "match on 256K line"      0 exact abcdefghij oneline.txt
ck "no match on 256K line"   1 exact zzzz oneline.txt
ck "block-crossing tail"     0 exact -n 'posix_spawn_399' mid.txt
ck "blank lines -n"          0 exact -n b blank.txt
ck "blank lines -c"          0 exact -c b blank.txt

echo "== H. recursion and streams =="
ck "recursive"               0 sort -r needle dir
ck "recursive -c"            0 sort -r -c needle dir
ck "recursive dotfile"       0 sort -r hidden dir
ck "stdin pipe"              0 exact beta - < small.txt
ck "stdin no dash"           0 exact beta < small.txt
fifo_pair() {
	local a rc_a b rc_b
	mkfifo fifo
	( printf 'beta\n' > fifo ) &
	a="$("$BB" grep beta fifo 2>&1)"; rc_a=$?
	( printf 'beta\n' > fifo ) &
	b="$(BB_GREP_NOFAST=1 "$BB" grep beta fifo 2>&1)"; rc_b=$?
	wait
	if [ "$rc_a" = "$rc_b" ] && [ "$a" = "$b" ]; then pass=$((pass+1)); else
		fail=$((fail+1)); printf 'FAIL %-52s rc %s/%s\n' fifo "$rc_a" "$rc_b"; fi
}
fifo_pair

echo "== I. -f pattern file =="
printf 'beta\ngamma\n' > pats.txt
ck "-f file"                 0 exact -f pats.txt small.txt
ck "-f file -c"              0 exact -f pats.txt -c small.txt

echo "== J. exit codes =="
ck "no match exit 1"         1 exact zzzz big.txt
ck "match exit 0"            0 exact 19999 big.txt
ck "missing file exit 2"     2 exact posix no-such-file

echo "==== grep-simd-parity: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
