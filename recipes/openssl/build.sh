#!/bin/sh
# Build OpenSSL 3.5.10 (LTS) with the 32-bit Porting Centre gcc and package
# an SD depot. Run as root on ama-hpux00. Does not install into /opt; the
# depot does that. Needs /opt/perl/bin/perl and /opt/gmake/bin/make.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/openssl-build.status' EXIT
VER=3.5.10
SRC=/build/src/openssl-${VER}
STAGE=/build/pkg/openssl-${VER}
DEPOT=/build/depots/openssl-${VER}
PSF=/build/src/openssl.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/openssl-${VER}.tar.gz
cd "$SRC"
# hpux-parisc1_1-gcc is the 32-bit PA-RISC target; 2.0 asm paths are
# selected at run time. PATH puts our gcc and perl ahead of /usr/bin.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# 11.11 has no /dev/random. Seed from EGD/prngd at /var/run/egd-pool.
CC="$CC" "$PERL" ./Configure hpux-parisc1_1-gcc \
  --prefix=/opt/openssl \
  --openssldir=/opt/openssl/ssl \
  --with-rand-seed=egd,os \
  shared
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/openssl/bin/openssl"
"$STAGE/opt/openssl/bin/openssl" version
SHLIB_PATH="$STAGE/opt/openssl/lib/pa1.1" \
  "$STAGE/opt/openssl/bin/openssl" version

cp /sd/xfer/recipes/openssl.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in openssl.configure openssl.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/openssl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/openssl-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/openssl-build.status
trap - EXIT
