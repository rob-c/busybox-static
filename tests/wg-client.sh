#!/bin/bash
# tests/wg-client.sh - cross-platform tests for lightweight WireGuard client (`wg`).
#
# Verifies on Darwin, Linux and FreeBSD:
#   - Applet registration (`wg` and `wireguard`)
#   - RFC 7748 X25519 exact public-key test vectors (Alice & Bob)
#   - `wg genkey`, `wg pubkey`, `wg genpsk`, `wg show -c CONF` (text + JSON)
#   - Full Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s live handshake (without & with PSK)
#   - Cryptographic rejection of wrong PSK and unauthorized static key
#   - End-to-end encrypted ICMP Echo (`wg ping` <-> `wg listen --echo`, ChaCha20-Poly1305)
#   - Error handling & zero crashes
#
# Usage: ./tests/wg-client.sh [path/to/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-wg-XXXXXX")" || exit 1
LPIDS=()
cleanup() {
	for p in "${LPIDS[@]:-}"; do
		[ -n "$p" ] && kill -9 "$p" 2>/dev/null
		[ -n "$p" ] && wait "$p" 2>/dev/null || true
	done
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0; FAIL=0; SIGNALS=0
ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-48s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
ck_re() {
	if [[ "$3" =~ $2 ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-48s no /%s/ in [%s]\n' "$1" "$2" "$(printf '%s' "$3" | head -3 | tr '\n' ' ')"
	fi
}
run() {
	timeout 20 "$BB" "$@" </dev/null 2>&1
	local r=$?
	case $r in
	132|133|134|135|136|138|139)
		SIGNALS=$((SIGNALS+1))
		printf 'CRASH rc=%d: %s\n' "$r" "$*"
		;;
	esac
	return $r
}
json_ok() {
	python3 -c 'import json,sys; d=json.load(sys.stdin); assert isinstance(d,dict); print("json ok")' 2>/dev/null
}

OS="$(uname -s)"
echo "=== wg-client ($OS): $BB ==="

echo "== 1. Registration & RFC 7748 X25519 Test Vectors =="
ck "list has wg"          '1' "$("$BB" --list | tr ' ' '\n' | grep -cx wg)"
ck "list has wireguard"   '1' "$("$BB" --list | tr ' ' '\n' | grep -cx wireguard)"

# RFC 7748 Section 6.1 Alice & Bob vectors
ALICE_PRIV="dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo="
ALICE_PUB_WANT="hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo="
BOB_PRIV="XasIfmJKikt54X+Lg4AO5m87sSkmGLb9HC+LJ/+I4Os="
BOB_PUB_WANT="3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08="

ALICE_PUB="$(printf '%s\n' "$ALICE_PRIV" | "$BB" wg pubkey)"
ck "rfc7748 alice pubkey (stdin)" "$ALICE_PUB_WANT" "$ALICE_PUB"
BOB_PUB="$("$BB" wg pubkey "$BOB_PRIV")"
ck "rfc7748 bob pubkey (arg)"     "$BOB_PUB_WANT" "$BOB_PUB"

echo "== 2. Key generation & config parsing (wg show) =="
S_PRIV="$(run wg genkey)"; RC=$?
ck "genkey exit 0"        0 "$RC"
ck "genkey len 44"        44 "${#S_PRIV}"
C_PRIV="$(run wg genkey)"
ck "genkey unique"        1 "$([ "$S_PRIV" != "$C_PRIV" ] && echo 1 || echo 0)"
S_PUB="$("$BB" wg pubkey "$S_PRIV")"
C_PUB="$("$BB" wg pubkey "$C_PRIV")"
ck "pubkey len 44"        44 "${#S_PUB}"
PSK="$(run wg genpsk)"; RC=$?
ck "genpsk exit 0"        0 "$RC"
ck "genpsk len 44"        44 "${#PSK}"
BAD_PSK="$(run wg genpsk)"

# Pick free UDP port for loopback WG responder
PORT="$(python3 -c 'import socket; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"

cat > "$T/client.conf" <<EOF
[Interface]
PrivateKey = $C_PRIV
Address = 10.200.200.2/24
MTU = 1420

[Peer]
PublicKey = $S_PUB
PresharedKey = $PSK
Endpoint = 127.0.0.1:$PORT
AllowedIPs = 10.200.200.0/24
PersistentKeepalive = 25
EOF

OUT="$(run wg show -c "$T/client.conf")"; RC=$?
ck "show text exit 0"     0 "$RC"
ck_re "show local pubkey" "$(printf '%s' "$C_PUB" | sed 's/[+/]/\\&/g')" "$OUT"
ck_re "show peer pubkey"  "$(printf '%s' "$S_PUB" | sed 's/[+/]/\\&/g')" "$OUT"
ck_re "show psk hidden"   'preshared key: \(hidden\)' "$OUT"
ck_re "show endpoint"     "127\.0\.0\.1:${PORT}" "$OUT"

OUT_J="$(run wg show -c "$T/client.conf" -J)"; RC=$?
ck "show json exit 0"     0 "$RC"
ck "show json valid"      'json ok' "$(printf '%s' "$OUT_J" | json_ok)"
ck_re "show json psk"     '"preshared_key":true' "$OUT_J"

echo "== 3. Live Noise_IKpsk2 Handshake + Encrypted Tunnel Ping (with PSK) =="
"$BB" wg listen -k "$S_PRIV" -P "$C_PUB" -S "$PSK" -l "127.0.0.1:$PORT" --echo -s 15 2>"$T/srv.log" &
LPID=$!; LPIDS+=("$LPID"); disown "$LPID" 2>/dev/null || true
sleep 0.2

OUT="$(run wg handshake -c "$T/client.conf" -t 2000)"; RC=$?
ck "handshake+psk exit 0" 0 "$RC"
ck_re "handshake+psk OK"  'handshake OK.*psk=yes' "$OUT"

OUT_HJ="$(run wireguard handshake -c "$T/client.conf" -t 2000 -J)"; RC=$?
ck "wireguard alias hs exit 0" 0 "$RC"
ck "handshake json valid" 'json ok' "$(printf '%s' "$OUT_HJ" | json_ok)"
ck_re "handshake json ok" '"ok":true.*"psk":true' "$OUT_HJ"

OUT_P="$(run wg ping -c "$T/client.conf" -n 3 -t 2000 10.200.200.1)"; RC=$?
ck "wg ping text exit 0"  0 "$RC"
ck_re "wg ping chacha"    'encrypted=ChaCha20Poly1305' "$OUT_P"
ck_re "wg ping 3/3 ok"    '3 transmitted, 3 received \(0% loss\)' "$OUT_P"

OUT_PJ="$(run wg ping -c "$T/client.conf" -n 2 -t 2000 -J 10.200.200.1)"; RC=$?
ck "wg ping json exit 0"  0 "$RC"
ck "wg ping json valid"   'json ok' "$(printf '%s' "$OUT_PJ" | json_ok)"
ck_re "wg ping json 2/2"  '"ok":true.*"sent":2,"received":2' "$OUT_PJ"

echo "== 4. Cryptographic Security Rejection (Wrong PSK & Unauthorized Peer) =="
OUT_BPSK="$(run wg handshake -k "$C_PRIV" -P "$S_PUB" -S "$BAD_PSK" -e "127.0.0.1:$PORT" -t 400 -J)"; RC=$?
ck "wrong psk rejected"   1 "$RC"
ck_re "wrong psk ok=false" '"ok":false' "$OUT_BPSK"

ROGUE_PRIV="$(run wg genkey)"
OUT_ROGUE="$(run wg handshake -k "$ROGUE_PRIV" -P "$S_PUB" -S "$PSK" -e "127.0.0.1:$PORT" -t 400)"; RC=$?
ck "rogue peer rejected"  1 "$RC"

echo "== 5. Live Noise_IKpsk2 Handshake without PSK =="
PORT2="$(python3 -c 'import socket; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
"$BB" wg listen -k "$S_PRIV" -P "$C_PUB" -l "127.0.0.1:$PORT2" --echo -s 10 2>"$T/srv2.log" &
LPID2=$!; LPIDS+=("$LPID2"); disown "$LPID2" 2>/dev/null || true
sleep 0.2
OUT_NOPSK="$(run wg handshake -k "$C_PRIV" -P "$S_PUB" -e "127.0.0.1:$PORT2" -t 2000 -J)"; RC=$?
ck "handshake nopsk exit 0" 0 "$RC"
ck_re "handshake nopsk ok" '"ok":true.*"psk":false' "$OUT_NOPSK"

echo "== 6. Validation & Error Handling =="
OUT_E="$(run wg)"; RC=$?
ck "wg no-args fails"     1 "$([ "$RC" -ne 0 ] && echo 1 || echo 0)"
OUT_E="$(run wg bogus)"; RC=$?
ck "wg unknown cmd fails" 1 "$([ "$RC" -ne 0 ] && echo 1 || echo 0)"
OUT_E="$(run wg pubkey "not-base64!!!")"; RC=$?
ck "wg bad key fails"     1 "$([ "$RC" -ne 0 ] && echo 1 || echo 0)"

echo
echo "wg-client ($OS): $PASS passed, $FAIL failed, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
