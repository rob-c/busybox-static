#!/bin/bash
# Coverage driver for the network-facing applets, with the emphasis on the TLS
# stack: networking/tls*.c is ~5.7k lines that only ever runs when something
# completes a handshake, and none of the other suites does one.
#
#   ./tests/cov-tls-net.sh [dist/darwin-arm64/bin/busybox]
#
# Every peer here is local and started by the suite:
#   * python3 http.server wrapped in ssl, with an RSA cert and an EC cert, so both
#     of busybox's key paths are exercised (TLS 1.2 and 1.3 select different ones);
#   * busybox httpd for the plain-HTTP side, including CGI, auth and Range;
#   * busybox tcpsvd/udpsvd fronting ftpd and a TCP echo, for the inetd-style apps.
# Nothing reaches off-box, and everything listens on 127.0.0.1 with a port the
# suite proved free.  Servers are killed by the EXIT trap.
#
# Hosts without python3 or openssl skip the TLS section with a note instead of
# failing: a missing host tool says nothing about the binary.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=()
cleanup() {
	for p in "${PIDS[@]}"; do kill "$p" >/dev/null 2>&1; done
	pkill -f "$T/" >/dev/null 2>&1 || true
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SIGNALS=0
SKIP=0

ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	(
		eval "$snip"
	) </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# free_port <start>: first port in <start>..<start+15> that nothing answers on
free_port() {
	local p
	for p in $(seq "$1" $(( $1 + 15 ))); do
		if ! "$BB" nc -z -w 1 127.0.0.1 "$p" >/dev/null 2>&1; then
			echo "$p"
			return 0
		fi
	done
	echo "$1"
}

wait_listen() { # wait_listen <port>
	local i
	for i in $(seq 1 40); do
		if "$BB" waitfor --tcp "127.0.0.1:$1" --timeout 0.2 >/dev/null 2>&1; then return 0; fi
		sleep 0.05
	done
	return 1
}

# ---------------------------------------------------------------- fixtures
mkdir -p www/cgi-bin
printf 'plain-body\n' >www/a.txt
printf '<html><body>index here</body></html>\n' >www/index.html
printf '#!/bin/sh\necho "Content-Type: text/plain"\necho\necho cgi-ok\n' >www/cgi-bin/hello.cgi
chmod +x www/cgi-bin/hello.cgi
"$BB" dd if=/dev/zero of=www/big.bin bs=1024 count=8 2>/dev/null

# ---------------------------------------------------------------- httpd (plain)
HP="$(free_port 19501)"
"$BB" httpd -f -v -p "127.0.0.1:$HP" -h www -M 16 -K 2 >httpd.log 2>&1 &
PIDS+=($!)
if wait_listen "$HP"; then
	U="http://127.0.0.1:$HP"
	ck "httpd serves file" "plain-body" "$("$BB" wget -q -O - "$U/a.txt")"
	ck "httpd serves index" "1" "$("$BB" wget -q -O - "$U/" | "$BB" grep -c 'index here')"
	ck "httpd 404 rc" "1" "$("$BB" wget -q -O - "$U/nosuch.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd -S shows status" "1" "$("$BB" wget -S -q "$U/a.txt" 2>&1 | "$BB" grep -c 'HTTP/1')"
	ck "httpd HEAD via --spider" "0" "$("$BB" wget -q --spider "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd --spider missing" "1" "$("$BB" wget -q --spider "$U/nosuch" >/dev/null 2>&1; echo $?)"
	ck "httpd -O FILE" "0" "$("$BB" wget -q -O saved.txt "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd -O wrote body" "1" "$("$BB" grep -c 'plain-body' saved.txt)"
	ck "httpd -P DIR" "0" "$(mkdir -p dl; "$BB" wget -q -P dl "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd -P saved" "0" "$("$BB" test -s dl/a.txt; echo $?)"
	ck "httpd -c continue completes the file" "11" \
		"$(printf 'pla' >cont.txt; "$BB" wget -q -c -O cont.txt "$U/a.txt" >/dev/null 2>&1; "$BB" wc -c <cont.txt | "$BB" tr -d ' ')"
	ck "httpd Range request" "1" \
		"$("$BB" http -H 'Range: bytes=0-4' "$U/a.txt" | "$BB" grep -c '^plain$' || echo 0)"
	# httpd answers 501 to POST on a static path, so the client sees a failure:
	# the code path still runs, and that is what this drives.
	ck "httpd POST data" "1" "$("$BB" wget -q -O - --post-data 'x=1' "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd POST file" "1" \
		"$(printf 'body\n' >post.txt; "$BB" wget -q -O - --post-file post.txt "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd --header" "0" "$("$BB" wget -q -O - --header 'X-Test: 1' "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd -U agent" "0" "$("$BB" wget -q -O - -U 'cov/1.0' "$U/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd CGI GET" "1" "$("$BB" wget -q -O - "$U/cgi-bin/hello.cgi" | "$BB" grep -c 'cgi-ok')"
	ck "httpd -d url decode" "a b" "$("$BB" httpd -d 'a%20b')"
	ck "httpd -e html encode" "&#60;a&#62;" "$("$BB" httpd -e '<a>')"
	ck "httpd -m md5 crypt" "1" "$("$BB" httpd -m 'pw' | "$BB" grep -c '^\$1\$')"
	# directory listings are not compiled in here: the request 404s, which is the
	# path worth exercising
	x "$BB wget -q -O - \"$U/noidx/\""
	mkdir -p www/noidx && printf 'x\n' >www/noidx/f.txt
	ck "httpd wget timeout" "1" "$("$BB" wget -q -T 1 -O - "http://127.0.0.1:1/x" >/dev/null 2>&1; echo $?)"
else
	SKIP=$((SKIP + 20))
	echo "skip: busybox httpd did not come up on $HP"
fi

# auth + conf: a protected directory
AP="$(free_port 19531)"
mkdir -p www2/priv && printf 'secret\n' >www2/priv/p.txt
printf '/priv:covuser:covpass\n' >"$T/httpd.conf"
"$BB" httpd -f -p "127.0.0.1:$AP" -h www2 -c "$T/httpd.conf" -r cov >httpd2.log 2>&1 &
PIDS+=($!)
if wait_listen "$AP"; then
	A="http://127.0.0.1:$AP"
	ck "httpd auth refuses" "1" "$("$BB" wget -q -O - "$A/priv/p.txt" >/dev/null 2>&1; echo $?)"
	# the 401 body is httpd's own page; wget prints the status on stderr
	ck "httpd auth 401 body" "1" \
		"$("$BB" wget -q -O - "$A/priv/p.txt" 2>&1 | "$BB" grep -c '401')"
	ck "httpd auth accepts user" "1" "$("$BB" wget -q -O - "http://covuser:covpass@127.0.0.1:$AP/priv/p.txt" | "$BB" grep -c secret)"
else
	SKIP=$((SKIP + 3))
	echo "skip: httpd auth instance did not come up"
fi

# ---------------------------------------------------------------- inetd-style pairs
SP="$(free_port 19561)"
"$BB" tcpsvd -v 127.0.0.1 "$SP" "$BB" ftpd -w -S www >tcpsvd.log 2>&1 &
PIDS+=($!)
if wait_listen "$SP"; then
	ck "ftpd refuses bad login" "1" \
		"$("$BB" ftpget -u nosuchuser -p nopass -P "$SP" 127.0.0.1 got.txt a.txt >/dev/null 2>&1; echo $?)"
	ck "ftpd login error text" "1" \
		"$("$BB" ftpput -u nosuchuser -p nopass -P "$SP" 127.0.0.1 up.txt a.txt 2>&1 | "$BB" grep -c '53[0-9]')"
	x "$BB ftpget -u nosuchuser -p nopass -P $SP 127.0.0.1 got.txt a.txt"
	# a raw control-channel conversation reaches the command parser past login
	x "$BB sh -c \"printf 'USER nobody\\r\\nPASS x\\r\\nQUIT\\r\\n' | $BB nc -w 2 127.0.0.1 $SP\""
else
	SKIP=$((SKIP + 3))
	echo "skip: tcpsvd/ftpd did not come up on $SP"
fi

# nc: echo pair over TCP, UDP and a unix socket
EP="$(free_port 19591)"
"$BB" nc -l -p "$EP" >nc.out 2>&1 &
NCPID=$!
PIDS+=($NCPID)
sleep 0.3
ck "nc client to nc server" "0" "$(printf 'echo-me\n' | "$BB" nc -w 2 127.0.0.1 "$EP" >/dev/null 2>&1; echo $?)"
sleep 0.2
ck "nc server received" "1" "$("$BB" grep -c 'echo-me' nc.out)"
UP="$(free_port 19611)"
"$BB" nc -u -l -p "$UP" >ncu.out 2>&1 &
PIDS+=($!)
sleep 0.3
x "printf 'udp-me\n' | $BB nc -u -w 1 127.0.0.1 $UP"
# nc -e is deliberately compiled out (CONFIG_NC_EXEC=n) for container security
ck "nc -e is disabled" "1" "$("$BB" nc -l -p 0 -e "$BB" echo hello >/dev/null 2>&1; echo $?)"
x "$BB nc -v -w 1 127.0.0.1 1"
x "$BB nc -o dump.hex -w 1 127.0.0.1 1"
x "$BB nc -n -w 1 127.0.0.1 1"
x "$BB nc -u -w 1 127.0.0.1 1"
x "printf 'x\n' | $BB nc -i 0.1 -w 1 127.0.0.1 1"
ck "nc usage" "1" "$("$BB" nc >/dev/null 2>&1; echo $?)"
# the tftp client retries for a long time on its own, so our timeout ends it
ck "tftp client gives up late" "143" "$("$BB" timeout 3 "$BB" tftp -g -r f -l tf.txt 127.0.0.1 19999 >/dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------- TLS
if command -v openssl >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -keyout rsa.key -out rsa.crt -days 2 -nodes \
		-subj '/CN=127.0.0.1' -addext 'subjectAltName=IP:127.0.0.1' >/dev/null 2>&1
	openssl ecparam -name prime256v1 -genkey -noout -out ec.key >/dev/null 2>&1
	openssl req -x509 -key ec.key -out ec.crt -days 2 -subj '/CN=127.0.0.1' \
		-addext 'subjectAltName=IP:127.0.0.1' >/dev/null 2>&1
	mkdir -p tlsroot && printf 'tls-body\n' >tlsroot/index.html && printf 'other\n' >tlsroot/o.txt
	cat >tlssrv.py <<'PY'
import http.server, ssl, sys
port, cert, key, maxv = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
root = sys.argv[5]
import functools
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=root)
srv = http.server.HTTPServer(('127.0.0.1', port), handler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
if maxv == '12':
    ctx.maximum_version = ssl.TLSVersion.TLSv1_2
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
PY
	for spec in "rsa.crt rsa.key 12" "ec.crt ec.key 13"; do
		set -- $spec
		port="$(free_port "$((19701 + RANDOM % 60))")"
		python3 tlssrv.py "$port" "$1" "$2" "$3" tlsroot >"tls.$port.log" 2>&1 &
		PIDS+=($!)
		if wait_listen "$port"; then
			TU="https://127.0.0.1:$port"
			ck "wget https $3 handshake" "tls-body" \
				"$("$BB" wget -q --no-check-certificate -O - "$TU/index.html")"
			ck "wget https $3 cert check fails" "1" \
				"$("$BB" wget -q -T 5 -O - "$TU/index.html" >/dev/null 2>&1; echo $?)"
			ck "http https $3 -k" "tls-body" "$("$BB" http -k "$TU/index.html")"
			ck "http https $3 -F json" "1" "$("$BB" http -k -F json "$TU/index.html" | "$BB" grep -c '"status":200')"
			ck "http https $3 cert reject" "1" \
				"$("$BB" http -T 5 "$TU/index.html" >/dev/null 2>&1; echo $?)"
			ck "http https $3 -i headers" "1" "$("$BB" http -k -i "$TU/index.html" | "$BB" grep -c 'HTTP/1\.[01] 200')"
			ck "http https $3 POST" "0" \
				"$("$BB" http -k -X POST -d 'a=1' "$TU/index.html" >/dev/null 2>&1; echo $?)"
			ck "http https $3 404" "1" "$("$BB" http -k -f "$TU/nosuch" >/dev/null 2>&1; echo $?)"
		else
			SKIP=$((SKIP + 8))
			echo "skip: TLS server ($spec) did not come up"
		fi
	done
	# cert: inspect and verify against a CA bundle built from the cert itself
	ck "cert verify own ca" "0" "$("$BB" cert verify --ca rsa.crt rsa.crt >/dev/null 2>&1; echo $?)"
	ck "cert verify wrong ca" "1" "$("$BB" cert verify --ca ec.crt rsa.crt >/dev/null 2>&1; echo $?)"
	ck "cert inspect json sans" "1" "$("$BB" cert inspect -F json rsa.crt | "$BB" grep -c '127.0.0.1')"
	ck "cert inspect expired flag" "1" "$("$BB" cert inspect rsa.crt | "$BB" grep -c '^expired=false')"
else
	SKIP=$((SKIP + 20))
	echo "skip: openssl/python3 absent; TLS checks skipped"
fi

# ---------------------------------------------------------------- address tools
ck "ipcalc network" "NETWORK=192.168.1.0" "$("$BB" ipcalc -n 192.168.1.10/24)"
ck "ipcalc broadcast" "1" "$("$BB" ipcalc -b 192.168.1.10/24 | "$BB" grep -c '^BROADCAST=')"
ck "ipcalc netmask" "1" "$("$BB" ipcalc -m 10.0.0.1/8 | "$BB" grep -c '^NETMASK=')"
ck "ipcalc prefix" "1" "$("$BB" ipcalc -p 10.0.0.1/8 | "$BB" grep -c '^PREFIX=8')"
# this ipcalc has no -4/-6; -h resolves through DNS, so it is exercised, not pinned
x "$BB ipcalc -4 10.0.0.1/8"
x "$BB ipcalc -6 fd00::1/64"
x "$BB ipcalc -h 192.168.1.1"
ck "ipcalc bad input" "1" "$("$BB" ipcalc -n not-an-address >/dev/null 2>&1; echo $?)"
x "$BB ipcalc -s 24 192.168.1.5"
# the loopback interface is lo0 on Darwin and FreeBSD, lo on Linux
LO=lo0; "$BB" ifconfig -a 2>/dev/null | "$BB" grep -q '^lo0' || LO=lo
ck "ifconfig -a" "1" "$("$BB" ifconfig -a | "$BB" grep -cE "^$LO[: ]")"
ck "ifconfig lo0" "1" "$("$BB" ifconfig "$LO" | "$BB" grep -c '127.0.0.1')"
x "$BB ifconfig nosuch0"
x "$BB ifconfig $LO up"
ck "ip addr" "2" "$("$BB" ip addr | "$BB" grep -cE "^[0-9]+: $LO:|127\.0\.0\.1")"
ck "ip link" "1" "$("$BB" ip link | "$BB" grep -cE "^[0-9]+: $LO:")"
ck "ip route" "0" "$("$BB" ip route >/dev/null 2>&1; echo $?)"
x "$BB ip neigh"
x "$BB ip -4 addr"
x "$BB ip addr add 10.9.9.9/32 dev lo0"
ck "ip usage" "1" "$("$BB" ip nosuchobject >/dev/null 2>&1; echo $?)"
ck "route -n" "0" "$("$BB" route -n >/dev/null 2>&1; echo $?)"
x "$BB route add 10.1.2.3 gw 127.0.0.1"
x "$BB netstat -tan"
x "$BB netstat -rn"
ck "ping is refused to non-root" "1" "$("$BB" ping -c 1 127.0.0.1 >/dev/null 2>&1; echo $? | "$BB" grep -cE '^(1|2)$')"
x "$BB ping -c 1 -W 1 192.0.2.1"
x "$BB ping6 -c 1 ::1"
ck "nslookup unknown fails" "1" "$("$BB" timeout 8 "$BB" nslookup nosuch.invalid >/dev/null 2>&1; echo $?)"
x "$BB nslookup"
x "$BB nslookup 127.0.0.1"
ck "hostname" "1" "$("$BB" hostname | "$BB" grep -c .)"
ck "dnsdomainname rc" "0" "$("$BB" dnsdomainname >/dev/null 2>&1; echo $? || true)"
ck "pscan local" "1" "$("$BB" pscan -p 1 127.0.0.1 2>&1 | "$BB" grep -c 'Scanning')"
x "$BB pscan -p 19501-19502 127.0.0.1"
ck "whois usage" "1" "$("$BB" whois >/dev/null 2>&1; echo $?)"

echo
echo "cov-tls-net: $PASS passed, $FAIL failed, $SNIPS snippets, $SIGNALS signal deaths, $SKIP skipped"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
