#!/usr/bin/sh
# Artistic Style 3.6.30, formats C, C++, C# and Java,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1054 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/astyle/astyle/astyle%203.6/astyle-3.6.30.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# C++17; libstdc++ is linked in. A file is not written through a symbolic link:
# upstream has O_NOFOLLOW for that, here it is open_nofollow() of tools/hpux-at.h.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/astyle-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.6.30
TARSUM=0036c79b9ec127c2650a445d67e348eb37e4e2cc29a1f0daac6ec2cb7b1dc793
TARBALL=/sd/xfer/src/astyle-3.6.30.tar.bz2
SRC=/build/src/astyle-3.6.30
STAGE=/build/pkg/astyle-${VER}
DEPOT=/build/depots/astyle-${VER}
PSF=/build/src/astyle.psf
PREFIX=/opt/astyle
P="$STAGE$PREFIX"
X="$P/bin/astyle"
DOC="$P/share/doc/astyle"
T=/build/tmp/astyle-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/astyle.psf $R/astyle.configure $R/astyle.unconfigure $TOOLS/hpux-at.h; do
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
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"
cd "$SRC"
CPP=""

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
cp $TOOLS/hpux-at.h src/
/opt/gsed/bin/sed -e 's|^	#include <fcntl.h>		// open, O_NOFOLLOW.*|#include <fcntl.h>\n#include "hpux-at.h"|' -e 's/int fd = open(fileName_[.]c_str(), O_WRONLY/int fd = open_nofollow(fileName_.c_str(), O_WRONLY/' src/astyle_main.cpp > new.cpp
eq "$(grep -c -E 'hpux-at.h|open_nofollow' new.cpp)" "2" "open_nofollow in astyle_main.cpp"
cat new.cpp > src/astyle_main.cpp
for f in astyle_main ASBeautifier ASFormatter ASEnhancer ASLocalizer ASResource; do run "$CXX" -std=c++17 -O2 -DNDEBUG -fno-rtti -fno-exceptions -c -o $f.o src/$f.cpp; done
run "$CXX" -static-libstdc++ -static-libgcc -o astyle *.o
echo "== compiled: $(date)"

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp astyle "$P/bin/astyle"
chmod 755 "$P/bin/astyle"
cp man/astyle.1 "$P/share/man/man1/astyle.1"
chmod 644 "$P/share/man/man1/astyle.1"
cp file/*.ini "$DOC/"
chmod 644 "$DOC"/*.ini
cp LICENSE.md "$DOC/"
chmod 644 "$DOC/LICENSE.md"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
printf 'int f(int a){if(a){a++;}else{a--;}\nreturn a;}\n' > "$T/a.c"
ln -s a.c "$T/l.c"
"$X" --suffix=none "$T/l.c" > "$T/out" 2>&1 && { cat "$T/out"; echo "SMOKE FAIL: written through a link"; exit 1; }
eq "$(sed -n 2p "$T/a.c")" "return a;}" "a link is refused"
rm -f "${T:?}/l.c" "${T:?}/out"
eq "$("$X" --style=kr --indent=tab --break-one-line-headers < "$T/a.c" | head -n 1)" "int f(int a)" "K&R"
cp src/ASFormatter.cpp "$T/b.cpp"
"$X" --options=none -n --style=allman "$T/b.cpp" > /dev/null
"$CXX" -std=c++17 -O2 -Isrc -DNDEBUG -fno-rtti -fno-exceptions -c -o "$T/b.o" "$T/b.cpp"
echo "ok: a file of $(wc -l < src/ASFormatter.cpp | tr -d ' ') lines formatted, and it still compiles"
cp "$T/b.cpp" "$T/c.cpp"
"$X" --options=none -n --style=allman "$T/c.cpp" > /dev/null
cmp "$T/b.cpp" "$T/c.cpp"
echo "ok: a second time changes nothing"
for f in a.c b.cpp b.o c.cpp; do rm -f "${T:?}/$f"; done
cat > "$DOC/README.hpux" << 'EOF'
Artistic Style 3.6.30, formats C, C++, C# and Java, for HP-UX 11.11, built with GCC 9.5.0
by recipes/astyle/build.sh of the hpux-depots repository.

  astyle --style=kr file.c      changes the file; file.c.orig is the old one
  astyle --options=/opt/astyle/share/doc/astyle/linux.ini file.c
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
sh $TOOLS/depot-printf.sh -o "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/astyle.psf" "$PSF"
for cs in astyle.configure astyle.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/astyle-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/astyle-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/astyle-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/astyle-build.status
trap - EXIT
