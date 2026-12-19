#!/usr/bin/env bash
# Test on-demand tree-sitter grammar sidecar (libbb_grammars.{dylib,so,dll})
# across Darwin, static Linux (in-process ELF64 loader), and FreeBSD.
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; }

BB_DIR="$(cd "$(dirname "$BB")" && pwd)"
BB="$BB_DIR/$(basename "$BB")"
LIB_DIR="$(cd "$BB_DIR/../lib" 2>/dev/null && pwd || true)"
SIDECAR=""
for cand in \
	"$BB_DIR/libbb_grammars.dylib" "$BB_DIR/libbb_grammars.so" "$BB_DIR/libbb_grammars.dll" \
	"$LIB_DIR/libbb_grammars.dylib" "$LIB_DIR/libbb_grammars.so" "$LIB_DIR/libbb_grammars.dll"
do
	if [[ -f "$cand" ]]; then
		SIDECAR="$cand"
		break
	fi
done

echo "=== Grammar sidecar suite ($BB) ==="
if [[ -n "$SIDECAR" ]]; then
	ok "sidecar present: $(basename "$SIDECAR")"
else
	fail "sidecar present beside binary or in ../lib"
	echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
	exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

printf 'int add(int a, int b) { return a + b; }\n' > "$TMP/a.c"
printf 'int add(int a, int b) { return a - b; }\n' > "$TMP/b.c"
printf 'def greet(name):\n    return f"hi {name}"\n' > "$TMP/a.py"
printf 'package main\nfunc main() { println(1) }\n' > "$TMP/a.go"
printf 'fn square(x: i32) -> i32 { x * x }\n' > "$TMP/a.rs"
printf 'function mul(a, b) { return a * b; }\n' > "$TMP/a.js"
printf 'function sub(a: number, b: number): number { return a - b; }\n' > "$TMP/a.ts"
printf '#!/bin/sh\nhello() { echo hi; }\n' > "$TMP/a.sh"
printf '{"k":[1,2,3]}\n' > "$TMP/a.json"
printf 'key: value\nlist:\n  - one\n' > "$TMP/a.yaml"
printf '<html><body><h1>hi</h1></body></html>\n' > "$TMP/a.html"
printf 'body { color: red; }\n' > "$TMP/a.css"

LANGS="$("$BB" ast langs | wc -l | tr -d ' ')"
if [[ "$LANGS" -ge 14 ]]; then ok "ast langs reports >=14 languages ($LANGS)"; else fail "ast langs ($LANGS)"; fi

if "$BB" outline "$TMP/a.c" | grep -q "add"; then ok "outline C via sidecar"; else fail "outline C"; fi
if "$BB" ast def "$TMP/a.c" add | grep -q "return a + b"; then ok "ast def C via sidecar"; else fail "ast def C"; fi
if "$BB" outline "$TMP/a.py" | grep -q "greet"; then ok "outline Python (external scanner)"; else fail "outline Python"; fi
if "$BB" outline "$TMP/a.go" | grep -q "main"; then ok "outline Go"; else fail "outline Go"; fi
if "$BB" outline "$TMP/a.rs" | grep -q "square"; then ok "outline Rust (external scanner)"; else fail "outline Rust"; fi
if "$BB" outline "$TMP/a.js" | grep -q "mul"; then ok "outline JavaScript (external scanner)"; else fail "outline JS"; fi
if "$BB" outline "$TMP/a.ts" | grep -q "sub"; then ok "outline TypeScript (external scanner)"; else fail "outline TS"; fi
if "$BB" outline "$TMP/a.sh" | grep -q "hello"; then ok "outline Bash (external scanner)"; else fail "outline Bash"; fi
if "$BB" ast dump "$TMP/a.json" | grep -q "document"; then ok "ast dump JSON"; else fail "ast dump JSON"; fi
if "$BB" ast dump "$TMP/a.yaml" | grep -q "stream"; then ok "ast dump YAML (external scanner)"; else fail "ast dump YAML"; fi
if "$BB" ast dump "$TMP/a.html" | grep -q "element"; then ok "ast dump HTML (external scanner)"; else fail "ast dump HTML"; fi
if "$BB" ast dump "$TMP/a.css" | grep -q "stylesheet"; then ok "ast dump CSS (external scanner)"; else fail "ast dump CSS"; fi

if "$BB" lua -e 'local s = bb.treesitter_sexp("c", "int f(void){return 7;}"); assert(s and s:find("function_definition"))'; then
	ok "lua bb.treesitter_sexp via sidecar"
else
	fail "lua bb.treesitter_sexp"
fi
if "$BB" sg -l c -p 'return $A + $B' "$TMP/a.c" | grep -q "return a + b"; then
	ok "sg / ast-grep via sidecar"
else
	fail "sg / ast-grep"
fi
if ( "$BB" difft "$TMP/a.c" "$TMP/b.c" || true ) | grep -q "return a"; then
	ok "difft structural diff via sidecar"
else
	fail "difft structural diff"
fi

# Isolated binary without sidecar -> must degrade gracefully (no crash)
mkdir -p "$TMP/nolib" "$TMP/beside"
cp "$BB" "$TMP/nolib/busybox"
chmod +x "$TMP/nolib/busybox"
if [[ "$(uname -s)" == "Darwin" ]]; then
	codesign -s - --force "$TMP/nolib/busybox" >/dev/null 2>&1 || true
fi
if "$TMP/nolib/busybox" ast def "$TMP/a.c" add >/dev/null 2>&1; then
	fail "missing sidecar unexpectedly succeeded"
else
	ok "missing sidecar degrades cleanly (non-zero, no crash)"
fi

if BB_GRAMMARS="$SIDECAR" "$TMP/nolib/busybox" ast def "$TMP/a.c" add | grep -q "return a + b"; then
	ok "BB_GRAMMARS env override loads sidecar"
else
	fail "BB_GRAMMARS env override"
fi

cp "$BB" "$TMP/beside/busybox"
cp "$SIDECAR" "$TMP/beside/$(basename "$SIDECAR")"
chmod +x "$TMP/beside/busybox"
if [[ "$(uname -s)" == "Darwin" ]]; then
	codesign -s - --force "$TMP/beside/busybox" "$TMP/beside/$(basename "$SIDECAR")" >/dev/null 2>&1 || true
fi
if "$TMP/beside/busybox" outline "$TMP/a.py" | grep -q "greet"; then
	ok "sidecar beside binary loads without ../lib"
else
	fail "sidecar beside binary"
fi

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[[ "$FAIL" -eq 0 ]]
