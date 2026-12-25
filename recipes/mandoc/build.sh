#!/bin/sh
# Build mandoc 1.14.6: a formatter for manuals written with the mdoc or the
# man macros. HP's nroff has no mdoc macros, so this is what shows a BSD
# manual on 11.11, and "mandoc -Tman" turns one into the man(7) form that
# HP's man can format. HP's man, apropos, whatis, catman and soelim keep
# their names: the ones of this depot are mman, mapropos, mwhatis, mandocdb
# and msoelim.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/mandoc-build.status' EXIT
VER=1.14.6
SRC=/build/src/mandoc-${VER}
STAGE=/build/pkg/mandoc-${VER}
DEPOT=/build/depots/mandoc-${VER}
PSF=/build/src/mandoc.psf
P="$STAGE/opt/mandoc"
T=/build/tmp/mandoc-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
C99=/build/stage/mandoc-hpuxc99
# zlib, for pages that are kept gzipped: the archive of the zlib depot, from
# the tree its recipe staged or from the installed depot.
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
for f in "$ZLIB/include/zlib.h" "$ZLIB/lib/libz.a"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing. Build the zlib recipe first."
    exit 1
  fi
done

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/mandoc-${VER}.tar.gz
cd "$SRC"

# codeset-hpux.patch: for -Tutf8 and -Tlocale mandoc asks nl_langinfo(CODESET)
# whether the locale is a UTF-8 one and compares the answer with "UTF-8".
# 11.11 has the locales as en_US.utf8 and answers "utf8", so both outputs
# fell back to ASCII. The patch takes both spellings.
/usr/bin/patch -p0 < /sd/xfer/recipes/mandoc-codeset-hpux.patch
grep 'strcmp(nl_langinfo(CODESET), "utf8") != 0)$' term_ascii.c > /dev/null
[ ! -f term_ascii.c.rej ]
# utf8-output-hpux.patch: mandoc writes its UTF-8 output with putwchar() and
# measures it with wcwidth(). On 11.11 putwchar() fails above U+FFFF ("write:
# Illegal byte sequence"), and wcwidth() answers -1 for a character that is
# newer than the tables of the libc, which mandoc takes for no width: a line
# with the angle brackets of .Aq, U+27E8 and U+27E9, came out two columns too
# long. That output is UTF-8 whenever it is not ASCII, so the patch writes the
# bytes itself and counts one column for a character the libc does not know.
# With it the five failures of the regression suite are gone (1427 tests).
/usr/bin/patch -p0 < /sd/xfer/recipes/mandoc-utf8-output-hpux.patch
grep '^	utf8_putchar(c);$' term_ascii.c > /dev/null
[ ! -f term_ascii.c.rej ]

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# The printf family of 11.11 predates C99; mandoc prints with %zu and counts
# on what snprintf() returns. tools/hpuxc99.c is put in front of it.
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# mandoc brings its own getline, strlcpy, strndup, fts, err and the like, and
# its configure finds which of them this libc lacks. Two things it does not
# bring:
# - Its strtonum() calls strtoll(), which 11.11 does not have. HP's
#   <inttypes.h> has strtoimax(), which is __strtoll() in a 32-bit program.
# - mandoc takes a null pointer from an allocation for "out of memory" and
#   ends, also when it asked for no bytes at all, where C lets the library
#   answer with a null pointer. mandocdb asks so for each empty table of the
#   database, and on 11.11 its first such realloc(NULL, 0) came back null
#   with errno 0 ("mandocdb: Error 0", exit 6, and a mandoc.db~ left behind).
#   The same call made again at once gave a pointer, and so did every such
#   call in a small program, so the header does not rely on either answer:
#   no call asks for less than one byte.
cat > "$C99/mandoc-hpux.h" << 'EOF'
/* HP-UX 11.11: no strtoll(); <inttypes.h> has strtoimax(), which is __strtoll(). */
#include <inttypes.h>
#define strtoll(s, e, b) strtoimax(s, e, b)
/* No allocation asks for zero bytes; see the recipe. <stdlib.h> comes first,
   so that its declarations are read before the names are macros. */
#include <stdlib.h>
#define malloc(n) (malloc)((n) ? (n) : 1)
#define calloc(n, s) (calloc)((n) ? (n) : 1, (s) ? (s) : 1)
#define realloc(p, n) (realloc)((p), (n) ? (n) : 1)
EOF
# The zlib depot has libz.sl beside libz.a, and HP's ld takes the shared one
# when both are in a directory it searches. The link gets a directory that
# holds only the archive.
rm -f "${C99:?}/libz.a"
ln -s "$ZLIB/lib/libz.a" "$C99/libz.a"
# mandoc's Makefile installs with "install -m MODE file ... target". HP's
# install takes other arguments, so the build gets this one.
cat > "$C99/bsd-install" << 'EOF'
#!/usr/bin/sh
# install -m MODE file ... target: what mandoc's Makefile asks of install.
[ "$1" = -m ] || { echo "bsd-install: $*" >&2; exit 2; }
mode=$2
shift 2
n=$#
i=1
srcs=
for a in "$@"; do
  if [ $i -lt $n ]; then srcs="$srcs $a"; else dst=$a; fi
  i=`expr $i + 1`
done
for s in $srcs; do
  if [ -d "$dst" ]; then t="$dst/`basename $s`"; else t="$dst"; fi
  cp "$s" "$t" && chmod "$mode" "$t" || exit 1
done
EOF
chmod 755 "$C99/bsd-install"

# configure is a shell script of the package's own, and configure.local is
# where it takes its settings from.
# BINM_*, MANM_*: the names under which the programs and the manuals of the
#   macro languages are installed, so that none is a name HP uses.
# MANPATH_DEFAULT: where mman looks when MANPATH is not set. /usr/local/man
#   is where the depots of this repository link their pages. HP's own pages
#   are compressed files in directories named man1.Z and so on; mandoc does
#   not read those, and HP's man stays the program for them.
# BINM_PAGER=more: HP's pager. A user's PAGER or MANPAGER comes first.
# LN="ln -sf": mman, mapropos, mwhatis and mandocdb are links to mandoc.
# SBINDIR, BIN_FROM_SBIN: mandocdb goes into bin with the others.
# CFLAGS: configure compiles each of its test programs with CFLAGS and links
#   it with no library. With hpuxc99.h among them, every test that prints
#   would fail to link for want of hpux_fprintf, and configure would write
#   "no" for what it tested: that is how a first build came out without
#   wide characters, and so without UTF-8 output. configure gets the flags
#   without that header, and make gets them with it.
BASE_CFLAGS="-O2 -include $C99/mandoc-hpux.h -I$ZLIB/include"
cat > configure.local << EOF
PREFIX=/opt/mandoc
MANDIR=/opt/mandoc/share/man
SBINDIR=/opt/mandoc/bin
BIN_FROM_SBIN=.
CC=$CC
CFLAGS="$BASE_CFLAGS"
LDFLAGS="-L$C99"
LDADD="-lhpuxc99"
LN="ln -sf"
BINM_MAN=mman
BINM_APROPOS=mapropos
BINM_WHATIS=mwhatis
BINM_MAKEWHATIS=mandocdb
BINM_SOELIM=msoelim
BINM_PAGER=more
MANM_MAN=mandoc_man
MANM_MDOC=mandoc_mdoc
MANM_ROFF=mandoc_roff
MANM_EQN=mandoc_eqn
MANM_TBL=mandoc_tbl
MANM_MANCONF=mandoc.conf
MANPATH_DEFAULT="/usr/local/man:/usr/share/man:/usr/contrib/man"
INSTALL=$C99/bsd-install
EOF
./configure
grep '^#define HAVE_WCHAR 1$' config.h > /dev/null
# The rule for soelim links without LDADD, and so without libhpuxc99.a. HP's
# ld names the missing symbols, stops, and leaves a soelim that is not a
# program; a later "make install" would take that file for the built one.
sed 's|^\(	\$(CC) -o \$@ \$(LDFLAGS) \$(SOELIM_COBJS) soelim\.o\)$|\1 $(LDADD)|' Makefile > Makefile.new
eq_n=$(grep -c '^	\$(CC) -o \$@ \$(LDFLAGS) \$(SOELIM_COBJS) soelim\.o \$(LDADD)$' Makefile.new || true)
if [ "$eq_n" != 1 ]; then
  echo "the soelim rule of the Makefile is not the line expected"
  exit 1
fi
mv Makefile Makefile.orig
mv Makefile.new Makefile
"$MAKE" -j1 CFLAGS="-include $C99/hpuxc99.h $BASE_CFLAGS"
for b in mandoc demandoc soelim; do
  [ -x "$b" ] || { echo "$b was not linked"; exit 1; }
done
"$MAKE" install DESTDIR="$STAGE"
mkdir -p "$P/share/doc/mandoc"
cp LICENSE NEWS "$P/share/doc/mandoc/"
chmod 644 "$P/share/doc/mandoc/LICENSE" "$P/share/doc/mandoc/NEWS"

# mandoc's own manuals are written with the mdoc macros. Each is turned into
# the man(7) form with the program just built, so that HP's man shows them,
# and tools/man-hpux.pl puts ASCII signs where HP's nroff would print nothing.
# mandoc_char.7 is the list of the special characters themselves, also in
# the \[name] form, which HP's nroff does not have: that page is for mman.
for f in "$P"/share/man/man?/*; do
  [ -f "$f" ] || continue
  strict=-s
  [ "$(basename "$f")" != mandoc_char.7 ] || strict=
  "$P/bin/mandoc" -Tman "$f" > "$f.raw"
  perl /sd/xfer/tools/man-hpux.pl $strict < "$f.raw" > "$f.man7"
  grep '^\.TH ' "$f.man7" > /dev/null
  rm -f "${f:?}.raw"
  mv "$f.man7" "$f"
  chmod 644 "$f"
done

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. Every file of it has a name with a dot in
# it, so that no path built from $T can be a directory of the system.
X="$P/bin"
for f in bin/mandoc bin/demandoc bin/msoelim share/man/man1/mandoc.1 share/man/man1/mman.1 \
    share/man/man1/mapropos.1 share/man/man1/msoelim.1 share/man/man7/mandoc_mdoc.7 \
    share/man/man7/mandoc_man.7 share/man/man8/mandocdb.8 share/doc/mandoc/LICENSE; do
  if [ ! -f "$P/$f" ]; then
    echo "SMOKE FAIL: no $f in the stage"
    exit 1
  fi
done
for l in mman mapropos mwhatis; do
  eq "$(ls -l "$X/$l" | sed 's/^.* -> //')" "mandoc" "the link bin/$l"
done
eq "$(ls -l "$X/mandocdb" | sed 's/^.* -> //')" "./mandoc" "the link bin/mandocdb"
[ ! -d "$P/sbin" ]
mkdir -p "$T"
cd "$T"
unset MANPATH MANPAGER PAGER || true

# A manual in mdoc, with a list, a table and an equation.
cat > probe.1 << 'EOF'
.Dd December 24, 2026
.Dt PROBE 1
.Os HP-UX 11.11
.Sh NAME
.Nm probe
.Nd a page for the smoke test
.Sh SYNOPSIS
.Nm
.Op Fl v
.Ar file ...
.Sh DESCRIPTION
The
.Nm
utility reads each
.Ar file .
A dash \(em and a quoted
.Dq word .
.Bl -tag -width Ds
.It Fl v
Be verbose.
.El
.Pp
Sizes:
.TS
l r.
one	1
twelve	12
.TE
.Pp
An equation:
.EQ
x sup 2 + y sub 1
.EN
.Sh SEE ALSO
.Xr mandoc 1
EOF
"$X/mandoc" -Tascii probe.1 | col -bx > ascii.out
eq "$(sed -n 1p ascii.out | tr -s ' ')" "PROBE(1) General Commands Manual PROBE(1)" "-Tascii, the head line"
grep '^     probe - a page for the smoke test$' ascii.out > /dev/null
grep '^     probe \[-v\] file ...$' ascii.out > /dev/null
grep '^     The probe utility reads each file\.  A dash -- and a quoted "word"\.$' ascii.out > /dev/null
grep '^     -v      Be verbose.$' ascii.out > /dev/null
grep '^     one       1$' ascii.out > /dev/null
grep '^     twelve   12$' ascii.out > /dev/null
grep '^     An equation: x^2 + y_1$' ascii.out > /dev/null
eq "$(tail -n 1 ascii.out | tr -s ' ')" "HP-UX 11.11 December 24, 2026 HP-UX 11.11" "-Tascii, the foot line"

# UTF-8 output (codeset-hpux.patch): the dash is U+2014 and the quotes are
# U+201C and U+201D. -Tlocale writes them in a UTF-8 locale and ASCII in C.
cat > utf8.pl << 'EOF'
while (<STDIN>) { $n++ if /A dash \xe2\x80\x94 and a quoted \xe2\x80\x9cword\xe2\x80\x9d\./; }
print $n + 0, "\n";
EOF
"$X/mandoc" -Tutf8 probe.1 > utf8.out
eq "$(perl utf8.pl < utf8.out)" "1" "lines of -Tutf8 with the dash and the quotes in UTF-8"
LC_ALL=en_US.utf8 "$X/mandoc" -Tlocale probe.1 > locale.out
eq "$(perl utf8.pl < locale.out)" "1" "lines of -Tlocale in en_US.utf8 with the dash and the quotes in UTF-8"
LC_ALL=C "$X/mandoc" -Tlocale probe.1 | col -bx > localec.out
grep '^     The probe utility reads each file\.  A dash -- and a quoted "word"\.$' localec.out > /dev/null
# utf8-output-hpux.patch: U+1D6C1 is past the end of the 11.11 locales, and
# the brackets of .Aq are newer than its tables. The first line is 78 columns
# wide when each of the three counts as one, so the "x" goes to the next
# line. Without the patch mandoc ended at U+1D6C1 with status 6, and with a
# plain letter in its place the "x" stood on the first line, in column 80.
cat > wide.1 << 'EOF'
.Dd December 24, 2026
.Dt WIDE 1
.Os
.Sh NAME
.Nm wide
.Nd characters the libc does not know
.Sh DESCRIPTION
A nabla \[u1D6C1] and the return path
.Aq user@host
fills the line to its very last
x and ends.
EOF
cat > wide.pl << 'EOF'
while (<STDIN>) {
	$n++ if /^     A nabla \xf0\x9d\x9b\x81 and the return path \xe2\x9f\xa8user\@host\xe2\x9f\xa9 fills the line to its very last$/;
	$m++ if /^     x and ends\.$/;
}
print $n + 0, " ", $m + 0, "\n";
EOF
"$X/mandoc" -Tutf8 wide.1 > wide.out 2> wide.err
eq "$(cat wide.err)" "" "what mandoc -Tutf8 wrote to the error output for wide.1"
eq "$(perl wide.pl < wide.out)" "1 1" "the 78-column line of -Tutf8 with U+1D6C1 and the brackets of .Aq, and the line after it"

# The same page as man(7), the way the pages of the depot are made, and what
# HP's nroff makes of that. -Tman has no tables; the rest of the page is there.
"$X/mandoc" -Tman probe.1 > probe.raw
eq "$(grep -c '^\.TH "PROBE" "1" "December 24, 2026" "HP-UX 11.11" "General Commands Manual"$' probe.raw)" "1" "-Tman, the .TH line"
perl /sd/xfer/tools/man-hpux.pl -s < probe.raw > probe.man
nroff -man probe.man 2> nroff.err | col -bx > nroff.out
eq "$(wc -l < nroff.err | tr -d ' ')" "0" "lines HP nroff -man complained about"
grep 'probe - a page for the smoke test' nroff.out > /dev/null
grep 'The probe utility reads each file\.  A dash - and a quoted "word"\.' nroff.out > /dev/null
grep 'Be verbose\.' nroff.out > /dev/null
# Without the filter HP's nroff drops the quotes and says nothing.
nroff -man probe.raw 2> /dev/null | col -bx > nroffraw.out
grep 'A dash - and a quoted word\.' nroffraw.out > /dev/null
# mandoc reads what it wrote: man(7) in, the same text out.
"$X/mandoc" -Tascii probe.man | col -bx > back.out
grep '^       probe - a page for the smoke test$' back.out > /dev/null
grep 'A dash -- and a quoted "word"\.$' back.out > /dev/null

# The other outputs. -Tmarkdown takes no table and no equation (the program
# stops at an assertion there, on any system), so its page has neither.
"$X/mandoc" -Thtml probe.1 > probe.html
grep '<h1 class="Sh" id="NAME"><a class="permalink" href="#NAME">NAME</a></h1>' probe.html > /dev/null
sed -e '/^\.TS$/,/^\.TE$/d' -e '/^\.EQ$/,/^\.EN$/d' probe.1 > plain.1
"$X/mandoc" -Tmarkdown plain.1 > probe.md
eq "$(sed -n 1p probe.md)" "PROBE(1) - General Commands Manual" "-Tmarkdown, the first line"
grep '^# NAME$' probe.md > /dev/null
"$X/mandoc" -Tps probe.1 > probe.ps
eq "$(sed -n 1p probe.ps)" "%!PS-Adobe-3.0" "-Tps, the first line"
"$X/mandoc" -Tpdf probe.1 > probe.pdf
eq "$(sed -n 1p probe.pdf | cut -c1-7)" "%PDF-1." "-Tpdf, the first line"
"$X/mandoc" -Ttree probe.1 > tree.out
grep '^title = "PROBE"$' tree.out > /dev/null

# A page with a mistake: -Tlint says where, and the exit status says how bad
# (1 is a matter of style).
sed 's/^\.Dt PROBE 1$/.Dt probe 1/' probe.1 > lint.1
rc=0
"$X/mandoc" -Tlint lint.1 > lint.out 2>&1 || rc=$?
eq "$rc" "1" "exit status of -Tlint for a page with a style mistake"
grep '^mandoc: lint.1:2:5: STYLE: lower case character in document title: Dt probe$' lint.out > /dev/null
rc=0
"$X/mandoc" -Tlint -Wwarning probe.1 > lint2.out 2>&1 || rc=$?
eq "$rc" "0" "exit status of -Tlint -Wwarning for the page"
eq "$(wc -l < lint2.out | tr -d ' ')" "0" "lines of -Tlint -Wwarning for the page"
# An output it does not have.
rc=0
"$X/mandoc" -Tnosuch probe.1 > bad.out 2>&1 || rc=$?
eq "$rc" "5" "exit status for an unknown output"
grep '^mandoc: BADARG: bad command line argument: -T nosuch$' bad.out > /dev/null

# demandoc: the words of a page. msoelim: a page that includes another.
"$X/demandoc" -w probe.1 > words.out
grep '^verbose$' words.out > /dev/null
printf '%s\n' '.so probe.1' > so.1
"$X/msoelim" so.1 > so.out
cmp so.out probe.1

# A tree of pages, its database, and the three programs that read it. One
# page is gzipped, which is what zlib is linked for. Writing the database is
# where mandocdb asked for no bytes and ended; see mandoc-hpux.h above.
mkdir -p tree.d/man1 tree.d/man8
cp probe.1 tree.d/man1/probe.1
sed -e 's/PROBE 1/SONDE 8/' -e 's/^\.Nm probe$/.Nm sonde/' -e 's/a page for the smoke test/a gzipped page/' probe.1 > tree.d/man8/sonde.8
gzip tree.d/man8/sonde.8
[ -f tree.d/man8/sonde.8.gz ]
"$X/mandocdb" tree.d
[ -s tree.d/mandoc.db ]
[ ! -f "tree.d/mandoc.db~" ]
eq "$("$X/mapropos" -M tree.d smoke)" "probe(1) - a page for the smoke test" "mapropos"
eq "$("$X/mwhatis" -M tree.d sonde)" "sonde(8) - a gzipped page" "mwhatis for the gzipped page"
eq "$("$X/mapropos" -M tree.d -s 8 page)" "sonde(8) - a gzipped page" "mapropos -s 8"
eq "$("$X/mapropos" -M tree.d page | wc -l | tr -d ' ')" "2" "pages mapropos finds for a word of both"
rc=0
"$X/mapropos" -M tree.d nosuchword > none.out 2>&1 || rc=$?
eq "$rc" "5" "exit status of mapropos with no match"
eq "$(cat none.out)" "mapropos: nothing appropriate" "mapropos with no match"
eq "$("$X/mman" -M tree.d -w probe)" "$T/tree.d/man1/probe.1" "mman -w"
"$X/mman" -M tree.d -c sonde | col -bx > sonde.out
grep '^     sonde - a gzipped page$' sonde.out > /dev/null
rc=0
"$X/mman" -M tree.d nosuchpage > noman.out 2>&1 || rc=$?
eq "$rc" "5" "exit status of mman for a page that is not there"
grep '^mman: No entry for nosuchpage in the manual.$' noman.out > /dev/null

# mandoc's own pages, as the depot ships them and as HP's nroff shows them.
for f in "$P"/share/man/man?/*; do
  nroff -man "$f" 2> own.err | col -bx > own.out
  eq "$(wc -l < own.err | tr -d ' ')" "0" "lines HP nroff -man complained about in $(basename "$f")"
  [ "$(wc -l < own.out)" -gt 60 ]
done
nroff -man "$P/share/man/man1/mandoc.1" 2> /dev/null | col -bx > own.out
grep 'mandoc - format manual pages' own.out > /dev/null
# Lines of mandoc.1 with quotes that the filter put back: one in running
# text, and one in the argument of a macro, where two single quotes stand
# for the double one.
grep 'PostScript "Adobe-3.0" Level-2 pages may be generated by -T ps\.' own.out > /dev/null
grep "verbatim ''--'', maybe consider using" own.out > /dev/null

cd "$SRC"
rm -f "${T:?}/tree.d/man8/sonde.8.gz" "${T:?}/tree.d/man1/probe.1" "${T:?}/tree.d/mandoc.db"
rmdir "$T/tree.d/man1" "$T/tree.d/man8" "$T/tree.d"
for f in probe.1 ascii.out utf8.pl utf8.out locale.out localec.out wide.1 wide.pl wide.out wide.err \
    probe.raw probe.man nroff.err \
    nroff.out nroffraw.out back.out probe.html plain.1 probe.md probe.ps probe.pdf tree.out lint.1 \
    lint.out lint2.out bad.out words.out so.1 so.out none.out sonde.out noman.out own.err own.out; do
  rm -f "${T:?}/$f"
done
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every printf call of the package goes to hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"

cp /sd/xfer/recipes/mandoc.psf "$PSF"
for cs in mandoc.configure mandoc.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/mandoc-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/mandoc-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/mandoc-build.status
trap - EXIT
