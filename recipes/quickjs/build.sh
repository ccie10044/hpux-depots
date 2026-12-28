#!/usr/bin/sh
# QuickJS 2026-06-04, a small and complete JavaScript (ES2023) and its compiler,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1066 of docs/NEXT-100.md.
#
# Source: https://bellard.org/quickjs/quickjs-2026-06-04.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# Threads (os.Worker) and Atomics work, with GCC's libatomic linked in, because
# PA-RISC has no compare-and-swap. The constants of two 64-bit multiplications
# are volatile: GCC 9.5 thinks for a minute about each otherwise.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/quickjs-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2026-06-04
TARSUM=b376e839b322978313d929fd20663b11ba58b75df5a46c126dd19ea2fa70ad2a
TARBALL=/sd/xfer/src/quickjs-2026-06-04.tar.xz
SRC=/build/src/quickjs-2026-06-04
STAGE=/build/pkg/quickjs-${VER}
DEPOT=/build/depots/quickjs-${VER}
PSF=/build/src/quickjs.psf
PREFIX=/opt/quickjs
P="$STAGE$PREFIX"
X="$P/bin/quickjs"
DOC="$P/share/doc/quickjs"
T=/build/tmp/quickjs-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/quickjs-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/quickjs.psf $R/quickjs.configure $R/quickjs.unconfigure $TOOLS/hpuxlibc.sh /opt/gcc95/lib/libatomic.a; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_GNU_SOURCE -D_REENTRANT -D_FILE_OFFSET_BITS=64"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
cp quickjs.c quickjs.c.orig
# struct tm has no tm_gmtoff here: the difference of the two times is it.
sed -e '/^#include <fenv.h>$/d' -e 's,^        res = -tm.tm_gmtoff / 60;$,        res = (int) ((ti - timegm(\&tm)) / 60);,' -e 's/return malloc_usable_size((void \*)ptr);/return 0;/' \
  -e 's/^    return x \* 0x2545F4914F6CDD1D;$/    { static const volatile uint64_t m = 0x2545F4914F6CDD1DULL; return x * m; }/' \
  -e 's/^#define HASH_MUL64 UINT64_C(0x61C8864680B583EB)$/static const volatile uint64_t HASH_MUL64 = UINT64_C(0x61C8864680B583EB);/' quickjs.c.orig > quickjs.c
eq "$(grep -c 'static const volatile uint64_t' quickjs.c) $(grep -c 'return malloc_usable_size' quickjs.c || true)" "2 0" "the changes to quickjs.c"
# What qjsc links a program with: there is no libdl here, and 64-bit atomics are in libatomic.
sed 's,"-ldl",CONFIG_ATOMIC,' qjsc.c > new.c
eq "$(grep -c 'CONFIG_ATOMIC;' new.c)" "1" "no -ldl in qjsc.c"
cat new.c > qjsc.c
# File times are whole seconds here.
sed -e 's/timespec_to_ms(&st.st_atim))/(int64_t)st.st_atime * 1000)/' -e 's/timespec_to_ms(&st.st_mtim))/(int64_t)st.st_mtime * 1000)/' -e 's/timespec_to_ms(&st.st_ctim))/(int64_t)st.st_ctime * 1000)/' quickjs-libc.c > new.c
eq "$(grep -c 'int64_t)st.st_.time . 1000' new.c) $(grep -c 'st_[amc]tim)' new.c || true)" "6 0" "file times"
cat new.c > quickjs-libc.c
printf '#include <signal.h>\ntypedef void (*sighandler_t)(int);\nextern char **environ;\n' > hpux-decl.h
F='-O2 -Wall -Wno-array-bounds -Wno-format-truncation -funsigned-char -fwrapv'
D='-DCONFIG_VERSION="2026-06-04"'
for f in quickjs dtoa libregexp libunicode cutils; do run "$CC" $F $CPP "-DCONFIG_VERSION=\"2026-06-04\"" -c $f.c; done
run "$CC" $F $CPP -include ./hpux-decl.h "-DCONFIG_VERSION=\"2026-06-04\"" -c quickjs-libc.c
run ar rc libquickjs.a quickjs.o dtoa.o libregexp.o libunicode.o cutils.o quickjs-libc.o
run "$CC" $F $CPP "-DCONFIG_VERSION=\"2026-06-04\"" "-DCONFIG_CC=\"$CC\"" "-DCONFIG_PREFIX=\"$PREFIX\"" "-DCONFIG_ATOMIC=\"/opt/gcc95/lib/libatomic.a\"" -c qjsc.c
run "$CC" -o qjsc qjsc.o -L. -L"$L" -lquickjs -lhpuxlibc /opt/gcc95/lib/libatomic.a -lm -lpthread
run ./qjsc -s -c -o repl.c -m repl.js
run "$CC" $F $CPP -c repl.c
run "$CC" $F $CPP -include ./hpux-decl.h "-DCONFIG_VERSION=\"2026-06-04\"" -c qjs.c
run "$CC" -o qjs qjs.o repl.o -L. -L"$L" -lquickjs -lhpuxlibc /opt/gcc95/lib/libatomic.a -lm -lpthread
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp qjs "$P/bin/qjs"
chmod 755 "$P/bin/qjs"
cp qjsc "$P/bin/qjsc"
chmod 755 "$P/bin/qjsc"
mkdir -p "$P/lib/quickjs" "$P/include/quickjs"
cp libquickjs.a "$P/lib/quickjs/"
cp quickjs.h quickjs-libc.h "$P/include/quickjs/"
chmod 644 "$P"/lib/quickjs/* "$P"/include/quickjs/*
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp Changelog "$DOC/"
chmod 644 "$DOC/Changelog"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxlibc.a" "$a" || exit 1
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/qjs
# test_std.js stops a cat that waits for input: the input is a pipe that stays open.
# test_rw_handler.js opens 200 files at once, and 60 is the usual limit.
ulimit -n 256
for t in "test_closure.js" "test_language.js" "--std test_builtin.js" "test_loop.js" "test_bigint.js" "test_cyclic_import.js" "test_worker.js" "test_rw_handler.js" "test_std.js"; do
  o= f=$t
  case $t in "--std "*) o=--std f=${t#--std } ;; esac
  rc=0
  "$PERL" -e '$^F = 9; alarm 280; pipe R, W; open STDIN, "<&R"; exec @ARGV' "$X" $o tests/$f > one.out 2>&1 || rc=$?
  [ "$rc" = 0 ] || { tail -n 12 one.out; echo "SMOKE FAIL: tests/$f ($rc)"; exit 1; }
  echo "ok: tests/$f"
done
eq "$("$X" -e 'console.log(2n ** 100n, [1,2,3].map(x => x * 2).join())')" "1267650600228229401496703205376n 2,4,6" "one line"
eq "$("$X" -e 'console.log(JSON.stringify({a: 0.1 + 0.2, b: "\u00e4".length}))')" '{"a":0.30000000000000004,"b":1}' "JSON"
# qjsc, with the command it runs itself, but for the directory of the package.
echo 'console.log(6 * 7, 2n ** 70n)' > "$T/a.js"
"$P/bin/qjsc" -e -o "$T/a.c" "$T/a.js"
cmd=$("$P/bin/qjsc" -v -o "$T/a" "$T/a.js" 2> /dev/null | grep '^/opt/gcc95/bin/gcc ' | sed -e "s, $PREFIX/, $P/,g" -e "s, /[^ ]*/out[0-9]*[.]c , $T/a.c ,")
$cmd
eq "$("$T/a")" "42 1180591620717411303424n" "a program made by qjsc"
rm -f "$T/a" "$T/a.c" "$T/a.js"
cat > "$DOC/README.hpux" << 'EOF'
QuickJS 2026-06-04, a small and complete JavaScript (ES2023) and its compiler, for HP-UX 11.11, built with GCC 9.5.0
by recipes/quickjs/build.sh of the hpux-depots repository.

  qjs file.js                   runs a script; --std gives it std and os
  qjs                           asks for lines
  qjsc -o prog file.js          a program of it (needs the gcc95 depot)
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

cp "$R/quickjs.psf" "$PSF"
for cs in quickjs.configure quickjs.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/quickjs-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/quickjs-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/quickjs-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/quickjs-build.status
trap - EXIT
