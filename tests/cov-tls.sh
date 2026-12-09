#!/bin/bash
# Coverage driver for the in-tree TLS stack (networking/tls.c, tls_pstm.c,
# tls_sp_c32.c, tls_aes.c, tls_rsa.c) and the crypto it feeds:
#   http/https, wget over TLS, cert inspect/verify, ssl_server, mkpasswd.
#
#   ./tests/cov-tls.sh [dist/darwin-arm64/bin/busybox]
#
# A TLS handshake is not a unit-testable thing: the only way to reach those files
# is to complete real ones.  The server side is python3's ssl module on 127.0.0.1
# with certificates minted here by openssl, so nothing leaves the machine and no
# fixture certificate is checked in.  Both RSA and ECDSA chains are used because
# the client has separate code paths for each, and one server is pinned to
# TLS 1.2 so the version negotiation and fallback paths run too.
#
# Skipped (not failed) when openssl or python3 is missing.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=""
cleanup() {
	for p in $PIDS; do kill "$p" 2>/dev/null; done
	pkill -f "$T/" >/dev/null 2>&1 || true
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SKIP=0
SIGNALS=0

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	timeout 25 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

if ! command -v openssl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
	echo "skip: cov-tls needs openssl (to mint certs) and python3 (to serve TLS)"
	exit 0
fi

# ---------------------------------------------------------------- fixtures
mkdir -p www
printf 'tls-body\n' >www/index.html
"$BB" seq 1 4000 >www/big.txt
printf 'secret\n' >www/secret.txt

openssl req -x509 -newkey rsa:2048 -nodes -keyout rsa.key -out rsa.crt -days 2 \
	-subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' >/dev/null 2>&1
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
	-keyout ec.key -out ec.crt -days 2 -subj '/CN=localhost' \
	-addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' >/dev/null 2>&1
# a second, unrelated CA: verification against it must fail
openssl req -x509 -newkey rsa:2048 -nodes -keyout other.key -out other.crt -days 2 \
	-subj '/CN=other' >/dev/null 2>&1

serve_tls() { # serve_tls <port> <cert> <key> [tls-version]
	local port="$1" cert="$2" key="$3" ver="${4:-}"
	python3 - "$port" "$cert" "$key" "$ver" <<'PY' >/dev/null 2>&1 &
import functools, http.server, ssl, sys
port, cert, key, ver = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def do_POST(self):
        n = int(self.headers.get('Content-Length') or 0)
        body = self.rfile.read(n)
        self.send_response(200)
        self.send_header('Content-Type', 'text/plain')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
h = http.server.HTTPServer(('127.0.0.1', port), functools.partial(H, directory='www'))
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
if ver:
    ctx.minimum_version = getattr(ssl.TLSVersion, ver)
    ctx.maximum_version = getattr(ssl.TLSVersion, ver)
ctx.load_cert_chain(cert, key)
h.socket = ctx.wrap_socket(h.socket, server_side=True)
h.serve_forever()
PY
	PIDS="$PIDS $!"
}

pick_port() {
	local p=$((24000 + ($$ % 12000))) i
	for i in $(seq 1 80); do
		timeout 1 "$BB" nc -z 127.0.0.1 "$p" >/dev/null 2>&1 || {
			echo "$p"
			return 0
		}
		p=$((p + 1))
	done
	return 1
}

ready_tcp() { # ready_tcp <port>
	local i
	for i in $(seq 1 60); do
		timeout 1 "$BB" nc -z 127.0.0.1 "$1" >/dev/null 2>&1 && return 0
		sleep 0.1
	done
	return 1
}

# ---------------------------------------------------------------- RSA chain
RSA_PORT="$(pick_port)"
serve_tls "$RSA_PORT" rsa.crt rsa.key
if ready_tcp "$RSA_PORT"; then
	URL="https://127.0.0.1:$RSA_PORT"
	HOSTURL="https://localhost:$RSA_PORT"

	ck "https GET -k" "tls-body" "$("$BB" http -k "$URL/index.html")"
	ck "https GET --ca-bundle" "tls-body" "$("$BB" http --ca-bundle rsa.crt "$HOSTURL/index.html")"
	ck "https without trust fails" "0" \
		"$("$BB" http "$HOSTURL/index.html" 2>&1 | "$BB" grep -c 'tls-body')"
	ck "https -F json status" "1" "$("$BB" http -k -F json "$URL/index.html" | "$BB" grep -c '"status":200')"
	ck "https -i headers" "1" "$("$BB" http -k -i "$URL/index.html" | "$BB" grep -c '200')"
	# -B 0 means "no body": ask for a budget that fits the whole 4000-line file
	ck "https large body" "4000" "$("$BB" http -k -B 100000 "$URL/big.txt" | "$BB" wc -l | tr -d ' ')"
	ck "https -B truncates" "1" "$("$BB" http -k -B 40 "$URL/big.txt" 2>&1 | "$BB" grep -c 'truncated')"
	ck "https POST body echo" "posted-data" \
		"$("$BB" http -k -X POST -d 'posted-data' "$URL/index.html")"
	ck "https --data-file" "from-file" \
		"$(printf 'from-file' >body.txt; "$BB" http -k --data-file body.txt "$URL/index.html")"
	ck "https 404 status" "1" "$("$BB" http -k "$URL/nope" -F json | "$BB" grep -c '"status":404')"
	ck "https -f 404 rc" "1" "$("$BB" http -k -f "$URL/nope" >/dev/null 2>&1; echo $?)"
	ck "https -T timeout" "1" "$("$BB" http -k -T 1 "https://127.0.0.1:1/x" >/dev/null 2>&1; echo $?)"

	ck "wget --no-check-certificate" "tls-body" "$("$BB" wget -q --no-check-certificate -O - "$URL/index.html")"
	ck "wget https verify fails" "0" \
		"$("$BB" wget -q -O - "$HOSTURL/index.html" 2>/dev/null | "$BB" grep -c 'tls-body')"
	ck "wget https POST" "1" \
		"$("$BB" wget -q --no-check-certificate --post-data 'x=1' -O - "$URL/index.html" 2>/dev/null | "$BB" grep -c 'x=1')"
	ck "wget https -S" "1" "$("$BB" wget -S -q --no-check-certificate -O /dev/null "$URL/index.html" 2>&1 | "$BB" grep -c '200')"

	ck "cert inspect host:port" "1" "$(timeout 10 "$BB" cert inspect "127.0.0.1:$RSA_PORT" | "$BB" grep -c '^subject=')"
	ck "cert inspect host json" "1" "$(timeout 10 "$BB" cert inspect "127.0.0.1:$RSA_PORT" -F json | "$BB" grep -c '"sha256"')"
	ck "cert verify against own CA" "0" "$("$BB" cert verify --ca rsa.crt rsa.crt >/dev/null 2>&1; echo $?)"
	ck "cert verify against other CA" "1" "$("$BB" cert verify --ca other.crt rsa.crt >/dev/null 2>&1; echo $?)"
	ck "cert inspect DER" "1" \
		"$(openssl x509 -in rsa.crt -outform DER -out rsa.der 2>/dev/null; "$BB" cert inspect rsa.der | "$BB" grep -c '^subject=')"

	# ssl_server fronting inetd-mode httpd: two TLS servers, client on top
	SSLPORT="$(pick_port)"
	( "$BB" ssl_server -f kc.pem "$BB" httpd -i -h "$T/www" >/dev/null 2>&1 </dev/null ) &
	PIDS="$PIDS $!"
	x "timeout 5 $BB http -k https://127.0.0.1:$SSLPORT/index.html"
else
	SKIP=$((SKIP + 25))
	echo "skip: TLS server did not come up"
fi

# ---------------------------------------------------------------- ECDSA chain
EC_PORT="$(pick_port)"
serve_tls "$EC_PORT" ec.crt ec.key
if ready_tcp "$EC_PORT"; then
	ck "ECDSA https GET -k" "tls-body" "$("$BB" http -k "https://127.0.0.1:$EC_PORT/index.html")"
	ck "ECDSA --ca-bundle" "tls-body" "$("$BB" http --ca-bundle ec.crt "https://localhost:$EC_PORT/index.html")"
	ck "ECDSA cert inspect" "1" "$(timeout 10 "$BB" cert inspect "127.0.0.1:$EC_PORT" | "$BB" grep -c '^subject=')"
else
	SKIP=$((SKIP + 3))
	echo "skip: ECDSA server did not come up"
fi

# ---------------------------------------------------------------- TLS 1.2 only
OLD_PORT="$(pick_port)"
serve_tls "$OLD_PORT" rsa.crt rsa.key TLSv1_2
if ready_tcp "$OLD_PORT"; then
	ck "TLS 1.2 GET" "tls-body" "$("$BB" http -k "https://127.0.0.1:$OLD_PORT/index.html")"
	ck "TLS 1.2 POST" "tls1.2" "$("$BB" http -k -X POST -d 'tls1.2' "https://127.0.0.1:$OLD_PORT/index.html")"
else
	SKIP=$((SKIP + 2))
	echo "skip: TLS 1.2 server did not come up"
fi

# ---------------------------------------------------------------- crypto that is not TLS
# mkpasswd hashes through libbb's crypt implementations (yescrypt, sha256/512-crypt)
for algo in des md5 sha256 sha512 yescrypt; do
	x "$BB mkpasswd -m $algo -S 01234567 secret"
	x "$BB mkpasswd -m $algo secret"
done
ck "mkpasswd sha512 prefix" "1" "$("$BB" mkpasswd -m sha512 secret | "$BB" grep -c '^\$6\$')"
ck "mkpasswd md5 prefix" "1" "$("$BB" mkpasswd -m md5 secret | "$BB" grep -c '^\$1\$')"
ck "mkpasswd yescrypt prefix" "1" "$("$BB" mkpasswd -m yescrypt secret | "$BB" grep -c '^\$y\$')"
x "$BB mkpasswd -m nosuchalgo secret"
x "$BB cryptpw -m sha512 secret"
x "$BB cryptpw -m yescrypt secret"
x "$BB cryptpw -a sha512 -p secret"
x "$BB cryptpw --help"
x '$BB mkpasswd --help'
x '$BB ssl_server --help'
x '$BB cert --help'

echo
echo "cov-tls: $PASS passed, $FAIL failed, $SKIP skipped, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
