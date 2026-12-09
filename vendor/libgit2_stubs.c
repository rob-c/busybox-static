/* No-op global_init stubs for disabled libgit2 OpenSSL & libssh2 backends. */
int git_openssl_stream_global_init(void);
int git_openssl_stream_global_init(void) { return 0; }

int git_transport_ssh_libssh2_global_init(void);
int git_transport_ssh_libssh2_global_init(void) { return 0; }
