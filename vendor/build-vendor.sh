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
TS_GRAMMARS="${TS_GRAMMARS:-full}"
STAMP_KEY="$CC_CMD|WITH_GIT=${WITH_GIT:-1}|TS_GRAMMARS=$TS_GRAMMARS|$(stat -f %m "$0" 2>/dev/null || stat -c %Y "$0")"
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

echo "    [vendor] compiling Lua 5.4, SQLite 3, zstd, PCRE2, libyaml, Mbed TLS 3.6, tree-sitter (+53 grammars)..."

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
# fetch-vendor.sh copies deps/sljit out of the pcre2 tarball and sets SUPPORT_JIT
# plus SLJIT_PROT_EXECUTABLE_ALLOCATOR in config.h. Both must live in config.h:
# a -DSUPPORT_JIT here alone leaves pcre2.h and the objects disagreeing about
# the build, and the first pcre2_match() crashes.
PCRE2_JIT_DEFINE=""
if [[ -f "$VROOT/pcre2/deps/sljit/sljit_src/sljitLir.c" ]] \
&& grep -q '^#define SUPPORT_JIT' "$VROOT/pcre2/src/config.h" 2>/dev/null; then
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

# 6. tree-sitter pure-C grammars (TS_GRAMMARS=full: 53 langs; TS_GRAMMARS=core: 14 base langs)
CORE_GRAMMARS=" c cpp python javascript typescript tsx go rust bash java json yaml html css "
for gpath in "$VROOT"/treesitter/grammars/*/; do
	g="$(basename "$gpath")"
	[[ "$g" == "common" ]] && continue
	if [[ "$TS_GRAMMARS" == "core" ]] && [[ "$CORE_GRAMMARS" != *" $g "* ]]; then
		continue
	fi
	gdir="${gpath}src"
	[[ -f "$gdir/parser.c" ]] || continue
	VENDOR_OPT=-O1 run_cc "$OUT/obj/ts_${g}_parser.o" "$gdir/parser.c" \
		-O1 \
		-I"$gdir" \
		-I"$gpath" \
		-I"$VROOT/treesitter/runtime/include"
	if [[ -f "$gdir/scanner.c" ]]; then
		run_cc "$OUT/obj/ts_${g}_scanner.o" "$gdir/scanner.c" \
			-I"$gdir" \
			-I"$gpath" \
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

# 9. jqlang/jq 1.7.1 (MIT) wired to embedded PCRE2 10.45
if [[ -f "$VROOT/jq/jq.h" ]]; then
	JQ_SRCS=(
		builtin.c
		bytecode.c
		compile.c
		execute.c
		jq_test.c
		jv.c
		jv_alloc.c
		jv_aux.c
		jv_dtoa.c
		jv_dtoa_tsd.c
		jv_file.c
		jv_parse.c
		jv_print.c
		jv_unicode.c
		lexer.c
		linker.c
		locfile.c
		parser.c
		util.c
		decNumber/decContext.c
		decNumber/decNumber.c
	)
	for s in "${JQ_SRCS[@]}"; do
		b="${s//\//_}"
		b="${b%.c}"
		run_cc "$OUT/obj/jq_${b}.o" "$VROOT/jq/$s" \
			-include "$VROOT/jq/config.h" \
			-I"$VROOT/jq" \
			-I"$VROOT/pcre2/src"
	done
	run_cc "$OUT/obj/jq_main.o" "$VROOT/jq/main.c" \
		-include "$VROOT/jq/config.h" \
		-Dmain=bb_jq_cli_main \
		-I"$VROOT/jq" \
		-I"$VROOT/pcre2/src"
fi

# 10. michaelforney/samurai 1.2 (ISC/MIT pure C99 ninja-compatible build tool)
if [[ -f "$VROOT/samurai/samu.c" ]]; then
	SAMU_SRCS=(
		build.c
		deps.c
		env.c
		graph.c
		htab.c
		log.c
		parse.c
		scan.c
		tool.c
		tree.c
		util.c
	)
	for s in "${SAMU_SRCS[@]}"; do
		b="${s%.c}"
		run_cc "$OUT/obj/samu_${b}.o" "$VROOT/samurai/$s" \
			-include "$VROOT/samurai/samu_ns.h" \
			-I"$VROOT/samurai"
	done
	run_cc "$OUT/obj/samu_samu.o" "$VROOT/samurai/samu.c" \
		-include "$VROOT/samurai/samu_ns.h" \
		-Dmain=bb_samu_main \
		-I"$VROOT/samurai"
fi

# 11. libgit2 1.9.7 (GPLv2+LE; wired to embedded Mbed TLS 3.6 + PCRE2 10.45 + bundled zlib/xdiff/llhttp)
if [[ "${WITH_GIT:-1}" == 1 ]] && [[ -f "$VROOT/libgit2/include/git2.h" ]]; then
	LG2="$VROOT/libgit2"
	LG2_GEN="$OUT/lg2_gen"
	mkdir -p "$LG2_GEN"
	cp "$VROOT/libgit2_features.h" "$LG2_GEN/git2_features.h"
	cp "$LG2/include/git2/experimental.h" "$LG2_GEN/experimental.h"
	LG2_FLAGS=(
		-D_GNU_SOURCE
		-DPCRE2_STATIC
		-DPCRE2_CODE_UNIT_WIDTH=8
		-DSHA1DC_NO_STANDARD_INCLUDES=1
		'-DSHA1DC_CUSTOM_INCLUDE_SHA1_C="git2_util.h"'
		'-DSHA1DC_CUSTOM_INCLUDE_UBC_CHECK_C="git2_util.h"'
		-DZ_PREFIX
		-I"$LG2_GEN"
		-I"$LG2/include"
		-I"$LG2/src/libgit2"
		-I"$LG2/src/util"
		-I"$LG2/deps/xdiff"
		-I"$LG2/deps/zlib"
		-I"$LG2/deps/llhttp"
		-I"$VROOT/mbedtls/include"
		-I"$VROOT/pcre2/src"
	)
	for f in "$LG2"/deps/zlib/*.c; do
		b="$(basename "$f" .c)"
		run_cc "$OUT/obj/lg2_zlib_${b}.o" "$f" -DZ_PREFIX -I"$LG2/deps/zlib"
	done
	for f in "$LG2"/deps/xdiff/*.c; do
		b="$(basename "$f" .c)"
		run_cc "$OUT/obj/lg2_xdiff_${b}.o" "$f" "${LG2_FLAGS[@]}"
	done
	for f in "$LG2"/deps/llhttp/*.c; do
		b="$(basename "$f" .c)"
		run_cc "$OUT/obj/lg2_llhttp_${b}.o" "$f" -I"$LG2/deps/llhttp"
	done
	for f in \
		"$LG2"/src/util/*.c \
		"$LG2"/src/util/allocators/stdalloc.c \
		"$LG2"/src/util/allocators/failalloc.c \
		"$LG2"/src/util/unix/*.c \
		"$LG2"/src/util/hash/collisiondetect.c \
		"$LG2"/src/util/hash/sha1dc/sha1.c \
		"$LG2"/src/util/hash/sha1dc/ubc_check.c \
		"$LG2"/src/util/hash/mbedtls.c
	do
		[[ -f "$f" ]] || continue
		rel="${f#"$LG2/src/util/"}"
		b="${rel//\//_}"
		b="${b%.c}"
		run_cc "$OUT/obj/lg2_util_${b}.o" "$f" "${LG2_FLAGS[@]}"
	done
	for f in \
		"$LG2"/src/libgit2/*.c \
		"$LG2"/src/libgit2/streams/mbedtls.c \
		"$LG2"/src/libgit2/streams/registry.c \
		"$LG2"/src/libgit2/streams/socket.c \
		"$LG2"/src/libgit2/streams/tls.c \
		"$LG2"/src/libgit2/transports/auth.c \
		"$LG2"/src/libgit2/transports/credential.c \
		"$LG2"/src/libgit2/transports/credential_helpers.c \
		"$LG2"/src/libgit2/transports/git.c \
		"$LG2"/src/libgit2/transports/http.c \
		"$LG2"/src/libgit2/transports/httpclient.c \
		"$LG2"/src/libgit2/transports/httpparser.c \
		"$LG2"/src/libgit2/transports/local.c \
		"$LG2"/src/libgit2/transports/smart.c \
		"$LG2"/src/libgit2/transports/smart_pkt.c \
		"$LG2"/src/libgit2/transports/smart_protocol.c \
		"$LG2"/src/libgit2/transports/ssh.c \
		"$LG2"/src/libgit2/transports/ssh_exec.c
	do
		[[ -f "$f" ]] || continue
		rel="${f#"$LG2/src/libgit2/"}"
		b="${rel//\//_}"
		b="${b%.c}"
		run_cc "$OUT/obj/lg2_core_${b}.o" "$f" "${LG2_FLAGS[@]}"
	done
	run_cc "$OUT/obj/lg2_stubs.o" "$VROOT/libgit2_stubs.c"
fi

wait_all

rm -f "$LIB"
"$AR_CMD" rcs "$LIB" "$OUT"/obj/*.o
"$RANLIB_CMD" "$LIB"
printf '%s\n' "$STAMP_KEY" > "$STAMP"
ls -lh "$LIB"
