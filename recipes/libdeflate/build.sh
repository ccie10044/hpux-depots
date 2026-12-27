#!/usr/bin/sh
# Libdeflate 1.27, a gzip twice as quick as gzip, for whole files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1020 of docs/NEXT-100.md.
#
# Source: https://github.com/ebiggers/libdeflate/archive/refs/tags/v1.27.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its make files are for CMake, so the files are compiled here by name, and the
# test programs of the package too. zlib is for those only.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/libdeflate-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.27
TARSUM=ba2050017be82bac2b18b0bb0e27f1991fc2365cbe5ad5582e05371c617ab1cb
TARBALL=/sd/xfer/src/libdeflate-v1.27.tar.gz
SRC=/build/src/libdeflate-1.27
STAGE=/build/pkg/libdeflate-${VER}
DEPOT=/build/depots/libdeflate-${VER}
PSF=/build/src/libdeflate.psf
PREFIX=/opt/libdeflate
P="$STAGE$PREFIX"
X="$P/bin/libdeflate"
DOC="$P/share/doc/libdeflate"
T=/build/tmp/libdeflate-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/libdeflate-hpuxlibc
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
  echo "ok: $3"
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted"
  exit 1
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022
ulimit -c 0
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/libdeflate.psf $R/libdeflate.configure $R/libdeflate.unconfigure $TOOLS/hpuxlibc.sh "$ZLIB/lib/libz.a"; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -I. -Iprograms"
: > programs/config.h

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
for f in lib/*.c programs/gzip.c programs/prog_util.c programs/tgetopt.c; do run "$CC" -O2 -Wall $CPP -c -o "$(basename "$f" .c).o" "$f"; done
run ar rc libdeflate.a adler32.o crc32.o deflate_compress.o deflate_decompress.o gzip_compress.o gzip_decompress.o utils.o zlib_compress.o zlib_decompress.o
run "$CC" -o libdeflate-gzip gzip.o prog_util.o tgetopt.o libdeflate.a -L"$L" -lhpuxlibc
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp libdeflate-gzip "$P/bin/libdeflate-gzip"
chmod 755 "$P/bin/libdeflate-gzip"
ln "$P/bin/libdeflate-gzip" "$P/bin/libdeflate-gunzip"
mkdir -p "$P/lib" "$P/include"
cp libdeflate.a "$P/lib/"
cp libdeflate.h "$P/include/"
chmod 644 "$P/lib/libdeflate.a" "$P/include/libdeflate.h"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS.md "$DOC/"
chmod 644 "$DOC/NEWS.md"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/libdeflate-gzip
run "$CC" -O2 $CPP -I"$ZLIB/include" -c -o test_util.o programs/test_util.c
n=0
for f in programs/test_*.c; do
  b=$(basename "$f" .c)
  [ "$b" != test_util ] || continue
  run "$CC" -O2 $CPP -I"$ZLIB/include" -o $b "$f" test_util.o prog_util.o tgetopt.o libdeflate.a -L"$ZLIB/lib" -lz -L"$L" -lhpuxlibc
  ./$b > $b.out 2>&1 || { tail -n 5 $b.out; echo "SMOKE FAIL: $b"; exit 1; }
  n=$((n + 1))
done
echo "ok: $n test programs of the package"
for l in 1 6 12; do
  "$X" -$l -c "$CC" > "$T/a.gz"
  /usr/contrib/bin/gzip -dc "$T/a.gz" | cmp - "$CC"
  "$P/bin/libdeflate-gunzip" -c "$T/a.gz" | cmp - "$CC"
  echo "ok: -$l, $(wc -c < "$T/a.gz" | tr -d ' ') of $(wc -c < "$CC" | tr -d ' ') bytes"
done
rm -f "${T:?}/a.gz"
cat > "$DOC/README.hpux" << 'EOF'
libdeflate 1.27, a gzip twice as quick as gzip, for whole files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/libdeflate/build.sh of the hpux-depots repository.

  libdeflate-gzip -k file       as gzip; -12 packs tighter than gzip -9
  libdeflate-gunzip file.gz

It reads the whole file into memory, so it is not for a file of gigabytes.
The library is /opt/libdeflate/lib/libdeflate.a.
EOF
chmod 644 "$DOC/README.hpux"

cd /build/tmp
rmdir "$T" || { ls -la "$T"; echo "SMOKE FAIL: something is left in $T"; exit 1; }
echo "== smoke test passed: $(date)"

# The gates of every depot, and the depot.
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-printf.sh "$P"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/libdeflate.psf" "$PSF"
for cs in libdeflate.configure libdeflate.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/libdeflate-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/libdeflate-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/libdeflate-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/libdeflate-build.status
trap - EXIT
