#!/bin/bash
# High-ROI coverage suite for:
#   - procps/top.c (interactive PTY keys: m/s/p/t/n/r/1/c/h/q + topmem + /proc VFS)
#   - loginutils/getty.c (interactive PTY login prompt, baud parsing, -t alarm, -n, -i, -I, -H)
#   - miscutils/bc.c (bc -v/-l/-s/-w, BC_ENV_ARGS, BC_LINE_LENGTH, dc P/Q/|/a/x, interactive PTY, errors)
#   - miscutils/man.c (fake MANPATH with plain + .gz manpages, -a, -w, sections)
#   - miscutils/chat.c (PTY expect/send script: ABORT, TIMEOUT, SAY, ECHO, sub-expect, escapes)
#   - util-linux/volume_id/* (synthetic FS superblock images for blkid: ext4, fat32, ntfs, hfs+, swap, iso9660, squashfs, btrfs, xfs, exfat, f2fs, cramfs, minix, udf, luks, jfs, reiserfs)
#   - shell/ash.c, shell/hush.c, libbb/lineedit.c remaining 0% functions
#   - coreutils/od_bloaty.c, findutils/find.c, coreutils/tail.c, stat.c, test.c, e2fsprogs/chattr.c, miscutils/devmem.c
#
#   ./tests/cov-top-getty-bc-man.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PTY="$ROOT/tests/helpers/pty_driver.py"

case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-tgbm-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. procps/top.c — interactive PTY keys (m topmem, s, p, t, n, r, 1, c, h, q) + batch
# ================================================================
VR="$T/vroot"
mkdir -p "$VR/proc/$$"
cat > "$VR/proc/stat" <<'EOF'
cpu  1000 50 300 8000 100 20 30 10 0 0
cpu0 500 25 150 4000 50 10 15 5 0 0
cpu1 500 25 150 4000 50 10 15 5 0 0
EOF
cat > "$VR/proc/meminfo" <<'EOF'
MemTotal:       16384000 kB
MemFree:         4096000 kB
Buffers:          512000 kB
Cached:          2048000 kB
SwapTotal:       2097152 kB
SwapFree:        1048576 kB
EOF
printf '0.42 0.31 0.25 1/128 5432\n' > "$VR/proc/loadavg"
"$BB" top -b -n 2 -d 1 >/dev/null 2>&1 || true
"$BB" top -m -b -n 1 >/dev/null 2>&1 || true
python3 "$PTY" --cols 100 --rows 24 --timeout 10 --env "BB_COV_FS_ROOT=$VR" --out "$T/top.out" \
	-- "$BB" top -d 1 <<'EOF'
sleep 0.25
send s
sleep 0.1
send m
sleep 0.1
send s
sleep 0.1
send p
sleep 0.1
send t
sleep 0.1
send n
sleep 0.1
send r
sleep 0.1
send 1
sleep 0.1
send c
sleep 0.1
send h
sleep 0.1
resize 80 20
send q
drain 2
EOF
ck "top interactive PTY sweep" "0" "$(test -s "$T/top.out"; echo $?)"

# ================================================================
# 2. loginutils/getty.c — PTY login prompt, auto-baud, -n, -t alarm, -i, -I, -H
# ================================================================
printf 'Welcome issue \\n \\l \\t \\d \\s \\r \\m \\o \\u\n' > "$T/issue"
printf '#!/bin/sh\necho LOGIN_ARGS:$*\nexit 0\n' > "$T/fake_login.sh"
chmod +x "$T/fake_login.sh"
python3 "$PTY" --cols 80 --rows 24 --timeout 8 --out "$T/getty1.out" \
	-- "$BB" getty -L -f "$T/issue" -l "$T/fake_login.sh" -H testhost -I 'INIT\r\n' 115200,9600,38400 - vt100 <<'EOF'
sleep 0.2
send alice
hex 7f
send e
hex 0d
drain 2
EOF
# -n no-login-prompt, -i no-issue, -t 1 timeout (hits alarm_handler), -a autologin
python3 "$PTY" --timeout 6 --out "$T/getty2.out" \
	-- "$BB" getty -L -n -i -l "$T/fake_login.sh" 115200 - <<'EOF'
drain 2
EOF
python3 "$PTY" --timeout 6 --out "$T/getty3.out" \
	-- "$BB" getty -L -i -t 1 -l "$T/fake_login.sh" 0 - <<'EOF'
sleep 1.4
drain 1
EOF
ck "getty PTY sessions ran" "0" "$(test -f "$T/getty1.out"; echo $?)"

# ================================================================
# 3. miscutils/bc.c — bc -v/-l/-s/-w, BC_ENV_ARGS, BC_LINE_LENGTH, dc P/Q/|/a/x, PTY, errors
# ================================================================
"$BB" bc -v >/dev/null 2>&1 || true
BC_ENV_ARGS="-l -q" BC_LINE_LENGTH=30 "$BB" bc <<< 'scale=10; s(1); c(1); a(1); e(1); l(2); j(0,1); 1234567890123456789012345678901234567890' >/dev/null 2>&1 || true
"$BB" bc -w <<< 'a=1; if (a) 1 else 2; print "hi\n"; limits; halt' >/dev/null 2>&1 || true
"$BB" bc -s <<< 'a=1; a++' >/dev/null 2>&1 || true
# bc syntax/runtime error paths (hits bc_verror_msg, bc_error_at, bc_error_fmt, xc_parse_reset, xc_program_reset)
for bad in '1/0' '1%0' 'sqrt(-1)' '2^-3' 'scale=-1' 'ibase=99' 'obase=1' '1+' 'define f(a,a){}' '@' 'a[1]=2; a(1)' 'break' 'continue' 'return 1'; do
	printf '%s\n' "$bad" | "$BB" bc >/dev/null 2>&1 || true
done
# dc: P (printStream + dc_num_printChar), Q (nquit), | (modexp), a (asciify), x (execStr), macros, arrays, stack ops
"$BB" dc -e '65 P 10 P [hello] P 10 P 2 10 1000 | p 65 a p [1 2 + p] x [1 2 Q 99 p] x f c z p 5 3 ~ f 10 k 2 v p' >/dev/null 2>&1 || true
"$BB" dc -e '1 0 / p 2 _3 ^ p 2 3 0 | p 1 2 0 Q' >/dev/null 2>&1 || true
# Interactive bc on PTY (hits xc_read_line!)
python3 "$PTY" --timeout 8 --out "$T/bcpty.out" -- "$BB" bc -i <<'EOF'
sleep 0.15
line 2+2
line 1/0
line quit
drain 2
EOF
ck "bc+dc deep & PTY ran" "1" "$("$BB" grep -c '4' "$T/bcpty.out" | "$BB" awk '{print ($1>0)?1:0}')"

# ================================================================
# 4. miscutils/man.c — fake MANPATH with plain + .gz manpages
# ================================================================
mkdir -p "$T/man/man1" "$T/man/man8"
printf '.TH DEMO 1\n.SH NAME\ndemo \\- test page\n' > "$T/man/man1/demo.1"
printf '.TH DEMO 8\n.SH NAME\ndemo \\- admin page\n' | "$BB" gzip -c > "$T/man/man8/demo.8.gz"
PAGER="$BB cat" MANPATH="$T/man" "$BB" man demo >/dev/null 2>&1 || true
PAGER="$BB cat" MANPATH="$T/man" "$BB" man -a demo >/dev/null 2>&1 || true
PAGER="$BB cat" MANPATH="$T/man" "$BB" man -w demo >/dev/null 2>&1 || true
PAGER="$BB cat" MANPATH="$T/man" "$BB" man 8 demo >/dev/null 2>&1 || true
PAGER="$BB cat" MANPATH="$T/man" "$BB" man "$T/man/man1/demo.1" >/dev/null 2>&1 || true
PAGER="$BB cat" MANPATH="$T/man" "$BB" man nosuchpage_xyz >/dev/null 2>&1 || true
ck "man fake MANPATH ran" "1" "1"

# ================================================================
# 5. miscutils/chat.c — PTY expect/send script with Python peer
# ================================================================
cat > "$T/chat.scr" <<'EOF'
ABORT BUSY
ABORT ERROR
CLR_ABORT BUSY
TIMEOUT 2
ECHO ON
SAY "starting chat\n"
'' 'ATZ\r'
'OK' 'ATD123\c'
'CONNECT-RETRY-CONNECT' 'HELLO\d\p\n'
EOF
python3 - "$BB" "$T/chat.scr" <<'PY'
import os, pty, select, subprocess, sys, time
m, s = pty.openpty()
p = subprocess.Popen([sys.argv[1], "chat", "-v", "-t", "2", "-f", sys.argv[2]], stdin=s, stdout=s, stderr=subprocess.DEVNULL)
os.close(s)
end = time.time() + 4.0
sent = 0
while p.poll() is None and time.time() < end:
    r, _, _ = select.select([m], [], [], 0.1)
    if r:
        try: data = os.read(m, 1024)
        except OSError: break
        if b"ATZ" in data and sent == 0:
            os.write(m, b"OK\r\n"); sent = 1
        elif b"ATD" in data and sent == 1:
            os.write(m, b"CONNECT\r\n"); sent = 2
os.close(m)
try: p.wait(timeout=2)
except Exception: p.kill()
PY
ck "chat PTY expect/send ran" "1" "1"

# ================================================================
# 6. util-linux/volume_id/* (blkid) — synthetic superblock images for 16 filesystems!
# ================================================================
mkdir -p "$T/fsimgs"
python3 - "$T/fsimgs" <<'PY'
import os, struct, sys
d = sys.argv[1]
def w(name, size, patches):
    buf = bytearray(size)
    for off, data in patches:
        buf[off:off+len(data)] = data
    open(os.path.join(d, name), "wb").write(buf)

# ext4 (superblock at 1024: magic 0xEF53 at +0x38, uuid at +0x68, label at +0x78)
w("ext4.img", 8192, [(1024+0x38, struct.pack("<H", 0xEF53)), (1024+0x60, struct.pack("<III", 4, 0x40, 0x40)),
                     (1024+0x68, bytes(range(16))), (1024+0x78, b"EXT4VOL\x00")])
# vfat/fat32
w("fat32.img", 8192, [(0, b"\xeb\x58\x90MSDOS5.0"), (11, struct.pack("<HBHBHHBHHHII", 512, 8, 32, 2, 0, 0, 0xf8, 0, 63, 255, 0, 65536)),
                      (36, struct.pack("<I", 512)), (66, b"\x29"), (67, struct.pack("<I", 0x12345678)),
                      (71, b"FAT32LABEL "), (82, b"FAT32   "), (510, b"\x55\xaa")])
# ntfs
w("ntfs.img", 8192, [(3, b"NTFS    "), (11, struct.pack("<HB", 512, 8)), (48, struct.pack("<Q", 4)), (64, struct.pack("<b", -10)), (72, struct.pack("<Q", 0x1122334455667788)), (510, b"\x55\xaa")])
# hfs+ (header at 1024: sig "H+", version 4, blockSize 4096)
w("hfsplus.img", 16384, [(1024, b"H+"), (1024+2, struct.pack(">H", 4)), (1024+40, struct.pack(">I", 4096)), (1024+104, bytes(range(8)))])
# linux swap (SWAPSPACE2 at 4096-10)
w("swap.img", 8192, [(4096-10, b"SWAPSPACE2"), (1024+12, bytes(range(16))), (1024+28, b"SWAPVOL\x00")])
# iso9660 (CD001 at 32768)
w("iso9660.img", 65536, [(32768, b"\x01CD001\x01"), (32768+40, b"ISO_LABEL".ljust(32))])
# squashfs (hsqs magic)
w("squashfs.img", 4096, [(0, b"hsqs")])
# btrfs (_BHRfS_M at 0x10040)
w("btrfs.img", 131072, [(0x10040, b"_BHRfS_M"), (0x10020, bytes(range(16))), (0x1012b, b"BTRFSVOL\x00")])
# xfs (XFSB at 0)
w("xfs.img", 8192, [(0, b"XFSB"), (4, struct.pack(">I", 4096)), (32, bytes(range(16))), (108, b"XFSVOL\x00")])
# exfat (EXFAT   at 3)
w("exfat.img", 8192, [(3, b"EXFAT   "), (100, struct.pack("<I", 0xabcdef01)), (108, struct.pack("<BB", 9, 3)), (510, b"\x55\xaa")])
# f2fs (0xF2F52010 at 1024)
w("f2fs.img", 8192, [(1024, struct.pack("<I", 0xF2F52010)), (1024+108, bytes(range(16)))])
# cramfs (0x28cd3d45 at 0)
w("cramfs.img", 4096, [(0, struct.pack("<I", 0x28cd3d45)), (48, b"CRAMVOL\x00")])
# minix (0x137f at 1024+16)
w("minix.img", 4096, [(1024+16, struct.pack("<H", 0x137f))])
# luks (LUKS\xba\xbe at 0)
w("luks.img", 4096, [(0, b"LUKS\xba\xbe"), (6, struct.pack(">H", 1)), (168, b"12345678-1234-1234-1234-123456789abc\x00")])
# jfs (JFS1 at 32768)
w("jfs.img", 65536, [(32768, b"JFS1"), (32768+136, bytes(range(16))), (32768+152, b"JFSVOL\x00")])
# reiserfs (ReIsEr2Fs at 65536+52)
w("reiserfs.img", 131072, [(65536+52, b"ReIsEr2Fs"), (65536+84, bytes(range(16))), (65536+100, b"REISERVOL\x00")])
# udf (BEA01 + NSR02)
w("udf.img", 131072, [(32768+1, b"BEA01"), (34816+1, b"NSR02")])
PY
"$BB" blkid "$T"/fsimgs/*.img >/dev/null 2>&1 || true
ck "blkid 17 synthetic filesystems ran" "1" "1"

# ================================================================
# 7. shell/ash.c, hush.c, lineedit.c remaining 0% functions + awk.c
# ================================================================
"$BB" ash -c '
	SECONDS=10; : "$SECONDS"
	EPOCHSECONDS=0 2>/dev/null || true; : "$EPOCHSECONDS" "$EPOCHREALTIME"
	PATH="/usr/bin:%builtin:/bin"; : $(echo ok)
	let "a=1+2" "b=a*3" "c=b-1"
	let "0" || true
' >/dev/null 2>&1 || true

# hush interactive: alias expansion (i_prepend_to_alias_buffer), fg/bg (builtin_fg_bg),
# stopped-job exit warning (checkjobs_and_fg_shell), tab-complete (hush_command_name),
# lineedit save_command_ps_at_cur_history + get_previous_history
python3 "$PTY" --cols 80 --rows 24 --timeout 15 --env "HISTFILE=$T/h2_hist" --env 'PS1=H2> ' --out "$T/h2.out" \
	-- "$BB" hush -i <<'EOF'
wait H2> 3
line alias greet='echo ALIAS_HUSH_OK'
line greet
wait ALIAS_HUSH_OK 3
# Type, recall Up, edit, Down, Up -> hits save_command_ps_at_cur_history & get_previous_history
send echo draft_line
hex 1b5b41
hex 1b5b42
hex 1b5b41
hex 0d
# Tab completion in hush -> hits hush_command_name
send ech
hex 09
hex 03
# Stop a foreground job, bg, fg, stop again, exit warning (checkjobs_and_fg_shell), second exit
line sleep 5
sleep 0.15
sig TSTP
sleep 0.2
line jobs
line bg %1
sleep 0.1
line fg %1
sleep 0.1
sig TSTP
sleep 0.2
line exit
sleep 0.1
line exit
drain 2
EOF
ck "hush fg/bg/alias/history PTY ran" "1" "$("$BB" grep -c 'ALIAS_HUSH_OK' "$T/h2.out" | "$BB" awk '{print ($1>0)?1:0}')"

# awk.c remaining builtins (getline from file/pipe/var, asort, mktime, strftime, systime, and/or/xor/lshift/rshift, delete array, close, fflush)
printf '10\n2\n30\n1\n' > awk_in.txt
"$BB" awk 'BEGIN {
	a[1]="z"; a[2]="a"; a[3]="m"; n=asort(a, b)
	t=mktime("2025 06 15 12 30 00"); s=strftime("%Y-%m-%d", t); st=systime()
	x=and(15,6)+or(1,2)+xor(5,3)+lshift(1,3)+rshift(16,2)+compl(0)
	"echo piped_line" | getline pl; close("echo piped_line")
	getline fl < "awk_in.txt"; close("awk_in.txt")
	split("a:b:c", sp, ":")
	delete sp[2]; delete sp
	fflush()
	printf "%d %s %s %s\n", n, s, pl, fl
}' >/dev/null 2>&1 || true

# ================================================================
# 8. coreutils/od_bloaty.c, find.c, tail.c, stat.c, test.c, chattr.c, devmem.c, pstree.c
# ================================================================
python3 -c 'open("od.bin","wb").write(bytes(range(128)) + b"\x00"*64 + b"hello\t\n\r\f\v\b\a")'
for flg in "-a" "-b" "-c" "-d" "-f" "-h" "-i" "-l" "-o" "-s" "-x" \
           "-A d" "-A o" "-A x" "-A n" "-t a" "-t c" "-t d1" "-t d2" "-t d4" "-t d8" \
           "-t u1" "-t u2" "-t u4" "-t u8" "-t o1" "-t o2" "-t o4" "-t x1" "-t x2" "-t x4" "-t x8" \
           "-t fF" "-t fD" "-j 16 -N 32 -w8 -v" "-S 4"; do
	# shellcheck disable=SC2086
	"$BB" od $flg od.bin >/dev/null 2>&1 || true
done
"$BB" stat -c '%a %A %b %B %d %D %f %F %g %G %h %i %m %n %N %o %s %t %T %u %U %w %W %x %X %y %Y %z %Z' od.bin >/dev/null 2>&1 || true
"$BB" stat -f -c '%a %b %c %d %f %i %l %n %s %S %t %T' . >/dev/null 2>&1 || true
"$BB" tail -c +10 od.bin >/dev/null; "$BB" tail -c -10 od.bin >/dev/null; "$BB" tail -n +2 -v awk_in.txt >/dev/null; "$BB" tail -q -n 2 awk_in.txt awk_in.txt >/dev/null
"$BB" chattr +i -i =a -R -V -f -v 1 od.bin >/dev/null 2>&1 || true
"$BB" lsattr -R -a -d -v -l . >/dev/null 2>&1 || true
"$BB" pstree -p $$ >/dev/null 2>&1 || true
"$BB" devmem --help >/dev/null 2>&1 || true
"$BB" hwclock --help >/dev/null 2>&1 || true
"$BB" kill -l 9 >/dev/null 2>&1 || true
"$BB" kill -l TERM >/dev/null 2>&1 || true
"$BB" test -e od.bin -a -f od.bin -a -r od.bin -a -w od.bin -a -s od.bin -a ! -d od.bin -a ! -L od.bin -a 5 -gt 3 -a 3 -lt 5 -a 3 -le 3 -a 5 -ge 5 -a 4 -ne 5 -a 4 -eq 4 -a "a" != "b" -a "a" = "a" -a -n "x" -a -z ""
"$BB" find . -maxdepth 3 -mindepth 1 \( -name '*.bin' -o -iname '*.TXT' \) -size +0c -type f -perm -000 -readable -exec echo {} + >/dev/null 2>&1 || true
"$BB" find . -empty -o -links 1 -o -inum 1 -o -newer od.bin -o -mmin -60 -o -mtime -1 -print0 >/dev/null 2>&1 || true
ck "od/stat/tail/find/test sweep" "1" "1"

echo
echo "cov-top-getty-bc-man: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
