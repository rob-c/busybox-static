# The test harness

## What it does

`tests/*.sh` is 173 shell suites. Each one takes the binary path as its first
argument, builds its own fixtures under `mktemp -d`, and prints a summary line
(`name: N passed, M failed, K skipped`) with a non-zero exit on failure. The set
covers behaviour (`agent-ops.sh`, `surface-2k.sh`), security
(`security-adversarial.sh`, `security-boundaries.sh`), platform parity
(`platform-diff.sh`, `box-parity.sh`), the network stack (`ssh-*.sh`, `fetch-*.sh`,
`wg-*.sh`), and per-feature suites (`redteam.sh`, `blueteam*.sh`, `prof.sh`,
`brief.sh`, `tree-*.sh`).

## How it does it

Four conventions make them reliable:

- **argv[0] dispatch.** busybox chooses the applet from the name it was called by,
  so a suite links the binary to `$FIX/bin/busybox` and always invokes that path; a
  copy named `bb` answers "applet not found".
- **Fixtures, not the host.** Anything that reads configuration is pointed at a
  `--root` fixture tree, so an assertion does not depend on how the machine happens
  to be configured.
- **Bounded children.** Every listener, burner and server is started with a
  timeout and killed by pid (never with a `pkill` pattern that can match the
  harness itself), so a failing test cannot hang the run.
- **Portable assertions.** A check that only exists on one platform is guarded by
  `uname -s`, and the fixture is chosen so the assertion means the same thing
  everywhere — a macOS-only control cannot demonstrate a Linux-only transition.

## Why that's useful

The suites are the reason the fork can claim 96% line coverage and a working
four-target matrix: they are the executable form of the manual regression list,
and they run in seconds to minutes rather than an afternoon. The conventions are
the accumulated answer to "why did this pass on my machine", which is the failure
mode a test suite is supposed to eliminate rather than reproduce.
