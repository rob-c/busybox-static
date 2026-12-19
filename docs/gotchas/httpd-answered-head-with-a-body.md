---
title: "httpd answered HEAD with a body — assert the bytes, not the status"
kind: "gotcha"
summary: "`HEAD` returned 200 + the whole file (and 404 + the HTML page) because the body-send block ignored the method flag; patch 0152 adds `req_is_head` guards, and tests must assert HEAD's bytes, not just its status."
tags: [httpd, http, head, rfc9110, coverage, bug]
created: "2026-12-18T00:26:46.554Z"
updated: "2026-12-18T00:26:46.554Z"
---
`httpd` answered a `HEAD` request with the whole entity body — headers, then the file, or headers, then the generated error page. RFC 9110 §9.3.2 requires the same header fields as `GET` and no content. It is an upstream busybox bug, present in the tree before this port's patches, and it surfaced only because a coverage suite asserted HEAD byte-for-byte instead of just its status line.

## What was wrong

`httpd_main` decides `SEND_HEADERS` vs `SEND_HEADERS + SEND_BODY`, and `send_file_and_exit()` honours that only for the header call: the body-send block runs unconditionally, and the range branch even rewrites `what` to `SEND_BODY`. The generated error page in `send_headers()` had the same problem, so `HEAD /missing` returned a 404 followed by the HTML page.

Measured before the fix, `HEAD /a.txt` on a 6-byte file: 41 header bytes + `hello\n` — 214 bytes total.

## The fix (patch 0152)

A file-scope `req_is_head` is set when the request method parses as `HEAD`, and two guards use it: the body-send block in `send_file_and_exit()` and the `infoString` error-page write in `send_headers()`. `Content-Length` still describes what a `GET` would return, which is exactly what a HEAD response should advertise.

```text
request              before                          after
HEAD /a.txt          200 + 6 body bytes              200, no body, Content-Length: 12
HEAD /a.txt Range    206 + 3 body bytes              206, no body, Content-Length: 3
HEAD /missing        404 + generated HTML body       404, no body
GET  *               unchanged                       unchanged
```

## Assert it as bytes, not as a status

`tests/cov-httpd-deep.sh` checks `head_no_body`, `head_content_length`, `head_range_status`, `head_range_no_body`, `head_404_status` and `head_404_no_body`. The general lesson: a conformance test on an optional-idempotent method has to read the body, or the bug hides behind a correct status line for years.
