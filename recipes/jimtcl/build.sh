#!/usr/bin/sh
# Jim 0.84, a small Tcl,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1069 of docs/NEXT-100.md.
#
# Source: https://github.com/msteveb/jimtcl/archive/refs/tags/0.84.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The tests of the package run one file at a time, without filedir and glob2,
# which delete directories, and those that need a network or a certificate.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/jimtcl-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.84
TARSUM=435095b436b38b96dd85e8cda13878144813bf52066057f76368db178dd8fea2
TARBALL=/sd/xfer/src/jimtcl-0.84.tar.gz
SRC=/build/src/jimtcl-0.84
STAGE=/build/pkg/jimtcl-${VER}
DEPOT=/build/depots/jimtcl-${VER}
PSF=/build/src/jimtcl.psf
PREFIX=/opt/jimtcl
P="$STAGE$PREFIX"
X="$P/bin/jimtcl"
DOC="$P/share/doc/jimtcl"
T=/build/tmp/jimtcl-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/jimtcl-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/jimtcl.psf $R/jimtcl.configure $R/jimtcl.unconfigure $TOOLS/hpuxlibc.sh /opt/coreutils/bin/gecho; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
# The modem lines are in sys/modem.h here, and c_cflag has no hardware flow
# control: "handshake rtscts" is refused instead of doing nothing.
{ echo '#include <sys/modem.h>'; echo '#define CRTSCTS 0'
  sed 's/"rtscts")) {/"rtscts") \&\& CRTSCTS) {/' jim-tty.c; } > new.c
eq "$(grep -c '&& CRTSCTS) {' new.c)" "1" "rtscts in jim-tty.c"
cat new.c > jim-tty.c
# usleep() runs on the timer of alarm() here: "alarm 0.1; sleep 0.5" was never
# interrupted. It also refuses a second or more: "after 2000" did not wait.
cat > nap.h << 'EOF'
#include <sys/time.h>
static int nap(long long us)
{
    struct timeval t;
    t.tv_sec = us / 1000000;
    t.tv_usec = us % 1000000;
    return select(0, 0, 0, 0, &t);
}
EOF
for f in jim-signal.c jim-eventloop.c; do
  { cat nap.h; sed 's/^        usleep(/        nap(/' $f; } > new.c
  eq "$(grep -c '^        nap(' new.c)" "$(grep -c '^        usleep(' $f)" "nap() in $f"
  cat new.c > $f
done
# The library has openpty(), which also puts the two modules of a terminal on
# the far end, so the one here goes.
echo 'extern int openpty_is_in_the_library;' > openpty.c
# Its Makefile has no CPPFLAGS, so they are part of the command.
PLAIN=$CC
CC="$CC $CPP"
CPP=""
echo "== configure: $(date)"
CC_FOR_BUILD="$PLAIN" CCACHE=none /usr/bin/sh ./configure --prefix="$PREFIX" --disable-docs CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 jimsh > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cp jimsh "$P/bin/jimsh"
chmod 755 "$P/bin/jimsh"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp Tcl_shipped.html "$DOC/"
chmod 644 "$DOC/Tcl_shipped.html"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/jimsh
# The tests want the echo, sleep and cat of GNU: a tenth of a second, a
# backslash as it is, 1 for an error.
mkdir gnu
for p in echo sleep cat; do ln -s /opt/coreutils/bin/g$p gnu/$p; done
n=0 bad=0
cd tests
for t in *.test; do
  case $t in filedir.test|glob2.test|ssl.test|socket.test|perf.test|tty.test|interactive.test|certificate*) continue ;; esac
  n=$((n + 1))
  # A wait may end up to 10 ms early here, one turn of the loop more: 15.1 counts
  # the turns.
  if [ $t = event.test ]; then
    PATH=$SRC/gnu:$PATH "$X" $t > ../suite.out 2>&1 < /dev/null || true
    [ "$(grep -c ' ERR ' ../suite.out)" = "$(grep -c '^event-15.1 ERR ' ../suite.out)" ] && grep 'Passed  *2[01] ' ../suite.out > /dev/null && continue
  fi
  PATH=$SRC/gnu:$PATH "$X" $t > ../suite.out 2>&1 < /dev/null && ! grep -E 'Failed +[1-9]|FAILED|ERR ' ../suite.out > /dev/null || { bad=$((bad + 1)); echo "differs: $t"; grep -E 'ERR|Expected|Got|Failed' ../suite.out | head -n 4; }
done
cd ..
eq "$bad" "0" "$n test files of the package"
printf 'puts [expr {2**40 + 1}]\nputs [lsort -integer {10 9 2}]\nputs [clock format 0 -gmt 1 -format %%Y]\n' > "$T/a.tcl"
eq "$("$X" "$T/a.tcl" | tr '\n' '|')" "1099511627777|2 9 10|1970|" "a script"
printf 'signal handle ALRM\nputs [catch -signal {alarm 0.2; sleep 0.6}]\nset t [clock millis]\nafter 1200\nputs [expr {[clock millis] - $t > 1100}]\n' > "$T/a.tcl"
eq "$("$X" "$T/a.tcl" | tr '\n' '|')" "5|1|" "an alarm in a sleep, and a wait of 1.2 seconds"
rm -f "${T:?}/a.tcl"
cat > "$DOC/README.hpux" << 'EOF'
Jim 0.84, a small Tcl, for HP-UX 11.11, built with GCC 9.5.0
by recipes/jimtcl/build.sh of the hpux-depots repository.

  jimsh file.tcl                jimsh alone asks for lines

It is one file of a few hundred KB with sockets, regular expressions and
UTF-8, for scripts that do not need all of Tcl.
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

cp "$R/jimtcl.psf" "$PSF"
for cs in jimtcl.configure jimtcl.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/jimtcl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/jimtcl-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/jimtcl-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/jimtcl-build.status
trap - EXIT
