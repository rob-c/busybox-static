# Plan: Uniform Cross-OS Namespace & Jail Tooling (`box` / `jail` / `ns`)

**Goal:** Add a single, cohesive, OS-neutral commandset to `busybox-static` — primary applet **`box`** with **`jail`** and **`ns`** aliases — that can **describe** existing namespaces/jails/sandboxes, **set up** isolated environments, **trivially alter** their filesystem/network/resource rules, **enter/run** commands inside them, and **tear them down** cleanly across **Linux**, **Darwin (macOS)**, and **BSD** (FreeBSD, OpenBSD, NetBSD).

### Core Invariants
- **GPLv2-only**, **zero new external dependencies**
- **1-dylib Darwin** (`/usr/lib/libSystem.B.dylib` only — macOS Seatbelt APIs `sandbox_init_with_parameters`, `sandbox_check`, `sandbox_free_error`, and `proc_pidinfo` all live inside `libSystem.B.dylib`, zero spawning of `/usr/bin/sandbox-exec`)
- **`0 NEEDED` static musl Linux** (direct kernel syscalls: `unshare(2)`, `setns(2)`, `mount(2)`, `umount2(2)`, `pivot_root(2)`, `prctl(2)`, `/proc`, cgroup v2)
- **First-class BSD backend** (`#ifdef __FreeBSD__` real `jail_set(2)`/`jail_get(2)`/`jail_attach(2)`/`jail_remove(2)` + `rctl`; `#ifdef __OpenBSD__` `unveil(2)` + `pledge(2)`; `#ifdef __NetBSD__` `chroot(2)` + `setrlimit(2)`)
- **Zero fake security theater:** every OS enforces what its kernel genuinely provides and explicitly reports `"enforcement"` & `"unsupported"` fields in `describe` / `create` / `set` (never silently pretending a Darwin Seatbelt profile is a PID namespace)
- **Hardened from day 1:** UID-scoped private state root (`$TMPDIR/busybox-box-<uid>` or `/tmp/busybox-box-<uid>`), `lstat()` owner/mode validation, strict `[A-Za-z0-9_-]+` box names, `O_NOFOLLOW` artifact writes, SBPL path escaping, and unmount-before-cleanup teardown

> **Patch numbering:** `0001`–`0111` are landed. Target patches start at `0112` (renumber on landing if concurrent patches claim slots).
> **Landed (2026-12-15):** `box` shipped as `0115`–`0118` (core CLI, Darwin seatbelt, Linux namespace, BSD jail backends). The series is now `0001`–`0145`, so nothing here is still a target.

---

## 1. Uniform Commandset (`box` | `jail` | `ns`)

All three applet names (`box`, `jail`, `ns`) dispatch to `box_main()`. Global flags `-D/--dir ROOT` (state directory override) and `-F/--format text|json` (or `--json`, schema=1) work identically on every subcommand.

```text
Usage: box [-D ROOT] [--json] SUBCMD [ARGS...]
Aliases: jail, ns

Inspect / Describe:
  box describe [--host | NAME | PID]     Describe host isolation caps, a box, or any running PID
  box list                               List all managed boxes (plus host jails/namespaces with --all)
  box ps NAME                            List live processes running inside box NAME
  box export NAME                        Print portable JSON spec for box NAME
  box diff NAME1 NAME2                   Show policy/spec differences between two boxes

Setup / Alter / Run / Teardown:
  box create NAME [POLICY_FLAGS]         Create a named persistent box (or `-f spec.json`)
  box set NAME [ALTER_FLAGS]             Alter an existing box's policy, mounts, network, or limits
  box exec NAME [--cwd DIR] [--env K=V] -- CMD [ARGS...]
                                         Run CMD inside an existing box
  box run [POLICY_FLAGS] -- CMD [ARGS...]
                                         Ephemeral one-shot: create -> exec -> destroy automatically
  box stop NAME [--signal SIG]           Stop all live processes in NAME (keep spec/state)
  box destroy NAME [--force]             Stop processes, clean kernel objects/mounts, remove state
```

### Policy & Alteration Flags (Identical Across Linux, Darwin, BSD)

| Category | `create` / `run` flags | `set` trivial alteration flags | Semantics |
|---|---|---|---|
| **Filesystem** | `--root DIR`, `--rw SRC[:DST]`, `--ro SRC[:DST]`, `--deny PATH`, `--tmpfs DST` | `--root DIR`, `--add-rw P`, `--add-ro P`, `--add-deny P`, `--rm-path P`, `--clear-paths` | Confine FS access; repeatable. On Linux/FreeBSD `SRC:DST` bind/nullfs-mounts into root; on Darwin/OpenBSD `PATH` adds Seatbelt/`unveil` allow/deny rules. |
| **Network** | `--net none\|loopback\|host\|vnet` | `--net none\|loopback\|host\|vnet` | Default `none`. `loopback` allows `127.0.0.1`/`::1` only; `host` shares host stack; `vnet` creates isolated netns/VNET (Linux/FreeBSD). |
| **Identity** | `--hostname NAME`, `--user UID[:GID]`, `--rootless` | `--hostname NAME`, `--user UID[:GID]` | UTS hostname (Linux/FreeBSD), UID/GID mapping or drop; `--rootless` auto-enables userns on Linux / Seatbelt on Darwin / `unveil` on OpenBSD. |
| **Namespaces (Linux)** | `--ns mnt,pid,net,uts,ipc,user,cgroup` | `--add-ns NS`, `--rm-ns NS` | Fine-grained Linux namespace selection (sensible default: `user,mnt,net,uts,ipc` rootless; adds `pid` on `run`/forked `exec`). Ignored with warning on Darwin/BSD. |
| **Resources** | `--mem BYTES`, `--cpus N`, `--pids N`, `--nofile N`, `--cpu-sec N` | `--mem BYTES`, `--cpus N`, `--pids N`, `--nofile N`, `--cpu-sec N` | Enforced via cgroups v2 (Linux when delegated/root) + `setrlimit(2)` (all OSes) + `rctl(2)` (FreeBSD when enabled). |
| **Environment** | `--env K=V`, `--clean-env`, `--cwd DIR` | `--env K=V`, `--unset-env K`, `--cwd DIR` | Clean or merged environment variables injected on `exec`/`run`. |
| **Spec / Lifecycle** | `-f FILE` (import JSON spec), `--persist` | `--reset` (reset to minimal defaults) | Reproducible declarative setup & instant reset. |

### Everyday Ergonomics Examples
```sh
# 1. Inspect host capabilities or any existing process/jail/namespace (works on all 3 OSes)
busybox box describe --host
busybox box describe $$
busybox jail list --all --json

# 2. Ephemeral one-shot isolated run (rootless on both Linux and macOS!)
busybox box run --net=none --ro /usr --rw "$PWD" --mem 512M -- make test

# 3. Named box: set up, tweak trivially, enter repeatedly, tear down in 1 line
busybox box create dev --net=none --rw ./work --ro ./fixtures --mem 1G
busybox box exec dev -- sh -c 'curl https://example.com'   # blocked by kernel!
busybox box set dev --net=loopback --add-ro ./extra        # trivial live alteration
busybox box describe dev                                   # inspect effective policy + kernel state
busybox box destroy dev                                    # kills procs, unmounts, removes state
```

---

## 2. Cross-OS Kernel Implementation Matrix

Every backend implements one clean vtable (`struct bb_box_ops`) in `include/bb_box.h`.

| Operation | **Linux (`box_linux.c`)** | **Darwin / macOS (`box_darwin.c`)** | **BSD (`box_bsd.c`)** |
|---|---|---|---|
| **Describe host (`--host`)** | Probe `/proc/self/ns/*`, unprivileged userns (`clone`/`unshare(CLONE_NEWUSER)` in probe child), cgroup v2 mount (`/sys/fs/cgroup/cgroup.controllers`), seccomp support | Probe `sandbox_check(getpid(), NULL, 0)`, `geteuid()==0` (for optional `chroot`), `libSystem` Seatbelt symbols, `getrlimit` ceilings | **FreeBSD:** `sysctl security.jail.jailed`, `security.jail.param.*`, `kern.racct.enable`, `jail_get(2)` count<br>**OpenBSD:** `unveil`/`pledge` availability, `rtable`<br>**NetBSD:** `chroot`/`setrlimit` caps |
| **Describe PID (`describe PID`)** | Read `/proc/<pid>/ns/*` symlink inodes (`mnt:[...]`, `net:[...]`, `pid:[...]`, `user:[...]`, `uts:[...]`, `ipc:[...]`, `cgroup:[...]`), compare against host PID 1 / self, parse `/proc/<pid>/status` (`Uid`, `NSpid`, `CapEff`, `Seccomp`, `NoNewPrivs`), `/proc/<pid>/cgroup`, `/proc/<pid>/root` | `sandbox_check(pid, NULL, 0)` (sandboxed yes/no), probe key operations (`network-outbound`, `network-inbound`, `file-write-data` on `/` & `$TMPDIR`, `process-exec`), `proc_pidinfo(PROC_PIDTBSDINFO)` (uid, gid, pgid, ppid), `proc_pidinfo(PROC_PIDVNODEPATHINFO)` (cwd/root) | **FreeBSD:** `kinfo_proc` → `ki_jid` + `jail_get(2)` params (`name`, `path`, `host.hostname`, `ip4.addr`, `vnet`, `allow.*`, `persist`)<br>**OpenBSD/NetBSD:** `kvm`/`sysctl(KERN_PROC)` uid/pgid/rtable/root |
| **List host (`list --all`)** | Managed boxes in `$ROOT` + unique non-init namespace sets discovered under `/proc/*/ns/*` | Managed boxes in `$ROOT` + active sandboxed processes summary (`proc_listallpids` + `sandbox_check`) | **FreeBSD:** managed boxes + all live kernel jails via `jail_get(2)` (`lastjid` iteration — full `jls` parity!) |
| **Create (`create NAME`)** | Create private `$ROOT/<name>/` (`spec.json`, `ns/`, `pids`). If `--persist` and privileged (or holder helper): spawn minimal idle `pause()` holder process in unshared namespaces (`user,mnt,net,uts,ipc`) and bind-mount `/proc/<holder>/ns/*` (or record `holder.pid` so `exec` calls `setns(2)` on `/proc/<holder>/ns/*` — works **rootless** without needing bind-mount privileges on nsfs!). Optional cgroup v2 subdir when writable. | Create private `$ROOT/<name>/` (`spec.json`, `policy.sb`, `pgids`). Generate hardened SBPL profile (`(version 1) (deny default) ...`) from spec. Zero background daemon needed. | **FreeBSD:** when root, call `jail_set(JAIL_CREATE)` with `name`, `path`, `host.hostname`, `persist`, `ip4`/`ip6`/`vnet` policy, save `jid` + `spec.json`; mount `nullfs` for `--ro`/`--rw` when `--root` is set.<br>**OpenBSD/NetBSD:** create private `$ROOT/<name>/` + `spec.json`. |
| **Alter (`set NAME`)** | Atomically rewrite `spec.json`. Apply **live** immediately where holder exists: `cgroup v2` (`memory.max`, `pids.max`, `cpu.max`), `uts` (`setns` + `sethostname`), `net` (`lo` up/down via netlink/ioctl), `mnt` (bind mount via `setns`). Report `"applied": "live"` vs `"next_exec"`. | Atomically rewrite `spec.json` and regenerate `policy.sb` via temp file + `rename()`. New `exec` calls immediately enforce the updated Seatbelt profile + rlimits + env. Report `"applied": "next_exec"`. | **FreeBSD:** call `jail_set(JAIL_UPDATE)` live for `host.hostname`, `ip4`/`ip6`, `allow.*`; update `rctl` rules if enabled; mount/unmount `nullfs`. Report `"applied": "live"`.<br>**OpenBSD/NetBSD:** atomic `spec.json` rewrite (`"next_exec"`). |
| **Exec / Run (`exec` / `run`)** | Enter holder namespaces via `setns(2)` (or `unshare(2)` for one-shot `run`, writing `/proc/self/uid_map` + `setgroups="deny"` + `gid_map` for rootless userns), apply bind mounts / `MS_RDONLY` remount / `pivot_root` or `chroot` when `--root` set, set `PR_SET_NO_NEW_PRIVS`, apply `setrlimit(2)` + cgroup attach, apply `--env`/`--cwd`, `execvp`. | Fork child in tracked process group (`setpgid`), apply `setrlimit(2)`, optional `chroot(2)` if root + `--root`, call `sandbox_init_with_parameters(sbpl, 0, params, &err)` in-process (zero subprocess!), apply `--env`/`--cwd`, `execvp`. Record child PGID in `$ROOT/<name>/pgids` and reap/clean on exit. | **FreeBSD:** `fork()` → `jail_attach(jid)` (or `jail_set(JAIL_CREATE\|JAIL_ATTACH)` for one-shot `run`) → `setrlimit` → `execvp`.<br>**OpenBSD:** `fork()` → apply `unveil(path, perms)` for every `--ro`/`--rw` + `unveil(NULL, NULL)` lock + `pledge(promises, execpromises)` → `setrlimit` → `execvp`.<br>**NetBSD:** `chroot` (if root) + `setrlimit` → `execvp`. |
| **Stop / Destroy (`stop` / `destroy`)** | Send `SIGTERM` → wait 500ms → `SIGKILL` to cgroup `cgroup.kill` / holder + all recorded PIDs/PGIDs. Unmount any bind/nsfs mounts (`MNT_DETACH` fallback) and **verify unmounted** before removing `$ROOT/<name>`. Remove cgroup dir. | Send `SIGTERM` → wait 500ms → `SIGKILL` to all tracked PGIDs in `$ROOT/<name>/pgids`. Delete `policy.sb`, `spec.json`, and `$ROOT/<name>`. | **FreeBSD:** `jail_remove(jid)` (kernel atomically kills all jailed processes and tears down VNET!), unmount `nullfs` entries, remove `$ROOT/<name>`.<br>**OpenBSD/NetBSD:** kill tracked PGIDs, remove `$ROOT/<name>`. |

### Honest Capability & Enforcement Reporting
Every `describe` / `create` / `set` output includes an explicit `enforcement` block so neither humans nor LLMs are misled by OS differences:
- **Linux (rootless):** `fs=bind-mount+userns`, `net=netns`, `pid=pidns(on run)`, `uts=utsns`, `limits=rlimit(+cgroupv2 if delegated)`
- **Darwin:** `fs=seatbelt-mac`, `net=seatbelt-mac`, `pid=pgid-only(no pidns)`, `uts=unsupported`, `limits=rlimit`
- **FreeBSD:** `fs=jail-chroot+nullfs`, `net=jail-ip|vnet`, `pid=jail`, `uts=jail-hostname`, `limits=rlimit(+rctl)`
- **OpenBSD:** `fs=unveil`, `net=pledge`, `pid=pgid-only`, `uts=unsupported`, `limits=rlimit`

---

## 3. Darwin Seatbelt SBPL Profile Generation Details

Because Darwin is a primary target alongside Linux, the generated SBPL profile must be **real, useful, and injection-proof**:

1. **Path escaping:** Every `--ro` / `--rw` / `--deny` / `--root` path is canonicalized (`realpath()` when it exists, or normalized parent + basename) and escaped (`\` → `\\`, `"` → `\"`, reject control chars `< 0x20` or `0x7f`) before emitting into SBPL.
2. **Baseline executable readability:** For binaries to start on macOS under `(deny default)`, the default profile allows read-only access to standard runtime paths (`/usr/lib`, `/usr/bin`, `/bin`, `/System/Library`, `/Library/Preferences`, `/dev/null`, `/dev/urandom`, `/dev/tty`, dyld shared cache, and the `busybox` binary path itself) plus `process-fork`, `process-exec`, `signal (target self)`, `sysctl-read`, and `mach-lookup` for minimal `libSystem` basics — while **denying all writes everywhere** except explicit `--rw` paths (and `/dev/null`), and **denying all reads** under explicit `--deny` paths (or strict read-allowlist mode when `--strict-fs` / `--root` is specified).
3. **Network modes:**
   - `--net=none`: `(deny network*)` (blocks TCP, UDP, DNS, and Unix sockets outside box — verified by `curl`/`nc` failing with `EPERM`).
   - `--net=loopback`: `(deny network*) (allow network* (local ip "localhost:*")) (allow network* (remote ip "localhost:*"))`.
   - `--net=host`: `(allow network*)`.
4. **Live inspection via `box describe NAME`:** Shows both the normalized spec AND the effective SBPL path/rules + any currently running child PIDs verified via `sandbox_check()`.

---

## 4. Module Architecture & Code Reuse

Keep the codebase clean, modular, and strictly zero-bloat (~1,100–1,300 LOC total across 5 files):

```text
src/include/bb_box.h          (~110 LOC)  Spec struct, enforcement enum, bb_box_ops vtable, shared helpers
src/miscutils/box_applet.c    (~420 LOC)  Kconfig/APPLET (box + jail + ns aliases), CLI parser, JSON spec
                                          load/save (reuses json_read.h & json_write.h!), UID-scoped private
                                          state dir, name validation, describe/list/diff/export/stop/destroy
src/miscutils/box_linux.c     (~340 LOC)  #ifdef __linux__: unshare/setns, rootless userns uid/gid_map,
                                          bind mounts & pivot_root/chroot, cgroup v2, /proc/<pid>/ns/* describe
src/miscutils/box_darwin.c    (~260 LOC)  #ifdef __APPLE__: SBPL generator & escaper, sandbox_init_with_parameters,
                                          sandbox_check + proc_pidinfo describe, setrlimit, PGID tracking
src/miscutils/box_bsd.c       (~220 LOC)  #if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__):
                                          FreeBSD jail_set/jail_get/jail_attach/jail_remove + nullfs;
                                          OpenBSD unveil/pledge; NetBSD chroot/rlimit
```

### Existing BusyBox Code Reused
- **JSON parsing & serialization:** `include/json_read.h` & `include/json_write.h` (already compiled in `libbb/`) — zero ad-hoc JSON parsing!
- **Private directory & ID hardening:** Reuse the exact `ensure_private_dir()` + `[A-Za-z0-9_-]+` + `O_NOFOLLOW` + atomic `mkstemp`/`rename` pattern established in `src/miscutils/job.c` and `src/coreutils/run.c` (`0082`).
- **Process introspection:** Reuse `proc_pidinfo` (Darwin) and `/proc/<pid>` parsing patterns from `src/procps/procinfo.c`.
- **Feature advertisement:** Add `"box"` (or `"box,jail,ns"`) to `busybox --caps` in `src/libbb/appletlib.c`.
- **Kbuild:** `lib-$(CONFIG_BOX) += box_applet.o box_linux.o box_darwin.o box_bsd.o` (each OS backend compiles to an empty translation unit on non-matching OSes — clean cross-compilation with zero Kbuild conditionals!).

---

## 5. Phased Implementation Waves

| Wave | Scope | Files | Est. LOC | Patch Target |
|---|---|---|---:|---|
| **Wave 1 — Core Framework & Spec Engine** | `bb_box.h`, `box_applet.c`: `box`/`jail`/`ns` applets, private UID-scoped state dir, JSON spec read/write/export/diff, CLI for all 10 subcommands (`describe`, `list`, `ps`, `export`, `diff`, `create`, `set`, `exec`, `run`, `stop`, `destroy`), `--json` schema=1, `--caps` hook, `build.sh` `CONFIG_BOX=y` | `include/bb_box.h`, `miscutils/box_applet.c`, `libbb/appletlib.c`, `build.sh` | ~530 | `0112` |
| **Wave 2 — Darwin Backend** | `box_darwin.c`: injection-safe SBPL profile generator, in-process `sandbox_init_with_parameters()`, `sandbox_check()` + `proc_pidinfo()` host/PID introspection, `setrlimit(2)`, optional root `chroot(2)`, PGID tracking & teardown | `miscutils/box_darwin.c` | ~260 | `0113` |
| **Wave 3 — Linux Backend** | `box_linux.c`: `/proc/<pid>/ns/*` + `/proc/<pid>/status` + cgroup v2 introspection, rootless `CLONE_NEWUSER` uid/gid mapping, persistent holder process + `setns(2)` entry, `--ro`/`--rw` bind mounts + `--root` (`pivot_root`/`chroot`), `net=none\|loopback\|host`, live `set` updates (cgroup/uts/mnt), clean unmount + teardown | `miscutils/box_linux.c` | ~340 | `0114` |
| **Wave 4 — BSD Backend & Hardening** | `box_bsd.c`: FreeBSD `jail_set`/`jail_get`/`jail_attach`/`jail_remove` + `jls`-style `list --all` + live `JAIL_UPDATE` + `nullfs`; OpenBSD `unveil`/`pledge`; NetBSD `chroot`/`rlimit`; cross-OS BSD compile check (zig cc `--target=x86_64-freebsd` or header audit) | `miscutils/box_bsd.c` | ~220 | `0115` |

---

## 6. Verification & Security Test Plan

1. **New unified test suite: `tests/box-parity.sh`** (runs the exact same commands on both Darwin and Linux musl!):
   - `box describe --host` & `box describe $$` (valid text + `--json` schema=1)
   - `box create` → `box describe` → `box list` → `box export` → `box diff` → `box destroy`
   - **Real kernel enforcement tests (not mocks!):**
     - `--net=none`: verify `busybox box exec b1 -- busybox nc -z -w 1 127.0.0.1 <port>` is **blocked by kernel** (`rc != 0`)
     - `box set b1 --net=loopback`: verify the **exact same command now succeeds** (`rc == 0`) against a loopback listener!
     - `--ro /path` & `--rw /work`: verify writing to `--rw` succeeds while writing to `--ro` or outside `--rw` is **blocked by kernel** (`EPERM` / `EROFS`)!
     - `box set b1 --add-rw /extra`: verify writing to `/extra` now succeeds!
     - `--deny /secret`: verify reading `/secret` is **blocked by kernel**!
     - `--mem` / `--nofile`: verify `setrlimit` / cgroup limits take effect inside `exec`!
     - `box run --net=none --rw "$TMP/w" -- ...`: verify ephemeral execution leaves **zero** boxes in `box list`!
     - `box stop` & `box destroy`: verify background sleepers spawned inside the box are cleanly killed and state directory is removed!
   - **Adversarial security tests:**
     - Box name traversal (`../evil`, `/tmp/evil`, `a/b`) rejected with exit `2`
     - Pre-planted symlink at state root or `policy.sb` rejected (`lstat` / `O_NOFOLLOW`)
     - SBPL injection attempt via `--rw '/tmp/foo") (allow network*) ("'` safely escaped (network remains denied!)
     - Aliases `busybox jail ...` and `busybox ns ...` produce identical behavior
2. **Cross-OS verification:**
   - **Darwin arm64:** `./build.sh darwin-arm64` → confirm **1 dylib** (`/usr/lib/libSystem.B.dylib`), run `tests/box-parity.sh` + full existing suites.
   - **Linux arm64 (musl static):** `./build.sh linux-arm64` → confirm `0 NEEDED` static ELF, run `tests/box-parity.sh` inside a Linux container (`docker run --rm --platform linux/arm64 ...`).
   - **BSD backend syntax/ABI check:** compile-check `box_bsd.c` against FreeBSD/OpenBSD headers (or verify all `#ifdef` guards and `jailparam`/`iovec` signatures cleanly).
3. **Patch integrity:** Verify `0112`–`0115` apply cleanly in a frozen tree and `busybox patchcheck patches/*.patch` reports `bad=0`.

---

## 7. Open Decisions Before Implementation

1. **Linux persistent box holder:** Rootless Linux cannot bind-mount `nsfs` files into `/tmp` without `CAP_SYS_ADMIN` in the initial mount namespace. The plan uses a tiny sleeping holder child (`holder.pid` inside `$ROOT/<name>/`) so `box exec NAME` calls `setns(2)` on `/proc/<holder>/ns/*` **completely rootless** (and tears down cleanly on `box destroy`). Confirm this matches your expectation.
2. **FreeBSD host build target:** Should we also add a `freebsd-amd64` / `freebsd-arm64` target stub to `build.sh` in Wave 4, or keep `box_bsd.c` compiled cleanly via `#ifdef __FreeBSD__`/`__OpenBSD__`/`__NetBSD__` for native BSD builds?
