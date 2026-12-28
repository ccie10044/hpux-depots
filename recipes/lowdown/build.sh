#!/usr/bin/sh
# Lowdown 3.2.1, Markdown to manual pages, HTML, LaTeX, OpenDocument or the terminal,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1031 of docs/NEXT-100.md.
#
# Source: https://kristaps.bsd.lv/lowdown/snapshots/lowdown-3.2.1.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The Makefile is one for BSD make: bmake. "make regress" runs, with GNU diff, in
# the locale univ.utf8. HP-UX's C.utf8 refuses characters of more than one byte
# and its other UTF-8 locales end at U+FFFF: width.pl counts columns so that a
# horizontal rule is drawn in the first, and an emoji is two columns wide in the
# others.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lowdown-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.2.1
TARSUM=664afc7c00aadbaf16cdcf7dc464e64b529f432eba9dffc950acb0d55d1be90d
TARBALL=/sd/xfer/src/lowdown-3.2.1.tar.gz
SRC=/build/src/lowdown-3.2.1
STAGE=/build/pkg/lowdown-${VER}
DEPOT=/build/depots/lowdown-${VER}
PSF=/build/src/lowdown.psf
PREFIX=/opt/lowdown
P="$STAGE$PREFIX"
X="$P/bin/lowdown"
DOC="$P/share/doc/lowdown"
T=/build/tmp/lowdown-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/lowdown-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/lowdown.psf $R/lowdown.configure $R/lowdown.unconfigure $TOOLS/hpuxlibc.sh /opt/diffutils/bin/diff /opt/coreutils/bin/gmktemp /opt/bash/bin/bash /opt/bmake/bin/bmake $R/lowdown-width.pl; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -DAT_FDCWD=-100 -Dllabs=__builtin_llabs"
# The Makefile is one for BSD make. HP's sh stops at a sum in configure.
MAKE=/opt/bmake/bin/bmake
# HP's mktemp knows no template: GNU's is first in PATH. The scratch files go
# into a directory of this tree, which nobody deletes.
mkdir "$SRC/scratch" "$SRC/gnubin"
ln -s /opt/coreutils/bin/gmktemp "$SRC/gnubin/mktemp"
sed -e 's,^TMPROOT=.*,TMPROOT=$PWD/scratch,' -e '/^trap "rm -rf/d' configure > new.sh
eq "$(grep -c 'TMPROOT=$PWD/scratch' new.sh) $(grep -c 'rm -r' new.sh || true)" "1 0" "the scratch directory of configure"
cat new.sh > configure
echo "== configure: $(date)"
PATH=$SRC/gnubin:$PATH /opt/bash/bin/bash ./configure PREFIX="$PREFIX" MANDIR="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall $CPP" LDFLAGS="-L$L" LDADD=-lhpuxlibc > configure.out 2>&1 || { tail -n 20 configure.out; echo "FAIL: configure"; exit 1; }
"$PERL" $R/lowdown-width.pl src/format/term/term.c src/format/gemini/gemini.c
# The two programs do not use these replacements, which want fstatat(), paths.h
# and more. getprogname(), err() and strndup() are in tools/hpuxlibc.c.
for m in FTS READPASSPHRASE ARC4RANDOM MKFIFOAT MKNODAT GETPROGNAME CRYPT_NEWHASH SCAN_SCALED ERR STRNDUP; do
  eq "$(grep -c "^#define HAVE_$m 0$" config.h)" "1" "no $m in HP-UX"
  sed "s/^#define HAVE_$m 0$/#define HAVE_$m 1/" config.h > new.h
  cat new.h > config.h
done

echo "== make: $(date)"
"$MAKE" -j1 bins > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp lowdown "$P/bin/lowdown"
chmod 755 "$P/bin/lowdown"
cp lowdown-diff "$P/bin/lowdown-diff"
chmod 755 "$P/bin/lowdown-diff"
cp man/lowdown.1 "$P/share/man/man1/lowdown.1"
chmod 644 "$P/share/man/man1/lowdown.1"
cp man/lowdown-diff.1 "$P/share/man/man1/lowdown-diff.1"
chmod 644 "$P/share/man/man1/lowdown-diff.1"
cp LICENSE.md "$DOC/"
chmod 644 "$DOC/LICENSE.md"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
PATH=/opt/diffutils/bin:$PATH "$MAKE" regress REGRESS_ENV="LC_ALL=univ.utf8" > suite.out 2>&1 || { grep -E '^(\+\+\+|---|make)' suite.out | head -n 20; echo "SMOKE FAIL: make regress"; exit 1; }
echo "ok: make regress, $(grep -c '^regress/' suite.out) files"
printf 'a\n\n---\n\nb\n' > "$T/a.md"
eq "$(LC_ALL=C.utf8 "$X" -t term "$T/a.md" | wc -c | tr -d ' ') $(LC_ALL=C "$X" -t term "$T/a.md" | wc -c | tr -d ' ')" "102 102" "a horizontal rule in C.utf8, HP's C.UTF-8 in name only"
printf '# T\n\nA *b* `c`.\n' > "$T/a.md"
eq "$("$X" "$T/a.md" | tail -n 1)" "<p>A <em>b</em> <code>c</code>.</p>" "HTML"
"$X" -s -t man -M title=T -M section=1 "$T/a.md" > "$T/a.1"
nroff -man "$T/a.1" | col -b | grep 'A b c.' > /dev/null
echo "ok: HP's nroff formats a manual page it wrote"
rm -f "${T:?}/a.md" "${T:?}/a.1"
cat > "$DOC/README.hpux" << 'EOF'
lowdown 3.2.1, Markdown to manual pages, HTML, LaTeX, OpenDocument or the terminal, for HP-UX 11.11, built with GCC 9.5.0
by recipes/lowdown/build.sh of the hpux-depots repository.

  lowdown file.md > file.html
  lowdown -t term file.md | more
  lowdown -s -t man file.md > file.1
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

cp "$R/lowdown.psf" "$PSF"
for cs in lowdown.configure lowdown.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lowdown-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lowdown-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lowdown-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lowdown-build.status
trap - EXIT
