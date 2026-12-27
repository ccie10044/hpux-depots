#!/usr/bin/sh
# picocom 3.1 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: a small terminal
# program for serial lines, such as the console port of a switch. Runs as root
# on ama-hpux00.
#
# Source: https://codeload.github.com/npat-efault/picocom/tar.gz/3.1
# (tag 3.1 of the project). The sha256 below is the one FreeBSD's distinfo of
# comms/picocom has.
#
# HP-UX was not among the systems picocom knows. hpux.h and hpux.c of this
# directory give it RTS/CTS through TCSETX; the modem lines go through the
# TIOCM calls of <sys/termio.h>. A line is locked with a file in
# /var/spool/locks, by the name cu(1) gives it. The build opens no serial port:
# the test runs over a pseudo-terminal (tty.sh, peer.c), which has neither
# RTS/CTS nor modem lines, so those two are compiled and not tried.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/picocom-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.1
TARSUM=e6761ca932ffc6d09bd6b11ff018bdaf70b287ce518b3282d29e0270e88420bb
TARBALL=/sd/xfer/src/picocom-3.1.tar.gz
SRC=/build/src/picocom-3.1
STAGE=/build/pkg/picocom-${VER}
DEPOT=/build/depots/picocom-${VER}
PSF=/build/src/picocom.psf
PREFIX=/opt/picocom
P="$STAGE$PREFIX"
X="$P/bin/picocom"
DOC="$P/share/doc/picocom"
T=/build/tmp/picocom-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/picocom-hpuxc99
GO=/build/src/picocom-getopt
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/picocom.psf $R/picocom.configure $R/picocom.unconfigure $TOOLS/hpuxc99.sh $TOOLS/hpux-getopt.sh "$TM" $R/picocom-hpux.h $R/picocom-hpux.c $R/picocom-peer.c $R/picocom-tty.sh; do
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
[ ! -d "$GO" ] || mv "$GO" "$GO.old.$$"
sh $TOOLS/hpux-getopt.sh "$GO" "$CC"
cd "$SRC"
cp $R/picocom-hpux.h $R/picocom-hpux.c $R/picocom-peer.c .
"$CC" -O2 -Wall -c -o picocom-hpux.o picocom-hpux.c
"$CC" -O2 -Wall -o picocom-peer picocom-peer.c

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" CFLAGS="-O2 -Wall" LDFLAGS="-L$C99 -L$GO" LDLIBS="picocom-hpux.o -lhpuxgetopt -lhpuxc99" \
  CPPFLAGS="-include $C99/hpuxc99.h -include $SRC/picocom-hpux.h -I$GO/include -DVERSION_STR='\"$VER\"' -DUSE_IOCTL -DUUCP_LOCK_DIR='\"/var/spool/locks\"' -DTTY_Q_SZ=0 -DHIGH_BAUD -DNO_CUSTOM_BAUD -DLINENOISE -DHISTFILE='\".picocom_history\"'" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp picocom "$X"
chmod 755 "$X"
cp picocom.1 "$P/share/man/man1/picocom.1"
cp LICENSE.txt "$DOC/LICENSE.txt"
chmod 644 "$P/share/man/man1/picocom.1" "$DOC/LICENSE.txt"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
# --help ends with status 0 and names the version and the options built in.
"$X" --help > "$T/help" 2>&1
eq "$(sed -n 's/^picocom v//p' "$T/help" | head -n 1)" "$VER" "--help"
eq "$(grep -c 'UUCP_LOCK_DIR is: /var/spool/locks' "$T/help")" "1" "the lock directory"
rm -f "${T:?}/help"
sh $R/picocom-tty.sh "$X" "$TM" "$SRC/picocom-peer" "$T"
cat > "$DOC/README.hpux" << EOF
picocom $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/picocom/build.sh of
the hpux-depots repository.

  picocom -b 9600 /dev/tty0p0       C-a C-x ends it, C-a C-h lists the keys

The first built-in serial port is /dev/tty0p0, the second /dev/tty1p0. A port
that has a getty in /etc/inittab, or that is the system console, is in use:
do not open it. While picocom runs, the port is locked with the file
/var/spool/locks/LCK..<port>, the name cu(1) uses. picocom refuses a port that
has one from a live process. Whether cu reads the process number in picocom's
file was not tried. An account other than root needs write permission there
and on the device; without a lock: --nolock.

RTS/CTS flow control (-f h) and the modem lines (--lower-dtr, C-a C-t and
others) go through HP-UX's own calls, TCSETX of termiox(7) and TIOCMBIS. They were
compiled and not tried on a real port: the package was tested over a
pseudo-terminal. Speeds up to 460800; what the port can do is up to it.
C-a C-s and C-a C-r (send and receive a file) start sz and rz, which this
depot does not have.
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

cp "$R/picocom.psf" "$PSF"
for cs in picocom.configure picocom.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/picocom-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/picocom-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/picocom-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/picocom-build.status
trap - EXIT
