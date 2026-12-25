#!/bin/sh
# Build dos2unix 7.5.8: dos2unix, unix2dos, mac2unix and unix2mac change the
# line breaks of text files between the DOS, Unix and Mac forms.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
VER=7.5.8
SRC=/build/src/dos2unix-${VER}
STAGE=/build/pkg/dos2unix-${VER}
DEPOT=/build/depots/dos2unix-${VER}
PSF=/build/src/dos2unix.psf
P="$STAGE/opt/dos2unix"
T=/build/tmp/dos2unix-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. The check writes one sparse file of 5 GB; a failed
# run does not leave it.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/dos2unix-build.status; rm -f "${T:?}/sparse.dat"' EXIT

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The checks below say which locale they run in.
unset LANG LC_ALL LC_CTYPE LC_COLLATE LC_MESSAGES LC_MONETARY LC_NUMERIC LC_TIME || true
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/dos2unix-${VER}.tar.gz
cd "$SRC"

# gb18030-codeset.patch: dos2unix asks nl_langinfo(CODESET) whether the
# locale is a GB18030 one and compares the answer with "GB18030". 11.11 has
# the locale as zh_CN.gb18030 and answers "gb18030", so -m wrote the byte
# order mark of UTF-8 there. The patch takes both spellings.
/usr/bin/patch -p0 < /sd/xfer/recipes/dos2unix-gb18030-codeset.patch
grep 'strcmp(nl_langinfo(CODESET), "gb18030") == 0)$' common.c > /dev/null
[ ! -f common.c.rej ]

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# The package has a Makefile and no configure.
# ENABLE_NLS= : no gettext on this host; the messages stay English.
# D2U_OS=hp-ux: what the Makefile works out from "uname -s" and tr; it then
#   adds -Dhpux -D_HPUX_SOURCE.
# The Makefile's defaults do the rest: -O2, files over 2 GB (LFS=1) and
# UTF-16 (UCS=1). The package prints with plain %s, %d and %u and never uses
# what snprintf() returns, so it needs nothing of tools/hpuxc99.c.
# Only the four programs are made: "all" also wants the manual in other
# languages and formats, and the English manual page is in the archive.
"$MAKE" -j1 dos2unix unix2dos mac2unix unix2mac \
  CC="$CC" ENABLE_NLS= D2U_OS=hp-ux prefix=/opt/dos2unix
# "make install" calls a BSD install; HP's install takes other arguments.
# mac2unix and unix2mac are the other two programs under a second name: each
# looks at the name it was started by.
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/dos2unix"
cp dos2unix unix2dos "$P/bin/"
chmod 755 "$P/bin/dos2unix" "$P/bin/unix2dos"
ln -s dos2unix "$P/bin/mac2unix"
ln -s unix2dos "$P/bin/unix2mac"
cp man/man1/dos2unix.1 "$P/share/man/man1/dos2unix.1"
chmod 644 "$P/share/man/man1/dos2unix.1"
for m in unix2dos mac2unix unix2mac; do
  ln -s dos2unix.1 "$P/share/man/man1/$m.1"
done
cp README.txt NEWS.txt COPYING.txt "$P/share/doc/dos2unix/"
chmod 644 "$P/share/doc/dos2unix/README.txt" "$P/share/doc/dos2unix/NEWS.txt" "$P/share/doc/dos2unix/COPYING.txt"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Write the bytes of a Perl string, for inputs and for what must come out.
bytes() {
  perl -e 'binmode STDOUT; print eval("\"" . $ARGV[0] . "\"");' "$1"
}
# Smoke test from the staged tree. Every file of it has a name with a dot in
# it, so that no path built from $T can be a directory of the system.
X="$P/bin"
mkdir -p "$T"
cd "$T"
"$X/dos2unix" -V > version.out
cat version.out
eq "$(sed -n 1p version.out | cut -d' ' -f1-2)" "dos2unix $VER" "dos2unix -V"
grep '^With Unicode UTF-16 support\.$' version.out > /dev/null
grep '^Without native language support\.$' version.out > /dev/null
for p in unix2dos mac2unix unix2mac; do
  eq "$("$X/$p" -V | sed -n 1p | cut -d' ' -f1-2)" "$p $VER" "$p -V"
done
"$X/dos2unix" -h > help.out
grep -e '--keepdate' help.out > /dev/null

bytes 'one\r\ntwo\r\nthree\r\n' > dos.txt
bytes 'one\ntwo\nthree\n' > unix.txt
bytes 'one\rtwo\rthree\r' > mac.txt
eq "$(wc -c < dos.txt | tr -d ' ')" "17" "the size of the DOS test file"
# Each of the four programs, on a file in place.
cp dos.txt a.txt
"$X/dos2unix" -q a.txt
cmp a.txt unix.txt
"$X/unix2dos" -q a.txt
cmp a.txt dos.txt
cp mac.txt a.txt
"$X/mac2unix" -q a.txt
cmp a.txt unix.txt
"$X/unix2mac" -q a.txt
cmp a.txt mac.txt
# To a new file, to standard output and as a filter; the input stays.
"$X/dos2unix" -q -n dos.txt n.out
cmp n.out unix.txt
"$X/dos2unix" -q -O dos.txt > o.out
cmp o.out unix.txt
"$X/dos2unix" < dos.txt > f.out
cmp f.out unix.txt
"$X/unix2dos" < unix.txt > f.out
cmp f.out dos.txt
eq "$(wc -c < dos.txt | tr -d ' ')" "17" "the input after -n and -O"

# -i counts the line breaks of each kind; -ic names the files that
# dos2unix would change.
"$X/dos2unix" -i dos.txt unix.txt mac.txt > info.out
eq "$(tr -s ' ' < info.out | tr '\n' '|')" " 3 0 0 no_bom text dos.txt| 0 3 0 no_bom text unix.txt| 0 0 3 no_bom text mac.txt|" "-i"
eq "$("$X/dos2unix" -ic dos.txt unix.txt mac.txt)" "dos.txt" "-ic"

# The converted file keeps its mode, and with -k its time.
cp dos.txt k.txt
chmod 640 k.txt
perl -e 'utime(1000000000, 1000000000, "k.txt") or die "utime: $!\n";'
"$X/dos2unix" -q -k k.txt
cmp k.txt unix.txt
eq "$(perl -e 'my @s = stat("k.txt"); printf "%o %d", $s[2] & 07777, $s[9];')" "640 1000000000" "the mode, and the time with -k"
cp dos.txt k.txt
perl -e 'utime(1000000000, 1000000000, "k.txt") or die "utime: $!\n";'
"$X/dos2unix" -q k.txt
eq "$(perl -e 'my @s = stat("k.txt"); print $s[9] > 1000000000 ? "new" : "old";')" "new" "the time without -k"

# A file with a binary symbol is left alone, unless -f says otherwise.
bytes 'a\r\n\0b\r\n' > nul.dat
cp nul.dat nul.orig
"$X/dos2unix" nul.dat 2> err.out
grep 'Skipping binary file nul.dat' err.out > /dev/null
cmp nul.dat nul.orig
"$X/dos2unix" -q -f nul.dat
bytes 'a\n\0b\n' > want.out
cmp nul.dat want.out
# A file that is not there: the name in the message, and a failed exit.
rc=0
"$X/dos2unix" no-such.file 2> err.out || rc=$?
if [ "$rc" = 0 ]; then
  echo "SMOKE FAIL: dos2unix of a file that is not there exits 0"
  exit 1
fi
grep 'no-such.file' err.out > /dev/null

# A symbolic link is skipped; -F converts what it points to; -R puts a
# converted file in the link's place.
cp dos.txt tgt.txt
ln -s tgt.txt lnk.txt
"$X/dos2unix" lnk.txt 2> err.out
grep 'Skipping symbolic link lnk.txt' err.out > /dev/null
cmp tgt.txt dos.txt
"$X/dos2unix" -q -F lnk.txt
cmp tgt.txt unix.txt
[ -h lnk.txt ]
cp dos.txt tgt.txt
"$X/dos2unix" -q -R lnk.txt
cmp tgt.txt dos.txt
cmp lnk.txt unix.txt
[ ! -h lnk.txt ]

# The byte order mark: dos2unix takes it away, -b keeps it, -m writes one.
bytes '\xef\xbb\xbfx\r\n' > bom.txt
"$X/dos2unix" -q -n bom.txt bom.out
bytes 'x\n' > want.out
cmp bom.out want.out
"$X/dos2unix" -q -b -n bom.txt bom.out
bytes '\xef\xbb\xbfx\n' > want.out
cmp bom.out want.out
"$X/unix2dos" -q -m -n unix.txt bom.out
bytes '\xef\xbb\xbfone\r\ntwo\r\nthree\r\n' > want.out
cmp bom.out want.out
# -e ends a last line that has no line break.
bytes 'a\r\nb' > noeol.txt
"$X/dos2unix" -q -e -n noeol.txt noeol.out
bytes 'a\nb\n' > want.out
cmp noeol.out want.out
# The code pages: an e with an acute accent is 0x82 in code page 850 and
# 0xe9 in ISO 8859-1.
bytes 'caf\x82\r\n' > c850.txt
"$X/dos2unix" -q -850 -n c850.txt c850.out
bytes 'caf\xe9\n' > want.out
cmp c850.out want.out
"$X/unix2dos" -q -850 -n c850.out c850.back
cmp c850.back c850.txt

# UTF-16 with a byte order mark, either byte order, becomes the encoding of
# the locale: UTF-8 in en_US.utf8.
bytes '\xff\xfeh\0\xe9\0\xac\x20\r\0\n\0' > u16le.txt
bytes '\xfe\xff\0h\0\xe9\x20\xac\0\r\0\n' > u16be.txt
bytes 'h\xc3\xa9\xe2\x82\xac\n' > want.out
LC_ALL=en_US.utf8 "$X/dos2unix" -q -n u16le.txt u16.out
cmp u16.out want.out
LC_ALL=en_US.utf8 "$X/dos2unix" -q -n u16be.txt u16.out
cmp u16.out want.out
eq "$("$X/dos2unix" -i u16le.txt | tr -s ' ')" " 1 0 0 UTF-16LE text u16le.txt" "-i on a UTF-16 file"
# unix2dos keeps the mark, as the one of UTF-8.
bytes '\xef\xbb\xbfh\xc3\xa9\xe2\x82\xac\r\n' > want.out
LC_ALL=en_US.utf8 "$X/unix2dos" -q -n u16le.txt u16.out
cmp u16.out want.out
# In the C locale the euro sign has no encoding: an error, a failed exit and
# no output file.
rc=0
LC_ALL=C "$X/dos2unix" -n u16le.txt u16c.out 2> err.out || rc=$?
if [ "$rc" = 0 ] || [ -f u16c.out ]; then
  echo "SMOKE FAIL: UTF-16 with a euro sign in the C locale: exit $rc"
  cat err.out
  exit 1
fi
grep 'UTF-16 conversion error' err.out > /dev/null
# -u keeps UTF-16 and changes the line breaks only. The mark goes, as in
# every dos2unix conversion, unless -b keeps it.
"$X/dos2unix" -q -u -n u16le.txt u16keep.out
bytes 'h\0\xe9\0\xac\x20\n\0' > want.out
cmp u16keep.out want.out
"$X/dos2unix" -q -u -b -n u16le.txt u16keep.out
bytes '\xff\xfeh\0\xe9\0\xac\x20\n\0' > want.out
cmp u16keep.out want.out
# A character above U+FFFF, U+1F600 as a surrogate pair. dos2unix writes
# through wcstombs(), and the utf8 locales of 11.11 end at U+FFFF: mbtowc()
# and wcstombs() refuse the four-byte form. The build reports which way it is.
bytes '\xff\xfe\x3d\xd8\x00\xde\r\0\n\0' > astral.txt
bytes '\xf0\x9f\x98\x80\n' > want.out
rc=0
LC_ALL=en_US.utf8 "$X/dos2unix" -n astral.txt astral.out 2> err.out || rc=$?
if [ "$rc" = 0 ] && cmp astral.out want.out > /dev/null 2>&1; then
  echo "NOTE: UTF-16 text above U+FFFF converts to UTF-8"
else
  echo "NOTE: UTF-16 text above U+FFFF is not converted to UTF-8 (exit $rc): the utf8 locales of 11.11 end at U+FFFF"
fi
# With -u nothing goes through the locale, and the same file converts.
"$X/dos2unix" -q -u -n astral.txt astralkeep.out
bytes '\x3d\xd8\x00\xde\n\0' > want.out
cmp astralkeep.out want.out

# -m writes the byte order mark of the locale: GB18030's in the GB18030
# locale (gb18030-codeset.patch), when the system has that locale, and
# UTF-8's everywhere else.
bytes 'abc\r\n' > plain.txt
"$X/dos2unix" -q -m -n plain.txt mbom.out
bytes '\xef\xbb\xbfabc\n' > want.out
cmp mbom.out want.out
if locale -a | grep -x 'zh_CN.gb18030' > /dev/null; then
  LC_ALL=zh_CN.gb18030 "$X/dos2unix" -q -m -n plain.txt gbbom.out
  bytes '\x84\x31\x95\x33abc\n' > want.out
  cmp gbbom.out want.out
else
  echo "NOTE: no zh_CN.gb18030 locale here; the GB18030 byte order mark was not checked"
fi

# A file over 4 GB: one byte behind a hole of 5 GB. Without large-file
# support stat() fails on it; with it the program opens the file and stops
# at the first byte, a NUL.
perl -e 'open(my $f, ">", $ARGV[0]) or die; seek($f, 5368709120, 0) or die; print $f "x"; close($f) or die;' "$T/sparse.dat"
"$X/dos2unix" -n sparse.dat sparse.out 2> err.out
grep 'Skipping binary file sparse.dat' err.out > /dev/null
rm -f "${T:?}/sparse.dat"

cd "$SRC"
for f in version.out help.out dos.txt unix.txt mac.txt a.txt n.out o.out f.out info.out k.txt \
    nul.dat nul.orig want.out err.out tgt.txt lnk.txt bom.txt bom.out noeol.txt noeol.out \
    c850.txt c850.out c850.back u16le.txt u16be.txt u16.out u16keep.out astral.txt astral.out \
    astralkeep.out sparse.out plain.txt mbom.out gbbom.out; do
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
# No format in the programs that the 11.11 printf cannot print.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/dos2unix.psf "$PSF"
for cs in dos2unix.configure dos2unix.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/dos2unix-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/dos2unix-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/dos2unix-build.status
trap - EXIT
