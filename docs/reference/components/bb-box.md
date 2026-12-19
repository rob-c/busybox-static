# bb_box

## What it does

`src/include/bb_box.h` is the contract behind `box`/`jail`/`ns`: a
`struct bb_box_spec` (paths and their access, network policy, resource limits,
environment) and a `struct bb_box_ops` implemented per platform
(`bb_box_platform_ops`). Helpers `bb_box_ensure_private_dir` and
`bb_box_write_atomic` keep the unprivileged paths safe.

## How it does it

On Linux the ops clone with namespace flags, mount what the spec allows and
`pivot_root`; on macOS they generate an SBPL profile and call `sandbox_init`. The
spec is the intersection of what both can express, so the same flags mean the
same thing on both platforms, and `--strict-fs` flips the file policy from
"deny a list" to "allow a list". Seatbelt precedence was measured rather than
assumed: a canonical filtered write allow survives a blanket write deny, and
order alone decides nothing.

## Why that's useful

Untrusted work — a fetched script, a failing test, a build — needs a boundary
that does not depend on the program behaving. Two platform mechanisms behind one
spec is what makes the boundary portable, and the measured precedence rules are
what stop a profile from looking strict while granting more than intended.
