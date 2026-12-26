#!/usr/bin/sh
# Build GNU Automake 1.20 for HP-UX B.11.11 (PA-RISC) and package it as the
# depot automake-1.20-hppa-11.11.depot, installed under /opt/automake.
#
# Run twice on the build host, on 2026-12-26: queue job 290 built the
# depot on the first run, in 63 seconds, with the staged Autoconf 2.73,
# and left the home of its scratch tree behind with swpackage's .sw in it
# (see where HOME is given back, before the gates); job 298 built it
# again and left nothing.
# It was written as a draft before that run. Every expected answer below
# was read in the release's sources on the workstation, where nothing of
# the release was started. Two parts were tried there with what the
# workstation has of its own (automake 1.18.1, autoconf 2.72, GNU make,
# gcc, groff): the smoke test from its step 0 to its cleanup, and
# manfix.pl, man-hpux.pl -s and the phrases of manfmt on the pages its
# help2man 1.49.3 wrote for 1.18.1. Unpacking, configure, make, install,
# HP's nroff, the gates and swpackage were first tried by that run.
#
# Source: https://ftp.gnu.org/gnu/automake/automake-1.20.tar.xz
#   sha256 f6f34dad4cbe395715762b0710f7c511e39bd5cf777e6b95818ccbecf7714248
#   size 1694124, cksum 3623849518
#   Checked on the workstation on 2026-12-26 with gpgv against the detached
#   signature automake-1.20.tar.xz.sig and https://ftp.gnu.org/gnu/gnu-keyring.gpg:
#   a good signature of 2026-11-07 by the EdDSA key
#   D5D527E7E338A682CBADB1C1217FCF7314636C07. Key ring and archive come from
#   one site, so this says the archive is what that key signed, and no
#   more. The sha256 is also that of the copy that was in ~/hpux-xfer/src
#   before this recipe was written.
#
# What is in the depot
#   bin/automake, bin/aclocal      perl scripts, "#!/opt/perl/bin/perl"
#   bin/automake-1.20,             relative symbolic links to the two. The
#   bin/aclocal-1.20               release makes hard links; no recipe here
#                                  has put a hard link through swpackage,
#                                  and the pkgconf and unzip depots ship
#                                  links of this kind.
#   share/automake-1.20/           Automake/*.pm, am/*.am, and the scripts
#                                  "automake --add-missing" hands out, with
#                                  their execute bits
#   share/aclocal-1.20/            the m4 macros of the release
#   share/aclocal/                 README of the release, and dirlist (below)
#   share/man/man1/                automake.1 and aclocal.1 (below)
#   share/info/                    automake.info, its three parts and
#                                  automake-history.info as the release has
#                                  them, no "dir" file (as recipes/autoconf)
#   share/doc/automake/            amhello-1.0.tar.gz (the release installs
#                                  it), COPYING, AUTHORS, NEWS, README,
#                                  THANKS, README.hpux
#
# Decisions
# - perl: PERL=/opt/perl/bin/perl is given to configure, which writes it
#   into the first line of both scripts.
# - Autoconf: automake starts "autoconf --trace" and aclocal starts
#   "autom4te --language Autoconf-without-aclocal-m4" at every run. The
#   release compiles in the names it finds in AUTOCONF and AUTOM4TE at
#   configure time, bare "autoconf" and "autom4te" without them. Here the
#   full paths /opt/autoconf/bin/autoconf and /opt/autoconf/bin/autom4te
#   are compiled in, as the autoconf depot compiles in /opt/gm4/bin/m4:
#   root's PATH need not hold /usr/local/bin. The variables AUTOCONF and
#   AUTOM4TE go before the compiled-in paths at run time.
# - configure of the release tries its Autoconf three times ("autoconf
#   --version" and twice "autoconf -o /dev/null conftest.ac", as root).
#   The three answers are given to it (am_cv_autoconf_installed,
#   am_cv_autoconf_works, am_cv_autoconf_version): /opt/autoconf need not
#   be installed when this runs, and nothing is asked to write /dev/null.
#   This recipe makes the same test itself first, with the Autoconf it
#   really has and an output file under /build/tmp.
# - Which Autoconf the test uses: /opt/autoconf when it is installed, else
#   the staged tree /build/pkg/autoconf-2.73/opt/autoconf with the
#   variables recipes/autoconf/build.sh runs it with. The recipe prints
#   which, and refuses when neither is there.
# - AM_TEST_RUNNER_SHELL=/usr/bin/sh is given to configure. Without it
#   configure puts each shell it finds through ten tests and stops when
#   none passes; the answer is used by the package's test suite only.
# - Manual pages. The release has none: "make" writes doc/automake-1.20.1
#   and doc/aclocal-1.20.1 with the help2man that is in the archive (a perl
#   script, doc/help2man), from the --help and --version texts of the two
#   scripts it has just made, and automake.1 and aclocal.1 as one-line
#   ".so" pages. The depot ships the two full pages as automake.1 and
#   aclocal.1, through recipes/automake/manfix.pl and tools/man-hpux.pl -s,
#   and no page under a versioned name.
# - Info: the release ships the info files it was built with. Their times
#   in the archive are right, so make does not look for makeinfo; the probe
#   reads the times before make, and cksum compares the files after it.
#   The same holds for doc/amhello-1.0.tar.gz, whose rule would run
#   autoreconf and "make distcheck" and delete a directory tree.
# - dirlist. aclocal reads share/aclocal/dirlist and adds each directory it
#   names to its search list when the directory exists; one that does not
#   exist is passed over without a word (bin/aclocal: "push ... if -d").
#   The depot ships a dirlist that names /opt/pkgconf/share/aclocal
#   (pkg.m4) and /opt/libtool/share/aclocal (no such depot yet). The smoke
#   test proves both halves with a dirlist of its own, and reads the
#   shipped one in its main run.
# - Links: /usr/local/bin gets automake and aclocal, /usr/local/man/man1
#   the two pages. The versioned names get no link: recipes/autoconf links
#   none (Autoconf has none). What that costs: every Makefile.in that
#   automake writes starts the programs as aclocal-1.20 and automake-1.20
#   (m4/init.m4: AM_MISSING_PROG([ACLOCAL], [aclocal-${am__api_version}]))
#   when configure.ac, a Makefile.am or an m4 file has changed, and a PATH
#   with /usr/local/bin and without /opt/automake/bin does not find them;
#   "missing" then says so and make stops. README.hpux says to have
#   /opt/automake/bin on PATH. To link them after all: one more link_one
#   line in automake.configure and one more unlink_one line in
#   automake.unconfigure, for "$PREFIX/bin/$n-1.20".
# - The compiled-in paths, and what goes before each of them:
#     Automake/*.pm        /opt/automake/share/automake-1.20   PERL5LIB (the
#                          scripts put the compiled-in directory in front)
#     am/*.am, scripts     the same directory     AUTOMAKE_LIBDIR, --libdir
#     macros of Automake   /opt/automake/share/aclocal-1.20
#                                 ACLOCAL_AUTOMAKE_DIR, --automake-acdir
#     third-party macros   /opt/automake/share/aclocal (and its dirlist)
#                                 --system-acdir; ACLOCAL_PATH adds to it
#     autoconf, autom4te   /opt/autoconf/bin/...  AUTOCONF, AUTOM4TE
#   The smoke test runs the staged programs with these variables and
#   options and refuses at the top when /opt/automake exists, so that
#   nothing of an installed copy can answer for the staged one.
#   AUTOMAKE_UNINSTALLED, the variable of the release's own test suite, is
#   not used: with it aclocal empties both of its macro directories.
# - make install DESTDIR=: every install rule of the release's Makefile.in
#   writes under $(DESTDIR); AM_UPDATE_INFO_DIR=no keeps it from starting
#   an install-info program.
# - Nothing is compiled into the depot, so the gates for compiled programs
#   have nothing to read. The smoke test compiles two C files of its own
#   with /opt/gcc95/bin/gcc; they are not shipped.
# - The package's own test suite (about 1,360 scripts under t/) is not run
#   here and there is no check.sh yet; see what the recipe's author
#   reported about it.
# - The smoke test does not run dist, distcheck, clean, distclean,
#   maintainer-clean or uninstall of the Makefile it generates: those
#   rules delete directory trees. README.hpux says so.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/automake-build.status' EXIT
trap 'exit 143' HUP INT TERM

VER=1.20
TARBALL=/sd/xfer/src/automake-${VER}.tar.xz
TARSUM=f6f34dad4cbe395715762b0710f7c511e39bd5cf777e6b95818ccbecf7714248
PREFIX=/opt/automake
SRC=/build/src/automake-${VER}
STAGE=/build/pkg/automake-${VER}
DEPOT=/build/depots/automake-${VER}
PSF=/build/src/automake.psf
P="$STAGE$PREFIX"
T=/build/tmp/automake-check.$$
PERL=/opt/perl/bin/perl
GM4=/opt/gm4/bin/m4
MAKE=/opt/gmake/bin/make
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
SH=/usr/bin/sh
R=/sd/xfer/recipes
RUN=$R/automake-run.pl
# The Autoconf of the depot (compiled into the scripts) and the staged tree
# of recipes/autoconf (used by the test when the depot is not installed).
ACI=/opt/autoconf
ACS=/build/pkg/autoconf-2.73/opt/autoconf
NAMES="automake aclocal"

# GCC 9.5 looks for its assembler under /wrk/pa20_32-4.6.1; the generated
# configure script and Makefile of the smoke test compile with it.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
# The depot goes to /sd/out at the end. The recipe makes no mount.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# The staged programs have /opt/automake compiled in four times (the perl
# modules, the am fragments and scripts, the two macro directories). The
# test puts a variable or an option in front of each; with no /opt/automake
# on the host there is also nothing a forgotten one could read. A configure
# script with --prefix=/opt/automake would read share/config.site and
# etc/config.site there, too.
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "REFUSE: $PREFIX exists. The staged automake and aclocal of the smoke test have that path compiled in; swremove automake (or move the directory away) and start again"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# No /usr/local/bin and no /opt/autoconf/bin: no autoconf, automake or
# aclocal is found by its bare name on this path.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# What the two programs, Autoconf, a configure script, make and perl would
# take from the environment of whoever started the build.
unset COLUMNS LINES || true
unset AUTOMAKE_LIBDIR ACLOCAL_AUTOMAKE_DIR ACLOCAL_PATH || true
unset AUTOMAKE_UNINSTALLED AUTOMAKE_JOBS AUTOMAKE_HELP2MAN HELP2MAN_NAME || true
unset AUTOCONF AUTOM4TE AUTOHEADER AUTORECONF AUTOUPDATE ACLOCAL AUTOMAKE || true
unset M4 AUTOM4TE_CFG AC_MACRODIR WARNINGS SOURCE_DATE_EPOCH || true
unset autom4te_perllibdir autom4te_buildauxdir trailer_m4 || true
unset AM_TEST_RUNNER_SHELL AM_UPDATE_INFO_DIR AM_COLOR_TESTS || true
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL DESTDIR || true
unset CC CFLAGS CPPFLAGS LDFLAGS LIBS CPP CXX CXXFLAGS FC F77 || true
unset YACC LEX TEX MAKEINFO AWK SED GREP EGREP FGREP ENV CDPATH || true
unset TESTS VERBOSE V PERL5LIB PERL5OPT PERLLIB || true
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++

# Everything the build takes from other depots and from the staging share,
# asked for before anything is unpacked.
for f in "$PERL" "$GM4" "$MAKE" "$GAWK" "$XZ" "$GTAR" "$CC" "$CXX" "$SH" \
    /usr/bin/env /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in "$TARBALL" "$R/automake.psf" "$R/automake.configure" \
    "$R/automake.unconfigure" "$RUN" "$R/automake-manfix.pl" \
    "$R/automake-probe.pl" /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-body.pl \
    /sd/xfer/tools/man-scan.pl /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-names.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
for n in tbl neqn nroff col cksum awk sed find sort cmp diff head tail wc tr cp ln ls; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run manfix probe; do
  "$PERL" -c "$R/automake-$f.pl" || { echo "REFUSE: perl does not take $R/automake-$f.pl"; exit 1; }
done
# The Autoconf of the test. The installed depot when there is one, else the
# staged tree of recipes/autoconf.
if [ -x "$ACI/bin/autoconf" ] && [ -x "$ACI/bin/autom4te" ]; then
  AC="$ACI"
  ACKIND=installed
elif [ -x "$ACS/bin/autoconf" ] && [ -x "$ACS/bin/autom4te" ]; then
  AC="$ACS"
  ACKIND=staged
else
  echo "REFUSE: no Autoconf. Neither $ACI/bin/autoconf (the installed depot) nor $ACS/bin/autoconf (the staged tree of recipes/autoconf) is there; automake and aclocal start it at every run"
  exit 1
fi
echo "autoconf: the $ACKIND one, $AC"
for f in share/autoconf/autom4te.cfg share/autoconf/autoconf/autoconf.m4f \
    share/autoconf/autoconf/trailer.m4 share/autoconf/Autom4te/ChannelDefs.pm \
    share/autoconf/build-aux/install-sh; do
  if [ ! -f "$AC/$f" ]; then
    echo "REFUSE: the $ACKIND Autoconf has no $AC/$f"
    exit 1
  fi
done
# The test means to find no automake of another build.
for n in automake aclocal "automake-$VER" "aclocal-$VER"; do
  if type "$n" > /dev/null 2>&1; then
    echo "REFUSE: a program $n is on the path of the build ($PATH); the smoke test expects none"
    exit 1
  fi
done
# What the shipped dirlist names, for the log. A note and not a REFUSE
# (the review of this draft asked for one when /opt/libtool exists): the
# two directories belong to other depots, reading them is what the dirlist
# is for, and the project of test 4 uses no macro of theirs, so its
# aclocal.m4 is the same with and without them. The prefix this recipe
# must not read is its own, and /opt/automake has its REFUSE above.
for d in /opt/pkgconf/share/aclocal /opt/libtool/share/aclocal; do
  if [ -d "$d" ]; then
    echo "note: $d exists; the staged aclocal of the smoke test reads its m4 files through the shipped dirlist"
  else
    echo "note: $d does not exist; the staged aclocal of the smoke test has to pass it over"
  fi
done

# --- helpers begin
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# show <file>: its first 60 lines, 300 characters of each (the line that
# names a trace command is several thousand characters long).
show() {
  "$PERL" -e 'my $n = 0; while (<>) { chomp; print substr($_, 0, 300), "\n"; last if ++$n >= 60 }' "$1"
}
# infile <file> <text>: status 0 when the text is in the file, as a plain
# string. A file that is not there ends the build.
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
# count <file> <text>: the number of lines of the file that hold the text.
count() {
  "$PERL" -e 'my ($f, $s) = @ARGV; open my $h, "<", $f or die "count: $f: $!\n"; my $n = 0; while (<$h>) { $n++ if index($_, $s) >= 0 } print $n' "$1" "$2"
}
# stray <file>: how often the file names the installed prefix, the staged
# prefix (which ends in the same words) not counted.
stray() {
  "$PERL" -e 'my ($f, $staged, $inst) = @ARGV; open my $h, "<", $f or die "stray: $f: $!\n"; local $/; my $t = <$h>; $t = "" if !defined $t; $t =~ s/\Q$staged\E//g; my $n = () = $t =~ /\Q$inst\E/g; print $n' "$1" "$P" "$PREFIX"
}
# onlypfx <file> <prefix> <what>: every line of the file begins with the
# prefix. The others are printed, 300 characters of each, and end the
# build.
onlypfx() {
  if ! "$PERL" -e 'my ($f, $p) = @ARGV; open my $h, "<", $f or die "onlypfx: $f: $!\n"; my $n = 0; while (<$h>) { next if index($_, $p) == 0; chomp; print substr($_, 0, 300), "\n"; $n++ } exit($n ? 1 : 0)' "$1" "$2"; then
    echo "SMOKE FAIL: $3: the lines above do not begin with [$2]"
    exit 1
  fi
}
# lines <file> <pattern>: how many lines of the file match the pattern. In
# perl and not with grep: a --verbose run prints one line of several
# thousand characters, the trace command.
lines() {
  "$PERL" -e 'my ($f, $re) = @ARGV; open my $h, "<", $f or die "lines: $f: $!\n"; my $n = 0; while (<$h>) { $n++ if /$re/ } print $n' "$1" "$2"
}
# manfmt <page> <output name> <its NAME line> <a phrase of its options>:
# format the page as man does. No line on standard error, the last heading
# of the page, and phrases from its first lines, its options, its address
# lines and its last section. Blanks and hyphens are taken out of both
# sides before the comparison: nroff breaks a line at a hyphen and may
# hyphenate a word.
manfmt() {
  cp /dev/null "$2.err"
  tbl -TX "$1" 2>> "$2.err" | neqn 2>> "$2.err" | nroff -man 2>> "$2.err" | col -bx > "$2.txt"
  head -n 20 "$2.err"
  eq "$(wc -l < "$2.err" | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $1"
  if ! grep '^ *SEE ALSO' "$2.txt" > /dev/null; then
    echo "SMOKE FAIL: the formatted $1 has no SEE ALSO heading, the last of the page"
    tail -n 20 "$2.txt"
    exit 1
  fi
  # The phrases are looked for in the text without its page headers and
  # footers: HP's man macros cut a page into sheets of 66 lines, and a
  # phrase that runs over the end of a sheet has both in its middle.
  "$PERL" /sd/xfer/tools/man-body.pl < "$2.txt" > "$2.body" || {
    echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $1"
    exit 1
  }
  "$PERL" -e 'local $/; my $t = <STDIN>; $t = "" if !defined $t; $t =~ s/[\s-]+//g; for my $w (@ARGV) { (my $k = $w) =~ s/[\s-]+//g; index($t, $k) >= 0 or die "SMOKE FAIL: the formatted page does not say [$w]\n" }' \
    "$3" \
    '[OPTION]...' \
    "$4" \
    'Written by Tom Tromey <tromey@redhat.com>' \
    'Report bugs to <bug-automake@gnu.org>.' \
    'License GPLv3+: GNU GPL version 3 or later <https://gnu.org/licenses/gpl.html>' \
    'info automake' \
    'should give you access to the complete manual.' < "$2.body"
}
# nameline <program>: the line of its page's NAME section in NAMELINE (the
# --name words of doc/local.mk), and a phrase of its --help text in PHRASE.
nameline() {
  case "$1" in
    automake)
      NAMELINE='automake - Generate Makefile.in files for configure from Makefile.am'
      PHRASE='add missing standard files to package' ;;
    aclocal)
      NAMELINE='aclocal - Generate aclocal.m4 by scanning configure.ac'
      PHRASE='add directory to search list for .m4 files' ;;
    *) echo "SMOKE FAIL: no NAME line known for $1"; exit 1 ;;
  esac
}
# rn <seconds> <directory> <output file> [NAME=value ...] <program> [argument ...]
# One program of the test, through run.pl: a time limit, a process group of
# its own, an environment made from nothing (PATH, HOME, TMPDIR, LC_ALL and
# the words given here). Standard output and standard error go to the
# output file, the exit status to RC.
rn() {
  rn_secs=$1
  rn_dir=$2
  rn_out=$3
  shift 3
  RC=0
  "$PERL" "$RUN" "$rn_secs" "$rn_dir" "$T/home" "$@" > "$rn_out" 2>&1 || RC=$?
}
# ac <seconds> <directory> <output file> <program> [argument ...]
# The same with the variables of the Autoconf this build uses. ACENV is
# empty for the installed one; for the staged one it holds the variables
# recipes/autoconf/build.sh gives its own staged programs.
ac() {
  ac_secs=$1
  ac_dir=$2
  ac_out=$3
  shift 3
  rn "$ac_secs" "$ac_dir" "$ac_out" \
    "AUTOCONF=$AC/bin/autoconf" "AUTOM4TE=$AC/bin/autom4te" $ACENV "$@"
}
# am <seconds> <directory> <output file> <program> [argument ...]
# The same, with the variables that make the staged automake and aclocal
# read the staged tree. The fourth compiled-in directory has no variable:
# aclocal is given --system-acdir where it is started.
am() {
  am_secs=$1
  am_dir=$2
  am_out=$3
  shift 3
  ac "$am_secs" "$am_dir" "$am_out" \
    "PERL5LIB=$P/share/automake-$VER" "AUTOMAKE_LIBDIR=$P/share/automake-$VER" \
    "ACLOCAL_AUTOMAKE_DIR=$P/share/aclocal-$VER" "$@"
}
# ok <what> <output file>: the run before this line ended with status 0.
ok() {
  if [ "$RC" != 0 ]; then
    echo "SMOKE FAIL: $1: exit status $RC"
    show "$2"
    exit 1
  fi
}
# rmcache <directory under $T>: what autom4te keeps in its autom4te.cache,
# file by file, and then the directory.
rmcache() {
  if [ -d "$T/$1/autom4te.cache" ]; then
    for i in 0 1 2 3 4 5 6 7 8 9; do
      rm -f "${T:?}/$1/autom4te.cache/traces.$i"
      rm -f "${T:?}/$1/autom4te.cache/output.$i"
      rm -f "${T:?}/$1/autom4te.cache/traces.${i}t"
      rm -f "${T:?}/$1/autom4te.cache/output.${i}t"
    done
    rm -f "${T:?}/$1/autom4te.cache/requests"
    rmdir "$T/$1/autom4te.cache" || { echo "SMOKE FAIL: files nobody expected in $T/$1/autom4te.cache"; ls -la "$T/$1/autom4te.cache"; exit 1; }
  fi
}
# --- helpers end

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3623849518 1694124" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own. HOME and TMPDIR
# of the build are in it too: autom4te reads $HOME/.autom4te.cfg (root's
# home is /), and install-sh and autom4te make their temporary directories
# under TMPDIR.
mkdir -p "$T"
mkdir "$T/home" "$T/tmp"
chmod 700 "$T/home" "$T/tmp"
HOME0=${HOME:-/}
TMPDIR0=${TMPDIR:-}
HOME="$T/home"
TMPDIR="$T/tmp"
export HOME TMPDIR
if [ "$ACKIND" = staged ]; then
  # The staged autom4te.cfg with the staged path in the place of the prefix.
  "$PERL" -e 'my ($from, $to, $in) = @ARGV; open my $h, "<", $in or die "$in: $!\n"; while (<$h>) { s/\Q$from\E/$to/g; print }' "$ACI/share/autoconf" "$AC/share/autoconf" "$AC/share/autoconf/autom4te.cfg" > "$T/staged-autom4te.cfg"
  has "$T/staged-autom4te.cfg" "args: --prepend-include '$AC/share/autoconf'" "the copy of the staged autom4te.cfg"
  ACENV="AUTOHEADER=$AC/bin/autoheader AUTOM4TE_CFG=$T/staged-autom4te.cfg autom4te_perllibdir=$AC/share/autoconf AC_MACRODIR=$AC/share/autoconf trailer_m4=$AC/share/autoconf/autoconf/trailer.m4 autom4te_buildauxdir=$AC/share/autoconf/build-aux"
else
  ACENV=
fi

# In two steps: a pipeline would hide a failure of xz.
"$XZ" -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in aclocal.m4 configure.ac bin/automake.in bin/aclocal.in \
    lib/Automake/Config.in lib/Automake/ChannelDefs.pm lib/am/check.am \
    lib/missing lib/test-driver m4/init.m4 m4/acdir/README \
    m4/internal/ac-config-macro-dirs.m4 doc/help2man doc/automake.info \
    doc/automake.info-1 doc/automake.info-2 doc/automake.info-3 \
    doc/automake-history.info doc/version.texi doc/stamp-vti \
    doc/amhello-1.0.tar.gz COPYING AUTHORS NEWS README THANKS; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC: no $f"
    exit 1
  fi
done
# The release has no manual page; make writes them. One that is there
# already would not be made here.
for f in doc/automake.1 doc/aclocal.1 "doc/automake-$VER.1" "doc/aclocal-$VER.1"; do
  if [ -f "$SRC/$f" ]; then
    echo "FAIL: the archive has a $f; this recipe was written for a release without manual pages"
    exit 1
  fi
done
cd "$SRC"
ulimit -c 0

# The cheap steps that nobody has seen on this host come before the build.
#
# 1. The probe: the perl, its modules, and the file times that keep make
#    from making the shipped files again. One line for each assumption.
echo "== probe: $(date)"
rc=0
"$PERL" "$RUN" 300 "$T" "$T/home" "$PERL" "$R/automake-probe.pl" "$SRC" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
eq "$rc" "0" "exit status of the probe"
pline() {
  sed -n "s|^$1=||p" "$T/probe.out"
}
eq "$(pline perl-5.006-or-later)" "yes" "probe: the perl is 5.006 or later"
eq "$(pline modules)" "ok" "probe: the perl modules the two programs and help2man load"
eq "$(pline glob)" "ok" "probe: perl's glob, which reads the lines of dirlist"
eq "$(pline strftime)" "ok" "probe: strftime, which writes the date of a manual page"
for f in aclocal.m4 configure t/testsuite-part.am Makefile.in \
    doc/amhello-1.0.tar.gz doc/stamp-vti doc/automake.info \
    doc/automake-history.info; do
  eq "$(pline "remake $f")" "no" "probe: make would make $f again (a file it depends on is newer; see the info lines above)"
done
eq "$(pline clock-behind-archive)" "no" "probe: the clock of this host is behind the files of the archive"
eq "$(pline probe)" "done" "probe: ran to its end"

# 2. The Autoconf this build has does what configure of the release would
#    ask of it (it is told the three answers below): its version, and a
#    configure script from a configure.ac with AC_PREREQ([2.65]).
echo "== the $ACKIND Autoconf, $AC: $(date)"
DA=autoconf-probe-directory
mkdir "$T/$DA"
cat > "$T/$DA/configure.ac" << 'EOF'
AC_PREREQ([2.65])
AC_INIT([smoke-test], [1])
AC_OUTPUT
EOF
ac 600 "$T" "$T/acversion.out" "$AC/bin/autoconf" --version
ok "autoconf --version" "$T/acversion.out"
acv=$(head -n 1 "$T/acversion.out")
case "$acv" in
  "autoconf (GNU Autoconf) 2."*) echo "$acv" ;;
  *) echo "SMOKE FAIL: $AC/bin/autoconf --version begins with [$acv], want autoconf (GNU Autoconf) 2.x"; exit 1 ;;
esac
ac 1800 "$T/$DA" "$T/acprobe.out" "$AC/bin/autoconf"
ok "autoconf on a three-line configure.ac" "$T/acprobe.out"
show "$T/acprobe.out"
if [ ! -s "$T/$DA/configure" ]; then
  echo "SMOKE FAIL: the $ACKIND autoconf wrote no configure in $T/$DA"
  ls -la "$T/$DA"
  exit 1
fi
eq "$(head -n 1 "$T/$DA/configure")" "#! /bin/sh" "first line of the configure script the $ACKIND autoconf wrote"

# What make must not make again: no makeinfo on this host, and the rules of
# aclocal.m4, configure, Makefile.in and the amhello archive start programs
# this build must not start.
SHIPPED="aclocal.m4 configure Makefile.in t/testsuite-part.am doc/automake.info doc/automake.info-1 doc/automake.info-2 doc/automake.info-3 doc/automake-history.info doc/version.texi doc/stamp-vti doc/amhello-1.0.tar.gz"
cksum $SHIPPED > "$T/shipped-before.sum"

echo "== configure: $(date)"
# PERL with its full path: it becomes the first line of both scripts.
# AUTOCONF and AUTOM4TE: the paths the scripts start (the other three names
# are written into the test suite's settings only). AWK: config.status
# hands awk lines longer than HP's awk reads. The three am_cv_ answers and
# AM_TEST_RUNNER_SHELL: see the top of this file.
./configure --prefix="$PREFIX" PERL="$PERL" AWK="$GAWK" CC="$CC" CXX="$CXX" \
  AUTOCONF="$ACI/bin/autoconf" AUTOM4TE="$ACI/bin/autom4te" \
  AUTOHEADER="$ACI/bin/autoheader" AUTORECONF="$ACI/bin/autoreconf" \
  AUTOUPDATE="$ACI/bin/autoupdate" AM_TEST_RUNNER_SHELL="$SH" \
  am_cv_autoconf_installed=yes am_cv_autoconf_works=yes am_cv_autoconf_version=yes \
  > configure.out 2>&1 || { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'checking (for perl|whether autoconf|whether ln works|build system type)|will use .* as the testsuite shell|loading site script' configure.out || true
hasnot configure.out "loading site script" "configure read a site file"
has config.log "PERL='$PERL'" "the perl configure settled on"
has config.log "am_AUTOCONF='$ACI/bin/autoconf'" "the autoconf configure writes into automake"
has config.log "am_AUTOM4TE='$ACI/bin/autom4te'" "the autom4te configure writes into aclocal"
has config.log "AM_TEST_RUNNER_SHELL='$SH'" "the shell of the test suite"

echo "== make: $(date)"
"$MAKE" V=1 > make.out 2>&1 || { tail -n 40 make.out; echo "FAIL: make"; exit 1; }
tail -n 5 make.out
# Nothing is compiled, so tools/make-implicit.sh has nothing to read. What
# has to be looked at instead: make did not make a shipped file again.
hasnot make.out "makeinfo" "make started makeinfo"
hasnot make.out "autoreconf" "make started autoreconf (the rule of doc/amhello-1.0.tar.gz)"
hasnot make.out "distcheck" "make started make distcheck (the rule of doc/amhello-1.0.tar.gz)"
cksum $SHIPPED > "$T/shipped-after.sum"
if ! cmp "$T/shipped-before.sum" "$T/shipped-after.sum"; then
  echo "FAIL: make changed aclocal.m4, configure, Makefile.in, an info file or the amhello archive of the release"
  diff "$T/shipped-before.sum" "$T/shipped-after.sum" || true
  exit 1
fi
for f in bin/automake bin/aclocal lib/Automake/Config.pm "doc/automake-$VER.1" \
    "doc/aclocal-$VER.1"; do
  if [ ! -s "$f" ]; then
    echo "FAIL: make did not make $f"
    exit 1
  fi
done
# perl takes both scripts as built (the modules from lib/).
for n in $NAMES; do
  rn 300 "$SRC" "$T/perlc-$n.out" "PERL5LIB=$SRC/lib" "$PERL" -c "bin/$n"
  cat "$T/perlc-$n.out"
  ok "perl -c bin/$n" "$T/perlc-$n.out"
  has "$T/perlc-$n.out" "bin/$n syntax OK" "perl -c bin/$n"
done

# 3. The manual pages make has just written, fixed and formatted as man
#    will format them. manfix.pl stops at a request or an escape that is
#    not on its list, man-hpux.pl -s at what it cannot write for HP's
#    nroff.
echo "== manual pages: $(date)"
for n in $NAMES; do
  "$PERL" "$R/automake-manfix.pl" "doc/$n-$VER.1" > "$T/man-$n.fix" || { echo "FAIL: manfix.pl does not take doc/$n-$VER.1 (its lines are above)"; exit 1; }
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/man-$n.fix" > "$T/man-$n.1" || { echo "FAIL: man-hpux.pl -s does not take the page of $n"; exit 1; }
  hasnot "$T/man-$n.1" '\,' "an italic correction left in the page of $n"
  hasnot "$T/man-$n.1" '\/' "an italic correction left in the page of $n"
  hasnot "$T/man-$n.1" '\f(CW' "a font HP's nroff does not have left in the page of $n"
  eq "$(lines "$T/man-$n.1" '^\.[MU][TERL]')" "0" "lines with .MT, .ME, .UR or .UE in the page of $n"
  eq "$(lines "$T/man-$n.1" '^\.so ')" "0" "lines with .so in the page of $n"
  nameline "$n"
  manfmt "$T/man-$n.1" "$T/man-$n" "$NAMELINE" "$PHRASE"
done

echo "== install into $STAGE: $(date)"
umask 022
# AM_UPDATE_INFO_DIR=no: the install rule asks that variable before it
# looks for an install-info program, so no "dir" file is written whatever
# the path holds.
"$MAKE" install DESTDIR="$STAGE" AM_UPDATE_INFO_DIR=no > install.out 2>&1 || { tail -n 40 install.out; echo "FAIL: make install"; exit 1; }
hasnot install.out "makeinfo" "make install started makeinfo"
hasnot install.out "install-info --info-dir" "make install started install-info"
# The info files are the release's, byte for byte.
for f in automake.info automake.info-1 automake.info-2 automake.info-3 \
    automake-history.info; do
  if ! cmp "doc/$f" "$P/share/info/$f"; then
    echo "FAIL: $P/share/info/$f is not the doc/$f of the release"
    exit 1
  fi
done
# The versioned names. The install rule has made each a hard link to the
# plain name (or a copy, where configure found that ln does not work); the
# depot gets a relative symbolic link.
for n in $NAMES; do
  if [ ! -f "$P/bin/$n" ] || [ ! -f "$P/bin/$n-$VER" ]; then
    echo "FAIL: make install did not install bin/$n and bin/$n-$VER"
    ls -la "$P/bin"
    exit 1
  fi
  if ! cmp "$P/bin/$n" "$P/bin/$n-$VER"; then
    echo "FAIL: $P/bin/$n-$VER is not the same file as $P/bin/$n"
    exit 1
  fi
  rm -f "${P:?}/bin/$n-$VER"
  ln -s "$n" "$P/bin/$n-$VER"
done
# The two pages as fixed above, in the place of the four files of the
# install rule (two full pages under versioned names, two ".so" lines).
for n in $NAMES; do
  for f in "$n.1" "$n-$VER.1"; do
    if [ ! -f "$P/share/man/man1/$f" ]; then
      echo "FAIL: make install did not install share/man/man1/$f"
      exit 1
    fi
    rm -f "${P:?}/share/man/man1/$f"
  done
  cp "$T/man-$n.1" "$P/share/man/man1/$n.1"
  chmod 644 "$P/share/man/man1/$n.1"
done
# The licence and the other texts of the release.
mkdir -p "$P/share/doc/automake"
for f in COPYING AUTHORS NEWS README THANKS; do
  cp "$f" "$P/share/doc/automake/$f"
  chmod 644 "$P/share/doc/automake/$f"
done
# dirlist: the macro directories of the other depots.
if [ ! -f "$P/share/aclocal/README" ]; then
  echo "FAIL: make install did not make share/aclocal with its README"
  exit 1
fi
cat > "$P/share/aclocal/dirlist" << 'EOF'
# Directories of other depots whose m4 files aclocal reads as well, one in
# each line. A directory that does not exist is passed over.
/opt/pkgconf/share/aclocal
/opt/libtool/share/aclocal
EOF
chmod 644 "$P/share/aclocal/dirlist"
cat > "$P/share/doc/automake/README.hpux" << 'EOF'
GNU Automake 1.20 for HP-UX B.11.11 (PA-RISC)
=============================================

Built from https://ftp.gnu.org/gnu/automake/automake-1.20.tar.xz
(sha256 f6f34dad4cbe395715762b0710f7c511e39bd5cf777e6b95818ccbecf7714248),
unchanged but for the manual pages and the file dirlist (both below).
Installed under /opt/automake. Perl scripts and data; nothing is compiled.

  /opt/automake/bin/automake        writes Makefile.in from Makefile.am
  /opt/automake/bin/aclocal         writes aclocal.m4 from configure.ac
  /opt/automake/bin/automake-1.20   symbolic links to the two
  /opt/automake/bin/aclocal-1.20

/usr/local/bin has links for automake and aclocal; HP-UX has no program of
either name. The versioned names are in /opt/automake/bin only. Every
Makefile.in that automake writes starts "aclocal-1.20" and "automake-1.20"
by those names when configure.ac, a Makefile.am or an m4 file is newer
than what was made from it: have /opt/automake/bin on PATH when you work
on such a package, or make stops there with the message of the "missing"
script that the program is missing on your system.

Other depots are needed, and are not in this one
------------------------------------------------

  perl      /opt/perl/bin/perl   both programs are perl scripts and start
                                 with "#!/opt/perl/bin/perl"
  autoconf  /opt/autoconf        automake starts /opt/autoconf/bin/autoconf
                                 and aclocal starts
                                 /opt/autoconf/bin/autom4te at every run,
                                 by these paths, whatever PATH holds
  gm4       /opt/gm4/bin/m4      GNU m4, which Autoconf starts

Without the autoconf depot both programs stop at their first step: the
shell cannot start the path, and the program says that its command failed.
The environment variables AUTOCONF and AUTOM4TE go before the two paths;
leave them unset, or point them at another Autoconf (2.65 or later).

autoreconf (of the autoconf depot) starts aclocal and automake by their
bare names: it needs /usr/local/bin or /opt/automake/bin on PATH, or the
variables ACLOCAL and AUTOMAKE.

A package that was made with these programs needs none of them to be
built: its configure script and its Makefile.in files are complete, and
the scripts they use (install-sh, missing, compile, test-driver and
others) are copied into the package by "automake --add-missing --copy".
Without --copy they are symbolic links into /opt/automake.

Where the programs look
-----------------------

  what                    compiled-in place                    goes before it
  perl modules            /opt/automake/share/automake-1.20    PERL5LIB
  am fragments, scripts   /opt/automake/share/automake-1.20    AUTOMAKE_LIBDIR, --libdir=DIR
  macros of Automake      /opt/automake/share/aclocal-1.20     ACLOCAL_AUTOMAKE_DIR,
                                                               --automake-acdir=DIR
  macros of others        /opt/automake/share/aclocal          --system-acdir=DIR

"automake --print-libdir" and "aclocal --print-ac-dir" print the second and
the fourth. aclocal looks for macros in this order: the directories of its
-I options, /opt/automake/share/aclocal-1.20, the directories of
ACLOCAL_PATH (a list with colons), /opt/automake/share/aclocal, and the
directories named in /opt/automake/share/aclocal/dirlist.

dirlist is not in the release. It names the macro directories of two other
depots:

  /opt/pkgconf/share/aclocal    pkg.m4 (PKG_CHECK_MODULES and the others)
  /opt/libtool/share/aclocal    for a libtool depot; none exists yet

A directory in dirlist that does not exist is passed over without a
message, so the file is right with and without those depots. The file
belongs to the depot: swremove takes it away, and a newer depot replaces
it. Macros of your own are better named with -I or ACLOCAL_PATH.

Where the programs write
------------------------

aclocal writes aclocal.m4, automake writes Makefile.in beside each
Makefile.am, and "automake --add-missing" adds the scripts named above;
all in the directory they are run in. The Autoconf they start keeps a
directory autom4te.cache there and reads $HOME/.autom4te.cfg.

Targets of a generated Makefile that delete directory trees
-----------------------------------------------------------

A Makefile made from a Makefile.in of automake removes whole directories,
with what is in them, in these targets:

  dist, distcheck      the directory <package>-<version> in the build
                       directory, before and after the archive is made;
                       distcheck also the tree it has installed into
  maintainer-clean     autom4te.cache in the source directory
  clean                .libs and _libs, in a package that uses Libtool
  mostlyclean, clean,  in a package with a Texinfo manual: the directories
  maintainer-clean     that makeinfo --html, texi2dvi and texi2pdf made;
                       the rules that make an info or html manual remove
                       a backup directory and the html directory they
                       replace, and uninstall the installed html directory

The build of this depot ran all, check and install (with DESTDIR) of a
generated Makefile and none of the targets above; neither did it run
distclean or uninstall.

Manual
------

man automake, man aclocal: the release has no manual pages and writes them
while it is built, from what "automake --help" and "aclocal --help" print
(with the help2man script that is in the release). The italic corrections
of groff are taken out for HP's nroff. The release also installs the same
two pages as automake-1.20(1) and aclocal-1.20(1); this depot does not.

The full manual is /opt/automake/share/info/automake.info with its parts
automake.info-1 to -3, and automake-history.info beside it, as the release
has them. They are plain text with the marks of an info reader in it;
"more" shows them. On the web: https://www.gnu.org/software/automake/manual/

/opt/automake/share/doc/automake/amhello-1.0.tar.gz is the example package
of the manual.

Not tested here
---------------

The package's own test suite is not part of the build of this depot. The
build ran the staged aclocal and automake on a package of its own (a
program from two C files, one test, one data file, one macro from a
directory named with -I), then the generated configure script with
/opt/gcc95/bin/gcc, then make, make check and make install with DESTDIR.
Libtool, yacc, lex, Texinfo, Java, Python and the other languages automake
knows were not tried, and autoreconf was not run.

Licence: GPL version 3 or later, see COPYING in this directory. The scripts
that are copied into other packages (missing, compile, install-sh,
test-driver and the others) carry an exception or a licence of their own
in their first lines, and the m4 macros a notice that they may be copied
without limit.
EOF
chmod 644 "$P/share/doc/automake/README.hpux"
has "$P/share/doc/automake/README.hpux" "needed, and are not in this one" "README.hpux"
has "$P/share/doc/automake/README.hpux" 'reads $HOME/.autom4te.cfg' "README.hpux, the line with HOME"

# The staged tree: these files and no others.
cat > "$T/expected.raw" << 'EOF'
bin/aclocal
bin/automake
share/aclocal-1.20/amversion.m4
share/aclocal-1.20/ar-lib.m4
share/aclocal-1.20/as.m4
share/aclocal-1.20/auxdir.m4
share/aclocal-1.20/cond-if.m4
share/aclocal-1.20/cond.m4
share/aclocal-1.20/depend.m4
share/aclocal-1.20/depout.m4
share/aclocal-1.20/dmalloc.m4
share/aclocal-1.20/extra-recurs.m4
share/aclocal-1.20/gcj.m4
share/aclocal-1.20/init.m4
share/aclocal-1.20/install-sh.m4
share/aclocal-1.20/internal/ac-config-macro-dirs.m4
share/aclocal-1.20/jobserver.m4
share/aclocal-1.20/lead-dot.m4
share/aclocal-1.20/lex.m4
share/aclocal-1.20/lispdir.m4
share/aclocal-1.20/maintainer.m4
share/aclocal-1.20/make.m4
share/aclocal-1.20/missing.m4
share/aclocal-1.20/mkdirp.m4
share/aclocal-1.20/obsolete.m4
share/aclocal-1.20/optional.m4
share/aclocal-1.20/options.m4
share/aclocal-1.20/prog-cc-c-o.m4
share/aclocal-1.20/python.m4
share/aclocal-1.20/rmf.m4
share/aclocal-1.20/runlog.m4
share/aclocal-1.20/sanity.m4
share/aclocal-1.20/silent.m4
share/aclocal-1.20/strip.m4
share/aclocal-1.20/substnot.m4
share/aclocal-1.20/tar.m4
share/aclocal-1.20/upc.m4
share/aclocal-1.20/vala.m4
share/aclocal-1.20/xargsn.m4
share/aclocal/README
share/aclocal/dirlist
share/automake-1.20/Automake/ChannelDefs.pm
share/automake-1.20/Automake/Channels.pm
share/automake-1.20/Automake/Condition.pm
share/automake-1.20/Automake/Config.pm
share/automake-1.20/Automake/Configure_ac.pm
share/automake-1.20/Automake/DisjConditions.pm
share/automake-1.20/Automake/FileUtils.pm
share/automake-1.20/Automake/General.pm
share/automake-1.20/Automake/Getopt.pm
share/automake-1.20/Automake/Item.pm
share/automake-1.20/Automake/ItemDef.pm
share/automake-1.20/Automake/Language.pm
share/automake-1.20/Automake/Location.pm
share/automake-1.20/Automake/Options.pm
share/automake-1.20/Automake/Rule.pm
share/automake-1.20/Automake/RuleDef.pm
share/automake-1.20/Automake/VarDef.pm
share/automake-1.20/Automake/Variable.pm
share/automake-1.20/Automake/Version.pm
share/automake-1.20/Automake/Wrap.pm
share/automake-1.20/Automake/XFile.pm
share/automake-1.20/COPYING
share/automake-1.20/INSTALL
share/automake-1.20/am/check.am
share/automake-1.20/am/check2.am
share/automake-1.20/am/clean-hdr.am
share/automake-1.20/am/clean.am
share/automake-1.20/am/compile.am
share/automake-1.20/am/configure.am
share/automake-1.20/am/data.am
share/automake-1.20/am/dejagnu.am
share/automake-1.20/am/depend.am
share/automake-1.20/am/depend2.am
share/automake-1.20/am/distdir.am
share/automake-1.20/am/footer.am
share/automake-1.20/am/header-vars.am
share/automake-1.20/am/header.am
share/automake-1.20/am/inst-vars.am
share/automake-1.20/am/install.am
share/automake-1.20/am/java.am
share/automake-1.20/am/lang-compile.am
share/automake-1.20/am/lex.am
share/automake-1.20/am/library.am
share/automake-1.20/am/libs.am
share/automake-1.20/am/libtool.am
share/automake-1.20/am/lisp.am
share/automake-1.20/am/ltlib.am
share/automake-1.20/am/ltlibrary.am
share/automake-1.20/am/mans-vars.am
share/automake-1.20/am/mans.am
share/automake-1.20/am/program.am
share/automake-1.20/am/progs.am
share/automake-1.20/am/python.am
share/automake-1.20/am/remake-hdr.am
share/automake-1.20/am/scripts.am
share/automake-1.20/am/subdirs.am
share/automake-1.20/am/tags.am
share/automake-1.20/am/texi-vers.am
share/automake-1.20/am/texibuild.am
share/automake-1.20/am/texinfos.am
share/automake-1.20/am/vala.am
share/automake-1.20/am/yacc.am
share/automake-1.20/ar-lib
share/automake-1.20/compile
share/automake-1.20/config.guess
share/automake-1.20/config.sub
share/automake-1.20/depcomp
share/automake-1.20/install-sh
share/automake-1.20/mdate-sh
share/automake-1.20/missing
share/automake-1.20/mkinstalldirs
share/automake-1.20/py-compile
share/automake-1.20/tap-driver.sh
share/automake-1.20/test-driver
share/automake-1.20/texinfo.tex
share/automake-1.20/ylwrap
share/doc/automake/AUTHORS
share/doc/automake/COPYING
share/doc/automake/NEWS
share/doc/automake/README
share/doc/automake/README.hpux
share/doc/automake/THANKS
share/doc/automake/amhello-1.0.tar.gz
share/info/automake-history.info
share/info/automake.info
share/info/automake.info-1
share/info/automake.info-2
share/info/automake.info-3
share/man/man1/aclocal.1
share/man/man1/automake.1
EOF
LC_ALL=C sort "$T/expected.raw" > "$T/expected.txt"
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > "$T/staged.txt"
if ! cmp "$T/expected.txt" "$T/staged.txt"; then
  echo "FAIL: the files of the staged tree are not the 131 expected ones (< expected, > staged):"
  diff "$T/expected.txt" "$T/staged.txt" || true
  exit 1
fi
eq "$(wc -l < "$T/staged.txt" | tr -d ' ')" "131" "files in the staged tree"
# Besides files and directories: the two links, and where they point.
find "$STAGE" ! -type f ! -type d -print | LC_ALL=C sort > "$T/links.txt"
echo "$P/bin/aclocal-$VER" > "$T/links.want"
echo "$P/bin/automake-$VER" >> "$T/links.want"
if ! cmp "$T/links.want" "$T/links.txt"; then
  echo "FAIL: the staged tree has other things than files, directories and the two links (< expected, > staged):"
  diff "$T/links.want" "$T/links.txt" || true
  exit 1
fi
for n in $NAMES; do
  if [ ! -h "$P/bin/$n-$VER" ]; then
    echo "FAIL: $P/bin/$n-$VER is not a symbolic link"
    exit 1
  fi
  eq "$(ls -ld "$P/bin/$n-$VER" | sed 's/^.* -> //')" "$n" "where the link bin/$n-$VER points"
done
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
for n in $NAMES; do
  if [ ! -x "$P/bin/$n" ]; then
    echo "FAIL: $P/bin/$n is not executable"
    exit 1
  fi
done
# "automake --add-missing --copy" copies these with their mode.
AUX="ar-lib compile config.guess config.sub depcomp install-sh mdate-sh missing mkinstalldirs py-compile tap-driver.sh test-driver ylwrap"
for f in $AUX; do
  if [ ! -x "$P/share/automake-$VER/$f" ]; then
    echo "FAIL: $P/share/automake-$VER/$f is not executable"
    exit 1
  fi
done
ls -l "$P/bin"

# The paths written into the staged files, each looked for.
#
# perl: the first line of both programs, and no "#!" line with another perl
# anywhere in the tree.
for n in $NAMES; do
  eq "$(head -n 1 "$P/bin/$n")" "#!$PERL" "first line of bin/$n"
done
"$PERL" -e 'my ($p, $perl) = @ARGV; my $bad = 0; while (my $f = <STDIN>) { chomp $f; open my $h, "<", "$p/$f" or die "$p/$f: $!\n"; my $l = <$h>; next if !defined $l || $l !~ /^#!/; print "$f: $l"; next if $l !~ /perl/; $bad++ if $l ne "#!$perl\n"; } exit($bad ? 1 : 0)' "$P" "$PERL" < "$T/staged.txt" > "$T/shebang.txt" || { cat "$T/shebang.txt"; echo "FAIL: a #! line of the staged tree names another perl than $PERL"; exit 1; }
cat "$T/shebang.txt"
eq "$(wc -l < "$T/shebang.txt" | tr -d ' ')" "15" "files of the staged tree that begin with #! (the two programs and the thirteen scripts of share/automake-$VER)"
# Autoconf: the one line in each program.
has "$P/bin/automake" "my \$traces = (\$ENV{AUTOCONF} || '$ACI/bin/autoconf') . \" \";" "automake starts autoconf by its full path"
has "$P/bin/aclocal" "my \$traces = (\$ENV{AUTOM4TE} || '$ACI/bin/autom4te');" "aclocal starts autom4te by its full path"
# The prefix: so many lines in each file, and each of them a form that the
# test below puts a variable or an option in front of.
pfx() {
  eq "$(count "$P/$1" "$PREFIX")" "$2" "lines of $1 that name $PREFIX"
}
pfx bin/automake 1
pfx bin/aclocal 3
pfx "share/automake-$VER/Automake/Config.pm" 1
for n in $NAMES; do
  has "$P/bin/$n" "unshift (@INC, '$PREFIX/share/automake-$VER')" "the module directory of $n"
done
has "$P/bin/aclocal" "my @automake_includes = ('$PREFIX/share/aclocal-' . \$APIVERSION);" "the macro directory of the release, in aclocal"
has "$P/bin/aclocal" "my @system_includes = ('$PREFIX/share/aclocal');" "the directory of third-party macros, in aclocal"
has "$P/share/automake-$VER/Automake/Config.pm" "our \$libdir = \$ENV{\"AUTOMAKE_LIBDIR\"} || '$PREFIX/share/automake-$VER';" "the library directory, in Config.pm"
has "$P/share/automake-$VER/Automake/Config.pm" "our \$VERSION = '$VER';" "the version, in Config.pm"
has "$P/share/automake-$VER/Automake/Config.pm" "our \$APIVERSION = '$VER';" "the API version, in Config.pm"
has "$P/share/aclocal-$VER/amversion.m4" "[am__api_version='$VER'" "the API version, in amversion.m4"
# Nothing configure and make should have filled in is left, and the build
# directory is in none of the three.
for f in bin/automake bin/aclocal "share/automake-$VER/Automake/Config.pm"; do
  for w in datadir PERL SHELL PACKAGE APIVERSION VERSION RELEASE_YEAR am_AUTOCONF \
      am_AUTOM4TE PACKAGE_BUGREPORT PACKAGE_URL configure_input; do
    eq "$(count "$P/$f" "@$w@")" "0" "lines of $f with a @$w@ that configure and make left"
  done
  eq "$(count "$P/$f" "$SRC")" "0" "lines of $f that name $SRC"
  eq "$(count "$P/$f" "/build/")" "0" "lines of $f that name a path under /build"
done
# No other file of the two data directories names the prefix.
for f in $(grep -E '^share/(automake|aclocal)-' "$T/staged.txt"); do
  [ "$f" != "share/automake-$VER/Automake/Config.pm" ] || continue
  eq "$(count "$P/$f" "$PREFIX/")" "0" "lines of $f that name $PREFIX"
done
has "$P/share/aclocal/dirlist" "/opt/pkgconf/share/aclocal" "dirlist"
has "$P/share/aclocal/dirlist" "/opt/libtool/share/aclocal" "dirlist"

# --- smoke test begins
# ---------------------------------------------------------------------------
# The smoke test. Nothing in it leaves the box: no name is looked up and no
# connection is opened by automake, aclocal, Autoconf, the generated
# configure script (its checks are compiles) or the generated Makefile.
# Every program is started through run.pl: a time limit, a process group of
# its own that is stopped when the time is up, HOME and TMPDIR in $T/home,
# and no variable from outside. Nothing is installed anywhere: the
# generated Makefile installs into a directory under $T, with a prefix
# that is under $T as well.
echo "== smoke test: $(date)"

# 0. The helper: three variables this shell exports do not reach a program
#    started through run.pl, and the ones the test sets do.
AMTEST_LEAK=from-the-build-shell
ACLOCAL_PATH=/build/tmp/no-such-directory-of-the-build-shell
WARNINGS=all
export AMTEST_LEAK ACLOCAL_PATH WARNINGS
am 60 "$T" "$T/env.out" /usr/bin/env
unset AMTEST_LEAK ACLOCAL_PATH WARNINGS || true
ok "env under run.pl" "$T/env.out"
eq "$(lines "$T/env.out" '^(AMTEST_LEAK|ACLOCAL_PATH|WARNINGS|MAKEFLAGS|CONFIG_SITE|CC|ENV)=')" "0" "variables of the build shell that reached a program under run.pl"
eq "$(lines "$T/env.out" "^HOME=$T/home\$")" "1" "HOME under run.pl"
eq "$(lines "$T/env.out" "^TMPDIR=$T/home\$")" "1" "TMPDIR under run.pl"
eq "$(lines "$T/env.out" '^LC_ALL=C$')" "1" "LC_ALL under run.pl"
eq "$(lines "$T/env.out" "^AUTOMAKE_LIBDIR=$P/share/automake-$VER\$")" "1" "AUTOMAKE_LIBDIR under run.pl"
eq "$(lines "$T/env.out" "^AUTOCONF=$AC/bin/autoconf\$")" "1" "AUTOCONF under run.pl"

# 1. Both programs name the release, under both of their names (the
#    versioned ones are the links, and the kernel starts the perl of the
#    first line).
for n in $NAMES; do
  am 300 "$T" "$T/version-$n.out" "$P/bin/$n" --version
  ok "$n --version" "$T/version-$n.out"
  eq "$(head -n 1 "$T/version-$n.out")" "$n (GNU automake) $VER" "first line of $n --version"
  am 300 "$T" "$T/version-$n-link.out" "$P/bin/$n-$VER" --version
  ok "$n-$VER --version" "$T/version-$n-link.out"
  eq "$(head -n 1 "$T/version-$n-link.out")" "$n (GNU automake) $VER" "first line of $n-$VER --version"
done
sed -n 2p "$T/version-automake.out"

# 2. The directories, as the staged run sees them and as they are compiled
#    in. Only PERL5LIB is needed for the second and third run.
am 300 "$T" "$T/libdir-staged.out" "$P/bin/automake" --print-libdir
ok "automake --print-libdir" "$T/libdir-staged.out"
eq "$(cat "$T/libdir-staged.out")" "$P/share/automake-$VER" "automake --print-libdir with AUTOMAKE_LIBDIR"
rn 300 "$T" "$T/libdir-compiled.out" "PERL5LIB=$P/share/automake-$VER" "$P/bin/automake" --print-libdir
ok "automake --print-libdir without AUTOMAKE_LIBDIR" "$T/libdir-compiled.out"
eq "$(cat "$T/libdir-compiled.out")" "$PREFIX/share/automake-$VER" "automake --print-libdir, the compiled-in directory"
rn 300 "$T" "$T/acdir-compiled.out" "PERL5LIB=$P/share/automake-$VER" "$P/bin/aclocal" --print-ac-dir
ok "aclocal --print-ac-dir" "$T/acdir-compiled.out"
eq "$(cat "$T/acdir-compiled.out")" "$PREFIX/share/aclocal" "aclocal --print-ac-dir, the compiled-in directory"
am 300 "$T" "$T/acdir-staged.out" "$P/bin/aclocal" "--system-acdir=$P/share/aclocal" --print-ac-dir
ok "aclocal --system-acdir --print-ac-dir" "$T/acdir-staged.out"
eq "$(cat "$T/acdir-staged.out")" "$P/share/aclocal" "aclocal --print-ac-dir with --system-acdir"

# 3. Two errors with a fixed text (lib/Automake/Configure_ac.pm): neither
#    program finds a configure.ac in an empty directory. No Autoconf is
#    started on this way.
D3=error-case-directory
mkdir "$T/$D3"
for n in $NAMES; do
  am 300 "$T/$D3" "$T/error-$n.out" "$P/bin/$n"
  cat "$T/error-$n.out"
  eq "$RC" "1" "exit status of $n in a directory without configure.ac"
  eq "$(cat "$T/error-$n.out")" "$n: error: 'configure.ac' is required" "what $n says in a directory without configure.ac"
done
eq "$(ls -a "$T/$D3" | wc -l | tr -d ' ')" "2" "entries in $T/$D3 after the two errors (. and ..)"

# 4. A package of the recipe's own: a program from two C files, one test,
#    one data file to install, and one macro that is in a second directory.
D4=amtest-project-directory
mkdir "$T/$D4" "$T/$D4/m4"
cat > "$T/$D4/configure.ac" << 'EOF'
AC_INIT([amtest], [1.0])
AM_INIT_AUTOMAKE([foreign no-dependencies])
AC_PROG_CC
AMTEST_GREETING([found by the staged aclocal])
AC_CONFIG_FILES([Makefile])
AC_OUTPUT
EOF
cat > "$T/$D4/m4/amtest-greeting.m4" << 'EOF'
# serial 1
# AMTEST_GREETING(TEXT): say TEXT while configure runs, and tell the
# compiler that this macro was there.
AC_DEFUN([AMTEST_GREETING],
[AC_MSG_NOTICE([amtest macro of the second directory: $1])
AC_DEFINE([AMTEST_FROM_MACRO], [1], [Set by the macro of the second directory.])])
EOF
cat > "$T/$D4/Makefile.am" << 'EOF'
bin_PROGRAMS = amtest-hello
amtest_hello_SOURCES = hello-main.c hello-greeting.c
TESTS = check-hello-greeting.test
dist_pkgdata_DATA = greeting-data.txt
EOF
cat > "$T/$D4/hello-main.c" << 'EOF'
#include <stdio.h>

extern const char *amtest_greeting(void);

int main(void)
{
    printf("%s %s: %s\n", PACKAGE, VERSION, amtest_greeting());
    return 0;
}
EOF
cat > "$T/$D4/hello-greeting.c" << 'EOF'
#ifndef AMTEST_FROM_MACRO
#error "AMTEST_FROM_MACRO is not defined: the macro of the second directory did not reach the compiler"
#endif

const char *amtest_greeting(void)
{
    return "built with the staged automake";
}
EOF
cat > "$T/$D4/check-hello-greeting.test" << 'EOF'
#!/usr/bin/sh
# The test of "make check" in the smoke test of recipes/automake.
out=$(./amtest-hello) || exit 1
if [ "$out" != "amtest 1.0: built with the staged automake" ]; then
  echo "amtest-hello printed [$out]"
  exit 1
fi
echo "check-hello-greeting: amtest-hello printed its line"
exit 0
EOF
cat > "$T/$D4/check-that-fails.test" << 'EOF'
#!/usr/bin/sh
# Not in TESTS: run once by name, to see that the harness reports a failure.
echo "check-that-fails: this test fails on purpose"
exit 1
EOF
chmod 755 "$T/$D4/check-hello-greeting.test" "$T/$D4/check-that-fails.test"
echo "one line of data for the install rule" > "$T/$D4/greeting-data.txt"

# 4a. aclocal, with the macro directory of the package named with -I and
#     the staged directory of third-party macros, whose dirlist is the one
#     the depot ships. --verbose prints which file each macro was found in
#     and the autom4te command; every line of it begins with "aclocal: ",
#     so a line that does not is a message of perl, autom4te or m4.
echo "== test 4, aclocal: $(date)"
am 1800 "$T/$D4" "$T/aclocal.out" "$P/bin/aclocal" --verbose "--system-acdir=$P/share/aclocal" -I m4
ok "aclocal --verbose -I m4" "$T/aclocal.out"
onlypfx "$T/aclocal.out" "aclocal: " "aclocal --verbose"
has "$T/aclocal.out" "aclocal: found macro AM_INIT_AUTOMAKE in $P/share/aclocal-$VER/init.m4: " "aclocal read the staged init.m4"
has "$T/aclocal.out" "aclocal: found macro AMTEST_GREETING in m4/amtest-greeting.m4: " "aclocal read the directory named with -I"
has "$T/aclocal.out" "aclocal: running WARNINGS=none $AC/bin/autom4te --language Autoconf-without-aclocal-m4 $P/share/aclocal-$VER/internal/ac-config-macro-dirs.m4 " "the autom4te command of aclocal"
has "$T/aclocal.out" "aclocal: writing aclocal.m4" "aclocal wrote aclocal.m4"
eq "$(stray "$T/aclocal.out")" "0" "places where aclocal --verbose names a file under $PREFIX"
eq "$(lines "$T/aclocal.out" 'warning: |error: ')" "0" "warnings and errors of aclocal"
# The shipped dirlist: a directory that exists is read, one that does not
# is passed over (the run above ended with status 0 and no message).
if [ -f /opt/pkgconf/share/aclocal/pkg.m4 ]; then
  has "$T/aclocal.out" "aclocal: found macro PKG_PROG_PKG_CONFIG in /opt/pkgconf/share/aclocal/pkg.m4: " "aclocal read /opt/pkgconf/share/aclocal through the shipped dirlist"
  echo "dirlist: the staged aclocal read /opt/pkgconf/share/aclocal/pkg.m4 through the shipped dirlist"
else
  echo "dirlist: no /opt/pkgconf/share/aclocal/pkg.m4 on this host; the shipped dirlist was read with that directory missing"
fi
if [ ! -d /opt/libtool/share/aclocal ]; then
  echo "dirlist: /opt/libtool/share/aclocal does not exist, and aclocal ended with status 0 and no message about it"
fi
hasnot "$T/aclocal.out" "couldn't open directory" "aclocal complained about a directory"
has "$T/$D4/aclocal.m4" "# generated automatically by aclocal $VER -*- Autoconf -*-" "first line of aclocal.m4"
has "$T/$D4/aclocal.m4" "m4_include([m4/amtest-greeting.m4])" "aclocal.m4 includes the macro file of the second directory"
has "$T/$D4/aclocal.m4" "AC_DEFUN([AM_INIT_AUTOMAKE]," "aclocal.m4 holds the macros of the release"
has "$T/$D4/aclocal.m4" "[am__api_version='$VER'" "aclocal.m4 holds the API version"

# 4b. The Autoconf of this build writes configure. What it prints is
#     shown and not compared: its warnings are Autoconf's business.
echo "== test 4, autoconf: $(date)"
ac 1800 "$T/$D4" "$T/autoconf.out" "$AC/bin/autoconf"
ok "autoconf" "$T/autoconf.out"
show "$T/autoconf.out"
if [ ! -x "$T/$D4/configure" ]; then
  echo "SMOKE FAIL: autoconf wrote no executable configure"
  ls -la "$T/$D4"
  exit 1
fi
has "$T/$D4/configure" "amtest macro of the second directory: found by the staged aclocal" "the generated configure holds the macro of the second directory"
has "$T/$D4/configure" "am__api_version='$VER'" "the generated configure holds the API version"
has "$T/$D4/configure" 'aclocal-${am__api_version}' "the generated configure names aclocal by its versioned name"
has "$T/$D4/configure" 'automake-${am__api_version}' "the generated configure names automake by its versioned name"

# 4c. automake --add-missing --copy. --verbose prints the autoconf command
#     and the files it reads. The four scripts this package needs are
#     copied, not linked.
echo "== test 4, automake: $(date)"
am 1800 "$T/$D4" "$T/automake.out" "$P/bin/automake" --verbose --add-missing --copy
ok "automake --verbose --add-missing --copy" "$T/automake.out"
show "$T/automake.out" | grep -E "installing|running" || true
# (No "automake: " in front of the two texts: a perl with threads writes
# "automake: thread 0: " there, lib/Automake/ChannelDefs.pm. This perl has
# none, the probe printed it.)
has "$T/automake.out" "running WARNINGS=none $AC/bin/autoconf --trace=" "the autoconf command of automake"
has "$T/automake.out" "reading $P/share/automake-$VER/am/header-vars.am" "automake read the staged am fragments"
eq "$(stray "$T/automake.out")" "0" "places where automake --verbose names a file under $PREFIX"
eq "$(lines "$T/automake.out" 'warning: |error: ')" "0" "warnings and errors of automake"
eq "$(lines "$T/automake.out" "installing '")" "4" "files automake --add-missing says it installed"
for f in compile install-sh missing test-driver; do
  has "$T/automake.out" "installing './$f'" "automake --add-missing"
  if [ ! -f "$T/$D4/$f" ] || [ -h "$T/$D4/$f" ]; then
    echo "SMOKE FAIL: automake --add-missing --copy left no regular file $f (a link is not a copy)"
    ls -la "$T/$D4"
    exit 1
  fi
  if [ ! -x "$T/$D4/$f" ]; then
    echo "SMOKE FAIL: the copied $f is not executable"
    exit 1
  fi
  if ! cmp "$T/$D4/$f" "$P/share/automake-$VER/$f"; then
    echo "SMOKE FAIL: the copied $f is not the $f of the staged tree"
    exit 1
  fi
done
for f in depcomp config.guess config.sub ar-lib INSTALL COPYING; do
  if [ -f "$T/$D4/$f" ] || [ -h "$T/$D4/$f" ]; then
    echo "SMOKE FAIL: automake --add-missing made a $f that this package does not need"
    exit 1
  fi
done
has "$T/$D4/Makefile.in" "# Makefile.in generated by automake $VER from Makefile.am." "first line of Makefile.in"
has "$T/$D4/Makefile.in" 'bin_PROGRAMS = amtest-hello$(EXEEXT)' "Makefile.in, the program"
has "$T/$D4/Makefile.in" 'TESTS = check-hello-greeting.test' "Makefile.in, the test"
has "$T/$D4/Makefile.in" 'ACLOCAL = @ACLOCAL@' "Makefile.in, the aclocal of the rebuild rules"

# 4d. The generated configure script, with GCC 9.5. The prefix is a
#     directory under $T that is never made: the install below goes
#     through DESTDIR.
echo "== test 4, configure: $(date)"
rn 1800 "$T/$D4" "$T/configure.out" ./configure "--prefix=$T/inst" "CC=$CC" CFLAGS=-O2 "MAKE=$MAKE"
ok "the generated configure" "$T/configure.out"
grep -E 'amtest macro|build environment is sane|filesystem timestamp|a BSD-compatible install|whether make|checking for gcc|creating Makefile' "$T/configure.out" || true
has "$T/configure.out" "configure: amtest macro of the second directory: found by the staged aclocal" "the macro of the second directory ran in configure"
has "$T/configure.out" "checking whether build environment is sane... yes" "the sanity check of AM_INIT_AUTOMAKE"
has "$T/configure.out" "config.status: creating Makefile" "config.status wrote the Makefile"
hasnot "$T/configure.out" "loading site script" "the generated configure read a site file"
eq "$(lines "$T/$D4/Makefile" "^ACLOCAL = .*missing.* aclocal-$VER\$")" "1" "the Makefile line that starts aclocal by its versioned name"
eq "$(lines "$T/$D4/Makefile" "^AUTOMAKE = .*missing.* automake-$VER\$")" "1" "the Makefile line that starts automake by its versioned name"
eq "$(lines "$T/$D4/Makefile" "^CC = .*$CC\$")" "1" "the compiler in the Makefile"

# 4e. make, and the program.
echo "== test 4, make: $(date)"
rn 900 "$T/$D4" "$T/make.out" "$MAKE"
ok "make" "$T/make.out"
show "$T/make.out"
has "$T/make.out" "hello-main.c" "make compiled hello-main.c"
has "$T/make.out" "hello-greeting.c" "make compiled hello-greeting.c"
has "$T/make.out" "-DAMTEST_FROM_MACRO=1" "the definition of the macro reached the compiler"
hasnot "$T/make.out" "missing" "make started the missing script (a rebuild rule ran)"
if [ ! -x "$T/$D4/amtest-hello" ]; then
  echo "SMOKE FAIL: make left no program amtest-hello"
  ls -la "$T/$D4"
  exit 1
fi
rn 60 "$T/$D4" "$T/hello.out" ./amtest-hello
ok "amtest-hello" "$T/hello.out"
eq "$(cat "$T/hello.out")" "amtest 1.0: built with the staged automake" "what amtest-hello prints"

# 4f. make check: one test, which passes. The summary lines are the ones
#     lib/am/check.am writes; the number of blanks in front of a count is
#     not compared.
echo "== test 4, make check: $(date)"
rn 900 "$T/$D4" "$T/check.out" "$MAKE" check
ok "make check" "$T/check.out"
cat "$T/check.out"
has "$T/check.out" "PASS: check-hello-greeting.test" "make check, the line of the test"
has "$T/check.out" "Testsuite summary for amtest 1.0" "make check, the summary"
eq "$(lines "$T/check.out" '^# TOTAL: *1$')" "1" "make check, the line # TOTAL: 1"
eq "$(lines "$T/check.out" '^# PASS: *1$')" "1" "make check, the line # PASS: 1"
eq "$(lines "$T/check.out" '^# FAIL: *0$')" "1" "make check, the line # FAIL: 0"
eq "$(lines "$T/check.out" '^# ERROR: *0$')" "1" "make check, the line # ERROR: 0"
for f in check-hello-greeting.log check-hello-greeting.trs test-suite.log; do
  if [ ! -f "$T/$D4/$f" ]; then
    echo "SMOKE FAIL: make check left no $f"
    ls -la "$T/$D4"
    exit 1
  fi
done
has "$T/$D4/check-hello-greeting.log" "check-hello-greeting: amtest-hello printed its line" "the log of the test"
has "$T/$D4/check-hello-greeting.log" "PASS check-hello-greeting.test (exit status: 0)" "the log of the test, its last line"
has "$T/$D4/check-hello-greeting.trs" ":test-result: PASS" "the .trs file of the test"
eq "$(lines "$T/$D4/test-suite.log" '^# TOTAL: *1$')" "1" "test-suite.log, the line # TOTAL: 1"

# 4g. The harness does not pass everything: a test that ends with status 1
#     is a FAIL, and make check ends with an error. The failing test is
#     not in TESTS of Makefile.am and is named on the command line; that
#     works for a name that ends in .test, the one suffix the generated
#     Makefile has a rule for (a rehearsal with two tests that ended in
#     .sh stopped here: make had no rule for the log of the second).
rn 900 "$T/$D4" "$T/checkfail.out" "$MAKE" check TESTS=check-that-fails.test
cat "$T/checkfail.out"
if [ "$RC" = 0 ]; then
  echo "SMOKE FAIL: make check ended with status 0 for a test that fails"
  exit 1
fi
echo "make check with a failing test: exit status $RC"
has "$T/checkfail.out" "FAIL: check-that-fails.test" "make check with a failing test, the line of the test"
eq "$(lines "$T/checkfail.out" '^# FAIL: *1$')" "1" "make check with a failing test, the line # FAIL: 1"
eq "$(lines "$T/checkfail.out" '^# PASS: *0$')" "1" "make check with a failing test, the line # PASS: 0"
has "$T/$D4/check-that-fails.log" "check-that-fails: this test fails on purpose" "the log of the failing test"
has "$T/$D4/check-that-fails.trs" ":test-result: FAIL" "the .trs file of the failing test"

# 4h. make install with DESTDIR: the program and the data file under
#     $T/dest, nothing at the prefix itself.
echo "== test 4, make install DESTDIR: $(date)"
rn 900 "$T/$D4" "$T/install.out" "$MAKE" install "DESTDIR=$T/dest"
ok "make install DESTDIR=$T/dest" "$T/install.out"
show "$T/install.out"
DI="$T/dest$T/inst"
if [ ! -x "$DI/bin/amtest-hello" ]; then
  echo "SMOKE FAIL: make install left no $DI/bin/amtest-hello"
  find "$T/dest" -print
  exit 1
fi
if ! cmp "$T/$D4/amtest-hello" "$DI/bin/amtest-hello"; then
  echo "SMOKE FAIL: the installed amtest-hello is not the one make built"
  exit 1
fi
if ! cmp "$T/$D4/greeting-data.txt" "$DI/share/amtest/greeting-data.txt"; then
  echo "SMOKE FAIL: make install did not install share/amtest/greeting-data.txt"
  find "$T/dest" -print
  exit 1
fi
eq "$(find "$T/dest" -type f -print | wc -l | tr -d ' ')" "2" "files under $T/dest after make install"
if [ -e "$T/inst" ]; then
  echo "SMOKE FAIL: make install DESTDIR=$T/dest wrote to the prefix $T/inst"
  exit 1
fi
ls -la "$T/$D4"

# 5. dirlist, with a directory of third-party macros of the test's own: a
#    macro is found in a directory that dirlist names, and a directory
#    that dirlist names and that does not exist is passed over.
D5=aclocal-dirlist-case
mkdir "$T/$D5" "$T/dirlist-system-acdir" "$T/dirlist-third-party-dir"
cat > "$T/$D5/configure.ac" << 'EOF'
AC_INIT([amtest-dirlist], [1.0])
AMTEST_FROM_DIRLIST
AC_OUTPUT
EOF
cat > "$T/dirlist-third-party-dir/amtest-dirlist.m4" << 'EOF'
# serial 1
AC_DEFUN([AMTEST_FROM_DIRLIST],
[AC_MSG_NOTICE([amtest macro of a directory that dirlist names])])
EOF
cat > "$T/dirlist-system-acdir/dirlist" << EOF
# The dirlist of the smoke test of recipes/automake.
$T/dirlist-no-such-directory
$T/dirlist-third-party-dir
EOF
echo "== test 5, aclocal and dirlist: $(date)"
am 1800 "$T/$D5" "$T/dirlist.out" "$P/bin/aclocal" --verbose "--system-acdir=$T/dirlist-system-acdir"
ok "aclocal with a dirlist of the test" "$T/dirlist.out"
onlypfx "$T/dirlist.out" "aclocal: " "aclocal --verbose with a dirlist of the test"
has "$T/dirlist.out" "aclocal: found macro AMTEST_FROM_DIRLIST in $T/dirlist-third-party-dir/amtest-dirlist.m4: " "aclocal read the directory dirlist names"
hasnot "$T/dirlist.out" "dirlist-no-such-directory" "aclocal said something about the directory of dirlist that does not exist"
eq "$(lines "$T/dirlist.out" 'warning: |error: ')" "0" "warnings and errors of aclocal with a dirlist of the test"
has "$T/$D5/aclocal.m4" "AC_DEFUN([AMTEST_FROM_DIRLIST]," "aclocal.m4 holds the macro of the directory dirlist names"
hasnot "$T/$D5/aclocal.m4" "m4_include" "aclocal.m4 includes a file where it should hold a copy"

# 6. The pages of the staged tree, formatted, and the scan for what HP's
#    nroff prints wrongly without a message.
for n in $NAMES; do
  nameline "$n"
  manfmt "$P/share/man/man1/$n.1" "$T/sman-$n" "$NAMELINE" "$PHRASE"
done
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" || rc=$?
eq "$rc" "0" "exit status of man-scan.pl (1: a page is listed above, 2: it read no page)"

# Cleanup: each file by its name, then the directories.
for f in configure.ac Makefile.am hello-main.c hello-greeting.c \
    check-hello-greeting.test check-that-fails.test greeting-data.txt \
    m4/amtest-greeting.m4 aclocal.m4 configure Makefile.in compile install-sh \
    missing test-driver config.log config.status Makefile hello-main.o \
    hello-greeting.o amtest-hello check-hello-greeting.log \
    check-hello-greeting.trs check-that-fails.log \
    check-that-fails.trs test-suite.log; do
  rm -f "${T:?}/$D4/$f"
done
rmcache "$D4"
rm -f "${T:?}/dest$T/inst/bin/amtest-hello"
rm -f "${T:?}/dest$T/inst/share/amtest/greeting-data.txt"
for f in configure.ac aclocal.m4; do
  rm -f "${T:?}/$D5/$f"
done
rmcache "$D5"
rm -f "${T:?}/dirlist-system-acdir/dirlist"
rm -f "${T:?}/dirlist-third-party-dir/amtest-dirlist.m4"
for f in configure.ac configure; do
  rm -f "${T:?}/$DA/$f"
done
rmcache "$DA"
for n in $NAMES; do
  for f in "man-$n.fix" "man-$n.1" "man-$n.err" "man-$n.txt" "man-$n.body" \
      "sman-$n.err" "sman-$n.txt" "sman-$n.body" "perlc-$n.out" \
      "version-$n.out" "version-$n-link.out" "error-$n.out"; do
    rm -f "${T:?}/$f"
  done
done
for f in probe.out acversion.out acprobe.out shipped-before.sum shipped-after.sum \
    expected.raw expected.txt staged.txt links.txt links.want shebang.txt \
    staged-autom4te.cfg env.out libdir-staged.out libdir-compiled.out \
    acdir-compiled.out acdir-staged.out aclocal.out autoconf.out automake.out \
    configure.out make.out hello.out check.out checkfail.out install.out \
    dirlist.out; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
for d in "$D4/m4" "$D4" "dest$T/inst/bin" "dest$T/inst/share/amtest" \
    "dest$T/inst/share" "dest$T/inst" "dest$T" dest/build/tmp dest/build dest \
    "$D5" dirlist-system-acdir dirlist-third-party-dir "$D3" "$DA" tmp home; do
  rmdir "$T/$d" || { echo "SMOKE FAIL: the build or the smoke test left files behind in $T/$d"; ls -la "$T/$d"; exit 1; }
done
rmdir "$T" || { echo "SMOKE FAIL: the build or the smoke test left files behind in $T"; ls -la "$T"; exit 1; }
# HOME and TMPDIR named directories of the scratch tree until here, and
# that tree is gone. swpackage and swlist write the files of their session
# to $HOME/.sw: with the scratch home still named, the first run (queue
# job 290) built its depot and left $T/home/.sw behind. They get the
# values the recipe was started with.
HOME=$HOME0
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
# --- smoke test ends

# Gates. The depot has no compiled program: depot-deps.sh has to find the
# scripts and print nothing (no library is loaded from anywhere).
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# depot-names.sh is a report here. The scripts and m4 files of this depot
# hold program names that are meant to be found on PATH by the package
# they are copied into (missing: aclocal-1.20, automake-1.20, autoconf,
# autoheader, makeinfo and others); the two names this depot starts itself,
# autoconf and autom4te, are full paths, which the greps above have looked
# for. Status 0 and 1 are both a report; any other status means the tool
# did not look.
rc=0
sh /sd/xfer/tools/depot-names.sh "$P" || rc=$?
echo "depot-names.sh: exit $rc (a report: automake and aclocal start autoconf and autom4te by full path, see above)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-names.sh did not look at the depot"
  exit 1
fi

cp "$R/automake.psf" "$PSF"
for cs in automake.configure automake.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/automake-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
if [ -d "$T" ] || [ -h "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/automake-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/automake-build.status
trap - EXIT
