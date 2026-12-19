---
title: "A busybox numeric option argument is `o:+`, not `o+:`"
kind: "gotcha"
summary: "Mark a busybox numeric option `o:+`, not `o+:` — the wrong order makes `+` a real option char, shifting every switch_on bit and turning the argument into a string pointer, so filters and timeouts silently become zero."
tags: [busybox, getopt32, option-parsing, applet-authoring]
created: "2026-12-13T02:24:30.903Z"
updated: "2026-12-13T02:24:30.903Z"
---
In busybox, a numeric option argument is marked `o:+` — the colon comes **first** and the plus is then erased from the spec, so it does not consume a bit. Writing `o+:` instead makes `+` a real option character, which silently shifts every `switch_on` bit after it and leaves the numeric argument treated as a string, so `-p 53` stores a pointer in an `int` and filters match nothing.

## What the parser actually does

`src/libbb/getopt32.c:378` walks the spec, gives each option the next bit, and after consuming `:` looks at `s[1]`:

```c
if (*++s == ':') {
    on_off->optarg = va_arg(p, void **);
    if (s[1] == '+' || s[1] == '*') {
        /* 'o:+' or 'o:*' */
        on_off->param_type = (s[1] == '+') ? PARAM_INT : PARAM_LIST;
        overlapping_strcpy((char*)s + 1, (char*)s + 2);   /* the '+' disappears */
    }
    while (*++s == ':') continue;
}
on_off++;
c++;                    /* one bit, one option char */
```

```text
spec "c:+t:+s:+H:p:+P:xJSL:q"      spec "c+:t+:s+:H:p+:P:xJSL:q"
  c = 8   (int)                      c = 8    (flag, argument = string pointer)
  t = 0x10 (int)                     + = 0x10 (a real option character!)
  s = 0x20 (int)                     t = 0x20 (flag, argument = string pointer)
  H = 0x40  p = 0x80                 + = 0x40  s = 0x80  + = 0x100 ...
  P = 0x100 x = 0x200                p = 0x400  P = 0x1000  x = 0x2000
```

## How it presents

- Numeric filters and timeouts silently do nothing: `-p 53` yields `filter_port=0`, `-t 5` yields a zero timeout.
- Flags act like *other* flags, one position off: `-x` behaves like `-q`, `-J` prints text. This is what makes the bug look like a logging problem rather than an option-parsing one.
- Nothing crashes and nothing warns, because storing a `char *` into an `int` through `va_arg(void **)` is perfectly legal.

The existing `ssh.c` spec `"p:+i:o:Tv"` is the correct form; copying its shape is what makes a new applet's numbers work on the first try. When in doubt, print the parse once:

```c
bb_error_msg("opt=%#x port=%d proto=%s", opt, i_port, s_proto ?: "-");
```

and run one option at a time. That one line is what turned three failed builds into an exact bit map (`x`=0x2000 instead of 0x200, `-t` unmapped) and confirmed the cause.
