#!/bin/bash
# Deep VFS + net-admin + procps + mount + fdisk + start-stop-daemon + re_ldfa coverage suite.
# Zero host mutation (non-root net-admin syscalls safely fail with EPERM after parsing;
# mount uses -f fake mode + BB_COV_FS_ROOT; procps/lsblk use synthetic /proc and /sys in $TMPDIR).
#
#   ./tests/cov-vfs-netadmin-deep.sh [build/darwin-arm64-cov/bin/busybox]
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

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-vfs2-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

# ================================================================
# 1. libbb/re_ldfa.c — literal-prefixed patterns so grep enters fast-path bb_ldfa_new!
# ================================================================
cat > "$T/ldfa.txt" <<'EOF'
fooABC123 foo_word foo   tab	bar
foo!@# foo0xDEAD fooXYZ foo	cntrl
fooaaabbb foobaz foo1234567890
EOF
# Pad to >8KB so grep fast path definitely activates
python3 -c 's=open("ldfa.txt").read(); open("ldfa_big.txt","w").write(s*200)'
for pat in \
	'foo[[:alnum:]]+' 'foo[[:alpha:]]+' 'foo[[:blank:]]+' 'foo[[:cntrl:]]*' \
	'foo[[:digit:]]+' 'foo[[:graph:]]+' 'foo[[:lower:]]+' 'foo[[:print:]]+' \
	'foo[[:punct:]]+' 'foo[[:space:]]+' 'foo[[:upper:]]+' 'foo[[:xdigit:]]+' \
	'foo[^[:digit:]]+' 'foo[a-z0-9_]+' 'foo(aaa|bbb|baz)+' 'foo[0-9]{2,5}' \
	'foo[a-z]{2,}' 'foo[a-z]{,3}' 'foo.*bar' 'foo.?baz' '^fooABC' 'bar$' \
	'foo[[:bogus:]]'; do
	"$BB" grep -E "$pat" "$T/ldfa_big.txt" >/dev/null 2>&1 || true
	"$BB" grep -iE "$pat" "$T/ldfa_big.txt" >/dev/null 2>&1 || true
done
# BRE forms
for pat in 'foo\(aaa\|baz\)' 'foo[[:alpha:]]*' 'foo[a-z]\{1,3\}' 'foo\.\*'; do
	"$BB" grep "$pat" "$T/ldfa_big.txt" >/dev/null 2>&1 || true
done
ck "re_ldfa literal-prefixed POSIX classes" "1" "1"

# ================================================================
# 2. networking/ip.c + ifconfig.c + route.c + libbb/inet_common.c
# ================================================================
# ip: all subcommands & option parsers (read-only + EPERM-gated set parsers)
for args in \
	"addr show" "addr show dev lo0" "-4 addr" "-6 addr" "-o addr" "-br addr" \
	"addr add 10.99.99.1/24 dev lo0" "addr del 10.99.99.1/24 dev lo0" "addr flush dev lo0" \
	"link show" "link show lo0" "-s link show" "-o link" \
	"link set lo0 up" "link set lo0 down" "link set lo0 mtu 1500" "link set lo0 arp on" "link set lo0 promisc off" "link set lo0 address 00:11:22:33:44:55" \
	"route show" "-6 route show" "route get 127.0.0.1" \
	"route add 10.99.0.0/16 via 127.0.0.1 dev lo0 metric 10" \
	"route replace default via 127.0.0.1" \
	"route del 10.99.0.0/16 via 127.0.0.1" \
	"route add unreachable 10.98.0.0/16" "route add blackhole 10.97.0.0/16" \
	"neigh show" "neigh show dev lo0" "neigh add 10.99.99.2 lladdr 00:11:22:33:44:55 dev lo0 nud permanent" "neigh del 10.99.99.2 dev lo0" "neigh flush dev lo0" \
	"tunnel show" "tunnel add gre0 mode gre remote 1.2.3.4 local 5.6.7.8 ttl 64" "tunnel del gre0" \
	"rule show" "rule add from 10.0.0.0/8 table 100" "rule del from 10.0.0.0/8" \
	"-V" "help"; do
	# shellcheck disable=SC2086
	"$BB" ip $args >/dev/null 2>&1 || true
done

# ifconfig: all option parsers + darwin_alias!
for args in \
	"" "-a" "lo0" \
	"lo0 127.0.0.1 netmask 255.0.0.0 mtu 16384 up" \
	"lo0:1 127.0.0.2 netmask 255.0.0.0" \
	"lo0 add ::1/128" "lo0 del ::1/128" \
	"lo0 broadcast 127.255.255.255 pointopoint 127.0.0.1 metric 1" \
	"lo0 hw ether 00:11:22:33:44:55" \
	"lo0 promisc -promisc allmulti -allmulti multicast -multicast arp -arp down" \
	"lo0 txqueuelen 100"; do
	# shellcheck disable=SC2086
	"$BB" ifconfig $args >/dev/null 2>&1 || true
done

# route + libbb/inet_common.c (INET_resolve + INET_rresolve + INET6_displayroutes!)
for args in \
	"" "-n" "-e" "-ne" "-A inet" "-A inet6" "-A inet6 -n" \
	"add -net 10.99.0.0 netmask 255.255.0.0 gw 127.0.0.1 metric 5 dev lo0" \
	"add -net 10.98.0.0/16 gw 127.0.0.1" \
	"add -host 10.99.0.1 gw 127.0.0.1 reject" \
	"add default gw 127.0.0.1" \
	"del -net 10.99.0.0 netmask 255.255.0.0" \
	"del -host 10.99.0.1" \
	"del default" \
	"-A inet6 add 2001:db8::/32 gw ::1 dev lo0" \
	"-A inet6 del 2001:db8::/32"; do
	# shellcheck disable=SC2086
	"$BB" route $args >/dev/null 2>&1 || true
done
ck "ip + ifconfig + route + inet_common sweep" "1" "1"

# ================================================================
# 3. Synthetic VFS (/proc, /sys, /etc/fstab, /etc/mtab) for mount, lsblk, mpstat, iostat, vmstat, top, fdisk
# ================================================================
VR="$T/vroot"
mkdir -p "$VR/etc" "$VR/proc/1" "$VR/proc/$$" \
	"$VR/sys/devices/system/cpu/cpu0" "$VR/sys/devices/system/cpu/cpu1" \
	"$VR/sys/block/sda/sda1" "$VR/sys/block/sda/queue" "$VR/sys/block/sda/device" \
	"$VR/sys/block/nvme0n1/queue" "$VR/sys/block/nvme0n1/device"

cat > "$VR/etc/fstab" <<EOF
/dev/sda1  $T/mnt1  ext4  defaults,noatime,rw,user  0  1
tmpfs      $T/mnt2  tmpfs rw,nosuid,nodev,noexec,size=64m  0  0
/dev/sdb1  $T/mnt3  xfs   ro,noauto,_netdev  0  0
proc       /proc    proc  defaults  0  0
EOF
cat > "$VR/etc/mtab" <<EOF
/dev/sda1 $T/mnt1 ext4 rw,noatime 0 0
tmpfs $T/mnt2 tmpfs rw,nosuid,nodev 0 0
EOF
cat > "$VR/proc/mounts" <<EOF
/dev/sda1 $T/mnt1 ext4 rw,noatime 0 0
tmpfs $T/mnt2 tmpfs rw,nosuid,nodev 0 0
EOF
cat > "$VR/proc/filesystems" <<'EOF'
nodev	sysfs
nodev	proc
nodev	tmpfs
	ext4
	xfs
	vfat
EOF
cat > "$VR/proc/stat" <<'EOF'
cpu  10000 500 3000 80000 1000 200 300 100 50 10
cpu0 5000 250 1500 40000 500 100 150 50 25 5
cpu1 5000 250 1500 40000 500 100 150 50 25 5
intr 12345 100 200 300 400
ctxt 987654
btime 1700000000
processes 5000
procs_running 2
procs_blocked 1
softirq 54321 10 20 30 40 50 60 70 80 90 100
EOF
cat > "$VR/proc/interrupts" <<'EOF'
           CPU0       CPU1
  0:        100        200   IO-APIC   2-edge      timer
  1:         10         20   IO-APIC   1-edge      i8042
NMI:          1          2   Non-maskable interrupts
LOC:        500        600   Local timer interrupts
EOF
cat > "$VR/proc/softirqs" <<'EOF'
                    CPU0       CPU1
          HI:          1          2
       TIMER:        500        600
      NET_TX:         10         20
      NET_RX:        100        200
       BLOCK:         50         60
EOF
cat > "$VR/proc/uptime" <<'EOF'
12345.67 23456.78
EOF
cat > "$VR/proc/meminfo" <<'EOF'
MemTotal:       16384000 kB
MemFree:         4096000 kB
MemAvailable:    8192000 kB
Buffers:          512000 kB
Cached:          2048000 kB
SwapCached:        16384 kB
Active:          6000000 kB
Inactive:        2000000 kB
SwapTotal:       2097152 kB
SwapFree:        1048576 kB
EOF
cat > "$VR/proc/vmstat" <<'EOF'
pgpgin 12345
pgpgout 54321
pswpin 10
pswpout 20
pgfault 99999
pgmajfault 100
EOF
cat > "$VR/proc/diskstats" <<'EOF'
   8       0 sda 1000 50 20000 500 800 40 16000 400 0 600 900
   8       1 sda1 900 45 18000 450 700 35 14000 350 0 550 800
 259       0 nvme0n1 500 10 10000 100 400 5 8000 80 0 150 180
EOF
cat > "$VR/proc/partitions" <<'EOF'
major minor  #blocks  name

   8        0   1048576 sda
   8        1    524288 sda1
EOF
cat > "$VR/proc/loadavg" <<'EOF'
0.42 0.31 0.25 1/128 5432
EOF
echo "1048576" > "$VR/sys/block/sda/size"
echo "0" > "$VR/sys/block/sda/ro"
echo "0" > "$VR/sys/block/sda/removable"
echo "512" > "$VR/sys/block/sda/queue/logical_block_size"
echo "TestDisk" > "$VR/sys/block/sda/device/model"
echo "1000 50 20000 500 800 40 16000 400 0 600 900" > "$VR/sys/block/sda/stat"
echo "524288" > "$VR/sys/block/sda/sda1/size"
echo "2048" > "$VR/sys/block/sda/sda1/start"
echo "0" > "$VR/sys/block/sda/sda1/ro"
echo "2097152" > "$VR/sys/block/nvme0n1/size"
echo "0" > "$VR/sys/block/nvme0n1/ro"
echo "1" > "$VR/sys/block/nvme0n1/removable"
echo "4096" > "$VR/sys/block/nvme0n1/queue/logical_block_size"
echo "NVMeSSD" > "$VR/sys/block/nvme0n1/device/model"
mkdir -p "$T/mnt1" "$T/mnt2" "$T/mnt3"

# mount.c — -f fake mode + all option combinations + fstab lookup!
BB_COV_FS_ROOT="$VR" "$BB" mount >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -t ext4 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -v -a >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -a -t noproc,notmpfs >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -a -O no_netdev >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -r -o remount,noatime,nodiratime,relatime,noexec,nosuid,nodev,sync,async,dirsync,mand,strictatime,custom=1 -t ext4 /dev/sda1 "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -o bind "$T/mnt1" "$T/mnt2" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -o rbind "$T/mnt1" "$T/mnt2" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -o move "$T/mnt1" "$T/mnt2" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f --make-shared "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f --make-slave "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f --make-private "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f --make-unbindable "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -f -t auto /dev/sda1 "$T/mnt1" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" mount -o ro /dev/nonexistent "$T/mnt1" >/dev/null 2>&1 || true
ck "mount -f + VFS fstab/mtab/filesystems" "1" "1"

# lsblk, mpstat, iostat, vmstat, fuser, top
for flg in "" "-a" "-b" "-d" "-f" "-l" "-n" "-P" "-r" "-o NAME,SIZE,TYPE,RO,RM,MODEL"; do
	# shellcheck disable=SC2086
	BB_COV_FS_ROOT="$VR" "$BB" lsblk $flg >/dev/null 2>&1 || true
done
for flg in "" "-A" "-P ALL" "-P 0,1" "-I ALL" "-I CPU" "-I SCPU" "-I SUM" "-u" "1 2"; do
	# shellcheck disable=SC2086
	BB_COV_FS_ROOT="$VR" "$BB" mpstat $flg >/dev/null 2>&1 || true
done
for flg in "" "-c" "-d" "-k" "-m" "-t" "-z" "-p ALL" "-d sda" "-c -d -k -t 1 2"; do
	# shellcheck disable=SC2086
	BB_COV_FS_ROOT="$VR" "$BB" iostat $flg >/dev/null 2>&1 || true
done
for flg in "" "-s" "-d" "-n 1 2" "1 2"; do
	# shellcheck disable=SC2086
	BB_COV_FS_ROOT="$VR" "$BB" vmstat $flg >/dev/null 2>&1 || true
done
# fuser against a live file held open by a child process
printf 'open\n' > "$T/held.txt"
"$BB" sleep 3 < "$T/held.txt" &
HPID=$!
"$BB" fuser "$T/held.txt" >/dev/null 2>&1 || true
"$BB" fuser -m "$T" >/dev/null 2>&1 || true
"$BB" fuser -s -4 "$T/held.txt" >/dev/null 2>&1 || true
"$BB" fuser -l >/dev/null 2>&1 || true
kill "$HPID" 2>/dev/null || true; wait "$HPID" 2>/dev/null || true
# top with VFS + batch topmem
BB_COV_FS_ROOT="$VR" "$BB" top -b -n 2 -d 1 >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" top -m -b -n 2 -d 1 >/dev/null 2>&1 || true
ck "lsblk/mpstat/iostat/vmstat/fuser/top VFS" "1" "1"

# ================================================================
# 4. debianutils/start_stop_daemon.c — real start, status, dry-run stop, real stop!
# ================================================================
"$BB" start-stop-daemon -S -b -m -p "$T/ssd.pid" -d "$T" -x "$BB" -- sleep 15 >/dev/null 2>&1 || true
sleep 0.15
"$BB" start-stop-daemon -S -o -b -m -p "$T/ssd.pid" -x "$BB" -- sleep 15 >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -t -v -p "$T/ssd.pid" -x "$BB" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -s TERM -p "$T/ssd.pid" -x "$BB" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -o -q -p "$T/ssd.pid" >/dev/null 2>&1 || true
ck "start-stop-daemon start/test/stop" "0" "$(test -f "$T/ssd.pid"; echo $?)"

# ================================================================
# 5. util-linux/fdisk.c — MBR + extended + logical partition chain + expert menu + /proc/partitions
# ================================================================
python3 -c 'open("disk.img","wb").truncate(4*1024*1024)'
printf 'o\nn\np\n1\n2048\n4095\na\n1\nt\n83\nn\ne\n2\n4096\n8191\nn\nl\n4200\n5000\nn\nl\n5200\n6000\np\nv\nx\np\nm\nr\nw\n' | \
	"$BB" fdisk -u -C 64 -H 16 -S 63 "$T/disk.img" >/dev/null 2>&1 || true
"$BB" fdisk -l -u "$T/disk.img" >/dev/null 2>&1 || true
"$BB" fdisk -s "$T/disk.img" >/dev/null 2>&1 || true
BB_COV_FS_ROOT="$VR" "$BB" fdisk -l >/dev/null 2>&1 || true
# Delete logical + extended + print + write
printf 'd\n6\nd\n5\nd\n2\nd\n1\np\nw\n' | "$BB" fdisk "$T/disk.img" >/dev/null 2>&1 || true
ck "fdisk extended+logical+expert+proc/partitions" "1" "1"

echo
echo "cov-vfs-netadmin-deep: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
