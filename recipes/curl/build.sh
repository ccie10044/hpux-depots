#!/bin/sh
# Build curl 8.24.0 against /opt/openssl and /opt/zlib.
# The curl program has libcurl, OpenSSL and zlib linked into it, so it runs
# with neither of those depots installed. libcurl.sl still uses the shared ones.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
# Needs prngd socket /var/run/egd-pool for OpenSSL RAND during configure/tests.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/curl-build.status' EXIT
VER=8.24.0
SRC=/build/src/curl-${VER}
STAGE=/build/pkg/curl-${VER}
DEPOT=/build/depots/curl-${VER}
PSF=/build/src/curl.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
SSL=/opt/openssl
ZLIB=/opt/zlib
SSLLIB=${SSL}/lib/pa1.1
STATIC=/build/stage/curl-static-libs

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/stage /build/depots /build/log /build/tmp
# A rerun keeps the previous trees instead of deleting them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/curl-${VER}.tar.gz
cd "$SRC"

if [ ! -e "${SSL}/lib/libcrypto.sl" ]; then
  ln -s pa1.1/libcrypto.sl "${SSL}/lib/libcrypto.sl"
  ln -s pa1.1/libssl.sl "${SSL}/lib/libssl.sl"
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
SHLIB_PATH="${SSLLIB}:${ZLIB}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
# RANDFILE / EGD so OpenSSL configure probes do not die without /dev/urandom.
RANDFILE=/var/tmp/.rnd
export RANDFILE
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-I${SSL}/include -I${ZLIB}/include" \
  LDFLAGS="-L${SSLLIB} -L${ZLIB}/lib -Wl,+b,${SSLLIB}:${ZLIB}/lib" \
  ./configure --prefix=/opt/curl \
    --with-openssl="$SSL" \
    --with-zlib="$ZLIB" \
    --without-libpsl \
    --without-nghttp2 \
    --without-libssh2 \
    --disable-ldap \
    --disable-ldaps \
    --disable-threaded-resolver
"$MAKE" -j1
# Link the program again with its libraries inside it. HP ld takes a shared
# library before an archive in the same directory, so -lssl, -lcrypto and -lz
# are pointed first at a directory that holds only the archives.
mkdir -p "$STATIC"
for a in "$SSLLIB/libssl.a" "$SSLLIB/libcrypto.a" "$ZLIB/lib/libz.a"; do
  [ -h "$STATIC/$(basename "$a")" ] || ln -s "$a" "$STATIC/$(basename "$a")"
done
(cd src && rm -f curl .libs/curl &&
  "$MAKE" -j1 curl LDFLAGS="-static-libtool-libs -L$STATIC")
"$MAKE" install DESTDIR="$STAGE"
# libtool on HP-UX often leaves the wrapper script in DESTDIR; install the real binary.
if head -1 "$STAGE/opt/curl/bin/curl" 2>/dev/null | grep 'temporary wrapper' >/dev/null 2>&1 || \
   head -2 "$STAGE/opt/curl/bin/curl" 2>/dev/null | grep 'libtool' >/dev/null 2>&1; then
  cp -p src/.libs/curl "$STAGE/opt/curl/bin/curl"
  chmod 755 "$STAGE/opt/curl/bin/curl"
fi
test -x "$STAGE/opt/curl/bin/curl"
file "$STAGE/opt/curl/bin/curl" | grep 'PA-RISC' >/dev/null
# The program may load nothing outside /usr/lib, and has to run with no
# SHLIB_PATH.
/usr/ccs/bin/odump -sllibloadlist "$STAGE/opt/curl/bin/curl" > /build/tmp/curl-loadlist.txt
cat /build/tmp/curl-loadlist.txt
# Entry 0 is the program itself.
if awk '$1 ~ /^[0-9]+$/ && $1 > 0 && $NF !~ /^\/usr\/lib\// { bad = 1 } END { exit !bad }' /build/tmp/curl-loadlist.txt; then
  echo "curl still loads a library outside /usr/lib" >&2
  exit 1
fi
SHLIB_PATH= "$STAGE/opt/curl/bin/curl" --version | grep "OpenSSL/"

cp /sd/xfer/recipes/curl.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in curl.configure curl.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/curl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/curl-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/curl-build.status
trap - EXIT
