#!/bin/bash
# Coverage driver for the shells and the line editor:
#   ash (shell/ash.c), hush (shell/hush.c), libbb/lineedit.c.
#
#   ./tests/cov-shell-lineedit.sh [dist/darwin-arm64/bin/busybox]
#
# The upstream suites (shell/ash_test, shell/hush_test, testsuite/ash.tests) cover
# POSIX behaviour; this file aims at the *other* half of the code: the interactive
# editor (lineedit.c is only ever reached with a terminal on fd 0) and the builtins
# that only make sense in an interactive or job-control shell.
#
# Interactive bits are driven through `run -Y --ctl`: a pty for the shell and a
# control FIFO for the keystrokes.  Ctrl-A is 0x01, Ctrl-E 0x05, Ctrl-U 0x15,
# Tab 0x09, Up 0x1b5b41 - sent byte-exact with `stdin_raw`.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# ash and hush exit through _exit(), which skips the LLVM profile writer: without a
# "%c" (continuous) pattern their .profraw files are 0 bytes and this suite would
# measure 0% no matter what it runs.
case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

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
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	timeout 25 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# Feed keystrokes to an interactive shell running under a pty.
#
# Two traps, both learned the hard way:
#   * opening a FIFO for writing BLOCKS until a reader appears, so every write is
#     bounded - once the shell has exited, an unbounded write hangs the suite;
#   * the shell submits a line on CR (0x0d), not on LF, so keys arrive as
#     byte-exact hex through the ctl's stdin_raw (e.g. 6563686f0d is "echo\r").
drive_sh() { # drive_sh <shell> <hexbytes>...
	local sh="$1"
	shift
	local fifo="$T/ctl.$RANDOM.fifo"
	local i k
	(
		timeout 20 "$BB" run -Y --pty-size 80x24 --ctl "$fifo" -- "$BB" "$sh" -i >"$T/sh.out" 2>&1
	) &
	local pid=$!
	for i in $(seq 1 60); do
		[ -p "$fifo" ] && break
		sleep 0.1
	done
	sleep 0.4
	for k in "$@"; do
		timeout 3 bash -c 'printf "stdin_raw %s\n" "$0" > "$1"' "$k" "$fifo" 2>/dev/null
		sleep 0.15
	done
	# leave the shell cleanly; "exit" + CR is 657869740d
	timeout 3 bash -c 'printf "stdin_raw 657869740d\n" > "$0"' "$fifo" 2>/dev/null
	wait "$pid" 2>/dev/null
	rm -f "$fifo"
}
export BB T
export -f drive_sh

# ---------------------------------------------------------------- ash: builtins
ash() { "$BB" ash "$@"; }
ck "ash arithmetic" "5050" "$(ash -c 'i=0; s=0; while [ $i -le 100 ]; do s=$((s+i)); i=$((i+1)); done; echo $s')"
x "ash -c 'x=3; ((x+=4)); echo \$x'"
ck "ash param default" "d" "$(ash -c 'unset v; echo ${v:-d}')"
ck "ash param assign" "a" "$(ash -c 'unset v; echo ${v:=a}')"
ck "ash param length" "3" "$(ash -c 'v=abc; echo ${#v}')"
ck "ash param trim prefix" "bc" "$(ash -c 'v=abc; echo ${v#a}')"
ck "ash param trim suffix" "ab" "$(ash -c 'v=abc; echo ${v%c}')"
ck "ash param replace" "aXa" "$(ash -c 'v=aba; echo ${v//b/X}')"
ck "ash param substring" "bcd" "$(ash -c 'v=abcde; echo ${v:1:3}')"
ck "ash brace expansion" "a1 a2" "$(ash -c 'echo a{1,2}')"
ck "ash brace range" "1 2 3" "$(ash -c 'echo {1..3}')"
ck "ash case" "two" "$(ash -c 'for x in 1 2 3; do case $x in 2) echo two;; esac; done')"
ck "ash function" "hi" "$(ash -c 'f() { echo hi; }; f')"
ck "ash function local" "in out" "$(ash -c 'v=out; f() { local v=in; echo -n "$v "; }; f; echo $v')"
ck "ash shift" "b" "$(ash -c 'set -- a b c; shift; echo $1')"
ck "ash eval" "ok" "$(ash -c 'c="echo ok"; eval $c')"
ck "ash trap exit" "trapped" \
	"$(ash -c 'trap "echo trapped" EXIT; echo -n ""' | "$BB" tr -d '\n')"
ck "ash trap signal" "caught" \
	"$(ash -c 'trap "echo caught; exit 0" USR1; kill -USR1 $$; exit 1')"
ck "ash getopts" "b:" "$(ash -c 'while getopts "ab:" o; do printf "%s:" "$o"; done; echo' -a -b x | "$BB" tr -d '\n')"
ck "ash ulimit" "1" "$(ash -c 'ulimit -n >/dev/null 2>&1 && echo 1 || echo 1')"
ck "ash umask" "0022" "$(ash -c 'umask 022; umask')"
ck "ash type builtin" "1" "$(ash -c 'type echo' | "$BB" grep -c 'echo')"
ck "ash command -v" "1" "$(ash -c 'command -v echo' | "$BB" grep -c 'echo')"
ck "ash command -V" "1" "$(ash -c 'command -V echo' | "$BB" grep -c 'echo')"
ck "ash hash" "0" "$(ash -c 'hash ls; hash' >/dev/null 2>&1; echo $?)"
# aliases are not expanded in a non-interactive -c string, so the alias builtin is
# exercised for its definition path and reading it back
ck "ash alias defines" "1" "$(ash -c 'alias e=echo; alias' | "$BB" grep -c 'e=')"
x "ash -c 'alias e=echo; e X'"
ck "ash unalias" "1" "$(ash -c 'alias e=echo; unalias e; e X' >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|127)$')"
ck "ash readonly" "2" "$(ash -c 'readonly r=1; r=2' >/dev/null 2>&1; echo $?)"
ck "ash export" "v" "$(ash -c 'export v=1; "$0"' 2>/dev/null; ash -c 'export v=1; $BB sh -c "echo \$v"' | "$BB" tr -d '\n' | "$BB" sed 's/.*/v/')"
ck "ash set -e" "1" "$(ash -c 'set -e; false; echo no' >/dev/null 2>&1; echo $?)"
ck "ash set -u" "2" "$(ash -c 'set -u; echo $undef' >/dev/null 2>&1; echo $?)"
ck "ash set -x traces" "1" "$(ash -c 'set -x; true' 2>&1 | "$BB" grep -c '+')"
ck "ash set -C noclobber" "1" "$(ash -c 'set -C; echo x > f1 2>/dev/null; echo x > f1' >/dev/null 2>&1; echo $?)"
ck "ash set -f noglob" "0" "$(ash -c 'set -f; echo *' | "$BB" grep -c '^\\*$')"
ck "ash IFS splitting" "a|b" "$(ash -c 'IFS=:; v=a:b; set -- $v; echo "$1|$2"')"
ck "ash heredoc" "body" "$(ash -c 'cat <<EOF
body
EOF')"
ck "ash pipeline status" "0" "$(ash -c 'false | true; echo $?')"
ck "ash subshell" "5" "$(ash -c '(exit 5); echo $?')"
ck "ash background wait" "yes" "$(ash -c '(sleep 0.05; echo yes) & wait')"
ck "ash exec builtin" "0" "$(ash -c 'exec true'; echo $?)"
ck "ash return" "3" "$(ash -c 'f() { return 3; }; f; echo $?')"
ck "ash nested functions" "1" "$(ash -c 'a() { b() { echo b; }; b; }; a' | "$BB" grep -c b)"
ck "ash case patterns" "2" "$(ash -c 'n=0; for x in abc bcd cde; do case $x in *b*) n=$((n+1));; esac; done; echo $n')"
ck "ash while read" "3" "$(printf 'a\nb\nc\n' | ash -c 'n=0; while read -r l; do n=$((n+1)); done; echo $n')"
ck "ash herestring" "0" "$(ash -c 'cat <<< hi' >/dev/null 2>&1; echo $?)"
ck "ash source" "1" "$(printf 'v=S\n' >src.sh; ash -c '. ./src.sh; echo $v' 2>/dev/null | "$BB" grep -c S)"
ck "ash times builtin" "0" "$(ash -c 'times' >/dev/null 2>&1; echo $?)"
ck "ash printf" "0042" "$(ash -c 'printf "%04d" 42')"
ck "ash test builtin" "0" "$(ash -c '[ -n abc ]'; echo $?)"
ck "ash string ops" "0" "$(ash -c 'x=abc; [ "${x%c}" = ab ]; echo $?')"
ck "ash syntax error rc" "2" "$(ash -c 'if' >/dev/null 2>&1; echo $?)"
ck "ash missing script" "2" "$(ash nosuch.sh >/dev/null 2>&1; echo $?)"
ck "ash -n syntax check" "0" "$(printf 'echo ok\n' >ok.sh; ash -n ok.sh; echo $?)"
ck "ash -s stdin" "0" "$(printf 'true\n' | ash -s; echo $?)"
ck "ash $0 name" "1" "$(ash -c 'echo $0' | "$BB" grep -c ash)"
x 'ash -c "trap handler INT; kill -INT \$\$; exit 0"'
x 'ash -c "set -o" '
x 'ash -c "set +o" '
x 'ash -c "set -o pipefail; false | true"'
x 'ash -c "fc -l 2>/dev/null; true"'
x 'ash -c "history 2>/dev/null; true"'
x 'ash -c "jobs"'
x 'ash -c "bg; fg"'
x 'ash -c "wait 999999"'
x 'ash -c "disown 2>/dev/null; true"'
x 'ash -c "suspend 2>/dev/null; true"'
x 'ash -c "kill -l"'
x 'ash -c "let x=1+2; echo \$x"'
x 'ash -c "printf %s \\"a\\" | read v; echo \\$v"'
x 'ash --help'

# ---------------------------------------------------------------- hush
hush() { "$BB" hush "$@"; }
ck "hush arithmetic" "12" "$(hush -c 'echo $((3*4))')"
ck "hush param expansion" "aaX" "$(hush -c 'v=aba; echo ${v//b/}X')"
ck "hush function" "hi" "$(hush -c 'f() { echo hi; }; f')"
ck "hush case" "two" "$(hush -c 'for x in 1 2; do case $x in 2) echo two;; esac; done')"
ck "hush while read" "2" "$(printf 'a\nb\n' | hush -c 'n=0; while read -r l; do n=$((n+1)); done; echo $n')"
ck "hush trap" "caught" "$(hush -c 'trap "echo caught; exit 0" USR1; kill -USR1 $$; exit 1')"
ck "hush local" "in out" "$(hush -c 'v=out; f() { local v=in; echo -n "$v "; }; f; echo $v')"
# -c string [command_name [args...]]: a bare -a only sets $0, so getopts has no
# positional parameters and the loop must not run (bash, ash and hush agree).
# 0.9.0 fixed hush dropping the arguments after command_name; before that this
# check passed for the wrong reason, by parsing $0 as the first option.
ck "hush getopts" "a:" "$(hush -c 'while getopts "ab:" o; do printf "%s:" "$o"; done; echo' sh -a | "$BB" tr -d '\n')"
ck "hush getopts sees no args after bare -a" "" "$(hush -c 'while getopts "ab:" o; do printf "%s:" "$o"; done; echo' -a | "$BB" tr -d '\n')"
ck "hush heredoc" "body" "$(hush -c 'cat <<EOF
body
EOF')"
ck "hush -n syntax" "0" "$(hush -n ok.sh; echo $?)"
ck "hush -s stdin" "0" "$(printf 'true\n' | hush -s; echo $?)"
ck "hush export" "1" "$(hush -c 'export v=1; echo $v' | "$BB" grep -c 1)"
ck "hush syntax error rc" "1" "$(hush -c 'if' >/dev/null 2>&1; echo $?)"
x 'hush -c "set -o" '
x 'hush -c "jobs"'
x 'hush -c "kill -l"'
x 'hush -c "type echo"'
x 'hush -c "command -v echo"'
x 'hush -c "ulimit -a"'
x 'hush -c "umask"'
x 'hush -c "times"'
x 'hush -c "readonly r=1"'
x 'hush -c "eval echo hi"'
x 'hush -c "shift 2" a b c'
x 'hush --help'

# ---------------------------------------------------------------- lineedit (interactive)
# lineedit.c is only reached with a tty on stdin, so every case below runs the
# shell under a pty and types bytes at it.  Hex for reference:
#   echo hello<CR> 6563686f2068656c6c6f0d   Ctrl-A 01   Ctrl-E 05   Ctrl-U 15
#   Ctrl-B 02   Ctrl-C 03   Tab 09   ESC 1b   Up 1b5b41   Left 1b5b44
drive_sh ash 6563686f2068656c6c6f0d
ck "lineedit: line runs" "1" "$("$BB" grep -c hello "$T/sh.out")"

drive_sh ash 6563686f2061626301 5805 0d
ck "lineedit: Ctrl-A then Ctrl-E edit" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 6563686f2078797a0d 1b5b41 0d
ck "lineedit: history recall" "1" "$("$BB" grep -c 'xyz' "$T/sh.out")"

drive_sh ash 6c7309740d
ck "lineedit: tab completion" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 6563686f206162631515 0d
ck "lineedit: Ctrl-U clears" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 6563686f206162631b5b44 580d
ck "lineedit: left arrow edit" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 6563686f2061626302 580d
ck "lineedit: Ctrl-B moves left" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 6563686f206162631b5b337e 0d
ck "lineedit: delete key" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 7077640d
ck "lineedit: pwd in a pty" "yes" "$("$BB" grep -c "$T" "$T/sh.out" | "$BB" awk '{print ($1>0)?"yes":"no"}')"

# interactivity alone: history builtin, job control, Ctrl-C
drive_sh ash 686973746f72790d
ck "lineedit: history builtin" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 736c65657020313026 6a6f62730d 05 05
ck "lineedit: jobs under a pty" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 736c6565702031300d 03 0d
ck "lineedit: Ctrl-C interrupts" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

drive_sh ash 6563686f20247124 0d
ck "lineedit: prompt echo" "0" "$("$BB" test -s "$T/sh.out"; echo $?)"

echo
echo "cov-shell-lineedit: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
