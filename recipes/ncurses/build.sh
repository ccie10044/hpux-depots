#!/bin/sh
# Build ncurses 6.6 for zsh, tmux and mtr, which load its libncursesw.sl.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/ncurses-build.status' EXIT
VER=6.6
SRC=/build/src/ncurses-${VER}
STAGE=/build/pkg/ncurses-${VER}
DEPOT=/build/depots/ncurses-${VER}
PSF=/build/src/ncurses.psf
P="$STAGE/opt/ncurses"
T=/build/tmp/ncurses-check.$$
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/ncurses-${VER}.tar.gz
cd "$SRC"

# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
CC="$CC" CFLAGS="$OPT" \
  ./configure --prefix=/opt/ncurses \
    --with-shared \
    --without-debug \
    --enable-widec \
    --enable-overwrite \
    --without-ada \
    --without-cxx-binding
# This configure is not autoconf's of today: the flags are in the Makefiles.
grep '^CFLAGS[ 	]*=.*-fno-tree-sra' ncurses/Makefile > /dev/null
# ncurses links its programs with +b /opt/ncurses/lib and nothing else. When
# an older ncurses is installed there, the tic just built loads that library,
# make install builds the terminal database with it, and tic stops at the
# first function the old library lacks (6.6 over 6.5: _nc_is_path_found).
# With +s in front of the +b a program takes the library from SHLIB_PATH
# first, which the package's misc/shlib sets for that step. The library is
# linked by ld itself, which does not take -Wl,+s, so the flag goes into the
# Makefile of the programs only.
sed 's/^LDFLAGS[ 	]*=.*/LDFLAGS = -Wl,+s/' progs/Makefile > progs/Makefile.hpux
mv progs/Makefile.hpux progs/Makefile
grep '^LDFLAGS = -Wl,+s$' progs/Makefile > /dev/null
grep '^LDFLAGS_SHARED[ 	]*=[ 	]*\$(LDFLAGS) .*+b' progs/Makefile > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it. curs_add_wch.3x lists seven characters beyond
# ASCII by name (\[u2603], a snowman), which HP's nroff prints as the name.
sh /sd/xfer/tools/man-stage.sh -x curs_add_wch.3x "$P"

test -f "$STAGE/opt/ncurses/lib/libncursesw.sl" -o \
     -f "$STAGE/opt/ncurses/lib/libncursesw.sl.6" -o \
     -f "$STAGE/opt/ncurses/lib/libncursesw.so.6"
# HP-UX shared suffix is .sl
ls "$STAGE/opt/ncurses/lib"/libncursesw*
# tmux, zsh and mtr name /opt/ncurses/lib/libncursesw.sl, with no version in
# the name, so the new library has to have that name.
test -f "$P/lib/libncursesw.sl"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# The staged programs name /opt/ncurses/lib/libncursesw.sl, which is where the
# depot puts the library, so before swinstall they would load the library that
# is installed now. Every one of them has to name that path and nothing in the
# build tree. odump, not chatr: HP's chatr never comes back from these programs.
mkdir -p "$T"
for b in tic infocmp tput tset clear tabs toe; do
  /usr/ccs/bin/odump -sllibloadlist "$P/bin/$b" > "$T/loadlist.txt" 2>&1
  eq "$(grep -c ' /opt/ncurses/lib/libncursesw.sl$' "$T/loadlist.txt")" "1" "$b names the library in /opt/ncurses/lib"
  # Line 0 of the list is the program itself; a library line has a "^".
  eq "$(grep -c '[ ]\^[ ]*/build/' "$T/loadlist.txt")" "0" "$b loads nothing from /build"
done
# The test of the new library and its terminal database is a program linked
# here with +s, which makes dld look in SHLIB_PATH first. It reads each entry
# named on its command line, then works out a cursor move from vt100's.
cat > "$T/t.c" << 'EOF'
#include <curses.h>
#include <term.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv)
{
  int i, err, colors;
  char *cup, *out;

  for (i = 1; i < argc; i++) {
    if (setupterm(argv[i], 1, &err) != OK) {
      printf("no entry: %s\n", argv[i]);
      return 1;
    }
  }
  if (setupterm("xterm-256color", 1, &err) != OK)
    return 2;
  colors = tigetnum("colors");
  if (setupterm("vt100", 1, &err) != OK)
    return 2;
  cup = tigetstr("cup");
  if (cup == 0 || cup == (char *)-1)
    return 3;
  /* vt100's cup ends in the padding $<5>, which tparm leaves for tputs. */
  out = tparm(cup, 4, 9);
  if (out == 0 || strncmp(out, "\033[5;10H", 7) != 0)
    return 4;
  /* Not "cols": setupterm takes that from COLUMNS when it is set. */
  printf("%s %d %d %d\n", curses_version(), tigetnum("it"), tigetflag("am"), colors);
  return 0;
}
EOF
"$CC" $OPT -I"$P/include" -o "$T/t" "$T/t.c" -Wl,+s -L"$P/lib" -lncursesw
SHLIB_PATH="$P/lib" /usr/ccs/bin/odump -sllibloadlist "$T/t" > "$T/loadlist.txt" 2>&1
eq "$(grep -c " $P/lib/libncursesw.sl\$" "$T/loadlist.txt")" "1" "the test program loads the staged library"
PATCH=`sed -n 's/^NCURSES_PATCH *= *//p' dist.mk`
# The staged tic with the staged library is this version, and without
# SHLIB_PATH it still looks in /opt/ncurses/lib (the loop above).
eq "$(SHLIB_PATH="$P/lib" "$P/bin/tic" -V 2>&1)" "ncurses ${VER}.${PATCH}" "the staged tic loads the library from SHLIB_PATH"
# tmux-256color is the entry tmux gives its panes; hpterm and dtterm are the
# terminals of this system.
rc=0
out=$(SHLIB_PATH="$P/lib" TERMINFO="$P/share/terminfo" "$T/t" tmux-256color screen xterm vt220 hpterm dtterm ansi) || rc=$?
eq "$rc $out" "0 ncurses ${VER}.${PATCH} 8 1 256" "terminal entries, setupterm and tparm"
rm -f "$T/t.c" "$T/t" "$T/loadlist.txt"
rmdir "$T"

cp /sd/xfer/recipes/ncurses.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in ncurses.configure ncurses.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ncurses-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ncurses-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ncurses-build.status
trap - EXIT
