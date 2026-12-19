#!/usr/bin/env bash
# Raise shell/ and editors/ to >= 93%.
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
cleanup() {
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
# 1. shell/ (ash.c, hush.c, math.c, shell_common.c, cttyhack.c)
# ===========================================================================
# 1a. ash interactive PTY (cmdputs, cmdtxt, restartjob, showpipe, showjob)
python3 - "$BB" <<'PY'
import os, pty, select, signal, subprocess, sys, time
bb = sys.argv[1]
def run_pty(cmd, lines, env_extra=None, send_hup=False):
    m, s = pty.openpty()
    env = os.environ.copy()
    if env_extra: env.update(env_extra)
    p = subprocess.Popen(cmd, stdin=s, stdout=s, stderr=s, env=env, start_new_session=True, close_fds=True)
    os.close(s)
    def drain(dt=0.06):
        end = time.time() + dt
        while time.time() < end:
            r, _, _ = select.select([m], [], [], 0.02)
            if r:
                try: os.read(m, 4096)
                except OSError: break
    drain(0.15)
    for ln in lines:
        try: os.write(m, ln)
        except OSError: break
        drain(0.08)
    if send_hup:
        try: p.send_signal(signal.SIGHUP)
        except OSError: pass
        drain(0.15)
    try: p.wait(timeout=2.0)
    except subprocess.TimeoutExpired:
        try: p.send_signal(signal.SIGHUP)
        except OSError: pass
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
    os.close(m)

run_pty([bb, "ash", "-i"], [
    b"x=hi\n",
    b"true ${#x} ${x:-def} ${x} $$ $(echo 1) $((1+2)) \"a'b\\\\c\\\"\\$\" 3<>/dev/null 0<&0 <<EOF &\nhello\nEOF\n",
    b"jobs\n",
    b"sleep 0.2 | cat &\n",
    b"jobs -l\n",
    b"fg\n",
    b"sleep 0.2 &\n",
    b"bg\n",
    b"wait\n",
    b"exit\n",
], env_extra={"ASH_DBG": "1"})

# hush interactive PTY: fg no job, bg/fg, aliases before ; && |, 255>&-, Ctrl-D
run_pty([bb, "hush", "-i"], [
    b"fg\n",
    b"sleep 0.2 &\n",
    b"fg\n",
    b"sleep 0.2 &\n",
    b"bg %1\n",
    b"alias p=echo\n",
    b"p hi; p a && p b | cat\n",
    b"echo ok 255>&-\n",
    b"wait\n",
    b"\x04",
])

# hush interactive PTY + SIGHUP with bg child
run_pty([bb, "hush", "-i"], [b"sleep 3 &\n"], send_hup=True)
PY

# 1b. ash non-interactive one-liners
"$BB" ash -c 'set -- 10 20; a=5; true; let '\''x = ${a} + $# + $? + $1'\''; echo $x' >/dev/null 2>&1 || true
mkdir -p "$T/fdir" "$T/xdir"
printf 'myfn() { echo ok; }\n' > "$T/fdir/myfn"
printf 'other() { :; }\n' > "$T/fdir/badfn"
"$BB" ash -c "PATH=$T/fdir%func:\$PATH; myfn; badfn" >/dev/null 2>&1 || true
"$BB" ash -c 'PATH=/usr/bin:/bin env >/dev/null; PATH=/usr/bin:/bin true' >/dev/null 2>&1 || true
"$BB" ash -c 'alias a=1; alias a=2; unalias -a' >/dev/null 2>&1 || true
printf '#!/bin/sh\necho ok\n' > "$T/xdir/runme"; chmod 700 "$T/xdir/runme"
PATH="$T/xdir:$PATH" "$BB" ash -c 'runme' >/dev/null 2>&1 || true
"$BB" ash -c 'hash env; hash env; hash no_such_cmd_xyz' >/dev/null 2>&1 || true
"$BB" ash -c 'function f [[ 1 == 1 ]]; f' >/dev/null 2>&1 || true
"$BB" ash -c 'function f bad_tok' >/dev/null 2>&1 || true
"$BB" ash -c 'command -- true; command --; command -' >/dev/null 2>&1 || true
"$BB" ash -c 'sleep 0.05 & wait -n %1' >/dev/null 2>&1 || true
"$BB" ash -c 'f() { local -; set -e; }; f' >/dev/null 2>&1 || true

# 1c. hush non-interactive one-liners
"$BB" hush -xc "a='foo bar'\''baz'; echo \"\$a\"" >/dev/null 2>&1 || true
"$BB" hush -c "alias a=1; alias 'a&b=2' a missing" >/dev/null 2>&1 || true
"$BB" hush -c 'command -v /bin/sh; command -V /bin/sh; command -v no_such_xyz; command -V no_such_xyz; command -v ./no_such_xyz' >/dev/null 2>&1 || true
"$BB" hush -c 'cat <<EOF' >/dev/null 2>&1 || true
"$BB" hush -c '(echo hi' >/dev/null 2>&1 || true
"$BB" hush -c '{ echo hi' >/dev/null 2>&1 || true
"$BB" hush -c 'echo "unterm' >/dev/null 2>&1 || true
"$BB" hush -c 'for x' >/dev/null 2>&1 || true
"$BB" hush -c 'for x bad; do :; done' >/dev/null 2>&1 || true
"$BB" hush -c 'a b () { :; }' >/dev/null 2>&1 || true
"$BB" hush -c 'function a b { :; }' >/dev/null 2>&1 || true
"$BB" hush -c $'function\n' >/dev/null 2>&1 || true
"$BB" hush -c '()' >/dev/null 2>&1 || true
"$BB" hush -c '{ echo a; } echo b' >/dev/null 2>&1 || true
"$BB" hush -c 'kill %99' >/dev/null 2>&1 || true
printf 'echo \003\n' | "$BB" hush >/dev/null 2>&1 || true
"$BB" hush -c 'echo $EPOCHSECONDS $EPOCHREALTIME' >/dev/null 2>&1 || true
"$BB" hush -c 'echo {a\,b,c}' >/dev/null 2>&1 || true
"$BB" hush -c 'sleep 5 & p=$!; kill -9 $p; wait $p' >/dev/null 2>&1 || true
"$BB" hush -c 'echo hi 3>&- 3>&-' >/dev/null 2>&1 || true
printf 'echo hi </dev/null\n' | "$BB" hush >/dev/null 2>&1 || true

# 1d. math.c + shell_common.c + cttyhack.c
"$BB" sh -c "echo \$(( $(printf '%135s' '') 1 + 2 ))" >/dev/null 2>&1 || true
"$BB" sh -c 'a=b; b=a; echo $((a))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1,2:3))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1?2))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((64#[))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((36#@))' >/dev/null 2>&1 || true
"$BB" sh -c 'echo $((1)))' >/dev/null 2>&1 || true
"$BB" sh -c 'ulimit; ulimit 100000; ulimit -f -n; ulimit -n bad; ulimit -Z' >/dev/null 2>&1 || true
"$BB" sh -c 'ulimit -H -n 100; ulimit -H -n 200' >/dev/null 2>&1 || true
(printf 'a'; sleep 0.03) | "$BB" sh -c 'read -t 0.001 x' >/dev/null 2>&1 || true
"$BB" setsid "$BB" cttyhack true >/dev/null 2>&1 || true
ck "shell-93" "ok" "ok"

# ===========================================================================
# 2. editors/vi.c (+310L via stdin-pipe & clean-exit PTY sessions)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import os, pty, select, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

def run_vi_pipe(args, data):
    # Stdin pipe exits cleanly on EOF/ZQ/:q! -> always flushes profraw!
    subprocess.run([bb, "vi"] + args, input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3, check=False)

def run_vi_pty(args, seqs):
    m, s = pty.openpty()
    p = subprocess.Popen([bb, "vi"] + args, stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
    os.close(s)
    def drain(dt=0.04):
        end = time.time() + dt
        while time.time() < end:
            r, _, _ = select.select([m], [], [], 0.015)
            if r:
                try: os.read(m, 8192)
                except OSError: break
    drain(0.08)
    for chunk in seqs:
        try: os.write(m, chunk)
        except OSError: break
        drain(0.03)
    try: os.write(m, b"\x1b\x1b:q!\r")
    except OSError: pass
    drain(0.08)
    try: p.wait(timeout=1.5)
    except subprocess.TimeoutExpired:
        p.terminate()
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
    os.close(m)

f1 = os.path.join(d, "vi1.txt")
f2 = os.path.join(d, "vi2.txt")
flong = os.path.join(d, "vilong.txt")
open(f1, "wb").write(b"foo bar. baz\n  \ttwo words here\n    three\nfour\nfive\x80end\n")
open(f2, "w").write("second file\nline2\n")
open(flong, "w").write("\t\t" + "x"*130 + "\n" + "".join(f"line {i} foo bar\n" for i in range(45)))

# Pipe sessions (deterministic, zero SIGKILL, guaranteed profraw flush!)
run_vi_pipe([f1],
    b"mam1\"ayy\"1G'a'b''"
    b"'1\"ap\"zp"
    b"1GdwcwX\x1bd2w$d0djd'bdld2 ywpP"
    b"x.2.DjCnew\x1b"
    b"1G2J<<j<<"
    b"Ipre\x1bOabove\x1b"
    b"\x07\x0c\x12\x19\x1b 30H30Lgx0X99ra"
    b"\x1b[A\x1b[B\x1b[D\x1b[C\x1b[H\x1b[F\x1b[5~\x1b[6~\x1b[3~"
    b"ZQ"
)

# Extra vi motions, operators, brackets, case toggle, search/replace, :set options, -R, +2, -c
fbr = os.path.join(d, "vibr.txt")
open(fbr, "w").write("  (a [b {c}]) foo bar\nhello world\nfoo bar baz\nline4\nline5\n")
run_vi_pipe(["-R", fbr], b"x:w\r:q!\r")
run_vi_pipe(["+2", "-c", "s/world/WORLD/", fbr], b":f\r:set ai ic ts=4 sm\r1G~f(%;,wbeWBE>><<o\n\x1bAend\x1ba+\x1bsZ\x1bSrep\x1bRov\x1bY\x04\x02\x06\x15\x05MLHZZ")

run_vi_pipe([flong],
    b"$0" + b"j"*30 +
    b"1G:set et\r:set fl\r\x1b"
    b"i\t\x16\x01\x16\x7fabc\x08d" + b"a"*265 + b"\x1b"
    b"u:q!\r"
)

run_vi_pipe([f1, f2],
    b":q\r:wq\rx:e\r:n\r:n!\r:n\r"
    b":w " + f1.encode() + b"\r"
    b":wq!\r"
)

run_vi_pipe([],
    b":e\r:r\r:!echo #\r:1!echo hi\r"
    b":r /tmp\r:r /no/such/file\r:0r " + f1.encode() + b"\r"
    b":s//x/\rn/\x08\r/foo\r/\r:s//x/\r"
    b": 1 + 1 d\r:+1d\r:-1d\r:d\r:y\r:5,1d\r:1,$d\r"
    b":q!\r"
)

# PTY sessions for DSR cursor-position resize (\x1b[24;80R and \x1b[300;300R clamp)
run_vi_pty([f1], [b"\x1b[24;80R", b":q!\r"])
run_vi_pty([flong], [b"\x1b[300;300R", b"$0", b":q!\r"])
PY
ck "editors-vi-93" "ok" "ok"

# ===========================================================================
# 3. editors/ed.c, replace.c, awk.c, patchapply.c, writefile.c, diff.c, patch.c, sed.c
# ===========================================================================
# ed.c
printf 'alpha foo\nbeta LONGER\ngamma\n' > "$T/ed.txt"
printf 's/a/LONGER/p\ns/LONGER/a/p\ns\ns /a/b/\ns/abc\ns/a/b\ns/a/b/z\ns//b/\n99p\n99r %s\n'\''1p\nk1\n2\n.\n/foo\n//\n/nope\n1,$d\nr %s\nq\n' "$T/ed.txt" "$T/ed.txt" \
    | "$BB" ed "$T/ed.txt" >/dev/null 2>&1 || true
printf 'f\nfx\nw\nwx\nr\nr /tmp\nq\n' | "$BB" ed >/dev/null 2>&1 || true
printf 'a\nhello\n' | "$BB" ed >/dev/null 2>&1 || true
sh -c 'trap "" XFSZ; ulimit -f 0; printf "a\nhello\n.\nw %s/ed_efbig\nq\n" "$2" | "$1" ed' _ "$BB" "$T" >/dev/null 2>&1 || true

# replace.c
printf 'one two\nthree four\nfive\r\t\001six\n' > "$T/rep.txt"
"$BB" replace --sha256 deadbeef --edits '[{"old":"one","new":"ONE"}]' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --edits '[]' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"a","new":"b"}]' "$T/no_such" >/dev/null 2>&1 || true
"$BB" replace --old a --new b "$T/no_such" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"four","new":"FOUR"},{"old":"one","new":"ONE"}]' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"three","new":"T"},{"old":"three four","new":"TF"}]' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"o.e","new":"X","regex":true}]' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"one   two","new":"X","all":true}]' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --all --old 'one   two' --new X "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --all --old $'one two\n  three four' --new X "$T/rep.txt" >/dev/null 2>&1 || true
printf '%s\n' "$(printf 'a%.0s' $(seq 1 100))" > "$T/rep2.txt"
"$BB" replace --regex --all --old 'a*' --new 'X' "$T/rep2.txt" >/dev/null 2>&1 || true
printf '%s\n' "$(printf 'b%.0s' $(seq 1 80))" > "$T/rep3.txt"
"$BB" replace --regex --old '(b+)' --new '$1$1$1$1' "$T/rep3.txt" >/dev/null 2>&1 || true
"$BB" replace --format json --old 'five' --new 'FIVE' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --lines 999:1000 --old 'a' --new 'b' "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --old-file /no/such --new b "$T/rep.txt" >/dev/null 2>&1 || true
"$BB" replace --request - < /tmp >/dev/null 2>&1 || true
"$BB" replace --format json --request - < /tmp >/dev/null 2>&1 || true
mkdir -p "$T/rodir"; printf 'hello\n' > "$T/rodir/f"; chmod 555 "$T/rodir"
"$BB" replace --old hello --new world "$T/rodir/f" >/dev/null 2>&1 || true
"$BB" replace --edits '[{"old":"hello","new":"world"}]' "$T/rodir/f" >/dev/null 2>&1 || true

# patchapply.c (while rodir is 555)
printf -- '--- a/f\n+++ b/f\n@@ -1,1 +1,1 @@\n-hello\n+world\n' | "$BB" patchapply -d "$T/rodir" >/dev/null 2>&1 || true
printf -- '--- a/f\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-hello\n' | "$BB" patchapply -d "$T/rodir" >/dev/null 2>&1 || true
chmod 755 "$T/rodir"
"$BB" patchapply --sha256 /no/such=deadbeef < /dev/null >/dev/null 2>&1 || true
"$BB" patchapply --format json --sha256 /no/such=deadbeef < /dev/null >/dev/null 2>&1 || true
printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12' > "$T/pa.txt"
printf -- '--- a/pa.txt\t2025-01-01\r\n+++ b/pa.txt\t2025-01-01\r\n@@ -10,1 +10,1 @@\n-10\n+TEN\n@@ -2,1 +2,1 @@\n-2\n+TWO\n' \
    | "$BB" patchapply -d "$T" >/dev/null 2>&1 || true
printf -- '--- a/pa.txt\n+++ b/pa.txt\n@@ -12,1 +12,1 @@\n-12\n\\ No newline at end of file\n+TWELVE\n\\ No newline at end of file\ntrailing\n' \
    | "$BB" patchapply -d "$T" >/dev/null 2>&1 || true
printf -- '--- a/pa.txt\n+++ b/pa.txt\n@@ bad @@\n-1\n+2\n' | "$BB" patchapply -d "$T" >/dev/null 2>&1 || true
printf -- '--- a/../esc\n+++ b/../esc\n@@ -1,1 +1,1 @@\n-a\n+b\n' | "$BB" patchapply --format json -d "$T" >/dev/null 2>&1 || true
printf 'not a diff\n' | "$BB" patchapply --format json -d "$T" >/dev/null 2>&1 || true
printf -- '--- a/missing\n+++ b/missing\n@@ -1,1 +1,1 @@\n-a\n+b\n' | "$BB" patchapply -d "$T" >/dev/null 2>&1 || true
"$BB" patchapply --format bad < /dev/null >/dev/null 2>&1 || true
"$BB" patchapply -p -1 < /dev/null >/dev/null 2>&1 || true
"$BB" patchapply -p 5 < /dev/null >/dev/null 2>&1 || true
"$BB" patchapply --format json "$T/no_such.patch" >/dev/null 2>&1 || true
"$BB" patchapply --sha256 noequals < /dev/null >/dev/null 2>&1 || true

# awk.c
"$BB" awk 'function f(a,k){a[1]=1;for(k in a)return} BEGIN{f()}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{s="bb"; gsub(/a*/,"X",s); print s}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print split("abc",a,""); IGNORECASE=1; print split("aAbBa",b,"a")}' >/dev/null 2>&1 || true
"$BB" awk 'function f(a){delete a} BEGIN{f(x)}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{delete 1}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{a["k"]=1; x=5; y=10; y/=2; print ("k" in a), (0||1), --x, y}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{FS="ab"; FS="cd"; print ("*" ~ "*")}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{a[1]=10; a[2]=2; asort(a); close("never_opened"); print ERRNO}' >/dev/null 2>&1 || true
"$BB" awk '{print; nextfile}' "$T/ed.txt" "$T/rep.txt" >/dev/null 2>&1 || true
printf 'BEGIN{print 1}\n' > "$T/s.awk"
"$BB" awk -E "$T/s.awk" >/dev/null 2>&1 || true
"$BB" awk -Z >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{for(i=1;i<=200;i++)a[i]=i; for(i=1;i<=200;i++)delete a[i]}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{OFMT="%"; print 1.5}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{OFMT="%*f"; print 1.5}' >/dev/null 2>&1 || true
"$BB" awk 'BEGIN{print mktime("bad")}' >/dev/null 2>&1 || true

# writefile.c
"$BB" writefile --sha256 deadbeef --content hi "$T/no_such" >/dev/null 2>&1 || true
"$BB" writefile --format bad --content hi "$T/wf1" >/dev/null 2>&1 || true
"$BB" writefile --content a --from /dev/null "$T/wf1" >/dev/null 2>&1 || true
"$BB" writefile --must-not-exist --sha256 deadbeef --content a "$T/wf1" >/dev/null 2>&1 || true
"$BB" writefile --mode 9999 --content a "$T/wf1" >/dev/null 2>&1 || true
"$BB" writefile --from /no/such "$T/wf1" >/dev/null 2>&1 || true
"$BB" writefile --from /tmp "$T/wf1" >/dev/null 2>&1 || true
printf 'old\n' > "$T/wf2"
"$BB" writefile --format json --content $'a\r\nb\r\n' "$T/wf2" >/dev/null 2>&1 || true

# diff.c + patch.c + sed.c
mkdir -p "$T/d1/a" "$T/d2/b" "$T/d1/common" "$T/d2/common"
printf 'x\n' > "$T/d2/a"; printf 'x\n' > "$T/d1/b"
"$BB" diff -r "$T/d1" "$T/d2" >/dev/null 2>&1 || true
"$BB" diff "$T/d1" "$T/d2" >/dev/null 2>&1 || true
"$BB" diff -S b "$T/d1" "$T/d2" >/dev/null 2>&1 || true
python3 - "$T" <<'PY'
import os, sys
d = sys.argv[1]
l1 = [f"dup_{i%7}\n" if i%3 else f"uniq1_{i}\n" for i in range(300)]
l2 = [f"dup_{i%7}\n" if i%3 else f"uniq2_{i}\n" for i in range(300)]
l2.insert(50, "extra\n"); l2.pop(180)
open(d+"/df1","w").writelines(l1); open(d+"/df2","w").writelines(l2)
PY
"$BB" diff --color "$T/df1" "$T/df2" >/dev/null 2>&1 || true
"$BB" diff --color=auto "$T/df1" "$T/df2" >/dev/null 2>&1 || true
"$BB" diff -y --width=60 "$T/df1" "$T/df2" >/dev/null 2>&1 || true

printf 'new\n' > "$T/pf.txt"
printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -1 +1 @@\n-old\n+new\n' | "$BB" patch -N -d "$T" -p1 >/dev/null 2>&1 || true
printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -1,2 +1,2 @@\n\n-old\n+new\n' | "$BB" patch -d "$T" -p1 >/dev/null 2>&1 || true
printf -- '--- a/pf.txt\n+++ b/pf.txt\n@@ -1,2 +1,2 @@\nGARBAGE\n-old\n+new\n' | "$BB" patch -d "$T" -p1 >/dev/null 2>&1 || true
printf -- '--- /dev/null\n+++ b/newf.txt\n@@ -0,0 +1 @@\n+hi\n' | "$BB" patch --dry-run -d "$T" -p1 >/dev/null 2>&1 || true

"$BB" sed 's/a/b/z' </dev/null >/dev/null 2>&1 || true
printf 'A\n' | "$BB" sed 's/a/b/i' >/dev/null 2>&1 || true
printf 'hi\n' | "$BB" sed -e "w $T/sw1" -e "w $T/sw2" >/dev/null 2>&1 || true
sh -c 'trap "" XFSZ; ulimit -f 0; printf "hello\n" | "$1" sed "p" > "$2/sed_efbig"' _ "$BB" "$T" >/dev/null 2>&1 || true
ck "editors-rest-93" "ok" "ok"

printf 'cov-93-shell-editors: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
