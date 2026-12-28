#!/usr/bin/sh
# Uchardet 0.0.8, finds out in which character set a text is,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1034 of docs/NEXT-100.md.
#
# Source: https://www.freedesktop.org/software/uchardet/releases/uchardet-0.0.8.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# Its make files are for CMake, so the files are compiled here by name. The
# tests are the texts of the package, without the five it calls broken itself.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/uchardet-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.0.8
TARSUM=e97a60cfc00a1c147a674b097bb1422abd9fa78a2d9ce3f3fdcc2e78a34ac5f0
TARBALL=/sd/xfer/src/uchardet-0.0.8.tar.xz
SRC=/build/src/uchardet-0.0.8
STAGE=/build/pkg/uchardet-${VER}
DEPOT=/build/depots/uchardet-${VER}
PSF=/build/src/uchardet.psf
PREFIX=/opt/uchardet
P="$STAGE$PREFIX"
X="$P/bin/uchardet"
DOC="$P/share/doc/uchardet"
T=/build/tmp/uchardet-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/uchardet-hpuxlibc
CXX=/opt/gcc95/bin/g++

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/uchardet.psf $R/uchardet.configure $R/uchardet.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
CPP="-D_HPUX_SOURCE -include $TOOLS/hpuxcxx.h -include $L/hpuxc99.h -I$L/include"
for f in src/*.cpp src/LangModels/*.cpp src/tools/uchardet.cpp; do
  run "$CXX" -std=gnu++11 -O2 -Wall -Isrc $CPP -DVERSION="\"$VER\"" -c -o "$(basename "$f" .cpp)$(echo "$f" | sed -n 's,.*/tools/.*,-tool,p').o" "$f"
done
run ar rc libuchardet.a $(ls *.o | grep -v -e -tool)
run "$CXX" -static-libstdc++ -static-libgcc -o uchardet uchardet-tool.o libuchardet.a -L"$L" -lhpuxlibc
run "$CC" -std=gnu99 -O2 -D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -c -o tests.o test/uchardet-tests.c
run "$CXX" -static-libstdc++ -static-libgcc -o uchardet-tests tests.o libuchardet.a -L"$L" -lhpuxlibc
echo "== compiled: $(date)"

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp uchardet "$P/bin/uchardet"
chmod 755 "$P/bin/uchardet"
cp doc/uchardet.1 "$P/share/man/man1/uchardet.1"
chmod 644 "$P/share/man/man1/uchardet.1"
mkdir -p "$P/lib" "$P/include/uchardet"
cp libuchardet.a "$P/lib/"
cp src/uchardet.h "$P/include/uchardet/"
chmod 644 "$P/lib/libuchardet.a" "$P/include/uchardet/uchardet.h"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp AUTHORS "$DOC/"
chmod 644 "$DOC/AUTHORS"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxlibc.a" "$a" || exit 1
done
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
n=0 bad=0
for f in test/[a-z][a-z]/*; do
  case $f in
    */ja/utf-16le.*|*/ja/utf-16be.*|*/es/iso-8859-15.*|*/da/iso-8859-1.*|*/he/iso-8859-8.*) continue ;;
  esac
  n=$((n + 1))
  ./uchardet-tests "$f" > tests.out 2>&1 || { echo "differs: $f"; tail -n 2 tests.out; bad=$((bad + 1)); }
done
eq "$bad" "0" "$n texts of the package"
eq "$("$X" test/de/iso-8859-1.txt)" "$("$X" < test/de/iso-8859-1.txt)" "a file and a pipe"
printf 'gr\303\274n, wei\303\237 und sch\303\266n\n' > "$T/a"
eq "$("$X" "$T/a")" "UTF-8" "UTF-8"
rm -f "${T:?}/a"
cat > "$DOC/README.hpux" << 'EOF'
uchardet 0.0.8, finds out in which character set a text is, for HP-UX 11.11, built with GCC 9.5.0
by recipes/uchardet/build.sh of the hpux-depots repository.

  uchardet file                 the name iconv knows it by
  iconv -f "$(uchardet file)" -t UTF-8 file

It guesses; a long text gives a better guess than a short one.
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

cp "$R/uchardet.psf" "$PSF"
for cs in uchardet.configure uchardet.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/uchardet-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/uchardet-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/uchardet-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/uchardet-build.status
trap - EXIT
