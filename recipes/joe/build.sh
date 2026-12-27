#!/usr/bin/sh
# JOE 4.8, "Joe's Own Editor", for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: a
# console editor with the keys of WordStar, and as jmacs, jstar and jpico with
# those of Emacs, WordStar proper and Pico. Runs as root on ama-hpux00.
#
# Source: https://downloads.sourceforge.net/project/joe-editor/JOE%20sources/joe-4.8/joe-4.8.tar.gz
# The sha256 below is the one FreeBSD's distinfo of editors/joe has.
#
# hpux.patch: stdin is no variable here (freopen), and HP-UX does pseudo-terminals the way of System V, /dev/ptmx and the
# modules ptem and ldterm, which joe has and did not use here; without them
# the shell in a window has no controlling terminal. A new pseudo-terminal says
# 300 baud, in tmux for one, and joe wrote to it that slowly; 300 is taken for
# "not set" now, and -baud still sets any speed. ncurses is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/joe-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.8
TARSUM=6995b28ee20dcdbbcb5a45a4c110642dc96d67748aea27450c74cdb4dd07cc20
TARBALL=/sd/xfer/src/joe-4.8.tar.gz
SRC=/build/src/joe-4.8
STAGE=/build/pkg/joe-${VER}
DEPOT=/build/depots/joe-${VER}
PSF=/build/src/joe.psf
PREFIX=/opt/joe
P="$STAGE$PREFIX"
X="$P/bin/joe"
DOC="$P/share/doc/joe"
T=/build/tmp/joe-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/joe-hpuxc99
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
  echo "ok: $3"
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted"
  exit 1
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022
ulimit -c 0
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/joe.psf $R/joe.configure $R/joe.unconfigure $TOOLS/hpuxc99.sh "$NC/lib/libncursesw.a" "$TM" $R/joe-tty.sh $R/joe-hpux.patch /opt/gsed/bin/sed; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxc99.sh "$C99" "$CC"
cd "$SRC"
/usr/bin/patch -p0 < $R/joe-hpux.patch
[ ! -f joe/tty.c.rej ]
[ ! -f joe/main.c.rej ]
eq "$(grep -c '__hpux' joe/tty.c)" "4" "the patched places"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --sysconfdir="$PREFIX/etc" --mandir="$PREFIX/share/man" \
  --disable-termcap SED=/opt/gsed/bin/sed CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="-include $C99/hpuxc99.h -I$NC/include" LDFLAGS="-L$C99" \
  LIBS="$NC/lib/libncursesw.a -lhpuxc99" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'TERMINFO|OPENPTY|LOGIN_TTY|POSIX_TERMIOS|SETPGRP|LANGINFO' joe/autoconf.h

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; echo "FAIL: make install"; exit 1; }
mkdir -p "$DOC"
cp COPYING "$DOC/COPYING"
chmod 644 "$DOC/COPYING"
# HP's man has no place for the Russian page.
rm -f "${P:?}/share/man/ru/man1/joe.1"
rmdir "$P/share/man/ru/man1" "$P/share/man/ru"
# Nothing outside the prefix.
eq "$(cd "$STAGE" && ls -d * opt/*  | tr '\n' ' ')" "opt opt/joe " "only $PREFIX"
sh $TOOLS/man-stage.sh "$P"
ls -l "$P/bin" "$P/etc/joe"

echo "== smoke test: $(date)"
for n in joe jmacs jstar jpico rjoe; do
  [ -x "$P/bin/$n" ] || { echo "SMOKE FAIL: no $n"; exit 1; }
done
# The program looks for its files under $PREFIX, where this depot is not yet:
# a link stands in for it while the test runs, when nothing is installed there.
made=0
if [ ! -d "$PREFIX" ] && [ ! -h "$PREFIX" ]; then
  ln -s "$P" "$PREFIX"
  made=1
fi
rc=0
sh $R/joe-tty.sh "$X" "$TM" "$T" /usr/bin/sh || rc=$?
[ "$made" = 0 ] || rm -f "$PREFIX"
[ "$rc" = 0 ] || exit 1
cat > "$DOC/README.hpux" << EOF
JOE $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/joe/build.sh of the
hpux-depots repository.

  joe file       C-k h shows the keys, C-k x saves and leaves, C-c leaves
  jmacs, jstar, jpico: the same editor with the keys of Emacs, WordStar and
  Pico. rjoe edits only the files named when it is started.

The settings are in /opt/joe/etc/joe. Do not edit them there, a later version
of the depot writes over them: copy joerc to ~/.joerc.

ncurses is linked in; the terminal descriptions are read from
/opt/ncurses/share/terminfo, so install the ncurses depot as well. UTF-8 needs a
utf8 locale, for example LC_ALL=en_US.utf8. The spelling keys need ispell or
aspell, which are not in this repository.
EOF
chmod 644 "$DOC/README.hpux"

cd /build/tmp
rmdir "$T" || { ls -la "$T"; echo "SMOKE FAIL: something is left in $T"; exit 1; }
echo "== smoke test passed: $(date)"

# The gates of every depot, and the depot.
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-printf.sh -t "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/joe.psf" "$PSF"
for cs in joe.configure joe.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/joe-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/joe-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/joe-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/joe-build.status
trap - EXIT
