---
title: "Verify a root-only macOS capture path with a Linux container"
kind: "instruction"
summary: "Test `sniff`'s capture path in a native arm64 Linux container as root: build `linux-arm64` static, run with `--platform linux/arm64 --network none`, generate loopback traffic with httpd+wget, then read the pcap back with tcpdump."
tags: [sniff, capture, bpf, af-packet, docker, testing, pcap]
created: "2026-12-13T02:40:05.821Z"
updated: "2026-12-13T02:40:05.821Z"
---
`sniff`'s macOS path needs `/dev/bpf*`, which is `crw------- root wheel`, so on a machine where `sudo` wants a password that code cannot be exercised at all. The Linux `AF_PACKET` path can be: build the static Linux binary and run it as root inside a native arm64 container. Same decoder, same writer, same log format, a real kernel delivering real frames.

```text
macOS host                        native arm64 container (root, CAP_NET_RAW)
  ./build.sh linux-arm64   -->    /bb  (static busybox)
                                    sniff -i lo -w /out/live.pcap
                                    httpd + wget  -> loopback traffic
                                  /out/live.pcap
  <-- bind mount -----------------  
  tcpdump -r live.pcap  (third-party check, no privileges)
```

## The recipe

```sh
./build.sh linux-arm64                       # static musl, ~2 min

docker run --rm --platform linux/arm64 --network none \
  -v "$PWD/dist/linux-arm64/bin/busybox:/bb:ro" -v /tmp/out:/out \
  --entrypoint /bin/sh alpine:3.20 -c '
    cp /bb /tmp/busybox; chmod +x /tmp/busybox; BB=/tmp/busybox
    $BB sniff -i lo -c 6 -t 5 -w /out/live.pcap -L /out/live.log & SN=$!
    sleep 0.7
    mkdir -p /www; echo HELLO > /www/index.html
    $BB httpd -p 127.0.0.1:8090 -h /www; sleep 0.3
    $BB wget -q -O - http://127.0.0.1:8090/ || true
    wait $SN
    cat /out/live.log'
```

Root inside the container has `CAP_NET_RAW`, so `socket(AF_PACKET, SOCK_RAW)` and `bind()` succeed without any host change. `--network none` is enough: loopback traffic for `-i lo` is generated from inside by `httpd` + `wget`.

## Four things this catches that a fixture cannot

1. **The capture open path itself** — `if_nametoindex`, the `sockaddr_ll` bind, and whether `PACKET_IGNORE_OUTGOING` is honoured. Without it, loopback capture shows every frame **twice** (outgoing and incoming copy), which is exactly what the first run reported.
2. **Timestamps from the kernel buffer** rather than a hand-written header — how the "log stamps the replay time, in local time, with a Z suffix" bug surfaced: the log line and `tcpdump -r` of the same file disagreed by an hour plus seconds.
3. **The pcap writer against a third party** — `tcpdump -r live.pcap -n` prints `link-type EN10MB (Ethernet)` and decodes flags, sequence numbers and MSS options. A hand-rolled writer that an independent reader accepts is worth more than any self-consistency check.
4. **Both applets at once** — run `proxy` in the same container and the relay's own upstream hop appears in the capture, the only way to see that forwarding and capture agree about what the traffic was.

## Traps

- `--platform linux/arm64` is not optional on Apple Silicon: without it Docker pulls the amd64 image and the arm64 binary runs under a second emulation layer (it starts, but every timing and `sockaddr` assumption is suspect).
- A capture of exactly one TCP transaction is six packets. Twelve means loopback duplication is back; three means the client half is missing.
- Use the static build (`linux-arm64`), not `linux-arm64-musl-dyn`: a dynamic binary wants a loader and a libc the image may not match.
