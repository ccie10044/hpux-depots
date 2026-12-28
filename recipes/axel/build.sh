#!/usr/bin/sh
# Axel 2.17.14, downloads a file over several connections,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1076 of docs/NEXT-100.md.
#
# Source: https://github.com/axel-download-accelerator/axel/releases/download/v2.17.14/axel-2.17.14.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 is linked in for https. The test fetches from a server on
# 127.0.0.1. A name like %2e%2e%2fx in an address put the file into another
# directory (CVE-2026-118485, open upstream); only what is behind the last slash
# counts now. HP-UX has no /dev/random: the few random numbers come from
# arc4random_buf() of tools/hpuxlibc.sh.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/axel-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.17.14
TARSUM=938ee7c8c478bf6fcc82359bbf9576f298033e8b13908e53e3ea9c45c1443693
TARBALL=/sd/xfer/src/axel-2.17.14.tar.xz
SRC=/build/src/axel-2.17.14
STAGE=/build/pkg/axel-${VER}
DEPOT=/build/depots/axel-${VER}
PSF=/build/src/axel.psf
PREFIX=/opt/axel
P="$STAGE$PREFIX"
X="$P/bin/axel"
DOC="$P/share/doc/axel"
T=/build/tmp/axel-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/axel-hpuxlibc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
# HP's shell refuses a for with an empty list, which this configure has.
BASH=/opt/bash/bin/bash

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/axel.psf $R/axel.configure $R/axel.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" "$BASH"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$SSL/include -D_FILE_OFFSET_BITS=64 -D_REENTRANT -include termios.h"
"$PERL" -0pi -e 's/(\n\thttp_decode\(axel->filename\);\n)/$1\tif ((s = strrchr(axel->filename, 0x2f)) != NULL)\n\t\tmemmove(axel->filename, s + 1, strlen(s));\n/' src/axel.c
eq "$(grep -c 'strrchr(axel->filename, 0x2f)' src/axel.c)" "1" "the fix for CVE-2026-118485"
# The scanf() of HP-UX has no %jd and leaves the size of the file unset.
for f in http.c ftp.c; do
  sed '/scanf/s/%jd/%lld/' src/$f > new.c
  cat new.c > src/$f
done
eq "$(cat src/*.c | grep scanf | grep -c '%lld') $(cat src/*.c | grep scanf | grep -c '%jd' || true)" "4 0" "the sizes that scanf() reads"
cat > src/random.c << 'EOF'
#include "config.h"
#include "axel.h"

int
axel_rnd_init(void)
{
	return 0;
}

ssize_t
axel_rand64(uint64_t *out)
{
	arc4random_buf(out, sizeof(*out));
	return sizeof(*out);
}
EOF
mkdir ssl
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
echo "== configure: $(date)"
CONFIG_SHELL="$BASH" SSL_CFLAGS="-I$SSL/include" SSL_LIBS="-lssl -lcrypto -lpthread" "$BASH" ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --disable-nls CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ssl" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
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
cp axel "$P/bin/axel"
chmod 755 "$P/bin/axel"
cp doc/axel.1 "$P/share/man/man1/axel.1"
chmod 644 "$P/share/man/man1/axel.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp doc/axelrc.example "$DOC/"
chmod 644 "$DOC/axelrc.example"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$PERL" -e 'srand 1; print pack("N", rand 4294967295) for 1 .. 100000' > "$T/a"
cat > "$T/serve.pl" << 'EOF'
use IO::Socket::INET; use Socket; $SIG{CHLD} = "IGNORE";
my ($file, $port, $log) = @ARGV; open F, "<", $file; binmode F; local $/; my $d = <F>; close F; $/ = "\n";
my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 8, ReuseAddr => 1) or die; open P, ">", "$port.new"; print P $s->sockport; close P; rename "$port.new", $port;
alarm 90;
while (my $c = $s->accept) { my $p = fork; if ($p) { close $c; next } my $r = ""; my $l; while (defined($l = <$c>)) { $r .= $l; last if $l =~ /^\r?\n/ }
  open L, ">>", $log; print L $r =~ /^(\S+)/, " ", $r =~ /^Range: (\S+)/mi ? $1 : "-", "\n"; close L;
  my $n = length $d; my ($a, $b) = (0, $n - 1); my $h = "HTTP/1.1 200 OK\r\n"; if ($r =~ /^Range: bytes=(\d+)-(\d*)/mi) { $a = $1; $b = $2 if length $2; $h = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes $a-$b/$n\r\n" }
  print $c $h, "Accept-Ranges: bytes\r\nConnection: close\r\nContent-Length: ", $b - $a + 1, "\r\n\r\n"; print $c substr($d, $a, $b - $a + 1) unless $r =~ /^HEAD/; close $c; exit }
EOF
"$PERL" "$T/serve.pl" "$T/a" "$T/port" "$T/log" &
server=$!
i=0
until [ -s "$T/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { echo "SMOKE FAIL: the server does not start"; exit 1; }; sleep 1; done
rc=0
HOME=$T no_proxy=127.0.0.1 "$X" -q -n 4 -o "$T/b" "http://127.0.0.1:$(cat "$T/port")/a" || rc=$?
mkdir "$T/d"
(cd "$T/d" && HOME=$T no_proxy=127.0.0.1 "$X" -q -n 1 "http://127.0.0.1:$(cat "$T/port")/x/%2e%2e%2fup.txt") || rc=$?
eq "$(cd "$T" && ls up.txt d/up.txt 2> /dev/null)" "d/up.txt" "%2e%2e%2f in an address does not leave the directory"
rm -f "${T:?}/d/up.txt"
rmdir "$T/d"
kill $server 2> /dev/null || true
wait $server 2> /dev/null || true
eq "$rc" "0" "status"
cmp "$T/a" "$T/b"
eq "$(grep -c 'bytes=[1-9]' "$T/log")" "3" "400,000 bytes over 4 connections: requests that begin inside the file"
"$X" --version | grep 'Axel 2.17.14' > /dev/null
rm -f "${T:?}/a" "${T:?}/b" "${T:?}/port" "${T:?}/log" "${T:?}/serve.pl"
cat > "$DOC/README.hpux" << 'EOF'
Axel 2.17.14, downloads a file over several connections, for HP-UX 11.11, built with GCC 9.5.0
by recipes/axel/build.sh of the hpux-depots repository.

  axel -n 4 https://server/file

It does not know the certificate authorities by itself; SSL_CERT_FILE names a
file with them. --insecure takes any certificate.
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

cp "$R/axel.psf" "$PSF"
for cs in axel.configure axel.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/axel-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/axel-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/axel-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/axel-build.status
trap - EXIT
