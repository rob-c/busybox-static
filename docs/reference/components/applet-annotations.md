# Applet annotations

## What it does

An applet is registered by four comment blocks at the top of its source, not by
an edit to a central table:

```c
//config:config MYTOOL
//config:	bool "mytool (one line about what it is for)"
//config:	help
//config:	  What it does, how it does it, and why the belt needs it.
//applet:IF_MYTOOL(APPLET(mytool, BB_DIR_USR_BIN, BB_SUID_DROP))
//kbuild:lib-$(CONFIG_MYTOOL) += mytool.o
//usage:#define mytool_trivial_usage
//usage:       "[-q] [-F FMT] FILE"
//usage:#define mytool_full_usage "\n\n"
//usage:       "Describe the file"
```

`scripts/gen_build_files.sh` merges every `//applet:` and `//usage:` line in the
tree into `include/applets.h` and `include/usage.h`; the `//config:` blocks become
the Kconfig menu and the `//kbuild:` lines the object list.

## How it does it

The generator is a `sed`/`awk` pipeline: it prints a skeleton (`applets.src.h`),
substitutes the collected annotation lines at the `INSERT` marker, and rewrites
the file only when the result differs. The applet table (`applets/applet_tables`)
then produces the name table, the install locations and the `--list` order.

Two consequences are worth knowing. First, the annotations are the *only* source
of truth: editing the generated `include/applets.h` by hand is overwritten on the
next generation. Second, an applet whose usage block is missing still builds and
prints an empty help, which is why the usage text is part of the review.

## Why that's useful

An applet lives in one file: its build flag, its install location, its help and
its config entry travel with the code, so a patch adding a tool never has to edit
four unrelated files and conflict with another branch doing the same. It is also
what makes the annotation a contract — `redteam -L`, `--help` and the Kconfig help
are all generated from the block a reviewer is already reading.
