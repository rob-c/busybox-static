#!/bin/bash
# Liveness gate: a command must not block forever on a file the working tree
# gave it. Two shipped bugs came from exactly that:
#
#   * `grep -r PATTERN .` opened a FIFO found during the walk and waited for a
#     writer - forever, because fopen() on a FIFO blocks. A repository can
#     contain a FIFO, and `grep -r /dev` certainly does.
#   * `plan list` read `.busybox-agent/plan.tsv` with fopen(): as a FIFO it
#     blocked, as a symlink to /dev/zero it spun and grew past 600 MB.
#
# Every case here runs under a hard timeout and must finish well inside it.
#
#   ./tests/liveness-no-block.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-live-XXXXXX")" || exit 1
trap 'chmod -R u+rwX "$T" 2>/dev/null; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
# bounded NAME SECONDS CMD... -> must finish inside SECONDS
bounded() {
	local name="$1" secs="$2"; shift 2
	timeout "$secs" "$@" </dev/null >/dev/null 2>&1
	local rc=$?
	if [ $rc -eq 124 ] || [ $rc -eq 143 ]; then
		FAIL=$((FAIL + 1)); printf 'FAIL %-42s blocked (> %ss)\n' "$name" "$secs"
	else
		PASS=$((PASS + 1))
	fi
}

# ---------------------------------------------------------------------------
echo "== grep -r must skip a FIFO instead of blocking on it =="
G="$T/gi"
mkdir -p "$G/sub"
printf 'needle\n' >"$G/keep.txt"
printf 'needle\n' >"$G/sub/x.txt"
mkfifo "$G/pipe.fifo"
ln -s pipe.fifo "$G/link_to_fifo"
bounded "grep.r_fifo" 6 "$BB" grep -r needle "$G"
bounded "grep.rl_fifo" 6 "$BB" grep -rl needle "$G"
bounded "grep.rc_fifo" 6 "$BB" grep -rc needle "$G"
bounded "grep.R_fifo" 6 "$BB" grep -R needle "$G"
bounded "grep.r_dir_rg" 6 "$BB" rg needle "$G"
# ... and the real matches must still be found.
OUT="$("$BB" grep -rl needle "$G" 2>/dev/null | "$BB" sort | tr '\n' ' ')"
case "$OUT" in
*keep.txt*) PASS=$((PASS + 1)) ;;
*) FAIL=$((FAIL + 1)); printf 'FAIL %-42s got [%s]\n' "grep.r_still_matches" "$OUT" ;;
esac
# A path the user named explicitly is still read whatever it is (POSIX).
bounded "grep.explicit_device_ok" 6 "$BB" grep needle /dev/null

# ---------------------------------------------------------------------------
echo "== plan must refuse a plan file that is not a bounded regular file =="
P="$T/plan"
mkdir -p "$P/.busybox-agent"
mkfifo "$P/.busybox-agent/plan.tsv"
bounded "plan.fifo_blocks_not" 6 env -C "$P" "$BB" plan list
bounded "plan.fifo_next_not" 6 env -C "$P" "$BB" plan next
rm -f "$P/.busybox-agent/plan.tsv"
ln -s /dev/zero "$P/.busybox-agent/plan.tsv"
bounded "plan.devzero_blocks_not" 6 env -C "$P" "$BB" plan list
bounded "plan.devzero_next_not" 6 env -C "$P" "$BB" plan next
rm -f "$P/.busybox-agent/plan.tsv"
ln -s /etc/hosts "$P/.busybox-agent/plan.tsv"
bounded "plan.symlink_blocks_not" 6 env -C "$P" "$BB" plan list
rm -f "$P/.busybox-agent/plan.tsv"
printf '1\ttodo\tstill works\n' >"$P/.busybox-agent/plan.tsv"
OUT="$(env -C "$P" "$BB" plan list 2>/dev/null)"
case "$OUT" in
*"still works"*) PASS=$((PASS + 1)) ;;
*) FAIL=$((FAIL + 1)); printf 'FAIL %-42s got [%s]\n' "plan.regular_file_still_reads" "$OUT" ;;
esac

# ---------------------------------------------------------------------------
echo "== a FIFO named on the command line: agent applets refuse, filters block =="
# The belt's own applets promise a bounded read or an atomic replace, so a
# non-regular file is refused in milliseconds. The classic filters (cat, sed,
# awk, od, hexdump, strings, diff, cmp) keep POSIX behaviour: naming a FIFO
# blocks until a writer appears, and that is what a pipeline depends on.
NF="$T/named"
mkdir -p "$NF"
mkfifo "$NF/p.fifo"
printf '{"a":1}' >"$NF/s.json"
printf 'a: 1\n' >"$NF/s.yaml"
printf 'a = 1\n' >"$NF/s.toml"
printf '<r><a>1</a></r>' >"$NF/s.xml"
printf 'needle\n' >"$NF/k.txt"
for c in \
	"peek p.fifo" \
	"json -f p.fifo" \
	"yaml -f p.fifo" \
	"toml -f p.fifo" \
	"xml -f p.fifo" \
	"gron p.fifo" \
	"bat --plain p.fifo" \
	"yq . p.fifo" \
	"mlr cat p.fifo" \
	"replace p.fifo --old n --new x --dry-run" \
	"writefile p.fifo --content hi" \
	"sd n x p.fifo" \
	"outline p.fifo" \
	"check -f p.fifo"
do
	# shellcheck disable=SC2086
	bounded "named.${c%% *}" 6 env -C "$NF" "$BB" $c
done
# ... and the writers still work on a regular file, leaving the FIFO alone.
env -C "$NF" "$BB" writefile k.txt --content replaced >/dev/null 2>&1
ck_write="$(cat "$NF/k.txt")"
case "$ck_write" in
replaced) PASS=$((PASS + 1)) ;;
*) FAIL=$((FAIL + 1)); printf 'FAIL %-42s got [%s]\n' "named.writefile_regular_ok" "$ck_write" ;;
esac
[ -p "$NF/p.fifo" ] && PASS=$((PASS + 1)) || { FAIL=$((FAIL + 1)); printf 'FAIL %-42s\n' "named.fifo_not_replaced"; }
# The classic filters keep POSIX behaviour on a named FIFO (they block like cat)
# but must still work on a regular file. Note: no `x` helper here - an undefined
# `x` resolves to /opt/X11/bin/x, which waits for a display and hangs the suite.

# ---------------------------------------------------------------------------
echo "== other recursive readers on the same tree =="
for applet in "fd . $G" "files $G" "scc $G" "codestat $G" "search needle $G" "strings $G/keep.txt"; do
	# shellcheck disable=SC2086
	bounded "reader.${applet%% *}" 8 "$BB" $applet
done
bounded "tar.creates_over_fifo" 8 "$BB" tar -cf "$T/out.tar" "$G"
bounded "diff.recursive_over_fifo" 8 "$BB" diff -r "$G" "$G/sub"

echo
echo "liveness-no-block: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
