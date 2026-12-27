#!/bin/sh
# lz4 1.12.0 for HP-UX 11.11 PA-RISC, built with GCC 9.5.0: the lz4 program,
# liblz4.a and the headers. HP-UX ships none. The twelve source files are
# compiled here one by one; the upstream Makefiles are not used.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/lz4-build.status' EXIT

VER=1.12.0
SRC=/build/src/lz4-${VER}
STAGE=/build/pkg/lz4-${VER}
DEPOT=/build/depots/lz4-${VER}
PSF=/build/src/lz4.psf
P="$STAGE/opt/lz4"
T=/build/tmp/lz4-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/lz4-${VER}.tar.gz
cd "$SRC"

# PA-RISC faults on a word load from an address that is not a multiple of four.
# Under gcc, lib/lz4.c reads through a packed struct (method 1). Method 0 is
# memcpy() into a local, which is the form tools/cc-unaligned.sh proves with
# this compiler. lib/xxhash.c already picks method 0 here; it is said anyway.
# XXH_NAMESPACE is what upstream builds with: the library's XXH32 is LZ4_XXH32.
CFLAGS="-O2"
CPPFLAGS="-DNDEBUG -DXXH_NAMESPACE=LZ4_ -DLZ4_FORCE_MEMORY_ACCESS=0 -DXXH_FORCE_MEMORY_ACCESS=0"
# The five 64-bit primes of XXH64 become volatile. With them constant, GCC 9.5
# was stopped after 22 minutes of CPU on lib/xxhash.c of 1.11.1 with no assembly
# written: on this 32-bit target it takes about a minute to turn one 64-bit
# multiplication by such a constant into shifts and additions, and XXH64 has
# dozens after inlining (README, Compiler). The frame format uses XXH32; XXH64
# is what "lz4 -b" checks its round trip with.
/usr/bin/patch -p0 lib/xxhash.h < /sd/xfer/recipes/lz4-xxh64-primes.patch
[ "$(grep -c '^static volatile xxh_u64 XXH_PRIME64_[1-5] = ' lib/xxhash.h)" = 5 ]
[ ! -f lib/xxhash.h.rej ]
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $CFLAGS

# The upstream Makefiles go through build/make/multiconf.make, which names its
# object directory from md5sum, probes for threads with "mktemp -d" and a
# recursive delete, adds -j to MAKEFLAGS, and installs only on the systems of
# its own list, with install -d and -m. 11.11 has none of that. The build is
# twelve compiles, an archive and a link, so they are written out.
# No thread option: one CPU. LZ4IO_MULTITHREAD is 0 off Windows unless the
# Makefile's probe sets it, and programs/threadpool.c is then an empty pool.
mkdir -p "$T" obj
LIBO=""
for f in lz4 lz4hc lz4frame lz4file xxhash; do
  "$CC" $CFLAGS $CPPFLAGS -Ilib -c "lib/$f.c" -o "obj/$f.o"
  LIBO="$LIBO obj/$f.o"
done
ar rc obj/liblz4.a $LIBO
PRGO=""
for f in bench lorem lz4cli lz4io threadpool timefn util; do
  "$CC" $CFLAGS $CPPFLAGS -Ilib -c "programs/$f.c" -o "obj/$f.o"
  PRGO="$PRGO obj/$f.o"
done
# programs/bench.c calls nanosleep(). If this libc does not have it, librt does.
cat > "$T/ns.c" << 'EOF'
#include <time.h>
int main(void)
{
  struct timespec t;
  t.tv_sec = 0;
  t.tv_nsec = 1000;
  return nanosleep(&t, 0);
}
EOF
RT=""
"$CC" -o "$T/ns" "$T/ns.c" 2> /dev/null || RT="-lrt"
echo "nanosleep: ${RT:-in libc}"
rm -f "$T/ns" "$T/ns.c"
"$CC" $CFLAGS -o obj/lz4 $PRGO obj/liblz4.a $RT

mkdir -p "$P/bin" "$P/lib" "$P/include" "$P/share/man/man1"
cp obj/lz4 "$P/bin/lz4"
chmod 755 "$P/bin/lz4"
cp obj/liblz4.a "$P/lib/liblz4.a"
cp lib/lz4.h lib/lz4hc.h lib/lz4frame.h lib/lz4frame_static.h lib/lz4file.h "$P/include/"
cp programs/lz4.1 "$P/share/man/man1/lz4.1"
chmod 644 "$P/lib/liblz4.a" "$P/share/man/man1/lz4.1"
chmod 644 "$P/include/lz4.h" "$P/include/lz4hc.h" "$P/include/lz4frame.h" \
  "$P/include/lz4frame_static.h" "$P/include/lz4file.h"
# The names upstream installs beside lz4.
for l in lz4c lz4cat unlz4; do
  ln -s lz4 "$P/bin/$l"
  ln -s lz4.1 "$P/share/man/man1/$l.1"
done

# Smoke test from the staged tree.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# The first $2 bytes of file $1. HP's head -c adds a newline to what it was
# asked for.
first() {
  /opt/perl/bin/perl -e 'open F, "<", $ARGV[0] or die "$ARGV[0]: $!\n"; binmode F; binmode STDOUT; read(F, $b, $ARGV[1]) == $ARGV[1] or die "$ARGV[0]: short\n"; print $b' "$1" "$2"
}
X="$P/bin/lz4"
"$X" --version
eq "$("$X" --version | grep -c '^\*\*\* lz4 v1\.12\.0 32-bit single-thread, by Yann Collet \*\*\*$')" \
   "1" "version line"

# The frame checksum, against a known answer. These 66 bytes do not compress,
# so the frame is 7 bytes of header, 4 of block size, the 66, 4 of end mark and
# the checksum: XXH32 of the 66 is 877e2126, stored low byte first.
# A frame whose last four bytes are changed has to be refused.
printf '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ+/=\n' > "$T/kat"
"$X" -q -c "$T/kat" > "$T/kat.lz4"
n=$(wc -c < "$T/kat.lz4" | tr -d ' ')
eq "$n" "85" "size of the known frame"
tail -c +82 "$T/kat.lz4" > "$T/sum"
printf '\046\041\176\207' > "$T/want"
cmp "$T/sum" "$T/want"
"$X" -q -t "$T/kat.lz4"
"$X" -q -dc "$T/kat.lz4" | cmp - "$T/kat"
first "$T/kat.lz4" 81 > "$T/bad.lz4"
printf 'abcd' >> "$T/bad.lz4"
eq "$(wc -c < "$T/bad.lz4" | tr -d ' ')" "85" "size of the damaged frame"
rc=0
"$X" -q -t "$T/bad.lz4" > "$T/out" 2>&1 || rc=$?
[ "$rc" != 0 ]
eq "$(grep -c 'contentChecksum_invalid' "$T/out")" "1" "the refusal names the checksum"

# Several megabytes: C source five times, with programs and the new library
# between the copies, so there are matches both near and megabytes back, and
# the data is longer than one 4 MB block.
cat lib/*.[ch] programs/*.[ch] > "$T/text"
cat "$T/text" "$P/bin/lz4" "$T/text" "$P/lib/liblz4.a" "$T/text" /usr/bin/vi \
  "$T/text" "$T/text" > "$T/big"
ls -l "$T/big"
[ "$(wc -c < "$T/big")" -gt 4300000 ]
# The same data moved by one, two and three bytes, so every word the match
# finder and the checksum read falls on each alignment in turn.
for pre in a ab abc; do
  printf '%s' "$pre" > "$T/big.$pre"
  cat "$T/big" >> "$T/big.$pre"
done
# Default, which since 1.12.0 is 256 KB blocks that refer back to the one
# before; 4 MB blocks on their own, the default until then; 64 KB blocks, each
# with its own checksum. The frame checksum is on in all three.
for f in "$T/big" "$T/big.a" "$T/big.ab" "$T/big.abc"; do
  for opt in -1 "-B7 -BI" "-B4 -BX"; do
    "$X" -q $opt -c "$f" > "$T/c.lz4"
    "$X" -q -t "$T/c.lz4"
    "$X" -q -dc "$T/c.lz4" | cmp - "$f"
    # And as a stream. Through files first, so that the exit status of
    # each side is read; a pipeline gives only cmp's.
    "$X" -q $opt < "$f" > "$T/s.lz4"
    "$X" -q -d < "$T/s.lz4" > "$T/s.out"
    cmp "$T/s.out" "$f"
    "$X" -q $opt < "$f" | "$X" -q -d | cmp - "$f"
  done
done
# The other compressors: high compression, the optimal parser, the fast mode,
# and the legacy frame of -l, which has no checksum.
for opt in -9 -12 --fast=5 -l; do
  "$X" -q $opt -c "$T/big.a" > "$T/c.lz4"
  "$X" -q -t "$T/c.lz4"
  "$X" -q -dc "$T/c.lz4" | cmp - "$T/big.a"
done
# --list prints sizes through a long double and %Lf. 3 MiB has to read 3.00M.
first "$T/big" 3145728 > "$T/m3"
eq "$(wc -c < "$T/m3" | tr -d ' ')" "3145728" "size of the 3 MiB file"
"$X" -q -f --content-size "$T/m3" "$T/m3.lz4"
"$X" --list "$T/m3.lz4"
eq "$("$X" --list "$T/m3.lz4" | grep -c ' 3\.00M .* m3\.lz4')" "1" "lz4 --list"
# By name: file to file, which also copies mode, owner and times; then the links.
"$X" -q -f "$T/big.abc"
[ -f "$T/big.abc" ]
"$P/bin/unlz4" -q -f "$T/big.abc.lz4" "$T/back"
cmp "$T/back" "$T/big.abc"
# 1.12.0 writes a file that nobody else can read until it is complete, then
# copies mode and time; without futimens() the time goes by name. An output
# that is a link is replaced, and the file it pointed to stays as it is.
chmod 640 "$T/kat"
touch -m -t 200102030405 "$T/kat"
echo untouched > "$T/target"
ln -s target "$T/link.lz4"
"$X" -q -f "$T/kat" "$T/link.lz4"
eq "$(ls -l "$T/link.lz4" | awk '{ print $1, $6, $7, $8 }')" "-rw-r----- Feb 3 2001" "mode and time of the output"
eq "$(cat "$T/target")" "untouched" "the file behind a replaced link"
"$X" -q -dc "$T/link.lz4" | cmp - "$T/kat"
"$P/bin/lz4cat" "$T/big.abc.lz4" > "$T/s.out"
cmp "$T/s.out" "$T/big.abc"
"$P/bin/lz4c" -q -9 -c "$T/text" > "$T/s.lz4"
"$X" -q -d < "$T/s.lz4" > "$T/s.out"
cmp "$T/s.out" "$T/text"
# The benchmark runs on the C90 clock(): 11.11 has no CLOCK_MONOTONIC and no
# timespec_get. One second each way has to come back.
"$X" -b1 -i1 "$T/text"

# liblz4.a and the headers as another program would use them. Source, output
# and restored data all start on odd addresses. The frame has linked 64 KB
# blocks with a checksum on each and one on the content; then the block calls.
cat > "$T/odd.c" << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <lz4.h>
#include <lz4hc.h>
#include <lz4frame.h>
int main(int argc, char **argv)
{
  FILE *f;
  char *in, *out, *back;
  size_t n, cap, c, d, sp, dp, sl, dl;
  int off, bc, bd;
  LZ4F_preferences_t prefs;
  LZ4F_dctx *dctx;

  if (argc != 2)
    return 2;
  f = fopen(argv[1], "rb");
  if (f == 0)
    return 2;
  in = malloc(8 * 1024 * 1024 + 8);
  if (in == 0)
    return 2;
  n = fread(in, 1, 8 * 1024 * 1024, f);
  fclose(f);
  memset(&prefs, 0, sizeof(prefs));
  prefs.frameInfo.blockSizeID = LZ4F_max64KB;
  prefs.frameInfo.blockMode = LZ4F_blockLinked;
  prefs.frameInfo.contentChecksumFlag = LZ4F_contentChecksumEnabled;
  prefs.frameInfo.blockChecksumFlag = LZ4F_blockChecksumEnabled;
  prefs.frameInfo.contentSize = n;
  cap = LZ4F_compressFrameBound(n, &prefs) + (size_t)LZ4_compressBound((int)n);
  out = malloc(cap + 8);
  back = malloc(n + 8);
  if (out == 0 || back == 0)
    return 2;
  if (LZ4F_isError(LZ4F_createDecompressionContext(&dctx, LZ4F_VERSION)))
    return 3;
  for (off = 1; off <= 3; off++) {
    memmove(in + off, in + off - 1, n);
    c = LZ4F_compressFrame(out + off, cap, in + off, n, &prefs);
    if (LZ4F_isError(c)) {
      printf("frame at %d: %s\n", off, LZ4F_getErrorName(c));
      return 4;
    }
    sp = 0;
    dp = 0;
    do {
      sl = c - sp;
      dl = n - dp;
      d = LZ4F_decompress(dctx, back + 4 - off + dp, &dl, out + off + sp, &sl, 0);
      if (LZ4F_isError(d)) {
        printf("unframe at %d: %s\n", off, LZ4F_getErrorName(d));
        return 5;
      }
      sp += sl;
      dp += dl;
    } while (d != 0 && (sl != 0 || dl != 0));
    if (d != 0 || sp != c || dp != n || memcmp(back + 4 - off, in + off, n) != 0)
      return 6;
    bc = LZ4_compress_default(in + off, out + off, (int)n, (int)cap);
    bd = bc > 0 ? LZ4_decompress_safe(out + off, back + 4 - off, bc, (int)n) : -1;
    if (bd != (int)n || memcmp(back + 4 - off, in + off, n) != 0)
      return 7;
    bc = LZ4_compress_HC(in + off, out + off, (int)n, (int)cap, 9);
    bd = bc > 0 ? LZ4_decompress_safe(out + off, back + 4 - off, bc, (int)n) : -1;
    if (bd != (int)n || memcmp(back + 4 - off, in + off, n) != 0)
      return 8;
  }
  LZ4F_freeDecompressionContext(dctx);
  printf("%s odd ok %lu\n", LZ4_versionString(), (unsigned long)n);
  return 0;
}
EOF
"$CC" $CFLAGS -I"$P/include" -o "$T/odd" "$T/odd.c" "$P/lib/liblz4.a"
eq "$("$T/odd" "$T/big" | cut -d' ' -f1-3)" "${VER} odd ok" "liblz4.a at odd addresses"

rm -f "$T/link.lz4" "$T/target"
rm -f "$T/kat" "$T/kat.lz4" "$T/sum" "$T/want" "$T/bad.lz4" "$T/out" "$T/text"
rm -f "$T/big" "$T/big.a" "$T/big.ab" "$T/big.abc" "$T/big.abc.lz4" "$T/back"
rm -f "$T/c.lz4" "$T/m3" "$T/m3.lz4" "$T/odd.c" "$T/odd" "$T/s.lz4" "$T/s.out"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# lz4 is not linked with tools/hpuxc99.c: its programs print with %u, %llu,
# %s, %f and one %Lf, and the library's %zu strings sit in DEBUGLOG, which is
# compiled out without LZ4_DEBUG. This is the proof that none reached the program.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/lz4.psf "$PSF"
for cs in lz4.configure lz4.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done

/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/lz4-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"

mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/lz4-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/lz4-build.status
trap - EXIT
