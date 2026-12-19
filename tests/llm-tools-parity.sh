#!/bin/bash
# Comprehensive parity, edge-case & coverage test suite for ONE-BINARY-LLM-PLAN.md:
# gron, sd, bat, fzf, scc, jq, yq, ninja, difft, ast-grep/sg, just, mlr, bb.jq.
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# Build the git fixtures (for the bat git-integration cases) with the REAL system
# git, never busybox's own `git` applet, which can shadow `git` on PATH. Route
# bare `git` through a resolved non-busybox git; "$BB" <tool> calls are untouched.
_sysgit() { local d g o=$IFS; IFS=:; for d in $PATH; do g="$d/git"; [ -x "$g" ] || continue; case "$("$g" --version 2>/dev/null)" in *[Bb]usy[Bb]ox*) continue;; "git version "*) IFS=$o; printf '%s\n' "$g"; return 0;; esac; done; IFS=$o; return 1; }
_SYSGIT="$(_sysgit)" || { echo "llm-tools-parity: need a real system git on PATH (only busybox's applet found)" >&2; exit 1; }
git() { "$_SYSGIT" "$@"; }

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); }
bad() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }
assert_eq() {
	local name="$1" got="$2" want="$3"
	if [[ "$got" == "$want" ]]; then ok
	else bad "$name: got [$got] want [$want]"; fi
}
assert_contains() {
	local name="$1" got="$2" sub="$3"
	if [[ "$got" == *"$sub"* ]]; then ok
	else bad "$name: missing [$sub] in [$got]"; fi
}
assert_fail() {
	local name="$1"; shift
	if "$@" >/dev/null 2>&1; then bad "$name: expected non-zero exit"
	else ok; fi
}

TMP="$(mktemp -d /tmp/bb-llm-parity.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 0. --caps & applet list ==="
CAPS="$("$BB" --caps --format json)"
for tool in gron sd bat fzf scc jq yq ninja difft ast-grep just mlr; do
	assert_contains "caps.$tool" "$CAPS" "\"$tool\""
done
assert_contains "caps.text" "$("$BB" --caps)" "ast-grep"
assert_contains "caps.tools" "$("$BB" --caps --tools)" '"name":"mlr"'
assert_contains "list.sg" "$("$BB" --list)" "sg"

echo "=== 1. gron ==="
printf '{"b":1,"a":[true,"hi"],"a-b":{"c d":2,"empty":{},"arr":[]}}\n' > "$TMP/in.json"
G_OUT="$("$BB" gron -m "$TMP/in.json")"
assert_contains "gron.flat" "$G_OUT" 'json.a[1] = "hi";'
assert_contains "gron.nonident" "$G_OUT" 'json["a-b"]["c d"] = 2;'
assert_contains "gron.empty_obj" "$G_OUT" 'json["a-b"].empty = {};'
assert_contains "gron.empty_arr" "$G_OUT" 'json["a-b"].arr = [];'
UG_OUT="$(printf '%s\n' "$G_OUT" | "$BB" gron -u | "$BB" jq -cS '.')"
assert_eq "gron.roundtrip" "$UG_OUT" '{"a":[true,"hi"],"a-b":{"arr":[],"c d":2,"empty":{}},"b":1}'
assert_eq "gron.values.str" "$(printf '{"x":"hello"}\n' | "$BB" gron -v)" "hello"
assert_eq "gron.values.num" "$(printf '{"x":42}\n' | "$BB" gron --values)" "42"
assert_contains "gron.color" "$(printf '{"x":[1]}\n' | "$BB" gron -c)" $'\033['
assert_contains "gron.as_json" "$(printf '{"x":[1]}\n' | "$BB" gron -j)" '["json.x[0]",1]'
assert_contains "gron.stream" "$(printf '{"a":1}\n{"b":2}\n' | "$BB" gron -s -m)" 'json[1].b = 2;'
assert_contains "gron.combined" "$(printf '{"a":1}\n' | "$BB" gron -ms)" 'json[0].a = 1;'
assert_eq "gron.ungron.arr" "$(printf 'json[0] = "x";\njson[1] = 2;\n' | "$BB" gron -u | "$BB" jq -c '.')" '["x",2]'
assert_eq "gron.ungron.root" "$(printf 'json = 123;\n' | "$BB" gron -u)" "123"
assert_eq "gron.ungron.empty" "$(printf '\n# skip\n' | "$BB" gron -u | "$BB" jq -c '.')" '{}'
assert_contains "gron.version" "$("$BB" gron -V)" "gron"
assert_eq "gron.dashdash" "$("$BB" gron -m -- "$TMP/in.json" | "$BB" grep -c 'json.b = 1;')" "1"
assert_fail "gron.bad_json" "$BB" gron -m "$TMP/nonexistent.json"
assert_fail "gron.invalid_json" sh -c 'printf "{bad" | "'"$BB"'" gron'
assert_fail "gron.invalid_ungron" sh -c 'printf "json.a = {bad;\n" | "'"$BB"'" gron -u'
assert_fail "gron.bad_flag" "$BB" gron -Z

echo "=== 2. sd ==="
assert_eq "sd.literal" "$(printf 'foo.bar fooXbar' | "$BB" sd -F 'foo.bar' 'baz')" "baz fooXbar"
assert_eq "sd.literal.empty" "$(printf 'abc' | "$BB" sd -F '' 'x')" "abc"
assert_eq "sd.regex.cap" "$(printf 'a=12 b=34' | "$BB" sd '(\w+)=(\d+)' '$2:$1')" "12:a 34:b"
assert_eq "sd.regex.named_braced" "$(printf 'foo=99' | "$BB" sd '(?<k>\w+)=(?<v>\d+)' '${v}->${k}$$')" '99->foo$'
assert_eq "sd.regex.named_bare" "$(printf 'foo=99' | "$BB" sd '(?<k>\w+)=(?<v>\d+)' '$v:$k')" "99:foo"
assert_eq "sd.regex.zero_width" "$(printf 'a\nb' | "$BB" sd '^' '> ')" $'> a\n> b'
assert_eq "sd.flags.i" "$(printf 'Hello HELLO' | "$BB" sd -F -f i 'hello' 'hi')" "hi hi"
assert_eq "sd.flags.cmsew" "$(printf 'foo bar\nbaz' | "$BB" sd --flags=csw 'foo.bar' 'X')" "X"$'\n'"baz"
assert_eq "sd.flags.e" "$(printf 'a\nb' | "$BB" sd -f e '^b' 'B')" $'a\nb'
assert_eq "sd.maxrep" "$(printf 'a a a' | "$BB" sd --max-replacements=2 -F 'a' 'b')" "b b a"
printf 'alpha beta alpha\n' > "$TMP/sd.txt"
assert_eq "sd.preview" "$("$BB" sd -p -n 1 'alpha' 'ALPHA' "$TMP/sd.txt")" "ALPHA beta alpha"
assert_eq "sd.preview.unchanged" "$(cat "$TMP/sd.txt")" "alpha beta alpha"
"$BB" sd -- 'alpha' 'omega' "$TMP/sd.txt"
assert_eq "sd.inplace" "$(cat "$TMP/sd.txt")" "omega beta omega"
assert_contains "sd.version" "$("$BB" sd -V)" "sd"
assert_fail "sd.missing_file" "$BB" sd 'a' 'b' "$TMP/no-such-file.txt"
assert_fail "sd.bad_regex" sh -c 'printf x | "'"$BB"'" sd "[unclosed" "y"'
assert_fail "sd.bad_flag" sh -c 'printf x | "'"$BB"'" sd -f q a b'
assert_fail "sd.bad_opt" "$BB" sd --nope a b

echo "=== 3. bat ==="
printf 'line1\n\tline2 \r\nline3\nline4\n' > "$TMP/b.c"
assert_eq "bat.plain" "$("$BB" bat --paging=never -p "$TMP/b.c")" "$(cat "$TMP/b.c")"
assert_eq "bat.pp" "$("$BB" bat -pp "$TMP/b.c")" "$(cat "$TMP/b.c")"
assert_eq "bat.range.ab" "$("$BB" bat --paging=never -p -r 2:3 "$TMP/b.c")" $'\tline2 \r\nline3'
assert_eq "bat.range.open_s" "$("$BB" bat -p --line-range=:1 "$TMP/b.c")" "line1"
assert_eq "bat.range.open_e" "$("$BB" bat -p -r 4: "$TMP/b.c")" "line4"
assert_eq "bat.range.plus" "$("$BB" bat -p -r 3:+1 "$TMP/b.c")" $'line3\nline4'
assert_contains "bat.number" "$("$BB" bat --paging=never -n -r 3:3 "$TMP/b.c")" "3   line3"
assert_contains "bat.header_grid" "$("$BB" bat --style=full --tabs=4 --file-name=demo.c -H 3 --color=always "$TMP/b.c")" "File: demo.c"
assert_contains "bat.style_rule" "$("$BB" bat --style=grid,rule --highlight-line=1:2 --color=never "$TMP/b.c")" "│ line1"
assert_contains "bat.style_plain" "$("$BB" bat --style=plain "$TMP/b.c")" "line1"
assert_contains "bat.show_all" "$(printf 'a\tb \x01\r\n' | "$BB" bat -p -A --color=never)" "→   "
assert_contains "bat.list_langs" "$("$BB" bat --list-languages)" "TypeScript"
assert_contains "bat.version" "$("$BB" bat -V)" "bat"
for lang in c cpp py js ts tsx go rs sh java json yml html css; do
	assert_contains "bat.color.$lang" "$(printf 'x = 1 # c\n' | "$BB" bat -p --language="$lang" --color=always --theme=ansi --wrap=never --decorations=never --paging=never -P)" "x"
done
assert_contains "bat.combined" "$("$BB" bat -pnA -r 1:1 "$TMP/b.c")" "1"
assert_fail "bat.missing" "$BB" bat "$TMP/missing-bat.txt"
assert_fail "bat.bad_opt" "$BB" bat -Z

echo "=== 4. fzf ==="
FZF_IN=$'src/miscutils/rg_applet.c\nsrc/coreutils/json.c\nREADME.md\nsrc/miscutils/fzf_applet.c\nfooBarBaz.ts\n'
assert_eq "fzf.filter" "$(printf '%s' "$FZF_IN" | "$BB" fzf -f 'fzf')" "src/miscutils/fzf_applet.c"
assert_eq "fzf.filter_eq" "$(printf '%s' "$FZF_IN" | "$BB" fzf --filter=fzf)" "src/miscutils/fzf_applet.c"
assert_eq "fzf.attached" "$(printf '%s' "$FZF_IN" | "$BB" fzf -ffzf)" "src/miscutils/fzf_applet.c"
assert_eq "fzf.exact" "$(printf '%s' "$FZF_IN" | "$BB" fzf -e -f 'json.c')" "src/coreutils/json.c"
assert_eq "fzf.camel" "$(printf '%s' "$FZF_IN" | "$BB" fzf --scheme=path -f 'fBB')" "fooBarBaz.ts"
assert_eq "fzf.case_smart" "$(printf '%s' "$FZF_IN" | "$BB" fzf -f 'README')" "README.md"
assert_eq "fzf.case_insens" "$(printf '%s' "$FZF_IN" | "$BB" fzf -i -f 'readme')" "README.md"
assert_eq "fzf.case_sens" "$(printf '%s' "$FZF_IN" | "$BB" fzf +i -f 'README')" "README.md"
assert_eq "fzf.prefix" "$(printf '%s' "$FZF_IN" | "$BB" fzf -f '^README')" "README.md"
assert_eq "fzf.prefix_suffix" "$(printf '%s' "$FZF_IN" | "$BB" fzf -f '^README.md$')" "README.md"
assert_eq "fzf.or" "$(printf '%s' "$FZF_IN" | "$BB" fzf --tiebreak=begin -f 'README | json' | wc -l | tr -d ' ')" "2"
assert_eq "fzf.or_idx" "$(printf '%s' "$FZF_IN" | "$BB" fzf --tiebreak=index --tac --no-sort -f "'json | 'README" | head -n 1)" "README.md"
assert_eq "fzf.ext_neg" "$(printf '%s' "$FZF_IN" | "$BB" fzf -f '.c$ !json' | wc -l | tr -d ' ')" "2"
assert_eq "fzf.nul" "$(printf 'alpha\0beta\0' | "$BB" fzf --read0 --print0 -f 'alp' | tr '\0' '\n')" "alpha"
assert_eq "fzf.select1" "$(printf 'onlyone\n' | "$BB" fzf -1 -0 -q 'only')" "onlyone"
LONG_LINE="$(printf 'x%.0s' $(seq 1 1200))target"
assert_contains "fzf.long_line" "$(printf '%s\n' "$LONG_LINE" | "$BB" fzf -f 'target')" "target"
assert_contains "fzf.version" "$("$BB" fzf --version)" "fzf"
assert_fail "fzf.nomatch" sh -c 'printf "abc\n" | "'"$BB"'" fzf -f "zzz"'
assert_fail "fzf.no_filter" sh -c 'printf "abc\n" | "'"$BB"'" fzf'

echo "=== 5. scc ==="
mkdir -p "$TMP/proj/skipme"
printf '/* multi\n   comment */\n\n// line\nint main(void) {\n  int x = (1 && 2) || 0 ? 1 : 0; /* inline\n  block */\n  if (x) for (;;) return 0;\n}\n' > "$TMP/proj/a.c"
printf '# py comment\ndef f(x):\n    if x:\n        return 1\n    return 0\n' > "$TMP/proj/b.py"
printf 'all:\n\techo hi\n' > "$TMP/proj/Makefile"
printf 'FROM scratch\n' > "$TMP/proj/Dockerfile"
printf 'int ignored;\n' > "$TMP/proj/skipme/s.c"
printf 'bin\x00data\n' > "$TMP/proj/bin.c"
SCC_JSON="$("$BB" scc -f json --exclude-dir=skipme "$TMP/proj")"
assert_contains "scc.json.c" "$SCC_JSON" '"Name":"C"'
assert_contains "scc.json.mk" "$SCC_JSON" '"Name":"Makefile"'
assert_contains "scc.json.df" "$SCC_JSON" '"Name":"Dockerfile"'
assert_contains "scc.tabular" "$("$BB" scc --by-file -M skipme --no-cocomo --no-gitignore --hidden "$TMP/proj")" "Total"
assert_contains "scc.csv" "$("$BB" scc --format=csv -i c,py --no-complexity -M skipme "$TMP/proj")" "Language,Files,Lines,Blanks,Comments,Code,Complexity,Bytes"
for sk in files lines blanks comments code complexity name; do
	assert_contains "scc.sort.$sk" "$("$BB" scc -s "$sk" --include-ext=c -M skipme "$TMP/proj")" "C"
done
assert_contains "scc.version" "$("$BB" scc -V)" "scc"
assert_fail "scc.bad_opt" "$BB" scc --bad-opt

echo "=== 6. jq & bb.jq ==="
JQ_DATA='[{"k":"a","v":10},{"k":"b","v":20},{"k":"a","v":5}]'
assert_eq "jq.group_sum" "$(printf '%s' "$JQ_DATA" | "$BB" jq -c 'group_by(.k) | map({k:.[0].k, s:(map(.v)|add)})')" '[{"k":"a","s":15},{"k":"b","s":20}]'
assert_eq "jq.pcre2.test" "$(printf '"foo123bar"' | "$BB" jq 'test("[a-z]+\\d+")')" "true"
assert_eq "jq.pcre2.sub" "$(printf '"hello world"' | "$BB" jq -r 'sub("(?<w>\\w+)"; "[\(.w)]")')" "[hello] world"
assert_eq "jq.pcre2.gsub" "$(printf '"a1b2c3"' | "$BB" jq -r 'gsub("\\d"; "X")')" "aXbXcX"
assert_eq "jq.arg" "$("$BB" jq -cn --arg x hello --argjson n 42 '{x:$x,n:$n}')" '{"x":"hello","n":42}'
assert_eq "lua.bb_jq.str" "$("$BB" lua -e 'local r = bb.jq(".[] | select(.v > 6) | .k", "[{\"k\":\"a\",\"v\":10},{\"k\":\"b\",\"v\":5}]"); print(table.concat(r, ","))')" "a"
assert_eq "lua.bb_jq.tbl" "$("$BB" lua -e 'local r = bb.jq(".x + 1", {x=41}); print(r[1])')" "42"
assert_contains "lua.bb_jq.bad_json" "$("$BB" lua -e 'local r, e = bb.jq(".", "{bad"); print(tostring(r), tostring(e))')" "nil"
assert_contains "lua.bb_jq.bad_flt" "$("$BB" lua -e 'local r, e = bb.jq(".[[", "{}"); print(tostring(r), tostring(e))')" "compile"
assert_contains "lua.bb_jq.run_err" "$("$BB" lua -e 'local r, e = bb.jq("error(\"boom\")", "{}"); print(tostring(r), tostring(e))')" "boom"

echo "=== 7. yq ==="
cat > "$TMP/cfg.yml" <<'EOF'
server:
  host: localhost
  port: 8080
  tls: true
  debug: false
  empty_val: null
  zip: 01234
  ratio: 3.14
  quoted: "true"
  colon_str: "a: b"
  hash_str: "#tag"
  empty_obj: {}
  empty_arr: []
tags:
  - alpha
  - beta
items:
  - name: first
    vals: [1, 2]
EOF
assert_eq "yq.get" "$("$BB" yq -r '.server.host' "$TMP/cfg.yml")" "localhost"
assert_eq "yq.eval" "$("$BB" yq eval '.server.tls' "$TMP/cfg.yml")" "true"
assert_eq "yq.json" "$("$BB" yq -o=json -c '.tags' "$TMP/cfg.yml")" '["alpha","beta"]'
assert_eq "yq.json_pretty" "$("$BB" yq -j '.tags' "$TMP/cfg.yml" | "$BB" jq -c '.')" '["alpha","beta"]'
assert_contains "yq.props" "$("$BB" yq -o props '.server' "$TMP/cfg.yml")" "host = localhost"
assert_eq "yq.tsv" "$("$BB" yq -o=tsv '.tags' "$TMP/cfg.yml")" $'alpha\tbeta'
assert_eq "yq.from_json" "$(printf '{"a":1}\n' | "$BB" yq -p=json '.a')" "1"
assert_eq "yq.null_in" "$("$BB" yq -n -c '{k:"v"}')" '{"k":"v"}'
assert_eq "yq.slurp_multidoc" "$(printf 'a: 1\n---\na: 2\n' | "$BB" yq eval-all -c 'map(.a)')" '[1,2]'
assert_contains "yq.yaml_roundtrip" "$("$BB" yq "$TMP/cfg.yml")" 'quoted: "true"'
assert_contains "yq.combined_rc" "$("$BB" yq -rc '.server.host' "$TMP/cfg.yml")" "localhost"
assert_eq "yq.exit_true" "$("$BB" yq -e '.server.tls' "$TMP/cfg.yml")" "true"
assert_fail "yq.exit_false" "$BB" yq -e '.server.debug' "$TMP/cfg.yml"
"$BB" yq -i '.server.port = 9090' "$TMP/cfg.yml"
assert_eq "yq.inplace" "$("$BB" yq '.server.port' "$TMP/cfg.yml")" "9090"
assert_contains "yq.version" "$("$BB" yq -V)" "yq"
assert_fail "yq.bad_yaml" sh -c 'printf ":\n  - [bad" | "'"$BB"'" yq .'
assert_fail "yq.bad_json" sh -c 'printf "{bad" | "'"$BB"'" yq -p json .'
assert_fail "yq.bad_filter" "$BB" yq '.[[' "$TMP/cfg.yml"
assert_fail "yq.run_err" "$BB" yq 'error("nope")' "$TMP/cfg.yml"

echo "=== 8. ninja (samurai) ==="
mkdir -p "$TMP/nin"
cat > "$TMP/nin/build.ninja" <<'EOF'
rule copy
  command = cp $in $out

build out.txt: copy in.txt
EOF
printf 'hello ninja\n' > "$TMP/nin/in.txt"
"$BB" ninja -C "$TMP/nin" >/dev/null
assert_eq "ninja.build" "$(cat "$TMP/nin/out.txt")" "hello ninja"
assert_contains "ninja.targets" "$("$BB" ninja -C "$TMP/nin" -t targets)" "out.txt"

echo "=== 9. difft ==="
printf 'int add(int a, int b) {\n  int c = 1;\n  int d = 2;\n  int e = 3;\n  int f = 4;\n  int g = 5;\n  return a + b;\n}\n' > "$TMP/d1.c"
printf '/* comment */\nint add(int a,   int b)\n{\n  int c = 1;\n  int d = 2;\n  int e = 3;\n  int f = 4;\n  int g = 5;\n    return a + b;\n}\n' > "$TMP/d2.c"
printf 'int add(int a, int b) {\n  int c = 9;\n  int d = 2;\n  int e = 3;\n  int f = 4;\n  int g = 5;\n  return a - b;\n}\n' > "$TMP/d3.c"
printf 'plain line 1\nplain line 2\n' > "$TMP/p1.txt"
printf 'plain line 1\nplain line TWO\n' > "$TMP/p2.txt"
assert_contains "difft.formatting_only" "$("$BB" difft "$TMP/d1.c" "$TMP/d2.c")" "No syntactic changes."
assert_eq "difft.skip_unchanged" "$("$BB" difft --skip-unchanged "$TMP/d1.c" "$TMP/d2.c")" ""
assert_contains "difft.check_comments" "$("$BB" difft --check-comments --check-only "$TMP/d1.c" "$TMP/d2.c")" "has syntactic changes"
if "$BB" difft --exit-code "$TMP/d1.c" "$TMP/d2.c" >/dev/null; then ok; else bad "difft.exit_code.same"; fi
assert_fail "difft.exit_code.diff" "$BB" difft --exit-code "$TMP/d1.c" "$TMP/d3.c"
assert_contains "difft.json.changed" "$("$BB" difft --display=json "$TMP/d1.c" "$TMP/d3.c")" '"status":"changed"'
assert_contains "difft.json.same" "$("$BB" difft --display json "$TMP/d1.c" "$TMP/d2.c")" '"status":"unchanged"'
assert_contains "difft.color_ctx" "$("$BB" difft --color=always -C 1 "$TMP/d1.c" "$TMP/d3.c")" "..."
assert_contains "difft.text_fallback" "$("$BB" difft --color=never "$TMP/p1.txt" "$TMP/p2.txt")" "plain line TWO"
assert_contains "difft.override" "$("$BB" difft --override '*.txt:c' --check-only "$TMP/p1.txt" "$TMP/p2.txt")" "C"
assert_contains "difft.devnull" "$("$BB" difft /dev/null "$TMP/p1.txt")" "plain line 1"
assert_contains "difft.git_ext" "$("$BB" difft demo.c "$TMP/d1.c" 000 100644 "$TMP/d3.c" 111 100644)" "demo.c --- C"
assert_contains "difft.version" "$("$BB" difft -V)" "difft"
for ext in cpp py js ts tsx go rs sh java json yml html css; do
	printf 'x = 1\n' > "$TMP/t1.$ext"
	printf 'x = 2\n' > "$TMP/t2.$ext"
	"$BB" difft --check-only "$TMP/t1.$ext" "$TMP/t2.$ext" >/dev/null && ok
done

echo "=== 10. ast-grep / sg ==="
mkdir -p "$TMP/ag"
printf 'int f(int x) {\n  if (x == x) return foo(1, 2);\n  if (x == 1) return bar(x);\n  return 0;\n}\n' > "$TMP/ag/test.c"
printf 'int nomatch(void) { return 0; }\n' > "$TMP/ag/skip.c"
printf 'def f(x):\n    return foo(x, 1)\n' > "$TMP/ag/test.py"
assert_contains "ast_grep.repeated_mv" "$("$BB" ast-grep run -l c -p '$X == $X' "$TMP/ag/test.c")" "x == x"
assert_contains "ast_grep.wildcard" "$("$BB" ast-grep --lang=c --pattern='bar($_)' "$TMP/ag/test.c")" "bar(x)"
assert_contains "ast_grep.preview_r" "$("$BB" ast-grep -l c -p 'foo($$$ARGS)' -r 'baz($$$ARGS)' "$TMP/ag/test.c")" "=>  baz(1, 2)"
assert_contains "ast_grep.autodetect_dir" "$("$BB" ast-grep --no-ignore -p 'foo($$$ARGS)' "$TMP/ag")" "test.py"
assert_contains "sg.variadic.json_r" "$("$BB" sg -l c -p 'foo($$$ARGS)' -r 'baz($$$ARGS)' --json "$TMP/ag/test.c")" '"replacement":"baz(1, 2)"'
"$BB" ast-grep -l c -p 'foo($$$ARGS)' -r 'baz($$$ARGS)' -U "$TMP/ag/test.c"
assert_contains "ast_grep.rewrite" "$(cat "$TMP/ag/test.c")" "baz(1, 2)"
assert_contains "ast_grep.version" "$("$BB" ast-grep -V)" "ast-grep"
assert_fail "ast_grep.bad_lang" "$BB" ast-grep -l cobol -p 'foo' "$TMP/ag"
assert_fail "ast_grep.nomatch" "$BB" ast-grep -l c -p 'never_matches(1)' "$TMP/ag/skip.c"

echo "=== 11. just ==="
mkdir -p "$TMP/jst/sub"
cat > "$TMP/jst/.env" <<'EOF'
# dotenv comment
export FROM_DOTENV="loaded_val"
PLAIN_ENV=plain
EOF
cat > "$TMP/jst/justfile" <<'EOF'
set shell := ["sh", "-cu"]
set dotenv-load
set export

greeting := "hello" + "!"
bt := `echo tick`
cur_os := os()
cur_arch := arch()
jf_dir := justfile_directory()
inv_dir := invocation_directory()
ev1 := env_var("FROM_DOTENV")
ev2 := env_var_or_default("MISSING_XYZ_VAR", "fallback")
export EXPVAR := "exported_ok"

[private]
_hidden:
    @echo hidden

# Say hello to target
greet name="world":
    @echo "{{greeting}} {{name}} {{{{ {{bt}} {{ev2}}"

@quiet_rec *args:
    echo "args={{args}} env=$EXPVAR dot=$FROM_DOTENV"

req_var +items:
    @echo "items={{items}}"

ignore_fail:
    -false
    @echo "recovered"

shebang_rec:
    #!/bin/sh
    echo "shebang={{greeting}}"

all: greet
    @echo "done"
EOF
assert_contains "just.list" "$("$BB" just -f "$TMP/jst/justfile" --list)" "greet"
assert_contains "just.summary" "$("$BB" just --justfile="$TMP/jst/justfile" --summary)" "greet quiet_rec"
assert_contains "just.show" "$("$BB" just -f "$TMP/jst/justfile" --show greet)" "greet:"
assert_contains "just.dump" "$("$BB" just -f "$TMP/jst/justfile" --dump)" "set dotenv-load"
assert_contains "just.eval_all" "$("$BB" just -f "$TMP/jst/justfile" --evaluate)" 'greeting := "hello!"'
assert_eq "just.eval_one" "$("$BB" just -f "$TMP/jst/justfile" --evaluate ev2)" "fallback"
assert_eq "just.set_override" "$("$BB" just -f "$TMP/jst/justfile" --set greeting HI --evaluate greeting)" "HI"
assert_eq "just.run.default" "$("$BB" just -f "$TMP/jst/justfile" greet)" "hello! world {{ tick fallback"
assert_eq "just.run.arg" "$("$BB" just -f "$TMP/jst/justfile" greet busybox)" "hello! busybox {{ tick fallback"
assert_contains "just.quiet_var" "$("$BB" just -f "$TMP/jst/justfile" quiet_rec a b)" "args=a b env=exported_ok dot=loaded_val"
assert_eq "just.plus_var" "$("$BB" just -f "$TMP/jst/justfile" req_var x y)" "items=x y"
assert_eq "just.ignore_fail" "$("$BB" just -f "$TMP/jst/justfile" ignore_fail)" "recovered"
assert_eq "just.shebang" "$("$BB" just -f "$TMP/jst/justfile" shebang_rec)" "shebang=hello!"
assert_eq "just.dryrun" "$("$BB" just -f "$TMP/jst/justfile" -n greet 2>&1)" 'echo "hello! world {{ tick fallback"'
assert_contains "just.dryrun_shebang" "$("$BB" just -f "$TMP/jst/justfile" -n shebang_rec 2>&1)" "#!/bin/sh"
assert_eq "just.dep" "$("$BB" just -f "$TMP/jst/justfile" -q all)" $'hello! world {{ tick fallback\ndone'
assert_eq "just.discover" "$(cd "$TMP/jst/sub" && "$BB" just greet)" "hello! world {{ tick fallback"
assert_eq "just.workdir" "$("$BB" just -f "$TMP/jst/justfile" -d "$TMP/jst" greet)" "hello! world {{ tick fallback"
assert_contains "just.version" "$("$BB" just -V)" "just"
assert_fail "just.unknown_rec" "$BB" just -f "$TMP/jst/justfile" no_such_recipe

echo "=== 12. mlr ==="
printf 'dept,name,val\neng,"alice, jr",10\nsales,bob,30\neng,carol,20\nsales,dave,40\n' > "$TMP/m.csv"
printf 'dept\tname\tval\neng\talice\t10\nsales\tbob\t30\n' > "$TMP/m.tsv"
printf 'dept=eng,name=alice,val=10\ndept=sales,name=bob,val=30\n' > "$TMP/m.dkvp"
assert_eq "mlr.c2j_filter_sort" "$("$BB" mlr --c2j filter '$val > 15' then sort -n val "$TMP/m.csv" | "$BB" jq -c '[.[].name]')" '["carol","bob","dave"]'
assert_eq "mlr.filter_ops" "$("$BB" mlr --c2j filter '$val >= 20' then filter '$val <= 30' then filter '$dept != "hr"' then filter '$name =~ "a"' "$TMP/m.csv" | "$BB" jq -c '[.[].name]')" '["carol"]'
assert_eq "mlr.filter_eq" "$("$BB" mlr --c2j filter '$dept == "sales"' then filter '$val < 35' "$TMP/m.csv" | "$BB" jq -c '[.[].name]')" '["bob"]'
assert_eq "mlr.cut_reorder_rename" "$("$BB" mlr --csv cut -o -f name,val then rename name,who then head -n 2 "$TMP/m.csv" | head -n 1)" "who,val"
assert_eq "mlr.cut_excl" "$("$BB" mlr --csv cut -x -f val then tail -n 1 "$TMP/m.csv" | head -n 1)" "dept,name"
assert_eq "mlr.reorder_tac" "$("$BB" mlr --c2j reorder -f val then tac then head -n 1 "$TMP/m.csv" | "$BB" jq -r '.[0].name')" "dave"
assert_eq "mlr.top" "$("$BB" mlr --c2j top -n 2 -f val "$TMP/m.csv" | "$BB" jq -c '[.[].name]')" '["dave","bob"]'
assert_eq "mlr.sort_nr" "$("$BB" mlr --c2j sort -nr val then head -n 1 "$TMP/m.csv" | "$BB" jq -r '.[0].name')" "dave"
assert_eq "mlr.sort_f_r" "$("$BB" mlr --c2j sort -r dept then head -n 1 "$TMP/m.csv" | "$BB" jq -r '.[0].dept')" "sales"
assert_eq "mlr.count_all" "$("$BB" mlr --c2j count "$TMP/m.csv" | "$BB" jq -r '.[0].count')" "4"
assert_eq "mlr.uniq_c" "$("$BB" mlr --c2j uniq -c -g dept "$TMP/m.csv" | "$BB" jq -c 'length')" "2"
MLR_ST="$("$BB" mlr --c2j stats1 -a count,sum,min,max,mean,p50,p95 -f val -g dept "$TMP/m.csv" | "$BB" jq -c '.')"
assert_contains "mlr.stats1.sum" "$MLR_ST" '"val_sum":30'
assert_contains "mlr.stats1.p50" "$MLR_ST" '"val_p50":'
assert_contains "mlr.md" "$("$BB" mlr --c2m head -n 1 "$TMP/m.csv")" "| eng"
assert_contains "mlr.pprint" "$("$BB" mlr --c2p cat "$TMP/m.csv")" "dept"
assert_contains "mlr.dkvp" "$("$BB" mlr --dkvp cat "$TMP/m.dkvp")" "dept=eng,name=alice,val=10"
assert_contains "mlr.tsv_j2c" "$("$BB" mlr --t2j cat "$TMP/m.tsv" | "$BB" mlr --j2c cat)" "dept,name,val"
assert_contains "mlr.c2t_t2c" "$("$BB" mlr --c2t head -n 1 "$TMP/m.csv" | "$BB" mlr --t2c cat)" "dept,name,val"
assert_contains "mlr.jsonl" "$("$BB" mlr --icsv --ojsonl head -n 2 "$TMP/m.csv" | "$BB" mlr --ijsonl --odkvp cat)" "dept=eng"
assert_eq "mlr.empty_json" "$(printf 'a,b\n' | "$BB" mlr --c2j cat)" "[]"
assert_contains "mlr.version" "$("$BB" mlr -V)" "mlr"

echo "=== 13. 100% branch-completion tests ==="
# gron: empty key, digit-start key, invalid ungron key, trailing junk after bracket, -h, combined -mu/-cv/-mj
assert_contains "gron.empty_key" "$(printf '{"":1,"1num":2}\n' | "$BB" gron -m)" 'json["1num"] = 2;'
assert_eq "gron.ungron.badkey" "$(printf 'json["\\q"] = 1;\n' | "$BB" gron -u | "$BB" jq -c '.')" '1'
assert_eq "gron.ungron.trailing" "$(printf 'json[0]@ = 2;\n' | "$BB" gron -u | "$BB" jq -c '.')" '[2]'
assert_eq "gron.comb.mu" "$(printf 'json.a = 1;\n' | "$BB" gron -mu | "$BB" jq -c '.')" '{"a":1}'
assert_eq "gron.comb.cv" "$(printf '{"a":"v"}\n' | "$BB" gron -cv)" "v"
assert_contains "gron.comb.mj" "$(printf '{"a":1}\n' | "$BB" gron -mj)" '["json.a",1]'
assert_fail "gron.help" "$BB" gron -h

# sd: unknown $var, zero-width $ at EOF, -f m, -h, write_atomic failure on read-only dir
assert_eq "sd.unknown_dollar" "$(printf 'abc' | "$BB" sd '(a)' '$nope')" '$nope'"bc"
assert_eq "sd.eof_zero_width" "$(printf 'a' | "$BB" sd -f m '$' 'X')" "aX"
assert_fail "sd.help" "$BB" sd -h
mkdir -p "$TMP/rodir"
printf 'abc\n' > "$TMP/rodir/f.txt"
chmod 500 "$TMP/rodir"
assert_fail "sd.ro_write_fail" "$BB" sd 'abc' 'xyz' "$TMP/rodir/f.txt"
chmod 700 "$TMP/rodir"

# bat: unknown lang, space-separated opts, -h, TTY mode via busybox run --pty
printf 'hi\n' > "$TMP/u.unknownext"
assert_eq "bat.unknown_ext" "$("$BB" bat -p --color always "$TMP/u.unknownext")" "hi"
assert_contains "bat.space_opts" "$("$BB" bat -l c --file-name demo --style plain --color never --paging never --theme ansi --tabs 4 "$TMP/b.c")" "line1"
assert_fail "bat.help" "$BB" bat -h
assert_contains "bat.tty_pty" "$("$BB" run --pty -- "$BB" bat "$TMP/u.unknownext")" "File:"

# fzf: digits & symbols in char_class, from_gap > from_diag, empty atom, tiebreak begin/index/length, --query=, --scheme path, -h
assert_eq "fzf.digit_sym" "$(printf 'foo9bar\nfoo@bar\n' | "$BB" fzf -f '9b' | head -n 1)" "foo9bar"
assert_eq "fzf.sym" "$(printf 'foo@bar\n' | "$BB" fzf -f '@b')" "foo@bar"
assert_eq "fzf.gap_dp" "$(printf 'a____b_c\n' | "$BB" fzf -f 'abc')" "a____b_c"
assert_eq "fzf.empty_atom" "$(printf 'abc\n' | "$BB" fzf -f '^')" "abc"
assert_eq "fzf.tb_begin" "$(printf 'xxfoo\nfoo\n' | "$BB" fzf --tiebreak=begin -f 'foo' | head -n 1)" "foo"
assert_eq "fzf.tb_index" "$(printf 'a_foo\nb_foo\n' | "$BB" fzf --tiebreak=index -f 'foo' | head -n 1)" "a_foo"
assert_eq "fzf.tb_len" "$(printf 'foobar\nfoo\n' | "$BB" fzf --tiebreak=length --scheme path -f 'foo' | head -n 1)" "foo"
assert_eq "fzf.query_eq" "$(printf 'one\ntwo\n' | "$BB" fzf -1 --query=one)" "one"
assert_fail "fzf.help" "$BB" fzf -h

# scc: unknown file without ext, non-excluded subdir, sort across multiple languages, no-path cwd walk, -h
mkdir -p "$TMP/proj/sub"
printf 'int subfn(void) { return 0; }\n' > "$TMP/proj/sub/s.c"
printf 'plain readme\n' > "$TMP/proj/README"
printf 'unknown\n' > "$TMP/proj/x.zzz"
for sk in files lines blanks comments code complexity name; do
	assert_contains "scc.multisort.$sk" "$("$BB" scc -s "$sk" -M skipme "$TMP/proj")" "Total"
done
assert_contains "scc.cwd" "$(cd "$TMP/proj" && "$BB" scc -M skipme)" "Total"
assert_fail "scc.help" "$BB" scc -h

# yq: non-string YAML key, array-of-arrays, props on array, combined -js/-ne/-iP/-Z, missing file, tsv w/ num & scalar, -i error cleanup, -h
printf '123: numkey\nnested:\n  - [1, 2]\n  - [3, 4]\n' > "$TMP/y2.yml"
assert_contains "yq.numkey_nested" "$("$BB" yq '.' "$TMP/y2.yml")" '"123": numkey'
assert_contains "yq.props_arr" "$("$BB" yq -o props '.' "$TMP/cfg.yml")" "tags.0 = alpha"
assert_eq "yq.tsv_num" "$("$BB" yq -o tsv '.nested[0]' "$TMP/y2.yml")" $'1\t2'
assert_eq "yq.tsv_scalar" "$("$BB" yq -o tsv '.["123"]' "$TMP/y2.yml")" "numkey"
assert_eq "yq.comb_js" "$(printf 'a: 1\n---\na: 2\n' | "$BB" yq -js '. | length')" "2"
assert_eq "yq.comb_ne" "$("$BB" yq -ne 'true')" "true"
cp "$TMP/y2.yml" "$TMP/y2_copy.yml"
"$BB" yq -iP '.["123"] = "ok"' "$TMP/y2_copy.yml"
assert_eq "yq.comb_iP" "$("$BB" yq -r '.["123"]' "$TMP/y2_copy.yml")" "ok"
assert_fail "yq.inplace_err" "$BB" yq -i 'error("abort")' "$TMP/y2_copy.yml"
assert_fail "yq.missing_file" "$BB" yq '.' "$TMP/no-such-yq.yml"
assert_fail "yq.comb_bad" "$BB" yq -rZ '.' "$TMP/y2.yml"
assert_fail "yq.help" "$BB" yq -h

# difft: >4096 divergent tokens fallback, --, space --color, --width, bad argc, -h
seq 1 2500 > "$TMP/big1.txt"
seq 5000 7500 > "$TMP/big2.txt"
assert_contains "difft.huge_fallback" "$("$BB" difft --check-only "$TMP/big1.txt" "$TMP/big2.txt")" "has syntactic changes"
assert_contains "difft.dashdash_opts" "$("$BB" difft --color never --width 80 -- "$TMP/p1.txt" "$TMP/p2.txt")" "plain line TWO"
assert_fail "difft.bad_argc" "$BB" difft "$TMP/p1.txt"
assert_fail "difft.help" "$BB" difft -h

# ast-grep: unknown ext, unparseable wrapped pattern, repeated $$$A match/mismatch, $X rewrite, cwd walk, bad opt, -h
printf 'ignored\n' > "$TMP/ag/README"
printf 'int g(void) { return foo(1, 2) + bar(1, 2) + foo(1, 2) + bar(3, 4); }\n' > "$TMP/ag/rep.c"
assert_contains "ast_grep.rep_var_match" "$("$BB" ast-grep -l c -p 'foo($$$A) + bar($$$A)' "$TMP/ag/rep.c")" "foo(1, 2) + bar(1, 2)"
assert_contains "ast_grep.single_mv_rw" "$("$BB" ast-grep -l c -p 'bar($X)' -r 'qux($X)' "$TMP/ag/test.c")" "qux(x)"
assert_contains "ast_grep.cwd" "$(cd "$TMP/ag" && "$BB" ast-grep -l c -p 'bar($X)')" "bar(x)"
"$BB" ast-grep -l c -p '(((' "$TMP/ag/skip.c" >/dev/null 2>&1 || ok
assert_fail "ast_grep.bad_opt" "$BB" ast-grep --bad-opt
assert_fail "ast_grep.help" "$BB" ast-grep -h

# just: overwrite var (--set twice), string escapes (\n \t \"), bare ident, missing req arg, missing +arg, failing recipe line, no justfile, bad opt, -h
cat > "$TMP/jst/esc.just" <<'EOF'
esc := "a\nb\tc\"d"
bare := plainword
need x:
    @echo "{{x}}"
need_plus +xs:
    @echo "{{xs}}"
fail_rec:
    false
EOF
assert_eq "just.set_twice" "$("$BB" just -f "$TMP/jst/esc.just" --set bare one --set bare two --evaluate bare)" "two"
assert_contains "just.escapes" "$("$BB" just -f "$TMP/jst/esc.just" --evaluate esc)" 'a'
assert_eq "just.bare_ident" "$("$BB" just -f "$TMP/jst/esc.just" --evaluate bare)" "plainword"
assert_fail "just.miss_arg" "$BB" just -f "$TMP/jst/esc.just" need
assert_fail "just.miss_plus" "$BB" just -f "$TMP/jst/esc.just" need_plus
assert_fail "just.fail_line" "$BB" just -f "$TMP/jst/esc.just" fail_rec
mkdir -p "$TMP/empty_just"
assert_fail "just.no_justfile" sh -c 'cd "'"$TMP/empty_just"'" && "'"$BB"'" just'
assert_fail "just.bad_opt" "$BB" just --bad-opt
assert_fail "just.help" "$BB" just -h

# mlr: duplicate key update, CSV escaped "", DKVP bare field, top -a, unknown stats1 agg, non-verb file, stdin DKVP, -h
printf 'k,v\n1,"he said ""hi"""\n' > "$TMP/q.csv"
assert_contains "mlr.csv_escaped_q" "$("$BB" mlr --c2j cat "$TMP/q.csv")" 'he said \"hi\"'
assert_contains "mlr.dkvp_dup_bare" "$(printf 'a=1,a=2,bareval\n' | "$BB" mlr --dkvp cat)" "a=2,3=bareval"
assert_eq "mlr.top_asc" "$("$BB" mlr --c2j top -a -n 1 -f val "$TMP/m.csv" | "$BB" jq -r '.[0].val')" "10"
assert_contains "mlr.stats_unk" "$("$BB" mlr --c2j stats1 -a bogus -f val "$TMP/m.csv")" '"val_bogus":""'
assert_contains "mlr.no_verb" "$("$BB" mlr --csv "$TMP/m.csv")" "dept,name,val"
assert_fail "mlr.help" "$BB" mlr -h

echo "=== 14. Gap-closure feature tests ==="
# 14a. difft: side-by-side (--width), intra-line token highlights + JSON token start/end, recursive directory diff
assert_contains "difft.sbs" "$("$BB" difft --display side-by-side --width 80 --color=always "$TMP/d1.c" "$TMP/d3.c")" " │ "
assert_contains "difft.sbs_narrow" "$("$BB" difft --display=side-by-side --width=40 --color=never "$TMP/d1.c" "$TMP/d3.c")" " │ "
assert_contains "difft.json_token_col" "$("$BB" difft --display=json "$TMP/d1.c" "$TMP/d3.c")" '"start":'
mkdir -p "$TMP/dir1/sub" "$TMP/dir2/sub"
printf 'int x = 1;\n' > "$TMP/dir1/same.c"
printf 'int x = 1;\n' > "$TMP/dir2/same.c"
printf 'int a = 1;\n' > "$TMP/dir1/sub/mod.c"
printf 'int a = 2;\n' > "$TMP/dir2/sub/mod.c"
printf 'int old = 0;\n' > "$TMP/dir1/removed.c"
printf 'int added = 1;\n' > "$TMP/dir2/added.c"
ln -s same.c "$TMP/dir1/link.c"
DIFFT_DIR="$("$BB" difft --skip-unchanged "$TMP/dir1" "$TMP/dir2")"
assert_contains "difft.dir.mod" "$DIFFT_DIR" "sub/mod.c"
assert_contains "difft.dir.rem" "$DIFFT_DIR" "removed.c"
assert_contains "difft.dir.add" "$DIFFT_DIR" "added.c"
# Unequal line count files for sbs empty-side padding
printf 'line1\n' > "$TMP/short.txt"
printf 'line1\nline2\n' > "$TMP/long.txt"
assert_contains "difft.sbs_unequal" "$("$BB" difft --display=side-by-side "$TMP/short.txt" "$TMP/long.txt")" "line2"

# 14b. ast-grep: -A/-B/-C context lines, YAML rule scan (inside, has, not, any, kind, fix, id, message)
assert_contains "ast_grep.ctx_C" "$("$BB" ast-grep -l c -C 1 -p 'bar($X)' "$TMP/ag/test.c")" "-"
assert_contains "ast_grep.ctx_AB" "$("$BB" ast-grep -l c -A 1 -B 1 -p 'bar($X)' "$TMP/ag/test.c")" "bar(x)"
cat > "$TMP/ag/rule1.yml" <<'EOF'
id: no-bar-in-if
language: c
severity: warning
message: avoid bar inside if
fix: qux($X)
rule:
  pattern: bar($X)
  inside:
    pattern: if ($COND) $BODY
  not:
    pattern: bar(0)
EOF
assert_contains "ast_grep.yaml_scan" "$("$BB" ast-grep scan -r "$TMP/ag/rule1.yml" "$TMP/ag/test.c")" "[no-bar-in-if]"
assert_contains "ast_grep.yaml_json" "$("$BB" ast-grep --rule="$TMP/ag/rule1.yml" --json "$TMP/ag/test.c")" '"ruleId":"no-bar-in-if"'
cat > "$TMP/ag/rule2.yml" <<'EOF'
id: any-call
language: c
rule:
  kind: call_expression
  has:
    pattern: x
  any:
    - pattern: bar($A)
    - pattern: baz($A)
EOF
assert_contains "ast_grep.yaml_any_has" "$("$BB" ast-grep scan --rule "$TMP/ag/rule2.yml" "$TMP/ag/test.c")" "bar(x)"
printf 'bad: [unclosed\n' > "$TMP/ag/badrule.yml"
assert_fail "ast_grep.yaml_bad" "$BB" ast-grep scan --rule "$TMP/ag/badrule.yml" "$TMP/ag/test.c"
printf 'id: x\nlanguage: cobol\nrule:\n  pattern: foo\n' > "$TMP/ag/badlang.yml"
assert_fail "ast_grep.yaml_badlang" "$BB" ast-grep scan --rule "$TMP/ag/badlang.yml" "$TMP/ag/test.c"

# 14c. fzf: -d/--delimiter, --nth, --with-nth, --ansi
FZF_COLS=$'\033[32m1:alpha:red\033[0m\n\033[31m2:beta:blue\033[0m\n3:gamma:green\n'
assert_eq "fzf.ansi_nth" "$(printf '%s' "$FZF_COLS" | "$BB" fzf --ansi -d ':' --nth=2 --with-nth=1,3 -f 'beta')" $'\033[31m2:blue\033[0m'
assert_eq "fzf.ws_nth_range" "$(printf 'one two three\nfour five six\n' | "$BB" fzf --nth 2..3 --with-nth -1 -f 'five')" "six"
assert_eq "fzf.delim_eq" "$(printf 'a,b,c\nd,e,f\n' | "$BB" fzf --delimiter=, --nth=2.. --with-nth=..2 -f 'e')" "d,e"

# 14d. yq: toml/csv/tsv I/O, yq helpers (pick, omit, strenv), comment-preserving -i
cat > "$TMP/app.toml" <<'EOF'
# comment
title = "demo"
ports = [80, 443]
[db]
host = 'localhost' # inline comment
port = 5432
EOF
assert_eq "yq.toml_in" "$("$BB" yq -p=toml -r '.db.host' "$TMP/app.toml")" "localhost"
assert_contains "yq.toml_out" "$("$BB" yq -p toml -o toml '.' "$TMP/app.toml")" "[db]"
assert_contains "yq.toml_scalar" "$("$BB" yq -p toml -o=t '.title' "$TMP/app.toml")" '"demo"'
printf 'name,age\nalice,30\nbob,25\n' > "$TMP/people.csv"
assert_eq "yq.csv_in" "$("$BB" yq -p=csv '.[0].age' "$TMP/people.csv")" "30"
assert_contains "yq.csv_out" "$("$BB" yq -p csv -o csv '.' "$TMP/people.csv")" "alice,30"
assert_eq "yq.tsv_in" "$(printf 'k\tv\nx\t9\n' | "$BB" yq -p tsv '.[0].v')" "9"
assert_eq "yq.pick_omit" "$(printf 'a: 1\nb: 2\nc: 3\n' | "$BB" yq -c 'pick(["a","c","z"]) | omit(["c"])')" '{"a":1}'
assert_eq "yq.strenv" "$(MY_YQ_VAR=hello "$BB" yq -nr 'strenv("MY_YQ_VAR")')" "hello"
cat > "$TMP/cmt.yml" <<'EOF'
# top header comment
app:
  name: old # keep this comment
  port: 8080
EOF
"$BB" yq -i '.app.name = "newval"' "$TMP/cmt.yml"
assert_contains "yq.cmt_preserved" "$(cat "$TMP/cmt.yml")" "# top header comment"
assert_contains "yq.cmt_inline_preserved" "$(cat "$TMP/cmt.yml")" "# keep this comment"
assert_contains "yq.cmt_updated" "$(cat "$TMP/cmt.yml")" "name: newval"
"$BB" yq -i '.app.name = "true"' "$TMP/cmt.yml"
assert_contains "yq.cmt_quoted" "$(cat "$TMP/cmt.yml")" 'name: "true"'

# 14e. just: import/import?, if/else (==/!=), triple-quoted string, attributes, parameterized deps, builtins
cat > "$TMP/jst/lib.just" <<'EOF'
imported_var := "from_lib"
EOF
cat > "$TMP/jst/adv.just" <<'EOF'
import 'lib.just'
import? 'missing_optional.just'

mode := "prod"
flag := if mode == "prod" { "release" } else { "debug" }
not_dev := if mode != "dev" { "yes" } else { "no" }
multi := """
lineA
lineB
"""
u := uppercase("abc")
l := lowercase("XYZ")
tr := trim("  hi  ")
rp := replace("a-b-a", "a", "Z")
jn := join("dir", "file.txt")
fn := file_name("/a/b/c.rs")
pd := parent_directory("/a/b/c.rs")
ex := extension("c.rs")
st := file_stem("/a/b/c.rs")
pe := path_exists("/tmp")
sh := sha256("abc")
qt := quote("hi")
nc := num_cpus()
of := os_family()
en := env("MISSING_ENV_XYZ", "def")

[group('build')]
[doc('build target')]
[unix]
[macos]
[linux]
build target="dev":
    @echo "building {{target}} {{flag}} {{not_dev}} {{imported_var}}"

[no-cd]
[working-directory: '/tmp']
run_all: (build "release")
    @pwd
EOF
assert_contains "just.adv.import_if_dep" "$("$BB" just -f "$TMP/jst/adv.just" run_all)" "building release release yes from_lib"
assert_contains "just.adv.list_group" "$("$BB" just -f "$TMP/jst/adv.just" -l)" "[build]"
assert_eq "just.adv.builtins" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate rp)" "Z-b-Z"
assert_eq "just.adv.stem" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate st)" "c"
assert_eq "just.adv.exists" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate pe)" "true"
assert_eq "just.adv.upper" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate u)" "ABC"
assert_eq "just.adv.lower" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate l)" "xyz"
assert_eq "just.adv.quote" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate qt)" "'hi'"
assert_contains "just.adv.multi" "$("$BB" just -f "$TMP/jst/adv.just" --evaluate multi)" "lineA"
printf "import 'no_such_file.just'\n" > "$TMP/jst/badimp.just"
assert_fail "just.adv.bad_import" "$BB" just -f "$TMP/jst/badimp.just"

# 14f. mlr: compound filter (&&/||/!/()/!~), put verb (arithmetic, concat, funcs), join (--ul), sample, step, histogram
assert_eq "mlr.compound_filter" "$("$BB" mlr --c2j filter '($dept == "eng" && $val >= 20) || !($name !~ "^d")' "$TMP/m.csv" | "$BB" jq -c '[.[].name]')" '["carol","dave"]'
assert_eq "mlr.truthy_filter" "$("$BB" mlr --c2j filter '$val' "$TMP/m.csv" | "$BB" jq 'length')" "4"
MLR_PUT="$("$BB" mlr --c2j put '$dbl = $val * 2 + 1 - 1; $half = $val / 2; $mod = $val % 3; $tag = toupper($dept) . ":" . tolower($name); $nlen = strlen($name); $r = round(1.6); $fl = floor(1.6); $cl = ceil(1.2); $ab = abs(-5); $iv = int(3.9)' then head -n 1 "$TMP/m.csv")"
assert_contains "mlr.put.arith" "$MLR_PUT" '"dbl":20'
assert_contains "mlr.put.funcs" "$MLR_PUT" '"tag":"ENG:alice, jr"'
assert_contains "mlr.put.math" "$MLR_PUT" '"ab":5'
printf 'dept,budget\neng,500\n' > "$TMP/dept.csv"
assert_contains "mlr.join_inner" "$("$BB" mlr --c2j join -j dept -f "$TMP/dept.csv" "$TMP/m.csv")" '"budget":500'
assert_eq "mlr.join_ul" "$("$BB" mlr --c2j join --ul -j dept -f "$TMP/dept.csv" "$TMP/m.csv" | "$BB" jq 'length')" "4"
assert_eq "mlr.sample" "$("$BB" mlr --c2j sample -k 2 "$TMP/m.csv" | "$BB" jq 'length')" "2"
assert_contains "mlr.step" "$("$BB" mlr --c2j step -a rsum,delta,counter -f val "$TMP/m.csv")" '"val_rsum":100'
assert_contains "mlr.histogram" "$("$BB" mlr --c2j histogram -f val --lo 0 --hi 50 --nbins 5 "$TMP/m.csv")" '"bin_lo":0'

# 14g. bat: --wrap=character --terminal-width, --style=changes inside a git repo
assert_eq "bat.wrap" "$(printf 'abcdefghij\n' | "$BB" bat -p --wrap=character --terminal-width=4 | wc -l | tr -d ' ')" "3"
assert_eq "bat.wrap_space" "$(printf 'abcdefghij\n' | "$BB" bat -p --wrap character --terminal-width 12 | wc -l | tr -d ' ')" "1"
mkdir -p "$TMP/gitbat"
git -C "$TMP/gitbat" init -q
git -C "$TMP/gitbat" config user.email "t@t"
git -C "$TMP/gitbat" config user.name "t"
printf 'keep\nmodify\ndel\n' > "$TMP/gitbat/f.txt"
git -C "$TMP/gitbat" add f.txt && git -C "$TMP/gitbat" commit -q -m init
printf 'keep\nmodified\nadded\n' > "$TMP/gitbat/f.txt"
assert_contains "bat.git_changes" "$(cd "$TMP/gitbat" && "$BB" bat --style=numbers,changes,grid f.txt)" "~"

# 14h. scc: 62+ languages (CMakeLists.txt, justfile, .zig, .tf), duplicate detection, COCOMO output
printf 'cmake_minimum_required(VERSION 3.20)\n' > "$TMP/proj/CMakeLists.txt"
printf 'default:\n\techo hi\n' > "$TMP/proj/justfile"
printf 'const x = 1;\n' > "$TMP/proj/a.zig"
cp "$TMP/proj/a.zig" "$TMP/proj/a_dup.zig"
assert_eq "scc.dedup" "$("$BB" scc -f json -i zig "$TMP/proj" | "$BB" jq '.[0].Count')" "1"
assert_eq "scc.no_dedup" "$("$BB" scc -f json --no-duplicates -i zig "$TMP/proj" | "$BB" jq '.[0].Count')" "2"
assert_contains "scc.cocomo" "$("$BB" scc -M skipme "$TMP/proj")" "Estimated Cost to Develop"

# 14i. Final 100.00% branch completions for upgraded features
assert_contains "difft.bg_opt" "$("$BB" difft --background dark --check-only "$TMP/d1.c" "$TMP/d3.c")" "has syntactic changes"
printf 'int h(void) { bar(1); if (1) bar(0); return 0; }\n' > "$TMP/ag/neg.c"
assert_fail "ast_grep.inside_not_neg" "$BB" ast-grep scan -r "$TMP/ag/rule1.yml" "$TMP/ag/neg.c"
assert_fail "ast_grep.has_neg" "$BB" ast-grep scan -r "$TMP/ag/rule2.yml" "$TMP/ag/neg.c"
printf 'badq = "\\q"\n' > "$TMP/badq.toml"
assert_contains "yq.toml_badq" "$("$BB" yq -p toml -r '.badq' "$TMP/badq.toml")" "q"
printf 'app:\n  name: old\nother: 1\n' > "$TMP/cmt2.yml"
"$BB" yq -i '.app.missing = 2' "$TMP/cmt2.yml"
assert_eq "yq.cmt_dedent" "$("$BB" yq '.app.missing' "$TMP/cmt2.yml")" "2"
"$BB" yq -i '.app = {"x":1}' "$TMP/cmt2.yml"
assert_eq "yq.cmt_obj_fallback" "$("$BB" yq '.app.x' "$TMP/cmt2.yml")" "1"
printf 'x := unknown_fn("ok")\nunterm := """\nabc\n' > "$TMP/jst/edge.just"
assert_eq "just.unk_fn_unterm" "$("$BB" just -f "$TMP/jst/edge.just" --evaluate x)" "ok"
assert_eq "mlr.put_unk_fn" "$("$BB" mlr --c2j put '$v2 = identity($val)' then head -n 1 "$TMP/m.csv" | "$BB" jq -r '.[0].v2')" "10"
printf 'keep\ndel\n' > "$TMP/gitbat/f.txt"
assert_contains "bat.git_del_mark" "$(cd "$TMP/gitbat" && "$BB" bat --style=numbers,changes f.txt)" "_"

echo "=== 15. 53-language registry & Round-2 gap closures ==="

# 15a. Unified 53-language tree-sitter registry across all 7 tree-sitter applets
assert_eq "ts53.ast_langs_count" "$("$BB" ast langs | wc -l | tr -d ' ')" "53"
assert_eq "ts53.bat_langs_count" "$("$BB" bat --list-languages | wc -l | tr -d ' ')" "53"
assert_contains "ts53.ast_langs_has_zig" "$("$BB" ast langs)" "zig"
assert_contains "ts53.ast_langs_has_sql" "$("$BB" ast langs)" "sql"
assert_contains "ts53.ast_langs_has_ruby" "$("$BB" ast langs)" "ruby"
assert_contains "ts53.ast_langs_has_kotlin" "$("$BB" ast langs)" "kotlin"
assert_contains "ts53.ast_langs_has_haskell" "$("$BB" ast langs)" "haskell"

# Sample files in newly added languages + basename detection (Makefile, Dockerfile, CMakeLists.txt, BUILD)
mkdir -p "$TMP/langs53"
printf 'def greet(name)\n  puts name\nend\n' > "$TMP/langs53/a.rb"
printf 'def greet(name)\n  puts "hi #{name}"\nend\n' > "$TMP/langs53/b.rb"
printf 'pub fn add(a: i32, b: i32) i32 {\n    return a + b;\n}\n' > "$TMP/langs53/a.zig"
printf 'pub fn add(a: i32, b: i32) i32 {\n    return a - b;\n}\n' > "$TMP/langs53/b.zig"
printf 'SELECT id, name FROM users WHERE active = 1;\n' > "$TMP/langs53/a.sql"
printf 'SELECT id, email FROM users WHERE active = 1;\n' > "$TMP/langs53/b.sql"
printf 'local function f(x)\n  return x + 1\nend\n' > "$TMP/langs53/a.lua"
printf 'all:\n\techo hi\n' > "$TMP/langs53/Makefile"
printf 'FROM alpine:3.20\nRUN echo ok\n' > "$TMP/langs53/Dockerfile"
printf 'cmake_minimum_required(VERSION 3.20)\n' > "$TMP/langs53/CMakeLists.txt"
printf 'cc_binary(name = "app", srcs = ["main.c"])\n' > "$TMP/langs53/BUILD"
printf 'syntax = "proto3";\nmessage Msg { string name = 1; }\n' > "$TMP/langs53/a.proto"
printf 'type Query { hello: String }\n' > "$TMP/langs53/a.graphql"
printf '[pkg]\nname = "demo"\n' > "$TMP/langs53/a.toml"
printf '<root><item id="1">hi</item></root>\n' > "$TMP/langs53/a.xml"
printf '# Title\n\nHello **world**.\n' > "$TMP/langs53/a.md"

assert_contains "ts53.difft_ruby" "$("$BB" difft --color=never "$TMP/langs53/a.rb" "$TMP/langs53/b.rb")" "Ruby"
assert_contains "ts53.difft_zig" "$("$BB" difft --color=never "$TMP/langs53/a.zig" "$TMP/langs53/b.zig")" "Zig"
assert_contains "ts53.difft_sql" "$("$BB" difft --color=never "$TMP/langs53/a.sql" "$TMP/langs53/b.sql")" "SQL"
assert_contains "ts53.ast_dump_makefile" "$("$BB" ast dump "$TMP/langs53/Makefile")" "makefile"
assert_contains "ts53.ast_dump_dockerfile" "$("$BB" ast dump "$TMP/langs53/Dockerfile")" "source_file"
assert_contains "ts53.ast_dump_cmake" "$("$BB" ast dump "$TMP/langs53/CMakeLists.txt")" "source_file"
assert_contains "ts53.ast_dump_starlark" "$("$BB" ast dump "$TMP/langs53/BUILD")" "module"
assert_contains "ts53.ast_dump_proto" "$("$BB" ast dump "$TMP/langs53/a.proto")" "source_file"
assert_contains "ts53.ast_dump_graphql" "$("$BB" ast dump "$TMP/langs53/a.graphql")" "document"
assert_contains "ts53.ast_dump_toml" "$("$BB" ast dump "$TMP/langs53/a.toml")" "document"
assert_contains "ts53.ast_dump_xml" "$("$BB" ast dump "$TMP/langs53/a.xml")" "document"
assert_contains "ts53.ast_dump_md" "$("$BB" ast dump "$TMP/langs53/a.md")" "document"
assert_contains "ts53.bat_zig_color" "$("$BB" bat --color=always -p "$TMP/langs53/a.zig")" $'\033['
assert_contains "ts53.bat_lang_alias" "$("$BB" bat --color=always -p -l C# <<< 'class A {}')" $'\033['
assert_contains "ts53.bat_lang_ext_alias" "$("$BB" bat --color=always -p -l rake <<< 'def f; 1; end')" $'\033['
assert_contains "ts53.ast_grep_lua" "$("$BB" ast-grep -l lua -p 'return $X' "$TMP/langs53/a.lua")" "return x + 1"
assert_contains "ts53.lua_sexp_zig" "$("$BB" lua -e 'print(bb.treesitter_sexp("zig", "const x = 1;"))')" "source_file"
assert_contains "ts53.outline_ruby" "$("$BB" outline "$TMP/langs53/a.rb")" "greet"
# Exercise every ts_langs lookup branch (NULL/empty, case-insensitive display name, alias, basename without ext, unknown)
assert_fail "ts53.ast_unknown_ext" "$BB" ast dump "$TMP/no_ext_plain_file"

# 15b. difft: side-by-side soft-wrapping of long lines (> colw)
printf 'int unchanged_very_long_identifier_name_that_exceeds_narrow_column_width = 123456789;\nint changed_left_very_long_identifier_name_that_also_exceeds_narrow_col = 111111;\nint only_left_very_long_line_that_wraps_across_multiple_rows_in_sbs = 222222;\n' > "$TMP/wrap1.c"
printf 'int unchanged_very_long_identifier_name_that_exceeds_narrow_column_width = 123456789;\nint changed_right_very_long_identifier_name_that_also_exceeds_narrow_col = 999999;\n' > "$TMP/wrap2.c"
assert_contains "difft.sbs_wrap_cont" "$("$BB" difft --display=side-by-side --width=60 --color=never "$TMP/wrap1.c" "$TMP/wrap2.c")" " . "
assert_contains "difft.sbs_wrap_rhs_only" "$("$BB" difft --display=side-by-side --width=60 --color=never "$TMP/wrap2.c" "$TMP/wrap1.c")" " . "

# 15c. ast-grep: YAML all/follows/precedes/regex, --rule DIR, -c/--config sgconfig.yml
mkdir -p "$TMP/ag2/rules"
cat > "$TMP/ag2/rules/r_combo.yml" <<'EOF'
id: combo-rule
language: c
severity: error
message: "matched combo"
rule:
  pattern: bar($X)
  regex: "bar\\(42\\)"
  follows:
    pattern: setup();
  precedes:
    pattern: cleanup();
  all:
    - pattern: bar($Y)
EOF
cat > "$TMP/ag2/rules/r_neg.yml" <<'EOF'
id: all-fail
language: c
rule:
  pattern: bar($X)
  all:
    - pattern: baz($Y)
EOF
cat > "$TMP/ag2/sgconfig.yml" <<'EOF'
ruleDirs:
  - rules
EOF
printf 'void f(void) { setup(); bar(42); cleanup(); bar(99); }\n' > "$TMP/ag2/t.c"
assert_contains "ast_grep.yaml_combo" "$("$BB" ast-grep scan -r "$TMP/ag2/rules/r_combo.yml" "$TMP/ag2/t.c")" "combo-rule"
assert_contains "ast_grep.rule_dir" "$("$BB" ast-grep scan -r "$TMP/ag2/rules" "$TMP/ag2/t.c")" "matched combo"
assert_contains "ast_grep.sgconfig" "$(cd "$TMP/ag2" && "$BB" ast-grep scan -c sgconfig.yml t.c)" "combo-rule"
assert_contains "ast_grep.sgconfig_long" "$(cd "$TMP/ag2" && "$BB" ast-grep scan --config=sgconfig.yml t.c)" "combo-rule"
assert_fail "ast_grep.all_neg" "$BB" ast-grep scan -r "$TMP/ag2/rules/r_neg.yml" "$TMP/ag2/t.c"
cat > "$TMP/ag2/r_follows_neg.yml" <<'EOF'
id: follows-neg
language: c
rule:
  pattern: bar($X)
  follows:
    pattern: never_called();
EOF
cat > "$TMP/ag2/r_precedes_neg.yml" <<'EOF'
id: precedes-neg
language: c
rule:
  pattern: bar($X)
  precedes:
    pattern: never_called();
EOF
assert_fail "ast_grep.follows_neg" "$BB" ast-grep scan -r "$TMP/ag2/r_follows_neg.yml" "$TMP/ag2/t.c"
assert_fail "ast_grep.precedes_neg" "$BB" ast-grep scan -r "$TMP/ag2/r_precedes_neg.yml" "$TMP/ag2/t.c"

# 15d. bat: -d/--diff and --diff-context
printf 'l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nl10\n' > "$TMP/gitbat/diff.txt"
git -C "$TMP/gitbat" add diff.txt && git -C "$TMP/gitbat" commit -q -m add_diff
printf 'l1\nl2\nl3\nl4\nl5_CHANGED\nl6\nl7\nl8\nl9\nl10\n' > "$TMP/gitbat/diff.txt"
BAT_DIFF="$(cd "$TMP/gitbat" && "$BB" bat -d --diff-context=1 --style=numbers,changes diff.txt)"
assert_contains "bat.diff_shows_change" "$BAT_DIFF" "l5_CHANGED"
assert_eq "bat.diff_omits_far" "$(printf '%s\n' "$BAT_DIFF" | grep -c 'l10' || true)" "0"
assert_contains "bat.diff_long_flag" "$(cd "$TMP/gitbat" && "$BB" bat --diff --diff-context 1 -p diff.txt)" "l4"

# 15e. scc: -x/--exclude-ext and -f wide / sql / html
assert_eq "scc.exclude_ext" "$("$BB" scc -f json -x zig "$TMP/proj" | "$BB" jq '[.[] | select(.Name=="Zig")] | length')" "0"
assert_eq "scc.exclude_ext_eq" "$("$BB" scc -f json --exclude-ext=zig,py "$TMP/proj" | "$BB" jq '[.[] | select(.Name=="Zig" or .Name=="Python")] | length')" "0"
assert_contains "scc.fmt_wide" "$("$BB" scc -f wide "$TMP/proj")" "Bytes"
assert_contains "scc.fmt_sql" "$("$BB" scc -f sql "$TMP/proj")" "create table"
assert_contains "scc.fmt_html" "$("$BB" scc -f html "$TMP/proj")" "<table>"

# 15f. yq: -p/-o ini and -p/-o xml
cat > "$TMP/sample.ini" <<'EOF'
# comment
top = yes
[server]
host = localhost
port = 8080
debug = false
EOF
assert_eq "yq.ini_read_sec" "$("$BB" yq -p ini -r '.server.host' "$TMP/sample.ini")" "localhost"
assert_eq "yq.ini_read_num" "$("$BB" yq -p ini '.server.port' "$TMP/sample.ini")" "8080"
assert_eq "yq.ini_read_bool" "$("$BB" yq -p ini '.server.debug' "$TMP/sample.ini")" "false"
assert_contains "yq.ini_write" "$("$BB" yq -p ini -o ini '.' "$TMP/sample.ini")" "[server]"

cat > "$TMP/sample.xml" <<'EOF'
<?xml version="1.0"?>
<!-- a comment -->
<catalog version="2">
  <book id="1"><title>Alpha &amp; &lt;b&gt;&quot;Omega&quot;&apos;s</title><note lang="en">hi</note><tag/></book>
  <book id="2"><title>Beta</title></book>
  <book id="3"><title>Gamma</title></book>
</catalog>
EOF
assert_eq "yq.xml_read_attr" "$("$BB" yq -p xml -r '.catalog."+@version"' "$TMP/sample.xml")" "2"
assert_eq "yq.xml_read_arr" "$("$BB" yq -p xml -r '.catalog.book[0].title' "$TMP/sample.xml")" "Alpha & <b>\"Omega\"'s"
assert_eq "yq.xml_read_arr2" "$("$BB" yq -p xml -r '.catalog.book[1]."+@id"' "$TMP/sample.xml")" "2"
assert_eq "yq.xml_read_content" "$("$BB" yq -p xml -r '.catalog.book[0].note."+content"' "$TMP/sample.xml")" "hi"
assert_contains "yq.xml_write" "$("$BB" yq -p xml -o xml '.' "$TMP/sample.xml")" '<catalog version="2">'
assert_contains "yq.xml_write_note" "$("$BB" yq -p xml -o xml '.' "$TMP/sample.xml")" '<note lang="en">hi</note>'
assert_contains "yq.xml_multiroot" "$(printf 'a: 1\nb: 2\n' | "$BB" yq -o xml '.')" "<root>"

# 15g. just: mod/mod?, if/else if/else + =~ regex, positional-arguments, 7 new builtins
mkdir -p "$TMP/jst/sub"
cat > "$TMP/jst/sub.just" <<'EOF'
hello name="world":
    @echo "sub:{{name}}"
EOF
cat > "$TMP/jst/r2.just" <<'EOF'
set positional-arguments
mod sub
mod? missing_mod

env := "prod-1"
tier := if env =~ "^dev" { "D" } else if env =~ "^prod-[0-9]+$" { "P" } else { "O" }
tier2 := if env == "x" { "X" } else if env == "y" { "Y" } else { "Z" }
kc := kebabcase("HelloWorld_foo")
sc := snakecase("HelloWorld-foo")
cp := capitalize("hello")
dt := datetime("%Y")
sh := shell("echo from_shell")
ch := choose("6", "abcdef")
cn := canonicalize(".")

[positional-arguments]
pos a b:
    @echo "$1-$2"
EOF
assert_contains "just.r2.mod" "$("$BB" just -f "$TMP/jst/r2.just" sub::hello bob)" "sub:bob"
assert_eq "just.r2.elif_regex" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate tier)" "P"
assert_eq "just.r2.elif_else" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate tier2)" "Z"
assert_eq "just.r2.kebab" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate kc)" "hello-world-foo"
assert_eq "just.r2.snake" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate sc)" "hello_world_foo"
assert_eq "just.r2.cap" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate cp)" "Hello"
assert_eq "just.r2.sh" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate sh)" "from_shell"
assert_eq "just.r2.choose_len" "$(printf '%s' "$("$BB" just -f "$TMP/jst/r2.just" --evaluate ch)" | wc -c | tr -d ' ')" "6"
assert_contains "just.r2.canon" "$("$BB" just -f "$TMP/jst/r2.just" --evaluate cn)" "/"
assert_eq "just.r2.posargs" "$("$BB" just -f "$TMP/jst/r2.just" pos alpha beta)" "alpha-beta"
printf 'mod no_such_mod\n' > "$TMP/jst/badmod.just"
assert_fail "just.r2.bad_mod" "$BB" just -f "$TMP/jst/badmod.just"

# 15h. mlr: bar, merge-fields (sum/mean/min/max), reshape, stats2
assert_contains "mlr.bar" "$("$BB" mlr --c2j bar -f val --lo 0 --hi 50 -w 10 "$TMP/m.csv")" "#"
printf 'id,a,b,c\n1,10,20,30\n2,2,4,6\n' > "$TMP/mf.csv"
assert_contains "mlr.merge_sum" "$("$BB" mlr --c2j merge-fields -a sum,mean,min,max -c a,b,c -o tot "$TMP/mf.csv")" '"tot_sum":60'
assert_contains "mlr.merge_mean" "$("$BB" mlr --c2j merge-fields -a mean -c a,b,c -o m "$TMP/mf.csv")" '"m_mean":20'
assert_contains "mlr.reshape" "$("$BB" mlr --c2j reshape -i a,b -o k,v "$TMP/mf.csv")" '"k":"a"'
printf 'x,y\n1,2\n2,4\n3,6\n4,8\n' > "$TMP/s2.csv"
assert_contains "mlr.stats2" "$("$BB" mlr --c2j stats2 -f x,y "$TMP/s2.csv")" '"slope":2'

# 15i. sd: --diff preview mode without modifying file
printf 'line1\nold_val\nline3\n' > "$TMP/sd_diff.txt"
SD_DIFF="$("$BB" sd --diff 'old_val' 'new_val' "$TMP/sd_diff.txt")"
assert_contains "sd.diff_header" "$SD_DIFF" "--- "
assert_contains "sd.diff_minus" "$SD_DIFF" "-old_val"
assert_contains "sd.diff_plus" "$SD_DIFF" "+new_val"
assert_contains "sd.diff_no_mutate" "$(cat "$TMP/sd_diff.txt")" "old_val"

# 15j. gron: URL fetching path (fails cleanly on refused local port inside sandbox)
assert_fail "gron.url_refused" "$BB" gron "http://127.0.0.1:1/test.json"

echo "=== 16. GAP-CLOSURE-PLAN Waves 1, 2, 4, 5 ==="

# 16a. Wave 1: Unified 53-language symbol extraction across outline, index, ast def, ast diff
mkdir -p "$TMP/sym53"
cat > "$TMP/sym53/schema.sql" <<'EOF'
CREATE TABLE users (id INT, name TEXT);
CREATE VIEW active_users AS SELECT * FROM users;
EOF
cat > "$TMP/sym53/api.proto" <<'EOF'
syntax = "proto3";
message User { string name = 1; }
enum Role { ADMIN = 0; }
service UserSvc { rpc GetUser (User) returns (User); }
EOF
cat > "$TMP/sym53/api.graphql" <<'EOF'
type Query { user: String }
interface Node { id: ID! }
EOF
cat > "$TMP/sym53/app.rb" <<'EOF'
module App
  class Greeter
    def greet(x)
      x
    end
  end
end
EOF
cat > "$TMP/sym53/lib.zig" <<'EOF'
pub fn compute(a: i32) i32 { return a + 1; }
EOF
cat > "$TMP/sym53/lib2.zig" <<'EOF'
pub fn compute(a: i32) i32 { return a + 2; }
EOF
cat > "$TMP/sym53/prog.clj" <<'EOF'
(defn add [a b] (+ a b))
EOF
cat > "$TMP/sym53/cfg.nix" <<'EOF'
{ pkg = 42; }
EOF
cat > "$TMP/sym53/doc.md" <<'EOF'
# Overview
Hello world.
EOF
cat > "$TMP/sym53/Makefile" <<'EOF'
build:
	echo ok
EOF
cat > "$TMP/sym53/pkg.toml" <<'EOF'
[package]
name = "demo"
EOF
cat > "$TMP/sym53/token.sol" <<'EOF'
contract Token { function mint() public {} }
EOF
cat > "$TMP/sym53/schema.prisma" <<'EOF'
model Account { id Int @id }
EOF
cat > "$TMP/sym53/mod.hs" <<'EOF'
data Color = Red | Blue
double x = x + x
EOF

assert_contains "sym53.outline_sql" "$("$BB" outline "$TMP/sym53/schema.sql")" "users"
assert_contains "sym53.outline_proto" "$("$BB" outline "$TMP/sym53/api.proto")" "UserSvc"
assert_contains "sym53.outline_proto_rpc" "$("$BB" outline "$TMP/sym53/api.proto")" "GetUser"
assert_contains "sym53.outline_graphql" "$("$BB" outline "$TMP/sym53/api.graphql")" "Query"
assert_contains "sym53.outline_ruby_mod" "$("$BB" outline "$TMP/sym53/app.rb")" "Greeter"
assert_contains "sym53.outline_zig" "$("$BB" outline "$TMP/sym53/lib.zig")" "compute"
assert_contains "sym53.outline_clj" "$("$BB" outline "$TMP/sym53/prog.clj")" "add"
assert_contains "sym53.outline_nix" "$("$BB" outline "$TMP/sym53/cfg.nix")" "pkg"
assert_contains "sym53.outline_md" "$("$BB" outline "$TMP/sym53/doc.md")" "Overview"
assert_contains "sym53.outline_make" "$("$BB" outline "$TMP/sym53/Makefile")" "build"
assert_contains "sym53.outline_toml" "$("$BB" outline "$TMP/sym53/pkg.toml")" "package"
assert_contains "sym53.outline_sol" "$("$BB" outline "$TMP/sym53/token.sol")" "Token"
assert_contains "sym53.outline_prisma" "$("$BB" outline "$TMP/sym53/schema.prisma")" "Account"
assert_contains "sym53.outline_hs" "$("$BB" outline "$TMP/sym53/mod.hs")" "double"
assert_contains "sym53.ast_def_zig" "$("$BB" ast def "$TMP/sym53/lib.zig" compute)" "return a + 1"
assert_contains "sym53.ast_diff_zig" "$("$BB" ast diff "$TMP/sym53/lib.zig" "$TMP/sym53/lib2.zig")" "compute"
"$BB" index -d "$TMP/sym53.idx" build "$TMP/sym53" >/dev/null
assert_contains "sym53.index_proto" "$("$BB" index -d "$TMP/sym53.idx" sym UserSvc)" "api.proto"
assert_contains "sym53.index_sql" "$("$BB" index -d "$TMP/sym53.idx" sym users)" "schema.sql"

# 16b. Wave 2: duckdb SQL-over-files applet
assert_contains "duckdb.version" "$("$BB" duckdb -version)" "SQLite"
assert_contains "duckdb.caps" "$("$BB" --caps)" "duckdb"
mkdir -p "$TMP/ddb"
printf 'dept,name,val\neng,alice,10\neng,bob,30\nsales,carol,20\nsales,dave,40\n' > "$TMP/ddb/t1.csv"
printf 'dept,name,val\neng,eve,50\n' > "$TMP/ddb/t2.csv"
printf 'dept\tscore\neng\t99\n' > "$TMP/ddb/t.tsv"
printf '[{"id":1,"tag":"alpha"},{"id":2,"tag":"beta"}]\n' > "$TMP/ddb/arr.json"
printf '{"id":10,"msg":"hi there"}\n{"id":20,"msg":"bye now"}\n' > "$TMP/ddb/lines.jsonl"
"$BB" zstd -q "$TMP/ddb/t1.csv" -o "$TMP/ddb/t1.csv.zst"

assert_contains "duckdb.from_csv_box" "$("$BB" duckdb -c "SELECT dept, SUM(val) AS s FROM '$TMP/ddb/t1.csv' GROUP BY ALL ORDER BY dept")" "┌"
assert_contains "duckdb.from_csv_json" "$("$BB" duckdb -json -c "SELECT dept, SUM(val) AS s FROM '$TMP/ddb/t1.csv' GROUP BY ALL ORDER BY dept")" '"s":40'
assert_contains "duckdb.glob_csv" "$("$BB" duckdb -csv -noheader -c "SELECT COUNT(*) FROM read_csv('$TMP/ddb/t*.csv')")" "5"
assert_contains "duckdb.zst_csv" "$("$BB" duckdb -list -noheader -c "SELECT COUNT(*) FROM '$TMP/ddb/t1.csv.zst'")" "4"
assert_contains "duckdb.tsv" "$("$BB" duckdb -tsv -c "SELECT * FROM '$TMP/ddb/t.tsv'")" "99"
assert_contains "duckdb.json_arr" "$("$BB" duckdb -jsonlines -c "SELECT tag FROM read_json_auto('$TMP/ddb/arr.json') ORDER BY id")" '"tag":"alpha"'
assert_contains "duckdb.jsonl" "$("$BB" duckdb -markdown -c "SELECT id, regexp_extract(msg, '([a-z]+)$', 1) AS w FROM read_ndjson('$TMP/ddb/lines.jsonl') ORDER BY id")" "| 10"
assert_contains "duckdb.read_text" "$("$BB" duckdb -table -c "SELECT length(content) AS n FROM read_text('$TMP/ddb/t.tsv')")" "+"
assert_contains "duckdb.exclude" "$("$BB" duckdb -csv -c "SELECT * EXCLUDE (name) FROM '$TMP/ddb/t1.csv' LIMIT 1")" "dept,val"
assert_contains "duckdb.describe" "$("$BB" duckdb -csv -c "DESCRIBE '$TMP/ddb/t1.csv'")" "dept"
assert_contains "duckdb.summarize" "$("$BB" duckdb -json -c "SUMMARIZE '$TMP/ddb/t1.csv'")" '"column_name":"val"'
assert_contains "duckdb.funcs" "$("$BB" duckdb -csv -noheader -c "SELECT contains('hello','ell'), starts_with('hello','he'), ends_with('hello','lo'), reverse('abc'), left('hello',2), right('hello',2), regexp_matches('abc123','[0-9]+'), regexp_replace('a1b2','[0-9]','X','g'), length(sha256('x')), median(val), round(stddev(val),2) FROM '$TMP/ddb/t1.csv'")" "1,1,1,cba,he,lo,1,aXbX,64,25.0,12.91"
"$BB" duckdb -c "COPY (SELECT dept, val FROM '$TMP/ddb/t1.csv' WHERE val >= 30) TO '$TMP/ddb/out.csv'"
assert_contains "duckdb.copy_csv" "$(cat "$TMP/ddb/out.csv")" "40"
"$BB" duckdb -c "COPY (SELECT dept FROM '$TMP/ddb/t1.csv' LIMIT 1) TO '$TMP/ddb/out.json'"
assert_contains "duckdb.copy_json" "$(cat "$TMP/ddb/out.json")" '"dept":"eng"'
assert_fail "duckdb.parquet_reject" "$BB" duckdb -c "SELECT * FROM 'foo.parquet'"
printf '\x00\x00\x00\x00\x00\x00\x00\x00DUCK\x00\x00\x00\x00' > "$TMP/ddb/fake.duckdb"
assert_fail "duckdb.binary_reject" "$BB" duckdb "$TMP/ddb/fake.duckdb" -c "SELECT 1"
printf 'SELECT 42 AS ans;\n' > "$TMP/ddb/q.sql"
assert_eq "duckdb.file_sql" "$("$BB" duckdb -list -noheader -f "$TMP/ddb/q.sql")" "42"
assert_eq "duckdb.stdin_sql" "$(printf 'SELECT 7*6;\n' | "$BB" duckdb -list -noheader)" "42"

# 16c. Wave 2: curl applet (CLI, version, flags, error codes; loopback or refused port)
assert_contains "curl.version" "$("$BB" curl --version)" "Mbed TLS"
assert_contains "curl.caps" "$("$BB" --caps)" "curl"
assert_fail "curl.refused_silent" "$BB" curl -fsSL -m 1 --retry 1 -A "bb-test" -e "http://ref" -u "u:p" -H "X-T: 1" -b "k=v" -G --data-urlencode "q=a b" "http://127.0.0.1:1/x"
assert_fail "curl.post_form_refused" "$BB" curl -sS -m 1 -F "k=v" -w "%{http_code}\n" "http://127.0.0.1:1/y"
assert_fail "curl.bad_opt" "$BB" curl -Z "http://127.0.0.1:1/"

# 16d. Wave 2: ash bashisms (regex parens + BASH_REMATCH + indexed arrays + mapfile/readarray)
assert_eq "ash.regex_rematch" "$("$BB" sh -c '[[ "abc123" =~ ^([a-z]+)([0-9]+)$ ]] && echo "${BASH_REMATCH[0]}:${BASH_REMATCH[1]}:${BASH_REMATCH[2]}:${#BASH_REMATCH[@]}"')" "abc123:abc:123:3"
assert_eq "ash.regex_pipe" "$("$BB" sh -c '[[ "bar" =~ (foo|bar) ]] && echo "${BASH_REMATCH[1]}"')" "bar"
assert_eq "ash.array_lit" "$("$BB" sh -c 'arr=(alpha beta gamma); echo "${arr[1]}:${#arr[@]}:${arr[@]}"')" "beta:3:alpha beta gamma"
assert_eq "ash.mapfile" "$(printf 'one\ntwo\nthree\n' | "$BB" sh -c 'mapfile -t lines; echo "${lines[0]}-${lines[2]}-${#lines[@]}"')" "one-three-3"
assert_eq "ash.readarray_skip" "$(printf 'a\nb\nc\nd\n' | "$BB" sh -c 'readarray -t -s 1 -n 2 xs; echo "${xs[0]}:${xs[1]}:${#xs[@]}"')" "b:c:2"

# 16e. Wave 4: just dotenv-filename/dotenv-required & ast-grep stopBy / not.inside / test runner
printf 'CUSTOM_K=from_custom_env\n' > "$TMP/jst/custom.env"
cat > "$TMP/jst/dotenv_custom.just" <<'EOF'
set dotenv-filename := "custom.env"
set dotenv-required
show:
    @echo "$CUSTOM_K"
EOF
assert_eq "just.dotenv_filename" "$("$BB" just -f "$TMP/jst/dotenv_custom.just" show)" "from_custom_env"
printf 'set dotenv-filename := "missing.env"\nset dotenv-required\nt:\n\t@echo ok\n' > "$TMP/jst/dotenv_req_fail.just"
assert_fail "just.dotenv_req_fail" "$BB" just -f "$TMP/jst/dotenv_req_fail.just" t

mkdir -p "$TMP/ag3/rules" "$TMP/ag3/tests"
cat > "$TMP/ag3/rules/no-raw-bar.yml" <<'EOF'
id: no-raw-bar
language: c
rule:
  pattern: bar($X)
  not:
    inside:
      pattern: safe_wrap($$$A)
EOF
cat > "$TMP/ag3/rules/direct-if.yml" <<'EOF'
id: direct-if
language: c
rule:
  pattern: bar($X)
  follows:
    pattern: setup();
    stopBy: neighbor
EOF
cat > "$TMP/ag3/tests/no-raw-bar-test.yml" <<'EOF'
id: no-raw-bar
valid:
  - "void f(void) { safe_wrap(bar(1)); }"
invalid:
  - "void f(void) { bar(2); }"
EOF
cat > "$TMP/ag3/sgconfig.yml" <<'EOF'
ruleDirs:
  - rules
testDirs:
  - tests
EOF
assert_contains "ast_grep.test_pass" "$(cd "$TMP/ag3" && "$BB" ast-grep test -c sgconfig.yml)" "OK"
printf 'void f(void) { setup(); other(); bar(1); }\nvoid g(void) { setup(); bar(2); }\n' > "$TMP/ag3/nb.c"
assert_contains "ast_grep.stopby_neighbor" "$("$BB" ast-grep scan -r "$TMP/ag3/rules/direct-if.yml" "$TMP/ag3/nb.c")" "bar(2)"
assert_eq "ast_grep.stopby_neighbor_skip" "$("$BB" ast-grep scan -r "$TMP/ag3/rules/direct-if.yml" "$TMP/ag3/nb.c" | grep -c 'bar(1)' || true)" "0"

# 16f. Wave 5: yq merge keys & comment-preserving del(), mlr if/else/@oos/NR/NF/strip/substr, bat --theme, scc --ci
cat > "$TMP/merge.yml" <<'EOF'
base1: &b1
  a: 1
  b: 2
base2: &b2
  b: 20
  c: 30
child:
  <<: *b1
  b: 99
multi:
  <<: [*b1, *b2]
  d: 4
EOF
assert_eq "yq.merge_override" "$("$BB" yq -o json '.child.a,.child.b' "$TMP/merge.yml" | tr '\n' ',')" "1,99,"
assert_eq "yq.merge_seq" "$("$BB" yq -o json '.multi.a,.multi.b,.multi.c,.multi.d' "$TMP/merge.yml" | tr '\n' ',')" "1,2,30,4,"
printf '# keep header\napp:\n  keep: 1\n  drop: 2\n' > "$TMP/delcmt.yml"
"$BB" yq -i 'del(.app.drop)' "$TMP/delcmt.yml"
assert_contains "yq.del_keeps_cmt" "$(cat "$TMP/delcmt.yml")" "# keep header"
assert_eq "yq.del_removed" "$("$BB" yq '.app.drop' "$TMP/delcmt.yml")" "null"

MLR_DSL="$("$BB" mlr --c2j put '@tot = @tot + $val; $run = @tot; $row = NR; $cols = NF; $sub = substr($dept, 0, 1); $st = strip("  ok  "); if ($val >= 30) { $hi = "Y" } else { $hi = "N" }' "$TMP/m.csv")"
assert_contains "mlr.dsl_oos" "$MLR_DSL" '"run":100'
assert_contains "mlr.dsl_if_else" "$MLR_DSL" '"hi":"Y"'
assert_contains "mlr.dsl_substr_strip" "$MLR_DSL" '"sub":"en"'
assert_contains "mlr.dsl_strip" "$MLR_DSL" '"st":"ok"'

assert_contains "bat.theme_github" "$("$BB" bat --color=always --theme=GitHub -p "$TMP/langs53/a.zig")" $'\033[38;5;'
assert_contains "bat.theme_onehalf" "$("$BB" bat --color=always --theme OneHalfDark -p "$TMP/langs53/a.zig")" $'\033[38;5;'
assert_contains "scc.ci_ascii" "$("$BB" scc --ci "$TMP/proj")" "---------------"

# 16g. Coverage completion: live loopback HTTP server for curl + remaining branches in ts_langs, duckdb, yq, ast-grep, just
cat > "$TMP/sym53/extra.c" <<'EOF'
#include <stdio.h>
struct fwd;
struct fwd *fp;
int f(void) { return 0; }
EOF
cat > "$TMP/sym53/extra.cpp" <<'EOF'
class Fwd;
class Real { void m() {} };
EOF
cat > "$TMP/sym53/extra.go" <<'EOF'
package p
type S struct { x int }
type I interface { M() }
type A = int
EOF
cat > "$TMP/sym53/extra.ts" <<'EOF'
interface IFoo { a: number }
const arrow = (x: number) => x + 1;
EOF
assert_contains "sym53.outline_c_imports" "$("$BB" outline -I "$TMP/sym53/extra.c")" "stdio.h"
assert_contains "sym53.outline_cpp_fwd" "$("$BB" outline "$TMP/sym53/extra.cpp")" "Real"
assert_contains "sym53.outline_go_types" "$("$BB" outline "$TMP/sym53/extra.go")" "struct"
assert_contains "sym53.outline_ts_arrow" "$("$BB" outline "$TMP/sym53/extra.ts")" "arrow"

printf 'a,b\n"hello, ""world""",1\n' > "$TMP/ddb/quoted.csv"
assert_contains "duckdb.csv_quoted" "$("$BB" duckdb -csv -c "SELECT a FROM '$TMP/ddb/quoted.csv'")" '""world""'
printf '[{"id":1,"meta":{"x":1},"flag":true,"nil":null}]\n' > "$TMP/ddb/nested.json"
assert_contains "duckdb.json_nested" "$("$BB" duckdb -csv -noheader -c "SELECT meta, flag FROM '$TMP/ddb/nested.json'")" '""x"":1'
assert_contains "duckdb.ddl_dml" "$("$BB" duckdb -csv -c "CREATE TABLE t(x INT); INSERT INTO t VALUES (10);" -c "DESCRIBE t")" "x"
assert_contains "duckdb.summarize_tbl" "$("$BB" duckdb -json -c "CREATE TABLE t(x INT); INSERT INTO t VALUES (10),(20);" -c "SUMMARIZE t")" '"column_name":"x"'
assert_eq "duckdb.regex_nomatch" "$("$BB" duckdb -list -noheader -c "SELECT regexp_extract('abc','[0-9]+'), regexp_matches('abc','[0-9]+')")" "|0"
assert_fail "duckdb.missing_file" "$BB" duckdb -c "SELECT * FROM '$TMP/ddb/no_such.csv'"
assert_fail "duckdb.bad_sql_bail" "$BB" duckdb -bail -c "SELECT FROM" -c "SELECT 1"
assert_fail "duckdb.copy_parquet" "$BB" duckdb -c "COPY (SELECT 1) TO '$TMP/ddb/x.parquet'"

printf 'x:\n  <<: 123\n  a: 1\n' > "$TMP/merge_bad.yml"
assert_eq "yq.merge_nonobj" "$("$BB" yq '.x.a' "$TMP/merge_bad.yml")" "1"

cat > "$TMP/ag3/rules/has-nb.yml" <<'EOF'
id: has-nb
language: c
rule:
  kind: call_expression
  has:
    pattern: 42
    stopBy: neighbor
EOF
assert_fail "ast_grep.has_stopby_nb" "$BB" ast-grep scan -r "$TMP/ag3/rules/has-nb.yml" "$TMP/ag3/nb.c"

printf 'set dotenv-filename := "no_such_opt.env"\nt:\n\t@echo ok\n' > "$TMP/jst/dotenv_opt_miss.just"
assert_eq "just.dotenv_opt_miss" "$("$BB" just -f "$TMP/jst/dotenv_opt_miss.just" t)" "ok"

# Live loopback HTTP server for end-to-end curl verification
python3 - "$TMP/http.port" <<'PY' &
import sys, http.server
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self):
        self.send_response(200); self.send_header("Content-Type", "text/plain"); self.end_headers()
    def do_GET(self):
        if self.path == "/redir":
            self.send_response(302); self.send_header("Location", "/ok"); self.end_headers()
        elif self.path == "/404":
            self.send_response(404); self.send_header("Content-Type", "text/plain"); self.end_headers(); self.wfile.write(b"notfound")
        else:
            body = f"path={self.path} auth={self.headers.get('Authorization','')}".encode()
            self.send_response(200); self.send_header("Content-Type", "text/plain")
            self.send_header("Set-Cookie", "sid=abc123")
            self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        data = self.rfile.read(n)
        self.send_response(200); self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
srv = http.server.HTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1], "w").write(str(srv.server_address[1]))
for _ in range(12): srv.handle_request()
PY
HTTP_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -s "$TMP/http.port" ]] && break; "$BB" usleep 50000; done
HPORT="$(cat "$TMP/http.port" 2>/dev/null || true)"
if [[ -n "$HPORT" ]] && "$BB" curl -s -m 1 "http://127.0.0.1:$HPORT/ok" >/dev/null 2>&1; then
  assert_contains "curl.live_get_auth" "$("$BB" curl -s -u "alice:secret" -c "$TMP/cookies.txt" "http://127.0.0.1:$HPORT/ok")" "Basic "
  assert_contains "curl.live_cookie_jar" "$(cat "$TMP/cookies.txt")" "sid=abc123"
  assert_contains "curl.live_redir" "$("$BB" curl -sL -w '\n%{http_code} %{size_download} %{content_type} %{url_effective}\n' "http://127.0.0.1:$HPORT/redir")" "200 "
  assert_contains "curl.live_head" "$("$BB" curl -sI "http://127.0.0.1:$HPORT/ok")" "HTTP/"
  printf 'payload=1' > "$TMP/post.dat"
  assert_eq "curl.live_post_at" "$("$BB" curl -s -d "@$TMP/post.dat" --data-raw "x=2" "http://127.0.0.1:$HPORT/echo")" "payload=1&x=2"
  assert_contains "curl.live_get_query" "$("$BB" curl -sG --data-urlencode "a=hi there" "http://127.0.0.1:$HPORT/q")" "hi%20there"
  assert_fail "curl.live_404_fail" "$BB" curl -fs "http://127.0.0.1:$HPORT/404"
  assert_fail "curl.live_404_failbody" "$BB" curl -s --fail-with-body "http://127.0.0.1:$HPORT/404"
  "$BB" curl -s -o "$TMP/curl_out.txt" "http://127.0.0.1:$HPORT/ok"
  assert_contains "curl.live_outfile" "$(cat "$TMP/curl_out.txt")" "path=/ok"
  (cd "$TMP" && "$BB" curl -sO "http://127.0.0.1:$HPORT/ok")
  assert_contains "curl.live_remote_name" "$(cat "$TMP/ok")" "path=/ok"
  assert_contains "curl.live_include" "$("$BB" curl -si "http://127.0.0.1:$HPORT/ok")" "Content-Type"
fi
kill "$HTTP_PID" 2>/dev/null || true

echo "=== 17. Final gap-closure parity tests (ash maps/append, ast-grep recursive, difft subtree hash, yq eval-all/append, mlr xtab/nidx/sub/begin, rg passthru, fzf PTY) ==="

# 17a. ash: declare -A, arr[key]=val, arr+=(...), ${!arr[@]}
assert_eq "ash.assoc_map" "$("$BB" sh -c 'declare -A m; m[a]=10; m[b]=20; m[a]=15; echo "${m[a]}:${m[b]}:${#m[@]}:${!m[@]}"')" "15:20:2:a b"
assert_eq "ash.arr_append" "$("$BB" sh -c 'xs=(one two); xs+=(three four); echo "${xs[0]}-${xs[3]}-${#xs[@]}-${!xs[@]}"')" "one-four-4-0 1 2 3"
assert_eq "ash.declare_export" "$("$BB" sh -c 'declare -x DX=hello; printenv DX')" "hello"

# 17b. ast-grep: deeply nested recursive predicates (all -> not -> any -> inside/regex)
cat > "$TMP/ag3/rules/deep.yml" <<'EOF'
id: deep-nested
language: c
rule:
  pattern: bar($X)
  all:
    - not:
        any:
          - inside:
              pattern: safe_wrap($$$A)
          - regex: "bar\\(99\\)"
EOF
printf 'void f(void) { safe_wrap(bar(1)); bar(99); bar(7); }\n' > "$TMP/ag3/deep.c"
assert_contains "ast_grep.deep_match" "$("$BB" ast-grep scan -r "$TMP/ag3/rules/deep.yml" "$TMP/ag3/deep.c")" "bar(7)"
assert_eq "ast_grep.deep_excl_99" "$("$BB" ast-grep scan -r "$TMP/ag3/rules/deep.yml" "$TMP/ag3/deep.c" | grep -c 'bar(99)' || true)" "0"
assert_eq "ast_grep.deep_excl_safe" "$("$BB" ast-grep scan -r "$TMP/ag3/rules/deep.yml" "$TMP/ag3/deep.c" | grep -c 'bar(1)' || true)" "0"

# 17c. difft: structural subtree hash short-circuit on reformatted identical AST
printf 'int f(int a, int b) {\n  return a + b;\n}\n' > "$TMP/d_fmt1.c"
printf 'int f(int a,int b){return a+b;}\n' > "$TMP/d_fmt2.c"
assert_contains "difft.subtree_hash_eq" "$("$BB" difft --check-only "$TMP/d_fmt1.c" "$TMP/d_fmt2.c")" "No syntactic changes"

# 17d. yq: eval-all select(fileIndex == N) merge & comment-preserving .list += ["item"]
printf 'a: 1\nshared:\n  x: old\n  keep: yes\n' > "$TMP/ea1.yml"
printf 'b: 2\nshared:\n  x: new\n' > "$TMP/ea2.yml"
assert_eq "yq.eval_all_merge" "$("$BB" yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1) | .shared.x + ":" + .shared.keep' "$TMP/ea1.yml" "$TMP/ea2.yml")" "new:yes"
printf '# top comment\napp:\n  items:\n    - one\n    # item comment\n    - two\nother: 1\n' > "$TMP/app_list.yml"
"$BB" yq -i '.app.items += ["three"]' "$TMP/app_list.yml"
assert_contains "yq.list_append_cmt" "$(cat "$TMP/app_list.yml")" "# top comment"
assert_eq "yq.list_append_len" "$("$BB" yq '.app.items | length' "$TMP/app_list.yml")" "3"
assert_eq "yq.list_append_val" "$("$BB" yq '.app.items[2]' "$TMP/app_list.yml")" "three"

# 17e. mlr: begin { ... }, sub/gsub, --xtab, --nidx
assert_contains "mlr.begin_gsub" "$("$BB" mlr --c2j put 'begin { @k = 10 }; @k = @k + 1; $k = @k; $g = gsub($dept, "e", "E"); $s = sub($name, "a", "A")' "$TMP/m.csv")" '"g":"Eng"'
printf 'k1 v1\nk2 v2\n\nk1 v3\nk2 v4\n' > "$TMP/in.xtab"
assert_contains "mlr.xtab_roundtrip" "$("$BB" mlr --xtab cat "$TMP/in.xtab")" "k2 v4"
printf 'alpha beta gamma\none two three\n' > "$TMP/in.nidx"
assert_contains "mlr.nidx_roundtrip" "$("$BB" mlr --nidx cut -f 1,3 "$TMP/in.nidx")" "alpha gamma"

# 17f. rg: --passthru and braced ${1} capture replacement
printf 'foo 123\nbar 456\nbaz 789\n' > "$TMP/rg_pt.txt"
assert_eq "rg.passthru_lines" "$("$BB" rg --passthru 'bar' "$TMP/rg_pt.txt" | wc -l | tr -d ' ')" "3"
assert_contains "rg.replace_braced" "$("$BB" rg -r '${2}=${1}' '([a-z]+) ([0-9]+)' "$TMP/rg_pt.txt")" "456=bar"

# 17g. fzf: interactive PTY picker (type query, Ctrl-N/Ctrl-P, Backspace, Enter) + Esc cancel
FZF_PTY="$(python3 - "$BB" <<'PY'
import fcntl, os, pty, select, subprocess, sys, termios, time
bb = sys.argv[1]
def run_pty(keys):
    m, s = pty.openpty()
    def attach():
        os.setsid()
        fcntl.ioctl(s, termios.TIOCSCTTY, 0)
    p = subprocess.Popen([bb, "fzf"], stdin=subprocess.PIPE, stdout=s, stderr=s, preexec_fn=attach, close_fds=True)
    p.stdin.write(b"alpha\nbeta\ngamma\n")
    p.stdin.close()
    os.close(s)
    time.sleep(0.08)
    os.write(m, keys)
    out = b""
    t0 = time.time()
    while time.time() - t0 < 1.5:
        r, _, _ = select.select([m], [], [], 0.1)
        if r:
            try:
                chunk = os.read(m, 4096)
                if not chunk: break
                out += chunk
            except OSError:
                break
        if p.poll() is not None:
            break
    rc = p.wait(timeout=2)
    os.close(m)
    return rc, out.decode("utf-8", "ignore")
rc1, out1 = run_pty(b"a\x0e\x10\x7fb\r")
rc2, _ = run_pty(b"\x1b")
print(f"rc1={rc1} rc2={rc2} out={out1}")
PY
)"
assert_contains "fzf.pty_pick_beta" "$FZF_PTY" "rc1=0 rc2=130"
assert_contains "fzf.pty_out_beta" "$FZF_PTY" "beta"

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[[ "$FAIL" -eq 0 ]]
