#!/usr/bin/sh
# GNU units 2.27 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: converts between
# some thousands of units. Runs as root on ama-hpux00.
#
# Source: https://ftp.gnu.org/gnu/units/units-2.27.tar.gz
# The sha256 below is the one FreeBSD's distinfo of math/units has.
#
# GNU readline 8.3 and ncurses 6.6 are linked in, for editing and for the
# completion of names. units_cur, a Python script that fetches the rates of
# exchange from the network, is not in the depot, and "make check" is not run
# because it calls that script; its one test is below. The rates are those of
# the archive.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/units-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.27
TARSUM=e1bbdb09672e7c08eee986749e7a1629eb84a6bdf41f5a2a79d6804444abbe10
TARBALL=/sd/xfer/src/units-2.27.tar.gz
SRC=/build/src/units-2.27
STAGE=/build/pkg/units-${VER}
DEPOT=/build/depots/units-${VER}
PSF=/build/src/units.psf
PREFIX=/opt/units
P="$STAGE$PREFIX"
X="$P/bin/units"
DOC="$P/share/doc/units"
T=/build/tmp/units-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/units-hpuxc99
RL=/build/pkg/readline-8.3/opt/readline
[ -f "$RL/lib/libreadline.a" ] || RL=/opt/readline
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/units.psf $R/units.configure $R/units.unconfigure $TOOLS/hpuxlibc.sh "$RL/lib/libreadline.a" "$NC/lib/libncursesw.a" "$TM" $R/units-tty.sh; do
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
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxlibc.sh "$C99" "$CC"
cd "$SRC"
cp units.c units.c.orig
sed 's|DEFAULTPAGER "/usr/bin/pager"|DEFAULTPAGER "/usr/bin/more"|' units.c.orig > units.c
eq "$(grep -c 'DEFAULTPAGER "/usr/bin/more"' units.c)" "1" "the pager"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --sharedstatedir="$PREFIX/share" ac_cv_path_PYTHON=no CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="-include $C99/hpuxc99.h -I$C99/include -I$RL/include" LDFLAGS="-L$C99 -L$RL/lib" \
  LIBS="$NC/lib/libncursesw.a -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'readline|UTF-8|isfinite|TIOCGWINSZ' configure.out
grep -e '-DREADLINE' Makefile > /dev/null || { echo "FAIL: no readline"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 units units.1 > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

D="$P/share/units"
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/info" "$DOC" "$D"
cp units "$X"
chmod 755 "$X"
# Five characters that HP's nroff has not; "\[sqrtex]" and "\[hbar]" only for troff.
sed -e '/^\.if t .*\\\[sqrtex\]/d' -e '/^\.if t \\\[hbar\]/d' -e 's/\\\[u00E8\]/e/' -e 's/\\\[u00BD\]/-1\/2/' \
  -e 's/(\\(oq\\f(CW\\\[u00F7\]\\fR\\(cq; U+00F7)/(U+00F7)/' units.1 > "$P/share/man/man1/units.1"
eq "$(grep -E -c '\\\[(sqrtex|hbar|u00..)\]' "$P/share/man/man1/units.1" || true)" "0" "characters HP's nroff has not"
cp units.info "$P/share/info/units.info"
cp definitions.units elements.units currency.units crypto.units metal_prices.units cpi.units locale_map.txt "$D/"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/units.1" "$P/share/info/units.info" "$DOC/COPYING" "$D"/*
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
# The program looks under /opt/units, which is not there yet.
UNITSFILE="$D/definitions.units"
UNITSLOCALEMAP="$D/locale_map.txt"
export UNITSFILE UNITSLOCALEMAP
"$X" --version > "$T/out" 2>&1 || true
grep "GNU Units version $VER" "$T/out" > /dev/null || { cat "$T/out"; echo "SMOKE FAIL: --version"; exit 1; }
echo "ok: --version"
eq "$("$X" '(((square(kiloinch)+2.84m2) /0.5) meters^2)^(1|4)' m | sed -n 's/	\* //p')" "6" "the test of the package"
eq "$("$X" -t '1 mile' km)" "1.609344" "a mile"
eq "$("$X" -t 'tempF(72)' tempC)" "22.222222" "degrees"
eq "$("$X" -t '2.5 hours' 'hr;min')" "2;30" "hours and minutes"
eq "$("$X" -t '10 Gbit/s' 'GB/min')" "75" "a line rate"
eq "$("$X" -o '%.15g' -t c 'm/s')" "299792458" "the speed of light"
rc=0
"$X" '1 mile' kg > "$T/out" 2>&1 || rc=$?
eq "$rc $(grep -c 'conformability error' "$T/out")" "1 1" "miles in kilograms"
rm -f "${T:?}/out"
# Every definition of the files reduces to primitive units.
"$X" -c > check.out 2>&1 || true
tail -n 3 check.out
eq "$(grep -E -c 'not defined|is a circular|not a unit|irreducible|error' check.out || true)" "0" "definitions that do not hold"
sh $R/units-tty.sh "$X" "$TM" "$T"
unset UNITSFILE UNITSLOCALEMAP
cat > "$DOC/README.hpux" << EOF
GNU units $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/units/build.sh of
the hpux-depots repository. readline and ncurses are linked in.

  units '10 Gbit/s' 'GB/min'
  units -t 'tempF(72)' tempC
  units                         asks, with editing and completion (Tab)

The units are in /opt/units/share/units/definitions.units. The rates of
exchange are those of the day the release was made; units_cur, which fetches
new ones, needs Python and is not here.
HP's /usr/bin/units is not changed: put /opt/units/bin or /usr/local/bin in
front of /usr/bin in PATH to get this one.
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
# libreadline.a brings the libc fnmatch along, for a search in its history with
# a pattern. No file of the program itself may use it.
if /usr/bin/nm -p -A $(find "$SRC" -name '*.o') 2> /dev/null | grep ' U  *fnmatch$'; then exit 1; fi
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/units.psf" "$PSF"
for cs in units.configure units.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/units-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/units-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/units-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/units-build.status
trap - EXIT
