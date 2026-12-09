#!/bin/bash
# Coverage driver + behaviour checks for the editing applets:
#   replace (editors/replace.c), peek (coreutils/peek.c), brief (miscutils/brief.c),
#   patchapply (editors/patchapply.c), diffstat (miscutils/diffstat.c),
#   writefile (editors/writefile.c).
#
#   ./tests/cov-edit-peek-brief.sh [dist/darwin-arm64/bin/busybox]
#
# These are our own applets, so unlike the upstream sweeps this file asserts:
# the exit codes (0 ok / 1 refused / 2 usage / 3 timeout) are their contract, and
# the refusals are the point - a replace that half-applies is worse than one that
# fails.  Facts the assertions depend on, all verified against the binary:
#
#   * replace --with / --text insert text verbatim, so the caller supplies its own
#     newline;
#   * peek renders "N | line", "--" for a gap, and truncation as
#     "truncated=true next=--from-byte N";
#   * brief prints a "[brief] lines_in=..." marker line first - counts drop it;
#   * diffstat's text is "PATH +N -M", with hunks behind -H and "hunks" in ndjson.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
cleanup() {
	pkill -f "$T/" >/dev/null 2>&1 || true
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SIGNALS=0

ck() { # ck <name> <want> <got>
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-40s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() { # exercise a code path; only a crash fails the suite
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	(
		eval "$snip"
	) </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

reset_file() { printf 'alpha\nbeta\ngamma\n' >"$1"; }
sha_of() { "$BB" peek "$1" | "$BB" head -1 | "$BB" awk '{print $3}' | sed 's/^version=sha256://'; }

# ---------------------------------------------------------------- replace
reset_file r1.txt
ck "replace: literal rc" "0" "$("$BB" replace r1.txt -o alpha -n ALPHA >/dev/null 2>&1; echo $?)"
ck "replace: literal text" "ALPHA beta gamma" "$("$BB" cat r1.txt | "$BB" tr '\n' ' ' | sed 's/ $//')"

reset_file r2.txt
ck "replace: --all rc" "0" "$("$BB" replace r2.txt --old a --new x --all >/dev/null 2>&1; echo $?)"
ck "replace: --all text" "xlphx betx gxmmx" "$("$BB" cat r2.txt | "$BB" tr '\n' ' ' | sed 's/ $//')"

# "alpha beta gamma" holds five 'a's - the applet counts every occurrence.
reset_file r3.txt
ck "replace: -x 5 rc" "0" "$("$BB" replace r3.txt -o a -n x -x 5 >/dev/null 2>&1; echo $?)"
reset_file r4.txt
ck "replace: -x 3 refused" "1" "$("$BB" replace r4.txt -o a -n x -x 3 >/dev/null 2>&1; echo $?)"
ck "replace: refusal wrote nothing" "alpha" "$("$BB" sed -n 1p r4.txt)"
reset_file r5.txt
ck "replace: -x -1 all" "0" "$("$BB" replace r5.txt -o a -n x -x -1 >/dev/null 2>&1; echo $?)"

reset_file r6.txt
ck "replace: -r backref rc" "0" "$("$BB" replace r6.txt -r -o 'a(l)pha' -n 'A\1PHA' >/dev/null 2>&1; echo $?)"
ck "replace: backref text" "AlPHA" "$("$BB" sed -n 1p r6.txt)"
reset_file r7.txt
ck "replace: -r dollar group" "0" "$("$BB" replace r7.txt -r -o '(b)eta' -n 'B$1TA' >/dev/null 2>&1; echo $?)"
# $1 and \1 are the same group reference: (b)eta -> "B" + "b" + "TA"
ck "replace: dollar text" "BbTA" "$("$BB" sed -n 2p r7.txt)"

reset_file r8.txt
printf 'alpha\n' >old.txt
printf 'OMEGA\n' >new.txt
ck "replace: --old-file/--new-file" "0" \
	"$("$BB" replace r8.txt --old-file old.txt --new-file new.txt >/dev/null 2>&1; echo $?)"
ck "replace: file text" "OMEGA" "$("$BB" sed -n 1p r8.txt)"

# --with and --text are inserted verbatim: the caller supplies the line break.
reset_file r9.txt
ck "replace: --lines" "0" "$("$BB" replace r9.txt --lines 2:2 --with $'BETA\n' >/dev/null 2>&1; echo $?)"
ck "replace: lines text" "BETA" "$("$BB" sed -n 2p r9.txt)"
reset_file r10.txt
printf 'ONE\n' >with.txt
ck "replace: --with-file" "0" "$("$BB" replace r10.txt --lines 1:1 --with-file with.txt >/dev/null 2>&1; echo $?)"
ck "replace: with-file text" "ONE" "$("$BB" sed -n 1p r10.txt)"
reset_file r11.txt
ck "replace: --delete-lines" "0" "$("$BB" replace r11.txt --delete-lines 2:2 >/dev/null 2>&1; echo $?)"
ck "replace: deleted" "alpha gamma" "$("$BB" cat r11.txt | "$BB" tr '\n' ' ' | sed 's/ $//')"
reset_file r12.txt
ck "replace: --insert-before" "0" \
	"$("$BB" replace r12.txt --insert-before beta --text $'NEW\n' >/dev/null 2>&1; echo $?)"
ck "replace: insert-before text" "alpha NEW beta gamma" "$("$BB" cat r12.txt | "$BB" tr '\n' ' ' | sed 's/ $//')"
reset_file r13.txt
ck "replace: --insert-after" "0" \
	"$("$BB" replace r13.txt --insert-after beta --text $'\nNEW' >/dev/null 2>&1; echo $?)"
ck "replace: insert-after text" "alpha beta NEW gamma" "$("$BB" cat r13.txt | "$BB" tr '\n' ' ' | sed 's/ $//')"

reset_file r14.txt
HASH="$(sha_of r14.txt)"
ck "replace: --sha256 full" "0" "$("$BB" replace r14.txt -o alpha -n A --sha256 "$HASH" >/dev/null 2>&1; echo $?)"
reset_file r15.txt
PREFIX="$(sha_of r15.txt)"
PREFIX="${PREFIX:0:12}"
ck "replace: --sha256 prefix" "0" "$("$BB" replace r15.txt -o alpha -n A --sha256 "$PREFIX" >/dev/null 2>&1; echo $?)"
reset_file r16.txt
ck "replace: stale refused" "1" \
	"$("$BB" replace r16.txt -o alpha -n A --sha256 0000000000000000000000000000000000000000000000000000000000000000 >/dev/null 2>&1; echo $?)"
ck "replace: stale code" "1" \
	"$("$BB" replace r16.txt -o alpha -n A --sha256 0000000000000000 -F json 2>&1 | "$BB" grep -c 'STALE_INPUT')"

reset_file r17.txt
ck "replace: --dry-run writes nothing" "alpha" \
	"$("$BB" replace r17.txt -o alpha -n A --dry-run >/dev/null 2>&1; "$BB" sed -n 1p r17.txt)"
ck "replace: --dry-run shows diff" "1" \
	"$("$BB" replace r17.txt -o alpha -n A --dry-run 2>&1 | "$BB" grep -c '^-alpha')"
ck "replace: -B caps diff" "0" \
	"$("$BB" replace r17.txt -o alpha -n A --dry-run -B 4 >/dev/null 2>&1; echo $?)"
ck "replace: --backup rc" "0" "$("$BB" replace r17.txt -o alpha -n A --backup .orig >/dev/null 2>&1; echo $?)"
ck "replace: backup holds original" "alpha" "$("$BB" sed -n 1p r17.txt.orig)"

reset_file r18.txt
ln -sf r18.txt r18.link
ck "replace: symlink refused" "1" "$("$BB" replace r18.link -o alpha -n A >/dev/null 2>&1; echo $?)"
ck "replace: --follow ok" "0" "$("$BB" replace r18.link -o alpha -n A -L >/dev/null 2>&1; echo $?)"
ck "replace: follow wrote target" "A" "$("$BB" sed -n 1p r18.txt)"

ck "replace: NOT_FOUND rc" "1" "$("$BB" replace r18.txt -o zzz -n q >/dev/null 2>&1; echo $?)"
ck "replace: NOT_FOUND code" "1" \
	"$("$BB" replace r18.txt -o zzz -n q -F json 2>&1 | "$BB" grep -c 'NOT_FOUND')"
reset_file r19.txt
ck "replace: AMBIGUOUS rc" "1" "$("$BB" replace r19.txt -o a -n b >/dev/null 2>&1; echo $?)"
ck "replace: AMBIGUOUS code" "1" "$("$BB" replace r19.txt -o a -n b -F json 2>&1 | "$BB" grep -c 'AMBIGUOUS_MATCH')"
ck "replace: usage rc" "2" "$("$BB" replace >/dev/null 2>&1; echo $?)"
ck "replace: missing file rc" "1" "$("$BB" replace nosuch.txt -o a -n b >/dev/null 2>&1; echo $?)"
printf 'crlf\r\nline\r\n' >rcrlf.txt
ck "replace: CRLF newline not found" "1" "$("$BB" replace rcrlf.txt -o $'crlf\n' -n z >/dev/null 2>&1; echo $?)"
ck "replace: CRLF byte found" "0" "$("$BB" replace rcrlf.txt -o $'crlf\r' -n z >/dev/null 2>&1; echo $?)"
# replace treats bytes literally, so a binary file is edited, not refused.
printf 'x\0y\n' >rbin.bin
x "$BB replace rbin.bin -o x -n z"

# batch JSON: per-edit path, atomic multi-file apply, and rollback
reset_file b1.txt
cat >batch1.json <<'JSON'
{"edits":[{"path":"b1.txt","old":"alpha","new":"A"},{"path":"b1.txt","old":"gamma","new":"G"}]}
JSON
ck "replace -R edits rc" "0" "$("$BB" replace b1.txt -R batch1.json >/dev/null 2>&1; echo $?)"
ck "replace -R edits text" "A beta G" "$("$BB" cat b1.txt | "$BB" tr '\n' ' ' | sed 's/ $//')"

reset_file b2.txt
reset_file b3.txt
cat >batch2.json <<'JSON'
{"files":[
 {"path":"b2.txt","edits":[{"old":"alpha","new":"A"}]},
 {"path":"b3.txt","edits":[{"old":"zzz","new":"Q"}]}
]}
JSON
ck "replace -R rollback rc" "1" "$("$BB" replace -R batch2.json >/dev/null 2>&1; echo $?)"
ck "replace -R rolled back" "alpha" "$("$BB" sed -n 1p b2.txt)"
cat >batch3.json <<'JSON'
{"files":[
 {"path":"b2.txt","edits":[{"old":"alpha","new":"A"}]},
 {"path":"b3.txt","edits":[{"old":"gamma","new":"G"}]}
]}
JSON
ck "replace -R atomic ok" "0" "$("$BB" replace -R batch3.json >/dev/null 2>&1; echo $?)"
ck "replace -R both applied" "A/G" \
	"$(printf '%s/' "$("$BB" sed -n 1p b2.txt)")$("$BB" sed -n 3p b3.txt)"
printf '{"edits":[]}' >batch4.json
ck "replace -R empty schema" "2" "$("$BB" replace b2.txt -R batch4.json >/dev/null 2>&1; echo $?)"
printf 'not json' >batch5.json
ck "replace -R invalid json" "2" "$("$BB" replace b2.txt -R batch5.json >/dev/null 2>&1; echo $?)"
ck "replace -R missing request" "2" "$("$BB" replace b2.txt -R nosuch.json >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- peek
printf 'one\ntwo\nthree\nfour\nfive\n' >p.txt
ck "peek: numbered lines" "1" "$("$BB" peek p.txt | "$BB" grep -c '^1 | one')"
ck "peek -l A:B" "2" "$("$BB" peek -l 2:3 p.txt | "$BB" grep -c ' | ')"
ck "peek -l A:+N" "3" "$("$BB" peek -l 2:+2 p.txt | "$BB" grep -c ' | ')"
ck "peek -l A" "1" "$("$BB" peek -l 3 p.txt | "$BB" grep -c '^3 | three')"
ck "peek -l :B" "1" "$("$BB" peek -l :1 p.txt | "$BB" grep -c '^1 | one')"
ck "peek -l repeated" "2" "$("$BB" peek -l 1:1 -l 5:5 p.txt | "$BB" grep -c ' | ')"
ck "peek -l comma" "2" "$("$BB" peek -l 1:1,5:5 p.txt | "$BB" grep -c ' | ')"
ck "peek gap marker" "1" "$("$BB" peek -l 1:1,5:5 p.txt | "$BB" grep -c '^--$')"
ck "peek --around" "1" "$("$BB" peek -a three p.txt | "$BB" grep -c 'three')"
ck "peek -a -c" "3" "$("$BB" peek -a three -c 1 p.txt | "$BB" grep -c ' | ')"
ck "peek -a -c B:A" "3" "$("$BB" peek -a three -c 1:1 p.txt | "$BB" grep -c ' | ')"
ck "peek -a -b/-A" "3" "$("$BB" peek -a three -b 1 -A 1 p.txt | "$BB" grep -c ' | ')"
ck "peek -r regex" "1" "$("$BB" peek -a 't(wo|hree)' -r p.txt | "$BB" grep -c 'three')"
ck "peek -B truncates" "1" "$("$BB" peek -l 1:5 -B 40 p.txt | "$BB" grep -c 'truncated=true')"
ck "peek -B gives next" "1" "$("$BB" peek -l 1:5 -B 40 p.txt | "$BB" grep -c 'next=--from-byte')"
NEXTLINE="$("$BB" peek -l 1:5 -B 40 p.txt | "$BB" sed -n 's/.*next=--from-byte //p' | "$BB" head -1)"
ck "peek -F continues" "0" "$("$BB" peek -B 40 -F "${NEXTLINE:-0}" p.txt >/dev/null 2>&1; echo $?)"
ck "peek -F reports from_byte" "1" \
	"$("$BB" peek -B 40 -F "${NEXTLINE:-0}" p.txt | "$BB" grep -c 'from_byte=')"
ck "peek -F with -l is usage" "2" "$("$BB" peek -l 1:5 -F 4 p.txt >/dev/null 2>&1; echo $?)"
ck "peek -e reports lf" "1" "$("$BB" peek -e p.txt | "$BB" grep -c 'eol=lf')"
printf 'a\r\nb\r\n' >pcrlf.txt
ck "peek -e reports crlf" "1" "$("$BB" peek -e pcrlf.txt | "$BB" grep -c 'eol=crlf')"
ck "peek -f json" "1" "$("$BB" peek -f json p.txt | "$BB" grep -c '"results"')"
ck "peek --format json" "1" "$("$BB" peek --format json p.txt | "$BB" grep -c '"content"')"
ck "peek missing file rc" "1" "$("$BB" peek nosuch.txt >/dev/null 2>&1; echo $?)"
ck "peek usage rc" "2" "$("$BB" peek >/dev/null 2>&1; echo $?)"
ck "peek out-of-range rc" "1" "$("$BB" peek -l 900:950 p.txt >/dev/null 2>&1; echo $?)"
printf 'BIN\0ary\n' >pbin.bin
ck "peek -p preview" "1" "$("$BB" peek -p pbin.bin | "$BB" grep -c '^000000 ')"
ck "peek -p binary flag" "1" "$("$BB" peek -p pbin.bin | "$BB" grep -c 'binary=true')"
ck "peek -M too large" "1" "$("$BB" peek -M 3 p.txt >/dev/null 2>&1; echo $?)"
cat >peekreq.json <<'JSON'
{"requests":[{"path":"p.txt","lines":"1:2"}]}
JSON
ck "peek -R batch" "0" "$("$BB" peek -R peekreq.json >/dev/null 2>&1; echo $?)"
ck "peek -R output" "1" "$("$BB" peek -R peekreq.json | "$BB" grep -c '^2 | two')"

# ---------------------------------------------------------------- brief
# Every text answer starts with a "[brief] lines_in=..." marker, so record
# counts are taken after dropping it.
seq 1 50 >bnum.txt
"$BB" yes REPEAT | "$BB" head -100 >brep.txt
bf() { "$BB" brief "$@" | "$BB" grep -v '^\[brief\]'; }
ck "brief -d groups" "1" "$(bf -d brep.txt | "$BB" grep -c '^100x ')"
ck "brief plain keeps lines" "50" "$(bf bnum.txt | "$BB" wc -l | tr -d ' ')"
ck "brief -s masks digits" "1" "$(bf -s bnum.txt | "$BB" grep -c '^50x ')"
ck "brief -t orders by count" "1" "$(bf -d -t 2 brep.txt | "$BB" grep -c '^100x ')"
ck "brief -m drops below" "0" "$(bf -m 200 brep.txt | "$BB" wc -l | tr -d ' ')"
ck "brief -m keeps matches" "1" "$(bf -m 50 brep.txt | "$BB" grep -c '^100x ')"
ck "brief -o selects" "100" "$(bf -o REPEAT brep.txt | "$BB" grep -c REPEAT)"
ck "brief -x drops" "0" "$(bf -x REPEAT brep.txt | "$BB" grep -c REPEAT)"
printf 'a\nb\na\n' >bdup.txt
ck "brief -c fields" "1" "$(bf -c 1 bdup.txt | "$BB" grep -c '2x a')"
ck "brief -f projects" "a c" "$(printf 'a b c\n' | bf -f 1,3)"
ck "brief -i separator" "a-c" "$(printf 'a\tb\tc\n' | bf -f 1,3 -S '-')"
ck "brief -R records" "1" "$(printf 'go\nx\ngo\ny\n' | "$BB" brief -R go | "$BB" grep -c 'records=2')"
ck "brief -E regex" "1" "$(printf 'ab\nab\n' | bf -E -d -o 'a.' | "$BB" grep -c '2x ab')"
ck "brief --strip-ansi" "1" "$(printf '\033[31mred\033[0m\n\033[31mred\033[0m\n' | bf --strip-ansi -d | "$BB" grep -c '2x red')"
ck "brief -q bare" "1" "$(bf -d -q brep.txt | "$BB" grep -c '^REPEAT')"
ck "brief -k keeps verbatim" "100" "$(bf -d -k REPEAT brep.txt | "$BB" grep -c REPEAT)"
ck "brief -B truncation marker" "1" "$("$BB" brief -B 100 bnum.txt | "$BB" grep -c 'truncated=1')"
ck "brief -B drops records" "1" "$("$BB" brief -B 100 bnum.txt | "$BB" grep -c 'dropped_records=[1-9]')"
ck "brief --head-tail truncates" "1" "$("$BB" brief -B 100 --head-tail bnum.txt | "$BB" grep -c 'truncated=1')"
ck "brief -B 0 shows nothing" "1" "$("$BB" brief -B 0 bnum.txt | "$BB" grep -c 'shown_lines=0')"
ck "brief -B 0 no records" "0" "$(bf -B 0 bnum.txt | "$BB" wc -l | tr -d ' ')"
ck "brief -F json" "1" "$("$BB" brief -F json brep.txt | "$BB" grep -c '"lines_in"')"
ck "brief --format json" "1" "$("$BB" brief --format json brep.txt | "$BB" grep -c '"lines_in"')"
ck "brief -a samples" "1" "$(printf 'x\nx\ny\nx\n' | bf -d -a 2 | "$BB" grep -c '^+ ')"
x "$BB brief -n 1 bnum.txt"
x "$BB brief -c 1-2,4 bnum.txt"
x "$BB brief -f 2- bnum.txt"

# ---------------------------------------------------------------- writefile
ck "writefile -c creates" "0" "$("$BB" writefile w1.txt -c 'hello' >/dev/null 2>&1; echo $?)"
ck "writefile content" "hello" "$("$BB" cat w1.txt)"
ck "writefile -i file" "0" "$("$BB" writefile w2.txt -i w1.txt >/dev/null 2>&1; echo $?)"
ck "writefile -i stdin" "0" "$(printf 'from-stdin' | "$BB" writefile w3.txt -i - >/dev/null 2>&1; echo $?)"
ck "writefile stdin content" "from-stdin" "$("$BB" cat w3.txt)"
ck "writefile -x refuses" "1" "$("$BB" writefile w1.txt -c 'x' -x >/dev/null 2>&1; echo $?)"
ck "writefile -x code" "1" "$("$BB" writefile w1.txt -c 'x' -x -F json 2>&1 | "$BB" grep -c ALREADY_EXISTS)"
ck "writefile -S stale" "1" "$("$BB" writefile w1.txt -c 'x' -S 0000000000 >/dev/null 2>&1; echo $?)"
ck "writefile -S code" "1" "$("$BB" writefile w1.txt -c 'x' -S 0000000000 -F json 2>&1 | "$BB" grep -c STALE_INPUT)"
ck "writefile -S ok" "0" "$("$BB" writefile w1.txt -c 'y' -S "$(sha_of w1.txt)" >/dev/null 2>&1; echo $?)"
ck "writefile -n dry-run" "0" "$("$BB" writefile w4.txt -c z -n >/dev/null 2>&1; echo $?)"
ck "writefile -n wrote nothing" "1" "$("$BB" test -e w4.txt; echo $?)"
ck "writefile -p mkdir" "0" "$("$BB" writefile deep/dir/w5.txt -c z -p >/dev/null 2>&1; echo $?)"
ck "writefile -m mode" "600" "$("$BB" writefile w6.txt -c z -m 600 >/dev/null 2>&1; "$BB" stat -c %a w6.txt)"
ln -sf w1.txt wlink.txt
ck "writefile symlink refused" "1" "$("$BB" writefile wlink.txt -c q >/dev/null 2>&1; echo $?)"
ck "writefile -L follows" "0" "$("$BB" writefile wlink.txt -c q -L >/dev/null 2>&1; echo $?)"
ck "writefile usage" "2" "$("$BB" writefile >/dev/null 2>&1; echo $?)"
ck "writefile -F json" "1" "$("$BB" writefile w7.txt -c z -F json | "$BB" grep -c '"version"')"

# ---------------------------------------------------------------- patchapply
mkdir -p pa && printf 'one\ntwo\nthree\n' >pa/src.txt
cat >pa/change.patch <<'PATCH'
--- a/pa/src.txt
+++ b/pa/src.txt
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
PATCH
ck "patchapply applies" "0" "$("$BB" patchapply pa/change.patch >/dev/null 2>&1; echo $?)"
ck "patchapply result" "TWO" "$("$BB" sed -n 2p pa/src.txt)"
ck "patchapply -R reverses" "0" "$("$BB" patchapply -R pa/change.patch >/dev/null 2>&1; echo $?)"
ck "patchapply reversed text" "two" "$("$BB" sed -n 2p pa/src.txt)"
ck "patchapply -n dry-run" "0" "$("$BB" patchapply -n pa/change.patch >/dev/null 2>&1; echo $?)"
ck "patchapply -n wrote nothing" "two" "$("$BB" sed -n 2p pa/src.txt)"
ck "patchapply -p 0 cannot resolve" "1" "$("$BB" patchapply -p 0 pa/change.patch >/dev/null 2>&1; echo $?)"
ck "patchapply -F json" "1" "$("$BB" patchapply -n -F json pa/change.patch | "$BB" grep -c '"files"')"
printf 'zzz\n' >pa/conflict.txt
cat >pa/conflict.patch <<'PATCH'
--- a/pa/conflict.txt
+++ b/pa/conflict.txt
@@ -1,1 +1,1 @@
-nomatch
+x
PATCH
ck "patchapply conflict rc" "1" "$("$BB" patchapply pa/conflict.patch >/dev/null 2>&1; echo $?)"
"$BB" writefile pa/bad.patch -c 'not a patch' >/dev/null 2>&1
ck "patchapply corrupt patch" "1" "$("$BB" patchapply pa/bad.patch >/dev/null 2>&1; echo $?)"
ck "patchapply stdin" "0" "$("$BB" patchapply - <pa/change.patch >/dev/null 2>&1; echo $?)"
ck "patchapply -c stale" "1" "$("$BB" patchapply -n -c pa/src.txt=0000 pa/change.patch >/dev/null 2>&1; echo $?)"
ck "patchapply usage" "2" "$("$BB" patchapply -p >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- diffstat
cat >ds.patch <<'PATCH'
diff --git a/f1.txt b/f1.txt
--- a/f1.txt
+++ b/f1.txt
@@ -1,2 +1,3 @@
 one
+two
 three
diff --git a/f2.txt b/f2.txt
--- a/f2.txt
+++ b/f2.txt
@@ -1,2 +1,1 @@
-gone
 kept
PATCH
ck "diffstat lists file" "1" "$("$BB" diffstat ds.patch | "$BB" grep -c '^f1.txt ')"
ck "diffstat total line" "1" "$("$BB" diffstat ds.patch | "$BB" grep -c '^total +1 -1')"
ck "diffstat -H per-hunk" "2" "$("$BB" diffstat -H ds.patch | "$BB" grep -c '  #')"
ck "diffstat -f json" "1" "$("$BB" diffstat -f json ds.patch | "$BB" grep -c '"files"')"
ck "diffstat -f ndjson" "2" "$("$BB" diffstat -f ndjson ds.patch | "$BB" grep -c '"hunks"')"
ck "diffstat reads stdin" "1" "$("$BB" diffstat <ds.patch | "$BB" grep -c '^total ')"
ck "diffstat dash is a filename" "2" "$("$BB" diffstat - <ds.patch >/dev/null 2>&1; echo $?)"
x "$BB diffstat /dev/null"

echo
echo "cov-edit-peek-brief: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
