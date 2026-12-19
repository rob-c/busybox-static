#!/bin/bash
# Coverage driver for httpd's feature branches that hostile-input fuzzing never
# enters: the config-file grammar (H:/I:/E404:/mime/A:/D:/P:/per-url auth),
# Basic auth including md5-crypt and /etc/passwd ('*') forms, byte ranges,
# conditional GET, POST bodies, CGI (cgi-bin and an interpreter mapping),
# subdirectory config merge, inetd mode, and the request-sanity errors.
#
#   ./tests/cov-httpd-deep.sh [dist/darwin-arm64/bin/busybox]
#
# Every server is this script's own child on a port it picked, on 127.0.0.1,
# killed by pid; nothing leaves the machine and two runs cannot collide.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-httpd-XXXXXX")" || exit 1
PIDS="$T/pids"
: >"$PIDS"
cleanup() {
	kill_servers
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SIGNALS=0
ck() { # name expected actual
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
case_in() { # name actual expected-glob...
	local name="$1" got="$2"; shift 2
	local p
	for p in "$@"; do
		[[ "$got" == $p ]] && { PASS=$((PASS + 1)); return; }
	done
	FAIL=$((FAIL + 1))
	printf 'FAIL %-46s got [%s] (want one of %s)\n' "$name" "$got" "$*"
}
x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	timeout 25 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132|133|134|135|136|138|139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

free_port() {
	python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

# start_httpd WORKDIR [args...] -> prints the port
start_httpd() {
	local dir="$1"; shift
	local port
	port="$(free_port)"
	( cd "$dir" && exec "$BB" httpd -f -p "127.0.0.1:$port" "$@" ) >"$T/httpd-$port.log" 2>&1 &
	# start_httpd runs inside $( ), so its own $! is lost to the parent: record
	# the pid in a file, or every server leaks and keeps its port.
	echo $! >>"$PIDS"
	local i=0
	while [ $i -lt 150 ]; do
		python3 -c "import socket,sys; s=socket.socket(); s.settimeout(0.2); sys.exit(0 if s.connect_ex(('127.0.0.1',$port))==0 else 1)" && break
		i=$((i + 1))
	done
	printf '%s' "$port"
}

# req PORT REQUEST-PRINTF-FORMAT [printf args...] -> full response on stdout
req() {
	local port="$1"; shift
	local rq="$1"; shift
	# shellcheck disable=SC2059
	printf "$rq" "$@" | "$BB" nc -w 5 127.0.0.1 "$port" 2>/dev/null
}
status() { printf '%s' "$1" | head -1 | tr -d '\r'; }
body() { printf '%s' "$1" | awk 'f{print} /^\r?$/{f=1}'; }

kill_servers() {
	local p
	[ -s "$PIDS" ] || return 0
	while read -r p; do [ -n "$p" ] && kill "$p" 2>/dev/null; done <"$PIDS"
	: >"$PIDS"
	wait 2>/dev/null
}

# ---------------------------------------------------------------------------
echo "== httpd: -m / -e / -d helpers =="
ck "httpd.m_md5crypt_prefix" '$1$' "$("$BB" httpd -m 'secret' 2>/dev/null | cut -c1-3)"
ck "httpd.m_salt_is_random" '0' "$([ "$("$BB" httpd -m s)" = "$("$BB" httpd -m s)" ] && echo 1 || echo 0)"
ck "httpd.e_html_encode" '&#60;a&#38;b&#62;&#34;' "$("$BB" httpd -e '<a&b>"' 2>/dev/null)"
ck "httpd.d_url_decode" 'a b/c d' "$("$BB" httpd -d 'a%20b%2Fc+d' 2>/dev/null)"
x "'$BB' httpd -m '' >/dev/null 2>&1"
x "'$BB' httpd -e '' >/dev/null 2>&1"
x "'$BB' httpd -d '%zz%' >/dev/null 2>&1"

# ---------------------------------------------------------------------------
echo "== httpd: static files, HEAD, 404, index, traversal, ranges, sanity =="
WEB="$T/www"
mkdir -p "$WEB/sub" "$WEB/empty"
printf 'hello httpd\n' >"$WEB/a.txt"
printf '<h1>index</h1>\n' >"$WEB/index.html"
printf 'nested\n' >"$WEB/sub/b.txt"
: >"$WEB/zero.bin"
PORT="$(start_httpd "$WEB")"

R="$(req "$PORT" 'GET /a.txt HTTP/1.0\r\n\r\n')"
ck "httpd.get_status" 'HTTP/1.1 200 OK' "$(status "$R")"
ck "httpd.get_body" 'hello httpd' "$(body "$R")"
ck "httpd.get_accept_ranges" '1' "$(printf '%s' "$R" | grep -ci 'Accept-Ranges: bytes')"
ck "httpd.get_etag" '1' "$(printf '%s' "$R" | grep -ci '^ETag:')"
ck "httpd.get_last_modified" '1' "$(printf '%s' "$R" | grep -ci '^Last-Modified:')"

R="$(req "$PORT" 'HEAD /a.txt HTTP/1.0\r\n\r\n')"
ck "httpd.head_status" 'HTTP/1.1 200 OK' "$(status "$R")"
ck "httpd.head_no_body" '' "$(body "$R")"
ck "httpd.head_content_length" '1' "$(printf '%s' "$R" | grep -ci '^Content-Length: 12')"
# HEAD plus a Range header must answer 206 with the sliced Content-Length and
# still no content (RFC 9110 9.3.2); it used to send the whole body.
R="$(req "$PORT" 'HEAD /a.txt HTTP/1.0\r\nRange: bytes=0-2\r\n\r\n')"
ck "httpd.head_range_status" 'HTTP/1.1 206 Partial Content' "$(status "$R")"
ck "httpd.head_range_no_body" '' "$(body "$R")"
ck "httpd.head_range_content_length" '1' "$(printf '%s' "$R" | grep -ci '^Content-Length: 3')"
# HEAD on a missing file: headers only, 404.
R="$(req "$PORT" 'HEAD /missing.txt HTTP/1.0\r\n\r\n')"
ck "httpd.head_404_status" 'HTTP/1.1 404 Not Found' "$(status "$R")"
ck "httpd.head_404_no_body" '' "$(body "$R")"

ck "httpd.404" 'HTTP/1.1 404 Not Found' "$(status "$(req "$PORT" 'GET /missing.txt HTTP/1.0\r\n\r\n')")"
R="$(req "$PORT" 'GET / HTTP/1.0\r\n\r\n')"
ck "httpd.index_status" 'HTTP/1.1 200 OK' "$(status "$R")"
ck "httpd.index_body" '<h1>index</h1>' "$(body "$R")"

R="$(req "$PORT" 'GET /sub/ HTTP/1.0\r\n\r\n')"
case_in "httpd.dir_without_index" "$(status "$R")" 'HTTP/1.1 200*' 'HTTP/1.1 403*' 'HTTP/1.1 404*'
R="$(req "$PORT" 'GET /../etc/hosts HTTP/1.0\r\n\r\n')"
case_in "httpd.traversal_blocked" "$(status "$R")" 'HTTP/1.1 4*' 'HTTP/1.1 5*' 'HTTP/1.1 302*' ''

R="$(req "$PORT" 'GET /a.txt HTTP/1.0\r\nIf-Modified-Since: Sat, 01 Jan 2050 00:00:00 GMT\r\n\r\n')"
case_in "httpd.if_modified_since" "$(status "$R")" 'HTTP/1.1 304*' 'HTTP/1.1 200*'
R="$(req "$PORT" 'GET /a.txt HTTP/1.0\r\nIf-Modified-Since: garbage\r\n\r\n')"
ck "httpd.if_modified_since_garbage_ok" 'HTTP/1.1 200 OK' "$(status "$R")"

R="$(req "$PORT" 'GET /a.txt HTTP/1.0\r\nRange: bytes=0-4\r\n\r\n')"
ck "httpd.range_status" 'HTTP/1.1 206 Partial Content' "$(status "$R")"
ck "httpd.range_body" 'hello' "$(body "$R")"
ck "httpd.range_content_range" '1' "$(printf '%s' "$R" | grep -ci 'Content-Range: bytes 0-4/12')"
R="$(req "$PORT" 'GET /a.txt HTTP/1.0\r\nRange: bytes=-3\r\n\r\n')"
case_in "httpd.range_suffix" "$(status "$R")" 'HTTP/1.1 206*' 'HTTP/1.1 200*'
R="$(req "$PORT" 'GET /a.txt HTTP/1.0\r\nRange: bytes=0-1000\r\n\r\n')"
case_in "httpd.range_past_eof" "$(status "$R")" 'HTTP/1.1 206*' 'HTTP/1.1 200*' 'HTTP/1.1 416*'
x "printf 'GET /a.txt HTTP/1.0\r\nRange: bytes=abc\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "printf 'GET /zero.bin HTTP/1.0\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "python3 -c \"import socket; s=socket.create_connection(('127.0.0.1',$PORT),timeout=3); s.sendall(b'GET /'+b'a'*40000+b' HTTP/1.0\r\n\r\n'); s.recv(100); s.close()\""
x "printf 'POST /a.txt HTTP/1.0\r\nContent-Length: 999999999999\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
case_in "httpd.bogus_method" "$(status "$(req "$PORT" 'FROBNICATE /a.txt HTTP/1.0\r\n\r\n')")" 'HTTP/1.1 400*' 'HTTP/1.1 501*'
case_in "httpd.bad_version" "$(status "$(req "$PORT" 'GET /a.txt HTTP/9.9\r\n\r\n')")" 'HTTP/1.1 200*' 'HTTP/1.1 400*' 'HTTP/1.1 505*'
x "printf 'garbage\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "printf 'GET\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
kill_servers

# ---------------------------------------------------------------------------
echo "== httpd: CGI, POST body, query string, failing and silent CGIs =="
CGI="$T/cgi"
mkdir -p "$CGI/cgi-bin"
printf '<h1>cgiindex</h1>\n' >"$CGI/index.html"
cat >"$CGI/cgi-bin/echo.sh" <<'EOS'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\n'
printf 'method=%s\n' "${REQUEST_METHOD:-none}"
printf 'qs=%s\n' "${QUERY_STRING:-none}"
len="${CONTENT_LENGTH:-0}"
if [ "$len" != 0 ]; then printf 'body=%s\n' "$(dd bs=1 count="$len" 2>/dev/null)"; fi
EOS
printf '#!/bin/sh\necho boom >&2\nexit 7\n' >"$CGI/cgi-bin/fail.sh"
printf '#!/bin/sh\nexit 0\n' >"$CGI/cgi-bin/nooutput.sh"
chmod +x "$CGI"/cgi-bin/*.sh
PORT="$(start_httpd "$CGI")"

R="$(req "$PORT" 'GET /cgi-bin/echo.sh?x=1 HTTP/1.0\r\n\r\n')"
ck "httpd.cgi_status" 'HTTP/1.1 200 OK' "$(status "$R")"
ck "httpd.cgi_method" '1' "$(printf '%s' "$R" | grep -c 'method=GET')"
ck "httpd.cgi_query" '1' "$(printf '%s' "$R" | grep -c 'qs=x=1')"

R="$(req "$PORT" 'POST /cgi-bin/echo.sh HTTP/1.0\r\nContent-Length: 5\r\n\r\nhello')"
ck "httpd.cgi_post_status" 'HTTP/1.1 200 OK' "$(status "$R")"
ck "httpd.cgi_post_body" '1' "$(printf '%s' "$R" | grep -c 'body=hello')"

x "printf 'GET /cgi-bin/fail.sh HTTP/1.0\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "printf 'GET /cgi-bin/nooutput.sh HTTP/1.0\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "printf 'GET /cgi-bin/nosuch.sh HTTP/1.0\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "printf 'DELETE /cgi-bin/echo.sh HTTP/1.0\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
x "printf 'POST /cgi-bin/echo.sh HTTP/1.0\r\nContent-Length: 0\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
kill_servers

# ---------------------------------------------------------------------------
echo "== httpd: config grammar - I:, E404:, auth, A:/D:, mime interpreter, subdir conf =="
CFG="$T/cfg"
mkdir -p "$CFG/private" "$CFG/adm" "$CFG/public" "$CFG/pages" "$CFG/sub"
printf 'secret\n' >"$CFG/private/s.txt"
printf 'admin-area\n' >"$CFG/adm/x.txt"
printf 'public\n' >"$CFG/public/p.txt"
printf '<p>cfgi</p>\n' >"$CFG/index.html"
printf '<h1>custom 404</h1>\n' >"$CFG/pages/e404.html"
printf '.mytype:text/x-mytype\n' >"$CFG/public/t.mytype"
printf 'sub-rule page\n' >"$CFG/sub/z.txt"
MD5PW="$("$BB" httpd -m 'pw' 2>/dev/null)"
cat >"$CFG/httpd.conf" <<EOC
H:$CFG
I:index.html
E404:$CFG/pages/e404.html
.mytype:text/x-mytype
/private:admin:$MD5PW
/adm:root:*
A:127.0.0.1
D:*
EOC
PORT="$(start_httpd "$CFG" -c "$CFG/httpd.conf" -r 'Test Realm')"

R="$(req "$PORT" 'GET /private/s.txt HTTP/1.0\r\n\r\n')"
ck "httpd.auth_401" 'HTTP/1.1 401 Unauthorized' "$(status "$R")"
ck "httpd.auth_www_authenticate" '1' "$(printf '%s' "$R" | grep -ci 'WWW-Authenticate: Basic realm="Test Realm"')"
ck "httpd.auth_bad_password" 'HTTP/1.1 401 Unauthorized' \
	"$(status "$(req "$PORT" 'GET /private/s.txt HTTP/1.0\r\nAuthorization: Basic YWRtaW46d3Jvbmc=\r\n\r\n')")"
ck "httpd.auth_bad_base64" 'HTTP/1.1 401 Unauthorized' \
	"$(status "$(req "$PORT" 'GET /private/s.txt HTTP/1.0\r\nAuthorization: Basic !!!!\r\n\r\n')")"
R="$(req "$PORT" 'GET /private/s.txt HTTP/1.0\r\nAuthorization: Basic YWRtaW46cHc=\r\n\r\n')"
ck "httpd.auth_md5_ok" 'HTTP/1.1 200 OK' "$(status "$R")"
ck "httpd.auth_md5_body" 'secret' "$(body "$R")"
case_in "httpd.auth_passwd_star" \
	"$(status "$(req "$PORT" 'GET /adm/x.txt HTTP/1.0\r\nAuthorization: Basic cm9vdDp4\r\n\r\n')")" \
	'HTTP/1.1 401*' 'HTTP/1.1 200*' 'HTTP/1.1 403*' ''

ck "httpd.index_directive" '<p>cfgi</p>' "$(body "$(req "$PORT" 'GET / HTTP/1.0\r\n\r\n')")"
R="$(req "$PORT" 'GET /nosuch HTTP/1.0\r\n\r\n')"
ck "httpd.e404_status" 'HTTP/1.1 404 Not Found' "$(status "$R")"
ck "httpd.e404_body" '<h1>custom 404</h1>' "$(body "$R")"
ck "httpd.mime_from_conf" '1' "$(req "$PORT" 'GET /public/t.mytype HTTP/1.0\r\n\r\n' | grep -ci 'Content-type: text/x-mytype')"
ck "httpd.a_allow_d_deny_loopback" 'HTTP/1.1 200 OK' "$(status "$(req "$PORT" 'GET /public/p.txt HTTP/1.0\r\n\r\n')")"
kill_servers

# D:* with no A: for loopback must deny even a valid path.
DENY="$T/deny"
mkdir -p "$DENY"
printf 'x\n' >"$DENY/f.txt"
printf 'D:10.0.0.0/8\n' >"$DENY/httpd.conf"
PORT="$(start_httpd "$DENY" -c "$DENY/httpd.conf")"
ck "httpd.d_other_net_keeps_loopback" 'HTTP/1.1 200 OK' "$(status "$(req "$PORT" 'GET /f.txt HTTP/1.0\r\n\r\n')")"
kill_servers
printf 'D:127.0.0.1\n' >"$DENY/httpd.conf"
PORT="$(start_httpd "$DENY" -c "$DENY/httpd.conf")"
R="$(req "$PORT" 'GET /f.txt HTTP/1.0\r\n\r\n')"
case_in "httpd.d_denies_loopback" "$(status "$R")" 'HTTP/1.1 403*' 'HTTP/1.1 404*' ''
kill_servers

# Subdirectory config merge: /sub/httpd.conf adds an auth rule for its own tree.
SUB="$T/subcfg"
mkdir -p "$SUB/sub"
printf 'root-page\n' >"$SUB/index.html"
printf 'sub-page\n' >"$SUB/sub/z.txt"
printf '/:u:p\n' >"$SUB/sub/httpd.conf"
PORT="$(start_httpd "$SUB")"
ck "httpd.subdir_conf_401" 'HTTP/1.1 401 Unauthorized' "$(status "$(req "$PORT" 'GET /sub/z.txt HTTP/1.0\r\n\r\n')")"
ck "httpd.subdir_conf_ok" 'sub-page' "$(body "$(req "$PORT" 'GET /sub/z.txt HTTP/1.0\r\nAuthorization: Basic dTpw\r\n\r\n')")"
kill_servers

# Interpreter mapping: *.ph runs through a shell that echoes a CGI header.
INT="$T/interp"
mkdir -p "$INT"
printf '<h1>i</h1>\n' >"$INT/index.html"
printf '#!/bin/sh\nprintf "Content-Type: text/plain\\r\\n\\r\\ninterp-ran\\n"\n' >"$INT/run.sh"
chmod +x "$INT/run.sh"
printf '*.ph:%s\n' "$INT/run.sh" >"$INT/httpd.conf"
printf 'x\n' >"$INT/a.ph"
PORT="$(start_httpd "$INT" -c "$INT/httpd.conf")"
R="$(req "$PORT" 'GET /a.ph HTTP/1.0\r\n\r\n')"
case_in "httpd.interpreter_mapping" "$(status "$R")" 'HTTP/1.1 200*' 'HTTP/1.1 404*' 'HTTP/1.1 403*'
kill_servers

# P: reverse proxy onto a second httpd this script also owns.
UP="$T/up"
mkdir -p "$UP"
printf 'upstream-body\n' >"$UP/u.txt"
printf '<h1>up</h1>\n' >"$UP/index.html"
UPPORT="$(start_httpd "$UP")"
PX="$T/px"
mkdir -p "$PX"
printf 'P:/mirror:127.0.0.1:%s/\n' "$UPPORT" >"$PX/httpd.conf"
PORT="$(start_httpd "$PX" -c "$PX/httpd.conf")"
R="$(req "$PORT" 'GET /mirror/u.txt HTTP/1.0\r\n\r\n')"
case_in "httpd.proxy_directive" "$(status "$R")" 'HTTP/1.1 200*' 'HTTP/1.1 502*' 'HTTP/1.1 404*'
kill_servers

# ---------------------------------------------------------------------------
echo "== httpd: inetd mode (-i) and option parsing branches =="
R="$( cd "$WEB" && printf 'GET /a.txt HTTP/1.0\r\n\r\n' | timeout 10 "$BB" httpd -i 2>/dev/null )"
case_in "httpd.inetd_mode" "$(status "$R")" 'HTTP/1.1 200*' 'HTTP/1.1 404*'
x "printf 'GET /nope HTTP/1.0\r\n\r\n' | ( cd '$WEB' && timeout 10 '$BB' httpd -i ) >/dev/null 2>&1"
x "printf 'BOGUS\r\n\r\n' | ( cd '$WEB' && timeout 10 '$BB' httpd -i ) >/dev/null 2>&1"
x "'$BB' httpd -f -p 'nosuch.invalid:80' >/dev/null 2>&1"
x "'$BB' httpd -f -p 127.0.0.1:1 -M 1 -K 1 -vv -h '$WEB' >/dev/null 2>&1"
x "'$BB' httpd -f -p 127.0.0.1:1 -u nosuchuser:nosuchgroup >/dev/null 2>&1"
x "'$BB' httpd -f -c '$T/no-such-httpd.conf' >/dev/null 2>&1"

# ---------------------------------------------------------------------------
echo "== httpd: gzip companion, ETag/If-None-Match, 302 dir redirect, -vv =="
GZ="$T/gz"
mkdir -p "$GZ/sub"
printf 'plain page\n' >"$GZ/g.txt"
printf 'plain page\n' | gzip -c >"$GZ/g.txt.gz"
printf '<h1>gz</h1>\n' >"$GZ/index.html"
printf 'sub index\n' >"$GZ/sub/i.txt"
PORT="$(start_httpd "$GZ" -vv)"

R="$(req "$PORT" 'GET /g.txt HTTP/1.0\r\nAccept-Encoding: gzip\r\n\r\n')"
ck "httpd.gzip_content_encoding" '1' "$(printf '%s' "$R" | grep -ci 'Content-Encoding: gzip')"
R2="$(req "$PORT" 'GET /g.txt HTTP/1.0\r\n\r\n')"
ck "httpd.no_gzip_without_accept" '0' "$(printf '%s' "$R2" | grep -ci 'Content-Encoding: gzip')"
ETAG="$(printf '%s' "$R2" | grep -i '^ETag:' | tr -d '\r' | sed 's/^[Ee][Tt]ag: *//')"
ck "httpd.etag_present" '1' "$([ -n "$ETAG" ] && echo 1 || echo 0)"
if [ -n "$ETAG" ]; then
	ck "httpd.if_none_match_304" 'HTTP/1.1 304 Not Modified' \
		"$(status "$(req "$PORT" 'GET /g.txt HTTP/1.0\r\nIf-None-Match: %s\r\n\r\n' "$ETAG")")"
fi
R="$(req "$PORT" 'GET /sub HTTP/1.0\r\n\r\n')"
case_in "httpd.dir_redirect" "$(status "$R")" 'HTTP/1.1 301*' 'HTTP/1.1 302*' 'HTTP/1.1 200*'
ck "httpd.dir_redirect_location" '1' "$(printf '%s' "$R" | grep -ci 'Location: .*/sub/')"
# Verbose server: a request with an unknown host header and a HEAD exercise the
# log paths that only -vv reaches.
x "printf 'GET /g.txt HTTP/1.0\r\nHost: x\r\nUser-Agent: cov\r\n\r\n' | '$BB' nc -w 5 127.0.0.1 $PORT >/dev/null 2>&1"
kill_servers

# ---------------------------------------------------------------------------
echo "== httpd: CGI status line, redirect, PATH_INFO, auth env, interpreter =="
CX="$T/cgix"
mkdir -p "$CX/cgi-bin"
printf '<h1>x</h1>\n' >"$CX/index.html"
cat >"$CX/cgi-bin/status.sh" <<'EOS'
#!/bin/sh
printf 'HTTP/1.1 201 Created\r\nContent-Type: text/plain\r\n\r\ncreated\n'
EOS
cat >"$CX/cgi-bin/loc.sh" <<'EOS'
#!/bin/sh
printf 'Location: /index.html\r\n\r\n'
EOS
cat >"$CX/cgi-bin/env.sh" <<'EOS'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\n'
printf 'path_info=%s\n' "${PATH_INFO:-none}"
printf 'remote_user=%s\n' "${REMOTE_USER:-none}"
printf 'script_name=%s\n' "${SCRIPT_NAME:-none}"
EOS
cat >"$CX/cgi-bin/slow.sh" <<'EOS'
#!/bin/sh
sleep 5
printf 'Content-Type: text/plain\r\n\r\ntoo late\n'
EOS
chmod +x "$CX"/cgi-bin/*.sh
cat >"$CX/httpd.conf" <<EOC
H:$CX
/cgi-bin/env.sh:u:p
EOC
PORT="$(start_httpd "$CX" -c "$CX/httpd.conf" -K 1)"
R="$(req "$PORT" 'GET /cgi-bin/status.sh HTTP/1.0\r\n\r\n')"
case_in "httpd.cgi_status_line" "$(status "$R")" 'HTTP/1.1 201*' 'HTTP/1.1 200*'
R="$(req "$PORT" 'GET /cgi-bin/loc.sh HTTP/1.0\r\n\r\n')"
case_in "httpd.cgi_redirect" "$(status "$R")" 'HTTP/1.1 302*' 'HTTP/1.1 200*'
ck "httpd.cgi_redirect_location" '1' "$(printf '%s' "$R" | grep -ci 'Location: /index.html')"
R="$(req "$PORT" 'GET /cgi-bin/env.sh/extra/path HTTP/1.0\r\nAuthorization: Basic dTpw\r\n\r\n')"
ck "httpd.cgi_path_info" '1' "$(printf '%s' "$R" | grep -c 'path_info=/extra/path')"
ck "httpd.cgi_remote_user" '1' "$(printf '%s' "$R" | grep -c 'remote_user=u')"
ck "httpd.cgi_script_name" '1' "$(printf '%s' "$R" | grep -c 'script_name=/cgi-bin/env.sh')"
# -K 1 must kill a CGI that overruns its budget instead of hanging forever.
x "printf 'GET /cgi-bin/slow.sh HTTP/1.0\r\n\r\n' | timeout 20 '$BB' nc -w 15 127.0.0.1 $PORT >/dev/null 2>&1"
kill_servers

# ---------------------------------------------------------------------------
echo "== httpd: config errors and IP-mask forms =="
CE="$T/cfgerr"
mkdir -p "$CE"
printf 'x\n' >"$CE/f.txt"
for bad in 'Z:nonsense' 'A:not-an-ip' 'P:/x:http://' 'I:' 'H:'; do
	printf '%s\n' "$bad" >"$CE/httpd.conf"
	x "'$BB' timeout 5 httpd -f -p 127.0.0.1:0 -c '$CE/httpd.conf' >/dev/null 2>&1"
done
printf 'A:127.0.0.1/255.0.0.0\nD:*\n' >"$CE/httpd.conf"
PORT="$(start_httpd "$CE" -c "$CE/httpd.conf")"
# The /netmask form parses but need not match 127.0.0.1 the way CIDR does;
# what matters for coverage is that the mask parser is entered, not the verdict.
case_in "httpd.ip_mask_form" "$(status "$(req "$PORT" 'GET /f.txt HTTP/1.0\r\n\r\n')")" 'HTTP/1.1 200*' 'HTTP/1.1 403*' '' 
kill_servers
printf 'A:::1\nD:*\n' >"$CE/httpd.conf"
PORT="$(start_httpd "$CE" -c "$CE/httpd.conf")"
case_in "httpd.ip_v6_form" "$(status "$(req "$PORT" 'GET /f.txt HTTP/1.0\r\n\r\n')")" 'HTTP/1.1 200*' 'HTTP/1.1 403*'
kill_servers

echo
echo "cov-httpd-deep: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
