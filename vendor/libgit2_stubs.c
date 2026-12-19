/* No-op global_init stubs for disabled libgit2 backends. */
int git_openssl_stream_global_init(void);
int git_openssl_stream_global_init(void) { return 0; }

int git_transport_ssh_libssh2_global_init(void);
int git_transport_ssh_libssh2_global_init(void) { return 0; }

#ifdef _WIN32
int git_win32_leakcheck_global_init(void);
int git_win32_leakcheck_global_init(void) { return 0; }

int git_http_auth_negotiate(void **out, const void *url, const void *creds, unsigned int flags);
int git_http_auth_negotiate(void **out, const void *url, const void *creds, unsigned int flags)
{ (void)out; (void)url; (void)creds; (void)flags; return -1; }

int git_http_auth_ntlm(void **out, const void *url, const void *creds, unsigned int flags);
int git_http_auth_ntlm(void **out, const void *url, const void *creds, unsigned int flags)
{ (void)out; (void)url; (void)creds; (void)flags; return -1; }
#endif
