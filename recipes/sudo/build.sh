#!/bin/sh
# Build sudo 1.9.17p2. Run as root on ama-hpux00.
# Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/sudo-build.status' EXIT
VER=1.9.17p2
SRC=/build/src/sudo-${VER}
STAGE=/build/pkg/sudo-${VER}
DEPOT=/build/depots/sudo-${VER}
PSF=/build/src/sudo.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/sudo-${VER}.tar.gz
cd "$SRC"

PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
CC="$CC" CFLAGS="-O2" \
  ./configure --prefix=/opt/sudo \
    --sysconfdir=/opt/sudo/etc \
    --with-rundir=/var/run/sudo \
    --with-vardir=/var/adm/sudo \
    --without-pam \
    --without-ldap \
    --disable-shared-libutil
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/sudo/bin/sudo"
"$STAGE/opt/sudo/bin/sudo" -V

cp /sd/xfer/recipes/sudo.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in sudo.configure sudo.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/sudo-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/sudo-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/sudo-build.status
trap - EXIT
