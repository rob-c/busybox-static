#!/bin/bash
# bb.grep / bb.grep_file / bb.search — the SIMD search engine as Lua bindings.
#
#   ./tests/bb-grep-lua.sh [busybox]
#
# The point of these bindings is that a script gets the same SIMD matcher grep
# uses without spawning a process, so the checks are about the contract (offsets,
# counts, caps, icase, glob, errors) rather than about speed.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-lua-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { # ck NAME EXPECTED LUA_CODE
	local got
	got="$("$BB" lua -e "$3" 2>&1)"
	if [ "$got" = "$2" ]; then
		pass=$((pass+1))
	else
		fail=$((fail+1))
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$got"
	fi
}

printf 'alpha beta\ngamma\nneedle here\nNEEDLE upper\n' > a.txt
mkdir -p sub
printf 'no match at all here\nneedle two\n' > sub/b.txt
printf 'binary\0needle\n' > bin.dat

echo "== A. bb.grep(haystack, needle [, icase]) =="
ck "hit offset is 1-based"        7 'print(bb.grep("hello world", "wor"))'
ck "miss is nil"                  nil 'print(bb.grep("hello world", "zzz"))'
ck "icase off by default"         nil 'print(bb.grep("Hello", "hello"))'
ck "icase on"                     1 'print(bb.grep("Hello", "hello", true))'
ck "empty needle matches at 1"    1 'print(bb.grep("abc", ""))'
ck "match inside longer text"     5 'print(bb.grep("xxxxneedle", "needle"))'
ck "no false hit on prefix"       nil 'print(bb.grep("need", "needle"))'

echo "== B. bb.grep_file(path, needle [, opts]) =="
ck "count, case sensitive"        1 'print(bb.grep_file("a.txt", "needle").count)'
ck "count with icase"             2 'print(bb.grep_file("a.txt", "needle", {icase=true}).count)'
ck "first match line number"      3 'print(bb.grep_file("a.txt", "needle").matches[1].line)'
ck "first match text"             "needle here" 'print(bb.grep_file("a.txt", "needle").matches[1].text)'
ck "text can be turned off"       nil 'print(bb.grep_file("a.txt", "needle", {text=false}).matches[1].text)'
ck "max caps the list"            1 'local r = bb.grep_file("a.txt", "needle", {icase=true, max=1}); print(#r.matches)'
ck "count still reports the cap"  1 'local r = bb.grep_file("a.txt", "needle", {icase=true, max=1}); print(r.count)'
ck "no match is count 0"          0 'print(bb.grep_file("a.txt", "absent_xyz").count)'
ck "empty needle is an error"     "nil empty needle" 'local r, e = bb.grep_file("a.txt", ""); print(tostring(r) .. " " .. e)'
ck "missing file reports errno"   "nil No such file or directory" \
	'local r, e = bb.grep_file("no-such-file", "x"); print(tostring(r) .. " " .. e)'

echo "== C. bb.search(dir, needle [, opts]) =="
ck "files with hits"              2 'print(bb.search(".", "needle").files)'
ck "hit count"                    2 'print(bb.search(".", "needle").matches)'
ck "hit carries the path"         "true" 'local r = bb.search(".", "needle"); local seen = false; for _, h in ipairs(r.hits) do if h.path:find("b%.txt") then seen = true end end; print(tostring(seen))'
ck "glob restricts files"         1 'print(bb.search(".", "no match", {glob="*/b.txt"}).files)'
ck "max caps hits"                1 'print(bb.search(".", "needle", {max=1}).matches)'
ck "icase finds the upper line"   3 'print(bb.search(".", "needle", {icase=true}).matches)'
ck "binary files are skipped"     0 'print(bb.search(".", "binary", {glob="*bin.dat"}).files)'
ck "empty needle is an error"     "nil empty needle" 'local r, e = bb.search(".", ""); print(tostring(r) .. " " .. e)'

echo "==== bb-grep-lua: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
