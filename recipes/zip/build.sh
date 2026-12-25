#!/bin/sh
# Info-ZIP Zip 3.0 for HP-UX 11.11 PA-RISC, built with GCC 9.5.0 and carrying
# Debian's fixes to the C sources. HP-UX ships no zip. The smoke test reads the
# archives back with the unzip depot's unzip, so build unzip first.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/zip-build.status' EXIT

VER=3.0
SRC=/build/src/zip30
STAGE=/build/pkg/zip-${VER}
DEPOT=/build/depots/zip-${VER}
PSF=/build/src/zip.psf
P="$STAGE/opt/zip"
T=/build/tmp/zip-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# The unzip to test with: the one build-unzip.sh staged, else the installed one.
UZD=/build/pkg/unzip-6.0/opt/unzip/bin
[ -x "$UZD/unzip" ] || UZD=/opt/unzip/bin
if [ ! -x "$UZD/unzip" ]; then
  echo "no unzip to test with: run /sd/xfer/recipes/build-unzip.sh first"
  exit 1
fi
UZ="$UZD/unzip"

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
"$GTAR" -C /build/src -xzf /sd/xfer/src/zip30.tar.gz
cd "$SRC"

# 3.0 is from 2008 and upstream has released nothing since. The patch is the
# six patches of Debian's zip 3.0-16 series that change C code, as one context
# diff: fclose-in-file-not-fclose-x, hardening-build-fix-1 (messages printed
# as formats), buffer-overflow-unicode-filename, buffer-overflow-cve-2018-13410
# (-T -TT), fix-symlink-update-detection and fix-command-injection (the archive
# name handed to the shell by -T).
/usr/bin/patch -p0 < /sd/xfer/recipes/zip-debian-3.0-16.patch
grep 'local char \*quote_arg(char \*instring);' zip.c > /dev/null
[ "$(grep -c 'printf("%s", text\[i\]);' zip.c)" -ge 1 ]
grep 'wsize = mbstowcs(wc_string, local_string, wsize + 1);' fileio.c > /dev/null
grep '(s.st_mode & S_IFMT) == S_IFLNK) ? s.st_size : -1L;' unix/unix.c > /dev/null
for f in fileio.c zip.c zipnote.c unix/unix.c; do
  [ ! -f "$f.rej" ]
done

# zipsplit keeps the size of each entry in an array of 64-bit numbers and
# then writes the number of the part the entry goes to over it, through a
# pointer to a 32-bit number. On a little-endian machine that is the low half
# and the high half is zero already. Here it is the high half: the size stays
# in the low half, zipsplit takes it for the part number, and dies of a
# memory fault ("zipsplit error: Interrupted (aborting)"). The patch stores
# the whole number.
/usr/bin/patch -p0 < /sd/xfer/recipes/zip-zipsplit-bins.patch
grep '^    \*a++ = k;$' zipsplit.c > /dev/null
[ ! -f zipsplit.c.rej ]

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# The "zips" target with the flags given here, not "generic": unix/configure
# adds -O3 for any gcc and decides the rest by probing. These are the answers
# for 11.11. The Makefile's own -O2 stays.
# LARGE_FILE_SUPPORT: 64-bit off_t and Zip64, printed with %lld, which the
#   11.11 libc has.
# UIDGID_NOT_16BIT: uid_t and gid_t are 32 bits here.
# HAVE_DIRENT_H, HAVE_TERMIOS_H: what the configure script looks for first.
# No UNICODE_SUPPORT: it takes wchar_t for Unicode, which 11.11 does not
#   promise. A name is stored as the bytes it has.
# No BZIP2_SUPPORT: the unzip depot could not read such an entry back.
# LFLAGS2 empty: the Makefile's default links with -s.
mk() {
  "$MAKE" -j1 -f unix/Makefile "$@" CC="$CC" LFLAGS2="" \
    LOCAL_ZIP="-DLARGE_FILE_SUPPORT -DUIDGID_NOT_16BIT -DHAVE_DIRENT_H -DHAVE_TERMIOS_H"
}
mk zips
mk install prefix="$P" MANDIR="$P/share/man/man1"

# Smoke test from the staged tree.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
X="$P/bin/zip"
"$X" -v > /build/tmp/zip-v.$$
sed -n 2p /build/tmp/zip-v.$$
eq "$(grep -c '^This is Zip 3\.0 (July 5th 2008), by Info-ZIP\.$' /build/tmp/zip-v.$$)" "1" "version line"
for o in SYMLINK_SUPPORT LARGE_FILE_SUPPORT ZIP64_SUPPORT; do
  eq "$(grep -c "^	$o " /build/tmp/zip-v.$$)" "1" "zip -v lists $o"
done
rm -f /build/tmp/zip-v.$$

# A small tree: a file over 64 KB, a directory, a symbolic link, and one file
# that goes in afterwards with -0.
mkdir -p "$T/in/sub" "$T/sp"
cp zip.c "$T/in/big.c"
cp LICENSE "$T/in/sub/LICENSE"
chown bin:bin "$T/in/sub/LICENSE"
cp WHATSNEW "$T/in/stored"
ln -s big.c "$T/in/link"
[ "$(wc -c < "$T/in/big.c")" -gt 65536 ]
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd "$T" && "$X" -q -r -y a.zip in -x in/stored) || exit 1
(cd "$T" && "$X" -q -0 a.zip in/stored) || exit 1
eq "$("$X" -sf "$T/a.zip" | tail -1 | cut -d' ' -f1-3)" "Total 6 entries" "zip -sf"
eq "$("$UZ" -Z1 "$T/a.zip" | LC_ALL=C sort | tr '\n' ' ')" \
   "in/ in/big.c in/link in/stored in/sub/ in/sub/LICENSE " "names in the archive"
eq "$("$UZ" -tq "$T/a.zip" | grep -c '^No errors detected in compressed data of ')" "1" "unzip -t"
"$UZ" -v "$T/a.zip" > "$T/list"
eq "$(grep -c '  Defl:N .* in/big.c$' "$T/list")" "1" "big.c is deflated"
eq "$(grep -c ' 15731  Stored    15731   0% .* in/stored$' "$T/list")" "1" "the -0 entry is stored"
# The entry is a link ("l") holding the 5 characters of its target's name.
# Its mode is the one the link has on disk, and on HP-UX "ln -s" takes that
# from the umask: lrwxr-xr-x here, where Linux always shows lrwxrwxrwx.
eq "$("$UZD/zipinfo" "$T/a.zip" | grep -c '^l[-rwx]*  *[0-9.]* unx  *5 .. stor .* in/link$')" "1" "the link is stored as a link"
# zip -T runs "unzip -tqq" from PATH.
eq "$(cd "$T" && PATH="$UZD:$PATH" "$X" -T a.zip)" "test of a.zip OK" "zip -T"
# Extract somewhere else and compare. Owner and group travel in the 32-bit
# "ux" field (UIDGID_NOT_16BIT), which unzip -X puts back when run as root.
"$UZ" -q -X "$T/a.zip" -d "$T/out"
eq "$(ls -l "$T/out/in/sub/LICENSE" | awk '{print $3 ":" $4}')" "bin:bin" "owner and group through zip and unzip -X"
cmp "$T/out/in/big.c" zip.c
cmp "$T/out/in/sub/LICENSE" LICENSE
cmp "$T/out/in/stored" WHATSNEW
[ -h "$T/out/in/link" ]
eq "$(ls -l "$T/out/in/link" | sed 's/^.* -> //')" "big.c" "the link's target"
"$UZ" -p "$T/a.zip" in/stored | cmp - WHATSNEW
# zipsplit: 68 KB of archive in parts of at most 60000 bytes is two parts.
(cd "$T/sp" && "$P/bin/zipsplit" -q -n 60000 ../a.zip) || exit 1
[ -f "$T/sp/a1.zip" ]
[ -f "$T/sp/a2.zip" ]
[ ! -f "$T/sp/a3.zip" ]
"$UZ" -tqq "$T/sp/a1.zip"
"$UZ" -tqq "$T/sp/a2.zip"
eq "$( ("$UZ" -Z1 "$T/sp/a1.zip"; "$UZ" -Z1 "$T/sp/a2.zip") | LC_ALL=C sort | tr '\n' ' ')" \
   "in/ in/big.c in/link in/stored in/sub/ in/sub/LICENSE " "the entries of the two parts together"
# zipnote lists the entries, and -w renames one through a temporary archive.
"$P/bin/zipnote" "$T/a.zip" > "$T/notes"
eq "$(grep -c '^@ in/big.c$' "$T/notes")" "1" "zipnote lists big.c"
sed 's|^@ in/stored$|@ in/stored\
@=in/kept|' "$T/notes" > "$T/notes2"
"$P/bin/zipnote" -w "$T/a.zip" < "$T/notes2"
# unzip -p writes the data first and reports a bad CRC with its exit status,
# which a pipeline into cmp drops. -tqq is the same test as a plain command.
"$UZ" -tqq "$T/a.zip"
eq "$("$UZ" -Z1 "$T/a.zip" | LC_ALL=C sort | tr '\n' ' ')" \
   "in/ in/big.c in/kept in/link in/sub/ in/sub/LICENSE " "names after zipnote -w"
"$UZ" -p "$T/a.zip" in/kept | cmp - WHATSNEW
# Encryption, and the wrong password refused.
(cd "$T" && "$X" -q -P secret enc.zip in/big.c) || exit 1
"$UZ" -P secret -tqq "$T/enc.zip"
"$UZ" -P secret -p "$T/enc.zip" | cmp - zip.c
rc=0
"$UZ" -P wrong -tqq "$T/enc.zip" > /dev/null 2>&1 || rc=$?
[ "$rc" != 0 ]
# From a pipe, where the sizes are written after the data.
cat zip.c | "$X" -q "$T/s.zip" -
"$UZ" -tqq "$T/s.zip"
"$UZ" -p "$T/s.zip" | cmp - zip.c
# Zip64 records forced onto a small archive: the 64-bit fields, both ways.
(cd "$T" && "$X" -q -fz -y z64.zip in/big.c in/link) || exit 1
"$UZ" -tqq "$T/z64.zip"
[ "$("$UZD/zipinfo" -v "$T/z64.zip" | grep -c 'PKWARE 64-bit sizes')" -ge 1 ]
"$UZ" -p "$T/z64.zip" in/big.c | cmp - zip.c
# zipcloak reads its password from the terminal, so only its banner here.
eq "$("$P/bin/zipcloak" -v | grep -c '^This is ZipCloak 3\.0 (July 5th 2008), by Info-ZIP\.$')" "1" "zipcloak -v"
rm -f "$T/list" "$T/notes" "$T/notes2" "$T/a.zip" "$T/enc.zip" "$T/s.zip" "$T/z64.zip"
rm -f "$T/sp/a1.zip" "$T/sp/a2.zip"
rm -f "$T/in/big.c" "$T/in/link" "$T/in/stored" "$T/in/sub/LICENSE"
rm -f "$T/out/in/big.c" "$T/out/in/link" "$T/out/in/stored" "$T/out/in/sub/LICENSE"
rmdir "$T/out/in/sub" "$T/out/in" "$T/out" "$T/in/sub" "$T/in" "$T/sp" "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# zip is not linked with tools/hpuxc99.c: it has no %z, %j or %t format, and
# builds its 64-bit formats from "ll". This is the check of that.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/zip.psf "$PSF"
for cs in zip.configure zip.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done

/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/zip-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"

mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/zip-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/zip-build.status
trap - EXIT
