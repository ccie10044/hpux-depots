#!/usr/bin/sh
# Bvi 1.5.0, vi for binary files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1040 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/bvi/bvi/1.5.0/bvi-1.5.0.src.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# ncurses is linked in; the terminal database is the one of the ncurses depot.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/bvi-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.5.0
TARSUM=6540716a1a3b2b9711635108da14b26baea488881d4a682121c0bddbba6b74cb
TARBALL=/sd/xfer/src/bvi-1.5.0.src.tar.gz
SRC=/build/src/bvi-1.5.0
STAGE=/build/pkg/bvi-${VER}
DEPOT=/build/depots/bvi-${VER}
PSF=/build/src/bvi.psf
PREFIX=/opt/bvi
P="$STAGE$PREFIX"
X="$P/bin/bvi"
DOC="$P/share/doc/bvi"
T=/build/tmp/bvi-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/bvi-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/bvi.psf $R/bvi.configure $R/bvi.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" "$TM" $R/bvi-tty.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -I$NC/include/ncursesw -I$NC/include"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --datadir="$PREFIX/share" CC="$CC" CFLAGS="-O2 -Wall" \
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
cp bvi "$P/bin/bvi"
chmod 755 "$P/bin/bvi"
cp bmore "$P/bin/bmore"
chmod 755 "$P/bin/bmore"
for n in bview bvedit; do ln "$P/bin/bvi" "$P/bin/$n"; done
mkdir -p "$P/lib/bmore"
cp bmore.help "$P/lib/bmore/"
chmod 644 "$P/lib/bmore/bmore.help"
cp bvi.1 "$P/share/man/man1/bvi.1"
chmod 644 "$P/share/man/man1/bvi.1"
cp bmore.1 "$P/share/man/man1/bmore.1"
chmod 644 "$P/share/man/man1/bmore.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp CHANGES "$DOC/"
chmod 644 "$DOC/CHANGES"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
sh $R/bvi-tty.sh "$X" "$TM" "$T"
cat > "$DOC/README.hpux" << 'EOF'
bvi 1.5.0, vi for binary files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/bvi/build.sh of the hpux-depots repository.

  bvi file                      hex on the left, characters on the right; Tab
                                changes sides; the commands are those of vi
  :s/ and /                     search for characters, \\ and # for hex bytes
  bmore file                    pages through a binary file

Unlike vi it does not insert or delete until ":set memmove" is given.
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

cp "$R/bvi.psf" "$PSF"
for cs in bvi.configure bvi.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/bvi-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/bvi-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/bvi-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/bvi-build.status
trap - EXIT
