#!/usr/bin/sh
# LZO 2.10, a library that packs a little and very fast,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1016 of docs/NEXT-100.md.
#
# Source: https://www.oberhumer.com/opensource/lzo/download/lzo-2.10.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# A static library and its headers, for lzop and for other recipes. The check for
# printf formats looks at the objects of the library; the test programs, which
# print with HP's printf, are not in the depot.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lzo-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.10
TARSUM=c0f892943208266f9b6543b3ae308fab6284c5c90e627931446fb49b4221a072
TARBALL=/sd/xfer/src/lzo-2.10.tar.gz
SRC=/build/src/lzo-2.10
STAGE=/build/pkg/lzo-${VER}
DEPOT=/build/depots/lzo-${VER}
PSF=/build/src/lzo.psf
PREFIX=/opt/lzo
P="$STAGE$PREFIX"
X="$P/bin/lzo"
DOC="$P/share/doc/lzo"
T=/build/tmp/lzo-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/lzo.psf $R/lzo.configure $R/lzo.unconfigure ; do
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
cd "$SRC"
CPP=""
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --disable-shared --enable-static --disable-dependency-tracking --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="" LIBS="" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail install.out; exit 1; }
[ ! -f "$P/lib/liblzo2.la" ] || rm -f "$P/lib/liblzo2.la"
rmdir "$P/bin"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp doc/LZO.TXT "$DOC/"
chmod 644 "$DOC/LZO.TXT"
cp doc/LZO.FAQ "$DOC/"
chmod 644 "$DOC/LZO.FAQ"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" check > suite.out 2>&1 || { tail -n 30 suite.out; echo "SMOKE FAIL: make check"; exit 1; }
grep 'All checks passed' suite.out
for t in align chksum promote sizes; do ./tests/$t > suite-$t.out 2>&1 || { tail suite-$t.out; echo "SMOKE FAIL: tests/$t"; exit 1; }; done
./minilzo/testmini > suite-mini.out 2>&1
./lzotest/lzotest -mavail -n1 -q COPYING > suite-all.out 2>&1 || { tail suite-all.out; echo "SMOKE FAIL: lzotest"; exit 1; }
echo "ok: make check, tests/*, testmini, and lzotest with every method"
cat > "$DOC/README.hpux" << 'EOF'
LZO 2.10, a library that packs a little and very fast, for HP-UX 11.11, built with GCC 9.5.0
by recipes/lzo/build.sh of the hpux-depots repository.

  CPPFLAGS=-I/opt/lzo/include LDFLAGS=-L/opt/lzo/lib LIBS=-llzo2
EOF
chmod 644 "$DOC/README.hpux"

cd /build/tmp
rmdir "$T" || { ls -la "$T"; echo "SMOKE FAIL: something is left in $T"; exit 1; }
echo "== smoke test passed: $(date)"

# The gates of every depot, and the depot.
rc=0
# Only an archive, no program whose libraries could be looked at.
deps=
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-printf.sh -t "$SRC/src"
# The calls the gates look for in programs, looked for in the archive.
[ "$(/usr/bin/nm -p "$P"/lib/*.a 2> /dev/null | grep -c ' T ')" -gt 0 ] || { echo "nm lists nothing for $P/lib"; exit 1; }
if /usr/bin/nm -p "$P"/lib/*.a 2> /dev/null | grep -E ' U +_?(pread|pwrite|pstat_getproc|fnmatch|iconv|iconv_open)$'; then exit 1; fi
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/lzo.psf" "$PSF"
for cs in lzo.configure lzo.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lzo-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lzo-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lzo-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lzo-build.status
trap - EXIT
