#!/usr/bin/sh
# byacc 20260126 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: Berkeley Yacc,
# the parser generator, with the backtracking of btyacc. Runs as root on
# ama-hpux00.
#
# Source: https://invisible-island.net/archives/byacc/byacc-20260126.tgz
# The sha256 below is the one FreeBSD's distinfo of devel/byacc has.
#
# The program is byacc and not yacc, so that HP's /usr/bin/yacc stays the one
# that is found under that name. The package's comparisons run as the user
# bin: some of them want a write to a read-only file to fail, and root may
# write to any.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/byacc-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=20260126
TARSUM=b618c5fb44c2f5f048843db90f7d1b24f78f47b07913c8c7ba8c942d3eb24b00
TARBALL=/sd/xfer/src/byacc-20260126.tgz
SRC=/build/src/byacc-20260126
STAGE=/build/pkg/byacc-${VER}
DEPOT=/build/depots/byacc-${VER}
PSF=/build/src/byacc.psf
PREFIX=/opt/byacc
P="$STAGE$PREFIX"
X="$P/bin/byacc"
DOC="$P/share/doc/byacc"
T=/build/tmp/byacc-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/byacc-hpuxc99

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/byacc.psf $R/byacc.configure $R/byacc.unconfigure $TOOLS/hpuxc99.sh /opt/gsed/bin/sed /opt/ggrep/bin/grep; do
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

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxc99.sh "$C99" "$CC"
cd "$SRC"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --program-prefix=b CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="-include $C99/hpuxc99.h" LDFLAGS="-L$C99" LIBS="-lhpuxc99" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'BTYACC|MKSTEMP|MAXTABLE|VSNPRINTF|GETOPT' config.h

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

# By hand: install-man wants the mktemp of GNU. It would do this to the page.
mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp yacc "$X"
sed 's/^\.TH YACC 1/.TH BYACC 1/; s/^\.ds N Yacc/.ds N Byacc/; s/^\.ds n yacc/.ds n byacc/' yacc.1 > "$P/share/man/man1/byacc.1"
cp LICENSE "$DOC/LICENSE"
chmod 755 "$X"
chmod 644 "$P/share/man/man1/byacc.1" "$DOC/LICENSE"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
eq "$("$X" -V)" "$X - 2.0 $VER" "-V"
mkdir "$SRC/suite"
cp -rp test config.h yacc "$SRC/suite/"
chown -R bin:bin "$SRC/suite"
rc=0
su bin -c "cd $SRC/suite && PATH=/opt/gsed/bin:/opt/ggrep/bin:/usr/bin /usr/bin/sh test/run_test.sh test" > suite.out 2>&1 < /dev/null || rc=$?
good=$(grep -c '^\.\.\.ok' suite.out || true)
bad=$(grep -E -c '^\.\.\.(diff|not found|saved)' suite.out || true)
if [ "$rc" != 0 ] || [ "$bad" != 0 ] || [ "$good" -lt 250 ]; then
  grep -E '^\.\.\.(diff|not found|saved)' suite.out | head -n 20
  tail -n 5 suite.out
  echo "SMOKE FAIL: the comparisons: status $rc, $good the same, $bad not"
  exit 1
fi
echo "ok: $good comparisons of the package"
cd "$T"
cat > calc.y << 'EOF'
%{
#include <stdio.h>
#include <ctype.h>
static int yylex(void);
static void yyerror(const char *s) { printf("%s\n", s); }
%}
%token NUM
%left '+' '-'
%left '*' '/'
%%
line : expr '\n' { printf("%d\n", $1); } ;
expr : NUM | expr '+' expr { $$ = $1 + $3; } | expr '-' expr { $$ = $1 - $3; }
     | expr '*' expr { $$ = $1 * $3; } | expr '/' expr { $$ = $1 / $3; }
     | '(' expr ')' { $$ = $2; } ;
%%
static int yylex(void) {
  int c = getchar();
  if (!isdigit(c)) return c == EOF ? 0 : c;
  for (yylval = 0; isdigit(c); c = getchar()) yylval = yylval * 10 + c - '0';
  ungetc(c, stdin);
  return NUM;
}
int main(void) { return yyparse(); }
EOF
"$X" -d -o calc.c calc.y
[ -s calc.h ] || { echo "SMOKE FAIL: no calc.h"; exit 1; }
"$CC" -Wall -Werror -o calc calc.c
eq "$(echo '2+3*(4-1)' | ./calc)" "11" "a calculator"
eq "$(echo '2+*' | ./calc)" "syntax error" "and what it says to nonsense"
rm -f "${T:?}/calc.y" "${T:?}/calc.c" "${T:?}/calc.h" "${T:?}/calc"
cat > "$DOC/README.hpux" << EOF
byacc $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/byacc/build.sh of the
hpux-depots repository, with the backtracking of btyacc (-B).

  byacc -d -o gram.c gram.y     writes gram.c and gram.h
  ./configure YACC=byacc        for a package that wants a yacc

HP's /usr/bin/yacc is not changed. The code byacc writes needs nothing of this
depot.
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

cp "$R/byacc.psf" "$PSF"
for cs in byacc.configure byacc.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/byacc-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/byacc-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/byacc-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/byacc-build.status
trap - EXIT
