#!/bin/sh
# Build netperf 2.7.0, Hewlett-Packard's network benchmark: netperf, and
# netserver for the other end.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
# The depot starts nothing: netserver runs only when somebody starts it. It
# has no authentication, and whoever reaches its port (12865 unless -p names
# another) can make it send and receive.
set -e
VER=2.7.0
SRC=/build/src/netperf-netperf-${VER}
STAGE=/build/pkg/netperf-${VER}
DEPOT=/build/depots/netperf-${VER}
PSF=/build/src/netperf.psf
P="$STAGE/opt/netperf"
T=/build/tmp/netperf-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The check starts servers of its own on the loopback address. SPID is the
# one that runs; a failed build stops it.
SPID=
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/netperf-build.status; [ -z "$SPID" ] || kill "$SPID" > /dev/null 2>&1 || true' EXIT

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# The archive is the tag netperf-2.7.0 of the project's repository, and its
# top directory is netperf-netperf-2.7.0.
"$GTAR" -C /build/src -xzf /sd/xfer/src/netperf-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# netperf was written on HP-UX and needs no change here. It is built as the
# release ships it: the options that configure marks "may affect results"
# (histogram, demo, intervals, burst) stay off, so that its numbers compare
# with those of a netperf built the same way on another system.
# It has no C99 printf format, and where it takes the length that snprintf()
# returns it checks it, so it is not linked with tools/hpuxc99.c.
CC="$CC" CFLAGS="-O2" ./configure --prefix=/opt/netperf
# CPU utilisation (-c, -C) comes from the idle counter of pstat().
grep '^#define USE_PSTAT' config.h > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
mkdir -p "$P/share/doc/netperf"
# COPYING goes with every copy: the licence of this release allows
# redistribution for non-commercial purposes, with the copyright notice.
cp COPYING README README.hpux Release_Notes "$P/share/doc/netperf/"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# positive <text> <what>: the text is one number above zero.
positive() {
  if ! perl -e '$_ = shift; exit(!(/^\s*([0-9]+\.?[0-9]*)\s*$/ && $1 > 0))' "$1"; then
    echo "SMOKE FAIL: $2: got [$1], want a number above zero"
    exit 1
  fi
}
# field <n> <line>: the nth word of the line.
field() {
  echo "$2" | awk -v n="$1" '{ print $n }'
}
# Smoke test from the staged tree, over 127.0.0.1, two seconds a test.
X="$P/bin/netperf"
NS="$P/bin/netserver"
PORT=$(expr 20000 + $$ % 20000)
mkdir -p "$T"
cd "$T"
eq "$("$X" -V)" "Netperf version $VER" "netperf -V"
eq "$("$NS" -V)" "Netperf version $VER" "netserver -V"

# A netserver that stays in the foreground (-D). -N: no debug file; without
# it each netserver process leaves an empty /tmp/netserver.debug_<pid>.
"$NS" -D -N -4 -L 127.0.0.1 -p "$PORT" > server.out 2>&1 &
SPID=$!
sleep 2
# run <test> [test options]: one test, the result lines only (-P 0).
run() {
  t=$1
  shift
  "$X" -H 127.0.0.1 -p "$PORT" -4 -P 0 -l 2 -t "$t" "$@"
}
# -v 0 prints the one number: megabits a second, or transactions a second.
positive "$(run TCP_STREAM -v 0)" "TCP_STREAM"
positive "$(run TCP_RR -v 0)" "TCP_RR"
positive "$(run UDP_RR -v 0)" "UDP_RR"
positive "$(run TCP_MAERTS -v 0)" "TCP_MAERTS, the server sends"
positive "$(run TCP_CRR -v 0)" "TCP_CRR, a connection for each transaction"
# HP's sendfile(): the file is this program.
positive "$(run TCP_SENDFILE -v 0 -F "$X")" "TCP_SENDFILE"
# The full line of a stream test: socket sizes, message size, time, rate.
line=$(run TCP_STREAM -- -m 8192 | grep '[0-9]' || true)
eq "$(echo "$line" | wc -l | tr -d ' ')" "1" "result lines of TCP_STREAM"
eq "$(field 3 "$line")" "8192" "the message size of TCP_STREAM -m 8192"
positive "$(field 5 "$line")" "the rate of TCP_STREAM -m 8192"
# Request and response sizes.
line=$(run TCP_RR -- -r 1024,4096 | grep '[0-9]' | head -1 || true)
eq "$(field 3 "$line") $(field 4 "$line")" "1024 4096" "the sizes of TCP_RR -r 1024,4096"
positive "$(field 6 "$line")" "the rate of TCP_RR -r 1024,4096"
# UDP_STREAM: what was sent, with no error, and what arrived.
run UDP_STREAM -- -m 1024 | grep '[0-9]' > udp.out || true
eq "$(wc -l < udp.out | tr -d ' ')" "2" "result lines of UDP_STREAM"
line=$(head -1 udp.out)
eq "$(field 2 "$line")" "1024" "the message size of UDP_STREAM"
positive "$(field 4 "$line")" "messages sent by UDP_STREAM"
eq "$(field 5 "$line")" "0" "send errors of UDP_STREAM"
positive "$(field 3 "$(tail -1 udp.out)")" "messages received in UDP_STREAM"
# The omni test with named results, and the CPU utilisation of both ends.
"$X" -H 127.0.0.1 -p "$PORT" -4 -l 2 -c -C -t omni -- -d rr \
  -k THROUGHPUT,THROUGHPUT_UNITS,PROTOCOL,DIRECTION,LOCAL_CPU_UTIL,REMOTE_CPU_UTIL,LOCAL_CPU_METHOD > omni.out
key() {
  sed -n "s/^$1=//p" omni.out
}
positive "$(key THROUGHPUT)" "omni THROUGHPUT"
eq "$(key THROUGHPUT_UNITS)" "Trans/s" "omni THROUGHPUT_UNITS"
eq "$(key PROTOCOL)" "TCP" "omni PROTOCOL"
eq "$(key DIRECTION)" "Send|Recv" "omni DIRECTION"
# I is netperf's letter for the idle counter of pstat().
eq "$(key LOCAL_CPU_METHOD)" "I" "omni LOCAL_CPU_METHOD"
for k in LOCAL_CPU_UTIL REMOTE_CPU_UTIL; do
  if ! perl -e '$_ = shift; exit(!(/^[0-9]+\.[0-9]+$/ && $_ >= 0 && $_ <= 100))' "$(key $k)"; then
    echo "SMOKE FAIL: omni $k: got [$(key $k)], want 0 to 100"
    exit 1
  fi
done
# A test name that does not exist is said.
"$X" -H 127.0.0.1 -p "$PORT" -4 -l 1 -t NO_SUCH_TEST > bad.out 2>&1 || true
eq "$(grep -c 'Please verify that you have the correct test name' bad.out)" "1" "the message for an unknown test"
# An option that does not exist: the usage text.
"$X" -Q > usage.out 2>&1 || true
eq "$(grep -c '^Usage: netperf ' usage.out)" "1" "the usage text for a bad option"

# The server is stopped; netperf then says that nobody listens, and fails.
kill "$SPID"
wait "$SPID" || true
SPID=
rc=0
"$X" -H 127.0.0.1 -p "$PORT" -4 -l 1 > none.out 2>&1 || rc=$?
eq "$(grep -c "are you sure there is a netserver listening on 127.0.0.1 at port $PORT" none.out)" "1" "the message without a server"
if [ "$rc" = 0 ]; then
  echo "SMOKE FAIL: netperf without a server ended with status 0"
  exit 1
fi

# netserver as it is normally started: it goes to the background by itself.
# It is started by a short name so that ps, which shows 64 characters of a
# command, shows the port; the process stopped below is the one with this
# port and with init as its parent.
cd "$P/bin"
./netserver -N -4 -L 127.0.0.1 -p "$PORT" > "$T/daemon.out" 2>&1
cd "$T"
sleep 1
UNIX95= ps -e -o pid,ppid,args > ps.out
SPID=$(awk -v a="./netserver -N -4 -L 127.0.0.1 -p $PORT" '$2 == 1 && index($0, a) { print $1 }' ps.out)
case "$SPID" in
  ''|*[!0-9]*)
    echo "SMOKE FAIL: netserver in the background: no single process with port $PORT, parent 1; found [$SPID]"
    SPID=
    exit 1 ;;
esac
positive "$("$X" -H 127.0.0.1 -p "$PORT" -4 -P 0 -v 0 -l 1 -t TCP_RR)" "TCP_RR with netserver in the background"
kill "$SPID"
sleep 1
if kill -0 "$SPID" 2> /dev/null; then
  echo "SMOKE FAIL: netserver $SPID did not end"
  exit 1
fi
SPID=

cd "$SRC"
for f in server.out udp.out omni.out bad.out usage.out none.out daemon.out ps.out; do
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
# No format in the two programs that the 11.11 printf cannot print.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/netperf.psf "$PSF"
for cs in netperf.configure netperf.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/netperf-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/netperf-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/netperf-build.status
trap - EXIT
