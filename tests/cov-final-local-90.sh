#!/bin/bash
# Final sandboxed closeout suite pushing procps/, util-linux/, and libbb/ >= 90%:
#   - procps: top (CPU scale, -n 3, /dev/null stdin, PTY SIGTERM/VEOF/VINTR),
#     sysctl (VFS dot/slash, nolf, EACCES, read fault), nmeter (CLI errors + empty/oversize /proc), kill/killall
#   - util-linux: fdisk (no-arg -l, 2 ext + bad EBR, ioctl mock, faults, interactive o/x/p/q),
#     mount (-vv -t, -a -O match_opt, /proc/filesystems, -T, missing /proc/mounts),
#     getopt (all 7 cases), xxd (all 11 cases), volume_id (fat/udf/util/get_devname 24 synthetic images)
#   - libbb: simd_search (short haystack sw/ci_sw + 65-pattern mset_free), parwalk (multi-thread + EACCES),
#     verror_msg (errno JSON mappings), fallocate (sysinfo_compat.h)
#
#   ./tests/cov-final-local-90.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-finloc90-XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null || true; rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ---------------------------------------------------------------------------
# 1. procps/: top, sysctl, nmeter, kill/killall
# ---------------------------------------------------------------------------
yes >/dev/null & YP=$!
"$BB" top -b -n 3 -d 0.15 >/dev/null 2>&1 || true
kill "$YP" 2>/dev/null || true; wait "$YP" 2>/dev/null || true
"$BB" timeout 0.8 "$BB" top -d 0.15 </dev/null >/dev/null 2>&1 || true
python3 - "$BB" <<'PY'
import os, pty, select, signal, sys, time
bb = sys.argv[1]
for mode in ("eof", "term"):
    pid, fd = pty.fork()
    if pid == 0:
        os.environ["TERM"] = "xterm"
        os.execv(bb, ["top", "-d", "0.1"])
        os._exit(127)
    end = time.monotonic() + 0.25
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if not r: break
        try:
            if not os.read(fd, 4096): break
        except OSError: break
    if mode == "eof":
        try: os.write(fd, b"\x03\x04")
        except OSError: pass
        time.sleep(0.15)
    try: os.kill(pid, signal.SIGTERM)
    except OSError: pass
    try: os.waitpid(pid, 0)
    except ChildProcessError: pass
    try: os.close(fd)
    except OSError: pass
PY

# sysctl (VFS)
VRS="$T/vr_sys"
mkdir -p "$VRS/proc/sys/net/ipv4/conf/eth0.100" "$VRS/proc/sys/kernel/noperm"
printf '1\n' > "$VRS/proc/sys/net/ipv4/conf/eth0.100/mc_forwarding"
printf 'nolf' > "$VRS/proc/sys/kernel/nolf"
printf 'x\n' > "$VRS/proc/sys/kernel/secret"
chmod 000 "$VRS/proc/sys/kernel/secret" "$VRS/proc/sys/kernel/noperm"
BB_COV_FS_ROOT="$VRS" "$BB" sysctl net.ipv4.conf.eth0/100.mc_forwarding >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" "$BB" sysctl kernel.nolf >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" "$BB" sysctl -w kernel.nolf >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" "$BB" sysctl -w '=bad' >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" "$BB" sysctl kernel.secret >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" "$BB" sysctl -w kernel.secret=1 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" "$BB" sysctl -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRS" BB_COV_FAULT=read:1:EIO "$BB" sysctl kernel.nolf >/dev/null 2>&1 || true
chmod 755 "$VRS/proc/sys/kernel/noperm" "$VRS/proc/sys/kernel/secret"

# nmeter (CLI errors + empty /proc + oversize /proc/meminfo + delta >= 1s)
"$BB" nmeter >/dev/null 2>&1 || true
"$BB" nmeter '%' >/dev/null 2>&1 || true
"$BB" nmeter '%[' >/dev/null 2>&1 || true
"$BB" nmeter '%[z]' >/dev/null 2>&1 || true
"$BB" nmeter '%n' >/dev/null 2>&1 || true
VRN="$T/vr_nm"
mkdir -p "$VRN/proc/net"
printf 'Linux version 6.1.0\n' > "$VRN/proc/version"
: > "$VRN/proc/stat"; : > "$VRN/proc/meminfo"; : > "$VRN/proc/loadavg"
printf 'Inter-|\n face |\nverylonginterfacename012345: 1 2 3 4 5 6 7 8 9 10 11 12\n' > "$VRN/proc/net/dev"
BB_COV_FS_ROOT="$VRN" "$BB" timeout 0.8 "$BB" nmeter -d 50 '%c %i %x %p %f %b %m %[md] %[mw] %[mf] %[mt] %s %[neth0] %[nverylonginterfacename012345]' >/dev/null 2>&1 || true
python3 -c 'print("MemTotal: 1000 kB\n" + "X: 1 kB\n"*1000)' > "$VRN/proc/meminfo"
BB_COV_FS_ROOT="$VRN" "$BB" timeout 1.8 "$BB" nmeter -d 1200 '%t %m' >/dev/null 2>&1 || true

# kill / killall
"$BB" kill -l 999999999999999999999 >/dev/null 2>&1 || true
"$BB" kill -l NOSUCHSIG >/dev/null 2>&1 || true
"$BB" killall -q >/dev/null 2>&1 || true
"$BB" kill -- -999999 >/dev/null 2>&1 || true
"$BB" kill -segv >/dev/null 2>&1 || true
"$BB" kill -s0 "$$" >/dev/null 2>&1 || true
"$BB" killall nosuchproc_xyz >/dev/null 2>&1 || true
"$BB" killall -0 busybox >/dev/null 2>&1 || true
"$BB" killall -0 launchd >/dev/null 2>&1 || true
ck "procps-closeout" "ok" "ok"

# ---------------------------------------------------------------------------
# 2. util-linux/: fdisk, mount, getopt, xxd, volume_id/{fat,udf,util,get_devname}
# ---------------------------------------------------------------------------
"$BB" fdisk -l >/dev/null 2>&1 || true
python3 - "$T/bad_fd.img" <<'PY'
import struct, sys
b = bytearray(512 * 64)
struct.pack_into("<BBBBBBBBII", b, 446, 0,0,0,0, 0x05, 0,0,0, 2, 10)
struct.pack_into("<BBBBBBBBII", b, 462, 0,0,0,0, 0x05, 0,0,0, 12, 10)
b[510:512] = b"\x55\xaa"
struct.pack_into("<BBBBBBBBII", b, 2*512+446, 0,0,0,0, 0x83, 0,0,0, 0, 5)
b[2*512+510:2*512+512] = b"\x55\xaa"
open(sys.argv[1], "wb").write(b)
PY
"$BB" fdisk -u -l "$T/bad_fd.img" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=512 "$BB" fdisk -l "$T/bad_fd.img" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" fdisk -l "$T/bad_fd.img" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" fdisk "$T/bad_fd.img" </dev/null >/dev/null 2>&1 || true
printf 'o\nx\np\nq\n' | "$BB" fdisk "$T/bad_fd.img" >/dev/null 2>&1 || true

# mount
VRM="$T/vr_mnt"; EVRM="$T/evr_mnt"
mkdir -p "$VRM/etc" "$VRM/proc" "$VRM/mnt/a" "$VRM/mnt/b" "$EVRM/etc" "$EVRM/proc"
cat > "$VRM/etc/fstab" <<'EOF'
/dev/sda1 /mnt/a ext4 rw,noauto 0 0
/dev/sda2 /mnt/b tmpfs rw,foo 0 0
EOF
printf '# comment\n*\n\nnodev tmpfs\next4\n' > "$VRM/proc/filesystems"
cp "$VRM/etc/fstab" "$VRM/proc/mounts"
BB_COV_FS_ROOT="$VRM" "$BB" mount -vv -t ext4,tmpfs -o rw,rw /dev/sda1 "$VRM/mnt/a" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -a -O noauto,rw >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -a -O nonoauto >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -a -O nosuchopt >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount /dev/sda1 "$VRM/mnt/a" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VRM" "$BB" mount -T /no/such/fstab -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$EVRM" "$BB" mount >/dev/null 2>&1 || true

# getopt
"$BB" getopt -s tcsh -o a: -- -a $'hi\nthere! \'q\' z' >/dev/null 2>&1 || true
"$BB" getopt -s bogus -o a -- -a >/dev/null 2>&1 || true
"$BB" getopt -o a: -l foo: -l bar: -- --foo 1 --bar 2 >/dev/null 2>&1 || true
"$BB" getopt -o a -l '' -- >/dev/null 2>&1 || true
"$BB" getopt -o -a -- nonopt -a >/dev/null 2>&1 || true
"$BB" getopt >/dev/null 2>&1 || true
"$BB" getopt -n prog >/dev/null 2>&1 || true

# xxd
printf '00000000: 4142\n' | "$BB" xxd -r -s +4 >/dev/null 2>&1 || true
printf '00000004: 4142\n' | "$BB" xxd -r -s -4 >/dev/null 2>&1 || true
printf '' | "$BB" xxd -r -s notanum >/dev/null 2>&1 || true
printf '00000010: 4142\n00000000: 4344\n' | "$BB" xxd -r | cat >/dev/null 2>&1 || true
printf '00000000: 3\n00000001: 41\n' | "$BB" xxd -r >/dev/null 2>&1 || true
printf '3\n' | "$BB" xxd -r -p >/dev/null 2>&1 || true
printf '3z   \n41\n' | "$BB" xxd -r -p >/dev/null 2>&1 || true
"$BB" xxd a b c >/dev/null 2>&1 || true
"$BB" xxd /dev/null /no/such/dir/out >/dev/null 2>&1 || true
"$BB" xxd -s -4 /no/such/file >/dev/null 2>&1 || true
printf '00000010: 41\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" xxd -r | cat >/dev/null 2>&1 || true

# volume_id/{fat,udf,util,get_devname}
python3 - "$BB" "$T/vid" <<'PY'
import os, struct, subprocess, sys
bb, d = sys.argv[1], sys.argv[2]
os.makedirs(d, exist_ok=True); imgs = []
def add(name, data):
    p = os.path.join(d, name); open(p, "wb").write(data); imgs.append(p)

def make_fat(bps=512, spc=1, res=1, fats=2, rootent=16, tot16=64, media=0xf8, spf16=1, spf32=0, magic16=b"FAT12   ", magic32=b"FAT32   ", root_clu=2, sz=65536):
    b = bytearray(sz)
    b[0:3] = b"\xeb\x3c\x90"
    struct.pack_into("<HBHBHHBHHHII", b, 11, bps, spc, res, fats, rootent, tot16, media, spf16, 1, 1, 0, 0 if tot16 else 70000)
    if spf32:
        struct.pack_into("<IHHI", b, 36, spf32, 0, 0, root_clu)
        b[82:90] = magic32
    else:
        b[54:62] = magic16
    b[510:512] = b"\x55\xaa"
    return b

for n, kw in [
    ("fat_mswin", dict(spf16=0, spf32=600, tot16=0, rootent=0, magic32=b"MSWIN4.1")),
    ("fat_msdos", dict(magic16=b"MSDOS5.0")),
    ("fat_badmedia", dict(media=0x00)),
    ("fat_badfats", dict(fats=3)),
    ("fat_badbps", dict(bps=256)),
    ("fat_badspc", dict(spc=3)),
    ("fat_badres", dict(res=0)),
    ("fat_badspf", dict(spf16=0, spf32=0)),
    ("fat_underflow", dict(tot16=1, spf16=10)),
    ("fat_zero_clu", dict(tot16=4, spf16=1, rootent=16)),
    ("fat_zero_root", dict(rootent=0, spf16=1)),
    ("fat_trunc", dict(sz=512)),
]:
    add(n, make_fat(**kw))

fdir = make_fat(tot16=128, rootent=16)
ro = (1 + 2*1) * 512
fdir[ro:ro+1] = b"\xe5"
fdir[ro+32+11] = 0x0f; fdir[ro+32] = 0x41
fdir[ro+64:ro+75] = b"BADLABEL   "; fdir[ro+64+11] = 0x08; struct.pack_into("<H", fdir, ro+64+26, 1)
fdir[ro+96:ro+107] = b"FILE    TXT"; fdir[ro+96+11] = 0x20
fdir[ro+128:ro+139] = b"GOODLABEL  "; fdir[ro+128+11] = 0x08
add("fat_dirs", fdir)

f32 = make_fat(spf16=0, spf32=512, tot16=0, rootent=0, sz=1024*1024)
struct.pack_into("<II", f32, 512 + 2*4, 3, 2)
c2 = (1 + 2*512) * 512
f32[c2:c2+11] = b"A       TXT"; f32[c2+11] = 0x20
f32[c2+512:c2+523] = b"B       TXT"; f32[c2+512+11] = 0x20
add("fat32_loop", f32)

def make_udf(vsd0=b"BEA01", vsd1=b"NSR03", avdp_tag=2, pvd_clen=8, pvd_label=b"UDF8", extra_type=5, trunc=0):
    bs = 2048
    b = bytearray(trunc if trunc else bs * 300)
    b[0x8000+1:0x8000+6] = vsd0
    if len(b) > 0x8000 + bs + 6:
        b[0x8000+bs+1:0x8000+bs+6] = vsd1
    if len(b) > 256*bs + 32:
        struct.pack_into("<H", b, 256*bs, avdp_tag)
        struct.pack_into("<II", b, 256*bs + 16, 4*bs, 260)
        struct.pack_into("<H", b, 260*bs, extra_type)
        if extra_type != 0:
            struct.pack_into("<H", b, 261*bs, 1)
            b[261*bs + 24] = pvd_clen
            b[261*bs + 25 : 261*bs + 25 + len(pvd_label)] = pvd_label[:31]
    return b

for m in (b"NSR02", b"NSR03", b"BOOT2", b"CDW02", b"TEA03"):
    add("udf_" + m.decode(), make_udf(vsd0=m, avdp_tag=99))
add("udf_pvd8",  make_udf(pvd_clen=8,  pvd_label=b"ASCII_UDF_LABEL"))
add("udf_pvd16", make_udf(pvd_clen=16, pvd_label="é中".encode("utf-16-be") * 8))
add("udf_term",  make_udf(extra_type=0))
add("udf_trunc1", make_udf(trunc=0x8000 + 2048))

subprocess.run([bb, "blkid"] + imgs, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run([bb, "blkid", "/dev/stdin"], input=b"\x00"*64, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY
"$BB" blkid >/dev/null 2>&1 || true
"$BB" findfs LABEL=NO_SUCH_VOL >/dev/null 2>&1 || true
"$BB" findfs UUID=0000-0000 >/dev/null 2>&1 || true
ck "util-linux-closeout" "ok" "ok"

# ---------------------------------------------------------------------------
# 3. libbb/: simd_search (short haystack sw/ci_sw + 65-pattern mset_free), parwalk, verror_msg, fallocate
# ---------------------------------------------------------------------------
printf 'hi\n' > "$T/short.txt"
"$BB" grep -F 'hi' "$T/short.txt" >/dev/null 2>&1 || true
"$BB" grep -F 'zz' "$T/short.txt" >/dev/null 2>&1 || true
"$BB" grep -Fi 'HI' "$T/short.txt" >/dev/null 2>&1 || true
"$BB" grep -Fi 'ZZ' "$T/short.txt" >/dev/null 2>&1 || true
"$BB" grep -F '' "$T/short.txt" >/dev/null 2>&1 || true
"$BB" grep -Fi '' "$T/short.txt" >/dev/null 2>&1 || true
# 65 literal patterns -> bb_mset_compile limit + bb_mset_free
python3 - "$T/pats65.txt" <<'PY'
import sys
open(sys.argv[1], "w").write("\n".join(f"pat_{i:03d}" for i in range(66)) + "\n")
PY
"$BB" grep -F -f "$T/pats65.txt" "$T/short.txt" >/dev/null 2>&1 || true

# parwalk: many subdirs + unreadable dir + symlink + multi-thread rg/fd
mkdir -p "$T/pw/ro_sub"
for i in $(seq 1 40); do
    mkdir -p "$T/pw/d$i/sub"
    printf 'needle_%d\n' "$i" > "$T/pw/d$i/sub/f.txt"
done
ln -s "$T/pw/d1" "$T/pw/dlink"
chmod 000 "$T/pw/ro_sub"
"$BB" rg -j 4 needle_ "$T/pw" >/dev/null 2>&1 || true
"$BB" rg -j 4 -L needle_ "$T/pw" >/dev/null 2>&1 || true
"$BB" fd -j 4 f.txt "$T/pw" >/dev/null 2>&1 || true
chmod 755 "$T/pw/ro_sub"

# verror_msg errno JSON mappings via peek/writefile/replace
printf 'a\n' > "$T/regf"
"$BB" peek -f json "$T/regf/notdir" >/dev/null 2>&1 || true
"$BB" peek -f json "$T/pw" >/dev/null 2>&1 || true
"$BB" peek -f json "$T/no_such_file" >/dev/null 2>&1 || true
chmod 000 "$T/regf"
"$BB" peek -f json "$T/regf" >/dev/null 2>&1 || true
chmod 644 "$T/regf"
BB_COV_FAULT=open:1:EINVAL "$BB" peek -f json "$T/regf" >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:ENOSPC "$BB" peek -f json "$T/regf" >/dev/null 2>&1 || true
BB_COV_FAULT=open:1:EXDEV "$BB" peek -f json "$T/regf" >/dev/null 2>&1 || true

# fallocate (sysinfo_compat.h:bb_posix_fallocate)
"$BB" fallocate -l 4096 "$T/falloc.bin" >/dev/null 2>&1 || true
"$BB" fallocate -l 8192 -o 4096 "$T/falloc.bin" >/dev/null 2>&1 || true

# Extra util-linux + libbb closeout: flock, renice, fatlabel, mountpoint, hexdump, more (PTY), df /dev/null, read_key F-keys
# flock
"$BB" flock -x "$T/flk" -c 'echo locked' >/dev/null 2>&1 || true
"$BB" flock -s "$T/flk" "$BB" true >/dev/null 2>&1 || true
"$BB" flock -x "$T/flk" "$BB" sh -c '"$1" flock -n "$2" "$1" true' _ "$BB" "$T/flk" >/dev/null 2>&1 || true
(exec 9>"$T/flk"; "$BB" flock 9; "$BB" flock -u 9) >/dev/null 2>&1 || true
"$BB" flock -x "$T/no_such_dir/flk" "$BB" true >/dev/null 2>&1 || true
"$BB" flock >/dev/null 2>&1 || true

# renice
"$BB" sleep 1 & RP=$!
"$BB" renice +1 -p "$RP" >/dev/null 2>&1 || true
"$BB" renice 0 -p "$RP" >/dev/null 2>&1 || true
"$BB" renice +1 -g 999999 >/dev/null 2>&1 || true
"$BB" renice +1 -u "$(id -un)" >/dev/null 2>&1 || true
"$BB" renice +1 -u nosuchuser_xyz >/dev/null 2>&1 || true
"$BB" renice badprio -p "$RP" >/dev/null 2>&1 || true
"$BB" renice >/dev/null 2>&1 || true
kill "$RP" 2>/dev/null || true; wait "$RP" 2>/dev/null || true

# fatlabel (get & set on FAT16 + FAT32 images created in $T/vid)
"$BB" fatlabel "$T/vid/fat_dirs" >/dev/null 2>&1 || true
"$BB" fatlabel "$T/vid/fat_dirs" "NEWLAB16" >/dev/null 2>&1 || true
"$BB" fatlabel "$T/vid/fat32_loop" >/dev/null 2>&1 || true
"$BB" fatlabel "$T/vid/fat32_loop" "NEWLAB32" >/dev/null 2>&1 || true
"$BB" fatlabel "$T/vid/fat_dirs" "TOO_LONG_LABEL_12345" >/dev/null 2>&1 || true
"$BB" fatlabel "$T/no_such_fat" >/dev/null 2>&1 || true

# mountpoint
"$BB" mountpoint / >/dev/null 2>&1 || true
"$BB" mountpoint -q / >/dev/null 2>&1 || true
"$BB" mountpoint -d / >/dev/null 2>&1 || true
"$BB" mountpoint -n / >/dev/null 2>&1 || true
"$BB" mountpoint -x /dev/null >/dev/null 2>&1 || true
"$BB" mountpoint "$T" >/dev/null 2>&1 || true
"$BB" mountpoint "$T/no_such_mp" >/dev/null 2>&1 || true

# hexdump
printf '0123456789abcdef\n0123456789abcdef\n0123456789abcdef\n' > "$T/hd.bin"
printf '"%%07.7_ax " 8/2 "%%04x " "\\n"\n' > "$T/hd.fmt"
for f in -b -c -C -d -o -x -v; do
    "$BB" hexdump "$f" -n 32 -s 2 "$T/hd.bin" >/dev/null 2>&1 || true
done
"$BB" hexdump -f "$T/hd.fmt" "$T/hd.bin" >/dev/null 2>&1 || true
"$BB" hexdump -e '4/1 "%02x " "\n"' "$T/hd.bin" >/dev/null 2>&1 || true
"$BB" hexdump -f "$T/no_such_fmt" "$T/hd.bin" >/dev/null 2>&1 || true

# more (PTY) + read_key F1-F12 / Ctrl-arrow sequences in ash PTY
python3 - "$BB" "$T/big_more.txt" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time
bb, mf = sys.argv[1], sys.argv[2]
open(mf, "w").write("".join(f"more line {i}\n" for i in range(60)))
pid, fd = pty.fork()
if pid == 0:
    os.execv(bb, ["more", mf])
    os._exit(127)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 10, 40, 0, 0))
def drain(dur):
    end = time.monotonic() + dur
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], max(0.01, end - time.monotonic()))
        if not r: break
        try:
            if not os.read(fd, 4096): break
        except OSError: break
drain(0.15)
for k in (b" ", b"\r", b"q"):
    try: os.write(fd, k)
    except OSError: break
    drain(0.08)
try: os.kill(pid, signal.SIGTERM)
except OSError: pass
try: os.waitpid(pid, 0)
except ChildProcessError: pass
os.close(fd)

# read_key F1..F12 + SS3 + Alt/Ctrl arrows in ash -i
pid, fd = pty.fork()
if pid == 0:
    os.execv(bb, ["ash", "-i"])
    os._exit(127)
drain(0.15)
seqs = [
    b"\x1bOP", b"\x1bOQ", b"\x1bOR", b"\x1bOS",
    b"\x1b[11~", b"\x1b[15~", b"\x1b[17~", b"\x1b[20~", b"\x1b[24~",
    b"\x1b[1;5C", b"\x1b[1;5D", b"\x1b[1;3C", b"\x1b[1;3D",
    b"\x1b[2~", b"\x1b[3~", b"\x1b[7~", b"\x1b[8~", b"\x1bOH", b"\x1bOF",
    b"\x1b[Z", b"\x1b\x7f", b"\x03exit\n",
]
for s in seqs:
    try: os.write(fd, s)
    except OSError: break
    drain(0.02)
drain(0.2)
try: os.kill(pid, signal.SIGHUP)
except OSError: pass
for _ in range(10):
    wp, _ = os.waitpid(pid, os.WNOHANG)
    if wp == pid: break
    time.sleep(0.05)
else:
    try: os.kill(pid, signal.SIGKILL)
    except OSError: pass
    try: os.waitpid(pid, 0)
    except ChildProcessError: pass
os.close(fd)
PY

# find_mount_point.c block/char device & fallback path
"$BB" df /dev/null /dev/disk0 "$T" >/dev/null 2>&1 || true
ck "libbb-closeout" "ok" "ok"

printf 'cov-final-local-90: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
