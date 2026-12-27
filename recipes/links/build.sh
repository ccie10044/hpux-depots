#!/usr/bin/sh
# Links 2.30, a web browser for the terminal with frames and tables,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1078 of docs/NEXT-100.md.
#
# Source: https://links.twibright.com/download/links-2.30.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# Without graphics. OpenSSL 3.5, zlib and bzip2 are linked in. Its configure is
# of autoconf 2.13. The test reads pages from a server on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/links-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.30
TARSUM=c4631c6b5a11527cdc3cb7872fc23b7f2b25c2b021d596be410dadb40315f166
TARBALL=/sd/xfer/src/links-2.30.tar.bz2
SRC=/build/src/links-2.30
STAGE=/build/pkg/links-${VER}
DEPOT=/build/depots/links-${VER}
PSF=/build/src/links.psf
PREFIX=/opt/links
P="$STAGE$PREFIX"
X="$P/bin/links"
DOC="$P/share/doc/links"
T=/build/tmp/links-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/links-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/links.psf $R/links.configure $R/links.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" "$Z/lib/libz.a" /opt/bzip2/lib/libbz2.a $R/lynx-httpd.pl; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$SSL/include -I$Z/include -I/opt/bzip2/include -D_FILE_OFFSET_BITS=64 -D_REENTRANT"
cat > conf-env.sh << 'EOF'
o=
for a do
  case $a in -*) o="$o $a" ;; *=*) n=${a%%=*}; eval "$n=\${a#*=}"; export $n ;; *) o="$o $a" ;; esac
done
exec /usr/bin/sh ./configure $o
EOF
mkdir ssl
for a in "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" "$Z/lib/libz.a" /opt/bzip2/lib/libbz2.a; do ln -s "$a" ssl/; done
echo "== configure: $(date)"
PKG_CONFIG=no /usr/bin/sh conf-env.sh --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-ssl --disable-ssl-pkgconfig --without-x --disable-graphics --without-gpm --without-libevent --without-brotli --without-zstd --without-lzma --without-lzip --without-openmp --without-ipv6 CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ssl" LIBS="-lssl -lcrypto -lz -lbz2 -lpthread -lhpuxlibc" > configure.out 2>&1 ||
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
cp links "$P/bin/links"
chmod 755 "$P/bin/links"
cp links.1 "$P/share/man/man1/links.1"
chmod 644 "$P/share/man/man1/links.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp KEYS "$DOC/"
chmod 644 "$DOC/KEYS"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libbz2.a name the directory it was built in.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W" "$W/home" "$W/www"
echo '<html><head><title>First</title></head><body><h1>Caf&eacute;</h1><table border=1><tr><td>one<td>two</table><a href="/new">next</a></body></html>' > "$W/www/index.html"
echo '<html><body>the new page</body></html>' > "$W/www/new.html"
"$PERL" $R/lynx-httpd.pl "$W/port" "$W/log" "$W/www" 2 > "$W/srv" 2>&1 &
srv=$!
i=0
until [ -s "$W/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { cat "$W/srv"; echo "SMOKE FAIL: the server does not start"; exit 1; }; sleep 1; done
port=$(cat "$W/port")
HOME=$W/home
export HOME
rc=0
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -dump -codepage utf-8 "http://127.0.0.1:$port/" > "$W/out" 2>&1 < /dev/null || rc=$?
[ "$rc" = 0 ] || cat "$W/out"
eq "$rc" "0" "links -dump"
grep "$(printf 'Caf\303\251')" "$W/out" > /dev/null
grep 'one.*two' "$W/out" > /dev/null
echo "ok: an accent and a table"
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -source "http://127.0.0.1:$port/new" 2> /dev/null < /dev/null | grep 'the new page' > /dev/null
echo "ok: links -source"
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
"$X" -version | sed -n 1p
cat > "$DOC/README.hpux" << 'EOF'
Links 2.30, a web browser for the terminal with frames and tables, for HP-UX 11.11, built with GCC 9.5.0
by recipes/links/build.sh of the hpux-depots repository.

  links http://host/            Esc opens the menu, / searches, q ends
  links -dump http://host/      the page as text

-ssl.certificates 0 turns the check of certificates off; SSL_CERT_FILE names a
file with the authorities.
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

cp "$R/links.psf" "$PSF"
for cs in links.configure links.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/links-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/links-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/links-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/links-build.status
trap - EXIT
