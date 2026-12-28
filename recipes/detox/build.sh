#!/usr/bin/sh
# Detox 3.0.1, renames files whose names have blanks and odd characters,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1005 of docs/NEXT-100.md.
#
# Source: https://github.com/dharple/detox/releases/download/v3.0.1/detox-3.0.1.zip
# The sha256 below is the one Homebrew's formula has.
#
# The tests of the package need bash and the realpath of GNU; the checks below
# are this recipe's.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/detox-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.0.1
TARSUM=425a02fda04103b86abe7f83bdd4c73de5c9c9f69041fb16e9e2e602dd78495b
TARBALL=/sd/xfer/src/detox-3.0.1.zip
SRC=/build/src/detox-3.0.1
STAGE=/build/pkg/detox-${VER}
DEPOT=/build/depots/detox-${VER}
PSF=/build/src/detox.psf
PREFIX=/opt/detox
P="$STAGE$PREFIX"
X="$P/bin/detox"
DOC="$P/share/doc/detox"
T=/build/tmp/detox-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/detox-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/detox.psf $R/detox.configure $R/detox.unconfigure $TOOLS/hpuxlibc.sh; do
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
/opt/unzip/bin/unzip -q "$TARBALL" -d /build/src
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 -C src > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail install.out; exit 1; }
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
RC=$P/etc/detoxrc
[ -f "$RC" ]
mkdir "$T/d" "$T/d/sub dir"
cd "$T/d"
echo 1 > "a file (1).txt"
echo 2 > "sub dir/two  &  three"
echo 3 > plain
printf 4 > "$(printf 'caf\351')"
"$X" -f "$RC" -n -r "$T/d" > "$T/out"
eq "$(ls | sort | tr '\n' ' ')" "$(printf 'a file (1).txt caf\351 plain sub dir ')" "-n renames nothing"
"$X" -f "$RC" -r "$T/d"
eq "$(ls | grep -v caf | sort | tr '\n' ' ')" "a_file-1.txt plain sub_dir " "names"
eq "$(ls sub_dir)" "two_and_three" "in a directory"
rm -f a_file-1.txt plain sub_dir/two_and_three caf*
echo 1 > "x y"
echo 2 > x_y
"$X" -f "$RC" "x y" > "$T/out" 2>&1 || true
eq "$(cat x_y)" "2" "a file that is there is not written over"
rm -f "x y" x_y
eq "$(printf 'one two;three\n' | "$P/bin/inline-detox" -f "$RC")" "one_two_three" "inline-detox"
printf '\351t\351\n' > "$T/in"
eq "$("$X" --inline -f "$RC" -s iso8859_1 < "$T/in" | "$PERL" -0777 -ne 'print unpack("H*", $_)')" "c3a974c3a90a" "ISO 8859-1 to UTF-8"
cd "$SRC"
rmdir "$T/d/sub_dir" "$T/d"
rm -f "${T:?}/out" "${T:?}/in"
cat > "$DOC/README.hpux" << 'EOF'
detox 3.0.1, renames files whose names have blanks and odd characters, for HP-UX 11.11, built with GCC 9.5.0
by recipes/detox/build.sh of the hpux-depots repository.

  detox -n -r dir               says what it would rename, and does nothing
  detox -r dir
  ls | inline-detox             for names in a pipe

The rules are in /opt/detox/etc/detoxrc; ~/.detoxrc comes before it.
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

cp "$R/detox.psf" "$PSF"
for cs in detox.configure detox.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/detox-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/detox-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/detox-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/detox-build.status
trap - EXIT
