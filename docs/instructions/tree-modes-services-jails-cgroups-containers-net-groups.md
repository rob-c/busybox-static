---
title: "tree modes: services, jails, cgroups, containers, volumes, net, groups, caps"
kind: "instruction"
summary: "Eight tree modes with a classified container view (rootfs/overlay host paths, volumes as host→container pairs, device and system mounts), --caps and per-process group sets."
tags: [tree, services, jail, cgroup, container, volumes, net, groups]
created: "2026-12-18T22:23:11.719Z"
updated: "2026-12-19T01:18:41.666Z"
---
`tree` carries eight non-filesystem modes now, and the container one is classified rather than flat: rootfs (with an overlay's real host paths), volumes as `host -> container` pairs, device mounts, and system mounts. `--caps` decodes Linux capabilities into a permission tree and refuses on FreeBSD/Darwin, where privilege lives in jails and Seatbelt instead.

```text
tree --svc        process tree: pid comm [uid=N gid=N]        (proc/libproc/kinfo_proc)
tree --jail       boundaries: namespaces · jails · Seatbelt · chroot
tree --cgroup     cgroup v2 + limits · launchd domains · jails
tree --container  rootfs[overlay upperdir/workdir/lowerdir] · volumes · device · system
tree --net        interfaces by class with addresses (bridge members on Linux)
tree --groups     /etc/group members + each process's supplementary group set
tree --caps       CAP_* per process (Linux); refuses loudly elsewhere
tree --dev --mounts --scan --ports --trace     (the other author's modes, same applet)
```

## The container view is the point

Measured in a Docker container started with `--pid=host -v /tmp/voltest:/data`:

```
containers  [6 isolated processes]
└── 40193 artex-runner  [uid=0 gid=0]
    ├── rootfs  [overlay rw,relatime]
    │   ├── /var/lib/desktop-containerd/…/11693/fs   [upperdir (writable layer, on the host)]
    │   ├── /var/lib/desktop-containerd/…/11693/work [workdir (host)]
    │   └── /var/lib/desktop-containerd/…/11690/fs   [lowerdir (image layers, host)]
    ├── volumes  [2]
    │   └── /run/host_mark/private -> /data  [fakeowner rw …]
    ├── device mounts  [3]
    └── system mounts  [19]
```

Classification comes from `/proc/<pid>/mountinfo`: the mount at `/` is the rootfs; `fstype` in the virtual set (proc, tmpfs, devpts, cgroup2, sysfs, …) is a system mount; a source starting `/dev/` is a device mount; anything else with an absolute source is a bind and is shown as a host→container pair, with `(source not visible from here)` when the host path is not reachable from the inspecting process.

## Notes for whoever touches this next

- **Two authors added modes to `bb_tree.h` at the same time.** New modes must be **appended**, never renumbered: `TREE_MODE_CAPS` was appended after `TREE_MODE_TRACE` because `tree.c`, `tree_scan.c`, `tree_hw.c` and `tree_trace.c` all switch on those constants.
- `--caps` refuses by design on Darwin and FreeBSD (`rc=1`, message naming `--jail`); a mode that cannot work must not print an empty tree.
- `tests/tree-modes.sh` (39 assertions on Darwin, 40 in Alpine where caps exists) covers: the directory tree still behaves with no dangling bar, every mode exits 0 or refuses loudly, every mode is JSON-valid, `-L` bounds depth, no mode hangs, volumes appear as `-> /` pairs, and the overlay host paths are shown.
