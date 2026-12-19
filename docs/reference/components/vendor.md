# Vendor libraries

## What it does

Eleven upstream projects are vendored and linked in, so the binary has no runtime
dependency beyond libc: Lua 5.4, SQLite 3, Zstandard, PCRE2, libyaml, jq,
Mbed TLS 3.6 LTS, tree-sitter plus 53 grammars, samurai (ninja), libgit2, and a
small AES-GCM shim.

| vendored | used by |
|---|---|
| Lua 5.4 | `lua`, `bb.*` helpers, `--server` mode |
| SQLite 3 | `sqlite`/`sqlite3`, `bb.sqlite_query` |
| Zstandard | `zstd`/`unzstd`/`zstdcat`, `bb.zstd_*` |
| PCRE2 | `ast-grep` patterns, `bb.pcre_*`, rule-pack `regex` |
| libyaml | `yaml`, `yq` |
| jq | the `json` reader's value model and path evaluator |
| Mbed TLS | every TLS applet, ssh, `cert` |
| tree-sitter (+53) | `ast`, `sg`, `outline`, `index`, `difft`, `codestat` |
| samurai | `ninja` |
| libgit2 | the object/ref reading behind `git` |
| AES-GCM shim | accelerated GCM for the TLS and ssh paths |

## How it does it

`vendor/build-vendor.sh` compiles each library once per target with the flags the
build hands it (`VENDOR_OPT`, `VENDOR_SAN`), `vendor/fetch-vendor.sh` and
`vendor/download-grammars.sh` reproduce the tree, and `vendor/checksums.sha256`
pins what was fetched. Under `SANITIZE=1` the vendor build is instrumented too —
the note in `build.sh` is explicit that a memory error inside the crypto the ssh
client drives would otherwise be invisible.

## Why that's useful

A toolbelt that ships to air-gapped and containerised hosts cannot ask for a
package manager at run time, and a "static" binary that still needs
`libsqlite3.so` is not static. Vendoring is the cost of that promise; pinning
checksums and building through one script is what keeps the cost auditable.
