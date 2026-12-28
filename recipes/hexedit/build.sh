#!/usr/bin/sh
# Hexedit 1.6, looks at files and disks in hexadecimal and changes them,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Not one of the hundred in docs/NEXT-100.md.
#
# Source: https://github.com/pixel/hexedit/archive/refs/tags/1.6.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# ncurses is linked in. The archive holds no configure, it is made here with the
# Autoconf depot. The test opens a file in a tmux pane, changes a byte and saves
# it.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/hexedit-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.6
TARSUM=598906131934f88003a6a937fab10542686ce5f661134bc336053e978c4baae3
TARBALL=/sd/xfer/src/hexedit-1.6.tar.gz
SRC=/build/src/hexedit-1.6
STAGE=/build/pkg/hexedit-${VER}
DEPOT=/build/depots/hexedit-${VER}
PSF=/build/src/hexedit.psf
PREFIX=/opt/hexedit
P="$STAGE$PREFIX"
X="$P/bin/hexedit"
DOC="$P/share/doc/hexedit"
T=/build/tmp/hexedit-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/hexedit-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/hexedit.psf $R/hexedit.configure $R/hexedit.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" "$TM" /opt/autoconf/bin/autoconf /opt/gm4/bin/m4; do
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

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$NC/include -I$NC/include/ncursesw -D_FILE_OFFSET_BITS=64"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
ln -s libncursesw.a nc/libcurses.a
(
  PATH=/opt/autoconf/bin:/opt/gm4/bin:$PATH
  M4=/opt/gm4/bin/m4
  export PATH M4
  autoheader && autoconf
) > autoconf.out 2>&1 || { tail -n 20 autoconf.out; echo "FAIL: autoconf"; exit 1; }
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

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
cp hexedit "$P/bin/hexedit"
chmod 755 "$P/bin/hexedit"
cp hexedit.1 "$P/share/man/man1/hexedit.1"
chmod 644 "$P/share/man/man1/hexedit.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp Changes "$DOC/"
chmod 644 "$DOC/Changes"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W"
printf 'ABCDEFGH' > "$W/f"
SO=$W/s
t() { "$TM" -f /dev/null -S "$SO" "$@"; }
t new-session -d -s h -x 100 -y 30 "TERM=xterm TERMINFO=/opt/ncurses/share/terminfo $X $W/f 2> $W/err"
sleep 3
t capture-pane -p -t h > "$W/1"
t send-keys -t h 5 a
sleep 1
t send-keys -t h C-x
sleep 1
t send-keys -t h y
sleep 2
t kill-server 2> /dev/null || true
grep '41 42 43 44  *45 46 47 48' "$W/1" > /dev/null || { cat "$W/1" "$W/err"; echo "SMOKE FAIL: no bytes on the screen"; exit 1; }
echo "ok: a file on the screen"
eq "$(cat "$W/f")" "ZBCDEFGH" "a byte changed and saved"
cat > "$DOC/README.hpux" << 'EOF'
hexedit 1.6, looks at files and disks in hexadecimal and changes them, for HP-UX 11.11, built with GCC 9.5.0
by recipes/hexedit/build.sh of the hpux-depots repository.

  hexedit file                  F1 for help, Tab for the text side, ^X saves,
                                ^C leaves without saving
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

cp "$R/hexedit.psf" "$PSF"
for cs in hexedit.configure hexedit.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/hexedit-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/hexedit-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/hexedit-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/hexedit-build.status
trap - EXIT
