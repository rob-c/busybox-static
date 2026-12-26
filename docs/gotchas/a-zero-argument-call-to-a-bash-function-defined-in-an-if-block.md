---
title: "A zero-argument call to a bash function defined in an if-block segfaults /bin/bash 3.2"
kind: "gotcha"
summary: "Calling a bash function that was defined inside an `if` block with no arguments segfaults /bin/bash 3.2.57; use a `BTA=bt`/`BTA=\"\"` word variable instead and expand it unquoted."
tags: [bash, tests, segfault, diagnosticreports, harness]
created: "2026-12-20T19:25:12.661Z"
updated: "2026-12-20T19:25:12.661Z"
---
A test script that wraps the binary in a shell function fails in a way that looks like the applet crashing: call `/bin/bash` (3.2.57 here) on a script whose function was defined inside an `if` block and invoke it with **no arguments**, and bash itself takes SIGSEGV and leaves a bash-*.ips in `~/Library/Logs/DiagnosticReports`.

Found writing `tests/bt.sh`. The first assertion is `bt` with no verb (usage, exit 2), and it killed the harness:

```text
sb@btsh line 144: "$BB" $BTA >/dev/null 2>&1; ck "no verb exits 2" 2 $?
  -> /bin/bash: line 1: 91127 Segmentation fault: 11  bash tests/bt.sh ...
  -> "procName" : "bash", "procPath" : "/bin/bash"     (the .ips proves it was the shell)
```

Isolating it: the *direct* call `"$BB" bt >/dev/null 2>&1` works, the function call `BT >/dev/null 2>&1` segfaults, and the same function invoked with arguments works. Defining the function at top level also works — it is specifically "defined inside the `if` that probes for the applet, then called with zero arguments".

## What to write instead

```bash
if "$BB" --list >/dev/null 2>&1; then
	BTA=bt            # a shipped multi-applet binary
else
	BTA=""            # a single-applet harness: the binary IS the applet
fi
"$BB" $BTA cos 0x240404
"$BB" $BTA traffic -r cap.pcapng -D
```

An unquoted `$BTA` that is empty expands to nothing in bash and in ash, so one code path covers both. It also sidesteps `set -u` interaction with `"$@"` in a zero-argument function call.

## Reading the failure

A test suite that dies silently right after its first section header, with no FAIL lines and rc 139, is this — not the applet. Confirm with `ls -t ~/Library/Logs/DiagnosticReports | head -3` and grep the newest `.ips` for `"procName"`: if it says `bash`, the shell is the crash.
