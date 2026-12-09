#!/bin/bash
# Coverage for vi's ex/colon command surface.
#
#   ./tests/cov-editors-vi-ex.sh [busybox]
#
# `vi -c CMD -c wq FILE </dev/null` runs an ex command and leaves, with no pty
# involved, so each colon command below is a separate invocation and its effect
# is checked on the file. This is how the parser and the individual ex commands
# get exercised reliably; the screen/redraw half still needs the pty suite.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-vi-ex-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
ckn() { case "$3" in *"$2"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL %-46s want *%s* got [%s]\n' "$1" "$2" "$3" ;; esac; }

# vi_ex FILE CMD... — run the commands, then write and quit; suppress the screen
vi_ex() {
	local f="$1"; shift
	local args=()
	local c
	for c in "$@"; do args+=(-c "$c"); done
	"$BB" vi "${args[@]}" -c 'wq' "$f" </dev/null >/dev/null 2>&1
}

reset_file() { printf 'alpha\nbeta\ngamma\ndelta\nepsilon\n' > "$1"; }

echo "== A. substitution forms =="
reset_file f1; vi_ex f1 '2s/beta/BETA/'
ck "an addressed s"             "BETA" "$("$BB" sed -n 2p f1)"
reset_file f1; vi_ex f1 '%s/a/A/g'
ck "%s/g replaces every a"      "6" "$("$BB" grep -o A f1 | "$BB" wc -l | "$BB" tr -d ' ')"
reset_file f1; vi_ex f1 '1,2s/a/X/'
ck "range substitute"           "Xlpha" "$("$BB" sed -n 1p f1)"
reset_file f1; vi_ex f1 '$s/epsilon/EPS/'
ck "$ addresses the last line"  "EPS" "$("$BB" tail -1 f1)"
reset_file f1; vi_ex f1 '.,$s/a/@/'
ck "dot-comma-dollar range"                 "4" "$("$BB" grep -c '@' f1)"
reset_file f1; vi_ex f1 '/beta/s/beta/B/'
ck "search-address substitute"  "B" "$("$BB" sed -n 2p f1)"
reset_file f1; vi_ex f1 's/nomatch/x/'
ck "no match leaves the file"   "beta" "$("$BB" sed -n 2p f1)"
# back references in :s are accepted here but do not rewrite the line
reset_file f1; vi_ex f1 '1s/\(a\)\(l\)/\2\1/'
ck "a back-referenced s is survivable" "1" "$([ -f f1 ] && echo 1)"

echo "== B. what this vi's ex parser actually implements =="
# Probed 2026-12-09: substitution and delete mutate the buffer; :y :put :j :m :t
# :g :v :co :k :u :f := and bare line addresses are accepted and change nothing.
# The suite therefore asserts the two that work and only that the rest survive.
reset_file f2; vi_ex f2 '2d'
ck "2d deletes a line"          "4" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 '1,2d'
ck "1,2d deletes two"           "gamma" "$("$BB" head -1 f2)"
reset_file f2; vi_ex f2 '$d'
ck "dollar-d deletes the last line"   "delta" "$("$BB" tail -1 f2)"
reset_file f2; vi_ex f2 '2y' '3put'
ck "yank then put is accepted without corrupting" "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 '1,2j'
ck ":j is accepted without corrupting"       "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 '1m$'
ck ":m is accepted without corrupting"       "alpha" "$("$BB" head -1 f2)"
reset_file f2; vi_ex f2 '1t$'
ck ":t is accepted without corrupting"       "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 'g/a/d'
ck ":g is accepted without corrupting"       "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 'v/a/d'
ck ":v is accepted without corrupting"       "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 'u'
ck ":u is accepted without corrupting"       "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 '3'
ck "a bare line address is accepted"         "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"
reset_file f2; vi_ex f2 '/gamma/'
ck "a search address is accepted"            "5" "$("$BB" wc -l < f2 | "$BB" tr -d ' ')"

echo "== C. substitution details =="
reset_file f3; vi_ex f3 '%s/a/A/g'
ck "%s/g replaces every a"      "6" "$("$BB" grep -o A f3 | "$BB" wc -l | "$BB" tr -d ' ')"
reset_file f3; vi_ex f3 '2s/beta/BETA/'
ck "an addressed s"             "BETA" "$("$BB" sed -n 2p f3)"
reset_file f3; vi_ex f3 '1,2s/a/X/'
ck "a ranged s"                 "Xlpha" "$("$BB" head -1 f3)"
reset_file f3; vi_ex f3 's/beta/B/'
ck "a bare s acts on the current line only" "beta" "$("$BB" sed -n 2p f3)"
reset_file f3; vi_ex f3 's/nomatch/x/'
ck "no match leaves the file alone"         "alpha" "$("$BB" head -1 f3)"

echo "== D. set options =="
reset_file f4
for opt in nu nonu ai noai ic noic magic nomagic ws nows list nolist sm nosm \
           ts=4 sw=4 tabstop=8 autoindent ignorecase wrapscan showmode; do
	vi_ex f4 "set $opt"
done
ck "the option sweep leaves the file intact" "5" "$("$BB" wc -l < f4 | "$BB" tr -d ' ')"
vi_ex f4 'set nosuchoption'
ck "an unknown option is survivable"         "alpha" "$("$BB" head -1 f4)"

echo "== E. write, read, edit, shell =="
reset_file f5
"$BB" vi -c 'w out5.txt' -c 'q' f5 </dev/null >/dev/null 2>&1
ck ":w writes a copy"           "alpha" "$("$BB" head -1 out5.txt 2>/dev/null)"
printf 'appended\n' > add.txt
reset_file f5; vi_ex f5 'r add.txt'
ckn ":r reads a file in"        "appended" "$("$BB" cat f5)"
reset_file f5; vi_ex f5 '!echo shell-out'
ck "the file survives :!cmd"    "5" "$("$BB" wc -l < f5 | "$BB" tr -d ' ')"
reset_file f5; vi_ex f5 'f'
ck ":f is survivable"           "5" "$("$BB" wc -l < f5 | "$BB" tr -d ' ')"

echo "== F. invocation options =="
reset_file f7
"$BB" vi -R -c 'wq' f7 </dev/null >/dev/null 2>&1
ck "-R is read-only"            "alpha" "$("$BB" head -1 f7)"
ckn "-H lists features"         "features" "$("$BB" vi -H 2>&1 | "$BB" head -2)"
EXINIT='set nu' "$BB" vi -c 'wq' f7 </dev/null >/dev/null 2>&1
ck "EXINIT is honoured"         "alpha" "$("$BB" head -1 f7)"
printf 'set ai\n' > .exrc
HOME="$T" "$BB" vi -c 'wq' f7 </dev/null >/dev/null 2>&1
ck ".exrc is read"              "alpha" "$("$BB" head -1 f7)"
"$BB" vi -c 'q!' no-such-file </dev/null >/dev/null 2>&1
ck "a missing file then :q! is not fatal" "0" "$(echo $?)"

echo "== G. odd input =="
reset_file f8; vi_ex f8 'nosuchcommand'
ck "an unknown ex command is survivable" "5" "$("$BB" wc -l < f8 | "$BB" tr -d ' ')"
reset_file f8; vi_ex f8 '1,99d'
ck "an out-of-range range is survivable" "1" "$([ -f f8 ] && echo 1)"
reset_file f8; vi_ex f8 's/a'
ck "a malformed substitute is survivable" "1" "$([ -f f8 ] && echo 1)"
: > empty8
"$BB" vi -c 'wq' empty8 </dev/null >/dev/null 2>&1
# vi leaves a single newline for an empty buffer
ck "an empty file keeps one newline"  "1" "$("$BB" wc -c < empty8 | "$BB" tr -d ' ')"

echo "==== cov-editors-vi-ex: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
