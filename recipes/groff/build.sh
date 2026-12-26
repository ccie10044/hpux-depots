#!/usr/bin/sh
# GNU groff 1.25.0 for HP-UX B.11.11, PA-RISC, 32-bit, GCC 9.5.0.
#
# Built on its sixth run, 2026-12-26. A comment marked "first run" says what
# was not known when the recipe was written.
#
# Source  https://ftp.gnu.org/gnu/groff/groff-1.25.0.tar.gz
#   sha256  24d103a07eb79e418963bce206c8771b649871f83bda2fd4c2e65529c1c56921
#   cksum   666139548 9456673
#   groff-1.25.0.tar.gz.sig, checked with gpgv on the workstation against
#   https://ftp.gnu.org/gnu/gnu-keyring.gpg: "Good signature from G. Branden
#   Robinson", RSA key 8773D61D68E30E072B10DC1AD19E9C7D71266DCE, made on
#   2026-11-07. Archive and key ring come from the same site.
#
# Why. HP's nroff knows the man macros of 1990 and drops what it does not
# know without a message; tools/man-hpux.pl, man-scan.pl and man-body.pl of
# this repository exist because of it. groff formats a page the way its
# author wrote it, reads mdoc pages, and writes PostScript, PDF and HTML.
#
# HP's programs stay HP's. /usr/bin/nroff, tbl, neqn, soelim and col are
# what HP's man starts, by those names, from PATH. The programs of this
# depot that have such a name carry a g: gnroff, gtbl, gneqn, gsoelim, and
# gtroff, geqn, gpic, grefer, ggrn, gindxbib, glookbib, gchem. That is
# groff's own "g" prefix. configure sets it when it finds a troff that is
# not GNU's. This host has none, so configure is shown one: a script in
# $K/first, on the PATH of configure only, that answers nothing. The prefix
# is checked in the Makefile and in defs.h, where the driver has it from.
#
# What is in the depot, and what the host lacks for it
#   groff, gtroff, gtbl, geqn, gpic, grefer, gsoelim, ggrn, preconv,
#   grotty, grops, grodvi, grolbp, grolj4, pre-grohtml, post-grohtml, the
#   bibliography and font programs: C++, with libstdc++ and libgcc linked in.
#   gnroff, gneqn, gdiffmk: sh scripts. gdiffmk needs a diff with -D.
#   gropdf, pdfmom, afmtodit, grog, gchem, gperl, gpinyin, mmroff: perl
#   scripts, started with /opt/perl/bin/perl by that path.
#   grohtml: an image (table, equation, picture) in an HTML page needs gs,
#   ps2ps and the netpbm programs, which are not on this host. A page of
#   text needs none of them.
#   NOT in the depot: eqn2graph, pic2graph and grap2graph (they need
#   ImageMagick's convert, and their clean-up is a recursive delete of a
#   directory they get from mktemp -d, which HP's mktemp does not know), and
#   glilypond (needs lilypond and the perl module File::HomeDir).
#
# Off, on the command line of configure: X11 (gxditview, xtotroff, the
# devX* fonts), uchardet, Ghostscript, the URW fonts. So gropdf has the 14
# fonts every PDF reader brings and embeds none.
#
# The documents. Only what the archive has ready made is installed:
# groff.info, groff.txt and the example files. The manual pages as one PDF,
# pic.pdf, ms.pdf, meintro.ps, the mom, hdtbl and webpage examples are made
# by the groff of the tree during make, some of them in unsafe mode (-U:
# contrib/hdtbl, doc/groff-pdf-features.ms) and for a long time on this
# host. The variables that list them are empty on the command line of make
# (the function mk below). groff.pdf, groff.html and groff.dvi are in the archive,
# 4.8 MB together, and "make install" does not install them.
#
# The manual pages (52) are not installed as they are. They use .MR 882
# times, .TQ, .SY, .EX, .UR and macros of their own with long names; HP's
# nroff prints nothing for those. tools/man-hpux.pl does not know them
# either. Each page is formatted by the groff just built and written as a
# page of unfilled text (manplain.pl), which HP's man prints as it is. The
# test compares every line HP's nroff prints with what groff wrote.
#
# Paths compiled in, all below /opt/groff but the two marked (*):
#   fonts    /opt/groff/share/groff/site-font, .../1.25.0/font,
#            /usr/lib/font (*; the last one looked at)
#   macros   /opt/groff/lib/groff/site-tmac, /opt/groff/share/groff/site-tmac,
#            /opt/groff/share/groff/1.25.0/tmac, and with -m the current
#            directory only with -U
#   index    /usr/dict/papers/Ind (*; refer's default database, only when a
#            document cites something and -n is not given)
# --with-compatibility-wrappers=no: an.tmac and s.tmac keep their names and
# nothing in HP's macro directories is wrapped or named.
#
# Patches (context diffs, each with its reason in a comment in the hunk)
#   binpath.patch      groff finds its programs in /opt/groff/bin when it
#                      was started through a link in /usr/local/bin
#   setenv-decl.patch, setenv.patch   a setenv(); the libc has none
#   nroff-sh.patch     HP's names of the UTF-8 and Latin-1 code sets; no
#                      PATH assignment in front of a command, which HP's sh
#                      looks up in the old PATH
#   neqn-sh.patch      gneqn starts geqn, not a plain "eqn"
#   strerror.patch     gnulib's string.h reads HP's <errno.h>, which has a
#                      strerror() for C++, before it renames the function
#
# printf. No format of groff has a C99 length modifier (z, j, t, hh) or %a
# (read in the source), and gnulib's snprintf, vsnprintf and fprintf are in
# use where configure finds the libc's wanting. So there is no forced
# header, which C++ would not take anyway: the objects are looked at one by
# one after make, and the programs once more with libstdc++'s own exception
# texts taken out ("(which is %zu)", formatted by libstdc++ itself).
#
# Time. Not measured. About 150 C++ and gnulib files with GCC 9.5 on one
# 750 MHz processor, after a configure with several hundred tests: an
# estimate of one to two hours, most of it the compile.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/groff-build.status' EXIT
trap 'exit 143' HUP INT TERM

VER=1.25.0
TARSUM=24d103a07eb79e418963bce206c8771b649871f83bda2fd4c2e65529c1c56921
TARBALL=/sd/xfer/src/groff-${VER}.tar.gz
SRC=/build/src/groff-${VER}
STAGE=/build/pkg/groff-${VER}
DEPOT=/build/depots/groff-${VER}
PSF=/build/src/groff.psf
PREFIX=/opt/groff
P="$STAGE$PREFIX"
# What the recipe puts next to the source: the directory with the stand-in
# troff, GNU sed and awk under their plain names, libiconv, lists.
K=/build/src/groff-compat
# More than 14 characters, like the names of the test files.
T=/build/tmp/groff-smoke-check.$$
R=/sd/xfer/recipes
RUN="$R/groff-run.pl"
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GSED=/opt/gsed/bin/sed
GGREP=/opt/ggrep/bin/grep
GM4=/opt/gm4/bin/m4
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
ICONV=/build/pkg/libiconv-1.19.1/opt/libiconv
[ -f "$ICONV/lib/libiconv.a" ] || ICONV=/opt/libiconv
LC_ALL=C
export LC_ALL

# flunk <what>: a check failed. Before the compile that ends the recipe.
# After make (HARD=no) it is counted, the checks that follow still run, and
# the recipe ends after the smoke test, before anything is packaged: a
# compile of an hour or more is not repeated for one finding at a time.
HARD=yes
BAD=0
flunk() {
  echo "SMOKE FAIL: $1"
  [ "$HARD" = no ] || exit 1
  BAD=$((BAD + 1))
}
# eq <got> <want> <what>
eq() {
  if [ "$1" != "$2" ]; then
    flunk "$3: got [$1], want [$2]"
  fi
}

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: /wrk/pa20_32-4.6.1/lib is not there; /usr/local/pa20_32 needs it"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted"
  exit 1
fi
# An installed groff would be found by the paths compiled into the staged
# one: groff looks for BINPATH, the fonts and the macros below /opt/groff
# before it looks beside itself.
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "REFUSE: $PREFIX exists. Remove the installed groff depot first (swremove groff)."
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$CXX" "$MAKE" "$PERL" "$GAWK" "$GSED" "$GGREP" "$GM4" "$GTAR" \
    /opt/pkgconf/bin/pkg-config /usr/contrib/bin/gzip /usr/bin/env \
    /usr/bin/sh /bin/sh /usr/bin/locale /usr/bin/patch /usr/bin/chatr \
    /usr/ccs/bin/nm /usr/ccs/bin/odump /usr/ccs/bin/strip \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (gcc 9.5, gmake, perl, gawk, gsed, ggrep, gm4, gtar and pkgconf are depots of this repository)"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find sort tr sed grep wc head tail diff strings ls ln cp mv cut; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" $R/groff-probe.cpp $R/groff-times.pl \
    $R/groff-pages.pl $R/groff-manplain.pl \
    $R/groff-binpath.patch $R/groff-setenv-decl.patch $R/groff-setenv.patch \
    $R/groff-nroff-sh.patch $R/groff-neqn-sh.patch $R/groff-strerror.patch \
    $R/groff.psf $R/groff.configure $R/groff.unconfigure \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-scan.pl \
    /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh \
    /sd/xfer/tools/depot-buildpaths.pl \
    "$ICONV/lib/libiconv.a" "$ICONV/lib/libcharset.a" "$ICONV/include/iconv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest is the libiconv depot)"
    exit 1
  fi
done
for f in "$RUN" $R/groff-times.pl $R/groff-pages.pl $R/groff-manplain.pl; do
  "$PERL" -c "$f"
done

# The archive is the one whose signature was checked (sha256 above).
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "666139548 9456673" \
  "cksum and size of groff-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of groff-${VER}.tar.gz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T/home" "$T/standins" "$K/first" "$K/gnubin" "$K/pc" "$K/iconv/lib" "$K/iconv/include"
# Nothing the build or a test starts reads or writes root's home, which is
# /, and temporary files stay under /build. Both get their first values
# back before swpackage runs.
HOME0=$HOME
TMPDIR0=$TMPDIR
HOME="$T/home"
TMPDIR=/build/tmp
export HOME TMPDIR
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure configure.ac Makefile.in aclocal.m4 COPYING README NEWS PROBLEMS \
    src/include/config.hin src/include/lib.h src/libs/libgroff/progname.c \
    src/roff/groff/groff.cpp src/roff/nroff/nroff.sh src/preproc/eqn/neqn.sh \
    src/preproc/eqn/eqn.cpp src/preproc/pic/pic.cpp src/preproc/refer/label.cpp \
    src/utils/indxbib/eign doc/groff.texi doc/groff.info doc/groff.txt \
    src/roff/groff/groff.1.man; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0
# "|| true": unset of an unset variable returns 1.
unset COLUMNS LINES MANPATH LANG LC_CTYPE GROFF_BIN_PATH GROFF_COMMAND_PREFIX || true
unset GROFF_FONT_PATH GROFF_TMAC_PATH GROFF_TYPESETTER GROFF_TMPDIR || true
unset GROFF_ENCODING GROFF_NO_SGR GROPS_PROLOGUE SOURCE_DATE_EPOCH || true

# ---------------------------------------------------------------------
# The helpers of the checks.

# show <file>: its first 60 lines, 300 characters of each.
show() {
  "$PERL" -e 'my $n = 0; while (<>) { chomp; print substr($_, 0, 300), "\n"; last if ++$n >= 60 }' "$1"
}
# infile <file> <text>: status 0 when the text is in the file, as a plain
# string.
infile() {
  "$PERL" -e 'my ($f, $s) = @ARGV; open my $h, "<", $f or exit 2; local $/; my $t = <$h>; $t = "" if !defined $t; exit(index($t, $s) >= 0 ? 0 : 1)' "$1" "$2"
}
# has <file> <text> <what>
has() {
  if ! infile "$1" "$2"; then
    show "$1"
    flunk "$3: no [$2] in $1"
  fi
}
# hasline <file> <line> <what>: the file has that line, whole.
hasline() {
  hl_n=$("$PERL" -e 'my ($f, $want) = @ARGV; open my $h, "<", $f or do { print "no file"; exit 0 }; my $n = 0; while (<$h>) { chomp; $n++ if $_ eq $want } print $n ? "yes" : "no"' "$1" "$2")
  if [ "$hl_n" != yes ]; then
    show "$1"
    flunk "$3: no line [$2] in $1"
  fi
}
# nlines <file> <pattern>: how many lines of the file match the pattern
# (perl's, on bytes).
nlines() {
  "$PERL" -e 'my ($f, $re) = @ARGV; open my $h, "<", $f or do { print "no file"; exit 0 }; my $n = 0; while (<$h>) { $n++ if /$re/ } print $n' "$1" "$2"
}
# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    show "$1"
    flunk "$2 is not empty"
  fi
}
# plain <from> <to>: overstrikes taken out, runs of blanks made one, blanks
# at both ends of a line and empty lines removed.
plain() {
  "$PERL" -e 'my ($i, $o) = @ARGV; open my $h, "<", $i or die "$i: $!\n"; open my $w, ">", $o or die "$o: $!\n"; while (<$h>) { chomp; 1 while s/.\x08//; s/\s+/ /g; s/^ //; s/ $//; print $w "$_\n" if length }' "$1" "$2"
}
# hexof <file>: its bytes in hexadecimal, on one line.
hexof() {
  "$PERL" -e 'open my $h, "<", $ARGV[0] or exit 0; binmode $h; local $/; my $t = <$h>; print unpack("H*", defined $t ? $t : "")' "$1"
}
# firstline <file>: the beginning of its first line, at most 100 bytes, with
# a question mark for what is not ASCII. The file may be a program.
firstline() {
  "$PERL" -e 'open my $h, "<", $ARGV[0] or exit 0; binmode $h; my $b = ""; read $h, $b, 100; $b =~ s/\n.*//s; $b =~ s/[^ -~]/?/g; print $b' "$1"
}
# gone <directory>: remove an empty directory of the test. One that still
# has something in it is listed, and that is a failure.
gone() {
  rmdir "$1" || { ls -la "$1"; flunk "the smoke test left something in $1"; }
}
# c99fmt <file>: the lines of its strings with a printf length modifier the
# libc does not know (z, j, t), without the exception texts of libstdc++,
# such as "%s: __pos (which is %zu) > this->size() (which is %zu)", which
# libstdc++ formats itself (__snprintf_lite, never the libc's printf).
# groff numbers the arguments of its messages: "using %1 to delimit" is not a
# format, because in one a blank comes before the width and not after it.
# Only runs that end with a null byte count, as in recipes/sqlite: "strings
# -a" also prints three printable bytes in a row out of the machine code.
c99fmt() {
  "$PERL" -e 'undef $/; binmode STDIN; $_ = <STDIN>; while (/([\x20-\x7e]{3,})\0/g) { my $r = $1; next if $r =~ /which is %zu/; print "$r\n" if $r =~ /%[-+ #0]*[0-9*]*(?:\.[0-9*]*)?(?:[jtz][diouxX]|lc)/ }' < "$1"
}
# rn <seconds> <directory> <name> [NAME=value ...] <program> [argument ...]
# One program of the test, through groff-run.pl: a time limit, a process
# group of its own, an environment made from nothing (PATH, HOME, TMPDIR,
# LC_ALL=C, TZ and the words given here). Standard output goes to
# $T/<name>.out, standard error to $T/<name>.err, the exit status to RC.
RC=0
TPATH="$T/standins:/usr/bin:/usr/sbin:/sbin"
rn() {
  rn_secs=$1
  rn_dir=$2
  rn_name=$3
  shift 3
  RC=0
  "$PERL" "$RUN" file "$rn_secs" "$rn_dir" "$T/home" "PATH=$TPATH" "$@" > "$T/$rn_name.out" 2> "$T/$rn_name.err" || RC=$?
}
# ok <what> <name>: the run before this line ended with status 0.
ok() {
  if [ "$RC" != 0 ]; then
    show "$T/$2.out"
    show "$T/$2.err"
    flunk "$1: exit status $RC (its standard output and standard error are above)"
  fi
}

# ---------------------------------------------------------------------
# The stand-ins: the names of HP's programs and of the classic ones, first
# in the PATH of every program the test starts. Each writes down that it
# was called. groff must never start one: it has the names with a g.
for n in troff nroff tbl eqn neqn pic refer soelim grn col; do
  printf '%s\n' '#!/usr/bin/sh' "echo \"$n \$*\" >> $T/standin-calls.txt" 'exit 1' > "$T/standins/$n"
  chmod 755 "$T/standins/$n"
done

# The helper itself: the environment is the one it says, and nothing else.
rn 20 "$T" envcheck GROFF_ENCODING=x /usr/bin/env
ok "groff-run.pl with env" envcheck
hasline "$T/envcheck.out" "HOME=$T/home" "the environment of a test program"
hasline "$T/envcheck.out" "PATH=$TPATH" "the environment of a test program"
hasline "$T/envcheck.out" "GROFF_ENCODING=x" "the environment of a test program"
eq "$(nlines "$T/envcheck.out" '^(?!HOME=|PATH=|TMPDIR=|LC_ALL=C$|TZ=UTC0$|GROFF_ENCODING=)')" "0" \
  "other variables in the environment of a test program"
# And a stand-in does what the test counts on.
rn 20 "$T" standin /usr/bin/sh -c 'tbl -x'
eq "$RC" "1" "the exit status of the stand-in tbl"
hasline "$T/standin-calls.txt" "tbl -x" "the record of the stand-ins"
rm -f "${T:?}/standin-calls.txt"

# ---------------------------------------------------------------------
# The files of the test, and the way of a manual page of this depot
# through HP's nroff, before anything is compiled. smoke-formatted.txt is
# what groff writes for a page, made by groff-pages.pl: 120 lines, so that
# two sheets of 66 lines are not enough, with bold, underlined, backslashes
# and lines that begin with a dot and a quote.
"$PERL" "$R/groff-pages.pl" "$T"
# hpman <page> <text>: the page as HP's man prints it. What the four
# programs write to standard error goes to hpman.err.
hpman() {
  : > "$T/hpman.err"
  tbl -TX "$1" 2>> "$T/hpman.err" | neqn 2>> "$T/hpman.err" | nroff -man 2>> "$T/hpman.err" | col -bx > "$2"
}
"$PERL" "$R/groff-manplain.pl" -w "$T/smoke-formatted.txt" smoke-formatted 1 > "$T/smoke-formatted.1"
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/smoke-formatted.1" > "$T/smoke-formatted.hp"
hpman "$T/smoke-formatted.hp" "$T/smoke-formatted.out"
empty "$T/hpman.err" "the standard error of HP's nroff on a page of unfilled text"
if ! "$PERL" "$R/groff-manplain.pl" -c "$T/smoke-formatted.txt" "$T/smoke-formatted.out"; then
  show "$T/smoke-formatted.out"
  flunk "HP's nroff does not print a page of unfilled text line for line"
fi
eq "$(grep -c '^ *LAST SECTION *$' "$T/smoke-formatted.out" || true)" "1" "the last heading of the page of unfilled text"

# ---------------------------------------------------------------------
# The dates of the archive: make must not want to make a shipped file again.
"$PERL" "$R/groff-times.pl" "$SRC" > "$T/times.out"
cat "$T/times.out"
hasline "$T/times.out" "times=done" "groff-times.pl"
hasline "$T/times.out" "clock-behind-archive=no" "the clock and the dates of the archive"
eq "$(grep -c '=yes$' "$T/times.out" || true)" "0" "shipped files that make would make again"

# ---------------------------------------------------------------------
# The patches.
cd "$SRC"
pat() {
  /usr/bin/patch -p0 "$1" < "$R/groff-$2.patch" || { echo "FAIL: groff-$2.patch on $1"; exit 1; }
  [ ! -f "$1.rej" ] || { cat "$1.rej"; echo "FAIL: groff-$2.patch left $1.rej"; exit 1; }
}
pat src/roff/groff/groff.cpp binpath
pat src/include/lib.h setenv-decl
pat src/libs/libgroff/progname.c setenv
pat src/roff/nroff/nroff.sh nroff-sh
pat src/preproc/eqn/neqn.sh neqn-sh
pat lib/string.in.h strerror
eq "$(grep -c 'newpath += relocate(BINPATH);' src/roff/groff/groff.cpp || true)" "1" "relocate(BINPATH) in groff.cpp"
eq "$(grep -c 'int setenv(const char \*, const char \*, int);' src/include/lib.h || true)" "1" "setenv in lib.h"
eq "$(grep -c '^int setenv(const char \*name' src/libs/libgroff/progname.c || true)" "1" "setenv in progname.c"
eq "$(grep -c '^  export PATH$' src/roff/nroff/nroff.sh || true)" "1" "export PATH in nroff.sh"
# A comment of nroff.sh has the word "Naive" with a diaeresis. HP's sh stops
# there in the locale C.utf8, "invalid multibyte character", and gnroff
# printed nothing. (en_US.utf8 takes it.)
"$PERL" -pe 's/Na\xc3\xafve/Naive/' src/roff/nroff/nroff.sh > "$T/nroff-ascii.txt"
cat "$T/nroff-ascii.txt" > src/roff/nroff/nroff.sh
rm -f "${T:?}/nroff-ascii.txt"
eq "$("$PERL" -ne '$n++ if /[^\x00-\x7e]/; END { print $n + 0 }' src/roff/nroff/nroff.sh)" "0" "lines of nroff.sh that are not ASCII"
eq "$(grep -c '^exec \${GROFF_COMMAND_PREFIX-@g@}eqn ' src/preproc/eqn/neqn.sh || true)" "1" "the prefix in neqn.sh"
eq "$(grep -c '^#   include <errno.h>$' lib/string.in.h || true)" "1" "errno.h in string.in.h"

# ---------------------------------------------------------------------
# The compiler, the C++ library and the libc, in one small program with the
# flags of the build. libiconv is given in a directory that has only the
# archives, because HP's ld takes a libiconv.sl it finds first.
cp "$ICONV/lib/libiconv.a" "$ICONV/lib/libcharset.a" "$K/iconv/lib/"
cp "$ICONV/include/iconv.h" "$K/iconv/include/"
BLD="-static-libstdc++ -static-libgcc -Wl,+b,/usr/lib"
echo "== the probe: $(date)"
"$CC" -O2 -c src/libs/libgroff/progname.c -o "$T/progname-setenv.o"
"$CXX" -O2 -I"$K/iconv/include" -c "$R/groff-probe.cpp" -o "$T/groff-probe.o"
# shellcheck disable=SC2086
"$CXX" -O2 $BLD -o "$T/groff-probe-program" "$T/groff-probe.o" "$T/progname-setenv.o" "$K/iconv/lib/libiconv.a" -lm
rn 60 "$T" probe "$T/groff-probe-program" "$T"
cat "$T/probe.out" "$T/probe.err"
ok "the probe" probe
for l in "exception=caught alive=0" "containers=999 999" \
    "printf=7   2.5 0.5 x ab  | n=19" "math=5.0000 0.7854" \
    "setenv-keep=one" "setenv-over=three" "setenv-bad=-1 EINVAL" \
    "setenv-child=three" "child-status=0" "mkstemp=yes" \
    "iconv=0 left=0 00000430" "probe=done"; do
  hasline "$T/probe.out" "$l" "the probe"
done
/usr/bin/chatr "$T/groff-probe-program" > "$T/chatr.txt" 2>&1 || true
cat "$T/chatr.txt"
eq "$(sed 1d "$T/chatr.txt" | grep -c -E 'libstdc|libgcc|libiconv|/build/|/opt/' || true)" "0" \
  "libraries outside /usr/lib in the probe"
# What libstdc++ alone brings into a program, with the filter of c99fmt.
c99fmt "$T/groff-probe-program" > "$T/probe-formats.txt"
empty "$T/probe-formats.txt" "the list of C99 formats in the probe besides libstdc++'s own texts"
# Which UTF-8 locale the tests take, and what "locale charmap" says in each
# locale. nroff.sh asks for that first (first run: the spelling is not
# known; the patch takes the names of nl_langinfo() and, after it, the name
# of the locale).
ULOC=
for l in C.utf8 en_US.utf8 univ.utf8; do
  if /usr/bin/locale -a | grep "^$l\$" > /dev/null; then
    ULOC=$l
    break
  fi
done
[ -n "$ULOC" ] || flunk "none of C.utf8, en_US.utf8 and univ.utf8 in locale -a"
for l in C "$ULOC" en_US.iso88591; do
  rn 20 "$T" charmap "LC_ALL=$l" /usr/bin/locale charmap
  echo "locale charmap in $l: status $RC, [$(head -n 1 "$T/charmap.out")]"
  rn 20 "$T" probe "LC_ALL=$l" "$T/groff-probe-program" "$T"
  echo "nl_langinfo(CODESET) in $l: $(grep '^codeset=' "$T/probe.out" || true)"
done
rm -f "${T:?}/groff-probe-program" "$T/groff-probe.o" "$T/progname-setenv.o" "$T/chatr.txt" "$T/probe-formats.txt"

# ---------------------------------------------------------------------
# configure.
cd "$SRC"
# The generated files of the archive: the same after make as before it.
SHIPPED="configure aclocal.m4 Makefile.in src/include/config.hin
 src/preproc/eqn/eqn.cpp src/preproc/eqn/eqn.hpp src/preproc/pic/pic.cpp
 src/preproc/pic/pic.hpp src/preproc/refer/label.cpp src/preproc/refer/label.hpp
 doc/groff.texi doc/groff.info doc/groff.txt doc/groff.html doc/groff.pdf doc/groff.dvi"
# shellcheck disable=SC2086
cksum $SHIPPED > "$K/shipped-before.sum" || { echo "FAIL: cksum of the generated files of the archive"; exit 1; }
printf '%s\n' '#!/usr/bin/sh' \
  '# Not a troff. It is here so that the configure of groff finds one that does' \
  '# not say it is GNU troff, and sets the prefix "g" (GROFF_G in m4/groff.m4).' \
  'exit 1' > "$K/first/troff"
chmod 755 "$K/first/troff"
# The rules of the Makefile start "sed" and "awk" by those names. HP's sed
# drops a last line without a newline and has a limit on its commands, and
# HP's awk stops at a line of 3,000 bytes.
ln -s "$GSED" "$K/gnubin/sed"
ln -s "$GAWK" "$K/gnubin/awk"
echo "== configure: $(date)"
#   PAGE=letter     else configure asks the papersize file, resolv.conf and
#                   the domain name of the build host, and a depot is for
#                   other hosts too
#   PSPRINT, DVIPRINT   what "groff -l" pipes into; else configure looks
#                   for a spooler on this host
#   YACC=false      a parser that would be made again stops the build
#   PKG_CONFIG_LIBDIR   an empty directory: nothing is found by pkg-config
#   GREP, SED, EGREP   by full path, because the names end up in files that
#                   are installed (an example of hdtbl), and $K/gnubin must not
( PATH="$K/first:$K/gnubin:$PATH" && export PATH &&
  ./configure --prefix="$PREFIX" \
    --without-x --with-gs=no --without-urw-fonts --with-uchardet=no \
    --with-compatibility-wrappers=no --with-libiconv-prefix="$K/iconv" \
    PAGE=letter PSPRINT=lp DVIPRINT=lp YACC=false \
    PERL="$PERL" M4="$GM4" AWK="$GAWK" SED="$GSED" \
    GREP="$GGREP" EGREP="$GGREP -E" \
    PKG_CONFIG=/opt/pkgconf/bin/pkg-config PKG_CONFIG_LIBDIR="$K/pc" PKG_CONFIG_PATH= \
    CC="$CC" CXX="$CXX" CFLAGS=-O2 CXXFLAGS=-O2 LDFLAGS="$BLD" \
    gl_cv_func_snprintf_retval_c99=no ) > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
tail -n 40 configure.out
echo "== configure, done: $(date)"
# What configure decided, for the log and as checks.
grep -E '^(g|SHORT_VERSION|CC|CXX|CFLAGS|CXXFLAGS|CPPFLAGS|LDFLAGS|LIBS|LIBM|LIBICONV|PERL|AWK|M4|YACC|PAGE|PSPRINT|GHOSTSCRIPT|DIFF_PROG|POSIX_SHELL_PROG|INSTALL_INFO|MAKEINFO|MAKE_DEFINES_RM_TRUE|RM|fontpath|legacyfontdir|systemtmacdir|libprogramdir|indexdir|datasubdir|docdir) *=' Makefile || true
eq "$(grep -c '^g = g$' Makefile || true)" "1" "the prefix g in the Makefile"
eq "$(grep -c "^SHORT_VERSION = $VER\$" Makefile || true)" "1" "SHORT_VERSION in the Makefile"
eq "$(grep -c '^PAGE = letter$' Makefile || true)" "1" "PAGE = letter in the Makefile"
eq "$(grep -c "^PERL = $PERL\$" Makefile || true)" "1" "PERL in the Makefile"
eq "$(grep -c '^YACC = false$' Makefile || true)" "1" "YACC = false in the Makefile"
eq "$(grep -c "^LIBICONV = $K/iconv/lib/libiconv\\.a *\$" Makefile || true)" "1" "LIBICONV is the archive, in the Makefile"
eq "$(grep -c '^#define HAVE_ICONV 1' src/include/config.h || true)" "1" "HAVE_ICONV in config.h"
eq "$(grep -c '^#define HAVE_UCHARDET' src/include/config.h || true)" "0" "HAVE_UCHARDET in config.h"
eq "$(grep -c '^#define HAVE_MKSTEMP 1' src/include/config.h || true)" "1" "HAVE_MKSTEMP in config.h"
# A conditional that is off leaves its lines in the Makefile as comments.
eq "$(grep -c '^GROFF_INFO = ' Makefile || true)" "0" "GROFF_INFO in the Makefile (makeinfo was found)"
eq "$(grep -c '^GROFF_PDF = ' Makefile || true)" "0" "GROFF_PDF in the Makefile (tex was found)"

# mk <argument>...: make, with the commands shown and without the documents
# that groff would have to format. GNU make takes a rule whose list of
# targets is empty as no rule at all.
mk() {
  /usr/bin/env "PATH=$K/gnubin:$PATH" "$MAKE" V=1 \
    PROCESSEDDOCFILES_PDF= PROCESSEDDOCFILES_PS= PROCESSEDDOCFILES_TXT= \
    PROCESSEDEXAMPLEFILES_PS= MOMPROCESSEDEXAMPLEFILES= \
    HDTBLPROCESSEDEXAMPLEFILES= nodist_sboxespdfdoc_DATA= "$@"
}
# nothingbad <list of commands> <what>: what make would run has no
# recursive delete, no generator this build must not start, and no run of
# the groff of the tree. The rules that format a document all set
# GROFF_COMMAND_PREFIX= or GROFF_BIN_PATH= in front of the program (the
# definitions of DOC_GROFF, MOMPDFMOM and their like in the Makefile).
# (The patterns are in variables: one of them has a parenthesis without its
# partner, which is no matter of taste inside "$( ... )" of an old shell.)
RMREC='(^|[ ;&(])(/usr/bin/|/bin/)?rm +-[A-Za-z]*[rR]'
FORBID='(^|[ ;&(/])(makeinfo|texi2dvi|texi2pdf|bison|yacc|autoconf|automake|aclocal|autoheader|autom4te|gs|ps2pdf|pstopnm|pnmtops|pnmtopng|xpmtoppm|pdftotext|wget|curl) '
RUNSIT='GROFF_COMMAND_PREFIX=|GROFF_BIN_PATH='
nothingbad() {
  grep -E "$RMREC" "$1" | head -n 5
  grep -E "$FORBID" "$1" | head -n 5
  eq "$(grep -c -E "$RMREC" "$1" || true)" "0" "recursive deletes in $2"
  eq "$(grep -c -E "$FORBID" "$1" || true)" "0" "programs in $2 that this build must not start"
  eq "$(grep -c -E "$RUNSIT" "$1" || true)" "0" "runs of the groff of the tree in $2"
}
mk -n > "$K/make-n.out" 2>&1 || { tail -n 40 "$K/make-n.out"; echo "FAIL: make -n"; exit 1; }
nothingbad "$K/make-n.out" "make -n"
echo "make -n: $(wc -l < "$K/make-n.out" | tr -d ' ') lines, $(grep -c -E ' -c -o ' "$K/make-n.out" || true) compiles"

echo "== make: $(date)"
mk > make.out 2>&1 || { tail -n 60 make.out; echo "FAIL: make"; exit 1; }
echo "== make, done: $(date)"
tail -n 5 make.out
# From here on a failed check is counted, and the recipe goes on to the end
# of the smoke test.
HARD=no
nothingbad make.out "make.out"
# What the compiler and ld said, for the log: a warning is no failure.
grep 'warning:' make.out | sort | uniq -c | sort -rn | head -n 30
# A function called without a declaration that takes or returns more than
# an int or a pointer is a failure (tools/make-implicit.sh; C only).
sh /sd/xfer/tools/make-implicit.sh make.out || flunk "make-implicit.sh on make.out"
# shellcheck disable=SC2086
cksum $SHIPPED > "$K/shipped-after.sum"
cmp "$K/shipped-before.sum" "$K/shipped-after.sum" || flunk "make changed a generated file of the archive"
cat defs.h
eq "$(grep -c '^#define PROG_PREFIX "g"$' defs.h || true)" "1" "PROG_PREFIX in defs.h"
eq "$(grep -c "^#define BINPATH \"$PREFIX/bin\"\$" defs.h || true)" "1" "BINPATH in defs.h"
# The formats of every object, for the reason given at the top.
find . -name '*.o' -print > "$K/objects.list"
nobj=$(wc -l < "$K/objects.list" | tr -d ' ')
echo "objects: $nobj"
[ "$nobj" -gt 60 ] || flunk "only $nobj objects in the build tree"
: > "$K/object-formats.txt"
while read -r o; do
  c99fmt "$o" > "$T/object-formats.txt"
  [ ! -s "$T/object-formats.txt" ] || { echo "$o:"; cat "$T/object-formats.txt"; } >> "$K/object-formats.txt"
done < "$K/objects.list"
rm -f "${T:?}/object-formats.txt"
if [ -s "$K/object-formats.txt" ]; then
  cat "$K/object-formats.txt"
  flunk "objects with a printf format the libc does not know"
fi
# preconv's iconv is GNU's, from the archive, and not the libc's.
/usr/ccs/bin/nm preconv > "$K/preconv.nm"
[ "$(grep -c 'libiconv_open' "$K/preconv.nm" || true)" -gt 0 ] || flunk "no libiconv_open in preconv"

# ---------------------------------------------------------------------
# The staged tree.
mk -n install DESTDIR="$STAGE" > "$K/install-n.out" 2>&1 ||
  { tail -n 40 "$K/install-n.out"; echo "FAIL: make -n install"; exit 1; }
# This one ends the recipe: nothing with a recursive delete is started.
HARD=yes
nothingbad "$K/install-n.out" "make -n install"
HARD=no
echo "== make install: $(date)"
# mom's hook puts a link into this directory, which "make install" itself
# makes only for the documents that are not built here.
mkdir -p "$P/share/doc/groff-$VER/pdf"
mk install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 60 install.out; echo "FAIL: make install"; exit 1; }
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "FAIL: make install made $PREFIX"
  exit 1
fi
eq "$(ls "$STAGE")" "opt" "what is in $STAGE"
eq "$(ls "$STAGE/opt")" "groff" "what is in $STAGE/opt"
G="$P/share/groff/$VER"
D="$P/share/doc/groff-$VER"
M="$P/share/man"
# The four scripts that are not in the depot, and their pages.
for n in eqn2graph pic2graph grap2graph glilypond; do
  rm -f "${P:?}/bin/$n" "${M:?}/man1/$n.1"
done
find "$P" -name '*lilypond*' -print
# gchem's page has the name of its program.
[ ! -f "$M/man1/chem.1" ] || mv "$M/man1/chem.1" "$M/man1/gchem.1"
# mom's hook makes an absolute link to an example this build does not make.
if [ -h "$D/pdf/mom-pdf.pdf" ]; then
  rm -f "${D:?}/pdf/mom-pdf.pdf"
fi
[ ! -d "$D/pdf" ] || rmdir "$D/pdf"
# indxbib's hook makes a link to the /usr/lib/eign of the build host when
# there is one; the depot gets the list of common words of the release.
if [ -h "$G/eign" ]; then
  echo "eign was a link: $(ls -l "$G/eign")"
fi
rm -f "${G:?}/eign"
cp src/utils/indxbib/eign "$G/eign"
chmod 644 "$G/eign"
# Two perl scripts look for perl with env, in the PATH of the caller.
for n in gperl gpinyin; do
  "$PERL" -e 'my ($f, $perl) = @ARGV; open my $h, "<", $f or die "$f: $!\n"; my @l = <$h>; close $h; $l[0] eq "#!/usr/bin/env perl\n" or die "$f begins with $l[0]"; $l[0] = "#!$perl\n"; open $h, ">", $f or die "$f: $!\n"; print $h @l; close $h or die "$f: $!\n"' "$P/bin/$n" "$PERL"
done
# Before the strip: nm lists no imports of a stripped program.
sh /sd/xfer/tools/depot-iconv.sh "$P"
for f in "$P"/bin/*; do
  case "$(firstline "$f")" in
    '#!'*) ;;
    *) /usr/ccs/bin/strip "$f" ;;
  esac
done
mkdir -p "$D"
for f in COPYING NEWS PROBLEMS README; do
  [ -f "$D/$f" ] || cp "$f" "$D/$f"
  chmod 644 "$D/$f"
done
cat > "$D/README.hpux" << 'EOF'
GNU groff 1.25.0 for HP-UX 11.11

Names. HP's nroff, tbl, neqn, soelim and col are not replaced, and HP's man
uses them as before. The programs of this depot with such a name have a g in
front: gnroff, gtbl, gneqn, gsoelim, and gtroff, geqn, gpic, grefer, ggrn,
gchem, gindxbib, glookbib. groff starts its own programs by those names, from
/opt/groff/bin.

A manual page as its author wrote it:
    groff -man -t -Tascii -P-c page.1 | more          bold by overstriking
    groff -mandoc -t -Tutf8 page.1                    in a UTF-8 terminal
    groff -mandoc -t -Tps page.1 > page.ps
    grog page.1                                       which options it needs
gnroff picks the device from the locale: utf8 in a .utf8 locale, latin1 in an
.iso88591 or .iso885915 one, else ascii.

groff writes bold and underlined text with terminal escapes. -P-c, or
GROFF_NO_SGR=1 in the environment, brings the overstriking that HP's more, ul
and col understand.

The paper is letter. For A4: groff -dpaper=a4 -P-pa4 ...

The manual pages of this depot were formatted by this groff and are stored as
unfilled text, because HP's nroff does not know the macros they are written
with. The sources are in the groff-1.25.0 archive.

PDF: gropdf uses the 14 fonts every PDF reader has; no font is embedded.
HTML: a document with a table, an equation or a picture needs Ghostscript and
netpbm, which are not part of this depot; text alone does not.
preconv: with GNU libiconv, without uchardet. Name the encoding of a file
that is not in the locale's: groff -K utf-8 ...
refer looks for a default database /usr/dict/papers/Ind; give yours with -p.

Not included: eqn2graph, pic2graph, grap2graph (ImageMagick), glilypond
(LilyPond), gxditview and xtotroff (X11), and the documents groff formats
during its own build. The Texinfo manual is in share/info/groff.info and as
text in share/doc/groff-1.25.0/groff.txt.

Safer mode is on, as in every groff: .sy, .open and .pso of a document do
nothing unless -U is given. Do not give it for a document you have not read.
EOF

echo "== the staged tree: $(date)"
ls -l "$P/bin"
du -sk "$P" "$P/bin" "$P/share/groff" "$P/share/doc" "$P/share/man" "$P/share/info"
# shellcheck disable=SC2012
eq "$(ls "$P/bin" | tr '\n' ' ')" "addftinfo afmtodit gchem gdiffmk geqn ggrn gindxbib glookbib gneqn gnroff gperl gpic gpinyin grefer grodvi groff grog grolbp grolj4 gropdf grops grotty gsoelim gtbl gtroff hpftodit lkbib mmroff pdfmom pfbtops post-grohtml pre-grohtml preconv tfmtodit " "the programs in the staged tree"
eq "$(find "$M" -type f -print | wc -l | tr -d ' ')" "52" "manual pages in the staged tree"
eq "$(find "$M" -type f -print | grep -v -c '/man[157]/' || true)" "0" "manual pages outside man1, man5 and man7"
for f in "$G/tmac/an.tmac" "$G/tmac/doc.tmac" "$G/tmac/s.tmac" "$G/tmac/m.tmac" \
    "$G/tmac/e.tmac" "$G/tmac/om.tmac" "$G/font/devascii/DESC" "$G/font/devlatin1/DESC" \
    "$G/font/devutf8/DESC" "$G/font/devps/DESC" "$G/font/devpdf/DESC" \
    "$G/font/devpdf/download" "$G/font/devhtml/DESC" "$G/font/devdvi/DESC" \
    "$G/font/devlj4/DESC" "$G/font/devlbp/DESC" "$G/eign" \
    "$P/share/info/groff.info" "$D/groff.txt" "$D/README.hpux" "$D/COPYING"; do
  [ -s "$f" ] || flunk "no $f in the staged tree"
done
for f in "$G/font/devps/DESC" "$G/font/devpdf/DESC"; do
  eq "$(grep '^papersize' "$f" || true)" "papersize letter" "the paper in $f"
done
# No link but the one from "current" to the version, no set-id file, and
# everything readable.
find "$STAGE" ! -type f ! -type d -print > "$K/special.list"
cat "$K/special.list"
eq "$(grep -v "^$P/share/groff/current\$" "$K/special.list" | wc -l | tr -d ' ')" "0" "links and special files besides share/groff/current"
if [ -h "$P/share/groff/current" ]; then
  eq "$(ls -l "$P/share/groff/current" | sed 's/^.* -> //')" "$VER" "where share/groff/current points"
fi
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "set-id files in the staged tree"
eq "$(find "$STAGE" -type f ! -perm -444 -print | wc -l | tr -d ' ')" "0" "files in the staged tree that not everybody may read"
eq "$(find "$STAGE" -type d ! -perm -555 -print | wc -l | tr -d ' ')" "0" "directories in the staged tree that not everybody may enter"

# The first line of each script, and perl's opinion of its own ones. "perl
# -c" loads the modules a script asks for with "use" (first run: whether
# Math::Trig, which gchem needs, is in this perl).
for f in "$P"/bin/*; do
  n=${f##*/}
  l=$(firstline "$f")
  case "$l" in
    '#!'*perl*)
      echo "$n: $l"
      eq "$l" "#!$PERL" "the first line of $n"
      rn 60 "$T" perlc "$PERL" -c "$f"
      ok "perl -c $n" perlc
      ;;
    '#!'*)
      echo "$n: $l"
      case "$l" in
        '#!/bin/sh'|'#!/usr/bin/sh'|'#!/bin/ksh'|'#!/usr/bin/ksh') ;;
        *) flunk "the first line of $n is [$l]" ;;
      esac
      "/usr/bin/sh" -n "$f" || flunk "sh -n $n"
      ;;
  esac
done
eq "$(grep -c "GROFF_BIN_PATH=$PREFIX/bin" "$P/bin/gnroff" || true)" "1" "the programs' directory in gnroff"
eq "$(grep -c '^exec \${GROFF_COMMAND_PREFIX-g}eqn ' "$P/bin/gneqn" || true)" "1" "the prefix in gneqn"
grep '^DIFFCMD=' "$P/bin/gdiffmk" || true

# ---------------------------------------------------------------------
# The smoke test. Every program is the staged one, and it finds only the
# staged programs, fonts and macros: the three variables go first, and
# /opt/groff is not there. The stand-ins are first in PATH.
echo "== smoke test: $(date)"
GENV="GROFF_BIN_PATH=$P/bin GROFF_FONT_PATH=$G/font GROFF_TMAC_PATH=$G/tmac"
X="$P/bin"

# (k) The versions. "groff -v" starts the whole pipeline with -v, so this
# line is also the first proof that the driver finds each program.
# shellcheck disable=SC2086
rn 120 "$T" version $GENV "$X/groff" -v -k -s -t -e -p -g -R -Tascii
cat "$T/version.out"
ok "groff -v with every preprocessor" version
hasline "$T/version.out" "GNU groff version $VER" "groff -v"
for n in preconv soelim refer pic tbl grn eqn troff grotty; do
  eq "$(nlines "$T/version.out" "^GNU $n \\(groff\\) version 1\\.25\\.0")" "1" "lines of $n in groff -v"
done
eq "$(nlines "$T/version.out" 'with iconv support')" "1" "preconv says with iconv support"
for n in grops grodvi grolbp grolj4 pre-grohtml post-grohtml lkbib glookbib \
    gindxbib addftinfo hpftodit tfmtodit gropdf pdfmom afmtodit grog gdiffmk; do
  # shellcheck disable=SC2086
  rn 60 "$T" oneversion $GENV "$X/$n" --version
  if [ "$(nlines "$T/oneversion.out" '\(groff\) (version )?1\.25\.0')" = 0 ]; then
    show "$T/oneversion.out"
    show "$T/oneversion.err"
    flunk "$n --version (status $RC) does not name 1.25.0"
  fi
done

# (a) A manual page: .TH .SH .TP .B .I, a table of 70 text blocks (HP's tbl
# stops at 62), \: and \~, and one input line of 415 bytes.
#   an.tmac (lines 118 to 139 and 522 to 535): with cR=1, the default in
#   nroff mode, one long page: "ID(1)  General Commands Manual  ID(1)" first,
#   and last the 4th argument of .TH, the date and ID(1). Headings begin in
#   the first column.
#   grotty -c (-P-c) writes bold as "c BS c" and underlined as "_ BS c".
# shellcheck disable=SC2086
rn 300 "$T" manpage $GENV "$X/groff" -man -t -Tascii -P-c "$T/smoke-roff-page.1"
ok "groff -man -t" manpage
empty "$T/manpage.err" "the standard error of groff -man -t"
[ "$(nlines "$T/manpage.out" 'b\x08bo\x08ol\x08l')" -gt 0 ] || flunk "groff -man: no overstruck boldface"
[ "$(nlines "$T/manpage.out" '_\x08s_\x08l_\x08a')" -gt 0 ] || flunk "groff -man: no underlined slanted"
plain "$T/manpage.out" "$T/manpage.txt"
echo "longest line of the page: $("$PERL" -ne 'chomp; 1 while s/.\x08//; $m = length if length > ($m || 0); END { print $m || 0 }' "$T/manpage.out")"
eq "$(head -n 1 "$T/manpage.txt")" "SMOKE-ROFF-PAGE(1) General Commands Manual SMOKE-ROFF-PAGE(1)" "the first line of the page"
eq "$(tail -n 1 "$T/manpage.txt")" "hpux-depots test 2026-01-02 SMOKE-ROFF-PAGE(1)" "the last line of the page"
for l in "NAME" "DESCRIPTION" "LONG LINE" "BIG TABLE" "LAST SECTION" \
    "smoke-roff-page - a page of the smoke test" \
    "The word boldface is bold and the word slanted is underlined." \
    "-x The tag of this paragraph is an option." \
    "A path with break points: alpha/beta/gamma. A hard blank: one two." \
    "row01 text of block 01" "row70 text of block 70" "The end."; do
  hasline "$T/manpage.txt" "$l" "the page of groff -man -t"
done
eq "$(nlines "$T/manpage.txt" '^row[0-9][0-9] text of block [0-9][0-9]$')" "70" "rows of the table"
eq "$("$PERL" -e 'open my $h, "<", $ARGV[0] or exit 0; local $/; my $t = <$h>; my @w = $t =~ /\bword(\d{3})\b/g; print "@w" eq join(" ", map { sprintf "%03d", $_ } 1 .. 52) ? "in order" : "@w"' "$T/manpage.txt")" "in order" "the 52 words of the long line"
eq "$(nlines "$T/manpage.out" '^\S.*\S')" "7" "lines that begin in the first column (header, five headings, footer)"

# The installed groff has none of the three variables and finds its fonts and
# macros by the paths compiled in. (searchpath.cpp looks beside the program
# only under _WIN32.) /opt/groff is not there yet, so the paths are read out
# of the programs; tools/installed-check.sh runs the installed one.
for f in groff gtroff; do
  LC_ALL=C strings -a "$X/$f" > "$T/paths.txt"
  has "$T/paths.txt" "/opt/groff/share/groff/1.25.0/font" "the font directory compiled into $f"
done
has "$T/paths.txt" "/opt/groff/share/groff/1.25.0/tmac" "the macro directory compiled into gtroff"

# (b) An mdoc page. doc.tmac writes .Nd as an em dash, which is "--" on the
# ascii device.
# shellcheck disable=SC2086
rn 300 "$T" mdocpage $GENV "$X/groff" -mdoc -Tascii -P-c "$T/smoke-mdoc-page.1"
ok "groff -mdoc" mdocpage
empty "$T/mdocpage.err" "the standard error of groff -mdoc"
plain "$T/mdocpage.out" "$T/mdocpage.txt"
hasline "$T/mdocpage.txt" "smoke-mdoc-page -- a page in the other macro package" "the NAME line of the mdoc page"
hasline "$T/mdocpage.txt" "The smoke-mdoc-page page has one option, -v." "the text of the mdoc page"

# (c) An equation, on the ascii device. eqn sets its own spaces, so they
# are taken out.
# shellcheck disable=SC2086
rn 120 "$T" equation $GENV "$X/groff" -e -Tascii -P-c "$T/smoke-equation.eqn"
ok "groff -e" equation
plain "$T/equation.out" "$T/equation.txt"
eq "$(tr -d ' \n' < "$T/equation.txt")" "x+y=z" "the equation"
# gneqn is a script that starts geqn (neqn-sh.patch).
# shellcheck disable=SC2086
rn 60 "$T" gneqn $GENV "$X/gneqn" "$T/smoke-equation.eqn"
ok "gneqn" gneqn
[ -s "$T/gneqn.out" ] || flunk "gneqn wrote nothing"

# (d) gsoelim, alone and as groff -s.
# shellcheck disable=SC2086
rn 60 "$T" soelim $GENV "$X/gsoelim" "$T/smoke-outer-file.tr"
ok "gsoelim" soelim
for l in "first line of the outer file" "text of the inner file" "last line of the outer file"; do
  hasline "$T/soelim.out" "$l" "gsoelim"
done
eq "$(nlines "$T/soelim.out" '^\.so')" "0" ".so lines left by gsoelim"
# shellcheck disable=SC2086
rn 60 "$T" soelimrun $GENV "$X/groff" -s -Tascii -P-c "$T/smoke-outer-file.tr"
ok "groff -s" soelimrun
has "$T/soelimrun.out" "text of the inner file" "groff -s"

# grefer with a database of its own (-n: not the default one), gpic, and
# preconv with an encoding it needs iconv for: KOI8-R 0xC1 is U+0430.
# shellcheck disable=SC2086
rn 60 "$T" refer $GENV "$X/grefer" -n -p "$T/smoke-database.ref" "$T/smoke-references.tr"
ok "grefer" refer
has "$T/refer.out" "A Title of Depots" "grefer"
# shellcheck disable=SC2086
rn 60 "$T" picture $GENV "$X/groff" -p -Tascii -P-c "$T/smoke-picture.pic"
ok "groff -p" picture
has "$T/picture.out" "inside" "groff -p"
printf '\301 end\n' > "$T/smoke-koi8r-text.tr"
# shellcheck disable=SC2086
rn 60 "$T" preconv $GENV "$X/preconv" -r -e KOI8-R "$T/smoke-koi8r-text.tr"
ok "preconv -e KOI8-R" preconv
has "$T/preconv.out" '\[u0430] end' "preconv -e KOI8-R"

# (e) gnroff and the devices. The input has \['e]: C3 A9 in UTF-8, E9 in
# Latin-1.
# shellcheck disable=SC2086
rn 60 "$T" nroffutf8 $GENV "LC_ALL=$ULOC" "$X/gnroff" "$T/smoke-accented-e.tr"
ok "gnroff in $ULOC" nroffutf8
case "$(hexof "$T/nroffutf8.out")" in
  *636166c3a920636c6f736564*) ;;
  *) hexof "$T/nroffutf8.out" | cut -c1-200; flunk "gnroff in $ULOC does not write UTF-8" ;;
esac
# shellcheck disable=SC2086
rn 60 "$T" nrofflatin $GENV "$X/gnroff" -Tlatin1 "$T/smoke-accented-e.tr"
ok "gnroff -Tlatin1" nrofflatin
case "$(hexof "$T/nrofflatin.out")" in
  *636166e920636c6f736564*) ;;
  *) hexof "$T/nrofflatin.out" | cut -c1-200; flunk "gnroff -Tlatin1 does not write E9" ;;
esac
# shellcheck disable=SC2086
rn 60 "$T" nroffascii $GENV "$X/gnroff" -c "$T/smoke-accented-e.tr"
ok "gnroff in the C locale" nroffascii
eq "$(nlines "$T/nroffascii.out" '[\x80-\xff]')" "0" "lines with bytes above 127 from gnroff in the C locale"
has "$T/nroffascii.out" "closed" "gnroff in the C locale"
# -V prints the command line: the device each locale gets.
for l in "C ascii" "$ULOC utf8" "en_US.iso88591 latin1"; do
  # shellcheck disable=SC2086
  set -- $l
  # shellcheck disable=SC2086
  rn 60 "$T" nroffdevice $GENV "LC_ALL=$1" "$X/gnroff" -V "$T/smoke-accented-e.tr"
  ok "gnroff -V in $1" nroffdevice
  has "$T/nroffdevice.out" " -T$2 " "the device of gnroff in $1"
done

# (f) PostScript (grops, ps.cpp): "%%Pages:" is in the header.
# shellcheck disable=SC2086
rn 120 "$T" postscript $GENV "$X/groff" -Tps "$T/smoke-plain-text.tr"
ok "groff -Tps" postscript
empty "$T/postscript.err" "the standard error of groff -Tps"
eq "$(head -n 1 "$T/postscript.out")" "%!PS-Adobe-3.0" "the first line of the PostScript"
eq "$(tail -n 1 "$T/postscript.out")" "%%EOF" "the last line of the PostScript"
hasline "$T/postscript.out" "%%Pages: 1" "the PostScript"
hasline "$T/postscript.out" "%%Creator: groff version $VER" "the PostScript"
[ "$(nlines "$T/postscript.out" '^%%(DocumentNeededResources:|\+) font Times-Roman$')" -gt 0 ] ||
  flunk "no resource line for Times-Roman in the PostScript"
grep '^%%DocumentMedia:' "$T/postscript.out" || true

# (g) PDF, by a perl program (first run: Compress::Zlib in this perl; without
# it gropdf says so and writes the pages uncompressed).
# shellcheck disable=SC2086
rn 300 "$T" portable $GENV "$X/groff" -Tpdf "$T/smoke-plain-text.tr"
show "$T/portable.err"
ok "groff -Tpdf" portable
case "$(head -n 1 "$T/portable.out" | cut -c1-7)" in
  %PDF-1.) ;;
  *) flunk "groff -Tpdf does not begin with %PDF-1." ;;
esac
eq "$(tail -n 1 "$T/portable.out")" "%%EOF" "the last line of the PDF"
hasline "$T/portable.out" "startxref" "the PDF"

# (h) HTML, of a text that needs neither gs nor netpbm.
# shellcheck disable=SC2086
rn 300 "$T" hypertext $GENV "$X/groff" -Thtml "$T/smoke-plain-text.tr"
show "$T/hypertext.err"
ok "groff -Thtml" hypertext
has "$T/hypertext.out" "Plain text for a printer." "the HTML"
has "$T/hypertext.out" "</html>" "the HTML"

# (i) grog on the page of (a).
# shellcheck disable=SC2086
rn 120 "$T" guess $GENV "$X/grog" "$T/smoke-roff-page.1"
ok "grog" guess
eq "$(cat "$T/guess.out")" "groff -t -man $T/smoke-roff-page.1" "what grog prints"

# gdiffmk marks the lines that differ (first run: whether the diff that
# configure chose takes -D the way the script gives it).
printf 'same line\nold line\n' > "$T/smoke-older-text.tr"
printf 'same line\nnew line\n' > "$T/smoke-newer-text.tr"
rn 60 "$T" marks "$X/gdiffmk" "$T/smoke-older-text.tr" "$T/smoke-newer-text.tr"
ok "gdiffmk" marks
[ "$(nlines "$T/marks.out" '^\.mc \S')" -gt 0 ] || { show "$T/marks.out"; flunk "gdiffmk marks nothing"; }

# (j) A macro package that is not there. A program of the pipeline that
# fails counts as 1 (pipeline.c, run_pipeline()), and groff leaves with that
# shifted by two (groff.cpp, main()).
# shellcheck disable=SC2086
rn 60 "$T" nopackage $GENV "$X/groff" -m no-such-package -Tascii "$T/smoke-plain-text.tr"
eq "$RC" "4" "the exit status of groff with a macro package that is not there"
has "$T/nopackage.err" "no-such-package" "the message about a macro package that is not there"
has "$T/nopackage.err" "No such file or directory" "the message about a macro package that is not there"

# (m) groff's own page as the build made it.
# shellcheck disable=SC2086
rn 300 "$T" ownpage $GENV "$X/groff" -man -t -Tascii -P-c "$SRC/src/roff/groff/groff.1"
ok "groff on groff.1" ownpage
plain "$T/ownpage.out" "$T/ownpage.txt"
hasline "$T/ownpage.txt" "groff - front end to the GNU roff document formatting system" "groff.1"

# ---------------------------------------------------------------------
# The 52 manual pages: formatted by the staged groff, written as unfilled
# text over the staged file, and printed by HP's programs. -rCS=1 writes
# the section headings in capitals (an.tmac, doc.tmac), as HP's pages have
# them; catman -w looks for "NAME".
echo "== the manual pages: $(date)"
npage=0
for page in "$M"/man[157]/*; do
  npage=$((npage + 1))
  b=${page##*/}
  popt=$("$PERL" "$R/groff-manplain.pl" -o "$page") || { flunk "the first line of $b"; continue; }
  # shellcheck disable=SC2086
  rn 900 "$T" page $GENV "$X/groff" $popt -mandoc -Tascii -P-c -rLL=78n -rCS=1 "$page"
  # A message of troff is shown and not counted: groff_char(7) shows
  # characters the ascii device does not have.
  [ ! -s "$T/page.err" ] || { echo "$b:"; show "$T/page.err"; }
  if [ "$RC" != 0 ]; then
    flunk "groff on $b: exit status $RC"
    continue
  fi
  if "$PERL" "$R/groff-manplain.pl" -w "$T/page.out" "${b%.*}" "${b##*.}" > "$T/page.man" &&
      "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/page.man" > "$T/page.hp"; then
    cat "$T/page.hp" > "$page"
  else
    flunk "$b was not written as unfilled text"
    continue
  fi
  hpman "$page" "$T/page.txt"
  if [ -s "$T/hpman.err" ]; then
    show "$T/hpman.err"
    flunk "HP's tbl, neqn or nroff has something to say about $b"
  fi
  "$PERL" "$R/groff-manplain.pl" -c "$T/page.out" "$T/page.txt" || flunk "$b loses lines in HP's nroff"
  last=$("$PERL" "$R/groff-manplain.pl" -l "$T/page.out" | tail -n 1)
  plain "$T/page.txt" "$T/page.sq"
  hasline "$T/page.sq" "$last" "the last heading of $b as HP's nroff prints it"
done
eq "$npage" "52" "manual pages looked at"
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" || rc=$?
eq "$rc" "0" "man-scan.pl on the staged tree"
hpman "$M/man1/groff.1" "$T/page.txt"
show "$T/page.txt"

# (l) None of the stand-ins was ever called.
if [ -f "$T/standin-calls.txt" ]; then
  cat "$T/standin-calls.txt"
  flunk "a program of the depot started one of HP's names"
fi

# The formats of the finished programs, without libstdc++'s exception texts.
for f in "$P"/bin/*; do
  c99fmt "$f" > "$T/formats.txt"
  empty "$T/formats.txt" "the list of C99 formats in ${f##*/}"
done

# ---------------------------------------------------------------------
# The test cleans up after itself, by name. A file nobody expected keeps
# its directory, and that is a failure.
cd /build/tmp
for n in envcheck standin probe charmap version oneversion perlc manpage \
    mdocpage equation gneqn soelim soelimrun refer picture preconv \
    nroffutf8 nrofflatin nroffascii nroffdevice postscript portable hypertext \
    guess marks nopackage ownpage page; do
  rm -f "${T:?}/$n.out" "${T:?}/$n.err"
done
for n in troff nroff tbl eqn neqn pic refer soelim grn col; do
  rm -f "${T:?}/standins/$n"
done
for n in standin-calls.txt times.out hpman.err formats.txt paths.txt manpage.txt \
    mdocpage.txt \
    equation.txt ownpage.txt page.txt page.sq page.man page.hp \
    smoke-formatted.txt smoke-formatted.1 smoke-formatted.hp smoke-formatted.out \
    smoke-roff-page.1 smoke-mdoc-page.1 smoke-equation.eqn smoke-outer-file.tr \
    smoke-inner-file.tr smoke-accented-e.tr smoke-plain-text.tr smoke-database.ref \
    smoke-references.tr smoke-picture.pic smoke-koi8r-text.tr \
    smoke-older-text.tr smoke-newer-text.tr; do
  rm -f "${T:?}/$n"
done
gone "$T/standins"
gone "$T/home"
gone "$T"
if [ "$BAD" != 0 ]; then
  echo "FAIL: $BAD checks of the smoke test failed (grep the log for SMOKE FAIL)"
  exit 1
fi
echo "== smoke test, done: $(date)"

# ---------------------------------------------------------------------
# The gates, and the depot.
HARD=yes
if [ -n "$HOME0" ]; then HOME=$HOME0; else HOME=/; fi
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR || true
fi
# No name of a build directory in an installed file. /opt/gcc95 is a link
# to /build/opt/gcc95 and gcc reports the real name.
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P"
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "FAIL: depot-deps.sh: exit $rc"
  exit 1
fi
# depot-printf.sh lists C++ programs for libstdc++'s exception texts and
# then ends with 1. It is run for the log; the gate is the check of every
# program with those texts taken out, above. 2 is "nothing to look at".
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "FAIL: depot-printf.sh: exit $rc"
  exit 1
fi
sh /sd/xfer/tools/depot-pread.sh "$P"

cp "$R/groff.psf" "$PSF"
for cs in groff.configure groff.unconfigure; do
  cp "$R/$cs" "/build/src/$cs"
  chmod 755 "/build/src/$cs"
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ "/build/depots/groff-${VER}-hppa-11.11.depot"
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$K/swlist-files.txt"
echo "lines of swlist -l file: $(wc -l < "$K/swlist-files.txt" | tr -d ' ')"
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage"
  exit 1
fi
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "FAIL: $PREFIX exists after the build"
  exit 1
fi
cp "/build/depots/groff-${VER}-hppa-11.11.depot" /sd/out/
ls -l "/sd/out/groff-${VER}-hppa-11.11.depot"
echo BUILD_OK > /var/tmp/groff-build.status
trap - EXIT
