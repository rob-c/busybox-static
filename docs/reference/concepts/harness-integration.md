# Harness integration

## What it does

This belt is used by coding agents as much as by people. The integration surface
is deliberately narrow:

- **The binary on `PATH`.** Applets resolve by name; `busybox <applet>` and the
  managed-tool symlinks (`rg`, `fd`, `jq`, `yq`, `bat`, `sd`, `difft`,
  `ast-grep`, `just`, `ninja`, `mlr`, `scc`, `gron`, `duckdb`, `curl`, `git`)
  are the same binary.
- **stdout is the data, stderr is the diagnosis.** A machine format on stdout is
  never contaminated by a progress line or a warning.
- **Bounded output by default**, so a tool call returns something a model can read.
- **Deterministic exit codes** (0/1/2/3), so a harness can branch without parsing.
- **Artifacts on disk**, addressed by an id: `run` returns one, `log`, `job`,
  `mark` and `brief` take it. Nothing a harness needs is held only in memory.

## How it does it

The applet contract above is implemented by shared primitives rather than by each
applet: `bb_parse_fmt` for formats, the json/csv writers for escaping, the
regular-file open for input, `monotonic_ms` for deadlines, `bb_error_ids_init` for
optional machine codes (`BUSYBOX_ERROR_IDS=1` puts ids on stdout, messages on
stderr, and a `codes` array in `--format json`). Session environment variables are
only ever read for paths (`TMPDIR`, `HOME`) and for the run directory
(`BUSYBOX_RUN_DIR`), never to change behaviour silently.

## Why that's useful

An agent's failure modes are different from a person's: it cannot look at a
terminal, it cannot scroll, and it will believe whatever a tool says. Bounded
output keeps it from drowning, an honest exit code keeps it from believing a
failure succeeded, stderr separation keeps a warning out of its JSON parser, and
an artifact id lets it ask a second question about the same run instead of
re-running and getting a different one.
