---
title: "redteam: hardening module, plugins, templates, and the 32-option budget"
kind: "instruction"
summary: "`redteam` gains a 40-check `harden` module, JSON-line plugins, report templates, baseline diffing, pack variables/include, `-j` parallel scans, port sets and one case directory — and the CLI shrank because getopt32 gives only 32 option bits."
tags: [redteam, harden, plugin, template, baseline, getopt32, parallel]
created: "2026-12-19T00:24:58.162Z"
updated: "2026-12-19T00:24:58.162Z"
---
`redteam` now carries its own hardening checks, takes findings from any program, renders your template, diffs against a previous run, keeps a case directory with hashed artifacts, and scans many ports at once. The CLI also got smaller: nine flags became five because a 32-bit option mask is a hard limit, not a preference.

```mermaid
flowchart LR
  A["modules<br/>recon users kernel groups suid caps sudo pkexec cron path<br/>perms sockets nfs units ssh secrets services mounts cloud<br/>harden windows expose"] --> F["finding table<br/>(id, artifact, sev, state)"]
  B["--rules packs<br/>check/when/matcher/prove"] --> F
  C["--plugin CMD<br/>JSON line per finding"] --> F
  F --> S["score 0-10<br/>sev + state + chain"]
  F --> D["--baseline FILE<br/>new / known / fixed"]
  F --> O["-F text|json|ndjson|sarif|junit|csv|md<br/>-M template"]
  F --> K["-k DIR<br/>notes + artifacts + sha256"]
  S --> X["--fail-on score:N"]
```

## The hardening module (`--only harden`)

Forty table-driven checks where a write, a parse or a boot becomes root: `ld.so.preload`, `ld.so.conf.d`, `/etc/environment`, `profile.d`, `rc.local`, PAM directories and `pam_permit.so` in `common-auth`/`system-auth`/`sudo`, polkit `rules.d` and `50-local.d`, sudo timestamp dirs, `/etc/logrotate.d`, `apt.conf.d`, `modprobe.d`, cron spool and `cron.d`, `systemd/system`, `LaunchDaemons`, `periodic/daily`, `/etc/hosts`, `resolv.conf`, `ssh_config`, `gitconfig`, `rsyslog.conf`, root's home and `authorized_keys`, plus sysctls (`kptr_restrict`, `dmesg_restrict`, `unprivileged_bpf_disabled`, `unprivileged_userns_clone`, `yama.ptrace_scope`, `protected_hardlinks`, `protected_symlinks`, `perf_event_paranoid`), macOS TCC database (read and write), `csrutil status`, `spctl --status`. Each carries CWE, ATT&CK, and a next step; `-p` proves writability with `open(O_WRONLY)`.

Host-only checks (sysctl, `csrutil`, `spctl`) are skipped under `--root`, so a fixture is reproducible. As root, "writable" is meaningless, so the module falls back to group/other mode bits instead of reporting everything.

## Flexibility additions

- **`-X CMD` / `--plugin CMD`** — any program can inject findings: one JSON object per line (`id`, `severity`, `state`, `category`, `artifact`, `title`, `evidence`, `poc`, `cwe`, `attack`). The plugin gets `REDTEAM_MODE`, `REDTEAM_ROOT`, `REDTEAM_HOSTS`, `REDTEAM_PORTS`. A non-zero exit is itself a `PLUGIN-FAILED` REFUTED finding — a check that did not run must never look like one that passed.
- **`-M FILE` / `--template`** — your report shape: `{{host}} {{mode}} {{count}} {{crit}}…`, and inside `{{#findings}}…{{/findings}}` the per-finding `{{id}} {{severity}} {{score}} {{state}} {{artifact}} {{title}} {{evidence}} {{poc}} {{cwe}} {{attack}}`. An unknown key is left visible on purpose.
- **`-Q FILE` / `--baseline`** — compare with an earlier JSON run; each finding is new or known, and anything the baseline had and this run does not becomes `BASELINE-FIXED`. That is the re-audit-after-remediation loop.
- **`-V k=v[,k=v]`** — `@k@` inside packs is substituted, so one pack serves many targets.
- **`include PATH`** in a pack pulls another pack in (relative to the including file, depth ≤ 8).
- **`-j N`** — expose keeps N connects in flight with `poll()`; `--rate` still gates the whole sweep and `--timeout` each connect.
- **`-P`** takes port sets (`web`, `db`, `k8s`, `infra`, `ci`, `all`) and service names (`redis`, `postgres`, `kubelet`, …); a target line may say `host:redis`.
- **`-k DIR`** — one case directory: per-finding notes, `manifest.json`, and every artifact copied with its sha256 in `collected.json` (bounded by `collect-max`, a profile key, default 4 MiB).
- **Scoring** — `score=9.5` in text, `"score"` in JSON/SARIF, a column in CSV/MD; `--fail-on score:N` gates on it (and replaces the severity gate when given).

## The option budget is 32, and that is why the CLI shrank

`getopt32` stores flags in a `uint32_t`; an option past the 32nd gets no bit **and no vararg**. The compactions that bought room: `-b` folded into `-B FILE[#sh|json|md]`, `-C` folded into `-c FILE#SECTION`, `-N` folded into `-E '!host'`, `-e` folded into `-k` (the case directory writes both), and `-a` folded into `-p` (proving a payload and authorising a rule that runs a command are the same act). Two long names may share one short letter (`--deny`→`E`, `--evidence`→`k`, `--chain-format`→`B`, `--allow-exec`→`p`), which keeps old command lines working.

## One trap found here, worth the paragraph

A missing colon in the optstring (`"...nukj:"` instead of `"...nuk:j:"`) shifted **every** later option's argument by one slot: `--plugin NAME=CMD` landed in `--jobs`, which died with `invalid number 'acme=…'`. The symptom is always "option X got option Y's value", and the cause is always the optstring, never the vararg list. Print the optstring and the arg chars side by side when it happens.

Also: `bash tests/redteam.sh` trips a **UBSan report in `decompress_bunzip2.c:323`** on any applet that prints usage (`ls --nope` does it too) — upstream busybox's `base = … - 1` idiom, flagged only under `SANITIZE=1`. Not this applet's bug; ignore it when reading sanitizer output for redteam.

Tests: 145 checks macOS, 144 on Linux (one skip without `jq`), green under ASan+UBSan.
