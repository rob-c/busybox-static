#!/bin/bash
# Build the busybox-static container images with docker or podman.
#
#   containers/build.sh [--arch amd64|arm64] [--build] [IMAGE...]
#
# IMAGE is any of: scratch alpine alma9 (default: all three)
#   scratch  FROM scratch + the static musl build    dist/linux-ARCH/
#   alpine   Alpine 3.22 + the dynamic musl build     dist/linux-ARCH-musl-dyn/
#   alma9    AlmaLinux 9 + the dynamic glibc build    dist/linux-ARCH-glibc/
#
# --build runs ./build.sh for any missing dist tree first. Images are tagged
# ${TAG_PREFIX:-busybox-static}:IMAGE. CONTAINER_ENGINE picks the engine
# (default: docker if present, else podman). Each image builds from a small
# staged context under build/containers/, never the whole repo.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD

ENGINE="${CONTAINER_ENGINE:-}"
if [[ -z "$ENGINE" ]]; then
	if command -v docker >/dev/null; then ENGINE=docker
	elif command -v podman >/dev/null; then ENGINE=podman
	else echo "containers/build.sh: need docker or podman" >&2; exit 2; fi
fi
TAG_PREFIX="${TAG_PREFIX:-busybox-static}"

ARCH="" BUILD=0 IMAGES=()
while [[ $# -gt 0 ]]; do
	case "$1" in
	--arch) ARCH="$2"; shift 2 ;;
	--build) BUILD=1; shift ;;
	-h|--help) sed -n '2,15p' "$0"; exit 0 ;;
	scratch|alpine|alma9) IMAGES+=("$1"); shift ;;
	*) echo "containers/build.sh: unknown argument: $1" >&2; exit 2 ;;
	esac
done
[[ ${#IMAGES[@]} -gt 0 ]] || IMAGES=(scratch alpine alma9)

if [[ -z "$ARCH" ]]; then
	if [[ $ENGINE == podman ]]; then fmt='{{.Host.Arch}}'; else fmt='{{.Architecture}}'; fi
	case "$("$ENGINE" info --format "$fmt")" in
	aarch64|arm64) ARCH=arm64 ;;
	x86_64|amd64) ARCH=amd64 ;;
	*) echo "containers/build.sh: cannot tell the engine's architecture; pass --arch" >&2; exit 2 ;;
	esac
fi

dist_for() {
	case "$1" in
	scratch) echo "linux-$ARCH" ;;
	alpine)  echo "linux-$ARCH-musl-dyn" ;;
	alma9)   echo "linux-$ARCH-glibc" ;;
	esac
}

for img in "${IMAGES[@]}"; do
	d=$(dist_for "$img")
	if [[ ! -x "dist/$d/bin/busybox" ]]; then
		if [[ $BUILD == 1 ]]; then
			./build.sh "$d"
		else
			echo "containers/build.sh: dist/$d/bin/busybox missing (run ./build.sh $d or pass --build)" >&2
			exit 2
		fi
	fi
	ctx="build/containers/ctx-$img"
	rm -rf "$ctx"
	mkdir -p "$ctx"
	cp -a "dist/$d" "$ctx/$d"			# keeps the applet symlinks
	cp containers/rssh-entry "$ctx/"
	[[ $img == scratch ]] && cp -a containers/etc "$ctx/etc"
	echo "== $ENGINE build $TAG_PREFIX:$img (dist/$d, $ARCH)"
	"$ENGINE" build --platform "linux/$ARCH" \
		--label "org.opencontainers.image.revision=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)" \
		--label "busybox-static.dist=$d" \
		-f "containers/Containerfile.$img" -t "$TAG_PREFIX:$img" "$ctx"
done
"$ENGINE" images --format '{{.Repository}}:{{.Tag}}\t{{.Size}}' | grep "^$TAG_PREFIX:" || true
