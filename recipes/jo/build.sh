#!/usr/bin/sh
# jo 1.9 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: makes JSON in a shell
# script, from name=value words. Runs as root on ama-hpux00.
#
# Source: https://github.com/jpmens/jo/releases/download/1.9/jo-1.9.tar.gz
# The sha256 below is the one FreeBSD's distinfo of textproc/jo has.
#
# The package's tests are run by the loop below and not by tests/jo.test,
# which wants the mktemp of GNU.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/jo-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.9
TARSUM=0195cd6f2a41103c21544e99cd9517b0bce2d2dc8cde31a34867977f8a19c79f
TARBALL=/sd/xfer/src/jo-1.9.tar.gz
SRC=/build/src/jo-1.9
STAGE=/build/pkg/jo-${VER}
DEPOT=/build/depots/jo-${VER}
PSF=/build/src/jo.psf
PREFIX=/opt/jo
P="$STAGE$PREFIX"
X="$P/bin/jo"
DOC="$P/share/doc/jo"
T=/build/tmp/jo-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/jo-hpuxc99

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/jo.psf $R/jo.configure $R/jo.unconfigure $TOOLS/hpuxlibc.sh /opt/diffutils/bin/diff; do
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
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxlibc.sh "$C99" "$CC"
cd "$SRC"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="-include $C99/hpuxc99.h -I$C99/include" LDFLAGS="-L$C99" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 jo > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp jo "$X"
chmod 755 "$X"
cp jo.1 "$P/share/man/man1/jo.1"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/jo.1" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" -v)" "jo $VER" "-v"
seen=0
bad=0
for t in tests/jo.??.sh; do
  want=${t%.sh}.exp
  rc=0
  JO="$X" srcdir=. /usr/bin/sh "$t" > test.out 2> test.err || rc=$?
  seen=$((seen + 1))
  if [ ! -f "$want" ]; then
    [ "$rc" = 0 ] || { echo "differs: $t, status $rc"; bad=$((bad + 1)); }
  elif ! cmp -s "$want" test.out; then
    echo "differs: $t, status $rc"
    /opt/diffutils/bin/diff -u "$want" test.out | head -n 12 | cut -c1-200
    head -n 3 test.err
    bad=$((bad + 1))
  fi
done
eq "$seen tests, $bad failed" "27 tests, 0 failed" "the tests of the package"
eq "$("$X" host=sw1 up=true vlans="$("$X" -a 10 20)" big=4294967297 port[n]=22 s="a\"b")" \
  '{"host":"sw1","up":true,"vlans":[10,20],"big":4294967297,"port":{"n":22},"s":"a\"b"}' "an object"
cat > "$DOC/README.hpux" << EOF
jo $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/jo/build.sh of the
hpux-depots repository.

  jo host=sw1 up=true vlans="\$(jo -a 10 20)"
      {"host":"sw1","up":true,"vlans":[10,20]}
  jo -p a=1 b=2                 on several lines

Its answer can go to curl -d @- as it is. recipes/jq of the same repository
reads JSON.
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

cp "$R/jo.psf" "$PSF"
for cs in jo.configure jo.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/jo-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/jo-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/jo-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/jo-build.status
trap - EXIT
