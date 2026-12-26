#!/bin/sh
# Comprehensive test suite for cross-platform `busybox arp`:
#   - Classic BSD (-a/-an/-v) and Linux (-e) formats
#   - Offline --from-file parsing (/proc/net/arp + BSD arp -an + simple IP MAC)
#   - Filtering (--iface, --ip CIDR/range/wildcard, --mac exact/prefix/glob/hex,
#     --vendor, --state, --complete, --incomplete, --permanent, --dynamic,
#     --laa, --dups, --no-multicast, --sort, --limit, --count, -q)
#   - Query (IP, CIDR, MAC, prefix, exit 0/1)
#   - Stats & anomaly detection (dup_mac, dup_ip / spoof)
#   - OUI vendor database lookup (MAC, prefix, vendor search, JSON)
#   - All output formats (table, bsd, linux, json, ndjson, csv, tsv, short)
#   - Watch mode (NEW / mac_changed SPOOF / REMOVED detection in text & JSON)
#   - 24-bit RGB truecolor & rainbow MAC output + clean machine formats
#   - Live OS ARP table + live unpriv/raw scan smoke test

set -eu

BB="${1:-./dist/darwin-arm64/bin/busybox}"
if [ ! -x "$BB" ]; then
	echo "ERROR: busybox binary not found at $BB" >&2
	exit 2
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok() {
	PASS=$((PASS + 1))
	printf "  PASS: %s\n" "$1"
}

fail() {
	FAIL=$((FAIL + 1))
	printf "  FAIL: %s\n" "$1" >&2
}

check() {
	desc="$1"; shift
	if "$@"; then ok "$desc"; else fail "$desc"; fi
}

check_match() {
	desc="$1"
	pat="$2"
	out="$3"
	if printf '%s\n' "$out" | grep -Eq "$pat"; then ok "$desc"; else
		fail "$desc (expected /$pat/, got: $(printf '%s' "$out" | head -n 3))"
	fi
}

check_nomatch() {
	desc="$1"
	pat="$2"
	out="$3"
	if ! printf '%s\n' "$out" | grep -Eq "$pat"; then ok "$desc"; else
		fail "$desc (unexpected /$pat/)"
	fi
}

echo "=== busybox arp test suite ($BB) ==="

# 1. Applet registration & help
check "arp in --list" sh -c '"$1" --list | grep -qx arp' _ "$BB"
HELP="$("$BB" arp --help 2>&1 || true)"
check_match "arp --help shows subcommands" "query\|get.*scan.*watch.*stats.*oui" "$(printf '%s' "$HELP" | tr '\n' ' ')"

# Fixture 1: Linux /proc/net/arp dump with rich edge cases:
#   - VMware complete dynamic (10.0.1.10)
#   - Apple permanent (10.0.1.1)
#   - Raspberry Pi published (10.0.1.20)
#   - Incomplete entry (10.0.1.30)
#   - Locally Administered / Docker (10.0.1.40, 02:42:ac:11:00:02)
#   - Generic LAA random MAC (10.0.2.5, 06:57:a1:9b:4b:a0)
#   - Multicast entry (224.0.0.251, 01:00:5e:00:00:fb)
#   - Duplicate MAC across two IPs (10.0.1.50 & 10.0.1.51 -> 00:0c:29:aa:bb:cc)
#   - IP conflict / ARP spoof (10.0.1.99 seen with TWO different MACs)
cat >"$TMP/proc_arp.txt" <<'EOF'
IP address       HW type     Flags       HW address            Mask     Device
10.0.1.10        0x1         0x2         00:50:56:11:22:33     *        eth0
10.0.1.1         0x1         0x6         3c:22:fb:aa:bb:cc     *        eth0
10.0.1.20        0x1         0xa         b8:27:eb:12:34:56     *        eth1
10.0.1.30        0x1         0x0         00:00:00:00:00:00     *        eth0
10.0.1.40        0x1         0x2         02:42:ac:11:00:02     *        docker0
10.0.2.5         0x1         0x2         06:57:a1:9b:4b:a0     *        wlan0
224.0.0.251      0x1         0x6         01:00:5e:00:00:fb     *        eth0
10.0.1.50        0x1         0x2         00:0c:29:aa:bb:cc     *        eth0
10.0.1.51        0x1         0x2         00:0c:29:aa:bb:cc     *        eth0
10.0.1.99        0x1         0x2         52:54:00:11:11:11     *        eth0
10.0.1.99        0x1         0x2         52:54:00:22:22:22     *        eth0
EOF

# Fixture 2: BSD / macOS `arp -an` output (with 1-digit hex octets!)
cat >"$TMP/bsd_arp.txt" <<'EOF'
router.local (192.168.1.1) at d4:1:c3:9e:d4:50 on en0 ifscope [ethernet]
? (192.168.1.2) at 6:57:a1:9b:4b:a0 on en0 ifscope [ethernet]
? (192.168.1.3) at (incomplete) on en0 ifscope [ethernet]
? (192.168.1.255) at ff:ff:ff:ff:ff:ff on en0 ifscope permanent [ethernet]
EOF

# 2. Basic parsing & count
CNT="$("$BB" arp --from-file "$TMP/proc_arp.txt" --count)"
check "parsed all 11 /proc/net/arp entries" test "$CNT" = "11"

BSD_OUT="$("$BB" arp --from-file "$TMP/bsd_arp.txt" -F short)"
check_match "BSD short hex octet normalized (d4:01:c3:9e:d4:50)" "192\.168\.1\.1 d4:01:c3:9e:d4:50" "$BSD_OUT"
check_match "BSD incomplete preserved" "192\.168\.1\.3 \(incomplete\)" "$BSD_OUT"

# 3. Interface filters (exact, CSV, glob)
C_ETH0="$("$BB" arp --from-file "$TMP/proc_arp.txt" -i eth0 --count)"
check "-i eth0 selects 8 entries" test "$C_ETH0" = "8"
C_CSV="$("$BB" arp --from-file "$TMP/proc_arp.txt" --iface eth1,docker0 --count)"
check "--iface eth1,docker0 selects 2 entries" test "$C_CSV" = "2"
C_GLOB="$("$BB" arp --from-file "$TMP/proc_arp.txt" --iface 'eth*' --count)"
check "--iface eth* selects 9 entries" test "$C_GLOB" = "9"

# 4. IP filters (single, CIDR, range, wildcard)
C_CIDR="$("$BB" arp --from-file "$TMP/proc_arp.txt" --ip 10.0.1.0/24 --count)"
check "--ip 10.0.1.0/24 selects 9 entries" test "$C_CIDR" = "9"
C_RNG="$("$BB" arp --from-file "$TMP/proc_arp.txt" --ip 10.0.1.1-20 --count)"
check "--ip 10.0.1.1-20 selects 3 entries (1,10,20)" test "$C_RNG" = "3"
C_WILD="$("$BB" arp --from-file "$TMP/proc_arp.txt" --ip '10.0.2.*' --count)"
check "--ip 10.0.2.* selects 1 entry" test "$C_WILD" = "1"

# 5. MAC filters (OUI prefix, dash-separated, bare hex, glob)
M_PFX="$("$BB" arp --from-file "$TMP/proc_arp.txt" --mac 00:50:56 -F short)"
check_match "--mac 00:50:56 matches 10.0.1.10" "^10\.0\.1\.10 00:50:56:11:22:33$" "$M_PFX"
M_DASH="$("$BB" arp --from-file "$TMP/proc_arp.txt" --mac B8-27-EB -F short)"
check_match "--mac B8-27-EB (case-insensitive dash) matches 10.0.1.20" "^10\.0\.1\.20 b8:27:eb:12:34:56$" "$M_DASH"
M_HEX="$("$BB" arp --from-file "$TMP/proc_arp.txt" --mac 3c22fb -F short)"
check_match "--mac 3c22fb (bare hex) matches 10.0.1.1" "^10\.0\.1\.1 3c:22:fb:aa:bb:cc$" "$M_HEX"
M_GLOB="$("$BB" arp --from-file "$TMP/proc_arp.txt" --mac '52:54:00:*' --count)"
check "--mac 52:54:00:* matches 2 QEMU entries" test "$M_GLOB" = "2"

# 6. Vendor & attribute filters
C_VMW="$("$BB" arp --from-file "$TMP/proc_arp.txt" --vendor vmware --count)"
check "--vendor vmware matches 3 entries (00:50:56 + 2x 00:0c:29)" test "$C_VMW" = "3"
C_APPLE="$("$BB" arp --from-file "$TMP/proc_arp.txt" --vendor Apple --count)"
check "--vendor Apple matches 1 entry" test "$C_APPLE" = "1"
C_INC="$("$BB" arp --from-file "$TMP/proc_arp.txt" --incomplete --count)"
check "--incomplete matches 1 entry" test "$C_INC" = "1"
C_COMP="$("$BB" arp --from-file "$TMP/proc_arp.txt" --complete --count)"
check "--complete matches 10 entries" test "$C_COMP" = "10"
C_PERM="$("$BB" arp --from-file "$TMP/proc_arp.txt" --permanent --count)"
check "--permanent matches 2 entries (10.0.1.1 & 224.0.0.251)" test "$C_PERM" = "2"
C_NOMC="$("$BB" arp --from-file "$TMP/proc_arp.txt" --no-multicast --count)"
check "--no-multicast excludes 224.0.0.251 (10 left)" test "$C_NOMC" = "10"
C_LAA="$("$BB" arp --from-file "$TMP/proc_arp.txt" --laa --count)"
check "--laa matches 4 LAA entries (Docker 02:42:ac, random 06:57:a1, 2x QEMU 52:54:00)" test "$C_LAA" = "4"
C_ST="$("$BB" arp --from-file "$TMP/proc_arp.txt" --state permanent,incomplete --count)"
check "--state permanent,incomplete matches 3 entries" test "$C_ST" = "3"

# 7. Anomaly detection (--dups)
DUPS_OUT="$("$BB" arp --from-file "$TMP/proc_arp.txt" --dups)"
C_DUPS="$("$BB" arp --from-file "$TMP/proc_arp.txt" --dups --count)"
check "--dups detects 4 anomalous entries (2 dup_mac + 2 dup_ip)" test "$C_DUPS" = "4"
check_match "dup_mac tagged [DUP-MAC]" "10\.0\.1\.50.*\[DUP-MAC\]" "$DUPS_OUT"
check_match "dup_ip tagged [SPOOF/IP-CONFLICT]" "10\.0\.1\.99.*\[SPOOF/IP-CONFLICT\]" "$DUPS_OUT"

# 8. Sorting & limit & quiet exit codes
FIRST_MAC="$("$BB" arp --from-file "$TMP/proc_arp.txt" --complete --sort mac --limit 1 -F short)"
check_match "--sort mac --limit 1 picks lowest MAC (00:0c:29)" "00:0c:29:aa:bb:cc" "$FIRST_MAC"
check "-q exits 0 on match" "$BB" arp --from-file "$TMP/proc_arp.txt" --ip 10.0.1.10 -q
if "$BB" arp --from-file "$TMP/proc_arp.txt" --ip 10.99.99.99 -q; then
	fail "-q should exit 1 when no match"
else
	ok "-q exits 1 on miss"
fi

# 9. Query subcommand
Q_HIT="$("$BB" arp query 10.0.1.20 --from-file "$TMP/proc_arp.txt" -J)"
check_match "arp query 10.0.1.20 returns Raspberry Pi JSON" '"vendor":"Raspberry Pi"' "$Q_HIT"
if "$BB" arp query 198.51.100.42 --from-file "$TMP/proc_arp.txt" -q; then
	fail "arp query miss should exit 1"
else
	ok "arp query miss exits 1"
fi

# 10. Stats subcommand (text + JSON)
STATS_JSON="$("$BB" arp stats --from-file "$TMP/proc_arp.txt" -J)"
check "arp stats -J is valid JSON with accurate anomaly counts" \
	"$BB" jq -e '.schema == 1 and .total == 11 and .complete == 10 and .incomplete == 1 and .dup_mac_entries == 2 and .ip_conflict_entries == 2 and .vendors["VMware"] == 3' \
	<<EOF >/dev/null
$STATS_JSON
EOF

# 11. OUI subcommand
OUI_MAC="$("$BB" arp oui 00:50:56:de:ad:be -J)"
check "arp oui MAC JSON returns VMware" \
	"$BB" jq -e '.oui == "00:50:56" and .vendor == "VMware" and .laa == false' \
	<<EOF >/dev/null
$OUI_MAC
EOF
OUI_PFX="$("$BB" arp oui b8-27-eb)"
check_match "arp oui prefix resolves Raspberry Pi" "b8:27:eb.*Raspberry Pi" "$OUI_PFX"
OUI_VND="$("$BB" arp oui ubiquiti -J)"
check "arp oui vendor search returns multiple Ubiquiti OUIs" \
	"$BB" jq -e '.count >= 10' <<EOF >/dev/null
$OUI_VND
EOF
if "$BB" arp oui no-such-vendor-xyz >/dev/null; then
	fail "arp oui unknown vendor should exit 1"
else
	ok "arp oui unknown vendor exits 1"
fi

# 12. All output formats + jq/CSV/TSV verification
JSON_OUT="$("$BB" arp --from-file "$TMP/proc_arp.txt" -J)"
check "-J emits valid schema-1 JSON" \
	"$BB" jq -e '.schema == 1 and .count == 11 and (.entries | length) == 11 and .summary.anomalies == 4' \
	<<EOF >/dev/null
$JSON_OUT
EOF
NDJSON_LINES="$("$BB" arp --from-file "$TMP/proc_arp.txt" -F ndjson | "$BB" jq -c '.ip' | wc -l | tr -d ' ')"
check "-F ndjson emits 11 valid JSON lines" test "$NDJSON_LINES" = "11"
CSV_OUT="$("$BB" arp --from-file "$TMP/proc_arp.txt" -F csv)"
check_match "-F csv has header and data" "^ip,hostname,mac,vendor,iface,state" "$CSV_OUT"
TSV_OUT="$("$BB" arp --from-file "$TMP/proc_arp.txt" -F tsv)"
check_match "-F tsv uses tabs" "^ip	hostname	mac	vendor" "$TSV_OUT"
BSD_FMT="$("$BB" arp --from-file "$TMP/proc_arp.txt" -a -n)"
check_match "-a -n emits BSD format" "\? \(10\.0\.1\.1\) at 3c:22:fb:aa:bb:cc on eth0 permanent \[Apple\]" "$BSD_FMT"
LIN_FMT="$("$BB" arp --from-file "$TMP/proc_arp.txt" -e)"
check_match "-e emits Linux tabular format" "Address.*HWtype.*HWaddress.*Flags.*Iface" "$LIN_FMT"

# 13. Watch mode: detect NEW, SPOOF (mac_changed), and REMOVED events live!
cat >"$TMP/watch_arp.txt" <<'EOF'
10.0.0.1 00:50:56:00:00:01 eth0
10.0.0.2 3c:22:fb:00:00:02 eth0
EOF
(
	sleep 0.15
	cat >"$TMP/watch_arp.txt" <<'EOF'
10.0.0.1 52:54:00:de:ad:be eth0
10.0.0.3 b8:27:eb:00:00:03 eth0
EOF
) &
WATCH_OUT="$("$BB" arp watch --from-file "$TMP/watch_arp.txt" --interval 80 --cycles 5 -F ndjson)"
wait
check_match "watch detects MAC spoof (mac_changed)" '"event":"mac_changed".*"POSSIBLE_ARP_SPOOF".*"old_mac":"00:50:56:00:00:01"' "$WATCH_OUT"
check_match "watch detects NEW entry" '"event":"new".*"ip":"10\.0\.0\.3"' "$WATCH_OUT"
check_match "watch detects REMOVED entry" '"event":"removed".*"ip":"10\.0\.0\.2"' "$WATCH_OUT"

# 14. 24-bit RGB truecolor & rainbow MACs (and clean machine formats)
RGB_OUT="$(BB_COLOR=always "$BB" arp --from-file "$TMP/proc_arp.txt" --limit 2)"
check_match "BB_COLOR=always emits 24-bit RGB escapes on table" "$(printf '\033')\[38;2;" "$RGB_OUT"
PURE_JSON="$(BB_COLOR=always "$BB" arp --from-file "$TMP/proc_arp.txt" -J --limit 2)"
check_nomatch "BB_COLOR=always never pollutes -J JSON with ANSI" "$(printf '\033')\[" "$PURE_JSON"
PURE_TSV="$(BB_COLOR=always "$BB" arp --from-file "$TMP/proc_arp.txt" -F tsv --limit 2)"
check_nomatch "BB_COLOR=always never pollutes -F tsv with ANSI" "$(printf '\033')\[" "$PURE_TSV"

# 15. Live OS table + live scan smoke test
LIVE_STATS="$("$BB" arp stats -J)"
check "live OS arp stats -J succeeds and returns valid schema-1 JSON" \
	"$BB" jq -e '.schema == 1 and .subcmd == "stats"' <<EOF >/dev/null
$LIVE_STATS
EOF
LIVE_SCAN="$("$BB" arp scan 127.0.0.1 -W 100 -r 0 -J || true)"
check "live arp scan 127.0.0.1 -J returns valid JSON" \
	"$BB" jq -e '.schema == 1 and .applet == "arp"' <<EOF >/dev/null
$LIVE_SCAN
EOF

echo "=== Summary: PASS=$PASS FAIL=$FAIL ==="
test "$FAIL" -eq 0
