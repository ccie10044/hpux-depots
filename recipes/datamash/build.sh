#!/usr/bin/sh
# GNU datamash 1.9 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: sums, means,
# medians, group-by, pivot and transpose of columns from the shell, and
# decorate, which sorts by IP address or Roman numeral. Runs as root on
# ama-hpux00.
#
# Source: https://ftp.gnu.org/gnu/datamash/datamash-1.9.tar.gz
# sha256 f382ebda03650dd679161f758f9c0a6cc9293213438d4a77a8eda325aacb87d2
# (the value Homebrew's formula publishes; the detached signature beside the
# archive, made 2025-04-04 with key 33382C8D62017A1012A05B35BDB72EC3D3F87EE6
# of Timothy Rice, verifies against ftp.gnu.org/gnu/gnu-keyring.gpg).
#
# Staging: this file as /sd/xfer/recipes/build-datamash.sh, the others of the
# directory as /sd/xfer/recipes/datamash-<file>, and datamash.psf,
# datamash.configure and datamash.unconfigure under their own names.
#
# Long double is what this package is about: 128 bits here (113 of mantissa),
# computed by software in the libc and in libgcc. What each function comes
# from, read from src/, m4/ and lib/:
#   strtold   gnulib's. lib/strtod.c: "We cannot call strtold on HP-UX/hppa,
#             because its return type is a struct, not a 'long double'". It
#             reads the digits itself, in 113 bits.
#   floorl ceill roundl modfl fabsl expl logl sqrtl
#             configure takes each address in a test program and takes the
#             libm's function when that compiles, links and (expl, logl,
#             sqrtl) answers right; if not, it compiles gnulib's. Step 0b
#             asks the same before configure and prints the answers. pv's
#             recipe found that roundl and sqrtl do not link.
#   nanl HUGE_VALL
#             constants of GCC; no call is left in the program.
#   printf    "%.14Lg", or "%.<n>Lf" for -R, or the user's --format with an L
#             put in. It goes through snprintf, which is tools/hpuxc99.c over
#             the libc's vsnprintf. "%La" does not exist in this libc and is
#             refused (hpux.patch).
#   powl nearbyintl rintl truncl are not called by src/.
#
# hpux.patch, a context diff with the reason in each hunk:
#   src/randutils.c      the seed of "rand" from the clock and the process id:
#                        there is no getrandom() and no /dev/urandom, and
#                        datamash printed an error at every start
#   src/double-format.c  --format '%a' is refused
#   src/system.h, src/datamash.c, src/decorate.c
#                        sort is /opt/coreutils/bin/gsort when it is there and
#                        HP's /usr/bin/sort when not. HP's has no -s and no
#                        NUL-terminated lines, so datamash -s with an answer
#                        that depends on the order inside a group (first, last,
#                        collapse, rmdup, -f, -i) or with -z then ends with a
#                        message instead of another answer.
#
# The suite (tests/, 30 scripts) is not run here: recipes/datamash/check.sh.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/datamash-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.9
TARSUM=f382ebda03650dd679161f758f9c0a6cc9293213438d4a77a8eda325aacb87d2
TARBALL=/sd/xfer/src/datamash-${VER}.tar.gz
SRC=/build/src/datamash-${VER}
STAGE=/build/pkg/datamash-${VER}
DEPOT=/build/depots/datamash-${VER}
PSF=/build/src/datamash.psf
PREFIX=/opt/datamash
P="$STAGE$PREFIX"
D="$P/bin/datamash"
DEC="$P/bin/decorate"
# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
C99=/build/src/datamash-hpuxc99
# Longer than 14 characters, like some of the files in it: FILENAME_MAX is
# 14 in HP's headers.
T=/build/tmp/datamash-smoke-check.$$
IN="$T/input-of-the-smoke-test.txt"
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
RUN="$R/datamash-run.pl"
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GSORT=/opt/coreutils/bin/gsort
HPSORT=/usr/bin/sort
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
# What a program of the test finds by name: sh, for popen().
TPATH=/usr/bin

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GSORT" "$GTAR" "$HPSORT" \
    /usr/contrib/bin/gzip /usr/bin/patch /usr/bin/env /usr/bin/sh \
    /usr/bin/locale /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (gcc 9.5, gmake, perl, gawk, coreutils and gtar are depots of this repository)"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk ar cmp find tr sed grep wc head tail; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in "$TARBALL" "$RUN" $R/datamash-probe.c $R/datamash-hpux.patch \
    $R/datamash.psf $R/datamash.configure $R/datamash.unconfigure \
    $TOOLS/hpuxc99.sh $TOOLS/hpuxc99.c $TOOLS/hpuxc99.h \
    $TOOLS/hpuxc99-iconv.c $TOOLS/hpuxc99-test.c \
    $TOOLS/man-stage.sh $TOOLS/man-hpux.pl $TOOLS/man-scan.pl \
    $TOOLS/man-check.pl $TOOLS/make-implicit.sh $TOOLS/depot-deps.sh \
    $TOOLS/depot-printf.sh $TOOLS/depot-pstat.sh $TOOLS/depot-names.sh \
    $TOOLS/depot-fnmatch.sh $TOOLS/depot-iconv.sh $TOOLS/depot-pread.sh \
    $TOOLS/depot-buildpaths.pl; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
"$PERL" -c "$RUN"

# The archive is the one whose checksum was compared (sha256 above).
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3579719211 2653588" \
  "cksum and size of datamash-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of datamash-${VER}.tar.gz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T/home"
# The compiler's temporary files stay under /build.
TMPDIR0=${TMPDIR:-}
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in config.in COPYING datamash.1 decorate.1 \
    doc/datamash.info contrib/bash-completion/datamash examples/scores_h.txt \
    src/datamash.c src/decorate.c src/randutils.c src/double-format.c \
    src/system.h; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0

# ---------------------------------------------------------------------
# The helpers of the checks.

# gone <directory>: remove an empty directory of the test. One that still
# has something in it is listed, and that ends the recipe.
gone() {
  rmdir "$1" || { echo "SMOKE FAIL: the smoke test left something in $1:"; ls -la "$1"; exit 1; }
}
# ask <status> [NAME=value ...] <program> [argument ...]: run it with $IN as
# standard input, output in out.txt and err.txt. With status 0 standard
# error has to be empty; that is also the check that no "Error ...: ..."
# line of the seed is printed (hpux.patch, src/randutils.c).
ask() {
  want_rc=$1
  shift
  rc=0
  "$PERL" "$RUN" 60 "$T" "$T/home" "PATH=$TPATH" "$@" < "$IN" > "$T/out.txt" 2> "$T/err.txt" || rc=$?
  if [ "$rc" != "$want_rc" ]; then
    head -n 20 "$T/out.txt"
    head -n 20 "$T/err.txt"
    echo "SMOKE FAIL: exit status $rc, want $want_rc: $*"
    exit 1
  fi
  if [ "$want_rc" = 0 ] && [ -s "$T/err.txt" ]; then
    head -n 20 "$T/err.txt"
    echo "SMOKE FAIL: something on standard error: $*"
    exit 1
  fi
}
# is <want> <what>: the whole of out.txt, a tab written as _ and the end of
# a line as |.
is() {
  got=$(tr '\011\012' '_|' < "$T/out.txt")
  eq "$got" "$1" "$2"
  echo "ok: $2"
}
# says <text> <what>: a line of err.txt has the text.
says() {
  if ! grep -F -e "$1" "$T/err.txt" > /dev/null; then
    cat "$T/err.txt"
    echo "SMOKE FAIL: $2: standard error does not say [$1]"
    exit 1
  fi
  echo "ok: $2"
}

# ---------------------------------------------------------------------
# Before the compile: what costs seconds and was never seen on this host.
echo "== datamash-run.pl, sort, the probe: $(date)"

# 0a. datamash-run.pl makes the environment from nothing and hands standard
# input on.
( COLUMNS=132 && _POSIX2_VERSION=199209 && export COLUMNS _POSIX2_VERSION &&
  exec "$PERL" "$RUN" 60 "$T" "$T/home" "PATH=$TPATH" DATAMASH_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: datamash-run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
DATAMASH_TEST_WORD=kept
HOME=$T/home
LC_ALL=C
PATH=$TPATH
TMPDIR=$T/home
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under datamash-run.pl is:"; cat "$T/env.sorted"; exit 1; }
echo "a line for standard input" > "$IN"
ask 0 /usr/bin/cat
is "a line for standard input|" "standard input under datamash-run.pl"

# The C99 printf, with its own test.
sh $TOOLS/hpuxc99.sh "$C99" "$CC"
for f in "$C99/hpuxc99.h" "$C99/libhpuxc99.a"; do
  [ -f "$f" ] || { echo "FAIL: hpuxc99.sh left no $f"; exit 1; }
done
# The flags of the build.
# - _LARGEFILE_SOURCE: HP's stdio.h declares ftello and fseeko only then
#   (recipes/gpatch).
# - _PSTAT64: tools/depot-pstat.sh.
BCPP="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64"
# -lm for all of it: src/utils.c calls floor() beside the long double ones.
BLIBS="-lhpuxc99 -lm"

# 0b. The long double functions, one by one, the way configure asks for
# them (datamash-probe.c). For the log, with one exception: configure takes
# floorl, ceill, roundl, fabsl and modfl when they are declared and link and
# tries them with a zero at most, so a wrong one ends the recipe here. It does
# try expl, logl and sqrtl with numbers, and step 3 of the smoke test needs
# them. truncl is for the log only.
fnprobe() {
  name=$1
  if [ "$name" = modfl ]; then
    set -- -DMODFL
  else
    set -- "-DFN=$1" "-DX=$2" "-DWANT=$3"
  fi
  if "$CC" -O2 $BCPP "$@" -o "$T/probe-function" "$R/datamash-probe.c" \
      -L"$C99" $BLIBS > "$T/fn.err" 2>&1; then
    how="in <math.h> and in libm"
  elif "$CC" -O2 $BCPP -DOWN "$@" -o "$T/probe-function" "$R/datamash-probe.c" \
      -L"$C99" $BLIBS > "$T/fn2.err" 2>&1; then
    how="in libm, not in <math.h>"
  else
    echo "$name: not in libm; gnulib brings its own"
    return 0
  fi
  rc=0
  "$PERL" "$RUN" 60 "$T" "$T/home" "PATH=$TPATH" "$T/probe-function" > "$T/fn.out" 2>&1 < /dev/null || rc=$?
  echo "$name: $how: $(cat "$T/fn.out") (exit $rc)"
  if [ "$rc" != 0 ] && [ "$how" = "in <math.h> and in libm" ]; then
    case $name in
    floorl|ceill|roundl|fabsl|modfl)
      echo "FAIL: the $name() of this libm gives a wrong answer, and configure would take it"
      exit 1 ;;
    esac
  fi
}
fnprobe floorl -2.5L -3.0L
fnprobe ceill -2.5L -2.0L
fnprobe roundl -2.5L -3.0L
fnprobe truncl -2.5L -2.0L
fnprobe fabsl -2.5L 2.5L
fnprobe sqrtl 2.0L 1.41421356237309504880168872420969808L
fnprobe expl 1.0L 2.71828182845904523536028747135266250L
fnprobe logl 10.0L 2.30258509299404568401799145468436421L
fnprobe modfl

# 0c. The rest of what the two programs call and what the printf of this
# libc makes of a long double.
"$CC" -O2 $BCPP -D_FILE_OFFSET_BITS=64 -o "$T/probe" "$R/datamash-probe.c" \
  -L"$C99" $BLIBS > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: datamash-probe.c did not compile and link with the flags of the build"
  exit 1
}
grep -E 'implicit|warning:' "$T/probe.err" || true
rc=0
"$PERL" "$RUN" 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" > "$T/probe.out" 2>&1 < /dev/null || rc=$?
cat "$T/probe.out"
cat > "$T/probe.want" << 'EOF'
long double: 16 bytes, 113 bits, exponent to 16384
2^53 + 1: 9007199254740993
10^20 + 1 - 10^20: 1
2 / 3: 0.66666666666667
4000000000 from an unsigned long: 4000000000
snprintf: 1e+100 -0.5 3 3.142 -2.500
flags, F and e: 0055.000 55.00 1.500e+03
qsort: -3 -1.5 0 2.25 10000000000
isnan of a long double: 1 0
inet_pton 192.0.2.33: 1 C0000221
inet_pton 192.0.2: 0
inet_aton 192.0.2.33: 1 C0000221
inet_pton 2001:db8::1: 1 20010DB8000000000000000000000001
random repeats after srandom: yes
gettimeofday: 0 after 2001
decimal point: [.]
pclose after exit 3: 3
access: 0 -1
EOF
cmp "$T/probe.out" "$T/probe.want" ||
  { echo "FAIL: this host does not answer datamash-probe.c the way the recipe was written for; wanted:"; cat "$T/probe.want"; exit 1; }
eq "$rc" "0" "exit status of the probe"
# -R and --format size their buffer with the largest long double.
rc=0
"$PERL" "$RUN" 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" largest > "$T/probe.out" 2>&1 < /dev/null || rc=$?
cat "$T/probe.out"
cat > "$T/probe.want" << 'EOF'
length of the largest long double, %.14Lg: 21
length of the largest long double, %.3Lf: 4937
EOF
cmp "$T/probe.out" "$T/probe.want" || {
  echo "FAIL: exit $rc, and not the lengths wanted. datamash -R and --format print the largest long double once, to size a buffer (src/text-options.c); this libc does not do it."
  exit 1
}
eq "$rc" "0" "exit status of the probe for the largest long double"
# For the log: nan, infinity, digits past the 17th, a width of 4000.
rc=0
"$PERL" "$RUN" 120 "$T" "$T/home" "PATH=$TPATH" "$T/probe" notes > "$T/probe.out" 2>&1 < /dev/null || rc=$?
cat "$T/probe.out"
echo "note: exit $rc"
# The staged programs must not name the build tree; the probe, linked by the
# same compiler, shows before the compile what the compiler itself leaves.
"$PERL" $TOOLS/depot-buildpaths.pl -v -a "$T/probe" "$T/probe" ||
  { echo "FAIL: the probe names a directory of the build tree (the lines above)"; exit 1; }

# 0d. HP's sort has no -s, which is what check_hp_sort() in hpux.patch rests
# on. Its -z wants a number, and equal keys come in the order of the line;
# those two are for the log.
printf 'b 2\na 9\nb 1\n' > "$IN"
rc=0
"$PERL" "$RUN" 60 "$T" "$T/home" "PATH=$TPATH" "$HPSORT" -s < "$IN" > "$T/sort.out" 2>&1 || rc=$?
echo "$HPSORT -s: exit $rc: $(head -n 1 "$T/sort.out")"
if [ "$rc" = 0 ]; then
  echo "FAIL: $HPSORT takes -s on this host. check_hp_sort() in hpux.patch refuses more than it has to; read sort(1) and change the patch."
  exit 1
fi
rc=0
"$PERL" "$RUN" 60 "$T" "$T/home" "PATH=$TPATH" "$HPSORT" -z < "$IN" > "$T/sort.out" 2>&1 || rc=$?
echo "$HPSORT -z: exit $rc: $(head -n 1 "$T/sort.out")"
ask 0 "$HPSORT" -k1,1
echo "$HPSORT -k1,1 of b 2, a 9, b 1: $(tr '\012' '|' < "$T/out.txt")"
ask 0 "$GSORT" -s -k1,1
is "a 9|b 2|b 1|" "gsort -s -k1,1 keeps the order of equal keys"

# ---------------------------------------------------------------------
# The patch.
cd "$SRC"
/usr/bin/patch -p0 < "$R/datamash-hpux.patch"
if ls src/*.rej > /dev/null 2>&1; then
  ls src/*.rej
  echo "FAIL: hunks of datamash-hpux.patch were rejected"
  exit 1
fi
for n in "2 randutils.c" "1 double-format.c" "1 system.h" "3 datamash.c" "2 decorate.c"; do
  set -- $n
  eq "$(grep -c '^#ifdef __hpux' "src/$2" || true)" "$1" "lines #ifdef __hpux in the patched src/$2"
done
# The Info file is newer than what it is made from, so make asks for no
# makeinfo (none is on PATH). These three are not patched; the times are
# set in the order of the rule.
touch doc/stamp-vti doc/version.texi
sleep 1
touch doc/datamash.info

# ---------------------------------------------------------------------
# configure and make.
echo "== configure: $(date)"
# - SORT_PATH: configure looks for gsort on PATH, which has none here, and
#   would take HP's sort. With gsort it finds -s and -z (HAVE_STABLE_SORT,
#   HAVE_ZERO_SORT).
# - gl_cv_func_snprintf_*, gl_cv_func_printf_positions: with "no" to any of
#   them gnulib puts its own snprintf in front, which hands "%LF" to the
#   libc as it is. With "yes" snprintf stays hpux_snprintf of tools/hpuxc99.c,
#   which returns the C99 length and knows F, z and j. (findutils and nano
#   say "no": their formats need gnulib's.) The formats of src/ and of the
#   user have no "%1$s".
# - gl_cv_cc_wallow=none: gnulib's probe for the compiler's -Wno-error
#   trips over the forced header (README).
# - --disable-year2038: time_t has 32 bits here.
# - no bash completion is installed; the file is a document of the depot.
# - gawk for config.status (README).
CC="$CC" CFLAGS="-O2" CPPFLAGS="$BCPP" LDFLAGS="-L$C99" LIBS="$BLIBS" \
  AWK="$GAWK" SORT_PATH="$GSORT" \
  gl_cv_cc_wallow=none gl_cv_func_snprintf_retval_c99=yes \
  gl_cv_func_snprintf_size1=yes gl_cv_func_printf_positions=yes \
  ./configure --prefix="$PREFIX" --disable-nls --disable-year2038 \
  --disable-dependency-tracking --with-bash-completion-dir=no \
  --without-openssl > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
tail -n 5 configure.out
for d in "#define SORT_PATH \"$GSORT\"" '#define HAVE_STABLE_SORT 1' '#define HAVE_ZERO_SORT 1'; do
  n=$(grep -c -x -F -e "$d" config.h) || n=0
  eq "$n" "1" "lines [$d] in config.h"
done
eq "$(grep -c '^REPLACE_SNPRINTF = 0$' Makefile || true)" "1" "lines REPLACE_SNPRINTF = 0 in Makefile"
# For the log: what configure decided about the functions of step 0b.
echo "configure's answers (HAVE_x = 0 or REPLACE_x = 1: gnulib's own is compiled):"
grep -E '^(HAVE|HAVE_DECL|REPLACE)_(STRTOLD|FLOORL|CEILL|ROUNDL|TRUNCL|FABSL|SQRTL|EXPL|LOGL|MODFL|SIGNBIT|ISNANL|INET_PTON|GETRANDOM|RANDOM|QSORT|ISBLANK|STRTOLL|STRTOUMAX) =' Makefile || true

echo "== make: $(date)"
if "$MAKE" -j1 V=1 > make.out 2>&1; then
  :
else
  tail -n 20 make.out
  echo "make failed; the same with -k, for all of the errors at once: $(date)"
  "$MAKE" -k -j1 V=1 > make-k.out 2>&1 || true
  grep -E 'error:|undefined|Unsatisfied|FATAL' make-k.out | head -n 60 || true
  echo "FAIL: make"
  exit 1
fi
echo "== make done: $(date)"
echo "warnings by kind:"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
# A function called without a declaration that takes or returns more than
# an int or a pointer is a failure (tools/make-implicit.sh). That script
# does not know the functions of <math.h>: called that way one of them
# would hand back an int for a long double.
sh $TOOLS/make-implicit.sh make.out
grep -E 'implicit declaration of function [^a-z]*(ceil|floor|round|trunc|fabs|sqrt|exp|log|modf|frexp|ldexp|isnan|signbit|strto)(l|ld)?[^a-z0-9_]' \
  make.out > "$T/implicit.txt" || true
if [ -s "$T/implicit.txt" ]; then
  cat "$T/implicit.txt"
  echo "FAIL: a floating-point function is called without a declaration"
  exit 1
fi
eq "$(grep -c -E 'makeinfo|/missing |aclocal|autoconf|automake|help2man' make.out || true)" "0" \
  "lines of make.out that run makeinfo or the autotools"
for f in datamash decorate; do
  [ -x "$f" ] || { echo "FAIL: make left no $f"; exit 1; }
done
# Which long double functions the program takes from the system.
/usr/ccs/bin/nm -u datamash > "$T/nm.out" 2> "$T/nm.err" ||
  { cat "$T/nm.err"; echo "FAIL: nm -u datamash"; exit 1; }
echo "imports of datamash that end in l or ld, and floor:"
awk '$1 ~ /^(strtold|floorl?|ceill|roundl|truncl|fabsl|sqrtl|expl|logl|modfl|nanl|frexpl|ldexpl)$/ { print "  " $1 }' "$T/nm.out"
eq "$(awk '$1 == "strtold" || $1 == "nanl"' "$T/nm.out" | wc -l | tr -d ' ')" "0" \
  "strtold or nanl among the imports of datamash (gnulib's strtold and GCC's nanl are expected)"
eq "$(awk '$1 == "getrandom"' "$T/nm.out" | wc -l | tr -d ' ')" "0" "getrandom among the imports of datamash"

# ---------------------------------------------------------------------
# The stage.
echo "== stage: $(date)"
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/info" "$P/share/doc/datamash"
# Not stripped: the depot gates read the symbols.
cp datamash "$D"
cp decorate "$DEC"
chmod 755 "$D" "$DEC"
cp datamash.1 "$P/share/man/man1/datamash.1"
cp decorate.1 "$P/share/man/man1/decorate.1"
cp doc/datamash.info "$P/share/info/datamash.info"
cp COPYING "$P/share/doc/datamash/COPYING"
cp examples/scores_h.txt "$P/share/doc/datamash/scores_h.txt"
cp contrib/bash-completion/datamash "$P/share/doc/datamash/bash-completion"
cat > "$P/share/doc/datamash/README.hpux" << 'EOF'
GNU datamash 1.9 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from https://ftp.gnu.org/gnu/datamash/datamash-1.9.tar.gz by
recipes/datamash/build.sh of the hpux-depots repository, which also has the
patch the source was changed with (hpux.patch).

Licence: GNU General Public License, version 3 or later (COPYING).

  datamash   sum, mean, median, quartiles, variance, count, unique and more
             of columns, by group (-g), with pivot tables (crosstab),
             transpose, reverse, rmdup, check, md5, sha256, base64, rounding
  decorate   sorts by IPv4 or IPv6 address or by Roman numeral

  datamash -s -g 1 sum 2 mean 2 < file       fields are separated by a tab;
  datamash -W -s -g 1 count 1 < file         -W: by blanks; -t, by a comma

datamash(1) has the operations with examples; the examples with test scores
use scores_h.txt beside this file. The manual in Info format is
/opt/datamash/share/info/datamash.info.

sort

  datamash -s and decorate start a sort program. It is GNU sort of the
  coreutils depot, /opt/coreutils/bin/gsort, when that is installed, and
  HP's /usr/bin/sort when it is not. HP's sort has no -s (keep the order of
  lines with equal keys) and takes no lines that end in NUL. With it,
  datamash -s refuses first, last, collapse, rmdup, -f, -i and -z, because
  their answer would depend on an order that is lost; sums, means, counts,
  unique and crosstab without those work. --sort-cmd names another sort
  program; datamash gives any program but /usr/bin/sort the option -s.
  decorate -s, --check, --parallel and the like are options of GNU sort.
  Input that is sorted already needs no -s:
    sort -k1,1 file | datamash -g 1 sum 2

Numbers

  Everything is computed in long double, which has 113 bits of mantissa
  here (about 34 digits) and is done in software. Integers are exact up to
  2 to the power of 113. Fourteen digits are printed; -R 3
  gives three decimals, --format '%.0f' whole numbers. The printf of the
  libc prints them. It has no hexadecimal %a: --format '%a' is refused.
  The decimal point is the one of the locale (LC_NUMERIC, LC_ALL).

Differences

  rand       its seed is made of the clock and the process id. HP-UX 11.11
             has no getrandom() and no /dev/urandom. Do not use it where
             somebody must not guess the line. -S 5 gives a fixed seed; the
             long form --seed takes no number in this release.
  strbin     the hash has the width of size_t, 32 bits here. A string of
             more than three characters can land in another bin than on a
             64-bit system, and in another one than in datamash(1).
  -f         with sum, count and other group operations datamash itself
             warns that this use is deprecated.

bash-completion beside this file is upstream's completion for bash, for
reading; it is not installed and was not tried here.
EOF
chmod 644 "$P/share/man/man1/datamash.1" "$P/share/man/man1/decorate.1" \
  "$P/share/info/datamash.info" "$P/share/doc/datamash/COPYING" \
  "$P/share/doc/datamash/README.hpux" "$P/share/doc/datamash/scores_h.txt" \
  "$P/share/doc/datamash/bash-completion"
# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it.
sh $TOOLS/man-stage.sh "$P"
cd "$T"
cat > "$T/files.want" << 'EOF'
bin/datamash
bin/decorate
share/doc/datamash/COPYING
share/doc/datamash/README.hpux
share/doc/datamash/bash-completion
share/doc/datamash/scores_h.txt
share/info/datamash.info
share/man/man1/datamash.1
share/man/man1/decorate.1
EOF
find "$STAGE" -type f -print | sed "s|^$P/||" | LC_ALL=C "$GSORT" > "$T/files.txt"
cmp "$T/files.txt" "$T/files.want" ||
  { echo "FAIL: the files of the stage are:"; cat "$T/files.txt"; exit 1; }
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" \
  "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" \
  "things in the stage that are neither a file nor a directory"
ls -l "$D" "$DEC"
# The programs load the libc and libm, nothing of a depot.
for f in "$D" "$DEC"; do
  /usr/ccs/bin/odump -sllibloadlist "$f" > "$T/load.txt"
  cat "$T/load.txt"
  eq "$(grep -E '^ +[1-9][0-9]* ' "$T/load.txt" | grep -v -c -E '/usr/lib/(libc|libdld|libm)\.[0-9]$' || true)" "0" \
    "shared libraries of $f other than libc, libdld and libm"
done
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }

# ---------------------------------------------------------------------
# The smoke test. Every program runs through datamash-run.pl with a limit of
# 60 seconds, PATH=/usr/bin and LC_ALL=C.
echo "== smoke test: $(date)"

# 1. What the programs call themselves.
: > "$IN"
ask 0 "$D" --version
eq "$(head -n 1 "$T/out.txt")" "datamash (GNU datamash) $VER" "first line of datamash --version"
ask 0 "$DEC" --version
eq "$(head -n 1 "$T/out.txt")" "decorate (GNU datamash) $VER" "first line of decorate --version"
ask 0 "$D" --help
eq "$(grep -c 'groupby, crosstab, transpose, reverse, check' "$T/out.txt" || true)" "1" "line of the operations in datamash --help"
ask 1 "$D" --no-such-option
# A name ends at the first character that is no letter, digit or "_".
ask 1 "$D" no_such_operation 1
says "invalid operation 'no_such_operation'" "an operation that does not exist"

# 2. The numbers 1 to 10. Quartiles as in R's type 7 (src/utils.c,
# percentile_value): h = (n-1)*p = 2.25, 3 + 0.25*(4-3) = 3.25. The variance
# is 82.5/10 and 82.5/9. pkurt = 120.8625/8.25^2 - 3, and jarque =
# exp(-(10*pkurt^2/4)/6/2) goes through expl().
printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n' > "$IN"
ask 0 "$D" sum 1 mean 1 median 1 q1 1 q3 1 iqr 1 min 1 max 1 range 1 count 1
is "55_5.5_5.5_3.25_7.75_4.5_1_10_9_10|" "sum mean median q1 q3 iqr min max range count of 1 to 10"
ask 0 "$D" pvar 1 svar 1 pstdev 1 sstdev 1
is "8.25_9.1666666666667_2.872281323269_3.0276503540975|" "pvar svar pstdev sstdev of 1 to 10"
ask 0 "$D" perc:90 1 trimmean:0.2 1 madraw 1 mad 1 pkurt 1 jarque 1
is "9.1_5.5_2.5_3.7065_-1.2242424242424_0.73180320367355|" "perc trimmean madraw mad pkurt jarque of 1 to 10"
ask 0 "$D" -R 3 sum 1 svar 1 sstdev 1
is "55.000_9.167_3.028|" "-R 3"
ask 0 "$D" --format '%08.3f' sum 1
is "0055.000|" "--format %08.3f"
# "%.2LF" goes to the libc as "%.2Lf" (tools/hpuxc99.c).
ask 0 "$D" --format '%.2F' sum 1
is "55.00|" "--format %.2F"
ask 1 "$D" --format '%a' sum 1
says "HP-UX 11.11 cannot print the type %a" "--format %a is refused"
# The same seed, the same line; and it is a line of the input.
ask 0 "$D" -S 5 rand 1
cp "$T/out.txt" "$T/rand.txt"
ask 0 "$D" -S 5 rand 1
cmp "$T/out.txt" "$T/rand.txt" || { echo "SMOKE FAIL: -S 5 rand gave two answers"; exit 1; }
ask 0 "$D" rand 1
eq "$(grep -c -x -e "$(cat "$T/out.txt")" "$IN" || true)" "1" "lines of the input that are the answer of rand"

# 3. Means of 1, 2, 4: the geometric one is exp((0 + log 2 + log 4)/3) = 2,
# the harmonic one 3/1.75, the mean square 21/3, its root sqrt 7.
printf '1\n2\n4\n' > "$IN"
ask 0 "$D" geomean 1 harmmean 1 ms 1 rms 1
is "2_1.7142857142857_7_2.6457513110646|" "geomean harmmean ms rms of 1 2 4"
# 1, 1, 2, 8: moments 34/4 and 108/4 around the mean 3; the skewness is
# 27/8.5^1.5, the geometric mean the fourth root of 16.
printf '1\n1\n2\n8\n' > "$IN"
ask 0 "$D" pskew 1 geomean 1
is "1.0895204232583_2|" "pskew geomean of 1 1 2 8"

# 4. Values that are lost in a double: 2^53 + 1, and in 64 bits: 10^20 + 1.
printf '9007199254740992\n1\n' > "$IN"
ask 0 "$D" --format '%.0f' sum 1
is "9007199254740993|" "2^53 + 1"
printf '100000000000000000000\n1\n-100000000000000000000\n' > "$IN"
ask 0 "$D" sum 1
is "1|" "10^20 + 1 - 10^20"
# Fractions, exponents and signs as strtold() reads them.
printf '0.1\n0.2\n1.5e3\n-.5\n+2\n' > "$IN"
ask 0 "$D" sum 1 absmax 1 absmin 1
is "1501.8_1500_0.1|" "sum of 0.1 0.2 1.5e3 -.5 +2"

# 5. Repeated values, and text.
printf '9\n1\n3\n2\n3\n1\n9\n3\n' > "$IN"
ask 0 "$D" mode 1 antimode 1 unique 1 countunique 1 collapse 1 first 1 last 1
is "3_2_1,2,3,9_4_9,1,3,2,3,1,9,3_9_3|" "mode antimode unique countunique collapse first last"
printf '%s\n' -5 3 2 -1 > "$IN"
ask 0 "$D" min 1 max 1 absmin 1 absmax 1 range 1 sum 1
is "-5_3_-1_-5_8_-1|" "min max absmin absmax range sum of -5 3 2 -1"

# 6. Two columns: products 2 + 8 + 18; covariance 2 * 2/3 and 2 * 2/2.
printf '1\t2\n2\t4\n3\t6\n' > "$IN"
ask 0 "$D" dotprod 1:2 pcov 1:2 scov 1:2 ppearson 1:2
is "28_1.3333333333333_2_1|" "dotprod pcov scov ppearson"

# 7. Groups. The input is the example of datamash(1), "Unsorted input must be
# sorted (with '-s')", whose answer is A 15, B 20, C 5.
printf 'A\t10\nC\t4\nB\t9\nC\t1\nA\t5\nB\t11\n' > "$IN"
ask 0 "$D" -s -g1 sum 2
is "A_15|B_20|C_5|" "-s -g1 sum 2"
# The order of the input inside a group: gsort -s. In the order of the whole
# line A would have 10,5 and C would have 1,4.
ask 0 "$D" -s -g1 first 2 last 2 collapse 2
is "A_10_5_10,5|B_9_11_9,11|C_4_1_4,1|" "-s -g1 first last collapse"
ask 0 "$D" -s groupby 1 count 2 mean 2
is "A_2_7.5|B_2_10|C_2_2.5|" "-s groupby 1 count mean"
# HP's sort, for a host without the coreutils depot.
ask 0 "$D" "--sort-cmd=$HPSORT" -s -g1 sum 2 count 2 unique 2
is "A_15_2_10,5|B_20_2_11,9|C_5_2_1,4|" "-s through HP's sort"
for op in first last collapse; do
  ask 1 "$D" "--sort-cmd=$HPSORT" -s -g1 $op 2
  says "needs GNU sort" "-s $op through HP's sort is refused"
done
ask 1 "$D" "--sort-cmd=$HPSORT" -s rmdup 1
says "needs GNU sort" "-s rmdup through HP's sort is refused"
ask 1 "$D" "--sort-cmd=$HPSORT" -s -i -g1 sum 2
says "needs GNU sort" "-s -i through HP's sort is refused"
ask 1 "$D" "--sort-cmd=$HPSORT" -s -z -g1 sum 2
says "needs GNU sort" "-s -z through HP's sort is refused"
# A sort that is not there: popen()'s sh fails and datamash says so.
ask 1 "$D" --sort-cmd=/nowhere/bin/sort -s -g1 sum 2
says "read error (on close)" "a sort program that does not exist"
printf 'a\tx\t3\nb\tx\t21\na\ty\t7\na\tx\t40\n' > "$IN"
ask 0 "$D" -s -g 1,2 sum 3 count 3
is "a_x_43_2|a_y_7_1|b_x_21_1|" "-s -g 1,2"
# The table of datamash(1): sums 43, 7, 21; N/A where there is nothing.
ask 0 "$D" -s crosstab 1,2
is "_x_y|a_2_1|b_1_N/A|" "crosstab counts"
ask 0 "$D" -s crosstab 1,2 sum 3
is "_x_y|a_43_7|b_21_N/A|" "crosstab sums"
ask 0 "$D" -s crosstab 1,2 unique 3
is "_x_y|a_3,40_7|b_21_N/A|" "crosstab unique"
printf 'a\t1\nA\t2\nb\t5\n' > "$IN"
ask 0 "$D" -i -g1 sum 2
is "a_3|b_5|" "-i -g1"

# 8. Header lines.
printf 'name\tvalue\nb\t3\na\t2\nb\t1\n' > "$IN"
ask 0 "$D" -s -H -g1 sum 2
is "GroupBy(name)_sum(value)|a_2|b_4|" "-s -H -g1"
ask 0 "$D" -s --header-in -g name sum value
is "a_2|b_4|" "-s --header-in with field names"
printf 'a\t1\na\t2\n' > "$IN"
ask 0 "$D" --header-out -g1 sum 2
is "GroupBy(field-1)_sum(field-2)|a_3|" "--header-out"
# The file of the manual page's example. The means and deviations were
# computed from its 83 lines with python's decimal module (68.947 and
# 10.144 for Arts, and so on); datamash(1) prints 87.3 and 8.8 where these
# are 87.364 and 8.863.
cp "$P/share/doc/datamash/scores_h.txt" "$IN"
ask 0 "$D" -sH -R 1 -g Major count Score mean Score pstdev Score
cat > "$T/scores.want" << 'EOF'
GroupBy(Major)_count(Score)_mean(Score)_pstdev(Score)
Arts_19.0_68.9_10.1
Business_11.0_87.4_4.9
Engineering_13.0_66.5_19.1
Health-Medicine_13.0_90.6_8.9
Life-Sciences_12.0_55.3_19.7
Social-Sciences_15.0_60.3_16.6
EOF
tr '\011' '_' < "$T/out.txt" > "$T/scores.got"
cmp "$T/scores.got" "$T/scores.want" ||
  { echo "SMOKE FAIL: the table of scores_h.txt is:"; cat "$T/scores.got"; exit 1; }
echo "ok: scores_h.txt by Major"

# 9. The operations on the whole table.
printf 'a\tb\tc\n1\t2\t3\n' > "$IN"
ask 0 "$D" transpose
is "a_1|b_2|c_3|" "transpose"
ask 0 "$D" reverse
is "c_b_a|3_2_1|" "reverse"
ask 0 "$D" check
is "2 lines, 3 fields|" "check"
ask 0 "$D" check 2 lines 3 fields
is "2 lines, 3 fields|" "check 2 lines 3 fields"
ask 1 "$D" check 4 lines
says "check failed: input had 2 lines (expecting 4)" "check 4 lines"
printf 'a\tb\tc\nd\te\n' > "$IN"
ask 1 "$D" check
says "check failed: line 2 has 2 fields (previous line had 3)" "check of a short line"
ask 1 "$D" transpose
says "transpose input error: line 2 has 2 fields (previous lines had 3)" "transpose of a short line"
ask 0 "$D" --no-strict transpose
is "a_d|b_e|c_N/A|" "--no-strict transpose"
ask 0 "$D" --no-strict --filler XX transpose
is "a_d|b_e|c_XX|" "--filler"
printf 'a\t1\nb\t2\na\t3\n' > "$IN"
ask 0 "$D" rmdup 1
is "a_1|b_2|" "rmdup"

# 10. One answer for each line. The digests of "abc" are the test values of
# RFC 1321 and FIPS 180.
printf 'abc\n' > "$IN"
ask 0 "$D" md5 1 sha1 1
is "900150983cd24fb0d6963f7d28e17f72_a9993e364706816aba3e25717850c26c9cd0d89d|" "md5 sha1"
ask 0 "$D" sha224 1 sha256 1
is "23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7_ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad|" "sha224 sha256"
ask 0 "$D" sha384 1
is "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7|" "sha384"
ask 0 "$D" sha512 1
is "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f|" "sha512"
ask 0 "$D" base64 1
is "YWJj|" "base64"
# lib/hash-pjw-bare.c by hand: h = 97; 98 + (97 << 9) = 49762;
# 99 + (49762 << 9) = 25478243.
ask 0 "$D" strbin 1 strbin:5 1 strbin:100 1
is "3_3_43|" "strbin"
printf 'YWJj\n' > "$IN"
ask 0 "$D" debase64 1
is "abc|" "debase64"
printf 'not base64!\n' > "$IN"
ask 1 "$D" debase64 1
says "invalid base64 value in line 1 field 1" "debase64 of something else"
printf '%s\n' -2.5 2.5 -0.4 7 > "$IN"
ask 0 "$D" round 1 floor 1 ceil 1 trunc 1 frac 1
is "-3_-3_-2_-2_-0.5|3_2_3_2_0.5|0_-1_0_0_-0.4|7_7_7_7_0|" "round floor ceil trunc frac"
# The table of datamash(1), "Bin input values into buckets of size 5".
printf '%s\n' -10 -7.5 -5 -2.5 0 2.5 5 7.5 10 > "$IN"
ask 0 "$D" bin:5 1
is "-10|-10|-5|-5|0|0|5|5|10|" "bin:5"
printf '%s\n' 123 -5 > "$IN"
ask 0 "$D" --full bin 1
is "123_100|-5_-100|" "--full bin"
# tests/datamash-tests-2.pl, gn1 to gn6.
printf 'moo-123.45\n' > "$IN"
ask 0 "$D" getnum 1 getnum:i 1 getnum:h 1 getnum:o 1 getnum:n 1 getnum:d 1
is "123.45_-123_291_83_123_-123.45|" "getnum"
# tests/datamash-tests-2.pl, bnen1 and dnbn1.
printf '/foo/bar.tar.gz\n' > "$IN"
ask 0 "$D" dirname 1 basename 1 barename 1 extname 1
is "/foo_bar.tar.gz_bar_tar.gz|" "dirname basename barename extname"

# 11. Separators.
printf 'a   1\na \t 2\nb  5\n' > "$IN"
ask 0 "$D" -W -g1 sum 2
is "a_3|b_5|" "-W"
printf 'a,1\na,2\nb,5\n' > "$IN"
ask 0 "$D" -t, -g1 sum 2
is "a,3|b,5|" "-t,"
ask 0 "$D" -t, --output-delimiter : -g1 sum 2
is "a:3|b:5|" "--output-delimiter"
"$PERL" -e 'print "b\t1\0a\t2\0b\t5\0"' > "$IN"
ask 0 "$D" -s -z -g1 sum 2
"$PERL" -e 'print "a\t2\0b\t6\0"' > "$T/zero.want"
cmp "$T/out.txt" "$T/zero.want" || { echo "SMOKE FAIL: -s -z -g1 sum 2 on lines that end in NUL"; exit 1; }
echo "ok: -s -z"

# 12. Values that are no numbers.
printf '1\n2\nxyz\n' > "$IN"
ask 1 "$D" sum 1
says "invalid numeric value in line 3 field 1: 'xyz'" "a value that is no number"
printf '1\t2\n3\n' > "$IN"
ask 1 "$D" sum 2
says "invalid input: field 2 requested, line 2 has only 1 fields" "a field that is not there"
printf '1\nNA\n3\n' > "$IN"
ask 1 "$D" sum 1
says "invalid numeric value in line 2 field 1: 'NA'" "NA without --narm"
ask 0 "$D" --narm sum 1 mean 1 count 1
is "4_2_2|" "--narm"
# Nothing left: 0, a nan (in the spelling of this libc) and N/A.
printf 'NA\nnan\n' > "$IN"
ask 0 "$D" --narm sum 1 mean 1 first 1 count 1
got=$(tr '\011\012' '_|' < "$T/out.txt")
echo "--narm with nothing left: $got"
eq "$(echo "$got" | grep -c -E '^0_-?[Nn][Aa][Nn][^_]*_N/A_0[|]$' || true)" "1" "lines like 0_nan_N/A_0 of --narm with nothing left"

# 13. Long lines and many of them. HP's awk stops at 3,000 bytes; this line
# has 5000 fields in 23893 bytes, and their sum is 5000 * 5001 / 2.
"$PERL" -e 'print join("\t", 1 .. 5000), "\n"' > "$IN"
ask 0 "$D" check
is "1 line, 5000 fields|" "check of a line of 23893 bytes"
ask 0 "$D" transpose
cp "$T/out.txt" "$IN"
ask 0 "$D" sum 1 count 1
is "12502500_5000|" "transpose of a line of 23893 bytes, and its sum"
# md5 of 20,000 times x, computed with python's hashlib.
"$PERL" -e 'print "x" x 20000, "\t7\n"' > "$IN"
ask 0 "$D" md5 1 cut 2
is "e5d2c6fe7777b38038eb8315e1f5c734_7|" "md5 of a field of 20000 bytes"
# 20,000 lines in seven groups, out of order; the answers from perl's
# integers and a sort in perl.
"$PERL" -e 'my %g;
open(my $in, ">", $ARGV[0]) or die "$ARGV[0]: $!\n";
for my $i (1 .. 10000) {
    for my $v ($i, 20001 - $i) { print $in $v % 7, "\t$v\n"; push @{$g{$v % 7}}, $v }
}
close($in) or die "$ARGV[0]: $!\n";
for my $k (sort keys %g) {
    my @v = sort { $a <=> $b } @{$g{$k}};
    my $s = 0;
    $s += $_ for @v;
    my $m = @v % 2 ? $v[$#v / 2] : ($v[@v / 2 - 1] + $v[@v / 2]) / 2;
    print join("\t", $k, $s, scalar(@v), $m), "\n";
}' "$IN" > "$T/many.want"
echo "20,000 lines, -s -g1 sum count median: $(date)"
ask 0 "$D" -s -g1 sum 2 count 2 median 2
echo "done: $(date)"
cmp "$T/out.txt" "$T/many.want" ||
  { echo "SMOKE FAIL: 20,000 lines in seven groups; got, then wanted:"; cat "$T/out.txt" "$T/many.want"; exit 1; }
echo "ok: 20,000 lines in seven groups"

# 14. A locale with a decimal comma, when the host has one.
/usr/bin/locale -a > "$T/locales.txt" 2> /dev/null || true
LOC=$(grep '^de_DE' "$T/locales.txt" | head -n 1 || true)
if [ -n "$LOC" ]; then
  printf '1,5\n2,25\n' > "$IN"
  ask 0 "LC_ALL=$LOC" "$D" sum 1
  is "3,75|" "a decimal comma under LC_ALL=$LOC"
else
  echo "not tried: a decimal comma (no de_DE locale in locale -a)"
fi

# 15. decorate. The keys are 21 digits for a Roman numeral (tests/
# decorate-tests.pl, out1_dec_roman) and eight hexadecimal ones for an IPv4
# address: 192.0.2.33 is C0 00 02 21.
printf 'IV d\nMCMXCIV y\n' > "$IN"
ask 0 "$DEC" --decorate -k1,1:roman
is "000000000000000000004 IV d|000000000000000001994 MCMXCIV y|" "decorate --decorate roman"
cp "$T/out.txt" "$IN"
ask 0 "$DEC" --undecorate 1
is "IV d|MCMXCIV y|" "decorate --undecorate"
printf 'a 192.0.2.33\nb 203.0.113.47\n' > "$IN"
ask 0 "$DEC" --decorate -k2,2:ipv4
is "C0000221 a 192.0.2.33|CB00712F b 203.0.113.47|" "decorate --decorate ipv4"
printf '2001:db8::1\n' > "$IN"
ask 0 "$DEC" --decorate -k1,1:ipv6
is "2001:0DB8:0000:0000:0000:0000:0000:0001 2001:db8::1|" "decorate --decorate ipv6"
printf '192.0.2.33\n' > "$IN"
ask 0 "$DEC" --decorate -k1,1:ipv6v4map
is "00000000000000000000FFFFC0000221 192.0.2.33|" "decorate --decorate ipv6v4map"
# The whole of it, decorate, sort and undecorate, through both sorts.
ask 0 "$DEC" --print-sort-args -k1,1:roman
is "$GSORT -k1,1|" "the sort decorate starts by itself"
for s in "$GSORT" "$HPSORT"; do
  printf 'XIV a\nIX b\nM c\nIV d\nXC e\n' > "$IN"
  ask 0 "$DEC" "--sort-cmd=$s" -k1,1:roman
  is "IV d|IX b|XIV a|XC e|M c|" "Roman numerals through $s"
  ask 0 "$DEC" "--sort-cmd=$s" -k1,1r:roman
  is "M c|XC e|XIV a|IX b|IV d|" "Roman numerals, reversed, through $s"
  printf 'host address\na 198.51.100.7\nb 192.0.2.100\nc 192.0.2.9\nd 203.0.113.5\ne 192.0.2.33\n' > "$IN"
  ask 0 "$DEC" "--sort-cmd=$s" -H -k2,2:ipv4
  is "host address|c 192.0.2.9|e 192.0.2.33|b 192.0.2.100|a 198.51.100.7|d 203.0.113.5|" "IPv4 addresses below a header through $s"
  printf '2001:db8::1:0\n2001:db8::10\n2001:db8::2\n' > "$IN"
  ask 0 "$DEC" "--sort-cmd=$s" -k1,1:ipv6
  is "2001:db8::2|2001:db8::10|2001:db8::1:0|" "IPv6 addresses through $s"
done
printf '192.0.2.999\n' > "$IN"
ask 2 "$DEC" --decorate -k1,1:ipv4
says "invalid dot-decimal IPv4 address '192.0.2.999'" "an address that is none"
ask 2 "$DEC" -k1,1:ipv4
says "invalid dot-decimal IPv4 address '192.0.2.999'" "an address that is none, with the sort"

# 16. Everything of the test goes, by name.
ls -la "$T/home"
gone "$T/home"
for f in input-of-the-smoke-test.txt out.txt err.txt env.out env.want \
    env.sorted env.wanted probe-function fn.err fn2.err fn.out probe \
    probe.err probe.out probe.want sort.out implicit.txt nm.out nm.err \
    files.want files.txt load.txt rand.txt scores.want scores.got zero.want \
    many.want locales.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
gone "$T"
echo "== smoke test passed: $(date)"

# ---------------------------------------------------------------------
# The gates of every depot, and the depot.
# swpackage and swlist get the TMPDIR the recipe was started with.
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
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

cp "$R/datamash.psf" "$PSF"
for cs in datamash.configure datamash.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/datamash-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$SRC/swlist-files.out" 2>&1 || {
  tail -n 20 "$SRC/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in bin/datamash bin/decorate share/man/man1/datamash.1 \
    share/man/man1/decorate.1 share/info/datamash.info \
    share/doc/datamash/COPYING share/doc/datamash/README.hpux; do
  # The first field of a line is the name; swlist puts a tab behind it.
  if ! awk -v n="$PREFIX/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$SRC/swlist-files.out"; then
    grep "$PREFIX/" "$SRC/swlist-files.out" || true
    echo "FAIL: the depot does not list $PREFIX/$f"
    exit 1
  fi
done
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/datamash-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/datamash-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/datamash-build.status
trap - EXIT
