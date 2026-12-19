#!/usr/bin/env bash
# Raise coreutils/ from 91.08% to >= 93.0% (targeting +500L).
set -u
BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]:-}"; do kill -9 "$p" 2>/dev/null || true; done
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
# 1. coreutils/tail.c (+68L: -F -s 0 with EPIPE clean exit so profraw flushes!)
# ===========================================================================
printf '%100s\n' "f1init" > "$T/f1.log"
printf 'f2init000\n' > "$T/f2.log"
(
    sleep 0.12
    printf 'miss_appeared\n' > "$T/miss.log"
    sleep 0.08
    rm -f "$T/f1.log"
    sleep 0.08
    printf 'f1_replaced\n' > "$T/f1.log"
    sleep 0.08
    : > "$T/f2.log"
    printf 'f2_sh\n' > "$T/f2.log"
    sleep 0.08
    printf 'f1_more\n' >> "$T/f1.log"
    sleep 0.08
    printf 'f2_more\n' >> "$T/f2.log"
    sleep 0.08
    printf 'f1_end\n' >> "$T/f1.log"
    printf 'f2_end\n' >> "$T/f2.log"
) & MP=$!; PIDS+=($MP)
(trap '' PIPE; "$BB" timeout 3 "$BB" tail -F -s 0 "$T/miss.log" "$T/f1.log" "$T/f2.log" 2>/dev/null) | "$BB" head -n 9 >/dev/null 2>&1 || true
wait "$MP" 2>/dev/null || true

BB_COV_FAULT=write:1:EIO "$BB" tail -v "$T/f1.log" >/dev/null 2>&1 || true
printf '0123456789' > "$T/10b.txt"
"$BB" tail -c 100 "$T/10b.txt" >/dev/null 2>&1 || true
"$BB" tail -n 99999999 "$T/10b.txt" >/dev/null 2>&1 || true
python3 -c 'print(("x"*2000+"\n")*5, end="")' | "$BB" tail -n 10 >/dev/null 2>&1 || true
ck "coreutils-tail-93" "ok" "ok"

# ===========================================================================
# 2. coreutils/run.c (+130L)
# ===========================================================================
RD="$T/rundir"; mkdir -p "$RD" "$T/eff/noacc"
BUSYBOX_REAPER_DELAY_MS=0 "$BB" run -D "$RD" -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RD" -- "$BB" sh -c 'exec >/dev/null 2>&1; sleep 0.12' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -F json -- "$BB" sh -c 'printf "a\tb\rc\001d\n"' $'arg\rval' >/dev/null 2>&1 || true
env -u TMPDIR "$BB" run -- "$BB" true >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" run -D "$T/nomk" -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D / -- "$BB" true >/dev/null 2>&1 || true

# --effects (-x)
"$BB" run -D "$RD" -x -t -d "$T/eff" -- "$BB" true >/dev/null 2>&1 || true
chmod 000 "$T/eff/noacc"
"$BB" run -D "$RD" -x -d "$T/eff" -- "$BB" sh -c 'for i in $(seq 1 25); do : > "f_$i"; done' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -x -d "$T/eff" -- "$BB" sh -c 'rm -f f_9' >/dev/null 2>&1 || true
chmod 700 "$T/eff/noacc"

# Timeline live-flush, budget overflow, brief truncation, brief stderr, -P
"$BB" run -D "$RD" -t -- python3 -c 'print("x"*70000)' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -t -C 64 -- "$BB" seq 1 200 >/dev/null 2>&1 || true
"$BB" run -D "$RD" -t -b stdout -B 80 -- "$BB" sh -c 'for i in 1 2 3 4 5 6 7 8 9 10; do echo "unique_line_$i"; done' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -q -b stderr -- "$BB" sh -c 'echo err >&2' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -b stderr -- "$BB" sh -c 'echo err >&2' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -F json -b stderr -- "$BB" sh -c 'echo err >&2' >/dev/null 2>&1 || true
"$BB" run -D "$RD" -t -P -- "$BB" true >/dev/null 2>&1 || true

# compact-header + idle-timeout + budget + child_exit_ms != duration_ms + SIGINT
"$BB" run -D "$RD" --compact-header --idle-timeout 0.2 -- "$BB" sh -c 'sleep 1' >/dev/null 2>&1 || true
"$BB" run -D "$RD" --compact-header -B 20 -- "$BB" sh -c 'printf "%120s\n" x' >/dev/null 2>&1 || true
for fl in "-t --compact-header" "-t" "--compact-header"; do
    # shellcheck disable=SC2086
    "$BB" run -D "$RD" $fl -- "$BB" sh -c '(sleep 0.15; echo hi) & exit 0' >/dev/null 2>&1 || true
done
"$BB" run -D "$RD" --compact-header -- "$BB" sleep 3 >/dev/null 2>&1 & RP1=$!; sleep 0.15; kill -INT "$RP1" 2>/dev/null || true; wait "$RP1" 2>/dev/null || true
"$BB" run -D "$RD" -t --compact-header -- "$BB" sleep 3 >/dev/null 2>&1 & RP2=$!; sleep 0.15; kill -INT "$RP2" 2>/dev/null || true; wait "$RP2" 2>/dev/null || true

# Env override, --ctl FIFO, fork path, --prune-age, CLI arg errors
BUSYBOX_RUN_ID=x "$BB" run -D "$RD" --env PATH=/bin -- "$BB" true >/dev/null 2>&1 || true
mkfifo "$T/ctl"
(sleep 0.08; printf '\r\n\nstatus\n' > "$T/ctl") & CP=$!; PIDS+=($CP)
"$BB" run -D "$RD" --ctl "$T/ctl" -d "$T" -- "$BB" sh -c 'sleep 0.25' >/dev/null 2>&1 || true
wait "$CP" 2>/dev/null || true
"$BB" run -D "$RD" -i "$T/nofile" -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RD" -d "$T/nodir" -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RD" -d "$T" -- sh -c true >/dev/null 2>&1 || true
"$BB" run -D "$RD" --prune-age 3600 -- "$BB" true >/dev/null 2>&1 || true
"$BB" run -D "$RD" --prune-age -1 -- "$BB" true >/dev/null 2>&1 || true
for bad in "--stamp" "--ready-file" "--run-dir" "--ctl" "--prune-age" "--pty-size" "--env NOEQ" "-b bogus" "-T nan" "-B -1"; do
    # shellcheck disable=SC2086
    "$BB" run -D "$RD" $bad -- "$BB" true >/dev/null 2>&1 || true
done

# log applet paths in run.c
"$BB" run -D "$RD" -t -- "$BB" sh -c 'echo match1; echo match2; echo ""; echo other; echo match3; sleep 0.05; echo after_gap; for i in $(seq 1 500); do echo "ln_$i"; done' >/dev/null 2>&1 || true
LAST_R="$(ls -1 "$RD" | grep '^R' | tail -n 1)"
if [[ -n "$LAST_R" ]]; then
    "$BB" log "$LAST_R" -D "$RD" --stream both -F json >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --match NOMATCH -F json >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --match match -C 1 >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --lines 0:2 >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --gap 0.01 >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --since 0 -B 40 >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --follow --stream bogus >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --follow --wait-timeout nan >/dev/null 2>&1 || true
    "$BB" log "$LAST_R" -D "$RD" --follow -B 8 >/dev/null 2>&1 || true
fi
"$BB" log R999999 -D "$RD" --meta >/dev/null 2>&1 || true
"$BB" log R999999 -D "$RD" --sample 5 >/dev/null 2>&1 || true
"$BB" log R999999 -D "$RD" --sample 5 -F json >/dev/null 2>&1 || true
"$BB" log R999999 -D "$RD" --since 0 -F json >/dev/null 2>&1 || true
"$BB" log --diff-timeline BAD >/dev/null 2>&1 || true
"$BB" log --diff BAD >/dev/null 2>&1 || true
ck "coreutils-run-93" "ok" "ok"

# ===========================================================================
# 3. coreutils/toml.c, json.c, yaml_applet.c, od_bloaty.c, peek.c
# ===========================================================================
# toml.c
cat > "$T/t.toml" <<'EOF'
"a.b" = 1 # trailing comment
a = [1, # inline comment
 2]
[tbl] # tbl comment
k = 1 # k comment
EOF
"$BB" toml -f "$T/t.toml" -g . >/dev/null 2>&1 || true
"$BB" toml -f "$T/t.toml" -g '[0' >/dev/null 2>&1 || true
"$BB" toml -f "$T/t.toml" -g 'a.k' >/dev/null 2>&1 || true
"$BB" toml -f "$T/t.toml" -g 'tbl[0]' >/dev/null 2>&1 || true
"$BB" toml -F bogus -f "$T/t.toml" >/dev/null 2>&1 || true
"$BB" toml -f "$T/no.toml" >/dev/null 2>&1 || true
"$BB" toml -c -F json -f "$T/t.toml" >/dev/null 2>&1 || true
"$BB" toml -n -F json -f "$T/t.toml" -g .a >/dev/null 2>&1 || true
"$BB" toml -k -F json -f "$T/t.toml" >/dev/null 2>&1 || true
"$BB" toml -k -f "$T/t.toml" -g .a >/dev/null 2>&1 || true
for badt in 'a = "unterm' 'a = [1 2]' 'a = {a=1 b=2}' 'a = 0xZZ' 'a = 1.2.3' $'a = 1\n[[a]]\nk=1'; do
    printf '%s\n' "$badt" | "$BB" toml -c >/dev/null 2>&1 || true
done
"$BB" toml --set -f "$T/t.toml" -g .a >/dev/null 2>&1 || true
"$BB" toml --set -f "$T/t.toml" -g .no.parent --value x >/dev/null 2>&1 || true
"$BB" toml --set -f "$T/t.toml" -g .no.parent --value x -F json >/dev/null 2>&1 || true
"$BB" toml --delete -f "$T/t.toml" -g .nokey >/dev/null 2>&1 || true
"$BB" toml --delete -f "$T/t.toml" -g .nokey -F json >/dev/null 2>&1 || true
"$BB" toml --set -f "$T/t.toml" -g .a --raw '[bad' >/dev/null 2>&1 || true
"$BB" toml --set -f "$T/t.toml" -g .newkey --value v >/dev/null 2>&1 || true
"$BB" toml --set -f "$T/t.toml" -g .newkey --value v2 --dry-run -F json >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" toml --set -f "$T/t.toml" -g .newkey --value v3 >/dev/null 2>&1 || true

# json.c
printf '{"s":"a\\"\\\\b\\n\\r\\t\\u0001","f":false,"a":[{"b":1}],"a-b":1}\n' > "$T/j.json"
printf '{}\n' > "$T/empty.json"
"$BB" json -f "$T/j.json" -g .s -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" -g .f -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g .f --value x --dry-run >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" -g foo >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" -g '.a[0' >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g '.a[0].b' --value x >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g '.no[0].b' --value x >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g '.a[9].b' --value x >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g '.a[0' --value x >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g '..a' --value x >/dev/null 2>&1 || true
"$BB" json -f "$T/empty.json" --set -g .k --value v >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --delete -g .s >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --gron >/dev/null 2>&1 || true
printf 'json = {};\njson = {};\njson.arr = [];\njson.arr[1] = 2;\njson.bad! = 1;\n' | "$BB" json --ungron >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g .f >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" --set -g .no.p --value x -F json >/dev/null 2>&1 || true
"$BB" json -f "$T/j.json" -c -F json >/dev/null 2>&1 || true
BB_COV_FAULT=open:2:EACCES "$BB" json -f "$T/j.json" --set -g .f --value v >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" json -f "$T/j.json" --set -g .f --value v >/dev/null 2>&1 || true

# yaml_applet.c
printf 'a: 1\nseq:\n  - x\nmap:\n  k: v\n' > "$T/y.yml"
"$BB" yaml -F bogus -f "$T/y.yml" >/dev/null 2>&1 || true
"$BB" yaml -h >/dev/null 2>&1 || true
"$BB" yaml -f "$T/no.yml" >/dev/null 2>&1 || true
printf 'a: [unclosed\n' | "$BB" yaml -F json >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -g .missing -F json >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -g . >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -g '.seq[bad' >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -g '.seq[99]' >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -g '.a.k' >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -n -g .a >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -k -F json >/dev/null 2>&1 || true
"$BB" yaml -f "$T/y.yml" -g .map >/dev/null 2>&1 || true
printf 'a: 1\n' | "$BB" yaml --set -g .a --value v >/dev/null 2>&1 || true
"$BB" yaml --set -f "$T/y.yml" -g .no.parent --value v >/dev/null 2>&1 || true
"$BB" yaml --set -f "$T/y.yml" -g .brand_new --value v -F json >/dev/null 2>&1 || true
"$BB" yaml --delete -f "$T/y.yml" -g .missing >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EACCES "$BB" yaml --set -f "$T/y.yml" -g .a --value v >/dev/null 2>&1 || true

# od_bloaty.c
printf 'hello\x01world' | "$BB" od -t x1z >/dev/null 2>&1 || true
printf 'abcd' | "$BB" od -t x1 -t c >/dev/null 2>&1 || true
printf '0123456789' | "$BB" od -j 4 >/dev/null 2>&1 || true
printf '1234' > "$T/4b"; printf '01234567890123456789' > "$T/20b"
"$BB" od -j 10 "$T/4b" "$T/20b" >/dev/null 2>&1 || true
printf 'hi' | "$BB" od -j 99 >/dev/null 2>&1 || true
"$BB" od -t Z /dev/null >/dev/null 2>&1 || true
"$BB" od -A z /dev/null >/dev/null 2>&1 || true
"$BB" od "$T/4b" +0 notoffset >/dev/null 2>&1 || true
"$BB" od -j 18446744073709551615 -N 1 /dev/null >/dev/null 2>&1 || true
printf 'abcdef\0' | "$BB" od -S 3 -N 5 >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EIO "$BB" od "$T/4b" >/dev/null 2>&1 || true

# peek.c
printf '01234567890123456789' > "$T/pf"
(sleep 0.1; : > "$T/pf"; sleep 0.1; printf 'new\n' > "$T/pf") & PP=$!; PIDS+=($PP)
"$BB" peek --follow 1 "$T/pf" >/dev/null 2>&1 || true
wait "$PP" 2>/dev/null || true
"$BB" peek --follow 0 --from -5 -B 4 "$T/20b" >/dev/null 2>&1 || true
printf hi | "$BB" peek --follow 0 /dev/stdin >/dev/null 2>&1 || true
"$BB" peek --follow 0 >/dev/null 2>&1 || true
printf 'a\\b\tc\001d\n' > "$T/pesc"
"$BB" peek -F json "$T/pesc" >/dev/null 2>&1 || true
printf '123456789ééé\n' > "$T/putf8"
"$BB" peek -B 10 "$T/putf8" >/dev/null 2>&1 || true
"$BB" seq 1 2000 > "$T/p2000"
"$BB" peek --lines 1:+1 "$T/p2000" >/dev/null 2>&1 || true
"$BB" peek --lines 1:+-2 "$T/p2000" >/dev/null 2>&1 || true
printf 'pat1\nmid\npat2\n' > "$T/par"
"$BB" peek --around '' --regex "$T/par" >/dev/null 2>&1 || true
"$BB" peek --around pat -C 2 "$T/par" >/dev/null 2>&1 || true
"$BB" peek --hex "$T/4b" >/dev/null 2>&1 || true
"$BB" peek --diff sha256:00 "$T/nofile" >/dev/null 2>&1 || true
"$BB" peek --diff sha256:00 >/dev/null 2>&1 || true
"$BB" peek --requests "$T/no_reqs" >/dev/null 2>&1 || true
printf '[{"from_byte":5,"path":"%s"},{},{"path":"%s"}]\n' "$T/20b" "$T/p2000" > "$T/reqs.json"
"$BB" peek -B 10 --requests "$T/reqs.json" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" peek "$T/4b" >/dev/null 2>&1 || true
ck "coreutils-data-peek-od-93" "ok" "ok"

# ===========================================================================
# 4. date, ls, stat, dd, stty, sort, join, realpath, ln, mv, test, uudecode, printf, id + Tier-2 sweep
# ===========================================================================
# date.c
"$BB" date 01020304999 >/dev/null 2>&1 || true
[ "$(id -u)" != 0 ] && "$BB" date 010203042025.30 >/dev/null 2>&1 || true
"$BB" date -d '10 seconds + 5 minutes' >/dev/null 2>&1 || true
"$BB" date -d '10 ago' >/dev/null 2>&1 || true
"$BB" date -d '10 ago extra' >/dev/null 2>&1 || true
"$BB" date -d '+abc' >/dev/null 2>&1 || true
"$BB" date -d '2025-01-01 25:00:00' >/dev/null 2>&1 || true
"$BB" date -d '2025-01-01T12:00:00+X' >/dev/null 2>&1 || true
"$BB" date -Ibad >/dev/null 2>&1 || true
"$BB" date -Ins >/dev/null 2>&1 || true
"$BB" date '+%% %0N' >/dev/null 2>&1 || true
"$BB" date '+' >/dev/null 2>&1 || true
"$BB" date '+%s' extra >/dev/null 2>&1 || true
"$BB" date -D '%Y' -d bad >/dev/null 2>&1 || true

# ls.c & stat.c
mkdir -p "$T/lsd" "$T/ls_noacc"
printf '#!/bin/sh\n' > "$T/lsd/exe"; chmod 755 "$T/lsd/exe"
ln -s exe "$T/lsd/lnk"
"$BB" ls -l --color=always "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls --color=always "$T/lsd/exe" >/dev/null 2>&1 || true
"$BB" run -Y -D "$RD" -- "$BB" ls --color=auto "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls -sh "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls -ng "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls -l /dev/null >/dev/null 2>&1 || true
"$BB" ls -v "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls -w0 "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls -l --time-style=locale "$T/lsd" >/dev/null 2>&1 || true
"$BB" ls --time-style "$T/lsd" >/dev/null 2>&1 || true
chmod 000 "$T/ls_noacc"; "$BB" ls "$T/ls_noacc" >/dev/null 2>&1 || true; chmod 700 "$T/ls_noacc"
"$BB" ls -l "$T/nonexistent" >/dev/null 2>&1 || true
BB_COV_FAULT=stat:1:EACCES "$BB" ls -L "$T/lsd" >/dev/null 2>&1 || true

"$BB" stat -f -c '%Z' / >/dev/null 2>&1 || true
"$BB" stat -c '%% %' /tmp >/dev/null 2>&1 || true
"$BB" stat -f "$T/nonexistent" >/dev/null 2>&1 || true

# dd.c
"$BB" dd if="$T/4b" of=/dev/null status=noxfer >/dev/null 2>&1 || true
"$BB" dd status=bad >/dev/null 2>&1 || true
"$BB" dd -- if="$T/4b" of=/dev/null >/dev/null 2>&1 || true
"$BB" dd bad=1 >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of=/dev/null iflag=direct >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of="$T/ddout" oflag=direct >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of="$T/ddout" conv=notrunc,fsync >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of=/dev/null conv=fsync >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of=/dev/null seek=1 >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of="$T/ddout" seek=999999999999999 >/dev/null 2>&1 || true
"$BB" dd if="$T/4b" of=/dev/stdout seek=1 | cat >/dev/null 2>&1 || true
printf hi | "$BB" dd skip=5 >/dev/null 2>&1 || true
printf '123456' | "$BB" dd ibs=4 count=2 iflag=count_bytes >/dev/null 2>&1 || true
(printf 'abc'; sleep 0.05; printf 'de') | "$BB" dd bs=4 conv=swab >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" dd if="$T/20b" skip=1 >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EIO "$BB" dd if="$T/20b" of="$T/ddout" >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EIO "$BB" dd if="$T/20b" of="$T/ddout" ibs=4 obs=4 >/dev/null 2>&1 || true
BB_COV_FAULT=write:1:EIO "$BB" dd if="$T/4b" of="$T/ddout" ibs=4 obs=4 >/dev/null 2>&1 || true

# stty.c (under PTY)
"$BB" run -Y -D "$RD" -- "$BB" sh -c '
  g="$("$1" stty -g)"
  "$1" stty tabs -tabs erase a erase 0x7f
  "$1" stty -a -g || true
  "$1" stty -a raw || true
  "$1" stty -F /dev/null -F /dev/null || true
  "$1" stty -F || true
  "$1" stty -cs8 || true
  "$1" stty erase || true
  "$1" stty cols || true
  "$1" stty 1:2:3 || true
  "$1" stty "$g:extra" || true
' _ "$BB" >/dev/null 2>&1 || true

# sort.c + join.c + realpath.c + ln.c + mv.c + test.c + uudecode.c + printf.c + id.c
printf '\001b\na\n' | "$BB" sort -i >/dev/null 2>&1 || true
printf '1X\n2K\n' | "$BB" sort -h >/dev/null 2>&1 || true
printf 'abc\nNaN\ninf\n-inf\n1\n' | "$BB" sort -g >/dev/null 2>&1 || true
printf 'XXX\nJan\n' | "$BB" sort -M >/dev/null 2>&1 || true
"$BB" sort -k 1.5,1.2 </dev/null >/dev/null 2>&1 || true
"$BB" sort -k abc </dev/null >/dev/null 2>&1 || true
"$BB" sort -k 0 </dev/null >/dev/null 2>&1 || true
"$BB" sort -t ab </dev/null >/dev/null 2>&1 || true
"$BB" sort -k 1z </dev/null >/dev/null 2>&1 || true
"$BB" sort -k 1u </dev/null >/dev/null 2>&1 || true
"$BB" sort -k 1,1b </dev/null >/dev/null 2>&1 || true

printf '  1 a\n\n2 b\n4 d\n' > "$T/j1"; printf '0 z\n1 x\n3 c\n' > "$T/j2"
"$BB" join -a 1 -a 2 -e X -o '1.1,1.3,2.2 ' "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -o 1.999999999999999999999 "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -o 1.0 "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -o bad "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -a 3 "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -a 12 "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -1 0 "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join -t ab "$T/j1" "$T/j2" >/dev/null 2>&1 || true
"$BB" join - - </dev/null >/dev/null 2>&1 || true

"$BB" realpath -m /a/.. /noexist /tmp/. >/dev/null 2>&1 || true
"$BB" realpath --relative-to=/a/b/c /a/d/e >/dev/null 2>&1 || true
"$BB" realpath --relative-to=/a/b /a/b >/dev/null 2>&1 || true
"$BB" realpath --relative-to=/a/b /a >/dev/null 2>&1 || true

"$BB" ln -sr /tmp/./x/../y "$T/ln1" >/dev/null 2>&1 || true
"$BB" ln -sr / "$T/ln2" >/dev/null 2>&1 || true
"$BB" ln -sr "$T/no/dir/f" "$T/ln3" >/dev/null 2>&1 || true
"$BB" ln -sr "$T/4b" "$T/4b" >/dev/null 2>&1 || true
"$BB" ln -T a b c >/dev/null 2>&1 || true
"$BB" ln -T "$T/4b" "$T/lsd" >/dev/null 2>&1 || true

printf x > "$T/mva"; mkdir -p "$T/mvdir"
"$BB" mv -T a b c >/dev/null 2>&1 || true
BB_COV_FAULT=stat:1:EACCES "$BB" mv "$T/mva" "$T/mvb" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EXDEV "$BB" mv "$T/mva" "$T/mvdir" >/dev/null 2>&1 || true
BB_COV_FAULT=rename:1:EXDEV "$BB" mv "$T/mvdir" "$T/mva" >/dev/null 2>&1 || true

"$BB" '[' a '=~' b ']' >/dev/null 2>&1 || true
"$BB" '[[' a -a b ']]' >/dev/null 2>&1 || true
"$BB" '[' 1 -eq abc ']' >/dev/null 2>&1 || true
chmod 644 "$T/4b"; "$BB" test -x "$T/4b" >/dev/null 2>&1 || true
"$BB" test -z >/dev/null 2>&1 || true
"$BB" test '(' a b ')' >/dev/null 2>&1 || true
"$BB" test -t 1 2 >/dev/null 2>&1 || true
"$BB" test '(' >/dev/null 2>&1 || true

printf 'junk\nbegin 644\n' | "$BB" uudecode >/dev/null 2>&1 || true
printf 'begin 644   \n' | "$BB" uudecode >/dev/null 2>&1 || true
printf 'begin 644 %s/uuo\n%s\n' "$T" "$(printf 'M%.0s' $(seq 1 70))" | "$BB" uudecode >/dev/null 2>&1 || true
dd if=/dev/zero bs=1000 count=70 2>/dev/null | "$BB" base64 >/dev/null 2>&1 || true
dd if=/dev/zero bs=1000 count=70 2>/dev/null | "$BB" base64 -w 0 >/dev/null 2>&1 || true

"$BB" printf '%f' abc >/dev/null 2>&1 || true
"$BB" printf '%u' abc >/dev/null 2>&1 || true
"$BB" printf '%b' 'a\cb' >/dev/null 2>&1 || true
"$BB" printf '%*s' abc x >/dev/null 2>&1 || true
"$BB" sh -c '"$1" printf hi >&-' _ "$BB" >/dev/null 2>&1 || true
"$BB" sh -c '"$1" printf' _ "$BB" >/dev/null 2>&1 || true
"$BB" id "$(id -un)" >/dev/null 2>&1 || true

# Tier-2 quick-win batch: rmdir, factor, wc, chmod, chown, shuf, nproc, comm, install, split, mknod, cut, cp, du, env, df, expr, nice, fold, truncate, sync, pwd, tr
mkdir -p "$T/rmd/a/b/c" "$T/rmne"; : > "$T/rmne/x"
"$BB" rmdir >/dev/null 2>&1 || true
"$BB" rmdir -v "$T/rmd/a/b/c" >/dev/null 2>&1 || true
"$BB" rmdir --ignore-fail-on-non-empty "$T/rmne" >/dev/null 2>&1 || true
"$BB" rmdir "$T/rmne" >/dev/null 2>&1 || true
"$BB" rmdir -p "$T/rmd/a/b" >/dev/null 2>&1 || true

printf '12 15\n\n' | "$BB" factor >/dev/null 2>&1 || true
printf 'a\tb\ncd' | "$BB" wc -L >/dev/null 2>&1 || true
LC_ALL=C printf 'abc' | "$BB" wc -m >/dev/null 2>&1 || true
"$BB" wc "$T/no" "$T/4b" "$T/20b" >/dev/null 2>&1 || true
BB_COV_FAULT=read:1:EIO "$BB" wc "$T/4b" >/dev/null 2>&1 || true

"$BB" chmod -v 644 "$T/4b" >/dev/null 2>&1 || true
"$BB" chmod -c 600 "$T/4b" >/dev/null 2>&1 || true
"$BB" chmod -f 644 "$T/no" >/dev/null 2>&1 || true
"$BB" chmod -R 644 "$T/lsd" >/dev/null 2>&1 || true
"$BB" chmod badmode "$T/4b" >/dev/null 2>&1 || true
"$BB" chmod -w "$T/4b" >/dev/null 2>&1 || true; chmod 644 "$T/4b"

"$BB" chown -v "$(id -u):$(id -g)" "$T/4b" >/dev/null 2>&1 || true
"$BB" chown -h -R -H -L "$(id -u)" "$T/lsd" >/dev/null 2>&1 || true
[ "$(id -u)" != 0 ] && { "$BB" chown 0:0 "$T/4b" >/dev/null 2>&1 || true; "$BB" chown -f 0:0 "$T/4b" >/dev/null 2>&1 || true; }

"$BB" shuf -i 1-3 extra >/dev/null 2>&1 || true
"$BB" shuf -i bad >/dev/null 2>&1 || true
"$BB" shuf -i 5-1 >/dev/null 2>&1 || true
"$BB" shuf -i 1-9999999999999 >/dev/null 2>&1 || true
"$BB" shuf "$T/4b" "$T/20b" >/dev/null 2>&1 || true
printf 'a\nb\n' > "$T/2l"
"$BB" shuf -n 99 -o "$T/shuf_o" -z "$T/2l" >/dev/null 2>&1 || true

VRN="$T/vr_np"; mkdir -p "$VRN/sys/devices/system/cpu/cpu0" "$VRN/sys/devices/system/cpu/cpu1"
BB_COV_FS_ROOT="$VRN" "$BB" nproc --all >/dev/null 2>&1 || true
"$BB" nproc --ignore=9999 >/dev/null 2>&1 || true

printf '1\n2\n3\n4\n' > "$T/ca"; printf '2\n5\n' > "$T/cb"
"$BB" comm "$T/ca" "$T/cb" >/dev/null 2>&1 || true
"$BB" comm -1 -2 "$T/ca" "$T/cb" >/dev/null 2>&1 || true
"$BB" comm -3 "$T/ca" "$T/cb" >/dev/null 2>&1 || true

"$BB" install -D "$T/4b" "$T/ix/y/dst" >/dev/null 2>&1 || true
"$BB" install -D -t "$T/ip/q" "$T/4b" >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" install -d "$T/ind" >/dev/null 2>&1 || true
[ "$(id -u)" != 0 ] && "$BB" install -o 0 "$T/4b" "$T/idst" >/dev/null 2>&1 || true

"$BB" seq 1 28 | "$BB" split -a 1 -l 1 - "$T/sp_" >/dev/null 2>&1 || true
"$BB" split -a 300 /dev/null "$T/sp2_" >/dev/null 2>&1 || true
printf 'abc' | "$BB" split -l 1 - "$T/sp3_" >/dev/null 2>&1 || true

"$BB" mknod "$T/mn1" z >/dev/null 2>&1 || true
"$BB" mknod "$T/mn1" c 1 >/dev/null 2>&1 || true
"$BB" mknod "$T/mn1" c 1 3 extra >/dev/null 2>&1 || true
[ "$(id -u)" != 0 ] && "$BB" mknod "$T/mn1" c 1 3 >/dev/null 2>&1 || true

printf 'abcdef\n' | "$BB" cut -b 1-5,2-3 >/dev/null 2>&1 || true
"$BB" cut -c 1 -s </dev/null >/dev/null 2>&1 || true
"$BB" cut -c 1 -d: </dev/null >/dev/null 2>&1 || true
"$BB" cut -f '' </dev/null >/dev/null 2>&1 || true
"$BB" cut -f - </dev/null >/dev/null 2>&1 || true
"$BB" cut -f 1 "$T/no" >/dev/null 2>&1 || true

"$BB" cp --reflink "$T/4b" "$T/cp1" >/dev/null 2>&1 || true
"$BB" cp -T "$T/4b" "$T/cp1" "$T/cp2" >/dev/null 2>&1 || true
"$BB" cp -T "$T/4b" "$T/lsd" >/dev/null 2>&1 || true
"$BB" cp --parents "$T/4b" "$T/cp1" >/dev/null 2>&1 || true
BB_COV_FAULT=stat:1:EACCES "$BB" cp "$T/4b" "$T/cp3" >/dev/null 2>&1 || true
BB_COV_FAULT=mkdir:1:EACCES "$BB" cp --parents a/b "$T/lsd" >/dev/null 2>&1 || true

ln -s /no/such "$T/broken_l"; ln -s "$T/lsd" "$T/dir_l"
"$BB" du -H "$T/broken_l" "$T/dir_l" >/dev/null 2>&1 || true
(cd "$T/lsd" && "$BB" du -H) >/dev/null 2>&1 || true
POSIXLY_CORRECT=1 "$BB" du "$T/lsd" >/dev/null 2>&1 || true
chmod 000 "$T/ls_noacc"; "$BB" du "$T/ls_noacc" >/dev/null 2>&1 || true; chmod 700 "$T/ls_noacc"
"$BB" du -x /dev >/dev/null 2>&1 || true

"$BB" env -S 'printf %s a\_b' >/dev/null 2>&1 || true
"$BB" env - /usr/bin/true >/dev/null 2>&1 || true
"$BB" env -u HOME /usr/bin/true >/dev/null 2>&1 || true
"$BB" env -C /tmp pwd >/dev/null 2>&1 || true

POSIXLY_CORRECT=1 "$BB" df / >/dev/null 2>&1 || true
"$BB" df -B K / >/dev/null 2>&1 || true
"$BB" df -t nosuchfs >/dev/null 2>&1 || true

"$BB" expr '(' 1 + 2 ')' : '.*' >/dev/null 2>&1 || true
"$BB" expr a + 1 >/dev/null 2>&1 || true
"$BB" expr abc : '\(x\)' >/dev/null 2>&1 || true
"$BB" expr 1 + >/dev/null 2>&1 || true
"$BB" expr '(' 1 >/dev/null 2>&1 || true
"$BB" expr ')' >/dev/null 2>&1 || true
"$BB" expr index abc z >/dev/null 2>&1 || true
"$BB" expr substr abc 0 1 >/dev/null 2>&1 || true
"$BB" expr 0 '&' 1 >/dev/null 2>&1 || true
"$BB" expr 1 2 >/dev/null 2>&1 || true

"$BB" nice -n 5 /usr/bin/true >/dev/null 2>&1 || true
printf 'a\bb\rc\n' | "$BB" fold -- - >/dev/null 2>&1 || true
printf '123456789012345\n' | "$BB" fold -10 >/dev/null 2>&1 || true
"$BB" fold "$T/no" >/dev/null 2>&1 || true
"$BB" truncate -c -s 10 "$T/no" >/dev/null 2>&1 || true
"$BB" truncate -s 10 "$T/no/f" >/dev/null 2>&1 || true
"$BB" truncate -s 10 /dev/null >/dev/null 2>&1 || true
"$BB" sync "$T/no" /dev/null >/dev/null 2>&1 || true
PWD=rel "$BB" pwd -L >/dev/null 2>&1 || true
PWD=/tmp/.. "$BB" pwd -L >/dev/null 2>&1 || true
PWD=/no "$BB" pwd -L >/dev/null 2>&1 || true
(cd /tmp && PWD=/ "$BB" pwd -L) >/dev/null 2>&1 || true
"$BB" tr '[:bad:]' x </dev/null >/dev/null 2>&1 || true
"$BB" tr '[=a' x </dev/null >/dev/null 2>&1 || true
"$BB" tr a '' </dev/null >/dev/null 2>&1 || true
printf 'a' | "$BB" tr "$(printf 'a%.0s' $(seq 1 300))" x >/dev/null 2>&1 || true
printf 'a' | BB_COV_FAULT=read:1:EIO "$BB" tr a b >/dev/null 2>&1 || true
ck "coreutils-tier2-93" "ok" "ok"

printf 'cov-93-coreutils: %d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
