#!/bin/sh
# Build libxml2 2.15.4: the XML library as a static archive, with its two
# programs xmllint and xmlcatalog. 11.11 ships none of the three; the depot
# links the programs and their manual pages into /usr/local.
#
# Written from the source and from the traps in README: every expected
# answer of the smoke test below was read from the source of 2.15.4, and
# most were also seen from the xmllint 2.15.2 of the workstation's own
# distribution (a little-endian build with threads, zlib and glibc's
# iconv, so it says nothing about this host).
#
# The fourth run on the build host built the depot (2026-12-25). What
# stopped the first three was not libxml2:
# - configure ended in "pkg-config not found" (PKG_CONFIG, below);
# - a check of this recipe trimmed a joined line with HP's sed, which
#   prints nothing for a last line without a newline (the WITH_ lines,
#   below);
# - recipes/libxml2/run.pl deleted XML_DEBUG_CATALOG in perl, which on
#   this host leaves the name set and empty, and every xmllint then ended
#   its output with "Catalogs cleanup" (part 0 of the smoke test).
# No expected answer of the smoke test had to be changed.
#
# Source:
#   https://download.gnome.org/sources/libxml2/2.15/libxml2-2.15.4.tar.xz
#     sha256 98087fd181d9070724f3fbc65c7377db03038eb92bd882374daff44940138821
#   2.15.4 is the newest release there (NEWS: "v2.15.4: Sep 01 2026"; the
#   directory's LATEST-IS-2.15.4, and no series above 2.15, read on
#   2026-12-25). The sha256 is the line for
#   this file in libxml2-2.15.4.sha256sum of the same directory, fetched
#   over https beside the archive and compared on the workstation. GNOME
#   publishes no signature for the file: the checksum says that the archive
#   is the one the download server lists, no more. The recipe compares the
#   sha256 again, and the cksum.
#
# One depot under /opt/libxml2:
#   bin/xmllint bin/xmlcatalog bin/xml2-config
#   lib/libxml2.a lib/libhpuxc99.a lib/pkgconfig/libxml-2.0.pc
#   include/libxml2/libxml/*.h
#   share/man/man1/xmllint.1 xmlcatalog.1 xml2-config.1
#   share/doc/libxml2/Copyright README.md README.hpux
# /usr/local/bin gets xmllint and xmlcatalog, /usr/local/man/man1 their two
# pages. xml2-config is not linked: a build names it by its path.
#
# What is built, and why:
# - Static only (--disable-shared --enable-static; configure.ac has
#   LT_INIT([disable-static]), so the archive has to be asked for).
# - iconv: GNU libiconv, from the archive of the libiconv depot
#   (--with-iconv=/opt/libiconv, whose lib holds libiconv.a and
#   libcharset.a and no .sl). Not the libc iconv: encoding.c opens every
#   converter as iconv_open("UTF-8", name) and iconv_open(name, "UTF-8"),
#   the 11.11 libc calls that codeset "utf8" and has no UCS-4, and it
#   faults on a null input pointer (README). Not "none": without iconv the
#   library reads UTF-8, UTF-16, ASCII, ISO-8859-x and windows-1252 from
#   tables of its own and nothing else. With iconv on, encoding.c leaves
#   ISO-8859-2 to -16 to iconv as well (MAKE_ISO_HANDLER), so the smoke
#   test proves the choice with ISO-8859-15 read, Shift_JIS written and
#   UCS-4 read in both byte orders, and tools/depot-iconv.sh shows that no
#   program imports the libc iconv. A program linked with libxml2.a needs
#   /opt/libiconv/lib/libiconv.a at link time and nothing of it later.
# - No zlib (--without-zlib, which is also upstream's default since 2.15:
#   "use libz in DIR (off)"). It would let xmllint read a .gz file and
#   write one with --compress; "gzip -dc file | xmllint -" does the first.
#   The price would be -lz in the link line of everything that uses
#   libxml2.a, from a directory where ld takes libz.sl before libz.a
#   (README), so every such program would load /opt/zlib/lib/libz.sl.
# - The HTTP client is gone from libxml2 (2.15 keeps --with-http only as
#   "ABI compatibility for removed HTTP support", off), and so is FTP;
#   there is no lzma option either. No source file of the library or of
#   the two programs calls socket(), connect() or a name lookup. --nonet
#   remains as a parser option that refuses http:// and ftp:// names.
# - No threads (--without-threads): the locks compile to nothing and
#   nothing is linked with libpthread. A program with threads has to keep
#   libxml2 to one of them.
# - No loadable modules (--without-modules: no shl_load), no Python, no
#   ICU, no readline and no history in xmllint --shell (the shell reads
#   lines with fgets), no docs target (it wants xsltproc and doxygen).
# - Schematron stays off and the debug module on, upstream's defaults.
# - --sysconfdir=/etc: the catalog the library opens when XML_CATALOG_FILES
#   is not set is file:///etc/xml/catalog, the name every other system
#   uses. 11.11 has no such file and the depot installs none.
# - --disable-maintainer-mode: configure.ac has AM_MAINTAINER_MODE([enable]),
#   and no rule may go looking for automake here.
#
# printf. No format of the sources has a C99 length modifier (j, t, z; the
# scan runs again below), but the return value of snprintf() is used as a
# length, and the 11.11 libc returns -1 where C99 returns the length:
# - xmlschemastypes.c, xmlSchemaNewMinLengthFacet():
#     bufsize = snprintf(NULL, 0, "%+d.0", value) + 1;
#   called from xmlSchemaInitTypes() for the built-in list types. With the
#   libc that is a buffer of no bytes, and --schema and --relaxng start
#   from there.
# - xmlschemastypes.c, xmlSchemaValDecimalCompareWithInteger(): the digits
#   of an integer are counted as snprintf(buf, ...) - 3.
# - xpath.c, xmlXPathFormatNumber(): walks back from the size returned.
# - xmlstring.c, xmlStrVASPrintf(), which formats every error message:
#   measures with a buffer of one byte. It has a second way for a libc
#   that returns -1, by doubling a buffer; nobody has run that here.
# - GCC 9.5 knows what snprintf() returns under C99 and compiles on that.
# So the library and the programs are compiled with the printf names of
# tools/hpuxc99.h and linked with libhpuxc99.a, and tools/depot-printf.sh
# -t looks at every object. The header's last line, "#define iconv
# hpux_iconv", is left out: it is for the libc iconv, and GNU libiconv's
# <iconv.h> has a #define iconv of its own.
# A library cannot keep the shim to itself: libxml2.a calls hpux_snprintf()
# and the rest. The depot therefore carries lib/libhpuxc99.a beside it (as
# the tcpdump depot does for libpcap.a), and xml2-config --libs and the .pc
# file end in -lhpuxc99. share/doc/libxml2/README.hpux says so.
#
# What else the source wants of the host:
# - NaN and infinity. xpath.c and xmlschemastypes.c take NAN and INFINITY
#   when <math.h> has both as macros and compute 0.0 / zero and 1.0 / zero
#   otherwise; xmlXPathIsNaN() and xmlXPathIsInf() use isnan() and isinf()
#   only where they are macros, else !(val == val) and a comparison with
#   the infinity. /usr/include/math.h defines neither macro pair, so the
#   second way is the likely one. Of libm the library calls floor(),
#   ceil(), fmod(), pow(), log10() and fabs() and nothing newer (round()
#   and trunc() are done with floor(); copysign() is behind #ifdef _AIX).
#   recipes/libxml2/probe.c copies those lines and runs them before
#   configure, with the flags and libraries of the build.
# - Numbers as text. XPath numbers are read by the library's own code
#   (no strtod()). xmllint --xpath prints a number with "%0g";
#   string() goes through "%0.*f" and "%*.*e" and trims the result.
#   xs:float and xs:double are read with sscanf(). The probe prints each.
# - A seed for the dictionary hash. dict.c, xmlInitRandom(): getentropy()
#   where <sys/random.h> declares it, else time(NULL) mixed with the
#   addresses of a function, a global and a stack variable. 11.11 has no
#   getentropy(); the source has no /dev/urandom ("TODO: Fallback to
#   /dev/urandom") and never asks prngd. Nothing blocks, and the seed is
#   weak: the hash tables of a process are as guessable as its start time.
# - <stdint.h>: GCC's own (the host has none in /usr/include). libxml.h
#   wants intptr_t, timsort.h uint64_t.
# - mmap() for xmllint --memory (configure asks for the declaration) and
#   gettimeofday() for --timing; no ftime(). Both are in the libc.
# - No 64-bit multiplication by a constant over 32 bits: tools/src-mul64.sh
#   over *.c, *.h, include/libxml, include/private and codegen/*.inc lists
#   nothing, so GCC 9.5 does not sit on a file for that.
# - Byte order. UTF-16 and UCS-4 are the encodings where a big-endian host
#   takes other branches: xmlInitEncodingInternal() tests the order once,
#   and UTF16LEToUTF8(), UTF16BEToUTF8() and their reverses swap by it.
#   The smoke test reads UTF-16 with a byte order mark in both orders and
#   a surrogate pair, writes "UTF-16" (FF FE and little-endian units on
#   every host, UTF8ToUTF16()) and "UTF-16BE", and reads UCS-4 in both
#   orders through iconv.
# - None of strtoll(), strtoull(), strndup(), strnlen(), getline(),
#   setenv(), strerror_r(), asprintf(), getopt_long() or timegm() is called.
#
# The manuals. doc/ has xml2-config.1 and, for the two programs, DocBook
# only; the makefile turns that into man pages with xsltproc and
# stylesheets it names by an http address. recipes/libxml2/docbook2man.pl
# writes the two pages here, tools/man-hpux.pl -s reads them, and they are
# formatted the way HP's man does before the compile and again from the
# stage.
#
# The smoke test runs the staged programs with a time limit each
# (recipes/libxml2/run.pl), with --nonet on every xmllint, with
# XML_CATALOG_FILES empty or naming a catalog of the scratch directory, and
# with no document that names a file outside that directory. The one
# address in any of the files is the DOCTYPE line xmlcatalog --create
# writes into a new catalog; catalog.c reads a catalog without its DTD.
#
# Not run here: the package's own tests. recipes/libxml2/check.sh is the
# separate job for "make check".
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/libxml2-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.15.4
# LIBXML_VERSION_NUMBER: 2 * 10000 + 15 * 100 + 4.
VERNUM=21504
SRC=/build/src/libxml2-${VER}
STAGE=/build/pkg/libxml2-${VER}
DEPOT=/build/depots/libxml2-${VER}
PSF=/build/src/libxml2.psf
P="$STAGE/opt/libxml2"
X="$P/bin/xmllint"
XC="$P/bin/xmlcatalog"
# The printf shim, and the header made from it.
C99=/build/src/libxml2-hpuxc99
K=/build/src/libxml2-compat
T=/build/tmp/libxml2-check.$$
ICONV=/opt/libiconv
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
# configure stops without a pkg-config program, whatever is switched off
# (see the configure step). The pkgconf recipe has one.
PKGC=/opt/pkgconf/bin/pkg-config
[ -x "$PKGC" ] || PKGC=/build/pkg/pkgconf-3.0.11/opt/pkgconf/bin/pkg-config
# What xmllint --version is to list for the options given to configure
# below: showVersion() in xmllint.c prints one word for each feature
# xmlHasFeature() knows, in this order, and "Regexps Automata" as a pair.
FEATURES="Tree Output Push Reader Patterns Writer SAXv1 DTDValid HTML C14N Catalog XPath XPointer XInclude Iconv ISO8859X Regexps Automata RelaxNG Schemas Debug"
# The same as configure's substitutions in the Makefile, in its order.
WITHS="WITH_C14N=1 WITH_CATALOG=1 WITH_DEBUG=1 WITH_HTML=1 WITH_HTTP=0 WITH_ICONV=1 WITH_ICU=0 WITH_ISO8859X=1 WITH_MODULES=0 WITH_OUTPUT=1 WITH_PATTERN=1 WITH_PUSH=1 WITH_READER=1 WITH_REGEXPS=1 WITH_RELAXNG=1 WITH_SAX1=1 WITH_SCHEMAS=1 WITH_SCHEMATRON=0 WITH_THREADS=0 WITH_THREAD_ALLOC=0 WITH_VALID=1 WITH_WRITER=1 WITH_XINCLUDE=1 WITH_XPATH=1 WITH_XPTR=1 WITH_ZLIB=0"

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
# From here on: the manual pages and libhpuxc99.a are made long before the
# stage and copied into it with the modes they were made with.
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$XZ" "$GTAR" /usr/ccs/bin/nm \
    /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find sort; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in /sd/xfer/src/libxml2-${VER}.tar.xz \
    $R/libxml2-probe.c $R/libxml2-link.c $R/libxml2-run.pl \
    $R/libxml2-mkdocs.pl $R/libxml2-docbook2man.pl \
    $R/libxml2.psf $R/libxml2.configure $R/libxml2.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c \
    /sd/xfer/tools/hpuxc99.h /sd/xfer/tools/hpuxc99-iconv.c \
    /sd/xfer/tools/hpuxc99-test.c /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh \
    "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest is the libiconv depot)"
    exit 1
  fi
done
if [ ! -x "$PKGC" ]; then
  echo "REFUSE: no pkg-config. Install the pkgconf depot or build its recipe first."
  exit 1
fi
# -L/opt/libiconv/lib is to find the archive and nothing ld likes better.
if ls "$ICONV/lib" | grep '\.sl' > /dev/null; then
  ls -l "$ICONV/lib"
  echo "REFUSE: $ICONV/lib holds a shared library; ld would take it before libiconv.a"
  exit 1
fi
for f in run.pl mkdocs.pl docbook2man.pl; do
  "$PERL" -c "$R/libxml2-$f"
done

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < /sd/xfer/src/libxml2-${VER}.tar.xz | awk '{ print $1, $2 }')" "2138999119 3177444" \
  "cksum and size of libxml2-${VER}.tar.xz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  /sd/xfer/src/libxml2-${VER}.tar.xz 2> /dev/null) || sum=
eq "$sum" "98087fd181d9070724f3fbc65c7377db03038eb92bd882374daff44940138821" \
  "sha256 of libxml2-${VER}.tar.xz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T" "$K"
# The host has no GNU mkdir on this path, so configure takes "install-sh
# -d" for MKDIR_P, and install-sh tries its mkdir in ${TMPDIR-/tmp} first
# (a directory it makes and removes). The compiler's temporary files go
# the same way. Both stay under /build.
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of xz (README).
"$XZ" -dc /sd/xfer/src/libxml2-${VER}.tar.xz > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure xmllint.c xmlcatalog.c encoding.c xpath.c Copyright \
    doc/xmllint.xml doc/xmlcatalog.xml doc/xml2-config.1; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0
# What the library reads from the environment (every getenv() of the
# library and of xmllint.c). run.pl refuses to start anything without
# XML_CATALOG_FILES. "|| true": unset of an unset variable returns 1.
XML_CATALOG_FILES=
export XML_CATALOG_FILES
unset SGML_CATALOG_FILES XML_DEBUG_CATALOG XMLLINT_INDENT RNG_INCLUDE_LIMIT RUN_STDIN || true

# lint <seconds> <argument>...: the staged xmllint, started from the
# scratch directory with a time limit. --nonet is on every one of them.
lint() {
  secs=$1
  shift
  "$PERL" "$R/libxml2-run.pl" "$secs" "$T" "$X" --nonet "$@"
}
# run <status> <what> <argument>...: lint, with stdout in out.txt and
# stderr in err.txt, and the exit status it has to have.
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
# cat1 <status> <what> <argument>...: the same for the staged xmlcatalog.
cat1() {
  want=$1
  what=$2
  shift 2
  rc=0
  "$PERL" "$R/libxml2-run.pl" 60 "$T" "$XC" "$@" > out.txt 2> err.txt || rc=$?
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

# mancheck <page> <last section heading> <phrase>...: the page as HP's man
# would format it. No line on stderr, the last heading is there (nroff
# stops printing at what it cannot read), and each phrase is in the text.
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
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' -- "$@" < man.txt
}

# Three cheap steps nobody has seen on this host come before the compile.
#
# 1. The manual pages. docbook2man.pl ends with status 1 at anything in
# the DocBook it does not know; man-hpux.pl -s at anything HP's nroff
# would drop. Each in a step of its own, so that neither status is lost.
# The phrases have the signs that go missing first: the two hyphens of an
# option, double quotes, an apostrophe, brackets. Every hyphen in a phrase
# is one the page writes as \-: nroff may break a line after a plain one.
# The two pages made here turn hyphenation off (.nh). xml2-config.1 is
# upstream's and does not: its two phrases stand at the start of an output
# line, where nroff has no reason to divide a word.
echo "== manual pages: $(date)"
for m in xmllint xmlcatalog; do
  "$PERL" "$R/libxml2-docbook2man.pl" "libxml2 ${VER}" < "$SRC/doc/$m.xml" > "$T/$m.raw"
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/$m.raw" > "$T/$m.1"
done
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/doc/xml2-config.1" > "$T/xml2-config.1"
# The headings the pages end with: docbook2man.pl puts the copyright years
# of <refentryinfo> last, xml2-config.1 ends with its AUTHOR.
eq "$(grep '^\.SH ' "$T/xmllint.1" | tail -n 1)" ".SH COPYRIGHT" "the last heading of xmllint.1"
eq "$(grep '^\.SH ' "$T/xmlcatalog.1" | tail -n 1)" ".SH COPYRIGHT" "the last heading of xmlcatalog.1"
eq "$(grep '^\.SH ' "$T/xml2-config.1" | tail -n 1)" ".SH AUTHOR" "the last heading of xml2-config.1"
# xmllint.xml of 2.15.4 has ten <refsect1> and xmlcatalog.xml six; NAME,
# SYNOPSIS, the authors and the copyright make that 14 and 10 headings.
eq "$(grep -c '^\.SH ' "$T/xmllint.1" || true)" "14" "headings of xmllint.1"
eq "$(grep -c '^\.SH ' "$T/xmlcatalog.1" || true)" "10" "headings of xmlcatalog.1"
mancheck "$T/xmllint.1" "COPYRIGHT" '--xpath "XPath_expression"' '("billion laughs")' \
  "Document isn't" 'XML_CATALOG_FILES' '{XML-FILE(S)... | -}' 'Copyright (C) 2001, 2004'
mancheck "$T/xmlcatalog.1" "COPYRIGHT" '--add TYPE ORIG REPLACE' "James Clark's SGML catalog page" \
  'expressed as ""' '{CATALOGFILE} {ENTITIES}...'
mancheck "$T/xml2-config.1" "AUTHOR" '[--prefix[=DIR]] [--libs]' \
  '--prefix=PREFIX'

# 2. The printf of the build: tools/hpuxc99.c, and its header without the
# line for the libc iconv (see the head of this file).
echo "== printf shim: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
grep -v '^#define iconv' "$C99/hpuxc99.h" > "$K/hpuxc99-printf.h" || {
  echo "FAIL: nothing of $C99/hpuxc99.h is left"
  exit 1
}
eq "$(grep -c '^#define ' "$K/hpuxc99-printf.h" || true)" "8" "defines in hpuxc99-printf.h"
eq "$(grep -c '^#define v*f*s*n*printf' "$K/hpuxc99-printf.h" || true)" "8" "printf defines in hpuxc99-printf.h"
eq "$(grep -c '#include' "$K/hpuxc99-printf.h" || true)" "0" "#include lines in hpuxc99-printf.h"

# The 11.11 printf does not know the C99 length modifiers. The sources of
# the library and of the two programs have no such format (the scan of
# recipes/lynx); what the test programs print is no concern of the depot.
"$PERL" -ne 'print "$ARGV:$.: $_" if /%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  "$SRC"/HTMLparser.c "$SRC"/HTMLtree.c "$SRC"/SAX2.c "$SRC"/buf.c \
  "$SRC"/c14n.c "$SRC"/catalog.c "$SRC"/chvalid.c "$SRC"/debugXML.c \
  "$SRC"/dict.c "$SRC"/encoding.c "$SRC"/entities.c "$SRC"/error.c \
  "$SRC"/globals.c "$SRC"/hash.c "$SRC"/lintmain.c "$SRC"/list.c \
  "$SRC"/parser.c "$SRC"/parserInternals.c "$SRC"/pattern.c \
  "$SRC"/relaxng.c "$SRC"/shell.c "$SRC"/threads.c "$SRC"/tree.c \
  "$SRC"/uri.c "$SRC"/valid.c "$SRC"/xinclude.c "$SRC"/xlink.c \
  "$SRC"/xmlIO.c "$SRC"/xmlcatalog.c "$SRC"/xmllint.c "$SRC"/xmlmemory.c \
  "$SRC"/xmlreader.c "$SRC"/xmlregexp.c "$SRC"/xmlsave.c \
  "$SRC"/xmlschemas.c "$SRC"/xmlschemastypes.c "$SRC"/xmlstring.c \
  "$SRC"/xmlwriter.c "$SRC"/xpath.c "$SRC"/xpointer.c "$SRC"/timsort.h \
  "$SRC"/libxml.h > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "0" "lines of the sources with a C99-only printf format"

# 3. recipes/libxml2/probe.c: NaN and infinity the way xpath.c makes and
# tests them, the libm functions it calls, the formats of numbers, what
# snprintf() returns through the shim, <stdint.h>, the byte order,
# gettimeofday(), mmap() and four conversions of GNU libiconv. The flags
# are those of the build; libxml.h sets the two file-offset macros.
echo "== probe: $(date)"
cp "$R/libxml2-probe.c" "$T/probe.c"
"$CC" -O2 -D_LARGEFILE_SOURCE -D_FILE_OFFSET_BITS=64 -include "$K/hpuxc99-printf.h" \
  -I"$ICONV/include" -o "$T/probe" "$T/probe.c" \
  -L"$ICONV/lib" -liconv -lm -L"$C99" -lhpuxc99 > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: probe.c does not compile or link with the flags of the build"
  exit 1
}
cat "$T/probe.err"
rc=0
"$PERL" "$R/libxml2-run.pl" 60 "$T" "$T/probe" "$T/probe.c" > "$T/probe.out" 2> "$T/probe.txt" || rc=$?
cat "$T/probe.out"
cat "$T/probe.txt"
eq "$rc" "0" "exit status of the probe"
# The answers the library depends on. A missing one is printed. The lines
# about the macros of <math.h> are for the log only: either way is in the
# source. So are the sizes of long, size_t, off_t and time_t, three
# conversions more, and fmod() of an infinity and floor() of a NaN, which
# XPath meets only in "(1 div 0) mod 2" and the like.
cat > "$T/probe.want" << 'EOF'
probe: DBL_DIG=15
probe: isnan nan=1 1=0 inf=0
probe: isinf +inf=1 -inf=-1 1=0 nan=0
probe: 1 div 0 isinf=1
probe: -1 div 0 isinf=-1
probe: 0 div 0 isnan=1
probe: inf - inf isnan=1
probe: nan == nan is 0, nan < 1 is 0, nan > 1 is 0
probe: floor(-1.5)=-2 ceil(1.2)=2 fabs(-0.5)=0.5
probe: fmod(5.5,2)=1.5 fmod(-7,3)=-1
probe: pow(10,3)=1000 pow(10,-2)=0.01
probe: (int)log10(123456)=5 (int)log10(0.333)=0
probe: %0g 3.75=3.75 1.25=1.25 2=2 1e10=1e+10 third=0.333333
probe: %0.*f third=0.333333333333333 size=17
probe: %*.*e 1e10=[ 1.00000000000000e+10] size=21
probe: snprintf(NULL, 0, "%+d.0", 1)=4
probe: snprintf(buf, 43, "%+ld.0", 2147483647)=13 [+2147483647.0]
probe: snprintf(small, 4, "abcdefgh")=8 [abc]
probe: vsnprintf(empty, 1, "%s:%d", "file.xml", 12)=11
probe: sscanf %f 1.5e3=1500 (1)
probe: sscanf %lf -2.25=-2.25 (1)
probe: uint64_t=8 intptr_t=4
probe: 1ULL << 40 >> 32 = 256
probe: byte order=big
probe: gettimeofday=0 after 2001
probe: mmap ok, first bytes [/*]
probe: iconv ISO-8859-15 -> UTF-8: e282ac
probe: iconv UCS-4BE -> UTF-8: e282ac
probe: iconv UCS-4LE -> UTF-8: e282ac
probe: iconv UTF-8 -> Shift_JIS: 93fa967b
probe: done
EOF
"$PERL" -e 'open my $g, "<", $ARGV[0] or die "no $ARGV[0]\n"; my %got = map { chomp; ($_ => 1) } <$g>; open my $w, "<", $ARGV[1] or die "no $ARGV[1]\n"; my $bad = 0; while (<$w>) { chomp; next if $got{$_}; print "the probe did not print [$_]\n"; $bad = 1 } exit $bad' \
  "$T/probe.out" "$T/probe.want" || {
  echo "FAIL: the probe's answers are not what the library is built on; see the lines above"
  exit 1
}
eq "$(grep -c '^probe: iconv.h is GNU libiconv 0x' "$T/probe.out" || true)" "1" "the probe's <iconv.h> is GNU libiconv's"

cd "$SRC"
# - CPPFLAGS, LDFLAGS and LIBS: the printf shim, in the form tools/hpuxc99.sh
#   names. configure writes its LIBS into xml2-config and libxml-2.0.pc,
#   which is how -lhpuxc99 gets into the link line of every user.
# - gawk for config.status (README).
# - PKG_CONFIG: the first run on the build host (2026-12-25) ended here in
#   "configure: error: pkg-config not found". 2.15 wants the program even
#   when every library it could ask about is switched off, as below. With
#   those switches it asks nothing; the WITH_ lines checked after configure
#   and the load list at the end would show a library it had found.
# - The options are explained at the head of this file.
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $K/hpuxc99-printf.h" \
  LDFLAGS="-L$C99" LIBS="-lhpuxc99" AWK="$GAWK" PKG_CONFIG="$PKGC" \
  ./configure --prefix=/opt/libxml2 --sysconfdir=/etc \
  --disable-shared --enable-static --disable-dependency-tracking \
  --disable-maintainer-mode --with-iconv="$ICONV" --without-zlib \
  --without-threads --without-modules --without-python --without-icu \
  --without-readline --without-history --without-http --without-docs

# For the log: what configure found of the things that differ on HP-UX.
grep -E '^#define (HAVE_DECL_GETENTROPY|HAVE_DECL_GLOB|HAVE_DECL_MMAP|HAVE_FUNC_ATTRIBUTE_DESTRUCTOR|HAVE_STDINT_H|HAVE_DLOPEN|HAVE_SHLLOAD|HAVE_LIBREADLINE|HAVE_LIBHISTORY|XML_SYSCONFDIR|VERSION) ' config.h || true
grep -E '^(CC|CFLAGS|CPPFLAGS|AM_CFLAGS|LDFLAGS|LIBS|LIBM|XML_PRIVATE_LIBS|XML_LIBS|XML_LIBDIR|XML_INCLUDEDIR|THREAD_LIBS|RDL_LIBS|Z_LIBS) = ' Makefile || true
eq "$(grep -c "^#define VERSION \"${VER}\"" config.h || true)" "1" "VERSION \"${VER}\" in config.h"
# xmllint --memory is compiled only with this one, and the smoke test uses it.
eq "$(grep -c '^#define HAVE_DECL_MMAP 1' config.h || true)" "1" "HAVE_DECL_MMAP 1 in config.h"
# The seed of the hash is time and addresses (dict.c): no getentropy().
eq "$(grep -c '^#define HAVE_DECL_GETENTROPY 0' config.h || true)" "1" "HAVE_DECL_GETENTROPY 0 in config.h"
# timsort.h has uint64_t only with this one.
eq "$(grep -c '^#define HAVE_STDINT_H 1' config.h || true)" "1" "HAVE_STDINT_H 1 in config.h"
eq "$(grep -c '^#define XML_SYSCONFDIR "/etc"' config.h || true)" "1" "XML_SYSCONFDIR \"/etc\" in config.h"
# Every feature switch, as configure settled it.
# The lines are joined by the shell. The second run on the build host
# joined them with tr and trimmed the result with sed, and HP's sed prints
# nothing for a last line that does not end in a newline
# (tools/sed-lastline.sh).
got=$(echo $(grep '^WITH_[A-Z_0-9]* = ' Makefile | tr -d ' '))
eq "$got" "$WITHS" "the WITH_ lines of the Makefile"
# The libraries behind libxml2.a: GNU libiconv by its archive, libm, and
# nothing configure added by itself (no -lz, -lpthread, -ldld, -lreadline).
got=$(grep '^XML_PRIVATE_LIBS = ' Makefile | sed 's/^XML_PRIVATE_LIBS = //' | tr -s ' ' | sed -e 's/^ //' -e 's/ $//')
eq "$got" "-L$ICONV/lib -liconv -lm" "XML_PRIVATE_LIBS in the Makefile"
got=$(grep '^LIBS = ' Makefile | sed 's/^LIBS = //' | tr -s ' ' | sed -e 's/^ //' -e 's/ $//')
eq "$got" "-lhpuxc99" "LIBS in the Makefile"

# V=1: configure.ac has AM_SILENT_RULES([yes]); make.out is to show the
# commands.
echo "== make: $(date)"
"$MAKE" -j1 V=1 > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
echo "== make done: $(date)"
# Every compile had the printf header in front of the source.
echo "compiles in make.out with the printf header: $(grep -c -e "-include $K/hpuxc99-printf.h" make.out || true)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
echo "of them about the visibility attribute, which SOM does not have: $(grep -c 'visibility attribute not supported' make.out || true)"
# A function nobody declared is a function the libc may not have, or one
# whose 64-bit or pointer result is cut to an int.
grep 'implicit declaration' make.out > "$T/implicit.txt" || true
cat "$T/implicit.txt"
eq "$(wc -l < "$T/implicit.txt" | tr -d ' ')" "0" "implicit declarations in make.out"
for f in xmllint xmlcatalog xml2-config libxml-2.0.pc; do
  [ -f "$f" ] || { echo "FAIL: make left no $f"; tail -n 40 make.out; exit 1; }
done

echo "== stage: $(date)"
umask 022
"$MAKE" -j1 V=1 install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 40 install.out; exit 1; }
for f in bin/xmllint bin/xmlcatalog bin/xml2-config lib/libxml2.a \
    lib/pkgconfig/libxml-2.0.pc include/libxml2/libxml/parser.h \
    include/libxml2/libxml/xmlversion.h; do
  [ -f "$P/$f" ] || { echo "FAIL: make install left no $P/$f"; tail -n 40 install.out; exit 1; }
done
# Two files of "make install" stay out of the depot: libtool's .la, which
# names the build's directories, and the CMake description, which knows
# neither the static libiconv nor libhpuxc99.a (and the host has no cmake).
rm -f "${P:?}/lib/libxml2.la"
rm -f "${P:?}/lib/cmake/libxml2/libxml2-config.cmake"
rmdir "$P/lib/cmake/libxml2" "$P/lib/cmake" || {
  echo "FAIL: $P/lib/cmake is not the one file libxml2-config.cmake that make install was read to put there"
  ls -l "$P/lib"
  exit 1
}
# The printf functions the archive was compiled for.
cp "$C99/libhpuxc99.a" "$P/lib/libhpuxc99.a"
chmod 644 "$P/lib/libhpuxc99.a"
mkdir -p "$P/share/man/man1" "$P/share/doc/libxml2"
for m in xmllint xmlcatalog xml2-config; do
  cp "$T/$m.1" "$P/share/man/man1/$m.1"
  chmod 644 "$P/share/man/man1/$m.1"
done
for f in Copyright README.md; do
  cp "$f" "$P/share/doc/libxml2/$f"
  chmod 644 "$P/share/doc/libxml2/$f"
done
cat > "$P/share/doc/libxml2/README.hpux" << EOF
libxml2 ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

/opt/libxml2/bin/xmllint and xmlcatalog are linked into /usr/local/bin,
their manual pages into /usr/local/man/man1. "xmllint --version" lists
what this build has.

What it is
  A static library and two programs. No shared library, no threads, no
  loadable modules, no zlib (read a compressed file with
  "gzip -dc file.gz | xmllint -"), no Python, no ICU, no Schematron.
  libxml2 ${VER} has no HTTP or FTP client any more: a document, DTD or
  schema is a local file, or it is found through a catalog.

Encodings
  UTF-8, UTF-16, ASCII, ISO-8859-1 and windows-1252 are the library's own
  code. Everything else is GNU libiconv, which is inside the programs
  (from /opt/libiconv/lib/libiconv.a); the iconv of the HP-UX libc is not
  used.

Catalogs
  XML_CATALOG_FILES names the catalogs, separated by blanks. Without it
  the library looks for /etc/xml/catalog, which HP-UX does not have and
  this depot does not install. "xmlcatalog --noout --create FILE" makes
  one.

Linking a program with the library
  /opt/libxml2/bin/xml2-config --cflags
      -I/opt/libxml2/include/libxml2
  /opt/libxml2/bin/xml2-config --libs
      -L/opt/libxml2/lib -lxml2 -L/opt/libiconv/lib -liconv -lm -lhpuxc99
  lib/pkgconfig/libxml-2.0.pc says the same. The libiconv depot has to be
  installed where the program is linked, not where it runs.

  libhpuxc99.a holds the printf functions the library was compiled for:
  the snprintf() of HP-UX 11.11 returns -1 for a text that does not fit,
  and libxml2 takes lengths from that value. The archive is tools/hpuxc99.c
  of the hpux-depots recipes. A program that brings its own libhpuxc99.a
  can name that one instead.

  The library is not thread-safe in this build: use it from one thread.

The hash seed
  11.11 has no getentropy() and no /dev/urandom. The library seeds its
  hash tables from the time and three addresses of the process
  (xmlInitRandom() in dict.c). Do not rely on it against input that was
  made to collide.

The manual pages
  xmllint(1) and xmlcatalog(1) were made from the DocBook sources of the
  release by recipes/libxml2/docbook2man.pl. Some options they describe
  are not in this build (--compress, --schematron).
EOF

# The depot holds these files and no others.
find "$STAGE" -type f -print | sed "s|^$P/||" | sort > "$T/files.txt"
ls "$SRC/include/libxml" | grep '\.h$' | sed 's|^|include/libxml2/libxml/|' > "$T/files.list"
cat >> "$T/files.list" << 'EOF'
bin/xml2-config
bin/xmlcatalog
bin/xmllint
lib/libhpuxc99.a
lib/libxml2.a
lib/pkgconfig/libxml-2.0.pc
share/doc/libxml2/Copyright
share/doc/libxml2/README.hpux
share/doc/libxml2/README.md
share/man/man1/xml2-config.1
share/man/man1/xmlcatalog.1
share/man/man1/xmllint.1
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
# 45 headers of the release and the xmlversion.h configure wrote.
eq "$(grep -c '^include/libxml2/libxml/' "$T/files.txt" || true)" "46" "headers in the stage"
# No setuid or setgid bit, and nothing that is not a file or a directory.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "links or special files in the stage"
# Nothing that is installed may name the build's directories.
for f in bin/xml2-config lib/pkgconfig/libxml-2.0.pc; do
  eq "$(grep -c '/build' "$P/$f" || true)" "0" "lines of $f that name /build"
done
cat "$P/lib/pkgconfig/libxml-2.0.pc"

echo "== smoke test: $(date)"
cd "$T"

# The programs load the libc, the loader's library and libm (ld takes
# /usr/lib/libm.2 for -lm), nothing else: no libiconv, no libz, no
# libpthread, no library of the compiler, nothing from /opt or /build.
for x in "$X" "$XC"; do
  /usr/ccs/bin/odump -sllibloadlist "$x"
  eq "$(/usr/ccs/bin/odump -sllibloadlist "$x" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld|libm)\.2$')" "0" \
    "other libraries than libc.2, libdld.2 and libm.2 in the load list of $x"
done
# For the log: GNU libiconv is inside xmllint when its symbols name
# libiconv_open(), which is what <iconv.h> of libiconv makes of
# iconv_open(). The proof is in the conversions of part 7 and in
# tools/depot-iconv.sh at the end.
/usr/ccs/bin/nm "$X" > nm.txt 2> /dev/null || true
echo "symbols of xmllint that name libiconv_open: $(grep -c 'libiconv_open' nm.txt || true)"

# 0. What run.pl hands to a child. None of the names it takes out arrives,
# not even with an empty value: an empty XML_DEBUG_CATALOG switches the
# catalog messages on and an empty XMLLINT_INDENT is an indentation of
# nothing (see the note in run.pl about perl and unsetenv()).
rc=0
XML_DEBUG_CATALOG=1 XMLLINT_INDENT=x RUN_STDIN= "$PERL" "$R/libxml2-run.pl" 10 "$T" /usr/bin/env > env.txt || rc=$?
eq "$rc" "0" "exit status of env under run.pl"
eq "$(grep -c -E '^(SGML_CATALOG_FILES|XML_DEBUG_CATALOG|XMLLINT_INDENT|RNG_INCLUDE_LIMIT|RUN_STDIN)=' env.txt || true)" "0" \
  "names in a child's environment that run.pl takes out"
eq "$(grep -c '^XML_CATALOG_FILES=$' env.txt || true)" "1" "XML_CATALOG_FILES, empty, in a child's environment"
eq "$(grep -c "^HOME=$T\$" env.txt || true)" "1" "HOME in a child's environment"

# 1. The version, and the features compiled in against those configured.
# showVersion() in xmllint.c writes to stderr: "<argv[0]>: using libxml
# version <number>", then "   compiled with: " and a word and a blank for
# each feature. Status 0.
run 0 "xmllint --version" --version
empty out.txt "stdout of xmllint --version"
eq "$(sed -n 1p err.txt)" "$X: using libxml version $VERNUM" "the first line of xmllint --version"
eq "$(sed -n 2p err.txt | sed 's/ *$//')" "   compiled with: $FEATURES" "the features of xmllint --version"
eq "$(wc -l < err.txt | tr -d ' ')" "2" "lines of xmllint --version"
# Without a file: the usage on stderr and status 1 (XMLLINT_ERR_UNCLASS).
# It names the catalog the library opens when XML_CATALOG_FILES is unset.
run 1 "xmllint without arguments"
empty out.txt "stdout of xmllint without arguments"
has err.txt 'file:///etc/xml/catalog are activated by default' "the usage of xmllint"
has err.txt '--memory : parse from memory' "the usage of xmllint"

# The documents. No name in them leads out of this directory.
cat > doc.xml << 'EOF'
<?xml version="1.0"?>
<list b="2" a="1"><item id="i1">1.5</item><item id="i2">2.25</item><empty></empty><name>Ada &amp; Bob</name></list>
EOF
cat > bad.xml << 'EOF'
<?xml version="1.0"?>
<list>
  <item>1</item>
  <item>2</wrong>
</list>
EOF

# 2. Well-formed and not. A good document: status 0 and not a byte.
run 0 "a well-formed document" --noout doc.xml
empty out.txt "stdout of xmllint --noout doc.xml"
empty err.txt "stderr of xmllint --noout doc.xml"
# A mismatched tag: status 4, which xmllint(1) documents as "Document isn't
# well-formed or couldn't be read" (XMLLINT_ERR_RDFILE), and the message of
# parser.c, "Opening and ending tag mismatch: %s line %d and %s", behind
# the file name and the line as xmlFormatError() of error.c writes them.
run 4 "a mismatched tag" --noout bad.xml
empty out.txt "stdout of xmllint --noout bad.xml"
eq "$(sed -n 1p err.txt)" "bad.xml:4: parser error : Opening and ending tag mismatch: item line 4 and wrong" \
  "the message for a mismatched tag"
# The line itself and a caret under the place follow.
has err.txt '  <item>2</wrong>' "the context of the message"
has err.txt '^' "the caret of the message"

# 3. --format and --c14n, byte for byte.
# --format: every element on a line of its own, two blanks a level
# (xmlTreeIndentString; XMLLINT_INDENT is not set), the empty element as
# <empty/>, attributes in the order of the document.
cat > format.want << 'EOF'
<?xml version="1.0"?>
<list b="2" a="1">
  <item id="i1">1.5</item>
  <item id="i2">2.25</item>
  <empty/>
  <name>Ada &amp; Bob</name>
</list>
EOF
run 0 "xmllint --format" --format doc.xml
empty err.txt "stderr of xmllint --format"
same out.txt format.want "xmllint --format doc.xml"
# Canonical XML 1.0: no declaration, the attributes sorted by name, the
# empty element as a start and an end tag, and no newline after the root
# (xmllint writes the bytes xmlC14NDocDumpMemory() returns).
printf '%s' '<list a="1" b="2"><item id="i1">1.5</item><item id="i2">2.25</item><empty></empty><name>Ada &amp; Bob</name></list>' > c14n.want
run 0 "xmllint --c14n" --c14n doc.xml
empty err.txt "stderr of xmllint --c14n"
same out.txt c14n.want "xmllint --c14n doc.xml"
# The same tree through the push parser, from memory (mmap), from standard
# input and through the reader.
run 0 "xmllint --push" --push --format doc.xml
same out.txt format.want "xmllint --push --format doc.xml"
run 0 "xmllint --memory" --memory --format doc.xml
empty err.txt "stderr of xmllint --memory"
same out.txt format.want "xmllint --memory --format doc.xml"
RUN_STDIN="$T/doc.xml"
export RUN_STDIN
run 0 "xmllint -" --format -
unset RUN_STDIN
same out.txt format.want "xmllint --format - with the document on standard input"
run 0 "xmllint --stream" --stream --noout doc.xml
empty err.txt "stderr of xmllint --stream"
# --timing: gettimeofday() around each step, "<step> took <n> ms" on stderr.
run 0 "xmllint --timing" --timing --noout doc.xml
eq "$(grep -c -E '^Parsing took [0-9]+ ms$' err.txt || true)" "1" "the line 'Parsing took <n> ms' of xmllint --timing"

# 4. XPath. doXPathDump() in xmllint.c prints a number with "%0g" unless
# it is "NaN", "Infinity" or "-Infinity", a string as it is, a boolean as
# "true" or "false", and each node of a set as XML.
# xp <wanted text> <expression>
xp() {
  run 0 "xmllint --xpath '$2'" --xpath "$2" doc.xml
  empty err.txt "stderr of xmllint --xpath '$2'"
  eq "$(cat out.txt)" "$1" "xmllint --xpath '$2'"
}
xp "2" 'count(/list/item)'
# 1.5 + 2.25, both exact in binary.
xp "3.75" 'sum(/list/item)'
xp "1.25" 'sum(/list/item) div 3'
xp "Ada" 'substring-before(/list/name, " ")'
xp "9" 'string-length(/list/name)'
xp "ADA & BOB" 'translate(/list/name, "abdo", "ABDO")'
xp "true" 'boolean(/list/empty)'
# NaN from a text that is no number and from 0 div 0; the infinities.
xp "NaN" 'number("x")'
xp "NaN" '0 div 0'
xp "NaN" 'sum(/list/*)'
xp "Infinity" '1 div 0'
xp "-Infinity" '-1 div 0'
xp "false" '(0 div 0) = (0 div 0)'
xp "true" '(1 div 0) > 1000000'
# string() of a number is xmlXPathFormatNumber(): the three special names,
# "%0.*f" with DBL_DIG digits less the integer part and the zeros at the
# end taken off, and "%*.*e" above 1E9 with the zeros of the fraction
# taken off.
xp "Infinity" 'string(1 div 0)'
xp "0.333333333333333" 'string(1 div 3)'
xp "-0.5" 'string(-0.5)'
xp "1e+10" 'string(100000 * 100000)'
# round() is floor(x + 0.5) by hand, also for a negative half.
xp "3" 'round(2.5)'
xp "-2" 'round(-2.5)'
xp "-2" 'floor(-1.5)'
xp "2" 'ceiling(1.2)'
# fmod().
xp "1.5" '5.5 mod 2'
xp "-1" '-7 mod 3'
# A node set.
xp '<item id="i2">2.25</item>' '/list/item[2]'
# An empty node set is status 11 and a line on stderr; an expression that
# does not parse is status 10 (XMLLINT_ERR_XPATH_EMPTY, XMLLINT_ERR_XPATH).
run 11 "xmllint --xpath of an empty set" --xpath '//nosuch' doc.xml
empty out.txt "stdout for an empty node set"
eq "$(cat err.txt)" "XPath set is empty" "stderr for an empty node set"
run 10 "xmllint --xpath of a broken expression" --xpath 'count(' doc.xml
has err.txt 'XPath evaluation failure' "stderr for a broken expression"

# 5. DTD validation, with the DTD inside the document.
cat > dtd-ok.xml << 'EOF'
<?xml version="1.0"?>
<!DOCTYPE note [
<!ELEMENT note (to, body)>
<!ELEMENT to (#PCDATA)>
<!ELEMENT body (#PCDATA)>
<!ATTLIST note id ID #REQUIRED>
<!ENTITY who "example.com">
]>
<note id="n1"><to>&who;</to><body>text</body></note>
EOF
sed -e 's|<body>text</body>|<extra>text</extra>|' dtd-ok.xml > dtd-bad.xml
eq "$(grep -c '<extra>text</extra>' dtd-bad.xml || true)" "1" "the undeclared element in dtd-bad.xml"
run 0 "xmllint --valid of a valid document" --valid --noout dtd-ok.xml
empty out.txt "stdout of xmllint --valid"
empty err.txt "stderr of xmllint --valid"
# Status 3 (XMLLINT_ERR_VALID) and both messages of valid.c, each with the
# element it is about: "No declaration for element %s" and "Element %s
# content does not follow the DTD, expecting %s, got %s".
run 3 "xmllint --valid of an invalid document" --valid --noout dtd-bad.xml
has err.txt 'dtd-bad.xml:9: element extra: validity error : No declaration for element extra' \
  "the message for an undeclared element"
has err.txt 'element note: validity error : Element note content does not follow the DTD, expecting (to , body), got (to extra)' \
  "the message for a wrong content"

# 6. XML Schema and RELAX NG, both configured. xs:positiveInteger goes
# through xmlSchemaValDecimalCompareWithInteger(), and compiling any
# schema through xmlSchemaInitTypes(): the two places that take a length
# from snprintf().
cat > s.xsd << 'EOF'
<?xml version="1.0"?>
<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema">
  <xs:element name="order">
    <xs:complexType>
      <xs:sequence>
        <xs:element name="qty" type="xs:positiveInteger"/>
        <xs:element name="price" type="xs:decimal"/>
        <xs:element name="when" type="xs:date"/>
      </xs:sequence>
    </xs:complexType>
  </xs:element>
</xs:schema>
EOF
cat > r.rng << 'EOF'
<?xml version="1.0"?>
<element name="order" xmlns="http://relaxng.org/ns/structure/1.0" datatypeLibrary="http://www.w3.org/2001/XMLSchema-datatypes">
  <element name="qty"><data type="positiveInteger"/></element>
  <element name="price"><data type="decimal"/></element>
  <element name="when"><data type="date"/></element>
</element>
EOF
cat > s-ok.xml << 'EOF'
<?xml version="1.0"?>
<order><qty>3</qty><price>9.50</price><when>2026-12-25</when></order>
EOF
cat > s-bad.xml << 'EOF'
<?xml version="1.0"?>
<order><qty>0</qty><price>9.50</price><when>2026-12-25</when></order>
EOF
# The namespace names in the two schemas are names, compared as text; the
# library opens nothing for them.
# xmllint.c: "%s validates" and "%s fails to validate" on stderr, status 0
# and 3.
run 0 "xmllint --schema of a valid document" --noout --schema s.xsd s-ok.xml
empty out.txt "stdout of xmllint --schema"
eq "$(cat err.txt)" "s-ok.xml validates" "stderr of xmllint --schema for a valid document"
run 3 "xmllint --schema of an invalid document" --noout --schema s.xsd s-bad.xml
has err.txt "s-bad.xml:2: Schemas validity error : Element 'qty': '0' is not a valid value of the atomic type 'xs:positiveInteger'." \
  "the message of xmllint --schema"
has err.txt 's-bad.xml fails to validate' "the verdict of xmllint --schema"
run 0 "xmllint --relaxng of a valid document" --noout --relaxng r.rng s-ok.xml
empty out.txt "stdout of xmllint --relaxng"
eq "$(cat err.txt)" "s-ok.xml validates" "stderr of xmllint --relaxng for a valid document"
# relaxng.c: "Type %s doesn't allow value '%s'".
run 3 "xmllint --relaxng of an invalid document" --noout --relaxng r.rng s-bad.xml
has err.txt "element qty: Relax-NG validity error : Type positiveInteger doesn't allow value '0'" \
  "the message of xmllint --relaxng"
has err.txt 's-bad.xml fails to validate' "the verdict of xmllint --relaxng"

# 7. Encodings. recipes/libxml2/mkdocs.pl writes each document and the
# bytes wanted of it; its head says what is in them.
"$PERL" "$R/libxml2-mkdocs.pl" "$T" > mkdocs.txt
eq "$(wc -l < mkdocs.txt | tr -d ' ')" "16" "files written by mkdocs.pl"
# enc <wanted file> <what> <argument>...
enc() {
  wantfile=$1
  what=$2
  shift 2
  run 0 "$what" "$@"
  empty err.txt "stderr of $what"
  same out.txt "$wantfile" "$what"
}
# The library's own code: ISO-8859-1 read and UTF-8 written, UTF-16 with a
# byte order mark read in both orders (with a surrogate pair), UTF-16
# written with the mark and little-endian units, UTF-16BE written.
enc l1.want "ISO-8859-1 to UTF-8" --encode UTF-8 l1.xml
enc u16.want "UTF-16 with the mark FE FF to UTF-8" --encode UTF-8 u16be.xml
enc u16.want "UTF-16 with the mark FF FE to UTF-8" --encode UTF-8 u16le.xml
enc a16.want "UTF-8 to UTF-16" --encode UTF-16 a.xml
enc a16be.want "UTF-8 to UTF-16BE" --encode UTF-16BE a.xml
# A character the output encoding does not have becomes a reference.
enc l9l1.want "a euro sign to ISO-8859-1" --encode ISO-8859-1 l9.xml
# GNU libiconv, the proof of the iconv that was chosen: none of these
# three encodings is in the library's own tables when iconv is on.
enc l9.want "ISO-8859-15 to UTF-8 (iconv)" --encode UTF-8 l9.xml
enc ja.want "UTF-8 to Shift_JIS (iconv)" --encode Shift_JIS ja.xml
enc u4.want "UCS-4 big-endian to UTF-8 (iconv)" --encode UTF-8 u4be.xml
enc u4.want "UCS-4 little-endian to UTF-8 (iconv)" --encode UTF-8 u4le.xml
# An encoding nobody has: status 6 (XMLLINT_ERR_OUT), nothing written.
run 6 "xmllint --encode of an unknown encoding" --encode NO-SUCH-ENCODING a.xml
empty out.txt "stdout for an unknown encoding"

# 8. Entities. Without --noent a reference to an internal entity stays a
# reference; with it the text is put in.
run 0 "xmllint of a document with an entity" dtd-ok.xml
empty err.txt "stderr of xmllint dtd-ok.xml"
eq "$(tail -n 1 out.txt)" '<note id="n1"><to>&who;</to><body>text</body></note>' "an entity reference without --noent"
has out.txt '<!ENTITY who "example.com">' "the entity declaration in the output"
run 0 "xmllint --noent" --noent dtd-ok.xml
empty err.txt "stderr of xmllint --noent"
eq "$(tail -n 1 out.txt)" '<note id="n1"><to>example.com</to><body>text</body></note>' "an entity reference with --noent"
# XPath sees the text either way.
run 0 "xmllint --xpath over an entity" --xpath 'string(/note/to)' dtd-ok.xml
eq "$(cat out.txt)" "example.com" "string(/note/to)"

# 9. xmlcatalog: a new catalog in this directory, two entries, and what
# each resolves to. --noout writes the catalog back to its file.
cat > note.dtd << 'EOF'
<!ELEMENT note (#PCDATA)>
EOF
cat1 0 "xmlcatalog --create" --noout --create "$T/catalog.xml"
empty out.txt "stdout of xmlcatalog --create"
empty err.txt "stderr of xmlcatalog --create"
has catalog.xml '<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog"/>' "the new catalog"
cat1 0 "xmlcatalog --add public" --noout --add public "-//EXAMPLE//DTD Note 1.0//EN" "file://$T/note.dtd" "$T/catalog.xml"
empty err.txt "stderr of xmlcatalog --add public"
cat1 0 "xmlcatalog --add system" --noout --add system "note-1.0.dtd" "file://$T/note.dtd" "$T/catalog.xml"
empty err.txt "stderr of xmlcatalog --add system"
has catalog.xml "<public publicId=\"-//EXAMPLE//DTD Note 1.0//EN\" uri=\"file://$T/note.dtd\"/>" "the public entry of the catalog"
has catalog.xml "<system systemId=\"note-1.0.dtd\" uri=\"file://$T/note.dtd\"/>" "the system entry of the catalog"
cat1 0 "xmlcatalog resolving a public identifier" "$T/catalog.xml" "-//EXAMPLE//DTD Note 1.0//EN"
eq "$(cat out.txt)" "file://$T/note.dtd" "the public identifier resolved"
cat1 0 "xmlcatalog resolving a system identifier" "$T/catalog.xml" "note-1.0.dtd"
eq "$(cat out.txt)" "file://$T/note.dtd" "the system identifier resolved"
# xmlcatalog.c: "No entry for PUBLIC %s" on stdout and status 4.
cat1 4 "xmlcatalog with an identifier it does not have" "$T/catalog.xml" "-//EXAMPLE//DTD Other//EN"
eq "$(cat out.txt)" "No entry for PUBLIC -//EXAMPLE//DTD Other//EN" "the answer for an unknown identifier"
# xmllint finds the DTD through that catalog: the system identifier of the
# document is a file that does not exist, the public one is in the catalog.
cat > cn.xml << 'EOF'
<?xml version="1.0"?>
<!DOCTYPE note PUBLIC "-//EXAMPLE//DTD Note 1.0//EN" "nowhere.dtd">
<note>x</note>
EOF
XML_CATALOG_FILES="$T/catalog.xml"
export XML_CATALOG_FILES
run 0 "xmllint --valid with the catalog" --valid --noout cn.xml
XML_CATALOG_FILES=
export XML_CATALOG_FILES
empty out.txt "stdout of xmllint --valid with the catalog"
empty err.txt "stderr of xmllint --valid with the catalog"
# Without the catalog the loader is asked for nowhere.dtd and says so.
rc=0
lint 60 --valid --noout cn.xml > out.txt 2> err.txt || rc=$?
echo "xmllint --valid without the catalog: exit $rc"
has err.txt 'nowhere.dtd' "stderr of xmllint --valid without the catalog"
# --nocatalogs with the catalog set is the same as no catalog.
XML_CATALOG_FILES="$T/catalog.xml"
export XML_CATALOG_FILES
rc=0
lint 60 --nocatalogs --valid --noout cn.xml > out.txt 2> err.txt || rc=$?
XML_CATALOG_FILES=
export XML_CATALOG_FILES
has err.txt 'nowhere.dtd' "stderr of xmllint --nocatalogs --valid"

# The shell without readline: commands from standard input, the answers on
# stdout between the prompts.
cat > shell.in << 'EOF'
cat /list/item[1]
bye
EOF
RUN_STDIN="$T/shell.in"
export RUN_STDIN
run 0 "xmllint --shell" --shell doc.xml
unset RUN_STDIN
has out.txt '<item id="i1">1.5</item>' "the answer of the shell to cat"

# 10. xml2-config, and a program linked the way it says.
# The script answers with the installed paths.
eq "$(sh "$P/bin/xml2-config" --version)" "$VER" "xml2-config --version"
eq "$(sh "$P/bin/xml2-config" --prefix)" "/opt/libxml2" "xml2-config --prefix"
eq "$(sh "$P/bin/xml2-config" --cflags)" "-I/opt/libxml2/include/libxml2" "xml2-config --cflags"
eq "$(sh "$P/bin/xml2-config" --libs)" "-L/opt/libxml2/lib -lxml2 -L$ICONV/lib -liconv -lm -lhpuxc99" "xml2-config --libs"
eq "$(grep -c "^Version: ${VER}\$" "$P/lib/pkgconfig/libxml-2.0.pc" || true)" "1" "Version: ${VER} in libxml-2.0.pc"
eq "$(grep '^Libs: ' "$P/lib/pkgconfig/libxml-2.0.pc" | tr -s ' ' | sed 's/ $//')" \
  "Libs: -L\${libdir} -lxml2 -L$ICONV/lib -liconv -lm -lhpuxc99" "Libs: in libxml-2.0.pc"
eq "$(grep '^Cflags: ' "$P/lib/pkgconfig/libxml-2.0.pc" | tr -s ' ' | sed 's/ $//')" \
  "Cflags: -I\${includedir}/libxml2" "Cflags: in libxml-2.0.pc"
# With --prefix=<stage> the same script gives the flags for the staged
# tree, and recipes/libxml2/link.c is compiled and linked with exactly
# those: the staged headers, the staged libxml2.a and libhpuxc99.a, the
# archive of libiconv. The program is compiled without the printf header,
# as a user's would be. It parses a text and prints the name of the root
# element and the version of the headers.
cflags=$(sh "$P/bin/xml2-config" --prefix="$P" --cflags)
libs=$(sh "$P/bin/xml2-config" --prefix="$P" --libs)
eq "$cflags" "-I$P/include/libxml2" "xml2-config --prefix=<stage> --cflags"
eq "$libs" "-L$P/lib -lxml2 -L$ICONV/lib -liconv -lm -lhpuxc99" "xml2-config --prefix=<stage> --libs"
cp "$R/libxml2-link.c" link.c
"$CC" -O2 $cflags -o link link.c $libs > link.err 2>&1 || {
  cat link.err
  echo "SMOKE FAIL: link.c does not compile and link with what xml2-config gives"
  exit 1
}
# What the compiler and ld said, for the log: a warning is no failure.
cat link.err
rc=0
"$PERL" "$R/libxml2-run.pl" 60 "$T" "$T/link" > out.txt 2> err.txt || rc=$?
cat err.txt
eq "$rc" "0" "exit status of the linked program"
eq "$(cat out.txt)" "greeting ${VER}" "the root element and the version from the linked program"
empty err.txt "stderr of the linked program"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$T/link" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld|libm)\.2$')" "0" \
  "other libraries than libc.2, libdld.2 and libm.2 in the load list of the linked program"

# The manual pages as they are in the depot.
mancheck "$P/share/man/man1/xmllint.1" "COPYRIGHT" '--xpath "XPath_expression"' '("billion laughs")' \
  "Document isn't" 'XML_CATALOG_FILES' '{XML-FILE(S)... | -}' 'Copyright (C) 2001, 2004'
mancheck "$P/share/man/man1/xmlcatalog.1" "COPYRIGHT" '--add TYPE ORIG REPLACE' "James Clark's SGML catalog page" \
  'expressed as ""' '{CATALOGFILE} {ENTITIES}...'
mancheck "$P/share/man/man1/xml2-config.1" "AUTHOR" '[--prefix[=DIR]] [--libs]' \
  '--prefix=PREFIX'

# Every file the checks wrote, by name. mkdocs.txt lists the sixteen of
# mkdocs.pl.
for f in $(cat mkdocs.txt); do
  case "$f" in
    *.xml|*.want) rm -f "${T:?}/$f" ;;
    *) echo "SMOKE FAIL: mkdocs.pl named [$f]"; exit 1 ;;
  esac
done
for f in xmllint.raw xmllint.1 xmlcatalog.raw xmlcatalog.1 xml2-config.1 \
    man.err man.txt c99fmt.txt probe.c probe probe.err probe.out probe.txt \
    probe.want implicit.txt files.txt files.list files.want nm.txt \
    out.txt err.txt env.txt doc.xml bad.xml format.want c14n.want dtd-ok.xml \
    dtd-bad.xml s.xsd r.rng s-ok.xml s-bad.xml mkdocs.txt note.dtd \
    catalog.xml cn.xml shell.in link.c link link.err; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
# Anything else in there is a file the test did not expect.
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# The programs may not load a library from outside /usr/lib: not from the
# build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every printf call of the library and of the two programs goes to
# hpuxc99.c: no object of the tree calls the libc family by its own name.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
sh /sd/xfer/tools/depot-printf.sh "$P"
# libxml.h sets _FILE_OFFSET_BITS to 64: no 32-bit pread or pwrite beside
# the 64-bit calls. And no program imports the iconv of the libc.
sh /sd/xfer/tools/depot-pread.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp "$R/libxml2.psf" "$PSF"
for cs in libxml2.configure libxml2.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/libxml2-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/libxml2-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/libxml2-build.status
trap - EXIT
