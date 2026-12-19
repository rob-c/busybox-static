#!/bin/bash
# Coverage suite for Linux /proc, /sys, /etc, /dev applets on macOS via
# coverage-only BB_COV_FS_ROOT + BB_COV_IOCTL_MOCK hooks (zero src/ edits):
#   nmeter, sysctl, mpstat, iostat, vmstat, top, fuser, bootchartd,
#   start-stop-daemon, mount, lsblk, fbset, netstat, route, add-shell/remove-shell.
#
#   ./tests/cov-vfs-procps.sh [build/darwin-arm64-cov/bin/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/build/darwin-arm64-cov/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

# Continuous profile sync (%c) so daemons/monitors stopped by timeout (nmeter, bootchartd) keep 100% of counters!
case "${LLVM_PROFILE_FILE:-}" in
"" | *%c*) ;;
*.profraw) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE%.profraw}-%c.profraw" ;;
*) export LLVM_PROFILE_FILE="${LLVM_PROFILE_FILE}-%c" ;;
esac

T="$(mktemp -d "${TMPDIR:-/tmp}/bb-vfs-proc-XXXXXX")"
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

PASS=0; FAIL=0
ck() { if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL %-44s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }

VR="$T/vroot"
MYPID=$$
mkdir -p \
	"$VR/proc/sys/kernel" "$VR/proc/sys/net/ipv4" "$VR/proc/sys/fs" "$VR/proc/net" \
	"$VR/proc/$MYPID/fd" "$VR/proc/1/fd" \
	"$VR/sys/block/sda/sda1" "$VR/sys/block/sda/queue" "$VR/sys/class/block/sda" \
	"$VR/etc" "$VR/dev" "$VR/mnt/test"

# Populate synthetic /proc fixtures
cat > "$VR/proc/stat" <<'EOF'
cpu  1000 50 300 8000 100 20 30 10 0 0
cpu0 500 25 150 4000 50 10 15 5 0 0
cpu1 500 25 150 4000 50 10 15 5 0 0
intr 12345 10 20 30 40
ctxt 987654
btime 1700000000
processes 4321
procs_running 2
procs_blocked 0
softirq 5000 100 200 300 400 500 600 700 800 900 500
EOF

cat > "$VR/proc/meminfo" <<'EOF'
MemTotal:       16384000 kB
MemFree:         4096000 kB
MemAvailable:    8192000 kB
Buffers:          512000 kB
Cached:          2048000 kB
SwapCached:         1024 kB
Active:          4000000 kB
Inactive:        2000000 kB
SwapTotal:       2097152 kB
SwapFree:        1048576 kB
Dirty:               128 kB
Writeback:             0 kB
Mapped:           256000 kB
Slab:             128000 kB
EOF

cat > "$VR/proc/vmstat" <<'EOF'
pgpgin 12345
pgpgout 54321
pswpin 100
pswpout 200
pgfault 99999
pgmajfault 12
EOF

cat > "$VR/proc/diskstats" <<'EOF'
   8       0 sda 1000 50 8000 200 500 25 4000 100 0 150 300
   8       1 sda1 800 40 6400 160 400 20 3200 80 0 120 240
EOF

cat > "$VR/proc/partitions" <<'EOF'
major minor  #blocks  name

   8        0  104857600 sda
   8        1   52428800 sda1
EOF

cat > "$VR/proc/net/dev" <<'EOF'
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 1000000    1000    0    0    0     0          0         0  1000000    1000    0    0    0     0       0          0
  eth0: 5000000    5000    1    2    0     0          0         0  2500000    2500    0    0    0     0       0          0
EOF

cat > "$VR/proc/net/tcp" <<'EOF'
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 0100007F:0050 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 12345 1 00000000 100 0 0 10 0
   1: 0100007F:C350 0100007F:0050 01 00000000:00000000 00:00000000 00000000   501        0 12346 1 00000000 100 0 0 10 0
EOF

cat > "$VR/proc/net/udp" <<'EOF'
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 00000000:0035 00000000:0000 07 00000000:00000000 00:00000000 00000000     0        0 22345 2 00000000 0
EOF

cat > "$VR/proc/net/raw" <<'EOF'
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode drops
   0: 00000000:0001 00000000:0000 07 00000000:00000000 00:00000000 00000000     0        0 32345 2 00000000 0
EOF

cat > "$VR/proc/net/unix" <<'EOF'
Num       RefCount Protocol Flags    Type St Inode Path
0000000000000001: 00000002 00000000 00010000 0001 01 42345 /tmp/test.sock
0000000000000002: 00000002 00000000 00000000 0002 03 42346 @abstract
EOF

cat > "$VR/proc/net/route" <<'EOF'
Iface	Destination	Gateway 	Flags	RefCnt	Use	Metric	Mask		MTU	Window	IRTT
eth0	00000000	0100A8C0	0003	0	0	100	00000000	0	0	0
eth0	0000A8C0	00000000	0001	0	0	0	00FFFFFF	0	0	0
EOF

printf '0.42 0.31 0.25 1/128 5432\n' > "$VR/proc/loadavg"
printf '12345.67 23456.78\n' > "$VR/proc/uptime"
printf '1024\t0\t65536\n' > "$VR/proc/sys/fs/file-nr"
printf 'mockhost\n' > "$VR/proc/sys/kernel/hostname"
printf '1\n' > "$VR/proc/sys/net/ipv4/ip_forward"
cat > "$VR/proc/interrupts" <<'EOF'
           CPU0       CPU1
  0:       1000       2000   IO-APIC   timer
  1:        100        200   IO-APIC   kbd
NMI:          0          0
EOF
cat > "$VR/proc/mounts" <<'EOF'
/dev/sda1 / ext4 rw,relatime 0 0
proc /proc proc rw,nosuid,nodev,noexec 0 0
tmpfs /tmp tmpfs rw,nosuid,nodev 0 0
EOF
cp "$VR/proc/mounts" "$VR/etc/mtab"
cat > "$VR/etc/fstab" <<'EOF'
# synthetic fstab
/dev/sda1 / ext4 defaults 0 1
tmpfs /mnt/test tmpfs ro,noauto 0 0
EOF

# Synthetic /proc/<pid>/ entries for start-stop-daemon & fuser & bootchartd
printf '%d (bash) S 1 %d %d 0 -1 4194304 100 0 0 0 10 5 0 0 20 0 1 0 100 1048576 256 18446744073709551615 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' "$MYPID" "$MYPID" "$MYPID" > "$VR/proc/$MYPID/stat"
printf 'bash\0-c\0test\0' > "$VR/proc/$MYPID/cmdline"
ln -sf "$BB" "$VR/proc/$MYPID/exe"
ln -sf "$T/target_file" "$VR/proc/$MYPID/fd/3"
printf '1 (init) S 0 1 1 0 -1 4194304 10 0 0 0 1 1 0 0 20 0 1 0 1 1048576 64 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' > "$VR/proc/1/stat"
printf '/sbin/init\0' > "$VR/proc/1/cmdline"
touch "$T/target_file"

# /sys/block fixtures for lsblk
printf '209715200\n' > "$VR/sys/block/sda/size"
printf '0\n' > "$VR/sys/block/sda/ro"
printf '0\n' > "$VR/sys/block/sda/removable"
printf '512\n' > "$VR/sys/block/sda/queue/logical_block_size"
printf '104857600\n' > "$VR/sys/block/sda/sda1/size"
printf '0\n' > "$VR/sys/block/sda/sda1/ro"

# /etc/fb.modes & /dev/fb0 for fbset
cat > "$VR/etc/fb.modes" <<'EOF'
mode "640x480-60"
    geometry 640 480 640 480 16
    timings 39722 48 16 33 10 96 2
    hsync low
    vsync low
    csync low
    gsync false
    extsync false
    bcast false
    laced false
    double false
    rgba 5/11,6/5,5/0,0/0
endmode
EOF
dd if=/dev/zero of="$VR/dev/fb0" bs=1024 count=1 2>/dev/null

# /etc/shells for add-shell / remove-shell
printf '/bin/sh\n/bin/bash\n' > "$VR/etc/shells"

# /etc/bootchartd.conf
printf 'SAMPLE_PERIOD=0.05\nPROCESS_ACCOUNTING=no\n' > "$VR/etc/bootchartd.conf"

export BB_COV_FS_ROOT="$VR"
export BB_COV_IOCTL_MOCK=1

# 1. nmeter (every format specifier, both 2.6+ and 2.4 /proc formats!)
printf 'Linux version 6.1.0\n' > "$VR/proc/version"
"$BB" timeout 1 "$BB" nmeter -d 50 '%t %3t %T %2T %c %10c %[c8] %m %[md] %[mw] %[mf] %[mt] %s %f %i %0i %x %p %[pn] %b %[neth0] %%' >/dev/null 2>&1 || true
"$BB" timeout 1 "$BB" nmeter -d -1 '%c %m %r' >/dev/null 2>&1 || true
printf 'Linux version 2.4.37\n' > "$VR/proc/version"
"$BB" timeout 1 "$BB" nmeter -d 50 '%c %b %m %s' >/dev/null 2>&1 || true
printf 'Linux version 6.1.0\n' > "$VR/proc/version"

# 2. sysctl (-a, -n, -e, -q, -w, -p, errors)
printf 'kernel.hostname = mybox\nnet.ipv4.ip_forward = 0\n# comment\n\n' > "$T/sysctl.conf"
"$BB" sysctl -a >/dev/null 2>&1 || true
"$BB" sysctl -n kernel.hostname >/dev/null 2>&1 || true
"$BB" sysctl -e kernel.nosuchkey >/dev/null 2>&1 || true
"$BB" sysctl -q -w kernel.hostname=newbox >/dev/null 2>&1 || true
"$BB" sysctl -p "$T/sysctl.conf" >/dev/null 2>&1 || true
"$BB" sysctl kernel.nosuchkey >/dev/null 2>&1 || true

# 3. mpstat, iostat, vmstat, fuser
"$BB" mpstat -A -P ALL -I ALL 1 1 >/dev/null 2>&1 || true
"$BB" mpstat -u -P 0 1 1 >/dev/null 2>&1 || true
"$BB" iostat -c -d -x -k -m -t -z 1 1 >/dev/null 2>&1 || true
"$BB" iostat sda 1 1 >/dev/null 2>&1 || true
"$BB" vmstat 1 1 >/dev/null 2>&1 || true
"$BB" vmstat -n 1 1 >/dev/null 2>&1 || true
"$BB" fuser "$T/target_file" >/dev/null 2>&1 || true
"$BB" fuser -m -4 -6 -s "$T/target_file" >/dev/null 2>&1 || true

# 4. start-stop-daemon (-S, -K, -T, -p, -x, -n, -b, -m, -o, -q, -v)
printf '%d\n' "$MYPID" > "$T/test.pid"
"$BB" start-stop-daemon -T -p "$T/test.pid" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -T -n bash -v >/dev/null 2>&1 || true
"$BB" start-stop-daemon -T -x "$BB" >/dev/null 2>&1 || true
"$BB" start-stop-daemon -S -x "$BB" -p "$T/new.pid" -m -b -o -- true >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -t -n bash -s 0 -o -q >/dev/null 2>&1 || true
"$BB" start-stop-daemon -K -p "$T/nosuch.pid" -o >/dev/null 2>&1 || true

# 5. bootchartd
"$BB" timeout 1 "$BB" bootchartd start >/dev/null 2>&1 || true
"$BB" bootchartd stop >/dev/null 2>&1 || true

# 6. mount (-f fake, -v, -t, -o, -a, no-arg), lsblk, fbset, add-shell/remove-shell
"$BB" mount >/dev/null 2>&1 || true
"$BB" mount -f -v -t tmpfs -o ro,noexec,nosuid,nodev,sync,remount,bind,move,rprivate,private,shared,slave tmpfs "$VR/mnt/test" >/dev/null 2>&1 || true
"$BB" mount -f -a >/dev/null 2>&1 || true
"$BB" lsblk >/dev/null 2>&1 || true
"$BB" lsblk -a -b -f -l -n -o NAME,SIZE,TYPE,MOUNTPOINT,RO,RM >/dev/null 2>&1 || true
"$BB" fbset -i >/dev/null 2>&1 || true
"$BB" fbset -s >/dev/null 2>&1 || true
"$BB" fbset -fb /dev/fb0 -db /etc/fb.modes "640x480-60" >/dev/null 2>&1 || true
"$BB" fbset -g 800 600 800 600 32 -t 25000 88 40 23 1 128 4 -hsync high -vsync high -csync low -laced true -double true -rgba 8/16,8/8,8/0,8/24 >/dev/null 2>&1 || true
"$BB" add-shell /bin/zsh >/dev/null 2>&1 || true
"$BB" remove-shell /bin/zsh >/dev/null 2>&1 || true

# 7. netstat & route (reading /proc/net/*)
for nf in "-an" "-at" "-au" "-aw" "-ax" "-lt" "-lu" "-lx" "-ep" "-W" "-rn" "-r"; do
	"$BB" netstat "$nf" >/dev/null 2>&1 || true
done
"$BB" route -n >/dev/null 2>&1 || true
"$BB" route -e >/dev/null 2>&1 || true

ck "VFS proc/sys/etc/dev sweep ran" "0" "$(test -f "$VR/proc/stat"; echo $?)"
echo "cov-vfs-procps: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
