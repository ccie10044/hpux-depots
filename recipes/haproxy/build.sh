#!/usr/bin/sh
# HAProxy 3.5.2, spreads HTTP and TCP connections over servers,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1081 of docs/NEXT-100.md.
#
# Source: https://www.haproxy.org/download/3.5/src/haproxy-3.5.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 and zlib are linked in. One thread: the makefile offers threads only
# with the calls of other systems. HP's headers have a function ultoa and a macro
# sc_flags of their own, both are kept away from HAProxy's. Nothing is started at
# boot. The test runs it between a client and a server on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/haproxy-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.5.2
TARSUM=c20a9f99784f39ca0f198df0220db84ce6be2c80bed7d4cd17c5401c8992b9ea
TARBALL=/sd/xfer/src/haproxy-3.5.2.tar.gz
SRC=/build/src/haproxy-3.5.2
STAGE=/build/pkg/haproxy-${VER}
DEPOT=/build/depots/haproxy-${VER}
PSF=/build/src/haproxy.psf
PREFIX=/opt/haproxy
P="$STAGE$PREFIX"
X="$P/bin/haproxy"
DOC="$P/share/doc/haproxy"
T=/build/tmp/haproxy-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/haproxy-hpuxlibc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/haproxy.psf $R/haproxy.configure $R/haproxy.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" /opt/zlib/lib/libz.a $R/lynx-httpd.pl; do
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
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
ln -s /opt/zlib/lib/libz.a ssl/libz.a
sh $TOOLS/xxhash-slow.sh include/import/xxhash.h
for f in $(grep -l ultoa include/haproxy/*.h src/*.c); do
  /opt/gsed/bin/sed 's/\bultoa\b/ha_ultoa/g' $f > new.c
  cat new.c > $f
done
awk '{ print } /^#include <limits.h>/ { print "#include <signal.h>\n#undef sc_flags" }' include/haproxy/compat.h > new.c
eq "$(grep -c '^#undef sc_flags' new.c)" "1" "sc_flags of signal.h taken away"
cat new.c > include/haproxy/compat.h
# haproxy -vv shows these, without the directories of the build.
sed -e '/-DBUILD_CFLAGS=/s/VERBOSE_CFLAGS/OPT_CFLAGS/' -e '/-DBUILD_OPTIONS=/s/[$](BUILD_OPTIONS)/$(filter-out SSL_% ZLIB_%,$(BUILD_OPTIONS))/' Makefile > new.c
eq "$(grep -c -E 'DBUILD_CFLAGS=.*OPT_CFLAGS|DBUILD_OPTIONS=.*filter-out' new.c)" "2" "what haproxy -vv shows"
cat new.c > Makefile

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
run "$MAKE" TARGET=generic V=1 USE_POLL=1 USE_TPROXY= USE_OBSOLETE_LINKER=1 USE_GETADDRINFO=1 USE_LIBATOMIC= USE_OPENSSL=1 SSL_INC="$SSL/include" SSL_LIB="$SRC/ssl" USE_ZLIB=1 ZLIB_INC=/opt/zlib/include ZLIB_LIB="$SRC/ssl" CC="$CC" OPT_CFLAGS=-O2 DEBUG_CFLAGS= DEFINE="$CPP -D_XOPEN_SOURCE_EXTENDED -Dsuseconds_t=long -DMAP_ANON=MAP_ANONYMOUS -Dllabs=__builtin_llabs" ADDLIB="-L$L -lhpuxlibc /opt/gcc95/lib/libatomic.a" haproxy
[ -x haproxy ] || { grep -E 'error|nsatisf' make.out | head -n 30; echo "FAIL: haproxy"; exit 1; }
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
mkdir -p "$P/sbin"
rmdir "$P/bin"
cp haproxy "$P/sbin/haproxy"
chmod 755 "$P/sbin/haproxy"
# It is compiled with -g, and each object names the directory of the build.
/usr/ccs/bin/strip "$P/sbin/haproxy"
cp doc/haproxy.1 "$P/share/man/man1/haproxy.1"
chmod 644 "$P/share/man/man1/haproxy.1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
cp CHANGELOG "$DOC/"
chmod 644 "$DOC/CHANGELOG"
cp doc/configuration.txt "$DOC/"
chmod 644 "$DOC/configuration.txt"
cp doc/management.txt "$DOC/"
chmod 644 "$DOC/management.txt"
cp doc/intro.txt "$DOC/"
chmod 644 "$DOC/intro.txt"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/sbin/haproxy
"$X" -v | sed -n 1p
"$X" -vv | grep -E '^(Built with (OpenSSL|zlib) version|Available polling)' || true
W=$SRC/w
mkdir "$W" "$W/root"
echo 'from the server behind' > "$W/root/index.html"
cp "$W/root/index.html" "$W/root/new.html"
"$PERL" "$R/lynx-httpd.pl" "$W/port" "$W/httpd.log" "$W/root" 1 > /dev/null 2>&1 &
httpd=$!
n=0
while [ ! -s "$W/port" ] && [ $n -lt 20 ]; do sleep 1; n=$((n + 1)); done
back=$(cat "$W/port")
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
cat > "$W/ha.cfg" << EOF
global
  maxconn 100
defaults
  mode http
  timeout connect 5s
  timeout client 20s
  timeout server 20s
frontend f
  bind 127.0.0.1:$port
  http-request return status 200 content-type text/plain string "from haproxy" if { path /own }
  http-request deny if { path_beg /secret }
  default_backend b
backend b
  http-response set-header X-Through haproxy
  server s 127.0.0.1:$back
EOF
"$X" -c -f "$W/ha.cfg"
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -db -f "$W/ha.cfg" > "$W/log" 2>&1 &
srv=$!
sleep 3
ask() { "$PERL" -MIO::Socket::INET -e 'alarm 20; my $s = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $ARGV[0]) or die "$!\n"; print $s "GET $ARGV[1] HTTP/1.1\r\nHost: example.invalid\r\nConnection: close\r\n\r\n"; print while <$s>' "$port" "$1" | tr -d '\r'; }
ask /own > "$W/1"
ask /secret/x > "$W/2"
ask / > "$W/3"
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
kill $httpd 2> /dev/null || true
wait $httpd 2> /dev/null || true
grep 'from haproxy' "$W/1" > /dev/null || { cat "$W/log" "$W/1"; echo "SMOKE FAIL: an answer of its own"; exit 1; }
eq "$(sed -n 1p "$W/2")" "HTTP/1.1 403 Forbidden" "a path that is closed"
grep 'from the server behind' "$W/3" > /dev/null || { cat "$W/log" "$W/3"; echo "SMOKE FAIL: the server behind"; exit 1; }
eq "$(grep -i -c '^x-through: haproxy' "$W/3")" "1" "a page of the server behind, with a header added"
cat > "$DOC/README.hpux" << 'EOF'
HAProxy 3.5.2, spreads HTTP and TCP connections over servers, for HP-UX 11.11, built with GCC 9.5.0
by recipes/haproxy/build.sh of the hpux-depots repository.

  haproxy -c -f haproxy.cfg     checks a configuration
  haproxy -f haproxy.cfg -D

The manual of the configuration is share/doc/configuration.txt.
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

cp "$R/haproxy.psf" "$PSF"
for cs in haproxy.configure haproxy.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/haproxy-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/haproxy-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/haproxy-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/haproxy-build.status
trap - EXIT
