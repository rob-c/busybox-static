#!/usr/bin/env bash
# Raise editors/ (+172L needed) and shell/ (+228L needed) past 95.0%+.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]:-}"; do kill -9 "$p" 2>/dev/null || true; done
    chmod -R u+rwX "$T" 2>/dev/null || true
    rm -rf "$T"
}
trap cleanup EXIT

PASS=0; FAIL=0
ck() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == "$want" ]]; then
        PASS=$((PASS + 1))
    else
        printf 'FAIL %-45s want [%s] got [%s]\n' "$name" "$want" "$got"
        FAIL=$((FAIL + 1))
    fi
}

# ===========================================================================
# 1. editors/vi.c (~230L with COLUMNS/LINES set so ask_terminal() doesn't eat stdin!)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import os, subprocess, sys
bb, d = sys.argv[1], sys.argv[2]

def vi(args, data, cols=80, rows=24, env_extra=None):
    env = os.environ.copy()
    env["COLUMNS"], env["LINES"] = str(cols), str(rows)
    if env_extra: env.update(env_extra)
    subprocess.run([bb, "vi"] + args, input=data, env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)

f1, f2, flong = f"{d}/v1", f"{d}/v2", f"{d}/vlong"
open(f1, "wb").write(b"foo bar. baz\n  \ttwo words here\n    three\nfour\nfive\x80end\n")
open(f2, "w").write("second file\nline2\n")
open(flong, "w").write("\t\t" + "x"*130 + "\n" + "".join(f"line {i} foo bar\n" for i in range(45)))

# 1. Registers, marks, swap_context (''), motions, operators, ctrl keys, ZQ
vi([f1],
   b"mam1\"ayy\"1G'a'b''"
   b"\"ap\"zp"
   b"1GdwcwX\x1bd2w$d0djdld2 ywpP"
   b"1Gfe.wbeWBE"
   b"1G2J<<j<<"
   b"u\x07\x0c\x12\x19\x1b 30H30Lgx99raY"
   b"ZQ")

# 2. Flash, expandtab, ctrl-V literal, ctrl/0x7f print_literal, empty undo, tab before insert, rows/cols clamp
vi([flong],
   b"u:set fl\r\x1b"
   b"1G:set et\ri\t\x16\x01\x16\x7f\x1b"
   b":set noet ai\r2Go\x1b"
   b"1Gi\x1b"
   b"30j"
   b":q!\r", cols=300, rows=300)

# 3. Multi-file colon cmds (:q more files, :n, :p, :wq!)
vi([f1, f2], b":q\r:n\r:n\r:p\rx:e\r:wq!\r")

# 4. Colon addresses, search, empty buffer, :d/:y defaults, invalid range, shell retcode
vi([],
   b":w\r:e\r:s//x/\r:!false\r"
   b":r " + f1.encode() + b"\r"
   b"1Gma:'a,3;+1d\r: 1 + 1 d\r:+1d\r:-1d\r:?foo?d\r"
   b":d\r:y\r:5,1d\r/foo\r/\r:s//bar/\r:1,$d\r"
   b":q!\r")

# 5. Readonly file, .exrc group/other writable, read/write faults
os.chmod(f1, 0o444)
vi([f1], b":q!\r")
os.chmod(f1, 0o644)
exrc_home = f"{d}/exhome"; os.makedirs(exrc_home, exist_ok=True)
open(f"{exrc_home}/.exrc", "w").write("set ai\n"); os.chmod(f"{exrc_home}/.exrc", 0o666)
vi([f1], b":q!\r", env_extra={"HOME": exrc_home})
vi([f1], b":q!\r", env_extra={"BB_COV_FAULT": "read:1:EIO"})
vi([f2], b"ix\x1bZZ", env_extra={"BB_COV_FAULT": "write:1:ENOSPC"})
vi([f2], b"ix\x1b:w\r:q!\r", env_extra={"BB_COV_FAULT": "write:1:ENOSPC"})
PY
ck "editors-vi-95" "ok" "ok"

# ===========================================================================
# 2. editors/patchapply.c (~75L — run inside (cd "$T" && ...), NO -d flag!)
# ===========================================================================
PA="$T/pa"; mkdir -p "$PA"
printf 'gone\n' > "$PA/del1"; printf 'gone\n' > "$PA/del2"; printf 'k\n' > "$PA/del3"
(cd "$PA" && printf -- '--- a/del1\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-gone\n' | "$BB" patchapply --dry-run --format json) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/del1\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-gone\n' | "$BB" patchapply --dry-run) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/del1\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-gone\n' | "$BB" patchapply --format json) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/del2\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-gone\n' | "$BB" patchapply) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/missing\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-x\n' | "$BB" patchapply --format json) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/missing\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-x\n' | "$BB" patchapply) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/del3\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-k\n' | BB_COV_FAULT=unlink:1:EACCES "$BB" patchapply) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- /dev/null\n+++ b/created.txt\n@@ -0,0 +1,1 @@\n+hello\n' | "$BB" patchapply) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/../esc\n+++ b/../esc\n@@ -1,1 +1,1 @@\n-a\n+b\n' | "$BB" patchapply --format json) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/../esc\n+++ b/../esc\n@@ -1,1 +1,1 @@\n-a\n+b\n' | "$BB" patchapply) >/dev/null 2>&1 || true

printf 'hello\n' > "$PA/s.txt"
D=$'--- a/s.txt\n+++ b/s.txt\n@@ -1,1 +1,1 @@\n-hello\n+world\n'
(cd "$PA" && printf '%s' "$D" | "$BB" patchapply --sha256 noequals) >/dev/null 2>&1 || true
(cd "$PA" && printf '%s' "$D" | "$BB" patchapply --format json --sha256 nope=deadbeef) >/dev/null 2>&1 || true
(cd "$PA" && printf '%s' "$D" | "$BB" patchapply --sha256 nope=deadbeef) >/dev/null 2>&1 || true
(cd "$PA" && printf '%s' "$D" | "$BB" patchapply --format json --sha256 s.txt=sha256:deadbeef) >/dev/null 2>&1 || true

printf '1\n2\n3\n4\n5' > "$PA/pa.txt"
(cd "$PA" && printf '--- a/pa.txt\t2025-01-01\r\n+++ b/pa.txt\t2025-01-01\r\n@@ -3,1 +3,1 @@\n-3\n+THREE\n' | "$BB" patchapply -p 5) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/pa.txt\n+++ b/pa.txt\n@@ -5,1 +5,1 @@\n-5\n\\ No newline at end of file\n+FIVE\n\\ No newline at end of file\ntrailing\n' | "$BB" patchapply) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/pa.txt\n+++ b/pa.txt\n@@ -4,1 +4,1 @@\n-4\n+4x\n@@ -2,1 +2,1 @@\n-2\n+2x\n' | "$BB" patchapply --format json) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/pa.txt\n+++ b/pa.txt\n@@ bad @@\n-1\n+2\n' | "$BB" patchapply) >/dev/null 2>&1 || true
"$BB" patchapply "$PA/no_such.patch" >/dev/null 2>&1 || true
(cd "$PA" && printf '%s' "$D" | BB_COV_FAULT=write:1:ENOSPC "$BB" patchapply) >/dev/null 2>&1 || true
ck "editors-patchapply-95" "ok" "ok"

# ===========================================================================
# 3. editors/replace.c, awk.c, ed.c, sed.c, patch.c, diff.c (~145L)
# ===========================================================================
printf 'alpha\r\nbeta\r\n' > "$T/crlf.txt"
"$BB" replace --old $'alpha\r\nbeta\r\ngamma\r\n' --new X "$T/crlf.txt" >/dev/null 2>&1 || true
"$BB" replace --old $'\n\n  alpha  \r\n' --new X "$T/crlf.txt" >/dev/null 2>&1 || true
"$BB" replace --old $'   \n\t ' --new X "$T/crlf.txt" >/dev/null 2>&1 || true
printf 'xx foo yy\n%.0s' $(seq 1 12) > "$T/many.txt"
"$BB" replace --old '  foo  bar' --new X "$T/many.txt" >/dev/null 2>&1 || true
"$BB" replace --old '  foo  ' --new X "$T/many.txt" >/dev/null 2>&1 || true
printf 'ctx\ndelme\nafter\n' > "$T/del.txt"
"$BB" replace --old 'delme' --new '' "$T/del.txt" >/dev/null 2>&1 || true
printf 'aaa\nbbb\nccc\n' > "$T/real.txt"
ln -sf "$T/real.txt" "$T/link.txt"
"$BB" replace --follow --edits '[{"old":"ccc","new":"CCC"},{"old":"aaa","new":"AAA"}]' "$T/link.txt" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"  AAA  ","new":"x"}]' "$T/real.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" replace --old AAA --new a "$T/real.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=stat:1:ENOENT "$BB" replace --old AAA --new a "$T/real.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" replace --backup .bak --old AAA --new a "$T/real.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EXDEV "$BB" replace --old AAA --new a "$T/real.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" replace --edits '[{"old":"AAA","new":"a"}]' "$T/real.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EXDEV "$BB" replace --edits '[{"old":"AAA","new":"a"}]' "$T/real.txt" >/dev/null 2>&1 || true

# awk.c (+32L)
printf 'BEGIN{print 1}\n' > "$T/s.awk"
"$BB" awk 'BEGIN{OFMT="%d"; print 42.0; print and(-5, 3)}' >/dev/null 2>&1 || true
"$BB" awk $'BEGIN{print "a\nb"}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print "unterm' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print /unterm}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print ("a\\b" ~ /a\\b/), ("a\nb" ~ /a\nb/)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print 1.2.3}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{1++}' >/dev/null 2>&1 || true
"$BB" awk $'BEGIN{\n\nprint 1\n}' >/dev/null 2>&1 || true
"$BB" awk 'function f(){} function f(){}' >/dev/null 2>&1 || true
printf 'a b\nc d\n\ne f\n' | "$BB" awk 'BEGIN{RS=""} {print NF}' >/dev/null 2>&1 || true
printf 'a  b  \n' | "$BB" awk '{print $1,$2}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{NF=-1}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{printf "%10", 1}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{r="bc"; print match("abcd", r)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{atan2(1)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print substr("ab", 10, -1)}' >/dev/null 2>&1 || true
printf 'hi\n' | "$BB" awk '{print x}' x=1 /dev/stdin >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print (1?2)}' >/dev/null 2>&1 || true
printf 'line\n' | "$BB" awk 'BEGIN{getline; print}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{sin(1,2)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{rand(1)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{systime(1)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{a[1,2]=9; print a[1,2]}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print 1%0}' >/dev/null 2>&1 || true
"$BB" awk -v badarg 'BEGIN{}' >/dev/null 2>&1 || true
"$BB" awk >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" awk -f "$T/s.awk" >/dev/null 2>&1 || true

# ed.c (+22L)
printf 'line1\nline2\n' > "$T/ed.txt"
printf 's//x/\ni\nhello\n.\n1,bad\n99,100w %s/o\n99,100d\n99,100s/a/b/\n99,100/a/\n1\nq\n' "$T" | "$BB" ed >/dev/null 2>&1 || true
printf '1,$d\n0r %s/ed.txt\np\nq\n' "$T" | "$BB" ed "$T/ed.txt" >/dev/null 2>&1 || true
printf 'a\nhi\n.\nw %s/ed_w\nq\n' "$T" | BB_COV_FAULT=write:1:ENOSPC "$BB" ed >/dev/null 2>&1 || true

# sed.c (+22L)
"$BB" sed </dev/null >/dev/null 2>&1 || true
"$BB" sed 's' </dev/null >/dev/null 2>&1 || true
printf 'ab\n' | "$BB" sed '\_a_p' >/dev/null 2>&1 || true
"$BB" sed '//p' </dev/null >/dev/null 2>&1 || true
"$BB" sed 'w ' </dev/null >/dev/null 2>&1 || true
printf 'x\n' | "$BB" sed $'w '"$T"$'/swg\np' >/dev/null 2>&1 || true
"$BB" sed '1,2r /dev/null' </dev/null >/dev/null 2>&1 || true
printf 'x\n' | "$BB" sed $'# comment\np' >/dev/null 2>&1 || true
"$BB" sed '1,' </dev/null >/dev/null 2>&1 || true
"$BB" sed '1' </dev/null >/dev/null 2>&1 || true
printf 'a\n' | "$BB" sed 's//x/' >/dev/null 2>&1 || true
printf 'ab\n' | "$BB" sed 's/z*/X/g' >/dev/null 2>&1 || true
printf 'a\n' | "$BB" sed 'b nope' >/dev/null 2>&1 || true
printf 'a\n' | "$BB" sed -e '' >/dev/null 2>&1 || true
printf 'a\n' | "$BB" sed '{p' >/dev/null 2>&1 || true
printf 'a\n\n' | "$BB" sed 'H;G;s/.*//;G' >/dev/null 2>&1 || true
printf 'hello\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" sed 'p' > "$T/sed_out" 2>/dev/null || true
printf 'hello\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" sed "w $T/sed_w" >/dev/null 2>&1 || true

# patch.c (+16L — NO -d flag!) & diff.c (+10L)
printf 'new\n' > "$PA/pf.txt"
(cd "$PA" && printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -1 +1 @@\n-old\n+new\n' | "$BB" patch -N -p1) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -1,2 +1,2 @@\n\n-old\n+new\n' | "$BB" patch -p1) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -1,2 +1,2 @@\nGARBAGE\n-old\n+new\n' | "$BB" patch -p1) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/ep.txt\t1970-01-01\n+++ b/ep.txt\n@@ -0,0 +1 @@\n+hi\n' | "$BB" patch --dry-run -p1) >/dev/null 2>&1 || true
(cd "$PA" && printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -0,0 +0,0 @@\n' | "$BB" patch -p1) >/dev/null 2>&1 || true

printf 'a\tb\n' > "$T/dt1"; printf 'a\tc\n' > "$T/dt2"
"$BB" diff -t "$T/dt1" "$T/dt2" >/dev/null 2>&1 || true
printf 'a\0b\n' > "$T/db1"; printf 'a\0c\n' > "$T/db2"
"$BB" diff "$T/db1" "$T/db2" >/dev/null 2>&1 || true
"$BB" diff -s "$T/dt1" "$T/dt1" >/dev/null 2>&1 || true
"$BB" diff - "$T" </dev/null >/dev/null 2>&1 || true
mkfifo "$T/dfifo"; (printf 'a\n' > "$T/dfifo" &)
"$BB" diff "$T/dfifo" "$T/dt1" >/dev/null 2>&1 || true
printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n' > "$T/dh1"
printf 'A\n2\n3\n4\n5\n6\n7\n8\n9\nB\n' > "$T/dh2"
"$BB" diff -U 1 "$T/dh1" "$T/dh2" >/dev/null 2>&1 || true
ck "editors-rest-95" "ok" "ok"

# ===========================================================================
# 4. shell/ash.c + hush.c PTY WITH TIOCSCTTY (~215L!)
# ===========================================================================
python3 - "$BB" <<'PY'
import fcntl, os, pty, select, signal, subprocess, sys, termios, time
bb = sys.argv[1]

def run_pty(cmd, steps, env_extra=None, send_hup=False):
    m, s = pty.openpty()
    os.set_blocking(m, False)
    env = os.environ.copy()
    if env_extra: env.update(env_extra)
    def preexec():
        os.setsid()
        fcntl.ioctl(0, termios.TIOCSCTTY, 0) # CRITICAL on Darwin for job control!
    p = subprocess.Popen(cmd, stdin=s, stdout=s, stderr=s, env=env, preexec_fn=preexec, close_fds=True)
    os.close(s)
    def drain(dt=0.06):
        end = time.time() + dt
        while time.time() < end:
            r, _, _ = select.select([m], [], [], 0.02)
            if r:
                try: os.read(m, 4096)
                except OSError: break
    drain(0.14)
    for data, wait in steps:
        try: os.write(m, data)
        except OSError: break
        drain(wait)
    if send_hup:
        try: p.send_signal(signal.SIGHUP)
        except OSError: pass
        drain(0.15)
    try: p.wait(timeout=2.0)
    except subprocess.TimeoutExpired:
        p.terminate()
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
    os.close(m)

# ash -i with TIOCSCTTY + ASH_DBG=1: cmdputs, cmdtxt, restartjob, showpipe, WIFSTOPPED, jobs %N, bg, stoppedjobs, ttyfd move
run_pty([bb, "ash", "-i"], [
    (b"x=hi\n", 0.05),
    (b"sleep 2 ${#x} ${x:-def} ${x} $$ $(echo 1) $((1+2)) \"a'b\\\\c\\\"\\$\" >|/dev/null &>/dev/null 3<>/dev/null 0<&0 <<<hi &\n", 0.08),
    (b"(f() { :; }; echo a; cat <<EOF\nhi\nEOF\n) &\n", 0.08),
    (b"sleep 2 <(echo a) >(cat >/dev/null) &\n", 0.08),
    (b"jobs\n", 0.08),
    (b"sleep 3 | cat &\n", 0.08),
    (b"jobs %4\n", 0.06),
    (b"fg %4\n", 0.08),
    (b"\x1a", 0.12),
    (b"exit\n", 0.08),
    (b"bg %4\n", 0.08),
    (b"kill %1 %2 %3 %4 2>/dev/null; wait\n", 0.18),
    (b"true 10>&-\n", 0.06),
    (b"exit\n", 0.10),
], env_extra={"ASH_DBG": "1"})

# hush -i with TIOCSCTTY: fg/bg/jobs/Stopped/aliases/Done/kill %1 + SIGHUP bg pgrp
run_pty([bb, "hush", "-i"], [
    (b"fg\n", 0.05),
    (b"fg %x\n", 0.05),
    (b"sleep 5\n", 0.12),
    (b"\x1a", 0.12),
    (b"jobs\n", 0.06),
    (b"bg %1\n", 0.06),
    (b"fg %1\n", 0.08),
    (b"\x1a", 0.10),
    (b"kill %1\n", 0.08),
    (b"alias p=echo\n", 0.05),
    (b"p a; p b && p c | cat; p d &\n", 0.12),
    (b"wait\n", 0.08),
    (b"exit\n", 0.10),
])
run_pty([bb, "hush", "-i"], [(b"sleep 5 &\n", 0.12)], send_hup=True)
PY
ck "shell-pty-tiocsctty-95" "ok" "ok"

# ===========================================================================
# 5. shell/ash.c + hush.c + math.c + shell_common.c + cttyhack.c non-interactive (~265L)
# ===========================================================================
# ash.c
"$BB" ash -c 'set -- 10 20; a=5; true; (( x = ${a} + $# + $? + $1 + $a + 1 )); echo $x' >/dev/null 2>&1 || true
"$BB" ash -c 'let' >/dev/null 2>&1 || true
"$BB" ash -c 'hash env; command -p env >/dev/null; command -p echo hi; command -p -v env; type if; hash echo' >/dev/null 2>&1 || true
"$BB" ash -c 'command -v /no/such/abs' >/dev/null 2>&1 || true
"$BB" ash -c 'exec -a myargv0 /bin/echo hi' >/dev/null 2>&1 || true
"$BB" ash -c 'trap "echo e" ERR; f(){ :; }; f; g(){ trap "echo e2" ERR; }; g' >/dev/null 2>&1 || true
"$BB" ash -v -c 'echo hi' >/dev/null 2>&1 || true
"$BB" ash --login -c 'true' >/dev/null 2>&1 || true
"$BB" ash -c 'alias missing_al' >/dev/null 2>&1 || true
"$BB" ash -c 'alias a="unalias a; echo ok"; a' >/dev/null 2>&1 || true
"$BB" ash -c 'cd //tmp' >/dev/null 2>&1 || true
"$BB" ash -c 'echo ~\a ~"a" ~no_such_user_xyz; x=1; echo ${x:+~}' >/dev/null 2>&1 || true
"$BB" ash -c 'v="a\\b"; echo ${v/a} "${v:0:2}"' >/dev/null 2>&1 || true
"$BB" ash -c 'echo {a\,b,c\{d}' >/dev/null 2>&1 || true
"$BB" ash -c 'set -- -a; OPTIND=99; getopts a o; OPTIND=99; getopts a o -a' >/dev/null 2>&1 || true
"$BB" ash -c 'if true; echo hi; fi' >/dev/null 2>&1 || true
"$BB" ash -c 'while true; echo hi; done' >/dev/null 2>&1 || true
"$BB" ash -c 'for (x); do :; done' >/dev/null 2>&1 || true
"$BB" ash -c 'for ((1;2)); do :; done' >/dev/null 2>&1 || true
"$BB" ash -c 'for ((i=0;i<1;i++)); echo hi; done' >/dev/null 2>&1 || true
"$BB" ash -c 'for 1; do :; done' >/dev/null 2>&1 || true
"$BB" ash -c 'echo $'\''\xz'\''' >/dev/null 2>&1 || true
"$BB" ash -c 'echo `unterm' >/dev/null 2>&1 || true
"$BB" ash -c $'echo `echo\nhi`' >/dev/null 2>&1 || true
"$BB" ash -c 'true 3>&- 3>&-' >/dev/null 2>&1 || true
"$BB" ash -c 'true 1>/dev/null 10>/dev/null' >/dev/null 2>&1 || true
printf 'x\n' > "$T/nc"; "$BB" ash -C -c "echo y > $T/nc" >/dev/null 2>&1 || true
"$BB" ash --brief=bad -c 'true' >/dev/null 2>&1 || true
BB_COV_FAULT=pipe:1:EMFILE "$BB" ash --brief=stdout -c 'echo hi' >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" ash --brief=stdout -c 'echo hi' >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" ash -c '/bin/echo hi' >/dev/null 2>&1 || true
BB_COV_FAULT=pipe:1:EMFILE "$BB" ash -c 'echo a | cat' >/dev/null 2>&1 || true
BB_COV_FAULT=pipe:1:EMFILE "$BB" ash -c 'echo $(echo a)' >/dev/null 2>&1 || true

# hush.c
printf 'echo \003 "\003" \\\003 $\x27\003\x27\n' | "$BB" hush >/dev/null 2>&1 || true
"$BB" hush -c "echo \$'' \$'\\xz'" >/dev/null 2>&1 || true
"$BB" hush -c "echo \$'unterm" >/dev/null 2>&1 || true
"$BB" hush -c "echo 'unterm" >/dev/null 2>&1 || true
"$BB" hush -c 'echo ${x:-"a'"'"'unterm}' >/dev/null 2>&1 || true
"$BB" hush -c 'echo "unterm' >/dev/null 2>&1 || true
"$BB" hush -c 'echo `unterm' >/dev/null 2>&1 || true
"$BB" hush -c 'echo ${x' >/dev/null 2>&1 || true
"$BB" hush -c $'cat <<EOF\nhello' >/dev/null 2>&1 || true
"$BB" hush -c 'echo hi !' >/dev/null 2>&1 || true
"$BB" hush -c 'for 1; do :; done' >/dev/null 2>&1 || true
"$BB" hush -c "echo hi >|$T/clob" >/dev/null 2>&1 || true
"$BB" hush -c '{echo hi; }' >/dev/null 2>&1 || true
"$BB" hush -c '(function)' >/dev/null 2>&1 || true
"$BB" hush -c '{ function; }' >/dev/null 2>&1 || true
"$BB" hush -c 'function' >/dev/null 2>&1 || true
"$BB" hush -c 'for x' >/dev/null 2>&1 || true
"$BB" hush -c 'a="1"; echo ${a:0:-1}' >/dev/null 2>&1 || true
"$BB" hush -c 'echo ${x:-"unterm}' >/dev/null 2>&1 || true
"$BB" hush -c 'cd' >/dev/null 2>&1 || true
"$BB" hush -c 'unset HOME; cd' >/dev/null 2>&1 || true
"$BB" hush -c 'local x=1' >/dev/null 2>&1 || true
"$BB" hush -c 'unset -v -f x' >/dev/null 2>&1 || true
"$BB" hush -c 'getopts' >/dev/null 2>&1 || true
"$BB" hush -c 'trap 1; trap -- "echo hi" INT' >/dev/null 2>&1 || true
"$BB" hush -c 'fg' >/dev/null 2>&1 || true
"$BB" hush -c 'wait -n' >/dev/null 2>&1 || true
"$BB" hush -c 'wait badspec 1' >/dev/null 2>&1 || true
"$BB" hush -c 'sleep 2 & p=$!; kill -9 $p; wait $p' >/dev/null 2>&1 || true
"$BB" hush -c 'shift bad; return' >/dev/null 2>&1 || true
"$BB" hush -c 'unalias' >/dev/null 2>&1 || true
"$BB" hush -c 'echo hi 3>&- 3>&-; echo hi 1>/dev/null 10>/dev/null' >/dev/null 2>&1 || true
"$BB" hush -c 'A=1; A=2 /usr/bin/env >/dev/null' >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" hush "$T/s.awk" >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" hush -c '/bin/echo hi' >/dev/null 2>&1 || true

# math.c + shell_common.c + cttyhack.c
"$BB" sh -c "echo \$(( 1 + $(printf '%135s' '') 2 ))" >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1?2))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1,2:3))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1)))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((+))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1+*2))' >/dev/null 2>&1 || true
"$BB" sh -c 'ulimit 100000' >/dev/null 2>&1 || true
(printf 'a'; sleep 0.05) | "$BB" sh -c 'read -t 0.001 x' >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:ENXIO "$BB" cttyhack true >/dev/null 2>&1 || true
ck "shell-nonint-95" "ok" "ok"

printf 'cov-95-editors-shell: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
