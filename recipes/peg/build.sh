#!/usr/bin/sh
# Peg/leg 0.1.19, makes parsers in C from a grammar (PEG),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1064 of docs/NEXT-100.md.
#
# Source: https://www.piumarta.com/software/peg/peg-0.1.19.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The examples of the package, each with its right answer, are its test.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/peg-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.1.19
TARSUM=0013dd83a6739778445a64bced3d74b9f50c07553f86ea43333ae5fab5c2bbb4
TARBALL=/sd/xfer/src/peg-0.1.19.tar.gz
SRC=/build/src/peg-0.1.19
STAGE=/build/pkg/peg-${VER}
DEPOT=/build/depots/peg-${VER}
PSF=/build/src/peg.psf
PREFIX=/opt/peg
P="$STAGE$PREFIX"
X="$P/bin/peg"
DOC="$P/share/doc/peg"
T=/build/tmp/peg-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/peg-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/peg.psf $R/peg.configure $R/peg.unconfigure $TOOLS/hpuxlibc.sh; do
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
# A parser called the result of a rule __, and the headers of HP-UX have a
# macro of that name in every declaration: a parser with an #include after its
# rules did not compile. It is yY now, and gone after the last action.
sed "s/ptr\[1\]= ptr\[0\]= '_';/ptr[0]= 'y', ptr[1]= 'Y';/" src/tree.c > new1.c
sed -e 's/"#define __ yy->__\\n"/"#define yY yy->__\\n"/' -e 's/^  fprintf(output, "#undef yypos\\n");$/  fprintf(output, "#undef yY\\n#undef yypos\\n");/' src/compile.c > new2.c
eq "$(diff src/tree.c new1.c | grep -c '^>') $(diff src/compile.c new2.c | grep -c '^>')" "1 2" "the name of a rule's result"
cat new1.c > src/tree.c
cat new2.c > src/compile.c

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" OFLAGS="-O2" XFLAGS="$CPP" peg.o leg.o tree.o compile.o > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
"$CC" -o peg peg.o tree.o compile.o -L"$L" -lhpuxlibc
"$CC" -o leg leg.o tree.o compile.o -L"$L" -lhpuxlibc
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp peg "$P/bin/peg"
chmod 755 "$P/bin/peg"
cp leg "$P/bin/leg"
chmod 755 "$P/bin/leg"
# The debugging data names the build directory.
/usr/ccs/bin/strip "$P/bin/peg" "$P/bin/leg"
cp src/peg.1 "$P/share/man/man1/peg.1"
chmod 644 "$P/share/man/man1/peg.1"
ln "$P/share/man/man1/peg.1" "$P/share/man/man1/leg.1"
cp LICENSE.txt "$DOC/"
chmod 644 "$DOC/LICENSE.txt"
cp README.txt "$DOC/"
chmod 644 "$DOC/README.txt"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" -C examples CC="$CC" CFLAGS="-O2" > suite.out 2>&1 || { tail -n 20 suite.out; echo "SMOKE FAIL: the examples"; exit 1; }
echo "ok: the 11 examples of the package"
cat > "$DOC/README.hpux" << 'EOF'
peg/leg 0.1.19, makes parsers in C from a grammar (PEG), for HP-UX 11.11, built with GCC 9.5.0
by recipes/peg/build.sh of the hpux-depots repository.

  leg -o calc.c calc.leg && gcc -o calc calc.c
  peg is the same with the plain syntax of the paper by Bryan Ford.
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/peg.psf" "$PSF"
for cs in peg.configure peg.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/peg-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/peg-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/peg-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/peg-build.status
trap - EXIT
