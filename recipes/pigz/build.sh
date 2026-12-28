#!/usr/bin/sh
# Pigz 2.8, gzip that uses all processors,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1003 of docs/NEXT-100.md.
#
# Source: https://zlib.net/pigz/pigz-2.8.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# A thread has a stack of 64 KB here unless it asks for another; yarn.c now asks
# for 1 MB. Zopfli (-11) compared four bytes at a time at any address, which
# PA-RISC answers with a bus error; it now compares one by one. "make test" of the package deletes only the files it makes.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/pigz-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.8
TARSUM=eb872b4f0e1f0ebe59c9f7bd8c506c4204893ba6a8492de31df416f0d5170fd0
TARBALL=/sd/xfer/src/pigz-2.8.tar.gz
SRC=/build/src/pigz-2.8
STAGE=/build/pkg/pigz-${VER}
DEPOT=/build/depots/pigz-${VER}
PSF=/build/src/pigz.psf
PREFIX=/opt/pigz
P="$STAGE$PREFIX"
X="$P/bin/pigz"
DOC="$P/share/doc/pigz"
T=/build/tmp/pigz-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/pigz-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/pigz.psf $R/pigz.configure $R/pigz.unconfigure $TOOLS/hpuxlibc.sh "$ZLIB/lib/libz.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_REENTRANT -D_FILE_OFFSET_BITS=64 -I$ZLIB/include"
cp yarn.c yarn.c.orig
sed 's/^    int ret = pthread_attr_init(&attr);$/& pthread_attr_setstacksize(\&attr, 1048576);/' yarn.c.orig > yarn.c
eq "$(grep -c setstacksize yarn.c)" "1" "a stack of 1 MB for a thread"
cp zopfli/src/zopfli/lz77.c lz77.c.orig
sed 's/^  } else if (sizeof(unsigned int) == 4) {$/  } else if (0) {/' lz77.c.orig > zopfli/src/zopfli/lz77.c
eq "$(grep -c '} else if (0) {' zopfli/src/zopfli/lz77.c)" "1" "no integers read at odd addresses"

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" CFLAGS="-O2 -Wall $CPP" LDFLAGS="-L$L" LIBS="$ZLIB/lib/libz.a -lhpuxlibc -lm -lpthread" pigz > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp pigz "$P/bin/pigz"
chmod 755 "$P/bin/pigz"
ln "$P/bin/pigz" "$P/bin/unpigz"
cp pigz.1 "$P/share/man/man1/pigz.1"
chmod 644 "$P/share/man/man1/pigz.1"
ln "$P/share/man/man1/pigz.1" "$P/share/man/man1/unpigz.1"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" test CC=false -o pigz > suite.out 2>&1 || { tail -n 30 suite.out; echo "SMOKE FAIL: make test"; exit 1; }
if grep -E -i 'corrupt|error|differ|abort' suite.out; then echo "SMOKE FAIL: make test"; exit 1; fi
echo "ok: make test"
cp "$CC" "$T/a"
cp "$T/a" "$T/b"
for o in "-p 1" "-p 4" "-p 4 -b 512 -9" "-p 3 -R -i"; do
  "$X" $o -c "$T/a" > "$T/a.gz"
  /usr/contrib/bin/gzip -dc "$T/a.gz" > "$T/c"
  cmp "$T/a" "$T/c"
  "$X" -p 4 -dc "$T/a.gz" > "$T/c"
  cmp "$T/a" "$T/c"
  echo "ok: pigz $o, read by gzip and by pigz"
done
cp yarn.c "$T/y"
"$X" -11 "$T/y"
/usr/contrib/bin/gzip -dc "$T/y.gz" | cmp - yarn.c
echo "ok: zopfli (-11)"
rm -f "${T:?}/a.gz"
"$X" "$T/a"
[ ! -f "$T/a" ]
"$P/bin/unpigz" "$T/a.gz"
cmp "$T/a" "$T/b"
"$PERL" -e 'open F, "<", $ARGV[0]; binmode F; read F, $b, 1000; open O, ">", $ARGV[1]; print O $b; close O' "$T/a.gz" "$T/cut.gz"
rc=0
"$X" -t "$T/cut.gz" > /dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || { echo "SMOKE FAIL: a file cut off passes -t"; exit 1; }
echo "ok: a file cut off is refused"
for f in a a.gz b c y.gz cut.gz; do rm -f "${T:?}/$f"; done
cat > "$DOC/README.hpux" << 'EOF'
pigz 2.8, gzip that uses all processors, for HP-UX 11.11, built with GCC 9.5.0
by recipes/pigz/build.sh of the hpux-depots repository.

  pigz -p 2 file                two threads; -p 1 on a machine with one CPU
  unpigz file.gz
  tar -cf - dir | pigz > dir.tar.gz
  pigz -11 file                 zopfli: the smallest gzip file, and slow

What it writes is a gzip file, for any gzip. zlib is linked in.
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

cp "$R/pigz.psf" "$PSF"
for cs in pigz.configure pigz.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/pigz-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/pigz-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/pigz-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/pigz-build.status
trap - EXIT
