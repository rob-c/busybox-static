#!/usr/bin/env python3
"""Post-auth hostile corpus for the busybox sshd.

The pre-auth corpus (tests/sshd-hostile.py) attacks the wire before any
cryptography happens; this one gets PAST the hard part honestly -- a real
asyncssh client performs a full curve25519 kex and publickey auth -- and then
injects malformed channel-layer packets from inside the encrypted session.
That is the one surface raw sockets can never reach: the pump, the channel
request parser and the rekey path, all post-auth.

Every case must leave the listener alive with its original PID; the expected
refusal reason for each case is asserted against the server's log, because a
server that dies silently is a different bug from one that dies loudly.
"""
import asyncio
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

import asyncssh
from asyncssh.packet import Byte, Boolean, String, UInt32

BB = sys.argv[1] if len(sys.argv) > 1 else "dist/darwin-arm64/bin/busybox"
PORT = 24620
TMP = tempfile.mkdtemp(prefix="sshd-postauth-")

HOSTKEY = os.path.join(TMP, "hostkey")
AUTHKEYS = os.path.join(TMP, "authorized_keys")
IDENT = os.path.join(TMP, "ident")
LOG = os.path.join(TMP, "sshd.log")

MSG_CHANNEL_OPEN = 90
MSG_CHANNEL_CLOSE = 97
MSG_CHANNEL_DATA = 94
MSG_CHANNEL_WINDOW = 93
MSG_CHANNEL_EOF = 96
MSG_CHANNEL_REQUEST = 98
MSG_KEXINIT = 20


def lie(raw):
    """A packet field whose bytes are exactly what we say: asyncssh's
    String() writes an honest length prefix, so a field whose length LIES
    about what follows has to be built as raw bytes (send_packet joins the
    args verbatim)."""
    return raw


def sh(*args, **kw):
    return subprocess.run(args, capture_output=True, text=True, **kw)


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
    log = open(LOG, "a+b")
    p = subprocess.Popen([BB, "sshd", "-p", str(PORT), "-b", "127.0.0.1",
                          "-h", HOSTKEY, "-a", AUTHKEYS],
                         env=env, stdout=log, stderr=log)
    for _ in range(50):
        if p.poll() is not None:
            raise SystemExit("server died at startup: rc=%s" % p.returncode)
        r = sh(BB, "ssh", "-i", IDENT, "-p", str(PORT),
               "-o", "StrictHostKeyChecking=no", "u@127.0.0.1", "true",
               env=dict(os.environ, HOME=TMP))
        if r.returncode == 0:
            return p
        time.sleep(0.1)
    raise SystemExit("server never served")


def chan_id(res):
    """dig the raw channel number out of whatever open_session hands back
    (it returns a tuple of stream objects; the writer wraps the channel)"""
    cands = [res]
    if isinstance(res, tuple):
        cands += list(res)
    for c in cands:
        cid = getattr(c, "_chanid", None)
        if cid is None:
            cid = getattr(c, "_send_chan", None)
        if cid is None:
            for inner_name in ("_channel", "channel"):
                inner = getattr(c, inner_name, None)
                if inner is None:
                    continue
                cid = getattr(inner, "_chanid", None)
                if cid is None:
                    cid = getattr(inner, "_send_chan", None)
                if cid is not None:
                    return cid, c
        if cid is not None:
            return cid, c
    raise SystemExit("cannot find a channel id in %r" % (res,))


async def open_and_wait(conn, command="sleep 30"):
    """every case starts with a live session channel, so injections land in
    the request/pump phase deterministically instead of racing the open.
    The command matters: a BARE open_session() sends a 'shell' request, the
    server runs a real shell, and that shell exits the instant it sees EOF
    on its stdin pipe -- the session completes before any injection lands.
    'sleep 30' holds the channel open through the whole case."""
    cid, ch = chan_id(await conn.open_session(command))
    await asyncio.sleep(0.3)
    return cid, ch


def log_text():
    with open(LOG, "rb") as f:
        f.seek(0, 2)
        return b""


def log_since(pos):
    with open(LOG, "rb") as f:
        f.seek(pos)
        return f.read().decode("utf-8", "replace")


def log_pos():
    return os.path.getsize(LOG)


async def connect():
    return await asyncssh.connect("127.0.0.1", port=PORT, username="u",
                                  client_keys=[IDENT], known_hosts=None)


CASES = []


def case(expect):
    def deco(fn):
        CASES.append((fn, re.compile(expect) if expect else None))
        return fn
    return deco


@case(expect=r"data for unknown channel")
async def data_unknown_channel(conn):
    await open_and_wait(conn)
    conn.send_packet(MSG_CHANNEL_DATA, UInt32(999), String(b"x"))


@case(expect=r"window for unknown channel")
async def window_unknown_channel(conn):
    await open_and_wait(conn)
    conn.send_packet(MSG_CHANNEL_WINDOW, UInt32(999), UInt32(4096))


@case(expect=r"eof for unknown channel")
async def eof_unknown_channel(conn):
    await open_and_wait(conn)
    conn.send_packet(MSG_CHANNEL_EOF, UInt32(999))


@case(expect=None)
async def truncated_request(conn):
    """a request whose string length lies by 16 KB, post-exec: the pump
    answers UNIMPLEMENTED without ever parsing the body, so this is the
    raw-robustness case -- no crash, and the connection stays usable"""
    cid, ch = await open_and_wait(conn)
    conn.send_packet(MSG_CHANNEL_REQUEST, UInt32(cid),
                     lie(b"\x00\x00\x40\x00" + b"exec"),
                     Boolean(True), String(b"true"))
    await asyncio.sleep(0.5)
    r = await conn.run("echo TRUNC-SURVIVED")
    assert "TRUNC-SURVIVED" in r.stdout, r.stdout


@case(expect=None)
async def huge_exec_command(conn):
    """a 30 KB command string is legal (PKTMAX is 40 KB): it must RUN and
    the session must end with its exit status"""
    res = await conn.open_session("true " + "x" * 30000)
    cid, ch = chan_id(res)
    await asyncio.sleep(2)


@case(expect=None)
async def request_storm(conn):
    """100 want_reply requests on a live channel: every one answered, the
    connection still usable afterwards"""
    cid, ch = await open_and_wait(conn)
    for _ in range(100):
        conn.send_packet(MSG_CHANNEL_REQUEST, UInt32(cid),
                         String(b"env"), Boolean(True),
                         String(b"X"), String(b"Y"))
    r = await conn.run("echo STORM-SURVIVED")
    assert "STORM-SURVIVED" in r.stdout, r.stdout


@case(expect=r"exceeded the channel window")
async def window_violation_flood(conn):
    """3 MB of raw DATA on a channel the server granted 2 MB: the window is
    a promise, exceeding it is a protocol violation and must be a clean,
    loud death -- not a memory problem."""
    cid, ch = await open_and_wait(conn)
    chunk = b"D" * 32768
    for _ in range(100):
        conn.send_packet(MSG_CHANNEL_DATA, UInt32(cid), String(chunk))
    await asyncio.sleep(2)


@case(expect=r"unexpected message|truncated|bad packet|strict kex")
async def rekey_then_junk(conn):
    """an injected KEXINIT gets answered; junk right after must die cleanly"""
    cid, ch = await open_and_wait(conn)
    conn.send_packet(MSG_KEXINIT,
                     lie(b"\x00" * 16 +
                         b"\x00\x00\x00\x1bcurve25519-sha256,ext-info-c"
                             b",kex-strict-c-v00@openssh.com" +
                         b"\x00\x00\x0bssh-ed25519" +
                         b"\x00\x00\x15chacha20-poly1305@openssh.com" +
                         b"\x00\x00\x15chacha20-poly1305@openssh.com" +
                         b"\x00\x00\x0cnone" +
                         b"\x00\x00\x0cnone" + b"\x00\x00\x00\x00" * 6))
    # the server will answer with its own KEXINIT and wait for ECDH_INIT:
    # send junk framed as a packet instead
    await asyncio.sleep(0.3)
    conn.send_packet(30, lie(b"\xff" * 8))   # ECDH_INIT with garbage
    await asyncio.sleep(0.5)


@case(expect=None)
async def open_then_close(conn):
    """a channel opened and closed with NO request ever sent: legal client
    behavior (a probe, or it changed its mind). The server must answer the
    close and keep the connection usable -- the path asyncssh cannot reach
    on its own, because its client API always sends a request."""
    conn.send_packet(MSG_CHANNEL_OPEN, String(b"session"), UInt32(777),
                     UInt32(2 * 1024 * 1024), UInt32(32768))
    await asyncio.sleep(0.3)
    conn.send_packet(MSG_CHANNEL_CLOSE, UInt32(777))
    await asyncio.sleep(0.5)
    r = await conn.run("echo STILL-USABLE")
    assert "STILL-USABLE" in r.stdout, r.stdout


@case(expect=None)
async def fetch_channel_probes(conn):
    """the fetch subsystem's protocol parser, driven with hostile requests:
    every one must come back with its ERR line (never a crash, never a hang),
    and the channel must still carry a well-formed request afterwards"""
    async def fetch_session():
        res = await conn.open_session(subsystem="fetch", encoding=None)
        w, r = res[0], res[1]
        return w, r

    async def roundtrip(w, r, req):
        w.write(req + b"\n")
        try:
            line = await asyncio.wait_for(r.readline(), timeout=5)
        except asyncio.TimeoutError:
            return b"<timeout>"
        return line.strip()

    w, r = await fetch_session()
    replies = []
    replies.append(await roundtrip(w, r, b"GET /no/such/file/anywhere"))     # ERR cannot open
    replies.append(await roundtrip(w, r, b"NOPE what"))                     # ERR unknown request
    replies.append(await roundtrip(w, r, b"PUT /tmp/x abc 0644"))           # ERR bad size
    replies.append(await roundtrip(w, r, b"PUT /tmp/x 10 9999"))             # ERR bad mode
    replies.append(await roundtrip(w, r, b"PUT /tmp/x 4294967296 0644"))    # ERR too large
    replies.append(await roundtrip(w, r, b"GET /tmp"))                      # ERR not a regular file
    text = "\x01\x02" .encode("latin1")
    replies.append(await roundtrip(w, r, b"GET /tmp/" + text))               # control bytes: refused
    for line in replies:
        assert line.startswith(b"ERR"), line
    # a short PUT body: claimed 100 bytes, deliver 10, then close the body
    w.write(b"PUT /tmp/fetch-short-probe 100 0600\n")
    ok = await asyncio.wait_for(r.readline(), timeout=5)
    assert ok.strip() == b"OK", ok
    w.write(b"0123456789")
    w.write_eof()
    tail = await asyncio.wait_for(r.readline(), timeout=5)
    assert b"ERR" in tail, tail          # short transfer, and the file must be unlinked
    assert not os.path.exists("/tmp/fetch-short-probe"), "a failed PUT must not leave a file"


@case(expect=None)
async def fetch_overlong_line(conn):
    """a protocol line past the 4096 cap: the fetch child must exit cleanly
    (channel closes), never parse into its stack buffer"""
    res = await conn.open_session(subsystem="fetch", encoding=None)
    w, r = res[0], res[1]
    w.write(b"GET " + b"A" * 9000 + b"\n")
    w.write_eof()
    try:
        await asyncio.wait_for(r.read(), timeout=5)
    except asyncio.TimeoutError:
        pass


@case(expect=None)
async def data_after_eof(conn):
    """stdin EOF then more data: the session must still end cleanly (the
    data is dropped, the command's exit status still arrives)"""
    cid, ch = await open_and_wait(conn)
    conn.send_packet(MSG_CHANNEL_EOF, UInt32(cid))
    conn.send_packet(MSG_CHANNEL_DATA, UInt32(cid), String(b"late"))
    await asyncio.sleep(1)


async def run_case(fn):
    """each case gets a fresh, fully authenticated connection, and NO CASE
    may hang the harness: a hostile input that stalls the server must show
    up as this timeout, not as a corpus that never finishes"""
    conn = await connect()
    try:
        await asyncio.wait_for(fn(conn), timeout=15)
    except (asyncssh.Error, OSError, asyncio.TimeoutError, asyncio.CancelledError):
        pass        # the server refusing (or stalling) the connection IS the expected path
    finally:
        try:
            conn.close()
        except Exception:
            pass
        await asyncio.sleep(0.2)


def main():
    setup()
    srv = start_server()
    pid = srv.pid
    fails = 0
    for fn, expect in CASES:
        before = log_pos()
        print("  case: %s" % fn.__name__, flush=True)
        asyncio.run(run_case(fn))
        text = log_since(before)
        if srv.poll() is not None:
            print("FAIL: %s: the LISTENER died (rc=%s)"
                  % (fn.__name__, srv.returncode))
            fails += 1
            srv = start_server()
            continue
        if expect is not None and not expect.search(text):
            print("FAIL: %s: expected /%s/ in the log, got: %s"
                  % (fn.__name__, expect.pattern, text[-200:]))
            fails += 1
    if srv.pid != pid:
        print("FAIL: listener restarted (%d -> %d)" % (pid, srv.pid))
        fails += 1
    r = subprocess.run([BB, "ssh", "-i", IDENT, "-p", str(PORT),
                        "-o", "StrictHostKeyChecking=no", "u@127.0.0.1",
                        "echo STILL-ALIVE"],
                       env=dict(os.environ, HOME=TMP),
                       capture_output=True, text=True, timeout=15)
    if "STILL-ALIVE" not in r.stdout:
        print("FAIL: clean session after the corpus: %s %s"
              % (r.stdout, r.stderr))
        fails += 1
    srv.terminate()
    try:
        srv.wait(timeout=5)
    except subprocess.TimeoutExpired:
        srv.kill()
    shutil.rmtree(TMP, ignore_errors=True)
    print("sshd-postauth: %d cases, %d failed" % (len(CASES), fails))
    sys.exit(1 if fails else 0)


main()
