# FreeBSD 100% Cross-Platform Support Plan

## Goal
Bring **FreeBSD** (`freebsd-arm64` and `freebsd-amd64`) to **100% parity** with Darwin and Linux across:
1. **Full `busybox-static` build targets** (`./build.sh freebsd-arm64` and `./build.sh freebsd-amd64`) shipping all ~340 cross-platform applets (coreutils, `ash`/`bash`/`hush`, all 17 LLM dev tools, all agent ops, 10 embedded C engines, and FreeBSD-native system introspection tools).
2. **100% cross-platform `box` / `jail` / `ns` parity** on FreeBSD (`nullfs`/`tmpfs`/`--deny` filesystem isolation via `nmount(2)`, `vnet`, live `rctl(2)` resource limits, `KERN_PROC` jail `ps`/`stop`, live `box set` mutations, `--user`, and rootless `--persist` holder).

## Key Technical Advantage Already Verified
- `zig cc -target aarch64-freebsd` and `zig cc -target x86_64-freebsd` ship complete FreeBSD libc headers and cross-link clean FreeBSD ELF binaries directly from macOS/Linux (linking only base `libc.so.7`, with built-in `dlopen` for `libbb_grammars.so` when `TS_LAZY=1` or single-file when `TS_LAZY=0`) — **zero Docker and zero VM needed to build**.
- We can verify every compiled binary and kernel jail/mount/sysctl feature live inside a real **FreeBSD 15.1-RELEASE arm64 VM** via `limactl` (Apple Virtualization.framework, image already cached).

---

## Wave 1 — Cross-Compilation Targets & Vendor Libraries
- **`build.sh`:**
  - Add `freebsd-arm64` (`aarch64-freebsd.14`) and `freebsd-amd64` (`x86_64-freebsd.14`) targets.
  - Enable the complete cross-platform applet set matching Darwin (~340+ applets, including `CONFIG_BOX=y`, `WITH_RG_FD=1`, `WITH_LLM_TOOLS=1`, `WITH_GIT=1`, `CONFIG_BASH_IS_ASH=y`, unified Mbed TLS 3.6, `CONFIG_DIAL=y`, `CONFIG_CATCH=y`, security hardening).
  - Add `prune/freebsd-off.txt` (disabling only Linux-kernel-only applets such as `modprobe`, `iproute` netlink, `mtd`/`i2c`/`ubi`, `sysvinit`, `unshare`/`nsenter`, `mkfs.*`).
- **`vendor/build-vendor.sh`:**
  - Add FreeBSD target detection (`*freebsd*`):
    - Lua 5.4 (`-DLUA_USE_POSIX -DLUA_USE_DLOPEN`, no `-ldl`), SQLite 3.49.1, zstd 1.5.7, PCRE2 10.45, libyaml, Mbed TLS 3.6.3, jq 1.7.1, libgit2 1.9.7 (POSIX `st_mtim` + `arc4random_buf`/`getentropy`), tree-sitter 0.25.3 (+53 grammars as `libbb_grammars.so` when `TS_LAZY=1` or static archive when `TS_LAZY=0`).

## Wave 2 — Core BSD Portability Layer (`include/`, `libbb/`, `shell/`, `coreutils/`, `miscutils/`)
Extend the existing `__APPLE__` BSD portability layer cleanly to `__FreeBSD__`:
- **`include/platform.h`, `include/libbb.h`, `include/sysinfo_compat.h`:**
  - FreeBSD `sysinfo()` via `sysctl` (`hw.physmem`, `vm.stats.vm.*`, `kern.boottime`, `vm.loadavg`).
  - Avoid redeclaring functions native to FreeBSD 13+ (`strchrnul`, `mempcpy`), use `<sys/types.h>` for `major`/`minor`/`makedev`, POSIX `st_mtim`.
- **`libbb/appletlib.c`:** `--caps` emits `platform=freebsd`.
- **`libbb/vfork_daemon_rexec.c`, `libbb/xfuncs_printf.c`, `shell/ash.c`, `libbb/ts_langs.c`:**
  - Self-executable discovery via `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, -1, ...)` so `ash` NOFORK self-exec and `../lib/libbb_grammars.so` lookup work natively with zero `/proc` dependency.
- **`libbb/bb_tls.c`:** Auto-discover FreeBSD system CA certificates (`/etc/ssl/cert.pem`, `/usr/local/share/certs/ca-root-nss.crt`, `/usr/local/etc/ssl/cert.pem`) for `curl`, `wget`, `http`, `git`, `ssl_client`.
- **`libbb/hash_md5_sha.c`, `libbb/get_cpu_count.c`, `libbb/alloc_affinity.c`, `libbb/parwalk.c`:**
  - ARMv8 hardware SHA-256 detection on `freebsd-arm64` via `elf_aux_info(AT_HWCAP, ...)`; `sysconf(_SC_NPROCESSORS_ONLN)` / `hw.ncpu`; clean POSIX/cpuset affinity handling.
- **`libbb/mntent.c`, `libbb/find_mount_point.c`, `coreutils/df.c`, `coreutils/stat.c`, `coreutils/uname.c`:**
  - Share `getmntinfo(3)` / `struct statfs` BSD path cleanly.
- **`coreutils/run.c`, `miscutils/job.c`, `miscutils/fswatch.c`, `miscutils/doctor.c`, `miscutils/just_applet.c`, `miscutils/git_applet.c`:**
  - Share native `kqueue(2)` (`EVFILT_PROC`/`EVFILT_VNODE`/`EVFILT_READ`) and `posix_spawn(3)` fast paths on FreeBSD (guarding Apple-only Mach/IOKit/proc_pidinfo calls cleanly).

## Wave 3 — FreeBSD Native System & Introspection Applets (`procps/`, `networking/`, `util-linux/`)
Ensure every common system applet has a genuine FreeBSD kernel backend (no broken Linux `/proc` stubs):
- **Process inspection (`libbb/procps.c`, `ps`, `pgrep`, `pidof`, `top`, `procinfo`, `lsof`, `fuser`, `pwdx`):**
  - `CTL_KERN / KERN_PROC / KERN_PROC_PROC` (`struct kinfo_proc`), `KERN_PROC_ARGS` (argv), `KERN_PROC_FILEDESC` (`struct kinfo_file` for open FDs and cwd).
- **Memory & CPU metrics (`free`, `vmstat`, `mpstat`, `uptime`, `iostat`):**
  - `vm.stats.vm.*` sysctls, `kern.cp_time` / `kern.cp_times`, `vm.loadavg`, `kern.boottime`.
- **Network sockets & interfaces (`ports`, `ifconfig`, `interface`, `route`, `ip`, `nslookup`, `ping`):**
  - `net.inet.tcp.pcblist` / `net.inet.udp.pcblist` + `KERN_PROC_FILEDESC` for `ports`; `getifaddrs(3)` + `PF_ROUTE`/`NET_RT_DUMP` for `ifconfig`/`route`/`ip`.
- **Storage & mounts (`mount`, `umount`, `lsblk`, `fdisk -l`):**
  - `getmntinfo(3)` / `nmount(2)` / `unmount(2)`; `kern.disks` + `DIOCGMEDIASIZE`/`DIOCGSECTORSIZE` (`<sys/disk.h>`).

## Wave 4 — 100% FreeBSD Feature Parity Inside `box` / `jail` / `ns` (`src/miscutils/box_bsd.c`)
Bring `box_bsd.c` to full feature parity with `box_linux.c` and `box_darwin.c`:
1. **Real filesystem isolation (`--rw`, `--ro`, `--deny`, `--tmpfs`, `--root`, `--strict-fs`):**
   - FreeBSD `nmount(2)` / `unmount(2)` helper:
     - When root and path rules are specified without a full chroot rootfs, construct a lightweight staged jail root (`<box_dir>/rootfs`) with read-only `nullfs` mounts for system dirs (`/bin`, `/sbin`, `/usr`, `/lib`, `/libexec`, `/etc`) + `devfs`, or overlay directly onto `--root`.
     - `--rw SRC[:DST]` → read-write `nullfs` mount.
     - `--ro SRC[:DST]` → `nullfs` mount with `MNT_RDONLY` (real kernel `EROFS` on write).
     - `--deny PATH` → masked with empty `0000`-mode `tmpfs` (dir) or empty read-only masked file (file) — zero secret leakage.
     - `--tmpfs DST` → real `tmpfs` mount (`size=64m`).
   - Persist mount list in `<box_dir>/mounts.list` and cleanly unmount in reverse order on `destroy` (and live mount/unmount on `box set --add-rw/--add-ro/--add-deny/--rm-path`).
2. **Full network modes (`--net=none|loopback|host|vnet`):**
   - `none` (`ip4=disable`, `ip6=disable`), `loopback` (`ip4.addr=127.0.0.1`), `host` (`ip4=inherit`, `ip6=inherit`), `vnet` (`vnet=new`).
   - Support changing `--net` via `box set` by recreating the jail cleanly when creation-only network params change (`applied: "recreated"`), while keeping live `JAIL_UPDATE` (`applied: "live"`) for hostname/mount/limit updates.
3. **Resource limits (`--mem`, `--pids`, `--cpus`, `--nofile`, `--cpu-sec`):**
   - `setrlimit` (`RLIMIT_NOFILE`, `RLIMIT_CPU`, `RLIMIT_AS`, `RLIMIT_NPROC`) everywhere.
   - Native FreeBSD `rctl_add_rule(2)` / `rctl_remove_rule(2)` when `kern.racct.enable == 1` (`memoryuse`, `maxproc`, `pcpu`), cleaned up on `destroy`.
4. **Live jail `ps`, `stop`, and `--user`:**
   - `box ps NAME` enumerates all live kernel processes with `ki_jid == spec->jid` via `KERN_PROC_PROC` (merged with tracked PIDs for rootless boxes).
   - `box stop NAME` signals all processes in `spec->jid` + tracked PIDs/PGIDs.
   - `box exec` honors `--user UID[:GID]` inside the jail.
   - Rootless non-root mode continues to work cleanly with `--persist` holder + honest enforcement reporting.

## Wave 5 — Full FreeBSD 15.1 VM Verification, Regressions & Patches
1. Build `./build.sh freebsd-arm64` and `./build.sh freebsd-amd64` (verify clean cross-compile & minimal ELF `NEEDED`).
2. Boot FreeBSD 15.1-RELEASE arm64 VM (`limactl`), copy `dist/freebsd-arm64/bin/busybox` (+ `libbb_grammars.so`), and run:
   - `tests/box-parity.sh --strict-enforce` (both root real-jail + nullfs/ro/deny/tmpfs/net/set AND non-root rootless holder)
   - `tests/llm-tools-parity.sh` (all 17 LLM tools + 53 tree-sitter languages)
   - `tests/muscle-memory-parity.sh`
   - `tests/security-adversarial.sh`
   - `tests/llm-workflow-e2e.sh`
   - FreeBSD native applet verification (`ps`, `top -bn1`, `free`, `df`, `mount`, `ifconfig`, `route`, `ports`, `procinfo`, `fswatch`, `run`, `job`, `uname`, `stat`, `lsblk`, `fdisk -l`).
3. Confirm zero regressions on `darwin-arm64` and `linux-arm64`.
4. Stop & delete temporary FreeBSD VM, emit clean numbered patches (`0119+`), and verify `patchcheck patches/*.patch` returns `bad=0`.
