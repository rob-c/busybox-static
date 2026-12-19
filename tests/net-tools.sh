#!/bin/bash
# proxy + sniff suite: pcap decoding, filters, pcap rewriting, and a live TCP
# relay through a local backend with its per-connection log.
#
# Loopback only, no internet, no privileges. The pcap fixture is assembled from
# a hex string so the decoder cases run anywhere; the live-capture case needs
# read access to /dev/bpf* (or root on Linux) and skips without it.
set -euo pipefail
set +m		# no job-control "Terminated" chatter when cleanup kills the helpers

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
SKIP=0
PIDS=()

ok()   { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); echo "FAIL: $1" >&2; }
skip() { SKIP=$((SKIP + 1)); echo "SKIP: $1" >&2; }

TMP="$(mktemp -d)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cleanup() {
	for p in "${PIDS[@]:-}"; do kill "$p" >/dev/null 2>&1 || true; done
	# reap them here: a killed background job otherwise makes the shell print
	# "Terminated" over the summary line
	wait >/dev/null 2>&1 || true
	rm -rf "$TMP"
}
trap cleanup EXIT
cd "$TMP"

# --------------------------------------------------------------- pcap fixture
# Two packets: IPv4/TCP SYN 127.0.0.1:1234 -> 127.0.0.1:22, and IPv4/UDP
# 10.0.0.5:5353 -> 8.8.8.8:53 with a 4-byte payload. Ethernet link type.
HEX="d4c3b2a1020004000000000000000000ffff000001000000"
HEX+="02000000""40e20100""36000000""36000000"
HEX+="001122334455""66778899aabb""0800"
HEX+="4500002800010000400600007f0000017f000001"
HEX+="04d2001600000001000000005002ffff00000000"
HEX+="03000000""40e20100""2e000000""2e000000"
HEX+="001122334455""66778899aabb""0800"
HEX+="4500002000020000401100000a00000508080808"
HEX+="14e90035000c0000""12340100"
printf '%s' "$HEX" | "$BB" xxd -r -p > fixture.pcap

# ------------------------------------------------------------ decode a pcap
out="$("$BB" sniff -r fixture.pcap)"
grep -q 'proto=tcp src=127.0.0.1:1234 dst=127.0.0.1:22 flags=S' <<<"$out" && ok \
	|| fail "decodes the TCP SYN with both ports and flags"
grep -q 'proto=udp src=10.0.0.5:5353 dst=8.8.8.8:53 payload=4' <<<"$out" && ok \
	|| fail "decodes the UDP datagram with its payload length"
grep -q 'summary packets_seen=2' <<<"$out" && ok || fail "summary counts both packets"
# the line is dated from the packet, not from the moment of the replay
grep -q '^1970-01-01T00:00:02.123456Z packet' <<<"$out" && ok \
	|| fail "a replayed packet keeps its own capture timestamp"

# JSON mode is one parseable object per line
"$BB" sniff -r fixture.pcap -J > json.txt
[[ "$(grep -c '"event":"packet"' json.txt)" == "2" ]] && ok || fail "-J emits one object per packet"
grep -q '"event":"summary"' json.txt && ok || fail "-J emits a summary object"
grep -q '"proto":"tcp"' json.txt && ok || fail "-J carries the protocol as a field"

# ---------------------------------------------------------------- the filters
# NB: capture into a variable before grepping. With `set -o pipefail`, `| grep -q`
# closes the pipe on the first match, sniff dies of SIGPIPE, and the pipeline
# reports failure even though the match succeeded.
f="$("$BB" sniff -r fixture.pcap -P tcp)"
[[ "$(grep -c 'packet len' <<<"$f")" == "1" ]] && ok || fail "-P tcp keeps only the TCP packet"
f="$("$BB" sniff -r fixture.pcap -p 53)"
grep -q 'proto=udp' <<<"$f" && ok || fail "-p 53 selects by destination port"
f="$("$BB" sniff -r fixture.pcap -p 1234)"
grep -q 'proto=tcp' <<<"$f" && ok || fail "-p selects by source port too"
f="$("$BB" sniff -r fixture.pcap -H 10.0.0.5)"
grep -q 'src=10.0.0.5' <<<"$f" && ok || fail "-H matches the source"
f="$("$BB" sniff -r fixture.pcap -H 8.8.8.8)"
grep -q 'dst=8.8.8.8' <<<"$f" && ok || fail "-H matches the destination"
f="$("$BB" sniff -r fixture.pcap -c 1)"
[[ "$(grep -c 'packet len' <<<"$f")" == "1" ]] && ok || fail "-c stops after N packets"
f="$("$BB" sniff -r fixture.pcap -x)"
grep -q 'hex=12340100' <<<"$f" && ok || fail "-x dumps the payload in hex"

# ----------------------------------------------- hardening: truncated capture
# A snaplen-truncated UDP datagram: the IP/UDP headers CLAIM a 72-byte payload
# but only 4 bytes (deadbeef) were captured (caplen 46, origlen 114). The hex
# and ascii dumps must bound themselves to the bytes actually captured
# (payload_cap), never the claimed length -- dumping to the claim reads off the
# end of the captured frame (out-of-bounds read / heap info leak).
THEX="d4c3b2a1020004000000000000000000ffff000001000000"
THEX+="05000000""00000000""2e000000""72000000"
THEX+="00112233445566778899aabb0800"
THEX+="4500006400010000401100000a00000508080808"
THEX+="14e9003500500000""deadbeef"
printf '%s' "$THEX" | "$BB" xxd -r -p > trunc.pcap
t="$("$BB" sniff -r trunc.pcap -x)"
grep -q 'payload=72' <<<"$t" && ok \
	|| fail "a truncated packet still logs the claimed payload length honestly"
grep -q 'hex=deadbeef' <<<"$t" && ok \
	|| fail "-x bounds the hex dump to the captured bytes, not the claimed length"
hx="$(sed -n 's/.*hex=\([0-9a-f]*\).*/\1/p' <<<"$t")"
[[ "${#hx}" == "8" ]] && ok \
	|| fail "-x hex length equals the captured payload (got ${#hx} chars, want 8)"
ta="$("$BB" sniff -r trunc.pcap -A)"
grep -q 'ascii=\\xde\\xad\\xbe\\xef$' <<<"$ta" && ok \
	|| fail "-A bounds the ascii dump to the 4 captured bytes"


# A second fixture: a DNS query for www.example.com and an HTTP request carrying
# a Host header, so the application sniffing is tested from real wire bytes.
AHEX="d4c3b2a1020004000000000000000000ffff0000010000000a00000000000000"
AHEX+="4b0000004b00000000112233445566778899aabb08004500003d000100004011"
AHEX+="00007f0000017f0000019c400035002900001234010000010000000000000377"
AHEX+="7777076578616d706c6503636f6d00000100010b000000000000006a0000006a"
AHEX+="00000000112233445566778899aabb08004500005c00010000400600007f0000"
AHEX+="017f0000019c411f9a00000001000000005018ffff00000000474554202f696e"
AHEX+="6465782e68746d6c20485454502f312e310d0a486f73743a206578616d706c65"
AHEX+="2e636f6d3a383039300d0a0d0a"
printf '%s' "$AHEX" | "$BB" xxd -r -p > app.pcap

# --------------------------------------------------- application sniffing
a="$("$BB" sniff -r app.pcap)"
grep -q 'dns=www.example.com' <<<"$a" && ok || fail "decodes the DNS question name"
grep -q 'http=GET /index.html HTTP/1.1' <<<"$a" && ok || fail "decodes the HTTP start line"
grep -q 'host=example.com:8090' <<<"$a" && ok || fail "pulls the Host header out of the payload"
af="$("$BB" sniff -r app.pcap -A -P tcp)"
grep -q 'ascii=GET /index.html HTTP/1.1\\r\\nHost: example.com:8090' <<<"$af" && ok \
	|| fail "-A prints the payload as escaped ASCII on one line"
[[ "$(grep -c 'packet len' <<<"$(grep -v '^$' <<<"$("$BB" sniff -r app.pcap -m index.html)")")" == "1" ]] && ok \
	|| fail "-m matches a literal payload substring"
af="$("$BB" sniff -r app.pcap -m 'EXAMPLE.COM' -I)"
grep -q 'http=' <<<"$af" && ok || fail "-I makes -m case-insensitive"
"$BB" sniff -r app.pcap -m 'no-such-string-anywhere' | grep -q 'packet len' \
	&& fail "-m rejects non-matching payloads" || ok

# ------------------------------------------------------- rewriting to pcap
"$BB" sniff -r fixture.pcap -w copy.pcap -q
# wc -c, not stat: GNU stat reads -f as "file system", not BSD's "format"
[[ "$(wc -c <copy.pcap | tr -d ' ')" == "$(wc -c <fixture.pcap | tr -d ' ')" ]] \
	&& ok || fail "-w writes a pcap of the same size"
diff <("$BB" sniff -r fixture.pcap -J | sed 's/"ts":"[^"]*"//' ) \
     <("$BB" sniff -r copy.pcap -J | sed 's/"ts":"[^"]*"//') >/dev/null \
	&& ok || fail "the rewritten pcap decodes identically"
grep -q 'packets_written=2' <("$BB" sniff -r fixture.pcap -w copy2.pcap) && ok \
	|| fail "summary reports the packets written"

# -------------------------------------------------------------- the relaying
# backend: busybox nc -l with a file on stdin writes it to the first connection
BPORT=$((20000 + RANDOM % 20000))
printf 'BACKEND-OK\n' > back.txt
# shellcheck disable=SC2086
"$BB" nc -l -p "$BPORT" < back.txt > /dev/null &
PIDS+=($!)
sleep 0.3

"$BB" proxy -L proxy.log -t 5 127.0.0.1:0 "127.0.0.1:$BPORT" > port.txt &
PPID_PROXY=$!
PIDS+=("$PPID_PROXY")
for _ in $(seq 1 50); do [[ -s port.txt ]] && break; sleep 0.1; done
PPORT="$(cat port.txt)"
[[ -n "$PPORT" ]] && ok || fail "proxy reports the port it bound when asked for 0"

got="$(timeout 5 "$BB" nc 127.0.0.1 "$PPORT" < /dev/null | tr -d '\r')"
grep -q 'BACKEND-OK' <<<"$got" && ok || fail "data relays through the proxy (got '$got')"

sleep 0.4
grep -q 'listen ' proxy.log && ok || fail "log has a listen event"
grep -q 'accept src=' proxy.log && ok || fail "log has an accept event with the peer"
grep -q "connect src=.* dst=127.0.0.1:$BPORT" proxy.log && ok || fail "log records the upstream it connected to"
grep -q 'close .*bytes_out=' proxy.log && ok || fail "log records byte counts at close"
grep -q 'reason=eof' proxy.log && ok || fail "log records why the connection ended"
kill "$PPID_PROXY" 2>/dev/null || true

# JSON log shape
"$BB" proxy -q -J -L proxy.json -t 2 127.0.0.1:0 "127.0.0.1:$BPORT" > port2.txt &
PPID_PROXY=$!
PIDS+=("$PPID_PROXY")
for _ in $(seq 1 50); do [[ -s port2.txt ]] && break; sleep 0.1; done
"$BB" nc -l -p "$BPORT" < back.txt > /dev/null &
PIDS+=($!)
sleep 0.3
kill "$PPID_PROXY" 2>/dev/null || true
# -q means no events at all: check the file stayed empty, which is the contract
[[ ! -s proxy.json ]] && ok || fail "-q writes nothing"

# serial mode serves a connection without forking
"$BB" proxy -s -L serial.log -t 5 127.0.0.1:0 "127.0.0.1:$((BPORT + 1))" > port3.txt &
PPID_PROXY=$!
PIDS+=("$PPID_PROXY")
for _ in $(seq 1 50); do [[ -s port3.txt ]] && break; sleep 0.1; done
SPORT="$(cat port3.txt)"
BPORT2=$((BPORT + 1))
"$BB" nc -l -p "$BPORT2" < back.txt > /dev/null &
PIDS+=($!)
sleep 0.3
got="$("$BB" nc 127.0.0.1 "$SPORT" < /dev/null | tr -d '\r')"
grep -q 'BACKEND-OK' <<<"$got" && ok || fail "-s relays in serial mode"
kill "$PPID_PROXY" 2>/dev/null || true

# --------------------------------------------- proxy -u: what the hop was
# A canned HTTP response on a listening nc, so the exchange needs no httpd and
# no privileged port. The client side is a canned request piped into nc.
BPORT3=$((20000 + RANDOM % 20000))
printf 'HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nBODY-HERE' > response.http
printf 'GET /index.html HTTP/1.1\r\nHost: target.example:8090\r\n\r\n' > request.http
"$BB" nc -l -p "$BPORT3" < response.http > /dev/null &
PIDS+=($!)
sleep 0.3
"$BB" proxy -u -L applog.log -t 5 127.0.0.1:0 "127.0.0.1:$BPORT3" > a_port.txt &
PIDS+=($!)
for _ in $(seq 1 50); do [[ -s a_port.txt ]] && break; sleep 0.1; done
APORT="$(cat a_port.txt 2>/dev/null || true)"
resp="$("$BB" nc 127.0.0.1 "$APORT" < request.http 2>/dev/null | tr -d '\r')"
grep -q 'BODY-HERE' <<<"$resp" && ok || fail "-u hop relays the canned response"
sleep 0.4
grep -q 'req=GET /index.html HTTP/1.1' applog.log && ok || fail "-u logs the request line"
grep -q 'host=target.example:8090' applog.log && ok || fail "-u logs the Host header"
grep -q 'status=HTTP/1.1 200 OK' applog.log && ok || fail "-u logs the response status"
grep -q 'bytes_in=.*bytes_out=' applog.log && ok || fail "-u keeps the byte accounting"


# --------------------------------------------------------------- DNS lookups
# A canned reply for id 0x1234 / example.com -> 192.0.2.7, served by a UDP nc.
# The id is pinned with -i so the test needs no resolver, no network, no root.
HEX2="123481800001000100000000076578616d706c6503636f6d0000010001c00c"
HEX2+="000100010000012c0004c0000207"
printf '%s' "$HEX2" | "$BB" xxd -r -p > reply.bin

# busybox nc cannot answer a datagram from a file on stdin, so the responder is
# a five-line perl one-shot. Skipped when perl is absent -- everything else in
# this file still runs.
udp_responder() {
	perl -MIO::Socket::INET -e '
		my ($port, $file) = @ARGV;
		open my $fh, "<", $file or die "open: $!";
		binmode $fh; local $/; my $reply = <$fh>;
		my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => $port,
			Proto => "udp") or die "bind: $!";
		for (1 .. 20) { my $buf; $s->recv($buf, 4096); $s->send($reply); }
	' "$1" "$2" &
	PIDS+=($!)
}

if command -v perl >/dev/null 2>&1; then
	HAVE_PERL=1
else
	HAVE_PERL=0
fi

if [[ "$HAVE_PERL" == 1 ]]; then
DPORT=$((20000 + RANDOM % 20000))
udp_responder "$DPORT" reply.bin
sleep 0.4
dq="$("$BB" dnsq -i 4660 -t A -s "127.0.0.1:$DPORT" -w 2 -r 1 -q example.com 2>&1 || true)"
[[ "$dq" == "192.0.2.7" ]] && ok || fail "dnsq prints the A record value (got '$dq')"
dj="$("$BB" dnsq -i 4660 -t A -s "127.0.0.1:$DPORT" -w 2 -r 1 -J example.com 2>&1 || true)"
grep -q '"event":"answer"' <<<"$dj" && ok || fail "dnsq -J emits an answer object"
grep -q '"type":"A"' <<<"$dj" && ok || fail "dnsq -J carries the record type"
grep -q '"ttl":300' <<<"$dj" && ok || fail "dnsq -J carries the TTL"
grep -q '"value":"192.0.2.7"' <<<"$dj" && ok || fail "dnsq -J carries the value"
fi	# HAVE_PERL
# an unreachable server is a failure, not a hang, and needs no responder
"$BB" dnsq -i 4660 -t A -s 127.0.0.1:1 -w 1 -r 1 -q example.com >/dev/null 2>&1 \
	&& fail "dnsq should fail when nothing answers" || ok

# ------------------------------------------------------------- UDP proxying
if [[ "$HAVE_PERL" == 1 ]]; then
DPORT2=$((20000 + RANDOM % 20000))
udp_responder "$DPORT2" reply.bin
sleep 0.4
"$BB" proxy -U -L udp.log -t 2 127.0.0.1:0 "127.0.0.1:$DPORT2" > u_port.txt &
PIDS+=($!)
for _ in $(seq 1 50); do [[ -s u_port.txt ]] && break; sleep 0.1; done
PPORT2="$(cat u_port.txt 2>/dev/null || true)"
ugot="$("$BB" dnsq -i 4660 -t A -s "127.0.0.1:$PPORT2" -w 2 -r 1 -q example.com 2>&1 || true)"
[[ "$ugot" == "192.0.2.7" ]] && ok || fail "a datagram relays through proxy -U (got '$ugot')"
sleep 3		# -t 2: the session closes only after the idle timeout expires
grep -q 'proto=udp' udp.log && ok || fail "udp log says it is udp"
grep -q 'udp_open client=' udp.log && ok || fail "udp log records the session open"
grep -q 'udp_close client=' udp.log && ok || fail "udp log records the session close"
grep -q 'bytes_in=[1-9]' udp.log && ok || fail "udp log counts bytes inbound"
grep -q 'reason=idle' udp.log && ok || fail "udp sessions expire on the idle timeout"
# the session table must not look occupied before the first datagram
[[ "$(grep -c 'udp_close' udp.log)" == "1" ]] && ok || fail "exactly one udp session, no phantom entries"
else
	skip "dnsq/udp relay: no perl for the UDP responder"
fi


# --------------------------------------------------------------- NTP queries
# A five-line SNTP responder: echo the client's transmit timestamp into the
# originate field (which is what the client validates), and answer in server
# mode. -o 0 makes it answer as a Kiss-o'-Death instead.
ntp_responder() {
	perl -MIO::Socket::INET -e '
		my ($port, $kod) = @ARGV;
		my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => $port,
			Proto => "udp") or die "bind: $!";
		for (1 .. 20) {
			my $buf;
			next unless $s->recv($buf, 1024);
			my $now = time();
			my $pkt = chr(0x24) . chr($kod ? 0 : 2) . chr(6) . chr(0xec);
			$pkt .= pack("N", 0) . pack("N", 0x1000);	# root delay / dispersion
			$pkt .= "LOCL";					# reference id
			$pkt .= pack("NN", $now + 2208988800, 0);	# reference
			$pkt .= substr($buf, 40, 8);			# originate = their transmit
			$pkt .= pack("NN", $now + 2208988800, 0);	# receive
			$pkt .= pack("NN", $now + 2208988800, 0);	# transmit
			$s->send(substr($pkt, 0, 48));
		}
	' "$1" "$2" &
	PIDS+=($!)
}

if [[ "$HAVE_PERL" == 1 ]]; then
	NPORT=$((20000 + RANDOM % 20000))
	ntp_responder "$NPORT" 0
	sleep 0.4
	so="$("$BB" sntp -p "$NPORT" -w 2 -r 1 -q 127.0.0.1 2>&1 || true)"
	grep -Eq '^[+-][0-9]+\.[0-9]{3}$' <<<"$so" && ok || fail "sntp -q prints a signed offset (got '$so')"
	sj="$("$BB" sntp -p "$NPORT" -w 2 -r 1 -J 127.0.0.1 2>&1 || true)"
	grep -q '"event":"sample"' <<<"$sj" && ok || fail "sntp -J emits a sample object"
	grep -q '"stratum":2' <<<"$sj" && ok || fail "sntp reports the stratum"
	grep -q '"offset_ms":"[+-]' <<<"$sj" && ok || fail "sntp reports a signed offset"
	grep -q '"refid":"LOCL"' <<<"$sj" && ok || fail "sntp reports the reference id"
	sc="$("$BB" sntp -p "$NPORT" -w 2 -r 1 -c 3 127.0.0.1 2>&1 || true)"
	grep -q 'jitter_ms=' <<<"$sc" && ok || fail "sntp -c computes a jitter"
	grep -q 'samples=3' <<<"$sc" && ok || fail "sntp -c takes three samples"

	# Kiss-o'-Death (stratum 0) must be reported, not used
	KP=$((NPORT + 1))
	ntp_responder "$KP" 1
	sleep 0.4
	sk="$("$BB" sntp -p "$KP" -w 2 -r 1 127.0.0.1 2>&1 || true)"
	grep -q 'reason=kiss-o-death' <<<"$sk" && ok || fail "a stratum-0 reply is rejected as kiss-o'-death"
	grep -q 'sample ' <<<"$sk" && fail "a kiss-o'-death reply was used as a sample" || ok
fi

# a server that never answers is a failure the caller can see
"$BB" sntp -w 1 -r 1 127.0.0.1 >/dev/null 2>&1 \
	&& fail "sntp should exit non-zero when no server answers" || ok

# ------------------------------------------------------------ live capture
can_capture=0
if [[ -r /dev/bpf0 ]]; then
	can_capture=1
elif [[ "$(uname -s)" == "Linux" ]] && [[ "$(id -u)" == "0" ]]; then
	can_capture=1
fi
iface=lo0
[[ "$(uname -s)" == "Linux" ]] && iface=lo
if [[ "$can_capture" == 1 ]]; then
	timeout 2 "$BB" sniff -i "$iface" -c 1 -t 2 > live.txt 2>&1 || true
	grep -q 'packet len=' live.txt && ok || fail "captures a packet from $iface"
else
	# without privileges the only correct behaviour is a clear refusal
	"$BB" sniff -i "$iface" -c 1 > cap.txt 2>&1 && fail "capture without privileges should fail" || ok
	grep -qi 'bpf\|permission\|root' cap.txt && ok || fail "the refusal explains it needs privileges"
	skip "live capture: /dev/bpf* is not readable (needs root)"
fi

# ------------------------------------------------- hostile corpora
# the wire-facing parsers under a controlled malicious peer. These need
# python3 (no third-party modules) and run the SAME binary under test, so
# an ASan build gets the corpus under ASan and a release build does not.
PY=""
for cand in python3 /Users/rcurrie/miniconda3/bin/python3 \
	/opt/homebrew/bin/python3 /usr/local/bin/python3; do
	if command -v "$cand" >/dev/null 2>&1 \
		&& "$cand" -c 'import socket,struct' >/dev/null 2>&1; then
		PY="$(command -v "$cand")"
		break
	fi
done
if [[ -n "$PY" ]]; then
	for corpus in net-httpd-hostile net-wget-hostile net-curl-hostile \
		net-dns-hostile net-trace-hostile net-mdns-hostile net-sntp-hostile \
		net-ftpd-hostile net-nc-hostile net-telnet-hostile net-tftp-hostile \
		net-tftpd-hostile net-ftp-hostile net-tls-hostile net-pcap-hostile; do
		s="$corpus.py"
		[[ -f "$SCRIPT_DIR/$s" ]] || continue
		if out="$($PY "$SCRIPT_DIR/$s" "$BB" 2>&1)"; then
			ok
		else
			fail "$corpus hostile corpus: $out"
		fi
	done
	# dns corpus doubles as an nslookup corpus (quick subset: stock
	# nslookup has no timeout flag, so its full pass is slow)
	if out="$($PY "$SCRIPT_DIR/net-ir-tools.py" "$BB" 2>&1)"; then
		ok
	else
		fail "ir-tools functional: $out"
	fi
	if out="$($PY "$SCRIPT_DIR/net-dns-hostile.py" "$BB" nslookup quick 2>&1)"; then
		ok
	else
		fail "nslookup hostile corpus: $out"
	fi
else
	skip "hostile corpora: no python3"
fi

echo
echo "net-tools: $PASS passed, $FAIL failed, $SKIP skipped"
[[ "$FAIL" -eq 0 ]]
