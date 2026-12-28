#!/bin/bash
# tests/lua-helpers.sh - the bb.* additions that make Lua the analysis language
#
#   bash tests/lua-helpers.sh [path/to/busybox]
#
# No network: bb.http is exercised against a local busybox httpd.
set -u

BB="${1:-./build/darwin-arm64/busybox}"
case "$BB" in /*) ;; *) BB="$PWD/$BB" ;; esac
[ -x "$BB" ] || { echo "not executable: $BB" >&2; exit 1; }
"$BB" --list | tr ' ' '\n' | grep -qx lua || { echo "lua not in this build" >&2; exit 2; }

T="$(mktemp -d "${TMPDIR:-/tmp}/luah.XXXXXX")" || exit 1
trap 'rm -rf "$T"; [ -n "${HTTPD_PID:-}" ] && kill "$HTTPD_PID" 2>/dev/null' EXIT

pass=0 fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL %-52s want [%s] got [%s]\n' "$1" "$2" "$3"; fi; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }

# ---- csv -------------------------------------------------------------------
out="$("$BB" lua -e 'local r=bb.csv_parse("a,b\n1,\"two,three\"\n2,x\n"); print(#r.."|"..r[1][1].."|"..r[2][2].."|"..r[3][1])')"
ck "csv_parse: row count"      "3|a|two,three|2" "$out"
out="$("$BB" lua -e 'local r=bb.csv_parse("h1;h2\n1;2\n", ";"); print(r[1][2].."|"..r[2][2])')"
ck "csv_parse: custom separator" "h2|2" "$out"
out="$("$BB" lua -e 'print(bb.csv_encode({{"a","b"},{"1","two,three"}}))')"
ck "csv_encode: quotes a comma"  yes "$(has "$out" '"two,three"')"
out="$("$BB" lua -e 'local rows=bb.csv_parse(bb.csv_encode({{"x","y z"},{"1","2"}})); print(#rows.."|"..rows[1][2].."|"..rows[2][2])')"
ck "csv round-trips"            "2|y z|2" "$out"

# ---- mktemp / getenv / now_ms ----------------------------------------------
out="$("$BB" lua -e 'local p=bb.mktemp(); print(p, type(p))')"
ck "mktemp returns a path"      yes "$(has "$out" 'string')"
ck "mktemp creates the file"    yes "$("$BB" lua -e 'local p=bb.mktemp(); local f=io.open(p); if f then f:close(); print("yes") else print("no") end')"
out="$("$BB" lua -e 'print(bb.getenv("HOME"))')"
ck "getenv reads HOME"          yes "$([ -n "$out" ] && echo yes || echo no)"
ck "getenv default when unset"  fallback "$("$BB" lua -e 'print(bb.getenv("NO_SUCH_VAR_XYZ", "fallback"))')"
out="$("$BB" lua -e 'local a=bb.now_ms(); local b=bb.now_ms(); print(type(a), b>=a)')"
ck "now_ms is monotonic"        yes "$(has "$out" 'true')"

# ---- http against a local httpd --------------------------------------------
WWW="$(mktemp -d /tmp/luahwww.XXXXXX)" || exit 1
trap 'rm -rf "$T" "$WWW"; [ -n "${HTTPD_PID:-}" ] && kill "$HTTPD_PID" 2>/dev/null' EXIT
printf 'hello from lua\n' > "$WWW/index.html"
# -f keeps it in the foreground; the shell backgrounds it.  Daemon mode (-d)
# does not survive this harness, which was the reason the first run failed.
PORT=""
for cand in 18211 18212 18213 18214 18215 18216; do
	if ! "$BB" waitfor -T 1 -t 127.0.0.1:$cand >/dev/null 2>&1; then
		PORT=$cand
		break
	fi
done
[ -n "$PORT" ] || { echo "no free port for httpd" >&2; exit 1; }
"$BB" httpd -f -p "$PORT" -h "$WWW" >/dev/null 2>&1 &
HTTPD_PID=$!
"$BB" waitfor -T 5 -t 127.0.0.1:$PORT >/dev/null 2>&1 || true
# httpd binds before it chdir's to -h, so a request in that window sees the cwd
# and 404s; retry until the server answers with its document
for _try in 1 2 3 4 5 6 7 8; do
	probe="$("$BB" lua -e "local r=bb.http('http://127.0.0.1:$PORT/', {timeout_ms=1000}); print(r.status or 0)" 2>/dev/null)"
	[ "$probe" = 200 ] && break
	"$BB" usleep 150000 2>/dev/null || sleep 1
done
out="$("$BB" lua -e "local r=bb.http('http://127.0.0.1:$PORT/', {timeout_ms=3000}); print(r.status..'|'..(r.body or ''):gsub('%s+$',''))")"
ck "http: status 200"           "200|hello from lua" "$out"
out="$("$BB" lua -e 'local r=bb.http("http://127.0.0.1:9/", {timeout_ms=800}); print(r.status, r.error ~= nil)')"
ck "http: dead port is an error value, not a raise" yes "$(has "$out" 'true')"
ck "http: no error field on success" nil "$("$BB" lua -e "local r=bb.http('http://127.0.0.1:$PORT/', {timeout_ms=3000}); print(r.error)")"

# ---- bb.run: the bash-replacement primitive --------------------------------
out="$("$BB" lua -e 'local r=bb.run({"echo","hello"}); print(r.status.."|"..r.stdout:gsub("%s+$",""))')"
ck "bb.run: status and stdout"   "0|hello" "$out"
out="$("$BB" lua -e 'local r=bb.run({"sh","-c","echo o; echo e >&2; exit 3"}); print(r.status.."|"..r.stdout:gsub("%s+$","").."|"..r.stderr:gsub("%s+$",""))')"
ck "bb.run: stderr and exit code" "3|o|e" "$out"
out="$("$BB" lua -e 'local r=bb.run("printf abc"); print(r.stdout)')"
ck "bb.run: a string command"    "abc" "$out"
out="$("$BB" lua -e 'local r,e=bb.run({"nosuchprog-xyz"}); print(tostring(r==nil).."|"..tostring(e and e:match("not in a system directory") ~= nil))')"
ck "bb.run: unknown program is nil+err" "true|true" "$out"
out="$("$BB" lua -e 'local r=bb.run({"sh","-c","sleep 3"}, {timeout_ms=300}); print(r.status.."|"..r.error)')"
ck "bb.run: timeout kills the child" "-1|timeout" "$out"

# ---- bb.tools / bb.applet / bb.version ------------------------------------
out="$("$BB" lua -e 'local t=bb.tools(); print(tostring(t.n>300).."|"..tostring(t.rg).."|"..tostring(t.sqlite).."|"..tostring(t.json).."|"..tostring(t.nosuchapplet))')"
ck "bb.tools: lists the applets in this build" "true|true|true|true|nil" "$out"
out="$("$BB" lua -e 'print(bb.version())')"
ck "bb.version returns a version" yes "$([ -n "$out" ] && echo yes || echo no)"
out="$("$BB" lua -e 'local r=bb.applet("semver",{"compare","1.2.3","1.10.0"}); print(r.status.."|"..(r.stdout:gsub("%s+$","")))')"
ck "bb.applet: runs an applet"        "0|-1" "$out"
out="$("$BB" lua -e 'local r=bb.applet("sha256sum",{}, {stdin="abc"}); print(r.status.."|"..r.stdout:sub(1,12))')"
ck "bb.applet: stdin in, stdout out"  "0|ba7816bf8f01" "$out"
out="$("$BB" lua -e 'local r=bb.applet("nosuchapplet"); print(r.status, #r.stderr > 0)')"
ck "bb.applet: unknown applet is 127 with stderr" yes "$(printf '%s' "$out" | grep -qE '^127' && echo yes || echo no)"
out="$("$BB" lua -e 'local r=bb.applet("ast","--help"); print(tostring(r.status).."|"..tostring((#r.stdout + #r.stderr) > 0))')"
ck "bb.applet: --help works through it" "0|true" "$out"

# ---- no-fork applets ------------------------------------------------------
out="$("$BB" lua -e 'print(tostring(bb.nofork("echo")).."|"..tostring(bb.nofork("sqlite")).."|"..tostring(bb.nofork("nosuch")))')"
ck "bb.nofork: true for NOFORK, false for the rest" "true|false|false" "$out"
out="$("$BB" lua -e 'local r=bb.applet("echo",{"hi"}); print(tostring(r.nofork).."|"..tostring(r.status).."|"..(r.stdout:gsub("%s+$","")))')"
ck "bb.applet: echo runs in-process"     "true|0|hi" "$out"
out="$("$BB" lua -e 'local r=bb.applet("basename",{"/a/b/c.txt"}); print(tostring(r.nofork).."|"..(r.stdout:gsub("%s+$","")))')"
ck "bb.applet: basename in-process"      "true|c.txt" "$out"
out="$("$BB" lua -e 'local r; for i=1,50 do r=bb.applet("basename",{"/a/b/c.txt"}) end print(tostring(r.status).."|"..(r.stdout:gsub("%s+$","")))')"
ck "bb.applet: basename in-process x50 (argv copy)" "0|c.txt" "$out"
out="$("$BB" lua -e 'local r=bb.applet("test",{"1","-eq","1"}); print(tostring(r.nofork).."|"..tostring(r.status))')"
ck "bb.applet: test exit status in-process" "true|0" "$out"
out="$("$BB" lua -e 'local r=bb.applet("test",{"1","-eq","2"}); print(tostring(r.status))')"
ck "bb.applet: in-process status 1 on false" "1" "$out"
out="$("$BB" lua -e 'local r=bb.applet("echo",{"hi"},{timeout_ms=999}); print(tostring(r.nofork).."|"..(r.stdout:gsub("%s+$","")))')"
ck "bb.applet: a forked call still works" "false|hi" "$out"
out="$("$BB" lua -e 'bb.applet("echo",{"captured"}); bb.applet("basename",{"/x/y"}); print("clean")')"
ck "bb.applet: in-process output does not leak" "clean" "$out"

# ---- --server: per-request budget, error trace, isolation ------------------
# fold the python server checks into the counts
srv_out="$(python3 - "$BB" <<'PY2'
import sys, subprocess, json, time
bb = sys.argv[1]
p = subprocess.Popen([bb, "lua", "--server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def req(**kw):
    p.stdin.write(json.dumps(kw) + "\n"); p.stdin.flush()
    return json.loads(p.stdout.readline())
ok = 0; bad = 0
def check(name, want, got):
    global ok, bad
    if want == got: ok += 1
    else: bad += 1; print(f"FAIL {name} want [{want}] got [{got}]")
t = time.time(); r = req(id=1, code="while true do end", timeout_ms=250); dt = (time.time() - t) * 1000
check("server: runaway aborted within budget", True, r["ok"] is False and dt < 2000)
check("server: the error names the timeout", True, "timeout" in r.get("error", ""))
r = req(id=2, code="return 1+1"); check("server: alive after an abort", 2, r.get("result"))
r = req(id=3, code="local x=nil; return x.y")
check("server: error carries a traceback", True, r["ok"] is False and "traceback" in r.get("error", ""))
req(id=4, code="leaked = 42; return 1")
r = req(id=5, code="return leaked == nil"); check("server: globals do not leak", True, r.get("result"))
r = req(id=6, code="return #bb.csv_parse('a,b\\n1,2\\n')"); check("server: helpers per request", 2, r.get("result"))
p.stdin.close(); p.wait()
print(f"SRV {ok} {bad}")
PY2
)"
srv_ok=$(printf '%s' "$srv_out" | sed -n 's/^SRV \([0-9]*\) .*/\1/p')
srv_bad=$(printf '%s' "$srv_out" | sed -n 's/^SRV [0-9]* \([0-9]*\)/\1/p')
pass=$((pass + ${srv_ok:-0})); fail=$((fail + ${srv_bad:-0}))
printf '%s\n' "$srv_out" | grep '^FAIL' || true

# ---- --api: the binary describes its own Lua surface -------------------------
out="$($BB lua --api 2>&1)"; rc=$?
ck "api: text exit 0" 0 "$rc"
h="$(printf '%s' "$out" | head -1)"
case "$h" in
	"Built-in 'bb' table: "*bindings) pass=$((pass+1)) ;;
	*) fail=$((fail+1)); printf 'FAIL %s\n' "api: text header" ;;
esac
n_text=$(printf '%s' "$out" | grep -c "^\tbb\.")
[ "$n_text" -ge 40 ] && pass=$((pass+1)) || { fail=$((fail+1)); printf 'FAIL api: only %d entries\n' "$n_text"; }
case "$out" in *"bb.applet"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL api: applet missing\n' ;; esac
case "$out" in *"bb.sys [table]"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL api: sys table missing\n' ;; esac

# json: schema, count agrees with the text listing, every binding complete
jout="$($BB lua --api --format json)"; rc=$?
ck "api: json exit 0" 0 "$rc"
out="$($BB lua -e 'local j = assert(bb.json_decode(io.read("*a"))); local bad = 0
	for _, e in ipairs(j.bindings) do
		if not e.name or not e.kind or e.sig == nil or not e.doc then bad = bad + 1 end
	end
	print(j.schema .. "|" .. j.count .. "|" .. bad .. "|" .. #j.bindings)' <<<"$jout")"
ck "api: json schema/count/complete" "1|$n_text|0|$n_text" "$out"

# reflection parity: the registry must list exactly the live bb table
out="$($BB lua --api --format json | $BB lua -e 'local j = assert(bb.json_decode(io.read("*a")))
	local regnames = {}
	for _, e in ipairs(j.bindings) do regnames[e.name] = e.kind end
	local miss, extra, bad = {}, {}, 0
	for k in pairs(bb) do if not regnames[k] then miss[#miss+1] = k end end
	for k in pairs(regnames) do if bb[k] == nil then extra[#extra+1] = k end end
	for k, kind in pairs(regnames) do
		local t = type(bb[k])
		local want = (kind == "function") and "function" or (kind == "table") and "table" or "userdata"
		if t ~= want then bad = bad + 1 end
	end
	table.sort(miss); table.sort(extra)
	print(#miss .. "/" .. #extra .. "/" .. bad .. ((#miss > 0) and (" miss=" .. table.concat(miss, ",")) or "") .. ((#extra > 0) and (" extra=" .. table.concat(extra, ",")) or ""))')"; rc=$?
ck "api: registry == live bb table (miss/extra/kind)" "0/0/0" "$out"

# bb.api() agrees with --api and mirrors the bb.tools() convention
out="$($BB lua -e 'local a = bb.api(); local by = {}
	for _, e in ipairs(a) do by[e.name] = e end
	print(a.n .. "|" .. (by.applet and "sig:" .. by.applet.sig or "no-applet") .. "|" .. (a[1].name == "api" and "first" or "?"))')"
case "$out" in
	"$n_text|sig:(name, args"*"|first") pass=$((pass+1)) ;;
	*) fail=$((fail+1)); printf 'FAIL api: bb.api() mismatch: %s\n' "$out" ;;
esac

# bad --format is a usage error, --api wins over -e, usage points at --api
$BB lua --api --format yaml >/dev/null 2>&1; ck "api: bad --format exit 2" 2 "$?"
out="$($BB lua --api -e 'error("ran")' 2>&1 | head -1)"
case "$out" in "Built-in"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL api: -e not suppressed\n' ;; esac
out="$($BB lua --help 2>&1; $BB lua -h 2>&1)"
case "$out" in *"--api"*) pass=$((pass+1)) ;; *) fail=$((fail+1)); printf 'FAIL api: usage pointer missing\n' ;; esac

printf '\nlua-helpers: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
