#!/bin/sh
# Build GNU tar 1.35. The recipes unpack with a loose GNU tar 1.32 binary in /build/tools. HP tar cannot store a file name over 100 characters, reads GNU tar's long-name entries as a file called @LongLink, and has no -z.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gtar-build.status' EXIT
VER=1.35
SRC=/build/src/tar-${VER}
STAGE=/build/pkg/gtar-${VER}
DEPOT=/build/depots/gtar-${VER}
PSF=/build/src/gtar.psf
P="$STAGE/opt/gtar"
T=/build/tmp/gtar-check.$$
# GCC 9.5.0 from recipes/gcc95. gcc 4.6.1 miscompiles the GNU regex code at
# -O2 on this target, and tar built with it rejected every --transform
# expression that has a group: "Unmatched ( or \(".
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
# The 11.11 printf does not know the C99 length modifiers this package prints
# with: "%jd" comes out as "jd". tools/hpuxc99.c does, and the package is
# compiled so that all its printf calls go there.
C99=/build/stage/gtar-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/tar-${VER}.tar.gz
cd "$SRC"

# configure refuses to run as root without FORCE_UNSAFE_CONFIGURE.
# time_t is 32 bits on 11.11 and there is no wider one to switch to.
# gnulib's vasnprintf.c calls the libc snprintf itself, and that one returns
# -1 when the output does not fit. configure's test cannot see it: the header
# sends the test to hpuxc99.c, and GCC 7 and later work out the test's answer
# at compile time. Told the answer, vasnprintf.c keeps its code for such a
# libc. Without it tar --help and tar --show-defaults ended in
# "vasprintf: Illegal byte sequence".
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
FORCE_UNSAFE_CONFIGURE=1 CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-include $C99/hpuxc99.h -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/gtar \
  --disable-nls --disable-year2038 \
  gl_cv_func_snprintf_retval_c99=no
grep '^#define HAVE_SNPRINTF_RETVAL_C99' config.h && exit 1
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree: a path longer than 100 characters, a gzip
# pipe, and an archive written by the 1.32 bootstrap tar.
X="$P/bin/tar"
"$X" --version | head -1
L=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
M=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
mkdir -p "$T/in/$L/$M" "$T/out"
cp /usr/bin/vi "$T/in/$L/$M/vi"
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd "$T" && "$X" -cf t.tar in) || exit 1
"$X" -tf "$T/t.tar" | grep "$M/vi" > /dev/null
(cd "$T/out" && "$X" -xf ../t.tar) || exit 1
cmp "$T/out/in/$L/$M/vi" /usr/bin/vi
(cd "$T" && "$X" -czf t.tgz in && "$GTAR" -tzf t.tgz > /dev/null) || exit 1
(cd "$T" && "$GTAR" -cf old.tar in && "$X" -tf old.tar > /dev/null) || exit 1
# --transform is where tar uses the regex code.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
mkdir -p "$T/x/dir"
echo 1 > "$T/x/dir/abab.txt"
(cd "$T/x" && "$X" -cf ../x.tar dir/abab.txt) || exit 1
eq "$("$X" -tf "$T/x.tar" --transform='s/\(ab\)\1/X/' --show-transformed-names)" "dir/X.txt" "transform with a back-reference"
eq "$("$X" -tf "$T/x.tar" --transform='s/(d)(ir)/\2\1/x' --show-transformed-names)" "ird/abab.txt" "transform with extended syntax"
# --show-defaults formats a line longer than vasnprintf's first buffer.
eq "$("$X" --show-defaults | cut -c1-13)" "--format=gnu " "show-defaults"
"$X" --help > /dev/null
rm -f "$T/x/dir/abab.txt" "$T/x.tar"
rmdir "$T/x/dir" "$T/x"
rm -f "$T/t.tar" "$T/t.tgz" "$T/old.tar" "$T/in/$L/$M/vi" "$T/out/in/$L/$M/vi"
rmdir "$T/in/$L/$M" "$T/in/$L" "$T/in" "$T/out/in/$L/$M" "$T/out/in/$L" "$T/out/in" "$T/out" "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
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
# Nor may one match file names with the libc fnmatch (tools/depot-fnmatch.sh).
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
# Nor may one call the libc iconv with nothing in front of it. tar converts
# names for pax headers and never resets a converter, so its one call is
# not the one that faults; hpuxc99.h puts the wrapper in front all the same.
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp /sd/xfer/recipes/gtar.psf "$PSF"
for cs in gtar.configure gtar.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gtar-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gtar-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gtar-build.status
trap - EXIT
