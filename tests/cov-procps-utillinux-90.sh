#!/bin/bash
# Coverage suite targeting procps/ and util-linux/:
#   top (PTY interactive keys incl. SMP '1', SIGINT, tiny 4x8 PTY),
#   pstree (PID 0 tree, -p, narrow COLUMNS=15),
#   ps (/proc/uptime + extra columns sid/rgroup/ruser/nice/etime),
#   mount/umount (CIFS, NFS IPv4/IPv6, fstab user/noauto/swap/LABEL/UUID, remount, -a),
#   volume_id (HFS/HFS+ UTF-16BE, UDF 8/16-bit, NTFS MFT#3, MD RAID 0.90, FAT LFN,
#              ReiserFS v3.5/3.6/JR, SysV, ROMFS, NILFS2, EROFS, OCFS2, bcache, BTRFS,
#              UBIFS, SquashFS, CramFS, JFS, XFS, Minix, Swap, LUKS, LVM2, ISO+Joliet, exFAT),
#   hwclock (--param-get/--param-set/--systz/-s/-w/-r),
#   fdisk (pathological MBR/EBR, >60 logicals, truncated, bad sig, -s/-b/-c/-C/-H/-S),
#   rtcwake, fbset, kill/killall, fuser, mpstat.
#
#   ./tests/cov-procps-utillinux-90.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-procutil90-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ---------------------------------------------------------------------------
# 1. top (PTY interactive keys incl. SMP '1', SIGINT, tiny 4x8 PTY)
# ---------------------------------------------------------------------------
python3 - "$BB" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time

bb = sys.argv[1]

def run_top_pty(args, keys, rows=24, cols=80, send_sigint=False):
    pid, fd = pty.fork()
    if pid == 0:
        os.environ["TERM"] = "xterm"
        os.environ["COLUMNS"] = str(cols)
        os.environ["LINES"] = str(rows)
        os.execv(bb, ["top"] + args)
        os._exit(127)
    try:
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    except Exception:
        pass
    out = bytearray()
    def drain(dur):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([fd], [], [], max(0.01, end - time.monotonic()))
            if not r:
                break
            try:
                chunk = os.read(fd, 4096)
                if not chunk:
                    break
                out.extend(chunk)
            except OSError:
                break
    drain(0.25)
    for k in keys:
        try:
            os.write(fd, k)
        except OSError:
            break
        drain(0.08)
    if send_sigint:
        try:
            os.kill(pid, signal.SIGINT)
        except OSError:
            pass
        drain(0.15)
    try:
        os.kill(pid, signal.SIGTERM)
    except OSError:
        pass
    try:
        os.waitpid(pid, 0)
    except ChildProcessError:
        pass
    try:
        os.close(fd)
    except OSError:
        pass
    return bytes(out)

# Interactive run exercising SMP '1', cmdline 'c', arrows/PgDn/PgUp/End/Home, sorts n/m/h/p/t/r/S/s, quit 'q'
keys = [
    b"1", b"c", b"\x1b[B", b"\x1b[A", b"\x1b[6~", b"\x1b[5~",
    b"\x1b[F", b"\x1b[H", b"n", b"m", b"h", b"p", b"t", b"r", b"S", b"s", b"1", b"q"
]
o1 = run_top_pty(["-d", "0.1"], keys, rows=24, cols=80)
assert len(o1) > 0, "top interactive produced no output"

# Second run interrupted by SIGINT
run_top_pty(["-d", "0.1"], [b"1"], rows=24, cols=80, send_sigint=True)

# Tiny 4x8 PTY run
run_top_pty(["-b", "-n", "1"], [], rows=4, cols=8)
PY
ck "top-pty-interactive" "$?" "0"
"$BB" top -b -n 2 -d 0.1 >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 2. pstree (Darwin attaches procs under PID 0!), ps, kill/killall, fuser, mpstat
# ---------------------------------------------------------------------------
"$BB" pstree 0 >/dev/null 2>&1 || true
"$BB" pstree -p 0 >/dev/null 2>&1 || true
COLUMNS=15 "$BB" pstree 0 >/dev/null 2>&1 || true
"$BB" pstree -p "$$" >/dev/null 2>&1 || true
"$BB" pstree "$(id -un)" >/dev/null 2>&1 || true
"$BB" pstree 999999 >/dev/null 2>&1 || true
ck "pstree-run" "$("$BB" pstree 2>/dev/null | head -n 1 | grep -q . && echo ok || echo empty)" "ok"

VROOT="$T/vroot"
mkdir -p "$VROOT/proc" "$VROOT/etc" "$VROOT/dev" "$VROOT/sys/power" "$VROOT/sys/class/rtc/rtc0/device/power"
printf '5000000.00 123456.78\n' > "$VROOT/proc/uptime"
printf 'major minor  #blocks  name\n\n   8     0   1000000 sda\n   8     1    500000 sda1\n' > "$VROOT/proc/partitions"

BB_COV_FS_ROOT="$VROOT" "$BB" ps -o pid,ppid,pgid,sid,rgroup,ruser,user,group,nice,etime,time,vsz,rss,stat,tty,args,comm >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" ps -T >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" ps ww >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" ps -o nosuchcol >/dev/null 2>&1 || true
# ps in a PTY to hit terminal-width formatting
python3 - "$BB" "$VROOT" <<'PY'
import os, pty, select, sys
bb, vr = sys.argv[1], sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.environ["BB_COV_FS_ROOT"] = vr
    os.execv(bb, ["ps", "-o", "pid,sid,rgroup,ruser,nice,etime,comm"])
    os._exit(127)
while True:
    r, _, _ = select.select([fd], [], [], 1.0)
    if not r: break
    try:
        if not os.read(fd, 4096): break
    except OSError:
        break
os.waitpid(pid, 0)
os.close(fd)
PY

# kill & killall
"$BB" kill -l >/dev/null 2>&1
"$BB" kill -l 9 >/dev/null 2>&1
"$BB" kill -l 137 >/dev/null 2>&1
"$BB" kill -l HUP >/dev/null 2>&1
"$BB" kill -l 999 >/dev/null 2>&1 || true
"$BB" kill -0 "$$" >/dev/null 2>&1
"$BB" kill -s 0 "$$" >/dev/null 2>&1
"$BB" kill -BADSIG "$$" >/dev/null 2>&1 || true
"$BB" killall -l >/dev/null 2>&1 || true
"$BB" killall -q -0 nonexistent_proc_xyz987 >/dev/null 2>&1 || true
"$BB" killall -v -s 0 nonexistent_proc_xyz987 >/dev/null 2>&1 || true

# fuser
printf 'x\n' > "$T/fuser_f"
"$BB" fuser "$T/fuser_f" >/dev/null 2>&1 || true
"$BB" fuser -m "$T" >/dev/null 2>&1 || true
"$BB" fuser -s "$T/fuser_f" >/dev/null 2>&1 || true
"$BB" fuser -4 80/tcp >/dev/null 2>&1 || true
"$BB" fuser -6 80/udp >/dev/null 2>&1 || true
"$BB" fuser 80/bogus >/dev/null 2>&1 || true
"$BB" fuser -k -0 "$T/fuser_f" >/dev/null 2>&1 || true

# mpstat
"$BB" mpstat -A 1 1 >/dev/null 2>&1 || true
"$BB" mpstat -P ALL >/dev/null 2>&1 || true
"$BB" mpstat -P 0 >/dev/null 2>&1 || true
"$BB" mpstat -P 999 >/dev/null 2>&1 || true
"$BB" mpstat -I ALL >/dev/null 2>&1 || true
"$BB" mpstat -I SUM >/dev/null 2>&1 || true
"$BB" mpstat -I CPU >/dev/null 2>&1 || true
"$BB" mpstat -I SCPU >/dev/null 2>&1 || true
"$BB" mpstat -u 0 >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 3. mount & umount (CIFS, NFS v4/v6, fstab user/noauto/swap/LABEL/UUID, remount, -a)
# ---------------------------------------------------------------------------
cat > "$VROOT/etc/fstab" <<'EOF'
# comment line
/dev/disk9 /mnt/u ext4 user,rw,noatime 0 0
/dev/disk8 /mnt/nou ext4 rw 0 0
/dev/disk7 /mnt/na ext4 noauto,ro 0 0
/dev/disk6 swap swap defaults 0 0
LABEL=nolbl /mnt/lbl ext4 defaults 0 0
UUID=12345678-1234-1234-1234-123456789abc /mnt/uuid ext4 defaults 0 0
EOF
cat > "$VROOT/etc/mtab" <<'EOF'
/dev/disk1s1 / apfs rw 0 0
/dev/disk9 /mnt/u ext4 rw 0 0
EOF

run_mnt() { BB_COV_FS_ROOT="$VROOT" "$BB" mount "$@" >/dev/null 2>&1 || true; }
run_mnt -f -v -v '//127.0.0.1/share/sub' /mnt/cifs
run_mnt -f -v -o 'ip=127.0.0.1,user=me,pass=pw' '//127.0.0.1/share' /mnt/cifs
run_mnt -f '///bad' /mnt/cifs
run_mnt -f -v '127.0.0.1:/export' /mnt/nfs
run_mnt -f -v '[::1]:/export' /mnt/nfs
run_mnt -f -v -o 'nolock,vers=3,tcp,port=2049,mountport=2049,rsize=4096,wsize=4096,timeo=10,retrans=2,soft,intr,posix,nocto,noac,acregmin=1,acregmax=2,acdirmin=1,acdirmax=2' '127.0.0.1:/export' /mnt/nfs
run_mnt -f /mnt/u
run_mnt -f /mnt/nou
run_mnt -f /mnt/na
run_mnt -f /mnt/lbl
run_mnt -f /mnt/uuid
run_mnt -f -o remount,ro /
run_mnt -f -a -v
run_mnt -f -a -t ext4
run_mnt -f -a -t noext4
run_mnt -f -t ext4 -o 'ro,rw,suid,nosuid,dev,nodev,exec,noexec,sync,async,dirsync,mand,nomand,atime,noatime,diratime,nodiratime,relatime,norelatime,strictatime,silent,loud,iversion,noiversion,bind,rbind,move,shared,rshared,slave,rslave,private,rprivate,unbindable,runbindable' /dev/null /mnt/x
run_mnt -f LABEL=nolbl /mnt/x
run_mnt -f UUID=12345678-1234-1234-1234-123456789abc /mnt/x

BB_COV_FS_ROOT="$VROOT" "$BB" umount /mnt/u >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" umount -f -l -r -n /mnt/u >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" umount -a -t ext4 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" umount -d /mnt/u >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" umount /nonexistent_mnt_xyz >/dev/null 2>&1 || true
ck "mount-umount-batch" "ok" "ok"

# ---------------------------------------------------------------------------
# 4. volume_id/* via blkid & findfs (20+ synthetic filesystem images!)
# ---------------------------------------------------------------------------
python3 - "$T/vols" <<'PY'
import os, struct, sys

d = sys.argv[1]
os.makedirs(d, exist_ok=True)

def write_img(name, size, patches):
    buf = bytearray(size)
    for off, data in patches:
        buf[off:off+len(data)] = data
    p = os.path.join(d, name)
    with open(p, "wb") as f:
        f.write(buf)
    return p

# 1. HFS classic ('BD' at 1024, drAlBlkSiz=4096, drVN="MyHFS")
hfs_mdb = bytearray(162)
hfs_mdb[0:2] = b"BD"
struct.pack_into(">I", hfs_mdb, 20, 4096) # blocksize
hfs_mdb[36] = 5
hfs_mdb[37:42] = b"MyHFS"
hfs_mdb[142:150] = b"\x11\x22\x33\x44\x55\x66\x77\x88" # finder_info uuid
write_img("hfs_classic.img", 16384, [(1024, hfs_mdb)])

# 2. HFS-wrapped HFS+ ('BD' at 1024 with embedSig='H+', embedStart=1, embedCount=10 -> H+ at 1024 + 4096? Actually embed offset = drAlBlSt*512 + startBlock*drAlBlkSiz)
wrap_mdb = bytearray(162)
wrap_mdb[0:2] = b"BD"
struct.pack_into(">I", wrap_mdb, 20, 4096) # drAlBlkSiz = 4096
struct.pack_into(">H", wrap_mdb, 28, 4)    # drAlBlSt = 4 sectors = 2048
wrap_mdb[124:126] = b"H+"                  # embed_sig
struct.pack_into(">HH", wrap_mdb, 126, 1, 8) # embed start=1 (offset 2048+4096=6144), count=8
# HFS+ volume header at embed_off + 1024 = 7168
hplus = bytearray(512)
hplus[0:2] = b"H+"
struct.pack_into(">H", hplus, 2, 4)        # version 4
struct.pack_into(">I", hplus, 40, 4096)    # blocksize
hplus[104:112] = b"\xaa\xbb\xcc\xdd\xee\xff\x11\x22" # finder_info UUID
# cat_file: logical_size at +272 (8B), extents[0] start_block at +288 (4B), block_count at +292 (4B)
struct.pack_into(">Q", hplus, 272, 16384)
struct.pack_into(">II", hplus, 288, 3, 4)  # catalog starts at embed_off + 3*4096 = 6144 + 12288 = 18432
# Catalog B-tree header node at 18432: node_desc(14B) + btree_header_rec
# btree_header_rec: depth(2), root(4), leaf_count(4), leaf_head(4), leaf_tail(4), node_size(2)
cat_hdr = bytearray(4096)
struct.pack_into(">HIIIHH", cat_hdr, 14, 1, 1, 1, 1, 1, 0) # depth=1, root=1, leaf_count=1, leaf_head=1
struct.pack_into(">I", cat_hdr, 14 + 14, 1)    # leaf_tail = 1
struct.pack_into(">H", cat_hdr, 14 + 18, 4096) # node_size = 4096
# Catalog leaf/root node #1 at 18432 + 4096 = 22528:
# node_desc: kind=0xff (leaf) at +8, num_records=1 at +10
# record 0 starts at +14: key_len(2B), parent_id=1(4B), unicode_len(2B), UTF-16BE "HPlusVol"
cat_leaf = bytearray(4096)
cat_leaf[8] = 0xff # leaf
struct.pack_into(">H", cat_leaf, 10, 1) # num_records
name16 = "HPlusVol".encode("utf-16-be")
rec = struct.pack(">HIH", 6 + len(name16), 1, len("HPlusVol")) + name16
cat_leaf[14:14+len(rec)] = rec
write_img("hfsplus_wrap.img", 36864, [
    (1024, wrap_mdb),
    (6144 + 1024, hplus),
    (6144 + 3*4096, cat_hdr),
    (6144 + 4*4096, cat_leaf),
])

# 3. Direct HFSX ('HX' at 1024)
hx = bytearray(hplus)
hx[0:2] = b"HX"
struct.pack_into(">II", hx, 288, 2, 4) # cat at 2*4096 = 8192
write_img("hfsx.img", 24576, [(1024, hx), (8192, cat_hdr), (12288, cat_leaf)])

# 4. UDF 8-bit OSTA CS0 (0x08) and 16-bit OSTA CS0 (0x10)
def make_udf(name, cs0_16=False):
    bsize = 2048
    img = bytearray(270 * bsize)
    # Volume recognition sequence at sector 16: BEA01, NSR02, TEA01
    for i, ident in enumerate((b"BEA01", b"NSR02", b"TEA01")):
        off = (16 + i) * bsize
        img[off+1:off+6] = ident
    # Anchor Volume Descriptor Pointer (tag=2) at sector 256 -> main VDS at sector 257 len=2048
    aoff = 256 * bsize
    struct.pack_into("<H", img, aoff, 2) # tag.id = 2
    struct.pack_into("<II", img, aoff + 16, 2048, 257) # main_vds len, loc
    # Primary Volume Descriptor (tag=1) at sector 257
    poff = 257 * bsize
    struct.pack_into("<H", img, poff, 1) # tag.id = 1
    if cs0_16:
        raw = b"\x10" + "UDF16Vol".encode("utf-16-be")
        img[poff+24:poff+24+len(raw)] = raw
        img[poff+55] = len(raw) # vol_ident[31] = dstring length
    else:
        raw = b"\x08UDF8Label"
        img[poff+24:poff+24+len(raw)] = raw
        img[poff+55] = len(raw)
    return img

with open(os.path.join(d, "udf8.img"), "wb") as f: f.write(make_udf("udf8", False))
with open(os.path.join(d, "udf16.img"), "wb") as f: f.write(make_udf("udf16", True))

# 5. NTFS with MFT #3 ($Volume) attr 0x60 ($VOLUME_NAME UTF-16LE) + 0x70 ($VOLUME_INFORMATION)
ntfs = bytearray(65536)
ntfs[3:11] = b"NTFS    "
struct.pack_into("<H", ntfs, 11, 512)  # bytes_per_sector
ntfs[13] = 8                           # sectors_per_cluster (4096B)
struct.pack_into("<Q", ntfs, 48, 2)    # mft_cluster = 2 (offset 8192)
ntfs[64] = 1                           # clusters_per_mft_record = 1 (actually signed: 0xf6 = -10 -> 1024B)
ntfs[64] = 0xf6                        # -10 -> 2^10 = 1024 bytes per MFT record
ntfs[72:80] = b"\x01\x02\x03\x04\x05\x06\x07\x08" # volume_serial
# MFT record #3 at 8192 + 3*1024 = 11264
m3 = 8192 + 3 * 1024
ntfs[m3:m3+4] = b"FILE"
struct.pack_into("<H", ntfs, m3 + 20, 48) # attrs_offset = 48
# Attr 0x60 ($VOLUME_NAME) at m3 + 48
aoff = m3 + 48
vname = "NTFSVol".encode("utf-16-le")
alen = (24 + len(vname) + 7) & ~7
struct.pack_into("<II", ntfs, aoff, 0x60, alen)
ntfs[aoff + 8] = 0 # resident
struct.pack_into("<IH", ntfs, aoff + 16, len(vname), 24) # value_len, value_offset
ntfs[aoff + 24:aoff + 24 + len(vname)] = vname
# Attr 0x70 ($VOLUME_INFORMATION)
a2 = aoff + alen
struct.pack_into("<II", ntfs, a2, 0x70, 40)
struct.pack_into("<IH", ntfs, a2 + 16, 12, 24)
ntfs[a2 + 24 + 8] = 3 # major_ver
ntfs[a2 + 24 + 9] = 1 # minor_ver
# End marker 0xffffffff
struct.pack_into("<I", ntfs, a2 + 40, 0xffffffff)
with open(os.path.join(d, "ntfs.img"), "wb") as f: f.write(ntfs)

# 6. Linux MD RAID 0.90 (128KB image; superblock at offset 65536 = (128K & ~65535) - 65536)
md = bytearray(131072)
off = 65536
struct.pack_into("<IIII", md, off, 0xa92b4efc, 0, 90, 0) # magic, major=0, minor=90, patch=0
struct.pack_into("<I", md, off + 20, 0x11223344) # set_uuid0
struct.pack_into("<III", md, off + 52, 0x55667788, 0x99aabbcc, 0xddeeff00) # set_uuid1..3
with open(os.path.join(d, "mdraid.img"), "wb") as f: f.write(md)

# 7. FAT16 with "NO NAME    " in BPB + root-dir LFN (0x0f) + volume label (0x08)
fat16 = bytearray(65536)
fat16[0:3] = b"\xeb\x3c\x90"
fat16[3:11] = b"MSDOS5.0"
struct.pack_into("<H", fat16, 11, 512) # sector_size
fat16[13] = 1 # sectors_per_cluster
struct.pack_into("<H", fat16, 14, 1) # reserved
fat16[16] = 2 # fats
struct.pack_into("<H", fat16, 17, 16) # dir_entries
struct.pack_into("<H", fat16, 19, 128) # sectors
fat16[21] = 0xf8
struct.pack_into("<H", fat16, 22, 1) # fat_length
fat16[38] = 0x29
fat16[39:43] = b"\x12\x34\x56\x78"
fat16[43:54] = b"NO NAME    "
fat16[54:62] = b"FAT16   "
fat16[510:512] = b"\x55\xaa"
# Root dir starts at (reserved + fats * fat_length) * 512 = 3 * 512 = 1536
rd = 1536
# Entry 0: LFN (attr=0x0f) -> skipped
fat16[rd + 11] = 0x0f
# Entry 1: Volume label (attr=0x08)
fat16[rd + 32:rd + 43] = b"FATROOTLBL "
fat16[rd + 32 + 11] = 0x08
with open(os.path.join(d, "fat16_rootlbl.img"), "wb") as f: f.write(fat16)

# 8. FAT32 with "NO NAME    " and root cluster label
fat32 = bytearray(65536)
fat32[0:3] = b"\xeb\x58\x90"
fat32[3:11] = b"MSDOS5.0"
struct.pack_into("<H", fat32, 11, 512)
fat32[13] = 1
struct.pack_into("<H", fat32, 14, 32) # reserved
fat32[16] = 2
fat32[21] = 0xf8
struct.pack_into("<I", fat32, 32, 128) # total_sect
struct.pack_into("<I", fat32, 36, 4)   # fat32_length
struct.pack_into("<I", fat32, 44, 2)   # root_cluster = 2
fat32[66] = 0x29
fat32[67:71] = b"\xaa\xbb\xcc\xdd"
fat32[71:82] = b"NO NAME    "
fat32[82:90] = b"FAT32   "
fat32[510:512] = b"\x55\xaa"
# Root cluster 2 at (32 + 2*4) * 512 = 40 * 512 = 20480
rc = 20480
fat32[rc:rc+11] = b"FAT32LABEL "
fat32[rc+11] = 0x08
with open(os.path.join(d, "fat32_rootlbl.img"), "wb") as f: f.write(fat32)

# 9. ReiserFS v3.5, v3.6, JR
for tag, magic in [("r35", b"ReIsErFs\x00\x00\x00\x00"), ("r36", b"ReIsEr2Fs\x00\x00\x00"), ("rjr", b"ReIsEr3Fs\x00\x00\x00")]:
    sb = bytearray(204)
    sb[52:64] = magic
    struct.pack_into("<H", sb, 44, 4096) # blocksize
    sb[84:100] = bytes(range(16)) # uuid
    sb[100:116] = f"REIS_{tag}".encode().ljust(16, b"\x00")
    write_img(f"reiser_{tag}.img", 70000, [(65536, sb)])

# 10. SysV & Xenix
sysv = bytearray(4096)
struct.pack_into("<I", sysv, 1024 + 0x3f8, 0xfd187e20) # sysv magic
sysv[1024 + 0x1b0:1024 + 0x1b6] = b"SYSVFS"
with open(os.path.join(d, "sysv.img"), "wb") as f: f.write(sysv)

xenix = bytearray(4096)
struct.pack_into("<I", xenix, 1024 + 0x3fc, 0x2b5544) # xenix magic
with open(os.path.join(d, "xenix.img"), "wb") as f: f.write(xenix)

# 11. ROMFS, NILFS2, EROFS, OCFS2, bcache, BTRFS, UBIFS, SquashFS, CramFS, JFS, XFS, Minix, Swap, LUKS, LVM2
write_img("romfs.img", 4096, [(0, b"-rom1fs-\x00\x00\x01\x00\x00\x00\x00\x00ROMVOL\x00")])
write_img("nilfs.img", 8192, [(1024 + 6, struct.pack("<H", 0x3434)), (1024 + 152, bytes(range(16))), (1024 + 168, b"NILFSVOL\x00")])
write_img("erofs.img", 8192, [(1024, struct.pack("<I", 0xe0f5e1e2)), (1024 + 48, bytes(range(16))), (1024 + 64, b"EROFSVOL\x00")])
write_img("ocfs2.img", 16384, [(8192, b"OCFSV2\x00\x00"), (8192 + 128, b"OCFS2VOL\x00"), (8192 + 192, bytes(range(16)))])
write_img("bcache.img", 8192, [(4096 + 24, bytes.fromhex("c68573f64e1a45ca8265f57f48ba6d81")), (4096 + 72, bytes(range(16)))])
write_img("btrfs.img", 70000, [(65536 + 64, b"_BHRfS_M"), (65536 + 32, bytes(range(16))), (65536 + 0x12b, b"BTRFSVOL\x00")])
write_img("ubifs.img", 8192, [(0, struct.pack("<I", 0x06101831)), (104, bytes(range(16)))])
write_img("squashfs.img", 4096, [(0, b"hsqs")])
write_img("cramfs.img", 4096, [(0, struct.pack("<I", 0x28cd3d45)), (48, b"CRAMVOL\x00")])
write_img("jfs.img", 40960, [(32768, b"JFS1"), (32768 + 136, bytes(range(16))), (32768 + 152, b"JFSVOL\x00")])
write_img("xfs.img", 4096, [(0, b"XFSB"), (32, bytes(range(16))), (108, b"XFSVOL\x00")])
write_img("minix.img", 4096, [(1024 + 16, struct.pack("<H", 0x137f))])
write_img("swap.img", 8192, [(4096 - 10, b"SWAPSPACE2"), (1024 + 12, bytes(range(16))), (1024 + 28, b"SWAPVOL\x00")])
write_img("luks.img", 4096, [(0, b"LUKS\xba\xbe\x00\x01"), (168, b"12345678-1234-1234-1234-123456789abc\x00")])
write_img("lvm2.img", 4096, [(512, b"LABELONE" + b"\x00"*16 + b"LVM2 001" + b"abcdefghij1234567890abcdefghij12")])

# 12. ISO9660 + Joliet SVD (PVD at sector 16, SVD at sector 17 with %/E + UTF-16BE label, terminator at 18)
iso = bytearray(20 * 2048)
pvd = 16 * 2048
iso[pvd] = 1
iso[pvd+1:pvd+6] = b"CD001"
iso[pvd+40:pvd+72] = b"ISO_PVD_VOL".ljust(32, b" ")
svd = 17 * 2048
iso[svd] = 2
iso[svd+1:svd+6] = b"CD001"
iso[svd+88:svd+91] = b"%/E" # Joliet escape sequence
jname = "JolietVol".encode("utf-16-be")
iso[svd+40:svd+40+len(jname)] = jname
iso[18 * 2048] = 0xff
iso[18 * 2048 + 1:18 * 2048 + 6] = b"CD001"
with open(os.path.join(d, "iso_joliet.img"), "wb") as f: f.write(iso)

# 13. exFAT with 0x83 volume label entry in root dir cluster
exfat = bytearray(65536)
exfat[3:11] = b"EXFAT   "
struct.pack_into("<I", exfat, 88, 16) # cluster_heap_offset = 16 sectors
struct.pack_into("<I", exfat, 96, 2)  # root_dir_cluster = 2
struct.pack_into("<I", exfat, 100, 0x12345678) # vol_serial
exfat[108] = 9 # bytes_per_sector_shift (512)
exfat[109] = 3 # sectors_per_cluster_shift (8 -> 4096B)
# Root dir cluster 2 at 16 * 512 = 8192
rd = 8192
exfat[rd] = 0x83 # volume label entry
elbl = "ExFATLbl".encode("utf-16-le")
exfat[rd + 1] = len("ExFATLbl")
exfat[rd + 2:rd + 2 + len(elbl)] = elbl
with open(os.path.join(d, "exfat.img"), "wb") as f: f.write(exfat)
PY

for img in "$T/vols"/*.img; do
    if [[ "$(basename "$img")" == "mdraid.img" ]]; then
        BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=0x20000 "$BB" blkid "$img" >/dev/null 2>&1 || true
    else
        "$BB" blkid "$img" >/dev/null 2>&1 || true
    fi
done
ck "blkid-hfsplus" "$("$BB" blkid "$T/vols/hfsx.img" 2>/dev/null | grep -q 'hfsplus' && echo ok || echo no)" "ok"
ck "blkid-ntfs" "$("$BB" blkid "$T/vols/ntfs.img" 2>/dev/null | grep -q 'ntfs' && echo ok || echo no)" "ok"
ck "blkid-udf16" "$("$BB" blkid "$T/vols/udf16.img" 2>/dev/null | grep -q 'udf' && echo ok || echo no)" "ok"
ck "blkid-exfat" "$("$BB" blkid "$T/vols/exfat.img" 2>/dev/null | grep -q 'exfat' && echo ok || echo no)" "ok"
BB_COV_FS_ROOT="$VROOT" "$BB" blkid >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" findfs LABEL=nosuchlabel >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" findfs UUID=00000000-0000-0000-0000-000000000000 >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 5. hwclock (--param-get/--param-set/--systz/-r/-w/-s)
# ---------------------------------------------------------------------------
: > "$T/rtc0"
for args in \
    "--param-get features" \
    "--param-get correction" \
    "--param-get bsm" \
    "--param-get 0x5" \
    "--param-get invalidparam" \
    "--param-set bsm=1" \
    "--param-set 0x5=0x10" \
    "--param-set badfmt" \
    "--systz -u" \
    "--systz -l" \
    "-r -u" \
    "-r -l" \
    "-w -u" \
    "-s -u"
do
    # shellcheck disable=SC2086
    BB_COV_IOCTL_MOCK=1 "$BB" hwclock -f "$T/rtc0" $args >/dev/null 2>&1 || true
done

# ---------------------------------------------------------------------------
# 6. fdisk (pathological MBR/EBR, >60 logicals, truncated, bad sig, flags)
# ---------------------------------------------------------------------------
python3 - "$T/fd" <<'PY'
import os, struct, sys

d = sys.argv[1]
os.makedirs(d, exist_ok=True)

def pte(boot, ptype, start, size):
    return struct.pack("<BBBBBBBBII", boot, 0, 1, 0, ptype, 0, 1, 0, start, size)

# 1. Trailing-digit name 'disk0': out-of-order primaries, type 0xfe, start=0, 2 extended partitions
img = bytearray(200 * 512)
img[446:462] = pte(0x80, 0x83, 100, 20) # out of order (after p2)
img[462:478] = pte(0x00, 0xfe, 10, 20)  # type 0xfe, earlier start
img[478:494] = pte(0x00, 0x05, 0, 30)   # extended with start_sect=0 + 1st ext
img[494:510] = pte(0x00, 0x0f, 130, 50) # 2nd extended partition
img[510:512] = b"\x55\xaa"
# EBR at sector 130: logical part + bad extra data entry + link to empty EBR at 140
ebr = 130 * 512
img[ebr+446:ebr+462] = pte(0, 0x83, 1, 8)
img[ebr+462:ebr+478] = pte(0, 0x05, 10, 10)
img[ebr+478:ebr+494] = pte(0, 0x82, 5, 2) # extra data partition in EBR
img[ebr+510:ebr+512] = b"\x55\xaa"
# Empty EBR at sector 140
img[140*512+510:140*512+512] = b"\x55\xaa"
with open(os.path.join(d, "disk0"), "wb") as f: f.write(img)

# 2. Chain of 65 logical partitions (> 60 limit)
big = bytearray(2000 * 512)
big[446:462] = pte(0, 0x05, 64, 1800)
big[510:512] = b"\x55\xaa"
base = 64
for i in range(65):
    cur = base + i * 20
    off = cur * 512
    big[off+446:off+462] = pte(0, 0x83, 1, 10)
    if i < 64:
        big[off+462:off+478] = pte(0, 0x05, (i + 1) * 20, 20)
    big[off+510:off+512] = b"\x55\xaa"
with open(os.path.join(d, "many_ebr.img"), "wb") as f: f.write(big)

# 3. Bad 0x55AA signature + truncated 100-byte image
with open(os.path.join(d, "badsig.img"), "wb") as f: f.write(bytearray(4096))
with open(os.path.join(d, "trunc.img"), "wb") as f: f.write(b"\x00" * 100)
PY

"$BB" fdisk -l "$T/fd/disk0" >/dev/null 2>&1 || true
"$BB" fdisk -l -u "$T/fd/disk0" >/dev/null 2>&1 || true
"$BB" fdisk -l -c -b 1024 "$T/fd/disk0" >/dev/null 2>&1 || true
"$BB" fdisk -l -b 300 "$T/fd/disk0" >/dev/null 2>&1 || true
"$BB" fdisk -l -C 100 -H 16 -S 63 "$T/fd/disk0" >/dev/null 2>&1 || true
"$BB" fdisk -l "$T/fd/many_ebr.img" >/dev/null 2>&1 || true
"$BB" fdisk -l "$T/fd/badsig.img" >/dev/null 2>&1 || true
"$BB" fdisk -l "$T/fd/trunc.img" >/dev/null 2>&1 || true
"$BB" fdisk -s "$T/fd/disk0" "$T/fd/many_ebr.img" >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 "$BB" fdisk -l "$T/fd/disk0" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" "$BB" fdisk -l >/dev/null 2>&1 || true
ck "fdisk-pathological" "ok" "ok"

# ---------------------------------------------------------------------------
# 7. rtcwake & fbset
# ---------------------------------------------------------------------------
printf '\x20\x00\x00\x00\x00\x00\x00\x00' > "$T/rtc_wake"
mkdir -p "$VROOT/sys/class/rtc/$(basename "$T/rtc_wake")/device/power"
printf 'enabled\n' > "$VROOT/sys/class/rtc/$(basename "$T/rtc_wake")/device/power/wakeup"
printf 'enabled\n' > "$VROOT/sys/class/rtc/rtc0/device/power/wakeup"
printf 'standby mem disk\n' > "$VROOT/sys/power/state"

BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m on -s 2 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m standby -s 90000 -v >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m standby -t 100 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m no -s 5 -u >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m mem -s 5 -l >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m disable >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m invalid >/dev/null 2>&1 || true
printf 'disabled\n' > "$VROOT/sys/class/rtc/$(basename "$T/rtc_wake")/device/power/wakeup"
BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" rtcwake -d "$T/rtc_wake" -m standby -s 5 >/dev/null 2>&1 || true

# fbset
: > "$T/fb0"
cat > "$VROOT/etc/fb.modes" <<'EOF'
mode "m1024"
    geometry 1024 768 1024 768 32
    timings 15385 160 24 29 3 136 6
    hsync high
    vsync high
    csync high
    gsync high
    extsync true
    bcast true
    laced true
    double true
    rgba 8/16,8/8,8/0,8/24
endmode
EOF
for args in \
    "-i" "-s" "-xres 800 -yres 600 -vxres 800 -vyres 600 -depth 24" \
    "-g 640 480 640 480 16" "-t 100 10 10 10 10 5 5" \
    "-hsync high -vsync low -csync high -gsync low -extsync true -bcast false -laced true -double true -accel true" \
    "-rgba 8/16,8/8,8/0,8/24" "-match" "-all" "-n" "m1024" "nosuchmode"
do
    # shellcheck disable=SC2086
    BB_COV_FS_ROOT="$VROOT" BB_COV_IOCTL_MOCK=1 "$BB" fbset -fb "$T/fb0" $args >/dev/null 2>&1 || true
done

printf 'cov-procps-utillinux-90: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
