#!/usr/bin/sh
# Build GNU Autoconf 2.73 for HP-UX B.11.11 (PA-RISC) and package it as the
# depot autoconf-2.73-hppa-11.11.depot, installed under /opt/autoconf.
#
# First run on the build host 2026-12-25 (queue job 262): stopped at once,
# see CC below. Second run (job 265): built, every test of the smoke test
# passing. The places that say "first run" were written before either.
#
# Source: https://ftp.gnu.org/gnu/autoconf/autoconf-2.73.tar.xz
#   sha256 9fd672b1c8425fac2fa67fa0477b990987268b90ff36d5f016dae57be0d6b52e
#   size 1417428, cksum 515318117
#   Checked on the workstation on 2026-12-25 with gpgv against the detached
#   signature autoconf-2.73.tar.xz.sig of the same directory: a good
#   signature of 2026-03-20 by RSA key
#   82F854F3CE73174B8B63174091FCC32B6769AA64 (Zack Weinberg), which is in
#   https://ftp.gnu.org/gnu/gnu-keyring.gpg. Key ring and archive come from
#   one site, so this says the archive is what that key signed, no more.
#
# What is in the depot:
#   bin/                 autoconf autoheader autom4te autoreconf autoscan
#                        autoupdate ifnames. All seven are perl scripts;
#                        nothing in this package is compiled.
#   share/autoconf/      the macro files, the four frozen files (*.m4f) made
#                        here with GNU m4, the perl modules Autom4te/*.pm,
#                        autom4te.cfg, autoscan/autoscan.list and
#                        build-aux/ (config.guess, config.sub, install-sh)
#   share/man/man1/      the seven pages of the release, see "Manual" below
#   share/info/          autoconf.info and standards.info as the release
#                        has them; "make install" copies them and needs no
#                        makeinfo for that (checked below, byte for byte)
#   share/doc/autoconf/  COPYING, COPYINGv3, COPYING.EXCEPTION, AUTHORS,
#                        NEWS, README, THANKS and README.hpux
# Links (autoconf.configure): the seven programs in /usr/local/bin and
# their pages in /usr/local/man/man1. HP-UX has no program of any of the
# seven names.
#
# Two other depots are used at run time and are not in this one:
#   /opt/perl/bin/perl   the "#!" line of all seven programs
#   /opt/gm4/bin/m4      GNU m4, started by autom4te and autoupdate by this
#                        path. HP's /usr/bin/m4 is not a GNU m4 and is
#                        never the one: configure gets M4= with the full
#                        path and writes it into the two scripts, and test
#                        9 runs autoconf with /usr/bin/m4 as the only m4
#                        on PATH.
# Both paths, and the path of every sibling program, are looked for by
# grep in the staged files below.
#
# Decisions.
#
# - M4 is given to configure as an argument and is not exported. autom4te
#   and autoupdate read the environment first: my $m4 = $ENV{"M4"} ||
#   '/opt/gm4/bin/m4'. An exported M4 would be used by every autom4te that
#   make starts, and a test that passed with it would say nothing about
#   the compiled-in path. The names the programs read are taken out of the
#   environment at the top, and recipes/autoconf/run.pl gives each program
#   of the test an environment made from nothing.
#
# - The staged tree is tested, not /opt/autoconf. Every path under the
#   prefix that the scripts hold can be set from outside, which is how the
#   package's own tests/wrapper.as runs the build tree: autom4te_perllibdir
#   (where perl finds Autom4te/*.pm; when it is set, the compiled-in
#   directory is not put into @INC at all), AUTOM4TE, AUTOCONF, AUTOHEADER
#   (the siblings), AUTOM4TE_CFG, AC_MACRODIR, trailer_m4 and
#   autom4te_buildauxdir. Two things have no variable: autom4te.cfg names
#   the prefix four times as "--prepend-include", so the test uses a copy
#   of the staged file with the staged path in it; and autoscan and
#   autoupdate start their search list with the prefix, so the test gives
#   them -B <staged share/autoconf>, which goes in front of it. The proof
#   that nothing under /opt/autoconf was read has three parts: the count of
#   lines that name the prefix in each staged file is the count listed
#   here, each of them one of the forms above; "autoconf --verbose" prints
#   the autom4te it starts, the include directory, the frozen file and the
#   m4 command, and the installed prefix must not be in that output while
#   the staged one must; and the recipe says whether /opt/autoconf exists
#   at all (on a first build it does not, and then nothing can have been
#   read from it).
#
# - Files a program reads before it looks at its options. autom4te reads
#   $HOME/.autom4te.cfg and ./.autom4te.cfg when they exist: HOME is a new
#   empty directory under /build/tmp for the build and for every test, and
#   the working directories are the recipe's own. A configure script reads
#   CONFIG_SITE, or <prefix>/share/config.site and <prefix>/etc/config.site:
#   the variable is unset, the recipe refuses to start when one of the two
#   files exists under /opt/autoconf (the package's own configure would
#   read it), and the generated script of test 3 gets a prefix that does
#   not exist and must not say "loading site script".
#
# - The cache. autoconf, autoheader, autoreconf, autoscan (with a
#   configure.ac) and autoupdate leave a directory autom4te.cache in the
#   directory they run in, and autom4te locks the file "requests" in it
#   with flock(LOCK_EX) when configure found a flock in perl. A perl built
#   where libc has no flock() makes one from fcntl() or lockf(); the probe
#   prints d_flock of this perl (first run: expected undef).
#   recipes/autoconf/probe.pl takes that lock on a file under /build/tmp
#   before the build, the recipe stops when what configure wrote into
#   autom4te and what the probe found do not agree, and README.hpux says
#   what was found. Every test has a directory of its own, so no two
#   runs share a cache unless the test means them to (test 4). On an NFS
#   mount the same lock goes to the lock daemon of the server; README.hpux
#   says to run the programs on a local file system. autom4te also makes a
#   directory am4tXXXX under TMPDIR and removes it when it ends (File::Temp,
#   its own code): TMPDIR is a directory of the test.
#
# - The shell of a generated script. Its first line is "#! /bin/sh". Its
#   first lines then test the shell that runs it (functions, a $( ) inside
#   a $( ), "test -x /", and as suggestions $LINENO and $(( ))). Only when
#   a test fails does it look for another shell: sh, bash, ksh and sh5, in
#   /bin, /usr/bin and then the directories of PATH, and it starts itself
#   again with the first that passes all of them (or, when none does, the
#   last that passed the first three). So it can end up in
#   /usr/local/bin/bash only when HP's sh fails a test, no sh or ksh of
#   /bin and /usr/bin passes, and /usr/local/bin is on PATH; zsh is not on
#   that list (it is tried as $SHELL, last, when nothing else passed).
#   Test 3 runs the script with /usr/bin/sh and a PATH without
#   /usr/local/bin and wants SHELL='/bin/sh' in config.log and "#! /bin/sh"
#   as the first line of config.status: the script stayed in the shell it
#   was started with. First run: whether HP's sh passes all five tests.
#
# - Manual. The seven pages are in the release (help2man made them) and
#   are not made again: they are newer than everything they depend on, and
#   the recipe compares them before and after make. They use what HP's
#   nroff does not have: the italic corrections \, and \/ and the macros
#   .MT/.ME and .UR/.UE for the mail and web addresses.
#   recipes/autoconf/manfix.pl takes the first out and writes the addresses
#   as text in angle brackets, and stops at any request or escape that is
#   not on its list; tools/man-hpux.pl -s follows. Each page is formatted
#   before the build and again from the staged tree.
#
# - autoreconf. Neither automake nor libtool is in this depot or on the
#   host. autoreconf starts aclocal in every directory that has no
#   aclocal.m4 written by hand, so the plain command stops ("failed to run
#   aclocal" or "aclocal failed with exit status", first run: which) even
#   for a package that uses nothing of automake. Test 7 wants exactly
#   that from the plain command, and then runs "autoreconf
#   --exclude=aclocal" (new in 2.73), which needs no aclocal because the
#   configure.ac of the test uses only macros of Autoconf itself: there is
#   nothing for aclocal to collect.
#
# - The gates for compiled programs (depot-printf, depot-pread,
#   make-implicit) have nothing to look at here. tools/depot-deps.sh runs
#   and must print nothing; tools/depot-names.sh is a report, and the
#   check that the scripts start their siblings by full path is a grep
#   below.
#
# - The package's own test suite (several hundred groups, each of them
#   several runs of autoconf and of a generated configure script) is not
#   run here. recipes/autoconf/check.sh is the job for it.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/autoconf-build.status' EXIT
trap 'exit 143' HUP INT TERM

VER=2.73
TARBALL=/sd/xfer/src/autoconf-${VER}.tar.xz
TARSUM=9fd672b1c8425fac2fa67fa0477b990987268b90ff36d5f016dae57be0d6b52e
PREFIX=/opt/autoconf
SRC=/build/src/autoconf-${VER}
STAGE=/build/pkg/autoconf-${VER}
DEPOT=/build/depots/autoconf-${VER}
PSF=/build/src/autoconf.psf
P="$STAGE$PREFIX"
T=/build/tmp/autoconf-check.$$
PERL=/opt/perl/bin/perl
GM4=/opt/gm4/bin/m4
HPM4=/usr/bin/m4
MAKE=/opt/gmake/bin/make
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
# CC is set below, behind the lines that unset the build variables of
# whoever started the recipe: the first run had it here, unset it there
# with the others, and refused with "REFUSE: no " and an empty name.
SH=/usr/bin/sh
R=/sd/xfer/recipes
RUN=$R/autoconf-run.pl
NAMES="autoconf autoheader autom4te autoreconf autoscan autoupdate ifnames"

# GCC 9.5 looks for its assembler under /wrk/pa20_32-4.6.1; the generated
# configure script of test 3 compiles with it.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
# The depot goes to /sd/out at the end. The recipe makes no mount.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# The package's configure script would read these before anything else.
for f in "$PREFIX/share/config.site" "$PREFIX/etc/config.site"; do
  if [ -f "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists, and a configure script with --prefix=$PREFIX reads it"
    exit 1
  fi
done
# autoscan and autoupdate keep the compiled-in $PREFIX/share/autoconf as
# their second include directory behind the staged one (-B). Every file
# they need is staged; acsite.m4 is the one optional file autom4te.cfg
# names, and the stage has none.
f="$PREFIX/share/autoconf/acsite.m4"
if [ -f "$f" ] || [ -h "$f" ]; then
  echo "REFUSE: $f exists, and the staged autoscan and autoupdate of the smoke test would read it"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# No /usr/local/bin and no /opt/gm4/bin: the only m4 on this path is HP's.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# What the seven programs, a configure script, make and perl would take
# from the environment of whoever started the build.
unset COLUMNS LINES || true
unset M4 AUTOM4TE AUTOCONF AUTOHEADER AUTOM4TE_CFG AC_MACRODIR || true
unset autom4te_perllibdir autom4te_buildauxdir trailer_m4 || true
unset ACLOCAL AUTOMAKE LIBTOOLIZE AUTOPOINT GTKDOCIZE INTLTOOLIZE || true
unset WARNINGS AUTOM4TE_DEBUG AUTOM4TE_NO_FATAL SIMPLE_BACKUP_SUFFIX || true
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL || true
unset CC CFLAGS CPPFLAGS LDFLAGS LIBS CPP EMACS EMACSLOADPATH || true
unset HELP2MAN MAKEINFO SED GREP EGREP FGREP AWK ENV CDPATH || true
unset PERL5LIB PERL5OPT PERLLIB || true
CC=/opt/gcc95/bin/gcc

# Everything the build takes from other depots and from the staging share,
# asked for before anything is unpacked.
for f in "$PERL" "$GM4" "$HPM4" "$MAKE" "$GAWK" "$XZ" "$GTAR" "$CC" "$SH" \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in "$TARBALL" "$R/autoconf.psf" "$R/autoconf.configure" \
    "$R/autoconf.unconfigure" "$RUN" "$R/autoconf-manfix.pl" \
    "$R/autoconf-probe.pl" /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-body.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-names.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
for n in tbl neqn nroff col cksum awk sed find sort cmp diff head wc tr cp; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run manfix probe; do
  "$PERL" -c "$R/autoconf-$f.pl" || { echo "REFUSE: perl does not take $R/autoconf-$f.pl"; exit 1; }
done
# Test 7 is written for a host without automake.
if type aclocal > /dev/null 2>&1; then
  echo "REFUSE: an aclocal is on the path of the build ($PATH); test 7 expects none"
  exit 1
fi
# Test 9 means something only when the m4 of this path is HP's.
m4path=$(type m4 2> /dev/null) || m4path=
case "$m4path" in
  *"$HPM4"*) ;;
  *) echo "REFUSE: m4 on the path of the build is [$m4path], and test 9 wants it to be $HPM4"; exit 1 ;;
esac
if [ -d "$PREFIX" ]; then
  echo "note: $PREFIX exists on this host; the test proves by what the programs print that they do not read it"
else
  echo "note: $PREFIX does not exist on this host; nothing can be read from it"
fi

# --- helpers begin
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# show <file>: its first 60 lines, 300 characters of each (the lines that
# name an m4 command are several thousand characters long).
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
# manfmt <page> <output name> <its NAME line>: format the page as man
# does. No line on standard error, the last heading of the page, and
# phrases from its first lines, its address lines and its last section.
# Blanks and hyphens are taken out of both sides before the comparison:
# nroff breaks a line at a hyphen and may hyphenate a word.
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
  # phrase that runs over the end of a sheet has both in its middle (the
  # first run of recipes/libxslt failed that way).
  "$PERL" /sd/xfer/tools/man-body.pl < "$2.txt" > "$2.body" || {
    echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $1"
    exit 1
  }
  "$PERL" -e 'local $/; my $t = <STDIN>; $t = "" if !defined $t; $t =~ s/[\s-]+//g; for my $w (@ARGV) { (my $k = $w) =~ s/[\s-]+//g; index($t, $k) >= 0 or die "SMOKE FAIL: the formatted page does not say [$w]\n" }' \
    "$3" \
    '[OPTION]...' \
    'Report bugs to <bug-autoconf@gnu.org>, or via Savannah: <https://savannah.gnu.org/support/?group=autoconf>.' \
    'License GPLv3+/Autoconf: GNU GPL version 3 or later <https://gnu.org/licenses/gpl.html>, <https://gnu.org/licenses/exceptions.html>' \
    'config.sub(1), ifnames(1), libtool(1).' \
    'info autoconf' \
    'You can also consult the Web version of the manual at <https://gnu.org/software/autoconf/manual/>.' < "$2.body"
}
# nameline <program>: the line of its page's NAME section, in NAMELINE.
nameline() {
  case "$1" in
    autoconf) NAMELINE='autoconf - Generate configuration scripts' ;;
    autoheader) NAMELINE='autoheader - Create a template header for configure' ;;
    autom4te) NAMELINE='autom4te - Generate files and scripts thanks to M4' ;;
    autoreconf) NAMELINE='autoreconf - Update generated configuration files' ;;
    autoscan) NAMELINE='autoscan - Generate a preliminary configure.ac' ;;
    autoupdate) NAMELINE='autoupdate - Update a configure.ac to a newer Autoconf' ;;
    ifnames) NAMELINE='ifnames - Extract CPP conditionals from a set of files' ;;
    *) echo "SMOKE FAIL: no NAME line known for $1"; exit 1 ;;
  esac
}
# st <seconds> <directory> <output file> [NAME=value ...] <program> [argument ...]
# One program of the test, through run.pl (time limit, a group of its own,
# an environment made from nothing) with the variables that make the seven
# programs use the staged tree. Standard output and standard error go to
# the output file, the exit status to RC.
st() {
  st_secs=$1
  st_dir=$2
  st_out=$3
  shift 3
  RC=0
  "$PERL" "$RUN" "$st_secs" "$st_dir" "$T/home" \
    "AUTOM4TE=$P/bin/autom4te" "AUTOCONF=$P/bin/autoconf" \
    "AUTOHEADER=$P/bin/autoheader" "AUTOM4TE_CFG=$T/staged-autom4te.cfg" \
    "autom4te_perllibdir=$P/share/autoconf" "AC_MACRODIR=$P/share/autoconf" \
    "trailer_m4=$P/share/autoconf/autoconf/trailer.m4" \
    "autom4te_buildauxdir=$P/share/autoconf/build-aux" \
    "$@" > "$st_out" 2>&1 || RC=$?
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
  for i in 0 1 2 3 4 5 6 7 8 9; do
    rm -f "${T:?}/$1/autom4te.cache/traces.$i"
    rm -f "${T:?}/$1/autom4te.cache/output.$i"
    rm -f "${T:?}/$1/autom4te.cache/traces.${i}t"
    rm -f "${T:?}/$1/autom4te.cache/output.${i}t"
  done
  rm -f "${T:?}/$1/autom4te.cache/requests"
  rmdir "$T/$1/autom4te.cache" || { echo "SMOKE FAIL: files nobody expected in $T/$1/autom4te.cache"; ls -la "$T/$1/autom4te.cache"; exit 1; }
}
# --- helpers end

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "515318117 1417428" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own. HOME and TMPDIR
# of the build are in it too: autom4te reads $HOME/.autom4te.cfg (root's
# home is /), autom4te and install-sh make their temporary directories
# under TMPDIR.
mkdir -p "$T"
mkdir "$T/home" "$T/tmp"
chmod 700 "$T/home" "$T/tmp"
HOME="$T/home"
TMPDIR="$T/tmp"
export HOME TMPDIR

# In two steps: a pipeline would hide a failure of xz.
"$XZ" -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in bin/autom4te.in bin/autoreconf.in lib/autom4te.in \
    lib/Autom4te/XFile.pm lib/m4sugar/m4sh.m4 doc/autoconf.info doc/standards.info \
    INSTALL COPYING COPYINGv3 COPYING.EXCEPTION AUTHORS NEWS README THANKS \
    build-aux/install-sh man/autoconf.1 man/autoheader.1 man/autom4te.1 \
    man/autoreconf.1 man/autoscan.1 man/autoupdate.1 man/ifnames.1; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC: no $f"
    exit 1
  fi
done
# The release has no configuration file of autom4te in its top directory;
# one there would be read by every autom4te that make starts.
if [ -f "$SRC/.autom4te.cfg" ]; then
  echo "FAIL: $SRC/.autom4te.cfg exists; autom4te reads that file in the directory it is started in"
  exit 1
fi
cd "$SRC"
ulimit -c 0

# The cheap steps that nobody has seen on this host come before the build.
#
# 1. The probe: the perl, its modules, the lock, the temporary directory,
#    the two m4 programs. One line for each assumption.
echo "== probe: $(date)"
rc=0
"$PERL" "$RUN" 300 "$T" "$T/home" "$PERL" "$R/autoconf-probe.pl" "$T" "$GM4" "$HPM4" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
eq "$rc" "0" "exit status of the probe"
pline() {
  sed -n "s/^$1=//p" "$T/probe.out"
}
eq "$(pline perl-5.006-or-later)" "yes" "probe: the perl is 5.006 or later"
eq "$(pline modules)" "ok" "probe: the perl modules the programs load"
eq "$(pline tmpdir-is-TMPDIR)" "yes" "probe: File::Spec->tmpdir is TMPDIR"
eq "$(pline tempdir)" "ok" "probe: File::Temp makes a directory under TMPDIR"
eq "$(pline gm4-reload-state)" "yes" "probe: $GM4 --help names --reload-state"
eq "$(pline gm4-gnu-option)" "yes" "probe: $GM4 --help names --gnu"
eq "$(pline other-m4-is-gnu)" "no" "probe: $HPM4 says it is a GNU m4"
eq "$(pline probe)" "done" "probe: ran to its end"
gm4v=$(pline gm4-version)
case "$gm4v" in
  "m4 (GNU M4) 1.4."*) ;;
  *) echo "SMOKE FAIL: probe: $GM4 --version begins with [$gm4v], want m4 (GNU M4) 1.4.x"; exit 1 ;;
esac
LOCK=$(pline flock)
case "$LOCK" in
  works | unimplemented) ;;
  *) echo "SMOKE FAIL: probe: flock on a file under $T is [$LOCK]: autom4te could not lock its cache on /build (the info lines above say what perl answered)"; exit 1 ;;
esac

# 2. The manual pages, fixed and formatted as man will format them.
echo "== manual pages: $(date)"
for n in $NAMES; do
  "$PERL" "$R/autoconf-manfix.pl" "man/$n.1" > "$T/man-$n.fix"
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/man-$n.fix" > "$T/man-$n.1"
  hasnot "$T/man-$n.1" '\,' "an italic correction left in the page of $n"
  hasnot "$T/man-$n.1" '\/' "an italic correction left in the page of $n"
  eq "$(grep -c '^\.[MU][TERL]' "$T/man-$n.1" || true)" "0" "lines with .MT, .ME, .UR or .UE left in the page of $n"
  has "$T/man-$n.1" '<bug-autoconf@gnu.org>,' "the mail address in the page of $n"
  nameline "$n"
  manfmt "$T/man-$n.1" "$T/man-$n" "$NAMELINE"
done
# What make must not make again: no help2man and no makeinfo on this host.
cksum man/*.1 doc/autoconf.info doc/standards.info INSTALL > "$T/shipped-before.sum"

echo "== configure: $(date)"
# M4 and PERL with their full paths: both are written into the scripts.
# EMACS=no: no lisp files. AWK: config.status hands awk lines longer than
# HP's awk reads.
./configure --prefix="$PREFIX" M4="$GM4" PERL="$PERL" EMACS=no AWK="$GAWK" \
  > configure.out 2>&1 || { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'checking (for GNU M4|whether .* accepts --gnu|how m4 supports trace files|for perl|whether .*perl.* Fcntl::flock|whether make is case sensitive)|loading site script' configure.out || true
hasnot configure.out "loading site script" "configure read a site file"
has config.log "M4='$GM4'" "the m4 configure settled on"
has config.log "PERL='$PERL'" "the perl configure settled on"

echo "== make: $(date)"
"$MAKE" > make.out 2>&1 || { tail -n 40 make.out; echo "FAIL: make"; exit 1; }
tail -n 5 make.out
# Nothing is compiled, so tools/make-implicit.sh has nothing to read. What
# has to be looked at instead: make did not try to make a manual page or
# an info file again.
hasnot make.out "Updating man page" "make started help2man"
hasnot make.out "makeinfo" "make started makeinfo"
hasnot make.out "  MAKEINFO" "make started makeinfo"
cksum man/*.1 doc/autoconf.info doc/standards.info INSTALL > "$T/shipped-after.sum"
if ! cmp "$T/shipped-before.sum" "$T/shipped-after.sum"; then
  echo "FAIL: make changed a manual page, an info file or INSTALL of the release"
  diff "$T/shipped-before.sum" "$T/shipped-after.sum" || true
  exit 1
fi
for f in bin/autoconf bin/autoheader bin/autom4te bin/autoreconf bin/autoscan \
    bin/autoupdate bin/ifnames lib/autom4te.cfg lib/autoconf_version.m4 \
    lib/autoconf/autoconf.m4f lib/autotest/autotest.m4f lib/m4sugar/m4sh.m4f \
    lib/m4sugar/m4sugar.m4f lib/autoscan/autoscan.list; do
  if [ ! -s "$f" ]; then
    echo "FAIL: make did not make $f"
    exit 1
  fi
done
# The lock: what configure found (PERL_FLOCK, now in bin/autom4te) and what
# the probe found on /build/tmp have to be the same answer.
FL=$(sed -n "s/^my \$flock_implemented = '\(.*\)';\$/\1/p" bin/autom4te)
echo "flock: configure says [$FL], the probe says [$LOCK]"
case "$FL:$LOCK" in
  yes:works | no:unimplemented) ;;
  *) echo "FAIL: configure wrote flock_implemented = '$FL' into autom4te and the probe found flock [$LOCK]"; exit 1 ;;
esac
# perl takes each of the seven scripts as built (the modules from lib/).
for n in $NAMES; do
  rc=0
  "$PERL" "$RUN" 300 "$SRC" "$T/home" "autom4te_perllibdir=$SRC/lib" "$PERL" -c "bin/$n" > "$T/perlc-$n.out" 2>&1 || rc=$?
  cat "$T/perlc-$n.out"
  eq "$rc" "0" "exit status of perl -c bin/$n"
  has "$T/perlc-$n.out" "bin/$n syntax OK" "perl -c bin/$n"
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
for f in autoconf.info standards.info; do
  if ! cmp "doc/$f" "$P/share/info/$f"; then
    echo "FAIL: $P/share/info/$f is not the doc/$f of the release"
    exit 1
  fi
done
# The pages as fixed above, the licence, and what this build is.
for n in $NAMES; do
  if [ ! -f "$P/share/man/man1/$n.1" ]; then
    echo "FAIL: make install did not install share/man/man1/$n.1"
    exit 1
  fi
  cp "$T/man-$n.1" "$P/share/man/man1/$n.1"
  chmod 644 "$P/share/man/man1/$n.1"
done
mkdir -p "$P/share/doc/autoconf"
for f in COPYING COPYINGv3 COPYING.EXCEPTION AUTHORS NEWS README THANKS; do
  cp "$f" "$P/share/doc/autoconf/$f"
  chmod 644 "$P/share/doc/autoconf/$f"
done
# What README.hpux says about the lock is what configure and the probe
# found, not what was expected: FL is configure's answer, and the probe
# printed how this perl was configured.
DFLOCK=$(sed -n 's/^info d_flock \([a-z]*\) d_fcntl_can_lock .*$/\1/p' "$T/probe.out")
case "$FL:$DFLOCK" in
  yes:define)
    LOCKNOTE="autom4te locks a file in that directory with flock() while it works. On
an NFS mount a lock is asked of the server's lock daemon and can wait for
it: run the programs in a directory on a local file system." ;;
  yes:*)
    LOCKNOTE="autom4te locks a file in that directory while it works. This perl was
built without a flock() of the system (d_flock is not defined in its
configuration) and makes the lock with fcntl() or lockf(). On an NFS mount
such a lock is asked of the server's lock daemon and can wait for it: run
the programs in a directory on a local file system." ;;
  *)
    LOCKNOTE="This perl has no flock, and autom4te takes no lock on that directory: do
not run two of these programs in one directory at the same time." ;;
esac
echo "README.hpux, the lock: d_flock [$DFLOCK], configure [$FL]"
cat > "$P/share/doc/autoconf/README.hpux" << EOF
GNU Autoconf ${VER} for HP-UX B.11.11 (PA-RISC)
===============================================

Built from https://ftp.gnu.org/gnu/autoconf/autoconf-${VER}.tar.xz
(sha256 ${TARSUM}),
unchanged but for the manual pages (below). Installed under ${PREFIX}.
/usr/local/bin has links for the seven programs: autoconf, autoheader,
autom4te, autoreconf, autoscan, autoupdate and ifnames. HP-UX has no
program of any of these names.

Two other depots are needed, and are not in this one
----------------------------------------------------

  perl   ${PERL}   all seven programs are perl scripts and
                              start with "#! ${PERL}"
  gm4    ${GM4}     GNU m4. autom4te and autoupdate start it by
                              this path, whatever PATH holds

HP's /usr/bin/m4 is not a GNU m4 and is never used: autom4te asks its m4
for --reload-state and stops with "need GNU m4 1.4 or later" when the
answer is no. The environment variable M4 goes before the path above;
leave it unset, or point it at a GNU m4.

Automake and Libtool are not in this depot
------------------------------------------

There is no aclocal, automake or libtoolize on this host. For a package
whose configure.ac uses only macros of Autoconf itself:

  autoconf                 writes configure
  autoheader               writes config.h.in
  autoreconf --exclude=aclocal
                           both of them, as needed

Plain "autoreconf" starts aclocal in every directory that has no aclocal.m4
written by hand, and stops here with an error that names aclocal. A package
that uses Automake (AM_INIT_AUTOMAKE, a Makefile.am) or Libtool (LT_INIT)
cannot be regenerated on this host; use the configure script its release
came with.

The shell of a generated configure script
-----------------------------------------

The script begins with "#! /bin/sh" and first tests the shell that runs
it. Only when a test fails does it look for another one: sh, bash, ksh and
sh5 in /bin, /usr/bin and the directories of PATH, in that order, and then
starts itself again with the first that passes. The build of this depot
ran a generated script with /usr/bin/sh and checked that it stayed there
(SHELL='/bin/sh' in config.log). To choose the shell yourself:

  CONFIG_SHELL=/usr/bin/sh /usr/bin/sh ./configure ...

Where the programs write
------------------------

autoconf, autoheader, autoreconf, autoscan and autoupdate keep a directory
autom4te.cache in the directory they are run in. It can be removed at any
time.

${LOCKNOTE}

Temporary files go to a directory am4tXXXX under TMPDIR (or /tmp), which
autom4te removes when it ends.

autom4te reads \$HOME/.autom4te.cfg and ./.autom4te.cfg when they exist.
A generated configure script reads the file CONFIG_SITE names, or
<prefix>/share/config.site and <prefix>/etc/config.site.

Manual
------

man autoconf, autoheader, autom4te, autoreconf, autoscan, autoupdate,
ifnames: the pages of the release. Two things were changed for HP's nroff:
the italic corrections of groff are taken out, and the mail and web
addresses, which the release writes with the macros .MT/.ME and .UR/.UE,
are written as text in angle brackets.

The full manual is ${PREFIX}/share/info/autoconf.info, with the GNU coding
standards beside it (standards.info), both as the release has them. They
are plain text with the marks of an info reader in it; "more" shows them.
On the web: https://www.gnu.org/software/autoconf/manual/

Not tested here
---------------

The package's own test suite is not part of the build of this depot. The
build ran each of the seven programs from the staged tree: a configure.ac
with a compiler, header, function, byte order and large file check was
turned into a configure script that ran under /usr/bin/sh with
${CC}.

Licence: GPL version 3 or later with the Autoconf Configure Script
Exception, see COPYING, COPYINGv3 and COPYING.EXCEPTION in this directory.
EOF
chmod 644 "$P/share/doc/autoconf/README.hpux"
has "$P/share/doc/autoconf/README.hpux" "needed, and are not in this one" "README.hpux"
has "$P/share/doc/autoconf/README.hpux" 'autom4te reads $HOME/.autom4te.cfg' "README.hpux, the line with HOME"

# The staged tree: these files and no others.
cat > "$T/expected.raw" << 'EOF'
bin/autoconf
bin/autoheader
bin/autom4te
bin/autoreconf
bin/autoscan
bin/autoupdate
bin/ifnames
share/autoconf/Autom4te/C4che.pm
share/autoconf/Autom4te/ChannelDefs.pm
share/autoconf/Autom4te/Channels.pm
share/autoconf/Autom4te/Config.pm
share/autoconf/Autom4te/Configure_ac.pm
share/autoconf/Autom4te/FileUtils.pm
share/autoconf/Autom4te/General.pm
share/autoconf/Autom4te/Getopt.pm
share/autoconf/Autom4te/Request.pm
share/autoconf/Autom4te/XFile.pm
share/autoconf/INSTALL
share/autoconf/autoconf/a68.m4
share/autoconf/autoconf/autoconf.m4
share/autoconf/autoconf/autoconf.m4f
share/autoconf/autoconf/autoheader.m4
share/autoconf/autoconf/autoscan.m4
share/autoconf/autoconf/autotest.m4
share/autoconf/autoconf/autoupdate.m4
share/autoconf/autoconf/c.m4
share/autoconf/autoconf/erlang.m4
share/autoconf/autoconf/fortran.m4
share/autoconf/autoconf/functions.m4
share/autoconf/autoconf/general.m4
share/autoconf/autoconf/go.m4
share/autoconf/autoconf/headers.m4
share/autoconf/autoconf/lang.m4
share/autoconf/autoconf/libs.m4
share/autoconf/autoconf/oldnames.m4
share/autoconf/autoconf/programs.m4
share/autoconf/autoconf/specific.m4
share/autoconf/autoconf/status.m4
share/autoconf/autoconf/trailer.m4
share/autoconf/autoconf/types.m4
share/autoconf/autoconf_version.m4
share/autoconf/autom4te.cfg
share/autoconf/autoscan/autoscan.list
share/autoconf/autotest/autotest.m4
share/autoconf/autotest/autotest.m4f
share/autoconf/autotest/general.m4
share/autoconf/autotest/specific.m4
share/autoconf/build-aux/config.guess
share/autoconf/build-aux/config.sub
share/autoconf/build-aux/install-sh
share/autoconf/m4sugar/foreach.m4
share/autoconf/m4sugar/m4sh.m4
share/autoconf/m4sugar/m4sh.m4f
share/autoconf/m4sugar/m4sugar.m4
share/autoconf/m4sugar/m4sugar.m4f
share/doc/autoconf/AUTHORS
share/doc/autoconf/COPYING
share/doc/autoconf/COPYING.EXCEPTION
share/doc/autoconf/COPYINGv3
share/doc/autoconf/NEWS
share/doc/autoconf/README
share/doc/autoconf/README.hpux
share/doc/autoconf/THANKS
share/info/autoconf.info
share/info/standards.info
share/man/man1/autoconf.1
share/man/man1/autoheader.1
share/man/man1/autom4te.1
share/man/man1/autoreconf.1
share/man/man1/autoscan.1
share/man/man1/autoupdate.1
share/man/man1/ifnames.1
EOF
LC_ALL=C sort "$T/expected.raw" > "$T/expected.txt"
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > "$T/staged.txt"
if ! cmp "$T/expected.txt" "$T/staged.txt"; then
  echo "FAIL: the files of the staged tree are not the 72 expected ones (< expected, > staged):"
  diff "$T/expected.txt" "$T/staged.txt" || true
  exit 1
fi
eq "$(wc -l < "$T/staged.txt" | tr -d ' ')" "72" "files in the staged tree"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the staged tree that are neither file nor directory"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
for n in $NAMES; do
  if [ ! -x "$P/bin/$n" ]; then
    echo "FAIL: $P/bin/$n is not executable"
    exit 1
  fi
done
for f in config.guess config.sub install-sh; do
  if [ ! -x "$P/share/autoconf/build-aux/$f" ]; then
    echo "FAIL: $P/share/autoconf/build-aux/$f is not executable (autoreconf --install copies it with its mode)"
    exit 1
  fi
done
ls -l "$P/bin"

# The paths written into the staged files, each looked for.
#
# perl: the first line of all seven, and no "#!" line with another perl
# anywhere in the tree.
for n in $NAMES; do
  eq "$(head -n 1 "$P/bin/$n")" "#! $PERL" "first line of bin/$n"
  eq "$(count "$P/bin/$n" "exec $PERL -S")" "1" "lines of bin/$n that start $PERL from sh"
done
"$PERL" -e 'my ($p, $perl) = @ARGV; my $bad = 0; while (my $f = <STDIN>) { chomp $f; open my $h, "<", "$p/$f" or die "$p/$f: $!\n"; my $l = <$h>; next if !defined $l || $l !~ /^#!/; print "$f: $l"; next if $l !~ /perl/; $bad++ if $l ne "#! $perl\n"; } exit($bad ? 1 : 0)' "$P" "$PERL" < "$T/staged.txt" > "$T/shebang.txt" || { cat "$T/shebang.txt"; echo "FAIL: a #! line of the staged tree names another perl than $PERL"; exit 1; }
cat "$T/shebang.txt"
eq "$(wc -l < "$T/shebang.txt" | tr -d ' ')" "10" "files of the staged tree that begin with #! (the seven programs, config.guess, config.sub and install-sh)"
# m4: the one line in autom4te and the one in autoupdate, and HP's m4 in
# no file of bin/ and not in autom4te.cfg.
M4LINE='my $m4 = $ENV{"M4"} || '"'$GM4'"';'
eq "$(count "$P/bin/autom4te" "$M4LINE")" "1" "the line [$M4LINE] in bin/autom4te"
eq "$(count "$P/bin/autoupdate" "$M4LINE")" "1" "the line [$M4LINE] in bin/autoupdate"
for f in bin/autoconf bin/autoheader bin/autom4te bin/autoreconf bin/autoscan \
    bin/autoupdate bin/ifnames share/autoconf/autom4te.cfg; do
  eq "$(count "$P/$f" "$HPM4")" "0" "lines of $f that name $HPM4"
  eq "$(grep -c '@[A-Za-z][A-Za-z0-9_-]*@' "$P/$f" || true)" "0" "lines of $f with a @NAME@ that configure and make left"
done
has "$P/bin/autom4te" 'xsystem ("$m4 --gnu"' "the m4 command of autom4te (--gnu)"
has "$P/bin/autom4te" '" --debugfile="' "the m4 command of autom4te (--debugfile)"
# The siblings, by full path.
has "$P/bin/autoconf" "my \$autom4te = \$ENV{'AUTOM4TE'} || '$PREFIX/bin/autom4te';" "autoconf starts autom4te by its full path"
has "$P/bin/autoheader" "my \$autom4te = \$ENV{'AUTOM4TE'} || '$PREFIX/bin/autom4te';" "autoheader starts autom4te by its full path"
has "$P/bin/autoscan" "my \$autom4te = \$ENV{'AUTOM4TE'} || '$PREFIX/bin/autom4te';" "autoscan starts autom4te by its full path"
has "$P/bin/autoupdate" "my \$autom4te = \$ENV{'AUTOM4TE'} || '$PREFIX/bin/autom4te';" "autoupdate starts autom4te by its full path"
has "$P/bin/autoreconf" "autoconf    => \$ENV{'AUTOCONF'}    || '$PREFIX/bin/autoconf'," "autoreconf starts autoconf by its full path"
has "$P/bin/autoreconf" "autoheader  => \$ENV{'AUTOHEADER'}  || '$PREFIX/bin/autoheader'," "autoreconf starts autoheader by its full path"
has "$P/bin/autoreconf" "autom4te    => \$ENV{'AUTOM4TE'}    || '$PREFIX/bin/autom4te'," "autoreconf starts autom4te by its full path"
# The prefix: so many lines in each file, and each of them a form that the
# test below overrides (a variable in front of it, the -B option, or the
# copy of autom4te.cfg).
pfx() {
  eq "$(count "$P/$1" "$PREFIX")" "$2" "lines of $1 that name $PREFIX"
}
pfx bin/autoconf 3
pfx bin/autoheader 2
pfx bin/autom4te 2
pfx bin/autoreconf 4
pfx bin/autoscan 3
pfx bin/autoupdate 3
pfx bin/ifnames 1
pfx share/autoconf/autom4te.cfg 4
for n in $NAMES; do
  has "$P/bin/$n" "my \$pkgdatadir = \$ENV{'autom4te_perllibdir'} || '$PREFIX/share/autoconf';" "the module directory of $n"
done
has "$P/bin/autoconf" "my \$trailer_m4 = \$ENV{'trailer_m4'} || '$PREFIX/share/autoconf/autoconf/trailer.m4';" "trailer.m4 of autoconf"
has "$P/bin/autom4te" "my \$pkgdatadir = \$ENV{'AC_MACRODIR'} || '$PREFIX/share/autoconf';" "the data directory of autom4te"
has "$P/bin/autoscan" "my @include = ('$PREFIX/share/autoconf');" "the search list of autoscan"
has "$P/bin/autoupdate" "my @include = ('$PREFIX/share/autoconf');" "the search list of autoupdate"
eq "$(count "$P/share/autoconf/autom4te.cfg" "args: --prepend-include '$PREFIX/share/autoconf'")" "4" "--prepend-include lines of autom4te.cfg"
# No other file of share/autoconf names the prefix.
for f in $(grep '^share/autoconf/' "$T/staged.txt"); do
  [ "$f" != share/autoconf/autom4te.cfg ] || continue
  case "$f" in
    *.m4f) continue ;;
  esac
  eq "$(count "$P/$f" "$PREFIX/")" "0" "lines of $f that name $PREFIX"
done
# The shell of a generated script: the line M4sh writes first.
has "$P/share/autoconf/m4sugar/m4sh.m4" 'm4_divert_text([BINSH], [@%:@! /bin/sh])' "the first line of a generated script, in m4sh.m4"
has "$P/share/autoconf/m4sugar/m4sh.m4" 'for as_base in sh bash ksh sh5; do' "the shells a generated script looks for, in m4sh.m4"
has "$P/share/autoconf/autoconf_version.m4" "m4_define([m4_PACKAGE_VERSION],   [$VER])" "the version in autoconf_version.m4"

# --- smoke test begins
# ---------------------------------------------------------------------------
# The smoke test. Nothing in it leaves the box: no name is looked up and no
# connection is opened by any of the seven programs or by the generated
# script (its checks are compiles). Every program is started through st or
# run.pl: a time limit, a process group of its own that is stopped when the
# time is up, HOME and TMPDIR in $T/home, and no variable from outside.
# Nothing is installed anywhere: the generated script gets a prefix under
# $T and no make follows it.
echo "== smoke test: $(date)"
# The staged autom4te.cfg with the staged path in the place of the prefix.
"$PERL" -e 'my ($from, $to, $in) = @ARGV; open my $h, "<", $in or die "$in: $!\n"; while (<$h>) { s/\Q$from\E/$to/g; print }' "$PREFIX/share/autoconf" "$P/share/autoconf" "$P/share/autoconf/autom4te.cfg" > "$T/staged-autom4te.cfg"
eq "$(count "$T/staged-autom4te.cfg" "args: --prepend-include '$P/share/autoconf'")" "4" "--prepend-include lines of the copy of autom4te.cfg"
eq "$(stray "$T/staged-autom4te.cfg")" "0" "places where the copy of autom4te.cfg still names $PREFIX"

# 1. Each of the seven names the release.
for n in $NAMES; do
  st 300 "$T" "$T/version-$n.out" "$P/bin/$n" --version
  ok "$n --version" "$T/version-$n.out"
  eq "$(head -n 1 "$T/version-$n.out")" "$n (GNU Autoconf) $VER" "first line of $n --version"
done

# 2. The pages of the staged tree, formatted.
for n in $NAMES; do
  nameline "$n"
  manfmt "$P/share/man/man1/$n.1" "$T/sman-$n" "$NAMELINE"
done

# 3. A configure.ac of the recipe's own: a compiler, one header the host
#    has (termios.h) and one it has not (sys/select.h), one function libc
#    has (gettimeofday) and one it has not (setenv), the byte order, large
#    files, a header and a Makefile to write.
D3=t3-configure-test
mkdir "$T/$D3"
cat > "$T/$D3/configure.ac" << 'EOF'
AC_INIT([hpuxsmoke], [1.0], [bug-hpuxsmoke@example.org])
AC_CONFIG_SRCDIR([smoke-source-file.c])
AC_CONFIG_HEADERS([config.h])
AC_PROG_CC
AC_CHECK_HEADERS([termios.h sys/select.h])
AC_CHECK_FUNCS([gettimeofday setenv])
AC_C_BIGENDIAN
AC_SYS_LARGEFILE
AC_CONFIG_FILES([Makefile])
AC_OUTPUT
EOF
cat > "$T/$D3/smoke-source-file.c" << 'EOF'
int main(void) { return 0; }
EOF
cat > "$T/$D3/Makefile.in" << 'EOF'
prefix = @prefix@
CC = @CC@
all:
	@echo nothing to make
EOF
echo "== test 3, autoconf: $(date)"
st 1800 "$T/$D3" "$T/$D3/autoconf.err" "$P/bin/autoconf" --verbose
ok "autoconf --verbose" "$T/$D3/autoconf.err"
show "$T/$D3/autoconf.err" | grep -E '^autoconf: running|^autom4te: running' || true
if [ ! -x "$T/$D3/configure" ]; then
  echo "SMOKE FAIL: autoconf wrote no executable configure"
  ls -la "$T/$D3"
  exit 1
fi
eq "$(head -n 1 "$T/$D3/configure")" "#! /bin/sh" "first line of the generated configure"
has "$T/$D3/configure" "# Generated by GNU Autoconf $VER for hpuxsmoke 1.0." "the generated configure names its maker"
has "$T/$D3/configure" 'for as_base in sh bash ksh sh5; do' "the generated configure, the shells it would look for"
# Which files that run read: the staged ones.
has "$T/$D3/autoconf.err" "autoconf: running $P/bin/autom4te " "autoconf started the staged autom4te"
has "$T/$D3/autoconf.err" "autom4te: running: $GM4 " "autom4te started $GM4"
has "$T/$D3/autoconf.err" " --include=$P/share/autoconf " "the include directory of the m4 run"
has "$T/$D3/autoconf.err" "$P/share/autoconf/autoconf/autoconf.m4f" "the frozen file of the m4 run"
has "$T/$D3/autoconf.err" "$P/share/autoconf/autoconf/trailer.m4" "trailer.m4 of the autoconf run"
eq "$(stray "$T/$D3/autoconf.err")" "0" "places where autoconf --verbose names a file under $PREFIX"
hasnot "$T/$D3/autoconf.err" "$HPM4" "autoconf --verbose names HP's m4"
if [ ! -f "$T/$D3/autom4te.cache/requests" ]; then
  echo "SMOKE FAIL: autoconf left no autom4te.cache/requests in its directory"
  ls -la "$T/$D3"
  exit 1
fi
cp "$T/$D3/configure" "$T/$D3/configure.first"

echo "== test 3, autoheader: $(date)"
st 1800 "$T/$D3" "$T/$D3/autoheader.err" "$P/bin/autoheader"
ok "autoheader" "$T/$D3/autoheader.err"
cat "$T/$D3/autoheader.err"
eq "$(head -n 1 "$T/$D3/config.h.in")" "/* config.h.in.  Generated from configure.ac by autoheader.  */" "first line of config.h.in"
"$PERL" -e 'my @n; while (<>) { push @n, $1 if /^\s*#\s*undef\s+(\w+)/ } print "$_\n" for sort @n' "$T/$D3/config.h.in" > "$T/$D3/undef.txt"
eq "$(echo $(cat "$T/$D3/undef.txt"))" "AC_APPLE_UNIVERSAL_BUILD HAVE_GETTIMEOFDAY HAVE_INTTYPES_H HAVE_SETENV HAVE_STDINT_H HAVE_STDIO_H HAVE_STDLIB_H HAVE_STRINGS_H HAVE_STRING_H HAVE_SYS_SELECT_H HAVE_SYS_STAT_H HAVE_SYS_TYPES_H HAVE_TERMIOS_H HAVE_UNISTD_H PACKAGE_BUGREPORT PACKAGE_NAME PACKAGE_STRING PACKAGE_TARNAME PACKAGE_URL PACKAGE_VERSION STDC_HEADERS WORDS_BIGENDIAN _FILE_OFFSET_BITS _LARGE_FILES _TIME_BITS __MINGW_USE_VC2005_COMPAT" "the names config.h.in has an #undef for"
cp "$T/$D3/config.h.in" "$T/$D3/config.h.in.first"

# The generated script, run by /usr/bin/sh with the compiler of the depots.
echo "== test 3, the generated configure: $(date)"
rc=0
"$PERL" "$RUN" 3600 "$T/$D3" "$T/home" "$SH" ./configure "CC=$CC" "--prefix=$T/$D3/inst" > "$T/$D3/configure.out" 2>&1 || rc=$?
cat "$T/$D3/configure.out"
if [ "$rc" != 0 ]; then
  echo "SMOKE FAIL: the generated configure ended with status $rc; the end of its config.log:"
  [ ! -f "$T/$D3/config.log" ] || tail -n 60 "$T/$D3/config.log"
  exit 1
fi
grep -E '^(CC|SHELL|CPPFLAGS|DEFS)=' "$T/$D3/config.log" || true
grep -E 'HAVE_TERMIOS_H|HAVE_SYS_SELECT_H|HAVE_GETTIMEOFDAY|HAVE_SETENV|WORDS_BIGENDIAN|_FILE_OFFSET_BITS' "$T/$D3/config.h" || true
eq "$(grep -c '^#define HAVE_TERMIOS_H 1$' "$T/$D3/config.h" || true)" "1" "config.h: termios.h is there"
eq "$(grep -c '^/\* #undef HAVE_SYS_SELECT_H \*/$' "$T/$D3/config.h" || true)" "1" "config.h: sys/select.h is not there"
eq "$(grep -c '^#define HAVE_GETTIMEOFDAY 1$' "$T/$D3/config.h" || true)" "1" "config.h: gettimeofday is in libc"
eq "$(grep -c '^/\* #undef HAVE_SETENV \*/$' "$T/$D3/config.h" || true)" "1" "config.h: setenv is not in libc"
# PA-RISC stores the most significant byte first. The template has the
# define once for Apple's universal builds; a big-endian host gets the
# second one, in the place of the "#  undef".
eq "$(grep -c '^#  define WORDS_BIGENDIAN 1$' "$T/$D3/config.h" || true)" "2" "config.h: lines that define WORDS_BIGENDIAN (the template's and the host's)"
hasnot "$T/$D3/config.h" "undef WORDS_BIGENDIAN" "config.h says the host is not big-endian"
has "$T/$D3/configure.out" "checking whether byte ordering is bigendian... yes" "the byte order check"
# First run: 11.11 has 32-bit file offsets unless this is defined.
eq "$(grep -c '^#define _FILE_OFFSET_BITS 64$' "$T/$D3/config.h" || true)" "1" "config.h: _FILE_OFFSET_BITS is 64"
has "$T/$D3/config.log" "$CC --version" "config.log names the compiler it asked for its version"
eq "$(grep -c "^CC='$CC" "$T/$D3/config.log" || true)" "1" "config.log: CC begins with $CC"
# The shell: the script stayed in the one it was started with.
eq "$(grep -c "^SHELL='/bin/sh'\$" "$T/$D3/config.log" || true)" "1" "config.log: SHELL is /bin/sh"
eq "$(head -n 1 "$T/$D3/config.status")" "#! /bin/sh" "first line of config.status"
hasnot "$T/$D3/config.log" "loading site script" "the generated configure read a site file"
hasnot "$T/$D3/configure.out" "loading site script" "the generated configure read a site file"
eq "$(grep -c "^prefix = $T/$D3/inst\$" "$T/$D3/Makefile" || true)" "1" "Makefile: the prefix line"
eq "$(grep -c "^CC = $CC" "$T/$D3/Makefile" || true)" "1" "Makefile: the CC line"
if [ -d "$T/$D3/inst" ] || [ -f "$T/$D3/inst" ]; then
  echo "SMOKE FAIL: something made the prefix $T/$D3/inst; nothing is to be installed"
  exit 1
fi
echo "== test 3, config.status --recheck: $(date)"
rc=0
"$PERL" "$RUN" 3600 "$T/$D3" "$T/home" "$SH" ./config.status --recheck > "$T/$D3/recheck.out" 2>&1 || rc=$?
show "$T/$D3/recheck.out"
eq "$rc" "0" "exit status of config.status --recheck"
has "$T/$D3/recheck.out" "./configure CC=$CC --prefix=$T/$D3/inst --no-create --no-recursion" "config.status --recheck ran configure with the first run's arguments"
rc=0
"$PERL" "$RUN" 600 "$T/$D3" "$T/home" "$SH" ./config.status > "$T/$D3/status.out" 2>&1 || rc=$?
cat "$T/$D3/status.out"
eq "$rc" "0" "exit status of config.status"
has "$T/$D3/status.out" "config.status: creating Makefile" "config.status wrote the Makefile again"
has "$T/$D3/status.out" "config.h is unchanged" "config.status found config.h as it was"

# 4. The same bytes again. A generated configure holds no date and no host
#    name, so nothing has to be taken out before the comparison. The second
#    run finds autom4te.cache and takes the lock on its "requests" a second
#    time; the third is told to trust none of it.
echo "== test 4: $(date)"
st 1800 "$T/$D3" "$T/$D3/autoconf2.err" "$P/bin/autoconf"
ok "autoconf, second run" "$T/$D3/autoconf2.err"
cat "$T/$D3/autoconf2.err"
if ! cmp "$T/$D3/configure" "$T/$D3/configure.first"; then
  echo "SMOKE FAIL: the second autoconf run wrote another configure than the first"
  exit 1
fi
st 1800 "$T/$D3" "$T/$D3/autoconf3.err" "$P/bin/autoconf" --force --output=configure.forced
ok "autoconf --force" "$T/$D3/autoconf3.err"
cat "$T/$D3/autoconf3.err"
if ! cmp "$T/$D3/configure.forced" "$T/$D3/configure.first"; then
  echo "SMOKE FAIL: autoconf --force wrote another configure than the first run"
  exit 1
fi

# 5. M4sh: three lines become a shell script, which HP's sh runs. $SHELL
#    in its output is what the script's first lines settled on: /bin/sh
#    when the shell that ran it passed their tests.
echo "== test 5: $(date)"
D5=t5-m4sh-test
mkdir "$T/$D5"
cat > "$T/$D5/smoke-m4sh-script.as" << 'EOF'
AS_INIT
AS_ECHO(["m4sh on AS_TR_CPP([hp-ux 11.11]) under $SHELL"])
AS_EXIT([0])
EOF
st 1800 "$T/$D5" "$T/$D5/autom4te.err" "$P/bin/autom4te" --language=m4sh --output=smoke-m4sh-script.sh smoke-m4sh-script.as
ok "autom4te --language=m4sh" "$T/$D5/autom4te.err"
cat "$T/$D5/autom4te.err"
eq "$(head -n 1 "$T/$D5/smoke-m4sh-script.sh")" "#! /bin/sh" "first line of the M4sh script"
has "$T/$D5/smoke-m4sh-script.sh" "# Generated from smoke-m4sh-script.as by GNU Autoconf $VER." "the M4sh script names its maker"
rc=0
"$PERL" "$RUN" 300 "$T/$D5" "$T/home" "$SH" smoke-m4sh-script.sh > "$T/$D5/m4sh.out" 2>&1 || rc=$?
cat "$T/$D5/m4sh.out"
eq "$rc" "0" "exit status of the M4sh script under $SH"
eq "$(cat "$T/$D5/m4sh.out")" "m4sh on HP_UX_11_11 under /bin/sh" "what the M4sh script prints under $SH"
if [ -d "$T/$D5/autom4te.cache" ]; then
  echo "SMOKE FAIL: autom4te --language=m4sh left an autom4te.cache; that language keeps none"
  exit 1
fi

# 6. autoscan, ifnames, autoupdate.
echo "== test 6: $(date)"
D6=t6-autoscan-test
mkdir "$T/$D6"
cat > "$T/$D6/scan-me-source.c" << 'EOF'
#include <stdio.h>
#include <sys/time.h>
#ifdef HPUX_SMOKE_SWITCH
#include <stdlib.h>
#endif
int main(void)
{
  struct timeval tv;
  gettimeofday(&tv, 0);
  printf("%ld\n", (long) tv.tv_sec);
  return 0;
}
EOF
# Without a configure.ac autoscan reads its list and the sources and starts
# nothing. -B puts the staged directory in front of the compiled-in one.
st 600 "$T/$D6" "$T/$D6/autoscan.err" "$P/bin/autoscan" -B "$P/share/autoconf"
ok "autoscan" "$T/$D6/autoscan.err"
cat "$T/$D6/autoscan.err"
cat "$T/$D6/configure.scan"
has "$T/$D6/configure.scan" "AC_CHECK_FUNCS([gettimeofday])" "configure.scan, the function autoscan knows"
has "$T/$D6/configure.scan" "AC_PREREQ([$VER])" "configure.scan, the release"
has "$T/$D6/configure.scan" "AC_CONFIG_SRCDIR([scan-me-source.c])" "configure.scan, the source file"
if [ ! -f "$T/$D6/autoscan.log" ]; then
  echo "SMOKE FAIL: autoscan wrote no autoscan.log"
  exit 1
fi
st 300 "$T/$D6" "$T/$D6/ifnames.out" "$P/bin/ifnames" scan-me-source.c
ok "ifnames" "$T/$D6/ifnames.out"
eq "$(cat "$T/$D6/ifnames.out")" "HPUX_SMOKE_SWITCH scan-me-source.c" "what ifnames prints"
# With a configure.ac autoscan traces it through autom4te and says what
# the file lacks.
cat > "$T/$D6/configure.ac" << 'EOF'
AC_INIT([hpuxsmoke], [1.0])
AC_CONFIG_SRCDIR([scan-me-source.c])
AC_PROG_CC
AC_OUTPUT
EOF
st 1800 "$T/$D6" "$T/$D6/autoscan2.err" "$P/bin/autoscan" -B "$P/share/autoconf"
ok "autoscan with a configure.ac" "$T/$D6/autoscan2.err"
cat "$T/$D6/autoscan2.err"
has "$T/$D6/autoscan2.err" "configure.ac: warning: missing AC_CHECK_FUNCS([gettimeofday]) wanted by: scan-me-source.c:9" "autoscan names the check configure.ac lacks"

D6U=t6-autoupdate-test
mkdir "$T/$D6U"
cat > "$T/$D6U/configure.ac" << 'EOF'
AC_INIT([hpuxsmoke],[1.0])
AC_CONFIG_SRCDIR([smoke-source-file.c])
AC_PROG_CC
AC_HAVE_HEADERS([termios.h])
AC_OUTPUT
EOF
cp "$T/$D6U/configure.ac" "$T/$D6U/configure.ac.orig"
# AC_HAVE_HEADERS is the old name of AC_CHECK_HEADERS
# (lib/autoconf/oldnames.m4). autoupdate reads all macro files unfrozen,
# twice: the slowest run of the test.
st 3600 "$T/$D6U" "$T/$D6U/autoupdate.err" "$P/bin/autoupdate" -B "$P/share/autoconf"
ok "autoupdate" "$T/$D6U/autoupdate.err"
cat "$T/$D6U/autoupdate.err"
cat "$T/$D6U/configure.ac"
eq "$(grep -c '^AC_CHECK_HEADERS(\[termios\.h\])$' "$T/$D6U/configure.ac" || true)" "1" "autoupdate wrote the current name"
hasnot "$T/$D6U/configure.ac" "AC_HAVE_HEADERS" "autoupdate left the old name"
eq "$(wc -l < "$T/$D6U/configure.ac" | tr -d ' ')" "5" "lines of the updated configure.ac"
if ! cmp "$T/$D6U/configure.ac~" "$T/$D6U/configure.ac.orig"; then
  echo "SMOKE FAIL: autoupdate did not keep the original as configure.ac~"
  exit 1
fi

# 7. autoreconf, in the directory of test 3. Plain, it starts aclocal
#    (there is no aclocal.m4 there, and it cannot know that the package
#    needs none) and has to say that it could not; nothing is changed by
#    that run. With --exclude=aclocal it runs autoconf and autoheader and
#    leaves the same two files: this configure.ac uses only macros of
#    Autoconf itself, so there is nothing aclocal would have collected.
echo "== test 7: $(date)"
st 1800 "$T/$D3" "$T/$D3/autoreconf-plain.err" "$P/bin/autoreconf"
cat "$T/$D3/autoreconf-plain.err"
if [ "$RC" = 0 ]; then
  echo "SMOKE FAIL: plain autoreconf ended with status 0 on a host without aclocal"
  exit 1
fi
if infile "$T/$D3/autoreconf-plain.err" "failed to run aclocal"; then
  echo "autoreconf without aclocal: status $RC, \"failed to run aclocal\""
elif infile "$T/$D3/autoreconf-plain.err" "aclocal failed with exit status"; then
  echo "autoreconf without aclocal: status $RC, \"aclocal failed with exit status\""
else
  echo "SMOKE FAIL: plain autoreconf ended with status $RC and did not say that aclocal could not be run"
  exit 1
fi
if ! cmp "$T/$D3/configure" "$T/$D3/configure.first"; then
  echo "SMOKE FAIL: the autoreconf run that failed changed configure"
  exit 1
fi
st 3600 "$T/$D3" "$T/$D3/autoreconf.err" "$P/bin/autoreconf" --verbose --force --exclude=aclocal
ok "autoreconf --verbose --force --exclude=aclocal" "$T/$D3/autoreconf.err"
show "$T/$D3/autoreconf.err"
has "$T/$D3/autoreconf.err" "configure.ac: not running aclocal: --exclude aclocal was given" "autoreconf says why it leaves aclocal out"
has "$T/$D3/autoreconf.err" "autoreconf: running: $P/bin/autoconf --force" "autoreconf started the staged autoconf"
has "$T/$D3/autoreconf.err" "autoreconf: running: $P/bin/autoheader --force" "autoreconf started the staged autoheader"
has "$T/$D3/autoreconf.err" "configure.ac: not using Automake" "autoreconf found no use of Automake"
has "$T/$D3/autoreconf.err" "configure.ac: not using Libtool" "autoreconf found no use of Libtool"
eq "$(stray "$T/$D3/autoreconf.err")" "0" "places where autoreconf --verbose names a file under $PREFIX"
if ! cmp "$T/$D3/configure" "$T/$D3/configure.first"; then
  echo "SMOKE FAIL: autoreconf left another configure than autoconf wrote"
  exit 1
fi
if ! cmp "$T/$D3/config.h.in" "$T/$D3/config.h.in.first"; then
  echo "SMOKE FAIL: autoreconf left another config.h.in than autoheader wrote"
  exit 1
fi

# 8. A bracket that is never closed: a status that is not 0, the file name
#    and the number of the line the bracket is on, the m4 that said so, and
#    no configure.
echo "== test 8: $(date)"
D8=t8-syntax-error-test
mkdir "$T/$D8"
cat > "$T/$D8/configure.ac" << 'EOF'
AC_INIT([hpuxsmoke], [1.0])
AC_CONFIG_SRCDIR([smoke-source-file.c])
AC_MSG_NOTICE([this bracket is never closed)
AC_PROG_CC
AC_OUTPUT
EOF
st 1800 "$T/$D8" "$T/$D8/autoconf.err" "$P/bin/autoconf"
cat "$T/$D8/autoconf.err"
if [ "$RC" = 0 ]; then
  echo "SMOKE FAIL: autoconf ended with status 0 on a configure.ac with an open bracket"
  exit 1
fi
has "$T/$D8/autoconf.err" "configure.ac:3:" "the message names the file and the line"
has "$T/$D8/autoconf.err" "end of file in string" "the message of m4"
has "$T/$D8/autoconf.err" "autom4te: error: $GM4 failed with exit status: 1" "autom4te names the m4 that failed"
if [ -f "$T/$D8/configure" ]; then
  echo "SMOKE FAIL: autoconf wrote a configure from a configure.ac with an open bracket"
  exit 1
fi

# 9. HP's m4 is the only m4 on PATH, and autoconf works: the path it starts
#    is the compiled-in one. And the other way round, to show that the
#    choice is seen: with M4 pointing at HP's m4, autom4te refuses.
echo "== test 9: $(date)"
D9=t9-hp-m4-on-path
mkdir "$T/$D9"
cp "$T/$D3/configure.ac" "$T/$D9/configure.ac"
rc=0
"$PERL" "$RUN" 60 "$T/$D9" "$T/home" "PATH=/usr/bin:/usr/sbin:/sbin" "$SH" -c 'type m4' > "$T/$D9/type.out" 2>&1 || rc=$?
cat "$T/$D9/type.out"
eq "$rc" "0" "exit status of type m4 with the path of test 9"
has "$T/$D9/type.out" "$HPM4" "the m4 on the path of test 9 is HP's"
st 1800 "$T/$D9" "$T/$D9/autoconf.err" "PATH=/usr/bin:/usr/sbin:/sbin" "$P/bin/autoconf" --verbose
ok "autoconf with HP's m4 first on PATH" "$T/$D9/autoconf.err"
has "$T/$D9/autoconf.err" "autom4te: running: $GM4 " "autom4te started $GM4 with HP's m4 on PATH"
hasnot "$T/$D9/autoconf.err" "$HPM4" "autoconf --verbose names HP's m4"
if ! cmp "$T/$D9/configure" "$T/$D3/configure.first"; then
  echo "SMOKE FAIL: the configure of test 9 is not the configure of test 3"
  exit 1
fi
st 600 "$T/$D9" "$T/$D9/hpm4.err" "M4=$HPM4" "$P/bin/autoconf" --force --output=configure.never
cat "$T/$D9/hpm4.err"
if [ "$RC" = 0 ]; then
  echo "SMOKE FAIL: autoconf ended with status 0 with M4=$HPM4"
  exit 1
fi
has "$T/$D9/hpm4.err" "need GNU m4 1.4 or later: $HPM4" "autom4te refuses HP's m4"
if [ -f "$T/$D9/configure.never" ]; then
  echo "SMOKE FAIL: autoconf wrote a configure with M4=$HPM4"
  exit 1
fi
echo "== smoke test done: $(date)"
# --- smoke test ends

# The scratch files go one by one, and rmdir fails on anything unexpected.
# (configure.lineno is what a generated script writes when the shell that
# runs it has no $LINENO. Test 3 has already failed in that case; the name
# is here so that this list is the whole list.)
rmcache "$D3"
for f in configure.ac smoke-source-file.c Makefile.in autoconf.err configure \
    configure~ configure.first configure.forced autoheader.err config.h.in \
    config.h.in~ config.h.in.first undef.txt configure.out config.log \
    config.status config.h Makefile recheck.out status.out autoconf2.err \
    autoconf3.err autoreconf-plain.err autoreconf.err configure.lineno; do
  rm -f "${T:?}/$D3/$f"
done
for f in smoke-m4sh-script.as smoke-m4sh-script.sh autom4te.err m4sh.out; do
  rm -f "${T:?}/$D5/$f"
done
rmcache "$D6"
for f in scan-me-source.c autoscan.err configure.scan autoscan.log ifnames.out \
    configure.ac autoscan2.err; do
  rm -f "${T:?}/$D6/$f"
done
rmcache "$D6U"
for f in configure.ac configure.ac~ configure.ac.orig autoupdate.err; do
  rm -f "${T:?}/$D6U/$f"
done
rmcache "$D8"
for f in configure.ac autoconf.err; do
  rm -f "${T:?}/$D8/$f"
done
rmcache "$D9"
for f in configure.ac type.out autoconf.err configure hpm4.err; do
  rm -f "${T:?}/$D9/$f"
done
for n in $NAMES; do
  for f in "man-$n.fix" "man-$n.1" "man-$n.err" "man-$n.txt" "man-$n.body" \
      "sman-$n.err" "sman-$n.txt" "sman-$n.body" "perlc-$n.out" "version-$n.out"; do
    rm -f "${T:?}/$f"
  done
done
for f in probe.out shipped-before.sum shipped-after.sum expected.raw expected.txt \
    staged.txt shebang.txt staged-autom4te.cfg; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
for d in "$D3" "$D5" "$D6" "$D6U" "$D8" "$D9" tmp home; do
  rmdir "$T/$d" || { echo "SMOKE FAIL: the build or the smoke test left files behind in $T/$d"; ls -la "$T/$d"; exit 1; }
done
rmdir "$T" || { echo "SMOKE FAIL: the build or the smoke test left files behind in $T"; ls -la "$T"; exit 1; }

# Gates. The depot has no compiled program: depot-deps.sh has to find the
# scripts and print nothing (no library is loaded from anywhere).
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# depot-names.sh is a report here. It lists autoreconf for the three lines
# that hold the names autoconf, autoheader and autom4te, and says what
# each name finds on root's PATH: NOTHING before the depot is installed
# (status 0), another program when one is there (status 1). Neither is a
# fault of this depot: the three lines hold full paths, which the greps
# above have looked for. Any other status means the tool did not look.
rc=0
sh /sd/xfer/tools/depot-names.sh "$P" || rc=$?
echo "depot-names.sh: exit $rc (a report: autoreconf starts its siblings by full path, see above)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-names.sh did not look at the depot"
  exit 1
fi

cp "$R/autoconf.psf" "$PSF"
for cs in autoconf.configure autoconf.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/autoconf-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/autoconf-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/autoconf-build.status
trap - EXIT
