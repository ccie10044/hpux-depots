#!/bin/sh
# Build libxslt 1.1.45: the XSLT 1.0 processor xsltproc, linked statically
# with the libxml2 of this repository, and the static archives libxslt.a
# and libexslt.a with their headers. 11.11 ships no XSLT processor at all;
# with this depot and the DocBook stylesheets, which are not in it, the
# host can turn DocBook into a manual page. The depot
# links xsltproc and its manual page into /usr/local.
#
# Written from the source and from the traps in README. First run on the
# build host 2026-12-25 (queue job 263): every test of the program passed,
# and the check of the manual page stopped it (mancheck below). Second run
# (job 266): built. Every expected answer of the smoke test was read from the
# source of 1.1.45 and of libxml2 2.15.4. Most were also seen on the
# workstation, from a small program of this recipe's author (not from the
# archive) that calls the libxslt 1.1.45 of the workstation's own
# distribution the way xsltproc.c does. Not seen there, because that
# library has locales and crypto and that program is not xsltproc: the
# order of xsl:sort with lang, the answers about the crypto functions,
# the usage text, the statuses 1 and 3, and the last line of --version.
# That library is little-endian and sits on libxml2 2.15.2 and glibc, so
# what was seen says nothing about this host's libc, libm or compiler.
#
# Source:
#   https://download.gnome.org/sources/libxslt/1.1/libxslt-1.1.45.tar.xz
#     sha256 9acfe68419c4d06a45c550321b3212762d92f41465062ca4ea19e632ee5d216e
#   1.1.45 is the newest release there (NEWS: "v1.1.45: Nov 30 2025"; the
#   directory's LATEST-IS-1.1.45, and no series above 1.1, read on
#   2026-12-25). The sha256 is the line for this file in
#   libxslt-1.1.45.sha256sum of the same directory, fetched over https
#   beside the archive and compared on the workstation. GNOME publishes no
#   signature. The recipe computes the sha256 again on the build host,
#   beside cksum and size.
#
# The depot, under /opt/libxslt:
#   bin/xsltproc bin/xslt-config
#   lib/libxslt.a lib/libexslt.a lib/pkgconfig/libxslt.pc libexslt.pc
#   include/libxslt/*.h (22) include/libexslt/*.h (3)
#   share/man/man1/xsltproc.1
#   share/doc/libxslt/Copyright README.hpux
# Not in it: libtool's .la files, xsltConf.sh and the CMake files (they
# name the build's directories or libraries this build does not have),
# libxslt.3 and libexslt.3 (two pages of 2001 that describe nothing of the
# API), the HTML documentation, the Python binding.
#
# libxml2
# - It is taken from /opt/libxml2 when the depot is installed there, and
#   from the staged tree /build/pkg/libxml2-2.15.4/opt/libxml2 of
#   recipes/libxml2/build.sh otherwise. The recipe REFUSEs when neither
#   has lib/libxml2.a and include/libxml2/libxml/parser.h, and prints
#   which one it took.
# - The staged tree has /opt/libxml2 compiled into xml2-config and
#   libxml-2.0.pc, so neither is asked: configure gets LIBXML_CFLAGS and
#   LIBXML_LIBS, and with LIBXML_LIBS set configure.ac runs neither
#   pkg-config nor xml2-config and compares no version. The recipe reads
#   the version from xmlversion.h itself (2.15.1 at least, which is
#   LIBXML_REQUIRED_VERSION of configure.ac) and the probe compares it
#   with the one inside the archive.
# - LIBXML_LIBS is "-L<dir> -lxml2 -liconv -lhpuxc99 -lm", in the order
#   HP's ld needs, which reads an archive once: libxml2.a, then the GNU
#   libiconv it calls, then the printf functions libxml2.a was compiled
#   for (lib/libhpuxc99.a of the libxml2 depot), then libm. <dir> is
#   /build/src/libxslt-compat/lib, which holds three links to the three
#   archives and nothing else, so that ld cannot find a shared library
#   beside one of them.
# - configure writes LIBXML_CFLAGS and LIBXML_LIBS into xslt-config. The
#   staged script is rewritten to the installed paths
#   (-I/opt/libxml2/include/libxml2, -L/opt/libxml2/lib,
#   -L/opt/libiconv/lib) and checked for "/build". libxslt.pc and
#   libexslt.pc only say "Requires: libxml-2.0".
#
# What configure is told, and why:
# - --disable-shared --enable-static: one self-contained xsltproc; README.
# - --without-python: no binding.
# - --without-crypto: the host has no libgcrypt. It takes these functions
#   of EXSLT with it (libexslt/crypto.c compiles to nothing): crypto:md4,
#   crypto:md5, crypto:sha1, crypto:rc4_encrypt, crypto:rc4_decrypt.
#   function-available() answers false for them, and a call ends the
#   transformation (part 8 of the smoke test).
# - --without-plugins: no loadable extension modules (WITH_MODULES=0: no
#   dlopen/shl_load, no LIBXSLT_PLUGINS_PATH, no plugin directory).
# - --without-debug --without-debugger: no trace output compiled in, no
#   hooks for xsldbg. Both are off by default; said so that it stays.
# - --with-profiler: the default. It is what "xsltproc --profile" and
#   --timing use, it needs no library and costs nothing unless asked for.
# - ac_cv_func_clock_gettime=no ac_cv_lib_rt_clock_gettime=no: the
#   profiler's clock is then gettimeofday(). HP's <time.h> has neither
#   CLOCK_MONOTONIC nor CLOCK_HIGHRES, so clock_gettime() would read the
#   same clock, and configure would add -lrt (a shared library) if it did
#   not find the function in the libc.
# - ac_cv_func_localtime_r=no ac_cv_func_gmtime_r=no: HP's <time.h>
#   declares the two only under _REENTRANT. libexslt/date.c has the
#   gmtime()/localtime() branch for a libc without them, and nothing here
#   has threads.
# - ac_cv_func_strxfrm_l=no: the one function configure asks for before
#   libxslt/xsltlocale.c is compiled with newlocale(), strxfrm_l() and
#   freelocale(). This libc has no newlocale(); see "xsl:sort" below.
# - ac_cv_header_pthread_h=no: libxml2 was built --without-threads (the
#   probe's feature line is compared: no "Threads"). libxslt has no thread
#   option of its own; the header and -lpthread are looked for only for
#   the check program testThreads, which is not built here.
# - PKG_CONFIG: configure of libxml2 2.15 stopped without a pkg-config
#   program. This one does not need it for what is switched on (it would
#   ask only for python and libgcrypt), and gets the pkgconf of this
#   repository all the same so that the answer does not depend on PATH.
#   The Makefile is then checked for what configure may have found on its
#   own: LIBS, EXTRA_LIBS, LIBGCRYPT_LIBS and THREAD_LIBS are empty and
#   LIBXML_LIBS is what was given.
# - AWK=gawk for config.status (README).
#
# The printf of 11.11 (tools/hpuxc99.h is NOT forced in):
# - The sources of libxslt, libexslt and xsltproc have no C99 length
#   modifier (hh, ll, j, t, z), no %lc and no %Lf in any format; the scan
#   runs below, before the compile, and stops the build at a hit.
# - One place reads what vsnprintf() returns: XSLT_GET_VAR_STR in
#   libxslt/xsltutils.c, through which every error message goes. It
#   starts with 150 bytes and takes "-1" (what the 11.11 libc says for a
#   text that does not fit) as "100 bytes more". The probe runs that loop
#   with this libc, and the smoke test asks for a message of 359 bytes.
# - Two calls print into a fixed buffer and use it as a string whatever
#   was returned (generate-id(): "id%lu" into 30 bytes, which fits;
#   namespaces.c: "%s_%d" into 30 bytes). The probe asks the libc for the
#   zero byte at the end of a text that was cut.
# - libhpuxc99.a is in the link because libxml2.a calls it, not for
#   libxslt. tools/depot-printf.sh -t would name every object of this
#   tree, by design, and is not run; the program form runs at the end.
#
# Other things the source asks of the host:
# - NAN. libexslt/math.c and date.c return the macro NAN of C99's
#   <math.h>, which HP's header does not have: recipes/libxslt/
#   nan-hpux.patch defines it as GCC's __builtin_nan("") where it is
#   missing. libxslt itself asks libxml2 (xmlXPathIsNaN, xmlXPathIsInf).
# - libm: floor, fmod, pow, fabs (format-number, xsl:number, dates) and
#   sqrt, pow, log, exp, the trigonometric functions (math:*). The probe
#   calls each with the arguments format-number() gives them. No round(),
#   trunc(), isnan() or strtod() of the libc, no long long, no <stdint.h>.
# - No timegm(): date.c computes days itself. date:date-time() and its
#   relatives take time() and localtime()/gmtime(); the zone is the
#   difference of the two, "Z" under TZ=UTC0. SOURCE_DATE_EPOCH replaces
#   the time (date.c); the smoke test uses it.
# - Nothing random: generate-id() is a counter of the transformation, and
#   math:random() is rand(), seeded by xsltproc with srand(time(NULL)) or
#   --seed-rand. No /dev/urandom, no getentropy().
# - xsl:sort with lang: libxslt/xsltlocale.c knows strxfrm_l() and
#   Windows; without either (this libc has no newlocale()) it compiles to
#   "no locale", and a sort with a language is a sort by code points
#   without a message. Nothing in the three source directories calls
#   setlocale(): the decimal point is always a dot.
# - No network code: neither libxslt, libexslt and xsltproc nor libxml2
#   2.15 have a socket() or a name lookup. --nonet only sets
#   XML_PARSE_NONET, after which libxml2 refuses a name that looks like a
#   network address instead of looking for a file of that name. The smoke
#   test therefore has no address in it; it reads the import list of
#   xsltproc for socket and resolver functions instead.
# - No fork/exec/system/popen, no signal handler. Files are written by -o
#   and by xsl:document / exsl:document (directories with mkdir 0755,
#   libxslt/security.c).
# - What xsltproc reads at start: nothing. On the first name it cannot
#   open as a file libxml2 reads the catalogs of XML_CATALOG_FILES, or
#   file:///etc/xml/catalog when that is unset: the recipe REFUSEs when
#   /etc/xml/catalog exists and gives every program a catalog of the
#   scratch directory (recipes/libxslt/run.pl insists on it).
#   SGML_CATALOG_FILES is read with --catalogs only; LIBXSLT_PLUGINS_PATH
#   only in a build with plugins.
# - FILENAME_MAX (14 in HP's headers) is not used; PATH_MAX only in the
#   plugin code that is not compiled. The scratch directory and several
#   test files have longer names all the same.
# - libxslt.h sets _FILE_OFFSET_BITS=64: tools/depot-pread.sh at the end.
#   tools/src-mul64.sh found no 64-bit constant multiply in the sources.
# - xsltproc.1 is DocBook XSL output for groff: three requests that mean
#   something only to groff's an.tmac (".it 1 an-trap" and two ".nr an-"
#   lines, twice each) and the colour escapes \m[blue] and \m[] are taken
#   out, then tools/man-hpux.pl -s. The page is formatted the way HP's
#   man does before the compile and again from the stage.
#
# The smoke test runs the staged xsltproc with a time limit each
# (recipes/libxslt/run.pl), with --nonet on every one, with
# XML_CATALOG_FILES naming an empty catalog of the scratch directory, with
# LC_ALL=C and TZ=UTC0, and with no stylesheet or document that names
# anything but a namespace and files of that directory.
# recipes/libxslt/mkfiles.pl writes the files and the wanted bytes.
#
# Not run here: the package's own tests. recipes/libxslt/check.sh is the
# separate job for "make check".
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/libxslt-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.1.45
# LIBXSLT_VERSION and LIBEXSLT_VERSION of the two generated headers, and
# the dotted version of libexslt (configure.ac: 0.8.25).
XSLTNUM=10145
EXSLTNUM=825
EXSLTVER=0.8.25
SRC=/build/src/libxslt-${VER}
STAGE=/build/pkg/libxslt-${VER}
DEPOT=/build/depots/libxslt-${VER}
PSF=/build/src/libxslt.psf
P="$STAGE/opt/libxslt"
X="$P/bin/xsltproc"
# The directory of links to the three archives under libxslt.
K=/build/src/libxslt-compat
T=/build/tmp/libxslt-check.$$
ICONV=/opt/libiconv
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
PKGC=/opt/pkgconf/bin/pkg-config
[ -x "$PKGC" ] || PKGC=/build/pkg/pkgconf-3.0.11/opt/pkgconf/bin/pkg-config
# configure's switches as it writes them into the Makefile, in its order.
WITHS="WITH_CRYPTO=0 WITH_DEBUGGER=0 WITH_MODULES=0 WITH_PROFILER=1 WITH_THREADS=0 WITH_TRIO=0 WITH_XSLT_DEBUG=0"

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
# libxml2 opens this catalog the first time a name is not a file, unless
# XML_CATALOG_FILES is set. run.pl sets it for every program of the smoke
# test; this is for the case that something starts without it.
if [ -f /etc/xml/catalog ] || [ -h /etc/xml/catalog ]; then
  echo "REFUSE: /etc/xml/catalog exists; the smoke test must not depend on what it maps"
  exit 1
fi
# The libxml2 to build on: the installed depot, else the staged tree of
# recipes/libxml2/build.sh.
XML=/opt/libxml2
if [ ! -f "$XML/lib/libxml2.a" ] || [ ! -f "$XML/include/libxml2/libxml/parser.h" ]; then
  XML=/build/pkg/libxml2-2.15.4/opt/libxml2
fi
if [ ! -f "$XML/lib/libxml2.a" ] || [ ! -f "$XML/include/libxml2/libxml/parser.h" ]; then
  echo "REFUSE: no libxml2: neither /opt/libxml2 nor /build/pkg/libxml2-2.15.4/opt/libxml2 has lib/libxml2.a and include/libxml2/libxml/parser.h (recipes/libxml2/build.sh makes the second)"
  exit 1
fi
echo "libxml2: taken from $XML"
XINC="$XML/include/libxml2"
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$XZ" "$GTAR" /usr/bin/patch \
    /usr/bin/env /usr/bin/sh /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
if [ ! -x "$PKGC" ]; then
  echo "REFUSE: no pkg-config. Install the pkgconf depot or build its recipe first."
  exit 1
fi
for c in tbl neqn nroff col cksum awk ar cmp find sort ln; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in /sd/xfer/src/libxslt-${VER}.tar.xz \
    $R/libxslt-probe.c $R/libxslt-link.c $R/libxslt-run.pl \
    $R/libxslt-mkfiles.pl $R/libxslt-nan-hpux.patch \
    $R/libxslt.psf $R/libxslt.configure $R/libxslt.unconfigure \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-body.pl /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/...)"
    exit 1
  fi
done
for f in "$XML/lib/libhpuxc99.a" "$XINC/libxml/xmlversion.h" \
    "$XINC/libxml/xpath.h" "$XML/lib/pkgconfig/libxml-2.0.pc" \
    "$ICONV/lib/libiconv.a"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (the libxml2 and libiconv depots have them)"
    exit 1
  fi
done
for f in run.pl mkfiles.pl; do
  "$PERL" -c "$R/libxslt-$f"
done
# libxml2.a was compiled for the printf functions of libhpuxc99.a (the
# forced header of its recipe): it names them. That is why the archive is
# in the link below, and why a format of libxml2 never reaches the printf
# of the libc; the printf gate at the end relies on it.
n=$(/usr/ccs/bin/nm "$XML/lib/libxml2.a" 2> /dev/null | grep -c -E 'hpux_v?snprintf' || true)
echo "libxml2: $n lines of nm that name hpux_snprintf or hpux_vsnprintf"
if [ "$n" = 0 ]; then
  echo "REFUSE: $XML/lib/libxml2.a does not call hpux_snprintf or hpux_vsnprintf: not the libxml2 of recipes/libxml2/build.sh"
  exit 1
fi
# The version of that libxml2, from its header. configure.ac wants 2.15.1.
XMLNUM=$("$GAWK" '$1 == "#define" && $2 == "LIBXML_VERSION" { print $3 }' "$XINC/libxml/xmlversion.h")
XMLDOT=$("$GAWK" '$1 == "#define" && $2 == "LIBXML_DOTTED_VERSION" { gsub(/"/, "", $3); print $3 }' "$XINC/libxml/xmlversion.h")
echo "libxml2: version $XMLDOT ($XMLNUM)"
case "$XMLNUM" in
  [2-9][0-9][0-9][0-9][0-9]) ;;
  *) echo "REFUSE: $XINC/libxml/xmlversion.h has no LIBXML_VERSION of five digits: [$XMLNUM]"; exit 1 ;;
esac
if [ "$XMLNUM" -lt 21501 ]; then
  echo "REFUSE: libxml2 $XMLDOT is older than 2.15.1, which libxslt ${VER} asks for"
  exit 1
fi
case "$XMLDOT" in
  [2-9].[0-9]*.[0-9]*) ;;
  *) echo "REFUSE: $XINC/libxml/xmlversion.h has no LIBXML_DOTTED_VERSION: [$XMLDOT]"; exit 1 ;;
esac

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < /sd/xfer/src/libxslt-${VER}.tar.xz | awk '{ print $1, $2 }')" "225185908 1519992" \
  "cksum and size of libxslt-${VER}.tar.xz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  /sd/xfer/src/libxslt-${VER}.tar.xz 2> /dev/null) || sum=
eq "$sum" "9acfe68419c4d06a45c550321b3212762d92f41465062ca4ea19e632ee5d216e" \
  "sha256 of libxslt-${VER}.tar.xz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T" "$K/lib"
# install-sh -d (configure's MKDIR_P on this host) and the compiler make
# their temporary files in ${TMPDIR-/tmp}. Both stay under /build.
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of xz (README).
"$XZ" -dc /sd/xfer/src/libxslt-${VER}.tar.xz > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Copyright xslt-config.in libxslt.pc.in libexslt.pc.in \
    libxslt/xsltutils.c libxslt/numbers.c libxslt/xsltlocale.c \
    libexslt/math.c libexslt/date.c libexslt/crypto.c \
    xsltproc/xsltproc.c doc/xsltproc.1; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
# The three archives under libxslt, by link, in a directory that holds
# nothing else: ld takes libNAME.sl before libNAME.a where it finds both.
ln -s "$XML/lib/libxml2.a" "$K/lib/libxml2.a"
ln -s "$XML/lib/libhpuxc99.a" "$K/lib/libhpuxc99.a"
ln -s "$ICONV/lib/libiconv.a" "$K/lib/libiconv.a"
eq "$(echo $(ls "$K/lib"))" "libhpuxc99.a libiconv.a libxml2.a" "the files of $K/lib"

cd "$T"
ulimit -c 0
# What the programs and the libraries read from the environment (every
# getenv() of libxslt, libexslt, xsltproc.c and libxml2): run.pl takes the
# names out again and refuses to start anything without XML_CATALOG_FILES.
# "|| true": unset of an unset variable returns 1.
XML_CATALOG_FILES="$T/catalog.xml"
export XML_CATALOG_FILES
unset SGML_CATALOG_FILES XML_DEBUG_CATALOG RNG_INCLUDE_LIMIT || true
unset LIBXSLT_PLUGINS_PATH SOURCE_DATE_EPOCH RUN_STDIN RUN_EPOCH || true
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR || true

# lint <seconds> <argument>...: the staged xsltproc, started from the
# scratch directory with a time limit. --nonet is on every one of them.
lint() {
  secs=$1
  shift
  "$PERL" "$R/libxslt-run.pl" "$secs" "$T" "$X" --nonet "$@"
}
# run <status> <what> <argument>...: lint, with stdout in out.txt (a plain
# "> file", which is how a 64-bit file call that was not declared shows:
# tools/make-implicit.sh) and stderr in err.txt, and the exit status it
# has to have.
run() {
  want=$1
  what=$2
  shift 2
  rc=0
  lint 60 "$@" > out.txt 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    cat out.txt
    cat err.txt
    echo "SMOKE FAIL: $what: exit $rc, want $want"
    exit 1
  fi
}
# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    cat "$1"
    echo "SMOKE FAIL: $2 is not empty"
    exit 1
  fi
}
# hex <file>: its bytes, for the message of a comparison that failed.
hex() {
  "$PERL" -e 'binmode STDIN; local $/; print unpack("H*", <STDIN>)' < "$1"
}
# same <file> <wanted file> <what>: byte for byte.
same() {
  if ! cmp "$1" "$2" > /dev/null 2>&1; then
    echo "got:  $(hex "$1" | cut -c1-600)"
    echo "want: $(hex "$2" | cut -c1-600)"
    echo "SMOKE FAIL: $3: not the wanted bytes"
    exit 1
  fi
}
# has <file> <text> <what>: one line of the file holds the text. The text
# is given to perl, not to grep: it has quotes, brackets and dots in it.
has() {
  "$PERL" -e 'my ($f, $t) = @ARGV; open my $h, "<", $f or exit 2; while (<$h>) { exit 0 if index($_, $t) >= 0 } exit 1' -- "$1" "$2" || {
    cat "$1"
    echo "SMOKE FAIL: $3: no line with [$2]"
    exit 1
  }
}
# t <wanted file> <what> <argument>...: xsltproc ends with status 0, says
# nothing on stderr and writes the wanted bytes to stdout.
t() {
  wantfile=$1
  what=$2
  shift 2
  run 0 "$what" "$@"
  empty err.txt "stderr of $what"
  same out.txt "$wantfile" "$what"
}

# mancheck <page> <last section heading> <phrase>...: the page as HP's man
# would format it. No line on stderr, the last heading is there (nroff
# stops printing at what it cannot read), and each phrase is in the text.
# The phrases are looked for in the text without its page headers and
# footers (tools/man-body.pl): HP's man macros cut the page into sheets of
# 66 lines, and on the first run the second sheet ended between the second
# and the third word of a phrase that was there.
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null man.err
  tbl -TX "$page" 2>> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  if [ -s man.err ]; then
    head -n 20 man.err
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" man.txt > /dev/null || {
    echo "SMOKE FAIL: no heading '$last' in the formatted $page"
    exit 1
  }
  # "--" ends perl's own options: a phrase here begins with two hyphens.
  "$PERL" /sd/xfer/tools/man-body.pl < man.txt > man.body || {
    echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $page"
    exit 1
  }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' -- "$@" < man.body
}
# The phrases of xsltproc.1 that are asked for, before the compile and
# from the stage: double quotes the page writes as \(lq and \(rq and as
# plain signs, an apostrophe it writes as the string \*(Aq, option names
# with two hyphens (each written \-, so nroff does not divide there; the
# page turns hyphenation off), the end of the long SYNOPSIS line, a URL
# that stood between colour escapes, and a line of the last table.
manpage() {
  mancheck "$1" "COPYRIGHT" '(also known as "chunking")' \
    '"URI reference computation"' "user's own set of catalogs" \
    '--stringparam PARAMNAME PARAMVALUE' '--path "PATH(S)"' \
    '{XML-FILE... | -}' 'https://gitlab.gnome.org/GNOME/libxslt' \
    'Processing was stopped by a terminating message'
}

# Five cheap steps nobody has seen on this host come before the compile.
#
# 1. The files of the smoke test and what run.pl hands to a child. None of
# the names it takes out arrives, not even with an empty value (the
# installed perl deletes with putenv("NAME="); see run.pl).
echo "== test files and run.pl: $(date)"
"$PERL" "$R/libxslt-mkfiles.pl" "$T" "$XMLNUM" > mkfiles.txt
eq "$(wc -l < mkfiles.txt | tr -d ' ')" "57" "files written by mkfiles.pl"
rc=0
XML_DEBUG_CATALOG=1 LIBXSLT_PLUGINS_PATH=/nowhere SOURCE_DATE_EPOCH=5 LANG=xx RUN_STDIN= RUN_EPOCH=1000000000 \
  "$PERL" "$R/libxslt-run.pl" 10 "$T" /usr/bin/env > env.txt || rc=$?
eq "$rc" "0" "exit status of env under run.pl"
eq "$(grep -c -E '^(SGML_CATALOG_FILES|XML_DEBUG_CATALOG|RNG_INCLUDE_LIMIT|LIBXSLT_PLUGINS_PATH|LANG|RUN_STDIN|RUN_EPOCH)=' env.txt || true)" "0" \
  "names in a child's environment that run.pl takes out"
eq "$(grep -c "^XML_CATALOG_FILES=$T/catalog.xml\$" env.txt || true)" "1" "XML_CATALOG_FILES in a child's environment"
eq "$(grep -c '^SOURCE_DATE_EPOCH=1000000000$' env.txt || true)" "1" "SOURCE_DATE_EPOCH from RUN_EPOCH in a child's environment"
eq "$(grep -c "^HOME=$T\$" env.txt || true)" "1" "HOME in a child's environment"
eq "$(grep -c '^LC_ALL=C$' env.txt || true)" "1" "LC_ALL=C in a child's environment"
eq "$(grep -c '^TZ=UTC0$' env.txt || true)" "1" "TZ=UTC0 in a child's environment"

# 2. The manual page. The filter counts what it takes out: six lines for
# groff's an.tmac and six colour escapes in 1.1.45. man-hpux.pl -s ends
# with status 1 at anything HP's nroff would drop. Each in a step of its
# own, so that neither status is lost.
echo "== manual page: $(date)"
"$PERL" -e '
my ($lines, $colours) = (0, 0);
while (<STDIN>) {
    if (/^\.it 1 an-trap$/ || /^\.nr an-no-space-flag 1$/ || /^\.nr an-break-flag 1$/) { $lines++; next }
    $colours += s/\\m\[[^\]]*\]//g;
    print;
}
$lines == 6 && $colours == 6 or die "xsltproc.1: took out $lines lines and $colours colour escapes, not 6 and 6\n";
' < "$SRC/doc/xsltproc.1" > "$T/xsltproc.raw"
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/xsltproc.raw" > "$T/xsltproc.1"
eq "$(grep -c '^\.SH ' "$T/xsltproc.1" || true)" "9" "headings of xsltproc.1"
eq "$(grep '^\.SH ' "$T/xsltproc.1" | tail -n 1)" '.SH "COPYRIGHT"' "the last heading of xsltproc.1"
eq "$(grep -c -E 'an-trap|an-no-space-flag|an-break-flag|m\[' "$T/xsltproc.1" || true)" "0" \
  "lines of xsltproc.1 with a request or an escape of groff"
manpage "$T/xsltproc.1"

# 3. No format of the sources that the 11.11 printf does not know: the
# package is compiled without tools/hpuxc99.h (see the head of this file).
# "%%" is taken out first: "%% time" is not a format. trio.h is the
# printf libxslt brings for a libc without snprintf; it is not compiled
# (WITH_TRIO=0, checked after configure), nor is win32config.h.
"$PERL" -ne 'if ($ARGV !~ m{/(trio|triodef|win32config)\.h$}) { (my $l = $_) =~ s/%%//g; print "$ARGV:$.: $_" if $l =~ /%[-+ #0-9.*]*(hh[diouxX]|ll[diouxX]|[jtz][diouxX]|lc|L[fgeE])/ } close ARGV if eof' \
  "$SRC"/libxslt/*.c "$SRC"/libxslt/*.h "$SRC"/libexslt/*.c \
  "$SRC"/libexslt/*.h "$SRC"/xsltproc/xsltproc.c > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "0" "lines of the sources with a C99-only printf format"

# 4. NAN for libexslt (see the head of this file and of the patch).
cd "$SRC"
/usr/bin/patch -p0 < "$R/libxslt-nan-hpux.patch" || {
  echo "FAIL: /usr/bin/patch did not apply libxslt-nan-hpux.patch"
  exit 1
}
if ls libexslt/*.rej > /dev/null 2>&1; then
  echo "FAIL: libxslt-nan-hpux.patch left rejects"
  ls libexslt/*.rej
  exit 1
fi
for f in libexslt/math.c libexslt/date.c; do
  eq "$(grep -c '^#define NAN (__builtin_nan(""))$' "$f" || true)" "1" "the NAN stand-in in $f"
done
cd "$T"

# 5. recipes/libxslt/probe.c: the libxml2 that was taken, NaN and infinity
# the way libexslt and numbers.c make and test them, the libm functions
# with the arguments format-number() gives them, the message loop of
# XSLT_GET_VAR_STR and the two fixed buffers with this libc's snprintf,
# the clock. Compiled and linked like the package: no printf header, the
# three archives through $K/lib.
echo "== probe: $(date)"
cp "$R/libxslt-probe.c" "$T/probe.c"
"$CC" -O2 -I"$XINC" -o "$T/probe" "$T/probe.c" \
  -L"$K/lib" -lxml2 -liconv -lhpuxc99 -lm > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: probe.c does not compile or link with the flags of the build"
  exit 1
}
cat "$T/probe.err"
rc=0
"$PERL" "$R/libxslt-run.pl" 60 "$T" "$T/probe" > "$T/probe.out" 2> "$T/probe.txt" || rc=$?
cat "$T/probe.out"
cat "$T/probe.txt"
eq "$rc" "0" "exit status of the probe"
# The answers the build depends on. A missing one is printed. For the log
# only: whether <math.h> has NAN and INFINITY (the patch covers both
# cases), what vsnprintf() and snprintf() return for a text that does not
# fit (-1 here, the length under C99: XSLT_GET_VAR_STR takes both),
# whether CLOCK_MONOTONIC exists, and the sizes.
cat > "$T/probe.want" << EOF
probe: libxml2 headers $XMLNUM ($XMLDOT), archive $XMLNUM
probe: libxml2 has XPath HTML Output Catalog XInclude Debug Iconv
EOF
cat >> "$T/probe.want" << 'EOF'
probe: NAN isnan=1 self-equal=0 less-than-1=0
probe: 0 div 0 isnan=1, 1 isnan=0
probe: isinf +inf=1 -inf=-1 1=0 nan=0
probe: string(2**33)=8.589934592e+09
probe: string(1e9)=1000000000
probe: string(1.5)=1.5
probe: string(1 div 0)=Infinity
probe: string(-1 div 0)=-Infinity
probe: string(NAN)=NaN
probe: floor(-1.5)=-2 floor(1234567.5)=1234567.0 fabs(-0.5)=0.5
probe: fmod(1234567,10)=7 fmod(-7,3)=-1 fmod(125,60)=5
probe: pow(10,0)=1 pow(10,1)=10 pow(10,2)=100 pow(2,10)=1024
probe: sqrt(16)=4 exp(0)=1 log(1)=0
probe: sin(0)=0 cos(0)=1 tan(0)=0
probe: asin(0)=0 acos(1)=0 atan(0)=0 atan2(0,1)=0
probe: format-number 1234567.5 as #,##0.00: integer 1234567, fraction 50
probe: format-number 42.7 as 0.0: integer 42, fraction 7
probe: XSLT_GET_VAR_STR: 457 bytes, the end is [is not a valid QName.]
probe: snprintf "id%lu"=[id4294967295]
probe: snprintf "%s_%d"=[ns_7]
probe: snprintf() of 42 bytes into 30 left a string of 29 bytes
probe: gmtime(1000000000)=2001-09-09T01:46:40
probe: localtime(1000000000)=2001-09-09T01:46:40 under TZ=UTC0
probe: time() is after 2026-01-01: 1
probe: gettimeofday=0 after 2026-01-01
probe: done
EOF
"$PERL" -e 'open my $g, "<", $ARGV[0] or die "no $ARGV[0]\n"; my %got = map { chomp; ($_ => 1) } <$g>; open my $w, "<", $ARGV[1] or die "no $ARGV[1]\n"; my $bad = 0; while (<$w>) { chomp; next if $got{$_}; print "the probe did not print: $_\n"; $bad = 1 } exit $bad' \
  "$T/probe.out" "$T/probe.want" || {
  echo "FAIL: the probe's answers are not what the build is made for; see the lines above"
  exit 1
}

cd "$SRC"
# The options are explained at the head of this file.
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" AWK="$GAWK" PKG_CONFIG="$PKGC" \
  LIBXML_CFLAGS="-I$XINC" LIBXML_LIBS="-L$K/lib -lxml2 -liconv -lhpuxc99 -lm" \
  ./configure --prefix=/opt/libxslt \
  --disable-shared --enable-static --disable-dependency-tracking \
  --disable-maintainer-mode --without-python --without-crypto \
  --without-plugins --without-debug --without-debugger --with-profiler \
  ac_cv_func_localtime_r=no ac_cv_func_gmtime_r=no \
  ac_cv_header_pthread_h=no ac_cv_func_strxfrm_l=no \
  ac_cv_func_clock_gettime=no ac_cv_lib_rt_clock_gettime=no

# For the log: what configure found of the things that differ on HP-UX.
grep -E '^#define (HAVE_[A-Z_0-9]*|WITH_[A-Z_]*|VERSION) ' config.h || true
grep -E '^(CC|CFLAGS|CPPFLAGS|AM_CFLAGS|LDFLAGS|LIBS|LIBM|EXTRA_LIBS|LIBXML_CFLAGS|LIBXML_LIBS|XSLT_LIBS|XSLT_PRIVATE_LIBS|EXSLT_PRIVATE_LIBS|THREAD_LIBS|LIBGCRYPT_LIBS|VERSION_SCRIPT_FLAGS|XML_CONFIG) =' Makefile || true
eq "$(grep -c "^#define VERSION \"${VER}\"" config.h || true)" "1" "VERSION \"${VER}\" in config.h"
# The libc's own snprintf and vsnprintf (else trio.h), stat() for the
# directories of xsl:document, gettimeofday() for the profiler.
for d in HAVE_SNPRINTF HAVE_VSNPRINTF HAVE_STAT HAVE_SYS_STAT_H HAVE_GETTIMEOFDAY HAVE_SYS_TIME_H; do
  eq "$(grep -c "^#define $d 1\$" config.h || true)" "1" "$d 1 in config.h"
done
# What the presets and the switches keep out: the _r time functions,
# clock_gettime(), the header of the threads, libgcrypt, the locale code
# (xsl:sort with lang is then a sort by code points, xsltlocale.c) and
# the debugger hooks.
grep -E '^#define (HAVE_GMTIME_R|HAVE_LOCALTIME_R|HAVE_CLOCK_GETTIME|HAVE_PTHREAD_H|HAVE_LIBPTHREAD|HAVE_GCRYPT|HAVE_STRXFRM_L|WITH_DEBUGGER) ' config.h > "$T/config.txt" || true
cat "$T/config.txt"
eq "$(wc -l < "$T/config.txt" | tr -d ' ')" "0" "lines of config.h that define what this build leaves out"
# configure.ac defines this one without a value.
eq "$(grep -c '^#define WITH_PROFILER' config.h || true)" "1" "WITH_PROFILER in config.h"
# Every feature switch, as configure settled it. The lines are joined by
# the shell: HP's sed prints nothing for a last line without a newline
# (tools/sed-lastline.sh).
got=$(echo $(grep '^WITH_[A-Z_0-9]* = ' Makefile | tr -d ' '))
eq "$got" "$WITHS" "the WITH_ lines of the Makefile"
# Makefile.in: "@WITH_PYTHON_TRUE@am__append_1 = python", the one addition
# to SUBDIRS. Switched off, the line is a comment.
eq "$(grep -c '^#am__append_1 = python' Makefile || true)" "1" "the python directory switched off in the Makefile"
# The libraries: what was given for libxml2, libm, and nothing configure
# added by itself (no -lrt, -lpthread, -ldld, -lgcrypt).
for v in LIBS EXTRA_LIBS LIBGCRYPT_LIBS THREAD_LIBS LIBM LIBXML_LIBS LIBXML_CFLAGS XSLT_LIBS; do
  eq "$(grep -c "^$v =" Makefile || true)" "1" "lines for $v in the Makefile"
done
# mkvar <name>: its value in the Makefile, blanks squeezed and trimmed.
mkvar() {
  grep "^$1 =" Makefile | sed "s/^$1 =//" | tr -s ' ' | sed -e 's/^ //' -e 's/ $//'
}
eq "$(mkvar LIBS)" "" "LIBS in the Makefile"
eq "$(mkvar EXTRA_LIBS)" "" "EXTRA_LIBS in the Makefile"
eq "$(mkvar LIBGCRYPT_LIBS)" "" "LIBGCRYPT_LIBS in the Makefile"
eq "$(mkvar THREAD_LIBS)" "" "THREAD_LIBS in the Makefile"
eq "$(mkvar LIBM)" "-lm" "LIBM in the Makefile"
eq "$(mkvar LIBXML_LIBS)" "-L$K/lib -lxml2 -liconv -lhpuxc99 -lm" "LIBXML_LIBS in the Makefile"
eq "$(mkvar LIBXML_CFLAGS)" "-I$XINC" "LIBXML_CFLAGS in the Makefile"
eq "$(mkvar XSLT_LIBS)" "-lxslt -L$K/lib -lxml2 -liconv -lhpuxc99 -lm" "XSLT_LIBS in the Makefile"
# The generated headers carry the numbers xsltproc --version prints.
eq "$(grep -c "^#define LIBXSLT_VERSION ${XSLTNUM}\$" libxslt/xsltconfig.h || true)" "1" "LIBXSLT_VERSION ${XSLTNUM} in xsltconfig.h"
eq "$(grep -c "^#define LIBEXSLT_VERSION ${EXSLTNUM}\$" libexslt/exsltconfig.h || true)" "1" "LIBEXSLT_VERSION ${EXSLTNUM} in exsltconfig.h"
eq "$(grep -c "^#define LIBEXSLT_DOTTED_VERSION \"${EXSLTVER}\"\$" libexslt/exsltconfig.h || true)" "1" "LIBEXSLT_DOTTED_VERSION in exsltconfig.h"

# The two libraries and the program, a directory each: doc has nothing to
# build, tests holds the check programs and python is switched off. V=1:
# configure.ac has AM_SILENT_RULES([yes]); make.out is to show the
# commands.
echo "== make: $(date)"
cp /dev/null make.out
for d in libxslt libexslt xsltproc; do
  "$MAKE" -j1 V=1 -C "$d" >> make.out 2>&1 || { tail -n 40 make.out; echo "FAIL: make in $d"; exit 1; }
done
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
# A function nobody declared is a function the libc may not have, or one
# whose 64-bit or pointer result is cut to an int.
grep 'implicit declaration' make.out > "$T/implicit.txt" || true
cat "$T/implicit.txt"
eq "$(wc -l < "$T/implicit.txt" | tr -d ' ')" "0" "implicit declarations in make.out"
# The same question for the functions whose result is wider than an int
# (lseek, strtoll, strtod and the like), by the tool that knows the list.
sh /sd/xfer/tools/make-implicit.sh make.out
for f in libxslt/.libs/libxslt.a libexslt/.libs/libexslt.a xsltproc/xsltproc \
    xslt-config libxslt.pc libexslt.pc; do
  [ -f "$f" ] || { echo "FAIL: make left no $f"; tail -n 40 make.out; exit 1; }
done
# For the log: the link of xsltproc as libtool wrote it. ld reads an
# archive once, so libxslt.a has to stand after libexslt.a, or to have
# given all its objects before it.
grep -e '-o xsltproc ' make.out || true
# No command of the build named the threads or librt.
eq "$(grep -c -e '-lpthread' -e '-D_REENTRANT' -e '-lrt' make.out || true)" "0" "lines of make.out that name threads or librt"

echo "== stage: $(date)"
umask 022
cp /dev/null install.out
for d in libxslt libexslt xsltproc; do
  "$MAKE" -j1 V=1 -C "$d" install DESTDIR="$STAGE" >> install.out 2>&1 || { tail -n 40 install.out; echo "FAIL: make install in $d"; exit 1; }
done
"$MAKE" -j1 V=1 install-binSCRIPTS install-pkgconfigDATA DESTDIR="$STAGE" >> install.out 2>&1 || { tail -n 40 install.out; echo "FAIL: make install of xslt-config and the .pc files"; exit 1; }
for f in bin/xsltproc bin/xslt-config lib/libxslt.a lib/libexslt.a \
    lib/pkgconfig/libxslt.pc lib/pkgconfig/libexslt.pc \
    include/libxslt/xslt.h include/libxslt/xsltconfig.h \
    include/libexslt/exslt.h include/libexslt/exsltconfig.h; do
  [ -f "$P/$f" ] || { echo "FAIL: make install left no $P/$f"; tail -n 40 install.out; exit 1; }
done
# Four files of "make install" stay out of the depot: libtool's .la files,
# which name the build's directories, and the two section 3 pages (see the
# head of this file).
rm -f "${P:?}/lib/libxslt.la"
rm -f "${P:?}/lib/libexslt.la"
rm -f "${P:?}/share/man/man3/libxslt.3"
rm -f "${P:?}/share/man/man3/libexslt.3"
rmdir "$P/share/man/man3" || {
  echo "FAIL: $P/share/man/man3 is not the two pages libxslt.3 and libexslt.3 that make install was read to put there"
  ls -l "$P/share/man/man3"
  exit 1
}
mkdir -p "$P/share/man/man1" "$P/share/doc/libxslt"
cp "$T/xsltproc.1" "$P/share/man/man1/xsltproc.1"
chmod 644 "$P/share/man/man1/xsltproc.1"
cp Copyright "$P/share/doc/libxslt/Copyright"
chmod 644 "$P/share/doc/libxslt/Copyright"
# xslt-config answers with what configure was given for libxml2: the
# build's directories. It gets the installed ones, and the directory of
# libiconv, which the build reached through $K/lib.
"$PERL" -e '
my ($in, $out, $inc, $k) = @ARGV;
local $/;
open my $h, "<", $in or die "$in: $!\n";
my $s = <$h>;
close $h;
my $n1 = ($s =~ s{\Q-I$inc\E}{-I/opt/libxml2/include/libxml2}g);
my $n2 = ($s =~ s{\Q-L$k/lib -lxml2 -liconv\E}{-L/opt/libxml2/lib -lxml2 -L/opt/libiconv/lib -liconv}g);
print "xslt-config: $n1 places with the headers of libxml2, $n2 with its libraries\n";
$n1 >= 1 && $n2 >= 1 or die "xslt-config does not name what configure was given\n";
open my $o, ">", $out or die "$out: $!\n";
print $o $s;
close $o or die "$out: $!\n";
' "$P/bin/xslt-config" "$T/xslt-config.new" "$XINC" "$K"
cp "$T/xslt-config.new" "$P/bin/xslt-config"
chmod 755 "$P/bin/xslt-config"
cat > "$P/share/doc/libxslt/README.hpux" << EOF
libxslt ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

/opt/libxslt/bin/xsltproc is linked into /usr/local/bin, its manual page
into /usr/local/man/man1. "xsltproc --version" names the versions of
libxml2, libxslt and libexslt inside it.

What it is
  The XSLT 1.0 processor xsltproc with the EXSLT extensions, and the two
  static libraries behind it. xsltproc needs no other depot: libxml2
  ${XMLDOT} and GNU libiconv are inside the program. No shared library,
  no threads, no loadable plugins, no Python binding, no debugger hooks.
  "xsltproc --profile" and "--timing" work.

What is missing
  The EXSLT crypto functions, which need libgcrypt: crypto:md4,
  crypto:md5, crypto:sha1, crypto:rc4_encrypt and crypto:rc4_decrypt.
  function-available('crypto:md5') is false, and a call ends the
  transformation with "Unregistered function". "xsltproc
  --dumpextensions" lists what is there.

  xsl:sort with a lang attribute sorts by code points (all capitals
  before all small letters): this libc has no locales that libxslt could
  use. No message is printed for it.

Files, the network and catalogs
  libxml2 ${XMLDOT} has no HTTP or FTP client: a stylesheet, a document,
  a DTD or an xsl:import is a local file, or it is found through a
  catalog. --nonet makes no difference to that. The DocBook stylesheets
  name themselves by URL; give the local copy a catalog and name it in
  XML_CATALOG_FILES (blank-separated file names). When that variable is
  not set, the catalog is /etc/xml/catalog. A relative name in a
  stylesheet is relative to the stylesheet.

  xsl:document and exsl:document write files and make the directories for
  them (--nowrite and --nomkdir switch that off). With "-o DIRECTORY/" the
  files of a stylesheet that writes several go into that directory, which
  has to exist.

Numbers and dates
  A number from 2147483647 up that a stylesheet turns into a string comes
  out with an exponent (string(4294967296 * 2) is 8.589934592e+09). That
  is libxml2 on every system. format-number() writes all digits.
  date:date-time() takes the zone from TZ; SOURCE_DATE_EPOCH replaces the
  clock.

Status
  0 for success; 4 for a stylesheet that cannot be parsed, 5 for one that
  cannot be compiled, 6 for a document that cannot be parsed, 9 for an
  error while transforming, 10 after xsl:message terminate="yes", 11 when
  the output cannot be written. The manual page has the whole list.

Compiling against the libraries
  The libxml2 and libiconv depots have to be installed: libxslt.a and
  libexslt.a call libxml2.a, and that calls libiconv.a and libhpuxc99.a
  (lib/ of the libxml2 depot).

    cc ... -I/opt/libxslt/include -I/opt/libxml2/include/libxml2
    ld ... -L/opt/libxslt/lib -lexslt -lxslt -L/opt/libxml2/lib -lxml2
           -L/opt/libiconv/lib -liconv -lhpuxc99 -lm

  The order matters: HP's ld reads an archive once. Leave -lexslt out for
  a program that does not call exsltRegisterAll(). "xslt-config --cflags"
  and "xslt-config --libs" print these lines without -lexslt. For
  pkg-config, put /opt/libxslt/lib/pkgconfig and /opt/libxml2/lib/pkgconfig
  into PKG_CONFIG_PATH and ask for libexslt with --static; what libxml2.a
  needs then comes from the .pc file of the libxml2 depot.

  The libraries print with the printf of the HP-UX libc. They use no
  format it does not know.

Built by recipes/libxslt/build.sh of the hpux-depots repository with GCC
9.5.0; the options given to configure and the reasons are at the head of
that file.
EOF
chmod 644 "$P/share/doc/libxslt/README.hpux"

# The depot holds these files and no others.
find "$STAGE" -type f -print | sed "s|^$P/||" | sort > "$T/files.txt"
ls "$SRC/libxslt" | grep '\.h$' | grep -v -E '^(libxslt|trio|triodef|win32config)\.h$' | sed 's|^|include/libxslt/|' > "$T/files.list"
cat >> "$T/files.list" << 'EOF'
bin/xslt-config
bin/xsltproc
include/libexslt/exslt.h
include/libexslt/exsltconfig.h
include/libexslt/exsltexports.h
lib/libexslt.a
lib/libxslt.a
lib/pkgconfig/libexslt.pc
lib/pkgconfig/libxslt.pc
share/doc/libxslt/Copyright
share/doc/libxslt/README.hpux
share/man/man1/xsltproc.1
EOF
sort "$T/files.list" > "$T/files.want"
if ! cmp "$T/files.txt" "$T/files.want" > /dev/null 2>&1; then
  echo "staged:"
  cat "$T/files.txt"
  echo "wanted:"
  cat "$T/files.want"
  echo "FAIL: the stage does not hold the wanted files"
  exit 1
fi
# 21 headers of the release and the xsltconfig.h configure wrote.
eq "$(grep -c '^include/libxslt/' "$T/files.txt" || true)" "22" "headers of libxslt in the stage"
# No setuid or setgid bit, and nothing that is not a file or a directory.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "links or special files in the stage"
# Nothing that is installed may name the build's directories.
for f in bin/xslt-config lib/pkgconfig/libxslt.pc lib/pkgconfig/libexslt.pc \
    include/libxslt/xsltconfig.h include/libexslt/exsltconfig.h; do
  eq "$(grep -c '/build' "$P/$f" || true)" "0" "lines of $f that name /build"
done
cat "$P/lib/pkgconfig/libxslt.pc"
cat "$P/lib/pkgconfig/libexslt.pc"

echo "== smoke test: $(date)"
cd "$T"

# The program loads the libc, the loader's library and libm (ld takes
# /usr/lib/libm.2 for -lm), nothing else: no libxml2, no libiconv, no
# libpthread, no librt, no library of the compiler, nothing from /opt or
# /build.
/usr/ccs/bin/odump -sllibloadlist "$X"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld|libm)\.2$')" "0" \
  "other libraries than libc.2, libdld.2 and libm.2 in the load list of $X"
# No network code: the program imports no socket call and no name lookup
# from the libc. malloc is asked for to show that the list was read.
/usr/ccs/bin/odump -slimportlist "$X" > imports.txt 2> /dev/null || true
echo "imports of xsltproc: $(wc -l < imports.txt | tr -d ' ') lines"
"$GAWK" '$NF ~ /^(socket|connect|bind|listen|accept|send|sendto|recv|recvfrom|gethostbyname|gethostbyaddr|getaddrinfo|getnameinfo|getservbyname|res_init|res_query)$/ { print $NF }' imports.txt > net.txt
cat net.txt
eq "$(wc -l < net.txt | tr -d ' ')" "0" "socket and resolver functions in the import list of xsltproc"
eq "$("$GAWK" '$NF == "malloc" { n++ } END { print (n > 0) ? "yes" : "no" }' imports.txt)" "yes" "malloc in the import list of xsltproc"
# For the log: the printf functions xsltproc takes from the libc by name
# (its own calls and those of libxslt), and GNU libiconv inside it.
echo "printf functions imported: $(echo $("$GAWK" '$NF ~ /^v?f?printf$/ || $NF ~ /^v?sn?printf$/ { print $NF }' imports.txt | sort -u))"
/usr/ccs/bin/nm "$X" > nm.txt 2> /dev/null || true
echo "symbols of xsltproc that name libiconv_open: $(grep -c 'libiconv_open' nm.txt || true)"

# 1. The version: four lines on stdout, status 0 (xsltproc.c, main()).
# version.want has them with the number of the libxml2 that was taken,
# which is both the one compiled against and the one inside.
run 0 "xsltproc --version" --version
empty err.txt "stderr of xsltproc --version"
cat out.txt
same out.txt version.want "xsltproc --version"
# Without an argument: the usage on stdout and status 1. This one is
# started without --nonet, which would be an argument. The usage names the
# catalog the library opens when XML_CATALOG_FILES is unset.
rc=0
"$PERL" "$R/libxslt-run.pl" 60 "$T" "$X" > out.txt 2> err.txt || rc=$?
eq "$rc" "1" "exit status of xsltproc without arguments"
empty err.txt "stderr of xsltproc without arguments"
has out.txt "Usage: $X [options] stylesheet file [file ...]" "the usage of xsltproc"
has out.txt '--nonet : refuse to fetch DTDs or entities over network' "the usage of xsltproc"
has out.txt 'file:///etc/xml/catalog are activated by default' "the usage of xsltproc"
has out.txt '--profile or --norman : dump profiling information' "the usage of xsltproc"
# An option it does not know: the name on stderr, the usage, status 3.
run 3 "xsltproc --no-such-option" --no-such-option params.xsl doc.xml
has err.txt 'Unknown option --no-such-option' "the message for an unknown option"
# What is registered: the EXSLT functions and elements, without crypto.
run 0 "xsltproc --dumpextensions" --dumpextensions
empty err.txt "stderr of xsltproc --dumpextensions"
has out.txt 'Registered extension functions:' "the list of extensions"
for f in '{http://exslt.org/common}node-set' '{http://exslt.org/strings}tokenize' \
    '{http://exslt.org/math}max' '{http://exslt.org/sets}distinct' \
    '{http://exslt.org/dates-and-times}date-time' \
    '{http://exslt.org/functions}function' '{http://exslt.org/common}document'; do
  has out.txt "$f" "the list of extensions"
done
eq "$(grep -c 'exslt.org/crypto' out.txt || true)" "0" "crypto functions in the list of extensions"

# 2. The manual page, as staged.
manpage "$P/share/man/man1/xsltproc.1"

# 3. The identity transform gives the document back byte for byte: the
# declaration, attributes, a comment, a processing instruction, text with
# &lt; and &amp;, and one newline after the root element.
t doc.xml "the identity transform" identity.xsl doc.xml
# Templates with a mode, xsl:for-each, xsl:sort (numbers ascending and
# descending with a second key, and the same attribute as text), xsl:if,
# xsl:choose, xsl:variable, xsl:value-of. The stylesheet's name is longer
# than HP's FILENAME_MAX, like the directory it is in.
t a-long-stylesheet-name.want "templates, for-each, sort, if, choose, variable" \
  a-long-stylesheet-name.xsl doc.xml
# The document from standard input, for the file name "-".
RUN_STDIN="$T/doc.xml"
export RUN_STDIN
t a-long-stylesheet-name.want "a document from standard input" a-long-stylesheet-name.xsl -
unset RUN_STDIN || true
# xsl:sort with lang="en": no locale in this build, so the order is that
# of the code points, capitals first, and nothing is said about it. (A
# build with locales gives "a;b;B;C;", which is what the workstation's
# does.)
run 0 "xsl:sort with lang" sort-lang.xsl sort-lang.xml
empty err.txt "stderr of xsl:sort with lang"
eq "$(cat out.txt)" "B;C;a;b;" "xsl:sort with lang, by code points"

# 4. Parameters: the defaults of the stylesheet, --stringparam with a
# blank and an apostrophe, --param with an expression, --param with an
# expression on the document and --stringparam with double quotes. A
# string with both kinds of quotes is refused with status 8.
t params-0.want "the defaults of the parameters" params.xsl doc.xml
t params-1.want "--stringparam and --param" \
  --stringparam who "it's here" --param n "6 * 7" params.xsl doc.xml
t params-2.want "--param on the document, --stringparam with quotes" \
  --param n "count(/inventory/item)" --stringparam who 'say "hi"' params.xsl doc.xml
run 8 "--stringparam with both kinds of quotes" --stringparam who "a'b\"c" params.xsl doc.xml
has err.txt 'stringparam contains both quote and double-quotes !' "the message for both kinds of quotes"
empty out.txt "stdout for both kinds of quotes"

# 5. The output methods. mkfiles.pl has where each wanted byte is from:
# xml with the declaration and indent="no" (no newline at the end),
# without the declaration, in ISO-8859-1 (libxml2's own code, and a
# character reference for what the encoding lacks) and in KOI8-R (GNU
# libiconv); html with an empty br and hr and no meta element where there
# is no head, and with <meta charset="UTF-8"> where there is one; text.
for n in out-xml out-nodecl out-latin1 out-koi8 out-html out-head out-text; do
  t $n.want "xsl:output, $n.xsl" $n.xsl doc.xml
done

# 6. Numbers: format-number() with grouping, a negative number, a pattern
# for negative numbers, percent, zeros, xsl:decimal-format and 3 * 2**32;
# 2 * 2**32 as a string (libxml2's form, with an exponent) and 2**31 - 2,
# the largest it writes as an integer; 1 div 0, -1 div 0, 0 div 0; sum(),
# round(), floor(), ceiling(), mod.
t numbers.want "numbers" numbers.xsl doc.xml
# xsl:number: level="any" with the formats "1.", "i", "A" and "01",
# level="multiple", level="single", a value in Roman numerals and one
# with a grouping separator.
t numbering.want "xsl:number" numbering.xsl chapters.xml

# 7. document() of a second file, xsl:import and xsl:include of local
# files, import precedence, xsl:apply-imports, xsl:key.
t main.want "document(), xsl:import, xsl:include" main.xsl doc.xml
# XInclude in the document, with and without --xinclude.
t xi-on.want "--xinclude" --xinclude count-c.xsl xi.xml
t xi-off.want "a document with xi:include, without --xinclude" count-c.xsl xi.xml

# 8. EXSLT: exsl:node-set, str:tokenize, str:replace, str:padding,
# str:concat, math:max, math:min, math:power, math:sqrt, math:abs,
# set:distinct, date functions of fixed dates, func:function with
# func:result, and exsl:document, which writes a second file into a
# directory it makes.
t exslt.want "EXSLT" exslt.xsl doc.xml
same made-by-libxslt/written-by-exsl-document.txt exsl-document.want "the file exsl:document wrote"
# The time of now, pinned through SOURCE_DATE_EPOCH (run.pl: RUN_EPOCH),
# and unpinned: this year or later, and the zone "Z" under TZ=UTC0.
RUN_EPOCH=1000000000
export RUN_EPOCH
t now.want "date:date-time() with SOURCE_DATE_EPOCH" now.xsl doc.xml
unset RUN_EPOCH || true
run 0 "date:date-time()" now.xsl doc.xml
empty err.txt "stderr of date:date-time()"
cat out.txt
"$PERL" -e 'my $l = <STDIN>; defined $l && $l =~ /^(\d{4})-\d\d-\d\dT\d\d:\d\d:\d\dZ\n\z/ && $1 >= 2026 or exit 1' < out.txt || {
  echo "SMOKE FAIL: date:date-time() is not a time of 2026 or later that ends in Z"
  exit 1
}
# The crypto functions are not available (--without-crypto), the other
# extensions are; a call of one ends the transformation with status 10
# and libxml2's message. (Not seen on the workstation, whose libexslt has
# them; the message was seen there for a function nobody registered.)
t crypto.want "function-available() for the crypto functions" crypto.xsl doc.xml
run 10 "a call of crypto:md5" crypto-call.xsl doc.xml
has err.txt 'Unregistered function: crypto:md5' "the message for crypto:md5"
empty out.txt "stdout of a call of crypto:md5"

# 9. Errors, with the statuses the manual page documents. xsl:message
# goes to stderr; with terminate="yes" the status is 10 and there is no
# result.
run 0 "xsl:message" note.xsl doc.xml
same out.txt note.want "the output beside xsl:message"
eq "$(cat err.txt)" "a note: 4 items" "xsl:message on stderr"
run 10 "xsl:message terminate=yes" message.xsl doc.xml
empty out.txt "stdout of xsl:message terminate=yes"
same err.txt message.want "stderr of xsl:message terminate=yes"
# A stylesheet that is not well-formed: status 4.
run 4 "a stylesheet that is not well-formed" bad.xsl doc.xml
has err.txt 'bad.xsl:4: parser error' "the parser's message for bad.xsl"
has err.txt 'cannot parse bad.xsl' "xsltproc's message for bad.xsl"
empty out.txt "stdout for bad.xsl"
# A well-formed one that does not compile: status 5.
run 5 "a stylesheet that does not compile" invalid.xsl doc.xml
has err.txt 'xsl:value-of : select is missing' "the message for invalid.xsl"
# A document that is not well-formed: status 6.
run 6 "a document that is not well-formed" identity.xsl bad-doc.xml
has err.txt 'unable to parse bad-doc.xml' "xsltproc's message for bad-doc.xml"
# An error while transforming: status 9, and a message of 359 bytes that
# arrives whole (XSLT_GET_VAR_STR with a vsnprintf() that returns -1).
run 9 "xsl:element with a name that is no QName" qname.xsl doc.xml
has err.txt 'runtime error: file qname.xsl line 5 element element' "where the error was"
has err.txt "$(cat qname.want)" "the whole message about the name"

# 10. One output written with -o (the name is longer than 14 characters)
# and one captured with a plain "> file", both compared with the same
# wanted bytes. Every "run" above is of the second kind.
run 0 "xsltproc -o" -o output-file-with-a-long-name.txt a-long-stylesheet-name.xsl doc.xml
empty out.txt "stdout of xsltproc -o"
empty err.txt "stderr of xsltproc -o"
same output-file-with-a-long-name.txt a-long-stylesheet-name.want "the file written with -o"
rc=0
lint 60 a-long-stylesheet-name.xsl doc.xml > plain-output-with-a-long-name.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of xsltproc with stdout in a file"
same plain-output-with-a-long-name.txt a-long-stylesheet-name.want "the file written through stdout"
# --profile and --timing: the result on stdout as before, the table and
# the times on stderr (the profiler's clock is gettimeofday()).
run 0 "xsltproc --profile" --profile a-long-stylesheet-name.xsl doc.xml
same out.txt a-long-stylesheet-name.want "the result under --profile"
has err.txt 'Calls Tot 100us Avg' "the head of the profile"
has err.txt 'item[pair]' "a template with its mode in the profile"
run 0 "xsltproc --timing" --timing a-long-stylesheet-name.xsl doc.xml
same out.txt a-long-stylesheet-name.want "the result under --timing"
has err.txt 'Applying stylesheet took ' "the times of --timing"

# 11. A program compiled against the staged headers and linked with the
# staged archives, through the directories and in the order README.hpux
# gives (the staged ones in place of /opt): recipes/libxslt/link.c applies
# a stylesheet held in memory, with a numeric sort and math:max().
cp "$R/libxslt-link.c" link.c
"$CC" -O2 -I"$P/include" -I"$XINC" -o link link.c \
  -L"$P/lib" -lexslt -lxslt -L"$K/lib" -lxml2 -liconv -lhpuxc99 -lm > link.err 2>&1 || {
  cat link.err
  echo "SMOKE FAIL: link.c does not compile or link against the stage"
  exit 1
}
cat link.err
rc=0
"$PERL" "$R/libxslt-run.pl" 60 "$T" "$T/link" > out.txt 2> err.txt || rc=$?
cat out.txt
cat err.txt
eq "$rc" "0" "exit status of the program linked with the stage"
empty err.txt "stderr of the program linked with the stage"
eq "$(cat out.txt)" "9 10 100 max 100 | libxslt ${VER} libexslt ${EXSLTVER} libxml2 ${XMLDOT}" \
  "what the program linked with the stage printed"
# xslt-config, as rewritten: the installed directories, in ld's order.
# Its last lines put every -L first and keep the libraries in order.
rc=0
"$PERL" "$R/libxslt-run.pl" 60 "$T" /usr/bin/sh "$P/bin/xslt-config" --version > out.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of xslt-config --version"
eq "$(cat out.txt)" "${VER}" "xslt-config --version"
rc=0
"$PERL" "$R/libxslt-run.pl" 60 "$T" /usr/bin/sh "$P/bin/xslt-config" --cflags > out.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of xslt-config --cflags"
eq "$(echo $(cat out.txt))" "-I/opt/libxml2/include/libxml2 -I/opt/libxslt/include" "xslt-config --cflags"
rc=0
"$PERL" "$R/libxslt-run.pl" 60 "$T" /usr/bin/sh "$P/bin/xslt-config" --libs > out.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of xslt-config --libs"
empty err.txt "stderr of xslt-config --libs"
eq "$(echo $(cat out.txt))" "-L/opt/libxslt/lib -L/opt/libxml2/lib -L/opt/libiconv/lib -lxslt -lxml2 -liconv -lhpuxc99 -lm" \
  "xslt-config --libs"
# The two .pc files, read by pkgconf together with the one of libxml2
# they require.
rc=0
PKG_CONFIG_LIBDIR="$P/lib/pkgconfig:$XML/lib/pkgconfig" \
  "$PERL" "$R/libxslt-run.pl" 60 "$T" "$PKGC" --modversion libxslt libexslt > out.txt 2> err.txt || rc=$?
cat out.txt
cat err.txt
eq "$rc" "0" "exit status of pkg-config --modversion"
eq "$(echo $(cat out.txt))" "${VER} ${EXSLTVER}" "pkg-config --modversion libxslt libexslt"
rc=0
PKG_CONFIG_LIBDIR="$P/lib/pkgconfig:$XML/lib/pkgconfig" \
  "$PERL" "$R/libxslt-run.pl" 60 "$T" "$PKGC" --libs libexslt > out.txt 2> err.txt || rc=$?
cat out.txt
cat err.txt
eq "$rc" "0" "exit status of pkg-config --libs libexslt"
has out.txt '-lexslt' "pkg-config --libs libexslt"
has out.txt '-lxslt' "pkg-config --libs libexslt"
has out.txt '-lxml2' "pkg-config --libs libexslt"

# Every file the checks wrote, by name. mkfiles.txt lists the 57 of
# mkfiles.pl.
for f in $(cat mkfiles.txt); do
  case "$f" in
    *.xml|*.xsl|*.want) rm -f "${T:?}/$f" ;;
    *) echo "SMOKE FAIL: mkfiles.pl named [$f]"; exit 1 ;;
  esac
done
rm -f "${T:?}/made-by-libxslt/written-by-exsl-document.txt"
rmdir "$T/made-by-libxslt" || { echo "SMOKE FAIL: exsl:document left more than its one file:"; ls -la "$T/made-by-libxslt"; exit 1; }
for f in mkfiles.txt env.txt xsltproc.raw xsltproc.1 man.err man.txt man.body \
    c99fmt.txt probe.c probe probe.err probe.out probe.txt probe.want \
    config.txt implicit.txt xslt-config.new files.txt files.list files.want \
    imports.txt net.txt nm.txt out.txt err.txt \
    output-file-with-a-long-name.txt plain-output-with-a-long-name.txt \
    link.c link link.err; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
# Anything else in there is a file the test did not expect.
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# The program may not load a library from outside /usr/lib: not from the
# build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# The printf gate. xsltproc holds tools/hpuxc99.c (libxml2.a calls it), so
# the tool passes over its C99 formats, which are libxml2's; those of
# libxslt were looked for in the sources before the compile, and there are
# none. What the tool can still report is "%lc", from a pattern over
# "strings -a", which also prints chance bytes of the code. The sources
# of libxslt have no %lc either (the same scan), and libxml2 prints
# through libhpuxc99.a (asked of its archive at the top). So: status 0
# passes; status 1 passes only if every line is of that kind and none
# says "calls libc"; status 2 means that nothing was looked at.
rc=0
report=$(sh /sd/xfer/tools/depot-printf.sh "$P" 2>&1) || rc=$?
if [ -n "$report" ]; then
  echo "$report"
fi
echo "depot-printf.sh: exit $rc"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-printf.sh did not look at the depot"
  exit 1
fi
if [ "$rc" = 1 ]; then
  other=$(echo "$report" | grep -v -c 'formats with %lc$' || true)
  if [ "$other" != 0 ]; then
    echo "depot-printf.sh reports $other lines that are not about %lc: a program gives a C99 format to the libc"
    exit 1
  fi
  echo "depot-printf.sh: only %lc, which no source of libxslt has (the scan before the compile)"
fi
# libxslt.h sets _FILE_OFFSET_BITS to 64: no 32-bit pread or pwrite beside
# the 64-bit calls. And no program imports the iconv of the libc.
sh /sd/xfer/tools/depot-pread.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp "$R/libxslt.psf" "$PSF"
for cs in libxslt.configure libxslt.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/libxslt-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/libxslt-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/libxslt-build.status
trap - EXIT
