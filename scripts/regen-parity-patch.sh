#!/bin/bash
# Regenerate patches/0138-four-platform-test-parity.patch from the current src/.
#
# The fixes that took darwin, linux, freebsd and windows to a shared test pass
# (see CHANGELOG "four-platform test parity"). Unlike a new applet they edit
# shared files, so the patch is the diff of exactly these files against the
# 0001..0137 base; anything else in flight in src/ stays out (leak-checked).
#
#   ./scripts/regen-parity-patch.sh            # defaults: src, patches/
#   ./scripts/regen-parity-patch.sh SRC PATCHES
#
# Self-checking: it fails if the patch does not re-apply onto the base, if a
# whole file does not come out byte-for-byte equal to src, or if a graft file
# lost one of its marked hunks.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
NEXT=138
OUT="$PATCHES/0138-four-platform-test-parity.patch"

FILES=(
	archival/libarchive/unsafe_symlink_target.c
	coreutils/date.c
	coreutils/env.c
	coreutils/ln.c
	editors/vi.c
	findutils/grep.c
	include/libbb.h
	libbb/Kbuild.src
	libbb/re_ldfa.c
	libbb/win32_compat.c
	libbb/win32_regex.c
	libbb/xconnect.c
	libbb/xfuncs_printf.c
	miscutils/snapshot.c
	networking/catch.c
	networking/dial.c
	networking/ip.c
	networking/pscan.c
	networking/revterm.h
	networking/sniff.c
	miscutils/box_win32.c
	procps/procinfo.c
	runit/chpst.c
	coreutils/run.c
	coreutils/yes.c
	shell/ash.c
	shell/hush.c
	util-linux/hexdump_xxd.c
	win32/include/regex.h
)
# Files that also carry other in-flight work (the CLEAN_UP #if sweep, the win32
# ip port): only the hunks holding these markers are taken. "file|marker".
GRAFT=(
	"findutils/grep.c|The verdict is for the whole line"
	"libbb/xconnect.c|IPV6_V6ONLY"
	"libbb/xconnect.c|bb_unix_peer_name"
	"networking/ip.c|Darwin trims an all-zero netmask"
	"libbb/xfuncs_printf.c|BSD kernels refuse a destination"
	"shell/ash.c|the handshake pipe"
	"shell/ash.c|EOF once the reaper has let go"
	"miscutils/box_win32.c|the same \"key:\" column layout"
	"libbb/win32_compat.c|struct bb_reparse"
	"libbb/win32_compat.c|win32_ft_to_time"
	"libbb/win32_compat.c|the link itself, as POSIX lstat"
	"libbb/win32_compat.c|return win32_read_link(path, buf, bufsiz)"
	"libbb/win32_compat.c|Windows resolves a relative link target"
	"libbb/win32_compat.c|CreateSymbolicLinkA(linkpath, t, flags);"
	"libbb/win32_compat.c|POSIX realpath resolves symlinks"
	"libbb/win32_compat.c|PATH lookup as a POSIX shell does it"
	"libbb/win32_compat.c|win32_spawn_depth"
	"libbb/win32_compat.c|char found_buf[PATH_MAX];"
)
is_graft() { local g; for g in "${GRAFT[@]}"; do [ "${g%%|*}" = "$1" ] && return 0; done; return 1; }

die() { echo "regen: $*" >&2; exit 1; }

# Use the real system git, never busybox's `git` applet. When the freshly built
# busybox is installed (the nightly does this), its applet symlinks can put a
# `git` ahead of the system one on PATH, and that libgit2-backed applet does not
# support `--` pathspec filtering (the `git diff -- FILES` / `git checkout --
# FILES` this script relies on). Pick the first git on PATH whose --version is
# not busybox's; fail loudly if only the applet is present.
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
[ -n "$GIT" ] || die "no system git on PATH (only busybox's git applet, which lacks '--' pathspec support)"

[ -d "$SRC/.git" ] || die "src is not a git tree ($SRC)"
for p in "$PATCHES"/0"$NEXT"-*.patch; do
	[ -e "$p" ] && [ "$p" != "$OUT" ] && die "$p already uses number $NEXT"
done

preamble() {
	cat <<'PROSE'
Subject: [PATCH] four-platform test parity: darwin, linux, freebsd, windows

Fixes found by running every suite on all four targets (scripts/test-matrix.sh).

Correctness, every platform:
  grep      the fast path resumed a rejected line at hit+1 and took its line
            start from there: '^0$' "matched" the line "100" and printed "0".
  re_ldfa   transition rows were only built for the start state, so any
            pattern needing a second step gave up and fell back to regexec;
            the closure stack could overflow (a node is pushed per edge).
  xxd       -g0 divided by zero in the direct formatter.
  vi        -H printed its stderr usage before the buffered feature list.
  pscan     died of SIGPIPE probing a port that answered RST, before the
            buffered report reached a pipe; the BSDs report that RST as
            EPIPE/ECONNRESET, which now counts as closed (not a timeout).
  tar       deferred-link records were built with printf("%c", '\0'),
            which Windows cuts at the NUL: every such link got an empty
            target. Built by hand now.
  run       --pty clears IMAXBEL: FreeBSD rang the bell into the captured
            output whenever the input queue filled.
  snapshot  bin2hex() does not terminate; stack garbage made invalid JSON.
  hush      a heredoc whose pipe() returned the redirect's own fd as the write
            end lost its body.
  catch     input at EOF (catch </dev/null, a script piping commands in) tore
            the session down and lost output in flight; it now half-closes
            (RT_EOF) and keeps relaying until the payload ends.

Windows:
  regex     pcre2posix defines REG_EXTENDED as 0 and compiles PCRE: every -E
            was read as a BRE by grep's literal extractor ("7+" never matched)
            and every BRE was compiled as PCRE. libbb/win32_regex.c translates
            POSIX BRE/ERE (with the GNU escapes) to PCRE; REG_EXTENDED gets a
            bit of its own.
  hush      $(...) lost $0/$1.. and $$/$! (state passed to the child shell).
  run       group_cpu_ms through a Job object, so idle detection sees children.
  procinfo  --tree walks one process snapshot (5.8 s -> 0.25 s).
  date      %s %k %l %P are expanded before strftime (the CRT has none).
  spawn     walks PATH itself, so a "#!" script earlier in PATH wins over
            an .exe later, and runs it through its interpreter.
  hush      "X=2 cmd" passed the command word as an environment entry
            (argv_expanded already skips the assignments): every
            assignment prefix failed with EINVAL. The child now gets the
            process environment with the assignments on top.
  hush      takes ash's agent options (--format --timeout --max-bytes
            --capture-limit --timestamps --pty* --brief) where it is sh.
  env       -u VAR unsets on Windows (putenv("VAR") is ignored there).
  envdir    remembers the cwd by path on Windows (open(".") fails).
  ash       the watchdog child drops its inherited fds before the shell
            goes on: a short "sh -c" under run --pty could exit while the
            watchdog still held the pty, and FreeBSD revokes the terminal
            of an exiting session leader then, discarding unread output.
  run       the missing-command check agrees with the spawner: applet
            names (sh for C:/msys64/usr/bin/sh), .exe, ';' in PATH.
  links     readlink reads the reparse point (it returned the resolved
            path, and failed on links busybox made); lstat describes the
            link itself, dangling or not; symlink stores '\\' separators
            and judges "directory" from the link's directory; realpath
            resolves links; ln -r copes with drive letters and '\\'.

FreeBSD:
  sniff     BPF capture (cloning /dev/bpf); Linux names the missing privilege.
  xconnect  wildcard listeners are dual-stack (IPV6_V6ONLY defaults to 1).
  xsendto   EISCONN -> send() fallback, as on Darwin (tftpd).
  ip        a full 0.0.0.0 netmask is the default route.
  dial      posix_openpt: there is no /dev/ptmx.
  run       group_cpu_ms counts reaped children; idle_wait names sockets.

Linux and FreeBSD:
  procinfo, run  a connected unix socket names its peer's path (sock_diag on
            Linux, kinfo_file on FreeBSD), as Darwin always did.
PROSE
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
"$GIT" -C "$SRC" archive HEAD | tar -x -C "$T" || die "cannot export src HEAD"
cd "$T"

# 1. base = every patch before $NEXT
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
	patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
done
find . -name '*.rej' -delete; find . -name '*.orig' -delete
"$GIT" init -q; "$GIT" config user.email x@x; "$GIT" config user.name x
"$GIT" add -A; "$GIT" commit -qm base

# 2. overlay the listed files whole, then cut the graft files down to the
#    hunks holding their markers (git apply --recount fixes the offsets)
for f in "${FILES[@]}"; do
	[ -f "$SRC/$f" ] || die "missing $SRC/$f"
	mkdir -p "$(dirname "$f")"
	cp "$SRC/$f" "$f"
done
gfiles=()
for f in "${FILES[@]}"; do is_graft "$f" && gfiles+=("$f"); done
# -U1: one line of context keeps a change of ours out of a neighbour's hunk
# (-U0 would, but git apply --unidiff-zero misplaces pure insertions)
"$GIT" diff -U1 -- "${gfiles[@]}" > "$T/.graft.full"
"$GIT" checkout -q -- "${gfiles[@]}"
printf '%s\n' "${GRAFT[@]}" > "$T/.graft.markers"
python3 -I - "$T/.graft.full" "$T/.graft.markers" "$T/.graft.keep" <<'PY' || die "graft filter failed"
import sys, re
full, markers, out = sys.argv[1:4]
want = {}
for line in open(markers):
    f, m = line.rstrip("\n").split("|", 1)
    want.setdefault(f, []).append(m)
text = open(full).read()
res, found = [], set()
for fd in re.split(r'(?m)^(?=diff --git )', text):
    if not fd.strip():
        continue
    f = re.match(r'diff --git a/(\S+)', fd).group(1)
    parts = re.split(r'(?m)^(?=@@ )', fd)
    keep = [h for h in parts[1:] if any(m in h for m in want.get(f, []))]
    for m in want.get(f, []):
        if any(m in h for h in keep):
            found.add((f, m))
    if keep:
        res.append(parts[0] + "".join(keep))
missing = [(f, m) for f in want for m in want[f] if (f, m) not in found]
if missing:
    sys.exit("graft markers not found: %r" % missing)
open(out, "w").write("".join(res))
PY
"$GIT" apply --recount "$T/.graft.keep" || die "graft hunks do not apply onto the base"

# 3. emit
"$GIT" add -A
{ preamble; echo; "$GIT" diff --cached; } > "$OUT"
touched="$(grep -E '^diff --git ' "$OUT" | sed -E 's#^diff --git a/([^ ]+) .*#\1#' | sort)"
extra="$(comm -23 <(echo "$touched") <(printf '%s\n' "${FILES[@]}" | sort))"
[ -z "$extra" ] || die "LEAK: patch touches unlisted files: $extra"

# 4. self-check on a fresh base: whole files reproduce src byte-for-byte; a
#    graft file must differ from src only by hunks without our markers
V="$(mktemp -d)"; "$GIT" -C "$SRC" archive HEAD | tar -x -C "$V"
( cd "$V"
  for p in "$PATCHES"/0*.patch; do n="$(basename "$p")"; n="${n%%-*}"; [ "$n" -ge "$NEXT" ] 2>/dev/null && continue; patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1; done
  find . -name '*.rej' -delete
  patch -p1 -N --no-backup-if-mismatch <"$OUT" >/dev/null || { echo "regen: patch does not apply onto base" >&2; exit 1; }
  for f in "${FILES[@]}"; do
     if is_graft "$f"; then
        for g in "${GRAFT[@]}"; do
           [ "${g%%|*}" = "$f" ] || continue
           grep -qF "${g#*|}" "$f" || { echo "regen: $f lost its graft (${g#*|})" >&2; exit 1; }
        done
        rest="$(diff "$f" "$SRC/$f" | grep -cE '^[<>]')"
        echo "regen: $f: $rest line(s) of other in-flight work left out" >&2
     else
        cmp -s "$f" "$SRC/$f" || { echo "regen: reconstructed $f != src" >&2; exit 1; }
     fi
  done
) || { rm -rf "$V"; die "verification failed"; }
rm -rf "$V"

echo "regen: wrote $OUT"
"$GIT" diff --cached --stat | sed 's/^/regen:   /'
