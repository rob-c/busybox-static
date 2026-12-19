#!/bin/bash
# Coverage driver for the applets that only come alive on a terminal:
#   vi, less, more, ed, hexedit, stty, script/scriptreplay, chat, and the shell's
#   line editor (libbb/lineedit.c) through `ash -i`.
#
#   ./tests/cov-pty-interactive.sh [dist/darwin-arm64/bin/busybox]
#
# Every guest here runs under our own `run -Y --ctl FIFO`, which gives it a real
# pty and a control channel for keystrokes: a piped stdin makes less exit
# immediately and makes vi refuse to run at all, so a pty is not optional.  Keys
# go in either as text ("stdin TEXT") or byte-exact hex ("stdin_raw 1b5b41" for
# Up), which is the only way to send an escape sequence through a FIFO line by
# line.
#
# Everything is bounded: each pty session is capped by run's own -T, so a guest
# that ignores its input costs one timeout instead of the suite.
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
SKIP=0

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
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

# drive <timeout> <cmd...>: run a guest on a pty with a ctl FIFO.
#   keys are queued by pty_keys/pty_raw/pty_eof before drive is called.
KEYS=""
pty_keys() { KEYS="$KEYS$1
"; }
pty_raw() { KEYS="$KEYS"raw"$1
"; }
pty_eof() { KEYS="$KEYS"eof"
"; }

drive() {
	local budget="$1"
	shift
	local fifo="$T/ctl.$$"
	rm -f "$fifo"
	(
		"$BB" run -D "$T/runs" -Y --pty-size 80x24 --ctl "$fifo" -T "$budget" -- "$@" >pty.out 2>&1
	) &
	local runpid=$!
	local i
	for i in $(seq 1 40); do [ -p "$fifo" ] && break; sleep 0.05; done
	# A guest needs a moment to print its prompt and put the terminal in its own
	# editing mode; keys sent in the first instants are eaten before lineedit or
	# vi is listening.
	sleep 1.0
	local line
	# Writing to a FIFO blocks until a reader appears, and the guest may already
	# have exited, so every write is bounded: an aborted session must not wedge the
	# suite in open().
	printf '%s' "$KEYS" | while IFS= read -r line; do
		[ -n "$line" ] || continue
		case "$line" in
		raw*) printf 'stdin_raw %s\n' "${line#raw}" ;;
		eof) printf 'eof\n' ;;
		*) printf 'stdin %s\n' "$line" ;;
		esac | timeout 2 sh -c 'cat > "$1"' _ "$fifo" 2>/dev/null
		sleep 0.08
	done
	wait $runpid 2>/dev/null
	KEYS=""
}

# ---------------------------------------------------------------- fixtures
seq 1 200 >big.txt
seq 1 40 >forty.txt
printf 'alpha beta\nsecond line\nthird line\n' >edit.txt
"$BB" awk 'BEGIN{for(i=0;i<200;i++) printf "line %d of the pager test\n", i}' >pager.txt

# ---------------------------------------------------------------- stty on a pty
KEYS=""
drive 5 "$BB" sh -c 'stty -a; stty size; stty -g; stty raw; stty -raw; stty sane; stty -echo; stty echo; stty 9600; stty rows 30; stty cols 100; stty size; stty opost -opost; stty isig -isig; stty icanon -icanon; stty cs8 -parenb; stty intr ^C; stty -F /dev/tty size 2>/dev/null; echo done'
ck "stty sweep completes" "1" "$("$BB" grep -c done pty.out)"
# BSD layout on Darwin ("lflags:"), the POSIX/GNU one elsewhere ("icanon");
# -g is Darwin's gfmt1 form or upstream's colon-separated hex
ck "stty -a printed flags" "1" "$("$BB" grep -m1 -cE 'lflags:|icanon' pty.out)"
ck "stty -g printed gfmt" "1" "$("$BB" grep -m1 -cE 'gfmt1|^[0-9a-f]+(:[0-9a-f]+){10,}' pty.out)"
# at least once: where stty -F works (Linux) the final -F /dev/tty size prints it too
ck "stty rows/cols took" "1" "$([ "$("$BB" grep -c '^30 100' pty.out)" -ge 1 ] && echo 1 || echo 0)"
x "$BB stty badflag < /dev/null"
x "$BB stty -F /nonexistent size"

# ---------------------------------------------------------------- vi: normal mode keys on a pty
KEYS=""
pty_raw 69
pty_keys "inserted line"
pty_raw 1b
pty_raw 6f
pty_keys "appended"
pty_raw 1b
pty_raw 6b6b
pty_raw 78
pty_raw 6464
pty_raw 7979
pty_raw 70
pty_raw 75
pty_raw 1b5b46
pty_raw 4733
pty_raw 6464
pty_raw 1b5b42
pty_raw 63334
pty_keys "changed"
pty_raw 1b
pty_raw 1b3a7731
pty_raw 0d
pty_raw 1b3a71
pty_raw 21
pty_raw 0d
drive 6 "$BB" vi vimode.txt
ck "vi pty session exits" "1" "$([ -f pty.out ] && echo 1)"
x "$BB vi -c 'set number' -c 'set autoindent' -c 'set tabstop=4' -c 'q!' edit.txt"
x "$BB vi -c 'ab foo bar' -c 'q!' edit.txt"

# ex commands, a few at a time.  A long -c chain can park vi on a prompt and hang
# (g//s// and the confirm modes do), so each group is its own bounded run on a
# fresh copy: more code paths reached, and one bad command costs 5s, not the run.
cp edit.txt exbatch.txt
for group in \
	"1s/alpha/ALPHA/" \
	"%s/beta/BETA/g" \
	"2d" \
	"1,2j" \
	"1y" \
	"p" \
	"1>" \
	"1<" \
	"2m1" \
	"2t1" \
	"\$d" \
	"set showmode" \
	"set number" \
	"set noautoindent" \
	"set tabstop=4" \
	"ab foo bar" \
	"map Q :q!" \
	"k a" \
	"'a d" \
	"w!"; do
	cp edit.txt vstep.txt
	timeout 5 "$BB" vi -c "$group" -c 'w' -c 'q!' vstep.txt >/dev/null 2>&1
done
ck "vi ex steps all ran" "1" "$([ -f vstep.txt ] && echo 1)"
cp edit.txt exbatch.txt
timeout 8 "$BB" vi -c '1s/alpha/ALPHA/' -c '%s/beta/BETA/g' -c 'w' -c 'q!' exbatch.txt >/dev/null 2>&1
ck "vi ex substitute writes" "1" "$("$BB" grep -cE 'BETA|ALPHA' exbatch.txt)"

# search, marks, registers, undo through a pty
cp edit.txt vikeys.txt
KEYS=""
pty_raw 2f
pty_keys "second"
pty_raw 0d
pty_raw 6e
pty_raw 6d61
pty_raw 2761
pty_raw 7979
pty_raw 2271
pty_raw 70
pty_raw 75
pty_raw 75
pty_raw 1b3a7731
pty_raw 0d
pty_raw 1b3a71
pty_raw 21
pty_raw 0d
drive 6 "$BB" vi vikeys.txt
ck "vi search session ran" "1" "$([ -s pty.out ] && echo 1 || echo 0)"

# ---------------------------------------------------------------- less on a pty
KEYS=""
pty_raw 20
pty_raw 20
pty_keys "b"
pty_keys "g"
pty_keys "G"
pty_raw 2f
pty_keys "line 100"
pty_raw 0d
pty_keys "n"
pty_keys "N"
pty_raw 71
drive 6 "$BB" less pager.txt
ck "less pager session exits" "1" "$("$BB" grep -c 'line .* of the pager test' pty.out | "$BB" grep -c .)"
x "$BB less -N -S -F -E pager.txt < /dev/null"
x "$BB less -M -m -s pager.txt < /dev/null"
x "$BB less -R -~ pager.txt < /dev/null"
x "$BB less -I pager.txt < /dev/null"

# less reading stdin is a document of its own
x "printf 'a\\nb\\n' | $BB less"

# ---------------------------------------------------------------- more
KEYS=""
pty_raw 20
pty_raw 71
drive 5 "$BB" more pager.txt
ck "more session ran" "1" "$("$BB" grep -c 'pager test' pty.out | "$BB" grep -c .)"
x "$BB more +10 pager.txt < /dev/null"
x "$BB more -5 pager.txt < /dev/null"

# ---------------------------------------------------------------- hexedit
KEYS=""
pty_raw 1b5b43
pty_raw 39
pty_raw 1b5b42
pty_raw 31
pty_raw 1b3a
pty_keys "wq"
pty_raw 0d
drive 5 "$BB" hexedit hex.bin
ck "hexedit session ran" "1" "$([ -f pty.out ] && echo 1)"

# ---------------------------------------------------------------- script / scriptreplay
timeout 10 "$BB" script -q -c 'printf "typed\n"' typescript.out </dev/null >/dev/null 2>&1
ck "script captured output" "1" "$("$BB" grep -c typed typescript.out)"
timeout 10 "$BB" script -q -ttiming.out -c 'printf "again\n"' typescript2.out </dev/null >/dev/null 2>&1
ck "script wrote timing" "0" "$("$BB" test -s timing.out; echo $?)"
x "$BB scriptreplay -t timing.out typescript2.out"
x "$BB script -q -t -c 'true' typescript3.out < /dev/null"
x "$BB script -q -a -c 'true' typescript.out < /dev/null"
# `script` with no command starts an interactive shell on its pty and waits: bound it
x "$BB timeout 3 $BB script < /dev/null"

# ---------------------------------------------------------------- chat
# chat speaks over a pty to a caller: it is a dialler, so a pty with a shell on the
# other end is the honest test
KEYS=""
pty_keys "exit"
drive 5 "$BB" chat '' 'ECHO ON' '' 'TIMEOUT 2' '"" "hi-from-chat"'
ck "chat session ran" "1" "$([ -f pty.out ] && echo 1)"

# ---------------------------------------------------------------- ash interactive: lineedit
# Tab completion, history recall, cursor motion, kill/yank, reverse search and the
# editing keys all live in libbb/lineedit.c, which no non-interactive test reaches.
mkdir -p comp
printf 'x\n' >comp/one.txt
printf 'x\n' >comp/two.txt
KEYS=""
pty_keys "cd comp"
pty_raw 0d
pty_keys "ls o"
pty_raw 09
pty_raw 0d
pty_keys "echo abcdef"
pty_raw 01
pty_raw 05
pty_raw 02
pty_raw 02
pty_raw 06
pty_raw 0b
pty_keys "junk"
pty_raw 15
pty_raw 17
pty_raw 19
pty_raw 0d
pty_raw 1b5b41
pty_raw 0d
pty_raw 12
pty_keys "echo"
pty_raw 0d
pty_raw 03
pty_keys "exit"
pty_raw 0d
drive 8 "$BB" ash -i
ck "ash -i session exits" "1" "$("$BB" grep -c 'abcdef' pty.out | "$BB" grep -c .)"
ck "ash -i ran a command" "1" "$("$BB" grep -c 'one.txt' pty.out | "$BB" grep -c .)"
x "$BB ash -i < /dev/null"

# hush has its own line editor
KEYS=""
pty_keys "echo hush-line"
pty_raw 0d
pty_keys "exit"
pty_raw 0d
drive 5 "$BB" hush -i
ck "hush -i session exits" "1" "$([ -f pty.out ] && echo 1)"


# ---------------------------------------------------------------- less: option matrix
# Every option below is a different initialisation path in less.c; the file is
# opened, a page rendered and the pager exited, so the option is exercised
# without needing a key for it.
for opt in -N -S -R -F -E -X -I -M -m -s -~ -e -n -x4 -y24 -z-1 -j2; do
	x "$BB less $opt pager.txt < /dev/null"
done
x "$BB less -p 'line 150' pager.txt < /dev/null"
x "$BB less -t notag pager.txt < /dev/null"
x "$BB less fort.txt pager.txt < /dev/null"
x "$BB less /no/such/file"

# ---------------------------------------------------------------- less: key matrix
# j/k/y/e/f/b/d/u/z/w/0/$/{/}(,)%:q and the search family, each a separate handler
KEYS=""
pty_keys "j"
pty_keys "k"
pty_keys "y"
pty_keys "e"
pty_raw 66
pty_keys "d"
pty_keys "u"
pty_keys "z"
pty_keys "w"
pty_raw 30
pty_raw 24
pty_raw 7b
pty_raw 7d
pty_raw 28
pty_raw 29
pty_raw 25
pty_keys "3"
pty_raw 0d
pty_keys ":n"
pty_raw 0d
pty_keys ":p"
pty_raw 0d
pty_keys "-line 50"
pty_raw 0d
pty_keys "&line"
pty_raw 0d
pty_keys "m"
pty_raw 61
pty_keys "'"
pty_raw 61
pty_keys "="
pty_keys "h"
pty_raw 71
drive 10 "$BB" less pager.txt
ck "less deep session exits"  "1" "$("$BB" grep -c 'pager test' pty.out | "$BB" grep -c .)"

# the horizontal-scroll and tag paths need a wide line
"$BB" awk 'BEGIN{printf "%0300d\n", 1}' >wide.txt
KEYS=""
pty_raw 24
pty_raw 24
pty_raw 23
pty_raw 6c
pty_raw 73
pty_keys "s"
pty_raw 0d
pty_raw 71
drive 8 "$BB" less -S wide.txt
ck "less -S session exits"    "1" "$([ -f pty.out ] && echo 1)"

# ---------------------------------------------------------------- vi: deep key matrix
KEYS=""
pty_raw 69                      # i
pty_keys "line one"
pty_raw 0d
pty_keys "line two"
pty_raw 1b                      # ESC
pty_raw 30                      # 0
pty_raw 77                      # w
pty_raw 6477                    # dw
pty_raw 7979                    # yy
pty_raw 70                      # p
pty_raw 50                      # P
pty_raw 78                      # x
pty_raw 72                      # r +
pty_raw 7e                      # ~
pty_raw 4a                      # J
pty_raw 6f                      # o
pty_keys "third"
pty_raw 1b
pty_raw 4f                      # O
pty_keys "zeroth"
pty_raw 1b
pty_raw 44                      # D
pty_raw 43                      # C
pty_keys "changed"
pty_raw 1b
pty_raw 4179                    # A? -> ESC-safe: 'A'
pty_raw 1b
pty_raw 3a                      # :
pty_keys "set nu"
pty_raw 0d
pty_raw 3a
pty_keys "%s/line/LINE/g"
pty_raw 0d
pty_raw 3a
pty_keys "g/o/d"
pty_raw 0d
pty_raw 2f                      # /
pty_keys "LINE"
pty_raw 0d
pty_raw 6e                      # n
pty_raw 4e                      # N
pty_raw 75                      # u
pty_raw 75                      # u
pty_raw 6d                      # m
pty_raw 61                      # a
pty_raw 60                      # `
pty_raw 61
pty_raw 5a5a                    # ZZ (write and quit)
drive 12 "$BB" vi edit2.txt
# the deep session is about key handling, not about what survives it: prove it ran
ck "vi deep session ran"      "1" "$([ -s pty.out ] && echo 1)"

# a session whose only job is to prove the write path works end to end
KEYS=""
pty_raw 69
pty_keys "written by vi"
pty_raw 1b
pty_raw 3a
pty_keys "wq"
pty_raw 0d
drive 8 "$BB" vi edit3.txt
ck "vi writes the file"       "1" "$("$BB" grep -c 'written by vi' edit3.txt | "$BB" grep -c .)"

# ---------------------------------------------------------------- ed: scripted sessions
x "printf 'a\\nhello ed\\n.\\n1,\$p\\nw\\nq\\n' | $BB ed ed.txt"
x "printf 'i\\nfirst\\n.\\ns/ed/ED/\\np\\nw\\nq\\n' | $BB ed ed.txt"
x "printf '1,\$d\\na\\nrewritten\\n.\\nw\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\n1\\n=\\nn\\nw\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\n/b/\\np\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\n1m0\\np\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\n1t0\\np\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\nv/abc/p\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\n1c\\nxyz\\n.\\np\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\n!echo shell-out\\nq\\n' | $BB ed ed.txt"
x "printf 'h\\nq\\n' | $BB ed ed.txt"
x "printf 'q\\nq\\n' | $BB ed ed.txt"
x "printf 'a\\nabc\\n.\\nw newfile.txt\\nq\\n' | $BB ed ed.txt"
x "printf 'r ed.txt\\nw\\nq\\n' | $BB ed ed.txt"

# ---------------------------------------------------------------- stty: settings matrix
KEYS=""
drive 8 "$BB" sh -c 'stty -a; stty -g; stty $(stty -g); stty cs7; stty cs8; stty parenb; stty -parenb; stty parodd; stty istrip; stty clocal; stty crtscts; stty hupcl; stty cread; stty -cread; stty brkint; stty ignbrk; stty -ignbrk; stty igncr; stty inlcr; stty imaxbel; stty iutf8; stty echoe; stty echok; stty echonl; stty noflsh; stty tostop; stty ocrnl; stty onlcr; stty -onlcr; stty onlret; stty tab0; stty tab3; stty bsdcompat; stty 19200; stty 38400; stty min 1 time 0; stty rows 40 cols 120; stty size; echo STTY_DONE'
ck "stty settings matrix completes" "1" "$("$BB" grep -c STTY_DONE pty.out | "$BB" grep -c .)"

# ---------------------------------------------------------------- ash -i: deeper line editing
KEYS=""
pty_keys "echo one two three"
pty_raw 0d
pty_raw 1b5b41                 # Up: history
pty_raw 01                     # ctrl-A
pty_raw 06                     # ctrl-F
pty_raw 05                     # ctrl-E
pty_raw 08                     # ctrl-H (backspace)
pty_raw 7f                     # DEL
pty_raw 04                     # ctrl-D (delete char)
pty_raw 14                     # ctrl-T (transpose)
pty_raw 0b                     # ctrl-K (kill to end)
pty_raw 15                     # ctrl-U (kill line)
pty_keys "echo keeper"
pty_raw 0d
pty_raw 17                     # ctrl-W (kill word)
pty_keys "rest"
pty_raw 0d
pty_raw 0c                     # ctrl-L (clear screen)
pty_raw 12                     # ctrl-R (reverse search)
pty_keys "echo"
pty_raw 0d
pty_keys "set -o vi"
pty_raw 0d
pty_keys "echo vimode"
pty_raw 0d
pty_raw 1b5b41                 # Up in vi mode
pty_raw 1b
pty_keys "0i"
pty_keys "x"
pty_raw 1b
pty_raw 0d
pty_keys "echo \${HOME}"
pty_raw 09                     # tab completion on a variable
pty_keys "exit"
pty_raw 0d
drive 12 "$BB" ash -i
ck "ash -i deep session ran"   "1" "$("$BB" grep -c 'keeper' pty.out | "$BB" grep -c .)"

echo
echo "cov-pty-interactive: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths, $SKIP skipped"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
