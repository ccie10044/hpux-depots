#!/usr/bin/sh
# GNU GLOBAL 7.0, finds definitions and uses in source files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1058 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/global/global-7.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Without gtags-cscope, sqlite and the plug-in for ctags. The libc's pread() and
# pwrite() take 32 bits of a 64-bit position: the index was a gigabyte of holes.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/global-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=7.0
TARSUM=9c7726c985f6da1f4d17825d371ee6156d4aa5cb1c9b8a715ad1298c83b828db
TARBALL=/sd/xfer/src/global-7.0.tar.gz
SRC=/build/src/global-7.0
STAGE=/build/pkg/global-${VER}
DEPOT=/build/depots/global-${VER}
PSF=/build/src/global.psf
PREFIX=/opt/global
P="$STAGE$PREFIX"
X="$P/bin/global"
DOC="$P/share/doc/global"
T=/build/tmp/global-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/global-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/global.psf $R/global.configure $R/global.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -D_LARGEFILE64_SOURCE -Dpread=pread64 -Dpwrite=pwrite64"
# The plug-ins for ctags are shared libraries, which this build does not make.
sed 's/^\(SUBDIRS = .*\) plugin-factory /\1 /' Makefile.in > new.mk
eq "$(grep '^SUBDIRS = ' new.mk | grep -c plugin-factory || true)" "0" "no plug-ins"
cat new.mk > Makefile.in
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --localstatedir="$PREFIX/var" --disable-gtagscscope --without-sqlite3 --without-exuberant-ctags --without-universal-ctags --with-posix-sort=/usr/bin/sort --disable-shared --disable-parallel CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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
cp global/global "$P/bin/global"
chmod 755 "$P/bin/global"
cp gtags/gtags "$P/bin/gtags"
chmod 755 "$P/bin/gtags"
cp htags/htags "$P/bin/htags"
chmod 755 "$P/bin/htags"
cp gozilla/gozilla "$P/bin/gozilla"
chmod 755 "$P/bin/gozilla"
cp globash/globash "$P/bin/globash"
chmod 755 "$P/bin/globash"
cp global/global.1 "$P/share/man/man1/global.1"
chmod 644 "$P/share/man/man1/global.1"
cp gtags/gtags.1 "$P/share/man/man1/gtags.1"
chmod 644 "$P/share/man/man1/gtags.1"
cp htags/htags.1 "$P/share/man/man1/htags.1"
chmod 644 "$P/share/man/man1/htags.1"
cp gozilla/gozilla.1 "$P/share/man/man1/gozilla.1"
chmod 644 "$P/share/man/man1/gozilla.1"
mkdir -p "$P/share/gtags"
cp gtags.conf gtags.vim gtags.el gtags.pl "$P/share/gtags/"
chmod 644 "$P"/share/gtags/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp FAQ "$DOC/"
chmod 644 "$DOC/FAQ"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir "$T/s"
cd "$T/s"
printf 'int twice(int a)\n{\n\treturn 2 * a;\n}\n' > a.c
printf 'int twice(int);\nint main(void)\n{\n\treturn twice(3) + other;\n}\n' > b.c
printf 'class Box {\n  int size() { return 1; }\n}\n' > Box.java
"$P/bin/gtags"
export PATH="$P/bin:$PATH"
eq "$("$X" -x twice)" "twice               1 a.c              int twice(int a)" "a definition"
eq "$("$X" -rx twice | tr -s ' ' | cut -d' ' -f1-3 | tr '\n' '|')" "twice 1 b.c|twice 4 b.c|" "its uses"
eq "$("$X" -s other)" "b.c" "another symbol"
eq "$("$X" -c tw)" "twice" "names that begin with"
eq "$("$X" -x size | tr -s ' ' | cut -d' ' -f3)" "Box.java" "Java"
printf 'int more(void) { return 0; }\n' > c.c
"$X" -u
eq "$("$X" more)" "c.c" "global -u"
for f in a.c b.c c.c Box.java GTAGS GRTAGS GPATH; do rm -f "${T:?}/s/$f"; done
cd "$SRC"
rmdir "$T/s"
cat > "$DOC/README.hpux" << 'EOF'
GNU GLOBAL 7.0, finds definitions and uses in source files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/global/build.sh of the hpux-depots repository.

  gtags                         once, at the top of the sources
  global -x name ; global -rx name ; global -u

It reads C, C++, Yacc, Java, PHP and assembler. For Vim there is
/opt/global/share/gtags/gtags.vim. gtags.conf is found when it is named:
GTAGSCONF=/opt/global/share/gtags/gtags.conf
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

cp "$R/global.psf" "$PSF"
for cs in global.configure global.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/global-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/global-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/global-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/global-build.status
trap - EXIT
