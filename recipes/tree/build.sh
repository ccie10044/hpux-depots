#!/bin/sh
# Build tree 2.3.2, Steve Baker's directory lister. HP-UX has no tree.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/tree-build.status' EXIT
VER=2.3.2
SRC=/build/src/tree-${VER}
STAGE=/build/pkg/tree-${VER}
DEPOT=/build/depots/tree-${VER}
PSF=/build/src/tree.psf
P="$STAGE/opt/tree"
T=/build/tmp/tree-check.$$
# GCC 9.5.0 from recipes/gcc95. The source is C99 and later: stdbool.h,
# compound literals, declarations after statements.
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/tree-${VER}.tgz
cd "$SRC"

# tree prints a name in a multibyte locale one character at a time with
# fprintf("%lc"). The 11.11 libc writes MB_CUR_MAX bytes for that: the
# character, and then what followed it in a buffer. "d2" came out as
# "d0 20 " in en_US.utf8. The patch writes what wctomb() returns.
/usr/bin/patch -p0 tree.c < /sd/xfer/recipes/tree-printit-hpux.patch
grep "Not fprintf" tree.c > /dev/null

# There is no configure: the Makefile has a section of flags for each system,
# and its HP/UX one is for HP's cc. Flags given here replace the Linux ones
# it has switched on. Those end in -std=c11, and in a strict ISO mode gcc
# does not define _HPUX_SOURCE, without which the HP-UX headers show ISO C
# and nothing more (no lstat, no S_IFLNK). GCC 9.5 compiles gnu17 as it is.
# _FILE_OFFSET_BITS=64: a 64-bit off_t, so a file over 2 GB has its size.
# The Makefile spells the other macro LARGEFILE_SOURCE, which nothing reads.
"$MAKE" -j1 CC="$CC" CFLAGS="-O2" CPPFLAGS="-D_LARGEFILE_SOURCE -D_FILE_OFFSET_BITS=64"

# The Makefile's install target wants a BSD install program, and HP's
# /usr/sbin/install is not one. Two files; they are copied here. Not
# stripped: the gates below read the symbol table.
mkdir -p "$P/bin" "$P/share/man/man1"
cp tree "$P/bin/tree"
chmod 755 "$P/bin/tree"
cp doc/tree.1 "$P/share/man/man1/tree.1"
chmod 644 "$P/share/man/man1/tree.1"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. A listing is compared as one line, with
# "~" for each newline.
X="$P/bin/tree"
mkdir -p "$T/d/sub" "$T/d/.hid" "$T/d2"
printf 'x\n' > "$T/d/a.txt"
printf 'yy\n' > "$T/d/sub/b.c"
: > "$T/d/z9"
: > "$T/d/z10"
: > "$T/d/.hid/h"
ln -s a.txt "$T/d/link"
# A name in UTF-8: "caf" and e with an acute accent.
u=$(printf 'caf\303\251')
: > "$T/d2/$u"
cd "$T"
eq "$("$X" --version | cut -c1-11)" "tree v2.3.2" "--version"
eq "$(LC_ALL=C "$X" d | tr '\n' '~')" \
  'd~|-- a.txt~|-- link -> a.txt~|-- sub~|   `-- b.c~|-- z10~`-- z9~~2 directories, 5 files~' \
  "listing in the C locale"
# -v sorts with the strverscmp() in the package: the libc has none.
eq "$(LC_ALL=C "$X" -a -v --noreport d | tr '\n' '~')" \
  'd~|-- .hid~|   `-- h~|-- a.txt~|-- link -> a.txt~|-- sub~|   `-- b.c~|-- z9~`-- z10~' \
  "-a -v"
# Patterns are matched by tree's own patmatch(), not by the libc fnmatch,
# which is wrong outside the C locale here: a range in brackets, "|" and "*"
# in en_US.iso88591.
eq "$(LC_ALL=C "$X" --noreport --prune -P '*.c' d | tr '\n' '~')" \
  'd~`-- sub~    `-- b.c~' "-P '*.c' --prune"
eq "$(LC_ALL=en_US.iso88591 "$X" --noreport -I 'sub|z[0-9]*' d | tr '\n' '~')" \
  'd~|-- a.txt~`-- link -> a.txt~' "-I 'sub|z[0-9]*' in en_US.iso88591"
# A size goes through %lld, and the width of 11 is the 64-bit off_t.
eq "$(LC_ALL=C "$X" --noreport -i -s d/sub | grep 'b\.c$')" "[          3]  b.c" "-s"
eq "$(LC_ALL=C "$X" --noreport -J -s d/sub | grep -c '{"type":"file","name":"b.c","size":3}')" "1" "-J -s"
# Dates: strftime with %b %e %R, and with a format given.
eq "$(LC_ALL=C "$X" --noreport -i -D d/sub | grep -c -E '^\[[A-Z][a-z][a-z] [ 0-9][0-9] [0-9][0-9]:[0-9][0-9]\]  b\.c$')" "1" "-D"
eq "$(LC_ALL=C "$X" --noreport -i -D --timefmt '%Y' d/sub | grep 'b\.c$')" "[$(date +%Y)]  b.c" "--timefmt"
# A name with bytes over 127: escaped in the C locale, and printed as it is
# in a UTF-8 locale, where each character goes through mbstowcs() and
# wctomb() (the patch above).
eq "$(LC_ALL=C "$X" --noreport -i d2 | tr '\n' '~')" 'd2~caf\303\251~' "a UTF-8 name in the C locale"
eq "$(LC_ALL=C "$X" --noreport -i -q d2 | tr '\n' '~')" 'd2~caf??~' "-q"
eq "$(LC_ALL=en_US.utf8 "$X" --noreport -i d2 | tr '\n' '~')" "d2~$u~" "a UTF-8 name in en_US.utf8"
eq "$(printf 'x/y\nx/z\n' | LC_ALL=C "$X" --noreport --fromfile . | tr '\n' '~')" \
  '.~`-- x~    |-- y~    `-- z~' "--fromfile"
rc=0
LC_ALL=C "$X" "$T/nosuchdir" > /dev/null 2>&1 || rc=$?
eq "$rc" "2" "exit status for a directory that is not there"
cd "$SRC"
rm -f "$T/d/a.txt" "$T/d/sub/b.c" "$T/d/z9" "$T/d/z10" "$T/d/.hid/h" "$T/d/link" "$T/d2/$u"
rmdir "$T/d/sub" "$T/d/.hid" "$T/d" "$T/d2" "$T"

# The program may load no library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# tree prints sizes and inode numbers with %lld, which the 11.11 libc has.
# This reports a format the libc does not have.
sh /sd/xfer/tools/depot-printf.sh "$P"
sh /sd/xfer/tools/depot-fnmatch.sh "$P"

cp /sd/xfer/recipes/tree.psf "$PSF"
for cs in tree.configure tree.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/tree-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/tree-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/tree-build.status
trap - EXIT
