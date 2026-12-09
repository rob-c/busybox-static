---
title: "Four ways out of the tree: patchapply, run/job artifacts, bat's git lookup, and git credentials"
kind: "gotcha"
summary: "Adversarial review: patchapply writes/deletes outside the tree via ../ and absolute paths, run writes through a planted symlink in a /tmp job root, bat runs git from PATH — demonstrated; plus job id traversal and unverified vendor tarballs."
tags: [security, patchapply, run, job, bat, git, vendor, review]
created: "2026-12-09T13:02:51.672Z"
updated: "2026-12-09T13:02:51.672Z"
---
A read-only adversarial pass over the local patches found inputs the toolkit trusts and should not, each demonstrated against `dist/darwin-arm64/bin/busybox` rather than argued. Nothing here is fixed yet.

```text
                       trusted input            what it reaches
patchapply  ─────────── an untrusted .patch ──► writes/deletes ANY path (../ / absolute)
run  ────────────────── <run-dir>/stdout symlink ► overwrites the symlink target (no O_NOFOLLOW)
job  ────────────────── $TMPDIR/busybox-jobs ──► attacker who mkdir'd it first owns the artifacts
bat --style=changes ──  PATH lookup of "git"  ► runs any binary named git earlier in PATH
job status <id> ─────── an id from argv ──────► reads <root>/<id>/{stdout,stderr,meta} anywhere
git clone ───────────── a hostname ───────────► a stored password for a host that PREFIXES it
```

## Demonstrated

1. **`patchapply` writes and deletes outside the tree.** `strip_prefix()` (editors/patchapply.c:92) strips `a/`/`b/` and never rejects `..` or an absolute path. `--- /dev/null` + `+++ b/../../../tmp/x` created the file; `+++ b//tmp/x` created it too; a `+++ /dev/null` hunk deleted a file outside the tree. Applying a patch from a PR is the intended use.
2. **`run` writes through a planted symlink.** `<run-dir>/stdout` opens `O_CREAT|O_TRUNC` without `O_NOFOLLOW` (coreutils/run.c:3050); a pre-created `stdout -> target` made the guest's output overwrite `target`.
3. **The job root is a predictable, unauthenticated `/tmp` path.** `job` uses `$TMPDIR/busybox-jobs`, calls `mkdir(root, 0700)` and ignores the result (miscutils/job.c:680), never checking that an existing root is a directory the user owns. Whoever creates it first owns the directory whose `stdout`/`stderr` the victim then opens — where finding 2 becomes cross-user.
4. **`bat --style=changes` runs `git` from PATH.** `posix_spawnp(&pid, "git", …, environ)` (miscutils/bat_applet.c:131); a hostile `git` earlier in PATH ran.

## Also worth fixing, from reading

- `job status|send|stop <id>` uses the id as a path segment (job.c:817,845,867): `job status ../outside` printed a file outside the root.
- `run --ctl PATH` calls `unlink(PATH)` before `mkfifo` (run.c:1876): pointing it at a real file deletes it. The FIFO is the control channel, so any same-user process can inject stdin and signals — a FIFO carries no peer credentials.
- git credential lookup matches with `strncmp(at + 1, host, strlen(host))` (git_net.c), a prefix test, so a shorter hostname receives another host's stored password; credentials are also offered over plain `http`.
- `rg -z` decompresses without a size bound before `--max-filesize` is consulted; `rg`'s PCRE2 engine treats its match limit as "no match", so adversarial input can flip an answer silently.
- `vendor/fetch-vendor.sh` fetches Lua/SQLite/zstd/PCRE2/tree-sitter tarballs and 39 grammars with no digest or signature check, and trusts an existing cache file.

## The pattern

`editors/replace.c` and `editors/writefile.c` already do this correctly — `lstat`, refuse the symlink unless `--follow`, `mkstemp` for the temp, `rename` to install. `patchapply` and `run` were written without copying that pattern, and both are fixed by following it.
