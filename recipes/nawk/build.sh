#!/usr/bin/sh
# The awk of Brian Kernighan, 2026-11-06, the one of the book,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1026 of docs/NEXT-100.md.
#
# Source: https://github.com/onetrueawk/awk/archive/refs/tags/20261106.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The tests are those of testdir and bugs-fixed that compare with a right answer.
# T.arnold, T.beebe and T.overflow delete recursively and do not run; the ones
# that compare with an older awk are left out.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nawk-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=20261106
TARSUM=1b354fe6fa0089a959ef912085e7a064236d15a7d3c9e6ce86456c3b87d3f464
TARBALL=/sd/xfer/src/nawk-20261106.tar.gz
SRC=/build/src/awk-20261106
STAGE=/build/pkg/nawk-${VER}
DEPOT=/build/depots/nawk-${VER}
PSF=/build/src/nawk.psf
PREFIX=/opt/nawk
P="$STAGE$PREFIX"
X="$P/bin/nawk"
DOC="$P/share/doc/nawk"
T=/build/tmp/nawk-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/nawk-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/nawk.psf $R/nawk.configure $R/nawk.unconfigure $TOOLS/hpuxlibc.sh /opt/bison/bin/bison $R/nawk-hpux-unget.h; do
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
# maketab is linked without $(ALLOC).
sed 's/maketab.c -o maketab$/maketab.c -o maketab $(ALLOC)/' makefile > makefile.new
eq "$(grep -c 'maketab $(ALLOC)$' makefile.new)" "1" "the rule for maketab"
mv makefile.new makefile
cp $R/nawk-hpux-unget.h hpux-unget.h
echo '#include "hpux-unget.h"' >> awk.h
{ echo '#define HPUX_UNGET_STORE'; cat lib.c; } > lib.new
cat lib.new > lib.c

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" HOSTCC="$CC" CFLAGS="-O2 -Wall $CPP" ALLOC="-L$L -lhpuxlibc" YACC="/opt/bison/bin/bison -d" a.out > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp a.out "$X"
chmod 755 "$X"
sed "s/^\.TH AWK 1/.TH NAWK 1/" awk.1 > "$P/share/man/man1/nawk.1"
chmod 644 "$P/share/man/man1/nawk.1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp FIXES "$DOC/"
chmod 644 "$DOC/FIXES"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
LC_ALL=en_US.utf8
export LC_ALL
cd bugs-fixed
n=0 bad=0
for i in *.awk; do
  b=${i%.awk}
  # HP-UX has no %a in printf.
  [ $b != a-format ] || continue
  in=
  [ ! -f $b.in ] || in=$b.in
  n=$((n + 1))
  "$PERL" $TOOLS/limit.pl 60 ../a.out -f $i $in > $b.OUT 2>&1 < /dev/null || true
  cmp -s $b.ok $b.OUT || { [ -f $b.ok2 ] && cmp -s $b.ok2 $b.OUT; } || { echo "differs: bugs-fixed/$i"; /opt/diffutils/bin/diff $b.ok $b.OUT | head -n 6; bad=$((bad + 1)); }
done
eq "$bad of $n" "0 of $n" "bugs-fixed"
cd ../testdir
# The reader of the pipe has to be gone before awk writes.
sed "s/^(trap '' PIPE; /(sleep 1; trap '' PIPE; /" T.misc > T.new
eq "$(grep -c "^(sleep 1; trap '' PIPE; " T.new)" "1" "the pipe in T.misc"
cat T.new > T.misc
"$CC" -o echo echo.c 2> /dev/null
n=0 bad=0
for t in T.argv T.builtin T.close T.clv T.csv T.delete T.expr T.exprconv T.func T.getline T.int-expr T.main T.misc T.nextfile T.re T.recache T.redir T.split T.sub T.system T.utf T.utfre; do
  n=$((n + 1))
  awk=../a.out PATH=".:$PATH" "$PERL" $TOOLS/limit.pl 240 /usr/bin/sh ./$t > $t.OUT 2>&1 < /dev/null || true
  if grep -E '^(BAD|\+\+\+)|BAD:|failed' $t.OUT > /dev/null; then echo "differs: $t"; grep -E 'BAD|failed' $t.OUT | head -n 5; bad=$((bad + 1)); fi
done
eq "$bad of $n" "0 of $n" "testdir"
cd "$SRC"
eq "$(printf 'a,"b, c",d\n' | "$X" --csv '{ print $2 }')" "b, c" "a CSV file (--csv)"
# RS as a regular expression at the end of a file, of a pipe, and with a long
# look ahead: b(a*c)? tries 5000 bytes that are not part of the match.
printf 'a1b22c' > "$T/rs"
for l in C en_US.iso88591 en_US.utf8; do
  eq "$(LC_ALL=$l "$X" 1 RS='[0-9]+' ORS=. "$T/rs" "$T/rs") $(cat "$T/rs" | LC_ALL=$l "$X" 1 RS='[0-9]+' ORS=.)" "a.b.c.a.b.c. a.b.c." "RS='[0-9]+' in $l"
  eq "$("$PERL" -e 'print "xb", "a" x 5000' | LC_ALL=$l "$X" '{ printf "%d ", length($0) }' RS='b(a*c)?')" "1 5000 " "a look ahead of 5000 bytes in $l"
done
rm -f "$T/rs"
eq "$(printf '\303\251t\303\251\n' | "$X" '{ print length($0) }')" "3" "characters of UTF-8"
cat > "$DOC/README.hpux" << 'EOF'
the awk of Brian Kernighan, 2026-11-06, the one of the book, for HP-UX 11.11, built with GCC 9.5.0
by recipes/nawk/build.sh of the hpux-depots repository.

  nawk --csv '{ print $3 }' file.csv      CSV with quotes, as in the second
                                          edition of the book
  nawk '{ print length($0) }'             counts characters of UTF-8

The format %a (a number in hexadecimal) is not known to this printf.
HP's /usr/bin/awk is not changed.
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

cp "$R/nawk.psf" "$PSF"
for cs in nawk.configure nawk.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/nawk-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/nawk-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nawk-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nawk-build.status
trap - EXIT
