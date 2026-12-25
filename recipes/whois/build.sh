#!/bin/sh
# Build whois 5.6.6, Marco d'Itri's whois client: it knows which server to
# ask for a domain, an address, an AS number or a handle, and follows the
# referral. HP's /usr/bin/whois is a program of 2000 and stays where it is:
# the depot's link in /usr/local/bin is mwhois.
#
# Only the whois program is built; mkpasswd, which shares the source, is
# not. No IDN library and no iconv are used, so
# a name with letters outside ASCII has to be given in its xn-- form, and an
# answer is printed in the bytes the server sent.
#
# What 11.11 needed:
# - The package has no configure; config.h knows Linux, the BSDs and
#   Solaris. HAVE_GETOPT_LONG (with tools/hpux-getopt.c), HAVE_GETADDRINFO
#   and HAVE_REGEXEC are given to make.
# - A declaration of getline(). whois.c calls it in a block that is compiled
#   only for fuzzing, and GCC 9.5 warns of the call it then removes.
# - /opt/perl/bin/perl for the build: seven header files with the server
#   tables are written by perl scripts.
# The configuration file is /opt/whois/etc/whois.conf, and the two manuals
# are changed to say so. The depot installs none; a sample is in
# share/doc/whois.
#
# The smoke test asks only a server of its own on 127.0.0.1
# (recipes/whois/srv.pl) and always names it with -h: without -h whois picks
# a server on the Internet from its tables.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. The test server is stopped.
BG=
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/whois-build.status; [ -z "$BG" ] || kill $BG 2> /dev/null || true' EXIT
VER=5.6.6
SRC=/build/src/whois-${VER}
STAGE=/build/pkg/whois-${VER}
DEPOT=/build/depots/whois-${VER}
PSF=/build/src/whois.psf
P="$STAGE/opt/whois"
T=/build/tmp/whois-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
if [ ! -x /opt/perl/bin/perl ]; then
  echo "REFUSE: no /opt/perl/bin/perl. The build writes its server tables with perl, and the smoke test's server is a perl script."
  exit 1
fi
# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/stage/whois-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
K=/build/stage/whois-compat
sh /sd/xfer/tools/hpux-getopt.sh "$K" "$CC"
cat > "$K/include/whois-hpux.h" << 'EOF'
/* whois.c calls getline() in a block that is compiled out (AFL_MODE). */
#include <stdio.h>
#include <sys/types.h>
ssize_t getline(char **, size_t *, FILE *);
EOF

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/whois-${VER}.tar.gz
cd "$SRC"

CFLAGS="-O2 -Wall" \
  DEFS="-DHAVE_GETOPT_LONG -DHAVE_GETADDRINFO -DHAVE_REGEXEC -include $C99/hpuxc99.h -include $K/include/whois-hpux.h -I$K/include" \
  LDFLAGS="-L$K -L$C99" LIBS="-lhpuxgetopt -lhpuxc99" \
  /opt/gmake/bin/make whois CC="$CC" PERL=/opt/perl/bin/perl PKG_CONFIG=false \
  prefix=/opt/whois CONFIG_FILE=/opt/whois/etc/whois.conf > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
eq "$(grep -c 'implicit declaration' make.out || true)" "0" "functions used without a declaration"
# The call of getline() is gone from the program: the libc has none.
eq "$(/usr/bin/nm -u whois | grep -c getline || true)" "0" "references to getline()"

mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/man/man5" "$P/share/doc/whois"
cp whois "$P/bin/whois"
chmod 755 "$P/bin/whois"
# The manuals name /etc/whois.conf; this build reads /opt/whois/etc/whois.conf.
for m in whois.1 whois.conf.5; do
  s=${m##*.}
  sed 's|/etc/whois\.conf|/opt/whois/etc/whois.conf|g' "$m" > "$P/share/man/man$s/$m"
  chmod 644 "$P/share/man/man$s/$m"
  grep '/opt/whois/etc/whois\.conf' "$P/share/man/man$s/$m" > /dev/null
done
cp README COPYING "$P/share/doc/whois/"
cp whois.conf "$P/share/doc/whois/whois.conf.sample"
chmod 644 "$P"/share/doc/whois/*

# Smoke test from the staged tree.
X="$P/bin/whois"
mkdir -p "$T"
cd "$T"
ulimit -c 0
eq "$("$X" --version | head -1)" "Version $VER." "whois --version"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list"
# The tables the perl scripts wrote are in the program, and so is the path
# of the configuration file. strings -a can print a chance byte in front of
# a string (README), so the names are not anchored on the left.
[ "$(strings -a "$X" | grep -c 'whois\.denic\.de$')" -ge 1 ] ||
  { echo "SMOKE FAIL: whois.denic.de is not in the program: the server tables are missing"; exit 1; }
[ "$(strings -a "$X" | grep -c '/opt/whois/etc/whois\.conf$')" -ge 1 ] ||
  { echo "SMOKE FAIL: /opt/whois/etc/whois.conf is not in the program"; exit 1; }

# A whois server on a port of 127.0.0.1 that the system picks. It answers
# three connections with the bytes it was sent, in hexadecimal.
/opt/perl/bin/perl /sd/xfer/recipes/whois-srv.pl "$T/port" 3 > srv.out 2>&1 &
BG=$!
i=0
while [ ! -f port ] && [ $i -lt 20 ]; do
  sleep 1
  i=$((i + 1))
done
[ -f port ] || { echo "SMOKE FAIL: the test server wrote no port file:"; cat srv.out; exit 1; }
PORT=$(cat port)

# The query is the object and CR LF, as RFC 3912 has it.
eq "$("$X" -h 127.0.0.1 -p "$PORT" example.org | tr -d '\r' | tr '\n' '|')" \
  "% test whois server|query-hex: 6578616d706c652e6f72670d0a|domain: example.org|status: ok|" "an answer from the server on 127.0.0.1"
eq "$("$X" --verbose --host 127.0.0.1 --port "$PORT" "two words" | tr -d '\r' | tr '\n' '|')" \
  'Using server 127.0.0.1.|Query string: "two words"||% test whois server|query-hex: 74776f20776f7264730d0a|domain: two words|status: ok|' "the long options and --verbose"
eq "$(WHOIS_OPTIONS="-h 127.0.0.1 -p $PORT" "$X" opts.example | tr -d '\r' | sed -n 3p)" \
  "domain: opts.example" "options from WHOIS_OPTIONS"
rc=0
wait $BG || rc=$?
BG=
eq "$rc" "0" "exit status of the test server after three queries"
# The server is gone: whois says so and exits 2.
rc=0
out=$("$X" -h 127.0.0.1 -p "$PORT" closed.example 2>&1) || rc=$?
eq "$rc|$out" "2|connect: Connection refused" "whois with no server on the port"
rc=0
"$X" -h 127.0.0.1 -p nosuchservice x > /dev/null 2>&1 || rc=$?
eq "$rc" "2" "exit status for a service name that does not exist"

# The manuals through the pipeline HP's man uses.
for m in man1/whois.1 man5/whois.conf.5; do
  tbl -TX "$P/share/man/$m" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $m"
  grep '/opt/whois/etc/whois.conf' man.txt > /dev/null
done

for f in port srv.out man.err man.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every printf call of the package goes to hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"

cp /sd/xfer/recipes/whois.psf "$PSF"
for cs in whois.configure whois.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/whois-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/whois-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/whois-build.status
trap - EXIT
