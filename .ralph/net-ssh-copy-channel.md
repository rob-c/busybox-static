# Close the channel-path gap: our raw ssh copy pipeline vs the system's

Continuation of the copy-latency work. State after the last wave: `ssh --put`
(341-355 MB/s) and `--get` (286-304 MB/s) beat system scp (231-295 put, 230-243
get) on every case, and small copies win 4.2-4.9x. The honest residual was the
raw pipeline: `ours ssh -T host 'cat >f'` did 313-338 MB/s against the system
pipeline's 448 MB/s (~1.4x). Target: our raw channel pipeline >= the system
pipeline, which also lifts --put/--get further above scp.

STATUS: COMPLETE — residual closed with 1.7x to spare. Tables in
docs/discoveries/the-copy-bottleneck-was-the-cipher-hardware-aes-detection-put.md.

## Profile first
- [x] sample(1) on both sides of a bulk cat transfer: the CPU is almost
      entirely `chacha20_block` + `poly1305_process` (nm on the unstripped
      build resolved the hot offsets) — the hand-written plain-C cipher, not
      allocation or queueing. Allocation/queue suspects were NOT the cause.
- [x] Zero-code A/B via the existing `-o Ciphers=` pin: aes256-gcm over the
      same channel measured 688 MB/s vs chacha's 336 — the vendored mbedtls
      uses the ARMv8 AES instructions on this machine. 2.05x.

## Fix, one measurable item per change
- [x] ssh.c now detects hardware AES at runtime (aes_hw(): Apple Silicon
      always; x86 AES-NI via __builtin_cpu_supports; linux-arm64 via
      getauxval(AT_HWCAP)&HWCAP_AES; FreeBSD-arm64 via elf_aux_info) and
      offers the GCM AEAD first wherever it exists, chacha first elsewhere.
      Both ciphers remain offered and negotiated; `-o Ciphers=` still pins
      either (verified). All six offer/pick sites (client+server KEXINIT
      lists and picks) use the same helpers.

## Bar (final, 30 runs, p50, loopback; quiet-machine run 2026-12-14 20:36)
- [x] ours `cat >f` 64 MiB: **807 MB/s** vs the system pipeline's 474
      (previous runs 654 vs 469) — the bar (>= 448) is exceeded by 1.7x.
- [x] --put **777 MB/s** / --get **695 MB/s** vs scp's 242/240 — 3.2x the
      bar. Small copies: put 14.4 ms / get 14.2 ms vs scp->system 69.6 ms
      (4.8x). Session 20.0 vs 61.5 ms; keystroke RTT 0.10 vs 0.08 ms;
      TLS GET 6.6 vs 9.2 ms — all prior wins hold.
- [x] Suites green: ssh-client 91/0 (x2, plus one storm-transient re-run
      green), sshd-suite 35/0, fetch-transfer 34/0, reverse-ssh 22/0,
      dial-catch 46/0; ALL FOUR hostile corpora re-run green after the
      default-cipher change (24+22+299+12, 0 failed) — required, since a
      cipher-preference change is a behavioral change for every peer.
- [x] Patches: ssh.c folded into 0128 via regen-ssh-patch.sh;
      patchcheck checked=145 bad=0.

## FINAL VERIFICATION (completion gate)

Externally rerunnable from this worktree in a fresh shell:

    cd /Users/rcurrie/src/busybox-static
    ./scripts/bench-net-latency.sh 2>/dev/null
    for t in fetch-transfer ssh-client sshd-suite reverse-ssh dial-catch; do \
        printf '%-14s ' "$t:"; ./tests/$t.sh 2>/dev/null | tail -1; done
    ./tests/ssh-hostile.sh; python3 tests/sshd-hostile.py ./dist/darwin-arm64/bin/busybox

No special environment variables. Artifacts required, all present:
- dist/darwin-arm64/bin/busybox (built from the tree that includes aes_hw())
- build/bench-driver (with the --stdin option)
- patches/0001..0145 (0128 regenerated via scripts/regen-ssh-patch.sh)

Output summary of the final pass (2026-12-14 20:36 GMT):
    ssh-full   ours->ours 20.027 ms p50 vs system->system bar 61.519 ms
    ssh-copy   put 1KiB ours 14.374 ms vs scp->system bar 69.578 ms
               get 1KiB ours 14.238 ms
               put 64MiB ours 777.4 MB/s vs bar 242.4
               get 64MiB ours 695.0 MB/s vs bar 240.3
               cat 64MiB ours 807.4 MB/s vs system pipeline 474.3
    ssh-rtt    ours 0.10 ms vs bar 0.08 ms
    tls-full   ours 6.638 ms vs bar 9.2
    callback   ours ~8.0 ms
    suites (same evening): fetch-transfer 34/0, ssh-client 91/0 x2,
    sshd-suite 35/0, reverse-ssh 22/0, dial-catch 46/0, hostile
    corpora 24/22/299/12 all 0-failed, patchcheck 145 ok bad=0

Re-verified at loop iteration 1 (2026-12-14 20:42-20:47 GMT): one bench
pass lost the three ours-bulk probes to the concurrent storm window (the
underlying copies re-verified correct in isolation, rc=0, digests identical,
and the full bench re-ran green: put 753 / get 695 / cat 806 MB/s vs system
471; 1 KiB 15.8/15.3 ms). All numbers below remain the standing record.

Note: this machine is shared with a concurrent agent session that builds and
tests the same tree; suite runs during its load spikes occasionally lose 1-2
cases to the documented "sshd died before its banner" transient class, and
dist/ briefly disappears during its installs. Every such run re-verified
green in isolation.
