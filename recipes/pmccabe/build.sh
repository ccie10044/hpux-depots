#!/usr/bin/sh
# Pmccabe 2.9, counts how involved each C function is (McCabe),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1059 of docs/NEXT-100.md.
#
# Source: https://gitlab.com/pmccabe/pmccabe/-/archive/v2.9/pmccabe-v2.9.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# testsuite is the test of the package.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/pmccabe-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.9
TARSUM=8b0e207c171bb3c8b9dcc226b85a8a8f1f87c98cc8e71e760a99c3058042ec48
TARBALL=/sd/xfer/src/pmccabe-v2.9.tar.bz2
SRC=/build/src/pmccabe-v2.9
STAGE=/build/pkg/pmccabe-${VER}
DEPOT=/build/depots/pmccabe-${VER}
PSF=/build/src/pmccabe.psf
PREFIX=/opt/pmccabe
P="$STAGE$PREFIX"
X="$P/bin/pmccabe"
DOC="$P/share/doc/pmccabe"
T=/build/tmp/pmccabe-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/pmccabe-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/pmccabe.psf $R/pmccabe.configure $R/pmccabe.unconfigure $TOOLS/hpuxlibc.sh; do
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
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
# The program is linked without LDFLAGS and libraries.
sed 's/-o pmccabe $(PMOBJS)$/-o pmccabe $(PMOBJS) $(LDFLAGS) -lhpuxlibc/' Makefile > Makefile.new
eq "$(grep -c 'PMOBJS) $(LDFLAGS)' Makefile.new)" "1" "the rule for pmccabe"
mv Makefile.new Makefile

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" CFLAGS="-Wall -O2 $CPP" LDFLAGS="-L$L" LDLIBS=-lhpuxlibc pmccabe decomment vifn > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp pmccabe "$P/bin/pmccabe"
chmod 755 "$P/bin/pmccabe"
cp decomment "$P/bin/decomment"
chmod 755 "$P/bin/decomment"
cp vifn "$P/bin/vifn"
chmod 755 "$P/bin/vifn"
cp codechanges "$P/bin/codechanges"
chmod 755 "$P/bin/codechanges"
cp pmccabe.1 "$P/share/man/man1/pmccabe.1"
chmod 644 "$P/share/man/man1/pmccabe.1"
cp decomment.1 "$P/share/man/man1/decomment.1"
chmod 644 "$P/share/man/man1/decomment.1"
cp vifn.1 "$P/share/man/man1/vifn.1"
chmod 644 "$P/share/man/man1/vifn.1"
cp codechanges.1 "$P/share/man/man1/codechanges.1"
chmod 644 "$P/share/man/man1/codechanges.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
(cd tests && PMCCABE="$X" /usr/bin/sh ./testsuite) > suite.out 2>&1 || { grep FAIL suite.out | head -n 20; echo "SMOKE FAIL: testsuite"; exit 1; }
eq "$(grep -c FAIL suite.out || true)" "0" "29 files, three ways each"
eq "$("$X" pmccabe.c | wc -l | tr -d ' ')" "$(grep -c '^[a-z_]*(.*)$' pmccabe.c)" "one line for each function of its own source"
cat > "$DOC/README.hpux" << 'EOF'
pmccabe 2.9, counts how involved each C function is (McCabe), for HP-UX 11.11, built with GCC 9.5.0
by recipes/pmccabe/build.sh of the hpux-depots repository.

  pmccabe *.c | sort -nr | head     the ten most involved functions
  pmccabe -v *.c                    with a line that names the columns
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

cp "$R/pmccabe.psf" "$PSF"
for cs in pmccabe.configure pmccabe.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/pmccabe-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/pmccabe-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/pmccabe-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/pmccabe-build.status
trap - EXIT
