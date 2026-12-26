---
title: "tree --container is empty on macOS; busybox curl has no --unix-socket for the docker daemon"
kind: "gotcha"
summary: "On Darwin, `busybox tree --container` reports no containers because Docker Desktop runs them in a VM, and `busybox curl` cannot reach docker.sock (no --unix-socket), so container mounts need the docker CLI plus nsenter into the VM."
tags: [tree, docker, macos, container, curl, mounts, lima, nsenter]
created: "2026-12-20T02:15:25.420Z"
updated: "2026-12-20T02:15:25.420Z"
---
Asking this plugin to list container mounts on macOS returns an empty `containers` node, and that is the correct answer rather than a bug: Docker Desktop (and Colima/Lima) run a Linux VM, so no host process is namespace- or chroot-isolated and the only boundaries `tree --jail` can show are Seatbelt ones belonging to normal apps.

```mermaid
flowchart LR
  A["host /Users/rcurrie<br/>(APFS, tree --mounts sees this)"] -->|virtiofs0| B["VM /run/host_virtiofs/Users"]
  B -->|fakeowner mark| C["VM /host_mnt/Users<br/>/run/host_mark/Users"]
  C -->|bind mount| D["container /app/data<br/>fakeowner rw"]
  V["Docker.raw 1.8T sparse file<br/>host, NOT a mount"] --> E["VM /dev/vda1 ext4 /var/lib/docker"]
  E --> F["volumes/*/_data<br/>vol tar_data"]
  F -->|volume| G["container /app/data rw"]
  S["Docker Desktop socket proxy"] -->|tmpfs| H["container /run/docker.sock"]
```

## What each tool actually returns

- `busybox tree --container [-J]` prints `containers  [no chroot/namespace/jail-isolated process here; sandbox-only boundaries are under tree --jail]` and reports `1 nodes (containers)`. It works as documented only where the host kernel is the container host, i.e. inside the Docker Desktop Linux VM or on a Linux box.
- `busybox tree --mounts [-J]` shows the host mount tree only. Docker volume backing paths (`/var/lib/docker/volumes/*/_data`) do not appear anywhere on a Mac, because they live inside the VM's ext4 volume, which on the host is the single sparse file `~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw` and is not a mount.
- `busybox curl` has no `--unix-socket`, `--socket` or abstract-socket option (`busybox curl --help | rg -i unix` matches nothing), so it cannot talk to `/var/run/docker.sock` to read `/containers/json`. There is no docker/podman applet either; `busybox oci` is unrelated (it inspects local OCI layout dirs and v2 registries: `inspect|layers|audit [--ca FILE] [-k] [-J]`).

## The commands that do produce the data

```bash
docker context ls                       # desktop-linux => unix:///Users/$USER/.docker/run/docker.sock
docker inspect $(docker ps -aq) --format '{{.Name}}{{"\t"}}{{json .Mounts}}'
limactl list                            # non-Docker VMs (e.g. a bb-freebsd instance)
docker run --rm --privileged --pid=host -v /:/host alpine \
  nsenter -t 1 -m -- cat /proc/mounts | busybox grep -Ei 'virtiofs|9p|overlay'
docker exec <container> cat /proc/mounts | busybox grep ' /app'
```

## Reading the result

Host binds resolve in two hops. Host `/Users` is virtiofs tag `virtiofs0`, staged in the VM at `/run/host_virtiofs/Users`, re-staged through `fakeowner` at `/host_mnt/Users` (and `/run/host_mark/Users` for container bind mounts). Inside a container the bind therefore reads as `/run/host_mark/Users  /app/data  fakeowner rw,nosuid,nodev,relatime`. Also verify the requested source: a bind of `/var/run/docker.sock` still "succeeds" on macOS even though that path does not exist on the host, because Docker Desktop substitutes its socket-proxy `tmpfs` at the container's `/run/docker.sock`.
