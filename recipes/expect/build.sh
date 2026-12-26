#!/usr/bin/sh
# Build Expect 5.45.4 with Tcl 8.6.19 inside for HP-UX 11.11 PA-RISC and
# package it as an SD-UX depot that installs under /opt/expect.
#
# Written on the workstation from the sources and the host facts. The first
# run on the build host (2026-12-25) compiled and linked both and stopped at
# the first line of the smoke test: "expect -v > file" left an empty file
# (see tcl_cv_type_off64_t below). The second run built the depot. What a
# run has to show is listed at the end of this comment.
#
# Sources (ama-hpux00 has no route out; fetch on the workstation, stage in
# /sd/xfer/src):
#   https://downloads.sourceforge.net/project/tcl/Tcl/8.6.19/tcl-core8.6.19-src.tar.gz
#     sha256 92901546be13515830f53098ee2d91a1ea09266af55e354e852f899ef5979f11
#     Tcl alone, without the bundled packages (itcl, thread, sqlite, tdbc).
#     Upstream publishes no signature and no sha256 file. The SHA-1 and MD5
#     that SourceForge's file listing gives for this file were compared on
#     2026-12-25; that shows an intact download, not who made the file.
#   https://downloads.sourceforge.net/project/expect/Expect/5.45.4/expect5.45.4.tar.gz
#     sha256 49a7da83b0bdd9f46d04a04deec19c7767bb9a323e40c4781f89caf760b92c34
#     as in the file expect5.45.4.tar.gz.SHA256 beside it on SourceForge.
#
# The depot: bin/expect and bin/tclsh8.6, both linked with libtcl8.6.a (no
# shared Tcl library, no loadable modules, no threads, no Tk), the Tcl
# script library in lib/tcl8.6 and lib/tcl8 (init.tcl, encodings, tzdata,
# message catalogues, the http, msgcat, tcltest and platform modules), the
# example scripts unbuffer and autoexpect, and four manual pages. Expect
# has no script library of its own, and the depot has no libexpect: with
# no "load" in this Tcl there is nothing that could use one.
#
# For 11.11:
# - Tcl is configured with --disable-load. In Tcl's HP-UX 11 case that is
#   what leaves out -ldld, -Wl,-E and "-Wl,+s,+b,<libdir>:.", a library
#   search path with "." in it, and Expect takes its search flags from
#   Tcl's tclConfig.sh.
# - zlib: Tcl's own copy (compat/zlib), whatever <zlib.h> the compiler
#   might find (ac_cv_header_zlib_h=no).
# - File offsets: tcl_cv_type_off64_t=no. Tcl's configure defines
#   _FILE_OFFSET_BITS=64, and then also finds off64_t, lseek64 and open64
#   and makes the source use those three. <sys/unistd.h> declares lseek64
#   only under _LARGEFILE64_SOURCE, which nothing defines, so
#   "lseek64(1, 0, SEEK_CUR)" in tclUnixInit.c and tclUnixChan.c was a call
#   without a declaration: the 0 went out as one word, SEEK_CUR landed in
#   the offset, and the position of file descriptor 1 became 2**59 or so.
#   Every write to a standard output that was a plain file then failed with
#   "file too large"; a pipe, a terminal and a file opened for appending
#   were not touched, which is why "expect -v | cat" printed and
#   "expect -v > file" did not. With the preset Tcl uses off_t, lseek and
#   open, which _FILE_OFFSET_BITS=64 already makes 64-bit in HP's headers.
#   tools/make-implicit.sh on Tcl's and Expect's make output is the gate
#   for this kind of call.
# - The pty of a child. Expect's configure takes HP's old ptys
#   (HAVE_PTYM: /dev/ptym/ptyXX, with lock files in /tmp) when
#   /dev/ptym/ptyp0 is there, and HAVE_PTYTRAP (TIOCTRAP, TIOCREQCHECK)
#   when <sys/ptyio.h> has struct request_info; pty_termios.c then drops
#   HAVE_PTMX. This build undefines both on the compile line and so uses
#   the STREAMS pty: /dev/ptmx, grantpt, unlockpt, ptsname, and in the
#   child setsid(), open of the slave without O_NOCTTY, I_PUSH of ptem,
#   ldterm and ttcompat (a failed push is only noted in the diagnostic
#   log). That is the order that gives a controlling terminal on 11.11
#   (README, "Pseudo-terminals"), and the pty family tmux and zsh use
#   here. Expect's TIOCSCTTY call is compiled out on HP-UX by its source.
# - pty-hpux.patch: when expect has no terminal to copy settings from, the
#   new pty keeps HP's erase '#', kill '@' and interrupt DEL after
#   Expect's "stty sane kill ^U". The patch sets ^C, DEL, ^U, ^Z and
#   clears ISTRIP in that case.
# - stty: configure takes /usr/local/bin/stty when there is one and tests
#   "does stty read stdout" with /dev/tty, which a queue does not have.
#   Both are pinned on the compile line: /usr/bin/stty, reading stdin.
# - link-static.patch: the link line of expect gets the Tcl stub library
#   and Tcl's own libraries (-lxnet) after libtcl8.6.a.
# - Expect's configure writes a DEFS line of several thousand bytes; its
#   config.status gets gawk (README, HP awk).
# - printf: the sources of both packages hold no C99-only format in a
#   string (checked below), Tcl formats its own integers and uses the
#   result of snprintf only where the buffer was sized for the value, and
#   Expect has no snprintf at all. tools/hpuxc99.h is not forced in.
# - Neither package calls pread or pwrite; tools/depot-pread.sh is run on
#   the result all the same. tools/src-mul64.sh on the sources lists two
#   comment lines and no multiplication (GCC 9.5 and 64-bit constants).
#
# The smoke test is described where it starts. It sends nothing off the
# box: its only socket is a listener on 127.0.0.1 with its one client in
# the same tclsh.
#
# Not run: the test suites of Tcl and of Expect.
#
# What the first run has to show (nothing here was seen on the host):
# whether both configures and the compile go through with GCC 9.5, how
# long the compile of Tcl takes, whether Tcl's man.macros format under
# HP's nroff, what HP's "stty sane" leaves on a new pty (the smoke test
# prints stty -a), whether the push of ttcompat fails, and every answer
# of the smoke test.
#
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
T=/build/tmp/expect-check.$$
# The terminal check runs expect in a pane of a tmux server of its own,
# whose socket is in the scratch directory. Until the tmux depot of
# 2026-12-23 is installed, that tmux is in the stage (recipes/lynx does
# the same).
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
# The expect scripts of the smoke test write the process id of every child
# they start to pids.txt. stopall stops the ones that are still there, by
# those ids, waits for them to go and says so when one stays; it also ends
# the tmux server of the terminal check.
stopall() {
  if [ -f "$T/pids.txt" ]; then
    for p in $(cat "$T/pids.txt"); do
      kill "$p" 2> /dev/null || true
    done
    for p in $(cat "$T/pids.txt"); do
      n=0
      while kill -0 "$p" 2> /dev/null && [ $n -lt 10 ]; do
        sleep 1 || true
        n=$((n + 1))
      done
      if kill -0 "$p" 2> /dev/null; then
        echo "process $p of the smoke test is still running" || true
      fi
    done
  fi
  "$TM" -S "$T/tmux.sock" kill-server > /dev/null 2>&1 || true
}
# The status is written first: under HP sh a failing command in an EXIT
# trap ends the trap.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/expect-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=5.45.4
TCLVER=8.6.19
TCLTAR=/sd/xfer/src/tcl-core${TCLVER}-src.tar.gz
TCLSUM=92901546be13515830f53098ee2d91a1ea09266af55e354e852f899ef5979f11
EXPTAR=/sd/xfer/src/expect${VER}.tar.gz
EXPSUM=49a7da83b0bdd9f46d04a04deec19c7767bb9a323e40c4781f89caf760b92c34
TSRC=/build/src/tcl${TCLVER}
SRC=/build/src/expect${VER}
STAGE=/build/pkg/expect-${VER}
DEPOT=/build/depots/expect-${VER}
PSF=/build/src/expect.psf
P="$STAGE/opt/expect"
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
RUN=/sd/xfer/recipes/expect-run.pl

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# The assembler GCC 9.5 was configured with is reached through /wrk, and
# the depot is copied to the workstation through /sd/out. Neither is made
# here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# Everything the build and the smoke test need, asked for before the
# compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$TM" /usr/contrib/bin/gzip \
    /usr/bin/patch /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/bin/stty /usr/bin/cat /usr/bin/sh /usr/bin/echo /usr/bin/sleep \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in "$TCLTAR" "$EXPTAR" \
    /sd/xfer/recipes/expect.psf /sd/xfer/recipes/expect.configure \
    /sd/xfer/recipes/expect.unconfigure \
    /sd/xfer/recipes/expect-pty-hpux.patch /sd/xfer/recipes/expect-link-static.patch \
    "$RUN" /sd/xfer/recipes/expect-smoke.tcl /sd/xfer/recipes/expect-pty.exp \
    /sd/xfer/recipes/expect-noctty.exp /sd/xfer/recipes/expect-pane.exp \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-names.sh /sd/xfer/tools/make-implicit.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
"$PERL" -c "$RUN"

# The archives are the ones that were checked on the workstation.
sha256() {
  "$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$1"
}
eq "$(cksum < "$TCLTAR" | awk '{ print $1, $2 }')" "1710769580 7161577" "cksum and size of $TCLTAR"
eq "$(sha256 "$TCLTAR")" "$TCLSUM" "sha256 of $TCLTAR"
eq "$(cksum < "$EXPTAR" | awk '{ print $1, $2 }')" "1553422252 632363" "cksum and size of $EXPTAR"
eq "$(sha256 "$EXPTAR")" "$EXPSUM" "sha256 of $EXPTAR"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$TSRC" "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TCLTAR" > "$T/src.tar"
"$GTAR" -xf "$T/src.tar" -C /build/src
/usr/contrib/bin/gzip -dc "$EXPTAR" > "$T/src.tar"
"$GTAR" -xf "$T/src.tar" -C /build/src
rm -f "${T:?}/src.tar"
[ -f "$TSRC/unix/configure" ] || { echo "the archive did not unpack to $TSRC"; exit 1; }
[ -f "$SRC/configure" ] || { echo "the archive did not unpack to $SRC"; exit 1; }
cd "$T"
ulimit -c 0
unset COLUMNS LINES || true

# ---- Cheap steps that nobody has seen on this host, before the compile.

# The manual pages. tclsh.1 reads Tcl's macro package with ".so
# man.macros"; the package is written into the page, as Tcl's own
# installManPage does. Its macros all have names of two characters (AP AS
# BS BE VS VE ^B DS DE SO SE OP CS CE UL QW PQ QR MT), which is what HP's
# nroff can define. Every page goes through tools/man-hpux.pl; on the
# workstation it changed nothing in these four and refused none.
"$PERL" -e '
  my ($page, $macros) = @ARGV;
  open my $m, "<", $macros or die "$macros: $!\n";
  my @m = <$m>;
  close $m;
  open my $p, "<", $page or die "$page: $!\n";
  my $n = 0;
  while (<$p>) {
    if (/^\.so man\.macros\s*$/) { print @m; $n++; next; }
    print;
  }
  die "no .so man.macros line in $page\n" unless $n == 1;
' "$TSRC/doc/tclsh.1" "$TSRC/doc/man.macros" > tclsh.in ||
  { echo "tclsh.1 did not take man.macros"; exit 1; }
"$PERL" /sd/xfer/tools/man-hpux.pl -s < tclsh.in > tclsh.1 ||
  { echo "tools/man-hpux.pl refused tclsh.1"; exit 1; }
# expect.man writes the backslash of its examples as two backslashes, on 34
# lines (send "hello world\\r"). groff prints one backslash for that; what
# HP's nroff prints for it in running text was not seen. \e is the
# printable backslash of every nroff, and the page defines no macro and no
# string, where two backslashes would mean something else, so the page gets
# \e. On the workstation the formatted page is the same, byte for byte.
"$PERL" -pe 's/\\\\/\\e/g' "$SRC/expect.man" > expect.in
eq "$(grep -c 'send "hello world\\er"' expect.in || true)" "1" "the line send \"hello world\\er\" in the page of expect"
"$PERL" /sd/xfer/tools/man-hpux.pl -s < expect.in > expect.1 ||
  { echo "tools/man-hpux.pl refused expect.man"; exit 1; }
for s in unbuffer autoexpect; do
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/example/$s.man" > $s.1 ||
    { echo "tools/man-hpux.pl refused $s.man"; exit 1; }
done
# A page formats the way HP's man does it, with no complaint, and the
# text has the heading of its last section.
mancheck() {
  cp /dev/null man.err
  tbl -TX "$1" 2>> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  [ ! -s man.err ] || cat man.err
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $1"
  grep "$2" man.txt > /dev/null || { echo "SMOKE FAIL: no '$2' in the formatted $1"; exit 1; }
}
# A phrase is in the text of the page that was formatted last. The words
# are compared, not the spaces between them.
manphrase() {
  "$PERL" -e 'local $/; open my $h, "<", "man.txt" or die "man.txt: $!\n"; my $t = join(" ", split(" ", <$h>)); my $p = join(" ", split(" ", $ARGV[0])); exit(index($t, $p) >= 0 ? 0 : 1)' "$1" ||
    { echo "SMOKE FAIL: the formatted page does not have: $1"; head -n 60 man.txt; exit 1; }
}
# The four pages, each with the heading of its last section and phrases
# from blocks that are not filled, with quotes and with a backslash.
manpages() {
  mancheck "$1/tclsh.1" KEYWORDS
  manphrase 'exec tclsh "$0" ${1+"$@"}'
  manphrase 'restarts using tclsh \'
  mancheck "$1/expect.1" ACKNOWLEDGMENTS
  manphrase '"invalid password" abort'
  manphrase 'send "hello world\r"'
  manphrase 'expect_out(1,string)'
  mancheck "$1/unbuffer.1" AUTHOR
  manphrase 'process1 | unbuffer -p process2 | process3'
  mancheck "$1/autoexpect.1" AUTHOR
  manphrase '"script.exp"'
}
manpages "$T"

# What a new STREAMS pty is on this host, for the reader of the log. The
# slave is opened with O_NOCTTY: this process takes no terminal. A probe
# that does not compile stops nothing; the checks of the build are below.
cat > probe.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <termios.h>
#include <stropts.h>
#include <sys/ioctl.h>
#include <sys/ptyio.h>

extern char *ptsname();

static void push(fd, name)
int fd;
char *name;
{
	if (ioctl(fd, I_PUSH, name) == 0)
		printf("PROBE I_PUSH %s: ok\n", name);
	else
		printf("PROBE I_PUSH %s: %s\n", name, strerror(errno));
}

int main()
{
	int m, s;
	char *name;
	struct termios t;

#ifdef TIOCTRAP
	printf("PROBE TIOCTRAP: defined\n");
#else
	printf("PROBE TIOCTRAP: not defined\n");
#endif
#ifdef TIOCREQCHECK
	printf("PROBE TIOCREQCHECK: defined\n");
#else
	printf("PROBE TIOCREQCHECK: not defined\n");
#endif
#ifdef TIOCSCTTY
	printf("PROBE TIOCSCTTY: defined\n");
#else
	printf("PROBE TIOCSCTTY: not defined\n");
#endif
#ifdef VSUSP
	printf("PROBE VSUSP: defined\n");
#else
	printf("PROBE VSUSP: not defined\n");
#endif
	m = open("/dev/ptmx", O_RDWR);
	if (m < 0) {
		printf("PROBE open /dev/ptmx: %s\n", strerror(errno));
		return 1;
	}
	if (grantpt(m) != 0) {
		printf("PROBE grantpt: %s\n", strerror(errno));
		return 1;
	}
	if (unlockpt(m) != 0) {
		printf("PROBE unlockpt: %s\n", strerror(errno));
		return 1;
	}
	name = ptsname(m);
	if (name == NULL) {
		printf("PROBE ptsname: no name\n");
		return 1;
	}
	printf("PROBE slave: %s\n", name);
	s = open(name, O_RDWR | O_NOCTTY);
	if (s < 0) {
		printf("PROBE open %s: %s\n", name, strerror(errno));
		return 1;
	}
	push(s, "ptem");
	push(s, "ldterm");
	push(s, "ttcompat");
	if (tcgetattr(s, &t) != 0) {
		printf("PROBE tcgetattr: %s\n", strerror(errno));
		return 1;
	}
	printf("PROBE new pty: erase %d kill %d intr %d istrip %d echo %d icanon %d\n",
	    (int) t.c_cc[VERASE], (int) t.c_cc[VKILL], (int) t.c_cc[VINTR],
	    (t.c_iflag & ISTRIP) != 0, (t.c_lflag & ECHO) != 0,
	    (t.c_lflag & ICANON) != 0);
	return 0;
}
EOF
if "$CC" -o probe probe.c > probe.out 2>&1; then
  rc=0
  "$PERL" "$RUN" tty "$T" - ./probe > probe.txt 2>&1 || rc=$?
  cat probe.txt
  echo "PROBE: exit status $rc (information)"
else
  cat probe.out
  echo "PROBE: not compiled (information; nothing below depends on it)"
fi

# ---- Sources.

# No C99-only printf format (%zu, %jd, %td, %lc) in a string of either
# package: that is why tools/hpuxc99.h is not forced in. On the
# workstation this printed no line.
"$PERL" -ne 'print "$ARGV:$.: $_" if /"[^"]*%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  "$TSRC"/generic/*.c "$TSRC"/unix/*.c "$TSRC"/compat/*.c "$TSRC"/compat/zlib/*.c \
  "$TSRC"/libtommath/*.c "$SRC"/*.c > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "0" "lines of the sources with a C99-only printf format"

cd "$SRC"
/usr/bin/patch -p0 pty_termios.c < /sd/xfer/recipes/expect-pty-hpux.patch
/usr/bin/patch -p0 Makefile.in < /sd/xfer/recipes/expect-link-static.patch
if ls ./*.rej > /dev/null 2>&1; then
  ls ./*.rej
  exit 1
fi
eq "$(grep -c 'hpt.c_cc\[VERASE\] = ' pty_termios.c || true)" "1" "the erase character the patch sets in pty_termios.c"
eq "$(grep -c '^#if defined(__hpux) && defined(HAVE_TCSETATTR)$' pty_termios.c || true)" "1" "the #if of the patch in pty_termios.c"
eq "$(grep -c '(TCL_STATIC_LIBS) ' Makefile.in || true)" "1" "TCL_STATIC_LIBS in the link line of expect in Makefile.in"

# ---- Tcl.
cd "$TSRC/unix"
echo "== tcl configure: $(date)"
CC="$CC" CFLAGS="-O2" ./configure --prefix=/opt/expect --disable-shared \
  --disable-load --disable-threads --with-tzdata ac_cv_header_zlib_h=no \
  tcl_cv_type_off64_t=no \
  > configure.out 2>&1 || { tail -n 40 configure.out; exit 1; }
[ -f Makefile ] || { echo "Tcl's configure wrote no Makefile"; tail -n 40 configure.out; exit 1; }
[ -f tclConfig.sh ] || { echo "Tcl's configure wrote no tclConfig.sh"; tail -n 40 configure.out; exit 1; }
# One family of file offset functions: off_t made 64-bit by
# _FILE_OFFSET_BITS=64, and not the lseek64 and open64 that no header of
# this compile declares.
eq "$(grep '^TCL_DEFS=' tclConfig.sh | grep -c 'HAVE_TYPE_OFF64_T' || true)" "0" \
  "lines of TCL_DEFS with HAVE_TYPE_OFF64_T"
eq "$(grep '^TCL_DEFS=' tclConfig.sh | grep -c -e '-D_FILE_OFFSET_BITS=64' || true)" "1" \
  "lines of TCL_DEFS with -D_FILE_OFFSET_BITS=64"
grep -E '^TCL_(SHARED_BUILD|THREADS|LIBS|DL_LIBS|CC_SEARCH_FLAGS|LD_FLAGS|DEFS)=' tclConfig.sh || true
eq "$(grep -c '^TCL_SHARED_BUILD=0$' tclConfig.sh || true)" "1" "TCL_SHARED_BUILD=0 in tclConfig.sh"
eq "$(grep -c '^TCL_THREADS=0$' tclConfig.sh || true)" "1" "TCL_THREADS=0 in tclConfig.sh"
eq "$(grep -c "^TCL_DL_LIBS=''\$" tclConfig.sh || true)" "1" "an empty TCL_DL_LIBS in tclConfig.sh (--disable-load)"
eq "$(grep -c "^TCL_CC_SEARCH_FLAGS=''\$" tclConfig.sh || true)" "1" "an empty TCL_CC_SEARCH_FLAGS in tclConfig.sh (no +b path)"
eq "$(grep -c 'OO_OBJS} tclLoadNone\.o' Makefile || true)" "1" "tclLoadNone.o as the loader among the objects in Tcl's Makefile"
eq "$(grep '^OBJS = ' Makefile | grep -c 'ZLIB_OBJS' || true)" "1" "Tcl's own zlib objects in OBJS"
# Which getaddrinfo Tcl's sockets use. Its own (compat/fake-rfc2553.c, IPv4
# only, with its own strlcpy) is taken when libc lacks one of getaddrinfo,
# getnameinfo, freeaddrinfo and gai_strerror or the headers lack one of the
# IPv6 address types.
if grep -e '-DNEED_FAKE_RFC2553=' Makefile > /dev/null; then
  echo "Tcl sockets: Tcl's own getaddrinfo (compat/fake-rfc2553.c)"
else
  echo "Tcl sockets: the getaddrinfo of libc"
fi
TCLLIBS=$(sed -n "s/^TCL_LIBS='\(.*\)'\$/\1/p" tclConfig.sh)
echo "TCL_LIBS: [$TCLLIBS]"
case " $TCLLIBS " in
  *" -lxnet "*) ;;
  *) echo "TCL_LIBS of tclConfig.sh has no -lxnet"; exit 1 ;;
esac
case " $TCLLIBS " in
  *" -ldld "*) echo "TCL_LIBS of tclConfig.sh has -ldld in spite of --disable-load"; exit 1 ;;
esac
echo "== tcl make: $(date)"
"$MAKE" -j1 binaries > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
echo "== tcl make done: $(date)"
for f in libtcl8.6.a libtclstub8.6.a tclsh; do
  [ -f "$f" ] || { echo "Tcl's make left no $TSRC/unix/$f"; tail -n 20 make.out; exit 1; }
done
sh /sd/xfer/tools/make-implicit.sh make.out ||
  { echo "the compile of Tcl calls a function with a 64-bit argument or result without a declaration"; exit 1; }

# ---- Expect.
cd "$SRC"
echo "== expect configure: $(date)"
CC="$CC" CFLAGS="-O2" AWK="$GAWK" ./configure --prefix=/opt/expect \
  --exec-prefix=/opt/expect --with-tcl="$TSRC/unix" \
  --with-tclinclude="$TSRC/generic" --disable-shared \
  > configure.out 2>&1 || { tail -n 40 configure.out; exit 1; }
[ -f Makefile ] || { echo "Expect's configure wrote no Makefile"; tail -n 40 configure.out; exit 1; }
# Which pty configure found, and which this build uses.
grep '^DEFS' Makefile > "$T/defs.txt" || { echo "no DEFS line in Expect's Makefile"; exit 1; }
grep '^PKG_CFLAGS' Makefile || true
hasdef() {
  grep -e "-D$1=" "$T/defs.txt" > /dev/null
}
for d in HAVE_PTMX HAVE_STROPTS_H HAVE_TCSETATTR HAVE_TERMIOS POSIX \
    HAVE_PTYM HAVE_PTYTRAP HAVE_OPENPTY HAVE_PTMX_BSD HAVE_PTC HAVE_GETPTY \
    STTY_READS_STDOUT USE_TCL_STUBS STATIC_BUILD; do
  if hasdef $d; then
    echo "PTY: configure defined $d"
  else
    echo "PTY: configure did not define $d"
  fi
done
for d in HAVE_PTMX HAVE_STROPTS_H HAVE_TCSETATTR USE_TCL_STUBS; do
  hasdef $d || { echo "Expect's configure did not define $d, which this build needs"; exit 1; }
done
if hasdef HAVE_OPENPTY; then
  echo "Expect's configure found openpty; this recipe does not expect one on 11.11"
  exit 1
fi
eq "$(grep '^PKG_SOURCES' Makefile | grep -c 'pty_termios\.c' || true)" "1" "pty_termios.c among the sources configure chose"
# The Tcl that is linked is the one built above (TEA takes the build tree's
# library when --with-tcl names a build tree), not one under /opt/expect.
grep -e "-L$TSRC/unix " Makefile > /dev/null ||
  { echo "Expect's Makefile does not link with the Tcl of $TSRC/unix:"; grep -e '-ltcl' Makefile || true; exit 1; }
echo "PTY: this build undefines HAVE_PTYM, HAVE_PTYTRAP and STTY_READS_STDOUT on the compile line:"
echo "PTY: /dev/ptmx, grantpt, unlockpt, ptsname; ptem, ldterm and ttcompat pushed on the slave; /usr/bin/stty reading stdin"
echo "== expect make: $(date)"
# CPPFLAGS comes after DEFS on the compile line, so its -U and -D win.
"$MAKE" -j1 binaries \
  CPPFLAGS='-UHAVE_PTYM -UHAVE_PTYTRAP -USTTY_READS_STDOUT -USTTY_BIN -DSTTY_BIN=\"/usr/bin/stty\"' \
  TCL_STATIC_LIBS="$TSRC/unix/libtclstub8.6.a $TCLLIBS" \
  > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
echo "== expect make done: $(date)"
[ -f expect ] || { echo "Expect's make left no $SRC/expect"; tail -n 20 make.out; exit 1; }
sh /sd/xfer/tools/make-implicit.sh make.out ||
  { echo "the compile of Expect calls a function with a 64-bit argument or result without a declaration"; exit 1; }
echo "the link of expect:"
grep -e '-o expect ' make.out || true
# No library search path went into either program.
eq "$("$PERL" -ne 'print if /-Wl,\S*\+[bs]\b/' "$TSRC/unix/make.out" make.out | wc -l | tr -d ' ')" "0" \
  "lines of the two make logs with -Wl,+s or -Wl,+b"
# The pty code that was compiled, read from the program. perl reads it:
# HP's strings prints chance bytes of code.
binhas() {
  "$PERL" -e 'my ($f, $s) = @ARGV; open my $h, "<", $f or die "$f: $!\n"; binmode $h; local $/; my $d = <$h>; my ($n, $i) = (0, 0); while (($i = index($d, $s, $i)) >= 0) { $n++; $i++; } print "$n\n";' "$1" "$2"
}
[ "$(binhas expect /dev/ptmx)" != 0 ] || { echo "the string /dev/ptmx is not in expect: the STREAMS pty code was not compiled"; exit 1; }
eq "$(binhas expect /dev/ptym/)" "0" "times /dev/ptym/ is in expect (HP's old ptys)"
[ "$(binhas expect /usr/bin/stty)" != 0 ] || { echo "the string /usr/bin/stty is not in expect"; exit 1; }
eq "$(binhas expect /usr/local/bin/stty)" "0" "times /usr/local/bin/stty is in expect"
[ "$(binhas expect '%s %s < %s')" != 0 ] || { echo "the stty command line of pty_stty() is not the one that reads stdin"; exit 1; }
eq "$(binhas expect '%s %s > %s')" "0" "times the stty command line for a stty that reads stdout is in expect"
syms=$(/usr/ccs/bin/nm expect) || { echo "nm could not read expect"; exit 1; }
[ -n "$syms" ] || { echo "nm printed nothing for expect"; exit 1; }
eq "$(echo "$syms" | grep -c 'exp_wait_for_slave_open' || true)" "0" "symbols of the HAVE_PTYTRAP code in expect"
echo "PTY: expect holds /dev/ptmx and /usr/bin/stty, and neither /dev/ptym nor the TIOCTRAP code"

# ---- Stage. By hand for the programs, the scripts and the pages; Tcl's
# own install targets for its script library (they write below
# $(INSTALL_ROOT)$(TCL_LIBRARY) and nowhere else, and delete nothing).
umask 022
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/expect"
cp "$SRC/expect" "$P/bin/expect"
cp "$TSRC/unix/tclsh" "$P/bin/tclsh8.6"
chmod 755 "$P/bin/expect" "$P/bin/tclsh8.6"
cd "$TSRC/unix"
"$MAKE" -j1 install-libraries install-tzdata install-msgs INSTALL_ROOT="$STAGE" \
  > install.out 2>&1 || { tail -n 30 install.out; exit 1; }
for f in lib/tcl8.6/init.tcl lib/tcl8.6/tclIndex lib/tcl8.6/clock.tcl \
    lib/tcl8.6/encoding/cp1252.enc lib/tcl8.6/tzdata/Europe/Berlin \
    lib/tcl8.6/msgs/de.msg; do
  [ -f "$P/$f" ] || { echo "the install step left no $P/$f"; tail -n 20 install.out; exit 1; }
done
eq "$(ls "$P"/lib/tcl8/8.5/msgcat-*.tm | wc -l | tr -d ' ')" "1" "msgcat modules in the stage"
cd "$T"
# The two example scripts. They start with "exec tclsh" and "package
# require Expect", and this depot has no Expect package for tclsh to
# load: expect itself runs them (it provides the package). Line 4 is
# rewritten to the form Expect's fixline1 writes.
for s in unbuffer autoexpect; do
  eq "$(sed -n 4p "$SRC/example/$s")" 'exec tclsh "$0" ${1+"$@"}' "line 4 of example/$s"
  "$PERL" -pe 's{^exec tclsh "\$0" (.*)$}{exec /opt/expect/bin/expect -- "\$0" $1} if $. == 4' \
    "$SRC/example/$s" > "$P/bin/$s"
  chmod 755 "$P/bin/$s"
  eq "$(sed -n 4p "$P/bin/$s")" 'exec /opt/expect/bin/expect -- "$0" ${1+"$@"}' "line 4 of the staged $s"
  cp "$T/$s.1" "$P/share/man/man1/$s.1"
done
cp "$T/expect.1" "$P/share/man/man1/expect.1"
cp "$T/tclsh.1" "$P/share/man/man1/tclsh.1"
cp "$SRC/license.terms" "$P/share/doc/expect/license.terms.expect"
cp "$TSRC/license.terms" "$P/share/doc/expect/license.terms.tcl"
cp "$SRC/README" "$P/share/doc/expect/README.expect"
chmod 644 "$P"/share/man/man1/*.1 "$P"/share/doc/expect/*
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "files with a setuid or setgid bit"
# Not stripped: the gates read the symbols.

echo "== smoke test: $(date)"
# The manual pages as they are staged.
manpages "$P/share/man/man1"
# Both programs load libraries of HP-UX and nothing else.
for b in expect tclsh8.6; do
  /usr/ccs/bin/odump -sllibloadlist "$P/bin/$b" | grep -E '^ +[1-9][0-9]* ' > loadlist.txt || true
  cat loadlist.txt
  if [ ! -s loadlist.txt ]; then
    echo "SMOKE FAIL: odump lists no library for $P/bin/$b"
    exit 1
  fi
  eq "$(grep -v -c -E '[ 	]/usr/lib/[^/ 	]+$' loadlist.txt || true)" "0" "libraries in the load list of $b from outside /usr/lib"
done

words() {
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = "" unless defined $_; print join(" ", split), "\n"' < "$1"
}
# One run of a staged program through run.pl (HOME and TMPDIR in the
# scratch directory, TCL_LIBRARY the script library of the stage, an end
# after 120 seconds): "tty" or "nosess", what the run is, the command.
# stdout goes to out.txt and the messages to err.txt; both are shown.
run() {
  mode=$1
  what=$2
  shift 2
  rc=0
  "$PERL" "$RUN" "$mode" "$T" "$P/lib/tcl8.6" "$@" > out.txt 2> err.txt < /dev/null || rc=$?
  cat out.txt
  cat err.txt
  if [ "$rc" != 0 ]; then
    for f in dialogue.log noctty.log; do
      [ ! -f "$f" ] || cat "$f"
    done
    echo "SMOKE FAIL: $what: exit status $rc"
    exit 1
  fi
}
# The lines a test script printed: no FAIL, the PASS lines it has, and its
# last line.
tally() {
  eq "$(grep -c '^FAIL ' out.txt || true)" "0" "FAIL lines of $1"
  eq "$(grep -c '^PASS ' out.txt || true)" "$2" "PASS lines of $1"
  eq "$(grep -c '^DONE fails=0$' out.txt || true)" "1" "DONE lines of $1"
}
# After a run: every child the script wrote down is gone.
children_gone() {
  [ -f pids.txt ] || { echo "SMOKE FAIL: $1 wrote no pids.txt"; exit 1; }
  for p in $(cat pids.txt); do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 25 ]; do
      sleep 1
      n=$((n + 1))
    done
    if kill -0 "$p" 2> /dev/null; then
      echo "SMOKE FAIL: $1: its child process $p is still running"
      exit 1
    fi
  done
  cp /dev/null pids.txt
}

# 1. The versions.
run tty "expect -v" "$P/bin/expect" -v
eq "$(words out.txt)" "expect version 5.45.4" "what expect -v prints"

# 2. tclsh, with the script library of the stage: the patch level,
#    integers past 64 bits, clock with a zone file of the tzdata, format,
#    regexp, encodings (one read from a file), a file, exec, and one TCP
#    echo on 127.0.0.1 inside the one tclsh. 34 checks.
run tty "tclsh8.6 smoke.tcl" "$P/bin/tclsh8.6" /sd/xfer/recipes/expect-smoke.tcl "$T"
tally smoke.tcl 34
# Without TCL_LIBRARY. The compiled-in place is /opt/expect/lib/tcl8.6
# (smoke.tcl checked that). Before the depot is installed there is no such
# directory and Tcl finds the stage beside the program; with an older
# depot installed it finds that one's library.
printf '%s\n' 'puts [info library]' > lib.tcl
rc=0
"$PERL" "$RUN" tty "$T" - "$P/bin/tclsh8.6" "$T/lib.tcl" > out.txt 2> err.txt < /dev/null || rc=$?
cat out.txt
cat err.txt
eq "$rc" "0" "exit status of tclsh8.6 without TCL_LIBRARY"
lib=$(words out.txt)
case "$lib" in
  /opt/expect/lib/tcl8.6) echo "without TCL_LIBRARY: the installed library $lib" ;;
  */opt/expect/lib/tcl8.6) echo "without TCL_LIBRARY: the library of the stage, beside the program: $lib" ;;
  *) echo "SMOKE FAIL: without TCL_LIBRARY tclsh8.6 found [$lib]"; exit 1 ;;
esac

# 3. expect on ptys: cat on a pty (the line comes back from the terminal
#    and from cat), stty -echo and echo on the terminal of the child,
#    close and wait, exit status 7 in wait, expect -re captures, the
#    timeout branch, autoexpect, and log_file. 18 checks.
run tty "expect pty.exp" "$P/bin/expect" /sd/xfer/recipes/expect-pty.exp "$T" "$P/bin/autoexpect"
tally pty.exp 18
children_gone pty.exp
[ -f auto.exp ] || { echo "SMOKE FAIL: autoexpect wrote no auto.exp"; exit 1; }
# Information: the script autoexpect wrote, run by expect.
rc=0
"$PERL" "$RUN" tty "$T" "$P/lib/tcl8.6" "$P/bin/expect" -f "$T/auto.exp" > out.txt 2> err.txt < /dev/null || rc=$?
cat out.txt
cat err.txt
echo "replay of the script autoexpect wrote: exit status $rc (information)"

# 4. expect with no controlling terminal (setsid, stdin from /dev/null):
#    the child has one, '#' and '@' are plain characters on its pty, and
#    ^C interrupts it. 5 checks.
run nosess "expect noctty.exp" "$P/bin/expect" /sd/xfer/recipes/expect-noctty.exp "$T"
tally noctty.exp 5
children_gone noctty.exp

# 5. unbuffer, run by expect as its first lines do it once installed: the
#    output of the command, and its exit status.
run tty "unbuffer echo" "$P/bin/expect" -- "$P/bin/unbuffer" /usr/bin/echo unbuffered-MARK
eq "$(words out.txt)" "unbuffered-MARK" "what unbuffer passes on"
rc=0
"$PERL" "$RUN" tty "$T" "$P/lib/tcl8.6" "$P/bin/expect" -- "$P/bin/unbuffer" \
  /usr/bin/sh -c 'echo out-MARK; exit 5' > out.txt 2> err.txt < /dev/null || rc=$?
cat out.txt
cat err.txt
eq "$rc" "5" "exit status unbuffer hands on"
eq "$(words out.txt)" "out-MARK" "what unbuffer passes on before exit 5"

# 6. At a terminal: expect in a pane of 80 by 24 of a tmux server of its
#    own. The pty of a child gets the size of the pane, interact hands
#    the keys to cat and cat's answers to the pane, and ^D ends it. The
#    tmux of the stage gives its panes a controlling terminal; the tmux
#    3.8a that was published first does not, and with that one pane.exp
#    says so and this check is not made.
#    The shell of the pane gets the scratch directory as its home and for
#    its history, and TMOUT: left alone at its prompt it ends after ten
#    minutes, and the server ends with its last pane.
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t n
}
HOME="$T" HISTFILE="$T/sh_history" TMOUT=600 \
  "$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T" ||
  { echo "SMOKE FAIL: tmux did not start a server on $T/tmux.sock"; exit 1; }
TP=$("$TM" -S "$T/tmux.sock" display-message -p -t n '#{pid}' 2> /dev/null || true)
echo "the tmux server of the terminal check: process [$TP]"
sleep 2
# The command is in a file and what is typed is short: a shell in a pane on
# this host gets 253 characters of a typed line and drops the rest
# (tools/typed-line.sh), and this command is longer than that.
cat > go.sh << EOF
$PERL $RUN tty $T $P/lib/tcl8.6 $P/bin/expect /sd/xfer/recipes/expect-pane.exp $T
echo pane-exit-\$?
EOF
"$TM" -S "$T/tmux.sock" send-keys -t n "sh $T/go.sh" Enter
i=0
while ! pane | grep -E '^(PANE-ready|PANE-no-ctty|pane-exit-[0-9])' > /dev/null; do
  i=$((i + 1))
  if [ $i -gt 40 ]; then
    echo "SMOKE FAIL: expect did not start in the pane; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
if pane | grep '^PANE-ready' > /dev/null; then
  # The marker is printed just before interact takes the terminal.
  sleep 2
  "$TM" -S "$T/tmux.sock" send-keys -t n 'typed in pane' Enter
  i=0
  while [ "$(pane | grep -c 'typed in pane' || true)" -lt 2 ]; do
    i=$((i + 1))
    if [ $i -gt 30 ]; then
      echo "SMOKE FAIL: the line typed into the pane did not come back twice (echo, cat); the screen:"
      pane || true
      exit 1
    fi
    sleep 1
  done
  "$TM" -S "$T/tmux.sock" send-keys -t n C-d
fi
i=0
while ! pane | grep '^pane-exit-[0-9]' > /dev/null; do
  i=$((i + 1))
  if [ $i -gt 40 ]; then
    echo "SMOKE FAIL: expect did not end in the pane; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
pane > screen.txt
cat screen.txt
"$TM" -S "$T/tmux.sock" kill-server
# The server is gone: nothing answers on its socket, and its process, when
# tmux named it, has ended.
i=0
while "$TM" -S "$T/tmux.sock" has-session -t n > /dev/null 2>&1; do
  i=$((i + 1))
  if [ $i -gt 15 ]; then
    echo "SMOKE FAIL: the tmux server of the terminal check still answers after kill-server"
    exit 1
  fi
  sleep 1
done
case "$TP" in
  ''|*[!0-9]*) echo "tmux did not name the process of its server; only the socket was asked" ;;
  *)
    i=0
    while kill -0 "$TP" 2> /dev/null; do
      i=$((i + 1))
      if [ $i -gt 15 ]; then
        echo "SMOKE FAIL: the tmux server of the terminal check, process $TP, is still running"
        exit 1
      fi
      sleep 1
    done
    ;;
esac
eq "$(grep -c '^pane-exit-0$' screen.txt || true)" "1" "exit status 0 of expect in the pane"
[ -f pane.txt ] || { echo "SMOKE FAIL: pane.exp wrote no pane.txt"; exit 1; }
cat pane.txt
eq "$(tail -n 1 pane.txt)" "end" "last line of pane.txt"
if grep '^ctty 1$' pane.txt > /dev/null; then
  size=$(grep '^size ' pane.txt || true)
  set -- $size
  eq "$#" "5" "words in the size line of pane.txt"
  [ "$2" -gt 0 ] && [ "$3" -gt 0 ] || { echo "SMOKE FAIL: the pane has no size: $size"; exit 1; }
  eq "$4 $5" "$2 $3" "rows and columns of the child's pty against those of the pane"
  eq "$(grep -c '^interact returned$' pane.txt || true)" "1" "interact returned after ^D"
  eq "$(grep -c '^wait 0$' pane.txt || true)" "1" "exit status 0 of cat after ^D"
  echo "terminal check: made with $TM"
else
  if [ "$TM" = /build/pkg/tmux-3.8a/opt/tmux/bin/tmux ]; then
    echo "SMOKE FAIL: the pane of the staged tmux gave expect no controlling terminal"
    exit 1
  fi
  echo "terminal check: NOT MADE, the panes of $TM have no controlling terminal"
fi
children_gone pane.exp

for f in tclsh.in tclsh.1 expect.in expect.1 unbuffer.1 autoexpect.1 man.err man.txt \
    probe.c probe probe.out probe.txt c99fmt.txt defs.txt \
    loadlist.txt out.txt err.txt lib.tcl pids.txt dialogue.log \
    noctty.log auto.exp go.sh pane.txt screen.txt tmux.sock sh_history .sh_history; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# 64-bit file offsets: no 32-bit pread or pwrite.
sh /sd/xfer/tools/depot-pread.sh "$P"
# As reports. printf: the sources were scanned before the build, and this
# one reads the output of strings, which can hold chance matches. Names:
# the two scripts start expect by its full path.
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
echo "depot-printf.sh: exit $rc (a report; read the lines above against the scan of the sources)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-printf.sh did not look at the depot"
  exit 1
fi
sh /sd/xfer/tools/depot-names.sh "$P" || echo "depot-names.sh: exit $? (a report)"

cp /sd/xfer/recipes/expect.psf "$PSF"
for cs in expect.configure expect.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/expect-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/expect-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/expect-build.status
trap - EXIT
