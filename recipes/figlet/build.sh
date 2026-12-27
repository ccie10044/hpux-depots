#!/usr/bin/sh
# Figlet 2.2.5, letters as big as a screen, made of letters,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1002 of docs/NEXT-100.md.
#
# Source: ftp://ftp.figlet.org/pub/figlet/program/unix/figlet-2.2.5.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# run-tests.sh is the test of the package: 26 comparisons, among them all fonts.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/figlet-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.2.5
TARSUM=bf88c40fd0f077dab2712f54f8d39ac952e4e9f2e1882f1195be9e5e4257417d
TARBALL=/sd/xfer/src/figlet-2.2.5.tar.gz
SRC=/build/src/figlet-2.2.5
STAGE=/build/pkg/figlet-${VER}
DEPOT=/build/depots/figlet-${VER}
PSF=/build/src/figlet.psf
PREFIX=/opt/figlet
P="$STAGE$PREFIX"
X="$P/bin/figlet"
DOC="$P/share/doc/figlet"
T=/build/tmp/figlet-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/figlet-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/figlet.psf $R/figlet.configure $R/figlet.unconfigure $TOOLS/hpuxlibc.sh; do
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
"$MAKE" -j1 CC="$CC" LD="$CC" CFLAGS="-O2 -Wall $CPP -include $L/include/sys/cdefs.h" LDFLAGS="-L$L" prefix="$PREFIX" MANDIR="$PREFIX/share/man" figlet.o zipio.o crc.o inflate.o utf8.o chkfont.o > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out
"$CC" -o figlet figlet.o zipio.o crc.o inflate.o utf8.o -L"$L" -lhpuxlibc
"$CC" -o chkfont chkfont.o -L"$L" -lhpuxlibc

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install CC="$CC" LD="$CC" DESTDIR="$STAGE" prefix="$PREFIX" MANDIR="$PREFIX/share/man" -o figlet -o chkfont > install.out 2>&1 || { tail install.out; exit 1; }
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp FAQ "$DOC/"
chmod 644 "$DOC/FAQ"
cp figfont.txt "$DOC/"
chmod 644 "$DOC/figfont.txt"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
# HP's mktemp has no -d of that kind; and one file and its directory are removed by name.
sed -e 's/X=`mktemp -d`;/X=.\/foo.d;mkdir \\$X;/' -e 's/rm -Rf \\$X/rm -f \\$X\/foo.flf;rmdir \\$X/' run-tests.sh > run-tests.here
eq "$(grep -c 'mkdir .*rmdir' run-tests.here) $(grep -c 'rm -R' run-tests.here || true)" "1 0" "the directory of test 020"
/usr/bin/sh ./run-tests.here fonts > suite.out 2>&1 || { grep -v 'pass$' suite.out | tail -n 30; echo "SMOKE FAIL: run-tests.sh"; exit 1; }
eq "$(grep -c 'pass$' suite.out)" "26" "the tests of the package"
eq "$("$X" -f small -d "$P/share/figlet" hp)" " _         
| |_  _ __ 
| ' \| '_ \\
|_||_| .__/
     |_|   " "two letters"
eq "$("$X" -I2)" "$PREFIX/share/figlet" "the directory of the fonts"
cat > "$DOC/README.hpux" << 'EOF'
figlet 2.2.5, letters as big as a screen, made of letters, for HP-UX 11.11, built with GCC 9.5.0
by recipes/figlet/build.sh of the hpux-depots repository.

  figlet `hostname`             for /etc/motd
  showfigfonts                  every font there is
  figlet -f slant text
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

cp "$R/figlet.psf" "$PSF"
for cs in figlet.configure figlet.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/figlet-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/figlet-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/figlet-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/figlet-build.status
trap - EXIT
