#!/usr/bin/sh
# GNU ed 1.22.6, the line editor,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1023 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/ed/ed-1.22.6.tar.lz
# The sha256 below is the one Homebrew's formula has.
#
# The programs are ged and gred, so that HP's /usr/bin/ed stays the one that is
# found under its name. The check script of the package deletes a directory
# recursively; the loop below runs the same comparisons.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ed-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.22.6
TARSUM=3f33b22135219c39c3c695f7b7171c2567d3e2a17c798c0a90607320cbb268f2
TARBALL=/sd/xfer/src/ed-1.22.6.tar.lz
SRC=/build/src/ed-1.22.6
STAGE=/build/pkg/ed-${VER}
DEPOT=/build/depots/ed-${VER}
PSF=/build/src/ed.psf
PREFIX=/opt/ed
P="$STAGE$PREFIX"
X="$P/bin/ed"
DOC="$P/share/doc/ed"
T=/build/tmp/ed-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ed.psf $R/ed.configure $R/ed.unconfigure ; do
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
# In two steps: a pipeline would hide a failure of the first (README).
/opt/lzip/bin/lzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"
cd "$SRC"
CPP=""
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --program-prefix=g --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" > configure.out 2>&1 || { tail configure.out; exit 1; }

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
cp ed "$P/bin/ged"
sed "s,ed ,ged ,; s,/bin/ed,$PREFIX/bin/ged," red > "$P/bin/gred"
chmod 755 "$P/bin/ged" "$P/bin/gred"
sed "s/^\.TH ED/.TH GED/" doc/ed.1 > "$P/share/man/man1/ged.1"
chmod 644 "$P/share/man/man1/ged.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp doc/ed.info "$DOC/"
chmod 644 "$DOC/ed.info"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/ged
cat "$P/bin/gred"
mkdir "$SRC/suite"
cd "$SRC/suite"
cp ../testsuite/test.txt ../testsuite/test.bin .
: > empty
n=0 bad=0
for i in ../testsuite/*.err; do
  n=$((n + 3))
  if "$X" -s test.txt < "$i" > /dev/null 2>&1; then echo "differs: $i ends with 0"; bad=$((bad + 1)); fi
  if "$X" -sl test.txt < "$i" > /dev/null 2>&1; then :; else echo "differs: $i with -l"; bad=$((bad + 1)); fi
  if cat "$i" | "$X" -s test.txt > /dev/null 2>&1; then echo "differs: $i in a pipe"; bad=$((bad + 1)); fi
  cmp -s out.ro test.txt || { echo "differs: $i changes the text"; bad=$((bad + 1)); }
  rm -f out.ro
done
for i in ../testsuite/*.ed; do
  b=$(basename "$i" .ed)
  n=$((n + 1))
  "$X" test.txt < "$i" > out.log 2>&1 || { echo "differs: $b.ed ends with an error"; bad=$((bad + 1)); }
  cmp -s out.o ../testsuite/$b.r || { echo "differs: $b.ed"; bad=$((bad + 1)); }
  rm -f out.o out.log
done
[ "$n" -gt 100 ]
eq "$bad of $n" "0 of $n" "the comparisons of the package"
cd "$SRC"
printf 'a\nhello\n.\n,s/l/L/g\nw %s\nq\n' "$T/f" | "$X" -s
eq "$(cat "$T/f")" "heLLo" "an edit in a script"
rm -f "${T:?}/f"
cat > "$DOC/README.hpux" << 'EOF'
GNU ed 1.22.6, the line editor, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ed/build.sh of the hpux-depots repository.

  ged file                      as ed, with an unlimited length of a line,
                                -E for extended regular expressions, and names
                                of files from ! commands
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

cp "$R/ed.psf" "$PSF"
for cs in ed.configure ed.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ed-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ed-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ed-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ed-build.status
trap - EXIT
