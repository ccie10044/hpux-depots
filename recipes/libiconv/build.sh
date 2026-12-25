#!/bin/sh
# Build GNU libiconv 1.19.1: the iconv program and the static library.
# HP's iconv stays iconv. This one is giconv. It knows the names HP's does
# not (UTF-8, UTF-16LE, UCS-4BE, //TRANSLIT) and converts between any two.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/libiconv-build.status' EXIT
VER=1.19.1
SRC=/build/src/libiconv-${VER}
STAGE=/build/pkg/libiconv-${VER}
DEPOT=/build/depots/libiconv-${VER}
PSF=/build/src/libiconv.psf
P="$STAGE/opt/libiconv"
T=/build/tmp/libiconv-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/libiconv-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the program's name,
#   and the 32-bit call fails on the 64-bit kernel for some processes
#   (tools/depot-pstat.sh). The message then begins "?: ".
# --disable-shared: the iconv program holds the library, and the depot has
#   libiconv.a and iconv.h for a recipe that wants this iconv inside its
#   program in place of HP's.
# --disable-nls: messages in English; no libintl here.
# --enable-extra-encodings: the DOS code pages (CP437, CP850 is always in),
#   the EBCDIC ones and a few more.
# The package prints with %s, %d and %u only, so it is not compiled with
# tools/hpuxc99.h, whose "#define iconv" would also meet this library's own.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-D_LARGEFILE_SOURCE -D_PSTAT64" \
  ./configure --prefix=/opt/libiconv --disable-shared --enable-static --disable-nls \
  --enable-extra-encodings
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
[ -f "$P/lib/libiconv.a" ]
[ -f "$P/include/iconv.h" ]

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# hex: the bytes of the standard input as lower-case hexadecimal digits.
# perl, not od: HP's "od -A n -t x1" begins the line with a tab and writes
# the byte 0x0a as "a".
hex() {
  perl -e 'binmode STDIN; local $/; print unpack("H*", <STDIN>)'
}
# Smoke test from the staged tree. Every input is written with printf from
# octal escapes, or with perl when it holds a null byte, so this file is
# plain ASCII.
X="$P/bin/iconv"
mkdir -p "$T"
eq "$("$X" --version | head -1)" "iconv (GNU libiconv 1.19)" "--version"
# -l prints one line for each encoding, with its other names. With the extra
# encodings it prints each name of a DOS code page twice ("437 437 CP437
# CP437 ..."), so the lines are counted, not the names.
for n in UTF-8 UTF8 ISO-8859-1 ISO88591 CP437; do
  eq "$("$X" -l | grep -c -E "(^| )$n( |\$)")" "1" "lines of -l with the name $n"
done
# e-acute is 0x82 in the code page of the IBM PC.
eq "$(printf 'caf\202\n' | "$X" -f CP437 -t UTF-8 | hex)" "636166c3a90a" "CP437 to UTF-8"
# e-acute, in Latin-1 and back.
eq "$(printf 'caf\351\n' | "$X" -f ISO-8859-1 -t UTF-8 | hex)" "636166c3a90a" "ISO-8859-1 to UTF-8"
eq "$(printf 'caf\303\251\n' | "$X" -f UTF-8 -t ISO-8859-1 | hex)" "636166e90a" "UTF-8 to ISO-8859-1"
# The names HP's iconv spells differently are taken as well.
eq "$(printf 'caf\351\n' | "$X" -f iso88591 -t utf8 | hex)" "636166c3a90a" "the names iso88591 and utf8"
# The euro sign in three encodings.
eq "$(printf '\342\202\254' | "$X" -f UTF-8 -t UTF-16BE | hex)" "20ac" "UTF-8 to UTF-16BE"
eq "$(printf '\342\202\254' | "$X" -f UTF-8 -t UTF-16LE | hex)" "ac20" "UTF-8 to UTF-16LE"
eq "$(printf '\342\202\254' | "$X" -f UTF-8 -t ISO-8859-15 | hex)" "a4" "UTF-8 to ISO-8859-15"
eq "$(printf '\342\202\254' | "$X" -f UTF-8 -t CP1252 | hex)" "80" "UTF-8 to CP1252"
# UTF-16 without an order writes a byte order mark, and reads one.
eq "$(printf 'A' | "$X" -f ASCII -t UTF-16 | hex)" "feff0041" "ASCII to UTF-16"
eq "$(perl -e 'print "\xff\xfe\x41\x00"' | "$X" -f UTF-16 -t UTF-8 | hex)" "41" "UTF-16 with a little-endian mark"
# A character above U+FFFF, which the HP utf8 locales do not have: U+1F600
# is four bytes in UTF-8 and a surrogate pair in UTF-16.
eq "$(printf '\360\237\230\200' | "$X" -f UTF-8 -t UTF-16BE | hex)" "d83dde00" "U+1F600 to UTF-16BE"
eq "$(perl -e 'print "\xd8\x3d\xde\x00"' | "$X" -f UTF-16BE -t UTF-8 | hex)" "f09f9880" "U+1F600 from UTF-16BE"
eq "$(printf '\360\237\230\200' | "$X" -f UTF-8 -t UCS-4BE | hex)" "0001f600" "U+1F600 to UCS-4BE"
# East Asian tables: U+65E5 U+672C in Shift_JIS and EUC-JP, U+4E2D in GB2312
# and Big5.
eq "$(printf '\346\227\245\346\234\254' | "$X" -f UTF-8 -t SHIFT_JIS | hex)" "93fa967b" "UTF-8 to Shift_JIS"
eq "$(printf '\346\227\245\346\234\254' | "$X" -f UTF-8 -t EUC-JP | hex)" "c6fccbdc" "UTF-8 to EUC-JP"
eq "$(printf '\223\372\226\173' | "$X" -f SHIFT_JIS -t UTF-8 | hex)" "e697a5e69cac" "Shift_JIS to UTF-8"
eq "$(printf '\344\270\255' | "$X" -f UTF-8 -t GB2312 | hex)" "d6d0" "UTF-8 to GB2312"
eq "$(printf '\344\270\255' | "$X" -f UTF-8 -t BIG5 | hex)" "a4a4" "UTF-8 to Big5"
# A character the target does not have: an error and status 1; //TRANSLIT
# writes the nearest thing; -c leaves it out. The message begins with the
# program's name, never with "?".
rc=0
printf 'caf\303\251\n' | "$X" -f UTF-8 -t ASCII > "$T/a.out" 2> "$T/a.err" || rc=$?
eq "$rc" "1" "exit status when the target lacks a character"
eq "$(grep -c '^iconv: (stdin):1:3: cannot convert$' "$T/a.err")" "1" "the message when the target lacks a character"
eq "$(printf '5 \342\202\254\n' | "$X" -f UTF-8 -t ASCII//TRANSLIT)" "5 EUR" "//TRANSLIT of the euro sign"
rc=0
printf 'caf\303\251\n' | "$X" -f UTF-8 -t ASCII//TRANSLIT > "$T/t.out" 2> "$T/t.err" || rc=$?
eq "$rc" "0" "exit status of //TRANSLIT for e-acute"
eq "$(LC_ALL=C tr -d '\000-\177' < "$T/t.out" | wc -c | tr -d ' ')" "0" "bytes above 127 after //TRANSLIT"
eq "$(cut -c1-3 "$T/t.out")" "caf" "the letters before the e-acute"
eq "$(printf 'caf\303\251\n' | "$X" -c -f UTF-8 -t ASCII)" "caf" "-c"
# Input that is not UTF-8.
rc=0
printf 'a\377b\n' | "$X" -f UTF-8 -t ISO-8859-1 > "$T/b.out" 2> "$T/b.err" || rc=$?
eq "$rc" "1" "exit status for input that is not UTF-8"
eq "$(grep -c 'cannot convert' "$T/b.err")" "1" "the message for input that is not UTF-8"
# A name that is no encoding.
rc=0
"$X" -f NO-SUCH-ENCODING -t UTF-8 < /dev/null > "$T/c.out" 2> "$T/c.err" || rc=$?
eq "$rc" "1" "exit status for an encoding that does not exist"
eq "$(grep -c 'NO-SUCH-ENCODING' "$T/c.err")" "1" "the message names the encoding"
# A file argument, and 60,000 lines through both directions.
perl -e 'binmode STDOUT; print "line \xe9\xe8\xea ", $_, "\n" for 1 .. 60000' > "$T/big.latin1"
"$X" -f ISO-8859-1 -t UTF-8 "$T/big.latin1" > "$T/big.utf8"
"$X" -f UTF-8 -t ISO-8859-1 "$T/big.utf8" > "$T/big.back"
cmp "$T/big.latin1" "$T/big.back"
eq "$(wc -c < "$T/big.latin1" | tr -d ' ')" "888894" "bytes written in Latin-1"
eq "$(wc -c < "$T/big.utf8" | tr -d ' ')" "1068894" "bytes in UTF-8"
# The library, linked into a program: a null input pointer puts the converter
# back in its first state, the call that ends a program in HP's iconv().
cat > "$T/t.c" << 'EOF'
#include <stdio.h>
#include <string.h>
#include <iconv.h>
int main(void)
{
	char in[] = "\xe9";
	char out[8];
	const char *ip = in;
	char *op = out;
	size_t il = 1, ol = sizeof out;
	iconv_t cd = iconv_open("UTF-8", "ISO-8859-1");
	if (cd == (iconv_t)-1)
		return 2;
	if (iconv(cd, NULL, NULL, NULL, NULL) == (size_t)-1)
		return 3;
	if (iconv(cd, &ip, &il, &op, &ol) == (size_t)-1)
		return 4;
	if (op - out != 2 || memcmp(out, "\xc3\xa9", 2) != 0)
		return 5;
	iconv_close(cd);
	printf("library ok %x\n", _LIBICONV_VERSION);
	return 0;
}
EOF
"$CC" -O2 -I"$P/include" -o "$T/t" "$T/t.c" "$P/lib/libiconv.a"
eq "$("$T/t")" "library ok 113" "a program linked with libiconv.a"

for f in a.out a.err t.out t.err b.out b.err c.out c.err big.latin1 big.utf8 big.back t.c t; do
  rm -f "${T:?}/$f"
done
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh /sd/xfer/tools/depot-pstat.sh "$P"
# This reports a printf format the libc does not have.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/libiconv.psf "$PSF"
for cs in libiconv.configure libiconv.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/libiconv-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/libiconv-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/libiconv-build.status
trap - EXIT
