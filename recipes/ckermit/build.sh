#!/bin/sh
# Build C-Kermit 10.0.416 Beta.12 (22 March 2025) for HP-UX 11.11. HP-UX
# ships /usr/bin/kermit, C-Kermit 7.0.197 of 8 Feb 2000, setuid bin and
# setgid daemon. This depot puts a current one beside it and does not touch
# HP's: the program is /opt/ckermit/bin/kermit, and the depot links it as
# /usr/local/bin/ckermit and its manual as ckermit(1).
#
# Written on the workstation from the archive and from the traps in README.
# The first run on the host (2026-12-25) stopped at a check of this recipe
# that looked for a manual heading in column one, and the second at a file
# name limit of 14 characters (CKMAXNAM below). The third built the depot.
#
# Source:
#   https://www.kermitproject.org/ftp/kermit/test/tar/cku416-beta12.tar.gz
#     sha256 1e38f6f813a8d97ec46bc1002c1bc389a3a3412b1188ace5027143d5c561c5ab
#   kermitproject.org publishes no checksum and no signature for it. What
#   was checked: two downloads over https gave the same bytes, and the
#   size (2353340) and SHA512 equal those in pkgsrc's comms/kermit
#   distinfo, which is another party's record of the same file, not the
#   project's. The recipe compares cksum, size and sha256.
#   The archive has no top directory; it is unpacked into one made here.
#
# Which release: the project's page calls 9.0.302 of 20 August 2011 "the
# current C-Kermit release" and 10.0 Beta.12 the "next release", and says
# of 9.0.302 that "much work has been done on C-Kermit since then". Its
# table of 10.0 builds lists HP-UX B.11.11 (make hpux1100, HP cc). This
# recipe takes the beta; the program says "THIS IS A TEST VERSION" in its
# VERSION text. That choice is the owner's to confirm.
#
# How it is built. The makefile is hand-written, one target for each
# system. Its target for this host with gcc, hpux1100gcc, cannot be used as
# it is: it sets CC=gcc and CC2=gcc itself (the first gcc on PATH here is
# 4.6.1), links with -s (the depot gates read the symbols), names the
# screen library as -lHcurses, and asks uname which flags to take. All it
# does in the end is call the generic target "xermit" with a list of
# flags, so the recipe calls xermit with that list for 11.1x, changed in
# four places:
#   - no -DCK_DSYSINI: with it, a user without ~/.kermrc gets the
#     system-wide /usr/share/lib/kermit/ckermit.ini, which belongs to HP's
#     kermit 7.0. This depot installs no init file anywhere.
#   - -DNOCKGETFQHOST: without it every start of kermit looks up the
#     host's own name (gethostbyname, then gethostbyaddr), which on this
#     host can become a DNS query, and there is no switch for it at run
#     time. \v(host) is then the node name as uname gives it.
#   - -DCKMAXNAM=255: ckcdeb.h takes the longest file name from
#     FILENAME_MAX when nothing else has set it, and HP's <stdio.h> has
#     "#define FILENAME_MAX 14". Built so, kermit cuts every part of a path
#     at 14 characters before it looks for the file: SEND, DIRECTORY,
#     FOPEN /READ and \ffiles() find nothing under a directory with a
#     longer name, and SHOW FILE says "Longest filename: 14". The second
#     run of this recipe stopped there, because its scratch directory,
#     ckermit-check.<pid>, has 19 characters. 255 is _MAXNAMLEN of
#     <sys/dirent.h>.
#   - -DNO_PTY_XOPEN_SOURCE: the makefile gives it to the HP cc targets
#     (hpux1100), the ones the project lists as built on B.11.11.
#   - LNKFLAGS empty, and /usr/lib/libHcurses.a by its file name.
#   No OpenSSL, Kerberos, SRP or zlib: none of their macros is given, and
#   the load list is checked. C-Kermit has no IPv6 code to switch off.
#
# The screen library is HP's /usr/lib/libHcurses.a with -D__HP_CURSES, the
# makefile's own choice for 10.10 to 11.11. Only the full-screen file
# transfer display uses it. Its tgetent() answers 1 for a terminal it knows
# and 0 for one it does not (README: libtermcap.a is the same file), and
# that is what ckuusx.c tests ("x < 1"); -lcurses, the shared libxcurses,
# answers 0 and -1, and every terminal would be taken for an unknown one.
# The smoke test proves both answers in a pane.
#
# Ptys: on HP-UX ckupty.c uses the pty trap ioctls of <sys/ptyio.h>
# (TIOCTRAP, TIOCREQCHECK, struct request_info). Whether this host's header
# has them is not known, so ckupty.c is compiled first. If the compiler
# misses one of those names, the build goes on with -DNOPTY and says so in
# the log and in the README it stages: kermit then has no PTY command, no
# SET HOST /PTY and no SSH command (that one starts the system's ssh on a
# pty). Any other failure of that file stops the build.
#
# printf: the sources hold no format the 11.11 libc cannot print (no %zu,
# %jd, %td, no %lc; the scan below is repeated on the tree that is built),
# and no snprintf call is compiled on HP-UX, so tools/hpuxc99.h is not
# forced in. Large files: the makefile's -D_LARGEFILE_SOURCE
# -D_FILE_OFFSET_BITS=64 stay. C-Kermit calls neither pread nor pwrite;
# tools/depot-pread.sh looks at the program all the same. With those flags
# the integers of the script language are off_t, 64 bits wide (ckcdeb.h:
# CK_OFF_T), and the smoke test computes 65536 * 65536 * 3 + 7.
#
# No setuid and no setgid bit: without them a user who is not root cannot
# create the lock file of a serial line in /var/spool/locks, so SET LINE
# and DIAL are root's with this depot. The staged README says so.
#
# Smoke test, from the staged tree, every kermit with -Y (no init file),
# HOME in the scratch directory and a time limit (run.pl):
#   - --version and the VERSION command name the release;
#   - a command file: \fevaluate (with two values above 2**32), string
#     functions, a FOR loop over an array, a macro with arguments, FOPEN,
#     FWRITE, FREAD, and an exit status;
#   - file transfer between two kermits over TCP on 127.0.0.1. The server
#     is bound with SET TCP ADDRESS 127.0.0.1 (ckcnet.c, tcpsrv_open: the
#     listening socket takes that address in place of INADDR_ANY) and
#     netstat is asked that it listens there and not on "*". 300000 bytes
#     with every byte value go to the server and come back, a text file
#     goes in text mode, then the same file with 40-byte packets and no
#     window, and with 4000-byte packets and 8 window slots (streaming
#     off for those two, or neither would be used on TCP); FINISH ends the
#     server. Numeric address and port, /RAW-SOCKET, reverse lookups off:
#     no host name is looked up. Both kermits do ask the services
#     database once (getservbyname in ckcnet.c: the client with the
#     address string, for its URL syntax, the listener for "telnet"),
#     which is /etc/services unless nsswitch.conf names another source
#     for "services"; the test cannot switch that off.
#   - kermit at its prompt in a pane of a tmux server of its own: ECHO
#     with two functions, VERSION, the terminal known (vt100) and unknown
#     to tgetent, EXIT.
#   Not done: SET LINE, DIAL, any serial device, any lock file, the
#   system's ssh, FTP, HTTP, Telnet to anything.
#
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# BG is run.pl with the server kermit of the transfer test. stopbg stops it
# by its process id (run.pl then stops its kermit the same way), waits for
# it to go and says so when it stays.
BG=
# The pane check runs kermit in a tmux server of its own, whose socket is
# in the scratch directory.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
stopbg() {
  [ -n "$BG" ] || return 0
  kill "$BG" 2> /dev/null || true
  n=0
  while kill -0 "$BG" 2> /dev/null && [ $n -lt 15 ]; do
    sleep 1 || true
    n=$((n + 1))
  done
  if kill -0 "$BG" 2> /dev/null; then
    echo "process $BG of the transfer test is still running" || true
  fi
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ckermit-build.status; stopbg || true; "$TM" -S "/build/tmp/ckermit-check.$$/tmux.sock" kill-server > /dev/null 2>&1 || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=10.0.416b12
ARCHIVE=cku416-beta12.tar.gz
TARSUM=1e38f6f813a8d97ec46bc1002c1bc389a3a3412b1188ace5027143d5c561c5ab
TARBALL=/sd/xfer/src/$ARCHIVE
SRC=/build/src/ckermit-${VER}
STAGE=/build/pkg/ckermit-${VER}
DEPOT=/build/depots/ckermit-${VER}
PSF=/build/src/ckermit.psf
P="$STAGE/opt/ckermit"
T=/build/tmp/ckermit-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
RUN=/sd/xfer/recipes/ckermit-run.pl
HCURSES=/usr/lib/libHcurses.a

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one writes nothing outside /build and says so instead.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
# The depot goes to /sd/out at the end. The other recipes mount it when it
# is not mounted; mount writes /etc/mnttab, so this one asks first and stops.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# HP's sh exports COLUMNS and LINES, and tmux would hand them to the pane.
# "|| true": unset of a variable that is not set has status 1 there.
unset COLUMNS LINES || true

# Everything the build, the smoke test and the packaging need, asked for
# before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GTAR" "$TM" /usr/contrib/bin/gzip \
    /usr/ccs/bin/nm /usr/ccs/bin/odump; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" /sd/xfer/recipes/ckermit.psf \
    /sd/xfer/recipes/ckermit.configure /sd/xfer/recipes/ckermit.unconfigure \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-printf.sh /sd/xfer/tools/depot-pread.sh \
    /sd/xfer/tools/make-implicit.sh \
    "$HCURSES" /usr/include/curses.h /usr/include/sys/ptyio.h; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
"$PERL" -c "$RUN"

# The archive is the one that was read on the workstation (sha256 above).
# cksum and size always; the sha256 itself where this perl has Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "362963916 2353340" "cksum and size of $ARCHIVE"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
if [ -n "$sum" ]; then
  eq "$sum" "$TARSUM" "sha256 of $ARCHIVE"
else
  echo "note: $PERL has no Digest::SHA; the archive was checked by cksum and size only"
fi
# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README). The
# archive has no top directory.
mkdir "$SRC"
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C "$SRC" -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in makefile ckcmai.c ckupty.c ckuusx.c ckcpro.w ckwart.c ckuker.nr COPYING.TXT README.TXT ckermit.ini; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
# The release this recipe was written for, as the program will name it.
grep 'ck_s_xver = "10\.0\.416"' "$SRC/ckcmai.c" > /dev/null ||
  { echo "ckcmai.c does not say 10.0.416"; exit 1; }
grep 'ck_s_tver = "12"' "$SRC/ckcmai.c" > /dev/null ||
  { echo "ckcmai.c does not say Beta 12"; exit 1; }
# What the transfer test relies on: the listening socket takes the address
# of SET TCP ADDRESS.
grep 'saddr\.sin_addr\.s_addr = inet_addr(tcp_address);' "$SRC/ckcnet.c" > /dev/null ||
  { echo "ckcnet.c does not bind the listening socket to SET TCP ADDRESS any more"; exit 1; }
cd "$T"
ulimit -c 0

# The sources hold no printf format that the 11.11 libc cannot print (%zu,
# %jd, %td) and no %lc, so the package is not compiled against
# tools/hpuxc99.c. This is the check of that, on the tree that is built.
"$PERL" -ne 'print "$ARGV:$.: $_" if /%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  "$SRC"/ck*.c "$SRC"/ck*.h "$SRC/ckcpro.w" > c99fmt.txt
cat c99fmt.txt
eq "$(wc -l < c99fmt.txt | tr -d ' ')" "0" "lines of the sources with a C99-only printf format"

# The manual page through the pipeline HP's man uses: tbl, neqn and nroff
# must have nothing to say, and these must be in what comes out: the last
# section heading (HP's man macros put one space in front of a heading: the
# first run looked for it in column one and stopped here), "C-Kermit"
# (written C\(hyKermit all through the page),
# and from the synopsis \%1 (written \e%1) and "--" (written "\-\-").
mancheck() {
  cp /dev/null man.err
  tbl -TX "$1" 2>> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  [ ! -s man.err ] || cat man.err
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $1"
  for w in '^ *AUTHORS' 'C-Kermit' '\\%1' '"--"'; do
    grep -e "$w" man.txt > /dev/null || { echo "SMOKE FAIL: no '$w' in the formatted $1"; exit 1; }
  done
}
# The manual first: it takes a minute, and nobody has seen this page go
# through HP's nroff. The page uses plain man macros and, of the special
# characters, only \(bu and \(hy, which that nroff knows; tools/man-hpux.pl
# changes nothing in it today and is run all the same.
echo "== manual: $(date)"
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/ckuker.nr" > kermit.1 ||
  { echo "tools/man-hpux.pl refused ckuker.nr"; exit 1; }
mancheck "$T/kermit.1"

# The build. KBASE is the flag list of the makefile's hpux1000 target for
# "uname -r" B.11.1x with the OFLAGS of hpux1000gcc, changed as the top of
# this file says. KTARGET is the name the program shows in SHOW FEATURES.
cd "$SRC"
KBASE="-DHPUX10 -DHPUX1100 -D__HP_CURSES -DDIRENT -DSTERMIOX -DHDBUUCP -DCK_CURSES -DCK_WREFRESH -DTCPSOCKET -DCK_REDIR -DRENAME -DFNFLOAT -D_LARGEFILE_SOURCE -D_FILE_OFFSET_BITS=64 -DNO_PTY_XOPEN_SOURCE -DNOCKGETFQHOST -DCKMAXNAM=255 -DCK_ANSIC -funsigned-char -O2"
KLIBS="-lm $HCURSES"
KCFLAGS="$KBASE"
kmake() {
  "$MAKE" -j1 "SHELL=/usr/bin/sh" KTARGET=hpux1100gcc "CC=$CC" "CC2=$CC" \
    "CFLAGS=$KCFLAGS" "LNKFLAGS=" "LIBS=$KLIBS" "$@"
}
# ckupty.c first: it answers in a minute whether this host's
# <sys/ptyio.h> has the pty trap ioctls.
echo "== ckupty.c: $(date)"
PTY=yes
if kmake ckupty.o > pty.out 2>&1; then
  echo "ckupty.c compiles with the pty trap ioctls of <sys/ptyio.h>"
else
  tail -n 30 pty.out
  if grep -E 'TIOCTRAP|TIOCREQCHECK|TIOCREQSET|TIOCOPEN|TIOCCLOSE|request_info' pty.out > /dev/null; then
    PTY=no
    KCFLAGS="$KBASE -DNOPTY"
    echo "NOTE: ckupty.c does not compile here (above): the pty trap ioctls are missing."
    echo "NOTE: building with -DNOPTY: no PTY command, no SET HOST /PTY, no SSH command."
  else
    echo "ckupty.c does not compile, and not because of the pty trap ioctls"
    exit 1
  fi
fi
# Then the two files that read HP's headers most: ckuusx.c (<curses.h>
# with -D__HP_CURSES) and ckutio.c (<sys/termiox.h>, <sys/modem.h>,
# <sys/bsdtty.h>). Their objects are the ones the build uses.
echo "== ckuusx.c and ckutio.c: $(date)"
kmake ckuusx.o ckutio.o > early.out 2>&1 ||
  { tail -n 40 early.out; echo "ckuusx.c or ckutio.c does not compile with the headers of this host"; exit 1; }
echo "== make: $(date)"
echo "CFLAGS: $KCFLAGS"
echo "LIBS: $KLIBS"
kmake xermit > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
tail -n 5 make.out
[ -f wermit ] || { echo "make left no wermit"; exit 1; }
# Functions the compiler had to guess the declaration of. The list is
# printed; the build stops only for one that takes or returns a file
# offset, which is 64 bits wide here and would be passed as an int.
sh /sd/xfer/tools/make-implicit.sh pty.out early.out make.out ||
  { echo "the compile calls a function with a 64-bit argument or result without a declaration"; exit 1; }

echo "== staging: $(date)"
# By hand. The makefile's install target also writes an UNINSTALL script,
# an absolute link kermit-sshsub and ckermit.ini beside the program, and of
# the eight text files it would copy only COPYING.TXT and ckermit.ini are
# in this archive.
umask 022
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/ckermit"
cp wermit "$P/bin/kermit"
chmod 755 "$P/bin/kermit"
cp "$T/kermit.1" "$P/share/man/man1/kermit.1"
cp COPYING.TXT README.TXT ckermit.ini "$P/share/doc/ckermit/"
cat > "$P/share/doc/ckermit/README.hpux" << 'EOF'
C-Kermit 10.0.416 Beta.12 (22 March 2025) for HP-UX 11.11, built with GCC 9.5.0

This depot installs under /opt/ckermit and links the program as
/usr/local/bin/ckermit and its manual page as ckermit(1). /usr/bin/kermit,
the C-Kermit 7.0.197 that HP-UX ships, is not touched and keeps its name.

This is a test version: the VERSION command says "THIS IS A TEST VERSION,
NOT FOR PRODUCTION USE". The last finished release of the Kermit Project is
9.0.302 of 20 August 2011.

No setuid and no setgid bit
  HP's kermit is setuid bin and setgid daemon, so that every user can create
  the lock file of a serial line in /var/spool/locks and open the device.
  The program of this depot has neither bit. A user who is not root can use
  it for network connections, for file transfer and for scripts, but not
  for SET LINE and DIAL on a serial line: there, use it as root, or use
  /usr/bin/kermit. Giving this program the two bits is a decision for the
  owner of the host; the depot does not make it.

Init files
  The depot installs no init file. This kermit does not read
  /usr/share/lib/kermit/ckermit.ini, which belongs to HP's kermit (it was
  built without CK_DSYSINI). It reads .kermrc in the home directory when
  there is one. ckermit.ini in this directory is the sample that comes with
  the sources.

What it was built with
  The makefile's flags for HP-UX 11 and gcc (target hpux1100gcc), given to
  its generic target, without CK_DSYSINI and with NOCKGETFQHOST and
  NO_PTY_XOPEN_SOURCE.
  - NOCKGETFQHOST: kermit does not look up the host's own name in the DNS
    each time it starts; \v(host) is the node name of uname.
  - CKMAXNAM=255: a file or directory name can have 255 characters. Left
    alone, the source takes 14 from HP's <stdio.h> (FILENAME_MAX) and finds
    no file under a directory with a longer name.
  - No OpenSSL, Kerberos, SRP or zlib: no TLS and no secure Telnet or FTP
    inside the program.
  - TCP/IP is IPv4 only. C-Kermit has no IPv6 code.
  - 64-bit file offsets; the integers of the script language are 64 bits.
  - The full-screen file transfer display uses HP's libHcurses, which is
    inside the program.

Not in this depot
  The makefile's install target would also copy ckcbwr.txt, ckubwr.txt,
  ckuins.txt, ckccfg.txt, ckcplm.txt, ckermod.ini, ckermit70.txt and
  ckermit80.txt. The archive of this test version does not have them; the
  project keeps them at https://www.kermitproject.org/ (ckubwr.html has the
  HP-UX notes).

EOF
if [ $PTY = yes ]; then
  cat >> "$P/share/doc/ckermit/README.hpux" << 'EOF'
Pseudoterminals
  Built with C-Kermit's pty support for HP-UX: the PTY command, SET HOST
  /PTY and the SSH command, which starts the ssh program of the system on a
  pty. The build did not test them.
EOF
else
  cat >> "$P/share/doc/ckermit/README.hpux" << 'EOF'
Pseudoterminals
  Built with NOPTY: the pty code that C-Kermit has for HP-UX did not
  compile on the build host. There is no PTY command, no SET HOST /PTY and
  no SSH command. SET HOST /PIPE and the PIPE command are there.
EOF
fi
chmod 644 "$P/share/man/man1/kermit.1" "$P/share/doc/ckermit/COPYING.TXT" \
  "$P/share/doc/ckermit/README.TXT" "$P/share/doc/ckermit/ckermit.ini" \
  "$P/share/doc/ckermit/README.hpux"
ls -l "$P/bin" "$P/share/man/man1" "$P/share/doc/ckermit"
eq "$(find "$P" -type f -print | wc -l | tr -d ' ')" "6" "files in the staged tree"
# No setuid and no setgid bit anywhere in the depot.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "files with a setuid or setgid bit"

# Smoke test from the staged tree.
echo "== smoke test: $(date)"
X="$P/bin/kermit"
cd "$T"
# The libraries it loads: libc and libm of /usr/lib (and libdld, which
# libc asks for). No libxcurses, nothing from another depot.
/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' > loadlist.txt || true
cat loadlist.txt
if [ ! -s loadlist.txt ]; then
  echo "SMOKE FAIL: odump lists no library for $X"
  exit 1
fi
eq "$(grep -v -c -E '/usr/lib/(libc|libdld|libm)\.2$' loadlist.txt || true)" "0" "other libraries in the load list"

# One kermit of the test: the time limit, its directory, the file its
# output goes to, the exit status it has to end with, what the run is, and
# its arguments. run.pl gives it HOME in the scratch directory, standard
# input from /dev/null and TERM=vt100, and stops it when the time is up.
krun() {
  lim=$1
  dir=$2
  out=$3
  want=$4
  what=$5
  shift 5
  rc=0
  "$PERL" "$RUN" "$lim" "$dir" "$T" "$out" vt100 "$X" "$@" || rc=$?
  if [ "$rc" != "$want" ]; then
    cat "$out" || true
    echo "SMOKE FAIL: $what: exit $rc, want $want"
    exit 1
  fi
}
# A process that has to be gone.
gone() {
  n=0
  while kill -0 "$1" 2> /dev/null && [ $n -lt 10 ]; do
    sleep 1
    n=$((n + 1))
  done
  if kill -0 "$1" 2> /dev/null; then
    echo "SMOKE FAIL: $2 (process $1) is still running"
    exit 1
  fi
}

# 1. The version. --version prints ck_s_ver and a newline and ends
# (ckuusy.c, XA_VERS). The VERSION command prints the full name, "for" and
# the system the flags name, and the number ck_l_ver, which the sources
# of 10.0.416 still have at 1000415.
krun 60 "$T" "$T/v.out" 0 "kermit -Y --version" -Y --version
cat v.out
eq "$(grep -c '^10\.0$' v.out || true)" "1" "lines of kermit --version that say 10.0"
printf '%s\n' 'version' 'exit 0' > ver.ksc
krun 60 "$T" "$T/ver.out" 0 "the VERSION command" "$T/ver.ksc" -Y
cat ver.out
for w in 'C-Kermit 10\.0\.416 Beta\.12' 'for HP-UX 11' 'Numeric: 1000415' 'THIS IS A TEST VERSION'; do
  grep -e "$w" ver.out > /dev/null || { echo "SMOKE FAIL: the VERSION command does not print '$w'"; exit 1; }
done
# What was compiled in, for the log. Nothing here is compared.
printf '%s\n' 'show features' 'exit 0' > feat.ksc
krun 60 "$T" "$T/feat.out" 0 "SHOW FEATURES" "$T/feat.ksc" -Y
cat feat.out
# The longest file name (CKMAXNAM, see the top of this file). The script
# test below proves the same thing by use: it opens a file by its full
# path, and the scratch directory's name is longer than 14 characters.
printf '%s\n' 'show file' 'exit 0' > file.ksc
krun 60 "$T" "$T/file.out" 0 "SHOW FILE" "$T/file.ksc" -Y
grep 'Longest filename: *255$' file.out > /dev/null || {
  grep -i 'longest' file.out || true
  echo "SMOKE FAIL: SHOW FILE does not say that the longest file name is 255"
  exit 1
}
eq "$(basename "$T" | awk '{ print (length($0) > 14) ? "yes" : "no" }')" "yes" \
  "the scratch directory's name is longer than 14 characters"

# 2. The script language. The command file writes one line for each
# result, closes the file, reads it back line by line into a second file
# and counts the lines; its exit status says how far it came. \fevaluate
# keeps its values in CK_OFF_T (ckuus5.c), which is off_t with
# -D_LARGEFILE_SOURCE (ckcdeb.h) and 64 bits wide with
# -D_FILE_OFFSET_BITS=64, and reads and prints them with digit loops of
# its own (ckclib.c), so the two values above 2**32 need no strtoll and no
# printf of libc. @T@ is the scratch directory.
cat > script.tmpl << 'EOF'
define mul2 return \fevaluate(\%1 * \%2)
declare \&a[5]
for \%i 1 5 1 { assign \&a[\%i] \fevaluate(\%i * \%i) }
assign \%s 0
for \%i 1 5 1 { assign \%s \fevaluate(\%s + \&a[\%i]) }
fopen /write \%c @T@/script.out
if fail exit 11
fwrite /line \%c sum=\fevaluate(17 * 3 + 4)
fwrite /line \%c div=\fevaluate(100 / 7)
fwrite /line \%c mod=\fevaluate(100 % 7)
fwrite /line \%c pow=\fevaluate(2 ^ 10)
fwrite /line \%c big=\fevaluate(65536 * 65536 * 3 + 7)
fwrite /line \%c pow40=\fevaluate(2 ^ 40)
fwrite /line \%c upper=\fupper(Kermit)
fwrite /line \%c lower=\flower(KerMIT)
fwrite /line \%c substr=\fsubstring(abcdefgh,3,4)
fwrite /line \%c length=\flength(abcdefgh)
fwrite /line \%c reverse=\freverse(abcdef)
fwrite /line \%c repeat=\frepeat(ab,3)
fwrite /line \%c index=\findex(def,abcdefgh)
fwrite /line \%c squares=\%s
fwrite /line \%c third=\&a[3]
fwrite /line \%c macro=\fexecute(mul2,6,7)
if fail exit 12
fclose \%c
if fail exit 13
fopen /read \%r @T@/script.out
if fail exit 14
fopen /write \%w @T@/script.back
if fail exit 15
assign \%n 0
while true {
  fread /line \%r \%l
  if fail break
  increment \%n
  fwrite /line \%w \%l
}
fclose \%r
fclose \%w
if not = \%n 16 exit 16
exit 0
EOF
sed -e "s|@T@|$T|g" script.tmpl > script.ksc
cat > script.want << 'EOF'
sum=55
div=14
mod=2
pow=1024
big=12884901895
pow40=1099511627776
upper=KERMIT
lower=kermit
substr=cdef
length=8
reverse=fedcba
repeat=ababab
index=4
squares=55
third=9
macro=42
EOF
krun 120 "$T" "$T/script.log" 0 "the command file of the script test" "$T/script.ksc" -Y
cat script.log
[ -f script.out ] || { echo "SMOKE FAIL: the command file wrote no script.out"; exit 1; }
cat script.out
cmp script.out script.want || { echo "SMOKE FAIL: the results of the command file are not the ones above them in this recipe (script.want)"; exit 1; }
[ -f script.back ] || { echo "SMOKE FAIL: the command file wrote no script.back"; exit 1; }
cmp script.back script.out || { echo "SMOKE FAIL: the lines FREAD read back are not the lines FWRITE wrote:"; cat script.back; exit 1; }
# Kermit starts its complaint about a command it cannot parse with "?".
eq "$(grep -c '^?' script.log || true)" "0" "lines of complaint from the command file"

# 3. and 4. File transfer between two kermits over TCP on 127.0.0.1.
# The file: 300000 bytes with every byte value. The cksum is the one this
# perl line gives on any machine.
mkdir srv cli
"$PERL" -e 'binmode STDOUT; my $n = shift; print join("", map { chr(($_ * 131 + int($_ / 251)) % 256) } 0 .. $n - 1)' 300000 > cli/all.bin
eq "$(cksum < cli/all.bin | awk '{ print $1, $2 }')" "3612403696 300000" "cksum and size of the file of the transfer test"
eq "$("$PERL" -e 'binmode STDIN; local $/; my $d = <STDIN>; my %s; $s{$_} = 1 for split //, $d; print scalar(keys %s)' < cli/all.bin)" "256" "byte values in the file of the transfer test"
WANT=$(cksum < cli/all.bin)
cat > cli/text.txt << 'EOF'
C-Kermit text transfer check, line 1.
The quick brown fox jumps over the lazy dog 0123456789 times.

  A line that starts with two blanks and ends with a tilde ~
The prefix characters of the Kermit protocol: # & @ ~ \ { } , and a tab:	end
Last line.
EOF
TWANT=$(cksum < cli/text.txt)
# A port nothing listens on. Kermit cannot be given port 0 and asked which
# one it got, so the recipe picks one.
PORT=$((20000 + $$ % 20000))
i=0
while netstat -an | grep "\.$PORT .*LISTEN" > /dev/null && [ $i -lt 20 ]; do
  PORT=$((PORT + 1))
  i=$((i + 1))
done
# The server: bound to 127.0.0.1, no Telnet negotiation (/raw-socket), no
# lookup of the caller's name. SET HOST * waits for the one connection;
# SERVER ends when the client says FINISH, and EXIT closes the socket.
# SET QUIET ON also keeps kermit from asking its standard input for an
# interruption during a transfer (ckuusx.c, chkint).
cat > server.tmpl << 'EOF'
set exit warning off
set quiet on
set transfer display none
set file names literal
set file collision overwrite
set tcp reverse-dns-lookup off
set tcp address 127.0.0.1
set window-size 8
set receive packet-length 4000
set host * @PORT@ /raw-socket
if fail exit 21
server
exit 0
EOF
# The client. Numeric address and port: inet_addr() takes the address and
# no host name is looked up. SET TRANSFER MODE MANUAL: /TEXT and /BINARY decide,
# not the automatic choice two kermits of one system make. Then the same
# file twice more with streaming off (on TCP two C-Kermits stream, and
# then neither packet length nor window is used as set): 40-byte packets
# and no window, 4000-byte packets and 8 window slots. STATISTICS is
# asked after each part.
cat > client.tmpl << 'EOF'
set exit warning off
set quiet on
set transfer display none
set file names literal
set file collision overwrite
set tcp reverse-dns-lookup off
set transfer mode manual
set host 127.0.0.1 @PORT@ /raw-socket
if fail exit 31
send /binary all.bin
if fail exit 32
get /binary /as-name:back.bin all.bin
if fail exit 33
send /text text.txt
if fail exit 34
statistics /verbose
set streaming off
set window-size 1
set send packet-length 40
set receive packet-length 40
send /binary /as-name:small.bin all.bin
if fail exit 35
statistics /verbose
set window-size 8
set send packet-length 4000
set receive packet-length 4000
send /binary /as-name:long.bin all.bin
if fail exit 36
statistics /verbose
finish
if fail exit 37
exit 0
EOF
sed -e "s|@PORT@|$PORT|g" server.tmpl > server.ksc
sed -e "s|@PORT@|$PORT|g" client.tmpl > client.ksc
# The server in the background, with a time limit of its own in run.pl,
# which prints the process id of its kermit first.
"$PERL" "$RUN" 900 "$T/srv" "$T" "$T/srv.out" vt100 "$X" "$T/server.ksc" -Y > srv.run 2>&1 &
BG=$!
i=0
while ! netstat -an | grep "127\.0\.0\.1\.$PORT .*LISTEN" > /dev/null; do
  i=$((i + 1))
  if [ $i -gt 30 ] || ! kill -0 "$BG" 2> /dev/null; then
    cat srv.run || true
    [ ! -f srv.out ] || cat srv.out
    netstat -an | grep LISTEN || true
    echo "SMOKE FAIL: the server kermit does not listen on 127.0.0.1 port $PORT"
    exit 1
  fi
  sleep 1
done
netstat -an | grep "\.$PORT .*LISTEN" || true
if netstat -an | grep "\*\.$PORT .*LISTEN" > /dev/null; then
  echo "SMOKE FAIL: the server kermit listens on every address, not on 127.0.0.1 only"
  exit 1
fi
KPID=$(sed -n 's/^run\.pl: started process \([0-9][0-9]*\)$/\1/p' srv.run)
if [ -z "$KPID" ]; then
  cat srv.run
  echo "SMOKE FAIL: run.pl did not print the process id of the server kermit"
  exit 1
fi
rc=0
"$PERL" "$RUN" 600 "$T/cli" "$T" "$T/cli.out" vt100 "$X" "$T/client.ksc" -Y || rc=$?
cat cli.out
if [ "$rc" != 0 ]; then
  cat srv.run || true
  cat srv.out || true
  echo "SMOKE FAIL: the client kermit of the transfer test: exit $rc, want 0 (31 connect, 32 send, 33 get, 34 text, 35 small packets, 36 long packets, 37 finish)"
  exit 1
fi
# FINISH has ended the server: run.pl ends with its kermit's status.
n=0
while kill -0 "$BG" 2> /dev/null && [ $n -lt 30 ]; do
  sleep 1
  n=$((n + 1))
done
if kill -0 "$BG" 2> /dev/null; then
  cat srv.run || true
  cat srv.out || true
  echo "SMOKE FAIL: the server kermit did not end after FINISH"
  exit 1
fi
# How the server kermit ended is what run.pl wrote in srv.run. The status
# sh kept for the background process is printed and not compared.
rc=0
wait "$BG" || rc=$?
BG=
echo "wait for run.pl of the server kermit: status $rc"
cat srv.run
cat srv.out
eq "$(grep -c "^run\.pl: process $KPID ended with status 0 and is gone\$" srv.run || true)" "1" "lines of run.pl that say the server kermit ended with status 0"
gone "$KPID" "the server kermit"
if netstat -an | grep "\.$PORT .*LISTEN" > /dev/null; then
  echo "SMOKE FAIL: something still listens on port $PORT"
  exit 1
fi
# The files, by cksum and size.
eq "$(cksum < srv/all.bin)" "$WANT" "the binary file as the server received it"
eq "$(cksum < cli/back.bin)" "$WANT" "the binary file as it came back from the server"
eq "$(cksum < srv/text.txt)" "$TWANT" "the text file as the server received it"
eq "$(cksum < srv/small.bin)" "$WANT" "the binary file sent in 40-byte packets"
eq "$(cksum < srv/long.bin)" "$WANT" "the binary file sent in long packets with a window"
# What STATISTICS said, three times: after the first three transfers, after
# the small packets, after the long ones. With streaming off the client
# prints "N of W" for the window, W being its SET WINDOW, and the length
# of the packets it sent (ckuus4.c, dostat; ckcfns.c, spar): at most 40
# in the second part, and in the third more than the 94 bytes a short
# packet can have. The first part is printed and not compared.
grep -E 'window slots used|packet length  ' cli.out > stats.txt || true
cat stats.txt
eq "$(grep -c 'window slots used' stats.txt || true)" "3" "window lines of STATISTICS in the client's output"
eq "$(grep -c 'packet length  ' stats.txt || true)" "3" "packet length lines of STATISTICS in the client's output"
eq "$(grep 'window slots used' stats.txt | sed -n 2p | grep -c ': *[0-9][0-9]* of 1$' || true)" "1" "window line of the transfer with small packets that ends in 'of 1'"
eq "$(grep 'window slots used' stats.txt | sed -n 3p | grep -c ': *[0-9][0-9]* of 8$' || true)" "1" "window line of the transfer with long packets that ends in 'of 8'"
s2=$(grep 'packet length  ' stats.txt | sed -n 2p | sed -e 's/^[^:]*: *//' -e 's/ .*//')
s3=$(grep 'packet length  ' stats.txt | sed -n 3p | sed -e 's/^[^:]*: *//' -e 's/ .*//')
for v in "$s2" "$s3"; do
  case "$v" in
    ''|*[!0-9]*) echo "SMOKE FAIL: no packet lengths in the STATISTICS lines above: [$s2] [$s3]"; exit 1 ;;
  esac
done
if [ "$s2" -gt 40 ]; then
  echo "SMOKE FAIL: the transfer with SET SEND PACKET-LENGTH 40 sent packets of $s2"
  exit 1
fi
if [ "$s3" -le 94 ]; then
  echo "SMOKE FAIL: the transfer with SET SEND PACKET-LENGTH 4000 sent packets of $s3: no long packets"
  exit 1
fi
eq "$(grep -c '^?' cli.out || true)" "0" "lines of complaint from the client's command file"

# 5. At the prompt, in a pane of 80 by 24 of a tmux server of its own,
# whose HOME is the scratch directory too. Kermit runs through run.pl
# ("-": the terminal stays its standard input and output) and reads what
# is typed. The first one gets TERM=vt100, which HP's tgetent knows, the
# second a terminal type nobody has: SET TRANSFER DISPLAY FULLSCREEN calls
# tgetent (ckuusx.c, fxdinit) and prints "Warning: terminal type unknown"
# when the answer is below 1. No warning for vt100 and a warning for the
# other is what libHcurses gives; with the answers of libxcurses the first
# pane would warn too. The empty echo puts the status on a line of its own.
PN=n
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t $PN
}
# Wait until the screen shows $1; $2 says what did not happen.
waitpane() {
  i=0
  while ! pane | grep -e "$1" > /dev/null; do
    i=$((i + 1))
    if [ $i -gt 30 ]; then
      echo "SMOKE FAIL: $2; the screen:"
      pane || true
      exit 1
    fi
    sleep 1
  done
}
# Type one line.
typed() {
  "$TM" -S "$T/tmux.sock" send-keys -t $PN -l "$1"
  "$TM" -S "$T/tmux.sock" send-keys -t $PN Enter
}
# The shell of a pane gets the scratch directory as its home and for its
# history, and TMOUT: left alone at its prompt it ends after ten minutes,
# and the server ends with its last pane, whatever became of this script.
( HOME="$T" && HISTFILE="$T/sh_history" && TMOUT=600 &&
  export HOME HISTFILE TMOUT &&
  exec "$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T" ) ||
  { echo "SMOKE FAIL: tmux did not start a server on $T/tmux.sock"; exit 1; }
sleep 2
# The command is in a file and what is typed is short: the shell of a pane
# gets 253 characters of a typed line on this host (README, "A typed
# line"), and this command has 211 with a five-digit process id.
cat > go1.sh << EOF
$PERL $RUN 120 $T $T - vt100 $X -Y
rc=\$?
echo
echo kexit1-\$rc
EOF
"$TM" -S "$T/tmux.sock" send-keys -t n "sh $T/go1.sh" Enter
waitpane 'C-Kermit>' "kermit showed no prompt in the pane"
typed 'echo \fevaluate(6 * 7)-\fupper(pane)'
waitpane '^42-PANE$' "ECHO at the prompt did not print 42-PANE"
typed 'version'
waitpane 'Numeric: 1000415' "VERSION at the prompt did not print the number"
pane > screen1.txt
cat screen1.txt
grep 'C-Kermit 10\.0\.416 Beta\.12' screen1.txt > /dev/null ||
  { echo "SMOKE FAIL: the screen does not show the name of the release"; exit 1; }
typed 'set transfer display fullscreen'
typed 'echo fs-\fevaluate(40 + 2)'
waitpane '^fs-42$' "ECHO after SET TRANSFER DISPLAY FULLSCREEN did not print fs-42"
pane > screen2.txt
cat screen2.txt
eq "$(grep -c 'terminal type unknown' screen2.txt || true)" "0" "warnings about the terminal type with TERM=vt100"
typed 'exit'
waitpane '^kexit1-[0-9]' "kermit did not end after EXIT"
pane > screen3.txt
eq "$(grep -c '^kexit1-0$' screen3.txt || true)" "1" "exit status 0 of kermit after EXIT on the screen"
# The second one in a session of its own, so that its screen starts empty.
"$TM" -S "$T/tmux.sock" new-session -d -s m -x 80 -y 24 -c "$T" ||
  { echo "SMOKE FAIL: tmux did not start the second session on $T/tmux.sock"; exit 1; }
PN=m
sleep 2
cat > go2.sh << EOF
$PERL $RUN 120 $T $T - ckermit-no-such-term $X -Y
rc=\$?
echo
echo kexit2-\$rc
EOF
"$TM" -S "$T/tmux.sock" send-keys -t m "sh $T/go2.sh" Enter
waitpane 'C-Kermit>' "kermit showed no prompt in the second pane"
typed 'set transfer display fullscreen'
typed 'echo fs-\fevaluate(50 - 8)'
waitpane '^fs-42$' "ECHO in the second pane did not print fs-42"
pane > screen4.txt
cat screen4.txt
grep 'terminal type unknown: "ckermit-no-such-term"' screen4.txt > /dev/null ||
  { echo "SMOKE FAIL: no warning about a terminal type that tgetent cannot know"; exit 1; }
typed 'exit'
waitpane '^kexit2-[0-9]' "the second kermit did not end after EXIT"
pane > screen5.txt
eq "$(grep -c '^kexit2-0$' screen5.txt || true)" "1" "exit status 0 of the second kermit after EXIT on the screen"
"$TM" -S "$T/tmux.sock" kill-server

# The staged manual once more, as man will read it.
mancheck "$P/share/man/man1/kermit.1"

# The scratch directory is taken apart by name: a file nobody expected
# stays, rmdir fails, and the build stops with the list.
for f in all.bin text.txt small.bin long.bin; do
  rm -f "${T:?}/srv/$f"
done
for f in all.bin text.txt back.bin; do
  rm -f "${T:?}/cli/$f"
done
rmdir "$T/srv" || { echo "SMOKE FAIL: the server kermit left files behind:"; ls -la "$T/srv"; exit 1; }
rmdir "$T/cli" || { echo "SMOKE FAIL: the client kermit left files behind:"; ls -la "$T/cli"; exit 1; }
for f in c99fmt.txt man.err man.txt kermit.1 loadlist.txt v.out ver.ksc ver.out \
    feat.ksc feat.out file.ksc file.out script.tmpl script.ksc script.want script.log script.out \
    script.back server.tmpl server.ksc client.tmpl client.ksc srv.run srv.out \
    cli.out stats.txt screen1.txt screen2.txt screen3.txt screen4.txt \
    screen5.txt go1.sh go2.sh sh_history .sh_history tmux.sock; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }
echo "smoke test passed"

# Gates.
echo "== gates: $(date)"
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# printf formats of C99, as a report. The sources were scanned before the
# build and hold none, and the program is not linked with hpuxc99.c; in a
# program of this size "strings -a" can print three chance bytes from code
# that look like one (README), so status 1 does not stop the build. Status
# 2 does: then the tool looked at nothing.
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
echo "depot-printf.sh: exit $rc"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  exit 1
fi
# 64-bit file offsets are on: no pread and no pwrite beside the 64-bit calls.
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/ckermit.psf "$PSF"
for cs in ckermit.configure ckermit.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ckermit-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ckermit-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ckermit-build.status
trap - EXIT
