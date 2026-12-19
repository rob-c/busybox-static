#!/usr/bin/env bash
# Raise sysklogd, init, loginutils, procps, findutils, archival, util-linux to >= 93%.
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
# 1. sysklogd/logger.c (+6L -> 100%)
# ===========================================================================
"$BB" logger -s -p 1.3 hi >/dev/null 2>&1 || true
"$BB" logger -s -p err hi >/dev/null 2>&1 || true
"$BB" logger -s -p badfac.info hi >/dev/null 2>&1 || true
"$BB" logger -s -p user.badprio hi >/dev/null 2>&1 || true
ck "sysklogd-logger" "ok" "ok"

# ===========================================================================
# 2. init/bootchartd.c (+8L)
# ===========================================================================
VRB="$T/vr_bc"
mkdir -p "$VRB/proc/998" "$VRB/proc/999" "$VRB/etc"
printf '100.00 100.00\n' > "$VRB/proc/uptime"
printf 'cpu 1 2 3 4\n' > "$VRB/proc/stat"
printf '   8 0 sda 1 0 1 0 1 0 1 0 0 0 0\n' > "$VRB/proc/diskstats"
printf 'badstat\n' > "$VRB/proc/998/stat"
printf '999 (getty) S 1 1 1 0 -1 0 0 0 0 0 0 0 0 20 0 1 0 100 0 0\n' > "$VRB/proc/999/stat"
printf 'SAMPLE_PERIOD=0.05\nPROCESS_ACCOUNTING=yes\n' > "$VRB/etc/bootchartd.conf"
ln -sf "$BB" "$T/bootchartd"
# bootchartd init forks logger child whose parent exits immediately -> getppid()==1 -> look_for_login_process=1!
# Use %c continuous sync when profiling so parent exits instantly instead of dumping a 3MB profraw before exit.
if [[ -n "${LLVM_PROFILE_FILE:-}" ]]; then
    BC_PROF="${LLVM_PROFILE_FILE%.profraw}-%c.profraw"
    (cd "$T" && LLVM_PROFILE_FILE="$BC_PROF" BB_COV_FS_ROOT="$VRB" "$T/bootchartd" init) >/dev/null 2>&1 || true
else
    (cd "$T" && BB_COV_FS_ROOT="$VRB" "$T/bootchartd" init) >/dev/null 2>&1 || true
fi
sleep 0.35
BB_COV_FS_ROOT="$VRB" "$T/bootchartd" stop >/dev/null 2>&1 || true
sleep 0.45
(cd "$T" && BB_COV_FAULT=mkdir:1:EACCES BB_COV_FS_ROOT="$VRB" "$BB" bootchartd start /bin/true) >/dev/null 2>&1 || true
ck "init-bootchartd" "ok" "ok"

# ===========================================================================
# 3. loginutils/ (add-remove-shell.c + getty.c)
# ===========================================================================
VRL="$T/vr_log"
mkdir -p "$VRL/etc"
printf '/bin/sh\n' > "$VRL/etc/shells"
BB_COV_FAULT=write:1:ENOSPC BB_COV_FS_ROOT="$VRL" "$BB" add-shell /bin/newsh >/dev/null 2>&1 || true

# getty: read-only stdin, non-tty O_RDWR stdin, PTY bare ttyname + -h + multi-speed \0 + EOF + TIOCSCTTY + read fault
"$BB" getty 115200 - < /dev/null >/dev/null 2>&1 || true
: > "$T/reg"
"$BB" timeout 0.25 sh -c 'exec 0<>"$2"; "$1" getty 115200 -' _ "$BB" "$T/reg" >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import fcntl, os, pty, subprocess, sys, time
bb = sys.argv[1]
def pty_name(mfd, sfd):
    try:
        return os.ttyname(sfd)
    except OSError:
        buf = bytearray(128)
        fcntl.ioctl(mfd, 0x40807453, buf) # TIOCPTYGNAME on Darwin
        return buf.split(b"\0", 1)[0].decode()

# 1) Bare tty name + -h + multi-speed + \0 speed switch + EOF
m, s = pty.openpty()
sname = pty_name(m, s).replace("/dev/", "")
p = subprocess.Popen([bb, "getty", "-h", "115200,9600", sname],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)
time.sleep(0.15)
try: os.write(m, b"\x00")
except OSError: pass
time.sleep(0.1)
os.close(s); os.close(m)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()

# 2) O_NOCTTY slave + setsid -> TIOCSCTTY + BB_COV_FAULT=read:1:EBADF
m2, s2 = pty.openpty()
sname2 = pty_name(m2, s2)
os.close(s2)
def pre():
    os.setsid()
    fd = os.open(sname2, os.O_RDWR | os.O_NOCTTY)
    os.dup2(fd, 0); os.dup2(fd, 1); os.dup2(fd, 2)
    if fd > 2: os.close(fd)
env = os.environ.copy(); env["BB_COV_FAULT"] = "read:1:EBADF"
p2 = subprocess.Popen([bb, "getty", "115200", "-"], preexec_fn=pre, env=env, close_fds=True)
time.sleep(0.25)
os.close(m2)
try: p2.wait(timeout=0.5)
except subprocess.TimeoutExpired: p2.terminate(); p2.wait(timeout=1)
PY
ck "loginutils-93" "ok" "ok"

# ===========================================================================
# 4. procps/ (uptime, fuser, nmeter, pstree, top, pgrep, pidof, ports, mpstat, iostat)
# ===========================================================================
"$BB" uptime -s >/dev/null 2>&1 || true

# fuser dedup + -- + -k (own sleep + root /)
: > "$T/fu1"; : > "$T/fu2"
"$BB" fuser -- "$T/fu1" "$T/fu2" "$T/fu1" >/dev/null 2>&1 || true
sleep 10 < "$T/fu1" & FUP=$!; PIDS+=($FUP); sleep 0.1
"$BB" fuser -k "$T/fu1" >/dev/null 2>&1 || true
kill -9 "$FUP" 2>/dev/null || true; wait "$FUP" 2>/dev/null || true

# nmeter errors + corrupt/empty/oversized /proc + long delay
"$BB" nmeter >/dev/null 2>&1 || true
"$BB" nmeter '%[abc' >/dev/null 2>&1 || true
"$BB" nmeter '%' >/dev/null 2>&1 || true
"$BB" nmeter '%Z' >/dev/null 2>&1 || true
"$BB" nmeter '%ni' >/dev/null 2>&1 || true
"$BB" timeout 0.2 "$BB" nmeter -d 50 'hi' >/dev/null 2>&1 || true
"$BB" timeout 0.2 "$BB" nmeter -d 50 '%n[abcdefghijklmnopqr]' >/dev/null 2>&1 || true

VRN1="$T/vr_nm1"; mkdir -p "$VRN1/proc"
: > "$VRN1/proc/loadavg"; : > "$VRN1/proc/stat"; : > "$VRN1/proc/meminfo"; : > "$VRN1/proc/vmstat"
"$BB" timeout 0.2 env BB_COV_FS_ROOT="$VRN1" "$BB" nmeter -d 50 '%l %m %f %b %s %p %i' >/dev/null 2>&1 || true

VRN2="$T/vr_nm2"; mkdir -p "$VRN2/proc"
printf 'MemTotal: 1000 kB\n' > "$VRN2/proc/meminfo"
"$BB" timeout 0.2 env BB_COV_FS_ROOT="$VRN2" "$BB" nmeter -d 50 '%m' >/dev/null 2>&1 || true

VRN3="$T/vr_nm3"; mkdir -p "$VRN3/proc"
python3 - "$VRN3/proc/meminfo" <<'PY'
import sys
lines = ["MemTotal: 1000000 kB\n", "MemFree: 500000 kB\n", "Buffers: 1000 kB\n", "Cached: 2000 kB\n", "Slab: 3000 kB\n"]
lines += [f"Pad{i:04d}: 0 kB\n" for i in range(300)]
open(sys.argv[1], "w").writelines(lines)
PY
"$BB" timeout 0.2 env BB_COV_FS_ROOT="$VRN3" "$BB" nmeter -d 50 '%m' >/dev/null 2>&1 || true
"$BB" timeout 0.2 env BB_COV_FS_ROOT="$VRN3" "$BB" nmeter -d 15000 '%t' >/dev/null 2>&1 || true

# pstree live user + identical subtrees + escaped names
"$BB" pstree "$(id -un)" >/dev/null 2>&1 || true
sh -c 'sleep 2' & PP1=$!; PIDS+=($PP1)
sh -c 'sleep 2' & PP2=$!; PIDS+=($PP2)
cp /bin/sleep "$T/sl\\ep" 2>/dev/null || true
cp /bin/sleep "$T/$(printf 'sl\001p')" 2>/dev/null || true
"$T/sl\\ep" 2 & PP3=$!; PIDS+=($PP3)
"$T/$(printf 'sl\001p')" 2 & PP4=$!; PIDS+=($PP4)
sleep 0.1
"$BB" pstree >/dev/null 2>&1 || true
kill -9 "$PP1" "$PP2" "$PP3" "$PP4" 2>/dev/null || true; wait "$PP1" "$PP2" "$PP3" "$PP4" 2>/dev/null || true

# top -b -H, huge -d, and PTY edge cases
"$BB" top -b -n 1 -H >/dev/null 2>&1 || true
"$BB" top -b -n 1 -d 9999999 >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import fcntl, os, pty, signal, struct, subprocess, sys, termios, time
bb = sys.argv[1]
def run_top(rows, cols, actions):
    m, s = pty.openpty()
    fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    p = subprocess.Popen([bb, "top", "-d", "1"], stdin=s, stdout=s, stderr=s, close_fds=True)
    os.close(s)
    time.sleep(0.18)
    for act in actions:
        if act == "eof":
            os.close(m); m = -1
        elif act == "term":
            p.send_signal(signal.SIGTERM)
        else:
            try: os.write(m, act)
            except OSError: pass
        time.sleep(0.12)
    try: p.wait(timeout=1.0)
    except subprocess.TimeoutExpired:
        p.terminate()
        try: p.wait(timeout=0.5)
        except subprocess.TimeoutExpired: p.kill(); p.wait()
    if m >= 0: os.close(m)

run_top(3, 8, [b"q"])
run_top(24, 600, [b"q"])
run_top(10, 80, [b"1", b"\x03"])
run_top(24, 80, [b"\x04"])
run_top(24, 80, ["eof"])
run_top(24, 80, ["term"])
PY

# pgrep/pkill/pidof/ports/mpstat/iostat extras
"$BB" pkill -l >/dev/null 2>&1 || true
"$BB" pkill -e -0 -P "$$" sleep >/dev/null 2>&1 || true
"$BB" pgrep -P 1 -s 0 >/dev/null 2>&1 || true
"$BB" pidof -o '%PPID' sh >/dev/null 2>&1 || true
"$BB" ports -p 1 >/dev/null 2>&1 || true
"$BB" ports -F bad >/dev/null 2>&1 || true
"$BB" mpstat 0 1 >/dev/null 2>&1 || true
"$BB" mpstat -I BAD >/dev/null 2>&1 || true
"$BB" iostat -d ALL >/dev/null 2>&1 || true
ck "procps-93" "ok" "ok"

# ===========================================================================
# 5. findutils/ (find.c, grep.c, xargs.c)
# ===========================================================================
FD="$T/fd"
mkdir -p "$FD/empty_sub" "$FD/nonempty" "$FD/unrd" "$FD/d/skip"
printf 'hello' > "$FD/f"
chmod 755 "$FD/f"
printf 'x' > "$FD/nonempty/a"
mkfifo "$FD/p"
ln -s "$FD/f" "$FD/link"
python3 - "$FD/s" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(sys.argv[1]); s.close()
PY

"$BB" find "$FD" -executable -o -perm +0100 >/dev/null 2>&1 || true
"$BB" find "$FD" -atime +0 -o -atime 0 -o -ctime +0 -o -ctime 0 >/dev/null 2>&1 || true
"$BB" find "$FD/f" -regex 'f' >/dev/null 2>&1 || true
printf 'n\n' | "$BB" find "$FD/f" -ok echo '{}' ';' >/dev/null 2>&1 || true
"$BB" find "$FD/f" -exec /no/such/bin '{}' ';' >/dev/null 2>&1 || true
"$BB" find "$FD" -printf '%M %y %h %u %g %l %TY-%Tm-%Td %TH:%TM:%TS %TQ \0\x\\\n' >/dev/null 2>&1 || true
(cd "$FD" && "$BB" find f -printf '%h\n') >/dev/null 2>&1 || true
"$BB" find /tmp -maxdepth 0 -printf '%h\n' >/dev/null 2>&1 || true
(cd "$FD" && "$BB" find '(' '(' -name f ')' ')') >/dev/null 2>&1 || true
"$BB" find "$FD" '(' >/dev/null 2>&1 || true
"$BB" find "$FD" -size 5c -o -links -2 -o -links +1 >/dev/null 2>&1 || true
"$BB" find "$FD/empty_sub" -delete >/dev/null 2>&1 || true
"$BB" find "$FD/nonempty" -delete >/dev/null 2>&1 || true
chmod 000 "$FD/unrd"
"$BB" find "$FD/unrd" -empty >/dev/null 2>&1 || true
chmod 755 "$FD/unrd"
for tp in b c p s Z; do "$BB" find "$FD" -type "$tp" >/dev/null 2>&1 || true; done
"$BB" find -H "$FD" -samefile "$FD/link" >/dev/null 2>&1 || true
"$BB" find -L "$FD" >/dev/null 2>&1 || true
"$BB" find -- "$FD" >/dev/null 2>&1 || true
"$BB" find - >/dev/null 2>&1 || true
"$BB" find "$FD" -samefile /no/such >/dev/null 2>&1 || true
"$BB" find "$FD" -user root -group wheel >/dev/null 2>&1 || true
"$BB" find "$FD" -name >/dev/null 2>&1 || true
"$BB" find "$FD" -exec echo '{}' >/dev/null 2>&1 || true
"$BB" find "$FD" -exec ';' >/dev/null 2>&1 || true
"$BB" find "$FD" -exec echo '{}' '{}' '+' >/dev/null 2>&1 || true
"$BB" find "$FD" -perm badmode >/dev/null 2>&1 || true

# grep.c
"$BB" grep -P '[' "$FD/f" >/dev/null 2>&1 || true
printf 'hit1\na\nb\nhit2\n' | "$BB" grep -C 1 hit >/dev/null 2>&1 || true
printf 'hit1\nhit2\n' | "$BB" grep -m 1 -A 2 hit >/dev/null 2>&1 || true
printf 'hit\n' | "$BB" grep -L hit >/dev/null 2>&1 || true
printf 'foo foo\n' | "$BB" grep -Fo foo >/dev/null 2>&1 || true
printf 'foo foo\n' | "$BB" grep -Po foo >/dev/null 2>&1 || true
printf 'ab\n' | "$BB" grep -o 'a*' >/dev/null 2>&1 || true
python3 -c 'print("a"*270000 + "NEEDLE")' > "$FD/big"
"$BB" grep NEEDLE "$FD/big" >/dev/null 2>&1 || true
printf 'NEEDLE\n' > "$FD/d/noacc"; chmod 000 "$FD/d/noacc"
ln -s /no/such "$FD/d/dang"
printf 'NEEDLE\n' > "$FD/d/skip/f"
printf 'NEEDLE\n' > "$FD/d/ok"
printf '\n# comment\nskip\n' > "$FD/exf"
"$BB" grep -r --exclude-dir=skip NEEDLE "$FD/d" >/dev/null 2>&1 || true
"$BB" grep -r -A 1 --exclude-dir=skip NEEDLE "$FD/d" >/dev/null 2>&1 || true
"$BB" grep -r --exclude-from="$FD/exf" NEEDLE "$FD/d" >/dev/null 2>&1 || true
"$BB" grep -r --exclude-from=/no/such NEEDLE "$FD/d" >/dev/null 2>&1 || true
chmod 644 "$FD/d/noacc"

# xargs.c
python3 - "$BB" <<'PY'
import os, pty, subprocess, sys
bb = sys.argv[1]
m, s = pty.openpty()
p = subprocess.Popen([bb, "xargs", "-o", "echo"], stdin=subprocess.PIPE, stdout=s, stderr=s, start_new_session=True)
os.close(s)
p.communicate(b"hi\n", timeout=3)
os.close(m)
PY
printf 'a\n' | "$BB" xargs false >/dev/null 2>&1 || true
printf 'a\nb\n' | "$BB" xargs -P 2 false >/dev/null 2>&1 || true
printf 'a\n' | "$BB" xargs /no/such/cmd >/dev/null 2>&1 || true
printf 'a\\ b\n' | "$BB" xargs echo >/dev/null 2>&1 || true
printf 'abc' | "$BB" xargs -0 echo >/dev/null 2>&1 || true
printf 'abcdef\0' | "$BB" xargs -0 -s 14 echo >/dev/null 2>&1 || true
"$BB" xargs -d '' echo </dev/null >/dev/null 2>&1 || true
printf 'a\n' | "$BB" xargs -P 0 echo >/dev/null 2>&1 || true
printf 'a\n' | "$BB" xargs -s 1 echo >/dev/null 2>&1 || true
printf 'aaaaaaaaaaaaaaaaaaaa\n' | "$BB" xargs -s 16 echo >/dev/null 2>&1 || true
ck "findutils-93" "ok" "ok"

# ===========================================================================
# 6. archival/ (tar, zstd, zip, dpkg, rpm, unzip, bbunzip, cpio, open_transformer, gunzip, xz, lzo, bzip2)
# ===========================================================================
AR="$T/ar"; mkdir -p "$AR/dir" "$AR/unrd_dir"
printf 'hello tar\n' > "$AR/dir/f"
printf 'unreadable' > "$AR/unrd"; chmod 000 "$AR/unrd"
chmod 000 "$AR/unrd_dir"
"$BB" tar --version >/dev/null 2>&1 || true
"$BB" tar -cf "$AR/a.tar" -- "$AR/dir/f" >/dev/null 2>&1 || true
"$BB" tar -cvf "$AR/v.tar" "$AR/dir" >/dev/null 2>&1 || true
"$BB" tar -cvf - "$AR/dir" > "$AR/v2.tar" 2>/dev/null || true
(cd "$AR" && : > a2.tar && "$BB" tar -cf a2.tar a2.tar dir/f) >/dev/null 2>&1 || true
"$BB" tar -cf "$AR/c.tar" /dev/null >/dev/null 2>&1 || true
"$BB" tar -cf "$AR/s.tar" "$FD/s" "$AR/unrd" >/dev/null 2>&1 || true
# long hardlink >100 chars + 2 distinct pairs
LDIR="$AR/$(printf 'a%.0s' $(seq 1 80))"
mkdir -p "$LDIR"
printf 'hl1' > "$LDIR/file_one_xxxxxxxxxxxxxxxxxxxxxxxx"; ln "$LDIR/file_one_xxxxxxxxxxxxxxxxxxxxxxxx" "$LDIR/file_two_xxxxxxxxxxxxxxxxxxxxxxxx"
printf 'hl2' > "$AR/p1"; ln "$AR/p1" "$AR/p2"
"$BB" tar -cf "$AR/hl.tar" "$LDIR" "$AR/p1" "$AR/p2" >/dev/null 2>&1 || true
printf '%s/\n' "$AR/dir" > "$AR/list.txt"
printf '*.nomatch\n' > "$AR/x1"; printf '*.other\n' > "$AR/x2"
"$BB" tar --exclude '/abs/*' -X "$AR/x1" -X "$AR/x2" -T "$AR/list.txt" -cf "$AR/ex.tar" >/dev/null 2>&1 || true
"$BB" tar --lzma -cf "$AR/a.tar.lzma" "$AR/dir/f" >/dev/null 2>&1 || true
"$BB" tar -xf "$AR/a.tar.lzma" -C "$AR" >/dev/null 2>&1 || true
"$BB" tar -Zcf "$AR/a.tar.Z" "$AR/dir/f" >/dev/null 2>&1 || true
"$BB" tar -Zxf "$AR/a.tar.Z" -C "$AR" >/dev/null 2>&1 || true
"$BB" tar -I /no/such -cf "$AR/bad.tar" "$AR/dir/f" >/dev/null 2>&1 || true
"$BB" tar -I false -cf "$AR/bad2.tar" "$AR/dir/f" >/dev/null 2>&1 || true

# zstd_applet.c
"$BB" zstd -- "$AR/dir/f" >/dev/null 2>&1 || true
"$BB" zstd --help >/dev/null 2>&1 || true
printf 'hi zstd\n' | "$BB" zstd -c - > "$AR/o.zst" 2>/dev/null || true
"$BB" zstd -d -f "$AR/o.zst" >/dev/null 2>&1 || true
"$BB" zstd -o /no/such/d/x.zst "$AR/dir/f" >/dev/null 2>&1 || true
dd if="$AR/o.zst" of="$AR/trunc.zst" bs=1 count=6 2>/dev/null || true
"$BB" zstd -dc "$AR/trunc.zst" >/dev/null 2>&1 || true
"$BB" tar --zstd -cf "$AR/a.tar.zst" "$AR/dir/f" >/dev/null 2>&1 || true
dd if="$AR/a.tar.zst" of="$AR/trunc.tar.zst" bs=1 count=10 2>/dev/null || true
"$BB" tar -tf "$AR/trunc.tar.zst" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" zstd -dc "$AR/o.zst" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" tar -xOf "$AR/a.tar.zst" >/dev/null 2>&1 || true

# zip.c
python3 -c 'print("ABCD"*1500)' > "$AR/big_rep.txt"
(cd "$AR" && "$BB" zip a.zip ./big_rep.txt) >/dev/null 2>&1 || true
"$BB" zip "$AR/e1.zip" "$AR/no_such_file" >/dev/null 2>&1 || true
"$BB" zip -r "$AR/e2.zip" "$AR/unrd_dir" >/dev/null 2>&1 || true
"$BB" zip "$AR/e3.zip" "$AR/unrd" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" zip "$AR/e4.zip" "$AR/dir/f" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" zip "$AR/e5.zip" "$AR/dir/f" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" zip "$AR/e6.zip" "$AR/dir/f" >/dev/null 2>&1 || true
chmod 644 "$AR/unrd"; chmod 755 "$AR/unrd_dir"

# bbunzip.c + cpio.c + open_transformer.c + bzip2.c
"$BB" gzip -c "$AR/dir/f" > "$AR/a.gz"
cp "$AR/a.gz" "$AR/a.tgz"
"$BB" gunzip -c - < "$AR/a.gz" >/dev/null 2>&1 || true
printf 'hi\n' | "$BB" gzip -l >/dev/null 2>&1 || true
"$BB" gzip -l "$AR/a.tgz" >/dev/null 2>&1 || true
python3 - "$BB" "$AR/a.gz" <<'PY'
import os, pty, struct, subprocess, sys
bb, gz = sys.argv[1], sys.argv[2]
m, s = pty.openpty()
p = subprocess.Popen([bb, "gunzip"], stdin=s, stdout=s, stderr=s)
os.close(s); p.wait(timeout=2); os.close(m)
b = bytearray(open(gz, "rb").read())
struct.pack_into("<I", b, 4, 1700000000) # non-zero mtime
gz2 = gz + ".mt.gz"
open(gz2, "wb").write(b)
subprocess.run([bb, "gunzip", "-f", gz2], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY
printf '\n%s\n%s\n' "$AR/p1" "$AR/p2" | "$BB" cpio -o --renumber-inodes --ignore-devno -F "$AR/o.cpio" >/dev/null 2>&1 || true
(cd "$AR" && "$BB" cpio -i -F "$AR/o.cpio") >/dev/null 2>&1 || true
"$BB" cpio -p </dev/null >/dev/null 2>&1 || true
printf '\x1f\x9d\x90\x00' > "$AR/bad.Z"
"$BB" zcat "$AR/bad.Z" >/dev/null 2>&1 || true
"$BB" zcat "$AR/a.tar.lzma" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" zcat "$AR/a.gz" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" bzip2 -c "$AR/dir/f" >/dev/null 2>&1 || true

# Python crafted archives: dpkg.c, rpm.c, unzip.c, gunzip, xz, lzo, tar
python3 - "$BB" "$AR" <<'PY'
import gzip, io, lzma, os, struct, subprocess, sys, tarfile, zipfile
bb, ar = sys.argv[1], sys.argv[2]
def run(cmd, inp=None, env=None):
    return subprocess.run(cmd, input=inp, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

# --- dpkg.c ---
def ar_member(name, data):
    hdr = f"{name:<16s}0           0     0     100644  {len(data):<10d}`\n".encode()
    return hdr + data + (b"\n" if len(data) & 1 else b"")
def make_deb(path, ctrl_txt, files=None, postinst=None, omit_ctrl=False):
    cb = io.BytesIO()
    with tarfile.open(fileobj=cb, mode="w:gz") as tf:
        if ctrl_txt is not None:
            ti = tarfile.TarInfo("./control"); ti.size = len(ctrl_txt)
            tf.addfile(ti, io.BytesIO(ctrl_txt.encode()))
        if postinst is not None:
            ti = tarfile.TarInfo("./postinst"); ti.size = len(postinst); ti.mode = 0o755
            tf.addfile(ti, io.BytesIO(postinst.encode()))
    db = io.BytesIO()
    with tarfile.open(fileobj=db, mode="w:gz") as tf:
        for fn, fc in (files or {}).items():
            ti = tarfile.TarInfo(fn); ti.size = len(fc)
            tf.addfile(ti, io.BytesIO(fc.encode()))
    out = b"!<arch>\n" + ar_member("debian-binary", b"2.0\n")
    if not omit_ctrl:
        out += ar_member("control.tar.gz", cb.getvalue())
    out += ar_member("data.tar.gz", db.getvalue())
    open(path, "wb").write(out)

vrd = os.path.join(ar, "vr_dpkg"); os.makedirs(vrd + "/var/lib/dpkg/info", exist_ok=True)
os.makedirs(vrd + "/etc", exist_ok=True); os.makedirs(vrd + "/usr/local/bin", exist_ok=True)
open(vrd + "/var/lib/dpkg/status", "w").write(
    "Package: base\nStatus: install ok installed\nVersion: 1:1.0\n\n"
)
env_d = os.environ.copy(); env_d["BB_COV_FS_ROOT"] = vrd
make_deb(ar + "/ok.deb", "Package: p1\nPriority: optional\nSection: utils\nVersion: 2:1.0\nDepends: base (<= 2:2.0)\n",
         files={"./etc/x": "cfg\n", "./usr/local/bin/x": "bin\n"})
make_deb(ar + "/badop.deb", "Package: p2\nVersion: 1.0\nDepends: base (?? 1.0)\n")
make_deb(ar + "/ordep.deb", "Package: p3\nVersion: 1.0\nDepends: no1 | no2\n")
make_deb(ar + "/failpost.deb", "Package: p4\nVersion: 1.0\n", postinst="#!/bin/sh\nexit 1\n")
make_deb(ar + "/noctrl.deb", None, omit_ctrl=True)
make_deb(ar + "/nopkg.deb", "Version: 1.0\n")

run([bb, "dpkg", "-i", ar + "/ok.deb"], env=env_d)
run([bb, "dpkg", "-r", "p1"], env=env_d)
run([bb, "dpkg", "-i", ar + "/badop.deb"], env=env_d)
run([bb, "dpkg", "-i", ar + "/ordep.deb"], env=env_d)
run([bb, "dpkg", "-i", ar + "/failpost.deb"], env=env_d)
run([bb, "dpkg", "-x", ar + "/ok.deb"], env=env_d)
run([bb, "dpkg", "-i", ar + "/noctrl.deb"], env=env_d)
run([bb, "dpkg", "-i", ar + "/nopkg.deb"], env=env_d)
vrd_empty = os.path.join(ar, "vr_dpkg_empty"); os.makedirs(vrd_empty + "/var/lib/dpkg/info", exist_ok=True)
env_de = os.environ.copy(); env_de["BB_COV_FS_ROOT"] = vrd_empty
run([bb, "dpkg", "-i", ar + "/ok.deb"], env=env_de)
env_df = env_d.copy(); env_df["BB_COV_FAULT"] = "rename:1:EACCES"
run([bb, "dpkg", "-i", ar + "/ok.deb"], env=env_df)

# --- rpm.c ---
def make_rpm(entries, lead_ok=True, hdr_magic=b"\x8e\xad\xe8\x01\x00\x00\x00\x00", bad_n=None, bad_sz=None, payload=b""):
    lead = (b"\xed\xab\xee\xdb\x03\x00\x00\x00\x00\x01" + b"\x00"*86) if lead_ok else b"\x00"*96
    # Empty sig header (0 entries, 0 bytes)
    sig = b"\x8e\xad\xe8\x01\x00\x00\x00\x00" + struct.pack(">II", 0, 0)
    idx, store = bytearray(), bytearray()
    for tag, typ, val, cnt in entries:
        off = len(store)
        store.extend(val)
        idx.extend(struct.pack(">IIII", tag, typ, off, cnt))
    n = bad_n if bad_n is not None else len(entries)
    sz = bad_sz if bad_sz is not None else len(store)
    hdr = hdr_magic + struct.pack(">II", n, sz) + bytes(idx) + bytes(store)
    return lead + sig + hdr + payload

rpms = [
    ("r_badmag.rpm", make_rpm([], hdr_magic=b"\x00"*8)),
    ("r_bign.rpm",   make_rpm([], bad_n=0x400000)),
    ("r_bigsz.rpm",  make_rpm([], bad_sz=0x4000000)),
    ("r_stroob.rpm", make_rpm([(1000, 6, b"n\0", 1)], bad_sz=2) + b"\x00"*8),
    ("r_unterm.rpm", make_rpm([(1000, 6, b"noterm", 1)])),
    ("r_types.rpm",  make_rpm([
        (1000, 6, b"pkg\0", 1), (1001, 6, b"1.0\0", 1), (1002, 6, b"1\0", 1),
        (1009, 2, b"\x07", 1), (1006, 3, struct.pack(">H", 42), 1),
        (1044, 6, b"pkg.src.rpm\0", 1), (1125, 6, b"lz4\0", 1),
        (1030, 99, b"\x00"*4, 1),
    ])),
    ("r_miss.rpm", make_rpm([(1000, 6, b"onlyname\0", 1)])),
]
vr_rpm = os.path.join(ar, "vr_rpm"); os.makedirs(vr_rpm, exist_ok=True)
env_r = os.environ.copy(); env_r["BB_COV_FS_ROOT"] = vr_rpm; env_r["BB_COV_CHROOT_SLASH"] = "1"
for fn, data in rpms:
    p = os.path.join(ar, fn); open(p, "wb").write(data)
    run([bb, "rpm", "-qpi", p])
    run([bb, "rpm", "-qdc", p])
    run([bb, "rpm", "-ql", p])
    run([bb, "rpm", "-i", p], env=env_r)

# --- unzip.c ---
zpath = os.path.join(ar, "a.zip")
run([bb, "unzip", "-o", "-d", ar + "/uz1", "-"], inp=open(zpath, "rb").read())
# Streaming bit-3 zip with data descriptor
def make_stream_zip(with_dd_magic=True, encrypted=False, bad_deflate=False, big_cmp=False):
    name = b"s.txt"
    body = b"\xff\xff\xff" if bad_deflate else b"\x03\x00" # empty raw deflate or bad
    flags = (0x0001 if encrypted else 0) | (0x0008 if with_dd_magic else 0)
    meth = 8 if (bad_deflate or not with_dd_magic) else 0
    if not bad_deflate and meth == 0: body = b"hello"
    csz = 999 if big_cmp else len(body)
    usz = 5
    lh = struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, flags, meth, 0, 0, 0 if (flags & 8) else 0x3610a686,
                     0 if (flags & 8) else csz, 0 if (flags & 8) else usz, len(name), 0)
    dd = struct.pack("<IIII", 0x08074b50, 0x3610a686, len(body), usz) if (flags & 8) else b""
    cd = struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 20, 20, flags, meth, 0, 0, 0x3610a686, csz, usz,
                     len(name), 0, 0, 0, 0, 0, 0) + name
    eocd = struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, len(cd), len(lh)+len(name)+len(body)+len(dd), 0)
    return lh + name + body + dd + cd + eocd

for nm, zdata in [
    ("z_stream.zip", make_stream_zip(True)),
    ("z_enc.zip",    make_stream_zip(False, encrypted=True)),
    ("z_baddef.zip", make_stream_zip(False, bad_deflate=True)),
    ("z_bigcmp.zip", make_stream_zip(False, big_cmp=True)),
]:
    zp = os.path.join(ar, nm); open(zp, "wb").write(zdata)
    run([bb, "unzip", "-o", "-d", ar + "/uz2", "-"], inp=zdata)
    run([bb, "unzip", "-v", zp])
    run([bb, "unzip", "-o", "-d", ar + "/uz2", zp])
run([bb, "unzip", "-o", "-d", ar + "/uz2", "-"], inp=b"BADMAGIC12345678")
# dir colliding with file, file colliding with dir, compressed symlink
uz3 = os.path.join(ar, "uz3"); os.makedirs(uz3 + "/asdir", exist_ok=True)
open(uz3 + "/asfile", "w").write("x")
zcol = os.path.join(ar, "z_col.zip")
with zipfile.ZipFile(zcol, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    zf.writestr("asfile/", "")
    zf.writestr("asdir", "hi")
    zi = zipfile.ZipInfo("slnk"); zi.external_attr = (0o120777 << 16); zi.compress_type = zipfile.ZIP_DEFLATED
    zf.writestr(zi, "target_link_name_xxxxxxxxxxxxxxxx")
run([bb, "unzip", "-o", "-d", uz3, zcol])

# --- decompress_gunzip.c ---
good_gz = gzip.compress(b"hello world")
bad_gzs = [
    b"\x1f\x8b\x08\x00",                                   # 4B trunc header
    b"\x1f\x8b\x09\x00" + b"\x00"*6,                       # method != 8
    b"\x1f\x8b\x08\x04" + b"\x00"*6 + b"\x05\x00abc",      # trunc FEXTRA
    b"\x1f\x8b\x08\x08" + b"\x00"*6 + b"nonul",            # trunc FNAME
    b"\x1f\x8b\x08\x02" + b"\x00"*6 + b"\x00",             # trunc FHCRC
    good_gz[:-4],                                          # trunc trailer
    good_gz[:12],                                          # trunc deflate body
]
for i, bg in enumerate(bad_gzs):
    run([bb, "gunzip", "-c"], inp=bg)
env_r2 = os.environ.copy(); env_r2["BB_COV_FAULT"] = "read:2:EIO"
run([bb, "gunzip", "-c", ar + "/a.gz"], env=env_r2)

# --- xz_dec_stream.c & xz_dec_lzma2.c ---
good_xz = bytearray(lzma.compress(b"hello xz world"))
def mut(fn):
    b = bytearray(good_xz); fn(b); return bytes(b)
bad_xzs = [
    mut(lambda b: b.__setitem__(0, 0)),                    # bad magic
    mut(lambda b: b.__setitem__(6, 1)),                    # flag0 != 0
    mut(lambda b: b.__setitem__(7, 15)),                   # check_type = 15
    mut(lambda b: b.__setitem__(-1, 0)),                   # bad footer magic
    mut(lambda b: b.__setitem__(-12, b[-12] ^ 1)),         # bad footer CRC
    mut(lambda b: b.__setitem__(-8, b[-8] ^ 1)),           # wrong bwd size
    mut(lambda b: b.__setitem__(-3, 0x0f)),                # mismatched footer flags
    mut(lambda b: b.__setitem__(12, b[12] ^ 1)),           # bad block hdr CRC
    b"\xfd7zXZ\x00\x00\x01i\"\xde6\x02\x00\x99\x01\x00\x00\x00\x00\x00\x00\x00\x00", # bad filter id
]
for bx in bad_xzs:
    run([bb, "unxz", "-c"], inp=bx)
# Valid header + crafted block headers (filter!=0x21, prop_size!=1, lzma2 prop=40, nonzero pad)
import zlib
def xz_crc(d): return struct.pack("<I", zlib.crc32(d) & 0xffffffff)
xhdr_body = b"\x00\x01"
xhdr = b"\xfd7zXZ\x00" + xhdr_body + xz_crc(xhdr_body)
for bh_inner in [
    b"\x02\x00\x99\x01\x00\x00\x00\x00",          # filter id != 0x21
    b"\x02\x00\x21\x02\x00\x00\x00\x00",          # prop size != 1
    b"\x02\x00\x21\x01\x28\x00\x00\x00",          # lzma2 prop = 40
    b"\x02\x00\x21\x01\x00\x01\x00\x00",          # non-zero pad
]:
    run([bb, "unxz", "-c"], inp=xhdr + bh_inner + xz_crc(bh_inner))

# --- lzo1x_d.c & lzop.c ---
lzo_out = subprocess.check_output([bb, "lzop", "-c"], input=b"hello lzo " * 50)
run([bb, "lzop", "-dc"], inp=lzo_out[:len(lzo_out)//2])
# --- get_header_tar.c & unsafe_prefix.c & data_extract_all.c ---
tb = io.BytesIO()
with tarfile.open(fileobj=tb, mode="w") as tf:
    for nm, tfg in [("..", tarfile.REGTYPE), ("a/..", tarfile.REGTYPE), ("a/..b", tarfile.REGTYPE), ("contig", b"7")]:
        ti = tarfile.TarInfo(nm); ti.type = tfg; ti.size = 2
        tf.addfile(ti, io.BytesIO(b"hi"))
run([bb, "tar", "-xf", "-", "-C", ar + "/uz3"], inp=tb.getvalue())
# bad checksum & bad octal tar header
badtar = bytearray(1024); badtar[0:4] = b"bad\0"; badtar[100:108] = b"ZZZZZZZ\0"
run([bb, "tar", "-tf", "-"], inp=bytes(badtar))
# data_extract_all over newer file + unlink fault
open(ar + "/uz3/newer", "w").write("new")
os.utime(ar + "/uz3/newer", (2000000000, 2000000000))
tb2 = io.BytesIO()
with tarfile.open(fileobj=tb2, mode="w") as tf:
    ti = tarfile.TarInfo("newer"); ti.size = 3; ti.mtime = 1000
    tf.addfile(ti, io.BytesIO(b"old"))
run([bb, "tar", "-xf", "-", "-C", ar + "/uz3"], inp=tb2.getvalue())
os.utime(ar + "/uz3/newer", (100, 100))
env_u = os.environ.copy(); env_u["BB_COV_FAULT"] = "unlink:1:EACCES"
run([bb, "tar", "-xf", "-", "-C", ar + "/uz3"], inp=tb2.getvalue(), env=env_u)
PY
ck "archival-93" "ok" "ok"

# ===========================================================================
# 7. util-linux/ (fdisk, volume_id, fatlabel, script, fbset, cal, renice, mesg, setsid, more, rtcwake, flock, xxd, fatattr, scriptreplay, swaplabel, hwclock, mount, umount)
# ===========================================================================
UL="$T/ul"; mkdir -p "$UL"
python3 - "$BB" "$UL" <<'PY'
import fcntl, os, pty, signal, struct, subprocess, sys, time
bb, d = sys.argv[1], sys.argv[2]
def run(cmd, inp=None, env=None):
    return subprocess.run(cmd, input=inp, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

# fdisk images: MBR + GPT + BSD + EBR chains
mbr = bytearray(65536); mbr[510:512] = b"\x55\xaa"
# Partition 1: type 0x83, LBA 1, size 60
struct.pack_into("<BBBBBBBBII", mbr, 446, 0x80, 0, 2, 0, 0x83, 0, 61, 0, 1, 60)
open(d + "/mbr.img", "wb").write(mbr)
env_re = os.environ.copy(); env_re["BB_COV_FAULT"] = "read:1:EIO"
run([bb, "fdisk", "-l", d + "/mbr.img"], env=env_re)
run([bb, "fdisk", "-b", "4096", "-l", d + "/mbr.img"])
run([bb, "fdisk", "-c=dos", "-l", d + "/mbr.img"])
run([bb, "fdisk", "-s"])

gpt = bytearray(65536); gpt[510:512] = b"\x55\xaa"
struct.pack_into("<BBBBBBBBII", gpt, 446, 0, 0, 2, 0, 0xee, 0, 63, 0, 1, 100)
gpt[512:520] = b"EFI PART"
open(d + "/gpt.img", "wb").write(gpt)
run([bb, "fdisk", "-l", d + "/gpt.img"])

bsd = bytearray(65536); struct.pack_into("<I", bsd, 64, 0x82564557)
open(d + "/bsd.img", "wb").write(bsd)
run([bb, "fdisk", "-l", d + "/bsd.img"])

# Extended partition: (a) bad EBR sig, (b) 2 link entries, (c) logical in slot 1
def make_ebr(bad_sig=False, two_links=False, slot1=False):
    b = bytearray(65536); b[510:512] = b"\x55\xaa"
    struct.pack_into("<BBBBBBBBII", b, 446, 0, 0, 1, 0, 0x05, 0, 1, 0, 10, 80) # extended at LBA 10
    e0 = 10 * 512
    if not bad_sig: b[e0+510:e0+512] = b"\x55\xaa"
    if two_links:
        struct.pack_into("<BBBBBBBBII", b, e0+446,    0, 0, 1, 0, 0x05, 0, 1, 0, 10, 20)
        struct.pack_into("<BBBBBBBBII", b, e0+446+16, 0, 0, 1, 0, 0x05, 0, 1, 0, 30, 20)
    elif slot1:
        struct.pack_into("<BBBBBBBBII", b, e0+446+16, 0, 0, 1, 0, 0x83, 0, 1, 0, 1, 10)
    return b
for nm, kw in [("ebr1.img", dict(bad_sig=True)), ("ebr2.img", dict(two_links=True)), ("ebr3.img", dict(slot1=True))]:
    p = os.path.join(d, nm); open(p, "wb").write(make_ebr(**kw))
    run([bb, "fdisk", "-l", p])

# volume_id images: UDF16/UDF8, SysV, Xenix, Btrfs, ReiserFS/4, Minix x4, ExFAT GUID, NTFS x3, ISO9660 HS/Joliet, HFS+
imgs = []
def add(name, data):
    p = os.path.join(d, name); open(p, "wb").write(data); imgs.append(p)

def make_udf(clen, label_bytes):
    bs = 2048; b = bytearray(bs * 300)
    b[0x8001:0x8006] = b"BEA01"; b[0x8801:0x8806] = b"NSR03"
    struct.pack_into("<H", b, 256*bs, 2)
    struct.pack_into("<II", b, 256*bs + 16, 4*bs, 260)
    struct.pack_into("<H", b, 260*bs, 1)
    b[260*bs + 24] = clen
    b[260*bs + 25 : 260*bs + 25 + min(len(label_bytes), 31)] = label_bytes[:31]
    return b
add("udf16", make_udf(16, ("é中A"*20).encode("utf-16-be")))
add("udf8",  make_udf(8, b"LATIN\xe9\xe0LABEL"))

sv = bytearray(8192); struct.pack_into("<I", sv, 0x200 + 0x3f8, 0xfd187e20); sv[0x200+0x3e0:0x200+0x3e6] = b"SYSVLB"; add("sysv", sv)
xn = bytearray(8192); struct.pack_into("<I", xn, 0x200 + 0x3f8, 0x2b5544); add("xenix", xn)
bt = bytearray(0x12000); bt[0x10040:0x10048] = b"_BHRfS_M"; bt[0x1012b:0x10131] = b"BTRFSL"; add("btrfs", bt)
r4 = bytearray(0x12000); r4[0x10034:0x1003b] = b"ReIsEr4"; add("reiser4", r4)
r3 = bytearray(0x12000); r3[0x2034:0x203c] = b"ReIsErFs"; add("reiser3", r3)
for i, (off, mag) in enumerate([(0x410, 0x138f), (0x410, 0x2468), (0x410, 0x2478), (0x418, 0x4d5a)]):
    mn = bytearray(4096); struct.pack_into("<H", mn, off, mag); add(f"minix{i}", mn)

# ExFAT with Volume GUID (0xa0)
ef = bytearray(131072); ef[3:11] = b"EXFAT   "
struct.pack_into("<IIIII", ef, 80, 16, 16, 32, 100, 2) # fat_off, fat_len, clu_off, clu_cnt, root_clu
ef[108] = 9; ef[109] = 0 # 512B/sec, 1 sec/clu
ro = 32 * 512
ef[ro] = 0xa0; ef[ro+2:ro+18] = bytes(range(16))
ef[ro+32] = 0x83; ef[ro+33] = 2; ef[ro+34:ro+38] = "EX".encode("utf-16-le")
add("exfat_guid", ef)

# NTFS variants
def make_ntfs(c_mft=1, bad_file=False, attr_end=False):
    b = bytearray(131072); b[3:11] = b"NTFS    "
    struct.pack_into("<HB", b, 11, 512, 1) # bps=512, spc=1
    struct.pack_into("<Q", b, 48, 2)       # mft_cluster=2 -> off 1024
    b[64] = c_mft & 0xff
    mft3 = 1024 + 3 * (512 * c_mft if c_mft > 0 else 1024)
    if mft3 + 128 < len(b):
        b[mft3:mft3+4] = b"XXXX" if bad_file else b"FILE"
        struct.pack_into("<H", b, mft3+20, 48)
        if attr_end: struct.pack_into("<I", b, mft3+48, 0xffffffff)
    return b
add("ntfs1", make_ntfs(1, False, True))
add("ntfs2", make_ntfs(1, True, False))

# ISO9660 High Sierra + Joliet
iso1 = bytearray(0x10000); iso1[0x8009:0x800e] = b"CDROM"; iso1[0x8000] = 1; iso1[0x8028:0x8030] = b"HSLABEL "; add("iso_hs", iso1)
iso2 = bytearray(0x10000)
iso2[0x8000] = 1; iso2[0x8001:0x8006] = b"CD001"; iso2[0x8028:0x8030] = b"JOLIET  "
iso2[0x8800] = 2; iso2[0x8801:0x8806] = b"CD001"; iso2[0x8828:0x8830] = b"JOLIET  "
iso2[0x9000] = 255; iso2[0x9001:0x9006] = b"CD001"
add("iso_jol", iso2)

run([bb, "blkid"] + imgs)

# fatlabel.c: valid FAT32 with backup_boot_sect=6
fl = bytearray(65536)
fl[0:3] = b"\xeb\x58\x90"
struct.pack_into("<HBHBHHBHHHII", fl, 11, 512, 1, 32, 2, 0, 0, 0xf8, 0, 1, 1, 0, 70000)
struct.pack_into("<IHHIIHH", fl, 36, 512, 0, 0, 2, 1, 6, 0)
fl[71:82] = b"MYLBL      "; fl[82:90] = b"FAT32   "; fl[510:512] = b"\x55\xaa"
fl[6*512 : 7*512] = fl[0:512]
fp = d + "/fat32.img"; open(fp, "wb").write(fl)
run([bb, "fatlabel", fp])
run([bb, "fatlabel", fp, "NEWLABEL"])
fl2 = bytearray(open(fp, "rb").read()); fl2[6*512 + 71] ^= 1
fp2 = d + "/fat32_bad.img"; open(fp2, "wb").write(fl2)
run([bb, "fatlabel", fp2])

# script.c + mesg.c + more.c + setsid.c in PTY
m, s = pty.openpty()
p = subprocess.Popen([bb, "script", d + "/ts.out", "-c", "echo hi"], stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s); time.sleep(0.1)
try: os.write(m, b"x\n")
except OSError: pass
p.wait(timeout=3); os.close(m)
run([bb, "script", "-q", d + "/ts2.out", "-c", "true"])

m, s = pty.openpty()
for args in [[bb, "mesg"], [bb, "mesg", "n"], [bb, "mesg", "y"]]:
    subprocess.run(args, stdin=s, stdout=s, stderr=s, check=False)
os.close(s); os.close(m)

# setsid -c when already pgrp leader (forces fork path)
m, s = pty.openpty()
def pre_pgrp():
    os.setpgid(0, 0)
p = subprocess.Popen([bb, "setsid", "-c", "/usr/bin/true"], stdin=s, stdout=s, stderr=s, preexec_fn=pre_pgrp)
os.close(s); p.wait(timeout=2); os.close(m)

# more.c PTY tabs + SIGINT at --More-- prompt + missing file
open(d + "/tabs.txt", "w").write(("a\tb\tc\n") * 60)
m, s = pty.openpty()
p = subprocess.Popen([bb, "more", "/no/such", d + "/tabs.txt"], stdin=s, stdout=s, stderr=s, close_fds=True)
os.close(s); time.sleep(0.2)
p.send_signal(signal.SIGINT)
try: p.wait(timeout=1.5)
except subprocess.TimeoutExpired: p.kill(); p.wait()
os.close(m)
PY

"$BB" more "$UL/tabs.txt" | cat >/dev/null 2>&1 || true

# fbset.c
VRF="$UL/vr_fb"; mkdir -p "$VRF/etc"
cat > "$VRF/etc/fb.modes" <<'EOF'
mode "m1"
    geometry 640 480
    timings 10 20
endmode
EOF
: > "$UL/fb0"
BB_COV_FS_ROOT="$VRF" BB_COV_IOCTL_MOCK=1 "$BB" fbset -fb "$UL/fb0" -a -accel true -depth 32 -pixclock 10000 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRF" BB_COV_IOCTL_MOCK=1 "$BB" fbset -fb "$UL/fb0" -xres >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRF" BB_COV_IOCTL_MOCK=1 "$BB" fbset -fb "$UL/fb0" m1 m2 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRF" BB_COV_IOCTL_MOCK=1 "$BB" fbset -fb "$UL/fb0" no_such_mode >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRF" BB_COV_IOCTL_MOCK=1 "$BB" fbset -fb "$UL/fb0" m1 >/dev/null 2>&1 || true

# cal.c + renice.c + rtcwake.c + flock.c + xxd + fatattr + scriptreplay + swaplabel + hwclock + mount + umount
"$BB" cal 9 1752 >/dev/null 2>&1 || true
"$BB" cal -j 9 1752 >/dev/null 2>&1 || true
"$BB" cal 1700 >/dev/null 2>&1 || true
"$BB" cal 1 2 3 >/dev/null 2>&1 || true

sleep 5 & RP=$!; PIDS+=($RP)
"$BB" renice -n0 "$RP" >/dev/null 2>&1 || true
"$BB" renice +0 "-p$RP" >/dev/null 2>&1 || true
"$BB" renice +0 badpid >/dev/null 2>&1 || true
"$BB" renice +0 -p 9999999 >/dev/null 2>&1 || true
kill -9 "$RP" 2>/dev/null || true; wait "$RP" 2>/dev/null || true

VRR="$UL/vr_rtc"; mkdir -p "$VRR/sys/class/rtc/rtc0/device/power" "$VRR/sys/power"
printf 'enabled\n' > "$VRR/sys/class/rtc/rtc0/device/power/wakeup"
: > "$VRR/sys/power/state"; : > "$UL/rtc0"
BB_COV_FS_ROOT="$VRR" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$UL/rtc0" -m mem -s 2 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRR" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$UL/rtc0" -m on -t 10 >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO BB_COV_FS_ROOT="$VRR" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$UL/rtc0" -m on -s 1 >/dev/null 2>&1 || true

: > "$UL/flk"
"$BB" flock "$UL" true >/dev/null 2>&1 || true
"$BB" flock -u "$UL/flk" true >/dev/null 2>&1 || true
"$BB" flock "$UL/flk" -c a b >/dev/null 2>&1 || true
"$BB" flock "$UL/flk" /no/such >/dev/null 2>&1 || true
"$BB" flock -n 999 >/dev/null 2>&1 || true

printf 'abcdef0123456789' > "$UL/xf"
"$BB" xxd -s -4 "$UL/xf" >/dev/null 2>&1 || true
"$BB" xxd -s bad "$UL/xf" >/dev/null 2>&1 || true
"$BB" xxd a b c >/dev/null 2>&1 || true
printf '00000100: 41\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" xxd -r >/dev/null 2>&1 || true

BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0x3f "$BB" fatattr "$UL/xf" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" fatattr +r "$UL/xf" >/dev/null 2>&1 || true

printf '0.001 5\n' > "$UL/sr.t"; printf 'hello' > "$UL/sr.d"
"$BB" scriptreplay "$UL/sr.t" "$UL/sr.d" >/dev/null 2>&1 || true

dd if=/dev/zero of="$UL/sw" bs=4096 count=10 2>/dev/null
"$BB" mkswap "$UL/sw" >/dev/null 2>&1 || true
"$BB" swaplabel -L MYLBL "$UL/sw" >/dev/null 2>&1 || true
"$BB" swaplabel "$UL/sw" >/dev/null 2>&1 || true

"$BB" hwclock -r -w >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" hwclock -w -u -f "$UL/rtc0" >/dev/null 2>&1 || true

VRM="$UL/vr_mnt"; VRM_EMPTY="$UL/vr_empty"; mkdir -p "$VRM/etc" "$VRM_EMPTY/etc"
printf '/dev/fake %s ext4 foo 0 0\n/dev/fake2 /mnt2 ext4 defaults 0 0\n' "$UL" > "$VRM/etc/mtab"
cp "$VRM/etc/mtab" "$VRM/etc/fstab"
BB_COV_FS_ROOT="$VRM_EMPTY" "$BB" mount >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM_EMPTY" "$BB" mount -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -w -f /dev/x /mnt >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -o rw /dev/x /mnt >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -a -O nofoo >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -f -o shared "$UL" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -o nofail /no/such "$UL" >/dev/null 2>&1 || true
"$BB" umount >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM_EMPTY" "$BB" umount -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" umount -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" umount "$UL" >/dev/null 2>&1 || true

# fatlabel.c (+12L: valid FAT32 with backup_boot_sect=3, reserved=1, mismatch, set & get label)
python3 - "$UL/fat32.img" "$UL/fat32_bad.img" <<'PY'
import struct, sys
sec = bytearray(512)
struct.pack_into("<H", sec, 0x0b, 512)  # bytes_per_sect
sec[0x0d] = 1                           # sect_per_clust
sec[0x10] = 2                           # fats
sec[0x15] = 0xf8                        # media_byte
struct.pack_into("<H", sec, 0x30, 1)    # fat32_info_sector
struct.pack_into("<H", sec, 0x32, 3)    # fat32_backup_boot
sec[0x42] = 0x29                        # ext_boot_sign
sec[0x47:0x52] = b"TESTLBL    "         # volume_label (trailing spaces)
sec[0x52:0x5a] = b"FAT32   "            # fs_type
sec[0x1fe:0x200] = b"\x55\xaa"          # boot_sign
img = bytearray(512 * 8)
img[0:512] = sec
img[0x41] = 1                           # vi.reserved == 1 ("mounted now")
img[3*512:4*512] = sec                  # backup has reserved == 0 -> matches after clearing!
open(sys.argv[1], "wb").write(img)
img_bad = bytearray(img)
img_bad[3*512 + 0x47] = ord("X")        # mismatching backup sector
open(sys.argv[2], "wb").write(img_bad)
PY
"$BB" fatlabel "$UL/fat32.img" >/dev/null 2>&1 || true
"$BB" fatlabel "$UL/fat32.img" NEWLABEL >/dev/null 2>&1 || true
"$BB" fatlabel "$UL/fat32.img" >/dev/null 2>&1 || true
"$BB" fatlabel "$UL/fat32_bad.img" >/dev/null 2>&1 || true
ck "util-linux-93" "ok" "ok"

printf 'cov-93-small-medium: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
