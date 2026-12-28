#!/usr/bin/sh
# NewLISP 10.7.5, a small Lisp for scripts,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1070 of docs/NEXT-100.md.
#
# Source: https://deb.debian.org/debian/pool/main/n/newlisp/newlisp_10.7.5.orig.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Built like its Linux flavour, with UTF-8 and readline. Its own short test
# files of the language run here, not those that open network ports.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/newlisp-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=10.7.5
TARSUM=dc2d0ff651c2b275bc4af3af8ba59851a6fb6e1eaddc20ae75fb60b1e90126ec
TARBALL=/sd/xfer/src/newlisp_10.7.5.orig.tar.gz
SRC=/build/src/newlisp-10.7.5
STAGE=/build/pkg/newlisp-${VER}
DEPOT=/build/depots/newlisp-${VER}
PSF=/build/src/newlisp.psf
PREFIX=/opt/newlisp
P="$STAGE$PREFIX"
X="$P/bin/newlisp"
DOC="$P/share/doc/newlisp"
T=/build/tmp/newlisp-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/newlisp-hpuxlibc
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
RL=/opt/readline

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/newlisp.psf $R/newlisp.configure $R/newlisp.unconfigure $TOOLS/hpuxlibc.sh $TOOLS/limit.pl $R/jq-hpux-time.c $R/newlisp-round.c "$RL/lib/libreadline.a" "$NC/lib/libncursesw.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$RL/include -D_REENTRANT"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
cp "$RL"/lib/lib*.a nc/

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
for f in newlisp.h; do cp $f $f.orig; sed -e 's/^#define OSTYPE "Linux"$/#define OSTYPE "HP-UX"/' -e 's,^#define NEWLISPDIR "/usr/local/share/newlisp"$,#define NEWLISPDIR "/opt/newlisp/share/newlisp",' $f.orig > $f; done
eq "$(grep -c -e 'OSTYPE "HP-UX"' -e '/opt/newlisp/share' newlisp.h)" "2" "newlisp.h"
# signal() here forgets the handler at each signal, and a handler of SIGCHLD that
# sets itself again before wait() is called without end. bsd_signal() keeps it.
sed '/^#include <signal.h>$/a\
#define signal bsd_signal' newlisp.h > new.c
eq "$(grep -c -x '#define signal bsd_signal' new.c)" "1" "signals stay handled"
cat new.c > newlisp.h
# random() has 31 bits, RAND_MAX is that of rand(): 32767.
sed 's/^#define MY_RAND_MAX RAND_MAX$/#define MY_RAND_MAX 2147483647/' newlisp.h > new.c
eq "$(grep -c -x '#define MY_RAND_MAX 2147483647' new.c)" "2" "the largest random number"
cat new.c > newlisp.h
O=
# struct tm has no tm_gmtoff here: the difference of the two times is it.
sed 's,^gmtoff = ltm->tm_gmtoff/60;$,{ struct tm c = *ltm; gmtoff = (timegm(\&c) - (time_t) tv.tv_sec) / 60; },' nl-filesys.c > new.c
eq "$(grep -c 'gmtoff = (timegm' new.c)" "1" "tm_gmtoff in nl-filesys.c"
cat new.c > nl-filesys.c
# strptime() of the libc does not read "20091014" with "%Y%m%d".
sed '/^#include "protos.h"$/a\
#include "hpux-time.c"' nl-filesys.c > new.c
eq "$(grep -c '^#include "hpux-time.c"' new.c)" "1" "strptime in nl-filesys.c"
cat new.c > nl-filesys.c
cp $R/jq-hpux-time.c hpux-time.c
# Its printf makes 0.0 of 0.05 with one digit: see round.c.
cp $R/newlisp-round.c hpux-round.c
sed -e '/^#include "protos.h"$/a\
#include "hpux-round.c"' -e 's/^    fNum = atof(result);$/    fNum = round_dec(fNum, (digits < -16) ? 16 : -digits);/' nl-math.c > new.c
eq "$(grep -c -e '^#include "hpux-round.c"' -e '^    fNum = round_dec(fNum, ' new.c)" "2" "round in nl-math.c"
cat new.c > nl-math.c
# <dlfcn.h> has a type UINT64, which newlisp.h makes a macro: it comes first.
{ echo '#include <dlfcn.h>'; cat nl-import.c; } > new.c
cat new.c > nl-import.c
for f in newlisp nl-symbol nl-math nl-list nl-liststr nl-string nl-filesys nl-sock nl-import nl-xml-json nl-web nl-matrix nl-debug nl-utf8 pcre; do
  run "$CC" -O2 -Wall -Wno-long-long $CPP -DREADLINE -DSUPPORT_UTF8 -DLINUX -c $f.c
  O="$O $f.o"
done
run "$CC" -o newlisp $O -L"$L" -L"$SRC/nc" -lreadline -lncursesw -lhpuxlibc -lm -ldld
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp newlisp "$P/bin/newlisp"
chmod 755 "$P/bin/newlisp"
cp doc/newlisp.1 "$P/share/man/man1/newlisp.1"
chmod 644 "$P/share/man/man1/newlisp.1"
mkdir -p "$P/share/newlisp/modules"
cp modules/*.lsp "$P/share/newlisp/modules/"
chmod 644 "$P"/share/newlisp/modules/*
cp doc/COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
# The tests know the systems by name.
sed 's/("Linux" "BSD"/("HP-UX" "Linux" "BSD"/' qa-dot > new.t
[ "$(grep -c '("HP-UX" "Linux" "BSD"' new.t)" -ge 4 ]
cat new.t > qa-dot
for t in qa-dot qa-specific-tests/qa-float qa-specific-tests/qa-bigint qa-specific-tests/qa-longnum qa-specific-tests/qa-foop qa-specific-tests/qa-json qa-specific-tests/qa-exception qa-specific-tests/qa-utf8 qa-specific-tests/qa-xml qa-specific-tests/qa-inplace qa-specific-tests/qa-pipefork; do
  "$PERL" $TOOLS/limit.pl 250 "$X" $t > one.out 2>&1 < /dev/null || true
  grep '>>>>>' one.out | tail -n 3
  # Three files write the word in ways of their own, two say only what they measured.
  case $t in *utf8) ok='>>>>> Tested UTF-8' ;; *pipefork) ok=' ms per write->read' ;; *) ok='SUC+ESSFUL' ;; esac
  grep -E -e "$ok" one.out > /dev/null || { tail -n 15 one.out; echo "SMOKE FAIL: $t"; exit 1; }
  if grep -E 'PROBLEM|ERROR in |WITH ERRORS' one.out; then echo "SMOKE FAIL: $t"; exit 1; fi
done
eq "$("$X" -e '(join (map string (sequence 1 5)) "-")')" '"1-2-3-4-5"' "one line"
eq "$("$X" -e '(let (l (random 0 1 1000)) (and (> (apply max l) 0.9) (<= (apply max l) 1) (< (apply min l) 0.1)))')" "true" "random numbers from 0 to 1"
eq "$("$X" -e '(+ 100000000000000000000L 1)')" "100000000000000000001L" "big integers"
cat > "$DOC/README.hpux" << 'EOF'
newLISP 10.7.5, a small Lisp for scripts, for HP-UX 11.11, built with GCC 9.5.0
by recipes/newlisp/build.sh of the hpux-depots repository.

  newlisp                       asks for lines
  newlisp script.lsp
  newlisp -e '(+ 1 2)'

Modules are in /opt/newlisp/share/newlisp/modules.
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
# libreadline.a brings the libc fnmatch along, for a search in its history with
# a pattern. No file of the program itself may use it.
if /usr/bin/nm -p -A $(find "$SRC" -name '*.o') 2> /dev/null | grep ' U  *fnmatch$'; then exit 1; fi
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/newlisp.psf" "$PSF"
for cs in newlisp.configure newlisp.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/newlisp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/newlisp-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/newlisp-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/newlisp-build.status
trap - EXIT
