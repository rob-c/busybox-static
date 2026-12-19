---
title: "A struct assignment copies the destination's size, not the allocation's"
kind: "gotcha"
summary: "`a = *b` copies sizeof(a) bytes even when b points to a 20-byte family-sized allocation — nc read 12 bytes past every IPv4 connect until ASan caught it."
tags: [c, heap-overflow, struct-assignment, len_and_sockaddr, nc, memcpy]
created: "2026-12-14T19:26:46.867Z"
updated: "2026-12-14T19:26:46.867Z"
---
A C struct assignment `a = *b` copies `sizeof(a)` bytes — the DESTINATION's size, never what the source pointer actually owns. When `b` points to a variable-sized heap allocation, that copy is an out-of-bounds read even though it looks like a plain assignment.

```text
len_and_sockaddr for "127.0.0.1"          the destination struct
(xhost2sockaddr -> str2sockaddr)          (stack, fixed size)

 +0  len (4 bytes)                        +0  len (4 bytes)
 +4  sockaddr_in (16 bytes)                +4  sockaddr_in6 union (28 bytes)
     allocation ends here ----+
                                          copy reads sizeof(remend) = 32 bytes
                                          ---- 12 bytes of heap redzone ----^
```

## The bug it found

`nc_bloaty.c` (both the `dolisten` path and the outbound path) did:

```c
struct len_and_sockaddr remend;   /* 32 bytes: 4-byte len + 28-byte v6 union */
...
remend = *themaddr;               /* reads 32 bytes from a 20-byte block */
```

`xhost2sockaddr("127.0.0.1", port)` returns an allocation sized `LSA_LEN_SIZE + sizeof(struct sockaddr_in)` — **20 bytes** for IPv4, because `str2sockaddr` (libbb/xconnect.c) sizes the block for the family it parsed. The whole-struct copy read 12 bytes past the end. Under the release build that is silent garbage in `remend`'s tail; under ASan it is a hard `heap-buffer-overflow` that aborts **every connect-mode `nc` invocation** — deterministic, not hostile-input-dependent, sitting in stock busybox's nc-1.10 port.

## The fix pattern

Copy exactly what the allocation owns — the fixed `len` field plus the `socklen_t`-many bytes it describes:

```c
memcpy(&remend, themaddr,
        offsetof(len_and_sockaddr, u) + themaddr->len);
```

## How to spot the pattern before ASan does

Any `= *ptr` (or a memcpy with `sizeof(struct)` rather than `sizeof(*ptr)`) where the source comes from a family- or size-parameterized allocator: `xhost2sockaddr`, `str2sockaddr`, any `len_and_sockaddr` produced by libbb. The destination is a fixed-size struct; the source never is. Grep for `= \*themaddr|= \*ouraddr|= \*lsa` and re-read each one.
