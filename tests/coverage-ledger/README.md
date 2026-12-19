# Coverage exclusions ledger

Every line of `src/` that the coverage run does **not** execute must be listed
here, with a category and a reason. `scripts/cov-ledger.py` enforces both
directions of that claim, and `./scripts/coverage.sh --all --ledger` runs it as
the gate:

```sh
./scripts/coverage.sh --all --ledger --rebuild     # the gate (100% of reachable)
./scripts/cov-ledger.py --report                   # summary + what is unaccounted
./scripts/cov-ledger.py --emit-missing             # candidate entries for the gaps
./scripts/cov-ledger.py --check --cross-check build/linux-arm64-cov
```

* every uncovered line that no entry covers → **FAIL** (`unaccounted`)
* every entry whose lines are no longer uncovered → **FAIL** (`stale`)

The second rule is what keeps this honest. Without it the ledger rots into a list
of excuses that stopped being true, and the percentage it certifies is fiction.
When you cover a line, delete its entry — the tool prints the ones to delete.

## Format

One entry per line, whitespace separated; `#` starts a comment; the reason runs to
the end of the line (quote it if it contains `#`).

```
# path                              lines          category     reason
shell/cttyhack.c                    119-150        platform     "sysfs + VT_GETSTATE: Linux only, covered on linux-arm64-cov"
libbb/messages.c                    412,418-420    proven-dead  "only reached from applets this config does not build"
```

The path is relative to `src/` and must NOT carry a `src/` prefix: a
`src/...` entry parses, loads, and then matches no uncovered line — the gate
still reports every one of those lines as unaccounted, with the entry sitting
there looking correct. Check a new file with
`scripts/cov-ledger.py --check --target <target>` and watch the `excluded`
count move; if it does not, the paths are wrong.

`lines` accepts `N`, `N-M`, comma-separated groups, and `*` for a whole file.

Files: `common.ledger` applies to every target; `<target>.ledger` (for example
`darwin-arm64.ledger`) is applied only when `--target` matches.

## Categories

| category | counts against the gate | what it means |
| --- | --- | --- |
| `testable` | **yes** | Reachable in this build. A test is missing; write it. |
| `fault-inject` | **yes** | Reachable only when a syscall fails. Real branch; needs `BB_COV_FAULT` (`scripts/coverage-exit-hook.c`). |
| `platform` | no | Compiled in, but only reachable on another OS or CPU width. Excluded **only because the other target's run covers it** — prove it with `--cross-check`. |
| `compile-dead` | no | Constant-false under this config: `if (ENABLE_FOO)` with FOO off, `sizeof()` arms, `#if 0` blocks. The audit is that the guard names the constant. |
| `proven-dead` | no | Unreachable for a reason that is neither a guard nor a platform. The reason must be an argument, not a shrug. |

`reachable = total_lines − uncovered_in(platform, compile-dead, proven-dead)`
and the gate holds `covered / reachable` at 100%.

## Working a gap

1. `--report` prints the unaccounted files with their line ranges.
2. Read the source at those lines. If a test can reach it, write the test.
3. If it cannot, add an entry with the narrowest category that is *true*, and
   write the reason so the next reader does not have to re-derive it.
4. Re-run. A `stale` failure means you fixed something — delete that entry.

`--emit-missing` proposes entries with `compile-dead`/`platform`/`testable`
inferred from the source context (the enclosing `if`/`#if` and the build's own
`include/autoconf.h`). The proposals are a starting point for a human, not an
authority: it is a shallow backward scan, so confirm each one.
