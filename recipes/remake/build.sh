#!/usr/bin/sh
# Remake 4.3+dbg-1.6, GNU make that explains itself, with a debugger,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1050 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/bashdb/remake/4.3%2Bdbg-1.6/remake-4.3%2Bdbg-1.6.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The test suite of GNU make comes with it and runs here.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/remake-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.3.1.6
TARSUM=f6a0c6179cd92524ad5dd04787477c0cd45afb5822d977be93d083b810647b87
TARBALL=/sd/xfer/src/remake-4.3%2Bdbg-1.6.tar.gz
SRC=/build/src/remake-4.3+dbg-1.6
STAGE=/build/pkg/remake-${VER}
DEPOT=/build/depots/remake-${VER}
PSF=/build/src/remake.psf
PREFIX=/opt/remake
P="$STAGE$PREFIX"
X="$P/bin/remake"
DOC="$P/share/doc/remake"
T=/build/tmp/remake-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/remake-hpuxlibc
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
RL=/opt/readline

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/remake.psf $R/remake.configure $R/remake.unconfigure $TOOLS/hpuxc99.sh "$RL/lib/libreadline.a" "$NC/lib/libncursesw.a"; do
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

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxc99.sh "$L" "$CC"
cd "$SRC"
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the name, and a 64-bit
# kernel answers a 32-bit question with an error: the name would be "?".
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$RL/include -D_FILE_OFFSET_BITS=64 -Dalloca=__builtin_alloca -D_PSTAT64"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
cp "$RL"/lib/lib*.a nc/
# What stands in for loading modules still has a type of an older make.
sed 's/^load_file (const floc \*/load_file (const gmk_floc */' src/load.c > new.c
eq "$(grep -c '^load_file (const gmk_floc' new.c)" "2" "load_file in src/load.c"
cat new.c > src/load.c
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --disable-nls --without-guile --disable-load --disable-posix-spawn CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lncursesw -lhpuxc99" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$DOC"
cp make "$P/bin/remake"
chmod 755 "$P/bin/remake"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS-remake.md "$DOC/"
chmod 644 "$DOC/NEWS-remake.md"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$(grep -c '^#define HAVE_LIBREADLINE 1' src/config.h)" "1" "line editing in the debugger"
# HP's touch takes a first file "01" for a date.
"$PERL" -pe 's/\b0([1-5])\b/f$1/g' tests/scripts/features/double_colon > new.t
eq "$(grep -c 'touch f1 f2 f3 f4 f5' new.t)" "1" "the names in features/double_colon"
cat new.t > tests/scripts/features/double_colon
(cd tests && "$PERL" ./run_make_tests.pl -srcdir "$SRC/src" -make "$SRC/make" > ../suite.out 2>&1 < /dev/null) || { grep -v ' ok ' suite.out | tail -n 30; echo "SMOKE FAIL: the tests of GNU make"; exit 1; }
grep 'Complete ... No Failures' suite.out
printf 'all: a\n\techo all\na:\n\techo a # what a is\n' > "$T/Makefile"
eq "$("$X" -C "$T" --no-print-directory -s | tr '\n' ' ')" "a all " "a makefile"
"$X" -C "$T" -x 2>&1 | grep '##.*>' > /dev/null
echo "ok: -x shows what is run and why"
# The fnmatch() of HP lets "a?" match "a" too under LC_COLLATE; the package has an fnmatch of its own.
printf 'all:\n\t@echo $(sort $(wildcard a?))\n' > "$T/Makefile"
touch "$T/a" "$T/ab"
for l in C en_US.iso88591 en_US.utf8; do
  eq "$(LC_ALL=$l "$X" -C "$T" --no-print-directory)" "ab" "names by a pattern, $l"
done
rm -f "${T:?}/Makefile" "$T/a" "$T/ab"
cat > "$DOC/README.hpux" << 'EOF'
remake 4.3+dbg-1.6, GNU make that explains itself, with a debugger, for HP-UX 11.11, built with GCC 9.5.0
by recipes/remake/build.sh of the hpux-depots repository.

  remake -x                     runs a makefile and says why each step is made
  remake --tasks                what a makefile can do
  remake -X                     the debugger: step, breakpoint, target, expand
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/remake.psf" "$PSF"
for cs in remake.configure remake.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/remake-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/remake-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/remake-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/remake-build.status
trap - EXIT
