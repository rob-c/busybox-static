# Exit codes and formats

## What it does

Every applet answers with a small, fixed vocabulary:

| code | meaning |
|---|---|
| 0 | did what was asked, and it worked |
| 1 | ran, and the answer is "no" or "failed" (a check failed, a file was unreadable) |
| 2 | usage error: bad option, bad argument, unusable input file |
| 3 | `redteam`/`blueteam`: findings at or above the `--fail-on` threshold |

and writes one of a fixed set of shapes, chosen by `-F`:

```
-F text | table | json | ndjson | sarif | junit | csv | md | html | dot
-J          shorthand for -F json
-q          one line per item, no detail
-o FILE     write the report to FILE instead of stdout
```

## How it does it

`bb_parse_fmt` parses the short family (`text|json|ndjson`); the larger family is
parsed by the applet that owns it, and the printers all write to one `g_out`, which
is swapped for a file when `-o` is given (which is also how `-k DIR` writes five
formats at once). Machine formats always carry a `"schema"` number so a consumer
can refuse a shape it does not understand, and `--quiet` never changes the exit
code — it only removes detail.

## Why that's useful

Exit codes are the only interface every shell and every harness speaks, so they
must mean the same thing in every applet: 2 is never "the scan found nothing", and
1 is never "you typed it wrong". One `-F` vocabulary with a schema number is what
lets a pipeline switch from human to machine output with one flag and no
re-parsing, and it is why the same run can be a Markdown page for a client and a
SARIF file for code scanning.
