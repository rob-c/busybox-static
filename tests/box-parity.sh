#!/usr/bin/env bash
# tests/box-parity.sh - Cross-OS parity & real kernel enforcement test suite
# for `box` / `jail` / `ns` (Darwin Seatbelt, Linux namespaces, FreeBSD jails).
#
# Usage: bash tests/box-parity.sh [path/to/busybox] [--strict-enforce]
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
STRICT_ENFORCE=0
if [ "${2:-}" = "--strict-enforce" ] || [ "${1:-}" = "--strict-enforce" ]; then
    STRICT_ENFORCE=1
fi
if [ ! -x "$BB" ]; then
    echo "FAIL: busybox binary not executable: $BB" >&2
    exit 1
fi
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

PASS=0
FAIL=0
SKIP=0

pass() { PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1" >&2; }
skip() { SKIP=$((SKIP + 1)); printf '  SKIP  %s\n' "$1"; }

assert_eq() {
    local got="$1" want="$2" msg="$3"
    if [ "$got" = "$want" ]; then pass "$msg"; else fail "$msg (got='$got', want='$want')"; fi
}
assert_contains() {
    local hay="$1" needle="$2" msg="$3"
    case "$hay" in
        *"$needle"*) pass "$msg" ;;
        *) fail "$msg (missing '$needle' in: ${hay:0:200})" ;;
    esac
}
assert_rc() {
    local got="$1" want="$2" msg="$3"
    if [ "$got" -eq "$want" ]; then pass "$msg"; else fail "$msg (rc=$got, want=$want)"; fi
}
assert_nonzero() {
    local got="$1" msg="$3"
    if [ "$got" -ne 0 ]; then pass "$msg"; else fail "$msg (unexpected rc=0)"; fi
}

OS="$(uname -s)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/box-parity.XXXXXX")"
STATE="$WORK/state"
RW1="$WORK/rw1"
RW2="$WORK/rw2"
RO1="$WORK/ro1"
DENY_DIR="$WORK/secret"
DENY_FILE="$DENY_DIR/token.txt"
mkdir -p "$RW1" "$RW2" "$RO1" "$DENY_DIR"
printf 'readonly-content\n' > "$RO1/existing.txt"
printf 'TOP_SECRET_VALUE_42\n' > "$DENY_FILE"

LISTENER_PID=""
cleanup() {
    if [ -n "$LISTENER_PID" ]; then
        kill "$LISTENER_PID" 2>/dev/null || true
        wait "$LISTENER_PID" 2>/dev/null || true
    fi
    "$BB" box -D "$STATE" destroy alpha --force 2>/dev/null || true
    "$BB" box -D "$STATE" destroy beta --force 2>/dev/null || true
    "$BB" box -D "$STATE" destroy gamma --force 2>/dev/null || true
    "$BB" box -D "$STATE" destroy holder1 --force 2>/dev/null || true
    "$BB" box -D "$STATE" destroy injbox --force 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT

echo "=== box/jail/ns parity suite ($OS) using $BB ==="

# 1. Registration & --caps
caps="$("$BB" --caps)"
assert_contains "$caps" "box" "--caps advertises box"

# 2. Host & PID introspection (box, jail, ns aliases)
host_txt="$("$BB" box describe --host)"
assert_contains "$host_txt" "platform:" "box describe --host text output"

host_json="$("$BB" box describe --host --json)"
assert_contains "$host_json" '"schema":1' "box describe --host --json has schema:1"
assert_contains "$host_json" '"platform":' "box describe --host --json has platform"
assert_contains "$host_json" '"backend":' "box describe --host --json has backend"

jail_json="$("$BB" jail describe --host --json)"
assert_eq "$jail_json" "$host_json" "alias 'jail' matches 'box'"

ns_json="$("$BB" ns describe --host --json)"
assert_eq "$ns_json" "$host_json" "alias 'ns' matches 'box'"

pid_json="$("$BB" box describe "$$" --json)"
assert_contains "$pid_json" '"schema":1' "box describe PID --json has schema:1"
assert_contains "$pid_json" "\"pid\":$$" "box describe PID --json reports pid"

# Check if we are already inside a macOS Seatbelt sandbox (macOS prohibits nested sandbox_init)
CAN_ENFORCE=1
if [ "$OS" = "Darwin" ]; then
    if printf '%s' "$pid_json" | "$BB" grep -q '"sandboxed":true'; then
        if [ "$STRICT_ENFORCE" -eq 1 ]; then
            fail "already sandboxed on Darwin with --strict-enforce"
        else
            skip "already inside a macOS sandbox; skipping nested Seatbelt exec enforcement"
            CAN_ENFORCE=0
        fi
    fi
fi
# FreeBSD jails can only be made by root: without it box refuses to exec
# (correctly, rather than run unconfined), so enforcement cannot be shown.
if [ "$OS" = "FreeBSD" ] && [ "$(id -u)" != 0 ] && [ "$STRICT_ENFORCE" -ne 1 ]; then
    skip "FreeBSD jail isolation needs root; skipping exec enforcement"
    CAN_ENFORCE=0
fi

# 3. Create / describe / list / export / diff / import
out="$("$BB" box -D "$STATE" create alpha --rw "$RW1" --ro "$RO1" --deny "$DENY_FILE" --net=none --nofile 96 --env BOX_TEST=hello --json)"
assert_contains "$out" '"name":"alpha"' "create alpha --json returns name"
assert_contains "$out" '"net":"none"' "create alpha --json returns net=none"

desc_a="$("$BB" box -D "$STATE" describe alpha --json)"
assert_contains "$desc_a" '"name":"alpha"' "describe alpha --json"
assert_contains "$desc_a" '"nofile_max":96' "describe alpha --json has nofile_max=96"

list_j="$("$BB" box -D "$STATE" list --json)"
assert_contains "$list_j" '"name":"alpha"' "list --json contains alpha"

list_all="$("$BB" box -D "$STATE" list --all --json)"
assert_contains "$list_all" '"name":"alpha"' "list --all --json contains alpha"

exp_file="$WORK/alpha.json"
"$BB" box -D "$STATE" export alpha > "$exp_file"
assert_contains "$(cat "$exp_file")" '"net":"none"' "export alpha emits spec JSON"

"$BB" box -D "$STATE" create gamma -f "$exp_file" >/dev/null
diff_same="$("$BB" box -D "$STATE" diff alpha gamma)"
assert_eq "$diff_same" "(identical)" "diff of imported spec vs original is identical"

"$BB" box -D "$STATE" create beta --rw "$RW1" --net=loopback >/dev/null
diff_ab="$("$BB" box -D "$STATE" diff alpha beta)"
assert_contains "$diff_ab" "net: none -> loopback" "diff detects net mode difference"

# 4. Adversarial name & symlink validation
set +e
"$BB" box -D "$STATE" create "../escape" >/dev/null 2>/dev/null
rc=$?
assert_nonzero "$rc" "" "rejects '../escape' box name"

"$BB" box -D "$STATE" create "a/b" >/dev/null 2>/dev/null
rc=$?
assert_nonzero "$rc" "" "rejects 'a/b' box name"

"$BB" box -D "$STATE" create alpha >/dev/null 2>/dev/null
rc=$?
assert_nonzero "$rc" "" "rejects duplicate create"

"$BB" box -D "$STATE" destroy nonexistent >/dev/null 2>/dev/null
rc=$?
assert_nonzero "$rc" "" "rejects destroy of nonexistent box"

SYMLINK_STATE="$WORK/sym_state"
ln -s "$STATE" "$SYMLINK_STATE"
"$BB" box -D "$SYMLINK_STATE" create badsym >/dev/null 2>/dev/null
rc=$?
assert_nonzero "$rc" "" "rejects symlinked state root"
set -e

# 5. Start a real local TCP listener for network isolation testing
PORT_FILE="$WORK/port"
"$BB" sh -c '
    for p in 18421 18422 18423 18424 18425; do
        if ! "'"$BB"'" nc -z -w 1 127.0.0.1 "$p" 2>/dev/null; then
            echo "$p" > "'"$PORT_FILE"'"
            exec "'"$BB"'" httpd -f -p "127.0.0.1:$p" -h "'"$WORK"'" >/dev/null 2>/dev/null
        fi
    done
' &
LISTENER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -s "$PORT_FILE" ] && break
    "$BB" usleep 50000 2>/dev/null || sleep 1
done
PORT="$(cat "$PORT_FILE" 2>/dev/null || echo 18421)"
# Give nc a moment to bind
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if "$BB" nc -z -w 1 127.0.0.1 "$PORT" 2>/dev/null; then break; fi
    "$BB" usleep 50000 2>/dev/null || sleep 1
done

HOST_NET_OK=0
if "$BB" nc -z -w 1 127.0.0.1 "$PORT" 2>/dev/null; then
    HOST_NET_OK=1
fi

# 6. Real kernel enforcement tests
if [ "$CAN_ENFORCE" -eq 1 ]; then
    # 6a. RW write succeeds
    "$BB" box -D "$STATE" exec alpha -- "$BB" sh -c "echo ok > '$RW1/ok.txt'"
    assert_eq "$(cat "$RW1/ok.txt")" "ok" "exec alpha writes to --rw dir"

    # 6b. RO read succeeds, RO write fails
    ro_val="$("$BB" box -D "$STATE" exec alpha -- "$BB" cat "$RO1/existing.txt")"
    assert_eq "$ro_val" "readonly-content" "exec alpha reads --ro dir"

    set +e
    "$BB" box -D "$STATE" exec alpha -- "$BB" sh -c "echo bad > '$RO1/nope.txt'" 2>/dev/null
    rc=$?
    set -e
    assert_nonzero "$rc" "" "exec alpha BLOCKS write to --ro dir"
    if [ -e "$RO1/nope.txt" ]; then fail "--ro file should not exist"; else pass "--ro file not created"; fi

    # 6c. DENY blocks/masks read (zero secret leakage on all OSes; EPERM/EACCES on Darwin & non-root Linux)
    set +e
    deny_out="$("$BB" box -D "$STATE" exec alpha -- "$BB" cat "$DENY_FILE" 2>/dev/null)"
    rc=$?
    set -e
    if [ "$OS" = "Linux" ]; then
        if [ -z "$deny_out" ]; then
            pass "exec alpha masks --deny file to empty on Linux (OCI masked-path semantics)"
        else
            fail "--deny file returned non-empty data on Linux"
        fi
    else
        assert_nonzero "$rc" "" "exec alpha BLOCKS read of --deny file"
    fi
    if printf '%s' "$deny_out" | "$BB" grep -q "TOP_SECRET_VALUE_42"; then
        fail "--deny file leaked secret"
    else
        pass "--deny file did not leak secret"
    fi

    # 6d. --net=none blocks loopback TCP
    if [ "$HOST_NET_OK" -eq 1 ]; then
        set +e
        "$BB" box -D "$STATE" exec alpha -- "$BB" nc -z -w 1 127.0.0.1 "$PORT" 2>/dev/null
        rc=$?
        set -e
        assert_nonzero "$rc" "" "exec alpha (--net=none) BLOCKS loopback TCP"
    else
        skip "host loopback listener unavailable; skipping net=none check"
    fi

    # 6e. Resource limit --nofile 96
    nf="$("$BB" box -D "$STATE" exec alpha -- "$BB" sh -c 'ulimit -n')"
    if [ -n "$nf" ] && [ "$nf" -le 96 ] 2>/dev/null; then
        pass "exec alpha enforces --nofile 96 (got $nf)"
    else
        fail "exec alpha --nofile 96 not enforced (got '$nf')"
    fi

    # 6f. Env & cwd overrides
    env_out="$("$BB" box -D "$STATE" exec alpha --cwd "$RW1" --env EXTRA=99 -- "$BB" sh -c 'printf "%s:%s:%s" "$(pwd)" "$BOX_TEST" "$EXTRA"')"
    RW1_REAL="$(cd "$RW1" && pwd -P)"
    assert_contains "$env_out" ":hello:99" "exec alpha passes spec + override env"
    if printf '%s' "$env_out" | "$BB" grep -qF "$RW1_REAL"; then
        pass "exec alpha honors --cwd"
    else
        assert_contains "$env_out" "$RW1" "exec alpha honors --cwd"
    fi

    # 6g. Live mutation via `box set`: add-rw + net mode transitions
    "$BB" box -D "$STATE" set alpha --add-rw "$RW2" --net=loopback >/dev/null
    "$BB" box -D "$STATE" exec alpha -- "$BB" sh -c "echo unlocked > '$RW2/ok2.txt'"
    assert_eq "$(cat "$RW2/ok2.txt")" "unlocked" "box set --add-rw unlocks write to RW2"

    if [ "$HOST_NET_OK" -eq 1 ]; then
        if [ "$OS" = "Linux" ]; then
            # On Linux, --net=loopback creates a private netns with its own `lo` UP
            # (still isolated from host 127.0.0.1, while self-loopback works inside the box)
            set +e
            "$BB" box -D "$STATE" exec alpha -- "$BB" nc -z -w 1 127.0.0.1 "$PORT" 2>/dev/null
            rc=$?
            set -e
            assert_nonzero "$rc" "" "Linux --net=loopback stays isolated from host loopback"
            "$BB" box -D "$STATE" exec alpha -- "$BB" sh -c "
                '$BB' httpd -f -p 127.0.0.1:18499 -h '$RW1' >/dev/null 2>/dev/null &
                p=\$!
                '$BB' usleep 100000 2>/dev/null || sleep 1
                '$BB' nc -z -w 1 127.0.0.1 18499
                r=\$?
                kill \$p 2>/dev/null || true
                exit \$r
            "
            assert_rc $? 0 "Linux --net=loopback allows private self-loopback"
            "$BB" box -D "$STATE" set alpha --net=host >/dev/null
            "$BB" box -D "$STATE" exec alpha -- "$BB" nc -z -w 1 127.0.0.1 "$PORT"
            assert_rc $? 0 "box set --net=host unlocks host loopback TCP"
            "$BB" box -D "$STATE" set alpha --net=none >/dev/null
        else
            "$BB" box -D "$STATE" exec alpha -- "$BB" nc -z -w 1 127.0.0.1 "$PORT"
            assert_rc $? 0 "box set --net=loopback unlocks loopback TCP"
        fi
    fi

    # 6h. Revoke write to RW2 via `box set`
    if [ "$OS" = "Darwin" ]; then
        "$BB" box -D "$STATE" set alpha --rm-path "$RW2" >/dev/null
    else
        "$BB" box -D "$STATE" set alpha --rm-path "$RW2" --add-ro "$RW2" >/dev/null
    fi
    set +e
    "$BB" box -D "$STATE" exec alpha -- "$BB" sh -c "echo blocked > '$RW2/fail2.txt'" 2>/dev/null
    rc=$?
    set -e
    assert_nonzero "$rc" "" "box set revokes write to RW2"

    # 6i. Ephemeral `box run` enforces policy & cleans up
    "$BB" box -D "$STATE" run --rw "$RW1" --ro "$RO1" --net=none -- "$BB" sh -c "echo eph > '$RW1/eph.txt'"
    assert_eq "$(cat "$RW1/eph.txt")" "eph" "box run writes to --rw"
    set +e
    "$BB" box -D "$STATE" run --rw "$RW1" --ro "$RO1" --net=none -- "$BB" sh -c "echo bad > '$RO1/eph_bad.txt'" 2>/dev/null
    rc=$?
    set -e
    assert_nonzero "$rc" "" "box run blocks write to --ro"
    leftover="$("$BB" box -D "$STATE" list --json)"
    if printf '%s' "$leftover" | "$BB" grep -q '"name":"run-'; then
        fail "box run left ephemeral box behind"
    else
        pass "box run leaves zero ephemeral boxes in list"
    fi

    # 6j. SBPL / quote injection in path MUST NOT escape --net=none
    INJ_DIR="$WORK/evil\") (allow network*) (\""
    mkdir -p "$INJ_DIR"
    "$BB" box -D "$STATE" create injbox --rw "$INJ_DIR" --net=none >/dev/null
    if [ "$HOST_NET_OK" -eq 1 ]; then
        set +e
        "$BB" box -D "$STATE" exec injbox -- "$BB" nc -z -w 1 127.0.0.1 "$PORT" 2>/dev/null
        rc=$?
        set -e
        assert_nonzero "$rc" "" "SBPL/quote injection in --rw path cannot bypass --net=none"
    fi
    "$BB" box -D "$STATE" exec injbox -- "$BB" sh -c "echo safe > '$INJ_DIR/ok.txt'"
    assert_eq "$(cat "$INJ_DIR/ok.txt")" "safe" "weird-char --rw path still works safely"
    "$BB" box -D "$STATE" destroy injbox >/dev/null

    # 6k. Persistent rootless holder + ps + stop + destroy
    "$BB" box -D "$STATE" create holder1 --persist --rw "$RW1" --net=none >/dev/null
    h_desc="$("$BB" box -D "$STATE" describe holder1 --json)"
    assert_contains "$h_desc" '"persist":true' "persistent box reports persist:true"
    # Extract holder_pid
    h_pid="$(printf '%s' "$h_desc" | "$BB" jq -r '.spec.holder_pid // .holder_pid // 0')"
    if [ "$h_pid" -gt 0 ] 2>/dev/null && kill -0 "$h_pid" 2>/dev/null; then
        pass "persistent holder process is alive (pid=$h_pid)"
    else
        fail "persistent holder process not alive (pid=$h_pid)"
    fi

    "$BB" box -D "$STATE" exec holder1 -- "$BB" sh -c "echo held > '$RW1/held.txt'"
    assert_eq "$(cat "$RW1/held.txt")" "held" "exec into persistent holder box works"

    ps_out="$("$BB" box -D "$STATE" ps holder1 --json)"
    assert_contains "$ps_out" '"schema":1' "ps holder1 --json works"

    "$BB" box -D "$STATE" stop holder1 >/dev/null
    "$BB" box -D "$STATE" destroy holder1 >/dev/null
    # Confirm holder_pid is dead
    for _ in 1 2 3 4 5; do
        kill -0 "$h_pid" 2>/dev/null || break
        "$BB" usleep 50000 2>/dev/null || sleep 1
    done
    if [ "$h_pid" -gt 0 ] 2>/dev/null && kill -0 "$h_pid" 2>/dev/null; then
        fail "holder process $h_pid still alive after destroy"
    else
        pass "destroy cleans up persistent holder process"
    fi
fi

# 7. Clean destroy of alpha, beta, gamma
"$BB" box -D "$STATE" destroy alpha >/dev/null
"$BB" box -D "$STATE" destroy beta >/dev/null
"$BB" box -D "$STATE" destroy gamma >/dev/null
final_list="$("$BB" box -D "$STATE" list --json)"
assert_contains "$final_list" '"boxes":[]' "all created boxes destroyed cleanly"

echo ""
echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=$SKIP ==="
[ "$FAIL" -eq 0 ]
