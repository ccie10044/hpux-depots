#!/bin/sh
# Build GNU patch 2.8.1. The HP patch is from 2003 and cannot read unified diffs.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gpatch-build.status' EXIT
VER=2.8.1
SRC=/build/src/patch-${VER}
STAGE=/build/pkg/gpatch-${VER}
DEPOT=/build/depots/gpatch-${VER}
PSF=/build/src/gpatch.psf
P="$STAGE/opt/gpatch"
T=/build/tmp/gpatch-check.$$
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/patch-${VER}.tar.gz
cd "$SRC"

# time_t is 32 bits on 11.11 and there is no wider one to switch to.
# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t and links the 32-bit libc
# functions, and patch then finds no patch in any input.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-D_LARGEFILE_SOURCE" \
  ./configure --prefix=/opt/gpatch --disable-year2038
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree: apply a unified diff, then reverse it.
X="$P/bin/patch"
"$X" --version | head -1
mkdir -p "$T"
printf 'one\ntwo\nthree\n' > "$T/f"
printf 'one\n2\nthree\nfour\n' > "$T/want"
cat > "$T/u.diff" << 'EOF'
--- f
+++ f
@@ -1,3 +1,4 @@
 one
-two
+2
 three
+four
EOF
(cd "$T" && "$X" -p0 < u.diff)
cmp "$T/f" "$T/want"
(cd "$T" && "$X" -p0 -R < u.diff)
printf 'one\ntwo\nthree\n' | cmp - "$T/f"
rm -f "$T/f" "$T/want" "$T/u.diff" "$T/f.orig"
rmdir "$T"

cp /sd/xfer/recipes/gpatch.psf "$PSF"
for cs in gpatch.configure gpatch.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gpatch-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gpatch-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gpatch-build.status
trap - EXIT
