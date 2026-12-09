---
title: "More flags do not add coverage; only new branches do"
kind: "discovery"
summary: "Seven of twelve applet sweeps added zero coverage lines; only suites that entered new branches (less option/render paths, dpkg archive parsers) moved the number."
tags: [coverage, tests, less, dpkg, pty]
created: "2026-12-09T12:43:58.598Z"
updated: "2026-12-09T12:43:58.598Z"
---
More applet flags rarely add coverage: `stty` parses its settings in a table-driven loop, so 40 more settings touch the same lines as 4, and `top -b -n1`, `netstat -a/-t/-u` and `ip addr` each enter one branch and stay in it. Of twelve applets swept in one pass, seven moved by **zero lines**; the two that moved (+221 in `less.c`, +64 in `dpkg_deb.c`) both added *new branches*, not new flags.

| suite | file | before → after |
| --- | --- | --- |
| option + key matrix on `less` | `miscutils/less.c` | 42.7% → 61.2% |
| `.deb` parsers (`dpkg-deb -c/-f/-e/-x/-X`) | `archival/dpkg_deb.c` | → 97.1% |
| httpd-served `wget` variants | `networking/wget.c` | 59.8% → 62.8% |
| `stty` settings, `top -b`, `netstat -a/-t/-u`, `ip addr`, `ping -c1`, `mpstat`, `vi` keys, `ash -i` keys | those files | **0** |

```mermaid
flowchart LR
  A["new test"] --> B{"enters a branch nothing entered?"}
  B -->|"no: another value in a table"| C["0 new lines<br/>stty +40 settings, netstat flags"]
  B -->|"yes: error path, second protocol verb, different render mode"| D["+64..221 lines<br/>dpkg-deb on a plain ar, less -S/-p/-F"]
```

## The rule to apply before writing a suite

Ask what *branch* the test enters that nothing enters today: a second protocol command (`USER`/`PASS`/`RETR`/`QUIT` on ftpd) rather than more `netstat` flags; an error path (`dpkg-deb -c` on a plain `ar` archive, `wget` on a non-http URL); an option that selects different code (`less -S/-p/-t/-F`) rather than a value in a table; a different input shape (a 300 KB single line, a `.deb` with no `debian-binary`).

A pty key matrix needs the same discipline for a different reason: a long queued sequence desynchronises before it reaches the editing loops, so a widened `vi`/`ash -i` matrix added nothing while the existing short sessions kept their coverage. One key group per session, asserted after each, is the form that adds lines.
