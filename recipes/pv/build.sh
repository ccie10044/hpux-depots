#!/bin/sh
# Build pv 1.12.7, the pipe viewer: it copies its input to its output and
# shows how far along the data is.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
VER=1.12.7
SRC=/build/src/pv-${VER}
STAGE=/build/pkg/pv-${VER}
DEPOT=/build/depots/pv-${VER}
PSF=/build/src/pv.psf
P="$STAGE/opt/pv"
T=/build/tmp/pv-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The check runs pv at a terminal: a pane of a tmux server of its own. The
# tmux built on 2026-12-23 gives a pane a configured terminal (recipes/tmux,
# forkpty-hpux.patch); until that depot is installed it is in the stage.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
SOCK=pv-check.$$
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. The check writes one sparse file of 5 GB; a failed
# run does not leave it.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/pv-build.status; rm -f "$T/sparse"; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# HP's sh puts COLUMNS and LINES in the environment, set from the size of the
# terminal it starts on, and a shell keeps the values it is started with. The
# check below runs in a pane of a tmux server started here: without this the
# pane gets the size of the terminal this build runs on, and curses takes
# those two before it asks the terminal.
# "|| true": HP sh gives status 1 to unset of a variable that is not set,
# which ends a "set -e" script when the build is started without a terminal.
unset COLUMNS LINES || true
[ -x "$TM" ]
# pv sizes its buffers by what snprintf() returns, and the 11.11 snprintf
# returns -1 when the output does not fit. tools/hpuxc99.c returns the length
# C99 asks for, and the package is compiled so that its printf calls go there.
C99=/build/stage/pv-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# The 11.11 libm has no nextafterl(), and HP's math.h does not declare one.
# pv calls it once, as nextafterl(0, INFINITY), for the smallest rate limit
# above zero (src/main/options.c). The smallest double above zero does for
# that: pv reads the limit from digits.
cat > "$C99/pv-hpux.h" << 'EOF'
#define nextafterl(x, y) 4.9e-324L
EOF
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/pv-${VER}.tar.gz
cd "$SRC"

# The 11.11 libc has no getline(), and pv reads the lines of a child
# process's output with it. The patch puts one in src/main/options.c.
/usr/bin/patch -p0 < /sd/xfer/recipes/pv-getline-hpux.patch
grep '^static ssize_t getline(char \*\*lineptr, size_t \*n, FILE \*fptr)$' src/main/options.c > /dev/null
[ ! -f src/main/options.c.rej ]

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# CLOCK_MONOTONIC=CLOCK_REALTIME: 11.11 has only the wall clock, and pv will
#   not compile without the name. A clock that is set during a transfer shows
#   in the rate and the time of that one transfer.
# _LARGEFILE_SOURCE: HP's stdio.h declares fseeko and ftello only under it.
# suseconds_t=long: 11.11 has no such type; tv_usec of its struct timeval is
#   a long. pv names the type once, in a cast (src/pv/transfer.c).
# --disable-nls: no gettext on this host; pv then also stays in the C locale.
# --without-ncurses: pv asks terminfo only whether the terminal has colours,
#   and the depot loads nothing from outside /usr/lib.
# The libc has no getopt_long(). configure sees that, and pv then takes its
# options in the short form only: "pv -L 1m", not "pv --rate-limit 1m".
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -include $C99/pv-hpux.h -D_LARGEFILE_SOURCE -DCLOCK_MONOTONIC=CLOCK_REALTIME -Dsuseconds_t=long" \
  LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/pv --disable-nls --without-ncurses
grep '^#define _FILE_OFFSET_BITS 64$' src/include/config.h > /dev/null
if grep '^#define HAVE_GETOPT_LONG 1$' src/include/config.h > /dev/null; then
  echo "NOTE: configure found getopt_long: long options are in"
else
  echo "NOTE: no getopt_long: pv takes short options only"
fi
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
[ -x "$P/bin/pv" ]
[ -f "$P/share/man/man1/pv.1" ]

# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it.
sh /sd/xfer/tools/man-stage.sh "$P"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. Nothing here uses "dd".
X="$P/bin/pv"
mkdir -p "$T"
cd "$T"
eq "$("$X" -V | head -1 | cut -d' ' -f1-2)" "pv $VER" "pv -V"
"$X" -h > help.out
grep -e '-L' help.out > /dev/null

# 300,000 bytes of everything a byte can be, through pv and compared.
perl -e 'binmode STDOUT; my $s = join("", map { chr($_ % 256) } 0 .. 2999); print $s x 100;' > in
eq "$(wc -c < in | tr -d ' ')" "300000" "the size of the test input"
"$X" -q < in > out1
cmp in out1
"$X" -q in > out2
cmp in out2
cat in | "$X" -q -B 1024 | cat > out3
cmp in out3
# Two files in a row are one stream.
"$X" -q in in > out4
eq "$(wc -c < out4 | tr -d ' ')" "600000" "two input files"

# -n writes numbers to standard error: per cent of the size, which pv takes
# from the file; with -b the bytes so far.
"$X" -n in > /dev/null 2> num
eq "$(tail -1 num)" "100" "-n, the last per cent"
"$X" -n -b in > /dev/null 2> num
eq "$(tail -1 num)" "300000" "-n -b, the last byte count"
# From a pipe pv does not know the size; -s gives it.
cat in | "$X" -n -s 600000 > /dev/null 2> num
eq "$(tail -1 num)" "50" "-n -s, half of the size given"
# -l counts lines.
perl -e 'print "line $_\n" for 1 .. 5000' > lines
"$X" -l -n -b lines > /dev/null 2> num
eq "$(tail -1 num)" "5000" "-l -n -b, the lines"

# -L holds the rate: 300,000 bytes at 100,000 a second take three seconds,
# so -n at one line a second writes more than one line, and the last is 100.
"$X" -n -i 1 -L 100000 in > out5 2> num
cmp in out5
eq "$(tail -1 num)" "100" "-L, the last per cent"
n=$(grep -c . num)
if [ "$n" -lt 2 ] || [ "$n" -gt 8 ]; then
  echo "SMOKE FAIL: -L 100000 on 300,000 bytes wrote $n lines at one a second:"
  cat num
  exit 1
fi

# -S stops at the size given.
"$X" -q -S -s 1000 in > out6
eq "$(wc -c < out6 | tr -d ' ')" "1000" "-S -s 1000"

# The display, forced onto a file with -f, 60 columns wide: the name, the
# bytes (300,000 are 292 KiB, cut off, not rounded) and a full bar.
"$X" -f -w 60 -p -b -N smoke in > /dev/null 2> disp
# pv ends the display with a carriage return and a newline, which would make
# an empty last line here.
tr '\r' '\n' < disp | sed '/^$/d' > disp.lines
if [ "$(tail -1 disp.lines | grep -c '^    smoke:  292KiB \[=*>\] 100% *$')" != 1 ]; then
  echo "SMOKE FAIL: the forced display; its last line:"
  tail -1 disp.lines
  exit 1
fi
w=$(tail -1 disp.lines | wc -c | tr -d ' ')
if [ "$w" -gt 61 ]; then
  echo "SMOKE FAIL: the display is $w characters for -w 60"
  exit 1
fi

# A file that is not there: exit status 2, the name in the message, and the
# file that is there still copied.
rc=0
"$X" -q no-such-file in > out7 2> err || rc=$?
eq "$rc" "2" "exit status with a missing file"
grep 'no-such-file' err > /dev/null
cmp in out7

# A file over 4 GB: one byte behind a hole of 5 GB. pv counts every byte of
# it in 64 bits and knows the size before it starts.
perl -e 'open(my $f, ">", $ARGV[0]) or die; seek($f, 5368709120, 0) or die; print $f "x"; close($f) or die;' "$T/sparse"
"$X" -n -b -i 5 "$T/sparse" > /dev/null 2> num
eq "$(tail -1 num)" "5368709121" "bytes counted in a file of 5 GB"
"$X" -n -S -s 1048576 "$T/sparse" > /dev/null 2> num
eq "$(tail -1 num)" "100" "-S on the 5 GB file"
rm -f "$T/sparse"

# At a terminal: a pane of a tmux server that only this check uses, 120
# columns wide. pv takes the width from the terminal (80 is what it assumes
# when it cannot) and ends on a full bar. The time left is blank at the end.
pane() {
  "$TM" -L "$SOCK" capture-pane -p -t p
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s p -x 120 -y 24 -c "$T"
sleep 2
"$TM" -L "$SOCK" send-keys -t p "$X -p -t -e -r -b -L 150000 in > out8; echo pv-exit-\$?" Enter
sleep 6
pane > screen
if [ "$(grep -c '292KiB .*\[=*>\] 100%' screen)" != 1 ] || [ "$(grep -c '^pv-exit-0$' screen)" != 1 ]; then
  echo "SMOKE FAIL: pv at a terminal; the screen:"
  cat screen
  exit 1
fi
w=$(grep '292KiB .*100%' screen | wc -c | tr -d ' ')
if [ "$w" -lt 91 ] || [ "$w" -gt 121 ]; then
  echo "SMOKE FAIL: the line at a 120-column terminal is $w characters"
  cat screen
  exit 1
fi
"$TM" -L "$SOCK" kill-server
cmp in out8
cd "$SRC"
rm -f "$T/help.out" "$T/in" "$T/out1" "$T/out2" "$T/out3" "$T/out4" "$T/out5" "$T/out6" "$T/out7" "$T/out8"
rm -f "$T/num" "$T/lines" "$T/disp" "$T/disp.lines" "$T/err" "$T/screen"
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

cp /sd/xfer/recipes/pv.psf "$PSF"
for cs in pv.configure pv.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/pv-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/pv-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/pv-build.status
trap - EXIT
