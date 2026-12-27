#!/usr/bin/sh
# dialog 1.3-20260721 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: menus,
# check lists, forms, gauges and message boxes for shell scripts. Runs as root
# on ama-hpux00.
#
# Source: https://invisible-island.net/archives/dialog/dialog-1.3-20260721.tgz
# The sha256 below is the one FreeBSD's distinfo of devel/cdialog has.
#
# ncurses is linked in, with wide characters; the terminal database is that of
# the ncurses depot (/opt/ncurses/share/terminfo). Only the program and its
# page are shipped, not the library. The dialogs are tried in a pane of a tmux
# server of the test's own (tty.sh of this directory).
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/dialog-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.3.20260721
TARSUM=62bdf59057d4f760a1cc2217827f07887b4a3eebf694c25eacd4803d2171cdc6
TARBALL=/sd/xfer/src/dialog-1.3-20260721.tgz
SRC=/build/src/dialog-1.3-20260721
STAGE=/build/pkg/dialog-${VER}
DEPOT=/build/depots/dialog-${VER}
PSF=/build/src/dialog.psf
PREFIX=/opt/dialog
P="$STAGE$PREFIX"
X="$P/bin/dialog"
DOC="$P/share/doc/dialog"
T=/build/tmp/dialog-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/dialog-hpuxc99
K=/build/stage/dialog-libs
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
  echo "ok: $3"
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted"
  exit 1
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022
ulimit -c 0
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/dialog.psf $R/dialog.configure $R/dialog.unconfigure $TOOLS/hpuxc99.sh "$NC/lib/libncursesw.a" "$TM" $R/dialog-tty.sh; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxc99.sh "$C99" "$CC"

# A directory with the archive and without libncursesw.sl: ld then takes the
# archive for -lncursesw.
mkdir -p "$K/lib"
rm -f "${K:?}/lib/libncursesw.a" "${K:?}/include"
ln -s "$NC/lib/libncursesw.a" "$K/lib/libncursesw.a"
ln -s "$NC/include" "$K/include"

echo "== configure: $(date)"
cd "$SRC"
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -I$K/include" \
  LDFLAGS="-L$K/lib -L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix="$PREFIX" --with-ncursesw --with-curses-dir="$K" --disable-nls \
  --with-pkg-config=no --disable-rpath-hack --with-man2html=no > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'NCURSES|WIDE|WCHAR|MB' dlg_config.h
grep -E '^(LIBS|LDFLAGS|CPPFLAGS)' makefile

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp dialog "$X"
chmod 755 "$X"
cp dialog.1 "$P/share/man/man1/dialog.1"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/dialog.1" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" --version)" "Version: 1.3-20260721" "--version"
sh $R/dialog-tty.sh "$X" "$TM" "$T"
cat > "$DOC/README.hpux" << EOF
dialog 1.3-20260721 for HP-UX 11.11, built with GCC 9.5.0 by
recipes/dialog/build.sh of the hpux-depots repository. ncurses is linked in;
the terminal database is read from /opt/ncurses/share/terminfo, so install the
ncurses depot as well.

  answer=\$(dialog --stdout --menu "Pick a port" 12 40 3 \\
      1 uplink 2 server 3 spare) && echo "\$answer"

The status is 0 for OK, 1 for Cancel or No, and 255 for Escape or an error.
UTF-8 text needs LC_ALL=en_US.utf8 or another utf8 locale.
EOF
chmod 644 "$DOC/README.hpux"

cd /build/tmp
rmdir "$T" || { ls -la "$T"; echo "SMOKE FAIL: something is left in $T"; exit 1; }
echo "== smoke test passed: $(date)"

# The gates of every depot, and the depot.
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-printf.sh -t "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/dialog.psf" "$PSF"
for cs in dialog.configure dialog.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/dialog-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/dialog-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/dialog-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/dialog-build.status
trap - EXIT
