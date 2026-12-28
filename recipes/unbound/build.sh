#!/usr/bin/sh
# Unbound 1.26.3, a DNS resolver that checks signatures,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1088 of docs/NEXT-100.md.
#
# Source: https://nlnetlabs.nl/downloads/unbound/unbound-1.26.3.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 and expat are linked in. Without threads: it works with processes.
# Nothing is started at boot. The test runs the package's unit tests and its
# replays, in which testbound plays the outside world. No question leaves the
# machine.
#
# The numbers of its questions come from arc4random() of tools/hpuxlibc.sh, with
# a key from prngd or /dev/urandom, and it stops when there is neither. Upstream
# would make do with the clock. No chroot is the default, since prngd's socket is
# not in it. HP's
# inet_pton() refuses an IPv6 address like 64:ff9b::192.0.2.1; the one of the
# package is used.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/unbound-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.26.3
TARSUM=9a5d920d9bfbfda561a9e14fad286f3d76906d037c5a152c75c895539da5df04
TARBALL=/sd/xfer/src/unbound-1.26.3.tar.gz
SRC=/build/src/unbound-1.26.3
STAGE=/build/pkg/unbound-${VER}
DEPOT=/build/depots/unbound-${VER}
PSF=/build/src/unbound.psf
PREFIX=/opt/unbound
P="$STAGE$PREFIX"
X="$P/bin/unbound"
DOC="$P/share/doc/unbound"
T=/build/tmp/unbound-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/unbound-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/unbound.psf $R/unbound.configure $R/unbound.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" /sd/xfer/src/expat-2.11.0.tar.xz $R/unbound-test-random.c; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
CPP0="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

# expat, a static library for this program only.
eq "$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' /sd/xfer/src/expat-2.11.0.tar.xz)" "61e7614b602201c28a189dafee78f5bceaee192bbde46a930752ff09cf5542fa" "sha256 of expat"
/opt/xz/bin/xz -dc /sd/xfer/src/expat-2.11.0.tar.xz > "$T/expat.tar"
mkdir xexpat
"$GTAR" -C xexpat -xf "$T/expat.tar"
rm -f "${T:?}/expat.tar"
EX=$SRC/xexpat/root
cd xexpat/expat-*
/usr/bin/sh ./configure --prefix="$EX" --disable-shared --without-xmlwf --without-examples --without-tests --without-docbook CC="$CC" CFLAGS="-O2" CPPFLAGS="$CPP0 -DO_CLOEXEC=0" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 || { tail -n 20 configure.out; echo "FAIL: configure of expat"; exit 1; }
"$MAKE" > make.out 2>&1 || { grep -E 'error|nsatisf' make.out | head -n 20; tail -n 10 make.out; echo "FAIL: make of expat"; exit 1; }
"$MAKE" install > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
cd "$SRC"
# The programs print the line of configure, which names directories of the build.
sed 's|^cmdln=.*|cmdln="see recipes/unbound/build.sh"|' configure > new.c
eq "$(grep -c '^cmdln="see' new.c)" "1" "the line of configure"
cat new.c > configure
echo "== configure: $(date)"
ac_cv_func_inet_pton=no PKG_CONFIG=/opt/pkgconf/bin/pkg-config /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --localstatedir="$PREFIX/var" --with-conf-file="$PREFIX/etc/unbound.conf" --with-run-dir="$PREFIX/etc" --with-pidfile=/var/run/unbound.pid --with-rootkey-file="$PREFIX/etc/root.key" --with-username="" --with-chroot-dir="" --with-ssl="$SRC/sslroot" --with-libexpat="$EX" --disable-shared --disable-rpath --disable-flto --disable-pie --without-pthreads --without-solaris-threads --without-pyunbound --without-pythonmodule --disable-systemd CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ssl" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 all unittest > make.out 2>&1 || {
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
for f in unbound unbound-anchor unbound-checkconf unbound-control unbound-host; do cp $f "$P/sbin/"; chmod 755 "$P/sbin/$f"; done
mv "$P/sbin/unbound-host" "$P/bin/"
cp doc/unbound-host.1 "$P/share/man/man1/"
cp doc/unbound.conf.5 "$P/share/man/man5/"
for f in unbound unbound-anchor unbound-checkconf unbound-control; do cp doc/$f.8 "$P/share/man/man8/"; done
chmod 644 "$P"/share/man/man[158]/*
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp doc/example.conf "$DOC/"
chmod 644 "$DOC/example.conf"
cp doc/Changelog "$DOC/"
chmod 644 "$DOC/Changelog"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$(grep -c '^#define HAVE_ARC4RANDOM 1' config.h) $(ls getentropy_*.o compat/getentropy_*.o 2> /dev/null | wc -l | tr -d ' ')" "1 0" "random numbers with a key from prngd"
"$CC" -O2 -Wno-deprecated-declarations -I"$SSL/include" -c -o test-random.o $R/unbound-test-random.c
"$MAKE" testbound LIBS="$SRC/test-random.o $(sed -n 's/^LIBS=//p' Makefile)" > testbound.out 2>&1 || { grep -E 'error:|nsatisf|uplicate' testbound.out | head -n 20; tail -n 10 testbound.out; echo "FAIL: make testbound"; exit 1; }
./unittest > unit.out 2>&1 || { tail -n 20 unit.out; echo "SMOKE FAIL: unittest"; exit 1; }
tail -n 1 unit.out
n=0 bad=0
for f in testdata/*.rpl; do
  n=$((n + 1)) rc=0
  "$PERL" -e 'alarm 60; exec @ARGV' ./testbound -p $f > one.out 2>&1 < /dev/null || rc=$?
  if [ $rc != 0 ]; then bad=$((bad + 1)); [ $bad -gt 15 ] || { echo "differs: $f ($rc)"; tail -n 2 one.out; }; fi
done
eq "$bad of $n" "0 of $n" "replays of the package"
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
W=$SRC/w
mkdir "$W"
printf 'server:\n directory: "%s"\n chroot: ""\n username: ""\n pidfile: "%s/pid"\n interface: 127.0.0.1\n port: %s\n use-syslog: no\n do-ip6: no\n module-config: "iterator"\n local-zone: "example.invalid." static\n local-data: "www.example.invalid. A 192.0.2.7"\nremote-control:\n control-enable: no\n' "$W" "$W" "$port" > "$W/u.conf"
"$P/sbin/unbound-checkconf" "$W/u.conf"
"$PERL" -e 'alarm 60; exec @ARGV' "$P/sbin/unbound" -d -c "$W/u.conf" > "$W/log" 2>&1 &
srv=$!
sleep 4
got=$("$PERL" -MIO::Socket::INET -e 'alarm 20; my $s = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $ARGV[0], Proto => "udp"); print $s pack("n6", 7, 0x100, 1, 0, 0, 0) . join("", map { chr(length) . $_ } qw(www example invalid)) . "\0" . pack("nn", 1, 1); $s->recv(my $r, 512); print join(".", unpack("C4", substr($r, -4)))' $port)
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
[ "$got" = 192.0.2.7 ] || cat "$W/log"
eq "$got" "192.0.2.7" "an answer over the network"
cat > "$DOC/README.hpux" << 'EOF'
Unbound 1.26.3, a DNS resolver that checks signatures, for HP-UX 11.11, built with GCC 9.5.0
by recipes/unbound/build.sh of the hpux-depots repository.

  cp /opt/unbound/share/doc/example.conf /opt/unbound/etc/unbound.conf
  unbound-anchor -a /opt/unbound/etc/root.key
  unbound-checkconf; unbound

No user is set (username: ""): it runs as who starts it.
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

cp "$R/unbound.psf" "$PSF"
for cs in unbound.configure unbound.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/unbound-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/unbound-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/unbound-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/unbound-build.status
trap - EXIT
