#!/usr/bin/sh
# lzip 1.26 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: a compressor like xz,
# with the .lz format of GNU ed's and others' release archives. Runs as root
# on ama-hpux00.
#
# Source: https://download.savannah.gnu.org/releases/lzip/lzip-1.26.tar.gz
# The sha256 below is the one FreeBSD's distinfo of archivers/lzip has.
#
# It is C++; libstdc++ and libgcc go into the program. The package's own
# "make check" is not run: its script removes a directory tree. The test
# below uses the files that script uses, and compares what is written here
# with the checksums of the same version on Linux (x86-64).
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lzip-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.26
TARSUM=641cf30961525cbe3b340cc883436c8854e9f5032f459f444de4782b621e6572
TARBALL=/sd/xfer/src/lzip-1.26.tar.gz
SRC=/build/src/lzip-1.26
STAGE=/build/pkg/lzip-${VER}
DEPOT=/build/depots/lzip-${VER}
PSF=/build/src/lzip.psf
PREFIX=/opt/lzip
P="$STAGE$PREFIX"
X="$P/bin/lzip"
DOC="$P/share/doc/lzip"
T=/build/tmp/lzip-smoke-check.$$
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/lzip.psf $R/lzip.configure $R/lzip.unconfigure "$CXX"; do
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

echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" CXX="$CXX" CPPFLAGS="-D_FILE_OFFSET_BITS=64 -D_LARGEFILE_SOURCE" \
  CXXFLAGS="-O2 -Wall -W" LDFLAGS="-static-libstdc++ -static-libgcc" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/info" "$DOC"
cp lzip "$X"
chmod 755 "$X"
cp doc/lzip.1 "$P/share/man/man1/lzip.1"
cp doc/lzip.info "$P/share/info/lzip.info"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/lzip.1" "$P/share/info/lzip.info" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
S="$SRC/testsuite"
cd "$T"
"$X" --version > out
eq "$(head -n 1 out)" "lzip $VER" "--version"
"$X" -dc "$S/test.txt.lz" > out
cmp out "$S/test.txt"
"$X" -t "$S/test.txt.lz" "$S/fox.lz"
# Byte for byte what a little-endian 64-bit machine writes.
for w in "0 2591440986 8755" "1 2088781518 9056" "3 2655521758 7939" "6 1169809694 7341" "9 3612214797 7356"; do
  l=${w%% *}
  "$X" "-$l" -c "$S/test.txt" > c.lz
  eq "$(cksum < c.lz | awk '{ print $1, $2 }')" "${w#* }" "level $l, the same bytes as on Linux"
  "$X" -dc c.lz > out
  cmp out "$S/test.txt"
done
# Damaged files are refused with status 2 and the reason.
refuse() {
  rc=0
  "$X" -t "$S/$1" > out 2> err || rc=$?
  eq "$rc" "2" "status for $1"
  grep -F -e "$2" err > /dev/null || { cat err; echo "SMOKE FAIL: $1: not said: $2"; exit 1; }
}
refuse fox_bcrc.lz "CRC mismatch; stored EB50CC6B, computed EB50CC6A"
refuse fox_das46.lz "Data size mismatch; stored 46 (0x2E), computed 45 (0x2D)"
refuse fox_mes81.lz "Member size mismatch; stored 81 (0x51), computed 80 (0x50)"
refuse fox_de20.lz "Decoder error at pos 33"
refuse fox_v2.lz "Version 2 member format not supported."
eq "$("$X" -l "$S/test.txt.lz" | awk 'NR == 2 { print $1, $2, $3 }')" "36_301 7341 79.78%" "-l"
# Megabytes, from a pipe and in members of 100 KB; two files as one.
cat /usr/bin/vi /usr/bin/ksh /usr/lib/libc.sl > big
ls -l big
"$X" -6 < big > big1.lz
"$X" -d < big1.lz > out
cmp out big
"$X" -0 -b 100kB -c big > big2.lz
"$X" -t big2.lz
[ "$("$X" -lvv big2.lz | wc -l)" -gt 10 ] || { echo "SMOKE FAIL: -b made no members"; exit 1; }
cat big2.lz "$S/fox.lz" > two.lz
"$X" -dc two.lz > out
"$X" -dc "$S/fox.lz" > fox
cat big fox | cmp - out
# By name: mode and time are kept, the input goes unless -k is given.
cp "$S/test.txt" named.txt
chmod 640 named.txt
touch -m -t 200102030405 named.txt
"$X" named.txt
[ ! -f named.txt ] || { echo "SMOKE FAIL: the input is still there"; exit 1; }
eq "$(ls -l named.txt.lz | awk '{ print $1, $6, $7, $8 }')" "-rw-r----- Feb 3 2001" "mode and time of the output"
"$X" -d named.txt.lz
cmp named.txt "$S/test.txt"
# GNU tar finds it by name.
PATH="$P/bin:$PATH" "$GTAR" --lzip -cf t.tar.lz named.txt
eq "$(PATH="$P/bin:$PATH" "$GTAR" --lzip -tf t.tar.lz)" "named.txt" "tar --lzip"
for f in out err c.lz big big1.lz big2.lz two.lz fox named.txt t.tar.lz; do
  rm -f "${T:?}/$f"
done
cat > "$DOC/README.hpux" << EOF
lzip $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/lzip/build.sh of the
hpux-depots repository. libstdc++ is linked in.

  lzip file          file.lz takes the place of file (-k keeps it)
  lzip -d file.lz    gtar --lzip -xf archive.tar.lz

Files of 2 GB and more are read and written. Level -9 on a pipe asks for
several hundred MB of memory; the kernel's maxdsiz sets what a process may have.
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
# depot-printf.sh would report the "%zu" of two messages of libstdc++, which
# that library writes with code of its own. No object of lzip has a format
# this libc does not know.
seen=0
for o in "$SRC"/*.o; do
  seen=$((seen + 1))
  if strings -a -n 3 "$o" | grep -E '%[-+ #0-9.*]*[jtz][diouxX]|%[-+ #0-9.*]*lc'; then
    echo "FAIL: a C99 format in $o"
    exit 1
  fi
done
[ "$seen" -ge 8 ] || { echo "FAIL: only $seen objects looked at"; exit 1; }
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/lzip.psf" "$PSF"
for cs in lzip.configure lzip.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lzip-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lzip-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lzip-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lzip-build.status
trap - EXIT
