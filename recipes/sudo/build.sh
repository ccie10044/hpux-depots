#!/bin/sh
# Build sudo 1.9.17p2. Run as root on ama-hpux00.
# Does not install into /opt; the depot does that.
# sudo is setuid, so the HP-UX loader ignores SHLIB_PATH. A shared
# libsudo_util lives in /opt/sudo/libexec/sudo and is missing until the
# depot is installed. Static sudoers plus --disable-shared-libutil links
# libsudo_util into the binaries. zlib comes from /opt/zlib.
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
ZLIB=/opt/zlib
CHATR=/usr/bin/chatr
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/sudo-${VER}.tar.gz
cd "$SRC"
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-I${ZLIB}/include" \
  LDFLAGS="-L${ZLIB}/lib -Wl,+b,${ZLIB}/lib" \
  ./configure --prefix=/opt/sudo \
    --sysconfdir=/opt/sudo/etc \
    --with-rundir=/var/run/sudo \
    --with-vardir=/var/adm/sudo \
    --without-pam \
    --without-ldap \
    --enable-static-sudoers \
    --disable-shared-libutil
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/sudo/bin/sudo"
test -u "$STAGE/opt/sudo/bin/sudo"

# Staged checks run exactly as the installed binaries will (no SHLIB_PATH).
for b in bin/sudo bin/cvtsudoers bin/sudoreplay sbin/visudo; do
  if "$CHATR" "$STAGE/opt/sudo/$b" | grep 'libsudo_util' >/dev/null; then
    echo "$b still needs shared libsudo_util" >&2
    exit 1
  fi
  if "$CHATR" "$STAGE/opt/sudo/$b" | grep '/build/local/.*/libz' >/dev/null; then
    echo "$b linked against gcc-tree libz" >&2
    exit 1
  fi
done
# Static sudoers opens /opt/sudo/etc/sudoers even for -V, and that file
# only exists once the depot is installed, so -V exits 1 while staged.
# Require the version banner and no loader error instead of exit 0.
"$STAGE/opt/sudo/bin/sudo" -V > /var/tmp/sudo-staged-V.out 2>&1 || true
cat /var/tmp/sudo-staged-V.out
if grep 'dld.sl' /var/tmp/sudo-staged-V.out >/dev/null; then
  echo "staged sudo: shared library load failure" >&2
  exit 1
fi
grep "^Sudo version ${VER}\$" /var/tmp/sudo-staged-V.out >/dev/null
rm -f /var/tmp/sudo-staged-V.out
"$STAGE/opt/sudo/sbin/visudo" -c -f "$STAGE/opt/sudo/etc/sudoers"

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
