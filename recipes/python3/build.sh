#!/bin/sh
# Build Python 3.8.20. gcc 4.6.1 on 11.11 cannot take current 3.12+/3.13
# that ansible-core 2.22 wants; 3.8 is the practical ceiling for this
# toolchain. OpenSSL optional via /opt/openssl. Run as root on ama-hpux00.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/python3-build.status' EXIT
VER=3.8.20
SRC=/build/src/Python-${VER}
STAGE=/build/pkg/python-${VER}
DEPOT=/build/depots/python-${VER}
PSF=/build/src/python3.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
SSL=/opt/openssl
ZLIB=/opt/zlib
XZ=/opt/xz
SSLLIB=${SSL}/lib/pa1.1

MEM_MB=$(/usr/sbin/swapinfo -tam 2>/dev/null | awk '/^memory/ {print $2; exit}')
# Python compile is heavy but historically fits in 1.5 GB with -j1; still warn.
if [ -n "$MEM_MB" ] && [ "$MEM_MB" -le 1125 ]; then
  echo "NOTE: memory ${MEM_MB} MB — building python -j1; expect swap use" >&2
fi

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/Python-${VER}.tgz
cd "$SRC"

if [ ! -e "${SSL}/lib/libcrypto.sl" ]; then
  ln -s pa1.1/libcrypto.sl "${SSL}/lib/libcrypto.sl"
  ln -s pa1.1/libssl.sl "${SSL}/lib/libssl.sl"
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
SHLIB_PATH="${SSLLIB}:${ZLIB}/lib:${XZ}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-I${SSL}/include -I${ZLIB}/include -I${XZ}/include" \
  LDFLAGS="-L${SSLLIB} -L${ZLIB}/lib -L${XZ}/lib -Wl,+b,${SSLLIB}:${ZLIB}/lib:${XZ}/lib" \
  ./configure --prefix=/opt/python3 \
    --enable-shared \
    --with-openssl="$SSL" \
    --with-system-ffi=no \
    --without-ensurepip
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/python3/bin/python3"
SHLIB_PATH="${STAGE}/opt/python3/lib:${SSLLIB}" \
  "$STAGE/opt/python3/bin/python3" -V

cp /sd/xfer/recipes/python3.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in python3.configure python3.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/python-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/python-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/python3-build.status
trap - EXIT
