#!/usr/bin/env python3
"""Hostile-server corpus for ftpget and ftpput.

The FTP control connection is a reply-line parser: banners, 3-digit codes,
multiline replies, and the PASV/EPSV address syntax -- all from whatever
server answers. The corpus is the lying server. The invariant: a hostile
reply is refused cleanly (nonzero exit, a message, no file), a GOOD
baseline transfer still works, and no crash, wedge, or sanitizer text.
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
TMP = tempfile.mkdtemp(prefix="ftp-hostile-")

CASES = []


def case(name, script, expect="fail"):
    """script: list of (trigger_regex_or_None, bytes_to_send) steps. The
    server sends a step whenever the client's line matches the trigger
    (None matches the first read). Closing happens after the steps."""
    CASES.append((name, script, expect))
    return name


def server_for(script, holder):
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    holder.append(s.getsockname()[1])

    def run():
        conv = os.environ.get("NET_FTP_CONV")
        logf = open(conv, "ab") if conv else None

        def fire(ix):
            trig, payload = steps[ix]
            c.sendall(payload)
            if logf:
                logf.write(b"S> " + payload[:60] + b"\n")
            steps.pop(ix)

        try:
            s.settimeout(25)
            c, _ = s.accept()
            buf = b""
            steps = list(script)
            c.settimeout(8)
            while steps:
                # fire every step whose trigger is ALREADY satisfied (a
                # step like RETR->226 whose trigger arrived in an earlier
                # line must fire without waiting for another client read)
                fired = True
                while fired and steps:
                    fired = False
                    for ix in range(len(steps)):
                        trig, payload = steps[ix]
                        if trig is None:
                            fire(ix)
                            fired = True
                            break
                        needle = (trig if isinstance(trig, bytes)
                                  else trig.encode())
                        if needle in buf:
                            fire(ix)
                            fired = True
                            break
                if not steps:
                    break
                try:
                    d = c.recv(4096)
                except socket.timeout:
                    if logf: logf.write(b"S: recv timeout\n")
                    break
                except OSError:
                    break
                if not d:
                    if logf: logf.write(b"S: EOF\n")
                    break
                if logf: logf.write(b"C> " + d[:60] + b"\n")
                buf += d
            time.sleep(0.3)
            c.close()
        except OSError as e:
            if logf: logf.write(b"S: exc %s\n" % str(e).encode())
        finally:
            s.close()
            if logf: logf.close()
    threading.Thread(target=run, daemon=True).start()


def run_ftp(port, argv, timeout=15):
    """argv is the full command with '{H}' where the HOST[:PORT] goes:
    ftpget/ftpput want HOST before the file arguments."""
    real = [a.replace("{H}", "127.0.0.1:%d" % port) for a in argv]
    try:
        p = subprocess.run([BB] + real, capture_output=True,
                           timeout=timeout, cwd=TMP, input=b"")
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return None, b"", b"<timeout>"


def verdict(name, rc, err, expect, outfile=None):
    text = err.decode("latin1", "replace")
    if "Sanitizer" in text or "runtime error" in text:
        return "sanitizer: %s" % text[:120]
    if rc is None:
        return "HUNG"
    if rc < 0 or rc > 128:
        return "rc=%s (crash?)" % rc
    if expect == "ok":
        if rc != 0:
            return "a good server transfer broke (rc=%s, err=%s)" % (rc, text[:80])
    else:
        if rc == 0 and outfile and os.path.exists(outfile) \
                and os.path.getsize(outfile) > 0:
            return "ftp reported success on a hostile server"
    return None


# the good baseline: banner, login, PASV with a real data socket, file
BASE_PORT_HOLDER = []


def _baseline_data_server():
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    BASE_PORT_HOLDER.append(s.getsockname()[1])

    def run():
        try:
            s.settimeout(25)
            c, _ = s.accept()
            c.sendall(b"BASELINE-FILE\n")
            c.close()
        except OSError:
            pass
        finally:
            s.close()
    threading.Thread(target=run, daemon=True).start()


def baseline_script(port):
    hi, lo = (port >> 8) & 0xff, port & 0xff
    return [
        (None, b"220 hello\r\n"),
        (b"USER", b"331 need password\r\n"),
        (b"PASS", b"230 logged in\r\n"),
        (b"TYPE", b"200 binary ok\r\n"),
        (b"EPSV", b"229 (|||%d|)\r\n" % port),
        (b"PASV", b"227 (127,0,0,1,%d,%d)\r\n" % (hi, lo)),
        (b"SIZE", b"213 13\r\n"),
        (b"RETR", b"150 opening data\r\n"),
        (b"RETR", b"226 transfer complete\r\n"),
        (b"QUIT", b"221 bye\r\n"),
    ]


case("no-banner-close", [(None, b"")])
case("garbage-banner", [(None, b"XYZ not a code\r\n")])
case("banner-no-crlf", [(None, b"220 hello")])
case("banner-flood", [(None, b"220 " + b"B" * 60000 + b"\r\n")])
case("multiline-never-ends",
     [(None, b"150-start of multiline\r\nmore lines\r\n")])
case("reply-code-999", [(None, b"999 weird code\r\n")])
case("reply-code-000", [(None, b"000 zero code\r\n")])
case("negative-code", [(None, b"-1 bad\r\n")])
case("empty-line-reply", [(None, b"\r\n220 later\r\n")])
case("nul-in-banner", [(None, b"220 \x00\x00\x00 binary\r\n")])
case("binary-garbage", [(None, bytes(range(256)) * 4)])
case("pasv-malformed-fields",
     [(None, b"220 hi\r\n"), (b"USER", b"331\r\n"), (b"PASS", b"230\r\n"),
      (b"PASV", b"227 (1,2,3)\r\n")])
case("pasv-letters",
     [(None, b"220 hi\r\n"), (b"USER", b"331\r\n"), (b"PASS", b"230\r\n"),
      (b"PASV", b"227 (a,b,c,d,e,f)\r\n")])
case("pasv-empty",
     [(None, b"220 hi\r\n"), (b"USER", b"331\r\n"), (b"PASS", b"230\r\n"),
      (b"PASV", b"227 ()\r\n")])
case("pasv-huge-fields",
     [(None, b"220 hi\r\n"), (b"USER", b"331\r\n"), (b"PASS", b"230\r\n"),
      (b"PASV", b"227 (999999999,999999999,1,1,1,99999999999)\r\n")])
case("epsv-garbage",
     [(None, b"220 hi\r\n"), (b"USER", b"331\r\n"), (b"PASS", b"230\r\n"),
      (b"EPSV", b"229 |||\r\n")])
case("epsv-letters",
     [(None, b"220 hi\r\n"), (b"USER", b"331\r\n"), (b"PASS", b"230\r\n"),
      (b"EPSV", b"229 (|||abc)\r\n")])
case("auth-530-then-nothing",
     [(None, b"220 hi\r\n"), (b"USER", b"530 go away\r\n")])
case("reply-storm-then-close",
     [(None, b"220 " + b"421 too busy\r\n" * 5000)])
case("crlf-injection-in-banner",
     [(None, b"220 hi\r\n250-Injected: 1\r\n250 more\r\n")])


def main():
    fails = 0
    # good baseline first (a real transfer through a real data socket)
    _baseline_data_server()
    dport = BASE_PORT_HOLDER[0]
    holder = []
    server_for(baseline_script(dport), holder)
    out = os.path.join(TMP, "ok.bin")
    rc, so, err = run_ftp(holder[0], ["ftpget", "{H}", out, "f.txt"])
    problem = verdict("good-baseline", rc, err, "ok", out)
    if problem:
        print("FAIL: good-baseline: %s" % problem, flush=True)
        fails += 1
    elif open(out, "rb").read() != b"BASELINE-FILE\n":
        print("FAIL: good-baseline: wrong file content", flush=True)
        fails += 1

    for name, script, expect in CASES:
        holder = []
        server_for(script, holder)
        out = os.path.join(TMP, name + ".bin")
        rc, so, err = run_ftp(holder[0], ["ftpget", "{H}", out, "f.txt"])
        problem = verdict(name, rc, err, expect, out)
        if problem:
            print("FAIL: %s: %s" % (name, problem), flush=True)
            fails += 1
        # and a PUT against the same lies: same invariant
        holder = []
        server_for(script, holder)
        src = os.path.join(TMP, name + ".src")
        with open(src, "wb") as f:
            f.write(b"upload payload\n")
        rc, so, err = run_ftp(holder[0], ["ftpput", "{H}", src, "dst.bin"])
        problem = verdict(name + "-put", rc, err, expect, None)
        if problem:
            print("FAIL: %s: %s" % (name + "-put", problem), flush=True)
            fails += 1
    shutil.rmtree(TMP, ignore_errors=True)
    print("ftp-hostile: %d cases (x2 for get+put), %d failed"
          % (len(CASES), fails), flush=True)
    sys.exit(1 if fails else 0)


main()
