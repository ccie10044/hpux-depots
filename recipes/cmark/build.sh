#!/usr/bin/sh
# Cmark 0.31.2, the reference program for Markdown (CommonMark),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1029 of docs/NEXT-100.md.
#
# Source: https://github.com/commonmark/cmark/archive/refs/tags/0.31.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its make files are for CMake, so the files are compiled here by name. spec.pl
# runs every example of the specification.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cmark-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.31.2
TARSUM=f9bc5ca38bcb0b727f0056100fac4d743e768872e3bacec7746de28f5700d697
TARBALL=/sd/xfer/src/cmark-0.31.2.tar.gz
SRC=/build/src/cmark-0.31.2
STAGE=/build/pkg/cmark-${VER}
DEPOT=/build/depots/cmark-${VER}
PSF=/build/src/cmark.psf
PREFIX=/opt/cmark
P="$STAGE$PREFIX"
X="$P/bin/cmark"
DOC="$P/share/doc/cmark"
T=/build/tmp/cmark-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/cmark-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cmark.psf $R/cmark.configure $R/cmark.unconfigure $TOOLS/hpuxlibc.sh $R/cmark-spec.pl; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -Isrc"
sed -e 's/@PROJECT_VERSION_MAJOR@/0/g; s/@PROJECT_VERSION_MINOR@/31/g; s/@PROJECT_VERSION_PATCH@/2/g' src/cmark_version.h.in > src/cmark_version.h
cat > src/cmark_export.h << 'EOF'
#define CMARK_EXPORT
#define CMARK_NO_EXPORT
EOF

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
for f in src/*.c; do run "$CC" -std=gnu99 -O2 -Wall $CPP -c -o "$(basename "$f" .c).o" "$f"; done
mv main.o main-cmark.o
run ar rc libcmark.a $(ls *.o | grep -v main-cmark)
run "$CC" -o cmark main-cmark.o libcmark.a -L"$L" -lhpuxlibc
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp cmark "$P/bin/cmark"
chmod 755 "$P/bin/cmark"
cp man/man1/cmark.1 "$P/share/man/man1/cmark.1"
chmod 644 "$P/share/man/man1/cmark.1"
mkdir -p "$P/lib" "$P/include"
cp libcmark.a "$P/lib/"
cp src/cmark.h src/cmark_version.h src/cmark_export.h "$P/include/"
chmod 644 "$P/lib/libcmark.a" "$P"/include/*.h
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$("$X" --version | sed 1q)" "cmark $VER - CommonMark converter" "--version"
"$PERL" $R/cmark-spec.pl "$T" test/spec.txt "$X" --unsafe
"$PERL" $R/cmark-spec.pl "$T" test/regression.txt "$X" --unsafe
"$PERL" $R/cmark-spec.pl "$T" test/smart_punct.txt "$X" --unsafe --smart
printf '# A\n\n- *b* `c`\n' > "$T/a.md"
eq "$("$X" -t man "$T/a.md" | tr '\n' '|')" ".SH|A|.IP \\[bu] 2|\\f[I]b\\f[] \\f[C]c\\f[]|" "a manual page"
"$PERL" -e 'print "[" x 50000, "a", "]" x 50000' > "$T/a.md"
"$X" "$T/a.md" > /dev/null
echo "ok: 50000 brackets"
rm -f "${T:?}/a.md"
cat > "$DOC/README.hpux" << 'EOF'
cmark 0.31.2, the reference program for Markdown (CommonMark), for HP-UX 11.11, built with GCC 9.5.0
by recipes/cmark/build.sh of the hpux-depots repository.

  cmark README.md > README.html
  cmark -t man page.md > page.1
  cmark -t commonmark --width 72 file.md        the same text, wrapped

HTML in the text is left out unless --unsafe is given.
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
sh $TOOLS/depot-printf.sh "$P"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/cmark.psf" "$PSF"
for cs in cmark.configure cmark.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cmark-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cmark-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cmark-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cmark-build.status
trap - EXIT
