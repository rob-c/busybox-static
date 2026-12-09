#!/bin/bash
# Comprehensive unified TLS 1.2/1.3, X.509/SAN verify, mTLS, embedded CA, and
# applet parity suite for busybox-static (identical on Darwin and Linux).
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
PIDS=()

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1" >&2; }

ck_eq() {
	if [[ "$2" == "$3" ]]; then ok
	else fail "$1 (got=$(printf '%q' "$2") exp=$(printf '%q' "$3"))"; fi
}

TMP="$(mktemp -d)"
cleanup() {
	for p in "${PIDS[@]:-}"; do kill "$p" >/dev/null 2>&1 || true; done
	rm -rf "$TMP"
}
trap cleanup EXIT
cd "$TMP"

# 1. --caps check
caps="$("$BB" --caps --format json)"
for feat in tls-verify tls-1.3 tls-unified tls-mtls; do
	[[ "$caps" == *"\"$feat\""* ]] && ok || fail "--caps missing $feat"
done

# 2. Mint local CA + server RSA & ECDSA certs + client cert (mTLS) + wrong-host cert
mkdir -p www
printf 'hello-tls-world\n' > www/hello.txt
"$BB" seq 1 5000 > www/big.txt

# Root CA
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.crt -days 2 \
	-subj '/CN=Test Root CA' >/dev/null 2>&1

# Untrusted CA
openssl req -x509 -newkey rsa:2048 -nodes -keyout badca.key -out badca.crt -days 2 \
	-subj '/CN=Untrusted CA' >/dev/null 2>&1

# Server RSA cert signed by CA (SAN: localhost + 127.0.0.1)
openssl req -new -newkey rsa:2048 -nodes -keyout srv-rsa.key -out srv-rsa.csr \
	-subj '/CN=localhost' >/dev/null 2>&1
printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > ext.cnf
openssl x509 -req -in srv-rsa.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
	-out srv-rsa.crt -days 2 -extfile ext.cnf >/dev/null 2>&1
cat srv-rsa.crt srv-rsa.key > srv-rsa.pem

# Server ECDSA P-256 cert signed by CA
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
	-keyout srv-ec.key -out srv-ec.csr -subj '/CN=localhost' >/dev/null 2>&1
openssl x509 -req -in srv-ec.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
	-out srv-ec.crt -days 2 -extfile ext.cnf >/dev/null 2>&1
cat srv-ec.crt srv-ec.key > srv-ec.pem

# Wrong-host cert signed by CA
openssl req -new -newkey rsa:2048 -nodes -keyout wrong.key -out wrong.csr \
	-subj '/CN=wrong.example.test' >/dev/null 2>&1
printf 'subjectAltName=DNS:wrong.example.test\n' > wrong.cnf
openssl x509 -req -in wrong.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
	-out wrong.crt -days 2 -extfile wrong.cnf >/dev/null 2>&1

# Client cert signed by CA (for mTLS) + untrusted client cert
openssl req -new -newkey rsa:2048 -nodes -keyout cli.key -out cli.csr \
	-subj '/CN=test-client' >/dev/null 2>&1
openssl x509 -req -in cli.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
	-out cli.crt -days 2 >/dev/null 2>&1
openssl req -x509 -newkey rsa:2048 -nodes -keyout badcli.key -out badcli.crt -days 2 \
	-subj '/CN=bad-client' >/dev/null 2>&1

pick_port() {
	local p=$((26000 + ($$ % 10000) + $1))
	for _ in $(seq 1 40); do
		"$BB" nc -z -w 1 127.0.0.1 "$p" >/dev/null 2>&1 || { echo "$p"; return 0; }
		p=$((p + 1))
	done
	echo "$p"
}

serve_py_tls() { # <port> <cert> <key> <ver:12|13|both> [client_ca]
	python3 - "$1" "$2" "$3" "$4" "${5:-}" <<'PY' >/dev/null 2>&1 &
import functools, http.server, ssl, sys
port, cert, key, ver, cca = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
h = http.server.HTTPServer(('127.0.0.1', port), functools.partial(H, directory='www'))
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
if ver == '12':
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.maximum_version = ssl.TLSVersion.TLSv1_2
elif ver == '13':
    ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    ctx.maximum_version = ssl.TLSVersion.TLSv1_3
ctx.load_cert_chain(cert, key)
if cca:
    ctx.verify_mode = ssl.CERT_REQUIRED
    ctx.load_verify_locations(cca)
h.socket = ctx.wrap_socket(h.socket, server_side=True)
h.serve_forever()
PY
	PIDS+=($!)
	"$BB" waitfor --tcp "127.0.0.1:$1" --timeout 3 >/dev/null 2>&1
}

# 3. TLS 1.3 (ECDSA) + TLS 1.2 (RSA) + wrong-host + mTLS servers
P13="$(pick_port 0)";  serve_py_tls "$P13" srv-ec.crt  srv-ec.key  13
P12="$(pick_port 50)"; serve_py_tls "$P12" srv-rsa.crt srv-rsa.key 12
PWH="$(pick_port 100)"; serve_py_tls "$PWH" wrong.crt  wrong.key   both
PMTLS="$(pick_port 150)"; serve_py_tls "$PMTLS" srv-rsa.crt srv-rsa.key both ca.crt

# 4. http + curl + wget over TLS 1.3 (ECDSA) and TLS 1.2 (RSA)
ck_eq "http TLS 1.3 verified" \
	"$("$BB" http --cacert ca.crt "https://localhost:$P13/hello.txt")" "hello-tls-world"
ck_eq "http TLS 1.2 verified" \
	"$("$BB" http --cacert ca.crt --tls-max 1.2 "https://localhost:$P12/hello.txt")" "hello-tls-world"
ck_eq "http TLS 1.3 big transfer" \
	"$("$BB" http --cacert ca.crt -B 65536 "https://localhost:$P13/big.txt" | "$BB" wc -l | "$BB" tr -d ' ')" "5000"

# Strict failure checks (untrusted CA, wrong host, version mismatch)
set +e
"$BB" http --cacert badca.crt "https://localhost:$P13/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "http accepted untrusted CA"

set +e
"$BB" http --cacert ca.crt "https://localhost:$PWH/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "http accepted wrong hostname"

ck_eq "http -k overrides wrong host" \
	"$("$BB" http -k "https://localhost:$PWH/hello.txt")" "hello-tls-world"

set +e
"$BB" http --cacert ca.crt --tls-min 1.3 "https://localhost:$P12/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "http --tls-min 1.3 accepted TLS 1.2 server"

# curl over TLS 1.3
ck_eq "curl TLS 1.3 verified" \
	"$("$BB" curl -sS --cacert ca.crt "https://localhost:$P13/hello.txt")" "hello-tls-world"
set +e
"$BB" curl -sS --cacert badca.crt "https://localhost:$P13/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "curl accepted untrusted CA"

# wget over TLS 1.3 & TLS 1.2 WITH real CA verification!
ck_eq "wget TLS 1.3 verified" \
	"$("$BB" wget -q -O - --ca-certificate=ca.crt "https://localhost:$P13/hello.txt")" "hello-tls-world"
ck_eq "wget TLS 1.2 verified" \
	"$("$BB" wget -q -O - --ca-certificate=ca.crt "https://localhost:$P12/hello.txt")" "hello-tls-world"
set +e
"$BB" wget -q -O - --ca-certificate=badca.crt "https://localhost:$P13/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "wget accepted untrusted CA"
ck_eq "wget --no-check-certificate" \
	"$("$BB" wget -q -O - --no-check-certificate "https://localhost:$PWH/hello.txt")" "hello-tls-world"

# 5. mTLS tests (http + wget)
ck_eq "http mTLS valid client cert" \
	"$("$BB" http --cacert ca.crt --cert cli.crt --key cli.key "https://localhost:$PMTLS/hello.txt")" "hello-tls-world"
ck_eq "wget mTLS valid client cert" \
	"$("$BB" wget -q -O - --ca-certificate=ca.crt --certificate=cli.crt --private-key=cli.key "https://localhost:$PMTLS/hello.txt")" "hello-tls-world"
set +e
"$BB" http --cacert ca.crt "https://localhost:$PMTLS/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "http mTLS succeeded without client cert"
set +e
"$BB" http --cacert ca.crt --cert badcli.crt --key badcli.key "https://localhost:$PMTLS/hello.txt" >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "http mTLS accepted untrusted client cert"

# 6. busybox ssl_server <-> ssl_client + nc --ssl (with mTLS!)
PSRV="$(pick_port 200)"
"$BB" tcpsvd 127.0.0.1 "$PSRV" "$BB" ssl_server -c srv-ec.crt -K srv-ec.key -C ca.crt "$BB" sh -c 'read line; echo "ECHO:$line"' >/dev/null 2>&1 &
PIDS+=($!)
"$BB" waitfor --tcp "127.0.0.1:$PSRV" --timeout 3 >/dev/null 2>&1

ck_eq "ssl_client <-> ssl_server mTLS" \
	"$(printf 'ping123\n' | "$BB" ssl_client -C ca.crt -c cli.crt -K cli.key -n localhost "127.0.0.1:$PSRV")" \
	"ECHO:ping123"
ck_eq "nc --ssl <-> ssl_server mTLS" \
	"$(printf 'ncping\n' | "$BB" nc --ssl-cacert ca.crt --ssl-cert cli.crt --ssl-key cli.key --ssl-servername localhost 127.0.0.1 "$PSRV")" \
	"ECHO:ncping"

# 7. waitfor --http https:// (TLS 1.3) & cert inspect/verify
"$BB" waitfor --http "https://127.0.0.1:$P13/hello.txt" --timeout 3 >/dev/null 2>&1 && ok || fail "waitfor https TLS 1.3"
"$BB" cert inspect "localhost:$P13" --format json | "$BB" jq -e '.expired == false' >/dev/null && ok || fail "cert inspect live TLS 1.3"
"$BB" cert verify --ca ca.crt --host localhost srv-ec.crt >/dev/null && ok || fail "cert verify valid"
set +e
"$BB" cert verify --ca badca.crt --host localhost srv-ec.crt >/dev/null 2>&1; rc=$?
set -e
[[ "$rc" -ne 0 ]] && ok || fail "cert verify accepted untrusted CA"

echo "tls-100-parity: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
