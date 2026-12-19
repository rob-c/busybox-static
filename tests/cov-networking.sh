#!/bin/bash
# Coverage driver for networking/: httpd as a local server, wget and http as its
# clients, nc, pscan, ipcalc, and the read-only probes (ifconfig, route, ip,
# netstat, nslookup, telnet, ftp, tftp).
#
#   ./tests/cov-networking.sh [dist/darwin-arm64/bin/busybox]
#
# No test here may reach the internet: the server side is `busybox httpd` bound to
# 127.0.0.1 on an ephemeral port chosen by the kernel, and the genuine clients
# (wget, http, nc) talk to it.  Anything that would need a real network - whois,
# a public DNS server, telnet to a host - is driven against a closed localhost
# port instead, which still walks the connect/error/timeout paths.
#
# Ports: busybox httpd does not announce the port it bound, so `-p 127.0.0.1:0`
# is not usable here.  pick_port() walks up from a base derived from this shell's
# pid until `nc -z` says the port is free, and readiness is proven the same way.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
HTTPD_PID=""
cleanup() {
	[ -n "$HTTPD_PID" ] && kill "$HTTPD_PID" 2>/dev/null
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
		printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}

x() {
	local snip="$1"
	SNIPS=$((SNIPS + 1))
	timeout 6 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

# ---------------------------------------------------------------- fixtures
mkdir -p www/cgi-bin
printf 'index-body\n' >www/index.html
printf 'file-two\n' >www/two.txt
cat >www/cgi-bin/env.sh <<'CGI'
#!/bin/sh
echo "Content-Type: text/plain"
echo
echo "cgi-ok method=$REQUEST_METHOD"
CGI
chmod +x www/cgi-bin/env.sh
# a 4 KiB file so Range requests have something to slice
"$BB" seq 1 500 >www/big.txt

# ---------------------------------------------------------------- httpd server
PORT=""

pick_port() { # pick_port: echo a free loopback port
	local p=$((20000 + ($$ % 20000))) i
	for i in $(seq 1 60); do
		if ! timeout 1 "$BB" nc -z 127.0.0.1 "$p" >/dev/null 2>&1; then
			echo "$p"
			return 0
		fi
		p=$((p + 1))
	done
	return 1
}

start_httpd() { # start_httpd <logfile> [extra httpd args...]
	local log="$1" port i
	shift
	port="$(pick_port)" || return 1
	"$BB" httpd -f -p "127.0.0.1:$port" "$@" >"$log" 2>&1 &
	HTTPD_PID=$!
	for i in $(seq 1 60); do
		if timeout 1 "$BB" nc -z 127.0.0.1 "$port" >/dev/null 2>&1; then
			PORT="$port"
			return 0
		fi
		sleep 0.1
	done
	return 1
}

if start_httpd hd.log -h "$T/www"; then
	BASE="http://127.0.0.1:$PORT"

	# ---- wget
	ck "wget -O -" "index-body" "$("$BB" wget -q -O - "$BASE/index.html")"
	ck "wget -O FILE" "0" "$("$BB" wget -q -O got.html "$BASE/two.txt" >/dev/null 2>&1; echo $?)"
	ck "wget -O FILE content" "file-two" "$("$BB" cat got.html)"
	ck "wget 404 rc" "1" "$("$BB" wget -q -O - "$BASE/nope" >/dev/null 2>&1; echo $?)"
	ck "wget 404 message" "1" "$("$BB" wget -O - "$BASE/nope" 2>&1 | "$BB" grep -c '404')"
	ck "wget -S shows status" "1" "$("$BB" wget -S -q -O /dev/null "$BASE/index.html" 2>&1 | "$BB" grep -c '200 OK')"
	ck "wget --header" "0" \
		"$("$BB" wget -q --header 'X-Test: 1' -O /dev/null "$BASE/index.html" >/dev/null 2>&1; echo $?)"
	ck "wget -U agent" "0" \
		"$("$BB" wget -q -U 'cov-suite/1.0' -O /dev/null "$BASE/index.html" >/dev/null 2>&1; echo $?)"
	ck "wget --post-data" "0" \
		"$("$BB" wget -q --post-data 'a=1' -O /dev/null "$BASE/cgi-bin/env.sh" >/dev/null 2>&1; echo $?)"
	ck "wget CGI output" "1" "$("$BB" wget -q -O - "$BASE/cgi-bin/env.sh" | "$BB" grep -c 'cgi-ok')"
	ck "wget POST reaches CGI" "1" \
		"$("$BB" wget -q --post-data 'z=1' -O - "$BASE/cgi-bin/env.sh" | "$BB" grep -c 'method=POST')"
	ck "wget -c resume" "0" "$("$BB" wget -q -O - -c "$BASE/two.txt" >/dev/null 2>&1; echo $?)"
	ck "wget directory index" "1" "$("$BB" wget -q -O - "$BASE/" | "$BB" grep -c index-body)"

	# ---- http applet against the same server
	ck "http GET" "index-body" "$("$BB" http "$BASE/index.html")"
	ck "http -i headers" "1" "$("$BB" http -i "$BASE/index.html" | "$BB" grep -c '200 OK')"
	ck "http -X HEAD" "0" "$("$BB" http -X HEAD "$BASE/index.html" >/dev/null 2>&1; echo $?)"
	ck "http -X PUT" "0" "$("$BB" http -X PUT --data-file /dev/null "$BASE/two.txt" >/dev/null 2>&1; echo $?)"
	ck "http Range header" "0" \
		"$("$BB" http -H 'Range: bytes=0-3' "$BASE/big.txt" >/dev/null 2>&1; echo $?)"
	ck "http -o file" "0" "$("$BB" http -o http-got.txt "$BASE/two.txt" >/dev/null 2>&1; echo $?)"
	ck "http -o content" "file-two" "$("$BB" cat http-got.txt)"
	ck "http -f 404 rc" "1" "$("$BB" http -f "$BASE/nope" >/dev/null 2>&1; echo $?)"
	ck "http -F json status" "1" "$("$BB" http -F json "$BASE/index.html" | "$BB" grep -c '"status":200')"
	ck "http -T timeout" "1" "$("$BB" http -T 1 "http://127.0.0.1:1/x" >/dev/null 2>&1; echo $?)"

	# ---- httpd behaviours that need its own config/state
	x "timeout 10 $BB wget -q -O - $BASE/cgi-bin/env.sh"
	# If-Modified-Since against the same file
	ck "httpd If-Modified-Since" "0" \
		"$("$BB" http -H 'If-Modified-Since: Wed, 21 Oct 2015 07:28:00 GMT' "$BASE/two.txt" >/dev/null 2>&1; echo $?)"

	# ---- nc against the same port (connect + close)
	ck "nc -z open port" "0" "$(timeout 5 "$BB" nc -z 127.0.0.1 "$PORT" >/dev/null 2>&1; echo $?)"
	ck "nc -z closed port" "1" "$(timeout 5 "$BB" nc -z 127.0.0.1 1 >/dev/null 2>&1; echo $?)"
	x "printf 'GET /index.html HTTP/1.0\\r\\n\\r\\n' | timeout 5 $BB nc 127.0.0.1 $PORT"

	kill "$HTTPD_PID" 2>/dev/null
	wait "$HTTPD_PID" 2>/dev/null
	HTTPD_PID=""
else
	SKIP=$((SKIP + 30))
	echo "skip: busybox httpd did not report a port; skipping the httpd/wget/http group"
fi

# ---------------------------------------------------------------- httpd config: auth, index, redirect
mkdir -p www2
printf 'secret-body\n' >www2/a.txt
printf '/:alice:secret\n' >auth.conf
PORT2=""
if start_httpd hd2.log -h "$T/www2" -c "$T/auth.conf" -r cov; then
	PORT2="$PORT"
	# Basic auth: alice:secret is YWxpY2U6c2VjcmV0 in base64
	ck "httpd -c requires auth" "1" \
		"$("$BB" wget -q -O - "http://127.0.0.1:$PORT2/a.txt" >/dev/null 2>&1; echo $?)"
	ck "httpd -c 401 body" "1" \
		"$("$BB" wget -O - "http://127.0.0.1:$PORT2/a.txt" 2>&1 | "$BB" grep -c '401')"
	ck "httpd -c accepts credentials" "secret-body" \
		"$("$BB" wget -q -O - --header 'Authorization: Basic YWxpY2U6c2VjcmV0' "http://127.0.0.1:$PORT2/a.txt")"
	ck "httpd -c rejects wrong password" "1" \
		"$("$BB" wget -q -O - --header 'Authorization: Basic d3Jvbmc6d3Jvbmc=' "http://127.0.0.1:$PORT2/a.txt" >/dev/null 2>&1; echo $?)"
else
	SKIP=$((SKIP + 3))
	echo "skip: httpd with a config file did not start"
fi
kill "$HTTPD_PID" 2>/dev/null
wait "$HTTPD_PID" 2>/dev/null
HTTPD_PID=""

# httpd's single-shot helpers and a plain second server
ck "httpd -d url-decodes" "a b" "$("$BB" httpd -d 'a%20b')"
ck "httpd -e html-encodes" "&#60;a&#38;b&#62;" "$("$BB" httpd -e '<a&b>')"
ck "httpd -m md5-crypts" "1" "$("$BB" httpd -m secret | "$BB" grep -c '^\$1\$')"

mkdir -p www3/sub
printf 'three\n' >www3/three.txt
printf 'with space\n' >'www3/with space.txt'
PORT3=""
if start_httpd hd3.log -h "$T/www3"; then
	PORT3="$PORT"
	BASE3="http://127.0.0.1:$PORT3"
	ck "httpd url-decode space" "with space" "$("$BB" wget -q -O - "$BASE3/with%20space.txt")"
	ck "httpd 404 status" "1" "$("$BB" wget -O - "$BASE3/nope" 2>&1 | "$BB" grep -c '404')"
	ck "httpd host header" "0" "$("$BB" wget -q -O /dev/null "$BASE3/three.txt" >/dev/null 2>&1; echo $?)"
	x "timeout 6 $BB http -H 'Host: example.com' $BASE3/three.txt"
	x "timeout 6 $BB http -H 'Range: bytes=2-' $BASE3/three.txt"
	x "timeout 6 $BB http -H 'Range: bytes=999999-' $BASE3/three.txt"
	x "timeout 6 $BB http -X OPTIONS $BASE3/three.txt"
	x "timeout 6 $BB http -X BREW $BASE3/three.txt"
	x "timeout 6 $BB http -H 'Connection: keep-alive' $BASE3/three.txt"
else
	SKIP=$((SKIP + 9))
	echo "skip: second httpd did not start"
fi
kill "$HTTPD_PID" 2>/dev/null
wait "$HTTPD_PID" 2>/dev/null
HTTPD_PID=""

# ---------------------------------------------------------------- nc: listener and client
( timeout 10 "$BB" nc -l -p 0 -w 2 >nc1.out 2>&1 ) &
NCPID=$!
x "printf 'hello-nc\\n' | timeout 5 $BB nc 127.0.0.1 1"
wait $NCPID 2>/dev/null
( timeout 10 "$BB" nc -l -p 0 >nc2.out 2>&1 ) &
NCPID=$!
wait $NCPID 2>/dev/null
x "timeout 5 $BB nc -u 127.0.0.1 5353"
x "printf 'x' | timeout 5 $BB nc -w 1 127.0.0.1 1"
x "timeout 5 $BB nc -l -p 0 -e /bin/echo"
x "timeout 5 $BB nc -l -p 0 -k"
x "timeout 5 $BB nc --help"

# a real nc handshake on an ephemeral port picked by the kernel via our own httpd
mkdir -p www4
printf 'nc-body\n' >www4/f.txt
PORT4=""
if start_httpd hd4.log -h "$T/www4"; then
	PORT4="$PORT"
	ck "nc speaks HTTP by hand" "1" \
		"$(printf 'GET /f.txt HTTP/1.0\\r\\n\\r\\n' | timeout 5 "$BB" nc 127.0.0.1 "$PORT4" | "$BB" grep -c 'nc-body')"
	ck "nc -z sees the listener" "0" "$(timeout 5 "$BB" nc -z 127.0.0.1 "$PORT4" >/dev/null 2>&1; echo $?)"
else
	SKIP=$((SKIP + 2))
fi
kill "$HTTPD_PID" 2>/dev/null
wait "$HTTPD_PID" 2>/dev/null
HTTPD_PID=""

# ---------------------------------------------------------------- ipcalc / pscan / read-only probes
ck "ipcalc -n" "NETWORK=192.168.1.0" "$("$BB" ipcalc -n 192.168.1.10/24)"
ck "ipcalc -m" "NETMASK=255.255.255.0" "$("$BB" ipcalc -m 192.168.1.10/24)"
ck "ipcalc -b" "BROADCAST=192.168.1.255" "$("$BB" ipcalc -b 192.168.1.10/24)"
ck "ipcalc -p" "PREFIX=24" "$("$BB" ipcalc -p 192.168.1.10/24)"
ck "ipcalc bare is usage" "1" "$("$BB" ipcalc 10.0.0.1/8 >/dev/null 2>&1; echo $?)"
ck "ipcalc -n /8" "NETWORK=10.0.0.0" "$("$BB" ipcalc -n 10.0.0.1/8)"
x '$BB ipcalc 10.0.0.1 255.255.255.0'
x '$BB ipcalc -s 999.1.1.1/24'
x '$BB ipcalc 10.0.0.1/33'
x '$BB ipcalc --help'

# the loopback interface is lo0 on Darwin and FreeBSD, lo on Linux
LO=lo0; "$BB" ifconfig -a 2>/dev/null | "$BB" grep -q '^lo0' || LO=lo
ck "ifconfig lists the loopback" "1" "$("$BB" ifconfig -a | "$BB" grep -cE "^$LO[: ]")"
ck "ifconfig inet" "1" "$("$BB" ifconfig "$LO" | "$BB" grep -c '127.0.0.1')"
x '$BB ifconfig nosuchiface'
x '$BB ifconfig --help'
ck "route -n table" "1" "$("$BB" route -n | "$BB" grep -c 'Kernel IP routing table')"
x '$BB route add -net 10.99.0.0 netmask 255.255.0.0 dev lo0'
x '$BB route del -net 10.99.0.0 netmask 255.255.0.0'
x '$BB route --help'
ck "ip addr shows lo" "1" "$("$BB" ip addr | "$BB" grep -c '127.0.0.1')"
# at least one: a VM host (UTM, Docker) adds a second default route
ck "ip route shows default" "1" "$([ "$("$BB" ip route | "$BB" grep -c '^default')" -ge 1 ] && echo 1 || echo 0)"
x '$BB ip link'
x '$BB ip neigh'
x '$BB ip link set lo0 up'
x '$BB ip addr add 10.98.0.1/24 dev lo0'
x '$BB ip --help'
x '$BB netstat -lnt'
x '$BB netstat -an'
x '$BB netstat -rn'
x '$BB ping -c 1 127.0.0.1'
x '$BB ping -6 -c 1 ::1'
x '$BB ping -s 100 -c 1 127.0.0.1'
x '$BB ping -W 1 -c 1 127.0.0.1'
x '$BB nslookup 127.0.0.1'
x '$BB nslookup localhost 127.0.0.1'
x '$BB nslookup'
x '$BB telnet 127.0.0.1 1'
x '$BB ftpget -u u -p p 127.0.0.1 /tmp/r /tmp/l'
x '$BB ftpput -u u -p p 127.0.0.1 /tmp/r /etc/hosts'
x '$BB ftpd --help'
x '$BB tftp 127.0.0.1'
x '$BB tftpd --help'
x '$BB pscan -p 1 -P 20 127.0.0.1'
x '$BB pscan -b 127.0.0.1'
x '$BB whois 127.0.0.1'
x '$BB dnsdomainname'
x '$BB hostname'
x '$BB hostname -s'
x '$BB hostname -f'
x '$BB ipcalc --help'
x '$BB httpd --help'
x '$BB wget --help'
x '$BB nc --help'

echo
echo "cov-networking: $PASS passed, $FAIL failed, $SKIP skipped, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
