#!/usr/bin/sh
# Ragel 6.11, state machines from regular expressions, for C and others,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1046 of docs/NEXT-100.md.
#
# Source: https://www.colm.net/files/ragel/ragel-6.11.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# C++; libstdc++ is linked in. suite.sh runs the C and C++ tests of the package.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ragel-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=6.11
TARSUM=47653e376554adbb617d2f1da15394b6a163264e2410c2bff3581347a14890e3
TARBALL=/sd/xfer/src/ragel-6.11.tar.gz
SRC=/build/src/ragel-6.11
STAGE=/build/pkg/ragel-${VER}
DEPOT=/build/depots/ragel-${VER}
PSF=/build/src/ragel.psf
PREFIX=/opt/ragel
P="$STAGE$PREFIX"
X="$P/bin/ragel"
DOC="$P/share/doc/ragel"
T=/build/tmp/ragel-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
CXX=/opt/gcc95/bin/g++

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ragel.psf $R/ragel.configure $R/ragel.unconfigure $R/ragel-suite.sh; do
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
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CXX="$CXX" CXXFLAGS="-O2" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-static-libstdc++ -static-libgcc" LIBS="" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 SUBDIRS="aapl ragel" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp ragel/ragel "$P/bin/ragel"
chmod 755 "$P/bin/ragel"
cp doc/ragel.1 "$P/share/man/man1/ragel.1"
chmod 644 "$P/share/man/man1/ragel.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp CREDITS "$DOC/"
chmod 644 "$DOC/CREDITS"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
/usr/bin/sh $R/ragel-suite.sh "$X" "$SRC/test" "$CC" "$CXX"
cat > "$DOC/README.hpux" << 'EOF'
Ragel 6.11, state machines from regular expressions, for C and others, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ragel/build.sh of the hpux-depots repository.

  ragel -G2 -o parser.c parser.rl       as C code, the quick form
  ragel -Vp parser.rl > parser.dot      a drawing for Graphviz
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
sh $TOOLS/depot-printf.sh -o "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/ragel.psf" "$PSF"
for cs in ragel.configure ragel.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ragel-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ragel-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ragel-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ragel-build.status
trap - EXIT
