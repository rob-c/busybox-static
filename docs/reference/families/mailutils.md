---
title: "mailutils — MIME messages"
kind: "architecture"
summary: "Building and taking apart a MIME message is the difference between a report a mail system accepts and one it mangles."
tags: [mailutils, applets, reference]
---


# mailutils — MIME messages

**Why the family exists.** Building and taking apart a MIME message is the difference between a report a mail system accepts and one it mangles.

**How they are built.** `makemime` writes parts with computed boundaries; `reformime` parses by boundary and decodes per part, never trusting a declared length.

`4` applet name(s) below, `0` of them changed or added by this fork. Each section is: what it does (the usage contract), how it does it (the mechanism, the APIs, the shared components, the platform split), why that is useful, how it fails, and where it fits.

## Contents

- [`makemime`](#makemime) — Create multipart MIME-encoded message from FILEs
- [`popmaildir`](#popmaildir) — Fetch content of remote mailbox to local maildir
- [`reformime`](#reformime) — Parse MIME-encoded message on stdin
- [`sendmail`](#sendmail) — Read email from stdin and send it

## `makemime`

| | |
|---|---|
| source | `src/mailutils/makemime.c` |
| ownership | stock busybox |
| config | `MAKEMIME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Create multipart MIME-encoded message from FILEs

```
[OPTIONS] [FILE]...
Create multipart MIME-encoded message from FILEs
```

**How it does it.** The implementation is `src/mailutils/makemime.c` (246 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/mailutils.md`](../../reference/families/mailutils.md).

## `popmaildir`

| | |
|---|---|
| source | `src/mailutils/popmaildir.c` |
| ownership | stock busybox |
| config | `POPMAILDIR` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Fetch content of remote mailbox to local maildir

```
[OPTIONS] MAILDIR [CONN_HELPER ARGS]
Fetch content of remote mailbox to local maildir
```

**How it does it.** The implementation is `src/mailutils/popmaildir.c` (291 lines); it reaches the operating system through popen(3).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/mailutils.md`](../../reference/families/mailutils.md).

## `reformime`

| | |
|---|---|
| source | `src/mailutils/reformime.c` |
| ownership | stock busybox |
| config | `REFORMIME` |
| install dir | `BB_DIR_BIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Parse MIME-encoded message on stdin

```
[OPTIONS]
Parse MIME-encoded message on stdin


-x PREFIX	Extract content of MIME sections to files
-X PROG ARGS	Filter content of MIME sections through PROG
Must be the last option
Other options are silently ignored
```

**How it does it.** The implementation is `src/mailutils/reformime.c` (294 lines); it reaches the operating system through vfork(2), fork(2), pipe(2).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/mailutils.md`](../../reference/families/mailutils.md).

## `sendmail`

| | |
|---|---|
| source | `src/mailutils/sendmail.c` |
| ownership | stock busybox |
| config | `SENDMAIL` |
| install dir | `BB_DIR_USR_SBIN`, BB_SUID_DROP |
| in this build | no |

**What it does.** Read email from stdin and send it

```
[-tv] [-f SENDER] [-amLOGIN 4<user_pass.txt | -auUSER -apPASS]
[-w SECS] [-H 'PROG ARGS' | -S HOST] [RECIPIENT_EMAIL]...
Read email from stdin and send it


Standard options:
-t		Read additional recipients from message body
-f SENDER	For use in MAIL FROM:<sender>. Can be empty string
Default: -auUSER, or username of current UID
-o OPTIONS	Various options. -oi implied, others are ignored
-i		-oi synonym, implied and ignored
Busybox specific options:
-v		Verbose
-w SECS		Network timeout
-H 'PROG ARGS'	Run connection helper. Examples:
openssl s_client -quiet -tls1 -starttls smtp -connect smtp.gmail.com:25
openssl s_client -quiet -tls1 -connect smtp.gmail.com:465
$SMTP_ANTISPAM_DELAY: seconds to wait after helper connect
-S HOST[:PORT]	Server (default $SMTPHOST or 127.0.0.1)
-amLOGIN	Log in using AUTH LOGIN
-amPLAIN	or AUTH PLAIN
(-amCRAM-MD5 not supported)
-auUSER		Username for AUTH
-apPASS 	Password for AUTH
If no -a options are given, authentication is not done.
If -amLOGIN is given but no -au/-ap, user/password is read from fd #4.
Other options are silently ignored; -oi is implied.
IF_MAKEMIME(

Use makemime to create emails with attachments.
)
```

**How it does it.** The implementation is `src/mailutils/sendmail.c` (542 lines); it reaches the operating system through nothing beyond libbb and libc (no platform API of its own).

Shared components: only `libbb.h`. No platform conditional: the same code runs on every target.

**Why that is useful.** Upstream busybox, unmodified. It is documented here because it is on the same binary and bound by the same contracts (exit codes, the regular-file rule, bounded output).

**How it fails.** The usage block above is the whole surface: it does not fail in a way that is silent on success, and it writes nothing outside the paths it is given.

**Where it fits.** Notes that use it as a command: [`docs/reference/applets/README.md`](../../reference/applets/README.md), [`docs/reference/families/mailutils.md`](../../reference/families/mailutils.md).
