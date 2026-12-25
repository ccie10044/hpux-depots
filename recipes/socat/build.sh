#!/bin/sh
# Build socat 1.8.1.3: a relay between two byte streams, each of them a TCP or
# UDP socket, a UNIX socket, a file, a pipe, a terminal or a command. 11.11
# ships nothing like it; HP's telnet is the nearest thing in /usr/bin.
# Without OpenSSL, readline and libwrap, so the depot needs no other depot and
# no start of socat takes a seed from prngd.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# BG is a listener of the checks below, while it runs.
BG=
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command, and a failed build then left no status at all.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/socat-build.status; [ -z "$BG" ] || kill $BG 2> /dev/null || true' EXIT
VER=1.8.1.3
SRC=/build/src/socat-${VER}
STAGE=/build/pkg/socat-${VER}
DEPOT=/build/depots/socat-${VER}
PSF=/build/src/socat.psf
P="$STAGE/opt/socat"
T=/build/tmp/socat-check.$$
# The header every file of socat is compiled with; see below.
H=/build/stage/socat-hpux
# GCC 9.5.0 from recipes/gcc95.
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp "$H"
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/socat-${VER}.tar.gz
cd "$SRC"
grep "^\"$VER\"\$" VERSION > /dev/null
# The manual page comes ready made; its rule would call yodl to make it again.
touch doc/socat.1 doc/socat.html

# --disable-ip6: 11.11 has IPv6 only with an add-on product, and this host has
# no IPv6 address. Without the option a listener asks for both families.
# --disable-openssl: the OPENSSL addresses are left out. With them every start
# of socat would link the OpenSSL depot or carry it, as curl does.
# What 11.11 lacks, found by the first build:
# - <resolv.h> has RES_RETRANS and RES_RETRY and not the limits
#   RES_MAXRETRANS and RES_MAXRETRY, which socat puts in the table of its
#   options res-retrans and res-retry. The values are the ones of glibc.
# - There is no strtoll(), and socat's other branch calls a function
#   "Strtol" that it does not have: the link stopped at "Unsatisfied symbols:
#   Strtol". The libc has __strtoll(), which is what the strtoimax() of
#   <inttypes.h> calls, so configure is told that strtoll() is there
#   (ac_cv_func_strtoll=yes). The header declares __strtoll() itself and does
#   not include <inttypes.h>: on 11.11 that header brings in <wchar.h>,
#   <stdlib.h> and <sys/time.h>, and with their declarations in sight
#   configure's "char strftime ();" is an error. It answered "no" for
#   strftime, select, putenv, strtod, strtol, nanosleep and sigaction, and
#   the build stopped in socat.c at a variable that only exists with
#   sigaction().
# - <net/if6.h> declares if_indextoname(), and the libc has it only with the
#   IPv6 product. configure looks for the declaration alone. Told "no", socat
#   uses its own function, which asks with the SIOCGIFNAME request.
cat > "$H/socat-hpux.h" << 'EOF'
extern long long __strtoll(const char *, char **, int);
#define strtoll(s, e, b) __strtoll(s, e, b)
#define RES_MAXRETRANS 30
#define RES_MAXRETRY 5
EOF
./configure CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $H/socat-hpux.h" --prefix=/opt/socat \
  --disable-openssl --disable-readline --disable-libwrap --disable-ip6 \
  ac_cv_func_strtoll=yes sc_cv_have_prototype_lib_if_indextoname=no
grep '^#define HAVE_STRTOLL 1$' config.h > /dev/null
# No test of configure may have failed on a declaration the header brought.
if grep 'error: conflicting types for' config.log > /dev/null; then
  grep 'error: conflicting types for' config.log | sort -u
  exit 1
fi
if grep '^#define HAVE_PROTOTYPE_LIB_if_indextoname 1$' config.h > /dev/null; then
  echo "configure still takes if_indextoname() from the libc"
  exit 1
fi
# For the log: what configure found of the things that differ on HP-UX.
grep -E '^#define (HAVE_STRTOLL|HAVE_DEV_PTMX|HAVE_OPENPTY|HAVE_GRANTPT|HAVE_UNLOCKPT|HAVE_PTSNAME|HAVE_STRUCT_CMSGHDR|HAVE_STRUCT_MSGHDR_MSGCONTROL|WITH_[A-Z0-9_]*) ' config.h | tr '\n' ' '
echo
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
bad() {
  echo "SMOKE FAIL: $1"
  exit 1
}
# Wait until something listens on TCP port $1 of the loopback address.
listening() {
  i=0
  while ! netstat -an | grep "\.$1 .*LISTEN" > /dev/null; do
    i=`expr $i + 1`
    [ $i -le 30 ] || bad "nothing listens on port $1 after 30 seconds"
    sleep 1
  done
}
# Smoke test from the staged tree, in the scratch directory. Every socat gets
# -T 60, so that one that waits for the other end gives up after a minute.
X="$P/bin/socat"
P1=`expr 20000 + $$ % 20000`
P2=`expr $P1 + 1`
P3=`expr $P1 + 2`
mkdir -p "$T"
cd "$T"
"$X" -V > "$T/v.txt"
sed -n '2,3p' "$T/v.txt"
grep "^socat version $VER " "$T/v.txt" > /dev/null || bad "socat -V does not say version $VER"
grep '#define' "$T/v.txt" | sed 's/^ *#define //' | tr '\n' ' '
echo
for f in WITH_STDIO WITH_FILE WITH_PIPE WITH_UNIX WITH_IP4 WITH_TCP WITH_UDP \
    WITH_LISTEN WITH_EXEC WITH_SYSTEM WITH_PTY WITH_TERMIOS; do
  grep "#define $f 1\$" "$T/v.txt" > /dev/null || bad "socat was built without $f"
done
test -h "$P/bin/socat"
test -x "$P/bin/socat1"
awk 'BEGIN { for (i = 0; i < 6000; i++) print "line " i " of a file that goes through a socket and is compared byte for byte" }' > "$T/big.txt"

# A command through two pipes. sort prints only when its input ends, so the
# answer also shows that the end of the input reached the command.
out=$(printf 'alpha\nbeta\ngamma\n' | "$X" -T 60 -t 10 - EXEC:"/usr/bin/sort -r",pipes | tr '\n' ' ')
eq "$out" "gamma beta alpha " "a command through pipes"
out=$(printf 'alpha\nbeta\ngamma\n' | "$X" -T 60 -t 10 - SYSTEM:"sort -r | tr a-z A-Z",pipes | tr '\n' ' ')
eq "$out" "GAMMA BETA ALPHA " "a shell command line through pipes"
# The same without "pipes" goes through a UNIX socket pair. socat's README
# says that on HP-UX the end of the input does not reach the command that way.
# Reported, not required.
date '+%H:%M:%S'
out=$(printf 'alpha\nbeta\ngamma\n' | "$X" -T 30 -t 5 - EXEC:"/usr/bin/sort -r" 2>&1 | tr '\n' ' ') || true
echo "NOTE: EXEC without pipes printed [$out] at `date '+%H:%M:%S'`"

# A file of 430 KB through TCP, one way.
"$X" -u -T 60 TCP4-LISTEN:$P1,bind=127.0.0.1,reuseaddr CREATE:"$T/tcp.out" &
BG=$!
listening $P1
"$X" -u -T 60 FILE:"$T/big.txt" TCP4:127.0.0.1:$P1
wait $BG || bad "the TCP listener ended with status $?"
BG=
cmp "$T/big.txt" "$T/tcp.out"
echo "TCP: 430 KB arrived the same"

# TCP both ways: the listener hands the connection to a command, and the
# answer comes back when the client has closed its sending side.
"$X" -T 60 -t 10 TCP4-LISTEN:$P2,bind=127.0.0.1,reuseaddr EXEC:"/usr/bin/sort -r",pipes &
BG=$!
listening $P2
out=$(printf 'alpha\nbeta\ngamma\n' | "$X" -T 60 -t 10 - TCP4:127.0.0.1:$P2 | tr '\n' ' ')
wait $BG || bad "the TCP listener with a command ended with status $?"
BG=
eq "$out" "gamma beta alpha " "TCP there and back through a command"

# One UDP datagram. The receiver ends after five seconds without one.
"$X" -u -T 5 UDP4-RECV:$P3,bind=127.0.0.1 CREATE:"$T/udp.out" &
BG=$!
sleep 2
echo "one datagram" | "$X" -u -T 60 - UDP4-SENDTO:127.0.0.1:$P3
wait $BG || true
BG=
eq "$(cat "$T/udp.out")" "one datagram" "UDP"

# The file again through a UNIX stream socket.
"$X" -u -T 60 UNIX-LISTEN:"$T/sock" CREATE:"$T/unix.out" &
BG=$!
i=0
while [ ! -S "$T/sock" ]; do
  i=`expr $i + 1`
  [ $i -le 30 ] || bad "no UNIX socket $T/sock after 30 seconds"
  sleep 1
done
"$X" -u -T 60 FILE:"$T/big.txt" UNIX-CONNECT:"$T/sock"
wait $BG || bad "the UNIX socket listener ended with status $?"
BG=
cmp "$T/big.txt" "$T/unix.out"
echo "UNIX socket: 430 KB arrived the same"

# A command on a pseudo-terminal. On 11.11 a new pty has the settings of a
# terminal that nothing has set up, and becomes a controlling terminal only
# in one way (README, Pseudo-terminals). What socat's own code gets is
# reported here and not required.
cat > "$T/ctty.sh" << 'EOF'
tty
if (echo to-dev-tty > /dev/tty) 2> /dev/null; then echo has-controlling-terminal; else echo no-controlling-terminal; fi
stty -a
EOF
"$X" -u -T 30 -t 5 EXEC:"/usr/bin/sh $T/ctty.sh",pty,setsid,ctty,stderr - > "$T/pty.out" 2>&1 || true
tr -d '\015' < "$T/pty.out" > "$T/pty.txt"
echo "NOTE: on a pty: `head -n 1 "$T/pty.txt"`, `grep -c 'has-controlling-terminal' "$T/pty.txt"` controlling terminal, -istrip `grep -c -e '-istrip' "$T/pty.txt"`, intr `sed -n 's/.*intr = \([^;]*\);.*/\1/p' "$T/pty.txt"`, erase `sed -n 's/.*erase = \([^;]*\);.*/\1/p' "$T/pty.txt"`, kill `sed -n 's/.*kill = \([^;]*\);.*/\1/p' "$T/pty.txt"`"
grep -E 'socat|rror' "$T/pty.txt" | head -n 5 || true

# The two programs that come with it: what this process has open, and what
# the system gives it.
"$P/bin/filan" -s > "$T/filan.out"
grep -c . "$T/filan.out"
"$P/bin/procan" > "$T/procan.out"
grep -i -E '^(process id|process group id|controlling terminal)' "$T/procan.out" || true

cd "$SRC"
rm -f "$T/v.txt" "$T/big.txt" "$T/tcp.out" "$T/udp.out" "$T/unix.out" "$T/sock"
rm -f "$T/ctty.sh" "$T/pty.out" "$T/pty.txt" "$T/filan.out" "$T/procan.out"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# socat picks its printf letters for size_t and the like at configure time
# and is not linked with hpuxc99.c. This reports a program that holds a
# C99-only format and calls the libc printf family.
sh /sd/xfer/tools/depot-printf.sh "$P"
# The three scripts start socat from the directory they are in, or by name.
rc=0
sh /sd/xfer/tools/depot-names.sh "$P" || rc=$?
# 1 is a report; 2 is "nothing was looked at".
[ "$rc" -le 1 ]

cp /sd/xfer/recipes/socat.psf "$PSF"
for cs in socat.configure socat.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/socat-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/socat-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/socat-build.status
trap - EXIT
