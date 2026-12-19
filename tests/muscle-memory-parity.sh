#!/usr/bin/env bash
# Parity & regression suite for MUSCLE-MEMORY-PARITY-PLAN.md (Waves 1-4).
# Usage: ./tests/muscle-memory-parity.sh [path/to/busybox]
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-mm-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
pass() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1: $2" >&2; FAIL=$((FAIL + 1)); }
assert_eq() {
	if [[ "$2" == "$3" ]]; then pass; else fail "$1" "got [$2] want [$3]"; fi
}
assert_contains() {
	if [[ "$2" == *"$3"* ]]; then pass; else fail "$1" "missing [$3] in [$2]"; fi
}
assert_not_contains() {
	if [[ "$2" != *"$3"* ]]; then pass; else fail "$1" "unexpected [$3] in [$2]"; fi
}

echo "=== Muscle-Memory Parity Suite ($BB) ==="

# ============================================================================
# WAVE 1: ash silent traps, bashisms, and bash applet alias
# ============================================================================
echo "--- Wave 1: ash / bash ---"

assert_eq "w1.bash_alias" "$("$BB" bash -c 'echo bash-ok')" "bash-ok"

# [[ ... ]] must NOT glob-expand against CWD or word-split unquoted vars
mkdir -p "$TMP/w1glob"
touch "$TMP/w1glob/adversarial.sh" "$TMP/w1glob/.hidden" "$TMP/w1glob/README.md"
assert_eq "w1.dblbracket_no_glob" \
	"$(cd "$TMP/w1glob" && "$BB" sh -c '[[ "abc" == a* ]] && echo OK || echo FAIL')" "OK"
assert_eq "w1.dblbracket_empty_unquoted" \
	"$("$BB" sh -c 'v=""; [[ $v == "" ]] && echo OK || echo FAIL')" "OK"
assert_eq "w1.dblbracket_space_unquoted" \
	"$("$BB" sh -c 'v="a b"; [[ $v == "a b" ]] && echo OK || echo FAIL')" "OK"

# (( expr )) arithmetic command
assert_eq "w1.arith_cmd" "$("$BB" sh -c '(( x = 1 + 2 )); (( x++ )); echo $x')" "4"
assert_eq "w1.arith_cmd_dollar" "$("$BB" sh -c 'y=10; (( x = $y + 5 )); echo $x')" "15"
assert_eq "w1.arith_cmd_false_rc" "$("$BB" sh -c '(( 0 )); echo $?')" "1"
assert_eq "w1.arith_cmd_true_rc" "$("$BB" sh -c '(( 2 * 3 )); echo $?')" "0"

# for (( init; cond; step )) C-style loop (with continue & break)
assert_eq "w1.cfor_continue" \
	"$("$BB" sh -c 's=0; for ((i=0; i<5; i++)); do ((i==2)) && continue; ((s+=i)); done; echo $s')" "8"
assert_eq "w1.cfor_infinite_break" \
	"$("$BB" sh -c 'n=0; for ((;;)); do ((n++)); ((n==3)) && break; done; echo $n')" "3"
assert_eq "w1.cfor_in_func" \
	"$("$BB" sh -c 'f() { local s=0; for ((i=1;i<=4;i++)); do ((s+=i)); done; echo $s; }; f')" "10"

# printf -v VAR (no stdout leak!)
assert_eq "w1.printf_v" \
	"$("$BB" sh -c 'printf -v out "hi %d %s" 42 world; echo "GOT:$out"')" "GOT:hi 42 world"

# read -ra ARR
assert_eq "w1.read_ra" \
	"$("$BB" sh -c 'IFS=, read -ra arr <<< "x,y,z"; echo "${#arr[@]}:${arr[0]}:${arr[1]}:${arr[2]}"')" "3:x:y:z"

# declare -A m=([k]=v) & local -a arr=(a b)
assert_eq "w1.declare_A_inline" \
	"$("$BB" sh -c 'declare -A m=([k]=val [k2]=val2); echo "${m[k]}:${m[k2]}"')" "val:val2"
assert_eq "w1.local_a_inline" \
	"$("$BB" sh -c 'f() { local -a a=(p q r); echo "${#a[@]}:${a[2]}"; }; f')" "3:r"

# shopt nullglob / dotglob / nocaseglob / pipefail
assert_eq "w1.shopt_nullglob" \
	"$("$BB" sh -c 'shopt -s nullglob; set -- /nonexistent_bb_glob_*; echo $#' )" "0"
assert_eq "w1.shopt_dotglob" \
	"$(cd "$TMP/w1glob" && "$BB" sh -c 'shopt -s dotglob; echo .*' | "$BB" grep -c hidden)" "1"
assert_eq "w1.shopt_nocaseglob" \
	"$(cd "$TMP/w1glob" && "$BB" sh -c 'shopt -s nocaseglob; echo readme.*')" "README.md"
assert_eq "w1.shopt_pipefail" \
	"$("$BB" sh -c 'shopt -s pipefail; false | true; echo $?')" "1"

# BASH_SOURCE[0] on sourced file
printf 'echo "SRC:${BASH_SOURCE[0]}"\n' > "$TMP/w1src.sh"
assert_contains "w1.bash_source" "$("$BB" bash -c "source '$TMP/w1src.sh'")" "SRC:$TMP/w1src.sh"

# ============================================================================
# WAVE 2: sqlite3, curl, grep -P
# ============================================================================
echo "--- Wave 2: sqlite3, curl, grep -P ---"

assert_eq "w2.sqlite3_csv_header" \
	"$("$BB" sqlite3 -csv -header :memory: "SELECT 1 AS a, 2 AS b;")" "$(printf 'a,b\n1,2')"
assert_contains "w2.sqlite3_json" \
	"$("$BB" sqlite3 -json :memory: "SELECT 1 AS a;")" '"status":"ok"'
assert_eq "w2.sqlite3_separator" \
	"$("$BB" sqlite3 -separator ':' :memory: "SELECT 'x','y';")" "x:y"
assert_eq "w2.sqlite3_line" \
	"$("$BB" sqlite3 -line :memory: "SELECT 7 AS n;")" "n = 7"
assert_eq "w2.sqlite3_cmd" \
	"$("$BB" sqlite3 -cmd "CREATE TABLE t(x); INSERT INTO t VALUES(9);" :memory: "SELECT x FROM t;")" "9"
assert_contains "w2.sqlite3_dot_tables" \
	"$(printf 'CREATE TABLE demo(id INT);\n.tables\n.quit\n' | "$BB" sqlite3 :memory:)" "demo"
assert_eq "w2.sqlite3_dot_mode_csv" \
	"$(printf '.mode csv\n.headers on\nSELECT 1 AS k, 2 AS v;\n' | "$BB" sqlite3 :memory:)" "$(printf 'k,v\n1,2')"

# curl double-prefix check
CURL_BAD="$("$BB" curl --no-such-flag http://127.0.0.1:1 2>&1 || true)"
assert_not_contains "w2.curl_no_double_prefix" "$CURL_BAD" "curl: curl:"
assert_contains "w2.curl_single_prefix" "$CURL_BAD" "curl: unknown option"

# grep -P (PCRE2 10.45)
assert_eq "w2.grep_P_lookbehind" \
	"$(printf 'foo=bar123 baz=99\n' | "$BB" grep -oP '(?<=foo=)\w+')" "bar123"
assert_eq "w2.grep_iP" \
	"$(printf 'HeLLo   42\n' | "$BB" grep -iP 'hello\s+\d+')" "HeLLo   42"
assert_eq "w2.grep_P_nomatch_rc" \
	"$(printf 'abc\n' | "$BB" grep -P '^\d+$' >/dev/null 2>&1; echo $?)" "1"

# curl loopback tests (Unix socket + HTTP + gzip + --json + -D + -v + -T + -C - + -x proxy)
if python3 -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); s.close()" 2>/dev/null; then
	python3 - "$TMP/http.port" "$TMP/http.sock" <<'PYEOF' &
import gzip, http.server, os, socket, socketserver, sys, threading
port_file, sock_path = sys.argv[1], sys.argv[2]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path == "/gz":
            raw = gzip.compress(b"compressed-payload\n")
            self.send_response(200)
            self.send_header("Content-Encoding", "gzip")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
        elif self.path == "/range":
            data = b"0123456789"
            rng = self.headers.get("Range", "")
            if rng.startswith("bytes="):
                start = int(rng.split("=")[1].split("-")[0])
                part = data[start:]
                self.send_response(206)
                self.send_header("Content-Length", str(len(part)))
                self.end_headers()
                self.wfile.write(part)
            else:
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
        else:
            body = f"GET:{self.path}".encode()
            self.send_response(200)
            self.send_header("X-Test", "yes")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        d = self.rfile.read(n).decode()
        ct = self.headers.get("Content-Type", "")
        body = f"POST:{ct}:{d}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_PUT(self):
        n = int(self.headers.get("Content-Length", "0"))
        d = self.rfile.read(n).decode()
        body = f"PUT:{d}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

tcp = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
with open(port_file, "w") as f: f.write(str(tcp.server_address[1]))
if os.path.exists(sock_path): os.unlink(sock_path)
class UHTTP(socketserver.UnixStreamServer): pass
ux = UHTTP(sock_path, H)
threading.Thread(target=tcp.serve_forever, daemon=True).start()
threading.Thread(target=ux.serve_forever, daemon=True).start()
import time; time.sleep(10)
PYEOF
	HTTP_PID=$!
	for _ in $(seq 1 40); do [[ -s "$TMP/http.port" && -S "$TMP/http.sock" ]] && break; sleep 0.05; done
	HPORT="$(cat "$TMP/http.port")"

	assert_eq "w2.curl_json" \
		"$("$BB" curl -s --json '{"a":1}' "http://127.0.0.1:$HPORT/api")" 'POST:application/json:{"a":1}'
	assert_eq "w2.curl_compressed" \
		"$("$BB" curl -s --compressed "http://127.0.0.1:$HPORT/gz")" "compressed-payload"
	assert_contains "w2.curl_verbose" \
		"$("$BB" curl -v "http://127.0.0.1:$HPORT/v" 2>&1)" "X-Test: yes"
	"$BB" curl -s -D "$TMP/dump.hdr" "http://127.0.0.1:$HPORT/d" >/dev/null
	assert_contains "w2.curl_dump_header" "$(cat "$TMP/dump.hdr")" "X-Test: yes"
	printf 'putdata' > "$TMP/up.txt"
	assert_eq "w2.curl_upload_T" \
		"$("$BB" curl -s -T "$TMP/up.txt" "http://127.0.0.1:$HPORT/up")" "PUT:putdata"
	printf '0123' > "$TMP/res.bin"
	"$BB" curl -s -C - -o "$TMP/res.bin" "http://127.0.0.1:$HPORT/range"
	assert_eq "w2.curl_resume_C" "$(cat "$TMP/res.bin")" "0123456789"
	assert_eq "w2.curl_unix_socket" \
		"$("$BB" curl -s --unix-socket "$TMP/http.sock" "http://localhost/ux")" "GET:/ux"
	assert_eq "w2.curl_proxy_x" \
		"$("$BB" curl -s -x "http://127.0.0.1:$HPORT" "http://example.invalid/proxied")" "GET:http://example.invalid/proxied"

	kill "$HTTP_PID" 2>/dev/null || true
	wait "$HTTP_PID" 2>/dev/null || true
fi

# ============================================================================
# WAVE 3: Coreutils, git log --follow, duckdb dialect & Parquet error
# ============================================================================
echo "--- Wave 3: coreutils, git, duckdb ---"

D_MS="$("$BB" date '+%Y-%m-%dT%H:%M:%S.%3NZ')"
assert_not_contains "w3.date_nano_no_literal_N" "$D_MS" "N"
if [[ "$D_MS" =~ \.[0-9]{3}Z$ ]]; then pass; else fail "w3.date_3N_digits" "got [$D_MS]"; fi

assert_eq "w3.env_S" "$("$BB" env -S "FOO=42 BAR='a b' $BB sh -c 'echo \$FOO:\$BAR'")" "42:a b"
assert_eq "w3.timeout_preserve_ok" "$("$BB" timeout --preserve-status 2 true; echo $?)" "0"
assert_eq "w3.timeout_preserve_sig" "$("$BB" timeout --preserve-status 0.1 "$BB" sleep 5 >/dev/null 2>&1; echo $?)" "143"

assert_contains "w3.find_iregex" \
	"$("$BB" find "$TMP/w1glob" -maxdepth 1 -iregex '.*readme\.md')" "README.md"

SEDZ_OUT="$(printf 'a\0b\0' | "$BB" sed -z 's/a/X/' | tr '\0' '|')"
assert_eq "w3.sed_z" "$SEDZ_OUT" "X|b|"

mkdir -p "$TMP/tarw"
printf 'one\n' > "$TMP/tarw/a.txt"
printf 'two\n' > "$TMP/tarw/b.log"
"$BB" tar -cf "$TMP/tarw.tar" -C "$TMP/tarw" a.txt b.log
assert_eq "w3.tar_wildcards" "$("$BB" tar --wildcards -tf "$TMP/tarw.tar" '*.txt')" "a.txt"

printf 'same\nold\n' > "$TMP/d1.txt"
printf 'same\nnew\n' > "$TMP/d2.txt"
DIFF_C="$("$BB" diff --color=always "$TMP/d1.txt" "$TMP/d2.txt" || true)"
assert_contains "w3.diff_color_red" "$DIFF_C" $'\033[38;2;255;123;114m'
assert_contains "w3.diff_color_green" "$DIFF_C" $'\033[38;2;86;211;100m'
DIFF_Y="$("$BB" diff -y -W 40 "$TMP/d1.txt" "$TMP/d2.txt" || true)"
assert_contains "w3.diff_side_by_side" "$DIFF_Y" "|"

assert_eq "w3.awk_asort" \
	"$(printf 'banana\napple\ncherry\n' | "$BB" awk '{a[NR]=$0} END{n=asort(a); for(i=1;i<=n;i++) printf "%s,", a[i]}')" \
	"apple,banana,cherry,"
assert_eq "w3.awk_asorti" \
	"$(printf '' | "$BB" awk 'BEGIN{a["z"]=1; a["a"]=2; a["m"]=3; n=asorti(a, d); for(i=1;i<=n;i++) printf "%s,", d[i]}')" \
	"a,m,z,"

# git log --follow across rename
mkdir -p "$TMP/grepo"
(
	cd "$TMP/grepo"
	"$BB" git init -q
	"$BB" git config user.name "MM"
	"$BB" git config user.email "mm@test"
	printf 'alpha\nbeta\ngamma\n' > old.txt
	"$BB" git add old.txt
	"$BB" git commit -q -m "c1-add"
	"$BB" git mv old.txt new.txt
	"$BB" git commit -q -m "c2-rename"
)
FLOG="$("$BB" git -C "$TMP/grepo" log --follow --oneline new.txt)"
assert_contains "w3.git_follow_c2" "$FLOG" "c2-rename"
assert_contains "w3.git_follow_c1" "$FLOG" "c1-add"

# duckdb SQL rewrites & clear Parquet error
assert_eq "w3.duckdb_cast_ilike" \
	"$("$BB" duckdb -list -noheader -c "SELECT 1::TEXT, 'abc' ILIKE 'ABC';")" "1|1"
assert_eq "w3.duckdb_unnest" \
	"$("$BB" duckdb -list -noheader -c "SELECT unnest([10,20,30]);")" "$(printf '10\n20\n30')"
assert_eq "w3.duckdb_qualify" \
	"$("$BB" duckdb -list -noheader -c "WITH t(x) AS (VALUES (1),(2),(3)) SELECT x, ROW_NUMBER() OVER (ORDER BY x) AS rn FROM t QUALIFY rn <= 2;")" \
	"$(printf '1|1\n2|2')"
PQ_ERR="$("$BB" duckdb -c "SELECT * FROM read_parquet('foo.parquet');" 2>&1 || true)"
assert_contains "w3.duckdb_parquet_err" "$PQ_ERR" "Parquet"

# ============================================================================
# WAVE 4: gzcat, shasum, zgrep/zdiff/zless, dig/host, openssl
# ============================================================================
echo "--- Wave 4: aliases & thin shims ---"

assert_eq "w4.gzcat" "$(printf 'hello-gz\n' | "$BB" gzip | "$BB" gzcat)" "hello-gz"

H_256="$(printf 'abc' | "$BB" sha256sum)"
assert_eq "w4.shasum_256" "$(printf 'abc' | "$BB" shasum -a 256)" "$H_256"
H_1="$(printf 'abc' | "$BB" sha1sum)"
assert_eq "w4.shasum_default_1" "$(printf 'abc' | "$BB" shasum)" "$H_1"
H_512="$(printf 'abc' | "$BB" sha512sum)"
assert_eq "w4.shasum_512" "$(printf 'abc' | "$BB" shasum -a 512)" "$H_512"

printf 'line1\nneedle42\nline3\n' | "$BB" gzip > "$TMP/f1.txt.gz"
printf 'line1\nneedle99\nline3\n' | "$BB" gzip > "$TMP/f2.txt.gz"
# Verify zero PATH dependency for zgrep / zdiff / zless!
assert_contains "w4.zgrep_no_path" "$(PATH="" "$BB" zgrep 'needle42' "$TMP/f1.txt.gz")" "needle42"
ZDIFF_OUT="$(PATH="" "$BB" zdiff -u "$TMP/f1.txt.gz" "$TMP/f2.txt.gz" || true)"
assert_contains "w4.zdiff_no_path" "$ZDIFF_OUT" "-needle42"
assert_contains "w4.zdiff_plus" "$ZDIFF_OUT" "+needle99"
assert_contains "w4.zless_pipe" "$(PATH="" "$BB" zless "$TMP/f1.txt.gz")" "needle42"

# dig +short & host against a local mock UDP DNS server (offline!)
if python3 -c "import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(('127.0.0.1',0)); s.close()" 2>/dev/null; then
	python3 - "$TMP/dns.port" <<'PYEOF' &
import socket, struct, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0))
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
s.settimeout(8.0)
for _ in range(4):
    try:
        data, addr = s.recvfrom(512)
    except socket.timeout:
        break
    if len(data) < 12: continue
    txid = data[:2]
    # Find end of QNAME + QTYPE + QCLASS
    i = 12
    while i < len(data) and data[i] != 0:
        i += 1 + data[i]
    qend = i + 5
    question = data[12:qend]
    qtype = struct.unpack("!H", data[i+1:i+3])[0]
    if qtype == 1: # A -> 192.0.2.42
        hdr = txid + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0)
        ans = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + bytes([192, 0, 2, 42])
        s.sendto(hdr + question + ans, addr)
    else:
        hdr = txid + struct.pack("!HHHHH", 0x8180, 1, 0, 0, 0)
        s.sendto(hdr + question, addr)
s.close()
PYEOF
	DNS_PID=$!
	for _ in $(seq 1 40); do [[ -s "$TMP/dns.port" ]] && break; sleep 0.05; done
	DPORT="$(cat "$TMP/dns.port")"
	assert_eq "w4.dig_short" "$("$BB" dig @127.0.0.1 -p "$DPORT" +short example.test A)" "192.0.2.42"
	assert_contains "w4.host_A" "$("$BB" host -t A -p "$DPORT" example.test 127.0.0.1)" "has address 192.0.2.42"
	kill "$DNS_PID" 2>/dev/null || true
	wait "$DNS_PID" 2>/dev/null || true
fi

# openssl thin shim
assert_contains "w4.openssl_version" "$("$BB" openssl version)" "Mbed TLS"
RHEX="$("$BB" openssl rand -hex 16)"
assert_eq "w4.openssl_rand_hex_len" "${#RHEX}" "32"
assert_eq "w4.openssl_dgst_sha256" "$(printf 'abc' | "$BB" openssl dgst -sha256)" "$H_256"
assert_eq "w4.openssl_enc_b64" "$(printf 'hello' | "$BB" openssl enc -base64 | "$BB" openssl enc -base64 -d)" "hello"
if command -v openssl >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
		-keyout "$TMP/o.key" -out "$TMP/o.crt" -subj "/CN=shim.test" >/dev/null 2>&1
	X509_OUT="$("$BB" openssl x509 -in "$TMP/o.crt" -noout -subject -dates -fingerprint)"
	assert_contains "w4.openssl_x509_subj" "$X509_OUT" "CN=shim.test"
	assert_contains "w4.openssl_x509_dates" "$X509_OUT" "notAfter="
	assert_contains "w4.openssl_x509_fp" "$X509_OUT" "Fingerprint="
fi
set +e
"$BB" openssl boguscmd >/dev/null 2>&1
OSSL_RC=$?
set -e
assert_eq "w4.openssl_unsupported_rc2" "$OSSL_RC" "2"

echo "=== MUSCLE-MEMORY PARITY SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[[ "$FAIL" -eq 0 ]]
