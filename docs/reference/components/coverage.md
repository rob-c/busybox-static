# Coverage and the ledger

## What it does

`scripts/coverage.sh --all` builds every target with `COVERAGE=1`, runs the
suites against the instrumented binary, and reports covered, missed and reachable
line counts. `scripts/cov-ledger.py` maintains the audited list of lines that are
*intentionally* not covered, so the gap is a decision rather than an accident.

## How it does it

The instrumented build is `-O0 -g` with gcov counters (a hard rule in `build.sh`:
never apply the size-tuning flags to a coverage build) into `build/<target>-cov`.
The script collects `.gcda` files after each suite, merges them, and maps line
counts back to `src/`. `cov-ledger.py --check --target <t>` fails when a line is
neither covered nor ledgered, and each ledger entry records why it cannot be
covered: `ENABLE_FEATURE_CLEAN_UP=0` paths that the shipping config compiles
out, or `_WIN32`/`__linux__` branches the measured target cannot execute.

## Why that's useful

A coverage number without an audited gap list is a number that goes down the
first time someone adds a platform branch, and then everybody stops looking. The
ledger makes the exception explicit and reviewable, which is what lets the gate
stay on: a new uncovered line fails the check until someone either tests it or
writes down why it cannot be tested.
