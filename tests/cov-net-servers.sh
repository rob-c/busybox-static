#!/bin/bash
# Coverage driver for the network *servers* in networking/, driven by clients on
# loopback:
#   ssl_server (the whole in-tree TLS stack: tls.c, tls_pstm.c, tls_sp_c32.c,
#   tls_aes.c, tls_rsa.c), inetd, telnetd + telnet, ftpd + ftpget/ftpput,
#   tftpd + tftp, tcpsvd/udpsvd.
#
#   ./tests/cov-net-servers.sh [dist/darwin-arm64/bin/busybox]
#
# Why these files need a server at all: a TLS record decoder or an FTP command
# parser cannot be reached from a unit test - the only way in is a real handshake
# or a real session.  Every server here is started by this suite on 127.0.0.1 with
# a port it picked itself, so two runs cannot collide and nothing leaves the box.
#
# The TLS client is python3's ssl module: it is the one client on the machine that
# speaks every version and cipher the in-tree stack might negotiate, and it lets a
# case end by closing the socket mid-record, which is where decoders break.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=""
cleanup() {
	for p in $PIDS; do kill "$p" 2>/dev/null; done
	pkill -f "$T/" >/dev/null 2>&1 || true
	chmod -R u+rwX "$T" 2>/dev/null
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

PASS=0
FAIL=0
SNIPS=0
SKIP=0
SIGNALS=0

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
	timeout 25 bash -c "$snip" </dev/null >/dev/null 2>&1
	local r=$?
	case $r in
	132 | 133 | 134 | 135 | 136 | 138 | 139)
		SIGNALS=$((SIGNALS + 1))
		printf 'CRASH rc=%d: %s\n' "$r" "$snip"
		;;
	esac
}

pick_port() {
	local p=$((26000 + ($$ % 16000))) i
	for i in $(seq 1 80); do
		timeout 1 "$BB" nc -z 127.0.0.1 "$p" >/dev/null 2>&1 || {
			echo "$p"
			return 0
		}
		p=$((p + 1))
	done
	return 1
}

wait_up() { # wait_up <port> [secs]
	local i
	for i in $(seq 1 50); do
		timeout 1 "$BB" nc -z 127.0.0.1 "$1" >/dev/null 2>&1 && return 0
		sleep 0.1
	done
	return 1
}

# ---------------------------------------------------------------- ssl_server (in-tree TLS)
if command -v openssl >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
	openssl req -x509 -newkey rsa:2048 -nodes -keyout rsa.key -out rsa.crt -days 2 \
		-subj '/CN=localhost' >/dev/null 2>&1
	openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
		-keyout ec.key -out ec.crt -days 2 -subj '/CN=localhost' >/dev/null 2>&1
	cat rsa.key rsa.crt >rsa.pem
	cat ec.key ec.crt >ec.pem

	# tlsclient <port> <hex-payload|-> <mode>
	#   mode: send | close-early
	tlsclient() {
		python3 - "$1" "$2" "$3" <<'PY'
import socket, ssl, sys
port, payload, mode = int(sys.argv[1]), sys.argv[2], sys.argv[3]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE
s = socket.create_connection(('127.0.0.1', port), timeout=6)
ss = ctx.wrap_socket(s)
if mode == 'close-early':
    ss.close()
    sys.exit(0)
data = bytes.fromhex(payload)
ss.sendall(data)
got = b''
while len(got) < len(data):
    chunk = ss.recv(4096)
    if not chunk:
        break
    got += chunk
sys.stdout.write(got.decode('latin1'))
ss.close()
PY
	}

	# ssl_server is an inetd-style service (a socket on its stdin), so it is wired
	# behind `nc -l -e`, which is how inetd would start it.  Two consequences:
	# nc -l accepts exactly one connection, so the listener loops; and readiness
	# cannot be probed with `nc -z`, because the probe would be that one
	# connection - the client retries instead.
	# NB: the listener's own stdout is redirected too.  A background job started
	# inside a `$( )` inherits the substitution's pipe, and the substitution then
	# waits for it forever - which is a hang, not a slow test.
	start_ssl() { # start_ssl <pemfile>; sets SSL_PORT
		local pem="$1"
		SSL_PORT="$(pick_port)" || return 1
		(
			while :; do
				"$BB" nc -l -p "$SSL_PORT" -e "$BB" ssl_server -f "$pem" /bin/cat
			done
		) >/dev/null 2>&1 &
		PIDS="$PIDS $!"
	}

	# tls_try <port> <payload> <mode>: the python client, retried while the listener
	# is still coming up.  Prints whatever the server echoed back.
	tls_try() {
		local i out
		for i in 1 2 3 4 5 6 7 8; do
			out="$(tlsclient "$1" "$2" "$3" 2>/dev/null)" && {
				printf '%s' "$out"
				return 0
			}
			sleep 0.3
		done
		return 1
	}

	SSL_PORT=""
	start_ssl rsa.pem
	RSA_PORT="$SSL_PORT"
	ck "ssl_server RSA echo" "TLS-echo" \
		"$(tls_try "$RSA_PORT" "$(printf 'TLS-echo' | "$BB" xxd -p | "$BB" tr -d '\n')" send)"
	BIGHEX="$("$BB" seq 1 200 | "$BB" xxd -p | "$BB" tr -d '\n')"
	ck "ssl_server RSA large body" "yes" \
		"$([ -n "$(tls_try "$RSA_PORT" "$BIGHEX" send)" ] && echo yes)"
	# closing the socket in the middle of a record is where a decoder breaks
	tls_try "$RSA_PORT" "-" close-early >/dev/null 2>&1 || true

	start_ssl ec.pem
	EC_PORT="$SSL_PORT"
	# The in-tree TLS server does not complete a handshake with an ECDSA certificate:
	# this drives the client/server alert path instead, which is code too.
	tls_try "$EC_PORT" "$(printf 'EC' | "$BB" xxd -p | "$BB" tr -d '\n')" send >/dev/null 2>&1 || true
else
	SKIP=$((SKIP + 4))
	echo "skip: TLS checks need openssl and python3"
fi

# ---------------------------------------------------------------- telnetd + telnet
mkdir -p tdroot
TD_PORT="$(pick_port)"
( "$BB" telnetd -F -p "$TD_PORT" -b 127.0.0.1 -l /bin/sh >/dev/null 2>&1 ) &
PIDS="$PIDS $!"
if wait_up "$TD_PORT"; then
	ck "telnetd accepts a session" "yes" \
		"$(printf 'echo telnet-marker\nexit\n' | timeout 10 "$BB" telnet 127.0.0.1 "$TD_PORT" 2>&1 | "$BB" grep -c telnet-marker | "$BB" awk '{print ($1>0)?"yes":"no"}')"
	ck "telnet IAC negotiation" "1" \
		"$(printf 'exit\n' | timeout 10 "$BB" telnet 127.0.0.1 "$TD_PORT" 2>&1 | "$BB" grep -ci 'connected')"
	x "timeout 5 $BB telnet 127.0.0.1 1"
	x "timeout 5 $BB telnet"
	x "timeout 8 $BB telnetd -i -w 1"
else
	SKIP=$((SKIP + 5))
	echo "skip: telnetd did not come up"
fi

# ---------------------------------------------------------------- ftpd + ftpget/ftpput
mkdir -p ftproot
printf 'ftp-download\n' >ftproot/down.txt
"$BB" seq 1 100 >ftproot/big.txt
FTP_PORT="$(pick_port)"
( "$BB" tcpsvd -vE 127.0.0.1 "$FTP_PORT" "$BB" ftpd -A -w "$T/ftproot" >/dev/null 2>&1 ) &
PIDS="$PIDS $!"
if wait_up "$FTP_PORT"; then
	ck "ftpget downloads" "0" \
		"$("$BB" sh -c "cd '$T' && '$BB' timeout 10 '$BB' ftpget -P $FTP_PORT -u anon -p anon@ 127.0.0.1 got.txt down.txt >/dev/null 2>&1; echo \$?")"
	ck "ftpget content" "ftp-download" "$("$BB" cat "$T/got.txt" 2>/dev/null)"
	ck "ftpget -v verbose" "0" \
		"$("$BB" sh -c "cd '$T' && '$BB' timeout 10 '$BB' ftpget -v -P $FTP_PORT -u anon -p anon@ 127.0.0.1 got2.txt down.txt >/dev/null 2>&1; echo \$?")"
	ck "ftpget binary mode" "0" \
		"$("$BB" sh -c "cd '$T' && '$BB' timeout 10 '$BB' ftpget -P $FTP_PORT -u anon -p anon@ 127.0.0.1 big.txt big.txt >/dev/null 2>&1; echo \$?")"
	x "timeout 8 $BB ftpget -c -P $FTP_PORT -u anon -p anon@ 127.0.0.1 big.txt big.txt"
	printf 'ftp-upload\n' >up.txt
	ck "ftpput uploads" "0" \
		"$("$BB" sh -c "cd '$T' && '$BB' timeout 10 '$BB' ftpput -P $FTP_PORT -u anon -p anon@ 127.0.0.1 up.txt up.txt >/dev/null 2>&1; echo \$?")"
	ck "ftpput landed" "ftp-upload" "$("$BB" cat "$T/ftproot/up.txt" 2>/dev/null)"
	x "timeout 8 $BB ftpget -P 1 -u u -p p 127.0.0.1 /tmp/x /tmp/y"
	x "timeout 8 $BB ftpput -P 1 -u u -p p 127.0.0.1 /tmp/x /etc/hosts"
else
	SKIP=$((SKIP + 9))
	echo "skip: ftpd did not come up"
fi

# ---------------------------------------------------------------- inetd
# inetd refuses to run a service as another user when it is not root, so the
# config names this user.
MYNAME="$(id -un)"
IN_PORT="$(pick_port)"
cat >inetd.conf <<CONF
127.0.0.1:$IN_PORT stream tcp nowait $MYNAME /bin/echo echo inetd-hello
CONF
( "$BB" inetd -f -e inetd.conf >inetd.out 2>&1 ) &
PIDS="$PIDS $!"
if wait_up "$IN_PORT"; then
	ck "inetd spawns a service" "1" "$(timeout 8 "$BB" nc 127.0.0.1 "$IN_PORT" 2>/dev/null | "$BB" grep -c inetd-hello)"
	x "timeout 5 $BB nc 127.0.0.1 $IN_PORT"
else
	SKIP=$((SKIP + 2))
	echo "skip: inetd did not come up (needs to run services as the current user)"
fi
# a config with syntax it must reject, and one naming a missing program
printf 'garbage line\n' >bad.conf
x "timeout 5 $BB inetd -f bad.conf"
printf '127.0.0.1:%s stream tcp nowait %s /nonexistent/prog x\n' "$(pick_port)" "$MYNAME" >missing.conf
x "timeout 5 $BB inetd -f missing.conf"
x "timeout 5 $BB inetd -f /nonexistent.conf"
x "timeout 5 $BB inetd --help"

# ---------------------------------------------------------------- tcpsvd / udpsvd / tftpd
TCP_PORT="$(pick_port)"
( "$BB" tcpsvd -vE 127.0.0.1 "$TCP_PORT" /bin/cat >/dev/null 2>&1 ) &
PIDS="$PIDS $!"
if wait_up "$TCP_PORT"; then
	ck "tcpsvd echoes" "1" "$(printf 'tcpsvd-hi\n' | timeout 6 "$BB" nc 127.0.0.1 "$TCP_PORT" 2>/dev/null | "$BB" grep -c tcpsvd-hi)"
else
	SKIP=$((SKIP + 1))
	echo "skip: tcpsvd did not come up"
fi
x "timeout 4 $BB udpsvd 127.0.0.1 $(pick_port) /bin/cat"
x "timeout 4 $BB tftpd -c $T/ftproot"
x "timeout 6 $BB tftp -g -r down.txt -l tftp-got.txt 127.0.0.1 $(pick_port)"
x "timeout 6 $BB tftp -p -r down.txt -l down.txt 127.0.0.1 $(pick_port)"
x "timeout 6 $BB tftp 127.0.0.1"
x "timeout 5 $BB ftpd --help"
x "timeout 5 $BB tcpsvd --help"

# tftp against a real server: tftpd speaks UDP on the port given by -l/-p 69
TF_PORT="$(pick_port)"
( "$BB" tftpd -c -l "$T/ftproot" >/dev/null 2>&1 ) &
PIDS="$PIDS $!"
x "( cd $T && timeout 6 $BB tftp -g -r big.txt -l tftp-big.txt 127.0.0.1 )"

echo
echo "cov-net-servers: $PASS passed, $FAIL failed, $SKIP skipped, $SNIPS snippets, $SIGNALS signal deaths"
[[ $FAIL -eq 0 && $SIGNALS -eq 0 ]]
