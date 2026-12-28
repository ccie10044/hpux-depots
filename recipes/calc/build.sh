#!/usr/bin/sh
# Calc 2.17.0.2, a calculator of any precision with a language like C,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1096 of docs/NEXT-100.md.
#
# Source: https://github.com/lcn2/calc/archive/refs/tags/v2.17.0.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its own regression test (some thousand checks) runs here. readline and
# ncurses are linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/calc-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.17.0.2
TARSUM=12471c2c23ae6b8a010be7472ef58e877a94022bd2e8c172cb60bede98b6417f
TARBALL=/sd/xfer/src/calc-v2.17.0.2.tar.gz
SRC=/build/src/calc-2.17.0.2
STAGE=/build/pkg/calc-${VER}
DEPOT=/build/depots/calc-${VER}
PSF=/build/src/calc.psf
PREFIX=/opt/calc
P="$STAGE$PREFIX"
X="$P/bin/calc"
DOC="$P/share/doc/calc"
T=/build/tmp/calc-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/calc-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/calc.psf $R/calc.configure $R/calc.unconfigure $TOOLS/hpuxlibc.sh "$RL/lib/libreadline.a" "$RL/lib/libhistory.a" "$NC/lib/libncursesw.a" /opt/gawk/bin/gawk /opt/gsed/bin/sed /opt/ggrep/bin/grep; do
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
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
cp "$RL"/lib/lib*.a nc/
# The test writes to /dev/full if it can: root would make a file of that name.
sed 's,"/dev/full","/nowhere/full",' cal/regress.cal > new.cal
eq "$(grep -c 'fopen("/nowhere/full"' new.cal) $(grep -c 'fopen("/dev/full"' new.cal || true)" "2 0" "no file in /dev"
cat new.cal > cal/regress.cal
# S is the end of the lines that make the programs of the build; two have none.
/opt/gsed/bin/sed -E 's/^(.*\{ILDFLAGS\}.* (errtbl|strl)\.c -o \$@)$/\1 ${S}/' Makefile > new.mk
eq "$(grep -cE '(errtbl|strl)\.c -o [$]@ [$]\{S\}$' new.mk)" "2" "the links of errtbl and ver_calc"
cat new.mk > Makefile
# There is no wait4(): waitpid(), and what the children together have used since.
{ sed '/^u_pfe_wait4(/,$d' custom/u_pfe.c | sed '$d'
  cat << 'EOF'
static void hpux_since(struct timeval *t, const struct timeval *o)
{
    t->tv_sec -= o->tv_sec;
    if (t->tv_usec < o->tv_usec) {
        t->tv_usec += 1000000;
        --t->tv_sec;
    }
    t->tv_usec -= o->tv_usec;
}
static pid_t hpux_wait4(pid_t pid, int *status, int options, struct rusage *u)
{
    struct rusage o;
    pid_t r;

    getrusage(RUSAGE_CHILDREN, &o);
    r = waitpid(pid, status, options);
    if (u != NULL) {
        getrusage(RUSAGE_CHILDREN, u);
        hpux_since(&u->ru_utime, &o.ru_utime);
        hpux_since(&u->ru_stime, &o.ru_stime);
    }
    return r;
}
#define wait4 hpux_wait4

VALUE
EOF
  sed -n '/^u_pfe_wait4(/,$p' custom/u_pfe.c; } > new.c
eq "$(grep -c '^#define wait4 hpux_wait4' new.c) $(grep -c '^VALUE' new.c)" "1 $(grep -c '^VALUE' custom/u_pfe.c)" "wait4 in u_pfe.c"
cat new.c > custom/u_pfe.c

echo "== make: $(date)"
"$MAKE" -j1 -f Makefile all BLD_TYPE=calc-static-only target= SHELL=/usr/bin/sh PREFIX=$PREFIX BINDIR=$PREFIX/bin LIBDIR=$PREFIX/lib INCDIR=$PREFIX/include CALC_SHAREDIR=$PREFIX/share/calc CC="$CC" LCC="$CC" MAKE="$MAKE" COMMON_ADD="$CPP -L$L -L$SRC/nc" S="-L$L -lhpuxlibc" DEBUG=-O2 LD_SHARE= HAVE_PRAGMA_GCC_POSION=-DHAVE_NO_PRAGMA_GCC_POSION READLINE_INCLUDE=-I$RL/include READLINE_LIB=-lreadline READLINE_EXTRAS="-lhistory -lncursesw -lhpuxlibc" AWK=/opt/gawk/bin/gawk SED=/opt/gsed/bin/sed GREP=/opt/ggrep/bin/grep CALCPAGER=more > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp calc "$P/bin/calc"
chmod 755 "$P/bin/calc"
cp calc.1 "$P/share/man/man1/calc.1"
chmod 644 "$P/share/man/man1/calc.1"
mkdir -p "$P/share/calc/help" "$P/share/calc/custom" "$P/share/calc/bindings.d"
rmdir "$P/share/calc/bindings.d"
cp cal/*.cal cal/bindings "$P/share/calc/"
for f in help/*; do case $f in *akefile*|*.c|*.h|*.o|*.awk|*.sed|*.sh) ;; *) [ ! -f $f ] || cp $f "$P/share/calc/help/" ;; esac; done
cp custom/*.cal custom/help/* "$P/share/calc/custom/" 2> /dev/null || cp custom/*.cal "$P/share/calc/custom/"
find "$P/share/calc" -type f -exec chmod 644 {} +
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp COPYING-LGPL "$DOC/"
chmod 644 "$DOC/COPYING-LGPL"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
rc=0
CALCPATH=./cal CALCHELP=./help CALCCUSTOMHELP=./custom ./calc -d -q read regress > ../calc-regress.$$ 2>&1 < /dev/null || rc=$?
mv ../calc-regress.$$ regress.out
/opt/gawk/bin/gawk -f check.awk regress.out > check.out 2>&1 || rc=9
[ "$rc" = 0 ] || { tail -n 40 check.out; tail -n 5 regress.out; echo "SMOKE FAIL: the regression test ($rc)"; exit 1; }
grep ': Ending regression tests$' regress.out > /dev/null
echo "ok: $(grep -c '^[0-9]' regress.out) lines of the package's own regression test"
export CALCPATH="$P/share/calc"
eq "$("$X" -q '2^200' | tr -d '\t ')" "1606938044258990275541962092341162602522202993782792835301376" "2^200"
eq "$("$X" -q 'config("display", 40),; sqrt(2, 1e-40)' | tr -d '\t ')" "1.4142135623730950488016887242096980785697" "the root of two"
eq "$("$X" -q 'read "lucas.cal"; lucas(1, 521)' | tail -n 1 | tr -d '\t ')" "1" "a script of its library: 2^521-1 is a prime"
cat > "$DOC/README.hpux" << 'EOF'
calc 2.17.0.2, a calculator of any precision with a language like C, for HP-UX 11.11, built with GCC 9.5.0
by recipes/calc/build.sh of the hpux-depots repository.

  calc '2^200'
  calc                          help, or help builtin; quit

The scripts (*.cal) are in /opt/calc/share/calc; read lucas loads one.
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

cp "$R/calc.psf" "$PSF"
for cs in calc.configure calc.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/calc-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/calc-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/calc-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/calc-build.status
trap - EXIT
