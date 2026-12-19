#!/bin/bash
# tests/tree-hw.sh - cross-platform tests for `tree --dev` and `tree --mounts`.
#
# Verifies on Darwin, Linux and FreeBSD:
#   - Hardware device tree (`--dev`, `--devices`, `--hw`): connected buses/devices,
#     storage devices, OS driver(s) (`drv=`), and device addresses (`addr=`).
#   - Mount tree (`--mounts`, `--mount`, `--mnt`): hierarchical VFS mount tree
#     with fstype, source, backing storage drivers, hardware addresses, usage & rw/ro.
#   - Tree ergonomics: `-L DEPTH`, `-J` / `-F json` JSON validity, `--noreport`, `-a`.
#
# Usage: ./tests/tree-hw.sh [path/to/busybox]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BB="${1:-$ROOT/dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0; FAIL=0; SIGNALS=0
ck() {
	if [[ "$2" == "$3" ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s want [%s] got [%s]\n' "$1" "$2" "$3"
	fi
}
ck_re() {
	if [[ "$3" =~ $2 ]]; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s no /%s/ in [%s]\n' "$1" "$2" "$(printf '%s' "$3" | head -4 | tr '\n' ' ')"
	fi
}
ck_no() {
	if [[ "$3" =~ $2 ]]; then
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s unexpected /%s/\n' "$1" "$2"
	else
		PASS=$((PASS+1))
	fi
}
ck_le() {
	if [ "${2:-0}" -le "${3:-0}" ] 2>/dev/null; then
		PASS=$((PASS+1))
	else
		FAIL=$((FAIL+1))
		printf 'FAIL %-46s want %s <= %s\n' "$1" "$2" "$3"
	fi
}
run() {
	timeout 20 "$BB" "$@" </dev/null 2>&1
	local r=$?
	case $r in
	132|133|134|135|136|138|139)
		SIGNALS=$((SIGNALS+1))
		printf 'CRASH rc=%d: %s\n' "$r" "$*"
		;;
	esac
	return $r
}
json_ok() {
	python3 -c 'import json,sys; d=json.load(sys.stdin); assert isinstance(d,list) and d; print("json ok")' 2>/dev/null
}

OS="$(uname -s)"
echo "=== tree-hw ($OS): $BB ==="

echo "== 1. Hardware & Storage Device Tree (tree --dev / --devices / --hw) =="
OUT="$(run tree --dev)"; RC=$?
ck "dev.rc"                        0 "$RC"
ck_re "dev.root_devices"           '^devices ' "$OUT"
ck_re "dev.has_storage"            'storage' "$OUT"
ck_re "dev.has_dev_node"           '/dev/' "$OUT"
ck_re "dev.has_driver"             'drv=' "$OUT"
ck_re "dev.has_address"            'addr=' "$OUT"
ck_re "dev.report_footer"          'nodes \(devices\)' "$OUT"

if [ "$OS" = "Linux" ]; then
	ck_re "dev.linux.bus"      'pci|usb|virtio|platform' "$OUT"
	ck_re "dev.linux.pci_addr" 'addr=.*(0000:|virtio:|bus[0-9])' "$OUT"
	ck_re "dev.linux.blk_dev"  'dev=[0-9]+:[0-9]+' "$OUT"
elif [ "$OS" = "FreeBSD" ]; then
	ck_re "dev.freebsd.geom"   'GEOM' "$OUT"
	ck_re "dev.freebsd.newbus" 'kernel devices' "$OUT"
	ck_re "dev.freebsd.bus"    'pci|virtio|uhub|nexus' "$OUT"
elif [ "$OS" = "Darwin" ]; then
	ck_re "dev.darwin.disk"    '/dev/disk[0-9]' "$OUT"
	ck_re "dev.darwin.ioreg"   'io-registry|IOKit' "$OUT"
fi

OUT_ALI1="$(run tree --devices -L 2)"; RC=$?
ck "dev.alias_devices.rc"          0 "$RC"
ck_re "dev.alias_devices.root"     '^devices ' "$OUT_ALI1"

OUT_ALI2="$(run tree --hw -L 2)"; RC=$?
ck "dev.alias_hw.rc"               0 "$RC"
ck_re "dev.alias_hw.root"          '^devices ' "$OUT_ALI2"

OUT_NR="$(run tree --dev -L 2 --noreport)"
ck_no "dev.noreport"               'nodes \(devices\)' "$OUT_NR"

OUT_J="$(run tree --dev -J)"; RC=$?
ck "dev.json.rc"                   0 "$RC"
ck "dev.json.valid"                'json ok' "$(printf '%s' "$OUT_J" | json_ok)"
ck_re "dev.json.mode_devices"      '"mode":"devices"' "$OUT_J"
ck_re "dev.json.has_drv"           'drv=' "$OUT_J"

OUT_A="$(run tree --dev -a -L 3)"; RC=$?
ck "dev.all.rc"                    0 "$RC"

L1="$(run tree --dev -L 1 | wc -l | tr -d ' ')"
L3="$(run tree --dev -L 3 | wc -l | tr -d ' ')"
ck_le "dev.depth_L1_le_L3"         "$L1" "$L3"

echo "== 2. Mount Tree (tree --mounts / --mount / --mnt) =="
OUT="$(run tree --mounts)"; RC=$?
ck "mounts.rc"                     0 "$RC"
ck_re "mounts.root_slash"          '^/ ' "$OUT"
ck_re "mounts.has_src"             'src=' "$OUT"
ck_re "mounts.has_rw_or_ro"        '(rw|ro)\]' "$OUT"
ck_re "mounts.has_driver"          'drv=' "$OUT"
ck_re "mounts.has_address"         'addr=' "$OUT"
ck_re "mounts.has_usage_pct"       '[0-9]+%' "$OUT"
ck_re "mounts.has_nested_child"    '(├──|└──|\|--|`--)' "$OUT"
ck_re "mounts.report_footer"       'nodes \(mounts\)' "$OUT"

if [ "$OS" = "Linux" ]; then
	ck_re "mounts.linux.proc"  '/proc' "$OUT"
	ck_re "mounts.linux.dev"   '/dev' "$OUT"
	ck_re "mounts.linux.sys"   '/sys' "$OUT"
elif [ "$OS" = "FreeBSD" ]; then
	ck_re "mounts.freebsd.ufs" 'ufs|zfs|tmpfs' "$OUT"
	ck_re "mounts.freebsd.dev" '/dev' "$OUT"
	ck_re "mounts.freebsd.disk" 'disk=/dev/' "$OUT"
elif [ "$OS" = "Darwin" ]; then
	ck_re "mounts.darwin.apfs" 'apfs' "$OUT"
	ck_re "mounts.darwin.dev"  '/dev' "$OUT"
fi

OUT_M1="$(run tree --mount -L 2)"; RC=$?
ck "mounts.alias_mount.rc"         0 "$RC"
ck_re "mounts.alias_mount.root"    '^/ ' "$OUT_M1"

OUT_M2="$(run tree --mnt -L 2)"; RC=$?
ck "mounts.alias_mnt.rc"           0 "$RC"
ck_re "mounts.alias_mnt.root"      '^/ ' "$OUT_M2"

OUT_MNR="$(run tree --mounts --noreport)"
ck_no "mounts.noreport"            'nodes \(mounts\)' "$OUT_MNR"

OUT_MJ="$(run tree --mounts -J)"; RC=$?
ck "mounts.json.rc"                0 "$RC"
ck "mounts.json.valid"             'json ok' "$(printf '%s' "$OUT_MJ" | json_ok)"
ck_re "mounts.json.mode_mounts"    '"mode":"mounts"' "$OUT_MJ"
ck_re "mounts.json.has_drv"        'drv=' "$OUT_MJ"

ML1="$(run tree --mounts -L 1 | wc -l | tr -d ' ')"
ML4="$(run tree --mounts -L 4 | wc -l | tr -d ' ')"
ck_le "mounts.depth_L1_le_L4"      "$ML1" "$ML4"

echo
echo "tree-hw ($OS): $PASS passed, $FAIL failed, $SIGNALS signal deaths"
[[ "$FAIL" -eq 0 && "$SIGNALS" -eq 0 ]]
