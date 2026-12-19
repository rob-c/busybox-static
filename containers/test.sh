#!/bin/bash
# Verify the busybox-static container images, then reach each one over the
# dial/catch connect-back channel the way an operator would.
#
#   containers/test.sh [IMAGE...]        (default: scratch alpine alma9)
#
# Per image:
#   1. image checks: the binary in the image is byte-identical to dist/, the
#      base OS is the expected one, libc resolves, every applet answers
#      --help, the applet symlinks resolve, and a few applets do real work
#   2. reverse ssh: the container (no published ports) dials the host's
#      `catch --ssh`; the operator's ssh client gets commands, exit status,
#      stdin, stderr, a login shell and bulk data through it; a key that is
#      not authorized is refused; OpenSSH's client works too when installed
#   3. reverse pty: RSSH_MODE=pty gives `catch` a real terminal (/dev/pts)
# Once: a container with the wrong passphrase never opens the relay port.
#
# The operator side runs on this host with OP_BB (default: this host's dist
# busybox). CALLBACK_HOST is how a container reaches the host (default
# host.docker.internal, or host.containers.internal under podman).
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD

ENGINE="${CONTAINER_ENGINE:-}"
if [[ -z "$ENGINE" ]]; then
	if command -v docker >/dev/null; then ENGINE=docker
	elif command -v podman >/dev/null; then ENGINE=podman
	else echo "containers/test.sh: need docker or podman" >&2; exit 2; fi
fi
TAG_PREFIX="${TAG_PREFIX:-busybox-static}"
if [[ -z "${CALLBACK_HOST:-}" ]]; then
	[[ $ENGINE == podman ]] && CALLBACK_HOST=host.containers.internal || CALLBACK_HOST=host.docker.internal
fi
IMAGES=("$@")
[[ ${#IMAGES[@]} -gt 0 ]] || IMAGES=(scratch alpine alma9)

if [[ -z "${OP_BB:-}" ]]; then
	case "$(uname -s)-$(uname -m)" in
	Darwin-arm64) OP_BB=dist/darwin-arm64/bin/busybox ;;
	Darwin-x86_64) OP_BB=dist/darwin-amd64/bin/busybox ;;
	Linux-aarch64) OP_BB=dist/linux-arm64/bin/busybox ;;
	Linux-x86_64) OP_BB=dist/linux-amd64/bin/busybox ;;
	esac
fi
[[ -x "${OP_BB:-}" ]] || { echo "containers/test.sh: operator busybox not found (set OP_BB)" >&2; exit 2; }
OP_BB="$ROOT/$OP_BB"; [[ -x "$OP_BB" ]] || OP_BB="${OP_BB#"$ROOT/"}"
command -v ssh-keygen >/dev/null || { echo "containers/test.sh: needs ssh-keygen for test keys" >&2; exit 2; }

PASS=0 FAIL=0
CUR=x
# per-image tallies in plain variables (macOS /bin/bash 3.2 has no assoc arrays)
bump() { eval "$1_$CUR=\$(( \${$1_$CUR:-0} + 1 ))"; }
tally() { eval "echo \${$1_$2:-0}"; }
ok()   { PASS=$((PASS + 1)); bump P; echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); bump F; echo "  FAIL $1" >&2; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else fail "$d"; fi; }

TMP="$(mktemp -d)"
PIDS=() CTRS=()
cleanup() {
	local p c
	for c in "${CTRS[@]:-}"; do [[ -n "$c" ]] && "$ENGINE" rm -f "$c" >/dev/null 2>&1; done
	for p in "${PIDS[@]:-}"; do [[ -n "$p" ]] && kill "$p" >/dev/null 2>&1; done
	rm -rf "$TMP"
}
trap cleanup EXIT

# Run the operator side from a private copy: a rebuild of dist/ during the run
# (build.sh replaces the tree) must not pull the binary out from under catch.
mkdir -p "$TMP/op"
cp "$OP_BB" "$TMP/op/busybox"
OP_BB="$TMP/op/busybox"

PORT=$((20000 + RANDOM % 20000))
np() { PORT=$((PORT + 1)); }
wait_port() {	# PORT [TRIES]: until something listens on 127.0.0.1:PORT
	local i
	for i in $(seq 1 "${2:-150}"); do
		"$OP_BB" nc -z 127.0.0.1 "$1" >/dev/null 2>&1 && return 0
		sleep 0.2
	done
	return 1
}

ssh-keygen -q -t ed25519 -f "$TMP/op_key" -N '' -C operator >/dev/null
ssh-keygen -q -t ed25519 -f "$TMP/other_key" -N '' -C not-authorized >/dev/null
PUB="$(cat "$TMP/op_key.pub")"
KEY="ctr-$$-$RANDOM"

# What each image should look like.
dist_for()  { case "$1" in scratch) echo linux-$ARCH ;; alpine) echo linux-$ARCH-musl-dyn ;; alma9) echo linux-$ARCH-glibc ;; esac; }
os_id_for() { case "$1" in scratch) echo busybox-static ;; alpine) echo alpine ;; alma9) echo almalinux ;; esac; }
if [[ $ENGINE == podman ]]; then fmt='{{.Host.Arch}}'; else fmt='{{.Architecture}}'; fi
case "$("$ENGINE" info --format "$fmt")" in
aarch64|arm64) ARCH=arm64 ;; *) ARCH=amd64 ;;
esac

run_in() { "$ENGINE" run --rm "$TAG_PREFIX:$1" "${@:2}"; }

# ---------------------------------------------------------------- 1. image
image_checks() {
	local img=$1 d out want got
	d=$(dist_for "$img")
	echo "-- image checks"
	"$ENGINE" image inspect "$TAG_PREFIX:$img" >/dev/null 2>&1 \
		|| { fail "image $TAG_PREFIX:$img exists (run containers/build.sh $img)"; return 1; }
	ok "image $TAG_PREFIX:$img exists ($("$ENGINE" image inspect -f '{{.Size}}' "$TAG_PREFIX:$img" | awk '{printf "%.1f MB", $1/1e6}'))"

	want=$(shasum -a 256 "dist/$d/bin/busybox" | cut -d' ' -f1)
	got=$(run_in "$img" busybox sha256sum /usr/local/bin/busybox | cut -d' ' -f1)
	check "busybox in the image is byte-identical to dist/$d (${want:0:12})" [ "$want" = "$got" ]

	out=$(run_in "$img" sh -c '. /etc/os-release; echo "$ID $VERSION_ID"')
	check "base OS is $(os_id_for "$img") (got: $out)" [ "${out%% *}" = "$(os_id_for "$img")" ]
	[[ $img == alma9 ]] && check "AlmaLinux major version is 9" [ "${out#* }" != "${out#* 9}" ]

	case "$img" in
	scratch)
		out=$(run_in "$img" sh -c 'ls /lib /lib64 /usr/lib 2>/dev/null | wc -l; echo $(ls / | wc -l)')
		check "no libc or shared libraries anywhere in the image" [ "$(echo "$out" | head -1)" = 0 ] ;;
	alpine)
		out=$(run_in "$img" ldd /opt/busybox/bin/busybox 2>&1)
		check "links Alpine's musl loader, nothing missing" \
			sh -c 'echo "$1" | grep -q "ld-musl" && ! echo "$1" | grep -q "not found"' _ "$out" ;;
	alma9)
		out=$(run_in "$img" sh -c 'ldd /opt/busybox/bin/busybox 2>&1 || /lib64/ld-linux-*.so.* --list /opt/busybox/bin/busybox 2>&1 || /lib/ld-linux-*.so.* --list /opt/busybox/bin/busybox')
		check "links Alma's glibc, nothing missing" \
			sh -c 'echo "$1" | grep -q "libc.so.6" && ! echo "$1" | grep -q "not found"' _ "$out"
		out=$(run_in "$img" sh -c 'rpm -q glibc')
		check "glibc in the image: $out" [ -n "$out" ]
		out=$(run_in "$img" busybox id -un)
		check "user lookup goes through the system NSS (uid 0 is $out)" [ "$out" = root ] ;;
	esac

	# every applet is present and answers --help (bb_show_usage path, rc 0).
	# Not `false` (always 1) nor `[`/`[[` (--help is just a test operand).
	out=$(run_in "$img" busybox sh -c '
		n=0; bad=""
		for a in $(busybox --list); do
			n=$((n+1))
			case "$a" in false|"["|"[[") continue ;; esac
			busybox timeout 5 busybox "$a" --help >/dev/null 2>&1 </dev/null || bad="$bad $a"
		done
		echo "$n|$bad"')
	local bad=${out#*|}
	check "all ${out%%|*} applets answer --help${bad:+ (failed:$bad)}" [ -z "$bad" ]
	check "applet count is plausible (>300: ${out%%|*})" [ "${out%%|*}" -gt 300 ]

	local base=/opt/busybox; [[ $img == scratch ]] && base=""
	out=$(run_in "$img" busybox sh -c "n=0; b=0; for l in \$(busybox find $base/bin $base/sbin $base/usr/bin $base/usr/sbin -type l); do n=\$((n+1)); [ -e \"\$l\" ] || b=\$((b+1)); done; echo \$n \$b")
	check "applet symlinks all resolve (${out% *} links, ${out#* } broken)" [ "${out#* }" = 0 ]

	# real work, through the applet symlinks on PATH
	out=$(run_in "$img" busybox sh -c '
		cd /tmp && echo hello > f && busybox tar czf f.tgz f && rm f && busybox tar xzf f.tgz && cat f
		echo hello | busybox sha256sum | cut -c1-12
		echo "{\"a\":[1,2,3]}" | busybox jq -c ".a|add"
		echo b a c | busybox tr " " "\n" | busybox sort | busybox paste -sd,
		busybox awk "BEGIN{print 6*7}"')
	check "tar+gzip, sha256sum, jq, sort, awk do real work" \
		[ "$out" = "$(printf 'hello\n5891b5b522d5\n6\na,b,c\n42')" ]
	if run_in "$img" busybox --list | grep -qx ast; then
		out=$(run_in "$img" busybox sh -c 'printf "int add(int a,int b){return a+b;}\n" > /tmp/t.c; busybox ast def add /tmp/t.c 2>&1 || busybox ast /tmp/t.c 2>&1' | head -5)
		check "tree-sitter grammars load (ast on a C file names add)" sh -c 'echo "$1" | grep -q add' _ "$out"
	fi
	for a in dial catch ssh sshd; do
		check "applet $a present" sh -c "run_in() { \"$ENGINE\" run --rm \"$TAG_PREFIX:$img\" \"\$@\"; }; run_in busybox --list | grep -qx $a"
	done

	out=$("$ENGINE" run --rm "$TAG_PREFIX:$img" 2>&1); rc=$?
	check "entrypoint with no CATCH_ADDR refuses to start (rc=$rc)" sh -c '[ "$1" = 2 ] && echo "$2" | grep -q CATCH_ADDR' _ "$rc" "$out"
}

# ---------------------------------------------------------- 2. reverse ssh
reverse_ssh() {
	local img=$1 cp rp H c out rc
	echo "-- reverse ssh: container dials catch --ssh on this host"
	np; cp=$PORT; np; rp=$PORT
	H="$TMP/home-$img"; mkdir -p "$H/.ssh"; chmod 700 "$H/.ssh"
	cp "$TMP/op_key" "$H/.ssh/id_ed25519"; cp "$TMP/op_key.pub" "$H/.ssh/id_ed25519.pub"

	HOME="$H" "$OP_BB" catch --ssh --ssh-port "$rp" -p "$cp" -k "$KEY" -L >"$TMP/catch-$img.log" 2>&1 &
	PIDS+=($!)
	wait_port "$cp" 50 || { fail "catch listening on $cp"; return 1; }
	c="bbtest-$img-$$"
	"$ENGINE" run -d --name "$c" -e CATCH_ADDR="$CALLBACK_HOST:$cp" -e DIAL_KEY="$KEY" \
		-e RSSH_AUTHORIZED_KEYS="$PUB" "$TAG_PREFIX:$img" >/dev/null && CTRS+=("$c")
	check "container started with no published ports ($("$ENGINE" port "$c" | wc -l | tr -d ' ') mappings)" \
		[ -z "$("$ENGINE" port "$c")" ]

	SSH() { HOME="$H" "$OP_BB" timeout 60 "$OP_BB" ssh -p "$rp" -o StrictHostKeyChecking=no root@127.0.0.1 "$@"; }
	# The relay takes ONE local connection per callback (so never probe it
	# with nc -z: that would use the session up). catch logs a "connect
	# with" line once the relay listens; wait for the next one.
	local sess=0
	nextsess() {
		local i n
		sess=$((sess + 1))
		for i in $(seq 1 150); do
			n=$(grep -c 'reverse ssh: connect with' "$TMP/catch-$img.log" 2>/dev/null)
			[ "${n:-0}" -ge "$sess" ] && return 0
			sleep 0.2
		done
		fail "callback $sess arrived and the relay opened"; return 1
	}

	nextsess || { echo "  container log:"; "$ENGINE" logs "$c" 2>&1 | tail -5 | sed 's/^/    /'; return 1; }
	out=$(SSH '. /etc/os-release; echo "ID=$ID"; id -u; hostname' 2>"$TMP/err"); rc=$?
	check "ssh runs a command in the container: $(echo "$out" | head -1), uid $(echo "$out" | sed -n 2p), host $(echo "$out" | sed -n 3p)" \
		sh -c '[ "$1" = 0 ] && echo "$2" | grep -qx "ID=$3" && [ "$(echo "$2" | sed -n 2p)" = 0 ] && [ "$(echo "$2" | sed -n 3p)" = "$4" ]' \
		_ "$rc" "$out" "$(os_id_for "$img")" "$("$ENGINE" inspect -f '{{.Config.Hostname}}' "$c")"

	nextsess || return 1
	SSH 'exit 7' >/dev/null 2>&1; rc=$?
	check "exit status comes back (7 = $rc)" [ "$rc" = 7 ]

	nextsess || return 1
	out=$(printf 'FROM-STDIN\n' | SSH 'read l; echo "GOT:$l"; echo TO-ERR >&2' 2>"$TMP/err")
	check "stdin forwarded, stdout and stderr kept apart (out=$out err=$(grep -v known_hosts "$TMP/err" | tr '\n' ' '))" \
		sh -c '[ "$1" = GOT:FROM-STDIN ] && grep -qx TO-ERR "$2"' _ "$out" "$TMP/err"

	nextsess || return 1
	out=$(printf 'echo SHELL-$((40+2))\necho $0\nexit 3\n' | SSH 2>&1); rc=$?
	check "login shell without a command (no pty: busybox sshd refuses pty-req) rc=$rc" \
		sh -c 'echo "$1" | grep -q "SHELL-42"' _ "$out"

	nextsess || return 1
	out=$(SSH 'busybox dd if=/dev/zero bs=65536 count=64 2>/dev/null' | wc -c | tr -d ' ')
	check "4 MiB streams back intact ($out bytes)" [ "$out" = 4194304 ]

	nextsess || return 1
	out=$(HOME="$H" "$OP_BB" timeout 30 "$OP_BB" ssh -i "$TMP/other_key" -p "$rp" -o StrictHostKeyChecking=no root@127.0.0.1 'echo SHOULD-NOT-RUN' 2>&1); rc=$?
	check "a key not in authorized_keys is refused (rc=$rc: $(echo "$out" | tail -1))" \
		sh -c '[ "$1" != 0 ] && ! echo "$2" | grep -q -e SHOULD-NOT-RUN -e "Connection refused" && echo "$2" | grep -qi -e auth -e denied -e permission' _ "$rc" "$out"

	if [[ -x /usr/bin/ssh ]]; then
		nextsess || return 1
		out=$(/usr/bin/ssh -T -i "$TMP/op_key" -p "$rp" -o StrictHostKeyChecking=no -o UserKnownHostsFile="$TMP/kh-$img" \
			-o BatchMode=yes -o LogLevel=ERROR root@127.0.0.1 'uname -sm; busybox | head -1' 2>&1); rc=$?
		check "OpenSSH client works too: $(echo "$out" | head -1) / $(echo "$out" | sed -n 2p | cut -c1-40)" \
			sh -c '[ "$1" = 0 ] && echo "$2" | grep -q "^Linux"' _ "$rc" "$out"
	fi
	check "catch announced the relay" grep -q 'reverse ssh: connect with' "$TMP/catch-$img.log"
	"$ENGINE" rm -f "$c" >/dev/null 2>&1
}

# ---------------------------------------------------------- 3. reverse pty
reverse_pty() {
	local img=$1 cp c out
	echo "-- reverse pty: container dials plain catch (RSSH_MODE=pty)"
	np; cp=$PORT
	c="bbtest-pty-$img-$$"
	"$ENGINE" run -d --name "$c" -e CATCH_ADDR="$CALLBACK_HOST:$cp" -e DIAL_KEY="$KEY" \
		-e RSSH_MODE=pty -e RSSH_ONCE=1 "$TAG_PREFIX:$img" >/dev/null && CTRS+=("$c")
	# -T: this side is a pipe, not a terminal; the far side still gets a PTY.
	out=$( (sleep 3; printf 'tty; echo PTY-$((6*7)); stty size; exit\n'; sleep 5) \
		| "$OP_BB" timeout 40 "$OP_BB" catch -T -p "$cp" -k "$KEY" 2>&1 | tr -d '\r')
	check "a real terminal in the container ($(echo "$out" | grep -m1 '^/dev/'))" \
		sh -c 'echo "$1" | grep -q "^/dev/pts/" && echo "$1" | grep -q "^PTY-42"' _ "$out"
	"$ENGINE" rm -f "$c" >/dev/null 2>&1
}

wrong_key() {
	local cp rp c
	echo "-- wrong passphrase"
	np; cp=$PORT; np; rp=$PORT
	HOME="$TMP" "$OP_BB" catch --ssh --ssh-port "$rp" -p "$cp" -k "$KEY" -L >"$TMP/catch-wrong.log" 2>&1 &
	PIDS+=($!)
	wait_port "$cp" 50
	c="bbtest-wrong-$$"
	"$ENGINE" run -d --name "$c" -e CATCH_ADDR="$CALLBACK_HOST:$cp" -e DIAL_KEY="WRONG-$KEY" \
		-e RSSH_AUTHORIZED_KEYS="$PUB" "$TAG_PREFIX:${IMAGES[0]}" >/dev/null && CTRS+=("$c")
	sleep 8
	check "a container with the wrong passphrase never opens the relay" \
		sh -c '! "$1" nc -z 127.0.0.1 "$2" >/dev/null 2>&1' _ "$OP_BB" "$rp"
	"$ENGINE" rm -f "$c" >/dev/null 2>&1
}

echo "engine: $ENGINE ($ARCH)   operator: $OP_BB   callback host: $CALLBACK_HOST"
for img in "${IMAGES[@]}"; do
	CUR=$img
	echo "== $TAG_PREFIX:$img"
	image_checks "$img" && { reverse_ssh "$img"; reverse_pty "$img"; }
done
CUR=${IMAGES[0]}
wrong_key

echo
printf '%-10s %5s %5s\n' image pass fail
for img in "${IMAGES[@]}"; do printf '%-10s %5s %5s\n' "$img" "$(tally P "$img")" "$(tally F "$img")"; done
echo "containers: $PASS pass, $FAIL fail"
[[ $FAIL -eq 0 ]]
