#!/bin/sh
# Build less 710. HP-UX 11.11 has more and pg, and no less.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/less-build.status' EXIT
VER=710
SRC=/build/src/less-${VER}
STAGE=/build/pkg/less-${VER}
DEPOT=/build/depots/less-${VER}
PSF=/build/src/less.psf
P="$STAGE/opt/less"
T=/build/tmp/less-check.$$
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/less-${VER}.tar.gz
cd "$SRC"

CC="$CC" CFLAGS="-O2" ./configure --prefix=/opt/less
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree. Off a terminal, less copies its input through.
X="$P/bin/less"
"$X" --version | head -1
test "$(printf 'alpha\nbeta\n' | "$X")" = "alpha
beta"

cp /sd/xfer/recipes/less.psf "$PSF"
for cs in less.configure less.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/less-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/less-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/less-build.status
trap - EXIT
