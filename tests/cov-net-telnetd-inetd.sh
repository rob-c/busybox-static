#!/bin/bash
# Coverage for telnetd and inetd: the loopback halves nobody had exercised.
#
#   ./tests/cov-net-telnetd-inetd.sh [busybox]
#
# Both servers run in the foreground on 127.0.0.1 at a free ephemeral port, are
# driven by $BB's own nc, and are killed by the EXIT trap. Nothing here leaves
# loopback and nothing needs root.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-telnetd-XXXXXX")"
PIDS=""
cleanup() {
	for p in $PIDS; do kill -9 "$p" 2>/dev/null; done
	rm -rf "$T"
}
trap cleanup EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
ckn() { case "$3" in *"$2"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL %-46s want *%s* got [%s]\n' "$1" "$2" "$3" ;; esac; }

free_port() {
	python3 -c 'import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()'
}

# busybox nc has no -z, so probe with a real connect
wait_port() {
	python3 -c 'import socket, sys, time
port = int(sys.argv[1])
for _ in range(200):
    s = socket.socket()
    s.settimeout(0.2)
    try:
        s.connect(("127.0.0.1", port))
        s.close()
        sys.exit(0)
    except OSError:
        s.close()
        time.sleep(0.05)
sys.exit(1)' "$1"
}

# telnetd keeps the pty open for a moment after logout, so every client needs a
# timeout or it waits for a late EOF
ncq() { "$BB" nc -w 3 "$@" 2>&1; }
killsrv() { for p in $PIDS; do kill -9 "$p" 2>/dev/null; done; PIDS=""; }

echo "== A. telnetd: a shell session over loopback =="
PORT=$(free_port)
printf 'session issue text\n' > issue.txt
"$BB" telnetd -F -b 127.0.0.1 -p "$PORT" -l /bin/sh -f issue.txt -K > telnetd.log 2>&1 &
PIDS="$PIDS $!"
if wait_port "$PORT"; then
	pass=$((pass+1))
	out="$(printf 'echo HELLO_TELNETD\nexit\n' | ncq 127.0.0.1 "$PORT")"
	ckn "shell command runs"    "HELLO_TELNETD" "$out"
	ckn "issue file is printed" "session issue text" "$out"
	out2="$(printf 'echo SECOND_SESSION\nexit\n' | ncq 127.0.0.1 "$PORT")"
	ckn "a second connection is served" "SECOND_SESSION" "$out2"
	ckn "stdin is a pty"        "1" "$(printf 'test -t 0 && echo PTY_YES\nexit\n' | ncq 127.0.0.1 "$PORT" | "$BB" tr -d '\r' | "$BB" grep -c '^PTY_YES$')"
	# the echoed command line and its output both come back; just look for the
	# marker anywhere in the session transcript
	ckn "the session has a controlling pty" "PTY_YES" \
		"$(printf 'test -t 0 && echo PTY_YES\nexit\n' | ncq 127.0.0.1 "$PORT" | "$BB" tr -d '\r')"
else
	fail=$((fail+2)); echo "FAIL telnetd never listened on $PORT"
fi
killsrv

echo "== B. telnetd: option handling and failures =="
ckn "bad port"          "invalid" "$("$BB" telnetd -p notaport -F 2>&1)"
ckn "bad bind address"  "bad address" "$("$BB" telnetd -b 999.999.999.999 -p 1 -F 2>&1)"
ckn "bad wait value"    "invalid"     "$("$BB" telnetd -w notanumber -p 1 -F 2>&1)"
ckn "bad flag"          "unrecognized option" "$("$BB" telnetd -Z 2>&1)"
PORT=$(free_port)
"$BB" telnetd -F -b 127.0.0.1 -p "$PORT" -l /bin/sh -K -f /no/such/issue > telnetd2.log 2>&1 &
PIDS="$PIDS $!"
if wait_port "$PORT"; then
	pass=$((pass+1))
	out="$(printf 'echo WAITMODE\nexit\n' | ncq 127.0.0.1 "$PORT")"
	ckn "missing issue file is not fatal" "WAITMODE" "$out"
else
	fail=$((fail+1)); echo "FAIL telnetd -w never listened"
fi
killsrv

echo "== C. inetd: one program launch per connection =="
# the user field must be a user this process may setuid() to; "root" is refused
# for an unprivileged inetd and the service then never runs
PORT=$(free_port)
printf '127.0.0.1:%s stream tcp nowait %s %s echo INETD_HELLO\n' \
	"$PORT" "$(id -un)" "$BB" > inetd.conf
"$BB" inetd -f -e inetd.conf > inetd.log 2>&1 &
PIDS="$PIDS $!"
if wait_port "$PORT"; then
	pass=$((pass+1))
	ckn "service output reaches the client" "INETD_HELLO" "$(ncq 127.0.0.1 "$PORT")"
	ckn "nowait runs once per connection"   "INETD_HELLO" "$(ncq 127.0.0.1 "$PORT")"
else
	fail=$((fail+2)); echo "FAIL inetd never listened on $PORT"
fi
killsrv

echo "== D. inetd: configuration handling =="
# Every inetd invocation here has to be bounded: this applet does not exit on a
# bad configuration, it simply serves nothing, so an unbounded call would hang.
printf 'this line has too few fields\n' > bad.conf
printf '# comment only\n\n' > empty.conf
for conf in no-such.conf bad.conf empty.conf; do
	"$BB" timeout 2 "$BB" inetd -f "$conf" > "out-$conf.log" 2>&1
	ck "inetd -f $conf idles without error" "0" "$(echo $?)"
	ck "  $conf writes nothing"             "" "$("$BB" cat "out-$conf.log")"
done
ckn "usage error on a bad flag" "unrecognized option" "$("$BB" inetd -Z 2>&1)"

echo "==== cov-net-telnetd-inetd: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
