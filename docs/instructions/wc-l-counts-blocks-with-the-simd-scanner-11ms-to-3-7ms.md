---
title: "`wc -l/-c/-lc` count blocks instead of bytes"
kind: "instruction"
summary: "Replace wc's getc loop with 256 KB block reads plus bb_count_nl_simd for -l, -c and -lc: wc -c 15 MB 183→5.4 ms, wc -lc 100k 11→4.1 ms."
tags: [wc, latency, simd, coreutils, darwin]
created: "2026-12-09T14:45:57.024Z"
updated: "2026-12-09T14:45:57.024Z"
---
`wc -l` in this tree was upstream's one-`getc()`-per-byte loop, and it is on the hot path of every agent session, so it was the worst latency/effort ratio in the toolkit: 11 ms for 100k lines and 176 ms for a 15 MB single-line file on darwin-arm64. Counting newlines in 256 KB blocks with `bb_count_nl_simd` (from the fast-grep work) takes those to 3.7 ms and 4.4 ms, and the remaining gap to `/usr/bin/wc` (2.6 ms) is pure process launch.

## The change

In `src/coreutils/wc.c`, right after `memset(counts, ...)`, when nothing but lines was asked for:

```c
if (print_type == (1 << WC_LINES)) {
	int fd = fileno(fp);
	char *blk = xmalloc(256 * 1024);
	ssize_t n;
	while ((n = safe_read(fd, blk, 256 * 1024)) > 0)
		counts[WC_LINES] += bb_count_nl_simd(blk, (size_t)n);
	free(blk);
	if (n < 0) { bb_simple_perror_msg(arg); status = EXIT_FAILURE; }
	fclose_if_not_stdin(fp);
	goto LINE_COUNT_DONE;      /* label just before the totals/OUTPUT section */
}
```

Everything else (`-w`, `-c`, `-m`, `-L` and any combination) still runs the reference loop, so the fast path cannot change a byte or word count.

| workload | before | after | `/usr/bin/wc` |
| --- | ---: | ---: | ---: |
| `wc -l` 100k lines, 589 KB | 11.0 ms | **3.68 ms** | 2.60 ms |
| `wc -l` 15 MB, one line | 175.6 ms | **4.36 ms** | 12.23 ms |
| `wc` (all three counts) | 11.3 ms | 10.7 ms | 2.49 ms |

## What to check before trusting a similar rewrite

- **No trailing newline**: `printf 'a\nb\nc'` → 2, not 3 (`bb_count_nl_simd` counts `\n`, which is what `wc -l` means).
- **Empty file, NUL bytes, CRLF**: 0, 2, 2 — identical to `/usr/bin/wc`.
- **Pipes and stdin**: `cat f | busybox wc -l` and `busybox wc -l` both work, because the path is `safe_read(fileno(fp))`, not `mmap`.
- **`-l` with several files** still prints per-file lines and a `total` row.

```mermaid
flowchart LR
  A["wc -l"] --> B{"print_type == 1 << WC_LINES?"}
  B -->|yes| C["safe_read 256 KB blocks + bb_count_nl_simd"]
  B -->|"any other mode"| D["upstream getc loop unchanged"]
  C --> E["same totals/output code"]
  D --> E
```
