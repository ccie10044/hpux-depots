#!/usr/bin/sh
# recipes/tig/build.sh: tig 2.6.1, the text-mode interface for git, for
# HP-UX 11.11 (PA-RISC, 32-bit SOM) with GCC 9.5.0. One depot, "tig", that
# installs under /opt/tig:
#
#   bin/tig                       ncursesw 6.6, GNU libiconv and readline 8.3
#                                 are linked in; it loads the libc only
#   etc/tigrc                     the system tigrc, as "make install" of the
#                                 release puts it there. The same settings
#                                 are compiled into the program, which works
#                                 without the file.
#   share/man/man1/tig.1, man5/tigrc.5, man7/tigmanual.7
#   share/doc/tig/COPYING, README.hpux
#
# tig starts the git that PATH finds, with fork() and execvp() of the name
# "git" (src/io.c): no path of git is compiled in. The depot needs the git
# depot at run time and does not contain it.
#
# Staged as /sd/xfer/recipes/build-tig.sh, with tig.psf, tig.configure,
# tig.unconfigure, tig-run.pl, tig-probe.c and tig-hpux.patch beside it, and
# the source as /sd/xfer/src/tig-2.6.1.tar.gz
# (https://github.com/jonas/tig/releases/download/tig-2.6.1/tig-2.6.1.tar.gz,
# sha256 5adeabdcd93aa0423d618da8b878b53482bef6e0e9e1fe224acc0f18031fe91e,
# which is the release's own .sha256 file; the release has no signature).
#
# What was decided, and why:
#
# - Only src/tig is made ("make src/tig"). "make install" calls
#   tools/install.sh, which wants a BSD install; the seven files are copied
#   by hand. The manual pages are in the archive, made by its author with
#   asciidoc and xmlto; nothing here builds documentation.
# - Curses is the static libncursesw.a of recipes/ncurses, found through a
#   directory that holds a link to the archive and nothing else (ld takes
#   libncursesw.sl first where it sees one). configure insists on a
#   pkg-config that answers --atleast-pkgconfig-version 0.9.0 ("pkg-config
#   not found" otherwise; /usr/bin/false in PKG_CONFIG was the third stop
#   of this recipe, queue job 284). It gets the one of the pkgconf depot
#   with an empty directory to search, finds no ncursesw.pc and goes to
#   its own test of -lncursesw. The terminal descriptions are read at run
#   time from /opt/ncurses/share/terminfo, as with every program linked with
#   that archive.
# - GNU libiconv, static, the same way. tig converts every line it draws
#   from UTF-8 to the codeset of the locale, which is roman8 in the C locale
#   of this host, and ends with "Failed to initialize character set
#   conversion" when iconv_open() does not know the name. The libc iconv
#   knows other names, has no //TRANSLIT and faults on a null input pointer.
#   The forced header of the build is tools/hpuxc99.h without its line
#   "#define iconv": that line is for the libc iconv.
# - readline 8.3, static, when USE_RL=yes below: line editing, a history
#   and completion at tig's prompts. The archive of recipes/readline asks
#   tgetent() the standard way (1 is "found"), which is what libncursesw.a
#   answers. The probe links readline and curses together before configure;
#   when that fails the recipe stops and says so, and USE_RL=no builds tig
#   with its own plain prompt instead.
# - No PCRE (searches use the regcomp() of the libc), no OpenSSL.
# - The functions this libc does not have come from tig's own compat
#   directory: mkstemps(), strndup() and setenv(). wordexp() comes from
#   there too although the libc has one: tig only wants "~" expanded in the
#   path of a configuration file, and compat/wordexp.c does that from $HOME
#   without starting a shell ("~user" is left as it is). configure is told
#   all four answers, so that a link test the compiler folds cannot change
#   them. tig has no unsetenv(): where it wants a variable gone it sets it
#   to the empty text. tig-probe.c shows what a child started with execvp()
#   sees after a set, a reset and that kind of unset.
# - tig-hpux.patch, five places, each with a comment in the source:
#   two wprintw() calls with "%zu" (ncurses formats them with the vsnprintf
#   of the libc, which the printf header of the build does not reach),
#   flock() made from fcntl() for the TIG_TRACE file, the codeset "utf8" of
#   this host's UTF-8 locales taken as UTF-8, and the declaration of environ
#   in compat/setenv.c.
# - src/builtin-config.c is written by the perl lines below and not by
#   tools/make-builtin-config.sh: the last sed of that script needs "\+",
#   which HP's sed does not have. The text is the one GNU sed makes from
#   the same tigrc (compared on the workstation; its cksum is checked here).
# - The manual pages have three groff-only lines per table or heading
#   ("an-trap" and two number registers) and colour escapes, which are
#   taken out, and the placeholder ++SYSCONFDIR++, which becomes
#   /opt/tig/etc for tigrc and /opt/git/etc for gitconfig: that is the
#   system file of the git depot. (The release's Makefile would write
#   /opt/tig/etc/gitconfig there, a file nothing reads.) Then
#   tools/man-hpux.pl -s.
# - tig's own test suite is not run: test/tools/libtest.sh removes its
#   directories with "rm -rf", wants the settings of /dev/tty, and 36 of its
#   lines clone, fetch or push.
#
# The smoke test runs tig in panes of a tmux server of its own, on a
# repository it makes first. Every program it starts goes through
# tig-run.pl, which gives it an environment made from nothing (HOME in the
# scratch directory, no system or user configuration of git, TZ=UTC0) and
# does not start tig without TIGRC_SYSTEM and TIGRC_USER. A tig built for
# /opt/tig reads /opt/tig/etc/tigrc when TIGRC_SYSTEM is not set, so the
# recipe also refuses to run while that file exists: remove the installed
# tig depot first.
#
# The repository of the test: three commits, a second branch and a tag,
# with every name, address and date fixed, so that the three commit names
# are known beforehand. They were computed on the workstation with git
# 2.53.0 from these commands, each git with HOME in a scratch directory,
# GIT_CONFIG_NOSYSTEM=1, GIT_CONFIG_GLOBAL naming a file with "gc.auto = 0"
# and "maintenance.auto = false", TZ=UTC0, LC_ALL=C,
# GIT_AUTHOR_NAME and GIT_COMMITTER_NAME "hpux-depots test",
# GIT_AUTHOR_EMAIL and GIT_COMMITTER_EMAIL test@example.invalid, and
# GIT_AUTHOR_DATE and GIT_COMMITTER_DATE as written in front of each commit:
#
#   git init -q -b trunk --object-format=sha1 --ref-format=files \
#     --template=<an empty directory> repo
#   printf '%s\n' 'line one' > notes-long-name.txt
#   git add notes-long-name.txt
#   [1767323045 +0000] git commit -q -m 'First subject adds the notes file'
#   printf '%s\n' 'line two' >> notes-long-name.txt
#   printf '%s\n' 'second file' > second-file.txt
#   git add notes-long-name.txt second-file.txt
#   [1767409445 +0000] git commit -q -m 'Second subject adds another file'
#   printf '%s\n' 'line three' >> notes-long-name.txt
#   git add notes-long-name.txt
#   [1767495845 +0000] git commit -q -m 'Third subject appends a line'
#   git branch side HEAD~1
#   git tag v1 HEAD~2
#
#   11ee6916213c7b2f8521411067a004769df27a1f  Third   trunk  2026-01-04 03:04:05
#   a7459602fed71b966ceedc2aaa69695071c107ae  Second  side   2026-01-03 03:04:05
#   ba056904dc4aea9520d18e5fc2c9a09c72a86ae3  First   v1     2026-01-02 03:04:05
#
# The names of the objects follow from the same commands, so the files of
# the repository are known by name too, and the test removes them by name.
#
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
# Run five times on 2026-12-26 (queue jobs 278, 281, 284, 286 and 288); the
# fifth built the depot. The stops before it: a table of tigrc.5 with more
# text blocks than HP's tbl takes, a line of tigmanual.7 after which HP's
# nroff prints nothing, a pkg-config that configure insists on, and screen
# patterns longer than a line of the refs view. Each place below says so.
set -e
# The screen checks run in panes of a tmux server of the recipe's own,
# whose socket is in the scratch directory. Until the tmux depot is
# installed, that tmux is in the stage (recipes/nano does the same).
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
stopall() {
  "$TM" -S "/build/tmp/tig-smoke-check.$$/tmux.sock" kill-server > /dev/null 2>&1 || true
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/tig-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=2.6.1
TARSUM=5adeabdcd93aa0423d618da8b878b53482bef6e0e9e1fe224acc0f18031fe91e
TARBALL=/sd/xfer/src/tig-${VER}.tar.gz
SRC=/build/src/tig-${VER}
STAGE=/build/pkg/tig-${VER}
DEPOT=/build/depots/tig-${VER}
PSF=/build/src/tig.psf
P="$STAGE/opt/tig"
X="$P/bin/tig"
C99=/build/src/tig-hpuxc99
K=/build/src/tig-compat
# Longer than 14 characters, like one file of the test: FILENAME_MAX is 14
# in HP's headers, and a program that believes it fails on such names.
T=/build/tmp/tig-smoke-check.$$
R=/sd/xfer/recipes
RUN="$R/tig-run.pl"
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GIT=/opt/git/bin/git
PKGCONF=/opt/pkgconf/bin/pkg-config
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
ICONV=/build/pkg/libiconv-1.19.1/opt/libiconv
[ -f "$ICONV/lib/libiconv.a" ] || ICONV=/opt/libiconv
RLP=/build/pkg/readline-8.3/opt/readline
[ -f "$RLP/lib/libreadline.a" ] || RLP=/opt/readline
# yes: readline is linked in. no: tig's own prompt, and no history file.
USE_RL=yes
# What a program of the test finds: git, and env for the probe.
TPATH=/opt/git/bin:/usr/bin
# The three commits of the test repository, newest first (see above).
H3=11ee6916213c7b2f8521411067a004769df27a1f
H2=a7459602fed71b966ceedc2aaa69695071c107ae
H1=ba056904dc4aea9520d18e5fc2c9a09c72a86ae3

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
# The program this recipe builds has /opt/tig/etc/tigrc compiled in as its
# system configuration. Every run below names another file, but a test
# that could read the file of an installed depot proves nothing.
if [ -f /opt/tig/etc/tigrc ] || [ -h /opt/tig/etc/tigrc ]; then
  echo "REFUSE: /opt/tig/etc/tigrc exists. Remove the installed tig depot first (swremove tig)."
  exit 1
fi
case "$USE_RL" in
  yes|no) ;;
  *) echo "REFUSE: USE_RL is [$USE_RL], want yes or no"; exit 1 ;;
esac
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$GIT" "$TM" "$PKGCONF" /usr/contrib/bin/gzip \
    /usr/bin/patch /usr/bin/env /usr/bin/sh /usr/ccs/bin/nm \
    /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (git, tmux, gcc 9.5, gmake, perl, gawk, gtar and pkgconf are depots of this repository)"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find sort tr sed grep wc head tail diff strings; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" $R/tig-probe.c $R/tig-hpux.patch \
    $R/tig.psf $R/tig.configure $R/tig.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c \
    /sd/xfer/tools/hpuxc99.h /sd/xfer/tools/hpuxc99-iconv.c \
    /sd/xfer/tools/hpuxc99-test.c /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/man-body.pl /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh \
    "$NC/lib/libncursesw.a" "$NC/include/curses.h" \
    "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest are the ncurses and libiconv depots)"
    exit 1
  fi
done
if [ "$USE_RL" = yes ]; then
  for f in "$RLP/lib/libreadline.a" "$RLP/include/readline/readline.h" \
      "$RLP/include/readline/history.h"; do
    if [ ! -f "$f" ]; then
      echo "REFUSE: no $f. Build recipes/readline first, or set USE_RL=no in this recipe."
      exit 1
    fi
  done
fi
"$PERL" -c "$RUN"

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "634016342 1200780" \
  "cksum and size of tig-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of tig-${VER}.tar.gz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T/home" "$T/git-template" "$T/empty-directory" "$K/man" "$K/nopc" "$K/inc/sys" \
  "$K/nc/lib" "$K/nc/include" "$K/iconv/lib" "$K/iconv/include"
# The compiler's temporary files stay under /build.
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile config.make.in tigrc COPYING src/tig.c src/io.c \
    src/view.c src/ui.c compat/setenv.c compat/compat.h doc/tig.1 \
    doc/tigrc.5 doc/tigmanual.7 tools/make-builtin-config.sh; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
if [ -d "$SRC/.git" ]; then
  echo "FAIL: $SRC/.git exists; the Makefile would ask git for the version"
  exit 1
fi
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
# tgit <argument>...: git in the test repository, through tig-run.pl, with
# the names and the date ($GD) of the test.
tgit() {
  "$PERL" "$RUN" file 120 "$T/repo" "$T/home" "PATH=$TPATH" \
    "GIT_AUTHOR_NAME=hpux-depots test" "GIT_AUTHOR_EMAIL=test@example.invalid" \
    "GIT_COMMITTER_NAME=hpux-depots test" "GIT_COMMITTER_EMAIL=test@example.invalid" \
    "GIT_AUTHOR_DATE=$GD" "GIT_COMMITTER_DATE=$GD" "$GIT" "$@" ||
    { echo "SMOKE FAIL: git $* ended with $?" >&2; exit 1; }
}
# tigfile <argument>...: the staged tig with no terminal (standard input is
# /dev/null). Only --version and --help end before tig wants one.
tigfile() {
  "$PERL" "$RUN" file 60 "$T/repo" "$T/home" "PATH=$TPATH" \
    "TIGRC_SYSTEM=$P/etc/tigrc" "TIGRC_USER=$T/tigrc.test" "$X" "$@"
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
# waitgone <expression> <what did not happen>: wait until no line matches.
waitgone() {
  i=0
  while pane | grep -e "$1" > /dev/null; do
    i=$((i + 1))
    if [ $i -gt 60 ]; then
      echo "SMOKE FAIL: $2 (still a line like [$1] after 60 seconds); the screen of $PN:"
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
# tigpane <tag> <directory> <TIGRC_SYSTEM> <TIGRC_USER> <word>...: the
# words (NAME=value ones first, then the program and its arguments) through
# tig-run.pl on the terminal of a new pane, from that directory. What tig
# writes to standard error is kept: a warning about a tigrc goes there.
tigpane() {
  tag=$1
  dir=$2
  sys=$3
  usr=$4
  shift 4
  newpane "$tag"
  gofile "$tag" "$PERL $RUN tty 600 $dir $T/home PATH=$TPATH TIGRC_SYSTEM=$sys TIGRC_USER=$usr $* 2> $T/$tag.err"
  key "sh $T/go-$tag.sh" Enter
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
# manfix <page> <lines> <colours> <paths> <o-slash>: a page of the archive
# made fit for HP's nroff, into $K/man. The four numbers are how many
# groff-only lines, colour escapes, ++SYSCONFDIR++ paths and \(/o the page
# of this release has; another count means another page.
manfix() {
  "$PERL" -e 'my $want = join(" ", @ARGV);
my ($lines, $colours, $sys, $os) = (0, 0, 0, 0);
while (<STDIN>) {
    if (/^\.it 1 an-trap$/ || /^\.nr an-no-space-flag 1$/ || /^\.nr an-break-flag 1$/) { $lines++; next }
    $colours += s/\\m\[[^\]]*\]//g;
    $sys += s{\+\+SYSCONFDIR\+\+/tigrc}{/opt/tig/etc/tigrc}g;
    $sys += s{\+\+SYSCONFDIR\+\+/gitconfig}{/opt/git/etc/gitconfig}g;
    $os += s{\\\(/o}{o/}g;
    print;
}
my $got = "$lines $colours $sys $os";
$got eq $want or die "the filter took out $lines lines and $colours colour escapes, wrote $sys paths and $os times o/: [$got], want [$want]\n";' \
    "$2" "$3" "$4" "$5" < "$SRC/doc/$1" > "$K/man/$1.raw" ||
    { echo "FAIL: doc/$1 is not the page this recipe was written for"; exit 1; }
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$K/man/$1.raw" > "$K/man/$1" ||
    { echo "FAIL: man-hpux.pl -s stopped at doc/$1"; exit 1; }
  eq "$(grep -c -E 'an-trap|an-no-space-flag|an-break-flag|SYSCONFDIR' "$K/man/$1" || true)" "0" \
    "groff-only lines and placeholders left in $1"
}

# ---------------------------------------------------------------------
# Before the compile: what costs seconds and was never seen on this host.

# 0a. tig-run.pl makes the environment from nothing. The four names
# exported in front of it are ones a pane's shell or a login would bring.
echo "== tig-run.pl, the test repository, the manual pages, the probe: $(date)"
cat > "$T/home/gitconfig" << 'EOF'
[gc]
	auto = 0
[maintenance]
	auto = false
EOF
cp /dev/null "$T/home/inputrc"
( COLUMNS=132 && LINES=50 && TIGRC_USER=/nowhere/tigrc && EDITOR=/usr/bin/vi &&
  export COLUMNS LINES TIGRC_USER EDITOR &&
  exec "$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" TIG_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: tig-run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
GIT_ATTR_NOSYSTEM=1
GIT_CEILING_DIRECTORIES=$T
GIT_CONFIG_GLOBAL=$T/home/gitconfig
GIT_CONFIG_NOSYSTEM=1
GIT_PAGER=cat
GIT_TERMINAL_PROMPT=0
HOME=$T/home
INPUTRC=$T/home/inputrc
LC_ALL=C
PATH=$TPATH
TIG_TEST_WORD=kept
TMPDIR=$T/home
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under tig-run.pl is:"; cat "$T/env.sorted"; exit 1; }
# tig is not started without its two files, and not with an installed one.
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" /nowhere/bin/tig --version > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of tig-run.pl asked for a tig without TIGRC_SYSTEM"
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" TIGRC_SYSTEM=/opt/tig/etc/tigrc TIGRC_USER=/nowhere/tigrc \
  /nowhere/bin/tig --version > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of tig-run.pl asked for a tig with the installed tigrc"

# 0b. The same script on the terminal of a pane: the program it starts is
# in the foreground group (a read from the terminal by a background group
# would stop it, and the run would end after its 60 seconds with 124), gets
# TERM=vt100, and the pane's shell has the terminal back afterwards.
newpane p0
gofile p0 "$PERL $RUN tty 60 $T $T/home PATH=$TPATH /usr/bin/sh -c 'read word; echo pane-read-\$word-\$TERM'"
key "sh $T/go-p0.sh" Enter
sleep 2
key -l "hello"
key Enter
waitpane '^pane-read-hello-vt100$' "a program under tig-run.pl did not read a line typed into the pane"
ended p0 0 "tig-run.pl on a terminal"
"$TM" -S "$T/tmux.sock" kill-server

# 0c. The test repository (the commands are in the head of this file).
"$PERL" "$RUN" file 120 "$T" "$T/home" "PATH=$TPATH" "$GIT" init -q -b trunk \
  --object-format=sha1 --ref-format=files --template="$T/git-template" "$T/repo" ||
  { echo "SMOKE FAIL: git init ended with $?"; exit 1; }
GD='1767323045 +0000'
printf '%s\n' 'line one' > "$T/repo/notes-long-name.txt"
tgit add notes-long-name.txt
tgit commit -q -m 'First subject adds the notes file'
GD='1767409445 +0000'
printf '%s\n' 'line two' >> "$T/repo/notes-long-name.txt"
printf '%s\n' 'second file' > "$T/repo/second-file.txt"
tgit add notes-long-name.txt second-file.txt
tgit commit -q -m 'Second subject adds another file'
GD='1767495845 +0000'
printf '%s\n' 'line three' >> "$T/repo/notes-long-name.txt"
tgit add notes-long-name.txt
tgit commit -q -m 'Third subject appends a line'
tgit branch side HEAD~1
tgit tag v1 HEAD~2
tgit log --format=%H > "$T/hashes.out"
got=$(cat "$T/hashes.out")
got=$(echo $got)
if [ "$got" != "$H3 $H2 $H1" ]; then
  echo "SMOKE FAIL: the three commits are [$got], want [$H3 $H2 $H1]. The newest commit and its tree:"
  tgit cat-file -p HEAD
  tgit ls-tree -r HEAD
  exit 1
fi
eq "$(tgit rev-parse side v1 | tr '\n' ' ')" "$H2 $H1 " "the commits of the branch side and the tag v1"
# The files git made are the ones the end of the test removes by name.
cat > "$T/repo.want" << EOF
.
./.git
./.git/COMMIT_EDITMSG
./.git/HEAD
./.git/config
./.git/index
./.git/logs
./.git/logs/HEAD
./.git/logs/refs
./.git/logs/refs/heads
./.git/logs/refs/heads/side
./.git/logs/refs/heads/trunk
./.git/objects
./.git/objects/0c
./.git/objects/0c/2aa38e0600e0d2df09c2f84664d8a14f899879
./.git/objects/0e
./.git/objects/0e/d7a00e9bcf57567e285d89ab0be8f131c4fc42
./.git/objects/11
./.git/objects/11/ee6916213c7b2f8521411067a004769df27a1f
./.git/objects/1c
./.git/objects/1c/59427adc4b205a270d8f810310394962e79a8b
./.git/objects/2d
./.git/objects/2d/00bd505971a8bc7318d98e003aee708a367c85
./.git/objects/a7
./.git/objects/a7/459602fed71b966ceedc2aaa69695071c107ae
./.git/objects/ba
./.git/objects/ba/056904dc4aea9520d18e5fc2c9a09c72a86ae3
./.git/objects/db
./.git/objects/db/c3906de0922f52f09912e7b05cb53043df2737
./.git/objects/e0
./.git/objects/e0/f5be98a7eb94574ecf5628e52db4977c4a8f6e
./.git/objects/e5
./.git/objects/e5/c5c5583f49a34e86ce622b59363df99e09d4c6
./.git/objects/info
./.git/objects/pack
./.git/refs
./.git/refs/heads
./.git/refs/heads/side
./.git/refs/heads/trunk
./.git/refs/tags
./.git/refs/tags/v1
./notes-long-name.txt
./second-file.txt
EOF
( cd "$T/repo" && find . -print > "$T/repo.files" ) ||
  { echo "SMOKE FAIL: find in $T/repo failed"; exit 1; }
sort "$T/repo.files" > "$T/repo.sorted"
sort "$T/repo.want" > "$T/repo.wanted"
cmp "$T/repo.sorted" "$T/repo.wanted" || {
  echo "SMOKE FAIL: git made other files than the ones this recipe removes by name (< made, > expected):"
  diff "$T/repo.sorted" "$T/repo.wanted" || true
  exit 1
}

# 0d. The manual pages, made fit for HP's nroff and formatted the way HP's
# man does it. Each has a phrase with a quote in it and one from a line
# that is not filled; tigrc.5 and tigmanual.7 have tables. One table of
# each has more text blocks than HP's tbl takes in a table (66 and 64; it
# takes 62 and quits at the next with "Too many text block diversions"),
# which is where the first run of this recipe stopped (queue job 278).
# tools/man-hpux.pl writes such a table as two.
manfix tig.1 0 4 2 0
manfix tigrc.5 39 2 0 1
manfix tigmanual.7 9 4 0 0
mancheck "$K/man/tig.1" NOTES \
  'tig blame [options] [rev] [--] path' \
  'tig [options] [revisions] [--] [paths]' \
  '/opt/tig/etc/tigrc' '/opt/git/etc/gitconfig' \
  "diff view's underlying git-show(1) command"
mancheck "$K/man/tigrc.5" NOTES \
  'set main-view-date-format = "%Y-%m-%d %H:%M"' \
  'source ~/.tig/keybindings.tigrc' \
  'set blame-view = date:default author:full' \
  "bind generic o/ @sh -c \"printf '%s' %(commit) | pbcopy\""
mancheck "$K/man/tigmanual.7" NOTES \
  '$ TIG_DIFF_OPTS="--relative-date" tig' \
  '$ tig --all --since=1.week -- Makefile' \
  'either POSIX.2 "extended" REs' \
  'Switch to help view'

# 0e. The patch. /usr/bin/patch reads context diffs.
cd "$SRC"
/usr/bin/patch -p0 < "$R/tig-hpux.patch" > "$K/patch.out" 2>&1 ||
  { cat "$K/patch.out"; echo "FAIL: tig-hpux.patch did not apply"; exit 1; }
cat "$K/patch.out"
for d in src compat; do
  if ls $d/*.rej > /dev/null 2>&1; then
    ls $d/*.rej
    echo "FAIL: tig-hpux.patch left rejects"
    exit 1
  fi
done
for f in src/view.c src/ui.c src/io.c src/tig.c compat/setenv.c; do
  eq "$(grep -c 'HP-UX 11.11 trap' $f || true)" "1" "places of tig-hpux.patch in $f"
done
# Every printf format in the sources that the libc of 11.11 cannot print.
# Four lines are left after the patch, and none of them is a curses call:
# those go to the vsnprintf of the libc from inside libncursesw.a. The
# four reach the printf of tools/hpuxc99.c (two fprintf() of a debugging
# dump, warn() and success()).
"$PERL" -ne 'print "$ARGV: $_" if !m{^\s*/?\*} && /%[-+ #0-9.*]*(?:hh|[jtz])[diouxX]/' \
  src/*.c compat/*.c include/tig/*.h > "$K/c99.lines"
cat "$K/c99.lines"
eq "$(wc -l < "$K/c99.lines" | tr -d ' ')" "4" \
  "source lines with a C99-only printf format (display.c 2, options.c 1, search.c 1)"
eq "$(grep -c 'printw' "$K/c99.lines" || true)" "0" "curses calls with a C99-only printf format"
# The Makefile has a rule that runs ./autogen.sh when configure is older
# than configure.ac. The files of the archive have one time; these three
# are made the newest so that it stays that way.
touch aclocal.m4 configure config.h.in

# 0f. The printf of the build, and the directories configure and the
# compiler look into: links to one archive each and to its headers, and
# the <sys/select.h> this host does not have (tig.h includes it; select()
# is declared in <sys/time.h> here).
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
grep -v '^#define iconv' "$C99/hpuxc99.h" > "$K/hpuxc99-printf.h" ||
  { echo "FAIL: nothing of $C99/hpuxc99.h is left"; exit 1; }
eq "$(grep -c '^#define ' "$K/hpuxc99-printf.h" || true)" "8" "defines in hpuxc99-printf.h"
printf '%s\n' '/* recipes/tig: HP-UX 11.11 has no <sys/select.h>. */' \
  '#include <sys/types.h>' '#include <sys/time.h>' > "$K/inc/sys/select.h"
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncursesw.a"
ln -s "$NC/include" "$K/nc/include/ncursesw"
ln -s "$ICONV/lib/libiconv.a" "$K/iconv/lib/libiconv.a"
ln -s "$ICONV/include/iconv.h" "$K/iconv/include/iconv.h"
BCPP="-include $K/hpuxc99-printf.h -D_REENTRANT -I$K/inc"
CURSESI="-I$K/nc/include -I$K/nc/include/ncursesw"
RLCPP=
RLOPT=--without-readline
RLPROBE=
RLLIB=
if [ "$USE_RL" = yes ]; then
  mkdir -p "$K/rl/lib" "$K/rl/include"
  ln -s "$RLP/lib/libreadline.a" "$K/rl/lib/libreadline.a"
  ln -s "$RLP/include/readline" "$K/rl/include/readline"
  RLCPP=" -I$K/rl/include"
  RLOPT="--with-readline=$K/rl"
  RLPROBE="-DPROBE_READLINE -L$K/rl/lib"
  RLLIB=-lreadline
fi
echo "archives: $NC/lib/libncursesw.a $ICONV/lib/libiconv.a readline: $USE_RL $RLP"
ncver=$("$GAWK" '$1 == "#define" && $2 == "NCURSES_VERSION" { gsub(/"/, "", $3); print $3 }' "$NC/include/curses.h")
ncpatch=$("$GAWK" '$1 == "#define" && $2 == "NCURSES_VERSION_PATCH" { print $3 }' "$NC/include/curses.h")
if [ -z "$ncver" ] || [ -z "$ncpatch" ]; then
  echo "FAIL: no NCURSES_VERSION and NCURSES_VERSION_PATCH in $NC/include/curses.h: [$ncver] [$ncpatch]"
  exit 1
fi

# 0g. The probe: tig-probe.c with the flags of the build and the four
# compat files of tig, linked in the order the build links tig. A function
# of curses or readline that tig calls and the archives do not have stops
# it here.
"$CC" -O2 $BCPP$RLCPP -D_GNU_SOURCE $CURSESI -I"$K/iconv/include" \
  -DNO_SETENV -DNO_MKSTEMPS -DNO_STRNDUP -DNO_WORDEXP -I"$SRC/compat" $RLPROBE \
  -o "$T/probe" "$R/tig-probe.c" compat/setenv.c compat/mkstemps.c compat/strndup.c compat/wordexp.c \
  -L"$C99" -L"$K/nc/lib" -L"$K/iconv/lib" -lhpuxc99 $RLLIB -lncursesw -liconv > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: tig-probe.c did not compile and link with the flags of the build."
  echo "FAIL: (when it is readline and libncursesw.a that do not go together: USE_RL=no in this recipe)"
  exit 1
}
cat "$T/probe.err"
cd "$T"
rc=0
"$PERL" "$RUN" file 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" "$T/home" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
cat > "$T/probe.want" << EOF
probe: snprintf "%s:%zu: %s" = 13 [tigrc:2: text]
probe: snprintf search message = 31 [Line 3 matches 'First' (1 of 1)]
probe: snprintf(NULL, 0) = 9
probe: snprintf(small, 4, "abcdefgh") = 8 [abc]
probe: snprintf "%lld %s" = 10 [42 seconds]
probe: gmtime_r and strftime: 2026-01-02 03:04
probe: localtime_r and strftime: 2026-01-02 03:04
probe: gettimeofday=0 after 2025: 1
probe: before setenv: child sees (not there)
probe: setenv set (0): child sees [one]
probe: getenv after setenv: one
probe: setenv reset, longer (0): child sees [a-longer-value]
probe: setenv reset, shorter (0): child sees [b]
probe: setenv without replace (0): child sees [b]
probe: setenv to the empty text, tig's unset (0): child sees []
probe: putenv in the child after setenv (0): child sees [from-putenv] and [two]
probe: setenv of HOME (0): child sees the new one
probe: wordexp("~/.tigrc") is \$HOME/.tigrc: 1
probe: strndup = [abc]
probe: mkstemps made a file that ends in .txt: 1
probe: curses.h is ncurses $ncver patch $ncpatch
probe: setupterm(vt100) = 0, 1
probe: tgetent(vt100) = 1
probe: iconv_open(roman8//TRANSLIT, UTF-8) ok
probe: UTF-8 63 61 66 c3 a9 as roman8: 63 61 66 c5
probe: iconv_open for the codeset of this locale: ok
probe: done
EOF
if [ "$USE_RL" = yes ]; then
  cat >> "$T/probe.want" << 'EOF'
probe: readline 8.3, 0x0803
probe: history written (0) and read back (0): probe-word
EOF
fi
"$PERL" -e 'open my $g, "<", $ARGV[0] or die "no $ARGV[0]\n"; my %got = map { chomp; ($_ => 1) } <$g>; open my $w, "<", $ARGV[1] or die "no $ARGV[1]\n"; my $bad = 0; while (<$w>) { chomp; next if $got{$_}; print "the probe did not print [$_]\n"; $bad = 1 } exit $bad' "$T/probe.out" "$T/probe.want" ||
  { echo "FAIL: this host does not answer tig-probe.c the way the recipe was written for"; exit 1; }
eq "$rc" "0" "exit status of the probe"

# ---------------------------------------------------------------------
# configure and make.
cd "$SRC"
echo "== configure: $(date)"
# CURSES_LIBS is left to configure (its own -lncursesw test). The
# pkg-config is the pkgconf depot's, with the empty $K/nopc as the only
# place it searches, so it knows no ncursesw; the four ac_cv_func are what
# this libc has not (wordexp: see the head of this file).
CC="$CC" CFLAGS="-O2" CPPFLAGS="$BCPP$RLCPP" \
  LDFLAGS="-L$C99 -L$K/nc/lib" LIBS="-lhpuxc99" \
  CURSES_CFLAGS="$CURSESI" AWK="$GAWK" \
  PKG_CONFIG="$PKGCONF" PKG_CONFIG_LIBDIR="$K/nopc" PKG_CONFIG_PATH= \
  ./configure --prefix=/opt/tig --sysconfdir=/opt/tig/etc --without-pcre \
  --with-libiconv="$K/iconv" $RLOPT \
  ac_cv_func_mkstemps=no ac_cv_func_setenv=no ac_cv_func_strndup=no ac_cv_func_wordexp=no \
  bash_cv_termcap_lib=libncursesw > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
tail -n 15 configure.out
# What configure decided.
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LDLIBS|sysconfdir) =|NO_[A-Z]* = y' config.make || true
for n in NO_MKSTEMPS NO_SETENV NO_STRNDUP NO_WORDEXP; do
  eq "$(grep -c "^ *$n *= *y" config.make || true)" "1" "$n = y in config.make"
done
eq "$(grep -c '^sysconfdir = /opt/tig/etc$' config.make || true)" "1" "sysconfdir = /opt/tig/etc in config.make"
libs=$(grep '^LDLIBS = ' config.make) || { echo "FAIL: no LDLIBS line in config.make"; exit 1; }
for w in -lhpuxc99 -lncursesw -liconv; do
  case " $libs " in
    *" $w "*) ;;
    *) echo "FAIL: no $w in the LDLIBS line of config.make"; exit 1 ;;
  esac
done
for w in -lcurses -lHcurses -ltermcap -lpcre -lpcre2-8 -lpcreposix -lssl -lcrypto; do
  case " $libs " in
    *" $w "*) echo "FAIL: $w in the LDLIBS line of config.make"; exit 1 ;;
  esac
done
grep -E 'HAVE_NCURSESW|HAVE_READLINE|HAVE_PCRE|HAVE_DECL_ENVIRON|ICONV_CONST|HAVE_EXECINFO_H|HAVE_PATHS_H|HAVE_GETTIMEOFDAY|HAVE_SYS_TIME_H' config.h || true
eq "$(grep -c '^#define HAVE_NCURSESW_CURSES_H 1' config.h || true)" "1" "HAVE_NCURSESW_CURSES_H in config.h"
eq "$(grep -c '^#define HAVE_PCRE' config.h || true)" "0" "HAVE_PCRE and HAVE_PCRE2 in config.h"
if [ "$USE_RL" = yes ]; then
  eq "$(grep -c '^#define HAVE_READLINE 1' config.h || true)" "1" "HAVE_READLINE in config.h (USE_RL=yes)"
  case " $libs " in
    *" -lreadline "*) ;;
    *) echo "FAIL: no -lreadline in the LDLIBS line of config.make"; exit 1 ;;
  esac
else
  eq "$(grep -c '^#define HAVE_READLINE' config.h || true)" "0" "HAVE_READLINE in config.h (USE_RL=no)"
fi

# The built-in configuration: the tigrc of the archive as a C string, the
# way tools/make-builtin-config.sh writes it with GNU sed (comments and
# empty lines out, backslashes and quotes escaped, a run of tabs as one).
# Newer than tigrc and than that script, so make leaves it alone.
"$PERL" -e 'open my $in, "<", $ARGV[0] or die "no $ARGV[0]\n";
print "/* Generated by tools/make-builtin-config.sh */\n";
print "const char *builtin_config =\n";
while (<$in>) {
    chomp;
    s/[ \t\r\f\x0b]*#.*//;
    s/\\/\\\\/g;
    s/"/\\"/g;
    s/\t+/\t/g;
    s/^[ \t]+//;
    s/[ \t]+$//;
    next if $_ eq "";
    print "\t\"$_\\n\"\n";
}
print ";\n";' tigrc > src/builtin-config.c ||
  { echo "FAIL: src/builtin-config.c was not written"; exit 1; }
eq "$(cksum < src/builtin-config.c | awk '{ print $1, $2 }')" "3381803893 11432" \
  "cksum and size of src/builtin-config.c"

echo "== make: $(date)"
# SED and TAR: the Makefile asks "which gsed" and takes any answer as a
# yes, and HP's which answers "no gsed in ..." on standard output. Nothing
# made here uses either.
"$MAKE" -j1 V=1 SED=sed TAR=tar src/tig > make.out 2>&1 ||
  { tail -n 40 make.out; echo "FAIL: make src/tig"; exit 1; }
echo "== make done: $(date)"
tail -n 3 make.out
# What the compiler and ld said, for the log: a warning is no failure.
grep 'warning:' make.out || true
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
# A function called without a declaration that takes or returns more than
# an int or a pointer is a failure (tools/make-implicit.sh).
sh /sd/xfer/tools/make-implicit.sh make.out
eq "$(grep -c 'make-builtin-config' make.out || true)" "0" "runs of tools/make-builtin-config.sh in make.out"
ncomp=$(grep -c ' -c -o ' make.out || true)
nhdr=$(grep ' -c -o ' make.out | grep -c 'hpuxc99-printf.h' || true)
echo "compiles: $ncomp, with the printf header: $nhdr"
if [ "$ncomp" -lt 30 ] || [ "$ncomp" != "$nhdr" ]; then
  echo "FAIL: $ncomp compile lines in make.out, $nhdr of them with -include hpuxc99-printf.h"
  exit 1
fi
[ -x src/tig ] || { echo "FAIL: make left no src/tig"; exit 1; }

# ---------------------------------------------------------------------
# The stage.
echo "== stage: $(date)"
mkdir -p "$P/bin" "$P/etc" "$P/share/man/man1" "$P/share/man/man5" "$P/share/man/man7" "$P/share/doc/tig"
# Not stripped: the depot gates read the symbols.
cp src/tig "$X"
chmod 755 "$X"
cp tigrc "$P/etc/tigrc"
cp "$K/man/tig.1" "$P/share/man/man1/tig.1"
cp "$K/man/tigrc.5" "$P/share/man/man5/tigrc.5"
cp "$K/man/tigmanual.7" "$P/share/man/man7/tigmanual.7"
cp COPYING "$P/share/doc/tig/COPYING"
cat > "$P/share/doc/tig/README.hpux" << 'EOF'
tig 2.6.1 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from https://github.com/jonas/tig/releases/download/tig-2.6.1/tig-2.6.1.tar.gz
by recipes/tig/build.sh of the hpux-depots repository.

What it needs at run time

  git      tig shows what git prints. It starts the program "git" that PATH
           finds, for every view; no path of git is compiled in. This depot
           does not contain git: install the git depot (/opt/git) and have
           /opt/git/bin or /usr/local/bin in PATH. Without a git, and
           outside a repository, tig says "tig: Not a git repository" and
           ends with status 1.
  terminfo ncurses 6.6 is linked in and reads the description of $TERM
           from /opt/ncurses/share/terminfo (the ncurses depot), or from
           $TERMINFO.

It loads the libc and nothing else: ncursesw and GNU libiconv are linked
in statically, and so is readline when "tig --version" names it. PCRE is
not: searches take the extended regular expressions of regcomp(3C).

Files

  /opt/tig/etc/tigrc   the system configuration: the default settings and
                       key bindings. The same text is compiled into tig,
                       which uses it when the file is not there, so the
                       file may be edited or removed. TIGRC_SYSTEM names
                       another file; set to nothing it selects the
                       built-in text.
  ~/.tigrc             the user's configuration, or
                       $XDG_CONFIG_HOME/tig/config, ~/.config/tig/config
                       (tig(1), FILES). TIGRC_USER names another file.
  ~/.tig_history       what was typed at tig's prompts, written when tig
                       ends. Only a tig with readline keeps it. It is
                       ~/.local/share/tig/history when that directory
                       exists; "set history-size = 0" turns it off.
  tig(1), tigrc(5), tigmanual(7)   /usr/local/man has links to them.

On this system

  - The C locale of HP-UX is roman8. tig takes the text of git as UTF-8
    and converts what it draws to the codeset of the locale with GNU
    libiconv (//TRANSLIT). For UTF-8 on the screen use a UTF-8 locale,
    for example LANG=en_US.utf8, and a terminal that shows UTF-8.
  - "set line-graphics = ascii" in ~/.tigrc draws the commit graph with
    plain characters, for a terminal without line-drawing characters.
  - In a path of a configuration file ("source ~/file") a leading "~" is
    $HOME. "~user" is not expanded: this build uses tig's own wordexp().
  - The functions this libc lacks come from tig's compat directory
    (setenv, mkstemps, strndup), flock() for the TIG_TRACE file is made
    with fcntl(), and printf with "%zu" goes through tools/hpuxc99.c.
    The changes to the source are in recipes/tig/hpux.patch.
  - tig's own test suite was not run on this system. The recipe ran tig
    in a terminal on a small repository: main, diff, tree, refs, help and
    blame views, a search, the pager mode and a changed key binding.
EOF
chmod 644 "$P/etc/tigrc" "$P/share/man/man1/tig.1" "$P/share/man/man5/tigrc.5" \
  "$P/share/man/man7/tigmanual.7" "$P/share/doc/tig/COPYING" "$P/share/doc/tig/README.hpux"
cmp tigrc "$P/etc/tigrc"
cd "$T"
cat > "$T/files.want" << 'EOF'
bin/tig
etc/tigrc
share/doc/tig/COPYING
share/doc/tig/README.hpux
share/man/man1/tig.1
share/man/man5/tigrc.5
share/man/man7/tigmanual.7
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
  "shared libraries of tig other than libc and libdld"

# ---------------------------------------------------------------------
# The smoke test. Nothing leaves this host: no remote, no fetch, no clone.
echo "== smoke test: $(date)"
# The user file of the test. Plain characters for the graph, the split of
# Enter always one view above the other, and a date format of the test's
# own in the main view. mouse is "no" already; said once more.
cat > "$T/tigrc.test" << 'EOF'
set line-graphics = ascii
set mouse = no
set vertical-split = horizontal
set main-view-date = custom
set main-view-date-format = "%Y-%m-%d %H:%M"
EOF
# The same, the commit names shown, and h for another view than help.
cat > "$T/tigrc.keys" << 'EOF'
set line-graphics = ascii
set mouse = no
set vertical-split = horizontal
set main-view-date = custom
set main-view-date-format = "%Y-%m-%d %H:%M"
set main-view-id = yes
bind generic h view-refs
EOF
# A command tig does not have, in line 2.
cat > "$T/tigrc.bad" << 'EOF'
set mouse = no
frobnicate yes
EOF

# 1. --version names the release and the libraries; --help ends with 0.
rc=0
tigfile --version > "$T/ver.out" 2> "$T/ver.err" || rc=$?
cat "$T/ver.out" "$T/ver.err"
eq "$rc" "0" "exit status of tig --version"
empty "$T/ver.err" "the standard error of tig --version"
printf '%s\n' "tig version $VER" "ncursesw version $ncver.$ncpatch" > "$T/ver.want"
if [ "$USE_RL" = yes ]; then
  printf '%s\n' "readline version 8.3" >> "$T/ver.want"
fi
cmp "$T/ver.out" "$T/ver.want" ||
  { echo "SMOKE FAIL: tig --version printed the lines above, want:"; cat "$T/ver.want"; exit 1; }
rc=0
tigfile --help > "$T/help.out" 2> "$T/help.err" || rc=$?
eq "$rc" "0" "exit status of tig --help"
empty "$T/help.err" "the standard error of tig --help"
head -n 8 "$T/help.out"
for w in '^tig 2\.6\.1 *$' '^Usage: tig  *\[options\] \[revs\] \[--\] \[paths\]$' \
    '^   or: tig blame  *\[options\] \[rev\] \[--\] path$' '^  -v, --version  *Show version and exit$'; do
  grep -e "$w" "$T/help.out" > /dev/null ||
    { echo "SMOKE FAIL: tig --help has no line like [$w]"; exit 1; }
done

# 2. The manual pages of the stage are the ones formatted before the
# compile (0d).
cmp "$K/man/tig.1" "$P/share/man/man1/tig.1"
cmp "$K/man/tigrc.5" "$P/share/man/man5/tigrc.5"
cmp "$K/man/tigmanual.7" "$P/share/man/man7/tigmanual.7"

# 3. and 4. tig in the repository, with the staged tigrc. The main view:
# three commits, newest first, each with the date in the format of
# tigrc.test, the author, the name of its branch or tag and its subject,
# and the title line under them, which names the view and counts.
tigpane m1 "$T/repo" "$P/etc/tigrc" "$T/tigrc.test" "$X"
waitpane '^\[main\] .*commit 1 of 3' "tig drew no main view with its title line"
waitpane '2026-01-04 03:04  *hpux-depots test .*trunk.*Third subject appends a line' "no line of the newest commit in the main view"
waitpane '2026-01-03 03:04  *hpux-depots test .*side.*Second subject adds another file' "no line of the second commit in the main view"
waitpane '2026-01-02 03:04  *hpux-depots test .*v1.*First subject adds the notes file' "no line of the oldest commit in the main view"
shot "the main view"
eq "$(awk '/Third subject appends a line/ { a = NR } /Second subject adds another file/ { b = NR } /First subject adds the notes file/ { c = NR } END { if (a && b && c && a < b && b < c) print "newest first"; else print "lines " a " " b " " c }' "$T/screen.txt")" \
  "newest first" "the order of the three commits in the main view"
eq "$(grep -c '^11ee691 ' "$T/screen.txt" || true)" "0" "lines of the main view that begin with a commit name (main-view-id is off)"
# Enter: the diff of the commit under the cursor, in a second view below.
# The first page is the head of "git show"; Space turns the pages down to
# the one added line.
key Enter
waitpane '^\[diff\] ' "Enter in the main view opened no diff view"
waitpane "^commit $H3" "the diff view does not begin with the commit"
cp /dev/null "$T/diff.screens"
n=0
while :; do
  pane >> "$T/diff.screens"
  if grep '^ *+line three *$' "$T/diff.screens" > /dev/null; then
    break
  fi
  n=$((n + 1))
  if [ $n -gt 6 ]; then
    cat "$T/diff.screens"
    echo "SMOKE FAIL: no line '+line three' in the diff view after six pages"
    exit 1
  fi
  key Space
  sleep 2
done
cat "$T/diff.screens"
grep '^ *diff --git a/notes-long-name.txt b/notes-long-name.txt *$' "$T/diff.screens" > /dev/null ||
  { echo "SMOKE FAIL: no line 'diff --git a/notes-long-name.txt b/notes-long-name.txt' in the diff view"; exit 1; }
grep '^\[main\] ' "$T/diff.screens" > /dev/null ||
  { echo "SMOKE FAIL: the main view is not on the screen above the diff view"; exit 1; }
# q closes the diff view.
key q
waitgone '^\[diff\] ' "q did not close the diff view"
waitpane '^\[main\] .*commit 1 of 3' "no main view after q"
# t: the tree of the commit, its two files.
key t
waitpane '^\[tree\] ' "t opened no tree view"
waitpane 'notes-long-name\.txt' "the tree view does not list notes-long-name.txt"
waitpane 'second-file\.txt' "the tree view does not list second-file.txt"
shot "the tree view"
# r: the references, each with the subject of its commit.
key r
waitpane '^\[refs\] ' "r opened no refs view"
# A line of the refs view is the date with its zone, the author, the name
# and the subject, and the pane is 80 columns: the subject is cut after 25
# letters ("Third subject appends a l"). The fourth run of this recipe
# (queue job 286) waited for whole subjects here; its screen was right.
waitpane 'trunk  *Third subject appends' "the refs view does not list the branch trunk"
waitpane 'side  *Second subject adds' "the refs view does not list the branch side"
waitpane 'v1  *First subject adds' "the refs view does not list the tag v1"
shot "the refs view"
# h: the help view, which lists the bindings of the tigrc that was read.
key h
waitpane '^\[help\] ' "h opened no help view"
waitpane 'Quick reference for tig keybindings:' "the help view has no first line"
waitpane ' m  *view-main  *Show main view' "the help view does not list the key m"
shot "the help view"
# m: the main view again. Then a search for a word of the oldest subject:
# the cursor goes to the third line, and the status line says so.
key m
waitpane '^\[main\] .*commit 1 of 3' "m did not show the main view"
key /
sleep 1
key -l "First"
key Enter
waitpane "Line 3 matches 'First' (1 of 1)" "the search for First did not report its match"
waitpane '^\[main\] .*commit 3 of 3' "the cursor is not on the third commit after the search"
shot "the main view after the search"
# Q ends tig.
key Q
ended m1 0 "tig in the repository"
empty "$T/m1.err" "the standard error of tig in the repository"
if [ "$USE_RL" = yes ]; then
  # readline wrote the history of the prompt when tig ended.
  eq "$(grep -c '^First$' "$T/home/.tig_history" || true)" "1" "lines First in the history file $T/home/.tig_history"
fi

# The same start with no system tigrc at all: the settings and the key
# bindings (Q among them) are the ones compiled in.
tigpane bi "$T/repo" "" "$T/tigrc.test" "$X"
waitpane '^\[main\] .*commit 1 of 3' "tig with the built-in configuration drew no main view"
waitpane '2026-01-04 03:04  *hpux-depots test .*Third subject appends a line' "no line of the newest commit with the built-in configuration"
shot "the main view with the built-in configuration"
key h
waitpane ' m  *view-main  *Show main view' "the help view of the built-in configuration does not list the key m"
key Q
ended bi 0 "tig with the built-in configuration"
empty "$T/bi.err" "the standard error of tig with the built-in configuration"

# And in a UTF-8 locale, whose codeset this host calls "utf8".
tigpane u8 "$T/repo" "$P/etc/tigrc" "$T/tigrc.test" LC_ALL=en_US.utf8 "$X"
waitpane '^\[main\] .*commit 1 of 3' "tig in en_US.utf8 drew no main view"
waitpane '2026-01-04 03:04  *hpux-depots test .*Third subject appends a line' "no line of the newest commit in en_US.utf8"
shot "the main view in en_US.utf8"
key Q
ended u8 0 "tig in en_US.utf8"
empty "$T/u8.err" "the standard error of tig in en_US.utf8"

# 5. tig blame: each line of the file with the short name of the commit
# that wrote it.
tigpane bl "$T/repo" "$P/etc/tigrc" "$T/tigrc.test" "$X" blame notes-long-name.txt
waitpane '^\[blame\] ' "tig blame drew no blame view"
waitpane 'ba05690.*hpux-depots test.*line one' "the blame view does not give line one to the first commit"
waitpane 'a745960.*hpux-depots test.*line two' "the blame view does not give line two to the second commit"
waitpane '11ee691.*hpux-depots test.*line three' "the blame view does not give line three to the third commit"
shot "the blame view"
key Q
ended bl 0 "tig blame"
empty "$T/bl.err" "the standard error of tig blame"

# 6. The pager mode: the three subjects from a pipe. git is on the left
# of the pipe, under tig-run.pl too, and its status is kept in a file.
newpane pg
gofile pg "{ $PERL $RUN file 60 $T/repo $T/home PATH=$TPATH $GIT log --format=%s 2> $T/pg-git.err; echo \$? > $T/pg-git.rc; } | $PERL $RUN tty 600 $T/repo $T/home PATH=$TPATH TIGRC_SYSTEM=$P/etc/tigrc TIGRC_USER=$T/tigrc.test $X 2> $T/pg.err"
key "sh $T/go-pg.sh" Enter
waitpane '^\[pager\]' "tig drew no pager view for the text of a pipe"
waitpane 'Third subject appends a line' "the pager view does not show the first line of the pipe"
waitpane 'First subject adds the notes file' "the pager view does not show the last line of the pipe"
shot "the pager view"
eq "$(awk '/Third subject appends a line/ { a = NR } /Second subject adds another file/ { b = NR } /First subject adds the notes file/ { c = NR } END { if (a && b && c && a < b && b < c) print "in order"; else print "lines " a " " b " " c }' "$T/screen.txt")" \
  "in order" "the three lines of the pipe in the pager view"
# q closes the only view, and that ends tig.
key q
ended pg 0 "tig as a pager"
empty "$T/pg.err" "the standard error of tig as a pager"
empty "$T/pg-git.err" "the standard error of git log on the left of the pipe"
eq "$(cat "$T/pg-git.rc")" "0" "exit status of git log on the left of the pipe"

# 7. Outside a repository: the message, status 1, and nothing drawn
# (standard output is a file here and stays empty).
newpane nr
gofile nr "$PERL $RUN tty 120 $T/empty-directory $T/home PATH=$TPATH TIGRC_SYSTEM=$P/etc/tigrc TIGRC_USER=$T/tigrc.test $X > $T/nr.out 2> $T/nr.err"
key "sh $T/go-nr.sh" Enter
ended nr 1 "tig outside a repository"
cat "$T/nr.err"
empty "$T/nr.out" "the standard output of tig outside a repository"
eq "$(cat "$T/nr.err")" "tig: Not a git repository" "the message of tig outside a repository"

# 8. In the repository, with a PATH that has no git: tig cannot start
# git, says the same and ends with 1.
newpane ng
gofile ng "$PERL $RUN tty 120 $T/repo $T/home PATH=$T/empty-directory TIGRC_SYSTEM=$P/etc/tigrc TIGRC_USER=$T/tigrc.test $X > $T/ng.out 2> $T/ng.err"
key "sh $T/go-ng.sh" Enter
ended ng 1 "tig without a git in PATH"
cat "$T/ng.err"
empty "$T/ng.out" "the standard output of tig without a git in PATH"
eq "$(cat "$T/ng.err")" "tig: Not a git repository" "the message of tig without a git in PATH"

# 9. A user file with one more "set" and a "bind": the commit names are
# in the main view, and h shows the references where it showed the help.
tigpane ky "$T/repo" "$P/etc/tigrc" "$T/tigrc.keys" "$X"
waitpane '^\[main\] .*commit 1 of 3' "tig with tigrc.keys drew no main view"
# With the commit name in front, the line of the newest commit is 80
# letters and the one of the oldest is 82: the end of a subject can be off
# the pane, so its first words are asked for.
waitpane '11ee691 .*2026-01-04 03:04.*Third subject appends' "set main-view-id = yes did not put the commit name in front of the newest commit"
waitpane 'ba05690 .*2026-01-02 03:04.*First subject adds the notes' "set main-view-id = yes did not put the commit name in front of the oldest commit"
shot "the main view with main-view-id"
key h
waitpane '^\[refs\] ' "h, bound to view-refs, did not show the refs view"
shot "the view that h opens with tigrc.keys"
eq "$(grep -c '^\[help\] ' "$T/screen.txt" || true)" "0" "help views on the screen after h with tigrc.keys"
key Q
ended ky 0 "tig with tigrc.keys"
empty "$T/ky.err" "the standard error of tig with tigrc.keys"
# A user file with a command tig does not have: a warning with the name
# of the file and the number of the line, and tig goes on. Outside a
# repository, so that it ends by itself.
newpane bd
gofile bd "$PERL $RUN tty 120 $T/empty-directory $T/home PATH=$TPATH TIGRC_SYSTEM=$P/etc/tigrc TIGRC_USER=$T/tigrc.bad $X > $T/bd.out 2> $T/bd.err"
key "sh $T/go-bd.sh" Enter
ended bd 1 "tig with tigrc.bad"
cat "$T/bd.err"
empty "$T/bd.out" "the standard output of tig with tigrc.bad"
printf '%s\n' "tig warning: $T/tigrc.bad:2: Unknown option command: frobnicate" \
  "tig warning: Errors while loading $T/tigrc.bad." "tig: Not a git repository" > "$T/bd.want"
cmp "$T/bd.err" "$T/bd.want" ||
  { echo "SMOKE FAIL: tig with tigrc.bad wrote the lines above to standard error, want:"; cat "$T/bd.want"; exit 1; }
"$TM" -S "$T/tmux.sock" kill-server

# 10. What the test left in its HOME: the two files it wrote there, the
# history of the panes' shell and, with readline, tig's history. Then
# everything goes, by name.
ls -la "$T/home"
ls -a "$T/home" > "$T/home.list"
for f in $(cat "$T/home.list"); do
  case "$f" in
    .|..|gitconfig|inputrc|sh_history|.sh_history) ;;
    .tig_history)
      if [ "$USE_RL" != yes ]; then
        echo "SMOKE FAIL: $T/home/.tig_history from a tig without readline"
        exit 1
      fi ;;
    *) echo "SMOKE FAIL: the test left $f in its HOME $T/home"; exit 1 ;;
  esac
done
# The repository is as git made it: tig wrote nothing new into it.
( cd "$T/repo" && find . -print > "$T/repo.files" ) ||
  { echo "SMOKE FAIL: find in $T/repo failed"; exit 1; }
sort "$T/repo.files" > "$T/repo.sorted"
cmp "$T/repo.sorted" "$T/repo.wanted" || {
  echo "SMOKE FAIL: the repository has other files after the test (< now, > before):"
  diff "$T/repo.sorted" "$T/repo.wanted" || true
  exit 1
}
for f in .git/COMMIT_EDITMSG .git/HEAD .git/config .git/index \
    .git/logs/HEAD .git/logs/refs/heads/side .git/logs/refs/heads/trunk \
    .git/objects/0c/2aa38e0600e0d2df09c2f84664d8a14f899879 \
    .git/objects/0e/d7a00e9bcf57567e285d89ab0be8f131c4fc42 \
    .git/objects/11/ee6916213c7b2f8521411067a004769df27a1f \
    .git/objects/1c/59427adc4b205a270d8f810310394962e79a8b \
    .git/objects/2d/00bd505971a8bc7318d98e003aee708a367c85 \
    .git/objects/a7/459602fed71b966ceedc2aaa69695071c107ae \
    .git/objects/ba/056904dc4aea9520d18e5fc2c9a09c72a86ae3 \
    .git/objects/db/c3906de0922f52f09912e7b05cb53043df2737 \
    .git/objects/e0/f5be98a7eb94574ecf5628e52db4977c4a8f6e \
    .git/objects/e5/c5c5583f49a34e86ce622b59363df99e09d4c6 \
    .git/refs/heads/side .git/refs/heads/trunk .git/refs/tags/v1 \
    notes-long-name.txt second-file.txt; do
  rm -f "${T:?}/repo/$f"
done
for d in .git/logs/refs/heads .git/logs/refs .git/logs \
    .git/objects/0c .git/objects/0e .git/objects/11 .git/objects/1c \
    .git/objects/2d .git/objects/a7 .git/objects/ba .git/objects/db \
    .git/objects/e0 .git/objects/e5 .git/objects/info .git/objects/pack \
    .git/objects .git/refs/heads .git/refs/tags .git/refs .git; do
  gone "$T/repo/$d"
done
gone "$T/repo"
for f in gitconfig inputrc sh_history .sh_history .tig_history; do
  rm -f "${T:?}/home/$f"
done
gone "$T/home"
gone "$T/git-template"
gone "$T/empty-directory"
for f in env.out env.want env.sorted env.wanted screen.txt diff.screens \
    hashes.out repo.want repo.files repo.sorted repo.wanted \
    man.err man.txt man.body probe probe.err probe.out probe.want \
    files.want files.txt tigrc.test tigrc.keys tigrc.bad \
    ver.out ver.err ver.want help.out help.err home.list \
    go-p0.sh go-m1.sh go-bi.sh go-u8.sh go-bl.sh go-pg.sh go-nr.sh \
    go-ng.sh go-ky.sh go-bd.sh m1.err bi.err u8.err bl.err pg.err \
    pg-git.err pg-git.rc nr.out nr.err ng.out ng.err ky.err \
    bd.out bd.err bd.want tmux.sock; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
gone "$T"
echo "== smoke test passed: $(date)"

# ---------------------------------------------------------------------
# The gates of every depot, and the depot.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
sh /sd/xfer/tools/depot-printf.sh "$P"
sh /sd/xfer/tools/depot-pread.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp "$R/tig.psf" "$PSF"
for cs in tig.configure tig.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/tig-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/tig-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/tig-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/tig-build.status
trap - EXIT
