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
SUMS="$ROOT/checksums.sha256"
mkdir -p "$CACHE" "$ROOT/include"

sha256_file() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		shasum -a 256 "$1" | awk '{print $1}'
	fi
}

verify_sha256() {
	local file="$1" base expected got
	base="$(basename "$file")"
	if [[ ! -f "$SUMS" ]]; then
		echo "ERROR: missing pinned checksums file $SUMS" >&2
		return 1
	fi
	expected="$(awk -v f="$base" '$2 == f {print $1; exit}' "$SUMS")"
	if [[ -z "$expected" ]]; then
		echo "ERROR: no pinned SHA-256 entry for $base in $SUMS" >&2
		return 1
	fi
	got="$(sha256_file "$file")"
	if [[ "$got" != "$expected" ]]; then
		echo "ERROR: SHA-256 mismatch for $base (expected $expected, got $got)" >&2
		rm -f "$file"
		return 1
	fi
}

if [[ "${1:-}" == "--verify" ]]; then
	checked=0
	while read -r want fname; do
		[[ -z "$want" || "$want" == \#* ]] && continue
		if [[ -f "$CACHE/$fname" ]]; then
			verify_sha256 "$CACHE/$fname"
			checked=$((checked + 1))
		fi
	done < "$SUMS"
	echo "fetch-vendor: verified $checked cached tarballs against $SUMS"
	exit 0
fi

fetch() {
	local url="$1" out="$2"
	if [[ -f "$out" ]]; then
		verify_sha256 "$out"
		return 0
	fi
	echo "==> fetching $url"
	curl -fSL --retry 3 -o "$out.tmp" "$url"
	verify_sha256 "$out.tmp"
	mv "$out.tmp" "$out"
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
	# PCRE2's JIT backend (sljit) ships inside the release tarball under
	# deps/sljit; pcre2_jit_compile.c includes it by that relative path, so it
	# belongs next to src/. Two flags have to be in config.h rather than on a
	# command line: SUPPORT_JIT turns the JIT on, and
	# SLJIT_PROT_EXECUTABLE_ALLOCATOR is what makes sljit allocate executable
	# memory through MAP_JIT - without it on Apple Silicon the first match
	# crashes (SIGSEGV in the JIT allocator).
	if [[ -d "$CACHE/pcre2-extract/pcre2-10.45/deps/sljit" ]]; then
		mkdir -p "$ROOT/pcre2/deps"
		cp -R "$CACHE/pcre2-extract/pcre2-10.45/deps/sljit" "$ROOT/pcre2/deps/sljit"
		sed -i.bak 's|^/\* #undef SUPPORT_JIT \*/|#define SUPPORT_JIT 1|' "$ROOT/pcre2/src/config.h"
		sed -i.bak 's|^/\* #undef SLJIT_PROT_EXECUTABLE_ALLOCATOR \*/|#define SLJIT_PROT_EXECUTABLE_ALLOCATOR 1|' "$ROOT/pcre2/src/config.h"
		rm -f "$ROOT/pcre2/src/config.h.bak"
		# sljit's protected-executable allocator (the MAP_JIT path Apple Silicon
		# needs) calls secure_getenv(), a glibc-only function. Darwin has no such
		# symbol, so use getenv() there; the call only looks up TMPDIR for the
		# temporary JIT file, and nothing security-relevant depends on it.
		sed -i.bak 's|dir = secure_getenv("TMPDIR");|dir = getenv("TMPDIR");|' \
			"$ROOT/pcre2/deps/sljit/sljit_src/allocator_src/sljitProtExecAllocatorPosix.c"
		rm -f "$ROOT/pcre2/deps/sljit/sljit_src/allocator_src/sljitProtExecAllocatorPosix.c.bak"
	fi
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
	local rootdir srcroot
	rootdir="$(echo "$CACHE/tsg-extract"/*)"
	srcroot="$rootdir"
	if [[ -n "$subdir" ]]; then
		srcroot="$rootdir/$subdir"
	fi
	cp -R "$srcroot/src" "$ROOT/treesitter/grammars/$name/src"
	# Grammars with shared repo-level common/ headers (e.g. php, xml):
	# copy common/ beside src/ and normalize ../../common/ -> ../common/.
	if [[ -n "$subdir" && -d "$rootdir/common" ]]; then
		cp -R "$rootdir/common" "$ROOT/treesitter/grammars/$name/common"
		if [[ -f "$ROOT/treesitter/grammars/$name/src/scanner.c" ]]; then
			sed -i.bak 's|\.\./\.\./common/|../common/|g' "$ROOT/treesitter/grammars/$name/src/scanner.c"
			rm -f "$ROOT/treesitter/grammars/$name/src/scanner.c.bak"
		fi
	fi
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

# 39 additional pure-C, GPLv2-compatible grammars from vendor/grammar-manifest.txt (53 total)
if [[ -f "$ROOT/grammar-manifest.txt" ]]; then
	while IFS='|' read -r gname gurl gsubdir; do
		[[ -z "$gname" || "$gname" == \#* ]] && continue
		fetch_grammar "$gname" "$gurl" "$gsubdir"
	done < "$ROOT/grammar-manifest.txt"
fi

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

# 8. jqlang/jq 1.7.1 (MIT) - pure C JSON processor (wired to embedded PCRE2)
if [[ ! -d "$ROOT/jq" ]]; then
	fetch "https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-1.7.1.tar.gz" "$CACHE/jq-1.7.1.tar.gz"
	rm -rf "$CACHE/jq-extract" && mkdir -p "$CACHE/jq-extract"
	tar -xzf "$CACHE/jq-1.7.1.tar.gz" -C "$CACHE/jq-extract"
	mkdir -p "$ROOT/jq/src"
	cp -R "$CACHE/jq-extract/jq-1.7.1/src/"* "$ROOT/jq/"
	cp "$CACHE/jq-extract/jq-1.7.1/COPYING" "$ROOT/jq/"
	cp "$ROOT/jq/version.h" "$ROOT/jq/src/version.h"
	rm -rf "$CACHE/jq-extract"
fi

# 9. michaelforney/samurai 1.2 (ISC/MIT) - pure C99 ninja-compatible build tool
if [[ ! -d "$ROOT/samurai" ]]; then
	fetch "https://github.com/michaelforney/samurai/archive/refs/tags/1.2.tar.gz" "$CACHE/samurai-1.2.tar.gz"
	rm -rf "$CACHE/samu-extract" && mkdir -p "$CACHE/samu-extract"
	tar -xzf "$CACHE/samurai-1.2.tar.gz" -C "$CACHE/samu-extract"
	mkdir -p "$ROOT/samurai"
	cp "$CACHE/samu-extract/samurai-1.2/"*.c "$CACHE/samu-extract/samurai-1.2/"*.h "$CACHE/samu-extract/samurai-1.2/LICENSE" "$ROOT/samurai/"
	rm -rf "$CACHE/samu-extract"
fi

# 10. libgit2 1.9.7 (GPLv2 with linking exception + bundled xdiff/zlib/llhttp/sha1dc)
if [[ ! -d "$ROOT/libgit2" ]]; then
	fetch "https://github.com/libgit2/libgit2/archive/refs/tags/v1.9.7.tar.gz" "$CACHE/libgit2-1.9.7.tar.gz"
	rm -rf "$CACHE/lg2-extract" && mkdir -p "$CACHE/lg2-extract"
	tar -xzf "$CACHE/libgit2-1.9.7.tar.gz" -C "$CACHE/lg2-extract"
	mkdir -p "$ROOT/libgit2/src" "$ROOT/libgit2/deps"
	cp -R "$CACHE/lg2-extract/libgit2-1.9.7/include" "$ROOT/libgit2/include"
	cp -R "$CACHE/lg2-extract/libgit2-1.9.7/src/libgit2" "$ROOT/libgit2/src/libgit2"
	cp -R "$CACHE/lg2-extract/libgit2-1.9.7/src/util" "$ROOT/libgit2/src/util"
	cp -R "$CACHE/lg2-extract/libgit2-1.9.7/deps/xdiff" "$ROOT/libgit2/deps/xdiff"
	cp -R "$CACHE/lg2-extract/libgit2-1.9.7/deps/zlib" "$ROOT/libgit2/deps/zlib"
	cp -R "$CACHE/lg2-extract/libgit2-1.9.7/deps/llhttp" "$ROOT/libgit2/deps/llhttp"
	cp "$CACHE/lg2-extract/libgit2-1.9.7/COPYING" "$ROOT/libgit2/COPYING"
	rm -rf "$ROOT/libgit2/src/util/win32" "$ROOT/libgit2/src/libgit2/transports/ssh_libssh2.c"
	printf '#ifndef INCLUDE_experimental_h__\n#define INCLUDE_experimental_h__\n#endif\n' > "$ROOT/libgit2/include/git2/experimental.h"
	rm -rf "$CACHE/lg2-extract"
fi

echo "==> vendor sources ready in $ROOT"
