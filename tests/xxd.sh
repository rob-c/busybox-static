#!/bin/bash
# xxd conformance: every option this build advertises, byte for byte, plus the
# reverse path and the offset edge cases that have broken before.
#
#   ./tests/xxd.sh dist/darwin-arm64/bin/busybox
#   ./tests/xxd.sh dist/linux-arm64/bin/busybox --ref /usr/bin/xxd
#
# Without --ref the suite is self-contained: the expected bytes are in this
# file. With --ref it also runs a differential matrix against a reference xxd
# (vim's, V1.10 or later) and fails on any divergence that is not in the
# known-gap list below.
#
# What "supported" means here is what the applet advertises: -r -i -ps -g -c
# -l -s -o, on a file or stdin. Options vim's xxd has and this one does not
# (-u -b -e -E -d -C -n -R -v) are reported as GAP, not as failures; so are the
# few places where this build is deliberately stricter or looser than vim.
#
# Exit status: 1 if any supported check fails, 0 otherwise.
set -u

BB="${1:-}"
[ -n "$BB" ] || { echo "usage: $0 /path/to/busybox [--ref /path/to/xxd]" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 2; }
REF=""
if [ "${2:-}" = "--ref" ]; then
	REF="${3:-}"
	[ -n "$REF" ] || { echo "--ref needs a path" >&2; exit 2; }
fi

T="${TMPDIR:-/tmp}/xxd-test.$$"
rm -rf "$T"; mkdir -p "$T" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0 gaps=0

ck() { # name expected actual
	if [ "$2" = "$3" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s\n' "$1"
		printf '  expected: %s\n' "$(printf '%s' "$2" | head -4 | tr '\n' '|')"
		printf '  actual:   %s\n' "$(printf '%s' "$3" | head -4 | tr '\n' '|')"
	fi
}
ckrc() { # name expected-rc command...
	local_name="$1"; local_want="$2"; shift 2
	"$@" >/dev/null 2>&1
	local_got=$?
	if [ "$local_want" = "$local_got" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s: rc %s, want %s\n' "$local_name" "$local_got" "$local_want"
	fi
}
# `cmp` is not in every distro (almalinux:9 has no diffutils), so fall back to
# the busybox under test rather than reporting 23 spurious round-trip failures
same() {
	if command -v cmp >/dev/null 2>&1; then cmp -s "$1" "$2"
	else "$BB" cmp -s "$1" "$2"; fi
}
ckf() { # name expected-file actual-file
	if same "$2" "$3"; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s: %s vs %s bytes differ\n' "$1" "$(wc -c <"$2" | tr -d ' ')" "$(wc -c <"$3" | tr -d ' ')"
	fi
}
gap() { gaps=$((gaps+1)); printf 'GAP  %s\n' "$1"; }

# ---- fixtures -------------------------------------------------------------
printf 'AB\000CD\177\200\377\n' > fx.bin                     # 9 bytes, high half
printf 'The quick brown fox jumps over the lazy dog.\n' > txt.bin
printf '0123456789ABCDEF' > b16.bin
printf '0123456789ABCDEF0123456789ABCDEF' > b32.bin
dd if=/dev/zero of=zeros.bin bs=64 count=1 2>/dev/null
cp fx.bin 9lives.bin
: > empty.bin

# ---- the applet is there and advertises the surface -----------------------
if "$BB" --list 2>/dev/null | grep -qx xxd; then pass=$((pass+1)); else
	fail=$((fail+1)); echo 'FAIL xxd missing from --list'
fi
help="$("$BB" xxd --help 2>&1)"
case "$help" in
	*-r*) pass=$((pass+1)) ;;
	*) fail=$((fail+1)); echo 'FAIL --help does not mention -r' ;;
esac
case "$help" in
	*-ps*) pass=$((pass+1)) ;;
	*) fail=$((fail+1)); echo 'FAIL --help does not mention -ps' ;;
esac

# ---- dump goldens ---------------------------------------------------------
ck 'default' \
'00000000: 4142 0043 447f 80ff 0a                   AB.CD....' \
"$("$BB" xxd fx.bin)"

ck '-g1' \
'00000000: 41 42 00 43 44 7f 80 ff 0a                       AB.CD....' \
"$("$BB" xxd -g1 fx.bin)"

ck '-c4 -g2' \
'00000000: 4142 0043  AB.C
00000004: 447f 80ff  D...
00000008: 0a         .' \
"$("$BB" xxd -c4 -g2 fx.bin)"

ck '-c0 is the default width' \
"$("$BB" xxd fx.bin)" \
"$("$BB" xxd -c0 fx.bin)"

ck '-g0 groups nothing' \
"$("$BB" xxd -g32 fx.bin)" \
"$("$BB" xxd -g0 fx.bin)"

ck '-g larger than the line' \
'00000000: 41420043447f80ff0a                AB.CD....' \
"$("$BB" xxd -g32 fx.bin)"

ck '41-byte ASCII file' \
'00000000: 5468 6520 7175 6963 6b20 6272 6f77 6e20  The quick brown 
00000010: 666f 7820 6a75 6d70 7320 6f76 6572 2074  fox jumps over t
00000020: 6865 206c 617a 7920 646f 672e 0a         he lazy dog..' \
"$("$BB" xxd txt.bin)"

ck '64 NULs' \
'00000000: 0000 0000 0000 0000 0000 0000 0000 0000  ................
00000010: 0000 0000 0000 0000 0000 0000 0000 0000  ................
00000020: 0000 0000 0000 0000 0000 0000 0000 0000  ................
00000030: 0000 0000 0000 0000 0000 0000 0000 0000  ................' \
"$("$BB" xxd zeros.bin)"

ck 'empty file' '' "$("$BB" xxd empty.bin)"
ck 'stdin equals file' "$("$BB" xxd fx.bin)" "$("$BB" xxd < fx.bin)"

# ---- plain and include styles --------------------------------------------
ck '-p' '41420043447f80ff0a' "$("$BB" xxd -p fx.bin)"
ck '-ps is -p' "$("$BB" xxd -p fx.bin)" "$("$BB" xxd -ps fx.bin)"
ck '-ps -c0 is -p' "$("$BB" xxd -p fx.bin)" "$("$BB" xxd -ps -c0 fx.bin)"
ck '-p ignores -g' "$("$BB" xxd -p fx.bin)" "$("$BB" xxd -p -g4 fx.bin)"
ck '-p -c4' '41420043
447f80ff
0a' "$("$BB" xxd -p -c4 fx.bin)"
ck '-pc15 spelling' "$("$BB" xxd -p -c15 fx.bin)" "$("$BB" xxd -pc15 fx.bin)"

ck '-i' \
'unsigned char fx_bin[] = {
  0x41, 0x42, 0x00, 0x43, 0x44, 0x7f, 0x80, 0xff, 0x0a,
};
unsigned int fx_bin_len = 9;' \
"$("$BB" xxd -i fx.bin)"

ck '-i -c4' \
'unsigned char fx_bin[] = {
  0x41, 0x42, 0x00, 0x43,
  0x44, 0x7f, 0x80, 0xff,
  0x0a,
};
unsigned int fx_bin_len = 9;' \
"$("$BB" xxd -i -c4 fx.bin)"

ck '-i stdin has no declaration' \
'  0x41, 0x42, 0x00, 0x43, 0x44, 0x7f, 0x80, 0xff, 0x0a,' \
"$("$BB" xxd -i < fx.bin)"

ck '-i name from a leading digit' 'unsigned char __9lives_bin[] = {' \
"$("$BB" xxd -i 9lives.bin | head -1)"

ck '-i empty' \
'unsigned char empty_bin[] = {
};
unsigned int empty_bin_len = 0;' \
"$("$BB" xxd -i empty.bin)"

# ---- window: -l -s -o -----------------------------------------------------
ck '-l0' '' "$("$BB" xxd -l0 fx.bin)"
ck '-l5' \
'00000000: 4142 0043 44                             AB.CD' \
"$("$BB" xxd -l5 fx.bin)"
ck '-l beyond EOF == whole file' "$("$BB" xxd fx.bin)" "$("$BB" xxd -l999 fx.bin)"
ck '-s4' \
'00000004: 447f 80ff 0a                             D....' \
"$("$BB" xxd -s4 fx.bin)"
ck '-s0' "$("$BB" xxd b16.bin)" "$("$BB" xxd -s0 b16.bin)"
ck '-s beyond EOF prints nothing' '' "$("$BB" xxd -s999 fx.bin)"
ck '-s with -l' \
'00000005: 7f80 ff                                  ...' \
"$("$BB" xxd -s5 -l3 fx.bin)"
ck '-o16' \
'00000010: 4142 0043 447f 80ff 0a                   AB.CD....' \
"$("$BB" xxd -o16 fx.bin)"
ck '-o -16 wraps like vim' \
'fffffffffffffff0: 4142 0043 447f 80ff 0a                   AB.CD....' \
"$("$BB" xxd -o-16 fx.bin)"
ck '-o shifts every line' \
'00000010: 3031 3233 3435 3637 3839 4142 4344 4546  0123456789ABCDEF
00000020: 3031 3233 3435 3637 3839 4142 4344 4546  0123456789ABCDEF' \
"$("$BB" xxd -o16 b32.bin)"

# ---- upper case and relative seeks (coreutils/vim parity) -----------------
printf '\253\315\357\101' > fab.bin
ck '-u' \
'00000000: ABCD EF41                                ...A' \
"$("$BB" xxd -u fab.bin)"
ck '-u -p' 'ABCDEF41' "$("$BB" xxd -p -u fab.bin)"
ck '-u -i' \
'unsigned char fab_bin[] = {
  0XAB, 0XCD, 0XEF, 0X41,
};
unsigned int fab_bin_len = 4;' \
"$("$BB" xxd -i -u fab.bin)"
ck '-s +N is -s N' "$("$BB" xxd -s4 fx.bin)" "$("$BB" xxd -s+4 fx.bin)"
ck '-s -N counts from EOF' \
'00000004: 447f 80ff 0a                             D....' \
"$("$BB" xxd -s-5 fx.bin)"
ck '-s -N larger than the file clamps to 0' "$("$BB" xxd fx.bin)" "$("$BB" xxd -s-999 fx.bin)"
ckrc '-s -N on a pipe fails' 1 "$BB" xxd -s -2

# ---- the exact-EOF regression (dump.c do_skip) ---------------------------
# -s landing exactly on the file size used to re-dump the file from byte 0
# with the address already advanced; -s past EOF was always empty.
ck '-s == size prints nothing' '' "$("$BB" xxd -s9 fx.bin)"
ck '-s == size, block-aligned' '' "$("$BB" xxd -s16 b16.bin)"
ck '-s == size, 32 bytes' '' "$("$BB" xxd -s32 b32.bin)"
ck '-s == size via stdin' '' "$("$BB" xxd -s16 < b16.bin)"
ck '-s past size still empty' '' "$("$BB" xxd -s17 b16.bin)"
ck '-s after the EOF edge: -s8' \
'00000008: 3839 4142 4344 4546 3031 3233 3435 3637  89ABCDEF01234567
00000018: 3839 4142 4344 4546                      89ABCDEF' \
"$("$BB" xxd -s8 b32.bin)"

# ---- reverse: round-trips -------------------------------------------------
for f in empty.bin fx.bin txt.bin b16.bin b32.bin zeros.bin; do
	"$BB" xxd "$f" | "$BB" xxd -r > back.bin
	ckf "round-trip $f" "$f" back.bin
	"$BB" xxd -p "$f" | "$BB" xxd -r -p > back.bin
	ckf "round-trip -p $f" "$f" back.bin
done
# 64 KiB of random-ish bytes: exercises the block buffer, not just one block.
dd if=/dev/zero bs=1024 count=64 2>/dev/null | tr '\0' 'Q' > big.bin
"$BB" xxd big.bin | "$BB" xxd -r > back.bin
ckf 'round-trip 64 KiB' big.bin back.bin

# ---- reverse: fixed dumps -------------------------------------------------
printf '00000000: 4142 4344\n00000010: 4546\n' > gap.dump
printf '00000010: 4142 4344\n00000000: 4546 4748\n' > descend.dump
printf '00000000: 4142\n00000004: 4546\r\n' > crlf.dump
printf '00000000:\t4142\t4344\n' > tabs.dump
printf '00000000 4142 4344\n' > nocolon.dump
printf '00000000: 4A4B 4C4D\n' > upper.dump
printf '00000000: 4142 4344  EFGH\n' > trail.dump
printf '00000000: 6162 6364  abcd\n' > asciihex.dump
printf '00000010:\n' > onlyaddr.dump
printf '00000000: 4142 4344' > nonl.dump

printf 'ABCD\000\000\000\000\000\000\000\000\000\000\000\000EF' > want.bin
"$BB" xxd -r gap.dump > got.bin; ckf 'reverse forward gap' want.bin got.bin

printf 'EFGH\000\000\000\000\000\000\000\000\000\000\000\000ABCD' > want.bin
"$BB" xxd -r descend.dump > got.bin; ckf 'reverse descending offsets' want.bin got.bin

printf 'AB\000\000EF' > want.bin
"$BB" xxd -r crlf.dump > got.bin; ckf 'reverse CRLF dump' want.bin got.bin

printf 'ABCD' > want.bin
"$BB" xxd -r tabs.dump > got.bin; ckf 'reverse tab-separated' want.bin got.bin
"$BB" xxd -r nocolon.dump > got.bin; ckf 'reverse address without colon' want.bin got.bin
"$BB" xxd -r trail.dump > got.bin; ckf 'reverse stops at ASCII column' want.bin got.bin
printf 'abcd' > want.bin
"$BB" xxd -r asciihex.dump > got.bin; ckf 'reverse ASCII column is not hex' want.bin got.bin
ck 'reverse uppercase hex' 'JKLM' "$("$BB" xxd -r upper.dump)"
"$BB" xxd -r onlyaddr.dump > got.bin; ckf 'reverse address-only line' empty.bin got.bin
printf 'ABCD' > want.bin
"$BB" xxd -r nonl.dump > got.bin; ckf 'reverse without trailing newline' want.bin got.bin

printf '00000000: 4142\n00000004: 4546\n' | "$BB" xxd -r | "$BB" xxd > got.txt
ck 'reverse from a pipe, forward gap' \
'00000000: 4142 0000 4546                           AB..EF' \
"$(cat got.txt)"

awk 'BEGIN{printf "00000000: "; for(i=0;i<20000;i++) printf "41"; print ""}' > long.dump
"$BB" xxd -r long.dump > got.bin
ck 'reverse 20 KB single line' 20000 "$(wc -c <got.bin | tr -d ' ')"
ck 'reverse 20 KB content' 0 "$(tr -d 'A' <got.bin | wc -c | tr -d ' ')"
ck 'reverse nibble pair joined across lines' 'AB' \
"$(printf '4\n1 42' | "$BB" xxd -r -p)"

printf '00000000: 4142 4344\n' > s.dump
"$BB" xxd -r -s16 s.dump > got.bin
ck 'reverse -s16 shifts the address' 20 "$(wc -c <got.bin | tr -d ' ')"

# ---- errors ---------------------------------------------------------------
"$BB" xxd nope.zzz >/dev/null 2>err.txt
ckrc 'missing file fails' 1 "$BB" xxd nope.zzz
case "$(cat err.txt)" in
	*nope.zzz*) pass=$((pass+1)) ;;
	*) fail=$((fail+1)); echo 'FAIL missing-file message does not name the file' ;;
esac
ckrc 'unknown option fails' 1 "$BB" xxd -Q fx.bin
ckrc 'bad -c fails' 1 "$BB" xxd -c abc fx.bin
ckrc 'bad -s fails' 1 "$BB" xxd -s abc fx.bin
"$BB" xxd fx.bin out.hex
ck 'outfile form writes the dump' "$("$BB" xxd -o0 fx.bin)" "$(cat out.hex)"
ck 'outfile form keeps stdout empty' '' "$("$BB" xxd fx.bin out2.hex)"
"$BB" xxd -p fx.bin out3.hex
ck 'outfile form with -p' "$("$BB" xxd -p fx.bin)" "$(cat out3.hex)"
"$BB" xxd fx.bin out4.hex; "$BB" xxd -r out4.hex back.bin
ckf 'outfile form round-trips through -r' fx.bin back.bin
ckrc 'three names is still a usage error' 1 "$BB" xxd fx.bin out.hex extra

# ---- known gaps (reported, not failed) -----------------------------------
for o in -b -e -E -d -C -v; do
	if "$BB" xxd "$o" fx.bin >/dev/null 2>&1; then
		gap "$o now works: update this list"
	else
		gap "$o unsupported (vim xxd has it)"
	fi
done
case "$("$BB" xxd -a zeros.bin 2>/dev/null)" in
	*\**|'') pass=$((pass+1)) ;;
	*) gap '-a accepted but autoskip is not implemented (no "*" for NUL runs)' ;;
esac
if printf '\n00000000: 4142\n' | "$BB" xxd -r >/dev/null 2>&1; then pass=$((pass+1)); else gap '-r dies on a blank line (vim ignores it)'; fi
if printf '*\n00000000: 4142\n' | "$BB" xxd -r >/dev/null 2>&1; then pass=$((pass+1)); else gap '-r does not understand the "*" autoskip line'; fi
"$BB" xxd -i nope.zzz >i.out 2>/dev/null
if [ -s i.out ]; then gap '-i prints the declaration before the open fails, so a failed -i leaves a half-written .c'; fi
"$BB" xxd / >/dev/null 2>/dev/null
[ $? -eq 0 ] && gap 'reading a directory reports the error but exits 0 (vim exits 2)'

# ---- optional differential run against a reference xxd -------------------
if [ -n "$REF" ]; then
	for c in "" "-g1" "-g3" "-c1" "-c3" "-c8 -g4" "-c17" "-c256" "-g32" \
		 "-l0" "-l1" "-l15" "-l16" "-l17" "-s0" "-s1" "-s15" "-s16" "-s17" "-s1000" \
		 "-o16" "-o-16" "-o0x100000000" "-p" "-ps" "-p -c1" "-p -c15" "-p -c0"; do
		# shellcheck disable=SC2086
		if [ "$("$BB" xxd $c b32.bin 2>&1)" = "$("$REF" $c b32.bin 2>&1)" ]; then
			pass=$((pass+1))
		else
			fail=$((fail+1)); echo "FAIL --ref dump [$c] differs"
		fi
	done
	for d in gap.dump descend.dump crlf.dump tabs.dump nocolon.dump upper.dump trail.dump asciihex.dump nonl.dump; do
		"$BB" xxd -r "$d" > a.bin 2>/dev/null
		"$REF" -r "$d" > b.bin 2>/dev/null
		ckf "--ref reverse $d" b.bin a.bin
	done
fi

# ---- summary --------------------------------------------------------------
echo
echo "==== $pass passed, $fail failed, $gaps known gaps ===="
[ "$fail" -eq 0 ]
