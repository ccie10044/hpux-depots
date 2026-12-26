#!/bin/sh
# Build PCRE2 10.50: the libraries libpcre2-8.a, libpcre2-16.a, libpcre2-32.a
# and libpcre2-posix.a with their headers, and the programs pcre2grep,
# pcre2test and pcre2-config. Static only: a program linked with one of the
# libraries loads nothing of this depot at run time.
#
# What is left out, and why:
# - The just-in-time compiler. sljit has no PA-RISC back end.
# - Programs started from a pattern. pcre2grep can run a program named in a
#   callout string, (?C"/path/to/program|argument"). It is compiled without
#   that (--disable-pcre2grep-callout-fork), so a pattern stays a pattern;
#   a callout string that only echoes text still works.
# - The .la files of libtool, which a static library has no use for.
# - The HTML copy of the manual. The man pages are installed.
# - Reading .gz and .bz2 files in pcre2grep.
#
# What 11.11 needed:
# - --disable-percent-zt. pcre2test and pcre2grep print sizes with %zu and
#   %td when the compiler says C99, and the libc printf knows neither: it
#   prints "zu" and skips the argument. With the switch they use %lu and
#   %ld. This is the package's own answer, so tools/hpuxc99.c is not linked
#   in: regerror() in libpcre2-posix.a calls snprintf(), and with the
#   printf library forced in, every program linked with that archive would
#   have needed it too. tools/depot-printf.sh looks at the programs at the
#   end.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/pcre2-build.status' EXIT
VER=10.50
DATE=2026-12-14
SRC=/build/src/pcre2-${VER}
STAGE=/build/pkg/pcre2-${VER}
DEPOT=/build/depots/pcre2-${VER}
PSF=/build/src/pcre2.psf
P="$STAGE/opt/pcre2"
T=/build/tmp/pcre2-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar
PERL=/opt/perl/bin/perl

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
ulimit -c 0

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# What the build needs is asked for before it starts.
for f in "$CC" "$GTAR" "$PERL" /opt/gmake/bin/make; do
  [ -x "$f" ] || { echo "REFUSE: $f is missing."; exit 1; }
done
for f in /sd/xfer/src/pcre2-${VER}.tar.gz /sd/xfer/recipes/pcre2.psf \
    /sd/xfer/recipes/pcre2.configure /sd/xfer/recipes/pcre2.unconfigure \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-printf.sh; do
  [ -f "$f" ] || { echo "REFUSE: $f is not staged."; exit 1; }
done

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/pcre2-${VER}.tar.gz
cd "$SRC"

CC="$CC" CFLAGS="-O2" \
  ./configure --prefix=/opt/pcre2 --disable-shared --enable-static \
  --enable-pcre2-16 --enable-pcre2-32 --disable-jit --disable-percent-zt \
  --disable-pcre2grep-callout-fork > configure.out 2>&1 || { tail -n 30 configure.out; exit 1; }
for d in DISABLE_PERCENT_ZT SUPPORT_UNICODE SUPPORT_PCRE2_8 SUPPORT_PCRE2_16 SUPPORT_PCRE2_32; do
  grep "^#define $d" src/config.h > /dev/null || { echo "src/config.h does not define $d"; exit 1; }
done
eq "$(grep -c '^#define SUPPORT_JIT' src/config.h)" "0" "lines of config.h that turn the JIT on"
eq "$(grep -c '^#define SUPPORT_PCRE2GREP_CALLOUT_FORK' src/config.h)" "0" "lines of config.h that let a pattern start a program"
echo "== make: $(date)"
/opt/gmake/bin/make -j1 > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
# No call may be left to a function the compiler had no declaration for.
eq "$(grep -c 'implicit declaration' make.out)" "0" "functions used without a declaration"
# The programs, the libraries, the headers, the .pc files and the man
# pages; not the HTML manual.
/opt/gmake/bin/make DESTDIR="$STAGE" install-libLTLIBRARIES install-binPROGRAMS \
  install-binSCRIPTS install-includeHEADERS install-nodist_includeHEADERS \
  install-pkgconfigDATA install-man1 install-man3 > install.out 2>&1 || { tail -n 30 install.out; exit 1; }
for f in libpcre2-8.la libpcre2-16.la libpcre2-32.la libpcre2-posix.la; do
  rm -f "${P:?}/lib/$f"
done
mkdir -p "$P/share/doc/pcre2"
cp LICENCE.md AUTHORS.md NEWS README.md ChangeLog "$P/share/doc/pcre2/"
chmod 644 "$P"/share/doc/pcre2/*
for f in libpcre2-8.a libpcre2-16.a libpcre2-32.a libpcre2-posix.a; do
  [ -f "$P/lib/$f" ] || { echo "the install step left no $P/lib/$f"; exit 1; }
done
# The manual pages were made by Asciidoctor, and HP's nroff prints the title
# line of such a page and nothing else: tools/man-hpux.pl has the reasons
# (a macro defined with a name of three characters, special characters and
# font names nroff does not know). Every page goes through it.
n=0
for f in "$P"/share/man/man1/*.1 "$P"/share/man/man3/*.3; do
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$f" > "$f.hpux" || { echo "tools/man-hpux.pl refused $f"; exit 1; }
  mv "$f.hpux" "$f"
  n=$((n + 1))
done
eq "$n" "109" "manual pages in the stage"
echo "== smoke test: $(date)"
# Nothing that is installed may name the build tree.
eq "$(cat "$P/bin/pcre2-config" "$P"/lib/pkgconfig/*.pc | grep -c '/build/')" "0" "lines of pcre2-config and the .pc files that name /build"

# Smoke test from the staged tree. The expected answers follow from the
# patterns; the spans and counts of the library checks were also computed on
# another host with a second implementation (Python's re module).
G="$P/bin/pcre2grep"
X="$P/bin/pcre2test"
mkdir -p "$T"
cd "$T"
eq "$("$G" -V 2>&1 | grep -c "^pcre2grep version $VER $DATE")" "1" "pcre2grep -V"
eq "$("$X" --version 2>&1 | grep -c "PCRE2 version $VER $DATE")" "1" "pcre2test --version"
for x in "$G" "$X"; do
  eq "$(/usr/ccs/bin/odump -sllibloadlist "$x" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list of $x"
done
eq "$("$X" -C unicode)" "1" "pcre2test -C unicode"
eq "$("$X" -C jit)" "0" "pcre2test -C jit"
eq "$("$X" -C pcre2-16)" "1" "pcre2test -C pcre2-16"
eq "$("$X" -C pcre2-32)" "1" "pcre2test -C pcre2-32"
eq "$("$X" -C linksize)" "2" "pcre2test -C linksize"
eq "$("$X" -C newline)" "LF" "pcre2test -C newline"

# pcre2grep over eight lines.
cat > t.txt << 'EOF'
alpha 123
Beta 4567
gamma
192.0.2.17 host-a
198.51.100.200 host-b
2001:db8::1 host-c
foo bar foo
The quick brown fox
EOF
eq "$("$G" -c '^\w+ \d+$' t.txt)" "2" "-c, lines that are a word and a number"
eq "$("$G" -o '\b\d{1,3}(?:\.\d{1,3}){3}\b' t.txt | tr '\n' '|')" "192.0.2.17|198.51.100.200|" "-o, the two IPv4 addresses"
eq "$("$G" -n -i '^beta' t.txt)" "2:Beta 4567" "-n -i"
eq "$("$G" -o '\b(\w+) bar \1\b' t.txt)" "foo bar foo" "a back reference"
eq "$("$G" -o '(?<=host-)[a-c]' t.txt | tr '\n' '|')" "a|b|c|" "a lookbehind"
eq "$("$G" -o1 '^(\w+) quick' t.txt)" "The" "-o1, the first group"
eq "$("$G" -v -c 'host' t.txt)" "5" "-v -c"
eq "$("$G" -M -c 'gamma\n192' t.txt)" "1" "-M, a match across two lines"
rc=0
"$G" 'nothing-here' t.txt > /dev/null 2>&1 || rc=$?
eq "$rc" "1" "exit status with no match"
rc=0
"$G" '(' t.txt > /dev/null 2>&1 || rc=$?
eq "$rc" "2" "exit status for a pattern that does not compile"
mkdir d
cp t.txt d/t.txt
eq "$("$G" -r -l 'gamma' d)" "d/t.txt" "-r -l through a directory"
# UTF-8: with -u the dot is one character, without it one byte.
printf 'caf\303\251 na\303\257ve\n' > u.txt
eq "$("$G" -u -o 'caf.' u.txt | wc -c | tr -d ' ')" "6" "bytes of -u -o 'caf.'"
eq "$("$G" -o 'caf.' u.txt | wc -c | tr -d ' ')" "5" "bytes of -o 'caf.' without -u"
eq "$("$G" -u -o '\p{L}+' u.txt | wc -l | tr -d ' ')" "2" "words of letters with -u"
# A callout string that names a program must not start it.
"$G" 'gamma(?C"/usr/bin/touch|started")' t.txt > callout.out 2>&1 || true
if [ -f started ]; then
  echo "SMOKE FAIL: pcre2grep started the program of a callout string"
  exit 1
fi

# pcre2test with each library: one pattern, a subject that matches and one
# that does not; then a pattern with Unicode properties.
cat > p.in << 'EOF'
/(?<year>\d{4})-(?<mon>\d\d)/
    on 2026-12-24
    never
EOF
for w in 8 16 32; do
  "$X" -q -$w p.in p.out
  eq "$(grep -E '^ ?[0-9]+: |^No match' p.out | tr '\n' '|')" " 0: 2026-12| 1: 2026| 2: 12|No match|" "pcre2test -$w, one pattern and two subjects"
done
cat > q.in << 'EOF'
/\p{Lu}\p{Ll}+/utf
    une \x{c9}cole
EOF
"$X" -q q.in q.out
eq "$(grep -E '^ ?[0-9]+: ' q.out)" ' 0: \x{c9}cole' "pcre2test, an upper-case letter above U+007F"

# A program linked with each library.
cat > l8.c << 'EOF'
#define PCRE2_CODE_UNIT_WIDTH 8
#include <pcre2.h>
#include <stdio.h>
#include <string.h>
int main(void)
{
  const char *s = "route 192.0.2.17/24 via 198.51.100.1";
  PCRE2_UCHAR buf[64];
  PCRE2_SIZE len = sizeof buf, off, *ov;
  pcre2_code *re;
  pcre2_match_data *md;
  int err, rc;
  re = pcre2_compile((PCRE2_SPTR)"(?<net>\\d+\\.\\d+\\.\\d+)\\.(?<host>\\d+)(?=/24)",
    PCRE2_ZERO_TERMINATED, 0, &err, &off, NULL);
  if (re == NULL) { printf("compile failed %d\n", err); return 1; }
  md = pcre2_match_data_create_from_pattern(re, NULL);
  rc = pcre2_match(re, (PCRE2_SPTR)s, strlen(s), 0, 0, md, NULL);
  if (rc < 0) { printf("no match %d\n", rc); return 1; }
  ov = pcre2_get_ovector_pointer(md);
  if (pcre2_substring_copy_byname(md, (PCRE2_SPTR)"host", buf, &len) != 0) { printf("no group\n"); return 1; }
  printf("rc %d span %lu %lu host %s", rc, (unsigned long)ov[0], (unsigned long)ov[1], (char *)buf);
  re = pcre2_compile((PCRE2_SPTR)"o", PCRE2_ZERO_TERMINATED, 0, &err, &off, NULL);
  len = sizeof buf;
  rc = pcre2_substitute(re, (PCRE2_SPTR)"foo boo", PCRE2_ZERO_TERMINATED, 0,
    PCRE2_SUBSTITUTE_GLOBAL, NULL, NULL, (PCRE2_SPTR)"0", PCRE2_ZERO_TERMINATED, buf, &len);
  printf(" substitute %d %s\n", rc, (char *)buf);
  return 0;
}
EOF
"$CC" -O2 -I"$P/include" -o l8 l8.c "$P/lib/libpcre2-8.a"
eq "$(./l8)" "rc 3 span 6 16 host 17 substitute 4 f00 b00" "a program linked with libpcre2-8.a"
cat > l16.c << 'EOF'
#define PCRE2_CODE_UNIT_WIDTH 16
#include <pcre2.h>
#include <stdio.h>
static void widen(PCRE2_UCHAR16 *d, const char *s)
{
  while ((*d++ = (unsigned char)*s++) != 0)
    ;
}
int main(void)
{
  /* "caf", U+00E9, a space and U+1F433 as a surrogate pair */
  PCRE2_UCHAR16 sub[] = { 'c', 'a', 'f', 0x00E9, ' ', 0xD83D, 0xDC33, 0 };
  PCRE2_UCHAR16 pat[16], dot[4];
  PCRE2_SIZE off, *ov;
  pcre2_code *re;
  pcre2_match_data *md;
  int err;
  widen(pat, "\\p{L}+");
  widen(dot, ".");
  re = pcre2_compile(pat, PCRE2_ZERO_TERMINATED, PCRE2_UTF | PCRE2_UCP, &err, &off, NULL);
  if (re == NULL) { printf("compile failed %d\n", err); return 1; }
  md = pcre2_match_data_create_from_pattern(re, NULL);
  if (pcre2_match(re, sub, 7, 0, 0, md, NULL) < 0) { printf("no match\n"); return 1; }
  ov = pcre2_get_ovector_pointer(md);
  printf("letters %lu %lu", (unsigned long)ov[0], (unsigned long)ov[1]);
  re = pcre2_compile(dot, PCRE2_ZERO_TERMINATED, PCRE2_UTF, &err, &off, NULL);
  if (re == NULL) { printf(" compile failed %d\n", err); return 1; }
  md = pcre2_match_data_create_from_pattern(re, NULL);
  if (pcre2_match(re, sub, 7, 5, 0, md, NULL) < 0) { printf(" no match\n"); return 1; }
  ov = pcre2_get_ovector_pointer(md);
  printf(" pair %lu %lu\n", (unsigned long)ov[0], (unsigned long)ov[1]);
  return 0;
}
EOF
"$CC" -O2 -I"$P/include" -o l16 l16.c "$P/lib/libpcre2-16.a"
eq "$(./l16)" "letters 0 4 pair 5 7" "a program linked with libpcre2-16.a"
cat > l32.c << 'EOF'
#define PCRE2_CODE_UNIT_WIDTH 32
#include <pcre2.h>
#include <stdio.h>
int main(void)
{
  PCRE2_UCHAR32 sub[] = { 0x1F433, 'x', 0 };
  PCRE2_UCHAR32 dot[] = { '.', 0 };
  PCRE2_SIZE off, *ov;
  pcre2_code *re;
  pcre2_match_data *md;
  int err;
  re = pcre2_compile(dot, PCRE2_ZERO_TERMINATED, PCRE2_UTF, &err, &off, NULL);
  if (re == NULL) { printf("compile failed %d\n", err); return 1; }
  md = pcre2_match_data_create_from_pattern(re, NULL);
  if (pcre2_match(re, sub, 2, 0, 0, md, NULL) < 0) { printf("no match\n"); return 1; }
  ov = pcre2_get_ovector_pointer(md);
  printf("one %lu %lu\n", (unsigned long)ov[0], (unsigned long)ov[1]);
  return 0;
}
EOF
"$CC" -O2 -I"$P/include" -o l32 l32.c "$P/lib/libpcre2-32.a"
eq "$(./l32)" "one 0 1" "a program linked with libpcre2-32.a"
cat > lp.c << 'EOF'
#include <pcre2posix.h>
#include <stdio.h>
int main(void)
{
  regex_t re;
  regmatch_t m[2];
  if (regcomp(&re, "b(a+)r", 0) != 0) { printf("regcomp failed\n"); return 1; }
  if (regexec(&re, "foo baar", 2, m, 0) != 0) { printf("no match\n"); return 1; }
  printf("posix %d %d %d %d\n", (int)m[0].rm_so, (int)m[0].rm_eo, (int)m[1].rm_so, (int)m[1].rm_eo);
  regfree(&re);
  return 0;
}
EOF
"$CC" -O2 -I"$P/include" -o lp lp.c "$P/lib/libpcre2-posix.a" "$P/lib/libpcre2-8.a"
eq "$(./lp)" "posix 4 8 5 7" "a program linked with libpcre2-posix.a"

# pcre2-config answers with the installed paths.
eq "$(sh "$P/bin/pcre2-config" --version)" "$VER" "pcre2-config --version"
eq "$(sh "$P/bin/pcre2-config" --libs8)" "-L/opt/pcre2/lib -lpcre2-8" "pcre2-config --libs8"
case "$(sh "$P/bin/pcre2-config" --cflags)" in
  -I/opt/pcre2/include*) ;;
  *) echo "SMOKE FAIL: pcre2-config --cflags: [$(sh "$P/bin/pcre2-config" --cflags)]"; exit 1 ;;
esac

# Every manual page through the pipeline HP's man uses. A page whose text
# nroff lost does not reach its last section heading, so that heading is
# looked for in what comes out.
n=0
for f in "$P"/share/man/man1/*.1 "$P"/share/man/man3/*.3; do
  last=$(grep '^\.SH ' "$f" | tail -n 1 | sed -e 's/^\.SH //' -e 's/"//g' -e 's/\\-/-/g' -e 's/\\f.//g')
  [ -n "$last" ] || { echo "SMOKE FAIL: $f has no section heading"; exit 1; }
  tbl -TX "$f" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  if [ -s man.err ]; then
    head -n 20 man.err
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $f"
    exit 1
  fi
  grep "^ *$last *\$" man.txt > /dev/null || { echo "SMOKE FAIL: the formatted $f does not reach its last heading [$last]"; exit 1; }
  n=$((n + 1))
done
eq "$n" "109" "manual pages that format to their last heading"
# pcre2grep.1 once more, for three lines whose backslashes, quotes and
# dashes are special characters in the source of the page.
tbl -TX "$P/share/man/man1/pcre2grep.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
"$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted pcre2grep.1 does not say [$w]\n" }' \
  'PCRE2 now forbids the use of \K in lookarounds by default' \
  "pcre2grep -M 'regular\\s+expression' <file>" \
  "pcre2grep -N CRLF 'some pattern' <file>" < man.txt

rm -f "${T:?}/d/t.txt"
rmdir "$T/d"
for f in t.txt u.txt callout.out p.in p.out q.in q.out l8.c l8 l16.c l16 l32.c l32 lp.c lp man.err man.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# No program may hold a format the libc printf cannot print, and no pread or
# pwrite with a 64-bit offset may be left in the depot (configure turns
# large files on).
sh /sd/xfer/tools/depot-printf.sh "$P"
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/pcre2.psf "$PSF"
for cs in pcre2.configure pcre2.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/pcre2-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/pcre2-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/pcre2-build.status
trap - EXIT
