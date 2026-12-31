#!/bin/sh
# Build flex 2.7.29. HP ships lex and no flex, and a package whose scanner is
# not in its archive asks for flex by name (GNU bc did, recipes/gbc).
# /usr/bin/lex stays HP's: the depot has no lex link.
# 2.7.27 stopped flex from running m4 commands found in the C code of a
# scanner file. 2.6.4 is affected by CVE-2019-6293.
#
# flex writes every scanner by running GNU m4 over its skeleton with -P, and
# HP's m4 has no -P. The depot carries the m4 of recipes/gm4 as
# /opt/flex/libexec/gm4, so it needs no other depot installed. flex 2.7.29
# starts the m4 it was configured with, by that full name. M4 in the
# environment still names another one.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/flex-build.status' EXIT
VER=2.7.29
SRC=/build/src/flex-${VER}
STAGE=/build/pkg/flex-${VER}
DEPOT=/build/depots/flex-${VER}
PSF=/build/src/flex.psf
P="$STAGE/opt/flex"
T=/build/tmp/flex-check.$$
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# GNU m4 from the depot built here, installed or not yet.
GM4=/build/pkg/gm4-1.4.21/opt/gm4/bin/m4
[ -x "$GM4" ] || GM4=/opt/gm4/bin/m4
if [ ! -x "$GM4" ]; then
  echo "REFUSE: no $GM4. Build recipes/gm4 first."
  exit 1
fi

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/stage/flex-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/flex-${VER}.tar.gz
cd "$SRC"

# 2.7.29 already starts the configured m4 by its full name. 2.6.4 searched
# PATH for a program of that base name, and m4-path.patch stopped that.
if grep 'break up \$PATH' src/main.c; then
  echo "main.c still searches PATH for m4"
  exit 1
fi
grep 'm4 = M4' src/main.c > /dev/null

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# bison, for the three tests of flex's suite that pair a scanner with a
# parser (recipes/flex/check.sh). configure takes them only when a program
# named "bison" is on PATH; without one the three are skipped. A bison that
# is staged and not installed has to be told where its skeletons and its m4
# are.
BW=/build/stage/flex-check-bin
BISON=/build/pkg/bison-3.8.2/opt/bison
mkdir -p "$BW"
if [ -x "$BISON/bin/bison" ]; then
  cat > "$BW/bison" << EOF
#!/usr/bin/sh
BISON_PKGDATADIR=$BISON/share/bison
M4=$BISON/libexec/gm4
export BISON_PKGDATADIR M4
exec $BISON/bin/bison "\$@"
EOF
  chmod 755 "$BW/bison"
  PATH="$BW:$PATH"
elif [ -x /opt/bison/bin/bison ]; then
  PATH="/opt/bison/bin:$PATH"
else
  echo "NOTE: no bison: the three bison tests of flex's suite will be skipped"
fi
# M4: configure wants a GNU m4 it can run now. The name the program keeps is
# set after it, below.
# --disable-shared: libfl, the library with flex's default main() and
# yywrap(), is an archive only.
CC="$CC" CXX="$CXX" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h" \
  LDFLAGS="-L$C99" LIBS="-L$C99 -lhpuxc99" M4="$GM4" \
  ./configure --prefix=/opt/flex --disable-nls --disable-shared
# flex's parser comes with the archive. A bison on PATH must not have
# written it again.
cp src/parse.c src/parse.c.shipped
[ "$(grep -c "^#define M4 \"$GM4\"\$" src/config.h)" = 1 ]
sed "s|^#define M4 \"$GM4\"\$|#define M4 \"/opt/flex/libexec/gm4\"|" src/config.h > src/config.h.new
mv src/config.h src/config.h.orig
mv src/config.h.new src/config.h
grep '^#define M4 "/opt/flex/libexec/gm4"$' src/config.h > /dev/null
# The build writes flex's own scanner with the flex it has just compiled
# (stage1flex), and /opt/flex/libexec/gm4 is not there yet: M4 names the m4.
M4="$GM4"
export M4
"$MAKE" -j1
cmp src/parse.c src/parse.c.shipped
"$MAKE" install DESTDIR="$STAGE"
mkdir -p "$P/libexec"
cp "$GM4" "$P/libexec/gm4"
chmod 755 "$P/libexec/gm4"
unset M4

# Smoke test from the staged tree. Nothing is installed, so the m4 the
# program has compiled in comes from the stage by the variable flex reads.
X="$P/bin/flex"
mkdir -p "$T"
cd "$T"
eq "$("$X" --version)" "flex $VER" "--version"
# 2.7.29 prints the name it was started with. The staged program is named
# by its full path; the installed one is /opt/flex/bin/flex.
eq "$("$X" --help | head -1)" "Usage: $X [OPTIONS] [FILE]..." "the first line of --help"
eq "$(strings -a "$X" | grep -c '^/opt/flex/libexec/gm4$')" "1" "the compiled-in m4"
eq "$(strings -a "$X" | grep -c '/build/pkg/')" "0" "the name of the m4 used for the build, left in the program"
eq "$("$P/libexec/gm4" --version | head -1)" "m4 (GNU M4) 1.4.21" "the m4 in the depot"
eq "$(ls "$P/bin" | tr '\n' ' ')" "flex flex++ " "programs in the depot"
[ -f "$P/lib/libfl.a" ]
[ -f "$P/include/FlexLexer.h" ]

# 0. Without M4 in the environment the program starts the m4 it has
# compiled in, and never the one on PATH. Before the depot is installed that
# m4 is not there, and flex says so; after, the scanner is written.
cat > wc.l << 'EOF'
%option noyywrap nounput noinput
%{
#include <stdio.h>
static long chars, words, lines;
%}
%%
\n		{ lines++; chars++; }
[^ \t\n]+	{ words++; chars += yyleng; }
.		{ chars++; }
%%
int main(void)
{
	yylex();
	printf("%ld %ld %ld\n", lines, words, chars);
	return 0;
}
EOF
rc=0
out=$(env -i PATH=/usr/bin "$X" -o own-m4.c wc.l 2>&1) || rc=$?
case "$out" in
*/usr/bin/m4*|*"bad option"*)
  echo "SMOKE FAIL: flex started the m4 on PATH: [$out]"
  exit 1
  ;;
esac
if [ -x /opt/flex/libexec/gm4 ]; then
  eq "$rc|$out" "0|" "flex with its installed m4"
else
  eq "$out" "flex: fatal internal error, exec of /opt/flex/libexec/gm4 failed" "flex without M4, before the depot is installed"
fi

M4="$P/libexec/gm4"
export M4

# 1. A word counter, with each way flex has of laying out its tables: the
# default, full tables (-Cf), the fast ones (-CF), both with aligned tables
# (a), compressed with equivalence classes and meta-equivalence (-Cem), and
# an eight-bit scanner (-8). PA-RISC faults on an unaligned load, so the
# table layouts are worth one run each. 3 lines, 5 words, 26 characters.
printf 'one two\nthree  four five\n\n' > wc.in
for opt in none -Cf -CF -Cfa -CFa -Cem -8; do
  o=$opt
  [ "$o" != none ] || o=
  "$X" $o -o wc.c wc.l
  "$CC" -O2 -Wall -o wc wc.c
  eq "$(./wc < wc.in)" "3 5 26" "the word counter, tables $opt"
done
# The scanner on standard output, and a header for it.
eq "$("$X" -t wc.l | grep -c '^int main(void)$')" "1" "the scanner flex -t writes to standard output"
"$X" --header-file=wc.h -o wc.c wc.l
grep 'yylex' wc.h > /dev/null

# 2. libfl: a scanner with no main() and no yywrap() of its own takes both
# from the archive. And the scanner flex wrote compiles with the older gcc.
cat > tag.l << 'EOF'
%%
[a-z]+	{ printf("<%s>", yytext); }
EOF
"$X" -o tag.c tag.l
"$CC" -O2 -o tag tag.c -L"$P/lib" -lfl
eq "$(echo 'ab 12 cd' | ./tag)" "<ab> 12 <cd>" "a scanner linked with libfl"
if [ -x /usr/local/pa20_32/bin/gcc ]; then
  /usr/local/pa20_32/bin/gcc -O2 -o tag461 tag.c -L"$P/lib" -lfl
  eq "$(echo 'ab 12 cd' | ./tag461)" "<ab> 12 <cd>" "the same scanner compiled by gcc 4.6.1"
fi

# 3. Start conditions, line numbers, yymore(), yyless() and unput(): a
# scanner for a little language with comments and strings.
cat > lang.l << 'EOF'
%option noyywrap noinput yylineno
%x COMMENT STR
%{
#include <stdio.h>
#include <string.h>
static int depth;
%}
%%
"/*"			{ depth = 1; BEGIN(COMMENT); }
<COMMENT>"/*"		{ depth++; }
<COMMENT>"*/"		{ if (--depth == 0) BEGIN(INITIAL); }
<COMMENT>.|\n		{ }
<COMMENT><<EOF>>	{ printf("%d: comment not closed\n", yylineno); return 1; }
\"			{ BEGIN(STR); yymore(); }
<STR>[^"\n\\]+		{ yymore(); }
<STR>\\.		{ yymore(); }
<STR>\"			{ printf("%d: string %s\n", yylineno, yytext); BEGIN(INITIAL); }
<STR>\n			{ printf("%d: string not closed\n", yylineno - 1); BEGIN(INITIAL); }
[0-9]+"."/[^0-9]	{ yyless(yyleng - 1); printf("%d: int %s\n", yylineno, yytext); }
[0-9]+("."[0-9]+)?	{ printf("%d: num %s\n", yylineno, yytext); }
"twice"			{ unput('x'); unput('x'); }
[a-zA-Z_][a-zA-Z0-9_]*	{ printf("%d: id %s\n", yylineno, yytext); }
[ \t\n]+		{ }
.			{ printf("%d: char %s\n", yylineno, yytext); }
%%
int main(void)
{
	return yylex();
}
EOF
cat > lang.in << 'EOF'
alpha 42 3.25 /* one /* nested */
still comment */ beta
"a \"quoted\" string" 7.x
twice "open
gamma /* never closed
EOF
"$X" -o lang.c lang.l
"$CC" -O2 -o lang lang.c
rc=0
./lang < lang.in > lang.out || rc=$?
eq "$rc" "1" "the exit status of the language scanner at the comment that is not closed"
eq "$(tr '\n' '|' < lang.out)" '1: id alpha|1: num 42|1: num 3.25|2: id beta|3: string "a \"quoted\" string"|3: int 7|3: char .|3: id x|4: id xx|4: string not closed|5: id gamma|6: comment not closed|' "the tokens of the language scanner"

# 4. A reentrant scanner with a prefix and its own state: two of them run
# side by side, each over its own text.
cat > re.l << 'EOF'
%option reentrant noyywrap nounput noinput prefix="num"
%option extra-type="long *"
%%
[0-9]+	{ *yyextra += atol(yytext); }
.|\n	{ }
%%
#include <stdio.h>
int main(void)
{
	yyscan_t a, b;
	long sa = 0, sb = 0;
	YY_BUFFER_STATE ba, bb;

	numlex_init_extra(&sa, &a);
	numlex_init_extra(&sb, &b);
	ba = num_scan_string("1 2 3 40", a);
	bb = num_scan_string("1000 x 24", b);
	numlex(a);
	numlex(b);
	num_delete_buffer(ba, a);
	num_delete_buffer(bb, b);
	numlex_destroy(a);
	numlex_destroy(b);
	printf("%ld %ld\n", sa, sb);
	return 0;
}
EOF
"$X" -o re.c re.l
"$CC" -O2 -o re re.c
eq "$(./re)" "46 1024" "two reentrant scanners"

# 5. A C++ scanner, with FlexLexer.h from the depot.
cat > cxx.l << 'EOF'
%option c++ noyywrap
%{
#include <iostream>
static int n;
%}
%%
[0-9]+	{ n++; }
.|\n	{ }
%%
int main()
{
	yyFlexLexer lexer;
	lexer.yylex();
	std::cout << n << " numbers" << std::endl;
	return 0;
}
EOF
"$X" -o cxx.cc cxx.l
"$CXX" -O2 -I"$P/include" -o cxx cxx.cc
eq "$(echo 'a 12 b 345 c 6' | ./cxx)" "3 numbers" "a C++ scanner"
# flex++ is flex -+: it writes a C++ scanner from a file that does not ask
# for one, where flex writes C.
"$P/bin/flex++" -t tag.l | grep 'yyFlexLexer::yylex' > /dev/null
# 2.7.29 names yyFlexLexer in a comment of the C scanner. The C++ method
# is written only by flex++.
eq "$("$X" -t tag.l | grep -c 'int yyFlexLexer::yylex')" "0" "a C++ method in the scanner flex writes for the same file"

# 6. What flex says about input it cannot use.
printf '%%option bogus\n%%%%\n' > bad.l
rc=0
out=$("$X" -o bad.c bad.l 2>&1) || rc=$?
eq "$rc|$out" "1|bad.l:1: unrecognized %option: bogus" "an option flex does not have"
rc=0
out=$("$X" -o none.c "$T/no-such-file.l" 2>&1) || rc=$?
# 2.7.29 names the program by the path it was started with, and adds the
# system's reason.
eq "$rc|$out" "1|$X: can't open $T/no-such-file.l: No such file or directory" "an input file that is not there"
[ ! -f bad.c ] || rm -f "${T:?}/bad.c"

# The manual through the pipeline HP's man uses.
tbl -TX "$P/share/man/man1/flex.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in flex.1"
grep -i 'flex - ' man.txt > /dev/null

for f in wc.l wc.in wc.c wc.h wc own-m4.c tag.l tag.c tag tag461 lang.l lang.in lang.c lang lang.out \
  re.l re.c re cxx.l cxx.cc cxx bad.l man.err man.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"
unset M4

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

cp /sd/xfer/recipes/flex.psf "$PSF"
for cs in flex.configure flex.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/flex-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/flex-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/flex-build.status
trap - EXIT
