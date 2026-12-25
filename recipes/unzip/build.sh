#!/bin/sh
# Info-ZIP UnZip 6.0 for HP-UX 11.11 PA-RISC, built with GCC 9.5.0 and carrying
# Debian's security fixes. HP-UX ships no unzip.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/unzip-build.status' EXIT

VER=6.0
SRC=/build/src/unzip60
STAGE=/build/pkg/unzip-${VER}
DEPOT=/build/depots/unzip-${VER}
PSF=/build/src/unzip.psf
P="$STAGE/opt/unzip"
T=/build/tmp/unzip-check.$$
FIX=/sd/xfer/recipes/unzip-test.zip
CC=/opt/gcc95/bin/gcc
OPT="-O2"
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/unzip60.tar.gz
cd "$SRC"

# 6.0 is from 2009 and upstream has released nothing since. The patch is
# Debian's unzip 6.0-32 series as one context diff, without its four patches
# that only brand or package (manpages-in-section-1-not-in-section-1l,
# this-is-debian-unzip, include-unistd-for-kfreebsd, remove-build-date). It
# covers CVE-2014-8139, -8140, -8141, -9636, -9913, CVE-2015-7696, -7697,
# CVE-2016-9844, CVE-2018-1000035, CVE-2019-13232, CVE-2022-0529 and -0530.
/usr/bin/patch -p0 < /sd/xfer/recipes/unzip-debian-6.0-32.patch
grep 'CVE-2014-9913' list.c > /dev/null
grep 'PK_BOMB' unzip.h > /dev/null
grep 'cover_add' extract.c > /dev/null
grep 'G.cover' process.c > /dev/null
grep 'G.cover' globals.c > /dev/null
[ "$(grep -c 'csiz_decrypted' extract.c)" = 6 ]
grep '^/\*   struct tm \*gmtime(), \*localtime(); \*/$' unix/unxcfg.h > /dev/null
for f in crypt.c extract.c fileio.c globals.c globals.h inflate.c list.c \
         process.c unzip.h unzpriv.h zipinfo.c unix/unxcfg.h unix/zipgrep; do
  [ ! -f "$f.rej" ]
done
# The zip bomb check of that series calls cover_add(cover, 0, G.extra_bytes).
# cover_add() has an old-style definition, so the 0 goes as a 32-bit int where
# a 64-bit offset is read. On a 32-bit build with large files every archive
# that has bytes in front of it was refused with "invalid zip file with
# overlapped components (possible zip bomb)": unzipsfx could not unpack
# itself, and the package's own check stopped there.
/usr/bin/patch -p0 extract.c < /sd/xfer/recipes/unzip-cover-add-zero.patch
grep '(bound_t)0, G.extra_bytes' extract.c > /dev/null
[ ! -f extract.c.rej ]

sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
# The "unzips" target with flags given here, not "generic": unix/configure
# adds -O3 for any gcc and decides the rest by probing. unzpriv.h already
# knows __hpux (SYSV, MODERN, dirent.h, termio.h, utime.h).
# LARGE_FILE_SUPPORT: 64-bit off_t and Zip64, printed with %lld, which the
#   11.11 libc has.
# NO_LCHMOD: a symbolic link's mode means nothing on HP-UX.
# IZ_HAVE_UXUIDGID: read the "ux" field with 32-bit owner and group, which is
#   the only place the zip depot's zip puts them. unix/configure never sets
#   it; without it unzip -X restores no owner from such an archive.
# No UNICODE_SUPPORT: it takes wchar_t for Unicode, which 11.11 does not
#   promise. A UTF-8 name is kept as the bytes the archive holds.
# No USE_BZIP2: unix/configure refuses a libbz2.a that was not built with
#   BZ_NO_STDIO, and /opt/bzip2/lib/libbz2.a was not.
# LF2 empty: the Makefile's default links with -s.
"$MAKE" -j1 -f unix/Makefile unzips CC="$CC" LD="$CC" CFLAGS="$OPT" LF2="" \
  LOCAL_UNZIP="-DLARGE_FILE_SUPPORT -DNO_LCHMOD -DIZ_HAVE_UXUIDGID"
# The package's own test: testmake.zip through unzip, zipinfo, funzip, unzipsfx.
# Two of its comparisons print "#####  ERROR" and go on, so its output is
# read as well as its status.
rc=0
"$MAKE" -j1 -f unix/Makefile check > /build/tmp/unzip-check.$$ 2>&1 || rc=$?
cat /build/tmp/unzip-check.$$
[ "$rc" = 0 ]
if grep '#####  ERROR' /build/tmp/unzip-check.$$ > /dev/null; then
  exit 1
fi
grep '^#####  testing complete\.$' /build/tmp/unzip-check.$$ > /dev/null
rm -f /build/tmp/unzip-check.$$

"$MAKE" -j1 -f unix/Makefile install prefix="$P" MANDIR="$P/share/man/man1"
# The Makefile makes zipinfo a hard link. A relative symbolic link instead.
rm -f "$P/bin/zipinfo"
ln -s unzip "$P/bin/zipinfo"
# zipgrep starts unzip by bare name. Name the depot's own.
sed -e 's|unzip -Z1 |/opt/unzip/bin/unzip -Z1 |' \
    -e 's|unzip -p-L |/opt/unzip/bin/unzip -p-L |' unix/zipgrep > "$P/bin/zipgrep"
chmod 755 "$P/bin/zipgrep"

# Smoke test from the staged tree.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
eq "$(grep -c '/opt/unzip/bin/unzip -' "$P/bin/zipgrep")" "4" "zipgrep names unzip by path"
eq "$(grep -v '^#' "$P/bin/zipgrep" | grep -c '[^/]unzip -[Zp]')" "0" "zipgrep has no bare unzip left"
X="$P/bin/unzip"
"$X" -v > /build/tmp/unzip-v.$$
head -1 /build/tmp/unzip-v.$$
eq "$(grep -c '^UnZip 6\.00 of 20 April 2009, by Info-ZIP' /build/tmp/unzip-v.$$)" "1" "version line"
eq "$(grep -c 'LARGE_FILE_SUPPORT (large files over 2 GiB supported)' /build/tmp/unzip-v.$$)" "1" "large files"
eq "$(grep -c 'ZIP64_SUPPORT (archives using Zip64' /build/tmp/unzip-v.$$)" "1" "Zip64"
rm -f /build/tmp/unzip-v.$$

# recipes/unzip/test.zip was written by Info-ZIP Zip 3.0 on Linux from this
# source tree: unzip.c deflated (97148 bytes), a symbolic link to it, a
# directory, proginfo/ziplimit.txt deflated, and LICENSE stored with -0.
mkdir -p "$T"
eq "$("$X" -tq "$FIX" | grep -c '^No errors detected in compressed data of ')" "1" "unzip -t"
set -- $("$X" -l "$FIX" | tail -1)
eq "$1 $2 $3" "114405 5 files" "unzip -l totals"
"$X" -v "$FIX" > "$T/list"
eq "$(grep -c ' 97148  Defl:X .* 80e20d53  t/unzip.c$' "$T/list")" "1" "deflated entry in the list"
eq "$(grep -c ' 3606  Stored .* d96c7d77  t/stored$' "$T/list")" "1" "stored entry in the list"
eq "$("$P/bin/zipinfo" -1 "$FIX" | tr '\n' ' ')" \
   "t/unzip.c t/link t/sub/ t/sub/ziplimit.txt t/stored " "zipinfo -1"
eq "$("$P/bin/zipinfo" "$FIX" | grep -c '^lrwxrwxrwx .* t/link$')" "1" "zipinfo shows the link"
# Extract somewhere else and compare with the files the archive was made from.
"$X" -q "$FIX" -d "$T/x"
cmp "$T/x/t/unzip.c" unzip.c
cmp "$T/x/t/stored" LICENSE
cmp "$T/x/t/sub/ziplimit.txt" proginfo/ziplimit.txt
[ -h "$T/x/t/link" ]
eq "$(ls -l "$T/x/t/link" | sed 's/^.* -> //')" "unzip.c" "the link's target"
cmp "$T/x/t/link" unzip.c
# The stored entry alone, to a pipe; then the first entry through funzip.
"$X" -p "$FIX" t/stored | cmp - LICENSE
"$P/bin/funzip" < "$FIX" 2> /dev/null | cmp - unzip.c
# A second extraction over the first has to be asked for.
"$X" -qo "$FIX" t/stored -d "$T/x"
cmp "$T/x/t/stored" LICENSE
# unzipsfx: the archive behind the stub tests itself.
cat "$P/bin/unzipsfx" "$FIX" > "$T/sfx"
chmod 700 "$T/sfx"
eq "$("$T/sfx" -tq | grep -c '^No errors detected in compressed data of ')" "1" "unzipsfx -t"
# zipgrep as staged, pointed at the staged unzip: /opt/unzip is not there yet.
sed "s|/opt/unzip/bin/unzip|$X|" "$P/bin/zipgrep" > "$T/zipgrep"
eq "$(sh "$T/zipgrep" -l ZipInfoExample "$FIX")" "t/unzip.c" "zipgrep -l"
rm -f "$T/list" "$T/sfx" "$T/zipgrep"
rm -f "$T/x/t/unzip.c" "$T/x/t/link" "$T/x/t/stored" "$T/x/t/sub/ziplimit.txt"
rmdir "$T/x/t/sub" "$T/x/t" "$T/x" "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# unzip is not linked with tools/hpuxc99.c: it has no %z, %j or %t format,
# and builds its 64-bit formats from "ll". This is the check of that.
sh /sd/xfer/tools/depot-printf.sh "$P"
# zipgrep names unzip by path and calls no mktemp.
sh /sd/xfer/tools/depot-names.sh "$P"
sh /sd/xfer/tools/depot-mktemp.sh "$P"

cp /sd/xfer/recipes/unzip.psf "$PSF"
for cs in unzip.configure unzip.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done

/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/unzip-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"

mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/unzip-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/unzip-build.status
trap - EXIT
