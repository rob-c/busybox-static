---
title: "prof: one interface over kernel CPU and GPU counters"
kind: "instruction"
summary: "`prof`/`profile` renders kernel CPU/GPU counters as a process table, per-core heat map (text/ANSI/JSON/SVG) and, where the platform allows, PC samples; run `tests/prof.sh` (40 checks) after touching it."
tags: [prof, profiler, heatmap, gpu, mach, procfs, iokit]
created: "2026-12-18T11:37:07.958Z"
updated: "2026-12-18T11:37:07.958Z"
---
`prof` (alias `profile`) turns the kernel's own CPU and GPU counters into a process table, a heat map, and — where the platform permits it — sampled program counters, with one command line on every target. Nothing is estimated: every number is a difference of two cumulative counters the kernel keeps for us.

```mermaid
flowchart LR
  A["prof top|heat|gpu|stat|flame"] --> B["prof_applet.c\nCLI + samplers + renderers"]
  B -->|bb_prof_platform_ops()| C{"platform backend"}
  C --> D["prof_darwin.c\nhost_processor_info, proc_taskinfo,\nproc_pid_rusage, task_for_pid,\nIOKit IOAccelerator"]
  C --> E["prof_linux.c\n/proc/stat, /proc/PID/stat,\n/proc/PID/task, DRM sysfs"]
  C --> F["prof_bsd.c\nkern.cp_time, KERN_PROC"]
  C --> G["prof_win32.c\nGetSystemTimes, PDH GPU Engine"]
  B --> H["render: text table, ANSI 24-bit heat,\nJSON schema 1, SVG heat, SVG flame"]
```

## Commands

```sh
prof top  [-n N] [-i MS] [-s SECS] [-F json]        # process table, CPU% from kernel counters
prof heat [-i MS] [-s SECS] [-c CPU] [-F ansi|json|svg|text] [{-p PID | -- CMD...}]
prof gpu  [-s SECS] [-F json]                      # GPU busy% + memory
prof stat {-p PID | -- CMD}  [-F json]              # one process: rusage, threads, PCs
prof flame [-s SECS] [-F collapsed|json|svg] {-- CMD | -p PID}
```

`heat` with no target maps the machine per core; `heat -- CMD` launches the guest (own process group), maps its rows while it runs, then kills it. `-c N` keeps one core's row.

## Which kernel interface each target uses

| | CPU ticks | per-process | per-thread / PC | GPU |
|---|---|---|---|---|
| macOS | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | `proc_taskinfo` (mach ticks → ns via the timebase) and `proc_pid_rusage(RUSAGE_INFO_V4)` | `task_for_pid` + `thread_get_state` — **root or the debugger entitlement** | IOKit `IOAccelerator` `PerformanceStatistics` (dlopened) |
| Linux | `/proc/stat` | `/proc/PID/stat` | `/proc/PID/task/TID/stat`; PC sampling via `perf_event_open` (`perf_event_paranoid<=1`) | `/sys/class/drm/cardN/device/gpu_busy_percent` |
| FreeBSD | `kern.cp_time` | `sysctl KERN_PROC_PID` (kinfo_proc) | `hwpmc(4)` — root, kernel module | — |
| Windows | `GetSystemTimes` | `GetProcessTimes` | ETW / DbgHelp — not in this build | PDH `\GPU Engine(*)\Utilization Percentage` |

When a platform cannot sample PCs the command says so and names the fix (`sudo`, `perf_event_paranoid=1`, `kldload hwpmc`); it never reports an idle target as if it had sampled.

## Two unit traps, both measured

- `proc_taskinfo.pti_total_user/system` are in **mach absolute units**, not nanoseconds (41.7× off on Apple Silicon). Used raw, a busy loop read 2.4% instead of 100%. Scale with `mach_timebase_info`.
- `getopt32long()` stores every option argument as a **string**; reading it into an `unsigned` gives the pointer's low half — `-s 1` became `1866789405`, and `nanosleep(2^31 ms)` looks exactly like a hang. Convert with `strtoul`.

```sh
prof top -n 3 -i 300                                    # who is burning CPU now
prof heat -s 5 -i 100 -F ansi | head                    # 24-bit per-core heat strip
prof heat -s 5 -i 100 -F svg -o heat.svg                # same, as a picture
prof heat -s 3 -- ./server                              # profile a guest it launches
prof gpu -s 2 -F json                                   # GPU busy% + memory over time
```

`tests/prof.sh` runs 40 checks in ~16 s and is the regression gate.
