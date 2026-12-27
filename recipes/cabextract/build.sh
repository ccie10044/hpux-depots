#!/usr/bin/sh
# cabextract 1.12 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: lists, tests and
# unpacks Microsoft cabinet files. Runs as root on ama-hpux00.
#
# Source: https://www.cabextract.org.uk/cabextract-1.12.tar.gz
# The sha256 below is the one FreeBSD's distinfo of archivers/cabextract has.
#
# GNU libiconv is linked in for --encoding: the iconv of this libc has other
# names for the character sets. The package's tests are run with a frame of
# this recipe in place of test/testcase, because that one removes a directory
# tree; symlinks.test does so itself and is replaced by a test below.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cabextract-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.12
TARSUM=8f39ad5f9c076b9c62c67dea4f8649e75dcc16899a2d8122ca32ba68262cb713
TARBALL=/sd/xfer/src/cabextract-1.12.tar.gz
SRC=/build/src/cabextract-1.12
STAGE=/build/pkg/cabextract-${VER}
DEPOT=/build/depots/cabextract-${VER}
PSF=/build/src/cabextract.psf
PREFIX=/opt/cabextract
P="$STAGE$PREFIX"
X="$P/bin/cabextract"
DOC="$P/share/doc/cabextract"
T=/build/tmp/cabextract-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/cabextract-hpuxc99
ICONV=/build/pkg/libiconv-1.19.1/opt/libiconv
[ -f "$ICONV/lib/libiconv.a" ] || ICONV=/opt/libiconv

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cabextract.psf $R/cabextract.configure $R/cabextract.unconfigure $TOOLS/hpuxc99.sh "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h" /opt/diffutils/bin/diff; do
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
# -L makes names lower case with towlower() in a UTF-8 locale, and the names
# upstream tries are not those of HP-UX.
cp src/cabextract.c src/cabextract.c.orig
sed 's/^      "C.UTF-8", /      "en_US.utf8", "C.UTF-8", /' src/cabextract.c.orig > src/cabextract.c
eq "$(grep -c '"en_US.utf8"' src/cabextract.c)" "1" "the name of the locale"
# The package has GNU's fnmatch() for a libc whose own is wrong
# (tools/depot-fnmatch.sh) and does not know FNM_CASEFOLD.
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" ac_cv_func_fnmatch_works=no CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="-include $C99/hpuxc99.h -I$ICONV/include" LDFLAGS="-L$C99" \
  LIBS="$ICONV/lib/libiconv.a -lhpuxc99" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'ICONV|FILE_OFFSET|GETOPT_LONG|FNMATCH|TOWLOWER|SIZEOF_OFF_T' config.h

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
cp cabextract "$X"
chmod 755 "$X"
cp doc/cabextract.1 "$P/share/man/man1/cabextract.1"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/cabextract.1" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" --version)" "cabextract version $VER" "--version"
# The frame of the package's tests: each has a directory of its own in the
# build tree, which stays.
cat > test/testcase << EOF
cabextract="$X"
cd "$SRC/test"
tmpdir="$SRC/test/t.\$(basename "\$0" .test)"
mkdir "\$tmpdir" || exit 1
status=\$tmpdir/status
expected=\$status.expected
actual=\$status.actual
echo success > \$status || exit 1
compare_with() {
    cat > \$expected
    if diff -u \$expected \$actual; then
        :
    else
        echo failed > \$status
    fi
}
EOF
bad=0
for t in simple mixed split search dir hidden-files case-ascii dirwalk-vulns bugs encoding utf8-stresstest case-utf8; do
  rc=0
  LC_ALL=C PATH="/opt/diffutils/bin:$PATH" /usr/bin/sh "test/$t.test" > "test/$t.out" 2>&1 || rc=$?
  case $t$rc in
  *[a-z]0 | utf8-stresstest0 | case-utf80) echo "ok: $t.test" ;;
  *) head -n 30 "test/$t.out"; echo "differs: $t.test, status $rc"; bad=$((bad + 1)) ;;
  esac
done
eq "$bad" "0" "tests of the package that failed"
# A link that is in the way is replaced and not followed; -k follows it.
C="$SRC/test/cabs/dir.cab"
cd "$T"
eq "$("$X" -l -F 'PLAIN.?' "$C" | grep -c 'plain\.c$')" "1" "-F in capitals, with a ?"
mkdir a b
for d in a b; do
  echo untouched > "$d.txt"
  ln -s "../$d.txt" "$d/plain.c"
done
"$X" -q -F plain.c -d a "$C"
eq "$(cat a.txt)" "untouched" "a link in the way"
[ ! -h a/plain.c ] && [ -s a/plain.c ] || { ls -l a; echo "SMOKE FAIL: the link was not replaced"; exit 1; }
"$X" -q -k -F plain.c -d b "$C"
cmp a/plain.c b.txt
[ -h b/plain.c ] || { ls -l b; echo "SMOKE FAIL: -k replaced the link"; exit 1; }
echo "ok: -k"
rm -f "${T:?}/a.txt" "${T:?}/b.txt" "${T:?}/a/plain.c" "${T:?}/b/plain.c"
rmdir a b
cat > "$DOC/README.hpux" << EOF
cabextract $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/cabextract/build.sh
of the hpux-depots repository. GNU libiconv is linked in.

  cabextract -l file.cab        lists
  cabextract -t file.cab        tests, with an MD5 sum per file
  cabextract -d dir file.cab    unpacks into dir

A cabinet inside a program (setup.exe) is found as well. For names that are not
in UTF-8, say in what they are: -e sjis, -e koi8-ru.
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
# No object of the package has a format this libc does not know.
seen=0
for o in "$SRC"/*.o "$SRC"/*/*.o "$SRC"/*/*/*.o; do
  [ -f "$o" ] || continue
  seen=$((seen + 1))
  if strings -a -n 3 "$o" | grep -E '%[-+ #0-9.*]*[jtz][diouxX]|%[-+ #0-9.*]*lc'; then
    echo "FAIL: a C99 format in $o"
    exit 1
  fi
done
[ "$seen" -ge 10 ] || { echo "FAIL: only $seen objects looked at"; exit 1; }
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/cabextract.psf" "$PSF"
for cs in cabextract.configure cabextract.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cabextract-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cabextract-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cabextract-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cabextract-build.status
trap - EXIT
