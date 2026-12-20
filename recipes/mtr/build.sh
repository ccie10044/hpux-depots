#!/bin/sh
# Build mtr 0.95 against /opt/ncurses. Run as root on ama-hpux00.
# Use the bitwizard release tarball (ships configure). GitHub tags need
# autoconf, which this host does not have yet.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/mtr-build.status' EXIT
VER=0.95
SRC=/build/src/mtr-${VER}
STAGE=/build/pkg/mtr-${VER}
DEPOT=/build/depots/mtr-${VER}
PSF=/build/src/mtr.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
NC=/opt/ncurses
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/mtr-${VER}.tar.gz
cd "$SRC"
test -f ./configure

SHLIB_PATH="${NC}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-I${NC}/include" \
  LDFLAGS="-L${NC}/lib -Wl,+b,${NC}/lib" \
  ./configure --prefix=/opt/mtr \
    --without-gtk \
    --with-ncurses
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/mtr/sbin/mtr" -o -x "$STAGE/opt/mtr/bin/mtr"
MTRBIN="$STAGE/opt/mtr/sbin/mtr"
[ -x "$MTRBIN" ] || MTRBIN="$STAGE/opt/mtr/bin/mtr"
"$MTRBIN" --version

cp /sd/xfer/recipes/mtr.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in mtr.configure mtr.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/mtr-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/mtr-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/mtr-build.status
trap - EXIT
