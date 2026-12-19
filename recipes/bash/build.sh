#!/bin/sh
# Build bash 5.3 with the official patches through bash53-020.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/bash-build.status' EXIT
VER=5.3
SRC=/build/src/bash-${VER}
STAGE=/build/pkg/bash-${VER}
DEPOT=/build/depots/bash-${VER}
PSF=/build/src/bash.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/bash-${VER}.tar.gz
cd "$SRC"
for p in /sd/xfer/src/bash-5.3-patches/bash53-*; do
  /usr/bin/patch -p0 < "$p"
done
# gcc's fixed stdlib.h declares putenv(const char *). Bash's replacement
# uses char *, which is a conflicting type, so the file does not compile.
/usr/bin/awk '
/^putenv \(char \*str\)$/ { print "putenv (const char *str)"; next }
{ print }
' "$SRC/lib/sh/getenv.c" > "$SRC/lib/sh/getenv.c.new"
mv "$SRC/lib/sh/getenv.c.new" "$SRC/lib/sh/getenv.c"
CC="$CC" CFLAGS="-O2" \
  ./configure --prefix=/opt/bash --build=hppa2.0w-hp-hpux11.11 \
    --without-bash-malloc --disable-nls
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/bash/bin/bash"
"$STAGE/opt/bash/bin/bash" --version
echo echo-ok | "$STAGE/opt/bash/bin/bash"

cp /sd/xfer/recipes/bash.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in bash.configure bash.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/bash-${VER}.20-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/bash-${VER}.20-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/bash-build.status
trap - EXIT
