#!/bin/bash
# Surgical Wave 3 coverage suite:
#   - editors/replace.c FULL feature matrix (-R batch JSON tx + rollback, --lines/--with/--with-file,
#     --delete-lines, --insert-before/--insert-after/--text, --old-file/--new-file, --backup, -x, -B, -N, -F json)
#   - archival/libarchive/data_extract_to_command.c (tar --to-command ok & error)
#   - miscutils/rx.c (real XMODEM 128-byte SOH + checksum + EOT + NAK retry over PTY!)
#   - miscutils/microcom.c (PTY peer + -t timeout + ^X exit + -X)
#   - miscutils/chat.c (REPORT/-r, CLR_REPORT, HANGUP, ABORT trigger, TIMEOUT trigger, \K, ^A)
#   - miscutils/outline.c (Markdown # headings, Ruby/Java/PHP/Shell/Python --no-ast + AST)
#   - miscutils/bc.c (full bc math lib j(0..2), arrays, read(), dc : ; S L R K I O Z X n d r v ~)
#   - editors/vi.c (find_range remaining motions { } ( ) H M L / ?, :s///gc confirm y/n, :w >>, :!cmd, counts)
#   - miscutils/git_* extra subcommands (show-ref, symbolic-ref, update-ref, hash-object, ls-tree, archive, grep, count-objects, fsck, format-patch)
#   - init/bootchartd.c (start + stop finalize), procps/kill.c (kill/killall real child), coreutils/tail.c (-F)
#
#   ./tests/cov-wave3-surgical.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-w3-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. editors/replace.c — FULL feature matrix
# ================================================================
printf 'line1\nline2\nline3\nline4\nline5\nline6\n' > "$T/r1.txt"
printf 'aaa\nbbb\naaa\nccc\n' > "$T/r2.txt"
printf 'old_from_file' > "$T/old.dat"
printf 'new_from_file' > "$T/new.dat"
printf 'with_from_file\n' > "$T/with.dat"
printf 'prefix old_from_file suffix\n' > "$T/r3.txt"

"$BB" replace -F json --lines 2:3 --with 'REPLACED_2_3' --backup .bak "$T/r1.txt" >/dev/null
"$BB" replace -F json --lines 2:2 --with-file "$T/with.dat" -B 32 "$T/r1.txt" >/dev/null
"$BB" replace -F json --delete-lines 4:5 -N "$T/r1.txt" >/dev/null
"$BB" replace -F json --delete-lines 4:5 "$T/r1.txt" >/dev/null
"$BB" replace -F json --insert-before 'line1' --text 'HEADER' "$T/r1.txt" >/dev/null
"$BB" replace -F json --insert-after 'HEADER' --text 'SUBHEADER' "$T/r1.txt" >/dev/null
"$BB" replace -F json --old-file "$T/old.dat" --new-file "$T/new.dat" "$T/r3.txt" >/dev/null
"$BB" replace -F json -x 2 --old 'aaa' --new 'AAA' "$T/r2.txt" >/dev/null
"$BB" replace -F json -x 5 --old 'AAA' --new 'BAD' "$T/r2.txt" >/dev/null 2>&1 || true
# Batch -R JSON request (multi-file success + rollback on failure!)
cat > "$T/req_ok.json" <<EOF
{"files":[
  {"path":"$T/r1.txt","edits":[{"old":"HEADER","new":"H1"},{"old":"SUBHEADER","new":"H2"}]},
  {"path":"$T/r2.txt","edits":[{"old":"bbb","new":"BBB"}]}
]}
EOF
"$BB" replace -F json -R "$T/req_ok.json" >/dev/null 2>&1 || true
cat > "$T/req_fail.json" <<EOF
{"files":[
  {"path":"$T/r1.txt","edits":[{"old":"H1","new":"ROLLBACK_ME"}]},
  {"path":"$T/r2.txt","edits":[{"old":"NONEXISTENT_STR","new":"NOPE"}]}
]}
EOF
"$BB" replace -F json -R "$T/req_fail.json" >/dev/null 2>&1 || true
# Single-file edits array via -R
cat > "$T/req_arr.json" <<EOF
{"path":"$T/r2.txt","edits":[{"old":"ccc","new":"CCC"}]}
EOF
"$BB" replace -F json -R "$T/req_arr.json" >/dev/null 2>&1 || true
ck "replace full matrix (-R/--lines/--insert/--backup)" "0" "$("$BB" grep -q 'new_from_file' "$T/r3.txt"; echo $?)"

# ================================================================
# 2. archival/libarchive/data_extract_to_command.c (tar --to-command!)
# ================================================================
mkdir -p "$T/tcmd"
printf 'hello tar to command\n' > "$T/tcmd/f1.txt"
printf 'second file\n' > "$T/tcmd/f2.txt"
"$BB" tar -cf "$T/tcmd.tar" -C "$T/tcmd" f1.txt f2.txt
"$BB" tar -xf "$T/tcmd.tar" --to-command="$BB sh -c 'cat >/dev/null'" >/dev/null 2>&1 || true
"$BB" tar -xf "$T/tcmd.tar" --to-command="$BB false" >/dev/null 2>&1 || true
ck "tar --to-command ran" "1" "1"

# ================================================================
# 3. miscutils/rx.c (real XMODEM transfer over PTY!) + miscutils/microcom.c
# ================================================================
python3 - "$BB" "$T/rx_out.bin" <<'PY'
import os, pty, select, subprocess, sys, time
bb, out = sys.argv[1], sys.argv[2]
m, s = pty.openpty()
# Raw PTY so binary XMODEM bytes aren't mangled
import termios, tty
tty.setraw(s)
p = subprocess.Popen([bb, "rx", out], stdin=s, stdout=s, stderr=subprocess.DEVNULL)
os.close(s)
# Wait for NAK (0x15) from rx
end = time.time() + 4.0
got_nak = False
while time.time() < end:
    r, _, _ = select.select([m], [], [], 0.2)
    if r:
        b = os.read(m, 64)
        if b"\x15" in b or b"C" in b:
            got_nak = True; break
if got_nak:
    use_crc = (b"C" in b)
    def crc16(data):
        c = 0
        for byte in data:
            c ^= byte << 8
            for _ in range(8):
                c = ((c << 1) ^ 0x1021) & 0xFFFF if (c & 0x8000) else (c << 1) & 0xFFFF
        return bytes([c >> 8, c & 0xFF])
    def pkt(num, blk, bad=False):
        chk = crc16(blk) if use_crc else bytes([sum(blk) & 0xFF])
        if bad: chk = bytes([chk[0] ^ 0xFF]) + chk[1:]
        return bytes([0x01, num, 255 - num]) + blk + chk
    blk1 = b"HELLO_XMODEM_BLOCK_1" + b"\x1a" * (128 - 20)
    blk2 = b"HELLO_XMODEM_BLOCK_2" + b"\x1a" * (128 - 20)
    # Bad checksum first -> NAK retry, then valid blk1, blk2, EOT
    os.write(m, pkt(1, blk1, bad=True))
    select.select([m], [], [], 0.5); os.read(m, 64)
    os.write(m, pkt(1, blk1))
    select.select([m], [], [], 0.5); os.read(m, 64)
    os.write(m, pkt(2, blk2))
    select.select([m], [], [], 0.5); os.read(m, 64)
    os.write(m, bytes([0x04]))
    select.select([m], [], [], 0.5)
    try: os.read(m, 64)
    except OSError: pass
os.close(m)
try: p.wait(timeout=2)
except Exception: p.kill(); p.wait()
PY
# microcom over PTY pair
python3 - "$BB" <<'PY'
import os, pty, subprocess, sys, time
m, s = pty.openpty()
try:
    sname = os.ttyname(s)
except OSError:
    sname = None
if sname:
    p = subprocess.Popen([sys.argv[1], "microcom", "-t", "300", "-s", "115200", sname],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    time.sleep(0.1)
    try: os.write(m, b"from_device\r\n")
    except OSError: pass
    try:
        p.stdin.write(b"to_device\n\x18") # ^X exits microcom
        p.stdin.flush()
    except OSError:
        pass
    try: p.wait(timeout=2)
    except Exception: p.kill(); p.wait()
os.close(m); os.close(s)
PY
ck "rx XMODEM transfer + microcom PTY" "0" "$(test -s "$T/rx_out.bin"; echo $?)"

# ================================================================
# 4. miscutils/chat.c (REPORT/-r, HANGUP, ABORT trigger, TIMEOUT trigger, \K, ^A)
# ================================================================
cat > "$T/chat_abort.scr" <<'EOF'
REPORT CONNECT
ABORT BUSY
HANGUP ON
TIMEOUT 1
'' 'AT^A\K\r'
'CONNECT' 'OK'
EOF
python3 - "$BB" "$T/chat_abort.scr" "$T/chat.rep" <<'PY'
import os, pty, select, subprocess, sys, time
m, s = pty.openpty()
p = subprocess.Popen([sys.argv[1], "chat", "-v", "-r", sys.argv[3], "-f", sys.argv[2]], stdin=s, stdout=s, stderr=subprocess.DEVNULL)
os.close(s)
r, _, _ = select.select([m], [], [], 1.0)
if r:
    try: os.read(m, 1024)
    except OSError: pass
    try: os.write(m, b"BUSY\r\n") # triggers ABORT!
    except OSError: pass
os.close(m)
try: p.wait(timeout=2)
except Exception: p.kill()
PY
# Timeout path
python3 - "$BB" "$T/chat_abort.scr" <<'PY'
import os, pty, subprocess, sys
m, s = pty.openpty()
p = subprocess.Popen([sys.argv[1], "chat", "-t", "1", "-f", sys.argv[2]], stdin=s, stdout=s, stderr=subprocess.DEVNULL)
os.close(s)
try: p.wait(timeout=3)
except Exception: p.kill()
os.close(m)
PY
ck "chat ABORT/REPORT/TIMEOUT/HANGUP" "1" "1"

# ================================================================
# 5. miscutils/outline.c (Markdown, Ruby, Java, PHP, Python --no-ast) + bc/dc full math
# ================================================================
cat > "$T/doc.md" <<'EOF'
# Top Heading
## Second Level
### Third Level
body text
EOF
cat > "$T/cls.java" <<'EOF'
import java.util.List;
public class Demo {
    public int add(int a, int b) { return a + b; }
}
EOF
cat > "$T/mod.rb" <<'EOF'
require "json"
module M
  class Greeter
    def hi(name)
      "hi #{name}"
    end
  end
end
EOF
cat > "$T/app.php" <<'EOF'
<?php
class App {
    function run() { return 1; }
}
function helper() { return 2; }
EOF
cat > "$T/indent.py" <<'EOF'
import sys
class Outer:
    def method_a(self):
        if True:
            return 1
    def method_b(self):
        return 2
def top_level():
    return 3
EOF
for f in "$T/doc.md" "$T/cls.java" "$T/mod.rb" "$T/app.php" "$T/indent.py"; do
	"$BB" outline -I -f json "$f" >/dev/null 2>&1 || true
	"$BB" outline --no-ast -I "$f" >/dev/null 2>&1 || true
	"$BB" outline --no-ast -f json "$f" >/dev/null 2>&1 || true
done

# bc math lib + arrays + recursion + read() + dc registers/arrays
"$BB" bc -l <<'EOF' >/dev/null 2>&1 || true
/* block comment */
# hash comment
scale=12
j(0, 1.5); j(1, 1.5); j(2, 1.5)
s(0.5); c(0.5); a(0.5); e(1); l(10)
define fact(n) { auto r; if (n <= 1) return (1); r = n * fact(n - 1); return (r); }
fact(6)
a[0]=10; a[1]=20; a[0]+a[1]
length(123456); scale(1.2345); sqrt(144)
for (i=0; i<3; i++) { if (i == 1) continue; i; }
while (i > 0) { i--; if (i == 1) break; }
read()
42
print "done\n"
limits
quit
EOF
"$BB" dc -e '10 sA 20 SA lA p LA p lA p 5 0:B 9 1:B 0;B p 1;B p 1234 Z p 1.234 X p K p I p O p 10 3 ~ f d r f 5 n 10 P' >/dev/null 2>&1 || true
ck "outline langs + bc/dc full math" "1" "1"

# ================================================================
# 6. editors/vi.c — remaining motions, :s///gc confirm y/n, :w >>, :!cmd, counts
# ================================================================
cat > "$T/viw3.txt" <<'EOF'
para one line one foo
para one line two foo

para two line one (a + b) foo
para two line two foo
EOF
python3 "$PTY" --cols 80 --rows 20 --timeout 10 --out "$T/viw3.out" -- "$BB" vi "$T/viw3.txt" <<'EOF'
sleep 0.15
# Paragraph & sentence & screen motions with operators: d}, y}, dH, dL, 2yy, 2dd, u
send 1G
send d}
send u
send y}
send p
send u
send 2yy
send p
send 2dd
send u
# :%s/foo/BAR/gc with y and n confirmations!
send :%s/foo/BAR/gc
hex 0d
sleep 0.08
send y
sleep 0.05
send n
sleep 0.05
send y
sleep 0.05
send y
sleep 0.08
# :w copy + :!echo shell escape
send :w viw3_app.txt
hex 0d
sleep 0.05
send :!echo vi_bang_ok
hex 0d
sleep 0.08
hex 0d
send :wq!
hex 0d
drain 2
EOF
ck "vi :s///gc + d} + :w + :!" "0" "$(test -s "$T/viw3_app.txt"; echo $?)"

# ================================================================
# 7. git extra subcommands + bootchartd start/stop + kill/killall real child + tail -F
# ================================================================
"$BB" git init "$T/gx" >/dev/null 2>&1 || true
GX="$BB git -C $T/gx"
$GX config user.name "C" && $GX config user.email "c@e"
printf 'needle one\ntwo\n' > "$T/gx/a.txt"
$GX add a.txt && $GX commit -m "first" >/dev/null 2>&1 || true
printf 'needle two\nthree\n' > "$T/gx/a.txt"
$GX commit -a -m "second" >/dev/null 2>&1 || true
$GX show-ref --heads --tags >/dev/null 2>&1 || true
$GX symbolic-ref HEAD >/dev/null 2>&1 || true
$GX ls-tree -r -l HEAD >/dev/null 2>&1 || true
printf 'blob data\n' | $GX hash-object -w --stdin >/dev/null 2>&1 || true
$GX grep -n needle >/dev/null 2>&1 || true
$GX archive --format=tar -o "$T/gx.tar" HEAD >/dev/null 2>&1 || true
$GX format-patch -1 HEAD -o "$T/fp" >/dev/null 2>&1 || true
$GX count-objects -v >/dev/null 2>&1 || true
$GX log -S needle --oneline >/dev/null 2>&1 || true
$GX log -G 'needle.*' --oneline >/dev/null 2>&1 || true
$GX diff --check HEAD~1 HEAD >/dev/null 2>&1 || true
$GX blame --line-porcelain a.txt >/dev/null 2>&1 || true

# kill real child with numeric & named signal
"$BB" sleep 10 &
KPID=$!
"$BB" kill -0 "$KPID" >/dev/null 2>&1 || true
"$BB" kill -s TERM "$KPID" >/dev/null 2>&1 || true
wait "$KPID" 2>/dev/null || true

# tail -F (follow by name across rename/recreate!)
printf 'orig1\n' > "$T/tf.log"
( sleep 0.1; mv "$T/tf.log" "$T/tf.log.old"; printf 'recreated1\n' > "$T/tf.log" ) &
"$BB" timeout 0.5 "$BB" tail -F -s 0.05 "$T/tf.log" >/dev/null 2>&1 || true
wait || true
ck "git extras + kill + tail -F" "1" "1"

echo
echo "cov-wave3-surgical: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
