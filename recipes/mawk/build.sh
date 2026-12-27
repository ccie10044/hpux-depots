#!/usr/bin/sh
# Mawk 1.3.4, the quickest of the awks,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1025 of docs/NEXT-100.md.
#
# Source: https://invisible-mirror.net/archives/mawk/mawk-1.3.4-20260302.tgz
# The sha256 below is the one Homebrew's formula has.
#
# test/mawktest of the package deletes a directory recursively; a copy without
# those lines and with a directory of its own runs.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/mawk-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.3.4-20260302
TARSUM=e2c08a77d0a84a01f9be454d1ca3872d4f103f9ada683d075198b0c6e965633d
TARBALL=/sd/xfer/src/mawk-1.3.4-20260302.tgz
SRC=/build/src/mawk-1.3.4-20260302
STAGE=/build/pkg/mawk-${VER}
DEPOT=/build/depots/mawk-${VER}
PSF=/build/src/mawk.psf
PREFIX=/opt/mawk
P="$STAGE$PREFIX"
X="$P/bin/mawk"
DOC="$P/share/doc/mawk"
T=/build/tmp/mawk-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/mawk-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/mawk.psf $R/mawk.configure $R/mawk.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-builtin-srand --with-builtin-regex --with-build-libs="-L$L -lhpuxlibc" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
# The two helpers are linked without the library.
sed -e 's,-o makebits$x $(srcdir)/makebits.c$,& $(BUILD_LIBS),' -e 's,-o makescan$x $(srcdir)/makescan.c$,& $(BUILD_LIBS),' Makefile > Makefile.new
eq "$(grep -c '\.c $(BUILD_LIBS)$' Makefile.new)" "2" "the rules of the two helpers"
mv Makefile.new Makefile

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
cp mawk "$P/bin/mawk"
chmod 755 "$P/bin/mawk"
cp man/mawk.1 "$P/share/man/man1/mawk.1"
chmod 644 "$P/share/man/man1/mawk.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir "$SRC/scratch"
sed -e "s,^MYTEMP=\`mktemp.*,MYTEMP=$SRC/scratch," -e '/rm -rf/d' test/mawktest > test/mawktest.here
eq "$(grep -c 'rm -r' test/mawktest.here || true)" "0" "the test deletes nothing"
(cd test && FGREP='grep -F' /usr/bin/sh ./mawktest.here > ../suite.out 2>&1 < /dev/null) || { grep -E 'fail|had' suite.out; echo "SMOKE FAIL: mawktest"; exit 1; }
if grep -E 'fail |failure' suite.out; then echo "SMOKE FAIL: mawktest"; exit 1; fi
echo "ok: $(grep -c ' OK$' suite.out) groups of tests of the package"
eq "$(printf '3 a\n1 b\n2 a\n' | "$X" '{ s[$2] += $1 } END { print s["a"], s["b"] }')" "5 1" "a sum per name"
eq "$("$X" 'BEGIN { printf "%d %.3f %s\n", 2^40, 2/3, substr("abcdef", 2, 3) }')" "1099511627776 0.667 bcd" "numbers above 2^32"
eq "$("$X" 'BEGIN { if (match("xaaab", /a{2,3}/)) print RSTART, RLENGTH }')" "2 3" "a repeat in an expression"
cat > "$DOC/README.hpux" << 'EOF'
mawk 1.3.4, the quickest of the awks, for HP-UX 11.11, built with GCC 9.5.0
by recipes/mawk/build.sh of the hpux-depots repository.

  mawk '{ n[$1]++ } END { for (i in n) print n[i], i }' log

It works in bytes, not in the characters of a UTF-8 locale; for those there is
gawk (recipes/gawk). HP's /usr/bin/awk is not changed.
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

cp "$R/mawk.psf" "$PSF"
for cs in mawk.configure mawk.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/mawk-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/mawk-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/mawk-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/mawk-build.status
trap - EXIT
