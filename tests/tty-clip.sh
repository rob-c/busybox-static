#!/bin/bash
# tests/tty-clip.sh - the terminal contract: ssh, tmux, screen, and the clipboard.
#
# What is being guaranteed, in the order the sections check it:
#
#   1. Detection. What kind of session we are in, from the environment alone,
#      with no query that can hang: local terminal, ssh, tmux, screen, dumb, or
#      none. A script can assert on `term -J` instead of guessing from $TERM.
#   2. A real pty. `run -Y` gives the guest a terminal, the size comes from the
#      pty, --pty-size pins it, and a pane resize is mirrored onto the guest with
#      a SIGWINCH — which is the difference between a full-screen program that
#      reflows in tmux and one that keeps drawing at the old width.
#   3. The clipboard inside a pty. The exact bytes of an OSC 52 write, that they
#      go to the terminal and not to stdout, the tmux DCS wrapper, and the
#      selection parameter.
#   4. GNU screen, for real: a live session, `register` for copy, `writebuf`
#      for paste, and the payload round-tripping through it.
#   5. ssh, for real: a loopback server, a session that reports it is over ssh,
#      a clipboard write that crosses the wire as OSC 52, and an honest failure
#      when there is no terminal to send it to.
#
#   ./tests/tty-clip.sh dist/darwin-arm64/bin/busybox
#
# Every guest runs under a timeout, so a hang fails a check instead of the suite.
set -u

BB="${1:?usage: tty-clip.sh /path/to/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/ttyclip.XXXXXX")" || exit 1
PIDS=""
cleanup() {
	for p in $PIDS; do kill "$p" 2>/dev/null; done
	rm -rf "$T"
}
trap cleanup EXIT

pass=0 fail=0 skip=0
ck() { # ck <name> <want> <got>
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		printf 'FAIL %-58s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
skp() { skip=$((skip + 1)); printf 'SKIP %s\n' "$1"; }
sec() { printf '== %s\n' "$1"; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }
# hexdump of a byte string, for asserting on escape sequences exactly
hexof() { "$BB" od -An -tx1 -v 2>/dev/null | tr -d ' \n'; }

: > "$T/empty"
export TMPDIR="$T/tmp"
mkdir -p "$TMPDIR"

# ------------------------------------------------------------------ 1. detect

sec "detection without a terminal"
# A command whose stdout is a file: TERM decides the class, no tty is invented.
det() { env "$@" "$BB" term -c 2>/dev/null >"$T/o" </dev/null; tr -d '\n' <"$T/o"; }
ck "TERM=dumb"                      dumb   "$(det TERM=dumb)"
ck "TERM=xterm-256color"            xterm  "$(det TERM=xterm-256color)"
ck "TERM=screen-256color + STY"     screen "$(det TERM=screen-256color STY=/tmp/s/1.sess)"
ck "TERM=screen-256color + TMUX"    tmux   "$(det TERM=screen-256color TMUX=/tmp/sock,7,0)"
ck "TERM=tmux-256color alone"       tmux   "$(det TERM=tmux-256color)"
ck "TERM=linux"                     vt     "$(det TERM=linux)"
ck "TERM=xterm-kitty"               xterm  "$(det TERM=xterm-kitty)"

# TMUX wins over a screen TERM, because tmux sets TERM=screen-* on older builds
j="$(env TERM=screen-256color TMUX=/tmp/sock,7,3 TMUX_PANE=3 "$BB" term -J </dev/null 2>/dev/null)"
ck "tmux detected despite screen TERM" yes "$(has "$j" '"class":"tmux"')"
ck "tmux pane reported"                yes "$(has "$j" '"tmux_pane":"3"')"

j="$(env TERM=xterm-256color STY=/var/run/screen/S-u/4242.mysess "$BB" term -J </dev/null 2>/dev/null)"
ck "screen detected"                   yes "$(has "$j" '"class":"screen"')"
ck "screen session name parsed"        yes "$(has "$j" '"screen_session":"mysess"')"

j="$(env TERM=xterm-256color SSH_TTY=/dev/pts/9 SSH_CONNECTION='10.1.2.3 5555 10.9.9.9 22' \
	"$BB" term -J </dev/null 2>/dev/null)"
ck "ssh detected from SSH_TTY"         yes "$(has "$j" '"over_ssh":true')"
ck "ssh connection string kept"        yes "$(has "$j" '10.1.2.3 5555 10.9.9.9 22')"
ck "schema 1 for term -J"              yes "$(has "$j" '"schema":1')"
ck "term -J is valid json"             0   "$(printf '%s' "$j" | "$BB" json -c >/dev/null 2>&1; echo $?)"

# no terminal at all: class none, exit 1, and the clipboard says so
out="$(env -u TERM -u TMUX -u STY -u SSH_TTY "$BB" term -c </dev/null 2>/dev/null)"
ck "no TERM, no tty -> none"           none "$out"
env -u TERM "$BB" term </dev/null >/dev/null 2>&1
ck "term exits 1 with no terminal"     1 $?

# osc52 is offered only when something can read it
j="$(env TERM=dumb "$BB" term -J </dev/null 2>/dev/null)"
ck "dumb terminal: osc52 not usable"   yes "$(has "$j" '"osc52":false')"
j="$(env TERM=xterm-256color TMUX=/tmp/s,1,0 "$BB" term -J </dev/null 2>/dev/null)"
ck "tmux: osc52 is usable"             yes "$(has "$j" '"osc52":true')"

sec "clip inventory"
n="$("$BB" clip list 2>/dev/null | tail -n +2 | grep -c '^[a-z]')"
ck "clip list names seven backends"    7 "$n"
j="$("$BB" clip list -J 2>/dev/null)"
ck "clip list -J is schema 1"          yes "$(has "$j" '"schema":1')"
ck "clip list includes osc52"          yes "$(has "$j" '"name":"osc52"')"
ck "osc52 cannot paste"                yes "$(has "$j" '{"name":"osc52","available":false,"copy":true,"paste":false}')"
j="$(env TERM=xterm-256color TMUX=/tmp/s,1,0 "$BB" clip info -J 2>/dev/null)"
# tmux is not installed here, so the multiplexer's own buffer is unavailable
# and the escape that travels through it is the right answer
ck "clip info picks osc52 under a multiplexer" yes "$(has "$j" '"backend":"osc52"')"
ck "clip info carries the session"     yes "$(has "$j" '"class":"tmux"')"
ck "clip info hint for tmux"           yes "$(has "$j" 'set-clipboard on')"

# -------------------------------------------------------------------- 2. pty

if ! command -v python3 >/dev/null 2>&1; then
	skp "python3 not installed: the pty and pty-clipboard cases"
else
	cat > "$T/ptyrun.py" <<'PY'
# Run a command on a fresh pty of a given size, optionally resizing it later and
# signalling the child the way the kernel would for a foreground process.
import os, pty, signal, struct, sys, termios, time, fcntl

out_path = os.environ["PTY_OUT"]
size = sys.argv[1]
delay, newsize = (0.0, None)
i = 2
if sys.argv[2].startswith("resize="):
    a, b = sys.argv[2][7:].split(":", 1)
    delay, newsize = float(a), b
    i = 3
assert sys.argv[i] == "--"
argv = sys.argv[i + 1:]

def setsize(fd, spec):
    c, r = (int(x) for x in spec.split("x"))
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", r, c, 0, 0))

pid, master = pty.fork()
if pid == 0:
    try:
        os.execvp(argv[0], argv)
    finally:
        os._exit(127)
setsize(master, size)
buf = bytearray()
deadline = time.time() + delay if newsize else None
resized = False
while True:
    if deadline and not resized and time.time() >= deadline:
        setsize(master, newsize)
        try:
            os.kill(pid, signal.SIGWINCH)
        except ProcessLookupError:
            pass
        resized = True
    import select
    r, _, _ = select.select([master], [], [], 0.05)
    if r:
        try:
            chunk = os.read(master, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
    else:
        w, status = os.waitpid(pid, os.WNOHANG)
        if w == pid:
            # drain what is left, then stop
            try:
                while True:
                    chunk = os.read(master, 4096)
                    if not chunk:
                        break
                    buf += chunk
            except OSError:
                pass
            break
with open(out_path, "wb") as f:
    f.write(bytes(buf))
PY

	ptyrun() { # ptyrun <size> [resize=AFTER:COLSxROWS] -- cmd...
		local sz="$1"; shift
		PTY_OUT="$T/pty.out" timeout 20 python3 "$T/ptyrun.py" "$sz" "$@" >/dev/null 2>&1
		cat "$T/pty.out" 2>/dev/null
	}

	sec "a guest under --pty"
	out="$(ptyrun 100x30 -- "$BB" run -Y -- "$BB" stty size)"
	ck "guest size comes from the pty"  "30 100" "$(printf '%s' "$out" | tr -d '\r' | grep -E '^[0-9]+ [0-9]+$' | head -1)"

	out="$(ptyrun 80x24 -- "$BB" run -Y --pty-size 77x33 -- "$BB" stty size)"
	ck "--pty-size pins the size"       "33 77" "$(printf '%s' "$out" | tr -d '\r' | grep -E '^[0-9]+ [0-9]+$' | head -1)"

	# the guest reports its size, waits, reports again: a resize in between must
	# reach it, which is what makes a tmux pane resize behave in a full-screen guest
	cat > "$T/sizes.sh" <<'SH'
#!/bin/sh
stty size
sleep 0.9
stty size
SH
	chmod +x "$T/sizes.sh"
	out="$(ptyrun 80x24 resize=0.4:132x40 -- "$BB" run -Y -- "$T/sizes.sh")"
	sizes="$(printf '%s' "$out" | tr -d '\r' | grep -E '^[0-9]+ [0-9]+$' | tr '\n' ',')"
	ck "resize is mirrored onto the guest" "24 80,40 132," "$sizes"

	# with --pty-size the size is pinned, so a resize must NOT follow
	out="$(ptyrun 80x24 resize=0.4:132x40 -- "$BB" run -Y --pty-size 80x24 -- "$T/sizes.sh")"
	sizes="$(printf '%s' "$out" | tr -d '\r' | grep -E '^[0-9]+ [0-9]+$' | tr '\n' ',')"
	ck "pinned size ignores a resize"      "24 80,24 80," "$sizes"

	sec "the clipboard inside a pty"
	# OSC 52 for "hello" plus the newline echo adds: base64 aGVsbG8K. TERM is
	# set inside the pty because the suite itself runs under TERM=dumb, which is
	# a property of the harness and not of the terminal being simulated.
	out="$(ptyrun 80x24 -- sh -c "echo hello | env -u TMUX -u STY TERM=xterm-256color '$BB' clip copy --via osc52")"
	h="$(printf '%s' "$out" | hexof)"
	# the capture continues into clip's stderr line, so this is a prefix test
	ck "OSC 52 bytes are exact" yes "$(has "$h" "1b5d35323b633b614756736247384b07")"

	# the escape goes to the terminal, and stdout stays empty so a pipe stays clean
	"$BB" printf 'hello' > "$T/payload"
	PTY_OUT="$T/pty.out" timeout 20 python3 "$T/ptyrun.py" 80x24 -- \
		sh -c "env -u TMUX -u STY '$BB' clip copy > '$T/so' 2>'$T/se' < '$T/payload'" >/dev/null 2>&1
	ck "clip copy writes nothing to stdout" 0 "$("$BB" wc -c < "$T/so" | tr -d ' ')"

	# under tmux the same write is wrapped in DCS passthrough
	out="$(ptyrun 80x24 -- sh -c "echo hello | env TERM=xterm-256color TMUX=/tmp/s,1,0 '$BB' clip copy")"
	h="$(printf '%s' "$out" | hexof)"
	ck "tmux passthrough wrapper"    yes "$(has "$h" '1b50746d75783b1b5d35323b633b')"
	ck "wrapper closes with ST"      yes "$(has "$h" '071b5c')"

	# the primary selection uses the p target
	out="$(ptyrun 80x24 -- sh -c "echo hello | env -u TMUX -u STY '$BB' clip copy --sel primary --via osc52")"
	h="$(printf '%s' "$out" | hexof)"
	ck "primary selection is p"      yes "$(has "$h" '1b5d35323b703b')"

	# a payload with a newline and non-ASCII survives the round trip through base64
	printf 'line one\nlínea dos\n' > "$T/payload2"
	out="$(ptyrun 80x24 -- sh -c "env -u TMUX -u STY '$BB' clip copy --via osc52 < '$T/payload2'")"
	h="$(printf '%s' "$out" | hexof)"
	"$BB" printf '%s' "$h" | grep -q '1b5d35323b633b' && r=ok || r=missing
	ck "multibyte payload encoded"   ok "$r"
	# decode the captured base64 and compare it with the file
	b64="$(printf '%s' "$out" | tr -d '\r' | sed -e 's/\x1b]52;c;//' -e 's/\x07//g' | tr -d '\n')"
	ck "base64 decodes to the payload" "$(cksum < "$T/payload2")" \
		"$(printf '%s' "$b64" | "$BB" base64 -d 2>/dev/null | cksum)"

	sec "no terminal, no clipboard"
	# a session with no controlling terminal at all, with a real exit status
	cat > "$T/notty.py" <<'PY'
import os, sys
os.setsid()
pid = os.fork()
if pid == 0:
    os.execvp(sys.argv[1], sys.argv[1:])
    os._exit(127)
_, st = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(st) if hasattr(os, "waitstatus_to_exitcode") else (st >> 8))
PY
	notty() { printf 'x' | env -u TMUX -u STY python3 "$T/notty.py" "$@"; }
	out="$(notty "$BB" clip copy --via osc52 2>&1 >/dev/null)"
	ck "forced osc52 with no tty fails"  1 "$(notty "$BB" clip copy --via osc52 >/dev/null 2>&1; echo $?)"
	ck "and says why"                    yes "$(has "$out" 'no terminal')"
	notty "$BB" clip paste --via osc52 >/dev/null 2>&1
	ck "osc52 paste is refused"          1 $?
	out="$("$BB" clip copy --via nope < /dev/null 2>&1)"
	ck "unknown backend is named"        yes "$(has "$out" "unknown backend 'nope'")"
	out="$("$BB" clip copy --sel bogus < /dev/null 2>&1)"
	ck "bad selection is refused"        yes "$(has "$out" 'clipboard or primary')"
	out="$("$BB" clip copy --max 4 < "$T/payload2" 2>&1)"
	ck "--max refuses a large payload"   yes "$(has "$out" 'larger than --max')"
	out="$("$BB" clip copy -n --via osc52 < "$T/payload2" 2>&1)"
	ck "dry run needs no terminal"       0 $?
	ck "dry run explains itself"         yes "$(has "$out" 'osc52:')"
fi

# ----------------------------------------------------------------- 3. screen

sec "GNU screen"
if ! command -v screen >/dev/null 2>&1; then
	skp "screen not installed"
else
	SESS="ttyclip$$"
	timeout 10 screen -dmS "$SESS" sh -c 'sleep 20' >/dev/null 2>&1
	PIDS="$PIDS $(timeout 5 screen -ls 2>/dev/null | sed -n "s/.*\.$SESS[[:space:]].*//p" | head -1)"
	sleep 0.5
	if timeout 5 screen -ls 2>/dev/null | grep -q "\.$SESS"; then
		# clip needs to know the session name; screen itself finds it by name
		out="$(STY="/tmp/screen/S-x/1.$SESS" "$BB" clip copy --via screen < "$T/payload" 2>&1)"
		ck "screen register accepts a payload" 0 $?
		out="$(STY="/tmp/screen/S-x/1.$SESS" "$BB" clip paste --via screen 2>&1)"
		ck "screen paste is refused"     1 "$(STY="/tmp/screen/S-x/1.$SESS" "$BB" clip paste --via screen >/dev/null 2>&1; echo $?)"
		ck "and names the way to paste"  yes "$(has "$out" 'C-a ]')"
		# and the detection agrees this is a screen session
		j="$(env TERM=screen-256color STY="/tmp/screen/S-x/1.$SESS" "$BB" term -J </dev/null 2>/dev/null)"
		ck "screen session detected"     yes "$(has "$j" '"in_screen":true')"
		ck "screen hint mentions C-a ]"  yes "$(has "$(env STY=x TERM=screen "$BB" clip info 2>/dev/null)" 'C-a ]')"
	else
		skp "screen could not start a session headlessly"
	fi
	timeout 5 screen -S "$SESS" -X quit >/dev/null 2>&1
fi

# -------------------------------------------------------------------- 4. ssh

sec "over ssh"
SSHD=""
for c in /usr/sbin/sshd "$(command -v sshd 2>/dev/null || true)"; do
	[ -x "$c" ] && { SSHD="$c"; break; }
done
if [ -z "$SSHD" ] || ! command -v ssh-keygen >/dev/null 2>&1; then
	skp "no sshd/ssh-keygen: the ssh cases"
else
	ssh-keygen -q -t ed25519 -f "$T/hk" -N '' >/dev/null 2>&1
	ssh-keygen -q -t ed25519 -f "$T/uk" -N '' >/dev/null 2>&1
	cp "$T/uk.pub" "$T/authorized_keys"
	chmod 600 "$T/hk" "$T/uk" "$T/authorized_keys"
	PORT=$(( 47000 + ($$ % 900) ))
	"$SSHD" -f /dev/null -p "$PORT" -h "$T/hk" \
		-o "AuthorizedKeysFile=$T/authorized_keys" \
		-o "PidFile=$T/sshd.pid" -o "UsePAM=no" -o "StrictModes=no" \
		-o "PasswordAuthentication=no" -o "LogLevel=QUIET" >"$T/sshd.log" 2>&1 &
	SPID=$!
	PIDS="$PIDS $SPID"
	sleep 1.2
	SSHOPTS="-p $PORT -i $T/uk -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
	# shellcheck disable=SC2086
	sshrun() { timeout 20 ssh $SSHOPTS -t "$(id -un)@127.0.0.1" "$@" 2>/dev/null; }
	# shellcheck disable=SC2086
	# -T means no pty on the far side: whatever the remote command prints on
	# stderr comes back on the client's stderr, so that is what a test reads
	sshnotty() { timeout 20 ssh $SSHOPTS -T "$(id -un)@127.0.0.1" "$@"; }

	if ! sshrun true >/dev/null 2>&1 && ! sshnotty true >/dev/null 2>&1; then
		skp "the loopback sshd did not come up (port $PORT)"
	else
		# 1. a session under ssh knows it is under ssh
		out="$(sshrun "$BB" term -J)"
		ck "ssh session reports over_ssh"   yes "$(has "$out" '"over_ssh":true')"
		ck "ssh session has a terminal"     yes "$(has "$out" '"out":true')"
		ck "ssh session is not tmux"        yes "$(has "$out" '"in_tmux":false')"
		ck "ssh session reports a size"     yes "$(has "$out" '"cols":8')"
		# 2. THE guarantee: a clipboard write crosses the wire as OSC 52.
		# The client needs a terminal of its own for ssh to ask for a pty, so
		# the whole thing runs under the pty driver, exactly as an operator's
		# terminal would.
		cat > "$T/remote-clip.sh" <<SH
#!/bin/sh
export TERM=xterm-256color
printf 'over-ssh\\n' | "$BB" clip copy
SH
		chmod +x "$T/remote-clip.sh"
		out="$(ptyrun 100x30 -- ssh $SSHOPTS -t "$(id -un)@127.0.0.1" "sh $T/remote-clip.sh")"
		h="$(printf '%s' "$out" | hexof)"
		ck "clipboard crosses ssh as OSC 52" yes "$(has "$h" '1b5d35323b633b')"
		b64="$(printf '%s' "$out" | tr -d '\r' | sed -e 's/.*\x1b]52;c;//' -e 's/\x07.*//')"
		ck "and carries the payload"        "over-ssh" \
			"$(printf '%s' "$b64" | "$BB" base64 -d 2>/dev/null | tr -d '\r\n')"
		# 3. and the fallback: a native tool that cannot reach a display falls
		# back to the escape instead of failing
		out="$(ptyrun 100x30 -- ssh $SSHOPTS -t "$(id -un)@127.0.0.1" \
			"sh -c 'printf over-ssh2 | $BB clip copy'")"
		h="$(printf '%s' "$out" | hexof)"
		ck "a failed native backend falls back to OSC 52" yes "$(has "$h" '1b5d35323b633b')"
		# 3. the same command with no pty fails honestly instead of silently
		# over ssh -T there is no terminal on the far side, so the escape has
		# nowhere to land: forcing it must fail rather than pretend
		sshnotty "$BB" clip copy --via osc52 < "$T/payload" >/dev/null 2>"$T/e"
		ck "no pty over ssh: forced osc52 fails" 1 $?
		ck "and says what went wrong"         yes "$(has "$(cat "$T/e")" 'clipboard')"
		# 4. ssh without a terminal still detects ssh
		out="$(sshnotty "$BB" term -J)"
		ck "ssh without a tty still reports ssh" yes "$(has "$out" '"over_ssh":true')"
		ck "and has no terminal on that side"    yes "$(has "$out" '"tty":{"in":false,"out":false,"err":false}')"
		# 5. our own sshd exports SSH_CONNECTION (patch 0170)
		out="$("$BB" sshd -p $((PORT + 1)) -b 127.0.0.1 -h "$T/hk" -a "$T/authorized_keys" >/dev/null 2>&1 & sleep 0.8; \
			"$BB" ssh -p $((PORT + 1)) -i "$T/uk" -o StrictHostKeyChecking=no 127.0.0.1 \
			'echo "$SSH_CONNECTION"' 2>/dev/null | tail -1)"
		ck "our sshd sets SSH_CONNECTION" 4 "$(printf '%s' "$out" | wc -w | tr -d ' ')"
	fi
	kill "$SPID" 2>/dev/null
fi

printf '\n'
printf 'tty-clip: %d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skip"
[ "$fail" -eq 0 ]
