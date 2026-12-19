# bb_prof

## What it does

`src/include/bb_prof.h` is the profiling interface behind `prof`: one ops table
(`cpu_ticks`, `proc_cpu`, `proc_list`, `threads`, `gpu`, `pc_label`, `stacks`,
`stack_hint`) that four backends implement, so the applet contains no platform
`#ifdef` and every counter is expressed in cumulative nanoseconds.

## How it does it

| target | CPU ticks | per-process | per-thread / PC | GPU |
|---|---|---|---|---|
| macOS | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | `proc_taskinfo`, `proc_pid_rusage` | `task_for_pid` + `thread_get_state` | IOKit `IOAccelerator` `PerformanceStatistics` |
| Linux | `/proc/stat` | `/proc/PID/stat` | `/proc/PID/task/TID/stat`, `perf_event_open` | `/sys/class/drm/cardN/device/gpu_busy_percent` |
| FreeBSD | `kern.cp_time` | `sysctl KERN_PROC_PID` | `hwpmc(4)` | — |
| Windows | `GetSystemTimes` | `GetProcessTimes` | ETW/DbgHelp (not in this build) | PDH `\GPU Engine(*)\Utilization Percentage` |

The applet differences two samples and divides by the measured window. Two unit
traps are documented because they cost real time: `proc_taskinfo` counters are in
mach absolute units, not nanoseconds (41.7× off on Apple Silicon, so a busy loop
read 2.4%), and `getopt32long` hands back strings, so `-s 1` read as an integer
is a pointer half.

## Why that's useful

Counters the kernel already keeps need no privilege, no debugger and no
instrumented build, which is why the heat maps work on a production box. Where
the kernel does refuse samples — `task_for_pid` without root, `perf_event_paranoid`
above 1 — the backend sets `stacks = 0` and a hint that names the fix, because a
sampler that reports zero samples as "idle" is worse than one that refuses.
