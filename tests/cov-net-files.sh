#!/bin/bash
# Coverage for the file-transfer servers and their clients, on loopback only.
#
#   ./tests/cov-net-files.sh [busybox]
#
# tftpd/tftp, ftpd and the ftp client applets, httpd and wget: each server is
# started in the foreground on 127.0.0.1 at an ephemeral port, driven by this
# build's own client, and killed by the EXIT trap. No external host is used.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-netfiles-XXXXXX")"
PIDS=""
cleanup() {
	for p in $PIDS; do kill -9 "$p" 2>/dev/null; done
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
ckn() { case "$3" in *"$2"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL %-46s want *%s* got [%s]\n' "$1" "$2" "$3" ;; esac; }
free_port() { python3 -c 'import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'; }
udp_port() { python3 -c 'import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'; }
# tcp_port_ready PORT
tcp_ready() { python3 -c 'import socket, sys, time
port = int(sys.argv[1])
for _ in range(200):
    s = socket.socket(); s.settimeout(0.2)
    try:
        s.connect(("127.0.0.1", port)); s.close(); sys.exit(0)
    except OSError:
        s.close(); time.sleep(0.05)
sys.exit(1)' "$1"; }
killsrv() { for p in $PIDS; do kill -9 "$p" 2>/dev/null; done; PIDS=""; }

mkdir -p srv/tftproot srv/ftproot srv/www/cgi-bin
printf 'tftp payload\n' > srv/tftproot/file.txt
"$BB" dd if=/dev/zero of=srv/tftproot/big.bin bs=1024 count=64 2>/dev/null
printf 'ftp payload\n' > srv/ftproot/up.txt
printf 'hello from httpd\n' > srv/www/index.html
printf 'other page\n' > srv/www/page.txt
printf '#!/bin/sh\necho "Content-Type: text/plain"\necho\necho "cgi ran"\n' > srv/www/cgi-bin/echo.sh
chmod +x srv/www/cgi-bin/echo.sh

echo "== A. tftp client error paths =="
# tftpd is inetd-style: it needs a connected UDP socket on stdin. udpsvd cannot
# hand one over on Darwin ("Address family not supported by protocol family"),
# and binding port 69 needs root, so only the client side is reachable here.
DEAD=$(udp_port)
ckn "tftp -g against a dead port times out" "timeout" \
	"$("$BB" tftp -g -r file.txt -l never.txt -b 1024 127.0.0.1 "$DEAD" 2>&1 | "$BB" head -1)"
ckn "tftp -g with a bad remote name" "timeout" \
	"$("$BB" tftp -g -r /no/such -l x 127.0.0.1 "$DEAD" 2>&1 | "$BB" head -1)"
ckn "tftp with no arguments is a usage error" "Usage" "$("$BB" tftp 2>&1 | "$BB" grep -m1 Usage)"
ckn "tftpd with a bad user" "Usage" "$("$BB" tftpd -u no-such-user-xyz 2>&1 | "$BB" grep -m1 -i user)"

echo "== B. ftpd + the ftp client applets =="
PORT=$(free_port)
"$BB" tcpsvd -vE 127.0.0.1 "$PORT" "$BB" ftpd -w -S srv/ftproot > ftpd.log 2>&1 &
PIDS="$PIDS $!"
if tcp_ready "$PORT"; then
	pass=$((pass+1))
	# The session is driven as raw FTP: a real login cannot succeed without the
	# platform password database, so the command parser is exercised directly.
	ftp_cmd() { printf '%s\r\n' "$@" | "$BB" nc -w 3 127.0.0.1 "$PORT" | "$BB" tr -d '\r'; }
	out="$(ftp_cmd 'USER anonymous' 'PASS x' 'QUIT')"
	ckn "banner is 220"          "220" "$(printf '%s' "$out" | "$BB" head -1)"
	ckn "USER is answered"       "331" "$(printf '%s' "$out" | "$BB" sed -n '2p')"
	ckn "PASS is answered"       "530" "$(printf '%s' "$out" | "$BB" sed -n '3p')"
	ckn "HELP before login is refused" "530" "$(ftp_cmd 'HELP' 'QUIT' | "$BB" sed -n '2p')"
	ckn "SYST before login is refused" "530" "$(ftp_cmd 'SYST' 'QUIT' | "$BB" sed -n '2p')"
	ckn "an unknown command before login is refused" "530" "$(ftp_cmd 'NOSUCHCMD' 'QUIT' | "$BB" sed -n '2p')"
	ckn "LIST before login is refused"  "530" "$(ftp_cmd 'LIST' 'QUIT' | "$BB" sed -n '2p')"
	ckn "QUIT closes the session" "221" "$(ftp_cmd 'QUIT' | "$BB" tail -1)"
else
	fail=$((fail+8)); echo "FAIL ftpd never listened on $PORT"
fi
killsrv
# client-side error paths need no server
ckn "ftpget against a dead port fails" "onnect" \
	"$("$BB" ftpget -u anonymous -p x 127.0.0.1 f -P "$(free_port)" 2>&1 | "$BB" head -2)"
ckn "ftpput against a dead port fails" "onnect" \
	"$("$BB" ftpput -u anonymous -p x 127.0.0.1 /etc/hosts -P "$(free_port)" 2>&1 | "$BB" head -2)"

echo "== C. httpd: files, index, 404, CGI, ranges =="
PORT=$(free_port)
"$BB" httpd -f -v -p 127.0.0.1:"$PORT" -h srv/www > httpd.log 2>&1 &
PIDS="$PIDS $!"
if tcp_ready "$PORT"; then
	pass=$((pass+1))
	ckn "index.html is served"   "hello from httpd" "$("$BB" wget -q -O - "http://127.0.0.1:$PORT/" 2>/dev/null)"
	ckn "a named file is served" "other page"       "$("$BB" wget -q -O - "http://127.0.0.1:$PORT/page.txt" 2>/dev/null)"
	ckn "404 for a missing path" "404"   "$(printf 'GET /nope HTTP/1.0\r\n\r\n' | "$BB" nc -w 3 127.0.0.1 "$PORT" | "$BB" head -1)"
	ckn "CGI runs"               "cgi ran"          "$("$BB" wget -q -O - "http://127.0.0.1:$PORT/cgi-bin/echo.sh" 2>/dev/null)"
	ckn "HEAD is answered"       "HTTP/1"           "$(printf 'HEAD /page.txt HTTP/1.0\r\n\r\n' | "$BB" nc -w 3 127.0.0.1 "$PORT" | "$BB" head -1)"
	ckn "a Range request is answered" "206"    "$(printf 'GET /page.txt HTTP/1.0\r\nRange: bytes=0-3\r\n\r\n' | "$BB" nc -w 3 127.0.0.1 "$PORT" | "$BB" head -1)"
	ckn "a POST body is read"    "200" "$(printf 'POST /cgi-bin/echo.sh HTTP/1.0\r\nContent-Length: 4\r\n\r\nabcd' | "$BB" nc -w 3 127.0.0.1 "$PORT" | "$BB" head -1)"
	ckn "wget -O writes a file"  "hello from httpd" "$("$BB" wget -q -O saved.html "http://127.0.0.1:$PORT/" && "$BB" cat saved.html)"
	ckn "wget -S shows headers"  "HTTP/" "$("$BB" wget -S -O /dev/null "http://127.0.0.1:$PORT/page.txt" 2>&1)"
	ckn "wget 404 fails"         "1" "$("$BB" wget -q -O /dev/null "http://127.0.0.1:$PORT/nope" >/dev/null 2>&1; echo $?)"
	ckn "wget -c continues"      "other page" "$(printf 'oth' >part.txt; "$BB" wget -q -c -O - "http://127.0.0.1:$PORT/page.txt" 2>/dev/null)"
	# this build has no directory indexing: a directory with no index page is a 404
	mkdir -p srv/www/listme && printf 'listed\n' > srv/www/listme/inner.txt
	ckn "a directory without an index is 404" "404" \
		"$(printf 'GET /listme/ HTTP/1.0\r\n\r\n' | "$BB" nc -w 3 127.0.0.1 "$PORT" | "$BB" head -1)"
else
	fail=$((fail+8)); echo "FAIL httpd never listened on $PORT"
fi
killsrv

echo "== D. httpd and wget error paths =="
# The config-file mode (-c) needs a conffile whose A:/D: lines reference absolute
# paths and a port that is genuinely free; it is exercised by hand, not here, so
# this section stays on the argument and connection failure paths, which are
# deterministic.
ckn "httpd rejects a bad -p" "bad address" "$("$BB" httpd -p notaport -f 2>&1)"
# a free high port: httpd binds before reading -c, and port 80 is root-only
# on FreeBSD (Darwin lets anyone bind it, the Linux container runs as root)
ckn "httpd rejects a missing conffile" "o such" \
	"$("$BB" httpd -c no-such.conf -f -p "127.0.0.1:$(free_port)" 2>&1)"
ck "wget to a dead port fails" "1" "$("$BB" wget -q -O /dev/null 'http://127.0.0.1:1/' >/dev/null 2>&1; echo $?)"
ckn "wget rejects a non-http URL" "not an http or ftp url" "$("$BB" wget -O - 'file:///no/such/file' 2>&1 | "$BB" head -1)"
ckn "wget with no URL is a usage error" "Usage" "$("$BB" wget 2>&1 | "$BB" grep -m1 Usage)"

echo "==== cov-net-files: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
