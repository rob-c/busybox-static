#!/usr/bin/env bash
# Provision MSYS2 inside the Windows test VM with the host tools the suites
# use (run by scripts/windows-vm.sh provision, inside MSYS2's bash -l).
set -u
STAMP=/var/lib/bb-provisioned
WANT=1
[ "$(cat "$STAMP" 2>/dev/null)" = "$WANT" ] && { echo "already provisioned"; exit 0; }

pacman-key --init >/dev/null 2>&1
pacman-key --populate msys2 >/dev/null 2>&1
# the first -Syuu may update the runtime itself and ask for a restart
pacman -Syuu --noconfirm >/tmp/p1.log 2>/tmp/p1.err; echo "syu1=$?"
pacman -Syuu --noconfirm >/tmp/p2.log 2>/tmp/p2.err; echo "syu2=$?"
pacman -S --needed --noconfirm \
	bash coreutils diffutils grep sed gawk findutils tar gzip bzip2 xz zstd \
	cpio zip unzip curl jq openssl gnu-netcat git perl make procps-ng file \
	which patch python openssh util-linux >/tmp/p3.log 2>/tmp/p3.err
rc=$?
echo "pkgs=$rc"
tail -3 /tmp/p3.log
for t in bash python3 git openssl nc jq curl perl ssh sshd ssh-keygen; do
	printf '%s=%s\n' "$t" "$(command -v "$t" || echo MISSING)"
done
[ "$rc" = 0 ] && { mkdir -p /var/lib; echo "$WANT" >"$STAMP"; }
exit "$rc"
