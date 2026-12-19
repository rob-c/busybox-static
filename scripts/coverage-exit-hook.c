/*
 * Coverage-only exit, execve & virtual-fs/fault-injection hook for busybox-static
 * (linked ONLY when COVERAGE=1; never part of any release binary).
 *
 * 1. _exit / execve / vfork: ensures LLVM source-based coverage profiles are
 *    flushed even when applets/shells exit via _exit() or replace their image
 *    via execve() after fork().
 * 2. BB_COV_FS_ROOT=<dir>: when explicitly set by a coverage test, redirects
 *    hardcoded system paths (/var/lib/dpkg, /proc, /sys, /etc/fstab, /etc/mtab,
 *    /etc/fb.modes, /etc/shells, /etc/inetd.conf, /etc/bootchartd.conf, /dev/fb0)
 *    into <dir>/... so Linux/admin applets (dpkg, nmeter, sysctl, mpstat,
 *    iostat, vmstat, bootchartd, start-stop-daemon, mount, lsblk, fbset,
 *    netstat, route) can be thoroughly tested against synthetic fixtures in
 *    $TMPDIR without root or host modification and with zero src/ edits.
 *    If BB_COV_CHROOT_SLASH=1 is also set, chdir("/") redirects to <dir>.
 */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#if defined(__APPLE__)
# define __APPLE_USE_RFC_3542 1
# include <dlfcn.h>
# include <stddef.h>
# include <stdint.h>
# include <sys/ioctl.h>
# include <sys/select.h>
# include <sys/sockio.h>
# include <sys/socket.h>
# include <sys/sysctl.h>
# include <net/if.h>
# include <net/if_dl.h>
# include <net/route.h>
# include <netinet/in.h>
# include <ifaddrs.h>
#elif defined(__linux__)
# include <sys/syscall.h>
#endif

extern int __llvm_profile_write_file(void);

#if defined(__APPLE__)
typedef int (*execve_fn_t)(const char *, char *const[], char *const[]);
typedef int (*open_fn_t)(const char *, int, ...);
typedef FILE *(*fopen_fn_t)(const char *, const char *);
typedef int (*stat_fn_t)(const char *, struct stat *);
typedef int (*access_fn_t)(const char *, int);
typedef DIR *(*opendir_fn_t)(const char *);
typedef int (*unlink_fn_t)(const char *);
typedef int (*rename_fn_t)(const char *, const char *);
typedef int (*mkdir_fn_t)(const char *, mode_t);
typedef int (*chdir_fn_t)(const char *);
typedef ssize_t (*readlink_fn_t)(const char *, char *, size_t);
typedef int (*ioctl_fn_t)(int, unsigned long, ...);
typedef int (*socket_fn_t)(int, int, int);
typedef int (*bind_fn_t)(int, const struct sockaddr *, socklen_t);
typedef int (*pipe_fn_t)(int[2]);
typedef pid_t (*fork_fn_t)(void);
typedef int (*dup2_fn_t)(int, int);
typedef int (*connect_fn_t)(int, const struct sockaddr *, socklen_t);
typedef int (*listen_fn_t)(int, int);
typedef ssize_t (*read_fn_t)(int, void *, size_t);
typedef ssize_t (*write_fn_t)(int, const void *, size_t);
typedef ssize_t (*sendto_fn_t)(int, const void *, size_t, int, const struct sockaddr *, socklen_t);
typedef ssize_t (*recvfrom_fn_t)(int, void *, size_t, int, struct sockaddr *, socklen_t *);
typedef ssize_t (*recvmsg_fn_t)(int, struct msghdr *, int);
typedef int (*setsockopt_fn_t)(int, int, int, const void *, socklen_t);
typedef int (*accept_fn_t)(int, struct sockaddr *, socklen_t *);
typedef int (*select_fn_t)(int, fd_set *, fd_set *, fd_set *, struct timeval *);
typedef int (*getifaddrs_fn_t)(struct ifaddrs **);
typedef int (*sysctl_fn_t)(int *, u_int, void *, size_t *, void *, size_t);

static execve_fn_t real_execve;
static open_fn_t real_open;
static fopen_fn_t real_fopen;
static stat_fn_t real_stat;
static stat_fn_t real_lstat;
static access_fn_t real_access;
static opendir_fn_t real_opendir;
static unlink_fn_t real_unlink;
static rename_fn_t real_rename;
static mkdir_fn_t real_mkdir;
static chdir_fn_t real_chdir;
static readlink_fn_t real_readlink;
static ioctl_fn_t real_ioctl;
static socket_fn_t real_socket;
static bind_fn_t real_bind;
static pipe_fn_t real_pipe;
static fork_fn_t real_fork;
static dup2_fn_t real_dup2;
static connect_fn_t real_connect;
static listen_fn_t real_listen;
static read_fn_t real_read;
static write_fn_t real_write;
static sendto_fn_t real_sendto;
static recvfrom_fn_t real_recvfrom;
static recvmsg_fn_t real_recvmsg;
static setsockopt_fn_t real_setsockopt;
static accept_fn_t real_accept;
static select_fn_t real_select;
static getifaddrs_fn_t real_getifaddrs;
static sysctl_fn_t real_sysctl;

static const char *cov_fs_root;
static int cov_chroot_slash;
static int cov_ioctl_mock;
static const char *cov_ioctl_mock_val;
static int cov_sock_ioctl_mock;
static int cov_pf_route_write_mock;
static const char *cov_sysctl_neigh_mock;
static const char *cov_sysctl_route_mock;
static int cov_ping_dgram;
static int cov_ping_mock;
static int cov_ping_fd = -1;
static int cov_ping_af;
static int cov_ping_rx_idx;
static unsigned char cov_ping_tx[256];
static size_t cov_ping_tx_len;
static int cov_port_offset;

/* Optional coverage-only syscall fault injection: BB_COV_FAULT=op:nth:errno */
static char cov_fault_op[24];
static int cov_fault_nth;
static int cov_fault_errno;
static int cov_fault_count;

static int cov_parse_errno(const char *s)
{
	if (strcmp(s, "EACCES") == 0) return EACCES;
	if (strcmp(s, "EPERM") == 0) return EPERM;
	if (strcmp(s, "EAGAIN") == 0) return EAGAIN;
	if (strcmp(s, "EMFILE") == 0) return EMFILE;
	if (strcmp(s, "EBADF") == 0) return EBADF;
	if (strcmp(s, "EIO") == 0) return EIO;
	if (strcmp(s, "ENOSPC") == 0) return ENOSPC;
	if (strcmp(s, "ENOMEM") == 0) return ENOMEM;
	if (strcmp(s, "ENOENT") == 0) return ENOENT;
	if (strcmp(s, "EXDEV") == 0) return EXDEV;
	if (strcmp(s, "ECONNREFUSED") == 0) return ECONNREFUSED;
	if (strcmp(s, "EADDRINUSE") == 0) return EADDRINUSE;
	if (strcmp(s, "EINVAL") == 0) return EINVAL;
	return atoi(s);
}

static int cov_should_fault(const char *op)
{
	if (!cov_fault_op[0] || strcmp(cov_fault_op, op) != 0)
		return 0;
	cov_fault_count++;
	if (cov_fault_nth <= 0 || cov_fault_count == cov_fault_nth) {
		errno = cov_fault_errno ? cov_fault_errno : EIO;
		return 1;
	}
	return 0;
}

__attribute__((constructor))
static void cov_hook_init(void)
{
	const char *po, *flt;
	real_execve   = (execve_fn_t)dlsym(RTLD_NEXT, "execve");
	real_open     = (open_fn_t)dlsym(RTLD_NEXT, "open");
	real_fopen    = (fopen_fn_t)dlsym(RTLD_NEXT, "fopen");
	real_stat     = (stat_fn_t)dlsym(RTLD_NEXT, "stat");
	real_lstat    = (stat_fn_t)dlsym(RTLD_NEXT, "lstat");
	real_access   = (access_fn_t)dlsym(RTLD_NEXT, "access");
	real_opendir  = (opendir_fn_t)dlsym(RTLD_NEXT, "opendir");
	real_unlink   = (unlink_fn_t)dlsym(RTLD_NEXT, "unlink");
	real_rename   = (rename_fn_t)dlsym(RTLD_NEXT, "rename");
	real_mkdir    = (mkdir_fn_t)dlsym(RTLD_NEXT, "mkdir");
	real_chdir    = (chdir_fn_t)dlsym(RTLD_NEXT, "chdir");
	real_readlink = (readlink_fn_t)dlsym(RTLD_NEXT, "readlink");
	real_ioctl    = (ioctl_fn_t)dlsym(RTLD_NEXT, "ioctl");
	real_socket   = (socket_fn_t)dlsym(RTLD_NEXT, "socket");
	real_bind     = (bind_fn_t)dlsym(RTLD_NEXT, "bind");
	real_pipe     = (pipe_fn_t)dlsym(RTLD_NEXT, "pipe");
	real_fork     = (fork_fn_t)dlsym(RTLD_NEXT, "fork");
	real_dup2     = (dup2_fn_t)dlsym(RTLD_NEXT, "dup2");
	real_connect  = (connect_fn_t)dlsym(RTLD_NEXT, "connect");
	real_listen   = (listen_fn_t)dlsym(RTLD_NEXT, "listen");
	real_read     = (read_fn_t)dlsym(RTLD_NEXT, "read");
	real_write    = (write_fn_t)dlsym(RTLD_NEXT, "write");
	real_sendto   = (sendto_fn_t)dlsym(RTLD_NEXT, "sendto");
	real_recvfrom = (recvfrom_fn_t)dlsym(RTLD_NEXT, "recvfrom");
	real_recvmsg  = (recvmsg_fn_t)dlsym(RTLD_NEXT, "recvmsg");
	real_accept   = (accept_fn_t)dlsym(RTLD_NEXT, "accept");
	real_select   = (select_fn_t)dlsym(RTLD_NEXT, "select");
	real_getifaddrs = (getifaddrs_fn_t)dlsym(RTLD_NEXT, "getifaddrs");
	real_sysctl   = (sysctl_fn_t)dlsym(RTLD_NEXT, "sysctl");
	cov_fs_root      = getenv("BB_COV_FS_ROOT");
	cov_chroot_slash = (getenv("BB_COV_CHROOT_SLASH") != NULL);
	cov_ioctl_mock   = (getenv("BB_COV_IOCTL_MOCK") != NULL);
	cov_ioctl_mock_val = getenv("BB_COV_IOCTL_MOCK_VAL");
	cov_sock_ioctl_mock = (getenv("BB_COV_SOCK_IOCTL_MOCK") != NULL);
	cov_pf_route_write_mock = (getenv("BB_COV_PF_ROUTE_WRITE_MOCK") != NULL);
	cov_sysctl_neigh_mock = getenv("BB_COV_SYSCTL_NEIGH_MOCK");
	cov_sysctl_route_mock = getenv("BB_COV_SYSCTL_ROUTE_MOCK");
	cov_ping_dgram   = (getenv("BB_COV_PING_DGRAM") != NULL);
	cov_ping_mock    = (getenv("BB_COV_PING_MOCK") != NULL);
	po = getenv("BB_COV_PORT_OFFSET");
	cov_port_offset  = po ? atoi(po) : 0;
	flt = getenv("BB_COV_FAULT");
	if (flt && *flt) {
		const char *c1 = strchr(flt, ':');
		const char *c2 = c1 ? strchr(c1 + 1, ':') : NULL;
		if (c1 && c2 && (size_t)(c1 - flt) < sizeof(cov_fault_op)) {
			memcpy(cov_fault_op, flt, (size_t)(c1 - flt));
			cov_fault_op[c1 - flt] = '\0';
			cov_fault_nth = atoi(c1 + 1);
			cov_fault_errno = cov_parse_errno(c2 + 1);
		}
	}
}

static int is_prefix(const char *p, const char *pfx)
{
	size_t n = strlen(pfx);
	return strncmp(p, pfx, n) == 0 && (p[n] == '\0' || p[n] == '/');
}

static const char *cov_map_path(const char *path, char *buf, size_t sz, int allow_slash)
{
	if (!cov_fs_root || !path || path[0] != '/')
		return path;
	if ((allow_slash && cov_chroot_slash && strcmp(path, "/") == 0)
	 || is_prefix(path, "/var/lib/dpkg")
	 || is_prefix(path, "/proc")
	 || is_prefix(path, "/sys")
	 || strcmp(path, "/etc/fstab") == 0
	 || strcmp(path, "/etc/mtab") == 0
	 || strcmp(path, "/etc/fb.modes") == 0
	 || strncmp(path, "/etc/shells", 11) == 0
	 || strcmp(path, "/etc/inetd.conf") == 0
	 || strcmp(path, "/etc/bootchartd.conf") == 0
	 || strcmp(path, "/etc/resolv.conf") == 0
	 || strcmp(path, "/etc/adjtime") == 0
	 || strcmp(path, "/dev/fb0") == 0
	 || strcmp(path, "/dev/mem") == 0
	 || strcmp(path, "/dev/tty0") == 0
	 || strcmp(path, "/dev/console") == 0
	 || is_prefix(path, "/var/lock")
	 || strcmp(path, "/etc/man.config") == 0
	 || strcmp(path, "/etc/man.conf") == 0
	 || strcmp(path, "/etc/man_db.conf") == 0
	 || strcmp(path, "/etc/ssl/cert.pem") == 0
	 || strcmp(path, "/opt/homebrew/etc/ca-certificates/cert.pem") == 0
	 || strcmp(path, "/usr/local/etc/ca-certificates/cert.pem") == 0
	) {
		int n = snprintf(buf, sz, "%s%s", cov_fs_root, path);
		if (n > 0 && (size_t)n < sz)
			return buf;
	}
	return path;
}

int open(const char *path, int oflag, ...)
{
	char mapped[PATH_MAX];
	mode_t mode = 0;
	if (!real_open)
		real_open = (open_fn_t)dlsym(RTLD_NEXT, "open");
	if (cov_should_fault("open"))
		return -1;
	if (oflag & O_CREAT) {
		va_list ap;
		va_start(ap, oflag);
		mode = (mode_t)va_arg(ap, int);
		va_end(ap);
		return real_open(cov_map_path(path, mapped, sizeof(mapped), 0), oflag, mode);
	}
	return real_open(cov_map_path(path, mapped, sizeof(mapped), 0), oflag);
}

FILE *fopen(const char *path, const char *mode)
{
	char mapped[PATH_MAX];
	if (!real_fopen)
		real_fopen = (fopen_fn_t)dlsym(RTLD_NEXT, "fopen");
	return real_fopen(cov_map_path(path, mapped, sizeof(mapped), 0), mode);
}

int stat(const char *path, struct stat *st)
{
	char mapped[PATH_MAX];
	if (!real_stat)
		real_stat = (stat_fn_t)dlsym(RTLD_NEXT, "stat");
	if (cov_should_fault("stat"))
		return -1;
	return real_stat(cov_map_path(path, mapped, sizeof(mapped), 0), st);
}

int lstat(const char *path, struct stat *st)
{
	char mapped[PATH_MAX];
	if (!real_lstat)
		real_lstat = (stat_fn_t)dlsym(RTLD_NEXT, "lstat");
	return real_lstat(cov_map_path(path, mapped, sizeof(mapped), 0), st);
}

int access(const char *path, int amode)
{
	char mapped[PATH_MAX];
	if (!real_access)
		real_access = (access_fn_t)dlsym(RTLD_NEXT, "access");
	return real_access(cov_map_path(path, mapped, sizeof(mapped), 0), amode);
}

DIR *opendir(const char *path)
{
	char mapped[PATH_MAX];
	if (!real_opendir)
		real_opendir = (opendir_fn_t)dlsym(RTLD_NEXT, "opendir");
	return real_opendir(cov_map_path(path, mapped, sizeof(mapped), 0));
}

int unlink(const char *path)
{
	char mapped[PATH_MAX];
	if (!real_unlink)
		real_unlink = (unlink_fn_t)dlsym(RTLD_NEXT, "unlink");
	if (cov_should_fault("unlink"))
		return -1;
	return real_unlink(cov_map_path(path, mapped, sizeof(mapped), 0));
}

int rename(const char *oldp, const char *newp)
{
	char m1[PATH_MAX], m2[PATH_MAX];
	if (!real_rename)
		real_rename = (rename_fn_t)dlsym(RTLD_NEXT, "rename");
	if (cov_should_fault("rename"))
		return -1;
	return real_rename(cov_map_path(oldp, m1, sizeof(m1), 0),
	                   cov_map_path(newp, m2, sizeof(m2), 0));
}

int mkdir(const char *path, mode_t mode)
{
	char mapped[PATH_MAX];
	if (!real_mkdir)
		real_mkdir = (mkdir_fn_t)dlsym(RTLD_NEXT, "mkdir");
	if (cov_should_fault("mkdir"))
		return -1;
	return real_mkdir(cov_map_path(path, mapped, sizeof(mapped), 0), mode);
}

int chdir(const char *path)
{
	char mapped[PATH_MAX];
	if (!real_chdir)
		real_chdir = (chdir_fn_t)dlsym(RTLD_NEXT, "chdir");
	if (cov_should_fault("chdir"))
		return -1;
	return real_chdir(cov_map_path(path, mapped, sizeof(mapped), 1));
}

ssize_t readlink(const char *path, char *buf, size_t bufsiz)
{
	char mapped[PATH_MAX];
	if (!real_readlink)
		real_readlink = (readlink_fn_t)dlsym(RTLD_NEXT, "readlink");
	return real_readlink(cov_map_path(path, mapped, sizeof(mapped), 0), buf, bufsiz);
}

int ioctl(int fd, unsigned long req, ...)
{
	va_list ap;
	void *arg;
	int r;
	if (!real_ioctl)
		real_ioctl = (ioctl_fn_t)dlsym(RTLD_NEXT, "ioctl");
	va_start(ap, req);
	arg = va_arg(ap, void *);
	va_end(ap);
	r = real_ioctl(fd, req, arg);
	if (r < 0 && cov_ioctl_mock) {
		struct stat st;
		if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode)) {
			if (cov_ioctl_mock_val && arg) {
				unsigned long v = strtoul(cov_ioctl_mock_val, NULL, 0);
				*(unsigned long *)arg = v;
			}
			errno = 0;
			return 0;
		}
	}
	if (r < 0 && cov_sock_ioctl_mock) {
		struct stat st;
		if (fstat(fd, &st) == 0 && S_ISSOCK(st.st_mode)) {
			uint32_t req32 = (uint32_t)req;
			if (arg && (req32 == (uint32_t)SIOCGIFPSRCADDR || req32 == (uint32_t)SIOCGIFPDSTADDR)) {
				struct sockaddr_in *sin = (struct sockaddr_in *)&((struct ifreq *)arg)->ifr_addr;
				memset(sin, 0, sizeof(*sin));
				sin->sin_len = sizeof(*sin);
				sin->sin_family = AF_INET;
				sin->sin_addr.s_addr = htonl(req32 == (uint32_t)SIOCGIFPSRCADDR ? 0x7f000001U : 0x7f000002U);
			}
			errno = 0;
			return 0;
		}
	}
	return r;
}

int socket(int domain, int type, int protocol)
{
	if (!real_socket)
		real_socket = (socket_fn_t)dlsym(RTLD_NEXT, "socket");
	if (cov_should_fault("socket"))
		return -1;
	if ((cov_ping_dgram || cov_ping_mock) && type == SOCK_RAW
	 && ((domain == AF_INET && protocol == IPPROTO_ICMP)
	  || (domain == AF_INET6 && protocol == IPPROTO_ICMPV6))) {
		int fd = real_socket(domain, SOCK_DGRAM, protocol);
		if (fd < 0 && cov_ping_mock)
			fd = real_socket(domain, SOCK_DGRAM, 0);
		if (fd >= 0 && cov_ping_mock) {
			cov_ping_fd = fd;
			cov_ping_af = domain;
			cov_ping_rx_idx = 0;
		}
		return fd;
	}
	return real_socket(domain, type, protocol);
}

int bind(int sockfd, const struct sockaddr *addr, socklen_t addrlen)
{
	if (!real_bind)
		real_bind = (bind_fn_t)dlsym(RTLD_NEXT, "bind");
	if (cov_should_fault("bind"))
		return -1;
	if (cov_port_offset > 0 && addr) {
		if (addr->sa_family == AF_INET && addrlen >= sizeof(struct sockaddr_in)) {
			struct sockaddr_in sin;
			unsigned p;
			memcpy(&sin, addr, sizeof(sin));
			p = ntohs(sin.sin_port);
			if (p > 0 && p < 1024 && p + (unsigned)cov_port_offset < 65536) {
				sin.sin_port = htons((uint16_t)(p + (unsigned)cov_port_offset));
				return real_bind(sockfd, (const struct sockaddr *)&sin, sizeof(sin));
			}
		} else if (addr->sa_family == AF_INET6 && addrlen >= sizeof(struct sockaddr_in6)) {
			struct sockaddr_in6 sin6;
			unsigned p;
			memcpy(&sin6, addr, sizeof(sin6));
			p = ntohs(sin6.sin6_port);
			if (p > 0 && p < 1024 && p + (unsigned)cov_port_offset < 65536) {
				sin6.sin6_port = htons((uint16_t)(p + (unsigned)cov_port_offset));
				return real_bind(sockfd, (const struct sockaddr *)&sin6, sizeof(sin6));
			}
		}
	}
	return real_bind(sockfd, addr, addrlen);
}

int pipe(int fds[2])
{
	if (!real_pipe)
		real_pipe = (pipe_fn_t)dlsym(RTLD_NEXT, "pipe");
	if (cov_should_fault("pipe"))
		return -1;
	return real_pipe(fds);
}

pid_t fork(void)
{
	if (!real_fork)
		real_fork = (fork_fn_t)dlsym(RTLD_NEXT, "fork");
	if (cov_should_fault("fork"))
		return -1;
	return real_fork();
}

int dup2(int oldfd, int newfd)
{
	int r;
	if (!real_dup2)
		real_dup2 = (dup2_fn_t)dlsym(RTLD_NEXT, "dup2");
	if (cov_should_fault("dup2"))
		return -1;
	r = real_dup2(oldfd, newfd);
	if (r >= 0 && cov_ping_mock && oldfd == cov_ping_fd)
		cov_ping_fd = newfd;
	return r;
}

int setsockopt(int sockfd, int level, int optname, const void *optval, socklen_t optlen)
{
	int r;
	if (!real_setsockopt)
		real_setsockopt = (setsockopt_fn_t)dlsym(RTLD_NEXT, "setsockopt");
	r = real_setsockopt(sockfd, level, optname, optval, optlen);
	if (r < 0 && cov_ping_mock && sockfd == cov_ping_fd) {
		errno = 0;
		return 0;
	}
	return r;
}

int connect(int sockfd, const struct sockaddr *addr, socklen_t addrlen)
{
	if (!real_connect)
		real_connect = (connect_fn_t)dlsym(RTLD_NEXT, "connect");
	if (cov_should_fault("connect"))
		return -1;
	return real_connect(sockfd, addr, addrlen);
}

int listen(int sockfd, int backlog)
{
	if (!real_listen)
		real_listen = (listen_fn_t)dlsym(RTLD_NEXT, "listen");
	if (cov_should_fault("listen"))
		return -1;
	return real_listen(sockfd, backlog);
}

ssize_t read(int fd, void *buf, size_t count)
{
	if (!real_read)
		real_read = (read_fn_t)dlsym(RTLD_NEXT, "read");
	if (cov_should_fault("read"))
		return -1;
	return real_read(fd, buf, count);
}

ssize_t write(int fd, const void *buf, size_t count)
{
	ssize_t r;
	if (!real_write)
		real_write = (write_fn_t)dlsym(RTLD_NEXT, "write");
	if (cov_should_fault("write"))
		return -1;
	r = real_write(fd, buf, count);
	if (r < 0 && cov_pf_route_write_mock) {
		struct stat st;
		if (fstat(fd, &st) == 0 && S_ISSOCK(st.st_mode)) {
			errno = 0;
			return (ssize_t)count;
		}
	}
	return r;
}

ssize_t sendto(int fd, const void *buf, size_t len, int flags,
		const struct sockaddr *dest_addr, socklen_t addrlen)
{
	if (!real_sendto)
		real_sendto = (sendto_fn_t)dlsym(RTLD_NEXT, "sendto");
	if (cov_ping_mock && fd == cov_ping_fd && buf && len > 0) {
		size_t n = len < sizeof(cov_ping_tx) ? len : sizeof(cov_ping_tx);
		memcpy(cov_ping_tx, buf, n);
		cov_ping_tx_len = n;
		return (ssize_t)len;
	}
	return real_sendto(fd, buf, len, flags, dest_addr, addrlen);
}

ssize_t recvfrom(int fd, void *buf, size_t len, int flags,
		struct sockaddr *src_addr, socklen_t *addrlen)
{
	if (!real_recvfrom)
		real_recvfrom = (recvfrom_fn_t)dlsym(RTLD_NEXT, "recvfrom");
	if (cov_should_fault("recvfrom"))
		return -1;
	if (cov_ping_mock && fd == cov_ping_fd && cov_ping_af == AF_INET && cov_ping_tx_len >= 8) {
		static const unsigned char v4_types[] = {
			3, 4, 5, 8, 11, 12, 13, 14, 15, 16, 17, 18, 99
		};
		unsigned char *out = (unsigned char *)buf;
		int idx = cov_ping_rx_idx++;
		size_t ip_len = 20;
		size_t tot = ip_len + cov_ping_tx_len;
		if (src_addr && addrlen && *addrlen >= sizeof(struct sockaddr_in)) {
			struct sockaddr_in sin;
			memset(&sin, 0, sizeof(sin));
			sin.sin_family = AF_INET;
			sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
			memcpy(src_addr, &sin, sizeof(sin));
			*addrlen = sizeof(sin);
		}
		if (idx == 0) {
			errno = EIO;
			return -1;
		}
		if (idx == 1)
			return 4; /* too short -> unpack4 discard */
		if (tot > len)
			tot = len;
		memset(out, 0, ip_len);
		out[0] = 0x45; /* v4, ihl=5 (20B) */
		out[8] = 64;   /* ttl=64 */
		out[9] = IPPROTO_ICMP;
		memcpy(out + ip_len, cov_ping_tx, tot - ip_len);
		if (idx == 2) {
			out[ip_len + 4] ^= 0xff; /* wrong icmp_id */
		} else if (idx < 3 + (int)sizeof(v4_types)) {
			out[ip_len + 0] = v4_types[idx - 3];
		} else {
			/* ICMP_ECHOREPLY (0): idx==16 seq0, idx==17 DUP seq0, idx>=18 seq+1 */
			out[ip_len + 0] = 0;
			if (idx >= 18) {
				unsigned seq = ((unsigned)out[ip_len + 6] << 8) | out[ip_len + 7];
				seq += (unsigned)(idx - 17);
				out[ip_len + 6] = (unsigned char)(seq >> 8);
				out[ip_len + 7] = (unsigned char)(seq & 0xff);
			}
		}
		return (ssize_t)tot;
	}
	return real_recvfrom(fd, buf, len, flags, src_addr, addrlen);
}

ssize_t recvmsg(int fd, struct msghdr *msg, int flags)
{
	if (!real_recvmsg)
		real_recvmsg = (recvmsg_fn_t)dlsym(RTLD_NEXT, "recvmsg");
	if (cov_should_fault("recvmsg"))
		return -1;
	if (cov_ping_mock && fd == cov_ping_fd && cov_ping_af == AF_INET6 && cov_ping_tx_len >= 8
	 && msg && msg->msg_iov && msg->msg_iovlen > 0) {
		static const unsigned char v6_types[] = {
			1, 2, 3, 4, 128, 130, 131, 132, 133, 134, 135, 136, 137, 99
		};
		unsigned char *out = (unsigned char *)msg->msg_iov[0].iov_base;
		size_t cap = msg->msg_iov[0].iov_len;
		size_t tot = cov_ping_tx_len < cap ? cov_ping_tx_len : cap;
		int idx = cov_ping_rx_idx++;
		if (msg->msg_name && msg->msg_namelen >= sizeof(struct sockaddr_in6)) {
			struct sockaddr_in6 sin6;
			memset(&sin6, 0, sizeof(sin6));
			sin6.sin6_family = AF_INET6;
			sin6.sin6_addr = in6addr_loopback;
			memcpy(msg->msg_name, &sin6, sizeof(sin6));
			msg->msg_namelen = sizeof(sin6);
		}
		if (msg->msg_control && msg->msg_controllen >= CMSG_SPACE(sizeof(int))) {
			struct cmsghdr *cm;
			int hl = 64;
			memset(msg->msg_control, 0, msg->msg_controllen);
			cm = CMSG_FIRSTHDR(msg);
			if (cm) {
				cm->cmsg_level = IPPROTO_IPV6;
				cm->cmsg_type = IPV6_HOPLIMIT;
				cm->cmsg_len = CMSG_LEN(sizeof(int));
				memcpy(CMSG_DATA(cm), &hl, sizeof(int));
				msg->msg_controllen = CMSG_SPACE(sizeof(int));
			}
		} else {
			msg->msg_controllen = 0;
		}
		if (idx == 0) {
			errno = EIO;
			return -1;
		}
		if (idx == 1)
			return 4;
		memcpy(out, cov_ping_tx, tot);
		if (idx == 2) {
			out[4] ^= 0xff;
		} else if (idx < 3 + (int)sizeof(v6_types)) {
			out[0] = v6_types[idx - 3];
		} else {
			out[0] = 129; /* ICMP6_ECHO_REPLY */
			if (idx >= 19) {
				unsigned seq = ((unsigned)out[6] << 8) | out[7];
				seq += (unsigned)(idx - 18);
				out[6] = (unsigned char)(seq >> 8);
				out[7] = (unsigned char)(seq & 0xff);
			}
		}
		return (ssize_t)tot;
	}
	return real_recvmsg(fd, msg, flags);
}

int accept(int sockfd, struct sockaddr *addr, socklen_t *addrlen)
{
	if (!real_accept)
		real_accept = (accept_fn_t)dlsym(RTLD_NEXT, "accept");
	if (cov_should_fault("accept"))
		return -1;
	return real_accept(sockfd, addr, addrlen);
}

int select(int nfds, fd_set *rfds, fd_set *wfds, fd_set *efds, struct timeval *tv)
{
	if (!real_select)
		real_select = (select_fn_t)dlsym(RTLD_NEXT, "select");
	if (cov_should_fault("select"))
		return -1;
	return real_select(nfds, rfds, wfds, efds, tv);
}

int getifaddrs(struct ifaddrs **ifap)
{
	if (!real_getifaddrs)
		real_getifaddrs = (getifaddrs_fn_t)dlsym(RTLD_NEXT, "getifaddrs");
	if (cov_should_fault("getifaddrs"))
		return -1;
	return real_getifaddrs(ifap);
}

int sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen)
{
	if (!real_sysctl)
		real_sysctl = (sysctl_fn_t)dlsym(RTLD_NEXT, "sysctl");
	if (cov_sysctl_neigh_mock && namelen == 6
	 && name[0] == CTL_NET && name[1] == PF_ROUTE
	 && name[3] == AF_INET && name[4] == NET_RT_FLAGS && name[5] == RTF_LLINFO) {
		if (strcmp(cov_sysctl_neigh_mock, "fail2") == 0) {
			if (!oldp && oldlenp) {
				*oldlenp = 128;
				return 0;
			}
			errno = ENOMEM;
			return -1;
		}
		if (strcmp(cov_sysctl_neigh_mock, "1") == 0 && oldlenp) {
			unsigned char buf[1024];
			size_t pos = 0;
			struct rt_msghdr h;
			/* 1. bad version */
			memset(&h, 0, sizeof(h));
			h.rtm_version = 0;
			h.rtm_msglen = (u_short)sizeof(h);
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			/* 2. valid version, no addrs */
			memset(&h, 0, sizeof(h));
			h.rtm_version = RTM_VERSION;
			h.rtm_flags = RTF_LLINFO;
			h.rtm_msglen = (u_short)sizeof(h);
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			/* 3. valid ARP entry */
			{
				struct sockaddr_in dst;
				struct sockaddr_dl gw;
				size_t dst_pad, gw_pad;
				memset(&dst, 0, sizeof(dst));
				dst.sin_len = sizeof(dst);
				dst.sin_family = AF_INET;
				dst.sin_addr.s_addr = htonl(0x7f000001U);
				memset(&gw, 0, sizeof(gw));
				gw.sdl_len = (u_char)((offsetof(struct sockaddr_dl, sdl_data) + 6 + 3) & ~3U);
				gw.sdl_family = AF_LINK;
				gw.sdl_nlen = 0;
				gw.sdl_alen = 6;
				memcpy(LLADDR(&gw), "\xaa\xbb\xcc\xdd\xee\xff", 6);
				dst_pad = (dst.sin_len + 3U) & ~3U;
				gw_pad = (gw.sdl_len + 3U) & ~3U;
				memset(&h, 0, sizeof(h));
				h.rtm_version = RTM_VERSION;
				h.rtm_flags = RTF_LLINFO | RTF_UP;
				h.rtm_addrs = RTA_DST | RTA_GATEWAY;
				h.rtm_index = (u_short)if_nametoindex("lo0");
				h.rtm_msglen = (u_short)(sizeof(h) + dst_pad + gw_pad);
				memcpy(buf + pos, &h, sizeof(h));
				pos += sizeof(h);
				memcpy(buf + pos, &dst, dst.sin_len);
				pos += dst_pad;
				memcpy(buf + pos, &gw, gw.sdl_len);
				pos += gw_pad;
			}
			/* 4. zero-length sentinel */
			memset(&h, 0, sizeof(h));
			h.rtm_msglen = 0;
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			if (!oldp) {
				*oldlenp = pos;
				return 0;
			}
			if (*oldlenp < pos) {
				errno = ENOMEM;
				return -1;
			}
			memcpy(oldp, buf, pos);
			*oldlenp = pos;
			return 0;
		}
	}
	if (cov_sysctl_route_mock && namelen == 6
	 && name[0] == CTL_NET && name[1] == PF_ROUTE
	 && name[3] == AF_INET && name[4] == NET_RT_DUMP) {
		if (strcmp(cov_sysctl_route_mock, "empty") == 0 && oldlenp) {
			*oldlenp = 0;
			return 0;
		}
		if (strcmp(cov_sysctl_route_mock, "fail2") == 0 && oldlenp) {
			if (!oldp) {
				*oldlenp = 128;
				return 0;
			}
			errno = ENOMEM;
			return -1;
		}
		if (strcmp(cov_sysctl_route_mock, "edge") == 0 && oldlenp) {
			unsigned char buf[1024];
			size_t pos = 0;
			struct rt_msghdr h;
			struct sockaddr sa;
			/* 1. bad version */
			memset(&h, 0, sizeof(h));
			h.rtm_version = 0;
			h.rtm_msglen = (u_short)sizeof(h);
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			/* 2. not RTF_UP */
			memset(&h, 0, sizeof(h));
			h.rtm_version = RTM_VERSION;
			h.rtm_flags = 0;
			h.rtm_msglen = (u_short)sizeof(h);
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			/* 3. RTF_UP|RTF_REJECT with 2 addr flags but only 1 sockaddr (sa >= next) */
			memset(&h, 0, sizeof(h));
			h.rtm_version = RTM_VERSION;
			h.rtm_flags = RTF_UP | RTF_REJECT;
			h.rtm_addrs = RTA_DST | RTA_GATEWAY;
			h.rtm_msglen = (u_short)(sizeof(h) + 16);
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			memset(&sa, 0, sizeof(sa));
			sa.sa_len = 16;
			sa.sa_family = AF_UNSPEC;
			memcpy(buf + pos, &sa, 16);
			pos += 16;
			/* 4. zero-length sentinel */
			memset(&h, 0, sizeof(h));
			h.rtm_msglen = 0;
			memcpy(buf + pos, &h, sizeof(h));
			pos += sizeof(h);
			if (!oldp) {
				*oldlenp = pos;
				return 0;
			}
			if (*oldlenp < pos) {
				errno = ENOMEM;
				return -1;
			}
			memcpy(oldp, buf, pos);
			*oldlenp = pos;
			return 0;
		}
	}
	return real_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
}
#endif

pid_t vfork(void);
pid_t vfork(void)
{
	return fork();
}

int execve(const char *path, char *const argv[], char *const envp[]);
int execve(const char *path, char *const argv[], char *const envp[])
{
	int saved_errno = errno;
	if (path && getenv("LLVM_PROFILE_FILE") != NULL) {
		struct stat st;
		if (stat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, X_OK) == 0) {
			umask(0022);
			__llvm_profile_write_file();
		}
	}
	errno = saved_errno;
#if defined(__APPLE__)
	if (!real_execve)
		real_execve = (execve_fn_t)dlsym(RTLD_NEXT, "execve");
	return real_execve(path, argv, envp);
#elif defined(__linux__)
	return (int)syscall(SYS_execve, path, argv, envp);
#else
	errno = ENOSYS;
	return -1;
#endif
}

void _exit(int status);
void _exit(int status)
{
	if (getenv("LLVM_PROFILE_FILE") != NULL) {
		/* Any applet may have narrowed the umask by now -- uuencode does
		 * `0666 & ~umask(0666)`, and `mkdir -m`, `cp -p`, adduser, ftpd, mdev,
		 * seedrng and the shell's own `umask` builtin all set one.  In LLVM's
		 * merge mode (%m) the profile file is created HERE, at exit, so a
		 * narrowed umask creates it mode 0000 and the flush fails with
		 * "Failed to write file ...: Permission denied": the process runs, the
		 * test passes, and every line it executed is missing from the report.
		 * Nothing downstream of _exit() can observe the umask, so widening it
		 * here costs the applet nothing and stops the silent loss. */
		umask(0022);
		__llvm_profile_write_file();
	}
	_Exit(status);
}
