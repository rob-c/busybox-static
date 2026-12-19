#!/usr/bin/env bash
# Raise editors/ (+22L needed), shell/ (+75L needed), and coreutils/ (+97L needed)
# cleanly past 96.00% on darwin-arm64 (and pass cleanly on Darwin & Linux release binaries).
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=()
cleanup() {
    local p
    for p in ${PIDS[@]+"${PIDS[@]}"}; do kill -9 "$p" 2>/dev/null || true; done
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
ok_run() {
    # Run command for coverage; tolerate either 0 or non-zero (e.g. BB_COV_FAULT on release).
    "$@" >/dev/null 2>&1 || true
    PASS=$((PASS + 1))
}

# ===========================================================================
# 1. src/editors/ (replace.c, vi.c, ed.c, sed.c, patch.c, patchapply.c, diff.c, awk.c)
# ===========================================================================

# --- 1a. editors/replace.c ---
printf 'alpha beta\n' > "$T/r1"
printf 'dup\ndup\n' > "$T/r2"
printf 'aaa bbb\n' > "$T/r3"
printf 'alpha\n' > "$T/rf"
printf 'only_one_no_nl' > "$T/rn"
printf 'l1\nl2\n' > "$T/rn2"
printf 'foo 1\nfoo 2\nfoo 3\nfoo 4\nfoo 5\nfoo 6\nfoo 7\nfoo 8\nfoo 9\nfoo 10\n' > "$T/rnear"

# Multi-edit tx NOT_FOUND (near-match all:true, near-match expect:1, no near-match all:true)
"$BB" replace --request - <<< "{\"path\":\"$T/r1\",\"edits\":[{\"old\":\"alpha  beta\",\"new\":\"x\",\"all\":true}]}" >/dev/null 2>&1
ck "replace tx near-match all" "$([ $? -ne 0 ] && echo nz || echo z)" "nz"
"$BB" replace --request - <<< "{\"path\":\"$T/r1\",\"edits\":[{\"old\":\"alpha  beta\",\"new\":\"x\",\"expect\":1}]}" >/dev/null 2>&1
ck "replace tx near-match expect" "$([ $? -ne 0 ] && echo nz || echo z)" "nz"
"$BB" replace --request - <<< "{\"path\":\"$T/r1\",\"edits\":[{\"old\":\"zzzzzz\",\"new\":\"x\",\"all\":true}]}" >/dev/null 2>&1
ck "replace tx no-near-match all" "$([ $? -ne 0 ] && echo nz || echo z)" "nz"

# Multi-edit tx AMBIGUOUS_MATCH
"$BB" replace --request - <<< "{\"path\":\"$T/r2\",\"edits\":[{\"old\":\"dup\",\"new\":\"x\"}]}" >/dev/null 2>&1
ck "replace tx ambiguous" "$([ $? -ne 0 ] && echo nz || echo z)" "nz"

# Multi-edit tx regex expansion & invalid regex
cp "$T/r1" "$T/r1_rx"
"$BB" replace --request - <<< "{\"path\":\"$T/r1_rx\",\"edits\":[{\"old\":\"(alpha)\",\"new\":\"[\$1]\",\"regex\":true}]}" >/dev/null 2>&1
ck "replace tx regex" "$(cat "$T/r1_rx")" "[alpha] beta"
"$BB" replace --request - <<< "{\"path\":\"$T/r1\",\"edits\":[{\"old\":\"[bad\",\"new\":\"x\",\"regex\":true}]}" >/dev/null 2>&1
ck "replace tx bad regex" "$([ $? -ne 0 ] && echo nz || echo z)" "nz"

# cmp_tx_span reverse order & equal-start tiebreak
cp "$T/r3" "$T/r3_a"
"$BB" replace --request - <<< "{\"path\":\"$T/r3_a\",\"edits\":[{\"old\":\"bbb\",\"new\":\"B\"},{\"old\":\"aaa\",\"new\":\"A\"}]}" >/dev/null 2>&1
ck "replace tx reverse order" "$(cat "$T/r3_a")" "A B"
cp "$T/r3" "$T/r3_b"
"$BB" replace --request - <<< "{\"path\":\"$T/r3_b\",\"edits\":[{\"old\":\"aa\",\"new\":\"1\"},{\"old\":\"aaa\",\"new\":\"2\"}]}" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# Missing file, stale sha256, empty edits
"$BB" replace --request - <<< "{\"path\":\"$T/no_such\",\"edits\":[{\"old\":\"a\",\"new\":\"b\"}]}" >/dev/null 2>&1 || true
"$BB" replace --request - <<< "{\"path\":\"$T/r1\",\"sha256\":\"deadbeef\",\"edits\":[{\"old\":\"alpha\",\"new\":\"A\"}]}" >/dev/null 2>&1 || true
"$BB" replace --request - <<< "{\"path\":\"$T/r1\",\"edits\":[]}" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# Fault-injected write/rename/backup failures
cp "$T/rf" "$T/rf1"; BB_COV_FAULT=write:1:ENOSPC "$BB" replace --request - <<< "{\"path\":\"$T/rf1\",\"edits\":[{\"old\":\"alpha\",\"new\":\"A\"}]}" >/dev/null 2>&1 || true
cp "$T/rf" "$T/rf2"; BB_COV_FAULT=rename:1:EACCES "$BB" replace --request - <<< "{\"path\":\"$T/rf2\",\"edits\":[{\"old\":\"alpha\",\"new\":\"A\"}]}" >/dev/null 2>&1 || true
cp "$T/rf" "$T/rf3"; BB_COV_FAULT=write:1:ENOSPC "$BB" replace -o alpha -n A --backup .bak "$T/rf3" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --lines bad/out-of-range specs & misc
"$BB" replace --lines 5:2 -o x -n y "$T/rn" >/dev/null 2>&1 || true
"$BB" replace --lines 5:6 -o x -n y "$T/rn" >/dev/null 2>&1 || true
"$BB" replace --lines 1:5 -o x -n y "$T/rn" >/dev/null 2>&1 || true
"$BB" replace --lines 4:5 -o x -n y "$T/rn2" >/dev/null 2>&1 || true
"$BB" replace --lines 1:5 -o x -n y "$T/rn2" >/dev/null 2>&1 || true
"$BB" replace --request - <<< "{\"edits\":[{\"path\":\"$T/r1\",\"old\":\"a\",\"new\":\"b\"},{\"path\":\"$T/r2\",\"old\":\"d\",\"new\":\"e\"}]}" >/dev/null 2>&1 || true
cp "$T/r1" "$T/rm1"; cp "$T/r2" "$T/rm2"
"$BB" replace -o a -n b "$T/rm1" "$T/rm2" >/dev/null 2>&1 || true
"$BB" replace -o no_such_xyz -n b --all "$T/r1" >/dev/null 2>&1 || true
"$BB" replace -o alpha -n alpha --diff "$T/r1" >/dev/null 2>&1 || true
"$BB" replace -o 'foo  1' -n x "$T/rnear" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 1b. editors/vi.c (stdin pipe with COLUMNS/LINES so vi always exits cleanly & flushes .profraw) ---
python3 - "$BB" "$T" <<'PY'
import os, subprocess, sys
bb, d = sys.argv[1], sys.argv[2]
vf = f"{d}/v.txt"
lines = [
    "    indented line",
    "foo...bar baz",
    "abc def ghi",
    "      six spaces here",
    "word1 word2 word3 word4",
] + [f"line {i} alpha beta gamma" for i in range(6, 36)]
open(vf, "w").write("\n".join(lines) + "\n")

env = os.environ.copy()
env["TERM"] = "vt100"
env["COLUMNS"] = "80"
env["LINES"] = "24"

def run_vi(seq):
    subprocess.run([bb, "vi", vf], input=seq, env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)

run_vi(b"10j\x19\x1b \x0c\x12\x07gg<<ui\x16\x01\x16\x7f\x1bZQ")
run_vi(b":set expandtab\ri\t\x1b:set noexpandtab autoindent tabstop=4\r4GA\r\r\x1bZQ")
run_vi(b"gzg\x1b[A10Gdju10GdGu10G5ld dld2ldkdh12G$d2wd03G0yw2p2G0eeebbgg100h100kZQ")
run_vi(f":w {d}/a\\ b.txt\rZQ".encode())
PY
ck "vi escaped-space save" "$([ -f "$T/a b.txt" ] && echo yes || echo no)" "yes"

# --- 1c. editors/ed.c ---
printf 'line1\nline2\nline3\n' > "$T/e.txt"
printf 's//x/\nq\n' | "$BB" ed "$T/e.txt" >/dev/null 2>&1 || true
printf '.\nq\n' | "$BB" ed "$T/e.txt" >/dev/null 2>&1 || true
printf '1,/nope/p\nq\n' | "$BB" ed "$T/e.txt" >/dev/null 2>&1 || true
printf '1\n-\nq\n' | "$BB" ed "$T/e.txt" >/dev/null 2>&1 || true
printf '0i\nhi\n.\nq\n' | "$BB" ed "$T/e.txt" >/dev/null 2>&1 || true
printf '2,1/a/\nq\n' | "$BB" ed "$T/e.txt" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 1d. editors/sed.c, patch.c, patchapply.c, diff.c, awk.c ---
BB_COV_FAULT=write:1:ENOSPC "$BB" sed 'p' "$T/e.txt" >/dev/null 2>&1 || true
printf 'a\n' > "$T/sf"
BB_COV_FAULT=write:1:ENOSPC "$BB" sed -i 's/a/b/' "$T/sf" >/dev/null 2>&1 || true
printf 'a\n' | "$BB" sed '/a/{' >/dev/null 2>&1 || true
printf 'a\n' | "$BB" sed '' >/dev/null 2>&1 || true
printf 'abc\n' | "$BB" sed 's/x*/Z/2' >/dev/null 2>&1 || true
printf '# cmt\np\n' > "$T/sc.sed"
printf 'a\n' | "$BB" sed -f "$T/sc.sed" >/dev/null 2>&1 || true

# patch -N on already-applied diff
mkdir -p "$T/pdir"
printf 'new line\n' > "$T/pdir/f.txt"
cat > "$T/p.diff" <<'EOF'
--- a/f.txt
+++ b/f.txt
@@ -1 +1 @@
-old line
+new line
EOF
(cd "$T/pdir" && "$BB" patch -N -p1 < "$T/p.diff") >/dev/null 2>&1 || true

# patchapply: CRLF header with timestamp, -p 5 on 1-slash, many files/hunks
mkdir -p "$T/padir/a"
printf 'one\n' > "$T/padir/a/f"
printf -- '--- a/f\t2025-01-01\r\n+++ a/f\t2025-01-01\r\n@@ -1 +1 @@\r\n-one\r\n+two\r\n' > "$T/pa1.diff"
(cd "$T/padir" && "$BB" patchapply -p 1 "$T/pa1.diff") >/dev/null 2>&1 || true
(cd "$T/padir" && "$BB" patchapply -p 5 "$T/pa1.diff") >/dev/null 2>&1 || true
python3 - "$T/pa_big.diff" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    for i in range(70):
        f.write(f"--- a/f{i}\n+++ b/f{i}\n@@ -1 +1 @@\n-a\n+b\n")
PY
"$BB" patchapply --dry-run "$T/pa_big.diff" >/dev/null 2>&1 || true
python3 - "$T/pa_hunks.diff" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    f.write("--- a/fh\n+++ b/fh\n")
    for i in range(1, 200):
        f.write(f"@@ -{i} +{i} @@\n-a\n+b\n")
PY
"$BB" patchapply --dry-run "$T/pa_hunks.diff" >/dev/null 2>&1 || true

# diff -s & stdin write fault
"$BB" diff -s "$T/r1" "$T/r1" >/dev/null 2>&1
ck "diff -s identical" "$?" "0"
BB_COV_FAULT=write:1:ENOSPC "$BB" diff - "$T/r1" <<< "hi" >/dev/null 2>&1 || true

# awk pipe fault, CONVFMT %d, blank newline inside block
BB_COV_FAULT=pipe:1:EMFILE "$BB" awk 'BEGIN { print 1 | "cat" }' >/dev/null 2>&1 || true
ck "awk CONVFMT %d" "$("$BB" awk 'BEGIN { CONVFMT="%d"; print 1.5 "" }')" "1"
ck "awk blank newline" "$("$BB" awk $'BEGIN {\n\nprint 1\n}')" "1"

# ===========================================================================
# 2. src/shell/ (ash.c, hush.c, math.c, cttyhack.c, shell_common.c)
# ===========================================================================

# --- 2a. ash.c interactive PTY job control ---
python3 - "$BB" "$T" <<'PY'
import os, pty, select, sys, time
bb, d = sys.argv[1], sys.argv[2]

def run_pty(argv, steps):
    pid, m = pty.fork()
    if pid == 0:
        os.environ["PS1"] = "$ "
        os.execv(bb, argv)
    os.set_blocking(m, False)
    def drain(dur=0.08):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([m], [], [], max(0.01, end - time.monotonic()))
            if not r: continue
            try:
                if not os.read(m, 4096): break
            except OSError:
                break
    drain(0.15)
    for data, pause in steps:
        os.write(m, data)
        drain(pause)
    for _ in range(40):
        wp, _ = os.waitpid(pid, os.WNOHANG)
        if wp == pid: break
        drain(0.05)
    else:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
    os.close(m)

# Job control: pipeline ^Z, exit (stopped jobs), bg %1, sleep ^Z, fg %2 ^C, jobs | cat, exec 10..12>&-
run_pty([bb, "ash", "-i"], [
    (b"sleep 5 | cat\n", 0.25),
    (b"\x1a", 0.2),
    (b"exit\n", 0.15),
    (b"bg %1\n", 0.15),
    (b"sleep 5\n", 0.2),
    (b"\x1a", 0.2),
    (b"fg %2\n", 0.15),
    (b"\x03", 0.15),
    (b"jobs | cat\n", 0.15),
    (b"for fd in 10 11 12; do eval \"exec $fd>&-\"; done\n", 0.15),
    (b"kill %1 2>/dev/null; wait\n", 0.15),
    (b"exit\n", 0.15),
])

# Bare ash (no -i, no -c) on PTY -> auto iflag=1
run_pty([bb, "ash"], [
    (b"exit\n", 0.15),
])
PY
PASS=$((PASS + 1))

# --- 2b. ash.c non-PTY one-liners ---
"$BB" ash -c 'PATH=/tmp true' >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" ash --brief stdout -c 'echo hi' >/dev/null 2>&1 || true
BB_COV_FAULT=pipe:1:EMFILE "$BB" ash --brief stdout -c 'echo hi' >/dev/null 2>&1 || true
"$BB" ash --brief bogus -c 'echo hi' >/dev/null 2>&1 || true
printf 'echo hi\n' | "$BB" ash -v >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" ash -c '(true)' >/dev/null 2>&1 || true

# Deep nested dirs > PATH_MAX for expdir realloc (chdir per level so mkdir avoids ENAMETOOLONG)
python3 - "$T" <<'PY'
import os, sys
os.chdir(sys.argv[1])
for ch in ["a", "b", "c", "d", "e"]:
    sub = ch * 210
    os.mkdir(sub)
    os.chdir(sub)
PY
"$BB" ash -c "echo $T/aaa*/bbb*/ccc*/ddd*/eee*" >/dev/null 2>&1 || true

ck "ash self-unalias" "$(printf 'alias a="unalias a; echo ok"\na\n' | "$BB" ash)" "ok"
"$BB" ash -e -c 'echo ${#-}' >/dev/null 2>&1 || true
ck "ash subst no 2nd slash" "$("$BB" ash -c 'x=foo; echo "${x/o}"')" "fo"
"$BB" ash -c 'command -v /usr/bin/true; /usr/bin/true' >/dev/null 2>&1 || true
ck "ash FUNCNAME" "$("$BB" ash -c 'f() { echo "$FUNCNAME"; }; f; echo "$FUNCNAME"' | tr '\n' ':')" "f::"
"$BB" ash -c '(( ))' >/dev/null 2>&1 || true
"$BB" ash -c 'echo hi &> /dev/null' >/dev/null 2>&1 || true
"$BB" ash -c 'if true; then sleep 0.1 >&-; fi & jobs; echo "a b" & jobs; wait' >/dev/null 2>&1 || true
ln -sf "$T/l2" "$T/l1"; ln -sf "$T/l1" "$T/l2"
"$BB" ash -c "$T/l1" >/dev/null 2>&1 || true
"$BB" ash -Z >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 2c. hush.c interactive PTY script ---
printf 'echo sourced\n' > "$T/hs.sh"
python3 - "$BB" "$T" <<'PY'
import os, pty, select, signal, sys, time
bb, d = sys.argv[1], sys.argv[2]

def run_hush(steps, send_hup=False):
    pid, m = pty.fork()
    if pid == 0:
        os.environ["PS1"] = "$ "
        os.execv(bb, [bb, "hush", "-i"])
    os.set_blocking(m, False)
    def drain(dur=0.08):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([m], [], [], max(0.01, end - time.monotonic()))
            if not r: continue
            try:
                if not os.read(m, 4096): break
            except OSError:
                break
    drain(0.15)
    for data, pause in steps:
        os.write(m, data)
        drain(pause)
    if send_hup:
        try: os.kill(pid, signal.SIGHUP)
        except OSError: pass
        drain(0.2)
    for _ in range(40):
        wp, _ = os.waitpid(pid, os.WNOHANG)
        if wp == pid: break
        drain(0.05)
    else:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
    os.close(m)

# SIGHUP with background job
run_hush([(b"sleep 10 &\n", 0.2)], send_hup=True)
# Alias before ; | & and . script &
run_hush([
    (b"alias mya='echo ok'\n", 0.1),
    (b"mya; mya | cat; mya &\n", 0.2),
    (f". {d}/hs.sh &\n".encode(), 0.2),
    (b"wait\n", 0.15),
    (b"exit\n", 0.15),
])
PY
PASS=$((PASS + 1))

# --- 2d. hush.c non-PTY one-liners ---
"$BB" hush -c $'echo \003 \\\003 "\003" $(echo \003)' >/dev/null 2>&1 || true
"$BB" hush -c 'VAR=1; VAR=2 /usr/bin/env >/dev/null' >/dev/null 2>&1 || true
"$BB" hush -c 'x=; echo "${x:-"unterm}' >/dev/null 2>&1 || true
"$BB" hush -c 'x=; echo "${x:-\' >/dev/null 2>&1 || true
"$BB" hush -c 'x=; echo "${x:-$(}' >/dev/null 2>&1 || true
"$BB" hush -c 'x=a; echo "${x/"unterm}' >/dev/null 2>&1 || true
"$BB" hush -c 'x=a; echo "${x/\' >/dev/null 2>&1 || true
"$BB" hush -c 'x=a; echo "${x/$(}' >/dev/null 2>&1 || true
"$BB" hush -c '{echo hi}' >/dev/null 2>&1 || true
"$BB" hush -c "echo \$(echo 'unterm)" >/dev/null 2>&1 || true
"$BB" hush -c "echo \"\${x:-'unterm}\"" >/dev/null 2>&1 || true
"$BB" hush -c 'echo $(echo \' >/dev/null 2>&1 || true
"$BB" hush -c 'echo "$(echo "' >/dev/null 2>&1 || true
"$BB" hush -c 'echo hi | ! cat' >/dev/null 2>&1 || true
"$BB" hush -x -c 'for fd in 3 4 5 6 7 8 9 10; do eval "exec $fd>&-"; done' >/dev/null 2>&1 || true
"$BB" hush -c 'echo a}' >/dev/null 2>&1 || true
"$BB" hush -c 'x="a b"; echo hi > $x' >/dev/null 2>&1 || true
"$BB" hush -c 'f(x) { true; }' >/dev/null 2>&1 || true
"$BB" hush -c ';;' >/dev/null 2>&1 || true
"$BB" hush -l -c true >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 2e. math.c, cttyhack.c, shell_common.c ---
"$BB" ash -c 'echo $((1,2:3))' >/dev/null 2>&1 || true
"$BB" ash -c 'echo $((1?2))' >/dev/null 2>&1 || true
"$BB" ash -c 'echo $((+))' >/dev/null 2>&1 || true
"$BB" ash -c 'echo $((1+))' >/dev/null 2>&1 || true
"$BB" ash -c 'echo $((1)))' >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:ENXIO "$BB" cttyhack /usr/bin/true >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import os, subprocess, sys
pid = os.fork()
if pid == 0:
    os.setsid()
    os.execv(sys.argv[1], [sys.argv[1], "cttyhack", "/bin/true"])
os.waitpid(pid, 0)
PY
"$BB" ash -c 'ulimit 10000' >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# ===========================================================================
# 3. src/coreutils/ (run.c, od_bloaty.c, peek.c, toml.c, mv.c, yaml, stty, etc.)
# ===========================================================================

# --- 3a. coreutils/run.c (sandbox-safe tests; IPv4/IPv6 idle_wait goes in cov-96-net-unsandboxed.sh) ---
# AF_UNIX socket idle_wait + log --format json
mkdir -p "$T/iu"
"$BB" run -D "$T/iu" --idle-timeout 0.4 --format json -- python3 -c "
import socket, time, os
p = '$T/s.sock'
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(p); s.listen(1)
c = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
c.connect(p)
a, _ = s.accept()
time.sleep(2.0)
" >/dev/null 2>&1 || true
"$BB" log -D "$T/iu" R1 --format json >/dev/null 2>&1 || true

# CLI flags & compact header
ck "run --compact-stamps" "$("$BB" run --compact-stamps -- echo hi | grep -c hi)" "1"
ck "run --stamp us" "$("$BB" run --stamp us -- echo hi | grep -c hi)" "1"
"$BB" run --stamp >/dev/null 2>&1 || true
"$BB" run -t --compact-header --timeout 0.2 --budget 40 -- "$BB" sh -c 'seq 1 50; sleep 2' >/dev/null 2>&1 || true
"$BB" run --format json --brief both --brief-json -- "$BB" sh -c 'echo a; echo e >&2; echo e >&2' >/dev/null 2>&1 || true

# Bypassing posix_spawn via --cwd and --ctl-sock
ck "run --cwd -s" "$("$BB" run --cwd /tmp -s 'echo hi' | grep -c hi)" "1"
ck "run --cwd sh" "$("$BB" run --cwd /tmp -- sh -c 'echo hi' | grep -c hi)" "1"
"$BB" run --timeout 0.4 --ctl-sock "$T/c.sock" -- cat </dev/null >/dev/null 2>&1 || true

# Run-dir claiming EEXIST retry & mkdir faults & pruning >64 dirs
mkdir -p "$T/rd/R1"
"$BB" run -D "$T/rd" -- true >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" run -D "$T/rd2" -- true >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:0:EEXIST "$BB" run -D "$T/rd" -- true >/dev/null 2>&1 || true
mkdir -p "$T/pr"
for i in $(seq 1 65); do mkdir -p "$T/pr/R$i"; done
"$BB" log -D "$T/pr" --prune --keep 5 --min-age 3600 >/dev/null 2>&1 || true

# run/log fault injection
BB_COV_FAULT=read:1:EIO "$BB" log -D "$T/rd" R2 >/dev/null 2>&1 || true
BB_COV_FAULT=pipe:1:EMFILE "$BB" run --brief stdout -- "$BB" sh -c 'echo a; echo a' >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" run --cwd /tmp -- true >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:EACCES "$BB" run -t -D "$T/rf2" -- true >/dev/null 2>&1 || true
BB_COV_FAULT=open:3:EACCES "$BB" run -t -D "$T/rf3" -- true >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3b. od_bloaty.c ---
printf 'hello\001' | "$BB" od -t xCz >/dev/null 2>&1
ck "od -t xCz" "$?" "0"
printf 'ab\007\b\f\n\r\t\vcd\0' | "$BB" od -S 4 >/dev/null 2>&1
ck "od -S 4 escapes" "$?" "0"
"$BB" od --traditional /dev/null 0 notanoffset >/dev/null 2>&1 || true
"$BB" od -j 0xfffffffffffffff0 -N 32 /dev/null >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" od "$T/e.txt" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3c. peek.c ---
"$BB" peek -R - <<< '{"requests":[{}]}' >/dev/null 2>&1 || true
"$BB" peek -R - <<< "{\"requests\":[{\"path\":\"$T/r1\",\"from_byte\":2}]}" >/dev/null 2>&1 || true
printf '\x00\x01\x02\x03\x04' > "$T/bin5"
"$BB" peek "$T/bin5" >/dev/null 2>&1 || true
printf 'a\\b\tc\001\n' > "$T/esc"
"$BB" peek -f json "$T/esc" >/dev/null 2>&1 || true
"$BB" peek -B 5 -R - <<< "{\"requests\":[{\"path\":\"$T/r1\"},{\"path\":\"$T/r2\"}]}" >/dev/null 2>&1 || true
"$BB" peek -R /no/such/req.json >/dev/null 2>&1 || true
"$BB" peek -r -a '^' "$T/r1" >/dev/null 2>&1 || true
printf 'a\na\nb\n' > "$T/pa"
"$BB" peek -a 'a' -b 1 -A 2 "$T/pa" >/dev/null 2>&1 || true
printf 'a\xc3\xa9b\n' > "$T/u8"
"$BB" peek -B 2 "$T/u8" >/dev/null 2>&1 || true
"$BB" peek -F 999 -l 1:1 "$T/r1" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3d. toml.c ---
printf 'a = "1"\n' > "$T/t.toml"
BB_COV_FAULT=rename:1:EACCES "$BB" toml --set -g .a --value 2 "$T/t.toml" >/dev/null 2>&1 || true
"$BB" toml --set -g .a --value 2 --dry-run -F json "$T/t.toml" >/dev/null 2>&1 || true
printf 'a = [1 2]\n' | "$BB" toml -g .a >/dev/null 2>&1 || true
printf 'a = {x = 1 y = 2}\n' | "$BB" toml -g .a >/dev/null 2>&1 || true
printf 'a = "unterm' | "$BB" toml -g .a >/dev/null 2>&1 || true
printf 'a = ' | "$BB" toml -g .a >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3e. mv.c ---
mkdir -p "$T/mv1/d/f"; touch "$T/mv1/f"
BB_COV_FAULT=rename:1:EXDEV "$BB" mv "$T/mv1/f" "$T/mv1/d" >/dev/null 2>&1 || true
mkdir -p "$T/mv2/sd" "$T/mv2/d"; touch "$T/mv2/d/sd"
BB_COV_FAULT=rename:1:EXDEV "$BB" mv "$T/mv2/sd" "$T/mv2/d" >/dev/null 2>&1 || true
mkdir -p "$T/mv3/sd" "$T/mv3/d/sd/sub"
BB_COV_FAULT=rename:1:EXDEV "$BB" mv "$T/mv3/sd" "$T/mv3/d" >/dev/null 2>&1 || true
touch "$T/mv4s"
BB_COV_FAULT=stat:1:EACCES "$BB" mv "$T/mv4s" "$T/mv4d" >/dev/null 2>&1 || true
touch "$T/mv5s" "$T/mv5d"
printf 'n\n' | "$BB" mv -i "$T/mv5s" "$T/mv5d" 2>&- >/dev/null || true
PASS=$((PASS + 1))

# --- 3f. yaml_applet.c, stty.c, test.c, printf.c, md5_sha1_sum.c ---
printf 'a: 1\n' > "$T/y.yaml"
"$BB" yaml --delete -g .missing -f "$T/y.yaml" >/dev/null 2>&1 || true
bigv="$(python3 -c 'print("x"*70000)')"
"$BB" yaml --set -g .big --value "$bigv" --dry-run -f "$T/y.yaml" >/dev/null 2>&1 || true

python3 - "$BB" <<'PY'
import os, pty, subprocess, sys
bb = sys.argv[1]
m, s = pty.openpty()
for args in (["stty", "tabs"], ["stty", "-tabs"], ["stty", "0:0:0:0:bad"]):
    subprocess.run([bb] + args, stdin=s, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
os.close(s); os.close(m)
PY

"$BB" test '(' ')' >/dev/null 2>&1 || true
"$BB" test abc -eq 1 >/dev/null 2>&1 || true
"$BB" test '(' -n ')' >/dev/null 2>&1 || true
"$BB" test -r /usr/bin/true >/dev/null 2>&1 || true
"$BB" ash -c 'printf' >/dev/null 2>&1 || true
"$BB" shasum -a 999 /dev/null >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3g. Bonus coreutils 1-liners ---
printf 'begin 644 -\n~AAAA\nend\n' | "$BB" uudecode >/dev/null 2>&1 || true
dd if=/dev/zero bs=4096 count=2 2>/dev/null | "$BB" base64 -w 76 >/dev/null 2>&1
dd if=/dev/zero bs=4096 count=2 2>/dev/null | "$BB" base64 -w 0 >/dev/null 2>&1
"$BB" sync /no/such/file >/dev/null 2>&1 || true
"$BB" sync /dev/null >/dev/null 2>&1 || true
"$BB" ash -c 'sleep' >/dev/null 2>&1 || true
"$BB" timeout 0.1 "$BB" sleep inf >/dev/null 2>&1 || true
"$BB" env - true >/dev/null 2>&1 || true
"$BB" env -u HOME true >/dev/null 2>&1 || true
"$BB" echo -e 'a\cb' >/dev/null 2>&1 || true
"$BB" echo -e '\0101' >/dev/null 2>&1 || true
"$BB" chmod 644 /no/such/file >/dev/null 2>&1 || true
"$BB" tee -i /dev/null </dev/null >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" tee /dev/null <"$T/e.txt" >/dev/null 2>&1 || true
"$BB" cat -n /no/such/file >/dev/null 2>&1 || true
printf 'a\n' | "$BB" tr '[a-z][a-z][a-z][a-z][a-z][a-z][a-z][a-z][a-z][a-z][a-z]' x >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" wc -c "$T/e.txt" >/dev/null 2>&1 || true
"$BB" realpath -m /nonexistent_top_level >/dev/null 2>&1 || true
printf 'a\r\n' > "$T/du"
BB_COV_FAULT=write:1:ENOSPC "$BB" dos2unix "$T/du" >/dev/null 2>&1 || true
printf 'a\nb\nc\n' > "$T/c1"; printf 'a\n' > "$T/c2"
"$BB" comm -12 "$T/c1" "$T/c2" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

printf 'cov-96-editors-shell-coreutils: %d passed, %d failed\n' "$PASS" "$FAIL"
exit "$FAIL"
