#!/bin/bash
# Tests for Tier 3 coding-agent applets: http, ports, toml, dotenv, codec, semver.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

PASS=0
FAIL=0
ck() {
	local name="$1" want="$2" got="$3"
	if [[ "$got" == "$want" ]]; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: want [$want], got [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}
ck_re() {
	local name="$1" pat="$2" got="$3"
	if printf '%s' "$got" | "$BB" grep -qE -- "$pat"; then
		PASS=$((PASS + 1))
	else
		echo "FAIL [$name]: expected regex [$pat] in [$got]" >&2
		FAIL=$((FAIL + 1))
	fi
}

echo "== Tier 3: toml =="
cat > Cargo.toml <<'EOF'
[package]
name = "demo"
version = "0.1.0"
edition = "2021"

[dependencies]
serde = { version = "1.0", features = ["derive"] }
nums = [1, 2, 3]
flag = true
EOF
ck "toml -c validates" "0" "$("$BB" toml -c -f Cargo.toml; echo $?)"
ck "toml -g .package.name" "demo" "$("$BB" toml -f Cargo.toml -g .package.name)"
ck "toml -g .dependencies.serde.version" "1.0" "$("$BB" toml -f Cargo.toml -g .dependencies.serde.version)"
ck "toml -g .dependencies.nums[1]" "2" "$("$BB" toml -f Cargo.toml -g .dependencies.nums[1])"
ck "toml -g .dependencies.flag -t" "boolean" "$("$BB" toml -f Cargo.toml -g .dependencies.flag -t)"
T_JSON="$("$BB" toml -f Cargo.toml -F json)"
ck "toml -F json valid json" "0" "$(printf '%s\n' "$T_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
"$BB" toml -f Cargo.toml --set -g .package.version --value "0.2.0" >/dev/null
ck "toml --set updated version" "0.2.0" "$("$BB" toml -f Cargo.toml -g .package.version)"
"$BB" toml -f Cargo.toml --delete -g .package.edition >/dev/null
ck "toml --delete removed edition" "1" "$("$BB" toml -f Cargo.toml -g .package.edition >/dev/null 2>&1; echo $?)"

echo "== Tier 3: dotenv =="
cat > app.env <<'EOF'
# database config
DATABASE_URL="postgres://localhost/db"
API_SECRET=supersecretvalue
PORT=8080
EOF
ck "dotenv -c validates" "0" "$("$BB" dotenv -c -f app.env; echo $?)"
ck "dotenv -g PORT" "8080" "$("$BB" dotenv -f app.env -g PORT)"
ck "dotenv -g DATABASE_URL unquoted" "postgres://localhost/db" "$("$BB" dotenv -f app.env -g DATABASE_URL)"
DE_KEYS="$("$BB" dotenv -f app.env -k)"
ck "dotenv -k omits secret value" "0" "$(printf '%s\n' "$DE_KEYS" | "$BB" grep -c 'supersecretvalue' || true)"
DE_RED="$("$BB" dotenv -f app.env -r -F json)"
ck "dotenv -r -F json valid" "0" "$(printf '%s\n' "$DE_RED" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "dotenv -r hides secret" "0" "$(printf '%s\n' "$DE_RED" | "$BB" grep -c 'supersecretvalue' || true)"
"$BB" dotenv -f app.env --set PORT=9090 >/dev/null
ck "dotenv --set updates PORT" "9090" "$("$BB" dotenv -f app.env -g PORT)"
"$BB" dotenv -f app.env --delete API_SECRET >/dev/null
ck "dotenv --delete removes key" "1" "$("$BB" dotenv -f app.env -g API_SECRET >/dev/null 2>&1; echo $?)"

cat > cfg.ini <<'EOF'
[server]
host = 127.0.0.1
port = 3000
EOF
ck "dotenv --ini reads section.key" "3000" "$("$BB" dotenv --ini -f cfg.ini -g server.port)"

echo "== Tier 3: codec =="
ck "codec url-encode" "hello%20world%21%2F%3Fa%3Db" "$("$BB" codec url-encode 'hello world!/?a=b')"
ck "codec url-decode" "hello world!/?a=b" "$("$BB" codec url-decode 'hello%20world%21%2F%3Fa%3Db')"
UP_JSON="$("$BB" codec url-parse -F json 'https://user:pass@example.com:8443/v1/items?k=v#frag')"
ck "codec url-parse json valid" "0" "$(printf '%s\n' "$UP_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "codec url-parse host" "example.com" "$(printf '%s\n' "$UP_JSON" | "$BB" json -g .host)"
ck "codec url-parse port" "8443" "$(printf '%s\n' "$UP_JSON" | "$BB" json -g .port)"
B64U="$("$BB" codec b64url-encode 'hello+world/foo=bar')"
ck "codec b64url roundtrip" "hello+world/foo=bar" "$("$BB" codec b64url-decode "$B64U")"

# JWT decode (header {"alg":"HS256","typ":"JWT"}, payload {"sub":"42","exp":4102444800})
HDR="$("$BB" codec b64url-encode '{"alg":"HS256","typ":"JWT"}')"
PAY="$("$BB" codec b64url-encode '{"sub":"42","exp":4102444800}')"
JWT_OUT="$("$BB" codec jwt -F json "${HDR}.${PAY}.fakesig")"
ck "codec jwt valid json" "0" "$(printf '%s\n' "$JWT_OUT" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "codec jwt sub=42" "42" "$(printf '%s\n' "$JWT_OUT" | "$BB" json -g .payload.sub)"
ck "codec jwt not expired" "false" "$(printf '%s\n' "$JWT_OUT" | "$BB" json -g .expired)"

# HMAC-SHA256 known RFC 4231 test vector: key="key", msg="The quick brown fox jumps over the lazy dog"
MAC="$("$BB" codec hmac -a sha256 -k key 'The quick brown fox jumps over the lazy dog')"
ck "codec hmac sha256 RFC vector" "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8" "$MAC"

echo "== Tier 3: semver =="
SV_JSON="$("$BB" semver parse -F json 'v1.2.3-alpha.1+build.9')"
ck "semver parse valid json" "0" "$(printf '%s\n' "$SV_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "semver parse major" "1" "$(printf '%s\n' "$SV_JSON" | "$BB" json -g .major)"
ck "semver parse pre" "alpha.1" "$(printf '%s\n' "$SV_JSON" | "$BB" json -g .prerelease)"
ck "semver compare 1.0.0-alpha < 1.0.0" "-1" "$("$BB" semver compare 1.0.0-alpha 1.0.0)"
ck "semver compare 2.0.0 > 1.9.9" "1" "$("$BB" semver compare 2.0.0 1.9.9)"
ck "semver sort" "$(printf '1.0.0-alpha\n1.0.0\n1.2.0\n2.0.0')" "$(printf '2.0.0\n1.0.0\n1.2.0\n1.0.0-alpha\n' | "$BB" semver sort)"
ck "semver satisfies ^1.2.0 (1.9.0 ok)" "0" "$("$BB" semver satisfies 1.9.0 '^1.2.0' >/dev/null; echo $?)"
ck "semver satisfies ^1.2.0 (2.0.0 no)" "1" "$("$BB" semver satisfies 2.0.0 '^1.2.0' >/dev/null; echo $?)"
ck "semver satisfies ~1.2.3 (1.2.9 ok)" "0" "$("$BB" semver satisfies 1.2.9 '~1.2.3' >/dev/null; echo $?)"
ck "semver satisfies ~1.2.3 (1.3.0 no)" "1" "$("$BB" semver satisfies 1.3.0 '~1.2.3' >/dev/null; echo $?)"
ck "semver satisfies OR range" "0" "$("$BB" semver satisfies 2.1.0 '>=1.0.0 <1.5.0 || ^2.0.0' >/dev/null; echo $?)"

echo "== Tier 3: ports =="
P_JSON="$("$BB" ports -F json)"
ck "ports -F json valid json" "0" "$(printf '%s\n' "$P_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
ck "ports -F json sockets is array" "array" "$(printf '%s\n' "$P_JSON" | "$BB" json -g .sockets -t)"

echo "== Tier 3: http (argument/error validation + loopback if permitted) =="
ck "http rejects bad scheme non-zero" "1" "$(! "$BB" http ftp://example.com >/dev/null 2>&1 && echo 1 || echo 0)"
# Try spinning up busybox httpd on 127.0.0.1 ephemeral port if sandbox permits local bind
mkdir -p www && printf '{"hello":"http"}\n' > www/data.json
# -h needs the absolute docroot: httpd chdirs into it before serving
# -f keeps the server in this process tree (so $! is the server), and -h needs the
# absolute docroot: httpd chdirs into it before serving
"$BB" httpd -f -p 127.0.0.1:18765 -h "$PWD/www" 2>/dev/null &
HTTPD_PID=$!
if sleep 0.2 && "$BB" nc -z 127.0.0.1 18765 2>/dev/null; then
	H_JSON="$("$BB" http -F json http://127.0.0.1:18765/data.json)"
	ck "http GET json valid" "0" "$(printf '%s\n' "$H_JSON" | "$BB" json -c >/dev/null 2>&1; echo $?)"
	# the payload key is "status" (see http --help); "http_status" never existed
	ck "http GET status 200" "200" "$(printf '%s\n' "$H_JSON" | "$BB" json -g .status)"
	ck_re "http GET body" 'hello' "$H_JSON"
	# Kill only the server this check started: `pidof httpd` would take out every
	# other httpd on the machine, including a developer's own.
	kill "$HTTPD_PID" 2>/dev/null || true
else
	kill "$HTTPD_PID" 2>/dev/null || true
	echo "note: loopback httpd bind restricted in this environment; skipping live http GET check"
fi

echo "tier3-coding-applets: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
