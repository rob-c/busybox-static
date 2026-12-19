#!/bin/bash
# Comprehensive interactive PTY coverage suite for:
#   - src/editors/vi.c (every motion, operator, insert/replace, mark, register, search, undo, colon cmd)
#   - src/miscutils/less.c (every pager motion, search, mark, bracket match, multi-file :, flag toggles, resize)
#   - src/util-linux/more.c & src/miscutils/hexedit.c
#
#   ./tests/cov-pty-vi-less-full.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"
[[ -x "$PTY" ]] || { echo "missing pty driver: $PTY" >&2; exit 2; }

# Continuous profile sync (%c) so interactive PTY sessions never lose counters if killed!
case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-pty-vl-XXXXXX")"
trap 'rm -rf "$T"' EXIT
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

# Rich fixture with paragraphs, brackets, tabs, long lines, search needles
cat > "$T/vi.txt" <<'EOF'
    alpha (beta [gamma {delta}]) epsilon
second line with foo_bar baz-qux 12345
third line repeated foo needle here

paragraph two line one
paragraph two line two with UPPER and lower
    indented line for shift and autoindent
another line for join and delete
line nine
line ten
line eleven
line twelve
line thirteen
line fourteen
line fifteen
line sixteen
line seventeen
line eighteen
line nineteen
line twenty
line twenty-one
line twenty-two
line twenty-three
line twenty-four
line twenty-five
EOF
cp "$T/vi.txt" "$T/vi2.txt"
cp "$T/vi.txt" "$T/vi3.txt"

# ================================================================
# 1. vi.c — normal-mode motions, operators, insert/replace, undo, marks, registers, colon
# ================================================================
python3 "$PTY" --cols 80 --rows 20 --timeout 20 --out "$T/vi1.out" \
	-- "$BB" vi "$T/vi.txt" "$T/vi2.txt" <<'EOF'
sleep 0.12
# Motions: j k h l + - 0 ^ $ 5| w W b B e E { } H M L G 1G gg
send jjkkhl+-0^$5|wWbBeE}{HMLG1Ggg
# Bracket matching % on ( [ {
send f(%f[%f{%
# Char find f F t T ; ,
send 0fe;,$Fa;,$te,$Ta,
# Scroll & redraw: Ctrl-F Ctrl-B Ctrl-D Ctrl-U Ctrl-E Ctrl-Y Ctrl-L Ctrl-G z CR z . z -
hex 0602041505190c07
send z
hex 0d
send z.z-
# Resize mid-session
resize 60 16
# Marks & registers: ma G 'a "ayy "ap "aP Y p P
send maG'a"ayy"ap"aPYpP
# Insert / append / open / replace / substitute / change / delete / flip case / join / shift / repeat / undo
send iINS
esc
send ISTART
esc
send aAPP
esc
send AEND
esc
send oBELOW
esc
send OABOVE
esc
send rXR123
esc
send sSUB
esc
send xX~J>><<.
# Operators with motions: dw cw de ce d$ c$ D C
send dw
send cwWORD
esc
send D
send CHERE
esc
send uuuU
# Forward & backward search: /foo CR n N ?bar CR n N
send /foo
hex 0d
send nN?bar
hex 0d
send nN
esc
send :q!
hex 0d
drain 2
EOF
ck "vi motions/operators session output" "0" "$(test -s "$T/vi1.out"; echo $?)"

# Dedicated colon-command session (clean state so :w, :r, :!, :n, :N, :rewind, :e, ZZ all execute)
python3 "$PTY" --cols 80 --rows 20 --timeout 15 --out "$T/vi1b.out" \
	-- "$BB" vi "$T/vi.txt" "$T/vi2.txt" <<'EOF'
sleep 0.12
send :set showmode number autoindent ignorecase tabstop=4
hex 0d
send :set noshowmode nonumber noautoindent noignorecase
hex 0d
send :=
hex 0d
send :f
hex 0d
send :version
hex 0d
send :1,3s/foo/FOO/g
hex 0d
send :w vi_saved.txt
hex 0d
send :r vi3.txt
hex 0d
send :!true
hex 0d
sleep 0.1
hex 0d
send :n!
hex 0d
send :N!
hex 0d
send :rewind!
hex 0d
send :e! vi3.txt
hex 0d
send xZZ
drain 2
EOF
ck "vi saved file exists" "0" "$(test -s "$T/vi_saved.txt"; echo $?)"

# vi read-only mode (-R), -H help, non-existent new file, undo/put edge cases
python3 "$PTY" --cols 80 --rows 20 --timeout 10 --out "$T/vi2.out" \
	-- "$BB" vi -R "$T/vi2.txt" <<'EOF'
sleep 0.1
send x:w
hex 0d
send :q!
hex 0d
drain 2
EOF
ck "vi -R read-only session" "0" "$(test -s "$T/vi2.out"; echo $?)"

python3 "$PTY" --cols 80 --rows 20 --timeout 10 --out "$T/vi3.out" \
	-- "$BB" vi "$T/brand_new_file.txt" <<'EOF'
sleep 0.1
send ihello new file
hex 0d
send second line
esc
send :wq
hex 0d
drain 2
EOF
ck "vi created new file" "hello new file" "$("$BB" head -n 1 "$T/brand_new_file.txt" 2>/dev/null)"

# Extra vi session hitting autoindent/expandtab/showmatch/signals/large-realloc/bare :set/ZX/Q/Ctrl-R/d}/U
python3 -c 'open("vi_big.txt","w").write("    (hello [world {foo}])\n" + "\tindented line\n" + ("x"*60 + "\n")*250)'
python3 "$PTY" --cols 60 --rows 14 --timeout 15 --out "$T/vi4.out" \
	-- "$BB" vi "$T/vi_big.txt" <<'EOF'
sleep 0.12
send :set autoindent expandtab showmatch list
hex 0d
send :set
hex 0d
# Open indented line & insert matching parens to hit showmatching + indent_len + expandtab
send o(abc)
hex 0d
send line2
esc
# Unrecognized cmd, Ctrl-R redraw, bad Z, U undo, join indented, d}, c$, SIGINT, SIGWINCH, SIGTSTP/CONT
send Q
hex 12
send ZX
send UJ
send d}
send u
send Cchanged
esc
sig INT
resize 40 10
sig TSTP
sleep 0.1
sig CONT
sleep 0.1
send :q!
hex 0d
drain 2
EOF
ck "vi extra clusters session" "0" "$(test -s "$T/vi4.out"; echo $?)"

# Less with LESS env var + narrow/wide resize (re_wrap) + backward search + :q
python3 "$PTY" --cols 30 --rows 8 --timeout 10 --env "LESS=-F -M -R -S" --out "$T/less3.out" \
	-- "$BB" less "$T/vi_big.txt" "$T/vi2.txt" <<'EOF'
sleep 0.12
send 10j5b5u5d
resize 60 14
send 10g50%?hello
hex 0d
send -M-m-E-~-S-N
send :n:p:d:q
drain 2
EOF
ck "less LESS-env + re_wrap + :q" "0" "$(test -s "$T/less3.out"; echo $?)"

# ================================================================
# 2. less.c — full pager motions, numeric prefixes, marks, brackets, search, multi-file, flags, save
# ================================================================
"$BB" awk 'BEGIN{
	printf "\033[31mred header { [ (\033[0m\n"
	for(i=1;i<=120;i++) printf "line %03d alpha beta gamma delta epsilon zeta eta theta iota kappa lambda\n", i
	printf ") ] } footer end\n"
}' > "$T/less1.txt"
printf 'second file line 1\nsecond file line 2\n' > "$T/less2.txt"

python3 "$PTY" --cols 50 --rows 12 --timeout 20 --out "$T/less1.out" \
	-- "$BB" less -R -N -M "$T/less1.txt" "$T/less2.txt" <<'EOF'
sleep 0.12
# Motions: j k e y d u space f b w z g G < > % p + numeric prefix (5j, 50%, 10g, 20p)
send jkeeydu fbwzG<g>5j50%10g20p
# Marks: ma G 'a
send maG'a
# Status, repaint, bracket match { ( [ } ) ]
send =rRg{([G})]
# Forward search, repeat, reverse, backward search, numeric prefix search
send g/line 050
hex 0d
send nN?line 010
hex 0d
send nN2/line
hex 0d
# Live flag toggles (-M -m -E -~ -S -N) and queries (_M _m _~ _N _E)
send -M-m-E-~-S-N_M_m_~_N_E
# Resize mid-session
resize 70 18
# Multi-file colon commands: :f :n :p :x :e :d
send :f:n:p:x
send :eless2.txt
hex 0d
send :d
# Save buffer to file (s)
send ssaved_less.txt
hex 0d
# Examine new file (E)
send Eless1.txt
hex 0d
# Quit
send q
drain 2
EOF
ck "less session produced output" "0" "$(test -s "$T/less1.out"; echo $?)"

# less with -F -E -I -S -s -m -~ and piped stdin
printf 'a\n\n\n\nb\nc\n' | python3 "$PTY" --cols 40 --rows 10 --timeout 8 --out "$T/less2.out" \
	-- "$BB" less -I -S -s -m -~ -E <<'EOF'
sleep 0.12
send /B
hex 0d
send q
drain 2
EOF
ck "less piped stdin session" "0" "$(test -s "$T/less2.out"; echo $?)"

# ================================================================
# 3. more.c — interactive paging, search, skip, line number, resize, quit
# ================================================================
python3 "$PTY" --cols 50 --rows 10 --timeout 10 --out "$T/more.out" \
	-- "$BB" more "$T/less1.txt" <<'EOF'
sleep 0.1
send  
hex 0d
send d=
resize 70 15
send q
drain 2
EOF
ck "more interactive session" "0" "$(test -s "$T/more.out"; echo $?)"

# ================================================================
# 4. hexedit.c — cursor nav, hex edit, ascii toggle, page up/down, Ctrl-X save/quit
# ================================================================
python3 -c 'open("hex.bin","wb").write(bytes(range(256))*4)'
python3 "$PTY" --cols 80 --rows 24 --timeout 10 --out "$T/hex.out" \
	-- "$BB" hexedit "$T/hex.bin" <<'EOF'
sleep 0.12
# Arrows right/down/left/up, PgDn, PgUp, Home, End, edit hex byte, Tab to ASCII, type 'Z', Ctrl-X quit
hex 1b5b43 1b5b42 1b5b44 1b5b41 1b5b367e 1b5b357e 1b5b48 1b5b46
send ab
hex 09
send Z
hex 18
drain 2
EOF
ck "hexedit interactive session" "0" "$(test -s "$T/hex.out"; echo $?)"

echo
echo "cov-pty-vi-less-full: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
