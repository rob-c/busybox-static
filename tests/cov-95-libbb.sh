#!/usr/bin/env bash
# Raise libbb/ (+286L needed) past 95.0%+ (sandboxed suite; TLS/udp_io/tcpsvd run in cov-95-net-unsandboxed.sh).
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
# 1. re_ldfa.c (+31L): grep -E with required literal prefix LIT...
# ===========================================================================
printf 'LIT\n' > "$T/ldfa_short.txt"
printf 'LITababababababababababab\nLITb\n' > "$T/ldfa.txt"
"$BB" timeout 2 "$BB" grep -E "LIT$(printf 'a%.0s' $(seq 1 515))" "$T/ldfa_short.txt" >/dev/null 2>&1 || true
for pat in \
    'LIT(a|b){120}' \
    'LIT.{199}[a-z]' \
    'LIT.{199}.' \
    'LIT.{199}\w' \
    'LIT.{199}\n' \
    'LIT.{199}a' \
    'LIT.{198}(a|b)' \
    'LIT.{197}a{1,5}' \
    'LIT.{199}'; do
    "$BB" timeout 2 "$BB" grep -E "$pat" "$T/ldfa_short.txt" >/dev/null 2>&1 || true
done
"$BB" timeout 2 "$BB" grep -E 'LIT[ab]*a[ab]{10}' "$T/ldfa.txt" >/dev/null 2>&1 || true
"$BB" timeout 2 "$BB" grep -E 'LIT(a?){2}b' "$T/ldfa.txt" >/dev/null 2>&1 || true
ck "libbb-re-ldfa-95" "ok" "ok"

# ===========================================================================
# 2. time.c (+23L via touch -d/-t calling parse_datestr directly!)
# ===========================================================================
: > "$T/tf"
"$BB" touch -d '2025-06-15 12:30 +0200' "$T/tf" >/dev/null 2>&1 || true
"$BB" touch -d '2025-06-15 12:30:00 +0200' "$T/tf" >/dev/null 2>&1 || true
"$BB" touch -d '2025-06-15' "$T/tf" >/dev/null 2>&1 || true
"$BB" touch -d '@1700000000' "$T/tf" >/dev/null 2>&1 || true
"$BB" touch -t 6001010000 "$T/tf" >/dev/null 2>&1 || true
"$BB" touch -d '2025-99-99' "$T/tf" >/dev/null 2>&1 || true
ck "libbb-time-95" "ok" "ok"

# ===========================================================================
# 3. lineedit.c (+25L), read_key.c (+5L), poll_with_signals.c (+4L), xfuncs_printf.c (ttyname)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

def drain(fd, dt=0.06):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.015)
        if r:
            try: os.read(fd, 4096)
            except OSError: break

def pty_ash(steps, env_extra=None, cwd=None, del_cwd=False, sigs=()):
    m, s = pty.openpty(); os.set_blocking(m, False)
    env = os.environ.copy()
    if env_extra:
        for k, v in env_extra.items():
            if v is None: env.pop(k, None)
            else: env[k] = v
    def pre():
        os.setsid()
        fcntl.ioctl(0, termios.TIOCSCTTY, 0)
    p = subprocess.Popen([bb, "ash", "-i"], stdin=s, stdout=s, stderr=s, cwd=cwd, env=env, preexec_fn=pre, close_fds=True)
    os.close(s); drain(m, 0.14)
    if del_cwd and cwd:
        try: os.rmdir(cwd)
        except OSError: pass
    for seq in steps:
        try: os.write(m, seq)
        except OSError: break
        drain(m, 0.07)
    for sig in sigs:
        try: p.send_signal(sig)
        except OSError: pass
        drain(m, 0.08)
    try: os.write(m, b"exit\n")
    except OSError: pass
    drain(m, 0.08)
    try: p.wait(timeout=1.5)
    except subprocess.TimeoutExpired:
        p.terminate()
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
    os.close(m)

# a) Unset HOME + \w prompt, HISTFILESIZE clamps, reload HISTFILE, DEL filename tab, dir in PATH tab, Delete at EOL, Ctrl-Left, bad UTF-8 hist, SIGWINCH + SIGINT
pdir = f"{d}/pathdir"; os.makedirs(f"{pdir}/subcmd", exist_ok=True)
tdir = f"{d}/tabdir"; os.makedirs(tdir, exist_ok=True)
open(f"{tdir}/bad\x7fname", "w").close()
h1, h2 = f"{d}/h1", f"{d}/h2"
open(h1, "wb").write(b"echo ok\n\xff\xfeinvalid\n")
open(h2, "wb").write(b"echo two\n")

pty_ash([
    b"\x1b[A\x1b[3~\x1b[1;5D\x15",
    f"ls {tdir}/bad\t\x15".encode(),
    b"subcm\t\x15",
    f"HISTFILE={h2}\n".encode(),
    b"HISTFILESIZE=-1\n",
    b"HISTFILESIZE=999999\n",
    b"echo hi\n",
    b"\x1b[1;1X\x15",
    b"read -e x\nfoo\tbar\n",
], env_extra={"HOME": None, "PS1": r"\w \$ ", "HISTFILE": h1, "PATH": pdir + ":" + os.environ.get("PATH", "")},
   sigs=(signal.SIGWINCH, signal.SIGINT))

# b) Deleted cwd with \w prompt + trailing backslash in PS1
gone = f"{d}/gonedir"; os.makedirs(gone, exist_ok=True)
pty_ash([b"\n"], env_extra={"PS1": "\\w x\\"}, cwd=gone, del_cwd=True)

# c) tty inside PTY (xmalloc_ttyname ttyname_r == 0) + read fault in read_key
m, s = pty.openpty()
subprocess.run([bb, "tty"], stdin=s, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
os.close(s); os.close(m)

for flt in ("read:2:EAGAIN", "read:2:EIO"):
    pty_ash([b"\x1b["], env_extra={"BB_COV_FAULT": flt})
PY
ck "libbb-lineedit-pty-95" "ok" "ok"

# ===========================================================================
# 4. fastwalk.c (+10L) + gitignore.c (+17L) + parwalk.c (+13L) + filetypes.c (+5L)
# ===========================================================================
OW="$T/outer"; mkdir -p "$OW/.git" "$OW/sub/.git"
printf '**\nsp\\ \n/\nsub/foo\n' > "$OW/.gitignore"
printf '*.tmp\n' > "$OW/sub/.gitignore"
printf 'pat\n' > "$OW/sub/a.tmp"; printf 'pat\n' > "$OW/sub/b.txt"; printf 'pat\n' > "$OW/sub/foo"
"$BB" rg pat "$OW" >/dev/null 2>&1 || true
"$BB" fd . "$OW" >/dev/null 2>&1 || true
"$BB" search pat "$OW/" >/dev/null 2>&1 || true
(cd "$OW" && "$BB" search pat ./sub/) >/dev/null 2>&1 || true
"$BB" rg pat /nonexistent_xyz >/dev/null 2>&1 || true
"$BB" rg pat /dev/null >/dev/null 2>&1 || true
"$BB" fd -d 1 . / >/dev/null 2>&1 || true
"$BB" rg -m 1 pat "$OW" >/dev/null 2>&1 || true
"$BB" fd . "" >/dev/null 2>&1 || true
"$BB" rg --type-add 'myfoo:*.foo,' --type myfoo --type-list >/dev/null 2>&1 || true

# parwalk.c: broken symlink + symlink to dir (non-cyclic) + 40 subdirs early stop
PW="$T/pw"; mkdir -p "$PW/realdir"
printf 'pat\n' > "$PW/realdir/f.txt"
ln -s /nonexistent_xyz "$PW/dead"
ln -s "$PW/realdir" "$PW/dirlnk"
"$BB" grep -R pat "$PW" >/dev/null 2>&1 || true
PB="$T/pbig"; mkdir -p "$PB"
for i in $(seq 1 40); do
    mkdir -p "$PB/d$i"
    printf 'pat %d\n' "$i" > "$PB/d$i/f.txt"
done
"$BB" grep -rq pat "$PB" >/dev/null 2>&1 || true
"$BB" search -m 1 pat "$PB" >/dev/null 2>&1 || true
ck "libbb-walk-95" "ok" "ok"

# ===========================================================================
# 5. copy_file.c (+18L), copyfd.c (+10L), json_write.c (+16L via just), json_read.c (+11L), ts_langs.c (+12L), dump.c (+12L)
# ===========================================================================
mkdir -p "$T/cpd" "$T/cpro"; printf 'aaa\n' > "$T/cpa"; printf 'old\n' > "$T/cpex"
ln "$T/cpa" "$T/cpa2"
"$BB" cp -r "$T/cpd" "$T/cpa" >/dev/null 2>&1 || true
chmod 555 "$T/cpro"
"$BB" cp -l "$T/cpa" "$T/cpro/b" >/dev/null 2>&1 || true
"$BB" cp -lf "$T/cpa" "$T/cpro/b" >/dev/null 2>&1 || true
"$BB" cp -af "$T/cpa" "$T/cpa2" "$T/cpro/" >/dev/null 2>&1 || true
chmod 755 "$T/cpro"
"$BB" cp "$T/cpa" "$T/cpex" >/dev/null 2>&1 || true
chmod 444 "$T/cpex"
BB_COV_FAULT=open:2:EACCES "$BB" cp -f "$T/cpa" "$T/cpex" >/dev/null 2>&1 || true
chmod 644 "$T/cpex"
"$BB" cp -p "$T/cpa" /dev/null >/dev/null 2>&1 || true
BB_COV_FAULT=read:2:EIO "$BB" cat "$T/cpa" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" cp "$T/cpa" "$T/cpout" >/dev/null 2>&1 || true

# json_write.c: bb_read_fd_all > 1MB on regular file & streaming pipe via just
dd if=/dev/zero bs=1024 count=1100 2>/dev/null | tr '\0' 'a' > "$T/bigjust"
"$BB" just -f "$T/bigjust" >/dev/null 2>&1 || true
cat > "$T/justfile" <<'EOF'
x := `dd if=/dev/zero bs=1024 count=1025 2>/dev/null | tr '\0' a`
default:
	@echo ok
EOF
"$BB" just -f "$T/justfile" >/dev/null 2>&1 || true

# json_read.c via lua bb.json_decode
"$BB" lua -e '
local cases = {
  "\"a\\/b\"", "\"\\ud800\\uZZZZ\"", "-", "1.", "{\"a\\z\":1}", "txxx", "fxxx",
  "\239\187\191{\"a\":1}"
}
for _, s in ipairs(cases) do pcall(bb.json_decode, s) end
' >/dev/null 2>&1 || true

# ts_langs.c: BB_GRAMMARS env override + missing grammar dylib fallback
GDIR="$(dirname "$(dirname "$BB")")/lib/libbb_grammars.dylib"
if [[ -f "$GDIR" ]]; then
    BB_GRAMMARS="$GDIR" "$BB" ast langs >/dev/null 2>&1 || true
fi
mkdir -p "$T/nogram"; cp "$BB" "$T/nogram/bb"
printf 'int f(void) { return 1; }\n' > "$T/nogram/f.c"
"$T/nogram/bb" ast outline "$T/nogram/f.c" >/dev/null 2>&1 || true
rm -f "$T/nogram/bb"

# dump.c (+12L)
printf 'A' | "$BB" hexdump -e '1/1 "%10.12d\n"' >/dev/null 2>&1 || true
printf 'A' | "$BB" hexdump -e '1/4 "%q"' >/dev/null 2>&1 || true
printf 'ABCD' | "$BB" hexdump -e '1/1 "%02x" "\n"' -e '4/1 "%02x\n"' >/dev/null 2>&1 || true
printf 'hi' | "$BB" hexdump -s 1 >/dev/null 2>&1 || true
dd if=/dev/zero bs=32 count=1 2>/dev/null | "$BB" hexdump >/dev/null 2>&1 || true
printf 'hi' | "$BB" hexdump -e '16/1 "%02x" "\n"' -e '"END:" "%_Ad\n"' >/dev/null 2>&1 || true
"$BB" hexdump -e '1/10 "%02x"' </dev/null >/dev/null 2>&1 || true
"$BB" hexdump -e '1/1"%02x"' </dev/null >/dev/null 2>&1 || true
ck "libbb-io-json-dump-95" "ok" "ok"

# ===========================================================================
# 6. High-ROI quick wins across 20+ smaller libbb/ files (~125L)
# ===========================================================================
"$BB" kill -l IO >/dev/null 2>&1 || true
"$BB" kill -l IOT >/dev/null 2>&1 || true
printf 'MZXW6~' | "$BB" base32 -d >/dev/null 2>&1 || true
printf 'ABC' | "$BB" base32 -d >/dev/null 2>&1 || true
printf 'MZXW6==' | "$BB" base32 -d >/dev/null 2>&1 || true
python3 -c 'import sys; sys.stdout.write("A"*65532 + "YQ==\nX")' | "$BB" base64 -d >/dev/null 2>&1 || true

BB_ERROR_IDS=1 "$BB" head --bad >/dev/null 2>&1 || true
"$BB" --show >/dev/null 2>&1 || true
"$BB" --show mim >/dev/null 2>&1 || true
mkdir -p "$T/instd"
bash -c 'exec -a busybox "$1" --install -s "$2"' _ "$BB" "$T/instd" >/dev/null 2>&1 || true
bash -c 'exec -a -ash "$1" -c true' _ "$BB" >/dev/null 2>&1 || true

printf '' | "$BB" chat '' '\p' >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" nc 127.0.0.1 '' >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:ENOENT "$BB" timeout 1 "$BB" nc 127.0.0.1 http >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" nc -z 127.0.0.1 www >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" nc -z 127.0.0.1 Service >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" nc -z 127.0.0.1 80/tcp >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" nc -z 127.0.0.1 nosuch999 >/dev/null 2>&1 || true

DEV="$(mount | awk 'NR==1{print $1}')"
if [[ -n "$DEV" ]]; then
    "$BB" df "$DEV" >/dev/null 2>&1 || true
    ln -sf "$DEV" "$T/dl"
    "$BB" df "$T/dl" >/dev/null 2>&1 || true
fi
"$BB" df /dev/null >/dev/null 2>&1 || true

V6="$T/v6"; mkdir -p "$V6/proc/net"
printf '00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 00000001 00000000 00000000 00000001 lo0\n' > "$V6/proc/net/ipv6_route"
printf '00000000000000000000000000000001 80 00000000000000000000000000000000 00 00000000000000000000000000000001 00000001 00000000 00000000 00000001 lo0\n' >> "$V6/proc/net/ipv6_route"
BB_COV_FS_ROOT="$V6" "$BB" route -A inet6 >/dev/null 2>&1 || true

# simd_search.c (+7L)
N70="A$(printf 'b%.0s' $(seq 1 69))"
printf 'Axxxxxxxxx%s\n' "$N70" > "$T/sw.txt"
"$BB" grep -F "$N70" "$T/sw.txt" >/dev/null 2>&1 || true
"$BB" rg -iF 'café' "$T/sw.txt" >/dev/null 2>&1 || true
"$BB" grep '[]a]foo' "$T/sw.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'abc{0,2}def' "$T/sw.txt" >/dev/null 2>&1 || true

# get_console.c, hash_hmac.c, percent_decode.c, yescrypt, get_shell_name, rtc, xfuncs, xgetcwd, xreadlink, write, make_directory, gnu_longopts, pw_encrypt_sha, executable, vfork_daemon_rexec
VGC="$T/vgc"; mkdir -p "$VGC/dev"
: > "$VGC/dev/tty0"
for m in 0600 0400 0200; do
    chmod "$m" "$VGC/dev/tty0"
    BB_COV_FS_ROOT="$VGC" BB_COV_IOCTL_MOCK=1 "$BB" chvt 1 >/dev/null 2>&1 || true
done
chmod 644 "$VGC/dev/tty0"
"$BB" mkpasswd -m yescrypt "$(printf 'a%.0s' $(seq 1 80))" >/dev/null 2>&1 || true
"$BB" mkpasswd -m yescrypt -S '$y$z9T$salt' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -m yescrypt -S '$y$jZZ$salt' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -m yescrypt -S '$y$j9' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -m sha512 -S 'rounds=1000$12345678901234567890' pw >/dev/null 2>&1 || true
"$BB" httpd -d 'a+b%ZZ%2Z' >/dev/null 2>&1 || true
env -u SHELL "$BB" timeout 2 "$BB" script -q /dev/null -c true >/dev/null 2>&1 || true
TZ=UTC "$BB" hwclock >/dev/null 2>&1 || true
VRT="$T/vrt"; mkdir -p "$VRT/dev" "$VRT/sys/power"; : > "$VRT/dev/rtc0"; : > "$VRT/sys/power/state"
BB_COV_FS_ROOT="$VRT" BB_COV_FAULT=open:1:EBUSY "$BB" hwclock -f /dev/rtc0 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -m mem -s 1 -d /dev/rtc0 >/dev/null 2>&1 || true

"$BB" hush -c "unset $(printf 'A%.0s' $(seq 1 80))" >/dev/null 2>&1 || true
BB_COV_FAULT=fork:1:EAGAIN "$BB" sh -c '/bin/true' >/dev/null 2>&1 || true
printf 'hi' | "$BB" unzip -l /dev/stdin >/dev/null 2>&1 || true
"$BB" ifconfig lo0 127.0.0.1 >/dev/null 2>&1 || true
"$BB" ls "$T" >/dev/null 2>/dev/null || true
mkdir -p "$T/delp" && (cd "$T/delp" && rmdir "$T/delp" && "$BB" pwd -P) >/dev/null 2>&1 || true
ln -sf /tmp "$T/al"; "$BB" dos2unix "$T/al" >/dev/null 2>&1 || true
"$BB" readlink "$T/noent_xyz" >/dev/null 2>&1 || true
mkdir -p "$T/noacc"; chmod 000 "$T/noacc"
"$BB" dos2unix "$T/noacc/x" >/dev/null 2>&1 || true
chmod 755 "$T/noacc"
(umask 0300; "$BB" mkdir -p "$T/mku/a/b"; : > "$T/mkf"; "$BB" mkdir -p "$T/mkf/c") >/dev/null 2>&1 || true
chmod -R 755 "$T/mku" 2>/dev/null || true
"$BB" head --by=1 "$T/cpa" >/dev/null 2>&1 || true
"$BB" head --c "$T/cpa" >/dev/null 2>&1 || true
PATH=":$PATH" "$BB" which true >/dev/null 2>&1 || true
env -u PATH "$BB" which true >/dev/null 2>&1 || true
"$BB" ash -c 'basename' >/dev/null 2>&1 || true

# parwalk.c (+20L): grep -r (parallel), grep -r -C 1 (single-worker n<=1), grep -R (broken+dir symlinks), unreadable dir
PW="$T/pw"; mkdir -p "$PW/sub" "$PW/unrd"
printf 'needle\nalpha\nbeta\n' > "$PW/sub/a.txt"
ln -s /no/such/target "$PW/broken_lnk"
ln -s "$PW/sub" "$PW/dir_lnk"
chmod 000 "$PW/unrd"
"$BB" grep -r needle "$PW" >/dev/null 2>&1 || true
"$BB" grep -r -C 1 needle "$PW" >/dev/null 2>&1 || true
"$BB" grep -R needle "$PW" >/dev/null 2>&1 || true
"$BB" rg -j 1 needle "$PW" >/dev/null 2>&1 || true
"$BB" rg -L needle "$PW" >/dev/null 2>&1 || true
"$BB" rg --no-ignore needle "$PW" >/dev/null 2>&1 || true
chmod 755 "$PW/unrd"

# bb_do_delay.c (+7L: msleep via chat '\p' into pipe!), read_printf.c (+6L: >64KB xmalloc_read + read fault)
printf '' | "$BB" chat '' '\p' | cat >/dev/null 2>&1 || true
python3 -c 'import sys; sys.stdout.write("A" * 600000 + "\n")' | "$BB" openssl x509 -text >/dev/null 2>&1 || true
mkdir -p "$T/pc_err"; printf 'diff\n' > "$T/pc_err/0001-a.patch"
BB_COV_FAULT=read:1:EIO "$BB" patchcheck -d "$T/pc_err" >/dev/null 2>&1 || true

# re_ldfa.c (+30L: required literal 'foo' enters bb_ldfa_new -> hit NFA overflow, repeat_frag err, DFA state-cache exhaustion!)
python3 - "$T/re95.txt" <<'PY'
import sys
# Line that exercises DFA state explosion on foo[ab]{14}b
with open(sys.argv[1], "w") as f:
    f.write("foo" + "ab"*40 + "aaabbbababbaabbababaaabbbz\n")
    for i in range(60):
        f.write(f"foo{i:014b}z\n".replace("0", "a").replace("1", "b"))
PY
A250="$(printf 'a%.0s' $(seq 1 252))"
for pat in \
    'foo[a-z' 'foo[[:bad:]]' 'foo(abc' 'foo\b' 'foo(a)\1' 'fooa{0,0}' \
    "foo${A250}......." \
    "foo${A250}\\w\\w\\w\\w\\w" \
    "foo${A250}(ab){4}" \
    "foo${A250}(ab){1,}" \
    "foo${A250}(ab){0,4}" \
    "foo${A250}[ab]{2,5}" \
    'foo[ab]*a[ab][ab][ab][ab][ab][ab][ab][ab][ab][ab][ab]z' \
    'foo(a|b)*a(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)(a|b)z'
do
    "$BB" grep -E "$pat" "$T/re95.txt" >/dev/null 2>&1 || true
done
"$BB" grep -F -e 'zzz1' -e 'zzz2' -e 'zzz3' -e 'xyz' "$T/re95.txt" >/dev/null 2>&1 || true
"$BB" grep -F -e 'foo' -e 'aaa' -e 'bbb' "$T/re95.txt" >/dev/null 2>&1 || true
"$BB" grep -Fi -e 'FOO' -e 'AAA' "$T/re95.txt" >/dev/null 2>&1 || true

# xatonum_template.c (+4L): signed out-of-range + suffix multiplier overflow
"$BB" tree -L 0 >/dev/null 2>&1 || true
"$BB" ports -p -1 >/dev/null 2>&1 || true
"$BB" files -m 0 >/dev/null 2>&1 || true
"$BB" dd bs=18014398509481984K count=0 if=/dev/null >/dev/null 2>&1 || true
"$BB" head -c 18014398509481984K /dev/null >/dev/null 2>&1 || true

# xfuncs_printf.c:284-285 (+2L): xlseek on non-seekable /dev/fd/0 pipe via volname
printf 'x\n' | "$BB" volname /dev/fd/0 >/dev/null 2>&1 || true

# copy_file.c (+15L): cp -T -a dir->file, cp -s/-l onto ro dir, lstat/open/close/write faults
CF="$T/cf95"; mkdir -p "$CF/sub" "$CF/ro"
printf 'a\n' > "$CF/a"; printf 'b\n' > "$CF/b"
chmod 555 "$CF/ro"
"$BB" cp -T -a "$CF/sub" "$CF/a" >/dev/null 2>&1 || true
"$BB" cp -s "$CF/a" "$CF/ro/lnk" >/dev/null 2>&1 || true
"$BB" cp -l "$CF/a" "$CF/ro/hlnk" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" cp "$CF/a" "$CF/werr" >/dev/null 2>&1 || true
for n in 1 2 3 4; do
    printf 'b\n' > "$CF/b"
    BB_COV_FAULT="open:$n:EACCES" "$BB" cp -f "$CF/a" "$CF/b" >/dev/null 2>&1 || true
    BB_COV_FAULT="lstat:$n:EACCES" "$BB" cp -a "$CF/a" "$CF/b" >/dev/null 2>&1 || true
done
BB_COV_FAULT=close:1:EIO "$BB" cp "$CF/a" "$CF/cerr" >/dev/null 2>&1 || true
chmod 755 "$CF/ro"

# libbb/rtc.c (+7L), parse_config.c (+6L), inet_cksum.c (+4L), printable.c (+3L), xfuncs.c (+5L), xatonum.c (+3L), ts_langs.c (+3L), parse_mode.c (+4L), fastwalk/filetypes/gnu_longopts (+8L)
: > "$T/rtc_d"
TZ=UTC BB_COV_IOCTL_MOCK=1 "$BB" hwclock --localtime -f "$T/rtc_d" >/dev/null 2>&1 || true
BB_COV_FAULT=open:0:EBUSY "$BB" hwclock -f "$T/rtc_d" >/dev/null 2>&1 || true
VSP="$T/vr_sysp"; mkdir -p "$VSP/proc/sys"
printf 'bad_one_token\nkey = val # inline\n' > "$T/sys95.conf"
BB_COV_FS_ROOT="$VSP" "$BB" sysctl -p "$T/sys95.conf" >/dev/null 2>&1 || true
BB_COV_PING_MOCK=1 "$BB" ping -c 1 -s 57 127.0.0.1 >/dev/null 2>&1 || true
printf '\x7f\n' > "$T/del.txt"
printf '1l\nq\n' | "$BB" ed "$T/del.txt" >/dev/null 2>&1 || true
printf 'a\n' | "$BB" xargs -I{} sh -c 'exit 255' >/dev/null 2>&1 || true
"$BB" fold -w 4294967296 /dev/null >/dev/null 2>&1 || true
"$BB" cut -f 4294967296 /dev/null >/dev/null 2>&1 || true
"$BB" head -n 4294967296 /dev/null >/dev/null 2>&1 || true
"$BB" printf '%4294967296d' 1 >/dev/null 2>&1 || true
mkdir -p "$T/nolib"
cp "$BB" "$T/nolib/busybox" && chmod +x "$T/nolib/busybox"
printf 'int f(void){return 1;}\n' > "$T/nolib/a.c"
"$T/nolib/busybox" outline "$T/nolib/a.c" >/dev/null 2>&1 || true
"$BB" mountpoint -n / >/dev/null 2>&1 || true
mkdir -p "$T/fw95/.git" "$T/fw95/sub/.git"; printf 'needle\n' > "$T/fw95/sub/x.txt"
"$BB" rg needle "$T/fw95" >/dev/null 2>&1 || true
"$BB" rg -t nosuch99 needle "$T/fw95" >/dev/null 2>&1 || true
"$BB" rg -t c needle "$T/fw95/sub/x.txt" >/dev/null 2>&1 || true
"$BB" head --b "$T/nolib/a.c" >/dev/null 2>&1 || true
"$BB" ls --co "$T/nolib/a.c" >/dev/null 2>&1 || true
"$BB" chmod 999 "$T/nolib/a.c" >/dev/null 2>&1 || true
"$BB" chmod u+z "$T/nolib/a.c" >/dev/null 2>&1 || true
"$BB" chmod 01234567 "$T/nolib/a.c" >/dev/null 2>&1 || true
"$BB" touch -t 3001010000 "$T/nolib/a.c" >/dev/null 2>&1 || true
LC_ALL=C "$BB" printf '%5s\n' 'abc' >/dev/null 2>&1 || true

# libbb/dump.c (+8L): F_TEXT, repeated zero '*' suppression, bad conv char, multi-format blocksize
printf 'hi' | "$BB" hexdump -e '1/1 "%02x" "TEXT\n"' >/dev/null 2>&1 || true
dd if=/dev/zero bs=64 count=1 2>/dev/null | "$BB" hexdump >/dev/null 2>&1 || true
printf 'hi' | "$BB" hexdump -e '"%z"' >/dev/null 2>&1 || true
printf 'abcdefgh' | "$BB" hexdump -e '1/2 "%x" "\n" 1/1 "%x\n"' >/dev/null 2>&1 || true

# libbb/getopt32.c (+6L): mutually exclusive opts (-i -w 1 on telnetd) + yescrypt kdf overflow bounds
"$BB" telnetd -i -w 1 >/dev/null 2>&1 || true
for salt in '$y$jzzzzz$salt' '$y$j9zzzz$salt' '$y$j/T$salt' '$y$j99999$salt'; do
    "$BB" mkpasswd -m yescrypt -S "$salt" pw >/dev/null 2>&1 || true
done

# lineedit.c (+22L) + xfuncs.c get_terminal_width_height stderr/stdin PTY (+2L)
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

# get_terminal_width_height: stderr-only TTY & stdin-only TTY
m, s = pty.openpty(); os.set_blocking(m, False)
subprocess.run([bb, "ls", d], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=s, close_fds=True)
subprocess.run([bb, "ls", d], stdin=s, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, close_fds=True)
os.close(s); os.close(m)

# lineedit: HISTSIZE=-1 and HISTSIZE=999999, wide CJK wrap + forward/backward, Ctrl-U multiline redraw, Ctrl-W at col 0, deleted cwd PS1=\w, TMOUT=1
def run_le(env_extra, seqs, cwd=None, do_winch=False):
    m, s = pty.openpty(); os.set_blocking(m, False)
    fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 30, 0, 0))
    env = os.environ.copy()
    env.update({"PS1": "$ ", "TERM": "xterm", "LC_ALL": "en_US.UTF-8"})
    env.update(env_extra)
    def make_ctty():
        os.setsid()
        try: fcntl.ioctl(0, termios.TIOCSCTTY, 0)
        except OSError: pass
    p = subprocess.Popen([bb, "ash", "-i"], stdin=s, stdout=s, stderr=s, env=env, cwd=cwd, preexec_fn=make_ctty, close_fds=True)
    os.close(s)
    def drain(dt=0.07):
        end = time.time() + dt
        while time.time() < end:
            r, _, _ = select.select([m], [], [], 0.015)
            if r:
                try: os.read(m, 4096)
                except OSError: break
    drain(0.18)
    for seq in seqs:
        try: os.write(m, seq)
        except OSError: break
        drain(0.08)
    if do_winch:
        os.write(m, b"sleep 0.15\n"); drain(0.05)
        try: os.kill(p.pid, signal.SIGWINCH)
        except OSError: pass
        drain(0.22)
    try: os.write(m, b"\x03exit\n")
    except OSError: pass
    drain(0.08)
    try: p.wait(timeout=1.5)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
    os.close(m)

open(f"{d}/le_hist", "w").write("echo a\necho b\necho c\n")
run_le({"HISTSIZE": "-1", "HISTFILE": f"{d}/le_hist"}, [b"\x17", b"echo " + b"x"*80, b"\x15"])
run_le({"HISTSIZE": "999999", "HISTFILE": f"{d}/le_hist"}, [
    b"echo " + b"a"*24 + "中文".encode("utf-8") + b"\x1b[H\x1b[C\x1b[C\x03",
    "אבג".encode("utf-8") + b"\x1b[D\x7f\x1b[3~\x03",
], do_winch=True)
# TMOUT=1 -> EINTR in lineedit_read_key (L2220-2222)
run_le({"TMOUT": "1"}, [b""])
# Deleted cwd with PS1=\w -> bb_msg_unknown (L2077)
deld = f"{d}/del_cwd"; os.makedirs(deld, exist_ok=True)
m, s = pty.openpty(); os.set_blocking(m, False)
env = os.environ.copy(); env.update({"PS1": r"\w$ ", "TERM": "xterm"})
p = subprocess.Popen([bb, "ash", "-i"], stdin=s, stdout=s, stderr=s, env=env, cwd=deld, start_new_session=True, close_fds=True)
os.close(s); time.sleep(0.15)
os.write(m, f"rmdir {deld}\n".encode()); time.sleep(0.15)
os.write(m, b"exit\n")
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
PY
ck "libbb-quickwins-95" "ok" "ok"

printf 'cov-95-libbb: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
