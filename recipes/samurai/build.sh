#!/usr/bin/sh
# Samurai 1.3, a small build program that reads the files of ninja,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1051 of docs/NEXT-100.md.
#
# Source: https://github.com/michaelforney/samurai/releases/download/1.3/samurai-1.3.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# It starts its jobs with posix_spawn(), which this system has not; it comes from
# tools/hpuxlibc.c. The time of a file has whole seconds here.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/samurai-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.3
TARSUM=1bc020a9e133432df51911ac71cc34322f828934d9a2282ba2916d88c15976af
TARBALL=/sd/xfer/src/samurai-1.3.tar.gz
SRC=/build/src/samurai-1.3
STAGE=/build/pkg/samurai-${VER}
DEPOT=/build/depots/samurai-${VER}
PSF=/build/src/samurai.psf
PREFIX=/opt/samurai
P="$STAGE$PREFIX"
X="$P/bin/samurai"
DOC="$P/share/doc/samurai"
T=/build/tmp/samurai-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/samurai-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/samurai.psf $R/samurai.configure $R/samurai.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
cp os-posix.c os-posix.c.orig
sed 's/st\.st_mtim\.tv_sec \* 1000000000 + st\.st_mtim\.tv_nsec/st.st_mtime * 1000000000/' os-posix.c.orig > os-posix.c
eq "$(grep -c 'st_mtime \* 1000000000;' os-posix.c)" "1" "the time of a file"
# This libc answers NULL to a size of 0: a rule without inputs ended the program.
sed -e 's/return realloc(p, n \* m);/return realloc(p, n * m ? n * m : 1);/' -e 's/p = malloc(n);/p = malloc(n ? n : 1);/' util.c > new.c
eq "$(grep -c 'n \* m ? n \* m : 1' new.c) $(grep -c 'malloc(n ? n : 1)' new.c)" "1 1" "a size of 0"
cat new.c > util.c
# GCC 9.5 takes seven minutes for a 64-bit product with a constant it can see.
sed 's/const uint64_t m = 0xc6a4/volatile const uint64_t m = 0xc6a4/' htab.c > new.c
eq "$(grep -c 'volatile const uint64_t m' new.c)" "1" "the constant of the hash"
cat new.c > htab.c

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" ALL_CFLAGS="-std=gnu99 -O2 -Wall $CPP" LDFLAGS="-L$L" LDLIBS="-lhpuxlibc" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp samu "$P/bin/samu"
chmod 755 "$P/bin/samu"
ln -s samu "$P/bin/ninja"
cp samu.1 "$P/share/man/man1/samu.1"
chmod 644 "$P/share/man/man1/samu.1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/samu
cd "$T"
cat > build.ninja << 'EOF'
cc = /opt/gcc95/bin/gcc
rule cc
  command = $cc -MMD -MF $out.d -c -o $out $in
  depfile = $out.d
  deps = gcc
rule link
  command = $cc -o $out $in
build a.o: cc a.c
build b.o: cc b.c
build prog: link a.o b.o
default prog
EOF
echo '#include "h.h"
int f(void); int main(void) { return f() - H; }' > a.c
echo '#include "h.h"
int f(void) { return H + 3; }' > b.c
echo '#define H 4' > h.h
"$X" -j2 > out 2>&1 || { cat out; echo "SMOKE FAIL: a build"; exit 1; }
rc=0; ./prog || rc=$?
eq "$rc" "3" "a program of two files, two jobs at a time"
eq "$("$X" 2>&1 | sed 's/^samu: //')" "nothing to do" "again"
sleep 2
echo '#define H 5' > h.h
eq "$("$X" -n | grep -c '^\[')" "3" "a header changed: three steps"
"$X" > out 2>&1
eq "$("$X" -t targets all | sort | tr '\n' ' ')" "a.o: cc b.o: cc prog: link " "-t targets all"
sleep 2
echo 'int f(void) { return }' > b.c
rc=0; "$X" > out 2>&1 || rc=$?
eq "$rc $(grep -c 'job failed' out)" "1 1" "a job that fails"
for f in build.ninja a.c b.c h.h a.o b.o b.o.d prog out .ninja_log .ninja_deps; do rm -f "${T:?}/$f"; done
cd "$SRC"
cat > "$DOC/README.hpux" << 'EOF'
samurai 1.3, a small build program that reads the files of ninja, for HP-UX 11.11, built with GCC 9.5.0
by recipes/samurai/build.sh of the hpux-depots repository.

  samu                          in the directory with build.ninja
  samu -C build -j2 target

It takes the place of ninja, whose name it has as a link in /opt/samurai/bin.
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
sh $TOOLS/depot-printf.sh "$P"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/samurai.psf" "$PSF"
for cs in samurai.configure samurai.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/samurai-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/samurai-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/samurai-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/samurai-build.status
trap - EXIT
