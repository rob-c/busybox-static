---
title: "redteam: remote targets, package provenance, coverage and graph output"
kind: "instruction"
summary: "`redteam` scans remote hosts through `ssh:`/`exec:` target lines with labelled findings, attributes setuid binaries and package ages offline, reports what it did not check, and emits a Graphviz attack path."
tags: [redteam, remote, ssh, packages, coverage, dot, graphviz]
created: "2026-12-19T01:16:13.903Z"
updated: "2026-12-19T01:16:13.903Z"
---
`redteam` can now scan a host on the other end of a command, attribute a setuid binary to the package that installed it, age the packages in a mounted image, say what it did *not* check, and draw the result as a graph. All four cost no new options.

```mermaid
flowchart LR
  T["--targets FILE"] --> L["local finding engines<br/>(modules, packs, plugins)"]
  T -->|"ssh:user@host"| S["ssh -o BatchMode=yes …<br/>busybox redteam MODE -F ndjson"]
  T -->|"exec:CMD"| X["run CMD, read ndjson"]
  S --> I["rt_ingest_json()"]
  X --> I
  L --> F["finding table"]
  I -->|"artifact = host:path"| F
  F --> C["coverage accounting<br/>ran / findings / not-run reason"]
  F --> D["-F dot<br/>nodes + chain edges"]
```

## Remote targets

A targets line may be `ssh:user@host` or `exec:CMD`. Both run the same NDJSON protocol the plugins use, and every finding arrives labelled with its source:

```
$ busybox redteam config --targets hosts.txt -q
sev=CRIT cat=privesc/ssh id=R-SSH-ROOT state=PROVEN score=10.0 artifact=deploy@10.20.30.40:/etc/ssh/sshd_config
sev=INFO cat=remote     id=REMOTE-DONE  artifact=deploy@10.20.30.40
sev=MED  cat=remote     id=REMOTE-FAILED state=REFUTED artifact=dbserver
```

Nothing is hidden and nothing is guessed: `-n` prints the exact command

```
would run: ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new deploy@10.20.30.40 'busybox redteam config -F ndjson -q -s INFO'
```

a host outside `-E/--scope` is refused before any connection, and a remote that fails becomes `REMOTE-FAILED` REFUTED — an unaudited host must never look like a clean one. `exec:` exists so the protocol can be exercised without an sshd, and so a fleet tool that already has its own transport (a bastion wrapper, `kubectl exec`, a container runtime) can be plugged in with one line.

## `packages`: provenance and age, offline

Reads `/var/lib/dpkg/status` or `/lib/apk/db/installed` directly — no chroot, no package manager — plus `/etc/os-release`:

```
$ busybox redteam packages --root /mnt/image -q
sev=HIGH cat=config/package id=PKG-SUDO-CVE-2021-3156  artifact="sudo 1.8.27-1ubuntu1"
sev=HIGH cat=config/package id=PKG-SUDO-CVE-2019-14287 artifact="sudo 1.8.27-1ubuntu1"
sev=MED  cat=config/package id=PKG-OPENSSH-OLD          artifact="openssh-server 1:7.6p1-4ubuntu0.3"
sev=CRIT cat=config/package id=PKG-BASH-SHELLSHOCK      artifact="bash 4.2-2ubuntu2"
sev=HIGH cat=config        id=PKG-DISTRO-EOL            artifact="ubuntu 16.04"
sev=INFO cat=recon         id=PKG-RELEASE               artifact=ubuntu
```

Eleven version rules (openssh, sudo ×2, bash, openssl, tar, polkit, python3, containerd) with an epoch-aware comparator, and seven distro end-of-life rows. Then the question no permission bit answers — *who owns this setuid binary* — by reading the package manager's own file lists:

```
sev=INFO cat=recon id=PKG-OWNER   artifact=/usr/bin/myhelper  "owned by acme-tools"
sev=MED  cat=privesc id=PKG-UNOWNED artifact=/usr/bin/stray   "no package owns it"
```

An unowned setuid binary on an image is the strongest single signal that someone built it there.

## Coverage accounting

Every selected module records whether it ran, what it added, and why it did not run. JSON carries `"coverage"`, text gets `not run: units(not on this platform)`, Markdown gets a `## Coverage` table. This exists because a report that silently omits a module is indistinguishable from one that checked and found nothing.

The mask applies **only to a live host**: with `--root`, a Linux image inspected from a Mac must still have its systemd, capability and pkexec checks run. Getting that backwards broke a test that had passed for three rounds — the platform mask described the *inspector*, not the *inspected*.

## `-F dot`

```
digraph redteam {
  "HARDEN-HOSTS|/etc/hosts" [label="HARDEN-HOSTS\n/etc/hosts\nMED CONFIRMED 5.5", fillcolor="#fff3cd"];
  "CHAIN|/etc/sudoers" -> "SUDO-NOPASSWD-ALL|/etc/sudoers";
}
```

Nodes are findings coloured by severity, edges are the chains pointing at the finding they were built from — a report opens as a path instead of reading as a list.

## The build trap of this round

Twice in one session a green `./build.sh` left a **stale binary**: the object was newer than the link and the mtime check skipped the relink, so a fixed bug still reproduced. The tell is `ls -la build/<target>/busybox src/miscutils/redteam.c` showing the source newer than the binary. When a fix "does not work", check that first, then read the code.

Tests: 200 checks on macOS, 199 on Linux (one skip without `jq`), green under ASan+UBSan.
