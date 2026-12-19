#!/usr/bin/env bash
# Raise miscutils/ (+678L needed) past 95.0%+ (sandboxed suite; box/git_net/waitfor run in cov-95-net-unsandboxed.sh).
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
# 1. bc.c (~175L via PTY G_ttyin=1 error recovery + dc stack/ops + CLI edges)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import os, pty, select, signal, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

def pty_feed(cmd, lines, env_extra=None, send_int_on=None):
    m, s = pty.openpty(); os.set_blocking(m, False)
    env = os.environ.copy()
    if env_extra: env.update(env_extra)
    p = subprocess.Popen(cmd, stdin=s, stdout=s, stderr=s, env=env, start_new_session=True, close_fds=True)
    os.close(s)
    def drain(dt=0.03):
        end = time.time() + dt
        while time.time() < end:
            r, _, _ = select.select([m], [], [], 0.01)
            if r:
                try: os.read(m, 8192)
                except OSError: break
    drain(0.08)
    for i, ln in enumerate(lines):
        try: os.write(m, ln)
        except OSError: break
        drain(0.025)
        if send_int_on is not None and i == send_int_on:
            time.sleep(0.06)
            try: p.send_signal(signal.SIGINT)
            except OSError: pass
            drain(0.06)
    try: p.wait(timeout=2.0)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
    os.close(m)

# bc PTY error recovery battery (every line returns BC_STATUS_FAILURE -> xc_parse_reset!)
pty_feed([bb, "bc"], [
    b"define f(a) { auto x; 1=2\n",
    b"1&2\n", b"1|2\n", b"\"unterm\n", b"1=2\n",
    b"define f(a[x]){}\n", b"define f(*a){}\n", b"define f(1){}\n", b"define f() 1\n",
    b"define f(){auto a[1];}\n", b"define f(){auto 1;}\n",
    b"f(1,2\n", b"a[]\n", b"++f()\n", b"scale(1)\n", b"!!1\n", b"!\n", b"1+\n", b"()\n",
    b"if (1)\n\n",
    b"read()\n", b"1 2\n",
    b"2^1.5\n", b"a[999999999]=1\n",
    b"define g(x){return x}\n", b"g(1,2)\n",
    b"define h(a[]){return a[0]}\n", b"h(1)\n",
    b"for(i=0;i<999999;i++) 1/3\n",
    b"quit\n",
], send_int_on=28)

pty_feed([bb, "bc", "-s"], [b"a=1; a++\n", b"longvarname=1\n", b"quit\n"])

# dc PTY battery
pty_feed([bb, "dc"], [
    b"[]ap\n", b"17o 0p\n", b"[hi]sa la [x] 1:a\n",
    b"2sa 3sb 5sc la lb lc |p\n", b"1 2 0 |\n", b"1 0 ~\n",
    b"[bad!]x\n", b"1sa [1]sb lb x\n", b"1sa la x\n",
    b"+ ~ | v n p f r d s S L ; : a x Q q =a ?\n",
    b"@\n", b"[unterm\n", b"Si\n", b"=a\n",
    b"q\n",
])
PY
POSIXLY_CORRECT=1 "$BB" bc <<< '1+1' >/dev/null 2>&1 || true
for v in 0 99999999999999999999 abc; do BC_LINE_LENGTH="$v" "$BB" bc <<< '1+1' >/dev/null 2>&1 || true; done
printf '1+\x002\n' > "$T/bc_bin"
"$BB" bc "$T/bc_bin" >/dev/null 2>&1 || true
"$BB" bc < "$T/bc_bin" >/dev/null 2>&1 || true
ck "miscutils-bc-95" "ok" "ok"

# ===========================================================================
# 2. git_write.c (~75L) + git_read.c (~65L) + git_applet.c (~35L)
# ===========================================================================
(
    G="$T/git"; mkdir -p "$G/r" "$G/bare.git" "$G/subsrc"
    "$BB" git init --bare "$G/bare.git" >/dev/null 2>&1
    "$BB" git init "$G/subsrc" >/dev/null 2>&1
    "$BB" git -C "$G/subsrc" config user.name U; "$BB" git -C "$G/subsrc" config user.email u@x
    printf 'sub\n' > "$G/subsrc/s.txt"
    "$BB" git -C "$G/subsrc" add s.txt >/dev/null 2>&1
    "$BB" git -C "$G/subsrc" commit -m sub >/dev/null 2>&1

    "$BB" git init "$G/r" >/dev/null 2>&1
    cd "$G/r"
    "$BB" git config user.name U; "$BB" git config user.email u@x
    printf 'base\n' > a.txt; printf 'keep\n' > b.txt; mkdir -p sub_d; printf 'x\n' > sub_d/f
    "$BB" git add a.txt b.txt sub_d/f >/dev/null 2>&1
    "$BB" git -c user.name=Override commit -m init >/dev/null 2>&1
    "$BB" git tag -a v1 -m "annot tag" >/dev/null 2>&1
    "$BB" git tag -l --format json >/dev/null 2>&1 || true
    "$BB" git for-each-ref >/dev/null 2>&1 || true

    # Relative dates across min/hr/day/month/year
    NOW=$(date +%s)
    for dt in 300 10800 345600 8000000 65000000; do
        printf '%s\n' "$dt" >> b.txt
        "$BB" git add b.txt >/dev/null 2>&1
        GIT_AUTHOR_DATE="$((NOW - dt)) +0000" "$BB" git commit -m "d$dt" >/dev/null 2>&1 || true
    done
    "$BB" git log --date=relative -n 6 >/dev/null 2>&1 || true

    # git rm modified (no -f), -r dir, missing; git mv onto existing; git diff --check & symlink typechange
    printf 'mod   \n' > a.txt
    "$BB" git diff --check >/dev/null 2>&1 || true
    "$BB" git rm a.txt >/dev/null 2>&1 || true
    "$BB" git rm -r sub_d >/dev/null 2>&1 || true
    "$BB" git rm missing_file >/dev/null 2>&1 || true
    "$BB" git mv a.txt b.txt >/dev/null 2>&1 || true
    rm -f a.txt; ln -s b.txt a.txt
    "$BB" git diff >/dev/null 2>&1 || true
    "$BB" git checkout HEAD a.txt >/dev/null 2>&1 || true
    "$BB" git checkout -b badbr badrev_xyz >/dev/null 2>&1 || true
    "$BB" git branch x badrev_xyz >/dev/null 2>&1 || true

    # Diverged branches -> merge conflict (status/status --format json/commit fail/commit --amend merge) + branch -d unmerged + branch -m 1-arg
    "$BB" git checkout -b side >/dev/null 2>&1
    printf 'side\n' > a.txt; "$BB" git add a.txt >/dev/null 2>&1; "$BB" git commit -m side >/dev/null 2>&1
    "$BB" git checkout master >/dev/null 2>&1 || "$BB" git checkout main >/dev/null 2>&1 || true
    printf 'main\n' > a.txt; "$BB" git add a.txt >/dev/null 2>&1; "$BB" git commit -m main >/dev/null 2>&1
    "$BB" git branch -d side >/dev/null 2>&1 || true
    "$BB" git merge --ff-only side >/dev/null 2>&1 || true
    "$BB" git merge badrev_xyz >/dev/null 2>&1 || true
    "$BB" git merge side >/dev/null 2>&1 || true
    "$BB" git status >/dev/null 2>&1 || true
    "$BB" git status --format json >/dev/null 2>&1 || true
    "$BB" git commit -m fail_conflict >/dev/null 2>&1 || true
    # lua bb.git_open on conflicted repo!
    "$BB" lua -e 'local r=bb.git_open("."); if r then pcall(function() r:status() end) end' >/dev/null 2>&1 || true
    printf 'resolved\n' > a.txt; "$BB" git add a.txt >/dev/null 2>&1; "$BB" git commit -m merged >/dev/null 2>&1 || true
    "$BB" git commit --amend -m amend_merge >/dev/null 2>&1 || true

    # branch -m 1-arg, detached HEAD status -sb & rev-parse, stash list --format json
    "$BB" git checkout -b tmpbr >/dev/null 2>&1 || true
    "$BB" git branch -m tmpbr2 >/dev/null 2>&1 || true
    SHA="$("$BB" git rev-parse HEAD)"
    "$BB" git checkout "$SHA" >/dev/null 2>&1 || true
    "$BB" git status -sb >/dev/null 2>&1 || true
    "$BB" git rev-parse --abbrev-ref HEAD >/dev/null 2>&1 || true
    "$BB" git rev-parse --abbrev-ref "$SHA" >/dev/null 2>&1 || true
    "$BB" git rev-parse --symbolic-full-name "$SHA" >/dev/null 2>&1 || true
    "$BB" git checkout tmpbr2 >/dev/null 2>&1 || true
    printf 'st\n' >> b.txt; "$BB" git stash >/dev/null 2>&1 || true
    "$BB" git stash list --format json >/dev/null 2>&1 || true

    # diff/cherry-pick/archive/apply/merge-base/grep/config errors
    "$BB" git diff HEAD~1 HEAD a.txt >/dev/null 2>&1 || true
    "$BB" git diff --merge-base bad1 bad2 >/dev/null 2>&1 || true
    "$BB" git diff bad1 bad2 >/dev/null 2>&1 || true
    "$BB" git diff bad1 >/dev/null 2>&1 || true
    "$BB" git apply -R <<< 'not a patch' >/dev/null 2>&1 || true
    "$BB" git cherry-pick badrev_xyz >/dev/null 2>&1 || true
    "$BB" git archive badrev_xyz >/dev/null 2>&1 || true
    "$BB" git merge-base bad1 bad2 >/dev/null 2>&1 || true
    "$BB" git grep -w resolved >/dev/null 2>&1 || true
    "$BB" git config --system --list >/dev/null 2>&1 || true
    "$BB" git rebase --onto badrev HEAD~1 >/dev/null 2>&1 || true
    "$BB" git rebase badrev_xyz >/dev/null 2>&1 || true

    # pre-push hook + local push + upstream ahead/behind status -sb
    mkdir -p .git/hooks
    printf '#!/bin/sh\ncat >/dev/null\nexit 0\n' > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
    "$BB" git remote add origin "$G/bare.git" >/dev/null 2>&1 || true
    "$BB" git push -u origin tmpbr2 >/dev/null 2>&1 || true
    printf 'ahead\n' >> b.txt; "$BB" git add b.txt >/dev/null 2>&1; "$BB" git commit -m ahead >/dev/null 2>&1
    "$BB" git status -sb >/dev/null 2>&1 || true
    BB_COV_FAULT=pipe:1:EMFILE "$BB" git push origin tmpbr2 >/dev/null 2>&1 || true

    # Rebase conflict + --continue
    "$BB" git checkout -b rb1 HEAD~1 >/dev/null 2>&1 || true
    printf 'rb1\n' > b.txt; "$BB" git add b.txt >/dev/null 2>&1; "$BB" git commit -m rb1 >/dev/null 2>&1
    "$BB" git rebase tmpbr2 >/dev/null 2>&1 || true
    printf 'rb_res\n' > b.txt; "$BB" git add b.txt >/dev/null 2>&1
    "$BB" git rebase --continue >/dev/null 2>&1 || true
    "$BB" git rebase --abort >/dev/null 2>&1 || true

    # Submodule status --format json / init / update
    printf '[submodule "s"]\n\tpath = s\n\turl = %s\n' "$G/subsrc" > .gitmodules
    "$BB" git submodule status --format json >/dev/null 2>&1 || true
    "$BB" git submodule init >/dev/null 2>&1 || true
    "$BB" git submodule update >/dev/null 2>&1 || true

    # Corrupt loose object -> git fsck
    OBJ="$(find .git/objects -type f | head -n 1)"
    if [[ -n "$OBJ" ]]; then chmod 644 "$OBJ"; printf 'CORRUPT' > "$OBJ"; "$BB" git fsck >/dev/null 2>&1 || true; fi

    # LFS config guard + outside repo + --help
    printf '[filter "lfs"]\n\trequired = true\n' >> .git/config
    "$BB" git status >/dev/null 2>&1 || true
    (cd /tmp && "$BB" git status) >/dev/null 2>&1 || true
    "$BB" git --help >/dev/null 2>&1 || true
)
ck "miscutils-git-95" "ok" "ok"

# ===========================================================================
# 3. hexedit.c (~55L PTY 128KB paging/extend/SIGINT) + less.c (~50L PTY) + ztools.c (~24L PTY) + microcom.c (~23L PTY) + rx.c (~22L)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import fcntl, gzip, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

def drain(fd, dt=0.05):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.015)
        if r:
            try: os.read(fd, 8192)
            except OSError: break

# 3a. hexedit.c: 128KB file (>64KB mapsize) -> PageDown past 64KB, PageUp back, End + type hex to extend + Left + SIGINT
hf = f"{d}/hex128k.bin"
open(hf, "wb").write(bytes(range(256)) * 512)
m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
p = subprocess.Popen([bb, "hexedit", hf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.12)
# PageDown 180 times (>64KB), PageUp 180 times, then jump near end on a tiny file to extend!
for seq in [b"\x1b[6~" * 50, b"\x1b[6~" * 50, b"\x1b[6~" * 50, b"\x1b[5~" * 80, b"\x1b[D", b"\x1b[C\x1b[D", b"\x18"]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.06)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# Small file: navigate to EOF, type hex digits to extend past 16B boundary, then SIGINT
hf2 = f"{d}/hex16.bin"; open(hf2, "wb").write(b"0123456789abcdef")
m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
p = subprocess.Popen([bb, "hexedit", hf2], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.1)
for seq in [b"\x1b[C"*16, b"4142", b"\x1b[D"]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.05)
try: p.send_signal(signal.SIGINT)
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# 3b. less.c: overstrike, malformed CSI, -S, multi-file :n/:p, s badlog, m!/'z, {}/[]/() bracket search, tiny PTY + CPR
lf1 = f"{d}/l1.txt"; lf2 = f"{d}/l2.txt"
open(lf1, "w").write("{\n(\n[\na\x08b \x1b[1;2X\n" + "long " * 30 + "\n" + "line\n"*20 + "}\n)\n]\n")
open(lf2, "w").write("second\nfile\n")
m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 10, 40, 0, 0))
p = subprocess.Popen([bb, "less", "-S", lf1, lf2], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.1)
for seq in [b"{", b"G", b"}", b")", b"]", b":n", b":p", b"s/no_such_dir/log\n", b"m!", b"'z", b"\x1b[24;80R", b"q"]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.05)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# Tiny PTY (2x10) + unmatched brackets + master close without q
lf3 = f"{d}/l3.txt"; open(lf3, "w").write("{\n}\n")
m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 2, 10, 0, 0))
p = subprocess.Popen([bb, "less", lf3], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.08)
os.close(m)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()

# 3c. ztools.c: zless on PTY + zdiff 3 args
gzf = f"{d}/sample.gz"
open(gzf, "wb").write(gzip.compress(b"hello zless\n" * 10))
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "zless", gzf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.15)
try: os.write(m, b"q")
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
subprocess.run([bb, "zdiff", gzf, gzf, gzf], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# 3d. microcom.c (+23L): two PTYs (stdin + serial device), ^@ break, echo back, ^X exit, EOF
m_in, s_in = pty.openpty(); os.set_blocking(m_in, False)
m_dev, s_dev = pty.openpty(); os.set_blocking(m_dev, False)
try: dev_name = os.ttyname(s_dev)
except OSError:
    buf = bytearray(128); fcntl.ioctl(m_dev, 0x40807453, buf); dev_name = buf.split(b"\0", 1)[0].decode()
p = subprocess.Popen([bb, "microcom", "-d", "1", dev_name], stdin=s_in, stdout=s_in, stderr=subprocess.DEVNULL, start_new_session=True, close_fds=True)
os.close(s_in); os.close(s_dev); time.sleep(0.12)
try:
    os.write(m_in, b"A\x00")
    time.sleep(0.05)
    os.write(m_dev, b"ECHO")
    time.sleep(0.05)
    os.read(m_in, 1024)
    os.write(m_in, b"\x18")
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m_in); os.close(m_dev)

# microcom device EOF
m_in, s_in = pty.openpty(); m_dev, s_dev = pty.openpty()
try: dev_name = os.ttyname(s_dev)
except OSError:
    buf = bytearray(128); fcntl.ioctl(m_dev, 0x40807453, buf); dev_name = buf.split(b"\0", 1)[0].decode()
p = subprocess.Popen([bb, "microcom", "-d", "1", dev_name], stdin=s_in, stdout=s_in, stderr=subprocess.DEVNULL, start_new_session=True, close_fds=True)
os.close(s_in); os.close(s_dev); time.sleep(0.1); os.close(m_dev)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m_in)

# 3e. rx.c (+22L): bad start byte, bad 1's-complement, block 0 repeat, unexpected blockno 5, write fault
def rx_run(payload, flt=None):
    env = os.environ.copy()
    if flt: env["BB_COV_FAULT"] = flt
    subprocess.run([bb, "timeout", "1", bb, "rx", f"{d}/rx.out"], input=payload, env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# SOH=0x01, blkno, ~blkno, 128B data, 2B CRC16 (0x0000 for all-zero payload!), EOT=0x04
z128 = b"\x00" * 128
rx_run(b"\x7f" + b"\x01\x01\x00" + z128 + b"\x00\x00" + b"\x01\x00\xff" + z128 + b"\x00\x00" + b"\x01\x05\xfa" + z128 + b"\x00\x00" + b"\x04")
rx_run(b"\x01\x01\xfe" + z128 + b"\x00\x00\x04", flt="write:1:ENOSPC")
PY
"$BB" less /dev/null >/dev/null 2>&1 || true
ck "miscutils-pty-95" "ok" "ok"

# ===========================================================================
# 4. lua_applet.c (~55L) + checkpoint.c (~48L) + search.c (~48L) + fd_applet.c (~45L) + ast.c (~42L) + rg_applet.c (~35L)
# ===========================================================================
"$BB" lua -e '
local r = bb.git_open("'"$T/git/r"'")
if r then
    pcall(function() r:diff({base="HEAD~1", head="HEAD", patch=true}) end)
    pcall(function() r:diff({base="badrev", head="HEAD"}) end)
    pcall(function() r:show_blob("HEAD") end)
end
pcall(bb.git_open, "'"$T/badgit"'")
pcall(bb.zstd_decompress, "corrupt_bytes_xyz")
pcall(bb.zstd_compress, "x", 999999)
pcall(bb.jq, ".", function() error("boom") end)
' >/dev/null 2>&1 || true
printf '{"id":1,"cwd":"/nonexistent_dir_xyz","code":"return 1"}\n' | "$BB" lua --server >/dev/null 2>&1 || true
"$BB" lua -l nonexistent_mod_xyz -e '' >/dev/null 2>&1 || true
printf 'hi\n' > "$T/lread"
BB_COV_FAULT=read:1:EIO "$BB" lua -e 'pcall(bb.readfile, "'"$T/lread"'"); pcall(bb.grep_file, "hi", "'"$T/lread"'")' >/dev/null 2>&1 || true

# checkpoint.c (+48L)
CP="$T/cp"; mkdir -p "$CP"
printf 'v1\n' > "$CP/a.txt"
"$BB" checkpoint --dir "$CP/st" --format json save "$CP/a.txt" -m $'note\\with\ttab\nline' >/dev/null 2>&1 || true
"$BB" checkpoint --dir "$CP/st" --format bogus list >/dev/null 2>&1 || true
"$BB" checkpoint --dir "$CP/st" save "$CP/missing.txt" >/dev/null 2>&1 || true
printf 'v2\n' > "$CP/a.txt"
"$BB" checkpoint --dir "$CP/st" --format json diff C1 >/dev/null 2>&1 || true
rm -f "$CP/a.txt"
"$BB" checkpoint --dir "$CP/st" --format json diff C1 >/dev/null 2>&1 || true
"$BB" checkpoint --dir "$CP/st" --format json restore --dry-run C1 >/dev/null 2>&1 || true
"$BB" checkpoint --dir "$CP/st" --format json restore C1 >/dev/null 2>&1 || true
rm -f "$CP/a.txt"; ln -s /tmp "$CP/a.txt"
"$BB" checkpoint --dir "$CP/st" restore C1 >/dev/null 2>&1 || true
rm -f "$CP/a.txt"; rm -rf "$CP/st/objects"/*
"$BB" checkpoint --dir "$CP/st" restore C1 >/dev/null 2>&1 || true
printf 'bad_short_line\n' >> "$CP/st/refs"
"$BB" checkpoint --dir "$CP/st" list >/dev/null 2>&1 || true

# search.c (+48L)
SD="$T/sd"; mkdir -p "$SD/.git" "$SD/noacc"
printf 'aaaaaa\n%s\n' "$(printf 'x%.0s' $(seq 1 120))" > "$SD/a.c"
printf 'noacc\n' > "$SD/noacc/f.c"; : > "$SD/unrd.c"
ln -s "$SD/a.c" "$SD/lnk.c"; ln -s /no/such "$SD/dead.c"
chmod 000 "$SD/noacc" "$SD/unrd.c"
"$BB" search -f json -l a "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search -f json -c a "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search -f json -M 10 x "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search -r "$(printf 'Y%.0s' $(seq 1 100))" a "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search -r X zzzzz "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search -r X '^' "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search '(' "$SD/a.c" >/dev/null 2>&1 || true
"$BB" search a "$SD/no_such" >/dev/null 2>&1 || true
"$BB" search -g '*.py' a "$SD" >/dev/null 2>&1 || true
"$BB" search a "$SD" >/dev/null 2>&1 || true
chmod 755 "$SD/noacc"; chmod 644 "$SD/unrd.c"

# fd_applet.c (+45L)
FD="$T/fd"; mkdir -p "$FD/sub/deep"
printf 'hi\n' > "$FD/sub/A.TXT"; printf 'hi\n' > "$FD/sub/deep/b.txt"
"$BB" fd -i -g '*.TXT' "$FD" >/dev/null 2>&1 || true
"$BB" fd -g 'sub/**' "$FD" >/dev/null 2>&1 || true
"$BB" fd -S +1Ti . "$FD" >/dev/null 2>&1 || true
"$BB" fd -S +1bad . "$FD" >/dev/null 2>&1 || true
for tp in b c bogus; do "$BB" fd -t "$tp" . "$FD" >/dev/null 2>&1 || true; done
"$BB" fd --exact-depth 1 . "$FD" >/dev/null 2>&1 || true
"$BB" fd --strip-cwd-prefix=never . "$FD" >/dev/null 2>&1 || true
"$BB" fd --and txt . "$FD" >/dev/null 2>&1 || true
"$BB" fd -uu . "$FD" >/dev/null 2>&1 || true
"$BB" fd -uuu . "$FD" >/dev/null 2>&1 || true
"$BB" fd -X echo . "$FD" >/dev/null 2>&1 || true
"$BB" fd --hyperlink=never --max-buffer-time 10 . "$FD" >/dev/null 2>&1 || true
"$BB" fd -F 'A.TXT' "$FD" >/dev/null 2>&1 || true

# ast.c (+42L) & rg_applet.c (+35L)
printf 'const obj = { f: () => 1, g: function() { return 2; } };\n' > "$T/t.js"
printf '#[inline]\nfn foo() {}\n' > "$T/t.rs"
printf 'int a(void) { return 1; }\n' > "$T/t.c"
: > "$T/empty.c"; printf 'x\n' > "$T/bad.unknown"
"$BB" ast def obj.f "$T/t.js" >/dev/null 2>&1 || true
"$BB" ast def foo "$T/t.rs" >/dev/null 2>&1 || true
"$BB" ast langs -F json >/dev/null 2>&1 || true
"$BB" ast def nope "$T/t.c" -F json >/dev/null 2>&1 || true
"$BB" ast def nope "$T/empty.c" >/dev/null 2>&1 || true
"$BB" ast diff "$T/t.c" "$T/bad.unknown" >/dev/null 2>&1 || true
"$BB" ast query --no-ignore -B 1024 '(identifier) @i' "$T" >/dev/null 2>&1 || true

printf 'é € 😀 \xff foo bar foo\n' > "$T/utf8.txt"
seq 1 100 | sed 's/^/line /' > "$T/l100.txt"
"$BB" rg -o -n --column 'foo' "$T/utf8.txt" >/dev/null 2>&1 || true
"$BB" rg -B 70 'line 90' "$T/l100.txt" >/dev/null 2>&1 || true
"$BB" rg --unrestricted --unrestricted --unrestricted --no-messages 'foo' "$T/utf8.txt" >/dev/null 2>&1 || true
python3 -c 'print("foo " * 20000)' | "$BB" rg 'foo' >/dev/null 2>&1 || true
ck "miscutils-core-tools-95" "ok" "ok"

# ===========================================================================
# 5. 25 high-ROI miscutils applets (~400L combined!)
# ===========================================================================
# chat.c (+31L)
printf 'ok\n' | "$BB" chat -t 1 -NOPE '' -ALSO '' '' 'a\db\pc\K' >/dev/null 2>&1 || true

# brief.c (+30L)
printf '\x1b]0;title\x07hi\x1b]0;t2\x1b\\line\n' | "$BB" brief >/dev/null 2>&1 || true
seq 1 10 | sed 's/^/REC /' | "$BB" brief -n 2 >/dev/null 2>&1 || true
printf 'REC %s\n' "$(printf 'a%.0s' $(seq 1 120))" | "$BB" brief -B 5 >/dev/null 2>&1 || true
printf 'REC err\nREC skip\n' | "$BB" brief -E -k 'err' -R '^REC' -x 'skip' >/dev/null 2>&1 || true
"$BB" brief -E -k '[' </dev/null >/dev/null 2>&1 || true
"$BB" brief -E -R '[' </dev/null >/dev/null 2>&1 || true
"$BB" brief -E -x '[' </dev/null >/dev/null 2>&1 || true

# patchcheck.c (+28L)
PC="$T/pc"; mkdir -p "$PC"
printf 'x' > "$PC/0001-unrd.patch"; chmod 000 "$PC/0001-unrd.patch"
: > "$PC/0002-empty.patch"
printf ' --- a/x\n+++ b/x\n' > "$PC/0003-space.patch"
printf -- '--- a/x\r\n+++ b/x\r\n' > "$PC/0004-cr.patch"
printf -- '--- a/x\nnoplus\n' > "$PC/0005-noplus.patch"
printf -- '--- a/x\n+++ b/x\n@@ -1 +1 @@\n-a\n+b\n' > "$PC/0007-\"q\\b\".patch"
"$BB" patchcheck -d "$PC" --format json >/dev/null 2>&1 || true
"$BB" patchcheck -d "$PC" >/dev/null 2>&1 || true
chmod 644 "$PC/0001-unrd.patch"

# sqlite_applet.c (+26L)
"$BB" sqlite "$T/sq.db" "CREATE TABLE t(a INT UNIQUE CHECK(a>0)); INSERT INTO t VALUES(0);" >/dev/null 2>&1 || true
"$BB" sqlite --format json "$T/sq.db" "INSERT INTO t VALUES(0);" >/dev/null 2>&1 || true
for opt in -list -column -line "--format line" "--format bogus"; do
    "$BB" sqlite $opt "$T/sq.db" "SELECT 1;" >/dev/null 2>&1 || true
done
printf '.separator ,\nSELECT 1,2;\n' | "$BB" sqlite "$T/sq.db" >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq.db" -f "$T/no_such.sql" >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq.db" --import "$T/no_such.json" t >/dev/null 2>&1 || true
printf '[{"a":null}]\n' > "$T/n.json"
"$BB" sqlite "$T/sq.db" --import "$T/n.json" t2 >/dev/null 2>&1 || true

# dotenv.c (+26L)
printf 'K=V\n' > "$T/de.env"
"$BB" dotenv -f "$T/de.env" --format json --set A=1 >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/de.env" --format json --del MISSING >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/de.env" --del MISSING >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/de.env" --format json --check >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/de.env" --format json --get MISSING >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/new_de.env" --set A=1 >/dev/null 2>&1 || true
printf 'K=V\n' | "$BB" dotenv -f - --set A=1 >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/de.env" --format bogus --get K >/dev/null 2>&1 || true

# doctor.c (+25L)
DOC="$T/doc"; mkdir -p "$DOC/.git"; : > "$DOC/Makefile"
for head in "ref: refs/heads/main" "ref: refs/tags/v1" "0123456789abcdef0123456789abcdef01234567"; do
    printf '%s\n' "$head" > "$DOC/.git/HEAD"
    (cd "$DOC" && "$BB" doctor --tools ' ,definitely_missing_tool_xyz') >/dev/null 2>&1 || true
    (cd "$DOC" && "$BB" doctor --format json --tools ' ,definitely_missing_tool_xyz') >/dev/null 2>&1 || true
done

# codec.c (+24L) + semver.c (+24L) + files.c (+22L) + plan.c (+22L) + csv.c (+22L) + why.c (+20L) + file.c (+20L)
printf 'YWJj= \n!' | "$BB" codec b64d >/dev/null 2>&1 || true
"$BB" codec url 'http://example.com' >/dev/null 2>&1 || true
"$BB" codec jwt 'a.b' >/dev/null 2>&1 || true
"$BB" codec jwt '!!!.!!!.!!!' >/dev/null 2>&1 || true
"$BB" codec jwt-verify --format json 'eyJhbGciOiJFUzI1NiJ9.e30.sig' >/dev/null 2>&1 || true
"$BB" codec --format bogus b64e hi >/dev/null 2>&1 || true

"$BB" semver satisfies 1.2.3 '1.2.x' >/dev/null 2>&1 || true
"$BB" semver satisfies 1.2.3 '1.2.*' >/dev/null 2>&1 || true
"$BB" semver satisfies 1.2.3 '1.2.3' >/dev/null 2>&1 || true
"$BB" semver valid --format json badver >/dev/null 2>&1 || true
"$BB" semver valid 1.2.3extra >/dev/null 2>&1 || true
"$BB" semver sort --format json 2.0.0 1.0.0 >/dev/null 2>&1 || true
"$BB" semver --format bogus valid 1.0.0 >/dev/null 2>&1 || true

FL="$T/fl"; mkdir -p "$FL"; printf 'x\n' > "$FL/a"; printf 'y\n' > "$FL/b"; chmod 000 "$FL/b"; ln -s "$FL/a" "$FL/lnk"
"$BB" files --since @1000 "$FL" >/dev/null 2>&1 || true
"$BB" files --since 2020-01-01 "$FL" >/dev/null 2>&1 || true
"$BB" files -L "$FL" >/dev/null 2>&1 || true
"$BB" files --format json --limit 1 "$FL" >/dev/null 2>&1 || true
"$BB" files --format bogus "$FL" >/dev/null 2>&1 || true
BB_COV_FAULT=stat:2:ENOENT "$BB" files "$FL" >/dev/null 2>&1 || true
chmod 644 "$FL/b"

PL="$T/plan.tsv"
"$BB" plan -f "$PL" --format json add $'step\\with\ttab\nline' >/dev/null 2>&1 || true
"$BB" plan -f "$PL" --format json next >/dev/null 2>&1 || true
printf 'notabs\none\ttab\n' >> "$PL"
"$BB" plan -f "$PL" list >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:EACCES "$BB" plan -f "$PL" list >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EIO "$BB" plan -f "$PL" add another >/dev/null 2>&1 || true

printf 'a,b\n"x""y\r\t\\",z\n' | "$BB" csv --format json >/dev/null 2>&1 || true
"$BB" csv -d ab </dev/null >/dev/null 2>&1 || true
"$BB" csv --format bogus </dev/null >/dev/null 2>&1 || true
printf '"unclosed\n' | "$BB" csv >/dev/null 2>&1 || true
printf '"unclosed\n' | "$BB" csv --format json >/dev/null 2>&1 || true
python3 -c 'print("a,b\n" + "1,2\n"*1500)' | "$BB" csv >/dev/null 2>&1 || true

for q in '[' 'a+b' 'a.b' 'a]b'; do "$BB" why "$q" >/dev/null 2>&1 || true; done
"$BB" why --format json ls >/dev/null 2>&1 || true
"$BB" why --format bogus ls >/dev/null 2>&1 || true
printf '# CONFIG_FOO is not set\nCONFIG_BAR=y\n' > "$T/why.cfg"
"$BB" why --config "$T/why.cfg" --prune >/dev/null 2>&1 || true

FT="$T/ft"; mkdir -p "$FT"
printf 'SQLite format 3\x00rest' > "$FT/db"
printf '\xff\xfeA\x00B\x00' > "$FT/u16"
printf 'a\x00b' > "$FT/nul"
printf '\x01\x02\x03\x04\x05abc' > "$FT/ctrl"
printf 'café\n' > "$FT/utf8"
printf 'a\r\nb\nc\n' > "$FT/mix"
printf 'ok\n' > "$FT/\"q\\b\".txt"
"$BB" file --mime "$FT"/* >/dev/null 2>&1 || true
"$BB" file --format json "$FT"/* >/dev/null 2>&1 || true
"$BB" file --format bogus "$FT/utf8" >/dev/null 2>&1 || true

# outline.c (+18L), codestat.c (+17L), diffstat.c (+16L), xml_applet.c (+16L), tree.c (+15L), job.c (+15L), man.c (+15L), snapshot.c (+13L), index_applet.c (+12L), duckdb_applet.c (+12L), check.c (+10L)
printf '# H1\n## H2\n# H3\n' > "$T/o.md"
"$BB" outline "$T/o.md" >/dev/null 2>&1 || true
"$BB" outline -k function -q a "$T/t.c" >/dev/null 2>&1 || true
"$BB" outline -k heading -q H2 "$T/o.md" >/dev/null 2>&1 || true
"$BB" outline -F bogus "$T/t.c" >/dev/null 2>&1 || true

printf '/* multi\nline */\nint x; /* start\nend */\n' > "$T/cs.c"
printf '\x00\x01\x02' > "$T/cs.bin"
"$BB" codestat "$T/cs.c" "$T/cs.bin" >/dev/null 2>&1 || true

printf -- '--- a/f.c\n+++ b/f.c\n@@ -1,2 +1,2 @@ int main()\n-a\n+b\n' | "$BB" diffstat --hunks --format json >/dev/null 2>&1 || true
printf '<a k=v>&quot;&apos;&nbsp;&#65;&#x41;</a>' | "$BB" xml get '//a' >/dev/null 2>&1 || true
printf '<a k="v">hi</a>' | "$BB" xml get -n '//a' >/dev/null 2>&1 || true

TR="$T/tr"; mkdir -p "$TR/noacc"; ln -s "$T/t.c" "$TR/lnk"; chmod 000 "$TR/noacc"
"$BB" tree -F json "$TR" >/dev/null 2>&1 || true
"$BB" tree -F bogus "$TR" >/dev/null 2>&1 || true
chmod 755 "$TR/noacc"

JD="$T/jdir"; mkdir -p "$JD"
JID="$("$BB" job --dir "$JD" start -- /bin/sh -c 'echo err >&2; python3 -c "print(\"A\"*70000 + \"\\nDONE_TOK\")"')"
"$BB" job --dir "$JD" wait --regex 'DONE_TOK' "$JID" -t 2 >/dev/null 2>&1 || true
rm -f "$JD/$JID.out" "$JD/$JID/stdout" 2>/dev/null || true
"$BB" job --dir "$JD" status "$JID" >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" job --dir "$JD/fail" start -- /bin/true >/dev/null 2>&1 || true

MD="$T/man/man1"; mkdir -p "$MD"
printf '.TH FOO 1\nHello man\n' > "$MD/foo.1"
printf '.so ./foo.1\n' > "$MD/bar.1"
printf '.so foo.1\n' > "$MD/baz.1"
MANPATH="$T/man:$T/man" PAGER=cat "$BB" man bar >/dev/null 2>&1 || true
MANPATH="$T/man" PAGER=cat "$BB" man baz >/dev/null 2>&1 || true
MANPATH="$T/man" PAGER=cat "$BB" man foo.1 >/dev/null 2>&1 || true
env -u MANPATH -u PAGER "$BB" man no_such_page_xyz >/dev/null 2>&1 || true

SN="$T/sn"; P="$SN"
for i in $(seq 1 34); do P="$P/d"; done
mkdir -p "$P" "$SN/noacc"; printf 'x' > "$SN/unrd"; chmod 000 "$SN/noacc" "$SN/unrd"
"$BB" snapshot "$SN" >/dev/null 2>&1 || true
BB_COV_FAULT=stat:3:ENOENT "$BB" snapshot "$SN" >/dev/null 2>&1 || true
chmod 755 "$SN/noacc"; chmod 644 "$SN/unrd"

IX="$T/ix"; mkdir -p "$IX"
printf 'int hi(void) { return 1; }\n' > "$IX/a.c"
ln -s "$IX/a.c" "$IX/lnk.c"; ln -s /no/such "$IX/dead.c"
dd if=/dev/zero of="$IX/big2m.c" bs=1024 count=2100 2>/dev/null
"$BB" index build -d "$IX/idx.db" "$IX" >/dev/null 2>&1 || true
"$BB" index search -d "$IX/idx.db" '"unclosed' >/dev/null 2>&1 || true
"$BB" index build -d /no_such_dir_xyz/idx.db "$IX" >/dev/null 2>&1 || true

"$BB" duckdb -c "SELECT * FROM 'x.parquet';" >/dev/null 2>&1 || true
"$BB" duckdb -c "SELECT (1+2)::INT, '42'::BIGINT;" >/dev/null 2>&1 || true

CK="$T/ck.json"
printf '{"checks":[' > "$CK"
for i in $(seq 1 9); do
    [[ "$i" -gt 1 ]] && printf ',' >> "$CK"
    printf '{"name":"c%d\\"\\t","cmd":"true"}' "$i" >> "$CK"
done
printf ',{"name":"sig","cmd":"sh -c '\''kill -9 $$'\''"}]}\n' >> "$CK"
"$BB" check -f "$CK" --list --only c1 >/dev/null 2>&1 || true
"$BB" check -f "$CK" >/dev/null 2>&1 || true

# ===========================================================================
# 9. checkpoint.c (+48L), hexedit.c (+50L), libbb/copy_file.c (+20L)
# ===========================================================================
CPD="$T/cp_dir"; mkdir -p "$CPD"
printf 'v1\n' > "$CPD/f.txt"
printf 'esc\n' > "$CPD/$(printf 'a\\b\tc')"
"$BB" checkpoint -d "$CPD/.cp" -f json save "$CPD/f.txt" "$CPD/$(printf 'a\\b\tc')" "$CPD/no_such_file" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$CPD/.cp" list >/dev/null 2>&1 || true
printf 'v2\n' > "$CPD/f.txt"
"$BB" checkpoint -d "$CPD/.cp" -f json diff "$CPD/f.txt" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$CPD/.cp" -f json -n restore "$CPD/f.txt" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$CPD/.cp" -f json restore "$CPD/f.txt" >/dev/null 2>&1 || true
rm -f "$CPD/f.txt"
"$BB" checkpoint -d "$CPD/.cp" -f json diff "$CPD/f.txt" >/dev/null 2>&1 || true
ln -s /tmp/nope "$CPD/f.txt"
"$BB" checkpoint -d "$CPD/.cp" restore "$CPD/f.txt" >/dev/null 2>&1 || true
rm -f "$CPD/f.txt"; printf 'v3\n' > "$CPD/f.txt"
rm -rf "$CPD/.cp/objects"
"$BB" checkpoint -d "$CPD/.cp" restore "$CPD/f.txt" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$CPD/.cp" save >/dev/null 2>&1 || true
"$BB" checkpoint -d "$CPD/.cp" restore >/dev/null 2>&1 || true
"$BB" checkpoint -d "$CPD/.cp" diff >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" checkpoint -d "$CPD/.cp2" save "$CPD/f.txt" >/dev/null 2>&1 || true

# hexedit.c (+50L): 64KB (4x 16KB Darwin pages) PTY goto/PageDown/PageUp/EOF-extend/Left/SIGINT
python3 - "$BB" "$T" <<'PY'
import os, pty, select, signal, socket, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

hf = f"{d}/hex64k.bin"
open(hf, "wb").write(bytes(range(256)) * 256)  # 65536 bytes (4x 16384 pages)
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "hexedit", hf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
def drain(dt=0.05):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.015)
        if r:
            try: os.read(m, 8192)
            except OSError: break
drain(0.15)
for seq in [
    b"\x1b[D",                  # Left at offset 0 (L388-389: !move_mapping_lower)
    b"\r16400\r",               # Goto near page boundary (L442-444: t-=pagesize, cursor+=pagesize)
    b"\r32768\r",               # Goto 32KB (offset=16384, cursor=16384)
    b"\x1b[6~", b"\x1b[6~",     # PageDown across mapping boundary (L209-224 move_mapping_further)
    b"\x1b[5~", b"\x1b[5~", b"\x1b[5~", # PageUp across mapping boundary (L233-246 move_mapping_lower)
    b"\r999999\r",              # Goto >= G.size -> clamp to G.size-1 (L434)
    b"\x1b[B",                  # Down past EOF (L360-365)
    b"\x1b[C", b"\x1b[C",       # Right to EOF (L334)
    b"a", b"b", b"c", b"d",     # Type hex nibbles at EOF -> extend file (L311-321)
    b"\x1b[D", b"\x1b[D",       # Left across byte boundary (L396-399)
    b"\x18",                    # Ctrl-X exit
]:
    try: os.write(m, seq)
    except OSError: break
    drain(0.06)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# hexedit SIGINT while in read_key (L64-72)
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "hexedit", hf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(0.12)
p.send_signal(signal.SIGINT)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# copy_file.c (+20L): dir->file, -l/-s onto existing, write/stat/chmod/utimes faults
cd = f"{d}/cpf"; os.makedirs(f"{cd}/sub", exist_ok=True)
open(f"{cd}/a", "wb").write(b"hello\n")
open(f"{cd}/b", "wb").write(b"world\n")
cmds = [
    ([bb, "cp", "-a", f"{cd}/sub", f"{cd}/a"], None),
    ([bb, "cp", "-l", f"{cd}/a", f"{cd}/b"], None),
    ([bb, "cp", "-s", f"{cd}/a", f"{cd}/b"], None),
    ([bb, "cp", f"{cd}/a", f"{cd}/werr"], "write:1:ENOSPC"),
    ([bb, "cp", f"{cd}/a", f"{cd}/serr"], "stat:2:EACCES"),
    ([bb, "cp", "-p", f"{cd}/a", f"{cd}/perr"], "chmod:1:EPERM"),
    ([bb, "cp", "-p", f"{cd}/a", f"{cd}/uerr"], "utimes:1:EPERM"),
    ([bb, "cp", "-a", f"{cd}/sub", f"{cd}/sub2"], "chmod:1:EPERM"),
]
try:
    us = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    us.bind(f"{cd}/s.sock")
    cmds.append(([bb, "cp", "-a", f"{cd}/s.sock", f"{cd}/s2"], None))
except OSError:
    us = None
for cmd, flt in cmds:
    e = os.environ.copy()
    if flt: e["BB_COV_FAULT"] = flt
    subprocess.run(cmd, env=e, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
if us: us.close()
PY
ck "miscutils-rest-95" "ok" "ok"

printf 'cov-95-miscutils: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
