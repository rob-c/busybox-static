# Container images & recipes

Three container images of `busybox-static` for Docker or Podman, plus ready-to-paste `FROM scratch` and sidecar recipes:

| Image | Base | Build used | Binary + Sidecar (arm64) | Image size (arm64) |
|---|---|---|---|---|
| `busybox-static:scratch` | `scratch` (nothing) | `dist/linux-ARCH` (static musl, `0 NEEDED`) | 7.6 MB + 11 MB `libbb_grammars.so` (`0 NEEDED`) | ~19 MB |
| `busybox-static:alpine` | `alpine:3.22` | `dist/linux-ARCH-musl-dyn` (system `ld-musl`) | ~7 MB + 11 MB `libbb_grammars.so` | ~27 MB |
| `busybox-static:alma9` | `almalinux:9-minimal` | `dist/linux-ARCH-glibc` (glibc ≥ 2.28, system NSS) | ~7 MB + 11 MB `libbb_grammars.so` | ~140 MB |

The `scratch` image contains only `/bin/busybox` (static musl, `0 DT_NEEDED`), its 544 applet symlinks, `/lib/libbb_grammars.so` (also `0 DT_NEEDED`, mapped directly in-process on first grammar use by `ast`/`outline`/`index`/`bat`/`difft`/`sg`/`lua`), and a minimal `/etc` (`passwd`, `group`, `os-release`). Drop `/lib/libbb_grammars.so` if you do not need tree-sitter parsing and the entire `FROM scratch` image shrinks to **~8 MB** — non-grammar applets keep working and grammar applets degrade cleanly without crashing.

In Alpine and Alma the build lives in `/opt/busybox`, so it never replaces the
distro's own tools; Alpine keeps its own `/bin/busybox`. `busybox` on `PATH` is
this build (`/usr/local/bin/busybox`), and its applets are searched after the
distro's.

```sh
./build.sh linux-arm64 && ./build.sh linux-arm64-musl-dyn && ./build.sh linux-arm64-glibc
containers/build.sh                 # all three; or: containers/build.sh alma9 --arch amd64
containers/test.sh                  # image checks + reverse ssh/pty into each one
CONTAINER_ENGINE=podman containers/build.sh
```

`containers/build.sh --build` runs `./build.sh` for any dist tree that is
missing. Each image builds from a small staged context under `build/containers/`.

## Drop-in `FROM scratch` & distroless recipes

### 1. Minimal `FROM scratch` image from a GitHub release binary (~8 MB, or ~19 MB with tree-sitter)

```dockerfile
FROM scratch
# Required: static binary (0 DT_NEEDED)
COPY busybox-static-1.39.0-aac079e-linux-amd64 /bin/busybox
# Optional: 0-DT_NEEDED grammar sidecar for ast/outline/index/bat/difft/sg/lua
COPY busybox-static-1.39.0-aac079e-linux-amd64.grammars.so /lib/libbb_grammars.so
ENV PATH=/bin
ENTRYPOINT ["/bin/busybox", "sh"]
```

### 2. Ephemeral debug sidecar in Kubernetes (`kubectl debug`)

```sh
# Attach busybox-static:scratch to a distroless pod's PID + network namespace
kubectl debug -it pod/my-app --image=busybox-static:scratch --target=app -- /bin/busybox sh

# Inside the debug container — inspect traffic, open/deleted files, DNS, cgroups, and posture
busybox tree --proc --deleted            # open files & deleted running executables in RGB red
busybox tree --net                       # interfaces, routes, rainbow MAC/IPv6
busybox tree --scan 10.96.0.0/24         # subnet + listening port tree
busybox ss -tulpn && busybox conntrack   # live sockets & NAT/conntrack table
busybox sniff -i eth0 -c 50 --dns --http # live packet capture & protocol decode
busybox dnsq -t A kubernetes.default.svc.cluster.local
busybox ctraudit && busybox cgstat       # container isolation audit & cgroup v1/v2 metrics
busybox prof stat -T -- /app/worker      # process-tree CPU/IPC profiler
```

### 3. Isolated sandbox inside or outside a container (`box` + WireGuard / HTTP proxy)

```sh
# Confine a command with read-only access above $PWD, read-write at/below $PWD, and isolated networking
busybox box --ro-above "$PWD" --net=none -- ./untrusted-script.sh

# Route a boxed command exclusively through a WireGuard peer or HTTP CONNECT proxy
busybox box --ro-above "$PWD" --wg /etc/wg/peer.conf -- busybox tree --scan 10.200.0.0/24
busybox box --ro-above "$PWD" --http-proxy http://127.0.0.1:8080 -- busybox curl https://example.com
```

### 4. Selecting the grammar set (`TS_GRAMMARS` & `TS_LAZY`)

- Default builds ship the **14 core grammars** (`c cpp python javascript typescript tsx go rust bash java json yaml html css`) in the ~11 MB sidecar (`TS_GRAMMARS=core TS_LAZY=1`).
- Build all **53 grammars** into the sidecar: `TS_GRAMMARS=full ./build.sh linux-arm64` (~55 MB sidecar; binary stays ~7.6 MB).
- Build a single fat binary with no sidecar file: `TS_LAZY=0 ./build.sh linux-arm64`.
- Override the sidecar location at runtime on any platform: `BB_GRAMMARS=/path/to/libbb_grammars.so busybox outline main.c`.

## Reaching a container with dial/catch

With no command, the entrypoint (`rssh-entry`) calls back to an operator.
The container needs outbound access only: no published ports, no inbound path.

```sh
# operator, on the host:
busybox catch --ssh -L -k "$SECRET"            # relay on 127.0.0.1:2222
# the container:
docker run -d -e CATCH_ADDR=host.docker.internal:8443 -e DIAL_KEY="$SECRET" \
    -e RSSH_AUTHORIZED_KEYS="$(cat ~/.ssh/id_ed25519.pub)" busybox-static:alma9
# operator:
ssh -p 2222 root@127.0.0.1                     # OpenSSH or busybox ssh
```

| Variable | Meaning |
|---|---|
| `CATCH_ADDR` | operator `HOST[:PORT]` (port default 8443) |
| `DIAL_KEY` / `DIAL_KEY_FILE` | shared passphrase (TLS-PSK); never put on the command line |
| `RSSH_MODE` | `ssh` (default): busybox `sshd -i` over the channel; `pty`: a PTY shell straight to `catch` |
| `RSSH_AUTHORIZED_KEYS` | public keys allowed in (ssh mode), or mount `/root/.ssh/authorized_keys` |
| `RSSH_ONCE=1` | exit after one session instead of calling back again |

Each callback serves one session. The entrypoint dials again after each one,
so pair it with `catch -L`. The relay accepts exactly one local connection per
callback, so don't probe it with `nc -z`: that uses up the session.

Each container generates its own sshd host key on the first session. Host
keys are never baked into the image.

**Terminal limits:** busybox `sshd` refuses `pty-req`, so `--ssh` sessions run
commands and shells without a tty: no prompt, line editing or job control.
OpenSSH falls back to such a session, and `ssh -T` avoids the warning. For a
real terminal, use `RSSH_MODE=pty` with plain `catch` (no `--ssh`). That gives
the operator a `/dev/pts` shell in the container.

With Podman the host is `host.containers.internal`; `containers/test.sh` picks
it automatically, and `CALLBACK_HOST` overrides it.
