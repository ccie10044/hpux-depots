#!/usr/bin/sh
# lftp 4.9.3 for HP-UX 11.11 (PA-RISC, 32-bit) as an SD-UX depot: lftp and
# lftpget under /opt/lftp. HP's ftp has no mirror, no TLS and no retry; lftp
# does FTP, FTPS, HTTP, HTTPS and SFTP (through an ssh program) with mirror
# and a queue.
#
# What is linked in, and why
#   OpenSSL 3.5.10   the static archives of recipes/openssl. No GnuTLS: with
#                    --with-openssl=<path> configure does not look for it,
#                    and runs no pkg-config.
#   zlib 1.4         static, recipes/zlib ("Accept-Encoding: gzip").
#   readline 8.3     static, recipes/readline: the prompt.
#   ncurses 6.6      static, recipes/ncurses: tigetstr() for lftp and the
#                    tget functions for readline. It is given in LIBS,
#                    because configure otherwise takes HP's -lcurses, and
#                    HP's ld reads archives in the order written, so it has
#                    to stand behind -lreadline as well.
#   libiconv 1.19.1  static, recipes/libiconv. The libc iconv() faults on
#                    the null input pointer that src/buffer.cc line 345
#                    hands it (tools/depot-iconv.sh).
#   libstdc++, libgcc   static, as recipes/btop.
# Each comes through a directory of links under $K that holds the archive
# and the headers and nothing else: ld takes a .sl beside a .a.
#   --without-modules   the protocols are in the program: no .sl file, no
#                    dlopen(), and "lftp -v" does not list the libraries.
#
# Left out
#   expat            no recipe has it. Without it http has no PROPFIND
#                    (WebDAV): "ls" and mirror over http read the server's
#                    HTML index page, which is what they do by default
#                    anyway (http:use-propfind is no).
#   IPv6             the kernel has none. --disable-ipv6 also takes
#                    getaddrinfo() out of the program: names go through
#                    gethostbyname(), and only AF_INET is ever used, so no
#                    message about an IPv6 socket can appear.
#   IDN, NLS, DNSSEC, SOCKS, threads.
#   verify-file, convert-mozilla-cookies, import-netscape, import-ncftp and
#   xdg-move of the archive: perl and bash scripts lftp works without.
#   A list of certificate authorities: README.hpux says how to name one.
#
# hpux.patch (each hunk names itself and says why)
#   lib/string.in.h  strerror() is declared in HP's <errno.h> for C++ too
#   src/ResMgr.cc    strtoll() is __strtoll() here. (strtoull() is gnulib's.)
#   src/Resolver.cc  a numeric address is taken as it is. The original hands
#                    "127.0.0.1" to gethostbyname() in a child, and whether
#                    HP's one asks a name server for that is a question of
#                    /etc/nsswitch.conf.
#   src/PollVec.cc   no suseconds_t
#   lftpget          "exec lftp" becomes "exec /opt/lftp/bin/lftp", below.
#
# "open" as a macro: with 64-bit file offsets HP's C headers rename open(),
# which breaks a C++ class with a member open(). No class of lftp has a
# member named open, creat, stat, lseek or fopen; xstring and xarray have
# truncate(). In C++ HP's headers use inline functions. probe.cc asks.
#
# printf: src/ uses %lld and %llu and no z, j or t. gnulib's snprintf and
# vsnprintf format most of it; fprintf and sscanf are the libc's, and the
# libc knows ll. So no forced printf header here. The strings of every
# object are read after make, and parse-datetime.o is the one that may hold
# another: its messages are for a debug flag lftp never sets.
#
# Programs configure runs: about 150, read one by one from its text. None
# opens a socket or looks up a name; the select() and poll() tests use
# pipes, files and closed descriptors.
#
# Random numbers: lftp starts OpenSSL's generator with the first TLS
# connection and not before. lftp also calls rand() seeded with time() for
# the order of SRV records. The test's starts are four: "openssl req",
# "openssl s_server" and two of lftp. Each waits for 8,192 bits of prngd.
#
# The test speaks to 127.0.0.1 only, by number, and no name is looked up
# (dns:SRV-query is off by default). ftpd.pl and httpd.pl are the servers.
# No ssh is started: a script stands in for it, asks for the word on the
# terminal lftp gave it, and becomes the sftp-server of recipes/openssh, if
# that is installed.
# NOT in the test, on purpose: "mirror --delete" and an overwriting mirror
# (they remove local directories with "rm -rf"), fish:// (it runs "dd" on
# the other side), torrents, a transfer moved to the background, and the
# package's own suite: of its seven tests five talk to hosts on the
# Internet or need the module build; the other two (lftp-queue-kill and
# ftp-mlsd) have their subject in the test below.
#
# Not seen on the build host when this was written: nothing of it. The
# recipe was written on the workstation from the source.
#
# The archive: lftp.yar.ru publishes no signature this recipe checks. The
# sha256 below is the one in FreeBSD's distinfo and in Homebrew's formula.
set -e
BGP=
TMUXUP=
stopall() {
  if [ -n "$TMUXUP" ]; then
    "$TM" -S "/build/tmp/lftp-smoke-check.$$/tmux.sock" kill-server 2> /dev/null || true
    TMUXUP=
  fi
  for p in $BGP; do
    kill "$p" 2> /dev/null || true
  done
  # run.pl needs up to seven seconds: TERM to its group, then KILL.
  for p in $BGP; do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 15 ]; do
      sleep 1 || true
      n=$((n + 1))
    done
    kill -9 "$p" 2> /dev/null || true
    wait "$p" 2> /dev/null || true
    if kill -0 "$p" 2> /dev/null; then
      echo "process $p of the smoke test is still running" || true
    fi
  done
  BGP=
  rm -f "/build/tmp/lftp-smoke-check.$$/key.txt"
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lftp-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=4.9.3
TARSUM=68116cc184ab660a78a4cef323491e89909e5643b59c7b5f0a14f7c2b20e0a29
TARBALL=/sd/xfer/src/lftp-${VER}.tar.gz
PREFIX=/opt/lftp
SRC=/build/src/lftp-${VER}
STAGE=/build/pkg/lftp-${VER}
DEPOT=/build/depots/lftp-${VER}
PSF=/build/src/lftp.psf
P="$STAGE$PREFIX"
K=/build/src/lftp-compat
# The scratch directory of the test: its home, its working directory, the
# root of the FTP server. The names are longer than 14 characters on purpose.
T=/build/tmp/lftp-smoke-check.$$
H="$T/home"
LH="$H/lftp-home-directory"
W="$T/working-directory"
F="$T/ftp-root-directory"
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
RUN=$R/lftp-run.pl
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
OSSL=/opt/openssl/bin/openssl
OSSLLIB=/opt/openssl/lib/pa1.1
if [ ! -x "$OSSL" ]; then
  OSSL=/build/pkg/openssl-3.5.10/opt/openssl/bin/openssl
  OSSLLIB=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
fi
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
RL=/build/pkg/readline-8.3/opt/readline
[ -f "$RL/lib/libreadline.a" ] || RL=/opt/readline
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
TI="$NC/share/terminfo"
[ -f "$TI/v/vt100" ] || TI=/opt/ncurses/share/terminfo
ICONV=/build/pkg/libiconv-1.19.1/opt/libiconv
[ -f "$ICONV/lib/libiconv.a" ] || ICONV=/opt/libiconv
SFTPD=/opt/openssh/libexec/sftp-server

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/ccs/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
# What configure and make would take from the environment of whoever started
# the build.
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL || true
unset PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR || true
unset CC_FOR_BUILD CPP CXXCPP CPPFLAGS CFLAGS CXXFLAGS LDFLAGS LIBS YACC LEX || true
unset SHLIB_PATH LDOPTS LPATH || true
# sort and the ranges of grep and tr as the lists below have them.
LC_ALL=C
export LC_ALL
umask 022
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" $R/lftp.psf $R/lftp.configure $R/lftp.unconfigure \
    $R/lftp-hpux.patch $R/lftp-probe.cc $R/lftp-run.pl $R/lftp-ftpd.pl \
    $R/lftp-httpd.pl \
    $TOOLS/man-stage.sh $TOOLS/man-hpux.pl $TOOLS/man-scan.pl $TOOLS/man-check.pl \
    $TOOLS/egd-level.pl $TOOLS/make-implicit.sh $TOOLS/depot-deps.sh \
    $TOOLS/depot-printf.sh $TOOLS/depot-pread.sh $TOOLS/depot-iconv.sh \
    $TOOLS/depot-fnmatch.sh $TOOLS/depot-pstat.sh $TOOLS/depot-buildpaths.pl \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h" \
    "$ZLIB/lib/libz.a" "$ZLIB/include/zlib.h" "$ZLIB/include/zconf.h" \
    "$RL/lib/libreadline.a" "$RL/include/readline/readline.h" \
    "$NC/lib/libncursesw.a" "$NC/include/curses.h" "$NC/include/term.h" \
    "$TI/v/vt100" "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h" \
    /build/opt/gcc95/lib/libstdc++.a; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (the helpers of recipes/lftp are staged as $R/lftp-<file>, the tools under $TOOLS; the archives come from the recipes openssl, zlib, readline, ncurses and libiconv)"
    exit 1
  fi
done
for f in "$CC" "$CXX" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$TM" "$OSSL" \
    /opt/mandoc/bin/mandoc /usr/contrib/bin/gzip /usr/bin/patch /usr/bin/env \
    /usr/bin/id /usr/bin/sh /bin/sh /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/ccs/bin/strip /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (gcc 9.5, gmake, perl, gawk, gtar, tmux, mandoc and openssl are depots of this repository)"
    exit 1
  fi
done
for n in tbl neqn nroff col netstat cksum awk sed find sort uniq cmp wc tr head \
    tail ls ps chmod cp mv ln grep date ar ranlib strings uname touch; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run ftpd httpd; do
  "$PERL" -c $R/lftp-$f.pl || { echo "REFUSE: perl does not take $R/lftp-$f.pl"; exit 1; }
done
"$PERL" -MDigest::SHA -MIO::Socket::INET -MIO::Select -MPOSIX -MTime::Local -e 1 ||
  { echo "REFUSE: $PERL has not got Digest::SHA, IO::Socket::INET, IO::Select, POSIX and Time::Local, which the smoke test uses"; exit 1; }
if [ "$(/usr/bin/id -u)" != "0" ]; then
  echo "REFUSE: not root. swpackage needs it."
  exit 1
fi
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool; then
  echo "REFUSE: /var/run/egd-pool is not a socket: prngd is not running. The OpenSSL in lftp and the openssl program of the test take their seed from there."
  exit 1
fi
# The staged lftp reads /opt/lftp/etc/lftp.conf, the path compiled in.
if [ -d "$PREFIX" ] || [ -f "$PREFIX" ] || [ -h "$PREFIX" ]; then
  echo "REFUSE: $PREFIX exists. The lftp of this build reads $PREFIX/etc/lftp.conf, and the test must not depend on what an earlier install left. Remove the depot for the build."
  exit 1
fi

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

eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3000301048 3385456" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV], and README.hpux says OpenSSL 3.5.10"; exit 1 ;;
esac
echo "archives: $SSL ($OV), $ZLIB, $RL, $NC, $ICONV; terminfo $TI; openssl program $OSSL"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T" "$K/ssl/lib" "$K/z/lib" "$K/rl/lib" "$K/rl/include" "$K/nc/lib" "$K/iconv/lib" "$K/iconv/include"
chmod 755 "$T"
mkdir "$H" "$LH" "$W" "$F"
# The compiler's temporary files stay under /build, and no program of the
# build reads or writes root's home. Both get their first values back
# before swpackage runs.
TMPDIR0=${TMPDIR:-}
HOME0=${HOME:-/}
TMPDIR=/build/tmp
HOME=$H
export TMPDIR HOME
# In two steps: a pipeline would hide a failure of gzip.
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar" || { echo "FAIL: gzip did not decompress $TARBALL"; exit 1; }
"$GTAR" -C /build/src -xf "$T/src.tar" || { echo "FAIL: tar did not unpack $T/src.tar into /build/src"; exit 1; }
rm -f "${T:?}/src.tar"
for f in configure Makefile.in lib/Makefile.in lib/config.h.in lib/string.in.h \
    lib/parse-datetime.c src/Makefile.in src/Resolver.cc src/ResMgr.cc \
    src/PollVec.cc src/lftpget lftp.conf doc/lftp.1 doc/lftpget.1 \
    doc/lftp.conf.5 COPYING README FEATURES FAQ NEWS; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC/$f"
    exit 1
  fi
done
cd "$T"
ulimit -c 0

# ---------------------------------------------------------------------
# The helpers of the checks.

# show <file>: its first 60 lines, 300 characters of each.
show() {
  "$PERL" -e 'my $n = 0; while (<>) { chomp; print substr($_, 0, 300), "\n"; last if ++$n >= 60 }' "$1"
}
# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    show "$1"
    flunk "$2 is not empty"
  fi
}
# hasf <file> <text> <what>: a line of the file holds the text as it is
# written. has: the same with a basic regular expression.
hasf() {
  if ! grep -F -e "$2" "$1" > /dev/null; then
    show "$1"
    flunk "$3: no line with the text [$2] in $1"
  fi
}
has() {
  if ! grep -e "$2" "$1" > /dev/null; then
    show "$1"
    flunk "$3: no line like [$2] in $1"
  fi
}
# same <file> <file> <what>
same() {
  if [ ! -f "$1" ]; then
    ls -l "$W"
    flunk "$3: there is no $1"
  elif ! cmp "$1" "$2"; then
    ls -l "$1" "$2"
    flunk "$3: the files differ"
  else
    echo "$3: $(wc -c < "$1" | tr -d ' ') bytes, the same"
  fi
}
# mtime <file>: in seconds since 1970.
mtime() {
  "$PERL" -e 'my @s = stat $ARGV[0]; print @s ? $s[9] : "no file"' "$1"
}
size() {
  "$PERL" -e 'my @s = stat $ARGV[0]; print @s ? $s[7] : 0' "$1"
}
# gone <directory>: remove an empty directory of the test. One that still
# has something in it is listed, and that is a failure.
gone() {
  rmdir "$1" || { ls -la "$1"; flunk "the smoke test left something in $1"; }
}
# c99fmt <file>: the lines of its strings with a printf length modifier the
# libc does not know (z, j, t) or with %lc. Only runs that end with a null
# byte count, as in recipes/sqlite: "strings -a" also prints three printable
# bytes in a row out of the machine code.
c99fmt() {
  "$PERL" -e 'undef $/; binmode STDIN; $_ = <STDIN>; while (/([\x20-\x7e\n]{3,})\0/g) { my $r = $1; print "$r\n" if $r =~ /%[-+ #0]*[0-9*]*(?:\.[0-9*]*)?(?:[jzt][diouxX]|lc)/ }' < "$1"
}
# rn <tag> <seconds> [NAME=value ...] <program> [argument ...]: run it
# through run.pl in the working directory of the test. Its output goes to
# <tag>.out and <tag>.err and into the log, its exit status to RC. The tags
# are kept for the cleanup.
TAGS=
rn() {
  tag=$1
  limit=$2
  shift 2
  TAGS="$TAGS $tag"
  echo "---- $tag: $*"
  RC=0
  "$PERL" "$RUN" "$limit" "$W" "$H" "$@" > "$T/$tag.out" 2> "$T/$tag.err" || RC=$?
  show "$T/$tag.out"
  if [ -s "$T/$tag.err" ]; then
    echo "---- $tag, standard error:"
    show "$T/$tag.err"
  fi
  echo "---- $tag: exit $RC"
}
# pl <perl argument>...: a perl helper of the checks, 60 seconds at most.
pl() {
  "$PERL" "$RUN" 60 "$T" "$H" "$PERL" "$@"
}
# waitfile <file> <pid> <what> <its standard error>: up to 60 seconds for a
# file that a program in the background writes.
waitfile() {
  tries=0
  while [ ! -s "$1" ]; do
    if ! kill -0 "$2" 2> /dev/null || [ $tries -ge 60 ]; then
      cat "$4"
      echo "SMOKE FAIL: $3 did not write $1 ($tries seconds)"
      exit 1
    fi
    sleep 1
    tries=$((tries + 1))
  done
}
# loopback <port> <what>: one listener on that port, bound to 127.0.0.1.
loopback() {
  netstat -an | grep "\.$1 .*LISTEN" > "$T/listen.txt" || true
  cat "$T/listen.txt"
  eq "$(wc -l < "$T/listen.txt" | tr -d ' ')" "1" "listeners on port $1 ($2)"
  has "$T/listen.txt" "127\.0\.0\.1\.$1 .*LISTEN" "$2 listens on 127.0.0.1 alone"
}
# stopbg <pid> <what> <its standard error>: TERM to the run.pl of a server,
# which passes it on; both are gone afterwards.
stopbg() {
  if kill "$1"; then
    rc=0
    wait "$1" || rc=$?
    cat "$3"
    eq "$rc" "124" "exit status of run.pl told to stop $2"
    eq "$(grep -c 'still has a member' "$3" || true)" "0" "processes left of $2"
  else
    cat "$3"
    wait "$1" || true
    flunk "$2 had ended by itself"
  fi
}
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login still gets its seed after the start of
# OpenSSL that follows. STARTS counts those starts.
STARTS=0
bits() {
  rc=0
  pl $TOOLS/egd-level.pl /var/run/egd-pool > "$T/egd.txt" 2>&1 || rc=$?
  BITS=$(sed -n 's|^/var/run/egd-pool: \([0-9][0-9]*\) bits counted$|\1|p' "$T/egd.txt")
  case "$BITS" in
    ''|*[!0-9]*)
      cat "$T/egd.txt"
      echo "SMOKE FAIL: prngd did not answer the count request (exit $rc)"
      exit 1
      ;;
  esac
}
seedwait() {
  bits
  tries=0
  while [ "$BITS" -lt 8192 ]; do
    tries=$((tries + 1))
    if [ $tries -gt 20 ]; then
      echo "SMOKE FAIL: prngd counts $BITS bits after ten minutes of waiting, before $1"
      exit 1
    fi
    sleep 30
    bits
  done
  STARTS=$((STARTS + 1))
  echo "prngd counts $BITS bits before start $STARTS of OpenSSL's generator: $1"
}
# The pane (recipes/tig, recipes/mutt). Its shell has HOME and its history
# file in the scratch directory and ends by itself after ten idle minutes.
newpane() {
  PN=$1
  ( HOME="$H" && HISTFILE="$H/sh_history" && TMOUT=600 &&
    export HOME HISTFILE TMOUT &&
    exec "$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s "$PN" -x 80 -y 24 -c "$T" ) ||
    { echo "SMOKE FAIL: tmux did not start the session $PN on $T/tmux.sock"; exit 1; }
  TMUXUP=1
  sleep 2
}
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t "$PN"
}
key() {
  "$TM" -S "$T/tmux.sock" send-keys -t "$PN" "$@"
}
# waitpane <pattern> <how many lines have it> <what>: up to 60 seconds.
waitpane() {
  i=0
  while :; do
    pane > "$T/screen.txt" || true
    n=$(grep -c -e "$1" "$T/screen.txt" || true)
    [ "$n" -lt "$2" ] || return 0
    i=$((i + 1))
    if [ $i -gt 60 ]; then
      cat "$T/screen.txt"
      flunk "$3 (not $2 lines like [$1] on the screen after 60 seconds)"
      return 0
    fi
    sleep 1
  done
}

# ---------------------------------------------------------------------
# Before the compile: what costs minutes and was never seen on this host.

# 0a. run.pl makes the environment from nothing. The names exported in front
# of it are ones lftp reads.
( http_proxy=http://192.0.2.1:3128 && ftp_proxy=http://192.0.2.1:3128 && LFTP_HOME=/nowhere && COLUMNS=132 &&
  export http_proxy ftp_proxy LFTP_HOME COLUMNS &&
  "$PERL" "$RUN" 60 "$W" "$H" LFTP_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
HOME=$H
LC_ALL=C
LFTP_TEST_WORD=kept
PATH=$PATH
TMPDIR=$H
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under run.pl is:"; cat "$T/env.sorted"; exit 1; }

# 0b. The files the servers give out. No random numbers: the same bytes in
# every run, all 256 values among them, and a date of 2020.
cat > "$T/makefiles.pl" << 'EOF'
use strict;
use warnings;
my ($root) = @ARGV;
my $x = 1;
my $big = '';
while (length $big < 200001) { $x = ($x * 7621 + 1) % 32768; $big .= chr(($x >> 5) & 255) }
my %f = (
    'first-transfer-file.bin' => $big,
    'again-cut-once.bin' => $big,
    'cut-half-way.bin' => $big,
    'slow-sending-file.bin' => $big,
    'queue-first.txt' => "first in the queue\n",
    'queue-second.txt' => "second in the queue\n",
    'glob-alpha.txt' => "alpha\n",
    'glob-beta.txt' => "beta\r\n",
    'mirror-source/top-level.txt' => "top\n",
    'mirror-source/sub-directory/deeper-file.bin' => substr($big, 5000, 30000),
    'mirror-source/sub-directory/empty-file.txt' => '',
);
for my $d ('mirror-source', 'mirror-source/sub-directory') {
    mkdir "$root/$d", 0755 or die "$root/$d: $!\n";
}
for my $n (sort keys %f) {
    open my $h, '>', "$root/$n" or die "$root/$n: $!\n";
    binmode $h;
    print $h $f{$n};
    close $h or die "$root/$n: $!\n";
    chmod 0644, "$root/$n" or die "$root/$n: $!\n";
    utime 1577934245, 1577934245, "$root/$n" or die "$root/$n: $!\n";
}
EOF
pl "$T/makefiles.pl" "$F" || { echo "FAIL: makefiles.pl"; exit 1; }
BIG="$F/first-transfer-file.bin"
eq "$(size "$BIG")" "200001" "size of $BIG"
eq "$("$PERL" -e 'open my $h, "<", $ARGV[0] or die; binmode $h; local $/; my %c; $c{$_}++ for split //, <$h>; print scalar keys %c' "$BIG")" "256" "different byte values in $BIG"

# 0c. The manual pages, for HP's man: filtered in place, and each printed
# once the way HP's man does it. This makes the first part of the staged
# tree.
echo "== manual pages: $(date)"
mkdir -p "$P/bin" "$P/etc" "$P/share/doc/lftp" "$P/share/man/man1" "$P/share/man/man5"
cp "$SRC/doc/lftp.1" "$SRC/doc/lftpget.1" "$P/share/man/man1/"
cp "$SRC/doc/lftp.conf.5" "$P/share/man/man5/"
chmod 644 "$P"/share/man/man1/* "$P"/share/man/man5/*
sh $TOOLS/man-stage.sh "$P" || { echo "FAIL: tools/man-stage.sh"; exit 1; }

# 0d. The directories of links.
for a in libssl.a libcrypto.a; do
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
ln -s "$SSL/include" "$K/ssl/include"
ln -s "$ZLIB/lib/libz.a" "$K/z/lib/libz.a"
ln -s "$ZLIB/include" "$K/z/include"
ln -s "$RL/lib/libreadline.a" "$K/rl/lib/libreadline.a"
ln -s "$RL/include/readline" "$K/rl/include/readline"
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncursesw.a"
ln -s "$NC/include" "$K/nc/include"
ln -s "$ICONV/lib/libiconv.a" "$K/iconv/lib/libiconv.a"
ln -s "$ICONV/include/iconv.h" "$K/iconv/include/iconv.h"

# The flags of the build.
#   -D_REENTRANT        localtime_r() and gmtime_r() are declared under it
#   -D_LARGEFILE_SOURCE fseeko() and ftello() are declared under it; without
#                       it gnulib declares them itself with a 64-bit off_t
#                       over the 32-bit functions
#   -D_PSTAT64          gnulib's getprogname() (tools/depot-pstat.sh)
#   -Dpread=pread64     and pwrite: with a 64-bit off_t the libc's two stay
#                       32-bit calls (tools/depot-pread.sh), and the torrent
#                       code reads and writes its blocks with them
#   -D_FILE_OFFSET_BITS=64   has to stand beside those two and not wait for
#                       config.h: with a 32-bit off_t HP's <unistd.h> then
#                       declares pread64() in two ways and does not compile.
#                       configure took that for a system without <unistd.h>,
#                       and no file of src had close() or getpid()
#   -I$K/ssl/include    and z/include: src/Http.h needs the headers of OpenSSL
#                       and zlib in more files than the Makefile gives them to
#   -I$K/rl/include     configure adds only the directory above readline.h,
#                       and the sources say <readline/readline.h>
#   +b,/usr/lib         the path the loader searches; without it ld writes
#                       the -L directories there
CPPF="-D_REENTRANT -D_LARGEFILE_SOURCE -D_LARGEFILE64_SOURCE -D_FILE_OFFSET_BITS=64 -Dpread=pread64 -Dpwrite=pwrite64 -D_PSTAT64 -I$K/rl/include -I$K/nc/include -I$K/ssl/include -I$K/z/include"
LDF="-L$K/nc/lib -static-libstdc++ -static-libgcc -Wl,+b,/usr/lib"

# 0e. The probe (probe.cc says what it asks).
echo "== probe: $(date)"
"$CXX" -O2 -Wall $CPPF $LDF -o "$T/probe" $R/lftp-probe.cc > "$T/probe.txt" 2>&1 ||
  { cat "$T/probe.txt"; echo "FAIL: recipes/lftp/probe.cc does not compile. It includes and calls what lftp does."; exit 1; }
cat "$T/probe.txt"
rn probe 120 "$T/probe" "$T/probe-scratch-file"
eq "$RC" "0" "exit status of the probe (a line with FAIL above says what is not as the recipe has it)"
eq "$(tail -n 1 "$T/probe.out")" "probe: done" "the last line of the probe"
# Two more, compiled and linked and never run: does the libc have
# res_search(), and dn_expand() with dn_skipname(), under declarations the
# C++ of src/Resolver.cc can call? What it has not got is kept from
# configure: without res_search() lftp has no SRV lookups (off by default),
# without dn_expand() it reads names in such an answer with its own code.
PRESET=
if "$CXX" -O2 -DPROBE_RES $CPPF $LDF -o "$T/probe-res" $R/lftp-probe.cc > "$T/probe.txt" 2>&1; then
  echo "probe: res_search() compiles and links"
  SRVSAY="SRV records of the DNS are read when dns:SRV-query is set to yes."
else
  cat "$T/probe.txt"
  echo "probe: no usable res_search(); configure is told so"
  PRESET="$PRESET ac_cv_search_res_search=no"
  SRVSAY="dns:SRV-query has no effect: SRV records are not read."
fi
if "$CXX" -O2 -DPROBE_DN $CPPF $LDF -o "$T/probe-dn" $R/lftp-probe.cc > "$T/probe.txt" 2>&1; then
  echo "probe: dn_expand() and dn_skipname() compile and link"
else
  cat "$T/probe.txt"
  echo "probe: no usable dn_expand() with dn_skipname(); configure is told so"
  PRESET="$PRESET ac_cv_func_dn_expand=no"
fi
# syslibs <program>: it loads libraries of HP-UX, by their path in /usr/lib,
# and none of ours.
syslibs() {
  /usr/ccs/bin/odump -sllibloadlist "$1" > "$T/libs.txt" 2>&1 || true
  cat "$T/libs.txt"
  has "$T/libs.txt" '/usr/lib/libc\.' "the shared libraries of $1 (the libc)"
  eq "$(grep -E '^ +[1-9][0-9]* ' "$T/libs.txt" | grep -v -c -E '/usr/lib/lib(c|m|dld|nm|nsl|xnet|pthread|sec)\.' || true)" "0" \
    "shared libraries of $1 that are not HP's own"
}
syslibs "$T/probe"

# ---------------------------------------------------------------------
# The patch.
cd "$SRC"
/usr/bin/patch -p0 < $R/lftp-hpux.patch ||
  { echo "FAIL: /usr/bin/patch did not apply recipes/lftp/hpux.patch"; exit 1; }
# hunks <file> <how many comments name the patch in it>
hunks() {
  if [ -f "$1.rej" ]; then
    echo "FAIL: recipes/lftp/hpux.patch left $1.rej"
    exit 1
  fi
  eq "$(grep -c 'recipes/lftp/hpux.patch' "$1" || true)" "$2" "comments of hpux.patch in $1"
}
hunks lib/string.in.h 1
hunks lib/setenv.c 1
hunks src/ResMgr.cc 1
hunks src/Resolver.cc 2
hunks src/PollVec.cc 1
hunks src/FileAccess.cc 1
hunks src/lftp.cc 1
eq "$(grep -c '^exec lftp -c ' src/lftpget || true)" "1" "the line of lftpget that starts lftp"

# ---------------------------------------------------------------------
# configure.
#   --disable-rpath    without it configure adds "-R<directory>" of our link
#                      directories, which HP's ld does not know
#   ac_cv_search_dlopen=no   HP's dlopen() is in libdld, and without modules
#                      lftp would only use it to list library versions
#   ac_cv_need_trio=no the probe has the libc's %lld and %llu; the answer of
#                      configure's own test is the same question
#   gl_cv_func_snprintf_retval_c99=no   the truth about the libc snprintf,
#                      which returns -1 when the output does not fit;
#                      configure's test cannot see it through GCC 9
#   gl_cv_func_fnmatch_gnu=no, _posix=no   the libc fnmatch is wrong outside
#                      the C locale (tools/depot-fnmatch.sh)
#   gl_cv_cc_wallow=none   gnulib's probe for the compiler's warning options
#   ac_cv_func_getipnodebyname=no, ac_cv_func_gethostbyname2=no   lookups go
#                      through gethostbyname() alone
echo "== configure: $(date)"
# shellcheck disable=SC2086
/usr/bin/sh ./configure CC="$CC" CXX="$CXX" CFLAGS="-O2" CXXFLAGS="-O2" CPPFLAGS="$CPPF" \
  LDFLAGS="$LDF" LIBS="-lncursesw" AWK="$GAWK" MAKE="$MAKE" YACC=: \
  --prefix=$PREFIX --sysconfdir=$PREFIX/etc --mandir=$PREFIX/share/man \
  --without-modules --disable-ipv6 --disable-nls --disable-rpath \
  --disable-threads --disable-year2038 --disable-dependency-tracking \
  --disable-silent-rules --without-gnutls --with-openssl=$K/ssl \
  --with-zlib=$K/z --without-expat --without-libidn2 --with-readline=$K/rl \
  --with-readline-lib="-lreadline -lncursesw" --with-included-regex \
  --with-libiconv-prefix=$K/iconv --without-libintl-prefix \
  ac_cv_search_dlopen=no ac_cv_need_trio=no ac_cv_func_openpty=no \
  ac_cv_func_getipnodebyname=no ac_cv_func_gethostbyname2=no \
  gl_cv_func_snprintf_retval_c99=no gl_cv_func_fnmatch_gnu=no \
  gl_cv_func_fnmatch_posix=no gl_cv_cc_wallow=none $PRESET > configure.out 2>&1 ||
  { tail -n 60 configure.out; echo "FAIL: configure (the reason is at the end of $SRC/config.log)"; exit 1; }
echo "== configure, done: $(date)"
tail -n 15 configure.out
# libtool writes "-lstdc++ -lm -lgcc_s" (its postdeps for C++) into every .la
# file, and the program then loads libstdc++.sl and libgcc_s of /opt/gcc95
# whatever -static-libstdc++ says. g++ adds the two by itself, static.
sed '/^postdeps=".*-lstdc++/s/=.*/=""/' libtool > libtool.new
cat libtool.new > libtool
rm -f libtool.new
eq "$(grep -c '^postdeps=""$' libtool || true)" "2" "empty postdeps in libtool (C and C++)"
# For the log: tests that ended on a declaration. gnulib asks some of its
# questions that way, so a line here is not a failure by itself.
grep 'error: conflicting types for' config.log | sort | uniq -c || true
for d in USE_OPENSSL DISABLE_IPV6 HAVE_TIGETSTR HAVE_CURSES_H HAVE_TERM_H HAVE_DEV_PTMX \
    HAVE_SYS_STROPTS_H HAVE_ICONV; do
  eq "$(grep -c "^#define $d 1" lib/config.h || true)" "1" "$d in lib/config.h"
done
for d in USE_GNUTLS ENABLE_NLS HAVE_DLOPEN HAVE_OPENPTY HAVE__GETPTY WITH_MODULES HAVE_LIBEXPAT \
    HAVE_EXPAT_H SOCKS4 SOCKS5 SOCKS_DANTE DNSSEC_LOCAL_VALIDATION HAVE_GETIPNODEBYNAME \
    HAVE_GETHOSTBYNAME2 HAVE_SNPRINTF_RETVAL_C99 TRIO_REPLACE_STDIO; do
  eq "$(grep -c "^#define $d " lib/config.h || true)" "0" "$d in lib/config.h"
done
for d in lib src; do
  eq "$(grep '^CPPFLAGS = ' $d/Makefile | grep -c -e ' -D_FILE_OFFSET_BITS=64 ' || true)" "1" "_FILE_OFFSET_BITS=64 in CPPFLAGS of $d/Makefile"
done
# A header configure reports missing because our flags break it.
for d in UNISTD STDLIB STRING FCNTL SYS_TYPES SYS_STAT SYS_SOCKET; do
  eq "$(grep -c "^#define HAVE_${d}_H 1" lib/config.h || true)" "1" "HAVE_${d}_H in lib/config.h"
done
grep -E '^#define (HAVE_RES_SEARCH|HAVE_DN_EXPAND|HAVE_HSTRERROR|HAVE_GETADDRINFO|HAVE_CLOCK_GETTIME) ' lib/config.h || true
eq "$(grep -c -E '^REPLACE_FNMATCH = 1' lib/Makefile || true)" "1" "gnulib's fnmatch chosen in lib/Makefile"
grep -E '^(LIBS|READLINE_LIBS|READLINE_LDFLAGS|OPENSSL_LIBS|OPENSSL_LDFLAGS|ZLIB|ZLIB_LDFLAGS|LTLIBICONV|LIB_CRYPTO|LIB_SELECT|LIB_POLL|LIBSOCKET|INET_PTON_LIB|LIB_CLOCK_GETTIME|TRIO|HOSTENT_LIB) = ' src/Makefile
eq "$(grep -E '^LIBS = ' src/Makefile | grep -c -E -e '-l(curses|termcap|dld|dl|iconv)( |$)' || true)" "0" "libraries in LIBS that were not meant"
eq "$(sed -n 's/^OPENSSL_LDFLAGS = //p' src/Makefile)" "-L$K/ssl/lib" "OPENSSL_LDFLAGS in src/Makefile"
eq "$(sed -n 's/^LTLIBICONV = //p' src/Makefile | grep -c -e "-L$K/iconv/lib -liconv" || true)" "1" "LTLIBICONV in src/Makefile with the static libiconv"

# ---------------------------------------------------------------------
# make: lib and src. The top Makefile would go on into po, contrib and
# tests. In each with -n first: nothing may want to run bison or the
# autotools. src comes after lib is built, because its rules ask for
# lib/libgnu.la.
mk() {
  "$MAKE" -C "$1" -j1 V=1 MAKEINFO=:
}
WANTS='build-aux/missing|(^|[ /;&(])(bison|yacc|aclocal|automake|autoconf|autoheader)(-[0-9.]*)? '
echo "== make: $(date)"
for d in lib src; do
  "$MAKE" -C $d -n V=1 > make-n.out 2>&1 || { tail -n 40 make-n.out; echo "FAIL: make -n in $d"; exit 1; }
  if grep -E "$WANTS" make-n.out > "$T/wants.txt"; then
    show "$T/wants.txt"
    echo "FAIL: make in $d would start one of the programs above"
    exit 1
  fi
  if ! mk $d >> make.out 2>&1; then
    # Every file that does not compile, in one run.
    echo "make in $d failed; once more with -k: $(date)"
    "$MAKE" -C $d -j1 -k V=1 MAKEINFO=: > make-k.out 2>&1 || true
    grep -E 'error:|undefined|Unsatisfied|FATAL' make-k.out | head -n 60 || true
    tail -n 15 make-k.out
    echo "FAIL: make in $d ($SRC/make.out, make-k.out)"
    exit 1
  fi
  echo "== make in $d, done: $(date)"
done
# From here on a failed check is counted, and the recipe goes on to the end
# of the smoke test.
HARD=no
# What the compiler and ld said, for the log: a warning is no failure.
grep 'warning:' make.out | sed -n 's/.*\(\[-W[^]]*\]\).*/\1/p' | sort | uniq -c | sort -rn | head -n 30
grep 'warning:' make.out | grep -v '\[-W' | sort | uniq -c | head -n 20 || true
sh $TOOLS/make-implicit.sh make.out || flunk "make-implicit.sh on make.out"
if [ ! -x src/lftp ]; then
  echo "FAIL: no src/lftp after make"
  exit 1
fi
eq "$(find . -name '*.sl' -print | wc -l | tr -d ' ')" "0" "shared libraries in the build tree"
# The formats of every object, for the reason given at the top.
find lib src -name '*.o' -print > "$T/objects.list"
echo "objects: $(wc -l < "$T/objects.list" | tr -d ' ')"
[ "$(wc -l < "$T/objects.list" | tr -d ' ')" -gt 100 ] || flunk "fewer than 100 objects in lib and src"
cp /dev/null "$T/object-formats.txt"
while read -r o; do
  c99fmt "$o" > "$T/one-object.txt"
  if [ -s "$T/one-object.txt" ]; then
    case "$o" in
      */parse-datetime.o|*-parse-datetime.o)
        echo "$o: $(wc -l < "$T/one-object.txt" | tr -d ' ') lines of its debug messages have such a format (expected)"
        ;;
      *) echo "$o:"; cat "$T/one-object.txt" ;;
    esac >> "$T/object-formats.txt"
  fi
done < "$T/objects.list"
cat "$T/object-formats.txt"
eq "$(grep -v -c '(expected)$' "$T/object-formats.txt" || true)" "0" "lines above with a printf format the libc does not know"
# iconv is GNU's, from the archive; one of the three functions that would
# start a pty some other way, or the libc's own line editor, is not there.
/usr/ccs/bin/nm src/lftp > "$T/syms.txt"
[ "$(grep -c 'libiconv_open' "$T/syms.txt" || true)" -gt 0 ] || flunk "no libiconv_open in src/lftp"

# ---------------------------------------------------------------------
# The staged tree. "make install" is not run: it goes through po, contrib
# and the scripts that are left out.
echo "== staging: $(date)"
cp src/lftp "$P/bin/lftp"
chmod 755 "$P/bin/lftp"
# These four read the symbols, so they come before strip, and before
# lftpget, which is no program.
sh $TOOLS/depot-fnmatch.sh "$P" || flunk "depot-fnmatch.sh: exit status $? (1: lftp has the libc's fnmatch)"
sh $TOOLS/depot-pread.sh "$P" || flunk "depot-pread.sh: exit status $? (1: lftp has the 32-bit pread or pwrite)"
sh $TOOLS/depot-iconv.sh "$P" || flunk "depot-iconv.sh: exit status $? (1: lftp has the libc's iconv)"
sh $TOOLS/depot-pstat.sh "$P" || flunk "depot-pstat.sh: exit status $? (1: lftp has the 32-bit pstat_getproc)"
ls -l "$P/bin/lftp"
/usr/ccs/bin/strip "$P/bin/lftp"
ls -l "$P/bin/lftp"
sed 's|^exec lftp -c |exec /opt/lftp/bin/lftp -c |' src/lftpget > "$P/bin/lftpget"
chmod 755 "$P/bin/lftpget"
eq "$(grep -c '^exec /opt/lftp/bin/lftp -c ' "$P/bin/lftpget" || true)" "1" "the line of the staged lftpget that starts lftp"
eq "$("$PERL" -ne '$n += tr/\200-\377//; END { print $n + 0 }' "$P/bin/lftpget")" "0" "bytes outside ASCII in lftpget"
/usr/bin/sh -n "$P/bin/lftpget" || flunk "HP's sh does not take lftpget"
cp lftp.conf "$P/etc/lftp.conf.default"
for f in COPYING README FEATURES FAQ NEWS; do
  cp "$f" "$P/share/doc/lftp/$f"
done
cp $R/lftp-hpux.patch "$P/share/doc/lftp/hpux.patch"
chmod 644 "$P/etc/lftp.conf.default" "$P"/share/doc/lftp/*
X="$P/bin/lftp"
syslibs "$X"

# ---------------------------------------------------------------------
# The smoke test. Every run of lftp goes through run.pl: HOME and LFTP_HOME
# in the scratch directory, no proxy, a time limit. Every server is on
# 127.0.0.1 and named by number.
cd "$T"
echo "== smoke test: $(date)"
# lftp, and the sftp-server the stand-in for ssh starts with -e. The one of
# somebody's sftp or scp login has other arguments or none.
ours() {
  /usr/bin/env UNIX95=1 ps -eo 'pid comm args' |
    awk '$2 ~ /^(.*\/)?lftp$/ || ($2 ~ /^(.*\/)?sftp-server$/ && / -e *$/) { print $1, $2 }' | sort
}
tmpfiles() {
  ls -a /tmp /var/tmp | grep -i lftp | grep -v '^lftp-build\.status$' || true
}
ours > "$T/ps.before"
tmpfiles > "$T/tmp.before"
# ftp:ssl-allow no: ftpd.pl has no TLS. The rest makes a failure end soon.
cat > "$LH/rc" << 'EOF'
set ftp:ssl-allow no
set net:max-retries 2
set net:reconnect-interval-base 1
set net:reconnect-interval-multiplier 1
set net:timeout 30
set dns:max-retries 1
set cmd:fail-exit yes
EOF
# lf <tag> <seconds> <commands>: one run of lftp -c.
lf() {
  rn "$1" "$2" "LFTP_HOME=$LH" "$X" -c "$3"
}

# 1. The version, and that the rc file is read.
rn version 60 "LFTP_HOME=$LH" "$X" --version
eq "$RC" "0" "exit status of lftp --version"
has "$T/version.out" "^LFTP | Version $VER |" "the first line of lftp --version"
# "set" alone prints what differs from the defaults. ("set <name>" with no
# value takes a setting back.)
lf settings 60 'set net:max-retries 7; set'
eq "$RC" "0" "exit status of lftp -c set"
hasf "$T/settings.out" "set net:max-retries 7" "the value set on the command line"
hasf "$T/settings.out" "set net:reconnect-interval-base 1" "the value from the rc file"

# 2. A local command: the child stops itself, lftp continues it.
lf shell 60 '!echo from-the-shell'
eq "$RC" "0" "exit status of a ! command"
eq "$(cat "$T/shell.out")" "from-the-shell" "the output of a ! command"
lf shellrc 60 '!exit 3'
eq "$RC" "3" "exit status of lftp after a ! command that ended with 3"

# 3. The FTP server.
cp /dev/null "$T/ftpd.log"
"$PERL" "$RUN" 2700 "$W" "$H" "$PERL" $R/lftp-ftpd.pl "$T/ftpd.port" "$F" "$T/ftpd.log" "$T/allow" 2600 \
  > "$T/ftpd.out" 2> "$T/ftpd.err" &
FTPP=$!
BGP="$BGP $FTPP"
waitfile "$T/ftpd.port" "$FTPP" "the FTP server" "$T/ftpd.err"
FP=$(cat "$T/ftpd.port")
loopback "$FP" "the FTP server"
O="open -u guest,letmein -p $FP 127.0.0.1"

# 3a. get: every byte and the date.
lf get 120 "$O; get first-transfer-file.bin"
eq "$RC" "0" "exit status of get"
same "$W/first-transfer-file.bin" "$BIG" "the file that came with get"
eq "$(mtime "$W/first-transfer-file.bin")" "1577934245" "date of the file that came with get"
hasf "$T/ftpd.log" "SENT 200001 /first-transfer-file.bin" "the log of the FTP server"

# 3b. The data connection is cut half way: lftp goes on by itself, with
# REST, in the same run.
lf again 180 "$O; get again-cut-once.bin"
eq "$RC" "0" "exit status of a get whose data connection was cut once"
same "$W/again-cut-once.bin" "$BIG" "the file that was cut once"
hasf "$T/ftpd.log" "CUT 100000 /again-cut-once.bin" "the log of the FTP server"
AGAIN=$(sed -n 's/^C[0-9]* SENT \([0-9]*\) .again-cut-once.bin$/\1/p' "$T/ftpd.log" | head -n 1)
echo "the second part had ${AGAIN:-no} bytes"
if [ -z "$AGAIN" ] || [ "$AGAIN" -ge 200001 ] || [ "$AGAIN" -lt 100001 ]; then
  flunk "the transfer that was cut once was not continued: the second part had [${AGAIN:-no}] of 200001 bytes"
fi

# 3c. Cut, and the server stays away: the run fails and leaves a part of the
# file. "get -c" in another run completes it from there.
lf cut 180 "$O; get cut-half-way.bin"
[ "$RC" != 0 ] || flunk "a get that was cut and never completed ended with status 0"
hasf "$T/cut.err" "max-retries exceeded" "what lftp says when the server stays away"
HALF=$(size "$W/cut-half-way.bin")
echo "the part on disk has $HALF bytes"
if [ "$HALF" -lt 1 ] || [ "$HALF" -gt 100000 ]; then
  flunk "the part of cut-half-way.bin has $HALF bytes; the server sent 100000 of 200001"
fi
touch "$T/allow"
# Only the lines from here on: the run "again" may have sent the same REST.
SEEN=$(wc -l < "$T/ftpd.log")
lf resume 180 "$O; get -c cut-half-way.bin"
eq "$RC" "0" "exit status of get -c"
same "$W/cut-half-way.bin" "$BIG" "the file completed with get -c"
eq "$(awk -v n="$SEEN" 'NR > n' "$T/ftpd.log" | grep -c "^C[0-9]* REST $HALF\$" || true)" "1" "lines REST $HALF in the log of the FTP server"
hasf "$T/ftpd.log" "SENT $((200001 - HALF)) /cut-half-way.bin" "the log of the FTP server"

# 3d. put.
lf put 120 "$O; put first-transfer-file.bin -o put-target-file.bin"
eq "$RC" "0" "exit status of put"
same "$F/put-target-file.bin" "$BIG" "the file that went up with put"
echo "date of the file on the server: $(mtime "$F/put-target-file.bin") (sent with MFMT; the original has 1577934245)"

# 3e. A listing as the server sends it, cls, and a wildcard. gnulib's
# fnmatch does the matching.
lf ls 120 "$O; ls mirror-source"
eq "$RC" "0" "exit status of ls"
has "$T/ls.out" '^drwxr-xr-x .* sub-directory' "the directory in the listing"
has "$T/ls.out" '^-rw-r--r-- .* 4 Jan  2  2020 top-level.txt' "the file in the listing"
lf cls 120 "$O; cls -1 glob-*.txt"
eq "$RC" "0" "exit status of cls"
eq "$(sort "$T/cls.out" | tr '\n' ' ')" "glob-alpha.txt glob-beta.txt " "the output of cls -1 glob-*.txt"
lf mget 120 "$O; mget glob-?????.txt glob-b*a.txt"
eq "$RC" "0" "exit status of mget"
same "$W/glob-alpha.txt" "$F/glob-alpha.txt" "the file of the first pattern"
same "$W/glob-beta.txt" "$F/glob-beta.txt" "the file of the second pattern"

# 3f. mirror, and mirror -R into a new directory on the server.
lf mirror 180 "$O; mirror -v mirror-source mirrored-local-tree"
eq "$RC" "0" "exit status of mirror"
lf mirrorr 180 "$O; mirror -R -v mirrored-local-tree mirrored-back-tree"
eq "$RC" "0" "exit status of mirror -R"
for n in top-level.txt sub-directory/deeper-file.bin sub-directory/empty-file.txt; do
  same "$W/mirrored-local-tree/$n" "$F/mirror-source/$n" "mirror: $n"
  same "$F/mirrored-back-tree/$n" "$F/mirror-source/$n" "mirror -R: $n"
done
eq "$(mtime "$W/mirrored-local-tree/top-level.txt")" "1577934245" "date of a mirrored file"
for d in "$W/mirrored-local-tree" "$F/mirrored-back-tree"; do
  if [ -d "$d" ]; then
    eq "$(cd "$d" && find . -print | sort | tr '\n' ' ')" \
      ". ./sub-directory ./sub-directory/deeper-file.bin ./sub-directory/empty-file.txt ./top-level.txt " \
      "what is in $d"
  fi
done

# 3g. A queue of two jobs: one after the other, both done when lftp ends.
lf queue 180 "$O; queue get queue-first.txt; queue get queue-second.txt; wait all; echo queue-is-empty"
eq "$RC" "0" "exit status of the run with the queue"
hasf "$T/queue.out" "queue-is-empty" "what comes after wait all"
same "$W/queue-first.txt" "$F/queue-first.txt" "the first job of the queue"
same "$W/queue-second.txt" "$F/queue-second.txt" "the second job of the queue"
eq "$(awk '$2 == "SENT" && $4 ~ /^\/queue-/ { print $4 }' "$T/ftpd.log" | tr '\n' ' ')" \
  "/queue-first.txt /queue-second.txt " "the order the server sent them in"

# 3h. A login with the wrong word fails with the server's answer, and with
# a status that is not 0.
lf wrong 120 "open -u guest,not-the-word -p $FP 127.0.0.1; ls"
[ "$RC" != 0 ] || flunk "a login with a wrong password ended with status 0"
hasf "$T/wrong.err" "530 Wrong password for this user." "what lftp says about a wrong password"

# 3i. SIGTERM ends a transfer. HP's sh sends SIGCONT behind it. The process
# is the one run.pl started and wrote down in this run.
"$PERL" "$RUN" 240 "$W" "$H" "RUN_PIDFILE=$T/lftp.pid" "LFTP_HOME=$LH" "$X" -c "$O; get slow-sending-file.bin" \
  > "$T/term.out" 2> "$T/term.err" &
TERMP=$!
BGP="$BGP $TERMP"
waitfile "$W/slow-sending-file.bin" "$TERMP" "the slow get" "$T/term.err"
LPID=$(cat "$T/lftp.pid")
case "$LPID" in
  ''|*[!0-9]*) echo "SMOKE FAIL: $T/lftp.pid holds [$LPID]"; exit 1 ;;
esac
LCOMM=$(/usr/bin/env UNIX95=1 ps -p "$LPID" -o comm= | tr -d ' ')
case "$LCOMM" in
  */lftp|lftp)
    kill -TERM "$LPID"
    rc=0
    wait "$TERMP" || rc=$?
    cat "$T/term.err"
    eq "$rc" "143" "exit status of run.pl for an lftp that got SIGTERM"
    ;;
  *)
    flunk "process $LPID is [$LCOMM] and not lftp"
    kill "$TERMP" || true
    wait "$TERMP" || true
    ;;
esac
BGP=" $FTPP"
SLOW=$(size "$W/slow-sending-file.bin")
[ "$SLOW" -lt 200001 ] || flunk "the slow transfer had ended before the signal"

# 4. sftp, with a script in the place of ssh. It writes down what lftp gave
# it, asks for the word on its controlling terminal as ssh does, and turns
# into sftp-server, which speaks on the two pipes.
if [ -x "$SFTPD" ]; then
  cat > "$T/fakessh.sh" << EOF
echo "\$*" > $T/ssh.args
if ( exec 3< /dev/tty ) 2> /dev/null; then
  printf "%s's password%s" guest ': ' > /dev/tty
  IFS= read -r word < /dev/tty
  echo "\$word" > $T/ssh.word
else
  echo "no controlling terminal" > $T/ssh.word
fi
exec $SFTPD -e
EOF
  bits
  echo "prngd counts $BITS bits before sftp"
  lf sftp 180 "set sftp:connect-program '/usr/bin/sh $T/fakessh.sh'; open -u guest,letmein sftp://127.0.0.1; get $BIG -o over-sftp-file.bin; put over-sftp-file.bin -o $F/put-over-sftp.bin; ls $F/mirror-source"
  bits
  echo "prngd counts $BITS bits after sftp"
  eq "$RC" "0" "exit status of the sftp run"
  if [ -f "$T/ssh.args" ] && [ -f "$T/ssh.word" ]; then
    eq "$(cat "$T/ssh.args")" "-s -l guest 127.0.0.1 sftp" "the arguments lftp gives to ssh"
    eq "$(cat "$T/ssh.word")" "letmein" "the word lftp typed on the terminal of the stand-in"
  else
    flunk "the stand-in for ssh was not started"
  fi
  same "$W/over-sftp-file.bin" "$BIG" "the file that came with sftp"
  same "$F/put-over-sftp.bin" "$BIG" "the file that went up with sftp"
  hasf "$T/sftp.out" "top-level.txt" "the listing over sftp"
  SFTPSAY="  get, put, ls and the password dialogue over sftp ran against the sftp-server
  of the openssh depot, with a script in the place of ssh. ssh itself was not
  part of the test."
else
  echo "NOT TRIED: sftp ($SFTPD is not there)"
  SFTPSAY="  NOT tried: sftp. The build host had no sftp-server to try it with."
fi

# 5. HTTP: get, resume, and a redirection through lftpget.
"$PERL" "$RUN" 1500 "$W" "$H" "$PERL" $R/lftp-httpd.pl "$T/httpd.port" "$BIG" "$T/httpd.log" 1400 \
  > "$T/httpd.out" 2> "$T/httpd.err" &
HTTPP=$!
BGP="$BGP $HTTPP"
waitfile "$T/httpd.port" "$HTTPP" "the HTTP server" "$T/httpd.err"
HP=$(cat "$T/httpd.port")
loopback "$HP" "the HTTP server"
lf http 120 "get http://127.0.0.1:$HP/served-over-http.bin"
eq "$RC" "0" "exit status of get over http"
same "$W/served-over-http.bin" "$BIG" "the file that came over http"
hasf "$T/httpd.log" "GET /served-over-http.bin 200 ua=lftp/$VER range=-" "the log of the HTTP server"
"$PERL" -e 'my ($i, $o) = @ARGV; open my $h, "<", $i or die; binmode $h; read $h, my $b, 70000; open my $w, ">", $o or die; binmode $w; print $w $b; close $w or die' "$BIG" "$W/http-resumed.bin"
lf httpc 120 "get -c http://127.0.0.1:$HP/served-over-http.bin -o http-resumed.bin"
eq "$RC" "0" "exit status of get -c over http"
same "$W/http-resumed.bin" "$BIG" "the file completed over http"
hasf "$T/httpd.log" "GET /served-over-http.bin 206 ua=lftp/$VER range=bytes=70000-" "the log of the HTTP server"
lf http404 120 "get http://127.0.0.1:$HP/not-there.bin"
[ "$RC" != 0 ] || flunk "get of a page that is not there ended with status 0"
hasf "$T/http404.err" "404" "what lftp says about a page that is not there"
# lftpget as it is installed, but for the path of lftp.
sed "s|^exec /opt/lftp/bin/lftp |exec $X |" "$P/bin/lftpget" > "$T/lftpget-staged.sh"
rn lftpget 120 "LFTP_HOME=$LH" /usr/bin/sh "$T/lftpget-staged.sh" "http://127.0.0.1:$HP/moved.bin"
eq "$RC" "0" "exit status of lftpget"
same "$W/moved.bin" "$BIG" "the file lftpget fetched through a redirection"
stopbg "$HTTPP" "the HTTP server" "$T/httpd.err"
BGP=" $FTPP"
cat "$T/httpd.log"

# 6. The prompt with line editing, in a pane. "echo line-edited" is typed,
# control-A goes to the beginning and "!" makes it a shell command; the up
# arrow brings it back.
cat > "$T/go.sh" << EOF
$PERL $RUN 400 $W $H RUN_TTY=1 TERM=vt100 TERMINFO=$TI LFTP_HOME=$LH $X
rc=\$?
echo
echo lftp-exit-\$rc
EOF
newpane edit
key "sh $T/go.sh" Enter
waitpane '^lftp :~>' 1 "no prompt of lftp"
key 'echo line-edited' C-a '!' Enter
waitpane '^line-edited' 1 "the edited line did not run"
key Up Enter
waitpane '^line-edited' 2 "the line from the history did not run"
key 'exit' Enter
waitpane '^lftp-exit-' 1 "lftp did not end after exit"
cat "$T/screen.txt"
eq "$(grep -c '^lftp-exit-0' "$T/screen.txt" || true)" "1" "exit status 0 of the interactive lftp on the screen"
"$TM" -S "$T/tmux.sock" kill-server || flunk "tmux did not stop its server"
TMUXUP=
if [ -f "$LH/rl_history" ]; then
  hasf "$LH/rl_history" '!echo line-edited' "the history file"
else
  ls -la "$LH"
  flunk "the interactive lftp wrote no rl_history"
fi

# 7. HTTPS with a certificate made here: taken when ssl:ca-file names it,
# refused when nothing does. These are the starts of OpenSSL's generator.
printf 'HTTP/1.0 200 ok\r\nContent-Type: application/octet-stream\r\nContent-Length: 200001\r\n\r\n' > "$T/tls-answer.http"
cat "$BIG" >> "$T/tls-answer.http"
seedwait "openssl req"
rc=0
"$PERL" "$RUN" 300 "$T" "$H" "SHLIB_PATH=$OSSLLIB" "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 -days 2 \
  -keyout "$T/key.txt" -out "$T/cert.txt" > "$T/req.err" 2>&1 || rc=$?
if [ "$rc" != 0 ] || [ ! -s "$T/cert.txt" ]; then
  cat "$T/req.err"
  echo "SMOKE FAIL: openssl req made no certificate (exit $rc)"
  exit 1
fi
TP=$((20000 + $$ % 20000))
tries=0
while netstat -an | grep "\.$TP .*LISTEN" > /dev/null && [ $tries -lt 50 ]; do
  TP=$((TP + 1))
  tries=$((tries + 1))
done
seedwait "openssl s_server"
"$PERL" "$RUN" 1200 "$T" "$H" "SHLIB_PATH=$OSSLLIB" "$OSSL" s_server -accept "127.0.0.1:$TP" \
  -cert "$T/cert.txt" -key "$T/key.txt" -HTTP -naccept 6 -quiet > "$T/s_server.out" 2> "$T/s_server.err" &
TLSP=$!
BGP="$BGP $TLSP"
tries=0
while ! netstat -an | grep "\.$TP .*LISTEN" > /dev/null; do
  tries=$((tries + 1))
  if [ $tries -gt 60 ] || ! kill -0 "$TLSP" 2> /dev/null; then
    cat "$T/s_server.out" "$T/s_server.err"
    echo "SMOKE FAIL: the TLS server does not listen on port $TP"
    exit 1
  fi
  sleep 1
done
loopback "$TP" "the TLS server"
seedwait "lftp, https with ssl:ca-file"
lf tls 240 "set ssl:ca-file $T/cert.txt; get https://127.0.0.1:$TP/tls-answer.http -o over-tls-file.bin"
eq "$RC" "0" "exit status of get over https"
same "$W/over-tls-file.bin" "$BIG" "the file that came over https"
eq "$(grep -c 'WARNING: SSL_CTX_load_verify_locations' "$T/tls.err" || true)" "0" "complaints about ssl:ca-file"
seedwait "lftp, https with no certificate to check against"
lf tlsno 240 "get https://127.0.0.1:$TP/tls-answer.http -o over-tls-refused.bin"
[ "$RC" != 0 ] || flunk "a certificate nobody vouches for was taken"
hasf "$T/tlsno.err" "Certificate verification" "what lftp says about that certificate"
eq "$(size "$W/over-tls-refused.bin")" "0" "bytes saved from the server lftp could not check"
stopbg "$TLSP" "the TLS server" "$T/s_server.err"
BGP=" $FTPP"
rm -f "${T:?}/key.txt"
eq "$STARTS" "4" "starts of OpenSSL's generator"

# 8. The end: the FTP server stops, no lftp is left (one that had moved
# itself to the background would show up here), and no new file in the
# temporary directories.
stopbg "$FTPP" "the FTP server" "$T/ftpd.err"
BGP=
cat "$T/ftpd.log"
eq "$(netstat -an | grep -c "\.$FP .*LISTEN" || true)" "0" "listeners on port $FP after the FTP server"
ours > "$T/ps.after"
comm -13 "$T/ps.before" "$T/ps.after" > "$T/ps.new"
[ ! -s "$T/ps.new" ] || { cat "$T/ps.new"; flunk "an lftp or its sftp-server is still there"; }
tmpfiles > "$T/tmp.after"
cmp "$T/tmp.before" "$T/tmp.after" || { cat "$T/tmp.after"; flunk "new files in /tmp or /var/tmp"; }
if [ -d "$PREFIX" ]; then
  flunk "the test made $PREFIX"
fi

# ---------------------------------------------------------------------
# README.hpux.
cat > "$P/share/doc/lftp/README.hpux" << EOF
lftp $VER for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from http://lftp.yar.ru/ftp/lftp-$VER.tar.gz
by recipes/lftp/build.sh of the hpux-depots repository.

  /opt/lftp/bin/lftp       the client
  /opt/lftp/bin/lftpget    fetch one URL (a sh script around lftp)

Licence: GPL version 3 or later, in COPYING beside this file. The source was
changed: hpux.patch beside this file is every change, and lftpget starts
lftp by its full path.

Settings

  lftp reads /opt/lftp/etc/lftp.conf, ~/.lftprc and ~/.config/lftp/rc. The
  first is not there after an install. The file of the release is
  /opt/lftp/etc/lftp.conf.default; copy it to lftp.conf to use it.
  lftp writes ~/.local/share/lftp (history, transfer_log, sockets of
  background jobs) and ~/.cache/lftp. When the directory ~/.lftp exists, or
  LFTP_HOME names one, everything goes there instead.
  ~/.netrc is read for names and passwords.

Certificates

  This depot has no list of certificate authorities. An HTTPS or FTPS server
  is refused with "Certificate verification" until lftp has one:
      set ssl:ca-file /path/to/ca-bundle.crt
  in one of the files above. A certificate of your own server can be named
  the same way. Do not set ssl:verify-certificate to no for a password.
  FTP: lftp asks a server that offers TLS for it by itself (ftp:ssl-allow);
  with "set ftp:ssl-force yes" it refuses to log in without.

What was tried on the build host, all of it on 127.0.0.1

  ftp: get, a transfer cut half way that continues by itself, get -c, put,
  ls, cls, mget with wildcards, mirror, mirror -R, a queue of two jobs, a
  wrong password, SIGTERM. http: get, get -c, a redirection, a missing page.
  https: a certificate named with ssl:ca-file, and one refused. The prompt
  with line editing.
$SFTPSAY
  NOT tried: ftps, a real ssh, fish, torrents, a proxy, a name lookup, a
  file above 2 GB, a transfer moved to the background, mirror --delete.

On this system

  - sftp needs an ssh program in PATH (the openssh depot has one).
  - fish:// runs a shell on the other side and copies with dd there.
  - Leaving lftp with transfers still running moves it to the background.
    "attach" with its process id, typed in another lftp, takes it back;
    "set cmd:move-background no" keeps lftp from doing that.
  - mirror --delete, and a mirror that replaces a directory by a file,
    remove local directories with "rm -rf". Try --dry-run first.
  - IPv6: this kernel has none, and it is not compiled in.
  - $SRVSAY
  - Random numbers: OpenSSL takes its seed from prngd (/var/run/egd-pool)
    with the first TLS connection of a run. A loop of many short https runs
    can empty prngd, and sshd refuses logins then; one lftp with many
    commands takes one seed.
  - Terminal descriptions come from /opt/ncurses/share/terminfo (the ncurses
    depot), or from TERMINFO. The prompt works without, with less editing.
  - Not compiled in: WebDAV listings (expat), names outside ASCII in a host
    name (IDN), DNSSEC, SOCKS, translated messages, loadable modules.
  - Linked in: OpenSSL 3.5.10, zlib 1.4, readline 8.3, ncurses 6.6,
    libiconv 1.19.1, libstdc++.
  - Left out of the depot: verify-file, convert-mozilla-cookies,
    import-netscape, import-ncftp and xdg-move of the release.
EOF
chmod 644 "$P/share/doc/lftp/README.hpux"

# The staged tree, name by name.
echo "== the staged tree: $(date)"
ls -lR "$P"
eq "$(cd "$P" && find . -type f -print | sort | tr '\n' ' ')" \
  "./bin/lftp ./bin/lftpget ./etc/lftp.conf.default ./share/doc/lftp/COPYING ./share/doc/lftp/FAQ ./share/doc/lftp/FEATURES ./share/doc/lftp/NEWS ./share/doc/lftp/README ./share/doc/lftp/README.hpux ./share/doc/lftp/hpux.patch ./share/man/man1/lftp.1 ./share/man/man1/lftpget.1 ./share/man/man5/lftp.conf.5 " \
  "the files of the staged tree"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "links and special files in the staged tree"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "set-id files in the staged tree"
eq "$(find "$STAGE" -type f ! -perm -444 -print | wc -l | tr -d ' ')" "0" "files in the staged tree that not everybody may read"

if [ "$BAD" != 0 ]; then
  echo "== the smoke test ended with $BAD failed checks, all above (SMOKE FAIL): $(date)"
  echo "The scratch files are kept in $T; nothing was packaged."
  exit 1
fi

# The files of the test go, by name.
for d in "$W/mirrored-local-tree" "$F/mirrored-back-tree" "$F/mirror-source"; do
  rm -f "${d:?}/top-level.txt" "${d:?}/sub-directory/deeper-file.bin" "${d:?}/sub-directory/empty-file.txt"
  gone "$d/sub-directory"
  gone "$d"
done
for f in first-transfer-file.bin again-cut-once.bin cut-half-way.bin slow-sending-file.bin \
    queue-first.txt queue-second.txt glob-alpha.txt glob-beta.txt; do
  rm -f "${W:?}/$f" "${F:?}/$f"
done
rm -f "${F:?}/put-target-file.bin" "${F:?}/put-over-sftp.bin"
for f in over-sftp-file.bin served-over-http.bin http-resumed.bin moved.bin over-tls-file.bin \
    over-tls-refused.bin; do
  rm -f "${W:?}/$f"
done
for f in rc transfer_log rl_history cwd_history; do
  rm -f "${LH:?}/$f"
done
rm -f "${H:?}/.rnd" "${H:?}/sh_history" "${H:?}/.sh_history"
gone "$F"
gone "$W"
gone "$LH"
gone "$H"
for f in $TAGS; do
  rm -f "${T:?}/$f.out" "${T:?}/$f.err"
done
for f in env.out env.want env.sorted env.wanted makefiles.pl probe probe-res probe-dn probe.txt \
    probe-scratch-file libs.txt wants.txt objects.list object-formats.txt one-object.txt \
    syms.txt ps.before ps.after ps.new tmp.before tmp.after ftpd.log ftpd.port ftpd.out ftpd.err \
    httpd.log httpd.port httpd.out httpd.err listen.txt allow lftp.pid term.out term.err \
    fakessh.sh ssh.args ssh.word lftpget-staged.sh go.sh screen.txt tmux.sock egd.txt \
    tls-answer.http req.err cert.txt s_server.out s_server.err; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
gone "$T"
if [ "$BAD" != 0 ]; then
  echo "== the smoke test left files it does not know, above: $(date)"
  exit 1
fi
echo "== smoke test passed: $(date)"

# ---------------------------------------------------------------------
# The gates of every depot, and the depot. swpackage and swlist get the HOME
# and the TMPDIR the recipe was started with.
HOME=$HOME0
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
# No path of the build tree in a staged file.
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "FAIL: depot-deps.sh: exit status $rc; the programs above load a library from outside /usr/lib"
  exit 1
fi
# depot-printf.sh ends with 1 for the formats of OpenSSL, libstdc++ and
# parse-datetime.o, which none of them gives to the libc. It is run for the
# log; the gate is the check of every object of lftp, above. 2 is "nothing
# to look at".
rc=0
sh $TOOLS/depot-printf.sh "$P" || rc=$?
echo "depot-printf.sh: exit $rc (a report)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "FAIL: depot-printf.sh did not look at the depot"
  exit 1
fi

cp $R/lftp.psf "$PSF"
for cs in lftp.configure lftp.unconfigure; do
  cp $R/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lftp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$SRC/swlist-files.out" 2>&1 || {
  tail -n 20 "$SRC/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in bin/lftp bin/lftpget etc/lftp.conf.default share/man/man1/lftp.1 \
    share/man/man1/lftpget.1 share/man/man5/lftp.conf.5 share/doc/lftp/README.hpux \
    share/doc/lftp/COPYING share/doc/lftp/hpux.patch; do
  # The first field of a line is the name; swlist puts a tab behind it.
  if ! awk -v n="$PREFIX/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$SRC/swlist-files.out"; then
    grep "$PREFIX/" "$SRC/swlist-files.out" | head -n 40 || true
    echo "FAIL: the depot does not list $PREFIX/$f"
    exit 1
  fi
done
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/lftp-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lftp-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lftp-build.status
trap - EXIT
