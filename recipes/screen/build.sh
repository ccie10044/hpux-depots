#!/usr/bin/sh
# recipes/screen/build.sh: GNU Screen 5.0.4 for HP-UX 11.11 (PA-RISC, 32-bit
# SOM) with GCC 9.5.0. One depot, "screen", that installs under /opt/screen:
#
#   bin/screen                    ncursesw 6.6 is linked in; it loads the
#                                 libc only. No setuid and no setgid bit.
#   share/man/man1/screen.1
#   share/screen/utf8encodings/   18 tables for windows in another encoding
#                                 than the display's
#   share/doc/screen/             COPYING, README.hpux, and the two samples
#                                 of the release, etcscreenrc and screenrc
#
# Written on the workstation; built on its fourth run, 2026-12-26.
#
# Staged as /sd/xfer/recipes/build-screen.sh, with screen.psf,
# screen.configure, screen.unconfigure, screen-run.pl, screen-probe.c,
# screen-hpux.patch, screen-hpux-compat.c and screen-hpux-compat.h beside
# it, and the source as /sd/xfer/src/screen-5.0.4.tar.gz
# (https://ftp.gnu.org/gnu/screen/screen-5.0.4.tar.gz, sha256
# 8abd465f20e7f5e0eb506557bfdb8f9dea411667a34403aad20b6391c718aa21, the one
# Homebrew's formula publishes; the .sig beside it on ftp.gnu.org is a good
# signature of key 7832918905C6D316DFB54313898D726C87C5AFE3, Alexander
# Naumov, in the keyring the same site publishes, checked with gpgv).
#
# What was decided, and why:
#
# - No setuid bit. The Makefile's "make install" sets it (chmod 4755) and
#   changes the owner to root, so it is not used: the files are copied by
#   hand. Without it, sharing a session between two accounts (the "acladd"
#   and "multiuser" commands, "screen -x user/name") does not work, and
#   everything one user does with his own sessions does.
# - The socket directory is $HOME/.screen, the default of a Screen
#   configured without --enable-socket-dir, and SCREENDIR names another
#   one. Screen makes $HOME/.screen itself, with mode 700. The other
#   choice is a directory like /tmp/screens/S-user, which needs either the
#   setuid bit or a world-writable directory that root makes at each boot;
#   a depot that creates nothing outside /opt cannot give that.
# - No utmp entries (--disable-utmp), so that a window does not show up in
#   who(1) and /etc/utmp is not opened. That switch leaves out the whole of
#   utmp.c; writing the file would need the setuid bit anyway. No PAM
#   (--disable-pam). crypt() cannot be switched off: configure ends without
#   it. It is in the libc, and Screen calls it only after "auth on" (or -P).
# - The system-wide file is /opt/screen/etc/screenrc
#   (--with-system_screenrc). The depot does not contain it.
# - --with-pty-rofs=yes: Screen does not change owner and mode of a slave
#   by itself. grantpt() has done that.
# - Curses is the static libncursesw.a of recipes/ncurses, found through a
#   directory that holds a link to the archive and nothing else (ld takes
#   libncursesw.sl first where it sees one). Screen asks tgetent() for 1,
#   which is what that archive answers; the terminal descriptions come from
#   /opt/ncurses/share/terminfo at run time.
# - hpux.patch, ten files, each place with a comment in the source that says
#   "HP-UX 11.11 trap". The larger ones: a pseudo-terminal is opened with
#   /dev/ptmx, grantpt(), unlockpt() and ptsname(), and the child pushes
#   ptem and ldterm onto its slave, which is also what makes it the
#   controlling terminal here; the server opens the terminal of an
#   attaching user with O_NOCTTY; one read that returns 0 is the end of a
#   window, whatever errno says; FILENAME_MAX is 14 in HP's headers and
#   Screen takes it for the size of a path; an answer to the question of
#   "auth on" does not end the server of a user who is not root;
#   -std=gnu17 in place of c17.
# - hpux-compat.c has the eight functions the libc has not: strlcpy(), strlcat(),
#   strndup(), setenv(), unsetenv(), explicit_bzero(), seteuid(),
#   setegid(), and a sleep in milliseconds.
# - doc/screen.1: the four places that name /etc/screenrc as the system
#   file say /opt/screen/etc/screenrc, and a dash that is not ASCII
#   becomes "\-".
# - The info pages are not in the archive as a finished file, only as
#   texinfo source, so there is none.
# - The release has three test programs. Two test the text buffer and the
#   conditions of the status line and need nothing but themselves; they are
#   built and run here with their own mock of malloc(), which reaches for
#   two names inside the GNU libc and gets stand-ins. The third wants the
#   script(1) of util-linux with its option -c and is not run.
#
# The smoke test runs the staged screen, with HOME, SCREENDIR and SCREENRC
# in the scratch directory, without a terminal and in panes of a tmux
# server of its own. The serial mode ("screen /dev/tty0p0 9600") is
# compiled in and not tried: that needs a real line, and this recipe opens
# no /dev/tty device of the host. Each session's server is a process of its
# own; its id is the first part of the name of its socket, and that is how
# the recipe stops it on every way out. When nobody is left to do that, the
# shells in its windows end by TMOUT after ten minutes, and the server ends
# with its last window.
#
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The screen checks run in panes of a tmux server of the recipe's own,
# whose socket is in the scratch directory. It is the tmux in the stage:
# the tmux 3.8a that was installed first gives its panes no controlling
# terminal, and run.pl opens /dev/tty.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
# Longer than 14 characters, like the names of the sessions: FILENAME_MAX
# is 14 in HP's headers, and a program that believes it fails on them.
T=/build/tmp/screen-smoke-check.$$
SD=$T/sd
# iscreen <pid>: is that process a screen?
iscreen() {
  c=$(UNIX95=1 ps -p "$1" -o comm= 2> /dev/null) || c=
  case "$c" in
    *screen*|*SCREEN*) return 0 ;;
  esac
  return 1
}
# stopall: the tmux server first, then every screen server that still has a
# socket in the directory of the test, by the process id in its name.
stopall() {
  "$TM" -S "$T/tmux.sock" kill-server > /dev/null 2>&1 || true
  for s in "$SD"/[1-9]*.*; do
    p=${s##*/}
    p=${p%%.*}
    case "$p" in
      ''|*[!0-9]*) continue ;;
    esac
    if iscreen "$p"; then
      echo "stopping the screen server $p"
      kill -TERM "$p" || true
      sleep 3
      if iscreen "$p"; then
        kill -KILL "$p" || true
      fi
    fi
  done
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/screen-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=5.0.4
TARSUM=8abd465f20e7f5e0eb506557bfdb8f9dea411667a34403aad20b6391c718aa21
TARBALL=/sd/xfer/src/screen-${VER}.tar.gz
SRC=/build/src/screen-${VER}
STAGE=/build/pkg/screen-${VER}
DEPOT=/build/depots/screen-${VER}
PSF=/build/src/screen.psf
P="$STAGE/opt/screen"
X="$P/bin/screen"
C99=/build/src/screen-hpuxc99
K=/build/src/screen-compat
R=/sd/xfer/recipes
RUN="$R/screen-run.pl"
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
# What a program of the test finds.
TPATH=/usr/bin
# The words every screen of the test gets (screen-run.pl gives it nothing
# else but HOME, TMPDIR, LC_ALL=C, TZ and, in a pane, TERM=vt100). A window
# inherits them: TMOUT ends its shell.
SENV="SCREENDIR=$SD SCREENRC=$T/screenrc SHELL=/usr/bin/sh HISTFILE=$T/home/w_history TMOUT=600"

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
# The program this recipe builds has this path compiled in and reads the
# file at every start of a session; nothing switches that off. The depot
# does not contain it, so only a site's own file can be there.
if [ -f /opt/screen/etc/screenrc ] || [ -h /opt/screen/etc/screenrc ]; then
  echo "REFUSE: /opt/screen/etc/screenrc exists, and the staged screen would read it. Move it away for this run."
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$TM" /usr/contrib/bin/gzip \
    /usr/bin/patch /usr/bin/env /usr/bin/sh /usr/ccs/bin/nm \
    /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (tmux, gcc 9.5, gmake, perl, gawk and gtar are depots of this repository)"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find sort uniq tr sed grep wc head tail diff strings ps; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" $R/screen-probe.c $R/screen-hpux.patch \
    $R/screen-hpux-compat.c $R/screen-hpux-compat.h \
    $R/screen.psf $R/screen.configure $R/screen.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c \
    /sd/xfer/tools/hpuxc99.h /sd/xfer/tools/hpuxc99-iconv.c \
    /sd/xfer/tools/hpuxc99-test.c /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/man-stage.sh /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/man-scan.pl /sd/xfer/tools/man-check.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh \
    /sd/xfer/tools/depot-buildpaths.pl \
    "$NC/lib/libncursesw.a" "$NC/include/curses.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (staged files are /sd/xfer/..., the rest is the ncurses depot)"
    exit 1
  fi
done
"$PERL" -c "$RUN"

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3889820032 897049" \
  "cksum and size of screen-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of screen-${VER}.tar.gz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there. Screen wants the mode of
# its socket directory to be 700 exactly.
mkdir -p "$T/home" "$SD" "$K/inc" "$K/unit" "$K/nc/lib" "$K/man/share/man/man1"
chmod 700 "$SD"
# The compiler's temporary files stay under /build. swpackage gets the
# old values back at the end.
TMPDIR0=${TMPDIR:-}
HOME0=${HOME:-/}
TMPDIR=/build/tmp
HOME=$T/home
export TMPDIR HOME
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in config.h.in COPYING screen.c window.c pty.c \
    tty.c socket.c os.h doc/screen.1 etc/etcscreenrc etc/screenrc \
    utf8encodings/a1 tests/test-winmsgbuf.c tests/test-winmsgcond.c \
    tests/mallocmock.c; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0
# A tmux started by this recipe is not a client of the tmux the recipe may
# run in, and a program is not told a size. "|| true": unset of an unset
# variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE STY SCREENDIR SCREENRC WINDOW || true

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
# has <file> <line>: how many lines of the file are exactly that line. The
# carriage returns Screen puts in front of a newline do not count.
has() {
  "$PERL" -e 'my $n = 0;
if (open my $f, "<", $ARGV[0]) {
    while (my $l = <$f>) { $l =~ s/[\r\n]+\z//; $n++ if $l eq $ARGV[1] }
}
print "$n\n";' "$1" "$2"
}
# waitline <file name in the scratch directory> <line> <what did not happen>
waitline() {
  i=0
  while [ "$(has "$T/$1" "$2")" = 0 ]; do
    i=$((i + 1))
    if [ $i -gt 60 ]; then
      echo "SMOKE FAIL: $3 (no line [$2] in $T/$1 after 60 seconds). The file:"
      cat "$T/$1" || true
      echo "The sockets:"
      ls -la "$SD"
      exit 1
    fi
    sleep 1
  done
}
# scr <argument>...: the staged screen without a terminal.
scr() {
  "$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" $SENV "$X" "$@"
}
# sendx <session> <window> <command>...: "screen -X".
sendx() {
  s=$1
  w=$2
  shift 2
  scr -S "$s" -p "$w" -X "$@" > "$T/x.out" 2>&1 || {
    echo "SMOKE FAIL: screen -S $s -p $w -X $* ended with $?:"
    cat "$T/x.out"
    exit 1
  }
}
# ask <session> <window> <command>: what the server answers to "screen -Q",
# which prints no newline behind it.
ask() {
  rc=0
  scr -S "$1" -p "$2" -Q "$3" > "$T/q.out" 2> "$T/q.err" || rc=$?
  echo >> "$T/q.out"
  cat "$T/q.out"
  if [ "$rc" != 0 ]; then
    echo "(screen -Q $3 ended with $rc)"
    cat "$T/q.err"
  fi
}
# up <session>: wait until the server of that session answers, and set
# SPID to its process id and SNAME to the whole name.
up() {
  i=0
  while :; do
    n=$(ask "$1" 0 number)
    if [ "$n" = "0 (sh)" ]; then
      break
    fi
    i=$((i + 1))
    if [ $i -gt 20 ]; then
      echo "SMOKE FAIL: the session $1 does not answer 'number' with [0 (sh)], but with [$n]"
      ls -la "$SD"
      exit 1
    fi
    sleep 1
  done
  ls "$SD" > "$T/sd.list"
  SNAME=$(grep "^[1-9][0-9]*\.$1\$" "$T/sd.list") || SNAME=
  SPID=${SNAME%%.*}
  case "$SPID" in
    ''|*[!0-9]*) echo "SMOKE FAIL: no one socket for $1:"; cat "$T/sd.list"; exit 1 ;;
  esac
  iscreen "$SPID" || { echo "SMOKE FAIL: the process $SPID of the socket $SNAME is no screen"; exit 1; }
  echo "session $SNAME"
}
# hard <session> <window> <file name> <line> <what>: "hardcopy" writes the
# window to that file of the scratch directory, and the line is in it. The
# server works on its own time, so it is asked again until it is there.
hard() {
  i=0
  while :; do
    rm -f "${T:?}/$3"
    sendx "$1" "$2" hardcopy "$T/$3"
    sleep 2
    if [ "$(has "$T/$3" "$4")" != 0 ]; then
      break
    fi
    i=$((i + 1))
    if [ $i -gt 15 ]; then
      echo "SMOKE FAIL: $5: no line [$4] in the hardcopy of window $2:"
      cat "$T/$3" || true
      exit 1
    fi
  done
  echo "---- hardcopy of window $2: $5"
  cat "$T/$3"
  echo "----"
}
# ended_pid <pid> <word> <what>: wait until no process with that id and
# that word in its name is left. The name is read in lower case: a server
# of Screen writes SCREEN over its own.
ended_pid() {
  i=0
  while :; do
    c=$(UNIX95=1 ps -p "$1" -o comm= 2> /dev/null | tr 'A-Z' 'a-z') || c=
    case "$c" in
      *"$2"*) ;;
      *) return 0 ;;
    esac
    i=$((i + 1))
    if [ $i -gt 20 ]; then
      echo "SMOKE FAIL: $3: the process $1 ($c) is still there after 20 seconds"
      exit 1
    fi
    sleep 1
  done
}
# lsout <status>: "screen -ls" into ls.out, without carriage returns.
lsout() {
  rc=0
  scr -ls > "$T/ls.raw" 2> "$T/ls.err" || rc=$?
  tr -d '\015' < "$T/ls.raw" > "$T/ls.out"
  cat "$T/ls.out" "$T/ls.err"
  eq "$rc" "$1" "exit status of screen -ls"
}
# lsline <session> <state>: its line in ls.out, once.
lsline() {
  want=$(printf '\t%s\t(%s)' "$1" "$2")
  eq "$(has "$T/ls.out" "$want")" "1" "lines of -ls that say $2 for $1"
}

# The panes. PN is the session of tmux the helpers below talk to.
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
# puts the status on a line of its own.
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
# scrpane <tag> <argument>...: the staged screen on the terminal of a new
# pane.
scrpane() {
  tag=$1
  shift
  newpane "$tag"
  gofile "$tag" "$PERL $RUN tty 600 $T $T/home PATH=$TPATH $SENV $X $*"
  key "sh $T/go-$tag.sh" Enter
}
panesize() {
  "$TM" -S "$T/tmux.sock" display-message -p -t "$PN" '#{pane_height} #{pane_width}'
}

# ---------------------------------------------------------------------
# Before the compile: what costs seconds and was never seen on this host.
echo "== screen-run.pl, the patch, the manual page, the probe: $(date)"

# 0a. screen-run.pl makes the environment from nothing. The names exported
# in front of it are ones a pane's shell or a Screen around it would bring.
( COLUMNS=132 && LINES=50 && STY=1.nowhere && SCREENDIR=/nowhere/screens && EDITOR=/usr/bin/vi &&
  export COLUMNS LINES STY SCREENDIR EDITOR &&
  exec "$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" SCREEN_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: screen-run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
HOME=$T/home
LC_ALL=C
PATH=$TPATH
SCREEN_TEST_WORD=kept
TMPDIR=$T/home
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under screen-run.pl is:"; cat "$T/env.sorted"; exit 1; }
# It refuses a file of the installed depot and a home outside /build/tmp.
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" SCREENRC=/opt/screen/etc/screenrc \
  /nowhere/bin/screen -v > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of screen-run.pl asked for the installed screenrc"
rc=0
"$PERL" "$RUN" file 60 "$T" / /nowhere/bin/screen -v > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of screen-run.pl asked for / as the home"

# 0b. The same script on the terminal of a pane: the program it starts is
# in the foreground group, gets TERM=vt100, and the pane's shell has the
# terminal back afterwards.
newpane p0
gofile p0 "$PERL $RUN tty 60 $T $T/home PATH=$TPATH /usr/bin/sh -c 'read word; echo pane-read-\$word-\$TERM'"
key "sh $T/go-p0.sh" Enter
sleep 2
key -l "hello"
key Enter
waitpane '^pane-read-hello-vt100$' "a program under screen-run.pl did not read a line typed into the pane"
ended p0 0 "screen-run.pl on a terminal"
"$TM" -S "$T/tmux.sock" kill-server

# 0c. The patch. /usr/bin/patch reads context diffs. The numbers are the
# places marked in each file.
cd "$SRC"
/usr/bin/patch -p0 < "$R/screen-hpux.patch" > "$K/patch.out" 2>&1 ||
  { cat "$K/patch.out"; echo "FAIL: screen-hpux.patch did not apply"; exit 1; }
# Beside the sources too: comm.sh, which writes comm.h, runs the
# preprocessor over os.h with CFLAGS and without CPPFLAGS.
cp "$R/screen-hpux-compat.h" "$SRC/hpux-compat.h"
cat "$K/patch.out"
for f in Makefile.in display.c misc.c os.h pty.c pty.h socket.c tty.c window.c doc/screen.1; do
  if [ -f "$f.rej" ]; then
    cat "$f.rej"
    echo "FAIL: screen-hpux.patch left $f.rej"
    exit 1
  fi
done
for w in Makefile.in:1 display.c:2 doc/screen.1:1 misc.c:1 os.h:1 pty.c:2 \
    pty.h:1 socket.c:7 tty.c:7 window.c:4; do
  f=${w%:*}
  eq "$(grep -c 'HP-UX 11.11 trap' "$f" || true)" "${w#*:}" "places of screen-hpux.patch in $f"
done

# 0d. The manual page. Four times /etc/screenrc is the system file of this
# depot (two more are parts of other paths and stay), and one dash is a
# UTF-8 character. Then the page goes through tools/man-stage.sh in a
# directory of its own, which prints it the way HP's man does.
"$PERL" -e 'my ($rc, $dash) = (0, 0);
while (<STDIN>) {
    $rc += s{(\\\*Q|(?<![\w./]))/etc/screenrc}{$1/opt/screen/etc/screenrc}g;
    $dash += s{\xe2\x80\x93}{\\-}g;
    die "a character that is not ASCII in line $.\n" if /[^\x00-\x7f]/;
    print;
}
"$rc $dash" eq "4 1" or die "changed $rc paths and $dash dashes, want 4 and 1\n";' \
  < doc/screen.1 > "$K/man/share/man/man1/screen.1" ||
  { echo "FAIL: doc/screen.1 is not the page this recipe was written for"; exit 1; }
sh /sd/xfer/tools/man-stage.sh "$K/man"

# 0e. The printf of the build, the directories configure and the compiler
# look into, and the functions the libc has not. <stdint.h> is the
# compiler's when it has one (recipes/mutt does the same).
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
cd "$T"
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncursesw.a"
cp "$R/screen-hpux-compat.h" "$K/inc/hpux-compat.h"
cp "$R/screen-hpux-compat.c" "$K/hpux-compat.c"
BCPP="-include $C99/hpuxc99.h -I$K/inc"
printf '%s\n' '#include <stdint.h>' \
  'int main(void) { uint32_t a = 1; uint64_t b = 2; intptr_t c = 3; return (int) (a + b + c) - 6; }' > "$T/stdint-test.c"
if "$CC" -O2 $BCPP -c -o "$T/stdint-test.o" "$T/stdint-test.c" > "$T/stdint-test.out" 2>&1; then
  echo "stdint: the <stdint.h> of GCC"
else
  cat "$T/stdint-test.out"
  printf '%s\n' '/* recipes/screen: neither HP-UX 11.11 nor this compiler has a <stdint.h>;' \
    ' * <inttypes.h> of 11.11 has the types. */' '#include <inttypes.h>' > "$K/inc/stdint.h"
  "$CC" -O2 $BCPP -c -o "$T/stdint-test.o" "$T/stdint-test.c" > "$T/stdint-test.out" 2>&1 || {
    cat "$T/stdint-test.out"
    echo "FAIL: no uint32_t, uint64_t and intptr_t even with a <stdint.h> that includes <inttypes.h>"
    exit 1
  }
  echo "stdint: a stand-in that includes <inttypes.h> ($K/inc/stdint.h)"
fi
"$CC" -std=gnu17 -O2 -Wall -Wno-nonnull-compare -I"$K/inc" -c -o "$K/hpux-compat.o" "$K/hpux-compat.c" > "$K/compat.out" 2>&1 ||
  { cat "$K/compat.out"; echo "FAIL: hpux-compat.c did not compile"; exit 1; }
cat "$K/compat.out"
ar rc "$K/libscreencompat.a" "$K/hpux-compat.o"
BLD="-L$C99 -L$K -L$K/nc/lib"
BLIBS="-lscreencompat -lhpuxc99 -lncursesw"
ncver=$("$GAWK" '$1 == "#define" && $2 == "NCURSES_VERSION" { gsub(/"/, "", $3); print $3 }' "$NC/include/curses.h")
echo "archive: $NC/lib/libncursesw.a ($ncver)"

# 0f. The probe, with the flags of the build: the pseudo-terminal the way
# the patch opens it, the socket of a session, tgetent(), and the functions
# above. A question whose answer Screen relies on is a FAIL line.
"$CC" -std=gnu17 -O2 -Wall $BCPP -o "$T/probe" "$R/screen-probe.c" $BLD $BLIBS > "$T/probe.err" 2>&1 ||
  { cat "$T/probe.err"; echo "FAIL: screen-probe.c did not compile and link with the flags of the build"; exit 1; }
cat "$T/probe.err"
rc=0
"$PERL" "$RUN" file 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" checks "$T" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
eq "$rc" "0" "exit status of the probe"
eq "$(grep -c '^probe: done$' "$T/probe.out" || true)" "1" "lines 'probe: done'"
eq "$(grep -c '^probe: FAIL' "$T/probe.out" || true)" "0" "answers of the probe that Screen cannot work with"
eq "$(grep -c '^probe: ok ' "$T/probe.out" || true)" "25" "answers of the probe that are as the recipe expects"

# ---------------------------------------------------------------------
# configure and make.
cd "$SRC"
echo "== configure: $(date)"
# configure's own tests start programs that ask for functions and headers;
# none opens a connection. openpty() is not looked for: configure ends
# without it, and hpux.patch does not call it. crypt() and socket() are in
# the libc, tgetent() in the archive that LIBS names.
CC="$CC" CFLAGS="-O2" CPPFLAGS="$BCPP" LDFLAGS="$BLD" LIBS="$BLIBS" AWK="$GAWK" \
  ./configure --prefix=/opt/screen --mandir=/opt/screen/share/man \
  --disable-pam --disable-utmp \
  --with-system_screenrc=/opt/screen/etc/screenrc \
  --with-pty-mode=0620 --with-pty-rofs=yes \
  ac_cv_search_openpty='none required' ac_cv_func_execvpe=no > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
cat configure.out
# What configure decided.
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|AWK|prefix|datadir) *=' Makefile || true
grep -E 'XOPEN|SCREENRC|SOCKET_DIR|PTY_|HAVE_|ENABLE_|_GNU_SOURCE' config.h || true
libs=$(grep '^LIBS *=' Makefile) || { echo "FAIL: no LIBS line in the Makefile"; exit 1; }
for w in -lscreencompat -lhpuxc99 -lncursesw; do
  case " $libs " in
    *" $w "*) ;;
    *) echo "FAIL: no $w in the LIBS line of the Makefile"; exit 1 ;;
  esac
done
for w in -lcurses -lHcurses -ltermcap -ltermlib -lpam -lcrypt -lnetwork; do
  case " $libs " in
    *" $w "*) echo "FAIL: $w in the LIBS line of the Makefile"; exit 1 ;;
  esac
done
eq "$(grep -c '^#define SYSTEM_SCREENRC "/opt/screen/etc/screenrc"' config.h || true)" "1" "SYSTEM_SCREENRC in config.h"
eq "$(grep -c -E '^#define (ENABLE_UTMP|ENABLE_PAM|ENABLE_TELNET|SOCKET_DIR)' config.h || true)" "0" \
  "utmp, PAM, telnet and a common socket directory in config.h"
eq "$(grep -c '^#define PTY_ROFS' config.h || true)" "1" "PTY_ROFS in config.h"

echo "== make: $(date)"
"$MAKE" -j1 screen > make.out 2>&1 || {
  tail -n 40 make.out
  echo "== make -k, for the other errors: $(date)"
  "$MAKE" -k -j1 screen > make-k.out 2>&1 || true
  grep -E 'error:|undefined|Unsatisfied|FATAL' make-k.out | head -n 60 || true
  echo "FAIL: make screen"
  exit 1
}
echo "== make done: $(date)"
tail -n 3 make.out
# What the compiler said, by kind, for the log: a warning is no failure.
echo "warnings in make.out, by kind:"
sed -n 's/^.*warning:.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
grep 'warning:' make.out | head -n 60 || true
# A function called without a declaration that takes or returns more than
# an int or a pointer is a failure (tools/make-implicit.sh).
sh /sd/xfer/tools/make-implicit.sh make.out
ncomp=$(grep -c ' -c .*-include .*hpuxc99\.h .*-std=gnu17 ' make.out || true)
echo "compiles with the printf header and -std=gnu17: $ncomp"
if [ "$ncomp" -lt 39 ]; then
  echo "FAIL: $ncomp such compile lines in make.out, and 39 source files"
  exit 1
fi
[ -x screen ] || { echo "FAIL: make left no screen"; exit 1; }

# The two test programs of the release that need nothing but themselves.
# tests/mallocmock.c replaces malloc() and calls __libc_malloc() of the GNU
# libc. Here the names are changed for the three files of the test, and
# the real functions are called from a fourth.
echo "== the release's unit tests: $(date)"
printf '%s\n' '#include <stdlib.h>' \
  'void *real_malloc(size_t n) { return malloc(n); }' \
  'void *real_realloc(void *p, size_t n) { return realloc(p, n); }' > "$K/unit/real.c"
MOCK="-Dmalloc=mock_malloc -Drealloc=mock_realloc -D__libc_malloc=real_malloc -D__libc_realloc=real_realloc"
UCC="$CC -std=gnu17 -O2 $BCPP -iquote$SRC"
$UCC -c -o "$K/unit/real.o" "$K/unit/real.c" &&
  $UCC $MOCK -c -o "$K/unit/mallocmock.o" tests/mallocmock.c &&
  $UCC $MOCK -c -o "$K/unit/winmsgbuf.o" winmsgbuf.c &&
  $UCC $MOCK -c -o "$K/unit/test-winmsgbuf.o" tests/test-winmsgbuf.c &&
  "$CC" -o "$T/test-winmsgbuf" "$K/unit/test-winmsgbuf.o" "$K/unit/winmsgbuf.o" \
    "$K/unit/mallocmock.o" "$K/unit/real.o" $BLD -lscreencompat -lhpuxc99 &&
  $UCC -o "$T/test-winmsgcond" tests/test-winmsgcond.c winmsgcond.c $BLD -lscreencompat -lhpuxc99 ||
  { echo "FAIL: the unit tests did not compile"; exit 1; }
cd "$T"
for t in test-winmsgcond test-winmsgbuf; do
  rc=0
  "$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" "$T/$t" > "$T/unit.out" 2>&1 || rc=$?
  cat "$T/unit.out"
  eq "$rc" "0" "exit status of the release's $t"
  empty "$T/unit.out" "the output of the release's $t"
  echo "$t: passed"
done
cd "$SRC"

# ---------------------------------------------------------------------
# The stage. "make install" would change the owner and set the setuid bit.
echo "== stage: $(date)"
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/screen/utf8encodings" "$P/share/doc/screen"
# Not stripped: the depot gates read the symbols.
cp screen "$X"
chmod 755 "$X"
ls -l "$X"
for f in 01 02 03 04 18 19 a1 a3 bf c2 c3 c4 c6 c7 c8 cc cd d6; do
  cp "utf8encodings/$f" "$P/share/screen/utf8encodings/$f"
  chmod 644 "$P/share/screen/utf8encodings/$f"
done
cp "$K/man/share/man/man1/screen.1" "$P/share/man/man1/screen.1"
cp COPYING "$P/share/doc/screen/COPYING"
cp etc/etcscreenrc "$P/share/doc/screen/etcscreenrc"
cp etc/screenrc "$P/share/doc/screen/screenrc"
cat > "$P/share/doc/screen/README.hpux" << 'EOF'
GNU Screen 5.0.4 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from https://ftp.gnu.org/gnu/screen/screen-5.0.4.tar.gz
by recipes/screen/build.sh of the hpux-depots repository.

First steps

  screen -S work       start a session with the name "work"
  C-a d                leave it running (control-A, then d)
  screen -ls           list the sessions
  screen -r work       take it up again
  C-a c, C-a n, C-a 0  a new window, the next window, window 0
  C-a ?                the list of keys

What it needs at run time

  ncurses 6.6 is linked in and reads the description of $TERM from
  /opt/ncurses/share/terminfo (the ncurses depot), or from $TERMINFO.
  screen loads the libc and nothing else.

Files

  $HOME/.screen        the socket of each session. screen makes the
                       directory with mode 700 and refuses one with
                       another mode. $SCREENDIR names another directory.
                       The path and the name of a session together have to
                       stay under about 85 characters.
  $HOME/.screenrc      the user's settings; $SCREENRC names another file
  /opt/screen/etc/screenrc
                       the settings for all users. The depot does not
                       contain it: it is read when somebody makes it.
                       (screen(1) says that $SYSSCREENRC names another
                       one. This release does not read that variable.)
  /opt/screen/share/doc/screen/etcscreenrc, screenrc
                       the two samples of the release, as documents
  /opt/screen/share/screen/utf8encodings
                       tables for "encoding", for example for a window
                       in KOI8-R on a UTF-8 terminal

What is different here

  - No setuid bit. A session belongs to one account. Sharing one between
    accounts ("multiuser on", "acladd", "screen -x user/name") needs a
    screen that is setuid to root and does not work. Two terminals of the
    same account can share a session with "screen -x".
  - A window is not entered into utmp: who(1) does not show it, and
    talk(1) and write(1) do not find it. "login on" and "deflogin on"
    have no effect.
  - "console" says that it is not available: a window cannot take the
    messages of the system's console.
  - "lockscreen" (C-a x) locks nothing by itself in this release: it
    clears the terminal and attaches again. Only after "auth on", or when
    the session was started with -P, does screen ask for the password of
    the account then, and at every attach. It compares the answer with
    what getpwnam(3C) returns. On a system that keeps the passwords
    elsewhere (a trusted system) no answer is right, and a session with
    "auth on" cannot be taken up again. $LOCKPRG, which screen(1) names,
    is not read.
  - In a window TERM is "screen", or "screen." with the name of the
    terminal behind it where ncurses has such a description
    (screen.xterm-256color). The curses programs of HP-UX, vi among them,
    look for that name in /usr/share/lib/terminfo. Where it is not there,
    "term vt100" in $HOME/.screenrc makes the windows vt100 ones.
  - For UTF-8 start screen with -U, or with a UTF-8 locale such as
    LANG=en_US.utf8, on a terminal that shows UTF-8. "defutf8 on" in
    $HOME/.screenrc is for the windows.

A serial line

  screen /dev/tty0p0 9600 opens the line as a window: cs8, -parenb,
  ixon and so on may follow the speed, separated by commas (screen(1),
  WINDOW TYPES). C-a k closes it and C-a b sends a break. The account
  needs read and write permission on the device, and no getty may run on
  the line. This is compiled in and was not tried: the recipe opens no
  line of the build host.

How it was built

  The changes to the source are in recipes/screen/hpux.patch, and
  recipes/screen/hpux-compat.c has the functions the libc of 11.11 does
  not have (strlcpy, strlcat, strndup, setenv, unsetenv, explicit_bzero, seteuid,
  setegid). printf with C99 formats goes through tools/hpuxc99.c. Two of
  the three test programs of the release were run; the third needs the
  script program of util-linux.
EOF
chmod 644 "$P/share/man/man1/screen.1" "$P/share/doc/screen/COPYING" \
  "$P/share/doc/screen/etcscreenrc" "$P/share/doc/screen/screenrc" \
  "$P/share/doc/screen/README.hpux"
sh /sd/xfer/tools/man-stage.sh "$P"
cd "$T"
cat > "$T/files.want" << 'EOF'
bin/screen
share/doc/screen/COPYING
share/doc/screen/README.hpux
share/doc/screen/etcscreenrc
share/doc/screen/screenrc
share/man/man1/screen.1
EOF
for f in 01 02 03 04 18 19 a1 a3 bf c2 c3 c4 c6 c7 c8 cc cd d6; do
  echo "share/screen/utf8encodings/$f" >> "$T/files.want"
done
sort "$T/files.want" > "$T/files.wanted"
find "$STAGE" -type f -print | sed "s|^$P/||" | sort > "$T/files.txt"
cmp "$T/files.txt" "$T/files.wanted" ||
  { echo "FAIL: the files of the stage are:"; cat "$T/files.txt"; exit 1; }
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" \
  "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" \
  "things in the stage that are neither a file nor a directory"
# The program loads the libc and nothing else.
/usr/ccs/bin/odump -sllibloadlist "$X"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" \
  "shared libraries of screen other than libc and libdld"
# It has no call that could write utmp or ask PAM.
/usr/ccs/bin/nm -p "$X" > "$T/nm.out"
[ -s "$T/nm.out" ] || { echo "FAIL: nm prints no symbols of $X"; exit 1; }
eq "$(grep -c -E 'pututx?line|updwtmp|pam_' "$T/nm.out" || true)" "0" "symbols of utmp and PAM in screen"

# ---------------------------------------------------------------------
# The smoke test. Nothing leaves this host: the sockets are files in the
# scratch directory.
echo "== smoke test: $(date)"
# The settings of the test. The tables are the staged ones.
cat > "$T/screenrc" << EOF
startup_message off
vbell off
defscrollback 200
defutf8 on
encoding -d $P/share/screen/utf8encodings
EOF
# What runs in the windows. HOME of a window is the home of the test, and
# the scratch directory is the one it is in. The two window scripts leave
# a shell behind, whose process id is the one they write.
cat > "$T/cmd0.sh" << 'EOF'
T=${HOME%/home}
echo $$ > "$T/cmd0.pid"
{
  echo "term=$TERM window=$WINDOW sty=$STY"
  "$T/probe" window
  echo "cmd0 end"
} > "$T/cmd0.out" 2>&1
echo "screen line one"
printf 'caf\303\251 end\n'
exec /usr/bin/sh
EOF
cat > "$T/cmd1.sh" << 'EOF'
T=${HOME%/home}
echo $$ > "$T/cmd1.pid"
echo "second line one"
echo "window=$WINDOW" > "$T/cmd1.out"
exec /usr/bin/sh
EOF
cat > "$T/w1.sh" << 'EOF'
echo "typed line $(expr 40 + 2)"
EOF
cat > "$T/w2.sh" << 'EOF'
T=${HOME%/home}
echo ready > "$T/w2.out"
read word
echo "$word" > "$T/typed.out"
echo "got $word"
EOF
cat > "$T/w3.sh" << 'EOF'
T=${HOME%/home}
"$T/probe" window > "$T/size.out" 2>&1
EOF
cat > "$T/w4.sh" << 'EOF'
printf 'koi \320\260\320\261 end\n'
echo "w4 done"
EOF
u=$(printf 'caf\303\251 end')

# 1. The version line. The rest of it is the time of the build.
rc=0
scr -v > "$T/ver.out" 2> "$T/ver.err" || rc=$?
cat "$T/ver.out" "$T/ver.err"
eq "$rc" "0" "exit status of screen -v"
eq "$(grep -c '^Screen version 5\.0\.4 (build on ' "$T/ver.out" || true)" "1" "version lines of screen -v"

# 2. No session yet: -ls says so and ends with 1, in the directory of
# SCREENDIR and, without SCREENDIR, in HOME/.screen, which screen makes
# with mode 700.
lsout 1
eq "$(has "$T/ls.out" "No Sockets found in $SD.")" "1" "the line of -ls without a session"
rc=0
"$PERL" "$RUN" file 60 "$T" "$T/home" "PATH=$TPATH" "SCREENRC=$T/screenrc" "$X" -ls > "$T/ls.raw" 2>&1 || rc=$?
tr -d '\015' < "$T/ls.raw" > "$T/ls.out"
cat "$T/ls.out"
eq "$rc" "1" "exit status of screen -ls without SCREENDIR"
eq "$(has "$T/ls.out" "No Sockets found in $T/home/.screen.")" "1" "the line of -ls without SCREENDIR"
eq "$(ls -ld "$T/home/.screen" | cut -c1-10)" "drwx------" "the mode of the directory screen made"
rc=0
scr -S no-such-session-name -X quit > "$T/x.out" 2>&1 || rc=$?
cat "$T/x.out"
eq "$rc" "1" "exit status of -X for a session that is not there"
eq "$(has "$T/x.out" "No screen session found.")" "1" "the message of -X for a session that is not there"

# 3. A detached session whose window runs a command. The command writes to
# a file what the window looks like from inside: TERM=screen, window 0, the
# name of the session in STY, a terminal of 80 by 24 that is the
# controlling one, with the program in its foreground group and with the
# eighth bit kept (a new pseudo-terminal of this host strips it).
scr -U -dmS first-session-name /usr/bin/sh "$T/cmd0.sh" > "$T/x.out" 2>&1 ||
  { echo "SMOKE FAIL: screen -dmS ended with $?:"; cat "$T/x.out"; exit 1; }
empty "$T/x.out" "the output of screen -dmS"
waitline cmd0.out "cmd0 end" "the command of the detached session wrote nothing to its file"
cat "$T/cmd0.out"
up first-session-name
SNAME1=$SNAME
SPID1=$SPID
eq "$(has "$T/cmd0.out" "term=screen window=0 sty=$SNAME1")" "1" "TERM, WINDOW and STY in the window"
eq "$(has "$T/cmd0.out" "window: rows 24 cols 80 istrip no controlling yes foreground yes")" "1" \
  "the terminal of the window as the probe sees it"
WPID0=$(cat "$T/cmd0.pid")
lsout 0
eq "$(has "$T/ls.out" "There is a screen on:")" "1" "the first line of -ls with one session"
lsline "$SNAME1" Detached
eq "$(has "$T/ls.out" "1 Socket in $SD.")" "1" "the last line of -ls with one session"
i=$(ask first-session-name 0 info)
echo "info: $i"
case "$i" in
  *"/(80,24)+200 "*" UTF-8 0(sh)") ;;
  *) echo "SMOKE FAIL: 'info' does not say (80,24)+200, UTF-8 and 0(sh): [$i]"; exit 1 ;;
esac

# 4. Text typed into the window with "stuff" ("^M" is Screen's way to write
# a carriage return), the answer in a hardcopy, which has one line for each
# of the 24 of the window. The window is UTF-8, so the letter e with an
# accent is written as the two bytes it came in as.
sendx first-session-name 0 stuff "sh $T/w1.sh^M"
hard first-session-name 0 hard1.txt "typed line 42" "after w1.sh was typed into it"
eq "$(has "$T/hard1.txt" "screen line one")" "1" "the first line of the window in the hardcopy"
eq "$(has "$T/hard1.txt" "$u")" "1" "the line with a UTF-8 letter in the hardcopy"
eq "$(wc -l < "$T/hard1.txt" | tr -d ' ')" "24" "lines of the hardcopy"
# The same letter typed: \303\251 in an argument of "stuff" are two bytes.
sendx first-session-name 0 stuff "sh $T/w2.sh^M"
waitline w2.out "ready" "w2.sh did not start in the window"
sendx first-session-name 0 stuff 'caf\303\251 end^M'
waitline typed.out "$u" "the program in the window did not read the two bytes of the letter"
hard first-session-name 0 hard1.txt "got $u" "after a UTF-8 letter was typed"

# 5. A second window with a title of its own.
sendx first-session-name 0 screen -t second-window /usr/bin/sh "$T/cmd1.sh"
waitline cmd1.out "window=1" "the second window did not start its command as window 1"
WPID1=$(cat "$T/cmd1.pid")
eq "$(ask first-session-name 1 title)" "second-window" "the title of window 1"
hard first-session-name 1 hard2.txt "second line one" "the second window"
eq "$(has "$T/hard2.txt" "screen line one")" "0" "lines of window 0 in the hardcopy of window 1"

# 6. A table of utf8encodings: window 1 gets the letters U+0430 and U+0431
# in UTF-8 and becomes a KOI8-R one. The table a1 makes them the bytes C1
# and C2, and the hardcopy of a KOI8-R window has those. The other way round
# cannot be seen in a hardcopy: WinSwitchEncoding() keeps the upper half of
# a letter in the font, which WriteFile() does not hand on.
sendx first-session-name 1 stuff "sh $T/w4.sh^M"
hard first-session-name 1 hard2.txt "w4 done" "after two Cyrillic letters"
sendx first-session-name 1 encoding KOI8-R
i=$(ask first-session-name 1 info)
echo "info: $i"
case "$i" in
  *KOI8-R*) ;;
  *) echo "SMOKE FAIL: window 1 is not in KOI8-R: [$i]"; exit 1 ;;
esac
k=$(printf 'koi \301\302 end')
hard first-session-name 1 hard2.txt "$k" "UTF-8 text made KOI8-R with the staged table"
sendx first-session-name 1 encoding UTF-8

# 7. Attach in a pane, to window 0. The text from before is there, the
# UTF-8 letter comes through, -ls says Attached, and what is typed into
# the pane reaches the shell in the window.
scrpane a1 -U -r first-session-name -p 0
waitpane '^typed line 42 *$' "the attached screen does not show the text from before"
waitpane "^$u *\$" "the attached screen does not show the UTF-8 letter"
key -l "echo pane word one"
key Enter
waitpane '^pane word one *$' "the shell in the window did not answer what was typed into the pane"
shot "attached"
lsout 0
lsline "$SNAME1" Attached
# ^A d detaches: the pane's shell is back, and the session goes on.
key C-a d
waitpane "\\[detached from $SNAME1\\]" "control-A d did not detach"
ended a1 0 "screen -r, detached with control-A d"
lsout 0
lsline "$SNAME1" Detached

# 8. Attach again: the text is still there. ^A 1 and ^A 0 change windows.
# Then the pane becomes 100 by 30, and so do the window and what the
# program in it is told.
scrpane a2 -U -r first-session-name -p 0
waitpane '^pane word one *$' "after the second attach the text is not there"
key C-a 1
waitpane '^second line one *$' "control-A 1 did not show the second window"
key C-a 0
waitpane '^pane word one *$' "control-A 0 did not show the first window again"
"$TM" -S "$T/tmux.sock" resize-window -t "$PN" -x 100 -y 30
eq "$(panesize)" "30 100" "lines and columns of the pane after resize-window"
n=0
while :; do
  i=$(ask first-session-name 0 info)
  case "$i" in
    *"/(100,30)+"*) break ;;
  esac
  n=$((n + 1))
  if [ $n -gt 20 ]; then
    echo "SMOKE FAIL: the pane is 100 by 30, and 'info' says [$i]"
    shot "after resize-window"
    exit 1
  fi
  sleep 1
done
echo "info: $i"
sendx first-session-name 0 stuff "sh $T/w3.sh^M"
waitline size.out "window: rows 30 cols 100 istrip no controlling yes foreground yes" \
  "the program in the window is not told the new size"
hard first-session-name 0 hard1.txt "pane word one" "attached, 100 by 30"
eq "$(wc -l < "$T/hard1.txt" | tr -d ' ')" "30" "lines of the hardcopy after the change of size"
shot "attached, 100 by 30"
# Detached from outside.
rc=0
scr -d first-session-name > "$T/x.out" 2>&1 || rc=$?
cat "$T/x.out"
eq "$rc" "0" "exit status of screen -d"
waitpane "\\[remote detached from $SNAME1\\]" "screen -d did not detach the pane"
ended a2 0 "screen -r, detached with screen -d"

# 9. A second session beside it, with the shell of SHELL in its window.
# -ls lists both, and -X without a name asks for one. SIGTERM ends the
# server: no process and no socket is left, and the first session lives.
scr -dmS second-session-name > "$T/x.out" 2>&1 ||
  { echo "SMOKE FAIL: the second screen -dmS ended with $?:"; cat "$T/x.out"; exit 1; }
up second-session-name
SNAME2=$SNAME
SPID2=$SPID
lsout 0
eq "$(has "$T/ls.out" "There are screens on:")" "1" "the first line of -ls with two sessions"
lsline "$SNAME1" Detached
lsline "$SNAME2" Detached
eq "$(has "$T/ls.out" "2 Sockets in $SD.")" "1" "the last line of -ls with two sessions"
rc=0
scr -X version > "$T/x.out" 2>&1 || rc=$?
eq "$rc" "1" "exit status of -X without a name and with two sessions"
eq "$(has "$T/x.out" "Use -S to specify a session.")" "1" "the message of -X without a name and with two sessions"
kill -TERM "$SPID2"
ended_pid "$SPID2" screen "SIGTERM to the server of the second session"
ls "$SD" > "$T/sd.list"
eq "$(cat "$T/sd.list")" "$SNAME1" "the sockets after SIGTERM to the second server"
UNIX95=1 ps -p "$SPID1" -o pid= -o time= -o comm=

# 10. "quit" ends the first session: the server, its socket and the shells
# of both windows are gone.
sendx first-session-name 0 quit
ended_pid "$SPID1" screen "the command quit"
ended_pid "$WPID0" sh "the shell of window 0 after quit"
ended_pid "$WPID1" sh "the shell of window 1 after quit"
ls "$SD" > "$T/sd.list"
empty "$T/sd.list" "the socket directory after quit"

# 11. A session started on the terminal of a pane, the usual way: a shell
# in a window, and the end of that shell ends the session. That is the one
# read of 0 bytes a closed slave gives on this host.
scrpane a3 -U -S third-session-name
up third-session-name
SPID3=$SPID
key -l "echo third word one"
key Enter
waitpane '^third word one *$' "the shell in the window of the third session did not answer"
shot "a session started in the pane"
key -l "exit"
key Enter
waitpane '\[screen is terminating\]' "the end of its last window did not end the session"
ended a3 0 "screen -S third-session-name"
ended_pid "$SPID3" screen "the end of the last window"
ls "$SD" > "$T/sd.list"
empty "$T/sd.list" "the socket directory after the third session"
"$TM" -S "$T/tmux.sock" kill-server

# 12. What the test left: in its HOME the histories of its shells and the
# directory of step 2. Then everything goes, by name.
ls -la "$T/home"
ls -a "$T/home" > "$T/home.list"
for f in $(cat "$T/home.list"); do
  case "$f" in
    .|..|.screen|sh_history|.sh_history|w_history) ;;
    *) echo "SMOKE FAIL: the test left $f in its HOME $T/home"; exit 1 ;;
  esac
done
gone "$T/home/.screen"
gone "$SD"
for f in sh_history .sh_history w_history; do
  rm -f "${T:?}/home/$f"
done
gone "$T/home"
for f in env.out env.want env.sorted env.wanted screen.txt screenrc \
    stdint-test.c stdint-test.o stdint-test.out probe probe.err probe.out \
    test-winmsgcond test-winmsgbuf unit.out files.want files.wanted files.txt nm.out \
    cmd0.sh cmd1.sh w1.sh w2.sh w3.sh w4.sh cmd0.pid cmd1.pid cmd0.out \
    cmd1.out w2.out typed.out size.out hard1.txt hard2.txt ver.out ver.err \
    ls.raw ls.out ls.err x.out q.out q.err sd.list home.list \
    go-p0.sh go-a1.sh go-a2.sh go-a3.sh tmux.sock; do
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
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }

# swpackage and swlist write $HOME/.sw: not into the scratch directory.
HOME=$HOME0
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
cp "$R/screen.psf" "$PSF"
for cs in screen.configure screen.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/screen-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
if [ -d "$T" ]; then
  echo "FAIL: the scratch directory $T is there again:"
  ls -la "$T"
  exit 1
fi
# This can take many minutes on the host's link: no time limit around it.
cp /build/depots/screen-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/screen-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/screen-build.status
trap - EXIT
