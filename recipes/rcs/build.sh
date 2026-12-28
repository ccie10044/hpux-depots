#!/usr/bin/sh
# GNU RCS 5.10.1, keeps the versions of single files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1060 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/rcs/rcs-5.10.1.tar.lz
# The sha256 below is the one Homebrew's formula has.
#
# Its programs have the names of those in /usr/bin of HP-UX, so their links in
# /usr/local/bin begin with a g: gci, gco, grcsdiff. The tests of the package
# delete directories recursively; the checks below are this recipe's.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/rcs-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=5.10.1
TARSUM=43ddfe10724a8b85e2468f6403b6000737186f01e60e0bd62fde69d842234cc5
TARBALL=/sd/xfer/src/rcs-5.10.1.tar.lz
SRC=/build/src/rcs-5.10.1
STAGE=/build/pkg/rcs-${VER}
DEPOT=/build/depots/rcs-${VER}
PSF=/build/src/rcs.psf
PREFIX=/opt/rcs
P="$STAGE$PREFIX"
X="$P/bin/rcs"
DOC="$P/share/doc/rcs"
T=/build/tmp/rcs-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/rcs-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/rcs.psf $R/rcs.configure $R/rcs.unconfigure $TOOLS/hpuxc99.sh /opt/diffutils/bin/diff /opt/diffutils/bin/diff3; do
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
/opt/lzip/bin/lzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxc99.sh "$L" "$CC"
cd "$SRC"
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the name, and a 64-bit
# kernel answers a 32-bit question with an error: the name would be "?".
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -D_FILE_OFFSET_BITS=64 -D_LARGEFILE_SOURCE -D_PSTAT64"
# The programs start each other from their own directory, where they begin with g.
sed 's/"$d"rcs SUB/"$d"grcs SUB/' src/sub.TEMPLATE > new.t
grep '"$d"grcs SUB' new.t > /dev/null
cat new.t > src/sub.TEMPLATE
sed 's/meaningful = "rcs"/meaningful = "grcs"/' src/b-peer.c > new.t
grep 'meaningful = "grcs"' new.t > /dev/null
cat new.t > src/b-peer.c
sed 's/meaningful = "merge"/meaningful = "gmerge"/' src/co.c > new.t
grep 'meaningful = "gmerge"' new.t > /dev/null
cat new.t > src/co.c
rm -f new.t
echo "== configure: $(date)"
gl_cv_func_snprintf_retval_c99=no /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" DIFF=/opt/diffutils/bin/diff DIFF3=/opt/diffutils/bin/diff3 ED=/usr/bin/ed CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxc99" > configure.out 2>&1 ||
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
for n in ci co ident merge rcs rcsclean rcsdiff rcsmerge rlog; do cp src/$n "$P/bin/g$n"; cp man/$n.1 "$P/share/man/man1/g$n.1"; done
chmod 755 "$P"/bin/*
chmod 644 "$P"/share/man/man1/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cd "$T"
export LOGNAME=tester
printf 'one\ntwo\nthree\n' > f
"$P/bin/gci" -q -u -t-text -mfirst f
"$P/bin/gco" -q -l f
printf 'one\n2\nthree\n$Id$\n' > f
"$P/bin/gci" -q -u -msecond f
eq "$("$P/bin/grlog" -h f | grep '^head:')" "head: 1.2" "two versions"
eq "$("$P/bin/gco" -q -p1.1 f | tr '\n' ' ')" "one two three " "the first one is still there"
eq "$("$P/bin/gident" f | sed -n 2p | cut -c1-17)" "     \$Id: f,v 1.2" "\$Id\$"
rc=0
"$P/bin/grcsdiff" -q -r1.1 -r1.2 f > d || rc=$?
eq "$rc $(grep -c '^[<>]' d)" "1 3" "rcsdiff"
eq "$("$P/bin/gco" -q -p1.1 -j1.1:1.2 f | sed -n 2p)" "2" "co -j starts gmerge"
eq "$("$P/bin/grcsmerge" -q -p -r1.1 -r1.2 f | sed -n 2p)" "2" "rcsmerge starts gco"
/usr/bin/co -q -p1.2 f,v > g
eq "$(sed -n 2p g)" "2" "co of HP-UX reads its files"
printf 'a\nb\nc\n' > o; printf 'A\nb\nc\n' > x; printf 'a\nb\nC\n' > y
eq "$("$P/bin/gmerge" -p x o y | tr '\n' ' ')" "A b C " "merge"
rm -f f f,v d g o x y
cd "$SRC"
cat > "$DOC/README.hpux" << 'EOF'
GNU RCS 5.10.1, keeps the versions of single files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/rcs/build.sh of the hpux-depots repository.

  gci -u file                   puts a version into file,v
  gco -l file                   takes it out to work on it
  grlog file ; grcsdiff file ; gco -p1.3 file

/usr/bin/ci and the others are HP's own, an older RCS that reads the same
files.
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

cp "$R/rcs.psf" "$PSF"
for cs in rcs.configure rcs.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/rcs-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/rcs-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/rcs-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/rcs-build.status
trap - EXIT
