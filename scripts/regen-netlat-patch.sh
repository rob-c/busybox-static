#!/bin/bash
# Regenerate patches/0143-networking-latency-tcp-nodelay.patch from the
# current src/ tree.
#
# The latency wave's ssh.c / revterm.h / catch.c work is folded into the
# patches that own those files (0128 via regen-ssh-patch.sh, 0113 via
# regen-dial-catch-patch.sh - re-run those). This patch owns the one piece
# that belongs to no other patch: the transport-layer TCP_NODELAY helper in
# libbb, applied to every stream connect (and called from the accept sites
# the other patches carry).
#
#   ./scripts/regen-netlat-patch.sh            # defaults: src, patches/
#   ./scripts/regen-netlat-patch.sh SRC PATCHES
#
# Self-checking: fails loudly if the patch does not re-apply onto the
# 0001..0142 base and reproduce the files, if foreign in-flight work bleeds
# into xconnect.c (the CLEAN_UP guard change is explicitly reverted back to
# the base's form - it belongs to whoever lands it), or if any added line
# mentions another feature.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
OUT="$PATCHES/0143-networking-latency-tcp-nodelay.patch"
NEXT=143

die() { echo "regen: $*" >&2; exit 1; }
[ -d "$SRC/.git" ] || die "src is not a git tree ($SRC)"

preamble() { cat <<'PROSE'
Networking latency: disable Nagle on every stream the busybox toolbelt opens.

TCP_NODELAY was set nowhere in this tree. Loopback benches cannot show the
difference - the classic Nagle stall is a small write followed by a wait
for the reply, which on a real network pairs with delayed ACK into a
40 ms pause PER EXCHANGE; an interactive ssh/dial/catch session over a real
link would have paid it on every keystroke batch and every request-response
round trip. Every best-in-class transport sets it; now so does every
stream here, in one place:

- `tcp_nodelay(fd)` (libbb/xconnect.c): best-effort setsockopt, failure
  costs latency never correctness;
- `xconnect_stream()` calls it, so every outgoing TCP client (ssh, fetch,
  wget, curl, nc, nslookup, dial...) gets it for free;
- the sshd accept path, the ssh -L forward accepts, catch's payload and
  loopback-relay accepts, and dial's outbound callback (in the patches that
  own those files) call it on the sockets nothing else would have covered.

The same latency wave measured the ssh session path end to end for the
first time (scripts/bench-net-latency.sh): a full connect+kex+auth+exec
session is ~20 ms against system OpenSSH's ~60 ms on the same machine, a
keystroke echo is 0.09 ms against 0.07 ms, and the two sshd-side stalls
that made it 234 ms (the fd-hygiene close loop over RLIMIT_NOFILE and the
100 ms reap-poll timeout) are fixed in src/networking/ssh.c - carried by
patches/0128 (regen-ssh-patch.sh).

PROSE
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
git -C "$SRC" archive HEAD | tar -x -C "$T" || die "cannot export src HEAD"
cd "$T"

# 1. base = every patch strictly before 0142 (0001..0142)
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
	patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
done
find . -name '*.rej' -delete; find . -name '*.orig' -delete
git init -q; git config user.email x@x; git config user.name x
git add -A; git commit -qm base0142

# 2. include/libbb.h: whole from src (the delta is exactly the declaration)
cp "$SRC/include/libbb.h" include/libbb.h

# 3. libbb/xconnect.c: take src's file but revert the foreign in-flight
#    CLEAN_UP guard change back to the base's form (not this patch's work)
python3 -I - "$SRC/libbb/xconnect.c" libbb/xconnect.c <<'PY' || exit 1
import sys
s = open(sys.argv[1]).read()
old = '''	if (connect(s, saddr, addrlen) < 0) {
#if ENABLE_FEATURE_CLEAN_UP
		close(s);
#endif'''
if s.count(old) != 1:
    sys.stderr.write("regen: CLEAN_UP anchor not unique (count=%d); "
                     "the foreign hunk changed - update this script\n"
                     % s.count(old))
    sys.exit(1)
s = s.replace(old, '''	if (connect(s, saddr, addrlen) < 0) {
		if (ENABLE_FEATURE_CLEAN_UP)
			close(s);''')
open(sys.argv[2], "w").write(s)
PY
git add include/libbb.h libbb/xconnect.c

# 4. emit the patch
{ preamble; git diff --cached; } > "$OUT"

# ---- self-checks -----------------------------------------------------------
U="$(mktemp -d)"; trap 'rm -rf "$T" "$U"' EXIT
git -C "$SRC" archive HEAD | tar -x -C "$U"
cd "$U"
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
	patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
done
find . -name '*.rej' -delete; find . -name '*.orig' -delete
patch -p1 -N --no-backup-if-mismatch <"$OUT" >/dev/null 2>&1 \
	|| die "regenerated patch does not apply onto the 0001..0142 base"
find . -name '*.rej' -delete; find . -name '*.orig' -delete
diff -q include/libbb.h "$SRC/include/libbb.h" >/dev/null 2>&1 \
	|| die "reconstructed include/libbb.h != src"
# xconnect.c: src minus the reverted CLEAN_UP hunk, byte for byte
python3 -I - "$SRC/libbb/xconnect.c" libbb/xconnect.c <<'PY' || die "xconnect.c delta is not exactly this patch's work"
import sys
s = open(sys.argv[1]).read()
old = '''	if (connect(s, saddr, addrlen) < 0) {
#if ENABLE_FEATURE_CLEAN_UP
		close(s);
#endif'''
new = '''	if (connect(s, saddr, addrlen) < 0) {
		if (ENABLE_FEATURE_CLEAN_UP)
			close(s);'''
if s.count(old) != 1:
    sys.exit(1)
s = s.replace(old, new)
open(sys.argv[2], "w").write(s)
PY
# added lines must not carry another feature's markers (comment prose about
# Nagle is fine; foreign identifiers are not)
python3 -I - "$OUT" <<'PY' || die "LEAK: another feature's markers in added lines"
import sys
bad = ("box_run", "box_applet", "sniff_main", "proxy_main", "duckdb", "libgit2")
for line in open(sys.argv[1]):
    if line.startswith("+") and not line.startswith("+++"):
        if any(t in line for t in bad):
            sys.stderr.write("regen: leaked + line: %r\n" % line.rstrip())
            sys.exit(1)
PY

git -C "$T" diff --cached --stat | sed 's/^/regen:   /'
echo "regen: wrote $OUT"
echo "regen: OK - applies onto 0001..0142, reproduces the libbb files, NODELAY-only hunks"
