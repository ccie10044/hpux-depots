#!/usr/bin/sh
# diffstat 1.69 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: how many lines a
# patch adds, removes and changes in each file. Runs as root on ama-hpux00.
#
# Source: https://invisible-island.net/archives/diffstat/diffstat-1.69.tgz
# The sha256 below is the one FreeBSD's distinfo of textproc/diffstat has.
#
# diffstat reads compressed patches through a program it knows by the full
# path that configure found. gzip is HP's in /usr/contrib/bin; bzip2, xz and
# zstd are named here in /opt, where their depots put them, installed or not.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/diffstat-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.69
TARSUM=bb02464072f769dd9832fd999526734c90eb4d66fb56d5351540a750c88a77f6
TARBALL=/sd/xfer/src/diffstat-1.69.tgz
SRC=/build/src/diffstat-1.69
STAGE=/build/pkg/diffstat-${VER}
DEPOT=/build/depots/diffstat-${VER}
PSF=/build/src/diffstat.psf
PREFIX=/opt/diffstat
P="$STAGE$PREFIX"
X="$P/bin/diffstat"
DOC="$P/share/doc/diffstat"
T=/build/tmp/diffstat-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/diffstat-hpuxc99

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/diffstat.psf $R/diffstat.configure $R/diffstat.unconfigure $TOOLS/hpuxc99.sh; do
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

echo "== configure: $(date)"
cd "$SRC"
# configure cuts the paths it finds down to names; its own switch for keeping
# them has no option in this release.
cp configure configure.orig
sed 's/^with_full_paths=no$/with_full_paths=yes/' configure.orig > configure
eq "$(grep -c '^with_full_paths=yes$' configure)" "1" "the switch for full paths in configure"
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  BZCAT=/opt/bzip2/bin/bzcat BZIP2=/opt/bzip2/bin/bzip2 XZ=/opt/xz/bin/xz \
  LZCAT=/opt/xz/bin/lzcat ZSTD=/opt/zstd/bin/zstd \
  ./configure --prefix="$PREFIX" --with-man2html=no > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep '_PATH' config.h
eq "$(grep '_PATH "' config.h | grep -v -c '_PATH "/' || true)" "0" "decompressors without a full path"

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
cp diffstat "$X"
chmod 755 "$X"
cp diffstat.1 "$P/share/man/man1/diffstat.1"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/diffstat.1" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" -V)" "diffstat version $VER" "-V"
# The package's own test, testing/run_test.sh, without its script: that one
# writes a new reference where one is missing. Each patch goes through
# eleven sets of options and is compared with the reference beside it. Called
# from the source directory: two patches name no file, and their references
# show the path the patch was given with.
cd "$SRC"
n=0
bad=0
for pat in ./testing/*.pat; do
  b=${pat%.pat}
  for o in "" -p1 -p9 -f0 -u -k -r1 -r2 -b -R -Rp0; do
    ref=$b$(echo "$o" | sed 's/^-//').ref
    [ -f "$ref" ] || continue
    n=$((n + 1))
    rc=0
    "$X" -e "$T/err" -o "$T/out" $o "$pat" < /dev/null || rc=$?
    if [ "$rc" != 0 ] || ! diff -b "$ref" "$T/out" > "$T/diff"; then
      bad=$((bad + 1))
      echo "differs (status $rc): diffstat $o $pat"
      head -n 6 "$T/diff"
    fi
  done
done
echo "comparisons with a reference: $n, that differ: $bad"
eq "$bad" "0" "the references of the package"
[ "$n" -ge 540 ] || { echo "SMOKE FAIL: only $n comparisons"; exit 1; }
# A patch made here, by HP's diff -c and by GNU's -u, plain and compressed.
cd "$T"
printf 'one\ntwo\nthree\n' > old.txt
printf 'one\n2\nthree\nfour\n' > new.txt
diff -c old.txt new.txt > c.patch || true
/opt/diffutils/bin/diff -u old.txt new.txt > u.patch || true
want=' new.txt |    3 ++-| 1 file changed, 2 insertions(+), 1 deletion(-)|'
eq "$("$X" u.patch | tr '\n' '|')" "$want" "a unified diff"
eq "$("$X" < u.patch | tr '\n' '|')" "$want" "a unified diff on standard input"
eq "$("$X" c.patch | tail -n 1)" " 1 file changed, 1 insertion(+), 2 modifications(!)" "HP's context diff"
/usr/contrib/bin/gzip -c u.patch > u.patch.gz
eq "$("$X" u.patch.gz | tr '\n' '|')" "$want" "a patch in gzip"
for z in bzip2:bz2 xz:xz zstd:zst; do
  d=${z%:*}
  if [ -x "/opt/$d/bin/$d" ]; then
    "/opt/$d/bin/$d" -c u.patch > "u.patch.${z#*:}"
    eq "$("$X" "u.patch.${z#*:}" | tr '\n' '|')" "$want" "a patch in $d"
    rm -f "${T:?}/u.patch.${z#*:}"
  fi
done
for f in err out diff old.txt new.txt c.patch u.patch u.patch.gz; do
  rm -f "${T:?}/$f"
done
cat > "$DOC/README.hpux" << EOF
diffstat $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/diffstat/build.sh
of the hpux-depots repository.

  diff -c old new | diffstat        diffstat -p1 some.patch

It reads the context diffs of HP's diff and the unified diffs of GNU diff and
git. A patch in gzip needs /usr/contrib/bin/gzip, which HP-UX has; one in
bzip2, xz or zstd needs the depot of that name in /opt. DIFFSTAT_GZIP_PATH and
its kind (see diffstat(1)) name other programs.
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

cp "$R/diffstat.psf" "$PSF"
for cs in diffstat.configure diffstat.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/diffstat-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/diffstat-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/diffstat-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/diffstat-build.status
trap - EXIT
