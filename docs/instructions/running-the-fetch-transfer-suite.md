---
title: "Running the fetch-transfer suite"
kind: "instruction"
summary: "How to run tests/fetch-transfer.sh: what its 34 checks cover across the fetch applet, ssh --get/--put, and dial+catch --fetch, and how the rig is built."
tags: [fetch, tests, test-suite, file-transfer, reverse, ssh]
created: "2026-12-14T15:37:52.450Z"
updated: "2026-12-14T15:37:52.450Z"
---
tests/fetch-transfer.sh (34 checks, self-auditing) is the suite for the fetch file-transfer feature; run it with the default binary or pass one: `./tests/fetch-transfer.sh [dist/<platform>/bin/busybox]`. It verifies all four surfaces of the protocol — the fetch applet over TCP, ssh --get/--put through the sshd "fetch" subsystem, and dial --fetch + catch --fetch over the connect-back TLS callback — plus failure behavior: missing files, unwritable targets (no residue), a wrong-digest server, and exit-code propagation through catch. One 5 MB transfer exercises SSH window adjusts across the whole chain.

```mermaid
flowchart TD
    T["tests/fetch-transfer.sh<br/>34 checks"] --> S1["1. flags + usage (5)"]
    T --> S2["2. option validation (5)"]
    T --> S3["3. fetch applet over TCP (10)<br/>python3 rig dups socket onto fetch --serve"]
    T --> S4["4. ssh --get/--put vs busybox sshd (5)<br/>digest, mode, missing-file residue"]
    T --> S5["5. dial --fetch + catch --fetch (9)<br/>get, put, 5 MB window adjusts,<br/>missing-file exit status, wrong key"]
```

## How to run and read it

- Requires python3 (the TCP test rig dup's a socket onto `fetch --serve`, since busybox nc here has no `-e`); live sshd sections skip without ssh-keygen. Exits nonzero if any check fails; the last line is `fetch-transfer: N pass, N fail, N skip`.
- Expected values come from `sha256sum`/`stat`, never from what the tool prints. A failed `ssh --get` may leave an EMPTY local file (the sandbox denies unlink) — the suite checks absent-or-empty, never partial.
- The reverse-fetch section starts its own `catch --fetch` + `dial --fetch` pair per case (one transfer per callback) and waits on the `reverse fetch:` log line, never a port probe — a probe would consume the one-shot relay.
- Ports come from the shared 20000-40000 range with the freeport() skip; other suites in the repo use the same range and may run concurrently.

## Where the behavior lives

- Protocol and both ends' implementations: src/networking/fetch.h; applet: src/networking/fetch.c.
- ssh --get/--put: do_fetch in src/networking/ssh.c (subsystem request, streaming, digest verify, exit-status propagation).
- dial --fetch / catch --fetch: src/networking/dial.c, src/networking/catch.c (socketpair payload, loopback relay, one-shot client child).
- Patches: run all three regen scripts after touching any of these files (regen-fetch for 0141, regen-ssh for 0128, regen-dial-catch for 0113), with system git first on PATH.
