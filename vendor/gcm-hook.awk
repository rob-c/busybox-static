# gcm-hook.awk - emit Mbed TLS library/gcm.c with the AArch64 fused bulk path
# (vendor/bb_gcm_aesce.c) hooked in front of mbedtls_gcm_update()'s
# full-block loop. Used by vendor/build-vendor.sh, which compiles the result in
# place of the pristine gcm.c; the vendored tree itself is never modified.
#
# Each anchor must match exactly once (checked in END): an Mbed TLS update
# that moves them fails the build instead of silently dropping the hook.
#
#   awk -f gcm-hook.awk vendor/mbedtls/library/gcm.c > gen/gcm.c

/^int mbedtls_gcm_update\(mbedtls_gcm_context \*ctx,$/ {
	n_decl++
	print "#if defined(MBEDTLS_AESCE_HAVE_CODE) && defined(__aarch64__) && \\"
	print "    (defined(__clang__) || defined(__GNUC__)) && defined(MBEDTLS_AES_C)"
	print "#define BB_GCM_AESCE_BULK"
	print "/* the GCM key's AES context, when it is a plain software/AESCE one */"
	print "static const mbedtls_aes_context *bb_gcm_aes(const mbedtls_gcm_context *ctx)"
	print "{"
	print "#if defined(MBEDTLS_BLOCK_CIPHER_C)"
	print "    if (ctx->block_cipher_ctx.id != MBEDTLS_BLOCK_CIPHER_ID_AES)"
	print "        return NULL;"
	print "#if defined(MBEDTLS_BLOCK_CIPHER_SOME_PSA)"
	print "    if (ctx->block_cipher_ctx.engine != MBEDTLS_BLOCK_CIPHER_ENGINE_LEGACY)"
	print "        return NULL;"
	print "#endif"
	print "    return &ctx->block_cipher_ctx.ctx.aes;"
	print "#else"
	print "    /* gcm_setkey() made an AES-ECB cipher context: its cipher_ctx is"
	print "     * the mbedtls_aes_context (library/cipher_wrap.c, aes_ctx_alloc) */"
	print "    mbedtls_cipher_type_t t;"
	print "    if (ctx->cipher_ctx.cipher_info == NULL || ctx->cipher_ctx.cipher_ctx == NULL)"
	print "        return NULL;"
	print "#if defined(MBEDTLS_USE_PSA_CRYPTO) && !defined(MBEDTLS_DEPRECATED_REMOVED)"
	print "    if (ctx->cipher_ctx.psa_enabled)"
	print "        return NULL;"
	print "#endif"
	print "    t = mbedtls_cipher_info_get_type(ctx->cipher_ctx.cipher_info);"
	print "    if (t != MBEDTLS_CIPHER_AES_128_ECB && t != MBEDTLS_CIPHER_AES_192_ECB"
	print "        && t != MBEDTLS_CIPHER_AES_256_ECB)"
	print "        return NULL;"
	print "    return (const mbedtls_aes_context *) ctx->cipher_ctx.cipher_ctx;"
	print "#endif"
	print "}"
	print "/* vendor/bb_gcm_aesce.c: 8-way AES-CTR + aggregated PMULL GHASH */"
	print "size_t bb_gcm_aesce_bulk(const unsigned char *rk, int nr,"
	print "                         unsigned char y[16], unsigned char buf[16],"
	print "                         const unsigned char hkey[16], int decrypt,"
	print "                         const unsigned char *in, unsigned char *out,"
	print "                         size_t nblk);"
	print "#endif"
	print ""
}

/^    while \(input_length >= 16\) \{$/ {
	n_loop++
	print "#if defined(BB_GCM_AESCE_BULK)"
	print "    /* whole 8-block groups in one fused pass; the loop below does"
	print "     * the rest. Only once GCM chose AESCE (CPU support detected) and"
	print "     * the key is a plain (not PSA-driver) AES key. */"
	print "    const mbedtls_aes_context *bb_aes = NULL;"
	print "    if (ctx->acceleration == MBEDTLS_GCM_ACC_AESCE && input_length >= 256"
	print "        && (bb_aes = bb_gcm_aes(ctx)) != NULL) {"
	print "        size_t bb_done = 16 * bb_gcm_aesce_bulk("
	print "            (const unsigned char *) (bb_aes->buf + bb_aes->rk_offset),"
	print "            bb_aes->nr, ctx->y, ctx->buf,"
	print "            (const unsigned char *) ctx->H[MBEDTLS_GCM_HTABLE_SIZE/2],"
	print "            ctx->mode == MBEDTLS_GCM_DECRYPT, p, out_p, input_length / 16);"
	print "        input_length -= bb_done;"
	print "        p += bb_done;"
	print "        out_p += bb_done;"
	print "    }"
	print "#endif"
}

{ print }

END {
	if (n_decl != 1 || n_loop != 1) {
		printf "gcm-hook.awk: anchors matched decl=%d loop=%d (want 1 and 1); " \
		       "Mbed TLS gcm.c changed - update vendor/gcm-hook.awk\n", n_decl, n_loop > "/dev/stderr"
		exit 1
	}
}
