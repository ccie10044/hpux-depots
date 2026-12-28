#!/usr/bin/sh
# Cdecl 18.7.2, turns C declarations into English and back,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1053 of docs/NEXT-100.md.
#
# Source: https://github.com/paul-j-lucas/cdecl/releases/download/cdecl-18.7.2/cdecl-18.7.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its own test files run here with the bash of this repository. readline and
# ncurses are linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cdecl-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=18.7.2
TARSUM=e91cc201c79456b923b45cfa779da62f5ca91824d11c545167ee7bb33a9fb810
TARBALL=/sd/xfer/src/cdecl-18.7.2.tar.gz
SRC=/build/src/cdecl-18.7.2
STAGE=/build/pkg/cdecl-${VER}
DEPOT=/build/depots/cdecl-${VER}
PSF=/build/src/cdecl.psf
PREFIX=/opt/cdecl
P="$STAGE$PREFIX"
X="$P/bin/cdecl"
DOC="$P/share/doc/cdecl"
T=/build/tmp/cdecl-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/cdecl-hpuxlibc
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
RL=/opt/readline
BASH=/opt/bash/bin/bash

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cdecl.psf $R/cdecl.configure $R/cdecl.unconfigure $TOOLS/hpuxlibc.sh "$RL/lib/libreadline.a" "$NC/lib/libncursesw.a" "$BASH" /opt/flex/bin/flex /opt/bison/bin/bison /opt/gm4/bin/m4; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$RL/include -I$NC/include -I$NC/include/ncursesw"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
cp "$RL"/lib/lib*.a nc/
echo "== configure: $(date)"
M4=/opt/gm4/bin/m4 LEX=/opt/flex/bin/flex YACC="/opt/bison/bin/bison -y" /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-dependency-tracking --with-readline=yes CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lncursesw -lhpuxlibc" > configure.out 2>&1 ||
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
cp src/cdecl "$P/bin/cdecl"
chmod 755 "$P/bin/cdecl"
cp share/man/man1/cdecl.1 "$P/share/man/man1/cdecl.1"
chmod 644 "$P/share/man/man1/cdecl.1"
ln -s cdecl "$P/bin/c++decl"
ln -s cdecl.1 "$P/share/man/man1/c++decl.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
TERM=vt100
export TERM
eq "$("$X" explain 'int (*f)(char const *, ...)')" "declare f as pointer to function (pointer to constant character, variadic) returning integer" "a pointer to a function"
eq "$("$X" declare a as array 3 of array 5 of pointer to function '(void)' returning pointer to int | tr -d ';')" "int* (*a[3][5])(void)" "the other way"
for l in C en_US.iso88591 en_US.utf8; do
  eq "$(printf 'typedef int xab\ntypedef int xabc\ntypedef int yab\nshow xab*\n' | LC_ALL=$l "$X" 2> /dev/null | tr '\n' ' ')" "typedef int xab; typedef int xabc; " "names by a pattern, $l"
done
rc=0
PATH=/opt/bash/bin:/opt/gsed/bin:/opt/ggrep/bin:/opt/diffutils/bin:$PATH "$MAKE" -C test check SHELL="$BASH" > test.out 2>&1 < /dev/null || rc=$?
grep -E '^# (TOTAL|PASS|SKIP|XFAIL|FAIL|XPASS|ERROR)' test.out | tr '\n' ' '
echo
# Without a terminal it says so, and root may read what the test may not.
if [ "$rc" != 0 ]; then
  grep -E '^(FAIL|ERROR)' test.out | sort -u | tr '\n' ' '
  echo
  eq "$(grep -c -E '^# ERROR: +0$' test/test-suite.log)" "1" "no test stopped"
  eq "$(grep -E '^[-+]' test/test-suite.log | grep -v -E '^(--- \./expected/|\+\+\+ tests/)|^\+warning: can.t get terminal columns: No such device or address$|^-cdecl: warning: configuration file "/tmp/is_not_readable": Permission denied$' || true)" "" "nothing else differs"
fi
cat > "$DOC/README.hpux" << 'EOF'
cdecl 18.7.2, turns C declarations into English and back, for HP-UX 11.11, built with GCC 9.5.0
by recipes/cdecl/build.sh of the hpux-depots repository.

  cdecl explain 'char *(*x[3])()'
  cdecl declare x as pointer to function returning int
  cdecl                         asks for lines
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
# a pattern. cdecl calls it once, never sets LC_COLLATE, and has no ? or [ ] in
# its patterns; the test above tries one in three locales.
eq "$(cat "$SRC"/src/*.c | grep -c ' fnmatch( ') $(cat "$SRC"/src/*.c | grep -c 'setlocale *(' || true)" "1 0" "one fnmatch, no setlocale"
if /usr/bin/nm -p -A $(find "$SRC" -name '*.o') 2> /dev/null | grep ' U  *fnmatch$' | grep -v '/c_sname[.]o:'; then exit 1; fi
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/cdecl.psf" "$PSF"
for cs in cdecl.configure cdecl.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cdecl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cdecl-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cdecl-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cdecl-build.status
trap - EXIT
