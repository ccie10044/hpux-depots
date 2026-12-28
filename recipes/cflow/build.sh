#!/usr/bin/sh
# GNU cflow 1.8, shows which function calls which,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1052 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/cflow/cflow-1.8.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# suite.pl runs the checks of the package; its testsuite wants functions in the
# shell and deletes directories recursively.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cflow-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.8
TARSUM=8321627b55b6c7877f6a43fcc6f9f846a94b1476a081a035465f7a78d3499ab8
TARBALL=/sd/xfer/src/cflow-1.8.tar.bz2
SRC=/build/src/cflow-1.8
STAGE=/build/pkg/cflow-${VER}
DEPOT=/build/depots/cflow-${VER}
PSF=/build/src/cflow.psf
PREFIX=/opt/cflow
P="$STAGE$PREFIX"
X="$P/bin/cflow"
DOC="$P/share/doc/cflow"
T=/build/tmp/cflow-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/cflow-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cflow.psf $R/cflow.configure $R/cflow.unconfigure $TOOLS/hpuxlibc.sh $R/cflow-suite.pl; do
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

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the name, and a 64-bit
# kernel answers a 32-bit question with an error: the name would be "?".
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_PSTAT64"
# cflow.h includes getopt.h, which HP-UX has not, and uses nothing of it.
sed '/^#include <getopt.h>$/d' src/cflow.h > new.h
eq "$(grep -c getopt new.h || true)" "0" "getopt.h in src/cflow.h"
cat new.h > src/cflow.h
# HP-UX has no openat(). The name with its directory does the same here.
sed 's|fd = openat(dirfd, file_name, O_RDONLY);|{ char *p = xmalloc(strlen(dirname) + strlen(file_name) + 2); sprintf(p, "%s/%s", dirname, file_name); fd = open(p, O_RDONLY); free(p); }|' src/main.c > new.c
eq "$(grep -c 'fd = open(p, O_RDONLY)' new.c)" "1" "openat in src/main.c"
cat new.c > src/main.c
echo "== configure: $(date)"
gl_cv_func_snprintf_retval_c99=no /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-nls CC="$CC" CFLAGS="-O2 -Wall" \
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
cp src/cflow "$P/bin/cflow"
chmod 755 "$P/bin/cflow"
# The debugging data names the build directory.
/usr/ccs/bin/strip "$P/bin/cflow"
cp doc/cflow.1 "$P/share/man/man1/cflow.1"
chmod 644 "$P/share/man/man1/cflow.1"
mkdir -p "$P/share/info"
cp doc/cflow.info "$P/share/info/"
chmod 644 "$P/share/info/cflow.info"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
PATH=$P/bin:$PATH "$PERL" $R/cflow-suite.pl "$SRC/tests" "$T"
eq "$("$X" doc/whoami.c | sed 's/ <.*//' | tr -s ' \n' '||')" "main()|fprintf()|who_am_i()|getpwuid()|geteuid()|getenv()|fprintf()|printf()|" "a program of the manual"
cat > "$DOC/README.hpux" << 'EOF'
GNU cflow 1.8, shows which function calls which, for HP-UX 11.11, built with GCC 9.5.0
by recipes/cflow/build.sh of the hpux-depots repository.

  cflow *.c                     from main() down
  cflow -r *.c                  the other way: who calls it
  cflow --tree --number *.c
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

cp "$R/cflow.psf" "$PSF"
for cs in cflow.configure cflow.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cflow-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cflow-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cflow-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cflow-build.status
trap - EXIT
