---
title: "busybox git push failed because the credential helper lookup was unscoped"
kind: "gotcha"
summary: "`remote authentication required but no callback set` means the callback found no credentials: git applet read only `credential.helper`, never the URL-scoped key gh writes; fixed with URL-ordered multivar lookup, a real dry-run and full refspec resolution."
tags: [git, push, gh, credentials, libgit2, gotcha]
created: "2026-12-11T16:19:05.860Z"
updated: "2026-12-11T16:19:05.860Z"
---
`git push` from the managed busybox applet failed with `git: push: remote authentication required but no callback set` even though the credential callback was installed and `~/.gitconfig` had `credential.https://github.com.helper = !/opt/homebrew/bin/gh auth git-credential`. The message is libgit2's wording for a callback that returned `GIT_PASSTHROUGH`, i.e. "I have no credentials", not "no callback". The callback only read the unscoped `credential.helper`, which git does not consult when a URL-scoped key exists.

## Three bugs, one symptom

- **Unscoped helper lookup**: git resolves `credential.<url>.helper`, then `credential.<scheme://host>.helper`, then `credential.helper`, each as a multivar tried in order. Fixed in `miscutils/git_net.c` (`query_credential_config`, `helper_scan_cb`) — patch 0105.
- **`--dry-run` was a local echo**: it printed and returned before `git_remote_push`, so it could not report an auth failure (2 ms, no network). It now connects with the same callbacks, lists remote heads and prints `[new branch]`/`[would update]` — patch 0105.
- **`git config --replace-all` / `--add` were unsupported**, so `gh auth setup-git` bailed out with `'--replace-all' is not supported by busybox git (use system git)`. Patch 0104.

Refspec resolution was also too literal: `push origin HEAD:refs/heads/master` worked while `push origin main`, `push origin HEAD` and `push origin HEAD:master` reported "src refspec does not match any existing object". Sources and destinations now resolve like git, and a remote argument may be a URL or a path.

## How to verify without writing to a remote

- `git push --dry-run origin HEAD:refs/heads/probe` — now authenticates for real (≈0.7 s against GitHub) and writes nothing.
- `BB_GIT_HTTP_TOKEN=bogus git push --dry-run …` — must exit 1 with the auth error; if it exits 0 the callback is being bypassed again.
- `HOME=$(mktemp -d) gh auth setup-git` with `GITHUB_TOKEN` set — must write `[credential "https://github.com"] helper = ` then `helper = !…/gh auth git-credential`.

```mermaid
flowchart LR
  A["git push"] --> B["cred_cb asks for a helper"]
  B --> C{"credential.<url>.helper?"}
  C -->|"was ignored: only the unscoped key was read"| D["GIT_PASSTHROUGH"]
  D --> E["'remote authentication required but no callback set'"]
  C -->|"now queried per URL, multivar in order"| F["gh auth git-credential get"]
  F --> G["username + token, push proceeds"]
```
