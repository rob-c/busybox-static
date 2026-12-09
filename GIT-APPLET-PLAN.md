# Plan: Built-In `git` Applet (`libgit2`) and `bb.git` Lua Bindings in `busybox-static`

**Goal:** Add an opt-in, build-time-configurable **`CONFIG_GIT` (`git`)** applet and **`bb.git.*`** Lua bindings backed by statically vendored **`libgit2`** (pure C, GPLv2 + linking exception), reusing `busybox-static`'s already-embedded **Mbed TLS 3.6.3 LTS** and **PCRE2 10.45** — giving `FROM scratch` containers, minimal sandboxes, `ash` NOFORK scripts, and LLM coding agents fast, hermetic Git operations without shipping a standalone `git` + `libcurl` + `openssl` toolchain.

**Non-Goal (Explicit Scoping Invariant):** `busybox git` is **not** a blind drop-in replacement for `/usr/bin/git` on developer workstations. It covers the ~80–85% of LLM/CI Git invocations (read-only inspection, local repo manipulation, and HTTPS `clone`/`fetch`/`ls-remote`) with strict safety guardrails — and deliberately refuses or delegates (in proxy mode) operations requiring `.git/hooks/*`, GPG/SSH commit signing, SSH transport (`~/.ssh/config`, FIDO2, `ssh-agent`), credential helpers (`osxkeychain`, `gh auth git-credential`), LFS/smudge filters, interactive workflows (`rebase -i`, `add -p`), or reftable/SHA-256 repositories.

**Net Payoff:**
- **Hermetic Git in one binary:** Zero external packages in `FROM scratch` Linux containers (`0 NEEDED` static musl) and **zero additional dylibs on macOS** (preserves the 1-dylib `/usr/lib/libSystem.B.dylib` invariant — no `Security.framework`, no `libcurl`, no `libssh2`).
- **Low binary overhead:** **~1.0–1.5 MB stripped** added to the ~16 MB single-arch binary (~6–9% growth), thanks to existing `-ffunction-sections -fdata-sections` + `--gc-sections` / `-Wl,-dead_strip` and reuse of embedded Mbed TLS + PCRE2.
- **Native structured output & Lua integration:** First-class `--json` output on read commands plus `bb.git.*` inside `busybox lua` / `--server` (~35 µs/request coprocess), allowing an agent to run `status` + `diff` + `log` + tree-sitter `ast` in a single ~10 ms call with zero `fork()`/`execve()`.
- **100% GPLv2-only compatible:** `libgit2` (GPLv2 + linking exception) + bundled `xdiff` (GPLv2), `llhttp` (MIT), `zlib` (zlib license), `sha1dc` (MIT), wired to our already-vendored Mbed TLS 3.6.3 (selected under GPL-2.0-or-later) and PCRE2 10.45 (BSD-3-Clause).

---

## 1. Architecture & Dependency Reuse

`busybox-static` already vendors the two heaviest external libraries `libgit2` normally pulls in (TLS and PCRE2). We compile `libgit2` directly into `libbb_vendor.a` without CMake (matching the `pcre2`, `jq`, and `samurai` pattern in [vendor/build-vendor.sh](vendor/build-vendor.sh)).

```text
                    ┌─────────────────────────────────────────────────────┐
                    │       Existing busybox-static Vendor Stack          │
                    ├─────────────────────────────────────────────────────┤
                    │ vendor/mbedtls 3.6.3 LTS  ──► HTTPS/TLS + SHA-256   │
                    │ vendor/pcre2   10.45      ──► GIT_REGEX_PCRE2       │
                    │ vendor/lua     5.4.7      ──► bb.git.* bindings     │
                    └──────────────────┬──────────────────┬───────────────┘
                                       │                  │
                    ┌──────────────────▼──────────────────▼───────────────┐
                    │         vendor/libgit2 (v1.9.x, GPLv2+LE)           │
                    ├─────────────────────────────────────────────────────┤
                    │ src/libgit2/*.c        ODB, packfiles, index, refs, │
                    │                        status, diff, revwalk, merge,│
                    │                        blame, config, smart-HTTP    │
                    │ src/util/*.c           Alloc, str, futils, posix,   │
                    │                        mbedtls stream, sha1dc       │
                    │ deps/xdiff/*.c         Myers/patience/histogram diff│
                    │ deps/zlib/*.c          Deflate/inflate (zlib lic.)  │
                    │ deps/llhttp/*.c        HTTP/1.1 parser (MIT)        │
                    │ (NO libssh2, NO ntlmclient, NO iconv, NO curl,      │
                    │  NO SecureTransport, NO OpenSSL)                    │
                    └──────────────────┬──────────────────┬───────────────┘
                                       │                  │
                    ┌──────────────────▼──────┐ ┌─────────▼───────────────┐
                    │  miscutils/git_applet.c │ │  miscutils/lua_applet.c │
                    │  miscutils/git_*.c      │ │  bb.git.{status,diff,   │
                    │  CONFIG_GIT (`git`)     │ │   log,show,rev_parse,   │
                    │  • Human + `--json`     │ │   branch,blame,config}  │
                    │  • Safety guardrails    │ └─────────────────────────┘
                    │  • rc=2 on unsupported  │
                    └─────────────────────────┘
```

### 1.1 Hard Invariants Preserved

| Invariant | How It Is Preserved |
|---|---|
| **Linux static musl (`0 NEEDED`)** | Pure C compilation via `zig cc -target *-linux-musl`; `GIT_THREADS` disabled (single-threaded CLI, matching `SQLITE_THREADSAFE=0` and `ZSTD_MULTITHREAD=0`) or musl pthreads without dynamic deps. |
| **Darwin 1-dylib (`/usr/lib/libSystem.B.dylib`)** | **Explicitly disable** `GIT_HTTPS_SECURETRANSPORT`, `GIT_SHA1_COMMON_CRYPTO`, `GIT_USE_ICONV`, and `GIT_USE_GSSAPI`. Force `GIT_HTTPS_MBEDTLS=1`, `GIT_SHA1_COLLISIONDETECT=1`, `GIT_SHA256_MBEDTLS=1`, `GIT_REGEX_PCRE2=1`, `GIT_USE_ICONV=0`. Zero macOS frameworks linked. |
| **CA Certificate Trust (Darwin + Linux)** | On HTTPS init, call `git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, file, dir)` probing `GIT_SSL_CAINFO` → `SSL_CERT_FILE` → `/etc/ssl/cert.pem` → `/etc/ssl/certs/ca-certificates.crt` → `/etc/pki/tls/certs/ca-bundle.crt` (exact same probe order as `src/networking/http.c`). Respect `GIT_SSL_NO_VERIFY=1` / `http.sslVerify=false` only when explicitly configured. |
| **GPLv2-Only Provenance** | Every bundled file under `vendor/libgit2` audited against `vendor/libgit2/COPYING` and included in `vendor-src.tar.gz` during `pack-release.sh`. `deps/ntlmclient` and `deps/winhttp` are deleted during `fetch-vendor.sh`. |
| **Clean Patch Series** | All `src/` changes ship as numbered patches (`patches/0074+`) verified with `busybox patchcheck -d patches` (`bad=0`) and `./tests/patch-reconstruct.sh` (`files differing: 0`). |

---

## 2. Vendoring `libgit2` (`vendor/fetch-vendor.sh` & `vendor/build-vendor.sh`)

### 2.1 Pinned Upstream Version
- **Version:** `libgit2 v1.9.7` (latest `v1.9.x` security/maintenance release; stable 1.x API, SHA1DC default, Mbed TLS 3.6 compatible).
- **Source URL:** `https://github.com/libgit2/libgit2/archive/refs/tags/v1.9.7.tar.gz`
- **Stripped on extract (in `vendor/fetch-vendor.sh`):** Keep only `include/`, `src/libgit2/`, `src/util/`, `deps/xdiff/`, `deps/zlib/`, `deps/llhttp/`, and `COPYING`. Drop `tests/`, `fuzzers/`, `examples/`, `docs/`, `deps/pcre/`, `deps/ntlmclient/`, `deps/winhttp/`, `deps/chromium-zlib/`, `src/util/win32/`, and `src/libgit2/transports/ssh*`.

### 2.2 Static `git2_features.h` (No CMake in Build Loop)
Commit a small, audited `vendor/libgit2_features.h` (parallel to `vendor/jq/config.h` and `vendor/samurai/samu_ns.h`) generated once for POSIX Linux/Darwin and overridden per-target via `-D` where OS macros differ (`__APPLE__` vs `__linux__`):

```c
/* vendor/libgit2_features.h — static config for busybox-static (Linux musl + Darwin) */
#ifndef INCLUDE_features_h__
#define INCLUDE_features_h__

#define GIT_DEBUG_POOL 0
#define GIT_TRACE 0
/* Single-threaded CLI + Lua coprocess (matches SQLITE_THREADSAFE=0) */
/* #undef GIT_THREADS */

#define GIT_ARCH_64 1
#define GIT_USE_NSEC 1
#ifdef __APPLE__
# define GIT_USE_STAT_MTIMESPEC 1
# define GIT_USE_FUTIMENS 1
#else
# define GIT_USE_STAT_MTIM 1
# define GIT_USE_FUTIMENS 1
#endif
#define GIT_USE_QSORT_R 0
#define GIT_USE_ICONV 0

/* Regex: reuse already-vendored PCRE2 10.45 */
#define GIT_REGEX_PCRE2 1

/* Compression & HTTP: libgit2's bundled zlib + llhttp */
#define GIT_HTTPPARSER_BUILTIN 1

/* Hashing: collision-detecting SHA1DC (MIT) + Mbed TLS 3.6 SHA-256 */
#define GIT_SHA1_COLLISIONDETECT 1
#define GIT_SHA256_MBEDTLS 1

/* TLS / HTTPS: reuse already-vendored Mbed TLS 3.6.3 LTS */
#define GIT_HTTPS 1
#define GIT_HTTPS_MBEDTLS 1

/* Disabled to preserve 0-NEEDED static musl & 1-dylib Darwin */
/* #undef GIT_SSH */
/* #undef GIT_SSH_LIBSSH2 */
/* #undef GIT_AUTH_NTLM */
/* #undef GIT_AUTH_NEGOTIATE */
/* #undef GIT_HTTPS_SECURETRANSPORT */
/* #undef GIT_HTTPS_OPENSSL */

#endif
```

> **Note on Mbed TLS 3.6 + `libgit2`:** Check `src/util/streams/mbedtls.c` during bring-up; Mbed TLS 3.6 retains the `mbedtls_ssl_*` / `mbedtls_x509_*` APIs and requires `mbedtls_psa_crypto_init()` (or `MBEDTLS_PSA_CRYPTO_C` already active in `vendor/mbedtls`). Wire `-I"$VROOT/mbedtls/include" -I"$VROOT/pcre2/src" -DPCRE2_STATIC -DPCRE2_CODE_UNIT_WIDTH=8` when compiling `libgit2` objects in `vendor/build-vendor.sh`.

### 2.3 Build Flags & Kconfig (`build.sh`)
Follow the exact opt-in toggle pattern established by `WITH_RG_FD` and `WITH_LLM_TOOLS` in [build.sh](build.sh):

```sh
# Lightweight git applet (GIT-APPLET-PLAN.md).
#   WITH_GIT=0   build without libgit2 / CONFIG_GIT (~1.0–1.5 MB smaller)
#   WITH_GIT=1   vendor libgit2 and ship CONFIG_GIT + bb.git.* (default once Phase 1 passes parity)
WITH_GIT="${WITH_GIT:-1}"
if [[ "$WITH_GIT" == 1 ]]; then
	GIT_CONFIG=("CONFIG_GIT=y")
else
	GIT_CONFIG=("CONFIG_GIT=n")
fi
```
- When `WITH_GIT=1` and `vendor/libgit2/include/git2.h` exists:
  - `vendor/build-vendor.sh` compiles `libgit2` into `libbb_vendor.a` (parallelized across `$JOBS`, `-O2` or `-O3`, `-ffunction-sections -fdata-sections`).
  - `build.sh` appends `-DBB_VENDOR_LIBGIT2 -I$ROOT/vendor/libgit2/include` to `EXTRA_CFLAGS_VAL`.
- When `WITH_GIT=0`: `libgit2` is skipped from `libbb_vendor.a` so minimal/custom builds pay **0 KB**.

### 2.4 Estimated Binary Footprint Breakdown

| Component | Compiled `.o` (Archive) | Linked & Stripped (`--gc-sections` / `-dead_strip`) |
|---|---:|---:|
| `libgit2` core + `util` + `sha1dc` | ~2.1 MB | ~800–1,050 KB |
| `deps/xdiff` | ~90 KB | ~45 KB |
| `deps/zlib` (deflate + inflate) | ~120 KB | ~65 KB |
| `deps/llhttp` | ~60 KB | ~35 KB |
| `miscutils/git_*.c` CLI + JSON + `bb.git` | ~110 KB | ~70–95 KB |
| Additional Mbed TLS symbols pulled in (if any) | ~0–60 KB | ~0–40 KB |
| **Total net growth (single arch)** | **~2.5 MB** | **~1.0–1.3 MB** (~6–8% on 16 MB binary) |
| **Total net growth (`darwin-universal`)** | — | **~2.1–2.6 MB** |

*(Actual stripped size must be measured on both `linux-arm64` and `darwin-arm64` at the end of Wave 1 and recorded in `CHANGELOG.md`.)*

---

## 3. Subcommand & Flag Parity Matrix (Prioritized for LLM Dev Tasks)

### 3.1 Global Options (Before Subcommand)
Supported identically across all subcommands:
- `-C <path>` (repeatable; changes directory before repo discovery)
- `-c <name>=<value>` (repeatable; in-memory config override layered over repo/global config — critical for non-interactive `user.name`/`user.email` commits)
- `--git-dir=<path>`, `--work-tree=<path>`, `--bare`, `--no-pager` (always non-paged, accepted as no-op), `--paginate` (no-op on non-TTY)
- `--version` → `git version 2.47.0-busybox (libgit2 1.9.7; busybox-static <ver>)`
- `--help` / `-h`, plus `<subcmd> --help`
- **`--json`** (busybox extension; global or per-subcommand) → deterministic structured JSON output for read commands (`status`, `diff`, `log`, `show`, `branch`, `tag`, `rev-parse`, `blame`, `ls-files`, `remote`, `config`)
- Environment variables: `GIT_DIR`, `GIT_WORK_TREE`, `GIT_CEILING_DIRECTORIES`, `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_AUTHOR_DATE`, `GIT_COMMITTER_NAME`, `GIT_COMMITTER_EMAIL`, `GIT_COMMITTER_DATE`, `GIT_CONFIG_NOSYSTEM`, `GIT_CONFIG_GLOBAL`, `GIT_SSL_CAINFO`, `GIT_SSL_NO_VERIFY`, `NO_COLOR`.

### 3.2 Phase 1 — Read-Only Inspection (Covers ~75–85% of LLM Git Calls)

| Subcommand | Supported Flags & Forms | `libgit2` Primitives | `--json` Output |
|---|---|---|---|
| **`status`** | `-s`/`--short`, `-b`/`--branch`, `--porcelain[=v1\|v2]`, `-u[no\|normal\|all]`/`--untracked-files`, `--ignored[=traditional\|no\|matching]`, `-z`, `-- [pathspec...]` | `git_status_list_new` + `git_branch_upstream` + `git_graph_ahead_behind` | `{branch, oid, upstream, ahead, behind, staged[], unstaged[], untracked[], conflicted[]}` |
| **`diff`** | `--staged`/`--cached`, `<rev>`, `<rev1> <rev2>`, `<rev1>..<rev2>`, `<rev1>...<rev2>`, `--stat`, `--numstat`, `--shortstat`, `--name-only`, `--name-status`, `--summary`, `--check`, `--exit-code`/`--quiet`, `-U<n>`/`--unified=<n>`, `-w`/`--ignore-all-space`, `-b`/`--ignore-space-change`, `-M[n]`/`--find-renames`, `--no-index <p1> <p2>`, `--color[=never\|always\|auto]`, `-- [pathspec...]` | `git_diff_tree_to_index`, `git_diff_index_to_workdir`, `git_diff_tree_to_tree`, `git_diff_find_similar`, `git_diff_get_stats` | `{files:[{old_path, new_path, status, additions, deletions, binary, hunks:[...]}], stats:{...}}` |
| **`log`** | `-n <N>` / `-<N>` / `--max-count=<N>`, `--skip=<N>`, `--oneline`, `--format=<fmt>` / `--pretty=[oneline\|short\|medium\|full\|fuller\|raw\|format:...]`, `--stat`, `--name-only`, `--name-status`, `-p`/`--patch`, `--first-parent`, `--merges`/`--no-merges`, `--reverse`, `--all`, `--branches`, `--tags`, `--grep=<pat>` (PCRE2), `--author=<pat>`, `--since`/`--after`, `--until`/`--before`, `<rev>`, `<rev1>..<rev2>`, `-- [pathspec...]` | `git_revwalk_new` + `git_commit_lookup` + pathspec tree-diff filter | `[{oid, short_oid, parents[], author:{name,email,time}, committer:{...}, subject, body, files[]}]` |
| **`show`** | `<rev>`, `<rev>:<path>` (blob dump!), `--stat`, `--name-only`, `--name-status`, `--oneline`, `--format=...`, `--no-patch`/`-s`, `-p` | `git_revparse_single` (commit/tag/tree/blob) + `git_diff_tree_to_tree` | Commit/tag/tree object metadata + diff or blob info |
| **`rev-parse`** | `--abbrev-ref`, `--short[=N]`, `--verify`, `--quiet`/`-q`, `--show-toplevel`, `--show-prefix`, `--show-cdup`, `--git-dir`, `--git-common-dir`, `--is-inside-work-tree`, `--is-bare-repository`, `--symbolic-full-name`, `<rev>...` (`HEAD`, `HEAD~3`, `main^2`, `@{u}`, etc.) | `git_revparse_single` / `git_revparse_ext` + `git_repository_*` | `{oid, abbrev, toplevel, git_dir, bare, inside_work_tree}` |
| **`branch`** (read) | *(default list)*, `-a`/`--all`, `-r`/`--remotes`, `-v`/`-vv`, `--show-current`, `--list [pat]`, `--contains <rev>`, `--merged`/`--no-merged` | `git_branch_iterator_new` + `git_graph_descendant_of` | `[{name, remote, current, oid, upstream, ahead, behind, subject}]` |
| **`tag`** (read) | *(default list)*, `-l`/`--list [pat]`, `-n[N]`, `--sort=[-]version:refname\|creatordate`, `--points-at <rev>` | `git_tag_list_match` + `git_object_lookup` | `[{name, oid, target_oid, annotated, tagger, message}]` |
| **`ls-files`** | `-c`/`--cached`, `-o`/`--others`, `-m`/`--modified`, `-d`/`--deleted`, `-i`/`--ignored`, `--exclude-standard`, `-s`/`--stage`, `-z`, `--error-unmatch`, `-- [pathspec...]` | `git_index_iterator` + `git_status_list_new` | `[{path, mode, oid, stage}]` |
| **`blame`** | `-L <start>,<end>`, `-e`/`--show-email`, `-s`, `-l`, `--porcelain`, `--line-porcelain`, `-w`, `[<rev>] [--] <file>` | `git_blame_file` | `[{start_line, lines, oid, author, email, time, orig_path}]` |
| **`config`** (read) | `--get`, `--get-all`, `--list`/`-l`, `--show-origin`, `--local`, `--global`, `--system`, `--bool`, `--int`, `--default <val>` | `git_repository_config_snapshot` | `{entries:[{key, value, level}]}` |
| **`remote`** (read) | *(default list)*, `-v`/`--verbose`, `get-url [--push] <name>` | `git_remote_list` + `git_remote_lookup` | `[{name, url, push_url}]` |
| **`merge-base`** | `<rev1> <rev2>...`, `--is-ancestor <a1> <a2>`, `--all`, `--octopus` | `git_merge_base`, `git_merge_base_many`, `git_graph_descendant_of` | `{oid}` |
| **`describe`** | `--tags`, `--always`, `--abbrev=<n>`, `--dirty[=mark]`, `--exact-match`, `--match <glob>`, `[<rev>]` | `git_describe_commit` / `git_describe_workdir` | `{description}` |
| **`check-ignore`** | `-v`/`--verbose`, `-q`/`--quiet`, `-n`/`--non-matching`, `--stdin`, `<path>...` | `git_ignore_path_is_ignored` | `[{path, ignored}]` |
| **`grep`** | `-n`, `-i`, `-F`, `-E`, `-P`, `-l`, `-c`, `-w`, `-v`, `-A/-B/-C`, `--untracked`, `[<rev>] [--] <pattern> [pathspec...]` | `git_index` / tree blobs + `busybox-static`'s existing `simd_search.c` / PCRE2! | `[{path, rev, line, text}]` |
| **`cat-file`** | `-t`, `-s`, `-e`, `-p`, `<type> <obj>` | `git_odb_read` / `git_object_lookup` | `{oid, type, size}` |
| **`rev-list`** | `-n`, `--count`, `--first-parent`, `--reverse`, `--all`, `--parents`, `<rev>...` | `git_revwalk_new` | `{count}` / `[oid...]` |

### 3.3 Phase 2 — Local Write Operations (Container & Sandbox Completeness)

| Subcommand | Supported Flags & Forms | Safety Guardrail |
|---|---|---|
| **`init`** | `[--bare] [-b/--initial-branch <name>] [-q] [dir]` | None (new repo). |
| **`add`** | `<pathspec>...`, `-A`/`--all`, `-u`/`--update`, `-f`/`--force`, `-N`/`--intent-to-add`, `-n`/`--dry-run` | Respects `.gitignore` unless `-f`. Rejects `-p`/`-i` with `rc=2`. |
| **`rm`** | `--cached`, `-r`, `-f`, `-n`/`--dry-run`, `<pathspec>...` | Refuses dirty worktree deletion without `-f` / `--cached`. |
| **`mv`** | `-f`, `-k`, `-n`, `<src>... <dst>` | Atomic rename + index update. |
| **`commit`** | `-m <msg>` (repeatable), `-F <file>`, `-a`/`--all`, `--amend`, `--no-edit`, `--allow-empty`, `--author <author>`, `--no-verify`, `-q` | **Hook & signing guard (see §4):** refuses if `.git/hooks/pre-commit` or `commit-msg` is executable (unless `--no-verify`), or if `commit.gpgsign=true` (unless `--no-gpg-sign`). |
| **`checkout`** / **`switch`** | `<branch>`, `-b`/`-c <new> [<start>]`, `-B`/`-C`, `--detach`, `--force`/`-f`, `-- <path>...` (checkout paths) | Refuses to clobber dirty worktree files without `-f`. |
| **`restore`** | `--staged`/`-S`, `--worktree`/`-W`, `-s`/`--source=<rev>`, `<pathspec>...` | Matches modern LLM usage (`git restore --staged .`). |
| **`branch`** (write) | `<name> [<start>]`, `-d`/`-D <name>`, `-m`/`-M [<old>] <new>`, `-f` | `-d` checks merge status via `git_graph_descendant_of`. |
| **`tag`** (write) | `<name> [<rev>]`, `-a -m <msg>`, `-f`, `-d <name>` | Refuses if `tag.gpgSign=true` unless `--no-sign`. |
| **`reset`** | `--soft`, `--mixed` (default), `--hard`, `[<rev>]`, `[<rev>] -- <pathspec>...` | Preserves standard Git semantics. |
| **`stash`** | `push [-m <msg>] [-u]`, `list`, `pop [stash@{n}]`, `apply [stash@{n}]`, `drop [stash@{n}]`, `clear`, `show [-p] [stash@{n}]` | Uses `git_stash_save` / `git_stash_apply` / `git_stash_pop`. |
| **`apply`** | `--check`, `-R`/`--reverse`, `--stat`, `--numstat`, `--index`, `--cached`, `-p<n>`, `[<patch>...]` | Uses `git_diff_from_buffer` + `git_apply` (`--check -R` works natively for this repo's own patch workflow!). |
| **`merge`** | `<rev>`, `--ff-only`, `--no-ff`, `--no-commit`, `-m <msg>`, `--abort` | Supports fast-forward + 3-way merge (`git_merge`). Writes conflict markers on conflict and returns `rc=1`. Refuses `--squash` or complex strategy options (`-s octopus`) with `rc=2` initially. |
| **`cherry-pick`** | `<rev>`, `--no-commit`/`-n`, `--abort` | Single-commit `git_cherrypick` + conflict handling. |
| **`clean`** | `-n`/`--dry-run`, `-f`, `-d`, `-x`, `-X`, `-q` | Requires `-f` or `-n` (unless `clean.requireForce=false`), matching upstream Git safety. |
| **`config`** (write) | `--local` / `--global`, `<key> <value>`, `--unset <key>` | Direct `git_config_set_string` / `git_config_delete_entry`. |
| **`remote`** (write) | `add <name> <url>`, `remove`/`rm <name>`, `set-url <name> <url>` | Direct `git_remote_create` / `delete` / `set_url`. |
| **`archive`** | `--format=tar`, `-o <file>`, `--prefix=<pfx>`, `<rev> [path...]` | Streams tree blobs as POSIX ustar tar (reusing BusyBox tar header helpers — directly supports this repo's own `git -C src archive HEAD`!). |

### 3.4 Phase 3 — Network Operations (HTTPS + Local Path + File:// Only)

| Subcommand | Supported Transports & Flags | Explicit Boundaries |
|---|---|---|
| **`clone`** | `https://`, `http://`, `file://`, local path; `--depth <N>` (libgit2 v1.7+ shallow clone!), `-b`/`--branch <name>`, `--single-branch`, `--bare`, `-q`, `[--] <url> [<dir>]` | Uses embedded Mbed TLS 3.6 + CA probe. Auth via URL credentials or `GIT_TOKEN` / `GITHUB_TOKEN` / `GIT_ASKPASS`-free explicit env (`BB_GIT_HTTP_USER`/`BB_GIT_HTTP_TOKEN`) or `.netrc` (optional). |
| **`fetch`** | `[<remote>] [<refspec>...]`, `--all`, `--tags`, `--prune`/`-p`, `--depth <N>`, `-q` | Same HTTPS/file transport rules. |
| **`ls-remote`** | `--tags`, `--heads`, `--refs`, `--sort=[-]v:refname`, `<url> [pat...]` | Direct `git_remote_connect` + `git_remote_ls`. |
| **`pull`** | `--ff-only` (default safe mode), `--no-rebase`, `[<remote> [<branch>]]` | `fetch` + `merge` (refuses `--rebase` with `rc=2`). |
| **`push`** | `[<remote> [<refspec>...]]`, `-u`/`--set-upstream`, `--tags`, `--force-with-lease`, `--force`/`-f`, `--delete`, `--dry-run`/`-n` | Guarded: refuses if executable `.git/hooks/pre-push` exists (unless `--no-verify`). |

### 3.5 Explicitly Unsupported (Fast Fail with `rc=2` + Actionable Diagnostic)
Every unsupported command or flag prints a single clear stderr line:
`git: '<subcmd/flag>' is not supported by busybox git (use system git)` and exits **`2`** (matching `busybox-static`'s strict exit-code contract: `0` = ok, `1` = operational/diff/conflict failure, `2` = usage/unsupported):
- **SSH remotes** (`git@...`, `ssh://...`): no `libssh2`; no `~/.ssh/config` or `ssh-agent` emulation.
- **Credential helpers:** `credential.helper` executables (`osxkeychain`, `gh auth git-credential`, `manager`).
- **Interactive commands:** `add -p`/`-i`, `rebase -i`, `checkout -p`, `clean -i`, `mergetool`, `difftool`.
- **Heavy/complex history tools:** `rebase` (full), `bisect`, `submodule` (write/update), `worktree add/remove`, `gc`, `repack`, `fsck`, `reflog`, `bundle`, `format-patch`, `am`, `filter-branch`, `notes`, `replace`, `sparse-checkout`.
- **Unsupported repo extensions:** `extensions.objectFormat=sha256` (until libgit2 marks SHA-256 non-experimental), `extensions.refStorage=reftable`, `extensions.partialClone` promisor fetches, Git LFS clean/smudge filters (`filter.*.required=true`).

---

## 4. Safety Guardrails (Preventing Silent Repo Misbehavior)

Silent behavioral divergence from system `git` is far worse than returning `rc=2`. Before mutating a repository, `busybox git` enforces four hard checks:

1. **Repository Format / Extensions Check (on every open):**
   - Inspect `core.repositoryformatversion` and `extensions.*` (`objectformat`, `refstorage`, `partialclone`, `worktreeconfig`). If an unsupported extension is present, fail cleanly with `rc=2` rather than misreading or corrupting the repo.
2. **Git Hooks Check (before `commit`, `merge`, `push`, `checkout`):**
   - Check `<git-dir>/hooks/{pre-commit,prepare-commit-msg,commit-msg,post-commit,pre-push}` (and `core.hooksPath` if configured!).
   - If a relevant hook exists and is executable (`access(p, X_OK) == 0`), **refuse with `rc=2`** (`git: executable hook '<name>' found; pass --no-verify or use system git`) unless `--no-verify` was passed.
3. **Commit / Tag Signing Check:**
   - If `commit.gpgsign = true` (for `commit`/`merge`/`cherry-pick`) or `tag.gpgSign = true` (for `tag -a`), **refuse with `rc=2`** (`git: signing enabled (commit.gpgsign=true); pass --no-gpg-sign or use system git`) unless `--no-gpg-sign` / `--no-sign` was passed.
4. **Filter / LFS Check:**
   - If `.gitattributes` / config specifies a `filter=<name>` with `filter.<name>.required = true` (e.g., Git LFS), refuse writes on matching files with `rc=2`.

---

## 5. Lua `bb.git` API Surface (`miscutils/lua_applet.c`)

Exposing `libgit2` to embedded Lua 5.4 (`#ifdef BB_VENDOR_LIBGIT2`) is one of the highest-leverage features in `busybox-static` — letting multi-stage agent tasks combine Git inspection with `bb.readfile`, `bb.grep`, `bb.treesitter_sexp`, `bb.jq`, and `bb.sqlite` in one ~10 ms `busybox_lua` call:

```lua
-- Open (auto-discovers .git upward from path or ".")
local repo, err = bb.git_open(path)              -- returns userdata (GC cleans up git_repository*)

-- All methods return (table, nil) on success or (nil, err_string) on error
local info  = repo:info()                        -- {root, git_dir, head_oid, branch, detached, bare}
local st    = repo:status({untracked = true})    -- {staged={}, unstaged={}, untracked={}, conflicted={}}
local oid   = repo:rev_parse("HEAD~1")           -- 40-char hex string
local log   = repo:log({rev = "HEAD", limit = 20, path = "src/"})
                                                 -- [{oid, parents, author, email, time, subject, body}]
local diff  = repo:diff({staged = false, base = nil, head = nil, paths = {}, patch = false})
                                                 -- [{old_path, new_path, status, adds, dels, patch?}]
local blob  = repo:show_blob("HEAD:README.md")   -- raw string contents
local brs   = repo:branches({all = true})        -- [{name, current, remote, oid, upstream}]
local tags  = repo:tags("v*")                    -- [{name, oid, target_oid, annotated}]
local blame = repo:blame("src/foo.c", 1, 50)     -- [{start_line, lines, oid, author, time}]
local cfg   = repo:config_get("user.name")       -- string or nil
local ign   = repo:is_ignored("build/out.o")     -- boolean
```

**Design note:** Keep `bb.git` **read-only** in Phase 1 (mirroring the safety philosophy of `busybox_code` and `bb.grep`). Write helpers (`repo:add`, `repo:commit`) can be gated behind Phase 2 with the same hook/signing guardrails.

---

## 6. Host Integration vs. Container Integration (`agy-managed-tools` / `pi-managed-tools`)

How `busybox git` is exposed depends on the runtime environment:

| Environment | Recommended Deployment |
|---|---|
| **`FROM scratch` / minimal Linux containers / air-gapped sandboxes (no system `git`)** | Symlink `git -> busybox` in `PATH`. Provides full read + local write + HTTPS clone/fetch in a single static binary. |
| **Host macOS / Linux dev machines (system `git` already installed)** | **Do NOT blindly replace `/usr/bin/git` in `PATH`.** Instead: (1) invoke explicitly as `busybox git [--json]` or `bb.git` in Lua/MCP tools, OR (2) use an optional **fast-path proxy** where safe read-only calls (`status`, `diff`, `log`, `show`, `rev-parse`, `branch`, `ls-files`) run in-process/via `busybox git` and any `rc=2` / write / remote command transparently falls back (`execv`) to `/usr/bin/git` (`PROVIDER=busybox\|proxy\|upstream`). |
| **`busybox --caps --format json`** | Advertise `"git"` in `.features` and list `git` in the `--caps` applet table with `"0/1/2"` exit-code contract and `"json": 1` (just like `rg`, `fd`, `jq` in `patches/0073`). |

---

## 7. Code Organization & Patch Plan

Keep `git` cleanly modularized under `src/miscutils/` (matching `rg`/`fd`/`ast`/`jq` conventions) so each file stays readable and easy to cover under `./scripts/coverage.sh`:

| File | Responsibility | Est. LOC |
|---|---|---:|
| `vendor/fetch-vendor.sh` | Fetch & trim `libgit2 v1.9.7` (strip tests, win32, ssh, ntlmclient, pcre) | ~35 |
| `vendor/libgit2_features.h` | Audited static feature header (Mbed TLS + PCRE2 + SHA1DC + bundled zlib/xdiff/llhttp) | ~55 |
| `vendor/build-vendor.sh` | Compile `libgit2` C sources into `libbb_vendor.a` (gated on `WITH_GIT=1`) | ~95 |
| `build.sh` | Add `WITH_GIT` toggle, `CONFIG_GIT`, `-DBB_VENDOR_LIBGIT2`, `-Ivendor/libgit2/include` | ~25 |
| `src/miscutils/git_applet.c` | Applet entry (`git_main`), global flag parser (`-C`, `-c`, `--json`, `--git-dir`), repo open + format/hook/signing guardrails, dispatch table, CA init | ~450 |
| `src/miscutils/git_read.c` | Phase 1 read subcommands: `status`, `diff`, `log`, `show`, `rev-parse`, `branch`, `tag`, `ls-files`, `blame`, `config`, `remote`, `merge-base`, `describe`, `check-ignore`, `cat-file`, `rev-list`, `grep` | ~1,900 |
| `src/miscutils/git_write.c` | Phase 2 local write subcommands: `init`, `add`, `rm`, `mv`, `commit`, `checkout`/`switch`, `restore`, `reset`, `stash`, `apply`, `merge`, `cherry-pick`, `clean`, `archive` | ~1,300 |
| `src/miscutils/git_net.c` | Phase 3 HTTPS/file network subcommands: `clone`, `fetch`, `ls-remote`, `pull`, `push` + Mbed TLS cert/auth callbacks | ~550 |
| `src/miscutils/lua_applet.c` | `bb.git_open` + `bb.git` userdata metatable (read-only Phase 1) | ~450 |
| `src/libbb/appletlib.c` | `--caps` registration for `git` (`ENABLE_GIT`) | ~15 |
| `tests/git-parity.sh` | Differential parity suite comparing `busybox git` vs system `git` | ~600 |

### Proposed Patch Breakdown (Continuing After `patches/0073`)

| Patch | Contents | Verification Gate |
|---|---|---|
| **Wave 1 (`0074-git-read-and-lua.patch`)** | Vendor `libgit2 v1.9.7` + `git_applet.c` + `git_read.c` + `bb.git.*` Lua bindings + `--caps` | Differential parity vs `/usr/bin/git` on all 17 read subcommands across normal, bare, nested, dirty, conflicted, renamed, binary, and worktree fixtures; `otool -L` = 1 dylib; Linux `llvm-readelf -d` = 0 `NEEDED`; leak check (`tests/leaks.sh`); `patchcheck` + `patch-reconstruct.sh`. |
| **Wave 2 (`0075-git-local-writes.patch`)** | `git_write.c` (local write verbs + `archive` + `apply`) + hook/signing/LFS guardrails | Round-trip interoperability tests: repos created/committed/branched/merged/stashed by `busybox git` must pass `git fsck --full --strict` under upstream `git`, and vice versa. Explicit guardrail tests proving `rc=2` on executable `pre-commit` hook and `commit.gpgsign=true`. |
| **Wave 3 (`0076-git-https-net.patch`)** | `git_net.c` (`clone`, `fetch`, `ls-remote`, `pull`, `push` over HTTPS/HTTP/`file://`) | Local `file://` + local Mbed TLS HTTPS test server (reusing `busybox ssl_server` or test cert fixture) verifying shallow `--depth 1` clone, fetch, tag listing, `--sort=v:refname`, CA verification failure on untrusted cert, and `rc=2` refusal on `ssh://` / `git@host:` URLs. |

---

## 8. Differential Parity & Performance Benchmarks (`tests/git-parity.sh`)

No phase is considered complete until `tests/git-parity.sh` passes 100% on all 4 release targets (`darwin-arm64`, `darwin-amd64`, `linux-arm64`, `linux-amd64`):

1. **Byte/Semantic Parity Fixture:**
   - Multi-commit repo with merges, renames, copies, binary files, symlinks, executable bit changes (`100755`), empty dirs, `.gitignore` + nested `.gitignore` + `.git/info/exclude`, annotated & lightweight tags, detached `HEAD`, orphan branch, linked worktree (`.git` file), and merge conflicts.
   - Diff `busybox git` vs system `git` on: `status --porcelain`, `diff --stat`, `diff --name-status`, `diff --cached`, `log --oneline`, `log --format="%H %an %s"`, `rev-parse`, `ls-files`, `blame --porcelain`, `merge-base`, `describe --tags`, `check-ignore`, `apply --check -R`.
2. **Interop & Integrity Gate:**
   - After every Wave 2 write sequence (`init` → `add` → `commit` → `branch` → `checkout` → `merge` → `stash` → `reset` → `apply`), run upstream `git fsck --full --strict` and assert 0 warnings/errors.
3. **Guardrail & Adversarial Matrix:**
   - Executable `.git/hooks/pre-commit` → `commit` exits `2`, working tree untouched; `commit --no-verify` succeeds.
   - `commit.gpgsign=true` → `commit` exits `2`; `commit --no-gpg-sign` succeeds.
   - `ssh://` / `git@github.com:org/repo.git` → exits `2` with clear message.
   - Unknown flag / unsupported subcommand (`rebase -i`, `bisect`) → exits `2` (never silent no-op).
   - Repo with `extensions.refstorage=reftable` or `extensions.objectformat=sha256` → exits `2` cleanly.
   - Malformed / truncated `.git/HEAD` or corrupt loose object → non-zero exit, zero segfaults, zero leaks (`tests/leaks.sh`).
4. **Latency Targets (macOS arm64, `src/` repo ~3,000 tracked files):**
   - `busybox git rev-parse HEAD`: **≤ 5 ms** cold (~0.3 ms via `ash` NOFORK / Lua `bb.git`).
   - `busybox git status --porcelain`: **≤ 15 ms** (competitive with or faster than `/usr/bin/git`).
   - `busybox git log --oneline -20`: **≤ 8 ms**.
   - `busybox lua` (`repo:status()` + `repo:log({limit=10})` + `repo:diff()`): **≤ 15 ms total** in one process.

---

## 9. Risk Register & Mitigations

| Risk | Likelihood | Mitigation |
|---|---|---|
| **Symbol collisions** between `libgit2`'s bundled `zlib` / `xdiff` and BusyBox or other vendor libs (`zstd`, `sqlite`, `jq`) | Medium | Audit `llvm-nm` after first `libbb_vendor.a` link; `libgit2`'s `zlib` uses `Z_PREFIX` (`z_` prefix) if needed (`-DZ_PREFIX=1` in `build-vendor.sh`). BusyBox's own `decompress_gunzip.c` does not export standard `deflate`/`inflate` symbols. |
| **Mbed TLS 3.6 API drift** in `libgit2/src/util/streams/mbedtls.c` | Medium | `libgit2 v1.9.x` explicitly supports Mbed TLS 3.x; verify `mbedtls_psa_crypto_init()` is called once in `git_applet.c` before `git_libgit2_init()` and test TLS 1.2 + 1.3 handshake against real HTTPS endpoints. |
| **Format-string long tail in `git log --format=...`** | High | Implement the 20 most common LLM placeholders (`%H`, `%h`, `%T`, `%P`, `%p`, `%an`, `%ae`, `%ad`, `%ar`, `%at`, `%aI`, `%cn`, `%ce`, `%cd`, `%ct`, `%cI`, `%s`, `%b`, `%B`, `%d`, `%D`, `%n`, `%%`) plus `--date=short\|iso\|iso-strict\|unix\|relative`; reject unrecognized `%` directives or document clearly. |
| **Binary size creep past budget (> 2 MB)** | Low | Measure exact delta per wave with `llvm-size` / `nm --size-sort`. Keep `GIT_SSH=0`, `GIT_AUTH_NTLM=0`, `GIT_USE_ICONV=0`, and compile `libgit2` with `-ffunction-sections -fdata-sections -Os` (or `-O2` for hot status/diff/pack paths) + `--gc-sections` / `-dead_strip`. |
| **VirtioFS / Docker bind-mount `stat()` cost** | Medium | `libgit2`'s `git_status_list_new` benefits from `GIT_STATUS_OPT_NO_REFRESH` when appropriate; verify `git status` latency inside Linux Docker VirtioFS via `scripts/bench-docker-guest.sh`. |
| **macOS `-mmacosx-version-min=10.13` (`darwin-amd64`)** | Low | `futimens()` is available from macOS 10.13+; verify `otool -l` `VERSION_MIN` and `otool -L` (sole `libSystem.B.dylib`) across both `darwin-arm64` and `darwin-amd64` (including `-pure` variants). |

---

## 10. Effort & Phased Rollout Summary

| Wave | Scope | Effort | Added Size (Stripped) | Deliverable |
|---|---|---:|---:|---|
| **Wave 1** | Vendor `libgit2 v1.9.7` (Mbed TLS + PCRE2 + bundled zlib/xdiff/llhttp) + 17 read-only subcommands + `--json` + `bb.git.*` Lua API + `--caps` + `tests/git-parity.sh` | ~5–7 days | ~1.0–1.2 MB | Hermetic read-only `busybox git` + Lua `bb.git` across all 4 targets |
| **Wave 2** | 14 local write subcommands (`init`, `add`, `commit`, `checkout`/`switch`, `restore`, `reset`, `stash`, `apply`, `merge`, `cherry-pick`, `clean`, `archive`, etc.) + hook/signing/LFS guardrails | ~4–5 days | ~100 KB | Full local Git workflow + `git fsck` round-trip parity |
| **Wave 3** | HTTPS / HTTP / `file://` network verbs (`clone`, `fetch`, `ls-remote`, `pull`, `push`) + CA probe + shallow `--depth` | ~3–4 days | ~60 KB | Self-contained `FROM scratch` container Git client |
| **Wave 4 (Optional)** | `agy-managed-tools` / `pi-managed-tools` capability-gated integration (`bb.git` recipes + optional fast-path proxy / container symlink) | ~1–2 days | — | Zero-fork LLM Git workflows with safe fallback to system `git` |

**Total estimated effort:** ~2–3 weeks across 3 clean, independently shippable waves — with **Wave 1 alone** delivering ~80% of the LLM dev-task value and the `bb.git` Lua superpower while carrying zero repo-mutation risk.
