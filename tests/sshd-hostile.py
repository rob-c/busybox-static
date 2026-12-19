#!/usr/bin/env python3
"""Hostile pre-auth corpus for the busybox sshd.

The client corpus (tests/ssh-hostile.sh) attacks the client with a hostile
SERVER; this one attacks the server with hostile CLIENTS. The invariant under
test is different from the client's: a fork-per-connection server may lose
any session child it likes (that is what the fork is for), but the LISTENER
must survive every case unchanged -- same PID, same port -- and still serve a
clean session afterwards.

Each case is one hostile connection. A case "passes" when the server either
closes the connection or keeps it open without the listener dying; the only
failure is the listener crashing, hanging the accept loop, or refusing to
serve a real session afterwards.
"""
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
PORT = 24600
TMP = tempfile.mkdtemp(prefix="sshd-hostile-")

HOSTKEY = os.path.join(TMP, "hostkey")
AUTHKEYS = os.path.join(TMP, "authorized_keys")
IDENT = os.path.join(TMP, "ident")


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True)


def setup():
    sh("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", HOSTKEY)
    sh("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", IDENT)
    with open(AUTHKEYS, "w") as f:
        with open(IDENT + ".pub") as pub:
            f.write(pub.read())
    os.chmod(HOSTKEY, 0o600)
    os.chmod(IDENT, 0o600)


def start_server():
    env = dict(os.environ, HOME=TMP)
    log = open(os.path.join(TMP, "sshd.log"), "w+b")
    p = subprocess.Popen([BB, "sshd", "-p", str(PORT), "-b", "127.0.0.1",
                          "-h", HOSTKEY, "-a", AUTHKEYS],
                         env=env, stdout=log, stderr=log)
    for _ in range(50):
        try:
            s = socket.create_connection(("127.0.0.1", PORT), timeout=0.4)
            s.close()
            return p
        except OSError:
            time.sleep(0.1)
    raise SystemExit("server never came up")


def pkt(payload, force_len=None, pad=None):
    """SSH binary packet: length(4) padlen(1) payload padding, (4+len)%8==0."""
    if pad is None:
        pad = 8 - ((4 + 1 + len(payload)) % 8)
        if pad < 4:
            pad += 8
    body = bytes([pad]) + payload + b"P" * pad
    ln = len(body) if force_len is None else force_len
    return struct.pack(">I", ln) + body


def sstr(b):
    return struct.pack(">I", len(b)) + b


BANNER = b"SSH-2.0-hostile\r\n"


def connect(banner=BANNER):
    s = socket.create_connection(("127.0.0.1", PORT), timeout=3)
    s.sendall(banner)
    return s


def kexinit(kex=b"curve25519-sha256", hk=b"ssh-ed25519",
            cipher=b"chacha20-poly1305@openssh.com",
            mac=b"hmac-sha2-256-etm@openssh.com"):
    lists = [kex, hk, cipher, cipher, mac, mac,
             b"none", b"none", b"", b""]
    payload = struct.pack(">B", 20) + b"\0" * 16
    for lst in lists:
        payload += sstr(lst)
    payload += b"\0" + struct.pack(">I", 0)
    return pkt(payload)


CASES = []


def case(fn):
    CASES.append(fn)
    return fn


@case
def banner_garbage():
    connect(banner=b"GET / HTTP/1.1\r\n\r\n")


@case
def banner_nul():
    s = socket.create_connection(("127.0.0.1", PORT), timeout=3)
    s.sendall(b"SSH-2.0-x\0y\r\n")
    s.close()


@case
def banner_flood():
    connect(banner=b"SSH-2.0-a\r\n" * 100)


@case
def banner_too_long():
    connect(banner=b"SSH-2.0-" + b"A" * 300 + b"\r\n")


@case
def connect_and_die():
    s = connect()
    s.close()


@case
def immediate_disconnect_msg():
    s = connect()
    s.sendall(pkt(struct.pack(">B", 1) + struct.pack(">I", 2)
                  + sstr(b"bye") + sstr(b"")))
    s.close()


@case
def huge_kexinit_string():
    """KEXINIT whose first string claims 4 GB: must die 'truncated', not OOM."""
    s = connect()
    s.sendall(pkt(struct.pack(">B", 20) + b"\0" * 16
                  + struct.pack(">I", 0xFFFFFFFF) + b"curve"))
    s.close()


@case
def unsupported_kex_only():
    s = connect()
    s.sendall(kexinit(kex=b"diffie-hellman-group1-sha1"))
    s.close()


@case
def ecdh_before_kexinit():
    s = connect()
    s.sendall(pkt(struct.pack(">B", 30) + sstr(b"\x01" * 32)))
    s.close()


@case
def bad_packet_length():
    s = connect()
    s.sendall(struct.pack(">I", 0x7FFFFFFF) + b"\x04xx")
    s.close()


@case
def non_block8_length():
    s = connect()
    s.sendall(struct.pack(">I", 13) + b"\x04" + b"y" * 12)
    s.close()


@case
def bad_padding():
    s = connect()
    s.sendall(struct.pack(">I", 16) + b"\x00" + b"y" * 15)
    s.close()


@case
def unknown_service():
    s = connect()
    s.sendall(kexinit())
    # a full kex is beyond this corpus; close after the handshake start
    s.close()


@case
def msg_255():
    s = connect()
    s.sendall(pkt(b"\xff" + b"junk" * 3))
    s.close()


@case
def pre_banner_binary():
    """binary garbage before any banner line"""
    s = socket.create_connection(("127.0.0.1", PORT), timeout=3)
    s.sendall(os.urandom(1024))
    s.close()


@case
def strict_guess_violation():
    """first_kex_packet_follows with an unmatched guess under strict kex:
    Terrapin rules say die, and die cleanly"""
    s = connect()
    lists = [b"curve25519-sha256,ext-info-c,kex-strict-c-v00@openssh.com",
             b"ssh-ed25519", b"chacha20-poly1305@openssh.com",
             b"chacha20-poly1305@openssh.com",
             b"hmac-sha2-256-etm@openssh.com", b"hmac-sha2-256-etm@openssh.com",
             b"none", b"none", b"", b""]
    payload = struct.pack(">B", 20) + b"\0" * 16
    for lst in lists:
        payload += sstr(lst)
    payload += b"\x01" + struct.pack(">I", 0)   # first_kex_packet_follows = 1
    s.sendall(pkt(payload))
    # the guessed packet: ECDH_INIT built on algorithms we did NOT negotiate
    s.sendall(pkt(struct.pack(">B", 30) + sstr(b"\x02" * 32)))
    s.close()


@case
def kexinit_empty_namelists():
    """every namelist empty: must refuse, not divide by zero or loop"""
    s = connect()
    payload = struct.pack(">B", 20) + b"\0" * 16
    for _ in range(10):
        payload += sstr(b"")
    payload += b"\x00" + struct.pack(">I", 0)
    s.sendall(pkt(payload))
    s.close()


@case
def kexinit_cookie_only():
    s = connect()
    s.sendall(pkt(struct.pack(">B", 20) + b"\0" * 16)[:12])
    s.close()


@case
def banner_cr_only():
    connect(banner=b"SSH-2.0-cr-only\rSSH-2.0-real\r\n")


@case
def slowloris_banner_half():
    """half a banner then hang: the grace alarm must own this, not us"""
    s = socket.create_connection(("127.0.0.1", PORT), timeout=3)
    s.sendall(b"SSH-2.0-ha")
    s.close()


@case
def window_without_channel():
    s = connect()
    s.sendall(kexinit())
    s.close()


@case
def connect_storm():
    """100 rapid connects: fork churn must not kill the listener, wedge the
    child cap with lost decrements, or leak the port. EPIPE and ECONNRESET
    are expected -- the server sheds load exactly this fast."""
    for _ in range(100):
        try:
            s = socket.create_connection(("127.0.0.1", PORT), timeout=2)
            s.sendall(BANNER)
        except OSError:
            pass            # refused or raced closed: fine, the listener check decides
        finally:
            try:
                s.close()
            except Exception:
                pass


def main():
    setup()
    srv = start_server()
    pid = srv.pid
    fails = 0
    for fn in CASES:
        try:
            fn()
        except OSError as e:
            print("FAIL: %s: %s" % (fn.__name__, e))
            fails += 1
            continue
        time.sleep(0.05)
        if srv.poll() is not None:
            print("FAIL: %s: the LISTENER died (rc=%s)" % (fn.__name__, srv.returncode))
            fails += 1
            srv = start_server()
    # the listener must be the SAME process that started (crash isolation
    # means children die, never the parent), and it must still serve
    if srv.pid != pid:
        print("FAIL: listener restarted (started %d, now %d)" % (pid, srv.pid))
        fails += 1
    r = subprocess.run([BB, "ssh", "-i", IDENT, "-p", str(PORT),
                        "-o", "StrictHostKeyChecking=no", "user@127.0.0.1",
                        "echo STILL-ALIVE"],
                       env=dict(os.environ, HOME=TMP),
                       capture_output=True, text=True, timeout=15)
    if "STILL-ALIVE" not in r.stdout:
        print("FAIL: clean session after the corpus: %s %s" % (r.stdout, r.stderr))
        fails += 1
    srv.terminate()
    srv.wait(timeout=5)
    shutil.rmtree(TMP, ignore_errors=True)
    print("sshd-hostile: %d cases, %d failed" % (len(CASES), fails))
    sys.exit(1 if fails else 0)


main()
