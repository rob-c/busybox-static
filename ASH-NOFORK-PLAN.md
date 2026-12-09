# Plan for `pi`: `ash` Self-Exec (`st_dev`/`st_ino`) `NOFORK` Dispatch

> **Goal:** Make `busybox ash` execute `APPLET_NOFORK` applets in-process (without `fork()`/`execve()`) whenever a command resolves to *this* `busybox` binary — via either **PATH symlink** (`true`, `basename`, `mkdir`, `echo`, `printf`, `printenv`, `realpath`, `which`, `uname`, `touch`, etc.) **or explicit multi-call invocation** (`$BB true`, `./dist/darwin-arm64/bin/busybox basename /a/b`) — **while keeping `CONFIG_FEATURE_SH_STANDALONE=n`** so `PATH` precedence (`rg`, `fd`, `jq`, system tools) and `type`/`command -v`/`hash` output never change.
>
> **Target speedup:** `sh loop 20x busybox true` in `scripts/bench-darwin.sh` drops from **~100 ms → ~4–6 ms (~20× faster)** on Darwin (and ~30 ms → ~2 ms on Linux Docker guests).

---

## 1. Why Naive `CONFIG_FEATURE_SH_NOFORK=y` Fails (Two Upstream Traps)

1. **`ash.c:11571` compiles out `NOFORK` when `FEATURE_SH_STANDALONE=n`:**
   `#if ENABLE_FEATURE_SH_STANDALONE && ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1` only checks `applet_no = (-cmdentry.u.index - 2)` (which is only encoded by `find_command()` when `FEATURE_SH_STANDALONE=y`). Enabling `FEATURE_SH_STANDALONE=y` is forbidden because it shadows `PATH` tools (`ls`, `grep`, `sed`, `find`, `rg`, etc.).
2. **`hush.c:10172` DOES shadow `PATH` when `FEATURE_SH_NOFORK=y` alone!**
   `src/shell/hush.c:10172` has `if (ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1)` **without** `ENABLE_FEATURE_SH_STANDALONE` — so turning on `CONFIG_FEATURE_SH_NOFORK=y` without also guarding `hush.c:10172` would cause `hush` to silently shadow external `PATH` commands (`echo`, `mkdir`, `which`, `uname`, `realpath`, etc.).
3. **Explicit `$BB <applet>` invocations use `argv[0] = ".../busybox"`:**
   - `strchr(argv[0], '/') != NULL` skips `PATH` and `cmdtable` in `find_command()` (`ash.c:9213`).
   - `find_applet_by_name("busybox")` returns `-1` (`busybox` is the multiplexer, not an applet name); the applet name is **`argv[1]`** (`nf_argv = argv + 1`), except when `argv[1]` is NULL or starts with `'-'` (`--list`, `--help`, `--caps`, `--show`).
   - If you don't handle `is_prefixed_with(base, "busybox")`, the headline `sh loop 20x busybox true` benchmark gets **0% speedup**!

---

## 2. Hard Rules for `pi`

1. **Generate the patch ONLY from the applied patch series** (see `docs/gotchas/patch-bases-come-from-the-applied-series-not-a-hand.md`):
   - Export `git -C src archive HEAD` into `/tmp/bb-series/tree`, apply all existing `patches/*.patch` in order, then diff `/tmp/bb-series/tree/<file>` vs `src/<file>` into the next sequential patch (e.g. `patches/0053-ash-self-exec-nofork.patch`, or next free number if other patches landed first).
   - Verify `./dist/darwin-arm64/bin/busybox patchcheck -d patches` (`bad=0`) and `./tests/patch-reconstruct.sh` (`files differing: 0`).
2. **Never break `PATH` precedence or `type` / `command -v` / `hash`:**
   - Keep `CONFIG_FEATURE_SH_STANDALONE=n` and `CONFIG_FEATURE_PREFER_APPLETS=n`.
   - `cmdentry.cmdtype` MUST remain `CMDNORMAL` and `cmdentry.u.index` MUST remain the real `PATH` index `idx` (never `-2 - applet_no`).
3. **Never change `COVERAGE=1` behavior:** `build.sh` still builds coverage unoptimized; `ash` `NOFORK` works cleanly under `COVERAGE=1` too.
4. **Do not commit or push** unless explicitly asked.

---

## 3. Exact Code Changes (4 Files)

### File 1 — `build.sh`
Enable `CONFIG_FEATURE_SH_NOFORK=y` in `EXTRA_CONFIG` for **both** Linux and Darwin targets, while keeping `CONFIG_FEATURE_SH_STANDALONE=n` and `CONFIG_FEATURE_PREFER_APPLETS=n`:
```bash
"CONFIG_FEATURE_SH_NOFORK=y"
```
*(Verify in `src/libbb/vfork_daemon_rexec.c:263`: `spawn_and_wait()` is gated on `ENABLE_FEATURE_PREFER_APPLETS`, so turning on `FEATURE_SH_NOFORK` alone does NOT alter `spawn_and_wait()`.)*

### File 2 — `src/shell/hush.c` (line 10172)
Prevent `hush` from shadowing `PATH` when `FEATURE_SH_STANDALONE=n`:
```c
-		if (ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1) {
+		if (ENABLE_FEATURE_SH_STANDALONE && ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1) {
```

### File 3 — `src/libbb/vfork_daemon_rexec.c` (line 127)
In `run_nofork_applet(int applet_no, char **argv)`:
```c
-		applet_name = tmp_argv[0];
+		applet_name = bb_basename(tmp_argv[0]);
```
**Why:** When invoked via a slash path like `/path/to/bin/mkdir`, `tmp_argv[0]` is `"/path/to/bin/mkdir"`, whereas `run_applet_no_and_exit()` sets `applet_name = bb_basename(argv[0])`. Using `bb_basename()` ensures error messages match normal exec (`mkdir: ...`) and keeps `show_usage_if_dash_dash_help()` consistent.
*(Also check `show_usage_if_dash_dash_help()` line 1378: `argv[0][0] != '['` — if someone calls `/path/to/bin/[ --help ]`, `tmp_argv[0][0]` is `'/'`, not `'['`! Fix by passing `tmp_argv` where `tmp_argv[0] = (char *)applet_name;` or checking `bb_basename(argv[0])[0] != '['` in `appletlib.c:1378`.)*

### File 4 — `src/shell/ash.c`

#### 4A. Header & Self-Identity Cache (1 `stat()` once per `ash` process)
At top of `src/shell/ash.c` (under `#if defined(__APPLE__)`, include `<mach-o/dyld.h>` if not already included):
```c
#if ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1
static smallint self_id_state; /* 0 = uninit, 1 = valid, -1 = unavailable */
static dev_t self_dev;
static ino_t self_ino;

static int init_self_id(void)
{
	if (self_id_state == 0) {
		struct stat st;
		int ok = -1;
# if defined(__APPLE__)
		uint32_t sz = 0;
		_NSGetExecutablePath(NULL, &sz);
		if (sz > 0) {
			char *buf = xmalloc(sz + 1);
			if (_NSGetExecutablePath(buf, &sz) == 0)
				ok = stat(buf, &st);
			free(buf);
		}
# else
		ok = stat("/proc/self/exe", &st);
# endif
		if (ok == 0) {
			self_dev = st.st_dev;
			self_ino = st.st_ino;
			self_id_state = 1;
		} else {
			self_id_state = -1;
		}
	}
	return self_id_state > 0;
}

static int stat_is_self(const struct stat *st)
{
	return init_self_id()
		&& st->st_dev == self_dev
		&& st->st_ino == self_ino;
}
#endif
```
*(Because `stat()` follows symlinks, both `/path/to/busybox` and any symlink `/path/to/bin/true -> busybox` share the exact same `(st_dev, st_ino)` as `self_exe`.)*

#### 4B. Cache `is_self` in `struct tblentry` and `struct cmdentry` (`ash.c:8932–8948`)
Add `smallint is_self;` (1 byte) to both structs (guarded by `#if ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1`).

In `find_command()` (`ash.c:9199–9408`):
1. Initialize `entry->is_self = 0;` at the top of `find_command()`.
2. When a `PATH` entry succeeds on `stat(fullname, &statb)` + `test_exec(&statb)` (`ash.c:9354–9367`):
   - Compute `int is_self = stat_is_self(&statb);` (**0 extra syscalls** — `statb` is already populated on line 9332!).
   - In the `!updatetbl` branch (`L9357`): set `entry->is_self = is_self;`.
   - In the `updatetbl` branch (`L9363`): set `cmdp->is_self = is_self;`.
3. At `builtin_success:` (`L9400`): set `cmdp->is_self = 0;` (when inserting into `cmdtable`).
4. At `success1:` (`L9406`): copy `entry->is_self = cmdp->is_self;`.

**Why this is clean:**
- Repeated `PATH` commands in a loop hit `cmdtable` with **zero `stat()` calls**.
- `cd` sets `cmdp->rehash = 1` on relative `PATH` entries, automatically re-statting and recomputing `cmdp->is_self`.
- `hash -r` and `PATH=...` call `clearcmdentry()`, clearing `is_self` automatically.
- `type`, `command -v`, `hash`, `which` see untouched `CMDNORMAL` + `param.index`.

#### 4C. Resolve Self-Exec `NOFORK` Helper (`resolve_self_nofork`)
Place right before `evalcommand()`:
```c
#if ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1
static int resolve_self_nofork(char **argv, const struct cmdentry *entry, char ***out_argv)
{
	const char *base;
	int applet_no;

# if ENABLE_FEATURE_SH_STANDALONE
	/* Existing standalone encoding: (-2 - applet_no) */
	applet_no = (- entry->u.index - 2);
	if (applet_no >= 0) {
		*out_argv = argv;
		return APPLET_IS_NOFORK(applet_no) ? applet_no : -1;
	}
# endif
	if (!entry->is_self) {
		struct stat st;
		/* Only slash-containing argv[0] skips PATH/cmdtable in find_command() */
		if (strchr(argv[0], '/') == NULL)
			return -1;
		if (stat(argv[0], &st) != 0 || !test_exec(&st) || !stat_is_self(&st))
			return -1;
	}

	base = bb_basename(argv[0]);
	if (is_prefixed_with(base, "busybox")) {
		/* `busybox <applet> [args...]` — never intercept bare `busybox` or `--flags` */
		if (!argv[1] || argv[1][0] == '-')
			return -1;
		applet_no = find_applet_by_name(argv[1]);
		*out_argv = argv + 1;
	} else {
		applet_no = find_applet_by_name(base);
		*out_argv = argv;
	}
	if (applet_no < 0 || !APPLET_IS_NOFORK(applet_no))
		return -1;
	return applet_no;
}
#endif
```

#### 4D. Dispatch in `evalcommand()` (`ash.c:11571–11609`)
Replace the `#if ENABLE_FEATURE_SH_STANDALONE && ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1` block with:
```c
#if ENABLE_FEATURE_SH_NOFORK && NUM_APPLETS > 1
	{
		char **nf_argv = argv;
		int applet_no = resolve_self_nofork(argv, &cmdentry, &nf_argv);
		if (applet_no >= 0) {
			char **sv_environ;

			/* Flush ash's internal out1/out2 buffers before applet stdio writes */
			flush_stdout_stderr();
			INTOFF;
			sv_environ = environ;
			environ = listvars(VEXPORT, VUNSET, varlist.list, /*end:*/ NULL);
			exitstatus = run_nofork_applet(applet_no, nf_argv);
			/* Clear sticky EOF/error flags (e.g., EPIPE) so later applets aren't poisoned */
			clearerr(stdout);
			clearerr(stderr);
			environ = sv_environ;
			INTON;
			break;
		}
	}
#endif
```

#### 4E. Verify These 6 Subtle Edge Cases Before Considering It Done
1. **Redirections:** `evalcommand()` already calls `redirectsafe(..., REDIR_PUSH | REDIR_SAVEFD2)` before line 11571 and `popredir()` at `out:` (`L11651`). Test:
   - `$BB echo hello > "$T/out"` and verify file contents + parent stdout unaffected
   - `$BB echo err >&2` and `$BB true >/dev/null`
   - `$BB mkdir /nonexistent/dir/x 2>"$T/err"` (non-zero exit + stderr redirected + shell survives `xfunc_die()` via `longjmp`!)
2. **Temporary per-command env vars (`VAR=val $BB printenv VAR`):**
   - Test `export X=1; X=2 $BB printenv X; $BB printenv X` → must print `2` then `1` (no leak, no duplicate!).
   - Test `UNSET_BEFORE=abc $BB printenv UNSET_BEFORE; echo "${UNSET_BEFORE:-gone}"` → must print `abc` then `gone`.
3. **Output ordering between ash builtins and NOFORK applets:**
   - Test `printf 'a\n'; $BB echo b; echo c` → must print `a`, `b`, `c` in exact order (`flush_stdout_stderr()` before `run_nofork_applet()`, `fflush_all()` inside `run_nofork_applet()`).
4. **Broken pipe (`EPIPE`) / `clearerr(stdout)`:**
   - Test `$BB echo hi | false; $BB echo after` → `after` must print cleanly and exit 0.
5. **External `PATH` preservation (NO shadowing):**
   - Put a tiny custom script `#!/bin/sh\necho CUSTOM` named `echo` (or `whoami` / `uname`) in `$T/bin/uname`, `chmod +x`, run `PATH="$T/bin:$PATH" "$BB" sh -c 'uname'` AND `PATH="$T/bin:$PATH" "$BB" hush -c 'uname'` → BOTH MUST print `CUSTOM`, NEVER busybox's `uname`!
   - Run `"$BB" sh -c 'PATH="/usr/bin:/bin"; command -v true; type true'` → must report `/usr/bin/true`, NOT busybox!
6. **Non-NOFORK busybox commands & special busybox flags:**
   - `$BB --list`, `$BB --help`, `$BB --caps`, `$BB echo --help` (POSIX: prints `--help`), `$BB mkdir --help` (prints usage and exits 0), `$BB sed 's/a/b/'` (non-NOFORK, still forks normally), `$BB true & wait`, `echo hi | $BB wc -l`, `($BB false); echo $?` (`1`), `set -e; $BB false; echo NO` (exits 1, never prints `NO`).
   - Direct symlink via `PATH`: `PATH="$ROOT/dist/darwin-arm64/bin:$PATH" "$BB" sh -c 'i=0; while [ $i -lt 20 ]; do true; basename /a/b >/dev/null; i=$((i+1)); done'` — verify fast path fires!

---

## 4. Dedicated Regression Test & Benchmark Verification

1. **Add `tests/ash-nofork.sh`** covering all 6 edge-case groups above (explicit `$BB <applet>`, PATH symlink `<applet>`, `VAR=val $BB printenv`, redirections, `xfunc_die` recovery, `EPIPE` recovery, `set -e`, subshells/pipelines/background, `busybox --help`/`--list`, `PATH` non-shadowing in both `ash` and `hush`, `cd` invalidating relative `./busybox`, and `type`/`command -v` unchanged).
2. **Build & test both platforms:**
   - `./build.sh darwin-arm64`
   - `./build.sh linux-arm64`
   - `./dist/darwin-arm64/bin/busybox patchcheck -d patches` (`bad=0`)
   - `./tests/patch-reconstruct.sh` (`files differing: 0`)
   - `./tests/ash-nofork.sh ./dist/darwin-arm64/bin/busybox`
   - `./test.sh ./dist/darwin-arm64/bin/busybox`
   - `./tests/bugfix-0.8.3.sh ./dist/darwin-arm64/bin/busybox`
   - `./tests/cov-shell-lineedit.sh ./dist/darwin-arm64/bin/busybox`
   - `./tests/pty.sh ./dist/darwin-arm64/bin/busybox`
   - `./tests/agent-ops.sh ./dist/darwin-arm64/bin/busybox`
   - Upstream `ash_test` corpus via `scripts/run-upstream-tests.sh` (or targeted `ash_test` run) to confirm zero regressions in POSIX shell semantics.
3. **Benchmark before & after with `scripts/bench-darwin.sh`:**
   - Specifically verify:
     - `sh loop 20x busybox true` drops from **~100 ms → ~4–6 ms (~20× faster)**!
     - `sh -c "$BB true"` drops from ~5 ms → ~4 ms (no `execve`!).
     - Also benchmark a 20× mixed NOFORK loop (`true`, `basename /a/b`, `dirname /a/b`, `echo x >/dev/null`, `printf '%s' x >/dev/null`) via both `$BB <applet>` and `PATH="$DIST/bin:$PATH" <applet>`.
   - Append the before/after table to `build/darwin-latency-results.md`.

---

## 5. Copy-Paste Prompt for `pi`

```text
Read ASH-NOFORK-PLAN.md in full and implement it cleanly.
Follow every rule in Section 2 strictly:
- Build the patch base from `git -C src archive HEAD` plus all existing patches applied (never a hand-reconstructed base), and generate the next clean incremental patch in patches/ (e.g., patches/0053-ash-self-exec-nofork.patch).
- Guard hush.c:10172 so CONFIG_FEATURE_SH_NOFORK=y never shadows PATH in hush either.
- Support both PATH symlinks (zero extra stat() via tblentry.is_self) and explicit `$BB <applet>` slash paths (argv+1).
- Add tests/ash-nofork.sh covering all 6 edge-case groups in Section 3.4E, then verify patchcheck, tests/patch-reconstruct.sh, ./build.sh darwin-arm64, ./build.sh linux-arm64, test.sh, tests/ash-nofork.sh, tests/cov-shell-lineedit.sh, tests/pty.sh, tests/agent-ops.sh, tests/bugfix-0.8.3.sh, and upstream ash_test.
- Measure before/after with scripts/bench-darwin.sh and append the results to build/darwin-latency-results.md.
- Do not commit or push.
```
