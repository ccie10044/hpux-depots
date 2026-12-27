#!/usr/bin/sh
# Iperf 2.2.2, measures what a network carries (TCP and UDP),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1083 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/iperf2/iperf-2.2.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# C and C++; libstdc++ is linked in. Its tests want a bash and a network
# interface of Linux; the checks below run over 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/iperf2-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.2.2
TARSUM=4008e1dc7cdeb68605747e11e954a5b25f4646ab6d71207d979acec5de7d385a
TARBALL=/sd/xfer/src/iperf2-iperf-2.2.2.tar.gz
SRC=/build/src/iperf-2.2.2
STAGE=/build/pkg/iperf2-${VER}
DEPOT=/build/depots/iperf2-${VER}
PSF=/build/src/iperf2.psf
PREFIX=/opt/iperf2
P="$STAGE$PREFIX"
X="$P/bin/iperf2"
DOC="$P/share/doc/iperf2"
T=/build/tmp/iperf2-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/iperf2-hpuxlibc
CXX=/opt/gcc95/bin/g++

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/iperf2.psf $R/iperf2.configure $R/iperf2.unconfigure $TOOLS/hpuxlibc.sh $TOOLS/hpuxcxx.h; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_REENTRANT"
# strtof() and strnlen() come from hpuxlibc.sh. The names of hpuxc99.h are
# macros: a C++ file sees the headers of the C++ library first (hpuxcxx.h).
CXP="-D_HPUX_SOURCE -D_REENTRANT -include $TOOLS/hpuxcxx.h -include $L/hpuxc99.h -I$L/include"
# Its configure sets CFLAGS and CXXFLAGS anew, so they are part of the command.
CC="$CC $CPP"
CPP=""
# HP-UX has no IPV6_TCLASS; the program says so itself before it gets there.
{ echo '#include "headers.h"'; echo '#ifndef IPV6_TCLASS'; echo '#define IPV6_TCLASS 0'; echo '#endif'; cat src/PerfSocket.cpp; } > new.c
cat new.c > src/PerfSocket.cpp
# No if_nametoindex() either: 0 is its answer for a name it does not know.
for f in src/SocketAddr.c src/iperf_multicast_api.c; do
  sed 's/= if_nametoindex([^;]*);/= 0;/' $f > new.c
  eq "$(grep -c 'if_nametoindex(' new.c || true)" "0" "if_nametoindex in $f"
  cat new.c > $f
done
echo "== configure: $(date)"
CXX="$CXX $CXP" /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -static-libstdc++ -static-libgcc" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/iperf "$P/bin/iperf"
chmod 755 "$P/bin/iperf"
cp man/iperf.1 "$P/share/man/man1/iperf.1"
chmod 644 "$P/share/man/man1/iperf.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/iperf
"$X" -v 2>&1 | grep 'iperf version 2.2.2' | cut -c1-60
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
run() {
  what=$1; shift
  "$X" -s -B 127.0.0.1 -p "$port" -P 1 "$@" > "$T/srv" 2>&1 &
  srv=$!
  sleep 2
  rc=0
  "$X" -c 127.0.0.1 -p "$port" -t 3 -f m "$@" > "$T/cli" 2>&1 || rc=$?
  sleep 1
  kill $srv 2> /dev/null || true
  wait $srv 2> /dev/null || true
  [ "$rc" = 0 ] && grep 'Mbits/sec' "$T/cli" > /dev/null || { cat "$T/cli" "$T/srv"; echo "SMOKE FAIL: $what"; exit 1; }
  echo "ok: $what: $(grep 'Mbits/sec' "$T/cli" | tail -n 1 | sed 's/.*sec  *//')"
}
run "TCP"
run "UDP" -u
rm -f "${T:?}/srv" "${T:?}/cli"
cat > "$DOC/README.hpux" << 'EOF'
iperf 2.2.2, measures what a network carries (TCP and UDP), for HP-UX 11.11, built with GCC 9.5.0
by recipes/iperf2/build.sh of the hpux-depots repository.

  iperf -s                      on one machine
  iperf -c machine -t 10        on the other; -u for UDP, -r for both ways

It talks to iperf 2 on the other side, not to iperf3.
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

cp "$R/iperf2.psf" "$PSF"
for cs in iperf2.configure iperf2.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/iperf2-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/iperf2-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/iperf2-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/iperf2-build.status
trap - EXIT
