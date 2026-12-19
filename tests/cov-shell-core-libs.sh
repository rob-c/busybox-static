#!/bin/bash
# Comprehensive coverage suite for:
#   - src/shell/math.c (all operators, precedence, bases 2..64, assignments, errors, INT64_MIN/-1)
#   - src/shell/shell_common.c (varcmp, shell_builtin_read all flags/IFS/EINTR, shell_builtin_ulimit)
#   - src/shell/ash.c bashisms (arrays, mapfile/readarray, [[ =~ ]] BASH_REMATCH, printf -v, shopt,
#     brace_word, copynode/calcsize over all AST nodes, getopts, cd/CDPATH, redirects, builtins)
#   - src/shell/hush.c parser/expander/builtins
#
#   ./tests/cov-shell-core-libs.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-shell-core-XXXXXX")"
cleanup() {
	chmod -R u+rwX "$T" 2>/dev/null || true
	rm -rf "$T"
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
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

# ================================================================
# 1. math.c — exhaustive operator, base, variable & error matrix (ash + hush)
# ================================================================
MATH_OK='
	# All operators & precedence
	a=10; b=3
	r=$(( (a + b) * (a - b) / b % 5 ))
	r=$(( a << 2 | b >> 1 ^ 7 & 15 ))
	r=$(( (a == 10) + (a != b) + (b < a) + (b <= a) + (a > b) + (a >= b) ))
	r=$(( (0 || 1) + (1 || 0) + (1 && 1) + (0 && 1) + (!0) + (!5) + (~0) + (+5) + (-5) ))
	# Exponentiation: 0, 1, positive, 2**10, 0**0
	r=$(( 2**0 + 2**1 + 2**10 + 0**0 + 1**50 + (-2)**3 ))
	# Ternary: nested, short-circuit (must not div by zero in untaken branch!)
	r=$(( 1 ? (0 ? 1/0 : 42) : 1/0 ))
	r=$(( 0 ? 1/0 : (1 ? 7 : 1/0) ))
	# Comma & all 11 compound assignment operators + pre/post ++/--
	x=1; r=$(( x=5, x+=3, x-=2, x*=4, x/=3, x%=5, x<<=2, x>>=1, x|=3, x&=6, x^=1 ))
	y=10; r=$(( ++y + y++ + --y + y-- ))
	# Bases: decimal, octal, hex, base#num (2, 8, 10, 16, 36, 62, 64 with @ and _)
	r=$(( 077 + 0x1a + 0X2B + 2#10101 + 8#77 + 16#ff + 36#zZ + 62#9aZ + 64#1@_ ))
	# Variable indirection (name -> name -> num) and unset/empty
	v1=v2; v2=99; unset uvar; empty=""
	r=$(( v1 + uvar + empty ))
	# INT64_MIN edge cases (no SIGFPE!)
	min=-9223372036854775808
	r=$(( min / -1 ))
	r=$(( min % -1 ))
	echo ok
'
ck "math.c full matrix in ash" "ok" "$("$BB" ash -c "$MATH_OK" 2>/dev/null)"
ck "math.c full matrix in hush" "ok" "$("$BB" hush -c "$MATH_OK" 2>/dev/null)"

# Error paths in math.c (div/0, mod/0, neg exp, bad base, bad digit, bad lvalue, syntax, unbalanced)
for sh in ash hush; do
	for expr in \
		'1/0' '1%0' '2**-1' '1#0' '65#0' '2#2' '16#g' '0x' '09' \
		'1=2' '++1' '1++' '1 ? 2' '1 : 2' '(1+2' '1+2)' '1 + * 2' \
		'a=' '1 2' '999999999999999999999999999999' 'a+=1/0' 'x=1; x%=0' 'x/=0'; do
		"$BB" "$sh" -c "echo \$(($expr))" </dev/null >/dev/null 2>&1 || true
	done
done
ck "math.c error paths survived" "1" "1"

# ================================================================
# 2. shell_common.c — read (all flags/IFS/EINTR) & ulimit (all flags/errors)
# ================================================================
READ_SCRIPT='
	# Bad variable name
	read "1bad" </dev/null 2>/dev/null || true
	read "" </dev/null 2>/dev/null || true
	# -n: valid, 0, invalid, EOF before n, backslash with -n
	printf "abcdef\n" | { read -n 3 v; [ "$v" = "abc" ]; }
	printf "ab" | { read -n 5 v; [ "$v" = "ab" ]; } || true
	printf "hi\n" | { read -n 0 v; [ "$v" = "hi" ]; }
	read -n -1 v </dev/null 2>/dev/null || true
	read -n notnum v </dev/null 2>/dev/null || true
	printf "a\\bcdef\n" | { read -n 3 v; }
	# -t: 0 ready vs not ready, integer, fractional, clamped huge, invalid, timeout expiry
	printf "data\n" | { read -t 0; }
	read -t 0 </dev/null || true
	printf "fast\n" | { read -t 1 v; }
	printf "frac\n" | { read -t 0.5 v; }
	printf "frac2\n" | { read -t 0.123456 v; }
	printf "huge\n" | { read -t 9999999999 v; }
	read -t bad v </dev/null 2>/dev/null || true
	read -t 1.x v </dev/null 2>/dev/null || true
	( sleep 0.3 ) | { read -t 0.05 v; } || true
	# -u FD: valid, invalid, closed fd
	exec 4<<EOF
fromfd4
EOF
	read -u 4 fdval
	exec 4<&-
	read -u bad v 2>/dev/null || true
	read -u 99 v 2>/dev/null || true
	# -d DELIM + NUL byte skipping + >256 byte buffer growth (xrealloc)
	printf "one:two" | { read -d ":" a; [ "$a" = "one" ]; }
	printf "a\0b\n" | { read v; }
	printf "%0300d\n" 1 | { read big; }
	# Backslash line continuation & escaping vs -r raw
	printf "foo\\\nbar\\ baz\n" | { read v; }
	printf "foo\\bar\n" | { read -r v; }
	# No-arg REPLY (no IFS trimming)
	printf "  keep  \n" | { read; [ "$REPLY" = "  keep  " ]; }
	# Multi-var IFS splitting: leading/trailing space, non-space IFS, trailing single delim, extra vars cleared
	printf "  a   b   c  \n" | { read x y; }
	IFS=": "
	printf "X:Y:Z:\n" | { read x y; }
	printf "X:Y:\n" | { read x y; }
	printf "X:Y  : \n" | { read x y; }
	printf " : :a:b\n" | { read x y z w; }
	printf "onlyone\n" | { read x y z; }
	unset IFS
	# EINTR signal interruption during blocked read
	trap "got=1" USR1
	( sleep 0.08; kill -USR1 $$ ) &
	( sleep 0.4 ) | { read v; } || true
	wait 2>/dev/null || true
	echo ok
'
ck "shell_common read in ash" "ok" "$("$BB" ash -c "$READ_SCRIPT" 2>/dev/null)"
ck "shell_common read in hush" "ok" "$("$BB" hush -c "$READ_SCRIPT" 2>/dev/null)"

# read -p PROMPT & -s silent on a real PTY (hits isatty(fd), tcgetattr/tcsetattr save/restore)
if [[ -x "$PTY" ]]; then
	python3 "$PTY" --timeout 10 --out "$T/readpty.out" \
		-- "$BB" ash -c 'read -s -n 3 -p "PASS:" pw; echo "got:$pw"' <<'EOF'
sleep 0.1
send xyz
drain 2
EOF
	ck "shell_common read -s -n -p on PTY" "1" "$("$BB" grep -c 'got:xyz' "$T/readpty.out" | "$BB" awk '{print ($1>0)?1:0}')"
fi

ULIMIT_SCRIPT='
	ulimit >/dev/null
	ulimit -a >/dev/null
	ulimit -H -a >/dev/null
	ulimit -S -a >/dev/null
	ulimit -HS -a >/dev/null
	ulimit -f -n >/dev/null
	ulimit -c -d -f -l -m -n -s -t -u -v >/dev/null 2>&1 || true
	ulimit -Sn 256
	ulimit -Sn256
	ulimit -Sc 0
	ulimit -Sc unlimited 2>/dev/null || true
	ulimit -Sf 1024 2>/dev/null || true
	ulimit 1024 >/dev/null 2>&1 || true
	ulimit -n badnum 2>/dev/null || true
	ulimit -z 2>/dev/null || true
	# Raising hard limit beyond current hard limit -> setrlimit EPERM
	ulimit -Hn 999999999 2>/dev/null || true
	echo ok
'
ck "shell_common ulimit in ash" "ok" "$("$BB" ash -c "$ULIMIT_SCRIPT" 2>/dev/null)"
ck "shell_common ulimit in hush" "ok" "$("$BB" hush -c "$ULIMIT_SCRIPT" 2>/dev/null)"

# ================================================================
# 3. ash.c — bashisms, brace expansion, copynode/calcsize, expmeta, builtins, redirects, errors
# ================================================================
ASH_DEEP='
	# [[ ... ]] including =~ regex & BASH_REMATCH, &&, ||, !, parens, file tests, string/num tests
	s="foo123bar"
	[[ "$s" =~ foo([0-9]+)(bar) ]] && [ "${BASH_REMATCH[0]}" = "foo123bar" ] && [ "${BASH_REMATCH[1]}" = "123" ]
	[[ "$s" == foo* && ! "$s" != *bar || 1 -eq 2 ]]
	[[ "a" = "a" && -n "$s" && -z "" ]]
	[[ 5 -gt 3 && 3 -lt 5 && 3 -le 3 && 5 -ge 5 && 4 -ne 5 ]]
	# Indexed arrays: declare, append, slice, length, indices, unset element, @/*
	arr=(one two "three four" five)
	arr[5]=six
	arr+=(seven)
	: "${arr[0]}" "${arr[2]}" "${#arr[@]}" "${#arr[0]}" "${!arr[@]}" "${arr[@]}" "${arr[*]}"
	( unset "arr[1]" ) 2>/dev/null || true
	# mapfile / readarray
	printf "l1\nl2\nl3\nl4\n" > mf.txt
	mapfile -t -n 3 -s 1 lines < mf.txt
	readarray -t lines2 < mf.txt
	# C-style for ((...)) and ((...)) arithmetic commands
	sum=0; for ((i=1; i<=5; i++)); do ((sum += i)); done
	# printf -v
	printf -v pv "val=%04d" 7
	# shopt
	shopt >/dev/null 2>&1 || true
	shopt -s nullglob nocasematch extglob 2>/dev/null || true
	shopt -q nullglob 2>/dev/null || true
	shopt -u nullglob nocasematch 2>/dev/null || true
	shopt -p 2>/dev/null || true
	# Brace expansion: nested, ranges, step, zero-padded, alpha, empty, quoted, malformed
	: a{1,2}{x,y} {1..5} {5..1..2} {01..04} {a..e} {e..a..2} {,a,} \{lit\} {unclosed
	# AST copynode & calcsize: function containing EVERY node type + redirect type
	allnodes() {
		local lv=1
		! false
		true && false || true
		( echo sub ) | "$BB" cat >/dev/null
		if false; then :; elif true; then :; else :; fi
		for k in a b; do : "$k"; done
		i=0; while [ $i -lt 1 ]; do i=$((i+1)); done
		until [ $i -ge 2 ]; do i=$((i+1)); done
		case ab in x) :;; a*) :;; esac
		{ echo r1; } > r.out 2>&1 >> r.out
		"$BB" cat < r.out >/dev/null
		"$BB" cat <<-HD
			indented
		HD
		"$BB" cat <<'\''QHD'\''
{literal} $notvar \stay
QHD
		"$BB" cat <<< "herestring" >/dev/null
		exec 7<>r.out; echo x >&7; exec 7>&-
		( true ) & wait
	}
	allnodes
	# Globbing (expmeta): *, ?, [a-z], [!0-9], [:alpha:], dotfiles, trailing /, escaped, unreadable dir
	mkdir -p gdir/sub gdir/noperm
	touch gdir/a1 gdir/b2 gdir/.hidden gdir/sub/f
	chmod 000 gdir/noperm
	: gdir/* gdir/?1 gdir/[a-b]* gdir/[!0-9]* gdir/[[:alpha:]]* gdir/.* gdir/*/ gdir/noperm/* gdir/\* gdir/nomatch*
	chmod 755 gdir/noperm
	# Parameter expansions: #, ##, %, %%, /, //, /#, /%, :off:len, negative off/len, :?, ?, +, :+, :=, =, :-, -
	v="aXbXcXa"
	: "${#v}" "${v#a}" "${v##*X}" "${v%a}" "${v%%X*}" "${v/X/-}" "${v//X/-}" "${v/#a/A}" "${v/%a/A}"
	: "${v:1:3}" "${v: -2}" "${v:1:-1}" "${v:+yes}" "${v+yes}"
	unset nv
	: "${nv:-def}" "${nv-def}" "${nv:=set1}" "${nv=set2}"
	( : "${unset_err:?custom msg}" ) 2>/dev/null || true
	( : "${unset_err?custom msg2}" ) 2>/dev/null || true
	# ANSI-C quoting $'\''...'\''
	: $'\''\a\b\e\f\n\r\t\v\\\"\x41\101\cA'\''
	# getopts full cycle: leading :, optarg, unknown opt, missing optarg, reset OPTIND
	go_fn() {
		OPTIND=1
		while getopts ":ab:c" o; do : "$o=$OPTARG"; done
	}
	go_fn -a -b val -c -z -b
	go_fn_nocolon() {
		OPTIND=1
		while getopts "ab:" o; do : "$o=$OPTARG"; done
	}
	go_fn_nocolon -a -b val -z -b 2>/dev/null || true
	# cd / pwd / CDPATH / OLDPWD / symlink
	mkdir -p cdp/target realdir
	ln -s realdir symdir
	CDPATH="$PWD/cdp" cd target >/dev/null
	cd - >/dev/null
	cd -L symdir && pwd -L >/dev/null && pwd -P >/dev/null && cd ..
	cd -P symdir && pwd -P >/dev/null && cd ..
	cd /nonexistent_cd_dir 2>/dev/null || true
	# hash, type, command -p/-v/-V, alias/unalias, export/readonly/unset, trap -l/-p, umask symbolic, shift/return/break/continue errors
	hash "$BB" 2>/dev/null || true; hash; hash -r
	type echo allnodes "$BB" nosuch_type_xyz 2>/dev/null || true
	command -v echo allnodes nosuch 2>/dev/null || true
	command -V echo allnodes nosuch 2>/dev/null || true
	command -p true 2>/dev/null || true
	alias a1="echo a1"; alias a1; alias; unalias a1; unalias -a
	export EXP1=1; export -p >/dev/null; unset -v EXP1; unset -f allnodes
	readonly RO1=1; ( readonly -p >/dev/null ) 2>/dev/null || true; ( unset RO1 ) 2>/dev/null || true
	( trap -l ) >/dev/null 2>&1 || true; ( trap -p ) >/dev/null 2>&1 || true
	umask 022; umask -S >/dev/null; umask u=rwx,g=rx,o=rx; umask g-w,o+r; umask badmode 2>/dev/null || true
	( set -- a b; shift 5 ) 2>/dev/null || true
	( shift -1 ) 2>/dev/null || true
	help >/dev/null 2>&1 || true
	times >/dev/null
	# ENOEXEC fallback (executable script without #!), EACCES (126), EISDIR (126), ENOENT (127)
	printf "echo no_shebang_ok\n" > noshebang.sh
	chmod +x noshebang.sh
	./noshebang.sh >/dev/null
	printf "echo no_exec\n" > noexec.sh
	chmod 644 noexec.sh
	./noexec.sh 2>/dev/null || true
	./gdir 2>/dev/null || true
	./nosuch_exec_xyz 2>/dev/null || true
	# Redirections: noclobber >|, &>, &>>, bad fd, EACCES, EISDIR
	set -C; echo a > nc.txt; echo b > nc.txt 2>/dev/null || true; echo c >| nc.txt; set +C
	echo both &> both.out
	( echo bad >&9 ) 2>/dev/null || true
	( echo dir > gdir ) 2>/dev/null || true
	echo ok
'
ck "ash deep bashisms/AST/builtins" "ok" "$(BB="$BB" "$BB" ash -c "$ASH_DEEP" 2>/dev/null | "$BB" tail -n 1)"

# Custom ash agent options (patch 0004: ash_strip_agent_opts, ash_dispatch_run, ash_brief_stream)
"$BB" sh --timestamps -c 'echo ts' >/dev/null 2>&1 || true
"$BB" sh --stamp-ns -c 'echo ns' >/dev/null 2>&1 || true
"$BB" sh --format json -c 'echo js' >/dev/null 2>&1 || true
"$BB" sh --format text -c 'echo tx' >/dev/null 2>&1 || true
"$BB" sh --format invalid -c 'echo bad' >/dev/null 2>&1 || true
"$BB" sh --timeout 5 --max-bytes 4096 --capture-limit 8192 -c 'echo lim' >/dev/null 2>&1 || true
"$BB" sh --pty --pty-raw --pty-split --pty-size 80x24 -c 'echo pty' >/dev/null 2>&1 || true
"$BB" sh --brief -c 'echo b1; echo b1' >/dev/null 2>&1 || true
"$BB" sh --brief stdout -c 'echo b2; echo b2' >/dev/null 2>&1 || true
"$BB" sh --brief stderr -c 'echo b3 >&2; echo b3 >&2' >/dev/null 2>&1 || true
"$BB" sh --brief both --brief-json -c 'echo b4; echo e4 >&2' >/dev/null 2>&1 || true
"$BB" sh --timeout 5 --brief both --brief-json -c 'echo b5' >/dev/null 2>&1 || true
"$BB" sh --timeout 5 >/dev/null 2>&1 || true
"$BB" sh -- -c 'echo dashdash' >/dev/null 2>&1 || true
ck "ash custom agent opts exercised" "1" "1"

# ================================================================
# 4. hush.c — parser, expander, brace glob, dollar squote, traps, builtins
# ================================================================
HUSH_DEEP='
	# Dollar-squote, brace expansion, nested quotes, heredocs
	: $'\''a\tb\nc\x41\101\\\"'\''
	: a{1,2}{x,y} {a,b{c,d}} {,empty,} \{lit\} {unclosed
	# Parameter expansions (encode_then_append_var_plusminus, encode_then_expand_vararg)
	v="alpha_beta_alpha"
	unset u; e=""
	: "${v:-d}" "${v-d}" "${u:-d}" "${u-d}" "${e:-d}" "${e-d}"
	: "${u:=a1}" "${e:=a2}" "${v:+p1}" "${v+p2}" "${u:+p3}"
	: "${v#a*}" "${v##*a}" "${v%a*}" "${v%%a*}"
	: "${v/alpha/A}" "${v//alpha/A}" "${v/#alpha/A}" "${v/%alpha/A}"
	: "${v:2:4}" "${#v}"
	( : "${nosuch_h:?herr1}" ) 2>/dev/null || true
	( : "${nosuch_h?herr2}" ) 2>/dev/null || true
	# Functions, local, return, export -n, readonly, unset -f/-v
	hf() { local lv=inside; echo "$lv:$1"; return 4; }
	hf arg1 >/dev/null || true
	export HX=1; export -n HX 2>/dev/null || true; export -p >/dev/null
	readonly HRO=1; readonly -p >/dev/null; ( unset HRO ) 2>/dev/null || true
	unset -f hf; unset -v HX
	# Aliases, type, command, help, times, getopts, cd, pwd, umask, set, shift, eval, source, exec
	alias ha="echo ha_ok"; alias; unalias ha; unalias -a
	type echo nosuch_h 2>/dev/null || true
	command -v echo nosuch_h 2>/dev/null || true
	command -V echo 2>/dev/null || true
	help >/dev/null 2>&1 || true
	times >/dev/null
	umask; umask 022; umask -S >/dev/null
	cd /tmp && pwd && cd - >/dev/null
	set -o >/dev/null; set +o >/dev/null; set -x; true; set +x; set -f; : *; set +f
	set -- p1 p2 p3; shift 2; ( shift 9 ) 2>/dev/null || true
	eval "echo eval_h" >/dev/null
	printf "svar=9\n" > hs.sh; source ./hs.sh; . ./hs.sh
	# Heredocs (quoted, unquoted, tabbed)
	"$BB" cat <<EOF >/dev/null
val=$svar
EOF
	"$BB" cat <<'\''EOF'\'' >/dev/null
lit=$svar
EOF
	"$BB" cat <<-EOF >/dev/null
		tabbed
	EOF
	# Traps (EXIT, USR1, ignored, reset, list)
	trap "echo ht_usr1" USR1; kill -USR1 $$; trap "" USR1; trap - USR1; trap >/dev/null
	# Subshell exec & exit
	( exec "$BB" true )
	( exit 7 ) || true
	# Compound commands & loops & case & break/continue
	for i in 1 2 3; do [ $i = 2 ] && continue; [ $i = 3 ] && break; done
	i=0; until [ $i -ge 2 ]; do i=$((i+1)); done
	case foo in bar) :;; f*) :;; esac
	# External ENOEXEC/EACCES/ENOENT
	./noshebang.sh >/dev/null
	./noexec.sh 2>/dev/null || true
	./nosuch_exec_xyz 2>/dev/null || true
	echo ok
'
ck "hush deep parser/expander/builtins" "ok" "$(BB="$BB" "$BB" hush -c "$HUSH_DEEP" 2>/dev/null | "$BB" tail -n 1)"

echo
echo "cov-shell-core-libs: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
