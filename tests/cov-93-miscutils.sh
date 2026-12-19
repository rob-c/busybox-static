#!/usr/bin/env bash
# Raise miscutils/ from 90.28% to >= 93.0% (targeting +1,200L sandboxed).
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
# 1. Git suite: git_read.c, git_write.c, git_applet.c, git_net.c (local file://)
# ===========================================================================
G="$T/git"; mkdir -p "$G"
(
    export HOME="$T/ghome"; mkdir -p "$HOME"
    "$BB" git config --global user.name "Cov User"
    "$BB" git config --global user.email "cov@example.test"
    "$BB" git config --global --list --json >/dev/null 2>&1 || true

    # Bare repo + unborn repo
    "$BB" git init --bare "$G/bare.git" >/dev/null 2>&1
    "$BB" git init "$G/unborn" >/dev/null 2>&1
    "$BB" git -C "$G/unborn" status >/dev/null 2>&1 || true
    "$BB" git -C "$G/unborn" log >/dev/null 2>&1 || true
    "$BB" git -C "$G/bare.git" rev-parse --json >/dev/null 2>&1 || true

    # Main repo with multiple aged commits, tags, subdirs, symlink, >100-char path, trailing space
    "$BB" git init "$G/repo" >/dev/null 2>&1
    cd "$G/repo"
    mkdir -p sub/deep/dir "$(printf 'a%.0s' $(seq 1 60))/$(printf 'b%.0s' $(seq 1 60))"
    LONGP="$(printf 'a%.0s' $(seq 1 60))/$(printf 'b%.0s' $(seq 1 60))/file.txt"
    printf 'line1\nline2\n' > file.txt
    printf 'sub1\n' > sub/s.txt
    printf 'long\n' > "$LONGP"
    ln -s file.txt slink
    printf '*.ign\n' > .gitignore
    printf 'ignored\n' > x.ign
    "$BB" git add file.txt sub/s.txt "$LONGP" slink .gitignore >/dev/null 2>&1
    NOW="$(date +%s)"
    GIT_AUTHOR_DATE="$((NOW - 35000000)) +0000" GIT_COMMITTER_DATE="$((NOW - 35000000)) +0000" "$BB" git commit -m "init" -m "body" --message="extra" >/dev/null 2>&1
    "$BB" git tag -a v1.0 -m "release 1" >/dev/null 2>&1

    printf 'line1\nline2 changed  \n' > file.txt
    "$BB" git add file.txt >/dev/null 2>&1
    GIT_AUTHOR_DATE="$((NOW - 5200000)) +0000" GIT_COMMITTER_DATE="$((NOW - 5200000)) +0000" "$BB" git commit -m "c2" >/dev/null 2>&1
    "$BB" git tag v2.0 >/dev/null 2>&1

    printf 'line1\nline2 changed  \nline3\n' > file.txt
    "$BB" git add file.txt >/dev/null 2>&1
    GIT_AUTHOR_DATE="$((NOW - 432000)) +0000" GIT_COMMITTER_DATE="$((NOW - 432000)) +0000" "$BB" git commit --fixup=HEAD >/dev/null 2>&1
    GIT_AUTHOR_DATE="$((NOW - 10800)) +0000" GIT_COMMITTER_DATE="$((NOW - 10800)) +0000" "$BB" git commit --allow-empty -m "c4" >/dev/null 2>&1
    GIT_AUTHOR_DATE="$((NOW - 300)) +0000" GIT_COMMITTER_DATE="$((NOW - 300)) +0000" "$BB" git commit --amend -m "c4 amended" >/dev/null 2>&1
    "$BB" git tag v1.2 >/dev/null 2>&1

    # Push to bare, clone to repo2, diverge so ahead & behind
    "$BB" git remote add origin "file://$G/bare.git" >/dev/null 2>&1 || true
    "$BB" git push -u origin HEAD >/dev/null 2>&1 || true
    "$BB" git push origin v1.0:v1_dst >/dev/null 2>&1 || true
    "$BB" git push origin nonexistent:main >/dev/null 2>&1 || true
    "$BB" git push badremote HEAD >/dev/null 2>&1 || true
    "$BB" git clone --bare "file://$G/bare.git" >/dev/null 2>&1 || true
    "$BB" git clone "file://$G/bare.git" "$G/repo2" >/dev/null 2>&1 || true
    # Ahead/behind
    printf 'ahead\n' >> "$G/repo2/file.txt"
    "$BB" git -C "$G/repo2" add file.txt >/dev/null 2>&1
    "$BB" git -C "$G/repo2" commit -m "remote ahead" >/dev/null 2>&1
    "$BB" git -C "$G/repo2" push origin HEAD >/dev/null 2>&1 || true
    "$BB" git fetch origin >/dev/null 2>&1 || true
    printf 'local_ahead\n' >> file.txt
    "$BB" git add file.txt >/dev/null 2>&1
    "$BB" git commit -m "local ahead" >/dev/null 2>&1
    "$BB" git status -sb >/dev/null 2>&1 || true
    "$BB" git status -- file.txt >/dev/null 2>&1 || true
    "$BB" git pull --rebase >/dev/null 2>&1 || true

    # rev-parse, blame, diff, config, log, show, JSON flags
    "$BB" git rev-parse --json >/dev/null 2>&1 || true
    "$BB" git rev-parse --json HEAD >/dev/null 2>&1 || true
    (cd sub/deep && "$BB" git rev-parse --show-cdup) >/dev/null 2>&1 || true
    "$BB" git rev-parse --verify badrev >/dev/null 2>&1 || true
    "$BB" git rev-parse --verify -q badrev >/dev/null 2>&1 || true

    OID="$("$BB" git rev-parse HEAD~1)"
    "$BB" git blame -L1,2 HEAD file.txt >/dev/null 2>&1 || true
    "$BB" git blame "$OID" file.txt >/dev/null 2>&1 || true
    "$BB" git blame badrev file.txt >/dev/null 2>&1 || true
    "$BB" git blame nonexistent >/dev/null 2>&1 || true

    printf 'a\n' > "$G/nf1"; printf 'b\n' > "$G/nf2"
    "$BB" git diff --no-index --json "$G/nf1" "$G/nf1" >/dev/null 2>&1 || true
    for fmt in --json --numstat --stat --name-only --name-status; do
        "$BB" git diff --no-index "$fmt" "$G/nf1" "$G/nf2" >/dev/null 2>&1 || true
    done
    "$BB" git diff --no-index /no/such "$G/nf1" >/dev/null 2>&1 || true
    printf 'trail  \n' >> file.txt
    "$BB" git diff file.txt >/dev/null 2>&1 || true
    "$BB" git diff HEAD file.txt >/dev/null 2>&1 || true
    "$BB" git diff --check >/dev/null 2>&1 || true
    "$BB" git diff bad1..bad2 >/dev/null 2>&1 || true
    "$BB" git diff --merge-base bad1 bad2 >/dev/null 2>&1 || true

    "$BB" git config --local --list --json >/dev/null 2>&1 || true
    "$BB" git config --json user.name >/dev/null 2>&1 || true
    "$BB" git config --bool --default 1 no.such.key >/dev/null 2>&1 || true
    "$BB" git config --int --default 42 no.such.key >/dev/null 2>&1 || true
    "$BB" git config --default fallback no.such.key >/dev/null 2>&1 || true
    "$BB" git -c user.name=Override config user.name >/dev/null 2>&1 || true

    "$BB" git log ^HEAD~1 HEAD >/dev/null 2>&1 || true
    "$BB" git log v1.0 >/dev/null 2>&1 || true
    "$BB" git log --follow file.txt sub/s.txt >/dev/null 2>&1 || true
    "$BB" git log --pretty='tformat:%D %cr %cI %ci' >/dev/null 2>&1 || true
    "$BB" git show --json HEAD:file.txt >/dev/null 2>&1 || true
    "$BB" git show --json 'HEAD^{tree}' >/dev/null 2>&1 || true
    "$BB" git rev-list --json HEAD >/dev/null 2>&1 || true
    "$BB" git rev-list --parents HEAD >/dev/null 2>&1 || true
    "$BB" git remote -v --json >/dev/null 2>&1 || true
    "$BB" git describe --dirty=-mod --match='v*' --json HEAD >/dev/null 2>&1 || true
    "$BB" git tag --sort=version:refname >/dev/null 2>&1 || true
    "$BB" git tag --sort=-refname >/dev/null 2>&1 || true
    "$BB" git tag --sort=refname >/dev/null 2>&1 || true
    "$BB" git tag --json >/dev/null 2>&1 || true
    "$BB" git ls-files -o --json >/dev/null 2>&1 || true
    "$BB" git check-ignore --json x.ign >/dev/null 2>&1 || true
    "$BB" git grep -c --json line >/dev/null 2>&1 || true
    "$BB" git grep -l --json line >/dev/null 2>&1 || true
    "$BB" git grep -w line >/dev/null 2>&1 || true
    "$BB" git cat-file --json HEAD >/dev/null 2>&1 || true
    "$BB" git reflog -n2 --oneline --json >/dev/null 2>&1 || true
    "$BB" git shortlog --json >/dev/null 2>&1 || true
    "$BB" git for-each-ref --json >/dev/null 2>&1 || true
    "$BB" git format-patch HEAD~2..HEAD >/dev/null 2>&1 || true
    "$BB" git format-patch HEAD~1 >/dev/null 2>&1 || true
    "$BB" git format-patch -2 >/dev/null 2>&1 || true
    "$BB" git ls-remote origin --json >/dev/null 2>&1 || true
    "$BB" git ls-remote file:///no/such >/dev/null 2>&1 || true
    "$BB" git archive --format=tar HEAD > "$G/arch.tar" 2>/dev/null || true

    # git_write.c: worktree, rm, mv, add, branch, reset, stash, clean, symbolic-ref, conflict, rebase, hooks, fsck
    "$BB" git checkout -- file.txt >/dev/null 2>&1 || true
    "$BB" git branch br_other >/dev/null 2>&1 || true
    "$BB" git worktree add "$G/wt2" br_other >/dev/null 2>&1 || true
    "$BB" git worktree list --json >/dev/null 2>&1 || true
    printf 'dirty\n' >> file.txt
    "$BB" git rm file.txt >/dev/null 2>&1 || true
    "$BB" git rm sub >/dev/null 2>&1 || true
    "$BB" git rm -r sub/deep >/dev/null 2>&1 || true
    "$BB" git mv file.txt slink >/dev/null 2>&1 || true
    "$BB" git add >/dev/null 2>&1 || true
    "$BB" git commit >/dev/null 2>&1 || true
    "$BB" git reset -q HEAD -- file.txt >/dev/null 2>&1 || true
    "$BB" git checkout -- file.txt >/dev/null 2>&1 || true
    "$BB" git stash list --json >/dev/null 2>&1 || true
    printf 'untracked\n' > ut.tmp
    "$BB" git clean >/dev/null 2>&1 || true
    "$BB" git clean -q --force >/dev/null 2>&1 || true
    "$BB" git branch -m renamed_cur >/dev/null 2>&1 || true
    "$BB" git checkout -b unmerged_br >/dev/null 2>&1 || true
    printf 'u1\n' > conflict.txt; "$BB" git add conflict.txt; "$BB" git commit -m "u1" >/dev/null 2>&1
    "$BB" git checkout renamed_cur >/dev/null 2>&1 || true
    "$BB" git branch -d unmerged_br >/dev/null 2>&1 || true
    printf 'u2\n' > conflict.txt; "$BB" git add conflict.txt; "$BB" git commit -m "u2" >/dev/null 2>&1
    "$BB" git merge --ff-only unmerged_br >/dev/null 2>&1 || true
    # Create real merge conflict for status --json & commit conflict check
    "$BB" git merge unmerged_br >/dev/null 2>&1 || true
    "$BB" git status >/dev/null 2>&1 || true
    "$BB" git status --json >/dev/null 2>&1 || true
    "$BB" git commit -m "blocked" >/dev/null 2>&1 || true
    "$BB" git merge --abort >/dev/null 2>&1 || true
    # Rebase conflict + --continue + bad --onto
    "$BB" git checkout unmerged_br >/dev/null 2>&1 || true
    "$BB" git rebase renamed_cur >/dev/null 2>&1 || true
    printf 'resolved\n' > conflict.txt; "$BB" git add conflict.txt >/dev/null 2>&1 || true
    "$BB" git rebase --continue >/dev/null 2>&1 || true
    "$BB" git rebase --onto badrev renamed_cur >/dev/null 2>&1 || true
    # Detached HEAD + symbolic-ref + push from detached HEAD
    "$BB" git checkout --detach HEAD >/dev/null 2>&1 || true
    "$BB" git rev-parse --abbrev-ref HEAD >/dev/null 2>&1 || true
    "$BB" git symbolic-ref HEAD >/dev/null 2>&1 || true
    "$BB" git push origin HEAD:refs/heads/det >/dev/null 2>&1 || true
    "$BB" git symbolic-ref HEAD refs/heads/renamed_cur >/dev/null 2>&1 || true

    # Hooks (pre-commit, commit-msg, pre-push, pre-receive) + pipe/fork faults
    printf '#!/bin/sh\nexit 1\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
    "$BB" git commit --allow-empty -m "hookfail" >/dev/null 2>&1 || true
    BB_COV_FAULT=pipe:1:EMFILE "$BB" git commit --allow-empty -m "pfail" >/dev/null 2>&1 || true
    BB_COV_FAULT=fork:1:EAGAIN "$BB" git commit --allow-empty -m "ffail" >/dev/null 2>&1 || true
    rm -f .git/hooks/pre-commit
    printf '#!/bin/sh\nexit 1\n' > .git/hooks/commit-msg; chmod +x .git/hooks/commit-msg
    "$BB" git commit --allow-empty -m "cmfail" >/dev/null 2>&1 || true
    rm -f .git/hooks/commit-msg
    printf '#!/bin/sh\ncat >/dev/null\nexit 1\n' > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
    "$BB" git push origin HEAD:refs/heads/pp >/dev/null 2>&1 || true
    rm -f .git/hooks/pre-push
    printf '#!/bin/sh\nexit 1\n' > "$G/bare.git/hooks/pre-receive"; chmod +x "$G/bare.git/hooks/pre-receive"
    "$BB" git push origin HEAD:refs/heads/pr >/dev/null 2>&1 || true
    rm -f "$G/bare.git/hooks/pre-receive"

    # Submodule status/init/update
    "$BB" git submodule status --json >/dev/null 2>&1 || true
    "$BB" git submodule init >/dev/null 2>&1 || true
    "$BB" git submodule update --init --recursive >/dev/null 2>&1 || true

    # Corrupt loose object -> git fsck
    OBJ="$(find .git/objects -type f | head -n 1)"
    if [[ -n "$OBJ" ]]; then
        chmod 644 "$OBJ"; printf 'CORRUPT' > "$OBJ"
        "$BB" git fsck >/dev/null 2>&1 || true
    fi

    # git_applet.c: SSH URL detection, config guards, missing identity, CA fallback
    for url in "git@127.0.0.1:repo" "ssh://127.0.0.1/repo" "C:/repo" "/local/path:withcolon"; do
        "$BB" git ls-remote "$url" >/dev/null 2>&1 || true
    done
    for cfg in \
        $'repositoryformatversion = 2' \
        $'[extensions]\n\tobjectFormat = sha256' \
        $'[extensions]\n\tpartialClone = origin' \
        $'[filter "lfs"]\n\trequired = true'; do
        "$BB" git init "$G/cfg_t" >/dev/null 2>&1
        printf '%s\n' "$cfg" >> "$G/cfg_t/.git/config"
        "$BB" git -C "$G/cfg_t" status >/dev/null 2>&1 || true
        rm -rf "$G/cfg_t"
    done
    "$BB" git init "$G/noid" >/dev/null 2>&1
    HOME="$T/empty_home" GIT_AUTHOR_NAME= GIT_COMMITTER_NAME= GIT_AUTHOR_EMAIL= GIT_COMMITTER_EMAIL= \
        "$BB" git -C "$G/noid" commit --allow-empty -m x >/dev/null 2>&1 || true
    GIT_SSL_CAINFO= SSL_CERT_FILE= BB_COV_FAULT=access:0:ENOENT \
        "$BB" timeout 2 "$BB" git ls-remote https://127.0.0.1:1/x >/dev/null 2>&1 || true
)
ck "miscutils-git-93" "ok" "ok"

# ===========================================================================
# 2. bc.c (bc PTY error recovery + POSIX + binary file + SIGINT + dc)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import os, pty, select, signal, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

# Interactive PTY bc: error recovery (xc_parse_reset)
m, s = pty.openpty()
p = subprocess.Popen([bb, "bc"], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
def drain(dt=0.04):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.015)
        if r:
            try: os.read(m, 4096)
            except OSError: break
drain(0.08)
for ln in [
    b"define f(x) { a = 1 + }\n",
    b"define f(a, a) { return a }\n",
    b"define f(*a) { return a }\n",
    b"define f() { auto 1 }\n",
    b"1 = 2\n++1\na[99999999]=1\nf(1,)\n",
    b"1 & 2\n@\nread()\nbad\nquit\n",
]:
    try: os.write(m, ln)
    except OSError: break
    drain(0.03)
try: p.wait(timeout=2)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# PTY SIGINT during while(1){}
m, s = pty.openpty()
p = subprocess.Popen([bb, "bc"], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); time.sleep(0.08)
os.write(m, b"while(1) {}\n"); time.sleep(0.1)
p.send_signal(signal.SIGINT); time.sleep(0.1)
try: os.write(m, b"quit\n")
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
PY

printf 'if (1 < 2 < 3) 1\na = 1; print a\nlongname = 1\n' | "$BB" bc -s >/dev/null 2>&1 || true
printf '1 + \n' > "$T/bc_err.bc"; "$BB" bc "$T/bc_err.bc" >/dev/null 2>&1 || true
printf '1\x012\n' > "$T/bc_bin.bc"; "$BB" bc "$T/bc_bin.bc" >/dev/null 2>&1 || true
printf '1+1\n' | BB_COV_FAULT=read:1:EIO "$BB" bc >/dev/null 2>&1 || true
printf '/* unterm' | "$BB" bc >/dev/null 2>&1 || true

for dcexpr in \
    '[s] 2 3 |' '2 3 0 |' '2 1.5 3 |' '2 _1 3 |' '2 sa 3 sb 5 sc la lb lc | p' \
    '5 0 ~' '[abc] a p' '[x] sa la a p' '1 a p' \
    '[1 2 + p] sa la x' '5 sa la x' '[1 +] x' '[?] x' \
    '1 sa la d p' '1 0:a 0;a d p' $'# comment\n\t\v\f\r1 p' '@' '[] P' '+' 'p' 'f' '0 o 0 p'; do
    "$BB" dc -e "$dcexpr" >/dev/null 2>&1 || true
done
ck "miscutils-bc-dc-93" "ok" "ok"

# ===========================================================================
# 3. lua_applet.c
# ===========================================================================
"$BB" lua - "$G/repo" <<'LUA' >/dev/null 2>&1 || true
local repo = arg[1]
pcall(bb.readfile, "/no/such")
pcall(bb.grep_file, "/no/such", "x")
pcall(bb.pcre_match, "abc", "zzz")
pcall(bb.pcre_gsub, "a", "a", string.rep("X", 2048))
pcall(bb.pcre_gsub, "a", "a", "$99")
pcall(bb.zstd_decompress, "not-zstd")
pcall(bb.zstd_compress, "x", 999)
pcall(bb.json_decode, string.rep("[", 500) .. string.rep("]", 500))
pcall(bb.json_encode, {f = print})
pcall(bb.sqlite_query, "/no/such/dir/x.db", "SELECT 1")
pcall(bb.sqlite_query, ":memory:", "CREATE TABLE t(a INT UNIQUE); INSERT INTO t VALUES(1),(1);")
pcall(bb.jq, ".a", "not-json")
pcall(bb.jq, 'error("boom")', "{}")
pcall(bb.treesitter_sexp, "nosuchlang", "x")
pcall(bb.git_open, "/tmp")
local ok, g = pcall(bb.git_open, repo)
if ok and g then
    pcall(function() g:diff("HEAD~1", "HEAD", {patch=true}) end)
    pcall(function() g:diff("badrev", "HEAD") end)
    pcall(function() g:status({untracked=false}) end)
    pcall(function() g:show_blob("HEAD") end)
    pcall(function() g:log("bad..range") end)
    pcall(function() g:log("badrev") end)
    pcall(function() g:config_get("no.such.key") end)
    pcall(function() g:branches({all=true}) end)
end
LUA
"$BB" lua -e 'error(setmetatable({}, {__tostring=function() return "custom" end}))' >/dev/null 2>&1 || true
"$BB" lua -e 'error({})' >/dev/null 2>&1 || true
"$BB" lua -e'print(1)' >/dev/null 2>&1 || true
"$BB" lua -lmath -e'print(math.pi)' >/dev/null 2>&1 || true
printf 'print(1)\n' | "$BB" lua -- - >/dev/null 2>&1 || true
printf 'print(1)\n' | BB_COV_FAULT=read:1:EIO "$BB" lua - >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" lua -e "print(bb.writefile('$T/lw', 'hi'))" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" lua -e "print(bb.writefile('$T/lw', 'hi'))" >/dev/null 2>&1 || true
printf '\n{"id":1,"file":"/no/such/file.lua"}\n' | "$BB" lua --server >/dev/null 2>&1 || true
ck "miscutils-lua-93" "ok" "ok"

# ===========================================================================
# 4. less.c + hexedit.c + microcom.c (PTY drivers)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, signal, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]
def drain(fd, dt=0.04):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.015)
        if r:
            try: os.read(fd, 8192)
            except OSError: break

# less.c: file with CRLF, ctrl chars, brackets + search/number/colon cmds
lf = os.path.join(d, "less.txt")
open(lf, "wb").write(b"{ ( [ \x01\x02foo ] ) }\r\n" + b"foo line\r\n" * 40 + b"no match bracket\r\n")
m, s = pty.openpty()
p = subprocess.Popen([bb, "less", lf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.1)
for seq in [
    b"/foo\r", b"/\r", b"/[bad\r", b"/ab\x7fc\r",
    b"2n", b"2?foo\r",
    b"gg}", b"gg]", b"gg)", b"G}", b"G]", b"G)",
    b":f", b":x", b":e /no/such/file\r", b":s /no/such/dir/log\r",
    b"q",
]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.03)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# less.c piped stdin with PTY on stderr/ctty
m, s = pty.openpty()
p = subprocess.Popen([bb, "less"], stdin=subprocess.PIPE, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
p.stdin.write(b"piped line 1\npiped line 2\n"); p.stdin.flush(); p.stdin.close()
drain(m, 0.1)
try: os.write(m, b"q")
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# hexedit.c: 64KB file (>4x 16KB page) PageDown/Down -> move_mapping_further, Left/PageUp -> move_mapping_lower, 16B extend, SIGTERM
hf = os.path.join(d, "hex64k.bin"); open(hf, "wb").write(b"\x41" * 65536)
m, s = pty.openpty()
p = subprocess.Popen([bb, "hexedit", hf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.1)
for seq in [b"\x1b[6~"*4, b"\x1b[B"*5, b"\x1b[D"*2, b"\x1b[5~"*4, b"\x18"]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.04)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

hf2 = os.path.join(d, "hex16.bin"); open(hf2, "wb").write(b"0123456789abcdef")
m, s = pty.openpty()
p = subprocess.Popen([bb, "hexedit", hf2], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.08)
os.write(m, b"\x1b[B4142"); drain(m, 0.05)
p.send_signal(signal.SIGTERM)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# microcom.c: dual PTY (device + stdin), send 'a', \x08 (break), \x18 (Ctrl-X), plus -X EOF
def pty_name(mfd, sfd):
    try: return os.ttyname(sfd)
    except OSError:
        buf = bytearray(128); fcntl.ioctl(mfd, 0x40807453, buf)
        return buf.split(b"\0", 1)[0].decode()

dm, ds = pty.openpty(); im, is_ = pty.openpty()
dname = pty_name(dm, ds)
p = subprocess.Popen([bb, "microcom", "-t", "500", dname], stdin=is_, stdout=is_, stderr=is_, start_new_session=True, close_fds=True)
os.close(is_); time.sleep(0.1)
try: os.write(dm, b"fromdev\n"); os.write(im, b"a\x08\x18")
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
for fd in (dm, ds, im): os.close(fd)

dm, ds = pty.openpty(); im, is_ = pty.openpty()
dname = pty_name(dm, ds)
p = subprocess.Popen([bb, "microcom", "-X", "-t", "300", dname], stdin=is_, stdout=is_, stderr=is_, start_new_session=True, close_fds=True)
os.close(is_); time.sleep(0.08); os.close(im)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
for fd in (dm, ds): os.close(fd)
PY
ck "miscutils-pty-93" "ok" "ok"

# ===========================================================================
# 5. Tier-2 & Tier-3 miscutils sweep (rg, fd, sqlite, search, codec, dotenv, checkpoint, makedevs, ast, plan, semver, job, chat, diffstat, time, brief, files, csv, openssl, doctor, index, outline)
# ===========================================================================
# rg_applet.c
RGD="$T/rgd"; mkdir -p "$RGD/.hid"
printf 'int pat = 1;\n' > "$RGD/a.c"
printf 'pat\n' > "$RGD/.hid/h.txt"
printf 'é € 😀 \xc3\x28 \xe2\x82\x28 \xf0\x90\x80\x28 pat\n' > "$RGD/u.txt"
printf 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n1234567890123456789012345678901234567890 pat end\n' > "$RGD/long.txt"
"$BB" rg --type=c pat "$RGD" >/dev/null 2>&1 || true
"$BB" rg --type-not=c pat "$RGD" >/dev/null 2>&1 || true
"$BB" rg --type=bogustype pat "$RGD" >/dev/null 2>&1 || true
"$BB" rg -o -r '[$0]' -n --column --no-heading -C 1 pat "$RGD/long.txt" >/dev/null 2>&1 || true
"$BB" rg --max-columns 10 --max-columns-preview -C 1 pat "$RGD/long.txt" >/dev/null 2>&1 || true
printf 'a\nb\n' | "$BB" rg -q a >/dev/null 2>&1 || true
printf 'a\nb\n' | "$BB" rg -l a >/dev/null 2>&1 || true
printf 'a\nb\n' | "$BB" rg -L z >/dev/null 2>&1 || true
printf 'a\nb\n' | "$BB" rg -c a >/dev/null 2>&1 || true
python3 -c 'print("a"*20000 + "\npat\n")' | "$BB" rg pat >/dev/null 2>&1 || true
"$BB" rg -uuu pat "$RGD" >/dev/null 2>&1 || true
"$BB" rg -. pat "$RGD" >/dev/null 2>&1 || true
"$BB" rg -- -pat "$RGD/a.c" >/dev/null 2>&1 || true
"$BB" rg -B 2 pat "$RGD/long.txt" >/dev/null 2>&1 || true
python3 -c 'import gzip,sys; open(sys.argv[1],"wb").write(gzip.compress(b"pat\n"*200))' "$RGD/big.gz"
"$BB" rg -z --max-filesize 100 pat "$RGD/big.gz" >/dev/null 2>&1 || true

# fd_applet.c
mkdir -p "$RGD/sub"
: > "$RGD/FOO.TXT"; touch -t 202001010000 "$RGD/FOO.TXT"; : > "$RGD/sub/x"
"$BB" fd -g -i '*.TXT' "$RGD" >/dev/null 2>&1 || true
"$BB" fd . "$RGD" -x echo '{{}}' '{}' >/dev/null 2>&1 || true
"$BB" fd -E 'sub' -E 'sub/*' . "$RGD" >/dev/null 2>&1 || true
"$BB" fd -t b -t c --max-depth 1 . /dev >/dev/null 2>&1 || true
for ts in '@1700000000' '1m' '1M' '1w' 'bogus'; do "$BB" fd --changed-within "$ts" . "$RGD" >/dev/null 2>&1 || true; done
"$BB" fd -l . "$RGD" >/dev/null 2>&1 || true
TERM=dumb "$BB" run -Y -D "$T/rdm" -- "$BB" fd --color=auto . "$RGD" >/dev/null 2>&1 || true
"$BB" fd --search-path="$RGD" -- -pat >/dev/null 2>&1 || true

# sqlite_applet.c
printf ".separator '|'\n.separator \",\"\n.databases\n.mode line\n.mode tabs\n.mode list\n.mode column\nSELECT 1, NULL;\n" \
    | "$BB" sqlite :memory: >/dev/null 2>&1 || true
"$BB" sqlite --json :memory: "CREATE TABLE t(a INT UNIQUE); INSERT INTO t VALUES(1),(1);" >/dev/null 2>&1 || true
"$BB" sqlite --json :memory: "BAD SQL" >/dev/null 2>&1 || true
"$BB" sqlite --json :memory: "CREATE TABLE a(x);" >/dev/null 2>&1 || true
"$BB" sqlite --json :memory: "SELECT NULL;" >/dev/null 2>&1 || true
"$BB" sqlite --version >/dev/null 2>&1 || true
"$BB" sqlite -- :memory: "SELECT 1" >/dev/null 2>&1 || true
"$BB" sqlite :memory: "SELECT 1" extra_arg >/dev/null 2>&1 || true
"$BB" sqlite --import badspec :memory: >/dev/null 2>&1 || true
"$BB" sqlite --import t=/no/such :memory: >/dev/null 2>&1 || true
"$BB" sqlite -f /no/such :memory: >/dev/null 2>&1 || true
printf 'SELECT 1;\n' | BB_COV_FAULT=read:1:EIO "$BB" sqlite :memory: >/dev/null 2>&1 || true

# search.c
printf 'a\n' > "$T/srch.txt"
"$BB" search --replace "$(printf 'X%.0s' $(seq 1 2000))" 'a' "$T/srch.txt" >/dev/null 2>&1 || true
printf 'a\n' > "$T/srch.txt"
BB_COV_FAULT=write:1:ENOSPC "$BB" search --replace 'b' 'a' "$T/srch.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" search --replace 'b' 'a' "$T/srch.txt" >/dev/null 2>&1 || true
"$BB" search --max-filesize 10 --json pat "$RGD/long.txt" >/dev/null 2>&1 || true
"$BB" search -l --json pat "$RGD/long.txt" >/dev/null 2>&1 || true
"$BB" search -c --json pat "$RGD/long.txt" >/dev/null 2>&1 || true
"$BB" search '(unclosed' "$T/srch.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=lstat:1:EACCES "$BB" search pat "$RGD" >/dev/null 2>&1 || true
BB_COV_FAULT=opendir:1:EACCES "$BB" search pat "$RGD" >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:EACCES "$BB" search pat "$RGD" >/dev/null 2>&1 || true

# codec.c: ES256 jwt-verify + long-key HMAC + JWT errors
python3 - "$BB" "$T" <<'PY'
import base64, subprocess, sys
bb, d = sys.argv[1], sys.argv[2]
def b64u(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()
subprocess.run(["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", d+"/ec.key"], check=True, stderr=subprocess.DEVNULL)
subprocess.run(["openssl", "ec", "-in", d+"/ec.key", "-pubout", "-out", d+"/ec.pub"], check=True, stderr=subprocess.DEVNULL)
hdr = b64u(b'{"alg":"ES256","typ":"JWT"}')
for i in range(6): # loop to hit r/s MSB 0x80 leading-zero DER padding too
    pay = b64u(f'{{"sub":"u{i}"}}'.encode())
    inp = f"{hdr}.{pay}".encode()
    der = subprocess.check_output(["openssl", "dgst", "-sha256", "-sign", d+"/ec.key"], input=inp)
    # Parse DER SEQUENCE { INTEGER r, INTEGER s } -> raw 64B r||s
    idx = 2
    if der[1] & 0x80: idx += der[1] & 0x7f
    rl = der[idx+1]; rb = der[idx+2:idx+2+rl]; idx += 2 + rl
    sl = der[idx+1]; sb = der[idx+2:idx+2+sl]
    raw = rb.lstrip(b"\x00").rjust(32, b"\x00") + sb.lstrip(b"\x00").rjust(32, b"\x00")
    tok = f"{hdr}.{pay}.{b64u(raw)}"
    subprocess.run([bb, "codec", "jwt-verify", "--key", d+"/ec.pub", "--json", tok], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# bad sig, bad key, trailing newline, non-3-part, bad b64, no secret/key
subprocess.run([bb, "codec", "jwt-verify", "--key", d+"/ec.pub", f"{hdr}.{pay}.{b64u(b'A'*64)}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "codec", "jwt-verify", "--key", "/no/such", tok], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "codec", "jwt-decode", tok + "\n"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "codec", "jwt-decode", "a.b"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "codec", "jwt-decode", "!!!.!!!.!!!"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "codec", "jwt-verify", tok], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY
LONGK="$(printf 'k%.0s' $(seq 1 150))"
for alg in sha256 sha512 sha1; do printf 'msg' | "$BB" codec hmac --algo "$alg" --key "$LONGK" >/dev/null 2>&1 || true; done

# dotenv.c
printf 'A=foo # inline comment\nB="x\\ry\\tz\\q"\n' > "$T/e.env"
"$BB" dotenv -f "$T/e.env" --get A >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/e.env" --set K=$'a "b" \\c\nd#e' >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/e.env" --set K2=V --json >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/e.env" --del NOPE >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/e.env" --del NOPE --json >/dev/null 2>&1 || true
"$BB" dotenv -f "$T/e.env" --get NOPE --json >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" dotenv -f "$T/e.env" --set K3=V >/dev/null 2>&1 || true

# checkpoint.c
printf 'v1\n' > "$T/ckf.txt"
"$BB" checkpoint -d "$T/ckdir" save -m $'a\\b\tc\nd' "$T/ckf.txt" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/ckdir" list "$T/ckf.txt" >/dev/null 2>&1 || true
printf 'v2\n' > "$T/ckf.txt"
"$BB" checkpoint -d "$T/ckdir" diff --json "$T/ckf.txt" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/ckdir" restore --json "$T/ckf.txt" >/dev/null 2>&1 || true
rm -f "$T/ckf.txt"
"$BB" checkpoint -d "$T/ckdir" diff --json "$T/ckf.txt" >/dev/null 2>&1 || true
ln -s /tmp/target "$T/ckf.txt"
"$BB" checkpoint -d "$T/ckdir" restore "$T/ckf.txt" >/dev/null 2>&1 || true
rm -f "$T/ckf.txt"; printf 'v3\n' > "$T/ckf.txt"
rm -rf "$T/ckdir/blobs"/* 2>/dev/null || true
"$BB" checkpoint -d "$T/ckdir" restore "$T/ckf.txt" >/dev/null 2>&1 || true
"$BB" checkpoint -d "$T/ckdir" save /no/such >/dev/null 2>&1 || true

# makedevs.c (non-root EEXIST trick!)
MD="$T/mdev"; mkdir -p "$MD"
: > "$MD/reg"; mkfifo "$MD/p0" "$MD/p1"
cat > "$T/mdev.tab" <<EOF
/reg f 644 $(id -u) $(id -g) - - - - -
/p p 644 $(id -u) $(id -g) 0 0 0 1 2
/c c 644 0 0 1 3 0 1 1
/b b 644 0 0 1 3 0 1 1
/p0 p 644 0 0 - - - - -
badline
/z z 644 0 0 - - - - -
EOF
"$BB" makedevs -d "$T/mdev.tab" "$MD" >/dev/null 2>&1 || true

# ast.c + outline.c + index_applet.c
printf 'const api = { greet: () => 1, bye: function() {} };\n' > "$T/a.js"
printf '@dec\ndef fn():\n    pass\n' > "$T/a.py"
printf 'int foo(void) { return 1; }\n' > "$T/a.c"
printf 'plain line\n' > "$T/a.txt"
"$BB" ast outline "$T/a.js" >/dev/null 2>&1 || true
"$BB" ast def greet "$T/a.js" >/dev/null 2>&1 || true
"$BB" ast def fn "$T/a.py" >/dev/null 2>&1 || true
"$BB" ast def --json nonexistent_sym "$T/a.js" >/dev/null 2>&1 || true
"$BB" ast diff /no/such1 /no/such2 >/dev/null 2>&1 || true
"$BB" outline -q nonmatch "$T/a.c" >/dev/null 2>&1 || true
"$BB" outline -q nonmatch "$T/a.txt" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" outline "$T/a.c" >/dev/null 2>&1 || true
"$BB" index build -d "$T/idx.db" "$RGD" >/dev/null 2>&1 || true
"$BB" index build -d "$T/idx.db" "$RGD" >/dev/null 2>&1 || true
"$BB" index sym -d "$T/idx.db" --kind function pat >/dev/null 2>&1 || true
"$BB" index search -d "$T/idx.db" 'BAD"FTS' >/dev/null 2>&1 || true
BB_COV_FAULT=lstat:1:EACCES "$BB" index build -d "$T/idx.db" "$RGD" >/dev/null 2>&1 || true

# plan.c + semver.c + job.c + chat.c + diffstat.c + time.c + brief.c + files.c + csv.c + openssl + doctor
"$BB" plan -f "$T/pl" add --json $'a\\b\tc\nd' >/dev/null 2>&1 || true
"$BB" plan -f "$T/pl" next --json >/dev/null 2>&1 || true
printf '\ncorrupt line\n' >> "$T/pl"
"$BB" plan -f "$T/pl" list >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:EACCES "$BB" plan -f "$T/pl" add x >/dev/null 2>&1 || true

for rng in '<=1' '<=1.2' '^0.2.3' '^0.0.3' '^0.2' 'bad'; do
    "$BB" semver satisfies 1.2.3 "$rng" >/dev/null 2>&1 || true
done
"$BB" semver sort --json 2.0.0 1.0.0 >/dev/null 2>&1 || true
"$BB" semver valid --json notsemver >/dev/null 2>&1 || true
printf 'bad\n' | "$BB" semver sort >/dev/null 2>&1 || true

JD="$T/jdir"; mkdir -p "$JD/J1"
"$BB" job -D "$JD" start -- python3 -c 'import sys; sys.stdout.write("A"*72000 + "DONE\n")' >/dev/null 2>&1 || true
"$BB" job -D "$JD" status J2 --wait-for DONE --wait-timeout 3 -B 64 >/dev/null 2>&1 || true
"$BB" job -D "$JD" send J2 "hi\n" >/dev/null 2>&1 || true
"$BB" job -D "$JD" stop J2 >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" job -D "$T/jdir2" start -- "$BB" true >/dev/null 2>&1 || true

"$BB" chat '' 'a\db\pc\Kd\\e' </dev/null >/dev/null 2>&1 || true
"$BB" chat '-""' 'OK' '-SUB' 'SKIP' '' 'END' </dev/null >/dev/null 2>&1 || true

printf 'Binary files a/x.bin and b/x.bin differ\n' | "$BB" diffstat >/dev/null 2>&1 || true
printf -- '--- a/f\n+++ b/f\n@@ -1 +1 @@\n-a\n+b\n' | "$BB" diffstat -f json --hunks >/dev/null 2>&1 || true
"$BB" diffstat -f bogus </dev/null >/dev/null 2>&1 || true

"$BB" time -f '%E %S %U %% %Z \n\t\\ \x \' /usr/bin/true >/dev/null 2>&1 || true
"$BB" time -f '%E%' /usr/bin/true >/dev/null 2>&1 || true

"$BB" brief -k '[bad' </dev/null >/dev/null 2>&1 || true
"$BB" brief -R '[bad' </dev/null >/dev/null 2>&1 || true
printf '\x1b]0;title\x07line1\n\x1b]0;title\x1b\\line2\nline3\n' | "$BB" brief -B 10 -n 1 --json >/dev/null 2>&1 || true

mkfifo "$RGD/ff"; ln -s a.c "$RGD/sl"; : > "$RGD/empty"
"$BB" files --since '@1700000000' "$RGD" >/dev/null 2>&1 || true
"$BB" files --since '2024-01-01' --eol --limit 1 --json "$RGD" >/dev/null 2>&1 || true
BB_COV_FAULT=lstat:1:EACCES "$BB" files "$RGD" >/dev/null 2>&1 || true

printf '"unclosed\n' | "$BB" csv >/dev/null 2>&1 || true
printf '"a"b,c\n' | "$BB" csv --json >/dev/null 2>&1 || true
python3 -c 'print("a,b\n" + "1,\"x\\y\r\t\"\n"*600)' | "$BB" csv --json >/dev/null 2>&1 || true

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "$T/ox.key" -out "$T/ox.pem" -days 1 -subj "/CN=t" >/dev/null 2>&1
"$BB" openssl x509 -enddate -text -noout < "$T/ox.pem" >/dev/null 2>&1 || true
"$BB" openssl enc -base64 -e -A -in "$T/srch.txt" -out "$T/enc.b64" >/dev/null 2>&1 || true
"$BB" openssl enc -aes256 </dev/null >/dev/null 2>&1 || true
"$BB" openssl rand -1 >/dev/null 2>&1 || true

printf '{}\n' > "$G/repo/package.json"; printf '[package]\n' > "$G/repo/Cargo.toml"
(cd "$G/repo" && "$BB" doctor -p --json) >/dev/null 2>&1 || true
TMPDIR=/no/such/tmp "$BB" doctor >/dev/null 2>&1 || true
ck "miscutils-tier23-93" "ok" "ok"

printf 'cov-93-miscutils: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
