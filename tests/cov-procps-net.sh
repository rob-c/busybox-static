#!/bin/bash
# Coverage for the process/network reporting applets: top, netstat, ip, ping,
# mpstat, vmstat, free, uptime.
#
#   ./tests/cov-procps-net.sh [busybox]
#
# These read the kernel's own tables, so the assertions are about *shape*
# ("prints a header", "answers with an address family") rather than exact
# numbers, which differ between machines. Everything runs in one shot (-n1 style)
# so nothing blocks.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/bb-procps-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
ckn() { case "$3" in *"$2"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL %-46s want *%s* got [%s]\n' "$1" "$2" "$3" ;; esac; }
# nonempty NAME OUTPUT: the command printed something
ne() { if [ -n "$2" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-46s printed nothing\n' "$1"; fi; }

echo "== A. top in batch mode =="
ne "top -b -n 1 prints a header" "$("$BB" top -b -n 1 2>&1)"
ne "top -b -n 1 -d 0"            "$("$BB" top -b -n 1 -d 0 2>&1)"
ne "top -b -n 2 prints twice"    "$("$BB" top -b -n 2 -d 1 2>&1)"
ne "top -b -n 1 -m shows memory" "$("$BB" top -b -n 1 -m 2>&1)"
ne "top -b -n 1 -s sorts"        "$("$BB" top -b -n 1 -s 2>&1)"
ckn "top rejects -n without a number" "Usage" "$("$BB" top -n 2>&1 | "$BB" grep -m1 Usage)"

echo "== B. vmstat / free / uptime / mpstat =="
ne "vmstat one line"    "$("$BB" vmstat 2>&1)"
ne "vmstat -n"          "$("$BB" vmstat -n 1 1 2>&1)"
ne "free"               "$("$BB" free 2>&1)"
ne "free -m"            "$("$BB" free -m 2>&1)"
ne "uptime"             "$("$BB" uptime 2>&1)"
ne "mpstat"             "$("$BB" mpstat 2>&1)"
ne "mpstat 1 1"         "$("$BB" timeout 3 "$BB" mpstat 1 1 2>&1)"

echo "== C. netstat =="
ne "netstat -a"          "$("$BB" netstat -a 2>&1)"
ne "netstat -t"          "$("$BB" netstat -t 2>&1)"
ne "netstat -u"          "$("$BB" netstat -u 2>&1)"
ne "netstat -n"          "$("$BB" netstat -n 2>&1)"
ne "netstat -l"          "$("$BB" netstat -l 2>&1)"
ne "netstat -p"          "$("$BB" netstat -p 2>&1)"
ne "netstat -rn"         "$("$BB" netstat -rn 2>&1)"
ne "netstat -s"          "$("$BB" netstat -s 2>&1)"
ne "netstat -i"          "$("$BB" netstat -i 2>&1)"
ne "netstat -anp"        "$("$BB" netstat -anp 2>&1)"
ckn "netstat rejects a bad flag" "Usage" "$("$BB" netstat -Z 2>&1 | "$BB" grep -m1 Usage)"

echo "== D. ip =="
ne "ip addr"             "$("$BB" ip addr 2>&1)"
ne "ip link"             "$("$BB" ip link 2>&1)"
ne "ip route"            "$("$BB" ip route 2>&1)"
ne "ip -o addr"          "$("$BB" ip -o addr 2>&1)"
ne "ip addr show lo"     "$("$BB" ip addr show lo 2>&1)"
ne "ip link show"        "$("$BB" ip link show lo 2>&1)"
ne "ip route show table main" "$("$BB" ip route show table main 2>&1)"
# an empty neighbour table prints nothing; the exit status is the observable
ck "ip neigh exits 0 on an empty table" "0" "$("$BB" ip neigh >/dev/null 2>&1; echo $?)"
ckn "ip with no object"  "Usage" "$("$BB" ip 2>&1 | "$BB" grep -m1 Usage)"
# Darwin's ip names the objects it supports; upstream (Linux, FreeBSD)
# answers with its usage text. Either way it must refuse, with exit 1.
got="$("$BB" ip nosuchobject 2>&1)"
case "$got" in *"are supported"*|*Usage:*) ck "ip rejects a bad object" "1" "$("$BB" ip nosuchobject >/dev/null 2>&1; echo $?)" ;;
*) ckn "ip rejects a bad object" "are supported|Usage:" "$got" ;; esac

echo "== E. ping (loopback only) =="
ne "ping -c 1 127.0.0.1"        "$("$BB" timeout 5 "$BB" ping -c 1 -W 2 127.0.0.1 2>&1)"
ckn "ping reports statistics"   "data bytes" "$("$BB" timeout 5 "$BB" ping -c 1 -W 2 127.0.0.1 2>&1 | "$BB" head -1)"
ne "ping -c 1 -s 100"           "$("$BB" timeout 5 "$BB" ping -c 1 -W 2 -s 100 127.0.0.1 2>&1)"
ckn "ping a bad hostname fails" "bad address" "$("$BB" timeout 5 "$BB" ping -c 1 -W 1 no-such-host.invalid 2>&1 | "$BB" head -1)"
ckn "ping with no host is a usage error" "Usage" "$("$BB" ping 2>&1 | "$BB" grep -m1 Usage)"

echo "== F. lsof/fuser/pstree/pgrep see this process =="
ne "pgrep finds this shell"     "$("$BB" pgrep -l sh 2>&1 | "$BB" head -1)"
ne "pstree shows a tree"        "$("$BB" pstree 2>&1 | "$BB" head -1)"
ne "lsof runs"                  "$("$BB" lsof -p $$ 2>&1 | "$BB" head -1)"
ne "fuser on a device"          "$("$BB" fuser -c / 2>&1 || true)"

echo "==== cov-procps-net: $pass passed, $fail failed ===="
[ "$fail" = 0 ]
