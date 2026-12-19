#!/bin/bash
# Hostile-peer corpus: every pre-auth parser gets malformed input and the client
# must refuse it cleanly. A crash, a signal death, or any sanitizer text is a
# failure. Catches the class of bug that looks fine against a well-behaved
# server: bad packet lengths, huge string lengths, bad padding, truncated
# messages, an early NEWKEYS, oversized banners.
#
# Skips (does not fail) when python3 is absent.
set -euo pipefail

BB="${1:-dist/darwin-arm64/bin/busybox}"
[[ -x "$BB" ]] || { echo "missing busybox: $BB" >&2; exit 2; }
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"

command -v python3 >/dev/null 2>&1 || { echo "ssh-hostile: SKIP (no python3)"; exit 0; }

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT
mkdir -p "$TMP/home"
ssh-keygen -q -t ecdsa -b 256 -m PEM -f "$TMP/key" -N ''
openssl ec -in "$TMP/key" -outform DER -out "$TMP/key.der" 2>/dev/null

python3 - "$BB" "$TMP" <<'PYEOF'
"""A deliberately hostile SSH peer: for each case, speak the banner then send one
malformed packet and record what the client does."""
import socket, struct, sys, subprocess, os, time

BB = sys.argv[1]
TMP = sys.argv[2]

def pkt(payload, force_len=None, pad=None):
    """SSH binary packet: length(4) padlen(1) payload padding, 4+len %% 8 == 0."""
    if pad is None:
        pad = 8 - ((4 + 1 + len(payload)) % 8)
        if pad < 4: pad += 8
    body = bytes([pad]) + payload + b"P" * pad
    ln = len(body) if force_len is None else force_len
    return struct.pack(">I", ln) + body

BANNER = b"SSH-2.0-hostile\r\n"

def kexinit(first_str_len=None, nlists=10, extra=b""):
    p = bytes([20]) + b"A" * 16
    if first_str_len is not None:
        p += struct.pack(">I", first_str_len) + b"curve25519-sha256"
        return p
    for i in range(nlists):
        name = b"curve25519-sha256" if i == 0 else b"x"
        p += struct.pack(">I", len(name)) + name
    return p + extra

CASES = {
    "string-length-4G":      lambda: pkt(kexinit(first_str_len=0xFFFFFFF8)),
    "string-length-0x7fffffff": lambda: pkt(kexinit(first_str_len=0x7FFFFFFF)),
    "string-length-max":     lambda: pkt(kexinit(first_str_len=0xFFFFFFFF)),
    "kexinit-truncated-cookie": lambda: pkt(bytes([20]) + b"A" * 8),
    "kexinit-no-namelists":  lambda: pkt(bytes([20]) + b"A" * 16),
    "kexinit-9-namelists":   lambda: pkt(kexinit(nlists=9)),
    "kexinit-cookie-only-len": lambda: pkt(bytes([20]) + b"A" * 16 + b"\x00\x00\x00"),
    "packet-length-zero":    lambda: struct.pack(">I", 0),
    "packet-length-huge":    lambda: struct.pack(">I", 0xFFFFFFFF),
    "packet-length-overmax": lambda: struct.pack(">I", 200000),
    "padlen-zero":           lambda: pkt(bytes([20]) + b"A" * 16, pad=0),
    "padlen-255":            lambda: (struct.pack(">I", 12) + bytes([255]) + b"A" * 11),
    "pad-equals-len":        lambda: (struct.pack(">I", 5) + bytes([5]) + b"AAAA"),
    "kex-reply-short":       lambda: pkt(bytes([31])),
    "kex-reply-huge-blob":   lambda: pkt(bytes([31]) + struct.pack(">I", 0xFFFFFF00)),
    "kex-reply-bad-strings": lambda: pkt(bytes([31]) + struct.pack(">I", 2) + b"Oh" + struct.pack(">I", 0xFFFF)),
    "unknown-msg-255":       lambda: pkt(bytes([255])),
    "msg-0":                 lambda: pkt(bytes([0])),
    "disconnect-truncated":  lambda: pkt(bytes([1]) + b"\x00\x00"),
    "newkeys-early":         lambda: pkt(bytes([21])),
    "empty-payload":         lambda: pkt(b""),
    "banner-huge":           lambda: b"X" * 60000 + b"\r\n",
    "banner-no-newline":     lambda: b"SSH-2.0-nonl",
    "banner-1.99":           lambda: b"SSH-1.99-weird\r\n",
}

def run_case(name, maker):
    port = 20000 + (hash(name) % 20000)
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port)); s.listen(1); s.settimeout(10)
    data = maker()
    def serve():
        try:
            c, _ = s.accept()
            if name.startswith("banner"):
                c.sendall(data)
            else:
                c.sendall(BANNER)
                c.sendall(data)
            time.sleep(0.2)
            c.close()
        except Exception:
            pass
        finally:
            s.close()
    import threading
    t = threading.Thread(target=serve, daemon=True); t.start()
    env = dict(os.environ, HOME=TMP + "/home")
    p = subprocess.run([BB, "ssh", "-i", TMP + "/key.der", "-o", "StrictHostKeyChecking=no",
                        "-p", str(port), "127.0.0.1", "x"],
                       capture_output=True, timeout=20, env=env)
    out = (p.stdout + p.stderr).decode("utf-8", "replace")
    return p.returncode, out

bad = 0
for name, maker in CASES.items():
    try:
        rc, out = run_case(name, maker)
    except subprocess.TimeoutExpired:
        print(f"FAIL: {name}: hang"); bad += 1; continue
    except Exception as e:
        print(f"FAIL: {name}: harness error {e}"); bad += 1; continue
    crash = rc < 0 or rc >= 128
    san = any(k in out for k in ("Sanitizer", "SIGSEGV", "SIGBUS", "out of bounds", "heap-buffer"))
    if name == "unknown-msg-255" and rc != 0 and "unexpected message 255" not in out:
        bad += 1
        print(f"FAIL: {name}: pre-kex unknown message was not refused fail-closed: {out.strip()[-100:]}")
    if crash or san:
        bad += 1
        print(f"FAIL: {name}: rc={rc} crash={crash} memory_error={san}: {out.strip()[:120]}")
    elif rc == 0:
        bad += 1
        print(f"FAIL: {name}: accepted hostile input (exit 0)")
print(f"\nhostile corpus: {len(CASES) - bad} of {len(CASES)} cases refused cleanly")
sys.exit(1 if bad else 0)
PYEOF

