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
TARGET="${1:?usage: build.sh TARGET (linux-amd64[-musl|-musl-dyn|-glibc|-gnu], linux-arm64[-musl|-musl-dyn|-glibc|-gnu], freebsd-arm64, freebsd-amd64, windows-amd64, windows-arm64, darwin-arm64[-pure], darwin-amd64[-pure])}"
# COVERAGE=1 builds an instrumented, unstripped copy in its own build dir and
# leaves dist/ alone, so ./scripts/coverage.sh can measure src/ without the
# release artifacts ever being touched.  See scripts/coverage.sh.
# SANITIZE=1 builds with AddressSanitizer + UndefinedBehaviorSanitizer in its own
# build dir and leaves dist/ alone. It is the only way to catch an out-of-bounds
# read that does not happen to crash: run tests/ssh-hostile.sh and the applet
# suites against it. vendor/ is left uninstrumented (build-vendor.sh never sees
# these flags), which is what keeps the link fast and still instruments all of
# src/ -- including every parser that touches attacker-controlled bytes.
if [[ "${COVERAGE:-0}" == 1 ]]; then
	BUILD="$ROOT/build/${TARGET}-cov"
elif [[ "${SANITIZE:-0}" == 1 ]]; then
	BUILD="$ROOT/build/${TARGET}-san"
	# Instrument the vendored libraries too (mbedtls included): without this a
	# memory error inside the crypto the ssh client drives would be invisible
	# to SANITIZE=1. This must be exported BEFORE the vendor build runs (it is
	# invoked further down, earlier than the CFLAGS block). VENDOR_OPT and
	# VENDOR_SAN are consumed by build-vendor.sh's compile line; VENDOR_EXTRA
	# it resets itself, which is why this is a separate knob.
	export VENDOR_OPT="-O1 -g"
	export VENDOR_SAN="-fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all"
else
	BUILD="$ROOT/build/$TARGET"
fi
# Isolation for a verification build: BUILD_DIR/DIST_DIR keep a second build out of
# another session's objtree and out of the shipped artifacts. Both default to the
# documented paths, so a plain ./build.sh <target> behaves exactly as before.
if [[ -n "${BUILD_DIR:-}" ]]; then BUILD="$BUILD_DIR"; fi
DIST="${DIST_DIR:-$ROOT/dist}"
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
# TS_LAZY controls whether the tree-sitter grammars live in ../lib/libbb_grammars.{dylib,so,dll}
# (loaded on first use: ~7-8 MB binary) or are linked into the single executable (TS_LAZY=0).
# All targets default to TS_LAZY=1: Darwin/FreeBSD/dynamic Linux use dlopen(), Windows uses
# LoadLibraryA(), and static musl Linux uses an in-process ELF64 loader over a 0-DT_NEEDED .so
# so static Linux binaries keep 0 NEEDED and FROM scratch compatibility.
TS_LAZY_USER="${TS_LAZY:-}"
# TS_GRAMMARS selects which grammars are built. Measured on linux-arm64: all 53 grammars
# are 62.6 MB of objects (52.9 MB of the linked text), the 14 core ones are 14.1 MB.
#   core              14 base languages (c cpp python javascript typescript tsx go rust
#                     bash java json yaml html css)
#   full              all 53
#   c,rust,go,sql     an explicit list, names as in vendor/treesitter/grammars/
TS_GRAMMARS="${TS_GRAMMARS:-core}"
export TS_GRAMMARS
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
		"CONFIG_BD=y" "CONFIG_PREK=y" "CONFIG_SHELLCHECK=y" "CONFIG_GH=y"
	)
else
	LLM_TOOLS_CONFIG=(
		"CONFIG_GRON=n" "CONFIG_SD=n" "CONFIG_BAT=n" "CONFIG_FZF=n" "CONFIG_SCC=n"
		"CONFIG_JQ=n" "CONFIG_YQ=n" "CONFIG_NINJA=n"
		"CONFIG_DIFFT=n" "CONFIG_AST_GREP=n"
		"CONFIG_JUST=n" "CONFIG_MLR=n"
		"CONFIG_CURL=n" "CONFIG_DUCKDB=n"
		"CONFIG_BD=n" "CONFIG_PREK=n" "CONFIG_SHELLCHECK=n" "CONFIG_GH=n"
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

# Network tooling: proxy (TCP relay with logging) and sniff (packet capture).
#   WITH_NET_TOOLS=0   build without them
#   WITH_NET_TOOLS=1   ship `proxy` and `sniff` (default)
WITH_NET_TOOLS="${WITH_NET_TOOLS:-1}"
if [[ "$WITH_NET_TOOLS" == 1 ]]; then
	NET_TOOLS_CONFIG=("CONFIG_PROXY=y" "CONFIG_SNIFF=y" "CONFIG_DNSQ=y" "CONFIG_SNTP=y"
		"CONFIG_IPERF=y" "CONFIG_NDP=y" "CONFIG_MDNS=y"
		"CONFIG_SS=y" "CONFIG_NSTAT=y" "CONFIG_ETHTOOL=y"
		"CONFIG_FWSTAT=y" "CONFIG_NETMAP=y"
		"CONFIG_CTRAUDIT=y" "CONFIG_CGSTAT=y" "CONFIG_ELFINFO=y"
		"CONFIG_SECSCAN=y" "CONFIG_GRPC=y" "CONFIG_K8SPROBE=y"
		"CONFIG_IMDS=y" "CONFIG_OCI=y" "CONFIG_WS=y" "CONFIG_STRACE=y"
		"CONFIG_NETADDR=y" "CONFIG_NETCHECK=y" "CONFIG_DHCPPROBE=y" "CONFIG_STUN=y" "CONFIG_MCAST=y" "CONFIG_TUNFIX=y" "CONFIG_NETDIAG=y"
		"CONFIG_BUS=y" "CONFIG_SERIAL=y" "CONFIG_KEVENT=y" "CONFIG_IPC=y" "CONFIG_TUN=y" "CONFIG_BB_SYSCTL=y")
else
	NET_TOOLS_CONFIG=("CONFIG_PROXY=n" "CONFIG_SNIFF=n" "CONFIG_DNSQ=n" "CONFIG_SNTP=n"
		"CONFIG_IPERF=n" "CONFIG_NDP=n" "CONFIG_MDNS=n"
		"CONFIG_SS=n" "CONFIG_NSTAT=n" "CONFIG_ETHTOOL=n"
		"CONFIG_FWSTAT=n" "CONFIG_NETMAP=n"
		"CONFIG_CTRAUDIT=n" "CONFIG_CGSTAT=n" "CONFIG_ELFINFO=n"
		"CONFIG_SECSCAN=n" "CONFIG_GRPC=n" "CONFIG_K8SPROBE=n"
		"CONFIG_IMDS=n" "CONFIG_OCI=n" "CONFIG_WS=n" "CONFIG_STRACE=n"
		"CONFIG_NETADDR=n" "CONFIG_NETCHECK=n" "CONFIG_DHCPPROBE=n" "CONFIG_STUN=n" "CONFIG_MCAST=n" "CONFIG_TUNFIX=n" "CONFIG_NETDIAG=n")
fi

# Incident-response and path-diagnosis tooling (docs/discoveries/
# the-missing-network-tools-are-mostly-unbuilt-not-unwritten.md).
#   traceroute: BSD-lineage raw-socket code, portable -- built everywhere.
#   arping/arp/ether-wake: AF_PACKET or /proc/net/arp, Linux-only
#   (see the same doc for the darwin BPF equivalents).
WITH_IR_TOOLS="${WITH_IR_TOOLS:-1}"
if [[ "$WITH_IR_TOOLS" == 1 ]]; then
	case "$TARGET" in
	linux-*) IR_LINUX=y ;;
	*) IR_LINUX=n ;;
	esac
	IR_TOOLS_CONFIG=(
		"CONFIG_TRACEROUTE=y"
		"CONFIG_TRACEROUTE6=y"
		"CONFIG_FEATURE_TRACEROUTE_VERBOSE=y"
		"CONFIG_FEATURE_TRACEROUTE_USE_ICMP=y"
		"CONFIG_ARPING=y"
		"CONFIG_ARP=y"
		"CONFIG_ETHER_WAKE=y"
		"CONFIG_CONNTRACK=y"
	)
else
	IR_TOOLS_CONFIG=("CONFIG_TRACEROUTE=n" "CONFIG_TRACEROUTE6=n"
		"CONFIG_ARPING=n" "CONFIG_ARP=n" "CONFIG_ETHER_WAKE=n" "CONFIG_CONNTRACK=n")
fi

# Minimal SSH-2 client (src/networking/ssh.c).
#   WITH_SSH=0   build without it
#   WITH_SSH=1   ship `ssh`: curve25519-sha256, chacha20-poly1305@openssh.com,
#                ecdsa-sha2-nistp256 host keys and publickey auth, one session
#                with exec, stdin forwarding and exit status (default)
WITH_SSH="${WITH_SSH:-1}"
if [[ "$WITH_SSH" == 1 ]]; then
	SSH_CONFIG=("CONFIG_SSH=y" "CONFIG_SSHD=y")
else
	SSH_CONFIG=("CONFIG_SSH=n")
fi

GLIBC_MIN="${GLIBC_MIN:-2.28}"
IS_STATIC=0
LIBC_KIND=
case "$TARGET" in
linux-amd64|linux-amd64-musl)       ZIGTRIPLE=x86_64-linux-musl ; LD_EMUL=elf_x86_64 ; IS_STATIC=1 ; LIBC_KIND=musl ;;
linux-arm64|linux-arm64-musl)       ZIGTRIPLE=aarch64-linux-musl; LD_EMUL=aarch64linux; IS_STATIC=1 ; LIBC_KIND=musl ;;
linux-amd64-musl-dyn)               ZIGTRIPLE=x86_64-linux-musl ; LD_EMUL=elf_x86_64 ; IS_STATIC=0 ; LIBC_KIND=musl ;;
linux-arm64-musl-dyn)               ZIGTRIPLE=aarch64-linux-musl; LD_EMUL=aarch64linux; IS_STATIC=0 ; LIBC_KIND=musl ;;
linux-amd64-glibc|linux-amd64-gnu)  ZIGTRIPLE="x86_64-linux-gnu.${GLIBC_MIN}" ; LD_EMUL=elf_x86_64 ; IS_STATIC=0 ; LIBC_KIND=glibc ;;
linux-arm64-glibc|linux-arm64-gnu)  ZIGTRIPLE="aarch64-linux-gnu.${GLIBC_MIN}"; LD_EMUL=aarch64linux; IS_STATIC=0 ; LIBC_KIND=glibc ;;
freebsd-arm64)                      ZIGTRIPLE=aarch64-freebsd; LD_EMUL=aarch64elf_fbsd; IS_STATIC=0 ; LIBC_KIND=freebsd ;;
freebsd-amd64)                      ZIGTRIPLE=x86_64-freebsd ; LD_EMUL=elf_x86_64_fbsd; IS_STATIC=0 ; LIBC_KIND=freebsd ;;
windows-amd64)                      ZIGTRIPLE=x86_64-windows-gnu ; LD_EMUL= ; IS_STATIC=1 ; LIBC_KIND=mingw ;;
windows-arm64)                      ZIGTRIPLE=aarch64-windows-gnu; LD_EMUL= ; IS_STATIC=1 ; LIBC_KIND=mingw ;;
# Minimum macOS per arch, so one binary per arch covers every Mac of that arch:
#  * arm64:  11.0 Big Sur - the first release any Apple Silicon Mac ever ran.
#  * x86_64: 10.13 High Sierra - every Intel Mac still in use, plus Rosetta.
# Without this, clang stamps minos with the SDK's own version (here 27.2) and the
# binary refuses to launch on anything older. Override with MACOS_MIN=...
darwin-arm64) ZIGTRIPLE=; LD_EMUL=; DARCH=arm64;  MINV=${MACOS_MIN:-11.0}; LIBC_KIND=darwin ;;
darwin-amd64) ZIGTRIPLE=; LD_EMUL=; DARCH=x86_64; MINV=${MACOS_MIN:-10.13}; LIBC_KIND=darwin ;;
# "-pure": drop the only applet (nslookup) that needs a second dylib, so the
# result links libSystem and nothing else. As static as a Mach-O can get.
darwin-arm64-pure) ZIGTRIPLE=; LD_EMUL=; DARCH=arm64;  MINV=${MACOS_MIN:-11.0};  PURE=1; LIBC_KIND=darwin ;;
darwin-amd64-pure) ZIGTRIPLE=; LD_EMUL=; DARCH=x86_64; MINV=${MACOS_MIN:-10.13}; PURE=1; LIBC_KIND=darwin ;;
*) echo "unknown target: $TARGET" >&2; exit 1 ;;
esac

if [[ -n "$TS_LAZY_USER" ]]; then
	TS_LAZY="$TS_LAZY_USER"
else
	TS_LAZY=1
fi
TS_STATIC_ELF=0
if [[ "$TARGET" == linux-* && "$IS_STATIC" == 1 && "$TS_LAZY" == 1 ]]; then
	TS_STATIC_ELF=1
fi
export TS_LAZY TS_STATIC_ELF

if [[ "$TARGET" == linux-* ]]; then
	# -------------------------------------------------------------- Linux/musl
	if [[ "$LIBC_KIND" == musl && "$IS_STATIC" == 0 ]]; then
		# zig cc defaults to static non-PIE on *-linux-musl; pass -dynamic -fPIC on CC
		# (not LDFLAGS, since kbuild passes LDFLAGS to `ld.lld -r` for built-in.o)
		# so the final binary links dynamically against libc.so + ld-musl-*.so.1
		# with GOT-relative external symbols (environ) and working dlopen() (TS_LAZY=1).
		LINUX_CC="zig cc -target $ZIGTRIPLE -dynamic -fPIC"
	else
		LINUX_CC="zig cc -target $ZIGTRIPLE"
	fi
	TOOLCHAIN=(
		CC="$LINUX_CC"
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
		"CONFIG_STATIC=$([[ "$IS_STATIC" == 1 ]] && echo y || echo n)"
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
		"CONFIG_BOX=y"
		# offensive posture engine (patch 0153): privesc, config abuse, exposure
		"CONFIG_REDTEAM=y"
		# defensive mirror of redteam (patch 0157)
		"CONFIG_BLUETEAM=y"
		# cross-platform profiler (patch 0159+)
		"CONFIG_PROF=y"
		"CONFIG_FEATURE_PROF_GPU=y"
		"CONFIG_FEATURE_PROF_SVG=y"
		# Bluetooth controller, pairing store and HCI traffic (patch 0184)
		"CONFIG_BT=y"
		# rg/fd applets (RG-FD-TAKEOVER-PLAN.md), off with WITH_RG_FD=0
		"${RG_FD_CONFIG[@]}"
		"${LLM_TOOLS_CONFIG[@]}"
		"${GIT_CONFIG[@]}"
		"${SSH_CONFIG[@]}"
		"${NET_TOOLS_CONFIG[@]}"
		"${IR_TOOLS_CONFIG[@]}"
		# ar: upstream says "needs to be improved"; its long-name archives
		# are unreadable by BSD/GNU ar, so it is deliberately off (see docs).
		"CONFIG_AR=n"
		"CONFIG_FEATURE_AR_CREATE=n"
		"CONFIG_FEATURE_AR_LONG_FILENAMES=n"
		# Unified Mbed TLS 3.6 replaces legacy unverified networking/tls*.c (~3,700 LOC retired)
		# The legacy in-tree TLS stack (networking/tls*.c) was deleted in patch 0156:
		# Mbed TLS is the only TLS implementation, so there is no CONFIG_TLS to set.
		"CONFIG_FEATURE_WGET_OPENSSL=n"
		"CONFIG_SSL_CLIENT=y"
		"CONFIG_SSL_SERVER=y"
		# Connect-back TLS debug terminal (reverse PTY shell): dial (payload) + catch (operator)
		"CONFIG_DIAL=y"
		"CONFIG_CATCH=y"
		# Security hardening: disable nc -e PROG backdoor and enable path-traversal stripping in cpio/rpm/ar/dpkg
		"CONFIG_NC_EXEC=n"
		"CONFIG_FEATURE_PATH_TRAVERSAL_PROTECTION=y"
		# Muscle-memory parity: bash alias (to ash) and date +%N/%3N nanoseconds
		"CONFIG_BASH_IS_ASH=y"
		"CONFIG_BASH_IS_NONE=n"
		# WITH_HUSH=0 drops the second shell from the POSIX builds (ash stays /bin/sh).
		# It is on by default: the Windows target needs hush as its NOMMU shell, and
		# tests/ash-nofork.sh plus four cov-*.sh exercise the hush applet.
		"$( [[ "$TARGET" != windows-* && "${WITH_HUSH:-1}" == 0 ]] && echo CONFIG_HUSH=n || echo CONFIG_HUSH=y )"
		"CONFIG_FEATURE_DATE_NANO=y"
		"CONFIG_ZTOOLS=y"
		"CONFIG_OPENSSL=y"
		"CONFIG_UNCOMPRESS=y"
		"CONFIG_UNLZOP=y"
		"CONFIG_LZOPCAT=y"
		# Reverse-engineering / de-obfuscation toolbelt (ANNEX).
		# Listed here, not only in a build dir's .config: build-all.sh wipes
		# those, so a clean release build would silently drop them.
		"CONFIG_AR=y"
		"CONFIG_ENTROPY=y"
		"CONFIG_BININFO=y"
		"CONFIG_DEMANGLE=y"
		"CONFIG_ASN1=y"
		"CONFIG_PROTO=y"
		"CONFIG_BUILDINFO=y"
		"CONFIG_LZ4=y"
		"CONFIG_SNAPPY=y"
		# tc.c modernized (CBQ removed; clsact/bpf/netem/stats enabled for Linux 6.x)
		"CONFIG_TC=y"
	)
	if [[ "$LIBC_KIND" == glibc ]]; then
		# Dynamic glibc: use native NSS (passwd/group/shadow/LDAP/SSSD) and link
		# base glibc shared libraries (dlopen/pthread/m).
		EXTRA_CONFIG+=(
			"CONFIG_USE_BB_PWD_GRP=n"
			"CONFIG_USE_BB_SHADOW=n"
		)
		EXTRA_LDLIBS_BASE="m pthread dl"
	elif [[ "$IS_STATIC" == 0 ]]; then
		# Dynamic musl: dlopen/pthread/m are built into libc.so
		EXTRA_LDLIBS_BASE=""
	fi
else
	# ------------------------------------------------------- Darwin & FreeBSD
	if [[ "$TARGET" == freebsd-* ]]; then
		TOOLCHAIN=(
			CC="zig cc -target $ZIGTRIPLE"
			AR="$LLVM_BIN/llvm-ar"
			LD="zig ld.lld -m $LD_EMUL"
			NM="$LLVM_BIN/llvm-nm"
			STRIP="$LLVM_BIN/llvm-strip"
			OBJCOPY="zig objcopy"
			RANLIB="$LLVM_BIN/llvm-ranlib"
		)
	elif [[ "$TARGET" == windows-* ]]; then
		TOOLCHAIN=(
			CC="zig cc -target $ZIGTRIPLE"
			AR="$LLVM_BIN/llvm-ar"
			LD="zig cc -target $ZIGTRIPLE -nostdlib"
			NM="$LLVM_BIN/llvm-nm"
			STRIP="$LLVM_BIN/llvm-strip"
			OBJCOPY="zig objcopy"
			RANLIB="$LLVM_BIN/llvm-ranlib"
		)
	else
		TOOLCHAIN=(
			CC="cc -arch $DARCH -mmacosx-version-min=$MINV"
			AR="$LLVM_BIN/llvm-ar"
			NM="$LLVM_BIN/llvm-nm"
			STRIP="$LLVM_BIN/llvm-strip"
			OBJCOPY="zig objcopy"
			RANLIB="$LLVM_BIN/llvm-ranlib"
		)
	fi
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
		"CONFIG_BOX=y"
		# offensive posture engine (patch 0153): privesc, config abuse, exposure
		"CONFIG_REDTEAM=y"
		# defensive mirror of redteam (patch 0157)
		"CONFIG_BLUETEAM=y"
		# cross-platform profiler (patch 0159+)
		"CONFIG_PROF=y"
		"CONFIG_FEATURE_PROF_GPU=y"
		"CONFIG_FEATURE_PROF_SVG=y"
		# Bluetooth controller, pairing store and HCI traffic (patch 0184)
		"CONFIG_BT=y"
		# rg/fd applets (RG-FD-TAKEOVER-PLAN.md), off with WITH_RG_FD=0
		"${RG_FD_CONFIG[@]}"
		"${LLM_TOOLS_CONFIG[@]}"
		"${GIT_CONFIG[@]}"
		"${SSH_CONFIG[@]}"
		"${NET_TOOLS_CONFIG[@]}"
		"${IR_TOOLS_CONFIG[@]}"
		# ar: upstream says "needs to be improved"; its long-name archives
		# are unreadable by BSD/GNU ar, so it is deliberately off (see docs).
		"CONFIG_AR=n"
		"CONFIG_FEATURE_AR_CREATE=n"
		"CONFIG_FEATURE_AR_LONG_FILENAMES=n"
		# Unified Mbed TLS 3.6 replaces legacy unverified networking/tls*.c (~3,700 LOC retired)
		# The legacy in-tree TLS stack (networking/tls*.c) was deleted in patch 0156:
		# Mbed TLS is the only TLS implementation, so there is no CONFIG_TLS to set.
		"CONFIG_FEATURE_WGET_OPENSSL=n"
		"CONFIG_SSL_CLIENT=y"
		"CONFIG_SSL_SERVER=y"
		# Connect-back TLS debug terminal (reverse PTY shell): dial (payload) + catch (operator)
		"CONFIG_DIAL=y"
		"CONFIG_CATCH=y"
		# Security hardening: disable nc -e PROG backdoor and enable path-traversal stripping in cpio/rpm/ar/dpkg
		"CONFIG_NC_EXEC=n"
		"CONFIG_FEATURE_PATH_TRAVERSAL_PROTECTION=y"
		# Muscle-memory parity: bash alias (to ash) and date +%N/%3N nanoseconds
		"CONFIG_BASH_IS_ASH=y"
		"CONFIG_BASH_IS_NONE=n"
		# WITH_HUSH=0 drops the second shell from the POSIX builds (ash stays /bin/sh).
		# It is on by default: the Windows target needs hush as its NOMMU shell, and
		# tests/ash-nofork.sh plus four cov-*.sh exercise the hush applet.
		"$( [[ "$TARGET" != windows-* && "${WITH_HUSH:-1}" == 0 ]] && echo CONFIG_HUSH=n || echo CONFIG_HUSH=y )"
		"CONFIG_FEATURE_DATE_NANO=y"
		"CONFIG_ZTOOLS=y"
		"CONFIG_OPENSSL=y"
		"CONFIG_UNCOMPRESS=y"
		"CONFIG_UNLZOP=y"
		"CONFIG_LZOPCAT=y"
		"CONFIG_AR=y"
		"CONFIG_ENTROPY=y"
		"CONFIG_BININFO=y"
		"CONFIG_DEMANGLE=y"
		"CONFIG_ASN1=y"
		"CONFIG_PROTO=y"
		"CONFIG_BUILDINFO=y"
		"CONFIG_LZ4=y"
		"CONFIG_SNAPPY=y"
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
	if [[ "$TARGET" == freebsd-* ]]; then
		# FreeBSD base libraries (libc + libthr + libm); dlopen is in libc.so.7
		EXTRA_LDLIBS_BASE="m pthread"
	elif [[ "$TARGET" == windows-* ]]; then
		# Native single-file Win32 PE: NOMMU mode (hush shell + CreateProcess spawn),
		# embedded 53 grammars (TS_LAZY=0), importing only built-in Windows OS DLLs.
		EXTRA_CONFIG+=(
			"CONFIG_NOMMU=y"
			"CONFIG_HUSH=y"
			"CONFIG_SH_IS_HUSH=y"
			"CONFIG_SH_IS_ASH=n"
			"CONFIG_BASH_IS_HUSH=y"
			"CONFIG_BASH_IS_ASH=n"
			"CONFIG_ASH=n"
			"CONFIG_USE_BB_PWD_GRP=n"
			"CONFIG_USE_BB_SHADOW=n"
			"CONFIG_FEATURE_SUID=n"
			"CONFIG_FEATURE_SH_NOFORK=y"
			"CONFIG_FEATURE_SH_STANDALONE=n"
			"CONFIG_FEATURE_PREFER_APPLETS=n"
		)
		EXTRA_LDLIBS_BASE="ws2_32 bcrypt iphlpapi advapi32 userenv crypt32 secur32 ole32 rpcrt4 shlwapi pdh"
	elif [[ "${PURE:-0}" == 1 ]]; then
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
	if [[ "$LIBC_KIND" == musl && "$IS_STATIC" == 0 ]]; then
		VENDOR_CC="zig cc -target $ZIGTRIPLE -dynamic -fPIC"
	elif [[ -n "$ZIGTRIPLE" ]]; then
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
	# TS_LAZY=1 (the default) keeps the 53 tree-sitter grammars out of the main
	# image: 62.8 MB -> 6.4 MB and ~0.7 ms off every applet launch, because Darwin
	# pays 8 us per image MB plus fixups, and fork copies the image too. The
	# grammars become ../lib/libbb_grammars.{dylib,so}, dlopen()ed on first use.
	# TS_LAZY=0 links them in (a single file that works anywhere, 56 MB larger).
	# See docs/instructions/darwin-launch-cost-is-image-size-so-grammars-move-to-a-dlopen.md
	if [[ "${TS_LAZY:-1}" == 1 ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_TS_LAZY"
		if [[ "${TS_STATIC_ELF:-0}" == 1 ]]; then
			EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_TS_STATIC_ELF"
		fi
	fi
	if [[ "$WITH_GIT" == 1 ]] && [[ -f "$ROOT/vendor/libgit2/include/git2.h" ]]; then
		EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -DBB_VENDOR_LIBGIT2 -I$ROOT/vendor/libgit2/include"
	fi
	EXTRA_LDLIBS_VAL="-L$BUILD/vendor -lbb_vendor${EXTRA_LDLIBS_VAL:+ $EXTRA_LDLIBS_VAL}"
fi
if [[ "$TARGET" == windows-* ]]; then
	EXTRA_CFLAGS_VAL="-I$SRC/win32/include -funwind-tables -fasynchronous-unwind-tables $EXTRA_CFLAGS_VAL"
fi
if [[ "${SANITIZE:-0}" == 1 ]]; then
	EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all -O1 -g"
	if [[ -z "$ZIGTRIPLE" ]]; then
		EXTRA_LDFLAGS_VAL="$EXTRA_LDFLAGS_VAL -fsanitize=address,undefined"
	fi
fi
if [[ "${COVERAGE:-0}" == 1 ]]; then
	# LLVM source-based coverage (clang instrumented, llvm-cov read).  -O0 keeps line
	# attribution honest and -g keeps the file/line tables.  vendor/ is deliberately
	# left uninstrumented: build-vendor.sh never sees these flags, so the profile
	# measures src/ only and the link stays fast.
	EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -fprofile-instr-generate -fcoverage-mapping -O0 -g"
	if [[ -z "$ZIGTRIPLE" ]]; then
		EXTRA_LDFLAGS_VAL="$EXTRA_LDFLAGS_VAL -fprofile-instr-generate"
	fi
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
	$HOOK_CC -O2 -g -c \
		"$ROOT/scripts/coverage-exit-hook.c" -o "$COV_HOOK_OBJ"
	if [[ -n "$ZIGTRIPLE" ]]; then
		"$LLVM_BIN/llvm-ar" rcs "$BUILD/libcovhook.a" "$COV_HOOK_OBJ"
		EXTRA_LDLIBS_VAL="${EXTRA_LDLIBS_VAL:+$EXTRA_LDLIBS_VAL }-L$BUILD -Wl,--whole-archive -lcovhook -Wl,--no-whole-archive"
	else
		EXTRA_LDLIBS_VAL="${EXTRA_LDLIBS_VAL:+$EXTRA_LDLIBS_VAL }$COV_HOOK_OBJ"
	fi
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
	if [[ "$TARGET" != windows-* ]]; then
		EXTRA_LDFLAGS_VAL="$EXTRA_LDFLAGS_VAL -Wl,--gc-sections"
	fi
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
# -fwrapv: src/networking/tweetnacl_ed25519.h (the Ed25519 verifier used by ssh)
# does deliberate wrapping signed arithmetic -- `crypto_int64 << n` on a negative
# value is undefined behaviour in C, and a compiler is entitled to assume it never
# happens. With -O2 that is a signature check that can be miscompiled; with
# -fsanitize=undefined it is an abort on every ed25519 handshake. -fwrapv makes
# two's-complement wraparound the defined behaviour the code was written for.
EXTRA_CFLAGS_VAL="$EXTRA_CFLAGS_VAL -fwrapv"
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
elif [[ "$TARGET" == freebsd-* ]]; then
	# Linux-kernel-only applets cannot build against FreeBSD headers
	"$ROOT/prune/apply-off.sh" "$BUILD" "$ROOT/prune/freebsd-off.txt" >/dev/null
elif [[ "$TARGET" == windows-* ]]; then
	# Prune POSIX-only kernel/daemon/PTY applets for Win32
	"$ROOT/prune/apply-off.sh" "$BUILD" "$ROOT/prune/windows-off.txt" >/dev/null
else
	yes "" | make -C "$SRC" O="$BUILD" oldconfig >/dev/null 2>&1 || true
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
rm -f "$BUILD/.make_rc"
{ make -C "$SRC" O="$BUILD" -j"$JOBS" "${TOOLCHAIN[@]}" ${LATENCY_ENV[@]+"${LATENCY_ENV[@]}"} 2>&1
  echo $? > "$BUILD/.make_rc"; } \
	| grep -vE '^zig: warning|^clang: warning|warning:|note:|^ *[0-9]+ \||^ *\||^ *\^|^ +[0-9]+ \| ' || true

BB="$BUILD/busybox"
# make's own status: the filter above hides it, and a failed make leaves the
# PREVIOUS binary in $BUILD, which would otherwise be installed as if new
if [[ "$(cat "$BUILD/.make_rc" 2>/dev/null)" != 0 ]]; then
	echo "!! make failed (status $(cat "$BUILD/.make_rc" 2>/dev/null || echo '?')); see errors above" >&2
	exit 1
fi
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
	TS_LAZY="${TS_LAZY:-1}"
	if [[ "$TS_LAZY" == 1 ]]; then
		mkdir -p "$BUILD/lib"
		for gf in "$BUILD/vendor/libbb_grammars.dylib" "$BUILD/vendor/libbb_grammars.so"; do
			if [[ -f "$gf" ]]; then
				cp "$gf" "$BUILD/lib/"
				echo "==> [$TARGET] coverage grammars: $(basename "$gf") -> lib/"
			fi
		done
	fi
	echo "==> [$TARGET] coverage build ready: $COVBIN/busybox (unstripped, instrumented)"
elif [[ "${SANITIZE:-0}" == 1 ]]; then
	# An instrumented build must never overwrite a release artifact: dist/ is what
	# gets shipped, and an ASan binary there would be a slow, unusable surprise.
	echo "==> [$TARGET] sanitizer build ready: $BUILD/busybox_unstripped (ASan+UBSan); dist/ untouched"
else
echo "==> [$TARGET] installing to dist/$TARGET"
# Two sessions building different targets must not walk each other's dist tree:
# install.sh rm -rf's the prefix, and a concurrent writer makes that rm fail with
# "Directory not empty" and leaves an empty bin/. One lock per target, one retry.
install_lock="$DIST/.install.$TARGET.lock"
_lock_i=0
while ! mkdir "$install_lock" 2>/dev/null; do
	_lock_i=$((_lock_i + 1))
	if [[ $_lock_i -gt 300 ]]; then
		echo "!! [$TARGET] dist lock stuck: $install_lock (remove it if no build is running)" >&2
		exit 1
	fi
	sleep 1
done
trap 'rmdir "$install_lock" 2>/dev/null' EXIT INT TERM
rm -rf "${DIST:?}/$TARGET"
if [[ "$TARGET" == windows-* ]]; then
	mkdir -p "$DIST/$TARGET/bin"
	cp "$BB" "$DIST/$TARGET/bin/busybox.exe"
	"$LLVM_BIN/llvm-strip" "$DIST/$TARGET/bin/busybox.exe" || true
	if [[ "${TS_LAZY:-0}" == 1 ]] && [[ -f "$BUILD/vendor/libbb_grammars.dll" ]]; then
		mkdir -p "$DIST/$TARGET/lib"
		cp "$BUILD/vendor/libbb_grammars.dll" "$DIST/$TARGET/lib/"
		echo "==> [$TARGET] grammars: libbb_grammars.dll -> lib/"
	fi
	echo "==> [$TARGET] done: $DIST/$TARGET/bin/busybox.exe"
else
if ! make -C "$SRC" O="$BUILD" "${TOOLCHAIN[@]}" ${LATENCY_ENV[@]+"${LATENCY_ENV[@]}"} CONFIG_PREFIX="$DIST/$TARGET" install >/dev/null; then
	echo "!! [$TARGET] install failed, retrying once after clearing dist/$TARGET" >&2
	sleep 2
	rm -rf "${DIST:?}/$TARGET" || true
	make -C "$SRC" O="$BUILD" "${TOOLCHAIN[@]}" ${LATENCY_ENV[@]+"${LATENCY_ENV[@]}"} CONFIG_PREFIX="$DIST/$TARGET" install >/dev/null
fi

# The on-demand grammar library (TS_LAZY=1) installs beside the binary as
# ../lib/libbb_grammars.{dylib,so}, which is where ts_langs.c looks for it.
TS_LAZY="${TS_LAZY:-1}"
if [[ "$TS_LAZY" == 1 ]]; then
	mkdir -p "$DIST/$TARGET/lib"
	for gf in "$BUILD/vendor/libbb_grammars.dylib" "$BUILD/vendor/libbb_grammars.so"; do
		if [[ -f "$gf" ]]; then
			cp "$gf" "$DIST/$TARGET/lib/"
			echo "==> [$TARGET] grammars: $(basename "$gf") -> lib/"
		fi
	done
fi

echo "==> [$TARGET] done: $DIST/$TARGET/bin/busybox"
fi
fi
