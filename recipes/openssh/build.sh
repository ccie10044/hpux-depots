#!/bin/sh
# Build OpenSSH 10.7p2 against /opt/openssl and /opt/zlib.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/openssh-build.status' EXIT
VER=10.7p2
# The 10.7p2 tarball unpacks as openssh-10.7p1; ssh -V prints OpenSSH_10.7p2.
SRC=/build/src/openssh-10.7p1
STAGE=/build/pkg/openssh-${VER}
DEPOT=/build/depots/openssh-${VER}
PSF=/build/src/openssh.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
SSL=/opt/openssl
ZLIB=/opt/zlib
SSLLIB=${SSL}/lib/pa1.1

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/openssh-${VER}.tar.gz
cd "$SRC"

# OpenSSL 3.5 multilib puts .sl under lib/pa1.1; Configure looks in lib/.
if [ ! -e "${SSL}/lib/libcrypto.sl" ]; then
  ln -s pa1.1/libcrypto.sl "${SSL}/lib/libcrypto.sl"
  ln -s pa1.1/libssl.sl "${SSL}/lib/libssl.sl"
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
SHLIB_PATH="${SSLLIB}:${ZLIB}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
CC="$CC" CFLAGS="$OPT" \
  CPPFLAGS="-I${SSL}/include -I${ZLIB}/include" \
  LDFLAGS="-L${SSLLIB} -L${ZLIB}/lib -Wl,+b,${SSLLIB}:${ZLIB}/lib" \
  ./configure --prefix=/opt/openssh \
    --sysconfdir=/opt/openssh/etc \
    --with-privsep-path=/opt/openssh/var/empty \
    --with-ssl-dir="$SSL" \
    --with-zlib="$ZLIB" \
    --with-prngd-socket=/var/run/egd-pool \
    --without-pam \
    --disable-strip
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
mkdir -p "$STAGE/opt/openssh/var/empty"
test -x "$STAGE/opt/openssh/bin/ssh"
"$STAGE/opt/openssh/bin/ssh" -V

cp /sd/xfer/recipes/openssh.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in openssh.configure openssh.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/openssh-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/openssh-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/openssh-build.status
trap - EXIT
