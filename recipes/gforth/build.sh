#!/usr/bin/sh
# Gforth 0.7.3, the Forth of the GNU project,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1071 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/gforth/gforth-0.7.3.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Calls of C functions from Forth (libcc) want a compiler at run time and are
# left out. So is the copying of native code into the dictionary (--dynamic): the
# data of a program lies in another space than its code here, and the copies jump
# back without changing it. Nor is there padding between the instructions of the
# second engine: GCC does not count it, and its short branches reach too far.
# The test is the package's own check.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/gforth-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.7.3
TARSUM=2f62f2233bf022c23d01c920b1556aa13eab168e3236b13352ac5e9f18542bb0
TARBALL=/sd/xfer/src/gforth-0.7.3.tar.gz
SRC=/build/src/gforth-0.7.3
STAGE=/build/pkg/gforth-${VER}
DEPOT=/build/depots/gforth-${VER}
PSF=/build/src/gforth.psf
PREFIX=/opt/gforth
P="$STAGE$PREFIX"
X="$P/bin/gforth"
DOC="$P/share/doc/gforth"
T=/build/tmp/gforth-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/gforth-hpuxlibc
# HP's shell finds an open quote in this configure.
BASH=/opt/bash/bin/bash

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/gforth.psf $R/gforth.configure $R/gforth.unconfigure $TOOLS/hpuxlibc.sh "$BASH" $R/gforth-cache.c; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -DNO_DYNAMIC"
# struct winsize is in termios.h here.
{ echo '#include <termios.h>'; cat engine/signals.c; } > new.c
cat new.c > engine/signals.c
cp $R/gforth-cache.c arch/hppa/cache.c
# The image keeps these two directories. It gets the installed ones.
sed -e '/^[^#]*gforthmi gforth.fi/s|includedir=`pwd`/include|includedir=$(includedir)|' -e '/^[^#]*gforthmi gforth.fi/s|libccdir=`pwd`/[^ ]*|libccdir=$(libccdir)|' Makefile.in > new.c
eq "$(grep -c 'includedir=$(includedir) .*libccdir=$(libccdir) ./gforthmi gforth.fi' new.c)" "1" "the directories in the image"
cat new.c > Makefile.in
echo "== configure: $(date)"
ac_cv_func_fnmatch_works=no skipcode=no CONFIG_SHELL="$BASH" "$BASH" ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --without-check CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lm -lhpuxlibc" > configure.out 2>&1 ||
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
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 30 install.out; exit 1; }
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" check > check.out 2>&1 || { tail -n 30 check.out; echo "SMOKE FAIL: make check"; exit 1; }
tail -n 3 check.out
eq "$(./gforth -e ': sq dup * ; 12 sq . 1 2 + . bye')" "144 3 " "a word"
eq "$(./gforth -e '1e 3e f/ f. bye')" "0.333333333333333 " "a number with a point"
cat > "$DOC/README.hpux" << 'EOF'
Gforth 0.7.3, the Forth of the GNU project, for HP-UX 11.11, built with GCC 9.5.0
by recipes/gforth/build.sh of the hpux-depots repository.

  gforth                        bye ends it
  gforth file.fs -e bye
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

cp "$R/gforth.psf" "$PSF"
for cs in gforth.configure gforth.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/gforth-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/gforth-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/gforth-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/gforth-build.status
trap - EXIT
