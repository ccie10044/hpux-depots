#!/usr/bin/sh
# Zopfli 1.0.3, the smallest gzip and PNG files, slowly,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1019 of docs/NEXT-100.md.
#
# Source: https://github.com/google/zopfli/archive/refs/tags/zopfli-1.0.3.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Compiled here by name: its make file asks for -ansi, with which the headers of
# this system hide half of what they have. zopflipng is C++; libstdc++ is linked
# in. It compared four bytes at a time at any address, which PA-RISC answers with
# a bus error; it now compares one by one.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/zopfli-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.0.3
TARSUM=e955a7739f71af37ef3349c4fa141c648e8775bceb2195be07e86f8e638814bd
TARBALL=/sd/xfer/src/zopfli-1.0.3.tar.gz
SRC=/build/src/zopfli-zopfli-1.0.3
STAGE=/build/pkg/zopfli-${VER}
DEPOT=/build/depots/zopfli-${VER}
PSF=/build/src/zopfli.psf
PREFIX=/opt/zopfli
P="$STAGE$PREFIX"
X="$P/bin/zopfli"
DOC="$P/share/doc/zopfli"
T=/build/tmp/zopfli-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/zopfli-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/zopfli.psf $R/zopfli.configure $R/zopfli.unconfigure $TOOLS/hpuxlibc.sh; do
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
cp src/zopfli/lz77.c lz77.c.orig
sed 's/^  } else if (sizeof(unsigned int) == 4) {$/  } else if (0) {/' lz77.c.orig > src/zopfli/lz77.c
eq "$(grep -c '} else if (0) {' src/zopfli/lz77.c)" "1" "no integers read at odd addresses"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
for f in src/zopfli/*.c; do run "$CC" -O2 -Wall $CPP -c -o "$(basename "$f" .c).o" "$f"; done
run "$CC" -o zopfli blocksplitter.o cache.o deflate.o gzip_container.o hash.o katajainen.o lz77.o squeeze.o tree.o util.o zlib_container.o zopfli_lib.o zopfli_bin.o -L"$L" -lhpuxlibc -lm
for f in src/zopflipng/lodepng/lodepng.cpp src/zopflipng/lodepng/lodepng_util.cpp src/zopflipng/zopflipng_lib.cc src/zopflipng/zopflipng_bin.cc; do
  run "$CXX" -O2 -Wall -c -o "$(basename "$f" | sed 's/\.c.*//')-png.o" "$f"
done
run "$CXX" -static-libstdc++ -static-libgcc -o zopflipng *-png.o blocksplitter.o cache.o deflate.o gzip_container.o hash.o katajainen.o lz77.o squeeze.o tree.o util.o zlib_container.o zopfli_lib.o -L"$L" -lhpuxlibc -lm
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp zopfli "$P/bin/zopfli"
chmod 755 "$P/bin/zopfli"
cp zopflipng "$P/bin/zopflipng"
chmod 755 "$P/bin/zopflipng"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp README.zopflipng "$DOC/"
chmod 644 "$DOC/README.zopflipng"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cp src/zopfli/deflate.c "$T/a"
"$X" "$T/a"
/usr/contrib/bin/gzip -dc "$T/a.gz" | cmp - "$T/a"
small=$(wc -c < "$T/a.gz")
/usr/contrib/bin/gzip -9 -c "$T/a" > "$T/b.gz"
[ "$small" -lt "$(wc -c < "$T/b.gz")" ] || { echo "SMOKE FAIL: no smaller than gzip -9"; exit 1; }
echo "ok: $small bytes, gzip -9 $(wc -c < "$T/b.gz" | tr -d ' ')"
# A picture of 64 by 64, made by hand: grey, each line a ramp, not packed.
"$PERL" -MCompress::Zlib -e '
  sub c { my ($t, $d) = @_; return pack("N", length $d) . $t . $d . pack("N", crc32($t . $d)) }
  my $raw = join "", map { my $y = $_; "\0" . join "", map { chr(($_ * 4 + $y) % 256) } 0 .. 63 } 0 .. 63;
  open F, ">", $ARGV[0] or die; binmode F;
  print F "\x89PNG\r\n\x1a\n", c("IHDR", pack("NNC5", 64, 64, 8, 0, 0, 0, 0)), c("IDAT", compress($raw, 0)), c("IEND", "");
  close F' "$T/a.png"
"$P/bin/zopflipng" -y "$T/a.png" "$T/b.png" > "$T/out"
grep 'Result is smaller' "$T/out" > /dev/null || { cat "$T/out"; echo "SMOKE FAIL: zopflipng"; exit 1; }
"$PERL" -MCompress::Zlib -e 'local $/; open F, "<", $ARGV[0]; binmode F; $_ = <F>; my ($p, $d) = (8, ""); while ($p < length) { my ($l, $t) = unpack "Na4", substr($_, $p); $d .= substr($_, $p + 8, $l) if $t eq "IDAT"; $p += 12 + $l } exit(length(uncompress($d)) > 0 ? 0 : 1)' "$T/b.png"
echo "ok: zopflipng, $(wc -c < "$T/b.png" | tr -d ' ') of $(wc -c < "$T/a.png" | tr -d ' ') bytes"
for f in a a.gz b.gz a.png b.png out; do rm -f "${T:?}/$f"; done
cat > "$DOC/README.hpux" << 'EOF'
Zopfli 1.0.3, the smallest gzip and PNG files, slowly, for HP-UX 11.11, built with GCC 9.5.0
by recipes/zopfli/build.sh of the hpux-depots repository.

  zopfli file                   file.gz, 3 to 8 % smaller than gzip -9 makes it
  zopflipng in.png out.png      the same picture in fewer bytes

It takes about a hundred times as long as gzip.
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

cp "$R/zopfli.psf" "$PSF"
for cs in zopfli.configure zopfli.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/zopfli-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/zopfli-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/zopfli-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/zopfli-build.status
trap - EXIT
