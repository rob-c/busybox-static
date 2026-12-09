#!/bin/bash
# Build static vendor archive (libbb_vendor.a) for a busybox target.
# Usage: build-vendor.sh <build_dir> <cc_cmd> <ar_cmd> <ranlib_cmd>
#
# Embeds 5 pure-C, GPLv2-only-compatible libraries:
#   - Lua 5.4.7       (MIT)
#   - SQLite 3.49.1   (Public Domain)
#   - zstd 1.5.7      (BSD-3-Clause / GPLv2)
#   - PCRE2 10.45     (BSD-3-Clause)
#   - tree-sitter     (MIT) + C, Python, JS, TS, TSX, Go, Rust, Bash grammars
set -euo pipefail

BUILD_DIR="${1:?usage: build-vendor.sh BUILD_DIR CC AR RANLIB}"
CC_CMD="${2:?missing CC}"
AR_CMD="${3:?missing AR}"
RANLIB_CMD="${4:?missing RANLIB}"

VROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$BUILD_DIR/vendor"
LIB="$OUT/libbb_vendor.a"
STAMP="$OUT/.stamp"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4)"

if [[ ! -d "$VROOT/lua" ]] || [[ ! -f "$VROOT/sqlite/sqlite3.c" ]] || [[ ! -d "$VROOT/zstd/lib" ]] || [[ ! -d "$VROOT/pcre2/src" ]] || [[ ! -d "$VROOT/treesitter/runtime" ]]; then
	echo "vendor sources missing; run ./vendor/fetch-vendor.sh first" >&2
	exit 1
fi

# Cache hit check
STAMP_KEY="$CC_CMD|$(stat -f %m "$0" 2>/dev/null || stat -c %Y "$0")"
if [[ -f "$LIB" ]] && [[ -f "$STAMP" ]] && [[ "$(cat "$STAMP")" == "$STAMP_KEY" ]]; then
	exit 0
fi

rm -rf "$OUT"
mkdir -p "$OUT/obj"

# Simple parallel job runner using background subshells bounded to $JOBS
PIDS=()
run_cc() {
	local obj="$1" src="$2"
	shift 2
	# $VENDOR_OPT (default -O2) is the optimisation used for hot libraries; a
	# caller may pass -O1 in "$@" (later flags win) for generated table code.
	# shellcheck disable=SC2086
	$CC_CMD ${VENDOR_OPT:--O2} ${VENDOR_EXTRA:-} -ffunction-sections -fdata-sections -DNDEBUG -w -c "$@" -o "$obj" "$src" &
	PIDS+=($!)
	if (( ${#PIDS[@]} >= JOBS )); then
		wait "${PIDS[0]}"
		PIDS=("${PIDS[@]:1}")
	fi
}

wait_all() {
	local p
	for p in "${PIDS[@]}"; do
		wait "$p"
	done
	PIDS=()
}

# Optimisation tier for the hot vendor libraries.  Lua, SQLite, zstd and PCRE2
# are on the latency path of `lua`, `sqlite`, `search`, `replace` and `brief`, so
# they get -O3; tree-sitter's generated parser tables stay at -O1 (they are data
# and -O3 on them only costs build time).  Coverage builds keep -O0 elsewhere and
# are unaffected: this script never sees the instrumentation flags.
VENDOR_OPT="${VENDOR_OPT:--O3}"
VENDOR_EXTRA=""
case "$CC_CMD" in
*"mmacosx-version-min"*)
	# -mcpu=apple-m1 is an ARM64 CPU name.  The x86_64 slices compile with the
	# same macOS SDK but must never see it: clang rejects it with the misleading
	# "clang: error: unsupported option '-mcpu=' for target 'arm64-apple-darwin'"
	# (the empty value and the host triple are both artefacts of its error
	# formatting), and that is what broke darwin-amd64 and, through it,
	# darwin-universal on the first 0.9.0 build-all run.
	case "$CC_CMD" in
	*"-arch arm64"*) VENDOR_OPT="$VENDOR_OPT -mcpu=apple-m1" ;;
	esac
	;;
*)
	# Linux: the vendor archive carries ~231 KB of .eh_frame/.eh_frame_hdr that
	# nothing in a static musl binary ever unwinds.  No C++ is compiled here, so
	# dropping the tables is safe and costs nothing at runtime.
	VENDOR_EXTRA="-fno-unwind-tables -fno-asynchronous-unwind-tables"
	;;
esac

echo "    [vendor] compiling Lua 5.4, SQLite 3, zstd, PCRE2, libyaml, Mbed TLS 3.6, tree-sitter (+14 grammars)..."

# 1. Lua 5.4.7 (POSIX without dlopen so static musl links with 0 NEEDED)
for f in "$VROOT"/lua/*.c; do
	b="$(basename "$f" .c)"
	run_cc "$OUT/obj/lua_${b}.o" "$f" -DLUA_USE_POSIX -I"$VROOT/lua"
done

# 2. SQLite 3.49.1 (no dynamic extension loading, single-threaded, FTS5 + JSON1)
run_cc "$OUT/obj/sqlite3.o" "$VROOT/sqlite/sqlite3.c" \
	-DSQLITE_OMIT_LOAD_EXTENSION=1 \
	-DSQLITE_THREADSAFE=0 \
	-DSQLITE_ENABLE_FTS5=1 \
	-DSQLITE_ENABLE_JSON1=1 \
	-DSQLITE_DQS=0 \
	-DSQLITE_DEFAULT_MEMSTATUS=0 \
	-DSQLITE_OMIT_DEPRECATED=1 \
	-DSQLITE_OMIT_PROGRESS_CALLBACK=1 \
	-DSQLITE_DEFAULT_CACHE_SIZE=-16000 \
	-I"$VROOT/sqlite"

# 3. zstd 1.5.7 (pure C, no asm, no threads)
for f in \
	"$VROOT"/zstd/lib/common/*.c \
	"$VROOT"/zstd/lib/compress/*.c \
	"$VROOT"/zstd/lib/decompress/*.c
do
	dir="$(basename "$(dirname "$f")")"
	b="$(basename "$f" .c)"
	run_cc "$OUT/obj/zstd_${dir}_${b}.o" "$f" \
		-DZSTD_DISABLE_ASM=1 \
		-DZSTD_MULTITHREAD=0 \
		-I"$VROOT/zstd/lib" \
		-I"$VROOT/zstd/lib/common"
done

# 4. PCRE2 10.45 (8-bit UTF-8 + Unicode properties, static)
PCRE2_SRCS=(
	pcre2_auto_possess.c
	pcre2_chartables.c
	pcre2_chkdint.c
	pcre2_compile.c
	pcre2_compile_class.c
	pcre2_config.c
	pcre2_context.c
	pcre2_convert.c
	pcre2_dfa_match.c
	pcre2_error.c
	pcre2_extuni.c
	pcre2_find_bracket.c
	pcre2_jit_compile.c
	pcre2_maketables.c
	pcre2_match.c
	pcre2_match_data.c
	pcre2_newline.c
	pcre2_ord2utf.c
	pcre2_pattern_info.c
	pcre2_script_run.c
	pcre2_serialize.c
	pcre2_string_utils.c
	pcre2_study.c
	pcre2_substitute.c
	pcre2_substring.c
	pcre2_tables.c
	pcre2_ucd.c
	pcre2_valid_utf.c
	pcre2_xclass.c
)
# PCRE2's JIT lives in pcre2_jit_compile.c, which #includes ../deps/sljit/...
# That directory is not part of the pcre2 release tarball this project unpacks
# (it ships with the upstream git tree only), so the JIT can only be built when
# sljit is actually present.  Turning SUPPORT_JIT on without it fails the build,
# and vendoring another source tree needs a network fetch, which this repo does
# not do at build time - so JIT stays off unless sljit appears.
PCRE2_JIT_DEFINE=""
if [[ -f "$VROOT/pcre2/deps/sljit/sljit_src/sljitLir.c" ]] \
&& ! grep -q '^#define SUPPORT_JIT' "$VROOT/pcre2/src/config.h" 2>/dev/null; then
	PCRE2_JIT_DEFINE="-DSUPPORT_JIT"
fi
for s in "${PCRE2_SRCS[@]}"; do
	b="${s%.c}"
	run_cc "$OUT/obj/pcre2_${b}.o" "$VROOT/pcre2/src/$s" \
		-DHAVE_CONFIG_H \
		-DPCRE2_CODE_UNIT_WIDTH=8 \
		-DPCRE2_STATIC \
		-DSUPPORT_UNICODE \
		${PCRE2_JIT_DEFINE:-} \
		-I"$VROOT/pcre2/src"
done

# 5. tree-sitter 0.25.3 core runtime (amalgamation lib.c)
run_cc "$OUT/obj/ts_runtime.o" "$VROOT/treesitter/runtime/src/lib.c" \
	-I"$VROOT/treesitter/runtime/include" \
	-I"$VROOT/treesitter/runtime/src"

# 6. tree-sitter pure-C grammars (compile huge parser.c tables with -O1 for speed & size)
for g in c cpp python javascript typescript tsx go rust bash java json yaml html css; do
	gdir="$VROOT/treesitter/grammars/$g/src"
	VENDOR_OPT=-O1 run_cc "$OUT/obj/ts_${g}_parser.o" "$gdir/parser.c" \
		-O1 \
		-I"$gdir" \
		-I"$VROOT/treesitter/runtime/include"
	if [[ -f "$gdir/scanner.c" ]]; then
		run_cc "$OUT/obj/ts_${g}_scanner.o" "$gdir/scanner.c" \
			-I"$gdir" \
			-I"$VROOT/treesitter/runtime/include"
	fi
done

# 7. libyaml 0.2.5 (MIT)
if [[ -d "$VROOT/libyaml/src" ]]; then
	for f in "$VROOT"/libyaml/src/*.c; do
		b="$(basename "$f" .c)"
		run_cc "$OUT/obj/yaml_${b}.o" "$f" \
			-DYAML_DECLARE_STATIC \
			-DYAML_VERSION_MAJOR=0 -DYAML_VERSION_MINOR=2 -DYAML_VERSION_PATCH=5 \
			-DYAML_VERSION_STRING='"0.2.5"' \
			-I"$VROOT/libyaml/include" \
			-I"$VROOT/libyaml/src"
	done
fi

# 8. Mbed TLS 3.6.3 LTS (selected under GPL-2.0-or-later)
if [[ -d "$VROOT/mbedtls/library" ]]; then
	for f in "$VROOT"/mbedtls/library/*.c; do
		b="$(basename "$f" .c)"
		run_cc "$OUT/obj/mbedtls_${b}.o" "$f" \
			-I"$VROOT/mbedtls/include" \
			-I"$VROOT/mbedtls/library"
	done
fi

wait_all

rm -f "$LIB"
"$AR_CMD" rcs "$LIB" "$OUT"/obj/*.o
"$RANLIB_CMD" "$LIB"
printf '%s\n' "$STAMP_KEY" > "$STAMP"
ls -lh "$LIB"
