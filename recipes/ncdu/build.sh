#!/bin/sh
# Build ncdu 1.22, a disk usage browser for the terminal, with ncurses linked
# in. 1.22 is the newest release of the C version; ncdu 2 is written in Zig.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
VER=1.22
SRC=/build/src/ncdu-${VER}
STAGE=/build/pkg/ncdu-${VER}
DEPOT=/build/depots/ncdu-${VER}
PSF=/build/src/ncdu.psf
P="$STAGE/opt/ncdu"
T=/build/tmp/ncdu-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The check below browses a directory with ncdu in a pane of a tmux server of
# its own. The tmux built on 2026-12-23 keeps the eighth bit of what goes
# through a pane (recipes/tmux, forkpty-hpux.patch); until that depot is
# installed it is in the stage.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
SOCK=ncdu-check.$$
# The check writes one sparse file of 5 GB; a failed run does not leave it.
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command, and a failed build then left no status at all.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ncdu-build.status; rm -f "$T/d/sparse"; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT
# ncurses 6.6 is compiled with -fno-tree-sra and the installed 6.5 was not
# (README, Compiler). Until 6.6 is installed, its staged tree is the one to
# link. Both read /opt/ncurses/share/terminfo.
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
# configure wants a pkg-config program; see there. The pkgconf recipe has one.
PKGC=/build/pkg/pkgconf-3.0.11/opt/pkgconf/bin/pkg-config
[ -x "$PKGC" ] || PKGC=/opt/pkgconf/bin/pkg-config
if [ ! -x "$PKGC" ]; then
  echo "REFUSE: no pkg-config. Build the pkgconf recipe first."
  exit 1
fi
STATIC=/build/stage/ncdu-static-libs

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
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/ncdu-${VER}.tar.gz
cd "$SRC"

# ncurses goes into the program: a directory that holds the archive and not
# libncursesw.sl is what makes ld take the archive for -lncursesw.
[ -f "$NC/lib/libncursesw.a" ]
echo "ncurses from $NC"
mkdir -p "$STATIC"
rm -f "$STATIC/libncursesw.a"
ln -s "$NC/lib/libncursesw.a" "$STATIC/libncursesw.a"
# The libc has no setenv(). ncdu sets NCDU_LEVEL with it before it starts a
# shell, and the second build stopped at "Unsatisfied symbols: setenv". The
# header has no #include, so configure's tests see nothing new.
cat > "$STATIC/ncdu-hpux.h" << 'EOF'
int hpux_setenv(const char *, const char *, int);
#define setenv hpux_setenv
EOF
cat > "$STATIC/ncdu-hpux.c" << 'EOF'
#include <stdlib.h>
#include <string.h>

int hpux_setenv(const char *name, const char *value, int overwrite)
{
	char *s;

	if (!overwrite && getenv(name) != NULL)
		return 0;
	s = malloc(strlen(name) + strlen(value) + 2);
	if (s == NULL)
		return -1;
	strcpy(s, name);
	strcat(s, "=");
	strcat(s, value);
	return putenv(s);
}
EOF
"$CC" -O2 -Wall -c -o "$STATIC/ncdu-hpux.o" "$STATIC/ncdu-hpux.c"
ar rc "$STATIC/libncduhpux.a" "$STATIC/ncdu-hpux.o"

# --exclude matches names with the libc fnmatch(), and ncdu takes the whole
# locale from the environment. The 11.11 fnmatch is wrong when LC_COLLATE is
# not "C" (tools/depot-fnmatch.sh): "a?" then matches "a". The patch puts
# LC_COLLATE back to "C" after setlocale(LC_ALL, ""); ncdu sorts names with
# strcmp() and its own natural order, never with strcoll(). This shows the
# libc's two answers for that pattern, before and after the same call.
mkdir -p "$T"
cat > "$T/fn.c" << 'EOF'
#include <stdio.h>
#include <locale.h>
#include <fnmatch.h>
int main(void)
{
	int before, after;
	setlocale(LC_ALL, "");
	before = fnmatch("a?", "a", 0) != 0;
	setlocale(LC_COLLATE, "C");
	after = fnmatch("a?", "a", 0) != 0;
	printf("%d %d\n", before, after);
	return 0;
}
EOF
"$CC" -o "$T/fn" "$T/fn.c"
fn=$(LC_ALL=en_US.iso88591 "$T/fn")
echo "libc fnmatch(\"a?\", \"a\") refused, as it has to be (1) or not (0), in en_US.iso88591 and after LC_COLLATE=C: $fn"
case "$fn" in
  *" 1") ;;
  *) echo "the libc fnmatch is wrong with LC_COLLATE=C too; the patch does not help"; exit 1 ;;
esac
rm -f "$T/fn" "$T/fn.c"
/usr/bin/patch -p0 src/util.c < /sd/xfer/recipes/ncdu-collate-c.patch
grep 'setlocale(LC_COLLATE, "C")' src/util.c > /dev/null

# NCURSES_CFLAGS and NCURSES_LIBS: configure asks pkg-config for them, and
# ncurses here has no .pc file. With both set it asks nothing. It adds only
# the libraries to its flags, so the header directory is in CPPFLAGS as well.
# PKG_CONFIG: with no pkg-config program at all configure stops, whatever is
# set: the first build ended in "configure: error: pkg-config not found".
# AC_SYS_LARGEFILE gives the 64-bit stat(), without which a file over 2 GB
# is an error to ncdu.
./configure CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-D_LARGEFILE_SOURCE -I$NC/include -include $STATIC/ncdu-hpux.h" \
  LDFLAGS="-L$STATIC" LIBS="-lncduhpux" \
  NCURSES_CFLAGS="-I$NC/include" NCURSES_LIBS="-lncursesw" \
  PKG_CONFIG="$PKGC" --prefix=/opt/ncdu --with-ncursesw
grep '^#define _FILE_OFFSET_BITS 64' config.h > /dev/null
grep '^LIBS = .*-lncursesw' Makefile > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -f "$P/share/man/man1/ncdu.1"

# The manual page, for HP's man: from the mdoc macros its nroff does not have
# to the man macros, and printed once the way HP's man does it.
sh /sd/xfer/tools/man-stage.sh "$P"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. First with no terminal: a scan written as
# JSON, one item to a line once every "{" is a newline.
X="$P/bin/ncdu"
mkdir -p "$T/d/sub"
cd "$T"
eq "$("$X" -V)" "ncdu $VER" "-V"
printf 'x\n' > d/a
printf 'xy\n' > d/ab
: > d/abc
awk 'BEGIN { for (i = 0; i < 7000; i++) print "123456789" }' > d/sub/big
ln d/sub/big d/sub/hard
ln -s a d/link
# A name in UTF-8: "caf" and e with an acute accent.
u=$(printf 'caf\303\251')
: > "d/$u"
# One byte behind a hole of 5 GB: the size needs more than 32 bits, and the
# file takes one block.
perl -e 'open(F, ">", $ARGV[0]) or die "open: $!"; seek(F, 5368709120, 0) or die "seek: $!"; print F "x" or die "print: $!"; close(F) or die "close: $!"' d/sparse
"$X" --ignore-config -0 -o "$T/x.json" "$T/d"
tr '{' '\n' < "$T/x.json" > "$T/x.items"
eq "$(grep -c "^\"progname\":\"ncdu\",\"progver\":\"$VER\",\"timestamp\":[0-9]*}" "$T/x.items")" "1" "the header of the export"
eq "$(grep -c '^"name":"a","asize":2,"dsize":[0-9]*}' "$T/x.items")" "1" "the 2-byte file"
eq "$(grep -c '^"name":"ab","asize":3,"dsize":[0-9]*}' "$T/x.items")" "1" "the 3-byte file"
eq "$(grep -c '^"name":"abc"' "$T/x.items")" "1" "the empty file"
eq "$(grep -c '^"name":"sub",' "$T/x.items")" "1" "the directory"
eq "$(grep -c '^"name":"big","asize":70000,"dsize":[0-9]*,"ino":[0-9]*,"hlnkc":true,"nlink":2}' "$T/x.items")" "1" "the first name of the hard link"
eq "$(grep -c '^"name":"hard","asize":70000,"dsize":[0-9]*,"ino":[0-9]*,"hlnkc":true,"nlink":2}' "$T/x.items")" "1" "the second name of the hard link"
eq "$(grep '^"name":"link",' "$T/x.items" | grep -c '"notreg":true}')" "1" "the symbolic link"
eq "$(grep -c "^\"name\":\"$u\"" "$T/x.items")" "1" "the UTF-8 name, byte for byte"
eq "$(grep -c '^"name":"sparse","asize":5368709121,"dsize":[0-9]*}' "$T/x.items")" "1" "the size of the 5 GB file"
eq "$(grep -c 'read_error' "$T/x.items")" "0" "read errors"
# -e adds owner, mode and time.
"$X" --ignore-config -0 -e -o "$T/z.json" "$T/d"
eq "$(tr '{' '\n' < "$T/z.json" | grep -c '^"name":"a","asize":2,"dsize":[0-9]*,"uid":0,"gid":[0-9]*,"mode":[0-9]*,"mtime":[0-9]*}')" "1" "-e"
# The export read back and written again holds the same items.
"$X" --ignore-config -0 -f "$T/x.json" -o "$T/y.json"
tr '{' '\n' < "$T/y.json" | sed 's/"timestamp":[0-9]*/"timestamp":0/' | sort > "$T/y.items"
sed 's/"timestamp":[0-9]*/"timestamp":0/' "$T/x.items" | sort > "$T/x.sorted"
if ! cmp -s "$T/x.sorted" "$T/y.items"; then
  echo "SMOKE FAIL: an export read with -f and written again differs; first lines of the difference:"
  diff "$T/x.sorted" "$T/y.items" | head -20
  exit 1
fi
# --exclude in a locale where the libc fnmatch is wrong (the patch above):
# 'a?' takes "ab" and nothing else. Unpatched, it also takes "a".
LC_ALL=en_US.iso88591 "$X" --ignore-config -0 --exclude 'a?' -o "$T/e.json" "$T/d"
tr '{' '\n' < "$T/e.json" > "$T/e.items"
# An excluded item is not looked at, so its device is 0, which is not the
# directory's: ncdu writes "dev":0 for it.
eq "$(grep -c '^"name":"ab","dev":0,"excluded":"pattern"}' "$T/e.items")" "1" "--exclude 'a?' takes ab in en_US.iso88591"
eq "$(grep -c '"excluded":"pattern"' "$T/e.items")" "1" "items taken by --exclude 'a?' in en_US.iso88591"
eq "$(grep -c '^"name":"a","asize":2,' "$T/e.items")" "1" "the file a is still counted under --exclude 'a?'"

# Then on a terminal: a pane of a tmux server that only this check uses, with
# the size given, started in the scratch directory. -r twice: ncdu deletes
# nothing and starts no shell. Look at the list, switch to apparent sizes,
# and leave.
pane() {
  "$TM" -L "$SOCK" capture-pane -p -t n
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T"
sleep 2
"$TM" -L "$SOCK" send-keys -t n "env LC_ALL=en_US.utf8 $X --ignore-config -r -r --color off d; echo ncdu-exit-\$?" Enter
sleep 5
pane > "$T/screen1"
if [ "$(grep -c "^ncdu $VER " "$T/screen1")" != 1 ] || [ "$(grep -c 'Total disk usage:' "$T/screen1")" != 1 ] ||
   [ "$(grep -c ' /sub *$' "$T/screen1")" != 1 ] || [ "$(grep -c " $u *\$" "$T/screen1")" != 1 ]; then
  echo "SMOKE FAIL: the browser does not show the title, the total, /sub and the UTF-8 name; the screen:"
  cat "$T/screen1"
  exit 1
fi
"$TM" -L "$SOCK" send-keys -t n a
sleep 2
pane > "$T/screen2"
if [ "$(grep -c '5\.0 GiB .* sparse *$' "$T/screen2")" != 1 ]; then
  echo "SMOKE FAIL: no line for the 5 GB file after the switch to apparent sizes; the screen:"
  cat "$T/screen2"
  exit 1
fi
"$TM" -L "$SOCK" send-keys -t n q
sleep 2
pane > "$T/screen3"
eq "$(grep -c '^ncdu-exit-0$' "$T/screen3")" "1" "exit status of ncdu after q"
# The b key starts a shell with NCDU_LEVEL set, which is what ncdu calls
# setenv() for. -r once: ncdu still deletes nothing, and no d is sent. The
# shell here is a script that writes the variable down and ends.
cat > "$T/lvl.sh" << EOF
#!/usr/bin/sh
echo "level=\$NCDU_LEVEL" > "$T/lvl.out"
EOF
chmod 755 "$T/lvl.sh"
"$TM" -L "$SOCK" send-keys -t n "env NCDU_SHELL=$T/lvl.sh $X --ignore-config -r --color off d; echo ncdu-exit-\$?" Enter
sleep 5
"$TM" -L "$SOCK" send-keys -t n b
sleep 3
"$TM" -L "$SOCK" send-keys -t n q
sleep 2
pane > "$T/screen4"
eq "$(cat "$T/lvl.out")" "level=1" "NCDU_LEVEL in the shell that the b key starts"
eq "$(grep -c '^ncdu-exit-0$' "$T/screen4")" "2" "exit status of ncdu after b and q"
"$TM" -L "$SOCK" kill-server
cd "$SRC"
rm -f "${T:?}/lvl.sh" "${T:?}/lvl.out" "${T:?}/screen4"
rm -f "$T/x.json" "$T/x.items" "$T/x.sorted" "$T/y.json" "$T/y.items" "$T/z.json" "$T/e.json" "$T/e.items"
rm -f "$T/screen1" "$T/screen2" "$T/screen3"
rm -f "$T/d/a" "$T/d/ab" "$T/d/abc" "$T/d/sub/big" "$T/d/sub/hard" "$T/d/link" "$T/d/$u" "$T/d/sparse"
rmdir "$T/d/sub" "$T/d" "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, not from /opt/ncurses, and not from the compiler's directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# ncdu prints sizes with code of its own and holds no C99-only printf format.
sh /sd/xfer/tools/depot-printf.sh "$P"
# ncdu imports the libc fnmatch, and with the patch calls it under
# LC_COLLATE=C only, where it is right; the --exclude check above is the
# proof. So a listing (1) is expected here, and 2, nothing looked at, is not.
rc=0
sh /sd/xfer/tools/depot-fnmatch.sh "$P" || rc=$?
[ "$rc" = 1 ]

cp /sd/xfer/recipes/ncdu.psf "$PSF"
for cs in ncdu.configure ncdu.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ncdu-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ncdu-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ncdu-build.status
trap - EXIT
