#!/usr/bin/sh
# Bzip3 1.5.5, packs text tighter than bzip2 and often than xz,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1021 of docs/NEXT-100.md.
#
# Source: https://github.com/iczelia/bzip3/releases/download/1.5.5/bzip3-1.5.5.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The archive has no examples/ to run "make test" on; "make roundtrip" and the
# checks below run.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/bzip3-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.5.5
TARSUM=dc3bd8237178e1a2b99d8dcf1f4aeb3593c723788a9863606e121b40784e596d
TARBALL=/sd/xfer/src/bzip3-1.5.5.tar.gz
SRC=/build/src/bzip3-1.5.5
STAGE=/build/pkg/bzip3-${VER}
DEPOT=/build/depots/bzip3-${VER}
PSF=/build/src/bzip3.psf
PREFIX=/opt/bzip3
P="$STAGE$PREFIX"
X="$P/bin/bzip3"
DOC="$P/share/doc/bzip3"
T=/build/tmp/bzip3-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/bzip3-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/bzip3.psf $R/bzip3.configure $R/bzip3.unconfigure $TOOLS/hpuxlibc.sh /opt/pkgconf/bin/pkg-config; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_REENTRANT -D_FILE_OFFSET_BITS=64"
echo "== configure: $(date)"
PKG_CONFIG=/opt/pkgconf/bin/pkg-config /usr/bin/sh ./configure --prefix="$PREFIX" --disable-shared --disable-arch-native --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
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
cp bzip3 "$P/bin/bzip3"
chmod 755 "$P/bin/bzip3"
cp bunzip3 "$P/bin/bunzip3"
chmod 755 "$P/bin/bunzip3"
cp bz3cat "$P/bin/bz3cat"
chmod 755 "$P/bin/bz3cat"
cp bzip3.1 "$P/share/man/man1/bzip3.1"
chmod 644 "$P/share/man/man1/bzip3.1"
cp bunzip3.1 "$P/share/man/man1/bunzip3.1"
chmod 644 "$P/share/man/man1/bunzip3.1"
cp bz3cat.1 "$P/share/man/man1/bz3cat.1"
chmod 644 "$P/share/man/man1/bz3cat.1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" roundtrip > suite.out 2>&1 || { tail suite.out; echo "SMOKE FAIL: make roundtrip"; exit 1; }
echo "ok: make roundtrip"
for o in "-b 1" "-b 8" "-b 1 -j 2"; do
  "$X" -e $o -c "$CC" > "$T/a.bz3"
  "$X" -t "$T/a.bz3"
  "$X" -d -c "$T/a.bz3" | cmp - "$CC"
  echo "ok: bzip3 $o, $(wc -c < "$T/a.bz3" | tr -d ' ') of $(wc -c < "$CC" | tr -d ' ') bytes"
done
eq "$(cd "$T" && PATH="$P/bin:$PATH" bz3cat a.bz3 | cksum)" "$(cksum < "$CC")" "bz3cat"
"$PERL" -e 'open F, "+<", $ARGV[0]; seek F, 100000, 0; read F, $c, 1; seek F, 100000, 0; print F chr(ord($c) ^ 1); close F' "$T/a.bz3"
rc=0
"$X" -t "$T/a.bz3" > /dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || { echo "SMOKE FAIL: a changed bit passes -t"; exit 1; }
echo "ok: one changed bit is found"
rm -f "${T:?}/a.bz3"
cat > "$DOC/README.hpux" << 'EOF'
bzip3 1.5.5, packs text tighter than bzip2 and often than xz, for HP-UX 11.11, built with GCC 9.5.0
by recipes/bzip3/build.sh of the hpux-depots repository.

  bzip3 -e file                 file.bz3, and file stays
  bzip3 -d file.bz3
  tar -cf - dir | bzip3 > dir.tar.bz3

It takes six times the size of a block (-b, 16 MB) in memory: here -b 32 is
about the most, as a program may have 256 MB of data.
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

cp "$R/bzip3.psf" "$PSF"
for cs in bzip3.configure bzip3.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/bzip3-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/bzip3-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/bzip3-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/bzip3-build.status
trap - EXIT
