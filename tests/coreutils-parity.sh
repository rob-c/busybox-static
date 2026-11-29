#!/bin/sh
# Coreutils-parity checks for the applets this tree extended: GNU-style date
# strings, cut --complement, seq -f, and ln -r.
#
#   ./tests/coreutils-parity.sh dist/darwin-arm64/bin/busybox
#   docker run --rm -v "$PWD:/w:ro" --entrypoint /bin/sh bb-scratch-linux-arm64 \
#       -c 'sh /w/tests/coreutils-parity.sh /w/dist/linux-arm64/bin/busybox'
#
# Everything is deterministic: dates are pinned with TZ=UTC0 and @epoch bases,
# and ln runs in its own temporary tree, so the result is identical on musl and
# on Darwin's libSystem.
set -u

BB="${1:-}"
[ -n "$BB" ] || { echo "usage: $0 /path/to/busybox" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 2; }

T="${TMPDIR:-/tmp}/cu-parity.$$"
rm -rf "$T"; mkdir -p "$T" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0
fail=0
ck() { # name expected actual
	if [ "$2" = "$3" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
	fi
}
ckrc() { # name expected-rc command...
	n="$1"; want="$2"; shift 2
	"$@" >/dev/null 2>&1
	got=$?
	if [ "$want" = "$got" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s: rc %s, want %s\n' "$n" "$got" "$want"
	fi
}
ckc() { # name needle haystack
	case "$3" in
	*"$2"*) pass=$((pass+1)) ;;
	*) fail=$((fail+1)); printf 'FAIL %s: no "%s" in "%s"\n' "$1" "$2" "$3" ;;
	esac
}
ckf() { # name expected-file actual-file
	if cmp -s "$2" "$3"; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s: files differ\n' "$1"
	fi
}

# ===========================================================================
# date: GNU-style input strings (coreutils)
# ===========================================================================
d() { TZ=UTC0 "$BB" date -u "$@"; }

ck 'date @epoch' 1700000000 "$(d -d @1700000000 +%s)"
ck 'date +1 day' 1700086400 "$(d -d '@1700000000 1 day' +%s)"
ck 'date 2 hours ago' 1699992800 "$(d -d '@1700000000 2 hours ago' +%s)"
ck 'date +1 week' 1700604800 "$(d -d '@1700000000 +1 week' +%s)"
ck 'date 1 month' 2023-12-14 "$(d -d '@1700000000 1 month' +%F)"
ck 'date month overflow' 2023-03-03 "$(d -d '2023-01-31 1 month' +%F)"
ck 'date year overflow' 2021-03-01 "$(d -d '2020-02-29 1 year' +%F)"
ck 'date ISO Z' 1577934245 "$(d -d '2020-01-02T03:04:05Z' +%s)"
ck 'date ISO offset' 1577927045 "$(d -d '2020-01-02 03:04:05 +02:00' +%s)"
ck 'date ISO compact offset' 1577952245 "$(d -d '2020-01-02T03:04:05-0500' +%s)"
ck 'date ISO date only' 1577923200 "$(d -d '2020-01-02' +%s)"
ck 'date ISO fraction' 1577934245 "$(d -d '2020-01-02T03:04:05.123456Z' +%s)"
ck 'date noon' 12:00 "$(d -d noon +%H:%M)"
ck 'date midnight' 00:00 "$(d -d midnight +%H:%M)"
ck 'date today is midnight' \
	"$(( $(d +%s) / 86400 * 86400 ))" "$(d -d today +%s)"
ck 'date yesterday' \
	"$(( $(d +%s) / 86400 * 86400 - 86400 ))" "$(d -d yesterday +%s)"
ck 'date tomorrow' \
	"$(( $(d +%s) / 86400 * 86400 + 86400 ))" "$(d -d tomorrow +%s)"
ck 'date now is close enough' 2 \
	"$(v=$(d -d now +%s); n=$(d +%s); echo $(( (v - n) * (v - n) <= 1 ? 2 : 0 )))"

# legacy layouts must keep working
ck 'date legacy hh:mm:ss' 1577934245 "$(d -d '2020-01-02 03:04:05' +%s)"
ck 'date legacy dotted' 1577934245 "$(d -d '2020.01.02-03:04:05' +%s)"
ck 'date legacy compact' 1577934240 "$(d -d 202001020304 +%s)"
ck 'date legacy time-only today' \
	"$(( $(d +%s) / 86400 * 86400 + 3 * 3600 + 4 * 60 ))" "$(d -d '03:04' +%s)"
ckrc 'date rejects garbage' 1 "$BB" date -d garbage
ckrc 'date rejects impossible month' 1 "$BB" date -d 2020-13-01
ck '-D strptime still wins' 1577934245 \
	"$(d -D '%d/%m/%Y %H:%M:%S' -d '02/01/2020 03:04:05' +%s)"

# -f FILE: one date per line, same parser and same +FMT
printf '@0\n@86400\n2020-01-02T03:04:05Z\n2023-01-31 1 month\n' > dates.txt
ck 'date -f +%s' '0
86400
1577934245
1677801600' "$(d -f dates.txt +%s)"
ck 'date -f +%F' '1970-01-01
1970-01-02
2020-01-02
2023-03-03' "$(d -f dates.txt +%F)"
ck 'date -f stdin' 0 "$(printf '@0\n' | TZ=UTC0 "$BB" date -u -f - +%s)"
ckrc 'date -f missing file fails' 1 "$BB" date -f nope.zzz
printf 'garbage\n' > bad-dates.txt
ckrc 'date -f dies on an invalid line' 1 "$BB" date -f bad-dates.txt +%s
ckrc 'date -d and -f are exclusive' 1 "$BB" date -d @0 -f dates.txt +%s

# RFC-3339 and --iso-8601, GNU spellings
ck 'date --rfc-3339=date' 1970-01-01 "$(d --rfc-3339=date -d @0)"
ck 'date --rfc-3339=seconds' '1970-01-01 00:00:00+00:00' "$(d --rfc-3339=seconds -d @0)"
ck 'date --rfc-3339=ns' '1970-01-01 00:00:00.000000000+00:00' "$(d --rfc-3339=ns -d @0)"
ck 'date --iso-8601' 1970-01-01 "$(d --iso-8601 -d @0)"
ck 'date --iso-8601=seconds' '1970-01-01T00:00:00+00:00' "$(d --iso-8601=seconds -d @0)"
ckrc 'date --rfc-3339 rejects a bad spec' 1 "$BB" date --rfc-3339=nope -d @0

# ===========================================================================
# cut: --complement
# ===========================================================================
c() { "$BB" cut "$@"; }
ck 'cut complement field' a:c:d "$(printf 'a:b:c:d\n' | c -d: -f2 --complement)"
ck 'cut complement range' a "$(printf 'a:b:c:d\n' | c -d: -f2- --complement)"
ck 'cut complement char' ade "$(printf 'abcde\n' | c -c2-3 --complement)"
ck 'cut complement byte' bde "$(printf 'abcde\n' | c -b1,3 --complement)"
ck 'cut complement overlap' d:e "$(printf 'a:b:c:d:e\n' | c -d: -f1-2,2-3 --complement)"
ck 'cut complement whole line is one empty line' 1 \
	"$(printf 'a:b:c\n' | c -d: -f1- --complement | wc -c | tr -d ' ')"
ck 'cut complement two fields' a:d "$(printf 'a:b:c:d\n' | c -d: -f2,3 --complement)"
ck 'cut output-delimiter' a,c "$(printf 'a:b:c\n' | c -d: -f1,3 -O,)"
ck 'cut plain field' b "$(printf 'a:b:c\n' | c -d: -f2)"
ck 'cut plain range' bc "$(printf 'abcde\n' | c -c2-3)"
ck 'cut regex mode' b "$(printf 'a1b22c\n' | c -d '[0-9]+' -F2)"

# ===========================================================================
# seq: -f FORMAT
# ===========================================================================
ck 'seq -f width' '1.0
2.0
3.0' "$("$BB" seq -f '%03.1f' 1 1 3)"
ck 'seq -f prefix' 'x1
x2' "$("$BB" seq -f 'x%g' 2)"
ck 'seq -f literal percent' '100% 1
100% 2' "$("$BB" seq -f '100%% %g' 1 2)"
ck 'seq -f with separator' '1,2,3' "$("$BB" seq -s, -f '%g' 1 3)"
ck 'seq -f ignores width padding' '1
2' "$("$BB" seq -f '%g' 1 2)"
ck 'seq -w unchanged' '08
09
10' "$("$BB" seq -w 8 10)"
ck 'seq --equal-width alias' '08
09
10' "$("$BB" seq --equal-width 8 10)"
ck 'seq --separator alias' '1:2:3' "$("$BB" seq --separator=: 1 3)"
ck 'seq float step' '1.5
2.0' "$("$BB" seq 1.5 0.5 2)"
ckrc 'seq -f rejects %d' 1 "$BB" seq -f '%d' 1 3
ckrc 'seq -f rejects two conversions' 1 "$BB" seq -f '%g%g' 1 2
ckrc 'seq -f rejects a format with no directive' 1 "$BB" seq -f plain 1
ckrc 'seq -f and -w conflict' 1 "$BB" seq -w -f '%g' 1 3

# ===========================================================================
# uniq: -D (all duplicate lines, not just the first of each group)
# ===========================================================================
printf 'a\na\nb\nc\nc\nc\n' > u.txt
ck 'uniq -D' 'a
a
c
c
c' "$("$BB" uniq -D u.txt)"
ck 'uniq -D -c' '      2 a
      2 a
      3 c
      3 c
      3 c' "$("$BB" uniq -D -c u.txt)"
ck 'uniq -d unchanged' 'a
c' "$("$BB" uniq -d u.txt)"
ck 'uniq -u unchanged' b "$("$BB" uniq -u u.txt)"
ck 'uniq -D with no duplicates' '' "$(printf 'a\nb\n' | "$BB" uniq -D)"

# ===========================================================================
# dd: status=progress (one CR-terminated line per second on stderr)
# ===========================================================================
( printf a; sleep 1.2; printf b ) | "$BB" dd of=/dev/null bs=1 status=progress 2>dd.err
ck 'dd status=progress exit' 0 "$?"
ckc 'dd status=progress line' 'bytes' "$(cat dd.err)"
ckc 'dd status=progress copied' 'copied' "$(cat dd.err)"
( printf a; sleep 1.2; printf b ) | "$BB" dd of=/dev/null bs=1 status=none 2>dd2.err
ck 'dd status=none keeps stderr empty' 0 "$(wc -c <dd2.err | tr -d ' ')"
ck 'dd status=progress accepted' 0 "$("$BB" dd if=/dev/null of=/dev/null status=progress 2>/dev/null; echo $?)"

# ===========================================================================
# ls: --time-style (no option bit left, so it is peeled off argv)
# ===========================================================================
mkdir -p lst
printf x > lst/new
printf y > lst/old
touch -t 202001020304.05 lst/old
ckc 'ls --time-style=long-iso' '2020-01-02 03:04' "$("$BB" ls -l --time-style=long-iso lst)"
ckc 'ls --time-style with a space' '2020-01-02 03:04' "$("$BB" ls -l --time-style long-iso lst)"
ckc 'ls --time-style=iso old file shows year' '2020-01-02' "$("$BB" ls -l --time-style=iso lst)"
ckc 'ls --time-style=+FMT' '2020/01/02' "$("$BB" ls -l --time-style='+%Y/%m/%d' lst)"
ckc 'ls --time-style=full-iso' '2020-01-02 03:04:05' "$("$BB" ls -l --time-style=full-iso lst)"
ckc 'ls default style unchanged' 'Jan  2  2020' "$(TZ=UTC0 "$BB" ls -l lst)"
ckrc 'ls --time-style rejects a bad style' 1 "$BB" ls -l --time-style=nope lst

# ===========================================================================
# ln: -r (relative symlinks)
# ===========================================================================
mkdir -p tree/d1/d2
printf 'data\n' > tree/b
l() { "$BB" ln "$@"; }
l -s -r "$T/tree/b" "$T/tree/rel"
ck 'ln -r same dir' b "$(readlink tree/rel)"
l -s -r "$T/tree/b" tree/d1/d2/l
ck 'ln -r two levels' ../../b "$(readlink tree/d1/d2/l)"
(cd tree && l -s -r b d1/l2)
ck 'ln -r relative target' ../b "$(readlink tree/d1/l2)"
l -s -r "$T/tree/b" tree/d1/abs
ck 'ln -r absolute target' ../b "$(readlink tree/d1/abs)"
l -s -r "$T/nope" tree/dangling
ck 'ln -r dangling target' ../nope "$(readlink tree/dangling)"
ck 'ln -r link resolves' data "$(cat tree/d1/d2/l)"
ckrc 'ln -r without -s fails' 1 "$BB" ln -r tree/b tree/hard
l -s "$T/tree/b" tree/plain
ck 'ln -s unchanged' "$T/tree/b" "$(readlink tree/plain)"
l -s --relative "$T/tree/b" tree/rel-long
ck 'ln --relative alias' b "$(readlink tree/rel-long)"
ck 'ln -r does not touch hard links' 0 "$("$BB" ln tree/b tree/hard2 2>/dev/null; "$BB" ln tree/b tree/hard3; [ "$("$BB" stat -c %i tree/hard2)" = "$("$BB" stat -c %i tree/hard3)" ] && echo 0 || echo 1)"

echo
echo "==== $pass passed, $fail failed ===="
[ "$fail" -eq 0 ]
