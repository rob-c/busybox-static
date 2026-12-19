/*
 * bench-driver - measure process launch + run latency without contaminating it.
 *
 *   bench-driver [--json] [--stdout FILE] <runs> <warmup> <prog> [args...]
 *
 * Why this exists: `busybox bench` (and any shell loop) forks before it spawns,
 * which on Darwin costs as much as the thing being measured.  This driver does
 * one posix_spawn() per sample and nothing else, links only libSystem, and times
 * each sample with CLOCK_UPTIME_RAW - the clock that keeps counting while the
 * machine is asleep and is the one XNU's own tooling uses.
 *
 * stdout and stderr of the child are redirected to /dev/null by default: the
 * numbers are process-launch latency, not terminal or pipe throughput.  Pass
 * --stdout FILE to have the child's stdout land in a file instead (that is what
 * the capture benchmarks want, so a page of output still costs what it costs).
 *
 * Prints min/p50/p95/max in milliseconds, or JSON with --json.
 *
 * Portable: CLOCK_UPTIME_RAW exists only on Darwin, so Linux builds use
 * CLOCK_MONOTONIC.  Cross-compile it statically for the Docker guest with
 *   zig cc -target aarch64-linux-musl -static -O2 scripts/bench-driver.c \
 *          -o build/bench-driver-linux-arm64
 */
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

static int cmp_double(const void *a, const void *b)
{
	double x = *(const double *)a, y = *(const double *)b;
	return (x < y) ? -1 : (x > y);
}

#if defined(__APPLE__)
# define BB_BENCH_CLOCK CLOCK_UPTIME_RAW  /* keeps counting across sleep, XNU's own */
#else
# define BB_BENCH_CLOCK CLOCK_MONOTONIC
#endif

static double now_ms(void)
{
	struct timespec ts;
	clock_gettime(BB_BENCH_CLOCK, &ts);
	return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static void usage(void)
{
	fprintf(stderr,
		"usage: bench-driver [--json] [--stdout FILE] [--stdin FILE] "
		"[--env K=V]... RUNS WARMUP PROG [ARGS...]\n");
	exit(2);
}

int main(int argc, char **argv)
{
	int json = 0, i, argi = 1;
	const char *outfile = NULL, *infile = NULL;
	char *extra_env[32];
	int nextra = 0;

	for (; argi < argc; argi++) {
		if (strcmp(argv[argi], "--json") == 0)
			json = 1;
		else if (strcmp(argv[argi], "--stdout") == 0 && argi + 1 < argc)
			outfile = argv[++argi];
		else if (strcmp(argv[argi], "--stdin") == 0 && argi + 1 < argc)
			infile = argv[++argi];
		else if (strcmp(argv[argi], "--env") == 0 && argi + 1 < argc && nextra < 31)
			extra_env[nextra++] = argv[++argi];
		else if (strcmp(argv[argi], "--help") == 0)
			usage();
		else
			break;
	}
	if (argc - argi < 3)
		usage();

	int runs = atoi(argv[argi]);
	int warmup = atoi(argv[argi + 1]);
	char **progv = &argv[argi + 2];
	if (runs < 1)
		usage();

	/* child environment: ours, plus any --env overrides */
	char **envp = environ;
	char *envbuf[512];
	int envc = 0;
	if (nextra) {
		while (environ[envc] && envc < 500) {
			envbuf[envc] = environ[envc];
			envc++;
		}
		for (i = 0; i < nextra; i++)
			envbuf[envc++] = extra_env[i];
		envbuf[envc] = NULL;
		envp = envbuf;
	}

	double *samples = malloc(sizeof(double) * (size_t)runs);
	if (!samples) {
		perror("malloc");
		return 1;
	}

	int total = warmup + runs;
	for (i = 0; i < total; i++) {
		posix_spawn_file_actions_t fa;
		posix_spawn_file_actions_init(&fa);
		posix_spawn_file_actions_addopen(&fa, 0,
			infile ? infile : "/dev/null", O_RDONLY, 0);
		if (outfile) {
			posix_spawn_file_actions_addopen(&fa, 1, outfile,
				O_WRONLY | O_CREAT | O_TRUNC, 0644);
		} else {
			posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0);
		}
		posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0);

		posix_spawnattr_t at;
		posix_spawnattr_init(&at);
#if defined(__APPLE__)
		/* Darwin-only: close every inherited fd except the ones above.  Linux
		 * glibc/musl spell this "POSIX_SPAWN_CLOEXEC_DEFAULT" only on Apple, so
		 * elsewhere the driver relies on the descriptors it opened being the
		 * only ones it cares about. */
		posix_spawnattr_setflags(&at, POSIX_SPAWN_CLOEXEC_DEFAULT);
#endif

		double t0 = now_ms();
		pid_t pid;
		int rc = posix_spawnp(&pid, progv[0], &fa, &at, progv, envp);
		if (rc != 0) {
			fprintf(stderr, "bench-driver: posix_spawnp(%s): %s\n",
				progv[0], strerror(rc));
			return 1;
		}
		int status = 0;
		while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
			;
		double dt = now_ms() - t0;

		posix_spawn_file_actions_destroy(&fa);
		posix_spawnattr_destroy(&at);

		if (i >= warmup)
			samples[i - warmup] = dt;
	}

	qsort(samples, (size_t)runs, sizeof(double), cmp_double);
	double sum = 0;
	for (i = 0; i < runs; i++)
		sum += samples[i];
	int p50 = runs / 2;
	int p95 = (int)(runs * 0.95);
	if (p95 >= runs)
		p95 = runs - 1;

	if (json) {
		printf("{\"runs\":%d,\"warmup\":%d,\"min_ms\":%.3f,\"p50_ms\":%.3f,"
			"\"p95_ms\":%.3f,\"max_ms\":%.3f,\"mean_ms\":%.3f}\n",
			runs, warmup, samples[0], samples[p50], samples[p95],
			samples[runs - 1], sum / runs);
	} else {
		printf("min=%.3f p50=%.3f p95=%.3f max=%.3f mean=%.3f (runs=%d)\n",
			samples[0], samples[p50], samples[p95], samples[runs - 1],
			sum / runs, runs);
	}
	free(samples);
	return 0;
}
