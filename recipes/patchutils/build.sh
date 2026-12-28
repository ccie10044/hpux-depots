#!/usr/bin/sh
# Patchutils 0.4.5, tools that look into patches and change them,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Not one of the hundred in docs/NEXT-100.md.
#
# Source: https://github.com/twaugh/patchutils/releases/download/0.4.5/patchutils-0.4.5.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# PCRE2 is linked in for filterdiff and grepdiff. The programs start the diff and
# patch of the GNU depots. Its own tests run with bash, from a copy of their frame
# without the line that deletes the directory they work in; that directory is new
# here. Six of them fail for its author too and are marked so.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/patchutils-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.4.5
TARSUM=8386a35a4d2d3cbc28fdcc93c5be007c382c78e3ee079070139f0d822e013325
TARBALL=/sd/xfer/src/patchutils-0.4.5.tar.xz
SRC=/build/src/patchutils-0.4.5
STAGE=/build/pkg/patchutils-${VER}
DEPOT=/build/depots/patchutils-${VER}
PSF=/build/src/patchutils.psf
PREFIX=/opt/patchutils
P="$STAGE$PREFIX"
X="$P/bin/patchutils"
DOC="$P/share/doc/patchutils"
T=/build/tmp/patchutils-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/patchutils-hpuxlibc
PC=/opt/pcre2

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/patchutils.psf $R/patchutils.configure $R/patchutils.unconfigure $TOOLS/hpuxlibc.sh "$PC/lib/libpcre2-posix.a" /opt/bash/bin/bash /opt/coreutils/bin/gecho /opt/diffutils/bin/diff /opt/gpatch/bin/patch /opt/perl/bin/perl; do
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
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the name, and a 64-bit
# kernel answers a 32-bit question with an error: the name would be "?".
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$PC/include -D_PSTAT64"
mkdir pc
for f in 8 posix; do ln -s "$PC/lib/libpcre2-$f.a" pc/libpcre2-$f.a; done
sed '/^rm -rf \$ARENA$/d' tests/common.sh > new.sh
eq "$(wc -l < tests/common.sh | tr -d ' ') $(wc -l < new.sh | tr -d ' ')" "27 26" "one line less in tests/common.sh"
cat new.sh > tests/common.sh
sed 's|LINE_HEADER, DIFF " %s %s|LINE_HEADER, "diff %s %s|' src/interdiff.c > new.c
eq "$(grep -c 'LINE_HEADER, "diff %s %s' new.c)" "1" "the first line of a patch names diff, not where it is"
cat new.c > src/interdiff.c
# A program starts in the C locale; without this line it never calls setlocale(),
# and the fnmatch() of HP-UX 11.11 is right in the C locale.
sed '/^	setlocale (LC_TIME, "C");$/d' src/filterdiff.c > new.c
eq "$(grep -c 'setlocale (' src/filterdiff.c) $(grep -c 'setlocale (' new.c || true)" "1 0" "filterdiff stays in the C locale"
cat new.c > src/filterdiff.c
sed 's|^/usr/bin/echo |/opt/coreutils/bin/gecho |' tests/patchview2/run-test > new.sh
eq "$(grep -c '^/opt/coreutils/bin/gecho ' new.sh)" "1" "GNU echo in tests/patchview2"
cat new.sh > tests/patchview2/run-test
if grep 'rm -r' tests/common.sh tests/*/run-test; then echo "FAIL: a test that deletes trees"; exit 1; fi
echo "== configure: $(date)"
PERL=/opt/perl/bin/perl XMLTO= /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-pcre2 --with-diff=/opt/diffutils/bin/diff --with-patch=/opt/gpatch/bin/patch CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/pc" LIBS="-lpcre2-posix -lpcre2-8 -lhpuxlibc" > configure.out 2>&1 ||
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
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
for f in "$P"/bin/*; do
  [ ! -h "$f" ] && sed -n 1p "$f" 2> /dev/null | grep '^#! */bin/bash' > /dev/null || continue
  /opt/gsed/bin/sed -i '1s|^#! */bin/bash|#!/opt/bash/bin/bash|' "$f"
done
/opt/gsed/bin/sed -i '1s|^#!/usr/bin/python3$|#!/opt/python3/bin/python3|' "$P/bin/patchview-wrapper"
for f in "$P"/bin/*; do
  i=$(sed -n 1p "$f" 2> /dev/null | sed -n 's|^#! *\([^ ]*\).*|\1|p')
  [ -z "$i" ] || [ -x "$i" ] || { echo "FAIL: $f is for $i"; exit 1; }
done
# Without xmlto the makefile leaves the pages out that the package brings.
cp doc/*.1 "$P/share/man/man1/"
chmod 644 "$P"/share/man/man1/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
rc=0
PATH=/opt/diffutils/bin:/opt/gpatch/bin:/opt/ggrep/bin:/opt/gsed/bin:/opt/coreutils/libexec/bin:$PATH "$MAKE" check SHELL=/opt/bash/bin/bash LOG_COMPILER=/opt/bash/bin/bash > suite.out 2>&1 || rc=$?
grep -E '^# (TOTAL|PASS|SKIP|XFAIL|FAIL|XPASS|ERROR)' suite.out || true
[ $rc = 0 ] || { grep -E '^(FAIL|ERROR|XPASS)' suite.out | head -n 20; tail -n 5 suite.out; echo "SMOKE FAIL: make check"; exit 1; }
printf 'one\ntwo\n' > w1
printf 'one\n2\n' > w2
/opt/diffutils/bin/diff -u w1 w2 > w.diff || true
eq "$("$P/bin/lsdiff" -s w.diff) $("$P/bin/grepdiff" --output-matching=file 'tw[o]' w.diff | grep -c '^[-+][^-+]')" "! w1 2" "the installed programs"
cat > "$DOC/README.hpux" << 'EOF'
patchutils 0.4.5, tools that look into patches and change them, for HP-UX 11.11, built with GCC 9.5.0
by recipes/patchutils/build.sh of the hpux-depots repository.

  lsdiff -s x.patch             the files a patch changes
  filterdiff -i '*.c' x.patch; grepdiff word x.patch
  interdiff old.patch new.patch; rediff x.patch
  /opt/patchutils/bin/gitdiff and its like need the package python3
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

cp "$R/patchutils.psf" "$PSF"
for cs in patchutils.configure patchutils.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/patchutils-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/patchutils-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/patchutils-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/patchutils-build.status
trap - EXIT
