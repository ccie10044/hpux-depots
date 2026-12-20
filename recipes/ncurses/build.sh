#!/bin/sh
# Build ncurses 6.5 for zsh/mtr. Run as root on ama-hpux00.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/ncurses-build.status' EXIT
VER=6.5
SRC=/build/src/ncurses-${VER}
STAGE=/build/pkg/ncurses-${VER}
DEPOT=/build/depots/ncurses-${VER}
PSF=/build/src/ncurses.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/ncurses-${VER}.tar.gz
cd "$SRC"

CC="$CC" CFLAGS="-O2" \
  ./configure --prefix=/opt/ncurses \
    --with-shared \
    --without-debug \
    --enable-widec \
    --enable-overwrite \
    --without-ada \
    --without-cxx-binding
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -f "$STAGE/opt/ncurses/lib/libncursesw.sl" -o \
     -f "$STAGE/opt/ncurses/lib/libncursesw.sl.6" -o \
     -f "$STAGE/opt/ncurses/lib/libncursesw.so.6"
# HP-UX shared suffix is .sl
ls "$STAGE/opt/ncurses/lib"/libncursesw*

cp /sd/xfer/recipes/ncurses.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in ncurses.configure ncurses.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ncurses-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ncurses-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ncurses-build.status
trap - EXIT
