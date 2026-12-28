#!/usr/bin/sh
# RHash 1.4.7, about 30 kinds of checksums, and it checks them,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1013 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/rhash/rhash/1.4.7/rhash-1.4.7-src.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its test of the library runs here; tests/test_rhash.sh deletes a directory
# recursively and does not. The checks below take its place. Its configure pipes
# lines without an end through sed, of which HP's prints nothing: GNU sed is first
# in its PATH.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/rhash-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.4.7
TARSUM=fd0c9a540a542dfbdd3474edc2e15f4f77bc91db778e2581f6a2a80f1f5c82c6
TARBALL=/sd/xfer/src/rhash-1.4.7-src.tar.gz
SRC=/build/src/RHash-1.4.7
STAGE=/build/pkg/rhash-${VER}
DEPOT=/build/depots/rhash-${VER}
PSF=/build/src/rhash.psf
PREFIX=/opt/rhash
P="$STAGE$PREFIX"
X="$P/bin/rhash"
DOC="$P/share/doc/rhash"
T=/build/tmp/rhash-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/rhash-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/rhash.psf $R/rhash.configure $R/rhash.unconfigure $TOOLS/hpuxlibc.sh /opt/gsed/bin/sed; do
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
echo "== configure: $(date)"
PATH=/opt/gsed/bin:$PATH /usr/bin/sh ./configure --cc="$CC" --prefix="$PREFIX" --sysconfdir="$PREFIX/etc" --mandir="$PREFIX/share/man" --disable-gettext \
  --disable-openssl --enable-static=librhash --disable-lib-shared --enable-lib-static --disable-symlinks --extra-cflags="-O2 $CPP" --extra-ldflags="-L$L -lhpuxlibc" > configure.out 2>&1 || { tail -n 20 configure.out; exit 1; }
eq "$(grep -c '^LDFLAGS = .*ADDLDFLAGS' config.mak)" "1" "the libraries in config.mak"

echo "== make: $(date)"
"$MAKE" -j1 rhash > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp rhash "$P/bin/rhash"
chmod 755 "$P/bin/rhash"
cp dist/rhash.1 "$P/share/man/man1/rhash.1"
chmod 644 "$P/share/man/man1/rhash.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" test-lib-static > suite.out 2>&1 || { tail -n 20 suite.out; echo "SMOKE FAIL: the test of the library"; exit 1; }
echo "ok: the test of the library"
printf abc > "$T/a"
eq "$("$X" --simple --sha3-256 "$T/a" | cut -d' ' -f1)" "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532" "SHA3-256 of abc"
eq "$("$X" --simple --blake3 "$T/a" | cut -d' ' -f1)" "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85" "BLAKE3 of abc"
for n in 1 224 256 384 512; do
  eq "$("$X" --simple --sha$n "$CC" | cut -d' ' -f1)" "$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new($ARGV[0])->addfile($ARGV[1], "b")->hexdigest' $n "$CC")" "SHA-$n of a file, as Perl has it"
done
cd "$T"
cp a b
"$X" --sfv --crc32 a b > all.sfv
"$X" --bsd --sha256 a b > all.sha
"$X" -c all.sfv all.sha > out
eq "$(grep -c '^[ab]  *OK *$' out)" "4" "checks its own files"
echo x >> b
rc=0
"$X" -c all.sha > out 2>&1 || rc=$?
eq "$rc" "1" "a changed file is found"
rm -f a b out all.sfv all.sha
cd "$SRC"
cat > "$DOC/README.hpux" << 'EOF'
RHash 1.4.7, about 30 kinds of checksums, and it checks them, for HP-UX 11.11, built with GCC 9.5.0
by recipes/rhash/build.sh of the hpux-depots repository.

  rhash --sha256 file           also --sha3-256, --blake3, --md5, --tth, ...
  rhash -r --sfv dir > dir.sfv
  rhash -c dir.sfv              0 if all are right
  rhash --list-hashes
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

cp "$R/rhash.psf" "$PSF"
for cs in rhash.configure rhash.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/rhash-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/rhash-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/rhash-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/rhash-build.status
trap - EXIT
