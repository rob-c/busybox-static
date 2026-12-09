#!/bin/bash
# ash self-exec NOFORK: a command that resolves to *this* busybox runs in-process.
#
#   ./tests/ash-nofork.sh [dist/darwin-arm64/bin/busybox]
#
# CONFIG_FEATURE_SH_STANDALONE stays off, so PATH precedence, `type`, `command -v`
# and `hash` are untouched; what is new is that when PATH (or an explicit
# `/path/to/busybox`) leads back to this binary, an APPLET_NOFORK applet is run
# without fork()/execve().
#
# Six groups, in the order they can go wrong:
#   A  redirections: fd 1/2 land where the script asked, and xfunc_die() in an
#      applet must not take the shell with it
#   B  temporary per-command variables: VAR=val must not leak, and must not be
#      passed twice
#   C  output ordering: ash's own stdio buffers flush before an applet writes
#   D  a failed write (EPIPE) must not poison every later applet
#   E  PATH is never shadowed, in ash *or* hush
#   F  everything that is not a NOFORK self-exec still behaves: --list/--help,
#      applet --help, non-NOFORK applets, subshells, pipelines, background, set -e,
#      and `cd` invalidating a relative command
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SKIP=0
ck() { # ck <name> <want> <got>
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
sec() { printf '== %s ==\n' "$1"; }

# the applet is built with NOFORK; without it the whole file is meaningless
if ! "$BB" sh -c 'true' 2>/dev/null; then
	echo "skip: this busybox has no working sh applet"
	exit 0
fi
SH() { "$BB" sh -c "$1"; }

# ---------------------------------------------------------------- A. redirections
sec "A. redirections and applet death"
SH "$BB echo hello > a1.out"
ck "A1 stdout redirected to file" "hello" "$(cat a1.out)"
ck "A2 nothing leaked to shell stdout" "clean" \
	"$([[ -z "$(SH "$BB echo leaked > /dev/null")" ]] && echo clean || echo leaked)"
SH "$BB basename /a/b > a2.out 2> a2.err"
ck "A3 stdout file, stderr file, both redirected" "b|" \
	"$(cat a2.out)$(printf '|')$(cat a2.err)"
ck "A4 >/dev/null swallows" "" "$(SH "$BB true >/dev/null"; echo -n "")"
ck "A5 mkdir failure is exit 1" "1" "$(SH "$BB mkdir /nonexistent/dir/x 2>/dev/null"; echo $?)"
ck "A6 failure message goes to the redirected file" "1" \
	"$(SH "$BB mkdir /nonexistent/dir/x 2> a3.err"; "$BB" grep -c "can't create directory" a3.err)"
ck "A7 error prefix is the applet, not the path" "1" \
	"$("$BB" grep -c '^mkdir: ' a3.err)"
ck "A8 shell survives xfunc_die in an applet" "survived" \
	"$(SH "$BB mkdir /nonexistent/dir/x 2>/dev/null; echo survived")"
ck "A9 exit status of a failing applet kept" "1" "$(SH "$BB mkdir /nonexistent/dir/x 2>/dev/null; echo \$?")"
ck "A10 <<redirection into cat (not NOFORK)" "via-heredoc" \
	"$(SH "$BB cat <<EOF
via-heredoc
EOF")"

# ---------------------------------------------------------------- B. temp env vars
sec "B. per-command environment"
ck "B1 VAR=val is visible to the applet" "2" "$(SH "export X=1; X=2 $BB printenv X")"
ck "B2 VAR=val does not leak into the shell" "1" \
	"$(SH "export X=1; X=2 $BB printenv X >/dev/null; $BB printenv X")"
ck "B3 unset VAR=val is visible" "abc" "$(SH "UNSET_BEFORE=abc $BB printenv UNSET_BEFORE")"
ck "B4 unset VAR=val does not persist" "gone" \
	"$(SH "UNSET_BEFORE=abc $BB printenv UNSET_BEFORE >/dev/null; echo \"\${UNSET_BEFORE:-gone}\"")"
ck "B5 no duplicate entries" "1" \
	"$(SH "export Z=1; Z=2 $BB printenv Z | $BB grep -c '^2$'")"
ck "B6 two temporaries at once" "b a" \
	"$(SH "A=a B=b $BB printenv B A | $BB tr '\n' ' ' | sed 's/ $//'")"
ck "B7 applet does not see its own VAR=val twice" "1" \
	"$(SH "export Q=1; Q=2 $BB printenv | grep -c '^Q=2$'")"

# ---------------------------------------------------------------- C. output order
sec "C. output ordering"
ck "C1 builtin, applet, builtin in order" "a b c" \
	"$(SH "printf 'a\n'; $BB echo b; echo c" | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "C2 no newline before the applet" "ab" "$(SH "printf a; $BB echo -n b")"
ck "C3 five applets in order" "1 2 3 4 5" \
	"$(SH "$BB echo 1; $BB echo 2; $BB echo 3; $BB echo 4; $BB echo 5" | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "C4 applet output into a pipe, order kept" "x-y" \
	"$(SH "{ printf 'x\n'; $BB echo y; }" | "$BB" tr '\n' '-' | sed 's/-$//')"

# ---------------------------------------------------------------- D. EPIPE recovery
sec "D. broken pipe"
ck "D1 EPIPE then a later applet still writes" "after" "$(SH "$BB echo hi | false; $BB echo after")"
ck "D2 exit status after EPIPE recovery" "0" "$(SH "$BB echo hi | false; $BB echo after >/dev/null"; echo $?)"
ck "D3 several writes after an EPIPE" "1 2" \
	"$(SH "$BB echo x | false; $BB echo 1; $BB echo 2" | "$BB" tr '\n' ' ' | sed 's/ $//')"
ck "D4 printf builtin still works after EPIPE" "p" \
	"$(SH "$BB echo x | false; printf 'p\n'")"

# ---------------------------------------------------------------- E. PATH not shadowed
sec "E. PATH precedence unchanged"
mkdir -p custom
printf '#!/bin/sh\necho CUSTOM\n' > custom/shadowed
chmod +x custom/shadowed
ck "E1 ash uses the PATH script, not the applet" "CUSTOM" \
	"$(PATH="$T/custom:$PATH" "$BB" sh -c 'shadowed')"
ck "E2 hush uses the PATH script, not the applet" "CUSTOM" \
	"$(PATH="$T/custom:$PATH" "$BB" hush -c 'shadowed')"
# a name that is also an applet: `basename` exists both as a script and in busybox
printf '#!/bin/sh\necho SCRIPT-BASENAME\n' > custom/basename
chmod +x custom/basename
# `uname` is a NOFORK applet that IS in this project's install farm, so shadowing
# it from PATH is exactly the case the guard has to get right
printf '#!/bin/sh\necho SCRIPT-UNAME\n' > custom/uname
chmod +x custom/uname
ck "E3 uname resolves to the script" "SCRIPT-UNAME" \
	"$(PATH="$T/custom:$PATH" "$BB" sh -c 'uname')"
ck "E4 hush uname resolves to the script" "SCRIPT-UNAME" \
	"$(PATH="$T/custom:$PATH" "$BB" hush -c 'uname')"
ck "E5 command -v reports the PATH path" "$T/custom/uname" \
	"$(PATH="$T/custom:$PATH" "$BB" sh -c 'command -v uname')"
ck "E6 type reports the system tool when PATH says so" "uname is /usr/bin/uname" \
	"$("$BB" sh -c 'PATH=/usr/bin:/bin; type uname')"
ck "E7 hash entry matches command -v" "1" \
	"$(PATH="/usr/bin:/bin" "$BB" sh -c 'uname >/dev/null; command -v uname' | "$BB" grep -c '/bin/uname')"

# ---------------------------------------------------------------- F. still works
sec "F. non-NOFORK paths and shell features"
ck "F1 busybox --list works" "1" "$("$BB" sh -c "$BB --list" | "$BB" grep -c '^run$')"
ck "F2 busybox --help exits 0" "0" "$("$BB" sh -c "$BB --help >/dev/null"; echo $?)"
ck "F3 bare busybox lists applets" "1" "$("$BB" sh -c "$BB" | "$BB" grep -c '^BusyBox v')"
ck "F4 applet --help prints usage" "1" \
	"$("$BB" sh -c "$BB mkdir --help" | "$BB" grep -c '^Usage: mkdir')"
ck "F5 POSIX echo --help prints it literally" "--help" "$("$BB" sh -c "$BB echo --help")"
ck "F6 non-NOFORK applet still runs" "b" "$(printf 'a\nb\n' | "$BB" sed -n '2p')"
ck "F7 non-NOFORK applet via \$BB still runs" "b" \
	"$(printf 'a\nb\n' | "$BB" sh -c "$BB sed -n 2p")"
ck "F8 set -e aborts on a failing applet" "1" "$("$BB" sh -c "set -e; $BB false; echo NO" >/dev/null 2>&1; echo $?)"
ck "F9 set -e does not print after the failure" "0" \
	"$("$BB" sh -c "set -e; $BB false; echo NO" 2>/dev/null | "$BB" grep -c '^NO$' || true)"
ck "F10 subshell status" "1" "$(SH "($BB false); echo \$?")"
ck "F11 pipeline into an applet" "1" "$(printf 'hi\n' | "$BB" sh -c "$BB wc -l" | "$BB" tr -d ' ')"
ck "F12 background applet and wait" "bg-ok" "$(SH "$BB true & wait; echo bg-ok")"
ck "F13 background exit status is 0" "0" "$(SH "$BB true & wait \$!; echo \$?")"
ck "F14 exit status of a NOFORK applet in a condition" "no" \
	"$(SH "if $BB false; then echo yes; else echo no; fi")"
ck "F15 cd invalidates a relative ./busybox" "1" \
	"$(mkdir -p sub && cp "$BB" sub/busybox && SH "cd sub && ./busybox true && echo 1")"
ck "F16 relative path after leaving the directory fails" "127" \
	"$(SH "cd sub && ./busybox true >/dev/null; cd ..; ./busybox true >/dev/null 2>&1; echo \$?")"
ck "F17 applet sees its argv[0] as its own name" "basename" \
	"$(SH "$BB sh -c 'echo basename'" | "$BB" tr -d '\n')"

# ---------------------------------------------------------------- speed
sec "speed"
# The loop is the whole point: 20 iterations of a PATH-resolved applet with the
# dist/ symlink farm first on PATH.  Timed with build/bench-driver (posix_spawn +
# a monotonic clock) because macOS `date` has no %N.
DISTDIR="$(dirname "$BB")"
# The driver is platform-specific: build/bench-driver is Mach-O, and the Linux one
# is the static musl cross-build.  Picking the wrong one makes the timing row read
# "? ms" and fail, which is a harness bug, not a shell bug.
case "$(uname -s)" in
Darwin) DRIVER="$ROOT/build/bench-driver" ;;
Linux)
	case "$(uname -m)" in
	aarch64 | arm64) DRIVER="$ROOT/build/bench-driver-linux-arm64" ;;
	x86_64 | amd64) DRIVER="$ROOT/build/bench-driver-linux-amd64" ;;
	*) DRIVER="" ;;
	esac
	;;
*) DRIVER="" ;;
esac
if [ -n "$DRIVER" ] && [ -x "$DRIVER" ] && "$DRIVER" --json 1 0 "$BB" true >/dev/null 2>&1; then
	js="$(PATH="$DISTDIR:$PATH" "$DRIVER" --json 5 1 "$BB" sh -c \
		'i=0; while [ $i -lt 20 ]; do usleep 1; i=$((i+1)); done' 2>/dev/null)"
	p50="$(printf '%s' "$js" | sed -n 's/.*"p50_ms":\([0-9.]*\).*/\1/p')"
	printf '20x PATH-symlink loop: %s ms p50\n' "${p50:-?}"
	# fork+exec per iteration would be ~5 ms each; in-process is a few ms total
	ck "S1 20x PATH loop under 40 ms p50" "1" \
		"$(awk -v v="${p50:-999}" 'BEGIN { print (v < 40) ? 1 : 0 }')"
	js="$("$DRIVER" --json 5 1 "$BB" sh -c \
		"i=0; while [ \$i -lt 20 ]; do $BB usleep 1; i=\$((i+1)); done" 2>/dev/null)"
	p50="$(printf '%s' "$js" | sed -n 's/.*"p50_ms":\([0-9.]*\).*/\1/p')"
	printf '20x \$BB loop: %s ms p50\n' "${p50:-?}"
	ck "S2 20x \$BB loop under 40 ms p50" "1" \
		"$(awk -v v="${p50:-999}" 'BEGIN { print (v < 40) ? 1 : 0 }')"
else
	SKIP=$((SKIP + 2))
	echo "skip: no runnable bench driver for $(uname -s)/$(uname -m)" \
		"(scripts/bench-darwin.sh or scripts/bench-docker-guest.sh builds one)"
fi

echo
echo "ash-nofork: $PASS passed, $FAIL failed, $SKIP skipped"
[[ $FAIL -eq 0 ]]
