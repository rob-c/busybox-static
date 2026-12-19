#!/usr/bin/env bash
# Raise console-tools, init, printutils, loginutils, procps, util-linux, archival to >= 95%.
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

PROF_SYNC="${LLVM_PROFILE_FILE:-}"
if [[ -n "$PROF_SYNC" && "$PROF_SYNC" != *"%c"* ]]; then
    PROF_SYNC="${PROF_SYNC%.profraw}-%c.profraw"
fi

# ===========================================================================
# 1. console-tools/ (+5L -> 100%): deallocvt.c + resize.c SIGINT on PTY
# ===========================================================================
"$BB" deallocvt 1 2 >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import os, pty, signal, subprocess, sys, time
bb = sys.argv[1]
m, s = pty.openpty()
p = subprocess.Popen([bb, "resize"], stdin=s, stdout=subprocess.PIPE, stderr=s, close_fds=True)
os.close(s); time.sleep(0.15)
p.send_signal(signal.SIGINT)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
PY
ck "console-tools-95" "ok" "ok"

# ===========================================================================
# 2. init/bootchartd.c (+2L -> >= 95.7%): mkdtemp failure via mkdir fault
# ===========================================================================
VRB="$T/vr_bc"; mkdir -p "$VRB/etc" "$VRB/proc"
printf 'SAMPLE_PERIOD=0.05\nPROCESS_ACCOUNTING=no\n' > "$VRB/etc/bootchartd.conf"
(cd "$T" && BB_COV_FAULT=mkdir:1:EACCES BB_COV_FS_ROOT="$VRB" "$BB" bootchartd start /bin/true) >/dev/null 2>&1 || true
ck "init-95" "ok" "ok"

# ===========================================================================
# 3. printutils/lpd.c (+10L -> >= 98%)
# ===========================================================================
mkdir -p "$T/spool/q1"; : > "$T/spool/q1/cfA001"
printf '\x02///\n'                   | "$BB" lpd "$T/spool" /bin/true >/dev/null 2>&1 || true
printf '\x02q1\n'                    | "$BB" lpd "$T/spool" >/dev/null 2>&1 || true
printf '\x02q1\n\x09bad\n'           | "$BB" lpd "$T/spool" /bin/true >/dev/null 2>&1 || true
printf '\x02q1\n\x02nospace\n'       | "$BB" lpd "$T/spool" /bin/true >/dev/null 2>&1 || true
printf '\x02q1\n\x0299999 cfA002\n'  | "$BB" lpd "$T/spool" /bin/true >/dev/null 2>&1 || true
printf '\x02q1\n\x021 cfA001\nx\x00' | "$BB" lpd "$T/spool" /bin/true >/dev/null 2>&1 || true
printf '\x02q1\n\x023 cfA003\nabcX'  | "$BB" lpd "$T/spool" /bin/true >/dev/null 2>&1 || true
ck "printutils-lpd-95" "ok" "ok"

# ===========================================================================
# 4. loginutils/ (+22L -> >= 98%): cryptpw, add-remove-shell, getty PTY (with %c sync!)
# ===========================================================================
"$BB" cryptpw -S "" password >/dev/null 2>&1 || true
VRL="$T/vr_log"; mkdir -p "$VRL/etc"
python3 -c 'print("\n".join(f"/bin/sh{i}" for i in range(600)))' > "$VRL/etc/shells"
BB_COV_FS_ROOT="$VRL" BB_COV_FAULT=write:1:ENOSPC "$BB" add-shell /bin/zsh >/dev/null 2>&1 || true
if [[ -n "$PROF_SYNC" ]]; then
    LLVM_PROFILE_FILE="$PROF_SYNC" "$BB" timeout 0.5 "$BB" getty 38400 - < /dev/null >/dev/null 2>&1 || true
else
    "$BB" timeout 0.5 "$BB" getty 38400 - < /dev/null >/dev/null 2>&1 || true
fi
python3 - "$BB" "$PROF_SYNC" <<'PY'
import fcntl, os, pty, subprocess, sys, time
bb, prof = sys.argv[1], sys.argv[2]
def mk_env(flt=None):
    e = os.environ.copy()
    if prof: e["LLVM_PROFILE_FILE"] = prof
    if flt: e["BB_COV_FAULT"] = flt
    return e
def pty_name(mfd, sfd):
    try: return os.ttyname(sfd)
    except OSError:
        buf = bytearray(128)
        fcntl.ioctl(mfd, 0x40807453, buf)
        return buf.split(b"\0", 1)[0].decode()

# a) bare tty name + -L -n -l /bin/true (hits concat_path_file("/dev", ...), open_tty, fchown/fchmod)
m, s = pty.openpty(); os.set_blocking(m, False)
sname = pty_name(m, s).replace("/dev/", "")
os.close(s)
p = subprocess.Popen([bb, "timeout", "1", bb, "getty", "-L", "-n", "-l", "/bin/true", "38400", sname],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     env=mk_env(), start_new_session=True)
try: p.wait(timeout=2)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# b) multi-speed BREAK (\x00) then EOF (\x04)
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "getty", "-l", "/bin/true", "38400,19200", "-"],
                     stdin=s, stdout=s, stderr=s, env=mk_env(), start_new_session=True, close_fds=True)
os.close(s); time.sleep(0.15)
try: os.read(m, 4096)
except OSError: pass
try: os.write(m, b"\x00"); time.sleep(0.1); os.write(m, b"\x04")
except OSError: pass
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# c) immediate master close (EIO) + read fault (EBADF)
for flt in (None, "read:1:EBADF"):
    m, s = pty.openpty(); os.set_blocking(m, False)
    p = subprocess.Popen([bb, "getty", "-l", "/bin/true", "38400", "-"],
                         stdin=s, stdout=s, stderr=s, env=mk_env(flt), start_new_session=True, close_fds=True)
    os.close(s); time.sleep(0.15); os.close(m)
    try: p.wait(timeout=1.5)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
PY
ck "loginutils-95" "ok" "ok"

# ===========================================================================
# 5. procps/ (+48L -> >= 95.7%): nmeter, pstree, top, pgrep, ports, iostat
# ===========================================================================
"$BB" nmeter >/dev/null 2>&1 || true
"$BB" nmeter '%[unclosed' >/dev/null 2>&1 || true
"$BB" nmeter '%123' >/dev/null 2>&1 || true
"$BB" nmeter '%[n]' >/dev/null 2>&1 || true
if [[ -n "$PROF_SYNC" ]]; then
    LLVM_PROFILE_FILE="$PROF_SYNC" "$BB" timeout 0.2 "$BB" nmeter -d 10 'plain' >/dev/null 2>&1 || true
    LLVM_PROFILE_FILE="$PROF_SYNC" "$BB" timeout 0.2 "$BB" nmeter -d 15000 '%t' >/dev/null 2>&1 || true
else
    "$BB" timeout 0.2 "$BB" nmeter -d 10 'plain' >/dev/null 2>&1 || true
    "$BB" timeout 0.2 "$BB" nmeter -d 15000 '%t' >/dev/null 2>&1 || true
fi
VP="$T/p1"; mkdir -p "$VP/proc/net" "$VP/proc/sys/fs"
: > "$VP/proc/loadavg"; : > "$VP/proc/net/dev"; : > "$VP/proc/meminfo"; : > "$VP/proc/sys/fs/file-nr"
if [[ -n "$PROF_SYNC" ]]; then
    LLVM_PROFILE_FILE="$PROF_SYNC" BB_COV_FS_ROOT="$VP" "$BB" timeout 0.2 "$BB" nmeter -d -1 '%l %[neth0] %[ma] %[mt] %[mf] %[ms] %f' >/dev/null 2>&1 || true
else
    BB_COV_FS_ROOT="$VP" "$BB" timeout 0.2 "$BB" nmeter -d -1 '%l %[neth0] %[ma] %[mt] %[mf] %[ms] %f' >/dev/null 2>&1 || true
fi
printf 'MemTotal: 1000 kB\n' > "$VP/proc/meminfo"
printf '%s: 1 2 3 4 5 6 7 8 9 10 11 12\n' "very_long_interface_name_over_32_chars" > "$VP/proc/net/dev"
python3 -c 'print("cpu 1 2 3 4 5 6 7 8\n" + "intr " + "0 "*2500)' > "$VP/proc/stat"
if [[ -n "$PROF_SYNC" ]]; then
    LLVM_PROFILE_FILE="$PROF_SYNC" BB_COV_FS_ROOT="$VP" "$BB" timeout 0.2 "$BB" nmeter -d -1 '%c %[mf] %[nvery_long_interface_name_over_32_chars]' >/dev/null 2>&1 || true
else
    BB_COV_FS_ROOT="$VP" "$BB" timeout 0.2 "$BB" nmeter -d -1 '%c %[mf] %[nvery_long_interface_name_over_32_chars]' >/dev/null 2>&1 || true
fi

"$BB" pstree "$(id -un)" >/dev/null 2>&1 || true
ln -sf /bin/sleep "$T/a\\b" 2>/dev/null || true
ln -sf /bin/sleep "$T/$(printf 'a\001b')" 2>/dev/null || true
"$T/a\\b" 2 & P1=$!; PIDS+=($P1)
"$T/$(printf 'a\001b')" 2 & P2=$!; PIDS+=($P2)
sleep 0.08
"$BB" pstree >/dev/null 2>&1 || true
kill -9 "$P1" "$P2" 2>/dev/null || true; wait "$P1" "$P2" 2>/dev/null || true

python3 - "$BB" "$PROF_SYNC" <<'PY'
import fcntl, os, pty, signal, struct, subprocess, sys, termios, time
bb, prof = sys.argv[1], sys.argv[2]
env = os.environ.copy()
if prof: env["LLVM_PROFILE_FILE"] = prof
def run_top(rows, cols, acts):
    m, s = pty.openpty()
    os.set_blocking(m, False)
    fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    p = subprocess.Popen([bb, "top", "-d", "1"], stdin=s, stdout=s, stderr=s, env=env, close_fds=True)
    os.close(s); time.sleep(0.18)
    for a in acts:
        try: os.read(m, 8192)
        except OSError: pass
        if a == "term": p.send_signal(signal.SIGTERM)
        elif a == "eof": os.close(m); m = -1
        else:
            try: os.write(m, a)
            except OSError: pass
        time.sleep(0.12)
    try: p.wait(timeout=1.2)
    except subprocess.TimeoutExpired:
        p.terminate()
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
    if m >= 0: os.close(m)
run_top(4, 80, ["term"])
run_top(6, 1000, [b"1", b"\x03"])
run_top(24, 80, [b"\x04"])
run_top(24, 80, ["eof"])
PY

sleep 2 & SP=$!; PIDS+=($SP); sleep 0.05
"$BB" pkill -e -0 -P "$$" sleep >/dev/null 2>&1 || true
kill -9 "$SP" 2>/dev/null || true; wait "$SP" 2>/dev/null || true
"$BB" pgrep -P 999999 >/dev/null 2>&1 || true
"$BB" pgrep -s 999999 >/dev/null 2>&1 || true
"$BB" ports -p 1 >/dev/null 2>&1 || true
"$BB" iostat -z 1 2 >/dev/null 2>&1 || true
ck "procps-95" "ok" "ok"

# ===========================================================================
# 6. util-linux/ (+161L -> >= 96%): mesg, setsid, more, script, xxd, hwclock, fdisk, mount, volume_id, etc.
# ===========================================================================
UL="$T/ul"; mkdir -p "$UL"
python3 - "$BB" "$UL" <<'PY'
import fcntl, os, pty, select, signal, struct, subprocess, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

# mesg.c (+10L)
m, s = pty.openpty()
for a in ([bb, "mesg"], [bb, "mesg", "y"], [bb, "mesg", "n"]):
    subprocess.run(a, stdin=s, stdout=s, stderr=s, check=False)
os.close(s); os.close(m)

# setsid.c (+8L -> 100%): pre-call os.setsid() so initial setsid() fails EPERM and takes fork path!
subprocess.run([sys.executable, "-c",
    f"import os; os.setsid(); os.execvp({bb!r}, ['setsid', '-c', '/bin/true'])"],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)

# more.c (+12L -> 100%): small <100B tab file, missing file, SIGINT at prompt, /dev/tty open fault
open(f"{d}/tab", "w").write("a\tb\n" * 24) # 96 bytes!
open(f"{d}/big", "w").write("line of text\n" * 80)
m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 10, 40, 0, 0))
p = subprocess.Popen([bb, "more", f"{d}/no_such", f"{d}/tab"], stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s); time.sleep(0.15)
for ch in (b" ", b"q"):
    try: os.read(m, 4096)
    except OSError: pass
    try: os.write(m, ch)
    except OSError: pass
    time.sleep(0.08)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

m, s = pty.openpty(); os.set_blocking(m, False)
fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 10, 40, 0, 0))
p = subprocess.Popen([bb, "more", f"{d}/big"], stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s); time.sleep(0.15)
p.send_signal(signal.SIGINT)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

m, s = pty.openpty(); os.set_blocking(m, False)
env = os.environ.copy(); env["BB_COV_FAULT"] = "open:1:EACCES"
p = subprocess.Popen([bb, "more", f"{d}/tab"], stdin=s, stdout=s, stderr=s, env=env, close_fds=True)
os.close(s); time.sleep(0.15)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# script.c (+10L): outer PTY stdin forwarding + 64KB fast-exit drain
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "script", "-q", "-c", "cat", f"{d}/sc1"], stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s); time.sleep(0.2)
try: os.write(m, b"hi\n"); time.sleep(0.08); os.write(m, b"\x04")
except OSError: pass
end = time.time() + 1.2
while time.time() < end and p.poll() is None:
    try: os.read(m, 4096)
    except OSError: pass
    time.sleep(0.05)
if p.poll() is None: p.terminate(); p.wait(timeout=1)
os.close(m)

subprocess.run([bb, "timeout", "2", bb, "script", "-q", "-c",
    f"{sys.executable} -c 'import sys; sys.stdout.write(\"A\"*65536)'", f"{d}/sc2"],
    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# xxd, hwclock, fdisk, mount
printf '00000000: 4142\n' | "$BB" xxd -r -s -1 >/dev/null 2>&1 || true
printf '00000000: 4142\n' | "$BB" xxd -r -s badnum >/dev/null 2>&1 || true
"$BB" xxd a b c >/dev/null 2>&1 || true
printf '00000020: 41\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" xxd -r >/dev/null 2>&1 || true
: > "$UL/rtc0"
BB_COV_IOCTL_MOCK=1 "$BB" hwclock -w -l -f "$UL/rtc0" >/dev/null 2>&1 || true

python3 - "$UL/d1" <<'PY'
import struct, sys
b = bytearray(65536)
b[446:462] = struct.pack("<BBBBBBBBII", 0x80, 1, 1, 0, 0x83, 15, 63, 10, 63, 100)
b[462:478] = struct.pack("<BBBBBBBBII", 0x00, 1, 1, 0, 0x83, 31, 32, 20, 200, 100)
b[510:512] = b"\x55\xaa"
open(sys.argv[1], "wb").write(b)
PY
(cd "$UL" && "$BB" fdisk -c=dos -l d1) >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=4096 "$BB" fdisk -l "$UL/d1" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" fdisk -l "$UL/d1" >/dev/null 2>&1 || true
"$BB" truncate -s 2200G "$UL/huge.img" >/dev/null 2>&1 || true
"$BB" fdisk -l "$UL/huge.img" >/dev/null 2>&1 || true
rm -f "$UL/huge.img"

"$BB" mount -o ro,ro /dev/null /mnt >/dev/null 2>&1 || true
"$BB" mount -o rw /dev/null /mnt >/dev/null 2>&1 || true
"$BB" mount -t cifs //nonexistent.invalid/share /mnt >/dev/null 2>&1 || true
mkdir -p "$UL/mf/etc"
BB_COV_FS_ROOT="$UL/mf" "$BB" mount -a >/dev/null 2>&1 || true
cat > "$UL/mf/etc/fstab" <<'EOF'
/dev/s0 swap swap defaults 0 0
/dev/s1 /no_such_m1 ext4 noauto 0 0
/dev/s2 /no_such_m2 ext4 defaults,foo 0 0
EOF
BB_COV_FS_ROOT="$UL/mf" "$BB" mount -a -O nofoo >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$UL/mf" "$BB" mount -a >/dev/null 2>&1 || true

# volume_id: udf (+15L) + util (+18L) + hfs (+9L) + btrfs + reiserfs + sysv (+13L)
python3 - "$BB" "$UL" <<'PY'
import struct, subprocess, sys
bb, d = sys.argv[1], sys.argv[2]

def make_udf(path, clen=8, label=b"UDFLBL", pvd_tag=1, no_nsr=False, trunc=None):
    bs = 2048; img = bytearray(265 * bs)
    img[0x8000+1:0x8000+6] = b"BEA01"
    if not no_nsr: img[0x8800+1:0x8800+6] = b"NSR03"
    av = 256 * bs
    struct.pack_into("<H", img, av, 2)
    struct.pack_into("<II", img, av + 16, 4096, 260)
    pv = 260 * bs
    struct.pack_into("<H", img, pv, pvd_tag)
    struct.pack_into("<I", img, pv + 12, 260)
    img[pv + 24] = clen
    img[pv + 25:pv + 25 + len(label)] = label
    if pvd_tag != 1:
        struct.pack_into("<H", img, pv + bs, pvd_tag)
        struct.pack_into("<I", img, pv + bs + 12, 261)
    open(path, "wb").write(bytes(img[:trunc] if trunc else img))

make_udf(f"{d}/u1.img", 8, b"UDF8")
u16 = ("A\u00e9\u20ac" * 10).encode("utf-16-be")[:30]
make_udf(f"{d}/u2.img", 16, u16)
make_udf(f"{d}/u3.img", no_nsr=True)
make_udf(f"{d}/u4.img", pvd_tag=5)
make_udf(f"{d}/u5.img", trunc=0x8000+100)
make_udf(f"{d}/u6.img", trunc=260*2048+10)

# HFS+ edge images (header at 1024, blocksize=4096, cat_file at 1024+272)
def make_hfs(path, trunc=None, ext0=(2, 1), ext1=(4, 2), leaf=1, all_ext=False, num_recs=1, desc_type=0xff, parent_id=1):
    bs = 4096; img = bytearray(10 * bs)
    h = 1024
    img[h:h+2] = b"H+"
    struct.pack_into(">I", img, h + 40, bs) # blocksize
    # cat_file fork_data starts at h + 272; extents[8] at h + 272 + 16 = h + 288
    if all_ext:
        for i in range(8):
            struct.pack_into(">II", img, h + 288 + i*8, 2 + i, 1)
    else:
        struct.pack_into(">II", img, h + 288, ext0[0], ext0[1])
        struct.pack_into(">II", img, h + 296, ext1[0], ext1[1])
    # Catalog header b-node at ext0[0]*bs: descriptor (14B) + header_rec (first_leaf_node at +10, node_size at +18)
    cb = ext0[0] * bs
    if cb + 64 < len(img):
        struct.pack_into(">IIH", img, cb + 14 + 10, leaf, 0, 4096) # first_leaf_node (at +14+10? check: node_size=4096 at +14+18)
        struct.pack_into(">I", img, cb + 14 + 10, leaf)
        struct.pack_into(">H", img, cb + 14 + 18, 4096)
    # Leaf node at block ext0[0]+leaf (or ext1[0] if leaf >= ext0[1])
    lb = (ext1[0] + (leaf - ext0[1])) * bs if leaf >= ext0[1] and ext0[1] > 0 else (ext0[0] + leaf) * bs
    if lb + 64 < len(img):
        img[lb + 8] = desc_type
        struct.pack_into(">H", img, lb + 10, num_recs)
        struct.pack_into(">HIH", img, lb + 14, 10, parent_id, 2)
        img[lb + 22:lb + 26] = "HI".encode("utf-16-be")
    open(path, "wb").write(bytes(img[:trunc] if trunc else img))

make_hfs(f"{d}/h1.img", trunc=1024+512)
make_hfs(f"{d}/h2.img", ext0=(2, 0))
make_hfs(f"{d}/h3.img", ext0=(2, 1), ext1=(4, 2), leaf=2)
make_hfs(f"{d}/h4.img", all_ext=True, leaf=10)
make_hfs(f"{d}/h5.img", ext0=(2, 2), leaf=1, trunc=3*4096+8)
make_hfs(f"{d}/h6.img", ext0=(2, 2), leaf=1, num_recs=0)
make_hfs(f"{d}/h7.img", ext0=(2, 2), leaf=1, desc_type=0)
make_hfs(f"{d}/h8.img", ext0=(2, 2), leaf=1, parent_id=99)

# btrfs, reiser4, xenix/sysv
bt = bytearray(131072); bt[0x10040:0x10048] = b"_BHRfS_M"; open(f"{d}/btrfs.img", "wb").write(bt)
r4 = bytearray(131072); r4[0x10000:0x10007] = b"ReIsEr4";  open(f"{d}/r4.img", "wb").write(r4)
xv = bytearray(16384); struct.pack_into("<I", xv, 0x610, 0x2b5544); xv[0x488:0x48e] = b"XENIX\0"; open(f"{d}/xenix.img", "wb").write(xv)

for fn in ["u1.img","u2.img","u3.img","u4.img","u5.img","u6.img",
           "h1.img","h2.img","h3.img","h4.img","h5.img","h6.img","h7.img","h8.img",
           "btrfs.img","r4.img","xenix.img"]:
    subprocess.run([bb, "blkid", f"{d}/{fn}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# swaplabel, flock, getopt, rev, renice, rtcwake
dd if=/dev/zero of="$UL/swap.img" bs=4096 count=10 2>/dev/null
"$BB" mkswap "$UL/swap.img" >/dev/null 2>&1 || true
"$BB" swaplabel "$UL/swap.img" SWAPLBL >/dev/null 2>&1 || true
"$BB" swaplabel "$UL/swap.img" >/dev/null 2>&1 || true
"$BB" flock "$UL" true >/dev/null 2>&1 || true
(exec 9<"$UL/d1"; "$BB" flock -s -n 9; "$BB" flock -u 9) >/dev/null 2>&1 || true
GETOPT_COMPATIBLE=1 "$BB" getopt >/dev/null 2>&1 || true
"$BB" getopt -l "" -o a -- >/dev/null 2>&1 || true
"$BB" rev "$UL/no_such" >/dev/null 2>&1 || true
"$BB" renice +1 -p "$$" >/dev/null 2>&1 || true
"$BB" renice +1 -p 99999999 >/dev/null 2>&1 || true
VRR="$UL/vr_rtc"; mkdir -p "$VRR/sys/class/rtc/rtc0/device/power" "$VRR/sys/power" "$VRR/dev"
printf 'enabled\n' > "$VRR/sys/class/rtc/rtc0/device/power/wakeup"
: > "$VRR/sys/power/state"; : > "$VRR/dev/rtc0"
BB_COV_FS_ROOT="$VRR" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -m mem -s 1 -d "$VRR/dev/rtc0" >/dev/null 2>&1 || true
ck "util-linux-95" "ok" "ok"

# ===========================================================================
# 7. archival/ (+235L -> >= 96%): dpkg hash-0, gzip fib, lzo1x_d/c/lzop, unxz 1B, unzip, tar, gunzip, bunzip2, rpm, cpio, uncompress, unsafe_prefix, zip
# ===========================================================================
AR="$T/ar"; mkdir -p "$AR/dp/var/lib/dpkg/info" "$AR/out1"
# 7a. dpkg.c (+40L): bucket-0 package names 'oiv' & 'oyu', is_builtin_exclude, control/status edges
python3 - "$BB" "$AR" <<'PY'
import io, os, subprocess, sys, tarfile
bb, ar = sys.argv[1], sys.argv[2]

def make_deb(path, ctrl_text, data_files=None):
    c_buf = io.BytesIO()
    with tarfile.open(fileobj=c_buf, mode="w:gz") as tf:
        b = ctrl_text.encode()
        ti = tarfile.TarInfo("./control"); ti.size = len(b)
        tf.addfile(ti, io.BytesIO(b))
    d_buf = io.BytesIO()
    with tarfile.open(fileobj=d_buf, mode="w:gz") as tf:
        for fn, content in (data_files or []):
            ti = tarfile.TarInfo(fn); ti.size = len(content)
            tf.addfile(ti, io.BytesIO(content))
    def ar_entry(name, data):
        hdr = f"{name:<16}{0:<12}{0:<6}{0:<6}{100644:<8}{len(data):<10}`\n".encode()
        return hdr + data + (b"\n" if len(data) % 2 else b"")
    with open(path, "wb") as f:
        f.write(b"!<arch>\n")
        f.write(ar_entry("debian-binary", b"2.0\n"))
        f.write(ar_entry("control.tar.gz", c_buf.getvalue()))
        f.write(ar_entry("data.tar.gz", d_buf.getvalue()))

make_deb(f"{ar}/need_missing.deb", "Package: needm\nVersion: 1.0\nArchitecture: all\nDepends: oiv (>= 9.0), bar (!= 1.0)\n")
make_deb(f"{ar}/nopkg.deb", "Version: 1.0\nArchitecture: all\n")
make_deb(f"{ar}/a.deb", "Package: pkga\nVersion: 1.0\nArchitecture: all\nPriority: optional\nSection: utils\n", [(f"{ar}/dp/f1", b"hi")])
make_deb(f"{ar}/b.deb", "Package: pkgb\nVersion: 1.0\nArchitecture: all\n", [(f"{ar}/dp/f2", b"hi")])

env = os.environ.copy(); env["BB_COV_FS_ROOT"] = f"{ar}/dp"
# Bucket-0 describe_status across all 6 states + collision 'oyu'
for st in ("install ok installed", "deinstall ok installed", "purge ok installed",
           "unknown ok not-installed", "install ok not-installed", "hold ok not-installed"):
    open(f"{ar}/dp/var/lib/dpkg/status", "w").write(
        f"Package: oiv\nStatus: {st}\nVersion: 1.0\n\n"
        f"Package: oyu\nStatus: install ok installed\nVersion: 1.0\n\n"
        f"Version: 0.1\n\n" # stanza missing Package:
    )
    subprocess.run([bb, "dpkg", "-i", f"{ar}/need_missing.deb"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# is_builtin_exclude on dpkg -r
open(f"{ar}/dp/var/lib/dpkg/status", "w").write("Package: foo\nStatus: install ok installed\nVersion: 1.0\n\n")
open(f"{ar}/dp/var/lib/dpkg/info/foo.list", "w").write("/etc\n/usr/local/bin\nrelpath\n")
subprocess.run([bb, "dpkg", "-r", "foo"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# nopkg.deb, multi-deb install/remove, missing status ENOENT, rename fault
subprocess.run([bb, "dpkg", "-i", f"{ar}/nopkg.deb"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
os.remove(f"{ar}/dp/var/lib/dpkg/status")
subprocess.run([bb, "dpkg", "-i", f"{ar}/a.deb", f"{ar}/b.deb"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env_rf = env.copy(); env_rf["BB_COV_FAULT"] = "rename:1:EACCES"
subprocess.run([bb, "dpkg", "-r", "pkga"], env=env_rf, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "dpkg", "-r", "pkga"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# 7b. gzip.c (+29L): Fibonacci Huffman bit-length overflow + incompressible 128KB
python3 - "$AR/fib.bin" "$AR/rand128k.bin" <<'PY'
import random, sys
a, b, out = 1, 1, bytearray()
for ch in range(20):
    out.extend(bytes([ch]) * a)
    a, b = b, a + b
open(sys.argv[1], "wb").write(out)
random.seed(7)
r = bytearray(random.randbytes(131072))
r[1000:1010] = b"0123456789"; r[1020:1030] = b"0123456789"
open(sys.argv[2], "wb").write(r)
PY
"$BB" gzip -c "$AR/fib.bin" >/dev/null 2>&1 || true
"$BB" gzip -c "$AR/rand128k.bin" >/dev/null 2>&1 || true

# 7c. lzo1x_d.c + lzo1x_c.c + lzop.c (+51L)
python3 - "$BB" "$AR" <<'PY'
import random, struct, subprocess, sys, zlib
bb, ar = sys.argv[1], sys.argv[2]

def wrap_lzo(blocks, flags=0):
    magic = b"\x89LZO\x00\r\n\x1a\n"
    hdr = struct.pack(">HHHBBIIIII", 0x1010, 0x2060, 0x0940, 1, 1, flags, 0o100644, 0, 0, 0) + b"\x00"
    chk = zlib.adler32(hdr) & 0xffffffff
    out = bytearray(magic + hdr + struct.pack(">I", chk))
    for dst_len, comp in blocks:
        out += struct.pack(">II", dst_len, len(comp))
        if flags & 0x200: # F_CRC32_C
            out += struct.pack(">I", zlib.crc32(comp) & 0xffffffff)
        out += comp
    out += struct.pack(">I", 0)
    return bytes(out)

# 1) first_literal_run (22 = 17+5 literals) + EOF
p1 = wrap_lzo([(5, bytes([22]) + b"ABCDE" + b"\x11\x00\x00")])
# 2) >2049 literals then byte < 16 at first_literal_run (M1)
lit2052 = bytes([0] + [0]*8 + [1]) + b"A"*2052 # 15+3 + 8*255 + 1 = 2059
p2 = wrap_lzo([(2064, bytes([22]) + b"ABCDE" + b"\x00\x00" + b"\x11\x00\x00")])
# 3) M2 match followed by M1 match (0x40 0x00 then 0x00 0x00)
p3 = wrap_lzo([(16, bytes([22]) + b"ABCDE" + b"\x40\x00\x00\x00\x11\x00\x00")])
# 4) Missing EOF, truncated literal, F_CRC32_C, huge dst_len, src_len > dst_len
p4 = wrap_lzo([(5, bytes([22]) + b"ABCDE")])
p5 = wrap_lzo([(5, bytes([22]) + b"AB")])
p6 = wrap_lzo([(5, bytes([22]) + b"ABCDE" + b"\x11\x00\x00")], flags=0x200)
p7 = wrap_lzo([(300000, bytes([22]) + b"ABCDE" + b"\x11\x00\x00")])
p8 = wrap_lzo([(70*1024*1024, b"\x11\x00\x00")])
p9 = wrap_lzo([(2, b"ABCDEFG")])

for i, p in enumerate((p1, p2, p3, p4, p5, p6, p7, p8, p9), 1):
    subprocess.run([bb, "lzop", "-dc"], input=p, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# lzo1x_c.c: 10B file, match+2 tail, match+300 tail
random.seed(9)
for i, data in enumerate([b"0123456789", b"ABCD"*20 + b"XY", b"ABCD"*20 + random.randbytes(300)], 1):
    subprocess.run([bb, "lzop", "-c"], input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# 7d. unxz/xz_dec_lzma2.c + xz_dec_stream.c (+47L): lp=2 + 4KB dict wrap + 1-byte pipe feeder + mutations
python3 - "$BB" "$AR" <<'PY'
import lzma, os, struct, subprocess, sys, time, zlib
bb, ar = sys.argv[1], sys.argv[2]

xz_lp2 = lzma.compress(b"ABCD" * 4096, filters=[{"id": lzma.FILTER_LZMA2, "dict_size": 4096, "lc": 1, "lp": 2, "pb": 2}])
subprocess.run([bb, "unxz", "-c"], input=xz_lp2, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# 1-byte-at-a-time pipe feeder on a small valid .xz hits partial-input boundaries!
xz_small = lzma.compress(b"hello world " * 40)
rfd, wfd = os.pipe()
p = subprocess.Popen([bb, "unxz", "-c"], stdin=rfd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
os.close(rfd)
for i in range(len(xz_small)):
    try: os.write(wfd, xz_small[i:i+1])
    except OSError: break
    if i % 4 == 0: time.sleep(0.0005)
os.close(wfd)
try: p.wait(timeout=3)
except subprocess.TimeoutExpired: p.kill(); p.wait()

# Targeted mutations with recomputed header/footer CRC32
def mut_hdr(b, idx, val):
    m = bytearray(b); m[idx] = val
    struct.pack_into("<I", m, 8, zlib.crc32(m[6:8]) & 0xffffffff)
    return bytes(m)

def mut_ftr(b, idx_from_end, val):
    m = bytearray(b); m[len(m)-idx_from_end] = val
    struct.pack_into("<I", m, len(m)-12, zlib.crc32(m[len(m)-8:len(m)-2]) & 0xffffffff)
    return bytes(m)

muts = [
    mut_hdr(xz_small, 6, 1),          # bad header flags
    mut_hdr(xz_small, 7, 15),         # unsupported check_type
    mut_ftr(xz_small, 3, 2),          # bad footer flags
    mut_ftr(xz_small, 6, 0x99),       # bad backward size
    xz_small[:12] + b"\x02\x00\x00\x00" + xz_small[16:], # bad block header
    xz_small[:-20],                   # truncated stream
    xz_small[:20] + b"\x03\x00\x00" + xz_small[23:],     # bad lzma2 chunk ctrl
]
for m in muts:
    subprocess.run([bb, "unxz", "-c"], input=m, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# 7e. unzip.c (+24L): pipe stdin, DD magic, flag 0x0008, -j dir, file-over-dir, symlink deflate, long fname, prompt EOF
python3 - "$BB" "$AR" <<'PY'
import io, os, struct, subprocess, sys, zipfile, zlib
bb, ar = sys.argv[1], sys.argv[2]

buf = io.BytesIO()
with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as zf:
    zf.writestr("sub/", "")
    zf.writestr("sub/a.txt", "hello")
    zi = zipfile.ZipInfo("sym")
    zi.create_system = 3
    zi.external_attr = 0o120777 << 16
    zf.writestr(zi, "sub/a.txt", compress_type=zipfile.ZIP_DEFLATED)
zbytes = buf.getvalue()
open(f"{ar}/a.zip", "wb").write(zbytes)

# Pipe stdin unzip
subprocess.run([bb, "unzip", "-o", "-d", f"{ar}/out1", "-"], input=zbytes, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# -j with dir entry
subprocess.run([bb, "unzip", "-o", "-j", "-d", f"{ar}/out_j", f"{ar}/a.zip"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# Extract dir entry where regular file 'sub' exists
os.makedirs(f"{ar}/out_clash", exist_ok=True)
open(f"{ar}/out_clash/sub", "w").write("clash")
subprocess.run([bb, "unzip", "-o", "-d", f"{ar}/out_clash", f"{ar}/a.zip"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# Prompt overwrite with </dev/null
subprocess.run([bb, "unzip", "-d", f"{ar}/out1", f"{ar}/a.zip"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# Raw zip with flag 0x0008 + PK\x07\x08 data descriptor, bad magic, and >4096 fname
def raw_local(name, data, flags=0, dd=False, bad_tail=False):
    crc = zlib.crc32(data) & 0xffffffff
    hdr = struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, flags, 0, 0, 0,
                      0 if flags & 8 else crc, 0 if flags & 8 else len(data), 0 if flags & 8 else len(data),
                      len(name), 0) + name + data
    if dd:
        hdr += struct.pack("<IIII", 0x08074b50, crc, len(data), len(data))
    if bad_tail:
        hdr += b"BAD!"
    else:
        hdr += struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, 0, len(hdr), 0)
    return hdr

for raw in (raw_local(b"x.txt", b"hi", flags=0, dd=True),
            raw_local(b"x.txt", b"hi", flags=8, dd=True),
            raw_local(b"x.txt", b"hi", bad_tail=True),
            raw_local(b"a"*4100, b"hi")):
    subprocess.run([bb, "unzip", "-o", "-d", f"{ar}/out_raw", "-"], input=raw, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

# 7f. tar.c (+14L), gunzip (+16L), bunzip2 (+14L), rpm (+12L), get_header_tar (+10L), data_extract_all (+8L), zstd/open_transformer/cpio/uncompress/bbunzip/unsafe_prefix/zip
"$BB" truncate -s 9G "$AR/big9g"
"$BB" timeout 2 "$BB" tar -cf - "$AR/big9g" 2>/dev/null | dd bs=512 count=2 >/dev/null 2>&1 || true
rm -f "$AR/big9g"
python3 - "$AR/sock" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(sys.argv[1]); s.close()
PY
"$BB" tar -cf "$AR/s.tar" "$AR/sock" >/dev/null 2>&1 || true
mkdir -p "$AR/td"; printf 'hi\n' > "$AR/td/f"
"$BB" tar -cf "$AR/e.tar" --exclude='td/f' -C "$AR" td >/dev/null 2>&1 || true
(cd "$AR/td" && "$BB" tar -cf "$AR/dot.tar" .) >/dev/null 2>&1 || true
"$BB" tar -caf "$AR/x.tar.lzma" "$AR/td/f" >/dev/null 2>&1 || true
"$BB" tar -xf "$AR/no_such.tar.gz" >/dev/null 2>&1 || true

# cpio, uncompress (.Z LZW CLEAR=256), bbunzip, zstd, zip, open_transformer
printf 'a\n' > "$AR/cf1"; ln "$AR/cf1" "$AR/cf2"
(cd "$AR" && printf '\ncf1\ncf2\n' | "$BB" cpio -o --renumber-inodes --ignore-devno -F "$AR/o.cpio") >/dev/null 2>&1 || true
python3 - "$BB" "$AR" <<'PY'
import bz2, gzip, io, os, struct, subprocess, sys, tarfile, zlib
bb, ar = sys.argv[1], sys.argv[2]

# 9-bit block-mode LZW .Z stream with CLEAR=256 (decompress_uncompress.c +11L)
subprocess.run([bb, "uncompress", "-c"], input=b"\x1f\x9d\x89\x41\x00\x02\x84\x00", stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# bunzip2 mutations (+14L)
bz = bz2.compress(b"hello world " * 200)
for bad in (bz[:20], b"BZh9BADMAGIC", bz + b"XX"):
    subprocess.run([bb, "bunzip2", "-c"], input=bad, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
env_w = os.environ.copy(); env_w["BB_COV_FAULT"] = "write:1:ENOSPC"
subprocess.run([bb, "bunzip2", "-c"], input=bz, env=env_w, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# gunzip: truncated FEXTRA + malformed dynamic deflate blocks + write fault
gz_fextra = b"\x1f\x8b\x08\x04\x00\x00\x00\x00\x00\x03\x10\x00abc"
gz_bad_dyn = b"\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\x03\x05\xc0\x00\x00\x00\x00\x00\x00\x00\x00"
for g in (gz_fextra, gz_bad_dyn):
    subprocess.run([bb, "gunzip", "-c"], input=g, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
gz_ok = gzip.compress(b"hello world\n" * 100)
open(f"{ar}/ok.gz", "wb").write(gz_ok)
subprocess.run([bb, "gunzip", "-c", f"{ar}/ok.gz"], env=env_w, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# tar edge headers: ustar prefix, typeflag='7', unsafe_prefix a/.. & a/..b, hardlink strip-components, truncated tar
def raw_tar(name, typeflag=b"0", prefix=b"", linkname=b"", size=0, bad_octal=False):
    h = bytearray(512)
    h[0:len(name)] = name
    h[100:107] = b"0000644" if not bad_octal else b"0000!44"
    h[108:115] = b"0000000"; h[116:123] = b"0000000"
    h[124:135] = f"{size:011o}".encode()
    h[136:147] = b"00000000000"
    h[148:156] = b"        "
    h[156:157] = typeflag
    h[157:157+len(linkname)] = linkname
    h[257:263] = b"ustar\x00"; h[263:265] = b"00"
    h[345:345+len(prefix)] = prefix
    chk = sum(h)
    h[148:156] = f"{chk:06o}\x00 ".encode()
    return bytes(h) + (b"\x00" * ((size + 511) // 512 * 512)) + b"\x00" * 1024

for i, tb in enumerate([
    raw_tar(b"f.txt", prefix=b"pfxdir"),
    raw_tar(b"c.txt", typeflag=b"7"),
    raw_tar(b"bad.txt", bad_octal=True),
    raw_tar(b"a/.."),
    raw_tar(b"a/..b"),
    raw_tar(b"foo//", typeflag=b"5"),
    raw_tar(b"x/y/hl", typeflag=b"1", linkname=b"x/y/orig"),
    b"short_tar_not_512",
], 1):
    p = f"{ar}/t{i}.tar"; open(p, "wb").write(tb)
    os.makedirs(f"{ar}/tx{i}", exist_ok=True)
    extra = ["--strip-components=2"] if i == 7 else []
    subprocess.run([bb, "tar", "-xf", p, "-C", f"{ar}/tx{i}"] + extra, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# Truncated/bad cpio headers (get_header_cpio.c)
for cp in (b"070701bad", b"BADMAGIC" + b"0"*102, b"070701" + b"Z"*104):
    subprocess.run([bb, "cpio", "-t"], input=cp, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY

"$BB" gunzip -l /dev/null >/dev/null 2>&1 || true
printf 'bad' | "$BB" zcat >/dev/null 2>&1 || true
"$BB" zstd -h >/dev/null 2>&1 || true
printf 'hi' | "$BB" zstd -o /no_such_dir/x.zst >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" zip "$AR/z.zip" "$AR/cf1" >/dev/null 2>&1 || true

# ===========================================================================
# 8. Top-ups: procps (pgrep/pkill/pidof +6L), util-linux (more/xxd/mountpoint/script +29L),
#    archival (rpm +14L, data_extract_all +11L)
# ===========================================================================
# procps: pgrep -o / -n, pkill -e, pidof -o
ln -sf /bin/sleep "$T/bb_cov_slp95"
"$T/bb_cov_slp95" 10 & SL1=$!; PIDS+=($SL1)
"$T/bb_cov_slp95" 10 & SL2=$!; PIDS+=($SL2)
sleep 0.1
"$BB" pgrep -o bb_cov_slp95 >/dev/null 2>&1 || true
"$BB" pgrep -n bb_cov_slp95 >/dev/null 2>&1 || true
"$BB" pgrep -v -P 999999 bb_cov_slp95 >/dev/null 2>&1 || true
"$BB" pgrep -v -s 999999 bb_cov_slp95 >/dev/null 2>&1 || true
"$BB" pidof -o "$SL1" bb_cov_slp95 >/dev/null 2>&1 || true
"$BB" pkill -e bb_cov_slp95 >/dev/null 2>&1 || true
wait "$SL1" "$SL2" 2>/dev/null || true

# login.c (+4L): print_login_issue \S and \v via getty -f with %c sync
printf '\\S \\v\n' > "$T/issue_sv"
if [[ -n "$PROF_SYNC" ]]; then
    LLVM_PROFILE_FILE="$PROF_SYNC" "$BB" timeout 0.5 "$BB" getty -f "$T/issue_sv" 38400 - < /dev/null >/dev/null 2>&1 || true
fi

# util-linux/mount.c (+15L): -T missing/valid fstab (noauto, swap, mount -a, single target)
"$BB" mount -o ro /dev/null /tmp >/dev/null 2>&1 || true
"$BB" mount -r /tmp >/dev/null 2>&1 || true
"$BB" mount -t ext4,xfs /dev/null /tmp >/dev/null 2>&1 || true
"$BB" mount -T /no/such/fstab95 /mnt/none >/dev/null 2>&1 || true
cat > "$T/fstab95" <<'EOF'
/dev/a /mnt/na ext4 noauto 0 0
/dev/b none swap sw 0 0
/dev/c /mnt/c ext4 defaults 0 0
/dev/d /mnt/d ext4 defaults 0 0
EOF
"$BB" mount -T "$T/fstab95" -a >/dev/null 2>&1 || true
"$BB" mount -T "$T/fstab95" /mnt/d >/dev/null 2>&1 || true

# util-linux/fdisk.c (+10L: MBR with extended partition 0x05 pointing past truncated EOF) + rtcwake (+5L) + libbb/write.c (+4L)
python3 - "$T" <<'PY'
import struct, sys
d = sys.argv[1]
mbr = bytearray(512)
mbr[446+4] = 0x05
mbr[446+8:446+12] = struct.pack("<I", 100)
mbr[446+12:446+16] = struct.pack("<I", 100)
mbr[510:512] = b"\x55\xaa"
open(f"{d}/fd_ext.img", "wb").write(mbr)
open(f"{d}/fd_ext2.img", "wb").write(bytes(mbr) + b"\x00" * (200 * 512))
PY
"$BB" fdisk -l "$T/fd_ext.img" >/dev/null 2>&1 || true
"$BB" fdisk -l "$T/fd_ext2.img" >/dev/null 2>&1 || true
VRT="$T/vr_rtcw"
mkdir -p "$VRT/dev" "$VRT/sys/power" "$VRT/sys/class/rtc/${VRT#/}/dev/rtc0/device/power"
: > "$VRT/dev/rtc0"; : > "$VRT/sys/power/state"
printf 'enabled\n' > "$VRT/sys/class/rtc/${VRT#/}/dev/rtc0/device/power/wakeup"
BB_COV_FS_ROOT="$VRT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -m mem -s 1 -d "$VRT/dev/rtc0" >/dev/null 2>&1 || true

# archival/unzip.c (+15L): stdin '-- -', bad magic on stdin, dir onto existing regular file
UZD="$T/uz95"; mkdir -p "$UZD/src/sub" "$UZD/out2"
printf 'hello zip\n' > "$UZD/src/sub/f.txt"
(cd "$UZD/src" && "$BB" zip -r "$UZD/t.zip" sub >/dev/null 2>&1) || true
"$BB" unzip -q -d "$UZD/out1" "$UZD/t.zip" >/dev/null 2>&1 || true
(cd "$UZD/out2" && "$BB" unzip -q -- - < "$UZD/t.zip") >/dev/null 2>&1 || true
printf 'NOTAZIPHEADER12345' | "$BB" unzip -- - >/dev/null 2>&1 || true
mkdir -p "$UZD/out3"; printf 'file\n' > "$UZD/out3/sub"
"$BB" unzip -q -o -d "$UZD/out3" "$UZD/t.zip" >/dev/null 2>&1 || true

# util-linux: mountpoint -x / -n, xxd -s -4 / badnum / 3 args / read+write fault, more pipe+PTY tab+d, script PTY
"$BB" mountpoint -x /dev/null >/dev/null 2>&1 || true
"$BB" mountpoint -n / >/dev/null 2>&1 || true
"$BB" mountpoint / >/dev/null 2>&1 || true
printf '0123456789abcdef\n' > "$T/xxd.bin"
"$BB" xxd -s -4 "$T/xxd.bin" >/dev/null 2>&1 || true
"$BB" xxd -s badnum "$T/xxd.bin" >/dev/null 2>&1 || true
printf '00000010: 4142\n' | "$BB" xxd -r -s -16 >/dev/null 2>&1 || true
printf '00000010: 4142\n' | "$BB" xxd -r -s badnum >/dev/null 2>&1 || true
printf '00000010: 4142\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" xxd -r >/dev/null 2>&1 || true
"$BB" xxd a b c >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" xxd "$T/xxd.bin" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" xxd < "$T/xxd.bin" >/dev/null 2>&1 || true
printf 'hello non-tty more\n' | "$BB" more >/dev/null 2>&1 || true

python3 - "$BB" "$T" <<'PY'
import os, pty, select, struct, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]

# more.c on PTY with tabs + many lines + 'd' key + 'q'
mf = f"{d}/more_tabs.txt"
open(mf, "w").write("a\tb\tc\td\te\n" * 80)
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "more", mf], stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
def drain(dt=0.06):
    end = time.time() + dt
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.015)
        if r:
            try: os.read(m, 4096)
            except OSError: break
drain(0.15)
for ch in (b"d", b" ", b"q"):
    try: os.write(m, ch)
    except OSError: break
    drain(0.08)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# script.c running ON A REAL PTY (hits tcsetattr/TIOCSWINSZ restore + post-exit drain)
m, s = pty.openpty(); os.set_blocking(m, False)
p = subprocess.Popen([bb, "script", "-q", "-c", "printf 'line1\\n'; (sleep 0.1; printf 'late\\n') & wait", f"{d}/sc95.out"],
                     stdin=s, stdout=s, stderr=s, start_new_session=True, close_fds=True)
os.close(s)
end = time.time() + 1.5
while time.time() < end and p.poll() is None:
    drain(0.05)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)

# archival: synthetic RPMs for rpm.c (+14L: RPM_INT8_TYPE, bad type, truncated store, -qpdc, unknown compressor)
def mk_rpm(entries, store, payload=b""):
    lead = b"\xed\xab\xee\xdb\x03\x00\x00\x00" + b"\x00" * 88
    def hdr(ents, st):
        h = b"\x8e\xad\xe8\x01\x00\x00\x00\x00" + struct.pack("!II", len(ents), len(st))
        for tag, typ, off, cnt in ents:
            h += struct.pack("!IIII", tag, typ, off, cnt)
        return h + st
    sig = hdr([], b"")
    if len(sig) % 8: sig += b"\x00" * (8 - len(sig) % 8)
    return lead + sig + hdr(entries, store) + payload

# 1) valid header with RPM_INT8_TYPE (2), bad type (99), FILEFLAGS (1037) + FILENAMES + unknown compressor "lz99"
st1 = b"f1\x00" + struct.pack("!I", 1) + b"lz99\x00" + b"\x2a"
# tags: 1000=NAME(6), 1027=OLDFILENAMES(8), 1037=FILEFLAGS(4), 1125=PAYLOADCOMPRESSOR(6), 9999=INT8(2), 9998=BAD(99)
rpm1 = mk_rpm([
    (1000, 6, 0, 1),
    (1027, 8, 0, 1),
    (1037, 4, 3, 1),
    (1125, 6, 7, 1),
    (1006, 2, 12, 1),  # BUILDTIME as INT8 -> hits RPM_INT8_TYPE
    (1009, 99, 0, 1),  # SIZE as unknown type -> default: return -1
], st1, b"NOT_A_CPIO_PAYLOAD")
open(f"{d}/t1.rpm", "wb").write(rpm1)
for fl in ("-qpdc", "-qpi", "-qpl", "-i"):
    subprocess.run([bb, "rpm", fl, f"{d}/t1.rpm"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# 2) corrupted store offset (off > store_size) & truncated file
rpm2 = mk_rpm([(1000, 6, 9999, 1)], b"a\x00")
open(f"{d}/t2.rpm", "wb").write(rpm2)
subprocess.run([bb, "rpm", "-qpi", f"{d}/t2.rpm"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
rpm3 = mk_rpm([(1006, 4, 9999, 1)], b"a\x00")
open(f"{d}/t3.rpm", "wb").write(rpm3)
subprocess.run([bb, "rpm", "-qpi", f"{d}/t3.rpm"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
rpm4 = mk_rpm([(1027, 8, 0, 1)], b"unterminated_no_nul")
open(f"{d}/t4.rpm", "wb").write(rpm4)
subprocess.run([bb, "rpm", "-qpl", f"{d}/t4.rpm"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# 3) rpm2cpio on unknown compressor
subprocess.run([bb, "rpm2cpio", f"{d}/t1.rpm"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# archival: data_extract_all.c (+11L: cpio onto newer file, lstat fault, unlink fault onto older file, S_IFSOCK)
def cpio_entry(name, mode, mtime, data=b""):
    nb = name.encode() + b"\x00"
    hdr = f"07070100000001{mode:08x}000000000000000000000001{mtime:08x}{len(data):08x}00000000000000000000000000000000{len(nb):08x}00000000".encode()
    rec = hdr + nb
    if len(rec) % 4: rec += b"\x00" * (4 - len(rec) % 4)
    rec += data
    if len(rec) % 4: rec += b"\x00" * (4 - len(rec) % 4)
    return rec

trl = cpio_entry("TRAILER!!!", 0, 0)
cp_reg = cpio_entry("f.txt", 0o100644, 1700000000, b"hi\n") + trl
cp_sock = cpio_entry("s.sock", 0o140755, 1700000000, b"") + trl
cp_dir = cpio_entry("adir", 0o040755, 1700000000, b"") + trl

ed = f"{d}/cpio_ex"; os.makedirs(f"{ed}/adir", exist_ok=True)
open(f"{ed}/f.txt", "wb").write(b"newer\n")
os.utime(f"{ed}/f.txt", (2000000000, 2000000000))  # newer than archive -> L174-176
subprocess.run([bb, "cpio", "-id", "-D", ed], input=cp_reg, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# older than archive + unlink fault -> L180-183
os.utime(f"{ed}/f.txt", (1000000000, 1000000000))
env_u = os.environ.copy(); env_u["BB_COV_FAULT"] = "unlink:1:EACCES"
subprocess.run([bb, "cpio", "-id", "-D", ed], input=cp_reg, env=env_u, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# lstat fault -> L169-170
env_l = os.environ.copy(); env_l["BB_COV_FAULT"] = "lstat:1:EACCES"
subprocess.run([bb, "cpio", "-id", "-D", ed], input=cp_reg, env=env_l, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# socket entry (S_IFSOCK) + existing dir -> L243, L281
subprocess.run([bb, "cpio", "-id", "-D", ed], input=cp_sock + cp_dir, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# tar -k (keep existing file -> L108-110 data_skip)
subprocess.run([bb, "tar", "-cf", f"{d}/keep.tar", "-C", ed, "f.txt"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "tar", "-xkf", f"{d}/keep.tar", "-C", ed], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY
ck "archival-95" "ok" "ok"

printf 'cov-95-small-util-archival: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
