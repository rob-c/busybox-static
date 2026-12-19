#!/bin/sh
# Cross-platform test suite for:
#   - `tree --proc` / `--procfs` / `--fds` / `--lsof` / `--open-files` + `--deleted`
#   - Live open file detection, unlinked/deleted open file detection (with size),
#     and running DELETED EXECUTABLE detection highlighted in bold RGB red!
#   - Full 24-bit RGB truecolor in all tree modes (fs, --net, --dev, --mounts, --ports, --proc)
#   - Rainbow RGB coloring for MAC addresses and IPv6 addresses
#   - `ls`-equivalent coloring across filesystem `tree` & `ls`
#   - Global BusyBox `--color[=...]` / `--no-color` and `BB_COLOR` / `NO_COLOR` env vars

BB="${1:-./build/darwin-arm64/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PASS=0
FAIL=0
TMP="$(mktemp -d /tmp/tree-proc-color-XXXXXX)"
PIDS=""
cleanup() {
	for p in $PIDS; do
		kill -9 "$p" 2>/dev/null || true
	done
	rm -rf "$TMP"
}
trap cleanup EXIT

check() {
	name="$1"; shift
	if eval "$@"; then
		PASS=$((PASS + 1))
		printf "  PASS  %s\n" "$name"
	else
		FAIL=$((FAIL + 1))
		printf "  FAIL  %s\n" "$name"
	fi
}

echo "=== tree --proc & global RGB/rainbow color suite ($BB) ==="

# 1. Help & flag discovery
HELP="$("$BB" tree --help 2>&1)"
check "tree --help lists --proc & --deleted"  'echo "$HELP" | grep -q "\-\-proc" && echo "$HELP" | grep -q "\-\-deleted"'
check "tree --help lists --color & BB_COLOR"  'echo "$HELP" | grep -q "\-\-color" && echo "$HELP" | grep -q "BB_COLOR"'

# 2. Filesystem tree `ls`-equivalent 24-bit RGB coloring + global controls
FS="$TMP/fs"
mkdir -p "$FS/subdir"
printf '#!/bin/sh\necho hi\n' > "$FS/run.sh"
chmod 755 "$FS/run.sh"
echo "archive" > "$FS/pkg.tar.gz"
echo "int main(){}" > "$FS/main.c"
ln -s "$FS/main.c" "$FS/good_link"
ln -s "$FS/does_not_exist" "$FS/broken_link"

# Default piped (auto -> no ANSI)
FS_PLAIN="$("$BB" tree "$FS")"
check "default piped tree emits no ANSI escapes" '! printf "%s" "$FS_PLAIN" | grep -q "$(printf "\033")"'

# Forced RGB via tree --color=rgb
FS_RGB="$("$BB" tree --color=rgb "$FS")"
check "tree --color=rgb emits 24-bit RGB dir blue"     'printf "%s" "$FS_RGB" | grep -q "38;2;88;166;255m"'
check "tree --color=rgb emits 24-bit RGB exec green"   'printf "%s" "$FS_RGB" | grep -q "38;2;86;211;100m"'
check "tree --color=rgb emits 24-bit RGB archive red"  'printf "%s" "$FS_RGB" | grep -q "38;2;255;123;114m"'
check "tree --color=rgb emits 24-bit RGB broken link red" 'printf "%s" "$FS_RGB" | grep -q "1;38;2;255;75;75m"'
check "tree --color=rgb emits 24-bit RGB symlink cyan" 'printf "%s" "$FS_RGB" | grep -q "38;2;86;212;221m"'

# Global busybox --color=rgb and --no-color before applet name
GB_RGB="$("$BB" --color=rgb tree "$FS")"
check "global busybox --color=rgb tree emits RGB"      'printf "%s" "$GB_RGB" | grep -q "38;2;88;166;255m"'
GB_OFF="$(BB_COLOR=always "$BB" --no-color tree "$FS")"
check "global busybox --no-color overrides BB_COLOR"   '! printf "%s" "$GB_OFF" | grep -q "$(printf "\033")"'

# Env vars: BB_COLOR=rgb, BB_COLOR=16, BB_COLOR=never, NO_COLOR=1
ENV_RGB="$(BB_COLOR=rgb "$BB" tree "$FS")"
check "BB_COLOR=rgb env forces 24-bit RGB"             'printf "%s" "$ENV_RGB" | grep -q "38;2;88;166;255m"'
ENV_16="$(BB_COLOR=16 "$BB" tree "$FS")"
check "BB_COLOR=16 env emits 16-color without 38;2"    'printf "%s" "$ENV_16" | grep -q "$(printf "\033")\[1;34m" && ! printf "%s" "$ENV_16" | grep -q "38;2;"'
ENV_OFF="$(BB_COLOR=never "$BB" tree "$FS")"
check "BB_COLOR=never disables color"                  '! printf "%s" "$ENV_OFF" | grep -q "$(printf "\033")"'
ENV_NC="$(NO_COLOR=1 "$BB" tree "$FS")"
check "NO_COLOR=1 disables color"                      '! printf "%s" "$ENV_NC" | grep -q "$(printf "\033")"'

# Global busybox --color=rgb ls integration
LS_RGB="$("$BB" --color=rgb ls "$FS")"
check "global busybox --color=rgb ls emits RGB"        'printf "%s" "$LS_RGB" | grep -q "38;2;88;166;255m"'
LS_OFF="$(BB_COLOR=never "$BB" ls "$FS")"
check "BB_COLOR=never ls emits plain output"           '! printf "%s" "$LS_OFF" | grep -q "$(printf "\033")"'

# 3. Rainbow MAC & IPv6 coloring in `tree --net` (and RGB across --mounts / --dev)
NET_RGB="$("$BB" tree --color=rgb --net)"
check "tree --net --color=rgb emits RGB escapes"       'printf "%s" "$NET_RGB" | grep -q "38;2;"'
# Verify rainbow IPv6 / MAC coloring (at least 2 distinct rainbow stops if IPv6/MAC present)
if "$BB" tree --color=never --net | grep -qE '[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}|::'; then
	check "tree --net renders rainbow MAC/IPv6 octets" 'printf "%s" "$NET_RGB" | grep -q "38;2;255;107;107m"'
fi
MNT_RGB="$("$BB" tree --color=rgb --mounts -L 2)"
check "tree --mounts --color=rgb emits RGB escapes"    'printf "%s" "$MNT_RGB" | grep -q "38;2;"'

# 4. `tree --proc`: live open file + unlinked/deleted open file (with pinned size!)
: > "$TMP/held_regular_file.log"
: > "$TMP/deleted_open_file.dat"
python3 -c "
import os, time
f1 = open('$TMP/held_regular_file.log', 'r+b')
f1.write(b'hello open file\n'); f1.flush()
f2 = open('$TMP/deleted_open_file.dat', 'r+b')
f2.write(b'D' * 65536); f2.flush()
os.unlink('$TMP/deleted_open_file.dat')
time.sleep(15)
" &
P_FILE=$!
PIDS="$PIDS $P_FILE"
sleep 0.35

PROC_PLAIN="$("$BB" tree --proc "$P_FILE")"
check "tree --proc lists live held open filename"      'echo "$PROC_PLAIN" | grep -q "held_regular_file.log"'
check "tree --proc detects unlinked deleted open file" 'echo "$PROC_PLAIN" | grep -q "\[DELETED"'

PROC_RGB="$("$BB" tree --color=rgb --proc "$P_FILE")"
check "tree --proc --color=rgb highlights deleted file in bold RGB red" 'printf "%s" "$PROC_RGB" | grep -q "1;38;2;255;"'

PROC_JSON="$("$BB" tree -J --proc "$P_FILE")"
check "tree -J --proc emits valid JSON with deleted marker" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); s=json.dumps(d); assert \"held_regular_file.log\" in s and \"DELETED\" in s" "$PROC_JSON"'

# 5. Running DELETED EXECUTABLE detection -> ATTENTION: DELETED EXE in bold RGB red!
mkdir -p "$TMP/ephemeral_dir"
DEL_BIN="$TMP/ephemeral_dir/busybox"
cp "$BB" "$DEL_BIN"
chmod 755 "$DEL_BIN"
"$DEL_BIN" sleep 15 &
P_DEL=$!
PIDS="$PIDS $P_DEL"
sleep 0.25
rm -f "$DEL_BIN"
sleep 0.15

DEL_PLAIN="$("$BB" tree --proc --deleted "$P_DEL")"
check "tree --proc --deleted detects running deleted executable" 'echo "$DEL_PLAIN" | grep -q "ATTENTION: DELETED EXE"'

DEL_RGB="$("$BB" tree --color=rgb --proc --deleted "$P_DEL")"
check "tree --proc highlights deleted exe with red attention RGB" 'printf "%s" "$DEL_RGB" | grep -q "1;38;2;255;75;75m" && printf "%s" "$DEL_RGB" | grep -q "ATTENTION: DELETED EXE"'

# 6. Verify --fds / --lsof / --procfs aliases work
LSOF_OUT="$("$BB" tree --lsof "$P_FILE")"
check "tree --lsof alias works identically to --proc"  'echo "$LSOF_OUT" | grep -q "held_regular_file.log"'

# 7. Rainbow IPv6 socket coloring via live IPv6 loopback listener (if IPv6 available)
python3 -c "
import socket, time
try:
    s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(('::1', 0))
    s.listen(1)
    time.sleep(10)
except Exception:
    time.sleep(10)
" &
P_V6=$!
PIDS="$PIDS $P_V6"
sleep 0.25
V6_OUT="$("$BB" tree --color=rgb --proc "$P_V6")"
if "$BB" tree --color=never --proc "$P_V6" | grep -q "::1"; then
	check "tree --proc renders rainbow RGB on IPv6 socket" 'printf "%s" "$V6_OUT" | grep -q "38;2;255;107;107m"'
fi

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
