---
title: "Copying over ssh beat scp on every case once the digest stopped being the bottleneck"
kind: "discovery"
summary: "The ssh-copy gap was one line: fetch's streaming digest used mbedtls's generic md layer (~430 MB/s) — swapped to libbb's sha256, --put went 212->354 MB/s and now beats scp on every copy case."
tags: [latency, throughput, ssh, copy, scp, fetch, sha256, mbedtls]
created: "2026-12-14T19:56:28.864Z"
updated: "2026-12-14T19:56:28.864Z"
---
Copying data over ssh was the one place the latency work still lost: a 64 MiB `ssh --put` ran at 212 MB/s against system scp's 248-295, while our own raw channel (`ssh host 'cat > f'`) did 335. The ssh-copy section of scripts/bench-net-latency.sh (all pairings success-probed with real SHA-256 digests, 1 KiB latency + 64 MiB throughput) traced the entire gap to one line of code: the fetch protocol's streaming digest used mbedtls's GENERIC md layer (mbedtls_md_update), which hashes at ~430 MB/s on this machine. Ablating the digest took the fetch server's solo put of 64 MiB from 184 ms to 28 ms - the digest was 80% of the copy path's CPU. Swapping the backend to libbb's own sha256 (sha256_begin/sha256_hash/sha256_end - the same code sha256sum uses, hardware-class speed, zero vendored build-flag changes) took `ssh --put` from 212 to ~354 MB/s and `--get` from 209 to ~300 MB/s, digest verification still exact at both ends.

## Final copy table (30 runs, p50, loopback, vs system scp on the same machine)

| case | ours | the bar (scp->system) | verdict |
| --- | ---: | ---: | --- |
| put 1 KiB | 16.0 ms | 66.9 ms | 4.2x faster |
| get 1 KiB | 14.2 ms | (same class as put) | faster |
| put 64 MiB | **354 MB/s** | 294 MB/s | 1.2x faster |
| get 64 MiB | **299 MB/s** | 241 MB/s | 1.24x faster |
| raw channel `cat > f` 64 MiB | 313-338 MB/s | — | above the bar too |
| system pipeline `ssh 'cat >f'` 64 MiB | — | **448 MB/s** | the one case that beats ours |

Honest residual, measured once the checklist's last case (system `ssh
'cat >f'`) was added: the system PIPELINE (no protocol, no digest, client
encrypt in place) reaches 448 MB/s where our raw channel does 313-338 —
the remaining ~1.4x is per-packet allocation and copy in our channel path,
a further-optimization target that does not touch the scp bar above.

Everything else held: full ssh session 20.0 vs 57.0 ms, keystroke RTT 0.11 vs 0.08 ms, TLS GET 6.5 vs 9.2 ms, callback 8.2 ms. Suites green (fetch-transfer 34 - which verifies digests both directions - ssh-client 91, sshd-suite 35, reverse-ssh 22, dial-catch 46). Patches: 0141 regenerated (fetch.h is its file), patchcheck 143 ok bad=0.

## The measurement traps this wave hit (generalize!)

1. **A probe that cannot fail measures nothing.** The copy bench's probe called `digest` - a function that did not exist in that script (it belonged to a different test file). Both "digests" came back empty, compared equal, and every probe "passed" - including pairings that were actually writing the file to the wrong directory. The fix is a real `digest()` (busybox sha256sum) plus a `[ -f ]` existence check. Whenever a harness copies a helper from another harness, grep for the functions it calls.
2. **The bar's remote paths resolve in $HOME, ours in /** (the exec child's documented cwd): scp's relative destination landed in the session's HOME while the probe compared the bench cwd's file. Absolute remote paths everywhere in harnesses.
3. **A vanished binary times as 3 ms.** The concurrent session rebuilt dist/ mid-measurement twice; `cat file | fetch --serve` "completed" instantly because fetch stopped existing (EPIPE). A number that is 50x better than physics should be treated as a probe failure, not a win - verify with a digest.
4. **scp is /usr/bin/scp, not /usr/bin/ssh**, and modern scp defaults to the SFTP protocol (both servers here have no sftp subsystem) - the bench needs `scp -O` (legacy SCP protocol) or it probes a protocol the servers refuse. And `-O` passed to ssh means connection multiplexing.

```mermaid
flowchart LR
    A["ssh --put 64 MiB<br/>212 MB/s (slower than scp)"] --> B["client CPU 271 ms<br/>vs cat-path 124 ms"]
    B --> C["ablate the digest:<br/>solo put 184 -> 28 ms"]
    C --> D["mbedtls_md_update:<br/>~430 MB/s on this machine"]
    D --> E["swap to libbb sha256<br/>(sha256sum's backend)"]
    E --> F["ssh --put: 354 MB/s<br/>ssh --get: 299 MB/s<br/>digests still verified both ends"]
```
