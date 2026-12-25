#!/bin/sh
# Build curl 8.24.0 against /opt/openssl and /opt/zlib.
# The curl program has libcurl, OpenSSL and zlib linked into it, so it runs
# with neither of those depots installed. libcurl.sl still uses the shared ones.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
# Needs prngd socket /var/run/egd-pool for OpenSSL RAND during configure/tests.
set -e
# SP is the TLS server of the check below, while it runs, and key.txt the
# key that was made for it.
SP=
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command, and a failed build then left no status at all.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/curl-build.status; rm -f /build/tmp/curl-check.$$/key.txt; [ -z "$SP" ] || kill $SP 2> /dev/null || true' EXIT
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
# The archives that are linked into the curl program. The trees that the
# openssl and zlib recipes staged are compiled with -fno-tree-sra (below); what
# was installed before 2026-12-24 is not. The staged one is taken when there
# is one. Its headers are the same files as the installed ones.
SSLA=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
[ -f "$SSLA/libssl.a" ] || SSLA=$SSLLIB
ZA=/build/pkg/zlib-1.4/opt/zlib/lib
[ -f "$ZA/libz.a" ] || ZA=$ZLIB/lib
T=/build/tmp/curl-check.$$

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
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
# The compiler and its flags are arguments, not environment, so that
# "curl-config --configure" names them: recipes/git reads the flag there
# before it copies libcurl.a into its programs.
./configure CC="$CC" CFLAGS="$OPT" \
  CPPFLAGS="-I${SSL}/include -I${ZLIB}/include" \
  LDFLAGS="-L${SSLLIB} -L${ZLIB}/lib -Wl,+b,${SSLLIB}:${ZLIB}/lib" \
  --prefix=/opt/curl \
    --with-openssl="$SSL" \
    --with-zlib="$ZLIB" \
    --without-libpsl \
    --without-nghttp2 \
    --without-libssh2 \
    --disable-ldap \
    --disable-ldaps \
    --disable-threaded-resolver
grep '^CFLAGS = .*-fno-tree-sra' lib/Makefile > /dev/null
grep '^CFLAGS = .*-fno-tree-sra' src/Makefile > /dev/null
"$MAKE" -j1
# Link the program again with its libraries inside it. HP ld takes a shared
# library before an archive in the same directory, so -lssl, -lcrypto and -lz
# are pointed first at a directory that holds only the archives.
mkdir -p "$STATIC"
echo "archives from $SSLA and $ZA"
for a in "$SSLA/libssl.a" "$SSLA/libcrypto.a" "$ZA/libz.a"; do
  rm -f "$STATIC/$(basename "$a")"
  ln -s "$a" "$STATIC/$(basename "$a")"
done
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd src && rm -f curl .libs/curl &&
  "$MAKE" -j1 curl LDFLAGS="-static-libtool-libs -L$STATIC") || exit 1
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
"$STAGE/opt/curl/bin/curl-config" --configure | grep -e '-fno-tree-sra' > /dev/null

# TLS, with the certificate checked: a page of 430 KB is fetched three times
# from a server on the loopback address and compared byte for byte, under
# AES-256-GCM, ChaCha20-Poly1305 and AES-256-CBC with SHA-384. The server is
# the installed openssl program, which finds its libraries only through
# SHLIB_PATH; the client side is the OpenSSL inside curl. Each start of
# openssl or curl takes about 500 bits from prngd, seven starts in all.
X="$STAGE/opt/curl/bin/curl"
OSSL=${SSL}/bin/openssl
PORT=`expr 20000 + $$ % 20000`
mkdir -p "$T"
# Not from the source tree: the server gives out any file under its directory.
cd "$T"
awk 'BEGIN { for (i = 0; i < 6000; i++) print "line " i " of a page that is fetched over TLS and compared byte for byte" }' > "$T/page.txt"
SHLIB_PATH=$SSLLIB "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 -days 2 \
  -keyout "$T/key.txt" -out "$T/cert.txt" 2> "$T/req.err" || { cat "$T/req.err"; exit 1; }
# HP's sh does not pass an assignment written in front of exec to the program.
( SHLIB_PATH=$SSLLIB && export SHLIB_PATH &&
  exec "$OSSL" s_server -accept 127.0.0.1:$PORT -cert cert.txt -key key.txt -WWW -quiet > s_server.out 2>&1 ) &
SP=$!
i=0
while ! netstat -an | grep "\.$PORT .*LISTEN" > /dev/null; do
  i=`expr $i + 1`
  if [ $i -gt 30 ]; then
    cat "$T/s_server.out"
    echo "SMOKE FAIL: the TLS server did not start listening on port $PORT"
    exit 1
  fi
  sleep 1
done
for o in "--tlsv1.3" "--tlsv1.3 --tls13-ciphers TLS_CHACHA20_POLY1305_SHA256" \
    "--tls-max 1.2 --ciphers ECDHE-ECDSA-AES256-SHA384"; do
  rm -f "$T/got.txt"
  rc=0
  SHLIB_PATH= "$X" -sS --noproxy '*' --max-time 120 --cacert "$T/cert.txt" $o \
    -o "$T/got.txt" https://127.0.0.1:$PORT/page.txt 2> "$T/err.txt" || rc=$?
  if [ $rc != 0 ] || ! cmp -s "$T/got.txt" "$T/page.txt"; then
    cat "$T/err.txt"
    echo "SMOKE FAIL: curl $o: exit $rc, or the page differs"
    exit 1
  fi
  echo "curl $o: the page came over TLS and is the same"
done
# The wrong caller: this curl has no CA bundle, so without --cacert it cannot
# check the server's certificate and has to refuse.
rm -f "$T/got.txt"
rc=0
SHLIB_PATH= "$X" -sS --noproxy '*' --max-time 120 -o "$T/got.txt" \
  https://127.0.0.1:$PORT/page.txt 2> "$T/err.txt" || rc=$?
if [ $rc != 60 ] || [ -f "$T/got.txt" ]; then
  cat "$T/err.txt"
  echo "SMOKE FAIL: curl without --cacert: exit $rc, want 60 and no page"
  exit 1
fi
echo "curl without --cacert: refused, exit 60"
kill $SP
SP=
wait
cd "$SRC"
rm -f "$T/page.txt" "$T/got.txt" "$T/err.txt" "$T/key.txt" "$T/cert.txt" "$T/req.err" "$T/s_server.out"
rmdir "$T"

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
