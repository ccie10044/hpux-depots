#!/usr/bin/sh
# Lzop 1.04, packs files a little and very fast,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1017 of docs/NEXT-100.md.
#
# Source: https://www.lzop.org/download/lzop-1.04.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# LZO 2.10 (recipes/lzo) is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lzop-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.04
TARSUM=7e72b62a8a60aff5200a047eea0773a8fb205caf7acbe1774d95147f305a2f41
TARBALL=/sd/xfer/src/lzop-1.04.tar.gz
SRC=/build/src/lzop-1.04
STAGE=/build/pkg/lzop-${VER}
DEPOT=/build/depots/lzop-${VER}
PSF=/build/src/lzop.psf
PREFIX=/opt/lzop
P="$STAGE$PREFIX"
X="$P/bin/lzop"
DOC="$P/share/doc/lzop"
T=/build/tmp/lzop-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/lzop-hpuxlibc
LZO=/build/pkg/lzo-2.10/opt/lzo
[ -f "$LZO/lib/liblzo2.a" ] || LZO=/opt/lzo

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/lzop.psf $R/lzop.configure $R/lzop.unconfigure $TOOLS/hpuxlibc.sh "$LZO/lib/liblzo2.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$LZO/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$LZO/lib" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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
cp src/lzop "$P/bin/lzop"
chmod 755 "$P/bin/lzop"
cp doc/lzop.1 "$P/share/man/man1/lzop.1"
chmod 644 "$P/share/man/man1/lzop.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
for o in -1 -3 -9; do
  "$X" $o -c "$CC" > "$T/a.lzo"
  "$X" -t "$T/a.lzo"
  "$X" -dc "$T/a.lzo" | cmp - "$CC"
  echo "ok: lzop $o, $(wc -c < "$T/a.lzo" | tr -d ' ') of $(wc -c < "$CC" | tr -d ' ') bytes"
done
"$PERL" -e 'open F, "+<", $ARGV[0]; seek F, 100000, 0; read F, $c, 1; seek F, 100000, 0; print F chr(ord($c) ^ 1); close F' "$T/a.lzo"
rc=0
"$X" -t "$T/a.lzo" > /dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || { echo "SMOKE FAIL: a changed bit passes -t"; exit 1; }
echo "ok: one changed bit is found"
rm -f "${T:?}/a.lzo"
cat > "$DOC/README.hpux" << 'EOF'
lzop 1.04, packs files a little and very fast, for HP-UX 11.11, built with GCC 9.5.0
by recipes/lzop/build.sh of the hpux-depots repository.

  lzop file                     file.lzo, and file stays
  tar -cf - dir | lzop | ssh host 'lzop -d | tar -xf -'

For a slow machine and a fast network: gzip -1 takes several times as long.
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

cp "$R/lzop.psf" "$PSF"
for cs in lzop.configure lzop.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lzop-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lzop-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lzop-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lzop-build.status
trap - EXIT
