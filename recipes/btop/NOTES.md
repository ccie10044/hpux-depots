# btop 1.4.8 on HP-UX 11.11

Upstream btop supports Linux, macOS, FreeBSD, NetBSD and OpenBSD. It has no HP-UX collector, and its Makefile stops with `Unsupported platform` on `uname -s` = `HP-UX`. This recipe adds the collector and compiles the sources directly.

## What the recipe needs

- **GCC 15** from this repo, with the atomic functions in libgcc (`recipes/gcc15/resume.sh`). `build.sh` takes `/opt/gcc15` when its `libgcc.a` defines `__sync_fetch_and_add_4`, else the staged compiler in `/build/pkg/gcc15-15.3.0`, else it refuses.
- **tmux** from this repo, for the smoke test only: btop runs in a detached pane, the screen is captured to `/build/log/btop-screen.txt`, and `q` has to end it with status 0, an empty stderr and a written `btop.conf`.
- Source `src/btop-1.4.8.tar.gz`.

## The port (`hpux/`)

| File | What it is |
|---|---|
| `btop_collect.cpp` | The HP-UX collector: `pstat_*`, `/etc/mnttab` + `statvfs`, `libnm` for interfaces |
| `hpux_compat.hpp` | Included in front of every source file. Supplies what 11.11 lacks: `setenv`, `seteuid`, `pselect`, `quick_exit`, `pthread_timedjoin_np`, `setlinebuf`, `O_CLOEXEC`, `HOST_NAME_MAX`, `CLOCK_MONOTONIC`, `std::round` |
| `compat/ifaddrs.h`, `compat/sys/select.h` | Headers 11.11 does not have |
| `btop-main.awk` | Two additions to `src/btop.cpp`: look for themes in `/opt/btop/share/btop/themes`, and try the locales `C.utf8` and `univ.utf8` when the environment names none |

## Where the numbers come from

| Box | Source |
|---|---|
| CPU | `pstat_getprocessor()`. Nine states: user, nice, system (SYS + SSYS), idle (IDLE + BLOCK + SWAIT), iowait (WAIT), irq (INTR) |
| CPU name | `confstr(_CS_MACHINE_MODEL)` gives `9000/785/C3700`; HP's table `/usr/sam/lib/mo/sched.models` maps `C3700` to `PA8700`. The title is `PA8700 C3700`, or the model string when the table has no entry |
| CPU speed | `psp_iticksperclktick` × `sysconf(_SC_CLK_TCK)` |
| Memory | `pstat_getstatic()`, `pstat_getdynamic()`. Used = total − free. 11.11 does not report the buffer cache size, so "cached" is 0 |
| Swap | `pstat_getswap()` |
| Disks | `/etc/mnttab` and `statvfs()`. I/O per logical volume from `pstat_getlv()`, which counts in KB |
| Network | MIB-II interface table through `libnm` (`get_physical_stat()`). The byte counters are 32-bit; the collector extends them to 64 |
| Processes | `pstat_getproc()`, and `pstat(PSTAT_GETCOMMANDLINE)` for the full command line |

## Build facts

- Flags: `-std=c++23 -O2 -pthread -DFMT_HEADER_ONLY -D_FILE_OFFSET_BITS=64 -D_PSTAT64`. `_PSTAT64` is needed for a 32-bit program to read a 64-bit kernel's tables.
- Linked with `-static-libstdc++ -static-libgcc -Wl,+b,/usr/lib -lnm`. The program loads only `/usr/lib` libraries, so the depot needs no other depot.
- `cc1plus` peaks at about 420 MB resident on `btop_draw.cpp` (sampled with `pstat_getproc()`). Nearly all of it is `mmap`; its data segment stays under 40 MB, so the 256 MB `maxdsiz` is not in the way. `ps -o vsz` adds up text, data and stack only and shows about 72 MB for the same process.
- The twelve files take about 23 minutes on the one 750 MHz CPU. One compile at a time.
- A new thread gets a 64 KB stack on 11.11. The collector calls `pthread_default_stacksize_np(8 MB)` before btop starts its worker.

## Not done

- No battery, GPU or temperature sensors.
- Process memory is the resident set (`pst_rssize`) only.
- `psl_rcount`/`psl_wcount` cover LVM logical volumes only. A filesystem on a whole disk shows no I/O.
