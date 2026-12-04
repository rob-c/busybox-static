#!/bin/sh
# LLM-support checks: discovery (--caps --tools, why), bounded retrieval
# (peek --eol, files, search), editing (replace verbs), state (checkpoint,
# plan), data (csv, file, diffstat) and the structured runner (check).
#
#   ./tests/llm-support.sh dist/darwin-arm64/bin/busybox
#   docker run --rm -v "$PWD:/w:ro" --entrypoint /bin/sh bb-scratch-linux-arm64 \
#       -c 'sh /w/tests/llm-support.sh /w/dist/linux-arm64/bin/busybox'
set -u

BB="${1:-}"
[ -n "$BB" ] || { echo "usage: $0 /path/to/busybox" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 2; }

T="${TMPDIR:-/tmp}/llm-support.$$"
rm -rf "$T"; mkdir -p "$T" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0
fail=0
ck() { # name expected actual
	if [ "$2" = "$3" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
	fi
}
ckc() { # name needle haystack
	case "$3" in
	*"$2"*) pass=$((pass+1)) ;;
	*) fail=$((fail+1)); printf 'FAIL %s: no "%s" in "%s"\n' "$1" "$2" "$3" ;;
	esac
}
ckrc() { # name want command...
	n="$1"; want="$2"; shift 2
	"$@" >/dev/null 2>&1
	got=$?
	if [ "$want" = "$got" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %s: rc %s, want %s\n' "$n" "$got" "$want"
	fi
}

# ---------------------------------------------------------------- discovery
$BB --list | grep -qx files && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL files applet missing'; }
$BB why peek | head -1 | grep -q '^enabled peek' && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL why peek not enabled'; }
$BB why ls | head -1 | grep -q '^enabled ls' && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL why ls not enabled'; }
ckrc 'why absent rc' 1 "$BB" why nosuchapplet-xyz
$BB why -F json peek | grep -q '"state":"enabled"' && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL why json'; }
caps=$($BB --caps --format json)
for f in why check snapshot patchcheck bench column files checkpoint plan file search csv diffstat; do
	printf '%s' "$caps" | grep -q "\"$f\"" && pass=$((pass+1)) || { fail=$((fail+1)); echo "FAIL caps feature $f"; }
done
tools=$($BB --caps --tools)
[ "$(printf '%s\n' "$tools" | wc -l | tr -d ' ')" -ge 24 ] && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL caps tools count'; }
printf '%s\n' "$tools" | grep -q '"name":"files"' && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL caps tools files'; }
printf '%s\n' "$tools" | grep -q '"exit_codes":"0/1/2/3"' && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL caps tools exit codes'; }

# -------------------------------------------------------------------- peek
printf 'a\nb\n' > lf.txt
printf 'a\r\nb\r\n' > crlf.txt
printf 'a\r\nb\n' > mixed.txt
printf 'a' > noeol.txt
ck 'peek --eol lf' 'eol=lf final_newline=true' "$($BB peek --eol lf.txt | head -1 | sed 's/.*version=sha256:[0-9a-f]* //')"
ckc 'peek --eol crlf' 'eol=crlf' "$($BB peek -e crlf.txt | head -1)"
ckc 'peek --eol mixed' 'eol=mixed' "$($BB peek -e mixed.txt | head -1)"
ckc 'peek --eol none' 'eol=none final_newline=false' "$($BB peek -e noeol.txt | head -1)"
ckc 'peek --eol json' '"eol":"crlf"' "$($BB peek -e -f json crlf.txt | head -1)"

# ------------------------------------------------------------------- files
mkdir -p ft/sub
printf 'x\n' > ft/a.txt
printf 'y\n' > ft/sub/b.c
printf 'z\r\n' > ft/c.txt
ck 'files text' 'ft/a.txt
ft/c.txt
ft/sub
ft/sub/b.c' "$($BB files ft)"
ck 'files glob' 'ft/sub/b.c' "$($BB files --glob '*.c' ft)"
ck 'files type d' 'ft/sub' "$($BB files --type d ft)"
ck 'files depth' 'ft/a.txt
ft/c.txt
ft/sub' "$($BB files --max-depth 1 ft)"
ckc 'files sha json' '"sha256":"' "$($BB files --sha256 -f json ft | head -1)"
ckc 'files eol json' '"eol":"crlf"' "$($BB files --eol -f json ft)"
ck 'files after' 'ft/c.txt
ft/sub
ft/sub/b.c' "$($BB files --after ft/a.txt ft)"
ck 'files changed-since future' '' "$($BB files --changed-since 4102444800 ft)"
ckc 'files budget truncates' '"truncated":true' "$($BB files -B 120 -f json ft)"

# -------------------------------------------------------------- checkpoint
mkdir cp && cd cp
printf 'one\n' > f
printf 'two\n' > g
$BB checkpoint save f g --tag v1 >/dev/null 2>&1
ck 'checkpoint list' 'f
g' "$($BB checkpoint list | sed 's/ version=.*//')"
H=$($BB checkpoint list | head -1 | sed 's/.*sha256:\([0-9a-f]*\).*/\1/')
$BB checkpoint diff f >/dev/null; ck 'checkpoint diff same rc' 0 "$?"
printf 'changed\n' > f
$BB checkpoint diff f >/dev/null; ck 'checkpoint diff changed rc' 1 "$?"
$BB checkpoint restore f >/dev/null; ck 'checkpoint restore content' one "$(cat f)"
$BB checkpoint restore f --version "$H" >/dev/null; ck 'checkpoint restore version' one "$(cat f)"
ckc 'checkpoint dry-run' 'would restore' "$($BB checkpoint restore g --dry-run)"
ckc 'checkpoint json' '"version":"sha256:' "$($BB checkpoint list -f json)"
ln -s g l
$BB checkpoint save l >/dev/null 2>&1; ck 'checkpoint refuses non-regular' 1 "$?"
cd ..

# -------------------------------------------------------------------- plan
$BB plan -p plan.tsv add write tests >/dev/null
$BB plan -p plan.tsv add run build >/dev/null
ck 'plan status' 'todo=2 doing=0 done=0 total=2' "$($BB plan -p plan.tsv status)"
ck 'plan next' '1 doing write tests' "$($BB plan -p plan.tsv next)"
$BB plan -p plan.tsv done 1 >/dev/null
ck 'plan status after done' 'todo=1 doing=0 done=1 total=2' "$($BB plan -p plan.tsv status)"
ck 'plan list filter' '1 done write tests' "$($BB plan -p plan.tsv list --status done)"
ckc 'plan status json' '"done":1' "$($BB plan -p plan.tsv status -f json)"
ck 'plan empty rc' 1 "$($BB plan -p empty-plan.tsv next >/dev/null 2>&1; echo $?)"

# ------------------------------------------------------------------ search
mkdir -p st/sub
printf 'alpha\nbeta\nalpha beta\n' > st/a.txt
printf 'gamma\nalpha\n' > st/sub/b.txt
printf 'x\0alpha' > st/bin.dat
ck 'search text' 'st/a.txt:1:alpha
--
st/a.txt:3:alpha beta
st/sub/b.txt:2:alpha' "$($BB search alpha st)"
ck 'search -l' 'st/a.txt
st/sub/b.txt' "$($BB search -l alpha st)"
ck 'search -c' 'st/a.txt:2
st/sub/b.txt:1' "$($BB search -c alpha st)"
ckc 'search -C' 'st/a.txt-1-alpha' "$($BB search -C 1 beta st)"
ck 'search -F' 'st/a.txt:3:alpha beta' "$($BB search -F 'alpha b' st)"
ck 'search glob' 'st/sub/b.txt:1:gamma' "$($BB search --glob '*.txt' gamma st)"
ck 'search no match rc' 1 "$($BB search zzzz st >/dev/null 2>&1; echo $?)"
ckc 'search json' '"matches":3' "$($BB search -f json alpha st | tail -1)"
ckc 'search max' '"truncated":true' "$($BB search --max-matches 1 -f json alpha st | tail -1)"

# --------------------------------------------------------------------- csv
printf 'name,qty,note\nwidget,2,"a, b"\ngadget,5,"line1\nline2"\n' > t.csv
ck 'csv text' 'name	qty	note
widget	2	a, b
gadget	5	line1
line2' "$($BB csv t.csv)"
ck 'csv json header' '{"name":"widget","qty":"2","note":"a, b"}' "$($BB csv -H -f json t.csv | head -1)"
ck 'csv columns name' '{"name":"widget","qty":"2"}' "$($BB csv -H -c qty,name -f json t.csv | head -1)"
ckc 'csv embedded newline' '"note":"line1\nline2"' "$($BB csv -H -f json t.csv | tail -1)"

# -------------------------------------------------------------------- file
: > empty.bin
printf '\211PNG\015\012\032\012xxxx' > p.png
printf 'BZh9' > z.bz2
printf 'hello\r\n' > crlf.txt
ck 'file empty' 'empty.bin: empty' "$($BB file empty.bin)"
ck 'file png' 'p.png: PNG image data' "$($BB file p.png)"
ck 'file bzip2' 'z.bz2: bzip2 compressed data' "$($BB file z.bz2)"
ck 'file crlf text' 'crlf.txt: ASCII text, CRLF line endings' "$($BB file crlf.txt)"
ck 'file mime' 'image/png' "$($BB file -b --mime p.png)"
ckc 'file json' '"mime":"image/png"' "$($BB file -f json p.png)"
$BB file "$BB" | grep -qE 'ELF|Mach-O' && pass=$((pass+1)) || { fail=$((fail+1)); echo 'FAIL file self'; }

# ---------------------------------------------------------------- diffstat
printf 'a\nb\nc\n' > d1
printf 'a\nB\nc\nd\n' > d2
$BB diff -u d1 d2 > d.patch
ck 'diffstat text' 'd2 +2 -1
total +2 -1 files=1' "$($BB diffstat d.patch)"
ckc 'diffstat json' '"added":2,"removed":1' "$($BB diffstat -f json d.patch)"
ck 'diffstat pipe' 'd2 +2 -1
total +2 -1 files=1' "$($BB diff -u d1 d2 | $BB diffstat)"

# ----------------------------------------------------------- replace verbs
printf 'one\ntwo\nthree\n' > rp.txt
$BB replace rp.txt --lines 2:2 --with 'TWO
' >/dev/null
ck 'replace --lines' 'one
TWO
three' "$(cat rp.txt)"
$BB replace rp.txt --delete-lines 2:2 >/dev/null
ck 'replace --delete-lines' 'one
three' "$(cat rp.txt)"
$BB replace rp.txt --insert-before three --text 'two
' >/dev/null
ck 'replace --insert-before' 'one
two
three' "$(cat rp.txt)"
printf 'X\n' > w.txt
printf 'a\nb\nc\n' > rp2.txt
$BB replace rp2.txt --lines 1:2 --with-file w.txt >/dev/null
ck 'replace --with-file' 'X
c' "$(cat rp2.txt)"

# ------------------------------------------------------------------- check
printf 'a | echo hi | 0 | hi\nb | echo no | 0 | yes\n' > cases.txt
ck 'check --list' 'a
b' "$($BB check -f cases.txt --list)"
ck 'check --only' 'ok   a
total=1 passed=1 failed=0' "$($BB check -f cases.txt --only a)"
ckc 'check json duration' '"duration_ms":' "$($BB check -f cases.txt -F json)"

echo
echo "==== $pass passed, $fail failed ===="
[ "$fail" -eq 0 ]
