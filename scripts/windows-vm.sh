#!/usr/bin/env bash
# windows-vm.sh — the Windows test guest for scripts/test-matrix.sh.
#
# The guest is an existing UTM VM (default name "Windows", Windows 11 ARM64)
# reached over OpenSSH as the ssh host alias $WIN_SSH (default windows-vm,
# see ~/.ssh/config). Suites run under MSYS2's bash (C:\msys64), with the
# host tools from scripts/windows/msys2-setup.sh.
#
#   up                start the VM, wait for ssh, provision MSYS2 once
#   push [DIST_DIR]   copy tests/ and a windows dist tree to ~/bb in MSYS2
#   run CMD...        run CMD in MSYS2 bash -l, in ~/bb
#   reap              stop processes left running from ~/bb/dist (leaked by
#                     suites: MSYS kill cannot reach native processes)
#   status | down
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VM="${WIN_VM:-Windows}"
SSH_HOST="${WIN_SSH:-windows-vm}"
UTMCTL=/Applications/UTM.app/Contents/MacOS/utmctl
MSYS_BASH='C:\msys64\usr\bin\bash.exe'
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30 "$SSH_HOST")

die() { echo "windows-vm: $*" >&2; exit 1; }

# guest_script FILE [ARGS]: copy FILE into MSYS2's /tmp and run it with bash -l.
# Commands go through a file because the guest's login shell is cmd.exe,
# whose quoting mangles anything non-trivial.
guest_script() {
	local f="$1"; shift
	local name="bbvm-$$-$(basename "$f")"
	scp -q -o BatchMode=yes "$f" "$SSH_HOST:C:/msys64/tmp/$name" || return 255
	"${SSH[@]}" "$MSYS_BASH -l /tmp/$name $*"
}

ssh_ready() { "${SSH[@]}" 'cmd /c exit 0' >/dev/null 2>&1; }

up() {
	[[ -x "$UTMCTL" ]] || die "UTM is not installed"
	if [[ "$("$UTMCTL" status "$VM" 2>/dev/null)" != started ]]; then
		"$UTMCTL" start "$VM" --hide >/dev/null || die "utmctl start $VM failed"
	fi
	local i
	for i in $(seq 1 60); do ssh_ready && break; sleep 5; done
	ssh_ready || die "no ssh to $SSH_HOST after 300s"
	"${SSH[@]}" 'if not exist C:\msys64\usr\bin\bash.exe exit 3' \
		|| die "MSYS2 missing: install C:\\msys64 (msys2-base sfx), then rerun"
	guest_script "$ROOT/scripts/windows/msys2-setup.sh" >/dev/null || die "provisioning failed"
}

# stop processes left running from ~/bb/dist by earlier suites (see reap.ps1)
reap() {
	scp -q -o BatchMode=yes "$ROOT/scripts/windows/reap.ps1" "$SSH_HOST:C:/msys64/tmp/bb-reap.ps1" || return 1
	"${SSH[@]}" 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\msys64\tmp\bb-reap.ps1' | tr -d '\r' >&2
}

push() {
	local d="${1:-$ROOT/dist/windows-arm64}"
	reap
	[[ -f "$d/bin/busybox.exe" ]] || die "no $d/bin/busybox.exe"
	local tb; tb="$(mktemp -t bbwin).tar"
	# bsdtar: -s rewrites the dist tree to dist/windows/ inside the archive
	tar --no-xattrs --no-mac-metadata -cf "$tb" -s '#^\.#dist/windows#' -C "$ROOT" tests src patches docs -C "$d" . || die "tar failed"
	scp -q -o BatchMode=yes "$tb" "$SSH_HOST:C:/msys64/tmp/bb-push.tar" || die "scp failed"
	rm -f "$tb"
	local un; un="$(mktemp -t bbwin).sh"
	cat >"$un" <<'EOF'
rm -rf "$HOME/bb" && mkdir -p "$HOME/bb" && tar -xf /tmp/bb-push.tar -C "$HOME/bb" && rm -f /tmp/bb-push.tar
EOF
	guest_script "$un"; local rc=$?
	rm -f "$un"
	return $rc
}

run() {
	local f; f="$(mktemp -t bbwin).sh"
	printf 'cd "$HOME/bb" || exit 2\n%s\n' "$*" >"$f"
	guest_script "$f"; local rc=$?
	rm -f "$f"
	return $rc
}

case "${1:-}" in
	up) up ;;
	push) shift; push "$@" ;;
	run) shift; run "$@" ;;
	reap) reap ;;
	status) "$UTMCTL" status "$VM"; ssh_ready && echo "ssh: ok" || echo "ssh: down" ;;
	down) "$UTMCTL" stop "$VM" ;;
	*) sed -n '2,14p' "$0"; exit 2 ;;
esac
