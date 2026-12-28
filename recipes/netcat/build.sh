#!/usr/bin/sh
# GNU netcat 0.7.1, reads and writes over TCP and UDP,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1074 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/netcat/netcat/0.7.1/netcat-0.7.1.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# The one with -e left out, as the package has it by default. The test talks to
# itself on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/netcat-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.7.1
TARSUM=b55af0bbdf5acc02d1eb6ab18da2acd77a400bafd074489003f3df09676332bb
TARBALL=/sd/xfer/src/netcat-0.7.1.tar.bz2
SRC=/build/src/netcat-0.7.1
STAGE=/build/pkg/netcat-${VER}
DEPOT=/build/depots/netcat-${VER}
PSF=/build/src/netcat.psf
PREFIX=/opt/netcat
P="$STAGE$PREFIX"
X="$P/bin/netcat"
DOC="$P/share/doc/netcat"
T=/build/tmp/netcat-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/netcat-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/netcat.psf $R/netcat.configure $R/netcat.unconfigure $TOOLS/hpuxlibc.sh $R/netcat-slow.pl; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
# HP-UX has SIOCGLIFCONF with structures of other names than those of Solaris;
# the calls for IPv4 do.
{ sed '/^#ifndef SIOCGLIFCONF$/,$d' src/udphelper.c
  echo '#undef SIOCGLIFCONF'; echo '#undef SIOCGLIFADDR'; echo '#undef SIOCGLIFFLAGS'
  sed -n '/^#ifndef SIOCGLIFCONF$/,$p' src/udphelper.c; } > new.c
eq "$(grep -c SIOCGLIFCONF new.c)" "4" "the calls in udphelper.c"
cat new.c > src/udphelper.c
# A linger time of 0 makes close() throw away what is not sent yet, and the end
# of the input came through while the last block still waited for the line.
sed 's/^  fix_ling\.l_onoff = 1;$/  fix_ling.l_onoff = 0;/' src/network.c > new.c
eq "$(grep -c '^  fix_ling.l_onoff = 0;$' new.c)" "1" "no hard close"
cat new.c > src/network.c
sed 's/^      if (use_stdin || (netcat_mode == NETCAT_TUNNEL))$/      if (nc_main->sendq.len == 0 \&\& (use_stdin || (netcat_mode == NETCAT_TUNNEL)))/' src/core.c > new.c
eq "$(grep -c '^      if (nc_main->sendq.len == 0 && (use_stdin || (netcat_mode == NETCAT_TUNNEL)))$' new.c)" "1" "the end of the input waits"
cat new.c > src/core.c
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --disable-nls CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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
cp src/netcat "$P/bin/netcat"
chmod 755 "$P/bin/netcat"
cp doc/netcat.1 "$P/share/man/man1/netcat.1"
chmod 644 "$P/share/man/man1/netcat.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$PERL" -e 'srand 3; print pack("N", rand 4294967295) for 1 .. 50000' > "$T/a"
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
"$PERL" -e 'alarm 40; exec @ARGV' "$X" -l -s 127.0.0.1 -p "$port" > "$T/b" 2> "$T/err" < /dev/null &
srv=$!
sleep 2
rc=0
"$X" -c 127.0.0.1 "$port" < "$T/a" > /dev/null 2>&1 || rc=$?
wait $srv || true
cmp "$T/a" "$T/b" || { cat "$T/err"; echo "SMOKE FAIL: TCP ($rc)"; exit 1; }
echo "ok: 200,000 bytes over TCP"
eq "$("$PERL" $R/netcat-slow.pl "$X" "$T/a" "$T/b")" "200000 bytes, status 0" "a slow reader"
cmp "$T/a" "$T/b"
"$X" -z -w 3 127.0.0.1 "$port" > /dev/null 2>&1 && { echo "SMOKE FAIL: a closed port is open"; exit 1; }
echo "ok: a closed port (-z)"
rm -f "${T:?}/a" "${T:?}/b" "${T:?}/err"
cat > "$DOC/README.hpux" << 'EOF'
GNU netcat 0.7.1, reads and writes over TCP and UDP, for HP-UX 11.11, built with GCC 9.5.0
by recipes/netcat/build.sh of the hpux-depots repository.

  netcat -l -p 5000 > file      waits; the other side: netcat -c host 5000 < file
  netcat -z -w 3 host 22        only asks whether the port is open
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

cp "$R/netcat.psf" "$PSF"
for cs in netcat.configure netcat.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/netcat-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/netcat-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/netcat-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/netcat-build.status
trap - EXIT
