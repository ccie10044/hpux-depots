#!/bin/sh
# Build bash 5.3 with the official patches through bash53-020.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
SOCK=bash-check.$$
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/usr/local/bin/tmux
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/bash-build.status; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT
VER=5.3
SRC=/build/src/bash-${VER}
STAGE=/build/pkg/bash-${VER}
DEPOT=/build/depots/bash-${VER}
PSF=/build/src/bash.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/bash-${VER}.tar.gz
cd "$SRC"
for p in /sd/xfer/src/bash-5.3-patches/bash53-*; do
  /usr/bin/patch -p0 < "$p"
done
# gcc's fixed stdlib.h declares putenv(const char *). Bash's replacement
# uses char *, which is a conflicting type, so the file does not compile.
/usr/bin/awk '
/^putenv \(char \*str\)$/ { print "putenv (const char *str)"; next }
{ print }
' "$SRC/lib/sh/getenv.c" > "$SRC/lib/sh/getenv.c.new"
mv "$SRC/lib/sh/getenv.c.new" "$SRC/lib/sh/getenv.c"
# The 11.11 libc iconv() ends the program with a memory fault when its input
# pointer is null, and bash resets its converter that way before each \u
# escape it converts: a=$'\u00e9' ended the first build of this depot in every
# locale but the UTF-8 ones. tools/hpuxc99-iconv.c passes the call on in the
# form that works. Only the iconv calls are renamed, not the printf ones.
C99=/build/stage/bash-hpuxc99
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" -fno-tree-sra
# The libc strftime() predates C99: %F is the name of the month there and %z
# the name of the time zone, so printf '%(%F %z)T' printed "December EST".
# With ac_cv_func_strftime=no bash compiles its own. That one gives the
# standard-time offset for %z on HP-UX all year; add the hour of summer time.
/usr/bin/awk '
$0 == "\t\t\toff = -timezone / 60;" { print "\t\t\toff = -timezone / 60 + (timeptr->tm_isdst > 0 ? 60 : 0);"; next }
{ print }
' "$SRC/lib/sh/strftime.c" > "$SRC/lib/sh/strftime.c.new"
mv "$SRC/lib/sh/strftime.c.new" "$SRC/lib/sh/strftime.c"
grep 'tm_isdst > 0 ? 60 : 0' "$SRC/lib/sh/strftime.c" > /dev/null
CC="$CC" CFLAGS="$OPT" CPPFLAGS="-Diconv=hpux_iconv" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/bash --build=hppa2.0w-hp-hpux11.11 \
    --without-bash-malloc --disable-nls ac_cv_func_strftime=no
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
# configure gives every HP-UX build -DTGETENT_BROKEN -DTGETFLAG_BROKEN, for
# the readline inside bash. They fit HP's X/Open curses (-lcurses, the shared
# libxcurses.1), where tgetent() and tgetflag() answer 0 for "yes" and -1 for
# "no". configure also picks -ltermcap, and /usr/lib/libtermcap.a is HP's
# older curses, where the two answer 1 and 0 as everywhere else. With the
# macros bash took vt100, xterm and hpterm for unknown terminals: a command
# line wider than the screen scrolled sideways on one row, and ^L cleared
# nothing. Only lib/readline/terminal.c reads the two macros.
grep '^TERMCAP_LIB = -ltermcap$' Makefile > /dev/null
grep '^LOCAL_CFLAGS = -DHPUX -DTGETENT_BROKEN -DTGETFLAG_BROKEN ' lib/readline/Makefile > /dev/null
sed 's/^LOCAL_CFLAGS = -DHPUX -DTGETENT_BROKEN -DTGETFLAG_BROKEN /LOCAL_CFLAGS = -DHPUX /' lib/readline/Makefile > lib/readline/Makefile.new
mv lib/readline/Makefile.new lib/readline/Makefile
grep '^LOCAL_CFLAGS = -DHPUX \${DEBUG}$' lib/readline/Makefile > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/bash/bin/bash"
"$STAGE/opt/bash/bin/bash" --version

# What the first build got wrong, from the staged program. Each test is a
# script of its own: HP's sh ends a quoted string at a quote inside
# backquotes.
B="$STAGE/opt/bash/bin/bash"
T=/build/tmp/bash-check.$$
mkdir -p "$T"
cat > "$T/u.bash" << 'EOF'
a=$'\u00e9'
printf '%s' "$a" | od -b | sed -n 1p
EOF
cat > "$T/t.bash" << 'EOF'
printf '%(%F %T %z)T\n' "$1"
EOF
out=$(LC_ALL=en_US.iso88591 "$B" "$T/u.bash")
echo "u00e9 in en_US.iso88591: $out"
echo "$out" | grep '^0000000 351 *$' > /dev/null
LC_ALL=C "$B" "$T/u.bash" > /dev/null
out=$(TZ=UTC0 "$B" "$T/t.bash" 0)
echo "strftime, UTC: $out"
[ "$out" = "1970-01-01 00:00:00 +0000" ]
out=$(TZ=EST5EDT "$B" "$T/t.bash" 1275250155)
echo "strftime, EST5EDT in May: $out"
[ "$out" = "2010-05-30 16:09:15 -0400" ]
out=$(TZ=EST5EDT "$B" "$T/t.bash" 0)
echo "strftime, EST5EDT in January: $out"
[ "$out" = "1969-12-31 19:00:00 -0500" ]
sh /sd/xfer/tools/depot-iconv.sh "$STAGE/opt/bash"

# The command line on a terminal, in a pane of a tmux server of its own, as
# vt100, which HP's terminfo has: a line wider than the screen takes two
# rows, and after ^L they are the only two. Built with the two macros above
# the line stayed on one row that ended ">", and ^L cleared nothing.
# HP's sh exports COLUMNS and LINES; the pane would take them for its size.
# "|| true": unset of an unset variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE || true
[ -x "$TM" ]
W=123456789a123456789b123456789c123456789d123456789e123456789f123456789g123456789h123456789i123456789
"$TM" -L "$SOCK" -f /dev/null new-session -d -s b -x 80 -y 24 "TERM=vt100 HOME=$T HISTFILE=$T/hist PS1='b> ' $B --norc --noprofile; sleep 20"
sleep 3
"$TM" -L "$SOCK" send-keys -t b "echo $W > $T/typed.out" C-a 'X=1 '
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t b | grep -v '^$' | sed 's/ *$//' | tail -n 2 > "$T/wrap.got"
"$TM" -L "$SOCK" send-keys -t b C-l
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t b | grep -v '^$' | sed 's/ *$//' > "$T/clear.got"
"$TM" -L "$SOCK" send-keys -t b Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t b 'exit' Enter
sleep 2
"$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true
# HP's vt100 entry has no automatic margin ("tput am" fails), and bash then
# leaves the last column free: the first row holds 79 characters.
r1="b> X=1 echo $(echo "$W" | cut -c1-67)"
r2="$(echo "$W" | cut -c68-) > $T/typed.out"
echo "a line wider than the screen: [$(sed -n 1p "$T/wrap.got")] [$(sed -n 2p "$T/wrap.got")]"
[ "$(sed -n 1p "$T/wrap.got")" = "$r1" ]
[ "$(sed -n 2p "$T/wrap.got")" = "$r2" ]
echo "the screen after ^L: $(wc -l < "$T/clear.got" | tr -d ' ') rows"
cmp "$T/wrap.got" "$T/clear.got"
[ "$(cat "$T/typed.out")" = "$W" ]

for f in u.bash t.bash wrap.got clear.got typed.out hist; do
  rm -f "${T:?}/$f"
done
rmdir "$T"

cp /sd/xfer/recipes/bash.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in bash.configure bash.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/bash-${VER}.20-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/bash-${VER}.20-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/bash-build.status
trap - EXIT
