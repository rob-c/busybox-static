#!/usr/bin/env python3
"""Hostile-peer corpus for nc, whois, and proxy.

These three are relays: they move bytes between a local fd and a network
peer, so the peer controls half of every buffer. The corpus drives each
against peers that close instantly, say nothing, flood, or lie.

The invariant is no crash, no hang beyond the cap, no sanitizer text.
Plain nc deliberately never exits while the peer stays connected (stdin
EOF is not a session end -- that is nc semantics, not a wedge), so every
invocation is capped and a kill at the cap counts as a clean refusal:
the invariant is that the process SURVIVED the hostile bytes, not that it
guessed when to leave.
"""
import os
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
TMP = tempfile.mkdtemp(prefix="nc-hostile-")
try:
    sys.stdout.reconfigure(line_buffering=True)
except Exception:
    pass

CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def listener_once(behavior, holder):
    """A TCP listener that accepts one connection and runs `behavior(conn)`."""
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    holder.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(25)
            conn, _ = s.accept()
            behavior(conn)
        except OSError:
            pass
        finally:
            try:
                s.close()
            except OSError:
                pass
    threading.Thread(target=run, daemon=True).start()


def run_cmd(cmd, timeout=6):
    """Run with a hard cap. A kill at the cap is a clean refusal (nc waits
    for the peer by design); sanitizer text in partial stderr still fails."""
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                         stdin=subprocess.DEVNULL)
    out = b""
    err = b""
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


def sane(name, rc, err):
    if rc is not None and (rc < 0 or rc > 128):
        print("FAIL: %s: rc=%s (crash?)" % (name, rc), flush=True)
        return False
    text = err.decode("latin1", "replace")
    if "Sanitizer" in text or "runtime error" in text:
        print("FAIL: %s: sanitizer text: %s" % (name, text[:120]), flush=True)
        return False
    return True


# ------------------------------------------------------------------ nc client

def nc_case(name, behavior):
    def fn():
        holder = []
        listener_once(behavior, holder)
        rc, out, err, capped = run_cmd([BB, "nc", "-w", "4",
                                        "127.0.0.1", str(holder[0])])
        sane("nc-" + name, rc, err)
    fn.__name__ = "nc_" + name
    CASES.append(fn)


nc_case("instant-close", lambda c: c.close())
nc_case("silent-then-close",
        lambda c: (time.sleep(1.5), c.close()))
nc_case("two-meg-single-line",
        lambda c: (c.recv(8), c.sendall(b"Z" * (2 << 20)), c.close()))
nc_case("binary-flood",
        lambda c: (c.recv(8), c.sendall(os.urandom(1 << 20)), c.close()))
nc_case("nul-bytes",
        lambda c: (c.recv(8), c.sendall(b"\x00" * 4096), c.close()))
nc_case("half-close-keeps-reading",
        lambda c: (c.recv(8), c.shutdown(socket.SHUT_WR), c.recv(1), c.close()))
nc_case("cr-lf-flood",
        lambda c: (c.recv(8), c.sendall(b"\r\n" * 8192), c.close()))
nc_case("data-before-anything",
        lambda c: c.sendall(b"EARLY" * 1024))


@case
def nc_z_scan_ports():
    rc, out, err, capped = run_cmd([BB, "nc", "-z", "127.0.0.1", "1"])
    if not sane("nc-z-closed", rc, err):
        return
    if rc == 0:
        print("FAIL: nc -z on a closed port must not report success",
              flush=True)
        return
    holder = []
    listener_once(lambda c: c.close(), holder)
    rc, out, err, capped = run_cmd([BB, "nc", "-z", "-w", "4", "127.0.0.1",
                                    str(holder[0])])
    if not sane("nc-z-open", rc, err):
        return
    if rc != 0:
        print("FAIL: nc -z on a live port should succeed (rc=%s)" % rc,
              flush=True)


@case
def nc_w_timeout_bounded():
    holder = []
    listener_once(lambda c: time.sleep(30), holder)
    t0 = time.time()
    rc, out, err, capped = run_cmd([BB, "nc", "-w", "2", "127.0.0.1",
                                    str(holder[0])], timeout=12)
    sane("nc-w-timeout", rc, err)
    if time.time() - t0 > 10:
        print("FAIL: nc -w 2 did not bound the session", flush=True)


# ------------------------------------------------------------------ nc listen

@case
def nc_listener_hostile_client():
    """nc -l with a client that floods, closes instantly, and sends NULs."""
    port = 24760 + (os.getpid() % 400)          # avoid the last run's corpse
    lpid = subprocess.Popen([BB, "nc", "-l", "-p", str(port)],
                            stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, stdin=subprocess.DEVNULL)
    s = None
    for _ in range(60):
        try:
            s = socket.create_connection(("127.0.0.1", port), timeout=0.3)
            break
        except OSError:
            if lpid.poll() is not None:
                break
            time.sleep(0.05)
    if s is None:
        rc = lpid.poll()
        lpid.terminate()
        sane("nc-listen-start", rc, lpid.stderr.read(1 << 16))
        return
    s.sendall(os.urandom(65536))       # flood before the listener may be ready
    s.sendall(b"\x00" * 1024)
    time.sleep(0.3)
    s.close()
    lpid.terminate()
    try:
        lpid.wait(timeout=5)
    except subprocess.TimeoutExpired:
        lpid.kill()
        print("FAIL: nc -l wedged after a hostile client", flush=True)
        return
    err = lpid.stderr.read(1 << 20)
    if b"Sanitizer" in err or b"runtime error" in err:
        print("FAIL: sanitizer text from nc -l: %s" % err[:120], flush=True)


# ------------------------------------------------------------------ whois

def whois_case(name, behavior):
    def fn():
        holder = []
        listener_once(behavior, holder)
        rc, out, err, capped = run_cmd([BB, "whois", "example.test",
                                        "127.0.0.1:%d" % holder[0]],
                                       timeout=8)
        sane("whois-" + name, rc, err)
    fn.__name__ = "whois_" + name
    CASES.append(fn)


whois_case("instant-close", lambda c: c.close())
whois_case("one-meg-reply",
           lambda c: (c.recv(64), c.sendall(b"R" * (1 << 20)), c.close()))
whois_case("nul-and-binary",
           lambda c: (c.recv(64), c.sendall(os.urandom(8192)), c.close()))
whois_case("close-without-reading", lambda c: c.close())


# ------------------------------------------------------------------ proxy

def proxy_case(name, backend_behavior):
    def fn():
        bport = 24770 + (os.getpid() % 400)
        holder = []
        listener_once(backend_behavior, holder)
        errpath = os.path.join(TMP, "proxy-%s.err" % name)
        errf = open(errpath, "wb")
        p = subprocess.Popen([BB, "proxy", "-L", os.path.join(TMP, "px.log"),
                              "-t", "5", "127.0.0.1:0",
                              "127.0.0.1:%d" % bport],
                             stdout=subprocess.PIPE, stderr=errf,
                             stdin=subprocess.DEVNULL)

        def read_err():
            errf.close()
            with open(errpath, "rb") as f:
                return f.read()
        port = None
        buf = b""
        for _ in range(80):
            if p.poll() is not None:
                break
            r, _, _ = select.select([p.stdout], [], [], 0.05)
            if r:
                b_ = os.read(p.stdout.fileno(), 256)
                if b_:
                    buf += b_
                    if b"\n" in buf:
                        try:
                            port = int(buf.split(b"\n")[0].strip())
                        except ValueError:
                            port = None
                        if port:
                            break
            time.sleep(0.02)
        if not port:
            rc = p.poll()
            p.terminate()
            try:
                p.wait(timeout=5)
            except subprocess.TimeoutExpired:
                p.kill()
            sane("proxy-" + name, 0 if rc is None else rc, read_err())
            return
        try:
            s = socket.create_connection(("127.0.0.1", port), timeout=3)
            s.sendall(b"ping\n")
            try:
                s.recv(4096)
            except OSError:
                pass
            s.close()
        except OSError:
            pass
        time.sleep(0.3)
        rc = p.poll()
        if rc is not None:
            print("FAIL: proxy-%s: listener died (rc=%s) after a hostile "
                  "backend" % (name, rc), flush=True)
            return
        p.terminate()
        try:
            p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            p.kill()
            print("FAIL: proxy-%s: wedged" % name, flush=True)
            return
        if not sane("proxy-" + name, 0, read_err()):
            return
    fn.__name__ = "proxy_" + name
    CASES.append(fn)


proxy_case("backend-instant-close", lambda c: c.close())
proxy_case("backend-binary-junk",
           lambda c: (c.recv(64), c.sendall(os.urandom(65536)), c.close()))
proxy_case("backend-silent",
           lambda c: (c.recv(64), time.sleep(4), c.close()))
proxy_case("backend-huge-line",
           lambda c: (c.recv(1), c.sendall(b"Q" * (4 << 20)), c.close()))


def main():
    fails = 0
    for fn in CASES:
        try:
            fn()
        except AssertionError as e:
            print("FAIL: %s: %s" % (fn.__name__, e), flush=True)
            fails += 1
        except OSError as e:
            print("FAIL: %s: OSError %s" % (fn.__name__, e), flush=True)
            fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("nc-hostile: %d cases, %d failed" % (len(CASES), fails),
          flush=True)
    sys.exit(1 if fails else 0)


main()
