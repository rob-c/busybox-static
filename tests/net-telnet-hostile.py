#!/usr/bin/env python3
"""Hostile-server corpus for telnet.

telnet runs a byte-level option-negotiation state machine over whatever
the server sends: IAC WILL/WONT/DO/DONT, subnegotiations opened with IAC SB
and closed with IAC SE, escaping, and 256 possible option numbers. The
corpus drives the state machine with everything that can confuse it --
storms, unterminated subnegotiations, nested IACs, unknown commands --
and the invariant is that telnet reaches the server's EOF cleanly: no
crash, no wedge, no sanitizer text, and the process exits.
"""
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="telnet-hostile-")
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240

CASES = []


def case(name, payload):
    CASES.append((name, payload))
    return name


def run_telnet(port, timeout=10):
    p = subprocess.Popen([BB, "telnet", "127.0.0.1", str(port)],
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                         stdin=subprocess.DEVNULL)
    out = err = b""
    try:
        out, err = p.communicate(input=b"", timeout=timeout)
        return p.returncode, out, err, False
    except subprocess.TimeoutExpired:
        p.kill()
        try:
            out, err = p.communicate(timeout=5)
        except Exception:
            pass
        return None, out, err, True


def server_for(payload, holder):
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    holder.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(25)
            c, _ = s.accept()
            try:
                c.recv(64)          # swallow whatever telnet says first
            except OSError:
                pass
            if payload:
                try:
                    c.sendall(payload)
                except OSError:
                    pass
            time.sleep(0.2)
            c.close()
        except OSError:
            pass
        finally:
            s.close()
    threading.Thread(target=run, daemon=True).start()


def iac(*args):
    return bytes([IAC] + list(args))


case("plain-text-only", b"hello telnet\r\n")
case("iac-will-all-options", b"".join(iac(WILL, o) for o in range(256)))
case("iac-do-all-options", b"".join(iac(DO, o) for o in range(256)))
case("iac-dont-wont-storm",
     b"".join(iac(v, o) for v in (DONT, WONT) for o in range(0, 256, 3)))
case("unterminated-sb-255-bytes", iac(SB, 24) + b"T" * 600 + b"never seen")
case("unterminated-sb-exact-boundary",
     iac(SB, 24) + b"T" * 254 + iac(SB, 24) + b"T" * 300)
case("sb-with-iac-iac-escape",
     iac(SB, 24) + b"A" * 10 + iac(IAC) + b"B" * 10 + iac(SE))
case("nested-sb", iac(SB, 24) + b"X" * 5 + iac(SB, 24) + b"Y" * 5 + iac(SE))
case("iac-flood-no-verb", bytes([IAC]) * 10000)
case("iac-unknown-commands",
     b"".join(iac(c, 1) for c in (0, 200, 201, 236, 237, 239)))
case("sb-terminal-type-garbage",
     iac(SB, 24) + bytes(range(1, 200)) + iac(SE))
case("iac-se-alone", iac(SE) * 500)
case("iac-in-data-stream", b"AAA" + iac(WILL, 1) + b"BBB" + iac(IAC) + b"CCC")
case("big-binary-after-negotiation",
     iac(WILL, 0) + os.urandom(65536) + iac(WONT, 0))
case("one-meg-line", b"M" * (1 << 20))
case("nul-flood", b"\x00" * 32768)
case("crlf-storm", b"\r\n" * 8192)
case("negotiate-then-close-instantly", iac(WILL, 3) + iac(DO, 1))
case("all-bytes-once", bytes(range(256)) * 4)
case("huge-subneg-loop",
     (iac(SB, 24) + b"Z" * 200 + iac(SE)) * 200)


def main():
    fails = 0
    for name, payload in CASES:
        holder = []
        server_for(payload, holder)
        rc, out, err, capped = run_telnet(holder[0])
        text = err.decode("latin1", "replace")
        if "Sanitizer" in text or "runtime error" in text:
            print("FAIL: %s: sanitizer text: %s" % (name, text[:120]))
            fails += 1
            continue
        if rc is not None and (rc < 0 or rc > 128):
            print("FAIL: %s: rc=%s (crash?)" % (name, rc))
            fails += 1
            continue
        if capped:
            # the server side always closes, so telnet must reach EOF by
            # itself; a kill at the cap is a wedge
            print("FAIL: %s: telnet WEDGED (never exited)" % name)
            fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("telnet-hostile: %d cases, %d failed" % (len(CASES), fails),
          flush=True)
    sys.exit(1 if fails else 0)


main()
