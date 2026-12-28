#!/usr/bin/sh
# NASM 3.02, an assembler for x86 and x86-64, here a cross assembler,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1047 of docs/NEXT-100.md.
#
# Source: https://www.nasm.us/pub/nasm/releasebuilds/3.02/nasm-3.02.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# suite.pl runs the tests of the package, whose own driver is written in Python.
# One fix is ahead of the release: more than 256 segments in a group went past
# the end of a table (CVE-2026-6067).
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nasm-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.02
TARSUM=87336eba53b4acfe917424ab5d500d2b0054d9f5148d35c2273ccf2cfb712f0d
TARBALL=/sd/xfer/src/nasm-3.02.tar.xz
SRC=/build/src/nasm-3.02
STAGE=/build/pkg/nasm-${VER}
DEPOT=/build/depots/nasm-${VER}
PSF=/build/src/nasm.psf
PREFIX=/opt/nasm
P="$STAGE$PREFIX"
X="$P/bin/nasm"
DOC="$P/share/doc/nasm"
T=/build/tmp/nasm-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/nasm-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/nasm.psf $R/nasm.configure $R/nasm.unconfigure $TOOLS/hpuxlibc.sh $R/nasm-suite.pl; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
"$PERL" -0pi -e 's/(\n +continue;\n +\}\n)( +for \(seg = seghead; seg; seg = seg->next\)\n +if \(!strcmp\(seg->name, p\)\)\n +break;\n)/$1                if (grp->nentries >= GROUP_MAX) {\n                    nasm_nonfatal("too many segments in a group");\n                    return DIRR_ERROR;\n                }\n$2/' output/outobj.c
eq "$(grep -c 'too many segments in a group' output/outobj.c)" "1" "the fix for CVE-2026-6067"
# NASM has an error.h of its own: -isystem puts the one of hpuxlibc.sh behind it.
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -isystem $L/include -D_FILE_OFFSET_BITS=64"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 nasm ndisasm > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp nasm "$P/bin/nasm"
chmod 755 "$P/bin/nasm"
cp ndisasm "$P/bin/ndisasm"
chmod 755 "$P/bin/ndisasm"
# configure adds -g3, which names the build directory.
/usr/ccs/bin/strip "$P/bin/nasm" "$P/bin/ndisasm"
cp nasm.1 "$P/share/man/man1/nasm.1"
chmod 644 "$P/share/man/man1/nasm.1"
cp ndisasm.1 "$P/share/man/man1/ndisasm.1"
chmod 644 "$P/share/man/man1/ndisasm.1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp CHANGES "$DOC/"
chmod 644 "$DOC/CHANGES"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
# The tests write programs for Linux, which the gates would read: not in $SRC.
[ ! -d "$SRC-suite" ] || mv "$SRC-suite" "$SRC-suite.old.$$"
mkdir "$SRC-suite"
cp -R travis misc "$SRC-suite/"
cd "$SRC-suite"
"$PERL" $R/nasm-suite.pl "$X" ./travis/test
cd "$SRC"
eq "$("$X" -v | cut -d' ' -f1-3)" "NASM version $VER" "nasm -v"
printf 'bits 64\nmov rax, 60\nxor edi, edi\nsyscall\n' > "$T/a.asm"
"$X" -f bin -o "$T/a" "$T/a.asm"
eq "$("$P/bin/ndisasm" -b 64 "$T/a" | awk '{ $1 = $2 = ""; print }' | tr -s ' \n' ' |')" " mov eax,0x3c| xor edi,edi| syscall|" "assembled and taken apart again"
"$X" -f elf64 -o "$T/a.o" "$T/a.asm"
eq "$("$PERL" -0777 -ne 'print unpack("H*", substr($_, 0, 16)), "\n"' "$T/a.o")" "7f454c46020101000000000000000000" "an ELF file for Linux"
"$PERL" -e 'print "group g ", join(" ", map { "s$_" } 1 .. 300), "\n"' > "$T/a.asm"
rc=0; "$X" -f obj -o "$T/a.o" "$T/a.asm" > "$T/a" 2>&1 || rc=$?
eq "$rc $(grep -c 'too many segments in a group' "$T/a")" "1 1" "300 segments in a group are refused"
rm -f "${T:?}/a.asm" "${T:?}/a" "${T:?}/a.o"
cat > "$DOC/README.hpux" << 'EOF'
NASM 3.02, an assembler for x86 and x86-64, here a cross assembler, for HP-UX 11.11, built with GCC 9.5.0
by recipes/nasm/build.sh of the hpux-depots repository.

  nasm -f elf64 file.asm        an object for Linux on x86-64
  nasm -f win64, -f macho64, -f bin
  ndisasm -b 32 file            takes a binary apart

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

cp "$R/nasm.psf" "$PSF"
for cs in nasm.configure nasm.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/nasm-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/nasm-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nasm-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nasm-build.status
trap - EXIT
