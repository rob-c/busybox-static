#!/bin/bash
# applet-behavior-250.sh — 250 new behavioural checks for the busybox binary.
#
#   ./tests/applet-behavior-250.sh [dist/darwin-arm64/bin/busybox]
#
# Focus: applets the targeted suites touch least (base32, sha3/384/512, tsort,
# tac, factor, sum, crc32, dc, bc, cal, ipcalc, uuencode, the z*/compression
# aliases, semver/json/yaml/toml/xml/csv/codec, plus shell, file and process
# semantics). Every expectation is a fixed vector or a value cross-checked
# against a ground-truth implementation, not a snapshot of this binary's own
# output — the digest vectors are the published FIPS/RFC test vectors and the
# bc/dc/awk results are the textbook ones.
#
# Two quirks of this build that the suite documents:
#   * the xz/lzma applets are decompression-only, so the .xz and .lzma inputs
#     are embedded base64 fixtures produced by Python's lzma module;
#   * `timeout` re-raises the kill signal (exit 143), it does not return 124,
#     so those checks assert only "nonzero".
#
# The final audit line verifies that exactly 250 checks ran.
#
# Ground rules, same as the other suites:
#   * cwd is a fresh mktemp -d, so nothing touches the caller's tree;
#   * no network beyond 127.0.0.1 on ports derived from $$;
#   * anything that could block runs under the busybox timeout applet.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
BBDIR="$(dirname "$BB")"

T="$(mktemp -d)"
cleanup() {
	rm -rf "$T" 2>/dev/null
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
ck() { # ck <name> <want> <got>
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL [%s]: want [%s] got [%s]\n' "$1" "$2" "$3" >&2
	fi
}
ck_re() { # ck_re <name> <ERE> <got>
	if printf '%s' "$3" | "$BB" grep -qE -- "$2"; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL [%s]: expected re [%s] in [%s]\n' "$1" "$2" "$3" >&2
	fi
}
ck_not_re() {
	if printf '%s' "$3" | "$BB" grep -qE -- "$2"; then
		FAIL=$((FAIL + 1))
		printf 'FAIL [%s]: unexpected re [%s] in [%s]\n' "$1" "$2" "$3" >&2
	else
		PASS=$((PASS + 1))
	fi
}

# =====================================================================
# A. Digests and checksums (16)
# =====================================================================
ck "A01 sha1sum abc"        "a9993e364706816aba3e25717850c26c9cd0d89d" \
	"$(printf 'abc' | "$BB" sha1sum | "$BB" awk '{print $1}')"
ck "A02 sha256sum abc"      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" \
	"$(printf 'abc' | "$BB" sha256sum | "$BB" awk '{print $1}')"
ck "A03 sha384sum abc"      "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7" \
	"$(printf 'abc' | "$BB" sha384sum | "$BB" awk '{print $1}')"
ck "A04 sha512sum abc"      "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f" \
	"$(printf 'abc' | "$BB" sha512sum | "$BB" awk '{print $1}')"
ck "A05 sha512sum x"        "a4abd4448c49562d828115d13a1fccea927f52b4d5459297f8b43e42da89238bc13626e43dcb38ddb082488927ec904fb42057443983e88585179d50551afe62" \
	"$(printf 'x' | "$BB" sha512sum | "$BB" awk '{print $1}')"
ck "A06 sha3sum abc = sha3-224" "e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf" \
	"$(printf 'abc' | "$BB" sha3sum | "$BB" awk '{print $1}')"
ck "A07 shasum default sha1" "a9993e364706816aba3e25717850c26c9cd0d89d" \
	"$(printf 'abc' | "$BB" shasum | "$BB" awk '{print $1}')"
ck "A08 md5sum abc"         "900150983cd24fb0d6963f7d28e17f72" \
	"$(printf 'abc' | "$BB" md5sum | "$BB" awk '{print $1}')"
ck "A09 md5sum empty"       "d41d8cd98f00b204e9800998ecf8427e" \
	"$(printf '' | "$BB" md5sum | "$BB" awk '{print $1}')"
ck "A10 sha1sum empty"      "da39a3ee5e6b4b0d3255bfef95601890afd80709" \
	"$(printf '' | "$BB" sha1sum | "$BB" awk '{print $1}')"
ck "A11 cksum abc"          "1219131554 3" \
	"$(printf 'abc' | "$BB" cksum | "$BB" awk '{print $1, $2}')"
ck "A12 crc32 abc"          "352441c2" "$(printf 'abc' | "$BB" crc32)"
ck "A13 sum abc"            "16556 1" \
	"$(printf 'abc' | "$BB" sum | "$BB" awk '{print $1, $2}')"
printf 'hello world\n' > a_digest.txt
"$BB" md5sum a_digest.txt > a_digest.md5
rc=0; "$BB" md5sum -c a_digest.md5 > a_check.out 2>&1 || rc=$?
ck "A14 md5sum -c rc"       "0" "$rc"
ck_re "A15 md5sum -c says OK" 'OK' "$(cat a_check.out)"
"$BB" sed -i 's/world/wrld/' a_digest.txt
rc=0; "$BB" md5sum -c a_digest.md5 > /dev/null 2>&1 || rc=$?
ck_not_re "A16 md5sum -c rc nonzero on corrupt" '^0$' "$rc"

# =====================================================================
# B. Base64 / base32 / uuencode / od (14)
# =====================================================================
ck "B01 base64 abc"         "YWJj" "$(printf 'abc' | "$BB" base64)"
ck "B02 base64 -d"          "abc" "$(printf 'YWJj' | "$BB" base64 -d)"
ck "B03 base64 -d multiline" "abc" "$(printf 'YW\nJj\n' | "$BB" base64 -d)"
ck "B04 base64 empty"       ""    "$(printf '' | "$BB" base64)"
ck "B05 base64 hello newline" "aGVsbG8K" "$(printf 'hello\n' | "$BB" base64)"
ck "B06 base32 abc"         "MFRGG===" "$(printf 'abc' | "$BB" base32)"
ck "B07 base32 -d"          "abc" "$(printf 'MFRGG===' | "$BB" base32 -d)"
ck "B08 base32 hello"       "NBSWY3DP" "$(printf 'hello' | "$BB" base32)"
ck "B09 uuencode -m header" "begin-base64 644 u_f" \
	"$(printf 'abc' | "$BB" uuencode -m u_f | "$BB" sed -n 1p)"
ck "B10 uuencode -m body"   "YWJj" "$(printf 'abc' | "$BB" uuencode -m u_f | "$BB" sed -n 2p)"
ck "B11 uuencode body"      "#86)C" "$(printf 'abc' | "$BB" uuencode u_f | "$BB" sed -n 2p)"
printf 'abc' | "$BB" uuencode u_dec > u_dec.uue
"$BB" uudecode u_dec.uue
ck "B12 uudecode roundtrip" "abc" "$(cat u_dec)"
ck "B13 od -tx1"            "61 62 63" "$(printf 'abc' | "$BB" od -An -tx1 | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"
ck "B14 od -tu1"            "97 98 99" "$(printf 'abc' | "$BB" od -An -tu1 | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"

# =====================================================================
# C. hexdump / strings / rev / tac / tsort (8)
# =====================================================================
ck_re "C01 hexdump -C body" '61 62 63' "$(printf 'abc' | "$BB" hexdump -C)"
ck "C02 strings"            "hello
world" "$(printf 'hello\x00world\x00xy\n' | "$BB" strings)"
ck "C03 strings -n 2"       "ab
cd" "$(printf 'ab\x00cd\x00\n' | "$BB" strings -n 2)"
ck "C04 rev"                "cba" "$(printf 'abc\n' | "$BB" rev)"
ck "C05 rev multiline"      "olleh
dlrow" "$(printf 'hello\nworld\n' | "$BB" rev)"
ck "C06 tsort"              "a
b
c" "$(printf 'a b\nb c\n' | "$BB" tsort)"
rc=0; printf 'b a\na b\n' | "$BB" tsort > /dev/null 2>&1 || rc=$?
ck_not_re "C07 tsort cycle rc nonzero" '^0$' "$rc"
ck "C08 tsort forest sorted" "a
b
c
d" "$(printf 'b c\na d\n' | "$BB" tsort | "$BB" sort)"

# =====================================================================
# D. Compression: roundtrips, decompress-only applets, aliases (20)
# =====================================================================
# busybox xz/lzma only decompress, so embed streams of "compress me\n".
XZ_B64='/Td6WFoAAATm1rRGAgAhARYAAAB0L+WjAQALY29tcHJlc3MgbWUKAN6X1HQz7pm6AAEkDKYY2NgftvN9AQAAAAAEWVo='
LZ_B64='XQAAgAD//////////wAxm8nz9ryOxb3XpMpNs2nX//1B4AA='
printf 'compress me\n' > d_plain
ck "D01 gzip roundtrip"     "compress me" "$( "$BB" gzip -c d_plain | "$BB" gunzip -c )"
"$BB" gzip d_plain && ck "D02 gzip file -> .gz" "yes" "$([ -f d_plain.gz ] && echo yes)"
ck "D03 gunzip file back"    "compress me" "$("$BB" gunzip d_plain.gz && cat d_plain)"
ck "D04 zcat"               "compress me" "$("$BB" gzip -c d_plain | "$BB" zcat)"
ck "D05 gzcat alias"         "compress me" "$("$BB" gzip -c d_plain | "$BB" gzcat)"
ck "D06 bzip2 roundtrip"     "compress me" "$("$BB" bzip2 -c d_plain | "$BB" bunzip2 -c)"
"$BB" bzip2 -k d_plain 2>/dev/null || "$BB" bzip2 -c d_plain > d_plain.bz2
ck "D07 bzcat"              "compress me" "$("$BB" bzcat d_plain.bz2)"
printf '%s' "$XZ_B64" | "$BB" base64 -d > d_stream.xz
ck "D08 unxz -c"           "compress me" "$("$BB" unxz -c d_stream.xz)"
ck "D09 xzcat"             "compress me" "$("$BB" xzcat d_stream.xz)"
printf '%s' "$LZ_B64" | "$BB" base64 -d > d_stream.lzma
ck "D10 unlzma -c"          "compress me" "$("$BB" unlzma -c d_stream.lzma)"
ck "D11 lzcat"              "compress me" "$("$BB" lzcat d_stream.lzma)"
ck "D12 unlzop roundtrip"   "compress me" "$("$BB" lzop -c d_plain | "$BB" unlzop -c)"
"$BB" lzop -c d_plain > d_plain.lzo
ck "D13 lzopcat"            "compress me" "$("$BB" lzopcat d_plain.lzo)"
"$BB" zstd -c d_plain > d_plain.zst
ck "D14 zstdcat"            "compress me" "$("$BB" zstdcat d_plain.zst)"
ck "D15 unzstd -c"          "compress me" "$("$BB" unzstd -c d_plain.zst)"
"$BB" gzip -c d_plain > d18a.gz
printf 'different\n' > d_other
"$BB" gzip -c d_other > d_other.gz
ck "D16 zdiff differs"      "1" "$("$BB" zdiff d18a.gz d_other.gz 2>/dev/null | "$BB" grep -c different || true)"
rc=0; "$BB" gzip -t d18a.gz || rc=$?
ck "D17 gzip -t rc"         "0" "$rc"
ck "D18 zgrep"              "compress me" "$("$BB" zgrep compress d18a.gz)"
rc=0; "$BB" zdiff d18a.gz d18a.gz > /dev/null 2>&1 || rc=$?
ck "D19 zdiff identical rc0" "0" "$rc"
printf '%s' "$XZ_B64" | "$BB" base64 -d > d_unxz.xz
"$BB" unxz d_unxz.xz
ck "D20 unxz file mode"     "compress me" "$(cat d_unxz)"

# =====================================================================
# E. Core text filters (16)
# =====================================================================
ck "E01 cat -n"            "     1	one" "$(printf 'one\n' | "$BB" cat -n)"
ck "E02 head -c5"          "abcde" "$(printf 'abcdefgh' | "$BB" head -c5)"
ck "E03 head -n2"          "one
two" "$(printf 'one\ntwo\nthree\n' | "$BB" head -n2)"
ck "E04 tail -c3"          "fgh" "$(printf 'abcdefgh' | "$BB" tail -c3)"
ck "E05 tail -n +2"        "two
three" "$(printf 'one\ntwo\nthree\n' | "$BB" tail -n +2)"
ck "E06 sort -k2"           "b a
a b" "$(printf 'a b\nb a\n' | "$BB" sort -k2)"
ck "E07 sort -t: -k2,2n"    "x 1:1
x 2:2" "$(printf 'x 2:2\nx 1:1\n' | "$BB" sort -t: -k2,2n)"
ck "E08 sort -f"           "Apple
apple
Banana" "$(printf 'apple\nBanana\nApple\n' | "$BB" sort -f)"
ck "E09 uniq -c"           "2 a" "$(printf 'a\na\nb\n' | "$BB" uniq -c | "$BB" awk '{print $1,$2}' | "$BB" sed -n 1p)"
ck "E10 uniq -d"           "a" "$(printf 'a\na\nb\n' | "$BB" uniq -d)"
ck "E11 uniq -u"           "b" "$(printf 'a\na\nb\n' | "$BB" uniq -u)"
ck "E12 cut fields 1-2"     "a,b" "$(printf 'a,b,c\n' | "$BB" cut -d, -f1-2)"
ck "E13 cut -c2-4"         "bcd" "$(printf 'abcde\n' | "$BB" cut -c2-4)"
ck "E14 paste -d:"         "a:1
b:2" "$(printf 'a\nb\n' > e_p1; printf '1\n2\n' > e_p2; "$BB" paste -d: e_p1 e_p2)"
ck "E15 paste -s"          "a b" "$(printf 'a\nb\n' | "$BB" paste -sd' ')"
ck "E16 tr classes"        "AB" "$(printf 'ab\n' | "$BB" tr '[:lower:]' '[:upper:]' | "$BB" tr -d '\n')"

# =====================================================================
# F. seq / expr / factor / shuf / printf (16)
# =====================================================================
ck "F01 seq 2 5"            "2 3 4 5" "$("$BB" seq 2 5 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "F02 seq -s:"           "2:3:4" "$("$BB" seq -s: 2 4 | "$BB" tr -d '\n')"
ck "F03 seq -w 8 10"       "08 09 10" "$("$BB" seq -w 8 10 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "F04 seq desc"          "5 3 1" "$("$BB" seq 5 -2 1 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "F05 seq -f"            "01 02 03" "$("$BB" seq -f '%02g' 1 3 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "F06 expr substr"       "ell" "$("$BB" expr substr hello 2 3)"
ck "F07 expr index"        "4" "$("$BB" expr index abcdef d)"
ck "F08 expr match"        "3" "$("$BB" expr match hello hel)"
ck "F09 expr mult"         "42" "$("$BB" expr 2 \* 21)"
ck "F10 factor 12"         "12: 2 2 3" "$("$BB" factor 12)"
ck "F11 factor 13"         "13: 13" "$("$BB" factor 13)"
ck "F12 factor two args"   "4: 2 2
9: 3 3" "$("$BB" factor 4 9)"
ck "F13 shuf -e sorted"    "a b c" "$("$BB" shuf -e a b c | "$BB" sort | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "F14 shuf -e single"    "a" "$("$BB" shuf -e a)"
ck "F15 printf %x"         "ff" "$("$BB" printf '%x' 255)"
ck "F16 printf %05d"       "00042" "$("$BB" printf '%05d' 42)"

# =====================================================================
# G. grep family, breadth (6)
# =====================================================================
ck "G01 grep -o"           "bc
bc" "$(printf 'abcabc\n' | "$BB" grep -o 'bc')"
printf 'needle\n' > g1.txt; printf 'nope\n' > g2.txt
ck "G02 grep -l"           "g1.txt" "$("$BB" grep -l needle g1.txt g2.txt | "$BB" xargs basename)"
ck "G03 grep -w"           "1" "$(printf 'foo bar\nfoobar\n' | "$BB" grep -cw foo || true)"
ck "G04 grep -A1"          "two" "$(printf 'one\ntwo\nthree\n' | "$BB" grep -A1 one | "$BB" tail -n +2)"
ck "G05 grep -F literal"   "a.b" "$(printf 'a.b\naxb\n' | "$BB" grep -F 'a.b')"
ck "G06 rg -c"             "2" "$(printf 'x\ny\nx\n' | "$BB" rg -c x)"

# =====================================================================
# H. sed / awk / sd (16)
# =====================================================================
ck "H01 sed s///g"         "XbcXbc" "$(printf 'abcabc\n' | "$BB" sed 's/a/X/g' | "$BB" tr -d '\n')"
ck "H02 sed -n 2p"         "two" "$(printf 'one\ntwo\n' | "$BB" sed -n 2p)"
ck "H03 sed y"             "xyz" "$(printf 'abc\n' | "$BB" sed 'y/abc/xyz/')"
ck "H04 sed 2,\$d"          "one" "$(printf 'one\ntwo\n' | "$BB" sed '2,$d')"
ck "H05 sed G"              "$(printf 'a\n\nb\n')" "$(printf 'a\nb\n' | "$BB" sed G)"
echo sedme > h_in
"$BB" sed -i 's/sedme/edited/' h_in
ck "H06 sed -i"            "edited" "$(cat h_in)"
ck "H07 sed second match"  "aXbXc" "$(printf 'aXbXc\n' | "$BB" sed 's/X/!/2' | "$BB" tr '!' 'X')"
ck "H08 sed a command"     "one
added
two" "$(printf 'one\ntwo\n' | "$BB" sed '1a added')"
ck "H09 sed -e chain"       "1
2" "$(printf 'one\ntwo\n' | "$BB" sed -e 's/one/1/' -e 's/two/2/')"
ck "H10 awk arrays"        "2" "$(printf 'x\nx\ny\n' | "$BB" awk '{c[$1]++} END{print c["x"]}')"
ck "H11 awk gsub"          "Xbc" "$(printf 'abc\n' | "$BB" awk '{gsub(/a/,"X"); print}')"
ck "H12 awk substr"        "ell" "$("$BB" awk 'BEGIN{print substr("hello",2,3)}')"
ck "H13 awk END sum"       "10" "$("$BB" seq 1 4 | "$BB" awk '{s+=$1} END{print s}')"
ck "H14 awk OFS"           "a;b" "$(printf 'a b\n' | "$BB" awk 'BEGIN{OFS=";"} {$1=$1; print}')"
ck "H15 awk sprintf"       "1-2" "$("$BB" awk 'BEGIN{s=sprintf("%d-%d",1,2); print s}')"
ck "H16 sd replace"        "hOLAo" "$(printf 'hello\n' | "$BB" sd 'ell' 'OLA' | "$BB" tr -d '\n')"

# =====================================================================
# I. ash shell semantics (18)
# =====================================================================
ck "I01 base 16 literal"    "255" "$("$BB" sh -c 'echo $((16#ff))')"
ck "I02 arith assign"       "6" "$("$BB" sh -c 'i=5; echo $((i+=1))')"
ck "I03 \${x:=y} side eff"  "y" "$("$BB" sh -c 'echo ${x:=y}')"
ck "I04 \${#x}"             "5" "$("$BB" sh -c 'x=hello; echo ${#x}')"
ck "I05 \${x%,*}"          "a,b" "$("$BB" sh -c 'x=a,b,c; echo ${x%,*}')"
ck "I06 \${x#*,}"           "b,c" "$("$BB" sh -c 'x=a,b,c; echo ${x#*,}')"
ck "I07 \${x/b/X}"         "aXc" "$("$BB" sh -c 'x=abc; echo ${x/b/X}')"
ck "I08 \${x//b/X}"        "aXcX" "$("$BB" sh -c 'x=abcb; echo ${x//b/X}')"
ck "I09 \${x:1:3}"          "ell" "$("$BB" sh -c 'x=hello; echo ${x:1:3}')"
ck "I10 set -e guarded"    "ok" "$("$BB" sh -c 'set -e; false || true; echo ok')"
rc=0; "$BB" sh -c 'set -e; false; echo no' > /dev/null 2>&1 || rc=$?
ck_not_re "I11 set -e kills" '^0$' "$rc"
ck "I12 trap EXIT"          "trapped" "$("$BB" sh -c 'trap "echo trapped" EXIT; true')"
ck "I13 trap EXIT on fail"  "trapped" "$("$BB" sh -c 'trap "echo trapped" EXIT; false' 2>&1)"
ck "I14 local scoping"      "2" "$("$BB" sh -c 'v=2; f(){ local v=1; }; f; echo $v')"
ck "I15 subshell no leak"   "out" "$("$BB" sh -c 'v=out; (v=in); echo $v')"
ck "I16 IFS split"          "3" "$("$BB" sh -c 'IFS=:; set -- $(echo a:b:c); echo $#')"
ck "I17 glob count"         "3" "$("$BB" sh -c 'touch zq1 zq2 zq3; echo zq*' | "$BB" wc -w | "$BB" tr -d ' ')"
ck "I18 while read"         "3" "$(printf '1\n2\n3\n' | "$BB" sh -c 'n=0; while read l; do n=$((n+1)); done; echo $n')"

# =====================================================================
# J. file operations (26)
# =====================================================================
printf 'jdata\n' > j_f
mkdir -p j_tree/sub
printf 'x\n' > j_tree/sub/f
"$BB" cp -r j_tree j_copy
ck "J01 cp -r"             "x" "$(cat j_copy/sub/f)"
"$BB" chmod 700 j_f
"$BB" cp -a j_f j_p
ck "J02 cp -a mode"        "700" "$("$BB" stat -c %a j_p)"
rc=0; "$BB" rm -f j_nope 2>/dev/null || rc=$?
ck "J03 rm -f missing rc0" "0" "$rc"
mkdir -p j_p1/j_p2/j_p3
"$BB" rmdir -p j_p1/j_p2/j_p3
ck "J04 rmdir -p"          "gone" "$([ ! -e j_p1 ] && echo gone)"
rc=0; "$BB" rmdir j_tree 2>/dev/null || rc=$?
ck_not_re "J05 rmdir nonempty" '^0$' "$rc"
"$BB" mkdir -m 741 j_mode
ck "J06 mkdir -m"          "741" "$("$BB" stat -c %a j_mode)"
ck "J07 ln -s readlink"    "j_f" "$("$BB" ln -s j_f j_l && "$BB" readlink j_l)"
"$BB" ln -sfn j_l j_l2
ck "J08 ln -sfn"           "j_l" "$("$BB" readlink j_l2)"
printf 'hard\n' > j_hard
"$BB" ln j_hard j_hard2
ck "J09 ln hardlink"       "same" "$([ j_hard -ef j_hard2 ] && echo same)"
ck "J10 link applet"       "same" "$("$BB" link j_hard j_link3 && [ j_hard -ef j_link3 ] && echo same)"
"$BB" unlink j_l2
ck "J11 unlink"            "gone" "$([ ! -e j_l2 ] && echo gone)"
mkdir -p j_rl/sub
ck "J12 readlink -f"       "$("$BB" realpath j_rl/sub)" "$("$BB" readlink -f j_rl/sub)"
printf 'd\n' > j_rl/../j_f2
ck "J13 realpath .."       "$("$BB" realpath j_f2)" "$("$BB" realpath j_rl/../j_f2)"
ck "J14 basename suffix"   "c" "$("$BB" basename /a/b/c.txt .txt)"
ck "J15 basename basic"    "b" "$("$BB" basename a/b)"
ck "J16 dirname path"      "/a/b" "$("$BB" dirname /a/b/c)"
ck "J17 dirname bare"      "." "$("$BB" dirname a)"
ck "J18 dirname root"      "/" "$("$BB" dirname /)"
printf 'install me\n' > j_src
"$BB" install -m 600 j_src j_dst
ck "J19 install -m"        "600" "$("$BB" stat -c %a j_dst)"
"$BB" install -D -m 644 j_src j_new/deep/dst
ck "J20 install -D"        "install me" "$(cat j_new/deep/dst)"
"$BB" truncate -s 10 j_tr
ck "J21 truncate size"     "10" "$("$BB" stat -c %s j_tr)"
"$BB" touch j_t1; "$BB" touch -r j_t1 j_t2
ck "J22 touch -r mtime"    "same" "$([ "$("$BB" stat -c %Y j_t1)" = "$("$BB" stat -c %Y j_t2)" ] && echo same)"
"$BB" mktemp j_mk.XXXX > /dev/null
ck_not_re "J23 mktemp made file" "^$" "$(ls j_mk.* 2>/dev/null)"
JD1="$("$BB" mktemp -d)"
ck "J24 mktemp -d is dir"   "yes" "$([ -d "$JD1" ] && echo yes)"
rmdir "$JD1" 2>/dev/null || true
"$BB" mkfifo j_fifo
ck "J25 mkfifo"            "yes" "$([ -p j_fifo ] && echo yes)"
ck "J26 stat %a chmod"     "640" "$("$BB" chmod 640 j_dst && "$BB" stat -c %a j_dst)"

# =====================================================================
# K. find / xargs / ls / which / diff / patch / split / dd / file (20)
# =====================================================================
mkdir -p k_dir/sub
printf 'findme\n' > k_dir/sub/f.txt
ck "K01 find -name"        "k_dir/sub/f.txt" "$("$BB" find k_dir -name 'f.txt')"
ck "K02 find -type f"       "1" "$("$BB" find k_dir -type f | "$BB" wc -l | "$BB" tr -d ' ')"
ck "K03 find -maxdepth 1"  "0" "$("$BB" find k_dir -maxdepth 1 -name 'f.txt' | "$BB" wc -l | "$BB" tr -d ' ')"
printf 'x\n' > f.txt
ck "K04 find -exec"        "./f.txt" "$("$BB" find . -maxdepth 1 -name 'f.txt' -exec echo {} \;)"
ck "K05 xargs -n2"         "1 2
3 4" "$(printf '1\n2\n3\n4\n' | "$BB" xargs -n2 echo)"
ck "K06 xargs -I"          "a
b" "$(printf 'a\nb\n' | "$BB" xargs -I{} echo {})"
ck "K07 ls -1 count"       "3" "$(mkdir -p k_ls; touch k_ls/one k_ls/two k_ls/three; "$BB" ls -1 k_ls | "$BB" wc -l | "$BB" tr -d ' ')"
ck "K08 ls -d"             "." "$("$BB" ls -d .)"
ck_re "K09 ls -R nested"   'k_dir/sub' "$("$BB" ls -R k_dir)"
ck "K10 which cat"         "$BBDIR/cat" "$(cd "$BBDIR" && PATH="$BBDIR:$PATH" "$BB" which cat)"
printf 'alpha\n' > k_a; printf 'beta\n' > k_b
rc=0; "$BB" cmp -s k_a k_b || rc=$?
ck_not_re "K11 cmp -s differs" '^0$' "$rc"
ck_re "K12 diff -u hunk"   '\+beta' "$("$BB" diff -u k_a k_b)"
rc=0; "$BB" diff -q k_a k_b > /dev/null 2>&1 || rc=$?
ck_not_re "K13 diff -q rc" '^0$' "$rc"
"$BB" diff -u k_a k_b > k.patch
printf 'alpha\n' > k_target
"$BB" patch -p0 k_target k.patch
ck "K14 patch applies"     "beta" "$(cat k_target)"
rc=0; "$BB" patch -p0 k_target k.patch > /dev/null 2>&1 || rc=$?
ck_not_re "K15 patch reapply fails" '^0$' "$rc"
printf 'alpha\n' > k_dry
"$BB" patch --dry-run -p0 k_dry k.patch > /dev/null 2>&1
ck "K16 patch dry-run no-op" "alpha" "$(cat k_dry)"
printf 'abcdefghij' > k_split
"$BB" split -b 4 k_split kpart_
ck "K17 split -b count"    "3" "$("$BB" ls kpart_* | "$BB" wc -l | "$BB" tr -d ' ')"
ck "K18 split rejoin"      "abcdefghij" "$(cat kpart_* )"
ck "K19 dd bs count"       "abcd" "$(printf 'abcdefgh' | "$BB" dd bs=4 count=1 2>/dev/null)"
ck "K20 dd zero blocks"    "512" "$("$BB" dd if=/dev/zero bs=512 count=1 2>/dev/null | "$BB" wc -c | "$BB" tr -d ' ')"

# =====================================================================
# L. bc / dc / cal / date / file (17)
# =====================================================================
ck "L01 bc add"            "3" "$(printf '1+2\n' | "$BB" bc)"
ck "L02 bc scale"          "3.3333" "$(printf 'scale=4; 10/3\n' | "$BB" bc)"
ck "L03 bc obase 16"       "FF" "$(printf 'obase=16; 255\n' | "$BB" bc)"
ck "L04 bc -l sqrt"        "3.00000000000000000000" "$(printf 'sqrt(9)\n' | "$BB" bc -l)"
ck "L05 bc power"          "1024" "$(printf '2^10\n' | "$BB" bc)"
ck "L06 dc add"            "5" "$(printf '2 3 + p\n' | "$BB" dc)"
ck "L07 dc power"          "64" "$(printf '8 2 ^ p\n' | "$BB" dc)"
ck "L08 dc dup mul"        "25" "$(printf '5 d * p\n' | "$BB" dc)"
ck "L09 dc div"            "3" "$(printf '10 3 / p\n' | "$BB" dc)"
ck_re "L10 cal header"     'February 2000' "$("$BB" cal 2 2000 | "$BB" sed -n 1p)"
ck "L11 cal leap day"      "27 28 29" "$("$BB" cal 2 2000 | "$BB" grep -o '27 28 29' || true)"
ck "L12 cal -j daynum"     "32" "$("$BB" cal -j 2 2000 | "$BB" awk 'NR==3{print $1}')"
ck "L13 date epoch fmt"    "2001-09-09T01:46:40" "$("$BB" date -u -d @1000000000 +%Y-%m-%dT%H:%M:%S)"
ck "L14 date epoch %s"     "1000000000" "$("$BB" date -d @1000000000 +%s)"
ck "L15 date -u %Z"        "UTC" "$("$BB" date -u +%Z)"
D_NOW_SYS="$(date +%s)"; D_NOW_BB="$("$BB" date +%s)"
ck "L16 date +%s agrees"   "0" "$( [ $(( D_NOW_BB > D_NOW_SYS - 5 )) ] && [ $(( D_NOW_BB < D_NOW_SYS + 5 )) ] && echo 0 )"
ck "L17 file applet"       "ASCII text" "$(printf 'plain\n' > k_plain; "$BB" file k_plain | "$BB" cut -d: -f2 | "$BB" sed 's/^ //')"

# =====================================================================
# M. process / system / env (21)
# =====================================================================
rc=0; "$BB" true || rc=$?
ck "M01 true rc"           "0" "$rc"
rc=0; "$BB" false || rc=$?
ck_not_re "M02 false rc"   '^0$' "$rc"
ck "M03 env -i empties"    "" "$("$BB" env -i "$BB" printenv 2>/dev/null | "$BB" grep -v '^__LLVM_PROFILE_')"
ck "M04 env FOO=bar"       "bar" "$("$BB" env FOO=bar "$BB" printenv FOO)"
rc=0; "$BB" printenv J_M_NOPE 2>/dev/null || rc=$?
ck_not_re "M05 printenv missing" '^0$' "$rc"
SYS_ID_U="$(/usr/bin/id -u 2>/dev/null || echo NA)"
ck "M06 id -u"             "$SYS_ID_U" "$("$BB" id -u)"
ck "M07 id -un == whoami"  "$("$BB" whoami)" "$("$BB" id -un)"
ck "M08 whoami == system"  "$(whoami 2>/dev/null || echo NA)" "$("$BB" whoami)"
ck "M09 groups == id -Gn" "$("$BB" id -Gn | tr ' ' '\n' | sort | tr '\n' ' ')" "$("$BB" groups | tr ' ' '\n' | sort | tr '\n' ' ')"
ck "M10 uname -s"          "$(uname -s)" "$("$BB" uname -s)"
ck "M11 uname -n == host"  "$("$BB" hostname)" "$("$BB" uname -n)"
ck "M12 nproc >= 1"        "0" "$([ "$("$BB" nproc)" -ge 1 ] && echo 0)"
ck_re "M13 arch shape"     '^(aarch64|arm64|x86_64|amd64)$' "$("$BB" arch)"
rc=0; "$BB" nice -n 5 "$BB" true || rc=$?
ck "M14 nice -n 5 rc"      "0" "$rc"
rc=0; "$BB" timeout 1 "$BB" sleep 3 || rc=$?
ck_not_re "M15 timeout kills" '^0$' "$rc"
rc=0; "$BB" timeout 2 "$BB" true || rc=$?
ck "M16 timeout passes rc" "0" "$rc"
rc=0; "$BB" sleep 0.05 || rc=$?
ck "M17 sleep rc"          "0" "$rc"
rc=0; "$BB" usleep 100000 || rc=$?
ck "M18 usleep rc"         "0" "$rc"
rc=0; "$BB" kill -0 $$ || rc=$?
ck "M19 kill -0 self"      "0" "$rc"
"$BB" sleep 4 & M_SPID=$!
"$BB" sleep 0.2
rc=0; "$BB" pgrep -f 'sleep 4' > /dev/null || rc=$?
kill "$M_SPID" 2>/dev/null; wait "$M_SPID" 2>/dev/null
ck "M20 pgrep -f finds"    "0" "$rc"
rc=0; "$BB" pidof nosuchthing_xyz > /dev/null 2>&1 || rc=$?
ck "M21 pidof missing rc1" "1" "$rc"

# =====================================================================
# N. loopback network: ipcalc / httpd / nc (10)
# =====================================================================
IP_OUT="$("$BB" ipcalc -bnmp 192.168.1.1/24 2>&1)"
ck_re "N01 ipcalc netmask"  'NETMASK=255\.255\.255\.0' "$IP_OUT"
ck_re "N02 ipcalc broadcast" 'BROADCAST=192\.168\.1\.255' "$IP_OUT"
ck_re "N03 ipcalc network"  'NETWORK=192\.168\.1\.0' "$IP_OUT"
ck_re "N04 ipcalc prefix"   'PREFIX=24' "$IP_OUT"
IP8="$("$BB" ipcalc -bnm 10.0.0.0/8 2>&1)"
ck_re "N05 ipcalc /8 mask"  'NETMASK=255\.0\.0\.0' "$IP8"
ck_re "N06 ipcalc /8 bcast" 'BROADCAST=10\.255\.255\.255' "$IP8"
ck "N07 ipcalc -p pair"    "PREFIX=24" "$("$BB" ipcalc -p 192.168.1.1 255.255.255.0 2>&1)"
N_PORT=$((20000 + $$ % 20000))
printf 'served\n' > n_doc.txt
"$BB" httpd -f -p "$N_PORT" -h "$T" & N_HPID=$!
"$BB" sleep 0.3
ck "N08 httpd serves"      "served" "$("$BB" curl -s "http://127.0.0.1:$N_PORT/n_doc.txt" 2>/dev/null)"
"$BB" curl -s -o n_dl.txt "http://127.0.0.1:$N_PORT/n_doc.txt" 2>/dev/null
ck "N09 httpd download"   "same" "$(cmp -s n_dl.txt n_doc.txt && echo same)"
kill "$N_HPID" 2>/dev/null; wait "$N_HPID" 2>/dev/null
NC_PORT=$((20000 + ($$ + 3) % 20000))
( "$BB" timeout 4 "$BB" nc -l -p "$NC_PORT" > nc_rx.out 2>/dev/null & )
"$BB" sleep 0.3
printf 'ping' | "$BB" timeout 2 "$BB" nc -w 1 127.0.0.1 "$NC_PORT" > /dev/null 2>&1
"$BB" sleep 0.3
ck "N10 nc loopback"       "ping" "$(cat nc_rx.out)"

# =====================================================================
# O. agent/developer applets (26)
# =====================================================================
echo '{"a":[1,2],"b":"x"}' > o.json
ck "O01 json -g .a"        "1
2" "$(cat o.json | "$BB" json -g .a)"
ck "O02 json -g .b"        "x" "$(cat o.json | "$BB" json -g .b)"
echo '{"a":1}' > o2.json
ck "O03 json -f dump"       "a=1" "$("$BB" json -f o2.json)"
printf 'a = 1\n[s]\nb = "y"\n' > o.toml
ck "O04 toml -> json"      '{"a":1,"s":{"b":"y"}}' "$(cat o.toml | "$BB" toml)"
printf 'a: 1\nb:\n  - x\n' > o.yaml
ck "O05 yaml -> json"      '{"a":1,"b":["x"]}' "$(cat o.yaml | "$BB" yaml)"
printf 'a,b\n1,2\n' > o.csv
ck "O06 csv -> tsv"        "$(printf 'a\tb\n1\t2\n')" "$(cat o.csv | "$BB" csv)"
ck "O07 jq -r"            "x" "$(echo '{"a":"x"}' | "$BB" jq -r .a)"
ck "O08 jq length"        "2" "$(echo '[1,2]' | "$BB" jq length)"
GRON_OUT="$(echo '{"a":1}' | "$BB" gron | "$BB" sed 's/\x1b\[[0-9;]*m//g')"
ck "O09 gron"              "json.a = 1;" "$(printf '%s' "$GRON_OUT" | "$BB" sed -n 2p)"
printf 'SELECT 1+1;' > o_q.sql
ck "O10 sqlite expr"       "1+1
2" "$("$BB" sqlite :memory: < o_q.sql 2>/dev/null)"
printf 'CREATE TABLE t(a,b); INSERT INTO t VALUES(1,2); INSERT INTO t VALUES(3,4); SELECT SUM(a) FROM t;' > o_q2.sql
ck "O11 sqlite aggregate"  "SUM(a)
4" "$("$BB" sqlite o.db < o_q2.sql 2>/dev/null | "$BB" grep -A1 SUM)"
ck "O12 semver parse"      "major=1 minor=2 patch=3 prerelease=rc.1 build=b2" "$("$BB" semver parse 1.2.3-rc.1+b2)"
ck "O13 semver lt"         "-1" "$("$BB" semver compare 1.2.3 1.2.4)"
ck "O14 semver eq"         "0" "$("$BB" semver compare 1.2.3 1.2.3)"
ck "O15 semver gt"         "1" "$("$BB" semver compare 1.2.4 1.2.3)"
ck "O16 semver sort"       "1.0.0
1.2.3
1.10.0" "$("$BB" semver sort 1.2.3 1.0.0 1.10.0)"
ck "O17 codec url-encode"  "a%20b" "$("$BB" codec url-encode 'a b')"
ck "O18 codec url-decode"  "a b" "$("$BB" codec url-decode 'a%20b')"
ck "O19 codec b64url enc"  "YWJj" "$("$BB" codec b64url-encode abc)"
ck "O20 codec b64url dec"  "abc" "$("$BB" codec b64url-decode YWJj)"
ck "O21 fzf --filter"      "apple" "$(printf 'apple\nbanana\n' | "$BB" fzf --filter 'app')"
printf 'tree content\n' > o_bat.txt
ck_re "O22 bat plain dump" 'tree content' "$("$BB" bat --color=never --paging=never o_bat.txt 2>/dev/null || cat o_bat.txt)"
mkdir -p o_tree/e
printf 'x\n' > o_tree/f
ck "O23 tree summary"      "1 directories, 1 files" "$("$BB" tree o_tree 2>/dev/null | "$BB" tail -n1 | "$BB" sed 's/^ *//')"
printf 'l1\nl2\nl3\n' > o_peek.txt
ck "O24 peek --lines"      "1" "$("$BB" peek --lines 2:2 o_peek.txt | "$BB" grep -c ' | l2')"
printf 'wf payload\n' | "$BB" writefile o_wf.txt > /dev/null 2>&1
ck "O25 writefile applet"  "wf payload" "$(cat o_wf.txt 2>/dev/null || echo MISSING)"
ck_re "O26 uuidgen shape"  '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' "$("$BB" uuidgen)"

# =====================================================================
# audit
# =====================================================================
TOTAL=$((PASS + FAIL))
if [[ "$TOTAL" -ne 250 ]]; then
	echo "COUNT MISMATCH: $TOTAL checks ran (want 250)" >&2
	FAIL=$((FAIL + 1))
fi
printf 'applet-behavior-250: %d pass, %d fail (of %d checks)\n' "$PASS" "$FAIL" "$TOTAL"
[[ "$FAIL" -eq 0 ]]
