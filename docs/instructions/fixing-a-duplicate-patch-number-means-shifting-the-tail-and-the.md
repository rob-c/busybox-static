---
title: "Fixing a duplicate patch number means shifting the tail and the prose"
kind: "instruction"
summary: "Two 0076s were fixed by shifting 0076-ts-langs to 0077 and 0077–0089 to 0078–0090, proven by patch-reconstruct reporting 0 differing, with CHANGELOG numbers shifted to match."
tags: [patches, patchcheck, reconstruct, changelog, workflow]
created: "2026-12-09T15:48:47.366Z"
updated: "2026-12-09T15:48:47.366Z"
---
`patches/` carried **two files numbered 0076** — `0076-appletlib-list-single-write.patch` and `0076-ts-langs-unified-symbols.patch` — from two different sessions, which `patchcheck` reports as `bad=1: numbering gap: expected 0077`. Both are real patches touching different files, so the fix is not to delete one: shift everything from the second 0076 onward by one, keeping the *relative* order identical so no hunk's context changes.

## The shift, and the proof

```sh
# descending, so a shifted number is never shifted twice
for n in 0089 0088 … 0077; do next=$((10#$n + 1)); mv patches/${n}-*.patch patches/${next}-…; done
mv patches/0076-ts-langs-unified-symbols.patch patches/0077-ts-langs-unified-symbols.patch
```

Both gates then pass: `billbox patchcheck -d patches` → `checked=90 bad=0`, and `tests/patch-reconstruct.sh` → `patches applied: 90 / hard apply errors: 0 / files differing: 0 / OK: patches/ reproduces src/ exactly`. The reconstruction gate is what makes this safe to do at all — renaming patches changes their apply order, and only a 0-differing reconstruction proves the order still reconstructs `src/`.

What moved: 0076-ts-langs → 0077, and 0077…0089 → 0078…0090. Nothing below 0076 moved.

## The part everyone forgets: the prose

`build.sh`, `RELEASING.md` and `pack-release.sh` do not name patch numbers, but `CHANGELOG.md` does, in eight places (the four `Unreleased` headings, one body reference, and the two `patches 0059–0084` / `0069–0084` ranges in the 0.10.0 entry). All were shifted in the same pass, descending, and then checked against reality: every `patch 00NN` and `patches 00NN–00NN` in the file now resolves to a file that exists.

```mermaid
flowchart LR
  A["two 0076s"] --> B["shift 0076-ts-langs -> 0077"]
  B --> C["0077..0089 -> 0078..0090"]
  C --> D["patchcheck: bad=0"]
  C --> E["patch-reconstruct: 0 differing"]
  C --> F["CHANGELOG numbers shifted + verified to exist"]
```
