#!/usr/bin/env bash
# tests/rgb-all-tools.sh — Cross-platform verification that all upgraded BusyBox
# tools emit 24-bit RGB truecolor by default (when enabled via TTY, --color=always,
# BB_COLOR=always/rgb, or global `busybox --color=rgb`), stay plain when piped
# in default auto mode or under BB_COLOR=never / NO_COLOR / --no-color, and
# downgrade cleanly under BB_COLOR=16.
set -u

BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d /tmp/rgb-all-tools-XXXXXX)"
cleanup() {
	rm -rf "$TMP"
}
trap cleanup EXIT

check() {
	local name="$1"; shift
	if eval "$@"; then
		printf "  PASS  %s\n" "$name"
		PASS=$((PASS + 1))
	else
		printf "  FAIL  %s\n" "$name"
		FAIL=$((FAIL + 1))
	fi
}

echo "=== All-tools 24-bit RGB suite ($BB) ==="

# Fixtures
mkdir -p "$TMP/dir/sub"
printf 'alpha\nbeta\ngamma\n' > "$TMP/a.txt"
printf 'alpha\nBETA\ngamma\ndelta\n' > "$TMP/b.txt"
printf 'int main(void) { return 42; }\n' > "$TMP/code.c"
printf '{"name":"busybox","ok":true,"n":7,"empty":null}\n' > "$TMP/doc.json"
printf 'name: busybox\nok: true\nn: 7\n' > "$TMP/doc.yml"
printf '#!/bin/sh\necho hi\n' > "$TMP/dir/run.sh"
chmod 755 "$TMP/dir/run.sh"
printf 'archive' > "$TMP/dir/pkg.tar.gz"
ln -s /nonexistent_broken "$TMP/dir/broken"

# 1. ls
check "ls --color=always emits 24-bit RGB"         '"$BB" ls --color=always "$TMP/dir" | grep -q "38;2;"'
check "ls BB_COLOR=never emits plain"              '! BB_COLOR=never "$BB" ls "$TMP/dir" | grep -q "$(printf "\033")"'
check "ls BB_COLOR=16 emits 16-color without RGB"  'OUT="$(BB_COLOR=16 "$BB" ls "$TMP/dir")"; printf "%s" "$OUT" | grep -q "$(printf "\033")\["; ! printf "%s" "$OUT" | grep -q "38;2;"'

# 2. tree
check "tree --color=always emits 24-bit RGB"       '"$BB" tree --color=always "$TMP/dir" | grep -q "38;2;"'
check "tree piped default emits plain"             '! "$BB" tree "$TMP/dir" | grep -q "$(printf "\033")"'

# 3. rg
check "rg --color=always emits 24-bit RGB"         '"$BB" rg --color=always -n beta "$TMP/a.txt" | grep -q "38;2;"'
check "rg BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" rg -n beta "$TMP/a.txt" | grep -q "38;2;"'
check "rg piped default emits plain"               '! "$BB" rg -n beta "$TMP/a.txt" | grep -q "$(printf "\033")"'

# 4. fd
check "fd --color=always emits 24-bit RGB"         '"$BB" fd --color=always . "$TMP/dir" | grep -q "38;2;"'
check "fd BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" fd . "$TMP/dir" | grep -q "38;2;"'
check "fd piped default emits plain"               '! "$BB" fd . "$TMP/dir" | grep -q "$(printf "\033")"'

# 5. bat
check "bat --color=always emits 24-bit RGB"        '"$BB" bat --color=always -n "$TMP/code.c" | grep -q "38;2;"'
check "bat BB_COLOR=rgb emits 24-bit RGB"          'BB_COLOR=rgb "$BB" bat -n "$TMP/code.c" | grep -q "38;2;"'
check "bat piped default emits plain"              '! "$BB" bat -p "$TMP/code.c" | grep -q "$(printf "\033")"'

# 6. difft
check "difft --color=always emits 24-bit RGB"      '("$BB" difft --color=always "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "38;2;"'
check "difft BB_COLOR=rgb emits 24-bit RGB"        '(BB_COLOR=rgb "$BB" difft "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "38;2;"'
check "difft piped default emits plain"            '! ("$BB" difft "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "$(printf "\033")"'

# 7. gron
check "gron -c emits 24-bit RGB"                   '"$BB" gron -c "$TMP/doc.json" | grep -q "38;2;"'
check "gron BB_COLOR=rgb emits 24-bit RGB"         'BB_COLOR=rgb "$BB" gron "$TMP/doc.json" | grep -q "38;2;"'
check "gron piped default emits plain"             '! "$BB" gron "$TMP/doc.json" | grep -q "$(printf "\033")"'

# 8. diff
check "diff --color=always emits 24-bit RGB"       '("$BB" diff --color=always -u "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "38;2;"'
check "diff BB_COLOR=rgb emits 24-bit RGB"         '(BB_COLOR=rgb "$BB" diff -u "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "38;2;"'
check "diff piped default emits plain"             '! ("$BB" diff -u "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "$(printf "\033")"'

# 9. grep
check "grep --color=always emits 24-bit RGB"       '"$BB" grep --color=always -n beta "$TMP/a.txt" | grep -q "38;2;"'
check "grep --color=always -F emits 24-bit RGB"    '"$BB" grep --color=always -F beta "$TMP/a.txt" | grep -q "38;2;"'
check "grep BB_COLOR=rgb emits 24-bit RGB"         'BB_COLOR=rgb "$BB" grep -n beta "$TMP/a.txt" | grep -q "38;2;"'
check "grep piped default emits plain"             '! "$BB" grep -n beta "$TMP/a.txt" | grep -q "$(printf "\033")"'

# 10. git diff
check "git diff --color=always emits 24-bit RGB"   '("$BB" git diff --no-index --color=always "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "38;2;"'
check "git diff BB_COLOR=rgb emits 24-bit RGB"     '(BB_COLOR=rgb "$BB" git diff --no-index "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "38;2;"'
check "git diff piped default emits plain"         '! ("$BB" git diff --no-index "$TMP/a.txt" "$TMP/b.txt" || true) | grep -q "$(printf "\033")"'

# 11. jq
check "jq BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" jq . "$TMP/doc.json" | grep -q "38;2;"'
check "jq global --no-color emits plain"           '! BB_COLOR=rgb "$BB" --no-color jq . "$TMP/doc.json" | grep -q "$(printf "\033")"'

# 12. yq
check "yq BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" yq . "$TMP/doc.yml" | grep -q "38;2;"'
check "yq piped default emits plain"               '! "$BB" yq . "$TMP/doc.yml" | grep -q "$(printf "\033")"'

# 13. prof
check "prof stat BB_COLOR=rgb emits 24-bit RGB"    'BB_COLOR=rgb "$BB" prof stat -p $$ | grep -q "38;2;"'
check "prof stat piped default emits plain"        '! "$BB" prof stat -p $$ | grep -q "$(printf "\033")"'
check "prof heat BB_COLOR=rgb emits 24-bit RGB"    'BB_COLOR=rgb "$BB" prof heat -i 100 -s 1 | grep -q "38;2;"'

# 14. blueteam & redteam
check "blueteam BB_COLOR=rgb emits 24-bit RGB"     '(BB_COLOR=rgb "$BB" blueteam ioc || true) | grep -q "38;2;"'
check "blueteam piped default emits plain"         '! ("$BB" blueteam ioc || true) | grep -q "$(printf "\033")"'
check "redteam BB_COLOR=rgb emits 24-bit RGB"      '(BB_COLOR=rgb "$BB" redteam recon || true) | grep -q "38;2;"'

# 15. ports / ss / ifconfig / ip / lsof
check "ports BB_COLOR=rgb emits 24-bit RGB"        'BB_COLOR=rgb "$BB" ports | grep -q "38;2;"'
check "ss BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" ss -a | grep -q "38;2;"'
check "ifconfig BB_COLOR=rgb emits 24-bit RGB"     'BB_COLOR=rgb "$BB" ifconfig | grep -q "38;2;"'
check "ip addr BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" ip addr | grep -q "38;2;"'
check "lsof BB_COLOR=rgb emits 24-bit RGB"         'BB_COLOR=rgb "$BB" lsof | head -n 5 | grep -q "38;2;"'

# 16. strace
check "strace BB_COLOR=rgb emits 24-bit RGB"       'BB_COLOR=rgb "$BB" strace -- "$BB" true 2>&1 | grep -q "38;2;"'

# 17. Global busybox --color=rgb & --no-color flags
check "global busybox --color=rgb rg emits RGB"    '"$BB" --color=rgb rg -n beta "$TMP/a.txt" | grep -q "38;2;"'
check "global busybox --no-color overrides env"    '! BB_COLOR=rgb "$BB" --no-color rg -n beta "$TMP/a.txt" | grep -q "$(printf "\033")"'

# 18. Native RGB in find, git status/log/branch
check "find BB_COLOR=rgb emits ls-equivalent RGB"  'BB_COLOR=rgb "$BB" find "$TMP/dir" | grep -q "38;2;"'
check "find piped default emits plain"             '! "$BB" find "$TMP/dir" | grep -q "$(printf "\033")"'
mkdir -p "$TMP/repo"
"$BB" git -C "$TMP/repo" init >/dev/null 2>&1 || true
printf 'hello\n' > "$TMP/repo/f.txt"
"$BB" git -C "$TMP/repo" add f.txt >/dev/null 2>&1 || true
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t \
	"$BB" git -C "$TMP/repo" commit -m "init" >/dev/null 2>&1 || true
check "git status BB_COLOR=rgb emits 24-bit RGB"   'BB_COLOR=rgb "$BB" git -C "$TMP/repo" status | grep -q "38;2;"'
check "git log BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" git -C "$TMP/repo" log -n 1 | grep -q "38;2;"'
check "git branch BB_COLOR=rgb emits 24-bit RGB"   'BB_COLOR=rgb "$BB" git -C "$TMP/repo" branch | grep -q "38;2;"'

# 19. Universal auto-RGB wrapper across system, fs, net, binary, checksum & code tools
check "df BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" df -h . | grep -q "38;2;"'
check "df piped default emits plain"               '! "$BB" df -h . | grep -q "$(printf "\033")"'
check "du BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" du -sh "$TMP/dir" | grep -q "38;2;"'
check "stat BB_COLOR=rgb emits 24-bit RGB"         'BB_COLOR=rgb "$BB" stat "$TMP/code.c" | grep -q "38;2;"'
check "file BB_COLOR=rgb emits 24-bit RGB"         'BB_COLOR=rgb "$BB" file "$TMP/code.c" | grep -q "38;2;"'
check "ps BB_COLOR=rgb emits 24-bit RGB"           'BB_COLOR=rgb "$BB" ps | head -n 5 | grep -q "38;2;"'
check "ps piped default emits plain"               'OUT="$("$BB" ps | head -n 5)"; ! printf "%s" "$OUT" | grep -q "$(printf "\033")"'
check "mount BB_COLOR=rgb emits 24-bit RGB"        'BB_COLOR=rgb "$BB" mount | head -n 5 | grep -q "38;2;"'
check "env BB_COLOR=rgb emits 24-bit RGB"          'BB_COLOR=rgb "$BB" env | head -n 5 | grep -q "38;2;"'
check "printenv BB_COLOR=rgb emits 24-bit RGB"     'BB_COLOR=rgb "$BB" printenv | head -n 5 | grep -q "38;2;"'
check "sha256sum BB_COLOR=rgb emits 24-bit RGB"    'BB_COLOR=rgb "$BB" sha256sum "$TMP/code.c" | grep -q "38;2;"'
check "sha256sum piped default emits plain"        '! "$BB" sha256sum "$TMP/code.c" | grep -q "$(printf "\033")"'
check "md5sum BB_COLOR=rgb emits 24-bit RGB"       'BB_COLOR=rgb "$BB" md5sum "$TMP/code.c" | grep -q "38;2;"'
check "hexdump BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" hexdump -C "$TMP/code.c" | grep -q "38;2;"'
check "xxd BB_COLOR=rgb emits 24-bit RGB"          'BB_COLOR=rgb "$BB" xxd "$TMP/code.c" | grep -q "38;2;"'
check "bininfo BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" bininfo "$BB" | grep -q "38;2;"'
check "ipcalc BB_COLOR=rgb emits 24-bit RGB"       'BB_COLOR=rgb "$BB" ipcalc -bnm 192.168.1.1/24 | grep -q "38;2;"'
check "scc BB_COLOR=rgb emits 24-bit RGB"          'BB_COLOR=rgb "$BB" scc "$TMP/code.c" | grep -q "38;2;"'
check "diffstat BB_COLOR=rgb emits 24-bit RGB"     '"$BB" diff -u "$TMP/a.txt" "$TMP/b.txt" | BB_COLOR=rgb "$BB" diffstat | grep -q "38;2;"'
check "outline BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" outline "$TMP/code.c" | grep -q "38;2;"'
check "doctor BB_COLOR=rgb emits 24-bit RGB"       'BB_COLOR=rgb "$BB" doctor | grep -q "38;2;"'
check "buildinfo BB_COLOR=rgb emits 24-bit RGB"    'BB_COLOR=rgb "$BB" buildinfo "$BB" | grep -q "38;2;"'
check "uuidgen BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" uuidgen | grep -q "38;2;"'

# 20. Safety invariants: machine-readable JSON & raw data tools never get wrapped
check "file -f json stays valid JSON under BB_COLOR=rgb"   '! BB_COLOR=rgb "$BB" file -f json "$TMP/code.c" | grep -q "$(printf "\033")"'
check "cat stays raw bytes under BB_COLOR=rgb"             '! BB_COLOR=rgb "$BB" cat "$TMP/a.txt" | grep -q "$(printf "\033")"'
check "echo stays raw text under BB_COLOR=rgb"             '! BB_COLOR=rgb "$BB" echo "192.168.1.1 /etc/hosts" | grep -q "$(printf "\033")"'
check "BB_COLOR=16 downgrades df without 38;2"             'OUT="$(BB_COLOR=16 "$BB" df -h .)"; printf "%s" "$OUT" | grep -q "$(printf "\033")\["; ! printf "%s" "$OUT" | grep -q "38;2;"'
check "NO_COLOR=1 disables df RGB"                         '! NO_COLOR=1 "$BB" df -h . | grep -q "$(printf "\033")"'

# 21. Extended RGB coverage: top, sqlite3, duckdb, tar -tv, openssl, mlr, --help, --list
check "top -b -n 1 BB_COLOR=rgb emits 24-bit RGB"          'BB_COLOR=rgb "$BB" top -b -n 1 | grep -q "38;2;"'
check "top -b -n 1 piped default emits plain"              'OUT="$("$BB" top -b -n 1)"; ! printf "%s" "$OUT" | grep -q "$(printf "\033")"'
check "sqlite3 query BB_COLOR=rgb emits 24-bit RGB"        'BB_COLOR=rgb "$BB" sqlite3 :memory: "SELECT 1 AS ok, '\''UP'\'' AS st;" | grep -q "38;2;"'
check "sqlite3 -json stays raw JSON under BB_COLOR=rgb"    '! BB_COLOR=rgb "$BB" sqlite3 -json :memory: "SELECT 1 AS ok;" | grep -q "$(printf "\033")"'
check "duckdb query BB_COLOR=rgb emits 24-bit RGB"         'BB_COLOR=rgb "$BB" duckdb :memory: "SELECT 42 AS n, '\''OK'\'' AS st;" | grep -q "38;2;"'
"$BB" tar -cf "$TMP/test.tar" -C "$TMP" a.txt b.txt 2>/dev/null
check "tar -tvf BB_COLOR=rgb emits 24-bit RGB"             'BB_COLOR=rgb "$BB" tar -tvf "$TMP/test.tar" | grep -q "38;2;"'
check "tar -tvf piped default emits plain"                 '! "$BB" tar -tvf "$TMP/test.tar" | grep -q "$(printf "\033")"'
check "openssl version BB_COLOR=rgb emits 24-bit RGB"      'BB_COLOR=rgb "$BB" openssl version | grep -q "38;2;"'
check "mlr BB_COLOR=rgb emits 24-bit RGB"                  'printf "k=v\nstatus=OK\n" | BB_COLOR=rgb "$BB" mlr --dkvp cat | grep -q "38;2;"'
check "applet --help BB_COLOR=rgb emits 24-bit RGB"        'BB_COLOR=rgb "$BB" tree --help | grep -q "38;2;"'
check "applet --help piped default emits plain"            '! "$BB" tree --help | grep -q "$(printf "\033")"'
check "busybox --list BB_COLOR=rgb emits 24-bit RGB"       'BB_COLOR=rgb "$BB" --list | head -n 5 | grep -q "38;2;"'
check "busybox --list piped default emits plain"           '! "$BB" --list | head -n 5 | grep -q "$(printf "\033")"'

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
