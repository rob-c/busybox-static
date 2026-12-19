# Safety rules

## What it does

Four rules that every applet in this fork obeys, each of which was written after
the rule was broken:

1. **A path chosen by the tree is never opened blindly.** `fopen` on a FIFO blocks
   forever. Reads of unknown paths go through `bb_open_read_regular`, which
   requires `S_ISREG` after an `O_NONBLOCK` open.
2. **An applet never exits 0 after an error or after doing nothing.** A silent
   success is indistinguishable from a correct one.
3. **An applet never spawns a helper by bare name, and never fetches what its
   argv does not show.** What runs is what the command line says.
4. **Output is bounded by default**: a byte budget on views, a capture limit per
   stream, a depth and node budget on walks, and a deadline on anything that can
   wait.

## How it does it

The first rule is a helper in `libbb` (`bb_open_read_regular`, shown in
[libbb agent additions](../components/libbb-agent-additions.md)); the classic
filters (`cat`, `sed`, `awk`, `od`, `hexdump`, `strings`, `diff`, `cmp`) keep
POSIX blocking behaviour on purpose, because that is what a pipeline expects. The
second is a review rule with teeth: the test suite counts crash signals and checks
exit codes, and `fd`/`scc`/`codestat` were fixed to exit non-zero when they could
not read a file. The third is why `redteam --plugin` takes the program from the
command line and prints it under `-n`, and why `gron URL` no longer spawns a
`PATH`-resolved `busybox`.

## Why that's useful

Each rule converts a class of silent hang or silent lie into a visible refusal.
The FIFO rule exists because a single named pipe in a tree wedged 21 of 39
applets and made `plan` spin to 600 MB; the exit-0 rule exists because "no output"
and "no match" and "I could not read it" must not look the same to a harness; the
spawn rule exists because a tool that runs something other than what it printed is
a supply-chain problem, not a convenience.
