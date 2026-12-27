#!/usr/bin/sh
# Fetchmail 6.6.10, gets mail from POP3 and IMAP servers,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1091 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/fetchmail/branch_6.6/fetchmail-6.6.10.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 is linked in. fetchmailconf (Python) is left out. The test gets two
# letters from a server on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/fetchmail-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=6.6.10
TARSUM=f32f1ecfdb99a243b6f7fef5d1b5f5aeac2bb0a45ce0162552d6063db3b48073
TARBALL=/sd/xfer/src/fetchmail-6.6.10.tar.xz
SRC=/build/src/fetchmail-6.6.10
STAGE=/build/pkg/fetchmail-${VER}
DEPOT=/build/depots/fetchmail-${VER}
PSF=/build/src/fetchmail.psf
PREFIX=/opt/fetchmail
P="$STAGE$PREFIX"
X="$P/bin/fetchmail"
DOC="$P/share/doc/fetchmail"
T=/build/tmp/fetchmail-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/fetchmail-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/fetchmail.psf $R/fetchmail.configure $R/fetchmail.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$SSL/include -D_REENTRANT -DMSG_DONTWAIT=0"
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-nls --with-ssl="$SRC/sslroot" --without-kerberos5 --without-gssapi PYTHON=: CC="$CC" CFLAGS="-O2" \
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
cp fetchmail "$P/bin/fetchmail"
chmod 755 "$P/bin/fetchmail"
cp fetchmail.man "$P/share/man/man1/fetchmail.1"
chmod 644 "$P/share/man/man1/fetchmail.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README.SSL "$DOC/"
chmod 644 "$DOC/README.SSL"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W"
cat > "$W/serve.pl" << 'EOF'
use IO::Socket::INET; my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 2, ReuseAddr => 1) or die; open P, ">", "$ARGV[0].new"; print P $s->sockport; close P; rename "$ARGV[0].new", $ARGV[0]; alarm 100;
my @m = map { "From: a\@example.invalid\r\nTo: b\@example.invalid\r\nSubject: letter $_\r\nMessage-Id: <$_\@example.invalid>\r\n\r\nbody $_\r\n..dot\r\n" } 1, 2;
while (my $c = $s->accept) { print $c "+OK ready\r\n"; my $l; while (defined($l = <$c>)) { $l =~ s/\s+$//; print "$l\n" unless $l =~ /^PASS/;
  if ($l =~ /^CAPA/) { print $c "+OK\r\nUIDL\r\nTOP\r\nUSER\r\n.\r\n" } elsif ($l =~ /^STAT/) { print $c "+OK 2 ", length("@m"), "\r\n" }
  elsif ($l =~ /^LIST (\d)/) { print $c "+OK $1 ", length $m[$1 - 1], "\r\n" } elsif ($l =~ /^LIST/) { print $c "+OK\r\n", map({ "$_ " . length($m[$_ - 1]) . "\r\n" } 1, 2), ".\r\n" }
  elsif ($l =~ /^UIDL (\d)/) { print $c "+OK $1 u$1\r\n" } elsif ($l =~ /^UIDL/) { print $c "+OK\r\n1 u1\r\n2 u2\r\n.\r\n" }
  elsif ($l =~ /^(?:RETR|TOP) (\d)/) { print $c "+OK\r\n$m[$1 - 1].\r\n" } elsif ($l =~ /^LAST/) { print $c "+OK 0\r\n" } elsif ($l =~ /^QUIT/) { print $c "+OK\r\n"; last } else { print $c "+OK\r\n" } } close $c }
EOF
"$PERL" "$W/serve.pl" "$W/port" > "$W/srv" 2>&1 &
srv=$!
i=0
until [ -s "$W/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { cat "$W/srv"; echo "SMOKE FAIL: the server does not start"; exit 1; }; sleep 1; done
port=$(cat "$W/port")
printf 'poll 127.0.0.1 port %s protocol pop3 no dns username "guest" password "letmein" sslproto "" fetchall keep mda "cat >> %s/mail"\n' "$port" "$W" > "$W/rc"
chmod 600 "$W/rc"
rc=0
FETCHMAILHOME=$W HOME=$W "$PERL" -e 'alarm 60; exec @ARGV' "$X" -f "$W/rc" --nosyslog --nodetach > "$W/out" 2>&1 < /dev/null || rc=$?
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
[ "$rc" = 0 ] || cat "$W/out" "$W/srv"
eq "$rc" "0" "a mailbox of 127.0.0.1 (POP3)"
eq "$(grep -c '^Subject: letter [12]' "$W/mail") $(grep -c '^\.dot' "$W/mail")" "2 2" "two letters"
"$X" -V 2>&1 < /dev/null | grep -i 'SSL' | sed -n 1p
cat > "$DOC/README.hpux" << 'EOF'
fetchmail 6.6.10, gets mail from POP3 and IMAP servers, for HP-UX 11.11, built with GCC 9.5.0
by recipes/fetchmail/build.sh of the hpux-depots repository.

  ~/.fetchmailrc (mode 600):
    poll mail.example.com protocol imap username you password secret ssl
  fetchmail -c                  only counts
  fetchmail                     gets the mail and hands it to port 25

For a check of the servers' certificates give sslcertfile, a file with the
authorities; there is none on HP-UX.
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

cp "$R/fetchmail.psf" "$PSF"
for cs in fetchmail.configure fetchmail.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/fetchmail-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/fetchmail-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/fetchmail-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/fetchmail-build.status
trap - EXIT
