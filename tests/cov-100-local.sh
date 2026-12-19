#!/usr/bin/env bash
# tests/cov-100-local.sh - coverage for the locally-testable applets that the
# gate reports as thin: demangle, bininfo, wg, tree (+ run/pscan edges).
#
# Every case here is deterministic and needs no network peer, which is why it
# belongs in the fast suite rather than the net-* ones.
#
# Usage: bash tests/cov-100-local.sh [path/to/busybox]
set -u

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing binary: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

T="$(mktemp -d)"
trap 'chmod -R u+rwX "$T" 2>/dev/null; rm -rf "$T"' EXIT

PASS=0
FAIL=0
ck() { # ck NAME GOT WANT
	if [[ "$2" == "$3" ]]; then PASS=$((PASS + 1)); else
		printf 'FAIL %-42s want [%s] got [%s]\n' "$1" "$3" "$2" >&2
		FAIL=$((FAIL + 1))
	fi
}
ckc() { # ckc NAME HAYSTACK NEEDLE
	case "$2" in *"$3"*) PASS=$((PASS + 1)) ;; *)
		printf 'FAIL %-42s missing [%s] in [%.80s]\n' "$1" "$3" "$2" >&2
		FAIL=$((FAIL + 1)) ;; esac
}
ckn() { # ckn NAME HAYSTACK NEEDLE
	case "$2" in *"$3"*) printf 'FAIL %-42s unexpected [%s]\n' "$1" "$3" >&2
		FAIL=$((FAIL + 1)) ;; *) PASS=$((PASS + 1)) ;; esac
}

# ---------------------------------------------------------------- demangle
out="$("$BB" demangle _ZN3foo3barEv _Z1fv plain)"
ck "itanium-class-method" "$(printf '%s\n' "$out" | sed -n 1p)" "foo::bar"
ck "itanium-plain-fn" "$(printf '%s\n' "$out" | sed -n 2p)" "f(void)"
ck "non-mangled-passthrough" "$(printf '%s\n' "$out" | sed -n 3p)" "plain"

out="$("$BB" demangle '_ZN4core3fmt3num3imp7fmt_u6417h9e0d5e4c6d1e2f3aE')"
ck "rust-v0-ish" "$out" "core::fmt::num::imp::fmt_u64"

out="$(printf '_ZN3foo3barEv\n_Z3bazv\n' | "$BB" demangle)"
ck "stdin-mode-lines" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "2"

out="$(printf 'plain\n' | "$BB" demangle -q)"; rc=$?
ck "quiet-drops-unchanged" "$out" ""
ck "quiet-exit" "$rc" "0"

out="$("$BB" demangle '_Z' 'x'); rc=$?"
ck "garbage-passes-through" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "2"
ck "garbage-exit" "$rc" "0"

# empty stdin is "nothing could be read"
printf '' | "$BB" demangle >/dev/null 2>&1; rc=$?
ck "empty-stdin-exit" "$rc" "1"

# ---------------------------------------------------------------- bininfo
out="$("$BB" bininfo -h "$BB" 2>&1)"
ckc "bininfo-header-format" "$out" "filetype="
ckc "bininfo-header-bits" "$out" "64 arm"

out="$("$BB" bininfo -h -F json "$BB" 2>&1)"
ckc "bininfo-json-schema" "$out" '"schema":1'
ckc "bininfo-json-format" "$out" '"format":"macho"'

out="$("$BB" bininfo -S "$BB" 2>&1)"
ckc "bininfo-segments" "$out" "SEGMENT __TEXT"

out="$("$BB" bininfo -s "$BB" 2>&1 | head -1)"
ckc "bininfo-symbols-mode" "$out" "SEGMENT"

out="$("$BB" bininfo -a -m 4096 "$BB" 2>&1 | head -1)"
ckc "bininfo-all-bounded" "$out" "SEGMENT"

printf 'definitely not an executable\n' > "$T/noelf"
"$BB" bininfo -h "$T/noelf" >/dev/null 2>"$T/err"; rc=$?
ck "bininfo-bad-magic-exit" "$rc" "1"
ckc "bininfo-bad-magic-msg" "$(cat "$T/err")" "not an ELF, PE or Mach-O"

"$BB" bininfo -h "$T/missing-file" >/dev/null 2>&1; rc=$?
ck "bininfo-missing-exit" "$rc" "1"

# ---------------------------------------------------------------- wg
k="$("$BB" wg genkey)"
ck "wg-genkey-length" "${#k}" "44"
ckc "wg-genkey-b64" "$k" "="
p="$(printf '%s\n' "$k" | "$BB" wg pubkey)"
ck "wg-pubkey-length" "${#p}" "44"
[[ "$p" != "$k" ]] && PASS=$((PASS + 1)) || { printf 'FAIL %-42s pubkey == privkey\n' "wg-pubkey-differs" >&2; FAIL=$((FAIL + 1)); }
s="$("$BB" wg genpsk)"
ck "wg-genpsk-length" "${#s}" "44"

"$BB" wg nonsense >/dev/null 2>&1; rc=$?
[[ "$rc" -ne 0 ]] && PASS=$((PASS + 1)) || { printf 'FAIL %-42s rc=0\n' "wg-bad-subcommand" >&2; FAIL=$((FAIL + 1)); }

# ---------------------------------------------------------------- tree
mkdir -p "$T/tt/sub"
printf 'x\n' > "$T/tt/a.txt"
printf 'y\n' > "$T/tt/sub/b.txt"
printf 'z\n' > "$T/tt/.hidden"

out="$("$BB" tree -L 1 "$T/tt")"
ckc "tree-report" "$out" "1 directories, 1 files"
ckc "tree-root-line" "$out" "$T/tt"
ckn "tree-hidden-skipped" "$out" ".hidden"

out="$("$BB" tree -a -L 1 "$T/tt")"
ckc "tree-all-shows-hidden" "$out" ".hidden"

out="$("$BB" tree -d -L 2 "$T/tt")"
ckn "tree-dirs-only-no-files" "$out" "a.txt"
ckc "tree-dirs-only-has-sub" "$out" "sub"

out="$("$BB" tree -L 2 -I '*.txt' "$T/tt")"
ckc "tree-ignore-pattern" "$out" "0 files"

out="$("$BB" tree -J -L 1 "$T/tt")"
ckc "tree-json-type" "$out" '"type":"directory"'
ckc "tree-json-report" "$out" '"type":"report"'

out="$("$BB" tree --noreport -L 1 "$T/tt")"
ckn "tree-noreport" "$out" "directories,"

out="$("$BB" tree --perms -L 1 "$T/tt" 2>&1)"
ckc "tree-perms-mode" "$out" "drwx"

out="$("$BB" tree --structs stat 2>&1)"
ckc "tree-structs-sizeof" "$out" "sizeof="
ckc "tree-structs-field" "$out" "st_mode"

out="$("$BB" tree --structs dirent -J 2>&1)"
ckc "tree-structs-json" "$out" "dirent"

out="$("$BB" tree /nonexistent-redteam-dir 2>&1)"
ckc "tree-missing-dir" "$out" "[error opening dir]"

# ---------------------------------------------------------------- pscan/run edges (local, no peer)
# NOTE: "-p N" is a MINIMUM port, not a single port (usage: "Min port OR port
# list/ranges"), so a single number scans everything above it. Use an explicit
# range when the test needs a port that is certainly closed.
"$BB" pscan -p 60000-60002 -t 200 127.0.0.1 >/dev/null 2>&1; rc=$?
ck "pscan-closed-range-exit" "$rc" "0"

out="$("$BB" pscan -J -p 60000-60002 -t 200 127.0.0.1 2>&1)"
ckn "pscan-json-no-open" "$out" '"state":"open"'

"$BB" pscan --bogus 127.0.0.1 >/dev/null 2>&1; rc=$?
[[ "$rc" -ne 0 ]] && PASS=$((PASS + 1)) || { printf 'FAIL %-42s rc=0\n' "pscan-bad-option" >&2; FAIL=$((FAIL + 1)); }

out="$("$BB" run -q -- /bin/sh -c 'printf ok')"
ck "run-quiet-stdout" "$out" "ok"

out="$("$BB" run -J -- /bin/sh -c 'printf hi' 2>/dev/null | head -c 1)"
ck "run-json-object" "$out" "{"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
