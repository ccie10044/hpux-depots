#!/usr/bin/sh
# Nuttcp 8.2.2, measures TCP and UDP between two machines,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1084 of docs/NEXT-100.md.
#
# Source: https://www.nuttcp.net/nuttcp/nuttcp-8.2.2.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# The file comes from a mirror of the distributions, because the site of the
# project did not answer; the sum is the same. Without IPv6. The test measures
# 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nuttcp-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=8.2.2
TARSUM=7ead7a89e7aaa059d20e34042c58a198c2981cad729550d1388ddfc9036d3983
TARBALL=/sd/xfer/src/nuttcp-8.2.2.tar.bz2
SRC=/build/src/nuttcp-8.2.2
STAGE=/build/pkg/nuttcp-${VER}
DEPOT=/build/depots/nuttcp-${VER}
PSF=/build/src/nuttcp.psf
PREFIX=/opt/nuttcp
P="$STAGE$PREFIX"
X="$P/bin/nuttcp"
DOC="$P/share/doc/nuttcp"
T=/build/tmp/nuttcp-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/nuttcp-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/nuttcp.psf $R/nuttcp.configure $R/nuttcp.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -DNOIPV6 -DIPV6_TCLASS=0x7fff"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
run "$CC" -O2 -Wall $CPP -c nuttcp-8.2.2.c
run "$CC" -o nuttcp nuttcp-8.2.2.o -L"$L" -lhpuxlibc
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp nuttcp "$P/bin/nuttcp"
chmod 755 "$P/bin/nuttcp"
mkdir -p "$P/share/man/man8"
cp nuttcp.8 "$P/share/man/man8/"
chmod 644 "$P/share/man/man8/nuttcp.8"
rmdir "$P/share/man/man1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp examples.txt "$DOC/"
chmod 644 "$DOC/examples.txt"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" -V 2>&1 | sed -n 1p
set -- $("$PERL" -MIO::Socket::INET -e 'my @s = map { IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1) } 1, 2; print join(" ", map { $_->sockport } @s)')
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -S --nofork -P $1 > srv.out 2>&1 &
srv=$!
sleep 2
for o in "" "-r" "-u -R10m"; do
  rc=0
  "$PERL" -e 'alarm 30; exec @ARGV' "$X" $o -T2 -P $1 -p $2 127.0.0.1 > cli.out 2>&1 || rc=$?
  [ "$rc" = 0 ] && grep 'Mbps' cli.out > /dev/null || { cat cli.out srv.out; kill $srv 2> /dev/null; echo "SMOKE FAIL: nuttcp $o ($rc)"; exit 1; }
  echo "ok: nuttcp $o: $(tail -n 1 cli.out | tr -s ' ')"
done
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
cat > "$DOC/README.hpux" << 'EOF'
nuttcp 8.2.2, measures TCP and UDP between two machines, for HP-UX 11.11, built with GCC 9.5.0
by recipes/nuttcp/build.sh of the hpux-depots repository.

  nuttcp -S                     on one machine (ports 5000 and 5001)
  nuttcp host; nuttcp -r host; nuttcp -u -R100m host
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

cp "$R/nuttcp.psf" "$PSF"
for cs in nuttcp.configure nuttcp.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/nuttcp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/nuttcp-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nuttcp-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nuttcp-build.status
trap - EXIT
