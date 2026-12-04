#!/bin/bash
# Tests for Tier 4 embedded C libraries: Lua 5.4, SQLite 3, zstd/unzstd/zstdcat,
# PCRE2 (search -P), and tree-sitter AST outline (C, Python, TS, Go, Rust, Bash).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

PASS=0
FAIL=0
ck() {
	local name="$1" want="$2" got="$3"
	if [[ "$got" == "$want" ]]; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: want [$want], got [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}
ck_re() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: expected regex [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}

echo "== Tier 4: --caps advertises embedded features =="
CAPS="$("$BB" --caps --format json)"
for feat in lua sqlite zstd pcre2 treesitter-outline; do
	ck "caps lists $feat" "1" "$(printf '%s' "$CAPS" | "$BB" grep -c "\"$feat\"")"
done

echo "== Tier 4: Lua 5.4 + bb helpers =="
ck "lua -e arithmetic" "42" "$("$BB" lua -e 'print(6 * 7)')"
ck "lua bb.sha256" "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824" \
	"$("$BB" lua -e 'print(bb.sha256("hello"))')"
ck "lua bb.json_decode + json_encode" '{"ok":true}' \
	"$("$BB" lua -e 'local t = bb.json_decode([[{"a":[1,2,3],"ok":true}]]); print(bb.json_encode({ok = t.ok}))')"
"$BB" lua -e 'assert(bb.writefile("luatest.txt", "from-lua"))'
ck "lua bb.writefile + bb.readfile" "from-lua" \
	"$("$BB" lua -e 'print(bb.readfile("luatest.txt"))')"
printf 'print(arg[1] .. ":" .. arg[2])\n' > script.lua
ck "lua script args" "foo:bar" "$("$BB" lua script.lua foo bar)"

echo "== Tier 4: SQLite 3 (JSON1 + FTS5 + formats) =="
"$BB" sqlite test.db "CREATE TABLE items(id INTEGER PRIMARY KEY, name TEXT, meta TEXT); INSERT INTO items VALUES (1,'alpha','{\"k\":10}'),(2,'beta','{\"k\":20}');"
SQ_JSON="$("$BB" sqlite -r -F json test.db "SELECT id, name, json_extract(meta, '\$.k') AS k FROM items ORDER BY id;")"
ck "sqlite json valid" "0" "$(printf '%s\n' "$SQ_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "sqlite json row_count=2" "2" "$(printf '%s\n' "$SQ_JSON" | "$BB" json -g .row_count)"
ck "sqlite json JSON1 extract=20" "20" "$(printf '%s\n' "$SQ_JSON" | "$BB" json -g '.rows[1][2]')"

SQ_TBL="$("$BB" sqlite -r --tables test.db)"
ck_re "sqlite --tables lists items" 'items' "$SQ_TBL"
SQ_SCH="$("$BB" sqlite -r --schema test.db)"
ck_re "sqlite --schema shows CREATE TABLE" 'CREATE TABLE items' "$SQ_SCH"

# FTS5 in :memory:
SQ_FTS="$("$BB" sqlite :memory: "CREATE VIRTUAL TABLE docs USING fts5(body); INSERT INTO docs VALUES ('busybox static binary'),('hello world'); SELECT body FROM docs WHERE docs MATCH 'static';")"
ck_re "sqlite FTS5 search" 'busybox static binary' "$SQ_FTS"

# --max-rows truncation
SQ_TRUNC="$("$BB" sqlite -r --max-rows 1 -F json test.db "SELECT * FROM items;")"
ck "sqlite --max-rows truncated=true" "true" "$(printf '%s\n' "$SQ_TRUNC" | "$BB" json -g .truncated)"
ck "sqlite --max-rows row_count=1" "1" "$(printf '%s\n' "$SQ_TRUNC" | "$BB" json -g .row_count)"

# --readonly blocks write
ck "sqlite -r blocks write" "1" "$("$BB" sqlite -r test.db "INSERT INTO items VALUES (3,'c','{}');" >/dev/null 2>&1; echo $?)"

echo "== Tier 4: zstd / unzstd / zstdcat =="
seq 1 2000 > big.txt
"$BB" zstd -q big.txt
ck "zstd created big.txt.zst" "1" "$([[ -f big.txt.zst ]] && echo 1 || echo 0)"
ck "zstd compressed smaller" "1" "$([[ $(wc -c < big.txt.zst) -lt $(wc -c < big.txt) ]] && echo 1 || echo 0)"
"$BB" zstdcat big.txt.zst > big.cat.txt
ck "zstdcat identical" "0" "$("$BB" cmp -s big.txt big.cat.txt; echo $?)"
"$BB" unzstd -f big.txt.zst -o big.out.txt
ck "unzstd identical" "0" "$("$BB" cmp -s big.txt big.out.txt; echo $?)"
# Pipe roundtrip
ck "zstd pipe roundtrip" "hello zstd pipe" "$(printf 'hello zstd pipe' | "$BB" zstd -c | "$BB" zstd -dc)"

echo "== Tier 4: PCRE2 (search -P) =="
cat > pcre.txt <<'EOF'
foo123bar
fooXYZbar
price: $42.50 (USD)
foobar
EOF
# Lookahead + \d + non-greedy
P1="$("$BB" search -P 'foo(?=\d+)' pcre.txt)"
ck "search -P lookahead matches foo123bar" "1" "$(printf '%s\n' "$P1" | "$BB" grep -c 'foo123bar')"
ck "search -P lookahead skips fooXYZbar" "0" "$(printf '%s\n' "$P1" | "$BB" grep -c 'fooXYZbar' || true)"
P2="$("$BB" search -P '\$\d+\.\d+.*?\(USD\)' pcre.txt)"
ck "search -P non-greedy + \\d matches" "1" "$(printf '%s\n' "$P2" | "$BB" grep -c '42\.50')"

echo "== Tier 4: tree-sitter AST outline =="
cat > demo.ts <<'EOF'
import { readFile } from "fs";

export interface Config {
  host: string;
  port: number;
}

export class Server {
  start(cfg: Config): void {
    console.log(cfg.host);
  }
}

export const helper = (x: number): number => {
  return x * 2;
};
EOF
TS_JSON="$("$BB" outline -f json -I demo.ts)"
ck "outline TS valid json" "0" "$(printf '%s\n' "$TS_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "outline TS import" '"kind":"import"' "$TS_JSON"
ck_re "outline TS interface Config" '"kind":"interface".*"name":"Config"' "$TS_JSON"
ck_re "outline TS class Server" '"kind":"class".*"name":"Server"' "$TS_JSON"
ck_re "outline TS method start" '"kind":"function".*"name":"start"' "$TS_JSON"
ck_re "outline TS arrow helper" '"kind":"function".*"name":"helper"' "$TS_JSON"

cat > demo.rs <<'EOF'
use std::io;

pub struct Point {
    x: i32,
    y: i32,
}

impl Point {
    pub fn dist(&self) -> i32 {
        self.x + self.y
    }
}
EOF
RS_JSON="$("$BB" outline -f json -I demo.rs)"
ck "outline Rust valid json" "0" "$(printf '%s\n' "$RS_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "outline Rust struct Point" '"kind":"struct".*"name":"Point"' "$RS_JSON"
ck_re "outline Rust impl method dist" '"kind":"function".*"name":"dist"' "$RS_JSON"

cat > demo.go <<'EOF'
package main

import "fmt"

type Handler struct {
	Name string
}

func (h *Handler) Serve() {
	fmt.Println(h.Name)
}
EOF
GO_JSON="$("$BB" outline -f json -I demo.go)"
ck "outline Go valid json" "0" "$(printf '%s\n' "$GO_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "outline Go struct Handler" '"kind":"struct".*"name":"Handler"' "$GO_JSON"
ck_re "outline Go method Serve" '"kind":"function".*"name":"Serve"' "$GO_JSON"

cat > demo.c <<'EOF'
#include <stdio.h>

struct widget {
    int id;
};

static int *
make_widget(int id)
{
    return NULL;
}
EOF
C_JSON="$("$BB" outline -f json -I demo.c)"
ck "outline C valid json" "0" "$(printf '%s\n' "$C_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck_re "outline C struct widget" '"kind":"struct".*"name":"widget"' "$C_JSON"
ck_re "outline C multiline pointer fn make_widget" '"kind":"function".*"line":7,"end_line":11.*"name":"make_widget"' "$C_JSON"

echo "tier4-embedded: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
