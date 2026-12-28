#!/usr/bin/sh
# Fdupes 2.5.2, finds files that are the same, and deletes them if asked to,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1006 of docs/NEXT-100.md.
#
# Source: https://github.com/adrianlopezroche/fdupes/releases/download/v2.5.2/fdupes-2.5.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Without the full-screen mode and without the database of sums (SQLite has no
# library in its depot here). What it deletes it asks for first, line by line.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/fdupes-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.5.2
TARSUM=6348b11315381125360a8b9d212926de696142066bd1ddd3fd88cd080d13a18f
TARBALL=/sd/xfer/src/fdupes-2.5.2.tar.gz
SRC=/build/src/fdupes-2.5.2
STAGE=/build/pkg/fdupes-${VER}
DEPOT=/build/depots/fdupes-${VER}
PSF=/build/src/fdupes.psf
PREFIX=/opt/fdupes
P="$STAGE$PREFIX"
X="$P/bin/fdupes"
DOC="$P/share/doc/fdupes"
T=/build/tmp/fdupes-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/fdupes-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/fdupes.psf $R/fdupes.configure $R/fdupes.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$SRC/md5"
# HP-UX has no <endian.h>. PA-RISC is big-endian.
cat > md5/endian.h << 'EOF'
#define __LITTLE_ENDIAN 1234
#define __BIG_ENDIAN 4321
#define __BYTE_ORDER __BIG_ENDIAN
EOF
# It takes the characters from the environment and nothing else.
eq "$(grep 'setlocale(' fdupes.c | tr -d ' ')" 'setlocale(LC_CTYPE,"");' "file name patterns in the C locale"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --without-ncurses --without-sqlite --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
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
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail install.out; exit 1; }
sed -n "1,/^SOFTWARE/p" fdupes.c > "$DOC/COPYING"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir "$T/d" "$T/d/e"
cd "$T/d"
echo same > a; echo same > b; echo same > e/c
echo sama > f; : > z1; : > z2; ln -s a l
eq "$("$X" -n . | sort | tr '\n' ' ')" " ./a ./b " "two the same"
eq "$("$X" -r -n -1 . | tr ' ' '\n' | sort | tr '\n' ' ')" " ./a ./b ./e/c " "in directories too (-r)"
eq "$("$X" -q . | grep -c z)" "2" "empty files"
eq "$("$X" -m -n . | grep duplicate)" "1 duplicate files (in 1 sets), occupying 5 bytes." "a summary"
# With -N it keeps the first of each set and asks nothing; to ask it needs a terminal.
"$X" -d -N -n -o name . > "$T/out"
eq "$(ls | tr '\n' ' ')" "a e f l z1 z2 " "deletes the one not kept"
rm -f a f z1 z2 l e/c
"$PERL" -e 'for (1, 2) { open F, ">", $ARGV[0] . $_ or die; print F $_; seek F, 2.2e9, 0; print F "x"; close F or die }' "$T/d/big"
# They differ in the first byte: to compare them to the end takes minutes here.
"$X" -n . > "$T/out" 2> "$T/err"
eq "$(wc -c < "$T/out" | tr -d ' ') $("$PERL" -0777 -ne 'print m{\[0/2\]} ? 1 : 0, /error/ ? 1 : 0' "$T/err")" "0 10" "files above 2 GB are opened and read"
rm -f big1 big2
for f in mb mba x; do echo same > $f; done
for l in C en_US.iso88591 en_US.utf8; do
  eq "$(LC_ALL=$l "$X" -n -e 'mb?' . | sort | tr '\n' ' ')" " ./mb ./x " "a pattern in $l"
done
rm -f mb mba x
cd "$SRC"
rmdir "$T/d/e" "$T/d"
rm -f "${T:?}/out" "${T:?}/err"
cat > "$DOC/README.hpux" << 'EOF'
fdupes 2.5.2, finds files that are the same, and deletes them if asked to, for HP-UX 11.11, built with GCC 9.5.0
by recipes/fdupes/build.sh of the hpux-depots repository.

  fdupes -r -n dir              what is there twice, without empty files
  fdupes -r -m dir              how much room that takes
  fdupes -r -d dir              asks for each set which file to keep

-N with -d keeps the first of each set and asks nothing: look at the list
without -d before.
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
# depot-fnmatch.sh would list the program. Its one call is made in the C locale,
# and the test above tries a pattern in three locales.
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/fdupes.psf" "$PSF"
for cs in fdupes.configure fdupes.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/fdupes-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/fdupes-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/fdupes-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/fdupes-build.status
trap - EXIT
