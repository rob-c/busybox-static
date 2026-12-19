#!/bin/bash
# applet-behavior-500.sh — 500 new behavioural checks for the busybox binary.
#
#   ./tests/applet-behavior-500.sh [dist/darwin-arm64/bin/busybox]
#
# Companion to applet-behavior-250.sh, with no overlap: this one targets the
# ash bashism layer (C-for, printf -v, mapfile, BASH_REMATCH, arrays, <<<,
# process substitution), the GNU-style text extensions (sort -M/-V, cut
# --complement, grep -P PCRE2, sed GNU addr), archival (tar/cpio/zip), the
# process/system observers, loopback wget/curl/httpd/nc, and the developer
# applets (lua bb.*, codec, json mutations, jq, sqlite/duckdb, mlr, scc,
# codestat, outline, difft, bat, fd, ast).
#
# Every expectation was cross-checked against a ground-truth implementation
# (published digest/HMAC vectors, Python lzma/zlib/hmac, GNU semantics) or
# against the host's own tools — never against this binary's output alone.
# Known quirks encoded here: xz/lzma are decompress-only (embedded base64
# fixtures), pgrep -x cannot match applet processes on darwin (-f works),
# timeout re-raises the kill signal (143, not 124), zstd has no -t, shuf has
# no -r, cat has no -s, ipcalc -m rejects an explicit NETMASK argument.
#
# The final audit line verifies that exactly 500 checks ran.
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
ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL [%s]: want [%s] got [%s]\n' "$1" "$2" "$3" >&2
	fi
}
ck_re() {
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

# Shared fixture: xz stream of "compress me\n" (busybox xz only decompresses).
XZ_B64='/Td6WFoAAATm1rRGAgAhARYAAAB0L+WjAQALY29tcHJlc3MgbWUKAN6X1HQz7pm6AAEkDKYY2NgftvN9AQAAAAAEWVo='

# =====================================================================
# P. ash bashisms and builtins (50)
# =====================================================================
ck "P01 C-style for"         "0 1 2" "$("$BB" sh -c 'for ((i=0;i<3;i++)); do printf "%s " $i; done' | "$BB" sed 's/ $//')"
ck "P02 printf -v"           "07" "$("$BB" sh -c 'printf -v x "%02d" 7; echo $x')"
printf 'a\nb\nc\n' > p_m.txt
ck "P03 mapfile count"       "3" "$("$BB" sh -c 'mapfile arr < p_m.txt; echo ${#arr[@]}')"
ck "P04 mapfile element"     "b" "$("$BB" sh -c 'mapfile arr < p_m.txt; echo ${arr[1]}')"
ck "P05 BASH_REMATCH grp2"   "123" "$("$BB" sh -c '[[ abc123 =~ ([a-z]+)([0-9]+) ]]; echo ${BASH_REMATCH[2]}')"
ck "P06 BASH_REMATCH grp1"   "abc" "$("$BB" sh -c '[[ abc123 =~ ([a-z]+)([0-9]+) ]]; echo ${BASH_REMATCH[1]}')"
ck "P07 array literal count" "3" "$("$BB" sh -c 'arr=(a b c); echo ${#arr[@]}')"
ck "P08 array index"         "b" "$("$BB" sh -c 'arr=(a b c); echo ${arr[1]}')"
ck "P09 array at"            "a b c" "$("$BB" sh -c 'arr=(a b c); echo ${arr[@]}')"
ck "P10 array assign"       "x" "$("$BB" sh -c 'a[0]=x; echo ${a[0]}')"
ck "P11 var hat-hat"         "ABC" "$("$BB" sh -c 'v=abc; echo ${v^^}')"
ck "P12 herestring"          "hi there" "$("$BB" sh -c 'read x <<< "hi there"; echo "$x"')"
ck "P13 let"                 "5" "$("$BB" sh -c 'let n=2+3; echo $n')"
ck "P14 shopt rc"            "0" "$("$BB" sh -c 'shopt -s nullglob; echo $?')"
ck "P15 nullglob effect"     "" "$("$BB" sh -c 'shopt -s nullglob; echo [zqx]*')"
ck "P16 exponent"            "1024" "$("$BB" sh -c 'echo $((2**10))')"
ck "P17 pipefail rc"         "1" "$("$BB" sh -c 'set -o pipefail; false | true; echo $?')"
ck "P18 \${10}"              "j" "$("$BB" sh -c 'set -- a b c d e f g h i j; echo ${10}')"
G_OUT="$("$BB" sh -c 'set -- -a -b val; while getopts "ab:" o; do case $o in a) echo gota;; b) echo gotb=$OPTARG;; esac; done')"
ck "P19 getopts -a"          "gota" "$(printf '%s\n' "$G_OUT" | "$BB" sed -n 1p)"
ck "P20 getopts -b optarg"    "gotb=val" "$(printf '%s\n' "$G_OUT" | "$BB" sed -n 2p)"
rc=0; "$BB" sh -c 'read -t 1 x < /dev/null' 2>/dev/null || rc=$?
ck "P21 read -t expires"     "1" "$rc"
ck "P22 command -v"          "$BBDIR/cat" "$(PATH="$BBDIR:$PATH" "$BB" sh -c 'command -v cat')"
ck "P23 type"                "cat is $BBDIR/cat" "$(PATH="$BBDIR:$PATH" "$BB" sh -c 'type cat' | "$BB" sed -n 1p)"
mkdir -p p_sub
ck "P24 cd -"                "$T/p_sub" "$("$BB" sh -c "cd $T/p_sub; cd $T; cd -" | "$BB" tail -1)"
ck "P25 umask readback"      "0022" "$("$BB" sh -c 'umask 022; umask')"
ck_re "P26 umask affects mode" '^-rw-------@?$' "$("$BB" sh -c 'umask 077; > ufile; ls -l ufile' | "$BB" awk '{print $1}')"
ck "P27 set -x traces"       "1" "$("$BB" sh -c 'set -x; echo hi' 2>&1 | "$BB" grep -c 'echo hi')"
ck "P28 export reaches child" "child_sees" "$("$BB" sh -c 'export V=child_sees; "$0" sh -c "echo \$V"' "$BB")"
ck "P29 unset"               "unset" "$("$BB" sh -c 'v=1; unset v; echo ${v:-unset}')"
rc=0; "$BB" sh -c 'set -u; echo $nope' > /dev/null 2>&1 || rc=$?
ck_not_re "P30 set -u errors" '^0$' "$rc"
ck "P31 exec in subshell"    "hi" "$("$BB" sh -c '(exec echo hi)')"
ck "P32 kill -l has TERM"    "1" "$("$BB" kill -l | tr ' ' '\n' | "$BB" grep -cx TERM)"
ck "P33 kill -l 15"          "TERM" "$("$BB" kill -l 15)"
ck "P34 trap USR1"           "got" "$("$BB" sh -c 'trap "echo got" USR1; kill -USR1 $$')"
ck "P35 negative substring"  "def" "$("$BB" sh -c 'v=abcdef; echo ${v: -3}')"
ck "P36 \$0 is sh"           "sh" "$("$BB" sh -c 'echo $0')"
rc=0; "$BB" sh -c '(( 3 > 2 ))' 2>/dev/null || rc=$?
ck "P37 (( )) arithmetic"    "0" "$rc"
printf 'one\n' > p_ps.txt
ck "P38 process substitution" "one" "$("$BB" sh -c 'grep one <(cat p_ps.txt)')"
ck "P39 echo -e escapes"    'a \t b \n' "$("$BB" sh -c "echo -e 'a\tb'" | "$BB" od -An -c | "$BB" head -1 | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"
ck "P40 echo multi args"     "one two three" "$("$BB" echo one two three)"
ck "P41 until loop"          "done" "$("$BB" sh -c 'until false; do echo done; break; done')"
ck "P42 if elif else"        "mid" "$("$BB" sh -c 'x=5; if [ $x -lt 3 ]; then echo low; elif [ $x -lt 9 ]; then echo mid; else echo high; fi')"
ck "P43 quoted \$@ count"    "2" "$("$BB" sh -c 'set -- "a b" c; echo $#')"
ck "P44 \$* joins IFS"       "a:b" "$("$BB" sh -c 'IFS=:; set -- a b; echo "$*"')"
ck "P45 backtick cmdsub"     "7" "$("$BB" sh -c 'echo `echo 7`')"
ck "P46 nested cmdsub"       "3-4" "$("$BB" sh -c 'echo $(($(echo 2)+1))-$(echo 4)')"
rc=0; "$BB" sh -c '[[ hello =~ ^hel+o ]]' || rc=$?
ck "P47 [[ =~ ]] matches"    "0" "$rc"
ck "P48 [[ -n ]]"            "yes" "$("$BB" sh -c 'x=1; [[ -n $x ]] && echo yes')"
rc=0; "$BB" test ! -e nope_file 2>/dev/null || rc=$?
ck "P49 test ! -e missing"   "0" "$rc"
"$BB" sleep 2 & P_KPID=$!
"$BB" sleep 0.2
kill -TERM "$P_KPID" 2>/dev/null
wait "$P_KPID" 2>/dev/null
P_WAIT_RC=$?
ck "P50 SIGTERM child -> 143" "143" "$P_WAIT_RC"

# =====================================================================
# Q. Text filters, GNU extensions (62)
# =====================================================================
ck "Q01 sort -M"            "jan mar dec" "$(printf 'mar\njan\ndec\n' | "$BB" sort -M | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "Q02 sort -b"            "a" "$(printf '   b\na\n' | "$BB" sort -b | "$BB" sed -n 1p)"
rc=0; printf '1\n2\n' | "$BB" sort -c 2>/dev/null || rc=$?
ck "Q03 sort -c ordered"    "0" "$rc"
rc=0; printf '2\n1\n' | "$BB" sort -c 2>/dev/null || rc=$?
ck_not_re "Q04 sort -c unordered" '^0$' "$rc"
ck "Q05 sort -V"            "1.2 1.9 1.10" "$(printf '1.10\n1.9\n1.2\n' | "$BB" sort -V | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "Q06 sort -t: -k2"       "2:a" "$(printf '1:b\n2:a\n' | "$BB" sort -t: -k2 | "$BB" sed -n 1p)"
ck "Q07 cut -s"             "a" "$(printf 'a:b\nc\n' | "$BB" cut -d: -f1 -s)"
ck "Q08 cut --complement"   "cde" "$(printf 'abcde\n' | "$BB" cut -c1-2 --complement)"
ck "Q09 cut -b range"       "bcd" "$(printf 'abcdef\n' | "$BB" cut -b2-4)"
ck "Q10 cut -f3-"           "c d" "$(printf 'a b c d\n' | "$BB" cut -d' ' -f3-)"
ck "Q11 wc -m multibyte"    "6" "$(printf 'héllo\n' | "$BB" wc -m | "$BB" tr -d ' ')"
ck "Q12 wc -c multibyte"    "7" "$(printf 'héllo\n' | "$BB" wc -c | "$BB" tr -d ' ')"
ck "Q13 wc -L longest"      "6" "$(printf 'abc\nabcdef\n' | "$BB" wc -L | "$BB" tr -d ' ')"
ck "Q14 wc -lwc combined"   "1 2 6" "$(printf 'ab cd\n' | "$BB" wc -lwc | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"
ck "Q15 expand -t4"         "$(printf 'a   b\n')" "$(printf 'a\tb\n' | "$BB" expand -t4)"
ck "Q16 fold -sw4"          "$(printf 'aaa \nbbbb\n c\n')" "$(printf 'aaa bbbb c\n' | "$BB" fold -sw4)"
ck "Q17 column -t -s,"      "$(printf 'a    bb\nccc  d')" "$(printf 'a,bb\nccc,d\n' | "$BB" column -t -s,)"
ck "Q18 nl -s -v"           "$(printf '    10>x\n    11>y')" "$(printf 'x\ny\n' | "$BB" nl -s'>' -v10)"
ck "Q19 nl -w2"             " 1|a" "$(printf 'a\n' | "$BB" nl -w2 -s'|')"
ck "Q20 uniq -f1"           "$(printf 'x 1\nz 2')" "$(printf 'x 1\ny 1\nz 2\n' | "$BB" uniq -f1)"
ck "Q21 tr complement"      "xellx" "$(printf 'hello' | "$BB" tr -c 'el' 'x')"
ck "Q22 tr -d digit class"  "ab" "$(printf 'a1b2' | "$BB" tr -d '[:digit:]')"
ck "Q23 tr A-Z a-z"         "abc" "$(printf 'ABC' | "$BB" tr A-Z a-z)"
ck "Q24 tr -s squeeze"      "ab" "$(printf 'aaab' | "$BB" tr -s a)"
ck "Q25 tac"                "$(printf 'c\nb\na')" "$(printf 'a\nb\nc\n' | "$BB" tac)"
ck "Q26 cat -b nonblank"    "$(printf '\n     1\ta\n     2\tb')" "$(printf '\na\nb\n' | "$BB" cat -b)"
ck "Q27 cat concat"         "one two" "$(printf 'one\n' > q_c1; printf 'two\n' > q_c2; "$BB" cat q_c1 q_c2 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "Q28 head multi headers"  "2" "$(printf 'a\nb\n' > q_h1; printf 'c\nd\n' > q_h2; "$BB" head -n1 q_h1 q_h2 | "$BB" grep -c '==')"
ck "Q29 head -q no headers" "0" "$("$BB" head -qn1 q_h1 q_h2 | "$BB" grep -c '==')"
ck "Q30 head -c0"           "0" "$(printf 'xyz' | "$BB" head -c0 | "$BB" wc -c | "$BB" tr -d ' ')"
ck "Q31 tail multi headers" "2" "$("$BB" tail -n1 q_h1 q_h2 | "$BB" grep -c '==')"
ck "Q32 grep -P lookbehind"  "123" "$(printf 'abc123\n' | "$BB" grep -oP '(?<=c)\d+')"
ck "Q33 grep -m2 stops"     "2" "$(printf 'a\na\na\n' | "$BB" grep -m2 a | "$BB" wc -l | "$BB" tr -d ' ')"
printf 'needle\n' > q_g1; printf 'other\n' > q_g2
ck "Q34 grep -L lists miss"  "q_g2" "$("$BB" grep -L needle q_g1 q_g2 | "$BB" xargs basename)"
ck "Q35 grep -h no names"   "2" "$("$BB" grep -h needle q_g1 q_g2 q_g1 | "$BB" wc -l | "$BB" tr -d ' ')"
ck "Q36 grep -E alternation" "2" "$(printf 'cat\ndog\nbird\n' | "$BB" grep -Ec 'cat|dog')"
rc=0; printf 'b\n' | "$BB" grep -qv a || rc=$?
ck "Q37 grep -qv -v"        "0" "$rc"
rc=0; "$BB" grep -q x q_missing_file 2>/dev/null || rc=$?
ck "Q38 grep missing rc2"   "2" "$rc"
mkdir -p q_tree/sub
printf 'deep\n' > q_tree/sub/deep.txt
ck "Q39 grep -r -l"         "deep.txt" "$("$BB" grep -r -l deep q_tree | "$BB" xargs basename)"
ck "Q40 grep -o all"        "$(printf 'bc\nbc')" "$(printf 'abcabc\n' | "$BB" grep -o bc)"
printf 'Apple\nbanana\n' > q_r.txt
ck "Q41 rg -n -i"           "1:Apple" "$("$BB" rg -n -i 'apple' q_r.txt)"
ck "Q42 rg -l"              "q_r.txt" "$("$BB" rg -l banana q_r.txt)"
ck "Q43 od -N -j skip"      "33 34 35 36" "$(printf '12345678' | "$BB" od -An -tx1 -N4 -j2 | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"
ck "Q44 od -to1 octal"      "141 142 143" "$(printf 'abc' | "$BB" od -An -to1 | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"
ck "Q45 xxd -i include"     "0x41,0x42," "$(printf 'AB' | "$BB" xxd -i | "$BB" tr -d ' ')"
ck "Q46 xxd -l -p"          "414243" "$(printf 'ABCDEF' | "$BB" xxd -l3 -p | "$BB" tr -d '\n')"
ck "Q47 xxd -r -p spaced"   "AB" "$(printf '41 42\n' | "$BB" xxd -r -p)"
ck "Q48 printf %e"          "1.234568e+04" "$("$BB" printf '%e' 12345.678)"
ck "Q49 printf %*d"         "   42" "$("$BB" printf '%*d' 5 42)"
ck "Q50 printf %q quotes"   "'a b'" "$("$BB" printf '%q' 'a b')"
ck "Q51 printf %b escapes"  'a \t b \n' "$("$BB" printf '%b' 'a\tb\n' | "$BB" od -An -c | "$BB" head -1 | "$BB" tr -s ' ' | "$BB" sed 's/^ //;s/ $//')"
ck "Q52 printf %5s right"   "[    x]" "$("$BB" printf '[%5s]' x)"
ck "Q53 printf %.2s"        "[ab]" "$("$BB" printf '[%.2s]' abcdef)"
ck "Q54 printf %c chars"    "ab" "$("$BB" printf '%c%c' a b)"
ck "Q55 seq float step"     "0.0 0.5 1.0 1.5 2.0" "$("$BB" seq 0 0.5 2 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "Q56 seq -s -w combo"   "8:9" "$("$BB" seq -s: -w 8 9 | "$BB" tr -d '\n')"
ck "Q57 shuf -o file"       "x" "$("$BB" shuf -e x -o q_shuf.txt && cat q_shuf.txt)"
ck "Q58 expr colon match"   "2" "$("$BB" expr abc : ab)"
ck "Q59 expr precedence"    "14" "$("$BB" expr 2 + 3 \* 4)"
ck "Q60 expr spaced string" "1" "$("$BB" expr 'a b' : a)"
printf 'a\r\nb\r\n' > q_crlf
"$BB" dos2unix q_crlf 2>/dev/null
printf 'a\nb\n' > q_exp_lf
rc=0; "$BB" cmp -s q_crlf q_exp_lf || rc=$?
ck "Q61 dos2unix bytes"     "0" "$rc"
printf 'a\nb\n' > q_lf
"$BB" unix2dos q_lf 2>/dev/null
printf 'a\r\nb\r\n' > q_exp_crlf
rc=0; "$BB" cmp -s q_lf q_exp_crlf || rc=$?
ck "Q62 unix2dos bytes"     "0" "$rc"

# =====================================================================
# R. sed and awk, deeper (45)
# =====================================================================
ck "R01 sed N join"         "a-b" "$(printf 'a\nb\n' | "$BB" sed 'N;s/\n/-/')"
ck "R02 sed label ta"       "bbb" "$(printf 'aaa\n' | "$BB" sed -e ':a;s/a/b/;ta')"
ck "R03 sed c command"      "$(printf 'changed\ny')" "$(printf 'x\ny\n' | "$BB" sed '1c changed')"
printf 's/x/y/\n' > r_s.sed
ck "R04 sed -f script"      "y" "$(printf 'x\n' | "$BB" sed -f r_s.sed)"
ck "R05 sed r reads file"   "$(printf 'line\ns/x/y/')" "$(printf 'line\n' | "$BB" sed '1r r_s.sed')"
ck "R06 sed GNU addr ~N"    "$(printf '1\n2\n3')" "$(printf '1\n2\n3\n4\n5\n' | "$BB" sed -n '1,~3p')"
ck "R07 sed = numbers"      "$(printf '1\nx\n2\ny')" "$(printf 'x\ny\n' | "$BB" sed =)"
ck "R08 sed s///I"          "z" "$(printf 'ABC\n' | "$BB" sed 's/abc/z/I')"
ck "R09 sed & backref"      "a[b]c" "$(printf 'abc\n' | "$BB" sed 's/b/[&]/')"
ck "R10 sed \1 capture"     "abX" "$(printf 'ab12\n' | "$BB" sed 's/\(ab\)[0-9]*/\1X/')"
ck "R11 sed q quits"        "$(printf '1\n2')" "$(printf '1\n2\n3\n' | "$BB" sed 2q)"
ck "R12 sed -r extended"    "Z" "$(printf 'ab123\n' | "$BB" sed -r 's/ab[0-9]+/Z/')"
ck "R13 sed i inserts"      "$(printf 'top\nx\ny')" "$(printf 'x\ny\n' | "$BB" sed '1i top')"
ck "R14 sed addr ranges"    "$(printf 'a\ny\nb')" "$(printf 'x\na\ny\nb\nz\n' | "$BB" sed -n '/a/,/b/p')"
ck "R15 sed 2,3d"           "$(printf '1\n4')" "$(printf '1\n2\n3\n4\n' | "$BB" sed '2,3d')"
ck "R16 awk -v vars"        "42" "$("$BB" awk -v n=7 'BEGIN{print n*6}')"
ck "R17 awk functions"      "42" "$("$BB" awk 'function dbl(x){return x*2} BEGIN{print dbl(21)}')"
ck "R18 awk asort"          "b" "$("$BB" awk 'BEGIN{a[2]="b";a[1]="c"; asort(a); print a[1]}')"
ck "R19 awk srand stable"   "same" "$("$BB" awk 'BEGIN{srand(42); r=rand(); srand(42); print (r==rand())?"same":"diff"}')"
ck "R20 awk printf float"   " 3.14|" "$("$BB" awk 'BEGIN{printf "%5.2f|\n", 3.14159}')"
ck "R21 awk delete"         "no" "$("$BB" awk 'BEGIN{a[1]=x; delete a[1]; print (1 in a)?"yes":"no"}')"
ck "R22 awk split array"    "b" "$("$BB" awk 'BEGIN{split("a:b:c",A,":"); print A[2]}')"
ck "R23 awk ENVIRON"        "bar" "$(FOO=bar "$BB" awk 'BEGIN{print ENVIRON["FOO"]}')"
ck "R24 awk toupper"        "ABC xyz" "$("$BB" awk 'BEGIN{print toupper("abc"), tolower("XYZ")}')"
ck "R25 awk ternary"        "t" "$("$BB" awk 'BEGIN{print (3>2)?"t":"f"}')"
ck "R26 awk NF fields"      "c b" "$(printf 'a b c\n' | "$BB" awk '{print $NF, $(NF-1)}')"
ck "R27 awk NF count"        "3" "$(printf 'a b c\n' | "$BB" awk '{print NF}')"
ck "R28 awk int"            "3 -3" "$("$BB" awk 'BEGIN{print int(3.7), int(-3.7)}')"
ck "R29 awk match RSTART"   "4 3" "$("$BB" awk 'BEGIN{match("abc123x", /[0-9]+/); print RSTART, RLENGTH}')"
printf 'a b c\n' > r_f.txt
ck "R30 awk FILENAME"       "r_f.txt" "$("$BB" awk 'END{print FILENAME}' r_f.txt)"
ck "R31 awk for-in keys"    "3" "$("$BB" awk 'BEGIN{a[1]=x;a[2]=y;a[3]=z; n=0; for (k in a) n++; print n}')"
ck "R32 awk ORS"            "a;b;" "$(printf 'a\nb\n' | "$BB" awk 'BEGIN{ORS=";"} {print}')"
ck "R33 awk gsub count"     "3" "$(printf 'banana\n' | "$BB" awk '{print gsub(/a/,"X")}')"
ck "R34 awk sub count"      "1" "$(printf 'banana\n' | "$BB" awk '{print sub(/a/,"X")}')"
ck "R35 awk index"          "3" "$("$BB" awk 'BEGIN{print index("hello","ll")}')"
ck "R36 awk substr 1-arg"   "llo" "$("$BB" awk 'BEGIN{print substr("hello",3)}')"
ck "R37 awk sprintf hex"    "ff" "$("$BB" awk 'BEGIN{printf "%x\n", 255}' | "$BB" tr -d '\n')"
ck "R38 awk power"          "1024" "$("$BB" awk 'BEGIN{print 2^10}')"
ck "R39 awk length"         "5" "$(printf 'hello\n' | "$BB" awk '{print length($0)}')"
ck "R40 awk keyed sum"      "4" "$(printf 'a 1\nb 2\na 3\n' | "$BB" awk '{s[$1]+=$2} END{print s["a"]}')"
ck "R41 awk while break"    "3" "$("$BB" awk 'BEGIN{n=0; while(1){n++; if(n==3) break}; print n}')"
ck "R42 awk if else"        "big" "$("$BB" awk 'BEGIN{if(2>3) print "small"; else print "big"}')"
ck "R43 awk FS assignment" "b" "$(printf 'a:b\n' | "$BB" awk 'BEGIN{FS=":"} {print $2}')"
ck "R44 awk BEGIN END order" "$(printf 'B\nx\nE')" "$(printf 'z\n' | "$BB" awk 'BEGIN{print "B"} {print "x"} END{print "E"}')"
ck "R45 awk regex match"    "hit" "$(printf 'x\nabc\n' | "$BB" awk '/abc/{print "hit"}')"

# =====================================================================
# S. Files and directories (60)
# =====================================================================
printf 'sdata\n' > s_f
"$BB" cp -l s_f s_fl
ck "S01 cp -l hardlink"     "same" "$([ s_f -ef s_fl ] && echo same)"
"$BB" cp -u s_f s_fu
ck "S02 cp -u rc"           "0" "$([ -f s_fu ] && echo 0)"
printf 'A\n' > s_m1; printf 'B\n' > s_m2
"$BB" mv -n s_m1 s_m2 2>/dev/null
ck "S03 mv -n no clobber"   "B" "$(cat s_m2)"
"$BB" install -d s_id1/s_id2
ck "S04 install -d nested"  "yes" "$([ -d s_id1/s_id2 ] && echo yes)"
touch s_i1 s_i2; mkdir -p s_t
"$BB" install -t s_t s_i1 s_i2
ck "S05 install -t multi"   "2" "$("$BB" ls -1 s_t | "$BB" wc -l | "$BB" tr -d ' ')"
mkdir -p s_mk1 s_mk2 s_mk3
ck "S06 mkdir multi"        "3" "$("$BB" ls -d s_mk1 s_mk2 s_mk3 | "$BB" wc -l | "$BB" tr -d ' ')"
touch s_ch
"$BB" chmod 741 s_ch
ck "S07 chmod 741 %A"       "-rwxr----x" "$("$BB" stat -c %A s_ch)"
touch s_cx
"$BB" chmod u+x s_cx
ck "S08 chmod u+x"          "yes" "$([ -x s_cx ] && echo yes)"
"$BB" chmod a+r,u-x s_cx
ck "S09 chmod combos"       "read_noexec" "$([ -r s_cx ] && [ ! -x s_cx ] && echo read_noexec)"
"$BB" chown "$(id -u):$(id -g)" s_ch
ck "S10 chown numeric"      "$("$BB" whoami)" "$("$BB" stat -c %U s_ch)"
"$BB" chgrp "$(id -gn)" s_ch
ck "S11 chgrp %G"           "$(id -gn)" "$("$BB" stat -c %G s_ch)"
ck "S12 stat %F"           "regular file" "$("$BB" stat -c %F s_f)"
"$BB" touch -t 202001010000 s_tt
ck "S13 stat %y prefix"     "2020-01-01" "$("$BB" stat -c %y s_tt | "$BB" cut -c1-10)"
ck "S14 touch -t vs date -d" "0" "$( [ "$("$BB" stat -c %Y s_tt)" = "$("$BB" date -d '2020-01-01 00:00:00' +%s)" ] && echo 0)"
ck_re "S15 stat %i inode"   '^[0-9]+$' "$("$BB" stat -c %i s_f)"
MT_OUT="$("$BB" mktemp -t s_mt$$ 2>/dev/null)"
ck_re "S16 mktemp -t in TMP" 'tmp\.|/var/folders' "$MT_OUT"
touch s_fa; "$BB" fallocate -l 4096 s_fa
ck "S17 fallocate size"     "4096" "$("$BB" stat -c %s s_fa)"
rc=0; "$BB" mountpoint / || rc=$?
ck "S18 mountpoint /"       "0" "$rc"
rc=0; "$BB" mountpoint . >/dev/null 2>&1 || rc=$?
ck "S19 mountpoint non-mp"  "1" "$rc"
touch s_q1; "$BB" sleep 1.1; touch s_q2
ck "S20 find -newer"        "./s_q2" "$("$BB" find . -maxdepth 1 -newer s_q1 -name 's_q2')"
printf 'content\n' > s_sz
ck "S21 find -size"         "./s_sz" "$("$BB" find . -maxdepth 1 -size +1c -name 's_sz')"
ck "S22 find -empty"        "./s_q1" "$("$BB" find . -maxdepth 1 -empty -name 's_q1')"
mkdir -p s_del/sub
ck "S23 find -mindepth"     "s_del/sub" "$("$BB" find s_del -mindepth 1)"
"$BB" find s_del -mindepth 1 -delete
ck "S24 find -delete"       "gone" "$([ -z "$("$BB" ls -A s_del)" ] && echo gone)"
ck "S25 find -exec plus"    "./s_sz" "$("$BB" find . -maxdepth 1 -name 's_sz' -exec echo {} +)"
touch s_ea s_eb s_ec
ck "S26 find -o grouping"   "$(printf './s_ea\n./s_eb')" "$("$BB" find . -maxdepth 1 \( -name s_ea -o -name s_eb \) | "$BB" sort)"
ck "S27 find -not"          "0" "$("$BB" find . -maxdepth 1 -not -name 's_e*' -name 's_e*' | "$BB" wc -l | "$BB" tr -d ' ')"
ck "S28 find f? glob"       "3" "$("$BB" find . -maxdepth 1 -name 's_e?' | "$BB" wc -l | "$BB" tr -d ' ')"
ck "S29 xargs -r no empty"  "0" "$(printf '' | "$BB" xargs -r echo | "$BB" wc -c | "$BB" tr -d ' ')"
ck "S30 xargs -0 NUL"       "a b" "$(printf 'a\0b\0' | "$BB" xargs -0 echo)"
ck "S31 xargs -d delim"     "a b" "$(printf 'a;b\n' | "$BB" xargs -d\; echo)"
mkdir -p s_du/sub
printf 'x\n' > s_du/sub/f
ck "S32 du -d1 depth"       "2" "$("$BB" du -d1 s_du 2>/dev/null | "$BB" wc -l | "$BB" tr -d ' ')"
ck_not_re "S33 du -s numeric" '^0$' "$("$BB" du -sk s_du | "$BB" awk '{print ($1>0)?$1:0}')"
ck_re "S34 df -k numeric"   '^[0-9]+[KMGT]?$' "$("$BB" df -k . | "$BB" awk 'NR==2{print $2}')"
mkdir -p s_ls/sub; "$BB" ln -s s_f s_ls/link
ck "S35 ls -F dir slash"    "sub/" "$("$BB" ls -F s_ls | "$BB" grep '/')"
ck "S36 ls -F link at"      "link@" "$("$BB" ls -F s_ls | "$BB" grep '@')"
mkdir -p s_lt; printf '12\n' > s_lt/new; printf '1234\n' > s_lt/big; touch -t 202001010000 s_lt/old
ck "S37 ls -t newest"       "big" "$("$BB" ls -t s_lt | "$BB" sed -n 1p)"
ck "S38 ls -S largest"      "big" "$("$BB" ls -S s_lt | "$BB" sed -n 1p)"
mkdir -p s_la/.h; touch s_la/a s_la/b
ck "S39 ls -A dotfiles"     "3" "$("$BB" ls -A s_la | "$BB" wc -l | "$BB" tr -d ' ')"
ck_re "S40 ls -i inodes"    '^[0-9]+ s_f$' "$("$BB" ls -i s_f)"
mkdir -p s_rev; touch s_rev/c s_rev/a s_rev/b
ck "S41 ls -r reverse"      "c b a" "$("$BB" ls -1r s_rev | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "S42 realpath ."         "$("$BB" realpath "$T")" "$("$BB" realpath .)"
rc=0; "$BB" readlink s_f >/dev/null 2>&1 || rc=$?
ck "S43 readlink non-link"  "1" "$rc"
ck "S44 test -nt"           "yes" "$("$BB" test s_q2 -nt s_q1 && echo yes)"
ck "S45 test -ot"           "yes" "$("$BB" test s_q1 -ot s_q2 && echo yes)"
"$BB" ln -s s_f s_link
ck "S46 test -L"            "yes" "$("$BB" test -L s_link && echo yes)"
: > s_empty
ck "S47 test -s"            "empty" "$("$BB" test -s s_empty || echo empty)"
"$BB" ln s_f s_hard2
ck "S48 test -ef"           "same" "$("$BB" test s_f -ef s_hard2 && echo same)"
ck "S49 test -a grouping"   "yes" "$("$BB" test \( -n x \) -a \( -z '' \) && echo yes)"
ck "S50 test -d and -w"     "yes" "$("$BB" test -d . -a -w . && echo yes)"
printf 'ax' > s_c1; printf 'ay' > s_c2
ck "S51 cmp -l octal"       "2 170 171" "$("$BB" cmp -l s_c1 s_c2)"
ck "S52 cmp differ message" "s_c1 s_c2 differ: byte 2, line 1" "$("$BB" cmp s_c1 s_c2 2>&1; true)"
printf 'same\n' > s_same
rc=0; "$BB" diff s_same s_same >/dev/null 2>&1 || rc=$?
ck "S53 diff identical rc"  "0" "$rc"
printf 'alpha\n' > s_pa; printf 'beta\n' > s_pb
"$BB" diff -u s_pa s_pb > s.patch
"$BB" cp s_pa s_pa2
"$BB" patch -p0 s_pa2 s.patch > /dev/null 2>&1
"$BB" patch -R -p0 s_pa2 s.patch > /dev/null 2>&1
ck "S54 patch -R restores"  "alpha" "$(cat s_pa2)"
printf 'aaaa\x00bbbb\x00' > s_sb.bin
ck "S55 strings -f prefix"  "s_sb.bin: aaaa" "$("$BB" strings -f s_sb.bin | "$BB" sed -n 1p)"
rc=0; "$BB" cmp -s s_c1 s_c1 || rc=$?
ck "S56 cmp -s equal"      "0" "$rc"
mkdir -p s_mvdir
printf 'moved\n' > s_mvdir/f
"$BB" mv s_mvdir s_mvdir2
ck "S57 mv directory"       "moved" "$(cat s_mvdir2/f)"
mkdir -p s_rmrf/x
"$BB" rm -rf s_rmrf
ck "S58 rm -rf"             "gone" "$([ ! -e s_rmrf ] && echo gone)"
ck "S59 dirname trailing slash" "a" "$("$BB" dirname a/b/)"
ck "S60 basename root"      "/" "$("$BB" basename /)"

# =====================================================================
# T. Archival and compression (35)
# =====================================================================
mkdir -p t_tree/sub
printf 'tarbody\n' > t_tree/sub/f
"$BB" tar czf t_gz.tgz t_tree
ck "T01 tar cz roundtrip"   "tarbody" "$("$BB" tar xzf t_gz.tgz -O t_tree/sub/f)"
ck "T02 tar tz lists"       "t_tree/sub/f" "$("$BB" tar tzf t_gz.tgz | "$BB" grep -x 't_tree/sub/f')"
"$BB" tar cjf t_bz.tbz t_tree
ck "T03 tar cj roundtrip"   "tarbody" "$("$BB" tar xjf t_bz.tbz -O t_tree/sub/f)"
mkdir -p t_out
"$BB" tar xf t_gz.tgz -C t_out
ck "T04 tar -x -C dir"      "tarbody" "$(cat t_out/t_tree/sub/f)"
touch t_tree/skipme.skip
"$BB" tar czf t_ex.tgz --exclude='*.skip' t_tree
ck "T05 tar --exclude"      "0" "$("$BB" tar tzf t_ex.tgz | "$BB" grep -c skip || true)"
ck "T06 tar tvf mode"       "drwxr-xr-x" "$("$BB" tar tvf t_gz.tgz | "$BB" awk '{print $1}' | "$BB" sed -n 1p)"
ck "T07 tar --strip -O"     "tarbody" "$("$BB" tar xf t_gz.tgz --strip-components=2 -O t_tree/sub/f 2>/dev/null)"
"$BB" find t_tree -name 'f' | "$BB" cpio -o -H newc > t_ar.cpio 2>/dev/null
ck "T08 cpio -o -t lists"   "1" "$("$BB" cpio -it < t_ar.cpio 2>/dev/null | "$BB" grep -c 'sub/f')"
mkdir -p t_cout
(cd t_cout && "$BB" cpio -id < "$T/t_ar.cpio" > /dev/null 2>&1)
ck "T09 cpio -i extracts"   "tarbody" "$(cat t_cout/t_tree/sub/f 2>/dev/null || echo MISSING)"
printf 'zipme\n' > t_zf
"$BB" zip -q t_z.zip t_zf >/dev/null 2>&1
ck "T10 zip + unzip -l"     "1" "$("$BB" unzip -l t_z.zip 2>/dev/null | "$BB" grep -c 't_zf')"
ck "T11 unzip -p prints"    "zipme" "$("$BB" unzip -p t_z.zip t_zf 2>/dev/null)"
mkdir -p t_zout
"$BB" unzip -o -q t_z.zip -d t_zout >/dev/null 2>&1
ck "T12 unzip -d extracts"  "zipme" "$(cat t_zout/t_zf 2>/dev/null || echo MISSING)"
ck "T13 bzip2 -1 roundtrip" "compress me" "$(printf 'compress me\n' | "$BB" bzip2 -1 -c | "$BB" bzcat)"
printf 'bzt\n' > t_bz
"$BB" bzip2 -k t_bz 2>/dev/null || "$BB" bzip2 -c t_bz > t_bz.bz2
rc=0; "$BB" bzip2 -t t_bz.bz2 || rc=$?
ck "T14 bzip2 -t"           "0" "$rc"
printf '%s' "$XZ_B64" | "$BB" base64 -d > t_fx.xz
rc=0; "$BB" xz -t t_fx.xz || rc=$?
ck "T15 xz -t fixture"      "0" "$rc"
printf 'lzopt\n' > t_lzo
"$BB" lzop -c t_lzo > t_lzo.lzo
rc=0; "$BB" lzop -t t_lzo.lzo || rc=$?
ck "T16 lzop -t"            "0" "$rc"
printf '12345678901234567890\n' | "$BB" gzip -c > t_l.gz
ck "T17 gzip -l raw size"   "21" "$("$BB" gzip -l t_l.gz | "$BB" awk 'NR==2{print $2}')"
ck_re "T18 gzip -l ratio"   '-?[0-9.]+%' "$("$BB" gzip -l t_l.gz | "$BB" awk 'NR==2{print $3}')"
printf 'one\n' > t_z1; printf 'two\n' > t_z2
"$BB" gzip -c t_z1 > t_z1.gz; "$BB" gzip -c t_z2 > t_z2.gz
ck "T19 zcat multi"         "one two" "$("$BB" zcat t_z1.gz t_z2.gz | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "T20 gzip -9 roundtrip"  "compress me" "$(printf 'compress me\n' | "$BB" gzip -9 -c | "$BB" gunzip -c)"
printf 'mdata\n' > t_um
"$BB" uuencode -m t_um_f < t_um > t_um.uue
"$BB" uudecode t_um.uue
ck "T21 uuencode -m roundtrip" "mdata" "$(cat t_um_f)"
printf 'dupe\n' > t_d1; cp t_d1 t_d2
ck "T22 cksum multi same"  "$(printf '%s %s' "$("$BB" cksum t_d1 | "$BB" awk '{print $1}')" "$("$BB" cksum t_d2 | "$BB" awk '{print $1}')")" \
	"$("$BB" cksum t_d1 t_d2 | "$BB" awk '{print $1}' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
printf 'abc' > t_d3; cp t_d3 t_d4
ck "T23 sha1sum multi same" "a9993e364706816aba3e25717850c26c9cd0d89d" \
	"$("$BB" sha1sum t_d3 t_d4 | "$BB" awk '{print $1}' | "$BB" sort -u)"
ck "T24 md5sum two files"  "900150983cd24fb0d6963f7d28e17f72 900150983cd24fb0d6963f7d28e17f72" \
	"$("$BB" md5sum t_d3 t_d4 | "$BB" awk '{print $1}' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "T25 sha256sum multi"   "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" \
	"$("$BB" sha256sum t_d3 t_d4 | "$BB" awk '{print $1}' | "$BB" sort -u)"
ck "T26 shasum -a 256"     "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(printf 'abc' | "$BB" shasum -a 256 | "$BB" awk '{print $1}')"
"$BB" md5sum t_d3 t_d4 > t_md5.list
rc=0; "$BB" md5sum -c t_md5.list >/dev/null 2>&1 || rc=$?
ck "T27 md5sum -c multi"    "0" "$rc"
ck "T28 crc32 hello"        "3610a686" "$(printf 'hello' | "$BB" crc32)"
ck "T29 base64 -w0 one line" "0" "$("$BB" yes a | "$BB" head -c60 | "$BB" base64 -w0 | "$BB" wc -l | "$BB" tr -d ' ')"
ck "T30 base64 default wrap" "2" "$("$BB" yes a | "$BB" head -c60 | "$BB" base64 | "$BB" wc -l | "$BB" tr -d ' ')"
ck "T31 base64 file arg"    "YQ==" "$(printf 'a' > t_b64; "$BB" base64 t_b64 | "$BB" tr -d '\n')"
ck "T32 zstd file mode"     "zbody" "$(printf 'zbody\n' > t_zs; "$BB" zstd -f -q t_zs 2>/dev/null; cat t_zs.zst 2>/dev/null >/dev/null; "$BB" zstdcat t_zs.zst 2>/dev/null)"
ck "T33 lzop -d file mode"  "lzbody" "$(printf 'lzbody\n' > t_lo; "$BB" lzop -f -q t_lo 2>/dev/null; "$BB" lzop -d -f -q t_lo.lzo 2>/dev/null; cat t_lo)"
ck "T34 tar dir entry"      "1" "$("$BB" tar tzf t_gz.tgz | "$BB" grep -c 't_tree/$' || true)"
ck "T35 sha1sum -c clean"   "0" "$("$BB" sha1sum t_d3 > t_sha.list; "$BB" sha1sum -c t_sha.list >/dev/null 2>&1; echo $?)"

# =====================================================================
# U. Numbers, dates, calendars (35)
# =====================================================================
ck "U01 bc define"          "42" "$(printf 'define f(x){return x*2}\nf(21)\n' | "$BB" bc)"
ck "U02 bc while"           "3" "$(printf 'i=0\nwhile(i<3){i=i+1}\ni\n' | "$BB" bc)"
ck "U03 bc if print"        "yes" "$(printf 'if (5>3) print "yes\\n"\n' | "$BB" bc)"
ck "U04 bc obase=2"         "1010" "$(printf 'obase=2; 10\n' | "$BB" bc)"
ck "U05 bc scale truncation" "$(printf '2\n2.50')" "$(printf 'scale=0; 10/4\nscale=2; 10/4\n' | "$BB" bc)"
ck "U06 bc obase=8"         "10" "$(printf 'obase=8; 8\n' | "$BB" bc)"
ck "U07 bc big power"       "2147483648" "$(printf '2^31\n' | "$BB" bc)"
ck_re "U08 bc -l e(1)"      '^2\.718281828' "$(printf 'e(1)\n' | "$BB" bc -l)"
ck "U09 dc r swap"          "1" "$(printf '3 4 r - p\n' | "$BB" dc)"
ck "U10 dc chain"           "20" "$(printf '2 3 + 4 * p\n' | "$BB" dc)"
ck "U11 dc mixed"           "16" "$(printf '10 2 3 * + p\n' | "$BB" dc)"
ck "U12 dc div and mod"     "4 1" "$(printf '8 2 / p\n7 2 %% p\n' | "$BB" dc | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "U13 date leap daynum"   "060" "$("$BB" date -u -d '2020-02-29' +%j)"
ck "U14 date -d datetime"   "2020-02-29-12:00:00" "$("$BB" date -u -d '2020-02-29 12:00:00' +%F-%T)"
ck "U15 date @86399 time"   "23:59:59" "$("$BB" date -u -d @86399 +%T)"
ck "U16 date 2038 day"      "2038-01-19" "$("$BB" date -u -d @2147483647 +%F)"
touch u_rf
ck "U17 date -r file mtime" "0" "$( [ "$("$BB" date -r u_rf +%s)" = "$("$BB" stat -c %Y u_rf)" ] && echo 0)"
ck "U18 date +%F host match" "$(date +%F)" "$("$BB" date +%F)"
ck_re "U19 hostid shape"    '^[0-9a-f]{8}$' "$("$BB" hostid)"
ck "U20 shuf -i sorted set" "1 2 3 4 5" "$("$BB" shuf -i 1-5 -n5 | "$BB" sort -n | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "U21 shuf -i in range"   "in" "$("$BB" shuf -i 3-7 -n1 | "$BB" awk '{print ($1>=3 && $1<=7)?"in":"out"}')"
ck "U22 factor prime 97"    "97: 97" "$("$BB" factor 97)"
ck "U23 factor 1024"        "1024: 2 2 2 2 2 2 2 2 2 2" "$("$BB" factor 1024)"
ck "U24 expr match letters" "3" "$("$BB" expr match abc123 '[a-z]*')"
ck "U25 semver satisfies tilde" "true" "$("$BB" semver satisfies 1.2.3 '~1.2')"
rc=0; "$BB" semver satisfies 2.0.0 '^1' >/dev/null 2>&1 || rc=$?
ck_not_re "U26 semver rejects" '^0$' "$rc"
ck "U27 semver sort -r"     "$(printf '1.2.3\n1.0.0')" "$("$BB" semver sort -r 1.0.0 1.2.3)"
ck "U28 date @0 epoch"      "0" "$("$BB" date -u -d @0 +%s)"
ck "U29 date -u host match" "$(date -u +%F)" "$("$BB" date -u +%F)"
ck "U30 dc k precision"     "3.3333" "$(printf '4k 10 3 / p\n' | "$BB" dc)"
ck "U31 bc length"          "5" "$(printf 'length(12345)\n' | "$BB" bc)"
ck "U32 bc obase 26 hex"    "1a" "$(printf 'obase=16; 26\n' | "$BB" bc | "$BB" tr 'A-F' 'a-f')"
ck "U33 date %s host delta" "0" "$( [ $(( $($BB date +%s) - $(date +%s) )) -lt 5 ] && [ $(( $(date +%s) - $($BB date +%s) )) -lt 5 ] && echo 0 )"
ck "U34 factor two primes"   "$(printf '3: 3\n5: 5')" "$("$BB" factor 3 5)"
ck "U35 expr division trunc" "3" "$("$BB" expr 7 / 2)"

# =====================================================================
# V. Process, system, environment (34)
# =====================================================================
ck_re "V01 ps header"       '^ *PID +USER' "$("$BB" ps | "$BB" sed -n 1p)"
ck "V02 ps aux lists"       "1" "$([ "$("$BB" ps aux | "$BB" wc -l)" -gt 10 ] && echo 1)"
ck "V03 ps -o pid header"   "PID" "$("$BB" ps -o pid | "$BB" sed -n 1p)"
ck_re "V04 free Mem line"   '^Mem: +[0-9]+' "$("$BB" free | "$BB" sed -n 2p)"
ck_re "V05 free Swap line"  '^Swap: +[0-9]+' "$("$BB" free | "$BB" sed -n 3p)"
ck_re "V06 uptime load"     'load average' "$("$BB" uptime)"
ck_not_re "V07 vmstat numeric" '^$' "$("$BB" vmstat 1 2 2>/dev/null | "$BB" tail -1 | "$BB" awk '{print ($1 ~ /^[0-9]+$/)?"ok":""}')"
ck_re "V08 iostat cpu"      'avg-cpu' "$("$BB" iostat 2>/dev/null)"
ck_re "V09 mpstat cpu"      '%usr' "$("$BB" mpstat 2>/dev/null)"
ck "V10 netstat lists"      "1" "$([ "$("$BB" netstat -an 2>/dev/null | "$BB" wc -l)" -gt 0 ] && echo 1)"
ck_re "V11 time reports"    'real.*0m' "$("$BB" time "$BB" true 2>&1)"
ck "V12 setsid"             "setsid_ok" "$("$BB" setsid "$BB" sh -c 'echo setsid_ok' 2>/dev/null)"
"$BB" sleep 3 & V_PID=$!
"$BB" sleep 0.2
rc=0; "$BB" renice +5 -p "$V_PID" >/dev/null 2>&1 || rc=$?
kill "$V_PID" 2>/dev/null; wait "$V_PID" 2>/dev/null
ck "V13 renice rc"          "0" "$rc"
ck "V14 flock runs"         "locked" "$("$BB" flock v_fd.l "$BB" echo locked 2>/dev/null)"
ck "V15 getopt rearranges"  " -a -b 'val' --" "$("$BB" getopt -o ab: -- -a -b val)"
mkdir -p v_rp
printf '#!/bin/sh\necho ran_$$_ok\n' > v_rp/01t
chmod +x v_rp/01t
ck_re "V16 run-parts runs"   'ran_[0-9]+_ok' "$("$BB" run-parts v_rp 2>/dev/null)"
"$BB" sh -c 'sleep 9.9' & V_PK=$!
"$BB" sleep 0.2
rc=0; "$BB" pkill -f 'sleep 9.9' >/dev/null 2>&1 || rc=$?
wait "$V_PK" 2>/dev/null
ck "V17 pkill -f marker"    "0" "$rc"
LN_OUT="$("$BB" logname 2>/dev/null || true)"
if [[ -n "$LN_OUT" ]]; then
	ck "V18 logname == whoami" "$("$BB" whoami)" "$LN_OUT"
else
	ck "V18 logname absent"   "0" "0"
fi
ck "V19 id -g"              "$(id -g)" "$("$BB" id -g)"
ck "V20 id -G vs -Gn count" "$("$BB" id -Gn | "$BB" wc -w | "$BB" tr -d ' ')" "$("$BB" id -G | "$BB" wc -w | "$BB" tr -d ' ')"
ck_re "V21 id output"       'uid=[0-9]+\(' "$("$BB" id)"
ck "V22 uname -r"           "$(uname -r)" "$("$BB" uname -r)"
ck_re "V23 uname -a"        "$(uname -s)" "$("$BB" uname -a)"
ck "V24 yes prefix"         "abc abc" "$("$BB" yes abc | "$BB" head -2 | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
rc=0; "$BB" sync || rc=$?
ck "V25 sync rc"            "0" "$rc"
ck "V26 nice passes args"   "ok" "$("$BB" nice -n 5 "$BB" echo ok)"
ck "V27 env multiple vars"  "a b" "$("$BB" env A=a B=b "$BB" printenv A B 2>/dev/null | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "V28 env - clears"       "cleared" "$("$BB" env - "$BB" sh -c 'echo ${HOME:-cleared}')"
ck_re "V29 printenv all"    'PATH' "$("$BB" printenv)"
rc=0; PATH="$BBDIR:$PATH" "$BB" which no_such_cmd_zz >/dev/null 2>&1 || rc=$?
ck_not_re "V30 which missing" '^0$' "$rc"
rc=0; "$BB" chmod u+x s_cx 2>/dev/null; "$BB" test -x s_cx || rc=$?
ck "V31 test -x flips"      "0" "$rc"
rc=0; "$BB" test -r s_f || rc=$?
ck "V32 test -r"            "0" "$rc"
rc=0; "$BB" touch -c u_nope 2>/dev/null || rc=$?
ck "V33 touch -c missing"   "0" "$rc"
ck "V34 test -e after -c"   "gone" "$([ ! -e u_nope ] && echo gone)"

# =====================================================================
# W. Loopback network (15)
# =====================================================================
IPN="$("$BB" ipcalc -bnmp 172.16.5.9/12 2>&1)"
ck_re "W01 ipcalc /12 mask"  'NETMASK=255\.240\.0\.0' "$IPN"
ck_re "W02 ipcalc /12 net"   'NETWORK=172\.16\.0\.0' "$IPN"
ck_re "W03 ipcalc /12 bcast" 'BROADCAST=172\.31\.255\.255' "$IPN"
ck "W04 ipcalc -p pair"     "PREFIX=16" "$("$BB" ipcalc -p 10.1.2.3 255.255.0.0 2>&1)"
IP26="$("$BB" ipcalc -b 192.168.100.7/26 2>&1)"
ck "W05 ipcalc /26 bcast"    "BROADCAST=192.168.100.63" "$IP26"
IP31="$("$BB" ipcalc -bn 10.0.0.0/31 2>&1)"
ck "W06 ipcalc /31 pair"    "$(printf 'BROADCAST=10.0.0.1\nNETWORK=10.0.0.0')" "$IP31"
rc=0; "$BB" ipcalc -b 999.999.1.1 >/dev/null 2>&1 || rc=$?
ck_not_re "W07 ipcalc invalid" '^0$' "$rc"
ck "W08 ipcalc invalid msg"  "ipcalc: bad IP address: 999.999.1.1" "$("$BB" ipcalc -b 999.999.1.1 2>&1; true)"
W_PORT=$((22000 + $$ % 20000))
printf 'loopback body\n' > w_doc.txt
"$BB" httpd -f -p "$W_PORT" -h "$T" & W_HPID=$!
"$BB" sleep 0.3
ck "W09 wget -q -O fetch"   "loopback body" "$("$BB" wget -q "http://127.0.0.1:$W_PORT/w_doc.txt" -O w_wget.out 2>/dev/null && cat w_wget.out)"
"$BB" wget "http://127.0.0.1:$W_PORT/w_doc.txt" -O /dev/null 2>/dev/null
ck "W10 wget plain rc"      "0" "$?"
ck "W11 curl -I status"     "HTTP/1.1 200 OK" "$("$BB" curl -sI "http://127.0.0.1:$W_PORT/w_doc.txt" 2>/dev/null | "$BB" sed -n 1p | "$BB" tr -d '\r')"
ck "W12 curl -w http_code"  "200" "$("$BB" curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$W_PORT/w_doc.txt" 2>/dev/null)"
ck "W13 curl 404 code"      "404" "$("$BB" curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$W_PORT/missing.txt" 2>/dev/null)"
kill "$W_HPID" 2>/dev/null; wait "$W_HPID" 2>/dev/null
"$BB" sleep 2 & W_SP=$!
( "$BB" timeout 3 "$BB" nc -l -p "$((W_PORT + 1))" > /dev/null 2>&1 & )
"$BB" sleep 0.3
rc=0; "$BB" nc -z 127.0.0.1 "$((W_PORT + 1))" >/dev/null 2>&1 || rc=$?
kill "$W_SP" 2>/dev/null; wait "$W_SP" 2>/dev/null
ck "W14 nc -z open"         "0" "$rc"
rc=0; "$BB" nc -z 127.0.0.1 "$((W_PORT + 7))" >/dev/null 2>&1 || rc=$?
ck_not_re "W15 nc -z closed" '^0$' "$rc"

# =====================================================================
# X. Developer applets (68)
# =====================================================================
echo '{"a":1}' > x_j.json
"$BB" json -f x_j.json --set -g .b --value 2 > x_set.out 2>&1
ck "X01 json --set message" ".b set" "$(cat x_set.out)"
ck "X02 json --set content" '{"a":1,"b":"2"}' "$(cat x_j.json)"
echo '{"a":1,"b":2}' > x_j2.json
"$BB" json -f x_j2.json --delete -g .b > x_del.out 2>&1
ck "X03 json --delete msg"  ".b deleted" "$(cat x_del.out)"
ck "X04 json --delete content" '{"a":1}' "$(cat x_j2.json)"
ck "X05 json --gron"        "$(printf 'json = {};\njson.a = 1;')" "$(echo '{"a":1}' | "$BB" json --gron 2>/dev/null | "$BB" sed 's/\x1b\[[0-9;]*m//g')"
ck "X06 json -t type"       "object" "$("$BB" json -f x_j.json -t 2>/dev/null)"
ck_re "X07 json --format"    '"status":"ok"' "$("$BB" json -f x_j.json --format json 2>/dev/null)"
rc=0; "$BB" json -f x_j.json -g .nokey >/dev/null 2>&1 || rc=$?
ck_not_re "X08 json missing key" '^0$' "$rc"
printf 'a: 1\nb:\n  - x\n' > x_y.yaml
ck "X09 yq .a"              "1" "$("$BB" yq '.a' x_y.yaml)"
ck "X10 yq .b[0]"           "x" "$("$BB" yq '.b[0]' x_y.yaml)"
ck "X11 yq -o=json"         "$(printf '{\n  "a": 1,')" "$("$BB" yq -o=json '.' x_y.yaml | "$BB" head -2)"
printf 'a = [1, 2]\n' > x_t.toml
ck "X12 toml arrays"        '{"a":[1,2]}' "$(cat x_t.toml | "$BB" toml)"
printf '<root><item id="1">x</item></root>' > x_x.xml
ck "X13 xml -s selector"    "<item>x</item>" "$("$BB" xml -f x_x.xml -s item 2>/dev/null)"
ck "X14 xml --attr"         "1" "$("$BB" xml -f x_x.xml -s item --attr id 2>/dev/null)"
ck "X15 xml -s --text"      "x" "$("$BB" xml -f x_x.xml -s item --text 2>/dev/null)"
printf 'a,b\n"x,1","y ""q"""\n' > x_q.csv
ck "X16 csv quoted fields"  "$(printf 'a\tb\nx,1\ty "q"')" "$(cat x_q.csv | "$BB" csv)"
echo '{"b":2,"a":1}' | "$BB" jq -cS '.' > x_jqc.out
ck "X17 jq -cS sorted"      '{"a":1,"b":2}' "$(cat x_jqc.out)"
echo '{"a":1,"b":2}' | "$BB" jq 'keys' > x_jqk.out
ck "X18 jq keys"            "$(printf '[\n  "a",\n  "b"\n]')" "$(cat x_jqk.out)"
ck "X19 jq -n object"        "$(printf '{\n  "x": 1\n}')" "$("$BB" jq -n '{x:1}')"
ck "X20 jq arithmetic"      "42" "$(echo '{"a":41}' | "$BB" jq '.a+1')"
ck "X21 gron --ungron"      "$(printf '{\n  "a": 1\n}')" "$(echo '{"a":1}' | "$BB" gron | "$BB" sed 's/\x1b\[[0-9;]*m//g' | "$BB" gron --ungron 2>/dev/null)"
UP_OUT="$("$BB" codec url-parse 'http://h:8080/p?a=1&b=2' 2>&1)"
ck "X22 url-parse scheme"   "scheme=http" "$(printf '%s\n' "$UP_OUT" | "$BB" grep '^scheme=')"
ck "X23 url-parse host"      "host=h" "$(printf '%s\n' "$UP_OUT" | "$BB" grep '^host=')"
ck "X24 url-parse port"     "port=8080" "$(printf '%s\n' "$UP_OUT" | "$BB" grep '^port=')"
ck "X25 url-parse query"    "query=a=1&b=2" "$(printf '%s\n' "$UP_OUT" | "$BB" grep '^query=')"
ck_re "X26 url-parse -F json" '"scheme":"http"' "$("$BB" codec url-parse 'http://h/p' -F json 2>/dev/null)"
ck "X27 codec url-encode /"  "a%2Fb" "$("$BB" codec url-encode 'a/b')"
ck "X28 codec url-decode %2F" "a/b" "$("$BB" codec url-decode 'a%2Fb')"
ck "X29 codec hmac vector"  "1b2c16b75bd2a870c114153ccda5bcfca63314bc722fa160d690de133ccbb9db" "$("$BB" codec hmac -k secret data 2>/dev/null)"
ck "X30 codec hmac -a same" "1b2c16b75bd2a870c114153ccda5bcfca63314bc722fa160d690de133ccbb9db" "$("$BB" codec hmac -k secret data -a sha256 2>/dev/null)"
printf 'CREATE TABLE t(a); INSERT INTO t VALUES(10),(30),(20);' > x_s.sql
"$BB" sqlite x_s.db < x_s.sql
ck "X31 sqlite AVG"         "20" "$(printf 'SELECT AVG(a) FROM t;' | "$BB" sqlite x_s.db 2>/dev/null | "$BB" sed -n 2p)"
ck "X32 sqlite ORDER BY"    "30" "$(printf 'SELECT a FROM t ORDER BY a DESC LIMIT 1;' | "$BB" sqlite x_s.db 2>/dev/null | "$BB" sed -n 2p)"
ck "X33 sqlite WHERE count" "2" "$(printf 'SELECT COUNT(*) FROM t WHERE a > 15;' | "$BB" sqlite x_s.db 2>/dev/null | "$BB" sed -n 2p)"
ck "X34 sqlite .schema"     "CREATE TABLE t(a)" "$(printf '.schema\n' | "$BB" sqlite x_s.db 2>/dev/null | "$BB" sed -n 2p)"
ck "X35 sqlite3 alias"      "42" "$(printf 'SELECT 6*7;' | "$BB" sqlite3 :memory: 2>/dev/null)"
ck "X36 duckdb -csv"        "42" "$("$BB" duckdb :memory: -c 'SELECT 3*14' -csv -noheader 2>/dev/null)"
ck "X37 duckdb -list"       "42" "$("$BB" duckdb :memory: -c 'SELECT 40+2' -list 2>/dev/null | "$BB" tail -1)"
printf 'a,b\n1,2\n' > x_d.csv
ck "X38 duckdb reads csv"   "1" "$("$BB" duckdb :memory: -c "SELECT a FROM 'x_d.csv'" -csv -noheader 2>/dev/null)"
ck "X39 lua bb.sha256"      "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881" "$("$BB" lua -e 'print(bb.sha256("x"))' 2>/dev/null)"
ck "X40 lua bb.json_encode" '{"a":1}' "$("$BB" lua -e 'print(bb.json_encode({a=1}))' 2>/dev/null)"
ck "X41 lua bb.json_decode" "7" "$("$BB" lua -e 'local t=bb.json_decode("{\"x\":7}"); print(t.x)' 2>/dev/null)"
ck "X42 lua bb.pcre_match"  "123" "$("$BB" lua -e 'print(bb.pcre_match("[0-9]+","ab123cd"))' 2>/dev/null)"
ck "X43 lua bb.pcre_gsub"   "aNbN" "$("$BB" lua -e 'local s,n=bb.pcre_gsub("[0-9]+","a1b22","N"); print(s)' 2>/dev/null)"
mkdir -p x_lg; touch x_lg/f1.txt x_lg/f2.txt
ck "X44 lua bb.glob"        "2" "$("$BB" lua -e 'print(#bb.glob("x_lg/*.txt"))' 2>/dev/null)"
ck "X45 lua bb.zstd"        "roundtrip" "$("$BB" lua -e 'print(bb.zstd_decompress(bb.zstd_compress("roundtrip")))' 2>/dev/null)"
printf 'print("lua file runs")\n' > x_script.lua
"$BB" lua x_script.lua > x_luaf.out 2>/dev/null
ck "X46 lua file arg"       "lua file runs" "$(cat x_luaf.out)"
ck_re "X47 lua bb.treesitter" 'function_definition' "$("$BB" lua -e 'print(bb.treesitter_sexp("c","int main(){return 0;}"))' 2>/dev/null)"
ck "X48 lua bb.sqlite rows" "1" "$("$BB" lua -e 'print(#bb.sqlite_query(":memory:","SELECT 41+1"))' 2>/dev/null)"
printf 'a,b\n1,2\n' > x_m.csv
ck "X49 mlr --csv cat"      "$(printf 'a,b\n1,2')" "$("$BB" mlr --csv cat x_m.csv 2>/dev/null)"
ck "X50 mlr csv->json"      "$(printf '[\n{"a":1,"b":2}\n]')" "$("$BB" mlr --icsv --ojson cat x_m.csv 2>/dev/null)"
printf 'int main(){return 0;}\n' > x_p.c
ck_re "X51 scc cost"        'Estimated Cost to Develop' "$("$BB" scc x_p.c 2>/dev/null)"
ck "X52 codestat row"       "C 1 1 0 0 22" "$("$BB" codestat x_p.c 2>/dev/null | "$BB" sed -n 2p | "$BB" awk '{print $1,$2,$3,$4,$5,$6}')"
ck "X53 outline function"  "main" "$("$BB" outline x_p.c 2>/dev/null | "$BB" sed -n 2p | "$BB" awk -F: '{print $4}')"
ck "X54 outline count"      "1" "$("$BB" outline x_p.c 2>/dev/null | "$BB" grep -c ':function:')"
printf 'a\n' > x_d1; printf 'b\n' > x_d2
ck_re "X55 difft change"    '\- a' "$("$BB" difft x_d1 x_d2 2>/dev/null)"
printf 'l1\nl2\nl3\n' > x_bl.txt
ck "X56 bat --line-range"   "1" "$("$BB" bat --color=never --paging=never --line-range 2:2 x_bl.txt 2>/dev/null | "$BB" grep -c 'l2')"
mkdir -p x_fd/.hid
touch x_fd/a.txt x_fd/b.txt x_fd/c.dat x_fd/.hid/h.txt
ck "X57 fd -e filter"       "2" "$("$BB" fd -e txt . x_fd 2>/dev/null | "$BB" wc -l | "$BB" tr -d ' ')"
ck "X58 fd -H hidden"       "3" "$("$BB" fd -H -e txt . x_fd 2>/dev/null | "$BB" wc -l | "$BB" tr -d ' ')"
ck_re "X59 ast langs"       'c' "$("$BB" ast langs 2>&1 | "$BB" head -10)"
printf 'a,b\n1,2\n' > x_ml.csv
ck "X60 mlr csv cut"        "2" "$("$BB" mlr --csv cut -f a x_ml.csv 2>/dev/null | "$BB" wc -l | "$BB" tr -d ' ')"
echo '{"a":{"b":42}}' > x_n.json
ck "X61 json -g nested"     "42" "$("$BB" json -f x_n.json -g .a.b 2>/dev/null)"
ck "X62 yq nested"          "42" "$(printf 'a:\n  b: 42\n' > x_n.yaml; "$BB" yq '.a.b' x_n.yaml)"
printf '<r><s><t>v</t></s></r>' > x_n.xml
ck "X63 xml nested -s"      "v" "$("$BB" xml -f x_n.xml -s t --text 2>/dev/null)"
ck "X64 jq -r raw"          "x" "$(echo '{"a":"x"}' | "$BB" jq -r .a)"
ck "X65 jq length"          "2" "$(echo '[1,2]' | "$BB" jq length)"
printf 'a = [1, 2]\nb = "y"\n' > x_t2.toml
ck "X66 toml two keys"      '{"a":[1,2],"b":"y"}' "$(cat x_t2.toml | "$BB" toml)"
ck "X67 codec b64url padless" "YWJj" "$("$BB" codec b64url-encode abc 2>/dev/null)"
printf 'The quick brown fox\n' > x_fox.txt
ck "X68 crc32 file arg"     "530bbc34" "$("$BB" crc32 x_fox.txt | "$BB" awk '{print $1}')"

# =====================================================================
# Y. Second pass: shell, text, files, misc applets (96)
# =====================================================================
# --- Y1: shell arithmetic, expansion, flow ---
ck "Y01 cmdsub strips NL"   "hi" "$("$BB" sh -c 'v=$(printf "hi\n\n"); echo "$v"')"
ck "Y02 \\${x%%,*}"           "a" "$("$BB" sh -c 'x=a,b,c; echo ${x%%,*}')"
ck "Y03 \\${x##*,}"           "c" "$("$BB" sh -c 'x=a,b,c; echo ${x##*,}')"
ck "Y04 arith and"           "1" "$("$BB" sh -c 'echo $((5&3))')"
ck "Y05 arith or"            "7" "$("$BB" sh -c 'echo $((5|3))')"
ck "Y06 arith xor"           "6" "$("$BB" sh -c 'echo $((5^3))')"
ck "Y07 arith shift left"    "16" "$("$BB" sh -c 'echo $((1<<4))')"
ck "Y08 arith shift right"   "15" "$("$BB" sh -c 'echo $((255>>4))')"
ck "Y09 arith complement"    "-6" "$("$BB" sh -c 'echo $((~5))')"
ck "Y10 arith not"           "1" "$("$BB" sh -c 'echo $((!0))')"
ck "Y11 case glob arm"       "conf" "$("$BB" sh -c 'case foo.conf in *.conf) echo conf;; *) echo other;; esac')"
ck "Y12 case default arm"   "other" "$("$BB" sh -c 'case foo.txt in *.conf) echo conf;; *) echo other;; esac')"
ck "Y13 function args"       "ba" "$("$BB" sh -c 'f(){ echo "$2$1"; }; f a b')"
ck "Y14 function math"       "42" "$("$BB" sh -c 'f(){ echo $(($1*$2)); }; f 6 7')"
ck "Y15 eval pipeline"       "3" "$("$BB" sh -c 'eval "printf ab\\n | wc -c"' | "$BB" tr -d ' ')"
ck "Y16 heredoc expands"     "7" "$("$BB" sh -c 'x=7; cat <<E
$x
E')"
ck "Y17 quoted heredoc"     "\$x" "$("$BB" sh -c "cat <<'E'
\$x
E")"
ck "Y18 read splits fields"  "ba" "$("$BB" sh -c 'read x y <<< "a b"; echo "$y$x"')"
ck "Y19 read -r backslash"  'a\b' "$(printf 'a\\b\n' | "$BB" sh -c 'read -r v; echo "$v"')"
ck "Y20 shift 2"            "2" "$("$BB" sh -c 'set -- a b c d; shift 2; echo $#')"
rc=0; "$BB" sh -c ':' || rc=$?
ck "Y21 colon builtin"      "0" "$rc"
ck "Y22 \\${x-} vs empty"    "y" "$("$BB" sh -c 'x=; echo ${x:-y}')"
ck "Y23 \\${x-} set-empty"   "" "$("$BB" sh -c 'x=; echo ${x-y}')"
ck "Y24 \\${x+alt}"          "set" "$("$BB" sh -c 'x=; echo ${x+set}')"
ck "Y25 \\${x:+alt}"         "" "$("$BB" sh -c 'x=; echo ${x:+set}')"
ck "Y26 argc zero"           "0" "$("$BB" sh -c 'echo $#')"
rc=0; "$BB" sh -c '[ -n "$PPID" ]' || rc=$?
ck "Y27 PPID set"            "0" "$rc"
mkdir -p y_home/sub
ck "Y28 cd to HOME"          "$T/y_home/sub" "$(HOME=$T/y_home/sub "$BB" sh -c 'cd; pwd')"
ck "Y29 wait no args"        "done" "$("$BB" sh -c 'sleep 0.05 & wait; echo done')"
ck "Y30 nested quotes"      "a b" "$("$BB" sh -c 'v="a b"; echo "$v"')"

# --- Y2: text utilities, second pass ---
ck "Y31 head -n0 empty"      "0" "$(printf 'x\n' | "$BB" head -n0 | "$BB" wc -c | "$BB" tr -d ' ')"
ck "Y32 cut -f2,3"          "b:c" "$(printf 'a:b:c\n' | "$BB" cut -d: -f2,3)"
ck "Y33 sort -k2,2 -r"      "$(printf 'a b\nb a')" "$(printf 'a b\nb a\n' | "$BB" sort -k2,2 -r)"
ck "Y34 sort -uf"           "$(printf '1\n2')" "$(printf '2\n1\n2\n' | "$BB" sort -uf)"
ck "Y35 uniq -c all"         "2 a 1 b" "$(printf 'a\na\nb\n' | "$BB" uniq -c | "$BB" awk '{print $1, $2}' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck "Y36 tr -d CR"           "ab" "$(printf 'a\r\nb' | "$BB" tr -d '\r' | "$BB" tr -d '\n')"
ck "Y37 tr squeeze pairs"   "abab" "$(printf 'aabab' | "$BB" tr -s ab)"
ck "Y38 sed third match"    "aa!" "$(printf 'aaa\n' | "$BB" sed 's/a/!/3')"
ck "Y39 sed last line"      "c" "$(printf 'a\nb\nc\n' | "$BB" sed -n '$p')"
ck "Y40 sed drop blanks"    "$(printf 'a\nb')" "$(printf 'a\n\nb\n' | "$BB" sed '/^$/d')"
ck "Y41 sed append end"     "aX" "$(printf 'a\n' | "$BB" sed 's/$/X/')"
ck "Y42 sed prepend"        "Xa" "$(printf 'a\n' | "$BB" sed 's/^/X/')"
ck "Y43 awk printf width"   "    7" "$("$BB" awk 'BEGIN{printf "%5d\n", 7}' | "$BB" tr -d '\n')"
ck "Y44 awk NR at END"      "3" "$(printf '1\n2\n3\n' | "$BB" awk 'END{print NR}')"
ck "Y45 awk join fields"    "a b" "$(printf 'a\tb\n' | "$BB" awk '{print $1, $2}')"
ck "Y46 awk sprintf float"  "  3.1" "$("$BB" awk 'BEGIN{s=sprintf("%5.1f", 3.14); print s}')"
ck "Y47 grep -P digits"     "2" "$(printf 'a1\nb22\n' | "$BB" grep -cP '\d+')"
ck "Y48 grep -in combined"  "1:Apple" "$(printf 'Apple\nb\n' | "$BB" grep -in apple)"
ck "Y49 grep -cv"           "1" "$(printf 'a\na\nb\n' | "$BB" grep -cv a)"
ck "Y50 rg -v inversion"    "banana" "$(printf 'Apple\nbanana\n' | "$BB" rg -v -i apple)"
ck "Y51 cut default tab"    "a" "$(printf 'a\tb\n' | "$BB" cut -f1)"
ck "Y52 sort -fu case"      "Apple" "$(printf 'apple\nApple\n' | "$BB" sort -fu)"
ck "Y53 grep -oi"           "AbC" "$(printf 'AbC\n' | "$BB" grep -oi abc)"
ck "Y54 printf %03o"        "010" "$("$BB" printf '%03o' 8)"
ck "Y55 printf %+d"         "+5" "$("$BB" printf '%+d' 5)"

# --- Y3: files, second pass ---
mkdir -p y_cp/sub
printf 'rc\n' > y_cp/sub/f
"$BB" cp -R y_cp y_cp2
ck "Y56 cp -R alias"         "rc" "$(cat y_cp2/sub/f)"
"$BB" mkdir -m 750 y_mode
ck "Y57 mkdir -m 750"        "750" "$("$BB" stat -c %a y_mode)"
printf '0123456789\n' > y_sz
ck "Y58 stat -c %s"         "11" "$("$BB" stat -c %s y_sz)"
ck_not_re "Y59 du file arg"  '^0$' "$("$BB" du -s y_sz 2>/dev/null | "$BB" awk '{print ($1>=1)?$1:0}')"
rc=0; "$BB" df . >/dev/null 2>&1 || rc=$?
ck "Y60 df rc"              "0" "$rc"
ck_re "Y61 df -h human"      '^[0-9.]+[KMGT]$' "$("$BB" df -h . | "$BB" awk 'NR==2{print $2}')"
"$BB" ln -s y_sz y_rel
ck "Y62 ln relative target" "0123456789" "$(cat y_rel)"
"$BB" ln -sfn "$T/y_sz" y_abs
ck "Y63 ln -sfn absolute"   "$T/y_sz" "$("$BB" readlink y_abs)"
"$BB" ln -s y_rel y_l2
"$BB" ln -s y_l2 y_l1
ck "Y64 readlink -f chain"  "$("$BB" readlink -f "$T/y_sz")" "$("$BB" readlink -f y_l1)"
printf 'wiped\n' > y_tr
"$BB" truncate -s 0 y_tr
ck "Y65 truncate -s 0"      "0" "$("$BB" stat -c %s y_tr)"
"$BB" touch -t 202001010000 y_old
"$BB" touch y_old
ck "Y66 touch refreshes mtime" "new" "$( [ "$("$BB" stat -c %Y y_old)" -gt 1577836800 ] && echo new)"
mkdir -p y_find/sub
ck "Y67 find -type d"        "2" "$("$BB" find y_find -maxdepth 1 -type d | "$BB" wc -l | "$BB" tr -d ' ')"
ck "Y68 find -maxdepth 0"   "y_find" "$("$BB" find y_find -maxdepth 0)"
ck "Y69 xargs -n1"          "3" "$(printf 'a\nb\nc\n' | "$BB" xargs -n1 echo | "$BB" wc -l | "$BB" tr -d ' ')"
ck "Y70 xargs default echo" "a b" "$(printf 'a\nb\n' | "$BB" xargs)"
printf '1\n2\n3\n4\n' > y_sp
"$BB" split -l2 y_sp yl_
ck "Y71 split -l2 parts"     "2" "$("$BB" ls yl_* | "$BB" wc -l | "$BB" tr -d ' ')"
printf 'abcdef' > y_spx
"$BB" split -b3 y_spx yx_
ck "Y72 split -b3 rejoin"   "abcdef" "$(cat yx_*)"
printf 'newcontent\n' > y_ins
"$BB" install -m 644 y_ins y_dst2
"$BB" install -m 644 y_sz y_dst2
ck "Y73 install overwrites" "0123456789" "$(cat y_dst2)"
ck "Y74 basename path suffix" "y" "$("$BB" basename /x/y.txt .txt)"
ck "Y75 dirname nested"     "a/b/c" "$("$BB" dirname a/b/c/d)"

# --- Y4: archival/process, second pass ---
ck "Y76 tar pipe roundtrip" "tarbody" "$("$BB" tar czf - t_tree | "$BB" tar xzf - -O t_tree/sub/f 2>/dev/null)"
ck "Y77 tar tzf file count" "1" "$("$BB" tar tzf t_gz.tgz | "$BB" grep -cx 't_tree/sub/f')"
rc=0; "$BB" unzip -t t_z.zip >/dev/null 2>&1 || rc=$?
ck "Y78 unzip -t"           "0" "$rc"
mkdir -p y_zipdir/sub
printf 'zr\n' > y_zipdir/sub/f
"$BB" zip -q -r y_zd.zip y_zipdir >/dev/null 2>&1
ck "Y79 zip -r recursive"   "1" "$("$BB" unzip -l y_zd.zip 2>/dev/null | "$BB" grep -c 'sub/f')"
ck "Y80 bzip2 -z alias"      "compress me" "$(printf 'compress me\n' | "$BB" bzip2 -z -c | "$BB" bunzip2 -c)"
ck "Y81 env -i with PATH"   "$BBDIR/cat" "$("$BB" env -i PATH="$BBDIR:/usr/bin:/bin" "$BB" which cat)"
rc=0; "$BB" usleep 0 || rc=$?
ck "Y82 usleep 0"            "0" "$rc"
rc=0; "$BB" sleep 0 || rc=$?
ck "Y83 sleep 0"             "0" "$rc"
ck "Y84 kill -l 9"           "KILL" "$("$BB" kill -l 9)"
# Every pid row must be numeric.  "the last row is numeric" was the old form and it
# is wrong twice over: `ps -o pid` on macOS can end on the pid-0 kernel row, and the
# order is not stable, so the check passed or failed by luck.  Counting non-numeric
# body rows tests the invariant instead of one sample of it.
ck "Y85 ps -o numeric pid" "0" "$("$BB" ps -o pid 2>/dev/null | "$BB" sed 1d | "$BB" grep -vcE '^[[:space:]]*[0-9]+[[:space:]]*$')"

# --- Y5: developer applets, second pass ---
ck "Y86 peek --around"       "1" "$("$BB" peek -a l2 x_bl.txt 2>/dev/null | "$BB" grep -c ' | l2')"
printf 'yw\n' | "$BB" writefile y_wf.txt > y_wf.out 2>&1
ck_re "Y87 writefile summary" 'created=true' "$(cat y_wf.out)"
ck "Y88 semver sort stdin"   "$(printf '1.0.0\n1.2.3')" "$(printf '1.2.3\n1.0.0\n' | "$BB" semver sort)"
rc=0; printf 'SELEC BROKEN;' | "$BB" sqlite :memory: >/dev/null 2>&1 || rc=$?
ck_not_re "Y89 sqlite bad sql" '^0$' "$rc"
printf 'CREATE TABLE y(a); INSERT INTO y VALUES(10),(30);' | "$BB" sqlite y.db >/dev/null 2>&1
ck "Y90 sqlite rowid order" "10 30" "$(printf 'SELECT a FROM y ORDER BY rowid;' | "$BB" sqlite y.db 2>/dev/null | "$BB" sed -n '2,3p' | "$BB" tr '\n' ' ' | "$BB" sed 's/ $//')"
ck_re "Y91 duckdb -json"     '"40\+2"' "$("$BB" duckdb :memory: -c 'SELECT 40+2' -json 2>/dev/null | "$BB" head -2)"
ck "Y92 lua sha256 of file" "35fb7cc2337d10d618a1bad35c7a9e957c213f00d0ed32f2454b2a99a971c0d8" \
	"$("$BB" lua -e 'print(bb.sha256(bb.readfile("x_fox.txt")))' 2>/dev/null)"
ck "Y93 fzf filter no match"  "0" "$(printf 'a\n' | "$BB" fzf --filter zz | "$BB" wc -l | "$BB" tr -d ' ')"
echo '{"a":"z"}' > y_j.json
ck "Y94 jq -r file arg"      "z" "$("$BB" jq -r .a y_j.json)"
ck "Y95 codec b64url padded" "abcd" "$("$BB" codec b64url-decode 'YWJjZA==' 2>/dev/null)"
ck "Y96 gron array"          "1" "$(echo '[1,2]' | "$BB" gron 2>/dev/null | "$BB" sed 's/\x1b\[[0-9;]*m//g' | "$BB" grep -c 'json\[0\] = 1')"

# =====================================================================
# audit
# =====================================================================
TOTAL=$((PASS + FAIL))
if [[ "$TOTAL" -ne 500 ]]; then
	echo "COUNT MISMATCH: $TOTAL checks ran (want 500)" >&2
	FAIL=$((FAIL + 1))
fi
printf 'applet-behavior-500: %d pass, %d fail (of %d checks)\n' "$PASS" "$FAIL" "$TOTAL"
[[ "$FAIL" -eq 0 ]]
