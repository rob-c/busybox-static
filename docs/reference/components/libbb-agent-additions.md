# libbb agent additions

## What it does

`libbb` is busybox's shared C runtime. This fork adds a small set of primitives
that every agent-facing applet uses, so the same policy is applied once instead
of once per applet:

| symbol | contract |
|---|---|
| `bb_open_read_regular(path, &st)` | open a path for reading only if it is a regular file; `O_NONBLOCK` on the way in, `S_ISREG` as the gate, `ENOENT` left to the caller |
| `xmalloc_open_read_close(path, max)` | read a whole regular file; refuses FIFOs, devices and sockets |
| `bb_parse_fmt(opt, allow_ndjson)` | the `-F` family in one place: `text`, `json`, optional `ndjson` |
| `bb_json_write_str` / `_or_null` / `bb_csv_write_field_n` | JSON string escaping and RFC 4180 CSV quoting |
| `bb_error_ids_init`, `BUSYBOX_ERROR_IDS` | stable ids on stdout, human messages on stderr, `codes` in `--format json` |
| `monotonic_ms` / `bb_now_monotonic` | a deadline clock that NTP steps cannot rewind |
| `bb_make_directory` | `mkdir -p` with the flags busybox already uses |
| `bb_common_bufsiz` rules | which applets may use the shared 4 KiB buffer, checked by `scripts/find_bad_common_bufsiz` |

## How it does it

`bb_open_read_regular` opens with `O_RDONLY|O_NONBLOCK`, calls `fstat`, and
closes again unless `S_ISREG` is true — the `O_NONBLOCK` matters because opening
a FIFO for reading blocks until a writer appears, and `O_NONBLOCK` is what makes
the check itself cheap and non-blocking. `ENOENT` is deliberately not an error:
callers treat "absent" and "not readable as a regular file" differently, and a
helper that conflates them forces every caller to unwrap the errno.

The JSON and CSV writers exist because quoting is the part of both formats that
is always got wrong. The writer encodes the escapes JSON requires and nothing
else; the CSV writer applies RFC 4180 (quote the field when it contains the
separator, a quote or a newline, and double embedded quotes), which is why a
title containing a comma survives `-F csv`.

Error ids are opt-in through the environment so a harness can ask for machine
codes without changing any applet's default output.

## Why that's useful

Every one of these is a policy that was violated at least once in this tree's
history and is now impossible to violate by accident: a FIFO that wedged 21 of
39 applets, a CSV field that split on its own comma, an `-s 1` read as a pointer
half, a duration measured with a clock that can step. A shared primitive is a
fix that applies to the next applet as well as the last one.
