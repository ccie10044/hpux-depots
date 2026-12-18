# btop 1.4.8 on HP-UX 11.11

Upstream btop supports Linux, macOS, FreeBSD, NetBSD, OpenBSD only.
`uname -s` on this host is `HP-UX`; the Makefile errors with
`Unsupported platform` and there is no `src/hpux/`.

## Gates (all required before a depot)

1. **RAM** — do not start the compile while `swapinfo` memory is 1125 MB.
2. **Compiler** — C++23 (`-std=c++23`). Needs GCC 15 (after GCC 9.5).
   gcc 4.6.1 cannot build this.
3. **Platform port** — add `src/hpux/btop_collect.cpp` (and wire
   `PLATFORM_DIR := hpux` in the Makefile). Closest models are NetBSD /
   FreeBSD collectors (~1.3–1.4k lines). HP-UX uses `pstat_*`,
   `getmntent` / `mntctl`, and no `kvm` the same way.

## Staged

- Source: `src/btop-1.4.8.tar.gz` (sha256 `67e07c21…`)
- Recipe: `build.sh` refuses to compile until the gates above pass
- Prefix target: `/opt/btop`

## Out of scope for the current RAM pass

Do not extract or compile on ama-hpux00 until GCC 15 is installed and
memory is above the 1125 MB stop. Source and recipe stay on NFS/git only.
