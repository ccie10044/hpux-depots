#!/usr/bin/sh
# Siege 4.2.2, puts load on a web server and measures it,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1085 of docs/NEXT-100.md.
#
# Source: https://download.joedog.org/siege/siege-4.2.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 and zlib are linked in. The test asks a server on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/siege-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.2.2
TARSUM=c0d5bfac11086aeb3828888a71bf276ed54c9fa0f0af2ead981d2b2fa242141b
TARBALL=/sd/xfer/src/siege-4.2.2.tar.gz
SRC=/build/src/siege-4.2.2
STAGE=/build/pkg/siege-${VER}
DEPOT=/build/depots/siege-${VER}
PSF=/build/src/siege.psf
PREFIX=/opt/siege
P="$STAGE$PREFIX"
X="$P/bin/siege"
DOC="$P/share/doc/siege"
T=/build/tmp/siege-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/siege-hpuxlibc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
Z=/build/pkg/zlib-1.4/opt/zlib
[ -f "$Z/lib/libz.a" ] || Z=/opt/zlib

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/siege.psf $R/siege.configure $R/siege.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" "$Z/lib/libz.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$SSL/include -I$Z/include -D_REENTRANT -D_FILE_OFFSET_BITS=64"
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
ln -s "$Z/lib/libz.a" ssl/libz.a
# The way for HP-UX without pthread_cancel does not compile any more; 11.11
# has that call.
sed 's/^#if defined(hpux) || defined(__hpux) || defined(WINDOWS)$/#if defined(WINDOWS)/' src/browser.c > new.c
eq "$(grep -c '^#if defined(WINDOWS)$' new.c)" "1" "pthread_cancel in browser.c"
cat new.c > src/browser.c
sed 's/^#if defined(hpux) || defined(__hpux)$/#if 0/' src/crew.c > new.c
eq "$(grep -c '^#if 0$' new.c)" "1" "pthread_cancel in crew.c"
cat new.c > src/crew.c
# A thread gets 64 KB of stack here, http_read() alone wants 384 KB, and the
# first answer of a server ended in a bus error.
sed 's/^  pthread_attr_init(&scope_attr);$/  pthread_default_stacksize_np(1048576, NULL);/' src/main.c > new.c
eq "$(grep -c '^  pthread_default_stacksize_np(1048576, NULL);$' new.c)" "1" "the stack of a thread"
sed 's/^  pthread_default_stacksize_np(1048576, NULL);$/&~  pthread_attr_init(\&scope_attr);/' new.c | tr '~' '\012' > new2.c
eq "$(grep -c '^  pthread_attr_init(&scope_attr);$' new2.c)" "1" "the attribute in main.c"
cat new2.c > src/main.c
# -b, no delay between the requests, had a delay of up to a second on HP-UX.
sed 's/^#if defined(hpux) || defined(__hpux)$/#if 0/' src/init.c > new.c
eq "$(grep -c '^#if 0$' new.c)" "1" "-b in init.c"
cat new.c > src/init.c
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --disable-shared --with-ssl="$SRC/sslroot" --with-zlib="$Z" CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ssl" LIBS="-lssl -lcrypto -lz -lpthread -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 UUID_LIBS="-lpthread -lhpuxlibc" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
# It starts /bin/siege, and siege2csv.pl by its bare name.
sed -e 's,/bin/siege -f,/opt/siege/bin/siege -f,' -e 's,^siege2csv.pl ,/opt/siege/bin/&,' "$P/bin/bombardment" > new.b
eq "$(grep -c '/opt/siege/bin/siege' new.b)" "2" "the programs in bombardment"
cat new.b > "$P/bin/bombardment"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W" "$W/home"
cat > "$W/serve.pl" << 'EOF'
use IO::Socket::INET; $SIG{PIPE} = "IGNORE"; my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 20, ReuseAddr => 1) or die; open P, ">", "$ARGV[0].new"; print P $s->sockport; close P; rename "$ARGV[0].new", $ARGV[0]; alarm 100;
while (my $c = $s->accept) { my $l; while (defined($l = <$c>)) { last if $l =~ /^\r?\n/ } print $c "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 6\r\nConnection: close\r\n\r\nhello\n"; close $c }
EOF
"$PERL" "$W/serve.pl" "$W/port" > "$W/srv" 2>&1 &
srv=$!
i=0
until [ -s "$W/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { cat "$W/srv"; echo "SMOKE FAIL: the server does not start"; exit 1; }; sleep 1; done
port=$(cat "$W/port")
sed -e 's/^#* *logging = .*/logging = false/' "$P/etc/siegerc" > "$W/rc" 2> /dev/null || sed -e 's/^#* *logging = .*/logging = false/' "$P/etc/siege/siegerc" > "$W/rc"
rc=0
HOME=$W/home "$PERL" -e 'alarm 60; exec @ARGV' "$P/bin/siege" -R "$W/rc" -b -c 3 -r 5 "http://127.0.0.1:$port/" > "$W/out" 2>&1 < /dev/null || rc=$?
# By time: the threads are cancelled when it is up.
trc=0
HOME=$W/home "$PERL" -e 'alarm 60; exec @ARGV' "$P/bin/siege" -R "$W/rc" -b -c 3 -t 3S "http://127.0.0.1:$port/" > "$W/out.t" 2>&1 < /dev/null || trc=$?
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
grep -i 'transactions[":]*[^0-9]*15' "$W/out" > /dev/null || { cat "$W/out"; echo "SMOKE FAIL: siege ($rc)"; exit 1; }
echo "ok: 15 requests of 3 users"
el=$(sed -n 's/^.*[Ee]lapsed[_ ]time[":]*[^0-9]*\([0-9]*\).*$/\1/p' "$W/out.t")
n=$(sed -n 's/^[^A-Za-z]*[Tt]ransactions[":]*[^0-9]*\([0-9]*\).*$/\1/p' "$W/out.t")
[ "$trc" = 0 ] && [ "${el:-99}" -le 6 ] && [ "${n:-0}" -gt 15 ] || { cat "$W/out.t"; echo "SMOKE FAIL: -t 3S ($trc, $el seconds, $n requests)"; exit 1; }
grep -i 'failed[ _]transactions[^0-9]*0$' "$W/out.t" > /dev/null || { tail -n 20 "$W/out.t"; echo "SMOKE FAIL: failed requests"; exit 1; }
echo "ok: -t 3S ends by itself: $el seconds, $n requests"
cat > "$DOC/README.hpux" << 'EOF'
Siege 4.2.2, puts load on a web server and measures it, for HP-UX 11.11, built with GCC 9.5.0
by recipes/siege/build.sh of the hpux-depots repository.

  siege -c 10 -t 30S http://server/     ten users for 30 seconds
  siege.config                          writes ~/.siege/siege.conf

Only against servers of your own.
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

cp "$R/siege.psf" "$PSF"
for cs in siege.configure siege.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/siege-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/siege-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/siege-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/siege-build.status
trap - EXIT
