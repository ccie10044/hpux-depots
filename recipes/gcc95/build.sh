#!/bin/sh
# Build GCC 9.5.0, C and C++, with the 32-bit Porting Centre gcc 4.6.1.
# Run as root on ama-hpux00. GCC 15 needs this compiler. Do not start
# while swapinfo memory is 1125 MB.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gcc95-build.status' EXIT
VER=9.5.0
TREE=/build/src/tree/gcc-${VER}
OBJ=/build/src/gcc-${VER}-obj
STAGE=/build/pkg/gcc95-${VER}
PREFIX=/opt/gcc95
CC=/usr/local/pa20_32/bin/gcc
AS=/usr/local/pa20_32/bin/as
LD=/usr/ccs/bin/ld
MAKE=/opt/gmake/bin/make

MEM_MB=$(/usr/sbin/swapinfo -tam 2>/dev/null | awk '/^memory/ {print $2; exit}')
if [ -z "$MEM_MB" ] || [ "$MEM_MB" -le 1125 ]; then
  echo "REFUSE: swapinfo memory is ${MEM_MB:-unknown} MB; GCC 9.5 needs the extra RAM" >&2
  exit 2
fi

test -x "$CC"
test -x "$AS"
test -x "$MAKE"
test -f "$TREE/configure"
test -f "$TREE/gmp/configure"
test -f "$TREE/mpfr/configure"
test -f "$TREE/mpc/configure"

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi

mkdir -p /build/src /build/pkg /build/log /build/tmp
rm -rf "$OBJ" "$STAGE"
mkdir -p "$OBJ"
cd "$OBJ"

PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/opt/perl/bin:/usr/contrib/bin:/usr/ccs/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
TMPDIR=/build/tmp
export TMPDIR
# UNIX 98 namespace, matching the 11.11 default GCC expects.
CC="$CC"
export CC

# One CPU. Bootstrap stays off for this first compiler: the HP assembler
# stamps objects and breaks the stage compare, and a bootstrap triples the
# wall clock on this box. GAS 2.21.1 is the Porting Centre assembler.
"$TREE/configure" --prefix="$PREFIX" \
  --build=hppa2.0w-hp-hpux11.11 \
  --host=hppa2.0w-hp-hpux11.11 \
  --target=hppa2.0w-hp-hpux11.11 \
  --with-gnu-as --with-as="$AS" \
  --with-ld="$LD" \
  --enable-languages=c,c++ \
  --disable-nls \
  --disable-bootstrap \
  --disable-libsanitizer \
  --disable-libgomp \
  --disable-libquadmath \
  --disable-libssp \
  --disable-lto

"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
"$STAGE$PREFIX/bin/gcc" --version
"$STAGE$PREFIX/bin/g++" --version

echo BUILD_OK > /var/tmp/gcc95-build.status
trap - EXIT
