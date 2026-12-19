---
title: "Patch regen scripts need system git, or they overwrite the patch with garbage first"
kind: "gotcha"
summary: "The patch regen scripts call bare `git commit -qm`, which busybox git rejects — run them with system git first on PATH, or step 5 writes a giant broken patch (with box/freebsd leaks) before the self-checks run."
tags: [git, patches, regen, busybox-git, patch-series, tooling]
created: "2026-12-14T14:12:40.623Z"
updated: "2026-12-14T14:12:40.623Z"
---
Running `scripts/regen-dial-catch-patch.sh` (and the ssh one) under pi's managed PATH kills the patch series twice over. The scripts call bare `git`, which resolves to the managed busybox git — which does not support `git commit -qm`. The base commit silently never happens, `git diff --cached` then diffs the whole tree against nothing, and the script's step 5 writes the patch BEFORE the step 6 self-checks: `patches/0113-...patch` is left as a 461,189-line broken file containing every other in-flight feature (box, freebsd, sqlite), and the first complaint is the leak check, not the real cause.

```text
regen script                    what happens under the managed PATH
-----------                     --------------------------------------
git archive HEAD               fine (read-only)
patch 0001..0112               fine
git init / add -A              fine
git commit -qm base0112        BUSYBOX GIT: '-qm' not supported -> NO COMMIT
copy PURE files + surgery      fine
git diff --cached              whole tree vs NOTHING -> 461k-line diff
write $OUT                     broken patch now ON DISK
self-checks                    die on '"box"' leak -- after the damage
```

Run the regen scripts with system git first on PATH:

```bash
PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH" ./scripts/regen-dial-catch-patch.sh
PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH" ./scripts/regen-ssh-patch.sh
```

## The tell

The regen's first output line is `git: '-qm' is not supported by busybox git (use system git)` — that line is the whole diagnosis; anything after it operates on an empty base. The related earlier note (`busybox-git-push-failed-because-the-credential-helper-lookup`) is the same class: the managed busybox git is fine for the subset it implements and silently wrong for the rest.

## Also: a regen leak check can be your own code

`grep '"box"'`/`'__FreeBSD__'` fire on legitimate new content too — dial.c gained a `#elif defined(__FreeBSD__)` sysctl branch for self-executable resolution and tripped the FreeBSD-patches-own-that-content rule. When a regen leak points at lines you just wrote, either move the content to the patch series that owns the topic or write it without the guarded token (the committed fix uses procfs fallback paths that need no `__FreeBSD__`).
