#!/bin/bash
# Regenerate patches/0144-networking-throughput-and-body-integrity.patch from
# the current src/ tree.
#
#   ./scripts/regen-netperf-patch.sh            # defaults: src, patches/
#   ./scripts/regen-netperf-patch.sh SRC PATCHES
#
# Owns, whole, the files this work changed on top of 0001..0143:
#   include/bb_http.h, networking/http.c, networking/curl_applet.c,
#   networking/wget.c, networking/proxy.c, libbb/bb_tls.c
# (sntp is not here: the sntp applet itself has not landed in any patch yet;
# its throughput/accuracy rewrite rides with whoever lands it.)
#
# Self-checking: fails loudly unless the patch re-applies onto the 0001..0143
# base and reproduces every owned file byte for byte, and unless no added line
# carries another feature's markers.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/src}"
PATCHES="${2:-$ROOT/patches}"
OUT="$PATCHES/0144-networking-throughput-and-body-integrity.patch"
NEXT=144
FILES="include/bb_http.h networking/http.c networking/curl_applet.c networking/wget.c networking/proxy.c libbb/bb_tls.c"

die() { echo "regen: $*" >&2; exit 1; }
[ -d "$SRC/.git" ] || die "src is not a git tree ($SRC)"
# the system git, never the busybox applet (no `--` pathspec there)
GIT=""
for g in /usr/bin/git /opt/homebrew/bin/git /usr/local/bin/git; do
	[ -x "$g" ] && "$g" --version 2>/dev/null | grep -q '^git version' && { GIT="$g"; break; }
done
[ -n "$GIT" ] || die "need a system git"

preamble() { cat <<'PROSE'
Networking throughput and body integrity: curl streams, curl and wget reuse
connections, proxy splices, and a body that is not all there is never
reported as success.

curl/http (one engine, networking/http.c):
- The response body is decoded incrementally (a streaming RFC 9112 chunked
  decoder: 1*HEXDIG sizes only, CRLF after each chunk enforced, trailers
  consumed) and, through a new optional sink (bb_http_set_sink), written to
  its destination as it arrives. curl -o / stdout therefore has no size
  limit and holds ~3 MB however large the file: before this, every body was
  buffered, the buffer stopped growing at 64 MiB, and `curl -o` of a larger
  file silently wrote the first 64 MiB and exited 0. curl buffers only what
  it must see whole: a redirect it follows, a 5xx it retries, a -f error,
  a gzip body to inflate.
- Completeness is checked: short of Content-Length, cut or malformed
  chunking, no last chunk, or two Content-Lengths that disagree set
  resp.partial; bytes past Content-Length are not body. curl exits 18
  (partial), 23 (write failed) or 63 (buffered body over 64 MiB); http
  fails with a message and reports "complete" in its JSON.
- curl has no total time limit unless -m is given (it had a hidden 30 s
  one, which cut off any large download slower than ~30 MB/s); without -m a
  stalled server still fails after 30 s to connect or 30 s of silence.
  --connect-timeout now bounds the connect alone instead of aliasing -m.
- The engine's own non-blocking connect gets tcp_nodelay() (0143's helper;
  this connect does not go through xconnect_stream).
- curl takes several URLs (before this only the first was fetched and the
  rest were silently dropped); -o FILE / -O pair with URLs in order, the
  rest go to stdout, and the last failure is the exit code.
- Keep-alive (bb_http_set_keepalive, used by curl): one idle connection is
  cached per scheme/host/port/proxy/TLS options and reused only after a
  response that provably ended where it said -- HTTP/1.1, no "Connection:
  close", a length or last chunk, nothing read past it, no timeout. A cached
  connection the server closed while idle (no response byte) is retried
  once on a fresh one.

wget:
- A chunk-size line must be 1*HEXDIG then only an extension or blanks.
  strtoul() alone accepted garbage as a 0-size final chunk on musl/glibc
  (only Darwin sets errno there), so a hostile chunked body was reported as
  success.
- "wget URL1 URL2..." keeps the connection to an origin open for the next
  URL (HTTP and HTTPS, not through a proxy) under the same rules: HTTP/1.1,
  no "Connection: close", a known end, chunk trailers eaten, and nothing
  left in stdio's read-ahead or the socket. An idle connection the server
  closed is retried on a new one. 204 is bodiless (it was read to EOF).

Linux TCP_QUICKACK after each request (http.c, wget.c, and libbb's TLS
relay right after it writes): a server without TCP_NODELAY that answers in
two small writes -- TLS 1.3 session tickets then the response, or headers
then body -- holds the second for the client's 40 ms delayed ACK. Sending
re-enters delayed-ACK mode, so it is re-armed after every write.

proxy: 256 KiB heap relay buffers per direction (was 32 KiB), tcp_nodelay()
on both legs, and on Linux a zero-copy splice() relay through a 1 MiB pipe;
-u's first-line capture peeks (MSG_PEEK) so it costs no copy.

Measured over loopback (scripts/bench-net-throughput.sh, 512 MiB, best of 5):
  download to file   darwin: curl 5.4 GB/s, wget 4.1 vs /usr/bin/curl 1.4
                     linux:  curl 4.6 GB/s, wget 4.4 vs curl 8.23 4.0
  proxy relay        darwin: 3.7-3.9 GB/s vs a hand-tuned C relay 3.3
                     linux:  10.6-11.0 GB/s vs the same relay using splice 10.4-10.8
  20 URLs, one origin (keep-alive), linux, server without TCP_NODELAY:
                     http  curl 9-12 ms, wget 9-13 vs curl 8.23 787 ms
                     https curl 19-28 ms, wget 18-22 vs curl 8.23 831 ms
  one HTTPS GET, linux, TLS 1.3 server without TCP_NODELAY:
                     curl 6.2-6.4 ms, wget 6.1-6.7 vs curl 8.23 46.5-47.1 ms
  20 URLs, darwin:   http curl 18-21 ms, wget 18-21 vs /usr/bin/curl 25-29
                     https curl 25 ms, wget 21-23 vs /usr/bin/curl 27-29
tests/net-curl-hostile.py (29 cases, run by tests/net-tools.sh) pins every
exit code and body; the pre-change binary fails 13 of the first 21.
tests/net-wget-hostile.py adds 7 multi-URL cases (connection counts, junk
after a body, HTTP/1.0, Connection: close, 204, idle close).

PROSE
}

T="$(mktemp -d)"; U="$(mktemp -d)"; trap 'rm -rf "$T" "$U"' EXIT
base() {	# $1 = dir: src HEAD + every patch before $NEXT
	"$GIT" -C "$SRC" archive HEAD | tar -x -C "$1" || die "cannot export src HEAD"
	( cd "$1"
	  for p in "$PATCHES"/0*.patch; do
		n="$(basename "$p")"; n="${n%%-*}"
		[ "$n" -ge "$NEXT" ] 2>/dev/null && continue
		patch -p1 -N --no-backup-if-mismatch <"$p" >/dev/null 2>&1
	  done
	  find . -name '*.rej' -delete; find . -name '*.orig' -delete )
}

base "$T"
cd "$T"
"$GIT" init -q; "$GIT" config user.email x@x; "$GIT" config user.name x
"$GIT" add -A; "$GIT" commit -qm base
for f in $FILES; do
	[ -f "$f" ] || die "$f is not in the 0001..0143 base"
	cp "$SRC/$f" "$f"
	"$GIT" add "$f"
done
"$GIT" diff --cached --quiet && die "no delta: nothing to write"
{ preamble; "$GIT" diff --cached; } > "$OUT"

# ---- self-checks -----------------------------------------------------------
base "$U"
cd "$U"
patch -p1 -N --no-backup-if-mismatch <"$OUT" >/dev/null 2>&1 \
	|| die "regenerated patch does not apply onto the 0001..0143 base"
for f in $FILES; do
	cmp -s "$f" "$SRC/$f" || die "reconstructed $f != src"
done
python3 -I - "$OUT" <<'PY' || die "LEAK: another feature's markers in added lines"
import sys
bad = ("sntp", "dnsq", "sniff_main", "box_run", "duckdb", "libgit2", "ssh_main")
for line in open(sys.argv[1]):
    if line.startswith("+") and not line.startswith("+++"):
        if any(t in line for t in bad):
            sys.stderr.write("regen: leaked + line: %r\n" % line.rstrip())
            sys.exit(1)
PY

"$GIT" -C "$T" diff --cached --stat | sed 's/^/regen:   /'
echo "regen: wrote $OUT"
echo "regen: OK - applies onto 0001..0143 and reproduces $FILES"
# later patches must still apply on top
cd "$U"
for p in "$PATCHES"/0*.patch; do
	n="$(basename "$p")"; n="${n%%-*}"
	[ "$n" -gt "$NEXT" ] 2>/dev/null || continue
	for f in $FILES; do
		grep -q "^+++ b/$f\$" "$p" && die "$(basename "$p") also edits $f: regenerate it on top of this one"
	done
done
echo "regen: OK - no later patch edits these files"
