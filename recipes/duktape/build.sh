#!/usr/bin/sh
# Duktape 2.7.0, a small JavaScript (ES5) for programs and a shell,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1067 of docs/NEXT-100.md.
#
# Source: https://github.com/svaarala/duktape/releases/download/v2.7.0/duktape-2.7.0.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# Its make file asks for -ansi and -pedantic, with which the headers of this
# system hide half of what they have, so the few files are compiled by name.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/duktape-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.7.0
TARSUM=90f8d2fa8b5567c6899830ddef2c03f3c27960b11aca222fa17aa7ac613c2890
TARBALL=/sd/xfer/src/duktape-2.7.0.tar.xz
SRC=/build/src/duktape-2.7.0
STAGE=/build/pkg/duktape-${VER}
DEPOT=/build/depots/duktape-${VER}
PSF=/build/src/duktape.psf
PREFIX=/opt/duktape
P="$STAGE$PREFIX"
X="$P/bin/duktape"
DOC="$P/share/doc/duktape"
T=/build/tmp/duktape-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/duktape-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/duktape.psf $R/duktape.configure $R/duktape.unconfigure $TOOLS/hpuxlibc.sh; do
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
/opt/xz/bin/xz -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -Isrc -Iexamples/cmdline -Iextras/print-alert -Iextras/console -Iextras/logging -Iextras/module-duktape -DDUK_CMDLINE_PRINTALERT_SUPPORT -DDUK_CMDLINE_CONSOLE_SUPPORT -DDUK_CMDLINE_LOGGING_SUPPORT -DDUK_CMDLINE_MODULE_SUPPORT"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
for f in src/duktape.c examples/cmdline/duk_cmdline.c extras/print-alert/duk_print_alert.c extras/console/duk_console.c extras/logging/duk_logging.c extras/module-duktape/duk_module_duktape.c; do
  run "$CC" -std=gnu99 -O2 -Wall $CPP -c -o "$(basename "$f" .c).o" "$f"
done
run ar rc libduktape.a duktape.o
run "$CC" -o duk duk_*.o libduktape.a -L"$L" -lhpuxlibc -lm
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp duk "$P/bin/"
chmod 755 "$P/bin/duk"
mkdir -p "$P/lib" "$P/include"
cp libduktape.a "$P/lib/"
cp src/duktape.h src/duk_config.h "$P/include/"
chmod 644 "$P/lib/libduktape.a" "$P"/include/*.h
cp LICENSE.txt "$DOC/"
chmod 644 "$DOC/LICENSE.txt"
cp AUTHORS.rst "$DOC/"
chmod 644 "$DOC/AUTHORS.rst"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/duk
js() { printf '%s\n' "$1" > "$T/a.js"; "$X" "$T/a.js"; }
eq "$(js 'print([3,1,2].sort().join(), 0.1+0.2, 1e21, (255).toString(16), -7 % 3)')" "1,2,3 0.30000000000000004 1e+21 ff -1" "numbers"
eq "$(js 'print("a-b_c".replace(/[-_](.)/g, function (m, c) { return c.toUpperCase(); }))')" "aBC" "an expression with a function"
eq "$(js 'var o = JSON.parse("{\"a\":[1,{\"b\":null}]}"); o.c = "\u00e9"; print(JSON.stringify(o).length, o.a[1].b)')" "28 null" "JSON"
eq "$(js 'var b = new Uint8Array([1,2,3,4]).buffer; print(new DataView(b).getUint32(0, false), new DataView(b).getUint32(0, true))')" "16909060 67305985" "both byte orders"
eq "$(js 'print(new Date(0).toISOString(), Date.UTC(2026, 1, 28))')" "1970-01-01T00:00:00.000Z 1772236800000" "dates"
eq "$(js 'function f(n) { return n < 2 ? n : f(n-1) + f(n-2) } print(f(22)); try { (function g() { g() })() } catch (e) { print(e.name) }')" "$(printf '17711\nRangeError')" "recursion and its limit"
rm -f "${T:?}/a.js"
cat > "$DOC/README.hpux" << 'EOF'
Duktape 2.7.0, a small JavaScript (ES5) for programs and a shell, for HP-UX 11.11, built with GCC 9.5.0
by recipes/duktape/build.sh of the hpux-depots repository.

  duk file.js                   duk alone asks for lines

For a C program: /opt/duktape/include/duktape.h, /opt/duktape/lib/libduktape.a
and -lm.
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

cp "$R/duktape.psf" "$PSF"
for cs in duktape.configure duktape.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/duktape-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/duktape-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/duktape-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/duktape-build.status
trap - EXIT
