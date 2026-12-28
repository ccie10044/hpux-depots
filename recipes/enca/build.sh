#!/usr/bin/sh
# Enca 1.22, finds out how a text is coded, given its language, and converts it,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1035 of docs/NEXT-100.md.
#
# Source: https://github.com/Project-OSS-Revival/enca/releases/download/1.22/enca-1.22.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# libiconv is linked in for the conversion. "make check" runs, with bash, as its
# scripts are written for that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/enca-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.22
TARSUM=95a70dd21198e6427d77a1d79721f4f87dd8bd07fdefe71a2062c6f41eee39da
TARBALL=/sd/xfer/src/enca-1.22.tar.xz
SRC=/build/src/enca-1.22
STAGE=/build/pkg/enca-${VER}
DEPOT=/build/depots/enca-${VER}
PSF=/build/src/enca.psf
PREFIX=/opt/enca
P="$STAGE$PREFIX"
X="$P/bin/enca"
DOC="$P/share/doc/enca"
T=/build/tmp/enca-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/enca-hpuxlibc
IC=/opt/libiconv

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/enca.psf $R/enca.configure $R/enca.unconfigure $TOOLS/hpuxlibc.sh "$IC/lib/libiconv.a" /opt/bash/bin/bash; do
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
/opt/xz/bin/xz -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$IC/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-shared --without-librecode --with-libiconv-prefix="$IC" --disable-external CC_FOR_BUILD="$CC" LDFLAGS_FOR_BUILD="-L$L" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="$IC/lib/libiconv.a -lhpuxlibc" > configure.out 2>&1 ||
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
cp src/enca "$P/bin/enca"
chmod 755 "$P/bin/enca"
ln "$P/bin/enca" "$P/bin/enconv"
cp man/enca.1 "$P/share/man/man1/enca.1"
chmod 644 "$P/share/man/man1/enca.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp FAQ "$DOC/"
chmod 644 "$DOC/FAQ"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
PATH=/opt/bash/bin:$PATH "$MAKE" -C test check SHELL=/opt/bash/bin/bash SH_LOG_COMPILER=/opt/bash/bin/bash > suite.out 2>&1 || { grep -E '^FAIL' suite.out; echo "SMOKE FAIL: make check"; exit 1; }
grep -E '^# (TOTAL|PASS|SKIP|FAIL)|tests? (passed|were)' suite.out
eq "$("$X" -L ru -m test/ru-s.koi8r) $("$X" -L cs -m test/cs-s.cp1250)" "KOI8-R windows-1250" "names for mail (-m)"
cat > "$DOC/README.hpux" << 'EOF'
Enca 1.22, finds out how a text is coded, given its language, and converts it, for HP-UX 11.11, built with GCC 9.5.0
by recipes/enca/build.sh of the hpux-depots repository.

  enca -L russian file          the coding, in words; -m gives its name
  enconv -L polish -x UTF-8 file        converts the file in place

Languages: be bg cs et hr hu lt lv pl ru sk sl uk zh, or none.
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

cp "$R/enca.psf" "$PSF"
for cs in enca.configure enca.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/enca-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/enca-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/enca-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/enca-build.status
trap - EXIT
