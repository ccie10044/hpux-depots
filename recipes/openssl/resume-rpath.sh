#!/bin/sh
# OpenSSL 3.5.10: link the openssl program again with an embedded library path.
# The published program names libssl.sl.3 and libcrypto.sl.3 without a
# directory and has no embedded path, so with SHLIB_PATH unset the loader finds
# them only in the current directory. Resume: the tree in $SRC is already built
# by recipes/openssl/build.sh; this runs that recipe from the link of the
# program on, into a fresh stage and depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/openssl-build.status' EXIT
VER=3.5.10
SRC=/build/src/openssl-${VER}
STAGE=/build/pkg/openssl-${VER}
DEPOT=/build/depots/openssl-${VER}
PSF=/build/src/openssl.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
LIBDIR=/opt/openssl/lib/pa1.1
TARSUM=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset SHLIB_PATH || true

OLD=$STAGE.old.$$
for d in "$STAGE" "$DEPOT" /build/depots/openssl-${VER}-hppa-11.11.depot; do
  [ ! -e "$d" ] || mv "$d" "$d.old.$$"
done
cd "$SRC"
NOUNWIND="${SRC}/nosharedunwind"
test -f "$NOUNWIND/libgcc.a"
LDF="-L${NOUNWIND} -Wl,+b,${LIBDIR}"
rm -f apps/openssl
"$MAKE" -j1 apps/openssl LDFLAGS="$LDF"
"$MAKE" install DESTDIR="$STAGE" LDFLAGS="$LDF"
X="$STAGE/opt/openssl/bin/openssl"
test -x "$X"
/usr/bin/chatr "$X" | grep -E "SHLIB_PATH|embedded|dynamic  *lib"
/usr/bin/chatr "$X" | grep "embedded path  *enabled" | grep "${LIBDIR}" > /dev/null
# From a directory that holds no OpenSSL library, with no SHLIB_PATH. On this
# host the embedded path leads to the installed 3.5.10 libraries.
(cd /build/tmp && "$X" version) || exit 1
got=`(cd /build/tmp && "$X" dgst -sha256 /sd/xfer/src/openssl-${VER}.tar.gz) | awk '{ print $NF }'`
if [ "$got" != "$TARSUM" ]; then
  echo "sha256 from the relinked program is wrong: $got"
  exit 1
fi
echo "sha256 of the source tarball matches: $got"
# And against the staged libraries, as the recipe has always checked.
(cd /build/tmp && SHLIB_PATH="$STAGE${LIBDIR}" "$X" version) || exit 1
sh /sd/xfer/tools/depot-deps.sh "$STAGE/opt/openssl"
# What changed against the stage the published depot was made from.
for f in lib/pa1.1/libcrypto.sl.3 lib/pa1.1/libssl.sl.3 lib/pa1.1/libcrypto.a lib/pa1.1/libssl.a bin/openssl; do
  if cmp -s "$STAGE/opt/openssl/$f" "$OLD/opt/openssl/$f"; then echo "same as before: $f"; else echo "DIFFERENT from before: $f"; fi
done
echo "files in the new stage: `find "$STAGE" -type f | wc -l`  in the old: `find "$OLD" -type f | wc -l`"

cp /sd/xfer/recipes/openssl.psf "$PSF"
for cs in openssl.configure openssl.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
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
