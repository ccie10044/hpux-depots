#!/usr/bin/sh
# Splint 3.1.2, looks for mistakes in C programs (lint),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1057 of docs/NEXT-100.md.
#
# Source: https://splint.org/downloads/splint-3.1.2.src.tgz
# The sha256 below is the one Homebrew's formula has.
#
# "make -C test fulltest" is the test of the package.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/splint-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.1.2
TARSUM=c78db643df663313e3fa9d565118391825dd937617819c6efc7966cdf444fb0a
TARBALL=/sd/xfer/src/splint-3.1.2.src.tgz
SRC=/build/src/splint-3.1.2
STAGE=/build/pkg/splint-${VER}
DEPOT=/build/depots/splint-${VER}
PSF=/build/src/splint.psf
PREFIX=/opt/splint
P="$STAGE$PREFIX"
X="$P/bin/splint"
DOC="$P/share/doc/splint"
T=/build/tmp/splint-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/splint-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/splint.psf $R/splint.configure $R/splint.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=32"
# __pid_t is a name of glibc.
sed 's/__pid_t pid = getpid/pid_t pid = getpid/' src/osd.c > new.c
eq "$(grep -c '^  pid_t pid = getpid' new.c)" "1" "pid_t in src/osd.c"
cat new.c > src/osd.c
# The program looked for its library in the build directory too.
sed -e 's,$PATH_SEPARATOR`pwd`/lib,,' -e 's,$PATH_SEPARATOR`pwd`/imports,,' configure > new.sh
eq "$(grep -c '`pwd`/[li]' new.sh || true) $(diff configure new.sh | grep -c '^>')" "0 2" "the build directory in the search path"
cat new.sh > configure
echo "== configure: $(date)"
LEX=/opt/flex/bin/flex /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --datadir="$PREFIX/share" CC="$CC" CFLAGS="-O2 -std=gnu89 -fcommon" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/splint "$P/bin/splint"
chmod 755 "$P/bin/splint"
/usr/ccs/bin/strip "$P/bin/splint"
cp doc/splint.1 "$P/share/man/man1/splint.1"
chmod 644 "$P/share/man/man1/splint.1"
mkdir -p "$P/share/splint/lib" "$P/share/splint/imports"
cp lib/*.lcd lib/*.lcs lib/*.lcl lib/*.syms lib/*.h lib/*.lci lib/*.lsi lib/*.mts lib/*.xh "$P/share/splint/lib/" 2> /dev/null || true
cp imports/*.lcl imports/*.lcs "$P/share/splint/imports/" 2> /dev/null || true
[ -f "$P/share/splint/lib/standard.lcd" ]
chmod 644 "$P"/share/splint/*/*
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
# The library of a test comes first, and make under its short name, which the
# suite leaves out of what it compares.
export LARCH_PATH=".:$P/share/splint/lib" LCLIMPORTDIR="$P/share/splint/imports"
PATH=${MAKE%/*}:$PATH make -C test fulltest DIFF=/opt/diffutils/bin/diff GREP=/opt/ggrep/bin/grep > suite.out 2>&1 || true
n=$(grep -c '^Checking ' suite.out)
bad=$(grep -c 'FAIL \*\*\*' suite.out || true)
[ "$bad" = 0 ] || /opt/ggrep/bin/grep -B12 'FAIL \*\*\*' suite.out | head -n 60
eq "$bad of $n" "0 of $n" "make fulltest"
printf '#include <stdlib.h>\nint main(void) { char *p = malloc(4); *p = 1; return 0; }\n' > "$T/a.c"
rc=0
"$X" "$T/a.c" > "$T/out" 2>&1 || rc=$?
grep 'possibly null pointer' "$T/out" > /dev/null || { cat "$T/out"; echo "SMOKE FAIL: a malloc() whose result nobody looked at"; exit 1; }
eq "$rc" "1" "it finds a malloc() whose result nobody looked at"
unset LARCH_PATH LCLIMPORTDIR
rm -f "${T:?}/a.c" "${T:?}/out"
cat > "$DOC/README.hpux" << 'EOF'
Splint 3.1.2, looks for mistakes in C programs (lint), for HP-UX 11.11, built with GCC 9.5.0
by recipes/splint/build.sh of the hpux-depots repository.

  splint +posixlib file.c
  splint -weak file.c           fewer complaints

It knows the library of ANSI C and POSIX from its own descriptions, so the
headers of HP-UX are not read for those.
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
sh $TOOLS/depot-printf.sh -t "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/splint.psf" "$PSF"
for cs in splint.configure splint.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/splint-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/splint-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/splint-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/splint-build.status
trap - EXIT
