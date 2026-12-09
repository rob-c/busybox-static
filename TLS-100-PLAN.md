# Plan: 100% Unified TLS Support & Coverage in `busybox-static`

**Goal:** Unify **every** TLS-capable applet in `busybox-static` onto one shared pure-C engine (`libbb/bb_tls.c`) backed by already-vendored **Mbed TLS 3.6.3 LTS** (TLS 1.2 + **TLS 1.3**, strict X.509/SAN hostname verification, mTLS, ALPN, SNI, and an optional zstd-compressed embedded Mozilla root CA bundle for `FROM scratch` containers) — retiring BusyBox's unverified legacy `networking/tls*.c` (~3,700 LOC) and achieving **≥ 95–100% LLVM line coverage** across all TLS C files identically on **Darwin** and **Linux**.

**Hard Invariants Preserved:**
- **Linux (`linux-arm64`, `linux-amd64`):** `0 NEEDED` static musl ELF (`FROM scratch` ready, zero `/etc/ssl` dependency when embedded CA bundle is enabled).
- **Darwin (`darwin-arm64`, `darwin-amd64`, `darwin-universal`, `darwin-*-pure`):** `/usr/lib/libSystem.B.dylib` as the sole linked dylib (zero `Security.framework`, zero OpenSSL, zero `dlopen`).
- **Strict GPLv2-only provenance:** Mbed TLS 3.6.3 LTS (selected under GPL-2.0-or-later), zstd 1.5.7 (dual BSD-3-Clause / GPLv2), Mozilla NSS `cacert.pem` (MPL-2.0 data bundle, or built opt-in via `WITH_EMBEDDED_CA=1|0`).
- **Darwin ↔ Linux parity:** Identical flags, error exit codes (`0`/`1`/`2`), verification behavior, and `--caps` advertisement across both platforms.

---

## 1. Current State & Why Two TLS Stacks Hold Both Security and Coverage Back

`busybox-static` currently ships **two separate TLS implementations**:

| Stack | Files | Protocol / Security | Current Consumers |
|---|---|---|---|
| **Embedded Mbed TLS 3.6.3 LTS** (`vendor/mbedtls/`) | Uninstrumented vendor archive (`MBEDTLS_SSL_PROTO_TLS1_2`, `MBEDTLS_SSL_PROTO_TLS1_3`, `MBEDTLS_PSA_CRYPTO_C`, `MBEDTLS_SSL_ALPN`, `MBEDTLS_SSL_SERVER_NAME_INDICATION` all **already enabled** in `mbedtls_config.h`!) | TLS 1.2 + **TLS 1.3**, full X.509 chain + expiry + SAN/hostname verification, RSA/ECDSA/X25519/P-256/P-384, mTLS | `networking/http.c`, `networking/curl_applet.c`, `miscutils/cert.c`, `miscutils/codec.c` (JWT), `miscutils/git_net.c` (via `libgit2`) |
| **Legacy BusyBox `CONFIG_TLS`** (`src/networking/tls*.c`) | 10 files / **~3,700 executable lines** (`tls.c` 1,475; `tls_pstm.c` 972; `tls_sp_c32.c` 462; `tls_rsa.c` 250; `tls_aes.c` 222; `tls_fe.c` 182; `tls_pstm_*` 187; `tls_aesgcm.c` 55) | **TLS 1.2 only**, **zero cert/hostname verification** (MITM-vulnerable), no mTLS, no ALPN, no P-384, no STARTTLS | `networking/wget.c`, `networking/ssl_client.c`, `networking/ssl_server.c`, `miscutils/waitfor.c` |

### Key gaps today
1. **Unverified TLS in `wget`, `ssl_client`, and `waitfor --http https://`**: All three still call legacy `tls_handshake()`, silently accepting expired, self-signed, or wrong-host certificates and failing on TLS-1.3-only servers.
2. **Missing `psa_crypto_init()` in `http.c` / `cert.c`**: Mbed TLS 3.6 requires `psa_crypto_init()` before TLS 1.3 handshakes; without it, TLS 1.3 negotiation fails or degrades to TLS 1.2.
3. **No mTLS (`--cert` / `--key` / `--client-ca`)**: Neither client applets (`http`, `wget`, `ssl_client`, `curl`) nor `ssl_server` expose mutual TLS consistently.
4. **No `FROM scratch` CA trust**: In a `FROM scratch` container with no `/etc/ssl/certs/ca-certificates.crt`, strict verification fails unless the caller manually mounts a CA file.
5. **Duplicated Mbed TLS boilerplate & coverage drag**: `http.c`, `cert.c`, and `curl_applet.c` each duplicate Mbed TLS context/RNG/CA setup, while legacy `networking/tls*.c` contributes ~3,700 lines of custom bignum/cipher fallback branches that cannot realistically reach 100% LLVM line coverage.

---

## 2. Target Architecture: One Shared `libbb/bb_tls.c` Layer

```text
                    ┌────────────────────────────────────────────────────────┐
                    │       vendor/mbedtls 3.6.3 LTS + vendor/zstd 1.5.7     │
                    │  (TLS 1.2 + TLS 1.3, PSA Crypto, X.509/SAN, ALPN/SNI)  │
                    └──────────────────────────┬─────────────────────────────┘
                                               │
                    ┌──────────────────────────▼─────────────────────────────┐
                    │      src/include/bb_tls.h  +  src/libbb/bb_tls.c       │
                    ├────────────────────────────────────────────────────────┤
                    │ • bb_tls_global_init()   psa_crypto_init() once        │
                    │ • bb_tls_load_ca()       explicit -> env -> OS ->      │
                    │                          embedded zstd Mozilla roots   │
                    │ • bb_tls_client_open()   SNI, ALPN, verify, mTLS,      │
                    │                          TLS min/max, timeout          │
                    │ • bb_tls_server_open()   PEM/DER cert+key, mTLS CA     │
                    │ • bb_tls_read/write()    WANT_READ/WANT_WRITE handling │
                    │ • bb_tls_proxy_loop()    fd <-> TLS bidirectional pump │
                    │ • bb_tls_peer_cert()     inspect peer X.509 chain      │
                    │ • bb_tls_close()         close_notify + clean free     │
                    └─┬──────┬──────┬──────────┬──────────┬──────────┬───────┘
                      │      │      │          │          │          │
                   http.c curl.c wget.c  ssl_client/  waitfor.c  cert.c / nc
                                         ssl_server               (+ git_net CA)
```

### 2.1 Public C API (`src/include/bb_tls.h`)
Keep the surface small, clean, and testable (~350–450 LOC in `src/libbb/bb_tls.c`):

```c
typedef struct bb_tls_opts {
	const char *host;        /* SNI + hostname verification target (client) */
	const char *ca_file;     /* --cacert / --ca-certificate PEM bundle */
	const char *ca_dir;      /* --capath directory of PEM certs */
	const char *cert_file;   /* client cert (mTLS) or server cert chain */
	const char *key_file;    /* client/server private key PEM/DER */
	const char *alpn;        /* comma-separated ALPN list, e.g. "http/1.1" */
	int insecure;            /* 1 = MBEDTLS_SSL_VERIFY_NONE (explicit opt-out) */
	int verify_client;       /* server: 0=none, 1=optional, 2=required (mTLS) */
	int min_version;         /* 0=default(TLS1.2), 12=TLS1.2, 13=TLS1.3 */
	int max_version;         /* 0=default(TLS1.3), 12=TLS1.2, 13=TLS1.3 */
	int timeout_ms;          /* socket read/write timeout (0 = blocking) */
} bb_tls_opts;

typedef struct bb_tls_conn bb_tls_conn;

int  bb_tls_global_init(void) FAST_FUNC;
int  bb_tls_load_ca_chain(mbedtls_x509_crt *ca, const char *ca_file, const char *ca_dir, char *errbuf, size_t errsz) FAST_FUNC;
int  bb_tls_embedded_ca_pem(char **out_pem, size_t *out_len) FAST_FUNC; /* zstd-decompressed root bundle */

bb_tls_conn *bb_tls_client_handshake(int fd, const bb_tls_opts *opts, char *errbuf, size_t errsz) FAST_FUNC;
bb_tls_conn *bb_tls_server_handshake(int fd, const bb_tls_opts *opts, char *errbuf, size_t errsz) FAST_FUNC;
ssize_t      bb_tls_read(bb_tls_conn *c, void *buf, size_t len) FAST_FUNC;
ssize_t      bb_tls_write(bb_tls_conn *c, const void *buf, size_t len) FAST_FUNC;
int          bb_tls_proxy_loop(bb_tls_conn *c, int local_in_fd, int local_out_fd, int exit_on_local_eof) FAST_FUNC;
const mbedtls_x509_crt *bb_tls_peer_cert(bb_tls_conn *c) FAST_FUNC;
const char  *bb_tls_version_str(bb_tls_conn *c) FAST_FUNC;  /* "TLSv1.2" / "TLSv1.3" */
const char  *bb_tls_ciphersuite(bb_tls_conn *c) FAST_FUNC;
void         bb_tls_close(bb_tls_conn *c) FAST_FUNC;
```

### 2.2 Unified CA Trust Chain & `FROM scratch` Root Bundle
Every TLS client (`http`, `curl`, `wget`, `ssl_client`, `waitfor`, `cert verify`, and `git`) uses the exact same deterministic trust resolution order:
1. Explicit CLI flag (`--cacert` / `--ca-certificate` / `--capath`) — if given and unreadable, **hard fail** (never silently fall back).
2. Environment variables: `SSL_CERT_FILE`, `CURL_CA_BUNDLE`, `GIT_SSL_CAINFO`, `SSL_CERT_DIR`.
3. OS trust bundles:
   - `/etc/ssl/cert.pem` (macOS, Alpine, FreeBSD)
   - `/etc/ssl/certs/ca-certificates.crt` (Debian, Ubuntu, Arch)
   - `/etc/pki/tls/certs/ca-bundle.crt` (RHEL, Rocky, Alma, Fedora)
   - `/etc/ssl/ca-bundle.pem` (openSUSE)
4. **Optional embedded CA bundle (`WITH_EMBEDDED_CA=0` by default):**
   - By default `busybox-static` loads system CA bundles (`--cacert`/`--capath` → `SSL_CERT_FILE`/`CURL_CA_BUNDLE`/`GIT_SSL_CAINFO`/`SSL_CERT_DIR` → `/etc/ssl/cert.pem`, `/etc/ssl/certs/ca-certificates.crt`, `/etc/pki/tls/certs/ca-bundle.crt`, `/etc/ssl/ca-bundle.pem`) so no CA bundle has to be shipped or rotated inside the binary.
   - If a custom `FROM scratch` build wants an embedded bundle, `WITH_EMBEDDED_CA=1` remains supported as an opt-in compile flag.

---

## 3. Applet-by-Applet Migration & Feature Matrix

### Wave 1 — Shared Engine + Core Client/Server Migration (`patches/0081-unified-bb-tls-core.patch`)
| Applet / File | Changes | Flags / Behavior Added |
|---|---|---|
| `libbb/bb_tls.c` + `include/bb_tls.h` | New shared Mbed TLS 3.6 engine + zstd CA fallback | TLS 1.2 + 1.3, `psa_crypto_init()`, strict X.509/SAN verify, mTLS, `bb_tls_proxy_loop()` |
| `networking/http.c` | Replace private `run_mbedtls_proxy()` with `bb_tls_client_handshake()` + `bb_tls_proxy_loop()` | TLS 1.3, `--cert`, `--key`, `--tls-min`, `--tls-max`, embedded CA fallback |
| `networking/curl_applet.c` | Deduplicate TLS onto `bb_tls` | Identical TLS 1.3, `--cacert`, `--cert`, `--key`, `-k`/`--insecure`, `--tlsv1.2`/`--tlsv1.3` |
| `miscutils/cert.c` | Use `bb_tls_global_init()` + `bb_tls_load_ca_chain()` + `bb_tls_client_handshake()` | Live TLS 1.3 cert fetch, full chain inspection (`--chain`), `cert verify` using unified CA fallback |
| `miscutils/waitfor.c` | Replace legacy `tls_handshake()` on line 249 with `bb_tls_client_handshake()` | TLS 1.3 support on `--http https://`, `--cacert`, `--insecure` |

### Wave 2 — `wget`, `ssl_client`, `ssl_server`, `git`, and Retirement of Legacy `tls*.c` (`patches/0082-tls-applets-and-retire-legacy.patch`)
| Applet / File | Changes | Flags / Behavior Added |
|---|---|---|
| `networking/wget.c` | Replace `spawn_ssl_client()`'s legacy `tls_handshake()` with `bb_tls` | **Strict cert verification by default**, TLS 1.3, `--no-check-certificate`, `--ca-certificate=FILE`, `--certificate=FILE`, `--private-key=FILE` |
| `networking/ssl_client.c` | Replace `tls_handshake()` + `tls_run_copy_loop()` with `bb_tls_client_handshake()` + `bb_tls_proxy_loop()` | TLS 1.2 + 1.3, strict verification by default, `-k` (insecure), `-C CAFILE`, `-c CERT`, `-K KEY`. Automatically upgrades `sendmail` / `popmaildir` helpers! |
| `networking/ssl_server.c` | Replace legacy `tls.c` server with `bb_tls_server_handshake()` + `bb_tls_proxy_loop()` | TLS 1.2 + 1.3, full PEM chain (`-f COMBINED.pem` or `-c CERT -K KEY`), `-C CLIENT_CA` (mTLS client verification!), `-v` (logs negotiated TLS version & ciphersuite) |
| `miscutils/git_net.c` | Use `bb_tls` CA resolution (including embedded CA fallback) in `bb_git_setup_ca()` | Seamless `FROM scratch` `git clone https://...` with verified TLS |
| `build.sh` & Kconfig | Add `WITH_UNIFIED_TLS=1` / `CONFIG_FEATURE_MBEDTLS_UNIFIED=y` and set **`CONFIG_TLS=n`** | **Retires ~3,700 LOC of unverified legacy `networking/tls*.c`** from compiled binary & coverage denominator |

### Wave 3 — Remaining Network Applets for Full Ecosystem Coverage (`patches/0083-nc-httpd-mail-tls.patch`)
| Applet | Addition | Why It Matters |
|---|---|---|
| `networking/nc.c` | `--ssl` (client TLS wrap), `--ssl-verify`, `--ssl-cacert`, `--ssl-cert`/`--ssl-key`, `--ssl-servername` | Replaces `openssl s_client` / `ncat --ssl` in debugging & agent scripts |
| `networking/httpd.c` | Optional `--tls-cert FILE --tls-key FILE [--tls-client-ca FILE]` (or documented `tcpsvd` + `ssl_server` recipe) | Built-in HTTPS static/CGI server for local mocks & tests without Python |
| `mailutils/sendmail.c` & `popmaildir.c` | Ensure `-H "ssl_client ..."` and `-S` SMTPS/STARTTLS paths work directly against `busybox ssl_client` (self-exec `NOFORK` compatible!) | Closes the final plaintext-only mailutils gap |
| `libbb/appletlib.c` (`--caps`) | Advertise `"tls-1.3"`, `"tls-unified"`, `"tls-mtls"`, `"tls-embedded-ca"` in `busybox --caps --format json` | Lets `agy-managed-tools` / `pi` / scripts detect exact TLS capabilities |

---

## 4. Achieving 100% LLVM Line Coverage on TLS (`scripts/coverage.sh`)

### Why retiring legacy `tls*.c` is essential for 100% coverage
| Metric | Before (Legacy `CONFIG_TLS=y` + Split Mbed TLS) | After (Unified `libbb/bb_tls.c`, `CONFIG_TLS=n`) |
|---|---:|---:|
| Instrumented TLS C lines in `src/` | ~5,500 lines (`tls*.c` 3,700 + `http.c` 655 + `wget.c` 853 + `cert.c` 178 + `ssl_*` 130) | **~1,900 lines** (`bb_tls.c` ~400 + `http.c` ~580 + `wget.c` ~820 + `cert.c` ~160 + `ssl_*` ~140) |
| Reachable line ceiling | ~45–60% (legacy `tls*.c` has dead CBC/SHA1/bignum/debug branches) | **95–100%** on `bb_tls.c`, `cert.c`, `ssl_client.c`, `ssl_server.c`, `http.c` TLS paths, `wget.c` TLS paths, `waitfor.c` TLS paths |

### Expanded Loopback Coverage Matrix (`tests/cov-tls.sh`)
Zero external network access — every test runs on `127.0.0.1` ephemeral ports with locally minted `openssl` certs in `$TMPDIR` (and uses our upgraded `busybox ssl_server` as a zero-Python fallback server too!):

1. **Protocol & Key-Type Matrix:**
   - TLS 1.2 + RSA-2048 cert (`--tls-min 1.2 --tls-max 1.2`)
   - TLS 1.2 + ECDSA P-256 cert
   - TLS 1.3 + RSA-2048 cert (`--tls-min 1.3 --tls-max 1.3`)
   - TLS 1.3 + ECDSA P-256 cert
   - Protocol mismatch rejection (client requires TLS 1.3 against TLS 1.2-only server → clean error)
2. **X.509 Verification Matrix (tested across `http`, `wget`, `curl`, `ssl_client`, `waitfor`, `cert verify`):**
   - Valid CA + matching SAN (`DNS:localhost`, `IP:127.0.0.1`) → `rc=0`
   - Untrusted CA → fails with non-zero rc & clear error
   - Wrong hostname (SNI/SAN mismatch) → fails
   - Expired cert (`-days -1` or faketime/backdated cert) → fails
   - Explicit `-k` / `--no-check-certificate` → succeeds against self-signed/expired cert
   - Missing/unreadable explicit `--cacert /no/such/file` → fails immediately (no silent fallback)
   - Embedded CA bundle fallback (`SSL_CERT_FILE=/nonexistent`, no OS bundle) → verifies `bb_tls_embedded_ca_pem()` decompresses and parses cleanly (verified inside a `FROM scratch` container on Linux!)
3. **Mutual TLS (mTLS) Matrix:**
   - `busybox ssl_server -f server.pem -C client-ca.crt` + `busybox ssl_client -C server-ca.crt -c client.crt -K client.key` → handshake + bidirectional data echo succeeds
   - Same server + client **without** client cert → handshake rejected
   - Same server + client with **untrusted** client cert → handshake rejected
4. **Full Applet & Data-Transfer Paths:**
   - `wget https://` (GET, `-O`, `--spider`, `-S`, `--post-data`, redirects HTTP→HTTPS and HTTPS→HTTPS, `--no-check-certificate`, `--ca-certificate`)
   - `http https://` & `curl https://` (GET, POST, large >64 KB streaming transfer to exercise multi-record TLS framing and `WANT_READ`/`WANT_WRITE`)
   - `waitfor --http https://` (verified pass, untrusted fail, `--insecure` pass, timeout `rc=3`)
   - `cert inspect` (PEM file, DER file, live `localhost:PORT`, `--json`, expired flag) & `cert verify` (valid, wrong CN, untrusted CA, bad file)
   - `nc --ssl` (client to `ssl_server` and server mode)
   - `git ls-remote` / `git clone` over local `https://` (`ssl_server` fronting `git-http-backend` or Python smart-HTTP mock)
5. **Adversarial & Error Paths (closing the last 5% of lines):**
   - Server sends plaintext HTTP bytes on TLS port → clean handshake error
   - Server closes TCP socket mid-handshake (premature EOF) → clean exit, zero crash, zero leak
   - Corrupt PEM / truncated DER key or cert → clean error
   - Unreachable port & read timeout (`--timeout`) → clean timeout exit
   - `tests/leaks.sh` (macOS `leaks` / ASan) confirming **0 leaked bytes** across all `bb_tls_*` paths.

---

## 5. Binary Size, Latency & Build Impact

| Item | Delta (Single Arch, Stripped) | Notes |
|---|---:|---|
| Retire legacy `networking/tls*.c` (`CONFIG_TLS=n`) | **−40 KB** | Removes custom AES/GCM/RSA/PSTM/Curve25519 code |
| Add `libbb/bb_tls.c` + applet migrations | **+15 KB** | Deduplicates existing `http.c`/`cert.c`/`curl_applet.c` Mbed TLS glue |
| Mbed TLS 3.6 TLS 1.3 + server symbols pulled in by linker | **+60–90 KB** | Already compiled in `libbb_vendor.a`; dead-stripped when unused |
| Embedded Mozilla CA bundle (`zstd -19`, `WITH_EMBEDDED_CA=1`) | **+115 KB** | Optional toggle (`WITH_EMBEDDED_CA=0` = 0 KB); makes `FROM scratch` HTTPS work out of the box |
| **Net binary impact** | **~+150 KB (~0.9% on 16 MB)** | Still 0 `NEEDED` static musl on Linux; still 1-dylib `libSystem.B.dylib` on Darwin |

---

## 6. Verification Gate (Darwin + Linux Identical Parity)

No wave is complete until all five gates pass:
1. **LLVM Coverage Gate (`COVERAGE=1 ./build.sh darwin-arm64 && ./scripts/coverage.sh --suite 'cov-tls*'`)**:
   - `libbb/bb_tls.c`: **≥ 95% line coverage**
   - `miscutils/cert.c`, `networking/ssl_client.c`, `networking/ssl_server.c`: **≥ 95% line coverage**
   - TLS branches in `networking/http.c`, `networking/wget.c`, `miscutils/waitfor.c`: **≥ 95% line coverage**
2. **Cross-Platform Parity (Darwin + Linux aarch64/x86_64):**
   - Run `./tests/cov-tls.sh` and `./tests/cov-tls-net.sh` on both `darwin-arm64` and `linux-arm64` (inside Docker `gcc:13`).
   - Run a `FROM scratch` Docker container test (`docker run --rm bb-scratch ...`) verifying `busybox http`, `busybox wget`, and `busybox cert verify` succeed with zero `/etc/ssl` files using the embedded CA bundle.
3. **Link & Security Invariants:**
   - `otool -L dist/darwin-arm64/bin/busybox` → `/usr/lib/libSystem.B.dylib` alone.
   - `llvm-readelf -d dist/linux-arm64/bin/busybox` → 0 `NEEDED`.
   - `tests/leaks.sh` → 0 leaks on TLS client/server/verify paths.
4. **Patch Series Integrity:**
   - `busybox patchcheck -d patches` → `bad=0`.
   - `./tests/patch-reconstruct.sh` → `files differing: 0`.

---

## 7. Phased Rollout Schedule

| Wave | Patch | Scope | Effort |
|---|---|---|---:|
| **Wave 1** | `0081-unified-bb-tls-core.patch` | `libbb/bb_tls.c` + `include/bb_tls.h`, embedded zstd Mozilla CA bundle (`WITH_EMBEDDED_CA`), migrate `http`, `curl`, `cert`, `waitfor` + fix `psa_crypto_init()` for TLS 1.3 | ~1 day |
| **Wave 2** | `0082-tls-applets-and-retire-legacy.patch` | Migrate `wget`, `ssl_client`, `ssl_server`, `git_net` CA fallback; disable `CONFIG_TLS=n` (~3,700 LOC retired); update `--caps` | ~1 day |
| **Wave 3** | `0083-nc-httpd-mail-tls.patch` | Add `nc --ssl`, optional `httpd` TLS flags, verify `sendmail`/`popmaildir` over `ssl_client` | ~0.5–1 day |
| **Wave 4** | *(tests only)* | Expand `tests/cov-tls.sh` (TLS 1.2/1.3, RSA/ECDSA, mTLS, verification matrix, error paths, `FROM scratch` test) and verify ≥ 95–100% LLVM line coverage + Darwin/Linux parity | ~0.5 day |
