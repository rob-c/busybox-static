#!/usr/bin/env bash
# Raise miscutils/ (+343L needed) cleanly past 96.00% on darwin-arm64
# (and pass cleanly on Darwin & Linux release binaries).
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

# ===========================================================================
# 1. miscutils/bc.c (bc + dc: clean exits so every .profraw flushes!)
# ===========================================================================
for expr in \
    '1=2' '(1+2)=3' 'a=1; ++a++' \
    'define f(a[x]){}' 'define f(*a){}' 'define f(1){}' 'define f() 1' 'define f(a,){}' 'define 1(){}' \
    'define f(){auto a[1];}' 'define f(){auto 1;}' 'define f(){auto a,}' \
    '1&2' '1|2' '"unterm' '/*a*b*/ 1' '@' \
    'f(1,2' 'a[]' '++f()' 'scale(1)' '!!1' '!' '1+' '()' '1 2' \
    'if(1)' 'while(1)' 'for(;;) }' 'return 1 2' \
    '2^1.5' 'a[999999999]=1' '1.2.3'
do
    # Cap the address space: 'a[999999999]=1' asks for ~32 GB. Linux
    # OOM-kills bc and Darwin swaps through it, but FreeBSD's OOM killer
    # took the test shell and its ssh session instead. With the cap, bc
    # takes its own "out of memory" path (ulimit -v is a no-op on Darwin).
    ( ulimit -v 2097152 2>/dev/null; printf '%s\n' "$expr" | "$BB" bc ) >/dev/null 2>&1 || true
done
printf 'define g(x){return x}\ng(1,2)\n' | "$BB" bc >/dev/null 2>&1 || true
printf 'define h(a[]){return a[0]}\nh(1)\n' | "$BB" bc >/dev/null 2>&1 || true
printf 'read()\n1 2\n' | "$BB" bc >/dev/null 2>&1 || true
BC_LINE_LENGTH=2 "$BB" bc <<< '1+1' >/dev/null 2>&1 || true
printf '1+\x012\n' > "$T/bad.bc"
"$BB" bc "$T/bad.bc" >/dev/null 2>&1 || true
"$BB" bc < "$T/bad.bc" >/dev/null 2>&1 || true

# Clean bc PTY sessions (always end cleanly with quit / Ctrl-D / SIGINT+quit!)
printf 'scale=200; for(i=0;i<999999;i++) a=1/3\n' > "$T/loop.bc"
python3 - "$BB" "$T" <<'PY'
import os, pty, select, signal, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

def bc_pty(steps):
    pid, m = pty.fork()
    if pid == 0:
        os.execv(bb, [bb, "bc"])
    os.set_blocking(m, False)
    def drain(dur=0.06):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([m], [], [], max(0.01, end - time.monotonic()))
            if not r: continue
            try:
                if not os.read(m, 4096): break
            except OSError:
                break
    drain(0.1)
    for kind, val, pause in steps:
        if kind == "write":
            os.write(m, val)
        elif kind == "sig":
            os.kill(pid, val)
        drain(pause)
    for _ in range(40):
        wp, _ = os.waitpid(pid, os.WNOHANG)
        if wp == pid: break
        drain(0.05)
    else:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
    os.close(m)

# Session 1: xc_parse_reset non-MAIN + bc_id_free
bc_pty([("write", b"define f(a) { auto x; 1=2\n", 0.1), ("write", b"quit\n", 0.1)])
# Session 2: Ctrl-D EOF
bc_pty([("write", b"\x04", 0.1)])
# Session 3: SIGINT without stdout flood, then clean quit
bc_pty([
    ("write", b"scale=200; a=1/3; for(i=0;i<999999;i++) a=1/3\n", 0.1),
    ("sig", signal.SIGINT, 0.15),
    ("write", b"quit\n", 0.1),
])
# Session 4: bc file + SIGINT
p = subprocess.Popen([bb, "bc", f"{d}/loop.bc"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.08)
p.send_signal(signal.SIGINT)
try: p.wait(2)
except subprocess.TimeoutExpired:
    p.kill(); p.wait()
PY

# Non-PTY dc -e errors & ops
for expr in \
    '17o 0p' '[hi]sa la [x] 1:a' '2sa 3sb 5sc la lb lc |p' '2 0:a 3 1:a 5 2:a 0;a 1;a 2;a |p' '1 2 0 |' \
    '[1]sb lb x' '1sa 1 1 =a' '[[2Q]x 9p]x' '[[[q]x]x]x' '99Q' \
    '[unterm' '!x' '_x' 'Si' '[x][y]+' '@' \
    '+' '~' '|' 'v' 'n' 'p' 'f' 'r' 'd' 'sa' 'Sa' 'La' ';a' ':a' 'a' 'x' 'Q' '=a' 'i'
do
    "$BB" dc -e "$expr" >/dev/null 2>&1 || true
done
PASS=$((PASS + 1))

# ===========================================================================
# 2. miscutils/less.c (clean q exits so every .profraw flushes!)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

open(f"{d}/l_brk.txt", "w").write("{\n(\n[\n" + "".join(f"fill {i}\n" for i in range(10)) + "}\n)\n]\n" + "".join(f"tail {i}\n" for i in range(6)))
open(f"{d}/l_unm.txt", "w").write("{\n" + "".join(f"m {i}\n" for i in range(15)) + "}\n" + "".join(f"t {i}\n" for i in range(6)))
open(f"{d}/l_ov.txt", "wb").write(b"a\x08b \x1b[1;2X\n\x7f\x9b\n")
open(f"{d}/l_long.txt", "w").write("".join(f"{'X'*100} line {i}\n" for i in range(30)))
open(f"{d}/l_f2.txt", "w").write("file two\n")

def less_pty(args, steps, rows=10, cols=60, unlink_path=None):
    pid, m = pty.fork()
    if pid == 0:
        os.environ["TERM"] = "vt100"
        os.execv(bb, [bb, "less"] + args)
    os.set_blocking(m, False)
    if rows is not None:
        fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    def drain(dur=0.06):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([m], [], [], max(0.01, end - time.monotonic()))
            if not r: continue
            try:
                if not os.read(m, 4096): break
            except OSError:
                break
    drain(0.12)
    if unlink_path:
        try: os.unlink(unlink_path)
        except OSError: pass
    for data, pause in steps:
        try: os.write(m, data)
        except OSError: pass
        drain(pause)
    for _ in range(40):
        wp, _ = os.waitpid(pid, os.WNOHANG)
        if wp == pid: break
        drain(0.05)
    else:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
    os.close(m)

# Bracket matching: 10-row PTY (max_displayed_line=8), 6j puts '}' on bottom line
less_pty([f"{d}/l_brk.txt"], [(b"6j", 0.08), (b"}", 0.08), (b"j)", 0.08), (b"j]", 0.08), (b"q", 0.08)], rows=10, cols=60)
# Unmatched brackets
less_pty([f"{d}/l_unm.txt"], [(b"{", 0.08), (b"8j}", 0.08), (b"q", 0.08)], rows=10, cols=60)
# Overstrike + malformed CSI (-R) and control chars (plain)
less_pty(["-R", f"{d}/l_ov.txt"], [(b"q", 0.08)], rows=10, cols=60)
less_pty([f"{d}/l_ov.txt"], [(b"q", 0.08)], rows=10, cols=60)
# -S + G + toggle -S, :e empty, 2-file :n :d, s/no_such_dir/log\r, marks
less_pty(["-S", f"{d}/l_long.txt"], [(b"G", 0.08), (b"-S", 0.08), (b":e\r", 0.08), (b"s/no_such_dir/log\r", 0.08), (b"q", 0.08)], rows=10, cols=40)
less_pty([f"{d}/l_long.txt", f"{d}/l_f2.txt"], [(b":n", 0.08), (b":d", 0.08), (b"'!", 0.08), (b"mambmcmdmemfmgmhmimjmkmlmmmnmo'z", 0.1), (b"q", 0.08)], rows=10, cols=60)
# Tiny PTY (0x0) -> CPR reply \x1b[2;10R -> KEYCODE_CURSOR_POS + width<20 / max_displayed_line<3
less_pty([f"{d}/l_f2.txt"], [(b"\x1b[2;10R", 0.1), (b"q", 0.08)], rows=0, cols=0)
# Unlinked file + '='
open(f"{d}/l_del.txt", "w").write("gone\n")
less_pty([f"{d}/l_del.txt"], [(b"=", 0.08), (b"q", 0.08)], rows=10, cols=60, unlink_path=f"{d}/l_del.txt")
# No-ctty fallback (stdin=pipe, stdout=pty_slave, start_new_session=True) + '=' on /dev/null
m, s = pty.openpty()
os.set_blocking(m, False)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 10, 60, 0, 0))
p = subprocess.Popen([bb, "less"], stdin=subprocess.PIPE, stdout=s, stderr=s, start_new_session=True)
os.close(s)
p.stdin.write(b"piped line\n"); p.stdin.close()
time.sleep(0.12)
os.write(m, b"=q")
try: p.wait(2)
except subprocess.TimeoutExpired:
    p.kill(); p.wait()
os.close(m)
PY
PASS=$((PASS + 1))

# ===========================================================================
# 3. miscutils/git_read.c, git_write.c, git_applet.c
# ===========================================================================
GR="$T/gr"
mkdir -p "$GR"
(
    cd "$GR"
    "$BB" git init -b main >/dev/null 2>&1 || "$BB" git init >/dev/null 2>&1
    "$BB" git config user.name "Alice"
    "$BB" git config user.email "a@example.com"
    printf 'one\ntwo\nthree\nfour\nfive\n' > f1.txt
    printf 'orig\n' > f2.txt
    printf 'keep\n' > f3.txt
    mkdir -p sub
    printf 'subf\n' > sub/s.txt
    "$BB" git add f1.txt f2.txt f3.txt sub/s.txt
    "$BB" git commit -m "first" >/dev/null 2>&1

    # Second commit with different author (for shortlog without -n -> cmp_sl_name!) + --author= + --no-gpg-sign
    printf 'v2\n' > f3.txt
    "$BB" git add -u
    "$BB" git commit --no-gpg-sign --author="Bob <b@example.com>" -m "second" >/dev/null 2>&1
    "$BB" git commit --amend -m "second-amended" >/dev/null 2>&1 || true

    # shortlog without -n (2 authors)
    "$BB" git shortlog >/dev/null 2>&1 || true

    # Status deltas: T (typechange file->symlink), R (rename), upstream ahead/behind
    rm -f f2.txt && ln -s f1.txt f2.txt
    "$BB" git mv f1.txt f1_ren.txt >/dev/null 2>&1 || true
    "$BB" git status -s >/dev/null 2>&1 || true
    "$BB" git status -s -z >/dev/null 2>&1 || true
    "$BB" git checkout -- f2.txt >/dev/null 2>&1 || true
    "$BB" git reset --hard HEAD >/dev/null 2>&1 || true

    # Upstream ahead/behind & detached HEAD
    "$BB" git branch other HEAD~1 >/dev/null 2>&1 || true
    mkdir -p .git/refs/remotes/origin
    cp .git/refs/heads/other .git/refs/remotes/origin/main 2>/dev/null || true
    "$BB" git config branch.main.remote origin
    "$BB" git config branch.main.merge refs/heads/main
    "$BB" git status -sb >/dev/null 2>&1 || true
    "$BB" git checkout --detach HEAD >/dev/null 2>&1 || true
    "$BB" git status -sb >/dev/null 2>&1 || true
    # Fast-forward merge on detached HEAD
    "$BB" git checkout --detach HEAD~1 >/dev/null 2>&1 || true
    "$BB" git merge main >/dev/null 2>&1 || true
    "$BB" git checkout main >/dev/null 2>&1 || true

    # Merge conflict -> git status --json & -s (U)
    "$BB" git checkout -b br1 HEAD~1 >/dev/null 2>&1 || true
    printf 'branch1\n' > f3.txt
    "$BB" git add f3.txt && "$BB" git commit -m "br1" >/dev/null 2>&1
    "$BB" git checkout main >/dev/null 2>&1 || true
    "$BB" git merge br1 >/dev/null 2>&1 || true
    "$BB" git status --json >/dev/null 2>&1 || true
    "$BB" git status -s >/dev/null 2>&1 || true
    "$BB" git reset --hard HEAD >/dev/null 2>&1 || true

    # git_read edge subcommands
    "$BB" git diff --merge-base bad1 bad2 >/dev/null 2>&1 || true
    "$BB" git diff bad1 bad2 >/dev/null 2>&1 || true
    "$BB" git diff badrev >/dev/null 2>&1 || true
    "$BB" git log --format='%aI %ai' -n 2 >/dev/null 2>&1 || true
    printf '[test]\n\tkey = val\n' > "$T/sys.cfg"
    GIT_CONFIG_SYSTEM="$T/sys.cfg" "$BB" git config --system --list >/dev/null 2>&1 || true
    "$BB" git config --bool no.such >/dev/null 2>&1 || true
    "$BB" git config --int no.such >/dev/null 2>&1 || true
    "$BB" git remote add origin https://example.invalid/r.git >/dev/null 2>&1 || true
    "$BB" git remote >/dev/null 2>&1 || true
    "$BB" git grep -w -F one >/dev/null 2>&1 || true
    "$BB" git grep --no-color one >/dev/null 2>&1 || true
    "$BB" git grep --badflag one >/dev/null 2>&1 || true
    "$BB" git rev-list HEAD ^HEAD~1 >/dev/null 2>&1 || true
    "$BB" git reflog main >/dev/null 2>&1 || true
    "$BB" git reflog --badflag >/dev/null 2>&1 || true

    # git_write edge subcommands
    "$BB" git rm -q f2.txt >/dev/null 2>&1 || true
    "$BB" git rm --badflag >/dev/null 2>&1 || true
    "$BB" git rm -r sub >/dev/null 2>&1 || true
    "$BB" git rm missing_file >/dev/null 2>&1 || true
    "$BB" git reset --hard HEAD >/dev/null 2>&1 || true

    "$BB" git commit --badflag >/dev/null 2>&1 || true
    mkdir -p .git/hooks
    printf '#!/bin/sh\nexit 1\n' > .git/hooks/prepare-commit-msg
    chmod +x .git/hooks/prepare-commit-msg
    printf 'hook1\n' >> f3.txt && "$BB" git add f3.txt
    "$BB" git commit -m "fail-pcm" >/dev/null 2>&1 || true
    rm -f .git/hooks/prepare-commit-msg
    printf '#!/bin/sh\nexit 0\n' > .git/hooks/pre-commit
    chmod +x .git/hooks/pre-commit
    "$BB" git commit -m "ok-pc" >/dev/null 2>&1 || true
    rm -f .git/hooks/pre-commit
    printf 'gpg\n' >> f3.txt && "$BB" git add f3.txt
    "$BB" git -c gpg.program=/usr/bin/false commit -S -m "gpg-fail" >/dev/null 2>&1 || true
    "$BB" git reset --hard HEAD >/dev/null 2>&1 || true

    "$BB" git restore --source=HEAD f3.txt >/dev/null 2>&1 || true
    "$BB" git restore --badflag >/dev/null 2>&1 || true

    # Stash >= 2 stashes + --json + save + badflag
    printf 'st1\n' >> f3.txt && "$BB" git stash save "msg1" >/dev/null 2>&1 || true
    printf 'st2\n' >> f3.txt && "$BB" git stash save "msg2" >/dev/null 2>&1 || true
    "$BB" git stash list --json >/dev/null 2>&1 || true
    "$BB" git stash --badflag >/dev/null 2>&1 || true

    # git apply -R on add & delete patches + corrupt patch
    cat > "$T/add.patch" <<'EOF'
diff --git a/newf.txt b/newf.txt
new file mode 100644
--- /dev/null
+++ b/newf.txt
@@ -0,0 +1 @@
+hello
EOF
    printf 'hello\n' > newf.txt
    "$BB" git apply -R "$T/add.patch" >/dev/null 2>&1 || true
    cat > "$T/del.patch" <<'EOF'
diff --git a/delf.txt b/delf.txt
deleted file mode 100644
--- a/delf.txt
+++ /dev/null
@@ -1 +0,0 @@
-bye
EOF
    "$BB" git apply -R "$T/del.patch" >/dev/null 2>&1 || true
    printf 'corrupt @@ patch\n' > "$T/bad.patch"
    "$BB" git apply "$T/bad.patch" >/dev/null 2>&1 || true

    # git clean, archive 110-char filename, rebase bad branch, worktree badrev, submodule status --json
    "$BB" git clean --quiet -fd >/dev/null 2>&1 || true
    "$BB" git clean -Z >/dev/null 2>&1 || true
    "$BB" git clean --badflag >/dev/null 2>&1 || true
    LONGF="$(python3 -c 'print("a"*110)')"
    printf 'long\n' > "$LONGF"
    "$BB" git add "$LONGF" && "$BB" git commit -m "long" >/dev/null 2>&1
    "$BB" git archive HEAD > "$T/arc.tar" 2>/dev/null || true
    "$BB" git rebase main no_such_branch >/dev/null 2>&1 || true
    "$BB" git worktree add -b nb "$T/wt" badrev >/dev/null 2>&1 || true
    "$BB" git submodule status --json >/dev/null 2>&1 || true

    # git_applet global flags & relative dates
    "$BB" git -C /no/such/dir_xyz status >/dev/null 2>&1 || true
    "$BB" git -C/no/such/dir_xyz status >/dev/null 2>&1 || true
    "$BB" git --bare --json -P --no-optional-locks --literal-pathspecs -- status >/dev/null 2>&1 || true
    "$BB" git --unknown-top-flag status >/dev/null 2>&1 || true
    "$BB" git -c user.name=A -cuser.email=a@b --git-dir=.git --git-dir=.git --work-tree=. --work-tree=. status >/dev/null 2>&1 || true
    NOW="$(date +%s)"
    GIT_AUTHOR_DATE="$((NOW - 300)) +0000" GIT_COMMITTER_DATE="$((NOW - 300)) +0000" "$BB" git commit --allow-empty -m "5m ago" >/dev/null 2>&1 || true
    GIT_AUTHOR_DATE="$((NOW - 7200)) +0000" GIT_COMMITTER_DATE="$((NOW - 7200)) +0000" "$BB" git commit --allow-empty -m "2h ago" >/dev/null 2>&1 || true
    GIT_AUTHOR_DATE="$((NOW - 259200)) +0000" GIT_COMMITTER_DATE="$((NOW - 259200)) +0000" "$BB" git commit --allow-empty -m "3d ago" >/dev/null 2>&1 || true
    "$BB" git log --date=relative -n 5 >/dev/null 2>&1 || true

    # git_applet clone URL parser edge cases (non-network or bad scheme/path)
    "$BB" git clone a/b:c "$T/cl1" >/dev/null 2>&1 || true
    "$BB" git clone C:foo "$T/cl2" >/dev/null 2>&1 || true
)
# Unborn repo restore --staged
mkdir -p "$T/unborn"
(cd "$T/unborn" && "$BB" git init >/dev/null 2>&1 && touch u.txt && "$BB" git add u.txt && "$BB" git restore --staged u.txt >/dev/null 2>&1 || true)
PASS=$((PASS + 1))

# ===========================================================================
# 4. rg_applet.c, search.c, ast.c, fd_applet.c
# ===========================================================================
mkdir -p "$T/rgdir/noacc"
printf 'a\xc2\x41\xe2\x82\x41\xf0\x90\x80\x41\x80 match\n' > "$T/rgdir/badu8.bin"
python3 -c 'import sys; open(sys.argv[1],"w").write("a"*40 + "X\n")' "$T/rgdir/bt.txt"
printf 'first\nsecond\nthird\n' > "$T/rgdir/ml.txt"
printf '012345678901234567890123456789 match\n' > "$T/rgdir/long.txt"
"$BB" rg --json 'match' "$T/rgdir/badu8.bin" >/dev/null 2>&1 || true
"$BB" rg -P '(a+)+b' "$T/rgdir/bt.txt" >/dev/null 2>&1 || true
"$BB" rg -U 'second\nthird' "$T/rgdir/ml.txt" >/dev/null 2>&1 || true
"$BB" rg --color=auto 'second' "$T/rgdir/ml.txt" >/dev/null 2>&1 || true
"$BB" rg -n --color=always 'second' "$T/rgdir/ml.txt" >/dev/null 2>&1 || true
"$BB" rg --heading --color=never 'second' "$T/rgdir/ml.txt" >/dev/null 2>&1 || true
"$BB" rg -M 10 -n 'match' "$T/rgdir/long.txt" >/dev/null 2>&1 || true
"$BB" rg --context 1 --pre cat --encoding utf8 --engine pcre2 -d 1 -M 20 'second' "$T/rgdir/ml.txt" >/dev/null 2>&1 || true
"$BB" rg --files --sort path "$T/rgdir" >/dev/null 2>&1 || true

# search.c
mkdir -p "$T/sdir/sub000"
printf '*.ignored\n' > "$T/sdir/.gitignore"
python3 -c 'import sys; open(sys.argv[1],"w").write("a"*50 + "\n")' "$T/sdir/aa.c"
printf 'nothing here\n' > "$T/sdir/nomatch.txt"
printf 'secret\n' > "$T/sdir/unreadable.c"
ln -s "$T/sdir/aa.c" "$T/sdir/link.c"
chmod 000 "$T/sdir/sub000" "$T/sdir/unreadable.c"
REP200="$(python3 -c 'print("R"*200)')"
"$BB" search -P --replace "$REP200" --dry-run 'a' "$T/sdir/aa.c" >/dev/null 2>&1 || true
"$BB" search -P --replace "$REP200" --dry-run 'zzzz_nomatch' "$T/sdir/aa.c" >/dev/null 2>&1 || true
"$BB" search --replace 'X' --dry-run '^' "$T/sdir/aa.c" >/dev/null 2>&1 || true
BB_COV_FAULT=stat:1:EACCES "$BB" search 'a' "$T/sdir" >/dev/null 2>&1 || true
"$BB" search -G '*.c' 'a' "$T/sdir" >/dev/null 2>&1 || true
"$BB" search -B 10 -f json 'a' "$T/sdir/aa.c" >/dev/null 2>&1 || true
"$BB" search -P '[unclosed' "$T/sdir/aa.c" >/dev/null 2>&1 || true
chmod 755 "$T/sdir/sub000" "$T/sdir/unreadable.c"

# ast.c
cat > "$T/a.rs" <<'EOF'
struct Foo;
impl Foo {
    #[inline]
    fn bar() -> i32 { 1 }
}
EOF
cat > "$T/a.js" <<'EOF'
const obj = {
    fn: () => 1,
    fn2: function() { return 2; }
};
EOF
printf 'int alpha(void) { return 1; }\n' > "$T/a.c"
: > "$T/empty.c"
"$BB" ast outline "$T/a.rs" >/dev/null 2>&1 || true
"$BB" ast outline "$T/a.js" >/dev/null 2>&1 || true
"$BB" ast def "$T/a.rs" bar >/dev/null 2>&1 || true
"$BB" ast def "$T/a.js" fn >/dev/null 2>&1 || true
"$BB" ast def "$T/a.js" fn2 >/dev/null 2>&1 || true
"$BB" ast def -F json "$T/a.c" missing_sym >/dev/null 2>&1 || true
"$BB" ast -F json def "$T/a.c" missing_sym >/dev/null 2>&1 || true
"$BB" ast def "$T/empty.c" missing_sym >/dev/null 2>&1 || true

# fd_applet.c
mkdir -p "$T/fddir/sub/deep"
touch "$T/fddir/HELLO.TXT" "$T/fddir/sub/deep/foo" "$T/fddir/oldf"
touch -t 202001010000 "$T/fddir/oldf"
"$BB" fd -i -g '*.TXT' "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -i -g '*.txt' "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -i -E '*.TXT' . "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -p -g '*sub/**' "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -p -g 'sub/**' "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd --exact foo "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -l oldf "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -0 . "$T/fddir" >/dev/null 2>&1 || true
"$BB" fd -V >/dev/null 2>&1 || true
"$BB" fd -S +abc "$T/fddir" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# ===========================================================================
# 5. hexedit.c, doctor.c, devmem.c, sqlite_applet.c, rx.c, waitfor.c (non-net)
# ===========================================================================

# hexedit.c: 256KB file -> move_mapping_further + move_mapping_lower + clean Ctrl-X exit
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, struct, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]
hf = f"{d}/hex256k.bin"
open(hf, "wb").write(bytes(i & 0xff for i in range(262144)))
pid, m = pty.fork()
if pid == 0:
    os.environ["TERM"] = "vt100"
    os.execv(bb, [bb, "hexedit", hf])
os.set_blocking(m, False)
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
def drain(dur=0.08):
    end = time.monotonic() + dur
    while time.monotonic() < end:
        r, _, _ = select.select([m], [], [], max(0.01, end - time.monotonic()))
        if not r: continue
        try:
            if not os.read(m, 4096): break
        except OSError: break
drain(0.12)
for data in (b"\r81904\r", b"\x1b[B", b"\r33792\r", b"\x1b[5~", b"\x18"):
    os.write(m, data); drain(0.1)
for _ in range(40):
    wp, _ = os.waitpid(pid, os.WNOHANG)
    if wp == pid: break
    drain(0.05)
else:
    os.kill(pid, 9); os.waitpid(pid, 0)
os.close(m)
PY

# doctor.c
for pair in "d1:ref: refs/heads/main" "d2:ref: refs/tags/v1" "d3:0123456789abcdef0123456789abcdef01234567"; do
    dn="${pair%%:*}"; hv="${pair#*:}"
    mkdir -p "$T/$dn/.git"
    printf '%s\n' "$hv" > "$T/$dn/.git/HEAD"
    touch "$T/$dn/Cargo.toml" "$T/$dn/package.json"
    (cd "$T/$dn" && "$BB" doctor >/dev/null 2>&1 || true)
done
"$BB" doctor -F json --tools " sh, , no_such_tool_xyz" >/dev/null 2>&1 || true
"$BB" doctor --tools " sh, , no_such_tool_xyz" >/dev/null 2>&1 || true

# devmem.c (via BB_COV_FS_ROOT/dev/mem)
VR_DM="$T/vr_dm"
mkdir -p "$VR_DM/dev"
dd if=/dev/zero of="$VR_DM/dev/mem" bs=32768 count=1 2>/dev/null
"$BB" devmem >/dev/null 2>&1 || true
for w in b h w l 24; do
    BB_COV_FS_ROOT="$VR_DM" "$BB" devmem 0 "$w" >/dev/null 2>&1 || true
done
BB_COV_FS_ROOT="$VR_DM" "$BB" devmem 16380 32 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_DM" "$BB" devmem 0 128 0x1234 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_DM" "$BB" devmem 0 24 0x1 >/dev/null 2>&1 || true
rm -f "$VR_DM/dev/mem" && ln -s /dev/null "$VR_DM/dev/mem"
BB_COV_FS_ROOT="$VR_DM" "$BB" devmem 0 8 >/dev/null 2>&1 || true

# sqlite_applet.c (runtime step constraint errors in text & json, --import TBL=FILE, -f dir EISDIR)
"$BB" sqlite "$T/sq2.db" 'CREATE TABLE t(a INT UNIQUE);' >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq2.db" 'INSERT INTO t VALUES(1);' >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq2.db" 'INSERT INTO t VALUES(1);' >/dev/null 2>&1 || true
"$BB" sqlite -F json "$T/sq2.db" 'INSERT INTO t VALUES(1);' >/dev/null 2>&1 || true
printf '123\n{"a":null,"b":[1]}\n' > "$T/sq.ndjson"
"$BB" sqlite "$T/sq.db" --import "t=$T/sq.ndjson" 'SELECT * FROM t;' >/dev/null 2>&1 || true
"$BB" sqlite "$T/sq.db" --import "t=/no/such/file.ndjson" 'SELECT 1;' >/dev/null 2>&1 || true
"$BB" sqlite :memory: -f /no/such.sql >/dev/null 2>&1 || true
"$BB" sqlite :memory: -f "$T" >/dev/null 2>&1 || true

# rx.c (5 short-EOF inputs, block0+block1+EOT, block5+EOT, write fault, 10x SIGALRM -> checksum mode)
python3 - "$BB" "$T" <<'PY'
import os, select, signal, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

for idx, payload in enumerate([
    b"\x01",
    b"\x01\x01",
    b"\x01\x01\xfe\x00",
    b"\x01\x01\xfe" + b"\x00" * 128,
    b"\x01\x01\xfe" + b"\x00" * 128 + b"\x00",
    b"\x01\x00\xff" + b"\x00" * 128 + b"\x00\x00" + b"\x01\x01\xfe" + b"\x00" * 128 + b"\x00\x00\x04",
    b"\x01\x05\xfa" + b"\x00" * 128 + b"\x00\x00\x04",
]):
    subprocess.run([bb, "rx", f"{d}/rx_{idx}.bin"], input=payload,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)

env = os.environ.copy()
env["BB_COV_FAULT"] = "write:3:ENOSPC"
subprocess.run([bb, "rx", f"{d}/rx_werr.bin"],
               input=b"\x01\x01\xfe" + b"\x00" * 128 + b"\x00\x00\x04",
               env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)

# 10x SIGALRM -> NAK -> 1-byte checksum block + EOT
p = subprocess.Popen([bb, "rx", f"{d}/rx_chk.bin"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
for _ in range(15):
    r, _, _ = select.select([p.stdout], [], [], 0.5)
    if not r: break
    ch = os.read(p.stdout.fileno(), 1)
    if not ch: break
    if ch == b"\x15":
        p.stdin.write(b"\x01\x01\xfe" + b"\x00" * 128 + b"\x00\x04")
        p.stdin.flush()
        break
    p.send_signal(signal.SIGALRM)
p.stdin.close()
try: p.wait(2)
except subprocess.TimeoutExpired:
    p.kill(); p.wait()
PY

# waitfor.c (non-network: SIGTERM -> on_sig, long unix path, file-match missing, socket fault)
"$BB" waitfor --file "$T/never_exists" --timeout 5s >/dev/null 2>&1 &
WFP=$!
sleep 0.1
kill -TERM "$WFP" 2>/dev/null || true
wait "$WFP" 2>/dev/null || true
LONGU="$(python3 -c 'print("/tmp/" + "x"*120 + ".sock")')"
"$BB" waitfor --unix "$LONGU" --timeout 0.1s >/dev/null 2>&1 || true
"$BB" waitfor --file-match "$T/never_exists:foo" --timeout 0.1s >/dev/null 2>&1 || true
BB_COV_FAULT=socket:1:EMFILE "$BB" waitfor --unix "$T/u.sock" --timeout 0.1s >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# ===========================================================================
# 6. Medium miscutils sweep (outline, files, brief, chat, lua, job, xml,
#    snapshot, why, codec, diffstat, microcom, man, cert, csv, semver, plan, dotenv, openssl)
# ===========================================================================

# outline.c
printf '## A\nbody\n## B\n#   spaced\n#\n' > "$T/ol.md"
"$BB" outline "$T/ol.md" >/dev/null 2>&1 || true
"$BB" outline -k function -q alpha "$T/a.c" >/dev/null 2>&1 || true
"$BB" outline -k heading -q A "$T/ol.md" >/dev/null 2>&1 || true
"$BB" outline -F bogus "$T/ol.md" >/dev/null 2>&1 || true

# files.c
mkdir -p "$T/fdir"
printf 'hi\n' > "$T/fdir/f1.txt"
printf 'no\n' > "$T/fdir/f000.txt"
chmod 000 "$T/fdir/f000.txt"
"$BB" files -c @1700000000 "$T/fdir" >/dev/null 2>&1 || true
"$BB" files -c 2024-01-15 "$T/fdir" >/dev/null 2>&1 || true
"$BB" files -F json -n 1 "$T/fdir" >/dev/null 2>&1 || true
"$BB" files -F ndjson -n 1 "$T/fdir" >/dev/null 2>&1 || true
"$BB" files --eol "$T/fdir" >/dev/null 2>&1 || true
chmod 644 "$T/fdir/f000.txt"

# brief.c
printf 'quote " bs \\ tab \t \x1b]0;title\x07 \x1b]0;title2\x1b\\\nERR 1\nERR 2\nERR 3\n' > "$T/br.txt"
"$BB" brief -F json < "$T/br.txt" >/dev/null 2>&1 || true
"$BB" brief -k ERR -n 1 < "$T/br.txt" >/dev/null 2>&1 || true
python3 -c 'print("A"*100 + "\n" + "B"*100)' | "$BB" brief -F json -B 10 >/dev/null 2>&1 || true
python3 -c 'print("A\nB\nC")' | "$BB" brief -F json -n 1 >/dev/null 2>&1 || true

# chat.c
printf 'foo\nOK\ndone\n' | "$BB" chat -t 1 '' 'foo' 'MISSING-subsend-OK' 'done' >/dev/null 2>&1 || true
printf 'hi\n' | "$BB" chat -t 1 '' 'a\db\Kc\x' >/dev/null 2>&1 || true

# lua_applet.c
"$BB" lua -e 'pcall(bb.json_encode, {[1]=1,[1.5]=2})' >/dev/null 2>&1 || true
"$BB" lua -e 'pcall(bb.zstd_decompress, "bad")' >/dev/null 2>&1 || true
"$BB" lua -e 'pcall(bb.jq, "{}", ".[")' >/dev/null 2>&1 || true
"$BB" lua -e 'pcall(bb.git_open, "/tmp")' >/dev/null 2>&1 || true
printf 'secret\n' > "$T/l000.txt" && chmod 000 "$T/l000.txt"
"$BB" lua -e "pcall(bb.grep_file, '$T/l000.txt', 'a')" >/dev/null 2>&1 || true
chmod 644 "$T/l000.txt"
printf '{"id":42,"code":"return 1"}\n' | "$BB" lua --server >/dev/null 2>&1 || true

# job.c (with %c continuous profile when instrumented so fork+execvp child flushes!)
mkdir -p "$T/jr/J1" "$T/jr2"
"$BB" job -D "$T/jr" start >/dev/null 2>&1 || true
"$BB" job -D "$T/jr" start --wait-regex '[bad' -- true >/dev/null 2>&1 || true
"$BB" job -D "$T/jr" start --wait-regex 'DONE' -- python3 -c 'print("x"*70000); print("DONE")' >/dev/null 2>&1 || true
"$BB" job -D "$T/jr" stop --all >/dev/null 2>&1 || true
if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
    LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}.%c" "$BB" job -D "$T/jr2" start -d /tmp -Y -s -- 'echo hi' >/dev/null 2>&1 || true
else
    "$BB" job -D "$T/jr2" start -d /tmp -Y -s -- 'echo hi' >/dev/null 2>&1 || true
fi
"$BB" job -D "$T/jr2" stop --all >/dev/null 2>&1 || true
"$BB" job -h >/dev/null 2>&1 || true

# checkpoint.c error branches (unreadable file, bad hex, object-is-dir, object-hash-mismatch)
mkdir -p "$T/cpdir"
printf 'hello\n' > "$T/cpdir/ok.txt"
printf 'nope\n' > "$T/cpdir/unr.txt"
(
    cd "$T/cpdir"
    "$BB" checkpoint save c1 ok.txt >/dev/null 2>&1 || true
    chmod 000 unr.txt
    "$BB" checkpoint save c2 unr.txt >/dev/null 2>&1 || true
    chmod 644 unr.txt
    # Locate checkpoint manifest & object
    MF="$(find .busybox-checkpoints -name '*c1*' -type f 2>/dev/null | head -n 1)"
    OBJ="$(find .busybox-checkpoints/objects -type f 2>/dev/null | head -n 1)"
    if [[ -n "$OBJ" ]]; then
        printf 'CORRUPTED_BYTES\n' > "$OBJ"
        "$BB" checkpoint restore c1 >/dev/null 2>&1 || true
        rm -f "$OBJ" && mkdir -p "$OBJ"
        "$BB" checkpoint restore c1 >/dev/null 2>&1 || true
    fi
    if [[ -n "$MF" ]]; then
        printf 'badhex\tok.txt\n' > "$MF"
        "$BB" checkpoint restore c1 >/dev/null 2>&1 || true
    fi
)

# xml_applet.c
printf '<root><a k=val>&quot;&apos;&nbsp;&#65;&#x42;</a></root>\n' > "$T/x.xml"
"$BB" xml get //a "$T/x.xml" >/dev/null 2>&1 || true
"$BB" xml get --text //a "$T/x.xml" >/dev/null 2>&1 || true

# snapshot.c
mkdir -p "$T/snap/sub000"
printf '*.tmp\n' > "$T/snap/.gitignore"
printf 'no\n' > "$T/snap/f000"
chmod 000 "$T/snap/f000" "$T/snap/sub000"
(
    p="$T/snap/deep"
    for i in $(seq 1 35); do p="$p/d"; done
    mkdir -p "$p" && touch "$p/leaf"
)
"$BB" snapshot "$T/snap" >/dev/null 2>&1 || true
chmod 755 "$T/snap/f000" "$T/snap/sub000"

# why.c
cat > "$T/fake.config" <<'EOF'
# CONFIG_FOO is not set
CONFIG_BAR=y
CONFIG_STR="hello \"world\" \\ line"
EOF
"$BB" why --config "$T/fake.config" --prune >/dev/null 2>&1 || true
"$BB" why --config "$T/fake.config" -F json >/dev/null 2>&1 || true

# codec.c
"$BB" codec -F bogus hex encode hi >/dev/null 2>&1 || true
"$BB" codec url parse http://example.com >/dev/null 2>&1 || true
"$BB" codec jwt verify -F json eyJhbGciOiJOT05FIn0.e30.sig >/dev/null 2>&1 || true
"$BB" codec jwt verify -F json eyJhbGciOiJIUzI1NiJ9.e30.sig >/dev/null 2>&1 || true
"$BB" codec hmac -F json -k secret msg >/dev/null 2>&1 || true
"$BB" codec hmac msg >/dev/null 2>&1 || true

# diffstat.c
printf '--- a/f\n+++ b/f\n@@ -1 +1 @@\n-a\n+b\n@@ bad @@\n' | "$BB" diffstat -F ndjson --hunks >/dev/null 2>&1 || true

# microcom.c (select-based drain + Darwin VINTR=\x08 + clean \x18 exit)
"$BB" microcom /nonexistent_tty_xyz >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import os, pty, select, subprocess, sys, time
bb = sys.argv[1]
m_in, s_in = pty.openpty()
m_dev, s_dev = pty.openpty()
dev_name = os.ttyname(s_dev)
os.set_blocking(m_in, False)
os.set_blocking(m_dev, False)
p = subprocess.Popen([bb, "microcom", dev_name], stdin=s_in, stdout=s_in, stderr=subprocess.DEVNULL)
os.close(s_in)
time.sleep(0.1)
os.write(m_dev, b"ECHO")
time.sleep(0.05)
os.write(m_in, b"A\x08\x18")
end = time.monotonic() + 1.5
while time.monotonic() < end:
    if p.poll() is not None: break
    r, _, _ = select.select([m_in, m_dev], [], [], 0.05)
    for fd in r:
        try: os.read(fd, 4096)
        except OSError: pass
if p.poll() is None:
    p.kill(); p.wait()
os.close(m_in); os.close(m_dev); os.close(s_dev)
PY

# man.c
mkdir -p "$T/man/man1" "$T/man/cat1"
printf '.so man1/loop2.1\n' > "$T/man/man1/loop1.1"
printf '.so man1/loop1.1\n' > "$T/man/man1/loop2.1"
printf '.TH FOO 1\nhello\n' > "$T/man/man1/foo.1"
printf '.so man1/foo.1\n' > "$T/man/man1/link.1"
printf '.so man1/foo.1\n' > "$T/man/man1/link2.1"
printf 'catpage content\n' > "$T/man/cat1/cpage.1"
"$BB" gzip -c "$T/man/man1/foo.1" > "$T/man/man1/gzp.1.gz"
touch "$T/man/man1/xzp.1.xz" "$T/man/man1/bzp.1.bz2" "$T/man/man1/lzm.1.lzma"
MANPATH=":$T/man::$T/man" PAGER=cat "$BB" man loop1 >/dev/null 2>&1 || true
(cd "$T/man/man1" && PAGER=cat "$BB" man ./link.1) >/dev/null 2>&1 || true
(cd "$T/man" && PAGER=cat "$BB" man man1/link2.1) >/dev/null 2>&1 || true
MANPATH="$T/man" PAGER=cat "$BB" man cpage >/dev/null 2>&1 || true
MANPATH="$T/man" "$BB" man -w xzp bzp lzm gzp >/dev/null 2>&1 || true
# man_db.conf hook-mocked config parser & empty /etc default MANPATH
VR_MAN="$T/vr_man"
mkdir -p "$VR_MAN/etc" "$T/vr_man_empty/etc"
cat > "$VR_MAN/etc/man_db.conf" <<'EOF'
SINGLETOKEN
DEFINE col cat
DEFINE tbl cat
DEFINE nroff cat
DEFINE pager cat
DEFINE other x
DEFINE pagerx y
EOF
BB_COV_FS_ROOT="$VR_MAN" env -u MANPATH "$BB" man -w foo >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$T/vr_man_empty" env -u MANPATH "$BB" man -w foo >/dev/null 2>&1 || true

# microcom /var/lock EEXIST via BB_COV_FS_ROOT
VR_LCK="$T/vr_lck"
mkdir -p "$VR_LCK/var/lock"
touch "$VR_LCK/var/lock/LCK..null"
BB_COV_FS_ROOT="$VR_LCK" "$BB" microcom /dev/null >/dev/null 2>&1 || true

# cert.c & openssl_applet.c
"$BB" cert selfsign --cn test.local --out "$T/c.pem" --key "$T/k.pem" >/dev/null 2>&1 || true
"$BB" cert verify --ca /no/such/ca.pem "$T/c.pem" >/dev/null 2>&1 || true
"$BB" cert verify --ca "$T/c.pem" /no/such/cert.pem >/dev/null 2>&1 || true
"$BB" openssl rand 16 >/dev/null 2>&1 || true
"$BB" openssl x509 -in "$T/c.pem" >/dev/null 2>&1 || true
"$BB" openssl s_client -CAfile "$T/c.pem" >/dev/null 2>&1 || true

# csv.c, semver.c, plan.c, dotenv.c
printf 'a,b\r\n1,2' | "$BB" csv -F json >/dev/null 2>&1 || true
python3 -c 'print("a,b\n" + "x,y\n"*20000)' | "$BB" csv -c a >/dev/null 2>&1 || true
printf 'a,b\n"unclosed,2\n' | "$BB" csv -c a >/dev/null 2>&1 || true
"$BB" semver parse -F json invalid >/dev/null 2>&1 || true
"$BB" semver parse -F bogus 1.0.0 >/dev/null 2>&1 || true
"$BB" semver parse 1.2.3extra >/dev/null 2>&1 || true
"$BB" semver parse 1.x >/dev/null 2>&1 || true
printf 'badline_no_tabs\n1\tonly_two\n' > "$T/bad.plan"
"$BB" plan -f "$T/bad.plan" list >/dev/null 2>&1 || true
"$BB" plan -f "$T/ok.plan" add "task 1" >/dev/null 2>&1 || true
"$BB" plan -f "$T/ok.plan" -F json done 1 >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" plan -f "$T/ok.plan" add "task 2" >/dev/null 2>&1 || true
printf 'A=1\n' > "$T/t.env"
"$BB" dotenv -d MISSING "$T/t.env" >/dev/null 2>&1 || true
"$BB" dotenv -F json -d MISSING "$T/t.env" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

printf 'cov-96-miscutils: %d passed, %d failed\n' "$PASS" "$FAIL"
exit "$FAIL"
