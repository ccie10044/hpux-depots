#!/usr/bin/sh
# Brotli 1.2.1, the compression of the web (Content-Encoding: br),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1018 of docs/NEXT-100.md.
#
# Source: https://github.com/google/brotli/archive/refs/tags/v1.2.1.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its make files are for CMake, so the few files are compiled here by name. The
# libraries are static, for other recipes. GCC 9.5 thinks for a minute and more
# about each multiplication of 64 bits by a constant, and the hashes of the
# encoder have dozens: the constants are volatile here.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/brotli-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.2.1
TARSUM=98d35d11a78dc453aebb7d10c3748f3f73ff78c8267c0dc697b8631f67bf7e8f
TARBALL=/sd/xfer/src/brotli-v1.2.1.tar.gz
SRC=/build/src/brotli-1.2.1
STAGE=/build/pkg/brotli-${VER}
DEPOT=/build/depots/brotli-${VER}
PSF=/build/src/brotli.psf
PREFIX=/opt/brotli
P="$STAGE$PREFIX"
X="$P/bin/brotli"
DOC="$P/share/doc/brotli"
T=/build/tmp/brotli-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/brotli-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/brotli.psf $R/brotli.configure $R/brotli.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -Ic/include"
for f in c/enc/hash_base.h c/enc/compound_dictionary.h; do
  cp $f slow.h
  sed 's/^static const uint64_t \(k[A-Za-z]*HashMul64[A-Za-z]* =\)/static const volatile uint64_t \1/' slow.h > $f
  eq "$(grep -c 'static const volatile uint64_t k' $f)" "1" "the constant of $f"
done

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
for f in c/common/*.c c/dec/*.c c/enc/*.c c/tools/brotli.c; do
  o=$(echo "$f" | sed 's,^c/,,; s,/,-,; s,\.c$,.o,')
  run "$CC" -O2 -Wall $CPP -c -o "$o" "$f"
done
for l in common dec enc; do run ar rc libbrotli$l.a $l-*.o; done
run "$CC" -o brotli tools-brotli.o -L. -L"$L" -lbrotlienc -lbrotlidec -lbrotlicommon -lhpuxlibc -lm
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp brotli "$P/bin/brotli"
chmod 755 "$P/bin/brotli"
cp docs/brotli.1 "$P/share/man/man1/brotli.1"
chmod 644 "$P/share/man/man1/brotli.1"
mkdir -p "$P/lib" "$P/include/brotli"
cp libbrotlicommon.a libbrotlidec.a libbrotlienc.a "$P/lib/"
cp c/include/brotli/*.h "$P/include/brotli/"
chmod 644 "$P"/lib/*.a "$P"/include/brotli/*.h
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cd tests/testdata
for f in empty ukkonooa; do "$X" -dc $f.compressed | cmp - $f; done
"$X" -dc zerosukkanooa.compressed > /dev/null
echo "ok: files of the package"
cd "$SRC"
for q in 0 1 5 9 11; do
  f=c/enc/encode.c
  [ "$q" = 11 ] || f=$CC
  "$X" -q $q -c "$f" > "$T/a.br"
  "$X" -t "$T/a.br"
  "$X" -dc "$T/a.br" | cmp - "$f"
  echo "ok: brotli -q $q, $(wc -c < "$T/a.br" | tr -d ' ') of $(wc -c < "$f" | tr -d ' ') bytes"
done
"$X" -w 24 -q 5 -c "$CC" | "$X" -dc | cmp - "$CC"
echo "ok: in a pipe, with a window of 16 MB"
echo x > "$T/bad.br"
rc=0
"$X" -t "$T/bad.br" > /dev/null 2>&1 || rc=$?
eq "$rc" "1" "what is no brotli file is refused"
rm -f "${T:?}/a.br" "${T:?}/bad.br"
cat > "$DOC/README.hpux" << 'EOF'
Brotli 1.2.1, the compression of the web (Content-Encoding: br), for HP-UX 11.11, built with GCC 9.5.0
by recipes/brotli/build.sh of the hpux-depots repository.

  brotli -k file                file.br, and file stays
  brotli -dc file.br
  curl -s -H 'Accept-Encoding: br' URL | brotli -dc

The libraries are /opt/brotli/lib/libbrotli{enc,dec,common}.a.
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

cp "$R/brotli.psf" "$PSF"
for cs in brotli.configure brotli.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/brotli-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/brotli-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/brotli-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/brotli-build.status
trap - EXIT
