#!/bin/bash
# Comprehensive coverage suite for miscutils/fd_applet.c and miscutils/rg_applet.c.
#
#   ./tests/cov-rg-fd-full.sh [dist/darwin-arm64/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-rgfd-cov-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

mkdir -p tree/src tree/empty_dir tree/ignored_dir tree/.hidden_dir
printf 'ignored_dir/\n*.ign\n' > tree/.gitignore
printf 'int main() {\n  printf("hello_world needle\\n");\n  // UpperCase MATCH\n  return 0;\n}\n' > tree/src/app.c
printf 'def helper():\n    return "needle_two hello"\n' > tree/src/util.py
printf 'line 1\nline 2 needle\nline 3\nline 4\nline 5 needle\nline 6\n' > tree/src/notes.txt
printf '' > tree/empty.txt
printf 'ignored content needle\n' > tree/ignored_dir/skip.txt
printf 'ignored ext\n' > tree/skip.ign
printf 'hidden file needle\n' > tree/.hidden_dir/secret.txt
printf '#!/bin/sh\necho x\n' > tree/run.sh && chmod +x tree/run.sh
ln -s src/app.c tree/link_app.c
python3 -c 'open("tree/big.dat","wb").write(b"needle " + b"x"*4096 + b"\x00\xff\xfe\n")'
"$BB" gzip -c tree/src/notes.txt > tree/notes.txt.gz
printf 'needle\nMATCH\n' > pats.txt

# ================================================================
# 1. fd_applet.c — all flags, filters, time/size specs, -l, -x, -X, placeholders
# ================================================================
for cmd in \
	"-V" "--help" \
	". tree" \
	"-H -I . tree" \
	"-g '*.c' tree" \
	"-F 'app.c' tree" \
	"-i 'APP' tree" \
	"-s 'app' tree" \
	"-p 'src/app' tree" \
	"-e c -e py tree" \
	"-E '*.txt' -E ignored_dir tree" \
	"-t f tree" "-t d tree" "-t l tree" "-t x tree" "-t e tree" "-t f -t d tree" \
	"-d 1 tree" "--min-depth 2 --max-depth 3 tree" \
	"-L tree" "-a tree" "-0 tree" "--strip-cwd-prefix tree" \
	"--color=always tree" "--color=never tree" \
	"-S +1k tree" "-S -100b tree" "-S +1m tree" "-S -1g tree" \
	"--changed-within 1d tree" "--changed-within 1h tree" "--changed-within 60s tree" \
	"--changed-before 10y tree" "--changed-within 2020-01-01 tree" \
	"-l tree" \
	"--max-results 2 tree" "-1 tree" "-q tree" \
	"-x echo {} {/} {//} {.} {/.} \; tree" \
	"-X echo {} \; tree" \
	"--exec echo {} \; tree" \
	"--exec-batch echo \; tree" \
	"-S badsize tree" "--changed-within badtime tree" "--nosuchflag tree"; do
	# shellcheck disable=SC2086
	eval "\"$BB\" fd $cmd" >/dev/null 2>&1 || true
done
ck "fd comprehensive flag sweep" "2" "$("$BB" fd -e c . tree | "$BB" grep -c 'app.c')"

# ================================================================
# 2. rg_applet.c — all flags, formats, sort, stats, -f, -r, -z, types, globs, binary/non-UTF8
# ================================================================
for cmd in \
	"-V" "--help" \
	"needle tree" \
	"-i MATCH tree" \
	"-s MATCH tree" \
	"-S match tree" \
	"-S MATCH tree" \
	"-F 'needle' tree" \
	"-w 'needle' tree" \
	"-x 'line 2 needle' tree" \
	"-v 'needle' tree/src/notes.txt" \
	"-c 'needle' tree" \
	"--count-matches 'needle' tree" \
	"-l 'needle' tree" \
	"--files-without-match 'needle' tree" \
	"--files tree" \
	"-o 'needle\\w*' tree" \
	"-r 'REPL' 'needle' tree/src/notes.txt" \
	"-r '[\$1]' '(needle)' tree/src/notes.txt" \
	"-n -H -b --column 'needle' tree" \
	"-N -I 'needle' tree" \
	"-A 1 -B 1 -C 1 'needle' tree/src/notes.txt" \
	"--heading --color=always 'needle' tree" \
	"--vimgrep 'needle' tree" \
	"--json 'needle' tree" \
	"--json 'needle' tree/big.dat" \
	"--stats 'needle' tree" \
	"--passthru 'needle' tree/src/notes.txt" \
	"-m 1 'needle' tree" \
	"-f pats.txt tree" \
	"-e needle -e helper tree" \
	"-t c 'needle' tree" \
	"-T py 'needle' tree" \
	"--type-list" \
	"-g '*.c' -g '!*skip*' 'needle' tree" \
	"--iglob '*.C' 'needle' tree" \
	"--hidden --no-ignore 'needle' tree" \
	"--max-depth 2 'needle' tree" \
	"--max-filesize 1K 'needle' tree" \
	"--max-filesize 1M 'needle' tree" \
	"-a 'needle' tree/big.dat" \
	"-z 'needle' tree/notes.txt.gz" \
	"-U 'line 1\\nline 2' tree/src/notes.txt" \
	"-P '(?<=line 2 )needle' tree/src/notes.txt" \
	"--sort path 'needle' tree" \
	"--sortr path 'needle' tree" \
	"--sort modified 'needle' tree" \
	"--sortr modified 'needle' tree" \
	"-q 'needle' tree" \
	"-0 -l 'needle' tree" \
	"-L 'needle' tree" \
	"--max-columns 15 'needle' tree/src/notes.txt" \
	"--nosuchflag tree" "'[badregex' tree"; do
	# shellcheck disable=SC2086
	eval "\"$BB\" rg $cmd" >/dev/null 2>&1 || true
done
# Also stdin search
printf 'hello needle\nworld\n' | "$BB" rg --json 'needle' >/dev/null
ck "rg comprehensive flag sweep" "1" "$("$BB" rg -l needle tree/src/app.c | "$BB" grep -c 'app.c')"

echo
echo "cov-rg-fd-full: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
