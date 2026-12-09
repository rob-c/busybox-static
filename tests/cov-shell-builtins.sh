#!/bin/bash
# Coverage driver for the shell builtins and option handling that the upstream
# suites leave alone: ulimit, trap, getopts, times, hash, type, command -V, alias,
# readonly, local, fc/history, set -o, printf %q, and the hush equivalents.
#
#   ./tests/cov-shell-builtins.sh [dist/darwin-arm64/bin/busybox]
#
# Each snippet is run through $BB sh and $BB hush with the same text: the two
# shells implement the same builtins with separate code, so one list covers both
# (shell/ash.c builtins vs shell/hush.c's).  Nothing here asserts output - the
# point is which branch of the builtin runs - but a shell that dies on a signal
# fails the suite, because that is a crash and not a dialect difference.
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
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

run_sh() { # run_sh <shell> <script>
	(
		eval "$1 -c \"\$2\"" 2>/dev/null
	)
}

# s <name> <script>: run through sh AND hush; a signal death is a failure
s() {
	local name="$1" script="$2" shell r
	for shell in sh hush; do
		SNIPS=$((SNIPS + 1))
		( "$BB" "$shell" -c "$script" ) </dev/null >/dev/null 2>&1
		r=$?
		case $r in
		132 | 133 | 134 | 135 | 136 | 138 | 139)
			SIGNALS=$((SIGNALS + 1))
			printf 'CRASH rc=%d: %s [%s]\n' "$r" "$shell" "$script"
			;;
		esac
	done
}

# shell identity checks that must hold in both dialects
ck "sh basic" "hi" "$("$BB" sh -c 'echo hi')"
ck "sh arithmetic" "5050" "$("$BB" sh -c 'i=0; while [ $i -lt 100 ]; do i=$((i+1)); done; echo $((i*(i+1)/2))')"
ck "sh positional" "a b" "$("$BB" sh -c 'set -- a b; echo "$@"')"
ck "hush basic" "hi" "$("$BB" hush -c 'echo hi')"

# --- builtins, one snippet each: these are the branches no other suite reaches
s ulimit "ulimit -a >/dev/null 2>&1; ulimit -n; ulimit -n 256; ulimit -t; ulimit -c 0; ulimit -f; ulimit -s"
s ulimit_hard "ulimit -Hn; ulimit -Sn 128; ulimit -Hs"
s trap "trap 'echo bye' EXIT; true"
s trap_reset "trap '' INT; trap - INT; trap"
s trap_list "trap 'echo x' USR1; trap; trap - USR1"
s getopts "while getopts ab:c opt; do echo \$opt \$OPTARG; done; shift \$((OPTIND-1))" 
s getopts_vars "getopts a opt 2>/dev/null; echo \$OPTIND"
s times "times"
s hash "hash; hash true; hash -r"
s type "type echo; type -a echo; type nosuchthing"
s command_v "command -v echo; command -V echo"
s alias "alias x='echo aliased'; alias; unalias x; alias"
s readonly "readonly r=1; r=2"
s readonly_list "readonly rr=5; readonly"
s local_fn "f(){ local v=1; echo \$v; }; f"
s export_p "export X=1; export -p"
s unset_f "X=1; unset X; echo \${X:-none}"
s shift_f "set -- 1 2 3; shift 2; echo \$1"
s eval_f "eval 'echo evald'"
s exec_f "exec echo executed"
s exec_noargs "exec"
s set_e "set -e; true; echo after"
s set_u "set -u; echo \${nope:-x}"
s set_x "set -x; true; set +x"
s set_f "set -f; echo *; set +f"
s set_C "set -C; set +C"
s set_o "set -o; set +o"
s set_allexport "set -a; X=1; set +a"
s umask_f "umask; umask 022; umask -S"
s fc_f "fc -l 2>/dev/null; history 2>/dev/null"
s cd_f "cd /tmp && cd - && pwd"
s pwd_f "pwd; pwd -P; pwd -L"
s read_f "echo data | { read a b; echo \$a\$b; }"
s read_r "echo 'a\\\\b' | { read -r l; echo \$l; }"
s read_timeout "read -t 1 x < /dev/null; echo done"
s printf_q 'printf "%q\\n" "a b"; printf "%q" "x"'
s printf_b "printf '%b\\n' 'a\\\\tb'"
s echo_e "echo -e 'a\\\\tb'; echo -n x; echo"
s let_f "let x=1+2; echo \$x"
s test_brackets "[ -n abc ] && [ 1 -lt 2 ] && [ a = a ]; echo \$?"
s ddbl_brackets "[[ -n abc ]]; echo \$?"
s arith_for "for ((i=0;i<3;i++)); do echo \$i; done"
s arith_assign "x=5; : \$((x+=2)); echo \$x"
s arith_cmds "(($(echo 1)+1)); echo \$?"
s substring "v=abcdef; echo \${v:2:2} \${v#a*} \${v%%d*} \${v/a/A}"
s pattern_sub "v=aXbXc; echo \${v//X/-} \${v/X/+}"
s default_expand "unset q; echo \${q:-d} \${q-d} \${q:=v} \${q:+s}"
s case_f "case abc in a*) echo m;; *) echo n;; esac"
s case_multi "case b in a|b) echo multi;; esac"
s while_until "i=0; until [ \$i -ge 2 ]; do i=\$((i+1)); done; echo \$i"
s break_continue "for i in 1 2 3; do [ \$i = 2 ] && continue; [ \$i = 3 ] && break; done; echo ok"
s select_f "select x in a b; do break; done < /dev/null"
s func_return "f(){ return 7; }; f; echo \$?"
s func_args "f(){ echo \$# \$1; }; f a b"
s subshell "v=1; ( v=2 ); echo \$v"
s groups "{ echo grp; }"
s coproc "echo nope"
s herestring "cat <<< 'hs'"
s heredoc_tabs "cat <<-EOF
	tabbed
	EOF"
s heredoc_expand "X=1; cat <<EOF
val=\$X
EOF"
s cmd_sub "echo \$(echo nested) \`echo backtick\`"
s process_sub "cat <(echo ps)"
s redir_append "echo a > f; echo b >> f; cat f"
s redir_noclobber "set -C; echo a > f2; echo b > f2 2>/dev/null; set +C; cat f2"
s redir_both "echo b 2>&1 | cat"
s redir_fd "exec 3>f3; echo x >&3; exec 3>&-; cat f3"
s redir_here_all "cat > foo <<'E'
body
E
cat foo"
s pipe_status "true | false; echo \$?"
s wait_f "(true) & wait; echo done"
s jobs_f "true & jobs; wait"
s kill_f "sleep 0.01 & kill \$! 2>/dev/null; wait 2>/dev/null; echo k"
s dot_f "echo 'dotvar=1' > d.sh; . ./d.sh; echo \$dotvar"
s source_f "echo 'sv=2' > s.sh; source ./s.sh 2>/dev/null || . ./s.sh; echo \$sv"
s colon_f ":; echo \$?"
s true_false "true; false; echo \$?"
s break_outside "break 2>/dev/null; echo b"
s continue_outside "continue 2>/dev/null; echo c"
s exit_status "sh -c 'exit 3'; echo \$?"
s noglob_quote "echo 'a*b' \\"c*d\\""
s dollar_quote "echo \$'a\\\\tb'"
s brace_expand "echo {a,b}{1,2}"
s tilde_f "echo ~"
s if_elif "if false; then :; elif true; then echo el; fi"
s empty_script ""
s syntax_error "if"
s unterminated_quote "echo 'unterminated"
s bad_redirect "echo x >"
s unknown_builtin "nosuchbuiltin"
s dot_missing ". ./nosuchfile"
s pipe_fail "set -o pipefail; false | true; echo \$?"
s errexit_trap "set -e; trap 'echo trapped' EXIT; false || true; echo ok"

# --- shell options and invocation modes
SNIPS=$((SNIPS + 1))
"$BB" sh -c 'echo from-sh' >/dev/null 2>&1
for opt in i l s n x v e u f C a b h m; do
	SNIPS=$((SNIPS + 1))
	( "$BB" sh -"$opt" -c 'true' ) </dev/null >/dev/null 2>&1
	r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139) SIGNALS=$((SIGNALS + 1)); echo "CRASH rc=$r: sh -$opt" ;;
	esac
done
SNIPS=$((SNIPS + 1))
printf 'echo stdin-script\n' | "$BB" sh >/dev/null 2>&1
SNIPS=$((SNIPS + 1))
printf 'echo hush-stdin\n' | "$BB" hush >/dev/null 2>&1
ck "sh reads a script file" "file-script" "$(printf 'echo file-script\n' > sc.sh; "$BB" sh sc.sh)"
ck "hush reads a script file" "file-script" "$("$BB" hush sc.sh)"
ck "sh -n parses only" "" "$(printf 'echo never\n' > p.sh; "$BB" sh -n p.sh)"
ck "sh -x traces" "1" "$($BB sh -x -c 'true' 2>&1 | "$BB" grep -c '^+')"
ck "sh exit code propagates" "42" "$("$BB" sh -c 'exit 42'; echo $?)"

echo
echo "cov-shell-builtins: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
