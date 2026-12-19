#!/usr/bin/env python3
"""Fuzz the ssh client's LOCAL-FILE parsers: the -i identity key and the -L
forward spec.

Every hostile-input corpus so far attacks the PEER (tests/ssh-hostile.sh).
But the key file is parsed by hand-written code too: the OpenSSH private-key
container is decoded in ssh.c (rb_str chains, memcpy with clamped lengths),
SEC1 EC and raw DER walk hand paths, and only PKCS#1/PKCS#8 go to Mbed TLS.
A corrupted or replaced key file is a realistic input -- a full disk, a
truncated download, or an attacker with write access to the file -- so the
parser gets the same treatment as the wire: mutated inputs, run under the
SANITIZE=1 build (which also instruments the vendored crypto), and a crash,
a signal death, any sanitizer text, or a hang is a failure.

The -L spec parser runs before connect, so those cases need no server: the
client must refuse a malformed spec with a diagnostic, never crash.

Exit codes: 0 all cases clean; 1 a case failed (or the baseline keys did not
authenticate, meaning the harness itself is broken); 3 skipped (no python
with asyncssh / no ssh-keygen / no openssl).
"""
import base64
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
        if not c or not os.path.exists(c) or c == sys.executable:
            continue
        if os.system('"%s" -c "import asyncssh" >/dev/null 2>&1' % c) == 0:
            return c
    return None

def b64_body(pem):
    """Return the base64 payload bytes of a PEM file (no headers)."""
    out = []
    for line in open(pem, "rb").read().splitlines():
        if line.startswith(b"-----"):
            continue
        out.append(line.strip())
    return b"".join(out)

def wrap_openssh(blob):
    """Re-wrap a decoded OPENSSH PRIVATE KEY body into PEM lines."""
    body = base64.b64encode(blob)
    lines = [b"-----BEGIN OPENSSH PRIVATE KEY-----"]
    lines += [body[i:i + 64] for i in range(0, len(body), 64)]
    lines.append(b"-----END OPENSSH PRIVATE KEY-----")
    return b"\n".join(lines) + b"\n"

def openssh_structurals(path):
    """Directed attacks on the decoded container: length fields and the
    checkint, where a naive reader can be talked into a huge malloc or a
    wild pointer. Returned as (label, pem-bytes) cases."""
    blob = base64.b64decode(b64_body(path))
    cases = []

    def put(off, val):
        b = bytearray(blob)
        b[off:off + len(val)] = val
        return bytes(b)

    # layout: u32 len=15, "openssh-private-key", u32 cipherlen, cipher,
    #         u32 kdfnamelen, kdfname, u32 kdflen, kdf, u32 nkeys ...
    magic = b"openssh-private-key"
    m = blob.find(magic)
    if m >= 4:
        off_cipher_len = m + len(magic)
        # cipher/kdf/kdfopts are empty strings in an unencrypted key: three
        # u32 zeros, then the key count.
        off_nkeys = off_cipher_len + 12
        cases.append(("openssh-cipher-len-2G", put(off_cipher_len, (0x7FFFFFFF).to_bytes(4, "big"))))
        cases.append(("openssh-nkeys-max", put(off_nkeys, (0xFFFFFFFF).to_bytes(4, "big"))))
        # inside the encrypted section: checkint1, checkint2, then keytype
        # string. They live after the pubkey blob; find the second copy of
        # the keytype name ("ssh-ed25519" appears in the pubkey blob too).
        kt = b"ssh-ed25519"
        first = blob.find(kt)
        second = blob.find(kt, first + 1)
        if second >= 4:
            cases.append(("openssh-keytype-len-2G", put(second - 4, (0x7FFFFFFF).to_bytes(4, "big"))))
        c1_off = off_nkeys + 4
        # checkint1 = checkint2 must match; break the pair instead of the
        # reader (this exercises the sanity check, not a length)
        cases.append(("openssh-checkint-mismatch",
                      put(c1_off + 4, bytes([blob[c1_off + 4] ^ 0xFF]))))
    return [(lbl, wrap_openssh(b)) for lbl, b in cases]

def main():
    quick = "--quick" in sys.argv
    random_n = 0
    positional = []
    argv_rest = list(sys.argv[1:])
    i = 0
    while i < len(argv_rest):
        a = argv_rest[i]
        if a == "--random":
            random_n = int(argv_rest[i + 1]) if i + 1 < len(argv_rest) else 1200
            i += 2
        elif a == "--quick":
            i += 1
        else:
            positional.append(a)
            i += 1
    bb = positional[0] if positional else "./busybox"
    if not os.path.exists(bb):
        print("ssh-keyfuzz: no such busybox: %s" % bb)
        return 1
    bb = os.path.abspath(bb)

    import subprocess
    for tool in ("ssh-keygen", "openssl"):
        if subprocess.run(["sh", "-c", "command -v %s" % tool],
                           capture_output=True).returncode != 0:
            print("ssh-keyfuzz: SKIP (%s not installed)" % tool)
            return 3
    py = _find_asyncssh_python()
    if py is None:
        print("ssh-keyfuzz: SKIP (no python with asyncssh found)")
        return 3

    import asyncio
    import asyncssh
    import tempfile
    import shutil

    tmp = tempfile.mkdtemp(prefix="sshkeyfuzz")

    def sh(*args):
        subprocess.run(args, check=True, capture_output=True)

    # -- the six formats the loader claims to support ------------------------
    sh("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", tmp + "/k_ed")
    sh("ssh-keygen", "-q", "-t", "ecdsa", "-b", "256", "-m", "PEM",
       "-N", "", "-f", tmp + "/k_ec")
    sh("openssl", "ec", "-in", tmp + "/k_ec", "-outform", "DER",
       "-out", tmp + "/k_ec.der")
    sh("openssl", "pkcs8", "-topk8", "-nocrypt", "-in", tmp + "/k_ec",
       "-out", tmp + "/k_ec.p8")
    sh("openssl", "pkcs8", "-topk8", "-nocrypt", "-in", tmp + "/k_ec",
       "-outform", "DER", "-out", tmp + "/k_ec.p8der")
    sh("ssh-keygen", "-q", "-t", "rsa", "-b", "2048", "-m", "PEM",
       "-N", "", "-f", tmp + "/k_rsa_pem")
    sh("ssh-keygen", "-q", "-t", "rsa", "-b", "2048", "-N", "",
       "-f", tmp + "/k_rsa_ssh")
    for k in ("k_ed", "k_ec", "k_ec.der", "k_ec.p8", "k_ec.p8der",
              "k_rsa_pem", "k_rsa_ssh"):
        os.chmod(tmp + "/" + k, 0o600)
    # every baseline key's public half must be registered: k_rsa_ssh is a
    # different key from k_rsa_pem, and a missing .pub here reads as a client
    # failure (measured: "authentication refused" on an unmutated key).
    pubs = [tmp + "/" + p for p in ("k_ed.pub", "k_ec.pub",
                                    "k_rsa_pem.pub", "k_rsa_ssh.pub")]

    # -- mutation corpus ------------------------------------------------------
    cases = []  # (label, path-or-None, special)

    def add_file(label, content):
        cases.append((label, content))

    import random
    random.seed(20261213)
    fmts = ["k_ed", "k_ec", "k_ec.der", "k_ec.p8", "k_ec.p8der",
            "k_rsa_pem", "k_rsa_ssh"]
    for f in fmts:
        base = open(tmp + "/" + f, "rb").read()
        truncs = [0, 1, 10, 11, 12, 13, 30,
                  len(base) // 4, len(base) // 2, 3 * len(base) // 4,
                  len(base) - 3, len(base) - 1]
        for t in truncs:
            if 0 < t < len(base):
                add_file("%s-trunc-%d" % (f, t), base[:t])
        for i in range(1, 13):
            off = min(i * len(base) // 13, len(base) - 1)
            for mask in (0xFF, 0x80):
                m = bytearray(base)
                m[off] ^= mask
                add_file("%s-flip-%d-%02x" % (f, off, mask), bytes(m))
    # directed structural attacks inside the openssh container
    for lbl, pem in openssh_structurals(tmp + "/k_ed"):
        add_file(lbl, pem)
    # PEM armor abuse
    add_file("pem-bad-b64-chars", b"-----BEGIN OPENSSH PRIVATE KEY-----\n!!!!\n-----END OPENSSH PRIVATE KEY-----\n")
    add_file("pem-begin-end-mismatch", b"-----BEGIN RSA PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----\n")
    add_file("pem-header-only", b"-----BEGIN OPENSSH PRIVATE KEY-----")
    add_file("pem-huge-header", b"-----BEGIN " + b"X" * 60000 + b"-----\nAAAA\n")
    add_file("garbage-random-1k", bytes(random.getrandbits(8) for _ in range(1024)))
    add_file("garbage-zeros", b"\0" * 64)
    add_file("garbage-text", b"this is not a key at all\n")

    specials = []  # (label, kind): pathless/behavior cases
    specials.append(("empty-file", "empty"))
    specials.append(("oversize-2mb", "oversize"))
    specials.append(("directory", "dir"))

    # hostile known_hosts files: the client parses this on every connect,
    # and a parser crash here is reachable by anyone who can write the file
    kh_cases = [
        ("empty", b""),
        ("1MB-single-line", b"A" * (1024 * 1024)),
        ("line-over-4096", b"127.0.0.1 " + b"k" * 5000),
        ("nul-bytes", b"127.0.0.1\x00 ecdsa-sha2-nistp256 AAAA\n"),
        ("10k-lines", b"h k v\n" * 10000),
        ("binary-garbage", bytes(random.getrandbits(8) for _ in range(4096))),
        ("hashed-garbage", b"|1|AAAA|BBBB ecdsa-sha2-nistp256 AAAA\n"),
        ("revoked-partial", b"@revoked\n"),
        ("cert-authority", b"@cert-authority * ecdsa-sha2-nistp256 AAAA\n"),
        ("wrong-key-real-format", None),   # filled at run time with the server's host
        ("tab-separated", b"127.0.0.1\tecdsa-sha2-nistp256\tAAAA\n"),
        ("five-fields", b"127.0.0.1 ecdsa-sha2-nistp256 AAAA extra\n"),
        ("empty-host", b" ecdsa-sha2-nistp256 AAAA\n"),
        ("comma-host-list", b",".join(b"h%d" % i for i in range(500)) + b" k v\n"),
        ("crlf", b"127.0.0.1 ecdsa-sha2-nistp256 AAAA\r\n"),
    ]
    # hostile -o values: unknown names, junk numbers, boundary sizes
    opt_cases = [
        "RekeyLimit=abc", "RekeyLimit=1X", "RekeyLimit=16", "RekeyLimit=1K",
        "RekeyLimit=0", "RekeyLimit=-1", "RekeyLimit=18446744073709551616",
        "RekeyLimit=", "StrictHostKeyChecking=bogus", "NoSuchOption=yes",
    ]
    fwd_specs = [
        "", ":", "::", ":::", "::::", "999999999999:x:y", "65536:h:p",
        "-1:x:y", "abc:x:y", "0:h:0", "1:h:65536", "1:h:99999999999999999",
        "[::1]:22:h:p", "1:::1", "1:h:", "1: " + "h" * 4096 + ":2",
        "1:h:p:extra:more", "1:\n:2", "1:x\ty:2",
    ]

    if quick:  # suite smoke mode: a deterministic subset
        step = 7
        cases = cases[::step]
        fwd_specs = fwd_specs[::3]
        kh_cases = kh_cases[::3]
        opt_cases = opt_cases[::3]

    # -- the server ----------------------------------------------------------
    async def run_all():
        async def handler(process):
            # Give the client time to land its exec request before the
            # session closes: exiting in the same event-loop turn races the
            # CHANNEL_REQUEST and hangs the client (measured; the sshd-based
            # suite is unaffected). Same shape as tests/ssh-unimplemented.py.
            await asyncio.sleep(0.5)
            process.exit(0)

        server = await asyncssh.listen(
            "127.0.0.1", 0,
            server_host_keys=[tmp + "/k_ed"],
            authorized_client_keys=pubs,
            process_factory=handler)
        port = server.sockets[0].getsockname()[1]

        env = dict(os.environ, HOME=tmp)

        async def run(argv, timeout=15, env_o=None):
            # MUST be async: a blocking subprocess.run() here freezes the
            # event loop and the server never sends its banner -- every case
            # then hangs at "connected to ..." (measured; the probe in
            # tests/ssh-unimplemented.py got this right).
            try:
                p = await asyncio.create_subprocess_exec(
                    *argv, env=env_o or env,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.PIPE)
                try:
                    out, err = await asyncio.wait_for(p.communicate(), timeout)
                    return p.returncode, (out + err).decode("utf-8", "replace")
                except asyncio.TimeoutError:
                    p.kill()
                    out, err = await p.communicate()
                    return None, "HANG\n" + (out + err).decode("utf-8", "replace")
            except Exception as e:
                return None, "harness error: %r" % e

        bad = 0

        # baseline: every unmutated key must authenticate (harness sanity)
        for k in fmts:
            rc, out = await run([bb, "ssh", "-v", "-i", tmp + "/" + k, "-p", str(port),
                           "-v", "-o", "StrictHostKeyChecking=no", "127.0.0.1", "true"])
            if rc != 0:
                print("ssh-keyfuzz: BASELINE FAILED on %s (rc=%s): %s"
                      % (k, rc, out.strip()[-200:]))
                server.close()
                return 1
        print("baseline: all 7 key formats authenticate unmutated")

        def verdict(rc, out):
            if rc is None:
                return "HANG"
            if rc < 0 or rc >= 128:
                return "CRASH"
            if any(s in out for s in ("Sanitizer", "runtime error",
                                      "SIGSEGV", "SIGBUS",
                                      "out of bounds", "heap-buffer")):
                return "MEMORY-ERROR"
            return "ok" if rc != 0 else "accepted"

        mutdir = tmp + "/mut"
        os.mkdir(mutdir)
        n = 0
        for label, content in cases:
            path = mutdir + "/k"
            with open(path, "wb") as fh:
                fh.write(content)
            rc, out = await run([bb, "ssh", "-i", path, "-p", str(port),
                           "-v", "-o", "StrictHostKeyChecking=no",
                           "127.0.0.1", "true"])
            v = verdict(rc, out)
            n += 1
            if v != "ok" and v != "accepted":
                bad += 1
                print("FAIL %s: %s (rc=%s): %s"
                      % (label, v, rc, out.strip()[-200:]))
        for label, kind in specials:
            path = mutdir + "/k"
            if kind == "empty":
                open(path, "wb").close()
            elif kind == "oversize":
                with open(path, "wb") as fh:
                    fh.write(bytes(2 * 1024 * 1024))
            elif kind == "dir":
                # rmtree does not remove a file: the previous case left a
                # regular file at this path, so unlink it before mkdir.
                if os.path.isdir(path):
                    import shutil as _sh
                    _sh.rmtree(path)
                elif os.path.exists(path):
                    os.remove(path)
                os.mkdir(path)
            rc, out = await run([bb, "ssh", "-i", path, "-p", str(port),
                           "-v", "-o", "StrictHostKeyChecking=no",
                           "127.0.0.1", "true"])
            v = verdict(rc, out)
            n += 1
            if v != "ok":
                bad += 1
                print("FAIL %s: %s (rc=%s): %s"
                      % (label, v, rc, out.strip()[-200:]))
        # -L specs: parsed before connect; a dead port keeps each run short.
        # The spec itself must never crash the parser.
        for spec in fwd_specs:
            rc, out = await run([bb, "ssh", "-L", spec, "-p", "1", "127.0.0.1", "true"],
                          timeout=10)
            v = verdict(rc, out)
            n += 1
            if v != "ok":
                bad += 1
                print("FAIL fwd-spec %r: %s (rc=%s): %s"
                      % (spec, v, rc, out.strip()[-200:]))

        # hostile known_hosts: HOME redirected per case, default host policy
        # (accept-new) so the file is actually parsed and, when nothing
        # matches, recorded; the verdict is crash/hang/sanitizer only.
        for label, content in kh_cases:
            khhome = tmp + "/kh"
            import shutil as _sh
            _sh.rmtree(khhome, ignore_errors=True)
            os.makedirs(khhome + "/.ssh")
            kpath = khhome + "/.ssh/known_hosts"
            if content is None:
                # a well-formed line holding the WRONG key: forces the
                # HOST KEY MISMATCH path through a fully-parsed entry
                with open(kpath, "wb") as fh:
                    fh.write(b"[127.0.0.1]:%d ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI"
                             b"BogusKeyBogusKeyBogusKeyBogusKeyBogusKeyBogus\n" % port)
            else:
                with open(kpath, "wb") as fh:
                    fh.write(content)
            rc, out = await run([bb, "ssh", "-v", "-i", tmp + "/k_ed", "-p", str(port),
                                 "127.0.0.1", "true"], env_o=dict(env, HOME=khhome))
            v = verdict(rc, out)
            n += 1
            if v != "ok" and v != "accepted":
                bad += 1
                print("FAIL known_hosts %s: %s (rc=%s): %s"
                      % (label, v, rc, out.strip()[-200:]))
        # hostile -o values: die or ignore is fine; crash is not
        for opt in opt_cases:
            rc, out = await run([bb, "ssh", "-o", opt, "-i", tmp + "/k_ed",
                                 "-p", str(port), "127.0.0.1", "true"])
            v = verdict(rc, out)
            n += 1
            if v != "ok" and v != "accepted":
                bad += 1
                print("FAIL -o %r: %s (rc=%s): %s"
                      % (opt, v, rc, out.strip()[-200:]))
        # --random N: deeper byte-level campaign over the real formats
        if random_n:
            fmtfiles = [open(tmp + "/" + f, "rb").read() for f in fmts]
            for ci in range(random_n):
                base = bytearray(random.choice(fmtfiles))
                for _ in range(random.randint(1, 8)):
                    op = random.randint(0, 4)
                    if not base:
                        break
                    if op == 0:
                        base[random.randrange(len(base))] ^= random.randint(1, 255)
                    elif op == 1:
                        del base[random.randrange(len(base)):]
                    elif op == 2:
                        base.insert(random.randrange(len(base) + 1),
                                    random.getrandbits(8))
                    elif op == 3:
                        i = random.randrange(len(base))
                        base[i:i] = base[i:i + random.randint(1, 64)]
                    else:
                        i = random.randrange(len(base))
                        del base[i:i + random.randint(1, 64)]
                path = mutdir + "/k"
                # the "directory" special case may have left this path as a
                # directory; every writer here must clear it first
                if os.path.isdir(path):
                    import shutil as _sh
                    _sh.rmtree(path)
                elif os.path.exists(path):
                    os.remove(path)
                with open(path, "wb") as fh:
                    fh.write(bytes(base))
                rc, out = await run([bb, "ssh", "-i", path, "-p", str(port),
                                     "-o", "StrictHostKeyChecking=no",
                                     "127.0.0.1", "true"])
                v = verdict(rc, out)
                n += 1
                if v != "ok" and v != "accepted":
                    bad += 1
                    print("FAIL random-mut[%d]: %s (rc=%s): %s"
                          % (ci, v, rc, out.strip()[-200:]))
        server.close()
        await server.wait_closed()
        print("ssh-keyfuzz: %d cases, %d failed" % (n, bad))
        return 1 if bad else 0

    try:
        return asyncio.run(run_all())
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

if __name__ == "__main__":
    py = _find_asyncssh_python()
    if py is None:
        print("ssh-keyfuzz: SKIP (no python with asyncssh found)")
        sys.exit(3)
    if py != sys.executable:
        os.execv(py, [py, os.path.abspath(__file__)] + sys.argv[1:])
    sys.exit(main())
