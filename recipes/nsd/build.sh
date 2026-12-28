#!/usr/bin/sh
# NSD 4.15.4, a DNS server for zones of one's own,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1089 of docs/NEXT-100.md.
#
# Source: https://www.nlnetlabs.nl/downloads/nsd/nsd-4.15.4.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 is linked in, its own loop of events is used instead of libevent.
# Nothing is started at boot. The test loads a zone and asks a server on
# 127.0.0.1. HP's
# inet_pton() refuses an IPv6 address like 64:ff9b::192.0.2.1; the one of the
# package is used.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nsd-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.15.4
TARSUM=74a095fdb774a157c8aec9009e440fc3d2ba94c4372ae9ed86588c1719d1df2f
TARBALL=/sd/xfer/src/nsd-4.15.4.tar.gz
SRC=/build/src/nsd-4.15.4
STAGE=/build/pkg/nsd-${VER}
DEPOT=/build/depots/nsd-${VER}
PSF=/build/src/nsd.psf
PREFIX=/opt/nsd
P="$STAGE$PREFIX"
X="$P/bin/nsd"
DOC="$P/share/doc/nsd"
T=/build/tmp/nsd-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/nsd-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/nsd.psf $R/nsd.configure $R/nsd.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -D_LARGEFILE64_SOURCE -Dpwrite=pwrite64"
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
# The programs print the line of configure, which names directories of the build.
sed 's|^cmdln=.*|cmdln="see recipes/nsd/build.sh"|' configure > new.c
eq "$(grep -c '^cmdln="see' new.c)" "1" "the line of configure"
cat new.c > configure
echo "== configure: $(date)"
ac_cv_func_inet_pton=no PKG_CONFIG=/opt/pkgconf/bin/pkg-config /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-configdir="$PREFIX/etc" --with-nsd_conf_file="$PREFIX/etc/nsd.conf" --with-dbdir="$PREFIX/var" --with-zonesdir="$PREFIX/etc" --with-pidfile=/var/run/nsd.pid --with-xfrdir=/var/tmp --with-user=nobody --with-ssl="$SRC/sslroot" --with-libevent=no --disable-westmere --disable-haswell --disable-dnstap --disable-ipv6 CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ssl" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 nsd nsd-checkconf nsd-checkzone nsd-control nsd.8 nsd.conf.5 nsd-checkconf.8 nsd-checkzone.8 nsd-control.8 nsd.conf.sample > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
mkdir -p "$P/sbin" "$P/share/man/man5" "$P/share/man/man8"
rmdir "$P/bin" "$P/share/man/man1"
for f in nsd nsd-checkconf nsd-checkzone nsd-control; do cp $f "$P/sbin/"; chmod 755 "$P/sbin/$f"; cp $f.8 "$P/share/man/man8/"; done
cp nsd.conf.5 "$P/share/man/man5/"
chmod 644 "$P"/share/man/man[58]/*
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
cp nsd.conf.sample "$DOC/"
chmod 644 "$DOC/nsd.conf.sample"
cp doc/RELNOTES "$DOC/"
chmod 644 "$DOC/RELNOTES"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$(grep -c '^#define HAVE_ARC4RANDOM 1' config.h) $(ls getentropy*.o compat/getentropy*.o 2> /dev/null | wc -l | tr -d ' ')" "1 0" "random numbers with a key from prngd"
"$P/sbin/nsd" -v 2>&1 | sed -n 1p
W=$SRC/w
mkdir "$W"
cat > "$W/z" << 'EOF'
$ORIGIN example.invalid.
$TTL 3600
@ SOA ns host 1 7200 3600 604800 3600
@ NS ns
ns A 192.0.2.1
www A 192.0.2.7
@ MX 10 mail
mail AAAA 2001:db8::25
txt TXT "a \"quoted\" text" "more"
sig CAA 0 issue "ca.example.invalid"
loc LOC 35 12 0.000 N 101 50 0.000 W 1100m 1m 10m 10m
svc SRV 0 5 5060 www
EOF
"$P/sbin/nsd-checkzone" example.invalid "$W/z"
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
printf 'server:\n ip-address: 127.0.0.1\n port: %s\n server-count: 1\n username: ""\n chroot: ""\n zonesdir: "%s"\n pidfile: "%s/pid"\n xfrdir: "%s"\n xfrdfile: "%s/xfrd"\n zonelistfile: "%s/list"\n cookie-secret-file: "%s/cookie"\nremote-control:\n control-enable: no\nzone:\n name: example.invalid\n zonefile: z\n' "$port" "$W" "$W" "$W" "$W" "$W" "$W" > "$W/n.conf"
"$P/sbin/nsd-checkconf" "$W/n.conf"
"$PERL" -e 'alarm 60; exec @ARGV' "$P/sbin/nsd" -d -c "$W/n.conf" > "$W/log" 2>&1 &
srv=$!
sleep 5
got=$("$PERL" -MIO::Socket::INET -e 'alarm 20; my $s = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $ARGV[0], Proto => "udp"); print $s pack("n6", 7, 0, 1, 0, 0, 0) . join("", map { chr(length) . $_ } qw(www example invalid)) . "\0" . pack("nn", 1, 1); $s->recv(my $r, 512); my ($f, $a) = (unpack("n6", $r))[1, 3]; print index($r, pack("C4", 192, 0, 2, 7)) > 0 ? "found" : "missing", " $a ", $f & 0x400 ? "aa" : ""' $port)
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
[ "$got" = "found 1 aa" ] || cat "$W/log"
eq "$got" "found 1 aa" "an answer over the network"
cat > "$DOC/README.hpux" << 'EOF'
NSD 4.15.4, a DNS server for zones of one's own, for HP-UX 11.11, built with GCC 9.5.0
by recipes/nsd/build.sh of the hpux-depots repository.

  cp /opt/nsd/share/doc/nsd.conf.sample /opt/nsd/etc/nsd.conf
  nsd-checkconf /opt/nsd/etc/nsd.conf; nsd-checkzone example.com file; nsd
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

cp "$R/nsd.psf" "$PSF"
for cs in nsd.configure nsd.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/nsd-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/nsd-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nsd-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nsd-build.status
trap - EXIT
