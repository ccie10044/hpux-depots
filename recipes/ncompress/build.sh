#!/usr/bin/sh
# Ncompress 5.0, the compress of 1984, for .Z files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1014 of docs/NEXT-100.md.
#
# Source: https://github.com/vapier/ncompress/archive/refs/tags/v5.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The program is ncompress, so that HP's /usr/bin/compress stays the one that is
# found under its name. The tests of the package delete a directory recursively
# at their end; the checks below are this recipe's.
# With -b 9 the program of version 5.0 writes a file that nothing can read: the
# readers, HP's among them, go on to codes of ten bits there and it does not. The
# recipe makes ten bits the smallest size it writes.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ncompress-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=5.0
TARSUM=96ec931d06ab827fccad377839bfb91955274568392ddecf809e443443aead46
TARBALL=/sd/xfer/src/ncompress-v5.0.tar.gz
SRC=/build/src/ncompress-5.0
STAGE=/build/pkg/ncompress-${VER}
DEPOT=/build/depots/ncompress-${VER}
PSF=/build/src/ncompress.psf
PREFIX=/opt/ncompress
P="$STAGE$PREFIX"
X="$P/bin/ncompress"
DOC="$P/share/doc/ncompress"
T=/build/tmp/ncompress-smoke-check.$$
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ncompress.psf $R/ncompress.configure $R/ncompress.unconfigure ; do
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
: > Makefile
sed 's/if (maxbits < INIT_BITS).*maxbits = INIT_BITS;/if (maxbits <= INIT_BITS) maxbits = INIT_BITS + 1;/' compress.c > compress.new
eq "$(grep -c 'maxbits <= INIT_BITS) maxbits = INIT_BITS + 1;$' compress.new)" "1" "the smallest size of a code"
mv compress.new compress.c
# The printf of HP-UX 11.11 does not know %jd.
sed -e 's/%jd other links/%ld other links/' -e 's/(intmax_t)(infstat.st_nlink - 1)/(long)(infstat.st_nlink - 1)/' compress.c > compress.new
eq "$(grep -cE '%ld other links|\(long\)\(infstat' compress.new)" "2" "the number of links as a long"
mv compress.new compress.c

echo "== make: $(date)"
"$MAKE" -j1 -f Makefile.def CC="$CC" CFLAGS="-O2 -Wall -D_FILE_OFFSET_BITS=64 -DUTIME_H=1 -DLSTAT=1" -o Makefile compress > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp compress "$X"
chmod 755 "$X"
sed "s/^\.TH COMPRESS/.TH NCOMPRESS/" compress.1 > "$P/share/man/man1/ncompress.1"
chmod 644 "$P/share/man/man1/ncompress.1"
cp UNLICENSE "$DOC/"
chmod 644 "$DOC/UNLICENSE"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
for f in "$CC" compress.c /dev/null; do
  # 2: it became no smaller, as with an empty file.
  "$X" -c < "$f" > "$T/a.Z" || [ $? = 2 ]
  /usr/bin/uncompress -c < "$T/a.Z" | cmp - "$f"
  /usr/contrib/bin/gzip -dc "$T/a.Z" | cmp - "$f"
  /usr/bin/compress -c < "$f" > "$T/a.Z" || true
  "$X" -d -c < "$T/a.Z" | cmp - "$f"
  echo "ok: ncompress and compress of HP read each other: $f"
done
rm -f "${T:?}/a.Z"
cp compress.c "$T/f"
for b in 9 12 16; do
  "$X" -b $b "$T/f"
  /usr/bin/uncompress -c < "$T/f.Z" | cmp - compress.c
  [ ! -f "$T/f" ]
  "$X" -d "$T/f.Z"
  cmp "$T/f" compress.c
done
echo "ok: 9, 12 and 16 bits, in place"
printf '\037\235\220\377\377\377\377' > "$T/bad.Z"
rc=0
"$X" -d -c "$T/bad.Z" > /dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || { echo "SMOKE FAIL: a broken file passes"; exit 1; }
echo "ok: a broken file is refused"
rm -f "${T:?}/f" "${T:?}/bad.Z"
cat > "$DOC/README.hpux" << 'EOF'
ncompress 5.0, the compress of 1984, for .Z files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ncompress/build.sh of the hpux-depots repository.

  ncompress file                file.Z
  ncompress -d file.Z
  ncompress -r dir              every file in it

Files above 2 GB work. -b 9 writes codes of ten bits, as -b 10 does.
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

cp "$R/ncompress.psf" "$PSF"
for cs in ncompress.configure ncompress.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ncompress-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ncompress-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ncompress-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ncompress-build.status
trap - EXIT
