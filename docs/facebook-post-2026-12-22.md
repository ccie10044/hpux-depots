# Facebook post draft: 2026-12-22

Draft. Not posted anywhere. Picture to attach: `docs/btop-on-hpux-11.11.png`.

---

**Teaching a 2001-era HP workstation some 2026 tricks**

There is an HP C3700 in my rack: one 750 MHz PA-RISC processor, 8 GB of RAM, HP-UX 11.11. The last public open-source builds for this OS stop around OpenSSH 7 and OpenSSL 1.0.2, so I have been building current software for it and packaging each program as a native HP-UX depot.

Last night's batch, with an AI coding assistant (Claude) driving the box over ssh:

- gzip 1.15. The system copy is 1.3.5.
- GNU tar 1.35 and GNU patch 2.8.1. HP's own patch dates from 2003 and cannot read a unified diff.
- bzip2 1.0.8, less 710 and rsync 3.5.2. The box had none of them.
- btop 1.4.8, a C++23 system monitor with no upstream HP-UX port.

One rule for the night: leave the vendor's system alone. Every package installs under /opt, nothing in /usr/bin or /usr/lib is replaced, and a tool that shares a name with an HP one gets a g in front (gtar, gpatch). Builds run one at a time inside tmux, because there is exactly one CPU.

**The patch that patched nothing.** GNU patch compiled cleanly and printed its version. Then it applied a diff and changed nothing. No error, exit code 0. HP's stdio.h only declares the 64-bit file-position functions when you ask for them, so the program was calling a 32-bit function through a 64-bit prototype and getting garbage for every file offset. One compiler flag fixed it. It was caught because the build script uses each program for real before it is allowed into a package.

**A typo in GCC that nobody had tripped over.** btop needs C++23, which means GCC 15, which I already had running on this machine. A threaded C++ program would not link. On PA-RISC every atomic operation is a function call, and the 32-bit HP-UX build of GCC was not compiling those functions. Switching them on exposed a missing brace in a line of assembly in GCC 14 and 15. The fix was already in GCC's development branch. Five lines.

**btop meets pstat().** On Linux, btop reads /proc. HP-UX 11.11 has pstat() instead, so the port is a new 1,200-line collector: CPU states from pstat_getprocessor, memory and swap from pstat_getdynamic and pstat_getswap, disk I/O per LVM volume from pstat_getlv, network counters from the system's MIB library, and processes from pstat_getproc. The interface byte counters are 32 bits wide, a new thread gets a 64 KB stack, and a stock login has no UTF-8 locale. The C++ runtime is linked into the program, so the package needs nothing but the base OS.

Twelve source files at about two minutes each, a two-second link, and btop was drawing its boxes in a tmux pane on HP-UX 11.11: 8.00 GiB of memory, 19 GiB of swap, traffic on lan0, 114 processes, and a CPU graph for one PA-8700 at 750 MHz. The figures line up with what swapinfo, bdf and uptime report.

Its first catch was the compiler that built it. ps put GCC at about 70 MB on the largest source file. pstat, which btop reads, put it at over 400 MB: GCC keeps most of its memory in mmap'd pages, and ps on this OS counts only text, data and stack. The screenshot is btop watching GCC compile btop.

Looking back at the older packages turned up one that only worked on the machine that built it: curl was loading its own library out of the build directory. That one is fixed too.

The box never rebooted. Nothing was installed until every package had passed its tests from a staging directory. The next morning they went in as .depot files, one at a time, in about five minutes.

Recipes, patches and notes: https://github.com/ccie10044/hpux-depots
