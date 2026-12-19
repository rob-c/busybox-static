#!/bin/bash
# Ask a live SSH server what it offers, and compare it with the minimum a
# minimal client/server in this project would need:
#   kex      curve25519-sha256
#   host key ssh-ed25519
#   cipher   chacha20-poly1305@openssh.com
#
#   ./tests/ssh-interop-probe.sh [HOST] [PORT]
#
# This is the first half of what an implementation must satisfy, done for real:
# version exchange and KEXINIT, parsed off the wire from whatever server you
# point it at. It does not authenticate and does not pretend to; it answers
# "would a minimal implementation interoperate with this server, and with
# which algorithms", which is the question that has to be settled before any
# packet-crypto code is worth writing.
set -u

# This probe needs a live server (HOST [PORT]); it has no use for a busybox binary
# and cannot run unattended.  scripts/coverage.sh hands every suite the binary as
# $1, which used to be taken as a hostname and recorded as
# "invalid argument: .../bin/busybox/22".  A path-shaped first argument means
# "called by the sweep", so skip loudly instead of failing.
case "${1:-}" in
*/*)
	echo "ssh-interop-probe: SKIP: needs a live SSH server (HOST [PORT]); not a sweep suite"
	exit 0
	;;
esac

HOST="${1:-127.0.0.1}"
PORT="${2:-22}"
CLIENT_BANNER="SSH-2.0-busybox_probe"

need_kex="curve25519-sha256"
need_hk="ssh-ed25519"
need_cipher="chacha20-poly1305@openssh.com"

exec 3<>"/dev/tcp/$HOST/$PORT" || { echo "cannot connect to $HOST:$PORT" >&2; exit 2; }

printf '%s\r\n' "$CLIENT_BANNER" >&3

# ---- version exchange -------------------------------------------------------
server_banner=""
for _ in $(seq 1 20); do
	if ! IFS= read -r -t 5 -u 3 line; then
		echo "no banner from $HOST:$PORT" >&2
		exit 2
	fi
	line="${line%$'\r'}"
	case "$line" in
	SSH-*) server_banner="$line"; break ;;
	*) continue ;;   # pre-banner lines are allowed and ignored
	esac
done
echo "client banner : $CLIENT_BANNER"
echo "server banner : $server_banner"

# ---- one binary packet: uint32 length, byte padlen, payload, padding ---------
read_u32() { # read 4 bytes from fd 3 as a big-endian integer
	local b
	b=$(dd bs=1 count=4 <&3 2>/dev/null | od -An -tu1 -v | tr -s ' ' '\n' | grep -v '^$')
	set -- $b
	# shellcheck disable=SC2086
	echo $(( ($1 << 24) | ($2 << 16) | ($3 << 8) | $4 ))
}

pklen=$(read_u32)
[ -n "$pklen" ] && [ "$pklen" -gt 0 ] || { echo "no KEXINIT from server" >&2; exit 2; }

tmp="$(mktemp "${TMPDIR:-/tmp}/ssh-probe.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
dd bs=1 count="$pklen" <&3 2>/dev/null > "$tmp"
exec 3<&-

padlen=$(od -An -tu1 -v -N1 "$tmp" | tr -d ' ')
# payload starts after the padlen byte; the first payload byte must be 20
msg=$(od -An -tu1 -v -j1 -N1 "$tmp" | tr -d ' ')
if [ "$msg" != "20" ]; then
	echo "expected KEXINIT(20), server sent message $msg" >&2
	exit 2
fi

# ---- the ten name-lists ----------------------------------------------------
# offsets are relative to the start of the payload (after the padlen byte)
# bash 3.2 (macOS /bin/bash) has no mapfile; read the bytes one per line
bytes=()
while read -r _b; do bytes+=("$_b"); done < <(
	od -An -tu1 -v -j1 -N"$((pklen - 1 - padlen))" "$tmp" | tr -s ' ' '\n' | grep -v '^$'
)
[ "${#bytes[@]}" -gt 20 ] || { echo "short KEXINIT payload (${#bytes[@]} bytes)" >&2; exit 2; }
at=17   # 1 byte msg + 16 byte cookie
labels=(kex hostkey cipher-c2s cipher-s2c mac-c2s mac-s2c comp-c2s comp-s2c lang-c2s lang-s2c)
declare -a lists
for i in 0 1 2 3 4 5 6 7 8 9; do
	len=$(( (bytes[at] << 24) | (bytes[at+1] << 16) | (bytes[at+2] << 8) | bytes[at+3] ))
	at=$((at + 4))
	list=""
	for ((k = 0; k < len; k++)); do
		b=${bytes[at+k]}
		if [ "$b" -eq 44 ]; then list+=","; else list+=$(printf "\\$(printf '%03o' "$b")"); fi
	done
	at=$((at + len))
	lists[$i]="$list"
done

has() { case ",$1," in *",$2,"*) return 0 ;; esac; return 1; }

echo
printf '%-14s %-46s %s\n' "offer" "server" "needed"
printf '%-14s %-46s %s\n' "---------" "------" "------"
for pair in "kex:$need_kex:0" "hostkey:$need_hk:1" "cipher:$need_cipher:2" "cipher(s2c):$need_cipher:3"; do
	label=${pair%%:*}; rest=${pair#*:}; alg=${rest%%:*}; idx=${rest##*:}
	if has "${lists[$idx]}" "$alg"; then verdict="yes"; else verdict="MISSING"; fi
	printf '%-14s %-46s %s\n' "$label" "$alg" "$verdict"
done

echo
echo "server kex list      : ${lists[0]%%,*}, ...  (${#lists[0]} chars)"
echo "server hostkey list  : ${lists[1]%%,*}, ..."
echo "server cipher list   : ${lists[2]%%,*}, ..."
echo
if has "${lists[0]}" "$need_kex" && has "${lists[1]}" "$need_hk" && has "${lists[2]}" "$need_cipher"; then
	echo "RESULT: interoperable minimum present on $server_banner"
	exit 0
fi
echo "RESULT: this server cannot negotiate the minimal algorithm set"
exit 1
