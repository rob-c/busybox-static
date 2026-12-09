---
title: "Lua 5.4 luaL_buffinit() pushes a UBox userdata slot onto the stack"
kind: "gotcha"
summary: "In Lua 5.4, calling encode_val(L, -1, &B, 0) right after luaL_buffinit(L, &B) reads the buffer's UBox userdata at -1 instead of the return value, silently serializing every result as null; call l_bb_json_encode via lua_pcall instead."
tags: [lua, lua-server, json, stack, patch-0058, gotcha]
created: "2026-12-09T00:35:00.000Z"
updated: "2026-12-09T00:35:00.000Z"
---
In `busybox lua --server` (`src/miscutils/lua_applet.c`, `patches/0058`), the first implementation serialized the chunk's return value with:

```c
luaL_Buffer B;
luaL_buffinit(L, &B);
encode_val(L, -1, &B, 0);   /* BUG: -1 is now the UBox userdata! */
luaL_pushresult(&B);
```

Every valid request (`{"id":1,"code":"return 42"}`) returned `{"id":1,"ok":true,"stdout":"","result":null}`.

## Why

In Lua 5.4 (`lauxlib.c`), `luaL_buffinit()` pushes a `UBox` userdata onto the Lua stack to anchor dynamic buffer growth against GC. Calling `encode_val(L, -1, &B, 0)` therefore inspects the `UBox` (`LUA_TUSERDATA`), which hits `encode_val`'s `default:` branch and emits `"null"`.

Calling `encode_val()` directly outside a protected call also risked aborting the persistent server via Lua panic if user code returned a cyclic table (`depth > 64` calls `luaL_error()`).

## The fix

Invoke `l_bb_json_encode` through `lua_pcall(L, 1, 1, 0)`:

```c
lua_pushcfunction(L, l_bb_json_encode);
lua_insert(L, -2);
if (lua_pcall(L, 1, 1, 0) == LUA_OK) { ... }
```

`l_bb_json_encode` reads argument `1` (stable positive index) and any nesting error is caught cleanly and returned as `"ok":false,"error":...` without terminating the server.
