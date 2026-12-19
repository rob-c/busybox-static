#!/usr/bin/env python3
"""Wire proof that the busybox ssh client implements SSH_MSG_UNIMPLEMENTED.

RFC 4253 11.4: an implementation that receives a message it does not
understand MUST reply with SSH_MSG_UNIMPLEMENTED (type 3) carrying the
sequence number of that packet, and MUST NOT treat it as fatal.

Neither half of that can be observed against a well-behaved server, because
no real server ever sends an unknown message type. And it cannot be tested
before the key exchange completes: there the client is deliberately
fail-closed -- tests/ssh-hostile.sh proves an unknown message before KEXINIT
ends the session with "unexpected message", exactly like OpenSSH's pre-auth
dispatch. So this probe *is* the server: it runs a genuine asyncssh server,
completes a real key exchange and public-key authentication, and only then --
encrypted, post-auth, in the state where the RFC behaviour applies --
injects a packet of an unassigned type and records what the client puts on
the wire.

If this interpreter lacks asyncssh, the probe re-execs into one that has it
(ASYNCSSH_PYTHON, then the usual locations). Exit codes: 0 proof captured,
1 proof failed, 3 skipped (no asyncssh anywhere, or no ssh-keygen/openssl).
"""
import glob
import os
import sys

def _find_asyncssh_python():
    """Return a python executable that can import asyncssh, or None."""
    try:
        import asyncssh  # noqa: F401
        return sys.executable
    except ImportError:
        pass
    cands = [os.environ.get("ASYNCSSH_PYTHON", ""),
             os.path.expanduser("~/miniconda3/bin/python3"),
             os.path.expanduser("~/anaconda3/bin/python3"),
             "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
    cands += sorted(glob.glob("/opt/homebrew/bin/python3.*"))
    cands += sorted(glob.glob("/usr/local/bin/python3.*"))
    for c in cands:
        if not c or not os.path.exists(c):
            continue
        if c == sys.executable:
            continue
        rc = os.system('"%s" -c "import asyncssh" >/dev/null 2>&1' % c)
        if rc == 0:
            return c
    return None

def main():
    bb = sys.argv[1] if len(sys.argv) > 1 else "./busybox"
    if not os.path.exists(bb):
        print("ssh-unimplemented: no such busybox: %s" % bb)
        return 1
    bb = os.path.abspath(bb)

    import subprocess
    for tool in ("ssh-keygen", "openssl"):
        if subprocess.run(["sh", "-c", "command -v %s" % tool],
                          capture_output=True).returncode != 0:
            print("ssh-unimplemented: SKIP (%s not installed)" % tool)
            return 3

    import asyncio
    import asyncssh
    import asyncssh.connection as ConnMod

    injected_seq = []   # true wire seq of our type-127 packets
    echoed_seq = []      # seq numbers the client sent back as UNIMPLEMENTED
    sent_log = []        # every packet asyncssh sent: (true wire seq, type)

    # Authoritative seq accounting. Do NOT read _send_seq at send_packet()
    # entry: asyncssh recursively inserts an SSH_MSG_IGNORE inside that same
    # call before every post-kex packet (a traffic-analysis countermeasure),
    # which consumes a sequence number after entry -- the entry read is off
    # by one. log_sent_packet is called with the seq the packet actually went
    # out with, after that insert. Measured: with the entry-read the client
    # looked off by one; it was the probe that was wrong -- the client counts
    # the injected IGNOREs exactly, as MAC verification requires.
    def send_log_hook(self, pkttype, seq, payload):
        sent_log.append((seq, pkttype))
        if pkttype == 127:
            injected_seq.append(seq)
    ConnMod.SSHConnection.log_sent_packet = send_log_hook

    # Record the client's SSH_MSG_UNIMPLEMENTED replies. The stock handler
    # only consumes the sequence number, so replacing it outright is safe.
    # Two patches are needed: the method (for any code path that resolves it
    # by name) and the dispatch-table entry (asyncssh binds handler function
    # objects into a class dict at import time, so patching the method alone
    # leaves the table pointing at the original -- measured, not guessed).
    def hook_unimplemented(self, pkttype, pktid, packet):
        echoed_seq.append(packet.get_uint32())
        packet.check_end()
    ConnMod.SSHConnection._process_unimplemented = hook_unimplemented
    ConnMod.SSHConnection._packet_handlers[3] = hook_unimplemented

    import tempfile
    tmp = tempfile.mkdtemp(prefix="sshunimpl")
    subprocess.run(["ssh-keygen", "-q", "-t", "ecdsa", "-b", "256", "-m", "PEM",
                    "-f", tmp + "/user_key", "-N", ""], check=True)
    subprocess.run(["ssh-keygen", "-q", "-t", "ed25519",
                    "-f", tmp + "/host_key", "-N", ""], check=True)
    subprocess.run(["openssl", "ec", "-in", tmp + "/user_key",
                    "-outform", "DER", "-out", tmp + "/user_key.der"],
                   check=True, capture_output=True)
    # openssl writes 0644 and the client refuses permissive private keys
    os.chmod(tmp + "/user_key.der", 0o600)

    async def inject_then_run():
        async def handler(process):
            # We are post-auth here: encryption is up, the RFC 11.4 behaviour
            # is the one that must hold. Send one packet of an unassigned
            # type and see whether the client answers.
            conn = process.channel.get_connection()
            await asyncio.sleep(0.3)
            conn.send_packet(127, b"AAAA")
            await asyncio.sleep(2.0)
            process.exit(0)

        server = await asyncssh.listen(
            "127.0.0.1", 0,
            server_host_keys=[tmp + "/host_key"],
            authorized_client_keys=[tmp + "/user_key.pub"],
            process_factory=handler)
        port = server.sockets[0].getsockname()[1]

        env = dict(os.environ, HOME=tmp)
        argv = [bb, "ssh", "-i", tmp + "/user_key.der", "-p", str(port),
                "-o", "StrictHostKeyChecking=no", "127.0.0.1", "true"]
        if os.environ.get("SSH_UNIMPL_TRACE"):
            argv.insert(2, "-v")
        proc = await asyncio.create_subprocess_exec(
            *argv,
            env=env, stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE)
        out, err = await asyncio.wait_for(proc.communicate(), timeout=40)

        server.close()
        await server.wait_closed()
        return proc.returncode, (out + err).decode("utf-8", "replace")

    try:
        rc, io_out = asyncio.run(inject_then_run())
    finally:
        import shutil
        shutil.rmtree(tmp, ignore_errors=True)

    problems = []
    if not injected_seq:
        print("ssh-unimplemented: the injection never happened")
        return 1
    seq = injected_seq[0]
    reset_at = max((i for i, (s, t) in enumerate(sent_log) if t == 21),
                   default=-1)
    tail = sent_log[reset_at + 1:] if reset_at >= 0 else sent_log
    print("wire-proof: server packets since NEWKEYS: "
          + ", ".join("%u:%u" % p for p in tail))
    print("wire-proof: injected unknown message type 127 as seq %u" % seq)
    if not echoed_seq:
        problems.append("client sent no SSH_MSG_UNIMPLEMENTED at all\n"
                        "--- client output ---\n" + io_out.strip()[-2000:])
    else:
        print("wire-proof: client answered with SSH_MSG_UNIMPLEMENTED seq %u"
              % echoed_seq[0])
        if echoed_seq[0] != seq:
            problems.append("echoed seq %u, expected %u"
                             % (echoed_seq[0], seq))
        if len(echoed_seq) != 1:
            problems.append("%d UNIMPLEMENTED replies (expected exactly 1)"
                            % len(echoed_seq))
    if rc != 0:
        problems.append("session died after the unknown message (rc=%d): %s"
                        % (rc, io_out.strip()[-200:]))
    else:
        print("wire-proof: session survived the unknown message (exit 0)")

    if problems:
        for p in problems:
            print("ssh-unimplemented: FAIL: " + p)
        return 1
    print("ssh-unimplemented: UNIMPLEMENTED proven on the wire")
    return 0

if __name__ == "__main__":
    py = _find_asyncssh_python()
    if py is None:
        print("ssh-unimplemented: SKIP (no python with asyncssh found)")
        sys.exit(3)
    if py != sys.executable:
        os.execv(py, [py, os.path.abspath(__file__)] + sys.argv[1:])
    sys.exit(main())
