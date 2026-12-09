#!/bin/bash
# Measure busybox latency inside a linux/arm64 Docker guest on Apple Silicon,
# on both kinds of filesystem a container really has:
#
#   VM-local  (/tmp)             - overlayfs/tmpfs inside the VM, no host round-trip
#   VirtioFS  (/work, /virtio)   - a host bind mount: every syscall is a VM exit
#
#   ./scripts/bench-docker-guest.sh [--image IMG] [--only PAT] [--json]
#                                   [--out FILE] [--bb PATH] [--ab PATH]
#
# Numbers come from build/bench-driver-linux-arm64, a static musl build of
# scripts/bench-driver.c (posix_spawn + CLOCK_MONOTONIC): one spawn per sample, no
# shell in the loop, and an `os floor` row (/bin/true from the image) so a busy
# host is visible as such.
#
# --ab OLD takes a second binary and runs every case against both, in one
# container, in one pass.  That is the only honest comparison on a host with other
# work on it: the OS floor moved by 2x between runs here, and on the VirtioFS side
# (which waits for the host's fuse daemon) it moved by much more than that.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${BENCH_IMAGE:-}"
BB="${BB:-$ROOT/dist/linux-arm64/bin/busybox}"
BB_AB=""
OUT=""
JSON=0
ONLY=""

while [ $# -gt 0 ]; do
	case "$1" in
	--image) IMAGE="${2:-}"; shift 2 ;;
	--image=*) IMAGE="${1#*=}"; shift ;;
	--bb) BB="${2:-}"; shift 2 ;;
	--bb=*) BB="${1#*=}"; shift ;;
	--ab) BB_AB="${2:-}"; shift 2 ;;
	--ab=*) BB_AB="${1#*=}"; shift ;;
	--out) OUT="${2:-}"; shift 2 ;;
	--out=*) OUT="${1#*=}"; shift ;;
	--json) JSON=1; shift ;;
	--only) ONLY="${2:-}"; shift 2 ;;
	--only=*) ONLY="${1#*=}"; shift ;;
	-h | --help)
		sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*) echo "!! unknown option $1" >&2; exit 2 ;;
	esac
done

DRIVER="$ROOT/build/bench-driver-linux-arm64"
if [ ! -x "$DRIVER" ] || [ "$ROOT/scripts/bench-driver.c" -nt "$DRIVER" ]; then
	echo "==> building bench-driver-linux-arm64 (static musl)" >&2
	zig cc -target aarch64-linux-musl -static -O2 \
		"$ROOT/scripts/bench-driver.c" -o "$DRIVER" || exit 1
fi

if ! docker info --format '{{.ServerVersion}}' >/dev/null 2>&1; then
	echo "!! Docker is not answering. Start it with: open -a Docker" >&2
	echo "   then poll: until docker info >/dev/null 2>&1; do sleep 1; done" >&2
	exit 1
fi

if [ -z "$IMAGE" ]; then
	for cand in debian:bookworm-slim python:3.12-slim gcc:13 alpine:latest; do
		if docker image inspect "$cand" >/dev/null 2>&1; then
			IMAGE="$cand"
			break
		fi
	done
fi
[ -n "$IMAGE" ] || {
	echo "!! no local linux/arm64 image; pass --image NAME or docker pull one" >&2
	exit 1
}
for f in "$BB" "$BB_AB"; do
	[ -z "$f" ] && continue
	[ -x "$f" ] || { echo "!! missing guest binary $f (run ./build.sh linux-arm64)" >&2; exit 1; }
done

echo "==> image: $IMAGE" >&2
echo "==> guest binary: $BB${BB_AB:+ (A/B against $BB_AB)}" >&2

HOSTVIRT="$(mktemp -d "${TMPDIR:-/tmp}/bb-virtio-bench.XXXXXX")"
CONTAINER="bb-bench-$$"
cleanup() {
	docker rm -f "$CONTAINER" >/dev/null 2>&1
	rm -rf "$HOSTVIRT"
}
trap cleanup EXIT

cp "$DRIVER" "$HOSTVIRT/bd"
mkdir -p "$HOSTVIRT/cur" "$HOSTVIRT/base"
# The copy MUST be called "busybox": busybox dispatches on argv[0], so a binary
# named "bb" is asked for an applet called "bb" and exits "applet not found" in
# 0.6 ms - which reads as a spectacular speedup unless you check the output.
cp "$BB" "$HOSTVIRT/cur/busybox"
chmod +x "$HOSTVIRT/bd" "$HOSTVIRT/cur/busybox"
[ -n "$BB_AB" ] && {
	cp "$BB_AB" "$HOSTVIRT/base/busybox"
	chmod +x "$HOSTVIRT/base/busybox"
}
# a 16 MiB blob on the host side of the bind mount: hashing it exercises the FUSE
# read path rather than page cache from the image layer
head -c 16777216 /dev/zero >"$HOSTVIRT/blob16m.bin"

# ------------------------------------------------------------------ the guest run
# Executed by the container's own /bin/sh: $1 = --only filter, $2 = second binary
# (empty for a plain run).
cat >"$HOSTVIRT/guest.sh" <<'GUEST'
set -u
BD=/virtio/bd
BB=/virtio/cur/busybox
BB2="${2:-}"
ONLY="$1"
want() { [ -z "$ONLY" ] && return 0; case "$1" in *"$ONLY"*) return 0 ;; esac; return 1; }
# a|b|b2 : "name|json_for_a|json_for_b", two fields when there is no A/B
row() { printf '%s|%s|%s\n' "$1" "$2" "${3:-}"; }

# case_run PREFIX NAME RUNS WARMUP PROG... - both binaries when BB2 is set.
# argv[0] is swapped only when it is the guest binary itself; a case that runs
# /bin/true has no patched variant, so both columns measure the same command and
# the row is a control (it is also what tells you the load moved).
case_run() {
	pre="$1"; n="$2"; r="$3"; w="$4"; shift 4
	want "$n" || return 0
	a="$("$BD" --json "$r" "$w" "$@" 2>/dev/null)"
	if [ -n "$BB2" ]; then
		if [ "$1" = "$BB" ]; then
			bin="$1"; shift
			b="$("$BD" --json "$r" "$w" "$BB2" "$@" 2>/dev/null)"
		else
			b="$("$BD" --json "$r" "$w" "$@" 2>/dev/null)"   # control row
		fi
		row "$pre$n" "$a" "$b"
	else
		row "$pre$n" "$a"
	fi
}

"$BB" dd if=/dev/zero of=/tmp/blob16m.bin bs=1048576 count=16 2>/dev/null || true

case_run "VM-local: " "os floor (/bin/true)" 100 5 /bin/true
case_run "VM-local: " "busybox true" 100 5 "$BB" true
case_run "VM-local: " "busybox echo hello" 100 5 "$BB" echo hello
case_run "VM-local: " "busybox lua -e" 50 5 "$BB" lua -e 'return 1+1'
case_run "VM-local: " "busybox sh -c true" 50 5 "$BB" sh -c true
cat > /virtio/loop.sh <<'LOOP'
i=0
while [ "$i" -lt 20 ]; do
	"$1" true
	i=$((i + 1))
done
LOOP
# `busybox /path/script` treats the path as an applet name, so the shell has to be
# asked for explicitly: busybox sh /virtio/loop.sh <binary>
case_run "VM-local: " "sh loop 20x busybox true" 10 2 "$BB" sh /virtio/loop.sh "$BB"
case_run "VM-local: " "run --compact-header" 40 3 "$BB" run --compact-header -- /bin/true
case_run "VM-local: " "run -t seq 1 5000" 10 2 "$BB" run -t --compact-header -- "$BB" seq 1 5000
case_run "VM-local: " "sha256sum 16MB (/tmp)" 10 2 "$BB" sha256sum /tmp/blob16m.bin
case_run "VM-local: " "job start+wait" 10 1 "$BB" job -D /tmp/jobs start --wait-for READY -- sh -c 'echo READY; sleep 0.1'

# ---- VirtioFS bind mount (/work is the read-only host source, /virtio writable)
if want "files"; then
	case_run "VirtioFS: " "files /work/src/coreutils" 15 2 "$BB" files /work/src/coreutils
fi
if want "search"; then
	case_run "VirtioFS: " "search -c main" 10 2 "$BB" search -c main /work/src/coreutils
fi
if want "codestat"; then
	case_run "VirtioFS: " "codestat" 10 2 "$BB" codestat /work/src/coreutils
fi
if want "peek"; then
	case_run "VirtioFS: " "peek -l 1:50" 15 2 "$BB" peek -l 1:50 /work/src/coreutils/run.c
fi
if want "sha256sum-virtio"; then
	case_run "VirtioFS: " "sha256sum 16MB" 10 2 "$BB" sha256sum /virtio/blob16m.bin
fi
if want "index"; then
	rm -f /virtio/idx.db /tmp/idx.db
	case_run "VirtioFS: " "index build cold (db on /virtio)" 3 0 "$BB" index -d /virtio/idx.db build /work/src/coreutils
	case_run "VirtioFS: " "index build incremental (db on /virtio)" 3 0 "$BB" index -d /virtio/idx.db build /work/src/coreutils
	rm -f /tmp/idx2.db
	case_run "VirtioFS: " "index build cold (db on /tmp)" 3 0 "$BB" index -d /tmp/idx2.db build /work/src/coreutils
	case_run "VirtioFS: " "index build incremental (db on /tmp)" 3 0 "$BB" index -d /tmp/idx2.db build /work/src/coreutils
fi
GUEST

ROWS="$(
	docker run --rm --platform linux/arm64 \
		-v "$ROOT:/work:ro" -v "$HOSTVIRT:/virtio" \
		"$IMAGE" sh /virtio/guest.sh "$ONLY" "${BB_AB:+/virtio/base/busybox}" 2>/dev/null
)"
if [ -z "$ROWS" ]; then
	echo "!! the guest produced no measurements (image has no /bin/sh?)" >&2
	exit 1
fi

# ------------------------------------------------------------------ docker exec
EXEC_A="" EXEC_B=""
if [ -z "$ONLY" ] || [ "${ONLY#*exec}" != "$ONLY" ]; then
	docker run -d --rm --name "$CONTAINER" --platform linux/arm64 \
		-v "$ROOT:/work:ro" -v "$HOSTVIRT:/virtio" "$IMAGE" sleep 300 >/dev/null 2>&1
	for _ in $(seq 1 50); do
		docker exec "$CONTAINER" true >/dev/null 2>&1 && break
		sleep 0.1
	done
	sample_exec() { # sample_exec <container binary path>
		python3 - "$CONTAINER" "$1" <<'PY'
import subprocess, sys, time, statistics, json
cid, binary = sys.argv[1], sys.argv[2]
cmd = ["docker", "exec", cid, binary, "lua", "-e", "return 1+1"]
for _ in range(3):
    subprocess.run(cmd, capture_output=True)
s = []
for _ in range(20):
    t0 = time.perf_counter()
    subprocess.run(cmd, capture_output=True)
    s.append((time.perf_counter() - t0) * 1000.0)
s.sort()
n = len(s)
print(json.dumps({"runs": n, "min_ms": round(s[0], 3), "p50_ms": round(s[n // 2], 3),
                  "p95_ms": round(s[int(n * 0.95) - 1], 3), "max_ms": round(s[-1], 3),
                  "mean_ms": round(statistics.fmean(s), 3)}))
PY
	}
	EXEC_A="$(sample_exec /virtio/cur/busybox)"
	[ -n "$BB_AB" ] && EXEC_B="$(sample_exec /virtio/base/busybox)"
	ROWS="$ROWS
docker exec: busybox lua -e|$EXEC_A|$EXEC_B"
fi

# ------------------------------------------------------------------ output
pick() { printf '%s' "$2" | sed -n "s/.*\"$1\":[ ]*\([0-9.]*\).*/\1/p"; }

print_md() {
	local line name a b
	if [ -n "$BB_AB" ]; then
		echo "| workload | baseline p50 | patched p50 | ratio | baseline p95 | patched p95 |"
		echo "| --- | ---: | ---: | ---: | ---: | ---: |"
	else
		echo "| workload | min ms | p50 ms | p95 ms | max ms |"
		echo "| --- | ---: | ---: | ---: | ---: |"
	fi
	while IFS='|' read -r name a b; do
		[ -n "$name" ] || continue
		if [ -n "$BB_AB" ]; then
			local pa pb
			pa="$(pick p50_ms "$a")"
			pb="$(pick p50_ms "$b")"
			printf '| %s | %s | %s | %s | %s | %s |\n' "$name" "$pa" "$pb" \
				"$(awk -v x="$pb" -v y="$pa" 'BEGIN{ if (y>0) printf "%.2fx", x/y; else print "-" }')" \
				"$(pick p95_ms "$a")" "$(pick p95_ms "$b")"
		else
			printf '| %s | %s | %s | %s | %s |\n' "$name" \
				"$(pick min_ms "$a")" "$(pick p50_ms "$a")" \
				"$(pick p95_ms "$a")" "$(pick max_ms "$a")"
		fi
	done <<<"$ROWS"
}

if [ "$JSON" = 1 ]; then
	printf '{"image":"%s","guest_binary":"%s","baseline":%s,"rows":[' \
		"$IMAGE" "$BB" "${BB_AB:+\"$BB_AB\"}${BB_AB:-null}"
	first=1
	while IFS='|' read -r name a b; do
		[ -n "$name" ] || continue
		[ "$first" = 1 ] || printf ','
		first=0
		if [ -n "$b" ]; then
			printf '{"name":"%s","current":%s,"baseline":%s}' "$name" "$a" "$b"
		else
			printf '{"name":"%s","current":%s}' "$name" "$a"
		fi
	done <<<"$ROWS"
	printf ']}\n'
else
	{
		echo "guest: $IMAGE (docker $(docker version --format '{{.Server.Version}}' 2>/dev/null))"
		echo "binary: $BB${BB_AB:+   A/B baseline: $BB_AB}"
		echo "driver: $DRIVER (posix_spawn + CLOCK_MONOTONIC, static musl)"
		echo "date:   $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
		echo
		print_md
	} | if [ -n "$OUT" ]; then tee "$OUT"; else cat; fi
fi
