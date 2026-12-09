#!/bin/bash
# Build static busybox from the upstream git tree for Linux (musl) and Darwin.
#
#   ./build.sh linux-amd64     ELF x86-64, statically linked against musl
#   ./build.sh linux-arm64     ELF aarch64, statically linked against musl
#   ./build.sh darwin-arm64    Mach-O arm64, linked against libSystem
#
# Linux builds use zig as a self-contained musl cross toolchain (no Docker,
# no brew musl-cross). Darwin builds use the host SDK.
#
# Result: dist/<target>/bin/busybox + the usual applet symlink farm.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$ROOT/src"
TARGET="${1:?usage: build.sh TARGET (linux-amd64, linux-arm64, darwin-arm64, darwin-amd64, darwin-arm64-pure, darwin-amd64-pure)}"
# COVERAGE=1 builds an instrumented, unstripped copy in its own build dir and
# leaves dist/ alone, so ./scripts/coverage.sh can measure src/ without the
# release artifacts ever being touched.  See scripts/coverage.sh.
if [[ "${COVERAGE:-0}" == 1 ]]; then
	BUILD="$ROOT/build/${TARGET}-cov"
else
	BUILD="$ROOT/build/$TARGET"
fi
DIST="$ROOT/dist"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

# LLVM binutils. Apple's /usr/bin/ar rejects empty archives (which busybox's
# kbuild creates for directories that only have lib-y), and Apple's ld/nm
# cannot read ELF, so always use the llvm ones.
LLVM_BIN="${LLVM_BIN:-/opt/homebrew/opt/llvm@22/bin}"

mkdir -p "$BUILD" "$DIST"

# rg/fd takeover (RG-FD-TAKEOVER-PLAN.md). The two applets are opt-in in
# upstream defconfig; agent builds want them, so default to on here.
#   WITH_RG_FD=0   build without them (upstream-shaped busybox)
#   WITH_RG_FD=1   ship rg + fd (the default)
WITH_RG_FD="${WITH_RG_FD:-1}"
if [[ "$WITH_RG_FD" == 1 ]]; then
	RG_FD_CONFIG=("CONFIG_RG=y" "CONFIG_FD=y")
else
	RG_FD_CONFIG=("CONFIG_RG=n" "CONFIG_FD=n")
fi

# One-binary LLM developer tools (ONE-BINARY-LLM-PLAN.md).
#   WITH_LLM_TOOLS=0   build without them
#   WITH_LLM_TOOLS=1   ship gron, sd, bat, fzf, scc, jq, yq, ninja, difft, ast-grep/sg, just, mlr
WITH_LLM_TOOLS="${WITH_LLM_TOOLS:-1}"
if [[ "$WITH_LLM_TOOLS" == 1 ]]; then
	LLM_TOOLS_CONFIG=(
		"CONFIG_GRON=y" "CONFIG_SD=y" "CONFIG_BAT=y" "CONFIG_FZF=y" "CONFIG_SCC=y"
		"CONFIG_JQ=y" "CONFIG_YQ=y" "CONFIG_NINJA=y"
		"CONFIG_DIFFT=y" "CONFIG_AST_GREP=y"
		"CONFIG_JUST=y" "CONFIG_MLR=y"
		"CONFIG_CURL=y" "CONFIG_DUCKDB=y"
	)
else
	LLM_TOOLS_CONFIG=(
		"CONFIG_GRON=n" "CONFIG_SD=n" "CONFIG_BAT=n" "CONFIG_FZF=n" "CONFIG_SCC=n"
		"CONFIG_JQ=n" "CONFIG_YQ=n" "CONFIG_NINJA=n"
		"CONFIG_DIFFT=n" "CONFIG_AST_GREP=n"
		"CONFIG_JUST=n" "CONFIG_MLR=n"
		"CONFIG_CURL=n" "CONFIG_DUCKDB=n"
	)
fi

# Lightweight git applet (GIT-APPLET-PLAN.md).
#   WITH_GIT=0   build without libgit2 / CONFIG_GIT
#   WITH_GIT=1   vendor libgit2 1.9.7 and ship CONFIG_GIT + bb.git.* (default)
WITH_GIT="${WITH_GIT:-1}"
export WITH_GIT
if [[ "$WITH_GIT" == 1 ]]; then
	GIT_CONFIG=("CONFIG_GIT=y")
else
	GIT_CONFIG=("CONFIG_GIT=n")
fi

case "$TARGET" in
linux-amd64) ZIGTRIPLE=x86_64-linux-musl ; LD_EMUL=elf_x86_64 ;;
linux-arm64) ZIGTRIPLE=aarch64-linux-musl; LD_EMUL=aarch64linux ;;
# Minimum macOS per arch, so one binary per arch covers every Mac of that arch:
#  * arm64:  11.0 Big Sur - the first release any Apple Silicon Mac ever ran.
#  * x86_64: 10.13 High Sierra - every Intel Mac still in use, plus Rosetta.
# Without this, clang stamps minos with the SDK's own version (here 27.2) and the
# binary refuses to launch on anything older. Override with MACOS_MIN=...
darwin-arm64) ZIGTRIPLE=; LD_EMUL=; DARCH=arm64;  MINV=${MACOS_MIN:-11.0} ;;
darwin-amd64) ZIGTRIPLE=; LD_EMUL=; DARCH=x86_64; MINV=${MACOS_MIN:-10.13} ;;
# "-pure": drop the only applet (nslookup) that needs a second dylib, so the
# result links libSystem and nothing else. As static as a Mach-O can get.
darwin-arm64-pure) ZIGTRIPLE=; LD_EMUL=; DARCH=arm64;  MINV=${MACOS_MIN:-11.0};  PURE=1 ;;
darwin-amd64-pure) ZIGTRIPLE=; LD_EMUL=; DARCH=x86_64; MINV=${MACOS_MIN:-10.13}; PURE=1 ;;
*) echo "unknown target: $TARGET" >&2; exit 1 ;;
esac

if [[ -n "$ZIGTRIPLE" ]]; then
	# -------------------------------------------------------------- Linux/musl
	TOOLCHAIN=(
		CC="zig cc -target $ZIGTRIPLE"
		AR="$LLVM_BIN/llvm-ar"
		LD="zig ld.lld -m $LD_EMUL"
		NM="$LLVM_BIN/llvm-nm"
		STRIP="$LLVM_BIN/llvm-strip"
		OBJCOPY="zig objcopy"
		RANLIB="$LLVM_BIN/llvm-ranlib"
	)
	EXTRA_CONFIG=(
		# 64 KB instead of the default 4 KB: a 16 MB read over a VirtioFS bind
		# mount is 256 FUSE round trips instead of 4096.
		"CONFIG_FEATURE_COPYBUF_KB=64"
		"CONFIG_STATIC=y"        # -static: real static ELF against musl
		"CONFIG_STATIC_LIBGCC=n" # no libgcc.a with clang/zig
		# GNU long options for applets that only parse short ones, so the
		# same command line works in both the Linux and the Darwin binary.
		# ash resolves a command to *this* binary and runs APPLET_NOFORK
		# applets in-process (patches/0055).  STANDALONE stays off: it is what
		# would shadow PATH tools (rg, fd, jq), and NOFORK does not need it.
		"CONFIG_FEATURE_SH_NOFORK=y"
		"CONFIG_FEATURE_SH_STANDALONE=n"
		"CONFIG_FEATURE_PREFER_APPLETS=n"
		"CONFIG_FEATURE_GNU_LONG_OPTS=y"
		# agent-facing table formatter (new applet, patch 0004)
		"CONFIG_COLUMN=y"
		# agent-facing applets (patch 0006): bounded reads, readiness
		"CONFIG_PEEK=y"
		"CONFIG_REPLACE=y"
		"CONFIG_RUN=y"
		"CONFIG_LOG=y"
		"CONFIG_DOCTOR=y"
		"CONFIG_WHY=y"
		"CONFIG_WAITFOR=y"
		"CONFIG_JSON=y"
		"CONFIG_PATCHCHECK=y"
		"CONFIG_BENCH=y"
		# generic readable-compression filter (patch 0014)
		"CONFIG_BRIEF=y"
		"CONFIG_SNAPSHOT=y"
		"CONFIG_MARK=y"
		"CONFIG_OUTLINE=y"
		"CONFIG_PATCHAPPLY=y"
		"CONFIG_CHECKTBL=y"
		"CONFIG_FILES=y"
		"CONFIG_CHECKPOINT=y"
		"CONFIG_PLAN=y"
		"CONFIG_FILE=y"
		"CONFIG_SEARCH=y"
		"CONFIG_CSV=y"
		"CONFIG_DIFFSTAT=y"
		"CONFIG_WRITEFILE=y"
		"CONFIG_ZIP=y"
		"CONFIG_HTTP=y"
		"CONFIG_PORTS=y"
		"CONFIG_TOML=y"
		"CONFIG_DOTENV=y"
		"CONFIG_CODEC=y"
		"CONFIG_SEMVER=y"
		"CONFIG_LUA=y"
		"CONFIG_SQLITE=y"
		"CONFIG_ZSTD=y"
		"CONFIG_UNZSTD=y"
		"CONFIG_ZSTDCAT=y"
		"CONFIG_JOB=y"
		"CONFIG_AST=y"
		"CONFIG_INDEX=y"
		"CONFIG_YAML=y"
		"CONFIG_CERT=y"
		"CONFIG_XML=y"
		"CONFIG_FSWATCH=y"
		"CONFIG_CODESTAT=y"
		"CONFIG_PROCINFO=y"
		# rg/fd applets (RG-FD-TAKEOVER-PLAN.md), off with WITH_RG_FD=0
		"${RG_FD_CONFIG[@]}"
		"${LLM_TOOLS_CONFIG[@]}"
		"${GIT_CONFIG[@]}"
		# ar: upstream says "needs to be improved"; its long-name archives
		# are unreadable by BSD/GNU ar, so it is deliberately off (see docs).
		"CONFIG_AR=n"
		"CONFIG_FEATURE_AR_CREATE=n"
		"CONFIG_FEATURE_AR_LONG_FILENAMES=n"
		# Unified Mbed TLS 3.6 replaces legacy unverified networking/tls*.c (~3,700 LOC retired)
		"CONFIG_TLS=n"
		"CONFIG_FEATURE_WGET_OPENSSL=n"
		"CONFIG_SSL_CLIENT=y"
		"CONFIG_SSL_SERVER=y"
		# Security hardening: disable nc -e PROG backdoor and enable path-traversal stripping in cpio/rpm/ar/dpkg
		"CONFIG_NC_EXEC=n"
		"CONFIG_FEATURE_PATH_TRAVERSAL_PROTECTION=y"
		"CONFIG_UNCOMPRESS=y"
		"CONFIG_UNLZOP=y"
		"CONFIG_LZOPCAT=y"
		# tc.c still uses the CBQ qdisc API, removed from Linux kernel headers
		# (sched_cbq was deleted in Linux 6.x), so it cannot compile here.
		"CONFIG_TC=n"
	)
else
	# ------------------------------------------------------------------ Darwin
	TOOLCHAIN=(
		CC="cc -arch $DARCH -mmacosx-version-min=$MINV"
		AR="$LLVM_BIN/llvm-ar"
		NM="$LLVM_BIN/llvm-nm"
		STRIP="$LLVM_BIN/llvm-strip"
		OBJCOPY="zig objcopy"
		RANLIB="$LLVM_BIN/llvm-ranlib"
	)
	# Apple ships no static libSystem, so -static cannot work. The binary is a
	# plain Mach-O: our objects are self-contained, but libc comes from the OS.
	EXTRA_CONFIG=(
		"CONFIG_FEATURE_COPYBUF_KB=64"
		"CONFIG_STATIC=n"
		"CONFIG_STATIC_LIBGCC=n"
		"CONFIG_PIE=n"
		# Same long-option support as the Linux builds: one command line,
		# identical behaviour on both platforms.
		# ash resolves a command to *this* binary and runs APPLET_NOFORK
		# applets in-process (patches/0055).  STANDALONE stays off: it is what
		# would shadow PATH tools (rg, fd, jq), and NOFORK does not need it.
		"CONFIG_FEATURE_SH_NOFORK=y"
		"CONFIG_FEATURE_SH_STANDALONE=n"
		"CONFIG_FEATURE_PREFER_APPLETS=n"
		"CONFIG_FEATURE_GNU_LONG_OPTS=y"
		# agent-facing table formatter (new applet, patch 0004)
		"CONFIG_COLUMN=y"
		# agent-facing applets (patch 0006): bounded reads, readiness
		"CONFIG_PEEK=y"
		"CONFIG_REPLACE=y"
		"CONFIG_RUN=y"
		"CONFIG_LOG=y"
		"CONFIG_DOCTOR=y"
		"CONFIG_WHY=y"
		"CONFIG_WAITFOR=y"
		"CONFIG_JSON=y"
		"CONFIG_PATCHCHECK=y"
		"CONFIG_BENCH=y"
		# generic readable-compression filter (patch 0014)
		"CONFIG_BRIEF=y"
		"CONFIG_SNAPSHOT=y"
		"CONFIG_MARK=y"
		"CONFIG_OUTLINE=y"
		"CONFIG_PATCHAPPLY=y"
		"CONFIG_CHECKTBL=y"
		"CONFIG_FILES=y"
		"CONFIG_CHECKPOINT=y"
		"CONFIG_PLAN=y"
		"CONFIG_FILE=y"
		"CONFIG_SEARCH=y"
		"CONFIG_CSV=y"
		"CONFIG_DIFFSTAT=y"
		"CONFIG_WRITEFILE=y"
		"CONFIG_ZIP=y"
		"CONFIG_HTTP=y"
		"CONFIG_PORTS=y"
		"CONFIG_TOML=y"
		"CONFIG_DOTENV=y"
		"CONFIG_CODEC=y"
		"CONFIG_SEMVER=y"
		"CONFIG_LUA=y"
		"CONFIG_SQLITE=y"
		"CONFIG_ZSTD=y"
		"CONFIG_UNZSTD=y"
		"CONFIG_ZSTDCAT=y"
		"CONFIG_JOB=y"
		"CONFIG_AST=y"
		"CONFIG_INDEX=y"
		"CONFIG_YAML=y"
		"CONFIG_CERT=y"
		"CONFIG_XML=y"
		"CONFIG_FSWATCH=y"
		"CONFIG_CODESTAT=y"
		"CONFIG_PROCINFO=y"
		# rg/fd applets (RG-FD-TAKEOVER-PLAN.md), off with WITH_RG_FD=0
		"${RG_FD_CONFIG[@]}"
		"${LLM_TOOLS_CONFIG[@]}"
		"${GIT_CONFIG[@]}"
		# ar: upstream says "needs to be improved"; its long-name archives
		# are unreadable by BSD/GNU ar, so it is deliberately off (see docs).
		"CONFIG_AR=n"
		"CONFIG_FEATURE_AR_CREATE=n"
		"CONFIG_FEATURE_AR_LONG_FILENAMES=n"
		# Unified Mbed TLS 3.6 replaces legacy unverified networking/tls*.c (~3,700 LOC retired)
		"CONFIG_TLS=n"
		"CONFIG_FEATURE_WGET_OPENSSL=n"
		"CONFIG_SSL_CLIENT=y"
		"CONFIG_SSL_SERVER=y"
		# Security hardening: disable nc -e PROG backdoor and enable path-traversal stripping in cpio/rpm/ar/dpkg
		"CONFIG_NC_EXEC=n"
		"CONFIG_FEATURE_PATH_TRAVERSAL_PROTECTION=y"
		"CONFIG_UNCOMPRESS=y"
		"CONFIG_UNLZOP=y"
		"CONFIG_LZOPCAT=y"
		# Applets ported to macOS in patch 0004.  They must be listed here,
		# not just edited into build/<target>/.config: build-all.sh wipes the
		# build dirs, so anything set only in a .config is lost on a clean
		# release build.  Each of these is pruned out of darwin-off.txt.
		"CONFIG_TOP=y"
		"CONFIG_MPSTAT=y"
		"CONFIG_MOUNT=y"
		"CONFIG_UMOUNT=y"
		"CONFIG_IFCONFIG=y"
		"CONFIG_ROUTE=y"
		"CONFIG_FDISK=y"
		"CONFIG_IOSTAT=y"
		"CONFIG_LSBLK=y"
		"CONFIG_IP=y"
		# Only -l (listing) is supported on Darwin: writing needs BLKRRPART and
		# the DOS/GPT writers, whose ioctls do not exist here.
		"CONFIG_FEATURE_FDISK_WRITABLE=n"
		"CONFIG_FEATURE_FDISK_ADVANCED=n"
		# top's per-CPU and percentage columns are separate symbols that
		# default to n once TOP was ever disabled; without them top prints
		# no CPU line and no %CPU column.
		"CONFIG_FEATURE_TOP_INTERACTIVE=y"
		"CONFIG_FEATURE_TOP_CPU_USAGE_PERCENTAGE=y"
		"CONFIG_FEATURE_TOP_CPU_GLOBAL_PERCENTS=y"
		"CONFIG_FEATURE_TOP_DECIMALS=y"
	)
	if [[ "${PURE:-0}" == 1 ]]; then
		# nslookup is the only applet needing libresolv; without it the binary
		# depends on libSystem.B.dylib alone.
		EXTRA_CONFIG+=("CONFIG_NSLOOKUP=n")
		# iostat needs IOKit, which would add a second dylib
		EXTRA_CONFIG+=("CONFIG_IOSTAT=n"
		"CONFIG_LSBLK=n")
		EXTRA_LDLIBS_BASE=""
	else
		# No frameworks on the link line.  IOKit and CoreFoundation are dlopen()ed
		# by iostat/lsblk on first use (libbb/darwin_lazy.c) and nslookup uses its
		# in-tree resolver, so an unqualified launch links libSystem alone: 4 dylibs
		# and 386 dyld initializers drop to 1 and 5, worth ~1.0-1.3 ms per command.
		EXTRA_LDLIBS_BASE=""
	fi
fi

# Build embedded pure-C vendor libraries (Lua 5.4, SQLite 3, zstd, PCRE2, libyaml, Mbed TLS 3.6, tree-sitter)
# unless NO_VENDOR=1 or vendor/ sources are absent.
EXTRA_CFLAGS_VAL=""
EXTRA_LDFLAGS_VAL=""
EXTRA_LDLIBS_VAL="${EXTRA_LDLIBS_BASE:-}"
if [[ -z "$ZIGTRIPLE" ]] && [[ "${COVERAGE:-0}" != 1 ]]; then
	# Mach-O dead stripping reclaims unused vendor archive code (equivalent to Linux --gc-sections).
	# Skipped for coverage builds: dead stripping also drops the __LLVM_COV / __llvm_covmap
	# sections and every function nothing calls, which is exactly what we want measured.
	EXTRA_LDFLAGS_VAL="-Wl,-dead_strip"
fi
if [[ "${NO_VENDOR:-0}" != 1 ]] && [[ -d "$ROOT/vendor/lua" ]]; then
	if [[ -n "$ZIGTRIPLE" ]]; then
		VENDOR_CC="zig cc -target $ZIGTRIPLE"
	else
		VENDOR_CC="cc -arch $DARCH -mmacosx-version-min=$MINV"
	fi
	"$ROOT/vendor/build-vendor.sh" "$BUILD" "$VENDOR_CC" "$LLVM_BIN/llvm-ar" "$LLVM_BIN/llvm-ranlib"
	EXTRA_CFLAGS_VAL="-DBB_VENDOR_LUA -DBB_VENDOR_SQLITE -DBB_VENDOR_ZSTD -DBB_VENDOR_PCRE2 -DBB_VENDOR_TREESITTER -I$ROOT/vendor/lua -I$ROOT/vendor/sqlite -I$ROOT/vendor/zstd/lib -I$ROOT/vendor/pcre2/src -I$ROOT/vendor/treesitter/runtime/include"
	if [[ -d "$ROOT/vendor/libyaml/include" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_YAML -I$ROOT/vendor/libyaml/include"
	fi
	if [[ -d "$ROOT/vendor/mbedtls/include" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_MBEDTLS -I$ROOT/vendor/mbedtls/include"
		if [[ "${WITH_EMBEDDED_CA:-0}" == 1 ]] && [[ -f "$ROOT/vendor/cacert_zstd.h" ]]; then
			EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_EMBEDDED_CA -I$ROOT/vendor"
		fi
	fi
	if [[ -f "$ROOT/vendor/jq/jq.h" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_JQ -I$ROOT/vendor/jq"
	fi
	if [[ -f "$ROOT/vendor/samurai/samu.c" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_SAMURAI"
	fi
	if [[ "${TS_GRAMMARS:-full}" == "core" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_TS_CORE_ONLY"
	fi
	if [[ "$WITH_GIT" == 1 ]] && [[ -f "$ROOT/vendor/libgit2/include/git2.h" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_LIBGIT2 -I$ROOT/vendor/libgit2/include"
	fi
	EXTRA_LDLIBS_VAL="${EXTRA_LDLIBS_VAL:+$EXTRA_LDLIBS_VAL }-L$BUILD/vendor -lbb_vendor"
fi
if [[ "${COVERAGE:-0}" == 1 ]]; then
	# LLVM source-based coverage (clang instrumented, llvm-cov read).  -O0 keeps line
	# attribution honest and -g keeps the file/line tables.  vendor/ is deliberately
	# left uninstrumented: build-vendor.sh never sees these flags, so the profile
	# measures src/ only and the link stays fast.
	EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -fprofile-instr-generate -fcoverage-mapping -O0 -g"
	EXTRA_LDFLAGS_VAL="$EXTRA_LDFLAGS_VAL -fprofile-instr-generate"
	# ash and hush exit via _exit(), which skips the profile runtime's atexit
	# writer - without this object the shell suites report 0% for shell/*.c.  See
	# the comment in scripts/coverage-exit-hook.c.
	if [[ -n "$ZIGTRIPLE" ]]; then
		HOOK_CC="zig cc -target $ZIGTRIPLE"
	else
		HOOK_CC="cc -arch $DARCH -mmacosx-version-min=$MINV"
	fi
	COV_HOOK_OBJ="$BUILD/coverage-exit-hook.o"
	# shellcheck disable=SC2086
	$HOOK_CC -fprofile-instr-generate -fcoverage-mapping -O0 -g -c \
		"$ROOT/scripts/coverage-exit-hook.c" -o "$COV_HOOK_OBJ"
	EXTRA_LDLIBS_VAL="${EXTRA_LDLIBS_VAL:+$EXTRA_LDLIBS_VAL }$COV_HOOK_OBJ"
elif [[ -n "${ZIGTRIPLE:-}" ]]; then
	# Linux, latency-first: same reasoning as Darwin below.  -O2 plus the
	# remaining pessimisations removed (src/Makefile.flags keys off LATENCY_BUILD,
	# passed to make further down); LINUX_CPU lets a dedicated Apple Silicon VM
	# build tune for its own core without affecting the portable default.
	EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -O2"
	if [[ -n "${LINUX_CPU:-}" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -mcpu=${LINUX_CPU}"
	fi
	# dead sections out of the vendor archive and unused applet paths
	EXTRA_LDFLAGS_VAL="$EXTRA_LDFLAGS_VAL -Wl,--gc-sections"
elif [[ -n "${DARCH:-}" ]]; then
	# Darwin, latency-first: -O2 and Apple Silicon instruction selection instead of
	# the size-tuned defaults.  src/Makefile.flags skips -Oz and the companion
	# pessimisations (-finline-limit=0, -fno-builtin-*, -falign-*=1) whenever the
	# target is macOS, because a tool that starts in 4 ms is not fighting for
	# initramfs space.  Never applied when COVERAGE=1 (rule 5).
	if [[ "$DARCH" == arm64 ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -O2 -mcpu=apple-m1"
	else
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -O2"
	fi
fi
EXTRA_CONFIG+=("CONFIG_EXTRA_CFLAGS=\"$EXTRA_CFLAGS_VAL\"")
EXTRA_CONFIG+=("CONFIG_EXTRA_LDFLAGS=\"$EXTRA_LDFLAGS_VAL\"")
EXTRA_CONFIG+=("CONFIG_EXTRA_LDLIBS=\"$EXTRA_LDLIBS_VAL\"")

echo "==> [$TARGET] configuring"
if [[ ! -f "$BUILD/.config" ]]; then
	make -C "$SRC" O="$BUILD" defconfig </dev/null >/dev/null 2>&1
fi

# set a config symbol, handling kconfig's "disabled == comment" spelling
set_cfg() {
	local k="$1" v="$2"
	if grep -qE "^(# )?${k}(=| is not set)" "$BUILD/.config"; then
		if [[ "$v" == n ]]; then
			sed -i '' -e "s|^${k}=.*|# ${k} is not set|" -e "s|^# ${k} is not set|# ${k} is not set|" "$BUILD/.config"
		else
			sed -i '' -e "s|^# ${k} is not set|${k}=${v}|" -e "s|^${k}=.*|${k}=${v}|" "$BUILD/.config"
		fi
	else
		# symbol absent from this .config: kconfig will prompt for it unless we
		# write a value (quoted for string symbols) before oldconfig runs
		if [[ "$v" == n ]]; then
			echo "# ${k} is not set" >> "$BUILD/.config"
		else
			echo "${k}=${v}" >> "$BUILD/.config"
		fi
	fi
}

for kv in "${EXTRA_CONFIG[@]}"; do
	set_cfg "${kv%%=*}" "${kv#*=}"
done

if [[ "$TARGET" == darwin-* ]]; then
	# Linux-kernel-only applets cannot build against the Darwin SDK
	"$ROOT/prune/apply-off.sh" "$BUILD" "$ROOT/prune/darwin-off.txt" >/dev/null
else
	make -C "$SRC" O="$BUILD" oldconfig </dev/null >/dev/null 2>&1 || true
fi

# kconfig re-derives CONFIG_FEATURE_DEFAULT_PASSWD_ALGO during every oldconfig
# (including the one prune/apply-off.sh runs for darwin), so write it last, after
# both branches: an empty value silently made mkpasswd default to md5, not des.
for kv in "CONFIG_FEATURE_DEFAULT_PASSWD_ALGO=\"des\""; do
	set_cfg "${kv%%=*}" "${kv#*=}"
done

echo "==> [$TARGET] building (-j$JOBS)"
# LATENCY_BUILD=1 tells src/Makefile.flags to skip the size tuning.  Never for a
# coverage build: those must stay -O0 -g with no codegen flags (hard rule 5).
LATENCY_ENV=()
if [[ "${COVERAGE:-0}" != 1 ]]; then
	LATENCY_ENV=(LATENCY_BUILD=1)
fi
make -C "$SRC" O="$BUILD" -j"$JOBS" "${TOOLCHAIN[@]}" ${LATENCY_ENV[@]+"${LATENCY_ENV[@]}"} 2>&1 \
	| grep -vE '^zig: warning|^clang: warning|warning:|note:|^ *[0-9]+ \||^ *\||^ *\^|^ +[0-9]+ \| ' || true

BB="$BUILD/busybox"
[[ -x "$BB" ]] || { echo "!! build produced no binary; see errors above" >&2; exit 1; }

if [[ "${COVERAGE:-0}" == 1 ]]; then
	# Install the UNSTRIPPED binary: `make install` strips busybox, which throws away
	# the Mach-O __LLVM_COV / __llvm_covmap sections llvm-cov reads, and it would
	# also overwrite dist/.  Build the applet symlink farm by hand instead.
	COVBIN="$BUILD/bin"
	rm -rf "$COVBIN"
	mkdir -p "$COVBIN"
	cp "$BUILD/busybox_unstripped" "$COVBIN/busybox"
	"$COVBIN/busybox" --list | while IFS= read -r a; do
		[[ -n "$a" ]] && ln -sf busybox "$COVBIN/$a"
	done
	echo "==> [$TARGET] coverage build ready: $COVBIN/busybox (unstripped, instrumented)"
else
echo "==> [$TARGET] installing to dist/$TARGET"
rm -rf "${DIST:?}/$TARGET"
make -C "$SRC" O="$BUILD" "${TOOLCHAIN[@]}" CONFIG_PREFIX="$DIST/$TARGET" install >/dev/null

echo "==> [$TARGET] done: $DIST/$TARGET/bin/busybox"
fi
