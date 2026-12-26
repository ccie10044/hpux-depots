#!/bin/sh
# Build autossh 1.4g. It starts ssh, and starts it again when ssh exits or
# when the tunnel is up and carries nothing: with -M it sends a line through
# a pair of port forwards every poll and expects it back.
#
# The ssh it starts is /usr/local/bin/ssh, the link the openssh depot makes;
# AUTOSSH_PATH names another.
#
# What 11.11 needed:
# - The ssh path given to configure as ac_cv_path_ssh. --with-ssh is in the
#   help and does nothing: the configure script in the archive has lost the
#   line that takes its value, and it then stops at "ssh program not found"
#   for a PATH without ssh.
# - configure adds -lnsl when libnsl has gethostbyname(). The libc has it
#   too, and the answer is given to configure so that the program loads only
#   the libc.
# The package's "make install" is not used: HP's mkdir and cp do the same
# in the six lines below.
#
# The smoke test never starts ssh. recipes/autossh/fakessh.pl stands in for
# it, on 127.0.0.1, and needs the perl of the perl depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. An autossh the smoke test left running is stopped,
# and it stops its ssh.
BG=
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/autossh-build.status; [ -z "$BG" ] || kill $BG 2> /dev/null || true; [ ! -s "$T/d.pid" ] || kill `cat "$T/d.pid"` 2> /dev/null || true' EXIT
VER=1.4g
SRC=/build/src/autossh-${VER}
STAGE=/build/pkg/autossh-${VER}
DEPOT=/build/depots/autossh-${VER}
PSF=/build/src/autossh.psf
P="$STAGE/opt/autossh"
T=/build/tmp/autossh-check.$$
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
  echo "REFUSE: no /opt/perl/bin/perl. The smoke test's stand-in for ssh is a perl script."
  exit 1
fi

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# The messages of a log file of autossh, without date and process number.
msgs() {
  sed 's/^[0-9\/]* [0-9:]* autossh\[[0-9]*\]: //' "$1"
}
# How many lines of a log are this message.
count() {
  msgs "$1" | grep -c "^$2\$" || true
}

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/autossh-${VER}.tgz
cd "$SRC"

CC="$CC" CFLAGS="-O2 -Wall" ac_cv_path_ssh=/usr/local/bin/ssh ac_cv_lib_nsl_gethostbyname=no \
  ./configure --prefix=/opt/autossh
grep '^SSH=[	 ]*/usr/local/bin/ssh$' Makefile > /dev/null
/opt/gmake/bin/make > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
eq "$(grep -c 'warning:' make.out || true)" "0" "compiler warnings"

mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/autossh" "$P/share/examples/autossh"
cp autossh "$P/bin/autossh"
chmod 755 "$P/bin/autossh"
cp autossh.1 "$P/share/man/man1/autossh.1"
cp README CHANGES "$P/share/doc/autossh/"
cp autossh.host rscreen "$P/share/examples/autossh/"
chmod 644 "$P/share/man/man1/autossh.1" "$P"/share/doc/autossh/* "$P"/share/examples/autossh/*

# The manual page, for HP's man: from the mdoc macros its nroff does not have
# to the man macros, and printed once the way HP's man does it.
sh /sd/xfer/tools/man-stage.sh "$P"

# Smoke test from the staged tree.
A="$P/bin/autossh"
mkdir -p "$T"
cd "$T"
ulimit -c 0
cp /sd/xfer/recipes/autossh-fakessh.pl fakessh
chmod 755 fakessh
AUTOSSH_PATH="$T/fakessh"
AUTOSSH_DEBUG=1
export AUTOSSH_PATH AUTOSSH_DEBUG

eq "$("$A" -V)" "autossh $VER" "autossh -V"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$A" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list"
# strings -a can print a chance byte in front of a string (README).
eq "$(strings -a "$A" | grep -c '/usr/local/bin/ssh$')" "1" "the ssh path in the program"

# 1. No monitor port, and ssh ends with status 0: autossh passes its
# arguments on without -M and ends too.
rc=0
FAKESSH_MODE=exit0 FAKESSH_LOG="$T/ssh1.log" AUTOSSH_LOGFILE="$T/a1.log" AUTOSSH_GATETIME=0 \
  "$A" -M 0 -N -o "ServerAliveInterval 30" user@host.example || rc=$?
eq "$rc" "0" "exit status when ssh ends with 0"
eq "$(cut -d' ' -f2- ssh1.log)" "-N -o ServerAliveInterval 30 user@host.example" "the arguments ssh was started with"
eq "$(count a1.log 'ssh exited with status 0; autossh exiting')" "1" "the message for an ssh that ends with 0"

# 2. The gate: an ssh that fails within 30 seconds of the first start is
# not started again.
rc=0
FAKESSH_MODE=exit1 FAKESSH_LOG="$T/ssh2.log" AUTOSSH_LOGFILE="$T/a2.log" \
  "$A" -M 0 -N user@host.example || rc=$?
eq "$rc" "1" "exit status when the first ssh fails at once"
eq "$(wc -l < ssh2.log | tr -d ' ')" "1" "starts of ssh inside the gate time"
eq "$(count a2.log 'ssh exited prematurely with status 1; autossh exiting')" "1" "the message for an ssh that fails at once"

# 3. With the gate off a failing ssh is started again, AUTOSSH_MAXSTART times.
rc=0
FAKESSH_MODE=exit1 FAKESSH_LOG="$T/ssh3.log" AUTOSSH_LOGFILE="$T/a3.log" AUTOSSH_GATETIME=0 AUTOSSH_MAXSTART=3 \
  "$A" -M 0 -N user@host.example || rc=$?
eq "$rc" "0" "exit status at the maximum number of starts"
eq "$(wc -l < ssh3.log | tr -d ' ')" "3" "starts of ssh with AUTOSSH_MAXSTART=3"
eq "$(count a3.log 'ssh exited with error status 1; restarting ssh')" "3" "restart messages"
eq "$(count a3.log 'max start count reached; exiting')" "1" "the message at the maximum"

# 4. The monitor. The stand-in listens where "ssh -L" would and copies what
# arrives to where "ssh -R" would deliver it, so autossh gets its line back.
ok=
for PORT in $((21000 + $$ % 20000)) $((43000 + $$ % 20000)); do
  FAKESSH_MODE=forward FAKESSH_LOG="$T/ssh4.log" AUTOSSH_LOGFILE="$T/a4.log" AUTOSSH_GATETIME=0 \
    AUTOSSH_POLL=4 AUTOSSH_FIRST_POLL=2 AUTOSSH_PIDFILE="$T/a.pid" \
    "$A" -M "$PORT" -N user@host.example &
  BG=$!
  i=0
  while [ $i -lt 30 ]; do
    if [ -f a4.log ] && [ "$(count a4.log 'connection ok')" -ge 2 ]; then
      ok=1
      break
    fi
    kill -0 $BG 2> /dev/null || break
    sleep 1
    i=$((i + 1))
  done
  [ -z "$ok" ] || break
  kill $BG 2> /dev/null || true
  wait $BG 2> /dev/null || true
  BG=
done
if [ -z "$ok" ]; then
  echo "SMOKE FAIL: no two answers through the monitor port:"
  msgs a4.log | tail -n 12
  exit 1
fi
eq "$(cat a.pid)" "$BG" "the process number in the pid file"
eq "$(tail -n 1 ssh4.log | cut -d' ' -f2-)" "-L $PORT:127.0.0.1:$PORT -R $PORT:127.0.0.1:$((PORT + 1)) -N user@host.example" "the forwards autossh adds"
# The ssh is killed: autossh starts another, and the line comes through it.
C1=$(tail -n 1 ssh4.log | cut -d' ' -f1)
n0=$(count a4.log 'connection ok')
kill "$C1"
i=0
while [ $i -lt 30 ]; do
  C2=$(tail -n 1 ssh4.log | cut -d' ' -f1)
  [ "$C2" = "$C1" ] || [ "$(count a4.log 'connection ok')" -le "$n0" ] || break
  sleep 1
  i=$((i + 1))
done
eq "$(count a4.log 'ssh exited on signal 15, restarting ssh')" "1" "the message for an ssh that was killed"
[ "$C2" != "$C1" ] || { echo "SMOKE FAIL: no second ssh after the first was killed"; exit 1; }
[ "$(count a4.log 'connection ok')" -gt "$n0" ] ||
  { echo "SMOKE FAIL: no answer through the second ssh"; msgs a4.log | tail -n 12; exit 1; }
# TERM ends autossh, its ssh and the pid file.
kill $BG
rc=0
wait $BG || rc=$?
BG=
eq "$rc" "1" "exit status of autossh after TERM"
i=0
while kill -0 "$C2" 2> /dev/null && [ $i -lt 10 ]; do
  sleep 1
  i=$((i + 1))
done
if kill -0 "$C2" 2> /dev/null; then
  echo "SMOKE FAIL: the ssh of an autossh that got TERM is still running"
  kill "$C2"
  exit 1
fi
[ ! -f a.pid ] || { echo "SMOKE FAIL: the pid file is still there after TERM"; exit 1; }

# 5. A tunnel that is up and carries nothing: the stand-in takes the
# connection and sends nothing on. autossh has to notice and start ssh
# again, twice with AUTOSSH_MAXSTART=2, and then end.
PORT=$((PORT + 10))
FAKESSH_MODE=deaf FAKESSH_LOG="$T/ssh5.log" AUTOSSH_LOGFILE="$T/a5.log" AUTOSSH_GATETIME=0 \
  AUTOSSH_POLL=4 AUTOSSH_FIRST_POLL=2 AUTOSSH_MAXSTART=2 \
  "$A" -M "$PORT" -N user@host.example &
BG=$!
i=0
while kill -0 $BG 2> /dev/null && [ $i -lt 60 ]; do
  sleep 1
  i=$((i + 1))
done
if kill -0 $BG 2> /dev/null; then
  echo "SMOKE FAIL: autossh did not end at its second dead tunnel:"
  msgs a5.log | tail -n 12
  exit 1
fi
rc=0
wait $BG || rc=$?
BG=
eq "$rc" "0" "exit status after two dead tunnels"
eq "$(wc -l < ssh5.log | tr -d ' ')" "2" "starts of ssh for a tunnel that carries nothing"
eq "$(count a5.log 'port down, restarting ssh')" "2" "the message for a dead tunnel"
[ "$(count a5.log 'timeout polling to accept read connection')" -ge 1 ] ||
  { echo "SMOKE FAIL: no timeout in the log of the dead tunnel"; exit 1; }
for c in $(cut -d' ' -f1 ssh5.log); do
  if kill -0 "$c" 2> /dev/null; then
    echo "SMOKE FAIL: an ssh of the dead tunnel test is still running"
    kill "$c"
    exit 1
  fi
done

# 6. -f: autossh goes to the background and the command returns.
FAKESSH_MODE=sleep FAKESSH_LOG="$T/ssh6.log" AUTOSSH_LOGFILE="$T/a6.log" AUTOSSH_PIDFILE="$T/d.pid" \
  "$A" -f -M 0 -N user@host.example
i=0
while [ ! -s ssh6.log ] && [ $i -lt 15 ]; do
  sleep 1
  i=$((i + 1))
done
[ -s d.pid ] || { echo "SMOKE FAIL: no pid file from autossh -f"; exit 1; }
D=$(cat d.pid)
C=$(cut -d' ' -f1 ssh6.log)
eq "$(cut -d' ' -f2- ssh6.log)" "-N user@host.example" "the arguments ssh gets under -f"
if ! kill -0 "$D" 2> /dev/null || ! kill -0 "$C" 2> /dev/null; then
  echo "SMOKE FAIL: autossh -f ($D) or its ssh ($C) is not running"
  exit 1
fi
kill "$D"
i=0
while { kill -0 "$D" 2> /dev/null || kill -0 "$C" 2> /dev/null; } && [ $i -lt 15 ]; do
  sleep 1
  i=$((i + 1))
done
if kill -0 "$D" 2> /dev/null || kill -0 "$C" 2> /dev/null; then
  echo "SMOKE FAIL: autossh -f or its ssh is still running after TERM"
  exit 1
fi
[ ! -f d.pid ] || { echo "SMOKE FAIL: the pid file of autossh -f is still there"; exit 1; }

# The manual through the pipeline HP's man uses.
tbl -TX "$P/share/man/man1/autossh.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about"
grep 'AUTOSSH_GATETIME' man.txt > /dev/null

for f in fakessh ssh1.log a1.log ssh2.log a2.log ssh3.log a3.log ssh4.log a4.log \
    ssh5.log a5.log ssh6.log a6.log man.err man.txt; do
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
# No C99-only printf conversion may be in it: it is linked with the libc's
# printf alone.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/autossh.psf "$PSF"
for cs in autossh.configure autossh.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/autossh-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/autossh-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/autossh-build.status
trap - EXIT
