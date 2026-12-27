#!/usr/bin/sh
# Dtach 0.9, a program that goes on when the terminal is gone,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1008 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/dtach/dtach/0.9/dtach-0.9.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its own openpty() does not set up a terminal on this system; the one of
# tools/hpuxlibc.c does.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/dtach-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.9
TARSUM=32e9fd6923c553c443fab4ec9c1f95d83fa47b771e6e1dafb018c567291492f3
TARBALL=/sd/xfer/src/dtach-0.9.tar.gz
SRC=/build/src/dtach-0.9
STAGE=/build/pkg/dtach-${VER}
DEPOT=/build/depots/dtach-${VER}
PSF=/build/src/dtach.psf
PREFIX=/opt/dtach
P="$STAGE$PREFIX"
X="$P/bin/dtach"
DOC="$P/share/doc/dtach"
T=/build/tmp/dtach-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/dtach-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/dtach.psf $R/dtach.configure $R/dtach.unconfigure $TOOLS/hpuxlibc.sh "$TM" $TOOLS/session-tty.sh; do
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

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX"  CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 CFLAGS="-O2 -Wall -I. $CPP" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp dtach "$P/bin/dtach"
chmod 755 "$P/bin/dtach"
cp dtach.1 "$P/share/man/man1/dtach.1"
chmod 644 "$P/share/man/man1/dtach.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
sh $TOOLS/session-tty.sh "$TM" "$T" "$X -c $T/s -z /usr/bin/sh" "$X -a $T/s -z"
"$X" -n "$T/s" /usr/bin/sh -c 'echo there > "$0"; sleep 2' "$T/n"
sleep 1
eq "$(cat "$T/n")" "there" "started without a terminal (-n)"
sleep 3
[ ! -S "$T/s" ] || { echo "SMOKE FAIL: the socket stays"; exit 1; }
rm -f "${T:?}/n"
cat > "$DOC/README.hpux" << 'EOF'
dtach 0.9, a program that goes on when the terminal is gone, for HP-UX 11.11, built with GCC 9.5.0
by recipes/dtach/build.sh of the hpux-depots repository.

  dtach -A /tmp/work.s sh       starts it, or goes back to it
  Ctrl-\                        leaves it running
  dtach -n /tmp/job.s command   starts it without a terminal
  dtach -a /tmp/work.s          back to it

One program per socket, no windows and no scrolling back: that is tmux.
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
sh $TOOLS/depot-printf.sh "$P"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/dtach.psf" "$PSF"
for cs in dtach.configure dtach.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/dtach-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/dtach-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/dtach-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/dtach-build.status
trap - EXIT
