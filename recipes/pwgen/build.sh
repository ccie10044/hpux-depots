#!/usr/bin/sh
# Pwgen 2.08, makes passwords that can be remembered, or random ones,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1000 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/pwgen/pwgen/2.08/pwgen-2.08.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# pwgen reads /dev/urandom, which this system has not. randnum.c is replaced by
# arc4random_uniform() of tools/hpuxlibc.c, which takes one key of 32 bytes from
# prngd for the whole run and has no weaker source to fall back to.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/pwgen-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.08
TARSUM=dab03dd30ad5a58e578c5581241a6e87e184a18eb2c3b2e0fffa8a9cf105c97b
TARBALL=/sd/xfer/src/pwgen-2.08.tar.gz
SRC=/build/src/pwgen-2.08
STAGE=/build/pkg/pwgen-${VER}
DEPOT=/build/depots/pwgen-${VER}
PSF=/build/src/pwgen.psf
PREFIX=/opt/pwgen
P="$STAGE$PREFIX"
X="$P/bin/pwgen"
DOC="$P/share/doc/pwgen"
T=/build/tmp/pwgen-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/pwgen-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/pwgen.psf $R/pwgen.configure $R/pwgen.unconfigure $TOOLS/hpuxlibc.sh; do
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
cp randnum.c randnum.c.orig
cat > randnum.c << 'EOF'
/* From prngd, through arc4random() of tools/hpuxlibc.c. */
#include <stdlib.h>
#include "pwgen.h"
int pw_random_number(int max_num)
{
	return arc4random_uniform(max_num);
}
EOF
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
# Its rule for the program has no $(LIBS).
eq "$(grep -c -e '-o pwgen $(OBJS)$' Makefile)" "1" "the rule for the program"
sed 's/-o pwgen $(OBJS)$/-o pwgen $(OBJS) $(LIBS)/' Makefile > Makefile.new
mv Makefile.new Makefile

echo "== make: $(date)"
"$MAKE" -j1 LIBS=-lhpuxlibc LDFLAGS="-L$L" CC="$CC $CPP" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install DESTDIR="$STAGE" INSTALL_PROGRAM="$SRC/install-sh -c -m 755" INSTALL_DATA="$SRC/install-sh -c -m 644" > install.out 2>&1 || { tail install.out; exit 1; }
cp debian/copyright "$DOC/COPYING"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" -s -1 20 2000 > "$T/a"
eq "$(sort -u "$T/a" | grep -c '^[A-Za-z0-9][A-Za-z0-9]*$')" "2000" "2000 random passwords, all different"
eq "$(awk 'length($0) != 20' "$T/a" | wc -l | tr -d ' ')" "0" "20 characters each"
"$X" -1 -cn 8 500 > "$T/a"
eq "$(grep '[A-Z]' "$T/a" | grep -c '[0-9]')" "500" "a capital letter and a digit in each"
eq "$("$X" -y -s -1 12 200 | grep -c '[^A-Za-z0-9]')" "200" "a symbol in each"
eq "$("$X" -0 -A -B -v -s -1 30 300 | grep -c '[0-9A-ZaeiouyAEIOUY]')" "0" "without digits, capitals, vowels"
echo seed > "$T/f"
eq "$("$X" -H "$T/f#host" -1 10 3)" "$("$X" -H "$T/f#host" -1 10 3)" "the same from a file and a word (-H)"
rm -f "${T:?}/a" "${T:?}/f"
cat > "$DOC/README.hpux" << 'EOF'
pwgen 2.08, makes passwords that can be remembered, or random ones, for HP-UX 11.11, built with GCC 9.5.0
by recipes/pwgen/build.sh of the hpux-depots repository.

  pwgen                         a screen of passwords that can be said aloud
  pwgen -s -1 20                one, 20 random letters and digits
  pwgen -s -y -1 16 5           five, with symbols

The random numbers come from prngd (/var/run/egd-pool), and from nowhere else:
if prngd does not run, pwgen says so and stops.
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

cp "$R/pwgen.psf" "$PSF"
for cs in pwgen.configure pwgen.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/pwgen-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/pwgen-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/pwgen-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/pwgen-build.status
trap - EXIT
