#!/usr/bin/sh
# Vile 9.8zb, vi like emacs: many windows, macros and coloured syntax,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1042 of docs/NEXT-100.md.
#
# Source: https://invisible-island.net/archives/vile/current/vile-9.8zb.tgz
# The sha256 below is the one Homebrew's formula has.
#
# The syntax filters are built in. ncurses is linked in. The test edits a file
# in a pane of a tmux server of its own.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/vile-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=9.8zb
TARSUM=d6239e6b728fa9d0b49f526d8f0998d2db4b7a7dfc317273dbff7aea2a09ea31
TARBALL=/sd/xfer/src/vile-9.8zb.tgz
SRC=/build/src/vile-9.8zb
STAGE=/build/pkg/vile-${VER}
DEPOT=/build/depots/vile-${VER}
PSF=/build/src/vile.psf
PREFIX=/opt/vile
P="$STAGE$PREFIX"
X="$P/bin/vile"
DOC="$P/share/doc/vile"
T=/build/tmp/vile-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/vile-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/vile.psf $R/vile.configure $R/vile.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" "$TM" /opt/flex/bin/flex $R/vile-tty.sh; do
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
# The rule of mktbls names no libraries.
sed 's,^\(.*-o $(MKTBLS)  $(srcdir)/mktbls.c\)$,\1 $(BUILD_LIBS),' makefile.in > new.m
eq "$(grep -c 'mktbls.c $(BUILD_LIBS)' new.m)" "1" "the rule of mktbls"
cat new.m > makefile.in
echo "== configure: $(date)"
LEX=/opt/flex/bin/flex /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-screen=ncursesw --with-builtin-filters=all --disable-nls --without-x CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 BUILD_LDFLAGS="-L$L" BUILD_LIBS=-lhpuxlibc > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
# These two look for vile and its filters beside a vile in PATH, and in
# /usr/local/bin there is only a link.
for f in vile-pager vile-to-html; do
  { sed 1q "$P/bin/$f"; echo 'PATH=/opt/vile/bin:$PATH; export PATH'; sed 1d "$P/bin/$f"; } > new.f
  cat new.f > "$P/bin/$f"
done
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" -V
sed "s,^PATH=/opt/vile/bin:,PATH=$P/bin:," "$P/bin/vile-to-html" > to-html
sh $R/vile-tty.sh "$X" "$TM" "$T" "$SRC/to-html"
cat > "$DOC/README.hpux" << 'EOF'
vile 9.8zb, vi like emacs: many windows, macros and coloured syntax, for HP-UX 11.11, built with GCC 9.5.0
by recipes/vile/build.sh of the hpux-depots repository.

  vile file.c                   vi's keys; :help, ^X-2 a second window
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/vile.psf" "$PSF"
for cs in vile.configure vile.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/vile-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/vile-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/vile-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/vile-build.status
trap - EXIT
