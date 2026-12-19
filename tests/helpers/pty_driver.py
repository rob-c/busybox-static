#!/usr/bin/env python3
"""
Fast, deterministic stdlib Python PTY driver for busybox-static coverage tests.

Unlike `run -Y` (which clears ECHO on the slave pty, causing libbb/lineedit.c:2499
to bail out to fgets()), this opens a real PTY with default ECHO|ICANON termios
so interactive line editing, tab completion, reverse-i-search, vi, less, more,
fzf, hexedit, and job control all run their real interactive code paths.

Usage:
  pty_driver.py [--cols C] [--rows R] [--timeout S] [--env K=V ...]
                [--no-echo] [--out FILE] -- CMD [ARGS...] < script.txt

Script commands (one per line on stdin; blank lines and # comments ignored):
  send TEXT          send literal UTF-8 text
  line TEXT          send TEXT followed by CR (\r)
  hex HEXBYTES       send exact raw bytes (e.g. 01 for Ctrl-A, 1b5b41 for Up)
  wait REGEX [SEC]   wait up to SEC (default 3.0) for regex in accumulated output
  wait_new REGEX [S] wait up to S (default 3.0) for regex in output since last mark
  mark               reset the wait_new cursor to current output end
  sleep SEC          brief bounded pause (e.g. 0.05)
  resize COLS ROWS   TIOCSWINSZ + SIGWINCH to child pgrp
  sig NAME           send signal (INT, TSTP, CONT, TERM, HUP, WINCH, USR1)
  eof                send Ctrl-D (0x04)
  close_master       close master fd to deliver SIGHUP/EOF
  drain [SEC]        read remaining output until EOF or SEC
"""
import errno
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time


def set_winsize(fd, rows, cols):
    ws = struct.pack("HHHH", rows, cols, 0, 0)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, ws)


def main():
    cols, rows = 80, 24
    timeout = 20.0
    no_echo = False
    out_path = None
    extra_env = {}

    args = sys.argv[1:]
    cmd = None
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--":
            cmd = args[i + 1 :]
            break
        elif a == "--cols":
            cols = int(args[i + 1]); i += 2
        elif a == "--rows":
            rows = int(args[i + 1]); i += 2
        elif a == "--timeout":
            timeout = float(args[i + 1]); i += 2
        elif a == "--no-echo":
            no_echo = True; i += 1
        elif a == "--out":
            out_path = args[i + 1]; i += 2
        elif a == "--env":
            k, _, v = args[i + 1].partition("=")
            extra_env[k] = v
            i += 2
        else:
            sys.stderr.write(f"pty_driver: unknown option {a}\n")
            return 2

    if not cmd:
        sys.stderr.write("pty_driver: missing -- CMD\n")
        return 2

    script_lines = sys.stdin.read().splitlines()

    master, slave = pty.openpty()
    # Ensure ECHO|ICANON are explicitly set (unless --no-echo requested)
    attrs = termios.tcgetattr(slave)
    if no_echo:
        attrs[3] = (attrs[3] | termios.ICANON) & ~termios.ECHO
    else:
        attrs[3] |= termios.ECHO | termios.ICANON | termios.ISIG | termios.IEXTEN
    attrs[0] |= termios.ICRNL
    attrs[1] |= termios.OPOST | termios.ONLCR
    termios.tcsetattr(slave, termios.TCSANOW, attrs)
    set_winsize(slave, rows, cols)

    pid = os.fork()
    if pid == 0:
        os.close(master)
        os.setsid()
        try:
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
        except OSError:
            pass
        os.dup2(slave, 0)
        os.dup2(slave, 1)
        os.dup2(slave, 2)
        if slave > 2:
            os.close(slave)
        env = os.environ.copy()
        env.setdefault("TERM", "xterm-256color")
        env.update(extra_env)
        os.execvpe(cmd[0], cmd, env)
        os._exit(127)

    os.close(slave)
    # Non-blocking master reads
    fl = fcntl.fcntl(master, fcntl.F_GETFL)
    fcntl.fcntl(master, fcntl.F_SETFL, fl | os.O_NONBLOCK)

    buf = bytearray()
    mark_pos = 0
    master_open = True
    deadline = time.monotonic() + timeout

    def pump(wait_s=0.05):
        nonlocal master_open
        if not master_open:
            return False
        end = min(time.monotonic() + wait_s, deadline)
        got = False
        while True:
            rem = end - time.monotonic()
            if rem <= 0:
                break
            try:
                r, _, _ = select.select([master], [], [], min(rem, 0.05))
            except (OSError, ValueError):
                break
            if not r:
                continue
            try:
                chunk = os.read(master, 8192)
                if not chunk:
                    master_open = False
                    break
                buf.extend(chunk)
                got = True
            except OSError as e:
                if e.errno in (errno.EAGAIN, errno.EWOULDBLOCK):
                    continue
                master_open = False
                break
        return got

    def write_all(data: bytes):
        if not master_open:
            return
        mv = memoryview(data)
        off = 0
        while off < len(data) and time.monotonic() < deadline:
            try:
                n = os.write(master, mv[off:])
                if n > 0:
                    off += n
            except OSError as e:
                if e.errno in (errno.EAGAIN, errno.EWOULDBLOCK):
                    pump(0.02)
                    continue
                break

    def wait_pattern(pat_str, secs, from_mark=False):
        rx = re.compile(pat_str.encode("utf-8", "surrogateescape"), re.DOTALL)
        end = min(time.monotonic() + secs, deadline)
        while time.monotonic() < end:
            hay = bytes(buf[mark_pos:]) if from_mark else bytes(buf)
            if rx.search(hay):
                return True
            if not master_open:
                break
            pump(0.03)
        hay = bytes(buf[mark_pos:]) if from_mark else bytes(buf)
        return rx.search(hay) is not None

    # Brief initial pump so shell/app initializes its tty
    pump(0.08)

    try:
        for raw_line in script_lines:
            if time.monotonic() >= deadline:
                break
            s = raw_line.strip()
            if not s or s.startswith("#"):
                continue
            parts = s.split(None, 1)
            op = parts[0]
            arg = parts[1] if len(parts) > 1 else ""
            if op == "send":
                write_all(arg.encode("utf-8"))
                pump(0.03)
            elif op == "line":
                write_all((arg + "\r").encode("utf-8"))
                pump(0.05)
            elif op == "hex":
                write_all(bytes.fromhex(arg.replace(" ", "")))
                pump(0.03)
            elif op == "esc":
                write_all(b"\x1b")
                pump(0.10)
            elif op == "mark":
                pump(0.02)
                mark_pos = len(buf)
            elif op == "wait":
                sub = arg.rsplit(None, 1)
                if len(sub) == 2:
                    try:
                        wsec = float(sub[1]); pat = sub[0]
                    except ValueError:
                        wsec = 3.0; pat = arg
                else:
                    wsec = 3.0; pat = arg
                wait_pattern(pat, wsec, from_mark=False)
            elif op == "wait_new":
                sub = arg.rsplit(None, 1)
                if len(sub) == 2:
                    try:
                        wsec = float(sub[1]); pat = sub[0]
                    except ValueError:
                        wsec = 3.0; pat = arg
                else:
                    wsec = 3.0; pat = arg
                wait_pattern(pat, wsec, from_mark=True)
            elif op == "sleep":
                pump(min(float(arg), 2.0))
            elif op == "resize":
                c_s, r_s = arg.split()
                if master_open:
                    try:
                        set_winsize(master, int(r_s), int(c_s))
                        os.killpg(pid, signal.SIGWINCH)
                    except OSError:
                        pass
                pump(0.05)
            elif op == "sig":
                signum = getattr(signal, "SIG" + arg.upper(), None)
                if signum is not None:
                    try:
                        os.killpg(pid, signum)
                    except OSError:
                        try:
                            os.kill(pid, signum)
                        except OSError:
                            pass
                pump(0.05)
            elif op == "eof":
                write_all(b"\x04")
                pump(0.05)
            elif op == "close_master":
                if master_open:
                    os.close(master)
                    master_open = False
            elif op == "drain":
                dsec = float(arg) if arg else 1.5
                end = min(time.monotonic() + dsec, deadline)
                while master_open and time.monotonic() < end:
                    wpid, _ = os.waitpid(pid, os.WNOHANG)
                    pump(0.05)
                    if wpid == pid:
                        pump(0.05)
                        break

        # Wait briefly for clean child exit
        exit_rc = None
        end = min(time.monotonic() + 2.0, deadline)
        while time.monotonic() < end:
            try:
                wpid, status = os.waitpid(pid, os.WNOHANG)
            except ChildProcessError:
                exit_rc = 0
                break
            if wpid == pid:
                pump(0.05)
                if os.WIFEXITED(status):
                    exit_rc = os.WEXITSTATUS(status)
                elif os.WIFSIGNALED(status):
                    exit_rc = 128 + os.WTERMSIG(status)
                else:
                    exit_rc = 0
                break
            pump(0.05)

        if exit_rc is None:
            for sig in (signal.SIGTERM, signal.SIGKILL):
                try:
                    os.killpg(pid, sig)
                except OSError:
                    try:
                        os.kill(pid, sig)
                    except OSError:
                        pass
                time.sleep(0.1)
                try:
                    wpid, status = os.waitpid(pid, os.WNOHANG)
                    if wpid == pid:
                        exit_rc = 128 + os.WTERMSIG(status) if os.WIFSIGNALED(status) else os.WEXITSTATUS(status)
                        break
                except ChildProcessError:
                    exit_rc = 0
                    break
            if exit_rc is None:
                exit_rc = 124
    finally:
        if master_open:
            try:
                os.close(master)
            except OSError:
                pass

    if out_path:
        with open(out_path, "wb") as f:
            f.write(buf)
    else:
        sys.stdout.buffer.write(buf)
    return exit_rc


if __name__ == "__main__":
    sys.exit(main())
