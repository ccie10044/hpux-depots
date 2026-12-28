#!/usr/bin/sh
# Re2c 4.6, makes quick scanners in C and eleven other languages,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1045 of docs/NEXT-100.md.
#
# Source: https://github.com/skvadrik/re2c/releases/download/4.6/re2c-4.6.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# C++; libstdc++ is linked in. suite.pl runs the tests of the package, whose own
# driver is written in Python. One program is made: re2c --lang covers the other
# languages, for which the package would make eleven more of the same size.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/re2c-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.6
TARSUM=75bf2696445e831d0d44e0d9f2909eeffc18c09757f222b2fb025f7e59fe130b
TARBALL=/sd/xfer/src/re2c-4.6.tar.xz
SRC=/build/src/re2c-4.6
STAGE=/build/pkg/re2c-${VER}
DEPOT=/build/depots/re2c-${VER}
PSF=/build/src/re2c.psf
PREFIX=/opt/re2c
P="$STAGE$PREFIX"
X="$P/bin/re2c"
DOC="$P/share/doc/re2c"
T=/build/tmp/re2c-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/re2c-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/re2c.psf $R/re2c.configure $R/re2c.unconfigure $TOOLS/hpuxlibc.sh $TOOLS/hpuxcxx.h $R/re2c-suite.pl /opt/python3/bin/python3; do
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
# isset() is a macro with two arguments in HP's sys/param.h.
{ echo '#include <sys/param.h>'; echo '#undef isset'; cat src/dfa/tcmd.h; } > new.h
cat new.h > src/dfa/tcmd.h
# The names of hpuxc99.h are macros: a C++ file sees the headers of the C++
# library first (hpuxcxx.h), so all of it goes into CXXFLAGS.
# <sys/param.h> of HP-UX defines BSIZE, the name of a member of the scanner.
printf '#include <sys/param.h>\n#undef BSIZE\n' > "$SRC/nobsize.h"
CXP="-D_HPUX_SOURCE -include $TOOLS/hpuxcxx.h -include $L/hpuxc99.h -include $SRC/nobsize.h -I$L/include"
CPP=""
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --datadir="$PREFIX/share" --disable-libs $(for l in dlang golang haskell java js ocaml python rust swift vlang zig; do echo "--disable-$l"; done) PYTHON=/opt/python3/bin/python3 CXX="$CXX -static-libstdc++ -static-libgcc" CXXFLAGS="-O2 $CXP" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -static-libstdc++ -static-libgcc" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install DESTDIR="$STAGE" INSTALL="$PWD/build-aux/install-sh -c" > install.out 2>&1 || { tail install.out; echo "FAIL: make install"; exit 1; }
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp CHANGELOG "$DOC/"
chmod 644 "$DOC/CHANGELOG"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$PERL" $R/re2c-suite.pl "$X" "$SRC"
printf '/*!re2c re2c:yyfill:enable = 0; re2c:define:YYCTYPE = char; [0-9]+ { return 1; } * { return 0; } */\n' > "$T/a.re"
{ echo 'static int num(const char *YYCURSOR) { const char *YYMARKER; (void)YYMARKER;'; cat "$T/a.re"; echo '}'; echo 'int main(void) { return num("42") == 1 && num("x") == 0 ? 0 : 1; }'; } > "$T/b.re"
"$X" -o "$T/b.c" "$T/b.re"
"$CC" -o "$T/b" "$T/b.c"
"$T/b"
echo "ok: a scanner made, compiled and run"
rm -f "${T:?}/a.re" "${T:?}/b.re" "${T:?}/b.c" "${T:?}/b"
cat > "$DOC/README.hpux" << 'EOF'
re2c 4.6, makes quick scanners in C and eleven other languages, for HP-UX 11.11, built with GCC 9.5.0
by recipes/re2c/build.sh of the hpux-depots repository.

  re2c -o scan.c scan.re
  re2c --lang go -o scan.go scan.re     the same for Go; the others are d,
                                haskell, java, js, ocaml, python, rust,
                                swift, v and zig

The programs re2go, re2rust and so on, which are re2c with another first
language and as large as it, are not in this package.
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

cp "$R/re2c.psf" "$PSF"
for cs in re2c.configure re2c.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/re2c-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/re2c-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/re2c-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/re2c-build.status
trap - EXIT
