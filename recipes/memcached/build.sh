#!/usr/bin/sh
# Memcached 1.6.47, a cache in memory that programs reach over the network,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1086 of docs/NEXT-100.md.
#
# Source: https://www.memcached.org/files/memcached-1.6.47.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# libevent is built and linked in. The xxHash multipliers become volatile, else
# GCC takes minutes for each of them. Threads get 1 MB of stack. Nothing is
# started at boot. The test runs a part of the package's own tests against
# servers on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/memcached-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.6.47
TARSUM=1a8ecf423b528147f8fb7a1ef36228e09e705ca58f8f8aa2efc09e7d43b5b13e
TARBALL=/sd/xfer/src/memcached-1.6.47.tar.gz
SRC=/build/src/memcached-1.6.47
STAGE=/build/pkg/memcached-${VER}
DEPOT=/build/depots/memcached-${VER}
PSF=/build/src/memcached.psf
PREFIX=/opt/memcached
P="$STAGE$PREFIX"
X="$P/bin/memcached"
DOC="$P/share/doc/memcached"
T=/build/tmp/memcached-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/memcached-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/memcached.psf $R/memcached.configure $R/memcached.unconfigure $TOOLS/hpuxlibc.sh /sd/xfer/src/libevent-2.1.13-stable.tar.gz; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_REENTRANT -D_FILE_OFFSET_BITS=64"
CPP0="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

# libevent, a static library for this program only.
eq "$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' /sd/xfer/src/libevent-2.1.13-stable.tar.gz)" "f7e9383b8c0baa81b687e5b5eecc01beefaf1b19b64151d95ed61647fe7a315c" "sha256 of libevent"
/usr/contrib/bin/gzip -dc /sd/xfer/src/libevent-2.1.13-stable.tar.gz > "$T/libevent.tar"
mkdir xlibevent
"$GTAR" -C xlibevent -xf "$T/libevent.tar"
rm -f "${T:?}/libevent.tar"
EV=$SRC/xlibevent/root
cd xlibevent/libevent-*
sed 's/if_index = if_nametoindex(scope + 1);/if_index = 0;/' evutil.c > evutil.c.hpux
mv evutil.c.hpux evutil.c
/usr/bin/sh ./configure --prefix="$EV" --disable-shared --disable-openssl --disable-samples --disable-libevent-regress CC="$CC" CFLAGS="-O2" CPPFLAGS="$CPP0" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 || { tail -n 20 configure.out; echo "FAIL: configure of libevent"; exit 1; }
"$MAKE" > make.out 2>&1 || { grep -E 'error|nsatisf' make.out | head -n 20; tail -n 10 make.out; echo "FAIL: make of libevent"; exit 1; }
"$MAKE" install > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
cd "$SRC"
sh $TOOLS/xxhash-slow.sh xxhash.h
# HP's ld has no -rpath, and libevent is a static library here.
sed 's/ -Wl,-rpath,\$ledir\/lib//' configure > configure.new
eq "$(grep -c -e '-Wl,-rpath,\$ledir' configure.new || true)" "0" "no -rpath in configure"
cat configure.new > configure
echo "== configure: $(date)"
ac_cv_search_pthread_create=-lpthread PKG_CONFIG=/opt/pkgconf/bin/pkg-config /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-libevent="$EV" --disable-docs --disable-coverage --disable-extstore CC="$CC" CFLAGS="-O2 -std=gnu99" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$EV/lib" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 memcached memcached-debug timedrun > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp memcached "$P/bin/memcached"
chmod 755 "$P/bin/memcached"
cp doc/memcached.1 "$P/share/man/man1/memcached.1"
chmod 644 "$P/share/man/man1/memcached.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp doc/protocol.txt "$DOC/"
chmod 644 "$DOC/protocol.txt"
cp scripts/memcached-tool "$DOC/"
chmod 644 "$DOC/memcached-tool"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" -V
# t/maxconns.t opens 1024 connections, two files each: more than the table of
# open files of this whole machine holds. The limit is checked below with sixty.
# One second is a race with a clock that ticks once a second: 3 of 12 runs lost it.
sed 's/^    sleep(1);    # so we can test/    sleep(2);    # so we can test/' t/stats-conns.t > new.c
eq "$(grep -c '^    sleep(2);    # so we can test' new.c)" "1" "a longer wait in t/stats-conns.t"
cat new.c > t/stats-conns.t
n=0 bad=0
for t in 00-startup 64bit bogus-commands cas chunked-items daemonize dash-M evictions expirations flags flush-all flush-items getandtouch getset idle-timeout incrdecr inline_asciihdr item_size_max issue_104 issue_108 issue_14 issue_140 issue_152 issue_163 issue_183 issue_192 issue_22 issue_260 issue_29 issue_3 issue_42 issue_50 issue_61 issue_67 issue_68 issue_70 line-lengths metaget metaget-ext misbehave multiversioning noreply slabhang slabs-reassign2 stats stats-conns stress-memcached touch udp unixsocket verbosity whitespace; do
  [ -f t/$t.t ] || continue
  n=$((n + 1)) rc=0
  "$PERL" -e 'alarm 590; exec @ARGV' "$PERL" t/$t.t > t.out 2>&1 < /dev/null || rc=$?
  if [ $rc != 0 ]; then bad=$((bad + 1)); echo "differs: t/$t.t ($rc)"; grep -v '^ok' t.out | head -n 5; fi
done
eq "$bad of $n" "0 of $n" "test scripts of the package"
ulimit -n 200
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -u root -l 127.0.0.1 -p 0 -U 0 -c 60 -s "$SRC/few.sock" > few.out 2>&1 < /dev/null &
srv=$!
sleep 3
got=$("$PERL" -MIO::Socket::UNIX -e 'alarm 30; my $a = IO::Socket::UNIX->new(Peer => $ARGV[0]) or die "no server"; my @s = map { IO::Socket::UNIX->new(Peer => $ARGV[0]) } 1 .. 50; sleep 2; print $a "stats\r\n"; while (<$a>) { last if /^END/; print $1 > 0 ? "refused" : "none" if /^STAT rejected_connections (\d+)/ }' "$SRC/few.sock")
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
eq "$got" "refused" "more connections than -c allows"
cat > "$DOC/README.hpux" << 'EOF'
memcached 1.6.47, a cache in memory that programs reach over the network, for HP-UX 11.11, built with GCC 9.5.0
by recipes/memcached/build.sh of the hpux-depots repository.

  memcached -l 127.0.0.1 -p 11211 -m 64 -u nobody -d

It has no passwords: let it listen on 127.0.0.1 or on a network that only its
users reach.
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

cp "$R/memcached.psf" "$PSF"
for cs in memcached.configure memcached.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/memcached-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/memcached-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/memcached-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/memcached-build.status
trap - EXIT
