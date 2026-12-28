#!/usr/bin/sh
# Discount 3.0.2.0, Markdown to HTML, a program and a library in C,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1030 of docs/NEXT-100.md.
#
# Source: https://www.pell.portland.or.us/~orc/Code/discount/discount-3.0.2.0.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# Its configure.sh is a script of its own.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/discount-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.0.2.0
TARSUM=4747d9e745c2bb6fc0f2cf24ebf27d8f5cc61d08c01fafa54db419b604f1b674
TARBALL=/sd/xfer/src/discount-3.0.2.0.tar.bz2
SRC=/build/src/discount-3.0.2.0
STAGE=/build/pkg/discount-${VER}
DEPOT=/build/depots/discount-${VER}
PSF=/build/src/discount.psf
PREFIX=/opt/discount
P="$STAGE$PREFIX"
X="$P/bin/discount"
DOC="$P/share/doc/discount"
T=/build/tmp/discount-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/discount-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/discount.psf $R/discount.configure $R/discount.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
sed 's/^    rm -rf ngc\$\$\*$/    rm -f ngc$$*/' configure.sh > configure-here.sh
eq "$(grep -c 'rm -rf' configure-here.sh || true)" "0" "configure.sh deletes files only"
# The small programs of the build and of its test are linked without the libraries.
for f in Makefile.in tests/exercisers/make.include; do
  sed "/^.\$(LINK) -o /{
/LIBS/!s,\$, -L$L -lhpuxlibc,
}" $f > new.mk
  cat new.mk > $f
done
eq "$(grep -c '^.$(LINK) -o .* -lhpuxlibc$' Makefile.in)" "8" "the links without LIBS"
eq "$(grep -c '^.$(LINK) -o .* -lhpuxlibc$' tests/exercisers/make.include)" "1" "the link of the test"
# HP's shell takes [ "-d" ] for a question without its file name.
sed 's/while \[ "$1" \]; do/while [ -n "$1" ]; do/' tests/functions.sh > new.sh
cat new.sh > tests/functions.sh
eq "$(grep -c 'while \[ -n "$1" \]; do' tests/functions.sh)" "1" "the options of a test"
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2 -Wall $CPP -L$L" LIBS=-lhpuxlibc /usr/bin/sh ./configure-here.sh --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-fenced-code --with-dl=both > configure.out 2>&1 || { cat configure.out; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 LIBS="-L$L -lhpuxlibc" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp markdown "$P/bin/markdown"
chmod 755 "$P/bin/markdown"
cp mkd2html "$P/bin/mkd2html"
chmod 755 "$P/bin/mkd2html"
cp makepage "$P/bin/makepage"
chmod 755 "$P/bin/makepage"
mkdir -p "$P/lib" "$P/include"
cp libmarkdown.a "$P/lib/"
cp mkdio.h "$P/include/"
chmod 644 "$P/lib/libmarkdown.a" "$P/include/mkdio.h"
cp markdown.1 "$P/share/man/man1/markdown.1"
chmod 644 "$P/share/man/man1/markdown.1"
cp mkd2html.1 "$P/share/man/man1/mkd2html.1"
chmod 644 "$P/share/man/man1/mkd2html.1"
cp makepage.1 "$P/share/man/man1/makepage.1"
chmod 644 "$P/share/man/man1/makepage.1"
cp COPYRIGHT "$DOC/"
chmod 644 "$DOC/COPYRIGHT"
cp CREDITS "$DOC/"
chmod 644 "$DOC/CREDITS"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxlibc.a" "$a" || exit 1
done
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/markdown
"$MAKE" test > suite.out 2>&1 || { grep -v ' OK$' suite.out | tail -n 30; echo "SMOKE FAIL: make test"; exit 1; }
echo "ok: $(grep -c ' OK$' suite.out) test files of the package"
eq "$(printf '# a\n\n*b* `c`\n' | "$X" | tr -d '\n')" '<h1>a</h1><p><em>b</em> <code>c</code></p>' "a page"
cat > "$DOC/README.hpux" << 'EOF'
Discount 3.0.2.0, Markdown to HTML, a program and a library in C, for HP-UX 11.11, built with GCC 9.5.0
by recipes/discount/build.sh of the hpux-depots repository.

  markdown page.md > page.html
  mkd2html -css style.css page.md

For a C program: /opt/discount/include/mkdio.h, /opt/discount/lib/libmarkdown.a.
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/discount.psf" "$PSF"
for cs in discount.configure discount.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/discount-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/discount-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/discount-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/discount-build.status
trap - EXIT
