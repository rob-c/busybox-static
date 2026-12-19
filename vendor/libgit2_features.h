/* Static libgit2 feature configuration for busybox-static (Linux musl + Darwin).
 * Preserves 0-NEEDED static musl on Linux and 1-dylib libSystem.B.dylib on Darwin.
 */
#ifndef INCLUDE_features_h__
#define INCLUDE_features_h__

#define GIT_ARCH_64 1

#ifdef _WIN32
# define GIT_WIN32 1
# define GIT_USE_NSEC 1
#else
# define GIT_USE_NSEC 1
# ifdef __APPLE__
#  define GIT_USE_STAT_MTIMESPEC 1
#  define GIT_USE_FUTIMENS 1
# else
#  define GIT_USE_STAT_MTIM 1
#  define GIT_USE_FUTIMENS 1
# endif
#endif

/* Regex: reuse already-vendored PCRE2 10.45 */
#define GIT_REGEX_PCRE2 1

/* HTTPS: reuse already-vendored Mbed TLS 3.6.3 LTS */
#define GIT_HTTPS 1
#define GIT_MBEDTLS 1

/* SSH: exec system ssh / GIT_SSH_COMMAND (0 external library deps) */
#define GIT_SSH 1
#define GIT_SSH_EXEC 1

/* HTTP parser: bundled llhttp (MIT) */
#define GIT_HTTPPARSER_BUILTIN 1

/* Hashing: SHA1DC collision detection (MIT) + Mbed TLS 3.6 SHA-256 */
#define GIT_SHA1_COLLISIONDETECT 1
#define GIT_SHA256_MBEDTLS 1

/* Compression: bundled zlib (zlib license) */
#define GIT_COMPRESSION_BUILTIN 1

/* Entropy & I/O */
#ifdef _WIN32
# define GIT_IO_WSAPOLL 1
#else
# define GIT_IO_POLL 1
#endif

#endif
