#!/bin/sh
# Build iperf 3.22.2, ESnet's network throughput test (the program is iperf3).
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
VER=3.22.2
SRC=/build/src/iperf-${VER}
STAGE=/build/pkg/iperf3-${VER}
DEPOT=/build/depots/iperf3-${VER}
PSF=/build/src/iperf3.psf
P="$STAGE/opt/iperf3"
T=/build/tmp/iperf3-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The check starts servers of its own on the loopback address. SPID is the
# one that runs; a failed build stops it.
SPID=
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/iperf3-build.status; [ -z "$SPID" ] || kill "$SPID" > /dev/null 2>&1 || true' EXIT

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH. The check reads
# iperf3's JSON with the JSON::PP of /opt/perl.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
perl -MJSON::PP -e 1

# iperf3 puts a line together with snprintf() and adds up what it returns,
# and the 11.11 snprintf returns -1 when the output does not fit.
# tools/hpuxc99.c returns the length C99 asks for, and the package is compiled
# so that its printf calls go there.
C99=/build/stage/iperf3-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# The libc has getopt() and no getopt_long(), and every option of iperf3 has
# a long name. tools/hpux-getopt.c is one; its test compares it with glibc's.
# The same directory gets two headers that 11.11 does not have:
#   <sys/select.h>  select() and fd_set are in <sys/types.h> and <sys/time.h>.
#   <endian.h>      iperf3 wants htobe64() and be64toh() from it. HP-UX runs
#                   big-endian on PA-RISC and on Itanium: both do nothing.
K=/build/stage/iperf3-compat
sh /sd/xfer/tools/hpux-getopt.sh "$K" "$CC"
mkdir -p "$K/include/sys"
cat > "$K/include/sys/select.h" << 'EOF'
/* HP-UX 11.11 has no <sys/select.h>: select() and fd_set are in these. */
#include <sys/types.h>
#include <sys/time.h>
EOF
cat > "$K/include/endian.h" << 'EOF'
/* HP-UX has no <endian.h>. HP-UX runs big-endian on PA-RISC and Itanium. */
#ifndef HPUX_ENDIAN_H
#define HPUX_ENDIAN_H
#ifndef LITTLE_ENDIAN
#define LITTLE_ENDIAN 1234
#endif
#ifndef BIG_ENDIAN
#define BIG_ENDIAN 4321
#endif
#ifndef BYTE_ORDER
#define BYTE_ORDER BIG_ENDIAN
#endif
#define htobe64(x) (x)
#define be64toh(x) (x)
#endif
EOF

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/iperf-${VER}.tar.gz
cd "$SRC"

# hpux.patch, three things in src/:
# iperf_util.c  11.11 has no /dev/urandom (the KRNG11i product adds one), and
#   iperf3 ends when it cannot open it. It reads the cookie that names a test
#   and the payload of the streams from there. Without the device both now
#   come from lrand48(), seeded from the clock and the process id: the payload
#   still does not compress, and the cookie is not a secret.
# iperf_util.c, iperf_util.h  a strsignal(): the libc has none.
# iperf_server_api.c  a server started without -4 asks for an IPv6 socket
#   first and falls back to IPv4 when the system says EAFNOSUPPORT. This
#   host, which has no IPv6 address, says EPROTONOSUPPORT (221) to
#   socket(AF_INET6), and iperf3 has no fallback for that error.
/usr/bin/patch -p0 < /sd/xfer/recipes/iperf3-hpux.patch
grep '^hpux_pseudo_random(void \*out, size_t outsize)$' src/iperf_util.c > /dev/null
grep '^#define strsignal iperf_hpux_strsignal$' src/iperf_util.h > /dev/null
grep 'errno == EAFNOSUPPORT || errno == EPROTONOSUPPORT' src/iperf_server_api.c > /dev/null
for f in iperf_util.c iperf_util.h iperf_server_api.c; do
  [ ! -f "src/$f.rej" ]
done

# GCC 9.5 for PA-RISC stores a constant 0 in an atomic variable of 64 bits as
# the status of the floating-point unit (tools/depot-fstd0.pl), and iperf3
# reported 535856 TBytes. The byte counters are set to a 0 that it cannot see.
/opt/perl/bin/perl -pi -e 's/^(\s+(test|rp)->(bytes|blocks)_.*= )0;$/$1iperf_zero;/' src/iperf_api.c
[ "$(grep -c '= iperf_zero;' src/iperf_api.c)" = 9 ]
echo 'static const volatile unsigned long long iperf_zero = 0;' > zero.h
cat zero.h src/iperf_api.c > new.c
cat new.c > src/iperf_api.c
sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# CLOCK_MONOTONIC=CLOCK_REALTIME: 11.11 has only the wall clock, and iperf3
#   does not compile without the name. A clock that is set during a test
#   shows in the figures of that test.
# libatomic.a by path: a 64-bit counter that two threads add to needs
#   __atomic_fetch_add_8 on PA-RISC, and configure would add "-latomic", which
#   is libatomic.sl in the compiler's directory. With the archive in LIBS its
#   first link test passes and it adds nothing.
# PTHREAD_CFLAGS and PTHREAD_LIBS: what links threads on 11.11. Given both,
#   configure tries them first; "-pthread" would also define _POSIX_C_SOURCE.
# ac_cv_func_sendfile=no: HP's sendfile() takes other arguments than the three
#   iperf3 knows, and with it found -Z would be accepted and then fail.
# --disable-shared: iperf3 holds libiperf.
# --without-sctp: no SCTP here. OpenSSL is looked for in the system
#   directories and not found, so the build has no --username authentication;
#   the check below is that it stays so.
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-include $C99/hpuxc99.h -I$K/include -DCLOCK_MONOTONIC=CLOCK_REALTIME" \
  LDFLAGS="-L$C99 -L$K" LIBS="-lhpuxgetopt -lhpuxc99 /opt/gcc95/lib/libatomic.a" \
  PTHREAD_CFLAGS="-D_REENTRANT" PTHREAD_LIBS="-lpthread" \
  ./configure --prefix=/opt/iperf3 --disable-shared --without-sctp ac_cv_func_sendfile=no
grep '^#define HAVE_PTHREAD 1$' src/iperf_config.h > /dev/null
grep '^#define HAVE_STDATOMIC_H 1$' src/iperf_config.h > /dev/null
grep '^#define HAVE_ENDIAN_H 1$' src/iperf_config.h > /dev/null
if grep '^#define HAVE_SSL 1$' src/iperf_config.h > /dev/null; then
  echo "configure found an OpenSSL: the depot would load it from outside /usr/lib"
  exit 1
fi
if grep '^#define HAVE_SENDFILE 1$' src/iperf_config.h > /dev/null; then
  echo "configure took HP's sendfile()"
  exit 1
fi
"$MAKE" -j1
# The package's own tests: timers, units, cookies, the API (and the
# authentication, which has nothing to test without OpenSSL).
"$MAKE" -j1 check
# Only the program and its manual page go into the depot: libiperf.a would
# need the two archives above to link against.
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/iperf3"
cp src/iperf3 "$P/bin/iperf3"
chmod 755 "$P/bin/iperf3"
cp src/iperf3.1 "$P/share/man/man1/iperf3.1"
cp LICENSE "$P/share/doc/iperf3/LICENSE"
cp README.md "$P/share/doc/iperf3/README.md"
cp RELNOTES.md "$P/share/doc/iperf3/RELNOTES.md"
chmod 644 "$P/share/man/man1/iperf3.1" "$P/share/doc/iperf3/LICENSE" "$P/share/doc/iperf3/README.md" "$P/share/doc/iperf3/RELNOTES.md"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# js <file> <perl expression>: the expression's value, with the JSON of the
# file in $j.
js() {
  perl -MJSON::PP -e 'local $/; open(my $f, "<", $ARGV[0]) or die "no $ARGV[0]"; my $j = decode_json(<$f>); my $v = eval $ARGV[1]; die $@ if $@; print defined $v ? $v : "undef", "\n";' "$1" "$2"
}
# serve [options]: a server for one test, on the loopback port of this run.
# It is started without -4 and has to find its own way to IPv4.
serve() {
  "$X" -s -1 -B 127.0.0.1 -p "$PORT" "$@" > "$T/server.out" 2>&1 &
  SPID=$!
  sleep 2
}
# served: the server has ended by itself after its one test, with status 0.
served() {
  rc=0
  wait "$SPID" || rc=$?
  SPID=
  if [ "$rc" != 0 ]; then
    echo "SMOKE FAIL: the server of the $1 test ended with $rc and wrote:"
    cat "$T/server.out"
    exit 1
  fi
}
# Smoke test from the staged tree, over 127.0.0.1. Nothing here uses "dd".
X="$P/bin/iperf3"
PORT=$(expr 20000 + $$ % 20000)
mkdir -p "$T"
cd "$T"
"$X" -v > version.out
cat version.out
eq "$(sed -n 1p version.out | cut -d' ' -f1-2)" "iperf $VER" "iperf3 -v, first line"
eq "$(grep -c '^Optional features available: .*POSIX threads' version.out)" "1" "iperf3 -v lists POSIX threads"
"$X" --version > version2.out
cmp version.out version2.out
"$X" --help > help.out 2>&1
eq "$(grep -c -e '--bidir' help.out)" "1" "--help names --bidir"
rc=0
"$X" --no-such-option > err.out 2>&1 || rc=$?
eq "$rc" "1" "exit status with an option that is not one"
eq "$(grep -c "unrecognized option '--no-such-option'" err.out)" "1" "the message for an option that is not one"

# TCP, two streams, two seconds, in JSON: every stream is a thread, and the
# byte counters are 64-bit atomics that both add to.
serve
"$X" -c 127.0.0.1 -p "$PORT" -t 2 -P 2 -J > tcp.json
served TCP
eq "$(js tcp.json '$j->{start}{version}')" "iperf $VER" "version in the JSON"
eq "$(js tcp.json 'length($j->{start}{cookie})')" "36" "length of the test's cookie"
eq "$(js tcp.json 'scalar(@{$j->{start}{connected}})')" "2" "streams connected"
eq "$(js tcp.json 'exists $j->{error} ? $j->{error} : "none"')" "none" "error in the JSON"
eq "$(js tcp.json '$j->{end}{sum_received}{bytes} > 1000000 ? "yes" : "no: " . $j->{end}{sum_received}{bytes}')" "yes" "more than a megabyte received in two seconds"
eq "$(js tcp.json '$j->{end}{sum_sent}{bytes} >= $j->{end}{sum_received}{bytes} ? "yes" : "no"')" "yes" "sent is not less than received"
eq "$(js tcp.json '$j->{end}{streams}[0]{sender}{bytes} + $j->{end}{streams}[1]{sender}{bytes} == $j->{end}{sum_sent}{bytes} ? "yes" : "no"')" "yes" "the two streams add up to the sum"
eq "$(grep -c "^Server listening on $PORT " server.out)" "1" "the server's first line"
eq "$(grep -c '^Accepted connection from 127\.0\.0\.1, port ' server.out)" "1" "the server's accepted line"

# The counters start again at 0 after a first second that is left out and at
# every interval: no interval of a second holds a terabyte.
serve
"$X" -c 127.0.0.1 -p "$PORT" -t 3 -O 1 -i 1 -J > omit.json
served "TCP with a second left out"
eq "$(js omit.json 'scalar(grep { $_->{sum}{bytes} > 0 && $_->{sum}{bytes} < 1e12 } @{$j->{intervals}}) == scalar(@{$j->{intervals}}) ? "yes" : "no"')" "yes" "bytes of every interval"
eq "$(js omit.json 'scalar(@{$j->{intervals}}) >= 4 ? "yes" : "no"')" "yes" "four intervals"
eq "$(js omit.json '$j->{end}{sum_received}{bytes} < 1e12 && $j->{end}{sum_sent}{bytes} < 1e12 ? "yes" : "no"')" "yes" "the sums"

# The same as text, one stream, one second: the table's last lines.
serve
"$X" -c 127.0.0.1 -p "$PORT" -t 1 > text.out
served text
for end in sender receiver; do
  eq "$(grep -c -E "^\[ +[0-9]+\] +0\.00-[0-9]\.[0-9][0-9] +sec +[0-9.]+ [KMG]?Bytes +[0-9.]+ [KMG]?bits/sec +$end\$" text.out)" "1" "the $end line of the text report"
done
eq "$(grep -c '^iperf Done\.$' text.out)" "1" "iperf Done."

# Reverse: the server sends.
serve
"$X" -c 127.0.0.1 -p "$PORT" -t 2 -R -J > rev.json
served reverse
eq "$(js rev.json '$j->{start}{test_start}{reverse}')" "1" "reverse in the JSON"
eq "$(js rev.json '$j->{end}{sum_received}{bytes} > 1000000 ? "yes" : "no: " . $j->{end}{sum_received}{bytes}')" "yes" "more than a megabyte received in reverse"

# UDP at 2 Mbit/s for two seconds is about 500,000 bytes.
serve
"$X" -c 127.0.0.1 -p "$PORT" -u -b 2M -t 2 -J > udp.json
served UDP
eq "$(js udp.json '$j->{start}{test_start}{protocol}')" "UDP" "protocol in the JSON"
eq "$(js udp.json 'my $b = $j->{end}{sum}{bytes}; $b > 400000 && $b < 600000 ? "yes" : "no: $b"')" "yes" "UDP bytes at 2 Mbit/s for two seconds"
eq "$(js udp.json '$j->{end}{sum}{packets} > 50 ? "yes" : "no"')" "yes" "UDP datagrams counted"
eq "$(js udp.json '$j->{end}{sum}{lost_percent} < 50 ? "yes" : "no: " . $j->{end}{sum}{lost_percent}')" "yes" "UDP loss on the loopback"

# 4,500 MiB is over 4 GB: the byte counts do not wrap at 32 bits. The sender
# stops at the number asked for; the receiver may count one block less.
serve
"$X" -c 127.0.0.1 -p "$PORT" -n 4500M -J > big.json
served 4500M
eq "$(js big.json '$j->{end}{sum_sent}{bytes}')" "4718592000" "bytes sent for -n 4500M"
eq "$(js big.json 'my $r = $j->{end}{sum_received}{bytes}; $r > 4294967296 && $r <= 4718592000 ? "yes" : "no: $r"')" "yes" "bytes received for -n 4500M"

# -D: iperf3's own daemon(), as the libc has none. The server leaves the
# terminal, writes its process id, serves its one test and takes the file away.
"$X" -s -D -1 -B 127.0.0.1 -p "$PORT" -I "$T/daemon.pid" --logfile "$T/daemon.log"
sleep 2
SPID=$(cat daemon.pid)
case "$SPID" in
  ''|*[!0-9]*) echo "SMOKE FAIL: the pid file holds [$SPID]"; SPID=; exit 1 ;;
esac
if ! kill -0 "$SPID" 2> /dev/null; then
  echo "SMOKE FAIL: no process $SPID, which the daemon's pid file names"
  SPID=
  exit 1
fi
"$X" -c 127.0.0.1 -p "$PORT" -t 1 -J > daemon.json
eq "$(js daemon.json '$j->{end}{sum_received}{bytes} > 1000000 ? "yes" : "no"')" "yes" "a test against the daemon"
sleep 3
if kill -0 "$SPID" 2> /dev/null; then
  echo "SMOKE FAIL: the daemon still runs after its one test"
  exit 1
fi
SPID=
[ ! -f daemon.pid ]
eq "$(grep -c 'receiver$' daemon.log)" "1" "the receiver line in the daemon's log"

cd "$SRC"
for f in version.out version2.out help.out err.out server.out tcp.json omit.json text.out rev.json udp.json big.json daemon.json daemon.log; do
  rm -f "${T:?}/$f"
done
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
/opt/perl/bin/perl /sd/xfer/tools/depot-fstd0.pl "$P"

cp /sd/xfer/recipes/iperf3.psf "$PSF"
for cs in iperf3.configure iperf3.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/iperf3-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/iperf3-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/iperf3-build.status
trap - EXIT
