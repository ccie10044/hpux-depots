#!/usr/bin/sh
# Duff 0.5.2, lists files that are the same,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1007 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/duff/duff/0.5.2/duff-0.5.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The checks are this recipe's: the package has none.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/duff-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.5.2
TARSUM=15b721f7e0ea43eba3fd6afb41dbd1be63c678952bf3d80350130a0e710c542e
TARBALL=/sd/xfer/src/duff-0.5.2.tar.gz
SRC=/build/src/duff-0.5.2
STAGE=/build/pkg/duff-${VER}
DEPOT=/build/depots/duff-${VER}
PSF=/build/src/duff.psf
PREFIX=/opt/duff
P="$STAGE$PREFIX"
X="$P/bin/duff"
DOC="$P/share/doc/duff"
T=/build/tmp/duff-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/duff-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/duff.psf $R/duff.configure $R/duff.unconfigure $TOOLS/hpuxlibc.sh; do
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
/usr/bin/sh ./configure --prefix="$PREFIX" --disable-nls --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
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
cp src/duff "$P/bin/duff"
chmod 755 "$P/bin/duff"
cp man/duff.1 "$P/share/man/man1/duff.1"
chmod 644 "$P/share/man/man1/duff.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp join-duplicates.sh "$DOC/"
chmod 644 "$DOC/join-duplicates.sh"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir "$T/d" "$T/d/e"
cd "$T/d"
echo same > a; echo same > b; echo same > e/c; echo sama > f; : > z1; : > z2
eq "$("$X" -f '' a b f | sort | tr '\n' ' ')" "a b " "two the same"
eq "$("$X" -t -f '' a b f | sort | tr '\n' ' ')" "a b " "two the same, byte by byte (-t)"
eq "$("$X" -r -z -f '%n' . | sort | tr '\n' ' ')" "./a ./b ./e/c 3 " "in directories too (-r), without empty ones (-z)"
want=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new($ARGV[0])->addfile("a", "b")->hexdigest' 1)
eq "$("$X" -f '%d' a b | sed 1q)" "$want" "SHA-1"
for n in 256 384 512; do
  want=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new($ARGV[0])->addfile("a", "b")->hexdigest' $n)
  eq "$("$X" -d sha$n -f '%d' a b | sed 1q)" "$want" "SHA-$n"
done
rm -f a b f z1 z2 e/c
cd "$SRC"
rmdir "$T/d/e" "$T/d"
cat > "$DOC/README.hpux" << 'EOF'
duff 0.5.2, lists files that are the same, for HP-UX 11.11, built with GCC 9.5.0
by recipes/duff/build.sh of the hpux-depots repository.

  duff -r dir                   what is there twice
  duff -r -e -0 dir | xargs -0  all but one of each set, for another program

It deletes nothing.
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

cp "$R/duff.psf" "$PSF"
for cs in duff.configure duff.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/duff-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/duff-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/duff-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/duff-build.status
trap - EXIT
