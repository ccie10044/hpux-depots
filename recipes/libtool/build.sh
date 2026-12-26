#!/usr/bin/sh
# recipes/libtool/build.sh: GNU Libtool 2.6.2 for HP-UX 11.11 (PA-RISC,
# 32-bit SOM), built with GCC 9.5.0. One depot, "libtool", under
# /opt/libtool:
#
#   bin/libtool, bin/libtoolize      linked into /usr/local/bin
#   share/man/man1                   libtool.1, libtoolize.1, linked into
#                                    /usr/local/man/man1
#   share/aclocal                    libtool.m4 ltargz.m4 ltdl.m4
#                                    ltoptions.m4 ltsugar.m4 ltversion.m4
#                                    lt~obsolete.m4
#   share/libtool/build-aux          ltmain.sh and the six scripts
#                                    libtoolize copies beside it
#   share/libtool                    the libltdl sources of "libtoolize --ltdl"
#   lib, include                     libltdl: libltdl.a, libltdl.sl.10.6
#                                    (internal name libltdl.sl.10), libltdl.la,
#                                    ltdl.h and three headers under libltdl/
#   share/info                       libtool.info and its two parts, as the
#                                    release has them
#   share/doc/libtool                COPYING, COPYING.LIB, AUTHORS, NEWS,
#                                    README, THANKS, README.hpux
#
# Run four times on the build host, on 2026-12-26 (queue jobs 292, 294,
# 296 and 299); the third built the depot, in 101 seconds, and the fourth
# built it again with the paragraph of README.hpux about the files HP's
# sh leaves in /var/tmp. The first stopped
# at the tools the libtool script records: /opt/gcc95 is a link to
# /build/opt/gcc95 on that host, and gcc reports its directories with the
# link followed (see "GCCLINK" below). The second packaged the depot and
# stopped at the listing check after it, which looked for a blank behind
# a file name where swlist prints a tab. It was written as a draft before
# those runs; every place that depends on the host prints what it found
# before it judges it.
#
# What was decided, and why.
#
# 1. The tools the installed libtool starts. bin/libtool is a shell script
#    that configure fills with the names of the compiler and the binutils,
#    and it starts them from there on every later host. Each one has to be
#    a full path that stays: HP's under /usr/bin and /usr/ccs/bin, or
#    /opt/gcc95. So:
#      CC, CXX          /opt/gcc95/bin/gcc and g++, given
#      AR RANLIB STRIP  /usr/ccs/bin/ar, /usr/bin/ranlib, /usr/ccs/bin/strip,
#                       given (configure would write the bare names)
#      FILECMD, MAGIC_CMD   /usr/bin/file, given. libtool.m4 makes
#                       file_magic_cmd of FILECMD for hpux11 (line 3768) and
#                       would leave MAGIC_CMD at the bare name "file" (line
#                       243); ltmain.sh starts file_magic_cmd only.
#      LD               asked of gcc by configure (gcc -print-prog-name=ld);
#                       GCC 9.5 was built --with-ld=/usr/ccs/bin/ld
#      NM               found by configure: HP's nm with -p. It is not
#                       given, because a given NM loses the -p
#      SED GREP EGREP FGREP   HP's /usr/bin/sed and /usr/bin/grep, found by
#                       configure's own tests in a PATH that has no GNU sed
#                       or grep in it. Every recipe here that built with a
#                       bundled libtool ran it with HP's sed and grep; the
#                       depot then needs no gsed or ggrep depot beside it;
#                       and no line of ltmain.sh, libtoolize or the files
#                       libtoolize edits is longer than 750 bytes.
#      SHELL            /usr/bin/sh, by CONFIG_SHELL
#    After configure "libtool --config" is printed and recipes/libtool/
#    helper.pl goes through it: a tool that is not a full path to a file
#    that exists, or a line that names /build/, stops the build. Another
#    sed or grep than HP's stops it too.
#    PATH has no /usr/local/pa20_32/bin in it (the other GCC 9.5 recipes
#    put it first): configure would find the GNU objdump there, and the
#    gcc of 4.6.1 for the Objective-C probe. GCC 9.5 was built
#    --with-as=/usr/local/pa20_32/bin/as and should not need PATH for it;
#    the first compile below says, and puts the directory at the END of
#    PATH when it does.
#
# 2. HP's sed and the version stamp. The Makefile asks build-aux/
#    git-version-gen for the version and cuts it with $(SED); the script
#    prints the version without a newline, and HP's sed prints nothing for
#    a last line without one. The empty answer would make make rewrite
#    m4/ltversion.m4 and then call aclocal and automake, which this host
#    does not have. Every make below is given
#    git_version_gen="echo 2.6.2", the only use of that variable.
#
# 3. dd. configure looks for a working dd (libtool.m4, _LT_PATH_DD) and
#    the libtool it writes then starts "dd bs=4096 count=1" to read the
#    head of a file (func_ltwrapper_script_p: in the execute, install,
#    clean and uninstall modes). No dd is started here, by rule. The two
#    answers are given to configure, ac_cv_path_lt_DD=no and
#    lt_cv_truncate_bin="/usr/bin/sed -e 4q", which is what configure
#    itself takes on a host without a working dd (libtool.m4:3674). The
#    owner may want the default back: take the two words off the configure
#    line.
#
# 4. Shared and static. The installed libtool builds both kinds of library
#    (configure's default; --disable-shared would write
#    build_libtool_libs=no into bin/libtool, and every package built with
#    it would get archives only). What libtool.m4 says for hpux11 with gcc
#    and HP's ld: .sl, sunos-style names (libfoo.sl.1.0 with the internal
#    name libfoo.sl.1 for -version-info 1:0:0), -fPIC, "gcc -shared -Wl,+h
#    -Wl,<name> -Wl,+b -Wl,<libdir>", chmod 555 after install, nothing to
#    do in --finish. The smoke test builds, installs, links and runs such
#    a library; no recipe has linked a shared library through libtool on
#    this host before.
#
# 5. libltdl is in the depot, static and shared, with its headers, and its
#    sources are under share/libtool for libtoolize --ltdl. Nothing in the
#    depot loads the shared library. It is linked with -static-libgcc
#    (LDFLAGS), so that it loads nothing from /opt/gcc95; its load list
#    has to stay inside /usr/lib. Which loaders it gets (shl_load, dlopen)
#    is configure's answer, compared with recipes/libtool/probe.c, which
#    asks the same questions before configure runs. Nothing is linked into
#    /usr/local/lib or /usr/local/include.
#
# 6. No "make install". The install-data-local rule of the Makefile begins
#    by deleting everything under $(DESTDIR)$(pkgdatadir) with a recursive
#    rm. Five install targets that delete nothing are run with DESTDIR
#    (the two scripts, the library, the headers); the macros, the
#    auxiliary files, the libltdl sources,
#    the pages and the documents are copied here, in the order and with
#    the modes of that rule, and the staged tree is compared with a list.
#    libtool-next-version and its page are left out: nobody asked for it.
#    The make rules for libtool.1, libtoolize.1, libtool.info and notes.txt
#    start help2man and makeinfo only when a page is older than its
#    source; in the archive they are newer. The recipe compares the
#    checksums of the shipped generated files before and after make.
#
# 7. libtoolize has four paths compiled in: prefix=/opt/libtool,
#    pkgauxdir=/opt/libtool/share/libtool/build-aux,
#    pkgltdldir=/opt/libtool/share/libtool and
#    aclocaldir=/opt/libtool/share/aclocal. One variable moves the last
#    three, _lt_pkgdatadir, to <dir>/build-aux, <dir>/libltdl and <dir>/m4:
#    the layout of the source tree, not of an installed one. The smoke
#    test gives the staged libtoolize a directory with three links of
#    those names into the staged tree. The recipe refuses to start when
#    /opt/libtool exists, so that no staged program can read an installed
#    file. libtoolize starts one program that is not in the depot, GNU m4
#    (to read configure.ac), which it takes from M4 or looks for on PATH
#    as gm4, gnum4, m4; it starts no autoconf and no autom4te, except that
#    "libtoolize --help" asks autoconf and automake for their versions.
#
# 8. Languages. CXX is given, so bin/libtool has a CXX section; the build
#    stops when it has none, and the smoke test builds a C++ library with
#    --tag=CXX. F77=no and FC=no (libtool.m4 skips both for "no"), OBJC=no
#    and OBJCXX=no (or configure would write HP's bundled cc into an OBJC
#    section). No gcj, gccgo or windres is on the host.
#
# 9. The package's own tests (tests/testsuite, 187 groups, and the six
#    scripts of gnulib-tests) are not run here and there is no check.sh:
#    the groups that run a configure made with LT_INIT start dd through
#    it, and 70 of them need Automake.
#
# Nothing is patched. libltdl uses no printf format the 11.11 libc lacks
# (checked below), so tools/hpuxc99.c is not linked. Its buffers are sized
# by its own LT_FILENAME_MAX (2048), not by HP's FILENAME_MAX of 14.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/libtool-build.status' EXIT
trap 'exit 143' HUP INT TERM

VER=2.6.2
TARBALL=/sd/xfer/src/libtool-${VER}.tar.xz
TARSUM=2ef1067c16c97db930fd740cc9bc3d3ba9a583804ae5ac42cc3e8719e49e191e
PREFIX=/opt/libtool
SRC=/build/src/libtool-${VER}
STAGE=/build/pkg/libtool-${VER}
DEPOT=/build/depots/libtool-${VER}
PSF=/build/src/libtool.psf
P="$STAGE$PREFIX"
T=/build/tmp/libtool-check.$$
PERL=/opt/perl/bin/perl
GM4=/opt/gm4/bin/m4
MAKE=/opt/gmake/bin/make
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
SH=/usr/bin/sh
GCC=/opt/gcc95/bin/gcc
GXX=/opt/gcc95/bin/g++
# The flags of the build: configure gets them, and the probe of the loader
# is compiled and linked with them before configure runs.
CFL=-O2
LDF=-static-libgcc
R=/sd/xfer/recipes
RUN=$R/libtool-run.pl
HELPER=$R/libtool-helper.pl
MANFIX=$R/libtool-manfix.pl

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# The staged libtoolize has /opt/libtool/share compiled in, and a staged
# libltdl.la names /opt/libtool/lib. With nothing there, libtoolize reads
# only what _lt_pkgdatadir names and libtool takes the staged library.
if [ -d "$PREFIX" ] || [ -h "$PREFIX" ] || [ -f "$PREFIX" ]; then
  echo "REFUSE: $PREFIX exists. The staged libtool and libtoolize would read it; swremove libtool first"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp

# No GNU sed, grep, nm or objdump in this PATH, and no second gcc: see 1.
PATH="/opt/gmake/bin:/usr/bin:/usr/ccs/bin"
export PATH
# What the environment of whoever starts this must not decide.
unset COLUMNS LINES || true
unset CC CXX CPP CXXCPP CFLAGS CXXFLAGS CPPFLAGS LDFLAGS LIBS || true
unset F77 FC FFLAGS FCFLAGS OBJC OBJCXX OBJCFLAGS OBJCXXFLAGS GCJ GCJFLAGS GOC GOFLAGS RC || true
unset AR AR_FLAGS ARFLAGS NM RANLIB STRIP LD AS OBJDUMP DLLTOOL MANIFEST_TOOL FILECMD DD lt_DD || true
unset SED GREP EGREP FGREP AWK M4 LN_S ECHO CP MV RM MKDIR MKDIR_P INSTALL || true
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL MAKE_TERMOUT MAKE_TERMERR || true
unset LIBTOOL LIBTOOLFLAGS LIBTOOLIZE LIBTOOLIZE_OPTIONS _lt_pkgdatadir || true
unset ACLOCAL AUTOMAKE AUTOCONF AUTOHEADER AUTOM4TE AUTORECONF HELP2MAN MAKEINFO || true
unset LT_SYS_LIBRARY_PATH LTDL_LIBRARY_PATH SHLIB_PATH LD_LIBRARY_PATH LPATH LIBRARY_PATH || true
unset C_INCLUDE_PATH CPLUS_INCLUDE_PATH CPATH GCC_EXEC_PREFIX COMPILER_PATH || true
unset ENV CDPATH TESTSUITEFLAGS V DESTDIR || true
CC=$GCC
CXX=$GXX

for f in "$PERL" "$GM4" "$MAKE" "$GAWK" "$XZ" "$GTAR" "$SH" "$CC" "$CXX" \
    /usr/ccs/bin/ld /usr/ccs/bin/ar /usr/ccs/bin/nm /usr/bin/ranlib \
    /usr/ccs/bin/strip /usr/bin/file /usr/bin/ln /usr/bin/sed /usr/bin/grep \
    /usr/bin/env /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in "$TARBALL" "$R/libtool.psf" "$R/libtool.configure" "$R/libtool.unconfigure" \
    "$RUN" "$HELPER" "$MANFIX" "$R/libtool-probe.c" \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-body.pl /sd/xfer/tools/man-scan.pl \
    /sd/xfer/tools/make-implicit.sh /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-libgcc.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-names.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
for n in tbl neqn nroff col cksum awk sed grep find sort cmp diff head tail wc tr \
    cp mv ln rm mkdir rmdir chmod cat ls strings expr basename dirname date; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in "$RUN" "$HELPER" "$MANFIX"; do
  "$PERL" -c "$f" || { echo "REFUSE: perl does not take $f"; exit 1; }
done

# ---------------------------------------------------------------------
# The helpers of the checks.
eq() {
  if [ "$1" != "$2" ]; then
    printf '%s\n' "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
show() {
  "$PERL" -e 'my $n = 0; while (<>) { chomp; print substr($_, 0, 300), "\n"; last if ++$n >= 60 }' "$1"
}
infile() {
  if [ ! -f "$1" ]; then
    echo "SMOKE FAIL: no file $1"
    exit 1
  fi
  "$PERL" -e 'my ($f, $s) = @ARGV; open my $h, "<", $f or exit 2; local $/; my $t = <$h>; $t = "" if !defined $t; exit(index($t, $s) >= 0 ? 0 : 1)' "$1" "$2"
}
has() {
  if ! infile "$1" "$2"; then
    echo "SMOKE FAIL: $3: no [$2] in $1"
    show "$1"
    exit 1
  fi
}
hasnot() {
  if infile "$1" "$2"; then
    echo "SMOKE FAIL: $3: [$2] in $1"
    show "$1"
    exit 1
  fi
}
isfile() {
  if [ ! -f "$1" ]; then
    echo "SMOKE FAIL: $2: no file $1"
    exit 1
  fi
}
same() {
  if ! cmp "$1" "$2"; then
    echo "SMOKE FAIL: $3: $1 and $2 differ"
    exit 1
  fi
}
# The files a check writes outside a directory of its own go to $T/log,
# and every name is written down here when it is made: the cleanup removes
# exactly these.
OUTS=
reg() {
  OUTS="$OUTS $*"
}
# run <seconds> <directory> <name> [NAME=value ...] <program> [argument ...]
# One program through run.pl: a time limit, an environment made from
# nothing with HOME in the scratch directory, and M4 for libtoolize. What
# it printed is $OUT ($T/log/<name>), its exit status RC.
run() {
  run_secs=$1
  run_dir=$2
  OUT="$T/log/$3"
  reg "$3"
  shift 3
  RC=0
  "$PERL" "$RUN" "$run_secs" "$run_dir" "$T/home" "M4=$GM4" "$@" > "$OUT" 2>&1 || RC=$?
}
ok() {
  if [ "$RC" != 0 ]; then
    echo "SMOKE FAIL: $1: exit status $RC"
    show "$OUT"
    exit 1
  fi
}
# lt <what> <directory> <name> <program> [argument ...]: one libtool or
# libtoolize command that has to end with status 0. What it printed is
# shown either way: the commands libtool makes up are what a first run on
# this host is read for.
lt() {
  lt_what=$1
  shift
  run 300 "$@"
  echo "-- $lt_what"
  show "$OUT"
  if [ "$RC" != 0 ]; then
    echo "SMOKE FAIL: $lt_what: exit status $RC"
    exit 1
  fi
}
# loads <program or library> <name>: its load list. odump's own output is
# $T/log/<name>, the paths $T/log/<name>.list. odump's exit status for a
# library that loads nothing is not known, so it is printed and not
# judged; the reader is proved once on a program below.
loads() {
  reg "$2" "$2.list"
  loads_rc=0
  /usr/ccs/bin/odump -sllibloadlist "$1" > "$T/log/$2" 2>&1 || loads_rc=$?
  "$PERL" "$HELPER" loadlist "$T/log/$2" > "$T/log/$2.list" || { echo "SMOKE FAIL: helper.pl loadlist $T/log/$2"; exit 1; }
  echo "-- odump -sllibloadlist $1: exit status $loads_rc; it loads:"
  cat "$T/log/$2.list"
}
# strangers <name> <ERE>: how many libraries of that list do not match.
# LIBC_ONLY is the list of a program that loads no library of its own:
# the libc, and libdld, which the libc of 11.11 brings with it.
LIBC_ONLY='^/usr/lib/(libc|libdld)\.2$'
strangers() {
  if [ ! -f "$T/log/$1.list" ]; then
    echo "no list $1"
  else
    grep -v -c -E -e "$2" "$T/log/$1.list" || true
  fi
}
# gone <directory>: the last step for a directory of the checks.
gone() {
  if ! rmdir "$1"; then
    echo "SMOKE FAIL: the checks left files behind in $1"
    find "$1" -print | head -n 60
    exit 1
  fi
}
# manfmt <page> <prefix of the output files> <program> <phrase>...
# Format a page as man(1) does and look at the result: no line on stderr,
# the last section heading (it is indented, never in column 1), and the
# phrases on the page body that tools/man-body.pl makes of the sheets.
manfmt() {
  cp /dev/null "$2.err"
  tbl -TX "$1" 2>> "$2.err" | neqn 2>> "$2.err" | nroff -man 2>> "$2.err" | col -bx > "$2.txt"
  head -n 20 "$2.err"
  manfmt_n=$(wc -l < "$2.err" | tr -d ' ')
  eq "$manfmt_n" "0" "lines tbl, neqn and nroff complained about in $1"
  if ! grep '^ *SEE ALSO' "$2.txt" > /dev/null; then
    echo "SMOKE FAIL: the formatted $1 has no SEE ALSO heading"
    tail -n 20 "$2.txt"
    exit 1
  fi
  "$PERL" /sd/xfer/tools/man-body.pl < "$2.txt" > "$2.body" || { echo "SMOKE FAIL: man-body.pl on the formatted $1"; exit 1; }
  manfmt_page=$1
  manfmt_body=$2.body
  shift 3
  "$PERL" -e 'local $/; my $t = <STDIN>; $t = "" if !defined $t; $t =~ s/[\s-]+//g; for my $w (@ARGV) { (my $k = $w) =~ s/[\s-]+//g; index($t, $k) >= 0 or die "SMOKE FAIL: the formatted page does not say [$w]\n" }' "$@" < "$manfmt_body" || { echo "SMOKE FAIL: $manfmt_page"; exit 1; }
}

# ---------------------------------------------------------------------
# The archive. cksum is the system's own; sha256 through perl's Digest::SHA.
tarck=$(cksum < "$TARBALL" | awk '{ print $1, $2 }')
eq "$tarck" "406198302 1093564" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  if [ -d "$d" ]; then
    mv "$d" "$d.old.$$"
  fi
done
# Everything the checks write is in a directory of its own, and HOME and
# TMPDIR of the build are in it: root's home is /.
mkdir -p "$T"
mkdir "$T/home" "$T/tmp" "$T/log"
chmod 700 "$T/home" "$T/tmp" "$T/log"
HOME="$T/home"
TMPDIR="$T/tmp"
export HOME TMPDIR

# In two steps: a pipeline would hide a failure of xz.
"$XZ" -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in libtoolize.in build-aux/ltmain.sh build-aux/ltmain.in \
    build-aux/inline-source build-aux/extract-trace build-aux/funclib.sh \
    build-aux/options-parser build-aux/git-version-gen .version .tarball-version \
    m4/libtool.m4 m4/ltdl.m4 m4/ltversion.m4 libltdl/ltdl.c libltdl/ltdl.h \
    libltdl/configure libltdl/Makefile.in libltdl/COPYING.LIB \
    doc/libtool.1 doc/libtoolize.1 doc/libtool.info doc/libtool.info-1 \
    doc/libtool.info-2 doc/notes.txt COPYING AUTHORS NEWS README THANKS; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC: no $f"
    exit 1
  fi
done
ulimit -c 0

# The cheap steps that nobody has seen on this host come before configure.
#
# ---------------------------------------------------------------------
# a. The compilers, with this PATH.
echo "== compilers: $(date)"
CK="$T/cc-check-directory"
mkdir "$CK"
cd "$CK"
cat > hello-compiler-check.c <<'EOF'
#include <stdio.h>
int
main (void)
{
  printf ("compiler=works\n");
  return 0;
}
EOF
cat > hello-cxx-check.cpp <<'EOF'
#include <cstdio>
class Shape { public: virtual ~Shape () {} virtual int sides () const = 0; };
class Square : public Shape { public: int sides () const { return 4; } };
int
main ()
{
  Shape *s = new Square;
  std::printf ("cxx=works %d\n", s->sides ());
  delete s;
  return 0;
}
EOF
rc=0
"$CC" -O2 -o hello-compiler-check hello-compiler-check.c > cc.out 2>&1 || rc=$?
if [ "$rc" != 0 ]; then
  cat cc.out
  echo "note: $CC does not compile with PATH=$PATH; trying with /usr/local/pa20_32/bin at the end of PATH"
  PATH="$PATH:/usr/local/pa20_32/bin"
  export PATH
  rm -f "${CK:?}/hello-compiler-check"
  "$CC" -O2 -o hello-compiler-check hello-compiler-check.c > cc.out 2>&1 || {
    cat cc.out
    echo "FAIL: $CC does not compile and link a C program"
    exit 1
  }
fi
echo "PATH of the build: $PATH"
cat cc.out
"$CXX" -O2 -o hello-cxx-check hello-cxx-check.cpp > cxx.out 2>&1 || {
  cat cxx.out
  echo "FAIL: $CXX does not compile and link a C++ program"
  exit 1
}
cat cxx.out
run 60 "$CK" hello-c.txt "$CK/hello-compiler-check"
ok "the C program of the compiler check"
hello=$(cat "$OUT")
eq "$hello" "compiler=works" "output of the C program of the compiler check"
run 60 "$CK" hello-cxx.txt "$CK/hello-cxx-check"
ok "the C++ program of the compiler check"
hello=$(cat "$OUT")
eq "$hello" "cxx=works 4" "output of the C++ program of the compiler check"
# The load list reader, proved on a program whose list is known to hold
# the libc.
loads "$CK/hello-compiler-check" hello-c.loads
n=$(grep -c '/usr/lib/libc\.2$' "$T/log/hello-c.loads.list" || true)
if [ "$n" != 1 ]; then
  echo "FAIL: the load list of a C program does not show /usr/lib/libc.2 once (got $n): odump or helper.pl reads it wrongly"
  show "$T/log/hello-c.loads"
  exit 1
fi
# What a C++ program of g++ loads, for the reader of the log: libstdc++
# from /opt/gcc95 or nothing but the libc.
loads "$CK/hello-cxx-check" hello-cxx.loads
# run.pl, proved once: names set here must not reach the program.
rc=0
LIBTOOLIZE_OPTIONS=--force SED=/no/such/sed RM=/no/such/rm M4=/no/such/m4 SHLIB_PATH=/no/such LTDL_LIBRARY_PATH=/no/such _lt_pkgdatadir=/no/such ENV=/no/such "$PERL" "$RUN" 10 "$CK" "$T/home" /usr/bin/env > "$T/log/env.txt" || rc=$?
reg env.txt
if [ "$rc" != 0 ]; then
  echo "FAIL: run.pl with /usr/bin/env: exit status $rc"
  exit 1
fi
pat='^(LIBTOOLIZE_OPTIONS|SED|RM|SHLIB_PATH|LTDL_LIBRARY_PATH|_lt_pkgdatadir|ENV|M4)='
n=$(grep -c -E -e "$pat" "$T/log/env.txt" || true)
if [ "$n" != 0 ]; then
  echo "FAIL: run.pl lets $n names through that it must not"
  cat "$T/log/env.txt"
  exit 1
fi
n=$(grep -c "^HOME=$T/home\$" "$T/log/env.txt" || true)
eq "$n" "1" "HOME in the environment run.pl makes"

# ---------------------------------------------------------------------
# b. The loader. recipes/libtool/probe.c asks what ltdl.m4 will ask, and
# then loads a library made here with each family of calls.
echo "== probe: $(date)"
PB="$T/probe-of-the-loader"
mkdir "$PB"
cd "$PB"
cp "$R/libtool-probe.c" probe.c
cp /dev/null links.txt
for fn in shl_load shl_findsym shl_unload dlopen dlsym dlclose dlerror; do
  for lib in none dld dl; do
    if [ "$lib" = none ]; then
      l=
    else
      l="-l$lib"
    fi
    rc=0
    "$CC" $CFL $LDF "-DPROBE_FUNC=$fn" -o "link-test-$fn-$lib" probe.c $l > link-test.out 2>&1 || rc=$?
    if [ "$rc" = 0 ]; then
      echo "$fn $lib yes" >> links.txt
    else
      echo "$fn $lib no" >> links.txt
    fi
    # HP's ld can leave an output file behind after a failed link.
    rm -f "${PB:?}/link-test-$fn-$lib"
  done
done
echo "-- which function links with which library (none: no library named):"
cat links.txt
links() {
  if grep "^$1 $2 yes\$" links.txt > /dev/null; then
    echo yes
  else
    echo no
  fi
}
SHL_NONE=$(links shl_load none)
SHL_DLD=$(links shl_load dld)
DL_NONE=$(links dlopen none)
DL_DLD=$(links dlopen dld)
DL_DL=$(links dlopen dl)
defs=
libs=
if [ "$SHL_NONE" = yes ]; then
  defs="$defs -DHAVE_SHL"
elif [ "$SHL_DLD" = yes ]; then
  defs="$defs -DHAVE_SHL"
  libs="-ldld"
fi
if [ "$DL_NONE" = yes ]; then
  defs="$defs -DHAVE_DL"
elif [ "$DL_DLD" = yes ]; then
  defs="$defs -DHAVE_DL"
  libs="-ldld"
elif [ "$DL_DL" = yes ]; then
  defs="$defs -DHAVE_DL"
  libs="$libs -ldl"
fi
cat > probe-module-with-a-long-name.c <<'EOF'
int
probe_answer (void)
{
  return 42;
}
EOF
# The library the probe loads is linked the way libltdl will be: gcc
# -shared with -static-libgcc. A second one without it is only listed, to
# show what a plain "gcc -shared" library loads on this host.
"$CC" $CFL -fPIC -shared $LDF -o probe-module-with-a-long-name.sl probe-module-with-a-long-name.c > module.out 2>&1 || {
  cat module.out
  echo "FAIL: $CC -fPIC -shared $LDF does not link a shared library"
  exit 1
}
cat module.out
loads "$PB/probe-module-with-a-long-name.sl" probe-module.loads
n=$(strangers probe-module.loads '^/usr/lib/')
eq "$n" "0" "libraries from outside /usr/lib in the load list of a gcc -shared $LDF library"
rc=0
"$CC" $CFL -fPIC -shared -o probe-module-shared-libgcc.sl probe-module-with-a-long-name.c > module2.out 2>&1 || rc=$?
cat module2.out
if [ "$rc" = 0 ]; then
  loads "$PB/probe-module-shared-libgcc.sl" probe-module2.loads
else
  echo "note: $CC -fPIC -shared without $LDF: exit status $rc"
fi
if [ -n "$defs" ]; then
  "$CC" $CFL $LDF $defs -o probe probe.c $libs > probe-cc.out 2>&1 || {
    cat probe-cc.out
    echo "FAIL: probe.c does not compile with [$defs] and [$libs]"
    exit 1
  }
  cat probe-cc.out
  run 60 "$PB" probe.txt "$PB/probe" "$PB/probe-module-with-a-long-name.sl"
  cat "$OUT"
  ok "the probe of the loader"
  if ! grep '^probe=done$' "$OUT" > /dev/null; then
    echo "FAIL: the probe did not reach its last line"
    exit 1
  fi
  case "$defs" in
  *HAVE_SHL*)
    if ! grep '^shl_answer=42$' "$OUT" > /dev/null; then
      echo "FAIL: shl_load, shl_findsym and a call into the library did not give 42"
      exit 1
    fi
    ;;
  esac
  case "$defs" in
  *HAVE_DL*)
    if ! grep '^dl_answer=42$' "$OUT" > /dev/null; then
      echo "FAIL: dlopen, dlsym and a call into the library did not give 42"
      exit 1
    fi
    ;;
  esac
else
  echo "note: neither shl_load nor dlopen links; libltdl will have no loader for a file"
fi

# ---------------------------------------------------------------------
# c. The manual pages, through HP's tbl, neqn and nroff. The pages are in
# the release (help2man wrote them); see recipes/libtool/manfix.pl for
# what is taken out. "When reporting a bug" on both pages shows the
# machine of the release's maker; README.hpux says so.
echo "== manual pages: $(date)"
cd "$SRC"
for n in libtool libtoolize; do
  reg "man-$n.fix" "man-$n.1" "man-$n.err" "man-$n.txt" "man-$n.body"
  "$PERL" "$MANFIX" "doc/$n.1" > "$T/log/man-$n.fix" || { echo "FAIL: manfix.pl on doc/$n.1"; exit 1; }
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/log/man-$n.fix" > "$T/log/man-$n.1" || { echo "FAIL: man-hpux.pl on doc/$n.1"; exit 1; }
done
# libtool.1: "libtool \- Provide generalized library-building support
# services" (line 4) and the last sentence of both pages.
manfmt "$T/log/man-libtool.1" "$T/log/man-libtool" libtool \
  'Provide generalized library-building support services' \
  'Report bugs to <bug-libtool@gnu.org>' \
  'should give you access to the complete manual'
manfmt "$T/log/man-libtoolize.1" "$T/log/man-libtoolize" libtoolize \
  'Prepare a package to use libtool' \
  'Written by Gary V. Vaughan' \
  'should give you access to the complete manual'

# ---------------------------------------------------------------------
# d. The sources: no printf format that the 11.11 libc cannot print, in
# anything libltdl compiles.
pat='%[-+ #0-9.*]*[jtz][diouxX]|%[-+ #0-9.*]*lc'
n=$(cat libltdl/*.c libltdl/loaders/*.c libltdl/libltdl/*.h | grep -c -E -e "$pat" || true)
if [ "$n" != 0 ]; then
  echo "FAIL: $n lines of libltdl hold a printf format with j, t, z or lc; the 11.11 libc does not print those"
  cat libltdl/*.c libltdl/loaders/*.c libltdl/libltdl/*.h | grep -E -e "$pat" | head -n 20
  exit 1
fi

# The generated files of the release. make must not write any of them
# again: that would be aclocal, automake, autoconf, help2man or makeinfo
# at work, and this host has none of them.
SHIPPED="configure aclocal.m4 Makefile.in config-h.in m4/ltversion.m4 build-aux/ltmain.sh doc/libtool.1 doc/libtoolize.1 doc/libtool.info doc/libtool.info-1 doc/libtool.info-2 doc/notes.txt doc/version.texi doc/stamp-vti libltdl/Makefile.in libltdl/aclocal.m4 libltdl/configure libltdl/config-h.in"
reg shipped.before shipped.after
cksum $SHIPPED > "$T/log/shipped.before"
# unchanged <make output>...: after a make, the release's generated files
# are what they were, and no "missing" script spoke.
unchanged() {
  if grep -E "is missing on your system|missing'? +(aclocal|automake|autoconf|autoheader|autom4te|makeinfo|help2man)" "$@"; then
    echo "FAIL: make started a tool this host does not have (above)"
    exit 1
  fi
  cksum $SHIPPED > "$T/log/shipped.after"
  if ! cmp "$T/log/shipped.before" "$T/log/shipped.after"; then
    diff "$T/log/shipped.before" "$T/log/shipped.after" || true
    echo "FAIL: make wrote a generated file of the release again"
    exit 1
  fi
}

# ---------------------------------------------------------------------
echo "== configure: $(date)"
CONFIG_SHELL=$SH
M4=$GM4
AWK=$GAWK
export CONFIG_SHELL M4 AWK
"$SH" ./configure --prefix="$PREFIX" \
    --enable-shared --enable-static --enable-ltdl-install \
    CC="$CC" CXX="$CXX" CFLAGS="$CFL" CXXFLAGS="$CFL" LDFLAGS="$LDF" \
    F77=no FC=no OBJC=no OBJCXX=no \
    AR=/usr/ccs/bin/ar RANLIB=/usr/bin/ranlib STRIP=/usr/ccs/bin/strip \
    FILECMD=/usr/bin/file MAGIC_CMD=/usr/bin/file M4="$GM4" AWK="$GAWK" \
    ac_cv_path_lt_DD=no "lt_cv_truncate_bin=/usr/bin/sed -e 4q" \
    < /dev/null > configure.out 2>&1 || {
  tail -n 40 configure.out
  echo "FAIL: configure (the whole output is $SRC/configure.out, the log $SRC/config.log)"
  exit 1
}
echo "== configure done: $(date)"
grep -E 'checking (host system type|for a sed|for grep|for egrep|for fgrep|for ld used by|for BSD- or MS-compatible name lister|the name lister|the maximum length of command line|command to parse|for a working dd|how to truncate|how to hardcode|whether the .* linker .* supports shared|dynamic linker characteristics|whether to build (shared|static)|for shl_load|for dlopen|for library containing dlopen|whether a program can dlopen itself|for GNU M4)' configure.out || true
# dd was not looked for and not started: both answers were given.
has configure.out 'checking for a working dd... (cached) no' "the given answer for dd"
has configure.out 'checking how to truncate binary pipes... (cached) /usr/bin/sed -e 4q' "the given answer for the truncating command"
# libltdl links its loaders in through libtool's -dlpreopen, which reads
# nm's output with the command configure tests here.
if grep 'checking command to parse' configure.out | grep 'failed$' > /dev/null; then
  echo "FAIL: configure could not make a command that reads the output of nm; libltdl gets no loader without it"
  exit 1
fi

# The libtool script, before anything is compiled with it.
"$MAKE" -j1 V=1 git_version_gen="echo $VER" libtool < /dev/null > make-libtool.out 2>&1 || {
  tail -n 40 make-libtool.out
  echo "FAIL: make libtool"
  exit 1
}
isfile "$SRC/libtool" "the libtool script of configure"
# gcc prints its own directories with every link in them followed. On a
# host where /opt/gcc95 is a link (this one: to /build/opt/gcc95, /opt
# being full) the libtool script then records the directory behind the
# link in three values: sys_lib_search_path_spec, and
# compiler_lib_search_dirs and compiler_lib_search_path of the CXX
# section. The depot is for /opt/gcc95, wherever that leads on the host
# it is installed on, so the name is written back here, before anything
# is compiled with the script. The first run of this recipe (queue job
# 292) stopped at cfgcheck below for the first of the three.
GCCLINK=/opt/gcc95
GCCREAL=$(cd "$GCCLINK" && /usr/bin/pwd)
echo "the compiler directory $GCCLINK is $GCCREAL"
case "$GCCREAL" in
  /*) ;;
  *) echo "FAIL: /usr/bin/pwd in $GCCLINK printed no full path: $GCCREAL"; exit 1 ;;
esac
if [ "$GCCREAL" != "$GCCLINK" ]; then
  n=$(grep -c -e "$GCCREAL" "$SRC/libtool" || true)
  echo "lines of the libtool script that name $GCCREAL: $n"
  grep -e "$GCCREAL" "$SRC/libtool" | cut -c1-60 || true
  export GCCLINK GCCREAL
  "$PERL" -pe 's/\Q$ENV{GCCREAL}\E/$ENV{GCCLINK}/g' "$SRC/libtool" > "$SRC/libtool.mapped" || {
    echo "FAIL: perl could not rewrite $SRC/libtool"
    exit 1
  }
  eq "$(grep -c -e "$GCCREAL" "$SRC/libtool.mapped" || true)" "0" "lines of the rewritten libtool script that still name $GCCREAL"
  eq "$(grep -c '' "$SRC/libtool.mapped")" "$(grep -c '' "$SRC/libtool")" "lines of the rewritten libtool script, against the script of configure"
  # cp onto the script keeps its mode.
  cp "$SRC/libtool.mapped" "$SRC/libtool"
  rm -f "${SRC:?}/libtool.mapped"
fi
first=$(head -n 1 "$SRC/libtool")
eq "$first" "#! /usr/bin/sh" "first line of the libtool script"
CFG="$T/log/config.txt"
run 120 "$SRC" config.txt "$SRC/libtool" --config
ok "libtool --config"
echo "-- the tools libtool recorded:"
rc=0
"$PERL" "$HELPER" cfgcheck "$CFG" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: libtool records a tool that is not a full path to a file on this host, or a path under /build (above)"
  exit 1
fi
cfg() {
  "$PERL" "$HELPER" cfgget "$CFG" "$1" || echo "(not in the output of --config)"
}
# NM is HP's nm with -p, as the head of this file says. PATH ends with
# /usr/local/pa20_32/bin, where configure could find another nm when HP's
# failed its test, and cfgcheck would let that path pass.
nmv=$(cfg NM)
case "$nmv" in
  "/usr/bin/nm -p"*|"/usr/ccs/bin/nm -p"*) ;;
  *) echo "FAIL: NM in libtool --config is not HP's nm with -p: $nmv"; exit 1 ;;
esac
for n in host build SHELL LTCC LTCFLAGS CC LD NM AR AR_FLAGS lt_ar_flags RANLIB STRIP SED GREP EGREP FGREP \
    LN_S FILECMD MAGIC_CMD lt_truncate_bin objext libext shrext_cmds exeext objdir max_cmd_len \
    build_libtool_libs build_old_libs pic_flag wl version_type need_lib_prefix need_version \
    library_names_spec soname_spec shlibpath_var shlibpath_overrides_runpath \
    hardcode_into_libs hardcode_action hardcode_direct hardcode_direct_absolute hardcode_minus_L \
    hardcode_libdir_flag_spec archive_cmds postinstall_cmds finish_cmds finish_eval \
    deplibs_check_method sys_lib_search_path_spec sys_lib_dlsearch_path_spec \
    global_symbol_pipe fast_install install_override_mode; do
  v=$(cfg "$n")
  # printf, not echo: the values hold backslashes, and HP's echo reads
  # \n and \c in what it prints.
  printf '%s\n' "config: $n=[$v]"
done
# The decisions of this recipe, read back. HP's sed and grep (1), no dd
# (3), both kinds of library (4).
v=$(cfg SED)
eq "$v" "/usr/bin/sed" "the sed libtool recorded"
v=$(cfg GREP)
eq "$v" "/usr/bin/grep" "the grep libtool recorded"
for n in EGREP FGREP; do
  v=$(cfg "$n")
  case "$v" in
  "/usr/bin/grep -E"|"/usr/bin/grep -F"|/usr/bin/egrep|/usr/bin/fgrep) ;;
  *)
    printf '%s\n' "FAIL: libtool recorded $n=[$v], not HP's grep"
    exit 1
    ;;
  esac
done
v=$(cfg SHELL)
eq "$v" "/usr/bin/sh" "the shell libtool recorded"
# configure may put an option behind the compiler (-std=...); the program
# has to be the one that was given.
v=$(cfg LTCC)
case "$v" in
"$CC"|"$CC "*) ;;
*)
  printf '%s\n' "FAIL: libtool recorded LTCC=[$v], want $CC"
  exit 1
  ;;
esac
v=$(cfg AR)
eq "$v" "/usr/ccs/bin/ar" "the ar libtool recorded"
v=$(cfg lt_truncate_bin)
eq "$v" "/usr/bin/sed -e 4q" "the command libtool reads the head of a file with"
v=$(cfg build_libtool_libs)
eq "$v" "yes" "build_libtool_libs (shared libraries)"
v=$(cfg build_old_libs)
eq "$v" "yes" "build_old_libs (static libraries)"
v=$(cfg shrext_cmds)
eq "$v" ".sl" "the suffix of a shared library"
v=$(cfg libext)
eq "$v" "a" "the suffix of an archive"
v=$(cfg objdir)
eq "$v" ".libs" "the directory libtool builds in"
v=$(cfg max_cmd_len)
case "$v" in
""|*[!0-9]*)
  echo "FAIL: max_cmd_len is [$v], not a number"
  exit 1
  ;;
esac
# libtool.m4 has no hpux case for it: "getconf ARG_MAX" (2048000 here),
# a quarter off.
if [ "$v" != 1536000 ]; then
  echo "note: max_cmd_len is $v; 1536000 was expected from getconf ARG_MAX"
fi
# The C++ section (8).
CFGX="$T/log/config-cxx.txt"
run 120 "$SRC" config-cxx.txt "$SRC/libtool" --tag=CXX --config
ok "libtool --tag=CXX --config"
v=$("$PERL" "$HELPER" cfgtag "$CFGX" CXX CC) || v="(no CXX section)"
case "$v" in
"$CXX"|"$CXX "*) ;;
*)
  printf '%s\n' "FAIL: the CXX section of libtool has CC=[$v], want $CXX. Without the section configure gave up on the C++ compiler: see config.log"
  exit 1
  ;;
esac
echo "-- the tools of the CXX section:"
rc=0
"$PERL" "$HELPER" cfgcheck "$CFGX" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: the CXX section of libtool records a tool that is not a full path to a file on this host (above)"
  exit 1
fi
for n in CC LD archive_cmds predep_objects postdep_objects predeps postdeps compiler_lib_search_path hardcode_action; do
  v=$("$PERL" "$HELPER" cfgtag "$CFGX" CXX "$n") || v="(not in the CXX section)"
  printf '%s\n' "config CXX: $n=[$v]"
done
# config.status writes a section for each of nine tags, whatever configure
# found (configure:44020, available_tags). Only CXX has a compiler here:
# F77, FC, OBJC and OBJCXX were given as "no", and the host has no gccgo,
# gcj, windres or ml64.
for t in CXX OBJC OBJCXX ML64 F77 FC GO GCJ RC; do
  rc=0
  v=$("$PERL" "$HELPER" cfgtag "$SRC/libtool" "$t" CC) || rc=$?
  printf '%s\n' "tag $t: CC=[$v] (helper.pl: exit $rc; 3 is no such section, or no CC in it)"
  case "$v" in
  ""|no|false|:) ;;
  *)
    if [ "$t" != CXX ]; then
      printf '%s\n' "note: the $t section of libtool names a compiler, [$v]; this recipe tests the CC and CXX tags only"
    fi
    ;;
  esac
done
# What the script names under /opt besides the compiler: each is a depot
# the installed libtool would need.
grep -n '/opt/' "$SRC/libtool" | grep -v '/opt/gcc95' | head -n 20 || true

# configure's answers for libltdl, beside the probe's.
cache() {
  "$PERL" "$HELPER" cfgget config.log "$1" || echo "(not set)"
}
C_SHL=$(cache ac_cv_func_shl_load)
C_SHL_DLD=$(cache ac_cv_lib_dld_shl_load)
C_DL=$(cache ac_cv_search_dlopen)
LOADERS=$(grep '^LT_DLLOADERS = ' Makefile || true)
printf '%s\n' "configure: ac_cv_func_shl_load=[$C_SHL] ac_cv_lib_dld_shl_load=[$C_SHL_DLD] ac_cv_search_dlopen=[$C_DL]"
printf '%s\n' "configure: $LOADERS"
grep -E '^(LIBADD_DL|LIBADD_DLOPEN|LIBADD_SHL_LOAD|LIBADD_DLD_LINK|LT_DLPREOPEN) = ' Makefile || true
v=$(cache lt_cv_dlopen)
echo "configure: lt_cv_dlopen=[$v]"
v=$(cache lt_cv_dlopen_self)
echo "configure: lt_cv_dlopen_self=[$v]"
echo "probe: shl_load links with no library [$SHL_NONE], with -ldld [$SHL_DLD]; dlopen with no library [$DL_NONE], with -ldld [$DL_DLD], with -ldl [$DL_DL]"
if [ "$C_SHL" != "$SHL_NONE" ]; then
  echo "FAIL: configure says shl_load links with no library: [$C_SHL]; the probe says [$SHL_NONE]"
  exit 1
fi
case "$LOADERS" in
*shl_load.la*) L_SHL=yes ;;
*) L_SHL=no ;;
esac
case "$LOADERS" in
*dlopen.la*) L_DL=yes ;;
*) L_DL=no ;;
esac
if [ "$SHL_NONE" = yes ] || [ "$SHL_DLD" = yes ]; then
  eq "$L_SHL" "yes" "libltdl's shl_load loader, which the probe says can be linked"
else
  eq "$L_SHL" "no" "libltdl's shl_load loader, which the probe says cannot be linked"
fi
if [ "$DL_NONE" = yes ]; then
  eq "$L_DL" "yes" "libltdl's dlopen loader, which the probe says links with no library"
  eq "$C_DL" "none required" "configure's library for dlopen"
fi
if [ "$L_SHL" = no ] && [ "$L_DL" = no ]; then
  echo "FAIL: libltdl would be built with no loader for a file"
  exit 1
fi

# ---------------------------------------------------------------------
echo "== make: $(date)"
"$MAKE" -j1 V=1 git_version_gen="echo $VER" all < /dev/null > make.out 2>&1 || {
  tail -n 40 make.out
  echo "FAIL: make (the whole output is $SRC/make.out)"
  exit 1
}
echo "== make done: $(date)"
n=$(grep -c 'warning:' make.out || true)
echo "warnings in make.out: $n"
grep 'warning:' make.out | head -n 40 || true
sh /sd/xfer/tools/make-implicit.sh make.out || {
  echo "FAIL: the compile calls a function with a 64-bit argument or result without a declaration"
  exit 1
}
# Nothing of the release was made again (see 2 and 6).
unchanged make.out make-libtool.out
# The shared libltdl was linked with the flag of 5, the internal name
# libltdl.sl.10 and the run path /opt/libtool/lib (libtool.m4, hpux11 with
# gcc: '$CC -shared $pic_flag $wl+h $wl$soname $wl+b $wl$install_libdir').
grep -e '-shared ' make.out | grep 'libltdl\.sl\.10\.6' || true
n=$(grep -e '-shared ' make.out | grep -e "$LDF" | grep -c 'libltdl\.sl\.10\.6' || true)
if [ "$n" = 0 ]; then
  echo "FAIL: no link line of libltdl.sl.10.6 in make.out with -shared and $LDF"
  exit 1
fi
has make.out '-Wl,libltdl.sl.10 ' "the internal name on the link line of libltdl"
has make.out "-Wl,$PREFIX/lib " "the run path on the link line of libltdl"
for f in libtool libtoolize libltdl/libltdl.la libltdl/.libs/libltdl.a libltdl/.libs/libltdl.sl.10.6; do
  isfile "$SRC/$f" "what make has to leave"
done

# ---------------------------------------------------------------------
# Staging (6). Five targets of the Makefile that copy and delete nothing,
# then the rest by hand.
echo "== stage: $(date)"
umask 022
"$MAKE" -j1 V=1 git_version_gen="echo $VER" DESTDIR="$STAGE" bin_SCRIPTS=libtool \
    install-binSCRIPTS install-libLTLIBRARIES install-scripts-local \
    install-includeHEADERS install-ltdlincludeHEADERS < /dev/null > install.out 2>&1 || {
  tail -n 40 install.out
  echo "FAIL: the install targets"
  exit 1
}
cat install.out
# install-scripts-local depends on libltdl/Makefile.in, which has a rule
# that calls automake.
unchanged install.out
mkdir -p "$P/share/aclocal" "$P/share/libtool/build-aux" "$P/share/libtool/libltdl" \
    "$P/share/libtool/loaders" "$P/share/man/man1" "$P/share/info" "$P/share/doc/libtool"
# pkgmacro_files.
for f in libtool.m4 ltargz.m4 ltdl.m4 ltoptions.m4 ltsugar.m4 ltversion.m4 'lt~obsolete.m4'; do
  cp "m4/$f" "$P/share/aclocal/$f"
  chmod 644 "$P/share/aclocal/$f"
done
# pkgaux_scripts (installed as programs) and ltmain.sh (as data).
for f in compile config.guess config.sub depcomp install-sh missing; do
  cp "build-aux/$f" "$P/share/libtool/build-aux/$f"
  chmod 755 "$P/share/libtool/build-aux/$f"
done
cp build-aux/ltmain.sh "$P/share/libtool/build-aux/ltmain.sh"
chmod 644 "$P/share/libtool/build-aux/ltmain.sh"
# pkgltdl_files, in the Makefile's order and with the times of the release:
# configure, aclocal.m4, Makefile.in and config-h.in have to stay newer
# than what they are made from, here and in a project they are copied to.
LTDLFILES="COPYING.LIB Makefile.am README configure.ac aclocal.m4 Makefile.in config-h.in configure libltdl/lt__alloc.h libltdl/lt__argz_.h libltdl/lt__dirent.h libltdl/lt__glibc.h libltdl/lt__private.h libltdl/lt__strl.h libltdl/lt_dlloader.h libltdl/lt_error.h libltdl/lt_system.h libltdl/slist.h loaders/dld_link.c loaders/dlopen.c loaders/dyld.c loaders/load_add_on.c loaders/loadlibrary.c loaders/preopen.c loaders/shl_load.c lt__alloc.c lt__argz.c lt__dirent.c lt__strl.c lt_dlloader.c lt_error.c ltdl.c ltdl.h ltdl.mk slist.c"
for f in $LTDLFILES; do
  cp -p "libltdl/$f" "$P/share/libtool/$f"
  chmod 644 "$P/share/libtool/$f"
done
chmod 755 "$P/share/libtool/configure"
# The pages are the two files that were formatted before configure.
for n in libtool libtoolize; do
  cp "$T/log/man-$n.1" "$P/share/man/man1/$n.1"
  chmod 644 "$P/share/man/man1/$n.1"
  same "$T/log/man-$n.1" "$P/share/man/man1/$n.1" "the staged manual page"
done
# The info manual as the release has it; no install-info, no dir file.
for f in libtool.info libtool.info-1 libtool.info-2; do
  cp "doc/$f" "$P/share/info/$f"
  chmod 644 "$P/share/info/$f"
  same "doc/$f" "$P/share/info/$f" "the info manual"
done
for f in COPYING AUTHORS NEWS README THANKS; do
  cp "$f" "$P/share/doc/libtool/$f"
  chmod 644 "$P/share/doc/libtool/$f"
done
cp libltdl/COPYING.LIB "$P/share/doc/libtool/COPYING.LIB"
chmod 644 "$P/share/doc/libtool/COPYING.LIB"

cat > "$P/share/doc/libtool/README.hpux" <<EOF
GNU Libtool ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

Built from https://ftp.gnu.org/gnu/libtool/libtool-${VER}.tar.xz with
GCC 9.5.0 by recipes/libtool/build.sh of the hpux-depots repository.
No source file is patched.

What is here

  bin/libtool, bin/libtoolize    linked into /usr/local/bin
  share/man/man1                 libtool.1 and libtoolize.1, linked into
                                 /usr/local/man/man1
  share/aclocal                  libtool.m4 ltargz.m4 ltdl.m4 ltoptions.m4
                                 ltsugar.m4 ltversion.m4 lt~obsolete.m4
  share/libtool/build-aux        ltmain.sh and the scripts libtoolize copies
  share/libtool                  the libltdl sources of "libtoolize --ltdl"
  lib, include                   libltdl: libltdl.a, libltdl.sl.10.6
                                 (internal name libltdl.sl.10), libltdl.la,
                                 ltdl.h and include/libltdl
  share/info                     the manual, libtool.info and two parts

libtool

  bin/libtool is configured for /opt/gcc95/bin/gcc and g++ (tags CC and
  CXX) with HP's ld, ar, nm, ranlib, strip, sed and grep, and builds
  shared (.sl) and static libraries. The gcc95 depot has to be installed
  to compile with it. The tools it starts are listed at the end of this
  file, as "libtool --config" printed them when the depot was built.

  A package that brings its own ltmain.sh and libtool.m4 does not use
  this one. This one is for a package that is set up from its sources,
  with libtoolize and Autoconf.

  libtool reads the head of a file with "/usr/bin/sed -e 4q" where it
  would use dd on other hosts (the execute, install, clean and uninstall
  modes ask whether a file is one of its wrapper scripts).

  HP's /usr/bin/sh keeps the here-documents of a script's functions in
  files /var/tmp/sh<process id>.<number> and removes them when it ends.
  "libtool --mode=install" of a library ends by starting libtool again
  in the same process, for --finish, and the files of the first shell
  stay behind: fifteen small files in /var/tmp for every library that
  is installed this way. They are not used again and can be removed.

libtoolize

  libtoolize reads configure.ac with GNU m4. It takes the program from
  the variable M4, or looks on PATH for gm4, gnum4 and m4:

      M4=/opt/gm4/bin/m4; export M4

  HP's /usr/bin/m4 is not GNU m4. libtoolize copies from
  /opt/libtool/share/libtool and /opt/libtool/share/aclocal.

  aclocal of Automake finds the macros with -I /opt/libtool/share/aclocal
  or through a dirlist file of its own. Automake was not installed on the
  host when this depot was built, and no configure made with these
  macros was run by the build.

libltdl

  Compile with -I/opt/libtool/include and link /opt/libtool/lib/libltdl.la
  through libtool, or -L/opt/libtool/lib -lltdl. HP's ld takes libltdl.sl
  before libltdl.a; name the archive by its path to link it statically.
  The shared library is linked with the static libgcc. Nothing is linked
  into /usr/local/lib or /usr/local/include.

The manual pages

  The section "When reporting a bug" on both pages shows the machine the
  release was made on (x86_64-pc-linux-gnu, gcc -std=gnu23). What this
  libtool is configured for is printed by "libtool --help-all" and
  "libtool --config".

Not in the depot

  libtool-next-version, a helper for choosing -version-info, and its page.
  The package's test suite was not run.

Recorded by "libtool --config"

EOF
for n in host SHELL LTCC CC LD NM AR RANLIB STRIP SED GREP EGREP FGREP FILECMD MAGIC_CMD \
    lt_truncate_bin max_cmd_len shrext_cmds build_libtool_libs build_old_libs; do
  v=$(cfg "$n")
  printf '%s\n' "  $n=$v" >> "$P/share/doc/libtool/README.hpux"
done
v=$("$PERL" "$HELPER" cfgtag "$CFGX" CXX CC) || v="(none)"
printf '%s\n' "  CC of the CXX tag=$v" >> "$P/share/doc/libtool/README.hpux"
chmod 644 "$P/share/doc/libtool/README.hpux"

# The staged tree, name by name.
reg expected.raw expected.txt staged.raw staged.txt
cat > "$T/log/expected.raw" <<'EOF'
bin/libtool
bin/libtoolize
include/libltdl/lt_dlloader.h
include/libltdl/lt_error.h
include/libltdl/lt_system.h
include/ltdl.h
lib/libltdl.a
lib/libltdl.la
lib/libltdl.sl
lib/libltdl.sl.10
lib/libltdl.sl.10.6
share/aclocal/libtool.m4
share/aclocal/ltargz.m4
share/aclocal/ltdl.m4
share/aclocal/ltoptions.m4
share/aclocal/ltsugar.m4
share/aclocal/ltversion.m4
share/aclocal/lt~obsolete.m4
share/doc/libtool/AUTHORS
share/doc/libtool/COPYING
share/doc/libtool/COPYING.LIB
share/doc/libtool/NEWS
share/doc/libtool/README
share/doc/libtool/README.hpux
share/doc/libtool/THANKS
share/info/libtool.info
share/info/libtool.info-1
share/info/libtool.info-2
share/libtool/COPYING.LIB
share/libtool/Makefile.am
share/libtool/Makefile.in
share/libtool/README
share/libtool/aclocal.m4
share/libtool/build-aux/compile
share/libtool/build-aux/config.guess
share/libtool/build-aux/config.sub
share/libtool/build-aux/depcomp
share/libtool/build-aux/install-sh
share/libtool/build-aux/ltmain.sh
share/libtool/build-aux/missing
share/libtool/config-h.in
share/libtool/configure
share/libtool/configure.ac
share/libtool/libltdl/lt__alloc.h
share/libtool/libltdl/lt__argz_.h
share/libtool/libltdl/lt__dirent.h
share/libtool/libltdl/lt__glibc.h
share/libtool/libltdl/lt__private.h
share/libtool/libltdl/lt__strl.h
share/libtool/libltdl/lt_dlloader.h
share/libtool/libltdl/lt_error.h
share/libtool/libltdl/lt_system.h
share/libtool/libltdl/slist.h
share/libtool/loaders/dld_link.c
share/libtool/loaders/dlopen.c
share/libtool/loaders/dyld.c
share/libtool/loaders/load_add_on.c
share/libtool/loaders/loadlibrary.c
share/libtool/loaders/preopen.c
share/libtool/loaders/shl_load.c
share/libtool/lt__alloc.c
share/libtool/lt__argz.c
share/libtool/lt__dirent.c
share/libtool/lt__strl.c
share/libtool/lt_dlloader.c
share/libtool/lt_error.c
share/libtool/ltdl.c
share/libtool/ltdl.h
share/libtool/ltdl.mk
share/libtool/slist.c
share/man/man1/libtool.1
share/man/man1/libtoolize.1
EOF
LC_ALL=C sort "$T/log/expected.raw" > "$T/log/expected.txt"
cd "$P"
find . \( -type f -o -type l \) -print > "$T/log/staged.raw"
cd "$SRC"
sed 's|^\./||' "$T/log/staged.raw" | LC_ALL=C sort > "$T/log/staged.txt"
if ! cmp "$T/log/expected.txt" "$T/log/staged.txt"; then
  diff "$T/log/expected.txt" "$T/log/staged.txt" || true
  echo "FAIL: the staged tree is not the list of this recipe (lines with < are missing, lines with > are not on the list)"
  exit 1
fi
n=$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')
eq "$n" "0" "setuid or setgid files in the staged tree"

# The two scripts. bin/libtool is the script configure wrote; bin/libtoolize
# is build-aux/inline-source's work, with the four files it reads at its
# top written into it. Neither may name the build tree.
same "$SRC/libtool" "$P/bin/libtool" "the staged libtool"
for n in libtool libtoolize; do
  if [ ! -x "$P/bin/$n" ]; then
    echo "FAIL: $P/bin/$n is not executable"
    exit 1
  fi
  c=$(grep -c '/build/' "$P/bin/$n" || true)
  if [ "$c" != 0 ]; then
    grep '/build/' "$P/bin/$n" | head -n 10
    echo "FAIL: $P/bin/$n names the build tree in $c lines"
    exit 1
  fi
done
# libtoolize.in begins with "#! /usr/bin/env sh" and the build prints that
# line unchanged: the installed program runs under the first sh of the
# caller's PATH. /usr/bin/env was asked for at the top.
v=$(head -n 1 "$P/bin/libtoolize")
eq "$v" "#! /usr/bin/env sh" "first line of the staged libtoolize"
# The staged libtool is the script that was rewritten above, not one that
# make wrote again from config.status.
if [ "$GCCREAL" != "$GCCLINK" ]; then
  n=$(grep -c -e "$GCCREAL" "$P/bin/libtool" || true)
  eq "$n" "0" "lines of the staged bin/libtool that name $GCCREAL"
fi
# What libtoolize has compiled in (7).
lz() {
  "$PERL" "$HELPER" lavar "$P/bin/libtoolize" "$1" || echo "(not in libtoolize)"
}
for n in prefix datadir pkgauxdir pkgltdldir aclocaldir ltdl_ac_aux_dir pkgaux_files pkgmacro_files; do
  v=$(lz "$n")
  printf '%s\n' "libtoolize: $n=[$v]"
done
# The programs it starts when the environment names no other
# (libtoolize.in:41 to 47, ": ${SED="@SED@"}" and its neighbours).
grep '^: \${[A-Z0-9_]*=' "$P/bin/libtoolize" || true
has "$P/bin/libtoolize" ': ${SED="/usr/bin/sed"}' "the sed libtoolize recorded"
has "$P/bin/libtoolize" ': ${GREP="/usr/bin/grep"}' "the grep libtoolize recorded"
v=$(lz prefix)
eq "$v" "$PREFIX" "prefix in libtoolize"
v=$(lz pkgauxdir)
eq "$v" "$PREFIX/share/libtool/build-aux" "pkgauxdir in libtoolize"
v=$(lz pkgltdldir)
eq "$v" "$PREFIX/share/libtool" "pkgltdldir in libtoolize"
v=$(lz aclocaldir)
eq "$v" "$PREFIX/share/aclocal" "aclocaldir in libtoolize"
# make asked build-aux/extract-trace (GNU m4 at work) for the argument of
# libltdl/configure.ac:44, AC_CONFIG_AUX_DIR([../build-aux]). libtoolize
# --ltdl replaces this text in the files it copies.
v=$(lz ltdl_ac_aux_dir)
eq "$v" "../build-aux" "ltdl_ac_aux_dir in libtoolize"
# Every file on libtoolize's own three lists is staged where it will look.
for f in $(lz pkgaux_files); do
  isfile "$P/share/libtool/build-aux/$f" "a file of libtoolize's pkgaux_files"
done
for f in $(lz pkgmacro_files); do
  isfile "$P/share/aclocal/$f" "a file of libtoolize's pkgmacro_files"
done
for f in $(lz pkgltdl_files); do
  isfile "$P/share/libtool/$f" "a file of libtoolize's pkgltdl_files"
done
same build-aux/ltmain.sh "$P/share/libtool/build-aux/ltmain.sh" "the staged ltmain.sh"

# The library (5). Its names, its links, its internal name and what it loads.
v=$("$PERL" "$HELPER" link "$P/lib/libltdl.sl") || v="(not a link)"
eq "$v" "libltdl.sl.10.6" "what lib/libltdl.sl points at"
v=$("$PERL" "$HELPER" link "$P/lib/libltdl.sl.10") || v="(not a link)"
eq "$v" "libltdl.sl.10.6" "what lib/libltdl.sl.10 points at"
# libtool.m4:2957 and 2959: postinstall_cmds='chmod 555 $lib' and
# install_override_mode=555.
v=$("$PERL" "$HELPER" mode "$P/lib/libltdl.sl.10.6") || v="(no file)"
eq "$v" "555" "the mode of the staged libltdl.sl.10.6"
la() {
  "$PERL" "$HELPER" lavar "$1" "$2" || echo "(not in the file)"
}
for n in dlname library_names old_library dependency_libs installed libdir; do
  v=$(la "$P/lib/libltdl.la" "$n")
  printf '%s\n' "libltdl.la: $n=[$v]"
done
v=$(la "$P/lib/libltdl.la" libdir)
eq "$v" "$PREFIX/lib" "libdir in the staged libltdl.la"
v=$(la "$P/lib/libltdl.la" library_names)
eq "$v" "libltdl.sl.10.6 libltdl.sl.10 libltdl.sl" "library_names in the staged libltdl.la"
v=$(la "$P/lib/libltdl.la" installed)
eq "$v" "yes" "installed in the staged libltdl.la"
c=$(grep -c '/build/' "$P/lib/libltdl.la" || true)
eq "$c" "0" "lines of the staged libltdl.la that name the build tree"
loads "$P/lib/libltdl.sl.10.6" libltdl.loads
n=$(strangers libltdl.loads '^/usr/lib/')
eq "$n" "0" "libraries from outside /usr/lib in the load list of libltdl.sl.10.6"
reg libltdl.strings
strings -a "$P/lib/libltdl.sl.10.6" > "$T/log/libltdl.strings"
n=$(grep -c '/build/' "$T/log/libltdl.strings" || true)
if [ "$n" != 0 ]; then
  grep '/build/' "$T/log/libltdl.strings" | head -n 10
  echo "FAIL: libltdl.sl.10.6 holds $n strings that name the build tree"
  exit 1
fi
# -Wl,+b -Wl,/opt/libtool/lib is on the link line; whether ld keeps the
# path in a library is printed, not judged.
n=$(grep -c "^$PREFIX/lib\$" "$T/log/libltdl.strings" || true)
echo "strings of libltdl.sl.10.6 that are exactly $PREFIX/lib: $n"
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: man-scan.pl: exit status $rc (1: it lists a page above; 2: it read no page)"
  exit 1
fi

# ---------------------------------------------------------------------
# The smoke test: the staged libtool and libtoolize at work.
echo "== smoke test: $(date)"
# Not judged (another shell on the host may be writing its own): the
# here-document files of HP's sh in /var/tmp before the test and after
# it. README.hpux tells the owner about the fifteen that every
# "libtool --mode=install" of a library leaves there; the test installs
# two libraries.
SHDOCS0=$(ls /var/tmp | grep -c '^sh[0-9][0-9]*\.[0-9][0-9]*$' || true)
LT="$P/bin/libtool"
LZ="$P/bin/libtoolize"
W="$T/work-libtool-c-library"
X="$T/work-libtool-cxx-library"
I="$T/inst-tree-for-the-test"
J1="$T/project-libtoolize-copy"
J2="$T/project-libtoolize-ltdl"
D="$T/pkgdata"
mkdir "$W" "$X" "$I" "$I/lib" "$J1" "$J2" "$D"

# real <directory> <name>: the program libtool linked is the file itself,
# not one of its wrapper scripts with the program in .libs.
real() {
  isfile "$1/$2" "the program libtool linked"
  if [ -f "$1/.libs/$2" ] || [ -f "$1/.libs/lt-$2" ]; then
    echo "SMOKE FAIL: libtool wrote a wrapper script for $2 and put the program into .libs"
    exit 1
  fi
}

# 1. The version, the features, the configuration.
# ltmain.in:73, func_version: "$progname $scriptversion", and line 68,
# scriptversion='(GNU @PACKAGE@) @VERSION@'.
run 120 "$T" version-libtool.txt "$LT" --version
ok "libtool --version"
v=$(head -n 1 "$OUT")
eq "$v" "libtool (GNU libtool) $VER" "first line of libtool --version"
# ltmain.sh:2427, func_features: echo "host: $host", then "enable shared
# libraries" and "enable static libraries" when both are built.
run 120 "$T" features.txt "$LT" --features
ok "libtool --features"
cat "$OUT"
if ! grep '^host: hppa.*-hp-hpux11\.11$' "$OUT" > /dev/null; then
  echo "SMOKE FAIL: libtool --features names no hppa host of HP-UX 11.11"
  exit 1
fi
n=$(grep -c '^enable shared libraries$' "$OUT" || true)
eq "$n" "1" "the line [enable shared libraries] of libtool --features"
n=$(grep -c '^enable static libraries$' "$OUT" || true)
eq "$n" "1" "the line [enable static libraries] of libtool --features"
run 120 "$T" config-staged.txt "$LT" --config
ok "libtool --config, staged"
same "$CFG" "$OUT" "what the staged libtool prints for --config and what the built one printed"

# 2. A C library: compile, link, install, finish.
cd "$W"
cat > foo.c <<'EOF'
#include <stdio.h>
int
foo_answer (void)
{
  return 42;
}
void
foo_say (void)
{
  printf ("libfoo says %d\n", foo_answer ());
}
EOF
cat > main.c <<'EOF'
extern void foo_say (void);
int
main (void)
{
  foo_say ();
  return 0;
}
EOF
lt "compile foo.c to foo.lo" "$W" c-compile.txt "$LT" --tag=CC --mode=compile "$CC" -O2 -c foo.c -o foo.lo
# ltmain.sh, func_write_libtool_object: pic_object='.libs/foo.o' and
# non_pic_object='foo.o'.
isfile "$W/foo.lo" "the libtool object"
isfile "$W/.libs/foo.o" "the PIC object"
isfile "$W/foo.o" "the non-PIC object"
v=$(la "$W/foo.lo" pic_object)
eq "$v" ".libs/foo.o" "pic_object in foo.lo"
v=$(la "$W/foo.lo" non_pic_object)
eq "$v" "foo.o" "non_pic_object in foo.lo"
lt "link libfoo.la" "$W" c-link.txt "$LT" --tag=CC --mode=link "$CC" -O2 -o libfoo.la foo.lo -rpath "$I/lib" -version-info 1:0:0
has "$OUT" '-shared' "the link command of libfoo"
has "$OUT" '+h' "the link command of libfoo (the internal name)"
has "$OUT" '+b' "the link command of libfoo (the run path)"
# libtool.m4:2916 and 2952: version_type=sunos, library_names_spec
# '$libname$release$shared_ext$versuffix $libname$release$shared_ext$major
# $libname$shared_ext'; ltmain.sh:9591: versuffix=.$current.$revision.
names=$("$PERL" "$HELPER" names "$W/.libs") || names="(cannot read .libs)"
eq "$names" "foo.o libfoo.a libfoo.la libfoo.lai libfoo.sl libfoo.sl.1 libfoo.sl.1.0" "the files libtool made in .libs"
loads "$W/.libs/libfoo.sl.1.0" libfoo.loads
lt "install libfoo.la with cp" "$W" c-install.txt "$LT" --mode=install cp libfoo.la "$I/lib/libfoo.la"
names=$("$PERL" "$HELPER" names "$I/lib") || names="(cannot read the directory)"
eq "$names" "libfoo.a libfoo.la libfoo.sl libfoo.sl.1 libfoo.sl.1.0" "the files libtool installed"
v=$("$PERL" "$HELPER" link "$I/lib/libfoo.sl") || v="(not a link)"
eq "$v" "libfoo.sl.1.0" "what the installed libfoo.sl points at"
v=$("$PERL" "$HELPER" link "$I/lib/libfoo.sl.1") || v="(not a link)"
eq "$v" "libfoo.sl.1.0" "what the installed libfoo.sl.1 points at"
# libtool.m4:2957: postinstall_cmds='chmod 555 $lib'.
v=$("$PERL" "$HELPER" mode "$I/lib/libfoo.sl.1.0") || v="(no file)"
eq "$v" "555" "the mode of the installed libfoo.sl.1.0"
v=$(la "$I/lib/libfoo.la" dlname)
eq "$v" "libfoo.sl.1" "dlname in the installed libfoo.la"
v=$(la "$I/lib/libfoo.la" library_names)
eq "$v" "libfoo.sl.1.0 libfoo.sl.1 libfoo.sl" "library_names in the installed libfoo.la"
v=$(la "$I/lib/libfoo.la" old_library)
eq "$v" "libfoo.a" "old_library in the installed libfoo.la"
v=$(la "$I/lib/libfoo.la" installed)
eq "$v" "yes" "installed in the installed libfoo.la"
v=$(la "$I/lib/libfoo.la" libdir)
eq "$v" "$I/lib" "libdir in the installed libfoo.la"
# --finish with a directory and no .la file: finish_cmds and finish_eval
# are empty for hpux, so ltmain.sh:4465 and 4484 have nothing to run and
# nothing to say.
lt "finish the directory" "$W" c-finish.txt "$LT" --finish "$I/lib"
v=$(cfg finish_cmds)
v2=$(cfg finish_eval)
if [ -z "$v" ] && [ -z "$v2" ]; then
  n=$(wc -c < "$OUT" | tr -d ' ')
  eq "$n" "0" "bytes libtool --finish printed on a host with no finish command"
else
  printf '%s\n' "note: this libtool has finish_cmds=[$v] finish_eval=[$v2]"
fi

# 3. A program against the installed library.
run 300 "$W" main-cc.txt "$CC" -O2 -c main.c -o main.o
ok "compile main.c"
lt "link prog against the installed libfoo.la" "$W" prog-link.txt "$LT" --tag=CC --mode=link "$CC" -O2 -o prog main.o "$I/lib/libfoo.la"
real "$W" prog
run 60 "$W" prog-run.txt "$W/prog"
ok "the program linked against the installed libfoo"
v=$(cat "$OUT")
eq "$v" "libfoo says 42" "output of the program linked against the installed libfoo"
# It loads the library from where it was installed, and has that
# directory as a string of its own: the run path of -Wl,+b.
loads "$W/prog" prog.loads
n=$(grep -c "^$I/lib/libfoo\.sl" "$T/log/prog.loads.list" || true)
eq "$n" "1" "libfoo from $I/lib in the load list of the program"
reg prog.strings
strings -a "$W/prog" > "$T/log/prog.strings"
n=$(grep -c "^$I/lib\$" "$T/log/prog.strings" || true)
if [ "$n" = 0 ]; then
  echo "SMOKE FAIL: the program does not hold $I/lib as a string: no run path"
  grep 'inst-tree' "$T/log/prog.strings" || true
  exit 1
fi

# 4. The same program, static: -static takes the archive of a library
# that is not installed. It loads the libc and nothing else.
lt "link prog-static with -static" "$W" static-link.txt "$LT" --tag=CC --mode=link "$CC" -O2 -static -o prog-static main.o libfoo.la
real "$W" prog-static
run 60 "$W" static-run.txt "$W/prog-static"
ok "the program linked with -static"
v=$(cat "$OUT")
eq "$v" "libfoo says 42" "output of the program linked with -static"
loads "$W/prog-static" static.loads
n=$(strangers static.loads "$LIBC_ONLY")
eq "$n" "0" "other libraries than libc.2 and libdld.2 in the load list of the static program"

# 5. A module, loaded through the staged libltdl. With -module
# -avoid-version and need_lib_prefix=no the file is mod.sl.
cat > mod.c <<'EOF'
int
mod_answer (void)
{
  return 4242;
}
EOF
cat > usemod.c <<'EOF'
#include <stdio.h>
#include <ltdl.h>

static const char *
why (void)
{
  const char *e = lt_dlerror ();
  return e ? e : "(no message)";
}

int
main (int argc, char **argv)
{
  lt_dlhandle h;
  int (*fn) (void);
  int bad = 0;

  if (argc != 2)
    {
      fprintf (stderr, "usage: usemod <module.la>\n");
      return 2;
    }
  if (lt_dlinit () != 0)
    {
      printf ("lt_dlinit: %s\n", why ());
      return 1;
    }
  h = lt_dlopen (argv[1]);
  if (!h)
    {
      printf ("lt_dlopen: %s\n", why ());
      lt_dlexit ();
      return 1;
    }
  fn = (int (*) (void)) lt_dlsym (h, "mod_answer");
  if (!fn)
    {
      printf ("lt_dlsym: %s\n", why ());
      bad = 1;
    }
  else
    printf ("module says %d\n", fn ());
  if (lt_dlclose (h) != 0)
    {
      printf ("lt_dlclose: %s\n", why ());
      bad = 1;
    }
  if (lt_dlexit () != 0)
    {
      printf ("lt_dlexit: %s\n", why ());
      bad = 1;
    }
  return bad;
}
EOF
lt "compile mod.c to mod.lo" "$W" mod-compile.txt "$LT" --tag=CC --mode=compile "$CC" -O2 -c mod.c -o mod.lo
lt "link mod.la as a module" "$W" mod-link.txt "$LT" --tag=CC --mode=link "$CC" -O2 -module -avoid-version -o mod.la mod.lo -rpath "$I/lib"
isfile "$W/.libs/mod.sl" "the module"
isfile "$W/.libs/mod.a" "the archive of the module"
v=$(la "$W/mod.la" dlname)
eq "$v" "mod.sl" "dlname in mod.la"
v=$(la "$W/mod.la" library_names)
printf '%s\n' "mod.la: library_names=[$v]"
run 300 "$W" usemod-cc.txt "$CC" -O2 "-I$P/include" -c usemod.c -o usemod.o
ok "compile usemod.c with the staged ltdl.h"
# The staged libltdl.la says libdir=/opt/libtool/lib, where nothing is:
# ltmain.sh:8572 warns "library ... was moved." and links the staged file.
lt "link usemod-shared against the staged libltdl.la" "$W" usemod-shared-link.txt "$LT" --tag=CC --mode=link "$CC" -O2 -o usemod-shared usemod.o "$P/lib/libltdl.la"
real "$W" usemod-shared
loads "$W/usemod-shared" usemod-shared.loads
n=$(grep -c "^$P/lib/libltdl\.sl" "$T/log/usemod-shared.loads.list" || true)
eq "$n" "1" "the staged libltdl in the load list of usemod-shared"
run 60 "$W" usemod-shared-run.txt "$W/usemod-shared" "$W/mod.la"
cat "$OUT"
ok "a module loaded through the shared libltdl"
v=$(cat "$OUT")
eq "$v" "module says 4242" "output of the program that loads mod.la through the shared libltdl"
lt "link usemod-static with -static-libtool-libs" "$W" usemod-static-link.txt "$LT" --tag=CC --mode=link "$CC" -O2 -static-libtool-libs -o usemod-static usemod.o "$P/lib/libltdl.la"
real "$W" usemod-static
loads "$W/usemod-static" usemod-static.loads
# What the check means: the program loads no libltdl and nothing from
# outside /usr/lib. When the loader probe found dlopen() only with -ldl,
# libltdl.la names that library, and a libdl of /usr/lib is then in the
# list of a program that works.
n=$(strangers usemod-static.loads '^/usr/lib/')
eq "$n" "0" "libraries outside /usr/lib in the load list of usemod-static"
n=$(grep -c libltdl "$T/log/usemod-static.loads.list" || true)
eq "$n" "0" "libltdl lines in the load list of usemod-static"
run 60 "$W" usemod-static-run.txt "$W/usemod-static" "$W/mod.la"
cat "$OUT"
ok "a module loaded through the static libltdl"
v=$(cat "$OUT")
eq "$v" "module says 4242" "output of the program that loads mod.la through the static libltdl"

# 6. C++ (8): a library with a virtual function, new and delete, built,
# installed and used with --tag=CXX. -version-info 2:1:0 gives .2.1.
cd "$X"
cat > cxxlib.cpp <<'EOF'
class Shape { public: virtual ~Shape () {} virtual int sides () const = 0; };
class Square : public Shape { public: int sides () const { return 4; } };
int
cxx_sides ()
{
  Shape *s = new Square;
  int n = s->sides ();
  delete s;
  return n;
}
EOF
cat > cxxmain.cpp <<'EOF'
#include <cstdio>
extern int cxx_sides ();
int
main ()
{
  std::printf ("libcxxfoo says %d\n", cxx_sides ());
  return 0;
}
EOF
lt "compile cxxlib.cpp to cxxlib.lo" "$X" cxx-compile.txt "$LT" --tag=CXX --mode=compile "$CXX" -O2 -c cxxlib.cpp -o cxxlib.lo
lt "link libcxxfoo.la" "$X" cxx-link.txt "$LT" --tag=CXX --mode=link "$CXX" -O2 -o libcxxfoo.la cxxlib.lo -rpath "$I/lib" -version-info 2:1:0
names=$("$PERL" "$HELPER" names "$X/.libs") || names="(cannot read .libs)"
eq "$names" "cxxlib.o libcxxfoo.a libcxxfoo.la libcxxfoo.lai libcxxfoo.sl libcxxfoo.sl.2 libcxxfoo.sl.2.1" "the files libtool made in .libs for the C++ library"
loads "$X/.libs/libcxxfoo.sl.2.1" libcxxfoo.loads
lt "install libcxxfoo.la with cp" "$X" cxx-install.txt "$LT" --mode=install cp libcxxfoo.la "$I/lib/libcxxfoo.la"
for f in libcxxfoo.a libcxxfoo.la libcxxfoo.sl libcxxfoo.sl.2 libcxxfoo.sl.2.1; do
  if [ ! -f "$I/lib/$f" ]; then
    echo "SMOKE FAIL: libtool did not install $I/lib/$f"
    ls -l "$I/lib"
    exit 1
  fi
done
run 300 "$X" cxxmain-cc.txt "$CXX" -O2 -c cxxmain.cpp -o cxxmain.o
ok "compile cxxmain.cpp"
lt "link cxxprog against the installed libcxxfoo.la" "$X" cxxprog-link.txt "$LT" --tag=CXX --mode=link "$CXX" -O2 -o cxxprog cxxmain.o "$I/lib/libcxxfoo.la"
real "$X" cxxprog
run 60 "$X" cxxprog-run.txt "$X/cxxprog"
cat "$OUT"
ok "the C++ program linked against the installed libcxxfoo"
v=$(cat "$OUT")
eq "$v" "libcxxfoo says 4" "output of the C++ program"
loads "$X/cxxprog" cxxprog.loads
n=$(grep -c "^$I/lib/libcxxfoo\.sl" "$T/log/cxxprog.loads.list" || true)
eq "$n" "1" "libcxxfoo from $I/lib in the load list of the C++ program"
pat="^(/usr/lib/|/opt/gcc95/|$I/lib/)"
n=$(strangers cxxprog.loads "$pat")
eq "$n" "0" "libraries from anywhere but /usr/lib, /opt/gcc95 and the test's directory in the load list of the C++ program"

# 7. uninstall and clean. Both run the rm that is given, here "rm -f", on
# a list of names libtool makes from the .la and .lo files (ltmain.sh:
# 11537 to 11633), and clean tries one rmdir of .libs; neither deletes a
# directory tree. For "prog", clean first asks whether it is one of
# libtool's wrapper scripts, with the sed -e 4q of decision 3.
cd "$W"
lt "uninstall libfoo.la" "$W" c-uninstall.txt "$LT" --mode=uninstall rm -f "$I/lib/libfoo.la"
for f in libfoo.a libfoo.la libfoo.sl libfoo.sl.1 libfoo.sl.1.0; do
  if [ -f "$I/lib/$f" ] || [ -h "$I/lib/$f" ]; then
    echo "SMOKE FAIL: libtool --mode=uninstall left $I/lib/$f"
    exit 1
  fi
done
lt "clean libfoo.la, foo.lo and prog" "$W" c-clean.txt "$LT" --mode=clean rm -f libfoo.la foo.lo prog
for f in libfoo.la foo.lo foo.o prog .libs/foo.o .libs/libfoo.a .libs/libfoo.la .libs/libfoo.lai \
    .libs/libfoo.sl .libs/libfoo.sl.1 .libs/libfoo.sl.1.0; do
  if [ -f "$W/$f" ] || [ -h "$W/$f" ]; then
    echo "SMOKE FAIL: libtool --mode=clean left $W/$f"
    exit 1
  fi
done
for f in main.o prog-static mod.la .libs/mod.sl; do
  isfile "$W/$f" "a file libtool --mode=clean was not asked to remove"
done

# 8. libtoolize, with its three directories moved to the staged tree (7).
ln -s "$P/share/libtool/build-aux" "$D/build-aux"
ln -s "$P/share/libtool" "$D/libltdl"
ln -s "$P/share/aclocal" "$D/m4"
# libtoolize.in:69, func_version: "$progname $scriptversion".
run 120 "$T" version-libtoolize.txt "_lt_pkgdatadir=$D" "$LZ" --version
ok "libtoolize --version"
v=$(head -n 1 "$OUT")
eq "$v" "libtoolize (GNU libtool) $VER" "first line of libtoolize --version"
# A project that names its directories. No Makefile.am: aclocal and
# automake are not on this host.
cd "$J1"
cat > configure.ac <<'EOF'
AC_INIT([smoke-project], [1.0], [bug-smoke@example.invalid])
AC_CONFIG_AUX_DIR([build-aux])
AC_CONFIG_MACRO_DIRS([m4])
LT_INIT
AC_OUTPUT
EOF
lt "libtoolize --copy" "$J1" libtoolize-copy.txt "_lt_pkgdatadir=$D" "$LZ" --copy
# libtoolize.in, func_install_pkgaux_files and func_install_pkgmacro_files:
# "putting auxiliary files in AC_CONFIG_AUX_DIR, '$ac_aux_dir'." and
# func_copy's "copying file '$my_destfile'".
has "$OUT" "putting auxiliary files in AC_CONFIG_AUX_DIR, 'build-aux'." "libtoolize --copy"
has "$OUT" "copying file 'build-aux/ltmain.sh'" "libtoolize --copy"
has "$OUT" "putting macros in AC_CONFIG_MACRO_DIRS, 'm4'." "libtoolize --copy"
for f in libtool.m4 ltoptions.m4 ltsugar.m4 ltversion.m4 'lt~obsolete.m4'; do
  has "$OUT" "copying file 'm4/$f'" "libtoolize --copy"
  same "$P/share/aclocal/$f" "$J1/m4/$f" "a macro file libtoolize copied"
done
names=$("$PERL" "$HELPER" names "$J1/build-aux") || names="(cannot read build-aux)"
eq "$names" "ltmain.sh" "the files libtoolize --copy put into build-aux"
names=$("$PERL" "$HELPER" names "$J1/m4") || names="(cannot read m4)"
eq "$names" "libtool.m4 ltoptions.m4 ltsugar.m4 ltversion.m4 lt~obsolete.m4" "the files libtoolize --copy put into m4"
names=$("$PERL" "$HELPER" names "$J1") || names="(cannot read the project)"
eq "$names" "build-aux configure.ac m4" "the names in the project after libtoolize --copy"
same "$P/share/libtool/build-aux/ltmain.sh" "$J1/build-aux/ltmain.sh" "the ltmain.sh of the project and the staged one"
if [ -h "$J1/build-aux/ltmain.sh" ]; then
  echo "SMOKE FAIL: libtoolize --copy made a link, not a copy"
  exit 1
fi

# A second project with another name for the auxiliary directory, and
# libltdl as a subproject: libtoolize then edits three files of libltdl
# with sed (../build-aux becomes ../config) and copies the rest.
cd "$J2"
cat > configure.ac <<'EOF'
AC_INIT([smoke-ltdl-project], [1.0], [bug-smoke@example.invalid])
AC_CONFIG_AUX_DIR([config])
AC_CONFIG_MACRO_DIRS([m4])
LT_INIT([dlopen])
AC_OUTPUT
EOF
lt "libtoolize --copy --ltdl" "$J2" libtoolize-ltdl.txt "_lt_pkgdatadir=$D" "$LZ" --copy --ltdl
names=$("$PERL" "$HELPER" names "$J2/config") || names="(cannot read config)"
eq "$names" "compile config.guess config.sub depcomp install-sh ltmain.sh missing" "the files libtoolize --ltdl put into config"
names=$("$PERL" "$HELPER" names "$J2/m4") || names="(cannot read m4)"
eq "$names" "libtool.m4 ltargz.m4 ltdl.m4 ltoptions.m4 ltsugar.m4 ltversion.m4 lt~obsolete.m4" "the files libtoolize --ltdl put into m4"
for f in compile config.guess config.sub depcomp install-sh ltmain.sh missing; do
  same "$P/share/libtool/build-aux/$f" "$J2/config/$f" "an auxiliary file libtoolize --ltdl copied"
done
edited=
for f in $LTDLFILES; do
  # ltdl.mk is for a project that builds libltdl from its own Makefile
  # (libtoolize.in, func_install_pkgltdl_files); a subproject gets none.
  if [ "$f" = ltdl.mk ]; then
    continue
  fi
  isfile "$J2/libltdl/$f" "a libltdl file in the project"
  if ! cmp -s "$P/share/libtool/$f" "$J2/libltdl/$f"; then
    edited="$edited $f"
    a=$("$PERL" "$HELPER" lines "$P/share/libtool/$f") || a="(unreadable)"
    b=$("$PERL" "$HELPER" lines "$J2/libltdl/$f") || b="(unreadable)"
    eq "$b" "$a" "lines of libltdl/$f after libtoolize edited it with sed"
    has "$J2/libltdl/$f" '../config' "the edited libltdl/$f"
    hasnot "$J2/libltdl/$f" '../build-aux' "the edited libltdl/$f"
  fi
done
echo "files of libltdl that libtoolize edited:$edited"
# libltdl/Makefile.in has ../build-aux in 12 lines, configure and
# configure.ac in one each; no other file of the list has it.
eq "$edited" " configure.ac Makefile.in configure" "the libltdl files libtoolize edited"
has "$J2/libltdl/configure.ac" 'AC_CONFIG_AUX_DIR([../config])' "libltdl/configure.ac of the project"
if [ -f "$J2/libltdl/ltdl.mk" ]; then
  echo "note: libtoolize --ltdl copied ltdl.mk into a subproject"
fi

# ---------------------------------------------------------------------
# Cleanup: every file by its name, every directory with rmdir.
cd "$T"
for f in hello-compiler-check.c hello-compiler-check hello-cxx-check.cpp hello-cxx-check cc.out cxx.out; do
  rm -f "${CK:?}/$f"
done
gone "$CK"
for f in probe.c links.txt link-test.out probe-module-with-a-long-name.c \
    probe-module-with-a-long-name.sl probe-module-shared-libgcc.sl module.out module2.out \
    probe probe-cc.out; do
  rm -f "${PB:?}/$f"
done
gone "$PB"
for f in libfoo.sl.1.0 libfoo.sl.1 libfoo.sl libfoo.a libfoo.la libfoo.lai foo.o \
    mod.sl mod.a mod.la mod.lai mod.o; do
  rm -f "${W:?}/.libs/$f"
done
if [ -d "$W/.libs" ]; then
  gone "$W/.libs"
fi
for f in foo.c main.c mod.c usemod.c foo.lo foo.o main.o mod.lo mod.o usemod.o \
    libfoo.la mod.la prog prog-static usemod-shared usemod-static; do
  rm -f "${W:?}/$f"
done
gone "$W"
for f in libcxxfoo.sl.2.1 libcxxfoo.sl.2 libcxxfoo.sl libcxxfoo.a libcxxfoo.la libcxxfoo.lai cxxlib.o; do
  rm -f "${X:?}/.libs/$f"
done
gone "$X/.libs"
for f in cxxlib.cpp cxxmain.cpp cxxlib.lo cxxlib.o cxxmain.o libcxxfoo.la cxxprog; do
  rm -f "${X:?}/$f"
done
gone "$X"
for f in libfoo.sl.1.0 libfoo.sl.1 libfoo.sl libfoo.a libfoo.la \
    libcxxfoo.sl.2.1 libcxxfoo.sl.2 libcxxfoo.sl libcxxfoo.a libcxxfoo.la; do
  rm -f "${I:?}/lib/$f"
done
gone "$I/lib"
gone "$I"
for f in libtool.m4 ltargz.m4 ltdl.m4 ltoptions.m4 ltsugar.m4 ltversion.m4 'lt~obsolete.m4'; do
  rm -f "${J1:?}/m4/$f"
  rm -f "${J2:?}/m4/$f"
done
for f in compile config.guess config.sub depcomp install-sh ltmain.sh missing; do
  rm -f "${J1:?}/build-aux/$f"
  rm -f "${J2:?}/config/$f"
done
rm -f "${J1:?}/configure.ac"
gone "$J1/m4"
gone "$J1/build-aux"
gone "$J1"
for f in $LTDLFILES; do
  rm -f "${J2:?}/libltdl/$f"
done
rm -f "${J2:?}/configure.ac"
gone "$J2/libltdl/libltdl"
gone "$J2/libltdl/loaders"
gone "$J2/libltdl"
gone "$J2/config"
gone "$J2/m4"
gone "$J2"
rm -f "${D:?}/build-aux"
rm -f "${D:?}/libltdl"
rm -f "${D:?}/m4"
gone "$D"

# ---------------------------------------------------------------------
SHDOCS1=$(ls /var/tmp | grep -c '^sh[0-9][0-9]*\.[0-9][0-9]*$' || true)
echo "here-document files of HP's sh in /var/tmp: $SHDOCS0 before the smoke test, $SHDOCS1 after it"

# Gates. bin/ holds two scripts: depot-deps.sh and depot-printf.sh have
# to find them and say nothing. depot-libgcc.sh reads libltdl.sl.10.6.
# depot-names.sh is a report: neither script starts the other (the
# tool's pattern finds no line in their sources).
cd "$SRC"
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "depot-printf.sh: exit $rc"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-libgcc.sh "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "depot-libgcc.sh: exit $rc (1: the library above calls a libgcc function it does not hold; 2: it did not look)"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-names.sh "$P" || rc=$?
echo "depot-names.sh: exit $rc (a report; nothing is expected above)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-names.sh did not look at the depot"
  exit 1
fi

# The log of the checks goes last, after the gates that write to TMPDIR.
for f in $OUTS; do
  rm -f "${T:?}/log/$f"
done
gone "$T/log"
gone "$T/home"
gone "$T/tmp"
gone "$T"
# swpackage gets directories that exist.
HOME=/build/tmp
TMPDIR=/build/tmp
export HOME TMPDIR

cp "$R/libtool.psf" "$PSF"
for cs in libtool.configure libtool.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/libtool-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
# Two things no finished recipe has put into a depot: a file name with a
# tilde, and symbolic links in lib/. The depot has to list them.
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$SRC/swlist-files.out" 2>&1 || {
  tail -n 20 "$SRC/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in 'share/aclocal/lt~obsolete.m4' lib/libltdl.sl lib/libltdl.sl.10 lib/libltdl.sl.10.6 bin/libtoolize; do
  # The first field of a line is the name, whole: lib/libltdl.sl must not
  # be found in the line of lib/libltdl.sl.10.6. swlist puts a tab and
  # blanks behind the name; the second run of this recipe (queue job 294)
  # looked for a blank or the end of the line there and stopped here with
  # the name in the listing.
  if ! awk -v n="$PREFIX/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$SRC/swlist-files.out"; then
    grep "$PREFIX/lib/" "$SRC/swlist-files.out" || true
    grep "$PREFIX/share/aclocal/" "$SRC/swlist-files.out" || true
    echo "FAIL: the depot does not list $PREFIX/$f"
    exit 1
  fi
done
n=$(grep -c "$PREFIX/" "$SRC/swlist-files.out" || true)
echo "paths under $PREFIX the depot lists: $n"
cp /build/depots/libtool-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/libtool-build.status
trap - EXIT
