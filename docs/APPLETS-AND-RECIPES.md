---
title: "Applets and recipes: practical commands for every custom applet"
kind: instruction
summary: "Command-line cookbook for the custom/agent applets: supervised execution, atomic edits, AST/index, the LLM toolbelt, the SSH-2 pair, and the incident-response networking kit."
tags: [applets, recipes, reference, examples, toolbelt]
updated: 2026-12-19T00:00:00.000Z
---

# Applets & Recipes Reference (`busybox-static` 0.11.0)

A practical guide to the **custom/agent-facing applets** and **embedded engines** compiled into `busybox-static` (v0.11.0: **544 applets on Linux**, **397 on Darwin**, **396 on FreeBSD**, **378 on Windows**, **56 `--caps` features**, plus on-demand `libbb_grammars.{so,dylib,dll}` sidecars on all four platforms).

Every custom applet follows one shared contract:
- Human-readable text by default; **`-F json` / `--format json`** emits `{"schema":1,...}`.
- Explicit byte budgets (`-B` / `--max-bytes`) with truncation flags and continuation cursors.
- Unified exit codes: **`0`** = success (including truncated reads), **`1`** = operation failed (`NOT_FOUND`, `STALE_INPUT`, `AMBIGUOUS_MATCH`, etc.), **`2`** = usage/argument error, **`3`** = timeout or cancelled (never `124` or `128+N`).

---

## 1. Discovery & Diagnostics

```sh
# Query exact build identity, applet count, and 64 feature flags
busybox --caps --format json

# Explain why an applet is present, missing, or disabled on this platform
busybox why killall5
busybox why --format json

# Inspect binary health, toolchain, and runtime environment
busybox doctor
busybox doctor --build --format json

# Micro-benchmark any command (median / p95 / mean)
busybox bench -n 20 -- busybox true

# Tabular test runner (reads test cases from file or stdin)
busybox check -L cases.tsv
```

---

## 2. Supervised Execution, Timelines & Background Jobs

### `run` & `log` — captured execution with timelines, PTYs, and watchdogs
```sh
# Capture stdout/stderr/timeline with nanosecond compact stamps and 48 KB view budget
busybox run -t --stamp compact --compact-header -B 48000 -T 120 -W 60 -- make test

# Run with a real controlling terminal (guest sees isatty()=1, /dev/tty, window size)
busybox run --pty --pty-size 120x40 --pty-split -- my-interactive-cli

# Compress repetitive build output while keeping errors intact
busybox run -t -b both -- cargo test

# Stream live NDJSON events (one JSON object per line, flushed)
busybox run --jsonl -T 60 -- ./deploy.sh

# Keep only the 20 newest captured runs under the run root
busybox run -r 20 --compact-header -- echo ok

# Retrieve lines, matches, diffs, or follow a captured run
busybox log R12 --lines 100:140
busybox log R12 --match "ERROR" --context 3
busybox log R12 --stream timeline --after 5000ms
busybox log --diff R11:R12
busybox log --diff-timeline R11:R12
busybox log R12 --follow -s both --wait-for "listening"
```

Key guarantees in `run`:
- **Process-group isolation + deferred watchdog reaper**: even `SIGKILL` of `busybox` cleans up the entire guest process tree; on Darwin, short commands (< 5 ms) avoid spawning the reaper at all and use `posix_spawn` + `kqueue EVFILT_PROC`.
- **Live PGID CPU idle resets (`-W`/`--idle-timeout`)**: silent but CPU-active guests (compilers, linkers) reset the idle clock automatically; truly stuck guests report live child count and open socket endpoints (`idle_wait=`) before termination.
- **0600 private artifacts** (`stdout`, `stderr`, `timeline`, `meta`, `cwd`) with inline stream scanning and 16 KB buffered live timeline writes.

### `job` — detached background job supervision
```sh
# Start a server and wait via kqueue (Darwin) / inotify (Linux) for either needle
busybox job start -s --wait-for "listening on" --wait-for "READY" --wait-s 15 -F json -- \
  "node server.js"

# Poll incrementally from the last byte offset (or wait for a regex)
busybox job status J1 --from-byte 0 --from-stderr-byte 0 --wait-regex 'req [0-9]+ ok' --wait-s 10 -F json

# Send stdin or a signal to a running job, list jobs, or stop cleanly
busybox job send J1 --input "reload\n"
busybox job list -F json
busybox job stop J1
```

### `waitfor`, `brief`, `mark`, `ports`, `procinfo`, `fswatch`
```sh
# Event/readiness probes (no fragile sleep loops)
busybox waitfor --tcp 127.0.0.1:8080 --timeout 10
busybox waitfor --https https://localhost:8443/health --timeout 10
busybox waitfor --file build/ready.flag --timeout 30
busybox waitfor --glob 'dist/*.tar.gz' --timeout 30
busybox waitfor -x 'test -s output.json' --timeout 15

# Reduce repetitive logs without editing lines
make build | busybox brief -s

# Emit structured phase markers inside a `run` timeline
busybox mark phase:compile

# Inspect listening ports, process trees + resolved socket endpoints, and FS changes
busybox ports -F json
busybox procinfo --fds $$ -F json
busybox fswatch -t 10 src/
```

---

## 3. Version-Guarded Reading, Atomic Editing & Rollback

### `peek` — bounded, numbered, version-stamped reads
```sh
# Read lines 100..145 (relative span) and get whole-file sha256 version stamp
busybox peek -l 100:+45 src/main.c

# Multiple ranges in one call
busybox peek -l 1:30 -l 200:+20 src/main.c

# Asymmetric context around a match (3 lines before, 15 after)
busybox peek --around "handle_request" -b 3 -A 15 src/main.c

# Fast whole-file change check against a previously seen hash prefix
busybox peek --diff-hash sha256:e55428b071cc src/main.c -F json

# Batch multiple file reads in one process
busybox peek --request batch.json -F json
```

### `replace` & `writefile` — optimistic-concurrency atomic edits
```sh
# Guarded single edit: verified under flock against whole-file sha256 prefix, atomic rename
busybox replace src/main.c \
  --sha256 sha256:e55428b071cc \
  --old 'timeout = 10;' \
  --new 'timeout = 30;' \
  --expect 1 -F json

# Regex replacement with capture groups (\1..\9 or $1..$9) across all matches
busybox replace src/main.c -r --all --old 'log_err\(([^)]+)\)' --new 'log_warn($1)' --dry-run

# Multi-file transactional batch (preflight ALL files before committing ANY)
busybox replace --request - -F json <<'EOF'
{
  "files": [
    {"path": "a.c", "sha256": "e55428b0", "edits": [{"old": "FOO", "new": "BAR", "expect": 1}]},
    {"path": "b.c", "edits": [{"old": "FOO", "new": "BAR", "all": true}]}
  ]
}
EOF

# Atomic file creation/overwrite with optional sha256 precondition
busybox writefile config/app.json --mode 0644 --from-stdin < new-config.json
```

### `checkpoint`, `snapshot`, `patchapply`, `patchcheck`, `diffstat`
```sh
# Rollback point in any workspace (even outside git)
busybox checkpoint save src/main.c src/util.c
busybox checkpoint diff src/main.c
busybox checkpoint restore src/main.c --dry-run
busybox checkpoint restore src/main.c

# Tree content snapshot & diff
busybox snapshot src/ > before.snap
busybox snapshot --diff before.snap after.snap

# Patch verification, dry-run/apply, and summary stats
busybox patchcheck -d patches
busybox patchapply --dry-run fix.patch
busybox diffstat fix.patch
```

---

## 4. Structural Code Intelligence & Search

Built on **tree-sitter 0.25.3** (**53 languages**, lazy-loaded per file type — `busybox ast langs` lists them), **SQLite 3.49.1 FTS5**, and **PCRE2 10.45**:

```sh
# Supported tree-sitter languages & file extensions
busybox ast langs

# Symbol outline with line numbers, kinds, byte offsets, and whole-file sha256
busybox outline src/coreutils/run.c

# Extract exact symbol source (preserves indentation, decorators, export/const, Class.method)
busybox ast def src/coreutils/run.c pump
busybox ast def app.py Server.handle_request

# Run a tree-sitter S-expression query
busybox ast query '(function_definition declarator: (function_declarator declarator: (identifier) @fn))' src/coreutils/true.c

# Symbol-level diff between two revisions of a file
busybox ast diff old_run.c new_run.c

# Incremental SQLite FTS5 + tree-sitter repository index
busybox index -d .idx.db build src/
busybox index -d .idx.db sym run_main
busybox index -d .idx.db search "posix_spawn"
busybox index -d .idx.db stats

# Fast recursive search (respects .gitignore, supports PCRE2 -P) & LOC stats
busybox search -P 'posix_spawn[p]?\(' src/
busybox files --ext c,h src/
busybox codestat src/
```

---

## 5. Structured Data, Formats, TLS & Compression

```sh
# JSON: query, validate, mutate, or flatten to greppable gron paths
busybox json -f package.json -g .dependencies
busybox json -f package.json --gron | busybox grep react
busybox json -f package.json --set .version --value '"1.2.3"'

# YAML (libyaml 0.2.5), TOML, XML/HTML (CSS selectors), dotenv, CSV
busybox yaml -f config.yml -g .server.port
busybox toml -f Cargo.toml -g .package.version
busybox xml -f page.html --html -s 'a.nav' --attr href
busybox dotenv -f .env -g DATABASE_URL
busybox csv -f data.csv --cols 1,3 --format json

# SemVer 2.0.0 & developer encodings (URL, base64url, JWT inspect, HMAC)
busybox semver satisfies 0.9.0 '>=0.8.0 <1.0.0'
busybox semver sort 0.10.0 0.9.0 0.8.2
busybox codec url-parse 'https://example.com:8443/v1/items?k=1'
busybox codec jwt "$TOKEN"

# Verified HTTPS & X.509 certificate inspection (Mbed TLS 3.6.3 LTS)
busybox http -X GET -H 'Accept: application/json' -T 10 -B 65536 https://api.example.com/status
busybox cert inspect example.com:443
busybox cert verify example.com:443

# Native zstd 1.5.7 & Zip creation/extraction
busybox zstd -q -k big.log
busybox tar --zstd -cf archive.tar.zst src/
busybox zip -r bundle.zip dist/
```

---

## 6. Embedded Lua 5.4.7 & Persistent `--server` Mode

`busybox lua` embeds **Lua 5.4.7** plus **12 native C `bb.*` helpers** (and `bb.null`) so multi-stage workflows (glob → read → parse JSON/PCRE2/tree-sitter/SQLite → transform → atomic write) run in a single ~5–10 ms process:

| `bb.*` Helper | Purpose |
|---|---|
| `bb.glob(pattern)` | Glob files matching pattern |
| `bb.readfile(path)` | Read whole file as string (or `nil, err`) |
| `bb.writefile(path, data)` | Atomic temp+rename write |
| `bb.sha256(str)` | Hardware-accelerated SHA-256 hex digest (ARMv8 NEON on arm64) |
| `bb.json_decode(str [, opts])` | Fast C JSON parser (preserves `bb.null` in arrays) |
| `bb.json_encode(val)` | Fast C JSON serializer |
| `bb.pcre_match(pattern, str)` | PCRE2 10.45 match + captures |
| `bb.pcre_gsub(pattern, str, repl)` | PCRE2 10.45 global substitution |
| `bb.sqlite_query(db, sql [, params])` | Execute SQLite 3.49.1 query (JSON1 + FTS5) |
| `bb.treesitter_sexp(lang, src)` | Parse source to tree-sitter S-expression (reuses cached `TSParser`) |
| `bb.zstd_compress(str [, level])` | Zstd 1.5.7 compress bytes |
| `bb.zstd_decompress(str)` | Zstd 1.5.7 decompress bytes |

### One-shot Lua example
```sh
busybox lua -e '
  local files = bb.glob("patches/*.patch")
  print(bb.json_encode({count = #files, first = files[1]}))
'
```

### Persistent NDJSON coprocess (`busybox lua --server`)
For hosts or MCP plugins that invoke Lua repeatedly, `busybox lua --server` reads one JSON request per line on stdin and emits one JSON response per line on stdout (~**35 µs p50** per request on Apple Silicon, >28,000 req/s):

- Each request runs in a fresh `_ENV` inheriting `_G` read-only (globals never leak between requests).
- `print(...)` output is captured into `"stdout"` instead of corrupting the NDJSON stream.
- Optional `"cwd"` temporarily switches directory and restores via `fchdir()` after the request.
- Errors and cyclic-table JSON encoding failures return `"ok":false,"error":...` without crashing the server.

```sh
printf '%s\n' \
  '{"id":1,"code":"print(\"hi\"); return {hash=bb.sha256(\"abc\")}"}' \
  '{"id":2,"code":"return bb.readfile(\"VERSION\")","cwd":"/path/to/repo"}' \
| busybox lua --server
```

---

## 7. Embedded SQLite 3.49.1

```sh
# Query JSON1 / FTS5 / CSV directly from a single static binary
busybox sqlite :memory: "SELECT json_extract('{\"v\":\"0.9.0\"}', '$.v');"
busybox sqlite -F json app.db "SELECT id, name FROM users LIMIT 10;"
```

On Docker VirtioFS / FUSE bind mounts, `busybox-static` automatically detects `FUSE_SUPER_MAGIC` / `V9FS_MAGIC` (`bb_is_fuse_path()`) and avoids WAL/mmap stalls.

---

## 8. The 0.10 LLM toolbelt (`rg`, `fd`, `git`, `jq`, `curl`, `duckdb`, …)

Ripgrep/fd-compatible search, a real `git`, and the data tools agents reach for — one binary, verified against the upstream implementations (`tests/rg-fd-parity.sh`, 230 differential cases):

```sh
# ripgrep-compatible search: --json NDJSON, globs, language types, PCRE2 by default
busybox rg -t py --json 'posix_spawn' src/
busybox rg -U --passthru -P '(?s)def \w+\(.*?\):' app/   # multiline, PCRE2, show all lines

# fd-compatible finding with placeholder expansion
busybox fd -e c -e h -E vendor -x wc -l {}
busybox fd -t f -S +1m                      # files over 1 MB

# jqlang 1.7.1 jq, yq, and structured HTTP via Mbed TLS
busybox jq '.dependencies | keys' package.json
busybox yq '.server.port' config.yaml
busybox curl -fsSL --max-time 10 -o- https://api.example.com/status

# native git (libgit2 1.9.7): local/remote workflow, HTTPS/SSH, hooks, signing
busybox git clone https://example.com/repo.git
busybox git add -A && busybox git commit -m 'wip' && busybox git push

# duckdb SQL, build runner (samurai), and the rest of the belt
busybox duckdb :memory: "SELECT * FROM read_csv('data.csv') LIMIT 5;"
busybox ninja -C build/
busybox bat src/main.c -r 10:40
busybox sd 'foo' 'bar' src/ -e c
```

## 9. SSH-2 client and server (`ssh` / `sshd`)

Modern-algorithms-only SSH in one binary: curve25519/ECDSA/RSA-SHA2 kex and host keys,
chacha20-poly1305/AES-GCM, strict KEX (Terrapin), TOFU known_hosts, no SHA-1/CBC:

```sh
# interactive pty login shell
busybox ssh user@host

# exec with clean plumbing and exit status
busybox ssh -i ~/.ssh/id_ed25519 host tar c /data | tar x

# fast SFTP download (parallel connections, resumable, rate-limited)
busybox ssh user@host --get /srv/backup.img ./backup.img -j 4
busybox ssh user@host --get -o RateLimit=50M big.iso .   # interrupted runs resume

# the server side: publickey-only, same hardened transport
busybox sshd -p 2222 -b 0.0.0.0 -a ~/.ssh/authorized_keys
```

## 10. Incident-response networking kit

Path and reachability diagnosis, capture, and throughput — the pieces IR asks for,
each with a hostile-input corpus behind it:

```sh
# iterative delegation walk from the roots (or from @server: what THIS resolver sees)
busybox dig +trace example.com
busybox dig +trace -p 5353 @10.0.0.1 www.corp.internal

# per-hop loss/latency stats (mtr-style) over the classic probe machinery
busybox traceroute -S -q 20 -m 30 10.20.30.40

# port scan with banner grab and multi-host sweep
busybox pscan -B -p 1 -P 1024 host-a host-b

# capture + decode; offline stream reassembly, top talkers, LLDP
busybox sniff -i en0 -w capture.pcap -p 443
busybox sniff -r capture.pcap -F 10.0.0.1:1234,10.0.0.2:80
busybox sniff -r capture.pcap -T

# throughput pair: both sides print agreeing byte counts
busybox iperf -s -p 5201 & busybox iperf -c host -p 5201 -t 10
busybox iperf -c host -u -b 20M -t 5           # paced UDP with loss reporting

# L2/L3 discovery and mDNS
busybox ndp -I en0 fe80::1 -c 3                 # IPv6 arping (root)
busybox mdns -t PTR _http._tcp.local -w 2      # service browse, QU-bit probe
busybox mdns -u 192.168.1.50 _airplay._tcp.local

# connection tracking table (Linux)
busybox conntrack -p tcp -s 10.0.0.5

# reverse shells done openly: authenticated, encrypted, no anonymous mode
busybox catch -p 8443 -k secret   # operator side
busybox dial -r host:8443 -k secret   # payload side, reconnects
```

## 11. Offensive posture engine (`redteam`)

One applet that answers the three questions an engagement starts with: what can
raise privilege here, what is misconfigured enough to become privilege, and what
answers on the network without a credential. It ranks findings by severity,
says which ones it **proved**, and prints the command that reproduces each one.

```sh
# what the box is, who is on it, what listens (read-only, fast)
busybox redteam recon

# every local escalation path, with GTFOBins mapping and kernel-CVE matching
busybox redteam privesc

# PROVE what can be proved: a SUID shell that prints its euid, an O_WRONLY
# open on /etc/passwd, a container socket that answers GET /version
busybox redteam privesc -p

# configuration abuse: permissions, sshd, daemons, exports, units, loot
busybox redteam config -s med

# reachability: hosts (CIDR ok) x ports, with unauthenticated-service proofs
busybox redteam expose --hosts 10.0.0.0/24 --ports 22,2375,6379,9200 --rate 20

# copy-paste chains, built only from findings that were confirmed or proven
busybox redteam chains -s high

# machines read it too: schema-1 JSON, NDJSON for pipelines, exit 3 on findings
busybox redteam all -J | jq -r '.findings[] | "\(.severity) \(.id) \(.artifact)"'
busybox redteam privesc -F ndjson | grep -c '"severity":"CRIT"'
busybox redteam privesc --fail-on crit -q   # exit 3 only for CRIT

# audit a mounted image or a fixture tree instead of the running host
busybox redteam all --root /mnt/target -o report.json -J
```

### The defender's map, read from their own files

```sh
# their baseline says exactly what verify watches — and what it does not
busybox blueteam baseline -b host.tsv          # (their side, captured)
busybox redteam  config -Q host.tsv --only harden,perms
#   BLUETEAM-WOULD-DRIFT  /bin/tool    baseline 4755 -> 0755   (already failing)
#   OPSEC-NOT-IN-BASELINE /etc/sudoers  absent from host.tsv   <- invisible to verify
#   OPSEC-BASELINE-UNSIGNED            no hmac line: their map is editable

# their waivers say what they have agreed not to chase
busybox redteam opsec -Q waivers.txt
#   OPSEC-IGNORED-PATH  /opt/vendor    policy ignore=: nothing under it is checked
#   OPSEC-WAIVED        CTL-SUID       waived with no expiry
#   OPSEC-WAIVED        CTL-SSH-ROOT   waived until 2027-01-31

# one flag, five shapes: findings report, state snapshot, case timeline,
# their baseline, their waivers — the file says which it is
```

### Your own footprint, as the other team sees it

```sh
# what would blueteam ioc catch of ours? the finding names the control
busybox redteam opsec
#   OPSEC-INVARIANT      none of /tmp/.x, /tmp/.s, /etc/sudoers.d/.x exist
#   OPSEC-TEMP-CLEAN     the -j temp files were unlinked
#   OPSEC-HISTORY        a command line is in ~/.bash_history  (answers=CTL-IOC-SHELL)
#   OPSEC-CASE-IN-TREE   the case dir is inside the image      (answers=CTL-DRIFT-NEW)

# the same fixture from the defensive side, to see the mirror hold
busybox blueteam ioc --root /mnt/image -q      # CTL-IOC-* failures
busybox redteam  opsec --root /mnt/image -q    # the same artefacts, with measures

# -k refuses to put the report inside the tree being scanned
busybox redteam all --root /mnt/image -k /mnt/image/report   # exit 2
busybox redteam all --root /mnt/image -k ./case-2026-01      # fine
```

### A fleet at once, and the ports TCP cannot see

```sh
# fifty hosts, sixteen at a time; the merge is in target order, not race order
busybox redteam all --targets fleet.txt -j 16 -F sarif -o fleet.sarif

# what is open over UDP, asked in its own protocol
busybox redteam expose --hosts 10.0.0.0/24 -P udp:53,udp:161,udp:123 --only expose
#   NET-DNS-OPEN-RESOLVER   a resolver that recurses: amplifier + egress bypass
#   NET-SNMP-PUBLIC         SNMP answers "public"
#   NET-UDP-OPEN            something answered; UDP has no handshake to prove it

# a re-audit that reports regressions, not only new findings
busybox redteam config -Q last-week.json --fail-on new

# why does my pack check not fire?
busybox redteam -l -w /srv/packs/acme.rule -i ACME-KUBELET-ANON -V p=/etc/kubelet.conf
```

### What listens here, and who got here first

```sh
# listeners with their owning binary, from /proc, no tools needed
busybox redteam net
#   NET-LISTEN            any:22 uid=0 pid=1 (sshd)
#   NET-LISTEN-ANY        any:6379 uid=0 pid=812 (redis-server)   <- sensitive + all interfaces
#   NET-UNOWNED-LISTENER  /opt/agent/beacon                        <- no package owns it

# did someone log in before me?
busybox redteam logs
#   LOG-SSH-ACCEPTED      "3 accepted key login(s): alice from 10.0.0.5 (2), bob from 10.9.9.9 (1)"
#   LOG-AUTH-FAIL-SPIKE   "25 failures, sources: 203.0.113.7 (25)"
#   LOG-USER-CREATED      "new user: name=backdoor, UID=0"         <- HIGH
#   LOG-EMPTY             an auth log that exists and is zero bytes

# verify the case directory was not edited after the fact
busybox redteam config -Q ./case/timeline.jsonl
#   CASE-CHAIN-OK  or  CASE-CHAIN-BROKEN (HIGH, with the line number)
```

### ssh, tmux, screen and the clipboard

```sh
# what kind of session is this? assertable, no guessing from $TERM
busybox term            # class, tty per fd, size, truecolor, osc52, ssh/tmux/screen
busybox term -J         # schema 1, for a test or an agent
busybox term -c         # just the class: none|dumb|xterm|screen|tmux|vt|other

# copy stdin to the clipboard of the terminal you are sitting at
cmd | busybox clip copy            # picks the channel by session shape
busybox clip copy < notes.txt      # same thing from a file
busybox clip copy-file notes.txt
busybox clip info                  # which backend, and why
busybox clip list                  # every backend and whether it is here

# pbcopy/pbpaste are aliases: a macOS script works over ssh unchanged
cmd | busybox pbcopy
busybox pbpaste > pasted.txt

# force a channel when you know better than the detection
cmd | busybox clip copy --via osc52                 # the escape, even locally
cmd | busybox clip copy --via osc52 --sel primary   # the primary selection
cmd | busybox clip copy --via tmux                  # the multiplexer's buffer
cmd | busybox clip copy -n                          # dry run: print the plan

# a pty that follows the pane, so a full-screen guest reflows on resize
busybox run -Y -- some-tui          # SIGWINCH is mirrored onto the guest
busybox run -Y --pty-size 120x40 -- some-tui        # or pin it
```

`clip copy` writes the escape to `/dev/tty`, never stdout, so
`something | busybox clip copy` leaves the pipe clean. Over ssh only OSC 52
crosses the wire; inside tmux the DCS wrapper (`ESC P tmux; … ESC \`) is used
because tmux drops a bare OSC 52; inside screen the register is used, and paste
there is `C-a ]` because screen cannot read a register back.

### One command, one directory, ready to hand over

```sh
# everything, plus the chains, plus the bundle a client can open
busybox redteam engage -k ./case-2026-01

ls ./case-2026-01
#   engagement.md        <- read this first: queues, act-now list, provenance
#   report.html .md .json .sarif .csv .txt
#   timeline.jsonl state.json receipt.json collected.json manifest.json
#   NNN-<ID>.txt  NNN-<artifact>   <- notes and artifacts, hashed

# gate CI on this week's queue rather than on a number you guessed
busybox redteam all --fail-on now          # anything scored 7.5+ or proven CRIT
busybox redteam all --fail-on week         # or worse than week
```

### Change over time, and a chain of custody

```sh
# first run: notes, artifacts, a state snapshot and a receipt in one directory
busybox redteam all -k ./case-2026-01

# later: did anything change here? (mode, content, additions, removals)
busybox redteam config -Q ./case-2026-01/state.json

# did the findings change? (the same flag, a different schema)
busybox redteam config -Q ./case-2026-01/report.json --fail-on new

# every run appends to the chain: prev = the previous run's hash
cat ./case-2026-01/receipt.json

# ten hosts, ten reports, one document for the client
printf 'report:web-1.json\nreport:db-1.json\n' > merge.txt
busybox redteam all --targets merge.txt -F sarif -o fleet.sarif

# everything except the slow module
busybox redteam all -m '!suid'
```

### A fleet, an image, and a picture

```sh
# scan other hosts through the same engine: the line names the transport
cat > hosts.txt <<'EOF'
ssh:deploy@web-1.corp
ssh:deploy@db-1.corp
exec:/usr/local/bin/bastion-scan db-2.corp
EOF
busybox redteam all --targets hosts.txt --scope 10.0.0.0/8 -F sarif -o fleet.sarif

# package age and provenance, with no chroot and no package manager running
busybox redteam packages --root /mnt/image
#   PKG-SUDO-CVE-2021-3156, PKG-OPENSSH-OLD, PKG-BASH-SHELLSHOCK,
#   PKG-DISTRO-EOL, PKG-OWNER, PKG-UNOWNED, PKG-RELEASE

# what did this run not check, and why
busybox redteam config -F json | jq '.coverage'

# the attack path as a graph
busybox redteam chains -F dot -o paths.dot && dot -Tsvg paths.dot > paths.svg
```

### Secrets, presence and containers

```sh
# what is already on this disk, redacted: a mask and a sha256 per match
busybox redteam harvest -k ./case -p

# what is already installed here: keys with command=, hooks, agents, cron
busybox redteam persist
busybox redteam persist --root /mnt/image -F table

# how far this container is from the host
busybox redteam container
#   CTR-RUNTIME, CTR-CAP-SYS-ADMIN, CTR-PRIVILEGED, CTR-MOUNT-DOCKER-SOCK,
#   CTR-MOUNT-ROOT-RW, CTR-PID1-ENVIRON, CTR-SECCOMP-OFF, CTR-DEV-KMSG

# one run over a directory of mounted images, findings labelled per image
busybox redteam config --root /mnt/img-a,/mnt/img-b -F json -o fleet.json

# gate CI on what changed since last week, not on what was always there
busybox redteam all -Q last-week.json --fail-on new
```

`harvest` never prints the secret: evidence carries the path, the line, the
first and last four characters and the first 16 hex digits of the SHA-256 of the
match, so two reports can be correlated without a credential entering a ticket.

### Packs, reports and engagement plumbing

```sh
# a team's own checks, in the same file you review in a PR: one block per check
busybox redteam -l -w /srv/packs                      # what would run here
busybox redteam config -w /srv/packs --tags k8s -p     # only the k8s rules, proven
busybox redteam config -w /srv/packs --ids 'ACME-*' -x ACME-KNOWN -n   # dry run

# machine food: SARIF for code scanning, JUnit for CI, CSV for a spreadsheet
busybox redteam all -F sarif -o rt.sarif
busybox redteam privesc -F junit --fail-on high        # MED+ = failure, REFUTED = skipped

# a whole engagement in one file, so two runs are the same run
busybox redteam -c team.ini -C lab                     # [lab]: modules, tags, format, prove

# targets with tags, a scope nobody may leave, and a deny list that always wins
busybox redteam expose --targets hosts.txt --scope 10.0.0.0/8 --deny 10.9.9.0/24
printf 'unix:/var/run/docker.sock #local\n' | busybox redteam expose --targets -

# evidence per finding + a manifest, and chains as a plan a human runs
busybox redteam all --evidence ./ev -B chains.sh -b sh
```

### Raw capability: hardening, plugins, case files, parallel sweeps

```sh
# the roots of root: PAM/polkit/ld.so/cron/apt/systemd hooks, sysctls, TCC, SIP
busybox redteam harden -p
busybox redteam harden --root /mnt/image -F sarif -o harden.sarif

# any program can feed findings: one JSON object per line
printf '%s\n' '{"id":"ACME-1","severity":"high","state":"proven","category":"privesc/acme",
  "artifact":"/etc/x","title":"our own check"}' > /dev/null
busybox redteam all --plugin "acme=/srv/checks/acme.sh" -F json

# your report shape
busybox redteam all -M report.tpl        # {{host}} {{#findings}}{{id}} {{score}}{{/findings}}

# re-audit after remediation: what is new, what got fixed
busybox redteam all -J -o before.json && deploy && busybox redteam all -Q before.json

# one case directory, artifacts included and hashed; 16 connects in flight
busybox redteam all -k ./case -p
busybox redteam expose --targets hosts.txt -P web,k8s -j 16 --rate 200

# gate CI on the number, not the label
busybox redteam harden --fail-on score:9
```

`harden` covers `ld.so.preload`, `ld.so.conf.d`, `/etc/environment`, `profile.d`,
`rc.local`, PAM (`pam_permit.so` in `common-auth`/`system-auth`/`sudo`), polkit
`rules.d`, sudo timestamps, `logrotate.d`, `apt.conf.d`, `modprobe.d`, cron
spool, `systemd/system`, `LaunchDaemons`, `periodic/daily`, `hosts`,
`resolv.conf`, `ssh_config`, `gitconfig`, `rsyslog.conf`, root's home and
`authorized_keys`, eight kernel/fs sysctls, macOS TCC and `csrutil`/`spctl`.

A pack block is `check <id>` with `title/category/severity/tags/cwe/attck/platform`,
`when` preconditions, evidence matchers (`exists`, `mode`, `owner`, `read`,
`contains`, `regex`, `env`, `cmd`, `unix`, `tcp`, `glob`, `not`), `prove` steps and
a `hint`. A rule whose `when` is false records nothing; a rule whose evidence
matcher fails records `REFUTED`; `-p` upgrades it to `PROVEN`. A rule that runs a
command is withheld — and says so — unless `--allow-exec` is given.

What it looks for, by module: `recon` (identity, container markers, kernel,
tooling), `users` (uid-0 duplicates, empty password fields, readable hashes),
`groups` (docker/lxd/disk/shadow/wheel membership), `kernel` (Dirty Pipe, Dirty
COW, nf_tables, netfilter — matched against `uname -r` and flagged as candidates
because distros backport), `suid` (SUID/SGID walk with an escape table, and
`-p` actually runs `sh -p -c 'echo RT_UID=$(id -u)'`), `caps` (decodes
`security.capability` xattrs), `sudo` (sudoers rules, `sudo -n -l`, and the
CVE-2019-14287 / 2021-3156 / 2023-22809 ranges), `pkexec` (PwnKit range),
`cron` and `units` and `launchd` (a root job that runs a file you can write),
`path` (writable PATH entries that are not yours), `perms` (passwd, shadow,
sudoers, pam, ld.so, rc.local, profile, unit directories), `sockets`
(docker/podman/containerd), `nfs` (no_root_squash, insecure, world-open),
`ssh` (sshd switches, host keys, private-key modes, writable authorized_keys),
`secrets` (environment names, credential files, k8s service-account tokens),
`services` (redis, docker TCP, elasticsearch, mongodb, vsftpd, samba, kubelet,
pg_hba), `mounts` (weak tmp mounts, cgroup `release_agent`, writable
`core_pattern`), `cloud` (metadata service from inside), `windows` (token
privileges, AlwaysInstallElevated, autologon, cmdkey, unquoted service paths),
`expose` (connect scan plus redis/memcached/elastic/docker/etcd/consul
handshakes, web `.git`/`.env`/actuator probes with `-D`).

`-p` never persists and never writes outside its own workdir: it connects,
handshakes, opens `O_WRONLY` and closes, and reads the euid the kernel handed
back. Findings carry `state=OPEN` (found), `CONFIRMED` (misconfiguration read
back), `PROVEN` (payload half executed and the privileged result observed) or
`REFUTED` (looked real, the check said no).

## 12. Defensive posture engine (`blueteam`)

The mirror of `redteam`: same engine, same output format, opposite direction. Every
control carries `mirrors=<redteam id>`, so one document answers both halves of an
engagement — what breaks in, and whether this box would have noticed and closed it.

```sh
# the control suite: sysctl, accounts, perms, SUID, caps, sshd, logging, listeners,
# containers, persistence, IOC, LSM
busybox blueteam audit

# only the controls that can be violated by what `redteam` proves
busybox blueteam audit --only suid,accounts,sshd -p

# record a baseline, then prove nothing drifted (files+sha, modes, sysctls, listeners)
busybox blueteam baseline -b /var/lib/blueteam/host.baseline
busybox blueteam verify   -b /var/lib/blueteam/host.baseline   # exit 3 on drift

# hunt what the red-team chains leave behind: /tmp/.x, /tmp/.s, sudoers drop-ins,
# LD_PRELOAD in /etc/environment, a writable authorized_keys
busybox blueteam ioc

# a remediation script you review before running it as root
busybox blueteam harden -s med -o /root/fix-$(hostname).sh

# expected services, so anything else that starts listening is a finding
busybox blueteam audit --allow-ports 22,80,443 --fail-on high

# machine output for a daily cron gate
busybox blueteam audit -J | jq -r '.controls[] | select(.state!="PASS") | "\(.ctl) \(.state) \(.artifact)"'
busybox blueteam audit -F ndjson --fail-on crit   # exit 3 only for critical failures

# the document an auditor reads: markdown by default, -F html for a browser
busybox blueteam report -o defence-report.md
busybox blueteam report -F html -o defence-report.html

# accepted risks stay visible but stop paging: WAIVED, not silenced
busybox blueteam audit -w CTL-AUTO-UPDATES,CTL-FIM
printf 'CTL-SSH-PASSWORD\trisk accepted, ticket OPS-17\n' > /etc/blueteam.waivers
busybox blueteam audit --waivers /etc/blueteam.waivers

# compare two hosts' baselines offline, or the same host across a change window
busybox blueteam diff old.base new.base      # exit 3 on any difference
```

Every run scores itself: a **hardening index** (0-100, weighted by the nominal
severity of each control, over the controls that could actually be evaluated) and a
**coverage** figure (how many controls were not `UNKNOWN`). Both appear in the text
header, the JSON (`index`, `coverage`) and the report, because "42 passed" says
nothing without "out of how many, and how much of the host did you see".

```sh
# audit against a framework: only controls that carry a reference for it
busybox blueteam audit --profile cis      # CIS-* refs
busybox blueteam audit --profile nist     # NIST-*
busybox blueteam audit --profile pci      # PCI-*
# every control prints its refs (CIS-5.4.1,NIST-AC-6,...) and the redteam id

# a tamper-evident baseline: sign it, verify the MAC before trusting it
busybox blueteam baseline -b host.base --sign "$(cat /etc/blueteam.key)"
busybox blueteam verify   -b host.base --key  "$(cat /etc/blueteam.key)"
#   -> CTL-BASELINE-TAMPERED PASS/FAIL, CTL-BASELINE-HOST for a foreign file

# waivers expire: an acceptance with a date stops being an acceptance
printf 'CTL-AUTO-UPDATES until=2026-06-30 risk accepted, OPS-17\n' \
	> /etc/blueteam.waivers

# CI-native output, and evidence an auditor can file
busybox blueteam audit -F sarif -o blueteam.sarif
busybox blueteam audit --evidence /var/log/blueteam/run-$(date +%F)

# teach the operator: what this control reads, why, which framework, which fix
busybox blueteam explain CTL-ASLR

# continuous: re-evaluate and print only what moved
busybox blueteam watch -i 60
```

**Coverage against your own red-team pack.** `redteam` accepts rule packs
(`check ID … end`), so `blueteam coverage PACK` parses one and answers, per check,
whether a control covers it:

```sh
busybox blueteam coverage /etc/redteam/pack.rules
#   ctl=CTL-COVERAGE-RULE   PASS SUID-EXEC   answered by CTL-SUID
#   ctl=CTL-COVERAGE-GAP    FAIL MYSTERY-CHECK   no blueteam control answers this check
#   ctl=CTL-COVERAGE-SUMMARY PASS 2/3 checks covered (66%)
```

That is the purple-team loop closed in one command: the pack says what will be tested,
and the gaps are the controls nobody wrote yet. Fleet runs now take the same safety
rails as `redteam`: `scope=` and `deny=` in the policy file decide which hosts may be
probed, and anything else is `CTL-FLEET-REFUSED` rather than a scan. `--evidence DIR`
also writes `manifest.json` — host, index, counts, and the SHA-256 of every evidence
file — so a collected directory can be handed over without trusting the courier.

**Counter-measures taken from `redteam`'s own vocabulary.** When `redteam` grew
container-isolation checks (`CTR-*`), unix-socket targets (`EXP-UNIX-*`) and 43
`HARDEN-*` hardening findings, `blueteam` gained the defensive twin of each family, so
the two tools disagree only when the host does:

| redteam finding | blueteam control | what it checks |
|---|---|---|
| `CTR-PRIVILEGED`, `CTR-CAP-*` | `CTL-CTR-PRIVILEGED`, `CTL-CTR-CAP` | `CapEff` from `/proc/self/status` — every capability, or just sys_admin/ptrace/module/dac_read_search |
| `CTR-SECCOMP-OFF` | `CTL-CTR-SECCOMP` | `Seccomp:` mode is non-zero |
| `CTR-MOUNT-*` | `CTL-CTR-MOUNT-SOCK`, `-HOSTPATH`, `-PROC` | `/proc/self/mountinfo`: runtime sockets, `/var/lib/{docker,kubelet}`, writable `/proc/sys` |
| `CTR-PID1-ENVIRON`, `CTR-DEV-KMSG` | `CTL-CTR-PID1-ENV`, `CTL-CTR-DEV` | credentials in pid 1's environment, writable `/dev/kmsg` |
| `EXP-UNIX-*` | `CTL-UNIX-SOCK`, `CTL-UNIX-SOCK-OPEN` | world-writable sockets in /run, /var/run, /tmp; `-p` proves one accepts a connection |
| `HARDEN-SIP`, `HARDEN-GATEKEEPER`, `HARDEN-TCC-*` | `CTL-SIP`, `CTL-GATEKEEPER`, `CTL-TCC` (+ `CTL-FILEVAULT`, `CTL-MAC-FIREWALL`) | macOS platform protections (status commands run under `-p`) |
| `HARDEN-HOSTS`, `-RESOLV`, `-LOGROTATE`, `-MODPROBE`, `-POLKIT-*`, `-APT-HOOK`, `-GITCONFIG` | `CTL-HOSTS-WRITABLE`, `CTL-RESOLV-WRITABLE`, `CTL-LOGROTATE-PERMS`, `CTL-MODPROBE-PERMS`, `CTL-POLKIT-PERMS`, `CTL-APT-HOOK-PERMS`, `CTL-GITCONFIG-PERMS` | the permission that turns each config into root execution |
| `HARDEN-PAM-DIR`, `-PROFILED`, `-ROOT-KEYS`, `-SSH-CONFIG`, `-PERIODIC` | `CTL-PAM-PERMS`, `CTL-PROFILED-PERMS`, `CTL-ROOT-KEYS`, `CTL-SSH-CONFIG-PERMS`, `CTL-PERIODIC-PERMS` | directory and private-key modes |

```sh
busybox blueteam audit --only containers,unixsock -p   # the CTR/EXP counter set
busybox blueteam audit --only platform -p              # SIP, Gatekeeper, FileVault, TCC
busybox blueteam audit --only perms | grep -c CIS      # the HARDEN-* permission mirrors
```

**Remediation that reports whether it worked.** `harden -x` now re-evaluates the same
modules after applying and says so per control: `CTL-FIX-VERIFIED` (`FAIL -> PASS after
the fix`), `CTL-FIX-INEFFECTIVE` (`still FAIL`, which means a configuration manager is
putting it back), or `CTL-FIX-UNVERIFIED`. A scanner that applies a fix and does not
re-check is asking to be trusted.

**Monitoring and package drift.** `-F prom` exposes a Prometheus scrape — the index,
the coverage, per-state and per-severity counts, and one `blueteam_control{ctl=…}`
series — so a dashboard can alert on an index drop instead of a report nobody opens.
Baselines also record installed packages (dpkg and apk), so an install that nobody
announced is `CTL-DRIFT-NEW` with the package named. `-p` additionally asks sudo for
its *effective* policy (`sudo -n -l`) instead of trusting the file.

```sh
busybox blueteam audit -F prom | curl --data-binary @- http://pushgateway/metrics/job/blueteam
busybox blueteam baseline -b host.base          # now includes p:/var/lib/dpkg/status
busybox blueteam harden -x -M ledger            # applies, then proves the change
```

**Assertions, a spreadsheet, and a fleet view.** A policy file can now carry
`require=` — controls that *must* be PASS — so a host fails the run for breaking a
promise even when the index looks fine; `-F csv` produces the row-per-control sheet an
audit spreadsheet wants; and `fleet HOSTS` runs the audit over ssh on a comma-separated
list and reduces each host to one line (failures, unknowns, index), using the
`BatchMode` client so nothing ever waits for a password:

```sh
# assertions in the policy file
printf 'require=CTL-SSH-ROOT,CTL-PERM-PASSWD\n' >> /etc/blueteam.policy
busybox blueteam audit --policy /etc/blueteam.policy     # CTL-REQUIRED CRIT on a miss

busybox blueteam audit -F csv -o controls.csv            # one row per control
busybox blueteam fleet web01,web02,db01                  # one line per host

# map/aggregate the fleet machine-readably
busybox blueteam fleet web01,web02 -J | jq -r '.controls[] | select(.category=="fleet") | "\(.artifact) \(.evidence)"'
```

**Content, not just configuration.** `CTL-IOC-EXEC-TMP` reports anything executable
sitting in `/tmp`, `/var/tmp` or `/dev/shm` (an ELF there is CRIT, a script MED, and
dotfiles are included because a dropper is usually named `.x`); with `-D`,
`CTL-IOC-SHELL` reads served files under the document roots and flags webshell
markers (`eval($_, base64_decode(, system($_, …`). Homes are checked for
world-readability (`CTL-HOME-PERMS`), PATH directories for executable files anyone can
write (`CTL-PATH-BIN-WRITABLE`), `sudoers` for `Defaults !authenticate`
(`CTL-SUDO-NOAUTH`, CRIT), `/etc/passwd` against `/etc/shadow` for half-edited
accounts, and `/etc/ld.so.conf.d` for writability.

Drift noise is controlled in the policy file rather than a new flag, because the
getopt bit field is full at 32 options:

```
# /etc/blueteam.policy
ignore=/tmp/bb-,/var/log/lastlog    # paths excluded from verify and diff
CTL-AUTO-UPDATES until=2026-06-30 risk accepted, OPS-17
```

**Proof, not inference, where the kernel can answer.** `-p` now asks the kernel
directly: it tries `open(O_WRONLY)` on `/etc/passwd` and `/etc/shadow` and reports
`CTL-PROVE-WRITABLE` with the errno it got (a successful open is the finding, and the
file is closed unused), runs `sshd -t` so a syntax error is caught before someone
restarts the daemon, and maps every listening socket back through `/proc/*/fd` to the
binary that owns it — a daemon serving from a world-writable directory, or from a
deleted binary, is `CTL-LISTEN-BIN`.

```sh
busybox blueteam audit -p                     # proofs + sshd -t + listener binaries
busybox blueteam audit --only network -p      # which binary owns each listener
busybox blueteam audit --only authlog         # CTL-AUTH-UNBLOCKED when brute force
                                              # meets no fail2ban/sshguard/crowdsec
busybox blueteam audit --only logging         # CTL-AUDITLOG-PERMS on the audit trail
```

**Live signals and an attested report.** `authlog` reads what happened in the last
24 hours — failed and accepted logins, sudo commands — so a brute force is visible in
the same run as the configuration; `hashes` grades every `/etc/shadow` hash (DES is
CRIT, MD5 HIGH); `legacy` catches telnet/rsh/rlogin/tftp units before a scanner does.
A report can now be signed and later attested, so "this JSON came from that host" is
checkable rather than assumed:

```sh
busybox blueteam audit -J -o run.json -R "$KEY"    # run.json + run.json.hmac
busybox blueteam attest run.json --key "$KEY"       # exit 3 if either was edited

busybox blueteam audit --only authlog   # CTL-AUTH-FAILURES: 24h of failed/accepted logins
busybox blueteam audit --only hashes    # CTL-SHADOW-HASH: DES/CRIT, MD5/HIGH
busybox blueteam audit --only legacy    # CTL-SVC-LEGACY: telnet, rsh, tftp, chargen
```

**Two more domains, and two gates that make a report trustworthy.** Web servers
(`webserver`: nginx/apache `server_tokens`, `autoindex`, `ssl_protocols`,
`TraceEnable`, `ServerSignature`) and local databases (`databases`:
`skip-grant-tables`, bind addresses, `local_infile`, redis `requirepass`/bind/
protected-mode, mongod auth, `pg_hba` trust). Baselines can now hash a whole tree,
per-category scores show *where* the index is low, and two gates stop the two ways a
scan lies — by seeing too little, or by comparing against a stale reference:

```sh
# a new file under /etc/ssh is drift, not a blind spot
busybox blueteam baseline -b host.base -I /etc/ssh
busybox blueteam verify   -b host.base -I /etc/ssh

# refuse to call it a pass when most controls were UNKNOWN
busybox blueteam audit -V 80

# refuse to compare against a baseline older than the change window
busybox blueteam verify -b host.base -A 30
```

**Audit depth that usually needs another product.** The suite now reads certificate
validity straight out of the DER (no CA tooling needed), scores audit-rule coverage
against the families an auditor asks for, checks the sudo defaults that stop TTY
hijacking, and looks at who is allowed to schedule work at all:

```sh
busybox blueteam audit --only certs        # CTL-CERT-EXPIRED / -EXPIRING from the PEM
busybox blueteam audit --only auditrules   # CTL-AUDIT-RULES: which watch families exist
busybox blueteam audit --only sudopolicy   # use_pty, env_reset, timestamp_timeout
busybox blueteam audit --only schedule     # cron.allow / at.allow
```

`CTL-CERT-EXPIRING` fires inside 30 days, `CTL-CERT-EXPIRED` immediately after.
`CTL-AUDIT-RULES` names the missing families (`identity files`, `sudoers`, `execve`,
…), `CTL-LOG-RETAIN` reads `num_logs`/`max_log_file`, `CTL-SUDO-USE-PTY` is the
CVE-2021-3156 mitigation a defaults line away, and `CTL-KTAINT` reports a tainted
kernel as what it is: a host whose integrity assumptions no longer hold.

**It can also close what it finds.** `harden -x` applies the two families of fix
that are reversible from a single recorded value — a `chmod` on a file and a
`sysctl -w` — and records each one in a ledger; `harden -u` replays that ledger in
reverse. Everything else in a `fix:` line stays advice and is never executed.

```sh
busybox blueteam harden -x -M /var/lib/blueteam/fixes.ledger   # apply, with an undo record
busybox blueteam harden -u -M /var/lib/blueteam/fixes.ledger   # put the modes back
busybox blueteam harden                                        # print the script instead
```

The suite grew six controls that the usual host-hardening tools leave to a separate
package: `CTL-MOUNT-FLAGS` and `CTL-TMP-STICKY` (nosuid/nodev/noexec on /tmp, /var/tmp,
/dev/shm; the sticky bit), `CTL-LISTEN-PUBLIC` (a service bound to `0.0.0.0`),
`CTL-IOC-DELETED-EXE` (a process whose binary is `(deleted)` — the oldest rootkit tell
there is), `CTL-PW-QUALITY` / `CTL-LOCKOUT-PARAMS` / `CTL-SU-WHEEL` (pam_pwquality
minlen, `deny=`/`unlock_time=`, `pam_wheel` on su), `CTL-SSH-MAXAUTH` /
`CTL-SSH-GRACE` / `CTL-SSH-STARTUPS` (numeric sshd limits), and four more sysctls
(`kexec_load_disabled`, `io_uring_disabled`, `bpf_jit_harden`, plus the module-taint
pair).

Three more tools make it operable by a team rather than a person:

```sh
# CIS-style levels: 1 = baseline every host meets, 2 = strict hardened build
busybox blueteam audit --level 1

# one policy file: tune severity, move a control between levels, accept risk
cat > /etc/blueteam.policy <<'EOF'
CTL-PERM-          severity=high          # group of controls
CTL-SSH-ROOT       level=2                # belongs to the strict set
CTL-AUTO-UPDATES   until=2026-06-30 risk accepted, OPS-17
CTL-EXPERIMENTAL-  disable                # not applicable here
EOF
busybox blueteam audit --policy /etc/blueteam.policy

# state file: every control is marked new / same / fixed / regressed next run
busybox blueteam audit --state /var/lib/blueteam/state.tsv     # delta=new
busybox blueteam audit --state /var/lib/blueteam/state.tsv     # delta=same
busybox blueteam audit --state /var/lib/blueteam/state.tsv -q | grep delta=fixed
```

The report opens with the **top five risks** (severity order, `mirrors=` intact) so the
first screen is actionable, and the suite now also watches `time` (is the clock
synchronised — logs and TLS depend on it), `CTL-IOC-CRON` (a scheduled job that curls,
wgets, base64-decodes or `/dev/tcp`-executes), `CTL-SSH-WEAKKEY` (an `ssh-rsa` key in
any authorized_keys) and `CTL-SSH-ROOTKEY` (a root key with neither `from=` nor
`command=`).

Beyond the first 14 modules, the suite also evaluates `updates` (package-metadata
age, unattended security updates), `crypto` (weak sshd ciphers/MACs/KEX, OpenSSL
`SECLEVEL` policy) and `boot` (UEFI Secure Boot, kernel lockdown, module signature
enforcement). Baselines record six families: files with mode/uid/gid/sha256, the
setuid set, sysctls, listeners, enabled unit files (`e:` lines) and loaded kernel
modules (`k:` lines) — `verify` and `diff` both diff all six.

States are `PASS`, `FAIL`, `DRIFT` and `UNKNOWN` — `UNKNOWN` is used wherever the
control cannot be evaluated (no root, no auditd, `UsePAM` on macOS, an image without
procfs) rather than pretending it passed. `-p` proves a control the way `redteam -p`
proves an exploit: `sshd -T` for the effective sshd configuration, a read-back of
every sysctl, `rpm -Va`/`debsums -c` for package integrity.

The control ids are the redteam finding ids inverted: `CTL-SUID` mirrors `SUID-EXEC`,
`CTL-CAPS` mirrors `CAP-FILE`, `CTL-SUDO-NOPASSWD` mirrors `SUDO-NOPASSWD`,
`CTL-CRON-DIR` mirrors `CRON-DIR-WRITABLE`, `CTL-DOCKER-SOCK` mirrors
`CONTAINER-SOCKET`, `CTL-SSH-ROOT` mirrors `SSHD-ROOT-LOGIN`, and `CTL-IOC-*` name
the exact files the `chains` output tells an attacker to write.

---

## 13. 0.11.0 Additions: Global RGB, `tree` Modes, WireGuard `box`, `prof` v3, `strace`, `blueteam` v2 & Containers

### Global 24-bit RGB truecolor & rainbow formatting
```sh
# 24-bit RGB truecolor is automatic on TTYs across all tools (pipes & JSON stay raw)
busybox --color=rgb df -h                        # force 24-bit RGB even when piped
busybox --no-color ls -la                        # force plain output
BB_COLOR=16 busybox tree --net                   # downgrade to 16-color ANSI
NO_COLOR=1 busybox rg pattern src/               # standard NO_COLOR disable
```

### `tree` modes: procfs/deleted files, subnet scan, hardware/mounts, traceroute
```sh
# Processes, held open files, unlinked deleted files & deleted executables highlighted in red
busybox tree --proc --deleted
busybox tree --proc -J                           # structured JSON

# Subnet host & open/listening port tree, physical devices/drivers, mounts, tree traceroute
busybox tree --scan 192.168.1.0/24
busybox tree --net                               # rainbow MAC & IPv6 coloring
busybox tree --hw && busybox tree --mounts       # devices, drivers, addresses & mounts
busybox tree --trace google.com
```

### `box` isolation + WireGuard & HTTP proxy tunnel exec
```sh
# Read-only above trusted directory, read-write at/below it, isolated network
busybox box --ro-above "$PWD" --net=none -- ./script.sh

# Route a boxed command through a WireGuard peer or HTTP CONNECT proxy
busybox box --ro-above "$PWD" --wg peer.conf -- busybox tree --scan 10.200.0.0/24
busybox box --ro-above "$PWD" --http-proxy http://127.0.0.1:8080 -- busybox curl https://example.com
```

### Container networking, `strace`, `prof` v3 & `blueteam` v2
```sh
# Container stack & network debugging
busybox ss -tulpn && busybox conntrack && busybox netmap
busybox dnsq -t A example.com && busybox iperf -c 10.0.0.1
busybox ctraudit && busybox cgstat && busybox k8sprobe && busybox imds

# Cross-platform syscall tracer (Linux/Darwin/FreeBSD)
busybox strace -c -- busybox ls /tmp

# Industry-leading profiler (hardware IPC, process-tree stat, guard, HTML5 flame/pprof, multi-way bench)
busybox prof hw -- ./workload
busybox prof stat -T -F json -- make -j4
busybox prof guard --max-rss 512M -O breach.json -- ./service
busybox prof report -F html samples.folded > flame.html
busybox prof diff -M 10 base.folded head.folded
busybox prof bench 'cmd1' 'cmd2' 'cmd3'

# Blueteam v2: secrets, cloud/K8s, IOC hunt rules, HMAC-attested triage, interactive HTML SOC report
busybox blueteam audit --only secrets,cloud -F html -o soc.html
busybox blueteam hunt rules.ini /var/www
busybox blueteam triage -o /tmp/triage -R "$KEY"
busybox blueteam attest /tmp/triage/manifest.json --key "$KEY"
```

### Grammar sidecars & container recipes
```sh
# Override sidecar path on Linux (.so), macOS (.dylib), FreeBSD (.so), or Windows (.dll)
BB_GRAMMARS=/opt/busybox/lib/libbb_grammars.so busybox ast def src/main.c main

# Build and test FROM scratch (~19 MB), Alpine, and AlmaLinux 9 images
containers/build.sh --build
containers/test.sh
```
See [containers/README.md](../containers/README.md) for `FROM scratch`, `kubectl debug`, and `dial`/`catch` reverse-callback recipes.
