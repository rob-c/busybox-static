---
title: "bb_json_write_str owns its quotes"
kind: "gotcha"
summary: "bb_json_write_str(FILE*, s) writes the surrounding quotes itself — printf only the keys and separators around it, or every value comes out double-quoted and the object is undecodable."
tags: [json, json_write, bb_json_write_str, printf, patch-0225]
created: "2026-12-26T07:00:00.000Z"
updated: "2026-12-26T07:00:00.000Z"
---

`bb_json_write_str(FILE*, s)` (src/include/json_write.h) writes the surrounding
quotes itself. When composing a JSON object with printf around it, print only
the keys and separators (`printf("{\"name\":")`), never `\"` before or after the
helper call — doubling the quotes produces `"name":""api""` and a decode
failure at the first field.

The name suggests "write this string into my JSON output," so the natural call
is `printf("\"name\":\""); bb_json_write_str(stdout, val); printf("\",...")` —
which yields two quote pairs around every value. The failure surfaces far from
the cause: consumers report a parse error at byte N ("expected ',' or '}'"),
and the extra quotes are easy to miss in a long object.

The correct shape (as in patch 0225's `bb_lua_print_api()`, after the first
attempt doubled every field):

```c
printf("{\"name\":");
bb_json_write_str(stdout, val);
printf(",\"kind\":");
```

Verify with `busybox lua --api --format json | busybox lua -e 'assert(bb.json_decode(io.read("*a")))'`.
