#!/bin/sh
# Build GNU time 1.10. HP's time stays time. This one is gtime: a format for
# the figures (-f), a file for them (-o, -a), and with -v everything the
# kernel counts for the command.
# What the kernel of 11.11 does not count is printed as 0: getrusage() gives
# no memory sizes for a finished child, so "Maximum resident set size" and
# the average sizes are always 0. Times, page faults, context switches and
# the exit status are real.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/gtime-build.status' EXIT
VER=1.10
SRC=/build/src/time-${VER}
STAGE=/build/pkg/gtime-${VER}
DEPOT=/build/depots/gtime-${VER}
PSF=/build/src/gtime.psf
P="$STAGE/opt/gtime"
T=/build/tmp/gtime-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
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

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/time-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
# time_getrusage_mem_units=kb: configure knows no unit for HP-UX and warns.
# "kb" is its name for "kilobytes, or always zero", and zero is what 11.11
# gives: a child that held 120 MB was reported with ru_maxrss 0.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-D_PSTAT64" \
  ./configure --prefix=/opt/gtime time_getrusage_mem_units=kb
grep '^#define GETRUSAGE_RETURNS_KB 1$' config.h > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree.
X="$P/bin/time"
mkdir -p "$T"
eq "$("$X" --version | head -1)" "time (GNU Time) $VER" "--version"
# A format, the command's exit status as time's own, and the line about it.
rc=0
"$X" -f "%x|%C" /usr/bin/sh -c "exit 3" > "$T/out" 2> "$T/err" || rc=$?
eq "$rc|$(tr '\n' '|' < "$T/err")" "3|Command exited with non-zero status 3|3|/usr/bin/sh -c exit 3|" "a format and an exit status of 3"
rc=0
"$X" -q -f "%x" /usr/bin/sh -c "exit 3" 2> "$T/err" || rc=$?
eq "$rc|$(tr '\n' '|' < "$T/err")" "3|3|" "-q leaves the line about the status out"
# The command's own output is not touched, and -o keeps the figures apart.
"$X" -o "$T/fig" -f "status %x" /usr/bin/sh -c "echo out; echo err >&2" > "$T/out" 2> "$T/err"
eq "$(cat "$T/out")|$(cat "$T/err")|$(cat "$T/fig")" "out|err|status 0" "-o"
"$X" -a -o "$T/fig" -f "again %x" /usr/bin/true
eq "$(tr '\n' '|' < "$T/fig")" "status 0|again 0|" "-a -o adds to the file"
# -p, the three lines POSIX asks for.
"$X" -p /usr/bin/true 2> "$T/err"
eq "$(sed 's/[0-9][0-9]*\.[0-9][0-9]*/N/' "$T/err" | tr '\n' '|')" "real N|user N|sys N|" "-p"
# Two seconds asleep: the wall clock says two, the processor next to nothing.
"$X" -f "%e %U" /usr/bin/sleep 2 2> "$T/err"
/opt/perl/bin/perl -e '
	my ($e, $u) = split " ", <STDIN>;
	exit(($e >= 1.9 && $e <= 4 && $u < 0.5) ? 0 : 1)' < "$T/err" || {
  echo "SMOKE FAIL: sleep 2 was timed as [$(cat "$T/err")], elapsed and user seconds"
  exit 1
}
# A loop that only computes: user time is most of the elapsed time.
"$X" -f "%e %U %S" /opt/perl/bin/perl -e '$i = 0; $i++ while $i < 3000000' 2> "$T/err"
/opt/perl/bin/perl -e '
	my ($e, $u, $s) = split " ", <STDIN>;
	exit(($u > 0.2 && $u <= $e + 0.05 && $u > $s) ? 0 : 1)' < "$T/err" || {
  echo "SMOKE FAIL: a loop was timed as [$(cat "$T/err")], elapsed, user and system seconds"
  exit 1
}
echo "a loop of three million steps, elapsed user system: $(cat "$T/err")"
# A command that a signal ends, and one that does not exist.
rc=0
"$X" -f "%x" /usr/bin/sh -c 'kill -TERM $$' 2> "$T/err" || rc=$?
eq "$rc|$(head -1 "$T/err")" "143|Command terminated by signal 15" "a command ended by SIGTERM"
rc=0
"$X" /build/tmp/no-such-command 2> "$T/err" || rc=$?
# The message begins with the program's name, which gnulib takes from pstat.
eq "$rc|$(head -1 "$T/err")" "127|time: cannot run /build/tmp/no-such-command: No such file or directory" "a command that does not exist"
# -v: the lines are there, and the page size is the system's.
"$X" -v /usr/bin/true 2> "$T/err"
eq "$(grep -c '^	' "$T/err")" "23" "lines of -v"
eq "$(grep -c "Page size (bytes): $(getconf PAGE_SIZE)\$" "$T/err")" "1" "the page size in -v"
eq "$(grep -c 'Exit status: 0$' "$T/err")" "1" "the exit status in -v"
# For the notes: what the kernel gives for memory. 0 on 11.11.
"$X" -f "NOTE: maximum resident set size of a perl that holds 40 MB, as the kernel reports it: %M KB" \
  /opt/perl/bin/perl -e '$x = "a" x 40000000; print STDERR ""' 2>&1 | tail -n 1

for f in out err fig; do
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
# time is not linked with hpuxc99.c. This reports a format the libc printf
# does not have.
sh /sd/xfer/tools/depot-printf.sh "$P"
# The program name in an error message comes from pstat (see above).
sh /sd/xfer/tools/depot-pstat.sh "$P"

cp /sd/xfer/recipes/gtime.psf "$PSF"
for cs in gtime.configure gtime.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gtime-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gtime-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gtime-build.status
trap - EXIT
