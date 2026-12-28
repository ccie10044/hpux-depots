#!/usr/bin/sh
# Yasm 1.3.0, an assembler for x86 and x86-64, here a cross assembler,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1048 of docs/NEXT-100.md.
#
# Source: https://www.tortall.net/projects/yasm/releases/yasm-1.3.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# "make check" is the test of the package. Two fixes that Debian carries are in
# it (CVE-2023-29579 and CVE-2021-33464). A source file made to break it can
# still crash it: it is for sources that you trust.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/yasm-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.3.0
TARSUM=3dce6601b495f5b3d45b59f7d2492a340ee7e84b5beca17e48f862502bd5603f
TARBALL=/sd/xfer/src/yasm-1.3.0.tar.gz
SRC=/build/src/yasm-1.3.0
STAGE=/build/pkg/yasm-${VER}
DEPOT=/build/depots/yasm-${VER}
PSF=/build/src/yasm.psf
PREFIX=/opt/yasm
P="$STAGE$PREFIX"
X="$P/bin/yasm"
DOC="$P/share/doc/yasm"
T=/build/tmp/yasm-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/yasm-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/yasm.psf $R/yasm.configure $R/yasm.unconfigure $TOOLS/hpuxlibc.sh /opt/gawk/bin/gawk; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
"$PERL" -0pi -e 's/char strcpu\[16\];/char strcpu[21];/' modules/arch/x86/x86arch.c
"$PERL" -0pi -e 's/(\n            \*p2 = .%.;\n            )p1 = p2\+1;/$1pb = p1 = p2+1;/' modules/preprocs/nasm/nasm-pp.c
eq "$(grep -c 'strcpu\[21\]' modules/arch/x86/x86arch.c) $(grep -c 'pb = p1 = p2+1;' modules/preprocs/nasm/nasm-pp.c)" "1 1" "the two fixes"
# The programs that make sources are linked without LDFLAGS.
sed 's/^  CCLD_FOR_BUILD="\\$(CC)"$/  CCLD_FOR_BUILD="\\$(CC) \\$(LDFLAGS)"/' configure > new.sh
eq "$(grep -c 'CCLD_FOR_BUILD=.*LDFLAGS' new.sh)" "1" "how they are linked"
cat new.sh > configure
echo "== configure: $(date)"
AWK=/opt/gawk/bin/gawk /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-nls --disable-python CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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
cp yasm "$P/bin/yasm"
chmod 755 "$P/bin/yasm"
cp ytasm "$P/bin/ytasm"
chmod 755 "$P/bin/ytasm"
cp yasm.1 "$P/share/man/man1/yasm.1"
chmod 644 "$P/share/man/man1/yasm.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp BSD.txt "$DOC/"
chmod 644 "$DOC/BSD.txt"
cp AUTHORS "$DOC/"
chmod 644 "$DOC/AUTHORS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" check > suite.out 2>&1 || { grep -E '^(FAIL|\*\*)|did not|error code|crashed' suite.out | head -n 30; echo "SMOKE FAIL: make check"; exit 1; }
eq "$(grep -c '^FAIL' suite.out || true)" "0" "make check, $(grep -c '^PASS' suite.out) scripts"
printf '%%include "%%NOSUCHNAME%%NOSUCHNAME%%NOSUCHNAME%%x.inc"\n' > "$T/i.asm"
rc=0; "$X" -f elf64 -o "$T/i.o" "$T/i.asm" > "$T/out" 2>&1 || rc=$?
eq "$rc $(cat "$T/out")" "1 yasm: FATAL: unable to open include file \`%NOSUCHNAME%NOSUCHNAME%NOSUCHNAME%x.inc'" "a file name with variables that are not set"
rm -f "${T:?}/i.asm" "${T:?}/out"
# The gates read the objects of yasm: not the ones that the tests wrote for
# Linux, nor those of the programs that made sources.
[ ! -d "$SRC-made" ] || mv "$SRC-made" "$SRC-made.old.$$"
mkdir "$SRC-made"
mv results gen*.o gp-*.o re2c-*.o "$SRC-made/"
cat > "$DOC/README.hpux" << 'EOF'
Yasm 1.3.0, an assembler for x86 and x86-64, here a cross assembler, for HP-UX 11.11, built with GCC 9.5.0
by recipes/yasm/build.sh of the hpux-depots repository.

  yasm -f elf64 file.asm        an object for Linux on x86-64
  yasm -p gas file.s            in the syntax of the GNU assembler

Its programs are for x86, so they do not run on this machine.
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

cp "$R/yasm.psf" "$PSF"
for cs in yasm.configure yasm.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/yasm-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/yasm-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/yasm-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/yasm-build.status
trap - EXIT
