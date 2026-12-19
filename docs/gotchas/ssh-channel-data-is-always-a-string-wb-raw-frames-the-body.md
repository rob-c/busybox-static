---
title: "SSH channel data is always a string: wb_raw frames the body wrong and a silent peer deadlocks a per-message sender"
kind: "gotcha"
summary: "SSH CHANNEL_DATA payloads are length-prefixed strings — wb_raw instead of wb_str makes the server read \"GET \" as a 1.1 GB length; and a body-streaming loop that waits for peer messages deadlocks."
tags: [ssh, channel-data, wb_str, framing, deadlock, sandbox, unlink, fetch]
created: "2026-12-14T15:37:07.828Z"
updated: "2026-12-14T15:37:07.828Z"
---
While wiring `fetch` into the ssh client, two bugs cost the most time, and both are general rules about the SSH channel layer in src/networking/ssh.c: channel payloads are length-prefixed strings, and a streaming sender must not wait for peer messages. A third finding: the seatbelt sandbox denies unlink, so cleanup after a failed transfer silently no-ops.

## What happens

- `wb_u8(MSG_CHANNEL_DATA); wb_u32(chan);` followed by `wb_raw(&w, body, len)` sends the body WITHOUT its SSH string length. The receiving side's `rb_str` then reads the first four body bytes as the length — for a "GET /path..." line that is 0x47455420 ("GET "), a 1.1 GB length that fails the bounds check and dies as "truncated string (len 1195725856)". This bit twice: the fetch request line and the PUT body chunks. The tell: the server dies immediately after a DATA message whose size is exactly 9 + payload length.
- A client streaming a large body with one `if (!is_get && put_go && put_left > 0 && remote_win > 0)` chunk per loop iteration deadlocks after the first 32 KB chunk: the loop body only runs after `pkt_recv` returns a message, and the server sends NOTHING while consuming a body (its only reply is the final DONE). It must be a `while` — drain everything the window allows, fall back to pkt_recv only for window adjusts and the trailer.
- `ssh --get` opens the local file before auth (so the open fd passes the sandbox's file denials) and registers an atexit cleanup for failed transfers — but the sandbox applied after auth denies unlink too, so the empty pre-created file survives a failed transfer (with `-o Sandbox=no` it is removed). The invariant tests can hold is "absent or EMPTY, never partial".

## What to do

- Every CHANNEL_DATA body goes out with `wb_str(&w, bytes, len)` — never `wb_raw` — on both the client and server sides of a channel.
- Stream bodies in a `while (window allows)` loop; treat `pkt_recv` as the source of window adjusts and trailers, not of pacing.
- The sshd subsystem child must not `chdir("/")`: `srv_spawn` does not, and paths must resolve against the server's cwd so relative paths behave like exec'd commands.

```mermaid
flowchart TD
    A["wb_u8(94) + wb_u32(chan) + wb_raw(body)"] -->|server parses| B["rb_str reads 'GET ' as u32 len"]
    B --> C["die: truncated string (len 1195725856)"]
    D["PUT: one chunk per received message"] -->|loop back to pkt_recv| E["no message ever arrives"]
    E --> F["deadlock after the first chunk"]
    G["failed --get under the sandbox"] --> H["unlink denied: empty file remains"]
```
