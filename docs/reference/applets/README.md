---
title: "Applets — every name, one line each"
kind: "instruction"
summary: "Index of the 592 applet names this tree declares, each pointing at the family page and section that documents it."
tags: [applets, index, reference]
---


# Applets

One section per applet, grouped into 22 family pages under [`../families/`](../families/README.md). A family page is a whole document — why the family exists, how its applets are built, and then every member with what it does, how, why, how it fails and where it fits — because 566 separate files would exhaust the documentation index's 800-file budget and bury the curated notes.

| applet | what it does | family | fork? |
| --- | --- | --- | --- |
| [`ar`](../families/archival.md#ar) | x\|p\|t"IF_FEATURE_AR_CREATE("\|r")" [-ov] ARCHIVE [FILE]... | archival | stock |
| [`bunzip2`](../families/archival.md#bunzip2) | Decompress FILEs (or stdin) | archival | stock |
| [`bzcat`](../families/archival.md#bzcat) | Decompress to stdout | archival | stock |
| [`bzip2`](../families/archival.md#bzip2) | Compress FILEs (or stdin) with bzip2 algorithm | archival | stock |
| [`cpio`](../families/archival.md#cpio) | Extract (-i) or list (-t) files from a cpio archive on stdin | archival | yes |
| [`dpkg`](../families/archival.md#dpkg) | IF_LONG_OPTS("-i\|P\|r\|--unpack\|--configure [--force-OPT]")IF_NOT_LONG_OPTS("-i\|P\|r\|u\|C [-F OPT]")" PA | archival | yes |
| [`dpkg-deb`](../families/archival.md#dpkg-deb) | Perform actions on Debian packages (.deb) | archival | stock |
| [`gunzip`](../families/archival.md#gunzip) | Decompress FILEs (or stdin) | archival | stock |
| [`gzcat`](../families/archival.md#gzcat) | Decompress to stdout | archival | stock |
| [`gzip`](../families/archival.md#gzip) | Compress FILEs (or stdin) | archival | stock |
| [`lzcat`](../families/archival.md#lzcat) | Decompress to stdout | archival | stock |
| [`lzma`](../families/archival.md#lzma) | Decompress FILEs (or stdin) | archival | stock |
| [`lzop`](../families/archival.md#lzop) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | archival | stock |
| [`lzopcat`](../families/archival.md#lzopcat) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | archival | stock |
| [`rpm`](../families/archival.md#rpm) | Manipulate RPM packages | archival | yes |
| [`rpm2cpio`](../families/archival.md#rpm2cpio) | PACKAGE.rpm | archival | yes |
| [`tar`](../families/archival.md#tar) | Busybox `tar`, patched here: create/extract/list with the fork's archive-safety checks. | archival | yes |
| [`uncompress`](../families/archival.md#uncompress) | Decompress FILEs (or stdin) | archival | stock |
| [`unlzma`](../families/archival.md#unlzma) | Decompress FILEs (or stdin) | archival | stock |
| [`unlzop`](../families/archival.md#unlzop) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | archival | stock |
| [`unxz`](../families/archival.md#unxz) | Decompress FILEs (or stdin) | archival | stock |
| [`unzip`](../families/archival.md#unzip) | Busybox `unzip`, patched here: extract and list ZIP archives. | archival | yes |
| [`unzstd`](../families/archival.md#unzstd) | Decompress Zstandard (.zst) files | archival | yes |
| [`xz`](../families/archival.md#xz) | Decompress FILEs (or stdin) | archival | stock |
| [`xzcat`](../families/archival.md#xzcat) | Decompress to stdout | archival | stock |
| [`zcat`](../families/archival.md#zcat) | Decompress to stdout | archival | stock |
| [`zip`](../families/archival.md#zip) | Create a ZIP archive | archival | yes |
| [`zstd`](../families/archival.md#zstd) | `zstd`/`unzstd`/`zstdcat`: compress and decompress with levels, streaming, and a size bound. | archival | yes |
| [`zstdcat`](../families/archival.md#zstdcat) | Decompress Zstandard (.zst) files to standard output | archival | yes |
| [`chvt`](../families/console-tools.md#chvt) | N | console-tools | stock |
| [`clear`](../families/console-tools.md#clear) | Clear screen | console-tools | stock |
| [`deallocvt`](../families/console-tools.md#deallocvt) | Deallocate unused virtual terminal /dev/ttyN | console-tools | stock |
| [`dumpkmap`](../families/console-tools.md#dumpkmap) | > keymap | console-tools | stock |
| [`fgconsole`](../families/console-tools.md#fgconsole) | Get active console | console-tools | stock |
| [`kbd_mode`](../families/console-tools.md#kbd-mode) | Report or set VT console keyboard mode | console-tools | stock |
| [`loadfont`](../families/console-tools.md#loadfont) | < font | console-tools | stock |
| [`loadkmap`](../families/console-tools.md#loadkmap) | < keymap | console-tools | stock |
| [`openvt`](../families/console-tools.md#openvt) | Start PROG on a new virtual terminal | console-tools | stock |
| [`reset`](../families/console-tools.md#reset) | Reset terminal (ESC codes) and termios (signals, buffering, echo) | console-tools | stock |
| [`resize`](../families/console-tools.md#resize) | Resize the screen | console-tools | stock |
| [`setconsole`](../families/console-tools.md#setconsole) | Make writes to /dev/console appear on DEVICE (default: /dev/tty). | console-tools | stock |
| [`setfont`](../families/console-tools.md#setfont) | Load a console font | console-tools | stock |
| [`setkeycodes`](../families/console-tools.md#setkeycodes) | { SCANCODE KEYCODE }... | console-tools | stock |
| [`setlogcons`](../families/console-tools.md#setlogcons) | Pin kernel output to VT console N. Default:0 (do not pin) | console-tools | stock |
| [`showkey`](../families/console-tools.md#showkey) | Show keys pressed | console-tools | stock |
| [`[`](../families/coreutils.md#) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | coreutils | yes |
| [`[[`](../families/coreutils.md#) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | coreutils | yes |
| [`arch`](../families/coreutils.md#arch) | Print system architecture | coreutils | yes |
| [`base32`](../families/coreutils.md#base32) | Base32 encode or decode FILE to standard output | coreutils | stock |
| [`base64`](../families/coreutils.md#base64) | Base64 encode or decode FILE to standard output | coreutils | stock |
| [`basename`](../families/coreutils.md#basename) | FILE [SUFFIX] \| -a FILE... \| -s SUFFIX FILE... | coreutils | stock |
| [`cat`](../families/coreutils.md#cat) | #else | coreutils | stock |
| [`chgrp`](../families/coreutils.md#chgrp) | Change the group membership of FILEs to GROUP | coreutils | stock |
| [`chmod`](../families/coreutils.md#chmod) | MODE is octal number (bit pattern sstrwxrwxrwx) or [ugoa]{+\|-\|=}[rwxXst] | coreutils | stock |
| [`chown`](../families/coreutils.md#chown) | Change the owner and/or group of FILEs to USER and/or GRP | coreutils | stock |
| [`chroot`](../families/coreutils.md#chroot) | NEWROOT [PROG ARGS] | coreutils | stock |
| [`cksum`](../families/coreutils.md#cksum) | FILE... | coreutils | stock |
| [`comm`](../families/coreutils.md#comm) | Compare FILE1 with FILE2 | coreutils | stock |
| [`cp`](../families/coreutils.md#cp) | or: cp [-arPLHpfinlsu] SOURCE... { -t DIRECTORY \| DIRECTORY } | coreutils | stock |
| [`crc32`](../families/coreutils.md#crc32) | FILE... | coreutils | stock |
| [`cut`](../families/coreutils.md#cut) | {-b\|c LIST \| -f"IF_FEATURE_CUT_REGEX("\|F")" LIST [-d SEP] [-s]} [-D] [-O SEP] [FILE]... | coreutils | yes |
| [`date`](../families/coreutils.md#date) | Display time (using +FMT), or set time | coreutils | yes |
| [`dd`](../families/coreutils.md#dd) | IF_FEATURE_DD_IBS_OBS( | coreutils | yes |
| [`df`](../families/coreutils.md#df) | IF_FEATURE_HUMAN_READABLE("mh") | coreutils | yes |
| [`dirname`](../families/coreutils.md#dirname) | FILENAME | coreutils | stock |
| [`dos2unix`](../families/coreutils.md#dos2unix) | Convert FILE in-place from DOS to Unix format. | coreutils | stock |
| [`du`](../families/coreutils.md#du) | Summarize disk space used for FILEs (or directories) | coreutils | yes |
| [`echo`](../families/coreutils.md#echo) | IF_FEATURE_FANCY_ECHO("[-neE] ") "[ARG]... | coreutils | stock |
| [`env`](../families/coreutils.md#env) | Print current environment or run PROG after setting up environment | coreutils | yes |
| [`expand`](../families/coreutils.md#expand) | Convert tabs to spaces, writing to stdout | coreutils | stock |
| [`expr`](../families/coreutils.md#expr) | EXPRESSION | coreutils | stock |
| [`factor`](../families/coreutils.md#factor) | Print prime factors | coreutils | stock |
| [`false`](../families/coreutils.md#false) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | coreutils | stock |
| [`fold`](../families/coreutils.md#fold) | Wrap input lines in FILEs (or stdin), writing to stdout | coreutils | stock |
| [`fsync`](../families/coreutils.md#fsync) | Write all buffered blocks in FILEs to disk | coreutils | stock |
| [`groups`](../families/coreutils.md#groups) | Print the groups USER is in | coreutils | stock |
| [`head`](../families/coreutils.md#head) | Print first 10 lines of FILEs (or stdin). | coreutils | yes |
| [`hostid`](../families/coreutils.md#hostid) | Print out a unique 32-bit identifier for the machine | coreutils | stock |
| [`id`](../families/coreutils.md#id) | Print information about USER or the current user | coreutils | stock |
| [`install`](../families/coreutils.md#install) | Copy files and set attributes | coreutils | stock |
| [`join`](../families/coreutils.md#join) | Join FILE1 and FILE2, writing to stdout | coreutils | stock |
| [`json`](../families/coreutils.md#json) | Query and edit JSON: `-g PATH` for a value, `-k`/`-t`/`-n` for keys/type/length, `-c` to validate, ` | coreutils | yes |
| [`link`](../families/coreutils.md#link) | FILE LINK | coreutils | stock |
| [`ln`](../families/coreutils.md#ln) | Create a link LINK or DIR/TARGET to the specified TARGET(s) | coreutils | yes |
| [`log`](../families/coreutils.md#log) | Reads back a captured run: `--lines`, `--match`, `--context`, `--stream stdout\|stderr\|timeline`, `-- | coreutils | yes |
| [`logname`](../families/coreutils.md#logname) | Print the name of the current user | coreutils | stock |
| [`ls`](../families/coreutils.md#ls) | Busybox `ls`, patched here: the option set and output formats the belt expects. | coreutils | yes |
| [`md5sum`](../families/coreutils.md#md5sum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]... | coreutils | stock |
| [`mkdir`](../families/coreutils.md#mkdir) | Create DIRECTORY | coreutils | stock |
| [`mkfifo`](../families/coreutils.md#mkfifo) | Create named pipe | coreutils | stock |
| [`mknod`](../families/coreutils.md#mknod) | Create a special file (block, character, or pipe) | coreutils | stock |
| [`mktemp`](../families/coreutils.md#mktemp) | Create a temporary file with name based on TEMPLATE and print its name. | coreutils | yes |
| [`mv`](../families/coreutils.md#mv) | or: mv [-fin] SOURCE... { -t DIRECTORY \| DIRECTORY } | coreutils | stock |
| [`nice`](../families/coreutils.md#nice) | Change scheduling priority, run PROG | coreutils | stock |
| [`nl`](../families/coreutils.md#nl) | Write FILEs to standard output with line numbers added | coreutils | stock |
| [`nohup`](../families/coreutils.md#nohup) | PROG ARGS | coreutils | stock |
| [`nproc`](../families/coreutils.md#nproc) | "IF_LONG_OPTS("[--all] [--ignore=N]") | coreutils | stock |
| [`od`](../families/coreutils.md#od) | Print FILE (or stdin) unambiguously, as octal bytes by default | coreutils | stock |
| [`paste`](../families/coreutils.md#paste) | Paste lines from each input file, separated with tab | coreutils | stock |
| [`peek`](../families/coreutils.md#peek) | Reads a file with numbered lines, an explicit byte budget, and the file's sha256 taken from the same | coreutils | yes |
| [`printenv`](../families/coreutils.md#printenv) | Print environment VARIABLEs. | coreutils | stock |
| [`printf`](../families/coreutils.md#printf) | FORMAT [ARG]... | coreutils | yes |
| [`pwd`](../families/coreutils.md#pwd) | Print the full filename of the current working directory | coreutils | stock |
| [`readlink`](../families/coreutils.md#readlink) | IF_FEATURE_READLINK_FOLLOW("[-fnv] ") | coreutils | stock |
| [`realpath`](../families/coreutils.md#realpath) | Print absolute pathnames of FILEs | coreutils | yes |
| [`rm`](../families/coreutils.md#rm) | Remove (unlink) FILEs | coreutils | stock |
| [`rmdir`](../families/coreutils.md#rmdir) | Remove DIRECTORY if it is empty | coreutils | stock |
| [`run`](../families/coreutils.md#run) | Runs one program under supervision: stdout and stderr captured separately, a deadline, a kill-after  | coreutils | yes |
| [`seq`](../families/coreutils.md#seq) | Print numbers from FIRST to LAST, in steps of INC. | coreutils | yes |
| [`sha1sum`](../families/coreutils.md#sha1sum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]... | coreutils | stock |
| [`sha256sum`](../families/coreutils.md#sha256sum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]... | coreutils | stock |
| [`sha384sum`](../families/coreutils.md#sha384sum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]... | coreutils | stock |
| [`sha3sum`](../families/coreutils.md#sha3sum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[-a BITS] [FILE]... | coreutils | stock |
| [`sha512sum`](../families/coreutils.md#sha512sum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]... | coreutils | stock |
| [`shasum`](../families/coreutils.md#shasum) | IF_FEATURE_MD5_SHA1_SUM_CHECK("[-c[sw]] ")"[FILE]... | coreutils | stock |
| [`shred`](../families/coreutils.md#shred) | Overwrite/delete FILEs | coreutils | stock |
| [`shuf`](../families/coreutils.md#shuf) | Randomly permute lines | coreutils | stock |
| [`sleep`](../families/coreutils.md#sleep) | IF_FEATURE_FANCY_SLEEP("[") "N" IF_FEATURE_FANCY_SLEEP("]...") | coreutils | stock |
| [`sort`](../families/coreutils.md#sort) | IF_FEATURE_SORT_BIG("ghMcszbdfiokt] [-o FILE] [-k START[.OFS][OPTS][,END[.OFS][OPTS]] [-t CHAR") | coreutils | yes |
| [`split`](../families/coreutils.md#split) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | coreutils | yes |
| [`stat`](../families/coreutils.md#stat) | Display file | coreutils | yes |
| [`stty`](../families/coreutils.md#stty) | Without arguments, prints baud rate, line discipline, | coreutils | stock |
| [`sum`](../families/coreutils.md#sum) | Checksum and count the blocks in a file | coreutils | stock |
| [`sync`](../families/coreutils.md#sync) | "IF_FEATURE_SYNC_FANCY("[-df] [FILE]...") | coreutils | stock |
| [`tac`](../families/coreutils.md#tac) | Concatenate FILEs and print them in reverse | coreutils | stock |
| [`tail`](../families/coreutils.md#tail) | Print last 10 lines of FILEs (or stdin) to. | coreutils | stock |
| [`tee`](../families/coreutils.md#tee) | Copy stdin to each FILE, and also to stdout | coreutils | stock |
| [`test`](../families/coreutils.md#test) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | coreutils | yes |
| [`timeout`](../families/coreutils.md#timeout) | Run PROG. Send SIG to it if it is not gone in SECS seconds. | coreutils | yes |
| [`toml`](../families/coreutils.md#toml) | Query, convert and edit TOML documents. | coreutils | yes |
| [`touch`](../families/coreutils.md#touch) | IF_FEATURE_TOUCH_SUSV3(" [-d DATE] [-t DATE] [-r FILE]") | coreutils | yes |
| [`tr`](../families/coreutils.md#tr) | Translate, squeeze, or delete characters from stdin, writing to stdout | coreutils | stock |
| [`true`](../families/coreutils.md#true) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | coreutils | stock |
| [`truncate`](../families/coreutils.md#truncate) | Truncate FILEs to SIZE | coreutils | stock |
| [`tsort`](../families/coreutils.md#tsort) | Topological sort | coreutils | stock |
| [`tty`](../families/coreutils.md#tty) | " IF_INCLUDE_SUSv2("[-s]") | coreutils | stock |
| [`uname`](../families/coreutils.md#uname) | Print system information | coreutils | yes |
| [`unexpand`](../families/coreutils.md#unexpand) | Convert spaces to tabs, writing to stdout | coreutils | stock |
| [`uniq`](../families/coreutils.md#uniq) | Discard duplicate lines | coreutils | yes |
| [`unix2dos`](../families/coreutils.md#unix2dos) | Convert FILE in-place from Unix to DOS format. | coreutils | stock |
| [`unlink`](../families/coreutils.md#unlink) | FILE | coreutils | stock |
| [`users`](../families/coreutils.md#users) | Print the users currently logged on | coreutils | yes |
| [`usleep`](../families/coreutils.md#usleep) | N | coreutils | stock |
| [`uudecode`](../families/coreutils.md#uudecode) | Uudecode a file | coreutils | stock |
| [`uuencode`](../families/coreutils.md#uuencode) | Uuencode FILE (or stdin) to stdout | coreutils | stock |
| [`w`](../families/coreutils.md#w) | Show who is logged on | coreutils | yes |
| [`wc`](../families/coreutils.md#wc) | Count lines, words, and bytes for FILEs (or stdin) | coreutils | stock |
| [`who`](../families/coreutils.md#who) | Show who is logged on | coreutils | yes |
| [`whoami`](../families/coreutils.md#whoami) | Print the user name associated with the current effective user id | coreutils | stock |
| [`yaml`](../families/coreutils.md#yaml) | Query, convert and edit YAML documents, including multi-document streams. | coreutils | yes |
| [`yes`](../families/coreutils.md#yes) | Repeatedly print a line with STRING, or 'y' | coreutils | yes |
| [`pipe_progress`](../families/debianutils.md#pipe-progress) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | debianutils | stock |
| [`run-parts`](../families/debianutils.md#run-parts) | IF_FEATURE_RUN_PARTS_LONG_OPTIONS("[--reverse] [--test] [--exit-on-error] "IF_FEATURE_RUN_PARTS_FANC | debianutils | stock |
| [`start-stop-daemon`](../families/debianutils.md#start-stop-daemon) | Search for matching processes, and then | debianutils | yes |
| [`which`](../families/debianutils.md#which) | Locate COMMAND | debianutils | yes |
| [`chattr`](../families/e2fsprogs.md#chattr) | Change ext2 file attributes | e2fsprogs | yes |
| [`fsck`](../families/e2fsprogs.md#fsck) | Check and repair filesystems | e2fsprogs | stock |
| [`lsattr`](../families/e2fsprogs.md#lsattr) | List ext2 file attributes | e2fsprogs | yes |
| [`tune2fs`](../families/e2fsprogs.md#tune2fs) | Adjust filesystem options on ext[23] filesystems | e2fsprogs | stock |
| [`awk`](../families/editors.md#awk) | Busybox `awk`, patched for the fields the belt relies on. | editors | yes |
| [`cmp`](../families/editors.md#cmp) | Compare FILE1 with FILE2 (or stdin) | editors | stock |
| [`diff`](../families/editors.md#diff) | Compare files line by line and output the differences between them. | editors | yes |
| [`ed`](../families/editors.md#ed) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | editors | stock |
| [`patch`](../families/editors.md#patch) | IF_LONG_OPTS( | editors | stock |
| [`patchapply`](../families/editors.md#patchapply) | Apply a unified diff, verifying every hunk first | editors | yes |
| [`replace`](../families/editors.md#replace) | Exact or regex replacement in one file or several atomically: `edits:[{old,new,expect\|all\|regex}]`,  | editors | yes |
| [`sed`](../families/editors.md#sed) | Busybox `sed`, patched here: the full script language with `-i` in-place editing. | editors | yes |
| [`vi`](../families/editors.md#vi) | Busybox `vi`, present so a minimal image can still edit. | editors | yes |
| [`writefile`](../families/editors.md#writefile) | Creates or overwrites a file atomically with preconditions: `must_not_exist`, a `sha256` version gua | editors | yes |
| [`egrep`](../families/findutils.md#egrep) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | findutils | yes |
| [`fgrep`](../families/findutils.md#fgrep) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | findutils | yes |
| [`find`](../families/findutils.md#find) | Busybox `find`, patched here: expression grammar with predicates and actions, plus the fork's harden | findutils | yes |
| [`grep`](../families/findutils.md#grep) | Busybox `grep`, patched here: BRE/ERE, context, recursion, and the fork's SIMD prefilter and regular | findutils | yes |
| [`xargs`](../families/findutils.md#xargs) | Run PROG on every item given by stdin | findutils | yes |
| [`bootchartd`](../families/init.md#bootchartd) | start [PROG ARGS]\|stop\|init | init | yes |
| [`halt`](../families/init.md#halt) | Halt the system | init | stock |
| [`init`](../families/init.md#init) | Init is the first process started during boot. It never exits. | init | stock |
| [`linuxrc`](../families/init.md#linuxrc) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | init | stock |
| [`poweroff`](../families/init.md#poweroff) | Halt and shut off power | init | stock |
| [`reboot`](../families/init.md#reboot) | Reboot the system | init | stock |
| [`nuke`](../families/klibc-utils.md#nuke) | DIR... | klibc-utils | stock |
| [`resume`](../families/klibc-utils.md#resume) | BLOCKDEV [OFFSET] | klibc-utils | stock |
| [`busybox`](../families/libbb.md#busybox) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | libbb | yes |
| [`unit`](../families/libbb.md#unit) | Run the unit-test suite | libbb | stock |
| [`add-shell`](../families/loginutils.md#add-shell) | SHELL... | loginutils | stock |
| [`addgroup`](../families/loginutils.md#addgroup) | Add a group" IF_FEATURE_ADDUSER_TO_GROUP(" or add a user to a group") | loginutils | stock |
| [`adduser`](../families/loginutils.md#adduser) | Create new user, or add USER to GROUP | loginutils | stock |
| [`chpasswd`](../families/loginutils.md#chpasswd) | Read user:password from stdin and update /etc/passwd | loginutils | stock |
| [`cryptpw`](../families/loginutils.md#cryptpw) | Print crypt(3) hashed PASSWORD | loginutils | yes |
| [`delgroup`](../families/loginutils.md#delgroup) | IF_FEATURE_DEL_USER_FROM_GROUP("[USER] ")"GROUP | loginutils | stock |
| [`deluser`](../families/loginutils.md#deluser) | IF_LONG_OPTS("[--remove-home] ") "USER | loginutils | stock |
| [`getty`](../families/loginutils.md#getty) | Open TTY, prompt for login name, then invoke /bin/login | loginutils | stock |
| [`login`](../families/loginutils.md#login) | Begin a new session on the system | loginutils | stock |
| [`mkpasswd`](../families/loginutils.md#mkpasswd) | Print crypt(3) hashed PASSWORD | loginutils | yes |
| [`passwd`](../families/loginutils.md#passwd) | Change USER's password (default: current user) | loginutils | stock |
| [`remove-shell`](../families/loginutils.md#remove-shell) | SHELL... | loginutils | stock |
| [`su`](../families/loginutils.md#su) | Run shell under USER (by default, root) | loginutils | stock |
| [`sulogin`](../families/loginutils.md#sulogin) | Single user login | loginutils | stock |
| [`vlock`](../families/loginutils.md#vlock) | Lock a virtual terminal. A password is required to unlock. | loginutils | stock |
| [`makemime`](../families/mailutils.md#makemime) | Create multipart MIME-encoded message from FILEs | mailutils | stock |
| [`popmaildir`](../families/mailutils.md#popmaildir) | Fetch content of remote mailbox to local maildir | mailutils | stock |
| [`reformime`](../families/mailutils.md#reformime) | Parse MIME-encoded message on stdin | mailutils | stock |
| [`sendmail`](../families/mailutils.md#sendmail) | Read email from stdin and send it | mailutils | stock |
| [`adjtimex`](../families/miscutils.md#adjtimex) | Read or set kernel time variables. See adjtimex(2) | miscutils | stock |
| [`ascii`](../families/miscutils.md#ascii) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | miscutils | stock |
| [`asn1`](../families/miscutils.md#asn1) | Dump a DER/BER TLV tree | miscutils | stock |
| [`ast`](../families/miscutils.md#ast) | Queries the syntax tree of a file with tree-sitter: `def` for definitions, `refs` for references, `c | miscutils | yes |
| [`ast-grep`](../families/miscutils.md#ast-grep) | `sg`/`ast-grep`: structural search and rewrite over a tree using tree-sitter patterns, so `$A == nul | miscutils | yes |
| [`bat`](../families/miscutils.md#bat) | Prints files with syntax highlighting, line numbers, a gutter and a pager-free bounded view. | miscutils | yes |
| [`bbconfig`](../families/miscutils.md#bbconfig) | Print the config file used by busybox build | miscutils | stock |
| [`bc`](../families/miscutils.md#bc) | Arbitrary precision calculator | miscutils | yes |
| [`bd`](../families/miscutils.md#bd) | init \| create TITLE [OPTS] \| list [OPTS] \| show ID \| update ID [OPTS] | miscutils | stock |
| [`beep`](../families/miscutils.md#beep) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | miscutils | stock |
| [`bench`](../families/miscutils.md#bench) | Times a command N times with warmup discarded, and reports the distribution (min, median, p95, max)  | miscutils | yes |
| [`bininfo`](../families/miscutils.md#bininfo) | Dump the structure of an ELF, PE or Mach-O file (format auto-detected) | miscutils | stock |
| [`blueteam`](../families/miscutils.md#blueteam) | The defensive mirror: `audit` evaluates hardening controls, `baseline`/`verify` record and compare f | miscutils | yes |
| [`box`](../families/miscutils.md#box) | `box` with `jail`/`ns` aliases: runs a command inside a constrained environment — namespace and moun | miscutils | yes |
| [`brief`](../families/miscutils.md#brief) | Reduces line-oriented output to a bounded view that keeps every byte it shows: repeated-record foldi | miscutils | yes |
| [`bt`](../families/miscutils.md#bt) | scan [-t SEC] [--le\|--classic] \| traffic\|sniff -r PCAP\|-i HCI\|-\|-w OUT [-D] | miscutils | stock |
| [`buildinfo`](../families/miscutils.md#buildinfo) | Report the toolchain and module provenance of an executable | miscutils | stock |
| [`bus`](../families/miscutils.md#bus) | {caps\|list\|send\|recv\|xfer\|ctl\|tap\|replay} [OPTS] [URI] [ARGS...] | miscutils | stock |
| [`cert`](../families/miscutils.md#cert) | Inspects a certificate or chain: subject, issuer, validity, SANs, key type and size, and the days re | miscutils | yes |
| [`chat`](../families/miscutils.md#chat) | EXPECT [SEND [EXPECT [SEND]]...] | miscutils | stock |
| [`check`](../families/miscutils.md#check) | Runs a table of test cases from a file or stdin: `-f FILE`, `-v` to show the output of failing cases | miscutils | yes |
| [`checkpoint`](../families/miscutils.md#checkpoint) | Content-addressed file snapshots under DIR (default .busybox-agent) | miscutils | yes |
| [`clip`](../families/miscutils.md#clip) | Moves text between stdin/stdout and the clipboard of the terminal the user is actually sitting at: ` | miscutils | yes |
| [`codec`](../families/miscutils.md#codec) | Encodes and decodes base64/base32/hex/URL/HTML entities, with streaming input. | miscutils | yes |
| [`codestat`](../families/miscutils.md#codestat) | Smaller sibling of `scc`: per-language totals with a machine-readable output. | miscutils | yes |
| [`conspy`](../families/miscutils.md#conspy) | A text-mode VNC like program for Linux virtual consoles. | miscutils | stock |
| [`crond`](../families/miscutils.md#crond) | IF_FEATURE_CROND_D( | miscutils | yes |
| [`crontab`](../families/miscutils.md#crontab) | FILE	Replace crontab by FILE ('-': stdin) | miscutils | yes |
| [`csv`](../families/miscutils.md#csv) | Reads CSV as JSON, queries columns, and writes CSV back with correct quoting. | miscutils | yes |
| [`ctraudit`](../families/miscutils.md#ctraudit) | Audit container, jail, or sandbox isolation posture (read-only) | miscutils | yes |
| [`dc`](../families/miscutils.md#dc) | IF_FEATURE_DC_BIG("[-x] ")"[-eSCRIPT]... [-fFILE]... [FILE]... | miscutils | yes |
| [`demangle`](../families/miscutils.md#demangle) | Demangle Itanium C++, Rust and Go symbols (stdin if no arg) | miscutils | stock |
| [`devfsd`](../families/miscutils.md#devfsd) | mntpnt [-v]" IF_DEVFSD_FG_NP("[-fg][-np]") | miscutils | stock |
| [`devmem`](../families/miscutils.md#devmem) | ADDRESS [WIDTH [VALUE]] | miscutils | stock |
| [`diffstat`](../families/miscutils.md#diffstat) | Summarises a unified diff: files, added and removed lines, per file and total. | miscutils | yes |
| [`difft`](../families/miscutils.md#difft) | A structural diff that compares syntax trees, so reformatting does not obscure a semantic change. | miscutils | yes |
| [`doctor`](../families/miscutils.md#doctor) | Checks this binary's own environment: which applets are present, which managed tools resolve on PATH | miscutils | yes |
| [`dotenv`](../families/miscutils.md#dotenv) | Reads, validates and exports `.env` files, and can print them as JSON or shell. | miscutils | yes |
| [`duckdb`](../families/miscutils.md#duckdb) | Runs analytical SQL over Parquet, CSV and JSON through the embedded engine, distinguishing `:memory: | miscutils | yes |
| [`elf`](../families/miscutils.md#elf) | Dump the structure of an ELF, PE or Mach-O file (format auto-detected) | miscutils | stock |
| [`elfinfo`](../families/miscutils.md#elfinfo) | Inspect ELF or Mach-O binary hardening, interpreter, NEEDED libs & RPATH | miscutils | stock |
| [`entropy`](../families/miscutils.md#entropy) | Per-block Shannon entropy (0.00-8.00 bits/byte) | miscutils | stock |
| [`fbsplash`](../families/miscutils.md#fbsplash) | BAR_LEFT,BAR_TOP,BAR_WIDTH,BAR_HEIGHT | miscutils | stock |
| [`fd`](../families/miscutils.md#fd) | `fd [PATTERN] [PATH]`: find files by name or regex, with `--type`, `--ext`, `--depth`, `--hidden`, ` | miscutils | yes |
| [`file`](../families/miscutils.md#file) | Identifies a file's type from its content: magic bytes, text vs binary, archive and container format | miscutils | yes |
| [`files`](../families/miscutils.md#files) | Enumerates files under a tree with filters (name, extension, size, depth) and JSON output. | miscutils | yes |
| [`flash_eraseall`](../families/miscutils.md#flash-eraseall) | Erase an MTD device | miscutils | stock |
| [`flash_lock`](../families/miscutils.md#flash-lock) | MTD_DEVICE OFFSET SECTORS | miscutils | stock |
| [`flash_unlock`](../families/miscutils.md#flash-unlock) | MTD_DEVICE | miscutils | stock |
| [`flashcp`](../families/miscutils.md#flashcp) | Copy FILE to MTD device | miscutils | stock |
| [`fswatch`](../families/miscutils.md#fswatch) | Waits for file events under a path and prints them; the primitive behind "wait until this appears". | miscutils | yes |
| [`fzf`](../families/miscutils.md#fzf) | A fuzzy filter over stdin with `--filter`, `--select-1`, and a non-interactive mode for scripts. | miscutils | yes |
| [`getfattr`](../families/miscutils.md#getfattr) | Get extended attributes | miscutils | stock |
| [`git`](../families/miscutils.md#git) | A safe subset of git for inspection and small writes: `status`, `log`, `diff`, `show`, `blame`, `gre | miscutils | yes |
| [`gron`](../families/miscutils.md#gron) | Flattens JSON into `path = value` lines, and reconstructs it (`--ungron`). | miscutils | yes |
| [`hdparm`](../families/miscutils.md#hdparm) | IF_FEATURE_HDPARM_HDIO_GETSET_DMA( | miscutils | stock |
| [`hexedit`](../families/miscutils.md#hexedit) | FILE | miscutils | stock |
| [`i2cdetect`](../families/miscutils.md#i2cdetect) | Detect I2C chips | miscutils | stock |
| [`i2cdump`](../families/miscutils.md#i2cdump) | Examine I2C registers | miscutils | stock |
| [`i2cget`](../families/miscutils.md#i2cget) | Read from I2C/SMBus chip registers | miscutils | stock |
| [`i2cset`](../families/miscutils.md#i2cset) | Set I2C registers | miscutils | stock |
| [`i2ctransfer`](../families/miscutils.md#i2ctransfer) | Read/write I2C data in one transfer | miscutils | stock |
| [`index`](../families/miscutils.md#index) | Builds and queries a persistent index of a tree: definitions, imports and references, so later queri | miscutils | yes |
| [`inotifyd`](../families/miscutils.md#inotifyd) | PROG FILE1[:MASK]... | miscutils | stock |
| [`ipc`](../families/miscutils.md#ipc) | {send\|recv\|listen\|shm-get\|shm-set\|dbus-call\|xpc-call} [OPTS] TARGET [ARGS] | miscutils | stock |
| [`jail`](../families/miscutils.md#jail) | Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns) | miscutils | yes |
| [`job`](../families/miscutils.md#job) | Starts a command that must outlive one call and keeps the handle: `start` (with `--interactive` to k | miscutils | yes |
| [`jq`](../families/miscutils.md#jq) | Command-line JSON processor (libjq 1.7.1 + PCRE2) | miscutils | yes |
| [`just`](../families/miscutils.md#just) | A `just`-compatible task runner: lists and runs recipes from a `justfile`, including dependencies an | miscutils | yes |
| [`kevent`](../families/miscutils.md#kevent) | Stream unified kernel hotplug, network route/link, and filesystem events | miscutils | stock |
| [`less`](../families/miscutils.md#less) | N" IF_FEATURE_LESS_TRUNCATE("S") IF_FEATURE_LESS_RAW("R") "h~] [FILE]... | miscutils | stock |
| [`lsscsi`](../families/miscutils.md#lsscsi) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | miscutils | stock |
| [`lua`](../families/miscutils.md#lua) | Runs a Lua 5.4 script or expression with the toolbelt exposed as a `bb` table — JSON, PCRE2, SQLite, | miscutils | yes |
| [`lz4`](../families/miscutils.md#lz4) | Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases) | miscutils | stock |
| [`lz4cat`](../families/miscutils.md#lz4cat) | Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases) | miscutils | stock |
| [`macho`](../families/miscutils.md#macho) | Dump the structure of an ELF, PE or Mach-O file (format auto-detected) | miscutils | stock |
| [`makedevs`](../families/miscutils.md#makedevs) | NAME TYPE MAJOR MINOR FIRST LAST [s] | miscutils | stock |
| [`man`](../families/miscutils.md#man) | Display manual page | miscutils | stock |
| [`mark`](../families/miscutils.md#mark) | Names a moment in the current run's timeline. Inside `run` (`BUSYBOX_RUN_DIR` set) it appends `<micr | miscutils | yes |
| [`microcom`](../families/miscutils.md#microcom) | A minimal serial terminal for a device file: baud, parity, and a raw mode that passes bytes through. | miscutils | yes |
| [`mim`](../families/miscutils.md#mim) | Run a script from a Makefile-like specification file | miscutils | stock |
| [`mlr`](../families/miscutils.md#mlr) | Miller-style record operations: `cut`, `head`, `sort`, `stats1`, `put` with a small DSL, over CSV/JS | miscutils | yes |
| [`mt`](../families/miscutils.md#mt) | Control magnetic tape drive operation | miscutils | stock |
| [`mtr`](../families/miscutils.md#mtr) | Multi-round network path tracer with per-hop RTT, loss %, and ECMP tree | miscutils | yes |
| [`nanddump`](../families/miscutils.md#nanddump) | Dump MTD_DEVICE | miscutils | stock |
| [`nandwrite`](../families/miscutils.md#nandwrite) | Write to MTD_DEVICE | miscutils | stock |
| [`ninja`](../families/miscutils.md#ninja) | A `ninja`-compatible build runner over `build.ninja`: targets, `-j`, and the `-t` tool mode. | miscutils | yes |
| [`ns`](../families/miscutils.md#ns) | Uniform cross-OS namespace, sandbox, and jail manager (aliases: jail, ns) | miscutils | yes |
| [`oci`](../families/miscutils.md#oci) | inspect\|layers\|audit [--ca FILE] [-k] [-J] OCI_DIR\|URL | miscutils | yes |
| [`openssl`](../families/miscutils.md#openssl) | SUBCMD [ARGS...] | miscutils | stock |
| [`outline`](../families/miscutils.md#outline) | Lists a file's definitions with `line`, `end_line`, byte offset and a version: `-f text\|json`, `-k K | miscutils | yes |
| [`partprobe`](../families/miscutils.md#partprobe) | DEVICE... | miscutils | stock |
| [`patchcheck`](../families/miscutils.md#patchcheck) | Validates every `*.patch` in a directory: that the numbering has no gaps, that each patch applies cl | miscutils | yes |
| [`pbcopy`](../families/miscutils.md#pbcopy) | The macOS spelling of `clip copy`: reads stdin to the clipboard. On a Mac it is the native pbcopy; h | miscutils | yes |
| [`pbpaste`](../families/miscutils.md#pbpaste) | The macOS spelling of `clip paste`: writes the clipboard to stdout. | miscutils | yes |
| [`pe`](../families/miscutils.md#pe) | Dump the structure of an ELF, PE or Mach-O file (format auto-detected) | miscutils | stock |
| [`plan`](../families/miscutils.md#plan) | Turns a described multi-step task into a checklist an agent can execute and update, keeping the plan | miscutils | yes |
| [`prek`](../families/miscutils.md#prek) | install [-t TYPE] \| uninstall [-t TYPE] \| run [HOOK\|--all-files\|--files F...] | miscutils | stock |
| [`prof`](../families/miscutils.md#prof) | `prof` (alias `profile`): pokes, profiles and examines running and guest-launched programs. `top` fo | miscutils | yes |
| [`profile`](../families/miscutils.md#profile) | Cross-platform profiler, flame graph, memory & benchmark toolkit | miscutils | yes |
| [`proto`](../families/miscutils.md#proto) | Decode a protobuf message without its schema | miscutils | yes |
| [`raidautorun`](../families/miscutils.md#raidautorun) | DEVICE | miscutils | stock |
| [`readahead`](../families/miscutils.md#readahead) | Preload FILEs to RAM | miscutils | yes |
| [`redteam`](../families/miscutils.md#redteam) | The offensive posture engine: modules for recon, privesc, config and exposure plus `harden`, `harves | miscutils | yes |
| [`rfkill`](../families/miscutils.md#rfkill) | COMMAND [INDEX\|TYPE] | miscutils | stock |
| [`rg`](../families/miscutils.md#rg) | `rg PATTERN [PATH]`: recursive regex search with context, globs, type filters, `--json`, `--count`,  | miscutils | yes |
| [`runlevel`](../families/miscutils.md#runlevel) | Find the current and previous system runlevel | miscutils | yes |
| [`rx`](../families/miscutils.md#rx) | FILE | miscutils | stock |
| [`scc`](../families/miscutils.md#scc) | Counts source lines, comments and blanks per language, with a total and a ratio. | miscutils | yes |
| [`sd`](../families/miscutils.md#sd) | A replacement tool with `sd FROM TO [FILES]`, literal by default, `-p` for preview and no in-place e | miscutils | yes |
| [`search`](../families/miscutils.md#search) | A single search entry point over a tree with the same result shape as `rg`: pattern or regex, path f | miscutils | yes |
| [`secscan`](../families/miscutils.md#secscan) | Audit files, directories, or /proc/*/environ for leaked secrets (redacted) | miscutils | yes |
| [`seedrng`](../families/miscutils.md#seedrng) | Seed the kernel RNG from seed files | miscutils | stock |
| [`semver`](../families/miscutils.md#semver) | Parses, compares and bumps semantic versions, including ranges and prerelease ordering. | miscutils | yes |
| [`serial`](../families/miscutils.md#serial) | {list\|send\|recv\|xfer\|pins\|break} [PORT] [OPTS] | miscutils | stock |
| [`setfattr`](../families/miscutils.md#setfattr) | Set extended attributes | miscutils | stock |
| [`setserial`](../families/miscutils.md#setserial) | Print or set serial port parameters | miscutils | stock |
| [`sg`](../families/miscutils.md#sg) | Structural AST code search, YAML rule scan, and rewrite (53 languages) | miscutils | yes |
| [`shellcheck`](../families/miscutils.md#shellcheck) | Static analysis linter for shell scripts (`shellcheck`) | miscutils | stock |
| [`snappy`](../families/miscutils.md#snappy) | Decompress Snappy data (raw block or framed) to stdout | miscutils | stock |
| [`snapshot`](../families/miscutils.md#snapshot) | Hashes a tree into a snapshot (`-d DIR`, `-o FILE`, `.gitignore` honoured, `--format json`) or diffs | miscutils | yes |
| [`sqlite`](../families/miscutils.md#sqlite) | Runs SQL against a database file or `:memory:`, with output as a table, CSV or JSON. | miscutils | yes |
| [`sqlite3`](../families/miscutils.md#sqlite3) | Run SQL queries or inspect an embedded SQLite 3 database | miscutils | yes |
| [`strace`](../families/miscutils.md#strace) | (-p PID[,PID...] \| -r FILE \| PROG [ARGS]) | miscutils | yes |
| [`strings`](../families/miscutils.md#strings) | Display printable strings in a binary file | miscutils | stock |
| [`syntax`](../families/miscutils.md#syntax) | Verify that scripts parse before they are run | miscutils | stock |
| [`term`](../families/miscutils.md#term) | Reports the session this process is attached to: class (`none`, `dumb`, `xterm`, `screen`, `tmux`, ` | miscutils | yes |
| [`time`](../families/miscutils.md#time) | Measures one command: wall clock, user and system CPU, peak RSS, and the exit status, in a form a sc | miscutils | yes |
| [`tree`](../families/miscutils.md#tree) | Prints a directory tree with depth, pattern and size limits, in text or JSON. | miscutils | yes |
| [`ts`](../families/miscutils.md#ts) | Prefixes each line of stdin with an elapsed-time or wall-clock stamp. | miscutils | yes |
| [`ttysize`](../families/miscutils.md#ttysize) | Print dimensions of stdin tty, or 80x24 | miscutils | stock |
| [`tun`](../families/miscutils.md#tun) | {info\|tap\|send\|recv} [IFNAME] [OPTS] | miscutils | stock |
| [`ubiattach`](../families/miscutils.md#ubiattach) | Attach MTD device to UBI | miscutils | stock |
| [`ubidetach`](../families/miscutils.md#ubidetach) | Detach MTD device from UBI | miscutils | stock |
| [`ubimkvol`](../families/miscutils.md#ubimkvol) | Create UBI volume | miscutils | stock |
| [`ubirename`](../families/miscutils.md#ubirename) | UBI_DEVICE OLD_VOLNAME NEW_VOLNAME [OLD2 NEW2]... | miscutils | stock |
| [`ubirmvol`](../families/miscutils.md#ubirmvol) | Remove UBI volume | miscutils | stock |
| [`ubirsvol`](../families/miscutils.md#ubirsvol) | Resize UBI volume | miscutils | stock |
| [`ubiupdatevol`](../families/miscutils.md#ubiupdatevol) | Update UBI volume | miscutils | stock |
| [`unlz4`](../families/miscutils.md#unlz4) | Decompress an LZ4 frame to stdout (unlz4 and lz4cat are aliases) | miscutils | stock |
| [`unsnappy`](../families/miscutils.md#unsnappy) | Decompress Snappy data (raw block or framed) to stdout | miscutils | stock |
| [`volname`](../families/miscutils.md#volname) | Show CD volume name of the DEVICE (default /dev/cdrom) | miscutils | stock |
| [`waitfor`](../families/miscutils.md#waitfor) | Blocks until a condition holds — a file exists, a line appears in a log, a port answers — or a timeo | miscutils | yes |
| [`watchdog`](../families/miscutils.md#watchdog) | Periodically write to watchdog device DEV | miscutils | stock |
| [`why`](../families/miscutils.md#why) | Explains one error id or code: what it means, where it comes from, what to do. | miscutils | yes |
| [`wifi`](../families/miscutils.md#wifi) | Debug a Wi-Fi association from both sides, on the host and on the air. `ap` enumerates BSSIDs from a | miscutils | stock |
| [`xml`](../families/miscutils.md#xml) | Query, convert and edit XML, with namespaces and attributes addressable. | miscutils | yes |
| [`yq`](../families/miscutils.md#yq) | A yq-compatible path query and edit tool for YAML and JSON. | miscutils | yes |
| [`zdiff`](../families/miscutils.md#zdiff) | Compare possibly compressed files | miscutils | yes |
| [`zgrep`](../families/miscutils.md#zgrep) | Search possibly compressed files for PATTERN | miscutils | yes |
| [`zless`](../families/miscutils.md#zless) | View possibly compressed files with less | miscutils | yes |
| [`depmod`](../families/modutils.md#depmod) | Generate modules.dep, alias, and symbols files | modutils | stock |
| [`insmod`](../families/modutils.md#insmod) | IF_FEATURE_2_4_MODULES("[-fkvqLx] MODULE") | modutils | stock |
| [`lsmod`](../families/modutils.md#lsmod) | List loaded kernel modules | modutils | stock |
| [`modinfo`](../families/modutils.md#modinfo) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | modutils | stock |
| [`modprobe`](../families/modutils.md#modprobe) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | modutils | stock |
| [`rmmod`](../families/modutils.md#rmmod) | MODULE... | modutils | stock |
| [`addr`](../families/networking.md#addr) | <IPv4\|IPv6\|CIDR\|MAC\|ASn\|COMM\|HEX\|BIN>   Auto-detect & color-inspect | networking | yes |
| [`arp`](../families/networking.md#arp) | query\|get TARGET [--active] [OPTS]      Query IP/CIDR/MAC/host | networking | yes |
| [`arping`](../families/networking.md#arping) | Send ARP requests/replies | networking | yes |
| [`brctl`](../families/networking.md#brctl) | COMMAND [BRIDGE [ARGS]] | networking | stock |
| [`catch`](../families/networking.md#catch) | Receives a callback: listens on a port, prints the request, and can answer with a fixed response or  | networking | yes |
| [`cidr`](../families/networking.md#cidr) | <IPv4\|IPv6\|CIDR\|MAC\|ASn\|COMM\|HEX\|BIN>   Auto-detect & color-inspect | networking | yes |
| [`conntrack`](../families/networking.md#conntrack) | Inspect kernel connection tracking table (with NAT reply tuples) | networking | yes |
| [`curl`](../families/networking.md#curl) | HTTP(S) client: GET/POST/PUT/DELETE, headers, `--data`, `-o`, `--json`, redirects, and a bounded bod | networking | yes |
| [`dhcpdiag`](../families/networking.md#dhcpdiag) | DHCPv4/DHCPv6 prober, partial-failure diagnostician, PCAP analyzer & fixer | networking | yes |
| [`dhcpprobe`](../families/networking.md#dhcpprobe) | DHCPv4/DHCPv6 prober, partial-failure diagnostician, PCAP analyzer & fixer | networking | yes |
| [`dial`](../families/networking.md#dial) | Opens a connection and reports what happened: connect time, TLS, banner, and the first bytes either  | networking | yes |
| [`dig`](../families/networking.md#dig) | IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER] | networking | yes |
| [`dnsd`](../families/networking.md#dnsd) | Small static DNS server daemon | networking | stock |
| [`dnsdomainname`](../families/networking.md#dnsdomainname) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | networking | stock |
| [`dnsq`](../families/networking.md#dnsq) | Look up DNS records and log the answers | networking | yes |
| [`ether-wake`](../families/networking.md#ether-wake) | Send a magic packet to wake up sleeping machines. | networking | yes |
| [`ethtool`](../families/networking.md#ethtool) | Inspect network interface link, driver, offloads, and statistics | networking | yes |
| [`fakeidentd`](../families/networking.md#fakeidentd) | Provide fake ident (auth) service | networking | yes |
| [`fetch`](../families/networking.md#fetch) | A fuller HTTP/FTP/SSH-SFTP client: upload and download, resume, authentication, proxies, and `--form | networking | yes |
| [`ftpd`](../families/networking.md#ftpd) | IF_NOT_FEATURE_FTPD_AUTHENTICATION( | networking | yes |
| [`ftpget`](../families/networking.md#ftpget) | Download a file via FTP | networking | yes |
| [`ftpput`](../families/networking.md#ftpput) | Upload a file to a FTP server | networking | yes |
| [`fwstat`](../families/networking.md#fwstat) | Read-only firewall, IPVS, and eBPF/XDP dataplane inspector | networking | yes |
| [`gh`](../families/networking.md#gh) | auth\|api\|pr\|issue\|release\|run\|repo\|search [SUBCMD] [OPTS] | networking | stock |
| [`grpc`](../families/networking.md#grpc) | Schema-less HTTP/2 gRPC & protobuf wire client | networking | yes |
| [`host`](../families/networking.md#host) | IF_FEATURE_NSLOOKUP_BIG("[-type=QUERY_TYPE] [-debug] ") "HOST [DNS_SERVER] | networking | yes |
| [`hostname`](../families/networking.md#hostname) | Show or set hostname or DNS domain name | networking | stock |
| [`http`](../families/networking.md#http) | A raw HTTP request tool: method, URL, headers, body, and the full response with the status, headers  | networking | yes |
| [`httpd`](../families/networking.md#httpd) | A small static HTTP server: `-p PORT`, `-h DIR`, index files, directory listing, ranges, ETag/Last-M | networking | yes |
| [`ifconfig`](../families/networking.md#ifconfig) | IF_FEATURE_IFCONFIG_STATUS("[-a]") " [IFACE] [ADDRESS] | networking | yes |
| [`ifdown`](../families/networking.md#ifdown) | IF_FEATURE_IFUPDOWN_MAPPING( | networking | stock |
| [`ifenslave`](../families/networking.md#ifenslave) | Configure network interfaces for parallel routing | networking | stock |
| [`ifplugd`](../families/networking.md#ifplugd) | Network interface plug detection daemon | networking | stock |
| [`ifup`](../families/networking.md#ifup) | IF_FEATURE_IFUPDOWN_MAPPING( | networking | stock |
| [`imds`](../families/networking.md#imds) | Audit cloud metadata reachability and IMDSv1 vs IMDSv2 enforcement | networking | yes |
| [`inetd`](../families/networking.md#inetd) | Listen for network connections and launch programs | networking | yes |
| [`ip`](../families/networking.md#ip) | OPTIONS := -f[amily] inet\|inet6\|link \| -o[neline] \| -s[tats] \| -d[etails] \| -j[son] \| -n NETNS | networking | yes |
| [`ipaddr`](../families/networking.md#ipaddr) | add\|del IFADDR dev IFACE \| show\|flush [dev IFACE] [to PREFIX] | networking | yes |
| [`ipcalc`](../families/networking.md#ipcalc) | IF_FEATURE_IPCALC_FANCY("[/PREFIX]") " [NETMASK] | networking | stock |
| [`iperf`](../families/networking.md#iperf) | Measure TCP or UDP throughput between two machines | networking | yes |
| [`iplink`](../families/networking.md#iplink) | /*Usage:iplink*/"set IFACE [up\|down] [arp on\|off] [multicast on\|off] | networking | yes |
| [`ipneigh`](../families/networking.md#ipneigh) | show\|flush [to PREFIX] [dev DEV] [nud STATE] | networking | yes |
| [`iproute`](../families/networking.md#iproute) | list\|flush\|add\|del\|change\|append\|replace\|test ROUTE | networking | yes |
| [`iprule`](../families/networking.md#iprule) | SELECTOR := [from PREFIX] [to PREFIX] [tos TOS] [fwmark FWMARK[/MASK]] | networking | yes |
| [`iptunnel`](../families/networking.md#iptunnel) | add\|change\|del\|show [NAME] | networking | yes |
| [`k8sprobe`](../families/networking.md#k8sprobe) | Audit Kubernetes ServiceAccount token, RBAC rules & kubelet posture | networking | yes |
| [`mcast`](../families/networking.md#mcast) | listen\|send\|craft\|service\|groups\|diagnose\|decode [OPTS] | networking | yes |
| [`mdns`](../families/networking.md#mdns) | Ask an mDNS question, print the answers | networking | yes |
| [`nameif`](../families/networking.md#nameif) | IF_NOT_FEATURE_NAMEIF_EXTENDED( | networking | stock |
| [`nbd-client`](../families/networking.md#nbd-client) | { [-b BLKSIZE] [-N NAME] [-t SEC] [-p] HOST [PORT] \| -d } BLOCKDEV | networking | stock |
| [`nc`](../families/networking.md#nc) | `nc`/`netcat`: TCP and UNIX-socket connect and listen, with `-l`, `-p`, `-U`, `-w`, and stdin/stdout | networking | yes |
| [`ndp`](../families/networking.md#ndp) | ra -I IFACE [-w SEC] [-J]                     Solicit & decode Router Advertisements | networking | yes |
| [`netaddr`](../families/networking.md#netaddr) | <IPv4\|IPv6\|CIDR\|MAC\|ASn\|COMM\|HEX\|BIN>   Auto-detect & color-inspect | networking | yes |
| [`netcat`](../families/networking.md#netcat) | IF_NC_EXTRA("[-iN] [-wN] ")IF_NC_SERVER("[-l] [-p PORT] ") | networking | yes |
| [`netcheck`](../families/networking.md#netcheck) | pmtu [-J46] [--min BYTES] [--max BYTES] [-t MS] HOST | networking | yes |
| [`netdiag`](../families/networking.md#netdiag) | dhcp\|dns\|bgp\|mcast\|udp\|tcp\|arp\|routing\|dualstack\|nat\|tls\|pcap\|all [OPTS] [TARGET] | networking | yes |
| [`netfix`](../families/networking.md#netfix) | dhcp\|dns\|bgp\|mcast\|udp\|tcp\|arp\|routing\|dualstack\|nat\|tls\|pcap\|all [OPTS] [TARGET] | networking | yes |
| [`netmap`](../families/networking.md#netmap) | Map network interfaces, peers, bridges, overlays, and container namespaces | networking | yes |
| [`netstat`](../families/networking.md#netstat) | Lists sockets and their owning processes, with TCP/UDP/UNIX tables and numeric output. | networking | yes |
| [`nslookup`](../families/networking.md#nslookup) | `nslookup`/`dig`/`host`: DNS queries for any record type, against a chosen server, with the full ans | networking | yes |
| [`nstat`](../families/networking.md#nstat) | Inspect kernel network SNMP/drop counters and deltas | networking | yes |
| [`ntpd`](../families/networking.md#ntpd) | IF_NOT_FEATURE_NTP_AUTH(" [-p PEER]...") | networking | stock |
| [`ping`](../families/networking.md#ping) | Sends ICMP echo requests with a count, interval and payload, and reports loss and the latency distri | networking | yes |
| [`ping6`](../families/networking.md#ping6) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | networking | yes |
| [`pktfix`](../families/networking.md#pktfix) | relay\|tcprelay\|tunnel\|pcap\|hex\|rules [OPTS] | networking | yes |
| [`pmtu`](../families/networking.md#pmtu) | pmtu [-J46] [--min BYTES] [--max BYTES] [-t MS] HOST | networking | yes |
| [`proxy`](../families/networking.md#proxy) | A forward proxy that speaks HTTP CONNECT and plain HTTP, with an allow list and optional authenticat | networking | yes |
| [`pscan`](../families/networking.md#pscan) | A TCP port scanner with CIDR and range targets, a port list, a connect timeout and a rate limit. | networking | yes |
| [`route`](../families/networking.md#route) | Shows and changes the routing table. | networking | yes |
| [`slattach`](../families/networking.md#slattach) | Configure serial line as SLIP network interface | networking | stock |
| [`sniff`](../families/networking.md#sniff) | Captures packets on an interface with a BPF filter and prints a decoded summary or pcap. | networking | yes |
| [`sntp`](../families/networking.md#sntp) | Query NTP servers (all at once) and report the time offset | networking | stock |
| [`ss`](../families/networking.md#ss) | Socket statistics and kernel TCP/UDP/Unix diagnostics | networking | yes |
| [`ssh`](../families/networking.md#ssh) | `ssh`/`sshd` pair: a client with key and password auth, and a server with an authorized-keys file an | networking | yes |
| [`sshd`](../families/networking.md#sshd) | Minimal SSH-2 server: the ssh client's transport with the roles | networking | yes |
| [`ssl_client`](../families/networking.md#ssl-client) | TLS 1.2/1.3 client tunnel backed by embedded Mbed TLS 3.6 | networking | yes |
| [`ssl_server`](../families/networking.md#ssl-server) | Inetd-style TLS 1.2/1.3 server backed by embedded Mbed TLS 3.6 | networking | yes |
| [`stun`](../families/networking.md#stun) | RFC 5389/5780 STUN client and NAT / CGNAT behavior classifier | networking | yes |
| [`tc`](../families/networking.md#tc) | OBJECT: qdisc\|class\|filter | networking | stock |
| [`tcpsvd`](../families/networking.md#tcpsvd) | Create TCP socket, bind to IP:PORT and listen for incoming connections. | networking | yes |
| [`telnet`](../families/networking.md#telnet) | IF_FEATURE_TELNET_AUTOLOGIN("[-a] [-l USER] ")"HOST [PORT] | networking | stock |
| [`telnetd`](../families/networking.md#telnetd) | Handle incoming telnet connections | networking | yes |
| [`tftp`](../families/networking.md#tftp) | IF_FEATURE_TFTP_GET("g") | networking | yes |
| [`tftpd`](../families/networking.md#tftpd) | Transfer a file on tftp client's request | networking | yes |
| [`traceroute`](../families/networking.md#traceroute) | Traces the path to a host with per-hop latency, ICMP or UDP probes, and a hop limit. | networking | yes |
| [`traceroute6`](../families/networking.md#traceroute6) | Trace the route to HOST | networking | yes |
| [`tunctl`](../families/networking.md#tunctl) | Create or delete TUN/TAP interfaces | networking | stock |
| [`tunfix`](../families/networking.md#tunfix) | relay\|tcprelay\|tunnel\|pcap\|hex\|rules [OPTS] | networking | yes |
| [`udpsvd`](../families/networking.md#udpsvd) | Create UDP socket, bind to IP:PORT and wait for incoming packets. | networking | yes |
| [`vconfig`](../families/networking.md#vconfig) | COMMAND [OPTIONS] | networking | stock |
| [`wg`](../families/networking.md#wg) | genkey\|pubkey\|genpsk\|show\|handshake\|ping\|up\|listen\|proxy\|exec [OPTIONS] | networking | yes |
| [`wget`](../families/networking.md#wget) | Downloads a URL with redirects, resume, timestamps, and a size limit. | networking | yes |
| [`whois`](../families/networking.md#whois) | Query WHOIS info about NAME | networking | stock |
| [`wireguard`](../families/networking.md#wireguard) | genkey\|pubkey\|genpsk\|show\|handshake\|ping\|up\|listen\|proxy\|exec [OPTIONS] | networking | yes |
| [`ws`](../families/networking.md#ws) | RFC 6455 WebSocket client | networking | yes |
| [`zcip`](../families/networking.md#zcip) | Manage a ZeroConf IPv4 link-local address | networking | stock |
| [`lpd`](../families/printutils.md#lpd) | SPOOLDIR [HELPER [ARGS]] | printutils | yes |
| [`lpq`](../families/printutils.md#lpq) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | printutils | stock |
| [`lpr`](../families/printutils.md#lpr) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | printutils | stock |
| [`cgstat`](../families/procps.md#cgstat) | Inspect cgroup limits, OOM/CPU-throttle events, and PSI pressure | procps | yes |
| [`free`](../families/procps.md#free) | Memory and swap usage with the cache accounted separately. | procps | yes |
| [`fuser`](../families/procps.md#fuser) | Find processes which use FILEs or PORTs | procps | yes |
| [`iostat`](../families/procps.md#iostat) | Per-device and per-CPU I/O statistics over an interval. | procps | yes |
| [`kill`](../families/procps.md#kill) | Send a signal (default: TERM) to given PIDs | procps | stock |
| [`killall`](../families/procps.md#killall) | Send a signal (default: TERM) to given processes | procps | stock |
| [`killall5`](../families/procps.md#killall5) | Send a signal (default: TERM) to all processes outside current session | procps | stock |
| [`lsof`](../families/procps.md#lsof) | Lists open files per process, including sockets and pipes. | procps | yes |
| [`minips`](../families/procps.md#minips) | Show list of processes | procps | yes |
| [`mpstat`](../families/procps.md#mpstat) | Per-CPU utilisation for one interval or a loop. | procps | yes |
| [`nmeter`](../families/procps.md#nmeter) | Monitor system in real time | procps | yes |
| [`pgrep`](../families/procps.md#pgrep) | `pgrep`/`pkill`: find or signal processes by name, pattern, user or parent. | procps | yes |
| [`pidof`](../families/procps.md#pidof) | IF_FEATURE_PIDOF_SINGLE("[-s] ")IF_FEATURE_PIDOF_OMIT("[-o PID] ")"[NAME]... | procps | stock |
| [`pkill`](../families/procps.md#pkill) | Send signal to processes selected by regex PATTERN | procps | yes |
| [`pmap`](../families/procps.md#pmap) | Display process memory usage | procps | stock |
| [`ports`](../families/procps.md#ports) | Lists listeners and their owning process, one line per port. | procps | yes |
| [`powertop`](../families/procps.md#powertop) | Analyze power consumption on Intel-based laptops | procps | stock |
| [`procinfo`](../families/procps.md#procinfo) | Shows one process: CPU time delta, children, memory, open sockets, and whether it is making progress | procps | yes |
| [`ps`](../families/procps.md#ps) | Show list of processes | procps | yes |
| [`pstree`](../families/procps.md#pstree) | Prints the process tree. | procps | yes |
| [`pwdx`](../families/procps.md#pwdx) | PID... | procps | yes |
| [`smemcap`](../families/procps.md#smemcap) | >SMEMDATA.TAR | procps | stock |
| [`sysctl`](../families/procps.md#sysctl) | Reads and writes kernel tunables. | procps | yes |
| [`top`](../families/procps.md#top) | A process table with CPU, memory, threads and state, in snapshot or repeated form. | procps | yes |
| [`uptime`](../families/procps.md#uptime) | System uptime, user count and load averages. | procps | yes |
| [`vmstat`](../families/procps.md#vmstat) | Virtual memory, scheduler and paging counters as a rate over an interval. | procps | yes |
| [`watch`](../families/procps.md#watch) | Run PROG periodically | procps | yes |
| [`chpst`](../families/runit.md#chpst) | Change the process state, run PROG | runit | yes |
| [`envdir`](../families/runit.md#envdir) | DIR PROG ARGS | runit | yes |
| [`envuidgid`](../families/runit.md#envuidgid) | USER PROG ARGS | runit | yes |
| [`runsv`](../families/runit.md#runsv) | DIR | runit | stock |
| [`runsvdir`](../families/runit.md#runsvdir) | Start a runsv process for each subdirectory. If it exits, restart it. | runit | stock |
| [`setuidgid`](../families/runit.md#setuidgid) | USER PROG ARGS | runit | yes |
| [`softlimit`](../families/runit.md#softlimit) | PROG ARGS | runit | yes |
| [`sv`](../families/runit.md#sv) | Control services monitored by runsv supervisor. | runit | stock |
| [`svc`](../families/runit.md#svc) | Control services monitored by runsv supervisor | runit | stock |
| [`svlogd`](../families/runit.md#svlogd) | Read log data from stdin and write to rotated log files in DIRs | runit | stock |
| [`svok`](../families/runit.md#svok) | SERVICE_DIR | runit | stock |
| [`chcon`](../families/selinux.md#chcon) | chcon [-chfRv] [-u USER] [-r ROLE] [-l RANGE] [-t TYPE] FILE... | selinux | stock |
| [`getenforce`](../families/selinux.md#getenforce) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`getsebool`](../families/selinux.md#getsebool) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`load_policy`](../families/selinux.md#load-policy) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`matchpathcon`](../families/selinux.md#matchpathcon) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`restorecon`](../families/selinux.md#restorecon) | Reset security contexts of files in pathname | selinux | stock |
| [`runcon`](../families/selinux.md#runcon) | runcon CONTEXT PROG ARGS | selinux | stock |
| [`selinuxenabled`](../families/selinux.md#selinuxenabled) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`sestatus`](../families/selinux.md#sestatus) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`setenforce`](../families/selinux.md#setenforce) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | selinux | stock |
| [`setfiles`](../families/selinux.md#setfiles) | IF_FEATURE_SETFILES_CHECK_OPTION( | selinux | stock |
| [`setsebool`](../families/selinux.md#setsebool) | boolean value | selinux | stock |
| [`ash`](../families/shell.md#ash) | Unix shell interpreter | shell | yes |
| [`bash`](../families/shell.md#bash) | Unix shell interpreter | shell | yes |
| [`cttyhack`](../families/shell.md#cttyhack) | Give PROG a controlling tty if possible. | shell | yes |
| [`hush`](../families/shell.md#hush) | Unix shell interpreter | shell | yes |
| [`sh`](../families/shell.md#sh) | Unix shell interpreter | shell | yes |
| [`klogd`](../families/sysklogd.md#klogd) | Log kernel messages to syslog | sysklogd | stock |
| [`logger`](../families/sysklogd.md#logger) | Write MESSAGE (or stdin) to syslog | sysklogd | stock |
| [`logread`](../families/sysklogd.md#logread) | Show messages in syslogd's circular buffer | sysklogd | stock |
| [`syslogd`](../families/sysklogd.md#syslogd) | System logging utility | sysklogd | stock |
| [`acpid`](../families/util-linux.md#acpid) | Listen to ACPI events and spawn specific helpers on event arrival | util-linux | stock |
| [`blkdiscard`](../families/util-linux.md#blkdiscard) | Discard sectors on DEVICE | util-linux | stock |
| [`blkid`](../families/util-linux.md#blkid) | Print UUIDs of all filesystems | util-linux | yes |
| [`blockdev`](../families/util-linux.md#blockdev) | OPTION BLOCKDEV | util-linux | stock |
| [`cal`](../families/util-linux.md#cal) | Display a calendar | util-linux | stock |
| [`chrt`](../families/util-linux.md#chrt) | Change scheduling priority and class (default RR) for a process | util-linux | stock |
| [`column`](../families/util-linux.md#column) | Format lines into columns | util-linux | yes |
| [`dmesg`](../families/util-linux.md#dmesg) | Print or control the kernel ring buffer | util-linux | stock |
| [`eject`](../families/util-linux.md#eject) | IF_FEATURE_EJECT_SCSI("[-s] ") "[-t] [-T] [DEVICE] | util-linux | stock |
| [`fallocate`](../families/util-linux.md#fallocate) | Preallocate space for FILE | util-linux | yes |
| [`fatattr`](../families/util-linux.md#fatattr) | Change file attributes on FAT filesystem | util-linux | yes |
| [`fatlabel`](../families/util-linux.md#fatlabel) | BLOCKDEV [LABEL] | util-linux | stock |
| [`fbset`](../families/util-linux.md#fbset) | Show and modify frame buffer settings | util-linux | stock |
| [`fdflush`](../families/util-linux.md#fdflush) | DEVICE | util-linux | stock |
| [`fdformat`](../families/util-linux.md#fdformat) | Format floppy disk | util-linux | stock |
| [`fdisk`](../families/util-linux.md#fdisk) | Change partition table | util-linux | yes |
| [`findfs`](../families/util-linux.md#findfs) | LABEL=label \| UUID=uuid | util-linux | stock |
| [`flock`](../families/util-linux.md#flock) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`freeramdisk`](../families/util-linux.md#freeramdisk) | DEVICE | util-linux | stock |
| [`fsck.minix`](../families/util-linux.md#fsckminix) | Check MINIX filesystem | util-linux | stock |
| [`fsfreeze`](../families/util-linux.md#fsfreeze) | Flush and halt writes to MOUNTPOINT | util-linux | stock |
| [`fstrim`](../families/util-linux.md#fstrim) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`getopt`](../families/util-linux.md#getopt) | IF_FEATURE_GETOPT_LONG( | util-linux | stock |
| [`hd`](../families/util-linux.md#hd) | FILE... | util-linux | yes |
| [`hexdump`](../families/util-linux.md#hexdump) | Display FILEs (or stdin) in a user specified format | util-linux | yes |
| [`hwclock`](../families/util-linux.md#hwclock) | Show or set hardware clock (RTC) | util-linux | yes |
| [`ionice`](../families/util-linux.md#ionice) | Change I/O priority and class | util-linux | stock |
| [`ipcrm`](../families/util-linux.md#ipcrm) | Upper-case options MQS remove an object by shmkey value. | util-linux | stock |
| [`ipcs`](../families/util-linux.md#ipcs) | Resource specification: | util-linux | stock |
| [`last`](../families/util-linux.md#last) | "IF_FEATURE_LAST_FANCY("[-HW] [-f FILE]") | util-linux | stock |
| [`linux32`](../families/util-linux.md#linux32) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`linux64`](../families/util-linux.md#linux64) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`losetup`](../families/util-linux.md#losetup) | losetup -c LOOPDEV: reread file size | util-linux | stock |
| [`lsblk`](../families/util-linux.md#lsblk) | List block devices | util-linux | yes |
| [`lspci`](../families/util-linux.md#lspci) | List all PCI devices | util-linux | yes |
| [`lsusb`](../families/util-linux.md#lsusb) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`mdev`](../families/util-linux.md#mdev) | IF_FEATURE_MDEV_DAEMON( | util-linux | stock |
| [`mesg`](../families/util-linux.md#mesg) | Control write access to your terminal | util-linux | stock |
| [`mkdosfs`](../families/util-linux.md#mkdosfs) | Make FAT filesystem | util-linux | stock |
| [`mke2fs`](../families/util-linux.md#mke2fs) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`mkfs.ext2`](../families/util-linux.md#mkfsext2) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`mkfs.minix`](../families/util-linux.md#mkfsminix) | Make MINIX filesystem | util-linux | stock |
| [`mkfs.reiser`](../families/util-linux.md#mkfsreiser) | Make ReiserFS V3 filesystem | util-linux | stock |
| [`mkfs.vfat`](../families/util-linux.md#mkfsvfat) | Make FAT filesystem | util-linux | stock |
| [`mkswap`](../families/util-linux.md#mkswap) | Prepare BLOCKDEV to be used as swap partition | util-linux | stock |
| [`more`](../families/util-linux.md#more) | View FILE (or stdin) one screenful at a time | util-linux | stock |
| [`mount`](../families/util-linux.md#mount) | Mount a filesystem. Filesystem autodetection requires /proc. | util-linux | yes |
| [`mountpoint`](../families/util-linux.md#mountpoint) | Check if DIR is a mountpoint | util-linux | stock |
| [`nologin`](../families/util-linux.md#nologin) | Politely refuse a login | util-linux | stock |
| [`nsenter`](../families/util-linux.md#nsenter) | IF_LONG_OPTS( | util-linux | stock |
| [`pivot_root`](../families/util-linux.md#pivot-root) | NEW_ROOT PUT_OLD | util-linux | stock |
| [`rdate`](../families/util-linux.md#rdate) | Set and print time from HOST using RFC 868 | util-linux | stock |
| [`rdev`](../families/util-linux.md#rdev) | Print the device node associated with the filesystem mounted at '/' | util-linux | stock |
| [`readprofile`](../families/util-linux.md#readprofile) | No usage text in the source: this applet takes no options, or takes them positionally, and its contr | util-linux | stock |
| [`renice`](../families/util-linux.md#renice) | Change scheduling priority of a running process | util-linux | stock |
| [`rev`](../families/util-linux.md#rev) | Reverse lines of FILE | util-linux | stock |
| [`rtcwake`](../families/util-linux.md#rtcwake) | Enter a system sleep state until specified wakeup time | util-linux | stock |
| [`run-init`](../families/util-linux.md#run-init) | Free initramfs and switch to another root fs: | util-linux | stock |
| [`script`](../families/util-linux.md#script) | Default OUTFILE is 'typescript' | util-linux | yes |
| [`scriptreplay`](../families/util-linux.md#scriptreplay) | TIMINGFILE [TYPESCRIPT [DIVISOR]] | util-linux | stock |
| [`setarch`](../families/util-linux.md#setarch) | PERSONALITY [-R] PROG ARGS | util-linux | stock |
| [`setpriv`](../families/util-linux.md#setpriv) | Run PROG with different privilege settings | util-linux | stock |
| [`setsid`](../families/util-linux.md#setsid) | Run PROG in a new session. PROG will have no controlling terminal | util-linux | yes |
| [`swaplabel`](../families/util-linux.md#swaplabel) | Show or set swap label on BLOCKDEV | util-linux | stock |
| [`swapoff`](../families/util-linux.md#swapoff) | Stop swapping on DEVICE | util-linux | stock |
| [`swapon`](../families/util-linux.md#swapon) | Start swapping on DEVICE | util-linux | stock |
| [`switch_root`](../families/util-linux.md#switch-root) | Free initramfs and switch to another root fs: | util-linux | stock |
| [`taskset`](../families/util-linux.md#taskset) | Set or get CPU affinity | util-linux | stock |
| [`uevent`](../families/util-linux.md#uevent) | uevent runs PROG for every netlink notification. | util-linux | stock |
| [`umount`](../families/util-linux.md#umount) | Unmount filesystems | util-linux | yes |
| [`unshare`](../families/util-linux.md#unshare) | Modify mount propagation in mount namespace | util-linux | stock |
| [`uuidgen`](../families/util-linux.md#uuidgen) | Generate a random UUID | util-linux | stock |
| [`wall`](../families/util-linux.md#wall) | Write content of FILE or stdin to all logged-in users | util-linux | stock |
| [`xxd`](../families/util-linux.md#xxd) | Hex dump FILE (or stdin) | util-linux | yes |
