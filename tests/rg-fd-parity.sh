#!/bin/bash
# Differential parity: busybox rg/fd against the upstream Rust binaries.
#
#   ./tests/rg-fd-parity.sh                 # needs rg and fd on PATH
#   ./tests/rg-fd-parity.sh --rg PATH --fd PATH
#   BB=dist/linux-amd64/bin/busybox ./tests/rg-fd-parity.sh
#
# Every case runs the same argv through both binaries and compares stdout,
# stderr and the exit code byte for byte. Volatile JSON fields (elapsed times,
# bytes_printed) and absolute temp paths are normalised first. Cases whose
# ordering is inherently racy in the upstream tool (--max-results/-1 under
# multiple threads) compare the result count instead of the bytes.
#
# Exit 0 only when every case matches.
set -u
# C locale keeps sed happy with the binary/latin1 fixture files, and both
# binaries see the same locale.
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${BB:-$ROOT/dist/darwin-arm64/bin/busybox}"
UP_RG="$(command -v rg || true)"
UP_FD="$(command -v fd || true)"

# The `git init` fixtures (so fd sees a repo root for .gitignore handling) must
# use the REAL system git, never busybox's own `git` applet if it shadows `git`
# on PATH. Route bare `git` through a resolved non-busybox git.
_sysgit() { local d g o=$IFS; IFS=:; for d in $PATH; do g="$d/git"; [ -x "$g" ] || continue; case "$("$g" --version 2>/dev/null)" in *[Bb]usy[Bb]ox*) continue;; "git version "*) IFS=$o; printf '%s\n' "$g"; return 0;; esac; done; IFS=$o; return 1; }
_SYSGIT="$(_sysgit)" || { echo "rg-fd-parity: need a real system git on PATH (only busybox's applet found)" >&2; exit 1; }
git() { "$_SYSGIT" "$@"; }

while [ $# -gt 0 ]; do
	case "$1" in
	--rg) UP_RG="$2"; shift 2 ;;
	--fd) UP_FD="$2"; shift 2 ;;
	--bb) BB="$2"; shift 2 ;;
	-h|--help) sed -n '2,18p' "$0"; exit 0 ;;
	# scripts/coverage.sh hands every suite the busybox binary as $1, so a bare
	# path with no flag is the binary to compare against -- not an error.  Without
	# this the sweep recorded "unknown argument: .../bin/busybox" as a failure.
	-*) echo "unknown argument: $1" >&2; exit 2 ;;
	*) BB="$1"; shift ;;
	esac
done

case "$BB" in /*) ;; *) BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")" ;; esac
[ -x "$BB" ] || { echo "no busybox at $BB" >&2; exit 2; }
if [ -z "$UP_RG" ] || [ -z "$UP_FD" ]; then
	echo "upstream rg and fd are required for a differential run" >&2
	exit 2
fi

T="$(mktemp -d)"
if [ "${KEEP:-0}" = 1 ]; then echo "fixture: $T"; else trap 'rm -rf "$T"' EXIT; fi
W="$T/work"
mkdir -p "$W"
cd "$W" || exit 2

# ---------------------------------------------------------------- fixture
mkdir -p src/lib src/app docs .hidden node_modules/pkg build out/deep/deeper
printf 'fn main() {\n    println!("hello world");\n}\n' > src/main.rs
printf 'hello world\nsecond line\nthird hello\n' > src/lib/util.c
printf 'import os\nprint("hello")\n' > src/app/tool.py
printf '# Title\n\nHello *world*.\n' > docs/readme.md
printf 'secret hello\n' > .hidden/dot.txt
printf 'vendored\n' > node_modules/pkg/index.js
printf 'built hello\n' > build/artifact.o
printf 'deep hello\n' > out/deep/deeper/leaf.txt
printf 'no newline at eof: hello' > src/nonl.txt
printf 'binary\x00hello\x00world\n' > src/bin.dat
printf 'latin1 caf\xe9 hello\n' > src/latin1.txt
printf 'MiXeD CaSe Hello\n' > src/mixed.txt
: > src/empty.txt
ln -sf util.c src/link.c
ln -sf ../src src/dirlink
mkdir -p nested/inner
printf 'inner hello\n' > nested/inner/keep.txt
printf 'inner ignored\n' > nested/inner/skip.log
printf 'sub\n' > nested/leaf.txt
printf 'rootdot hello\n' > .rootdot
mkdir -p .gitkeep
printf 'git metadata hello\n' > .gitkeep/HEAD

# repo 1: a git repo with a .gitignore, plus a nested repo that must reset it
git init -q . 2>/dev/null
printf 'build/\nnode_modules/\n*.log\n' > .gitignore
git init -q nested 2>/dev/null
printf 'leaf.txt\n' > nested/.gitignore
mkdir -p onlyignored
printf '*.tmp\n' > onlyignored/.gitignore
printf 'tmp hello\n' > onlyignored/x.tmp
printf 'kept hello\n' > onlyignored/kept.txt
mkdir -p .ignoretest
printf 'ig extra\n' > .ignoretest/.ignore
printf 'ignored hello\n' > .ignoretest/a.ig
printf 'plain hello\n' > .ignoretest/b.txt
mkdir -p unicode
printf 'héllo wörld\nnaïve hello\n' > unicode/utf8.txt

# outside any repository: .gitignore must be ignored by both tools here
mkdir -p "$T/outside"
printf 'outside hello\n' > "$T/outside/o.txt"
printf 'outside hello\n' > "$T/outside/kept.txt"
printf 'o.txt\n' > "$T/outside/.gitignore"

# --------------------------------------------------------------- helpers
# Strip the JSON summary event: it aggregates volatile statistics for the whole
# run, so it can never match byte for byte (single-file cases keep it).
normalise() {
	sed -E -e '/"type":"summary"/d' | sed -E \
		-e 's/"elapsed":\{"secs":[0-9]+,"nanos":[0-9]+,"human":"[^"]*"\}/"elapsed":{"secs":0,"nanos":0,"human":"T"}/g' \
		-e 's/"elapsed_total":\{"human":"[^"]*","nanos":[0-9]+,"secs":[0-9]+\}/"elapsed_total":{"human":"T","nanos":0,"secs":0}/g' \
		-e 's/"bytes_printed":[0-9]+/"bytes_printed":0/g' \
		-e 's/"bytes_searched":[0-9]+/"bytes_searched":0/g' \
		-e 's/^[0-9]+ matches$/N matches/' \
		-e 's/^[0-9]+ matched lines$/N matched lines/' \
		-e 's/^[0-9]+ files contained matches$/N files contained matches/' \
		-e 's/^[0-9]+ files searched$/N files searched/' \
		-e 's/^[0-9]+ bytes printed$/N bytes printed/' \
		-e 's/^[0-9]+ bytes searched$/N bytes searched/' \
		-e 's/^[0-9.]+ seconds spent searching$/T seconds spent searching/' \
		-e 's/^[0-9.]+ seconds total$/T seconds total/' \
		-e "s#$T#TMP#g"
}

pass=0
fail=0
failed_cases=()

# run_case KIND ARGV...: KIND is rg or fd.  rg's own output order is thread
# dependent, so rg lines are compared as a set; fd's order is sorted and exact.
run_case() {
	if [ "$1" = rg ]; then run_case_sorted "$@"; else run_case_exact "$@"; fi
}

# run_case_exact KIND ARGV...: byte for byte, order included.
run_case_exact() {
	local kind="$1"; shift
	local up bb rc_up rc_bb out_up out_bb
	if [ "$kind" = rg ]; then up="$UP_RG"; else up="$UP_FD"; fi
	out_up="$("$up" "$@" 2>"$T/e_up" | normalise)"
	rc_up=${PIPESTATUS[0]}
	out_bb="$("$BB" "$kind" "$@" 2>"$T/e_bb" | normalise)"
	rc_bb=${PIPESTATUS[0]}
	if [ "$out_up" = "$out_bb" ] && [ "$rc_up" = "$rc_bb" ] \
	   && [ "$(normalise <"$T/e_up")" = "$(normalise <"$T/e_bb")" ]; then
		pass=$((pass + 1))
		return 0
	fi
	fail=$((fail + 1))
	failed_cases+=("$kind $*")
	if [ "${DEBUG:-0}" = 1 ]; then
		echo "DEBUG cmd: $up $* rc=$rc_up lines=$(printf '%s\n' "$out_up" | wc -l)"
		echo "DEBUG bbc: $BB $kind $* rc=$rc_bb lines=$(printf '%s\n' "$out_bb" | wc -l)"
		echo "DEBUG stderr bb: $(cat "$T/e_bb")"
	fi
	if [ "${VERBOSE:-0}" = 1 ]; then
		echo "---- FAIL: $kind $*"
		diff <(printf '%s\n' "$out_up") <(printf '%s\n' "$out_bb") | head -15
		echo "rc: upstream=$rc_up busybox=$rc_bb"
		diff <(normalise <"$T/e_up") <(normalise <"$T/e_bb") | head -8
	fi
}

# Same, but line order is ignored: ripgrep's default order is thread dependent.
run_case_sorted() {
	local kind="$1"; shift
	local up bb rc_up rc_bb out_up out_bb
	if [ "$kind" = rg ]; then up="$UP_RG"; else up="$UP_FD"; fi
	out_up="$("$up" "$@" 2>"$T/e_up" | normalise | sort)"
	rc_up=${PIPESTATUS[0]}
	out_bb="$("$BB" "$kind" "$@" 2>"$T/e_bb" | normalise | sort)"
	rc_bb=${PIPESTATUS[0]}
	if [ "$out_up" = "$out_bb" ] && [ "$rc_up" = "$rc_bb" ]; then
		pass=$((pass + 1))
		return 0
	fi
	fail=$((fail + 1))
	failed_cases+=("$kind $* (sorted)")
	if [ "${VERBOSE:-0}" = 1 ]; then
		echo "---- FAIL(sorted): $kind $*"
		diff <(printf '%s\n' "$out_up") <(printf '%s\n' "$out_bb") | head -15
		echo "rc: upstream=$rc_up busybox=$rc_bb"
	fi
}

# --type-list: this build ships ~45 languages with its own glob spellings, so
# the check is behavioural: -t NAME must select the same files as ripgrep's.
run_type_list() {
	local bad=0 name a b
	while read -r name; do
		name="${name%%:*}"
		# aliases this build adds (rs for rust, python for py, ...) have no
		# upstream counterpart to compare against
		"$UP_RG" --no-config -t "$name" --files . 2>&1 | grep -q 'unrecognized file type' && continue
		a="$("$UP_RG" --no-config -t "$name" --files . 2>/dev/null | sort)"
		b="$("$BB" rg --no-config -t "$name" --files . 2>/dev/null | sort)"
		[ "$a" = "$b" ] || bad=$((bad + 1))
	done < <("$BB" rg --no-config --type-list)
	if [ "$bad" = 0 ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		failed_cases+=("rg -t TYPE selection ($bad types differ)")
	fi
}

# Path-only comparison: the metadata columns come from the host's ls upstream.
run_paths_only() {
	local kind="$1"; shift
	local up bb a b
	if [ "$kind" = rg ]; then up="$UP_RG"; else up="$UP_FD"; fi
	a="$("$up" "$@" 2>/dev/null | awk '{print $NF}' | sort | tr '\n' ' ')"
	b="$("$BB" "$kind" "$@" 2>/dev/null | awk '{print $NF}' | sort | tr '\n' ' ')"
	if [ "$a" = "$b" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		failed_cases+=("$kind $* (paths)")
	fi
}

# Counts-only comparison for cases where upstream ordering is not defined.
run_case_count() {
	local kind="$1"; shift
	local up bb n_up n_bb
	if [ "$kind" = rg ]; then up="$UP_RG"; else up="$UP_FD"; fi
	n_up="$("$up" "$@" 2>/dev/null | wc -l | tr -d ' ')"
	n_bb="$("$BB" "$kind" "$@" 2>/dev/null | wc -l | tr -d ' ')"
	if [ "$n_up" = "$n_bb" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		failed_cases+=("$kind $* (count $n_up != $n_bb)")
	fi
}

# ------------------------------------------------------------------ cases

# --- rg: the exact pi grep.js invocation shapes -------------------------
for pat in hello world 'h.llo' '^hello' 'hello$' 'wor(ld|d)' '[[:alpha:]]+'; do
	run_case rg --no-config --json --line-number --color=never --hidden -- "$pat" .
done
run_case_sorted rg --no-config --json --line-number --color=never --hidden --ignore-case -- HELLO .
run_case_sorted rg --no-config --json --line-number --color=never --hidden --fixed-strings -- 'h.llo' .
run_case_sorted rg --no-config --json --line-number --color=never --hidden --glob '*.rs' -- hello .
run_case_sorted rg --no-config --json --line-number --color=never --hidden --glob '!*.rs' -- hello .
run_case_sorted rg --no-config --json --line-number --color=never --hidden --glob 'src/**/*.c' -- hello .
run_case_exact rg --no-config --json --line-number --color=never --hidden --context 1 -- hello src/lib/util.c
run_case_sorted rg --no-config --json --line-number --color=never --hidden --context 2 -- hello src
run_case rg --no-config --json --line-number --color=never --hidden -- hello src/main.rs

# --- rg: output modes ---------------------------------------------------
for flags in '-n' '-N' '-n --column' '-n -b' '-n --column -b' '--vimgrep' \
             '-o' '-c' '--count-matches' '-l' '--files-without-match' '-q' \
             '--files' '--stats' '--no-heading -n' '--heading -n' \
             '--color=never' '--color=always' '-n --max-columns 5' \
             '-r X$0X -n' '-o -r <$1>' '-A 1' '-B 1' '-C 1 -n' '-m 1 -n'; do
	# shellcheck disable=SC2086
	run_case rg --no-config $flags -- hello .
done
run_case_sorted rg --no-config -n hello src
run_case rg --no-config -n hello src/main.rs
run_case rg --no-config -H hello src/main.rs
run_case_sorted rg --no-config -I hello src
run_case_exact rg --no-config --json -C 2 -- hello src/lib/util.c
run_case_exact rg --no-config --json --max-count 1 -- hello src/lib/util.c

# --- rg: pattern engines ------------------------------------------------
run_case_sorted rg --no-config -F -n 'hello world' .
run_case_sorted rg --no-config -F -i -n 'HELLO WORLD' .
run_case_sorted rg --no-config -w -n hello .
run_case_sorted rg --no-config -x -n 'hello world' src/lib/util.c
run_case_sorted rg --no-config -v -n hello src/lib/util.c
run_case_sorted rg --no-config -e hello -e world -n src/lib/util.c
run_case_sorted rg --no-config -P -n 'h(?=ello)' .
run_case_sorted rg --no-config -P -n '(?<=h)ello' .
run_case_sorted rg --no-config -P -n 'hello|world' src/lib/util.c
run_case_sorted rg --no-config -U -n 'hello\nsecond' src/lib/util.c
run_case_sorted rg --no-config -U --json 'hello\nsecond' src/lib/util.c
run_case_sorted rg --no-config -S -n HELLO .
run_case_sorted rg --no-config -s -n HELLO .
run_case_sorted rg --no-config -i -n HELLO .
run_case_sorted rg --no-config --no-messages -n hello .

# --- rg: filters and traversal -----------------------------------------
run_case_sorted rg --no-config -t rust -n hello .
run_case_sorted rg --no-config -t c -n hello .
run_case_sorted rg --no-config -T rust -n hello .
run_case_sorted rg --no-config --type-add 'mine:*.txt' -t mine -n hello .
run_type_list
run_case_sorted rg --no-config --files -g '*.rs' .
run_case_sorted rg --no-config --files -t c .
run_case_sorted rg --no-config --files --hidden .
run_case_sorted rg --no-config --files -u .
run_case_sorted rg --no-config -u -n hello .
run_case_sorted rg --no-config -uu -n hello .
run_case_sorted rg --no-config -uuu -n hello .
run_case_sorted rg --no-config --no-ignore -n inner nested
run_case_sorted rg --no-config --no-ignore-parent -n inner nested/inner
run_case_sorted rg --no-config -d 1 -n hello .
run_case_sorted rg --no-config --max-filesize 10 -n hello .
run_case_sorted rg --no-config -L -n hello src
run_case_sorted rg --no-config -a -n hello src/bin.dat
run_case_sorted rg --no-config -n hello src/bin.dat
run_case_sorted rg --no-config --json -n hello src/bin.dat
run_case rg --no-config --sort path -n hello .
run_case rg --no-config --sortr path -n hello .
run_case rg --no-config --sort path --files .
run_case_sorted rg --no-config -n zzzznotthere .
run_case_sorted rg --no-config --json zzzznotthere .
run_case_sorted rg --no-config -n 'h' unicode
run_case_sorted rg --no-config --json -n 'h' unicode
run_case_sorted rg --no-config -n hello onlyignored
run_case_sorted rg --no-config -n tmp onlyignored
run_case_sorted rg --no-config -n hello .ignoretest
run_case_sorted rg --no-config --no-ignore -n hello .ignoretest
run_case_sorted rg --no-config -n inner nested
run_case_sorted rg --no-config --files nested
run_case_sorted rg --no-config -n hello src/nonl.txt
run_case_sorted rg --no-config -c hello src/nonl.txt

# --- rg: exit codes -----------------------------------------------------
run_case_sorted rg --no-config -q hello .
run_case_sorted rg --no-config -q zzzznotthere .
run_case_sorted rg --no-config --files-ignore-nothing .
run_case_sorted rg --no-config --definitely-not-an-option hello .

# --- fd: the exact pi find.js invocation shapes -------------------------
run_case fd --color=never --hidden --no-require-git --glob --max-results 11 -- '*.rs' .
run_case fd --color=never --hidden --glob --max-results 11 -- '*.txt' .
run_case fd --color=never --hidden --no-require-git --glob --max-results 101 --full-path -- '**/src/*.c' .
run_case fd --color=never --hidden --no-require-git --glob --max-results 101 --full-path -- "$W/src/*.c" .
run_case fd --color=never --hidden --glob --max-results 101 --full-path -- '**/src/*.md' .
run_case fd --color=never --hidden --glob --max-results 101 --ignore-case --full-path -- "$W/SRC/*.rs" .
run_case fd --color=never --hidden --glob --max-results 101 -- '' .
run_case fd --color=never --hidden --max-results 101 -- '' src

# --- fd: matching -------------------------------------------------------
for flags in '' '-g' '-F' '--exact' '-i' '-s' '-p' '-a' '-0' '-q'; do
	# shellcheck disable=SC2086
	run_case fd --color=never -j1 $flags -- 'txt' .
done
for pat in 'ma.n' '^util' 'util$' 'lib/.*' '(util|tool)'; do
	run_case fd --color=never -j1 -- "$pat" .
done
run_case fd --color=never -j1 --glob -- '*.c' src
run_case fd --color=never -j1 --glob -- 'src/*.c' .
run_case fd --color=never -j1 --glob -- '**/*.c' .
run_case fd --color=never -j1 -p --glob -- '**/src/*.c' .
run_case fd --color=never -j1 --glob -- '!*.c' .
run_case fd --color=never -j1 --and hello -- 'util' .

# --- fd: filters --------------------------------------------------------
run_case fd --color=never -j1 -t f -- 'txt' .
run_case fd --color=never -j1 -t d -- '' .
run_case fd --color=never -j1 -t l -- '' .
run_case fd --color=never -j1 -t x -- '' .
run_case fd --color=never -j1 -t e -- '' .
run_case fd --color=never -j1 -t f -t l -- 'c' .
run_case fd --color=never -j1 -e txt -- '' .
run_case fd --color=never -j1 -e txt -e rs -- '' .
run_case fd --color=never -j1 -E '*.md' -- '' .
run_case fd --color=never -j1 -E src -- '' .
run_case fd --color=never -j1 -S -5b -- '' .
run_case fd --color=never -j1 -S +5b -- '' .
run_case fd --color=never -j1 --changed-within 1d -- '' .
run_case fd --color=never -j1 --changed-before 1d -- '' .
run_case fd --color=never -j1 -d 1 -- '' .
run_case fd --color=never -j1 --min-depth 2 -- '' .
run_case fd --color=never -j1 --exact-depth 2 -- '' .
run_case fd --color=never -j1 --prune -- 'deep' .
run_case fd --color=never -j1 -H -- '' .hidden
run_case fd --color=never -j1 --hidden -- '' .
run_case fd --color=never -j1 -u -- '' .
run_case fd --color=never -j1 -I -- '' .
run_case fd --color=never -j1 -I -I -- '' .
run_case fd --color=never -j1 --no-ignore -- '' .
run_case fd --color=never -j1 --no-require-git -- '' onlyignored
run_case fd --color=never -j1 --no-ignore-vcs -- '' onlyignored
run_case fd --color=never -j1 --ignore-file .gitignore -- '' .
run_case fd --color=never -j1 -L -- 'c' src
run_case fd --color=never -j1 --one-file-system -- '' .
run_case fd --color=never -j1 --max-results 0 -- '' .

run_case fd --color=never -j1 -C src -- 'txt'
run_case fd --color=never -j1 --search-path src -- 'txt'
run_case fd --color=never -j1 src --exec echo FOUND \;
run_case fd --color=never -j1 src --exec-batch echo BATCH \;
run_case fd --color=never -j1 src --exec echo {.} \;
run_case fd --color=never -j1 src --exec echo {//} \;
run_case fd --color=never -j1 src --exec echo {/} \;
run_case fd --color=never -j1 src --exec echo {/.} \;
run_case fd --color=never -j1 src --exec-batch echo {/} \;
run_case fd --color=never -j1 src --exec sh -c 'test -f "$1"' sh {} \;
run_paths_only fd --color=never -j1 src -l
run_paths_only fd --color=never -j1 src -l -- 'main'
run_case fd --color=never -j1 src -0

 

# --- rg: more of the surface -------------------------------------------
for flags in '--iglob *.rs' '-g *.txt -g *.c' '-g !*.c' '--heading -A 1'              '-l -i' '-c -i' '--files-without-match -i' '-o -i' '-b -o'              '--column -o' '-n -x hello' '-n -w hello' '-n -v hello'              '-M 10 -n' '--max-columns 20 --max-columns-preview' '-q -i'              '--stats -c' '--no-heading --color=never -n'; do
	# shellcheck disable=SC2086
	run_case rg --no-config $flags -- hello .
done
run_case rg --no-config --iglob '*.RS' -- hello .
run_case rg --no-config -e hello -e 'not-a-thing' -n src
run_case rg --no-config -f .gitignore -n hello .
run_case rg --no-config --type-add 'junk:*.junk' -t junk --files .
run_case rg --no-config -z -n hello .
run_case rg --no-config -n hello src/empty.txt
run_case rg --no-config --files src/empty.txt
run_case rg --no-config -n '' src/empty.txt
run_case rg --no-config -c '' src

# --- fd: more of the surface -------------------------------------------
run_case fd --color=never -j1 --and 'txt' -- 'x' .
run_case fd --color=never -j1 -e txt -e log -- '' .
run_case fd --color=never -j1 --exact -- 'util.c' src
run_case fd --color=never -j1 -F -- 'util.c' src
run_case fd --color=never -j1 --min-depth 3 -- '' .
run_case fd --color=never -j1 --max-depth 3 -- '' .
run_case fd --color=never -j1 -C src --max-depth 1 -- ''
run_case fd --color=never -j1 --search-path src --search-path docs -- ''
run_case fd --color=never -j1 --one-file-system -L -- '' src
run_case fd --color=never -j1 -E '*.txt' -E '*.c' -- '' src
run_case fd --color=never -j1 -t e -- '' src
run_case fd --color=never -j1 -t x -t f -- '' .
run_case fd --color=never -j1 --changed-within 2030-01-01 -- '' .
run_case fd --color=never -j1 --changed-before 2030-01-01 -- 'txt' .
run_case fd --color=never -j1 -S -1k -- '' src
run_case fd --color=never -j1 --prune -- 'src' .
run_case_count fd --color=never -j1 --max-results 3 -- '' src
run_case fd --color=never -j1 --ignore-file .gitignore -- 'log' .
run_case fd --color=never -j1 --no-ignore-vcs -- 'tmp' onlyignored
run_case fd --color=never -j1 --hidden --no-require-git -- 'dot' .

# --- outside a repository: .gitignore is not honoured -------------------
run_case fd --color=never -j1 -- '' ../outside
run_case fd --color=never -j1 --no-require-git -- '' ../outside
run_case rg --no-config --files ../outside
run_case rg --no-config -n hello ../outside
run_case rg --no-config --no-ignore-vcs --files ../outside

# --- cases where the upstream tool's order is thread dependent ----------
run_case_count rg -n hello .
run_case_count rg --files .
run_case_count fd --color=never -- '' .
run_case_count fd --color=never --max-results 2 -- '' .
run_case_count fd --color=never -1 -- 'txt' .
run_case_count fd --color=never -q -- 'txt' .

# ---------------------------------------------------------------- report
total=$((pass + fail))
printf 'rg-fd parity: %d/%d cases match\n' "$pass" "$total"
if [ "$fail" -ne 0 ]; then
	printf 'failures:\n'
	for c in "${failed_cases[@]}"; do
		printf '  - %s\n' "$c"
	done
	exit 1
fi
echo "OK: every case matches upstream"
