# The next hundred

A hundred more packages for HP-UX 11.11, numbered from 1000 to 1099 on
2026-12-27. The number stays with the package: it is in the first column of its
row in [docs/LOOP.md](LOOP.md) and at the head of its recipe. The order is
roughly the order of building: small tools first, then what other packages need,
then the large ones and the servers. A version is the one that was current when
the list was made; a newer one that comes out in between is built instead.

The servers in the list (lighttpd, haproxy, dropbear, redis and others) are
packages only: no depot starts one or puts it in the start-up files.

State: **listed**, **built** (the depot passed its tests), **released** (it can
be downloaded from the releases page), or **left out** with the reason.

| No. | Package | Version | What it is | State |
|---|---|---|---|---|
| 1000 | pwgen | 2.08 | Password generator | released |
| 1001 | par | 1.53.0 | Paragraph reflow for email | released |
| 1002 | figlet | 2.2.5 | Banner-like program prints strings as ASCII art | released |
| 1003 | pigz | 2.8 | Parallel gzip | released |
| 1004 | wdiff | 1.2.3 | Display word differences between text files | released |
| 1005 | detox | 3.0.1 | Utility to replace problematic characters in filenames | released |
| 1006 | fdupes | 2.5.2 | Identify or delete duplicate files | released |
| 1007 | duff | 0.5.2 | Quickly find duplicates in a set of files from the command-line | released |
| 1008 | dtach | 0.9 | Emulates the detach feature of screen | released |
| 1009 | abduco | 0.6 | Provides session management: i.e. separate programs from terminals | released |
| 1010 | lrzsz | 0.13.1 | Tools for zmodem/xmodem/ymodem file transfer | released |
| 1011 | minicom | 2.11.1 | Menu-driven communications program | released |
| 1012 | cksfv | 1.3.15 | File verification utility | released |
| 1013 | rhash | 1.4.7 | Utility for computing and verifying hash sums of files | released |
| 1014 | ncompress | 5.0 | Fast, simple LZW file compressor | released |
| 1015 | rzip | 2.1 | File compression tool (like gzip or bzip2) | released |
| 1016 | lzo | 2.10 | Real-time data compression library | released |
| 1017 | lzop | 1.04 | File compressor | released |
| 1018 | brotli | 1.2.1 | Generic-purpose lossless compression algorithm by Google | released |
| 1019 | zopfli | 1.0.3 | New zlib (gzip, deflate) compatible compressor | released |
| 1020 | libdeflate | 1.27 | Heavily optimized DEFLATE/zlib/gzip compression and decompression | released |
| 1021 | bzip3 | 1.5.5 | Better and stronger spiritual successor to BZip2 | released |
| 1022 | pbzip2 | 1.1.13 | Parallel bzip2 | released |
| 1023 | ed | 1.22.6 | Classic UNIX line editor | released |
| 1024 | vttest | 20251205 | Test compatibility of VT100-compatible terminals | released |
| 1025 | mawk | 1.3.4-20260302 | Interpreter for the AWK Programming Language | released |
| 1026 | nawk | 20261106 | Text processing scripting language | released |
| 1027 | unrtf | 0.21.14 | RTF to other formats converter | released |
| 1028 | html2text | 2.5.0 | Advanced HTML-to-text converter | released |
| 1029 | cmark | 0.31.2 | Strongly specified, highly compatible implementation of Markdown | released |
| 1030 | discount | 3.0.2.0 | C implementation of Markdown | released |
| 1031 | lowdown | 3.2.1 | Simple markdown translator | released |
| 1032 | bbe | 0.2.2 | Sed-like editor for binary files | released |
| 1033 | nkf | 2.1.5 | Network Kanji code conversion Filter (NKF) | released |
| 1034 | uchardet | 0.0.8 | Encoding detector library | released |
| 1035 | enca | 1.22 | Charset analyzer and converter | released |
| 1036 | recode | 3.7.17 | Convert character set (charsets) | released |
| 1037 | ispell | 3.4.06 | International Ispell | released |
| 1038 | aspell | 0.60.8.3 | Spell checker with better logic than ispell | released |
| 1039 | hunspell | 1.7.6 | Spell checker and morphological analyzer | released |
| 1040 | bvi | 1.5.0 | Vi-like binary file (hex) editor | released |
| 1041 | vbindiff | 3.0_beta5 | Visual Binary Diff | released |
| 1042 | vile | 9.8zb | Vi Like Emacs Editor | released |
| 1043 | help2man | 1.49.3 | Automatically generate simple man pages | released |
| 1044 | moreutils | 0.70 | Collection of tools that nobody wrote when UNIX was young | released |
| 1045 | re2c | 4.6 | Generate C-based recognizers from regular expressions | released |
| 1046 | ragel | 6.11 | State machine compiler | released |
| 1047 | nasm | 3.02 | Netwide Assembler (NASM) is an 80x86 assembler | released |
| 1048 | yasm | 1.3.0 | Modular BSD reimplementation of NASM | released |
| 1049 | bmake | 20261221 | Portable version of NetBSD make(1) | released |
| 1050 | remake | 4.3-1.6 | GNU Make with improved error handling, tracing, and a debugger | released |
| 1051 | samurai | 1.3 | Ninja-compatible build tool written in C | released |
| 1052 | cflow | 1.8 | Generate call graphs from C code | released |
| 1053 | cdecl | 18.7.2 | Turn English phrases to C or C++ declarations | released |
| 1054 | astyle | 3.6.30 | Source code beautifier for C, C++, C#, and Java | released |
| 1055 | uncrustify | 0.84.0 | Source code beautifier | released |
| 1056 | cppcheck | 2.23.0 | Static analysis of C and C++ code | released |
| 1057 | splint | 3.1.2 | Secure Programming Lint | released |
| 1058 | global | 7.0 | Source code tag system | released |
| 1059 | pmccabe | 2.9 | Calculate McCabe-style cyclomatic complexity for C/C++ code | released |
| 1060 | rcs | 5.10.1 | GNU revision control system | released |
| 1061 | cvs | 1.12.13 | Version control system | released |
| 1062 | quilt | 0.69 | Work with series of patches | released |
| 1063 | gettext | 1.0 | GNU internationalization (i18n) and localization (l10n) library | released |
| 1064 | peg | 0.1.19 | Program to perform pattern matching on text | released |
| 1065 | tcl | 9.1.0 | Tool Command Language | released |
| 1066 | quickjs | 2026-06-04 | Small and embeddable JavaScript engine | released |
| 1067 | duktape | 2.7.0 | Embeddable Javascript engine with compact footprint | released |
| 1068 | mujs | 1.3.11 | Embeddable Javascript interpreter | released |
| 1069 | jimtcl | 0.84 | Small footprint implementation of Tcl | released |
| 1070 | newlisp | 10.7.5 | Lisp-like, general-purpose scripting language | released |
| 1071 | gforth | 0.7.3 | Implementation of the ANS Forth language | released |
| 1072 | yash | 2.62 | Yet another shell: a POSIX-compliant command-line shell | released |
| 1073 | ksh93 | 1.0.10 | KornShell, ksh93 | released |
| 1074 | netcat | 0.7.1 | Utility for managing network connections | released |
| 1075 | ncftp | 3.3.0 | FTP client with an advanced user interface | released |
| 1076 | axel | 2.17.14 | Light UNIX download accelerator | released |
| 1077 | dnstracer | 1.9 | Trace a chain of DNS servers to the source | released |
| 1078 | links | 2.30 | Lynx-like WWW browser that supports tables, menus, etc | released |
| 1079 | tinyproxy | 1.11.3 | HTTP/HTTPS proxy for POSIX systems | released |
| 1080 | lighttpd | 1.4.85 | Small memory footprint, flexible web-server | released |
| 1081 | haproxy | 3.5.2 | Reliable, high performance TCP/HTTP load balancer | released |
| 1082 | dropbear | 2026.95 | Small SSH server/client for POSIX-based system | released |
| 1083 | iperf2 | 2.2.2 | Tool to measure maximum TCP and UDP bandwidth | released |
| 1084 | nuttcp | 8.2.2 | Network performance measurement tool | released |
| 1085 | siege | 4.2.2 | HTTP regression testing and benchmarking utility | released |
| 1086 | memcached | 1.6.47 | High performance, distributed memory object caching system | released |
| 1087 | redis | 8.12.2 | Persistent key-value database, with built-in net interface | released |
| 1088 | unbound | 1.26.3 | Validating, recursive, caching DNS resolver | released |
| 1089 | nsd | 4.15.4 | Name server daemon | released |
| 1090 | s-nail | 14.9.25 | Fork of Heirloom mailx | released |
| 1091 | fetchmail | 6.6.10 | Client for fetching mail from POP, IMAP, ETRN or ODMR-capable servers | released |
| 1092 | ddrescue | 1.30 | GNU data recovery tool | released |
| 1093 | mtools | 4.0.50 | Tools for manipulating MSDOS files | released |
| 1094 | stress | 1.0.7 | Tool to impose load on and stress test a computer system | released |
| 1095 | gdbm | 1.26 | GNU database manager | released |
| 1096 | calc | 2.17.0.2 | Arbitrary precision calculator | released |
| 1097 | remind | 06.03.09 | Sophisticated calendar and alarm | released |
| 1098 | calcurse | 4.9.1 | Text-based personal organizer | released |
| 1099 | vifm | 0.14.5 | Ncurses-based file manager with vi-like keybindings | released |
