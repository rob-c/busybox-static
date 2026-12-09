#!/usr/bin/env bash
# Regression suite for:
#   - docs/gotchas/the-default-ca-store-is-the-tls-failure-mode-and-its-error-code.md
#   - docs/gotchas/tar-extracts-through-an-existing-symlink-unzip-strips-and.md
set -u

BB="${1:?usage: $0 /path/to/busybox}"
[[ "$BB" != /* ]] && BB="$PWD/$BB"
PASS=0; FAIL=0; PIDS=()

T="$(mktemp -d)"
cleanup() {
	for p in "${PIDS[@]:-}"; do kill "$p" 2>/dev/null || true; done
	wait 2>/dev/null || true
	rm -rf "$T"
}
trap cleanup EXIT

ck() {
	local name="$1" cond="$2" detail="${3:-}"
	if [ "$cond" = "1" ]; then PASS=$((PASS+1))
	else FAIL=$((FAIL+1)); printf 'FAIL: %s (%s)\n' "$name" "$detail" >&2; fi
}

pick_port() {
	python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}

cd "$T" || exit 1
mkdir -p www
printf 'hello-gotcha\n' > www/ok.txt

# Generate test CA + server cert
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
	-keyout ca.key -out ca.crt -days 2 -nodes -subj "/CN=Gotcha-CA" 2>/dev/null
cat > srv.ext <<'EOF'
subjectAltName = DNS:localhost, IP:127.0.0.1
basicConstraints = CA:FALSE
EOF
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
	-keyout srv.key -out srv.csr -nodes -subj "/CN=localhost" 2>/dev/null
openssl x509 -req -in srv.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
	-out srv.crt -days 2 -extfile srv.ext 2>/dev/null

PORT="$(pick_port)"
python3 - "$PORT" srv.crt srv.key >/dev/null 2>&1 <<'PY' &
import functools, http.server, ssl, sys
port, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3]
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
h = http.server.HTTPServer(('127.0.0.1', port), functools.partial(H, directory='www'))
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
h.socket = ctx.wrap_socket(h.socket, server_side=True)
h.serve_forever()
PY
PIDS+=($!)

IDLE_PORT="$(pick_port)"
python3 - "$IDLE_PORT" srv.crt srv.key >/dev/null 2>&1 <<'PY' &
import socket, ssl, sys, time
port, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', port))
s.listen(5)
while True:
    c, _ = s.accept()
    try:
        sc = ctx.wrap_socket(c, server_side=True)
        time.sleep(10)
    except Exception:
        pass
    finally:
        c.close()
PY
PIDS+=($!)

for _ in $(seq 1 40); do
	"$BB" nc -z 127.0.0.1 "$PORT" 2>/dev/null && "$BB" nc -z 127.0.0.1 "$IDLE_PORT" 2>/dev/null && break
	sleep 0.1
done

# 1. http TLS cert error must report TLS_CERT_ERROR, NOT NOT_FOUND
HTTP_ERR="$("$BB" http "https://127.0.0.1:$PORT/ok.txt" 2>&1; echo "RC=$?")"
ck "http cert err is TLS_CERT_ERROR" "$(printf '%s' "$HTTP_ERR" | grep -q 'TLS_CERT_ERROR' && echo 1 || echo 0)" "$HTTP_ERR"
ck "http cert err is not NOT_FOUND" "$(printf '%s' "$HTTP_ERR" | grep -q 'NOT_FOUND' && echo 0 || echo 1)" "$HTTP_ERR"
HTTP_JSON="$("$BB" http -F json "https://127.0.0.1:$PORT/ok.txt" 2>/dev/null)"
ck "http json cert err code=TLS_CERT_ERROR" "$(printf '%s' "$HTTP_JSON" | grep -q '"code":"TLS_CERT_ERROR"' && echo 1 || echo 0)" "$HTTP_JSON"

# 2. curl cert error exits 60 (not 7)
CURL_OUT="$("$BB" curl -sS "https://127.0.0.1:$PORT/ok.txt" 2>&1)"
CURL_RC=$?
ck "curl cert err rc=60" "$([ "$CURL_RC" -eq 60 ] && echo 1 || echo 0)" "rc=$CURL_RC out=$CURL_OUT"

# 3. wget usage documents CA options & no double prefix & CA aliases work
WGET_HELP="$("$BB" wget --help 2>&1)"
ck "wget --help lists --ca-certificate" "$(printf '%s' "$WGET_HELP" | grep -q -- '--ca-certificate' && echo 1 || echo 0)" "$WGET_HELP"
ck "wget --help lists --no-check-certificate" "$(printf '%s' "$WGET_HELP" | grep -q -- '--no-check-certificate' && echo 1 || echo 0)" "$WGET_HELP"
WGET_ERR="$("$BB" wget -qO- "https://127.0.0.1:$PORT/ok.txt" 2>&1)"
WGET_RC=$?
ck "wget cert err fails" "$([ "$WGET_RC" -ne 0 ] && echo 1 || echo 0)" "rc=$WGET_RC"
ck "wget no double prefix" "$(printf '%s' "$WGET_ERR" | grep -q 'wget: wget:' && echo 0 || echo 1)" "$WGET_ERR"
ck "wget --ca-certificate works" "$([ "$("$BB" wget -qO- --ca-certificate ca.crt "https://127.0.0.1:$PORT/ok.txt")" = "hello-gotcha" ] && echo 1 || echo 0)"
ck "wget --ca-bundle works" "$([ "$("$BB" wget -qO- --ca-bundle ca.crt "https://127.0.0.1:$PORT/ok.txt")" = "hello-gotcha" ] && echo 1 || echo 0)"
ck "wget --cacert works" "$([ "$("$BB" wget -qO- --cacert ca.crt "https://127.0.0.1:$PORT/ok.txt")" = "hello-gotcha" ] && echo 1 || echo 0)"

# 4. ssl_client idle timeout (-w 1) exits cleanly instead of hanging forever, no double prefix
SSL_ERR="$("$BB" ssl_client -w 1 -C ca.crt -n localhost "127.0.0.1:$IDLE_PORT" </dev/null 2>&1)"
SSL_RC=$?
ck "ssl_client idle timeout exits non-zero" "$([ "$SSL_RC" -ne 0 ] && echo 1 || echo 0)" "rc=$SSL_RC err=$SSL_ERR"
ck "ssl_client idle timeout message" "$(printf '%s' "$SSL_ERR" | grep -qi 'timeout' && echo 1 || echo 0)" "$SSL_ERR"
ck "ssl_client no double prefix" "$(printf '%s' "$SSL_ERR" | grep -q 'ssl_client: ssl_client:' && echo 0 || echo 1)" "$SSL_ERR"

# 5. nc -e is compiled out
NC_HELP="$("$BB" nc --help 2>&1)"
ck "nc --help omits -e" "$(printf '%s' "$NC_HELP" | grep -q -- '-e PROG' && echo 0 || echo 1)" "$NC_HELP"
"$BB" nc -l -p 0 -e /bin/echo >/dev/null 2>&1
ck "nc -e rejected" "$([ $? -ne 0 ] && echo 1 || echo 0)"
"$BB" nc -lk -p 0 -e /bin/sh >/dev/null 2>&1
ck "nc -lk -e rejected" "$([ $? -ne 0 ] && echo 1 || echo 0)"

# 6. tar refuses extracting through a pre-existing symlink (two archives)
mkdir -p "$T/outside" "$T/mk_a" "$T/mk_b" "$T/ext1"
ln -s "$T/outside" "$T/mk_a/d"
"$BB" tar -cf "$T/A.tar" -C "$T/mk_a" d
mkdir -p "$T/mk_b/d"
printf 'pwned\n' > "$T/mk_b/d/escaped.txt"
"$BB" tar -cf "$T/B.tar" -C "$T/mk_b" d/escaped.txt

(cd "$T/ext1" && "$BB" tar -xf "$T/A.tar")
ck "tar A.tar creates symlink" "$([ -L "$T/ext1/d" ] && echo 1 || echo 0)"
TAR_ERR="$(cd "$T/ext1" && "$BB" tar -xf "$T/B.tar" 2>&1)"
TAR_RC=$?
ck "tar B.tar refuses symlink traversal" "$([ "$TAR_RC" -ne 0 ] && echo 1 || echo 0)" "rc=$TAR_RC err=$TAR_ERR"
ck "tar B.tar did not write outside" "$([ ! -e "$T/outside/escaped.txt" ] && echo 1 || echo 0)"

# 7. tar refuses directory entry over existing symlink
"$BB" tar -cf "$T/Bdir.tar" -C "$T/mk_b" d
(cd "$T/ext1" && "$BB" tar -xf "$T/Bdir.tar" >/dev/null 2>&1)
ck "tar refuses dir over symlink" "$([ $? -ne 0 ] && echo 1 || echo 0)"
ck "tar dir-over-symlink did not write outside" "$([ ! -e "$T/outside/escaped.txt" ] && echo 1 || echo 0)"

# 8. tar replaces empty directory with symlink member and is idempotent on re-extract
mkdir -p "$T/ext2/d"
(cd "$T/ext2" && "$BB" tar -xf "$T/A.tar")
ck "tar replaces empty dir with symlink" "$([ $? -eq 0 ] && [ -L "$T/ext2/d" ] && echo 1 || echo 0)"
(cd "$T/ext2" && "$BB" tar -xf "$T/A.tar")
ck "tar symlink re-extract is idempotent" "$([ $? -eq 0 ] && [ -L "$T/ext2/d" ] && echo 1 || echo 0)"

# 9. tar over non-empty directory fails cleanly with Directory not empty (not Operation not permitted)
mkdir -p "$T/ext3/d"
printf 'keep\n' > "$T/ext3/d/keep.txt"
NE_ERR="$(cd "$T/ext3" && "$BB" tar -xf "$T/A.tar" 2>&1)"
NE_RC=$?
ck "tar over non-empty dir fails" "$([ "$NE_RC" -ne 0 ] && echo 1 || echo 0)" "rc=$NE_RC err=$NE_ERR"
ck "tar over non-empty dir not EPERM" "$(printf '%s' "$NE_ERR" | grep -q 'Operation not permitted' && echo 0 || echo 1)" "$NE_ERR"
ck "tar preserves non-empty dir contents" "$([ -f "$T/ext3/d/keep.txt" ] && echo 1 || echo 0)"

printf 'gotchas-tls-tar: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
