# Shared components

The pieces every applet is built on. Each page answers the same three questions:
what the component gives you, how it is implemented, and why the belt needs it.

| component | what it gives the applets |
|---|---|
| [libbb agent additions](libbb-agent-additions.md) | regular-file reads, error ids, format parsing, monotonic clocks, mkdir |
| [json_write / json_read](json.md) | a writer and a parser with no dependency, one value model |
| [simd_search](simd-search.md) | literal prefilter for every search path |
| [tree-sitter and ts_langs](tree-sitter.md) | 53 grammars and the extension→grammar table |
| [fastwalk and bb_tree](fastwalk-bb-tree.md) | the parallel walker and the scan tree `tree`/`prof` share |
| [darwin_lazy](darwin-lazy.md) | frameworks without a `-framework` on the link line |
| [bb_prof](bb-prof.md) | one profiling interface, four platform backends |
| [bb_tls and Mbed TLS](tls.md) | the TLS stack every network applet shares |
| [bb_http](bb-http.md) | one HTTP client/sink used by curl, fetch, wget, httpd |
| [bb_box](bb-box.md) | the jail/sandbox spec and its platform ops |
| [netlog and error ids](netlog-error-ids.md) | the networking debug log and the id catalogue |
| [gitignore, filetypes, xregex, dump](small-helpers.md) | the four small helpers that keep applets short |
| [platform and sysinfo_compat](platform.md) | one platform layer for four targets |
| [vendor libraries](vendor.md) | Lua, SQLite, zstd, PCRE2, libyaml, jq, Mbed TLS, tree-sitter, samurai, libgit2 |
| [the build system](build-system.md) | targets, variants, the framework rule, the applet table |
| [applet annotations](applet-annotations.md) | `//config:` `//applet:` `//kbuild:` `//usage:` and the generator |
| [the patch series](patch-series.md) | how one change becomes a numbered, checkable patch |
| [the test harness](test-harness.md) | 173 suites and the conventions they share |
| [coverage and the ledger](coverage.md) | instrumented builds and the audited gap list |
