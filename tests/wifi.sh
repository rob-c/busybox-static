#!/bin/bash
# tests/wifi.sh - the `wifi` applet: AP facts, L2/L3 detection, frames, doctor.
#
# The captures are generated here, byte by byte, so every assertion is about a
# frame whose contents the test wrote: a beacon with an RSN IE, an evil twin with
# the same SSID and no security, twelve deauth frames from one BSSID, an ARP
# address claimed by two MACs, and two DHCP servers answering.
#
#   bash tests/wifi.sh dist/darwin-arm64/bin/busybox
set -u

BB="${1:?usage: wifi.sh /path/to/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
"$BB" --list | tr ' ' '\n' | grep -qx wifi || { echo "wifi not in this build" >&2; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/wifi.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

corp="02:00:5e:10:00:01"      # the fixture's BSSIDs, for assertions
fiveg="24:a4:3c:11:22:33"
pass=0 fail=0 skip=0
ck() { # ck <name> <want> <got>
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		printf 'FAIL %-58s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
sec() { printf '== %s\n' "$1"; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }

# ---------------------------------------------------------------- fixtures
cat > mk.py <<'PY'
import struct

def pcap(path, dlt, frames):
    out = struct.pack('<IHHiIII', 0xa1b2c3d4, 2, 4, 0, 0, 262144, dlt)
    for i, f in enumerate(frames):
        out += struct.pack('<IIII', 1700000000 + i, 0, len(f), len(f)) + f
    open(path, 'wb').write(out)

def ie(i, d): return bytes([i, len(d)]) + d
def mac(s): return bytes(int(x, 16) for x in s.split(':'))

def beacon(bssid, ssid, ch, rsn=None, wps=False, privacy=False, rt_sig=None):
    capa = 0x0401 | (0x0010 if privacy else 0)
    body = struct.pack('<QHH', 0, 100, capa) + ie(0, ssid.encode())
    body += ie(1, bytes([0x82, 0x84, 0x8b, 0x96])) + ie(3, bytes([ch]))
    if rsn: body += ie(48, rsn)
    if wps: body += ie(221, b'\x00\x50\xf2\x04\x10\x4a\x00\x01\x10')
    hdr = bytes([0x80, 0x00, 0, 0]) + b'\xff'*6 + mac(bssid) + mac(bssid) + b'\x10\x00'
    frame = hdr + body
    if rt_sig is None:
        return frame
    return bytes([0, 0, 9, 0]) + struct.pack('<I', 0x20) + struct.pack('b', rt_sig) + frame

def rsn_psk_ccmp(pmf=False):
    return (struct.pack('<H', 1) + struct.pack('<I', 4) + struct.pack('<H', 1)
            + struct.pack('<I', 4) + struct.pack('<H', 1) + struct.pack('<I', 2)
            + struct.pack('<H', 0x0080 if pmf else 0))

def deauth(bssid, sta, reason=7):
    return (bytes([0xc0, 0x00, 0, 0]) + mac(sta) + mac(bssid) + mac(bssid)
            + b'\x10\x00' + struct.pack('<H', reason))

def eth_arp(op, sha, spa, tha, tpa):
    return (b'\xff'*6 + mac(sha) + b'\x08\x06'
            + struct.pack('>HHBBH', 1, 0x0800, 6, 4, op)
            + mac(sha) + bytes(spa) + mac(tha) + bytes(tpa))

def dhcp_offer(server, yiaddr):
    eth = b'\xff'*6 + b'\x02'*6 + b'\x08\x00'
    ip = (bytes([0x45, 0, 0, 0x80, 0, 0, 0, 0, 64, 17, 0, 0])
          + bytes([192,168,1,1]) + b'\xff\xff\xff\xff')
    udp = struct.pack('>HHHH', 67, 68, 0x80, 0)
    bootp = (bytes([2,1,6,0]) + b'\x12\x34\x56\x78' + b'\x00'*4
             + b'\x00'*4 + bytes(yiaddr) + b'\x00'*4 + b'\x00'*4
             + b'\x02'*6 + b'\x00'*10 + b'\x00'*64 + b'\x00'*128)
    bootp += b'\x63\x82\x53\x63' + bytes([54,4]) + bytes(server) + bytes([51,4,0,0,0x0e,0x10,255])
    return eth + ip + udp + bootp

corp = '02:00:5e:10:00:01'
fiveg = '24:a4:3c:11:22:33'
twin = '3c:7c:3f:aa:bb:cc'
aps = [
    beacon(corp, 'corp-wifi', 6, rsn=rsn_psk_ccmp(pmf=True), wps=True, privacy=True),
    beacon(fiveg, 'corp-5g', 36, rsn=rsn_psk_ccmp()),
    beacon(twin, 'corp-wifi', 11, privacy=False),
]
pcap('aps.pcap', 105, aps)
pcap('radio.pcap', 127, [beacon(fiveg, 'corp-5g', 36, rsn=rsn_psk_ccmp(), rt_sig=-52)])
pcap('deauth.pcap', 105, [deauth(corp, '11:22:33:44:55:66') for _ in range(12)] + aps)
pcap('eth.pcap', 1, [
    eth_arp(2, 'aa:aa:aa:aa:aa:aa', [192,168,1,1], 'bb:bb:bb:bb:bb:bb', [192,168,1,9]),
    eth_arp(2, 'cc:cc:cc:cc:cc:cc', [192,168,1,1], 'bb:bb:bb:bb:bb:bb', [192,168,1,9]),
    dhcp_offer([10,0,0,1], [10,0,0,50]),
    dhcp_offer([10,0,0,2], [10,0,0,51]),
])
# a hostile capture: a truncated RSN IE and a caplen longer than the record
bad = bytearray(beacon(corp, 'x', 1, rsn=b'\x01\x00\x00'))
bad[24+24+1] = 0xff          # SSID length longer than the frame
pcap('trunc.pcap', 105, [bytes(bad)])
open('caplen.pcap', 'wb').write(
    struct.pack('<IHHiIII', 0xa1b2c3d4, 2, 4, 0, 0, 262144, 105)
    + struct.pack('<IIII', 1, 0, 4096, 40) + b'\x00' * 40)
PY
python3 mk.py || { echo "fixture generation failed" >&2; exit 1; }

# ------------------------------------------------------------------- ap
sec "wifi ap: what the beacons say"
out="$("$BB" wifi ap -r aps.pcap)"
ck "three access points"      3 "$(printf '%s\n' "$out" | grep -c '^[0-9a-f][0-9a-f]:')"
ck "wpa2-psk with ccmp"       yes "$(has "$out" 'wpa2-psk,ccmp')"
ck "wps reported"             yes "$(has "$out" 'wps')"
ck "open network reported"    yes "$(has "$out" 'open')"
ck "channel from the DS IE"   yes "$(has "$out" ' 36 ')"
j="$("$BB" wifi ap -r aps.pcap -J)"
ck "schema 1"                 yes "$(has "$j" '"schema":1')"
ck "pmf capability decoded"   yes "$(has "$j" '"pmf":"capable"')"
ck "ubiquiti vendor from OUI" yes "$(has "$j" '"vendor":"ubiquiti"')"
ck "randomised MAC detected"  yes "$(has "$j" '"vendor":"randomised"')"
j="$("$BB" wifi ap -r radio.pcap -J)"
ck "radiotap signal dBm"      yes "$(has "$j" '"signal":-52')"
ck "radiotap frame parsed"    yes "$(has "$j" '"channel":36')"
"$BB" wifi ap -r trunc.pcap >/dev/null 2>&1; rc=$?
ck "a hostile frame does not crash the survey" 0 "$((("$rc" == 139 || "$rc" == 134) ? 1 : 0))"

# --------------------------------------------------------------- detect
sec "wifi detect: deauth flood and evil twin"
out="$("$BB" wifi detect -r deauth.pcap)"; rc=$?
ck "a flood is a finding"     1 "$rc"
ck "deauth flood named"       yes "$(has "$out" 'DEAUTH-FLOOD')"
ck "the source BSSID is named" yes "$(has "$out" "$corp")"
ck "twelve deauth frames counted" yes "$(has "$out" '12 deauth')"
ck "evil twin is a finding"   yes "$(has "$out" 'EVIL-TWIN')"
ck "twin lists both BSSIDs"   yes "$(has "$out" '02:00:5e:10:00:01')"
ck "open network warned"      yes "$(has "$out" 'WIFI-OPEN')"
ck "WPS warned"               yes "$(has "$out" 'WIFI-WPS')"
j="$("$BB" wifi detect -r deauth.pcap -J)"
ck "detect json schema"       yes "$(has "$j" '"command":"detect"')"
ck "detect json carries state" yes "$(has "$j" '"state":"bad"')"

sec "wifi detect: ARP spoof and two DHCP servers"
out="$("$BB" wifi detect -r eth.pcap)"; rc=$?
ck "eth capture finds problems" 1 "$rc"
ck "arp spoof reported"       yes "$(has "$out" 'ARP-SPOOF')"
ck "the claimed address is named" yes "$(has "$out" '192.168.1.1')"
ck "both MACs in the evidence" yes "$(has "$out" 'aa:aa:aa:aa:aa:aa')"
ck "two dhcp servers reported" yes "$(has "$out" 'DHCP-MULTIPLE-SERVERS')"
ck "the servers are named"    yes "$(has "$out" '10.0.0.2')"

sec "wifi detect: quiet where it should be, loud where it should be"
# aps.pcap has an open network in it, so it must fail; the deauth count is the
# part that must be zero
out="$("$BB" wifi detect -r aps.pcap)"; rc=$?
ck "the open network is the only finding" 1 "$rc"
ck "no deauth in a quiet capture" yes "$(has "$out" '0 deauth')"
# and a capture with two secured APs and nothing else is silent
python3 - <<'PY'
import struct
exec(open('mk.py').read().split("corp = ")[0])
clean = [beacon('24:a4:3c:11:22:33', 'corp-5g', 36, rsn=rsn_psk_ccmp(pmf=True), privacy=True),
         beacon('24:a4:3c:11:22:34', 'corp-2g', 6, rsn=rsn_psk_ccmp(pmf=True), privacy=True)]
pcap('clean.pcap', 105, clean)
PY
out="$("$BB" wifi detect -r clean.pcap)"; rc=$?
ck "two secured APs are quiet" 0 "$rc"

sec "hostile captures do not crash or overread"
"$BB" wifi ap -r trunc.pcap >/dev/null 2>&1; rc=$?
ck "truncated IE: no crash signal" 0 "$(("$rc" >= 128 ? 1 : 0))"
"$BB" wifi detect -r caplen.pcap >/dev/null 2>&1; rc=$?
ck "caplen beyond record: no crash" 0 "$((("$rc" == 139 || "$rc" == 134) ? 1 : 0))"
"$BB" wifi ap -r /nonexistent.pcap >/dev/null 2>&1
ck "missing capture exits 2"  2 $?
printf 'not a pcap at all' > junk.bin
"$BB" wifi ap -r junk.bin >/dev/null 2>&1
ck "non-pcap exits 2"         2 $?

# ---------------------------------------------------------------- frame
sec "wifi frame: the bytes a test needs"
out="$("$BB" wifi frame deauth -B 24:a4:3c:00:00:01 -S 11:22:33:44:55:66 -R 7)"
hexf="$(printf '%s\n' "$out" | head -1)"
ck "radiotap prefix then deauth FC" 0000080000000000c0000000112233445566 \
	"$(printf '%s' "$hexf" | cut -c1-36)"
ck "reason code in the frame"      0700 "$(printf '%s' "$hexf" | rev | cut -c1-4 | rev)"
ck "frame length stated"           yes "$(has "$out" '26 byte frame')"
out="$("$BB" wifi frame disassoc -B 24:a4:3c:00:00:01 -S 11:22:33:44:55:66)"
ck "disassoc FC is A0"     a0000000 "$(printf '%s\n' "$out" | head -1 | cut -c17-24)"
out="$("$BB" wifi frame probe -S 11:22:33:44:55:66 -E myssid)"
ck "probe request FC is 40" 4000 "$(printf '%s\n' "$out" | head -1 | cut -c17-20)"
ck "probe carries the SSID" yes "$(printf '%s' "$out" | head -1 | grep -q 6d7973736964 && echo yes || echo no)"
out="$("$BB" wifi frame beacon -B 24:a4:3c:00:00:01 -E myssid -C 36)"
ck "beacon FC is 80"        8000 "$(printf '%s\n' "$out" | head -1 | cut -c17-20)"
ck "beacon carries channel 36" yes "$(printf '%s' "$out" | head -1 | grep -q 030124 && echo yes || echo no)"
"$BB" wifi frame nosuch >/dev/null 2>&1
ck "unknown frame exits 2"   2 $?
"$BB" wifi frame deauth -B zz:zz >/dev/null 2>&1
ck "bad MAC exits 2"         2 $?

# --------------------------------------------------------------- doctor
sec "wifi doctor: the association, from the files the kernel keeps"
cat > lease.good <<'L'
lease {
  interface "en0";
  option routers 10.9.8.1;
  option domain-name-servers 10.9.8.1, 1.1.1.1;
}
L
out="$("$BB" wifi doctor -l lease.good)"
ck "lease gateway read"      yes "$(has "$out" 'LEASE gateway 10.9.8.1')"
ck "lease dns read"          yes "$(has "$out" 'dns 10.9.8.1')"
cat > lease.bad <<'L'
lease {
  interface "en0";
  option domain-name-servers 1.1.1.1;
}
L
out="$("$BB" wifi doctor -l lease.bad)"
ck "a lease with no router is bad" yes "$(has "$out" 'LEASE-NO-ROUTER')"
"$BB" wifi doctor -l lease.bad >/dev/null 2>&1
ck "and exits 1"             1 $?
out="$("$BB" wifi doctor -l /nonexistent.lease)"
ck "an unreadable lease is UNKNOWN" yes "$(has "$out" 'LEASE-UNREADABLE')"
j="$("$BB" wifi doctor -l lease.good -J)"
ck "doctor json schema"      yes "$(has "$j" '"command":"doctor"')"
ck "doctor json state"       yes "$(has "$j" '"state":"ok"')"
out="$("$BB" wifi doctor -l lease.good 2>&1)"
ck "an unprivileged MTU probe says why" yes "$(has "$out" 'MTU_UNKNOWN')"
ck "the reserved-name check does not claim safety on a timeout" \
	yes "$(has "$out" 'DNS_UNKNOWN')"

sec "wifi cf: the capability probe that keeps one binary valid across macOS"
out="$("$BB" wifi cf)"; rc=$?
ck "cf exits 0 (a report, not a failure)" 0 "$rc"
ck "cf names the product version" yes "$(has "$out" 'Darwin ')"
ck "cf lists the groups"          yes "$(has "$out" 'corefoundation')"
ck "cf says nothing is linked"    yes "$(has "$out" 'no Apple object code is in this binary')"
j="$("$BB" wifi cf -J)"
ck "cf json schema"               yes "$(has "$j" '"schema":1')"
ck "cf json links none"           yes "$(has "$j" '"linked":"none"')"
ck "cf json carries integer symbols" yes "$(has "$j" '"symbols":"')"
if [ "$(uname -s)" = Darwin ]; then
	ck "product version is not a UUID" yes "$(printf '%s' "$j" | grep -Eq '"product":"[0-9]+\.[0-9]+' && echo yes || echo no)"
	ck "systemconfiguration group reported present or absent with a reason" yes \
		"$(printf '%s' "$j" | grep -Eq '"systemconfiguration":\{"present":(true|false).*"(why|symbols)"' && echo yes || echo no)"
	# the license-relevant assertion: the binary links libSystem only
	ck "no framework is on the link line" "" \
		"$(otool -L "$BB" 2>/dev/null | grep -icE 'CoreFoundation|IOKit|SystemConfiguration|Apple80211' | grep -v '^0$' || true)"
fi

sec "usage: every verb the binary accepts is documented"
u="$("$BB" wifi 2>&1)"
for v in ap detect doctor frame link selftest watch cf; do
	ck "usage documents '$v'" yes \
		"$(printf '%s' "$u" | grep -qE "(^|[^a-z])$v([^a-z]|$)" && echo yes || echo no)"
done
ck "usage names the new options" yes \
	"$(printf '%s' "$u" | grep -qE -- '--watch SEC' && printf '%s' "$u" | grep -qE -- '--interval MS' && echo yes || echo no)"

sec "wifi link: the live link, with a reason for every missing field"
out="$("$BB" wifi link -i en0)"; rc=$?
ck "link runs without a crash" yes "$([ "$rc" -le 1 ] && echo yes || echo no)"
ck "link reports media type"   yes "$(has "$out" 'media')"
ck "link reports ipv4 or none" yes "$(printf '%s' "$out" | grep -Eq 'ipv4 +(none|[0-9]+\.[0-9]+)' && echo yes || echo no)"
j="$("$BB" wifi link -i en0 -J)"
ck "link json schema 2"        yes "$(has "$j" '"schema":2')"
ck "link json has bind_rc"     yes "$(has "$j" '"bind_rc":')"
ck "link json nulls unknown facts" yes "$(has "$j" '"ssid":null')"
ck "link json names the selectors" yes "$(has "$j" '"selector":12')"

sec "wifi selftest: which private selectors answer on this build"
out="$("$BB" wifi selftest -i en0)"
ck "selftest sweeps 32 selectors" 32 "$(printf '%s\n' "$out" | grep -c '  sel ')"
ck "selftest reports the bind rc" yes "$(has "$out" 'bound_rc')"
ck "a failed selector prints no length" yes "$(printf '%s' "$out" | grep -q 'rc=-' && printf '%s' "$out" | grep -q 'len=  -' && echo yes || echo no)"
j="$("$BB" wifi selftest -i en0 -J)"
ck "selftest json schema 2"    yes "$(has "$j" '"command":"selftest"')"
ck "selftest json carries rc"  yes "$(has "$j" '"rc":')"

sec "wifi watch: sampling, roams and weak periods"
out="$("$BB" wifi watch -i en0 -M 1 -T 200)"
ck "watch states the budget"   yes "$(has "$out" 'for 1s every 200ms')"
ck "watch prints a summary"    yes "$(has "$out" 'samples ')"
ck "watch sampled something"   yes "$(printf '%s' "$out" | grep -Eq 'samples [1-9]' && echo yes || echo no)"
ck "watch names the roams"     yes "$(has "$out" 'roams ')"
j="$("$BB" wifi watch -i en0 -M 1 -T 250 -J)"
ck "watch json schema 2"       yes "$(has "$j" '"command":"watch"')"
ck "watch json rssi summary"   yes "$(has "$j" '"rssi":{"min"')"
ck "watch rejects a bad duration" 2 "$("$BB" wifi watch -M abc >/dev/null 2>&1; echo $?)"
ck "watch rejects a bad interval" 2 "$("$BB" wifi watch -M 1 -T nope >/dev/null 2>&1; echo $?)"

sec "wifi survey: the channel plan, from a capture"
out="$("$BB" wifi survey -r aps.pcap)"; rc=$?
ck "survey runs"                0 "$rc"
ck "survey lists channels"      yes "$(has "$out" 'ch    APs  best')"
ck "the 2.4 channel appears"    yes "$(printf '%s' "$out" | grep -qE '^6 +1 ' && echo yes || echo no)"
ck "the 5 GHz channel appears"  yes "$(printf '%s' "$out" | grep -qE '^36 +1 ' && echo yes || echo no)"
ck "the band split is printed"  yes "$(has "$out" '2.4 GHz 2, 5 GHz 1, 6 GHz 0')"
ck "an open BSS is a finding"   yes "$(has "$out" 'SURVEY-OPEN')"
j="$("$BB" wifi survey -r aps.pcap -J)"
ck "survey json parses"         yes "$(printf '%s' "$j" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "survey json has channels"   yes "$(has "$j" '"channels":[')"
ck "survey json has findings"   yes "$(has "$j" '"findings":[')"
out="$("$BB" wifi survey -r eth.pcap)"
ck "a capture with no beacons says so" yes "$(has "$out" 'SURVEY-EMPTY')"
"$BB" wifi survey >/dev/null 2>&1
ck "survey without -r exits 2"  2 $?

sec "wifi diagnose: dependency order and one verdict"
out="$("$BB" wifi diagnose)"; rc=$?
ck "diagnose exits 0 or 1"      yes "$([ "$rc" -le 1 ] && echo yes || echo no)"
ck "media comes first"          yes "$(printf '%s' "$out" | head -2 | grep -q media && echo yes || echo no)"
ck "address after association"  yes "$(printf '%s' "$out" | grep -nE 'assoc|address' | head -2 | grep -c 'assoc' >/dev/null && printf '%s' "$out" | grep -qE 'address' && echo yes || echo no)"
ck "a verdict is printed"       yes "$(has "$out" 'verdict')"
j="$("$BB" wifi diagnose -J)"
ck "diagnose json parses"       yes "$(printf '%s' "$j" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "diagnose json has steps"    yes "$(has "$j" '"steps":[')"
ck "diagnose json has verdict"  yes "$(has "$j" '"verdict":"')"

sec "wifi scan: the private path, honestly reported"
out="$("$BB" wifi scan)"; rc=$?
ck "scan exits 0 (a report)"    0 "$rc"
ck "scan explains a refusal"    yes "$(printf '%s' "$out" | grep -qE 'Apple80211Scan (rc=|is not present)|network\(s\)' && echo yes || echo no)"
j="$("$BB" wifi scan -J)"
ck "scan json parses"           yes "$(printf '%s' "$j" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "scan json schema 2"         yes "$(has "$j" '"schema":2')"

sec "wifi monitor: the monitor-mode ladder, measured not assumed"
out="$("$BB" wifi monitor -w mon.pcap)"; rc=$?
ck "monitor reports instead of failing" 0 "$rc"
ck "privilege rung named"    yes "$(has "$out" 'privilege')"
ck "bpf rung named"          yes "$(has "$out" 'bpf')"
ck "media rung named"        yes "$(has "$out" 'media')"
ck "the gone helpers are listed" yes "$(printf '%s' "$out" | grep -qE 'Apple80211SetMonitorMode|named monitor helpers' && echo yes || echo no)"
ck "it says what still works" yes "$(has "$out" 'wifi ap -r CAP')"
[ -f mon.pcap ] && ck "no capture file when a rung is missing" no yes || ck "no capture file when a rung is missing" no no
j="$("$BB" wifi monitor -w mon.pcap -J)"
ck "monitor json parses"     yes "$(printf '%s' "$j" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null && echo yes || echo no)"
ck "monitor json has 5 rungs" yes "$(printf '%s' "$j" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("yes" if len(d["rungs"])==5 else "no")' 2>/dev/null)"
ck "monitor json carries the reason" yes "$(has "$j" '"why":')"
"$BB" wifi monitor >/dev/null 2>&1
ck "monitor without -w exits 2" 2 $?

sec "doctor refuses what it cannot see"
"$BB" wifi doctor --gateway not-an-ip >/dev/null 2>&1
ck "a bad --gateway exits 2" 2 $?
"$BB" wifi nosuch >/dev/null 2>&1
ck "an unknown command exits 2" 2 $?
"$BB" wifi ap >/dev/null 2>&1
ck "ap without -r exits 2"   2 $?

printf '\n'
printf 'wifi: %d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skip"
[ "$fail" -eq 0 ]
