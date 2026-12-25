# Facebook post draft: 2026-12-22

Draft. Not posted anywhere. Picture to attach: `docs/btop-on-hpux-11.11.png`.

---

**Teaching a 2001-era HP workstation some 2026 tricks**

There is an HP C3700 in my rack: one 750 MHz PA-RISC processor, 8 GB of RAM, HP-UX 11.11. The last public open-source builds for this OS stop around OpenSSH 7 and OpenSSL 1.0.2, so I have been building current software for it and packaging each program as a native HP-UX depot.

Last night's batch, with an AI coding assistant (Claude) driving the box over ssh:

- gzip 1.15. The system copy is 1.3.5.
- GNU tar 1.35 and GNU patch 2.8.1. HP's own patch, last patched in 2007, cannot read a unified diff.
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

**The morning after.** Before the release notes went out, every sentence in them was run against the installed programs. Three of the seven new packages failed. GNU patch crashed on any patch that landed a few lines from where it was written. `gzip -l` printed "jd jd" where two file sizes belong. GNU tar rejected any rename pattern with a group in it.

Two causes, both older than the software. The C library on this OS does not know C99, so its printf has no %zu or %jd: it prints the letters and loses its place in the arguments. And the 2011 compiler I had been using miscompiles a piece of GNU's pattern-matching code at normal optimization. The fix for the first is a 255-line file that rewrites the formats before the old library sees them. The fix for the second is GCC 9.5, which this machine had compiled for itself two days earlier.

The newer compiler then made a third problem. It works out what a printf call returns while compiling, so the build system's test of the old library passed without asking the library. `tar --help` stopped with an error 301 lines into its own help text.

All three were rebuilt and now run their own test suites on the box. GNU tar passes all 206 tests it runs here. GNU patch passes 47 of 49, and its authors expect the other two to fail. gzip passes 29 of 31, and the two failures are HP's od and dd, not gzip. A build stops if any object file still calls the old printf by name. "It prints its version" is not a test.

**The afternoon.** With that compiler and that file, five more GNU tools went through: grep, sed, awk, diff and find. Each one runs its own test suite on the box, and each failure has a written reason. Most of the reasons are HP-UX: no /dev/fd, a 32-bit clock, a C library that accepts "file/" as a name for a plain file.

**A crash in a shell I published last week.** Then the older packages took their own tests. bash's suite ended three times with a memory fault, and one line is enough to get it: a=$'\u00e9', an é written as a Unicode escape. Before each such escape bash asks the C library to reset its character converter. The standard says a program may ask. This library crashes. rsync asks the same thing when it converts file names, and it crashed the same way. The fix is a 34-line file that passes the request on in a form the library survives. Both packages are rebuilt, and the commands that crashed now work.

**Control-C.** zsh's own tests hung on one Japanese letter. A new pseudo-terminal on this OS starts with the settings of early Unix: seven-bit input, # to erase a character, @ to erase the line. The letter arrived as three other characters. Following that into tmux showed that control-C had never worked in a tmux pane on this box. The program in a pane had no controlling terminal, because this OS lacks the call tmux uses to give it one. A test loop left in a pane the night before was still running 22 hours after its session was ended. tmux is rebuilt with a fix, and zsh is rebuilt from the current release, three newer than the one I had published.

**A lab model reads the logs.** grep's test log on this box is 435,175 characters, and an AI assistant pays for every character it reads. So the box got a small client, one perl script, that hands a log to a model running in my lab and brings back at most fifteen lines. In its first hour it was wrong twice. Once the model quoted an error line that was not in the log. Once the digest said "Nothing failed" because the model had answered with nothing. Now every quoted line is looked up in the log before it is printed, and an empty answer stops the run. Each of 22 deliberately broken copies of the script fails the test written for it.

**The cipher library.** Last, OpenSSL ran its own tests on this box for the first time: 4,495 of them, in two hours and forty-eight minutes. Fourteen test scripts failed, and each failure has a written cause. One was mine to fix. The 2011 compiler turns a sixteen-byte copy into two word loads, and this processor refuses to load a word from an odd address. A second is in OpenSSL's hand-written assembler for this processor, which crashes when it encrypts a constant. A third is the OS. It has no random-number device, so a small daemon collects randomness and counts every bit it hands out. One test started a key generation more than twice a second for eight minutes and emptied it, and the box refused two logins while that lasted. OpenSSL was rebuilt with both fixes that evening, and the tests that had crashed pass.

None of the rebuilt packages is installed yet. They wait in a staging directory, as depot files, until I have read the results.

Recipes, patches and notes: https://github.com/ccie10044/hpux-depots
