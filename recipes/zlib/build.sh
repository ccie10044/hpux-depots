#!/bin/sh
# Build zlib 1.4 with the 32-bit Porting Centre gcc and package an SD depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/zlib-build.status' EXIT
VER=1.4
SRC=/build/src/zlib-${VER}
STAGE=/build/pkg/zlib-${VER}
DEPOT=/build/depots/zlib-${VER}
PSF=/build/src/zlib.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# gas in the Porting Centre gcc records NEEDED /wrk/pa20_32-4.6.1/lib/libz.sl.
# That directory is the build machine the depot was made on. The library
# shipped under /usr/local/pa20_32/lib.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/zlib-${VER}.tar.gz
cd "$SRC"
# zlib 1.4 gzguts.h assumes no vsnprintf() unless __STDC_VERSION__ >= 199901L.
# gcc 4.6.1 defaults to gnu89, so gzprintf() became a stub and "make test" failed.
# HP-UX 11.11 libc has vsnprintf(); say so explicitly.
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
CC="$CC" CFLAGS="$OPT -DHAVE_VSNPRINTF" ./configure --prefix=/opt/zlib
# zlib's own configure writes the flags into the Makefile, for the static
# objects and for the shared ones.
grep '^CFLAGS=.*-fno-tree-sra' Makefile > /dev/null
grep '^SFLAGS=.*-fno-tree-sra' Makefile > /dev/null
# gcc 4.6.1 puts static unwind in libz.sl. With Python's stub libgcc loaded
# first, that unwind aborts at exit. Link the same stub archive Python uses.
LIBGCC=`"$CC" -print-libgcc-file-name`
NOUNWIND="${SRC}/nosharedunwind"
mkdir -p "$NOUNWIND" "${SRC}/nosharedunwind-objs"
(
  cd "${SRC}/nosharedunwind-objs"
  ar x "$LIBGCC"
  rm -f unwind-dw2.o unwind-dw2-fde.o unwind-sjlj.o unwind-c.o unwind-compat.o
  cat > frame_stubs.c << 'EOF'
void __register_frame(void *begin) { (void)begin; }
void __deregister_frame(void *begin) { (void)begin; }
void __register_frame_info(void *begin, void *ob) { (void)begin; (void)ob; }
void *__deregister_frame_info(void *begin) { (void)begin; return 0; }
void __register_frame_info_bases(void *begin, void *ob, void *tbase, void *dbase)
{ (void)begin; (void)ob; (void)tbase; (void)dbase; }
void *__deregister_frame_info_bases(void *begin) { (void)begin; return 0; }
void __register_frame_info_table(void *begin, void *ob) { (void)begin; (void)ob; }
void __register_frame_info_table_bases(void *begin, void *ob, void *tbase, void *dbase)
{ (void)begin; (void)ob; (void)tbase; (void)dbase; }
void __register_frame_table(void *begin) { (void)begin; }
EOF
  "$CC" $OPT -fPIC -c frame_stubs.c -o frame_stubs.o
  ar rc "${NOUNWIND}/libgcc.a" *.o
)
# HP's sh does not stop a "set -e" script when a ( ... ) ends with a failure.
[ $? = 0 ]
"$MAKE" -j1 LDFLAGS="-L${NOUNWIND}"
"$MAKE" test
"$MAKE" install DESTDIR="$STAGE"
test -f "$STAGE/opt/zlib/lib/libz.a"
test -f "$STAGE/opt/zlib/lib/libz.sl.${VER}"
test -f "$STAGE/opt/zlib/include/zlib.h"
grep -q '#define ZLIB_VERSION "1.4"' "$STAGE/opt/zlib/include/zlib.h"

cp /sd/xfer/recipes/zlib.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in zlib.configure zlib.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/zlib-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/zlib-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/zlib-build.status
trap - EXIT
