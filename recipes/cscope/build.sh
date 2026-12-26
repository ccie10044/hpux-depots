#!/usr/bin/sh
# cscope 15.9 for HP-UX 11.11 (PA-RISC, 32-bit) with GCC 9.5.0, as the depot
# cscope-15.9-hppa-11.11.depot, installed under /opt/cscope.
#
# Source: https://downloads.sourceforge.net/project/cscope/cscope/v15.9/cscope-15.9.tar.gz
# sha256 c5505ae075a871a9cd8d9801859b0ff1c09782075df281c72c23e72115d9f159.
# SourceForge's file listing shows this sha256 (and the sha1 and md5 of the
# same file); the project signs nothing, so that is all there is to compare.
#
# Staged by the launching session: this file as
# /sd/xfer/recipes/build-cscope.sh, run.pl, probe.c and editor.sh as
# /sd/xfer/recipes/cscope-run.pl, cscope-probe.c and cscope-editor.sh, and
# cscope.psf, cscope.configure, cscope.unconfigure under their own names.
#
# Run twice on the build host, on 2026-12-26. Queue job 300 stopped after
# 9 seconds, before the compile: the recipe searched its probe for the
# string "/build/", and every program gcc links on that host has a few
# (the compiler's temporary file, the sources of libgcc, its own output
# name). tools/depot-buildpaths.pl makes that search now and knows those
# names. Job 303 built the depot: two minutes from the start to the end of
# swpackage, one compiler warning. The copy of the depot to /sd/out then
# waited 25 minutes on NFS (the network link of the host loses large
# frames); size and cksum of the two copies are equal.
#
# What was decided, and why (from reading the 15.9 source, before the
# first run):
#
# - The scanner. The archive ships both scanners as generated C: scanner.c
#   (from scanner.l, for AT&T lex) and fscanner.c (from fscanner.l, for
#   flex), both written by flex 2.6.4, and egrep.c and egrep.h, written by
#   Bison 3.0.4. configure picks the lex scanner when its LEX is the word
#   "lex" (configure.in: AM_CONDITIONAL(USING_LEX, test "x$LEX" = "xlex")),
#   and with HP's /usr/bin/lex in PATH and no flex that is what it would
#   find. fscanner.l says of itself "this scanner needs flex. It is not
#   usable with AT&T Lex", and it is the one every Linux build uses. So
#   configure gets LEX=: (line 5259 of configure then skips its lex tests,
#   line 5376 makes LEX "missing flex", and that is not "lex") and
#   YACC=false. Nothing is generated again: fscanner.c and egrep.c are
#   newer than fscanner.l and egrep.y in the archive, this recipe compares
#   the times before make, and a make that wanted flex or bison after all
#   would stop at "missing" and at "false". fscanner.l has "%option
#   noyywrap", so no lex library is linked (LEXLIB stays empty).
# - curses. --with-ncurses=<dir> is the one switch of configure that names
#   a place: it writes "-L<dir>/lib -lncurses" and "-I<dir>/include" into
#   the Makefile and makes the source include <ncurses.h>. Without it
#   configure looks for ncurses.h in /usr/include and /usr/local/include
#   and then takes HP's curses (-lcurses). <dir> here is a directory of
#   this recipe with two links: lib/libncurses.a to libncursesw.a of the
#   ncurses depot (ld would take libncursesw.sl from the depot's own lib
#   directory) and include/ncurses.h to its curses.h. cscope calls the
#   narrow functions only, which the wide library has too. The program
#   then loads libc and nothing of HP's curses; odump and depot-deps.sh
#   are asked.
# - getopt_long() from tools/hpux-getopt.c. main.c has two option parsers.
#   The one for a libc without getopt_long() ends with
#       field = *s - '0'; if (field > 8) { field = 8; }
#   so "-9 pattern" would search field 8 (files #including a file) and the
#   tenth field of this release, "Find assignments to this symbol", could
#   not be asked for in line mode. The getopt_long() parser has no such
#   line and is the one upstream's own builds run. With it, options end at
#   the first file name (the function of tools/hpux-getopt.c does not move
#   arguments), and "cscope -h" ends with status 1.
# - snprintf. acinclude.m4 tests for a C99 snprintf with a program that
#   GCC 7 and later answer at compile time (the printf call has constant
#   arguments), so configure would keep the libc function, which returns
#   -1 for a result that does not fit. The recipe sets the two cache
#   variables to "no"; configure then builds cscope's own src/snprintf.c
#   (rpl_snprintf, rpl_vsnprintf) and, because this libc has neither,
#   rpl_asprintf and rpl_vasprintf from the same file. No source file of
#   cscope has a %z, %j, %t or %ll format, so tools/hpuxc99.h is not used.
# - Nothing is patched. No mkdtemp, mkstemp, setenv, strlcpy, strtoll,
#   pread or select in the source; file names go into buffers of cscope's
#   own PATHLEN (250, constants.h), not of FILENAME_MAX or PATH_MAX. No
#   64-bit multiplication by a constant over 32 bits (tools/src-mul64.sh
#   lists none in src/*.c and src/*.h), so GCC 9.5 does not sit on a file
#   for that reason. The offsets of a cross-reference are long, 32 bits
#   here: a database ends at 2 GB, with or without _FILE_OFFSET_BITS=64.
# - A change of the window size: main.c has a handler for SIGWINCH that
#   puts KEY_RESIZE into the input, and command.c starts curses again for
#   it. Step 0h makes the same calls from the probe before the compile,
#   step 15 changes the size of cscope's own pane.
# - Temporary files: the directory $TMPDIR/cscope.<pid> (mode 700) with
#   cscope.1 and cscope.2, /tmp without TMPDIR, removed at the end and by
#   the handlers of HUP, INT, QUIT and TERM. The test gives every cscope a
#   TMPDIR of its own, looks at it after every group of runs (and during
#   one, step 16), and compares the cscope.<pid> names in /tmp and
#   /var/tmp from before with those after.
# - -k ("kernel mode") keeps /usr/include out: without it every header an
#   #include names and that directory has is scanned too, and the answers
#   would depend on the headers of the build host. Every cscope of the
#   test has -k; cscope-run.pl does not start one without it.
# - "make install" is not used: it would put contrib/ocs into bin. ocs is
#   a shell script for System V that keeps databases under $HOME/lib/cs
#   and /usr/local/lib/cs; it, cctree.vim and xcscope.el go into
#   share/doc/cscope/contrib as they are, not as programs, and README.hpux
#   says that nothing was run with them. webcscope (a CGI program with a C
#   helper and icons) is left out.
# - /usr/local/bin/cscope and /usr/local/man/man1/cscope.1 are the links,
#   under the plain name: Vim, Emacs' xcscope and cctree all start the
#   program "cscope". HP's own cscope, where a C bundle is installed, is
#   in /usr/ccs/bin and is not touched.
#
# The release has no tests: the three Makefile.am have no TESTS and no
# check target of their own, so "make check" builds and does nothing more.
#
# What cscope starts by name, read from the source and checked below where
# a check is possible:
#   sh        the SHELL variable or "sh" through PATH (main.c: #define SHELL
#             "sh"), for the sort of an inverted index, the ^ and | pipes
#             and "!". The Change field runs "sh" on a script of "ed"
#             commands (command.c: execute("sh", "sh", temp2, NULL)).
#   env sort  build.c: "env LC_ALL=C sort -T %s %s", tmpdir, temp1, for -q.
#             Step 0c runs that line on HP's sort before the compile and
#             step 2 builds a database with -q.
#   editor    CSCOPE_EDITOR, else VIEWER, else EDITOR, else "vi" (main.c),
#             as "editor +line file" (edit.c). Step 15 names a script that
#             writes down what it was given.
#
# The screen check runs in a pane of a tmux server of the recipe's own.
set -e
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
stopall() {
  "$TM" -S "/build/tmp/cscope-smoke-check.$$/tmux.sock" kill-server > /dev/null 2>&1 || true
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cscope-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=15.9
TARSUM=c5505ae075a871a9cd8d9801859b0ff1c09782075df281c72c23e72115d9f159
TARBALL=/sd/xfer/src/cscope-${VER}.tar.gz
SRC=/build/src/cscope-${VER}
STAGE=/build/pkg/cscope-${VER}
DEPOT=/build/depots/cscope-${VER}
PSF=/build/src/cscope.psf
PREFIX=/opt/cscope
P="$STAGE$PREFIX"
X="$P/bin/cscope"
# The getopt_long() library, the two links for --with-ncurses, the manual
# page as it is installed.
K=/build/src/cscope-compat
# Longer than 14 characters, like every file of the test: FILENAME_MAX is 14
# in HP's headers, and a program that believes it fails on such names.
T=/build/tmp/cscope-smoke-check.$$
# The sources of the test and the directory every cscope of the test runs in.
W="$T/sources-of-the-test"
# The cross-reference of the test; cscope puts .in and .po beside it.
DB="$T/cross-reference.db"
R=/sd/xfer/recipes
RUN="$R/cscope-run.pl"
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
# What a program of the test finds: sh, env, sort and nothing of a depot.
TPATH=/usr/bin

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
# cscope reads no file of its own prefix: no configuration file, nothing
# under /opt/cscope (the only paths in the source are /usr/include, /tmp,
# /etc/passwd for "~user" and /dev/null). What the staged program does read
# from an installed depot is the terminfo entry of TERM, through the ncurses
# linked into it. The screen check runs with TERM=vt100; that this entry
# is found is a line of the probe (step 0g).
if [ ! -d /opt/ncurses/share/terminfo ]; then
  echo "REFUSE: no /opt/ncurses/share/terminfo. Install the ncurses depot: the staged cscope reads the terminal description from there."
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GTAR" "$TM" /usr/contrib/bin/gzip \
    /usr/bin/env /usr/bin/sh /usr/bin/sort /usr/ccs/bin/nm \
    /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (tmux, gcc 9.5, gmake, perl and gtar are depots of this repository)"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find sort tr sed grep wc head tail strings; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" $R/cscope-probe.c $R/cscope-editor.sh \
    $R/cscope.psf $R/cscope.configure $R/cscope.unconfigure \
    /sd/xfer/tools/hpux-getopt.sh /sd/xfer/tools/hpux-getopt.c \
    /sd/xfer/tools/hpux-getopt.h /sd/xfer/tools/hpux-getopt-test.c \
    /sd/xfer/tools/hpux-getopt-test.args /sd/xfer/tools/hpux-getopt-test.want \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-body.pl \
    /sd/xfer/tools/man-scan.pl /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-buildpaths.pl \
    "$NC/lib/libncursesw.a" "$NC/include/curses.h" "$NC/include/term.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest is the ncurses depot)"
    exit 1
  fi
done
"$PERL" -c "$RUN"

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "1020301538 613948" \
  "cksum and size of cscope-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of cscope-${VER}.tar.gz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T/home" "$W" "$K/man" "$K/nc/lib" "$K/nc/include"
# The compiler's temporary files stay under /build.
TMPDIR0=${TMPDIR:-}
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure configure.in aclocal.m4 acinclude.m4 config.h.in Makefile.in \
    COPYING doc/cscope.1 src/Makefile.in src/main.c src/find.c src/build.c \
    src/snprintf.c src/fscanner.l src/fscanner.c src/egrep.y src/egrep.c \
    src/egrep.h contrib/README contrib/ocs contrib/cctree.txt \
    contrib/cctree.vim contrib/xcscope/xcscope.el contrib/xcscope/cscope-indexer; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0
# A tmux started by this recipe is not a client of the tmux the recipe may
# run in, and curses is not told a size. "|| true": unset of an unset
# variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE || true

# ---------------------------------------------------------------------
# The helpers of the checks.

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
# tmplist: the temporary directories of any cscope under /tmp and /var/tmp
# (main.c: "%s/cscope.%d", tmpdir, pid). The test's own are under $T/home.
tmplist() {
  for d in /tmp/cscope.[0-9]* /var/tmp/cscope.[0-9]*; do
    [ ! -d "$d" ] || echo "$d"
  done
}
# hometmp: how many such directories are in the TMPDIR of the test.
hometmp() {
  ls -a "$T/home" > "$T/home.list"
  grep -c '^cscope\.[0-9][0-9]*$' "$T/home.list" || true
}
# query <field> <pattern> <what>: cscope -d -k -L -<field> <pattern> on the
# database of the test, from the directory of the sources. The lines it
# prints are the lines of $T/q.want, which is in the order of perl's sort.
# The order cscope prints them in is not compared: it writes the lines
# whose function is <global> first and the others behind them (find.c,
# putref(): refsfound and nonglobalrefs).
query() {
  rc=0
  "$PERL" "$RUN" file 60 "$W" "$T/home" "PATH=$TPATH" "$X" -d -k -f "$DB" -L "-$1" "$2" \
    > "$T/q.out" 2> "$T/q.err" || rc=$?
  echo "cscope -d -k -L -$1 '$2' ($3):"
  cat "$T/q.out"
  cat "$T/q.err"
  eq "$rc" "0" "exit status of cscope -d -k -L -$1 '$2'"
  empty "$T/q.err" "standard error of cscope -d -k -L -$1 '$2'"
  "$PERL" -e 'print sort <STDIN>' < "$T/q.out" > "$T/q.sorted"
  cmp "$T/q.sorted" "$T/q.want" || {
    echo "SMOKE FAIL: $3: cscope -L -$1 '$2' printed the lines above; wanted, in any order:"
    cat "$T/q.want"
    exit 1
  }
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
# fieldrow: the line of the screen that is cscope's first input field.
fieldrow() {
  pane > "$T/row.txt"
  awk '/^Find this C symbol:/ { print NR; exit }' "$T/row.txt"
}
# panesize: the lines and columns of the pane, as tmux has them.
panesize() {
  "$TM" -S "$T/tmux.sock" display-message -p -t "$PN" '#{pane_height} #{pane_width}'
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

# mancheck <page> <last heading> <phrase>...: the page the way HP's man
# formats it. nroff says nothing, the last section heading is there (HP's
# nroff drops the rest of a page without a message at a request it reads
# differently), and so is every phrase, in the body of the page as
# tools/man-body.pl takes it out of the sheets of 66 lines.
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
  grep "^ *$last *\$" man.txt > /dev/null ||
    { echo "SMOKE FAIL: no heading '$last' in the formatted $page"; exit 1; }
  "$PERL" /sd/xfer/tools/man-body.pl < man.txt > man.body ||
    { echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $page"; exit 1; }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' -- "$@" < man.body
}

# ---------------------------------------------------------------------
# Before the compile: what costs seconds and was never seen on this host.
echo "== cscope-run.pl, a pane, sort, the manual page, the probe: $(date)"
tmplist > "$T/tmp.before"

# 0a. cscope-run.pl makes the environment from nothing. The names exported
# in front of it are ones a pane's shell or a login would bring, and ones
# cscope reads.
( COLUMNS=132 && LINES=50 && EDITOR=/usr/bin/vi && INCDIR=/nowhere/include &&
  VPATH=/nowhere/view && SHELL=/nowhere/sh &&
  export COLUMNS LINES EDITOR INCDIR VPATH SHELL &&
  exec "$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" CSCOPE_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: cscope-run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
CSCOPE_TEST_WORD=kept
HOME=$T/home
LC_ALL=C
PATH=$TPATH
TMPDIR=$T/home
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under cscope-run.pl is:"; cat "$T/env.sorted"; exit 1; }
# A cscope without -k is not started.
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" /nowhere/bin/cscope -d -L -0 word > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of cscope-run.pl asked for a cscope without -k"
# Standard input from a file.
echo "a line for standard input" > "$T/stdin.txt"
"$PERL" "$RUN" "in=$T/stdin.txt" 60 "$T" "$T/home" "PATH=$TPATH" /usr/bin/sh -c 'read word rest; echo "read-$word"' > "$T/stdin.out" ||
  { echo "SMOKE FAIL: cscope-run.pl in=<file> did not run sh"; exit 1; }
eq "$(cat "$T/stdin.out")" "read-a" "what a program under cscope-run.pl in=<file> read"

# 0b. The same script on the terminal of a pane: the program it starts is
# in the foreground group (a read from the terminal by a background group
# would stop it, and the run would end after its 60 seconds with 124), gets
# TERM=vt100, and the pane's shell has the terminal back afterwards.
newpane p0
# The screen checks below count lines and columns.
eq "$(panesize)" "24 80" "lines and columns of a new pane"
gofile p0 "$PERL $RUN tty 60 $T $T/home PATH=$TPATH /usr/bin/sh -c 'read word; echo pane-read-\$word-\$TERM'"
key "sh $T/go-p0.sh" Enter
sleep 2
key -l "hello"
key Enter
waitpane '^pane-read-hello-vt100$' "a program under cscope-run.pl did not read a line typed into the pane"
ended p0 0 "cscope-run.pl on a terminal"
"$TM" -S "$T/tmux.sock" kill-server

# 0c. The sort cscope will start for an inverted index, the way it starts
# it: through "sh -c", by the names env and sort, with -T (build.c:
#     snprintf(sortcommand, sizeof(sortcommand), "env LC_ALL=C sort -T %s %s", tmpdir, temp1);
# mypopen.c: execlp(shell, mybasename(shell), "-c", cmd, (void *)0), and
# shell is "sh" when SHELL is not set). The lines have the shape of the
# postings crossref.c writes: a term, a blank, an offset padded with "!",
# a type character. The order has to be the order of the bytes.
cat > "$T/sort.in" << 'EOF'
cst_total !!!!"g
b_term !!!!#
cst_add !!!!+`
B_term !!!!$
cst_add !!!!%$
_term !!!!&
EOF
cat > "$T/sort.want" << 'EOF'
B_term !!!!$
_term !!!!&
b_term !!!!#
cst_add !!!!%$
cst_add !!!!+`
cst_total !!!!"g
EOF
"$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" sh -c "env LC_ALL=C sort -T $T/home $T/sort.in" > "$T/sort.out" ||
  { echo "SMOKE FAIL: sh -c 'env LC_ALL=C sort -T dir file' failed on this host"; exit 1; }
cmp "$T/sort.out" "$T/sort.want" ||
  { echo "SMOKE FAIL: HP's sort -T under LC_ALL=C put the postings in this order:"; cat "$T/sort.out"; exit 1; }

# 0d. The manual page of the archive, made fit for HP's nroff, and read the
# way HP's man reads it. Its last heading is ".SH Notices".
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/doc/cscope.1" > "$K/man/cscope.1" ||
  { echo "FAIL: man-hpux.pl -s stopped at doc/cscope.1"; exit 1; }
mancheck "$K/man/cscope.1" "Notices" "interactively examine a C program" \
  "CSCOPE_EDITOR" "cscope.po.out" "Find assignments to this symbol" "ParseTable::Recognize(int"

# 0e. getopt_long(), built and tested by its own script (55 cases).
sh /sd/xfer/tools/hpux-getopt.sh "$K" "$CC"
for f in "$K/libhpuxgetopt.a" "$K/include/getopt.h"; do
  [ -f "$f" ] || { echo "FAIL: hpux-getopt.sh left no $f"; exit 1; }
done

# 0f. The directory for --with-ncurses: the archive of the wide library
# under the name configure links, and its header under the name the source
# includes.
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncurses.a"
ln -s "$NC/include/curses.h" "$K/nc/include/ncurses.h"
BCPP="-I$K/include -I$K/nc/include -I$NC/include"

# 0g. The probe: cscope-probe.c with the flags of the build.
"$CC" -O2 -D_FILE_OFFSET_BITS=64 $BCPP -o "$T/probe" "$R/cscope-probe.c" \
  -L"$K/nc/lib" -lncurses > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: cscope-probe.c did not compile and link with the flags of the build."
  exit 1
}
cat "$T/probe.err"
rc=0
"$PERL" "$RUN" file 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
cat > "$T/probe.want" << 'EOF'
long=4 off_t=8
libc snprintf of 8 characters into 4 bytes returns -1
regcomp anchored=1 longer=0 partial=1
SIGWINCH SA_SIGINFO KEY_RESIZE: defined
vt100 from terminfo: cols=80 lines=24 cup=yes
curses: ncurses 6
EOF
cmp "$T/probe.out" "$T/probe.want" ||
  { echo "FAIL: this host does not answer cscope-probe.c the way the recipe was written for; wanted:"; cat "$T/probe.want"; exit 1; }
eq "$rc" "0" "exit status of the probe"
# The staged cscope must not name the build tree (the search is after the
# stage). The probe is linked with the same compiler and the same ncurses
# archive, and no recipe has made that search on a program with ncurses in
# it: a path that comes from there shows here, before the compile.
# The first run (queue job 300) stopped here on a plain search for
# "/build/": every program gcc links on this host carries the name of the
# compiler's temporary file and of libgcc's sources, and the probe, which
# is linked with an absolute output name, carries that name too.
# tools/depot-buildpaths.pl knows those and reports the rest.
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v -a "$T/probe" "$T/probe" || {
  echo "FAIL: the probe names a directory of the build tree (the lines above); it comes from the compiler's start files or from $NC/lib/libncursesw.a"
  exit 1
}

# 0h. A change of the window size, without cscope: "probe window" on the
# terminal of a pane that goes from 80 by 24 to 100 by 30. It makes the
# curses calls of cscope's handler for SIGWINCH, of its wait for a key and
# of its answer to KEY_RESIZE, in cscope's order (the source lines are
# named in cscope-probe.c). No recipe has changed the size of a pane on
# this host before. The signal has to reach the foreground program of the
# pane, getch() has to come back with KEY_RESIZE and not with an error
# that cscope takes for the end of its input, and the ncurses linked here
# has to have the new size where cscope lays out its screen. When this
# stops the recipe, step 15 cannot pass either.
newpane pw
gofile pw "$PERL $RUN tty 120 $T $T/home PATH=$TPATH $T/probe window 2> $T/window.out"
key "sh $T/go-pw.sh" Enter
i=0
while ! grep '^window start:' "$T/window.out" > /dev/null 2>&1; do
  i=$((i + 1))
  if [ $i -gt 20 ]; then
    echo "FAIL: 'probe window' did not get as far as its wait for a key in the pane; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
sleep 1
"$TM" -S "$T/tmux.sock" resize-window -t "$PN" -x 100 -y 30
eq "$(panesize)" "30 100" "lines and columns of the pane after resize-window -x 100 -y 30"
i=0
while ! grep '^window resize:' "$T/window.out" > /dev/null 2>&1; do
  i=$((i + 1))
  if [ $i -gt 30 ]; then
    echo "FAIL: 30 seconds after the size of its pane changed 'probe window' has not had KEY_RESIZE from getch(); it wrote:"
    cat "$T/window.out" || true
    pane || true
    exit 1
  fi
  sleep 1
done
# KEY_RESIZE can come more than once for one change: all of them first.
sleep 3
key -l "q"
waitpane '^pw-exit-' "'probe window' did not end at the key q"
cat "$T/window.out"
ended pw 0 "the probe in a pane whose size changes"
eq "$(head -n 1 "$T/window.out")" "window start: lines=24 cols=80" "the first line of 'probe window'"
echo "KEY_RESIZE came $(grep -c '^window resize:' "$T/window.out" || true) times"
eq "$(grep '^window resize:' "$T/window.out" | grep -v -c '^window resize: lines=30 cols=100$' || true)" "0" \
  "times cscope would lay out its screen for another size than 100 by 30"
eq "$(tail -n 1 "$T/window.out")" "window end: lines=30 cols=100 handler=yes resized=yes" \
  "the last line of 'probe window'"
"$TM" -S "$T/tmux.sock" kill-server

# 0i. The generated files of the archive are newer than what they are made
# from, so make runs no flex, bison, aclocal, autoconf or automake.
"$PERL" -e 'my $bad = 0;
my @pairs = (["src/fscanner.l", "src/fscanner.c"], ["src/egrep.y", "src/egrep.c"],
    ["configure.in", "aclocal.m4"], ["acinclude.m4", "aclocal.m4"],
    ["aclocal.m4", "configure"], ["configure.in", "configure"],
    ["configure.in", "config.h.in"], ["aclocal.m4", "config.h.in"]);
for my $d ("", "src/", "doc/", "contrib/") {
    push @pairs, [$d . "Makefile.am", $d . "Makefile.in"],
        ["configure.in", $d . "Makefile.in"], ["aclocal.m4", $d . "Makefile.in"];
}
for my $p (@pairs) {
    my ($from, $made) = @$p;
    my @a = stat("$ARGV[0]/$from") or die "no $from\n";
    my @b = stat("$ARGV[0]/$made") or die "no $made\n";
    if ($b[9] < $a[9]) { print "$made is older than $from\n"; $bad = 1 }
}
exit $bad' "$SRC" ||
  { echo "FAIL: make would generate a file of the archive again (the times above)"; exit 1; }
# The scanner the build takes says what it was made by.
eq "$(head -n 20 "$SRC/src/fscanner.c" | grep -c 'A lexical scanner generated by flex' || true)" "1" \
  "lines in the head of fscanner.c that name flex"
eq "$(grep -c '^%option noyywrap' "$SRC/src/fscanner.l" || true)" "1" "%option noyywrap in fscanner.l"

# ---------------------------------------------------------------------
# configure and make.
cd "$SRC"
echo "== configure: $(date)"
# LEX=: and YACC=false: see the head of this file. The two hw_cv variables:
# the snprintf of this libc is not the C99 one, and GCC would answer the
# test for it at compile time. ac_cv_lib_regex_regcomp=no: configure asks
# for a -lregex (for Cygwin) and would link one it found on the compiler's
# library path; regcomp() is the libc's, the one the probe asked.
CC="$CC" CFLAGS="-O2" CPPFLAGS="$BCPP" \
  LDFLAGS="-L$K" LIBS="-lhpuxgetopt" LEX=: YACC=false \
  hw_cv_func_snprintf_c99=no hw_cv_func_vsnprintf_c99=no \
  ac_cv_lib_regex_regcomp=no \
  ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" \
  --with-ncurses="$K/nc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
tail -n 5 configure.out
grep -E 'snprintf|asprintf|_FILE_OFFSET_BITS|CURSES|GETOPT|USING_LEX|SIGHANDLER' config.h || true
for d in '#define HAVE_GETOPT_LONG 1' '#define USE_NCURSES 1' '#define HAS_CURSES 1' \
    '#define snprintf rpl_snprintf' '#define vsnprintf rpl_vsnprintf'; do
  eq "$(grep -c "^$d\$" config.h || true)" "1" "lines [$d] in config.h"
done
for d in USING_LEX USE_SYSV_CURSES HAVE_SNPRINTF HAVE_VSNPRINTF; do
  eq "$(grep -c "^#define $d " config.h || true)" "0" "definitions of $d in config.h"
done
grep -E '^(am__objects_1|LEX|LEXLIB|YACC|CURSES_LIBS|CURSES_INCLUDEDIR|LIBS|LIBOBJS) =' src/Makefile || true
eq "$(grep -c '^am__objects_1 = fscanner\.\$(OBJEXT)$' src/Makefile || true)" "1" \
  "lines in src/Makefile that select fscanner.o"
eq "$(grep -c '^LEXLIB = *$' src/Makefile || true)" "1" "empty LEXLIB in src/Makefile"
eq "$(grep '^CURSES_LIBS =' src/Makefile | grep -c -e "-L$K/nc/lib -lncurses\$" || true)" "1" \
  "CURSES_LIBS in src/Makefile that ends in -L$K/nc/lib -lncurses"
# No library that configure found by itself (-lregex, -ldir, -lx, -ll).
eq "$(awk '/^LIBS =/ { print $3, NF }' src/Makefile)" "-lhpuxgetopt 3" \
  "LIBS in src/Makefile (the first library and the number of words in the line)"

echo "== make: $(date)"
"$MAKE" -j1 V=1 > make.out 2>&1 ||
  { tail -n 40 make.out; echo "FAIL: make"; exit 1; }
echo "== make done: $(date)"
tail -n 3 make.out
# What the compiler and ld said, for the log: a warning is no failure.
grep 'warning:' make.out || true
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
# A function called without a declaration that takes or returns more than
# an int or a pointer is a failure (tools/make-implicit.sh).
sh /sd/xfer/tools/make-implicit.sh make.out
eq "$(grep -c -E 'ylwrap|/missing |aclocal|autoconf|automake|autoheader' make.out || true)" "0" \
  "lines of make.out that run ylwrap, missing or the autotools"
eq "$(grep -c -e '-c -o fscanner\.o' make.out || true)" "1" "compiles of fscanner.c in make.out"
eq "$(grep -c -e '-c -o snprintf\.o' make.out || true)" "1" "compiles of snprintf.c in make.out"
eq "$(grep -c -e '-c -o scanner\.o' make.out || true)" "0" "compiles of scanner.c in make.out"
grep -e ' -o cscope ' make.out > "$T/link.line" ||
  { echo "FAIL: no link line of cscope in make.out"; exit 1; }
cat "$T/link.line"
eq "$(grep -c -E -e '-l(curses|Hcurses|cur_colr|termcap|l|fl)( |$)' "$T/link.line" || true)" "0" \
  "link lines of cscope with HP's curses, termcap or a lex library"
eq "$(grep -c -e '-lncurses' "$T/link.line" || true)" "1" "link lines of cscope with -lncurses"
[ -x src/cscope ] || { echo "FAIL: make left no src/cscope"; exit 1; }
# rpl_snprintf is in the program, and getopt_long.
/usr/ccs/bin/nm src/cscope > "$T/nm.out" 2> "$T/nm.err" ||
  { cat "$T/nm.err"; echo "FAIL: nm src/cscope"; exit 1; }
for s in rpl_snprintf rpl_vsnprintf getopt_long initscr; do
  n=$(grep -c "$s" "$T/nm.out" || true)
  if [ "$n" = 0 ]; then
    echo "FAIL: no symbol $s in src/cscope"
    exit 1
  fi
done

# ---------------------------------------------------------------------
# The stage.
echo "== stage: $(date)"
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/cscope/contrib"
# Not stripped: the depot gates read the symbols.
cp src/cscope "$X"
chmod 755 "$X"
cp "$K/man/cscope.1" "$P/share/man/man1/cscope.1"
cp COPYING "$P/share/doc/cscope/COPYING"
cp contrib/README "$P/share/doc/cscope/contrib/README"
cp contrib/ocs "$P/share/doc/cscope/contrib/ocs"
cp contrib/cctree.txt "$P/share/doc/cscope/contrib/cctree.txt"
cp contrib/cctree.vim "$P/share/doc/cscope/contrib/cctree.vim"
cp contrib/xcscope/xcscope.el "$P/share/doc/cscope/contrib/xcscope.el"
cp contrib/xcscope/cscope-indexer "$P/share/doc/cscope/contrib/cscope-indexer"
cat > "$P/share/doc/cscope/README.hpux" << 'EOF'
cscope 15.9 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from https://downloads.sourceforge.net/project/cscope/cscope/v15.9/cscope-15.9.tar.gz
by recipes/cscope/build.sh of the hpux-depots repository.

Licence: the BSD-style licence of The Santa Cruz Operation, in COPYING
beside this file ("Redistribution and use in source and binary forms, with
or without modification, are permitted provided that ..."). src/snprintf.c,
which is linked in, is by Patrick Powell and Holger Weiss and may be used
"for any purpose as long as this notice remains intact".

What it needs at run time

  terminfo ncurses 6.6 is linked in and reads the description of $TERM
           from /opt/ncurses/share/terminfo (the ncurses depot), or from
           $TERMINFO. Only the screen needs it; -b, -L and -l do not.
  sh       the program SHELL names, or "sh" from PATH: for the sort below,
           for "!" and for the ^ and | commands. The "Change this text
           string" field writes a script of ed commands and runs
           "sh script": it needs sh and ed in PATH.
  env sort with -q, cscope sorts the postings of the inverted index with
           the command "env LC_ALL=C sort -T $TMPDIR file": the programs
           env and sort that PATH finds. HP's /usr/bin/sort does it. The
           command holds the name of TMPDIR twice and is cut at 250
           characters: keep that name under 100 characters, or -q ends
           with "cannot create inverted index; ignoring -q option".
  editor   the program CSCOPE_EDITOR names, else VIEWER, else EDITOR,
           else "vi", started as "editor +line file". CSCOPE_LINEFLAG
           is another form for "+%s"; with CSCOPE_LINEFLAG_AFTER_FILE set
           the line comes after the file name.

It loads the libc and nothing else: ncursesw is linked in statically, and
HP's curses is not used.

Files

  cscope.out, cscope.in.out, cscope.po.out
           the cross-reference and, with -q, its inverted index, in the
           current directory, or in $HOME when that directory cannot be
           written. "-f name" writes name, name.in and name.po.
  cscope.files
           the list of source files, read when it is there; "-i file"
           names another one.
  $TMPDIR/cscope.<pid>/
           a directory only its owner can read, with the files cscope.1
           and cscope.2; /tmp when TMPDIR is not set. cscope removes it
           when it ends, also when it is ended by HUP, INT, QUIT or TERM.
           A cscope that was killed (KILL) leaves it behind.
  cscope(1)  /usr/local/man has a link to it.

Options worth knowing here

  -k       "kernel mode": cscope does not look into /usr/include. Without
           it, every header an #include names and /usr/include (or the
           directory INCDIR names) has goes into the cross-reference.
  -b -q    build the cross-reference and the inverted index and end.
  -d       use the cross-reference as it is.
  -L -N pattern    one search in line mode. N is the number of the input
           field: 0 symbol, 1 global definition, 2 functions called by a
           function, 3 functions calling a function, 4 text, 5 the same
           as 4 (nothing is changed in line mode), 6 egrep pattern,
           7 file, 8 files #including a file, 9 assignments to a symbol.
  -l       line mode with requests on standard input (">> " is the prompt).
  -V       prints "cscope: version 15.9" on standard error.

On this system

  - Options come before file names: "cscope -d file.c", not
    "cscope file.c -d". getopt_long() is tools/hpux-getopt.c of the
    hpux-depots repository, which does not move arguments. "cscope -h"
    prints the help and ends with status 1.
  - A path name may be 250 characters long, and so may a pattern (PATHLEN
    and PATLEN in src/constants.h).
  - The offsets inside a cross-reference file are of the type long, which
    has 32 bits here: a cross-reference ends at 2 GB.
  - Patterns in the symbol fields are the extended regular expressions of
    regcomp(3C); the egrep field uses cscope's own matcher (| * + ? ( )
    . [ ] ^ $ and the backslash). cscope does not call setlocale(): it
    works in the C locale whatever LANG says.
  - printf-style formatting inside cscope goes through its own
    src/snprintf.c, not through the snprintf() of this libc.
  - The source is not changed. The scanner is the flex-generated
    fscanner.c of the archive.
  - HP's C bundles have a cscope of their own in /usr/ccs/bin. This depot
    does not touch it; /usr/local/bin/cscope is a link to this one, and
    the order of PATH decides which one a command line gets.
  - The vim recipe of the hpux-depots repository does not pass
    --enable-cscope to Vim's configure, so the Vim of that depot has no
    ":cscope" command. cscope starts vi, or the editor named as above.

contrib/ beside this file holds four additions of the archive as they came,
for reading; none of them was run on this system:
  ocs             a shell script that keeps cross-references for a tree of
                  directories under $HOME/lib/cs or /usr/local/lib/cs. It
                  is written for /bin/sh of System V ("echo -n" in it
                  prints -n with HP's sh). The archive's "make install"
                  would put it into bin; this depot does not.
  cctree.vim, cctree.txt   a Vim plugin that draws call trees from a
                  cross-reference file.
  xcscope.el, cscope-indexer   an Emacs interface and its helper script.

cscope has no test suite. The recipe built a cross-reference with -b -k -q
for three C files and a header, asked it every one of the ten searches with
-L, ran a session of -l, and ran the screen in a terminal: a symbol typed
into the first field, the editor started on the line found, a change of the
window size, and ^d to leave.
EOF
chmod 644 "$P/share/man/man1/cscope.1" "$P/share/doc/cscope/COPYING" \
  "$P/share/doc/cscope/README.hpux" "$P/share/doc/cscope/contrib/README" \
  "$P/share/doc/cscope/contrib/ocs" "$P/share/doc/cscope/contrib/cctree.txt" \
  "$P/share/doc/cscope/contrib/cctree.vim" "$P/share/doc/cscope/contrib/xcscope.el" \
  "$P/share/doc/cscope/contrib/cscope-indexer"
cd "$T"
cat > "$T/files.want" << 'EOF'
bin/cscope
share/doc/cscope/COPYING
share/doc/cscope/README.hpux
share/doc/cscope/contrib/README
share/doc/cscope/contrib/cctree.txt
share/doc/cscope/contrib/cctree.vim
share/doc/cscope/contrib/cscope-indexer
share/doc/cscope/contrib/ocs
share/doc/cscope/contrib/xcscope.el
share/man/man1/cscope.1
EOF
find "$STAGE" -type f -print | sed "s|^$P/||" | sort > "$T/files.txt"
cmp "$T/files.txt" "$T/files.want" ||
  { echo "FAIL: the files of the stage are:"; cat "$T/files.txt"; exit 1; }
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" \
  "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" \
  "things in the stage that are neither a file nor a directory"
# The program loads the libc and nothing else.
/usr/ccs/bin/odump -sllibloadlist "$X"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" \
  "shared libraries of cscope other than libc and libdld"
# No path of the build tree is in a staged file (gcc reports /build/opt/gcc95
# behind the /opt/gcc95 link, and a path like that gets into some programs).
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }
# Where the linked ncurses looks for a terminal description: printed, not
# judged (the probe and the screen check are the proof that it finds one).
strings -a "$X" > "$T/x.strings"
echo "strings of bin/cscope that name a terminfo directory:"
grep 'terminfo' "$T/x.strings" || true
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: man-scan.pl: exit status $rc (1: it lists a page above; 2: it read no page)"
  exit 1
fi

# ---------------------------------------------------------------------
# The smoke test. Every cscope below runs through cscope-run.pl with -k,
# from the directory of the test's sources, with HOME and TMPDIR in the
# scratch directory and PATH=/usr/bin.
echo "== smoke test: $(date)"

# 1. The sources: three C files and a header, with no blank at the start
# of a line and one blank between words. cscope prints a source line from
# its cross-reference, where leading blanks are gone and runs of blanks are
# one (fscanner.l: "^{ws}+ don't save leading white space", "{ws}{2,}
# compress sequential whitespace"); written this way a line comes back as
# it is. No "(void)" either: a keyword of the table in lookup.c that has a
# blank as its delimiter is printed with one behind it (find.c, putline()),
# "(void )".
cat > "$W/cst_shared_header.h" << 'EOF'
#define CST_LIMIT 42
extern int cst_total;
int cst_add(int a, int b);
EOF
cat > "$W/cst_alpha_source.c" << 'EOF'
#include "cst_shared_header.h"
int cst_total;
int cst_add(int a, int b)
{
return a + b;
}
EOF
cat > "$W/cst_beta_source.c" << 'EOF'
#include "cst_shared_header.h"
static char cst_note[] = "needle in the haystack";
int cst_first(int k)
{
cst_total = CST_LIMIT;
return cst_add(k, 2);
}
EOF
cat > "$W/cst_gamma_source.c" << 'EOF'
#include "cst_shared_header.h"
int cst_second(int n)
{
return cst_add(n, CST_LIMIT);
}
EOF
cat > "$T/names-of-the-sources.txt" << 'EOF'
cst_alpha_source.c
cst_beta_source.c
cst_gamma_source.c
cst_shared_header.h
EOF
cksum "$W/cst_shared_header.h" "$W/cst_alpha_source.c" "$W/cst_beta_source.c" \
  "$W/cst_gamma_source.c" > "$T/sources.cksum"

# 2. cscope -b -k -q with -i and -f: the cross-reference and the two files
# of the inverted index, by name, and nothing else. It says nothing
# (build.c: the progress lines are for a terminal on standard input).
rc=0
"$PERL" "$RUN" file 300 "$W" "$T/home" "PATH=$TPATH" "$X" -b -k -q \
  -i "$T/names-of-the-sources.txt" -f "$DB" > "$T/build.out" 2> "$T/build.err" || rc=$?
cat "$T/build.out"
cat "$T/build.err"
eq "$rc" "0" "exit status of cscope -b -k -q"
empty "$T/build.out" "standard output of cscope -b -k -q"
# "cscope: cannot create inverted index; ignoring -q option" would be here.
empty "$T/build.err" "standard error of cscope -b -k -q"
ls -la "$T" "$W"
for f in "$DB" "$DB.in" "$DB.po"; do
  [ -s "$f" ] || { echo "SMOKE FAIL: cscope -b -k -q -f $DB left no $f"; exit 1; }
done
# The names cscope writes under before it renames them (build.c,
# setup_build_filenames(): "n" in front of the file name).
for f in "$T/ncross-reference.db" "$T/ncross-reference.db.in" "$T/ncross-reference.db.po"; do
  [ ! -f "$f" ] || { echo "SMOKE FAIL: cscope -b left $f"; exit 1; }
done
ls -a "$W" > "$T/work.list"
cat > "$T/work.want" << 'EOF'
.
..
cst_alpha_source.c
cst_beta_source.c
cst_gamma_source.c
cst_shared_header.h
EOF
cmp "$T/work.list" "$T/work.want" ||
  { echo "SMOKE FAIL: the directory of the sources has other files after cscope -b"; exit 1; }
# The head of the cross-reference (build.c, putheader()):
#     "cscope %d %s", FILEVERSION, dir   " -q %.10ld", totalterms   " %.10ld\n", traileroffset
"$PERL" -e 'open my $f, "<", $ARGV[0] or die "no $ARGV[0]\n"; my $l = <$f>; print $l; $l =~ /^cscope 15 \S+ -q \d{10} \d{10}$/ or die "SMOKE FAIL: the first line of the cross-reference is not cscope 15 <directory> -q <terms> <offset>\n"' "$DB"
eq "$(hometmp)" "0" "cscope.<pid> directories in the TMPDIR of the test after cscope -b"

# 3. Field 0, "Find this C symbol": the definition, the two calls and the
# declaration in the header. The four columns are file, function, line and
# the source line (find.c, putref(): fprintf(output, "%s %s ", file, func),
# then putsource(), which begins with the line number).
cat > "$T/q.want" << 'EOF'
cst_alpha_source.c cst_add 3 int cst_add(int a, int b)
cst_beta_source.c cst_first 6 return cst_add(k, 2);
cst_gamma_source.c cst_second 4 return cst_add(n, CST_LIMIT);
cst_shared_header.h <global> 3 int cst_add(int a, int b);
EOF
query 0 cst_add "every line with the symbol cst_add"

# 4. Field 1, "Find this global definition": the function is defined once
# (find.c, finddef(): putpostingref(p, pattern), so the second column is
# the name asked for), and the macro is a definition too.
cat > "$T/q.want" << 'EOF'
cst_alpha_source.c cst_add 3 int cst_add(int a, int b)
EOF
query 1 cst_add "the definition of the function cst_add"
cat > "$T/q.want" << 'EOF'
cst_shared_header.h CST_LIMIT 1 #define CST_LIMIT 42
EOF
query 1 CST_LIMIT "the definition of the macro CST_LIMIT"

# 5. Field 2, "Find functions called by this function" (find.c,
# findcalledbysub(): the file, the function called, the source line).
cat > "$T/q.want" << 'EOF'
cst_beta_source.c cst_add 6 return cst_add(k, 2);
EOF
query 2 cst_first "what cst_first calls"

# 6. Field 3, "Find functions calling this function": the two callers.
cat > "$T/q.want" << 'EOF'
cst_beta_source.c cst_first 6 return cst_add(k, 2);
cst_gamma_source.c cst_second 4 return cst_add(n, CST_LIMIT);
EOF
query 3 cst_add "the two callers of cst_add"

# 7. Fields 4 and 5, the text search. It reads the source files, not the
# cross-reference (find.c, findregexp(): egrep(file, refsfound, "%s
# <unknown> %ld ")), so the line is the line of the file. In line mode
# field 5, "Change this text string", is the same search and changes
# nothing (display.c, fields[]: both are findstring).
cat > "$T/q.want" << 'EOF'
cst_beta_source.c <unknown> 2 static char cst_note[] = "needle in the haystack";
EOF
query 4 "needle in" "the line with the text"
query 5 "the haystack" "the line with the text, through the change field"

# 8. Field 6, "Find this egrep pattern", with cscope's own egrep (egrep.y,
# the parser Bison wrote as egrep.c), which reads the source files too.
query 6 "hay(loft|stack)" "the line the egrep pattern matches"

# 9. Field 7, "Find this file" (find.c, findfile(): "%s <unknown> 1
# <unknown>\n"); the name is a regular expression matched anywhere.
cat > "$T/q.want" << 'EOF'
cst_alpha_source.c <unknown> 1 <unknown>
cst_beta_source.c <unknown> 1 <unknown>
cst_gamma_source.c <unknown> 1 <unknown>
EOF
query 7 "_source" "the three files with _source in their names"

# 10. Field 8, "Find files #including this file".
cat > "$T/q.want" << 'EOF'
cst_alpha_source.c <global> 1 #include "cst_shared_header.h"
cst_beta_source.c <global> 1 #include "cst_shared_header.h"
cst_gamma_source.c <global> 1 #include "cst_shared_header.h"
EOF
query 8 cst_shared_header.h "the three files that include the header"

# 11. Field 9, "Find assignments to this symbol": the one assignment, and
# not the definition and not the declaration. This is the field the parser
# for a libc without getopt_long() turns into field 8.
cat > "$T/q.want" << 'EOF'
cst_beta_source.c cst_first 5 cst_total = CST_LIMIT;
EOF
query 9 cst_total "the one assignment to cst_total"

# 12. cscope -l: requests on standard input. main.c: printf(">> ") in front
# of every request, "cscope: %d lines\n" and the lines for a search, and
# "q" ends it.
cat > "$T/requests-for-cscope.txt" << 'EOF'
3cst_add
9cst_total
q
EOF
rc=0
"$PERL" "$RUN" "in=$T/requests-for-cscope.txt" 60 "$W" "$T/home" "PATH=$TPATH" \
  "$X" -d -k -l -f "$DB" > "$T/l.out" 2> "$T/l.err" || rc=$?
cat "$T/l.out"
echo
cat "$T/l.err"
eq "$rc" "0" "exit status of cscope -d -k -l"
empty "$T/l.err" "standard error of cscope -d -k -l"
"$PERL" -e 'local $/; $_ = <STDIN>; my $b = /\A>> cscope: 2 lines\n/ ? "yes" : "no"; my $e = /\n>> \z/ ? "yes" : "no"; my $n = s/^>> //mg; print "prompts=$n count-behind-the-first-prompt=$b prompt-at-the-end=$e\n", sort(split(/^/m, $_));' \
  < "$T/l.out" > "$T/l.got"
cat > "$T/l.want" << 'EOF'
prompts=3 count-behind-the-first-prompt=yes prompt-at-the-end=yes
cscope: 1 lines
cscope: 2 lines
cst_beta_source.c cst_first 5 cst_total = CST_LIMIT;
cst_beta_source.c cst_first 6 return cst_add(k, 2);
cst_gamma_source.c cst_second 4 return cst_add(n, CST_LIMIT);
EOF
cmp "$T/l.got" "$T/l.want" ||
  { echo "SMOKE FAIL: cscope -l answered (prompts taken out, lines sorted):"; cat "$T/l.got"; exit 1; }

# 13. -d with a cross-reference that is not there. main.c:
#     postfatal("cscope: cannot open file %s\n", reffile);
# and postfatal() (display.c) writes to standard error and calls myexit(1).
rc=0
"$PERL" "$RUN" file 60 "$W" "$T/home" "PATH=$TPATH" "$X" -d -k \
  -f "$T/no-such-cross-reference.db" -L -0 cst_add > "$T/e.out" 2> "$T/e.err" || rc=$?
cat "$T/e.err"
eq "$rc" "1" "exit status of cscope -d with no cross-reference"
empty "$T/e.out" "standard output of cscope -d with no cross-reference"
eq "$(cat "$T/e.err")" "cscope: cannot open file $T/no-such-cross-reference.db" \
  "what cscope -d says about a cross-reference that is not there"

# 14. cscope -V. main.c:
#     fprintf(stderr, "%s: version %d%s\n", argv0, FILEVERSION, FIXVERSION); myexit(0);
# so the line is on standard error and begins with the name cscope was
# started under.
rc=0
"$PERL" "$RUN" file 60 "$W" "$T/home" "PATH=$TPATH" "$X" -k -V > "$T/ver.out" 2> "$T/ver.err" || rc=$?
cat "$T/ver.err"
eq "$rc" "0" "exit status of cscope -k -V"
empty "$T/ver.out" "standard output of cscope -k -V"
eq "$(cat "$T/ver.err")" "$X: version 15.9" "the line of cscope -k -V on standard error"
eq "$(hometmp)" "0" "cscope.<pid> directories in the TMPDIR of the test after the line-mode runs"

# 15. The screen, in a pane of 80 by 24: cscope -d -k with the database of
# the test, and as its editor a script that writes down its arguments.
cp "$R/cscope-editor.sh" "$T/editor-stand-in.sh"
chmod 755 "$T/editor-stand-in.sh"
newpane sc
gofile sc "$PERL $RUN tty 600 $W $T/home PATH=$TPATH EDITOR=$T/editor-stand-in.sh CSCOPE_TEST_OUT=$T/editor-arguments.txt $X -d -k -f $DB 2> $T/sc.err"
key "sh $T/go-sc.sh" Enter
waitpane '^Find assignments to this symbol:' "cscope did not draw its input fields"
sleep 1
shot "cscope -d -k, the first screen"
# The top line (display.c): printw("Cscope version %d%s", ...), then the
# help text at column COLS - sizeof(helpstring): it ends one column short
# of the right edge, so the line is 79 characters long in a pane of 80.
eq "$(grep -c '^Cscope version 15\.9  *Press the ? key for help$' "$T/screen.txt" || true)" "1" \
  "top lines with the version and the help text"
eq "$(awk 'NR == 1 { print length($0) }' "$T/screen.txt")" "79" "length of the top line in a pane of 80 columns"
# The ten input fields (display.c, fields[] and printw("%s %s:\n", ...)),
# on the ten lines above the last one: FLDLINE is LINES - FIELDS - 1
# (constants.h), the 14th line of 24. The longest is 39 characters.
cat > "$T/labels.want" << 'EOF'
Find this C symbol:
Find this global definition:
Find functions called by this function:
Find functions calling this function:
Find this text string:
Change this text string:
Find this egrep pattern:
Find this file:
Find files #including this file:
Find assignments to this symbol:
EOF
awk '/^Find this C symbol:/ { on = 1 } on && n < 10 { print; n++ }' "$T/screen.txt" > "$T/labels.got"
cmp "$T/labels.got" "$T/labels.want" ||
  { echo "SMOKE FAIL: the ten input fields on the first screen are:"; cat "$T/labels.got"; exit 1; }
eq "$(awk '/^Find this C symbol:/ { print NR; exit }' "$T/screen.txt")" "14" \
  "line of the first input field in a pane of 24 lines"

# A symbol typed into the first field. The answer is one line, and the
# cursor goes to it (command.c: "curdispline = 0; ++selecting;").
key -l "cst_first"
key Enter
waitpane '^C symbol: cst_first$' "cscope did not show the answer for the symbol typed into its first field"
sleep 1
shot "cscope, the symbol cst_first"
eq "$(grep -c '^  File  *Function  *Line$' "$T/screen.txt" || true)" "1" "heading lines File Function Line"
eq "$(grep -c '^0 cst_beta_source\.c  *cst_first  *3 int cst_first(int k)$' "$T/screen.txt" || true)" "1" \
  "answer lines for cst_first (file, function, line 3, the source line)"

# Enter on that line starts the editor (command.c: editref(curdispline);
# edit.c: execute(editor, editor, plusnum, file, NULL) with "+%s").
key Enter
i=0
while [ ! -f "$T/editor-arguments.txt" ]; do
  i=$((i + 1))
  if [ $i -gt 60 ]; then
    echo "SMOKE FAIL: cscope did not start the program EDITOR names within 60 seconds; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
cat "$T/editor-arguments.txt"
head -n 3 "$T/editor-arguments.txt" > "$T/editor.got"
cat > "$T/editor.want" << 'EOF'
arguments=2
[+3]
[cst_beta_source.c]
EOF
cmp "$T/editor.got" "$T/editor.want" ||
  { echo "SMOKE FAIL: cscope gave its editor other arguments than +3 and cst_beta_source.c"; exit 1; }
eq "$(grep -c '^directory=.*/sources-of-the-test$' "$T/editor-arguments.txt" || true)" "1" \
  "editor runs in the directory cscope was started in"
# The editor has ended, and cscope has drawn its screen again.
sleep 3
waitpane '^C symbol: cst_first$' "cscope did not draw its screen again after the editor"
eq "$(fieldrow)" "14" "line of the first input field after the editor"

# The window gets 100 columns and 30 lines. main.c has a handler for
# SIGWINCH that puts KEY_RESIZE into the input, and command.c starts
# curses again for that key: the input fields move to the 20th line.
"$TM" -S "$T/tmux.sock" resize-window -t "$PN" -x 100 -y 30
eq "$(panesize)" "30 100" "lines and columns of cscope's pane after resize-window"
i=0
while [ "$(fieldrow)" != 20 ]; do
  i=$((i + 1))
  if [ $i -gt 60 ]; then
    echo "SMOKE FAIL: 60 seconds after the window became 100 by 30 the first input field is not on line 20; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
shot "cscope, the window made 100 by 30"
eq "$(grep -c '^0 cst_beta_source\.c  *cst_first  *3 int cst_first(int k)$' "$T/screen.txt" || true)" "1" \
  "answer lines for cst_first after the change of size"

# ^d leaves (main.c: "if ((c = mygetch()) == EOF || c == ctrl('D')) break;").
key C-d
ended sc 0 "cscope on the screen"
cat "$T/sc.err"
empty "$T/sc.err" "standard error of cscope on the screen"
eq "$(hometmp)" "0" "cscope.<pid> directories in the TMPDIR of the test after the screen"

# 16. The temporary directory, and what TERM leaves of it. cscope -l waits
# for a request on the terminal of a pane; its directory cscope.<pid> is in
# TMPDIR by then (main.c: mkdir(tempdirpv, S_IRWXU)). cscope-run.pl ends it
# with TERM after 30 seconds, and the handler (main.c: signal(SIGTERM,
# myexit)) removes the directory before it exits.
newpane tm
gofile tm "$PERL $RUN tty 30 $W $T/home PATH=$TPATH $X -d -k -l -f $DB > $T/tm.out 2> $T/tm.err"
key "sh $T/go-tm.sh" Enter
i=0
while [ "$(hometmp)" != 1 ]; do
  i=$((i + 1))
  if [ $i -gt 20 ]; then
    echo "SMOKE FAIL: no cscope.<pid> directory in $T/home while cscope -l waits:"
    ls -la "$T/home"
    exit 1
  fi
  sleep 1
done
ls -la "$T/home"
ended tm 124 "cscope -l ended by TERM"
cat "$T/tm.err"
eq "$(cat "$T/tm.out")" ">> " "what cscope -l wrote before TERM"
eq "$(grep -c '^run.pl: stopped after time' "$T/tm.err" || true)" "1" "lines of cscope-run.pl about the time limit"
eq "$(grep -c 'still has a member' "$T/tm.err" || true)" "0" "processes left after TERM"
eq "$(hometmp)" "0" "cscope.<pid> directories in the TMPDIR of the test after TERM"
"$TM" -S "$T/tmux.sock" kill-server

# 17. The sources are as they were written, and no cscope of the test left
# a directory in /tmp or /var/tmp.
cksum "$W/cst_shared_header.h" "$W/cst_alpha_source.c" "$W/cst_beta_source.c" \
  "$W/cst_gamma_source.c" > "$T/sources.after"
cmp "$T/sources.cksum" "$T/sources.after" ||
  { echo "SMOKE FAIL: a source file of the test was changed"; exit 1; }
tmplist > "$T/tmp.after"
cmp "$T/tmp.before" "$T/tmp.after" || {
  echo "SMOKE FAIL: the cscope.<pid> directories in /tmp and /var/tmp are not the ones from before the test:"
  cat "$T/tmp.after"
  exit 1
}

# 18. What the test left in its HOME: the history of the panes' shell.
# Then everything goes, by name.
ls -la "$T/home"
for f in sh_history .sh_history; do
  rm -f "${T:?}/home/$f"
done
gone "$T/home"
for f in cst_shared_header.h cst_alpha_source.c cst_beta_source.c cst_gamma_source.c; do
  rm -f "${W:?}/$f"
done
gone "$W"
for f in env.out env.want env.sorted env.wanted stdin.txt stdin.out \
    screen.txt row.txt go-p0.sh go-pw.sh go-sc.sh go-tm.sh sort.in sort.want sort.out \
    man.err man.txt man.body probe probe.err probe.out probe.want \
    window.out \
    link.line nm.out nm.err files.want files.txt x.strings \
    names-of-the-sources.txt sources.cksum sources.after \
    build.out build.err work.list work.want home.list \
    cross-reference.db cross-reference.db.in cross-reference.db.po \
    q.want q.out q.err q.sorted requests-for-cscope.txt l.out l.err l.got l.want \
    e.out e.err ver.out ver.err editor-stand-in.sh editor-arguments.txt \
    editor.got editor.want labels.want labels.got sc.err tm.out tm.err \
    tmp.before tmp.after tmux.sock; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
gone "$T"
echo "== smoke test passed: $(date)"

# ---------------------------------------------------------------------
# The gates of every depot, and the depot.
# swpackage and swlist get the TMPDIR the recipe was started with
# (recipes/automake/build.sh).
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Status 1 (a format of C99 in the program) and 2 (nothing looked at) both
# end the recipe here.
sh /sd/xfer/tools/depot-printf.sh "$P"
sh /sd/xfer/tools/depot-pread.sh "$P"

cp "$R/cscope.psf" "$PSF"
for cs in cscope.configure cscope.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cscope-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$SRC/swlist-files.out" 2>&1 || {
  tail -n 20 "$SRC/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in bin/cscope share/man/man1/cscope.1 share/doc/cscope/README.hpux \
    share/doc/cscope/COPYING share/doc/cscope/contrib/ocs; do
  # The first field of a line is the name, whole; swlist puts a tab and
  # blanks behind it.
  if ! awk -v n="$PREFIX/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$SRC/swlist-files.out"; then
    grep "$PREFIX/" "$SRC/swlist-files.out" || true
    echo "FAIL: the depot does not list $PREFIX/$f"
    exit 1
  fi
done
# The scratch directory of the test is gone and stays gone: nothing of the
# packaging wrote into it.
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/cscope-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cscope-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cscope-build.status
trap - EXIT
