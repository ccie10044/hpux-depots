#!/usr/bin/sh
# Mtools 4.0.50, reads and writes MS-DOS disks and their images,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1093 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/mtools/mtools-4.0.50.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# For the floppy drive and for disk images. Built without floppyd (which wants
# X11). The test makes an image and works in it. The iconv() of HP-UX knows no code
# page of DOS; GNU libiconv is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/mtools-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.0.50
TARSUM=7f078accae7551c6b3a316ccd8296357329f7bbbc09583dcd1a2bbaeb081a7a4
TARBALL=/sd/xfer/src/mtools-4.0.50.tar.gz
SRC=/build/src/mtools-4.0.50
STAGE=/build/pkg/mtools-${VER}
DEPOT=/build/depots/mtools-${VER}
PSF=/build/src/mtools.psf
PREFIX=/opt/mtools
P="$STAGE$PREFIX"
X="$P/bin/mtools"
DOC="$P/share/doc/mtools"
T=/build/tmp/mtools-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/mtools-hpuxlibc
ICONV=/opt/libiconv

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/mtools.psf $R/mtools.configure $R/mtools.unconfigure $TOOLS/hpuxlibc.sh "$ICONV/lib/libiconv.a"; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"img a b; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -I$ICONV/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --sysconfdir="$PREFIX/etc" --disable-floppyd --without-x CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="$ICONV/lib/libiconv.a -lhpuxlibc" > configure.out 2>&1 ||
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
"$MAKE" install-links install-man DESTDIR="$STAGE" MAKEINFO=true > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
mkdir -p "$P/etc"
# With this line in it every command stops.
sed '/^SAMPLE FILE$/d' mtools.conf > "$P/etc/mtools.conf"
eq "$(grep -c '^[^#]' "$P/etc/mtools.conf" || true)" "0" "mtools.conf has comments only"
chmod 644 "$P/etc/mtools.conf"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
B=$P/bin
export MTOOLSRC=/dev/null MTOOLS_SKIP_CHECK=1
"$PERL" -e 'srand 2; print pack("N", rand 4294967295) for 1 .. 60000' > "$T/a"
"$B/mformat" -C -f 1440 -v TESTDISK -i "$T/img" ::
eq "$(wc -c < "$T/img" | tr -d ' ')" "1474560" "an image of 1.44 MB"
"$B/mmd" -i "$T/img" ::sub
"$B/mcopy" -i "$T/img" "$T/a" "::sub/a rather long name.bin"
"$B/mdir" -i "$T/img" -b ::sub | grep '/sub/a rather long name.bin' > /dev/null
echo "ok: a long name in a directory"
"$B/mcopy" -i "$T/img" "::sub/a rather long name.bin" "$T/b"
cmp "$T/a" "$T/b"
echo "ok: 240,000 bytes in and out"
eq "$(MTOOLSRC=$P/etc/mtools.conf "$B/mdir" -i "$T/img" -b ::sub 2>&1 | grep -c '^::/sub/')" "$("$B/mdir" -i "$T/img" -b ::sub | grep -c '^::/sub/')" "with the mtools.conf of the depot"
for l in en_US.utf8 en_US.iso88591; do
  case $l in *utf8) n=$(printf 'K\303\244se f\303\274r Zw\303\266lf.txt') ;; *) n=$(printf 'K\344se f\374r Zw\366lf.txt') ;; esac
  LC_ALL=$l "$B/mcopy" -o -i "$T/img" "$T/a" "::sub/$n"
  eq "$(LC_ALL=$l "$B/mdir" -i "$T/img" -b ::sub | sed -n 's,^::/sub/K,K,p')" "$n" "a name with umlauts, $l"
  LC_ALL=$l "$B/mdel" -i "$T/img" "::sub/$n"
done
"$B/mdel" -i "$T/img" "::sub/a rather long name.bin"
"$B/minfo" -i "$T/img" :: | grep -i 'sectors per track: 18' > /dev/null
"$B/mlabel" -s -i "$T/img" :: | grep TESTDISK > /dev/null
echo "ok: minfo, mlabel"
rm -f "${T:?}/a"
rm -f "${T:?}/b"
rm -f "${T:?}/img"
cat > "$DOC/README.hpux" << 'EOF'
mtools 4.0.50, reads and writes MS-DOS disks and their images, for HP-UX 11.11, built with GCC 9.5.0
by recipes/mtools/build.sh of the hpux-depots repository.

  mdir -i image.img ::          an image; :: is its top directory
  mcopy -i image.img file ::
  mformat -C -f 1440 -i new.img ::

Drives get letters in /opt/mtools/etc/mtools.conf.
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

cp "$R/mtools.psf" "$PSF"
for cs in mtools.configure mtools.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/mtools-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/mtools-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/mtools-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/mtools-build.status
trap - EXIT
