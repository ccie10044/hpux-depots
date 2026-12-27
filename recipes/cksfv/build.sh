#!/usr/bin/sh
# Cksfv 1.3.15, makes and checks .sfv files (CRC-32),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1012 of docs/NEXT-100.md.
#
# Source: https://zakalwe.fi/~shd/foss/cksfv/files/cksfv-1.3.15.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# The configure script is written by hand and knows CC and CFLAGS.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cksfv-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.3.15
TARSUM=a173be5b6519e19169b6bb0b8a8530f04303fe3b17706927b9bd58461256064c
TARBALL=/sd/xfer/src/cksfv-1.3.15.tar.bz2
SRC=/build/src/cksfv-1.3.15
STAGE=/build/pkg/cksfv-${VER}
DEPOT=/build/depots/cksfv-${VER}
PSF=/build/src/cksfv.psf
PREFIX=/opt/cksfv
P="$STAGE$PREFIX"
X="$P/bin/cksfv"
DOC="$P/share/doc/cksfv"
T=/build/tmp/cksfv-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/cksfv-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cksfv.psf $R/cksfv.configure $R/cksfv.unconfigure $TOOLS/hpuxlibc.sh; do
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
# In two steps: a pipeline would hide a failure of the first (README).
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
CC="$CC" CFLAGS="-O2 $CPP" /usr/bin/sh ./configure --prefix="$PREFIX" > configure.out 2>&1 || { tail configure.out; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 -C src LDFLAGS="-L$L -lhpuxlibc" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/cksfv "$P/bin/cksfv"
chmod 755 "$P/bin/cksfv"
cp cksfv.1 "$P/share/man/man1/cksfv.1"
chmod 644 "$P/share/man/man1/cksfv.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
# The script makes these with "ln -sfn", which HP's ln does not know.
ln -s ../dir4 test/dir1/link
ln -s ../dir3 test/dir2/link
(cd test && CKSFV="$X" /usr/bin/sh ./test.sh) > suite.out 2>&1 || { grep -v ' successful' suite.out; echo "SMOKE FAIL: test.sh"; exit 1; }
if grep unsuccessful suite.out; then echo "SMOKE FAIL: test.sh"; exit 1; fi
echo "ok: $(grep -c ' successful' suite.out) tests of the package"
printf 123456789 > "$T/a"
eq "$(cd "$T" && "$X" -b a | grep -v '^;')" "a CBF43926" "the CRC of 123456789"
rm -f "${T:?}/a"
cat > "$DOC/README.hpux" << 'EOF'
cksfv 1.3.15, makes and checks .sfv files (CRC-32), for HP-UX 11.11, built with GCC 9.5.0
by recipes/cksfv/build.sh of the hpux-depots repository.

  cksfv *.tar > all.sfv
  cksfv -f all.sfv              0 if all are right
  cksfv -g dir/all.sfv          in the directory of the .sfv file

A CRC finds an accident and not a forgery: for that there is sha256sum.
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

cp "$R/cksfv.psf" "$PSF"
for cs in cksfv.configure cksfv.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cksfv-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cksfv-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cksfv-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cksfv-build.status
trap - EXIT
