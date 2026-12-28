#!/usr/bin/sh
# GNU dbm 1.26, a file of names and values, with a shell for it,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1095 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/gdbm/gdbm-1.26.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The library is static, for other recipes. The tests of the package want
# functions in the shell and delete directories recursively; the checks below are
# this recipe's.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/gdbm-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.26
TARSUM=6a24504a14de4a744103dcb936be976df6fbe88ccff26065e54c1c47946f4a5e
TARBALL=/sd/xfer/src/gdbm-1.26.tar.gz
SRC=/build/src/gdbm-1.26
STAGE=/build/pkg/gdbm-${VER}
DEPOT=/build/depots/gdbm-${VER}
PSF=/build/src/gdbm.psf
PREFIX=/opt/gdbm
P="$STAGE$PREFIX"
X="$P/bin/gdbm"
DOC="$P/share/doc/gdbm"
T=/build/tmp/gdbm-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/gdbm-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/gdbm.psf $R/gdbm.configure $R/gdbm.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -Dblksize_t=long"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-shared --disable-nls --without-readline --enable-libgdbm-compat CC="$CC" CFLAGS="-O2 -Wall" \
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
cp tools/gdbmtool "$P/bin/gdbmtool"
chmod 755 "$P/bin/gdbmtool"
cp tools/gdbm_dump "$P/bin/gdbm_dump"
chmod 755 "$P/bin/gdbm_dump"
cp tools/gdbm_load "$P/bin/gdbm_load"
chmod 755 "$P/bin/gdbm_load"
cp doc/gdbmtool.1 "$P/share/man/man1/gdbmtool.1"
chmod 644 "$P/share/man/man1/gdbmtool.1"
cp doc/gdbm_dump.1 "$P/share/man/man1/gdbm_dump.1"
chmod 644 "$P/share/man/man1/gdbm_dump.1"
cp doc/gdbm_load.1 "$P/share/man/man1/gdbm_load.1"
chmod 644 "$P/share/man/man1/gdbm_load.1"
mkdir -p "$P/lib" "$P/include"
cp src/.libs/libgdbm.a compat/.libs/libgdbm_compat.a "$P/lib/"
cp src/gdbm.h compat/ndbm.h compat/dbm.h "$P/include/"
chmod 644 "$P"/lib/*.a "$P"/include/*.h
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxlibc.a" "$a" || exit 1
done
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
G=$P/bin/gdbmtool
"$PERL" -e 'print "store key$_ ", "v" x ($_ % 300 + 1), "\n" for 1 .. 5000' > "$T/in"
"$G" -n "$T/a.db" < "$T/in" > /dev/null
eq "$("$G" -r "$T/a.db" count | tr -cd '0-9')" "5000" "5000 names"
eq "$("$G" -r "$T/a.db" fetch key299 | tr -d '\n' | wc -c | tr -d ' ')" "300" "a value"
"$P/bin/gdbm_dump" "$T/a.db" "$T/a.dump"
"$P/bin/gdbm_load" -r "$T/a.dump" "$T/b.db" 2> /dev/null || "$P/bin/gdbm_load" "$T/a.dump" "$T/b.db"
eq "$("$G" -r "$T/b.db" count | tr -cd '0-9')" "5000" "dumped and loaded"
"$G" "$T/b.db" delete key7
eq "$("$G" -r "$T/b.db" fetch key7 2>&1 | grep -c 'No such item found') $("$G" -r "$T/b.db" count | tr -cd '0-9')" "1 4999" "a name deleted"
cat > "$T/t.c" << 'EOF'
#include <gdbm.h>
#include <string.h>
int main(int c, char **v) { datum k, d; GDBM_FILE f = gdbm_open(v[1], 0, GDBM_READER, 0, 0); (void)c; k.dptr = "key2"; k.dsize = 4; d = gdbm_fetch(f, k); return d.dsize == 3 && !memcmp(d.dptr, "vvv", 3) ? 0 : 1; }
EOF
"$CC" -I"$P/include" -o "$T/t" "$T/t.c" "$P/lib/libgdbm.a" -L"$L" -lhpuxlibc
"$T/t" "$T/a.db"
echo "ok: a C program with the library"
for f in in a.db b.db a.dump t.c t; do rm -f "${T:?}/$f"; done
cat > "$DOC/README.hpux" << 'EOF'
GNU dbm 1.26, a file of names and values, with a shell for it, for HP-UX 11.11, built with GCC 9.5.0
by recipes/gdbm/build.sh of the hpux-depots repository.

  gdbmtool file.db store name value
  gdbmtool file.db fetch name
  gdbm_dump file.db file.dump   as text, to be loaded on another machine

The library is /opt/gdbm/lib/libgdbm.a, with the ndbm calls in
libgdbm_compat.a.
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

cp "$R/gdbm.psf" "$PSF"
for cs in gdbm.configure gdbm.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/gdbm-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/gdbm-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/gdbm-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/gdbm-build.status
trap - EXIT
