#!/usr/bin/sh
# Lighttpd 1.4.85, a small web server,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1080 of docs/NEXT-100.md.
#
# Source: https://download.lighttpd.net/lighttpd/releases-1.4.x/lighttpd-1.4.85.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# All of its modules are compiled into the program, mod_openssl among them;
# OpenSSL 3.5, PCRE2 and zlib are linked in. Its archive holds no configure, it is
# made here with the autotools of the other depots. Nothing is started at boot.
# The package's tests of single functions are run, and a server on 127.0.0.1 is
# asked for pages; its other tests delete directories and are not run. pread() is
# 32-bit on HP-UX 11.11 whatever the size of off_t is: pread64() is called.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lighttpd-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.4.85
TARSUM=18de51b393bac4a6827879e1a7ff377c169e414bae92cd245091d80fc2601d13
TARBALL=/sd/xfer/src/lighttpd-1.4.85.tar.xz
SRC=/build/src/lighttpd-1.4.85
STAGE=/build/pkg/lighttpd-${VER}
DEPOT=/build/depots/lighttpd-${VER}
PSF=/build/src/lighttpd.psf
PREFIX=/opt/lighttpd
P="$STAGE$PREFIX"
X="$P/bin/lighttpd"
DOC="$P/share/doc/lighttpd"
T=/build/tmp/lighttpd-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/lighttpd-hpuxlibc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
PC=/opt/pcre2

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/lighttpd.psf $R/lighttpd.configure $R/lighttpd.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" "$PC/lib/libpcre2-8.a" /opt/zlib/lib/libz.a /opt/autoconf/bin/autoreconf /opt/automake/bin/automake /opt/libtool/bin/libtoolize /opt/gm4/bin/m4 /opt/pkgconf/share/aclocal/pkg.m4; do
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
/opt/xz/bin/xz -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -D_LARGEFILE64_SOURCE -Dpread=pread64 -Dpwrite=pwrite64 -I$SSL/include -I/opt/zlib/include -I$PC/include"
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
ln -s /opt/zlib/lib/libz.a ssl/libz.a
ln -s "$PC/lib/libpcre2-8.a" ssl/libpcre2-8.a
MODS="access accesslog ajp13 alias auth authn_file cgi deflate dirlisting evhost expire extforward fastcgi indexfile openssl proxy redirect rewrite rrdtool scgi setenv simple_vhost sockproxy ssi staticfile status userdir vhostdb webdav"
for m in $MODS; do
  [ -f src/mod_$m.c ] || { echo "FAIL: no src/mod_$m.c"; exit 1; }
  echo "PLUGIN_INIT(mod_$m)"
done > src/plugin-static.h
# The values of poll() here. The program compares them with sys/poll.h at its start.
awk '/^#elif defined.__QNX__/ && !n++ {
  print "#elif defined(__hpux)"
  print "#define FDEVENT_IN     (0x0040 | 0x0080)"
  print "#define FDEVENT_PRI    0x0002"
  print "#define FDEVENT_OUT    0x0100"
  print "#define FDEVENT_ERR    0x0008"
  print "#define FDEVENT_HUP    0x0010"
  print "#define FDEVENT_NVAL   0x0020"
  print "#define FDEVENT_RDHUP  0x2000"
  print ""
} { print }' src/fdevent.h > new.c
eq "$(grep -c '^#elif defined(__hpux)' new.c)" "1" "the values of poll()"
cat new.c > src/fdevent.h
# With the modules inside, this test wants the type of a module: it is in plugin.h.
sed 's/^#include "base_decls.h".*/#include "plugin.h"/' src/t/test_mod.c > new.c
eq "$(grep -c '^#include "plugin.h"' new.c)" "1" "the header of the test of the modules"
cat new.c > src/t/test_mod.c
eq "$(grep -c '^lighttpd_SOURCES += mod_openssl.c' src/Makefile.am)" "1" "mod_openssl among the sources"
(
  PATH=/opt/autoconf/bin:/opt/automake/bin:/opt/libtool/bin:/opt/gm4/bin:$PATH
  ACLOCAL_PATH=/opt/libtool/share/aclocal:/opt/pkgconf/share/aclocal
  M4=/opt/gm4/bin/m4
  export PATH ACLOCAL_PATH M4
  autoreconf --force --install > autoreconf.out 2>&1
) || { tail -n 30 autoreconf.out; echo "FAIL: autoreconf"; exit 1; }
echo "== configure: $(date)"
LIGHTTPD_STATIC=yes CC_FOR_BUILD="$CC" CFLAGS_FOR_BUILD=-O2 LDFLAGS_FOR_BUILD="-L$L" PCRE2_CFLAGS="-I$PC/include -DPCRE2_CODE_UNIT_WIDTH=8" PCRE2_LIBS="$SRC/ssl/libpcre2-8.a" /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --enable-static --disable-shared --with-openssl --with-openssl-includes="$SSL/include" --with-openssl-libs="$SRC/ssl" --with-pcre2 --with-zlib --without-zstd --without-brotli --without-bzip2 --without-lua --without-libxml --without-sqlite CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ssl" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 -C src parsers versionstamp lighttpd lighttpd-angel > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
mkdir -p "$P/sbin" "$P/share/man/man8" "$P/etc"
rmdir "$P/bin" "$P/share/man/man1"
for f in lighttpd lighttpd-angel; do cp src/$f "$P/sbin/"; chmod 755 "$P/sbin/$f"; cp doc/$f.8 "$P/share/man/man8/"; done
chmod 644 "$P"/share/man/man8/*
rmdir "$P/etc"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp doc/config/lighttpd.annotated.conf "$DOC/"
chmod 644 "$DOC/lighttpd.annotated.conf"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/sbin/lighttpd
"$X" -v | sed -n 1p
"$MAKE" -C src check > suite.out 2>&1 || { grep -E '^FAIL|Assert|error' suite.out | head -n 20; tail -n 10 suite.out; echo "SMOKE FAIL: make check"; exit 1; }
grep -E '^PASS|^All .* passed' suite.out
W=$SRC/w
mkdir "$W" "$W/root" "$W/root/dir" "$W/root/cgi"
echo 'a page' > "$W/root/index.html"
echo 'below' > "$W/root/dir/file.txt"
printf '#!/usr/bin/sh\nprintf "Content-Type: text/plain\\r\\n\\r\\nfrom $REQUEST_METHOD $QUERY_STRING\\n"\n' > "$W/root/cgi/x.cgi"
chmod 755 "$W/root/cgi/x.cgi"
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
cat > "$W/l.conf" << EOF
server.modules = ("mod_access", "mod_alias", "mod_cgi", "mod_deflate", "mod_rewrite")
server.document-root = "$W/root"
server.bind = "127.0.0.1"
server.port = $port
server.errorlog = "$W/error.log"
index-file.names = ("index.html")
mimetype.assign = (".html" => "text/html", ".txt" => "text/plain")
cgi.assign = (".cgi" => "")
url.rewrite-once = ("^/old/(.*)" => "/dir/\$1")
url.access-deny = ("~")
dir-listing.activate = "enable"
EOF
"$X" -tt -f "$W/l.conf"
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -D -f "$W/l.conf" > "$W/log" 2>&1 &
srv=$!
sleep 3
ask() { "$PERL" -MIO::Socket::INET -e 'alarm 20; my $s = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $ARGV[0]) or die "$!\n"; print $s "GET $ARGV[1] HTTP/1.1\r\nHost: example.invalid\r\nConnection: close\r\n\r\n"; local $/; my $a = <$s>; $a =~ s/\r//g; my ($h, $b) = split /\n\n/, $a, 2; $h =~ s/\n.*//s; $b =~ s/<[^>]*>//g; print "$h|$b"' "$port" "$1"; }
one=$(ask /) two=$(ask /old/file.txt) three=$(ask '/cgi/x.cgi?a=b') four=$(ask /none) five=$(ask /dir/)
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
[ "$one" = "HTTP/1.1 200 OK|a page" ] || cat "$W/log" "$W/error.log"
eq "$one" "HTTP/1.1 200 OK|a page" "a page"
eq "$two" "HTTP/1.1 200 OK|below" "a path that is rewritten"
eq "$three" "HTTP/1.1 200 OK|from GET a=b" "a CGI program"
eq "$(echo "$four" | sed -n 1p | cut -d'|' -f1)" "HTTP/1.1 404 Not Found" "a page that is not there"
eq "$(echo "$five" | grep -c 'file.txt')" "1" "a list of a directory"
cat > "$DOC/README.hpux" << 'EOF'
lighttpd 1.4.85, a small web server, for HP-UX 11.11, built with GCC 9.5.0
by recipes/lighttpd/build.sh of the hpux-depots repository.

  lighttpd -tt -f lighttpd.conf        checks a configuration
  lighttpd -f lighttpd.conf

The modules are inside the program; server.modules still says which are used.
An example is share/doc/lighttpd.annotated.conf.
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
sh $TOOLS/depot-printf.sh -t "$SRC/src"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/lighttpd.psf" "$PSF"
for cs in lighttpd.configure lighttpd.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lighttpd-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lighttpd-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lighttpd-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lighttpd-build.status
trap - EXIT
