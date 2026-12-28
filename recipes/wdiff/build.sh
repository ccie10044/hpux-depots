#!/usr/bin/sh
# GNU wdiff 1.2.3, compares two files word by word,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1004 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/wdiff/wdiff-1.2.3.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# It runs the diff of the system on lists of words. The checks of tests/wdiff.at
# are run by tools/at-run.pl and not by the package's testsuite, which deletes
# directories recursively. curses.h and term.h of HP-UX each define bool, which
# stdbool.h has defined already; -D_BOOL_DEFINED tells them so.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/wdiff-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.2.3
TARSUM=29a4457eb0ed35c902e6732d71f25e1d6c7fe7fa0eda0fb6c371ed6779b49fd6
TARBALL=/sd/xfer/src/wdiff-1.2.3.tar.gz
SRC=/build/src/wdiff-1.2.3
STAGE=/build/pkg/wdiff-${VER}
DEPOT=/build/depots/wdiff-${VER}
PSF=/build/src/wdiff.psf
PREFIX=/opt/wdiff
P="$STAGE$PREFIX"
X="$P/bin/wdiff"
DOC="$P/share/doc/wdiff"
T=/build/tmp/wdiff-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/wdiff-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/wdiff.psf $R/wdiff.configure $R/wdiff.unconfigure $TOOLS/hpuxc99.sh $TOOLS/at-run.pl /opt/diffutils/bin/diff; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -include stdbool.h -D_BOOL_DEFINED -D_PSTAT64"
echo "== configure: $(date)"
gl_cv_func_snprintf_retval_c99=no /usr/bin/sh ./configure --prefix="$PREFIX" --disable-nls CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxc99" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 -C lib > make-lib.out 2>&1 && "$MAKE" -C src > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/wdiff "$P/bin/wdiff"
chmod 755 "$P/bin/wdiff"
cp man/wdiff.1 "$P/share/man/man1/wdiff.1"
chmod 644 "$P/share/man/man1/wdiff.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$("$X" --version | sed 1q)" "wdiff (GNU wdiff) $VER" "--version"
mkdir "$SRC/at"
PATH="$P/bin:/opt/diffutils/bin:$PATH" "$PERL" $TOOLS/at-run.pl "$SRC/tests/wdiff.at" "$SRC/at"
printf 'a b\n c\n' > "$T/a"
printf 'a\nb c\n' > "$T/b"
"$X" "$T/a" "$T/b" > /dev/null
echo "ok: the same words on other lines are no difference"
rm -f "${T:?}/a" "${T:?}/b"
cat > "$DOC/README.hpux" << 'EOF'
GNU wdiff 1.2.3, compares two files word by word, for HP-UX 11.11, built with GCC 9.5.0
by recipes/wdiff/build.sh of the hpux-depots repository.

  wdiff old new                 [-gone-] {+new+}
  wdiff -3 old new              only what changed
  wdiff -t old new              with the bold and underline of the terminal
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

cp "$R/wdiff.psf" "$PSF"
for cs in wdiff.configure wdiff.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/wdiff-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/wdiff-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/wdiff-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/wdiff-build.status
trap - EXIT
