#!/bin/bash
# Regenerate patches/0113-dial-catch-connect-back-terminal.patch from the current
# src/ tree, isolating the dial/catch feature from the other in-flight work that
# shares the same files (box, the BSD/FreeBSD CA restructure, gzip).
#
# Why a script: src/ is gitignored and under active editing, so a hand-cut patch
# goes stale the moment dial/catch gains another option. Re-run this whenever you
# pause and want 0113 to reflect src again.
#
#   ./scripts/regen-dial-catch-patch.sh            # defaults: src, patches/
#   ./scripts/regen-dial-catch-patch.sh SRC PATCHES
#
# It is self-checking: it fails loudly if any non-dial/catch marker (box, freebsd,
# the BSD CA paths) leaks into the patch, or if the regenerated patch does not
# re-apply cleanly onto the 0001..0112 base and reproduce the dial/catch files.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
OUT="$PATCHES/0113-dial-catch-connect-back-terminal.patch"

# The feature's own files (taken whole) and the files it co-edits (isolated).
PURE=(networking/dial.c networking/catch.c networking/revterm.h include/bb_tls.h)

die() { echo "regen: $*" >&2; exit 1; }

# Use the real system git, never busybox's `git` applet: when the freshly built
# busybox is installed (e.g. by the nightly) its applet symlinks can shadow git
# on PATH, and the libgit2-backed applet is not a reliable drop-in for the
# plumbing used here (archive, diff --cached, and -- pathspec elsewhere). Pick
# the first non-busybox git on PATH.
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
Add `dial` and `catch`: a connect-back debug terminal for containers and
namespaces that can reach out but cannot be reached in — the NAT / egress-only
case where a forward shell is useless.

`dial` is a payload run inside the target: it opens one *outbound* TLS
connection to a `catch` listener, allocates a PTY for a program (default `sh`),
and bridges it back, so the operator gets an interactive terminal across NAT and
egress firewalls without any inbound port. `catch` is the operator side: it
listens (default `:8443`), puts the local terminal into raw mode, and bridges it
to the first payload that connects (`-L` keeps listening for more).

The channel is always authenticated and encrypted — there is no anonymous-shell
mode. The default is a shared passphrase keying a forward-secret TLS 1.2
ECDHE-PSK handshake (`-k` / `--key-file` / `$DIAL_KEY` / `$CATCH_KEY`); mutual
TLS with X.509 (up to TLS 1.3) is used instead when certificates are supplied
(`catch -f`, `dial --cacert`/`-n`, `--client-ca` to also verify the payload).
`dial` refuses to start without a credential and always verifies the operator in
cert mode. In passphrase mode the payload's PSK identity is recovered on the
verifier side (`bb_tls_peer_psk_identity`), so `catch` can log and allow-list
which payload connected. `dial -x` (or `$HTTPS_PROXY`) tunnels out through an
HTTP `CONNECT` proxy, and `--keepalive SEC` probes a half-open link so a wedged
session reconnects or exits instead of hanging silently. Window size is
propagated live (`SIGWINCH` -> framed resize -> `TIOCSWINSZ` on the remote PTY);
`-T` uses plain pipes and `-r` reconnects with backoff.

This is the openly-operated inverse of the covert `nc -e` backdoor removed by
the security-hardening patches: it authenticates both ends, encrypts the stream,
and spawns nothing without a key. Shared framing and the poll-driven bridge live
in `networking/revterm.h`; TLS-PSK support, plus the `bb_tls_fd` /
`bb_tls_pending` / `bb_tls_read_once` / `bb_tls_peer_psk_identity` accessors the
bridge and allow-list need, is added to `libbb/bb_tls.c` and `include/bb_tls.h`.
Both applets are wired in through their own `//config:` / `//applet:` /
`//kbuild:` / `//usage:` blocks, advertised in the `busybox --caps` feature list,
and carry a `busybox --caps --tools` discovery record so an agent can find the
contract without spawning `--help`.

PROSE
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
"$GIT" -C "$SRC" archive HEAD | tar -x -C "$T" || die "cannot export src HEAD"
cd "$T"

# 1. base = every patch strictly before 0113 (0001..0112)
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -ge 113 ] 2>/dev/null && continue
	patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
done
find . -name '*.rej' -delete; find . -name '*.orig' -delete
"$GIT" init -q; "$GIT" config user.email x@x; "$GIT" config user.name x
"$GIT" add -A; "$GIT" commit -qm base0112

# 2. pure dial/catch files: copy whole from src
for f in "${PURE[@]}"; do cp "$SRC/$f" "$f"; done

# 3. libbb/bb_tls.c: take src's file but revert the BSD CA-bundle restructure
#    (that change belongs with the BSD/FreeBSD support, not dial/catch).
python3 -I - "$SRC/libbb/bb_tls.c" <<'PY' || exit 1
import sys
s = open(sys.argv[1]).read()
subs = [
 # os_paths[] declaration: src wraps it in #if !defined(__APPLE__); base keeps
 # it unconditional with an #if/#else inside and a different decl order.
 ('#if !defined(__APPLE__)\n\tstatic const char *const os_paths[] = {\n'
  '\t\t"/etc/ssl/certs/ca-certificates.crt",\n\t\t"/etc/pki/tls/certs/ca-bundle.crt",\n'
  '\t\t"/etc/ssl/ca-bundle.pem",\n\t\t"/etc/ssl/cert.pem",\n'
  '\t\t"/usr/local/share/certs/ca-root-nss.crt",\n\t\t"/usr/local/etc/ssl/cert.pem",\n'
  '\t};\n\tunsigned i;\n#endif\n\tconst char *env_file, *env_dir;\n\tint r;\n',
  '\tstatic const char *const os_paths[] = {\n#if defined(__APPLE__)\n'
  '\t\t"/opt/homebrew/etc/ca-certificates/cert.pem",\n\t\t"/usr/local/etc/ca-certificates/cert.pem",\n'
  '\t\t"/etc/ssl/cert.pem",\n#else\n\t\t"/etc/ssl/certs/ca-certificates.crt",\n'
  '\t\t"/etc/pki/tls/certs/ca-bundle.crt",\n\t\t"/etc/ssl/ca-bundle.pem",\n\t\t"/etc/ssl/cert.pem",\n'
  '#endif\n\t};\n\tconst char *env_file, *env_dir;\n\tunsigned i;\n\tint r;\n'),
 # os_paths[] usage loop: src guards 3b+4 with #else .. #endif after darwin roots.
 ('\t\treturn 0;\n#else\n\t/* 3b. Standard OS CA bundles */',
  '\t\treturn 0;\n#endif\n\n\t/* 3b. Standard OS CA bundles */'),
 ('\t}\n#endif\n\n\tset_err(errbuf, errsz, "no CA trust bundle available", 0);',
  '\t}\n\n\tset_err(errbuf, errsz, "no CA trust bundle available", 0);'),
]
for old, new in subs:
    if s.count(old) != 1:
        sys.stderr.write("regen: bb_tls.c CA anchor not unique (count=%d); "
                         "the CA block changed - update this script\n" % s.count(old))
        sys.exit(1)
    s = s.replace(old, new)
open("libbb/bb_tls.c", "w").write(s)
PY

# 4. libbb/appletlib.c: add ONLY dial/catch to the feature list and the --tools
#    table (never box, never the __FreeBSD__ platform strings).
python3 -I - <<'PY' || exit 1
p = "libbb/appletlib.c"; s = open(p).read()
# feature flags after each duckdb CAP_FEATURE
out=[]; dk=0
for line in s.split("\n"):
    out.append(line)
    if line.strip() == 'CAP_FEATURE(ENABLE_DUCKDB, "duckdb");':
        ind = line[:len(line)-len(line.lstrip("\t"))]
        out.append(f'{ind}CAP_FEATURE(ENABLE_DIAL, "dial");')
        out.append(f'{ind}CAP_FEATURE(ENABLE_CATCH, "catch");'); dk+=1
s="\n".join(out)
assert dk==2, f"duckdb anchors={dk}"
# --tools rows after the git row
old=('\t\t\t\t{ "git", "git [-C DIR] [-c K=V] [--json] SUBCMD [ARGS...]", "0/1/2", 0 },\n#endif\n\t\t\t};')
new=('\t\t\t\t{ "git", "git [-C DIR] [-c K=V] [--json] SUBCMD [ARGS...]", "0/1/2", 0 },\n#endif\n'
     '#if ENABLE_DIAL\n\t\t\t\t{ "dial", "dial [-rvT] [-k SECRET|--key-file F] [-w SEC] [-x PROXY] [--cacert CA -n SNI] HOST[:PORT] [PROG [ARGS]]", "0/1", 0 },\n#endif\n'
     '#if ENABLE_CATCH\n\t\t\t\t{ "catch", "catch [-Lv] [-p PORT] [-b ADDR] [-k SECRET|--key-file F] [-f PEM|--cert C --tls-key K] [--client-ca CA]", "0/1", 0 },\n#endif\n\t\t\t};')
assert s.count(old)==1, f"tools anchor={s.count(old)}"
s=s.replace(old,new)
open(p,"w").write(s)
PY

# 5. emit the patch (prose preamble + git diff vs the 0112 base)
"$GIT" add -A
{ preamble; "$GIT" diff --cached; } > "$OUT"

# 6. self-checks
for bad in 'ENABLE_BOX' '"box"' '__FreeBSD__' 'freebsd' 'ca-root-nss' '/usr/local/share/certs'; do
	grep -q "$bad" "$OUT" && die "LEAK: '$bad' found in $OUT (non-dial/catch work bled in)"
done
V="$(mktemp -d)"; "$GIT" -C "$SRC" archive HEAD | tar -x -C "$V"
( cd "$V"
  for p in "$PATCHES"/0*.patch; do n="$(basename "$p")"; n="${n%%-*}"; [ "$n" -ge 113 ] 2>/dev/null && continue; patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1; done
  patch -p1 -N --no-backup-if-mismatch <"$OUT" >/dev/null 2>&1 || { echo "regen: 0113 does not apply onto base" >&2; exit 1; }
  find . -name '*.rej' -delete
  for f in networking/dial.c networking/catch.c networking/revterm.h include/bb_tls.h; do
     diff -q "$f" "$SRC/$f" >/dev/null 2>&1 || { echo "regen: reconstructed $f != src" >&2; exit 1; }
  done
) || { rm -rf "$V"; die "verification failed"; }
rm -rf "$V"

echo "regen: wrote $OUT"
"$GIT" diff --cached --stat | sed 's/^/regen:   /'
echo "regen: OK - applies onto 0001..0112 and reproduces dial/catch files; no box/bsd/freebsd leak"
