#!/bin/sh
# Build gzip 1.15. The gzip in /usr/contrib/bin is 1.3.5 from 2002.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gzip-build.status' EXIT
VER=1.15
SRC=/build/src/gzip-${VER}
STAGE=/build/pkg/gzip-${VER}
DEPOT=/build/depots/gzip-${VER}
PSF=/build/src/gzip.psf
P="$STAGE/opt/gzip"
T=/build/tmp/gzip-check.$$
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/gzip-${VER}.tar.gz
cd "$SRC"

CC="$CC" CFLAGS="-O2" ./configure --prefix=/opt/gzip
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree, in both directions against the stock 1.3.5.
X="$P/bin/gzip"
OLD=/usr/contrib/bin/gzip
"$X" --version | head -1
mkdir -p "$T"
"$X" -9c /usr/bin/vi > "$T/new.gz"
"$X" -dc "$T/new.gz" | cmp - /usr/bin/vi
"$OLD" -dc "$T/new.gz" | cmp - /usr/bin/vi
"$OLD" -c /usr/bin/vi | "$X" -dc | cmp - /usr/bin/vi
# gunzip and zcat are scripts that run the gzip found on PATH.
PATH="$P/bin:$PATH" "$P/bin/gunzip" -c "$T/new.gz" | cmp - /usr/bin/vi
PATH="$P/bin:$PATH" "$P/bin/zcat" "$T/new.gz" | cmp - /usr/bin/vi
rm -f "$T/new.gz"
rmdir "$T"

cp /sd/xfer/recipes/gzip.psf "$PSF"
for cs in gzip.configure gzip.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gzip-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gzip-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gzip-build.status
trap - EXIT
