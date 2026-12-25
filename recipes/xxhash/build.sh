#!/bin/sh
# Build xxHash 0.8.4: xxhsum, which prints and checks XXH32, XXH64, XXH3 and
# XXH128 sums of files, and libxxhash.a with its header for programs that
# hash. rsync, zstd and lz4 carry their own copy of the code; this is the
# command and the library by themselves.
#
# The package's Makefile is not used: it builds a shared library with GNU ld
# options and installs with GNU install. Seven compiler runs, one ar and a
# link do it.
#
# What 11.11 needed:
# - prime64.patch. GCC 9.5 for 32-bit PA-RISC takes about a minute of CPU for
#   each multiplication of a 64-bit value by a constant that does not fit in
#   32 bits (README, 64-bit multiplies). xxhash.h has 28 lines with one, and
#   they are inlined many times over; cli/xsum_sanity_check.c has two, and
#   took 8 minutes by itself. With the patch the multipliers are volatile
#   variables on this target, and xxhash.c compiles in four minutes on a
#   busy host.
# - XXH_FORCE_MEMORY_ACCESS=0: unaligned input is read with memcpy(), the
#   form tools/cc-unaligned.sh proves with this compiler.
# PA-RISC is big-endian. The sums are the ones a little-endian host prints:
# the smoke test has two that a second implementation computed elsewhere.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/xxhash-build.status' EXIT
VER=0.8.4
SRC=/build/src/xxHash-${VER}
STAGE=/build/pkg/xxhash-${VER}
DEPOT=/build/depots/xxhash-${VER}
PSF=/build/src/xxhash.psf
P="$STAGE/opt/xxhash"
T=/build/tmp/xxhash-check.$$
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
# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/stage/xxhash-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/xxHash-${VER}.tar.gz
cd "$SRC"

/usr/bin/patch -p0 < /sd/xfer/recipes/xxhash-prime64.patch
[ ! -f xxhash.h.rej ]
[ ! -f cli/xsum_sanity_check.c.rej ]
[ "$(grep -c '^static volatile xxh_u64 XXH_prime64_[1-5] = ' xxhash.h)" = 5 ]
[ "$(grep -c '^static volatile xxh_u64 PRIME_MX[12] = ' xxhash.h)" = 2 ]
[ "$(grep -c 'PRIME64_MUL;$' cli/xsum_sanity_check.c)" = 2 ]

CFLAGS="-O2 -Wall"
CPPFLAGS="-DXXH_FORCE_MEMORY_ACCESS=0 -include $C99/hpuxc99.h -I."
sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
"$CC" $CFLAGS $CPPFLAGS -c xxhash.c -o xxhash.o
/usr/bin/ar rc libxxhash.a xxhash.o
for f in xsum_arch xsum_bench xsum_os_specific xsum_output xsum_sanity_check xxhsum; do
  "$CC" $CFLAGS $CPPFLAGS -c cli/$f.c -o $f.o
done
"$CC" -o xxhsum xxhsum.o xsum_arch.o xsum_bench.o xsum_os_specific.o xsum_output.o \
  xsum_sanity_check.o libxxhash.a -L"$C99" -lhpuxc99

mkdir -p "$P/bin" "$P/lib/pkgconfig" "$P/include" "$P/share/man/man1" "$P/share/doc/xxhash"
cp xxhsum "$P/bin/xxhsum"
chmod 755 "$P/bin/xxhsum"
# xxhsum picks the algorithm by the name it is started under.
for l in xxh32sum xxh64sum xxh128sum xxh3sum; do
  ln -s xxhsum "$P/bin/$l"
  ln -s xxhsum.1 "$P/share/man/man1/$l.1"
done
cp libxxhash.a "$P/lib/libxxhash.a"
# xxh3.h is one line that includes xxhash.h, kept for programs that ask for it.
cp xxhash.h xxh3.h "$P/include/"
cp cli/xxhsum.1 "$P/share/man/man1/xxhsum.1"
cp LICENSE README.md CHANGELOG "$P/share/doc/xxhash/"
cp cli/COPYING "$P/share/doc/xxhash/COPYING.xxhsum"
sed -e 's|@PREFIX@|/opt/xxhash|' -e 's|@EXECPREFIX@|${prefix}|' \
  -e 's|@INCLUDEDIR@|${prefix}/include|' -e 's|@LIBDIR@|${exec_prefix}/lib|' \
  -e "s|@VERSION@|$VER|" libxxhash.pc.in > "$P/lib/pkgconfig/libxxhash.pc"
if grep '@' "$P/lib/pkgconfig/libxxhash.pc"; then
  echo "libxxhash.pc still has a placeholder"
  exit 1
fi
chmod 644 "$P/lib/libxxhash.a" "$P/include/xxhash.h" "$P/include/xxh3.h" \
  "$P/lib/pkgconfig/libxxhash.pc" "$P/share/man/man1/xxhsum.1" "$P"/share/doc/xxhash/*

# Smoke test from the staged tree.
X="$P/bin/xxhsum"
mkdir -p "$T"
cd "$T"
eq "$("$X" --version 2>&1 | head -1)" "xxhsum $VER by Yann Collet " "--version"
eq "$("$X" --version 2>&1 | sed -n 2p)" "compiled as 32-bit unknown big endian with GCC 9.5.0 " "what the program says it was compiled as"
# The program's own table: every algorithm over lengths from 0 to a few
# thousand bytes, with and without a seed and a secret. It ends the program
# at the first sum that is not the expected one.
"$X" -bi0 > sanity.out 2>&1
# The four sums of no input, as the xxHash specification gives them.
eq "$("$X" -H0 < /dev/null)" "02cc5d05  stdin" "XXH32 of nothing"
eq "$("$X" -H1 < /dev/null)" "ef46db3751d8e999  stdin" "XXH64 of nothing"
eq "$("$X" -H2 < /dev/null)" "99aa06d3014798d86001c324468d497f  stdin" "XXH128 of nothing"
eq "$("$X" -H3 < /dev/null)" "XXH3_2d06800538d394c2  stdin" "XXH3 of nothing"
# A text of 1,271 bytes. Its XXH32 and XXH64 were computed on another host,
# little-endian, by a second implementation written from the specification.
i=1
while [ $i -le 40 ]; do
  echo "line $i of the xxhash test file"
  i=$((i + 1))
done > text
eq "$(wc -c < text | tr -d ' ')" "1271" "bytes in the test text"
eq "$("$X" -H0 text)" "d306e03f  text" "XXH32 of the text"
eq "$("$X" text)" "11f81be353ccb6e7  text" "XXH64 of the text, the default"
eq "$(printf abc | "$X" -H0)" "32d153ff  stdin" "XXH32 of abc"
eq "$(printf abc | "$X" -H1)" "44bc2cf5ad770999  stdin" "XXH64 of abc"
# XXH3 of a text longer than 240 bytes is the low half of its XXH128.
eq "$("$X" -H2 text)" "a367e0a26f0104894eae53f0b16f5126  text" "XXH128 of the text"
eq "$("$X" -H3 text)" "XXH3_4eae53f0b16f5126  text" "XXH3 of the text"
eq "$("$X" --tag text)" "XXH64 (text) = 11f81be353ccb6e7" "the BSD form"
eq "$("$X" --little-endian text)" "e7b6cc53e31bf811  text" "the sum in little-endian order"
# The names: each link is one algorithm.
eq "$("$P/bin/xxh32sum" text)" "d306e03f  text" "xxh32sum"
eq "$("$P/bin/xxh64sum" text)" "11f81be353ccb6e7  text" "xxh64sum"
eq "$("$P/bin/xxh128sum" text)" "a367e0a26f0104894eae53f0b16f5126  text" "xxh128sum"
eq "$("$P/bin/xxh3sum" text)" "XXH3_4eae53f0b16f5126  text" "xxh3sum"
# A list of sums, checked; then one byte more in the file.
for h in 0 1 2 3; do
  "$X" -H$h text
done > sums
eq "$("$X" -c sums | tr '\n' '|')" "text: OK|text: OK|text: OK|text: OK|" "a list of four sums, checked"
eq "$("$X" -c -q sums | wc -l | tr -d ' ')" "0" "lines of a quiet check that passes"
echo >> text
rc=0
out=$("$X" -c sums 2>&1 | tr '\n' '|') || rc=$?
eq "$out" "text: FAILED|text: FAILED|text: FAILED|text: FAILED|4 computed checksums did NOT match|" "the list after the file changed"
rc=0
"$X" -c --status sums > status.out 2>&1 || rc=$?
eq "$rc|$(wc -c < status.out | tr -d ' ')" "1|0" "exit status and output of --status for a file that changed"
rc=0
out=$("$X" "$T/no-such-file" 2>&1 | tr '\n' '|') || rc=$?
eq "$out" "Error: unable to open input|Error: Could not open '$T/no-such-file': No such file or directory. |" "a file that is not there"
rc=0
"$X" "$T/no-such-file" > /dev/null 2>&1 || rc=$?
eq "$rc" "1" "exit status for a file that is not there"
rc=0
"$X" -H9 text > /dev/null 2>&1 || rc=$?
eq "$rc" "1" "exit status for an algorithm that does not exist"

# The library: a program hashes the same text in one call and in pieces of
# seven bytes, with each of the three state machines, and prints what
# xxhsum printed. Seven does not divide 4, 8 or 64, so every piece ends
# inside a word and inside a stripe.
i=1
while [ $i -le 40 ]; do
  echo "line $i of the xxhash test file"
  i=$((i + 1))
done > text
cat > lib.c << 'EOF'
#include <stdio.h>
#include <string.h>
#include <xxhash.h>

int main(int argc, char **argv)
{
	static char buf[4096];
	FILE *f = fopen(argv[1], "rb");
	size_t n, i;
	XXH32_state_t *s32 = XXH32_createState();
	XXH64_state_t *s64 = XXH64_createState();
	XXH3_state_t *s3 = XXH3_createState();
	XXH128_hash_t h;
	XXH64_canonical_t c;

	if (f == NULL || s32 == NULL || s64 == NULL || s3 == NULL)
		return 2;
	n = fread(buf, 1, sizeof buf, f);
	XXH32_reset(s32, 0);
	XXH64_reset(s64, 0);
	XXH3_128bits_reset(s3);
	for (i = 0; i < n; i += 7) {
		size_t k = n - i < 7 ? n - i : 7;
		XXH32_update(s32, buf + i, k);
		XXH64_update(s64, buf + i, k);
		XXH3_128bits_update(s3, buf + i, k);
	}
	h = XXH3_128bits_digest(s3);
	printf("%08x %08x\n", (unsigned)XXH32(buf, n, 0), (unsigned)XXH32_digest(s32));
	printf("%016llx %016llx\n", (unsigned long long)XXH64(buf, n, 0), (unsigned long long)XXH64_digest(s64));
	printf("%016llx%016llx %016llx\n", (unsigned long long)h.high64, (unsigned long long)h.low64,
	    (unsigned long long)XXH3_64bits(buf, n));
	/* The canonical form is big-endian on every host. */
	XXH64_canonicalFromHash(&c, XXH64(buf, n, 0));
	printf("%02x%02x\n", c.digest[0], c.digest[7]);
	printf("%s %u\n", XXH_VERSION_NUMBER == XXH_versionNumber() ? "same version" : "version differs", XXH_versionNumber());
	XXH32_freeState(s32);
	XXH64_freeState(s64);
	XXH3_freeState(s3);
	return 0;
}
EOF
"$CC" -O2 -Wall -I"$P/include" -o lib lib.c -L"$P/lib" -lxxhash
eq "$(./lib text | tr '\n' '|')" "d306e03f d306e03f|11f81be353ccb6e7 11f81be353ccb6e7|a367e0a26f0104894eae53f0b16f5126 4eae53f0b16f5126|11e7|same version 804|" "the library, in one call and in pieces"
eq "$(/usr/ccs/bin/odump -sllibloadlist lib | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list of the test program"
eq "$(grep -c '^Version: 0\.8\.4$' "$P/lib/pkgconfig/libxxhash.pc")" "1" "the version in libxxhash.pc"
eq "$(grep -c '^prefix=/opt/xxhash$' "$P/lib/pkgconfig/libxxhash.pc")" "1" "the prefix in libxxhash.pc"

# The manual through the pipeline HP's man uses.
tbl -TX "$P/share/man/man1/xxhsum.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in xxhsum.1"
grep 'xxhsum' man.txt > /dev/null

for f in sanity.out text sums status.out lib.c lib man.err man.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every printf call of the package goes to hpuxc99.c, and no pread or pwrite
# with a 64-bit offset may be left in the depot.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/xxhash.psf "$PSF"
for cs in xxhash.configure xxhash.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/xxhash-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/xxhash-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/xxhash-build.status
trap - EXIT
