#!/usr/bin/sh
# Ispell 3.4.06, the old interactive spelling checker, with an English dictionary,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1037 of docs/NEXT-100.md.
#
# Source: https://www.cs.hmc.edu/~geoff/tars/ispell-3.4.06.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The dictionary is built here from the word lists of the package: american.0,
# american.1, english.0 and english.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ispell-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.4.06
TARSUM=17c91633d4c8075acc503163a16463fc54ab1c7453280ad39cd3db75c783eba6
TARBALL=/sd/xfer/src/ispell-3.4.06.tar.gz
SRC=/build/src/ispell-3.4.06
STAGE=/build/pkg/ispell-${VER}
DEPOT=/build/depots/ispell-${VER}
PSF=/build/src/ispell.psf
PREFIX=/opt/ispell
P="$STAGE$PREFIX"
X="$P/bin/ispell"
DOC="$P/share/doc/ispell"
T=/build/tmp/ispell-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/ispell-hpuxlibc
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
BISON=/opt/bison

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ispell.psf $R/ispell.configure $R/ispell.unconfigure $TOOLS/hpuxlibc.sh "$TM" "$BISON/bin/bison" $R/ispell-tty.sh; do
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
# ispell -vv names the flags of its build; the directories of this one say nothing.
sed 's/, CFLAGS);/, "-O2");/;s/, LIBES);/, "");/' ispell.c > new.c
eq "$(grep -cE ', (CFLAGS|LIBES)\);' new.c || true)" "0" "the flags in ispell.c"
cat new.c > ispell.c
cat > local.h << EOF
#ifndef LOCAL_H_INCLUDED
#define LOCAL_H_INCLUDED
#define MINIMENU
#define USG
#define HAS_RENAME
#define GENERATE_LIBRARY_PROTOS
#define CC "$CC"
#define CFLAGS "-O2 $CPP"
#define LIBES "-L$L -lhpuxlibc"
#define TERMLIB "-lcurses"
#define YACC "$BISON/bin/bison -y"
#define EGREPCMD "grep -Ei"
#define BINDIR "$PREFIX/bin"
#define LIBDIR "$PREFIX/lib"
#define MAN1DIR "$PREFIX/share/man/man1"
#define MAN45DIR "$PREFIX/share/man/man5"
#define MAN45EXT ".5"
#define LANGUAGES "{american,MASTERDICTS=american.med,HASHFILES=americanmed.hash,EXTRADICT=}"
#define MASTERHASH "americanmed.hash"
#endif
EOF

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
run "$MAKE" -j1
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" install-basic install-languages DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
rm -f "${P:?}/lib/english.hash"
ln -s americanmed.hash "$P/lib/english.hash"
cp Contributors "$DOC/"
chmod 644 "$DOC/Contributors"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
ISPELL_DICTDIR=$P/lib
export ISPELL_DICTDIR
eq "$(echo 'the swimer is fast' | "$X" -d english -l)" "swimer" "a word it does not know (-l)"
eq "$(echo 'swimer' | "$X" -d english -a | sed -n 2p)" "& swimer 1 0: swimmer" "what it may have been (-a)"
sh $R/ispell-tty.sh "$X" "$P/lib" "$TM" "$T"
cat > "$DOC/README.hpux" << 'EOF'
ispell 3.4.06, the old interactive spelling checker, with an English dictionary, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ispell/build.sh of the hpux-depots repository.

  ispell file.txt               goes through the file on the screen
  ispell -l < file.txt          only lists the words it does not know

Your own words go into ~/.ispell_english.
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

cp "$R/ispell.psf" "$PSF"
for cs in ispell.configure ispell.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ispell-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ispell-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ispell-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ispell-build.status
trap - EXIT
