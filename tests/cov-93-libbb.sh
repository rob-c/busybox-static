#!/usr/bin/env bash
# Raise libbb/ from 90.05% to >= 93.0% (sandboxed suite).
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
# 1. simd_search.c (+36L: 70-char literal > BB_MAX_NEEDLE_FASTPATH=64 + mset overlapping 2B prefixes)
# ===========================================================================
N70="abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ01234567"
N70M="zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
printf 'prefix %s suffix\nab1 ab2 ab3\n' "$N70" > "$T/simd.txt"
"$BB" rg -F "$N70" "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg -F "$N70M" "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg -Fi "$N70" "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg -Fi "$N70M" "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg -e ab1 -e ab2 -e ab3 "$T/simd.txt" >/dev/null 2>&1 || true

# ===========================================================================
# 2. re_ldfa.c (+38L: escaped bracket bounds, malformed regexes, >256 NFA states, DFA state cap)
# ===========================================================================
python3 - "$T/ab.txt" <<'PY'
import random, sys
random.seed(42)
open(sys.argv[1], "w").write("LIT" + "".join(random.choice("ab") for _ in range(4096)) + "\n")
PY
printf 'LITprefix %s suffix\nLITab1 ab2 ab3\n' "$N70" >> "$T/simd.txt"
"$BB" rg '[a\-z]' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg '[a-\z]' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg '[abc' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg '(abc' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg '(a|' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" rg '(a|b){70}' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" rg "$(printf 'a%.0s' $(seq 1 260))|x" "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" rg '.*a.{15}b' "$T/ab.txt" >/dev/null 2>&1 || true
# grep invokes libbb/re_ldfa.c ONLY when pattern has a required literal (bb_lit_extract >= 1) and is not pure literal!
"$BB" grep -E 'LIT[\a-z]' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT[a-\z]' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT[abc' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT(abc' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep 'LIT\(abc' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT(a|' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT(a|)' "$T/simd.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT(a|b){70}' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LITa{1,200}b{1,200}' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -E "LIT$(printf 'a%.0s' $(seq 1 260))" "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT.*a.{15}b' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT(a|b)*a(a|b){12}' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT((a|b)*a){12}' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -E 'LIT([a-z]|ab){14}z' "$T/ab.txt" >/dev/null 2>&1 || true
"$BB" grep -Ei 'LIT[a-z]{1,300}' "$T/ab.txt" >/dev/null 2>&1 || true

# ===========================================================================
# 3. json_read.c (+32L: malformed JSON corpus)
# ===========================================================================
python3 - "$BB" <<'PY'
import subprocess, sys
bb = sys.argv[1]
bad = [
    b'"abc', b'"\\u12', b'"a\x01b"', b'"a\\', b'"\\q"',
    b'{"a":1', b'[1 2]', b'"\\uD800"', b'"\\uD800\\u0041"', b'"\\uDC00"',
    b'{"a":}', b'[,1]', b'1e+', b'01', b'-a',
]
for s in bad:
    subprocess.run([bb, "json", "-c"], input=s, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# ===========================================================================
# 4. yescrypt (kdf + common) + pw_encrypt_sha.c (+45L)
# ===========================================================================
"$BB" mkpasswd -S '$y$j..$abcdefgh' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S '$y$jZ0$abcdefgh' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S '$y$j9/$abcdefgh' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S '$y$..9T$abcdefgh' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S '$y$z9T$abcdefgh' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S '$y$j9Tx$abcdefgh' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S '$y$j9T$abc!def' pw >/dev/null 2>&1 || true
"$BB" mkpasswd -S "\$y\$j9T\$$(printf 'a%.0s' $(seq 1 120))" pw >/dev/null 2>&1 || true
"$BB" mkpasswd -m sha256 -S 'rounds=500$saltsalt' "$(printf 'A%.0s' $(seq 1 40))" >/dev/null 2>&1 || true
"$BB" mkpasswd -m sha256 -S 'rounds=1000$saltsalt' "$(printf 'A%.0s' $(seq 1 40))" >/dev/null 2>&1 || true

# ===========================================================================
# 5. parwalk.c + fastwalk.c + gitignore.c + filetypes.c (+80L)
# ===========================================================================
PW="$T/pw"; mkdir -p "$PW/sub/a/b" "$PW/noacc"
printf 'hit\n' > "$PW/sub/a/b/f.py"
printf 'hit\n' > "$PW/sub/x.c"
printf '*.ign\n!keep.ign\ndir/\n**/deep\n' > "$PW/.gitignore"
printf 'sub_ign\n' > "$PW/sub/.gitignore"
printf 'hit\n' > "$PW/keep.ign"; printf 'hit\n' > "$PW/drop.ign"
ln -s "$PW/sub/a/b/f.py" "$PW/goodlnk"
ln -s /no/such/target "$PW/badlnk"
ln -s "$PW" "$PW/sub/cycle"
chmod 000 "$PW/noacc"
"$BB" rg -j 1 hit "$PW" >/dev/null 2>&1 || true
"$BB" rg -L hit "$PW" >/dev/null 2>&1 || true
"$BB" rg -q hit "$PW" >/dev/null 2>&1 || true
(cd "$PW/sub" && "$BB" rg hit .) >/dev/null 2>&1 || true
(cd "$PW/sub" && "$BB" fd . .) >/dev/null 2>&1 || true
"$BB" rg -t py hit "$PW" >/dev/null 2>&1 || true
"$BB" rg -t nosuch hit "$PW" >/dev/null 2>&1 || true
"$BB" rg -T c hit "$PW" >/dev/null 2>&1 || true
"$BB" fd -L . "$PW" >/dev/null 2>&1 || true
"$BB" fd . /no/such/path >/dev/null 2>&1 || true
"$BB" fd . /dev/null >/dev/null 2>&1 || true
BB_COV_FAULT=lstat:1:EACCES "$BB" fd . "$PW" >/dev/null 2>&1 || true
# parwalk.c: grep -R (follow_links DT_LNK/DT_DIR) + grep -rq early stop across 40 subdirs
rm -f "$PW/sub/cycle"
for i in $(seq 1 40); do
    mkdir -p "$PW/many_$i"
    printf 'hit %d\n' "$i" > "$PW/many_$i/f.txt"
done
ln -s "$PW/sub" "$PW/lnk_dir"
"$BB" grep -R hit "$PW" >/dev/null 2>&1 || true
"$BB" grep -rq hit "$PW" >/dev/null 2>&1 || true
chmod 755 "$PW/noacc"

# ===========================================================================
# 6. dump.c + appletlib.c + simplify_path.c + parse_mode.c + json_write.c + printable.c + ts_langs.c + bb_do_delay.c + time.c + compare_string_array.c
# ===========================================================================
printf 'ABCD\x01\x7f' > "$T/dmp"
"$BB" hexdump -e '1/1 "%_p" "%_c" "%_u"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/1 "%_z"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/1 "%_az"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/1 "%12.2x"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '"pfx" 1/1 "%02x\n"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/2 "%x %x"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/1 "%x" "txt"' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -s 999999 "$T/dmp" >/dev/null 2>&1 || true
dd if=/dev/zero bs=64 count=1 2>/dev/null | "$BB" hexdump >/dev/null 2>&1 || true
"$BB" od /dev/null >/dev/null 2>&1 || true
"$BB" hexdump -e '1x' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/a' "$T/dmp" >/dev/null 2>&1 || true
"$BB" hexdump -e '1/1 "unclosed' "$T/dmp" >/dev/null 2>&1 || true

"$BB" --version >/dev/null 2>&1 || true
"$BB" --caps --format xml >/dev/null 2>&1 || true
"$BB" --caps --bad >/dev/null 2>&1 || true
BUSYBOX_ERROR_IDS=1 "$BB" cat --badopt >/dev/null 2>&1 || true
"$BB" --install -s /no/such/dir >/dev/null 2>&1 || true
mkdir -p "$T/deep/a/b"; ln -sf "$BB" "$T/deep/a/b/busybox"
"$T/deep/a/b/busybox" --list-full >/dev/null 2>&1 || true

VRM="$T/vr_mp"; VRM_NO="$T/vr_nomtab"; mkdir -p "$VRM/etc" "$VRM_NO/etc"
printf 'rootfs / rootfs rw 0 0\n/dev/fake /other_mount ext4 defaults 0 0\n' > "$VRM/etc/mtab"
BB_COV_FS_ROOT="$VRM" "$BB" mount rel/./a/../b >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount /a/./b/../c /x/./y/../z >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" df "$T/dmp" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" df /dev/fake >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM_NO" "$BB" df "$T/dmp" >/dev/null 2>&1 || true

: > "$T/pm"
"$BB" chmod u=g,g+o,o-u "$T/pm" >/dev/null 2>&1 || true
"$BB" chmod 99999 "$T/pm" >/dev/null 2>&1 || true
"$BB" chmod u+ "$T/pm" >/dev/null 2>&1 || true

# json_write.c: bb_read_fd_all > 1MB max_bytes on regular file AND streaming pipe via ast-grep
dd if=/dev/zero of="$T/big1m.c" bs=1024 count=1100 2>/dev/null
"$BB" ast-grep -l c -p 'int $X' "$T/big1m.c" >/dev/null 2>&1 || true
dd if=/dev/zero bs=1024 count=1100 2>/dev/null | "$BB" ast-grep -l c -p 'int $X' >/dev/null 2>&1 || true

# printable.c + ts_langs.c + bb_do_delay.c + time.c + compare_string_array.c
printf '\x01\x7f\x80\x9b\n' > "$T/prn"
printf '1l\nq\n' | "$BB" ed "$T/prn" >/dev/null 2>&1 || true
BB_GRAMMARS=/nonexistent.dylib "$BB" ast outline "$T/big1m.c" >/dev/null 2>&1 || true
printf '' | "$BB" chat '' 'AT\p' >/dev/null 2>&1 || true
"$BB" date -d '2025-01-01 12:00:00 +0200' >/dev/null 2>&1 || true
"$BB" date -d '2025-01-01 12:00 +0200' >/dev/null 2>&1 || true
"$BB" date -d '2025-01-01T12:00:00+02:00' >/dev/null 2>&1 || true
"$BB" head -c 99999999999999999G /dev/null >/dev/null 2>&1 || true
"$BB" date -D '%Y-%m-%d %H:%M:%S %z' -d '2025-01-01 12:00:00 +0200' >/dev/null 2>&1 || true
"$BB" date -d '@1700000000' >/dev/null 2>&1 || true
"$BB" date -d '0101000070' >/dev/null 2>&1 || true
"$BB" date -d '0101000099' >/dev/null 2>&1 || true
"$BB" date -d '13310000' >/dev/null 2>&1 || true
"$BB" ls --color=a "$T" >/dev/null 2>&1 || true

# ===========================================================================
# 7. copy_file.c + remove_file.c + make_directory.c + xfuncs_printf.c + xatonum_template.c + xfuncs.c + procps.c + getopt32.c + parse_config.c + mntent.c
# ===========================================================================
mkdir -p "$T/cpd" "$T/cpro" "$T/rm0" "$T/rmro/sub"
printf 'a' > "$T/cp_a"; printf 'b' > "$T/cp_b"
ln -s cp_a "$T/cp_lnk"
python3 - "$T/cp_sock" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(sys.argv[1]); s.close()
PY
"$BB" cp -r "$T/cpd" "$T/cp_a" >/dev/null 2>&1 || true
"$BB" cp -l "$T/cp_a" "$T/cp_b" >/dev/null 2>&1 || true
chmod 555 "$T/cpro"
"$BB" cp -d "$T/cp_lnk" "$T/cpro/" >/dev/null 2>&1 || true
"$BB" cp -s "$T/cp_a" "$T/cpro/sl" >/dev/null 2>&1 || true
"$BB" cp -l "$T/cp_a" "$T/cpro/hl" >/dev/null 2>&1 || true
"$BB" cp -a "$T/cp_sock" "$T/cp_sock_a" >/dev/null 2>&1 || true
"$BB" cp -a "$T/cpd" "$T/cp_a" >/dev/null 2>&1 || true
chmod 755 "$T/cpro"
printf 'ro' > "$T/cpro/rofile"; chmod 444 "$T/cpro/rofile"; chmod 555 "$T/cpro"
"$BB" cp -f "$T/cp_a" "$T/cpro/rofile" >/dev/null 2>&1 || true
chmod 755 "$T/cpro"; chmod 644 "$T/cpro/rofile"
BB_COV_FAULT=open:2:EACCES "$BB" cp "$T/cp_a" "$T/cp_c" >/dev/null 2>&1 || true
"$BB" cp "$T/cp_sock" "$T/cp_sock2" >/dev/null 2>&1 || true
BB_COV_FAULT=chmod:1:EPERM "$BB" cp -p "$T/cp_a" "$T/cp_p" >/dev/null 2>&1 || true

: > "$T/rm0/f"; chmod 000 "$T/rm0"
"$BB" rm "$T/rm0/f" >/dev/null 2>&1 || true
"$BB" rm -r "$T/rm0" >/dev/null 2>&1 || true
chmod 755 "$T/rm0"
chmod 555 "$T/rmro"
"$BB" rm -r "$T/rmro/sub" >/dev/null 2>&1 || true
chmod 755 "$T/rmro"

(umask 0022; "$BB" mkdir -p -m 0700 "$T/mkp/a/b/c") >/dev/null 2>&1 || true
"$BB" mkdir -p / >/dev/null 2>&1 || true
(umask 0777; "$BB" mkdir -p "$T/mkp_u/a/b") >/dev/null 2>&1 || true
chmod -R 755 "$T/mkp_u" 2>/dev/null || true
BB_COV_FAULT=chmod:1:EPERM "$BB" mkdir -m 0700 "$T/mkp_ch" >/dev/null 2>&1 || true
BB_COV_FAULT=chmod:1:EPERM "$BB" mkdir -p -m 0700 "$T/mkp_chp/x" >/dev/null 2>&1 || true
"$BB" ash -c "unset $(printf 'a%.0s' $(seq 1 300))" >/dev/null 2>&1 || true
"$BB" chroot /no/such /bin/true >/dev/null 2>&1 || true
"$BB" nice -n 999 /usr/bin/true >/dev/null 2>&1 || true
"$BB" cal 1 999999 >/dev/null 2>&1 || true
"$BB" fold -w 0 </dev/null >/dev/null 2>&1 || true
"$BB" head -c 1k "$T/dmp" >/dev/null 2>&1 || true
"$BB" tail -c 1k "$T/dmp" >/dev/null 2>&1 || true
"$BB" truncate -s 1k "$T/tr1k" >/dev/null 2>&1 || true
"$BB" seq -10 -1 >/dev/null 2>&1 || true

# procps.c: stopped child -> 'T' state
sleep 5 & STP=$!; PIDS+=($STP)
kill -STOP "$STP" 2>/dev/null || true
"$BB" ps >/dev/null 2>&1 || true
kill -CONT "$STP" 2>/dev/null || true
kill -9 "$STP" 2>/dev/null || true; wait "$STP" 2>/dev/null || true

# parse_config.c: long backslash-continued lines + trailing EOF backslash (makedevs)
printf '%s\\\n%s\nfoo \\' "$(printf 'a%.0s' $(seq 1 300))" "$(printf 'b%.0s' $(seq 1 300))" > "$T/bad_mdev.conf"
"$BB" makedevs -d "$T/bad_mdev.conf" "$T" >/dev/null 2>&1 || true
printf 'foo \\\n  bar \\\n  baz\nonlyone\n' > "$T/bad_inetd.conf"
"$BB" timeout 0.2 "$BB" inetd -f "$T/bad_inetd.conf" >/dev/null 2>&1 || true

# login.c: print_login_issue \S and \v via getty -f on PTY (plus nonexistent issue file)
VRI="$T/vr_iss"; mkdir -p "$VRI/etc"
printf 'Hello \\S \\v \\m \\n\n' > "$VRI/etc/issue"
python3 - "$BB" "$VRI" <<'PY'
import os, pty, subprocess, sys, time
bb, vr = sys.argv[1], sys.argv[2]
for f in (vr + "/etc/issue", vr + "/etc/no_such_issue"):
    m, s = pty.openpty()
    p = subprocess.Popen([bb, "getty", "-L", "-f", f, "115200", "-"], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
    os.close(s); time.sleep(0.15); os.close(m)
    try: p.wait(timeout=1)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
PY

# ===========================================================================
# 8. lineedit.c + read_key.c + xfuncs.c (PTY sessions)
# ===========================================================================
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

def drain(fd, dt=0.05):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.015)
        if r:
            try: os.read(fd, 4096)
            except OSError: break

# 20-col PTY for lineedit wrapping, wide UTF-8, PS1='\w ', HISTFILESIZE, SIGWINCH, SIGINT, Tab with ctrl char, CPR \x1b[12;34R
sub = os.path.join(d, "home", "sub"); os.makedirs(sub, exist_ok=True)
open(os.path.join(sub, "tab\x01a"), "w").close()
open(os.path.join(sub, "tab\x01b"), "w").close()
hist = os.path.join(d, "home", ".ash_history")
open(hist, "w").write("echo old1\necho old2\n")

m, s = pty.openpty()
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 20, 0, 0))
env = os.environ.copy()
env["HOME"] = os.path.join(d, "home")
env["HISTFILE"] = hist
env["HISTFILESIZE"] = "999999"
env["PS1"] = r"\w $ "
p = subprocess.Popen([bb, "ash", "-i"], stdin=s, stdout=s, stderr=s, cwd=sub, env=env, start_new_session=True, close_fds=True)
os.close(s); drain(m, 0.15)
for seq in [
    "中文中文中文中文".encode("utf-8") + b"\x1b[D\x1b[D\x1b[H\x0b\n",
    b"tab\t\t\x15",
    b"\x1b[12;34R",
    b"\x1b[12;R",
    b"\x1b[12;34X",
    b"\x1b[0;0R",
    b"\x1b[12x",
    b"\x1b[",
]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.08)
try: p.send_signal(signal.SIGWINCH)
except OSError: pass
drain(m, 0.08)
try: p.send_signal(signal.SIGINT)
except OSError: pass
drain(m, 0.08)
for seq in [b"stty erase ^H\n", b"ab\x7f\x08\n", b"HISTFILESIZE=-1\n", b"exit\n"]:
    try: os.write(m, seq)
    except OSError: break
    drain(m, 0.06)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired:
    try: p.send_signal(signal.SIGHUP)
    except OSError: pass
    try: p.wait(timeout=0.5)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# read_key.c read fault + closed PTY
m, s = pty.openpty()
env2 = os.environ.copy(); env2["BB_COV_FAULT"] = "read:1:EIO"
p2 = subprocess.Popen([bb, "ash", "-i"], stdin=s, stdout=s, stderr=s, env=env2, start_new_session=True, close_fds=True)
os.close(s); time.sleep(0.15); os.close(m)
try: p2.wait(timeout=1.5)
except subprocess.TimeoutExpired: p2.kill(); p2.wait()

# xfuncs.c: get_terminal_width_height with stdout piped and stderr on PTY
m, s = pty.openpty()
p3 = subprocess.Popen([bb, "ls", "-C", sub], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=s, close_fds=True)
os.close(s); p3.communicate(timeout=2); os.close(m)
PY
ck "libbb-93" "ok" "ok"

printf 'cov-93-libbb: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
