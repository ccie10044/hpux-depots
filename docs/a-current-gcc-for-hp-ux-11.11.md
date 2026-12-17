# A current GCC for HP-UX 11.11

**Author:** Neil Moore
**Version:** v0.1
**Last updated:** 2026-12-16
**Status:** Working draft. The compiler is not built yet. This file is the manuscript, updated as each depot is published.

The last compiler anyone shipped for HP-UX 11i v1 is GCC 4.6.1, built in 2011. That is a C++98 compiler with a partial C++11 library. Current btop is C++23. GCC 15, which can compile it, still lists `hppa*-hp-hpux11*` in its target table. Nobody has published that build. This repository is that build, packaged as an SD-UX depot a C3700 can `swinstall`.

## The machine

`ama-hpux00` is an HP 9000/785 C3700 running HP-UX B.11.11. One PA-RISC 2.0 CPU. 1125 MB of RAM. The final 11i v1 patch bundle is installed: GOLDBASE11i and GOLDAPPS11i B.11.11.0912.483, from the December 2009 Support Plus media. The bundled `/usr/bin/cc` is HP92453-01 A.11.01.21, the compiler HP included so the kernel could be relinked. It is not an ANSI C development compiler.

The second disk is already in use. `c3t5d0` is volume group `vg01`, one VxFS filesystem, mounted at `/build` with about 137 GB free. Sources, the object trees, and the installed prefixes live there. `/usr` has about 700 MB free, which is not enough for a GCC prefix, so `/usr/local` will be a symlink onto `/build` before the 4.6.1 depot is installed.

## Why a GPU does not help

GCC's cc1 and cc1plus are CPU programs. They do not schedule work onto a GPU, and there is no PA-RISC code generator that runs on one. A remote NVIDIA or AMD card, including the RTX 4080 in the build host on the same LAN, has nothing to compile here.

A faster remote CPU could, in principle, run a cross `cc1plus` that emits PA-RISC assembly. The assembler and linker for 32-bit HP-UX are still HP's own (`/usr/ccs/bin/as` and `/usr/ccs/bin/ld`), because 32-bit PA-RISC userland is SOM, not ELF, and current GNU binutils do not produce that format. The compile would still be a CPU cross-build with the HP tools in the loop, not a GPU build. The depot is being built on the machine it runs on, so the recipe is one that another 11.11 box can repeat.

## RAM and swap

A single `cc1plus` process on a GCC 9 or GCC 15 source file can ask for more than a gigabyte. This machine has one gigabyte. Swap is the relief valve until more DIMMs are in.

The arithmetic is exact, which is why the first attempt to add swap failed:

| Tunable | Value | What it means |
|---|---|---|
| `swchunk` | 2048 | One swap chunk is 2 MB |
| `maxswapchunks` (running) | 1536 | 1536 × 2 MB = 3072 MB |
| Primary swap | `/dev/vg00/lvol2` | 3072 MB, set by `lvlnboot` |

The kernel was already at its swap ceiling. `swapon` of any further device returns "maxswapchunks needs to be increased" and adds nothing.

`/dev/vg00/lvswap2` is a 16 GB logical volume carved from free extents on the boot disk (512 extents × 32 MB). It is not on the second disk. `maxswapchunks` in `/stand/system` is now 16384, a 32 GB ceiling. `mk_kernel` built `/stand/build/vmunix_test` on 2026-12-16 at 18:12 and scheduled it to replace `/stand/vmunix` at the next shutdown or startup. The running kernel was not touched. `what` on the new kernel shows the same SCSI driver (`scsi_c720`, PHKL_33371) and the same gelan/btlan/igelan LAN drivers as the kernel that is running.

`/etc/fstab` now contains:

```
/dev/vg00/lvswap2 / swap defaults 0 0
```

That line does nothing until the new kernel is the one that boots. Another 4 GB of RAM is on order. The machine is not being rebooted before those DIMMs are installed. Shut it down with `shutdown -h` so the staged kernel is moved into place on the way down. The next power-on should come up with about 5 GB of RAM, the existing 3 GB of primary swap, and the 16 GB volume.

If that boot does not come up, the ISL prompt can load the previous kernel:

```
hpux /stand/vmunix.prev
```

After this handoff, `vmunix.prev` is the kernel that was running on 2026-12-16 after the December 2009 patch install. The kernel from before that patch install is saved separately as `/stand/vmunix.pre-sp2009`. There is no management processor on a C-class. Recovery is the serial console or the graphics head.

## The compiler chain

GCC 15's own install notes require a C++14 host compiler, and name GCC 5.4 or newer. Versions before 10.5 can be built by a C++98 compiler. GCC 9.5 is the intermediate: 4.6.1 can build it, and 9.5 can build 15.

| Step | Compiler | Host that builds it | Published depot |
|---|---|---|---|
| 0 | HP ANSI C B.11.11.14, from the software depot | already a depot | no (HP proprietary) |
| 1 | GCC 4.6.1, Porting Centre depot | already built | no (not our build) |
| 2 | GCC 9.5.0, C and C++ | 4.6.1 | yes |
| 3 | GCC 15.x, C and C++ | 9.5.0 | yes |

GNU make is required. HP `make` is not. A PA-RISC `gmake` binary is already in hand from the same tool set as the 4.6.1 depot. The 9.5 build waits until the extra RAM is installed. One CPU means `make -j1`. Each built compiler is packaged with `swpackage` and attached to a GitHub release on `ccie10044/hpux-depots`. The recipes stay in `recipes/`. The `.depot` files do not go in git.

## Not done yet

- GNU make 4.4.1 is built, packaged, and installed at `/opt/gmake/bin/make`. Release `gmake-4.4.1`. HP C needed two source fixes: a forward-declared enum parameter, and a `strtoll` that 11.11 libc does not have.
- HP C B.11.11.14 and both gcc 4.6.1 compilers are installed. `/usr/local` points at `/build/local`.
- The 16 GB swap is active. `swapinfo` still reports 1125 MB of RAM. GCC 9.5 waits for the rest of the DIMMs.
- The second C3700 is the install test for these depots. It is not here yet.
