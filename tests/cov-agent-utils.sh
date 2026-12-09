#!/bin/bash
# Coverage driver for the remaining agent applets and for libbb/gnu_longopts.c:
#   checkpoint, plan, snapshot, check, why, patchcheck, file, column, bench, mark,
#   doctor (+ long-option rewriting via libbb/gnu_longopts.c and libbb/mntent.c).
#
#   ./tests/cov-agent-utils.sh [dist/darwin-arm64/bin/busybox]
#
# Two conventions worth knowing before editing the assertions:
#   * check's case table is NAME|COMMAND|WANT where WANT is a regex for stdout
#     (empty means "no output check, exit 0 expected");
#   * checkpoint/plan keep their state in a directory (default .busybox-agent), so
#     every check below runs in a scratch cwd and uses -d/-p to stay there.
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
		printf 'FAIL %-40s want [%s] got [%s]\n' "$1" "$2" "$3"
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

# ---------------------------------------------------------------- checkpoint
printf 'v1\n' >s.txt
ck "checkpoint save" "0" "$("$BB" checkpoint save s.txt >/dev/null 2>&1; echo $?)"
ck "checkpoint list" "1" "$("$BB" checkpoint list | "$BB" grep -c '^s.txt version=sha256:')"
ck "checkpoint list -F json" "1" "$("$BB" checkpoint list --format json | "$BB" grep -c '"count":1')"
printf 'v2\n' >s.txt
ck "checkpoint diff changed rc" "1" "$("$BB" checkpoint diff s.txt >/dev/null 2>&1; echo $?)"
ck "checkpoint diff says changed" "1" "$("$BB" checkpoint diff s.txt | "$BB" grep -c 'changed=true')"
ck "checkpoint restore" "0" "$("$BB" checkpoint restore s.txt >/dev/null 2>&1; echo $?)"
ck "checkpoint restored content" "v1" "$("$BB" cat s.txt)"
ck "checkpoint diff clean rc" "0" "$("$BB" checkpoint diff s.txt >/dev/null 2>&1; echo $?)"
ck "checkpoint restore --dry-run" "1" \
	"$("$BB" checkpoint restore s.txt --dry-run | "$BB" grep -c '^would restore')"
printf 'v3\n' >s.txt
ck "checkpoint --tag" "0" "$("$BB" checkpoint save s.txt --tag t1 >/dev/null 2>&1; echo $?)"
ck "checkpoint tag listed" "1" "$("$BB" checkpoint list | "$BB" grep -c 'tag=t1')"
ck "checkpoint restore --tag" "0" "$("$BB" checkpoint restore s.txt --tag t1 >/dev/null 2>&1; echo $?)"
V="$("$BB" checkpoint list | "$BB" sed -n 's/.*version=sha256:\([0-9a-f]*\).*/\1/p' | "$BB" head -1)"
ck "checkpoint restore --version" "0" "$("$BB" checkpoint restore s.txt --version "$V" >/dev/null 2>&1; echo $?)"
ck "checkpoint -d DIR" "0" "$("$BB" checkpoint -d ckstore save s.txt >/dev/null 2>&1; echo $?)"
ck "checkpoint unsaved path" "1" "$("$BB" checkpoint restore nosuch.txt >/dev/null 2>&1; echo $?)"
ck "checkpoint usage" "2" "$("$BB" checkpoint >/dev/null 2>&1; echo $?)"
ln -sf s.txt ck.link
x "$BB checkpoint save ck.link"
x "$BB checkpoint restore ck.link"

# ---------------------------------------------------------------- plan
ck "plan add" "0" "$("$BB" plan add 'first task' >/dev/null 2>&1; echo $?)"
ck "plan add second" "0" "$("$BB" plan add 'second task' >/dev/null 2>&1; echo $?)"
ck "plan list count" "2" "$("$BB" plan list | "$BB" wc -l | tr -d ' ')"
ck "plan next advances" "1" "$("$BB" plan next | "$BB" grep -c '^1 doing')"
ck "plan done" "0" "$("$BB" plan done 1 >/dev/null 2>&1; echo $?)"
ck "plan list -S done" "1" "$("$BB" plan list -S done | "$BB" wc -l | tr -d ' ')"
ck "plan list -S todo" "1" "$("$BB" plan list -S todo | "$BB" wc -l | tr -d ' ')"
ck "plan status" "1" "$("$BB" plan status | "$BB" grep -c 'total=2')"
ck "plan -f json" "1" "$("$BB" plan list -f json | "$BB" grep -c '"items"')"
ck "plan done multiple" "0" "$("$BB" plan add 'third' >/dev/null 2>&1; "$BB" plan done 2,3 >/dev/null 2>&1; echo $?)"
ck "plan -p FILE" "0" "$("$BB" plan -p my.tsv add 'in own file' >/dev/null 2>&1; echo $?)"
ck "plan -p file used" "1" "$("$BB" plan -p my.tsv list | "$BB" wc -l | tr -d ' ')"
ck "plan unknown id" "1" "$("$BB" plan done 99 >/dev/null 2>&1; echo $?)"
ck "plan usage" "2" "$("$BB" plan >/dev/null 2>&1; echo $?)"
ck "plan next when empty" "1" "$("$BB" plan -p empty.tsv next >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- snapshot
printf 'one\n' >snap_a.txt
"$BB" snapshot -d . >snap1.txt 2>/dev/null
ck "snapshot lists files" "1" "$("$BB" grep -c 'snap_a.txt' snap1.txt)"
printf 'two\n' >snap_b.txt
printf 'changed\n' >snap_a.txt
"$BB" snapshot -d . >snap2.txt 2>/dev/null
ck "snapshot --diff rc" "1" "$("$BB" snapshot --diff snap1.txt snap2.txt >/dev/null 2>&1; echo $?)"
ck "snapshot --diff reports added" "1" "$("$BB" snapshot --diff snap1.txt snap2.txt | "$BB" grep -c '^added snap_b.txt')"
ck "snapshot --diff reports changed" "1" "$("$BB" snapshot --diff snap1.txt snap2.txt | "$BB" grep -c '^changed snap_a.txt')"
ck "snapshot --diff totals" "1" "$("$BB" snapshot --diff snap1.txt snap2.txt | "$BB" grep -c '^added=[1-9].* removed=0 ')"
ck "snapshot -o FILE" "0" "$("$BB" snapshot -d . -o snap3.txt >/dev/null 2>&1; echo $?)"
ck "snapshot -o wrote" "0" "$("$BB" test -s snap3.txt; echo $?)"
ck "snapshot --format json" "1" "$("$BB" snapshot -d . --format json | "$BB" grep -c '"schema"')"
ck "snapshot --no-ignore" "1" "$("$BB" snapshot -d . --no-ignore | "$BB" grep -c 'snap_a.txt')"
ck "snapshot same tree rc" "0" "$("$BB" snapshot --diff snap3.txt snap3.txt >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- check
cat >cases.txt <<'CASES'
echo ok|echo ok|^ok$
always|true|
failing|false|
CASES
ck "check all" "1" "$("$BB" check -f cases.txt | "$BB" grep -c '^total=3 passed=2 failed=1')"
ck "check rc on failure" "1" "$("$BB" check -f cases.txt >/dev/null 2>&1; echo $?)"
ck "check --list" "3" "$("$BB" check -f cases.txt --list | "$BB" wc -l | tr -d ' ')"
ck "check --only" "1" "$("$BB" check -f cases.txt --only always | "$BB" grep -c 'passed=1')"
ck "check -v shows output" "1" "$("$BB" check -f cases.txt -v 2>&1 | "$BB" grep -c 'output')"
ck "check -F json" "1" "$("$BB" check -f cases.txt --format json | "$BB" grep -c '"cases"')"
ck "check stdin" "1" "$(printf 'c|true|\n' | "$BB" check | "$BB" grep -c 'passed=1')"
ck "check missing file" "1" "$("$BB" check -f nosuch.txt >/dev/null 2>&1; echo $?)"
printf 'pass only|true|\n' >ok.txt
ck "check all pass rc" "0" "$("$BB" check -f ok.txt >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- why
ck "why enabled applet" "1" "$("$BB" why ls | "$BB" grep -c '^enabled ls')"
ck "why prints symbol" "1" "$("$BB" why ls | "$BB" grep -c 'symbol=CONFIG_LS')"
ck "why -F json" "1" "$("$BB" why ls -F json | "$BB" grep -c '"state":"enabled"')"
ck "why absent rc" "1" "$("$BB" why nosuchapplet >/dev/null 2>&1; echo $?)"
ck "why absent says so" "1" "$("$BB" why nosuchapplet | "$BB" grep -c '^absent')"
# a missing config or prune list is reported, not fatal: the applet table still
# answers, with the missing file named in the config: line
ck "why -C names missing config" "1" "$("$BB" why -C nosuchconfig ls | "$BB" grep -c 'nosuchconfig')"
ck "why -p missing prune" "0" "$("$BB" why -p nosuchprune ls >/dev/null 2>&1; echo $?)"
ck "why usage" "2" "$("$BB" why >/dev/null 2>&1; echo $?)"
x "$BB why -C $ROOT/build/darwin-arm64-cov/.config ls"
x "$BB why -p $ROOT/prune/darwin-off.txt ls"

# ---------------------------------------------------------------- patchcheck
mkdir -p pdir
cat >pdir/0001-ok.patch <<'PATCH'
From: x
Subject: [PATCH 0001] ok

diff --git a/a.txt b/a.txt
--- a/a.txt
+++ b/a.txt
@@ -1 +1 @@
-old
+new
PATCH
ck "patchcheck clean" "0" "$("$BB" patchcheck -d pdir >/dev/null 2>&1; echo $?)"
ck "patchcheck counts" "1" "$("$BB" patchcheck -d pdir | "$BB" grep -c 'checked=1 bad=0')"
ck "patchcheck -F json" "1" "$("$BB" patchcheck -d pdir --format json | "$BB" grep -c '"bad":0')"
printf 'garbage\n' >pdir/0002-bad.patch
ck "patchcheck flags bad" "1" "$("$BB" patchcheck -d pdir >/dev/null 2>&1; echo $?)"
ck "patchcheck bad count" "1" "$("$BB" patchcheck -d pdir 2>&1 | "$BB" grep -c 'bad=1')"
ck "patchcheck missing dir" "1" "$("$BB" patchcheck -d nosuchdir >/dev/null 2>&1; echo $?)"
mkdir -p emptydir
ck "patchcheck empty dir" "0" "$("$BB" patchcheck -d emptydir >/dev/null 2>&1; echo $?)"
ck "patchcheck real series" "0" "$("$BB" patchcheck -d "$ROOT/patches" >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- file
: >empty.bin
printf '\x89PNG\r\n\x1a\n' >p.png
printf 'GIF89a' >g.gif
printf '%%PDF-1.4\n' >d.pdf
printf 'PK\x03\x04' >z.zip
printf '\x1f\x8b\x08' >f.gz
printf 'BZh9' >f.bz2
printf '\xfd7zXZ\x00' >f.xz
printf '\x28\xb5\x2f\xfd' >f.zst
printf '\x7fELF' >e.elf
printf '#!/bin/sh\necho hi\n' >s.sh
ck "file empty" "empty" "$("$BB" file -b empty.bin)"
ck "file png" "PNG image data" "$("$BB" file -b p.png)"
ck "file gif" "GIF image data" "$("$BB" file -b g.gif)"
ck "file pdf" "PDF document" "$("$BB" file -b d.pdf)"
ck "file zip" "Zip archive" "$("$BB" file -b z.zip)"
ck "file gzip" "gzip compressed data" "$("$BB" file -b f.gz)"
ck "file bzip2" "bzip2 compressed data" "$("$BB" file -b f.bz2)"
ck "file xz" "XZ compressed data" "$("$BB" file -b f.xz)"
ck "file zstd" "Zstandard compressed data" "$("$BB" file -b f.zst)"
ck "file elf" "ELF" "$("$BB" file -b e.elf)"
ck "file text" "ASCII text" "$("$BB" file -b s.sh)"
x "$BB file -b \"$BB\""
ck "file named output" "1" "$("$BB" file s.sh | "$BB" grep -c '^s.sh: ASCII text')"
ck "file --mime" "text/plain" "$("$BB" file --mime s.sh | "$BB" sed -n 's/^s.sh: //p')"
ck "file -f json" "1" "$("$BB" file -f json p.png | "$BB" grep -c '"mime":"image/png"')"
ck "file missing" "1" "$("$BB" file nosuch.bin >/dev/null 2>&1; echo $?)"
ck "file usage" "2" "$("$BB" file >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- column
printf 'a bb ccc\n1 2 3\n' >t.col
ck "column -t aligns" "a  bb  ccc" "$("$BB" column -t t.col | "$BB" sed -n 1p)"
ck "column -t rows" "2" "$("$BB" column -t t.col | "$BB" wc -l | tr -d ' ')"
printf 'a,b\n1,2\n' >comma.col
ck "column -s ," "a  b" "$("$BB" column -t -s , comma.col | "$BB" sed -n 1p)"
ck "column -o separator" "a | b" "$("$BB" column -t -s , -o ' | ' comma.col | "$BB" sed -n 1p)"
ck "column stdin" "1" "$(printf 'x y\n' | "$BB" column -t | "$BB" wc -l | tr -d ' ')"
ck "column ragged" "2" "$(printf 'aaa b\nc dddd\n' | "$BB" column -t | "$BB" wc -l | tr -d ' ')"

# ---------------------------------------------------------------- bench
ck "bench -n 2" "1" "$("$BB" bench -n 2 -w 0 -- true | "$BB" grep -c '^runs=2 ok=2 failed=0')"
ck "bench -F json" "1" "$("$BB" bench -n 1 --format json -- true | "$BB" grep -c '"median_us"')"
ck "bench failing command" "1" "$("$BB" bench -n 1 -w 0 -- false | "$BB" grep -c 'failed=1')"
ck "bench usage" "2" "$("$BB" bench -n 1 >/dev/null 2>&1; echo $?)"
x "$BB bench -n 1 -w 0 -- $BB nonexistent-applet"

# ---------------------------------------------------------------- mark
ck "mark rc" "0" "$("$BB" mark hello >/dev/null 2>&1; echo $?)"
ck "mark usage" "2" "$("$BB" mark >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- doctor
ck "doctor platform" "1" "$("$BB" doctor | "$BB" grep -c '^platform=')"
ck "doctor no env dump" "0" "$("$BB" doctor | "$BB" grep -c '^PATH=' || true)"
# `tree=src:yes build:yes patches:yes` is the build line; matching bare "build"
# would also hit the exe= path when the binary lives under build/<target>-cov
ck "doctor -b build" "1" "$("$BB" doctor -b | "$BB" grep -c '^tree=src:')"
ck "doctor -p probes disk" "1" "$("$BB" doctor -p | "$BB" grep -c '^disk_free_mb=')"
ck "doctor -p probes vcs" "1" "$("$BB" doctor -p | "$BB" grep -c '^git_root=')"
ck "doctor -d deps" "2" "$("$BB" doctor -d sh,ls | "$BB" grep -c '^dep=')"
ck "doctor -F json" "1" "$("$BB" doctor -F json | "$BB" grep -c '"platform"')"

# ---------------------------------------------------------------- gnu_longopts
# libbb/gnu_longopts.c rewrites GNU long options onto applets that only ever had
# short ones, so exercising it means using --long forms across the tree.
x "$BB ls --color=never --all --directory ."
x "$BB ls --human-readable --recursive ."
x "$BB rm --force --recursive --verbose nosuchdir"
x "$BB mkdir --parents --mode=700 ld1/ld2"
x "$BB cp --recursive --preserve ld1 ld1copy"
x "$BB cat --number t.col"
x "$BB sort --numeric-sort --unique --reverse t.col"
x "$BB grep --extended-regexp --count --line-number 'a' t.col"
x "$BB head --lines=1 t.col"
x "$BB tail --lines=1 t.col"
x "$BB wc --lines t.col"
x "$BB cut --delimiter=, --fields=1 comma.col"
x "$BB tr --delete a < t.col"
x "$BB du --summarize --human-readable ."
x "$BB df --human-readable"
x "$BB chmod --recursive 700 ld1"
x "$BB touch --no-create --date=2020-01-01 lnk-none 2>/dev/null"
x "$BB ln --symbolic --force t.col tlnk"
x "$BB readlink --canonicalize tlnk"
x "$BB realpath --logical tlnk"
x "$BB stat --help"
x "$BB cmp --silent t.col t.col"
x "$BB comm --total t.col t.col"
x "$BB uniq --count --repeated t.col"
x "$BB paste --delimiters='|' t.col t.col"
x "$BB nl --number-all-lines t.col"
x "$BB od --address-radix=decimal --format=x1 t.col"
x "$BB seq --separator=, 1 3"
x "$BB date --utc --rfc-3339=seconds"
x "$BB md5sum --binary t.col"
x "$BB base64 --wrap=0 t.col"
x "$BB timeout --signal=KILL --kill-after=1 5 true"
x "$BB find . --maxdepth 1 --name '*.txt'"
x "$BB tar --create --file=lt.tar t.col"
x "$BB tar --list --file=lt.tar"
x "$BB gzip --stdout t.col >lt.gz"
x "$BB gunzip --stdout lt.gz"
x "$BB xz --stdout t.col >lt.xz"
x "$BB unxz --stdout lt.xz"
x "$BB test --help"
x "$BB expr --help"
x "$BB install --directory linst"
x "$BB mktemp --directory"
x "$BB split --lines=1 t.col lsplit."
x "$BB tsort --help"
x "$BB shuf --head-count=1 t.col"
x "$BB factor --help"
x "$BB cksum --help"
x "$BB printf --help"
x "$BB sleep --help"
x "$BB uname --all"
x "$BB id --user"
x "$BB free --mega"
x "$BB ps --help"
x "$BB mount --help"

echo
echo "cov-agent-utils: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
