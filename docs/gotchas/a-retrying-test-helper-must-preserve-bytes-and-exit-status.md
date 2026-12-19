---
title: "A retrying test helper must preserve bytes and exit status"
kind: "gotcha"
summary: "Wrapping a client in a shell helper for retries: $() strips trailing newlines (the 50000-line test got 49999) and a sentinel printf clobbers the exit status (exit 7 became 0) — capture streams via files, take rc straight from the client, and retry only on infrastructure signatures."
tags: [ssh, testing, bash, bash-gotchas, harness, exit-status, byte-exactness]
created: "2026-12-13T23:18:04.144Z"
updated: "2026-12-13T23:18:04.144Z"
---
Two traps bit while building the retrying session helper in `tests/ssh-client.sh` — both are classic shell subtleties, both were caught by the suite's own assertions, and both are now written into the helper's comment.

```text
caller                ssh_session helper                     effect if done naively
SSH 'echo x'    ->    "$BB" ssh ... >so_file 2>se_file
                      rc=0; ssh ... || rc=$?                rc must come from ssh,
                                                             not from $(...) or a sentinel
                      so="$(cat so_file; printf X)"; so=${so%X}
                                                             $() strips trailing \n:
                                                             the 50000-line test got 49999
                      cat se_file >&2; printf '%s' "$so"
                      return $rc                             caller's redirections apply to
                                                             the helper: bytes must be exact

retry condition: only "connection closed during banner" (and, for the hostile
peer, "timed out waiting for SSH banner") -- infrastructure deaths. Genuine
negative tests still fail honestly.
```

## Trap 1: command substitution strips trailing newlines

The first retry implementation captured the client's stdout with `so="$(... ssh ...)"` and re-emitted it with `printf '%s' "$so"`. `$()` strips ALL trailing newlines, so the 50,000-line output test lost the last line's terminator and reported `got 49999`. A byte-exact helper needs the sentinel trick: append a marker after the stream and strip it back off — `so="$(cat "$TMP/ssh.so"; printf 'X')"; so="${so%X}"` — X lands *after* the trailing newlines, so they become interior bytes and survive.

The same trap in a different costume: the client's stdout now goes through a *file* and is re-emitted from it, because the caller's redirections apply to the helper's own stdout/stderr, which must therefore be byte-faithful copies of the client's.

## Trap 2: a sentinel clobbers the exit status

The first fix for trap 1 (`so="$(client; printf 'X')"`) made the substitution's status the sentinel's 0, not the client's — and the exit-status tests (`exit 7`, SIGTERM 143, SIGKILL 137) all came back as 0. The exit status must come from the client directly, guarded for `set -e`: `rc=0; ssh ... >file 2>file || rc=$?`.

## The retry discipline itself

Only the infrastructure signatures retry — once, with a fresh server. A negative test whose server genuinely misbehaves still fails honestly; a server that died before speaking gets replaced. The hostile peer's readiness is signalled through its log (`hostile-peer listening` after `listen(1)`), never by a TCP probe, because the probe would consume the one connection a one-shot `accept()` server will ever take — the same reason `start_sshd` watches the log instead of connecting.

The suite taught the lesson twice in one session: the "unreproducible client flake" of rounds 4–5 was sshd spawn fragility all along, and the harness written to fix it produced two of its own bugs — which the suite's own assertions caught within one run.
