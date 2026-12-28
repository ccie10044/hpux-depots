#!/usr/bin/sh
# Tinyproxy 1.11.3, a small HTTP proxy,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1079 of docs/NEXT-100.md.
#
# Source: https://github.com/tinyproxy/tinyproxy/releases/download/1.11.3/tinyproxy-1.11.3.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# Nothing is started at boot and no settings are installed but a sample. The
# test runs it on 127.0.0.1 for a few requests.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/tinyproxy-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.11.3
TARSUM=f05644fdf1211ba13754a354bebed909b5b39371b12cce8563c46929a75bedf6
TARBALL=/sd/xfer/src/tinyproxy-1.11.3.tar.xz
SRC=/build/src/tinyproxy-1.11.3
STAGE=/build/pkg/tinyproxy-${VER}
DEPOT=/build/depots/tinyproxy-${VER}
PSF=/build/src/tinyproxy.psf
PREFIX=/opt/tinyproxy
P="$STAGE$PREFIX"
X="$P/bin/tinyproxy"
DOC="$P/share/doc/tinyproxy"
T=/build/tmp/tinyproxy-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/tinyproxy-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/tinyproxy.psf $R/tinyproxy.configure $R/tinyproxy.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_REENTRANT"
# With SA_RESTART poll() goes on here after a signal, and it never stops.
sed 's/^#ifdef SA_RESTART$/#if 0/' src/daemon.c > new.c
eq "$(grep -c '^#if 0$' new.c)" "1" "SA_RESTART in daemon.c"
cat new.c > src/daemon.c
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --localstatedir=/var --disable-manpage_support CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$DOC"
cp src/tinyproxy "$P/bin/tinyproxy"
chmod 755 "$P/bin/tinyproxy"
mkdir -p "$P/share/tinyproxy"
cp data/templates/*.html "$P/share/tinyproxy/"
cp etc/tinyproxy.conf "$P/share/tinyproxy/tinyproxy.conf.sample"
chmod 644 "$P"/share/tinyproxy/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cat > "$T/serve.pl" << 'EOF'
use IO::Socket::INET;
my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 8, ReuseAddr => 1) or die; my $q = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1, ReuseAddr => 1); open P, ">", "$ARGV[0].new"; print P $s->sockport, " ", $q->sockport; close P; close $q; rename "$ARGV[0].new", $ARGV[0];
alarm 90;
while (my $c = $s->accept) { my $r = ""; my $l; while (defined($l = <$c>)) { $r .= $l; last if $l =~ /^\r?\n/ } my $v = $r =~ /^Via: /mi ? "via" : "direct"; print $c "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\nhello $v\n"; close $c }
EOF
"$PERL" "$T/serve.pl" "$T/port" &
server=$!
i=0
until [ -s "$T/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { echo "SMOKE FAIL: the server does not start"; exit 1; }; sleep 1; done
read web proxy < "$T/port" || [ -n "$proxy" ]
cat > "$T/conf" << EOF
Port $proxy
Listen 127.0.0.1
Timeout 60
DefaultErrorFile "$P/share/tinyproxy/default.html"
StatFile "$P/share/tinyproxy/stats.html"
LogFile "$T/log"
MaxClients 5
Allow 127.0.0.1
Filter "$T/filter"
FilterDefaultDeny No
EOF
echo '^bad\.example\.invalid$' > "$T/filter"
"$X" -d -c "$T/conf" > "$T/out" 2>&1 &
tp=$!
cat > "$T/get.pl" << 'EOF'
use IO::Socket::INET; my $c; for (1 .. 20) { $c = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $ARGV[0]) and last; sleep 1 } $c or die "no proxy"; print $c "GET $ARGV[1] HTTP/1.0\r\n\r\n"; local $/; $_ = <$c>; /^HTTP\S+ (\d+)/; print "$1 "; print /hello (\w+)/ ? $1 : "-", "\n";
EOF
one=$("$PERL" "$T/get.pl" $proxy "http://127.0.0.1:$web/x") || true
two=$("$PERL" "$T/get.pl" $proxy "http://bad.example.invalid/") || true
kill $tp $server 2> /dev/null || true
i=0
while kill -0 $tp 2> /dev/null; do
  i=$((i + 1))
  [ $i -lt 20 ] || { kill -9 $tp; echo "SMOKE FAIL: it does not stop for SIGTERM"; exit 1; }
  sleep 1
done
echo "ok: SIGTERM stops it"
wait $tp 2> /dev/null || true
wait $server 2> /dev/null || true
[ "$one" = "200 via" ] || cat "$T/out" "$T/log"
eq "$one" "200 via" "a page through the proxy"
eq "$two" "403 -" "a name that the filter refuses"
for f in serve.pl port conf log filter out get.pl; do rm -f "${T:?}/$f"; done
cat > "$DOC/README.hpux" << 'EOF'
Tinyproxy 1.11.3, a small HTTP proxy, for HP-UX 11.11, built with GCC 9.5.0
by recipes/tinyproxy/build.sh of the hpux-depots repository.

  cp /opt/tinyproxy/share/tinyproxy/tinyproxy.conf.sample /etc/tinyproxy.conf
  tinyproxy -d -c /etc/tinyproxy.conf

Set Listen and Allow before others can reach it.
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

cp "$R/tinyproxy.psf" "$PSF"
for cs in tinyproxy.configure tinyproxy.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/tinyproxy-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/tinyproxy-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/tinyproxy-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/tinyproxy-build.status
trap - EXIT
