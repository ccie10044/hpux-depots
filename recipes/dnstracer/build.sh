#!/usr/bin/sh
# Dnstracer 1.9, follows a name from server to server to where its data are,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1077 of docs/NEXT-100.md.
#
# Source: https://www.mavetju.org/download/dnstracer-1.9.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The file comes from a mirror of the distributions, because the site of the
# project did not answer; the sum is the same. The test asks a small server on
# 127.0.0.1. No question leaves the machine.
#
# The program believed every length and pointer in a reply, and the name on the
# command line (CVE-2017-9430). packet-check.h looks at a reply as a whole
# first, and packet-check.pl puts it in and closes the other places.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/dnstracer-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.9
TARSUM=2ebc08af9693ba2d9fa0628416f2d8319ca1627e41d64553875d605b352afe9c
TARBALL=/sd/xfer/src/dnstracer-1.9.tar.gz
SRC=/build/src/dnstracer-1.9
STAGE=/build/pkg/dnstracer-${VER}
DEPOT=/build/depots/dnstracer-${VER}
PSF=/build/src/dnstracer.psf
PREFIX=/opt/dnstracer
P="$STAGE$PREFIX"
X="$P/bin/dnstracer"
DOC="$P/share/doc/dnstracer"
T=/build/tmp/dnstracer-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/dnstracer-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/dnstracer.psf $R/dnstracer.configure $R/dnstracer.unconfigure $TOOLS/hpuxlibc.sh $R/dnstracer-packet-check.h $R/dnstracer-packet-check.pl $R/dnstracer-server.pl; do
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
cp $R/dnstracer-packet-check.h packet-check.h
"$PERL" $R/dnstracer-packet-check.pl < dnstracer.c > new.c
cat new.c > dnstracer.c
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-ipv6 CC="$CC" CFLAGS="-O2 -Wall" \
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
cp dnstracer "$P/bin/dnstracer"
chmod 755 "$P/bin/dnstracer"
mkdir -p "$P/share/man/man8"
cp dnstracer.8 "$P/share/man/man8/"
chmod 644 "$P/share/man/man8/dnstracer.8"
rmdir "$P/share/man/man1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" 2>&1 | grep -i 'usage' > /dev/null
echo "ok: the program starts"
rc=0
"$PERL" -e 'alarm 20; exec @ARGV' "$X" -s 127.0.0.1 -r 1 -t 1 -q a www.example.invalid > out.txt 2>&1 || rc=$?
grep 'Tracing to www.example.invalid\[a\] via 127.0.0.1' out.txt > /dev/null || { cat out.txt; echo "SMOKE FAIL: a question to 127.0.0.1 ($rc)"; exit 1; }
echo "ok: a question to 127.0.0.1, where nobody answers"
ask() { "$PERL" -e 'alarm 10; exec @ARGV' "$X" -v -o -s 127.0.0.1 -r 1 -t 2 -q $2 $1.example.invalid > ask.out 2>&1; }
"$PERL" $R/dnstracer-server.pl "$T/ready" 100 > server.out 2>&1 &
srv=$!
i=0
while [ ! -f "$T/ready" ]; do i=$((i + 1)); [ $i -le 20 ] || { cat server.out; echo "SMOKE FAIL: the server for the test"; exit 1; }; sleep 1; done
bad=0
expect() {
  ask $1 $2 || { echo "ends with $?: $1"; bad=1; }
  grep "$3" ask.out > /dev/null || { echo "answer of $1:"; tail -n 5 ask.out; bad=1; }
}
expect ok a 'ok.example.invalid -> 192.0.2.7'
expect txt txt '> first a?.31mb$'
expect type a 'received type is unknown'
expect refer a 'ns.example.invalid .example.invalid. (127.0.0.1) Lame server'
expect loop a 'Malformed reply'
expect long a 'Malformed reply'
expect short a 'Malformed reply'
expect zero a 'Malformed reply'
expect tiny a '127.0.0.1 (127.0.0.1)'
kill $srv
rm -f "$T/ready"
eq "$bad" "0" "good and bad replies of a server on 127.0.0.1"
n=$("$PERL" -e 'print "a" x 3000')
rc=0; "$X" -s 127.0.0.1 $n > ask.out 2>&1 || rc=$?
eq "$rc $(grep -c 'not a name' ask.out)" "1 1" "a name of 3000 letters is refused"
cat > "$DOC/README.hpux" << 'EOF'
dnstracer 1.9, follows a name from server to server to where its data are, for HP-UX 11.11, built with GCC 9.5.0
by recipes/dnstracer/build.sh of the hpux-depots repository.

  dnstracer -s . -4 www.example.com     from the root servers down
  dnstracer -s ns1 -q mx example.com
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

cp "$R/dnstracer.psf" "$PSF"
for cs in dnstracer.configure dnstracer.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/dnstracer-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/dnstracer-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/dnstracer-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/dnstracer-build.status
trap - EXIT
