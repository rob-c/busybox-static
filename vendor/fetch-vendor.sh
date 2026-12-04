#!/bin/bash
# Fetch pinned, GPLv2-only-compatible upstream C libraries into vendor/.
#
# Licenses (all GPLv2-compatible):
#   - Lua 5.4.7:      MIT
#   - SQLite 3:       Public Domain
#   - zstd 1.5.7:     BSD-3-Clause (dual BSD/GPLv2)
#   - PCRE2 10.45:    BSD-3-Clause
#   - tree-sitter:    MIT (core runtime + C/Python/JS/TS/Go/Rust/Bash grammars)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE="$ROOT/.cache"
mkdir -p "$CACHE" "$ROOT/include"

fetch() {
	local url="$1" out="$2"
	if [[ ! -f "$out" ]]; then
		echo "==> fetching $url"
		curl -fSL --retry 3 -o "$out.tmp" "$url"
		mv "$out.tmp" "$out"
	fi
}

# 1. Lua 5.4.7 (MIT)
if [[ ! -d "$ROOT/lua" ]]; then
	fetch "https://www.lua.org/ftp/lua-5.4.7.tar.gz" "$CACHE/lua-5.4.7.tar.gz"
	rm -rf "$CACHE/lua-extract" && mkdir -p "$CACHE/lua-extract"
	tar -xzf "$CACHE/lua-5.4.7.tar.gz" -C "$CACHE/lua-extract"
	mkdir -p "$ROOT/lua"
	cp "$CACHE/lua-extract/lua-5.4.7/src/"*.c "$CACHE/lua-extract/lua-5.4.7/src/"*.h "$ROOT/lua/"
	# Drop standalone interpreter mains (we provide our own busybox applet)
	rm -f "$ROOT/lua/lua.c" "$ROOT/lua/luac.c" "$ROOT/lua/onelua.c"
	rm -rf "$CACHE/lua-extract"
fi

# 2. SQLite 3 amalgamation (Public Domain)
if [[ ! -f "$ROOT/sqlite/sqlite3.c" ]]; then
	fetch "https://www.sqlite.org/2025/sqlite-amalgamation-3490100.zip" "$CACHE/sqlite.zip"
	rm -rf "$CACHE/sqlite-extract" && mkdir -p "$CACHE/sqlite-extract"
	unzip -q "$CACHE/sqlite.zip" -d "$CACHE/sqlite-extract"
	mkdir -p "$ROOT/sqlite"
	cp "$CACHE/sqlite-extract"/sqlite-amalgamation-*/sqlite3.c "$ROOT/sqlite/"
	cp "$CACHE/sqlite-extract"/sqlite-amalgamation-*/sqlite3.h "$ROOT/sqlite/"
	cp "$CACHE/sqlite-extract"/sqlite-amalgamation-*/sqlite3ext.h "$ROOT/sqlite/"
	rm -rf "$CACHE/sqlite-extract"
fi

# 3. zstd 1.5.7 (BSD-3-Clause / GPLv2)
if [[ ! -d "$ROOT/zstd" ]]; then
	fetch "https://github.com/facebook/zstd/releases/download/v1.5.7/zstd-1.5.7.tar.gz" "$CACHE/zstd-1.5.7.tar.gz"
	rm -rf "$CACHE/zstd-extract" && mkdir -p "$CACHE/zstd-extract"
	tar -xzf "$CACHE/zstd-1.5.7.tar.gz" -C "$CACHE/zstd-extract"
	mkdir -p "$ROOT/zstd"
	cp -R "$CACHE/zstd-extract/zstd-1.5.7/lib" "$ROOT/zstd/lib"
	cp "$CACHE/zstd-extract/zstd-1.5.7/LICENSE" "$ROOT/zstd/"
	rm -rf "$CACHE/zstd-extract"
fi

# 4. PCRE2 10.45 (BSD-3-Clause)
if [[ ! -d "$ROOT/pcre2" ]]; then
	fetch "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.45/pcre2-10.45.tar.gz" "$CACHE/pcre2-10.45.tar.gz"
	rm -rf "$CACHE/pcre2-extract" && mkdir -p "$CACHE/pcre2-extract"
	tar -xzf "$CACHE/pcre2-10.45.tar.gz" -C "$CACHE/pcre2-extract"
	mkdir -p "$ROOT/pcre2"
	cp -R "$CACHE/pcre2-extract/pcre2-10.45/src" "$ROOT/pcre2/src"
	cp "$CACHE/pcre2-extract/pcre2-10.45/LICENCE.md" "$ROOT/pcre2/" 2>/dev/null || cp "$CACHE/pcre2-extract/pcre2-10.45/LICENCE" "$ROOT/pcre2/" 2>/dev/null || true
	cp "$ROOT/pcre2/src/pcre2.h.generic" "$ROOT/pcre2/src/pcre2.h"
	cp "$ROOT/pcre2/src/config.h.generic" "$ROOT/pcre2/src/config.h"
	cp "$ROOT/pcre2/src/pcre2_chartables.c.dist" "$ROOT/pcre2/src/pcre2_chartables.c"
	rm -rf "$CACHE/pcre2-extract"
fi

# 5. tree-sitter core runtime + pure-C language grammars (MIT)
if [[ ! -d "$ROOT/treesitter/runtime" ]]; then
	fetch "https://github.com/tree-sitter/tree-sitter/archive/refs/tags/v0.25.3.tar.gz" "$CACHE/ts-core.tar.gz"
	rm -rf "$CACHE/ts-extract" && mkdir -p "$CACHE/ts-extract"
	tar -xzf "$CACHE/ts-core.tar.gz" -C "$CACHE/ts-extract"
	mkdir -p "$ROOT/treesitter/runtime"
	cp -R "$CACHE/ts-extract/tree-sitter-0.25.3/lib/include" "$ROOT/treesitter/runtime/include"
	cp -R "$CACHE/ts-extract/tree-sitter-0.25.3/lib/src" "$ROOT/treesitter/runtime/src"
	cp "$CACHE/ts-extract/tree-sitter-0.25.3/LICENSE" "$ROOT/treesitter/"
	rm -rf "$CACHE/ts-extract"
fi

fetch_grammar() {
	local name="$1" url="$2" subdir="$3"
	if [[ -d "$ROOT/treesitter/grammars/$name" ]]; then
		return
	fi
	fetch "$url" "$CACHE/ts-$name.tar.gz"
	rm -rf "$CACHE/tsg-extract" && mkdir -p "$CACHE/tsg-extract"
	tar -xzf "$CACHE/ts-$name.tar.gz" -C "$CACHE/tsg-extract"
	mkdir -p "$ROOT/treesitter/grammars/$name"
	local srcroot
	srcroot="$(echo "$CACHE/tsg-extract"/*)"
	if [[ -n "$subdir" ]]; then
		srcroot="$srcroot/$subdir"
	fi
	cp -R "$srcroot/src" "$ROOT/treesitter/grammars/$name/src"
	rm -rf "$CACHE/tsg-extract"
}

fetch_grammar "c"          "https://github.com/tree-sitter/tree-sitter-c/archive/refs/tags/v0.23.6.tar.gz" ""
fetch_grammar "python"     "https://github.com/tree-sitter/tree-sitter-python/archive/refs/tags/v0.23.6.tar.gz" ""
fetch_grammar "javascript" "https://github.com/tree-sitter/tree-sitter-javascript/archive/refs/tags/v0.23.1.tar.gz" ""
fetch_grammar "typescript" "https://github.com/tree-sitter/tree-sitter-typescript/archive/refs/tags/v0.23.2.tar.gz" "typescript"
if [[ ! -d "$ROOT/treesitter/grammars/tsx" ]] || [[ ! -d "$ROOT/treesitter/grammars/common" ]]; then
	rm -rf "$CACHE/tsg-extract" && mkdir -p "$CACHE/tsg-extract"
	tar -xzf "$CACHE/ts-typescript.tar.gz" -C "$CACHE/tsg-extract"
	tsroot="$(echo "$CACHE/tsg-extract"/*)"
	mkdir -p "$ROOT/treesitter/grammars/common" "$ROOT/treesitter/grammars/tsx"
	cp -R "$tsroot/common/"* "$ROOT/treesitter/grammars/common/"
	cp -R "$tsroot/tsx/src" "$ROOT/treesitter/grammars/tsx/src"
	rm -rf "$CACHE/tsg-extract"
fi
fetch_grammar "go"         "https://github.com/tree-sitter/tree-sitter-go/archive/refs/tags/v0.23.4.tar.gz" ""
fetch_grammar "rust"       "https://github.com/tree-sitter/tree-sitter-rust/archive/refs/tags/v0.23.2.tar.gz" ""
fetch_grammar "bash"       "https://github.com/tree-sitter/tree-sitter-bash/archive/refs/tags/v0.23.3.tar.gz" ""
fetch_grammar "cpp"        "https://github.com/tree-sitter/tree-sitter-cpp/archive/refs/tags/v0.23.4.tar.gz" ""
fetch_grammar "java"       "https://github.com/tree-sitter/tree-sitter-java/archive/refs/tags/v0.23.5.tar.gz" ""
fetch_grammar "json"       "https://github.com/tree-sitter/tree-sitter-json/archive/refs/tags/v0.24.8.tar.gz" ""
fetch_grammar "yaml"       "https://github.com/tree-sitter-grammars/tree-sitter-yaml/archive/refs/tags/v0.7.0.tar.gz" ""
fetch_grammar "html"       "https://github.com/tree-sitter/tree-sitter-html/archive/refs/tags/v0.23.2.tar.gz" ""
fetch_grammar "css"        "https://github.com/tree-sitter/tree-sitter-css/archive/refs/tags/v0.23.2.tar.gz" ""

# 6. libyaml 0.2.5 (MIT)
if [[ ! -d "$ROOT/libyaml" ]]; then
	fetch "https://github.com/yaml/libyaml/releases/download/0.2.5/yaml-0.2.5.tar.gz" "$CACHE/yaml-0.2.5.tar.gz"
	rm -rf "$CACHE/yaml-extract" && mkdir -p "$CACHE/yaml-extract"
	tar -xzf "$CACHE/yaml-0.2.5.tar.gz" -C "$CACHE/yaml-extract"
	mkdir -p "$ROOT/libyaml/src" "$ROOT/libyaml/include"
	cp "$CACHE/yaml-extract/yaml-0.2.5/include/yaml.h" "$ROOT/libyaml/include/"
	cp "$CACHE/yaml-extract/yaml-0.2.5/src/"*.c "$CACHE/yaml-extract/yaml-0.2.5/src/"*.h "$ROOT/libyaml/src/"
	cp "$CACHE/yaml-extract/yaml-0.2.5/License" "$ROOT/libyaml/" 2>/dev/null || true
	rm -rf "$CACHE/yaml-extract"
fi

# 7. Mbed TLS 3.6.3 LTS (dual Apache-2.0 OR GPL-2.0-or-later; selected under GPL-2.0-or-later)
if [[ ! -d "$ROOT/mbedtls" ]]; then
	fetch "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.3/mbedtls-3.6.3.tar.bz2" "$CACHE/mbedtls-3.6.3.tar.bz2"
	rm -rf "$CACHE/mbedtls-extract" && mkdir -p "$CACHE/mbedtls-extract"
	tar -xjf "$CACHE/mbedtls-3.6.3.tar.bz2" -C "$CACHE/mbedtls-extract"
	mkdir -p "$ROOT/mbedtls"
	cp -R "$CACHE/mbedtls-extract/mbedtls-3.6.3/include" "$ROOT/mbedtls/include"
	cp -R "$CACHE/mbedtls-extract/mbedtls-3.6.3/library" "$ROOT/mbedtls/library"
	cp "$CACHE/mbedtls-extract/mbedtls-3.6.3/LICENSE" "$ROOT/mbedtls/" 2>/dev/null || true
	rm -rf "$CACHE/mbedtls-extract"
fi

echo "==> vendor sources ready in $ROOT"
