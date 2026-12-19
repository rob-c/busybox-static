# gitignore, filetypes, xregex, dump

## What it does

Four small headers that keep applets short:

- `gitignore.h` — parse `.gitignore` files and answer "is this path ignored",
  including negation (`!pattern`) and directory-only patterns.
- `filetypes.h` — the magic table and text/binary heuristic behind `file`.
- `xregex.h` — `xregcomp`/`regcomp_or_errmsg`: compile a POSIX regex or die with
  the engine's own message, so no applet reimplements the error path.
- `dump.h` — the hex/octal dumper shared by `od`, `hexdump`, `xxd` and `hd`, so
  four applets produce identical bytes for the same input.

## How it does it

`gitignore` compiles patterns into a small list of matchers evaluated
last-match-wins, which is the rule git itself uses. `filetypes` holds the prefix
table plus a byte-class scan. `xregex` wraps `regcomp` with `REG_EXTENDED` and a
consistent failure message. `dump.h` is a format-descriptor struct (`struct
dumper_t`) that each applet fills in, with one byte-loop that emits the formatted
output.

## Why that's useful

Each of these was duplicated before it was shared, and duplication is how two
applets drift: `od` and `hexdump` disagreeing on a line width, or two applets
compiling the same regex and reporting the failure differently. Sharing the
helper makes one answer to each question, and a test of the helper is a test of
every applet built on it.
