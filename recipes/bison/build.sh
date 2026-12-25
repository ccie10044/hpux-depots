#!/bin/sh
# Build GNU Bison 3.8.2. HP ships yacc and no bison, and a package whose
# parser is not in its archive (or whose grammar one wants to change) asks
# for bison by name. /usr/bin/yacc stays HP's: the depot has no yacc script
# and no liby.a (--disable-yacc).
# Bison writes every parser by running GNU m4 over its skeletons, and HP's
# m4 cannot do that. The depot carries the m4 of recipes/gm4 as
# /opt/bison/libexec/gm4, so it needs no other depot installed.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/bison-build.status' EXIT
VER=3.8.2
SRC=/build/src/bison-${VER}
STAGE=/build/pkg/bison-${VER}
DEPOT=/build/depots/bison-${VER}
PSF=/build/src/bison.psf
P="$STAGE/opt/bison"
T=/build/tmp/bison-check.$$
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# GNU m4 and GNU awk from the depots built here, installed or not yet.
GM4=/build/pkg/gm4-1.4.21/opt/gm4/bin/m4
[ -x "$GM4" ] || GM4=/opt/gm4/bin/m4
GAWK=/build/pkg/gawk-5.4.2/opt/gawk/bin/gawk
[ -x "$GAWK" ] || GAWK=/opt/gawk/bin/gawk
for f in "$GM4" "$GAWK"; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f. Build recipes/gm4 and recipes/gawk first."
    exit 1
  fi
done

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The 11.11 printf does not know the C99 length modifiers this package prints
# with: "%jd" comes out as "jd". tools/hpuxc99.c does, and the package is
# compiled so that all its printf calls go there.
C99=/build/stage/bison-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# The source comes as .tar.xz; xz is the one from the xz depot.
/usr/local/bin/xz -dc /sd/xfer/src/bison-${VER}.tar.xz | "$GTAR" -C /build/src -xf -
cd "$SRC"

# The libc iconv() turns a character the locale's code set does not have into
# a SUB byte (0x1a) and reports one inexact conversion. gnulib's unicodeio.c
# knows the '?' and the '*' other systems write there, and not this one, so in
# the C locale (roman8 here) bison printed a SUB for the dot and the arrow of
# its counterexamples. With the patch it prints the "." and "`->" it keeps for
# a code set without them.
/usr/bin/patch -p0 < /sd/xfer/recipes/bison-unicodeio-hpux.patch
[ ! -f lib/unicodeio.c.rej ]
grep "outbuf == '\\\\032'" lib/unicodeio.c > /dev/null

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# AWK: config.status hands its substitutions to awk as one long line, and HP
# awk stops there ("Input line ... cannot be longer than 3,000 bytes"); the
# configure run then ends with "could not create etc/bench.pl".
# M4: configure wants a GNU m4 it can run now. The name the program keeps is
# set after it, below.
# _LARGEFILE_SOURCE: HP's stdio.h declares ftello and fseeko only under it.
# time_t is 32 bits on 11.11, so no year 2038.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf, which
# returns -1 when the output does not fit. configure's test cannot see it
# through hpuxc99.h and GCC 9.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
# libatomic.a, by its file name: gnulib's lib/glthread/spin.c takes the
# __atomic builtins for any GCC from 4.7 on, without a link test, and on
# PA-RISC they are calls into libatomic (recipes/gm4).
ATOMIC=/opt/gcc95/lib/libatomic.a
[ -f "$ATOMIC" ]
CC="$CC" CXX="$CXX" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" \
  LDFLAGS="-L$C99" LIBS="-lhpuxc99 $ATOMIC" M4="$GM4" AWK="$GAWK" \
  ./configure --prefix=/opt/bison --disable-nls --disable-year2038 --disable-yacc \
  --without-libtextstyle-prefix \
  gl_cv_func_snprintf_retval_c99=no
# The m4 the installed program starts is its own copy. M4 in the environment
# still comes first, as bison's manual says.
[ "$(grep -c "^#define M4 \"$GM4\"\$" lib/config.h)" = 1 ]
sed "s|^#define M4 \"$GM4\"\$|#define M4 \"/opt/bison/libexec/gm4\"|" lib/config.h > lib/config.h.new
mv lib/config.h lib/config.h.orig
mv lib/config.h.new lib/config.h
grep '^#define M4 "/opt/bison/libexec/gm4"$' lib/config.h > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
mkdir -p "$P/libexec"
cp "$GM4" "$P/libexec/gm4"
chmod 755 "$P/libexec/gm4"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. Nothing is installed, so the two names the
# program has compiled in, its skeletons and its m4, come from the stage by
# the two variables bison reads for them.
X="$P/bin/bison"
mkdir -p "$T"
cd "$T"
eq "$("$X" --version | head -1)" "bison (GNU Bison) $VER" "--version"
eq "$("$X" --print-datadir)" "/opt/bison/share/bison" "the compiled-in data directory"
eq "$(strings -a "$X" | grep -c '^/opt/bison/libexec/gm4$')" "1" "the compiled-in m4"
eq "$(strings -a "$X" | grep -c '/build/pkg/')" "0" "the name of the m4 used for the build, left in the program"
eq "$("$P/libexec/gm4" --version | head -1)" "m4 (GNU M4) 1.4.21" "the m4 in the depot"
eq "$(ls "$P/bin" | tr '\n' ' ')" "bison " "programs in the depot"
[ ! -f "$P/lib/liby.a" ]
BISON_PKGDATADIR="$P/share/bison"
M4="$P/libexec/gm4"
export BISON_PKGDATADIR M4

# 1. A calculator: precedence, associativity, an error rule, a semantic error
# and detailed syntax errors. The parser is compiled and run.
G=/sd/xfer/recipes
printf '1+2*3\n(1+2)*3\n-2^2\n2^3^2\n7/0\n1+\n10-4-3\n' > calc.in
"$X" -d -v --graph -o calc.c "$G/bison-calc.y"
eq "$(ls | tr '\n' ' ')" "calc.c calc.gv calc.h calc.in calc.output " "files of -d -v --graph"
"$CC" -O1 -o calc calc.c 2> cc.err
eq "$(grep -c 'warning:' cc.err || true)" "0" "compiler warnings about the generated C parser"
./calc < calc.in > calc.out 2> calc.err
eq "$(tr '\n' '|' < calc.out)" "7|9|-4|512|3|" "the calculator's answers"
eq "$(tr '\n' '|' < calc.err)" "division by zero|syntax error, unexpected '\\n', expecting number or '-' or '('|" "the calculator's error messages"
eq "$(grep -c '^State ' calc.output)" "25" "states in the report of -v"
eq "$(head -1 calc.gv)" "// Generated by GNU Bison $VER." "the first line of the graph"
grep '^    NUM = 258,  *\/\* "number"  \*\/$' calc.h > /dev/null
# 2. The same grammar as a GLR parser.
{ echo "%glr-parser"; cat "$G/bison-calc.y"; } > glr.y
"$X" -o glr.c glr.y
"$CC" -O1 -o glr glr.c 2> cc.err
eq "$(grep -c 'warning:' cc.err || true)" "0" "compiler warnings about the generated GLR parser"
./glr < calc.in > glr.out 2> glr.err
eq "$(tr '\n' '|' < glr.out)" "7|9|-4|512|3|" "the GLR calculator's answers"
eq "$(tr '\n' '|' < glr.err)" "division by zero|syntax error, unexpected '\\n', expecting number or '-' or '('|" "the GLR calculator's error messages"
# 3. A C++ parser with variant values, compiled by the g++ of recipes/gcc95.
"$X" -o sum.cc "$G/bison-sum.yy"
"$CXX" -O1 -o sum sum.cc 2> cc.err
eq "$(grep -c 'warning:' cc.err || true)" "0" "compiler warnings about the generated C++ parser"
eq "$(./sum)" "42" "the C++ parser's answer"
# 4. The dangling else: the conflict is counted, a counterexample is worked
# out, and -Werror makes it fatal.
"$X" -Wcounterexamples -o else.c "$G/bison-else.y" > else.out 2>&1
eq "$(grep -c 'warning: 1 shift/reduce conflict \[-Wconflicts-sr\]$' else.out)" "1" "the conflict count"
eq "$(grep -c 'warning: shift/reduce conflict on token ELSE \[-Wcounterexamples\]$' else.out)" "1" "the conflict's token"
eq "$(grep -c '^  Example: IF EXPR THEN IF EXPR THEN stmt \. ELSE stmt$' else.out)" "1" "the counterexample, with a full stop for the dot in the C locale"
# The arrow of a derivation is "`->" there. The pattern has a "." for the "`".
eq "$(grep -c '^ *.-> 2: IF EXPR THEN stmt \. ELSE stmt$' else.out)" "1" "a derivation, with the arrow in ASCII"
tr -d '\032' < else.out > else.nosub
cmp else.out else.nosub
# In a UTF-8 locale the dot is U+2022.
LC_ALL=en_US.utf8 "$X" -Wcounterexamples -o else.c "$G/bison-else.y" > else8.out 2>&1
eq "$(grep -c "^  Example: IF EXPR THEN IF EXPR THEN stmt $(printf '\342\200\242') ELSE stmt\$" else8.out)" "1" "the counterexample in a UTF-8 locale"
rc=0
"$X" -Werror -o else2.c "$G/bison-else.y" > else2.out 2>&1 || rc=$?
eq "$rc" "1" "exit status with -Werror and a conflict"
# 5. A grammar that is not there. The message begins with the program's name.
rc=0
out=$("$X" -o none.c /build/tmp/no-such-grammar.y 2>&1) || rc=$?
eq "$rc|$out" "1|bison: /build/tmp/no-such-grammar.y: cannot open: No such file or directory" "a missing grammar file"
# 6. The manual through HP's man pipeline.
tbl -TX "$P/share/man/man1/bison.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in bison.1"
grep 'bison - GNU Project parser generator (yacc replacement)' man.txt > /dev/null

cd /build/tmp
for f in calc.in calc.c calc.gv calc.h calc.output calc calc.out calc.err cc.err \
  glr.y glr.c glr glr.out glr.err sum.cc sum else.c else.out else.nosub else8.out else2.c else2.out \
  man.err man.txt; do
  rm -f "${T:?}/$f"
done
rmdir "$T"
unset BISON_PKGDATADIR M4

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# And no object of the package may call the libc printf family by its own
# name: every format has to go through hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"
# Nor may one call the libc iconv with nothing in front of it.
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp /sd/xfer/recipes/bison.psf "$PSF"
for cs in bison.configure bison.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/bison-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/bison-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/bison-build.status
trap - EXIT
