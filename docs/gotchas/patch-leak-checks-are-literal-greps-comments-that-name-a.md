---
title: "Patch leak-checks are literal greps: comments that name a forbidden token fail them"
kind: "gotcha"
summary: "Regen-script leak checks grep the whole patch text — a comment that merely NAMES a forbidden token (__FreeBSD__) fails the check; scan added lines only."
tags: [regen, patches, leak-check, grep, comments, regen-dial-catch]
created: "2026-12-14T15:37:29.689Z"
updated: "2026-12-14T15:37:29.689Z"
---
The patch leak-checks in the regen scripts grep the EMITTED PATCH text, so a comment in a source file can fail a regen that has nothing to do with the code the comment describes. Writing "Deliberately no __FreeBSD__ branch" in src/networking/revterm.h made regen-dial-catch-patch.sh die with `LEAK: '__FreeBSD__' found` — the token was in prose, not code. Same family: `box_` matched `busybox_main` in hunk CONTEXT lines, and `BB_VENDOR_LIBGIT2` appears as context right next to the caps list. Write the comment to describe the constraint without naming the token, and when you add a leak check, scan only ADDED lines.

## How the pieces fit

```mermaid
flowchart LR
    A["source file<br/>(comment names a token)"] --> B["regen script copies file whole"]
    B --> C["emitted patch text"]
    C --> D{"leak check:<br/>grep the whole patch?"}
    D -->|yes — the bug| E["false LEAK on prose/context lines"]
    D -->|scan added (+) lines only| F["only real bleed-through fails"]
    G["base construction"] -->|"patch -N, .rej deleted"| H["later incremental patches<br/>silently already-applied"]
```

The related convention worth restating: the regen scripts take their feature's files WHOLE from the working tree, so they fold in whatever else is in flight in those files, and base construction silently discards .rej files from later incremental patches (their content is already in the regenerated whole-file patch). A patch's OWN self-checks must therefore be strict: apply cleanly onto its base and reproduce its files byte for byte. And they need SYSTEM git first on PATH — the busybox git applet rejects `commit -qm` (already recorded in the regen-scripts-need-system-git gotcha).

## How to write a new leak check

- Scan only added lines (`line.startswith('+')` minus `+++`); context lines legitimately contain other features' identifiers.
- Prefer exact identifiers of the other feature's entry points (`box_run`, `sniff_main`, `proxy_main`) over prefixes that match common names (`box_` matches `busybox_main`).
- A source comment describing why a token is absent should paraphrase, not quote, the token.
