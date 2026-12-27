#!/usr/bin/sh
# Nkf 2.1.5, converts Japanese text and finds out how it is coded,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1033 of docs/NEXT-100.md.
#
# Source: https://deb.debian.org/debian/pool/main/n/nkf/nkf_2.1.5.orig.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# test.pl is the test of the package.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nkf-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.1.5
TARSUM=d1a7df435847a79f2f33a92388bca1d90d1b837b1b56523dcafc4695165bad44
TARBALL=/sd/xfer/src/nkf_2.1.5.orig.tar.gz
SRC=/build/src/nkf-2.1.5
STAGE=/build/pkg/nkf-${VER}
DEPOT=/build/depots/nkf-${VER}
PSF=/build/src/nkf.psf
PREFIX=/opt/nkf
P="$STAGE$PREFIX"
X="$P/bin/nkf"
DOC="$P/share/doc/nkf"
T=/build/tmp/nkf-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/nkf-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/nkf.psf $R/nkf.configure $R/nkf.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" CFLAGS="-O2 -Wall $CPP" LDFLAGS= nkf.o utf8tbl.o > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
"$CC" -o nkf nkf.o utf8tbl.o -L"$L" -lhpuxlibc
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp nkf "$P/bin/nkf"
chmod 755 "$P/bin/nkf"
cp nkf.1 "$P/share/man/man1/nkf.1"
chmod 644 "$P/share/man/man1/nkf.1"
sed -n "1,/misrepresented/p" nkf.c > "$DOC/COPYING"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$PERL" -I. test.pl "$X" > suite.out 2>&1 || { tail suite.out; echo "SMOKE FAIL: test.pl"; exit 1; }
if ! grep 'All tests are succeeded' suite.out; then grep -B1 'Fail' suite.out | head -n 20; tail -n 1 suite.out; echo "SMOKE FAIL: test.pl"; exit 1; fi
echo "ok: $(grep -c 'Ok$' suite.out) tests of the package"
printf '\346\274\242\345\255\227\n' > "$T/u"
"$X" -e "$T/u" > "$T/e"
eq "$("$PERL" -0777 -ne 'print unpack("H*", $_)' "$T/e")" "b4c1bbfa0a" "UTF-8 to EUC-JP"
eq "$("$X" -g "$T/e") $("$X" -g "$T/u")" "EUC-JP UTF-8" "finds out which it is (-g)"
rm -f "${T:?}/u" "${T:?}/e"
cat > "$DOC/README.hpux" << 'EOF'
nkf 2.1.5, converts Japanese text and finds out how it is coded, for HP-UX 11.11, built with GCC 9.5.0
by recipes/nkf/build.sh of the hpux-depots repository.

  nkf -g file                   says how it is coded
  nkf -w file                   to UTF-8; -e to EUC-JP, -s to Shift_JIS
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

cp "$R/nkf.psf" "$PSF"
for cs in nkf.configure nkf.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/nkf-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/nkf-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nkf-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nkf-build.status
trap - EXIT
