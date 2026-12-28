#!/usr/bin/sh
# Cppcheck 2.23.0, finds errors in C and C++ without running the program,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1056 of docs/NEXT-100.md.
#
# Source: https://github.com/cppcheck-opensource/cppcheck/archive/refs/tags/2.23.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# C++11 with its own Makefile. The parts of the C++ library that HP-UX lacks come
# from tools/hpuxcxx.h, the atomic functions of GCC are linked in, and a thread
# gets 1 MB of stack instead of 64 KB. Rules with regular expressions (PCRE) and
# the window program are left out. The test is the package's own check of its
# samples.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cppcheck-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.23.0
TARSUM=ea25fe22db2b8570f8a08b38ffd1d669ef08428a84e64a22089e5a9c5a1d17b6
TARBALL=/sd/xfer/src/cppcheck-2.23.0.tar.gz
SRC=/build/src/cppcheck-2.23.0
STAGE=/build/pkg/cppcheck-${VER}
DEPOT=/build/depots/cppcheck-${VER}
PSF=/build/src/cppcheck.psf
PREFIX=/opt/cppcheck
P="$STAGE$PREFIX"
X="$P/bin/cppcheck"
DOC="$P/share/doc/cppcheck"
T=/build/tmp/cppcheck-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/cppcheck-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cppcheck.psf $R/cppcheck.configure $R/cppcheck.unconfigure $TOOLS/hpuxlibc.sh $TOOLS/hpuxcxx.h /opt/gcc95/lib/libatomic.a /opt/diffutils/bin/diff; do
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
for f in $(grep -l -E 'std::(snprintf|strtoll)' lib/*.cpp cli/*.cpp frontend/*.cpp externals/*/*.cpp); do
  sed -e 's/std::snprintf/snprintf/g' -e 's/std::strtoll/strtoll/g' $f > $f.new
  mv $f.new $f
done
if grep -n -E 'std::(snprintf|strtoll)' lib/*.cpp cli/*.cpp; then echo "FAIL: snprintf"; exit 1; fi
# There is no scalbln(); with an int it is ldexp(), as a few lines further on.
sed 's/std::scalbln(asFloat/std::ldexp(asFloat/' lib/programmemory.cpp > new.c
eq "$(grep -c 'std::ldexp(asFloat' new.c)" "2" "scalbln in lib/programmemory.cpp"
cat new.c > lib/programmemory.cpp

echo "== make: $(date)"
"$MAKE" -j1 cppcheck CXX="$CXX" CC="$CC" CPPFLAGS="$CPP -DNO_UNIX_BACKTRACE_SUPPORT -Ilib -Ifrontend -Iexternals -Iexternals/picojson -Iexternals/simplecpp -Iexternals/tinyxml2" CXXFLAGS="-O2 -std=c++11 -DNDEBUG" FILESDIR=/opt/cppcheck/share/cppcheck LDFLAGS="-static-libstdc++ -static-libgcc -L$L -lhpuxlibc -lpthread /opt/gcc95/lib/libatomic.a" RDYNAMIC= > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp cppcheck "$P/bin/cppcheck"
chmod 755 "$P/bin/cppcheck"
F=$P/share/cppcheck
mkdir -p "$F/addons" "$F/cfg" "$F/platforms"
cp addons/*.json addons/*.py "$F/addons/"
cp cfg/*.cfg "$F/cfg/"
cp platforms/*.xml "$F/platforms/"
chmod 644 "$F"/*/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp AUTHORS "$DOC/"
chmod 644 "$DOC/AUTHORS"
cp man/manual.md "$DOC/"
chmod 644 "$DOC/manual.md"
cp releasenotes.txt "$DOC/"
chmod 644 "$DOC/releasenotes.txt"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" --version
# Not installed yet, so the data lies beside a link to the program.
mkdir run
ln -s "$X" run/cppcheck
for d in cfg platforms addons; do ln -s "$P/share/cppcheck/$d" run/$d; done
X=$SRC/run/cppcheck
n=0 bad=0
for d in samples/*; do
  n=$((n + 1))
  e=c
  [ -f $d/good.c ] || e=cpp
  for k in good bad; do
    rc=0
    "$X" -q --enable=all --disable=missingInclude --inconclusive --check-level=exhaustive --error-exitcode=1 $d/$k.$e > one.out 2> all.err || rc=$?
    # Upstream's test takes the line about the checkers away as well.
    "$PERL" -0777 -pe 's/^nofile:0:0: information: Active checkers: .*\[checkersReport\]\n\n?//m' all.err > one.err
    tr '\\' / < $d/out.txt > want.txt
    [ $k = bad ] || cp /dev/null want.txt
    want=0
    [ $k = good ] || want=1
    if [ $rc != $want ] || ! cmp -s one.err want.txt; then bad=$((bad + 1)); echo "differs: $d/$k.$e ($rc)"; head -n 6 one.err; fi
  done
done
eq "$bad of $n" "0 of $n" "samples of the package"
"$X" -q --library=posix --platform=unix32 --enable=warning samples/memleak/bad.c 2>&1 | grep 'memleak' > /dev/null
echo "ok: the files of a library and a platform are found"
for j in 1 2; do
  "$X" -j$j -q --enable=warning,style --inconclusive --check-level=exhaustive samples 2>&1 | grep '^samples/' | sort > j$j.txt
done
[ "$(grep -c '^samples/.*bad' j1.txt)" -ge 10 ] || { cat j1.txt; echo "SMOKE FAIL: findings in the samples"; exit 1; }
cmp j1.txt j2.txt || { echo "SMOKE FAIL: two processes (-j2)"; exit 1; }
echo "ok: two processes find what one finds, $(wc -l < j1.txt) lines"
cat > "$DOC/README.hpux" << 'EOF'
Cppcheck 2.23.0, finds errors in C and C++ without running the program, for HP-UX 11.11, built with GCC 9.5.0
by recipes/cppcheck/build.sh of the hpux-depots repository.

  cppcheck --enable=warning,style --platform=unix32 dir
  cppcheck --std=c89 --library=posix file.c

The addons are Python scripts: give --addon-python=/opt/python3/bin/python3.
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

cp "$R/cppcheck.psf" "$PSF"
for cs in cppcheck.configure cppcheck.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cppcheck-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cppcheck-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cppcheck-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cppcheck-build.status
trap - EXIT
