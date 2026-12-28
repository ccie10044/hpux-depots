#!/usr/bin/sh
# Pbzip2 1.1.13, bzip2 with a thread for each processor,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1022 of docs/NEXT-100.md.
#
# Source: https://launchpad.net/pbzip2/1.1/1.1.13/+download/pbzip2-1.1.13.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The file comes from a mirror of the distributions, because the site of the
# project did not answer; the sum is the same. C++; libbz2 and libstdc++ are
# linked in. A thread gets 1 MB of stack, HP-UX gives 64 KB. The option
# -l, which asks for the load, is left out: HP-UX has no getloadavg().
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/pbzip2-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.1.13
TARSUM=8fd13eaaa266f7ee91f85c1ea97c86d9c9cc985969db9059cdebcb1e1b7bdbe6
TARBALL=/sd/xfer/src/pbzip2-1.1.13.tar.gz
SRC=/build/src/pbzip2-1.1.13
STAGE=/build/pkg/pbzip2-${VER}
DEPOT=/build/depots/pbzip2-${VER}
PSF=/build/src/pbzip2.psf
PREFIX=/opt/pbzip2
P="$STAGE$PREFIX"
X="$P/bin/pbzip2"
DOC="$P/share/doc/pbzip2"
T=/build/tmp/pbzip2-smoke-check.$$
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/pbzip2.psf $R/pbzip2.configure $R/pbzip2.unconfigure /opt/bzip2/lib/libbz2.a; do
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
cd "$SRC"
CPP="-I/opt/bzip2/include -D_REENTRANT -D_LARGEFILE64_SOURCE -D_FILE_OFFSET_BITS=64 -DUSE_STACKSIZE_CUSTOMIZATION -DPBZIP_NO_LOADAVG"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
cp pbzip2.cpp pbzip2.cpp.orig
sed 's/^static int ChildThreadStackSize = 0;/static int ChildThreadStackSize = 1048576;/' pbzip2.cpp.orig > pbzip2.cpp
eq "$(grep -c '^static int ChildThreadStackSize = 1048576;' pbzip2.cpp)" "1" "the stack of a thread"
run "$CXX" -O2 $CPP -c pbzip2.cpp BZ2StreamScanner.cpp ErrorContext.cpp
run "$CXX" -static-libstdc++ -static-libgcc -o pbzip2 pbzip2.o BZ2StreamScanner.o ErrorContext.o /opt/bzip2/lib/libbz2.a -lpthread
echo "== compiled: $(date)"

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp pbzip2 "$P/bin/pbzip2"
chmod 755 "$P/bin/pbzip2"
ln "$P/bin/pbzip2" "$P/bin/pbunzip2"
ln "$P/bin/pbzip2" "$P/bin/pbzcat"
cp pbzip2.1 "$P/share/man/man1/pbzip2.1"
chmod 644 "$P/share/man/man1/pbzip2.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cat "$CC" "$CXX" "$MAKE" > "$T/a"
for n in 1 3; do
  "$X" -k -c -p$n "$T/a" > "$T/a.bz2"
  /opt/bzip2/bin/bzip2 -dc "$T/a.bz2" | cmp - "$T/a"
  "$P/bin/pbzcat" -p$n "$T/a.bz2" | cmp - "$T/a"
  echo "ok: $n threads, $(wc -c < "$T/a.bz2" | tr -d ' ') of $(wc -c < "$T/a" | tr -d ' ') bytes, bzip2 reads it"
done
/opt/bzip2/bin/bzip2 -c "$T/a" > "$T/a.bz2"
"$X" -dc "$T/a.bz2" | cmp - "$T/a"
echo "ok: reads a file of bzip2"
rm -f "${T:?}/a" "${T:?}/a.bz2"
cat > "$DOC/README.hpux" << 'EOF'
pbzip2 1.1.13, bzip2 with a thread for each processor, for HP-UX 11.11, built with GCC 9.5.0
by recipes/pbzip2/build.sh of the hpux-depots repository.

  pbzip2 file; pbzip2 -d file.bz2; pbzip2 -p4 file
  tar cf - dir | pbzip2 -c > dir.tar.bz2

It asks HP-UX for the number of processors in vain and takes one: give -p<n> on
a machine with more.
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
sh $TOOLS/depot-printf.sh -o "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/pbzip2.psf" "$PSF"
for cs in pbzip2.configure pbzip2.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/pbzip2-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/pbzip2-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/pbzip2-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/pbzip2-build.status
trap - EXIT
