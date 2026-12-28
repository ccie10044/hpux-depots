#!/usr/bin/sh
# Uncrustify 0.84.0, lays out C, C++, C#, D, Java and Objective-C source,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1055 of docs/NEXT-100.md.
#
# Source: https://github.com/uncrustify/uncrustify/archive/refs/tags/uncrustify-0.84.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its make files are for CMake, so the files are compiled here by name and the
# generated ones are made with its own scripts (Python) and sed. C++17; the parts
# of the C++ library that HP-UX lacks come from tools/hpuxcxx.h. The test is the
# package's own: about 2,700 files laid out and laid out again.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/uncrustify-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.84.0
TARSUM=598d8a47b2d4e162e8466d61dccfd62f72a9f3a74e58318bfc99b1d187d13733
TARBALL=/sd/xfer/src/uncrustify-0.84.0.tar.gz
SRC=/build/src/uncrustify-uncrustify-0.84.0
STAGE=/build/pkg/uncrustify-${VER}
DEPOT=/build/depots/uncrustify-${VER}
PSF=/build/src/uncrustify.psf
PREFIX=/opt/uncrustify
P="$STAGE$PREFIX"
X="$P/bin/uncrustify"
DOC="$P/share/doc/uncrustify"
T=/build/tmp/uncrustify-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/uncrustify-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/uncrustify.psf $R/uncrustify.configure $R/uncrustify.unconfigure $TOOLS/hpuxlibc.sh $TOOLS/hpuxcxx.h /opt/python3/bin/python3 /opt/gsed/bin/sed; do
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
CPP="-D_HPUX_SOURCE -D_REENTRANT -include $TOOLS/hpuxcxx.h -include $L/hpuxc99.h -I$L/include"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
mkdir gen gen/src
sed -e 's/@VER_MAJOR@/0/; s/@VER_MINOR@/84/; s/@VER_PATCH@/0/; s/@VER_STRING@/0.84.0/; s/@UNCRUSTIFY_VERSION@/0.84.0_f/' src/uncrustify_version.h.in > gen/uncrustify_version.h
/opt/gsed/bin/sed -E -e 's/^#cmakedefine (HAVE_[A-Z_]+) 1.*/#define \1 1/' -e '/^#cmakedefine/d' src/config.h.in > gen/config.h
if grep '@[A-Z]' gen/config.h gen/uncrustify_version.h; then echo "FAIL: config.h"; exit 1; fi
{
  echo 'const char *token_names[] ='
  echo '{'
  /opt/gsed/bin/sed -n -E 's/^[ \t]*CT_([A-Z0-9_]+),.*$/   "\1",/p' src/token_enum.h
  echo '};'
} > gen/token_names.h
PY=/opt/python3/bin/python3
run $PY scripts/make_punctuator_table.py gen/src/punctuator_table.h src/symbols_table.h
run $PY scripts/make_options.py gen/src/options.cpp src/options.h src/options.cpp.in
run $PY scripts/make_option_enum.py gen/src/option_enum.h src/option.h src/option_enum.h.in
run $PY scripts/make_option_enum.py gen/src/option_enum.cpp src/option.h src/option_enum.cpp.in
i=0 objs=
for f in $(/opt/gsed/bin/sed -n '/^set(uncrustify_sources/,/^)/s/^ *\(src\/.*\.cpp\)$/\1/p' CMakeLists.txt) gen/src/options.cpp gen/src/option_enum.cpp; do
  i=$((i + 1))
  run "$CXX" -std=gnu++17 -O2 $CPP -DEX_CONFIG=78 -Igen/src -Isrc -Igen -c -o o$i.o $f
  objs="$objs o$i.o"
done
echo "$i files compiled"
[ $i -gt 90 ] || { echo "FAIL: the list of files"; exit 1; }
run "$CXX" -static-libstdc++ -static-libgcc -o uncrustify $objs -L"$L" -lhpuxlibc
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp uncrustify "$P/bin/uncrustify"
chmod 755 "$P/bin/uncrustify"
sed 's/@PACKAGE_VERSION@/0.84.0/' man/uncrustify.1.in > "$P/share/man/man1/uncrustify.1"
chmod 644 "$P/share/man/man1/uncrustify.1"
mkdir -p "$P/share/uncrustify"
cp etc/*.cfg "$P/share/uncrustify/"
chmod 644 "$P"/share/uncrustify/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
cp ChangeLog "$DOC/"
chmod 644 "$DOC/ChangeLog"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$("$X" --version)" "Uncrustify-0.84.0_f" "the version"
rc=0
(cd tests && /opt/python3/bin/python3 run_format_tests.py -j1 -e "$X" --result-dir "$SRC/results" > "$SRC/suite.out" 2>&1) || rc=$?
grep -c . suite.out
grep -E 'MISMATCH|FAILED|UNSTABLE|EXECUTION|MISSING' suite.out | head -n 20 || true
tail -n 8 suite.out
eq "$rc" "0" "the package's own files, laid out twice"
cat > "$DOC/README.hpux" << 'EOF'
Uncrustify 0.84.0, lays out C, C++, C#, D, Java and Objective-C source, for HP-UX 11.11, built with GCC 9.5.0
by recipes/uncrustify/build.sh of the hpux-depots repository.

  uncrustify -c /opt/uncrustify/share/uncrustify/linux.cfg -f in.c -o out.c
  uncrustify -c my.cfg --replace *.c    in place, the old files are kept
  uncrustify --show-config              all options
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

cp "$R/uncrustify.psf" "$PSF"
for cs in uncrustify.configure uncrustify.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/uncrustify-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/uncrustify-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/uncrustify-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/uncrustify-build.status
trap - EXIT
