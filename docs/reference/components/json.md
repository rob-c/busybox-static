# json_write / json_read

## What it does

`src/include/json_write.h` and `src/include/json_read.h` are the belt's JSON
layer. The writer emits correct strings, numbers and containers to a `FILE *`
with no allocation per value; the reader parses a document into one value model
that every format applet shares.

```c
bb_json_write_str(fp, "a \"quoted\" path");
bb_json_write_str_or_null(fp, f->artifact[0] ? f->artifact : NULL);

json_value_t *v = json_parse(text);
const char *s  = json_str(json_get(v, "id"), "default");
```

## How it does it

The writer is a handful of `fputc`/`fwrite` calls with a switch for the seven
characters JSON requires to be escaped, plus `\u00XX` for control bytes. There is
no document tree on the writing side: an applet streams the object it already
has in memory, which is why `-F ndjson` can emit one finding at a time without
building a second structure.

The reader is a recursive-descent parser that allocates into a single value tree
(`json_value_t`), with typed accessors (`json_str`, `json_int`, `json_bool`,
`json_get`, `json_len`) so no applet needs its own walk. `json_free` releases a
whole tree at once, because the ownership rule is "the tree owns its members".

## Why that's useful

Two properties matter more than speed here. First, one value model means a path
expression works on JSON, YAML, TOML and XML (`json`, `yq`, `toml`, `xml`)
instead of a per-format query language. Second, correctness at the edges: an
artifact path with a quote, a newline or a control byte is a JSON injection if
the writer is hand-rolled, and several applets in this tree emit paths taken
straight from a hostile filesystem.
