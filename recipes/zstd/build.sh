#!/bin/sh
# Zstandard 1.6.0 for HP-UX 11.11 PA-RISC, built with GCC 9.5.0. HP-UX ships no
# zstd. One program with its own copy of the library, plus libzstd.a and the
# headers. Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/zstd-build.status' EXIT

VER=1.6.0
SRC=/build/src/zstd-${VER}
STAGE=/build/pkg/zstd-${VER}
DEPOT=/build/depots/zstd-${VER}
PSF=/build/src/zstd.psf
P="$STAGE/opt/zstd"
T=/build/tmp/zstd-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/zstd-${VER}.tar.gz
cd "$SRC"

# The 64-bit primes of XXH64 and of the 5- to 8-byte hashes become volatile
# variables. GCC 9.5 for this 32-bit target takes about a minute to turn one
# 64-bit multiplication by a constant of that size into shifts and additions
# (README, Compiler); XXH64 has dozens of them after inlining and the hashes
# are inlined into every match finder. The same code in lz4 was stopped after
# 22 minutes of CPU on one file. A variable is multiplied in the ordinary way.
/usr/bin/patch -p0 < /sd/xfer/recipes/zstd-prime64.patch
[ "$(grep -c '^static volatile xxh_u64 XXH_prime64_[1-5] = ' lib/common/xxhash.h)" = 5 ]
[ "$(grep -c '^static ZSTD_PRIME64 prime[5-8]bytes = ' lib/compress/zstd_compress_internal.h)" = 4 ]
[ ! -f lib/common/xxhash.h.rej ]
[ ! -f lib/compress/zstd_compress_internal.h.rej ]

# PA-RISC faults on a word load from an address that is not a multiple of four.
# Under gcc, lib/common/mem.h and lib/common/xxhash.h read through a typedef
# with __attribute__((aligned(1))) (method 1). Method 0 is memcpy() into a
# local, which is the form tools/cc-unaligned.sh proves with this compiler.
CFLAGS="-O2"
CPPFLAGS="-DMEM_FORCE_MEMORY_ACCESS=0 -DXXH_FORCE_MEMORY_ACCESS=0"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $CFLAGS

# CC, CFLAGS and CPPFLAGS go in the environment: the Makefiles add to them
# with "+=", which a command-line value would switch off.
# BUILD_DIR: without it the object directory is named from md5sum, which 11.11
#   does not have.
# VOID: the Makefiles hand /dev/null to the linker as its output file in their
#   probes, and this runs as root. A file of our own instead.
# ALREADY_APPENDED_NOEXECSTACK: skips the probes for an ELF stack note.
# ZSTD_NO_ASM: the only assembler source is for x86-64.
# HAVE_THREAD=0: one CPU, so worker threads buy nothing. -T and zstdmt are
#   accepted and say "multi-threading is disabled".
# HAVE_ZLIB, HAVE_LZMA, HAVE_LZ4 = 0: zstd formats only, and no other depot is
#   needed to build or to run.
VOIDF=/build/tmp/zstd-void.$$
MKV="V=1 BUILD_DIR=obj/hpux VOID=$VOIDF ALREADY_APPENDED_NOEXECSTACK=1 ZSTD_NO_ASM=1"
CC="$CC" CFLAGS="$CFLAGS" CPPFLAGS="$CPPFLAGS" \
  "$MAKE" -j1 -C lib $MKV libzstd.a-release
CC="$CC" CFLAGS="$CFLAGS" CPPFLAGS="$CPPFLAGS" \
  "$MAKE" -j1 -C programs $MKV HAVE_THREAD=0 HAVE_ZLIB=0 HAVE_LZMA=0 HAVE_LZ4=0 zstd-release
rm -f "$VOIDF"

# "make install" is offered only on the systems of lib/install_oses.mk, and it
# calls install -d and install -m, which HP's install does not take. By hand.
mkdir -p "$P/bin" "$P/lib" "$P/include" "$P/share/man/man1"
cp programs/zstd "$P/bin/zstd"
chmod 755 "$P/bin/zstd"
for l in unzstd zstdcat zstdmt; do
  ln -s zstd "$P/bin/$l"
done
cp lib/libzstd.a "$P/lib/libzstd.a"
cp lib/zstd.h lib/zstd_errors.h lib/zdict.h "$P/include/"
cp programs/zstd.1 programs/zstdgrep.1 programs/zstdless.1 "$P/share/man/man1/"
ln -s zstd.1 "$P/share/man/man1/unzstd.1"
ln -s zstd.1 "$P/share/man/man1/zstdcat.1"
chmod 644 "$P/lib/libzstd.a" "$P/include/zstd.h" "$P/include/zstd_errors.h" "$P/include/zdict.h"
chmod 644 "$P/share/man/man1/zstd.1" "$P/share/man/man1/zstdgrep.1" "$P/share/man/man1/zstdless.1"
# The two scripts start zstdcat, zstd, grep and less by bare name. The depot's
# own programs are named by path. zstdgrep passes --label and -H, which HP's
# grep does not take, so it runs the ggrep depot's grep; zstdless needs a less
# that reads LESSOPEN, which is the less depot's. GREP, ZCAT and ZSTD in the
# environment still override, as upstream has it.
sed -e 's|^grep=\${GREP:-grep}$|grep=${GREP:-/opt/ggrep/bin/grep}|' \
    -e 's|^zcat=\${ZCAT:-zstdcat}$|zcat=${ZCAT:-/opt/zstd/bin/zstdcat}|' \
    programs/zstdgrep > "$P/bin/zstdgrep"
sed -e 's|^zstd=\${ZSTD:-zstd}$|zstd=${ZSTD:-/opt/zstd/bin/zstd}|' \
    -e 's|^exec less |exec /opt/less/bin/less |' \
    programs/zstdless > "$P/bin/zstdless"
chmod 755 "$P/bin/zstdgrep" "$P/bin/zstdless"
grep '^grep=${GREP:-/opt/ggrep/bin/grep}$' "$P/bin/zstdgrep" > /dev/null
grep '^zcat=${ZCAT:-/opt/zstd/bin/zstdcat}$' "$P/bin/zstdgrep" > /dev/null
grep '^zstd=${ZSTD:-/opt/zstd/bin/zstd}$' "$P/bin/zstdless" > /dev/null
grep '^exec /opt/less/bin/less ' "$P/bin/zstdless" > /dev/null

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
X="$P/bin/zstd"
"$X" --version
eq "$("$X" --version | grep -c '(32-bit) v1\.6\.0,')" "1" "version line"
mkdir -p "$T"

# The frame checksum, against a known answer: the low 32 bits of XXH64 over
# these 66 bytes are 52e12d5b (zstd 1.5.7 on x86-64 wrote the same frame end).
# A frame whose last four bytes are changed has to be refused.
printf '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ+/=\n' > "$T/kat"
"$X" -q --check -c "$T/kat" > "$T/kat.zst"
"$X" -lv "$T/kat.zst" > "$T/list"
eq "$(grep -c '^Check: XXH64 52e12d5b$' "$T/list")" "1" "XXH64 of the known input"
"$X" -q -t "$T/kat.zst"
"$X" -q -dc "$T/kat.zst" | cmp - "$T/kat"
n=$(wc -c < "$T/kat.zst" | tr -d ' ')
first "$T/kat.zst" $((n - 4)) > "$T/bad.zst"
printf 'abcd' >> "$T/bad.zst"
eq "$(wc -c < "$T/bad.zst" | tr -d ' ')" "$n" "size of the damaged frame"
rc=0
"$X" -q -t "$T/bad.zst" > "$T/out" 2>&1 || rc=$?
eq "$rc" "1" "a frame with a wrong checksum is refused"
eq "$(grep -c 'checksum' "$T/out")" "1" "the refusal names the checksum"

# Several megabytes: C source twice, with programs and the new library between
# the copies, so there are matches both near and megabytes back.
cat lib/common/*.[ch] lib/compress/*.[ch] lib/decompress/*.[ch] lib/zstd.h > "$T/text"
cat "$T/text" "$P/bin/zstd" "$P/lib/libzstd.a" /usr/bin/vi "$T/text" > "$T/big"
ls -l "$T/big"
[ "$(wc -c < "$T/big")" -gt 4000000 ]
# The same data moved by one, two and three bytes, so every word the match
# finder and the checksum read falls on each alignment in turn.
for pre in a ab abc; do
  printf '%s' "$pre" > "$T/big.$pre"
  cat "$T/big" >> "$T/big.$pre"
done
for f in "$T/big" "$T/big.a" "$T/big.ab" "$T/big.abc"; do
  for lvl in 1 3; do
    "$X" -q -$lvl --check -c "$f" > "$T/c.zst"
    "$X" -q -t "$T/c.zst"
    "$X" -q -dc "$T/c.zst" | cmp - "$f"
    # And as a stream, where the size is not known when the frame starts.
    # Through files first, so that the exit status of each side is read; a
    # pipeline gives only cmp's.
    "$X" -q -$lvl --check < "$f" > "$T/s.zst"
    "$X" -q -t "$T/s.zst"
    "$X" -q -d < "$T/s.zst" > "$T/s.out"
    cmp "$T/s.out" "$f"
    "$X" -q -$lvl --check < "$f" | "$X" -q -d | cmp - "$f"
  done
done
for opt in -9 -19 --long; do
  "$X" -q $opt --check -c "$T/big.a" > "$T/c.zst"
  "$X" -q -t "$T/c.zst"
  "$X" -lv "$T/c.zst" | grep '^Check: XXH64 ' > /dev/null
  "$X" -q -dc "$T/c.zst" | cmp - "$T/big.a"
done
# By name: file to file, which also copies mode, owner and times; then the links.
"$X" -q -f "$T/big.abc"
[ -f "$T/big.abc" ]
"$P/bin/unzstd" -q -o "$T/back" "$T/big.abc.zst"
cmp "$T/back" "$T/big.abc"
"$P/bin/zstdcat" "$T/big.abc.zst" | cmp - "$T/big.abc"
"$P/bin/zstdmt" -q -c "$T/text" > "$T/c.zst" 2> "$T/out"
"$X" -q -dc "$T/c.zst" | cmp - "$T/text"
# The benchmark runs on the C90 clock(): 11.11 has no CLOCK_MONOTONIC and no
# timespec_get. One second each way has to come back.
"$X" -b1 -i1 "$T/text"

# libzstd.a and the headers as another program would use them. Source, output
# and restored data all start on odd addresses, the frame carries a checksum.
cat > "$T/odd.c" << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zstd.h>
int main(int argc, char **argv)
{
  FILE *f;
  char *in, *out, *back;
  size_t n, cap, c, d;
  int off;
  ZSTD_CCtx *cctx;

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
  cap = ZSTD_compressBound(n);
  out = malloc(cap + 8);
  back = malloc(n + 8);
  cctx = ZSTD_createCCtx();
  if (out == 0 || back == 0 || cctx == 0)
    return 2;
  if (ZSTD_isError(ZSTD_CCtx_setParameter(cctx, ZSTD_c_checksumFlag, 1)))
    return 3;
  for (off = 1; off <= 3; off++) {
    memmove(in + off, in + off - 1, n);
    c = ZSTD_compress2(cctx, out + off, cap, in + off, n);
    if (ZSTD_isError(c)) {
      printf("compress at %d: %s\n", off, ZSTD_getErrorName(c));
      return 4;
    }
    if (ZSTD_getFrameContentSize(out + off, c) != (unsigned long long)n)
      return 5;
    d = ZSTD_decompress(back + 4 - off, n, out + off, c);
    if (ZSTD_isError(d)) {
      printf("decompress at %d: %s\n", off, ZSTD_getErrorName(d));
      return 6;
    }
    if (d != n || memcmp(back + 4 - off, in + off, n) != 0)
      return 7;
  }
  printf("%s odd ok %lu\n", ZSTD_versionString(), (unsigned long)n);
  return 0;
}
EOF
"$CC" $CFLAGS -I"$P/include" -o "$T/odd" "$T/odd.c" "$P/lib/libzstd.a"
eq "$("$T/odd" "$T/big" | cut -d' ' -f1-3)" "${VER} odd ok" "libzstd.a at odd addresses"

# zstdgrep, when the ggrep depot is installed. ZCAT names the staged program:
# /opt/zstd does not exist before swinstall.
if [ -x /opt/ggrep/bin/grep ]; then
  eq "$(ZCAT="$P/bin/zstdcat" "$P/bin/zstdgrep" -c ZSTD_compressBound "$T/big.abc.zst")" \
     "$(/opt/ggrep/bin/grep -c ZSTD_compressBound "$T/big.abc")" "zstdgrep -c"
fi
# zstdless, when the less depot is installed. With its output in a pipe, less
# copies what LESSOPEN's command wrote.
if [ -x /opt/less/bin/less ]; then
  ZSTD="$X" "$P/bin/zstdless" "$T/kat.zst" | cmp - "$T/kat"
fi
rm -f "$T/kat" "$T/kat.zst" "$T/bad.zst" "$T/list" "$T/out" "$T/text" "$T/big"
rm -f "$T/big.a" "$T/big.ab" "$T/big.abc" "$T/big.abc.zst" "$T/back" "$T/c.zst"
rm -f "$T/odd.c" "$T/odd" "$T/s.zst" "$T/s.out"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# zstd is not linked with tools/hpuxc99.c: its programs print with %u, %llu,
# %s and %f only, and the library's %zu strings sit in debug macros that are
# compiled out at DEBUGLEVEL=0. This is the proof that none reached the program.
sh /sd/xfer/tools/depot-printf.sh "$P"
# The two scripts name their own programs by path and call no mktemp.
sh /sd/xfer/tools/depot-names.sh "$P"
sh /sd/xfer/tools/depot-mktemp.sh "$P"

cp /sd/xfer/recipes/zstd.psf "$PSF"
for cs in zstd.configure zstd.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done

/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/zstd-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"

mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/zstd-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/zstd-build.status
trap - EXIT
