#!/usr/bin/sh
# GNU ddrescue 1.30, copies what can still be read from a failing disk,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1092 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/ddrescue/ddrescue-1.30.tar.lz
# The sha256 below is the one Homebrew's formula has.
#
# C++; libstdc++ is linked in. testsuite/check.sh deletes a directory
# recursively; the checks below use its files.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ddrescue-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.30
TARSUM=2264622d309d6c87a1cfc19148292b8859a688e9bc02d4702f5cd4f288745542
TARBALL=/sd/xfer/src/ddrescue-1.30.tar.lz
SRC=/build/src/ddrescue-1.30
STAGE=/build/pkg/ddrescue-${VER}
DEPOT=/build/depots/ddrescue-${VER}
PSF=/build/src/ddrescue.psf
PREFIX=/opt/ddrescue
P="$STAGE$PREFIX"
X="$P/bin/ddrescue"
DOC="$P/share/doc/ddrescue"
T=/build/tmp/ddrescue-smoke-check.$$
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ddrescue.psf $R/ddrescue.configure $R/ddrescue.unconfigure ; do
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
/opt/lzip/bin/lzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"
cd "$SRC"
CPP=""
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CXX="$CXX" CPPFLAGS="-D_FILE_OFFSET_BITS=64 -Dllabs=__builtin_llabs" CXXFLAGS="-O2 -Wall" LDFLAGS="-static-libstdc++ -static-libgcc" > configure.out 2>&1 || { cat configure.out; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp ddrescue "$P/bin/ddrescue"
chmod 755 "$P/bin/ddrescue"
cp ddrescuelog "$P/bin/ddrescuelog"
chmod 755 "$P/bin/ddrescuelog"
cp doc/ddrescue.1 "$P/share/man/man1/ddrescue.1"
chmod 644 "$P/share/man/man1/ddrescue.1"
cp doc/ddrescuelog.1 "$P/share/man/man1/ddrescuelog.1"
chmod 644 "$P/share/man/man1/ddrescuelog.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
D=$SRC/testsuite
cd "$T"
"$X" -q "$D/test.txt" out map
cmp "$D/test.txt" out
"$P/bin/ddrescuelog" -D map
echo "ok: a copy, and its map says it is complete"
rm -f out map
# Only the blocks that mapfile1 calls finished, then the rest.
"$X" -q -m "$D/mapfile1" "$D/test.txt" out
rc=0
cmp -s "$D/test.txt" out || rc=$?
[ "$rc" != 0 ]
"$X" -q "$D/test.txt" out
cmp "$D/test.txt" out
echo "ok: some blocks first, then all"
"$X" -q -i 1000 -s 500 -o 0 "$D/test.txt" part
"$PERL" -e 'open F, $ARGV[0]; seek F, 1000, 0; read F, $_, 500; print' "$D/test.txt" | cmp - part
echo "ok: a part (-i -s -o)"
eq "$("$P/bin/ddrescuelog" -t "$D/mapfile1" | grep -c -i 'finished')" "1" "ddrescuelog -t"
rm -f out part map
cd "$SRC"
cat > "$DOC/README.hpux" << 'EOF'
GNU ddrescue 1.30, copies what can still be read from a failing disk, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ddrescue/build.sh of the hpux-depots repository.

  ddrescue -n /dev/rdsk/c2t5d0 /backup/disk.img /backup/disk.map
  ddrescue -r3 /dev/rdsk/c2t5d0 /backup/disk.img /backup/disk.map

The first line takes what is easy, the second goes back for the bad places. The
map file lets it be stopped and started again. Use the raw device (rdsk).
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/ddrescue.psf" "$PSF"
for cs in ddrescue.configure ddrescue.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ddrescue-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ddrescue-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ddrescue-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ddrescue-build.status
trap - EXIT
