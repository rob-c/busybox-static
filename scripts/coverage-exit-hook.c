/*
 * Coverage-only exit hook for busybox-static (built when COVERAGE=1).
 *
 * Why this exists: busybox's shells leave through _exit(), not exit().  LLVM's
 * source-based coverage runtime writes the .profraw from an atexit handler, so a
 * process that calls _exit() writes nothing at all - ash and hush would report
 * 0-2% coverage no matter how much of them the upstream test suites exercised.
 * (Measured: 2.53% for ash.c and 0.00% for hush.c with the suites passing 1597
 * checks.)  Defining _exit in the executable interposes the libSystem one for
 * calls made from our own objects, so the profile is written first.
 *
 * vfork() is interposed too, and replaced with fork().  A vfork child shares the
 * parent's memory until it execs, so letting it run the profile writer would
 * scribble on the suspended parent's heap.  fork() + a flag means the child of a
 * "vfork" skips the write; busybox only uses vfork to exec immediately, so all
 * that is lost is the profile of an exec-failure path.
 *
 * This file is linked into coverage builds only; it is never part of a release.
 */
#include <unistd.h>

extern void __llvm_profile_write_file(void);

static int in_vfork_child;

pid_t vfork(void);
pid_t vfork(void)
{
	pid_t p = fork();
	if (p == 0)
		in_vfork_child = 1;
	return p;
}

void _exit(int status);
void _exit(int status)
{
	if (!in_vfork_child)
		__llvm_profile_write_file();
	_Exit(status);
}
