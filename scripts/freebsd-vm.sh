#!/bin/bash
# FreeBSD 15.1 arm64 test VM (Lima + Apple Virtualization.framework).
#
#   scripts/freebsd-vm.sh up        create on first use, else start; provision
#   scripts/freebsd-vm.sh push      copy tests/ and dist/freebsd-arm64 to ~/bb
#   scripts/freebsd-vm.sh shell     interactive shell in the guest
#   scripts/freebsd-vm.sh run CMD   run CMD in the guest, from ~/bb
#   scripts/freebsd-vm.sh status    one line: Running / Stopped / absent
#   scripts/freebsd-vm.sh down      stop (the disk is kept)
#   scripts/freebsd-vm.sh destroy   stop and delete the VM and its disk
#
# The VM shares nothing with the host (see scripts/freebsd/lima-freebsd.yaml):
# `push` is how the binary and the suites get in, so the guest only ever sees
# exactly what is under test.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VM=bb-freebsd
YAML="$ROOT/scripts/freebsd/lima-freebsd.yaml"
# The guest image: FreeBSD's own cloud image, pinned by its published sha256
# (CHECKSUM.SHA256 next to it). Kept as a local file under build/ so creating
# the VM never depends on Lima's downloader; see lima-freebsd.yaml for why.
IMG_URL="http://ftp-archive.freebsd.org/pub/FreeBSD-Archive/old-releases/VM-IMAGES/15.1-RELEASE/aarch64/Latest/FreeBSD-15.1-RELEASE-arm64-aarch64-BASIC-CLOUDINIT-ufs.raw.xz"
IMG_SHA="6784c274f8f20eb4687de5e79283d5a3486a07278fce4d58d0d01d198d2c45ed"
IMG="$ROOT/build/freebsd-vm/${IMG_URL##*/}"
# Host tools the suites call (see scripts/linux/Dockerfile.test for Linux).
# nc, openssl, ssh/sshd/ssh-keygen, cc, make, tar, cpio are in FreeBSD base.
PKGS="bash python3 perl5 git curl jq lsof gmake zip unzip coreutils"
# bump to re-run provisioning on existing VMs after changing PKGS
PROVISION_STAMP=2

die() { echo "freebsd-vm: $*" >&2; exit 1; }

status() {
	limactl list --format '{{.Status}}' "$VM" 2>/dev/null || true
}

guest() { limactl shell --workdir / "$VM" -- "$@"; }

provision() {
	local have
	have="$(guest cat /var/db/bb-provisioned 2>/dev/null || true)"
	[ "$have" = "$PROVISION_STAMP" ] && return 0
	echo "freebsd-vm: provisioning ($PKGS)" >&2
	guest sudo env ASSUME_ALWAYS_YES=yes pkg bootstrap -f >/dev/null || die "pkg bootstrap failed"
	guest sudo env ASSUME_ALWAYS_YES=yes pkg install -y $PKGS >/dev/null || die "pkg install failed"
	# the stock ~/.profile runs fortune(6) on every login shell, which would
	# land at the top of every suite's captured output
	guest sh -c 'sed -i "" "/fortune/d" "$HOME/.profile" 2>/dev/null; true'
	# a stock install puts its hostname in /etc/hosts; Lima's image does not,
	# so hostname -d / dnsdomainname could not resolve it
	guest sudo sh -c 'h=$(hostname); grep -qw "$h" /etc/hosts || echo "127.0.0.1 $h" >> /etc/hosts'
	guest sudo sh -c "echo $PROVISION_STAMP > /var/db/bb-provisioned"
}

sha_ok() { [ -f "$1" ] && [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$IMG_SHA" ]; }

image() {	# make sure $IMG exists and matches IMG_SHA
	local c u
	sha_ok "$IMG" && return 0
	mkdir -p "$(dirname "$IMG")"
	# 1. Lima's download cache from an earlier attempt (no network at all).
	#    Match on the file name, not the URL: the same image is published on
	#    several mirror paths (download.freebsd.org/releases, ftp-archive); the
	#    sha256 check below is what decides.
	for c in "$HOME"/Library/Caches/lima/download/by-url-sha256/*/url "$HOME"/.cache/lima/download/by-url-sha256/*/url; do
		[ -f "$c" ] || continue
		u="$(cat "$c")"
		[ "${u##*/}" = "${IMG_URL##*/}" ] && [ -f "${c%/url}/data" ] || continue
		cp "${c%/url}/data" "$IMG.part" && sha_ok "$IMG.part" && { mv "$IMG.part" "$IMG"; return 0; }
	done
	# 2. fetch, resuming any earlier partial download
	echo "freebsd-vm: fetching ${IMG_URL##*/} (~600 MB, resumable)" >&2
	local try
	for try in 1 2 3 4 5 6 7 8; do
		curl -fL --retry 3 -C - -o "$IMG.part" "$IMG_URL" && break
		echo "freebsd-vm: download interrupted, resuming ($try/8)" >&2
		sleep 5
	done
	sha_ok "$IMG.part" || die "image sha256 mismatch (want $IMG_SHA); delete $IMG.part to restart"
	mv "$IMG.part" "$IMG"
}

up() {
	case "$(status)" in
	Running) ;;
	Stopped) limactl start --tty=false "$VM" >/dev/null || die "start failed" ;;
	"")
		image
		limactl start --name="$VM" --tty=false \
			--set ".images=[{\"location\":\"$IMG\",\"arch\":\"aarch64\",\"digest\":\"sha256:$IMG_SHA\"}]" \
			"$YAML" >/dev/null || die "create failed (limactl start --name=$VM ...)" ;;
	*) die "VM in state '$(status)'" ;;
	esac
	provision
}

push() {	# [DIST_DIR]: default dist/freebsd-arm64; test-matrix passes its snapshot
	local d="${1:-$ROOT/dist/freebsd-arm64}"
	[ -x "$d/bin/busybox" ] || die "missing $d/bin/busybox (./build.sh freebsd-arm64)"
	# One tar stream in; ~/bb mirrors the repo layout the suites expect
	# (ROOT = dirname(tests)/..), with the binary tree at dist/freebsd-arm64
	# whatever directory it came from. The old tree is replaced, not merged.
	# One bsdtar stream (the host is macOS): -s renames the binary tree's "./"
	# entries to dist/freebsd-arm64/; tests/ paths do not start with "." so
	# they pass through unchanged. bsdtar wants -s before the first operand
	# (after it, "-s" is taken as a file name); -C stays positional.
	tar --no-xattrs --no-mac-metadata -cf - -s '#^\.#dist/freebsd-arm64#' -C "$ROOT" tests src patches docs -C "$d" . \
		| guest sh -c 'rm -rf "$HOME/bb" && mkdir -p "$HOME/bb" && tar -xf - -C "$HOME/bb"' \
		|| die "push failed"
}

case "${1:-}" in
up) up ;;
push) shift; push "$@" ;;
shell) limactl shell "$VM" ;;
run) shift; guest bash -c "cd \"\$HOME/bb\" && $*" ;;
status) s="$(status)"; echo "${s:-absent}" ;;
down) [ "$(status)" = Running ] && limactl stop "$VM" >/dev/null; true ;;
destroy) limactl delete -f "$VM" >/dev/null 2>&1; true ;;
*) sed -n '2,14p' "$0" >&2; exit 2 ;;
esac
