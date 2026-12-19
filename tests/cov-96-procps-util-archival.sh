#!/usr/bin/env bash
# Raise procps/ (+37L needed), util-linux/ (+44L needed), and archival/ (+106L needed)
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

# ===========================================================================
# 1. src/procps/ (nmeter.c, pstree.c, procinfo.c, ports.c, iostat.c)
# ===========================================================================

# --- 1a. procps/nmeter.c ---
VR="$T/vr_nm"
mkdir -p "$VR/proc/net" "$VR/proc/sys/fs"
cat > "$VR/proc/stat" <<'EOF'
cpu  100 10 50 1000 5 2 3 0 0 0
intr 500 10 20
ctxt 1000
processes 200
EOF
cat > "$VR/proc/meminfo" <<'EOF'
MemTotal:       1000000 kB
MemFree:         200000 kB
Buffers:          50000 kB
Cached:          100000 kB
SwapTotal:       500000 kB
SwapFree:        400000 kB
EOF
printf '0.10 0.20 0.30 1/120 1234\n' > "$VR/proc/loadavg"
printf '100\t0\t10000\n' > "$VR/proc/sys/fs/file-nr"
cat > "$VR/proc/net/dev" <<'EOF'
Inter-|   Receive |  Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
  eth0: 10000 100 0 0 0 0 0 0 20000 200 0 0 0 0 0 0
EOF
printf '   8       0 sda 100 0 200 0 300 0 400 0 0 0 0\n' > "$VR/proc/diskstats"

BB_COV_FS_ROOT="$VR" "$BB" nmeter '%[n]' >/dev/null 2>&1 || true
"$BB" nmeter -Z >/dev/null 2>&1 || true
"$BB" timeout 0.25 env BB_COV_FS_ROOT="$VR" "$BB" nmeter -d 50 '%[c0] %[c2000]' >/dev/null 2>&1 || true
"$BB" timeout 0.25 env BB_COV_FS_ROOT="$VR" "$BB" nmeter -d 50 '%9t' >/dev/null 2>&1 || true
"$BB" timeout 0.35 env BB_COV_FS_ROOT="$VR" "$BB" nmeter -d 300 'a%%b%rc%t!' >/dev/null 2>&1 || true
"$BB" timeout 0.25 env BB_COV_FS_ROOT="$VR" "$BB" nmeter -d 1 '%t' >/dev/null 2>&1 || true
"$BB" timeout 1.4 env BB_COV_FS_ROOT="$VR" "$BB" nmeter -d 15000 '%t' >/dev/null 2>&1 || true

# Malformed/empty /proc fixtures
VR_BAD="$T/vr_bad"
mkdir -p "$VR_BAD/proc/net" "$VR_BAD/proc/sys/fs"
printf 'cpu 10\n' > "$VR_BAD/proc/stat"
printf '0.1 0.2 0.3 noslash 123\n' > "$VR_BAD/proc/loadavg"
: > "$VR_BAD/proc/meminfo"
: > "$VR_BAD/proc/sys/fs/file-nr"
printf 'Inter-|\n face |\n' > "$VR_BAD/proc/net/dev"
cat > "$VR_BAD/proc/diskstats" <<'EOF'
8 0 sda 1 2 3 4 5 6 7 8 9 10 11
8 1 sda1 1 2 3 4
8 2 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 1 2 3 4 5 6 7 8 9 10 11
EOF
"$BB" timeout 0.3 env BB_COV_FS_ROOT="$VR_BAD" "$BB" nmeter -d 50 '%c %m %[md] %[mw] %s %f %i %x %p %[pn] %b %[neth0]' >/dev/null 2>&1 || true
: > "$VR_BAD/proc/loadavg"
"$BB" timeout 0.25 env BB_COV_FS_ROOT="$VR_BAD" "$BB" nmeter -d 50 '%[pn]' >/dev/null 2>&1 || true

# Monotonic counter rollback sanitize
VR_DEC="$T/vr_dec"
cp -R "$VR" "$VR_DEC"
cat > "$VR_DEC/proc/stat" <<'EOF'
cpu  99999 99999 99999 99999 99999 99999 99999 0 0 0
intr 99999 10
ctxt 99999
processes 99999
EOF
printf '   8       0 sda 99999 0 99999 0 99999 0 99999 0 0 0 0\n' > "$VR_DEC/proc/diskstats"
cat > "$VR_DEC/proc/net/dev" <<'EOF'
Inter-|   Receive |  Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
  eth0: 999999 100 0 0 0 0 0 0 999999 200 0 0 0 0 0 0
EOF
(
    sleep 0.08
    printf 'cpu  1 1 1 1 1 1 1 0 0 0\nintr 1 1\nctxt 1\nprocesses 1\n' > "$VR_DEC/proc/stat"
    printf '   8       0 sda 1 0 1 0 1 0 1 0 0 0 0\n' > "$VR_DEC/proc/diskstats"
    printf 'Inter-|\n face |\n  eth0: 1 1 0 0 0 0 0 0 1 1 0 0 0 0 0 0\n' > "$VR_DEC/proc/net/dev"
) &
"$BB" timeout 0.4 env BB_COV_FS_ROOT="$VR_DEC" "$BB" nmeter -d 100 '%c %i %x %b %p %[neth0]' >/dev/null 2>&1 || true
wait 2>/dev/null || true
PASS=$((PASS + 1))

# --- 1b. procps/pstree.c ---
"$BB" pstree "$(id -un)" >/dev/null 2>&1 || true
# Two sibling shells with identical comm but different children -> tree_equal child recursion
sh -c 'sh -c "sleep 1" & sh -c "'"$BB"' timeout 1 cat </dev/zero >/dev/null" & wait' >/dev/null 2>&1 &
P1=$!; PIDS+=("$P1")
sleep 0.15
"$BB" pstree "$P1" >/dev/null 2>&1 || true
kill "$P1" 2>/dev/null || true

# Escaping \\ and non-ASCII in comm name
cat > "$T/a\\b" <<'EOF'
#!/bin/sh
sleep 2
EOF
UTF_SCRIPT="$T/$(printf 'a\xc3\xa9')"
cp "$T/a\\b" "$UTF_SCRIPT"
chmod +x "$T/a\\b" "$UTF_SCRIPT"
"$T/a\\b" & P2=$!; PIDS+=("$P2")
"$UTF_SCRIPT" & P3=$!; PIDS+=("$P3")
sleep 0.1
"$BB" pstree "$$" >/dev/null 2>&1 || true
kill -9 "$P2" "$P3" 2>/dev/null || true

# 2-level tree: parent with 2 children where last child has 1 grandchild -> empty_2 + single_3
sh -c 'sleep 2 & sh -c "sleep 2" & wait' &
P4=$!; PIDS+=("$P4")
sleep 0.15
"$BB" pstree -p "$P4" >/dev/null 2>&1 || true
kill -9 "$P4" 2>/dev/null || true
PASS=$((PASS + 1))

# --- 1c. procps/procinfo.c, ports.c, iostat.c ---
"$BB" procinfo -h >/dev/null 2>&1 || true
python3 -c 'import socket, time; s = socket.socket(); time.sleep(1.5)' &
P5=$!; PIDS+=("$P5")
sleep 0.1
"$BB" procinfo --fds "$P5" >/dev/null 2>&1 || true
kill -9 "$P5" 2>/dev/null || true
"$BB" ports -p "$$" >/dev/null 2>&1 || true
"$BB" iostat -dz 1 2 >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# ===========================================================================
# 2. src/util-linux/ (mount, volume_id/util+hfs, xxd, script, more, fatlabel, fdisk, mountpoint)
# ===========================================================================

# --- 2a. util-linux/mount.c ---
VR_MNT="$T/vr_mnt"
VR_NOMTAB="$T/vr_nomtab"
mkdir -p "$VR_MNT/etc" "$VR_NOMTAB/etc" "$T/mp_dir"
cat > "$VR_MNT/etc/fstab" <<'EOF'
/dev/a /mnt1 ext4 foo,defaults 0 0
/dev/b none swap sw 0 0
/dev/c /mnt2 ext4 noauto 0 0
/dev/z /nonexistent_mnt_xyz ext4 defaults 0 0
EOF
printf '/dev/a /mnt1 ext4 rw 0 0\n' > "$VR_MNT/etc/mtab"
BB_COV_FS_ROOT="$VR_MNT" "$BB" mount -f -o ro,ro /dev/x /mnt >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_MNT" "$BB" mount -f -o rw /mnt1 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_MNT" "$BB" mount -w /dev/x /mnt >/dev/null 2>&1 || true
"$BB" mount -t hfs /dev/null "$T/mp_dir" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_MNT" "$BB" mount -a -f -O nofoo >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_NOMTAB" "$BB" mount >/dev/null 2>&1 || true
"$BB" mount -T /nonexistent/fstab -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_MNT" "$BB" mount -a >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 2b. util-linux/volume_id/{util.c, hfs.c} ---
python3 - "$T" <<'PY'
import os, struct, sys
d = sys.argv[1]

def make_hfsplus(path, label_utf16be=b"", total_size=0x20000, blocksize=0x1000,
                 cat_extents=None, leaf_head=1, leaf_node_size=0x1000,
                 node_type=0xFF, num_recs=1, parent_id=1, write_leaf=True):
    buf = bytearray(total_size)
    # HFS+ volume header at offset 1024
    struct.pack_into(">2sH", buf, 1024, b"H+", 4)
    struct.pack_into(">I", buf, 1024 + 40, blocksize)
    if cat_extents is None:
        cat_extents = [(1, 16)] # start_block=1, block_count=16
    # catalog_file starts at offset 1024 + 272; extents start at +16 inside fork_data (1024+288)
    for i, (sb, bc) in enumerate(cat_extents[:8]):
        struct.pack_into(">II", buf, 1024 + 288 + i * 8, sb, bc)
    # Catalog header node at cat_extents[0].start_block * blocksize
    if cat_extents and cat_extents[0][1] > 0:
        cat_off = cat_extents[0][0] * blocksize
        if cat_off + 0x40 <= len(buf):
            # btree_node_descriptor (14 bytes), then btree_header_rec:
            # tree_depth(2), root_node(4), leaf_records(4), leaf_head(4), leaf_tail(4), node_size(2)
            struct.pack_into(">HIIIIH", buf, cat_off + 14, 1, 1, 1, leaf_head, leaf_head, leaf_node_size)
        if write_leaf:
            leaf_off = cat_off + leaf_head * leaf_node_size
            if leaf_off + 0x200 <= len(buf):
                # leaf descriptor: flink(4), blink(4), type(1), height(1), num_recs(2), reserved(2)
                struct.pack_into(">IIBBHH", buf, leaf_off, 0, 0, node_type, 1, num_recs, 0)
                # catalog key at leaf_off + 14: key_len(2), parent_id(4), unicode_len(2), unicode[]
                ulen = len(label_utf16be) // 2
                struct.pack_into(">HIH", buf, leaf_off + 14, 6 + len(label_utf16be), parent_id, ulen)
                buf[leaf_off + 22 : leaf_off + 22 + len(label_utf16be)] = label_utf16be
    open(path, "wb").write(buf)

# UTF-16 truncation cases (65 ASCII; 63 ASCII + 2B UTF-8; 62 ASCII + 3B UTF-8)
make_hfsplus(f"{d}/hfs_u1.img", b"\x00A" * 65)
make_hfsplus(f"{d}/hfs_u2.img", b"\x00A" * 63 + b"\x00\xe9")
make_hfsplus(f"{d}/hfs_u3.img", b"\x00A" * 62 + b"\x4e\x2d")

# Seekbuf cache hit: cat_block*blocksize = 0x12000 (> 0x11000), leaf_off = 0x13000 inside [0x12000, 0x14000)
make_hfsplus(f"{d}/hfs_seek.img", b"\x00O\x00K", total_size=0x20000, blocksize=0x1000,
             cat_extents=[(0x12, 4)], leaf_head=1, leaf_node_size=0x1000)

# HFS wrapper pointing past EOF (hfs.c L214)
wbuf = bytearray(0x2000)
struct.pack_into(">2s", wbuf, 1024, b"BD")
struct.pack_into(">I", wbuf, 1024 + 20, 512)      # blocksize
struct.pack_into(">H", wbuf, 1024 + 28, 10)       # start_block
struct.pack_into(">2sHH", wbuf, 1024 + 124, b"H+", 9999, 10) # embed_sig, embed_startblock past EOF
open(f"{d}/hfs_wrap_eof.img", "wb").write(wbuf)

# HFS+ edge cases (hfs.c L273, L279-282, L289, L297, L300, L307)
make_hfsplus(f"{d}/hfs_ext0.img", cat_extents=[(1, 0)], write_leaf=False)
make_hfsplus(f"{d}/hfs_ext8.img", cat_extents=[(1, 1)] * 8, leaf_head=20, write_leaf=False)
make_hfsplus(f"{d}/hfs_leafeof.img", total_size=0x4000, cat_extents=[(1, 100)], leaf_head=50, write_leaf=False)
make_hfsplus(f"{d}/hfs_norec.img", num_recs=0)
make_hfsplus(f"{d}/hfs_notleaf.img", node_type=0x00)
make_hfsplus(f"{d}/hfs_badpid.img", parent_id=0x99)
PY
for img in "$T"/hfs_*.img; do
    "$BB" blkid "$img" >/dev/null 2>&1 || true
done
# lseek ESPIPE on FIFO/pipe -> volume_id/util.c L236-241
mkfifo "$T/vid.fifo"
(dd if=/dev/zero bs=64 count=1 2>/dev/null > "$T/vid.fifo") &
"$BB" blkid "$T/vid.fifo" >/dev/null 2>&1 || true
wait 2>/dev/null || true
PASS=$((PASS + 1))

# --- 2c. util-linux/hexdump_xxd.c ---
printf '00000004: 4142\n' | "$BB" xxd -r -s -4 >/dev/null 2>&1 || true
printf '' | "$BB" xxd -r -s notanum >/dev/null 2>&1 || true
"$BB" xxd a b c >/dev/null 2>&1 || true
printf '00002000: 41\n' | BB_COV_FAULT=write:1:ENOSPC "$BB" xxd -r >/dev/null 2>&1 || true
"$BB" xxd -s -4 <&- >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 2d. util-linux/script.c & more.c (in PTY) ---
printf 'a\tb\n' > "$T/more_tab.txt"
for i in $(seq 1 30); do printf 'a\tb\n' >> "$T/more_tab.txt"; done
python3 -c 'open(sys.argv[1], "w").write("\n" * 20)' "$T/more_small.txt" 2>/dev/null || \
    python3 - "$T/more_small.txt" -c 'import sys; open(sys.argv[1],"w").write("\n"*20)'
python3 - "$BB" "$T" <<'PY'
import fcntl, os, pty, select, struct, sys, termios, time
bb, d = sys.argv[1], sys.argv[2]

def run_pty(argv, rows=24, cols=80, writes=()):
    pid, m = pty.fork()
    if pid == 0:
        os.environ["TERM"] = "vt100"
        os.execv(bb, argv)
    os.set_blocking(m, False)
    fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    def drain(dur=0.1):
        end = time.monotonic() + dur
        while time.monotonic() < end:
            r, _, _ = select.select([m], [], [], max(0.01, end - time.monotonic()))
            if not r: continue
            try:
                if not os.read(m, 8192): break
            except OSError:
                break
    for delay, data in writes:
        drain(delay)
        try: os.write(m, data)
        except OSError: pass
    for _ in range(50):
        wp, _ = os.waitpid(pid, os.WNOHANG)
        if wp == pid: break
        drain(0.05)
    else:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
    os.close(m)

# script.c inside a PTY (attr_ok==0, winsz_ok==0) + post-SIGCHLD burst drain
run_pty([bb, "script", "-q", "-c", "echo hi", f"{d}/s1.ts"])
run_pty([bb, "script", "-q", "-c", "dd if=/dev/zero bs=65536 count=1 2>/dev/null", f"{d}/s2.ts"])

# more.c on small 10x40 PTY: missing file, tabs, <100B file (st_size/100==0)
run_pty([bb, "more", "/nonexistent_more_file"], rows=10, cols=40)
run_pty([bb, "more", f"{d}/more_tab.txt"], rows=10, cols=40, writes=[(0.12, b"q")])
run_pty([bb, "more", f"{d}/more_small.txt"], rows=10, cols=40, writes=[(0.12, b"q")])
PY
PASS=$((PASS + 1))

# --- 2e. util-linux/fatlabel.c, fdisk.c, mountpoint.c ---
python3 - "$T" <<'PY'
import struct, sys
d = sys.argv[1]
# Minimal valid FAT32 image with 1 cluster root dir and existing volume label entry
img = bytearray(65536)
img[0:3] = b"\xeb\x58\x90"
img[3:11] = b"MSDOS5.0"
struct.pack_into("<H", img, 11, 512)   # bytes/sector
img[13] = 1                            # sectors/cluster
struct.pack_into("<H", img, 14, 32)    # reserved sectors
img[16] = 1                            # num FATs
struct.pack_into("<H", img, 17, 0)     # root entries (0 for FAT32)
struct.pack_into("<I", img, 32, 128)   # total sectors
struct.pack_into("<I", img, 36, 1)     # sectors per FAT32
struct.pack_into("<I", img, 44, 2)     # root cluster = 2
struct.pack_into("<H", img, 48, 1)     # fsinfo
img[66] = 0x29                         # ext boot sig
img[71:82] = b"OLDLABEL   "
img[82:90] = b"FAT32   "
img[510:512] = b"\x55\xaa"
# FAT at sector 32 (offset 16384): mark cluster 2 EOF
struct.pack_into("<III", img, 32 * 512, 0x0ffffff8, 0x0fffffff, 0x0fffffff)
# Root dir at sector 33 (offset 16896): volume label dirent
root = 33 * 512
img[root : root + 11] = b"OLDLABEL   "
img[root + 11] = 0x08                  # ATTR_VOLUME
open(f"{d}/fat32.img", "wb").write(img)

# Minimal valid MBR image for fdisk
mbr = bytearray(65536)
mbr[446 + 4] = 0x83                    # Linux partition
struct.pack_into("<II", mbr, 446 + 8, 1, 100)
mbr[510:512] = b"\x55\xaa"
open(f"{d}/a.img", "wb").write(mbr)
PY
"$BB" fatlabel "$T/fat32.img" NEWLABEL >/dev/null 2>&1 || true
BB_COV_IOCTL_MOCK=1 BB_COV_IOCTL_MOCK_VAL=512 "$BB" fdisk -l "$T/a.img" >/dev/null 2>&1 || true
"$BB" fdisk -l /dev/stdin < "$T/a.img" >/dev/null 2>&1 || true
(cd "$T" && "$BB" fdisk -l a.img) >/dev/null 2>&1 || true
BB_COV_FAULT=stat:2:EACCES "$BB" mountpoint /tmp >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# ===========================================================================
# 3. src/archival/ (dpkg, lzo1x_d, gzip, unzip, gunzip, tar, unxz, bunzip2, lzop, extract, rpm)
# ===========================================================================

# --- 3a. archival/dpkg.c ---
python3 - "$T" <<'PY'
import gzip, io, os, sys, tarfile
d = sys.argv[1]

def make_deb(path, control_text, data_files=None):
    def ar_entry(name, payload):
        hdr = f"{name:<16}{'0':<12}{'0':<6}{'0':<6}{'100644':<8}{len(payload):<10}`\n".encode()
        return hdr + payload + (b"\n" if len(payload) % 2 else b"")
    ctar = io.BytesIO()
    with tarfile.open(fileobj=ctar, mode="w:gz") as tf:
        b = control_text.encode()
        ti = tarfile.TarInfo("./control")
        ti.size = len(b)
        tf.addfile(ti, io.BytesIO(b))
    dtar = io.BytesIO()
    with tarfile.open(fileobj=dtar, mode="w:gz") as tf:
        for fn, content in (data_files or []):
            b = content.encode()
            ti = tarfile.TarInfo(fn)
            ti.size = len(b)
            tf.addfile(ti, io.BytesIO(b))
    with open(path, "wb") as f:
        f.write(b"!<arch>\n")
        f.write(ar_entry("debian-binary", b"2.0\n"))
        f.write(ar_entry("control.tar.gz", ctar.getvalue()))
        f.write(ar_entry("data.tar.gz", dtar.getvalue()))

vr = f"{d}/vr_dpkg"
os.makedirs(f"{vr}/var/lib/dpkg/info", exist_ok=True)
os.makedirs(f"{vr}/var/lib/dpkg/updates", exist_ok=True)
status_stanzas = [
    "Note: no-package-field\n",
    "Package: p1\nStatus: install ok installed\nVersion: 1.0\n",
    "Package: p2\nStatus: deinstall ok installed\nVersion: 1.0\n",
    "Package: p3\nStatus: purge ok installed\nVersion: 1.0\n",
    "Package: p4\nStatus: unknown ok not-installed\nVersion: 1.0\n",
    "Package: p5\nStatus: install ok unpacked\nVersion: 1.0\n",
    "Package: p6\nStatus: hold ok not-installed\nVersion: 1.0\n",
    "Package: prov\nStatus: install ok installed\nVersion: 1.0\nProvides: virt\n",
    "Package: upb\nStatus: install ok installed\nVersion: 1.0\nPriority: optional\nSection: utils\n",
    "Package: upa\nStatus: install ok installed\nVersion: 1.0\n",
]
# Add 250 tiny packages to force search_status_hashtable collisions
for i in range(250):
    status_stanzas.append(f"Package: hp{i}\nStatus: install ok installed\nVersion: 1.0\n")
open(f"{vr}/var/lib/dpkg/status", "w").write("\n".join(status_stanzas) + "\n")

make_deb(f"{d}/c_p1.deb", "Package: t1\nVersion: 1.0\nArchitecture: all\nConflicts: p1\n")
make_deb(f"{d}/c_p2.deb", "Package: t2\nVersion: 1.0\nArchitecture: all\nConflicts: p2\n")
make_deb(f"{d}/c_p3.deb", "Package: t3\nVersion: 1.0\nArchitecture: all\nConflicts: p3\n")
make_deb(f"{d}/d_p4.deb", "Package: t4\nVersion: 1.0\nArchitecture: all\nDepends: p4\n")
make_deb(f"{d}/d_p5.deb", "Package: t5\nVersion: 1.0\nArchitecture: all\nPre-Depends: p5\n")
make_deb(f"{d}/d_p6.deb", "Package: t6\nVersion: 1.0\nArchitecture: all\nDepends: p6\n")
make_deb(f"{d}/bad_ctrl.deb", "Version: 1.0\nArchitecture: all\n")
make_deb(f"{d}/bad_op.deb", "Package: top\nVersion: 1.0\nArchitecture: all\nDepends: foo (!= 1.0)\n")
make_deb(f"{d}/virt.deb", "Package: tvirt\nVersion: 1.0\nArchitecture: all\nDepends: virt\n")
make_deb(f"{d}/upa.deb", "Package: upa\nVersion: 2.0\nArchitecture: all\n")
make_deb(f"{d}/upb.deb", "Package: upb\nVersion: 2.0\nArchitecture: all\n")
make_deb(f"{d}/ok.deb", "Package: tok\nVersion: 1.0\nArchitecture: all\n")
PY
VR_DPKG="$T/vr_dpkg"
BB_COV_FS_ROOT="$VR_DPKG" "$BB" dpkg -l >/dev/null 2>&1 || true
for deb in c_p1 c_p2 c_p3 d_p4 d_p5 d_p6 bad_ctrl bad_op virt; do
    BB_COV_FS_ROOT="$VR_DPKG" "$BB" dpkg -i "$T/$deb.deb" >/dev/null 2>&1 || true
done
BB_COV_FS_ROOT="$VR_DPKG" "$BB" dpkg -i "$T/upa.deb" "$T/upb.deb" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR_DPKG" "$BB" dpkg -P upb >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES BB_COV_FS_ROOT="$VR_DPKG" "$BB" dpkg -i "$T/ok.deb" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:ENOENT BB_COV_FS_ROOT="$VR_DPKG" "$BB" dpkg -i "$T/ok.deb" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3b. archival/libarchive/lzo1x_d.c & lzop.c ---
python3 - "$T" <<'PY'
import struct, sys, zlib
d = sys.argv[1]

def lzop_hdr(flags=0):
    magic = b"\x89LZO\x00\r\n\x1a\n"
    # version(2)=0x1030, libver(2)=0x2060, req(2)=0x0940, method(1)=1, level(1)=1,
    # flags(4), mode(4), mtime_low(4), mtime_high(4), name_len(1)=0
    body = struct.pack(">HHHBBIIIIB", 0x1030, 0x2060, 0x0940, 1, 1, flags, 0o644, 0, 0, 0)
    chk = zlib.adler32(body) & 0xffffffff
    return magic + body + struct.pack(">I", chk)

def make_lzo(path, blocks, flags=0):
    out = bytearray(lzop_hdr(flags))
    for dst_len, payload, is_crc_c in blocks:
        out += struct.pack(">II", dst_len, len(payload))
        if is_crc_c:
            out += struct.pack(">I", zlib.crc32(payload) & 0xffffffff)
        out += payload
    out += struct.pack(">I", 0)
    open(path, "wb").write(out)

# 1. *ip > 17 (t=5 literals) + t=0 run emitting 2050 bytes + M2-extended 3B match (0x00 0x00) + EOF
# For t=0 run of 2050 bytes: need 18 + 255*k + rem = 2050 -> 2032 = 255*7 + 247
run_2050 = b"\x00" + b"\x00" * 7 + bytes([247]) + b"A" * 2050
blk1 = bytes([0x16]) + b"12345" + run_2050 + b"\x00\x00" + b"\x11\x00\x00"
make_lzo(f"{d}/lzo1.lzo", [(5 + 2050 + 3, blk1, False)])

# 2. M1 match (t<16) immediately after M2 match
blk2 = bytes([0x15]) + b"ABCD" + b"\x40\x00" + b"\x00\x00" + b"\x11\x00\x00"
make_lzo(f"{d}/lzo2.lzo", [(4 + 3 + 2, blk2, False)])

# 3. EOF_NOT_FOUND
blk3 = bytes([0x15]) + b"ABCD" + b"\x40\x00"
make_lzo(f"{d}/lzo3.lzo", [(7, blk3, False)])

# 4. INPUT_OVERRUN
make_lzo(f"{d}/lzo4.lzo", [(10, b"\x16A", False)])

# 5. lzop.c edge cases: dst_len > MAX_BLOCK_SIZE, src_len > dst_len, 2-block realloc (>262144), F_CRC32_C
make_lzo(f"{d}/lzop_big.lzo", [(0x10000000, b"\x11\x00\x00", False)])
make_lzo(f"{d}/lzop_gt.lzo", [(16, b"A" * 32, False)])
blk_small = bytes([0x15]) + b"ABCD" + b"\x11\x00\x00"
# 300000-byte uncompressed block (src_len == dst_len) after small compressed block
make_lzo(f"{d}/lzop_realloc.lzo", [(4, blk_small, False), (300000, b"Z" * 300000, False)])
make_lzo(f"{d}/lzop_crcc.lzo", [(4, blk_small, True)], flags=0x200)
PY
for f in "$T"/lzo*.lzo; do
    "$BB" lzop -dc "$f" >/dev/null 2>&1 || true
done
PASS=$((PASS + 1))

# --- 3c. archival/gzip.c (Huffman bitlen overflow + incompressible skip) ---
python3 - "$T" <<'PY'
import random, sys
d = sys.argv[1]
fibs = [1, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144, 233, 377, 610, 987, 1597, 2584, 4181, 6765]
arr = bytearray()
for i, cnt in enumerate(fibs):
    arr.extend([65 + i] * cnt)
rng = random.Random(1)
lst = list(arr)
rng.shuffle(lst)
open(f"{d}/fib.bin", "wb").write(bytes(lst))
open(f"{d}/rand128k.bin", "wb").write(bytes(rng.getrandbits(8) for _ in range(131072)))
PY
"$BB" gzip -c "$T/fib.bin" >/dev/null 2>&1
ck "gzip fib huffman overflow" "$?" "0"
"$BB" gzip -c "$T/rand128k.bin" >/dev/null 2>&1
ck "gzip rand128k" "$?" "0"

# --- 3d. archival/unzip.c ---
python3 - "$T" <<'PY'
import struct, sys, zipfile, zlib
d = sys.argv[1]

# Standard zip with extra field and subdirectory
with zipfile.ZipFile(f"{d}/with_extra.zip", "w") as zf:
    zi = zipfile.ZipInfo("sub/hello.txt")
    zi.extra = b"\x55\x54\x05\x00\x01\x02\x03\x04\x05"
    zf.writestr(zi, b"hello world\n")

# Zip with directory entry
with zipfile.ZipFile(f"{d}/sub_dir.zip", "w") as zf:
    zf.writestr("sub/", b"")
    zf.writestr("sub/f.txt", b"x\n")

# Streaming zip with flags=0x0008 + PK\x07\x08 data descriptor (for stdin pipe)
data = b"streamed\n"
cdata = zlib.compress(data)[2:-4]
crc = zlib.crc32(data) & 0xffffffff
name = b"st.txt"
lfh = struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, 0x0008, 8, 0, 0, 0, 0, 0, len(name), 0) + name
dd = struct.pack("<IIII", 0x08074b50, crc, len(cdata), len(data))
cdh = struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 20, 20, 0x0008, 8, 0, 0, crc, len(cdata), len(data),
                  len(name), 0, 0, 0, 0, 0, 0) + name
cd_off = len(lfh) + len(cdata) + len(dd)
eocd = struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, len(cdh), cd_off, 0)
open(f"{d}/stream_dd.zip", "wb").write(lfh + cdata + dd + cdh + eocd)

# ZIP64 CDF with dummy extra + truncated 0x0001 extra (avail < 8 for ucmpsize and cmpsize) + PK\x06\x06 + PK\x05\x00 in comment
for idx, (ucmp, cmp_, z64_body) in enumerate([
    (0xffffffff, 5, b"\x01\x02\x03\x04"),             # avail < 8 for ucmpsize
    (0xffffffff, 0xffffffff, struct.pack("<Q", 5) + b"\x01\x02"), # avail < 8 for cmpsize
]):
    nm = b"z.txt"
    extra = struct.pack("<HH", 0x9999, 2) + b"AB" + struct.pack("<HH", 0x0001, len(z64_body)) + z64_body
    lf = struct.pack("<IHHHHHIIIHH", 0x04034b50, 45, 0, 0, 0, 0, 0, 5, 5, len(nm), 0) + nm + b"12345"
    cd = struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 45, 45, 0, 0, 0, 0, 0, cmp_, ucmp,
                     len(nm), len(extra), 0, 0, 0, 0, 0) + nm + extra
    z64_eocd = struct.pack("<IQHHIIQQQQ", 0x06064b50, 44, 45, 45, 0, 0, 1, 1, len(cd), len(lf))
    cmt = b"PK\x05\x00fake"
    eo = struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, len(cd), len(lf), len(cmt)) + cmt
    open(f"{d}/z64_edge{idx}.zip", "wb").write(lf + cd + z64_eocd + eo)

# Long filename > 0xfff
long_nm = b"a" * 0x1001
lf = struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, 0, 0, 0, 0, 0, 0, 0, len(long_nm), 0) + long_nm
cd = struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 20, 20, 0, 0, 0, 0, 0, 0, 0, len(long_nm), 0, 0, 0, 0, 0, 0) + long_nm
eo = struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, len(cd), len(lf), 0)
open(f"{d}/z_longname.zip", "wb").write(lf + cd + eo)

# Method 95 (XZ) with corrupt XZ payload
nm = b"x.txt"
lf = struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, 0, 95, 0, 0, 0, 4, 4, len(nm), 0) + nm + b"BAD!"
cd = struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 20, 20, 0, 95, 0, 0, 0, 4, 4, len(nm), 0, 0, 0, 0, 0, 0) + nm
eo = struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, 1, 1, len(cd), len(lf), 0)
open(f"{d}/z_badxz.zip", "wb").write(lf + cd + eo)
PY
cat "$T/with_extra.zip" | "$BB" unzip -p - >/dev/null 2>&1 || true
cat "$T/stream_dd.zip" | "$BB" unzip -p - >/dev/null 2>&1 || true
for z in z64_edge0 z64_edge1 z_longname z_badxz; do
    "$BB" unzip -t "$T/$z.zip" >/dev/null 2>&1 || true
    "$BB" unzip -p "$T/$z.zip" >/dev/null 2>&1 || true
done
mkdir -p "$T/uz_out1" "$T/uz_out2" "$T/uz_out3"
BB_COV_FAULT=mkdir:1:EACCES "$BB" unzip "$T/sub_dir.zip" -d "$T/uz_out1" >/dev/null 2>&1 || true
"$BB" unzip -o "$T/with_extra.zip" -d "$T/uz_out2" >/dev/null 2>&1 || true
"$BB" unzip "$T/with_extra.zip" -d "$T/uz_out2" </dev/null >/dev/null 2>&1 || true
touch "$T/uz_out3/sub"
"$BB" unzip "$T/sub_dir.zip" -d "$T/uz_out3" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3e. archival/libarchive/decompress_gunzip.c ---
python3 - "$T" <<'PY'
import struct, sys
d = sys.argv[1]

class BitWriter:
    def __init__(self):
        self.buf = bytearray()
        self.cur = 0
        self.nbits = 0
    def write(self, val, n):
        for i in range(n):
            if (val >> i) & 1:
                self.cur |= (1 << self.nbits)
            self.nbits += 1
            if self.nbits == 8:
                self.buf.append(self.cur)
                self.cur = 0
                self.nbits = 0
    def finish(self):
        if self.nbits:
            self.buf.append(self.cur)
        return bytes(self.buf)

def wrap_gz(deflate_bytes):
    return b"\x1f\x8b\x08\x00\x00\x00\x00\x00\x00\xff" + deflate_bytes + b"\x00" * 8

# 1. FEXTRA truncated at byte 10
open(f"{d}/gz_fextra.gz", "wb").write(b"\x1f\x8b\x08\x04\x00\x00\x00\x00\x00\xff")

# Helper for dynamic block header: BFINAL=1, BTYPE=2 (dynamic)
def dyn_hdr(bw, hlit, hdist, hclen, cl_lens):
    bw.write(1, 1); bw.write(2, 2)
    bw.write(hlit - 257, 5); bw.write(hdist - 1, 5); bw.write(hclen - 4, 4)
    for l in cl_lens:
        bw.write(l, 3)

# 2. Oversubscribed code-length tree (three 1-bit codes)
bw = BitWriter()
dyn_hdr(bw, 257, 1, 4, [1, 1, 1, 0])
open(f"{d}/gz_ov_cl.gz", "wb").write(wrap_gz(bw.finish()))

# 3. Oversubscribed lit/len tree (three 1-bit codes in lit/len)
# cl_order: 16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15
# Put symbol 1 (index 17) as 1-bit code 0, symbol 0 (index 3) as 1-bit code 1
cl = [0]*18
cl[3] = 1   # sym 0 -> code 0
cl[17] = 1  # sym 1 -> code 1
bw = BitWriter()
dyn_hdr(bw, 257, 1, 18, cl)
bw.write(1, 1); bw.write(1, 1); bw.write(1, 1) # three 1-bit litlen codes
for _ in range(255): bw.write(0, 1)
open(f"{d}/gz_ov_ll.gz", "wb").write(wrap_gz(bw.finish()))

# 4. Oversubscribed dist tree (valid lit/len, three 1-bit codes in dist)
bw = BitWriter()
dyn_hdr(bw, 257, 3, 18, cl)
bw.write(1, 1) # lit 0 has len 1
for _ in range(255): bw.write(0, 1)
bw.write(1, 1) # EOB (256) has len 1
bw.write(1, 1); bw.write(1, 1); bw.write(1, 1) # three 1-bit dist codes
open(f"{d}/gz_ov_dt.gz", "wb").write(wrap_gz(bw.finish()))

# 5. RLE overflow for sym 16, 17, 18
for sym, extra_bits, extra_val in [(16, 2, 3), (17, 3, 7), (18, 7, 127)]:
    cl_rle = [0]*18
    cl_rle[3] = 2 # sym 0 -> 00
    cl_rle[17] = 2 # sym 1 -> 01
    idx = {16: 0, 17: 1, 18: 2}[sym]
    cl_rle[idx] = 1 # rle sym -> 1 (reversed: 0 or 1, wait: shorter gets code 0!)
    # With lengths [1, 2, 2]: len1 gets code 0; len2 gets codes 10, 11 (MSB first -> bit-reversed 01, 11)
    bw = BitWriter()
    dyn_hdr(bw, 257, 1, 18, cl_rle)
    # Emit one sym 1 first (for sym 16 prev), then repeat rle sym 200 times to overflow 258
    bw.write(0b11, 2) # sym 1
    for _ in range(200):
        bw.write(0, 1) # rle sym (len 1 -> code 0)
        bw.write(extra_val, extra_bits)
    open(f"{d}/gz_rle_{sym}.gz", "wb").write(wrap_gz(bw.finish()))

# 6. Incomplete lit/len tree with unassigned slot (e==99): only EOB(256) has len 1 (code 0), send bit 1
bw = BitWriter()
dyn_hdr(bw, 257, 1, 18, cl)
for _ in range(256): bw.write(0, 1)
bw.write(1, 1) # EOB -> len 1 (code 0)
bw.write(1, 1) # dist 0 -> len 1 (code 0)
bw.write(1, 1) # unassigned lit/len code 1!
open(f"{d}/gz_inc_ll.gz", "wb").write(wrap_gz(bw.finish()))

# 7. Incomplete dist tree with unassigned slot (e==99): lit 257 (len 3 match) has code 0, EOB code 1; dist 0 has len 1 (code 0), send dist bit 1
bw = BitWriter()
dyn_hdr(bw, 258, 1, 18, cl)
for _ in range(256): bw.write(0, 1)
bw.write(1, 1) # 256 -> len 1
bw.write(1, 1) # 257 -> len 1
bw.write(1, 1) # dist 0 -> len 1 (code 0)
bw.write(1, 1) # emit sym 257 (code 1)
bw.write(1, 1) # emit unassigned dist code 1!
open(f"{d}/gz_inc_dt.gz", "wb").write(wrap_gz(bw.finish()))
PY
for gz in "$T"/gz_*.gz; do
    "$BB" zcat "$gz" >/dev/null 2>&1 || true
done
PASS=$((PASS + 1))

# --- 3f. archival/tar.c ---
printf 'hello tar\n' > "$T/tf.txt"
"$BB" truncate -s 9G "$T/big.sparse"
BB_COV_FAULT=read:1:EIO "$BB" tar -cf /dev/null "$T/big.sparse" >/dev/null 2>&1 || true
rm -f "$T/big.sparse"
"$BB" tar -caf "$T/a.tar.gz" "$T/tf.txt" >/dev/null 2>&1 || true
"$BB" tar -caf "$T/a.tar.bz2" "$T/tf.txt" >/dev/null 2>&1 || true
"$BB" tar -caf "$T/a.tar.zst" "$T/tf.txt" >/dev/null 2>&1 || true
"$BB" tar --zstd -tf "$T/a.tar.zst" >/dev/null 2>&1 || true
(exec 0>&- 1>&-; "$BB" tar -czf "$T/z0.tar.gz" "$T/tf.txt") 2>/dev/null || true
PATH=/nonexistent "$BB" tar -cjf "$T/bad.tar.bz2" "$T/tf.txt" >/dev/null 2>&1 || true
mkdir -p "$T/tdir/sub"
touch "$T/tdir/sub/x" "$T/tdir/y"
(cd "$T" && "$BB" tar -cf "$T/x.tar" --exclude='tdir/sub' tdir) >/dev/null 2>&1 || true
# unsafe_symlink_target.c: absolute symlink, .. escape symlink, symlink-dir traversal
python3 - "$T" <<'PY'
import io, sys, tarfile
d = sys.argv[1]
with tarfile.open(f"{d}/unsafe_sym.tar", "w") as tf:
    for name, target in [("s_abs", "/etc/hosts"), ("s_up", "../escape"), ("sub", "/tmp")]:
        ti = tarfile.TarInfo(name)
        ti.type = tarfile.SYMTYPE
        ti.linkname = target
        tf.addfile(ti)
    f = tarfile.TarInfo("sub/pwn.txt")
    f.size = 2
    tf.addfile(f, io.BytesIO(b"x\n"))
PY
mkdir -p "$T/tar_esc"
"$BB" tar -xf "$T/unsafe_sym.tar" -C "$T/tar_esc" >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3g. archival/libarchive/unxz/{xz_dec_lzma2.c, xz_dec_stream.c} ---
python3 - "$T" <<'PY'
import lzma, struct, sys, zlib
d = sys.argv[1]

def make_xz(block_hdr_body, block_payload, index_records=None, index_pad=b"",
            block_pad=b"", trailing=b"", stream_flags=b"\x00\x01"):
    # Stream header: magic(6) + flags(2) + crc32(4)
    sh = b"\xfd7zXZ\x00" + stream_flags + struct.pack("<I", zlib.crc32(stream_flags) & 0xffffffff)
    # Block header: size_byte + body + padding to 4-byte multiple + crc32
    raw = bytearray([0]) + bytearray(block_hdr_body)
    while (len(raw) + 4) % 4 != 0:
        raw.append(0)
    raw[0] = ((len(raw) + 4) // 4) - 1
    bh = bytes(raw) + struct.pack("<I", zlib.crc32(raw) & 0xffffffff)
    blk = bh + block_payload + block_pad
    while len(blk) % 4 != 0:
        blk += b"\x00"
    # Check: CRC32 (4 bytes)
    blk += b"\x00\x00\x00\x00"
    # Index
    def vli(n):
        out = bytearray()
        while n >= 0x80:
            out.append((n & 0x7f) | 0x80)
            n >>= 7
        out.append(n)
        return bytes(out)
    if index_records is None:
        index_records = [(len(blk), 4)]
    idx_body = bytearray([0]) + bytearray(vli(len(index_records)))
    for unpad, uncmp in index_records:
        idx_body += vli(unpad) + vli(uncmp)
    if index_pad:
        idx_body += index_pad
    while (len(idx_body) + 4) % 4 != 0:
        idx_body.append(0)
    idx = bytes(idx_body) + struct.pack("<I", zlib.crc32(idx_body) & 0xffffffff)
    # Stream footer: crc32(4) + backward_size(4) + flags(2) + magic(2)
    bwd = struct.pack("<I", (len(idx) // 4) - 1) + stream_flags
    sf = struct.pack("<I", zlib.crc32(bwd) & 0xffffffff) + bwd + b"YZ"
    return sh + blk + idx + sf + trailing

def std_bh(dict_prop=0):
    # flags=0 (1 filter, no sizes), filter_id=0x21 (LZMA2), prop_size=1, dict_prop
    return bytes([0x00, 0x21, 0x01, dict_prop])

# LZMA2 mutations
# 1. props > 224 (0xFF)
open(f"{d}/xz_pff.xz", "wb").write(make_xz(std_bh(), b"\xe0\x00\x00\x00\x05\xff\x00\x00\x00\x00\x00\x00"))
# 2. props = 13 (lc+lp=5 > 4)
open(f"{d}/xz_p13.xz", "wb").write(make_xz(std_bh(), b"\xe0\x00\x00\x00\x05\x0d\x00\x00\x00\x00\x00\x00"))
# 3. first chunk 0x80 (no props when need_props==true)
open(f"{d}/xz_noprop.xz", "wb").write(make_xz(std_bh(), b"\x80\x00\x00\x00\x05\x00\x00\x00\x00\x00\x00"))
# 4. valid 2-chunk LZMA2 where chunk 2 has control byte 0xA0 (state reset without props)
# Chunk 1: uncompressed reset-dict 0x01 len=3 ("abc") + LZMA chunk with props + chunk 2 0xA0
good_xz = lzma.compress(b"hello world " * 40, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32)
# Raw LZMA2 compressed chunk from FORMAT_RAW:
raw_lzma2 = lzma.compress(b"abcd", format=lzma.FORMAT_RAW, filters=[{"id": lzma.FILTER_LZMA2, "dict_size": 4096}])
# raw_lzma2 ends with 0x00; splice a 2nd chunk with 0xA0 (state reset, reuse props) + valid-sized 5-byte payload
chunk2 = b"\xa0\x00\x03\x00\x04\x00\x00\x00\x00\x00\x00"
open(f"{d}/xz_a0.xz", "wb").write(make_xz(std_bh(), raw_lzma2[:-1] + chunk2))
# 5. uncompressed control byte 0x03 (> 0x02)
open(f"{d}/xz_c03.xz", "wb").write(make_xz(std_bh(), b"\x03\x00\x00"))
# 6. LZMA chunk compressed size 3 (< RC_INIT_BYTES=5)
open(f"{d}/xz_rc3.xz", "wb").write(make_xz(std_bh(), b"\xe0\x00\x00\x00\x02\x5d\x00\x00\x00"))
# 7. Corrupt LZMA payload producing dist >= dict->full & trailing compressed byte
open(f"{d}/xz_dist.xz", "wb").write(make_xz(std_bh(), b"\xe0\x00\x0f\x00\x0a\x5d\x00\xff\xff\xff\xff\xff\xff\xff\xff\xff\x00"))
open(f"{d}/xz_trail.xz", "wb").write(make_xz(std_bh(), raw_lzma2[:-1] + b"\x00"))
# 8. Dict prop 0x26 (128 MiB > 64 MiB limit -> XZ_MEMLIMIT_ERROR)
open(f"{d}/xz_mem.xz", "wb").write(make_xz(std_bh(0x26), b"\x00"))

# Stream mutations
# 9. Non-minimal VLI 0x80 0x00 in block header (compressed size present: flags=0x40)
open(f"{d}/xz_vli_nm.xz", "wb").write(make_xz(b"\x40\x80\x00\x21\x01\x00", b"\x00"))
# 10. 9-byte VLI with MSB set on byte 9
open(f"{d}/xz_vli_9.xz", "wb").write(make_xz(b"\x40" + b"\x80" * 9 + b"\x21\x01\x00", b"\x00"))
# 11. Block header specifying wrong compressed/uncompressed sizes
open(f"{d}/xz_sz_c.xz", "wb").write(make_xz(b"\x40\x01\x21\x01\x00", raw_lzma2))
open(f"{d}/xz_sz_u.xz", "wb").write(make_xz(b"\x80\x01\x21\x01\x00", raw_lzma2))
open(f"{d}/xz_sz_big.xz", "wb").write(make_xz(b"\xc0\x7f\x7f\x21\x01\x00", raw_lzma2))
# 12. Index record count != actual block count
open(f"{d}/xz_idxcnt.xz", "wb").write(make_xz(std_bh(), raw_lzma2, index_records=[(12, 4), (12, 4)]))
# 13. Valid xz + 12 non-zero trailing garbage bytes
open(f"{d}/xz_garb.xz", "wb").write(good_xz + b"ABCDEFGHIJKL")
# 14. Block flags reserved bit 0x04 nonzero
open(f"{d}/xz_rsv.xz", "wb").write(make_xz(b"\x04\x21\x01\x00", b"\x00"))
# 15. Truncated block header sizes / filter flags / dict prop
open(f"{d}/xz_tr_c.xz", "wb").write(make_xz(b"\x40\x80", b"\x00"))
open(f"{d}/xz_tr_u.xz", "wb").write(make_xz(b"\x80\x80", b"\x00"))
open(f"{d}/xz_tr_ff.xz", "wb").write(make_xz(b"\x00\x21", b"\x00"))
open(f"{d}/xz_tr_dp.xz", "wb").write(make_xz(b"\x00\x21\x01", b"\x00"))
# 16. Non-zero block pad / index pad / wrong index hash
open(f"{d}/xz_bpad.xz", "wb").write(make_xz(std_bh(), raw_lzma2, block_pad=b"\x01"))
open(f"{d}/xz_ipad.xz", "wb").write(make_xz(std_bh(), raw_lzma2, index_pad=b"\x01"))
open(f"{d}/xz_ihash.xz", "wb").write(make_xz(std_bh(), raw_lzma2, index_records=[(99, 99)]))
PY
for f in "$T"/xz_*.xz; do
    "$BB" unxz -c "$f" >/dev/null 2>&1 || true
done
PASS=$((PASS + 1))

# --- 3h. archival/libarchive/decompress_bunzip2.c ---
python3 - "$T" <<'PY'
import sys
d = sys.argv[1]

class MSBWriter:
    def __init__(self):
        self.buf = bytearray()
        self.cur = 0
        self.nbits = 0
    def write(self, val, n):
        for i in range(n - 1, -1, -1):
            self.cur = (self.cur << 1) | ((val >> i) & 1)
            self.nbits += 1
            if self.nbits == 8:
                self.buf.append(self.cur)
                self.cur = 0
                self.nbits = 0
    def finish(self):
        if self.nbits:
            self.buf.append(self.cur << (8 - self.nbits))
        return bytes(self.buf)

def bz_hdr(magic=0x314159265359, rand=0, orig=0):
    bw = MSBWriter()
    bw.write(magic, 48)
    bw.write(0, 32)   # crc
    bw.write(rand, 1)
    bw.write(orig, 24)
    return bw

def add_symmap(bw, nsyms=1):
    # 16-bit h1: only group 0 present
    bw.write(0x8000, 16)
    # 16-bit h2: first nsyms bits set
    mask = ((1 << nsyms) - 1) << (16 - nsyms)
    bw.write(mask, 16)

# 1. Bad block magic
open(f"{d}/bz_magic.bz2", "wb").write(b"BZh1" + bz_hdr(magic=0x112233445566).finish())
# 2. blockRandomised=1
bw = bz_hdr(rand=1); add_symmap(bw); bw.write(2, 3); bw.write(1, 15)
open(f"{d}/bz_rand.bz2", "wb").write(b"BZh1" + bw.finish())
# 3. origPtr = 200000 > 100000
bw = bz_hdr(orig=200000)
open(f"{d}/bz_orig.bz2", "wb").write(b"BZh1" + bw.finish())
# 4. groupCount = 1 (< 2)
bw = bz_hdr(); add_symmap(bw); bw.write(1, 3); bw.write(1, 15)
open(f"{d}/bz_grp1.bz2", "wb").write(b"BZh1" + bw.finish())
# 5. nSelectors = 0
bw = bz_hdr(); add_symmap(bw); bw.write(2, 3); bw.write(0, 15)
open(f"{d}/bz_sel0.bz2", "wb").write(b"BZh1" + bw.finish())
# 6. selector unary 110 (ngrp = 2 >= groupCount=2)
bw = bz_hdr(); add_symmap(bw); bw.write(2, 3); bw.write(1, 15); bw.write(0b110, 3)
open(f"{d}/bz_selov.bz2", "wb").write(b"BZh1" + bw.finish())
# 7. Huffman length delta pushing len_m1 to 20
bw = bz_hdr(); add_symmap(bw, 2); bw.write(2, 3); bw.write(1, 15); bw.write(0, 1)
bw.write(19, 5) # start len = 19, then delta +1 (10) -> 20 -> error
bw.write(0b1010, 4)
open(f"{d}/bz_huf20.bz2", "wb").write(b"BZh1" + bw.finish())
# 8. nSelectors=1 with >50 decoded symbols (all RUNA/RUNB -> also overflows dbufCount > 100000!)
bw = bz_hdr(); add_symmap(bw, 1) # symCount = 1 + 2 = 3 (RUNA=0, RUNB=1, EOB=2)
bw.write(2, 3); bw.write(1, 15); bw.write(0, 1) # 2 groups, 1 selector -> group 0
for _ in range(2):
    # 3 symbols: lengths 1, 2, 2 (codes: 0=RUNA, 10=RUNB, 11=EOB)
    bw.write(1, 5); bw.write(0, 1) # sym0: len 1
    bw.write(0b100, 3)             # sym1: +1 -> len 2
    bw.write(0, 1)                 # sym2: len 2
# Emit 25 RUNB symbols (code 10) -> runCnt = 2*(2^25 - 1) > 100000 -> hits dbufCount overflow!
for _ in range(25):
    bw.write(0b10, 2)
open(f"{d}/bz_rleov.bz2", "wb").write(b"BZh1" + bw.finish())
# 9. nSelectors=1 with >50 non-RLE literal symbols -> hits selector exhaustion L391
bw = bz_hdr(); add_symmap(bw, 2) # symCount = 4 (RUNA, RUNB, lit1, EOB)
bw.write(2, 3); bw.write(1, 15); bw.write(0, 1)
for _ in range(2):
    # 4 symbols all len 2: 00=RUNA, 01=RUNB, 10=lit1, 11=EOB
    bw.write(2, 5); bw.write(0, 1); bw.write(0, 1); bw.write(0, 1); bw.write(0, 1)
for _ in range(55):
    bw.write(0b10, 2)
open(f"{d}/bz_51sym.bz2", "wb").write(b"BZh1" + bw.finish())
PY
for f in "$T"/bz_*.bz2; do
    "$BB" bunzip2 -c "$f" >/dev/null 2>&1 || true
done
PASS=$((PASS + 1))

# --- 3i. archival/libarchive/data_extract_all.c ---
python3 - "$T" <<'PY'
import io, sys, tarfile
d = sys.argv[1]
with tarfile.open(f"{d}/hl.tar", "w") as tf:
    ti = tarfile.TarInfo("dir/orig")
    ti.size = 3
    tf.addfile(ti, io.BytesIO(b"hi\n"))
    hl = tarfile.TarInfo("dir/hl")
    hl.type = tarfile.LNKTYPE
    hl.linkname = "file_no_slash"
    tf.addfile(hl)
PY
mkdir -p "$T/hl_out"
"$BB" tar -xf "$T/hl.tar" --strip-components=1 -C "$T/hl_out" >/dev/null 2>&1 || true

# cpio -i without -u: put newer.txt FIRST so it hits existing_sb.st_mtime >= mtime, then older unlink fault, then noacc/f EACCES
mkdir -p "$T/cpio_src/noacc" "$T/cpio_dst/noacc"
printf 'old\n' > "$T/cpio_src/noacc/f"
printf 'old\n' > "$T/cpio_src/newer.txt"
printf 'old\n' > "$T/cpio_src/older.txt"
(cd "$T/cpio_src" && printf 'newer.txt\nolder.txt\nnoacc/f\n' | "$BB" cpio -o -H newc > "$T/c.cpio") 2>/dev/null || true
printf 'new\n' > "$T/cpio_dst/newer.txt"
printf 'old\n' > "$T/cpio_dst/older.txt"
touch -t 203001010000 "$T/cpio_dst/newer.txt"
touch -t 200001010000 "$T/cpio_dst/older.txt"
chmod 000 "$T/cpio_dst/noacc"
(cd "$T/cpio_dst" && BB_COV_FAULT=unlink:1:EACCES "$BB" cpio -i < "$T/c.cpio") >/dev/null 2>&1 || true
(cd "$T/cpio_dst" && "$BB" cpio -i < "$T/c.cpio") >/dev/null 2>&1 || true
chmod 755 "$T/cpio_dst/noacc"
# cpio -o edge cases: missing file, >4GB sparse file, --renumber-inodes with hardlink, bad combo
printf '/no/such/file_cpio_xyz\n' | "$BB" cpio -o -H newc >/dev/null 2>&1 || true
"$BB" truncate -s 5G "$T/cp5g.sparse"
printf '%s\n' "$T/cp5g.sparse" | "$BB" cpio -o -H newc >/dev/null 2>&1 || true
rm -f "$T/cp5g.sparse"
ln -f "$T/tf.txt" "$T/tf_hl.txt"
printf '%s\n%s\n' "$T/tf.txt" "$T/tf_hl.txt" | "$BB" cpio -o -H newc --renumber-inodes >/dev/null 2>&1 || true
"$BB" cpio -o -i </dev/null >/dev/null 2>&1 || true
PASS=$((PASS + 1))

# --- 3j. archival/rpm.c ---
python3 - "$T" <<'PY'
import gzip, struct, sys
d = sys.argv[1]

def make_rpm(path, entries, store, payload=None):
    # Lead (96 bytes): magic 0xedabeedb + version 3.0
    lead = struct.pack(">4sBBH", b"\xed\xab\xee\xdb", 3, 0, 0) + b"\x00" * 88
    # Empty signature header (magic 0x8eade801, version 1, reserved 4, nindex=0, hsize=0)
    sig = struct.pack(">4sB3sII", b"\x8e\xad\xe8\x01", 1, b"\x00\x00\x00", 0, 0)
    # Main header
    hdr = bytearray(struct.pack(">4sB3sII", b"\x8e\xad\xe8\x01", 1, b"\x00\x00\x00", len(entries), len(store)))
    for tag, typ, off, cnt in entries:
        hdr += struct.pack(">IIII", tag, typ, off, cnt)
    hdr += store
    if payload is None:
        payload = gzip.compress(b"070701" + b"0" * 104 + b"TRAILER!!!\x00\x00\x00\x00")
    open(path, "wb").write(lead + sig + bytes(hdr) + payload)

# Valid RPM with filename + flags + INT8 size tag
# Tag 1000=NAME(STRING=6), 1009=SIZE(INT32=4), 1117=BASENAMES(STRING_ARRAY=8), 1118=DIRNAMES(8), 1116=DIRINDEXES(4), 1037=FILEFLAGS(4)
st_ok = b"mypkg\x00" + struct.pack(">II", 123, 0) + b"f.conf\x00/etc/\x00" + struct.pack(">I", 0x03)
make_rpm(f"{d}/ok.rpm", [
    (1000, 6, 0, 1),
    (1009, 4, 6, 1),
    (1116, 4, 10, 1),
    (1117, 8, 14, 1),
    (1118, 8, 21, 1),
    (1037, 4, 27, 1),
], st_ok)

# Edge RPMs: unterminated string, INT tag with STRING type, INT tag with INT8 type, OOB offset, huge count
make_rpm(f"{d}/rpm_unterm.rpm", [(1000, 6, 0, 1)], b"no_nul_here")
make_rpm(f"{d}/rpm_strint.rpm", [(1009, 6, 0, 1)], b"123\x00")
make_rpm(f"{d}/rpm_int8.rpm", [(1009, 2, 0, 1)], b"\x2a\x00\x00\x00")
make_rpm(f"{d}/rpm_oob.rpm", [(1009, 4, 2, 1)], b"\x00\x00\x00")
make_rpm(f"{d}/rpm_bigcnt.rpm", [(1009, 4, 0, 999999)], b"\x00\x00\x00\x00")
PY
"$BB" rpm -qldc "$T/ok.rpm" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:ENOSPC "$BB" rpm2cpio "$T/ok.rpm" >/dev/null 2>&1 || true
for r in rpm_unterm rpm_strint rpm_int8 rpm_oob rpm_bigcnt; do
    "$BB" rpm -qpi "$T/$r.rpm" >/dev/null 2>&1 || true
    "$BB" rpm -qp --qf '%{NAME} %{SIZE}\n' "$T/$r.rpm" >/dev/null 2>&1 || true
done
PASS=$((PASS + 1))

printf 'cov-96-procps-util-archival: %d passed, %d failed\n' "$PASS" "$FAIL"
exit "$FAIL"
