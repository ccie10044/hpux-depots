#!/bin/sh
# Build GNU coreutils 9.13. HP-UX 11.11 has no seq, timeout, sha256sum, realpath or stat, HP mktemp ignores its template, HP date has no %s, and HP ls, df, du, sort, tail and cp lack the GNU options.
# Every program gets a g in front (gls, gdate, ginstall): /usr/bin stays HP's.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/coreutils-build.status' EXIT
VER=9.13
SRC=/build/src/coreutils-${VER}
STAGE=/build/pkg/coreutils-${VER}
DEPOT=/build/depots/coreutils-${VER}
PSF=/build/src/coreutils.psf
P="$STAGE/opt/coreutils"
T=/build/tmp/coreutils-check.$$
# GCC 9.5.0 from recipes/gcc95. gcc 4.6.1 miscompiles the GNU regex code at
# -O2 on this target: a pattern with a group fails with "Unmatched ( or \(".
# csplit, expr, nl, ptx and tac compile that code.
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# perl is on the path because the man pages are made with it, from what each
# built program prints for --help.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# man/help2man needs perl 5.8, and the pages are made last, after all the
# compiling. HP's own perl in /opt/perl is 5.6.1; the perl depot replaces it.
perl -e 'require 5.008'
# The 11.11 printf does not know the C99 length modifiers this package prints
# with: "%jd" comes out as "jd". gnulib replaces printf, sprintf, snprintf and
# vfprintf in this package with its own (the printf-posix modules), and its
# configure tests have to meet the libc functions to decide that, so
# hpuxc99.h is not force-included here. gnulib leaves fprintf, vprintf,
# vsprintf and vsnprintf to libc, and csplit, dd, rm and sort print "%jd" and
# "%ju" with fprintf: those four names go to tools/hpuxc99.c by -D.
C99=/build/stage/coreutils-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# The source comes as .tar.xz only; xz is the one from the xz depot.
/usr/local/bin/xz -dc /sd/xfer/src/coreutils-${VER}.tar.xz | "$GTAR" -C /build/src -xf -
cd "$SRC"
# 11.11 has no lutimes and no utimensat, so the times of a symbolic link
# cannot be set. cp -a, cp -p and mv to another file system called that a
# failure for each link they copied: "preserving times for ...", exit 1.
/usr/bin/patch -p0 src/copy.c < /sd/xfer/recipes/coreutils-symlink-time.patch
grep "HP-UX 11.11 has no lutimes" src/copy.c > /dev/null
# 11.11 has no O_NOFOLLOW, and ln -n relies on it: "ln -sfn new link", with
# link naming a directory, made link/new and left the link as it was.
/usr/bin/patch -p0 src/ln.c < /sd/xfer/recipes/coreutils-ln-no-dereference.patch
grep "HP-UX 11.11 has no O_NOFOLLOW" src/ln.c > /dev/null
# The libc iconv() turns a character the locale's code set does not have into
# a SUB byte (0x1a) and reports one inexact conversion. gnulib's unicodeio.c
# knows the '?' and the '*' other systems write there, and not this one, so
# printf '\u2022' would write a SUB in the C locale (roman8 here) where it
# has an escape to write (recipes/bison, where the same file is patched).
/usr/bin/patch -p0 < /sd/xfer/recipes/coreutils-unicodeio-hpux.patch
[ ! -f lib/unicodeio.c.rej ]
grep "HP-UX 11.11 iconv() inserts a SUB" lib/unicodeio.c > /dev/null
# gnulib names "vxfs" among the file systems of other hosts. On HP-UX it is
# the local one, and "gdf -l" showed /stand (hfs) and none of the others.
[ "$(grep -c '^ *|| streq (fs_type, "vxfs")$' lib/filesystem-remote.c)" = 1 ]
perl -ni -e 'print unless /^ *\|\| streq \(fs_type, "vxfs"\)$/' lib/filesystem-remote.c
[ "$(grep -c vxfs lib/filesystem-remote.c || true)" = 0 ]

# FORCE_UNSAFE_CONFIGURE: configure stops when root runs it, because its mknod
# test cannot tell anything as root (m4/mknod.m4). With the variable set it
# takes mknod as not working, and the package's wrapper calls mkfifo for a
# FIFO and the libc mknod for the rest.
# -fno-printf-return-value: GCC 7 and later work out what a printf call
# returns at compile time, and configure's tests of the libc printf would get
# the compiler's answer. gl_cv_func_snprintf_retval_c99=no is the truth about
# the libc snprintf, which returns -1 when the output does not fit.
# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
# gl_cv_func_fnmatch_gnu=no: the libc fnmatch is wrong outside the C locale
# (tools/depot-fnmatch.sh). ls --hide and --ignore and dircolors match with it.
# -Diconv=hpux_iconv: printf '\u00e9' resets a converter with a null input
# pointer, and the libc iconv ends the program there (tools/depot-iconv.sh).
# --with-openssl=no --without-libgmp: the sums, expr and factor use the code
# in the package, whatever is installed on the day of the build.
# utils_cv_stdbuf_supported=no: stdbuf is not built. It works by preloading a
# shared library of its own into another program.
FORCE_UNSAFE_CONFIGURE=1 CC="$CC" CFLAGS="-O2 -fno-printf-return-value" \
  CPPFLAGS="-Dfprintf=hpux_fprintf -Dvprintf=hpux_vprintf -Dvsprintf=hpux_vsprintf -Dvsnprintf=hpux_vsnprintf -Diconv=hpux_iconv -D_LARGEFILE_SOURCE -D_PSTAT64" \
  LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/coreutils --program-prefix=g --disable-nls \
  --without-selinux --disable-year2038 --with-openssl=no --without-libgmp \
  gl_cv_func_snprintf_retval_c99=no gl_cv_func_fnmatch_gnu=no \
  utils_cv_stdbuf_supported=no
if grep '^#define HAVE_SNPRINTF_RETVAL_C99' lib/config.h; then
  echo "configure still takes the libc snprintf for a C99 one"
  exit 1
fi
# The build is only right if configure decided to replace these.
for v in REPLACE_PRINTF REPLACE_SPRINTF REPLACE_SNPRINTF REPLACE_VFPRINTF REPLACE_FNMATCH; do
  if ! grep "^$v = 1\$" Makefile > /dev/null; then
    echo "configure left $v unset: the package would call the libc function"
    exit 1
  fi
done
# For the log: what the tests found in the libc printf.
grep -E "^gl_cv_func_(printf|snprintf|sprintf|vsnprintf)_[a-z0-9_]*=" config.log || true
# SUBDIRS=. leaves out gnulib-tests, whose test library and benchmark programs
# plain "make" would compile, and po, which --disable-nls empties. The
# package's own check-root target does the same.
"$MAKE" -j1 SUBDIRS=.
"$MAKE" install SUBDIRS=. DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
bad() {
  echo "SMOKE FAIL: $1"
  exit 1
}
# Smoke test from the staged tree. gdd is the one program it does not start.
X="$P/bin"
"$X/gls" --version | head -1
# Every staged program has its line in the SD configure script, so that none
# is installed without its link in /usr/local/bin.
for f in "$X"/*; do
  b=$(basename "$f")
  grep -F "\"/usr/local/bin/$b\"" /sd/xfer/recipes/coreutils.configure > /dev/null ||
    bad "coreutils.configure has no line for $b"
done
# These nine are built only when configure's tests of the system allow it.
for b in gchroot gdf ghostid gnice gpinky gstty gtimeout gusers gwho; do
  [ -x "$X/$b" ] || echo "NOTE: $b was not built"
done
mkdir -p "$T/tree/sub" "$T/dir" "$T/v1" "$T/v2"
"$X/gprintf" 'abc' > "$T/abc"
# A character the C locale's code set does not have: no SUB byte comes out.
LC_ALL=C "$X/gprintf" '\u2022' > "$T/u2022" 2> /dev/null || true
echo "NOTE: printf '\\u2022' in the C locale writes [$(cat "$T/u2022")]"
tr -d '\032' < "$T/u2022" > "$T/u2022.nosub"
cmp "$T/u2022" "$T/u2022.nosub"
# In a UTF-8 locale it is the character's three bytes.
LC_ALL=en_US.utf8 "$X/gprintf" '\u2022' > "$T/u2022"
printf '\342\200\242' > "$T/u2022.want"
cmp "$T/u2022" "$T/u2022.want"
rm -f "${T:?}/u2022" "${T:?}/u2022.nosub" "${T:?}/u2022.want"
"$X/gseq" 1 1000 > "$T/seq"

# seq prints through long double.
eq "$("$X/gseq" 1 5 | "$X/gtr" '\n' ' ')" "1 2 3 4 5 " "seq"
eq "$("$X/gseq" -w 8 10 | "$X/gtr" '\n' ' ')" "08 09 10 " "seq -w"
eq "$("$X/gseq" 0.5 0.5 1.5 | "$X/gtr" '\n' ' ')" "0.5 1.0 1.5 " "seq with fractions"

# date +%s, and the same second back through -d @N.
now=$("$X/gdate" +%s)
case "$now" in
  ""|*[!0-9]*) bad "date +%s printed [$now]" ;;
esac
eq "$("$X/gdate" -d "@$now" +%s)" "$now" "date -d @N"
eq "$("$X/gdate" -u -d @86400 +%Y-%m-%dT%H:%M:%S)" "1970-01-02T00:00:00" "date -u -d @86400"
eq "$("$X/gdate" -u -d '2020-02-02 02:02:02 UTC' +%s)" "1580608922" "date reads a date"

# The sums of "abc" are the ones printed in FIPS 180, RFC 1321 and RFC 7693.
# The 3893 bytes of "seq 1 1000" take the CRC code through its loop of eight
# bytes a step, which is written for each byte order; this CPU is big-endian.
eq "$("$X/gsha256sum" < "$T/abc")" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  -" "sha256sum"
eq "$("$X/gsha256sum" < "$T/seq")" "67d4ff71d43921d5739f387da09746f405e425b07d727e4c69d029461d1f051f  -" "sha256sum of 3893 bytes"
eq "$(cd "$T" && "$X/gsha256sum" abc > abc.sum && "$X/gsha256sum" -c abc.sum)" "abc: OK" "sha256sum -c"
eq "$("$X/gmd5sum" < "$T/abc")" "900150983cd24fb0d6963f7d28e17f72  -" "md5sum"
eq "$("$X/gsha1sum" < "$T/abc")" "a9993e364706816aba3e25717850c26c9cd0d89d  -" "sha1sum"
eq "$("$X/gsha512sum" < "$T/abc")" "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f  -" "sha512sum"
eq "$("$X/gb2sum" < "$T/abc")" "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923  -" "b2sum"
eq "$("$X/gcksum" < "$T/seq")" "1830648734 3893" "cksum"
eq "$("$X/gcksum" -a crc32b < "$T/seq")" "2378454621 3893" "cksum -a crc32b"

eq "$("$X/gprintf" '2G\n512\n10K\n1M\n' | "$X/gsort" -h | "$X/gtr" '\n' ' ')" "512 10K 1M 2G " "sort -h"
eq "$("$X/gprintf" 'v1.10\nv1.2\nv1.9\n' | "$X/gsort" -V | "$X/gtr" '\n' ' ')" "v1.2 v1.9 v1.10 " "sort -V"
# sort -c prints the line number with "%ju" and csplit the sizes with "%jd",
# both through fprintf: the calls that go to hpuxc99.c.
rc=0
out=$("$X/gprintf" 'b\na\n' | "$X/gsort" -c 2>&1) || rc=$?
case "$rc $out" in
  "1 "*": -:2: disorder: a") ;;
  *) bad "sort -c: got [$rc $out]" ;;
esac
eq "$("$X/gprintf" 'a\nb\nc\n' | "$X/gcsplit" -f "$T/cs" - 2 | "$X/gtr" '\n' ' ')" "2 4 " "csplit sizes"

# With LS_COLORS empty, ls colors only for a TERM it knows; name the color.
out=$(LS_COLORS='di=01;34' "$X/gls" --color=always -d "$T/dir" | "$X/gtr" -d '\033')
case "$out" in
  *"[01;34m$T/dir["*) ;;
  *) bad "ls --color=always: got [$out]" ;;
esac
set -- $("$X/gls" -ln "$T/seq")
eq "$5" "3893" "ls -l size column"
# The name in front of a message comes from pstat_getproc.
rc=0
out=$("$X/gls" "$T/missing" 2>&1) || rc=$?
case "$rc $out" in
  "2 gls: cannot access "*) ;;
  *) bad "ls of a missing file: got [$rc $out]" ;;
esac

# df reads /etc/mnttab and asks statvfs. du walks the staged tree, which is
# on /build; all of /build holds the GCC trees and would take minutes.
set -- $("$X/gdf" -P -k /build | "$X/gtail" -n 1)
case "$# $2 $6" in
  "6 "[1-9]*" /"*) ;;
  *) bad "df -P -k /build: got [$*]" ;;
esac
echo "df -P -k /build: $*"
# -l leaves out the file systems of other hosts and no local one.
"$X/gdf" -l --output=fstype,source > "$T/df-l.txt"
eq "$("$X/gtail" -n +2 "$T/df-l.txt" | grep -c "^vxfs")" \
  "$(awk '$3 == "vxfs" { n++ } END { print n + 0 }' /etc/mnttab)" "the vxfs file systems df -l shows"
eq "$(grep -c "^nfs" "$T/df-l.txt" || true)" "0" "the NFS file systems df -l shows"
rm -f "${T:?}/df-l.txt"
echo "file system type of /build: $("$X/gstat" -f -c %T /build)"
eq "$("$X/gdu" -b "$T/seq" | "$X/gcut" -f1)" "3893" "du -b"
kb=$("$X/gdu" -sk "$STAGE" | "$X/gcut" -f1)
case "$kb" in
  ""|*[!0-9]*) bad "du -sk printed [$kb]" ;;
esac
echo "staged size: $kb KB in $(ls "$X" | wc -l | tr -d ' ') programs"

eq "$("$X/gstat" -c '%s %F' "$T/seq")" "3893 regular file" "stat -c"
cp "$T/seq" "$T/tree/sub/file"
ln -s sub/file "$T/tree/link"
eq "$("$X/grealpath" "$T/tree/link")" "$("$X/grealpath" "$T/tree/sub/file")" "realpath follows a link"
eq "$("$X/grealpath" --relative-to="$T/tree" "$T/tree/link")" "sub/file" "realpath --relative-to"

# timeout ends a sleep: status 124, long before the sleep would have ended.
t0=$("$X/gdate" +%s)
rc=0
"$X/gtimeout" 2 "$X/gsleep" 30 || rc=$?
t1=$("$X/gdate" +%s)
eq "$rc" "124" "timeout exit status"
[ $((t1 - t0)) -le 15 ] || bad "timeout 2 took $((t1 - t0)) seconds"
"$X/gsleep" 0.2

# mktemp makes what its template names, and makes it private.
d=$("$X/gmktemp" -d "$T/mk.XXXXXX")
f1=$("$X/gmktemp" "$T/f.XXXXXX")
f2=$("$X/gmktemp" "$T/f.XXXXXX")
eq "$("$X/gstat" -c '%a %F' "$d")" "700 directory" "mktemp -d"
eq "$("$X/gstat" -c '%a %s' "$f1")" "600 0" "mktemp"
[ "$f1" != "$f2" ] || bad "mktemp gave the name $f1 twice"
case "$d" in
  "$T"/mk.??????) ;;
  *) bad "mktemp -d printed [$d]" ;;
esac
rm -f "$f1" "$f2"
rmdir "$d"

eq "$("$X/gtail" -n 3 "$T/seq" | "$X/gtr" '\n' ' ')" "998 999 1000 " "tail -n"
eq "$("$X/gseq" 1 100 | "$X/gtail" -n 2 | "$X/gtr" '\n' ' ')" "99 100 " "tail -n from a pipe"
eq "$("$X/ghead" -c 5 "$T/seq" | "$X/gtr" '\n' ' ')" "1 2 3" "head -c"
eq "$(echo 'a b c' | "$X/gtr" 'a-c' 'A-C')" "A B C" "tr"
eq "$(echo 'a:b:c' | "$X/gcut" -d: -f2)" "b" "cut"
eq "$("$X/gwc" -l < "$T/seq" | "$X/gtr" -d ' ')" "1000" "wc -l"
eq "$("$X/gwc" -c < "$T/seq" | "$X/gtr" -d ' ')" "3893" "wc -c"
eq "$(echo 'one two three' | "$X/gwc" -w | "$X/gtr" -d ' ')" "3" "wc -w"

# cp -a of a small tree with a symbolic link in it: the link stays a link,
# and mode and time come along. Without the patch the link's time made cp
# fail.
chmod 640 "$T/tree/sub/file"
"$X/gtouch" -d '2020-02-02 02:02:02 UTC' "$T/tree/sub/file"
rc=0
out=$("$X/gcp" -a "$T/tree" "$T/copy" 2>&1) || rc=$?
eq "$rc $out" "0 " "cp -a"
eq "$("$X/greadlink" "$T/copy/link")" "sub/file" "cp -a keeps a link"
cmp "$T/tree/sub/file" "$T/copy/sub/file"
eq "$("$X/gstat" -c '%a %Y' "$T/copy/sub/file")" "640 1580608922" "cp -a keeps mode and time"
# ln -sfn replaces a link to a directory. Without the patch it made v1/v2.
"$X/gln" -s v1 "$T/current"
"$X/gln" -sfn v2 "$T/current"
eq "$("$X/greadlink" "$T/current")" "v2" "ln -sfn"

eq "$("$X/gprintf" '%s-%d-%05.1f\n' abc 42 3.14159)" "abc-42-003.1" "printf %s %d %f"
eq "$("$X/gprintf" '%d %x\n' 9223372036854775807 255)" "9223372036854775807 ff" "printf of a 64-bit number"
# Whatever printf makes of \u in this locale, it must not end on a signal.
rc=0
"$X/gprintf" '\u00e9\n' > /dev/null 2>&1 || rc=$?
[ "$rc" -lt 128 ] || bad "printf '\\u00e9' ended with status $rc"
eq "$("$X/gnumfmt" --to=iec 1048576)" "1.0M" "numfmt --to=iec"
eq "$("$X/gnumfmt" --from=iec 1K)" "1024" "numfmt --from=iec"
eq "$("$X/gprintf" 'hello world' | "$X/gbase64")" "aGVsbG8gd29ybGQ=" "base64"
eq "$("$X/gbase64" "$T/seq" | "$X/gbase64" -d | "$X/gcksum")" "1830648734 3893" "base64 there and back"
"$X/gtest" -d "$T/tree" || bad "test -d"
"$X/g[" 5 -gt 3 ] || bad "[ 5 -gt 3 ]"
rc=0
"$X/g[" -f "$T/missing" ] || rc=$?
eq "$rc" "1" "[ -f ] of a missing file"
# expr matches with the GNU regex code and counts past 64 bits with the
# package's mini-gmp. factor has PA-RISC assembler for numbers of two words
# (src/longlong.h) and mini-gmp past them.
eq "$("$X/gexpr" abcde : 'ab\(.*\)')" "cde" "expr with a group"
eq "$("$X/gexpr" 4294967296 '*' 4294967296)" "18446744073709551616" "expr past 64 bits"
eq "$("$X/gfactor" 600851475143)" "600851475143: 71 839 1471 6857" "factor"
eq "$("$X/gfactor" 18446744073709551617)" "18446744073709551617: 274177 67280421310721" "factor past 64 bits"
eq "$("$X/gid" -u)" "$(/usr/bin/id -u)" "id -u"
eq "$("$X/guname" -s)" "HP-UX" "uname -s"
n=$("$X/gnproc")
case "$n" in
  [1-9]*) ;;
  *) bad "nproc printed [$n]" ;;
esac
"$X/gwho" > /dev/null || bad "who"
# shuf, shred and sort -R seed from /dev/urandom, which 11.11 has only with
# HP's KRNG11i. Without it they stop with a message unless --random-source
# names a file, and mktemp takes its names from the clock.
if [ -c /dev/urandom ]; then
  eq "$("$X/gshuf" -i 1-5 | "$X/gsort" -n | "$X/gtr" '\n' ' ')" "1 2 3 4 5 " "shuf"
else
  rc=0
  "$X/gshuf" -i 1-5 > /dev/null 2>&1 || rc=$?
  echo "NOTE: no /dev/urandom: gshuf without --random-source exits $rc"
fi
eq "$("$X/gshuf" --random-source="$T/seq" -i 1-5 | "$X/gsort" -n | "$X/gtr" '\n' ' ')" "1 2 3 4 5 " "shuf --random-source"

rm -f "$T/abc" "$T/abc.sum" "$T/seq" "$T/cs00" "$T/cs01" "$T/current"
rm -f "$T/tree/link" "$T/tree/sub/file" "$T/copy/link" "$T/copy/sub/file"
rmdir "$T/tree/sub" "$T/tree" "$T/copy/sub" "$T/copy" "$T/dir" "$T/v1" "$T/v2" "$T"
# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# No object of the package may call the libc printf family by its own name.
# gnulib's vasnprintf.c and strerror.c do, on purpose, with formats any printf
# knows; the tool passes those two when they hold no C99 format.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"
# Nor may one match file names with the libc fnmatch (tools/depot-fnmatch.sh).
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
# Nor may one call the libc iconv without tools/hpuxc99-iconv.c.
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp /sd/xfer/recipes/coreutils.psf "$PSF"
for cs in coreutils.configure coreutils.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/coreutils-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
# One of the programs is named "g[". Say how many of them the depot lists.
echo "programs staged: $(ls "$X" | wc -l | tr -d ' '), in the depot: $(/usr/sbin/swlist -d -l file -s "$DEPOT" | grep -c '/opt/coreutils/bin/')"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/coreutils-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/coreutils-build.status
trap - EXIT
