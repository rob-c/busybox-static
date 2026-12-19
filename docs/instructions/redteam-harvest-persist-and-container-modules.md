---
title: "redteam: harvest, persist, container, and multi-image sweeps"
kind: "instruction"
summary: "`redteam` now harvests secrets without printing them (mask + sha256), enumerates installed persistence, decodes the container escape surface, and sweeps several `--root` images in one run with labelled findings."
tags: [redteam, harvest, secrets, persist, container, multi-root]
created: "2026-12-19T00:50:41.887Z"
updated: "2026-12-19T00:50:41.887Z"
---
`redteam` gained three modules that answer questions the previous rounds did not: what secrets are already on this disk, what persistence is already installed, and how far this container is from the host. Plus one image sweep and two output/gate refinements, none of which cost a new option.

```mermaid
flowchart LR
  A["harvest<br/>14 patterns x credential files"] --> R["finding: location,<br/>mask, sha256"]
  B["persist<br/>keys, hooks, agents, cron"] --> R
  C["container<br/>runtime, CapEff, mounts"] --> R
  R --> D["--root A,B<br/>artefact prefixed with the image"]
  D --> E["-F table | -t 'k8s,!legacy' | --fail-on new"]
```

## harvest: secrets, never printed

Fourteen fixed patterns (private keys, AWS key id and secret, GitHub/GitLab/Slack/Google/OpenAI/Anthropic/Stripe tokens, connection strings with a password, JWTs, `password=` assignments) over a fixed list of credential files plus the dotfiles in `$HOME`. No tree walk, 1 MiB per file.

Each pattern also carries a literal prefilter (`AKIA`, `-----BEGIN `, `aws_secret_access_key`), so the regex engine only runs on lines that could match. On a target without POSIX regex (the `_WIN32` build) the literal *is* the match: harvest still reports the finding, with the mask and the hash taken from the literal, instead of silently finding nothing.

A match is never echoed. Evidence is the location, a masked preview and a hash:

```
/.aws/credentials:1: AKIA...MPLE (sha256 1a5d44a2dca19669)
```

That is enough to prove two reports saw the same secret without putting it in a ticket. `-p` adds `HARVEST-KEY-READABLE` (PROVEN) when a private key can be read end to end.

## persist: what is already here

Read-only enumeration of `ld.so.preload`, `rc.local`, `pam_exec.so` in the auth/sudo stacks, `AuthorizedKeysCommand`, `authorized_keys` lines (a `command=` entry is `PERSIST-KEY-COMMAND`, HIGH), shell startup files that fetch or decode (`curl`, `wget`, `base64 -d`, `/dev/tcp/`, `nc -e`, `eval $(`), `~/.ssh/config` `ProxyCommand`/`LocalCommand`, XDG autostart entries, launchd plists (only `Program`/`ProgramArguments`, never every `<string>`), and non-localhost `hosts` entries. As root it also reads the other accounts' shell hooks under `/home`.

## container: the escape surface

Runtime from cgroup markers, `/.dockerenv`, `/run/.containerenv`, `KUBERNETES_SERVICE_HOST`; `CapEff` decoded per capability with the escape each unlocks (`CAP_SYS_ADMIN`, `CAP_SYS_MODULE`, `CAP_SYS_RAWIO`, `CAP_NET_ADMIN`, `CAP_SYS_PTRACE`, `CAP_DAC_READ_SEARCH`, `CAP_SYS_CHROOT`), all-caps as `CTR-PRIVILEGED`; `Seccomp: 0`; `mountinfo` hostPaths (`docker.sock`, `containerd.sock`, `/var/lib/docker`, `/var/lib/kubelet`, `/proc/sys`, host `/` read-write); pid 1's readable environment; a writable `/dev/kmsg`. Under `--root` it reports nothing about the live host.

## Images in one run

`--root DIR` still takes one directory, and now a comma list sweeps several. Each finding is labelled with the image it came from, and `rt_add()` keeps two findings that share an id and a relative path apart:

```
$ busybox redteam config --root /mnt/img-a,/mnt/img-b --only harden -q
sev=MED … id=HARDEN-HOSTS … artifact=img-a:/etc/hosts
sev=MED … id=HARDEN-HOSTS … artifact=img-b:/etc/hosts
```

`-n` names the image per module (`would run module perms on img-a`). Duplicate basenames become `name#2`.

## Three refinements, no new options

- `-t 'keep,!legacy'` — a `!` entry in the tag list is an exclusion, the same shape as `-E`.
- `-F table` — aligned columns (`SEV SCORE ID STATE ARTIFACT`).
- `--fail-on new` — exit 3 only for findings the baseline did not have; pairs with `-Q`.

## Two traps from this round

- **Double-rooting.** Under `--root`, `rt_home()` already returns the root, so `rt_rp(home + "/.aws/credentials")` produced `<root><root>/.aws/credentials` and harvest found nothing. Anything built from `rt_home()` must not go through `rt_rp()` again — `rt_home_path()` is the helper.
- **A literal `*/` inside a comment.** The comment text `/home/*` closed the block comment early and the next lines became code; the compiler reported it 8 000 lines later.

Tests: 171 checks on macOS, 171 on Linux (one skip without `jq`), green under ASan+UBSan. A platform-blind assertion is its own trap: a macOS-only check cannot prove a `--fail-on new` transition, so the fixture uses `/etc/environment`, which is checked everywhere.
