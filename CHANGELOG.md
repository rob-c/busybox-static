# Changelog

## 0.13.0 (2026-12-28) — `bb.applet()` in-process argv fix, pi-usage audit (patch 0226)

### `bb.applet()` in-process path no longer corrupts Lua strings (patch 0226)

- The no-fork fast path (0224) passed Lua's interned string pointers straight to `run_nofork_applet()`. Applets that write into argv — `basename` via `bb_get_last_path_component_strip()` — corrupted the Lua heap; `for i=1,200 do bb.applet("basename",{"x"}) end` SIGSEGV'd after ~6 iterations while dirname/realpath/readlink/echo/true/printf survived.
- Applet name + arguments are now copied into a local 8 KB mutable buffer before the in-process call. 500 in-process `basename` calls pass; regression check added to `tests/lua-helpers.sh` (48 → 49 checks).

### Docs

- pi-usage audit notes: `docs/discoveries/pi-usage-audit-how-much-busybox-could-have-satisfied-directly.md` (31-day corpus of 87k–91k shell commands against this build: ~3.8–5.0 ks/month reachable, hard floor ~47%) and `docs/gotchas/pi-usage-audit-refresh-method-and-post-0226-gap-facts.md` (corpus rebuild recipe, 32-day mtime filter, post-0226 gap facts).
- `docs/reference/families/coreutils.md` cross-links refreshed by the docs index.

## 0.12.0 (2026-12-26) — the binary describes its own extension surfaces: one-binary Lua engine + agent output contract + incident networking kit + bd/prek drop-ins (patches 0179–0225)

### `lua --api`: the machine-readable registry of every `bb.*` binding (patch 0225)

- A compiled-in registry (69 entries: 42 functions, 26 kernel/bus tables, 1 value, #ifdef-gated like `bb_funcs[]`) read three ways: `lua --api` (text), `lua --api --format json` (one `{"schema":1,"count":69,"bindings":[...]}` object), and the `bb.api()` Lua binding (`{n=, {name=, kind=, sig=, doc=}}`, mirroring `bb.tools()`).
- A reflection test (`tests/lua-helpers.sh`) walks `pairs(bb)` against the registry and fails on any drift — verified 0/0/0 on darwin-arm64 **and** linux-arm64.
- `--caps --tools` gains a truthful `sh` row: the agent options ash has taken since 0138 (`--format json`, `--max-bytes`, `--timeout`, `--timestamps`, `--pty*`, `--brief`), with `"budget":true`/`"next":"run_id"` because they dispatch through `run`; `ash --help` documents all ten.

### Agent output contract: shared ceiling, budget objects, cursors (patch 0223)

- `BUSYBOX_MAX_OUTPUT_BYTES` is one shared env ceiling over every budget flag: it can lower any budget, never raise one, and junk is ignored. Every budgeted applet (`peek`, `replace`, `run`, `log`, `job`, `search`, `files`, `brief`, `http`, `sqlite`, `ast`, `check`) reports `{"budget":{"bytes":N,"source":"env|flag|default}}` in JSON and `budget=N src=` in text.
- Truncation is data: continuation cursors (`next:{"from_byte":N}`, `{"after":"name"}`, `{"path":...,"line":N}`) feed back verbatim (`--from-byte`, `--after`, `--after PATH:LINE`); `check` preflight-validates whole case tables and `search` resumes past stale-file cursors with `STALE_INPUT` exit 1.
- `--caps --tools` is now the truth table: per tool, exit codes, real budget capability and cursor kind.

### The one-binary Lua engine (patches 0220–0224)

- `bb.*` data helpers: `csv_parse`/`csv_encode` (RFC4180-lite), `http` (mbedTLS, transport errors never raise), JSON/CSV/SQLite/jq/PCRE2/tree-sitter/libgit2/zstd bindings.
- `bb.run` with timeout/cwd/stdin opts; `--server` NDJSON coprocess hardened with timeouts (~18–35 µs/request measured); `bb.applet` runs any of the 400+ applets from Lua — NOFORK applets in-process at ~58 µs (`bb.nofork` says which); `bb.tools()`/`bb.version()`.
- `bb.sys`/`bb.gpio`/`bb.i2c`/`bb.usb`/`bb.net`/`bb.raw`/... kernel and bus sub-tables, `bb.caps()` capability probe.

### Incident networking & hardware kit (patches 0179–0194)

- WiFi: ap debugging from the files the kernel already keeps, survey/diagnose/live-scan, link selftest + roam watch, monitor-mode capability ladder (Darwin probes Apple80211 by dlopen, never links).
- Cross-layer diagnostics: `netdiag` (tcp/arp/pcap/netfix-apply/bgp/udp/mcast rules, TLS), `netaddr`, cross-platform full `arp`, DHCP partial-failure diagnostics, multicast debug/craft/service.
- Packet paths: `tunfix` intercept/rewrite engine with fanout, `pktfix` (conditionals, presets, tcprelay, dual-stack NAT, stats, SNAT, pcap-tee, SIGHUP).
- Bluetooth: controller/device/HCI traffic via btsnoop reading from any OS.
- New suites: `arp`, `wifi`, `bt`, `bt-harness`, `dhcp-diagnostics`, `mcast`, `netdebug-suite`, `netdiag-suite`, `tunfix-rewrite`, `kbus`.

### `bd` & `prek` drop-ins + managed tool parity (patches 0195–0219)

- `bd` (beads event log) in-binary: leases, batch, ready-json, beads JSONL export interop, merge slot, git sync, gates, reporting — covering a measured subset of the standalone tool.
- `prek` hooks without a venv: Python/Node/Lua direct, declared deps, dep-keyed envs + node_modules, venv builds, Go envs, exec util, try-repo, gc, slot guard, owned find-prog.
- Managed drop-in parity: `rg`/`fd`/`jq`/`yq`/`bat`/`git`/`curl`/`duckdb`/`sd`/`difft`/`gron`/`ast-grep`/`fzf`/`just`/`mlr`/`ninja` behavior-matched (`tests/managed-dropins.sh`), shellcheck five rules + dialect fixes (sc2035/sc2046), `gh repo --json` columns, `git diff --raw -z --filter`, `git rev-parse` parity, `syntax` (exact engines with grammar fallback).
- Parity harness: `parity-bd`, `parity-prek`, `parity-gh`, `parity-shellcheck`, `subset-coverage`.

### Also

- 53 new `docs/` notes (architecture/discoveries/gotchas/instructions) + regenerated applet reference; prune lists updated for the new applets; `tests/lua-helpers.sh` new (48 checks).
- Upstream pinned at `1.39.0.git aac079e` (unchanged from 0.11.0); upstream master has moved (`a0ac84f`) — the bump is deliberately not part of this release.

## 0.11.0 (2026-12-19) — Four-platform parity, all-OS grammar sidecars, global 24-bit RGB, container/security/profiler suite (patches 0086–0178)

### On-demand tree-sitter grammar sidecars on Linux & Windows (patch 0178)

- **All four platforms (11 release targets) now ship ~7.5–8.5 MB main binaries plus optional ~11 MB grammar sidecars (`libbb_grammars.{so,dylib,dll}`).**
- **Static Linux (`0 DT_NEEDED`):** `libbb_grammars.so` is linked with `-shared -nostdlib` (`0 DT_NEEDED`, 64K segment alignment) and loaded via a self-contained in-process ELF64 loader in `libbb/ts_langs.c`, shrinking `linux-amd64` (19.7 → 8.5 MB) and `linux-arm64` (19.0 → 7.9 MB) while keeping both binary and sidecar `FROM scratch` ready.
- **Windows:** Win32 `LoadLibraryA`/`GetProcAddress`/`GetModuleFileNameA` loader for `libbb_grammars.dll`, shrinking `windows-amd64.exe` (19.8 → 8.7 MB) and `windows-arm64.exe` (19.1 → 7.9 MB).
- **Search order & degradation:** `$BB_GRAMMARS` → beside binary → `../lib/libbb_grammars.{so,dylib,dll}`; missing sidecars degrade cleanly without crashing (`tests/grammar-sidecar.sh`: 20/20 on Darwin, static Linux Docker, and FreeBSD).
- **Container recipes (`containers/`):** `Containerfile.scratch` (~19 MB arm64 with sidecar, ~8 MB without), `Containerfile.alpine`, and `Containerfile.alma9`, plus `containers/build.sh`, `containers/test.sh`, and `rssh-entry`.

### Global 24-bit RGB truecolor across all tools (patch 0176)

- Unified truecolor engine (`bb_color.h`/`bb_color.c`) with 24-bit RGB default on TTYs across ~30 major native applets, `--help`/`--list`, and a universal auto-RGB stdout wrapper; rainbow octet/group coloring on MAC and IPv6 addresses; `ls`-equivalent file-type colors everywhere.
- Global flags `--color=auto|rgb|256|16|never`, `--no-color`, `BB_COLOR`, and `NO_COLOR`; pipes and JSON stay raw (`tests/rgb-all-tools.sh`: 94/94 on Darwin, Linux, and FreeBSD).

### `blueteam` v2 — secrets, cloud/K8s, hunt rules, HMAC-attested triage & SOC HTML (patch 0175)

- Added `secrets` (credentials/keys), `cloud` (K8s/kubelet/containerd), MITRE ATT&CK annotations, `hunt` IOC/YARA-style rule engine, `triage` HMAC-signed evidence manifests + `attest`, `min-score` policy gates, and interactive HTML SOC dashboard (`tests/blueteam-v2.sh`: 33/33).

### `tree` super-modes (`--proc`, `--scan`, `--hw`, `--mounts`, `--trace`), WireGuard client & `box` tunnel isolation (patch 0174)

- `tree --proc`/`--lsof`/`--deleted`: cross-platform open-files and deleted-file/deleted-executable tree explorer highlighting deleted running binaries in bold RGB red (`tests/tree-proc-color.sh`: 27/27 Darwin/FreeBSD, 26/26 Linux).
- `tree --scan`/`--net`: subnet host and open/listening port tree with rainbow MAC/IPv6.
- `tree --hw`/`--devices`/`--mounts`: physical devices, storage, OS drivers, device addresses, and mount trees.
- `tree --trace`: tree traceroute; minimal WireGuard client + proxy/tunnel exec, HTTP CONNECT proxy tunnel exec, and `box --ro-above DIR` read-only-above / RW-below filesystem & network isolation.

### `prof` v2 & v3 profiler suite + cross-platform `strace` (patches 0172–0173)

- `prof hw` (hardware PMC/IPC), `prof stat -T` (process-tree aggregation), `prof watch`/`guard` (breach alerts + forensic snapshots), `prof merge`, interactive HTML5 flame graphs + pprof Protobuf + differential regression gates (`-M`), and multi-way `prof bench` with MAD/CV histograms (`tests/prof-v3.sh`: 32/32).
- Cross-platform `strace` across Linux (`ptrace`), Darwin (`dtruss`/Mach), and FreeBSD (`ptrace`).

### Container networking & pentest debugging suite (patch 0171)

- Added `dnsq`, `sntp`, `iperf`, `ndp`, `mdns`, `ss`, `nstat`, `ethtool`, `fwstat`, `netmap`, `conntrack`, `ctraudit`, `cgstat`, `elfinfo`, `secscan`, `grpc`, `k8sprobe`, `imds`, `oci`, `ws`, and `traceroute`/`traceroute6` across Darwin, Linux, and FreeBSD (`tests/net-container-debug.sh`, `tests/container-stack-audit.sh`).

### reference set: 22 family pages, and a docs index that can see them (patch 0171)

- **The reference is one document per source directory**, not one file per applet:
  566 applet sections in 22 family pages, each family with an essay on why it
  exists and how its applets are built, and each applet with *what it does*, *how
  it does it*, *why that is useful*, *how it fails* and *where it fits*.
- **The reason is the documentation index's 800-file budget.** The per-applet
  layout had grown `docs/` to 965 files, so the indexer stopped inside
  `docs/reference/` and truncated the curated notes. `docs/` is now 423 files,
  394 indexed, and `docs_lookup({query: "clipboard OSC 52 tmux"})` finds
  `families/miscutils.md`.
- **Two generation defects fixed**: a usage block that stopped at the first
  non-`//usage:` line dragged the next applet's `_example_usage` into its own
  (`NOUSAGE_STR` sections), and the "shares its components with" line named half
  the family because every applet links `libbb.h`.
- `--check` now gates four things: every built applet has a section, every family
  page exists with front matter, every declared applet is documented exactly once,
  and `docs/` stays under 700 files so the index cannot truncate.
- Tests: none (documentation), the gate is the test: `applet names documented: 566
  in 22 family pages`, `applets the binary can run: 397`, `files under docs/: 423`.



### `clip`, `term`: the terminal contract over ssh, tmux and screen (patch 0170)

- **`clip`** (aliases `pbcopy`, `pbpaste`) — move text between stdin/stdout and
  the clipboard of the terminal you are sitting at: `copy`, `paste`,
  `copy-file`, `info`, `list`. Backends chosen by session shape: tmux
  `load-buffer`, GNU screen `register`, OSC 52 (the only channel that crosses
  ssh, DCS-wrapped inside tmux), and the native pbcopy/pbpaste, wl-copy,
  xclip/xsel tools. The escape goes to `/dev/tty`, so `cmd | clip copy` leaves
  the pipe clean; a native backend that cannot reach a display falls back to
  OSC 52 with a message; OSC 52 and screen pastes refuse with a reason.
- **`term`** — the session as data: class, per-fd tty, `$TERM`, window size,
  truecolor, OSC 52 viability, tmux pane, screen session, ssh connection;
  `-J` schema 1, `-c` class only, `-s` size only, exit 1 with no terminal.
- **`bb_tty.h` + `libbb/tty_detect.c`** — one detector for both applets and for
  `run`: three fstat calls plus the environment, no query that can hang.
- **`run --pty` follows a resize** — SIGWINCH is caught through a self-pipe in
  the existing poll loop, the parent's size is mirrored onto the guest's pty and
  the guest group gets SIGWINCH, so a tmux or screen pane resize reflows a
  full-screen guest. `--pty-size` disables the following.
- **`sshd` exports `SSH_CONNECTION` and `SSH_CLIENT`** — a program inside a
  session served by this binary could not tell it was over ssh before.
- `tests/tty-clip.sh`: 62 checks — detection matrix, a real pty with a mid-run
  resize, exact OSC 52 and DCS bytes, a live `screen` session, a private
  loopback sshd with `ssh -t`, and five negative cases. 45 passed / 2 skipped in
  a container. `tests/pty.sh` stays 100/100, `tests/ssh-client.sh` 91/0.



### `redteam`: reading the defender's baseline and waivers (patch 0168)

Last round used `blueteam`'s check catalogue; this one uses its artefacts.

- **`-Q` reads a `blueteam` baseline** (TSV, detected by `# blueteam-baseline`):
  `BLUETEAM-WOULD-DRIFT` for entries that **already** differ (HIGH for a setuid
  binary, MED for a file, with the recorded and current mode/hash in the
  evidence), `OPSEC-NOT-IN-BASELINE` for findings on paths their verify cannot
  see, `OPSEC-BASELINE-UNSIGNED` for a baseline with no inline
  `# hmac-sha256 =` line, and `OPSEC-BASELINE-SUMMARY` with the coverage counts.
- **`-Q` reads their waivers/policy file** (`CTL-…` lines, `ignore=`, `disable`):
  `OPSEC-IGNORED-PATH` (HIGH) for a prefix the drift check skips entirely,
  `OPSEC-WAIVED` for a control accepted as risk — with the expiry date when
  there is one, and called out when there is not — plus `OPSEC-WAIVER-SUMMARY`.
- `-Q` now dispatches on the file's own content across five shapes: findings
  report, state snapshot, case timeline, blueteam baseline, blueteam waivers.
- The blind-spot analysis only considers findings whose artifact is a real path,
  so a recon artifact like `ubuntu` is not counted as an unwatched file.
- Tests: 328 checks on macOS, 327 on Linux, green under ASan+UBSan; the suite
  drives `blueteam baseline` and `blueteam audit --waivers` to produce the
  artefacts it then reads.



### `redteam`: counter-measures derived from the blue-team catalogue (patch 0167)

`blueteam` was written as this applet's mirror; this round reads that catalogue
in the other direction and acts on it.

- **`opsec` module** — runs our own footprint through the controls the other
  team raises and names each one (`answers=CTL-IOC-STAGE`): `OPSEC-CHAIN-ARTIFACT`
  (CRIT) for `/tmp/.x`, `/tmp/.s`, `/etc/sudoers.d/.x`; `OPSEC-TEMP-LEFT` /
  `-TEMP-CLEAN`; `OPSEC-HISTORY` / `-HISTORY-CLEAN`; `OPSEC-LIVE-PROCESS`;
  `OPSEC-CASE-IN-TREE` / `OPSEC-CASE`; `OPSEC-INVARIANT` when none of the chain
  staging paths exist. Every finding carries the measure in its poc.
- **Counter-measures implemented, not advised**: `-j` temp files are
  `/tmp/.b<pid>.<n>`, mode 0600, never executable, and unlinked by the merge (a
  leftover is itself a finding); `-k` refuses to place the case directory inside
  anything being scanned, because a report inside the image is an artefact the
  next `blueteam verify` reports as drift.
- **`rt_path_under()`** — directory-boundary containment; the string-prefix
  version thought `/a/sroot-case` was inside `/a/sroot`.
- The suite asserts the mirror holds: staging `/tmp/.x`, `/tmp/.s` and
  `/etc/sudoers.d/.x` makes `blueteam ioc` fail three controls and `redteam
  opsec` report the same three artefacts.
- Tests: 309 checks on macOS, 308 on Linux, green under ASan+UBSan.



### `redteam`: fleet parallelism, UDP probes, baseline regressions (patch 0166)

- **`-j N` for remote targets** — N `ssh:`/`exec:` commands run at once, each
  writing NDJSON to a temp file and merged in target order, with a per-job
  deadline and a `SIGKILL` on the process group. Three one-second hosts: 4 s
  serial, 1 s with `-j 3`.
- **UDP probing** — `-P udp:53`, `udp:161`, `udp:123` (kind inferred) or
  `udp:PORT=raw|dns|snmp|ntp`. The payload is the protocol's own request; the
  answer is parsed. `NET-DNS-OPEN-RESOLVER` (HIGH, RA bit set),
  `NET-DNS-UDP`, `NET-SNMP-PUBLIC` (HIGH), `NET-SNMP-OPEN`, `NET-UDP-OPEN`.
  A silent port is not a finding, and a UDP-only list no longer expands the TCP
  sweep to its defaults.
- **`BASELINE-WORSE`** — the baseline stores severity and state, so a re-audit
  reports what moved from confirmed to proven, not only what is new.
- **`-l -i ID`** — prints a pack check matcher by matcher with the variables in
  play, for authors whose rule does not fire.
- Fixed on the way: the SNMP request was hand-counted BER with two wrong length
  fields (a device would have dropped it silently); it is now built inside-out.
- Tests: 286 checks on macOS, 285 on Linux, green under ASan+UBSan.



### `redteam`: listeners, auth logs, one platform gate (patch 0165)

- **`net` module** — reads `/proc/net/{tcp,tcp6,udp,udp6}`, resolves each socket
  inode to a pid through `/proc/<pid>/fd`, and asks the package database who owns
  that binary. `NET-LISTEN` (INFO), `NET-LISTEN-ANY` (MED, a sensitive port on
  every interface), `NET-UNOWNED-LISTENER` (HIGH, a listener whose binary no
  package installed), `NET-NOPROC` (REFUTED, with the reason: an image has no
  kernel, macOS has no `/proc/net`).
- **`logs` module** — auth log evidence: `LOG-SSH-ACCEPTED` with sources and
  counts, `LOG-AUTH-FAIL-SPIKE` at 20+ failures, `LOG-USER-CREATED` (HIGH),
  `LOG-USERADD`/`LOG-USERDEL`, `LOG-SUDO-COMMAND`, `LOG-EMPTY` (a cleared log)
  and `LOG-NONE`.
- **`rt_live_ok(mask)`** — one function decides every platform mask (module
  table, `hchecks[]`, `pchecks[]`, rule platform field). Three of the last four
  bugs were the same `--root`-vs-live confusion one level apart; the guard no
  longer has to be remembered at each site.
- **`-Q` reads a third schema** — `timeline.jsonl` lines carry `"schema":3`
  with the run hash and the previous run's hash, and `-Q timeline.jsonl` verifies
  the chain: `CASE-CHAIN-OK`, or `CASE-CHAIN-BROKEN` (HIGH) with the line number
  when a run is removed or reordered.
- Tests: 268 checks on macOS, 267 on Linux, green under ASan+UBSan.



### `redteam`: engagement bundle, triage queues, HTML (patch 0164)

- **Triage bucket** — every finding carries `now` / `week` / `quarter` / `note` /
  `ignore`, derived from score and evidence state, in text, JSON, NDJSON, SARIF
  properties, CSV and Markdown. `--fail-on` now takes a queue name as well as a
  severity, `score:N` or `new`.
- **The engagement bundle** — `-k DIR` writes `report.{json,sarif,md,csv,html,txt}`,
  `engagement.md` (queue counts, the act-now list, and a provenance block),
  `timeline.jsonl` (one line per run) alongside the notes, artifacts, state
  snapshot and chained receipt. One run, one directory, ready to hand over.
- **`-F html`** — a self-contained HTML report: inline stylesheet, severity
  colours, score and queue columns, coverage table, no scripts and no external
  assets.
- **`engage` mode** — every module, the chains, and the bundle, in one word.
- Fixed: `mod_harden` and `mod_persist` filtered each check by platform, so a
  Linux image inspected from a Mac reported nothing for `/etc/systemd/system`.
  The mask describes the live host; under `--root` the checks run.
- Tests: 254 checks on macOS, 253 on Linux, green under ASan+UBSan.



### `redteam`: state drift, chained receipts, report merging (patch 0163)

Four capabilities folded into flags that already existed (the CLI has used all 32
`getopt32` option bits since patch 0160).

- **State snapshot + drift** — `-k DIR` writes `state.json` (schema 2): mode,
  owner and SHA-256 for sudoers, shadow, PAM, sshd_config, ld.so.preload, hosts,
  environment, rc.local, the unit/cron/logrotate/polkit directories and the
  `$HOME` dotfiles an attacker edits. `-Q state.json` reports `STATE-ADDED`,
  `STATE-REMOVED`, `STATE-MODE`, `STATE-CONTENT` and a summary. `-Q` reads either
  format: schema 2 is a snapshot, schema 1 a findings report.
- **Chained receipts** — every run in a case directory writes `receipt.json` with
  the hash of its own findings, the snapshot hash, and `prev` = the previous
  run's hash. Editing or dropping a past report breaks the chain.
- **`report:FILE` targets** — merge a fleet's per-host reports into one document;
  each finding is labelled with the report it came from, and the merge is
  recorded as `MERGE-SUMMARY`.
- **`--only '!module'`** — exclusion in the module list, the same syntax as
  `-t 'k8s,!legacy'` and `-E 'allow,!deny'`.
- `rt_state_one_fp()` takes the filesystem path and the logical path separately:
  the double-rooting bug from patch 0161 reappeared in new code and this makes it
  impossible.
- Tests: 221 checks on macOS, 220 on Linux, green under ASan+UBSan.



### `redteam`: remote targets, packages, coverage, graph (patch 0162)

Four capabilities, no new options.

- **Remote targets** — a targets line may be `ssh:user@host` or `exec:CMD`. Both
  speak the plugin NDJSON protocol, findings arrive labelled `host:path`, `-n`
  prints the exact command, `-E` scope is enforced before any connection, and a
  failed host is a `REMOTE-FAILED` REFUTED finding rather than a silent gap.
- **`packages` module** — reads `/var/lib/dpkg/status` or `/lib/apk/db/installed`
  and `/etc/os-release` offline: eleven version rules (sudo Baron Samedit and
  `-u#0`, openssh, bash Shellshock, openssl, tar, polkit, python3, containerd),
  seven distro end-of-life rows, and provenance for every setuid binary
  (`PKG-OWNER`, or `PKG-UNOWNED` when no package claims it).
- **Coverage accounting** — every selected module records ran / findings / why
  not; `"coverage"` in JSON, `not run: …` in text, a `## Coverage` table in
  Markdown. The platform mask applies to a live host only, so a Linux image
  inspected from a Mac still gets its systemd/caps/pkexec checks.
- **`-F dot`** — Graphviz: nodes are findings coloured by severity, edges are the
  chains that lead to them.
- Tests: 200 checks on macOS, 199 on Linux, green under ASan+UBSan.



### `redteam`: harvest, persist, container, multi-image sweeps (patch 0161)

Three modules and a sweep, with no new options.

- **`harvest`** — fourteen secret patterns (private keys, AWS key id + secret,
  GitHub/GitLab/Slack/Google/OpenAI/Anthropic/Stripe tokens, connection strings,
  JWTs, `password=` assignments) over a fixed credential-file list and `$HOME`
  dotfiles. A match is never printed: evidence is `path:line: AKIA...MPLE
  (sha256 …)`, and `-p` proves a key can be read end to end.
- **`persist`** — what is already installed: `ld.so.preload`, `rc.local`,
  `pam_exec.so`, `AuthorizedKeysCommand`, `authorized_keys` (`command=` is HIGH),
  shell hooks that fetch or decode, `~/.ssh/config` `ProxyCommand`, XDG
  autostart, launchd agents, non-localhost `hosts` entries.
- **`container`** — runtime detection, `CapEff` decoded per capability with the
  escape each unlocks, `CTR-PRIVILEGED`, `Seccomp: 0`, hostPath mounts
  (docker/containerd sockets, `/var/lib/docker`, `/var/lib/kubelet`,
  `/proc/sys`, host `/` rw), pid 1's environment, writable `/dev/kmsg`.
- **`--root A,B`** sweeps several images in one run; findings carry
  `image:path` and stay distinct per image, `-n` names the image per module.
- `-t 'k8s,!legacy'` (tag negation), `-F table`, `--fail-on new` (baseline
  delta gate).
- Two bugs on the way: `rt_home()` is already rooted under `--root`, so
  `rt_rp(home + …)` double-prefixed and harvest found nothing (`rt_home_path()`
  fixes it); and a literal `*/` inside a comment text ended the comment early.
- Portability: each harvest pattern carries a literal prefilter, and where POSIX
  regex is unavailable (`_WIN32`) the literal is the match, so the module reports
  instead of silently finding nothing. windows-amd64 and freebsd-arm64 build
  clean.
- Tests: 171 checks on macOS and Linux, green under ASan+UBSan.



### `redteam`: hardening module, plugins, templates, baseline, parallel (patch 0160)

Raw capability and extensibility, plus a smaller CLI.

- **`harden` module** — 40 table-driven checks where a write, a parse or a boot
  becomes root: `ld.so.preload`, `ld.so.conf.d`, `/etc/environment`,
  `profile.d`, `rc.local`, PAM dirs and `pam_permit.so`, polkit `rules.d`,
  sudo timestamps, `logrotate.d`, `apt.conf.d`, `modprobe.d`, cron spool,
  `systemd/system`, `LaunchDaemons`, `periodic/daily`, `/etc/hosts`,
  `resolv.conf`, `ssh_config`, `gitconfig`, `rsyslog.conf`, root's home and
  `authorized_keys`, eight sysctls, macOS TCC (read and write), `csrutil`,
  `spctl`. `-p` proves writability; host-only checks are skipped under
  `--root`; as root it reports group/other mode bits instead of "everything".
- **`-X/--plugin CMD`** — a program that emits one JSON object per line adds
  findings (id, severity, state, category, artifact, title, evidence, poc, cwe,
  attack). Gets `REDTEAM_MODE/ROOT/HOSTS/PORTS`; a non-zero exit is a
  `PLUGIN-FAILED` REFUTED finding.
- **`-M/--template FILE`** — `{{host}} {{mode}} {{count}} {{crit}}` plus
  `{{#findings}}…{{/findings}}` over per-finding fields; unknown keys stay
  visible.
- **`-Q/--baseline FILE`** — new / known / `BASELINE-FIXED` against an earlier
  JSON run.
- **`-V/--vars k=v`** and **`include PATH`** — parameterise and compose packs.
- **`-j/--jobs N`** — expose keeps N connects in flight (`poll()`); `--rate` and
  `--timeout` still bound the sweep. Port sets (`web db k8s infra ci all`) and
  service names (`redis`, `kubelet`, …), including `host:service` in a target
  line.
- **`-k DIR`** — one case directory: per-finding notes, `manifest.json`, and
  every artifact copied with its sha256 in `collected.json` (`collect-max`
  profile key, default 4 MiB).
- **Scoring** — `score=9.5` in text, `"score"` in JSON/SARIF, columns in CSV/MD,
  and `--fail-on score:N` (replaces the severity gate when given).
- **CLI compaction** — `getopt32` gives 32 option bits and nothing beyond, so
  `-b`→`-B FILE[#fmt]`, `-C`→`-c FILE#SECTION`, `-N`→`-E '!host'`, `-e`→`-k`,
  `-a`→`-p`; the old long names still work.
- Tests: 145 checks on macOS, 144 on Linux (one skip without `jq`), green under
  ASan+UBSan.



### `redteam` extensibility: packs, SARIF/JUnit/CSV, targets, scope (patch 0157)

The offensive posture engine stops being a fixed list of checks.

- **Rule packs.** `--rules PATH|DIR` loads a block DSL at run time: `check <id>`
  with `title/category/severity/tags/cwe/attck/platform`, `when` preconditions,
  evidence matchers (`exists`, `absent`, `file`, `dir`, `linkto`, `glob`, `mode`,
  `owner`, `env`, `read`, `contains|icontains|starts|ends`, `regex|nregex`,
  `cmd`, `unix`, `tcp`, and `not` to invert) and `prove` steps. The same
  OPEN/CONFIRMED/PROVEN/REFUTED model applies, so a user rule is judged exactly
  like a built-in module. Eleven credential-exposure rules ship compiled in
  (`~/.aws/credentials`, kubeconfig, docker config, git credentials, netrc,
  npmrc, vault token, unencrypted SSH key, `.env`, shell-history bearer token).
- **Selectors:** `--ids` (globs/prefixes), `--tags`, `--exclude`, `--only`,
  `--list-rules`, `--no-builtin`, `--dry-run`, `--allow-exec` (a rule that runs a
  command is withheld, and reported as REFUTED with the reason, without it).
- **Reports:** `-F sarif` (SARIF 2.1.0 with rules, security-severity and
  fingerprints), `-F junit` (MED+ is a failure, REFUTED is skipped), `-F csv`,
  `-F md`, alongside text/json/ndjson.
- **Engagement plumbing:** `--profile FILE` (`[section]` of defaults, CLI wins),
  `--targets FILE` (`host`, CIDR, `a.b.c.5-20`, `unix:PATH`, `file:DIR`, `#tags`,
  `-` for stdin), `--scope`/`--deny` enforced before any connect, `--evidence DIR`
  (one file per finding + `manifest.json`), `-B FILE -b sh|json|md` chain export.
- **Unix-socket targets** are scanned and proven by sending the service's own
  version request, not just by connect(2).
- Two memory bugs fixed on the way: `rt_expand()` grew its buffer only for the
  variable and overwrote the heap by the literal tail (crashed `free()` on
  `$HOME/.docker/config.json`), and `rt_build_chains()` held a pointer into
  `g_findings` across `rt_add()`'s realloc.
- Tests: `tests/redteam.sh` grows from 53 to 109 checks; green on macOS (109) and
  on Linux in a container (107, one skip without `jq`).



### `prof`: kernel-counter profiling, heat maps and GPU time (patch 0154)

One command line that pokes, profiles and examines running and guest-launched
programs on every target, built on the counters the kernel already keeps.

- **`prof top`** — process table with CPU% from `host_processor_info` +
  `proc_taskinfo` (macOS), `/proc/PID/stat` (Linux), `KERN_PROC` (BSD),
  `GetProcessTimes` (Windows). Calibrated: a shell busy loop reads 99.7% over a
  1 s window.
- **`prof heat`** — heat map of CPU time: per core for the machine, per row for a
  guest it launches or a PID it attaches to. Renders as text glyphs, 24-bit ANSI,
  JSON (schema 1) or SVG.
- **`prof gpu`** — GPU busy% and memory from IOKit `IOAccelerator`
  `PerformanceStatistics` on macOS (dlopened, so the `-pure` build stays
  libSystem-only), `/sys/class/drm` on Linux, PDH `GPU Engine` counters on
  Windows; a heat row over time with `-s`.
- **`prof stat`** — one process: kernel rusage, thread count, RSS, and its
  threads' sampled PCs where the platform allows.
- **`prof flame`** — where the time goes: collapsed stacks or an SVG flame graph
  from per-thread PCs; on a target that refuses `task_for_pid` (macOS without
  root) or lacks `perf_event_open`, it *says so and names the fix* instead of
  returning zero samples.
- Four platform backends behind `bb_prof.h` (`prof_darwin.c`, `prof_linux.c`,
  `prof_bsd.c`, `prof_win32.c`), so the applet has no `#ifdef` in its logic.
- Two unit traps found while calibrating: `proc_taskinfo` CPU is in mach absolute
  units (41.7× off if read as ns), and `getopt32long` hands back strings, not
  ints (`-s 1` read as a pointer half = `nanosleep(2^31 ms)`, i.e. a "hang").
- Tests: `tests/prof.sh`, 40 checks in ~16 s.



Project releases of `busybox-static` on top of upstream busybox
(`1.39.0.git`). The upstream applet set is unchanged except where noted; the
`patches/` series is the record of every local change.

### leaner artifacts by default: core grammars, isolated builds (patch 0155)

The binaries were 84% tree-sitter parse tables (52.9 MB of the 63.2 MB `linux-arm64`
text), so the default grammar set is now the 14 core languages instead of all 53, and
the build can no longer be caught out by a shared objtree or a stale name table.

- **`TS_GRAMMARS` defaults to `core`** (c cpp python javascript typescript tsx go rust
  bash java json yaml html css — measured at 14.1 MB of grammar objects against 62.6 MB
  for all 53). `TS_GRAMMARS=full` restores every language; `TS_GRAMMARS=c,rust,go,sql`
  picks an explicit set. `ast langs` lists exactly what is compiled in.
  Measured: `linux-arm64` static **60 MB → 18 MB**, `darwin-arm64` grammar dylib
  **54 MB → 11 MB** (binary unchanged at 7.0 MB), i.e. −42 MB and −43 MB per artifact.
- **`BUILD_DIR` / `DIST_DIR`** isolate a verification build from `build/<target>` and
  `dist/`, so two sessions never share an objtree: `BUILD_DIR=$PWD/build/verify
  DIST_DIR=$PWD/dist-verify ./build.sh darwin-arm64`.
- **Per-target install lock + one retry** ends the `rm: … Directory not empty`
  failures that left an empty `dist/<target>/bin` when two installs overlapped.
- **`src/applets/Kbuild.src` now depends on the *source-tree* `include/applets.h`**,
  the file `applet_tables`/`usage` actually `#include`. Touching a `//applet:` line
  rebuilds the name table instead of silently dropping the applet from `--list`.
- **`WITH_HUSH=0`** drops the second shell from the POSIX builds (ash stays `/bin/sh`;
  Windows keeps hush, it is the NOMMU shell there). Measured on `darwin-arm64`:
  **−66,384 B (0.9%)** of binary for −13,492 lines of `hush.c`, which is the honest
  size of that trade — the source lines are the reason to do it, not the bytes.
- **Patch 0155** retires `src/util-linux/volume_id/unused_*.c` (12 files, 1,182 lines,
  no references anywhere in the tree).

### `blueteam`, the defensive mirror of `redteam` (patch 0157)

`redteam` finds and proves the break-in; `blueteam` is the same engine pointed the
other way, and the two read as one document because every control carries the id of
the finding it answers.

- **Modes**: `audit` (the control suite), `baseline` (write files+modes+hashes,
  sysctls and listeners to a TSV), `verify` (diff the host against it and report
  `DRIFT`), `ioc` (hunt the artefacts the red-team chains leave), `harden` (print a
  reviewed-by-you remediation script).
- **States, not scores**: `PASS`, `FAIL`, `DRIFT`, `UNKNOWN`. `-p` proves a control
  the way `redteam -p` proves an exploit: `sshd -T` for the effective sshd config,
  read-back of every sysctl, `rpm -Va`/`debsums -c` for package integrity.
- **17 modules**: kernel sysctl hardening, accounts/sudo, permissions, SUID, file
  capabilities, sshd, logging (auditd/rsyslog/journald/auth log), integrity,
  listeners vs `--allow-ports`, containers, persistence, IOC, LSM, Windows token/LSA,
  plus `updates` (package-metadata age, unattended security updates), `crypto` (weak
  sshd algorithms, OpenSSL SECLEVEL) and `boot` (Secure Boot, kernel lockdown,
  module signature enforcement).
- **`report`** renders the auditor's document — markdown by default, `-F html` for a
  browser table — with the failing controls, their evidence, the redteam finding each
  mirrors, and the exact fix.
- **`diff OLD NEW`** compares two baselines without touching the host, and the
  baseline itself now carries six families: files (mode/uid/gid/sha256), the setuid
  set, sysctls, listeners, unit files and loaded kernel modules.
- **Waivers with expiry**: `-w CTL[,CTL]` or `--waivers FILE` turn a failing control
  into `WAIVED` — still reported with its reason, excluded from the exit code — and a
  line may carry `until=YYYY-MM-DD`: once that date passes the control is `FAIL`
  again with `[waiver expired …]` in its evidence. Five states: PASS, FAIL, DRIFT,
  UNKNOWN, WAIVED.
- **Hardening index and coverage**: each control has a nominal severity, so a run
  reports a weighted 0-100 index over the controls that could be evaluated plus a
  coverage percentage for the ones that could not — "42 passed" is meaningless
  without "out of how many, and how much of the host did you see".
- **Framework references and profiles**: every control carries refs
  (`CIS-5.4.1,NIST-AC-6,PCI-8.2,…`) printed in text, JSON, SARIF and the report;
  `--profile cis|nist|pci|iso|all` selects only the controls that carry that
  framework's reference.
- **Tamper-evident baselines**: `baseline --sign KEY` appends an HMAC-SHA256 over the
  body; `verify --key KEY` recomputes it and reports `CTL-BASELINE-TAMPERED`
  (CRIT) on mismatch or `CTL-BASELINE-UNSIGNED` when a key was expected. A baseline
  also records the host and `verify` names a foreign file (`CTL-BASELINE-HOST`)
  unless `--any-host` says the comparison is deliberate.
- **SARIF 2.1.0** (`-F sarif`) for code-scanning dashboards, **`--evidence DIR`** to
  file one text record per open control, **`explain CTL-ID`** to teach what a control
  reads and why, and **`watch -i SECS`** to re-evaluate continuously and print only
  what changed.
- **CIS-style levels** (`--level 1|2`): 21 control prefixes are level 2 (the strict
  set), everything else is level 1.
- **One policy file** (`--policy FILE`) with `severity=`, `level=`, `disable` and
  `until=` acceptances — the waiver syntax, plus tuning, in a single format.
- **Run state** (`--state FILE`): each control is marked `delta=new|same|fixed|
  regressed` against the previous run, so a scheduler can tell a new exposure from a
  known one; the state file also records the index.
- **`coverage PACK`**: parses a redteam rule pack (`check ID … end`) and reports, per
  check, whether a blueteam control answers it — `CTL-COVERAGE-RULE` (INFO) for
  covered, `CTL-COVERAGE-GAP` (MED) for uncovered, `CTL-COVERAGE-SUMMARY` with the
  percentage. The purple-team loop in one command.
- **Fleet rails and custody**: `scope=`/`deny=` in the policy file decide which hosts
  `fleet` may probe (`CTL-FLEET-REFUSED` otherwise), mirroring redteam's own safety
  flags; `--evidence DIR` writes `manifest.json` with host, index, counts and the
  SHA-256 of every file.
- **Counter-measures for redteam's newer families** (redteam grew `CTR-*`,
  `EXP-UNIX-*` and 43 `HARDEN-*` ids): `CTL-CTR-PRIVILEGED`/`-CAP`/`-SECCOMP`/
  `-MOUNT-*`/`-PID1-ENV`/`-DEV` read `/proc/self/{status,mountinfo,environ}` for the
  container's own isolation; `CTL-UNIX-SOCK`/`-UNIX-SOCK-OPEN` inventory world-writable
  sockets and, under `-p`, prove one accepts a connection; `CTL-SIP`, `CTL-GATEKEEPER`,
  `CTL-TCC` (plus `CTL-FILEVAULT`, `CTL-MAC-FIREWALL`) cover macOS platform
  protections; and the `HARDEN-*` permission findings have permission controls
  (`CTL-PAM-PERMS`, `CTL-PROFILED-PERMS`, `CTL-ROOT-KEYS`, `CTL-APT-HOOK-PERMS`,
  `CTL-POLKIT-PERMS`, `CTL-LOGROTATE-PERMS`, `CTL-MODPROBE-PERMS`,
  `CTL-GITCONFIG-PERMS`, `CTL-HOSTS-WRITABLE`, `CTL-RESOLV-WRITABLE`,
  `CTL-PERIODIC-PERMS`, `CTL-SSH-CONFIG-PERMS`).
- **Remediation is verified, not assumed**: after `harden -x` applies the safe fixes,
  the same modules are re-evaluated and each previously failing control becomes
  `CTL-FIX-VERIFIED` (`FAIL -> PASS`), `CTL-FIX-INEFFECTIVE` (`still FAIL` — something
  is re-applying it) or `CTL-FIX-UNVERIFIED`.
- **`-F prom`**: Prometheus exposition (index, coverage, per-state and per-severity
  counts, one `blueteam_control{ctl=…}` series) for dashboards and alerting.
- **Package drift**: baselines record dpkg/apk packages (`p:` lines), so an install
  nobody announced shows up as `CTL-DRIFT-NEW` with the package named; `-p` also asks
  sudo for its effective policy with `sudo -n -l`.
- **Assertions**: the policy file takes `require=CTL-A,CTL-B`; a control that is not
  PASS produces `CTL-REQUIRED` (CRIT) with the state it actually had, or "never
  evaluated" when `--only`/`--level` skipped it. An index cannot hide a broken promise.
- **`-F csv`**: one row per control (control, category, severity, state, level,
  artifact, evidence, fix, refs, mirrors) with libbb's RFC 4180 quoting.
- **`fleet HOSTS`**: audits a comma-separated host list over the in-tree ssh client
  (`BatchMode=yes`, `ConnectTimeout=5`), reducing each host to one `CTL-FLEET` line
  with its failure count and index, plus `CTL-FLEET-UNREACHABLE`/`-NOAGENT`.
- **Content indicators**: `CTL-IOC-EXEC-TMP` (anything executable in /tmp, /var/tmp,
  /dev/shm — ELF CRIT, script MED, dotfiles included) and, with `-D`,
  `CTL-IOC-SHELL` (webshell markers in served files under /var/www, /srv/www,
  /usr/share/nginx/html).
- **More controls**: `CTL-HOME-PERMS` (world-readable homes),
  `CTL-PATH-BIN-WRITABLE` (a writable executable inside a PATH directory),
  `CTL-SUDO-NOAUTH` (`Defaults !authenticate`, CRIT), `CTL-ACCT-CONSISTENCY`
  (passwd account with no shadow entry), `CTL-PERM-LDCONF` (writable ld.so.conf.d).
- **Drift noise control without a new flag**: the policy file takes
  `ignore=/prefix[,/prefix]`, applied by `verify` and `diff` — the getopt bit field is
  full at 32 options, so tuning belongs in the file.
- **Proofs under `-p`**: `CTL-PROVE-WRITABLE` opens `/etc/passwd`/`/etc/shadow` for
  write and reports the errno (a successful open is a CRIT finding, and the file is
  closed unused); `CTL-SSH-SYNTAX` runs `sshd -t`; `CTL-LISTEN-BIN` maps every
  listening socket through `/proc/*/fd` to the owning process and flags a daemon whose
  binary is deleted or lives in a world-writable directory.
- **Cross-control reasoning**: `CTL-AUTH-UNBLOCKED` fires when the 24-hour failure
  count crosses 50 and no fail2ban/sshguard/crowdsec is installed; `CTL-AUDITLOG-PERMS`
  checks the audit trail's own file.
- **Live signals**: `authlog` counts failed and accepted logins and sudo commands in
  the last 24 hours (`CTL-AUTH-FAILURES` MED at 50, HIGH at 200) by parsing
  `auth.log`/`secure` with syslog timestamps; `hashes` grades every shadow hash
  (`CTL-SHADOW-HASH`: DES CRIT, MD5 HIGH, yescrypt/SHA-512/BLAKE2 pass); `legacy`
  reports telnet/rsh/rlogin/tftp/chargen units (`CTL-SVC-LEGACY`).
- **Attested reports**: `-R KEY` writes `<report>.hmac`, and `attest FILE --key K`
  verifies it (`CTL-ATTEST-TAMPERED`, `CTL-ATTEST-MISSING`), so a JSON report can be
  handed to someone who was not there.
- **`webserver` and `databases`**: nginx/apache token, autoindex, TLS-protocol,
  TRACE and signature settings; MySQL `skip-grant-tables`/bind/`local_infile`,
  redis `requirepass`/bind/protected-mode, mongod auth, `pg_hba` trust.
- **Baseline trees** (`-I DIR`): every file under a directory is hashed into the
  baseline, so a file that appears inside it later is `CTL-DRIFT-NEW` instead of a
  blind spot. **Per-category scores** in report text and JSON (`.by_category`).
- **Two honesty gates**: `-V N` fails the run when fewer than N% of controls could be
  evaluated (`CTL-COVERAGE-GATE`), and `-A DAYS` fails a baseline older than the
  change window (`CTL-BASELINE-STALE`).
- **Four audit modules that usually need another product**: `certs` reads the validity
  field out of each PEM (`CTL-CERT-EXPIRED` CRIT, `CTL-CERT-EXPIRING` inside 30 days);
  `auditrules` scores audit-rule coverage per family and names what is missing
  (`CTL-AUDIT-RULES`), plus `CTL-LOG-RETAIN` from `num_logs`/`max_log_file`;
  `sudopolicy` checks `use_pty`, `env_reset` and `timestamp_timeout`; `schedule`
  checks `cron.allow`/`at.allow`. `CTL-KTAINT` reports a tainted kernel, and sshd
  gained `PermitTunnel`/`AllowAgentForwarding`/`GatewayPorts`.
- **Remediation you can undo**: `harden -x -M LEDGER` applies only the fixes that are
  reversible from one recorded value (a `chmod`, a `sysctl -w`), writes
  `kind<TAB>old<TAB>new<TAB>path` for each, and reports what it did; `harden -u -M
  LEDGER` replays the ledger in reverse. Every other `fix:` stays advice.
- **Six more controls**: `CTL-MOUNT-FLAGS`/`CTL-TMP-STICKY` (nosuid/nodev/noexec and
  the sticky bit on /tmp, /var/tmp, /dev/shm), `CTL-LISTEN-PUBLIC` (bound to 0.0.0.0),
  `CTL-IOC-DELETED-EXE` (a process running a deleted binary), `CTL-PW-QUALITY`,
  `CTL-LOCKOUT-PARAMS`, `CTL-SU-WHEEL`, the numeric sshd limits
  (`CTL-SSH-MAXAUTH/GRACE/STARTUPS`) and four sysctls (`kexec_load_disabled`,
  `io_uring_disabled`, `bpf_jit_harden`, module taint).
- **Top risks** open the report, and four indicators joined the suite: `CTL-TIMESYNC`
  (clock synchronisation), `CTL-IOC-CRON` (a job that curls/wgets/base64-decodes or
  `/dev/tcp`-executes), `CTL-SSH-WEAKKEY` (`ssh-rsa` keys) and `CTL-SSH-ROOTKEY`
  (root keys without `from=`/`command=`).
- Every finding prints `mirrors=<redteam id>` — e.g. `CTL-SUID` on an unexpected
  setuid binary mirrors `SUID-EXEC`, `CTL-DRIFT-FILE` on `/etc/passwd` is what
  `PASSWD-WRITABLE` becomes after it has happened.
- Same interface as `redteam`: `-J`/`-F ndjson`, `-q`, `-s`, `--fail-on` (exit 3),
  `--only`, `-o`, `--root DIR` for fixtures and mounted images.

### leaner artifacts by default (patches 0155–0156)

- **Patch 0156 deletes the legacy TLS stack**: `networking/tls.c`, `tls_pstm.c`,
  `tls_pstm_montgomery_reduce.c`, `tls_pstm_mul_comba.c`, `tls_pstm_sqr_comba.c`,
  `tls_aes.c`, `tls_aesgcm.c`, `tls_rsa.c`, `tls_fe.c`, `tls_sp_c32.c` — 9,926 lines —
  plus the `libbb/hash_hmac.o` build line that existed only for it. Patch 0081 replaced
  this stack with Mbed TLS and set `CONFIG_TLS=n` everywhere, so nothing has compiled it
  since; `config TLS` survives in `networking/Config.src` as a no-op symbol so existing
  configs and the `ENABLE_TLS` guards in `http.c`/`waitfor.c` keep working.

### offensive posture engine `redteam` (patch 0154)

The toolbelt could already capture, proxy, tunnel and dial; it could not answer
"what raises privilege on this box, and can you prove it?". `redteam` does, on
Linux, macOS, FreeBSD and Windows:

- **`recon`, `privesc`, `config`, `expose`, `all`, `chains`** modes over 21
  independent modules (`-L` lists them, `--only` runs a subset).
- **Proof, not suspicion.** `-p` runs the harmless half of each payload: a SUID
  shell asked to print `id -u`, an `O_WRONLY` open on `/etc/passwd` that is
  closed again, a container socket that answers `GET /version`, a redis
  `PING` that answers `+PONG`. Findings carry `state=PROVEN`/`CONFIRMED`/
  `OPEN`/`REFUTED`, so a report never claims more than was observed.
- **Linux specifics**: SUID/SGID walk with a GTFOBins escape table, file
  capability decoding from `security.capability`, `sudo -n -l` parsed rule by
  rule, sudo/pkexec CVE ranges, kernel-CVE candidates from `uname -r`, cgroup
  `release_agent` and writable `core_pattern`, unprivileged-userns check.
- **Also**: macOS launchd jobs, FreeBSD exports/periodic, Windows token
  privileges / AlwaysInstallElevated / autologon / unquoted service paths.
- **`expose`** connect-scans hosts (CIDR, comma lists) and proves unauth
  services: redis, memcached, elasticsearch, docker TCP, etcd, consul, plus
  `.git/HEAD`, `.env` and actuator probes with `-D`.
- **Machine output**: schema-1 JSON, NDJSON, `-o FILE`, `-s` severity floor,
  `--fail-on` (default high) returning 3 — a CI gate as much as a report.
- **`--root DIR`** points every local check at a fixture or mounted image, so
  `tests/redteam.sh` (52 assertions) runs the same way on Darwin and Linux.

### named-FIFO refusals across the agent applets (patch 0153)

A fifth way to wedge the toolbelt, found by probing every applet with a FIFO as
its argument: **21 of 39 blocked forever**. The walk-time hang was patch 0152;
this is the same class at the command line.

- **`peek p.fifo`, `json -f p.fifo`, `writefile p.fifo --content x`,
  `jq`, `bat`, `yq`, `mlr`, `replace`, `sd`, `outline`, `check` and seven more
  hung** until the caller's timeout killed them, because `open()` on a FIFO
  waits for a writer. One helper, `bb_open_read_regular()`, opens
  `O_RDONLY|O_NONBLOCK`, requires `S_ISREG`, leaves `ENOENT` to the caller and
  says `refusing to read non-regular file '…'`. It is wired into
  `xmalloc_open_read_close()` (so `json`, `vi`'s `EXINIT`, `run`, `lsblk` and
  `/etc/services` inherit it) and into `peek`, `writefile`, `replace`, `sd`,
  `yaml`, `toml`, `xml`, `gron`, `outline`, `sqlite --import`, `bat`, `yq`,
  `mlr`. Measured after: every one refuses in ~18 ms with exit 1/2.
- **`writefile` renamed over a FIFO**, destroying a pipe another process may
  have been using, and printed "refusing to read non-regular file" while doing
  it. It now refuses a target that exists and is not a regular file or symlink.
- **Classic filters keep POSIX behaviour**: `cat`, `sed`, `awk`, `od`,
  `hexdump`, `strings`, `diff`, `cmp` still block on a named FIFO (a pipeline
  depends on it), and `jq` still blocks because its file open lives in the
  vendored upstream CLI.
- Tests: `tests/liveness-no-block.sh` grows from 21 to 37 checks — the
  named-FIFO matrix, `writefile` leaving the FIFO a FIFO, and the regular-file
  paths that must keep working.

### coverage push: httpd/HEAD, FIFO liveness, and the ledger gate (patch 0152)

Three upstream-shaped defects that only a byte-level coverage suite finds, plus
the test-suite work that makes the coverage gate meaningful.

- **`httpd` answered `HEAD` with a body.** RFC 9110 §9.3.2 wants the same
  header fields as `GET` and no content; `send_file_and_exit()` sent the file
  anyway (and the range branch rewrote its own `SEND_BODY` flag), and the
  generated error page was appended too, so `HEAD /missing` was 404 + HTML.
  `req_is_head` now guards both writers (patch 0152). Measured: `HEAD /a.txt`
  went from 214 bytes to headers only, `Content-Length` unchanged.
- **`grep -r` blocked forever on a FIFO in the tree.** `fopen()` on a FIFO
  waits for a writer, and both walk paths opened whatever the walk found — a
  repository (or `/dev`) containing one FIFO wedged the search until the
  harness killed it. Recursive walks now read regular files only, with one
  message per skipped entry; a path named on the command line is still read
  (`grep x /dev/null` keeps working). This also cut `tests/cov-95-miscutils`
  from a 300 s timeout to 20 s.
- **`plan` blocked or spun on a hostile plan file.** `.busybox-agent/plan.tsv`
  as a FIFO blocked `plan list` forever; as a symlink to `/dev/zero` it spun
  while appending lines and reached 692 MB RSS. `load()` now opens with
  `O_RDONLY|O_NONBLOCK|O_NOFOLLOW`, requires a regular file of at most 4 MB and
  refuses anything else with a message.
- **Tests**: new `tests/cov-httpd-deep.sh` (69 checks: the `-m/-e/-d` helpers,
  static files, HEAD byte-for-byte, 404/index/traversal, ranges, gzip
  companions, ETag/If-None-Match, dir redirects, CGI incl. POST/PATH_INFO/
  Status/redirect/silence/timeout, the full config grammar `H:/I:/E404:/mime/
  A:/D:/P:/per-url-auth`, subdir config merge, inetd mode, config errors, IP
  mask forms) and `tests/liveness-no-block.sh` (21 checks, < 1 s). Together
  they take `networking/httpd.c` from 0% to 85% from that suite alone and turn
  two silent 300 s timeouts into passing suites.

### adversarial pass on the sandbox and the agent applets (patch 0151)

Six ways out of a boundary, each reproduced before it was fixed, plus the
exit-status and numeric-option lies that let a caller believe a command worked
when it never ran.

- **`box --net loopback` was `--net host` over TCP.** The Seatbelt rule was
  `(allow network* (local ip "localhost:*"))`. A filter applies to *every*
  operation on its line, and `network*` spans bind, inbound and outbound, so
  that line allowed an outbound connect from any socket whose *local* address
  was loopback — which is every client after `bind()`. Measured: a full
  `HTTP/1.1 301` from `1.1.1.1:80` inside a "loopback-only" box. Bind and
  inbound are now filtered on the local address and outbound on the remote one;
  `--net none` and `--net loopback` both refuse an external connect, loopback
  still works, `--net host` still reaches everything.
- **`box --strict-fs` could not execute anything.** The profile carried
  `(allow process-exec* process-fork signal (target self) sysctl-read)`, and a
  filter applies to all five operations on that line, so every exec had to
  target the process itself: `box run --strict-fs -- /bin/sh` died with EPERM
  (126). The mode had never worked, which pushed callers to the weaker default.
  The rules are now one operation list each.
- **Even with exec allowed, strict mode died inside dyld.** Seatbelt's
  `(subpath P)` does not match `P` itself, and dyld's `CacheFinder` opens the
  root directory before mapping the shared cache: a profile built only from
  subpath rules makes every binary abort (SIGABRT) in `CacheFinder`. Every path
  rule now emits `(literal P)` *and* `(subpath P)`, for both the given and the
  canonical path (Seatbelt matches vnodes: `/tmp/x` is `/private/tmp/x`), and
  strict reads include `(literal "/")` and `/private/var/select` (the default
  shell). Creating a file directly inside a `--root`/`--rw` directory works for
  the same reason it used to fail.
- **Strict mode handed out every Mach service**: `(allow mach-lookup)` with no
  filter, so a jailed process could ask any system daemon to do what the
  profile forbids to it. Strict mode now denies Mach lookups and grants only
  `com.apple.dnssd.service`, and only when the box has a network.
- **`box create --persist` reported `live_holder` for a holder that never
  entered the sandbox.** `sandbox_init()` failure in the holder child was
  swallowed and the child paused anyway. The child now reports success over a
  pipe and a failed holder is refused loudly.
- **`gron URL` fetched over the network and executed a PATH-resolved
  `busybox`.** `busybox gron http://…` used `posix_spawnp("busybox", …)`, so a
  `./busybox` earlier on `$PATH` ran instead of the real binary (reproduced
  with a planted script), and the fetch was invisible in the command line. URLs
  are now refused with the visible alternative (`busybox http get URL | busybox
  gron -`); gron spawns nothing.
- **`duckdb :memory: "<SQL>"` created a file named after the SQL and executed
  nothing**, exit 0. "Has a DB been named?" was inferred from
  `strcmp(db_path, ":memory:")`, so positional SQL overwrote the DB path and
  sqlite created `select 1 as x;` in the cwd (a syntax error created
  `selec 1;`). A flag now tracks the positional DB, and a name that looks like
  SQL is refused instead of being created.
- **`git` refuses a repository whose `.git` belongs to another user.** Hooks,
  `core.hooksPath`, `filter.*.clean` and credential helpers run with the
  invoking user's privileges, which is the CVE-2022-24765 shape: a shared or
  world-writable directory lets one local user hand another a tree that runs
  code on `git commit`. Upstream git makes this fatal; busybox git ran the
  hook (reproduced). The check is in `bb_git_open()` and mirrors upstream's
  rule (`st_uid` of the git dir vs `geteuid()`), with `GIT_ALLOW_UNSAFE_REPO=1`
  as the documented override for a tree the user really does not own.
- **Exit status no longer lies**: `fd`, `scc` and `codestat` printed
  "No such file or directory" for a path the caller named and exited 0, so
  "nothing found" and "never searched" were the same answer. All three exit 1.
- **Numeric options**: `run -T 1e999` reached `(long)(inf * 1000)` (UBSan:
  "inf is outside the range of representable values of type 'long'"), which
  wraps the deadline into the past or the next century depending on the target;
  `run` now rejects non-finite and out-of-range values. `peek --diff` and
  `peek --follow` existed but were absent from `--help`, and `--follow -1`
  tailed a file forever; both are documented and bounded (1..86400 s).
- Tests: `tests/security-adversarial.sh` grows from 49 to 70 checks (box
  network/jail/write confinement/`--deny`, gron URL + PATH hijack, duckdb
  positional SQL, exit statuses, numeric options, git repo ownership). 1299-check `agent-ops`,
  539-check `llm-tools-parity`, 147-check `cov-data-formats`, 500-check
  `applet-behavior-500`, `box-parity` (47) and `patchcheck` (151 patches) all
  green on Darwin.

### `ssh --get`: parallel SFTP from any stock OpenSSH server, and a Linux bug that killed every long session

- **`ssh HOST --get REMOTE LOCAL` now works against a stock OpenSSH sshd**
  (before, it needed busybox sshd's `fetch` subsystem) and beats the stock
  client: a parallel, pipelined SFTP v3 engine (`networking/ssh_sftp.h`).
  `-j N` connections (auto by size, up to 8), 8 MiB of 255 KiB READs in flight
  in a 16 MiB window each, DATA `pwrite()`n straight from the decrypted packet,
  socket read-ahead, request batching, the closing FSTAT pipelined behind the
  last READ. Linux, OpenSSH 9.9, 512 MiB: loopback 1129 MB/s vs 597 best
  stock; 20 ms RTT 342 vs 75 (4.6×); 50 ms 150 vs 31 (4.8×). macOS: 1180 vs
  182 MB/s.
- **Stability**: workers fork before `psa_crypto_init()` (no shared DRBG);
  every stream is pinned to the host key the first one verified; dead streams
  respawn with backoff, stalled ones are killed after `StallTimeout`; LOCAL is
  replaced only by renaming a complete `LOCAL.part` whose remote size/mtime
  still match; SIGINT/failure keeps `LOCAL.part.map` and a rerun resumes;
  `-o RateLimit=`. The `fetch`-subsystem fallback now also writes `.part`
  (it used to truncate LOCAL before auth).
- **Fixed: every Linux session died after ~312 MB.** Mbed TLS's
  `entropy_poll.c` only uses `getrandom(2)` under `__GLIBC__`, so the static
  musl builds `fopen("/dev/urandom")` at each DRBG reseed (every 10000
  requests = one per packet's padding); ssh's post-auth seccomp filter denies
  new opens, so the reseed failed with "CSPRNG failed generating packet
  padding". `vendor/build-vendor.sh` now compiles a generated copy with the
  gate widened to any Linux libc. Verified: 3 GB through two rekeys, sandbox on.
- **Fixed**: `-o Sandbox=no` was ignored by the Linux seccomp branch; in-flight
  channel data during a rekey always went to stdout; `-v` printed ciphertext
  as the outbound message type.
- Tests: `tests/ssh-sftp-openssh.sh` (48 checks, macOS and `--linux`).

### the missing incident-response tools, built

The gap analysis (docs/discoveries/the-missing-network-tools-are-mostly-
unbuilt-not-unwritten.md) said most of the missing IR tooling was written
upstream but compiled out, plus a few modes on existing applets. All of
it is built now, and every new parser ships with a hostile corpus.

- **Enabled from the tree**: `traceroute`/`traceroute6` (with the darwin
  portability fixes: BSD udphdr member names, `IPV6_RECVPKTINFO` vs
  `IPV6_PKTINFO`), `arping`, `arp`, `ether-wake` (Linux-only, AF_PACKET
  and /proc ABI), gated per target in build.sh.
- **`dig +trace`**: iterative delegation walk from the root hints (or
  from `@server`, which doubles as the testable path). RD stays off so
  servers refer; NS referrals print with glue, glueless nameservers are
  resolved through the current server, retransmits dedupe, gaps report,
  and the depth cap bounds a lying chain. Verified against the real
  root servers and a 13-case hostile corpus (`net-trace-hostile.py`).
- **traceroute `-S`**: mtr-style per-hop stats — loss %, replies/probes,
  last/avg/best/worst RTT per TTL over the existing probe machinery.
- **pscan `-B` and host sweep**: passive banner grab on open ports,
  multiple HOST arguments sweep with a per-host report.
- **sniff `-F` / `-T` and LLDP**: offline TCP reassembly (both directions
  of a 4-tuple, out-of-order, retransmit-dedupe, gap markers),
  top-talkers by bytes, and ethertype 0x88CC decoding.
- **New applets**: `iperf` (TCP/UDP throughput pair, byte counts must
  agree on both sides, UDP paced by bitrate with sequence-number loss
  reporting), `ndp` (IPv6 arping: raw-socket neighbor solicitations to
  the solicited-node multicast, MAC from the advertisement), `mdns`
  (dns-sd style probe: QU-bit questions, bounded decompressing name
  decoder, `-u` directed probe path), `conntrack` (nf_conntrack table
  dump, Linux-only, first-assignment-wins so the original direction is
  the one reported).
- **Bugs the build and corpora caught along the way**: busybox
  `bb_strtoull` is strict (returns ULLONG_MAX on trailing text, so
  suffix parsing needs `strtoull`); the applet-tables host tool bakes
  `src/include/applets.h` at compile time and make has no dependency on
  it, so new applets need the tool deleted before they appear; and
  `depends on PLATFORM_LINUX` is always false in this fork (no such
  kconfig symbol), which silently kept conntrack out of Linux builds.
- **Wired in**: `net-trace-hostile.py` (13 cases), `net-mdns-hostile.py`
  (12 cases), `net-ir-tools.py` (11 functional checks) — net-tools is
  now 84 passing. Verified on darwin release, darwin ASan+UBSan, and
  the linux-arm64 static musl binary in an alpine container.

### hardening the networking surface, round two: the remaining wire-facing applets, and tftpd brought back from the dead on macOS

Round one covered httpd, wget, dnsq/nslookup, sntp, and ftpd. This round
closes the inventory: every remaining applet that parses network bytes
now has a hostile corpus, and the first corpus that needed a real tftpd
found that tftpd had never worked on macOS at all.

- **Seven new hostile corpora, 166 cases, wired into `tests/net-tools.sh`**
  (81 checks on both build profiles now):
  `tests/net-nc-hostile.py` (19 — nc as client and as listener under
  instant-close, silent, 2 MB single-line, binary/NUL/CRLF floods,
  half-close, `-z` semantics, `-w` bounding; plus whois under the same
  peers, and proxy against hostile *backends*, where the listener must
  survive), `tests/net-telnet-hostile.py` (20 — the IAC state machine:
  WILL/DO/DONT/WONT storms over all 256 option numbers, unterminated
  subnegotiations at the 255-byte boundary, IAC-IAC escapes, nested SB,
  10 000-byte IAC floods, unknown commands, all-bytes-once),
  `tests/net-tftp-hostile.py` (29 — a hostile UDP responder: ERROR codes
  0-99 with empty/huge/unterminated text, short datagrams against the
  length guards, block 0/skips/wrap, unrequested OACK, blksize
  garbage/zero/huge/hex, unterminated options, 200-option floods, lying
  tsize; a good baseline transfer must still succeed),
  `tests/net-tftpd-hostile.py` (19 — the attacking client, running the
  server the way it was designed to run: behind busybox `inetd`, so the
  corpus covers the inetd+tftpd pair; traversal RRQ/WRQ in plain,
  percent-encoded, and absolute forms must not touch anything outside
  the served directory, mode/option floods, binary garbage, empty
  datagrams, and a 100-request storm after which a good RRQ still
  serves), `tests/net-ftp-hostile.py` (20 cases × 2 for get and put — a
  lying FTP control server: no banner, non-numeric codes, unterminated
  multilines, 60 KB reply lines, NUL banners, PASV/EPSV with wrong field
  counts/letters/huge numbers, reply storms, CRLF injection; a good
  baseline with a real data connection must still fetch byte-exact),
  `tests/net-tls-hostile.py` (15 — hostile TLS record layers at
  `ssl_client`: garbage, truncated record headers, 64 KB-claiming
  headers, lying handshake lengths, alert storms, unknown content types,
  bad versions, stalls; a real self-signed TLS 1.2 server must still
  tunnel byte-exact), and `tests/net-pcap-hostile.py` (24 — hostile pcap
  files at `sniff -r`, our own parser: empty/truncated headers, both
  magic endiannesses plus the nsec variant, records claiming 4 GB or
  exactly the 16 MB bound, caplen-0, lying origlen, inner headers that
  lie (IHL 0/15 with short frames, TCP data-offset lies, deep VLAN
  stacks), unknown DLTs, and 1000 tiny records; a good baseline file
  decodes).
- **tftpd never worked on macOS — every answer died in `bind()`**. The
  wait-mode design (the same one real inetd uses for tftp) has the server
  read its first datagram from stdin, then create a *fresh* socket bound
  to the same service port for the reply. Linux allows that double bind
  on `SO_REUSEADDR` alone; **Darwin refuses it** — measured:
  `tftpd: bind: Address already in use`, then silence, for every request.
  Two half-fixes were missing: `tftp.c`'s reply socket never set
  `SO_REUSEPORT`, and `inetd.c` gated its listener's `SO_REUSEPORT` on
  `!se_wait` — wait-mode services (tftp's entire design) got none.
  Both fixed; the pair now serves on darwin and in the linux-arm64
  container (the corpus's baseline fetch is byte-exact on both).
- **Root-caused for the usage-refactor lane**: every `--help` print on
  the sanitizer build hits a pre-existing upstream UB in the bzip2
  usage decompressor (`decompress_bunzip2.c:323`, the documented
  `base - 1`/`limit - 1` pointer-underflow idiom) and, with
  `-fno-sanitize-recover`, aborts — the five in-flight fetch `--help`
  suite failures share this exact root. The corpora run with the
  interface right so they never print usage.
- Corpus portability fixes the container round forced: `tftpd`'s inetd
  conf now looks up the current user (`id -un`) instead of hardcoding a
  name that does not exist in containers, and the ftp corpus's scripted
  server fires steps whose triggers are already satisfied (an either/or
  EPSV/PASV pair must not block the steps behind it) and answers every
  step of the real `ftpget` sequence (TYPE, SIZE, and the 226 completion
  before QUIT).
- Verified: `net-tools` 81/0/1 on darwin-arm64 release AND ASan+UBSan;
  all seven new corpora green individually on linux-arm64 in the alpine
  container (tftp 29/0, tftpd 19/0, pcap 24/0, telnet 20/0, nc 19/0,
  ftp 40/0, tls 15/0); `sshd-suite` 35/0 and `ssh-client` 91/0 on both
  profiles after the `tftp.c`/`inetd.c` changes.

### hardening the networking surface: hostile corpora, and two real bugs they caught

The wire-facing applets beyond ssh get the same treatment the sshd corpora
gave the server: every parser that reads bytes from a network peer is now
run against a controlled malicious peer, on both the release and the
ASan+UBSan builds, as a permanent part of the net battery.

- **Five hostile corpora, 112 cases, wired into `tests/net-tools.sh`**
  (67 → 73 checks): `tests/net-httpd-hostile.py` (27 — request-line
  floods, NUL bytes, every traversal encoding, absolute-URL proxying,
  range abuse, 1 MB URI; the server must answer, keep its PID, and keep
  serving), `tests/net-wget-hostile.py` (24 — a lying server: garbage and
  HTTP/0.9 status lines, Content-Length overflows and conflicts, chunked
  with huge/negative/invalid hex, redirect self-loops and scheme swaps,
  mid-header death; wget must refuse, never crash or hang),
  `tests/net-dns-hostile.py` (22 for `dnsq`, doubles as an 8-case quick
  pass for `nslookup` — name-compression loops, pointers past the end,
  counts and rdata lengths that lie, 4096-byte floods),
  `tests/net-sntp-hostile.py` (19 — truncations, wrong modes/versions,
  stratum-0 kiss-o'-death, oversized datagrams), and
  `tests/net-ftpd-hostile.py` (20 — pre-auth command floods, traversal
  RETR/CWD/DELE/RNTO, PORT to third parties, CRLF injection; the server
  must keep refusing cleanly). All five hold the same invariant: a clean
  error or close, never a crash, hang, or sanitizer line.
- **`nc` read 12 bytes past its allocation on every connect** (found by the
  net battery under ASan, root-caused by disassembly): `nc_bloaty.c` did
  `remend = *themaddr` — a whole-struct copy of a `len_and_sockaddr`, but
  `xhost2sockaddr` allocates `LSA_LEN_SIZE` plus the *family-specific*
  sockaddr: 20 bytes for IPv4, not the 32 the copy reads. Both sites (the
  `dolisten` and the outbound path) now copy exactly
  `offsetof(len_and_sockaddr, u) + themaddr->len`.
- **`sshd`: the session pipes went blocking, and that un-wedged two hidden
  bugs** (found because the post-auth corpus's window-flood case went red:
  three consecutive failures, not a flake). With a blocking stdin pipe,
  `write()` to a full pipe wedges the whole pump — measured: a 100 × 32 KB
  channel-data flood was read to packet 3, then the pump sat in `write()`
  forever, the socket stopped being serviced, and the window violation
  was never even *read*, so the round-12 "read-to-die" invariant was gone
  and the connection just stalled. Fixed three ways, each verified live:
  the three child pipes are non-blocking again in both `srv_spawn` and
  `srv_spawn_fetch` (`ndelay_on`), `srv_flush_in` treats `EAGAIN` as
  backpressure (the queue keeps the bytes and keeps growing, so the
  window stop still dies loudly), and — the bug the wedge had been masking
  — the pump's `pollfd` array was sized 4 while all five fds (socket,
  child stdout, child stderr, child stdin, SIGCHLD self-pipe) can be armed
  at once once the queue survives a poll turn; UBSan measured the
  `pfd[4]` write. Now `pfd[5]`.
- **`sshd`: the window was credited on receipt, not consumption** — the
  bug the container caught that darwin's pacing never did. `srv_unacked`
  counted bytes on *insert* into the queue but was sent as a
  `WINDOW_ADJUST` after a *flush*: a session with 2 MB queued and 64 KB
  flushed handed the client a 2 MB adjust, the client legally pushed
  2 MB more, and the server killed it for "exceeding the channel window"
  it had just granted. Darwin passed for four rounds because 32 KB packet
  pacing always lost the refill-vs-drain race the over-credit creates;
  the linux container's 1 KB drip won it ~50% of runs (the suite's
  7 MB backpressure case, flaky in-suite, non-reproducible standalone
  until the server-side `-v` trace showed the adjust). `srv_unacked` now
  accumulates in `srv_flush_in`'s success path — RFC 4254 5.2 exactly:
  credit as consumed. Four consecutive container suite runs clean; the
  hostile window-flood still dies on schedule.
- **Portability fixes the container round surfaced**: the suite's host-key
  permission check used BSD `stat -f '%Lp'` (now `stat -c '%a'` with a
  BSD fallback), and `srv_close_fds_above` guarded its `close_range`
  fast path on `CLOSE_RANGE_UNSHARE` while using `__NR_close_range`, which
  pre-1.2.2 musl headers do not define — the number (436 on every arch we
  target) now has a fallback define, so `linux-arm64` builds again.
- Verified: `net-tools` 73/0/1, `sshd-postauth` 12/0, `sshd-suite` 35/0,
  `ssh-client` 91/0, `sshd-hostile` 22/0, `ssh-hostile` 24/24, and
  `net-wget-hostile` 28/0 — on darwin-arm64 release, darwin-arm64
  ASan+UBSan, and in the linux-arm64 container (backpressure 4/4 clean,
  postauth 12/0, hostile 22/0).

### `dial`/`catch`: HTTP proxy authentication

- **`dial -x` tunnels through an authenticating HTTP proxy.** Credentials in
  the proxy URL (`-x http://user:pass@host:port`, or via `$HTTPS_PROXY`) are
  now sent as a `Proxy-Authorization: Basic` header on the `CONNECT` request,
  reusing busybox's own base64 (`bb_uuencode`) the way `wget` does. Before,
  the `user:pass@` part was parsed off and discarded, so any proxy that
  required authentication answered `407` and the callback never opened.
- **A proxy's own HTTP error is reported.** When the proxy refuses the
  `CONNECT` (e.g. `407 Proxy Authentication Required`, `403`, `502`), `dial`
  now prints `proxy refused CONNECT: <status line>` and, with `-r`, logs it
  per retry under `-v`, instead of failing as an indistinct "connect failed".
- Covered by four new cases in `tests/dial-catch.sh` (good credentials tunnel
  through; wrong and missing credentials each fail with the `407` surfaced),
  verified on darwin and natively on linux. Captured in patch 0113
  (`scripts/regen-dial-catch-patch.sh`).

### four-platform test parity (darwin, linux, freebsd, windows)

Every suite now runs on all four targets from one command, and the bugs
that showed up only off Darwin are fixed at the source.

- **`scripts/test-matrix.sh`** runs `tests/*.sh` on darwin (native), linux
  (docker image `bb-test-linux`, now as an unprivileged user with the repo
  mounted read-only), freebsd (Lima VM, `scripts/freebsd-vm.sh`) and windows
  (the UTM Windows 11 ARM64 VM over ssh, suites under MSYS2 bash,
  `scripts/windows-vm.sh`). Each platform tests a snapshot of its dist tree,
  failures are re-run alone to separate flakes, and a suite that passes on
  darwin and linux but not on freebsd or windows is reported as a parity gap.
  `scripts/parity-nightly.sh` waits for a quiet tree, builds all four targets
  and appends per-platform pass counts to `build/test-matrix/history.tsv`
  (installed as a daily launchd job).
- **`tests/new-capabilities.sh`** — 50 new checks of the newer applets and of
  the fixes below: dial/catch TLS-PSK sessions, proxy logging, dnsq and sntp
  against local fake servers, ninja, fswatch, ports, procinfo, semver, codec,
  gron, sd, toml, dotenv, offline sniff filters, tftp. Loopback only; passes
  on all four platforms (5 skips on windows where a check cannot apply).
- **hush: a heredoc could be lost** (`hush -c 'exec 4<<EOF'`) on every
  platform — `pipe()` could hand back the target fd as the write end. On
  FreeBSD, whose pipes are bidirectional, the shell died of SIGPIPE instead.
- **hush on Windows: command substitution lost `$0`, `$1`…, `$$` and `$!`**
  (it runs as a fresh `sh -c`); they are now passed through.
- **Wildcard listeners are dual-stack** (`IPV6_V6ONLY` off): on FreeBSD and
  Windows `nc -l -p N`, `httpd` and friends were unreachable at 127.0.0.1.
- **tftpd on FreeBSD** failed with "Socket is already connected": `xsendto`
  falls back to `send()` on a connected socket, as it already did on Darwin.
- **`run` idle detection counts reaped children on FreeBSD** (`ki_rusage_ch`)
  **and on Windows** (a Job object), as it did on Darwin and Linux; a shell
  loop of short commands is no longer killed as idle.
- **`procinfo --tree` looks each parent up once**: on Windows it took ~6 s
  (one process snapshot per process per tree node), now ~0.25 s.
- **`sniff` captures on FreeBSD** through the cloning `/dev/bpf`; the BPF
  timestamp is copied field by field (it is a 32-bit `timeval32` on 64-bit
  macOS, which the old cast misread).
- **Regular expressions on Windows were not POSIX.** The Windows build gets
  `regcomp()` from PCRE2's POSIX wrapper, which defines `REG_EXTENDED` as 0
  and compiles every pattern as PCRE. So `grep -E '7+'` never matched (grep's
  literal extractor read it as a BRE: the literal "7+"), and every BRE was
  compiled as PCRE (`\(a\)` matched "(a)", `a\{2\}` matched "a{2}").
  `libbb/win32_regex.c` now translates POSIX BRE/ERE, with the GNU escapes, to
  PCRE, and `REG_EXTENDED` has a bit of its own. grep, sed, expr and awk agree
  with the other platforms.
- **grep printed the wrong part of a line** (every platform): when the regex
  rejected a candidate line, the fast path resumed inside it, so `grep '^0$'`
  "matched" the line `100` and printed `0`.
- **grep's linear-time verifier built only its first state**: any pattern
  needing a second step gave up and fell back to regexec. It now builds states
  as they are reached (fuzzed against libc regexec: 750,000 BRE/ERE checks,
  no mismatch).
- **`xxd -g0`** divided by zero; **`vi -H`** printed its usage before the
  feature list through a pipe; **`pscan`** died of SIGPIPE (before its report
  was written) when a port answered with RST; **`snapshot --format json`**
  emitted stack garbage after each hash (`bin2hex` does not terminate).
- **catch half-closes**: when the operator's input ends (`catch </dev/null`,
  a script piping commands in) it sends an end-of-input frame and keeps
  relaying until the payload ends, instead of dropping output in flight.
- **`procinfo --fds` and `run`'s `idle_wait`** name a connected unix socket by
  its peer's path on Linux (sock_diag) and FreeBSD (kinfo_file), as on Darwin;
  `run` now reports `idle_wait` and `children` on FreeBSD at all.
- **FreeBSD**: `ip route` prints `default` (a full 0.0.0.0 netmask); `dial`
  allocates its pty with `posix_openpt` (there is no `/dev/ptmx`); a capture
  without privileges says it needs root or CAP_NET_RAW (Linux too).
- **Symlinks on Windows**: `readlink` returned the fully resolved path (and
  failed on links busybox itself had made), `lstat` failed on a dangling link,
  `symlink` stored `/` separators Windows does not resolve, and `realpath`
  (so `readlink -f`) did not follow links. All four now behave as POSIX
  says; `ln -r` copes with drive letters, and `tar` extracts deferred links
  with their targets (the record was built with an embedded NUL through
  printf, which the Windows CRT cuts short).
- **Windows commands**: `X=2 cmd` in the shell failed with "spawn: Invalid
  argument" on every assignment prefix; a `#!` script on PATH could not be
  run, and an `.exe` later in PATH ran instead of it (both now resolve in
  PATH order, scripts through their interpreter); `run` refused
  `/bin/sh -c …` under MSYS as "command not found".
- **`sh -c` under `run --pty` lost its output** about one run in six on
  FreeBSD: ash's process-group watchdog still held the terminal when a short
  script's shell exited, and a session leader exiting while another process
  has the pty open gets the terminal revoked, unread output included. The
  shell now waits (one pipe read) until the watchdog has let go of every
  inherited descriptor.
- **Windows shell options**: `sh --format json|--timeout|--max-bytes|--pty|
  --brief …` (ash's agent options) work when `sh` is hush, as it is on
  Windows; `env -u VAR` unsets (the CRT ignores `putenv("VAR")`), and
  `envdir` no longer dies opening `.` to remember the directory.
- **`date +%s` on Windows** printed nothing (the CRT's strftime has no `%s`);
  `%s`, `%k`, `%l` and `%P` are expanded from the real time values.
- **FreeBSD `run --pty`** clears `IMAXBEL`: the line discipline rang the bell
  into the captured output whenever the feeder filled the input queue.
  **`pscan`** on the BSDs counts an RST reported as `EPIPE`/`ECONNRESET` as a
  closed port instead of waiting out the timeout on each one.
- **`build.sh` no longer installs a stale binary** when make fails: the output
  filter hid make's status, and the previous build's binary was copied to
  dist/ as if new.
- **Test harness**: `scripts/windows-vm.sh reap` stops servers that suites
  leaked on Windows (MSYS `kill` cannot reach native processes); the Linux
  container drops docker's seccomp profile so `box` can create user
  namespaces as on a stock host; tools in tests/ that are not suites
  (rg-fd-parity, ssh-interop-probe, platform-diff) are no longer run as such.
  Suite fixes for GNU vs BSD tools (`stat`), `lo` vs `lo0`, a second default
  route on VM hosts, coverage-only hooks (skipped on release binaries), an
  unbounded `top -m`, and bash 3.2 empty arrays.
- Patch **0138-four-platform-test-parity** carries the source changes;
  `scripts/regen-parity-patch.sh` regenerates it, taking only marked hunks
  from files that also carry other in-flight work.

### `sshd`: the fourth ultra pass — revocation, and hostile coverage of the fetch channel

- **`@revoked` now means revoked.** authorized_keys `@revoked` lines were
  skipped like any marker, which left a revocation with NO effect: the same
  key on an unrestricted line still authenticated. OpenSSH semantics are the
  opposite — revocation overrides authorization — and the server now tracks
  revoked blobs at load and refuses them even when they also appear on an
  authorized line. Suite-asserted both ways (refused while dual-listed,
  working after the revocation is removed) and verified in the linux-arm64
  container.
- **The fetch subsystem gets hostile coverage.** The concurrent session's
  new one-file transfer channel (subsystem "fetch", ssh --get/--put) is part
  of this component, so it gets the same treatment as everything else:
  `tests/sshd-postauth.py` grew two cases driving the parser with hostile
  requests through a real authenticated channel — unknown requests, GET of
  missing files and directories, control-byte paths, PUT with bad size or
  mode, over-capacity sizes, a claimed-100-bytes-delivered-10 PUT (must ERR
  AND unlink the half-written file), and a 9000-byte line past the parser's
  4096 cap (must close cleanly, never parse past its buffer). Every probe
  came back with its ERR line — the parser was already solid; now it is
  proven, which is the only state that counts here.
- **The review of the fetch code itself found no defect**: line and size
  caps, control-byte path checks, digest-verified PUTs with unlink-on-
  failure, regular-file-only GETs. The one design note — paths grant no more
  than the invoking user already has, exactly like exec over the same
  channel — is documented in fetch.h and is the single-user server's model.

### `sshd`: server-initiated rekey — the last RFC 4253 gap

- **The server now initiates re-exchange** (RFC 4253 9: after ~1 GB, ~1 h, or
  before sequence numbers wrap): a server that only ever followed left its own
  key hygiene to every peer's goodwill. The budget drives from the NEWKEYS
  handover; `-o RekeyLimit=SIZE` overrides it with the client's exact spelling
  and parse (default 1 G, floor 16 K) — and an unknown `-o` is fatal at
  startup, not silently ignored. Proven live: my client and OpenSSH's both
  carried 400 KB through **80 server-initiated rekeys** with zero data loss,
  on macOS and in the linux-arm64 container.
- **Strict kex gates our own sends during an exchange** — found by OpenSSH,
  which refuses with "non-transport message during key exchange" if the
  server sends channel data between its KEXINIT and NEWKEYS (my own client
  tolerated the violation; OpenSSH is right and the pump now stops reading
  the child's output, and defers WINDOW_ADJUSTs, replies and UNIMPLEMENTEDs,
  until the exchange completes — the child backpressures into its pipe).
- **A one-character getopt bug that killed the listener at startup**: adding
  `-o` to the option string as "vi:o:" bound the colon to the concurrent
  session's new `-i` flag, so getopt32 expected six argument pointers where
  five were passed and wrote through garbage — a segfault before the first
  banner line. ASan's stack (vgetopt32) pinned it in minutes; the fix is
  "vio:". getopt32 strings are positional: a misplaced colon silently shifts
  every pointer after it.
- **The accept loop survives descriptor exhaustion**: EMFILE/ENFILE now
  pauses one second instead of spinning at 100% CPU, so a resource storm
  cannot turn the listener into a space heater.
- **tests/sshd-suite.sh 30 → 34**: transfers undisturbed by server-initiated
  rekeys (both clients), several rekeys actually happening at 16 K, the
  loud refusal of unknown `-o`.

### `sshd`: the second ultra pass — fail-open, wedges, and the corpus that reaches past auth

- **authorized_keys options are now fail-closed.** A line like
  `restrict ssh-ed25519 AAAA…` or `command="…" ssh-ed25519 AAAA…` used to be
  parsed PAST its options prefix and fully authorized: an operator who wrote
  `restrict` got unrestricted exec and a `command=` key got arbitrary
  commands — silent fail-open. This server cannot honour those options, so
  it refuses the key and says so loudly, with the line number to fix.
- **A hostile client could wedge a session forever** (found by the new
  post-auth corpus): the pump disarmed socket reads once the queue reached
  the receive window, so a violating packet was never read — the session
  stalled instead of dying, and no compliant behavior could unwedge it.
  The socket is now always armed: the violating packet gets read and the
  connection dies loudly for exceeding the window (bounded: the queue holds
  at most the window plus one packet). Backpressure for compliant clients is
  unchanged — verified again at 7 MB.
- **The pump accepted EOF for any channel number** — an EOF aimed at a
  nonexistent channel was silently treated as stdin EOF. Now checked like
  DATA and WINDOW, and the corpus asserts the loud refusal.
- **Sessions are isolated from the daemon**: each session child calls
  `setsid()` (a Ctrl-C at the terminal sshd was started from, or any group
  signal, can no longer reach running commands — asserted: the command's
  process group differs from the listener's), and the exec'd command runs at
  `/` instead of whatever directory the daemon happened to start in.
- **A channel may be opened and closed with no request at all** (a probe, a
  change of mind — legal per RFC 4254): answered with a close, not an error,
  and the connection stays usable.
- **`tests/sshd-postauth.py` (10 cases)**: the corpus that reaches PAST
  authentication — a real asyncssh client performs the full kex and publickey
  auth, then injects malformed channel-layer packets through
  `send_packet` raw fields (lying string lengths, unknown channel numbers, a
  3 MB window-violating flood, an injected KEXINIT, a request storm, EOF-then-
  data, open-then-close). Every case asserts the listener keeps its PID,
  the expected refusal reason appears in the log, and a clean session still
  works afterwards. No case may hang the harness: each is bounded by a
  15-second timeout.
- **`tests/sshd-suite.sh` 26 → 30**: options-prefixed keys refused loudly,
  sessions run at `/`, process-group isolation, plus the existing matrix.

### `sshd`: the ultra-hardening pass

- **fd hygiene in the exec'd command** (found by asking what the command can
  see): the exec'd child inherited the raw SSH session socket — a command
  that could write it could inject packets into the transport, and holding it
  kept the TCP connection open behind the session's back. The spawn child now
  closes everything past 0/1/2 like OpenSSH does, and the suite asserts the
  exec'd process holds no more descriptors than the local OS gives any
  process (measured: six inherited fds before, the loader's own two after).
- **The child-counter race**: the listener's live-children count was
  incremented in the accept loop and decremented from the SIGCHLD reaper —
  two read-modify-writes with no atomicity, so a signal landing mid-increment
  loses a decrement and the 64-connection cap creeps upward until the server
  refuses everything. SIGCHLD is now blocked across fork-and-increment, the
  counter is `sig_atomic_t`, and the suite asserts 25 rapid sessions against
  one listener all succeed.
- **Window flow control proven at 7 MB**: `seq 1000000 | ssh 'sleep 3; cat'`
  delivers every line through a 2 MB channel window with a sleeping reader —
  the client throttles, the server returns credit as data is consumed, and
  nothing dies. Now a permanent suite assertion (backpressure must stall,
  never kill the connection).
- **Hostile corpus 17 → 22**: a strict-kex guess violation
  (first_kex_packet_follows with an unmatched guess — Terrapin rules say die),
  KEXINITs with empty namelists, a truncated KEXINIT, CR-only banner abuse,
  and a 100-connection rapid-fire storm that must leave the listener's PID
  untouched and still serving.

### `sshd`: the minimal server, sharing the client's hardened transport

- **`sshd` ships** (`WITH_SSH=1`, same object as the client): a hyper-minimal
  SSH-2 server built on the ssh client's transport with the roles reversed.
  Same kex (curve25519/nistp256/p384/p521/dh14/dh16), same AEAD-only ciphers
  (chacha20-poly1305, aes256-gcm, aes-ctr+hmac-sha2), same strict-KEX with
  sequence reset on every NEWKEYS, same key loader with the 0600 permission
  gate. What a server does differently is implemented, measured and asserted:
  the KDF letters swap (A/C/E become the server's *inbound* keys), negotiation
  walks the *client's* list per RFC 4253 7.1, the exchange hash is *signed*
  with the host key by the same three sign-blob functions the client uses for
  publickey auth, and publickey is the only auth method — no password is ever
  parsed, hashed or compared.
- **Zero-config first run**: with no `-h`, an ed25519 host key is generated
  (a TweetNaCl sign of the empty message *is* the keypair derivation) and
  written in the OpenSSH private format the loader already parses, 0600, with
  a matching `.pub` line to drop into authorized_keys.
- **Session model**: fork per connection (crash isolation; a hostile peer may
  kill any session child, never the listener), a 2-minute login-grace alarm
  pre-auth, max 6 authentication attempts, one `exec`/`shell` channel at a
  time but many channels per connection (asyncssh's run() pattern), separated
  stdout/stderr via extended data, RFC 4254 window flow control with
  backpressure, exit-status propagation, and client-initiated rekey mid-stream.
  No privilege separation: it runs as the invoking user, by design and loudly
  documented.
- **Interop proven against three independent clients**: the busybox ssh
  client, OpenSSH 10.5 and asyncssh 2.24 all exec, pipe stdin, separate
  stderr, propagate exit codes, and survive pty refusal (there is no pty;
  OpenSSH with forced `-tt` aborts cleanly, default sessions fall back).
  asyncssh runs three commands over one connection.
- **Three real bugs the interop caught, all fixed and regression-tested**:
  the KDF input `K` was never mpint-encoded server-side (both sides derived
  from nothing; the host-key signature still verified because H does not use
  it); `strlen()` ran on a non-NUL-terminated wire slice in the auth verify;
  and a poll race hung every session whose command exited within ~100 µs of
  its last output (the pipe EOF can surface before the kernel registers the
  exit, and the pump's only armed fd then sat in an infinite poll — fixed by
  bounding the poll while the child is unreaped).
- **New test batteries**: `tests/sshd-suite.sh` (23 assertions: three-client
  interop, exit codes, stdin, stderr, 50000-line throughput with rekey,
  multi-channel, wrong-key and password-method refusals, host-key permission
  gate, missing/empty authorized_keys, auto-generation, listener survival)
  and `tests/sshd-hostile.py` (17 hostile pre-auth connections: garbage and
  oversized banners, NUL in banner, 4 GB KEXINIT strings, unknown types,
  pre-banner binary floods, half-banners — the listener must keep its PID and
  still serve a clean session afterwards). Both green on release and
  ASan+UBSan builds.

### `ssh`: the full pinning surface, and the bug it flushed out

- **`-o KexAlgorithms=`, `-o Ciphers=`, `-o MACs=`** join `HostKeyAlgorithms`
  as downgrade stops, completing OpenSSH's pinning surface. A pin narrows the
  ADVERTISED namelist (RFC 4253 makes the negotiated algorithm the first name
  on the client's list the server also offers) — not merely what the client
  accepts — and an unsatisfiable or nonsensical pin is refused naming the pin,
  at negotiation or at option-parse time. Suite test count 85 → 91: satisfied
  pins connect and negotiate exactly the pinned algorithms (asserted from the
  trace), unsatisfiable pins are refused, nonsense pins die at parse.
- **The pins exposed a latent interop bug: aes256-gcm never worked against
  asyncssh** — invisible until now because both sides prefer chacha20 and
  nothing could force gcm. A pin that only filtered acceptance let the server
  pick chacha20 while the client assumed gcm, and the first "length" it read
  was chacha ciphertext: `bad gcm length 98721681`. Byte-level proof via a TCP
  tee: asyncssh's first post-NEWKEYS packet has no cleartext length. The
  advertise-only-pinned fix aligns both sides; the pinned gcm session against
  asyncssh now completes cleanly.
- **linux-amd64 filter: structurally validated.** The amd64 BPF program is
  accepted by the kernel's validator (81 instructions, installed on arm64 as
  a cross-check) and its wrong-architecture guard kills on the first syscall
  exactly as designed — the x32-ABI bypass defense proven live. Full live
  enforcement on real amd64 hardware remains environment-blocked: Rosetta
  forbids seccomp installs from translated processes, measured with a
  one-instruction trivial filter (EINVAL).
- Harness: the banner-close retry budget is now two, after two consecutive
  one-shot sshd deaths were measured under a concurrent build storm; three
  consecutive 91/0 ASan suite runs during that same storm.

### `ssh`: the Linux session runs in a seccomp sandbox too

The recorded follow-up to the macOS seatbelt round, closed:

- **A hand-rolled seccomp filter now covers the post-auth session on Linux**
  (arm64 and amd64 tables; other platforms no-op), with the same policy as
  seatbelt — no new files, no exec, no fork — and one notch stricter:
  **connect() is denied**, because the client's only post-auth sockets are
  forward listeners. The allow-list is *measured*: the union of syscalls the
  client itself used across session, stdin and forwarding runs under strace
  in a native arm64 container, minus the wrapper's noise, plus the certainly-
  needed machinery; `bind/listen/accept4` ride along only with `-L`, and a
  wrong-architecture syscall (the x32-ABI bypass) kills the process.
  Default action is `ERRNO(EPERM)` — the same semantics as seatbelt. The
  same `-o Sandbox=no/yes` options govern it; instrumented (ASan) builds
  skip the filter with a note, since the sanitizer's own threads would
  violate it. Verified in an alpine arm64 container against real sshd:
  session, both streams, exit codes, stdin, **rekey at RekeyLimit=16K**
  (entropy survives the filter), and **an HTTP fetch tunneled end-to-end
  through `-L`** — `TUNNEL-THROUGH-SECCOMP`. Enforcement measured
  standalone: `open("/etc/passwd")` → EPERM, `fork()` → EPERM, writes flow.
- **`-L` forwarding was broken on linux-arm64 all along — found and fixed.**
  The client called plain `accept()`, which arm64 Linux never implemented
  (only `accept4`): the poll loop spun on `ENOSYS` forever while the tunnel
  silently served nothing. The first fix (`accept4(...,0)`) exposed the
  second half: zig's bundled musl routes `accept4(flags==0)` straight to
  `accept()` — the flags must be nonzero. `fwd_accept()` now uses
  `accept4(..., SOCK_CLOEXEC)` on Linux. Exposed only because this round's
  strace finally pushed a connection through the tunnel.
- **`-L` bind addresses are now resolved at startup** (`resolve_fwd_bind`),
  before the sandbox closes file access — a post-auth `getaddrinfo` cannot
  read resolv.conf under either the seatbelt or the seccomp profile. This
  also pins the tunnel's bind address at launch. (The forward *target* is
  unaffected: the client sends the hostname to the server, which resolves
  it — RFC 4254 direct-tcpip.)

### `ssh`: ultra hardening (the session runs in a sandbox)

- **The whole post-auth session now runs inside a macOS Seatbelt sandbox**,
  on by default: after the key is loaded, known_hosts recorded and the peer
  authenticated, the process may not open a single file in either direction,
  exec, or fork — only talk to a peer it already distrusts. A parser escape
  from the session loop now has nothing to steal and nowhere to go. Measured
  before writing a line of profile: reads/writes through already-open
  descriptors pass `file-*` denials (so stdout redirection, piped stdin, tty
  raw mode and the entropy fd all keep working), and `mmap` needs the mach
  bucket (`syscall-mach`/`mach-lookup`) or malloc traps. `-L` adds only
  loopback bind/inbound plus resolv.conf/hosts for target DNS;
  `-o Sandbox=no` opts out; `-o Sandbox=yes` makes application failure fatal
  (default: loud warning and continue, so an OS that drops the deprecated
  `sandbox_init` API cannot brick the client). Linux builds are unaffected
  (no-op, seccomp recorded as follow-up). Enforcement measured standalone:
  `open("/etc/passwd")` → denied under the shipped profile.
  The entire suite — output, exit status, TOFU, rekey entropy, six concurrent
  forwarded connections — passes *inside* the sandbox, on release and under
  ASan+UBSan (whose shadow-memory mappings survive it).
- **`-o HostKeyAlgorithms=...`** pins the acceptable host key algorithms: the
  server must offer one of them or the exchange is refused naming the pin —
  a downgrade into a weaker key by an algorithm-stripping middlebox is no
  longer possible when the user pins.
- **The key-file buffer is `mlock`ed during parsing** (munlock at every
  zeroize), completing the no-swap story for the seconds the raw PEM/DER
  text exists.
- `tests/ssh-client.sh` is now 85 tests: six new assertions cover the
  sandbox applying by default, a sandboxed session still working,
  `-o Sandbox=no`, and both pinning outcomes (satisfied pin connects,
  unsatisfiable pin is fatal).
- **The suite's intermittent failures under load are diagnosed and fixed.**
  A 25-run hunt caught them with evidence: connection-refused, empty session
  output, and silent whole-suite aborts across four different kex/cipher
  combos — every one `sshd -d` losing the bind/spawn race under machine load,
  the client exonerated by direct reproduction. `start_sshd` now retries with
  a fresh port (and says so), and all 50 session/negotiation failure messages
  embed the captured client output, so the next flake names itself.

### `ssh`: hardening round (secrets never hit disk, keys never leak)

Defense-in-depth beyond memory safety, each item asserted from the outside in
`tests/ssh-client.sh` (section 12):

- **Core dumps are disabled** (`setrlimit(RLIMIT_CORE, 0)` after getopt, before
  the first secret is derived): a crash no longer writes the private key, the
  session keys and the session plaintext to disk. Visible at `-v`.
- **Long-lived secrets are `mlock`ed** — session keys both directions, staged
  rekey keys, the Ed25519 seed, the RSA context and the session id are locked
  against swap. Failure (locked-memory limit in a container) degrades loudly
  at `-v`, never fatally. `scrub_secrets()` still zeroizes everything at exit.
- **A private key readable by group or other is refused** (OpenSSH's rule): an
  explicit `-i` dies with a message naming the fix; a *default* identity
  (`~/.ssh/id_*`) is warned about and skipped so a stale 0644 key cannot
  shadow a usable one — exactly OpenSSH's behaviour, measured against it.
- **A failed TOFU record says so**: `warning: CANNOT record the host key …
  (the next connection will not verify it)` instead of silently leaving the
  user without MITM protection; the session itself continues.
- **`-L` binds loopback only** — verified live (`lsof`: `127.0.0.1:18999
  (LISTEN)`, never a wildcard bind), matching OpenSSH's default.
- **Two new fuzz surfaces in the permanent corpus** (`tests/ssh-keyfuzz.py`,
  274 → 299 cases): 15 hostile `known_hosts` files (1 MB lines, NULs,
  `@revoked`/`@cert-authority` markers, hashed entries, a fully-parsed wrong
  key forcing HOST KEY MISMATCH) and 10 hostile `-o` values (RekeyLimit
  boundaries, unknown options). Plus a `--random N` campaign mode: 1200
  random byte-level mutations of all seven key formats — **1499 cases,
  0 failed** under ASan+UBSan with the vendored crypto instrumented.

### `ssh`: adversarial hardening, round 5 (local files + vendored crypto)

The input class no prior round attacked: files the client is told to trust.

- **`SANITIZE=1` now instruments the vendored libraries too** (new
  `VENDOR_SAN`/`VENDOR_OPT` knobs in `build.sh` → `vendor/build-vendor.sh`, and
  the grammar-dylib links carry the same flags): 48,103 ASan/UBSan symbols in
  `libbb_vendor.a`. The crypto the ssh client drives (Mbed TLS ECDSA/ECDH/RSA)
  is no longer invisible to the sanitizer build. Release builds are unchanged.
- **`tests/ssh-keyfuzz.py`** — a 274-case corpus against the `-i` key loader
  and the `-L` spec parser: truncations and bit flips across all seven key
  formats, directed length-field attacks inside the decoded openssh container,
  PEM armor abuse, garbage/empty/oversize/directory keys, and 17 adversarial
  forward specs. Any crash, signal death, sanitizer report or hang fails.
  274/274 clean on release and on the fully-instrumented build; a `--quick`
  sample is suite test 72.
- **PKCS#8 support was claimed but broken — and the first fix exposed a
  worse bug.** The usage text promises PKCS#8; the vendored Mbed TLS has no
  PK/ASN.1 parser (`mbedtls_pk_parse_key` fails every PEM/DER with -0x3d00),
  so the route always died. Routing those keys to the existing SEC1 scanner
  instead made it silently import the **P-256 generator's X coordinate**
  (openssl embeds explicit curve parameters *before* the key, and they
  contain a `04 20`-shaped pattern of their own) — a valid but wrong key
  that authenticates against nothing. Fixed with a strict, subtraction-first
  DER walk (`der_hdr`/`load_pkcs8_ecdsa`): unwrap the PrivateKeyInfo, scan
  only the inner SEC1 slice; raw-DER files peek at the element after the
  version INTEGER to tell PKCS#8 from SEC1; PKCS#8-wrapped RSA is refused
  with a message naming the conversion. All seven formats now authenticate.
- The intermittent `aes256-ctr + ecdh-nistp256` suite failure under ASan is
  **unreproducible** (0 of 120 targeted exchanges) and now leaves its
  evidence: the cipher session tests keep the client's `-v` trace and stderr
  in the failure message instead of discarding them.

### `ssh`: adversarial hardening, round 4 (execution proof)

The hostile-input corpus and the sanitizer build now prove on the wire what
inspection could only claim:

- **`die()` prints the reason before the best-effort `SSH_MSG_DISCONNECT`.**
  A hostile peer that hangs up mid-death made the disconnect write fail, and
  the recursive `die("write failed: Broken pipe")` *replaced* the real reason
  (found by the corpus running under ASan, where the slower client misses the
  peer's 0.2 s window). Now the local reason is always the first line on
  stderr; the peer still gets its DISCONNECT when the write succeeds.
- **The hostile corpus reaches the parsers it claims to test.** Its KEXINIT
cases were sent as raw payloads, so the client read the payload bytes as the
packet *length* field and rejected them at framing (`bad packet length
339820865` = `0x14414141`); the 4 GB string length never reached `rb_str`.
  With correct framing the corpus now proves the subtraction-first bounds
  check live — `truncated string (len 4294967288, 17 left)` — including under
  ASan+UBSan, and asserts the pre-kex phase is fail-closed on unknown
  messages (`unexpected message 255 before KEXINIT`), like OpenSSH's pre-auth
  dispatch.
- **`SSH_MSG_UNIMPLEMENTED` is proven on the wire** (`tests/ssh-unimplemented.py`,
  wired into `tests/ssh-client.sh`): a real asyncssh server completes kex and
  publickey auth, injects an unassigned message type post-auth, and asserts
  the client answers with UNIMPLEMENTED echoing the exact sequence number and
  completes the session. asyncssh's own logging (`log_sent_packet`) supplies
  the authoritative wire sequence numbers — reading `_send_seq` at
  `send_packet()` entry is off by one, because asyncssh recursively inserts an
  `SSH_MSG_IGNORE` inside that same call (the client counts those exactly, as
  MAC verification requires).
- **Stack-attack sweep**: no VLA, no `alloca`, no peer-controlled array
  indices (channel numbers are compared in a find loop, never used as
  indices), and the one `strcat` site is provably in-bounds.

### `ssh`: RFC compliance pass (4253 / 4254)

The client now does what the transport and connection RFCs require of it, not just
what OpenSSH tolerates:

- **`SSH_MSG_DISCONNECT` on a fatal error** (RFC 4253 §11.1) with a reason code and
  message, so a server logs *why* instead of "connection closed".
- **`SSH_MSG_UNIMPLEMENTED`** for an unknown message type (RFC 4253 §11.4).
- **`exit-signal`** (RFC 4254 §6.10): a command killed by a signal used to report
  **success**; it now exits 128 + the signal (SIGTERM → 143, SIGKILL → 137) and names
  the signal on stderr.
- **Channel request replies** (RFC 4254 §5.4) and a refusal of our own `exec`/`shell`
  request is reported instead of hanging.
- **`first_kex_packet_follows`** (RFC 4253 §7.1): the server's guessed packet is
  compared with the negotiated algorithms and discarded when it does not match.
- **Re-keying** (RFC 4253 §9) at 1 GB or 1 hour, with `-o RekeyLimit=N[KMG]` to
  override and keys installed at the NEWKEYS handover so a re-exchange cannot
  desynchronise the ciphers. In-flight data and its window credit are carried across
  the exchange, since strict KEX forbids answering them mid-flight.
- **`-o` may be repeated**, as with OpenSSH (getopt32 otherwise keeps only the last),
  and `-o StrictHostKeyChecking=no` now warns on a changed host key instead of
  aborting, which is what `no` means.

- **Local port forwarding** (RFC 4254 §7.2 `direct-tcpip`): `-L [BIND:]PORT:HOST:PORT`
  (repeatable) with `-N`, as a tunnel. **Multiplexed**: every accepted connection
  gets its own channel number and all live channels are polled together, so six
  simultaneous fetches through one tunnel all complete (verified). `PORT 0` prints
  the port it bound; `-L` with a session command is still refused rather than
  half-implemented.
- **`USERAUTH_FAILURE` is read** (RFC 4252 §5.1): the name-list of methods that can
  continue is reported, so a refusal says `server allows: publickey,password,
  keyboard-interactive` instead of just "refused".
- **Receive-path violations fixed**: `SSH_MSG_GLOBAL_REQUEST` was answered even when
  `want_reply` was false (RFC 4254 §4 forbids the reply), `SSH_MSG_IGNORE`/`DEBUG`/
  `EXT_INFO` fell through to `SSH_MSG_UNIMPLEMENTED` instead of being ignored
  (RFC 4253 §11.2/§11.3), a server `SSH_MSG_DISCONNECT` was answered with
  UNIMPLEMENTED instead of ending the session, and a server-initiated
  `SSH_MSG_CHANNEL_OPEN` now gets `CHANNEL_OPEN_FAILURE` (§5.1).
- **`CHANNEL_OPEN_CONFIRMATION` parsed per spec** (`recipient, sender, window,
  maxpacket`): the session path read `sender` as the window size, and the same
  mistake in the forwarding path kept the tunnel from ever polling the local
  socket, so it served exactly one connection and then hung.
`tests/ssh-client.sh` grew to 66 assertions, including the 143/137 exit codes,
`Received disconnect` in the server log, and a second KEXINIT under a forced rekey.
The audit, including the two deliberate deviations, is in
`docs/architecture/ssh-client-rfc-compliance-audit.md`.

### `proxy` and `sniff`: forwarding, capture and network logs

Three capabilities on one shared log format. Both applets emit one event per line,
either `2026-12-13T02:19:06.106988Z accept src=127.0.0.1:50234 in_flight=0` or the
same as JSON (`-J`), to a file (`-L`, 0600), to stdout/stderr, or to syslog (`-S`).

- **`proxy LISTEN CONNECT`** — forward a TCP port and record what went through it.
  `-u` adds what the connection *was*: the request line, the `Host` header and the
  response status, read from the first chunk in each direction without buffering or
  changing a byte.
  Fork per connection by default (`-s` serves one at a time), idle timeout (`-t`,
  default 300 s, `0` disables), concurrency cap (`-m`), half-close propagated so
  `ssh host cat`, HTTP and SMTP behave, and a `listen`/`accept`/`connect`/`close`
  event per connection carrying source, destination, bytes in each direction,
  duration and the reason the connection ended.
- **`sniff`** — capture frames (`/dev/bpf*` on Darwin, `AF_PACKET` on Linux), decode
  each to one line (IPv4/IPv6, TCP with flags, UDP, ICMP, ARP; ports and payload
  length), `-x` for a hex payload, `-w` to write a standard pcap for Wireshark, `-r`
  to decode or re-write an existing capture with no privileges, `-c`/`-t` to bound a
  run, and `-H`/`-p`/`-P` filters.
- **Sniffing, as distinct from capturing.** `sniff` reads inside the payload: DNS
  question names (`dns=www.example.com`), HTTP start lines with their `Host` header
  (`http=GET /index.html HTTP/1.1 host=example.com:8090`), `-A` for the payload as
  escaped ASCII on one line, and `-m PATTERN` / `-I` to keep only packets whose
  payload contains a string. Nothing is reassembled: a request split across segments
  is shown on the segment that carries it.
- **Verified against real traffic**, not just fixtures: a capture on `lo` inside a
  native arm64 Linux container (where root is available) recorded a full TCP
  transaction — SYN, SYN-ACK, ACK, request, response — and the resulting pcap is
  read back identically by the macOS build and by `tcpdump`, down to the
  microsecond. `proxy` and `sniff` were run together in the same container, so the
  relay's own upstream hop shows up in the capture.
- Two bugs that only real traffic exposed: `AF_PACKET` on loopback delivers every
  packet twice (outgoing and incoming), so `-i lo` showed duplicates until
  `PACKET_IGNORE_OUTGOING` was set; and packet log lines were stamped with the
  replay time rather than the packet's capture time, and rendered local time with
  a `Z` suffix — both now correct, so a replay of an old capture keeps its own
  timestamps and they are genuinely UTC.
- **Adversarial input, bounded reads.** A captured frame and a relayed stream are
  fully attacker-controlled, so every decoder read is bounded by the bytes actually
  present, never by a length the packet *claims*. A packet carries two payload
  lengths — the header's claim (IPv4 total-length) and the bytes captured under
  snaplen — and the `-x` hex and `-A` ascii dumps and the `-m` match all use the
  captured count, so a truncated or lying packet cannot read past the end of the
  frame (an out-of-bounds read / heap info-leak the hex dump had, now fixed). The
  pcap record reader caps `caplen` before allocating, and the proxy's start-line /
  `Host` scan is bounded the same way. Pinned by the "hardening: truncated capture"
  case in `tests/net-tools.sh`. `sniff`, `proxy` and the shared header `netlog.h`
  are captured in patch 0134 (`scripts/regen-sniff-proxy-patch.sh`).
- **`dnsq`** — a DNS lookup client that does not go through the libc resolver:
  `-t A|AAAA|MX|TXT|SRV|PTR|CNAME|NS|SOA|ANY`, `-s SERVER[:PORT]`, `-i ID` to pin
  the query id, `-x` for reverse lookups, `-q` for values only, and the same
  `-J`/`-S`/`-L` logging as the other two. Queries go over UDP and retry over TCP
  when the reply comes back truncated. Names are parsed by hand, including
  compression pointers, so a reply from any server reads the same.
- **`sntp`** — an NTP client (RFC 4330 / RFC 5905 client mode) that reports the
  offset, round-trip delay and jitter instead of setting the clock: `-c N` samples,
  `-q` for the offset in seconds, plus the usual `-J`/`-S`/`-L` logging. Replies
  are validated — server mode, stratum 1..15, a nonzero transmit timestamp, and the
  originate field must echo what was sent, so an off-path spoofer cannot answer;
  Kiss-o'-Death (stratum 0) is reported rather than used. NTP era rollover and the
  1900 epoch are handled, so it will not misread a clock after 2036.
- **UDP forwarding** — `proxy -U` relays datagrams: one connected upstream socket
  per client, a session table keyed by client address, the same idle timeout, and
  per-session byte counts in the log (`udp_open`/`udp_close`, `reason=idle` on
  expiry, `evicted` when the table is full). `-v` logs every datagram.
- All four are off with `WITH_NET_TOOLS=0`. `tests/net-tools.sh` covers the decoder,
  the filters, DNS/HTTP decoding, the pcap round trip, packet timestamps, a live
  TCP relay with its log, `-u` application logging, a DNS lookup against a canned
  responder, a datagram relay through `proxy -U` and NTP queries against a
  reflecting responder including a Kiss-o'-Death rejection (63 assertions; the
  capture case skips unless `/dev/bpf*` is readable, the UDP/DNS/NTP cases skip
  without perl).

### `ssh`: a minimal, standards-compliant SSH-2 client (patch 0128)

A shipped `ssh` applet that talks to stock OpenSSH (verified against OpenSSH 10.5p1 and
against asyncssh as an independent reference). It stays deliberately small — one channel,
no config files, no agent, no forwarding, no scp/sftp — but negotiates a full modern
algorithm set so it drops into real environments. Built on the unified Mbed TLS, with
Ed25519 supplied by a bundled, byte-verified TweetNaCl subset (Mbed TLS has no EdDSA).

- **Algorithms, all negotiated, modern only.**
  - kex: `curve25519-sha256` (and the `@libssh.org` alias), `ecdh-sha2-nistp256`,
    `ecdh-sha2-nistp384`, `ecdh-sha2-nistp521`, and the fixed MODP Diffie-Hellman
    groups `diffie-hellman-group14-sha256` and `diffie-hellman-group16-sha512`
    (RFC 3526) for servers with ECC kex disabled — the exchange hash follows the
    method (SHA-256/384/512).
  - host keys: `ssh-ed25519`, `ecdsa-sha2-nistp256`, `rsa-sha2-256`/`rsa-sha2-512`.
  - ciphers: `chacha20-poly1305@openssh.com`, `aes256-gcm@openssh.com`, and
    `aes128-ctr`/`aes256-ctr` with `hmac-sha2-256`/`512` in both the `-etm@openssh.com`
    and the standard encrypt-and-MAC framings.
  - auth: publickey with `ssh-ed25519`, `ecdsa-sha2-nistp256` or `rsa-sha2-256`/`512`;
    the RSA signature algorithm is taken from the server's `EXT_INFO` `server-sig-algs`
    (RFC 8308), defaulting to `rsa-sha2-512`.
  - No SHA-1, no CBC, no `ssh-rsa` (RSA signs with SHA-2 only), no 3DES, no compression.
- **Private keys in the formats people actually have.** OpenSSH v1 (the default since
  OpenSSH 7.8), SEC1 EC (PEM or DER), and PKCS#1 / PKCS#8 PEM — read directly, no
  `openssl` conversion step. Unencrypted keys only.
- **Interactive shell or exec.** With no COMMAND and a tty, it requests a pty and a login
  shell, puts the terminal into raw mode and propagates `SIGWINCH` as a live
  window-change; `-T` forces no pty. With a COMMAND it execs: stdout/stderr stay separate,
  the remote exit status becomes the applet's, stdin is forwarded with the peer's window
  respected, and EOF is half-closed so `ssh host cat > file` and pipelines work.
- **Host key verification, with remembering.** The server signature is checked over the
  exchange hash before any session data is trusted (Ed25519 via the bundled TweetNaCl;
  ECDSA and RSA via Mbed TLS). An unknown host has its SHA256 fingerprint printed and its
  key appended to `~/.ssh/known_hosts` (mode 0600, `[host]:port` for a non-default port);
  a *changed* key is fatal. `-o StrictHostKeyChecking=no` disables check and record,
  `=yes` refuses hosts not already known.
- **Strict key exchange (Terrapin, CVE-2023-48795).** The client advertises
  `kex-strict-c-v00@openssh.com` and enforces the mitigation when the server offers it:
  no extraneous messages before NEWKEYS, both sequence numbers reset afterwards.
- **Discoverable.** `ssh` is listed in `busybox --caps` and carries a `--caps --tools`
  record so an agent can read its contract without spawning `--help`.
- `WITH_SSH=0` builds without it; on by default. `tests/ssh-client.sh` is self-contained
  on loopback and covers every kex, cipher, MAC, host-key and auth type, the pty shell,
  exec/exit-status/stdin plumbing, known-hosts behaviour and the refusals — 56 assertions.

### connect-back TLS debug terminal (`dial` + `catch`)

Two new networking applets give a shell into any container or namespace that can
reach out but cannot be reached in — the NAT / egress-only case where a forward
shell is useless. `dial` is a payload that opens one *outbound* TLS connection and
carries a PTY back through it; `catch` is the operator-side listener that drops your
terminal onto the first payload that connects. It is the reverse-tunnel model
(`ssh -R`, `ngrok`, `cloudflared`) as one static binary with no daemon and no config.

- The channel is always authenticated and encrypted — there is no anonymous-shell
  mode, and `dial` refuses to start without a credential. Default is a shared
  **passphrase** (`-k` / `--key-file` / `$DIAL_KEY` / `$CATCH_KEY`) keying a
  forward-secret TLS 1.2 ECDHE-PSK handshake
  (`TLS-ECDHE-PSK-WITH-CHACHA20-POLY1305`); a wrong passphrase fails the handshake
  and spawns nothing.
- **mTLS** is available when certificates are supplied: `catch -f server.pem` with
  `dial --cacert server.crt -n <name>` (and `--client-ca` to also verify the
  payload), authenticating with X.509 up to TLS 1.3. `dial` always verifies the
  operator in cert mode.
- Egress through a web proxy is handled: `dial -x http://proxy:port` (or
  `$HTTPS_PROXY`) tunnels via HTTP `CONNECT`.
- A real controlling terminal is allocated for the remote program (default `sh`),
  with live window-size propagation (`SIGWINCH` → framed resize → `TIOCSWINSZ`);
  `-T` uses plain pipes, and `-r` reconnects with backoff over a flaky link.

This is the inverse of the covert `nc -e` backdoor this build compiles out: it
authenticates both ends, encrypts the stream, and runs nothing without a key. New
source lives in `networking/dial.c`, `networking/catch.c` and `networking/revterm.h`,
with TLS-PSK support added to `libbb/bb_tls.c` + `include/bb_tls.h`; covered by
[tests/dial-catch.sh](tests/dial-catch.sh) (13 cases: passphrase roundtrip,
wrong-passphrase and no-auth rejection, PTY + initial/live resize, HTTP `CONNECT`
proxying, mTLS with wrong-CA rejection).

### gunzip copies stored blocks, gzip copies stored bytes (patches 0102, 0103)

`inflate_stored()` called `fill_bitbuffer(..., 8)` once per byte — a call, a bounds
test and a shift-or — to fetch a byte that was already sitting contiguously in
`bytebuffer[]`; `copy_block()` wrote the deflate side with `put_8bit` per byte.
Both are `memcpy` chunked now, with the bit buffer drained first for the bytes
already in its word.

| 15 MB | darwin | before | after |
| --- | ---: | ---: | ---: |
| `gunzip -c`, random (stored blocks) | 4.59 ms | 66.9 ms | **9.35 ms** |
| `gunzip -c`, 4 MB mixed | 2.87 ms | 18.7 ms | **8.11 ms** |
| `gzip -6 -c`, random | 268.8 ms | 538.8 ms | **503.7 ms** |
| `gunzip -c`, 4 MB text | 3.54 ms | 17.7 ms | **7.39 ms** |

Decompression is byte-identical across `-1/-2/-6/-9`, random, zeros and mixed
data, plus zip/unzip, zcat and `gunzip -t`. Compressed output is byte-identical
too. The gzip-side gain is small because for incompressible input the cost sits
in the match search and window fill, not in the copy — `gzip -1`, `-6` and `-9`
all cost the same there, which is the measurement that says so.

### Darwin gets unlocked stdio back (patch 0100)

`platform.h` undefines `HAVE_UNLOCKED_STDIO` for `__APPLE__`, so every `getc`,
`putc`, `fgetc` and `fputc` in the toolkit took a pthread mutex per byte — about
25 ns each on Apple silicon. Darwin does declare `getc_unlocked`,
`putc_unlocked`, `getchar_unlocked` and `putchar_unlocked` (POSIX.1-2001,
no feature macro needed) and busybox is one thread per process, so the macros
are safe here; `HAVE_UNLOCKED_LINE_OPS` stays off because `fgets_unlocked` and
`fputs_unlocked` are glibc extensions Darwin's libc does not declare.

| | before | after | darwin |
| --- | ---: | ---: | ---: |
| `sed -n 1p`, one 4 MB line | 117.4 ms | **41.4 ms** | 28.2 ms |
| `sed s///g`, one 4 MB line | 78.4 ms | **26.2 ms** | 22.3 ms |

This is the byte-at-a-time family, not one applet: the shared line reader behind
53 files (`xmalloc_fgetline`), `sed`'s line walk, `xxd`, `od`, `expand`, `fold`,
`reformime`, `patch`.

### `wc` counts words in 256 KB blocks (patch 0099)

`-w`, `-m` and `-L` ran the reference `getc()` loop: three branches and two
counter updates per byte, 14.8 ms for a 100k-line file against native's 4.2.
`wc_count_block()` applies the reference rules to whole blocks — printable ASCII
above space starts a word, space and `\t\n\v\f\r` end one, every other byte is
transparent, `\t` advances to the next multiple of 8 — and carries `linepos` and
`in_word` across reads so a word or line split by a block boundary is counted
once, in `wc_count_finish()` at real EOF.

| 100k lines | darwin | before | after |
| --- | ---: | ---: | ---: |
| `wc` | 4.2 ms | 14.8 ms | **5.8 ms** |
| `wc -w` | 9.1 ms | 25.1 ms | **12.5 ms** |

Identical output on 16 inputs (empty, one byte, tabs, CRLF, `\v\f\r`, NUL and
control bytes, high bytes, UTF-8, 700 KB single line, a word straddling the
256 KB boundary at 262 143 and 262 144) across 11 flag combinations, plus stdin
and multi-file totals.

### CRC32 uses the ARMv8 instructions (patch 0101)

`crc32_block_endian0()` was one serially-dependent table lookup per byte; the
ARMv8 CRC32 instruction does the same reflected polynomial eight bytes at a time.
It is used only when the caller's table is the IEEE reflected one (`table[1] ==
0x77073096`), so a custom polynomial still takes the table path.

| 15 MB | darwin | before | after |
| --- | ---: | ---: | ---: |
| `gzip -6 -c`, zeros | 36.9 ms | 65.1 ms | **27.5 ms** |
| `gzip -6 -c`, random | 268.7 ms | 571.6 ms | **535.4 ms** |
| `gunzip -c`, random | 6.8 ms | 102.0 ms | **68.7 ms** |
| `gunzip -c`, zeros | 6.6 ms | 79.1 ms | **41.2 ms** |

Compressed streams are byte-identical to the previous build (`gzip -6` of random
and of zeros), the `crc32` applet prints the same value, and zip/unzip round-trip
through it.

### `cmp` skips the identical prefix a block at a time (patch 0098)

`cmp` compared two streams with a `getc()` pair, a `max_count` test and a newline
test per byte, so comparing two 15 MB files cost 468 ms where the system `cmp`
needed 26. A 64 KB block loop now skips the identical prefix: nothing in the
byte loop can fire while both streams agree, and the first unequal block is
handed to that loop through two pend buffers, so every offset, line number and
EOF decision is still made by the original code.

| 15 MB | darwin | before | after |
| --- | ---: | ---: | ---: |
| `cmp -s`, identical | 29.4 ms | 476.5 ms | **8.58 ms** |
| `cmp`, identical | 22.2 ms | 468.7 ms | **8.72 ms** |
| `cmp -s`, differs at 14 MB | 24.8 ms | 436.9 ms | **7.95 ms** |

Identical output and exit status on 25 shapes: equal and unequal files, `-s`,
`-l` (which keeps the bytewise path), `-n` including a limit on a block boundary,
`-i` skip, empty files, one empty side, a 1-byte difference, differences at
65 535 / 65 536 / 131 071 (the block edges), a shorter prefix, stdin against a
file, and stdin on both sides.

### `gzip -l` lists sizes without decompressing (patch 0114)

The uncompressed size of a gzip stream is the ISIZE field of its trailer — the last
four bytes — so listing it is a seek and an 8-byte read, not a decompression. `gzip -l`
and `gunzip -l` print the gzip-style table: compressed size, uncompressed size, ratio
and the name with `.gz`/`.tgz` stripped, plus a totals row for several files.

```
$ gunzip -l a.gz b.gz
         compressed        uncompressed  ratio uncompressed_name
                 32                  12 -166.7% a
           14950358            14941220  -0.1% b
           14950390            14941232  -0.1% (totals)
```

A multi-member file reports its last member, which is what gzip itself does; the usage
text says so rather than leaving it to be discovered. Stdin is rejected with a clear
message because the trailer cannot be seeked to.

Listed sizes are asserted against the real decompressed length in
`tests/cov-archival-coreutils.sh` (8 new checks: sizes, header, name stripping, totals,
multi-member caveat, missing file).

### gzip stops searching inside incompressible runs (patch 0108)

For data that does not compress, deflate still pushed every position through the hash
insert and the match search: 15 MB of random input cost 509.7 ms where the system gzip
needed 272.8. `flush_block` already decides stored-beats-compressed, so when it stores a
block and a 4 KB probe of what follows is uniform (≥250 distinct byte values and ≥1500
of 2048 four-gram buckets), the next 32 KB are tallied as plain literals with no hash
insert and no `longest_match`. A file that compresses never takes the path, because the
flag only becomes true after a stored block.

| | darwin | before | after |
| --- | ---: | ---: | ---: |
| `gzip -6` 15 MB random | 272.8 ms | 509.7 ms | **146.1 ms** |
| `gzip -6` 4 MB random | 75.1 ms | 139.1 ms | **40.5 ms** |
| `gzip -1` 4 MB random | 73.1 ms | 151.5 ms | **41.3 ms** |
| `gzip -6` text / JSON / photo / PCM | 21.8 / 40.3 / 22.3 / 180.8 | unchanged | unchanged |

Text, JSON, zeros, PCM audio and photo-like data produce **byte-identical compressed
output** to the previous build (15 of 24 corpus/level combinations; the 9 that differ are
random and mixed, where the path engages). Of those, only the 15 MB random case changes
size at all: **+5 bytes out of 15,009,173 (+0.000%)**. All 24 decode back to their source.

Three earlier attempts at doing this by jumping the window to `memcpy` stored blocks
faulted — a stored block needs its 3-bit type header before `copy_block`, `INSERT_STRING`
reads `window[strstart+2]` past the 64 KB end after a jump, and `fill_window_if_needed()`
skips the slide when lookahead is still ≥ `MIN_LOOKAHEAD`. Tallying literals one at a
time touches none of that state, which is why it is safe.

### `xxd` formats directly instead of through `hexdump`'s printer (patch 0106)

`xxd` built a format string and handed every field to `bb_dump`'s generic printer,
which parses a format spec and calls `printf` per byte. The plain layout is fully
determined by its width rules, so it is now formatted in one buffer: `%08x: `, hex
pairs with a separator every `group` bytes, padding to the fixed hex width, two
spaces, then one character per byte. `-a`, `-i`, `-p`, `-r`, `-o` and `-s` keep the
generic engine because they change the layout.

| | darwin | before | after |
| --- | ---: | ---: | ---: |
| `xxd` 100k lines | 125.6 ms | 180.0 ms | **116.7 ms** |
| `xxd` 1 MB binary | 57.8 ms | 82.5 ms | **54.9 ms** |

Byte-identical output against the previous build across 9 fixtures (empty, 1, 6,
16, 17, 33 bytes, a 256 KB random file, 100k lines, NUL/0x7f/0x80/0xff bytes) × 16
flag sets including `-c 0/1/8/32`, `-g 1/3/4/16`, `-u`, `-l 0/7/16/100/whole`, plus
stdin and pipe forms, and the `-i`/`-p`/`-s` paths unchanged.

### the universal release can now be the lazy build (mklipo.sh)

`mklipo.sh` lipo'd the two binaries and nothing else, so a `TS_LAZY=1` pair could not be
released as a unit: the grammars live in `lib/libbb_grammars.dylib`, and a universal
binary needs a universal dylib. It now lipo's and signs that dylib too, refuses to
finish on a bad signature instead of `|| true`-ing past it, and warns when only one
slice has a dylib (the state where grammars silently vanish on the other arch).

That unblocks a 10x smaller image, which is the whole launch cost:

| | before (non-lazy universal) | after (lazy universal) |
| --- | ---: | ---: |
| image | 125,409,232 B | **13,488,880 B** + 112,182,272 B dylib |
| `busybox true` p50 | 4.693 ms | **3.830 ms** |
| `wc -l` 100k | 4.942 ms | **3.957 ms** |
| `sh -c` with 6 applets | 38.365 ms | **32.670 ms** |

Install layout: `bin/busybox` plus `lib/libbb_grammars.dylib` in the same prefix (the
binary dlopens `../lib/libbb_grammars.dylib`, or `BB_GRAMMARS` to override). Verified
with `git-parity` 61/0 and `coreutils-parity` 88/0 on the installed pair.

### `git push` works, including through `gh auth setup-git` (patches 0104, 0105)

The managed `git` applet could not push, which is why sessions were told to fall back
to the system git. Three separate causes, all fixed:

- **Credential lookup was unscoped.** `cred_cb` read only `credential.helper`, but
  `gh auth setup-git` writes `credential.https://github.com.helper`, which git looks
  up first. With no unscoped key the callback returned `GIT_PASSTHROUGH` and libgit2
  reported `remote authentication required but no callback set` — the message means
  "no credentials found", not "no callback installed". Helpers are now resolved the
  way git does it (`credential.<url>.helper`, then `credential.<scheme://host>.helper`,
  then `credential.helper`), each as a multivar whose values are tried in order.
- **`--dry-run` never connected.** It printed `(dry-run) <refspec>` and returned, so
  it could not report an auth failure and took 2 ms against a network remote. It now
  connects with the same callbacks (authenticating for real), lists the remote heads
  and reports `[new branch]` / `[would update]`, then disconnects without writing.
- **Refspecs had to be spelled out in full.** `push origin HEAD:refs/heads/master`
  worked; `push origin main`, `push origin HEAD` and `push origin HEAD:master` did
  not. Source and destination are now resolved like git: `HEAD` means the current
  branch, a short name is tried as a branch then a tag, a short destination lands in
  the source's namespace, and a remote argument may be a URL or a path (anonymous
  remote) as well as a configured name.

`git config --replace-all` and `--add` (patch 0104) are what `gh auth setup-git`
needs; it now runs to completion against the applet.

| check | before | after |
| --- | --- | --- |
| `git push --dry-run origin HEAD:x` (GitHub) | 2 ms, no network | 727 ms, authenticated, `[new branch]` |
| same, bad token | silently "succeeds" | `rc=1`, `remote authentication required` |
| `gh auth setup-git` | `'--replace-all' is not supported` | writes both helper entries |
| `push origin main` / `HEAD` / `HEAD:master` | `src refspec … does not match any existing object` | lands |
| `push <path-or-url> <refspec>` | `not a valid remote name` | lands |
| `push origin --delete <ref>` | — | removes the remote ref |

Exit codes are 0 / 1 as scripts expect, `git-parity` stays 61 passed, and
`git-cross-platform` output is byte-identical to the previous build.

### `base64 -d` decodes in bulk (patch 0097)

The decoder read 80 characters with `fgetc()` and then ran a branchy per-character
`decode_base64()` for every 76-character line, so a 3 MB payload took 84 ms.
`read_base64()` now has a bulk path for plain base64 — a 256-byte value table,
`fread()` of 64 KB, three bytes per four characters, with the accumulator carried
across block boundaries — and keeps the line-oriented loop for `uudecode`, `base32`
and the uu-style terminator, which is exactly what that loop implements.

| 3 MB decode | p50 |
| --- | ---: |
| `/usr/bin/openssl base64 -d` | 40.2 ms |
| before | 84.4 ms |
| after | **7.08 ms** |

Byte-identical to the previous decoder across every input length 1-40, the 49 152 /
65 536 / 131 072 block boundaries, CRLF, a missing trailing newline, blank lines
inside the data, and stdin from a pipe; `base32 -d`, `uudecode` and
`openssl enc -base64 -d` still produce their old output. Data after the padding now
fails with the same `truncated input` message and exit status as before, but the
garbage bytes the old decoder used to emit are no longer written.

### `ash` spawns the common command instead of forking (patch 0092)

Darwin implements `vfork()` as `fork()`, so every command in a script copied the
shell's page tables: 5.1 ms per command against 3.25 ms for a `posix_spawn`.
`evalcommand` now tries `posix_spawnp` first for the shape that needs no
child-side work — no redirections, no per-command assignments, no job control —
and **falls through to the existing `vforkexec` on any spawn error**, so the
fallback is byte-for-byte what the shell did before this patch.

| workload (darwin-arm64, floor-normalised) | before | after |
| --- | ---: | ---: |
| `sh -c` with 6 applets, no redirects | 39.7 ms | **32.8 ms** (−17%, −23% in 2 of 3 rounds) |
| `sh -c` with 6 applets, redirects (fallback) | 35.3 ms | 34.4 ms (unchanged) |
| `sh -c 'busybox true'` (already EV_EXIT) | 5.51 ms | 5.48 ms |

Signals are handled the way `forkchild` does them, with no child code:
`POSIX_SPAWN_SETSIGDEF` for SIGQUIT (and INT/TERM when interactive, which an
interactive shell ignores) and `POSIX_SPAWN_SETSIGMASK` to undo the
`sigblockall()` around the fork. `SHLVL` needs nothing: it lives in the
environment and the child bumps it at startup.

Verified identical to the previous shell on 20 shapes (exit 126/127, assignments,
redirections, background + `wait`, pipelines, subshells, `&&`/`||`, `SHLVL`
nesting, nested busybox `sh`, traps, `$( )`, loops, `exec`, PATH lookup, stdin
redirect, SIGQUIT survival): 0 differences. Suites on the patched binary:
`adversarial` 1599/0, `test.sh` 201/0, `cov-shell-lineedit` 81/0, `reaper` 50/0,
`timeout-resilience` 50/0, `wrapper-signals` 21/0, `cov-shell-builtins` 9/0.

### `head -c` is a bounded block copy (patch 0091)

`head -c N` was a `getc()`/`putchar()` pair per byte. It now copies in 64 KB
blocks, which is what native `head` costs. `-n` keeps the line loop, because it
has to stop *after* a newline.

| workload | before | after | native |
| --- | ---: | ---: | ---: |
| `head -c 1M` of a 15 MB file | 41.8 ms | **9.15 ms** | 6.22 ms |
| `head -c 8M` of a 15 MB file | 329.6 ms | **39.8 ms** | 31.7 ms |
| `head -n 500` (line mode, unchanged) | 9.42 ms | 8.99 ms | 5.09 ms |

Verified byte-identical to the previous busybox for `-c 0/100/full`, `-n 0/5`,
`-q -n 3`, `-v -n 2` on three fixtures, plus `-c` on a file without a trailing
newline and on stdin; `coreutils-parity` 88/0, `test.sh` 201/0, `cov-sweep`
18/0, `cov-applet-sweep` 797 probes 0 crashes.

### `run` writes its in-flight meta without a rename (patch 0088)

`run`'s own cost is ~3 ms per call and a clock trace shows it is filesystem
metadata: 1 `mkdir` + 6 artifact creates + two `write_meta` calls (each
create-tmp + write + close + rename) + 2 pipes + `posix_spawn`. The in-flight
`state=running` write cannot race a reader, so it now creates `meta` directly and
only the final `state=done` write keeps create-tmp + `rename()`.

| workload | before | after |
| --- | ---: | ---: |
| `run -t --max-bytes 48000 -- /bin/echo hi` | 6.67 ms | **5.77 ms** |
| `run --quiet -- true` | 7.13 ms | 6.90 ms (p95 9.34 → 7.92) |

`cov-run-log-job` 106/0, `timeline-query` 55/0, `reaper` 50/0, `agent-ops`
1299/0, `streams` 37/0. The residue (one file per stream) is a store-format
decision, not a code one; see
`docs/instructions/run-per-call-cost-is-metadata-operations-not-code.md`.

### base64: 61 KB blocks, memcpy wrapping (patch 0089)

`base64`/`base32` read 480 bytes at a time and wrapped output with one
`printf("%.*s")` per line. The read buffer is now 61 KB (a multiple of 3 and 5,
so base32 and base64 both align) and the wrap is a `memcpy` into a 96 KB output
buffer with one `fwrite` per block. Output is byte-identical to `/usr/bin/base64`
at every width (`-w 0/1/4/76/100/1000000`, plus `-d`), and a 15 MB
encode/decode round-trip is exact.

| workload | before | after | native |
| --- | ---: | ---: | ---: |
| `base64 -w 0` 15 MB | 65.2 ms | **55.7 ms** | 1.72 ms |
| `base64` 15 MB (wrap 76) | 683 ms | 613 ms | 1.82 ms |

The remaining gap is the encoder itself (a 3-byte/4-store scalar loop, ~280 MB/s
against native's ~8 GB/s) and the wrap path's per-line cost, which needs a
symbolicated profile to attribute; both are recorded as the next step rather than
guessed at.

### `wc` counts blocks instead of bytes (patch 0087)

`wc -l`, `wc -c` and `wc -lc` were upstream's `getc()`-per-byte loop; when only
bytes and/or lines are asked for, `wc` now reads 256 KB blocks and counts them,
using `bb_count_nl_simd` (`libbb/simd_search.c`) for the newlines. Any mode that
needs words, chars or max line length (`-w`, `-m`, `-L`, and combinations with
them) keeps the reference loop untouched.

| workload | before | after | native `/usr/bin/wc` |
| --- | ---: | ---: | ---: |
| `wc -c` 15 MB | 182.8 ms | **5.40 ms** | 2.46 ms |
| `wc -lc` 100k lines | 11.1 ms | **4.12 ms** | 2.36 ms |
| `wc -l` 100k lines | 11.3 ms | **4.08 ms** | 2.33 ms |
| `wc -c` 589 KB | 11.1 ms | **3.87 ms** | 1.71 ms |
| `wc` (lines+words+bytes) | 10.9 ms | 11.7 ms | 2.54 ms |

Correct on no trailing newline, empty files, NUL bytes, CRLF, pipes, stdin,
`-` and multi-file totals (byte-identical counts to `/usr/bin/wc`).
`tests/coreutils-parity.sh` 88/0, `test.sh` 201/0, `tests/cov-sweep.sh` 18/0.

### optional lazy tree-sitter grammars (patch 0086, `TS_LAZY=1`)

The 0.10.0 default image is 62 MB because 53 grammar tables live in
`__TEXT,__const`, and that size is paid by *every* launch, not just the
code-intelligence applets. Measured on darwin-arm64 with `build/bench-driver`
(150 runs, floor `/usr/bin/true`):

| build | image | `busybox true` p50 | grammar work reachable? |
| --- | ---: | ---: | --- |
| `TS_LAZY=0` (default, 0.10.0) | 62.8 MB | 4.36 ms | linked in |
| `TS_LAZY=1` | **6.4 MB** | **3.61 ms (-17%)** | `dlopen()`ed on first use |

Two experiments pinned the cause: 45 MB of *inert* const costs +0.35 ms per
launch, and the same 45 MB as grammar tables costs +0.62 ms (the extra is dyld
fixups on pointer-bearing tables). busybox's own init is 24 us, and dyld+libSystem
is 0.40 ms, so image size is the lever.

- `vendor/build-vendor.sh`: with `TS_LAZY=1`, the grammar objects link into
  `libbb_grammars.{dylib,so}` instead of the static archive.
- `src/libbb/ts_langs.c` (patch 0086): under `-DBB_TS_LAZY` the registry rows
  carry no function pointer and lookups return a resolved copy whose `fn` comes
  from `dlsym("tree_sitter_<name>")`; the search path is `$BB_GRAMMARS`, beside
  the binary, then `../lib`. A missing library degrades to "unsupported
  language" instead of crashing.
- `build.sh`: passes the flag through and installs the library as
  `dist/<target>/lib/libbb_grammars.{dylib,so}`.

Verified: `ast def`, `outline`, `ast langs` (53), `index` and the lua binding
behave identically to the linked build; `tests/tier-abc-next.sh` 65/0,
`tests/cov-code-ast-index.sh` 125/0, `tests/tier4-embedded.sh` 42/0,
`tests/agent-ops.sh` 1299/0, `test.sh` 201/0 against the 6.4 MB binary. The
default build is unchanged.


## 0.10.0 (2026-12-09) — One-binary LLM toolbelt, native `git`, unified TLS 1.3, 53 grammars & security hardening (patches 0059–0085)

Major expansion from **459/310** to **477 Linux / 329 Darwin applets** (**84 `--caps` features**,
10 statically linked GPLv2-compatible C libraries) while preserving the single-dylib
Darwin invariant (`/usr/lib/libSystem.B.dylib` only) and `0 NEEDED` static musl Linux ELF.

### Highlights (patches 0069–0085)

- **One-binary LLM dev toolbelt (`0069`–`0073`, `0077`, `0079`–`0080`):** native `jq`
  (vendored `jqlang/jq` 1.7.1 + `bb.jq` Lua bindings), `yq`, `ninja` (vendored
  `samurai` 1.2), `bat`, `sd`, `fzf`, `scc`, `gron`, `difft`, `ast-grep`, `just`, `mlr`,
  `curl`, and `duckdb` (SQLite-backed CLI shim), plus `rg --passthru` and braced replace.
- **53 tree-sitter language grammars (`0074`, `0076`):** unified symbol registry shared
  across `ast`, `index`, `bat`, `difft`, `ast-grep`, `outline`, and `codestat`.
- **Native `git` applet (`0075`):** vendored `libgit2` 1.9.7 + `bb.git` Lua bindings
  supporting local/remote workflows, HTTPS/HTTP/SSH (`GIT_SSH_EXEC`), real Git hooks,
  GPG/SSH commit & tag signing, credential helpers (`.netrc`/`~/.git-credentials`),
  `rebase`, `worktree`, `submodule`, `reflog`, `shortlog`, `for-each-ref`, `format-patch`,
  and plumbing (`tests/git-parity.sh` 61/61 on Darwin & Linux; 0 cross-platform deltas
  in `tests/git-cross-platform.sh`).
- **`ash` bashisms (`0078`):** `[[ =~ ]]` regex matching with `BASH_REMATCH`, indexed
  arrays, and `mapfile`/`readarray`.
- **Unified verified Mbed TLS 3.6.3 LTS (`0081`):** `libbb/bb_tls.c` powers `http`,
  `curl`, `wget`, `ssl_client`, `ssl_server`, `nc --ssl`, `waitfor`, `cert`, and `git`
  with TLS 1.2 + 1.3, X.509/SAN hostname verification, mTLS, and system CA bundle
  discovery (`WITH_EMBEDDED_CA=0` default). Retires legacy unverified `networking/tls*.c`
  (`CONFIG_TLS=n`, `CONFIG_FEATURE_WGET_OPENSSL=n`) and enables `ssl_client`/`ssl_server`
  on both Darwin and Linux (`tests/tls-100-parity.sh` 27/27 on both platforms).
- **Security & gotcha hardening (`0082`–`0084`):**
  - Hardened `patchapply`, `run`, `job`, `bat`, `git`, and `rg` (`tests/security-adversarial.sh`).
  - Compiled out `nc -e PROG` (`CONFIG_NC_EXEC=n`) and implemented `dpkg -x`.
  - macOS live System Root Certificates via lazy `dlopen` of `Security.framework`
    (`SecTrustCopyAnchorCertificates`, still 1 linked dylib `/usr/lib/libSystem.B.dylib`),
    fixing sites chaining to modern roots such as SSL.com TLS ECC Root CA 2022.
  - Distinct TLS error reporting: `http` emits `TLS_CERT_ERROR`/`TLS_ERROR` (no longer
    `NOT_FOUND`), `curl` exits `60`/`35`, `wget` documents `--ca-certificate`/`--no-check-certificate`
    with `--ca-bundle`/`--cacert` aliases and single-prefixed errors, `ssl_client` gains
    `-w SEC` idle/handshake timeout (default 30s).
  - `tar`/`libarchive` refuses extracting through pre-existing symlinks (parent check +
    `O_NOFOLLOW` + dir-over-symlink refusal), replaces empty directories via `rmdir()`
    for idempotent symlink re-extraction, and reports `ENOTEMPTY` instead of `EPERM` on
    non-empty directories (`tests/gotchas-tls-tar.sh` 27/27 on Darwin & Linux).

### `rg` and `fd` applets (patches 0065–0068)

`busybox rg` and `busybox fd` ship as opt-in applets (`CONFIG_RG`, `CONFIG_FD`,
on by default in `build.sh` via `WITH_RG_FD=1`, off with `WITH_RG_FD=0`), so an
agent container can stop downloading `BurntSushi/ripgrep` and `sharkdp/fd`.

- **`rg`** speaks ripgrep's `--json` NDJSON protocol (`begin`/`match`/`context`/
  `end`/`summary`, the same field names, the same `{"text":...}` / `{"bytes":
  "<base64>"}` encoding, `binary_offset`, submatches per match) and the flag
  surface `pi`'s built-in `grep` tool and LLM one-liners use: `-F -i -s -S -w -x
  -v -e -f -P -U --multiline-dotall -n -N --column -b -H -I -l
  --files-without-match -c --count-matches -o -r -q --files --heading
  --color=never|auto|always -0 --max-columns(-preview) --stats --vimgrep -A -B
  -C -m -g --iglob -t -T --type-add --type-list --hidden -u/-uu/-uuu
  --no-ignore* --ignore-file -L -d --max-filesize -a --binary
  --one-file-system --sort(path|modified) --sortr -j -z`.
- **`fd`** covers `-H -I -u/-uu/-uuu --no-require-git -i -s -g -F --exact --and
  -p -a -0 -l -t -e -E -S --changed-within/--changed-before -d --min-depth
  --exact-depth -L --prune --one-file-system --strip-cwd-prefix -C
  --search-path --ignore-file -q -j --max-results -1 -x/-X` with the `{}`,
  `{/}`, `{//}`, `{.}`, `{/.}` placeholders, and prints directories with a
  trailing `/` in fd's sorted order.
- **Shared engines.** `libbb/fastwalk.c` walks with one `readdir` pass per
  directory and consults the ignore stack *before* opening a directory, so an
  ignored subtree costs no descendant syscalls; `libbb/gitignore.c` gained an
  absolute-path v2 stack (user-level rules, the ancestor chain floored at the
  repository root, per-directory `.gitignore`/`.ignore`/`.rgignore`, a fresh
  scope for a nested `.git`); `libbb/filetypes.c` is a 45-language type table.
- **Engine choice.** Regex work goes through the vendored PCRE2 in UTF mode
  (`.` consumes a character, `[[:alpha:]]` stays ASCII, invalid UTF-8 is
  tolerated) with a required-literal prefilter and a pure-literal fast path;
  `POSIX regcomp` remains the fallback when the vendored PCRE2 is absent.

Gates, all green on darwin-arm64 (darwin-amd64 passes the same suite under
Rosetta; both Linux/musl builds compile and pass a smoke suite in
`debian:bookworm-slim`):

| gate | result |
|---|---|
| `tests/rg-fd-parity.sh` | **230 / 230** cases byte-identical to upstream `rg` 16.0.0 / `fd` 10.5.2 (stdout, stderr, exit code), on darwin-arm64 and darwin-amd64 |
| `scripts/bench-rg-fd.sh` | every case within 2.0–2.5x of the upstream p50: 9 MB literal 10.7 vs 6.0 ms, `-i` 10.9 vs 6.6 ms, anchored regex **9.3 vs 10.1 ms**, 3,000-file walk **5.3 vs 10.6 ms**, `fd` walk **5.6 vs 6.4 ms** |
| `grep`/`search` regressions | `tests/grep-simd-parity.sh` 56/56, `tests/llm-support.sh` 79/79, `tests/new-applets.sh` 81/81, `tests/plugin-reports.sh` 28/28 |

Known, deliberate differences: `--type-list` ships ~45 languages with this
project's glob spellings (ripgrep has ~180); walking and scanning are single
threaded so output order is deterministic (`rg -j1` order, fd's sorted order);
`fd -l` prints its own `ls -l`-style columns instead of calling a host `ls`;
`-j/--threads` is accepted as a hint; `.gitignore` is honoured only inside a git
repository (as upstream does), `--pre`, `--encoding` and `RIPGREP_CONFIG_PATH` are
rejected rather than emulated.

### Fast grep/search (patches 0059–0064)

`grep` and `search` now scan in 256 KB blocks with a SIMD substring engine
instead of one `getline()` + `regexec()` per line, recurse with a pthread
work-stealing walk, and verify regex candidates with a linear-time automaton
before falling back to `regexec()`. Every fast path is gated on a strict
eligibility predicate and falls back to the untouched reference loop; output is
byte-identical (proved by `tests/grep-simd-parity.sh`, which diffs the fast and
forced-slow paths across 56 flag/pattern cases, and by
`tests/search-parallel.sh` for the walk).

Measured on a 25 MB / 400k-line corpus, `build/bench-driver`, darwin-arm64
(`./scripts/bench-grep.sh`):

| workload | rg | grep (fast) | grep (reference loop) | vs reference |
| --- | ---: | ---: | ---: | ---: |
| literal, 400k matching lines | 24.9 ms | **17.9 ms** | 1353 ms | 75.6x |
| literal `-i` | 33.2 ms | **18.9 ms** | 1384 ms | 73.3x |
| `-n` line numbers | 39.5 ms | **21.1 ms** | 1324 ms | 62.6x |
| two literals (`-e -e`) | 25.1 ms | **16.2 ms** | 1232 ms | 75.9x |
| literal `-c` | **12.5 ms** | 13.8 ms | 386 ms | 27.9x |
| literal `-q`, no match | **6.6 ms** | 12.0 ms | 496 ms | 41.4x |
| literal, nothing matches | **5.9 ms** | 21.3 ms | 367 ms | 17.2x |
| regex with a literal anchor | **27.8 ms** | 75.3 ms | 1296 ms | 17.2x |
| recursive over `src/` (3k files) | **11.2 ms** | 52.1 ms | 482 ms | 9.3x |

- `0060-simd-search-lib`: `libbb/simd_search.c` — NEON / AVX2 / SSE2 / software
  rare-byte-pair `memmem`, ASCII case-insensitive search, an 8-bucket Teddy for
  2–8 literals, Aho-Corasick above that, a SIMD newline counter, and a
  conservative required-literal extractor for BRE/ERE.
- `0061-grep-block-fastpath`: the block scanner in `grep.c`, pure-literal
  promotion, `-q`/`-l`/`-L`/`-c`/`-m` short-circuits, per-worker 4 MB staging
  buffers written with one `full_write()` per file.
- `0062-grep-search-parallel-walk`: `libbb/parwalk.c` (work-stealing
  `openat()`/`d_type` walk with relative paths for `.gitignore`) plus
  deterministic sorted output for `search`.
- `0063-regex-lazy-dfa`: `libbb/re_ldfa.c`, a bounded lazy-DFA verifier for the
  POSIX ERE/BRE subset — linear time per line, so `grep -E '(a*)*b'` cannot be
  made to backtrack. Unsupported constructs and an exhausted state cache both
  return "cannot decide", which falls back to `regexec()`.

- `0064-lua-bb-grep-bindings`: `bb.grep(haystack, needle [, icase])`,
  `bb.grep_file(path, needle [, opts])` and `bb.search(dir, needle [, opts])` on
  the same SIMD engine, so a Lua script (or `lua --server` coprocess) searches
  without spawning `grep`. `tests/bb-grep-lua.sh`: 25 checks.

`search -P` now runs on PCRE2's JIT: `fetch-vendor.sh` copies `deps/sljit` out of
the pcre2-10.45 tarball and enables `SUPPORT_JIT` plus
`SLJIT_PROT_EXECUTABLE_ALLOCATOR` in `config.h`, and patches sljit's one
glibc-only call (`secure_getenv` -> `getenv`) because Darwin has no such symbol
while the MAP_JIT allocator is the only executable-memory path on Apple Silicon.
Both flags have to be in `config.h`, not on a command line: a `-DSUPPORT_JIT`
alone leaves the header and the objects disagreeing and crashes on the first
match. `search -P` over 400k lines: 4.11 ms with the JIT, 5.06 ms without.

## 0.9.0 — 2026-12-09

Fourteen patches (`0045`–`0058`) and a large change to how this project is built,
optimized, and measured. Nothing in the applet *set* grew (except `killall5`
disabled on Darwin); what changed is that the binaries are built for latency
rather than flash size, the hot shell/`run`/`job`/`sed`/`sha256`/`lua` paths
were systematically accelerated, latent crashes are gone, and the tree carries a
coverage gate, latency harnesses, and refreshed documentation.

- **`check` reads stdin through the fd, not `/dev/stdin` (patch `0045`).**
  - `-L`/case-table input used `xmalloc_open_read_close("/dev/stdin")`, which
    fails with `EPERM` on macOS when stdin is a redirect. It now reads
    `STDIN_FILENO` directly, and frees its allocations on the `-L` path.
- **`sh` (`ash`) quoted heredocs no longer emit `0x81` before `{`, `,`, `}` (P0,
  patch `0046`).**
  - The bash-compat brace parser escaped `{`, `}`, `,` with `CTLESC` whenever
    `SQSYNTAX`/`DQSYNTAX` was active, including `<<'EOF'`. Because `NHERE`
    bypasses expansion the raw byte landed in output files. Gated on
    `eofmark == NULL`.
- **`run`, `replace`, `job`, `peek`, `ast`, `procinfo`, `log` — the 0.8.2 fix
  batch (patches `0046`–`0048`).**
  - `run -r/--prune` reports `pruned=N keep=K` only when there is something to
    report, and emits NDJSON/`-q` output without polluting it; `-J` gains a
    structured prune event.
  - `run -t` framing fixed, `--stamp us|ns|ms|compact` and `--compact-header`
    added, and `idle_cpu_resets` / `child_exit_ms` now appear in text headers,
    `meta` and JSONL exit events.
  - `job`: incremental `--from-byte`/`--from-stderr-byte` scanning instead of
    full-file re-reads, `"exit_code":null` while running, `wait_reason`, early
    crash (`rc=1`) vs wait timeout (`rc=3`), repeatable `--wait-for`,
    `--wait-regex`, `-s` on `start`, live PGID `cpu_ms`, `EEXIST`-safe starts.
  - `job`'s CPU accounting counts reaped children (`ri_child_*`), so a quiet
    parent spawning short-lived workers is no longer IDLE-killed.
  - `ast def` keeps original indentation, decorators and `export`/`const`,
    resolves `Class.method` / `Class::method`, and suggests close symbols on a
    miss; `peek` gains `-l A:+N`, repeatable `-l`, `-b`/`-A`, `-c B:A`;
    `replace` validates `-R` schemas, adds `--all`/`-x all`, `\1`–`\9` and
    `$1`–`$9` groups, multiline `first_diff_line` diagnostics and
    `--old-file`/`--new-file`; `procinfo --fds` resolves socket endpoints;
    `log --follow` watches both streams; `sed` accepts GNU `ADDR,~N` ranges and
    expands `~` in paths; `lua` keeps `bb.null` in arrays.
- **`killall5` and `envdir` no longer crash (patch `0049`).**
  - `killall5 -0` no longer sends `SIGSTOP`/`SIGCONT` while probing.
  - `envdir` used `strchr(buf, '\n')` where `buf` can contain NUL before the
    newline, returning `NULL` and dereferencing it; `chpst`/`envdir` now use
    `memchr(buf, '\n', size + 1)`. `killall5` is disabled on Darwin
    (`prune/darwin-off.txt`), where it is a SysVinit shutdown tool.
- **Startup is ~1.3 ms faster per command and the Darwin binary links libSystem
  alone (patch `0050`).**
  - `iostat` and `lsblk` were the only users of IOKit, which drags in
    CoreFoundation and its 381 dyld initializers. They now `dlopen()` both
    frameworks on first use (`libbb/darwin_lazy.c`); `CFSTR()` is gone (it emits
    `___CFConstantStringClassReference` and re-links CoreFoundation) and the
    IOKit property keys are built from their SDK literals. `nslookup` uses its
    in-tree resolver instead of Apple's `res_9_*`, dropping `-lresolv`.
  - Result: **1 dylib and 5 dyld initializers**, from 4 and 386.
  - `run` reaps with `kqueue EVFILT_PROC/NOTE_EXIT` instead of a 10 ms
    `wait4` poll (XNU tears a dead process down asynchronously), and its
    watchdog reaper is forked only after a 5 ms grace
    (`BUSYBOX_REAPER_DELAY_MS` overrides), with the pump's poll timeout clamped
    so a silent guest cannot delay it. `run --compact-header -- /usr/bin/true`:
    **21.8 ms → 11.5 ms p50**.
- **Built for latency, not size (patches `0051`, `0054`).**
  - `src/Makefile.flags` skips `-Oz`, `-finline-limit=0`, `-fno-builtin-strlen`,
    `-fno-builtin-printf`, `-fno-guess-branch-probability` and `-falign-*=1`
    when `LATENCY_MODE` is set, which `build.sh` does for every non-coverage
    build (macOS via `CC`, Linux via `LATENCY_BUILD=1`). Linux gains `-O2` and
    `-Wl,--gc-sections`; `LINUX_CPU=apple-m1` tunes a dedicated VM build.
  - Vendor libraries (Lua, SQLite, zstd, PCRE2, libyaml, tree-sitter) build at
    `-O3`, with tree-sitter's generated parser tables pinned to `-O1`; SQLite
    loses the progress callback and gains a 16 MB page cache.
  - Linux binaries drop **231 KB** of `.eh_frame`/`.eh_frame_hdr` that nothing
    in a static musl binary unwinds.
  - `COVERAGE=1` is unaffected: it stays `-O0 -g` with no codegen flags.
- **`spawn()` uses `posix_spawnp()` on Darwin (patch `0052`).** `vfork()` is
  deprecated there and `fork()` copies a 15 MB process; this is the one call
  site behind `xargs`, `find -exec`, `tar`, `watch` and `timeout`.
- **VirtioFS / Docker guest work (patch `0053`).**
  - New `bb_is_fuse_path()` (one `statfs`, `FUSE_SUPER_MAGIC`/`V9FS_MAGIC`,
    parent-directory fallback) so callers can state the policy once.
  - `search`, `files`, `index`, `codestat` and `ast` use `d_type` before
    `lstat()` and pass the stat they already have down instead of taking a
    second one; read buffers go from 4 KB to 64 KB
    (`CONFIG_FEATURE_COPYBUF_KB=64`); `index build` keeps one tree-sitter parser
    per walk and skips open/read/SHA-256/parse entirely when a file's
    `(mtime, size)` is unchanged and safely older than "now".
  - SQLite avoids WAL and mmap on a bind mount, where `-wal`/`-shm` mean an
    mmap'd shared file and an `fdatasync` through the fuse daemon per commit:
    **`index build` cold with the database on VirtioFS: 51 → 25 ms**.
- **`ash` runs our own `APPLET_NOFORK` applets in-process (patch `0055`).**
  - When a command resolves to *this* binary — the `dist/` symlink farm on
    `PATH`, or an explicit `/path/to/busybox <applet>` — it runs without
    `fork()`/`execve()`. `CONFIG_FEATURE_SH_STANDALONE` stays off, so PATH
    precedence, `type`, `command -v` and `hash` are unchanged; the identity check
    is one cached `(st_dev, st_ino)` plus the stat `find_command()` already
    takes. `hush`'s NOFORK branch is guarded by `STANDALONE` so it can never
    shadow PATH.
  - **`sh` loop 20× `busybox true`: 106 ms → 6.6 ms p50 (~15×; 13.7× faster than macOS `/bin/sh`).**
- **`ash` `EV_EXIT` in-process self-exec & `sed -n 'A,Bp'` early exit (patch `0056`).**
  - Generalized self-exec resolution in `shell/ash.c` so any non-shell busybox
    applet (`sed`, `awk`, `grep`, `cat`, `tr`, …) runs in-process via
    `run_applet_no_and_exit()` when `EV_EXIT` is set (last command in `sh -c`
    or pipeline stage, no traps), preserving redirections, temp env vars,
    signals, and `PATH` precedence.
  - Fixed `GETOPT_RESET()` on Darwin (`include/libbb.h`) to
    `(optind = 1, optreset = 1)` so Apple BSD `getopt()` (used by `awk`) resets
    cleanly after in-process dispatch.
  - Added `compute_early_stop_line()` in `editors/sed.c` so `sed -n 'A,Bp'`
    (single non-stdin file, finite positive line ranges, no `!`/regex/branch/
    hold/next-line commands) stops reading immediately once `linenum >= early_stop`.
  - Measured vs 0.8.2 on Darwin: `sh -c 'bb sed -n 10,20p run.c'`
    **22.7 → 10.1 ms** (2.25×); `sh -c 'bb awk END{print NR} run.c'`
    **21.9 → 11.3 ms** (1.94×); `sed -n '10,20p'` on 100k lines
    **28.7 → 7.0 ms** (4.09×; 2.5× faster than macOS `/usr/bin/sed`).
- **Event-driven `job` waits (`kqueue`/`inotify`) & `run` fast paths (patch `0057`).**
  - `miscutils/job.c`: replaced 10–25 ms `usleep()` polling in
    `wait_for_ready_file()` and `wait_for_job()` with `kqueue` (`EVFILT_VNODE`)
    on Darwin and `inotify` on non-FUSE Linux filesystems, keeping `stdout`/
    `stderr` fds open across scans (**37.4 → 27.2 ms** p50, **66.7 → 32.0 ms** p95).
  - `coreutils/run.c`: Darwin `posix_spawn`/`posix_spawnp` fast path for
    non-PTY runs (with `O_CLOEXEC` on artifact/timeline/ctl fds so guest fd
    inheritance matches `fork()` exactly); inline `stream_scan` in `pump()` to
    eliminate post-run disk re-reads; 16 KB buffered live timeline writes
    (`tl_flush_live`: `run -t -- seq 1 5000` **145.0 → 23.0 ms** p50, **6.3×**,
    p95 **10.1×**); O(1) `<root>/.seq` run-id hint; `qsort()` in
    `prune_runs()`; and Linux `pidfd_open()` + `close_range()` in
    `reap_wait()` / `spawn_reaper()`.
- **ARMv8 hardware SHA-256 & persistent `lua --server` coprocess (patch `0058`).**
  - `libbb/hash_md5_sha.c`: added ARMv8 NEON SHA-256 hardware block function
    (`sha256_process_block64_arm64`), unconditionally enabled on `darwin-arm64`
    and runtime-gated via `HWCAP_SHA2` on `linux-arm64`. Hashing the ~15 MB
    binary drops **99.6 → 18.8 ms** (5.3×; **4.7× faster** than macOS
    `/usr/bin/shasum`).
  - `miscutils/lua_applet.c`: cached reusable `TSParser *` across
    `bb.treesitter_sexp()` calls, and added `busybox lua --server` persistent
    NDJSON stdio coprocess with per-request `_ENV` isolation, protected JSON
    result encoding, `print()` capture, and `fchdir()` `cwd` restore
    (**35.2 µs p50** per request, >28,000 req/s — ~200× faster than one-shot
    `lua` and ~980× faster than `python3`).
- **Coverage, benchmarks and docs (repo files, not patches).**
  - `scripts/coverage.sh` + `COVERAGE=1` build: LLVM source-based line coverage
    of `src/` with an `--fail-under` gate, 51 suites, upstream `src/testsuite`,
    `ash_test` and `hush_test` corpora, and a report of the top missed files.
  - `scripts/bench-darwin.sh` / `bench-driver.c` and
    `scripts/bench-docker-guest.sh`: `posix_spawn`-based launch timing with an
    OS-floor control row, and an interleaved A/B mode for two builds in one
    container.
  - `tests/`: 30+ new `cov-*` suites, `ash-nofork.sh`, `perf-0.9.0.sh` (49
    checks covering patches `0056`–`0058`), Docker/VirtioFS sweeps.
  - `docs/`: added `docs/CAPABILITIES-VS-STOCK.md` (head-to-head comparison vs
    stock BusyBox & macOS/Linux tools), `docs/APPLETS-AND-RECIPES.md`, rebuilt
    `docs/README.md` across all 170+ notes, and updated `README.md`,
    `BUSYBOX-CONTRACT.md`, `AGENT-FEATURES.md`, and `RELEASING.md` to 0.9.0.
- **Build fix: the x86_64 Darwin slices (repo file `vendor/build-vendor.sh`).**
  - `-mcpu=apple-m1` is gated on `-arch arm64`. It had been keyed off
    `-mmacosx-version-min`, which every Darwin target passes, so
    `darwin-amd64`, `darwin-amd64-pure` and `darwin-universal` failed in the
    vendor archive with clang's misleading
    `unsupported option '-mcpu=' for target 'arm64-apple-darwin'`.
  - Only `./build-all.sh` exercises those targets; `./build.sh darwin-arm64`
    never showed it.

## 0.8.2 — 2026-12-05

- **`run -r/--prune` protocol hygiene (P0, patch `0047`).**
  - Text-mode `pruned=N keep=K` is now printed only when `!json && !jsonl_on && !quiet && gone > 0`, stopping unconditional `pruned=0 keep=N` noise and fixing NDJSON (`-J`) and `--quiet` (`-q`) stdout corruption. Under `-J`, a structured `{"event":"prune","pruned":N,"keep":K}` event is emitted only when `N > 0`.
- **`job` incremental wait scanning, stderr offset, liveness & ergonomics (patch `0047`).**
  - Replaced full-file `file_contains()` re-reads with incremental offset-tracked scanning (`--from-byte` and new `--from-stderr-byte`) with overlap windows, applied to both `wait_for_job()` and `emit_job_status()`.
  - Reports `"exit_code":null` (JSON) / `exit_code=-` (text) while running (`status` and `list`), adds `"wait_reason":"matched"|"exited"|"timeout"`, and distinguishes early crash (`rc=1`) from wait timeout (`rc=3`).
  - Added repeatable `--wait-for STR` (OR semantics), `--wait-regex ERE`, `-s`/`--shell` on `job start`, live PGID `cpu_ms` (resolving `pgid` from `ready` while running), and `EEXIST`-safe `mkdir` claiming for concurrent starts.
- **`ast def` indentation, decorators, scope qualification & miss hints (patch `0047`).**
  - Expands start byte to start-of-line so extracted snippets keep original indentation and leading modifiers (`const`, `export`) and round-trip verbatim into `replace --old`; includes enclosing Python `decorated_definition`, JS/TS `export_statement`/`lexical_declaration`, and Rust `attribute_item`s.
  - Tracks enclosing scope for `Class.method` / `Class::method` queries, falls back to C++/Rust `::sym` suffix matching, and emits up to 5 closest symbol suggestions on stderr (and `"suggestions"` in JSON) when a symbol is not found.
- **`peek` relative spans, repeated `-l`, asymmetric context & `--help` (patch `0047`).**
  - Added `-l A:+N` relative spans (clamped to EOF), accumulated repeatable `-l`/`--lines` flags, added `-b`/`--before`, `-A`/`--after`, and `-c BEFORE:AFTER` (plus JSON batch `before`/`after`), and documented all long flags in `peek --help`.
- **`replace` schema validation, `--all`, regex backreferences & multiline diff (patch `0047`).**
  - Rejects missing/empty `-R` schemas with `rc=2` (`INVALID_ARGUMENT`), and supports multi-file `"files": [...]` with preflight-all-then-commit semantics.
  - Added `--all` / `-x all` / `-x -1` (requiring `>= 1` match), deduplicated `candidates`/`candidate_lines` by line number, added `\1`–`\9` / `$1`–`$9` capture-group expansion in `-r` mode, pinpointed multiline `NOT_FOUND` divergence (`first_diff_line`, `expected_line`, `actual_line`), and added `--old-file`/`--new-file`.
- **`run -t` framing and `-t -b` formatting (patch `0047`).**
  - Fixed stray trailing space in `run -t -b` (`(5x ..0.009247)`).
  - Added `--stamp us|ns|ms|compact` / `--compact-stamps` (collapsing `<1ms` same-stream bursts to `[= out]` / `[= err]` in stdout while preserving full timestamps on disk) and `--compact-header`.
- **`procinfo --fds` socket endpoints & `run` `idle_wait`/`children` diagnostics (patch `0047`).**
  - Resolves `AF_UNIX`, `AF_INET`, and `AF_INET6` socket endpoints via `PROC_PIDFDSOCKETINFO` (Darwin) and `/proc/net/{unix,tcp,tcp6,udp}` (Linux).
  - Snapshots live PGID children and socket endpoints before `SIGTERM` on `IDLE`/`TIMEOUT`, emitting `idle_wait=` and `children=` in text headers, `meta`, JSON, and JSONL exit events.
- **`log --follow -s both` parity (patch `0047`).**
  - Supported `--stream both` in `log --follow` and defaulted `--follow --wait-for` (without explicit `-s`) to watch both `stdout` and `stderr`.

## 0.8.1 — 2026-12-04

- **`sh` (`ash`) quoted heredocs no longer inject `0x81` (`CTLESC`) before `{`, `,`, `}` (P0, patch `0046`).**
  - The bash-compat brace-expansion parser (`readtoken1` `case CWORD:` in `shell/ash.c`) previously emitted `CTLESC` for `{`, `}`, `,` whenever `SQSYNTAX` or `DQSYNTAX` was active, including quoted heredocs (`<<'EOF'`, `<<"EOF"`, `<<\EOF`, `<<-'EOF'`). Because `NHERE` bypasses expansion, the raw `0x81` bytes leaked verbatim into output files.
  - Gating the `CTLESC` escape on `eofmark == NULL` eliminates the corruption while keeping quoted brace suppression (`echo '{a,b}'`, `echo "{a,b}"`, `echo \{a,b\}`) and unquoted brace expansion (`echo {a,b}`) intact.
- **`run` text header and `--help` diagnostics for `idle-cpu` and detached grandchildren (patch `0046`).**
  - Both standard and timeline (`-t`) `run=` text headers now emit `idle_cpu_resets=N` whenever `idle=true` or `idle_cpu_resets > 0`, and `child_exit_ms=N` whenever `child_exit_ms != duration_ms`.
  - `meta` and `--jsonl` exit events now also include `idle_cpu_resets` (and `child_exit_ms` in `--jsonl`).
  - `run --help` now explicitly notes that `-W` / `--idle-timeout` tracks only local process-group CPU (not Docker daemon containers, remote SSH/HTTP servers, or detached daemons).
  - Fixed a small leak in `run`'s `cmdline` assembly loop.
- **`replace` `NOT_FOUND` near-match / whitespace / CRLF diagnostics (patch `0046`).**
  - Both single-edit and transactional (`--request -`) `NOT_FOUND` failures now run a bounded near-match check and report `nearest_lines`, `nearest_line_texts`, and `mismatch_hint` (`"crlf_vs_lf"`, `"whitespace"`, or `"near_match"`) in JSON output, plus human-readable nearest lines and hints on stderr in text mode.
- **Permanent regression coverage (`tests/bugfix-0.8.1.sh` & `test.sh`).**
  - Added 73 checks covering quoted/unquoted/UTF-8 heredocs, `run` text header `idle_cpu_resets` & `child_exit_ms`, `run` `meta` integrity (16 KB+ commands, multi-line spoofed `state=`/`exit_code=`/`pgid=` fields, detached `--pty-split --run-dir`), `replace` near-match hints, and `cat -A` / `-v` / `-e` / `-t` (`CONFIG_FEATURE_CATV`) on Darwin and Linux.

## 0.8.0 — 2026-12-04

- **macOS / Linux parity fixes (`0041`, `0045`)**:
  - `xmalloc_ttyname()` now allocates `PATH_MAX` with a Darwin `F_GETPATH` fallback,
    eliminating sandbox `ERANGE` failures in `tty` / `run --pty` (`tests/pty.sh`: 100/100).
  - `check` reads `STDIN_FILENO` directly instead of opening `"/dev/stdin"` (fixing macOS
    sandbox `EPERM` when stdin is redirected) and frees its allocations on exit.
- **Tiers 1–4 coding-agent applets and embedded pure-C libraries (`0036`–`0040`)**:
  - Shared `json_write` and `.gitignore` matcher (`files`, `search`, `snapshot`, `tree`,
    `codestat`, `ast`).
  - `run`/`log` live primitives (`--stream`, `--jsonl-chunks`, `--ready-file`, `--run-dir`),
    `replace` transactional multi-edit & `candidate_lines`, `patchapply`, `diffstat --hunks`,
    `writefile`, `tree`, `waitfor --file-match`, `outline` spans + tree-sitter AST,
    `brief -E/--strip-ansi/--head-tail`, `doctor --project`, `zip`.
  - Structured coding-agent applets: `http`, `ports`, `toml`, `dotenv`, `codec`, `semver`.
  - Embedded pure-C vendor libraries (`vendor/fetch-vendor.sh`, `vendor/build-vendor.sh`):
    `lua` (Lua 5.4.7 + `bb.*` helpers), `sqlite` (SQLite 3.49.1 with JSON1/FTS5), `zstd` /
    `unzstd` / `zstdcat` (zstd 1.5.7), PCRE2 10.45 (`search -P`), tree-sitter 0.25.3.
- **Tiers A–C expansion (`0042`–`0044`)**:
  - **Tier A**: Seamless `tar --zstd` / `.tar.zst` / `tar -a`, `run -t --brief`,
    `run --jsonl-chunks` `idle_ms`, `run --ctl PATH` (`0600` control FIFO), `job`
    background job supervisor, and `peek` `--around`/`--from-byte` + JSON key fixes.
  - **Tier B**: Expanded tree-sitter to 14 MIT grammars (+C++, Java, JSON, YAML, HTML, CSS),
    `ast` (`def`/`query`/`diff`/`dump`/`langs`), `outline` C++/Java AST, `index`
    incremental SQLite FTS5 + tree-sitter workspace symbol index, expanded `lua` `bb.*`
    bindings, and `sqlite --import TABLE=FILE` (CSV/TSV/JSON/NDJSON).
  - **Tier C**: `yaml` (libyaml 0.2.5), `json --gron`/`--ungron`, Mbed TLS 3.6.3 LTS
    (selected under GPL-2.0-or-later) powering native HTTPS TLS 1.3/1.2 in `http`, X.509
    `cert inspect`/`verify`, and `codec jwt-verify` (HS256/RS256/ES256); plus pure-C `xml`
    (XML & forgiving HTML5 DOM with CSS/XPath-lite selectors), `fswatch` (`kqueue`/`inotify`),
    `codestat`, `procinfo` (`libproc`/`/proc`), and `search --replace` (with PCRE2 `$1`).

## 0.7.0 — 2026-11-29

- **`run --idle-timeout` no longer kills a guest that is working.** Idle was "no output
  for N seconds" and nothing else, so silent CPU-bound work — a compile, a link, a test, a
  simulation, anything whose output goes to a file — was ended exactly like a hang.
  Measured: a loop with 2961 ms of CPU in 3038 ms, killed as idle by `--idle-timeout 3`.
  The deadline now also reads the CPU time of the guest's process group (a few samples per
  idle window) and restarts the silence whenever it has advanced by 2% of one core or more.
  A real hang uses no CPU and is ended as before; work at 5% of a core is left alone.
  Advertised as feature `idle-cpu` in `--caps`. Patch `0023`.
- **`xxd -s N` at exactly EOF no longer dumps the file a second time.** The shared
  dump engine (`libbb/dump.c`) subtracted `st_size` from the skip and returned with the
  stream still at byte 0, so `xxd -s 16 f` on a 16-byte file printed the whole file again
  under address `00000010`; `hexdump -s`/`hd -s` had the same defect. The whole-file skip
  now tells `next()` that the file is consumed, which moves on to the next file and, with
  none, prints nothing. `od -j` already refused a skip past EOF and is unchanged; `-s`
  past EOF was already empty. Patch `0024`.
- **Coreutils parity for four applets.** `date -d` now takes GNU-style strings:
  ISO-8601 with `T`/`Z`/`±hh:mm` (plus fractional seconds), `now`/`today`/`yesterday`/
  `tomorrow`/`midnight`/`noon`, and relative steps (`2 days ago`, `+3 hours`) after an
  `@epoch` or ISO base. Month arithmetic goes through `mktime()` like coreutils, so
  `2023-01-31 1 month` is `2023-03-03` and a DST day is 23 or 25 hours, not 24. Every
  legacy layout still parses (14-case comparison against the previous binary: identical).
  `cut --complement` selects everything *not* listed; overlapping ranges are unioned first,
  and complementing a full selection prints one empty line per input line. `seq -f FMT`
  prints each number through exactly one `printf(3)` floating conversion, rejecting `%d`,
  two-directive formats and a format with no directive (`-f` with `-w` is an error, as in
  coreutils). `ln -r` stores a relative symlink target, resolving the link's directory
  with `realpath()` so `/tmp` and `/private/tmp` agree, and keeping a dangling basename
  (`../nope`). Patches `0025` (date), `0026` (cut), `0027` (seq), `0029` (ln).
- **`date -f FILE`** (added to patch `0025`): every line is parsed like `-d` and printed
  through the same `+FMT`/`-I` format, so a file of `@epoch`, ISO and relative strings can
  be converted in one call. `-f -` reads stdin; a bad line dies with the same
  `invalid date` message; `-d` and `-f` are mutually exclusive, as in coreutils.
- **`uniq -D`** (patch `0030`): print every line of each duplicate group, not just the
  first as `-d` does. The group is buffered, so `-D -c` puts the count before each line
  and `-z` still NUL-terminates. `-d`, `-u` and `-c` output is unchanged.
- **GNU long aliases** (regenerated `0003`): `ln --relative` maps to the `-r` from `0029`,
  and `seq --equal-width`/`--separator` map to the existing `-w`/`-s`. The shared table
  stays the only place a long name is declared, so the aliases cost one row each.
- **Three applets a busybox user expects are now built** (config only, every target):
  `uncompress` (.Z), `unlzop` and `lzopcat` (both were already compiled as part of
  `lzop`, just not linked as applets). Census at the time of writing: upstream defines
  467 applet names, the Linux build has 434, the Darwin build 286; of Linux's 33 missing
  names 28 are SELinux/MTD/tc/reiser/`inotifyd` kernel-only applets. `ar` stays off: its
  long-name archives are unreadable by BSD/GNU `ar` (`/usr/bin/ar x` reports
  `a.txt/: No such file`), and upstream marks it "needs to be improved".
- **Leak fixes found by ASan/LSan and macOS `leaks`.** The decompressed usage table
  (~80 KB) was freed only under `FEATURE_CLEAN_UP`, so every `--help`/usage error leaked
  it; it is now freed unconditionally. `replace --lines` handed `xmemdup`'d text to
  `collect_matches()`, which reads it with `strlen()` — a heap-buffer-overflow ASan
  reported as `READ of size 5`; it is `xstrndup`'d now, and the verb strings are freed.
  The hexdump/xxd/od engine never released its format units or block buffers: new
  `bb_dump_free()` plus a `PR.own_fmt` flag, called from all three applets. `xxd -r`
  leaked the dumper it allocated and never closed its input; both fixed. `tests/leaks.sh`
  runs a 46-command corpus under `leaks --atExit` (Darwin) or LeakSanitizer (Linux ASan).
- **Capability discovery tells the truth.** `--caps --format json` now derives its features from
  `ENABLE_*` and includes why/check/snapshot/patchcheck/bench/column plus the seven new
  applets; `--caps --tools` emits one NDJSON record per agent applet
  (`name`, `usage`, `exit_codes`, `budget`). `why APPLET` checks the applet table first, so an
  enabled applet is never reported "disabled" again, and an absent one reports `absent` with
  the `.config` line or a hint to pass `-C build/<target>/.config`. Patch `0033`.
- **Seven applets for long tool-driven work** (patch `0032`): `files` (sorted inventory with
  mode/size/mtime, optional sha256 and EOL, `--glob/--exclude/--type/--max-depth/--changed-since`,
  byte budget and `--after` continuation), `checkpoint` (content-addressed save/list/restore/diff
  under `.busybox-agent/objects`, atomic restore, symlink refusal), `plan` (NDJSON-ish task state
  with add/next/done/list/status, atomic under a lock), `search` (bounded literal/ERE with
  `-l/-c/-C`, `--glob`, `--max-matches/--max-bytes`, NDJSON, binary skip), `csv` (RFC 4180 →
  NDJSON or TSV, `--header`, `--columns` by index or name), `file` (magic-byte type and MIME,
  `--brief/--mime/--json`) and `diffstat` (per-file +/- from a unified diff, text or JSON).
- **Editing and verification verbs.** `replace` gained `--lines A:B --with STR|--with-file FILE`,
  `--delete-lines A:B`, `--insert-before STR --text STR` and `--insert-after`; it keeps the
  all-or-nothing preflight, `--sha256`, `--dry-run` and atomic write. `check` gained `--list`,
  `--only NAME`, and per-case JSON `status`/`duration_ms`. `peek` gained `--eol` (lf/crlf/mixed/
  none/binary plus `final_newline`), while `-l 5:9,40:60` and `--diff HASH` were already present.
- **`dd status=progress`** (patch `0031`): one CR-terminated line per second on stderr
  (`N bytes (…) copied, T s`), followed by a newline before the summary. The first line
  cannot appear before one second has elapsed, so a fast `dd bs=1M count=4` prints exactly
  what it did before; `status=none` still silences everything.
- **`date --rfc-3339=date|seconds|ns` and `--iso-8601[=SPEC]`** (patch `0025`): GNU's long
  spellings. RFC-3339 uses a space separator and a `+hh:mm` offset; `ns` prints nine digits
  (all zero without `CONFIG_FEATURE_DATE_NANO`, which this build leaves off). `--iso-8601`
  maps onto the existing `-I`, so `--iso-8601=seconds` is `-Iseconds`.
- **`ls --time-style=full-iso|long-iso|iso|locale|+FMT`** (patch `0003`, which owns `ls.c`):
  `--time-style=X` and `--time-style X` both work. The option has no free bit — ls already
  uses all 32 of `option_mask32` and the 33rd is the ignored `-k` — so it is peeled off
  `argv` before `getopt32long` instead of adding a table row. `iso` prints the year for
  files older than six months, like coreutils; the default and `--full-time` are unchanged.
- **`xxd` closed four of its gaps.** `-u` upper-cases the hex digits (and the `0X` prefix
  in `-i`, matching vim), `-s +N` is accepted as `-s N`, `-s -N` starts N bytes before EOF
  (and `-r -s -N` subtracts N from the dump's addresses), and `xxd IN OUT` writes to a
  file. Patch `0028`; the remaining gaps (`-b -e -E -d -C -v`, `-a` autoskip, `-r`
  strictness, the `-i` trailing comma) are listed by the suite as GAP.
- **`tests/coreutils-parity.sh`**: 88 checks for the applets above — pinned `@epoch`
  date arithmetic, ISO/timezone forms, legacy layouts, month and year overflow, `-f`
  batch files and stdin, `--rfc-3339`/`--iso-8601`, `--complement` on fields/bytes/chars with overlaps and a full
  selection, `seq -f` goldens and its errors, `uniq -D` with and without `-c`, and
  `ln -r` at one and two levels plus a dangling target and the `--relative` alias,
  `dd status=progress` on a slow pipe, and `ls --time-style` in every spelling. Every check
  runs under `TZ=UTC0` in a temporary tree, so it is identical on musl and libSystem.
- **`tests/xxd.sh`**: 85 conformance checks for the advertised xxd surface — dump goldens
  for `-g -c -l -s -o -p -ps -i -u`, reverse round-trips on six corpora, fixed dumps with
  gaps/descending offsets/CRLF/ASCII columns, `-s` at the EOF edge and from EOF on a file
  and on stdin, the `xxd IN OUT` form, and the error paths. `--ref /usr/bin/xxd` adds a
  differential matrix and fails on any divergence outside the 11 known gaps, which are
  printed as `GAP`.

## 0.6.1 — `json --set`/`--delete`, and compact timeline stamps

- **`json` can write.** `json -f FILE -g .a.b --set --value 42` sets a member
  (`--json-value` for a typed value instead of a string) and `--delete` removes
  one, with `--dry-run` printing the result and writing nothing. The document is
  re-serialised only after the edit applies to a parsed tree, so a parse or path
  failure leaves the file untouched.
- **`run -t` stamps are compact.** `[   0.019841 out]` became `[0.019841 out]`:
  the seconds field is unpadded and fractional digits are trimmed, so the same
  information costs fewer bytes per line. `run -t -n` keeps nanosecond
  resolution and still reports `res_ns`.
- **Suite updates** for the trimmed stamp shape (`tests/agent-ops-sweep.sh`
  asserts 1-6 and 1-9 fractional digits rather than a fixed width), and
  `tests/new-applets.sh` covers the JSON writer.

## 0.6.0 — darwin/linux parity, ns timeline, richer run metadata

- **`ip neigh` and `ip tunnel` on Darwin.** `ip neigh` reads the ARP cache through
  `sysctl(NET_RT_FLAGS, RTF_LLINFO)` and `flush` sends `RTM_DELETE` per entry;
  `ip tunnel` creates and configures `gif` clones with `SIOCIFCREATE` and
  `SIOCSIFPHYADDR`. `ip` now accepts and rejects exactly what the Linux applet
  does, case by case, and `ip --help` lists `address|route|link|tunnel|neigh` —
  only `rule` is absent, because it is netlink-only.
- **`run` / `sh --format json` say what happened.** `exit_kind` plus
  `signal`/`signal_name` (a killed child no longer reads as a bare `-1`),
  `argv[]` with real argument boundaries and `argv0_resolved`,
  `cpu_user_ms`/`cpu_sys_ms`/`max_rss_kb` from `wait4`,
  `stdout_lines`/`stderr_lines`/`binary`/`final_newline`/`dropped_bytes`,
  `replay`, `inputs_hash`, `view_next`, `busybox_version`, and the guest shell's
  final `cwd` beside `busybox`'s own absolute path. `-x/--effects` reports the
  files added, changed or removed under the run's cwd.
- **Nanosecond timeline.** `run -t -n` stamps every line and declares the clock's
  real granularity (`res_ns`, measured 41 ns here). Darwin uses
  `CLOCK_MONOTONIC_RAW` because its `CLOCK_MONOTONIC` is 1 µs quantised.
- **Darwin/Linux parity pass.** Option diagnostics are one message owned by
  busybox instead of each libc's own (`getopt32` applets plus `head`, `awk`,
  `hexdump`, `hush`, `rpm`, `unzip`, `dc`, `nmeter`, `ifconfig`); `mount`,
  `umount` and `mkpasswd` help text are identical; `arch` reports `aarch64`.
  Audit result: 451/453 option probes and 111/132 behavioural probes identical,
  with the residue being pruned capabilities and machine data.
- **Patch series re-cut.** Each file is owned by exactly one patch, and
  `tests/patch-reconstruct.sh` proves that applying the series to the upstream
  base reproduces `src/` with 0 differing files.
- **New tooling.** `tests/platform-probe.sh` + `tests/platform-diff.sh` audit two
  binaries probe by probe; `tests/patch-reconstruct.sh` validates the series;
  `tests/agent-ops-sweep.sh` grows to 1300+ checks.

## 0.5.1 — fixes from the plugin's defect reports

- **`run --prune N` works with `--timestamps`.** It unlinked a fixed list
  (`stdout`, `stderr`, `meta`) and then `rmdir` failed on the extra `timeline`
  file, so a wrapped session — which always asks for the timeline — never pruned.
  The directory is now emptied entry by entry: 8 runs with `-t --prune 3` leave 3.
- **`unzip a.zip -d DIR` extracts.** BSD getopt stops at the first non-option, so
  on macOS `-d out` was read as member names: nothing matched and the exit status
  was 0 while the same command worked on Linux. `-d DIR`, `-dDIR` and `-qd DIR`
  are peeled out of argv wherever they appear.
- **The text timeline keeps head *and* tail.** `run -t` printed only the first M
  lines; a failing suite therefore hid its failure at the end and the plugin had
  to spend a retrieval on `log RUN --lines N-40:N`. Three quarters of the budget
  now go to the head, one quarter to the tail, with one marker between.
- **One id per diagnostic.** `--error-ids` printed both `E FAILED` (from
  getopt's option message) and `E USAGE` (from `bb_show_usage`) for a single
  usage error. An unknown option is now marked as a usage error and
  `bb_show_usage` does not repeat an id that already went to stdout.
- **brief's budget hint is true again**: it said `-B 0` meant "no limit" while
  `-B 0` is a zero budget, and `-R` is now documented as literal.
- New `tests/plugin-reports.sh` — 26 checks named after the report each one
  guards. `tests/streams.sh` is 37/37 again.

## 0.5.0 — a real terminal for the guest (`run --pty`)

- `run -Y`/`--pty` launches the guest under a fresh pty: the slave is the child's
  0/1/2, `setsid()` makes the child a session leader and `TIOCSCTTY` makes the
  slave its controlling terminal, so `isatty()`, `tty`, `/dev/tty`, `stty` and
  every full-screen tool behave as they would in a terminal. The master is
  drained like any other stream, so the merged output still lands in the
  `stdout` artifact and the view budgets are unchanged. `--pty-raw` (line
  discipline off), `--pty-split` (stderr keeps its own pipe) and
  `--pty-size COLSxROWS` modify it; `sh --pty` dispatches the whole shell
  through `run --pty`.
- The environment is *not* touched by pty mode: the guest sees exactly the
  variables a pipe run would see (checked byte for byte by the suite), plus the
  parent's terminal size, which the pty inherits when the parent has one.
- stdin is fed through the master (`--stdin FILE`, or a piped parent stdin) and
  terminated with `VEOF` - twice when the input ends mid-line - so line readers
  get a real EOF rather than a hang. Feeding is byte-exact up to the platform's
  canonical line limit; `--pty-raw` is byte-exact beyond it.
- Fixed: `run`'s cancellation was dead code. `bb_signals()` takes `1 << signo`,
  and `run` passed `1 << (signo - 1)`, so the handler was installed on SIGHUP
  and SIGALRM: a SIGTERM to the wrapper killed it outright (128+15) instead of
  recording the cancellation and returning the documented exit 3.
- Fixed: two concurrent runs in the same artifact root could pick the same run
  id and truncate each other's artifacts. The id is now claimed with `mkdir`
  and re-scanned on `EEXIST`.
- New `tests/pty.sh` — 100 checks on the guest's terminal: identity, capture
  fidelity (binary, NUL, 228 KB), the option matrix, stdin feeding and EOF,
  exit codes and deadlines, environment inheritance, JSON/meta surface,
  concurrency, and fd/artifact hygiene. 100/100 on darwin-arm64, darwin-amd64
  (Rosetta), linux-arm64 and linux-amd64.
- `tests/streams.sh` skips `linuxrc`: in a container it swallows `SIGTERM`, so
  the applet sweep could never get past it.

### Also in 0.5.0 — child cleanup when the wrapper is killed

- `run` and `sh` now start a watchdog in its own process group that kills the
  command's group when the wrapper disappears for **any** reason, `SIGKILL`
  included (which cannot be caught). `kill -9` of busybox now stops the work it
  started instead of orphaning it.
- `sh` becomes its own process-group leader when non-interactive, so one group
  kill reaches every child; interactive shells are left alone (job control).
- New `tests/wrapper-signals.sh` — 21 checks: TERM/INT/HUP/KILL against `run`
  and `sh`, guests that ignore TERM, grandchildren, and that ordinary exit
  codes, output and process hygiene are unchanged.
- New `tests/reaper.sh` — 50 checks on the watchdog itself: 5 signals × 3 guest
  shapes per applet, no watchdog left after success or after a kill, no
  premature kill while the wrapper lives, nested wrappers, and three concurrent
  runs stopped at once.
- The watchdog is stopped before the wrapper returns, so it is never visible to
  a process scan of a completed run.

## 0.4.0 — deadline control, output reduction, contract audit

Second agent-facing release. Everything below is carried in `patches/`
(`0004` shell and libbb ergonomics, `0006` core ops, `0008` run/log,
`0015` runlevel) and verified by four suites on darwin-arm64 and, for the
deadline work, in `almalinux:9`.

### Deadlines that hold when the guest fights back

- `run --timeout SECS` exits **3** on expiry, never 124 and never 128+N;
  `--kill-after` (default 2 s) escalates SIGTERM to SIGKILL for the whole
  process group.
- `run --timeout 0` means "the deadline has already passed".
- `sh --timeout SECS` gives the shell the same guarantee. It is implemented by
  dispatching to `run --timeout --quiet` in-process, because ash resets signal
  dispositions while it waits on a child — an in-shell alarm measurably returned
  142/143/158 and could never produce exit 3.
- New `run --quiet`: captured streams only, no summary, so a dispatching
  wrapper is output-identical to a plain shell.

### Output reduction built in

- `run --brief stdout|stderr|both` and `sh --brief [stream]` pipe a stream
  through `brief -d`; `--brief-json` emits brief's schema-1 payload instead of
  the text view, and `run --format json` adds nested `stdout_brief` /
  `stderr_brief` objects.
- `sh --brief` accepts only `stdout`, `stderr` or `both` as a value, so
  `sh --brief script.sh` runs the script instead of eating its name.

### Shell and applet behaviour

- `log --stream timeline` interleaves stdout and stderr by timestamp, with a
  separate printed budget so a small budget shortens the view and not the
  evidence on disk.
- `runlevel` writes its failure diagnostic to stderr (patch 0015).
- `peek -p --format json` now emits `preview` (hex) and `guessed_type`, so a
  binary file is describable instead of merely flagged.
- `replace --sha256` accepts the 12-digit prefix `peek` prints.
- `replace --request` continues past `INVALID_ARGUMENT` but stops on
  `STALE_INPUT`/`NOT_FOUND`, reporting how many edits were skipped.
- `log --stream both --format json` emits two objects instead of text inside
  the array; `log NOSUCH` carries a `message`; `waitfor --timeout 0` performs a
  single attempt.

### Tests

- `tests/streams.sh` — 37 checks on stdout/stderr discipline and error ids.
- `tests/timeout-resilience.sh` — 50 checks: guests that trap TERM, ignore
  TERM/INT/HUP, exit 0 on TERM, leave grandchildren, plus sub-second deadlines.
- `tests/timeout-resilience-matrix.sh` — 200 checks: 10 hostile guests × 4
  invocation paths × 5 assertions. Survivors are found by pid file and
  `kill -0`, because a command-line scan goes blind once the guest exec()s its
  last command; both suites refuse to run unless a deliberately leaked process
  is detected first.
- Existing suites unchanged: `test.sh` 198, `tests/agent-ops.sh` 1299.

## 0.3.0-dev — agent operations (patches 0006-0008)

Adds the agent-facing surface specified in `AGENT-FEATURES.md`: bounded reads
with a truncation cursor, guarded all-or-nothing edits, captured execution with
retrievable artifacts, and readiness polling. Darwin verified; Linux runtime
verification outstanding (see `docs/instructions/agent-ops-patches-0006-0008-what-shipped-and-what-is-unverified.md`).

New applets (269 on Darwin, 416 on Linux):

- `peek` — numbered, byte-budgeted reads with `version=sha256:...`, `--lines`,
  `--around`, `--from-byte` continuation, `--request` batches, binary detection.
- `replace` — literal replacement with `--expect N` match count, `--sha256`
  precondition, `--dry-run`, `--follow` symlink policy, atomic temp+rename.
- `waitfor` — one deadline for `--file`, `--tcp`, `--unix`, `--http` (`--expect`
  status); `https://` is deliberately out of scope.
- `run` / `log` — stdout/stderr captured to 0700 artifacts, process-group
  TERM→KILL, `run=R<n>` ids, retrieval by line range, pattern or `--meta`.
- `doctor` — cwd, executable, temp writability and named tool paths only.
- `busybox --caps [--format json]` — schema, version, platform, arch, applet
  count and compiled-in features.

New libbb module: `json_read` (strict RFC 8259 subset, duplicate keys rejected).

Contract: exit codes 0/1/2/3 only (never 124, never 128+N), `{"schema":1,...}`
for every structured output, and an explicit `truncated`/`next` pair instead of
silent truncation.

Tests: `./test.sh` 168 → 198 checks, all passing on `darwin-arm64`,
`darwin-arm64-pure` and `darwin-amd64`. Binary growth +4.0 % (inside the 5 %
budget); `-pure` still links libSystem only.

## 0.2.x — Darwin port and agent ergonomics (patches 0002-0005)

Port to macOS (263 applets), GNU long options for short-only applets
(`CONFIG_FEATURE_GNU_LONG_OPTS`, 415 rows over 77 applets), and the 0004
ergonomics set: `grep --include/--exclude`, `find -printf`, `printf %q`,
`env -C`, `xargs -d`, `realpath -m`, `mktemp --suffix`, `split -d`, `column`,
ash brace expansion, `${v^^}`, `$SECONDS`.
