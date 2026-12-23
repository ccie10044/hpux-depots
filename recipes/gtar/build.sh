#!/bin/sh
# Build GNU tar 1.35. The recipes unpack with a loose GNU tar 1.32 binary in /build/tools, and HP tar stops at 100-character paths.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gtar-build.status' EXIT
VER=1.35
SRC=/build/src/tar-${VER}
STAGE=/build/pkg/gtar-${VER}
DEPOT=/build/depots/gtar-${VER}
PSF=/build/src/gtar.psf
P="$STAGE/opt/gtar"
T=/build/tmp/gtar-check.$$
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/tar-${VER}.tar.gz
cd "$SRC"

# configure refuses to run as root without FORCE_UNSAFE_CONFIGURE.
# time_t is 32 bits on 11.11 and there is no wider one to switch to.
FORCE_UNSAFE_CONFIGURE=1 CC="$CC" CFLAGS="-O2" ./configure --prefix=/opt/gtar \
  --disable-nls --disable-year2038
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree: a path longer than the 100 characters HP
# tar stops at, a gzip pipe, and an archive written by the 1.32 bootstrap tar.
X="$P/bin/tar"
"$X" --version | head -1
L=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
M=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
mkdir -p "$T/in/$L/$M" "$T/out"
cp /usr/bin/vi "$T/in/$L/$M/vi"
(cd "$T" && "$X" -cf t.tar in)
"$X" -tf "$T/t.tar" | grep "$M/vi" > /dev/null
(cd "$T/out" && "$X" -xf ../t.tar)
cmp "$T/out/in/$L/$M/vi" /usr/bin/vi
(cd "$T" && "$X" -czf t.tgz in && "$GTAR" -tzf t.tgz > /dev/null)
(cd "$T" && "$GTAR" -cf old.tar in && "$X" -tf old.tar > /dev/null)
rm -f "$T/t.tar" "$T/t.tgz" "$T/old.tar" "$T/in/$L/$M/vi" "$T/out/in/$L/$M/vi"
rmdir "$T/in/$L/$M" "$T/in/$L" "$T/in" "$T/out/in/$L/$M" "$T/out/in/$L" "$T/out/in" "$T/out" "$T"

cp /sd/xfer/recipes/gtar.psf "$PSF"
for cs in gtar.configure gtar.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gtar-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gtar-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gtar-build.status
trap - EXIT
