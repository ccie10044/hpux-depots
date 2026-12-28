#!/usr/bin/sh
# Minicom 2.11.1, a terminal program for serial lines with menus,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1011 of docs/NEXT-100.md.
#
# Source: https://deb.debian.org/debian/pool/main/m/minicom/minicom_2.11.1.orig.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# Its lock files go where those of cu and uucp are, /var/spool/locks. The test
# talks to a pseudo-terminal; no serial port is opened. ncurses is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/minicom-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.11.1
TARSUM=87cf0da91af0531357cd61b8e1906b907edd2c9ef82f9ae74c277e1893d0f98c
TARBALL=/sd/xfer/src/minicom_2.11.1.orig.tar.bz2
SRC=/build/src/minicom-2.11.1
STAGE=/build/pkg/minicom-${VER}
DEPOT=/build/depots/minicom-${VER}
PSF=/build/src/minicom.psf
PREFIX=/opt/minicom
P="$STAGE$PREFIX"
X="$P/bin/minicom"
DOC="$P/share/doc/minicom"
T=/build/tmp/minicom-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/minicom-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/minicom.psf $R/minicom.configure $R/minicom.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" "$TM" $R/minicom-tty.sh $R/minicom-peer.c; do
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
# In two steps: a pipeline would hide a failure of the first (README).
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$NC/include -I$NC/include/ncursesw -D_FILE_OFFSET_BITS=64 -include sys/modem.h"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
ln -s libncursesw.a nc/libcurses.a
# Hardware flow control is not in c_cflag here but in termiox(7).
{ sed 's/^void m_sethwf(int fd, int on)$/static void m_sethwf_cflag(int fd, int on)/' src/sysdep1.c
  cat << 'EOF'

#include <sys/termiox.h>
void m_sethwf(int fd, int on)
{
  struct termiox x;

  if (portfd_is_socket)
    return;
  m_sethwf_cflag(fd, on);
  if (ioctl(fd, TCGETX, &x) < 0)
    return;                     /* a pseudo-terminal has none */
  x.x_hflag &= ~(RTSXOFF | CTSXON);
  if (on)
    x.x_hflag |= RTSXOFF | CTSXON;
  ioctl(fd, TCSETX, &x);
}
EOF
} > new.c
eq "$(grep -c '^static void m_sethwf_cflag' new.c)" "1" "m_sethwf in sysdep1.c"
cat new.c > src/sysdep1.c
# There is no flock(). minicom asks for it when it cannot make its lock file:
# a lock file that is there is the lock of another program (cu, uucp).
"$PERL" -pe 'print <<"EOF" if /^void lockfile_remove\(void\)/;
#define LOCK_EX 2
#define LOCK_NB 4
#define LOCK_UN 8
static int hpux_flock(int fd, int op)
{
  (void)fd;
  if (op == LOCK_UN || access(lockfile, F_OK) != 0)
    return 0;
  errno = EWOULDBLOCK;
  return -1;
}
#define flock hpux_flock

EOF
' src/updown.c > new.c
eq "$(grep -c '^#define flock hpux_flock' new.c)" "1" "the lock in updown.c"
cat new.c > src/updown.c
echo "== configure: $(date)"
PKG_CONFIG=/opt/pkgconf/bin/pkg-config /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --disable-nls --disable-lockdev --enable-lock-dir=/var/spool/locks --enable-cfg-dir="$PREFIX/etc" --enable-dfl-port=/dev/tty0p0 --enable-dfl-baud=9600 CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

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

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/minicom "$P/bin/minicom"
chmod 755 "$P/bin/minicom"
cp src/runscript "$P/bin/runscript"
chmod 755 "$P/bin/runscript"
cp src/ascii-xfr "$P/bin/ascii-xfr"
chmod 755 "$P/bin/ascii-xfr"
cp man/minicom.1 "$P/share/man/man1/minicom.1"
chmod 644 "$P/share/man/man1/minicom.1"
cp man/runscript.1 "$P/share/man/man1/runscript.1"
chmod 644 "$P/share/man/man1/runscript.1"
cp man/ascii-xfr.1 "$P/share/man/man1/ascii-xfr.1"
chmod 644 "$P/share/man/man1/ascii-xfr.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$CC" -O2 $CPP -o "$SRC/peer" $R/minicom-peer.c -L"$L" -lhpuxlibc
sh $R/minicom-tty.sh "$X" "$TM" "$SRC/peer" "$T"
# The clock of a script is alarm(); with the usleep() of HP-UX in "send" it stops.
printf 'send hello\nsleep 2\nexit 0\n' > "$T/s"
rc=0
"$PERL" -e '$p = fork; exec @ARGV unless $p; $SIG{ALRM} = sub { kill 9, $p }; alarm 30; waitpid $p, 0; exit($? & 127 ? 99 : $? >> 8)' "$P/bin/runscript" "$T/s" < /dev/null > "$T/o" 2> "$T/e" || rc=$?
eq "$rc $(tr '\r' '|' < "$T/o")" "0 hello|" "runscript: send, sleep 2, exit"
rm -f "${T:?}/s"
rm -f "${T:?}/o"
rm -f "${T:?}/e"
cat > "$DOC/README.hpux" << 'EOF'
minicom 2.11.1, a terminal program for serial lines with menus, for HP-UX 11.11, built with GCC 9.5.0
by recipes/minicom/build.sh of the hpux-depots repository.

  minicom -D /dev/tty0p0 -b 9600
  C-a z shows the keys, C-a q ends it, minicom -s sets what it starts with.

The settings for all users are in /opt/minicom/etc/minirc.dfl once minicom -s
has written it as root. ZMODEM needs lrzsz: /opt/lrzsz/bin/lsz and lrz.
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/minicom.psf" "$PSF"
for cs in minicom.configure minicom.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/minicom-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/minicom-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/minicom-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/minicom-build.status
trap - EXIT
