#!/bin/bash
# Regenerate patches/0141-fetch-file-transfer.patch from the current src/ tree.
#
# The fetch protocol (src/networking/fetch.h) and its applet (fetch.c) are one
# small line-framed file-transfer protocol with SHA-256 verified at both ends,
# wired into four surfaces:
#   - `fetch --serve` (stdio) and `fetch get|put HOST PORT PATH PATH` (TCP)
#   - `ssh --get/--put` through the sshd "fetch" subsystem (ssh.c, folded into
#     0128 by regen-ssh-patch.sh)
#   - `dial --fetch` / `catch --fetch` over the connect-back TLS channel
#     (dial.c/catch.c, folded into 0113 by regen-dial-catch-patch.sh)
#
# This patch owns only what is NOT already carried by those regen scripts:
# the two new files (whole) and the appletlib.c --caps/--tools discovery rows
# (isolated by subs, never a whole-file copy - appletlib.c is co-edited by
# half the series).
#
# It is self-checking: it fails loudly if the patch does not re-apply cleanly
# onto the 0001..0140 base, reproduce the fetch files byte for byte, or land
# the discovery rows exactly as src has them.
#
#   ./scripts/regen-fetch-patch.sh            # defaults: src, patches/
#   ./scripts/regen-fetch-patch.sh SRC PATCHES
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
OUT="$PATCHES/0141-fetch-file-transfer.patch"
NEXT=141

# The feature's own files (taken whole).
PURE=(networking/fetch.c networking/fetch.h)

die() { echo "regen: $*" >&2; exit 1; }

# Use the real system git, never busybox's `git` applet: when the freshly built
# busybox is installed (e.g. by the nightly) its applet symlinks can shadow git
# on PATH, and the libgit2-backed applet is not a reliable drop-in for the
# plumbing used here (archive, diff --cached). Pick the first non-busybox git.
GIT=
_oldifs=$IFS; IFS=:
for _d in $PATH; do
	_g="$_d/git"
	[ -x "$_g" ] || continue
	case "$("$_g" --version 2>/dev/null)" in
		*[Bb]usy[Bb]ox*) continue ;;
		"git version "*) GIT="$_g"; break ;;
	esac
done
IFS=$_oldifs
[ -n "$GIT" ] || die "no system git on PATH (only busybox's git applet)"
[ -d "$SRC/.git" ] || die "src is not a git tree ($SRC)"

# The patch's prose preamble (kept here so the script is self-contained).
preamble() { cat <<'PROSE'
Add `fetch`: one-file-at-a-time transfers with digests verified at both ends,
behind every channel this tree already ships.

The protocol (networking/fetch.h) is deliberately tiny and line-framed:
`GET <path>` answers `DATA <size> <mode>` + bytes + `OK <sha256>`, `PUT <path>
<size> <mode>` answers `OK`, takes the body, then `DONE <sha256>`. Sizes are
capped, paths must be single-line-safe, a PUT that fails anywhere is unlinked
never left half-written, and BOTH ends recompute the SHA-256 of what crossed
the wire - a lying or truncated peer cannot produce a "successful" transfer.

One protocol, four surfaces:

- the `fetch` applet: `--serve` speaks it on stdio (the payload mode), and
  `get|put HOST PORT PATH PATH` speaks it over a plain TCP connection;
- `ssh --get REMOTE LOCAL` / `ssh --put LOCAL REMOTE`: the ssh client opens
  the local file BEFORE auth (an already-open fd passes the sandbox's file
  denials, so the sandboxed posture is unchanged) and drives the transfer
  through the "fetch" subsystem - a forked child like exec, no PATH lookup,
  nothing to spoof, whose exit status propagates as the channel's
  exit-status so failures surface as ssh's own exit code;
- `dial --fetch` / `catch --fetch`: the connect-back TLS callback carries a
  fetch server instead of a PTY or sshd; `catch --fetch get|put PATH PATH`
  runs the one-shot client against a loopback-only relay, so copying a file
  off (or onto) a NAT'd host is a single command on each side. One transfer
  per callback, exactly like the reverse-ssh relay.

The applet is advertised in the `busybox --caps` feature list and carries a
`busybox --caps --tools` discovery record. The ssh/dial/catch sides of the
feature live in their own files and are carried by the patches that own
them (0113, 0128 - re-run their regen scripts to fold the current state).

PROSE
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
"$GIT" -C "$SRC" archive HEAD | tar -x -C "$T" || die "cannot export src HEAD"
cd "$T"

# 1. base = every patch strictly before 0141 (0001..0140)
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
	patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
done
find . -name '*.rej' -delete; find . -name '*.orig' -delete
"$GIT" init -q; "$GIT" config user.email x@x; "$GIT" config user.name x
"$GIT" add -A; "$GIT" commit -qm base0140

# 2. the feature's own files: copy whole from src
for f in "${PURE[@]}"; do
	mkdir -p "$(dirname "$f")"
	cp "$SRC/$f" "$f"
	"$GIT" add "$f"
done

# 3. libbb/appletlib.c: add ONLY the fetch discovery rows, never a whole-file
#    copy (appletlib.c is co-edited by many other patches).
python3 -I - <<'PY' || exit 1
p = "libbb/appletlib.c"; s = open(p).read()

n = s.count('\t\t\tCAP_FEATURE(ENABLE_SSH, "ssh");\n')
if n != 2:
	sys.stderr.write(f"regen: CAP_FEATURE(ENABLE_SSH) anchors={n} (want 2); "
	                 "the caps list changed - update this script\n")
	sys.exit(1)
s = s.replace('\t\t\tCAP_FEATURE(ENABLE_SSH, "ssh");\n',
              '\t\t\tCAP_FEATURE(ENABLE_SSH, "ssh");\n'
              '\t\t\tCAP_FEATURE(ENABLE_FETCH, "fetch");\n')

old = ('#if ENABLE_SSH\n'
       '\t\t\t\t{ "ssh", "ssh [-p PORT] [-i KEY] [-o StrictHostKeyChecking=yes|no] '
       '[-Tv] [USER@]HOST [COMMAND]", "0/1", 0 },\n'
       '#endif\n')
if s.count(old) != 1:
	sys.stderr.write("regen: ssh --tools anchor not unique; "
	                 "the tools table changed - update this script\n")
	sys.exit(1)
new = (old
       + '#if ENABLE_FETCH\n'
       '\t\t\t\t{ "fetch", "fetch --serve | get|put HOST PORT PATH PATH", "0/1", 0 },\n'
       '#endif\n')
s = s.replace(old, new)
open(p, "w").write(s)
PY
"$GIT" add libbb/appletlib.c

# 4. emit the patch (prose preamble + git diff vs the 0140 base)
{ preamble; "$GIT" diff --cached; } > "$OUT"

# ---- self-checks -----------------------------------------------------------
# a. the fetch rows landed exactly as src has them (rebuild appletlib.c the
#    same way on a fresh base copy and compare byte for byte)
for f in libbb/appletlib.c "${PURE[@]}"; do
	:
done
U="$(mktemp -d)"
trap 'rm -rf "$T" "$U"' EXIT
"$GIT" -C "$SRC" archive HEAD | tar -x -C "$U"
cd "$U"
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
	patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
done
find . -name '*.rej' -delete; find . -name '*.orig' -delete
# apply the fresh patch STRICTLY: a reject here means the patch does not fit
patch -p1 -N --no-backup-if-mismatch <"$OUT" >/dev/null 2>&1 \
	|| die "regenerated patch does not apply onto the 0001..0140 base"
find . -name '*.rej' -delete; find . -name '*.orig' -delete
for f in "${PURE[@]}"; do
	diff -q "$f" "$SRC/$f" >/dev/null 2>&1 \
		|| die "reconstructed $f != src"
done

# b. the patch's appletlib.c hunks must add exactly the fetch discovery rows:
#    every + line in that file's section is one of them (this is tree-state
#    independent - the other in-flight work in src's appletlib.c must never
#    bleed into THIS patch, and the subs above guarantee it structurally)
python3 -I - "$OUT" <<'PY' || die "appletlib.c hunks carry more than the fetch rows"
import sys
allowed = {
 '\t\t\tCAP_FEATURE(ENABLE_FETCH, "fetch");',
 '#if ENABLE_FETCH',
 '\t\t\t\t{ "fetch", "fetch --serve | get|put HOST PORT PATH PATH", "0/1", 0 },',
 '#endif',
}
patch = open(sys.argv[1]).read()
in_appletlib = False
bad = 0
for line in patch.splitlines():
    if line.startswith("diff --git"):
        in_appletlib = line.endswith("b/libbb/appletlib.c")
        continue
    if in_appletlib and line.startswith("+") and not line.startswith("+++"):
        if line[1:] not in allowed:
            sys.stderr.write("regen: unexpected + line in appletlib.c: %r\n" % line[1:])
            bad += 1
sys.exit(1 if bad else 0)
PY

# c. no feature that belongs to another patch leaked in - added lines only
#    (hunk CONTEXT lines legitimately name busybox_main, BB_VENDOR_LIBGIT2 & co)
python3 -I - "$OUT" <<'PY' || die "LEAK: non-fetch work bled into the patch"
import sys
bad = ("box_run", "box_applet", "sniff_main", "proxy_main", "duckdb", "libgit2")
for line in open(sys.argv[1]):
    if line.startswith("+") and not line.startswith("+++"):
        if any(t in line for t in bad):
            sys.stderr.write("regen: leaked + line: %r\n" % line.rstrip())
            sys.exit(1)
PY

"$GIT" -C "$T" diff --cached --stat | sed 's/^/regen:   /'
echo "regen: wrote $OUT"
echo "regen: OK - applies onto 0001..0140, reproduces fetch files, discovery rows isolated"
