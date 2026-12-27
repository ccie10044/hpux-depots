#!/usr/bin/sh
# Bbe 0.2.2, sed for binary files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1032 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/bbe-/bbe/0.2.2/bbe-0.2.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The checks are this recipe's: the package has none.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/bbe-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.2.2
TARSUM=baaeaf5775a6d9bceb594ea100c8f45a677a0a7d07529fa573ba0842226edddb
TARBALL=/sd/xfer/src/bbe-0.2.2.tar.gz
SRC=/build/src/bbe-0.2.2
STAGE=/build/pkg/bbe-${VER}
DEPOT=/build/depots/bbe-${VER}
PSF=/build/src/bbe.psf
PREFIX=/opt/bbe
P="$STAGE$PREFIX"
X="$P/bin/bbe"
DOC="$P/share/doc/bbe"
T=/build/tmp/bbe-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/bbe-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/bbe.psf $R/bbe.configure $R/bbe.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 -C src > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/bbe "$P/bin/bbe"
chmod 755 "$P/bin/bbe"
cp doc/bbe.1 "$P/share/man/man1/bbe.1"
chmod 644 "$P/share/man/man1/bbe.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp doc/bbe.html "$DOC/"
chmod 644 "$DOC/bbe.html"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
# HP's od writes a byte below 16 with one digit.
hex() { "$PERL" -0777 -ne 'print unpack("H*", $_)'; }
eq "$(printf 'abcabc' | "$X" -e 's/b/\x00\xff/' | hex)" "6100ff636100ff63" "s with bytes"
eq "$(printf 'abc' | "$X" -e 'y/ab/\x01\x02/' | hex)" "010263" "y"
eq "$(printf '0123456789abcdef' | "$X" -b ':4' -e 'r 1 XY' )" "0XY34XY78XYbcXYf" "in blocks of 4 (r)"
eq "$(printf 'xx<ab>yy<cd>' | "$X" -s -b '/</:/>/' -e 'd 0 1')" "ab>cd>" "blocks between two patterns, only those (-s)"
cp "$CC" "$T/a"
"$X" -e 's/x/x/' "$T/a" | cmp - "$CC"
echo "ok: a program of $(wc -c < "$CC" | tr -d ' ') bytes goes through as it is"
rm -f "${T:?}/a"
cat > "$DOC/README.hpux" << 'EOF'
bbe 0.2.2, sed for binary files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/bbe/build.sh of the hpux-depots repository.

  bbe -e 's/\x0d\x0a/\x0a/' in > out
  bbe -b ':512' -e 'r 510 \x55\xaa' in       in every block of 512 bytes
  bbe -s -b '/\x7fELF/:16' -e 'p H' file     shows only these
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

cp "$R/bbe.psf" "$PSF"
for cs in bbe.configure bbe.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/bbe-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/bbe-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/bbe-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/bbe-build.status
trap - EXIT
