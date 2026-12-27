#!/usr/bin/sh
# UnRTF 0.21.14, turns RTF files into text, HTML or LaTeX,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1027 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/unrtf/unrtf-0.21.14.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The tests of the package only ask that each file converts; the texts of a few
# are compared here as well. libiconv is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/unrtf-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.21.14
TARSUM=b1f72e87f195bd50dbc974b800918df61c881706c11716b7bd0a1981e81b9587
TARBALL=/sd/xfer/src/unrtf-0.21.14.tar.gz
SRC=/build/src/unrtf-0.21.14
STAGE=/build/pkg/unrtf-${VER}
DEPOT=/build/depots/unrtf-${VER}
PSF=/build/src/unrtf.psf
PREFIX=/opt/unrtf
P="$STAGE$PREFIX"
X="$P/bin/unrtf"
DOC="$P/share/doc/unrtf"
T=/build/tmp/unrtf-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/unrtf-hpuxlibc
IC=/opt/libiconv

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/unrtf.psf $R/unrtf.configure $R/unrtf.unconfigure $TOOLS/hpuxlibc.sh "$IC/lib/libiconv.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$IC/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --datadir="$PREFIX/share" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="$IC/lib/libiconv.a -lhpuxlibc" > configure.out 2>&1 ||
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
cp src/unrtf "$P/bin/unrtf"
chmod 755 "$P/bin/unrtf"
cp doc/unrtf.1 "$P/share/man/man1/unrtf.1"
chmod 644 "$P/share/man/man1/unrtf.1"
mkdir -p "$P/share/unrtf"
cp outputs/*.conf outputs/SYMBOL.charmap "$P/share/unrtf/"
cp charmaps/*.charmap "$P/share/unrtf/" 2> /dev/null || true
chmod 644 "$P"/share/unrtf/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
n=0
for k in html latex text; do
  for f in tests/*.rtf; do
    "$X" -P "$P/share/unrtf" --nopict --$k "$f" > "$T/out" 2> "$T/err" || { cat "$T/err"; echo "SMOKE FAIL: --$k $f"; exit 1; }
    [ -s "$T/out" ] || { echo "SMOKE FAIL: nothing from --$k $f"; exit 1; }
    n=$((n + 1))
  done
done
echo "ok: $n conversions"
printf '%s\n' '{\rtf1\ansi Hello {\b bold} \u228\'"'"'e4 end\par}' > "$T/a.rtf"
eq "$("$X" -P "$P/share/unrtf" --text "$T/a.rtf" | tail -n 1)" "Hello bold $(printf '\303\244') end" "text"
"$X" -P "$P/share/unrtf" --html "$T/a.rtf" | grep -E 'Hello <b>bold *</b>' > /dev/null
echo "ok: HTML"
rm -f "${T:?}/out" "${T:?}/err" "${T:?}/a.rtf"
cat > "$DOC/README.hpux" << 'EOF'
UnRTF 0.21.14, turns RTF files into text, HTML or LaTeX, for HP-UX 11.11, built with GCC 9.5.0
by recipes/unrtf/build.sh of the hpux-depots repository.

  unrtf --text letter.rtf
  unrtf --html letter.rtf > letter.html

Pictures are written as files into the current directory unless --nopict is
given.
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

cp "$R/unrtf.psf" "$PSF"
for cs in unrtf.configure unrtf.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/unrtf-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/unrtf-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/unrtf-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/unrtf-build.status
trap - EXIT
