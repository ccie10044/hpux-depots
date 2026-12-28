#!/usr/bin/sh
# Hunspell 1.7.6, a spelling checker,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1039 of docs/NEXT-100.md.
#
# Source: https://github.com/hunspell/hunspell/releases/download/v1.7.6/hunspell-1.7.6.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# C++; libstdc++ is linked in. Without a dictionary: any .aff and .dic pair of
# LibreOffice will do. The tests run with bash, one after the other, without the
# wrapper of libtool, for the program is static.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/hunspell-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.7.6
TARSUM=9c650ace31d4d8cc1da925a9507c3de1d50f1a54857af2f72429f517d5d53467
TARBALL=/sd/xfer/src/hunspell-1.7.6.tar.gz
SRC=/build/src/hunspell-1.7.6
STAGE=/build/pkg/hunspell-${VER}
DEPOT=/build/depots/hunspell-${VER}
PSF=/build/src/hunspell.psf
PREFIX=/opt/hunspell
P="$STAGE$PREFIX"
X="$P/bin/hunspell"
DOC="$P/share/doc/hunspell"
T=/build/tmp/hunspell-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/hunspell-hpuxlibc
CXX=/opt/gcc95/bin/g++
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/hunspell.psf $R/hunspell.configure $R/hunspell.unconfigure $TOOLS/hpuxlibc.sh $R/hunspell-pauses.pl $TOOLS/hpuxcxx.h "$IC/lib/libiconv.a" /opt/bash/bin/bash /opt/diffutils/bin/diff /opt/ggrep/bin/grep /opt/gsed/bin/sed; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -I$IC/include"
# The names of hpuxc99.h are macros: a C++ file sees the headers of the C++
# library first (hpuxcxx.h), so all of it goes into CXXFLAGS.
CXP="-D_HPUX_SOURCE -include $TOOLS/hpuxcxx.h -include $L/hpuxc99.h -I$L/include"
CPP="-D_FILE_OFFSET_BITS=64 -I$IC/include"
# A word has 250 ms of real time, or it is called wrong: too little for a machine
# that waits for its disk. Ten times as long, and the same for the suggestions.
sed 's/^\(#define TIMELIMIT_.*MS std::chrono::milliseconds([0-9]*\))$/\10)/' src/hunspell/atypes.hxx > new.h
eq "$(sed -n 's/^#define TIMELIMIT_.*milliseconds(\([0-9]*\))$/\1/p' new.h | tr '\n' ' ')" "2500 1000 500 " "the limits of time"
cat new.h > src/hunspell/atypes.hxx
echo "== configure: $(date)"
CXX="$CXX -static-libstdc++ -static-libgcc" CXXFLAGS="-O2 -Wall $CXP" /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-shared --disable-nls --with-libiconv-prefix="$IC" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -static-libstdc++ -static-libgcc -L$IC/lib" LIBS="-liconv -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
# libtool names -lstdc++ behind a library in C++, and that is the shared one.
sed 's/^postdeps=".*-lstdc++.*"$/postdeps=""/' libtool > new.lt
eq "$(grep -c '^postdeps=.*stdc' libtool) $(grep -c '^postdeps=.*stdc' new.lt || true)" "1 0" "libtool without -lstdc++"
cat new.lt > libtool

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/tools/hunspell "$P/bin/hunspell"
chmod 755 "$P/bin/hunspell"
cp src/tools/analyze "$P/bin/analyze"
chmod 755 "$P/bin/analyze"
cp src/tools/munch "$P/bin/munch"
chmod 755 "$P/bin/munch"
cp src/tools/unmunch "$P/bin/unmunch"
chmod 755 "$P/bin/unmunch"
mkdir -p "$P/lib" "$P/include/hunspell" "$P/share/hunspell"
cp src/hunspell/.libs/libhunspell-1.7.a "$P/lib/"
cp src/hunspell/*.h src/hunspell/*.hxx "$P/include/hunspell/"
chmod 644 "$P"/lib/*.a "$P"/include/hunspell/*
cp man/hunspell.1 "$P/share/man/man1/hunspell.1"
chmod 644 "$P/share/man/man1/hunspell.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp license.hunspell "$DOC/"
chmod 644 "$DOC/license.hunspell"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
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
printf '#!/opt/bash/bin/bash\nwhile [ "${1#--}" != "$1" ]; do shift; done\nexec "$@"\n' > notool
chmod 755 notool
n=0 bad=0
cd tests
for t in *.dic; do
  b=${t%.dic} opt=
  [ -f $b.good ] || [ -f $b.wrong ] || continue
  if [ -f $b.test ]; then opt=$(sed -n 's/.*"\$NAME"\(.*\)$/\1/p;s/.*\$NAME *\(-i.*\)$/\1/p' $b.test | sed 1q); fi
  n=$((n + 1))
  PATH=/opt/diffutils/bin:/opt/ggrep/bin:/opt/gsed/bin:$PATH HUNSPELL="$X" ANALYZE="$P/bin/analyze" LIBTOOL="$SRC/notool" \
    /opt/bash/bin/bash ./test.sh $b $opt > ../suite.out 2>&1 < /dev/null || { bad=$((bad + 1)); echo "differs: $b $opt"; head -n 5 ../suite.out; }
done
cd ..
eq "$bad" "0" "$n dictionaries of the package, good words, bad words and suggestions"
eq "$(cd tests && "$PERL" $R/hunspell-pauses.pl "$X" allcaps "$T" "UNICEF'S" "L'AFRIQUE" "UNICEF's")" "status 0, enough pauses, 0 wrong" "right words stay right when the program has to wait"
cat > "$DOC/README.hpux" << 'EOF'
Hunspell 1.7.6, a spelling checker, for HP-UX 11.11, built with GCC 9.5.0
by recipes/hunspell/build.sh of the hpux-depots repository.

  DICPATH=/path/to/dictionaries hunspell -d en_US file.txt
  hunspell -d en_US -l file.txt         only the words it does not know

It looks for dictionaries in /opt/hunspell/share/hunspell as well: put en_US.aff
and en_US.dic there. The library is /opt/hunspell/lib/libhunspell-1.7.a.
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

cp "$R/hunspell.psf" "$PSF"
for cs in hunspell.configure hunspell.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/hunspell-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/hunspell-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/hunspell-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/hunspell-build.status
trap - EXIT
