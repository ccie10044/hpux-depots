#!/usr/bin/sh
# GNU indent 2.2.13 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: lays out C
# source in a chosen style. Runs as root on ama-hpux00.
#
# Source: https://ftp.gnu.org/gnu/indent/indent-2.2.13.tar.gz
# The sha256 below is the one of Homebrew's gnu-indent.
#
# memory.patch is three fixes by Petr Pisar that Debian carries and that no
# release has: a read and a write past a buffer (CVE-2023-40305), and a read in
# front of one. The messages are English only (--disable-nls). The comparisons
# are the package's own, regression/TEST.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/indent-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.2.13
TARSUM=9e64634fc4ce6797b204bcb8897ce14fdd0ab48ca57696f78767c59cae578095
TARBALL=/sd/xfer/src/indent-2.2.13.tar.gz
SRC=/build/src/indent-2.2.13
STAGE=/build/pkg/indent-${VER}
DEPOT=/build/depots/indent-${VER}
PSF=/build/src/indent.psf
PREFIX=/opt/indent
P="$STAGE$PREFIX"
X="$P/bin/indent"
DOC="$P/share/doc/indent"
T=/build/tmp/indent-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/indent-hpuxc99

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/indent.psf $R/indent.configure $R/indent.unconfigure $TOOLS/hpuxc99.sh $R/indent-memory.patch /opt/diffutils/bin/diff; do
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
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxc99.sh "$C99" "$CC"
cd "$SRC"
/usr/bin/patch -p0 < $R/indent-memory.patch
[ ! -f src/indent.c.rej ] && [ ! -f src/output.c.rej ]
eq "$(cksum < src/indent.c | awk '{ print $1 }') $(cksum < src/output.c | awk '{ print $1 }')" "1935011431 163009298" "the patched files"
echo "== configure: $(date)"
# indent.h includes <libintl.h> with --disable-nls as well; there is none here.
mkdir "$SRC/nonls"
cat > "$SRC/nonls/libintl.h" << 'EOF'
#define bindtextdomain(package, dir) ((void) 0)
#define textdomain(package) ((void) 0)
EOF
/usr/bin/sh ./configure --prefix="$PREFIX" --disable-nls CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="-include $C99/hpuxc99.h -I$SRC/nonls" LDFLAGS="-L$C99" LIBS="-lhpuxc99" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 -C src > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/info" "$DOC"
cp src/indent "$X"
chmod 755 "$X"
cp man/indent.1 "$P/share/man/man1/indent.1"
cp doc/indent.info "$P/share/info/indent.info"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/indent.1" "$P/share/info/indent.info" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" -version)" "GNU indent $VER" "-version"
# The package's comparisons, more than a hundred. Its last step would remove
# the output directory; that line is left out, and the directory stays in the
# build tree.
cd "$SRC/regression"
[ ! -d output ] || mv output output.old.$$
sed '/rm -rf output/d' TEST > TEST.here
PATH="/opt/diffutils/bin:$PATH" /usr/bin/sh ./TEST.here > test.out 2>&1 ||
  { grep ERROR test.out | head -n 20; tail -n 5 test.out; echo "SMOKE FAIL: regression/TEST"; exit 1; }
eq "$(grep -c ERROR test.out || true)" "0" "comparisons that differ"
eq "$(grep -c '^Regression test successfully completed' test.out)" "1" "regression/TEST"
n=$(grep -c '^\.\.\..*\.\.\.$' test.out)
[ "$n" -ge 100 ] || { echo "SMOKE FAIL: only $n comparisons"; exit 1; }
echo "ok: $n comparisons"
cd "$T"
printf 'int main(int c,char**v){if(c>1){return 1;}return 0;}\n' > a.c
eq "$("$X" -npro -kr -nut -st a.c | tr '\n' '|')" \
  "int main(int c, char **v)|{|    if (c > 1) {|        return 1;|    }|    return 0;|}|" "-kr"
# In place, with the old text beside it.
"$X" -npro -gnu a.c
[ -s a.c~ ] || { ls -la; echo "SMOKE FAIL: no backup"; exit 1; }
rm -f "${T:?}/a.c" "${T:?}/a.c~"
cat > "$DOC/README.hpux" << EOF
GNU indent $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/indent/build.sh
of the hpux-depots repository, with three memory fixes from Debian that no
release of indent has (CVE-2023-40305 is one of them).

  indent -kr -nut file.c        lays file.c out again, the old one is file.c~
  indent -st file.c             writes to standard output and leaves the file

Its messages are in English.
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
sh $TOOLS/depot-printf.sh -t "$SRC/src"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/indent.psf" "$PSF"
for cs in indent.configure indent.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/indent-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/indent-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/indent-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/indent-build.status
trap - EXIT
