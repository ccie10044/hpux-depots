#!/bin/sh
# Build GNU nano 9.4 for the console, with ncurses linked in. HP-UX 11.11 has
# vi and ed.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
VER=9.4
SRC=/build/src/nano-${VER}
STAGE=/build/pkg/nano-${VER}
DEPOT=/build/depots/nano-${VER}
PSF=/build/src/nano.psf
P="$STAGE/opt/nano"
T=/build/tmp/nano-check.$$
# GCC 9.5.0 from recipes/gcc95. nano needs C99, and gcc 4.6.1 miscompiles the
# GNU regex code at -O2 on this target; nano colours and searches with it.
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The check below edits a file with nano in a pane of a tmux server of its
# own. The tmux built on 2026-12-23 keeps the eighth bit of what is typed into
# a pane (recipes/tmux, forkpty-hpux.patch); until that depot is installed it
# is in the stage.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
SOCK=nano-check.$$
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command, and a failed build then left no status at all.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nano-build.status; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT
# ncurses 6.6 is compiled with -fno-tree-sra and the installed 6.5 was not
# (README, Compiler). Until 6.6 is installed, its staged tree is the one to
# link. Both read /opt/ncurses/share/terminfo.
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
STATIC=/build/stage/nano-static-libs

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
# The 11.11 printf does not know the C99 length modifiers nano prints with:
# "%zu lines" comes out as "zu lines". tools/hpuxc99.c does, and the package
# is compiled so that all its printf calls go there.
C99=/build/stage/nano-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/nano-${VER}.tar.gz
cd "$SRC"

# nano takes a file's times from st_atim and st_mtim. The struct stat of 11.11
# has neither: its times are whole seconds, and src/files.c stopped at "struct
# stat has no member named st_atim". The patch reads them through gnulib's
# stat-time.h, which nano's lib/ already carries for futimens(). It also
# leaves out the "Nothing changed" shortcut after a spelling or formatting
# program where the time has no nanoseconds: a program that rewrote the file
# within the same second leaves the same time, and its result would be dropped.
/usr/bin/patch -p0 < /sd/xfer/recipes/nano-stat-time.patch
grep 'get_stat_atime(&fileinfo)' src/files.c > /dev/null
[ "$(grep -c 'get_stat_mtime' src/text.c)" = 4 ]
[ ! -f src/files.c.rej ]
[ ! -f src/text.c.rej ]

# HP's <langinfo.h> has an item named REVISION, with the value 64. nano takes
# a REVISION that is defined for the revision string of a build from git:
# "nano --version" handed printf the number 64 for a %s and died of a memory
# fault. The patch takes the name away again after the include.
/usr/bin/patch -p0 < /sd/xfer/recipes/nano-langinfo-revision.patch
grep '^#undef REVISION$' src/nano.c > /dev/null
[ ! -f src/nano.c.rej ]

# ncurses goes into the program: a directory that holds the archive and not
# libncursesw.sl is what makes ld take the archive for -lncursesw.
[ -f "$NC/lib/libncursesw.a" ]
echo "ncurses from $NC"
mkdir -p "$STATIC"
rm -f "$STATIC/libncursesw.a"
ln -s "$NC/lib/libncursesw.a" "$STATIC/libncursesw.a"

# nano goes into UTF-8 mode when nl_langinfo(CODESET) says "UTF-8". The
# 11.11 libc has its own names for character sets; this prints what it says
# under en_US.utf8, and the patch below makes nano take that answer too.
mkdir -p "$T"
cat > "$T/cs.c" << 'EOF'
#include <stdio.h>
#include <locale.h>
#include <langinfo.h>
int main(void)
{
	if (setlocale(LC_ALL, "") == NULL)
		return 2;
	puts(nl_langinfo(CODESET));
	return 0;
}
EOF
"$CC" -o "$T/cs" "$T/cs.c"
cs=$(LC_ALL=en_US.utf8 "$T/cs")
echo "nl_langinfo(CODESET) under en_US.utf8: $cs"
case "$cs" in
  utf8|UTF-8) ;;
  *) echo "neither name that nano is built to take"; exit 1 ;;
esac
rm -f "$T/cs.c" "$T/cs"
sed 's/strcmp(nl_langinfo(CODESET), "UTF-8") == 0)/(strcmp(nl_langinfo(CODESET), "UTF-8") == 0 || strcmp(nl_langinfo(CODESET), "utf8") == 0))/' \
  src/nano.c > src/nano.c.new
if [ "$(grep -c '"utf8") == 0))$' src/nano.c.new)" != 1 ]; then
  echo "the UTF-8 line of src/nano.c is not the one this recipe changes"
  exit 1
fi
mv src/nano.c src/nano.c.orig
mv src/nano.c.new src/nano.c

# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf, which
# returns -1 when the output does not fit. configure's test cannot see it
# through hpuxc99.h and GCC 9.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
# NCURSESW_CFLAGS and NCURSESW_LIBS: configure asks pkg-config for them, and
# there is none here. With both set it asks nothing.
# gl_cv_func_fnmatch_posix=no: configure tries the libc fnmatch in the C
# locale, where it is right, and keeps it. With LC_COLLATE in most other
# locales "a?" also matches "a" (tools/depot-fnmatch.sh); nano takes its
# locale from the environment and matches the names of an "include" line of
# a nanorc with it, through gnulib's glob. With "no" it gets gnulib's fnmatch.
# --enable-utf8: configure stops when it finds too little for UTF-8.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" \
  LDFLAGS="-L$C99 -L$STATIC" LIBS="-lhpuxc99" \
  NCURSESW_CFLAGS="-I$NC/include" NCURSESW_LIBS="-lncursesw" \
  ./configure --prefix=/opt/nano --disable-nls --disable-libmagic --enable-utf8 --disable-year2038 \
  gl_cv_func_snprintf_retval_c99=no gl_cv_func_fnmatch_posix=no
grep '^#define ENABLE_UTF8 1' config.h > /dev/null
grep '^#define HAVE_USE_DEFAULT_COLORS 1' config.h > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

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
# Smoke test from the staged tree. First with no terminal.
X="$P/bin/nano"
for f in bin/nano share/man/man1/nano.1 share/man/man1/rnano.1 share/man/man5/nanorc.5 \
    share/nano/c.nanorc share/nano/sh.nanorc; do
  if [ ! -f "$P/$f" ]; then
    echo "SMOKE FAIL: no $f in the stage"
    exit 1
  fi
done
[ -h "$P/bin/rnano" ]
# Neither nano.c nor winio.c may have seen HP's REVISION: the program then
# holds this text in place of its version line.
if strings -a "$X" | grep 'GNU nano from git' > /dev/null; then
  echo "nano was compiled with REVISION defined: <langinfo.h> on HP-UX has that name"
  exit 1
fi
"$X" --version < /dev/null > "$T/version.out"
cat "$T/version.out"
eq "$(sed -n 1p "$T/version.out" | tr -s ' ')" " GNU nano, version $VER" "--version, first line"
eq "$(grep -c -e '--enable-utf8' "$T/version.out")" "1" "--version lists --enable-utf8"

# Then on a terminal: a pane of a tmux server that only this check uses, with
# the size given, started in the scratch directory. Type two lines, the second
# with a two-byte and a three-byte character, look at the screen, write the
# file, leave, and read the file.
pane() {
  "$TM" -L "$SOCK" capture-pane -p -t n
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T"
sleep 2
u=$(printf 'caf\303\251 \344\270\255')
"$TM" -L "$SOCK" send-keys -t n "env LC_ALL=en_US.utf8 $X -I out.txt; echo nano-exit-\$?" Enter
sleep 4
pane > "$T/screen1"
eq "$(grep -c "GNU nano $VER" "$T/screen1")" "1" "the title bar on the screen"
"$TM" -L "$SOCK" send-keys -t n -l 'hello from nano'
"$TM" -L "$SOCK" send-keys -t n Enter
"$TM" -L "$SOCK" send-keys -t n -l "$u"
sleep 2
pane > "$T/screen2"
if [ "$(grep -c "^$u\$" "$T/screen2")" != 1 ]; then
  echo "SMOKE FAIL: the typed line is not on the screen as typed; the screen:"
  cat "$T/screen2"
  exit 1
fi
"$TM" -L "$SOCK" send-keys -t n C-o
sleep 1
"$TM" -L "$SOCK" send-keys -t n Enter
sleep 2
"$TM" -L "$SOCK" send-keys -t n C-x
sleep 2
pane > "$T/screen3"
eq "$(grep -c '^nano-exit-0$' "$T/screen3")" "1" "exit status of nano after ^O and ^X"
printf 'hello from nano\n%s\n' "$u" > "$T/out.want"
if ! cmp -s "$T/out.txt" "$T/out.want"; then
  echo "SMOKE FAIL: the written file; want and got, in octal"
  od -c "$T/out.want"
  od -c "$T/out.txt" || true
  exit 1
fi
# Colour: every syntax file of the depot is read, which compiles each of
# their regular expressions, and a C line has to come out with a colour set
# on its type. An error in a syntax file is on the screen before the text.
cat > "$T/rc" << EOF
include "$P/share/nano/*.nanorc"
EOF
printf 'int main(void) { return 0; }\n' > "$T/t.c"
"$TM" -L "$SOCK" send-keys -t n "clear; env LC_ALL=en_US.utf8 $X --rcfile=$T/rc t.c; echo nano-exit-\$?" Enter
sleep 6
"$TM" -L "$SOCK" capture-pane -e -p -t n > "$T/screen4"
if grep 'Error in ' "$T/screen4" > /dev/null; then
  echo "SMOKE FAIL: a syntax file was refused; the screen:"
  cat "$T/screen4"
  exit 1
fi
esc=$(printf '\033')
if [ "$(grep 'main' "$T/screen4" | grep -c "$esc\[[0-9;]*3[1-7]m")" != 1 ]; then
  echo "SMOKE FAIL: no colour on the C line; the screen:"
  od -c "$T/screen4" | head -40
  exit 1
fi
"$TM" -L "$SOCK" send-keys -t n C-x
sleep 2
pane > "$T/screen5"
eq "$(grep -c '^nano-exit-0$' "$T/screen5")" "1" "exit status of nano after the syntax files"
"$TM" -L "$SOCK" kill-server
cd "$SRC"
rm -f "$T/version.out" "$T/screen1" "$T/screen2" "$T/screen3" "$T/screen4" "$T/screen5"
rm -f "$T/out.txt" "$T/out.want" "$T/rc" "$T/t.c"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, not from /opt/ncurses, and not from the compiler's directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# And no object of the package may call the libc printf family by its own
# name: every format has to go through hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"
# Nor may one match file names with the libc fnmatch (tools/depot-fnmatch.sh),
# or call the libc iconv with nothing in front of it.
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp /sd/xfer/recipes/nano.psf "$PSF"
for cs in nano.configure nano.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/nano-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/nano-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/nano-build.status
trap - EXIT
