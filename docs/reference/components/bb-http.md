# bb_http

## What it does

`src/include/bb_http.h` is the HTTP layer the client applets share: a request
builder, a response reader with `Content-Length` and chunked framing, connect and
idle timeouts, keep-alive, and a sink callback for the body
(`struct bb_http_sink`) so a response can stream to a file or a hash as it
arrives.

## How it does it

The reader parses the status line and headers into a bounded structure, then
hands body bytes to the sink in chunks, honouring framing until the terminal
chunk or the declared length. Timeouts are per phase (connect vs idle) because a
slow DNS answer and a stalled body are different failures. `HEAD` is answered
with headers only on the server side (`httpd`), which is a correctness rule: a
client that receives a body for a `HEAD` desynchronises the connection.

## Why that's useful

Six applets speak HTTP and all six need the same framing rules; getting chunked
decoding or `HEAD` wrong once means every client built on it is wrong. A sink
callback is what lets `curl -o` write a 2 GiB file without buffering it, and lets
a hash be computed while downloading.
