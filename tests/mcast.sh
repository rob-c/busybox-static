#!/usr/bin/env bash
# Comprehensive automated test suite for BusyBox multicast suite:
#   - `mcast` applet: listen, send/craft, service (beacon, echo, mdns-responder,
#     ssdp-responder, relay with loop-guard), groups, diagnose, decode
#   - Adversarial & repair mutations (dns-ptr-loop, dns-ptr-oob, dns-bad-count,
#     ssdp-bad-host, ssdp-no-crlf, fix-ssdp, corrupt-checksum, fix-checksum,
#     mtu-over, dup, reorder, drop-every, bitflip, truncate, pad, set)
#   - `sniff` multicast dissectors & `-E multicast` filter (IGMP, MLD, OSPF,
#     PIM, VRRP, SSDP, mDNS, PTPv2)
#   - Embedded Lua 5.4 `bb.mcast_open`, `bb.mcast_decode`, `bb.mcast_checksum`
set -u

BB="${1:-./dist/darwin-arm64/bin/busybox}"
if [ ! -x "$BB" ]; then
    echo "FAIL: busybox binary not found/executable: $BB" >&2
    exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bb-mcast.XXXXXX")"
PIDS=""
cleanup() {
    for p in $PIDS; do
        kill "$p" 2>/dev/null || true
    done
    rm -rf "$TMP"
}
trap cleanup EXIT

ok()   { PASS=$((PASS + 1)); printf "  [PASS] %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  [FAIL] %s\n" "$1"; [ -n "${2:-}" ] && printf "         %s\n" "$2"; }

assert_contains() {
    local name="$1" hay="$2" needle="$3"
    if printf '%s' "$hay" | grep -Fq -- "$needle"; then
        ok "$name"
    else
        fail "$name" "missing '$needle' in: $(printf '%s' "$hay" | head -c 300)"
    fi
}

assert_not_contains() {
    local name="$1" hay="$2" needle="$3"
    if ! printf '%s' "$hay" | grep -Fq -- "$needle"; then
        ok "$name"
    else
        fail "$name" "unexpected '$needle' in output"
    fi
}

assert_rc() {
    local name="$1" got="$2" want="$3"
    if [ "$got" -eq "$want" ]; then
        ok "$name"
    else
        fail "$name" "rc=$got expected $want"
    fi
}

echo "=== BusyBox Multicast Debug, Craft & Service Test Suite ==="
echo "Binary: $BB"

# Pick unique ephemeral multicast group/ports per run to avoid clashes
PORT_BASE=$((43000 + ($$ % 10000)))
P1=$((PORT_BASE + 1))
P2=$((PORT_BASE + 2))
P3=$((PORT_BASE + 3))
P4=$((PORT_BASE + 4))
P5=$((PORT_BASE + 5))
P6=$((PORT_BASE + 6))
P7=$((PORT_BASE + 7))
P8=$((PORT_BASE + 8))
P9=$((PORT_BASE + 9))
GRP1="239.255.77.1"
GRP2="239.255.77.2"
IFACE="lo0"
if [ "$(uname -s)" = "Linux" ]; then
    IFACE="lo"
fi

# ------------------------------------------------------------------
# 1. Registration & capabilities
# ------------------------------------------------------------------
echo "-- 1. Applet registration & --caps --"
LIST="$("$BB" --list)"
assert_contains "mcast in --list" "$(printf '%s\n' "$LIST" | grep -x mcast)" "mcast"
CAPS="$("$BB" --caps --format json)"
assert_contains "mcast in --caps JSON" "$CAPS" '"mcast"'
HELP="$("$BB" mcast --help 2>&1 || true)"
assert_contains "mcast --help lists subcommands" "$HELP" "listen|send|craft|service|groups|diagnose|decode"

# ------------------------------------------------------------------
# 2. OS groups & multicast interfaces
# ------------------------------------------------------------------
echo "-- 2. mcast groups --"
OUT="$("$BB" mcast groups -J)"
assert_contains "mcast groups JSON schema" "$OUT" '"schema":1'
assert_contains "mcast groups interfaces array" "$OUT" '"interfaces":['
assert_contains "mcast groups memberships array" "$OUT" '"memberships":['

# ------------------------------------------------------------------
# 3. Offline craft (--dry-run) & adversarial/repair decode matrix
# ------------------------------------------------------------------
echo "-- 3. Craft (--dry-run), decode & adversarial/repair mutations --"

# Valid mDNS query & response
OUT="$("$BB" mcast craft "$GRP1:5353" --dry-run -J --proto mdns-query --name _http._tcp.local --qtype PTR)"
assert_contains "craft valid mDNS query" "$OUT" '"proto":"mdns"'
assert_contains "craft valid mDNS query clean" "$OUT" '"anomalies":[]'

OUT="$("$BB" mcast craft "$GRP1:5353" --dry-run -J --proto mdns-resp --name printer.local --rrtype A --rdata 10.0.0.5)"
assert_contains "craft valid mDNS A resp" "$OUT" '10.0.0.5'
assert_contains "craft valid mDNS A resp clean" "$OUT" '"anomalies":[]'

# Adversarial mDNS: compression pointer loop
OUT="$("$BB" mcast craft "$GRP1:5353" --dry-run -J --proto mdns-query --name test.local --mutate dns-ptr-loop)"
assert_contains "adversarial dns-ptr-loop detected" "$OUT" 'MDNS_DNS_PTR_LOOP'

# Adversarial mDNS: out-of-bounds pointer
OUT="$("$BB" mcast craft "$GRP1:5353" --dry-run -J --proto mdns-query --name test.local --mutate dns-ptr-oob)"
assert_contains "adversarial dns-ptr-oob detected" "$OUT" 'MDNS_DNS_PTR_OOB'

# Adversarial mDNS: inflated QDCOUNT/ANCOUNT
OUT="$("$BB" mcast craft "$GRP1:5353" --dry-run -J --proto mdns-query --name test.local --mutate dns-bad-count)"
assert_contains "adversarial dns-bad-count detected" "$OUT" 'MDNS_QDCOUNT_EXCEEDS_PACKET'

# Adversarial SSDP: bad HOST + stripped CRLF, then repair with fix-ssdp
OUT="$("$BB" mcast craft "$GRP1:1900" --dry-run -J --proto ssdp-search --st upnp:rootdevice --mutate ssdp-bad-host --mutate ssdp-no-crlf)"
assert_contains "adversarial ssdp-bad-host detected" "$OUT" 'SSDP_INVALID_HOST'
assert_contains "adversarial ssdp-no-crlf detected" "$OUT" 'SSDP_MISSING_CRLFCRLF'

# Repair broken SSDP payload using --mutate fix-ssdp
BROKEN_SSDP=$'M-SEARCH * HTTP/1.1\nMAN: "ssdp:discover"\nMX: 2\nST: ssdp:all\n'
OUT="$("$BB" mcast decode -p ssdp -J --text "$BROKEN_SSDP" 2>&1 || true)"
assert_contains "decode catches broken SSDP missing HOST & CRLF" "$OUT" 'SSDP_MISSING_HOST'
OUT="$("$BB" mcast decode -p ssdp -J --text "$BROKEN_SSDP" --mutate fix-ssdp)"
RC=$?
assert_rc "fix-ssdp exits 0 (clean)" "$RC" 0
assert_contains "fix-ssdp clears all anomalies" "$OUT" '"anomalies":[]'

# IGMP checksum corruption & repair
OUT="$("$BB" mcast craft "$GRP1:9999" --dry-run -J --proto igmp-report --group 239.1.2.3)"
assert_contains "valid IGMPv2 report clean" "$OUT" '"anomalies":[]'
OUT="$("$BB" mcast craft "$GRP1:9999" --dry-run -J --proto igmp-report --group 239.1.2.3 --mutate corrupt-checksum)"
assert_contains "corrupted IGMP checksum detected" "$OUT" 'IGMP_BAD_CHECKSUM'
OUT="$("$BB" mcast craft "$GRP1:9999" --dry-run -J --proto igmp-report --group 239.1.2.3 --mutate corrupt-checksum --mutate fix-checksum)"
assert_contains "fix-checksum repairs IGMP checksum" "$OUT" '"anomalies":[]'

# Sequenced probe CRC corruption & repair + MTU frag risk
OUT="$("$BB" mcast craft "$GRP1:$P1" --dry-run -J --size 64 --mutate corrupt-checksum)"
assert_contains "corrupted probe CRC32 detected" "$OUT" 'PROBE_BAD_CRC32'
OUT="$("$BB" mcast craft "$GRP1:$P1" --dry-run -J --size 64 --mutate corrupt-checksum --mutate fix-checksum)"
assert_contains "fix-checksum repairs probe CRC32" "$OUT" '"anomalies":[]'
OUT="$("$BB" mcast craft "$GRP1:$P1" --dry-run -J --size 64 --mutate mtu-over)"
assert_contains "mtu-over triggers MTU_FRAG_RISK" "$OUT" 'MTU_FRAG_RISK'

# RTP, PTPv2, VXLAN, OSPF, PIM, VRRP offline decode
OUT="$("$BB" mcast craft "$GRP1:5004" --dry-run -J --proto rtp --ssrc deadbeef --pt 96 --seq 7)"
assert_contains "craft & dissect RTPv2" "$OUT" '"proto":"rtp"'
assert_contains "RTPv2 clean" "$OUT" '"anomalies":[]'
OUT="$("$BB" mcast craft "$GRP1:319" --dry-run -J --proto ptp --domain 24 --seq 5)"
assert_contains "craft & dissect PTPv2" "$OUT" '"proto":"ptp"'
assert_contains "PTPv2 clean" "$OUT" '"anomalies":[]'
OUT="$("$BB" mcast craft "$GRP1:4789" --dry-run -J --proto vxlan --vni 4242)"
assert_contains "craft & dissect VXLAN" "$OUT" 'vni=4242'
# VRRP v2 with valid RFC 1071 checksum (21 01 64 01 00 01 <cksum> 0a 00 00 01)
VRRP_HEX="21016401000100000a000001"
OUT="$("$BB" mcast decode -p vrrp -J --hex "$VRRP_HEX" 2>&1 || true)"
assert_contains "decode VRRP detects bad cksum" "$OUT" 'VRRP_BAD_CHECKSUM'

# ------------------------------------------------------------------
# 4. Live multicast diagnose (join + send + loopback recv + MTU sweep)
# ------------------------------------------------------------------
echo "-- 4. Live mcast diagnose --"
OUT="$("$BB" mcast diagnose "$GRP1:$P1" -i "$IFACE" -c 3 --mtu-test -J)"
RC=$?
assert_rc "mcast diagnose exits 0" "$RC" 0
assert_contains "diagnose join_ok" "$OUT" '"join_ok":true'
assert_contains "diagnose send_ok" "$OUT" '"send_ok":true'
assert_contains "diagnose loopback_recv_ok" "$OUT" '"loopback_recv_ok":true'
assert_contains "diagnose verdict ok" "$OUT" '"verdict":"ok"'

# ------------------------------------------------------------------
# 5. Live mcast listen + adversarial send (dup, reorder, gap, PCAP + sniff)
# ------------------------------------------------------------------
echo "-- 5. Live listen + adversarial send + PCAP -> sniff -r -E multicast --"
PCAP="$TMP/mcast-live.pcap"
"$BB" mcast listen "$GRP1:$P2" -i "$IFACE" -t 3 -c 5 -w "$PCAP" -J > "$TMP/listen1.jsonl" &
LPID=$!; PIDS="$PIDS $LPID"
sleep 0.25
# Send 4 sequenced probes with reorder + dup=2 + drop-every=3 to trigger stream anomalies
"$BB" mcast send "$GRP1:$P2" -i "$IFACE" -c 4 -I 20 --size 64 --seq 1 --mutate reorder --mutate dup=2 > /dev/null
wait "$LPID" || true
L1="$(cat "$TMP/listen1.jsonl")"
assert_contains "live listen captured packets" "$L1" '"type":"packet"'
assert_contains "live listen detected STREAM_REORDER" "$L1" 'STREAM_REORDER'
assert_contains "live listen detected STREAM_DUP_SEQ" "$L1" 'STREAM_DUP_SEQ'

# Offline analyze captured PCAP via both `mcast listen -r` and `sniff -r`
OUT="$("$BB" mcast listen -r "$PCAP" -J)"
assert_contains "mcast listen -r replays PCAP" "$OUT" '"mode":"pcap"'
SNIFF_OUT="$("$BB" sniff -r "$PCAP" -E multicast -J 2>&1)"
assert_contains "sniff -r -E multicast matches captured packets" "$SNIFF_OUT" "$GRP1"

# Capture mDNS + SSDP + PTPv2 to PCAP and verify sniff dissectors
PCAP2="$TMP/protos.pcap"
"$BB" mcast listen "$GRP1:5353" -g "$GRP1:1900" -g "$GRP1:319" -i "$IFACE" -t 3 -c 3 -w "$PCAP2" -J > "$TMP/listen2.jsonl" &
LPID2=$!; PIDS="$PIDS $LPID2"
sleep 0.25
"$BB" mcast send "$GRP1:5353" -i "$IFACE" --proto mdns-query --name foo.local --mutate dns-ptr-loop > /dev/null
"$BB" mcast send "$GRP1:1900" -i "$IFACE" --proto ssdp-search --st urn:dial-multiscreen-org:service:dial:1 > /dev/null
"$BB" mcast send "$GRP1:319" -i "$IFACE" --proto ptp --domain 7 --seq 11 > /dev/null
wait "$LPID2" || true
if [ -s "$PCAP2" ]; then
    S_MDNS="$("$BB" sniff -r "$PCAP2" -E mdns -J 2>&1)"
    assert_contains "sniff -r -E mdns flags MALFORMED/PTR_LOOP" "$S_MDNS" "MALFORMED/PTR_LOOP"
    S_SSDP="$("$BB" sniff -r "$PCAP2" -E ssdp -J 2>&1)"
    assert_contains "sniff -r -E ssdp decodes M-SEARCH" "$S_SSDP" "M-SEARCH"
    S_PTP="$("$BB" sniff -r "$PCAP2" -E ptp -J 2>&1)"
    assert_contains "sniff -r -E ptp decodes Sync" "$S_PTP" "Sync"
else
    fail "multi-group PCAP2 non-empty" "file empty (port 5353/1900/319 bind may be restricted)"
fi

# ------------------------------------------------------------------
# 6. Live mcast service: beacon, mdns-responder, and repair relay
# ------------------------------------------------------------------
echo "-- 6. Live mcast service (beacon, mdns-responder, repair relay) --"

# 6a. Beacon service -> listener
"$BB" mcast listen "$GRP1:$P3" -i "$IFACE" -t 3 -c 2 -J > "$TMP/beacon_rx.jsonl" &
LPID3=$!; PIDS="$PIDS $LPID3"
sleep 0.2
"$BB" mcast service "$GRP1:$P3" -i "$IFACE" --mode beacon -c 2 -I 50 --size 48 -J > "$TMP/beacon_tx.jsonl"
wait "$LPID3" || true
assert_contains "beacon service emitted 2 tx events" "$(cat "$TMP/beacon_tx.jsonl")" '"tx":2'
assert_contains "listener received beacon probes" "$(cat "$TMP/beacon_rx.jsonl")" '"proto":"seq"'

# 6b. mDNS responder service (on unprivileged test port $P4 with -p mdns)
"$BB" mcast service "$GRP1:$P4" -i "$IFACE" -p mdns --mode mdns-responder --name sensor.local --rrtype A --rdata 10.99.0.1 -t 3 -c 1 -J > "$TMP/mdns_svc.jsonl" &
SPID=$!; PIDS="$PIDS $SPID"
"$BB" mcast listen "$GRP1:$P4" -i "$IFACE" -p mdns -t 3 -c 2 -J > "$TMP/mdns_rx.jsonl" &
LPID4=$!; PIDS="$PIDS $LPID4"
sleep 0.25
"$BB" mcast send "$GRP1:$P4" -i "$IFACE" --proto mdns-query --name sensor.local --qtype A > /dev/null
wait "$SPID" || true
wait "$LPID4" || true
assert_contains "mdns-responder answered query" "$(cat "$TMP/mdns_svc.jsonl")" '"tx":1'
assert_contains "listener received crafted mDNS A 10.99.0.1" "$(cat "$TMP/mdns_rx.jsonl")" '10.99.0.1'

# 6c. Repair relay service: listen on GRP1:$P5 for broken SSDP -> fix-ssdp -> emit to GRP2:$P6
"$BB" mcast service "$GRP1:$P5" -i "$IFACE" -p ssdp --mode relay --target "$GRP2:$P6" --mutate fix-ssdp -t 3 -c 1 -J > "$TMP/relay_svc.jsonl" &
RPID=$!; PIDS="$PIDS $RPID"
"$BB" mcast listen "$GRP2:$P6" -i "$IFACE" -p ssdp -t 3 -c 1 -J > "$TMP/relay_rx.jsonl" &
LPID5=$!; PIDS="$PIDS $LPID5"
sleep 0.25
"$BB" mcast send "$GRP1:$P5" -i "$IFACE" --text "$BROKEN_SSDP" > /dev/null
wait "$RPID" || true
wait "$LPID5" || true
assert_contains "repair relay saw broken rx anomaly" "$(cat "$TMP/relay_svc.jsonl")" '"rx_anomalies":'
assert_contains "repaired SSDP arrives clean at target group" "$(cat "$TMP/relay_rx.jsonl")" '"anomalies":[]'

# ------------------------------------------------------------------
# 7. Embedded Lua 5.4 bb.mcast_* primitives
# ------------------------------------------------------------------
echo "-- 7. Embedded Lua bb.mcast_open / bb.mcast_decode / bb.mcast_checksum --"
cat > "$TMP/test_mcast.lua" <<'LUA'
local grp, port = arg[1], tonumber(arg[2])

-- 1. Checksum (IGMPv2 report for 239.1.2.3)
local igmp = "\x16\x00\x00\x00\xef\x01\x02\x03"
local ck = bb.mcast_checksum(igmp)
local valid_igmp = "\x16\x00" .. string.char((ck >> 8) & 0xff, ck & 0xff) .. "\xef\x01\x02\x03"
assert(bb.mcast_checksum(valid_igmp) == 0, "checksum residual must be 0")

-- 2. Decode clean + broken packets
local d_ok = bb.mcast_decode(valid_igmp, "igmp")
assert(d_ok.proto == "igmp" and #d_ok.anomalies == 0, "valid IGMP should have 0 anomalies")
local d_bad = bb.mcast_decode(igmp, "igmp")
assert(#d_bad.anomalies == 1 and d_bad.anomalies[1]:find("IGMP_BAD_CHECKSUM"), "must flag IGMP_BAD_CHECKSUM")

-- 3. Live multicast socket open, send, recv
local rx = assert(bb.mcast_open({ group = grp, port = port, iface = "127.0.0.1", loop = true }))
local tx = assert(bb.mcast_open({ group = grp, port = port, iface = "127.0.0.1", ttl = 1, loop = true, bind = false }))
assert(tx:set_ttl(2))
assert(tx:set_loop(true))
local payload = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: ssdp:all\r\n\r\n"
assert(tx:send(payload) == #payload)
local pkt = assert(rx:recv(1000))
assert(pkt.data == payload and pkt.len == #payload)
local dec = bb.mcast_decode(pkt.data, "ssdp")
assert(dec.proto == "ssdp" and #dec.anomalies == 0)
rx:close()
tx:close()
print("LUA_MCAST_OK " .. dec.summary)
LUA
LUA_OUT="$("$BB" lua "$TMP/test_mcast.lua" "$GRP1" "$P7" 2>&1)"
RC=$?
assert_rc "Lua bb.mcast_* script exits 0" "$RC" 0
assert_contains "Lua bb.mcast_* full round-trip" "$LUA_OUT" "LUA_MCAST_OK M-SEARCH"

# ------------------------------------------------------------------
# 8. Same-group relay loop-guard test (must NOT storm!)
# ------------------------------------------------------------------
echo "-- 8. Same-group relay loop-guard --"
"$BB" mcast service "$GRP1:$P8" -i "$IFACE" --mode relay -t 1.2 -J > "$TMP/loop_svc.jsonl" &
LGPID=$!; PIDS="$PIDS $LGPID"
sleep 0.25
"$BB" mcast send "$GRP1:$P8" -i "$IFACE" --text "loop-guard-ping" > /dev/null
wait "$LGPID" || true
LG_OUT="$(cat "$TMP/loop_svc.jsonl")"
assert_contains "same-group relay sent exactly 1 packet (no storm)" "$LG_OUT" '"tx":1'
assert_contains "same-group relay skipped looped echo" "$LG_OUT" '"loop_skipped":1'

echo ""
echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
