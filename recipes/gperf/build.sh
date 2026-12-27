#!/usr/bin/sh
# GNU gperf 3.3 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: writes a C or
# C++ lookup function for a fixed list of words. Many source trees call it when
# they are built. Runs as root on ama-hpux00.
#
# Source: https://ftp.gnu.org/gnu/gperf/gperf-3.3.tar.gz
# The sha256 below is the one FreeBSD's distinfo of devel/gperf has.
#
# It is C++; libstdc++ and libgcc go into the program. HP's <stdio.h> declares
# fseeko() and ftello() under _LARGEFILE_SOURCE, which g++ sets by itself and
# gcc does not, so configure is told to set it for both. _PSTAT64:
# tools/depot-pstat.sh. The package's own test
# suite is run.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/gperf-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.3
TARSUM=fd87e0aba7e43ae054837afd6cd4db03a3f2693deb3619085e6ed9d8d9604ad8
TARBALL=/sd/xfer/src/gperf-3.3.tar.gz
SRC=/build/src/gperf-3.3
STAGE=/build/pkg/gperf-${VER}
DEPOT=/build/depots/gperf-${VER}
PSF=/build/src/gperf.psf
PREFIX=/opt/gperf
P="$STAGE$PREFIX"
X="$P/bin/gperf"
DOC="$P/share/doc/gperf"
T=/build/tmp/gperf-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
CXX=/opt/gcc95/bin/g++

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/gperf.psf $R/gperf.configure $R/gperf.unconfigure "$CXX"; do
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

echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" CC="$CC" CXX="$CXX" CFLAGS="-O2" CXXFLAGS="-O2" \
  CPPFLAGS="-D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-static-libstdc++ -static-libgcc" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/info" "$DOC"
cp src/gperf "$X"
chmod 755 "$X"
cp doc/gperf.1 "$P/share/man/man1/gperf.1"
cp doc/gperf.info "$P/share/info/gperf.info"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/gperf.1" "$P/share/info/gperf.info" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" --version | head -n 1)" "GNU gperf $VER" "--version"
# The package's own suite: it makes C for some twenty word lists, compiles
# and runs it, and compares what comes out.
"$MAKE" -j1 check > check.out 2>&1 || { tail -n 30 check.out; echo "SMOKE FAIL: make check"; exit 1; }
n=$(grep -c '^testing' check.out)
[ "$n" -ge 8 ] || { echo "SMOKE FAIL: make check printed only $n headings"; exit 1; }
echo "ok: make check, $n headings"
cd "$T"
cat > kw.gperf << EOF
struct kw { const char *name; int n; };
%%
show, 1
configure, 2
interface, 3
vlan, 4
trunk, 5
spanning-tree, 6
no, 7
%%
EOF
# The same table as on Linux (x86-64).
eq "$("$X" -t -L ANSI-C < kw.gperf | cksum | awk '{ print $1, $2 }')" "1082368706 4613" "the same bytes as on Linux"
rm -f "${T:?}/kw.gperf"
cat > "$DOC/README.hpux" << EOF
GNU gperf $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/gperf/build.sh of
the hpux-depots repository. libstdc++ is linked in.

  gperf -t -L ANSI-C words.gperf > words.c

The manual is share/info/gperf.info. The code gperf writes is plain C and does
not need anything of this depot.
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
# No object of the package has a format this libc does not know.
seen=0
for o in "$SRC"/src/*.o "$SRC"/lib/*.o; do
  [ -f "$o" ] || continue
  seen=$((seen + 1))
  if strings -a -n 3 "$o" | grep -E '%[-+ #0-9.*]*[jtz][diouxX]|%[-+ #0-9.*]*lc'; then
    echo "FAIL: a C99 format in $o"
    exit 1
  fi
done
[ "$seen" -ge 10 ] || { echo "FAIL: only $seen objects looked at"; exit 1; }
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/gperf.psf" "$PSF"
for cs in gperf.configure gperf.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/gperf-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/gperf-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/gperf-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/gperf-build.status
trap - EXIT
