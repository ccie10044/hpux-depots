#!/bin/sh
# Build ntp 4.2.8p18. Stock HP-UX is xntpd 3.5f (PHNE_39871, 2009).
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/ntp-build.status' EXIT
VER=4.2.8p18
SRC=/build/src/ntp-${VER}
STAGE=/build/pkg/ntp-${VER}
DEPOT=/build/depots/ntp-${VER}
PSF=/build/src/ntp.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
SSL=/opt/openssl
SSLLIB=${SSL}/lib/pa1.1

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
# gzip lives in /usr/contrib/bin; set PATH before gtar -z extract.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/ntp-${VER}.tar.gz
cd "$SRC"

if [ ! -e "${SSL}/lib/libcrypto.sl" ]; then
  ln -s pa1.1/libcrypto.sl "${SSL}/lib/libcrypto.sl"
  ln -s pa1.1/libssl.sl "${SSL}/lib/libssl.sl"
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
SHLIB_PATH="${SSLLIB}${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
RANDFILE=/var/tmp/.rnd
export RANDFILE
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
CC="$CC" CFLAGS="$OPT" \
  CPPFLAGS="-I${SSL}/include" \
  LDFLAGS="-L${SSLLIB} -Wl,+b,${SSLLIB}" \
  ./configure --prefix=/opt/ntp \
    --with-openssl="$SSL" \
    --disable-local-libopts \
    --without-sntp \
    --disable-problem-tests
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
# The top configure runs sntp's, which runs libevent's. libopts is compiled
# under sntp and is linked into ntpd and ntpq.
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' sntp/config.status > /dev/null
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' sntp/libevent/config.status > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/ntp/bin/ntpd"
SHLIB_PATH="${SSLLIB}" "$STAGE/opt/ntp/bin/ntpd" --version

cp /sd/xfer/recipes/ntp.psf "$PSF"
for cs in ntp.configure ntp.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ntp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ntp-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ntp-build.status
trap - EXIT
