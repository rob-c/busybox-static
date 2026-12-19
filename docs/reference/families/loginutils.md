---
title: "loginutils — accounts and sessions"
kind: "architecture"
summary: "Account management is where a wrong answer is a security incident: an extra uid-0 account or a permissive home directory is persistence."
tags: [loginutils, applets, reference]
---


# loginutils — accounts and sessions

**Why the family exists.** Account management is where a wrong answer is a security incident: an extra uid-0 account or a permissive home directory is persistence.

**How they are built.** The system's own databases (`/etc/passwd`, `/etc/shadow`, `getpwnam`) rather than a private copy, with the file modes enforced on write and the account tools refusing to run without the privileges they need.

`15` applet name(s) below, `2` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`add-shell`](#add-shell) — SHELL...
- [`addgroup`](#addgroup) — Add a group" IF_FEATURE_ADDUSER_TO_GROUP(" or add a user to a group")
- [`adduser`](#adduser) — Create new user, or add USER to GROUP
- [`chpasswd`](#chpasswd) — Read user:password from stdin and update /etc/passwd
- [`cryptpw`](#cryptpw) — Print crypt(3) hashed PASSWORD
- [`delgroup`](#delgroup) — IF_FEATURE_DEL_USER_FROM_GROUP("[USER] ")"GROUP
- [`deluser`](#deluser) — IF_LONG_OPTS("[--remove-home] ") "USER
- [`getty`](#getty) — Open TTY, prompt for login name, then invoke /bin/login
- [`login`](#login) — Begin a new session on the system
- [`mkpasswd`](#mkpasswd) — Print crypt(3) hashed PASSWORD
- [`passwd`](#passwd) — Change USER's password (default: current user)
- [`remove-shell`](#remove-shell) — SHELL...
- [`su`](#su) — Run shell under USER (by default, root)
- [`sulogin`](#sulogin) — Single user login
- [`vlock`](#vlock) — Lock a virtual terminal. A password is required to unlock.

## `add-shell`

| | |
|---|---|
| source | `src/loginutils/add-remove-shell.c` |
| ownership | stock busybox |
| config | `ADD_SHELL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** SHELL...

```
SHELL...
Add SHELLs to /etc/shells
```

**How it does it.** The implementation is `src/loginutils/add-remove-shell.c` (132 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md`](../../instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md), [`docs/instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md`](../../instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md), [`docs/instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md`](../../instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `addgroup`

| | |
|---|---|
| source | `src/loginutils/addgroup.c` |
| ownership | stock busybox |
| config | `ADDGROUP` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Add a group" IF_FEATURE_ADDUSER_TO_GROUP(" or add a user to a group")

```
[-g GID] [-S] " IF_FEATURE_ADDUSER_TO_GROUP("[USER] ") "GROUP
Add a group" IF_FEATURE_ADDUSER_TO_GROUP(" or add a user to a group") 
-g GID	Group id
-S	Create a system group
```

**How it does it.** The implementation is `src/loginutils/addgroup.c` (203 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `adduser`

| | |
|---|---|
| source | `src/loginutils/adduser.c` |
| ownership | stock busybox |
| config | `ADDUSER` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Create new user, or add USER to GROUP

```
[OPTIONS] USER [GROUP]
Create new user, or add USER to GROUP


-h DIR		Home directory
-g GECOS	GECOS field
-s SHELL	Login shell
-G GRP		Group
-S		Create a system user
-D		Don't assign a password
-H		Don't create home directory
-u UID		User id
-k SKEL		Skeleton directory (/etc/skel)
```

**How it does it.** The implementation is `src/loginutils/adduser.c` (314 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md`](../../discoveries/lsof-and-ping-now-build-on-darwin-linux-only-often-means-linux.md).

## `chpasswd`

| | |
|---|---|
| source | `src/loginutils/chpasswd.c` |
| ownership | stock busybox |
| config | `CHPASSWD` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| tests | `tests/cov-crypto-archives.sh` |
| in this build | no |

**What it does.** Read user:password from stdin and update /etc/passwd

```
[-me] [-c ALG] [-R DIR]
Read user:password from stdin and update /etc/passwd


-e	Supplied passwords are in encrypted form
-m	Encrypt using md5, not des
-c ALG	"CRYPT_METHODS_HELP_STR

-R DIR	Directory to chroot into
```

**How it does it.** The implementation is `src/loginutils/chpasswd.c` (115 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `cryptpw`

| | |
|---|---|
| source | `src/loginutils/cryptpw.c` |
| ownership | this fork |
| config | `CRYPTPW` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0034-passwd-default-parity.patch` |
| tests | `tests/cov-sweep.sh`, `tests/cov-tls.sh` |
| in this build | no |

**What it does.** Print crypt(3) hashed PASSWORD

```
[-P FD] [-m TYPE] [-S SALT] [PASSWORD] [SALT]
Print crypt(3) hashed PASSWORD


-P N	Read password from fd N
```

**How it does it.** The implementation is `src/loginutils/cryptpw.c` (165 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/help-text-comes-from-the-c-s-usage-comments-and-darwin-s.md`](../../discoveries/help-text-comes-from-the-c-s-usage-comments-and-darwin-s.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `delgroup`

| | |
|---|---|
| source | `src/loginutils/deluser.c` |
| ownership | stock busybox |
| config | `DELUSER` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_FEATURE_DEL_USER_FROM_GROUP("[USER] ")"GROUP

```
IF_FEATURE_DEL_USER_FROM_GROUP("[USER] ")"GROUP
Delete group GROUP from the system
IF_FEATURE_DEL_USER_FROM_GROUP(" or user USER from group GROUP")
```

**How it does it.** The implementation is `src/loginutils/deluser.c` (168 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `deluser`

| | |
|---|---|
| source | `src/loginutils/deluser.c` |
| ownership | stock busybox |
| config | `DELUSER` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** IF_LONG_OPTS("[--remove-home] ") "USER

```
IF_LONG_OPTS("[--remove-home] ") "USER
Delete USER from the system
```

**How it does it.** The implementation is `src/loginutils/deluser.c` (168 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `getty`

| | |
|---|---|
| source | `src/loginutils/getty.c` |
| ownership | stock busybox |
| config | `GETTY` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** Open TTY, prompt for login name, then invoke /bin/login

```
[OPTIONS] BAUD_RATE[,BAUD_RATE]... TTY [TERMTYPE]
Open TTY, prompt for login name, then invoke /bin/login


-h		Enable hardware RTS/CTS flow control
-L		Set CLOCAL (ignore Carrier Detect state)
-m		Get baud rate from modem's CONNECT status message
-n		Don't prompt for login name
-w		Wait for CR or LF before sending /etc/issue
-i		Don't display /etc/issue
-f ISSUE_FILE	Display ISSUE_FILE instead of /etc/issue
-l LOGIN	Invoke LOGIN instead of /bin/login
-t SEC		Terminate after SEC if no login name is read
-I INITSTR	Send INITSTR before anything else
-H HOST		Log HOST into the utmp file as the hostname
BAUD_RATE of 0 leaves it unchanged
```

**How it does it.** The implementation is `src/loginutils/getty.c` (739 lines); it reaches the operating system through ioctl(2), fcntl(2), termios(3).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (2).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `login`

| | |
|---|---|
| source | `src/loginutils/login.c` |
| ownership | stock busybox |
| config | `LOGIN` |
| install dir | `BB_DIR_BIN`, BB_SUID_REQUIRE |
| tests | `tests/cov-crypto-archives.sh` |
| in this build | no |

**What it does.** Begin a new session on the system

```
[-p] [-h HOST] [[-f] USER]
Begin a new session on the system


-f	Don't authenticate (user already authenticated)
-h HOST	Host user came from (for network logins)
-p	Preserve environment
$LOGIN_TIMEOUT		Seconds (default 60, 0 - disable)
IF_LOGIN_SCRIPTS(

$LOGIN_PRE_SUID_SCRIPT	Execute before user ID change
)
```

**How it does it.** The implementation is `src/loginutils/login.c` (622 lines); it reaches the operating system through vfork(2), fork(2), ioctl(2), termios(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md`](../../architecture/blueteam-is-redteam-inverted-shared-engine-and-mirror-ids.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md), [`docs/gotchas/the-streams-sweep-hangs-at-linuxrc-on-linux.md`](../../gotchas/the-streams-sweep-hangs-at-linuxrc-on-linux.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `mkpasswd`

| | |
|---|---|
| source | `src/loginutils/cryptpw.c` |
| ownership | this fork |
| config | `CRYPTPW` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_DROP |
| fork patches | `0034-passwd-default-parity.patch` |
| tests | `tests/cov-crypto-archives.sh`, `tests/cov-tls.sh` |
| in this build | yes |

**What it does.** Print crypt(3) hashed PASSWORD

```
[-P FD] [-m TYPE] [-S SALT] [PASSWORD] [SALT]
Print crypt(3) hashed PASSWORD


-P N	Read password from fd N
```

**How it does it.** The implementation is `src/loginutils/cryptpw.c` (165 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, changed by this fork; the patches above are what matters and the purpose is the one upstream declares.

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/discoveries/help-text-comes-from-the-c-s-usage-comments-and-darwin-s.md`](../../discoveries/help-text-comes-from-the-c-s-usage-comments-and-darwin-s.md), [`docs/gotchas/dc-lives-in-bc-c-and-now-matches-linux-mkpasswd-s-fix-does-not.md`](../../gotchas/dc-lives-in-bc-c-and-now-matches-linux-mkpasswd-s-fix-does-not.md), [`docs/gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md`](../../gotchas/mkpasswd-and-ifconfig-match-linux-ip-did-not-take-and-the-suite.md), [`docs/gotchas/mkpasswd-needs-the-algo-set-after-oldconfig-dc-is-not-built.md`](../../gotchas/mkpasswd-needs-the-algo-set-after-oldconfig-dc-is-not-built.md), [`docs/gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md`](../../gotchas/the-patch-series-does-not-reconstruct-src-40-rejects-against.md), [`docs/instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md`](../../instructions/behaviour-audit-is-honest-now-3-capability-rows-and-19-machine.md).

## `passwd`

| | |
|---|---|
| source | `src/loginutils/passwd.c` |
| ownership | stock busybox |
| config | `PASSWD` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_REQUIRE |
| tests | `tests/cov-crypto-archives.sh` |
| in this build | no |

**What it does.** Change USER's password (default: current user)

```
[-a ALG] [-dlu] [USER]
Change USER's password (default: current user)
-a ALG	"CRYPT_METHODS_HELP_STR

-d	Set password to ''
-l	Lock (disable) account
-u	Unlock (enable) account
```

**How it does it.** The implementation is `src/loginutils/passwd.c` (243 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md).

## `remove-shell`

| | |
|---|---|
| source | `src/loginutils/add-remove-shell.c` |
| ownership | stock busybox |
| config | `ADD_SHELL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | yes |

**What it does.** SHELL...

```
SHELL...
Remove SHELLs from /etc/shells
```

**How it does it.** The implementation is `src/loginutils/add-remove-shell.c` (132 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md`](../../decisions/cttyhack-differs-by-behaviour-not-wording-and-should-stay.md), [`docs/instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md`](../../instructions/option-level-platform-audit-514-probes-and-164-diffs-share-one.md), [`docs/instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md`](../../instructions/platform-parity-pass-one-the-option-diagnostics-now-match-three.md), [`docs/instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md`](../../instructions/platform-parity-pass-three-stderr-differences-down-to-one-applet.md), [`docs/instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md`](../../instructions/platform-parity-pass-two-diagnostics-identical-residuals-are.md), [`docs/reference/applets/README.md`](../../reference/applets/README.md).

## `su`

| | |
|---|---|
| source | `src/loginutils/su.c` |
| ownership | stock busybox |
| config | `SU` |
| install dir | `BB_DIR_BIN`, BB_SUID_REQUIRE |
| tests | `tests/cov-crypto-archives.sh` |
| in this build | no |

**What it does.** Run shell under USER (by default, root)

```
[-lmp] [-s SH] [-] [USER [FILE ARGS | -c 'CMD' [ARG0 ARGS]]]
Run shell under USER (by default, root)


-,-l	Clear environment, go to home dir, run shell as login shell
-p,-m	Do not set new $HOME, $SHELL, $USER, $LOGNAME
-c CMD	Command to pass to 'sh -c'
-s SH	Shell to use instead of user's default
```

**How it does it.** The implementation is `src/loginutils/su.c` (209 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/CAPABILITIES-VS-STOCK.md`](../../CAPABILITIES-VS-STOCK.md), [`docs/architecture/how-this-busybox-differs-on-linux-and-macos.md`](../../architecture/how-this-busybox-differs-on-linux-and-macos.md), [`docs/discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md`](../../discoveries/255-410-applets-the-cheap-tier-is-exhausted-here-is-the-order.md), [`docs/discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md`](../../discoveries/adversarial-suite-for-the-darwin-builds-and-the-traps-that-gut.md), [`docs/discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md`](../../discoveries/applet-census-467-upstream-names-434-on-linux-286-on-darwin.md), [`docs/discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md`](../../discoveries/applet-gap-250-410-what-is-portable-what-needs-a-new-backend.md).

## `sulogin`

| | |
|---|---|
| source | `src/loginutils/sulogin.c` |
| ownership | stock busybox |
| config | `SULOGIN` |
| install dir | `BB_DIR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Single user login

```
[-t N] [TTY]
Single user login


-p	Start a login shell
-t SEC	Timeout
```

**How it does it.** The implementation is `src/loginutils/sulogin.c` (131 lines); it reaches the operating system through ioctl(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** Exit codes the source returns: `0`.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).

## `vlock`

| | |
|---|---|
| source | `src/loginutils/vlock.c` |
| ownership | stock busybox |
| config | `VLOCK` |
| install dir | `BB_DIR_USR_BIN`, BB_SUID_REQUIRE |
| tests | `tests/cov-crypto-archives.sh` |
| in this build | no |

**What it does.** Lock a virtual terminal. A password is required to unlock.

```
[-a]
Lock a virtual terminal. A password is required to unlock.


-a	Lock all VTs
```

**How it does it.** The implementation is `src/loginutils/vlock.c` (132 lines); it reaches the operating system through ioctl(2), termios(3).

Shared components: only `libbb.h`. Platform conditionals: `__linux__` (5).

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/loginutils.md`](../../reference/families/loginutils.md).
