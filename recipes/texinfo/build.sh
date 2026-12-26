#!/usr/bin/sh
# GNU Texinfo 7.3 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0.
#
# Source:  https://ftp.gnu.org/gnu/texinfo/texinfo-7.3.tar.xz
# sha256:  51f74eb0f51cfa9873b85264dfdd5d46e8957ec95b88f0fb762f63d9e164c72e
# size:    6940392 bytes, cksum 3989694591
# Checked on the workstation with gpgv against
# https://ftp.gnu.org/gnu/texinfo/texinfo-7.3.tar.xz.sig and the key ring
# https://ftp.gnu.org/gnu/gnu-keyring.gpg: a good signature of 2026-03-02 by
# the DSA key EAF669B31E31E1DECBD11513DDBC579DAB37FBA9 (Gavin Smith, Texinfo
# maintainer). Key ring and archive come from one site, so this says that
# the archive is what that key signed, and no more.
#
# Why: the box has no reader for the Info manuals of the Autoconf, Automake,
# Libtool and GNU M4 depots, and no makeinfo. HP-UX has no info,
# install-info, texi2any, makeinfo, pod2texi, texindex or texi2dvi of its
# own, so the depot replaces nothing.
#
# What is in the depot (/opt/texinfo)
#   bin/info            the reader, with the wide ncurses 6.6 and GNU
#                       libiconv linked in statically
#   bin/install-info    keeps "dir" files
#   bin/texi2any        the converter, in perl; bin/makeinfo is the link
#                       "makeinfo -> texi2any" the release installs (the
#                       program names itself after the name it was started
#                       by in the first line of an Info file, so a copy
#                       would do the same and only cost 60 KB)
#   bin/pod2texi        Pod to Texinfo, in perl
#   bin/texindex        a shell script that runs HP's awk on
#                       share/texinfo/texindex.awk
#   bin/texi2dvi, texi2pdf, pdftexi2dvi
#                       shipped as the release installs them, and not linked
#                       into /usr/local/bin: they start TeX, and no depot
#                       has one. texinfo.tex is not installed (the release
#                       does not install it either, see "make install-tex").
#   share/texi2any      the perl modules of texi2any, with the libintl-perl,
#                       Text::Unidecode and Unicode::EastAsianWidth of the
#                       release under share/texi2any/lib
#   share/locale        the document strings of 21 languages
#                       (<ll>/LC_MESSAGES/texinfo_document.mo)
#   share/info          texinfo, info-stnd, texi2any_api and
#                       texi2any_internals as Info files, and a dir file
#   share/man           nine pages in man1 and two in man5
#   share/doc/texinfo   COPYING, README, NEWS, AUTHORS, README.hpux,
#                       locale-codeset.patch
#
# Decisions
#  1. --disable-perl-xs. The converter is the pure perl one: the XS modules
#     want libtool, shared libraries and a perl that can load them, and the
#     default ("check") makes configure run "make clean" in a test
#     directory. Checked after configure (enable_xs = no in tta/perl) and
#     after make (no object file under tta). The price is time: see the
#     limits of the texi2any runs below.
#  2. The three perl libraries of the release are used (the installed perl
#     has none of them): the --with-external-* options are given as "no",
#     the three module files are looked for in the stage, and every run of
#     the staged texi2any needs them to start.
#  3. --disable-nls: this host has no libintl and no msgfmt. texi2any reads
#     the strings a document's language needs (@documentlanguage) from
#     texinfo_document.mo files with the perl gettext of the release. The
#     archive has them ready as po_document/<ll>.gmo, "make install" leaves
#     them out when NLS is off, and this recipe copies them to
#     share/locale/<ll>/LC_MESSAGES. texinfo-times.pl proves before
#     configure that no .gmo is older than its .po, so make starts neither
#     msgmerge nor msgfmt. The messages of the programs stay English.
#  4. Paths. texi2any and pod2texi have /opt/texinfo/share and
#     /opt/texinfo/etc compiled in and look beside themselves
#     (<bin>/../share/texi2any) when the first is not there, which is how
#     the staged programs find the staged modules; the recipe REFUSEs when
#     /opt/texinfo exists. texindex has /usr/bin/awk (TIAWK below) and
#     /opt/texinfo/share/texinfo and the same look beside itself. Every
#     first line is checked (/opt/perl/bin/perl, /bin/sh). The tests give
#     no XDG_* and no TEXINFO_* variable and a HOME of their own.
#  5. info: libncursesw.a of the ncurses depot (it reads
#     /opt/ncurses/share/terminfo at run time), GNU libiconv for the
#     conversion of a UTF-8 manual to the codeset of the locale (the C
#     locale here is roman8). The search path is left as the release has
#     it; README.hpux explains it. texinfo-probe.c asks the case info has:
#     a read() from the keyboard that a signal handler set without
#     SA_RESTART has to interrupt. The pane test proves it with a change of
#     the pane's size.
#  6. The depot ships share/info/dir, made here by the staged install-info
#     from the four staged manuals. Neither this recipe nor
#     texinfo.configure runs install-info on a dir file outside
#     /opt/texinfo ("make install" gets AM_UPDATE_INFO_DIR=no).
#  7. gnulib: the printf of tools/hpuxc99.c through a forced header (without
#     its iconv line: iconv is GNU libiconv here), -D_PSTAT64,
#     gl_cv_func_snprintf_retval_c99=no, and gawk for config.status.
#     --disable-ptys-tests: info/pseudotty.c is the one file that includes
#     <sys/select.h>, and it is only a test program.
#  8. make starts no help2man, pod2man, msgfmt, TeX or autotool: the times
#     of the archive are checked first (texinfo-times.pl), "make -n" is
#     read before the real make, and the generated files of the archive
#     have the same cksum afterwards. The archive has no .info files, and
#     automake's rule for one removes a backup directory with "rm -rf":
#     this recipe runs the tree's texi2any itself for the four manuals, so
#     that the rule finds them made and never runs.
#
# One change to the source, texinfo-locale-codeset.patch: texi2any asks
# the locale for its codeset and hands the name to perl's Encode. In the C
# locale of HP-UX the name is "roman8", which Encode knows only as
# "hp-roman8"; unpatched, texi2any would end with "Can't call method
# "name" on an undefined value" in every run. Step 0c prints what the
# perl of this host answers, and every texi2any run of the test is one in
# the C locale.
#
# Run four times on the build host, on 2026-12-26. The first three stopped
# in the smoke test at a line this file expected and the programs, rightly,
# do not print: queue job 302 (an index in a plain-text document is printed
# as a menu), 305 (the first sentence of an Info file is filled as a
# paragraph and takes two lines) and 307 (install-info moves a description
# to the next line when the entry reaches column 33). Job 310 built the
# depot: nine and a half minutes to the end of swpackage, 82 seconds of
# them for the four manuals, and five minutes for the copy to /sd/out.
# Its README.hpux named /opt/m4 for the GNU M4 depot, which is /opt/gm4;
# the depot was built again (queue job 312) with that name corrected.
#
# Not run here: the test suites of the package (see "needs_owner" of the
# recipe's report: recursive deletes in tta/tests, pseudo terminals in
# info/t, mktemp under /tmp in install-info/tests).
set -e
# The screen checks run in panes of a tmux server of the recipe's own,
# whose socket is in the scratch directory.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
stopall() {
  "$TM" -S "/build/tmp/texinfo-smoke-check.$$/tmux.sock" kill-server > /dev/null 2>&1 || true
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/texinfo-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=7.3
TARSUM=51f74eb0f51cfa9873b85264dfdd5d46e8957ec95b88f0fb762f63d9e164c72e
TARBALL=/sd/xfer/src/texinfo-${VER}.tar.xz
SRC=/build/src/texinfo-${VER}
STAGE=/build/pkg/texinfo-${VER}
DEPOT=/build/depots/texinfo-${VER}
PSF=/build/src/texinfo.psf
PREFIX=/opt/texinfo
P="$STAGE$PREFIX"
C99=/build/src/texinfo-hpuxc99
K=/build/src/texinfo-compat
# Longer than 14 characters, like several files of the test: FILENAME_MAX
# is 14 in HP's headers, and a program that believes it fails on such names.
T=/build/tmp/texinfo-smoke-check.$$
R=/sd/xfer/recipes
RUN="$R/texinfo-run.pl"
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
ICONV=/build/pkg/libiconv-1.19.1/opt/libiconv
[ -f "$ICONV/lib/libiconv.a" ] || ICONV=/opt/libiconv
# The awk the texindex of the depot runs, and the one the hook script of
# info runs. HP's: texindex.awk is written for any POSIX awk, and the depot
# then needs no gawk depot. Step 0d runs it before anything is compiled;
# should it fail there, /opt/gawk/bin/gawk here makes the depot need the
# gawk depot (README.hpux prints the name).
TIAWK=/usr/bin/awk
# What a program of the test finds: the stand-in for man that the test
# writes (HP's man is never started: it keeps formatted pages under
# /usr/share/man), gzip for a compressed manual, and /usr/bin (locale, sed,
# cat, dirname for texi2any and the shell scripts).
TPATH="$T/bin:/usr/contrib/bin:/usr/bin"

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# The programs this recipe builds have /opt/texinfo compiled in: texi2any
# and pod2texi take their modules from /opt/texinfo/share/texi2any when it
# is there, texindex its awk script from /opt/texinfo/share/texinfo, info
# its manuals from /opt/texinfo/share/info and its key file from
# /opt/texinfo/etc. A test that could read the files of an installed depot
# proves nothing about the staged one.
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "REFUSE: $PREFIX exists. Remove the installed texinfo depot first (swremove texinfo)."
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$XZ" "$GTAR" "$TM" "$TIAWK" \
    /usr/contrib/bin/gzip /usr/bin/env /usr/bin/sh /bin/sh /usr/bin/awk \
    /usr/bin/locale /usr/bin/patch /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (gcc 9.5, gmake, perl, gawk, xz, gtar and tmux are depots of this repository)"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find sort tr sed grep wc head tail diff strings ls ln cp cut; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" $R/texinfo-probe.c $R/texinfo-infocheck.pl \
    $R/texinfo-times.pl $R/texinfo-locale-codeset.patch \
    $R/texinfo.psf $R/texinfo.configure $R/texinfo.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c \
    /sd/xfer/tools/hpuxc99.h /sd/xfer/tools/hpuxc99-iconv.c \
    /sd/xfer/tools/hpuxc99-test.c /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/man-body.pl /sd/xfer/tools/man-scan.pl \
    /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh \
    /sd/xfer/tools/depot-buildpaths.pl \
    "$NC/lib/libncursesw.a" \
    "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest are the ncurses and libiconv depots)"
    exit 1
  fi
done
"$PERL" -c "$RUN"
"$PERL" -c "$R/texinfo-infocheck.pl"
"$PERL" -c "$R/texinfo-times.pl"

# The archive is the one whose signature was checked (sha256 above).
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3989694591 6940392" \
  "cksum and size of texinfo-${VER}.tar.xz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of texinfo-${VER}.tar.xz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T/home" "$T/bin" "$T/infodir" "$K/man" "$K/nc/lib" "$K/iconv/lib" "$K/iconv/include"
# Nothing the build or a test starts reads or writes root's home, which is
# /, and the compiler's temporary files stay under /build. Both get their
# first values back before swpackage runs.
HOME0=$HOME
TMPDIR0=$TMPDIR
HOME="$T/home"
TMPDIR=/build/tmp
export HOME TMPDIR
# In two steps: a pipeline would hide a failure of xz (README).
"$XZ" -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure configure.ac Makefile.in aclocal.m4 COPYING README NEWS AUTHORS \
    tta/configure tta/Makefile.in tta/perl/texi2any.pl \
    tta/perl/Texinfo/ModulePath.pm.in tta/perl/Texinfo/HTMLData.pm \
    tta/perl/Texinfo/HTMLDataCSS.pm tta/perl/Texinfo/Commands.pm \
    tta/perl/Texinfo/Options.pm tta/C/main/html_conversion_data.c \
    tta/maintain/lib/libintl-perl/lib/Locale/Messages.pm \
    Pod-Simple-Texinfo/pod2texi.pl texindex/texindex.awk texindex/texindex.in \
    util/texi2dvi util/texi2pdf util/pdftexi2dvi \
    info/info.c info/terminal.c info/info-hooks-default/manual-not-found.in \
    install-info/install-info.c gnulib/lib/vasnprintf.c \
    doc/texinfo.texi doc/info-stnd.texi doc/texi2any_api.texi \
    doc/pod2texi.texi doc/html_default_commands_args.texi \
    doc/tta_api/texi2any_internals.texi \
    man/info.1 man/install-info.1 man/makeinfo.1 man/texindex.1 \
    man/texi2dvi.1 man/pod2texi.1 man/info.5 man/texinfo.5 \
    man/texi2any.1 man/texi2pdf.1 man/pdftexi2dvi.1; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
# The archive brings no Info file; this recipe makes the four it installs.
for f in doc/texinfo.info doc/info-stnd.info doc/texi2any_api.info doc/tta_api/texi2any_internals.info; do
  if [ -f "$SRC/$f" ]; then
    echo "FAIL: the archive has $f; this recipe was written for one without Info files"
    exit 1
  fi
done
cd "$T"
ulimit -c 0
# texi2any holds a whole manual in memory. The soft limit of the data
# segment is raised to the hard one, and both are in the log.
ulimit -S -d "$(ulimit -H -d)" || true
echo "data segment limit (kbytes), soft: $(ulimit -S -d), hard: $(ulimit -H -d)"
# A tmux started by this recipe is not a client of the tmux the recipe may
# run in, and curses is not told a size. "|| true": unset of an unset
# variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE || true

# ---------------------------------------------------------------------
# The helpers of the checks.

# show <file>: its first 60 lines, 300 characters of each.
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
# has <file> <text> <what>, hasnot <file> <text> <what>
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
# hasline <file> <line> <what>: the file has that line, whole.
hasline() {
  hl_n=$("$PERL" -e 'my ($f, $want) = @ARGV; open my $h, "<", $f or die "hasline: $f: $!\n"; my $n = 0; while (<$h>) { chomp; $n++ if $_ eq $want } print $n' "$1" "$2") ||
    { echo "SMOKE FAIL: $3: $1 cannot be read"; exit 1; }
  if [ "$hl_n" -lt 1 ]; then
    echo "SMOKE FAIL: $3: no line [$2] in $1"
    show "$1"
    exit 1
  fi
}
# haslinef <file> <file with one line> <what>: the same for a line with
# bytes a shell word should not carry.
haslinef() {
  hl_n=$("$PERL" -e 'my ($f, $wf) = @ARGV; open my $w, "<", $wf or die "haslinef: $wf: $!\n"; my $want = <$w>; chomp $want; open my $h, "<", $f or die "haslinef: $f: $!\n"; my $n = 0; while (<$h>) { chomp; $n++ if $_ eq $want } print $n' "$1" "$2") ||
    { echo "SMOKE FAIL: $3: $1 or $2 cannot be read"; exit 1; }
  if [ "$hl_n" -lt 1 ]; then
    echo "SMOKE FAIL: $3: the line of $2 is not in $1"
    show "$1"
    "$PERL" -ne 'print unpack("H*", $_), "\n"' "$2"
    exit 1
  fi
}
# nlines <file> <pattern>: how many lines of the file match the pattern
# (perl's, on bytes).
nlines() {
  "$PERL" -e 'my ($f, $re) = @ARGV; open my $h, "<", $f or die "nlines: $f: $!\n"; my $n = 0; while (<$h>) { $n++ if /$re/ } print $n' "$1" "$2"
}
# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    cat "$1"
    echo "SMOKE FAIL: $2 is not empty"
    exit 1
  fi
}
# gone <directory>: remove an empty directory of the test. One that still
# has something in it is listed, and that ends the recipe.
gone() {
  rmdir "$1" || { echo "SMOKE FAIL: the smoke test left something in $1:"; ls -la "$1"; exit 1; }
}
# rn <seconds> <directory> <name> [NAME=value ...] <program> [argument ...]
# One program of the test, through texinfo-run.pl: a time limit, a process
# group of its own, an environment made from nothing (PATH, HOME, TMPDIR,
# LC_ALL=C, TZ and the words given here). Standard output goes to
# $T/<name>.out, standard error to $T/<name>.err, the exit status to RC.
rn() {
  rn_secs=$1
  rn_dir=$2
  rn_name=$3
  shift 3
  RC=0
  "$PERL" "$RUN" file "$rn_secs" "$rn_dir" "$T/home" "PATH=$TPATH" "$@" > "$T/$rn_name.out" 2> "$T/$rn_name.err" || RC=$?
}
# both <name>: what the run wrote, into the log.
both() {
  show "$T/$1.out"
  show "$T/$1.err"
}
# ok <what> <name>: the run before this line ended with status 0.
ok() {
  if [ "$RC" != 0 ]; then
    echo "SMOKE FAIL: $1: exit status $RC; its standard output and standard error:"
    both "$2"
    exit 1
  fi
}

# The panes. PN is the session the helpers below talk to.
PN=p0
# newpane <name>: a pane of 80 by 24 in a session of its own (the first
# one starts the server). Its shell gets the scratch directory as home and
# for its history, and TMOUT: left alone at its prompt it ends after ten
# minutes, and the server ends with its last pane, whatever became of
# this script.
newpane() {
  PN=$1
  ( HOME="$T/home" && HISTFILE="$T/home/sh_history" && TMOUT=600 &&
    export HOME HISTFILE TMOUT &&
    exec "$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s "$PN" -x 80 -y 24 -c "$T" ) ||
    { echo "SMOKE FAIL: tmux did not start the session $PN on $T/tmux.sock"; exit 1; }
  sleep 2
}
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t "$PN"
}
# The screen, into the log and into screen.txt.
shot() {
  pane > "$T/screen.txt"
  echo "---- the screen of $PN: $1"
  cat "$T/screen.txt"
  echo "----"
}
key() {
  "$TM" -S "$T/tmux.sock" send-keys -t "$PN" "$@"
}
# waitpane <expression> <what did not happen>: wait until a line of the
# screen matches.
waitpane() {
  i=0
  while ! pane | grep -e "$1" > /dev/null; do
    i=$((i + 1))
    if [ $i -gt 60 ]; then
      echo "SMOKE FAIL: $2 (no line like [$1] after 60 seconds); the screen of $PN:"
      pane || true
      exit 1
    fi
    sleep 1
  done
}
# gofile <tag> <command line>: the script a pane runs. The command is in a
# file and what is typed is short: the shell of a pane gets 253 characters
# of a typed line on this host (README, "A typed line"). The empty echo
# puts the status on a line of its own, whatever the program left on the
# last line of the screen.
gofile() {
  cat > "$T/go-$1.sh" << EOF
$2
rc=\$?
echo
echo $1-exit-\$rc
EOF
}
# ended <tag> <status> <what>: the run of a pane has ended with that status.
ended() {
  waitpane "^$1-exit-" "$3: the run did not end"
  shot "$3, ended"
  eq "$(grep -c "^$1-exit-$2\$" "$T/screen.txt" || true)" "1" "$3: lines $1-exit-$2 on the screen"
}
# modeline <node> <columns> <what did not happen>: wait until the screen
# has info's mode line for that node of smoke.info, as wide as the pane.
# info/window.c writes "-----Info: (file)node, N lines --All" and fills the
# line with dashes; the file name is cut at its first dot.
modeline() {
  i=0
  while :; do
    pane > "$T/screen.txt" || { echo "SMOKE FAIL: tmux did not give the screen of $PN"; exit 1; }
    if "$PERL" -e 'my ($f, $node, $w) = @ARGV; open my $h, "<", $f or exit 2; while (<$h>) { chomp; exit 0 if /^-----Info: \(smoke\)\Q$node\E, [0-9]+ lines --(?:All|Top|Bot|[0-9]+%)-+$/ && length($_) == $w } exit 1' "$T/screen.txt" "$1" "$2"; then
      break
    fi
    i=$((i + 1))
    if [ $i -gt 60 ]; then
      echo "SMOKE FAIL: $3 (no mode line of $2 columns for the node $1 after 60 seconds); the screen of $PN:"
      cat "$T/screen.txt"
      exit 1
    fi
    sleep 1
  done
}
# panegone: the shell of the pane is told to end, the session goes with
# its only pane and the server with its only session.
panegone() {
  key "exit" Enter
  i=0
  while "$TM" -S "$T/tmux.sock" has-session -t "$PN" > /dev/null 2>&1; do
    i=$((i + 1))
    if [ $i -gt 30 ]; then
      echo "SMOKE FAIL: the pane $PN is still there 30 seconds after its shell was told to exit"
      exit 1
    fi
    sleep 1
  done
  "$TM" -S "$T/tmux.sock" kill-server > /dev/null 2>&1 || true
}

# mancheck <page> <last heading> <phrase>...: the page the way HP's man
# formats it. nroff says nothing, the last section heading is there (HP's
# nroff drops the rest of a page without a message at a request it reads
# differently), and so is every phrase, in the body of the page as
# tools/man-body.pl takes it out of the sheets of 66 lines. Blanks and
# hyphens are taken out of both sides before the comparison: nroff breaks
# a line at a hyphen and may hyphenate a word.
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null "$T/man.err"
  tbl -TX "$page" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
  if [ -s "$T/man.err" ]; then
    head -n 20 "$T/man.err"
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" "$T/man.txt" > /dev/null ||
    { echo "SMOKE FAIL: no heading '$last' in the formatted $page"; tail -n 20 "$T/man.txt"; exit 1; }
  "$PERL" /sd/xfer/tools/man-body.pl < "$T/man.txt" > "$T/man.body" ||
    { echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $page"; exit 1; }
  "$PERL" -e 'local $/; my $t = <STDIN>; $t = "" if !defined $t; $t =~ s/[\s-]+//g; for my $w (@ARGV) { (my $k = $w) =~ s/[\s-]+//g; index($t, $k) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' -- "$@" < "$T/man.body" ||
    { echo "SMOKE FAIL: a phrase is missing in the formatted $page"; exit 1; }
}
# manprep <page>: a page of the archive made fit for HP's nroff, into
# $K/man. (pod2texi.1, info.5 and texinfo.5 ask for the font CW with
# ".ft CW" in a macro of their own; HP's nroff has no such font and stays
# in the one it is in, and each of those macros has a partner that says
# ".ft R".)
manprep() {
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/man/$1" > "$K/man/$1" ||
    { echo "FAIL: man-hpux.pl -s stopped at man/$1"; exit 1; }
}
# manpages <directory>: the eleven pages, as they are in that directory.
manpages() {
  mancheck "$1/man1/info.1" 'SEE ALSO' \
    'info - read Info documents' 'Read documentation in Info format.' \
    'should give you access to the complete manual.' \
    '(Or, if you have Emacs, M-x info will lead to the manual.)'
  mancheck "$1/man1/install-info.1" 'SEE ALSO' \
    'install-info - update info/dir entries' \
    'Add or remove entries in INFO-FILE from the Info directory DIR-FILE.' \
    'info install-info'
  for mp_p in makeinfo.1 texi2any.1; do
    mancheck "$1/man1/$mp_p" 'SEE ALSO' \
      'texi2any - translate Texinfo documents' \
      'Translate Texinfo source documentation to various other formats' \
      'info texi2any'
  done
  mancheck "$1/man1/texindex.1" 'SEE ALSO' \
    'texindex - sort Texinfo index files' \
    'Generate a sorted index for each TeX output FILE.' 'info texindex'
  for mp_p in texi2dvi.1 texi2pdf.1 pdftexi2dvi.1; do
    mancheck "$1/man1/$mp_p" 'SEE ALSO' \
      'texi2dvi - convert Texinfo documents to DVI or PDF' 'info texi2dvi'
  done
  mancheck "$1/man1/pod2texi.1" 'AUTHOR' \
    'pod2texi - convert Pod to Texinfo' 'pod2texi [OPTION]... POD...' \
    'Display version information and exit.' \
    'Patrice Dumas <bug-texinfo@gnu.org>.'
  mancheck "$1/man5/info.5" 'SEE ALSO' \
    'info - readable online documentation' 'info texinfo' \
    'M-x info RET m texinfo RET' 'will get you there.'
  mancheck "$1/man5/texinfo.5" 'SEE ALSO' \
    'texinfo - software documentation system' 'info texinfo' \
    'M-x info RET m texinfo RET' 'will get you there.'
}

# ---------------------------------------------------------------------
# The tests of the programs. Each is a function, because each runs twice:
# once with the programs of the build tree as soon as they exist, long
# before the four manuals are made, and once with the staged programs.

# t2atests <name in the first line of the Info file> <word>...
# The conversions of the test manual by the texi2any the words name
# (NAME=value words first, then the program). Leaves $T/smoke.info and the
# line number of its index entry in N.
t2atests() {
  t2a_name=$1
  shift
  for f in smoke.info smoke.txt smoke.html broken-output.info german-language.txt; do
    rm -f "${T:?}/$f"
  done
  rn 900 "$T" t2v "$@" --version
  both t2v
  ok "texi2any --version" t2v
  eq "$(head -n 1 "$T/t2v.out")" "texi2any (GNU texinfo) $VER" "first line of texi2any --version"
  # The same in a UTF-8 locale: texi2any takes the codeset of the locale
  # for its messages and its arguments (texinfo-locale-codeset.patch), and
  # every other run of this test is one in the C locale.
  rn 900 "$T" t2u LC_ALL=C.utf8 "$@" --version
  both t2u
  ok "texi2any --version with LC_ALL=C.utf8" t2u
  eq "$(head -n 1 "$T/t2u.out")" "texi2any (GNU texinfo) $VER" \
    "first line of texi2any --version with LC_ALL=C.utf8"

  # Info. The node lines, the tag table with its offsets, the headings, the
  # menu, the cross reference and the index are read by texinfo-infocheck.pl,
  # which has every expected line.
  rn 900 "$T" t2i "$@" --output="$T/smoke.info" "$T/smoke.texi"
  both t2i
  ok "texi2any to Info" t2i
  # Texinfo::Translations switches LC_MESSAGES to a locale that is not C
  # for the strings it translates ("en_US.UTF-8", "en_US", then the names
  # "locale -a" prints) and warns when it finds none.
  hasnot "$T/t2i.err" "compatible with document strings translations" \
    "texi2any found no locale for the translation of document strings"
  rn 120 "$T" ick "$PERL" "$R/texinfo-infocheck.pl" "$T/smoke.info" "$t2a_name"
  both ick
  ok "texinfo-infocheck.pl on smoke.info" ick
  hasline "$T/ick.out" "infocheck: done" "the last line of texinfo-infocheck.pl"
  N=$("$PERL" -ne 'print $1 if /^index-line=([0-9]+)$/' "$T/ick.out") || N=
  case "$N" in
    ''|*[!0-9]*) echo "SMOKE FAIL: texinfo-infocheck.pl printed no index-line=<number>: [$N]"; exit 1 ;;
  esac

  # Plain text: the headings with their numbers, the two paragraphs, and
  # the cross reference as Plaintext.pm writes one ("See ..."), with the
  # e-acute of @'e as the two bytes of UTF-8.
  rn 900 "$T" t2p "$@" --plaintext --output="$T/smoke.txt" "$T/smoke.texi"
  show "$T/t2p.err"
  ok "texi2any --plaintext" t2p
  cat "$T/smoke.txt"
  hasline "$T/smoke.txt" "Depot Test Manual" "the title in smoke.txt"
  hasline "$T/smoke.txt" "This manual is written by the smoke test." "the first paragraph in smoke.txt"
  hasline "$T/smoke.txt" "1 First Chapter" "the first chapter heading in smoke.txt"
  hasline "$T/smoke.txt" "2 Second Chapter" "the second chapter heading in smoke.txt"
  hasline "$T/smoke.txt" "Text of the second chapter." "the paragraph of the second chapter in smoke.txt"
  hasline "$T/smoke.txt" "Concept Index" "the index heading in smoke.txt"
  eq "$(nlines "$T/smoke.txt" '^See .*Second Chapter.*, for caf\xc3\xa9\.$')" "1" \
    "lines of smoke.txt with the cross reference and the e-acute as UTF-8"
  # Plaintext.pm prints an index as a menu: "* Menu:" and one line for each
  # entry. That is the one menu of the file (the first run, queue job 302,
  # wanted none and stopped here); the @menu of the Top node is not printed.
  eq "$(nlines "$T/smoke.txt" '^\* Menu:')" "1" "menu headings in smoke.txt (the printed index)"
  eq "$(nlines "$T/smoke.txt" '^\* sample entry: +First Chapter\. +\(line [0-9]+\)$')" "1" \
    "lines of the printed index in smoke.txt"
  eq "$(nlines "$T/smoke.txt" '^\* .*::')" "0" "entries of the Top node's menu in smoke.txt"

  # HTML in one file. The test only reads it.
  rn 900 "$T" t2h "$@" --html --no-split --output="$T/smoke.html" "$T/smoke.texi"
  show "$T/t2h.err"
  ok "texi2any --html --no-split" t2h
  if [ ! -f "$T/smoke.html" ]; then
    echo "SMOKE FAIL: texi2any --html --no-split --output=$T/smoke.html made no file of that name"
    ls -la "$T"
    exit 1
  fi
  hasline "$T/smoke.html" "<title>Depot Test Manual</title>" "the title element of smoke.html"
  "$PERL" -ne 'print if /<h[1-6]/' "$T/smoke.html"
  eq "$(nlines "$T/smoke.html" '^<h2 class="chapter"(?: id="[^"]+")?>(?:<span>)?1 First Chapter.*</h2>$')" "1" \
    "h2 headings of the first chapter in smoke.html"
  # The one remote address is in the comment "Created by GNU Texinfo";
  # nothing is loaded from it.
  "$PERL" -ne 'print if /https?:/' "$T/smoke.html"
  eq "$(nlines "$T/smoke.html" '(?:src|href)="https?:')" "0" "links of smoke.html to a remote address"

  # An unknown @-command. ParserNonXS.pm reports it, texi2any.pl prints
  # "<file as given>:<line>: <message>" and ends with 1 before it writes
  # anything.
  rn 900 "$T" t2e "$@" --output="$T/broken-output.info" "$T/broken-input-file.texi"
  both t2e
  eq "$RC" "1" "exit status of texi2any for an unknown @-command"
  hasline "$T/t2e.err" "$T/broken-input-file.texi:6: unknown command \`nosuchcommand'" \
    "the message for an unknown @-command"
  if [ -f "$T/broken-output.info" ] || [ -h "$T/broken-output.info" ]; then
    echo "SMOKE FAIL: texi2any wrote $T/broken-output.info for a file with an unknown @-command"
    exit 1
  fi

  # A document in German: the word in front of an appendix number comes
  # from de/LC_MESSAGES/texinfo_document.mo, read by the gettext_pp of the
  # release's libintl-perl.
  rn 900 "$T" t2g "$@" --plaintext --output="$T/german-language.txt" "$T/german-language.texi"
  both t2g
  ok "texi2any on a document with @documentlanguage de" t2g
  cat "$T/german-language.txt"
  hasline "$T/german-language.txt" "Anhang A Zusatz" "the German appendix heading"
}

# podtest <first line of --version> <word>...: pod2texi on the Pod file of
# the test.
podtest() {
  pt_ver=$1
  shift
  rm -f "${T:?}/depot-pod-output.texi"
  rn 600 "$T" p2v "$@" --version
  both p2v
  ok "pod2texi --version" p2v
  eq "$(head -n 1 "$T/p2v.out")" "$pt_ver" "first line of pod2texi --version"
  rn 600 "$T" p2t "$@" --output="$T/depot-pod-output.texi" "$T/depot-pod-input.pod"
  both p2t
  ok "pod2texi" p2t
  cat "$T/depot-pod-output.texi"
  eq "$(head -n 1 "$T/depot-pod-output.texi")" '\input texinfo' "first line of the Texinfo pod2texi wrote"
  hasline "$T/depot-pod-output.texi" "Plain text of the test." "the paragraph of the Pod file"
  eq "$(tail -n 1 "$T/depot-pod-output.texi")" "@bye" "last line of the Texinfo pod2texi wrote"
  pt_n=$(nlines "$T/depot-pod-output.texi" ' Depot heading$')
  if [ "$pt_n" -lt 1 ]; then
    echo "SMOKE FAIL: no sectioning line with the heading of the Pod file in what pod2texi wrote"
    exit 1
  fi
}

# infotests <program>: info without a terminal. INFOPATH is always given,
# and without a colon at its end, so the long built-in list is not added.
infotests() {
  it_prog=$1
  rn 120 "$T" inv "INFOPATH=$T/infodir" "$it_prog" --version
  both inv
  ok "info --version" inv
  eq "$(head -n 1 "$T/inv.out")" "info (GNU texinfo) $VER" "first line of info --version"

  # One node to standard output, in a UTF-8 locale: the bytes of the file.
  rn 120 "$T" in1 LC_ALL=C.utf8 "INFOPATH=$T/infodir" "$it_prog" \
    --file "$T/smoke.info" --node 'First Chapter' --output -
  both in1
  ok "info --node 'First Chapter' --output - (C.utf8)" in1
  hasline "$T/in1.out" "File: smoke.info,  Node: First Chapter,  Next: Second Chapter,  Prev: Top,  Up: Top" \
    "the node line info writes"
  hasline "$T/in1.out" "1 First Chapter" "the heading of the node info writes"
  haslinef "$T/in1.out" "$T/cafe-utf8.want" "the cross reference line in a UTF-8 locale"

  # The same in the C locale, whose codeset is roman8 here: info converts
  # with GNU libiconv, and the e-acute is the byte c5 (the probe has shown
  # the same conversion).
  rn 120 "$T" in2 "INFOPATH=$T/infodir" "$it_prog" \
    --file "$T/smoke.info" --node 'First Chapter' --output -
  ok "info --node 'First Chapter' --output - (C)" in2
  "$PERL" -ne 'print unpack("H*", $_), "\n" if /for caf/' "$T/in2.out"
  haslinef "$T/in2.out" "$T/cafe-roman8.want" "the cross reference line in the C locale (roman8)"

  # An index search without a terminal: with --all info writes a node it
  # makes up, "Index for '<text>'" (indices.c, create_virtual_index), with
  # one line for each entry in the columns of format_reference().
  rn 120 "$T" in3 "INFOPATH=$T/infodir" "$it_prog" \
    --file "$T/smoke.info" --index-search=sample --all --output -
  both in3
  ok "info --index-search=sample --all --output -" in3
  hasline "$T/in3.out" "File: smoke,  Node: Index for 'sample'" "the node line of the index node"
  hasline "$T/in3.out" "Virtual Index" "the heading of the index node"
  hasline "$T/in3.out" "Index entries that match 'sample':" "the sentence of the index node"
  "$PERL" -e 'printf "* sample entry:%s First Chapter.%s (line %4d)\n", " " x 25, " " x 6, $ARGV[0]' "$N" > "$T/index-line.want"
  haslinef "$T/in3.out" "$T/index-line.want" "the entry of the index node"

  # A node that is not there: a message, and status 1.
  rn 120 "$T" in4 "INFOPATH=$T/infodir" "$it_prog" \
    --file "$T/smoke.info" --node 'No Such Node' --output -
  show "$T/in4.err"
  eq "$RC" "1" "exit status of info for a node that is not there"
  hasline "$T/in4.err" "info: Cannot find node 'No Such Node'" "the message for a node that is not there"

  # A compressed manual: for .gz info starts "gzip -d" by name, with the
  # file as its standard input (filesys.c). /usr/contrib/bin is in the PATH
  # of the test.
  rn 120 "$T" in5 "INFOPATH=$T/infodir" "$it_prog" \
    --file "$T/infodir/packed-manual.info.gz" --node 'Second Chapter' --output -
  both in5
  ok "info on a manual compressed with gzip" in5
  hasline "$T/in5.out" "File: smoke.info,  Node: Second Chapter,  Next: Concept Index,  Prev: First Chapter,  Up: Top" \
    "the node line from the compressed manual"
  hasline "$T/in5.out" "Text of the second chapter." "the paragraph from the compressed manual"
}

# infopane <tag> <program>: info on the terminal of a pane. The first
# screen with its mode line over all 80 columns, "n" to the next node, a
# pane made smaller (the kernel sends SIGWINCH to the foreground group;
# info's handler is set with sigaction() and no SA_RESTART, so its read()
# returns and it draws the window again, 70 columns wide), "q", and the
# pane gone.
infopane() {
  ip_tag=$1
  ip_prog=$2
  newpane "$ip_tag"
  gofile "$ip_tag" "$PERL $RUN tty 300 $T $T/home PATH=$TPATH INFOPATH=$T/infodir $ip_prog --file $T/smoke.info 2> $T/$ip_tag.err"
  key "sh $T/go-$ip_tag.sh" Enter
  modeline "Top" 80 "info did not draw the node Top of smoke.info"
  waitpane '^Welcome to Info version ' "info did not write its welcome line"
  shot "info, the node Top"
  eq "$(grep -c '^Next: First Chapter,  Up: (dir)$' "$T/screen.txt" || true)" "1" \
    "the line of pointers of the node Top on the screen"
  eq "$(grep -c '^Depot Test Manual$' "$T/screen.txt" || true)" "1" "the title on the screen"
  eq "$(grep -c '^\* First Chapter::       The first one\.$' "$T/screen.txt" || true)" "1" \
    "the first menu entry on the screen"
  eq "$(grep -c "^Welcome to Info version $VER\.  Type H for help, h for tutorial\.\$" "$T/screen.txt" || true)" "1" \
    "the welcome line on the screen"
  key n
  modeline "First Chapter" 80 "info did not go to the next node at the key n"
  shot "info, after n"
  eq "$(grep -c '^Next: Second Chapter,  Prev: Top,  Up: Top$' "$T/screen.txt" || true)" "1" \
    "the line of pointers of the node First Chapter on the screen"
  eq "$(grep -c '^1 First Chapter$' "$T/screen.txt" || true)" "1" "the chapter heading on the screen"
  "$TM" -S "$T/tmux.sock" resize-window -t "$PN" -x 70 -y 20 ||
    { echo "SMOKE FAIL: tmux resize-window failed"; exit 1; }
  modeline "First Chapter" 70 "info did not draw its window again after the pane became 70 columns wide (SIGWINCH)"
  shot "info, in 70 columns"
  key q
  ended "$ip_tag" 0 "info in a pane"
  # What info wrote to standard error, for the log.
  cat "$T/$ip_tag.err"
  panegone
}

# iitests <program>: install-info on a dir file of the test, which it
# makes, and the entry of the test manual added and taken out again.
iitests() {
  ii_prog=$1
  rm -f "${T:?}/dir-file-of-the-test"
  rn 60 "$T" iiv "$ii_prog" --version
  both iiv
  ok "install-info --version" iiv
  eq "$(head -n 1 "$T/iiv.out")" "install-info (GNU texinfo) $VER" "first line of install-info --version"
  rn 60 "$T" ii1 "$ii_prog" --dir-file="$T/dir-file-of-the-test" --info-file="$T/smoke.info"
  both ii1
  ok "install-info, add" ii1
  cmp "$T/dir-file-of-the-test" "$T/dir-added.want" || {
    echo "SMOKE FAIL: the dir file after the entry was added (< made, > expected):"
    diff "$T/dir-file-of-the-test" "$T/dir-added.want" || true
    exit 1
  }
  rn 60 "$T" ii2 "$ii_prog" --delete --dir-file="$T/dir-file-of-the-test" --info-file="$T/smoke.info"
  both ii2
  ok "install-info --delete" ii2
  cmp "$T/dir-file-of-the-test" "$T/dir-deleted.want" || {
    echo "SMOKE FAIL: the dir file after --delete (< made, > expected):"
    diff "$T/dir-file-of-the-test" "$T/dir-deleted.want" || true
    exit 1
  }
}

# hooktest <file>: the script "manual-not-found" that info runs for a
# manual it does not find (only when XDG_CONFIG_DIRS is set, see
# README.hpux). It runs awk on its table of GNU manuals and asks "man -w";
# the man it finds is the stand-in of the test, which writes down how it
# was called.
hooktest() {
  cp /dev/null "$T/man-calls.txt"
  rn 60 "$T" hk1 "$1" m4
  both hk1
  ok "the hook manual-not-found for m4" hk1
  hasline "$T/hk1.out" "An Info manual called 'm4' was not found on your system." "the first line of the hook"
  has "$T/hk1.out" "https://www.gnu.org/software/m4/manual" "the address the hook has for the m4 manual"
  hasline "$T/man-calls.txt" "-w m4" "the call of man by the hook"
  rn 60 "$T" hk2 "$1" no-such-manual-of-the-test
  both hk2
  eq "$RC" "1" "exit status of the hook for a manual it has no address for"
  empty "$T/hk2.out" "the standard output of the hook for a manual it has no address for"
}

# homecheck <when>: what the programs left in the HOME of the test. Only
# the history of a pane's shell is expected there.
homecheck() {
  ls -a "$T/home" > "$T/home.list"
  for f in $(cat "$T/home.list"); do
    case "$f" in
      .|..|sh_history|.sh_history) ;;
      *) echo "SMOKE FAIL: $1: a program left $f in its HOME $T/home"; ls -la "$T/home"; exit 1 ;;
    esac
  done
}

# ---------------------------------------------------------------------
# Before the compile: what costs seconds and was never seen on this host.

# 0a. texinfo-run.pl makes the environment from nothing. The names exported
# in front of it are ones a pane's shell, a login or a build would bring.
echo "== texinfo-run.pl, the times of the archive, awk, the scripts, the manual pages, the probe: $(date)"
( COLUMNS=132 && LINES=50 && INFOPATH=/nowhere/info && TEXINFO_DEV_SOURCE=1 &&
  XDG_CONFIG_HOME=/nowhere/config && TEXINDEX_AWK=/nowhere/awk &&
  export COLUMNS LINES INFOPATH TEXINFO_DEV_SOURCE XDG_CONFIG_HOME TEXINDEX_AWK &&
  exec "$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" TEXINFO_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: texinfo-run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
HOME=$T/home
LC_ALL=C
PATH=$TPATH
TEXINFO_TEST_WORD=kept
TMPDIR=$T/home
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under texinfo-run.pl is:"; cat "$T/env.sorted"; exit 1; }
# No program of an installed depot, no info without INFOPATH, and none
# with an INFOPATH that asks for the built-in list.
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" "INFOPATH=$T/infodir" "$PREFIX/bin/info" --version > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of texinfo-run.pl asked for the installed info"
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" /nowhere/bin/info --version > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of texinfo-run.pl asked for an info without INFOPATH"
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" "INFOPATH=$T/infodir:" /nowhere/bin/ginfo --version > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of texinfo-run.pl asked for an info with an INFOPATH that ends in a colon"

# 0b. The same script on the terminal of a pane: the program it starts is
# in the foreground group (a read from the terminal by a background group
# would stop it, and a change of the pane's size would not reach it), gets
# TERM=vt100, and the pane's shell has the terminal back afterwards.
newpane p0
gofile p0 "$PERL $RUN tty 60 $T $T/home PATH=$TPATH /usr/bin/sh -c 'read word; echo pane-read-\$word-\$TERM'"
key "sh $T/go-p0.sh" Enter
sleep 2
key -l "hello"
key Enter
waitpane '^pane-read-hello-vt100$' "a program under texinfo-run.pl did not read a line typed into the pane"
ended p0 0 "texinfo-run.pl on a terminal"
panegone

# 0c. The one change to the source. What perl answers for the codeset of
# the locale goes into the log first (texi2any asks the same questions):
# "Encode: unknown" in the C locale is the case the patch is for.
rn 120 "$T" cdn "$PERL" -mPOSIX -mEncode -e 'if (!eval { require I18N::Langinfo; 1 }) { print "codeset-note: this perl has no I18N::Langinfo, and texi2any then works without a locale encoding\n" } else { for my $l ("C", "C.utf8") { my $r = POSIX::setlocale(POSIX::LC_ALL(), $l); my $c = I18N::Langinfo::langinfo(I18N::Langinfo::CODESET()); $c = "" if !defined $c; my $e = Encode::find_encoding($c); my $h = Encode::find_encoding("hp-$c"); printf "codeset-note: locale %s (setlocale: %s): codeset [%s], Encode: %s, with hp- in front: %s\n", $l, defined $r ? "taken" : "refused", $c, defined $e ? $e->name : "unknown", defined $h ? $h->name : "unknown" } } print "codeset-note: done\n"'
both cdn
ok "perl asked for the codeset of the locale" cdn
hasline "$T/cdn.out" "codeset-note: done" "the last line of the codeset note"
# The file keeps the time it has in the archive: man/makeinfo.1 depends on
# it, and a newer texi2any.pl would make "make" start help2man, which this
# host does not have. HP's patch keeps the old file as texi2any.pl.orig.
cd "$SRC"
"$PERL" -e 'my @s = stat($ARGV[0]) or die "stat $ARGV[0]: $!\n"; print "$s[8] $s[9]\n"' \
  tta/perl/texi2any.pl > "$K/texi2any-pl.times"
cat "$K/texi2any-pl.times"
/usr/bin/patch -p0 tta/perl/texi2any.pl < "$R/texinfo-locale-codeset.patch"
if ls tta/perl/*.rej > /dev/null 2>&1; then
  ls tta/perl/*.rej
  echo "FAIL: texinfo-locale-codeset.patch did not apply to tta/perl/texi2any.pl"
  exit 1
fi
eq "$(nlines tta/perl/texi2any.pl 'find_encoding\(.hp-.\.\$langinfo_locale_encoding\)')" "1" \
  "lines of tta/perl/texi2any.pl that ask Encode for the hp- name (the patch)"
"$PERL" -e 'open(my $h, "<", $ARGV[1]) or die "$ARGV[1]: $!\n"; my ($a, $m) = split(" ", scalar(<$h>)); utime($a, $m, $ARGV[0]) == 1 or die "utime $ARGV[0]: $!\n"' \
  tta/perl/texi2any.pl "$K/texi2any-pl.times"
eq "$("$PERL" -e 'my @s = stat($ARGV[0]) or die "stat $ARGV[0]: $!\n"; print $s[9]' tta/perl/texi2any.pl)" \
  "$("$PERL" -ane 'print $F[1]' "$K/texi2any-pl.times")" \
  "the modification time of tta/perl/texi2any.pl after the patch"
cd "$T"

# The times of the archive: no file that make would make again with a
# program this host does not have (help2man, pod2man, gawk for
# texindex.awk, msgmerge and msgfmt, the autotools, the perl scripts of
# the maintainers), and a clock that is not behind the archive.
rn 300 "$T" tim "$PERL" "$R/texinfo-times.pl" "$SRC"
cat "$T/tim.out" "$T/tim.err"
ok "texinfo-times.pl" tim
hasline "$T/tim.out" "times=done" "the last line of texinfo-times.pl"
hasline "$T/tim.out" "clock-behind-archive=no" "the clock of this host against the times of the archive"
eq "$(nlines "$T/tim.out" '=yes$')" "0" "files of the archive that make would make again"
eq "$(nlines "$T/tim.out" '^remake .*=no$')" "78" "files texinfo-times.pl looked at"

# 0d. texindex.awk with the awk the depot's texindex will run. The file is
# two entries of an index as texinfo.tex writes them; the output is their
# sorted form with an "initial" line in front of each letter, in the file
# whose name is the input's with an s behind it (texindex.awk, endfile()).
printf '%s\n' '\entry{beta}{2}{beta}' '\entry{alpha}{1}{alpha}' > "$T/smoke-index-file.cp"
printf '%s\n' '\initial {A}' '\entry{alpha}{1}' '\initial {B}' '\entry{beta}{2}' > "$T/index-sorted.want"
rn 120 "$T" aw1 "$TIAWK" -v Invocation_name=texindex -f "$SRC/texindex/texindex.awk" -- "$T/smoke-index-file.cp"
both aw1
if [ "$RC" != 0 ] || ! cmp "$T/smoke-index-file.cps" "$T/index-sorted.want"; then
  echo "FAIL: $TIAWK does not run texindex/texindex.awk as the recipe expects (exit status $RC)."
  echo "FAIL: with TIAWK=$GAWK in this recipe the depot needs the gawk depot."
  exit 1
fi
rn 120 "$T" aw2 "$TIAWK" -v Invocation_name=texindex -f "$SRC/texindex/texindex.awk" -- --version
both aw2
ok "texindex.awk --version" aw2
eq "$(head -n 1 "$T/aw2.out")" "texindex (GNU texinfo) $VER" "first line of texindex.awk --version"
rm -f "${T:?}/smoke-index-file.cps"

# 0e. The three shell scripts for TeX are installed as the archive has
# them. HP's sh reads them, and two of them print their version (the third
# starts texi2dvi by name at once).
for f in texi2dvi texi2pdf pdftexi2dvi; do
  rn 60 "$T" td1 /usr/bin/sh -n "$SRC/util/$f"
  both td1
  ok "sh -n util/$f" td1
done
rn 120 "$T" td2 /usr/bin/sh "$SRC/util/texi2dvi" --version
both td2
ok "util/texi2dvi --version" td2
eq "$(head -n 1 "$T/td2.out")" "texi2dvi (GNU Texinfo $VER)" "first line of texi2dvi --version"
rn 120 "$T" td3 /usr/bin/sh "$SRC/util/texi2pdf" --version
both td3
ok "util/texi2pdf --version" td3
eq "$(head -n 1 "$T/td3.out")" "texi2pdf (GNU Texinfo $VER)" "first line of texi2pdf --version"

# 0f. The manual pages, made fit for HP's nroff and formatted the way HP's
# man does it. Six are made by help2man and one by pod2man (both are in the
# archive, ready); the three that only say ".so man1/<other page>" become
# copies of that page, because HP's man looks for such a file from the
# directory it was started in.
for p in info.1 install-info.1 makeinfo.1 texindex.1 texi2dvi.1 pod2texi.1 info.5 texinfo.5; do
  manprep "$p"
done
eq "$(cat "$SRC/man/texi2any.1")" ".so man1/makeinfo.1" "the text of man/texi2any.1"
eq "$(cat "$SRC/man/texi2pdf.1")" ".so man1/texi2dvi.1" "the text of man/texi2pdf.1"
eq "$(cat "$SRC/man/pdftexi2dvi.1")" ".so man1/texi2dvi.1" "the text of man/pdftexi2dvi.1"
mkdir -p "$K/man/man1" "$K/man/man5"
for p in info.1 install-info.1 makeinfo.1 texindex.1 texi2dvi.1 pod2texi.1; do
  cp "$K/man/$p" "$K/man/man1/$p"
done
cp "$K/man/makeinfo.1" "$K/man/man1/texi2any.1"
cp "$K/man/texi2dvi.1" "$K/man/man1/texi2pdf.1"
cp "$K/man/texi2dvi.1" "$K/man/man1/pdftexi2dvi.1"
cp "$K/man/info.5" "$K/man/man5/info.5"
cp "$K/man/texinfo.5" "$K/man/man5/texinfo.5"
manpages "$K/man"

# 0g. The printf of the build, the directories configure and the linker
# look into (links to one archive each and to one header: /opt/ncurses/lib
# and /opt/libiconv/lib may hold a shared library beside the archive, and
# HP's ld prefers that), and the probe.
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
grep -v '^#define iconv' "$C99/hpuxc99.h" > "$K/hpuxc99-printf.h" ||
  { echo "FAIL: nothing of $C99/hpuxc99.h is left"; exit 1; }
eq "$(grep -c '^#define ' "$K/hpuxc99-printf.h" || true)" "8" "defines in hpuxc99-printf.h"
eq "$(grep -c 'inttypes' "$K/hpuxc99-printf.h" || true)" "0" "lines of hpuxc99-printf.h that name inttypes.h"
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncursesw.a"
ln -s "$ICONV/lib/libiconv.a" "$K/iconv/lib/libiconv.a"
ln -s "$ICONV/include/iconv.h" "$K/iconv/include/iconv.h"
echo "archives: $NC/lib/libncursesw.a $ICONV/lib/libiconv.a"
BCPP="-include $K/hpuxc99-printf.h -D_LARGEFILE_SOURCE -D_PSTAT64"
# texinfo-probe.c with the flags of the build, linked in the order the
# build links info: the terminal library, libiconv, then LIBS.
"$CC" -O2 $BCPP -I"$K/iconv/include" -o "$T/probe" "$R/texinfo-probe.c" \
  -L"$C99" -L"$K/nc/lib" -L"$K/iconv/lib" -lncursesw -liconv -lhpuxc99 > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: texinfo-probe.c did not compile and link with the flags of the build."
  echo "FAIL: (it defines BC, UP, PC and ospeed the way info/terminal.c does; libncursesw.a has them too)"
  exit 1
}
cat "$T/probe.err"
rc=0
"$PERL" "$RUN" file 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" "$T" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
cat > "$T/probe.want" << 'EOF'
probe: snprintf(small, 4, "abcdefgh") = 8 [abc]
probe: snprintf "%zu nodes" = 7 [4 nodes]
probe: TIOCGWINSZ is defined after <termios.h> and <sys/ioctl.h>
probe: tgetent(vt100) = 1
probe: vt100 has cm, ce, cl and up: 1
probe: tputs(tgoto(cm, 5, 10)) wrote: 1b 5b 31 31 3b 36 48
probe: read() waiting, SIGWINCH with a handler set without SA_RESTART: -1, EINTR, handler ran 1 time(s)
probe: select() with 0.2 s and nothing to read: 0
probe: select() with three bytes to read: 1
probe: locale C: nl_langinfo(CODESET) = roman8
probe: locale C: utf-8 63 61 66 c3 a9 becomes: 63 61 66 c5 (0, 0 left)
probe: locale C: iconv() with a null input pointer: 0
probe: locale C.utf8: nl_langinfo(CODESET) = utf8
probe: mkstemp, write and rename onto the old file: the file says new
probe: done
EOF
"$PERL" -e 'open my $g, "<", $ARGV[0] or die "no $ARGV[0]\n"; my %got = map { chomp; ($_ => 1) } <$g>; open my $w, "<", $ARGV[1] or die "no $ARGV[1]\n"; my $bad = 0; while (<$w>) { chomp; next if $got{$_}; print "the probe did not print [$_]\n"; $bad = 1 } exit $bad' "$T/probe.out" "$T/probe.want" ||
  { echo "FAIL: this host does not answer texinfo-probe.c the way the recipe was written for"; exit 1; }
eq "$rc" "0" "exit status of the probe"

# 0h. The files of the tests. Every text in them is fixed.
cat > "$T/smoke.texi" << 'EOF'
\input texinfo
@setfilename smoke.info
@documentencoding UTF-8
@settitle Depot Test Manual
@dircategory Depot tests
@direntry
* Smoke: (smoke).               The manual of the texinfo recipe.
@end direntry

@node Top
@top Depot Test Manual

This manual is written by the smoke test.

@menu
* First Chapter::       The first one.
* Second Chapter::      The second one.
* Concept Index::       The index.
@end menu

@node First Chapter
@chapter First Chapter
@cindex sample entry

@xref{Second Chapter}, for caf@'e.

@node Second Chapter
@chapter Second Chapter

Text of the second chapter.

@node Concept Index
@unnumbered Concept Index

@printindex cp

@bye
EOF
# The unknown command is in line 6.
cat > "$T/broken-input-file.texi" << 'EOF'
\input texinfo
@settitle Broken
@node Top
@top Broken

Text with @nosuchcommand here.
@bye
EOF
cat > "$T/german-language.texi" << 'EOF'
\input texinfo
@documentencoding UTF-8
@documentlanguage de
@settitle Sprache
@node Top
@top Sprache

@menu
* Zusatz::
@end menu

@node Zusatz
@appendix Zusatz

Text.
@bye
EOF
cat > "$T/depot-pod-input.pod" << 'EOF'
=head1 Depot heading

Plain text of the test.

=cut
EOF
# The cross reference line of the node First Chapter as info writes it, in
# UTF-8 and in roman8.
"$PERL" -e 'print "*Note Second Chapter::, for caf\xc3\xa9.\n"' > "$T/cafe-utf8.want"
"$PERL" -e 'print "*Note Second Chapter::, for caf\xc5.\n"' > "$T/cafe-roman8.want"
# The dir file install-info makes when there is none (install-info.c,
# ensure_dirfile_exists), with the entry of the test manual under its
# category, and the same after --delete.
"$PERL" -e 'print "This is the file .../info/dir, which contains the\n",
  "topmost node of the Info hierarchy, called (dir)Top.\n",
  "The first time you invoke Info you start off looking at this node.\n",
  "\x1f\n", "File: dir,\tNode: Top\tThis is the top of the INFO tree\n", "\n",
  "  This (the Directory node) gives a menu of major topics.\n",
  "  Typing \"q\" exits, \"H\" lists all Info commands, \"d\" returns here,\n",
  "  \"h\" gives a primer for first-timers,\n",
  "  \"mEmacs<Return>\" visits the Emacs manual, etc.\n", "\n",
  "  In Emacs, you can click mouse button 2 on a menu item or cross reference\n",
  "  to select it.\n", "\n", "* Menu:\n", "\n";
print "Depot tests\n", "* Smoke: (smoke).               The manual of the texinfo recipe.\n" if $ARGV[0] eq "added";' added > "$T/dir-added.want"
"$PERL" -e 'print "This is the file .../info/dir, which contains the\n",
  "topmost node of the Info hierarchy, called (dir)Top.\n",
  "The first time you invoke Info you start off looking at this node.\n",
  "\x1f\n", "File: dir,\tNode: Top\tThis is the top of the INFO tree\n", "\n",
  "  This (the Directory node) gives a menu of major topics.\n",
  "  Typing \"q\" exits, \"H\" lists all Info commands, \"d\" returns here,\n",
  "  \"h\" gives a primer for first-timers,\n",
  "  \"mEmacs<Return>\" visits the Emacs manual, etc.\n", "\n",
  "  In Emacs, you can click mouse button 2 on a menu item or cross reference\n",
  "  to select it.\n", "\n", "* Menu:\n", "\n";
print "Depot tests\n", "* Smoke: (smoke).               The manual of the texinfo recipe.\n" if $ARGV[0] eq "added";' deleted > "$T/dir-deleted.want"
eq "$(wc -l < "$T/dir-added.want" | tr -d ' ')" "18" "lines of dir-added.want"
eq "$(wc -l < "$T/dir-deleted.want" | tr -d ' ')" "16" "lines of dir-deleted.want"
# The stand-in for man: it writes down its arguments and finds no page.
printf '%s\n' '#!/usr/bin/sh' "echo \"\$*\" >> $T/man-calls.txt" 'exit 1' > "$T/bin/man"
chmod 755 "$T/bin/man"

# ---------------------------------------------------------------------
# configure.
cd "$SRC"
# The generated files of the archive: the same after make as before it.
SHIPPED="configure aclocal.m4 Makefile.in tta/configure tta/Makefile.in
 man/info.1 man/install-info.1 man/makeinfo.1 man/texindex.1 man/texi2dvi.1
 man/pod2texi.1 texindex/texindex.awk doc/pod2texi.texi
 doc/html_default_commands_args.texi doc/tta_api/texi2any_internals.texi
 tta/perl/Texinfo/Commands.pm tta/perl/Texinfo/Options.pm
 tta/perl/Texinfo/HTMLData.pm tta/perl/Texinfo/HTMLDataCSS.pm"
cksum $SHIPPED po_document/*.gmo > "$K/shipped-before.sum" ||
  { echo "FAIL: cksum of the generated files of the archive"; exit 1; }
eq "$(wc -l < "$K/shipped-before.sum" | tr -d ' ')" "40" "generated files of the archive (19 and 21 .gmo)"
echo "== configure: $(date)"
# Every setting is an argument, so that the configure of tta, which the
# top one starts, gets the same ones.
#   --disable-perl-api-texi-build   no rule that makes doc/pod2texi.texi and
#       doc/tta_api/texi2any_internals.texi again with pod2texi
#   --disable-t2a-tests, --disable-pod-simple-texinfo-tests, --disable-ptys-tests
#       the test suites are not run here, and configure does not go and
#       look for Test::More, Data::Compare, Test::Deep or posix_openpt()
#   AWK   gawk, for config.status: HP's awk stops at an input line of more
#       than 3,000 bytes. (make gets AWK=$TIAWK below for the one file that
#       keeps the name, info's hook script.)
#   ac_cv_path_TI_AWK   the awk the texindex script names
#   LDFLAGS   -L of the one terminal library: configure tries tinfo,
#       tinfow, ncurses, ncursesw, curses, ... in that order and takes the
#       first that has tgetent; neither /usr/lib nor $K/nc/lib has one of
#       the first three.
./configure --prefix="$PREFIX" --disable-nls --disable-perl-xs \
  --with-external-Unicode-EastAsianWidth=no --with-external-Text-Unidecode=no \
  --with-external-libintl-perl=no --disable-perl-api-texi-build \
  --disable-install-warnings --disable-ptys-tests --disable-t2a-tests \
  --disable-pod-simple-texinfo-tests --with-libiconv-prefix="$K/iconv" \
  CC="$CC" CFLAGS="-O2" CPPFLAGS="$BCPP" \
  LDFLAGS="-L$C99 -L$K/nc/lib" LIBS="-lhpuxc99" \
  PERL="$PERL" AWK="$GAWK" ac_cv_path_TI_AWK="$TIAWK" \
  gl_cv_func_snprintf_retval_c99=no > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
tail -n 15 configure.out
grep 'WARNING' configure.out || true
# What configure decided.
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|PERL|AWK|USE_NLS|LIBICONV|LIBINTL|TERMLIBS|native_tools) =' Makefile || true
grep -E 'HAVE_ICONV|ICONV_CONST|HAVE_TERMCAP_H|HAVE_NCURSES_TERMCAP_H|HAVE_TERMIOS_H|HAVE_SYS_IOCTL_H|HAVE_SIGACTION|HAVE_SIGPROCMASK|HAVE_LANGINFO_CODESET|HAVE_MBRTOWC|HAVE_WCWIDTH|HAVE_POSIX_OPENPT|ENABLE_NLS' config.h || true
eq "$(grep -c '^TERMLIBS = *-lncursesw *$' info/Makefile || true)" "1" "TERMLIBS = -lncursesw in info/Makefile"
eq "$(grep -c '^#define HAVE_ICONV 1' config.h || true)" "1" "HAVE_ICONV in config.h"
eq "$(grep -c '^#define HAVE_TERMCAP_H' config.h || true)" "0" "HAVE_TERMCAP_H in config.h (info declares the termcap calls itself)"
eq "$(grep -c '^#define HAVE_NCURSES_TERMCAP_H' config.h || true)" "0" "HAVE_NCURSES_TERMCAP_H in config.h"
eq "$(grep -c '^#define HAVE_TERMIOS_H 1' config.h || true)" "1" "HAVE_TERMIOS_H in config.h"
eq "$(grep -c '^#define HAVE_SIGACTION 1' config.h || true)" "1" "HAVE_SIGACTION in config.h"
eq "$(grep -c '^#define ENABLE_NLS' config.h || true)" "0" "ENABLE_NLS in config.h"
eq "$(grep -c '^USE_NLS = no$' Makefile || true)" "1" "USE_NLS = no in Makefile"
eq "$(grep -c "^PERL = $PERL\$" Makefile || true)" "1" "PERL = $PERL in Makefile"
eq "$(grep -c "^TI_AWK = $TIAWK\$" texindex/Makefile || true)" "1" "TI_AWK = $TIAWK in texindex/Makefile"
# A conditional that is off leaves its lines in the Makefile as comments.
eq "$(grep -c '^#\$(srcdir)/pod2texi\.texi: ' doc/Makefile || true)" "1" "the rule for pod2texi.texi is a comment in doc/Makefile"
eq "$(grep -c '^\$(srcdir)/pod2texi\.texi: ' doc/Makefile || true)" "0" "rules for pod2texi.texi in doc/Makefile"
eq "$(grep -c '^#BUILT_SOURCES = texi2any_internals\.texi' doc/tta_api/Makefile || true)" "1" "BUILT_SOURCES is a comment in doc/tta_api/Makefile"
eq "$(grep -c '^BUILT_SOURCES' doc/tta_api/Makefile || true)" "0" "BUILT_SOURCES in doc/tta_api/Makefile"
eq "$(grep -c '^#check_PROGRAMS = pseudotty' info/Makefile || true)" "1" "the pseudo terminal program is a comment in info/Makefile"
grep -E '^(enable_xs|USE_EXTERNAL_[A-Z_]*|use_shared_txi_libraries|SUBDIRS) =' tta/Makefile tta/perl/Makefile || true
eq "$(grep -c '^enable_xs = no$' tta/perl/Makefile || true)" "1" "enable_xs = no in tta/perl/Makefile"
eq "$(grep -c '^#am__append_1 = gnulib/lib' tta/Makefile || true)" "1" "the gnulib of tta is a comment in tta/Makefile (no C code there)"
eq "$(grep -c '^#am__append_2 = C' tta/Makefile || true)" "1" "the directory C is a comment in tta/Makefile (no library there)"

# mk <argument>...: make, with the commands shown and the awk that a
# generated script of the depot may name.
mk() {
  "$MAKE" V=1 AWK="$TIAWK" "$@"
}

# ---------------------------------------------------------------------
# tta: texi2any. No compile; the perl scripts get their paths, and the
# document strings are copied into tta/LocaleData.
echo "== make -C tta: $(date)"
mk -C tta > make-tta.out 2>&1 ||
  { tail -n 40 make-tta.out; echo "FAIL: make -C tta"; exit 1; }
tail -n 5 make-tta.out
for f in tta/perl/texi2any tta/perl/Texinfo/ModulePath.pm tta/LocaleData/de/LC_MESSAGES/texinfo_document.mo; do
  [ -f "$f" ] || { echo "FAIL: make -C tta left no $f"; exit 1; }
done
cmp tta/LocaleData/de/LC_MESSAGES/texinfo_document.mo po_document/de.gmo ||
  { echo "FAIL: tta/LocaleData/de/LC_MESSAGES/texinfo_document.mo is not po_document/de.gmo"; exit 1; }
eq "$(grep -c -E 'msgfmt|msgmerge' make-tta.out || true)" "0" "lines of make-tta.out that name msgfmt or msgmerge"
find tta \( -name '*.o' -o -name '*.lo' -o -name '*.la' -o -name '*.a' -o -name '*.sl' \) -print > "$K/tta-objects.list"
cat "$K/tta-objects.list"
eq "$(wc -l < "$K/tta-objects.list" | tr -d ' ')" "0" "object files and libraries under tta after make -C tta"

# The texi2any of the tree on the test manual, the way doc/Makefile starts
# it for the manuals of the release (TEXINFO_DEV_SOURCE and the two
# directories). Every expectation about what texi2any writes is tried here,
# an hour or more before the staged program exists.
echo "== texi2any of the build tree on the test manual: $(date)"
cd "$T"
t2atests texi2any TEXINFO_DEV_SOURCE=1 "t2a_srcdir=$SRC/tta" "t2a_builddir=$SRC/tta" "$PERL" "$SRC/tta/perl/texi2any"
echo "== texi2any of the build tree, done: $(date)"
podtest "pod2texi.pl 0.01" TEXINFO_DEV_SOURCE=1 "t2a_srcdir=$SRC/tta" "t2a_builddir=$SRC/tta" "$PERL" "$SRC/Pod-Simple-Texinfo/pod2texi.pl"
# For the manual read through "gzip -d".
/usr/contrib/bin/gzip -c "$T/smoke.info" > "$T/infodir/packed-manual.info.gz"
cd "$SRC"

# ---------------------------------------------------------------------
# The C programs: gnulib, info, install-info.
echo "== make -C gnulib/lib, info, install-info: $(date)"
mk -C gnulib/lib > make-gnulib.out 2>&1 ||
  { tail -n 40 make-gnulib.out; echo "FAIL: make -C gnulib/lib"; exit 1; }
mk -C info > make-info.out 2>&1 ||
  { tail -n 40 make-info.out; echo "FAIL: make -C info"; exit 1; }
mk -C install-info > make-install-info.out 2>&1 ||
  { tail -n 40 make-install-info.out; echo "FAIL: make -C install-info"; exit 1; }
echo "== the C programs are made: $(date)"
# What the compiler and ld said, for the log: a warning is no failure.
grep 'warning:' make-gnulib.out make-info.out make-install-info.out || true
echo "warnings: $(cat make-gnulib.out make-info.out make-install-info.out | grep -c 'warning:' || true)"
# A function called without a declaration that takes or returns more than
# an int or a pointer is a failure (tools/make-implicit.sh).
sh /sd/xfer/tools/make-implicit.sh make-gnulib.out make-info.out make-install-info.out
ncomp=$(cat make-gnulib.out make-info.out make-install-info.out | grep -c ' -c -o ' || true)
nhdr=$(cat make-gnulib.out make-info.out make-install-info.out | grep ' -c -o ' | grep -c 'hpuxc99-printf.h' || true)
echo "compiles: $ncomp, with the printf header: $nhdr"
if [ "$ncomp" -lt 40 ] || [ "$ncomp" != "$nhdr" ]; then
  echo "FAIL: $ncomp compile lines, $nhdr of them with -include hpuxc99-printf.h"
  exit 1
fi
for f in info/ginfo info/makedoc install-info/ginstall-info info/info-hooks-default/manual-not-found; do
  [ -x "$f" ] || { echo "FAIL: make left no $f"; exit 1; }
done
grep -E '(ginfo|ginstall-info)(\$\(EXEEXT\))? ' make-info.out make-install-info.out | grep -e ' -o ' || true
# The libraries info loads, for the log (the gate is depot-deps.sh below).
/usr/ccs/bin/odump -sllibloadlist info/ginfo || true
# No printf of the libc with a format it cannot print (gnulib's two files
# that call it on purpose are known to the gate).
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
eq "$(grep -c "^AWK=$TIAWK\$" info/info-hooks-default/manual-not-found || true)" "1" \
  "the line AWK=$TIAWK in info's hook script"

# The programs of the tree, before the long part.
echo "== info and install-info of the build tree: $(date)"
cd "$T"
infotests "$SRC/info/ginfo"
iitests "$SRC/install-info/ginstall-info"
hooktest "$SRC/info/info-hooks-default/manual-not-found"
infopane ia "$SRC/info/ginfo"
homecheck "after the tests of the build tree"
cd "$SRC"

# ---------------------------------------------------------------------
# The four manuals of the release. doc/Makefile and doc/tta_api/Makefile
# would make them with
#   $(MAKEINFO) $(AM_MAKEINFOFLAGS) $(MAKEINFOFLAGS) -I $(srcdir) -o $@ $<
# inside automake's rule, which keeps the old files in a directory and
# removes it with "rm -rf". The same command is run here, without that
# rule, through texinfo-run.pl; make then finds the files newer than their
# sources. One difference: doc/tta_api names tta/perl/texi2any.pl, whose
# version is "7.3+nc" (not configured), and this recipe starts
# tta/perl/texi2any for all four, so that every first line says 7.3.
# The limit of each run is three hours: the converter is perl, and
# texinfo.texi has 885,000 bytes.
buildinfo() {
  bi_dir=$1
  bi_name=$2
  shift 2
  echo "== $bi_name.info: $(date)"
  rc=0
  "$PERL" "$RUN" file 10800 "$SRC/$bi_dir" "$T/home" "PATH=$TPATH" \
    TEXINFO_DEV_SOURCE=1 "t2a_srcdir=$SRC/tta" "t2a_builddir=$SRC/tta" \
    "$PERL" "$SRC/tta/perl/texi2any" -c INFO_SPECIAL_CHARS_WARNING=0 "$@" \
    -I . -o "$bi_name.info" "$bi_name.texi" > "$K/$bi_name.out" 2> "$K/$bi_name.err" || rc=$?
  head -n 40 "$K/$bi_name.out" "$K/$bi_name.err"
  if [ "$rc" != 0 ]; then
    echo "FAIL: texi2any ended with $rc for $bi_dir/$bi_name.texi (124: the limit of three hours; a perl that says \"Out of memory!\": the data segment limit printed at the top of this log)"
    exit 1
  fi
  [ -f "$SRC/$bi_dir/$bi_name.info" ] || { echo "FAIL: no $bi_dir/$bi_name.info"; exit 1; }
  # Info.pm _info_header() fills this sentence as a paragraph, so with a
  # name as long as info-stnd it has two lines (the second run, queue job
  # 305, read one line and stopped here). The lines up to the first empty
  # one are put together.
  bi_first=$("$PERL" -e 'open my $h, "<", $ARGV[0] or die "$ARGV[0]: $!\n"; my @l; while (<$h>) { chomp; last if $_ eq "" || @l == 4; push @l, $_ } print join(" ", @l)' "$SRC/$bi_dir/$bi_name.info") || bi_first=
  eq "$bi_first" \
    "This is $bi_name.info, produced by texi2any version $VER from $bi_name.texi." \
    "first paragraph of $bi_dir/$bi_name.info"
}
# The small ones first: should the largest be too much for this host, the
# log has the times of the other three.
buildinfo doc info-stnd
buildinfo doc texi2any_api
buildinfo doc/tta_api texi2any_internals -c TREE_TRANSFORMATIONS=complete_tree_nodes_menus
buildinfo doc texinfo
echo "== the manuals are made: $(date)"
ls -l doc/*.info* doc/tta_api/*.info*
homecheck "after the four manuals"

# ---------------------------------------------------------------------
# make. First what it would do: no recursive delete, no texi2any (the
# variable MAKEINFO of the two doc directories begins with
# TEXINFO_DEV_SOURCE, and so does the rule for makeinfo.1), no help2man or
# pod2man for a manual page, no msgfmt, no autotool, no TeX: nothing of
# what this host does not have or this build must not start.
echo "== make -n: $(date)"
mk -n > make-n.out 2>&1 ||
  { tail -n 40 make-n.out; echo "FAIL: make -n"; exit 1; }
echo "lines of make -n: $(wc -l < make-n.out | tr -d ' ')"
"$PERL" -ne 'BEGIN { $bad = 0 }
if (/\brm\s+-[A-Za-z]*[rR]/ || /TEXINFO_DEV_SOURCE/ || /Updating man page/ ||
    m{(?:^|[\s;&|(/\x27"`])(?:help2man|pod2man|msgfmt|msgmerge|xgettext|jrtangle|jrweave|autoconf|autoheader|autom4te|(?:automake|aclocal)(?:-[0-9.]+)?)(?:[\s\x27"]|$)} ||
    m{(?:^|[\s;&|(/])(?:texi2dvi|texi2pdf|pdftex|tex|dvips|ps2pdf)\s+\S}) {
    chomp; print "make -n, line $.: ", substr($_, 0, 300), "\n"; $bad = 1;
}
END { exit $bad }' make-n.out ||
  { echo "FAIL: make would run a recursive delete, texi2any or a program this host does not have (the lines above)"; exit 1; }
echo "== make: $(date)"
mk > make.out 2>&1 ||
  { tail -n 40 make.out; echo "FAIL: make"; exit 1; }
echo "== make done: $(date)"
tail -n 3 make.out
grep 'warning:' make.out || true
sh /sd/xfer/tools/make-implicit.sh make.out
# The four makes above ran before "make -n" was read: their logs are
# searched with this one.
MKLOGS="make-tta.out make-gnulib.out make-info.out make-install-info.out make.out"
eq "$(cat $MKLOGS | grep -c -E 'rm +-[A-Za-z]*[rR]' || true)" "0" "recursive deletes in the five logs of make"
eq "$(cat $MKLOGS | grep -c 'TEXINFO_DEV_SOURCE' || true)" "0" "runs of texi2any in the five logs of make"
cksum $SHIPPED po_document/*.gmo > "$K/shipped-after.sum" ||
  { echo "FAIL: cksum of the generated files of the archive, after make"; exit 1; }
cmp "$K/shipped-before.sum" "$K/shipped-after.sum" || {
  echo "FAIL: make changed a generated file of the archive (< before, > after):"
  diff "$K/shipped-before.sum" "$K/shipped-after.sum" || true
  exit 1
}
find tta \( -name '*.o' -o -name '*.lo' -o -name '*.la' -o -name '*.a' -o -name '*.sl' \) -print > "$K/tta-objects.list"
cat "$K/tta-objects.list"
eq "$(wc -l < "$K/tta-objects.list" | tr -d ' ')" "0" "object files and libraries under tta after make (--disable-perl-xs)"
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
for f in tta/perl/texi2any Pod-Simple-Texinfo/pod2texi texindex/texindex; do
  [ -x "$f" ] || { echo "FAIL: make left no $f"; exit 1; }
done

# ---------------------------------------------------------------------
# The stage.
echo "== make install: $(date)"
# First what it would do: no recursive delete.
mk -n install DESTDIR="$STAGE" AM_UPDATE_INFO_DIR=no > install-n.out 2>&1 ||
  { tail -n 40 install-n.out; echo "FAIL: make -n install"; exit 1; }
grep -E 'rm +-[A-Za-z]*[rR]' install-n.out || true
eq "$(grep -c -E 'rm +-[A-Za-z]*[rR]' install-n.out || true)" "0" "recursive deletes make install would run"
mk install DESTDIR="$STAGE" AM_UPDATE_INFO_DIR=no > install.out 2>&1 ||
  { tail -n 40 install.out; echo "FAIL: make install"; exit 1; }
tail -n 5 install.out
hasnot install.out "install-info --info-dir" "make install ran install-info on a dir file"
eq "$(grep -c -E 'rm +-[A-Za-z]*[rR]' install.out || true)" "0" "recursive deletes in install.out"
# Nothing was written outside the stage: the prefix is still not there,
# and the stage holds opt/texinfo and nothing else.
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  ls -la "$PREFIX"
  echo "FAIL: $PREFIX exists after make install DESTDIR=$STAGE. Something of the install did not honour DESTDIR."
  exit 1
fi
eq "$(ls "$STAGE")" "opt" "what make install put into $STAGE"
eq "$(ls "$STAGE/opt")" "texinfo" "what make install put into $STAGE/opt"
ls -l "$P" "$P/bin"
for f in bin/texi2any bin/info bin/install-info bin/pod2texi bin/texindex \
    bin/texi2dvi bin/texi2pdf bin/pdftexi2dvi; do
  [ -f "$P/$f" ] && [ -x "$P/$f" ] && [ ! -h "$P/$f" ] ||
    { echo "FAIL: no program $P/$f"; exit 1; }
done
# makeinfo: the release's install hook makes the link and ignores a
# failure of ln.
[ -h "$P/bin/makeinfo" ] || { echo "FAIL: $P/bin/makeinfo is not a symbolic link"; exit 1; }
eq "$(ls -l "$P/bin/makeinfo" | awk '{ print $NF }')" "texi2any" "what the link bin/makeinfo points to"
for f in share/texi2any/Texinfo/Parser.pm share/texi2any/Texinfo/ModulePath.pm \
    share/texi2any/Texinfo/Convert/Info.pm share/texi2any/Texinfo/Convert/HTML.pm \
    share/texi2any/Texinfo/Translations.pm share/texi2any/load_txi_modules \
    share/texi2any/lib/libintl-perl/lib/Locale/Messages.pm \
    share/texi2any/lib/libintl-perl/lib/Locale/gettext_pp.pm \
    share/texi2any/lib/Unicode-EastAsianWidth/lib/Unicode/EastAsianWidth.pm \
    share/texi2any/lib/Text-Unidecode/lib/Text/Unidecode.pm \
    share/texi2any/Pod-Simple-Texinfo/Pod/Simple/Texinfo.pm \
    share/texinfo/texindex.awk share/texinfo/texinfo.dtd \
    share/texinfo/info-hooks/manual-not-found \
    share/texinfo/info-hooks/gnu-manuals-locations.dat \
    share/info/texinfo.info share/info/info-stnd.info \
    share/info/texi2any_api.info share/info/texi2any_internals.info \
    share/man/man1/info.1 share/man/man1/install-info.1 \
    share/man/man1/makeinfo.1 share/man/man1/texi2any.1 \
    share/man/man1/texindex.1 share/man/man1/texi2dvi.1 \
    share/man/man1/texi2pdf.1 share/man/man1/pdftexi2dvi.1 \
    share/man/man1/pod2texi.1 share/man/man5/info.5 share/man/man5/texinfo.5; do
  [ -f "$P/$f" ] || { echo "FAIL: make install left no $P/$f"; exit 1; }
done
# Every part of a manual that texi2any split is in the stage.
for f in doc/*.info* doc/tta_api/*.info*; do
  b=${f##*/}
  cmp "$f" "$P/share/info/$b" || { echo "FAIL: $P/share/info/$b is not $f"; exit 1; }
done
# No dir file yet: the recipe makes it below, and nothing else did.
if [ -e "$P/share/info/dir" ]; then
  echo "FAIL: make install made $P/share/info/dir"
  exit 1
fi

# The converter is the pure perl one, with the libraries of the release.
has "$P/share/texi2any/Texinfo/ModulePath.pm" "our \$enable_xs = 'no';" "enable_xs in the staged ModulePath.pm"
# Three tests "if ('<answer>' ne 'yes')" decide whether a library of the
# release is used. (For libintl-perl the answer is empty in this release:
# the Makefile substitutes USE_EXTERNAL_LIBINTL and configure sets
# USE_EXTERNAL_LIBINTL_PERL. Empty is not yes.)
grep -n "' ne 'yes'" "$P/share/texi2any/Texinfo/ModulePath.pm" || true
eq "$(grep -c "' ne 'yes'" "$P/share/texi2any/Texinfo/ModulePath.pm" || true)" "3" \
  "tests for an external library in the staged ModulePath.pm"
eq "$(grep -c "'yes' ne 'yes'" "$P/share/texi2any/Texinfo/ModulePath.pm" || true)" "0" \
  "of them that say an external library is used"
# The first lines, and the paths compiled into the scripts.
eq "$(head -n 1 "$P/bin/texi2any")" "#! $PERL" "first line of bin/texi2any"
eq "$(head -n 1 "$P/bin/pod2texi")" "#! $PERL" "first line of bin/pod2texi"
eq "$(head -n 1 "$P/share/texi2any/load_txi_modules")" "#! $PERL" "first line of share/texi2any/load_txi_modules"
eq "$(head -n 1 "$P/bin/texindex")" "#!/bin/sh" "first line of bin/texindex"
eq "$(head -n 1 "$P/bin/texi2dvi")" "#! /bin/sh" "first line of bin/texi2dvi"
eq "$(head -n 1 "$P/bin/texi2pdf")" "#!/bin/sh" "first line of bin/texi2pdf"
eq "$(head -n 1 "$P/bin/pdftexi2dvi")" "#!/bin/sh" "first line of bin/pdftexi2dvi"
eq "$(head -n 1 "$P/share/texinfo/info-hooks/manual-not-found")" "#!/bin/sh" "first line of the hook script"
grep -n "$PREFIX" "$P/bin/texi2any" "$P/bin/pod2texi" "$P/bin/texindex" \
  "$P/bin/texi2dvi" "$P/bin/texi2pdf" "$P/bin/pdftexi2dvi" \
  "$P/share/texinfo/info-hooks/manual-not-found" || true
has "$P/bin/texi2any" "'$PREFIX/share'" "the data directory in bin/texi2any"
has "$P/bin/texi2any" "'$PREFIX/etc'" "the configuration directory in bin/texi2any"
eq "$(nlines "$P/bin/texi2any" 'find_encoding\(.hp-.\.\$langinfo_locale_encoding\)')" "1" \
  "lines of bin/texi2any that ask Encode for the hp- name (texinfo-locale-codeset.patch)"
has "$P/bin/pod2texi" "'$PREFIX/share'" "the data directory in bin/pod2texi"
hasline "$P/bin/texindex" "  awk_binary=\"$TIAWK\"" "the awk in bin/texindex"
hasline "$P/bin/texindex" "  pkgdatadir_configured=\"$PREFIX/share/texinfo\"" "the data directory in bin/texindex"
hasline "$P/share/texinfo/info-hooks/manual-not-found" "AWK=$TIAWK" "the awk in the hook script"
cmp util/texi2dvi "$P/bin/texi2dvi" || { echo "FAIL: bin/texi2dvi is not util/texi2dvi of the archive"; exit 1; }
# The directories compiled into info and install-info, for the log.
strings -a "$P/bin/info" | grep '^/opt/' || true

# The manual pages: the ones step 0f made and formatted.
eq "$(cat "$P/share/man/man1/texi2any.1")" ".so man1/makeinfo.1" "the staged texi2any.1 before it is replaced"
for p in info.1 install-info.1 makeinfo.1 texi2any.1 texindex.1 texi2dvi.1 \
    texi2pdf.1 pdftexi2dvi.1 pod2texi.1; do
  cp "$K/man/man1/$p" "$P/share/man/man1/$p"
done
for p in info.5 texinfo.5; do
  cp "$K/man/man5/$p" "$P/share/man/man5/$p"
done
ls "$P/share/man/man1" "$P/share/man/man5"
eq "$(ls "$P/share/man/man1" | wc -l | tr -d ' ')" "9" "pages in share/man/man1"
eq "$(ls "$P/share/man/man5" | wc -l | tr -d ' ')" "2" "pages in share/man/man5"

# The document strings. "make install" leaves them out when NLS is off.
for l in ca cs de eo es fi fr hr hu it ka nb nl pl pt pt_BR ro sk sr sv uk; do
  if [ -f "$P/share/locale/$l/LC_MESSAGES/texinfo_document.mo" ]; then
    echo "share/locale/$l/LC_MESSAGES/texinfo_document.mo: installed by make install"
  else
    mkdir -p "$P/share/locale/$l/LC_MESSAGES"
    cp "po_document/$l.gmo" "$P/share/locale/$l/LC_MESSAGES/texinfo_document.mo"
  fi
  cmp "po_document/$l.gmo" "$P/share/locale/$l/LC_MESSAGES/texinfo_document.mo" ||
    { echo "FAIL: the staged texinfo_document.mo of $l is not po_document/$l.gmo"; exit 1; }
done
eq "$(ls po_document/*.gmo | wc -l | tr -d ' ')" "21" "languages in po_document"

# The dir file of the depot, made by the staged install-info from the four
# staged manuals. It is a file inside the stage; no other dir file is
# touched.
cd "$T"
for m in texinfo info-stnd texi2any_api texi2any_internals; do
  rn 120 "$T" mkd "$P/bin/install-info" --dir-file="$P/share/info/dir" --info-file="$P/share/info/$m.info"
  both mkd
  ok "install-info of $m.info into the staged dir file" mkd
done
cd "$SRC"
cat "$P/share/info/dir"
hasline "$P/share/info/dir" "Texinfo documentation system" "the category in the staged dir file"
hasline "$P/share/info/dir" "* Texinfo: (texinfo).           The GNU documentation format." "the entry of the Texinfo manual"
# install-info puts the description at column 33, on the same line when
# the entry ends before it and on the next line when it does not (the
# third run, queue job 307, wanted both on one line and stopped here; the
# entry of the info manual is 32 characters long, so it is of the second
# kind too). direntry takes either.
direntry() {
  "$PERL" -e 'my ($f, $e, $d) = @ARGV; open my $h, "<", $f or die "direntry: $f: $!\n"; my @l = <$h>; chomp @l; for my $i (0 .. $#l) { next if index($l[$i], $e) != 0; my $r = substr($l[$i], length $e); $r =~ s/^\s+//; my $n = $i < $#l ? $l[$i + 1] : ""; $n =~ s/^\s+//; exit 0 if $r eq $d || ($r eq "" && $n eq $d); } exit 1' "$1" "$2" "$3" || {
    echo "SMOKE FAIL: $4: no entry [$2] with the description [$3] in $1"
    exit 1
  }
}
direntry "$P/share/info/dir" "* install-info: (texinfo)Invoking install-info." "Update info/dir entries." "the entry of install-info"
direntry "$P/share/info/dir" "* info stand-alone: (info-stnd)." "Read Info documents without Emacs." "the entry of the info manual"
direntry "$P/share/info/dir" "* Texinfo: (texinfo)." "The GNU documentation format." "the entry of the Texinfo manual, read by direntry"
has "$P/share/info/dir" "* texi2any customization: (texi2any_api)." "the entry of texi2any_api"
has "$P/share/info/dir" "* texi2any modules: (texi2any_internals)." "the entry of texi2any_internals"
echo "entries in the staged dir file: $(grep -c '^\* ' "$P/share/info/dir" || true)"
ls -la "$P/share/info"

mkdir -p "$P/share/doc/texinfo"
for f in COPYING README NEWS AUTHORS; do
  cp "$f" "$P/share/doc/texinfo/$f"
done
# The one change to the source goes with the programs.
cp "$R/texinfo-locale-codeset.patch" "$P/share/doc/texinfo/locale-codeset.patch"
cat > "$P/share/doc/texinfo/README.hpux" << EOF
GNU Texinfo $VER for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from https://ftp.gnu.org/gnu/texinfo/texinfo-$VER.tar.xz
by recipes/texinfo/build.sh of the hpux-depots repository.

Programs

  /opt/texinfo/bin has them; /usr/local/bin has links to the first six.

  info          reads Info manuals
  install-info  adds and removes the entries of a "dir" file
  texi2any      converts Texinfo to Info, plain text, HTML, DocBook, LaTeX,
                EPUB and XML
  makeinfo      a link to texi2any
  pod2texi      converts Pod to Texinfo
  texindex      sorts the index files TeX writes
  texi2dvi, texi2pdf, pdftexi2dvi
                not linked into /usr/local/bin. They start tex and pdftex,
                and no depot of this repository has TeX. texinfo.tex is
                not installed either.

What it needs at run time

  perl      texi2any, makeinfo and pod2texi start /opt/perl/bin/perl (the
            perl depot). The converter is the pure perl one, without the
            XS modules, and brings its own libintl-perl, Text::Unidecode
            and Unicode::EastAsianWidth under /opt/texinfo/share/texi2any.
            It is slow on this hardware: the build log of the recipe
            has the times of its four manuals.
  terminfo  info has ncurses 6.6 linked in and reads the description of
            \$TERM from /opt/ncurses/share/terminfo (the ncurses depot), or
            from \$TERMINFO.
  awk       texindex runs $TIAWK on
            /opt/texinfo/share/texinfo/texindex.awk. TEXINDEX_AWK names
            another awk.
  locale    for the words texi2any writes itself in the language of a
            document (@documentlanguage de: "Anhang" in front of an
            appendix number) it switches LC_MESSAGES to a locale that is
            not C. It tries the names en_US.UTF-8 and en_US, and when the
            system takes neither it starts "locale -a" once and uses the
            first name there that is not C, POSIX or C.<codeset> and that
            the system takes. The strings are in
            /opt/texinfo/share/locale/<ll>/LC_MESSAGES/texinfo_document.mo
            for 21 languages. The messages of the programs are English.

info and install-info load the libc and nothing else: ncursesw and GNU
libiconv are linked in statically.

Where info looks for manuals

  1. the directories of INFOPATH, when it is set
  2. /opt/texinfo/share/info, always
  3. when INFOPATH is not set, or ends in a colon: for every directory D
     of PATH the directory D/../share/info, or else D/../info, when it
     exists; then /usr/local/info, /usr/info, /usr/local/lib/info,
     /usr/lib/info, /usr/share/info, /usr/local/share/info and some more
     of that kind, and the current directory.

  So "info autoconf" finds /opt/autoconf/share/info/autoconf.info when
  /opt/autoconf/bin is in PATH. A depot that is only reached through its
  links in /usr/local/bin is not found that way: name its directory,

      INFOPATH=/opt/autoconf/share/info:/opt/gm4/share/info:
      export INFOPATH

  (the colon at the end keeps rule 3), or name the file:

      info -f /opt/gm4/share/info/m4.info

  "info" without an argument shows the menu of every file named dir in
  those directories. This depot has one, /opt/texinfo/share/info/dir, with
  the four manuals of Texinfo: texinfo, info-stnd (the manual of info;
  "info info" shows it), texi2any_api and texi2any_internals. Another
  manual gets a line there with

      /opt/texinfo/bin/install-info /opt/gm4/share/info/m4.info \\
          /opt/texinfo/share/info/dir

  but info still has to find the file by rule 1, 2 or 3. Installing or
  removing this depot runs no install-info and changes no dir file.

  A UTF-8 manual is converted to the codeset of the locale. The C locale
  of HP-UX is roman8; a character it does not have is written in ASCII.
  For UTF-8 on the screen use a UTF-8 locale (LANG=en_US.utf8) and a
  terminal that shows it.

  Compressed manuals: info starts "gzip -d" for .gz, unxz for .xz, bunzip2
  for .bz2, uncompress for .Z, "lzip -d" for .lz, unlzma for .lzma and
  unzstd for .zst, by name. gzip is in /usr/contrib/bin on HP-UX.

  For a manual it does not find, info shows the manual page of that name
  when "man -w <name>" says there is one. It also has a script,
  /opt/texinfo/share/texinfo/info-hooks/manual-not-found, that prints the
  address of a GNU manual on the web; in this release info only finds the
  script when XDG_CONFIG_DIRS is set (to anything).

Files that texi2any, info and pod2texi read when they exist

  texi2any-config.pm   perl code that texi2any loads and runs, from: the
                       current directory, ./.texi2any,
                       \$XDG_CONFIG_HOME/texi2any or ~/.config/texi2any,
                       ~/.texi2any, /opt/texinfo/etc/xdg/texi2any,
                       /opt/texinfo/etc/texi2any, the directories of
                       \$XDG_CONFIG_DIRS, /opt/texinfo/share/texi2any.
                       The current directory is the first of them: do not
                       run texi2any, as root least of all, in a directory
                       where others can write.
  infokey              key bindings and variables of info: the first of
                       ~/.infokey, the file infokey in
                       \$XDG_CONFIG_HOME/texinfo or ~/.config/texinfo,
                       in /opt/texinfo/etc/xdg/texinfo and in the
                       directories of \$XDG_CONFIG_DIRS

None of these files is in the depot.

Changed against the release

  texi2any asks the locale for the name of its codeset and gives that
  name to perl's Encode module. The C locale of HP-UX answers roman8,
  which Encode has as hp-roman8, and the released texi2any ends with an
  error at a name Encode does not know. The texi2any of this depot takes
  the name with hp- in front when Encode has that one, and for a codeset
  Encode does not know at all it works without a locale encoding: its
  messages and the file names it is given are then bytes, as on a perl
  without I18N::Langinfo. The change, made for this depot in December
  2026, is the file locale-codeset.patch beside this one.

  The manual pages are the release's, rewritten for HP's nroff by
  tools/man-hpux.pl of the hpux-depots repository. Nothing else of the
  release is changed.

Manual pages

  info(1), install-info(1), texi2any(1), makeinfo(1), pod2texi(1),
  texindex(1), info(5) and texinfo(5) are linked into /usr/local/man;
  texi2dvi(1), texi2pdf(1) and pdftexi2dvi(1) are in
  /opt/texinfo/share/man/man1 only.

Not in this depot: the XS modules of texi2any, the translations of the
programs' messages, TeX, texinfo.tex.
EOF

# What the stage must not have.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" \
  "setuid or setgid files in the stage"
find "$STAGE" ! -type f ! -type d -print > "$K/stage-special.list"
cat "$K/stage-special.list"
eq "$(cat "$K/stage-special.list")" "$P/bin/makeinfo" "what is in the stage that is neither a file nor a directory"
# No file of the stage names the build directories.
# (tools/depot-buildpaths.pl: a plain search for "/build/" would stop at
# the names every program of gcc carries, as cscope's first run did.)
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }
# Pages that HP's nroff prints wrongly without a message.
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" || rc=$?
eq "$rc" "0" "exit status of man-scan.pl for the stage (1: a page is listed above, 2: it read no page)"

# ---------------------------------------------------------------------
# The smoke test of the staged programs. Nothing leaves the box: no
# program here opens a socket.
echo "== smoke test of the stage: $(date)"
cd "$T"

# 1. texi2any, and makeinfo. The staged texi2any finds no
# /opt/texinfo/share/texi2any (the recipe refused to start with one) and
# takes the modules beside itself, <bin>/../share/texi2any, and the
# document strings from <bin>/../share/locale.
t2atests texi2any "$P/bin/texi2any"
rn 900 "$T" mkv "$P/bin/makeinfo" --version
both mkv
ok "makeinfo --version" mkv
# Both names print "texi2any": the word is not taken from the name the
# program was started by (texi2any.pl, the option --version).
eq "$(head -n 1 "$T/mkv.out")" "texi2any (GNU texinfo) $VER" "first line of makeinfo --version"
rm -f "${T:?}/smoke.info"
rn 900 "$T" mki "$P/bin/makeinfo" --output="$T/smoke.info" "$T/smoke.texi"
both mki
ok "makeinfo to Info" mki
# Here the name does count: the first line of the file says makeinfo.
rn 120 "$T" ick "$PERL" "$R/texinfo-infocheck.pl" "$T/smoke.info" makeinfo
both ick
ok "texinfo-infocheck.pl on the smoke.info of makeinfo" ick
hasline "$T/ick.out" "infocheck: done" "the last line of texinfo-infocheck.pl"
hasline "$T/ick.out" "index-line=$N" "the line number of the index entry, the same as before"
/usr/contrib/bin/gzip -c "$T/smoke.info" > "$T/infodir/packed-manual.info.gz"

# 2. pod2texi.
podtest "pod2texi 0.01" "$P/bin/pod2texi"

# 3. texindex, the script, with the awk it names.
rn 120 "$T" tiv "$P/bin/texindex" --version
both tiv
ok "texindex --version" tiv
eq "$(head -n 1 "$T/tiv.out")" "texindex (GNU texinfo) $VER" "first line of texindex --version"
rn 120 "$T" tix "$P/bin/texindex" "$T/smoke-index-file.cp"
both tix
ok "texindex" tix
cmp "$T/smoke-index-file.cps" "$T/index-sorted.want" || {
  echo "SMOKE FAIL: texindex wrote (< made, > expected):"
  diff "$T/smoke-index-file.cps" "$T/index-sorted.want" || true
  exit 1
}

# 4. The scripts for TeX: read by HP's sh, and their version.
for f in texi2dvi texi2pdf pdftexi2dvi; do
  rn 60 "$T" td1 /usr/bin/sh -n "$P/bin/$f"
  both td1
  ok "sh -n bin/$f" td1
done
rn 120 "$T" td2 "$P/bin/texi2dvi" --version
both td2
ok "texi2dvi --version" td2
eq "$(head -n 1 "$T/td2.out")" "texi2dvi (GNU Texinfo $VER)" "first line of texi2dvi --version"
rn 120 "$T" td3 "$P/bin/texi2pdf" --version
both td3
ok "texi2pdf --version" td3
eq "$(head -n 1 "$T/td3.out")" "texi2pdf (GNU Texinfo $VER)" "first line of texi2pdf --version"

# 5. install-info and the hook script.
iitests "$P/bin/install-info"
hooktest "$P/share/texinfo/info-hooks/manual-not-found"

# 6. info without a terminal: the test manual, then the manuals and the
# dir file of the stage.
infotests "$P/bin/info"
rn 120 "$T" inw "INFOPATH=$P/share/info" "$P/bin/info" --where --file texinfo
both inw
ok "info --where --file texinfo" inw
hasline "$T/inw.out" "$P/share/info/texinfo.info" "the file info finds for texinfo"
# By its entry in the dir file, into a manual that is split into parts.
rn 300 "$T" ind "INFOPATH=$P/share/info" "$P/bin/info" --output - install-info
show "$T/ind.err"
ok "info --output - install-info" ind
head -n 12 "$T/ind.out"
eq "$(head -n 1 "$T/ind.out" | cut -c 1-49)" "File: texinfo.info,  Node: Invoking install-info," \
  "the beginning of the node line for the dir entry install-info"
# The dir node.
rn 120 "$T" ino "INFOPATH=$P/share/info" "$P/bin/info" --output -
show "$T/ino.err"
ok "info --output -" ino
has "$T/ino.out" "* Texinfo: (texinfo)." "the entry of the Texinfo manual in the dir node info writes"
has "$T/ino.out" "* info stand-alone: (info-stnd)." "the entry of the info manual in the dir node info writes"

# 7. info on a terminal.
infopane ib "$P/bin/info"

# 8. Every installed manual page, formatted the way HP's man does it.
manpages "$P/share/man"

# 9. What the test left in its HOME, and then everything goes, by name.
homecheck "after the smoke test"
for n in cdn tim aw1 aw2 td1 td2 td3 t2v t2u t2i ick t2p t2h t2e t2g p2v p2t \
    inv in1 in2 in3 in4 in5 inw ind ino iiv ii1 ii2 hk1 hk2 mkd mkv mki \
    tiv tix; do
  rm -f "${T:?}/$n.out"
  rm -f "${T:?}/$n.err"
done
for f in env.out env.want env.sorted env.wanted screen.txt home.list \
    go-p0.sh go-ia.sh go-ib.sh ia.err ib.err \
    man.err man.txt man.body probe probe.err probe.out probe.want \
    smoke.texi broken-input-file.texi german-language.texi depot-pod-input.pod \
    smoke.info smoke.txt smoke.html broken-output.info german-language.txt \
    depot-pod-output.texi smoke-index-file.cp smoke-index-file.cps \
    index-sorted.want index-line.want cafe-utf8.want cafe-roman8.want \
    dir-added.want dir-deleted.want dir-file-of-the-test man-calls.txt \
    probe-directory-file tmux.sock; do
  rm -f "${T:?}/$f"
done
rm -f "${T:?}/infodir/packed-manual.info.gz"
rm -f "${T:?}/bin/man"
for f in sh_history .sh_history; do
  rm -f "${T:?}/home/$f"
done
gone "$T/infodir"
gone "$T/bin"
gone "$T/home"
cd /build/tmp
gone "$T"
echo "== smoke test passed: $(date)"
# swpackage and swlist keep files in the home of whoever runs them.
HOME=$HOME0
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi

# ---------------------------------------------------------------------
# The gates of every depot, and the depot.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh /sd/xfer/tools/depot-printf.sh "$P"
sh /sd/xfer/tools/depot-pread.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp "$R/texinfo.psf" "$PSF"
for cs in texinfo.configure texinfo.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/texinfo-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
# swpackage and swlist ran with the first HOME: the scratch directory of
# the test is not there again.
if [ -d "$T" ] || [ -h "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
if [ -e "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "FAIL: $PREFIX exists at the end of the build"
  exit 1
fi
cp /build/depots/texinfo-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/texinfo-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/texinfo-build.status
trap - EXIT
