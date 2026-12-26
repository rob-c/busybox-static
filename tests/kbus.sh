#!/bin/bash
# End-to-end test suite for cross-platform kernel & bus CLIs and Lua bindings
# (bus, serial, kevent, ipc, tun, sysctl, sniff -k/-X, bb.buf, bb.ev, bb.bus,
#  bb.sys, bb.events, bb.fswatch, bb.raw, bb.asn1_decode, bb.proto_decode,
#  bb.proc_list, PCAP-NG/NDJSON tap & replay, Darwin zero-framework check).
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $*" >&2; FAIL=$((FAIL + 1)); }
check() {
	local desc="$1"; shift
	if "$@"; then ok; else fail "$desc"; fi
}

echo "=== Testing $BB ==="

# 1. Darwin zero-framework link invariant
if [[ "$(uname -s)" == "Darwin" ]]; then
	if otool -L "$BB" | grep -iqE 'CoreFoundation|IOKit|SystemConfiguration|Apple80211'; then
		fail "Darwin binary linked Apple framework!"
	else
		ok
	fi
fi

# 2. CLI: bus caps (text + JSON)
check "bus caps text" bash -c "\"$BB\" bus caps | grep -q 'serial'"
check "bus caps json" bash -c "\"$BB\" bus caps -J | \"$BB\" jq -e '.caps | length >= 15' >/dev/null"

# 3. CLI: bus list (all + specific schemes)
check "bus list mock" bash -c "\"$BB\" bus list mock -J | \"$BB\" jq -e '.devices | length >= 2' >/dev/null"
check "bus list serial" bash -c "\"$BB\" bus list serial -J | \"$BB\" jq -e '.schema == 1' >/dev/null"
check "bus list usb" bash -c "\"$BB\" bus list usb -J | \"$BB\" jq -e '.schema == 1' >/dev/null"
check "bus list hid" bash -c "\"$BB\" bus list hid -J | \"$BB\" jq -e '.schema == 1' >/dev/null"
check "bus list l2" bash -c "\"$BB\" bus list l2 -J | \"$BB\" jq -e '.devices | length >= 1' >/dev/null"
check "serial list" bash -c "\"$BB\" serial list -J | \"$BB\" jq -e '.ports | type == \"array\"' >/dev/null"

# 4. CLI: bus xfer + PCAP-NG tap + NDJSON tap + replay
check "bus xfer loop" bash -c "\"$BB\" bus xfer 'loop://t1?xor=0x55' -x deadbeef -J | \"$BB\" jq -e '.hex == \"8bf8ebba\"' >/dev/null"
check "bus xfer pcapng tap" bash -c "\"$BB\" bus xfer 'loop://t2' -x cafebabe --tap \"$TMP/cap.pcapng\" -J | \"$BB\" jq -e '.hex == \"cafebabe\"' >/dev/null"
check "bus replay pcapng" bash -c "\"$BB\" bus replay \"$TMP/cap.pcapng\" -J | grep -q 'cafebabe'"
check "bus xfer ndjson tap" bash -c "\"$BB\" bus xfer 'mock://t3?reply=01020304' -x aabb --tap \"$TMP/cap.ndjson\" -J | \"$BB\" jq -e '.hex == \"01020304\"' >/dev/null"
check "bus send file" bash -c "printf 'file-bus' > \"$TMP/in.bin\" && \"$BB\" bus send 'loop://f1' --file \"$TMP/in.bin\" -J | \"$BB\" jq -e '.sent == 8' >/dev/null"
check "bus send stdin" bash -c "printf 'pipe-bus' | \"$BB\" bus send 'loop://f2' -J | \"$BB\" jq -e '.sent == 8' >/dev/null"
check "kevent dev open+timeout" bash -c "\"$BB\" kevent --only dev -t 50 -J >/dev/null"

# 5. CLI: cross-platform sysctl
check "sysctl -a" bash -c "\"$BB\" sysctl -a | grep -q 'hw.ncpu'"
check "sysctl -n hw.ncpu" bash -c "test \"\$(\"$BB\" sysctl -n hw.ncpu)\" -ge 1"

# 6. CLI: ipc shm-set / shm-get
check "ipc shm roundtrip" bash -c "\"$BB\" ipc shm-set \"$TMP/shm_test\" 'hello-shm' >/dev/null && test \"\$(\"$BB\" ipc shm-get \"$TMP/shm_test\" 9)\" = 'hello-shm'"

# 7. CLI: kevent FS watch
check "kevent fs watch" bash -c "
	touch \"$TMP/watchfile\"
	(sleep 0.15; echo hi >> \"$TMP/watchfile\") &
	\"$BB\" kevent --only fs --path \"$TMP/watchfile\" -c 1 -t 2000 -J | \"$BB\" jq -e '.source == \"fs\"' >/dev/null
	wait
"

# 8. Lua: comprehensive bb.buf, bb.caps, bb.bus, bb.ev, bb.can, bb.l2, bb.net,
#         bb.ipc, bb.shm, bb.sys, bb.fswatch, bb.raw, bb.asn1_decode,
#         bb.proto_decode, bb.proc_list
cat > "$TMP/test_kbus.lua" <<'EOF'
local function assert_eq(a, b, msg)
	if a ~= b then error((msg or "mismatch") .. ": got " .. tostring(a) .. " expected " .. tostring(b)) end
end

-- 1. bb.buf: endianness, bits, crc8/16/32, cobs, slip, slice, hexdump
local b = bb.buf.new(16)
b:u8(0, 0xAB)
b:u16le(1, 0x1234)
b:u16be(3, 0x5678)
b:u32le(5, 0x11223344)
b:u32be(9, 0xAABBCCDD)
assert_eq(b:u8(0), 0xAB, "u8")
assert_eq(b:u16le(1), 0x1234, "u16le")
assert_eq(b:u16be(3), 0x5678, "u16be")
assert_eq(b:u32le(5), 0x11223344, "u32le")
assert_eq(b:u32be(9), 0xAABBCCDD, "u32be")
local bf = bb.buf.new(16)
bf:i8(0, -42):i16le(1, -1234):i32le(3, -100000):f32le(7, 1.5)
assert_eq(bf:i8(0), -42, "i8")
assert_eq(bf:i16le(1), -1234, "i16le")
assert_eq(bf:i32le(3), -100000, "i32le")
assert(math.abs(bf:f32le(7) - 1.5) < 1e-5, "f32le")
local b64 = bb.buf.new(8):u64be(0, 0x0102030405060708)
assert_eq(b64:hex(), "0102030405060708", "u64be")
assert_eq(b:bits(0, 4), 0xB, "bits")
assert_eq(b:slice(0, 3):hex(), "ab3412", "slice hex")

local check_vec = bb.buf.new("123456789")
assert_eq(check_vec:crc32(), 0xCBF43926, "crc32")
assert_eq(check_vec:crc16("ccitt"), 0x29B1, "crc16 ccitt")
assert_eq(check_vec:crc16("modbus"), 0x4B37, "crc16 modbus")
assert_eq(check_vec:crc8(0x07, 0x00), 0xF4, "crc8")

local raw = bb.buf.from_hex("00110022c0db3300")
assert_eq(raw:cobs_enc():cobs_dec():hex(), raw:hex(), "cobs roundtrip")
assert_eq(raw:slip_enc():slip_dec():hex(), raw:hex(), "slip roundtrip")
assert(#raw:hexdump() > 10, "hexdump non-empty")

-- 2. bb.caps
local caps = bb.caps()
assert(caps.serial.available, "serial cap")
assert(caps.l2.available, "l2 cap")
assert(caps.ev.available, "ev cap")
assert(caps.sys.available, "sys cap")
assert(caps.net.available, "net cap")

-- 3. bb.bus + tap + replay + bb.ev multiplexer
local tmpdir = arg[1]
local m = bb.bus.open("loop://lua1")
assert(m, "open loop")
assert(m:tap(tmpdir .. "/lua.pcapng", "pcapng"))
local ev = bb.ev.new()
assert(ev, "ev.new")
assert(ev:add(m, "r"))
assert_eq(m:send(bb.buf.from_hex("deadbeef")), 4, "loop send")
local ready = ev:wait(500)
assert(#ready >= 1 and ready[1].readable, "ev wait readable")
local rx = m:recv(64, 500)
assert_eq(bb.hex_encode(rx), "deadbeef", "loop recv")
ev:del(m)
ev:close()
m:close()

local recs = bb.bus.replay(tmpdir .. "/lua.pcapng")
assert_eq(#recs, 2, "pcapng tx+rx records")
assert_eq(recs[1].dir, "tx", "rec1 tx")
assert_eq(recs[2].dir, "rx", "rec2 rx")
assert_eq(bb.hex_encode(recs[2].data), "deadbeef", "rec2 payload")

-- 4. bb.can pack/unpack & bb.l2.compile_bpf
local cf = bb.can.pack(0x123, "\x01\x02\x03\x04", 0)
local cu = bb.can.unpack(cf)
assert_eq(cu.id, 0x123, "can id")
assert_eq(cu.dlc, 4, "can dlc")
assert_eq(bb.hex_encode(cu.data), "01020304", "can data")

local prog = bb.l2.compile_bpf("port 443")
assert(#prog >= 6, "bpf compile port 443")
assert(#bb.l2.compile_bpf("arp") == 4, "bpf compile arp")

-- 5. bb.net Unix socket + bb.ipc + bb.shm (gracefully handles no-network sandbox EPERM on connect)
local upath = "/tmp/bb_kbus_u_" .. tostring(bb.sys.info().pid) .. ".sock"
local usrv = bb.net.unix(upath .. "?listen=1")
assert(usrv, "unix listen")
local ucli, uerr = bb.net.unix(upath)
if ucli then
	assert(usrv:ctl("accept"), "unix accept")
	assert_eq(ucli:send("ping-unix"), 9, "unix send")
	assert_eq(usrv:recv(64, 1000), "ping-unix", "unix recv")
	ucli:close()
else
	assert(uerr and uerr:find("Operation not permitted"), "unexpected unix err: " .. tostring(uerr))
end
usrv:close()
os.remove(upath)

local ipath = "/tmp/bb_kbus_i_" .. tostring(bb.sys.info().pid) .. ".sock"
local isrv = bb.ipc.open(ipath .. "?listen=1")
assert(isrv, "ipc listen")
local icli, ierr = bb.ipc.open(ipath)
if icli then
	assert(isrv:ctl("accept"), "ipc accept")
	assert_eq(icli:send("hello-ipc"), 9, "ipc send")
	assert_eq(isrv:recv(64, 1000), "hello-ipc", "ipc recv")
	icli:close()
else
	assert(ierr and ierr:find("Operation not permitted"), "unexpected ipc err: " .. tostring(ierr))
end
isrv:close()
os.remove(ipath)

local srv = bb.net.tcp("127.0.0.1:0?listen=1")
if srv then
	local port = srv:ctl("local_port")
	local cli = bb.net.tcp("127.0.0.1:" .. port)
	if cli then
		assert(srv:ctl("accept"), "tcp accept")
		assert_eq(cli:send("ping-tcp"), 8, "tcp send")
		assert_eq(srv:recv(64, 1000), "ping-tcp", "tcp recv")
		cli:close()
	end
	srv:close()
end

local shm = bb.shm.open(tmpdir .. "/lua_shm?size=128")
assert(shm, "shm open")
assert_eq(shm:send("shm-payload"), 11, "shm write")
assert_eq(shm:recv(11), "shm-payload", "shm read")
shm:close()

-- 6. bb.sys
local info = bb.sys.info()
assert(info.ncpu >= 1 and info.pid > 0, "sys.info")
assert(tonumber(bb.sys.get("hw.ncpu")) >= 1, "sys.get hw.ncpu")
assert(tonumber(bb.sys.get("vm.pagesize")) >= 4096, "sys.get vm.pagesize")
local all_sys = bb.sys.list()
assert(all_sys["hw.ncpu"], "sys.list")
local t0 = bb.sys.now_us()
bb.sys.sleep_ms(10)
assert(bb.sys.now_us() > t0, "now_us monotonic")

-- 7. bb.raw mmap read/write + raw fd read/write + bb.net.resolve
local ips = bb.net.resolve("127.0.0.1")
assert(ips and ips[1] == "127.0.0.1", "net.resolve")
local mpath = tmpdir .. "/mmap_test.bin"
bb.writefile(mpath, "0123456789abcdef")
assert_eq(bb.raw.mmap_read(mpath, 4, 4), "4567", "mmap_read")
assert_eq(bb.raw.mmap_write(mpath, 4, "WXYZ"), 4, "mmap_write")
assert_eq(bb.raw.mmap_read(mpath, 0, 10), "0123WXYZ89", "mmap_read after write")
local rfd = bb.raw.open_fd(mpath, "rw")
assert(rfd >= 0, "open_fd")
assert_eq(bb.raw.read_fd(rfd, 4), "0123", "read_fd")
assert_eq(bb.raw.write_fd(rfd, "99"), 2, "write_fd")
assert(bb.raw.close_fd(rfd), "close_fd")

-- 8. bb.asn1_decode & bb.proto_decode & bb.proc_list
local der = bb.hex_decode("300802012a0403616263") -- SEQUENCE { INTEGER 42, OCTET STRING "abc" }
local asn = bb.asn1_decode(der)
assert_eq(asn.tag, 0x30, "asn1 seq")
assert_eq(#asn.children, 2, "asn1 children")
assert_eq(asn.children[2].value, "abc", "asn1 octet string")

local pb = bb.hex_decode("089601120568656c6c6f") -- field 1=150, field 2="hello"
local dec = bb.proto_decode(pb)
assert_eq(dec[1].field, 1, "pb f1")
assert_eq(dec[1].value, 150, "pb f1 val")
assert_eq(dec[2].field, 2, "pb f2")
assert_eq(dec[2].value, "hello", "pb f2 val")

local procs = bb.proc_list(64)
assert(#procs >= 1, "proc_list")

print("LUA_KBUS_OK")
EOF

check "lua kbus full suite" bash -c "\"$BB\" lua \"$TMP/test_kbus.lua\" \"$TMP\" | grep -q 'LUA_KBUS_OK'"

echo "=== Results: PASS=$PASS FAIL=$FAIL ==="
test "$FAIL" -eq 0
