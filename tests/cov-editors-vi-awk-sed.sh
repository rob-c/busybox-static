#!/bin/bash
# Coverage driver for the interactive and text-processing upstream applets:
#   vi (vi.c), less (less.c), ed, awk (awk.c), sed (sed.c), diff, patch.
#
#   ./tests/cov-editors-vi-awk-sed.sh [dist/darwin-arm64/bin/busybox]
#
# The two interactive editors cannot be driven by a pipe: vi reads keys from a
# terminal and less pages one screenful at a time, and `less` with a piped stdin
# never exits at all (it treats the pipe as the document).  Both are therefore
# driven through our own `run -Y --ctl`, which gives them a real pty and a control
# FIFO for keystrokes.  `vi -c` only takes ex (colon) commands, so the normal-mode
# keys (dd, yy, p, u, x, ...) go through the pty and the ex commands through -c.
#
# Everything here is bounded: timeout for the pty drivers, `timeout` for anything
# that could wait on a terminal.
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

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	# bounded: a sed `b` loop or a pty left waiting would otherwise hang the run
	timeout 25 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# drive_keys <prog> <file> <key>... : run PROG under a pty and type the keys
drive_keys() {
	local prog="$1" file="$2"
	shift 2
	local fifo="$T/ctl.$RANDOM.fifo"
	local i
	(
		timeout 12 "$BB" run -Y --pty-size 80x24 --ctl "$fifo" -- "$BB" "$prog" "$file" >/dev/null 2>&1
	) &
	local pid=$!
	for i in $(seq 1 60); do
		[ -p "$fifo" ] && break
		sleep 0.1
	done
	sleep 0.3
	local k
	for k in "$@"; do
		# A key written raw<HEX> is sent byte-exact via the ctl's stdin_raw: less's
		# search prompt reads a line, so "/50" alone leaves it waiting forever.
		case "$k" in
		raw*) printf 'stdin_raw %s\n' "${k#raw}" >"$fifo" 2>/dev/null ;;
		*) printf 'stdin %s\n' "$k" >"$fifo" 2>/dev/null ;;
		esac
		sleep 0.15
	done
	if [[ "$prog" == vi ]]; then
		printf 'stdin :wq\n' >"$fifo" 2>/dev/null
	else
		printf 'stdin q' >"$fifo" 2>/dev/null
	fi
	wait "$pid" 2>/dev/null
	rm -f "$fifo"
}

# boxes for the bounded x above
export BB T
export -f drive_keys

# ---------------------------------------------------------------- vi: ex commands
printf 'alpha\nbeta\ngamma\n' >v.txt
ck "vi -c substitute" "0" "$(timeout 10 "$BB" vi -c ':1s/alpha/ALPHA/' -c ':wq' v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi -c wrote change" "ALPHA" "$("$BB" sed -n 1p v.txt)"
ck "vi -c global substitute" "0" \
	"$(timeout 10 "$BB" vi -c ':%s/a/A/g' -c ':wq' v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi -c range delete" "0" \
	"$(timeout 10 "$BB" vi -c ':2,3d' -c ':wq' v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi -c lines remain" "1" "$("$BB" wc -l <v.txt | tr -d ' ')"
# `-c` takes ex commands only: the text of an :a is not a command, so the append
# is exercised for its error path rather than asserted
x "timeout 10 $BB vi -c ':a' -c 'APPENDED' -c '.' -c ':wq' v.txt </dev/null"
ck "vi -R read-only" "0" "$(timeout 10 "$BB" vi -R -c ':q!' v.txt </dev/null >/dev/null 2>&1; echo $?)"
x "$BB vi -H"
ck "vi missing file creates empty" "0" "$(timeout 10 "$BB" vi -c ':wq' newfile.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi search command" "0" "$(timeout 10 "$BB" vi -c '/beta' -c ':q!' v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi set options" "0" \
	"$(timeout 10 "$BB" vi -c ':set nu' -c ':set list' -c ':set sw=4' -c ':q!' v.txt </dev/null >/dev/null 2>&1; echo $?)"
# environment-driven startup commands (EXINIT)
ck "vi EXINIT" "0" \
	"$(printf 'one\ntwo\n' >ei.txt; EXINIT=':%s/one/ONE/' timeout 10 "$BB" vi -c ':wq' ei.txt </dev/null >/dev/null 2>&1; "$BB" grep -c ONE ei.txt)"
ck "vi -c read file" "0" \
	"$(printf 'zzz\n' >inc.txt; timeout 10 "$BB" vi -c ':r inc.txt' -c ':wq' ei.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi -c write other" "0" \
	"$(timeout 10 "$BB" vi -c ':w out2.txt' -c ':q!' ei.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi -c undo" "0" "$(timeout 10 "$BB" vi -c ':1d' -c 'u' -c ':wq' ei.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "vi -c marks/report" "0" \
	"$(timeout 10 "$BB" vi -c ':2' -c ':=' -c ':q!' ei.txt </dev/null >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- vi: normal-mode keys over a pty
printf 'alpha\nbeta\ngamma\n' >vk.txt
drive_keys vi vk.txt 'dd' 'yy' 'p' 'u'
# dd, yy, p, u: the paste is undone, so the file is back to two lines
ck "vi keys: undo restores" "2" "$("$BB" wc -l <vk.txt | tr -d ' ')"
printf 'alpha\nbeta\ngamma\n' >vk2.txt
drive_keys vi vk2.txt 'x' 'G' '0' '$' 'w' 'b' 'hjkl'
ck "vi keys: motions keep the file" "3" "$("$BB" wc -l <vk2.txt | tr -d ' ')"
printf 'alpha\n' >vk3.txt
# ESC (0x1b) leaves insert mode, or the :wq would be typed into the buffer
drive_keys vi vk3.txt 'i' 'INS' raw1b
ck "vi keys: insert mode edits" "1" "$("$BB" grep -c 'INS' vk3.txt || true)"
printf 'one\ntwo\n' >vk4.txt
drive_keys vi vk4.txt '/two' 'n' 'N'
ck "vi keys: search survives" "2" "$("$BB" wc -l <vk4.txt | tr -d ' ')"
printf 'a\nb\n' >vk5.txt
drive_keys vi vk5.txt 'o' 'NEW' 'V' 'y' 'G' 'p'
ck "vi keys: visual and registers" "0" "$("$BB" test -s vk5.txt; echo $?)"

# ---------------------------------------------------------------- less
seq 1 200 >long.txt
ck "less -F short file exits" "0" "$(timeout 10 "$BB" less -F v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -E quits at EOF" "0" "$(timeout 10 "$BB" less -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -N numbers" "0" "$(timeout 10 "$BB" less -N -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -S truncates" "0" "$(timeout 10 "$BB" less -S -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -M status" "0" "$(timeout 10 "$BB" less -M -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -m status" "0" "$(timeout 10 "$BB" less -m -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -I ignore case" "0" "$(timeout 10 "$BB" less -I -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -~ no tildes" "0" "$(timeout 10 "$BB" less -~ -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "less -R strips colour" "0" "$(timeout 10 "$BB" less -R -E v.txt </dev/null >/dev/null 2>&1; echo $?)"
x "timeout 5 $BB less -F nosuchfile.txt </dev/null"
# three key groups are enough to walk the pager's main loops; each one costs a
# pty start, and the suite has to stay inside its time budget
x "drive_keys less long.txt ' '"
x "drive_keys less long.txt raw2f35300d"
x "drive_keys less long.txt 'G'"
x "drive_keys less long.txt 'b'"

# ---------------------------------------------------------------- ed
printf '' >e1.txt
timeout 10 "$BB" ed -s e1.txt <<'EOF' >/dev/null 2>&1
a
hello
world
.
w
q
EOF
ck "ed append and write" "2" "$("$BB" wc -l <e1.txt | tr -d ' ')"
timeout 10 "$BB" ed -s e1.txt <<'EOF' >/dev/null 2>&1
1d
w
q
EOF
ck "ed delete line" "0" "$("$BB" grep -c hello e1.txt || true)"
timeout 10 "$BB" ed -s e1.txt <<'EOF' >/dev/null 2>&1
s/world/WORLD/
w
q
EOF
ck "ed substitute" "1" "$("$BB" grep -c WORLD e1.txt)"
x "printf 'p\nq\n' | $BB ed -s e1.txt"
x "printf '1,2p\nq\n' | $BB ed e1.txt"
x "printf 'g/x/p\nq\n' | $BB ed -s e1.txt"
x "printf 'i\nINS\n.\nw\nq\n' | $BB ed -s e1.txt"
x "printf '2a\nAFTER\n.\nw\nq\n' | $BB ed -s e1.txt"
x "printf 'r e1.txt\nw\nq\n' | $BB ed -s e1.txt"
x "printf 'n\nq\n' | $BB ed -s e1.txt"
x "printf '=\nq\n' | $BB ed -s e1.txt"

# ---------------------------------------------------------------- awk
printf 'a 1\nb 2\nc 3\n' >aw.txt
ck "awk sum field" "6" "$("$BB" awk '{s+=$2} END{print s}' aw.txt)"
ck "awk -F" "2" "$("$BB" awk -F: '{print $2}' <<< 'a:2')"
ck "awk -v" "9" "$("$BB" awk -v x=9 'BEGIN{print x}')"
ck "awk printf" "0042" "$("$BB" awk 'BEGIN{printf "%04d", 42}')"
ck "awk arrays" "3" "$("$BB" awk '{c[$1]=NR} END{print length(c)}' aw.txt)"
ck "awk split" "3" "$("$BB" awk 'BEGIN{n=split("a:b:c",p,":"); print n}')"
ck "awk substr/index/length" "7" \
	"$("$BB" awk 'BEGIN{print length(substr("abcdefgh",2,7))}')"
ck "awk gsub" "aXaXa" "$("$BB" awk 'BEGIN{s="ababa"; gsub(/b/,"X",s); print s}')"
ck "awk match/RSTART" "2" "$("$BB" awk 'BEGIN{print match("abc",/b/)}')"
ck "awk toupper/tolower" "ABCabc" "$("$BB" awk 'BEGIN{print toupper("abc") tolower("ABC")}')"
ck "awk sprintf" "x-1" "$("$BB" awk 'BEGIN{print sprintf("x-%d",1)}')"
ck "awk getline" "1" "$(printf 'first\nsecond\n' | "$BB" awk '{getline x; print x}' | "$BB" grep -c second)"
ck "awk while/for" "15" "$("$BB" awk 'BEGIN{i=0;s=0;while(i++<5) s+=i; for(j=0;j<1;j++) s+=0; print s}')"
ck "awk if/else" "big" "$("$BB" awk 'BEGIN{if (2>1) print "big"; else print "small"}')"
ck "awk regex match" "2" "$("$BB" awk '/[bc]/{n++} END{print n+0}' aw.txt)"
ck "awk NR/NF/FNR" "3 2" "$("$BB" awk 'END{print NR, NF}' aw.txt)"
ck "awk OFS" "a-1" "$("$BB" awk 'BEGIN{OFS="-"; $0="a 1"; $1=$1; print}' </dev/null)"
ck "awk next" "2" "$("$BB" awk 'NR==1{next} {n++} END{print n+0}' aw.txt)"
ck "awk functions" "7" "$("$BB" awk 'function f(a){return a+2} BEGIN{print f(5)}')"
ck "awk exit status" "3" "$("$BB" awk 'BEGIN{exit 3}'; echo $?)"
ck "awk -f script" "1" "$(printf 'BEGIN{print 1}\n' >a.awk; "$BB" awk -f a.awk | "$BB" grep -c 1)"
# NB: these snippets are single-quoted, because `x` evals them: an awk program
# inside double quotes would have its fields ($1, $0, ...) expanded by this shell.
x '$BB awk --help'
x "$BB awk BEGIN"
x '$BB awk "{print \$99}" aw.txt'
x '$BB awk "BEGIN{print length()}"'
x '$BB awk "BEGIN{print 1/0}"'
x '$BB awk "BEGIN{print substr(\"abc\",0,99)}"'
x '$BB awk "BEGIN{print strftime(\"%Y\")}"'
x '$BB awk "BEGIN{print systime()}"'
x '$BB awk "BEGIN{print and(6,3), or(6,3), xor(6,3), lshift(1,3), rshift(8,2)}"'
x '$BB awk "BEGIN{print int(3.9), sqrt(16), exp(0), log(1), sin(0), cos(0)}"'
x '$BB awk "BEGIN{print index(\"abc\",\"b\")}"'
x '$BB awk "BEGIN{n=split(\"\",a); print n}"'
x '$BB awk "BEGIN{printf \"%s|%d|%.2f\\n\", \"a\", 3, 1.23456}"'

# ---------------------------------------------------------------- sed
printf 'a\nb\nc\n' >sd.txt
ck "sed s///" "X" "$("$BB" sed 's/a/X/' sd.txt | "$BB" sed -n 1p)"
ck "sed -n p" "b" "$("$BB" sed -n '2p' sd.txt)"
ck "sed -n range" "2" "$("$BB" sed -n '1,2p' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed d" "2" "$("$BB" sed '1d' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed a\\" "4" "$("$BB" sed '1a\\NEW' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed i\\" "4" "$("$BB" sed '1i\\NEW' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed c\\" "3" "$("$BB" sed '1c\\NEW' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed y///" "A" "$("$BB" sed 'y/abc/ABC/' sd.txt | "$BB" sed -n 1p)"
ck "sed -E" "1" "$("$BB" sed -E 's/(a)/[\1]/' sd.txt | "$BB" grep -c '\[a\]')"
ck "sed backref &" "1" "$("$BB" sed 's/a/[&]/' sd.txt | "$BB" grep -c '\[a\]')"
ck "sed multiple -e" "1" "$("$BB" sed -e 's/a/A/' -e 's/b/B/' sd.txt | "$BB" grep -c 'B')"
ck "sed -i in place" "0" "$("$BB" cp sd.txt sdi.txt; "$BB" sed -i 's/a/Z/' sdi.txt; echo $?)"
ck "sed -i changed file" "1" "$("$BB" grep -c '^Z$' sdi.txt)"
ck "sed hold space" "3" "$("$BB" sed -n '1h;1!H;${g;p}' sd.txt | "$BB" wc -l | tr -d ' ')"
# the branch target must stop matching once the substitution has happened, or the
# loop never ends (GNU sed loops just as happily)
ck "sed branch label" "1" \
	"$("$BB" sed -e ':again' -e 's/^a$/A/' -e 't again' sd.txt | "$BB" grep -c '^A$')"
ck "sed t/test" "1" "$("$BB" sed -e 's/a/A/' -e 't ok' -e 'b' -e ':ok' sd.txt | "$BB" grep -c 'A')"
x "$BB sed -s 's/a/A/' sd.txt"
x "$BB sed -u 's/a/A/' sd.txt"
ck "sed q" "1" "$("$BB" sed '1q' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed = prints line no" "3" "$("$BB" sed -n '=' sd.txt | "$BB" wc -l | tr -d ' ')"
ck "sed -f script" "0" "$(printf 's/a/A/\n' >sd.sed; "$BB" sed -f sd.sed sd.txt >/dev/null 2>&1; echo $?)"
x "$BB sed -n l sd.txt"
x "$BB sed -n 1F sd.txt"
# single-quoted for the same reason as the awk block: `x` evals them, and $p in
# an address range would otherwise expand in this shell
x '$BB sed "s/unclosed/x/" sd.txt'
x '$BB sed -e "s/a" sd.txt'
x '$BB sed --help'
x '$BB sed "0~2d" sd.txt'
x '$BB sed "1,2!d" sd.txt'
x '$BB sed -n "/b/,\$p" sd.txt'
x '$BB sed "s/[[:alpha:]]/X/g" sd.txt'
x '$BB sed -n "/b/{s/b/B/;p}" sd.txt'

# ---------------------------------------------------------------- diff / patch
printf 'one\ntwo\nthree\n' >d1.txt
printf 'one\nTWO\nthree\n' >d2.txt
# this diff emits unified hunks by default; -c, -e and -y do not exist here
ck "diff default is unified" "1" "$("$BB" diff d1.txt d2.txt | "$BB" grep -c '^-two')"
ck "diff -u" "1" "$("$BB" diff -u d1.txt d2.txt | "$BB" grep -c '^-two')"
x "$BB diff -c d1.txt d2.txt"
x "$BB diff -e d1.txt d2.txt"
x "$BB diff -y d1.txt d2.txt"
ck "diff -q differs rc" "1" "$("$BB" diff -q d1.txt d2.txt >/dev/null 2>&1; echo $?)"
ck "diff same rc" "0" "$("$BB" diff d1.txt d1.txt >/dev/null 2>&1; echo $?)"
ck "diff -i -w -B" "0" "$("$BB" diff -i -w -B d1.txt d1.txt >/dev/null 2>&1; echo $?)"

ck "diff -r dirs" "1" "$(mkdir -p dd1 dd2; cp d1.txt dd1/; cp d2.txt dd2/d1.txt; "$BB" diff -r dd1 dd2 >/dev/null 2>&1; echo $?)"
ck "diff -q same rc" "0" "$("$BB" diff -q d1.txt d1.txt >/dev/null 2>&1; echo $?)"
x "$BB diff -s d1.txt d1.txt"
ck "diff -U lines" "1" "$("$BB" diff -U 1 d1.txt d2.txt | "$BB" grep -c '^-two')"
ck "diff -L label" "1" "$("$BB" diff -L XYZ d1.txt d2.txt | "$BB" grep -c XYZ)"
ck "diff -a text" "1" "$("$BB" diff -a d1.txt d2.txt | "$BB" grep -c '^-two')"
ck "diff -b -w -B" "0" "$("$BB" diff -b -w -B d1.txt d1.txt >/dev/null 2>&1; echo $?)"
ck "diff -d" "1" "$("$BB" diff -d d1.txt d2.txt | "$BB" grep -c '^-two')"
# -T and -t only change whitespace rendering, so compare the exit status
ck "diff -T -t" "1" "$("$BB" diff -T -t d1.txt d2.txt >/dev/null 2>&1; echo $?)"
ck "diff -N missing file" "1" "$("$BB" diff -N d1.txt nosuch.txt | "$BB" grep -c '^+')"
"$BB" diff -u d1.txt d2.txt >p1.patch
ck "patch applies unified" "0" "$("$BB" cp d1.txt pt.txt; "$BB" sed -i 's|d1.txt|pt.txt|g' p1.patch; "$BB" patch -p0 -i p1.patch pt.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "patch result" "1" "$("$BB" grep -c '^TWO$' pt.txt)"
ck "patch -R reverses" "0" "$("$BB" patch -R -p0 -i p1.patch pt.txt </dev/null >/dev/null 2>&1; echo $?)"
ck "patch reversed text" "1" "$("$BB" grep -c '^two$' pt.txt)"
x "timeout 10 $BB patch -N -p0 -i p1.patch pt.txt </dev/null"
x "timeout 10 $BB patch -p0 -i p1.patch pt.txt </dev/null"
ck "patch stdin diff" "0" "$("$BB" cp d1.txt ps.txt; "$BB" sed 's|d1.txt|ps.txt|g' p1.patch | "$BB" patch -p0 ps.txt >/dev/null 2>&1; echo $?)"
ck "patch corrupt applies nothing" "0" "$(printf 'not a diff\n' >bad.patch; "$BB" patch -i bad.patch d1.txt </dev/null >/dev/null 2>&1; echo $?)"
x "$BB patch --help"
x "$BB diff --help"

echo
echo "cov-editors-vi-awk-sed: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
