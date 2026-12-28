#!/usr/bin/sh
# MuJS 1.3.11, a small JavaScript (ES5) with a shell and a formatter,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1068 of docs/NEXT-100.md.
#
# Source: https://mujs.com/downloads/mujs-1.3.11.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Without readline.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/mujs-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.3.11
TARSUM=456a395769daf110a30f9bf6f793044261e261481d5dca33b63cdc8714774ca4
TARBALL=/sd/xfer/src/mujs-1.3.11.tar.gz
SRC=/build/src/mujs-1.3.11
STAGE=/build/pkg/mujs-${VER}
DEPOT=/build/depots/mujs-${VER}
PSF=/build/src/mujs.psf
PREFIX=/opt/mujs
P="$STAGE$PREFIX"
X="$P/bin/mujs"
DOC="$P/share/doc/mujs"
T=/build/tmp/mujs-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/mujs-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/mujs.psf $R/mujs.configure $R/mujs.unconfigure $TOOLS/hpuxlibc.sh; do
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

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
run "$CC" -std=gnu99 -O2 -Wall $CPP -c -o one.o one.c
run ar rc libmujs.a one.o
for f in main pp; do run "$CC" -std=gnu99 -O2 -Wall $CPP -c -o $f.o $f.c; done
run "$CC" -o mujs main.o libmujs.a -L"$L" -lhpuxlibc -lm
run "$CC" -o mujs-pp pp.o libmujs.a -L"$L" -lhpuxlibc -lm
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp mujs "$P/bin/mujs"
chmod 755 "$P/bin/mujs"
cp mujs-pp "$P/bin/mujs-pp"
chmod 755 "$P/bin/mujs-pp"
mkdir -p "$P/lib" "$P/include"
cp libmujs.a "$P/lib/"
cp mujs.h "$P/include/"
chmod 644 "$P/lib/libmujs.a" "$P/include/mujs.h"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp docs/reference.html "$DOC/"
chmod 644 "$DOC/reference.html"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxlibc.a" "$a" || exit 1
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
js() { printf '%s\n' "$1" > "$T/a.js"; "$X" "$T/a.js"; }
# mujs takes the digits of the upper edge of the interval that rounds to the
# number: 0.1+0.2 ends in 7 on every machine, and is read back as the same.
# Its reader multiplies by rounded powers of ten: of these 2,000 numbers 705 come
# back one bit off, the very ones that a model of its code misses on another machine.
eq "$(js 'print([3,1,2].sort().join(), 0.1+0.2, 1e21, (255).toString(16), -7 % 3)')" "1,2,3 0.30000000000000007 1e+21 ff -1" "numbers"
eq "$(js 'var n=0, i, x=1; for (i=0;i<2000;++i) { x=(x*1103515245+12345)%2147483648; var v=x/977*Math.pow(10,i%40-20); if (Number(String(v))!==v) ++n; } print(0.1+0.2===0.30000000000000004, n)')" "true 705" "2,000 numbers written and read back"
eq "$(js 'print("a-b_c".replace(/[-_](.)/g, function (m, c) { return c.toUpperCase(); }))')" "aBC" "an expression with a function"
eq "$(js 'print(JSON.stringify(JSON.parse("{\"a\":[1,{\"b\":null}]}")))')" '{"a":[1,{"b":null}]}' "JSON"
eq "$(js 'print(new Date(0).toISOString(), Date.UTC(2026, 1, 28))')" "1970-01-01T00:00:00.000Z 1772236800000" "dates"
# Its reader divides by 10^324, which no double holds: 5e-324 is 0 to it.
eq "$(js 'function f(n) { return n < 2 ? n : f(n-1) + f(n-2) } print(f(20)); print(5e-324, 1e-300, 1.7976931348623157e308 === Number.MAX_VALUE)')" "$(printf '6765\n0 1e-300 true')" "recursion, the smallest and the largest number"
printf 'function f(a){if(a)return 1+a;else return 2}' > "$T/a.js"
"$P/bin/mujs-pp" "$T/a.js" > "$T/b.js"
[ "$(wc -l < "$T/b.js")" -gt 3 ]
"$P/bin/mujs-pp" -m "$T/b.js" > "$T/c.js"
"$P/bin/mujs-pp" "$T/c.js" | cmp - "$T/b.js"
echo "ok: mujs-pp formats and shortens"
rm -f "${T:?}/a.js" "${T:?}/b.js" "${T:?}/c.js"
cat > "$DOC/README.hpux" << 'EOF'
MuJS 1.3.11, a small JavaScript (ES5) with a shell and a formatter, for HP-UX 11.11, built with GCC 9.5.0
by recipes/mujs/build.sh of the hpux-depots repository.

  mujs file.js                  mujs alone asks for lines
  mujs-pp file.js               formats it; -m makes it short

For a C program: /opt/mujs/include/mujs.h, /opt/mujs/lib/libmujs.a and -lm.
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

cp "$R/mujs.psf" "$PSF"
for cs in mujs.configure mujs.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/mujs-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/mujs-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/mujs-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/mujs-build.status
trap - EXIT
