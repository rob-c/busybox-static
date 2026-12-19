---
title: "The terminal contract: ssh, tmux, screen and the clipboard"
kind: "instruction"
summary: "`clip` and `term` put a session's facts and its clipboard behind one detector: OSC 52 crosses ssh, tmux/screen buffers work inside a multiplexer, `run --pty` follows a resize, and `tests/tty-clip.sh` proves each with a real pty, screen session and sshd."
tags: [clipboard, osc52, ssh, tmux, screen, pty, resize, terminal]
created: "2026-12-19T15:56:16.566Z"
updated: "2026-12-19T15:56:16.566Z"
---
The toolbelt now behaves the same in a local terminal, over `ssh`, inside `tmux` and inside `screen`, and `clip` moves text to the clipboard of the terminal the user is sitting at. Two applets (`clip`/`pbcopy`/`pbpaste`, `term`), one shared detector (`bb_tty.h`), and three fixes to existing code: `run --pty` follows a resize, `sshd` exports `SSH_CONNECTION`, and the clipboard picks a backend by session shape rather than by what is installed.

```mermaid
flowchart LR
  E["fstat x3 + TERM, TMUX, STY,<br/>SSH_TTY, SSH_CONNECTION, COLORTERM"] --> D["bb_tty_detect()"]
  D --> T["term -J<br/>assertable session facts"]
  D --> C{"clip: which channel reaches the user?"}
  C -->|"in tmux"| M["tmux load-buffer"]
  C -->|"in screen"| S["screen -X register"]
  C -->|"ssh, no forwarded display"| O["OSC 52 to /dev/tty<br/>(DCS-wrapped under tmux)"]
  C -->|"local desktop"| N["pbcopy / wl-copy / xclip"]
  O -.->|"no tty"| F["honest failure, no silence"]
  R["run --pty"] -->|"SIGWINCH"| W["TIOCSWINSZ on the pty<br/>+ SIGWINCH to the guest"]
```

## What is guaranteed, and how it is proven

| guarantee | mechanism | evidence |
|---|---|---|
| a copied string reaches the terminal you are at, over ssh | OSC 52 written to `/dev/tty`, DCS-wrapped under tmux | `tests/tty-clip.sh`: a real loopback sshd, `ssh -t`, capture shows `ESC ] 52 ; c ; <base64> BEL` with the payload decoded back |
| the same inside tmux | the DCS wrapper `ESC P tmux ; … ESC \` | hex assertion on a pty with `$TMUX` set |
| inside screen | `screen -S <session> -X register` | a live `screen -dmS` session, payload accepted |
| a pane resize reaches a full-screen guest | SIGWINCH → `TIOCGWINSZ` from our tty → `TIOCSWINSZ` on the pty → `SIGWINCH` to the guest group | pty driver resizes 80x24→132x40 mid-run; the guest's second `stty size` reports `40 132` |
| `--pty-size` still pins a size | `winch_arm()` is skipped when it was given | same run with the pin: both reads stay `24 80` |
| a program inside a session served by *our* sshd knows it is over ssh | `SSH_CONNECTION`/`SSH_CLIENT` exported by `srv_spawn` | `term -c` inside `busybox ssh` reports `over_ssh:true` |
| nothing is silent | no tty and no backend → exit 1 with the reason; OSC 52 paste and screen paste refuse with the reason; a native tool that cannot reach a display falls back to the escape and says so | five negative assertions |

`tests/tty-clip.sh` is 62 checks in ~8 s on macOS (45 passed, 2 skipped in a container without screen or a startable sshd), and `tests/pty.sh` stays at 100/100.

## The decisions worth keeping

- **Detect, do not query.** Device-attributes or an OSC 52 read would answer more, but a query can hang and a harness cannot distinguish "unsupported" from "slow", so every fact comes from `fstat` and the environment.
- **Session shape picks the channel, not the presence of a binary.** A multiplexer's buffer wins inside one because it works whatever the terminal supports; over ssh without a forwarded `DISPLAY`, OSC 52 wins over a *remote* `xclip`, because the clipboard that matters is the one at the end of the connection.
- **The escape goes to `/dev/tty`, never to stdout.** `something | clip copy` is the shape everyone writes, and it must leave the pipe clean.
- **tmux sets `TERM=screen-*`.** `$TMUX` has to win over the TERM name or a tmux session is misreported as screen.
- **`env` options come before assignments.** `env TERM=x -u TMUX` runs `-u` as the command; that cost two test failures before the ordering was fixed.

## Limits, stated

A real `tmux` session could not be run on this machine (tmux is not installed); the tmux path is verified by detection plus the exact DCS bytes on a pty, and the backend is `tmux load-buffer`, which is what the wrapper would run. Our `sshd` refuses `pty-req`, so `SSH_TTY` is never set by it — `clip` under our own ssh without a pty fails honestly instead of pretending. Windows has `clip.exe`/`Get-Clipboard` in the applet's `_WIN32` branch and no OSC 52 path, and that branch is compiled, not exercised.
